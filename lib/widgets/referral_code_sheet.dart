import 'dart:convert';

import 'package:flutter/material.dart';

import 'package:new1/config/analytics_events.dart';
import 'package:new1/coupon/limited_coupon_pick_sheet.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/services/coupon_code_origin.dart';
import 'package:new1/services/coupon_service.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/widgets/coupon_issued_dialog.dart';
import 'package:new1/utils/analytics_logger.dart';

/// 친구 초대·학생회·기획 이벤트 코드를 한 칸에서 받는 바텀시트.
/// 종류 판단은 앱이 하지 않고 서버 code_kind / event_kind를 따른다.
enum ReferralSheetStatus { dismissed, success, loginRequired, alreadyClaimed }

class ReferralSheetResult {
  const ReferralSheetResult({
    required this.status,
    this.coupon,
    this.issuedCodes = const [],
    this.tag = '쿠폰 발급',
    this.title = '쿠폰이 발급되었어요',
    this.message,
    this.selectOffer,
    this.enteredCode,
  });

  final ReferralSheetStatus status;
  final UserCoupon? coupon;
  final List<String> issuedCodes;
  final String tag;
  final String title;
  final String? message;

  /// 식당을 골라 받는 코드(학생회 코드 등). 있으면 발급 팝업 대신 선택 화면을 띄운다.
  final LimitedCouponOffer? selectOffer;

  /// 로그인이 필요해 받지 못한 코드. 로그인한 뒤 이어서 받는다.
  final String? enteredCode;
}

/// [initialCode] 가 있으면 그 코드를 채운 채로 연다(링크·QR 쿠폰 코드).
/// [autoSubmit] 이면 열자마자 받기까지 한다 — 링크·QR 은 「바로 발급」(1216 결정).
/// 받기에 실패하면(없는 코드·마감 등) 창이 코드와 이유를 보여 준 채 남는다.
/// [claimSource] 는 GA4 coupon_claim 의 source — 손으로 넣으면 referral_code_sheet, 링크·QR 이면 code_link.
/// [linkSource] 는 같은 기록의 link_source — 링크의 src(code_link · code_qr), 손으로 넣으면 manual.
Future<ReferralSheetResult?> presentReferralCodeSheet(
  BuildContext context, {
  String? initialCode,
  bool autoSubmit = false,
  String claimSource = 'referral_code_sheet',
  String linkSource = 'manual',
}) async {
  final result = await showModalBottomSheet<ReferralSheetResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => ReferralCodeSheet(
      initialCode: initialCode,
      autoSubmit: autoSubmit,
      claimSource: claimSource,
      linkSource: linkSource,
    ),
  );
  if (!context.mounted || result == null) return result;

  if (result.status == ReferralSheetStatus.loginRequired) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('로그인이 필요해요.')));
    final navigator = Navigator.of(context);
    await DeepLinkService.instance.openAfterLogin(
      DeepLinkTarget(
        screen: DeepLinkScreen.couponCode,
        couponCode: result.enteredCode,
        couponClaimSource: claimSource,
        couponLinkSource: linkSource,
      ),
      () => navigator.pushNamed('/login'),
    );
    return result;
  }

  if (result.status == ReferralSheetStatus.alreadyClaimed) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(result.message ?? '이미 받은 쿠폰이에요')),
      );
    return result;
  }

  final selectOffer = result.selectOffer;
  if (result.status == ReferralSheetStatus.success && selectOffer != null) {
    final picked =
        await showLimitedCouponPickSheet(context, offer: selectOffer);
    if (!context.mounted) return result;
    if (picked?.claimed == true) {
      if (picked!.alreadyClaimed) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('쿠폰 수령이 확인됐어요. 쿠폰함에서 확인해 주세요.')));
        return result;
      }
      await showCouponIssuedDialog(
        context,
        tag: selectOffer.tagLabel,
        title: (picked.title != null && picked.title!.isNotEmpty)
            ? picked.title!
            : result.title,
        issuedCodes: picked.issuedCodes,
      );
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('앱에 다시 들어오면 이어서 고를 수 있어요.')),
        );
    }
    return result;
  }

  if (result.status == ReferralSheetStatus.success) {
    await showCouponIssuedDialog(
      context,
      tag: result.tag,
      title: result.title,
      coupon: result.coupon,
      issuedCodes: result.issuedCodes,
    );
  }
  return result;
}

class ReferralCodeSheet extends StatefulWidget {
  const ReferralCodeSheet({
    super.key,
    this.initialCode,
    this.autoSubmit = false,
    this.claimSource = 'referral_code_sheet',
    this.linkSource = 'manual',
  });

  final String? initialCode;
  final bool autoSubmit;
  final String claimSource;
  final String linkSource;

  @override
  State<ReferralCodeSheet> createState() => ReferralCodeSheetState();
}

class ReferralCodeSheetState extends State<ReferralCodeSheet> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialCode?.trim() ?? '');
  bool _isSubmitting = false;
  String? _inputError;

  /// 받는 도중 로그인이 풀려 만료 창이 이 창 위에 떴다. 다시 로그인하고 돌아오면 이어서 받는다.
  bool _resumeAfterLogin = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 위에 뜬 화면(만료 창·로그인)이 닫혀 이 창이 다시 맨 위가 될 때 불린다.
    if (ModalRoute.isCurrentOf(context) == true && _resumeAfterLogin) {
      _resumeIfLoggedIn();
    }
  }

  Future<void> _resumeIfLoggedIn() async {
    if (!await ApiClient.hasAccessToken()) return;
    if (!mounted || !_resumeAfterLogin || _isSubmitting) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _resumeAfterLogin = false;
    await _submit();
  }

  /// 로그인이 필요하다. 창을 닫았으면 true.
  /// 만료 창(SessionExpiredDialog)이 위에 떠 있으면 닫지 않는다 — pop 은 맨 위 창에 걸린다.
  bool _handleLoginRequired(String code) {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(ReferralSheetResult(
        status: ReferralSheetStatus.loginRequired,
        enteredCode: code,
      ));
      return true;
    }
    setState(() {
      _resumeAfterLogin = true;
      _inputError = '로그인하면 이어서 받을 수 있어요.';
    });
    return false;
  }

  @override
  void initState() {
    super.initState();
    if (widget.autoSubmit && _controller.text.trim().isNotEmpty) {
      // 첫 화면이 그려진 뒤 받는다 — 받는 동안 창에 코드와 진행 표시가 보인다.
      _isSubmitting = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _submit();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() {
        _inputError = '코드를 입력해 주세요.';
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _inputError = null;
    });

    var closed = false;
    try {
      final accepted = await CouponService.acceptReferralCode(refCode: code);
      final copy = referralIssuedCopy(accepted);
      final selectOffer = accepted.selectOffer;
      if (selectOffer != null && selectOffer.needsSelection) {
        // 실제로 받는 건 매장을 고른 뒤라, 들어온 길을 그때까지 넘긴다.
        await CouponCodeOrigin.save(
          selectOffer.couponTypeCode,
          CouponCodeOrigin(
            entryCode: code.toUpperCase(),
            linkSource: widget.linkSource,
          ),
        );
        if (!mounted) return;
        closed = true;
        Navigator.of(context).pop(
          ReferralSheetResult(
            status: ReferralSheetStatus.success,
            tag: copy.tag,
            title: copy.title,
            selectOffer: selectOffer,
          ),
        );
        return;
      }
      UserCoupon? coupon;
      try {
        coupon = await CouponService.fetchIssuedCouponCard(
          issuedCodes: accepted.issuedCouponCodes,
        );
      } catch (_) {
        // 목록 동기화 실패는 성공 팝업을 막지 않는다.
      }
      // 사용자가 코드를 넣고 「쿠폰 받기」를 눌러 **성공한** 순간.
      // 9월 발급 780건 중 489건이 이 경로의 자동 지급이었고 그중 쓰인 건 1장이다.
      // coupon_issued(지갑에 보였다)로는 그 둘을 못 가리므로 여기서 따로 찍는다.
      for (final issued in accepted.issuedCouponCodes) {
        if (issued.trim().isEmpty) continue;
        AnalyticsLogger.logEvent(
          AnalyticsEvents.couponClaim,
          parameters: {
            AnalyticsEvents.paramCouponCode: issued,
            // 추천코드 쿠폰은 식당이 정해져 있지 않을 수 있다 — 없으면 뺀다.
            if (coupon?.restaurantId != null)
              AnalyticsEvents.paramRestaurantId: coupon!.restaurantId,
            AnalyticsEvents.paramSource: widget.claimSource,
            AnalyticsEvents.paramLinkSource: widget.linkSource,
            // 친구 초대 코드는 개인에게 묶인 값이라 남기지 않는다.
            if (accepted.isEvent)
              AnalyticsEvents.paramEntryCode: code.toUpperCase(),
          },
        );
      }
      if (!mounted) return;
      closed = true;
      Navigator.of(context).pop(
        ReferralSheetResult(
          status: ReferralSheetStatus.success,
          coupon: coupon,
          issuedCodes: accepted.issuedCouponCodes,
          tag: copy.tag,
          title: copy.title,
        ),
      );
    } on ApiAuthException {
      if (!mounted) return;
      closed = _handleLoginRequired(code);
    } on ApiHttpException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        closed = _handleLoginRequired(code);
        return;
      }
      if (e.statusCode == 409) {
        closed = true;
        Navigator.of(context).pop(
          ReferralSheetResult(
            status: ReferralSheetStatus.alreadyClaimed,
            message: _conflictMessage(e.body),
          ),
        );
        return;
      }
      setState(() {
        _inputError = _inputErrorMessage(e.statusCode, e.body);
      });
    } on ApiNetworkException {
      if (!mounted) return;
      setState(() {
        _inputError = '인터넷 연결을 확인하고 다시 시도해 주세요.';
      });
    } catch (_) {
      // 다른 요청이 먼저 로그인을 풀었으면 이 요청은 「세션 변경」으로 끝난다.
      final loggedIn = await ApiClient.hasAccessToken();
      if (!mounted) return;
      if (!loggedIn) {
        closed = _handleLoginRequired(code);
        return;
      }
      setState(() {
        _inputError = '코드를 입력하지 못했어요. 잠시 후 다시 시도해 주세요.';
      });
    } finally {
      if (mounted && !closed) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  String _conflictMessage(String body) {
    final parsed = _parseApiError(body);
    if (parsed != null &&
        parsed.trim().isNotEmpty &&
        !_looksLikeMachineError(parsed)) {
      return parsed;
    }
    return '이미 받은 쿠폰이에요';
  }

  String _inputErrorMessage(int statusCode, String body) {
    if (statusCode == 429) {
      return '잠시 후 다시 시도해 주세요.';
    }
    final parsed = _parseApiError(body);
    if (parsed != null && _looksLikeInvalidCode(parsed)) {
      return '없는 코드예요';
    }
    if (parsed != null && _looksLikeEmptyPool(parsed)) {
      return '내 대학가에서 이 코드로 받을 수 있는 식당이 아직 없어요.';
    }
    if (parsed != null && parsed.trim().isNotEmpty) {
      return parsed;
    }
    if (statusCode == 400) {
      return '없는 코드예요';
    }
    return '코드를 확인해 주세요.';
  }

  bool _looksLikeInvalidCode(String message) {
    final lower = message.toLowerCase();
    return lower.contains('invalid referral') ||
        lower.contains('invalid code') ||
        lower.contains('not found');
  }

  /// 서버는 대학가 필터로 후보 식당이 비면 영어 문구로 답한다.
  bool _looksLikeEmptyPool(String message) {
    final lower = message.toLowerCase();
    return lower.contains('no restaurants available') ||
        lower.contains('no benefits available');
  }

  bool _looksLikeMachineError(String message) {
    final lower = message.toLowerCase();
    return lower.contains('_') ||
        lower.contains('already') ||
        lower.contains('invalid') ||
        RegExp(r'^[a-z0-9\-]+$').hasMatch(lower);
  }

  String? _parseApiError(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['detail'] is String &&
            decoded['detail'].toString().isNotEmpty) {
          return decoded['detail'].toString();
        }
        if (decoded['message'] is String &&
            decoded['message'].toString().isNotEmpty) {
          return decoded['message'].toString();
        }
        for (final entry in decoded.entries) {
          if (entry.key == 'code' || entry.key == 'ok') continue;
          final value = entry.value;
          if (value is List && value.isNotEmpty) {
            final first = value.first;
            if (first is String && first.isNotEmpty) {
              return first;
            }
          } else if (value is String && value.isNotEmpty) {
            return value;
          }
        }
      } else if (decoded is List && decoded.isNotEmpty) {
        final first = decoded.first;
        if (first is String && first.isNotEmpty) {
          return first;
        }
      }
    } catch (_) {}
    return null;
  }

  Widget _buildHandle() {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0xFFE5E7EB),
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final canSubmit = !_isSubmitting && _controller.text.trim().isNotEmpty;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          bottom: bottomInset + 24,
          top: 12,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              ),
            ),
            SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHandle(),
                  const SizedBox(height: 20),
                  const Text(
                    '코드 입력하기',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF39393E),
                      fontFamily: 'Pretendard',
                      height: 1.21,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '친구 초대 코드나 학생회·이벤트 코드를 같은 칸에 입력하면 쿠폰을 받을 수 있어요.',
                    style: TextStyle(
                      fontSize: 14,
                      color: Color(0xFF797979),
                      fontFamily: 'Pretendard',
                      fontWeight: FontWeight.w500,
                      height: 1.29,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    '친구 초대 또는 이벤트 코드',
                    style: TextStyle(
                      color: Color(0xFF797979),
                      fontSize: 15,
                      fontFamily: 'Pretendard',
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(minHeight: 48),
                    decoration: ShapeDecoration(
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(
                          width: 2,
                          color: _inputError != null
                              ? const Color(0xFFEF4444)
                              : const Color(0xFFD9D9D9),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    alignment: Alignment.centerLeft,
                    child: TextField(
                      controller: _controller,
                      enabled: !_isSubmitting,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      keyboardType: TextInputType.text,
                      style: const TextStyle(
                        color: Color(0xFF39393E),
                        fontSize: 16,
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: const InputDecoration(
                        hintText: '친구 초대 또는 이벤트 코드',
                        hintStyle: TextStyle(
                          color: Color(0xFFBABAC0),
                          fontSize: 16,
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w500,
                        ),
                        isCollapsed: true,
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (_) {
                        setState(() {
                          _inputError = null;
                        });
                      },
                      onSubmitted: (_) {
                        if (canSubmit) {
                          _submit();
                        }
                      },
                    ),
                  ),
                  if (_inputError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _inputError!,
                      style: const TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 12,
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    '※ 대소문자는 구분하지 않아요.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Color(0xFF9CA3AF),
                      fontFamily: 'Pretendard',
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: canSubmit ? _submit : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1C203C),
                        disabledBackgroundColor: const Color(0xFFD9D9D9),
                        foregroundColor: Colors.white,
                        disabledForegroundColor: const Color(0xFF9CA3AF),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(15),
                        ),
                        elevation: 0,
                        textStyle: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          letterSpacing: -0.32,
                        ),
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: _isSubmitting
                            ? const SizedBox(
                                key: ValueKey('progress'),
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                '쿠폰 받기',
                                key: ValueKey('label'),
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: _isSubmitting
                          ? null
                          : () {
                              Navigator.of(context).pop(
                                const ReferralSheetResult(
                                  status: ReferralSheetStatus.dismissed,
                                ),
                              );
                            },
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF797979),
                        textStyle: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      child: const Text('나중에 할게요'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
