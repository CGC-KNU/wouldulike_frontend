import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:new1/config/analytics_events.dart';
import 'package:new1/config/screen_ids.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/utils/analytics_logger.dart';

/// 쿠폰 사용 · 스탬프 적립 직후 「한 줄 만족도」 (1214).
///
/// 물어볼지는 서버가 정한다(`GET /api/surveys/visit-feedback/`): 꺼져 있거나, 그 매장에서 방금 쓴
/// 기록이 없거나, 오늘 이미 답했으면 아무것도 띄우지 않는다. 문구·선택지도 서버에서 받는다 —
/// 앱을 다시 내지 않고 바꿀 수 있게.
///
/// 서버가 늦거나 실패하면 조용히 넘어간다. 쿠폰·스탬프 흐름을 막지 않는다.
/// 「다음에 할게요」로 닫아도 서버에 남겨 그날 그 매장은 다시 묻지 않는다(1214 결정 3).
/// 보내서 보상 쿠폰을 받았으면 true — 부른 화면이 쿠폰 목록을 새로 불러오게.
Future<bool> maybeAskVisitFeedback(
  BuildContext context, {
  required int restaurantId,
  String? restaurantName,
  required String trigger,
  String? couponCode,
}) async {
  if (restaurantId <= 0) return false;
  final form = await VisitFeedbackApi.check(restaurantId);
  if (form == null || !context.mounted) return false;
  AnalyticsLogger.logEvent(
    AnalyticsEvents.visitFeedbackShown,
    parameters: {
      AnalyticsEvents.paramRestaurantId: restaurantId,
      AnalyticsEvents.paramTrigger: trigger,
    },
  );
  final result = await showModalBottomSheet<VisitFeedbackResult>(
    context: context,
    useRootNavigator: true,
    routeSettings: const RouteSettings(name: ScreenIds.sheetVisitFeedback),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => VisitFeedbackSheet(
      form: form,
      restaurantId: restaurantId,
      restaurantName: restaurantName,
      trigger: trigger,
      couponCode: couponCode,
    ),
  );
  if (result == null) {
    unawaited(
        VisitFeedbackApi.skip(restaurantId: restaurantId, trigger: trigger));
    AnalyticsLogger.logEvent(
      AnalyticsEvents.visitFeedbackSkip,
      parameters: {
        AnalyticsEvents.paramRestaurantId: restaurantId,
        AnalyticsEvents.paramTrigger: trigger,
      },
    );
    return false;
  }
  return result.reward != null;
}

/// 보내서 받은 보상 쿠폰 (매장마다 한 달에 한 번, 24시간).
class VisitFeedbackReward {
  const VisitFeedbackReward({required this.title, this.restaurantName});
  final String title;
  final String? restaurantName;
}

class VisitFeedbackResult {
  const VisitFeedbackResult({this.reward});
  final VisitFeedbackReward? reward;
}

class VisitFeedbackOption {
  const VisitFeedbackOption(this.value, this.label);
  final String value;
  final String label;
}

class VisitFeedbackGroup {
  const VisitFeedbackGroup(this.label, this.options);
  final String label;
  final List<VisitFeedbackOption> options;
}

class VisitFeedbackForm {
  const VisitFeedbackForm({
    required this.title,
    required this.subtitle,
    required this.groups,
    required this.maxTags,
    required this.commentPlaceholder,
    this.rewardTitle,
    this.rewardHours = 24,
  });

  factory VisitFeedbackForm.fromJson(Map<String, dynamic> json) {
    final groups = <VisitFeedbackGroup>[];
    for (final g
        in (json['groups'] is List ? json['groups'] as List : const [])) {
      if (g is! Map) continue;
      final opts = <VisitFeedbackOption>[];
      for (final o
          in (g['options'] is List ? g['options'] as List : const [])) {
        if (o is! Map) continue;
        final value = o['value']?.toString().trim() ?? '';
        final label = o['label']?.toString().trim() ?? '';
        if (value.isNotEmpty && label.isNotEmpty) {
          opts.add(VisitFeedbackOption(value, label));
        }
      }
      if (opts.isNotEmpty) {
        groups.add(VisitFeedbackGroup(g['label']?.toString() ?? '', opts));
      }
    }
    final maxTags = int.tryParse('${json['max_tags'] ?? ''}') ?? 3;
    final reward = json['reward'];
    final rewardTitle =
        reward is Map ? reward['title']?.toString().trim() : null;
    return VisitFeedbackForm(
      title: json['title']?.toString() ?? '오늘 어땠어요?',
      subtitle: json['subtitle']?.toString() ?? '',
      groups: groups,
      maxTags: maxTags.clamp(1, 4),
      commentPlaceholder:
          json['comment_placeholder']?.toString() ?? '한 줄 더 남기기 (선택)',
      rewardTitle:
          (rewardTitle != null && rewardTitle.isNotEmpty) ? rewardTitle : null,
      rewardHours:
          reward is Map ? int.tryParse('${reward['hours'] ?? ''}') ?? 24 : 24,
    );
  }

  final String title;
  final String subtitle;
  final List<VisitFeedbackGroup> groups;
  final int maxTags;
  final String commentPlaceholder;

  /// 보내면 줄 그 매장 기본 쿠폰 혜택 이름. null 이면 보상 없음(이번 달 이미 받음 · 기본 쿠폰 없는 매장).
  final String? rewardTitle;
  final int rewardHours;

  /// 「오늘 {store} 어땠어요?」 — 매장 이름을 모르면 그 자리를 빼고 붙인다.
  String titleFor(String? store) {
    final name = store?.trim() ?? '';
    if (name.isEmpty) {
      return title.replaceAll('{store} ', '').replaceAll('{store}', '');
    }
    return title.replaceAll('{store}', name);
  }
}

class VisitFeedbackApi {
  VisitFeedbackApi._();

  static const String _path = '/api/surveys/visit-feedback/';

  /// 서버가 늦으면 묻지 않는다 — 결제가 끝난 뒤 한참 있다가 시트가 뜨면 어색하다.
  static const Duration _checkTimeout = Duration(seconds: 4);

  /// 물어봐야 하면 문항을, 아니면 null.
  static Future<VisitFeedbackForm?> check(int restaurantId) async {
    if (!await ApiClient.hasAccessToken()) return null;
    try {
      final res = await ApiClient.getWithoutThrow(
        _path,
        queryParameters: {'restaurant_id': '$restaurantId'},
      ).timeout(_checkTimeout);
      if (res.statusCode != 200) return null;
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      if (body is! Map || body['ask'] != true || body['form'] is! Map) {
        return null;
      }
      final form =
          VisitFeedbackForm.fromJson(Map<String, dynamic>.from(body['form']));
      return form.groups.isEmpty ? null : form;
    } catch (e) {
      if (kDebugMode) debugPrint('[VisitFeedback] check 실패: $e');
      return null;
    }
  }

  /// 보내기. 실패면 null, 성공이면 받은 보상(없으면 reward null).
  static Future<VisitFeedbackResult?> submit({
    required int restaurantId,
    required String trigger,
    required List<String> tags,
    required String comment,
    String? couponCode,
  }) async {
    String version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    try {
      final res = await ApiClient.postWithoutThrow(
        _path,
        body: {
          'restaurant_id': restaurantId,
          'trigger': trigger,
          'tags': tags,
          'comment': comment,
          if (couponCode != null && couponCode.isNotEmpty)
            'coupon_code': couponCode,
          'app_version': version,
        },
      );
      // 409 = 오늘 이미 남김. 손님 입장에선 보낸 것과 같다.
      if (res.statusCode == 409) return const VisitFeedbackResult();
      if (res.statusCode != 201) return null;
      final body = jsonDecode(utf8.decode(res.bodyBytes));
      final reward = body is Map ? body['reward'] : null;
      if (reward is Map && (reward['title']?.toString() ?? '').isNotEmpty) {
        return VisitFeedbackResult(
          reward: VisitFeedbackReward(
            title: reward['title'].toString(),
            restaurantName: reward['restaurant_name']?.toString(),
          ),
        );
      }
      return const VisitFeedbackResult();
    } catch (e) {
      if (kDebugMode) debugPrint('[VisitFeedback] submit 실패: $e');
      return null;
    }
  }

  /// 「다음에 할게요」 — 그날 그 매장은 다시 묻지 않게 남긴다. 실패해도 그냥 넘어간다.
  static Future<void> skip({
    required int restaurantId,
    required String trigger,
  }) async {
    try {
      await ApiClient.postWithoutThrow(
        _path,
        body: {
          'restaurant_id': restaurantId,
          'trigger': trigger,
          'skipped': true,
        },
      );
    } catch (e) {
      if (kDebugMode) debugPrint('[VisitFeedback] skip 실패: $e');
    }
  }
}

class VisitFeedbackSheet extends StatefulWidget {
  const VisitFeedbackSheet({
    super.key,
    required this.form,
    required this.restaurantId,
    required this.trigger,
    this.restaurantName,
    this.couponCode,
  });

  final VisitFeedbackForm form;
  final int restaurantId;
  final String? restaurantName;
  final String trigger;
  final String? couponCode;

  @override
  State<VisitFeedbackSheet> createState() => _VisitFeedbackSheetState();
}

class _VisitFeedbackSheetState extends State<VisitFeedbackSheet> {
  static const Color _primary = Color(0xFF4F46E5);
  static const Color _ink = Color(0xFF191F28);
  static const Color _sub = Color(0xFF8B95A1);
  static const Color _line = Color(0xFFE5E7EF);
  static const Color _red = Color(0xFFE11D48);

  final List<String> _picked = [];
  final TextEditingController _comment = TextEditingController();
  bool _sending = false;
  bool _done = false;
  VisitFeedbackReward? _reward;
  String? _error;

  bool get _canSend =>
      !_sending && (_picked.isNotEmpty || _comment.text.trim().isNotEmpty);

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _toggle(String value) {
    if (_sending || _done) return;
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_picked.contains(value)) {
        _picked.remove(value);
      } else if (_picked.length < widget.form.maxTags) {
        _picked.add(value);
      } else {
        _error = '${widget.form.maxTags}개까지 고를 수 있어요';
      }
    });
  }

  Future<void> _send() async {
    if (!_canSend) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    final comment = _comment.text.trim();
    final result = await VisitFeedbackApi.submit(
      restaurantId: widget.restaurantId,
      trigger: widget.trigger,
      tags: List.of(_picked),
      comment: comment,
      couponCode: widget.couponCode,
    );
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _sending = false;
        _error = '보내지 못했어요. 잠시 뒤 다시 눌러 주세요.';
      });
      return;
    }
    AnalyticsLogger.logEvent(
      AnalyticsEvents.visitFeedbackSubmit,
      parameters: {
        AnalyticsEvents.paramRestaurantId: widget.restaurantId,
        AnalyticsEvents.paramTrigger: widget.trigger,
        // 본문은 GA4 에 보내지 않는다 — 고른 코드와 글 유무만.
        AnalyticsEvents.paramTags: _picked.join(','),
        AnalyticsEvents.paramHasComment: comment.isEmpty ? 0 : 1,
        AnalyticsEvents.paramReward: result.reward == null ? 0 : 1,
      },
    );
    setState(() {
      _sending = false;
      _done = true;
      _reward = result.reward;
    });
    // 쿠폰을 받았으면 무엇을 받았는지 읽을 시간을 조금 더 준다
    await Future<void>.delayed(
      Duration(milliseconds: result.reward == null ? 1100 : 2400),
    );
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _done ? _thanks() : _formBody(),
          ),
        ),
      ),
    );
  }

  Widget _thanks() {
    final reward = _reward;
    return SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              reward == null
                  ? Icons.favorite_rounded
                  : Icons.confirmation_number_rounded,
              color: _primary,
              size: 36,
            ),
            const SizedBox(height: 12),
            Text(
              reward == null ? '고마워요! 잘 전해 둘게요' : '고마워요! 쿠폰이 도착했어요',
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: _ink,
              ),
            ),
            if (reward != null) ...[
              const SizedBox(height: 6),
              Text(
                '${reward.title} · ${widget.form.rewardHours}시간 안에 쓸 수 있어요\n쿠폰함에서 확인하세요',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  height: 1.5,
                  color: _sub,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _formBody() {
    final form = widget.form;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            form.titleFor(widget.restaurantName),
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: _ink,
            ),
          ),
          if (form.subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              form.subtitle,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: _sub,
              ),
            ),
          ],
          if (form.rewardTitle != null) ...[
            const SizedBox(height: 12),
            _rewardBanner(form.rewardTitle!, form.rewardHours),
          ],
          for (final group in form.groups) ...[
            const SizedBox(height: 16),
            if (group.label.isNotEmpty) ...[
              Text(
                group.label,
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: _sub,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final o in group.options) _chip(o)],
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _comment,
            enabled: !_sending,
            maxLength: 100,
            maxLines: 1,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) => _send(),
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 14,
              color: _ink,
            ),
            decoration: InputDecoration(
              hintText: form.commentPlaceholder,
              hintStyle: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 14,
                color: _sub,
              ),
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF6F6FA),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: _red,
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _canSend ? _send : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: _primary,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xFFC7C3F5),
                disabledForegroundColor: Colors.white,
                minimumSize: const Size.fromHeight(50),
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
              child: _sending
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('보내기'),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: const Text(
                '다음에 할게요',
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _sub,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _rewardBanner(String title, int hours) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFEEEDFC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.confirmation_number_rounded,
              color: _primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: '보내면 이 매장 쿠폰을 드려요\n'),
                  TextSpan(
                    text: '$title · $hours시간',
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 12.5,
                      color: Color(0xFF6B6F9A),
                    ),
                  ),
                ],
              ),
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                height: 1.45,
                color: _primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(VisitFeedbackOption o) {
    final on = _picked.contains(o.value);
    return GestureDetector(
      onTap: () => _toggle(o.value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: on ? _primary : Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: on ? _primary : _line, width: 1.2),
        ),
        child: Text(
          o.label,
          style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            fontWeight: on ? FontWeight.w700 : FontWeight.w600,
            color: on ? Colors.white : _ink,
          ),
        ),
      ),
    );
  }
}
