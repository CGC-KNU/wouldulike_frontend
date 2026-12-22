import 'package:flutter/material.dart';

import '../services/affiliate_service.dart';
import 'benefit_widgets.dart';
import 'damoa_widgets.dart';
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

  /// 학생회 제휴 가게가 우리 매장일 때 ③ 시트. 허브에 restaurant_id 가 생기면 쓰인다.
  final void Function(HubBenefit, AffiliateRestaurantSummary) onOpenCouncilMatch;

  AffiliateRestaurantSummary? byId(int? id) {
    if (id == null) return null;
    for (final r in restaurants) {
      if (r.id == id) return r;
    }
    return null;
  }
}

/// 「다모아」 본문(목업 다모아_목업_1220). 위에서부터:
///   오늘의 추천(허브 순서 앞쪽) → 우리 매장 쿠폰 → 내 단과대 제휴(있을 때만) → 카테고리 칩 + 묶음별 목록.
/// 학사력 띠 · 미션 띠는 이 위에서 HomeContent 가 그린다.
///
/// 순서는 허브 것 그대로 — 묶음 안에서도 다시 정렬하지 않는다(허브 12/22).
/// 다른 단과대 학생회 제휴만 거른다(내 단과대 것이 아니면 받을 수 없어서).
class BenefitHubSections extends StatefulWidget {
  const BenefitHubSections({
    super.key,
    required this.feed,
    required this.campus,
    required this.college,
    required this.partners,
    required this.wouldulikeSection,
    required this.onPickCollege,
    this.loading = false,
    this.onRetry,
    this.now,
  });

  final BenefitHubFeed feed;
  final String? campus;
  final String? college;
  final PartnerBenefitInfo partners;

  /// 「우리 매장 쿠폰」 — 이벤트 탭에 있던 섹션 그대로.
  final Widget wouldulikeSection;
  final VoidCallback onPickCollege;

  /// 처음 받는 중(아직 아무것도 없음).
  final bool loading;

  /// 못 받았을 때 「다시 시도」.
  final VoidCallback? onRetry;

  /// 테스트에서 날짜를 고정할 때.
  final DateTime? now;

  @override
  State<BenefitHubSections> createState() => _BenefitHubSectionsState();
}

class _BenefitHubSectionsState extends State<BenefitHubSections> {
  /// 고른 묶음 키. null 이면 「전체」.
  String? _group;

  static const int recoCount = 10;
  static const int rowsPerGroup = 3;
  static const int rowsInChip = 20;

  DateTime get _now => widget.now ?? DateTime.now();

  /// 다른 단과대 학생회 제휴는 뺀다. 단과대를 안 골랐으면 학교 전체(총학) 것만.
  bool _forMe(HubBenefit b) =>
      b.origin != BenefitOrigin.council || b.college == null || b.college == widget.college;

  List<HubBenefit> _mine(List<HubBenefit> list) => [for (final b in list) if (_forMe(b)) b];

  void _open(HubBenefit b, String list, int position) {
    final partner = widget.partners.byId(b.restaurantId);
    if (b.origin == BenefitOrigin.council && partner != null) {
      widget.partners.onOpenCouncilMatch(b, partner);
      return;
    }
    DamoaDetailSheet.show(context, b, list: list, position: position, now: _now);
  }

  void _openList(String title, List<HubBenefit> items, String list) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: Row(children: [
            Flexible(
              child: Text(title,
                  overflow: TextOverflow.ellipsis,
                  style: benefitText(17, FontWeight.w700, BenefitColors.title)),
            ),
            const SizedBox(width: 6),
            Text('${items.length}건', style: benefitText(13, FontWeight.w600, BenefitColors.faint)),
          ]),
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          scrolledUnderElevation: 0,
          elevation: 0,
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
          itemCount: items.length,
          itemBuilder: (_, i) => DamoaRow(
            benefit: items[i],
            now: _now,
            onTap: () => _open(items[i], '${list}_all', i),
          ),
        ),
      ),
    ));
  }

  // ===== 오늘의 추천 =====
  Widget _reco() {
    final feed = widget.feed;
    final note = damoaFreshnessNote(feed);
    final Widget body;
    if (feed.failed) {
      body = DamoaLoadFailed(onRetry: widget.onRetry);
    } else if (widget.loading && feed.items.isEmpty) {
      body = const DamoaRecoSkeleton();
    } else {
      final list = _mine(feed.live(_now)).take(recoCount).toList();
      if (list.isEmpty) {
        body = Text('지금 볼 수 있는 혜택이 없어요',
            style: benefitText(13.5, FontWeight.w600, BenefitColors.muted));
      } else {
        body = SizedBox(
          height: DamoaRecoCard.height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) => DamoaRecoCard(
              benefit: list[i],
              now: _now,
              onTap: () => _open(list[i], 'reco', i),
            ),
          ),
        );
      }
    }
    return _Section(
      first: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(title: '오늘의 추천', note: note),
          body,
        ],
      ),
    );
  }

  // ===== 내 단과대 제휴 =====
  Widget _myCollege() {
    final campus = widget.campus, college = widget.college;
    if (campus == null || college == null) return const SizedBox.shrink();
    final list = widget.feed.council(campus, college, _now);
    if (list.isEmpty) return const SizedBox.shrink();
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: '내 단과대 제휴',
            note: college,
            moreLabel: list.length > rowsPerGroup ? '전체 ${list.length}' : null,
            onMore: () => _openList('$college 제휴', list, 'college'),
          ),
          for (final (i, b) in list.take(rowsPerGroup).indexed)
            DamoaRow(
              benefit: b,
              now: _now,
              onTap: () => _open(b, 'college', i),
              showDivider: i < list.length - 1 && i < rowsPerGroup - 1,
            ),
        ],
      ),
    );
  }

  // ===== 카테고리 칩 + 묶음 =====
  Widget _chips(List<BenefitGroup> groups) {
    final options = <(String?, String)>[
      (null, '전체'),
      for (final g in groups) (g.key, g.label),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: options.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final (key, label) = options[i];
            return BenefitChip(
              label: label,
              selected: key == _group,
              onTap: () => setState(() => _group = key),
            );
          },
        ),
      ),
    );
  }

  Widget _groupSection(BenefitGroup g, List<HubBenefit> list, {required bool expanded}) {
    final shown = list.take(expanded ? rowsInChip : rowsPerGroup).toList();
    final listName = 'group_${g.key}';
    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BenefitSectionHeader(
            title: g.label,
            note: expanded ? '${list.length}건' : null,
            moreLabel: !expanded && list.length > rowsPerGroup ? '전체 ${list.length}' : null,
            onMore: () => _openList(g.label, list, listName),
          ),
          for (final (i, b) in shown.indexed)
            DamoaRow(
              benefit: b,
              now: _now,
              onTap: () => _open(b, listName, i),
              showDivider: i < shown.length - 1,
            ),
          if (expanded && list.length > shown.length)
            BenefitOutlineButton(
              label: '${g.label} ${list.length}건 모두 보기',
              onTap: () => _openList(g.label, list, listName),
            ),
        ],
      ),
    );
  }

  List<Widget> _groups() {
    final feed = widget.feed;
    final byGroup = <String, List<HubBenefit>>{};
    for (final b in _mine(feed.live(_now))) {
      final g = b.group;
      if (g != null) (byGroup[g] ??= []).add(b);
    }
    // 허브 차례 그대로, 0 건(허브 count 0 또는 걸러서 0)은 숨긴다.
    final groups = [
      for (final g in feed.visibleGroups(_now))
        if ((byGroup[g.key] ?? const []).isNotEmpty) g,
    ];
    if (groups.isEmpty) return const [];
    final selected = groups.where((g) => g.key == _group).firstOrNull;
    return [
      _chips(groups),
      if (selected != null)
        _groupSection(selected, byGroup[selected.key]!, expanded: true)
      else
        for (final g in groups) _groupSection(g, byGroup[g.key]!, expanded: false),
    ];
  }

  @override
  void didUpdateWidget(BenefitHubSections old) {
    super.didUpdateWidget(old);
    // 새 목록에 고른 묶음이 없으면 「전체」로
    if (_group != null && !widget.feed.groups.any((g) => g.key == _group)) _group = null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _reco(),
        _Section(child: widget.wouldulikeSection),
        _myCollege(),
        ..._groups(),
        if (widget.feed.isSample)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Center(
              child: Text('샘플 목록이에요 · 세틀라이트 허브 연동 전',
                  style: benefitText(11.5, FontWeight.w600, const Color(0xFF9CA3AF))),
            ),
          ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.child, this.first = false});

  final Widget child;
  final bool first;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: EdgeInsets.only(top: first ? 8 : 26), child: child);
}

/// 「공과대학」 → 「공대」, 「IT대학」 → 「IT대」 (배지가 좁을 때).
String shortCollege(String college) {
  const fixed = {'공과대학': '공대', '사범대학': '사범대', '약학대학': '약대', '의과대학': '의대'};
  final f = fixed[college];
  if (f != null) return f;
  if (college.endsWith('대학')) {
    return '${college.substring(0, college.length - 2)}대';
  }
  return college;
}
