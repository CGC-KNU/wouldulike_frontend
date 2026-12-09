import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../services/affiliate_service.dart';
import '../services/coupon_service.dart';
import '../utils/analytics_logger.dart';
import 'benefit_widgets.dart';
import 'hub_benefit.dart';

Widget _handle() => Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
            color: const Color(0xFFD1D5DB),
            borderRadius: BorderRadius.circular(2)),
      ),
    );

/// 목업 ③ — 학생회 제휴 가게가 우리 파트너 매장일 때. 제휴와 우리 혜택을 한 시트에.
class CouncilStoreSheet extends StatelessWidget {
  const CouncilStoreSheet({
    super.key,
    required this.benefit,
    required this.restaurant,
    required this.coupons,
    required this.stamp,
    required this.requiresLogin,
    required this.onOpenStore,
  });

  final HubBenefit benefit;
  final AffiliateRestaurantSummary restaurant;

  /// 이 매장에서 쓸 수 있는 내 쿠폰
  final List<UserCoupon> coupons;
  final StampStatus? stamp;
  final bool requiresLogin;

  /// 「가게 보기」 — 지금 쓰는 매장 상세 시트를 연다.
  final VoidCallback onOpenStore;

  static Future<void> show(BuildContext context, CouncilStoreSheet sheet) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => sheet,
    );
  }

  String get _councilHead =>
      benefit.college == null ? '총학생회 제휴' : '${benefit.college} 학생회 제휴';

  String get _councilNote {
    final parts = <String>[
      if (benefit.verifyMethod != null) benefit.verifyMethod!,
      switch (BenefitPeriod.of(benefit, DateTime.now()).kind) {
        PeriodKind.unknown => '기간은 글에 없음',
        _ => BenefitPeriod.of(benefit, DateTime.now()).label,
      },
    ];
    return parts.join(' · ');
  }

  String? get _sourceNote {
    final checked = benefit.checkedAt;
    final parts = <String>[
      if (benefit.sourceLabel != null) '출처 ${benefit.sourceLabel}',
      if (checked != null) '${checked.month}/${checked.day} 확인',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final sub = [
      if (restaurant.address.trim().isNotEmpty)
        restaurant.address.replaceFirst(RegExp(r'^대구(광역시)?\s*'), ''),
      if (restaurant.category.trim().isNotEmpty) restaurant.category,
    ].join(' · ');
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _handle(),
            Text(restaurant.name,
                style: benefitText(20, FontWeight.w800, BenefitColors.title,
                    letterSpacing: -0.5)),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(sub,
                  style: benefitText(13.5, FontWeight.w500, BenefitColors.muted,
                      height: 1.5)),
            ],
            // ① 학생회 제휴 칸 — 출처 · 확인일을 꼭 붙인다(임기가 바뀌면 사라지는 일이 많다).
            _Box(
              color: BenefitColors.tealBg,
              head: _councilHead,
              headColor: BenefitColors.teal,
              children: [
                Text(benefit.summary,
                    style: benefitText(15, FontWeight.w700, BenefitColors.ink,
                        height: 1.45)),
                const SizedBox(height: 6),
                Text(
                  [_councilNote, if (_sourceNote != null) _sourceNote!]
                      .join('\n'),
                  style: benefitText(12.5, FontWeight.w600, BenefitColors.muted,
                      height: 1.5),
                ),
              ],
            ),
            // ② 우주라이크 혜택 칸 — 쿠폰 카드(#192132)와 스탬프 판.
            _Box(
              color: BenefitColors.lavender,
              head: '우주라이크 혜택 · 같이 쓸 수 있어요',
              headColor: BenefitColors.primary,
              children: [
                if (requiresLogin)
                  Text('로그인하면 내 쿠폰 · 스탬프가 보여요',
                      style: benefitText(
                          13, FontWeight.w600, BenefitColors.muted))
                else ...[
                  for (final c in coupons.take(2)) _Ticket(coupon: c),
                  if (coupons.isEmpty)
                    Text('가게 화면에서 받을 수 있는 쿠폰을 확인해 보세요',
                        style: benefitText(
                            13, FontWeight.w600, BenefitColors.muted)),
                  if (stamp != null && stamp!.target > 0) ...[
                    const SizedBox(height: 12),
                    _StampDots(current: stamp!.current, target: stamp!.target),
                    const SizedBox(height: 8),
                    Text(
                        '스탬프 ${stamp!.current}/${stamp!.target} · ${stamp!.target}개 모으면 보상',
                        style: benefitText(
                            12.5, FontWeight.w600, BenefitColors.muted)),
                  ],
                ],
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(context).pop();
                  onOpenStore();
                },
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1F1D3D),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('가게 보기',
                    style: benefitText(16, FontWeight.w700, Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    required this.color,
    required this.head,
    required this.headColor,
    required this.children,
  });

  final Color color;
  final String head;
  final Color headColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration:
          BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(head, style: benefitText(12.5, FontWeight.w800, headColor)),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket({required this.coupon});

  final UserCoupon coupon;

  @override
  Widget build(BuildContext context) {
    final expires = coupon.expiresAt;
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
          color: const Color(0xFF192132),
          borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('쿠폰',
                    style: benefitText(
                        11, FontWeight.w700, const Color(0xFFE1B53E))),
                const SizedBox(height: 2),
                Text(coupon.benefit?.resolvedTitle ?? '우주라이크 쿠폰',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: benefitText(18, FontWeight.w800, Colors.white)),
                if (expires != null)
                  Text('${expires.month}/${expires.day}까지',
                      style: benefitText(
                          12, FontWeight.w600, const Color(0xFFB8BCC8))),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: Text('보유',
                style: benefitText(12, FontWeight.w800, const Color(0xFF192132))),
          ),
        ],
      ),
    );
  }
}

class _StampDots extends StatelessWidget {
  const _StampDots({required this.current, required this.target});

  final int current;
  final int target;

  @override
  Widget build(BuildContext context) {
    final n = target.clamp(1, 12);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i < n; i++)
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < current ? BenefitColors.indigo : Colors.white,
              border: i < current
                  ? null
                  : Border.all(color: const Color(0xFFD5D7F5), width: 1.5),
            ),
          ),
      ],
    );
  }
}

/// 목업 ④ — 단과대 고르기. 처음 들어올 때 한 번, 그리고 앱바 칩을 누르면.
/// 돌려주는 값: 고른 단과대(저장하기), null(나중에 · 닫음).
class CollegePickerSheet extends StatefulWidget {
  const CollegePickerSheet({
    super.key,
    required this.campus,
    required this.colleges,
    required this.counts,
    required this.current,
  });

  final String campus;
  final List<String> colleges;

  /// 단과대 → 지금 받을 수 있는 제휴 수
  final Map<String, int> counts;
  final String? current;

  static Future<String?> show(BuildContext context, CollegePickerSheet sheet) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => sheet,
    );
  }

  @override
  State<CollegePickerSheet> createState() => _CollegePickerSheetState();
}

class _CollegePickerSheetState extends State<CollegePickerSheet> {
  static const _firstShown = 4;
  late String? _picked = widget.current;
  bool _expanded = false;

  /// 제휴가 많은 단과대부터(목업은 공대 · IT · 사범 · 약학 순). 같으면 원래 순서.
  late final List<String> _ordered = () {
    final list = List<String>.from(widget.colleges);
    final index = {for (var i = 0; i < list.length; i++) list[i]: i};
    list.sort((a, b) {
      final d = (widget.counts[b] ?? 0) - (widget.counts[a] ?? 0);
      return d != 0 ? d : index[a]! - index[b]!;
    });
    return list;
  }();

  void _close(String? value, String result) {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitCollegeSelect, parameters: {
      AnalyticsEvents.paramResult: result,
      if (value != null && value.isNotEmpty) AnalyticsEvents.paramCollege: value,
    });
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _expanded ? _ordered : _ordered.take(_firstShown).toList();
    final hidden = _ordered.length - shown.length;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _handle(),
              Text('어느 단과대 학생이에요?',
                  style: benefitText(20, FontWeight.w800, BenefitColors.title,
                      letterSpacing: -0.5)),
              const SizedBox(height: 4),
              Text('학생회 제휴는 단과대마다 달라요.\n고르면 우리 단과대 제휴부터 보여 드려요.',
                  style: benefitText(13.5, FontWeight.w500, BenefitColors.muted,
                      height: 1.5)),
              const SizedBox(height: 8),
              if (_ordered.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('${widget.campus} 단과대 목록은 만드는 중이에요',
                      style: benefitText(
                          14, FontWeight.w600, BenefitColors.muted)),
                ),
              for (final c in shown)
                InkWell(
                  onTap: () => setState(() => _picked = c),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: const BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: BenefitColors.line))),
                    child: Row(
                      children: [
                        Text(c,
                            style: benefitText(
                                15,
                                FontWeight.w700,
                                _picked == c
                                    ? BenefitColors.primary
                                    : BenefitColors.ink)),
                        const SizedBox(width: 6),
                        Text(
                            (widget.counts[c] ?? 0) > 0
                                ? '제휴 ${widget.counts[c]}'
                                : '준비 중',
                            style: benefitText(
                                12, FontWeight.w600, BenefitColors.faint)),
                        const Spacer(),
                        Icon(
                          _picked == c
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: _picked == c
                              ? BenefitColors.primary
                              : const Color(0xFFD1D5DB),
                        ),
                      ],
                    ),
                  ),
                ),
              if (hidden > 0)
                TextButton(
                  onPressed: () => setState(() => _expanded = true),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: Text('단과대 더 보기 ($hidden곳) ⌄',
                      style: benefitText(
                          14, FontWeight.w600, BenefitColors.faint)),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _picked == null
                      ? null
                      : () => _close(_picked, 'saved'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F1D3D),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('저장하기',
                      style: benefitText(16, FontWeight.w700, Colors.white)),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: () => _close(null, 'later'),
                  child: Text('나중에 할게요',
                      style: benefitText(
                          14, FontWeight.w600, BenefitColors.faint)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 학사력 띠를 누르면 뜨는 시트 — 이 학교의 남은 학사 일정.
class AcademicCalendarSheet extends StatelessWidget {
  const AcademicCalendarSheet(
      {super.key, required this.calendar, required this.now});

  final AcademicCalendar calendar;
  final DateTime now;

  static Future<void> show(BuildContext context, AcademicCalendarSheet sheet) {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitCalendarOpen, parameters: {
      AnalyticsEvents.paramCampus: sheet.calendar.campus,
    });
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => sheet,
    );
  }

  Future<void> _openSource() async {
    final uri = Uri.tryParse(calendar.sourceUrl ?? '');
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final events = calendar.upcoming(now);
    final checked = calendar.checkedAt;
    final source = [
      if (calendar.sourceLabel != null) calendar.sourceLabel!,
      if (checked != null) '${checked.month}/${checked.day} 확인',
    ].join(' · ');
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _handle(),
              Text('${calendar.campus} 학사 일정',
                  style: benefitText(20, FontWeight.w800, BenefitColors.title,
                      letterSpacing: -0.5)),
              const SizedBox(height: 4),
              Text(
                  '${calendar.termLabel ?? '이번 학기'} 남은 일정이에요.\n'
                  '시기에 맞는 혜택을 위에서 먼저 보여 드려요.',
                  style: benefitText(13.5, FontWeight.w500, BenefitColors.muted,
                      height: 1.5)),
              const SizedBox(height: 6),
              for (final e in events) _AcademicRow(event: e, now: now),
              if (source.isNotEmpty) ...[
                const SizedBox(height: 14),
                InkWell(
                  onTap: calendar.sourceUrl == null ? null : _openSource,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                        '출처 · $source${calendar.sourceUrl == null ? '' : ' ↗'}',
                        style: benefitText(
                            12, FontWeight.w600, BenefitColors.faint)),
                  ),
                ),
                Text('날짜는 학교 사정으로 바뀔 수 있어요. 학교 공지가 우선이에요.',
                    style: benefitText(12, FontWeight.w500, BenefitColors.faint,
                        height: 1.5)),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F1D3D),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('닫기',
                      style: benefitText(16, FontWeight.w700, Colors.white)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AcademicRow extends StatelessWidget {
  const _AcademicRow({required this.event, required this.now});

  final AcademicEvent event;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final status = event.statusLabel(now);
    final today = DateTime(now.year, now.month, now.day);
    // 진행 중이거나 일주일 안이면 빨강, 그 뒤는 회색.
    final soon = event.ongoing(now) ||
        event.startsOn.difference(today).inDays <= 7;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: BenefitColors.line))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title,
                    style: benefitText(15, FontWeight.w700, BenefitColors.ink)),
                const SizedBox(height: 3),
                Text(event.dateLabel,
                    style: benefitText(
                        13, FontWeight.w600, BenefitColors.body)),
                if (event.note != null) ...[
                  const SizedBox(height: 2),
                  Text(event.note!,
                      style: benefitText(
                          12, FontWeight.w500, BenefitColors.faint,
                          height: 1.4)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
                color: soon ? BenefitColors.dueBg : const Color(0xFFF2F3F5),
                borderRadius: BorderRadius.circular(99)),
            child: Text(status,
                style: benefitText(12, FontWeight.w800,
                    soon ? BenefitColors.due : BenefitColors.muted)),
          ),
        ],
      ),
    );
  }
}
