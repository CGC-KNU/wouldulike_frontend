import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:new1/config/analytics_events.dart';
import 'package:new1/config/screen_ids.dart';
import 'package:new1/coupon/pin_entry_widgets.dart';
import 'package:new1/coupon/stamp_count_step.dart';
import 'package:new1/coupon/store_select_field.dart';
import 'package:new1/services/affiliate_service.dart'
    show AffiliateRestaurantSummary;
import 'package:new1/services/app_config_service.dart';
import 'package:new1/services/coupon_service.dart';
import 'package:new1/services/remote_text_service.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/widgets/short_screen.dart';

/// 쿠폰 사용 PIN 팝업 결과. 취소하면 null.
class CouponRedeemOutcome {
  const CouponRedeemOutcome({
    required this.redeemed,
    required this.restaurantId,
    this.addStampRequested = false,
    this.stampCount = 1,
    this.stampResult,
    this.stampError,
    this.stampResultUnknown = false,
    this.bonusCoupon,
    this.restaurantName,
  });

  final bool redeemed;
  final int restaurantId;

  /// 쓴 매장 이름 (매장을 고르고 쓴 경우 고른 매장). 한 줄 만족도 제목에 쓴다.
  final String? restaurantName;
  final bool addStampRequested;
  final int stampCount;
  final StampActionResult? stampResult;
  final String? stampError;

  /// 스탬프 요청이 시간 초과 — 적립됐는지 모른다(1211).
  final bool stampResultUnknown;
  final UserCoupon? bonusCoupon;

  /// 쿠폰은 쓰였는데 스탬프가 안 됐을 때 화면 문장. 결과를 모르면 「적립하지 못했어요」라고 하지 않는다.
  String? get stampFailureText {
    final error = stampError;
    if (error == null) return null;
    if (stampResultUnknown) return '쿠폰은 사용됐어요. $error';
    return '쿠폰은 사용됐어요. 스탬프는 적립하지 못했어요.\n$error';
  }
}

/// 쿠폰 사용: 직원이 매장 PIN → (스탬프가 있는 매장만) 직원이 스탬프 개수 → 사용 완료.
///
/// 개수는 PIN 뒤에만 고를 수 있다. 손님이 미리 고르던 때는 1개를 시키고 4개를 찍을 수 있었다(1228).
Future<CouponRedeemOutcome?> showCouponRedeemPinDialog({
  required BuildContext context,
  required UserCoupon coupon,
  int? restaurantId,
  String? restaurantName,
  String? notes,
  String? couponIssueSource,
  String fromScreen = 'unknown',
  bool initialAddStamp = false,
}) {
  // 사용 화면 진입. 홈·쿠폰함·제휴 세 지점이 지금까지 구분되지 않아
  // 어느 경로에서 쿠폰을 꺼내 쓰는지 알 수 없었다.
  AnalyticsLogger.logEvent(
    AnalyticsEvents.couponUseScreenView,
    parameters: {
      AnalyticsEvents.paramCouponCode: coupon.code,
      AnalyticsEvents.paramCouponTypeCode: coupon.couponTypeCode,
      if (restaurantId != null) AnalyticsEvents.paramRestaurantId: restaurantId,
      AnalyticsEvents.paramFromScreen: fromScreen,
      AnalyticsEvents.paramCouponIssueSource:
          couponIssueSource ?? coupon.couponIssueSource,
      AnalyticsEvents.paramExpiryState: _expiryState(coupon),
    },
  );
  // 작은 팝업이 아니라 직원에게 그대로 보여주는 전체 화면으로 연다.
  return Navigator.of(context, rootNavigator: true).push<CouponRedeemOutcome>(
    MaterialPageRoute(
      settings: const RouteSettings(name: ScreenIds.couponUse),
      fullscreenDialog: true,
      builder: (_) => _RedeemPinDialog(
        coupon: coupon,
        restaurantId: restaurantId,
        restaurantName: restaurantName,
        notes: notes,
        couponIssueSource: couponIssueSource,
        fromScreen: fromScreen,
        initialAddStamp: initialAddStamp,
      ),
    ),
  );
}

/// 만료 임박 여부. 남은 기간이 짧을수록 사용 전환이 급해지므로
/// 사용 화면 진입을 이 축으로 나눠 본다.
String _expiryState(UserCoupon coupon) {
  final exp = coupon.expiresAt;
  if (exp == null) return 'unknown';
  final now = AppConfigService.now();
  final days = DateTime(exp.year, exp.month, exp.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  if (days < 0) return 'expired';
  return days <= 3 ? 'soon' : 'normal';
}

class _RedeemPinDialog extends StatefulWidget {
  const _RedeemPinDialog({
    required this.coupon,
    this.restaurantId,
    this.restaurantName,
    this.notes,
    this.couponIssueSource,
    this.fromScreen = 'unknown',
    this.initialAddStamp = false,
  });

  /// QR 시트의 "쿠폰 쓰고 스탬프도 찍기"로 들어왔다 = 스탬프가 있는 매장이다.
  /// 스탬프 현황을 못 불러와도 개수 단계를 연다.
  final bool initialAddStamp;

  final UserCoupon coupon;
  final int? restaurantId;
  final String? restaurantName;
  final String? notes;
  final String? couponIssueSource;
  final String fromScreen;

  @override
  State<_RedeemPinDialog> createState() => _RedeemPinDialogState();
}

enum _RedeemPhase { input, stamp, done }

class _RedeemPinDialogState extends State<_RedeemPinDialog> {
  static const Color _primary = Color(0xFF4F46E5);
  static const Color _lav = Color(0xFFEEEDFC);
  static const Color _bg = Color(0xFFF6F6FA);
  static const Color _ink = Color(0xFF191F28);
  static const Color _sub = Color(0xFF8B95A1);
  static const Color _line = Color(0xFFECECF3);
  static const Color _red = Color(0xFFE11D48);
  static const Color _redBg = Color(0xFFFDECEC);

  String _pin = '';
  String? _error;
  int? _attemptsLeft;
  bool _locked = false;
  bool _isLoading = false;
  AffiliateRestaurantSummary? _pickedStore;

  // PIN이 맞아 쿠폰은 이미 사용됐고, 스탬프 개수 → 사용 완료 순서로 넘어간다.
  // 직원이 방금 입력한 PIN은 개수 단계가 끝날 때까지만 들고 있다가 버린다.
  _RedeemPhase _phase = _RedeemPhase.input;
  String? _usedPin;
  int? _doneRestaurantId;
  UserCoupon? _doneBonusCoupon;
  DateTime? _doneAt;
  bool _stampBusy = false;
  String? _stampError;
  int _stampCount = 1;
  StampActionResult? _stampResult;
  // 적립 요청이 시간 초과 — 찍혔는지 모른다. 두 번 찍힐 수 있어 다시 시도는 두지 않는다.
  String? _stampUnknownText;

  /// 이 매장에 스탬프 판이 있는지. PIN을 누르는 동안 미리 불러와 둔다. 모르면 null.
  Future<bool?>? _stampBoardCheck;

  @override
  void initState() {
    super.initState();
    final id = widget.restaurantId;
    if (id != null) _stampBoardCheck = _hasStampBoard(id);
  }

  /// 매장 상세가 스탬프 판을 그리는 조건(칸 수 > 0)과 같다.
  static Future<bool?> _hasStampBoard(int restaurantId) async {
    try {
      final status =
          await CouponService.fetchStampStatus(restaurantId: restaurantId)
              .timeout(const Duration(seconds: 5));
      return status.boardLength > 0;
    } catch (_) {
      return null;
    }
  }

  bool get _needsStorePick => widget.restaurantId == null;
  int get _pinLength => AppConfigService.pinLength;

  String? get _storeName =>
      _pickedStore?.name ??
      widget.restaurantName ??
      widget.coupon.benefit?.restaurantNameText;

  String get _title => widget.coupon.benefit?.resolvedTitle ?? '할인 쿠폰';

  String? get _subtitle {
    final s = widget.coupon.benefit?.resolvedSubtitle;
    return (s != null && s.isNotEmpty) ? s : null;
  }

  ({String text, bool urgent})? get _dday {
    final exp = widget.coupon.expiresAt;
    if (exp == null) return null;
    final now = AppConfigService.now();
    final days = DateTime(exp.year, exp.month, exp.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    if (days < 0) return (text: '기한이 지났어요', urgent: true);
    if (days == 0) {
      return (text: '오늘 ${_two(exp.hour)}:${_two(exp.minute)}까지', urgent: true);
    }
    return (text: 'D-$days', urgent: days <= 3);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  void _onDigit(String d) {
    if (_isLoading || _locked || _pin.length >= _pinLength) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += d;
      _error = null;
    });
    if (_pin.length == _pinLength) _submit();
  }

  void _onBackspace() {
    if (_isLoading || _pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _submit() async {
    final targetId = widget.restaurantId ?? _pickedStore?.id;
    if (targetId == null) {
      setState(() {
        _error = '사용할 매장을 먼저 선택해 주세요.';
        _pin = '';
      });
      return;
    }
    final pin = _pin;
    if (pin.length != _pinLength) {
      setState(() => _error = 'PIN은 $_pinLength자리 숫자여야 합니다.');
      return;
    }

    setState(() {
      _error = null;
      _isLoading = true;
    });

    AnalyticsLogger.logEvent(
      AnalyticsEvents.couponRedeemAttempt,
      parameters: {
        AnalyticsEvents.paramFromScreen: widget.fromScreen,
        AnalyticsEvents.paramCouponCode: widget.coupon.code,
        AnalyticsEvents.paramCouponTypeCode: widget.coupon.couponTypeCode,
        AnalyticsEvents.paramRestaurantId: targetId,
        AnalyticsEvents.paramCouponIssueSource:
            widget.couponIssueSource ?? widget.coupon.couponIssueSource,
      },
    );

    final redeem = await CouponService.redeemCouponWithoutThrow(
      couponCode: widget.coupon.code,
      restaurantId: targetId,
      pin: pin,
    );
    if (!mounted) return;
    if (!redeem.isSuccess) {
      AnalyticsLogger.logEvent(
        AnalyticsEvents.couponRedeemFailed,
        parameters: {
          AnalyticsEvents.paramFromScreen: widget.fromScreen,
          AnalyticsEvents.paramCouponCode: widget.coupon.code,
          AnalyticsEvents.paramCouponTypeCode: widget.coupon.couponTypeCode,
          AnalyticsEvents.paramRestaurantId: targetId,
          AnalyticsEvents.paramFailReason: redeem.failReason ?? 'unknown',
          AnalyticsEvents.paramCouponIssueSource:
              widget.coupon.couponIssueSource,
        },
      );
      setState(() {
        _error = redeem.errorMessage ?? 'PIN이 올바르지 않아요. 다시 확인해 주세요.';
        _attemptsLeft = redeem.attemptsLeft;
        _locked = redeem.locked;
        _pin = '';
        _isLoading = false;
      });
      return;
    }

    AnalyticsLogger.logEvent(
      AnalyticsEvents.couponRedeemed,
      parameters: {
        AnalyticsEvents.paramFromScreen: widget.fromScreen,
        AnalyticsEvents.paramCouponCode: widget.coupon.code,
        AnalyticsEvents.paramCouponTypeCode: widget.coupon.couponTypeCode,
        AnalyticsEvents.paramRestaurantId: targetId,
        AnalyticsEvents.paramRestaurantName: _storeName ?? '',
        AnalyticsEvents.paramCouponIssueSource:
            widget.couponIssueSource ?? widget.coupon.couponIssueSource,
      },
    );

    // 쿠폰은 여기서 이미 사용됐다. 스탬프가 있는 매장이면 직원이 개수를 고르고,
    // 없는 매장(또는 끝내 확인하지 못한 매장)은 그대로 사용 완료로 넘어간다.
    final hasStamp = await _stampBoardCheck ??
        await _hasStampBoard(targetId) ??
        widget.initialAddStamp;
    if (!mounted) return;
    setState(() {
      _phase = hasStamp ? _RedeemPhase.stamp : _RedeemPhase.done;
      _usedPin = hasStamp ? pin : null;
      _doneRestaurantId = targetId;
      _doneBonusCoupon = redeem.result?.bonusCoupon;
      _doneAt = DateTime.now();
      _isLoading = false;
      _pin = '';
    });
    // 같은 라우트 안의 단계 전환이라 자동 screen_view 가 없다. 직접 남긴다.
    AnalyticsLogger.logScreen(
        hasStamp ? ScreenIds.couponStamp : ScreenIds.couponDone);
  }

  void _logStampChoice(String action, {int? count}) {
    AnalyticsLogger.logEvent(
      AnalyticsEvents.couponDoneStampPrompt,
      parameters: {
        AnalyticsEvents.paramCouponCode: widget.coupon.code,
        AnalyticsEvents.paramCouponTypeCode: widget.coupon.couponTypeCode,
        AnalyticsEvents.paramAction: action,
        if (count != null) AnalyticsEvents.paramCount: count,
      },
    );
  }

  void _goDone() {
    _usedPin = null;
    setState(() {
      _phase = _RedeemPhase.done;
      _stampBusy = false;
    });
    AnalyticsLogger.logScreen(ScreenIds.couponDone);
  }

  /// "이번에는 안 찍기" / 뒤로가기. 쿠폰은 이미 사용됐으므로 사용 완료로 간다.
  void _skipStamp() {
    if (_stampBusy) return;
    _logStampChoice('skip');
    _goDone();
  }

  Future<void> _confirmStamp(int count) async {
    final pin = _usedPin;
    final targetId = _doneRestaurantId;
    if (pin == null || targetId == null || _stampBusy) return;
    setState(() {
      _stampBusy = true;
      _stampError = null;
      _stampCount = count;
    });
    _logStampChoice('add_stamp', count: count);
    final stamp = await CouponService.addStamp(
      restaurantId: targetId,
      pin: pin,
      count: count,
    );
    if (!mounted) return;
    if (!stamp.isSuccess) {
      final message = stamp.errorMessage ?? '스탬프를 적립하지 못했어요.';
      AnalyticsLogger.logEvent(
        AnalyticsEvents.stampAddFailed,
        parameters: {
          AnalyticsEvents.paramRestaurantId: targetId,
          AnalyticsEvents.paramRestaurantName: _storeName ?? '',
          AnalyticsEvents.paramFailReason:
              stamp.errorCode ?? 'http_${stamp.statusCode ?? 0}',
          AnalyticsEvents.paramCount: count,
        },
      );
      if (stamp.resultUnknown) {
        _stampUnknownText = message;
        _goDone();
        return;
      }
      setState(() {
        _stampBusy = false;
        _stampError = message;
      });
      return;
    }
    final result = stamp.result;
    AnalyticsLogger.logEvent(
      AnalyticsEvents.stampIssued,
      parameters: {
        AnalyticsEvents.paramRestaurantId: targetId,
        AnalyticsEvents.paramRestaurantName: _storeName ?? '',
        AnalyticsEvents.paramStampCountAfter: result?.current ?? 0,
        AnalyticsEvents.paramStampAddedCount: result?.added ?? count,
      },
    );
    _stampResult = result;
    _goDone();
  }

  /// 사용 완료 화면의 "확인" / 닫기.
  void _finish() {
    Navigator.of(context).pop(
      CouponRedeemOutcome(
        redeemed: true,
        restaurantId: _doneRestaurantId ?? widget.restaurantId ?? 0,
        addStampRequested: _stampResult != null || _stampUnknownText != null,
        stampCount: _stampCount,
        stampResult: _stampResult,
        stampError: _stampUnknownText,
        stampResultUnknown: _stampUnknownText != null,
        bonusCoupon: _doneBonusCoupon,
        restaurantName: _storeName,
      ),
    );
  }

  /// 사용 완료 화면의 스탬프 줄. 안 찍었거나 스탬프가 없는 매장이면 null.
  ({String title, String? sub})? get _stampDoneText {
    final unknown = _stampUnknownText;
    if (unknown != null) return (title: '스탬프 적립을 확인하지 못했어요', sub: unknown);
    final r = _stampResult;
    if (r == null) return null;
    final rewarded = r.rewardCoupons.isNotEmpty ||
        r.rewardCouponCodes.isNotEmpty ||
        (r.rewardCouponCode?.isNotEmpty ?? false);
    return (
      title: '스탬프 ${r.added > 0 ? r.added : _stampCount}개 적립',
      sub: rewarded
          ? '리워드 쿠폰이 쿠폰함에 도착했어요'
          : (r.target > 0 ? '지금 ${r.current} / ${r.target}' : null),
    );
  }

  Widget _buildStampStep() => Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          surfaceTintColor: _bg,
          elevation: 0,
          centerTitle: true,
          automaticallyImplyLeading: false,
          title: const Text(
            '스탬프 적립',
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ),
        body: StampCountStep(
          restaurantName: _storeName,
          checkedLabel: '쿠폰 확인',
          busy: _stampBusy,
          error: _stampError,
          onConfirm: _confirmStamp,
          onSkip: _skipStamp,
        ),
      );

  Widget _buildDone() {
    final points = AppConfigService.mileageCouponUsePoints;
    final at = _doneAt ?? DateTime.now();
    final time =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final stamp = _stampDoneText;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: _bg,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: _ink),
          onPressed: _finish,
        ),
      ),
      body: SafeArea(
        child: // 플립 바깥 화면처럼 키가 작으면 잘리지 않고 스크롤된다.
        ScrollWhenShort(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            children: [
              const Spacer(),
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: _primary,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_rounded,
                    color: Colors.white, size: 36),
              ),
              const SizedBox(height: 18),
              const Text(
                '사용 완료!',
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.8,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  if (_storeName != null && _storeName!.isNotEmpty) _storeName!,
                  _title,
                  time,
                ].join(' · '),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: _sub,
                ),
              ),
              if (points > 0) ...[
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: _lav,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '+${points}M 적립',
                    style: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: _primary,
                    ),
                  ),
                ),
              ],
              if (stamp != null) ...[
                const SizedBox(height: 28),
                _stampDoneCard(stamp.title, stamp.sub),
              ],
              const Spacer(),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _finish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  child: const Text('확인'),
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _stampDoneCard(String title, String? sub) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _line),
        ),
        child: Row(
          children: [
            Image.asset('assets/images/stamp/stamp_filled.png',
                width: 44, height: 44),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  if (sub != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      style: const TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                        color: _sub,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    // 쿠폰은 이미 사용됐으니 뒤로가기도 "취소"가 아니라 다음 단계·완료로 처리한다.
    if (_phase == _RedeemPhase.stamp) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _skipStamp();
        },
        child: _buildStampStep(),
      );
    }
    if (_phase == _RedeemPhase.done) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _finish();
        },
        child: _buildDone(),
      );
    }
    return PopScope(
      canPop: !_isLoading,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          surfaceTintColor: _bg,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded, color: _ink),
            onPressed:
                _isLoading ? null : () => Navigator.of(context).maybePop(),
          ),
          title: Text(
            RemoteText.string('coupon_use_screen_title'),
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(
                  children: [
                    _ticket(),
                    if (_needsStorePick) ...[
                      const SizedBox(height: 14),
                      StoreSelectField(
                        selected: _pickedStore,
                        enabled: !_isLoading,
                        onSelected: (store) => setState(() {
                          _pickedStore = store;
                          _stampBoardCheck = _hasStampBoard(store.id);
                          _error = null;
                        }),
                      ),
                    ],
                    if (widget.notes != null && widget.notes!.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _notesBox(widget.notes!),
                    ],
                  ],
                ),
              ),
            ),
            _keypad(),
          ],
        ),
      ),
    );
  }

  Widget _ticket() {
    final dday = _dday;
    final storeName = _storeName;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: _ink.withOpacity(0.06),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          if (storeName != null && storeName.isNotEmpty)
            Text(
              storeName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _sub,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            _title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.25,
              letterSpacing: -0.8,
              color: _ink,
            ),
          ),
          if (_subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              _subtitle!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: _sub,
              ),
            ),
          ],
          if (dday != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: dday.urgent ? _redBg : _lav,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                dday.text,
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: dday.urgent ? _red : _primary,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          const PinDashedDivider(),
          const SizedBox(height: 14),
          Text(
            RemoteText.string('coupon_use_show_staff'),
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            RemoteText.string('coupon_use_pin_label'),
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: _sub,
            ),
          ),
          const SizedBox(height: 8),
          _pinBoxes(),
          const SizedBox(height: 8),
          _statusLine(),
        ],
      ),
    );
  }

  Widget _pinBoxes() => PinBoxes(
        length: _pinLength,
        pin: _pin,
        hasError: _error != null,
        active: !_isLoading && !_locked,
      );

  /// PIN 입력창 아래 한 줄: 처리 중 · 오류 · 잠금 경고 · 도움말 중 하나만 보여준다.
  Widget _statusLine() {
    if (_isLoading) {
      return const SizedBox(
        height: 18,
        width: 18,
        child: CircularProgressIndicator(strokeWidth: 2, color: _primary),
      );
    }
    if (_error != null) {
      final warn = !_locked && _attemptsLeft != null && _attemptsLeft! <= 2;
      return Column(
        children: [
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _red,
            ),
          ),
          if (warn && _attemptsLeft! > 0) ...[
            const SizedBox(height: 4),
            Text(
              '$_attemptsLeft번 더 틀리면 10분간 멈춰요 · 쿠폰은 그대로 있어요',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _sub,
              ),
            ),
          ],
        ],
      );
    }
    return Text(
      RemoteText.string('coupon_use_pin_help'),
      style: const TextStyle(
        fontFamily: 'Pretendard',
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: _sub,
      ),
    );
  }

  Widget _notesBox(String notes) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '사용 조건',
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _sub,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            notes,
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              height: 1.4,
              color: _ink,
            ),
          ),
        ],
      ),
    );
  }

  /// 시스템 키보드 대신 화면 하단 숫자 패드. 계산대에서 직원이 바로 누른다.
  Widget _keypad() => PinKeypad(
        disabled: _isLoading || _locked,
        onDigit: _onDigit,
        onBackspace: _onBackspace,
      );
}
