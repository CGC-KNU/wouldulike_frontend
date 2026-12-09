import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../services/affiliate_service.dart';
import '../utils/analytics_logger.dart';
import 'benefit_widgets.dart';
import 'external_benefit_screen.dart';
import 'hub_benefit.dart';

/// 우리 파트너 매장 정보 — 이벤트 탭(HomeContent)이 이미 불러 둔 값을 넘겨받는다.
class PartnerBenefitInfo {
  const PartnerBenefitInfo({
    required this.restaurants,
    required this.isInProgress,
    required this.stampLabel,
    required this.couponLabel,
    required this.onOpen,
    required this.onOpenCouncilMatch,
  });

  final List<AffiliateRestaurantSummary> restaurants;
  final bool Function(AffiliateRestaurantSummary) isInProgress;
  final String Function(AffiliateRestaurantSummary) stampLabel;
  final String Function(int restaurantId) couponLabel;

  /// 매장 상세 시트(지금 쓰는 것)
  final void Function(AffiliateRestaurantSummary) onOpen;

  /// 학생회 제휴 가게가 우리 매장일 때 ③ 시트
  final void Function(HubBenefit, AffiliateRestaurantSummary) onOpenCouncilMatch;

  AffiliateRestaurantSummary? byId(int? id) {
    if (id == null) return null;
    for (final r in restaurants) {
      if (r.id == id) return r;
    }
    return null;
  }
}

/// 혜택 탭 본문(목업 ① 4~9번). 배너 블록 아래에 붙는다.
class BenefitHubSections extends StatefulWidget {
  const BenefitHubSections({
    super.key,
    required this.feed,
    required this.campus,
    required this.college,
    required this.partners,
    required this.wouldulikeSection,
    required this.onPickCollege,
    this.now,
  });

  final BenefitHubFeed feed;
  final String? campus;
  final String? college;
  final PartnerBenefitInfo partners;

  /// 목업 ⑧ 「현재 진행 중인 우주라이크 혜택」 — 이벤트 탭에 있던 섹션 그대로.
  final Widget wouldulikeSection;
  final VoidCallback onPickCollege;

  /// 테스트에서 날짜를 고정할 때.
  final DateTime? now;

  @override
  State<BenefitHubSections> createState() => _BenefitHubSectionsState();
}

/// 학생회 칸에서 「총학」 칩을 고른 상태.
const _schoolWide = '\u0000school';

class _BenefitHubSectionsState extends State<BenefitHubSections> {
  BenefitCategory? _category;
  String? _councilTab;
  StudentScope? _brandScope;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void didUpdateWidget(BenefitHubSections old) {
    super.didUpdateWidget(old);
    if (old.college != widget.college || old.campus != widget.campus) {
      _councilTab = null;
    }
  }

  bool _inCategory(HubBenefit b) => _category == null || b.category == _category;

  void _logClick(HubBenefit b, String section, int position) {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitCardClick, parameters: {
      AnalyticsEvents.paramBenefitId: b.id,
      AnalyticsEvents.paramBenefitOrigin: b.origin.wire,
      AnalyticsEvents.paramListName: section,
      AnalyticsEvents.paramPosition: position,
    });
  }

  /// 줄 · 카드를 눌렀을 때: 학생회 제휴가 우리 매장이면 ③ 시트, 아니면 ② 상세.
  void _open(HubBenefit b, String section, int position) {
    _logClick(b, section, position);
    final partner = widget.partners.byId(b.restaurantId);
    if (b.origin == BenefitOrigin.council && partner != null) {
      widget.partners.onOpenCouncilMatch(b, partner);
      return;
    }
    ExternalBenefitScreen.open(context, b);
  }

  Future<void> _outlink(HubBenefit b, String section, int position) async {
    _logClick(b, section, position);
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitOutlink, parameters: {
      AnalyticsEvents.paramBenefitId: b.id,
      AnalyticsEvents.paramBenefitOrigin: b.origin.wire,
      AnalyticsEvents.paramHasResult: b.outUrl != null,
    });
    final uri = b.outUrl == null ? null : Uri.tryParse(b.outUrl!);
    if (uri == null) {
      ExternalBenefitScreen.open(context, b);
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _openList(String title, List<HubBenefit> items, String section,
      Widget Function(HubBenefit, int, String) row) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: Text(title,
              style: benefitText(17, FontWeight.w700, BenefitColors.title)),
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          scrolledUnderElevation: 0,
          elevation: 0,
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          itemCount: items.length,
          itemBuilder: (_, i) => row(items[i], i, '${section}_all'),
        ),
      ),
    ));
  }

  // ===== 4. 지금 쓰기 좋은 혜택 =====
  Widget _goodNow(TermBand? term) {
    final partners = widget.partners;
    // 우리 매장이 맨 앞(목업 ① 4번). 진행 중(쿠폰 · 스탬프 있음)인 곳만, 두 곳까지.
    final ours = [
      for (final r in partners.restaurants)
        if (partners.isInProgress(r)) r,
    ].take(2).toList();
    final hub = widget.feed.goodNow(widget.campus, widget.college, _now);
    if (ours.isEmpty && hub.isEmpty) return const SizedBox.shrink();
    final title = '${term?.shortName ?? '지금'}에 쓰기 좋은 혜택';
    final cards = <Widget>[
      for (final r in ours)
        BenefitMiniCard(
          badge: '우주라이크',
          title: r.name,
          description:
              '${partners.couponLabel(r.id)}\n${partners.stampLabel(r)}',
          buttonLabel: '사용하기',
          imageUrl: r.imageUrls.isEmpty ? null : r.imageUrls.first,
          emoji: '🍽️',
          highlighted: true,
          onTap: () => partners.onOpen(r),
        ),
      for (final (i, b) in hub.indexed)
        BenefitMiniCard(
          badge: _badgeFor(b),
          badgeColor: b.origin == BenefitOrigin.council
              ? BenefitColors.teal
              : const Color(0xB8111827),
          title: b.title,
          description: [
            b.summary,
            BenefitPeriod.of(b, _now).label,
          ].join('\n'),
          buttonLabel: b.origin == BenefitOrigin.council ? '조건 보기' : '받기 ↗',
          emoji: b.emoji,
          imageUrl: b.imageUrl,
          filledButton: false,
          onTap: () => _open(b, 'good_now', ours.length + i),
        ),
    ];
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: title,
            moreLabel: hub.length > 3 ? '전체' : null,
            onMore: () => _openList(title, hub, 'good_now', _plainRow),
          ),
          SizedBox(
            height: 236,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: cards.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => cards[i],
            ),
          ),
        ],
      ),
    );
  }

  String _badgeFor(HubBenefit b) => switch (b.origin) {
        BenefitOrigin.council =>
          b.college == null ? '총학 제휴' : '${shortCollege(b.college!)} 제휴',
        BenefitOrigin.brand => b.provider ?? '전국',
        BenefitOrigin.publicSupport => '청년 지원',
      };

  // ===== 5. 카테고리 칩 =====
  Widget _chips() {
    final options = <(BenefitCategory?, String)>[
      (null, '전체'),
      for (final c in BenefitCategory.values) (c, c.label),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: options.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final (value, label) = options[i];
            return BenefitChip(
              label: label,
              selected: value == _category,
              onTap: () => setState(() => _category = value),
            );
          },
        ),
      ),
    );
  }

  // ===== 6. 학생회 제휴 =====
  List<HubBenefit> _sortCouncil(List<HubBenefit> list) {
    // 우리 매장 → 기간 있는 것 → 기간 글에 없음 (실데이터판 정렬과 같다)
    int rank(HubBenefit b) {
      if (widget.partners.byId(b.restaurantId) != null) return 0;
      return BenefitPeriod.of(b, _now).kind == PeriodKind.unknown ? 2 : 1;
    }

    final indexed = list.indexed.toList()
      ..sort((a, b) {
        final d = rank(a.$2) - rank(b.$2);
        return d != 0 ? d : a.$1 - b.$1;
      });
    return [for (final e in indexed) e.$2];
  }

  Widget _councilRow(HubBenefit b, int i, String section) {
    final partner = widget.partners.byId(b.restaurantId);
    final p = BenefitPeriod.of(b, _now);
    return BenefitRow(
      benefit: b,
      onTap: () => _open(b, section, i),
      tags: [
        if (partner != null)
          const BenefitTag('우주라이크 쿠폰도', tone: BenefitTagTone.wouldulike),
        if (b.verifyMethod != null) BenefitTag(b.verifyMethod!),
        BenefitTag(p.label,
            tone: p.isUrgent ? BenefitTagTone.due : BenefitTagTone.plain),
      ],
    );
  }

  Widget _council() {
    final campus = widget.campus;
    if (campus == null) return const SizedBox.shrink();
    final college = widget.college;
    final mine = college == null
        ? const <HubBenefit>[]
        : widget.feed.council(campus, college, _now);
    final school = widget.feed.council(campus, null, _now);
    if (mine.isEmpty && school.isEmpty && college != null) {
      return _Section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BenefitSectionHeader(title: '$campus 학생회 제휴'),
            Text('$college 학생회 제휴는 모으는 중이에요',
                style: benefitText(13.5, FontWeight.w600, BenefitColors.muted)),
          ],
        ),
      );
    }
    if (mine.isEmpty && school.isEmpty) {
      return _Section(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BenefitSectionHeader(title: '$campus 학생회 제휴'),
            Text('$campus 학생회 제휴는 모으는 중이에요',
                style: benefitText(13.5, FontWeight.w600, BenefitColors.muted)),
          ],
        ),
      );
    }

    final tab = _councilTab ?? (mine.isNotEmpty ? college! : _schoolWide);
    final source = tab == _schoolWide ? school : mine;
    final list = _sortCouncil(source.where(_inCategory).toList());
    final total = mine.length + school.length;
    final label = tab == _schoolWide ? '총학' : tab;
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: '$campus 학생회 제휴',
            moreLabel: '$total곳',
            onMore: () => _openList('$campus 학생회 제휴',
                _sortCouncil([...mine, ...school]), 'council', _councilRow),
          ),
          BenefitSegment<String>(
            options: [
              if (college != null && mine.isNotEmpty)
                (college, '$college ${mine.length}'),
              if (school.isNotEmpty) (_schoolWide, '총학 ${school.length}'),
            ],
            selected: tab,
            onSelect: (v) => setState(() => _councilTab = v),
          ),
          if (college == null) _collegePrompt(),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('이 분류의 제휴가 없어요',
                  style:
                      benefitText(13.5, FontWeight.w600, BenefitColors.muted)),
            ),
          for (final (i, b) in list.take(3).indexed)
            _councilRow(b, i, 'council'),
          if (list.length > 3)
            BenefitOutlineButton(
              label: '$label 제휴 ${list.length}곳 모두 보기',
              onTap: () => _openList(
                  '$campus $label 제휴', list, 'council', _councilRow),
            ),
        ],
      ),
    );
  }

  Widget _collegePrompt() {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Material(
        color: BenefitColors.tealBg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: widget.onPickCollege,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text('단과대를 고르면 우리 단과대 제휴가 보여요',
                      style: benefitText(
                          13, FontWeight.w700, BenefitColors.teal)),
                ),
                Text('고르기 ›',
                    style: benefitText(13, FontWeight.w700, BenefitColors.teal)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ===== 7. 대학생 혜택 · 전국 =====
  Widget _brandRow(HubBenefit b, int i, String section) {
    return BenefitRow(
      benefit: b,
      onTap: () => _open(b, section, i),
      trailing: BenefitGetButton(
          label: '받기 ↗', onTap: () => _outlink(b, section, i)),
      tags: [
        if (b.studentScope != StudentScope.anyone)
          BenefitTag(b.studentScope.label,
              tone: b.studentScope == StudentScope.studentOnly
                  ? BenefitTagTone.student
                  : BenefitTagTone.plain),
        if (b.provider != null) BenefitTag(b.provider!),
        periodTag(b, _now),
      ],
    );
  }

  Widget _plainRow(HubBenefit b, int i, String section) =>
      b.origin == BenefitOrigin.council
          ? _councilRow(b, i, section)
          : _brandRow(b, i, section);

  Widget _brand() {
    final all = widget.feed.brand(_now).where(_inCategory).toList();
    if (all.isEmpty) return const SizedBox.shrink();
    final list = _brandScope == null
        ? all
        : all.where((b) => b.studentScope == _brandScope).toList();
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: '대학생 혜택 · 전국',
            note: '${all.length}개',
            moreLabel: '전체',
            onMore: () =>
                _openList('대학생 혜택 · 전국', all, 'brand', _brandRow),
          ),
          BenefitSegment<StudentScope?>(
            options: const [
              (null, '전체'),
              (StudentScope.studentOnly, '학생 전용'),
              (StudentScope.studentOk, '학생도 가능'),
            ],
            selected: _brandScope,
            onSelect: (v) => setState(() => _brandScope = v),
          ),
          for (final (i, b) in list.take(4).indexed) _brandRow(b, i, 'brand'),
          if (list.length > 4)
            BenefitOutlineButton(
              label: '전국 혜택 ${list.length}개 모두 보기',
              onTap: () =>
                  _openList('대학생 혜택 · 전국', list, 'brand', _brandRow),
            ),
        ],
      ),
    );
  }

  // ===== 9. 청년 지원 · 대구 =====
  Widget _policyCard(HubBenefit b, int i, String section) {
    final p = BenefitPeriod.of(b, _now);
    final closed = p.kind == PeriodKind.closed;
    final sub = closed && b.nextRoundNotice != null
        ? b.nextRoundNotice!
        : b.summary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xFFE5E7EB)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: InkWell(
          onTap: () => _open(b, section, i),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.title,
                          style: benefitText(
                              14.5, FontWeight.w700, BenefitColors.ink,
                              height: 1.35)),
                      const SizedBox(height: 2),
                      Text(sub,
                          style: benefitText(
                              12.5, FontWeight.w500, BenefitColors.body,
                              height: 1.4)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (closed)
                  BenefitGetButton(
                    label: '🔔 알림 받기',
                    dark: true,
                    onTap: () {
                      _logClick(b, '${section}_alert', i);
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text('다음 접수 알림은 준비 중이에요')));
                    },
                  )
                else
                  BenefitTag(p.label,
                      tone: p.isUrgent
                          ? BenefitTagTone.due
                          : BenefitTagTone.plain),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _publicSupport() {
    // 청년 지원은 그 자체가 칩 하나라, 다른 분류를 고르면 숨긴다.
    if (_category != null && _category != BenefitCategory.youth) {
      return const SizedBox.shrink();
    }
    final list = widget.feed.publicSupport(_now);
    if (list.isEmpty) return const SizedBox.shrink();
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: '청년 지원 · 대구',
            moreLabel: '전체 ${list.length}',
            onMore: () =>
                _openList('청년 지원 · 대구', list, 'public', _policyCard),
          ),
          for (final (i, b) in list.take(3).indexed) _policyCard(b, i, 'public'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final term = widget.feed.termFor(widget.campus, _now);
    final onlyYouth = _category == BenefitCategory.youth;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _goodNow(term),
        _chips(),
        if (!onlyYouth) _council(),
        if (!onlyYouth) _brand(),
        if (_category == null)
          _Section(child: widget.wouldulikeSection),
        _publicSupport(),
        if (widget.feed.isSample)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Center(
              child: Text('외부 혜택은 샘플이에요 · 세틀라이트 허브 연동 전',
                  style: benefitText(11.5, FontWeight.w600,
                      const Color(0xFF9CA3AF))),
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(top: 26), child: child);
}

/// 「공과대학」 → 「공대」, 「IT대학」 → 「IT대」 (카드 배지가 좁다).
String shortCollege(String college) {
  const fixed = {'공과대학': '공대', '사범대학': '사범대', '약학대학': '약대', '의과대학': '의대'};
  final f = fixed[college];
  if (f != null) return f;
  if (college.endsWith('대학')) {
    return '${college.substring(0, college.length - 2)}대';
  }
  return college;
}
