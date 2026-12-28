import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../config/analytics_events.dart';
import '../utils/analytics_logger.dart';
import '../utils/impression_tracker.dart';
import 'benefit_widgets.dart';
import 'damoa_text.dart';
import 'damoa_widgets.dart';
import 'hub_benefit.dart';

/// 우리 매장 — 이벤트 탭(HomeContent)이 불러 둔 값을 넘겨받는다.
class DamoaStores {
  const DamoaStores({
    this.shown = const [],
    this.loading = false,
    this.couponCount = 0,
    this.byId,
    this.onOpen,
    this.onOpenAll,
  });

  /// 로그인 전 둘러보기 — 우리 매장 칸도, 상세의 쿠폰 칸도 없다.
  static const none = DamoaStores();

  /// 「우리 매장 쿠폰」 칸에 보일 내 학교 매장(쿠폰 있는 곳이 앞).
  final List<DamoaStore> shown;
  final bool loading;

  /// 이 매장들에서 지금 쓸 수 있는 내 쿠폰 수.
  final int couponCount;

  /// 허브 restaurant_id → 우리 매장.
  final DamoaStore? Function(int id)? byId;

  /// 지금 쓰는 매장 상세 시트. [benefitId] 는 다모아 혜택에서 들어왔을 때.
  final void Function(int id, {String? benefitId})? onOpen;

  /// 「전체」 — 홈의 매장 목록.
  final VoidCallback? onOpenAll;
}

/// 「다모아」 본문(목업 다모아_최종_1224). 위에서부터:
///   오늘의 추천(허브가 고른 것) → 우리 매장 쿠폰 → 내 단과대 제휴(있을 때만) → 기획전 · 배너
///   → 카테고리 칩(내려도 위에 남음) + 묶음별 목록 → 출처 안내.
/// 학사 일정 띠 · 미션 띠는 이 위에서 HomeContent 가 그린다.
///
/// **sliver 를 돌려준다** — [CustomScrollView] 안에 넣는다(칩 줄을 위에 붙이려고).
///
/// 순서는 허브 것 그대로 — 묶음 안에서도 다시 정렬하지 않는다(허브 12/22 · 1223 민찬).
/// 다른 단과대 학생회 제휴도 거르지 않는다(1223 민찬). 배지가 「IT대학 한정」처럼 알려 준다.
class BenefitHubSections extends StatefulWidget {
  const BenefitHubSections({
    super.key,
    required this.feed,
    required this.campus,
    required this.college,
    this.stores = DamoaStores.none,
    this.promo,
    this.sidePadding = 16,
    this.loading = false,
    this.onRetry,
    this.now,
    this.member = true,
  });

  /// 로그인한 사람인지. 로그인 전 둘러보기는 false — 상세에 하트(찜)를 그리지 않고 노출도 세지 않는다.
  final bool member;

  final BenefitHubFeed feed;
  final String? campus;
  final String? college;
  final DamoaStores stores;

  /// 기획전 · 가로배너. 우리 매장 아래에 둔다 — 맨 위에 두면 기획전 하나가 첫 화면을 다 채운다.
  final Widget? promo;
  final double sidePadding;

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
  final _chipsKey = GlobalKey();

  static const int rowsPerGroup = 3;
  static const int rowsInChip = 20;

  DateTime get _now => widget.now ?? DateTime.now();

  bool _storeCoupon(HubBenefit b) {
    final id = b.restaurantId;
    return widget.member && id != null && widget.stores.byId?.call(id)?.couponTitle != null;
  }

  void _open(HubBenefit b, String list, int position) {
    final id = b.restaurantId;
    final store = id == null ? null : widget.stores.byId?.call(id);
    DamoaDetailSheet.show(context, b,
        list: list,
        position: position,
        now: _now,
        canSave: widget.member,
        store: store,
        onOpenStore: store == null
            ? null
            : () => widget.stores.onOpen?.call(store.id, benefitId: b.id));
  }

  void _openList(String title, List<HubBenefit> items, String list) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(children: [
            Flexible(
              child: Text(title,
                  overflow: TextOverflow.ellipsis,
                  style: benefitText(17, FontWeight.w700, BenefitColors.title)),
            ),
            const SizedBox(width: 6),
            Text('${items.length}건', style: benefitText(13, FontWeight.w600, BenefitColors.muted)),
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
            storeCoupon: _storeCoupon(items[i]),
            showDivider: i < items.length - 1,
            onTap: () => _open(items[i], '${list}_all', i),
          ),
        ),
      ),
    ));
  }

  /// 절반 이상 1초 보이면 한 세션에 한 번.
  Widget _seen(String key, Map<String, Object> params, Widget child) => ImpressionDetector(
        dedupKey: 'damoa:$key',
        enabled: widget.member,
        onImpression: () =>
            AnalyticsLogger.logEvent(AnalyticsEvents.benefitImpression, parameters: params),
        child: child,
      );

  Widget _rows(List<HubBenefit> shown, String list) => Column(children: [
        for (final (i, b) in shown.indexed)
          _seen(
            '$list:${b.id}',
            damoaParams(b, list, i),
            DamoaRow(
              benefit: b,
              now: _now,
              storeCoupon: _storeCoupon(b),
              onTap: () => _open(b, list, i),
              showDivider: i < shown.length - 1,
            ),
          ),
      ]);

  /// 가로로 넘기는 카드 줄. 높이는 가장 긴 카드에 맞춘다.
  Widget _strip(List<Widget> cards) => Transform.translate(
        offset: Offset(-widget.sidePadding, 0),
        child: OverflowBox(
          fit: OverflowBoxFit.deferToChild,
          alignment: Alignment.topLeft,
          maxWidth: MediaQuery.of(context).size.width,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(widget.sidePadding, 0, widget.sidePadding, 4),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, c) in cards.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    c,
                  ],
                ],
              ),
            ),
          ),
        ),
      );

  Widget _section(List<Widget> children, {double top = 24}) => Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  // ===== 오늘의 추천 =====
  Widget _reco(List<HubBenefit> list) {
    final feed = widget.feed;
    String? note;
    final Widget body;
    if (feed.failed) {
      body = DamoaLoadFailed(onRetry: widget.onRetry);
    } else if (widget.loading && feed.items.isEmpty) {
      body = const DamoaRecoSkeleton();
    } else if (list.isEmpty) {
      body = const DamoaNothing();
    } else {
      note = damoaFreshnessNote(feed, _now);
      body = _strip([
        for (final (i, b) in list.indexed)
          _seen(
            'reco:${b.id}',
            damoaParams(b, 'reco', i),
            DamoaRecoCard(
                benefit: b, now: _now, storeCoupon: _storeCoupon(b), onTap: () => _open(b, 'reco', i)),
          ),
      ]);
    }
    return _section([BenefitSectionHeader(title: '오늘의 추천', note: note), body], top: 8);
  }

  // ===== 우리 매장 =====
  Widget _stores() {
    final s = widget.stores;
    if (s.shown.isEmpty) {
      if (!s.loading) return const SizedBox.shrink();
      return _section([
        const BenefitSectionHeader(title: '우리 매장 쿠폰'),
        const DamoaRecoSkeleton(),
      ]);
    }
    final any = s.couponCount > 0;
    return _section([
      BenefitSectionHeader(
        title: any ? '우리 매장 쿠폰' : '우리 매장',
        note: any ? '쓸 수 있는 쿠폰 ${s.couponCount}장' : null,
        moreLabel: '전체',
        onMore: s.onOpenAll,
      ),
      _strip([
        for (final (i, e) in s.shown.indexed)
          _seen(
            'store:${e.id}',
            {
              AnalyticsEvents.paramRestaurantId: e.id,
              AnalyticsEvents.paramBenefitOrigin: 'store',
              AnalyticsEvents.paramListName: 'our_store',
              AnalyticsEvents.paramPosition: i,
            },
            DamoaStoreCard(store: e, onTap: () => s.onOpen?.call(e.id)),
          ),
      ]),
    ]);
  }

  // ===== 내 단과대 제휴 =====
  Widget _myCollege() {
    final campus = widget.campus, college = widget.college;
    if (campus == null || college == null) return const SizedBox.shrink();
    final list = widget.feed.council(campus, college, _now);
    if (list.isEmpty) return const SizedBox.shrink();
    return _section([
      BenefitSectionHeader(
        title: '내 단과대 제휴',
        note: college,
        moreLabel: list.length > rowsPerGroup ? '전체 ${list.length}' : null,
        onMore: () => _openList('$college 제휴', list, 'college'),
      ),
      _rows(list.take(rowsPerGroup).toList(), 'college'),
    ]);
  }

  // ===== 카테고리 칩 + 묶음 =====
  void _select(String? key) {
    final next = key == _group ? null : key;
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitGroupSelect,
        parameters: {AnalyticsEvents.paramBenefitGroup: next ?? 'all'});
    setState(() => _group = next);
    // 목록이 짧아져도 칩 바로 아래(새 목록의 처음)부터 보이게.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chips = _chipsKey.currentContext?.findRenderObject();
      final position = Scrollable.maybeOf(context)?.position;
      if (chips is! RenderSliver || position == null) return;
      final top = chips.constraints.precedingScrollExtent.clamp(0.0, position.maxScrollExtent);
      if (position.pixels > top) position.jumpTo(top);
    });
  }

  Widget _chips(List<BenefitGroup> groups) {
    final options = <(String?, String)>[
      (null, '전체'),
      for (final g in groups) (g.key, g.label),
    ];
    return ColoredBox(
      color: Colors.white,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: widget.sidePadding, vertical: 2),
        child: Row(children: [
          for (final (i, (key, label)) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Semantics(
              selected: key == _group,
              // 보이는 높이는 32, 누르는 높이는 44
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _select(key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: BenefitChip(
                      label: label, selected: key == _group, onTap: () => _select(key)),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _groupSection(BenefitGroup g, List<HubBenefit> list,
      {required bool expanded, List<HubBenefit> skip = const [], double top = 12}) {
    // 「전체」의 첫 3건에는 오늘의 추천에 나온 것을 또 넣지 않는다(모두 추천에 나왔으면 그대로).
    final rest = skip.isEmpty ? list : [for (final b in list) if (!skip.contains(b)) b];
    final shown =
        (rest.isEmpty ? list : rest).take(expanded ? rowsInChip : rowsPerGroup).toList();
    final listName = 'group_${g.key}';
    return _section([
      BenefitSectionHeader(
        title: g.label,
        note: expanded ? '${list.length}건' : null,
        moreLabel: !expanded && list.length > rowsPerGroup ? '전체 ${list.length}' : null,
        onMore: () => _openList(g.label, list, listName),
      ),
      _rows(shown, listName),
      if (expanded && list.length > shown.length)
        BenefitOutlineButton(
          label: '${g.label} ${list.length}건 모두 보기',
          onTap: () => _openList(g.label, list, listName),
        ),
    ], top: top);
  }

  Widget _foot() {
    final synced = widget.feed.syncedAt;
    final text = widget.feed.isSample
        ? '샘플 목록이에요 · 세틀라이트 허브 연동 전'
        : '혜택은 브랜드와 학교가 올린 글을 모은 것이에요\n'
            '${synced == null ? '' : '${damoaStamp(synced)} 기준 · '}받기 전에 원문을 확인하세요';
    return Padding(
      padding: const EdgeInsets.only(top: 28),
      child: Center(
        child: DamoaText(text,
            textAlign: TextAlign.center,
            style: benefitText(12, FontWeight.w500, BenefitColors.muted, height: 1.5)),
      ),
    );
  }

  @override
  void didUpdateWidget(BenefitHubSections old) {
    super.didUpdateWidget(old);
    // 새 목록에 고른 묶음이 없으면 「전체」로
    if (_group != null && !widget.feed.visibleGroups(_now).any((g) => g.key == _group)) {
      _group = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final feed = widget.feed, now = _now;
    final side = EdgeInsets.symmetric(horizontal: widget.sidePadding);
    final reco = feed.featured(now);
    // 허브 차례 그대로, 0 건 묶음은 숨긴다.
    final groups = feed.visibleGroups(now);
    final byGroup = <String, List<HubBenefit>>{};
    for (final b in feed.live(now)) {
      final g = b.group;
      if (g != null) (byGroup[g] ??= []).add(b);
    }
    final selected = groups.where((g) => g.key == _group).firstOrNull;
    return SliverMainAxisGroup(slivers: [
      SliverPadding(
        padding: side,
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _reco(reco),
              _stores(),
              _myCollege(),
              if (widget.promo != null) widget.promo!,
              const SizedBox(height: 14),
            ],
          ),
        ),
      ),
      if (groups.isNotEmpty) ...[
        PinnedHeaderSliver(key: _chipsKey, child: _chips(groups)),
        SliverPadding(
          padding: side,
          sliver: SliverList.list(children: [
            if (selected != null)
              _groupSection(selected, byGroup[selected.key]!, expanded: true)
            else
              for (final (i, g) in groups.indexed)
                _groupSection(g, byGroup[g.key]!,
                    expanded: false, skip: reco, top: i == 0 ? 12 : 24),
            _foot(),
          ]),
        ),
      ],
    ]);
  }
}
