import 'package:flutter/material.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../services/deep_link_service.dart';
import '../utils/analytics_logger.dart';
import 'benefit_saves.dart';
import 'benefit_widgets.dart';
import 'damoa_text.dart';
import 'damoa_widgets.dart';
import 'hub_benefit.dart';

/// MY › 「찜한 혜택」(목업 다모아_찜_프로토타입_1227 Rev.6).
///
/// 곧 끝나요 · 받을 수 있어요 · 시작 전 세 칸([SavedSections]). 하트로 풀고 「되돌리기」.
/// 기한이 지난 찜은 저절로 지워진다. 찜은 기기에만 있어 불러오기 실패가 없다.
class SavedBenefitsScreen extends StatefulWidget {
  const SavedBenefitsScreen({super.key, this.now});

  /// 테스트에서 날짜를 고정할 때.
  final DateTime? now;

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: ScreenIds.benefitSaved),
      builder: (_) => const SavedBenefitsScreen(),
    ));
  }

  @override
  State<SavedBenefitsScreen> createState() => _SavedBenefitsScreenState();
}

class _SavedBenefitsScreenState extends State<SavedBenefitsScreen> {
  final _saves = BenefitSaves.instance;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    // 앱을 켜 둔 채 자정을 넘겼을 수 있다
    _saves.dropEnded(_now);
  }

  Future<void> _unsave(SavedBenefit e, int position) async {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitSaveToggle, parameters: {
      ...damoaParams(e.benefit, 'saved', position),
      AnalyticsEvents.paramAction: 'remove',
    });
    final before = await _saves.remove(e.id);
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text('찜을 풀었어요', style: benefitText(13.5, FontWeight.w600, Colors.white)),
      duration: const Duration(seconds: 3),
      persist: false,
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF1F2937),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      action: SnackBarAction(
          label: '되돌리기',
          textColor: const Color(0xFFC7CCFF),
          onPressed: () => _saves.restore(before)),
    ));
  }

  void _browse() {
    // 다모아 탭으로 — 이 화면을 닫고(MY 로 돌아감) 탭을 바꾼다.
    Navigator.of(context).maybePop();
    DeepLinkService.instance.openTab(AppTab.event);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        centerTitle: true,
        toolbarHeight: 56,
        leading: IconButton(
          tooltip: '뒤로',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22, color: BenefitColors.ink),
        ),
        title: Text('찜한 혜택', style: benefitText(17, FontWeight.w700, BenefitColors.ink)),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        elevation: 0,
      ),
      body: ListenableBuilder(
        listenable: _saves,
        builder: (context, _) {
          if (!_saves.loaded) return const SizedBox.shrink();
          final s = SavedSections.of(_saves.items, _now);
          return s.isEmpty ? _empty() : _list(s);
        },
      ),
    );
  }

  Widget _list(SavedSections s) {
    final children = <Widget>[];
    var k = 0;
    for (final (title, items) in [
      ('곧 끝나요', s.soon),
      ('받을 수 있어요', s.now),
      ('시작 전', s.upcoming),
    ]) {
      if (items.isEmpty) continue;
      children.add(Padding(
        padding: EdgeInsets.only(top: children.isEmpty ? 4 : 8),
        child: SizedBox(
          height: 44,
          child: Row(children: [
            Text(title,
                style: benefitText(18, FontWeight.w700, BenefitColors.title, letterSpacing: -0.5)),
            const SizedBox(width: 6),
            Text('${items.length}', style: benefitText(14, FontWeight.w600, BenefitColors.muted)),
          ]),
        ),
      ));
      for (final e in items) {
        final at = k++;
        children.add(Padding(
          key: ValueKey('saved-${e.id}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: SavedBenefitCard(
            benefit: e.benefit,
            now: _now,
            onTap: () => DamoaDetailSheet.show(context, e.benefit,
                list: 'saved', position: at, now: _now),
            onUnsave: () => _unsave(e, at),
          ),
        ));
      }
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: children);
  }

  Widget _empty() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(color: BenefitColors.lavender, shape: BoxShape.circle),
              child: const Icon(Icons.favorite_border_rounded,
                  size: 30, color: BenefitColors.primary),
            ),
            const SizedBox(height: 16),
            Text('찜한 혜택이 없어요', style: benefitText(17, FontWeight.w700, BenefitColors.title)),
            const SizedBox(height: 6),
            Text('혜택을 눌러 하트를 누르면\n여기에 모여요',
                textAlign: TextAlign.center,
                style: benefitText(14, FontWeight.w500, BenefitColors.muted, height: 1.5)),
            const SizedBox(height: 20),
            BenefitMainButton(label: '혜택 보러 가기', onTap: _browse),
          ],
        ),
      ),
    );
  }
}

/// 찜한 혜택 카드 — 찜한 식당 카드와 같은 틀. 읽는 차례: 이름 · 거리 → 큰 혜택 → 내용 → 조건 → 남은 날.
class SavedBenefitCard extends StatelessWidget {
  const SavedBenefitCard({
    super.key,
    required this.benefit,
    required this.now,
    required this.onTap,
    required this.onUnsave,
  });

  final HubBenefit benefit;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onUnsave;

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final near = b.nearStoreLabel;
    final big = damoaMain(b);
    final price = DamoaPriceInfo.of(b);
    final period = damoaPeriodTag(b, now);
    final ends = <Widget>[
      if (period != null) _pill(period),
      if (b.restaurantId != null)
        const BenefitTag('우주라이크 쿠폰도', tone: BenefitTagTone.wouldulike),
      if (damoaStudentTag(b) case final t?) t,
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Color(0x0D101828), blurRadius: 3, offset: Offset(0, 1)),
        ],
      ),
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFEDEFF3)),
        ),
        child: Stack(children: [
          InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BenefitThumb(benefit: b, size: 86, radius: 13, iconSize: 58),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          // 오른쪽 위 하트 자리
                          padding: const EdgeInsets.only(right: 32),
                          child: DamoaText(
                              [
                                damoaName(b),
                                if (near != null) near.replaceAll(' ', '\u00a0'),
                              ].join(' · '),
                              style: benefitText(12.5, FontWeight.w600, BenefitColors.muted,
                                  height: 1.4)),
                        ),
                        if (big != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text.rich(TextSpan(children: [
                              TextSpan(
                                  text: big,
                                  style: benefitText(22, FontWeight.w800, BenefitColors.ink,
                                      height: 1.3, letterSpacing: -0.85)),
                              // 빈칸을 따로 둬야 취소선이 금액에만 그어진다
                              if (price != null) const TextSpan(text: ' '),
                              if (price != null)
                                TextSpan(
                                    text: price.from,
                                    style: benefitText(
                                            12.5, FontWeight.w500, BenefitColors.muted,
                                            letterSpacing: -0.2)
                                        .copyWith(
                                            decoration: TextDecoration.lineThrough,
                                            decorationColor: BenefitColors.muted)),
                            ])),
                          ),
                        if (big == null) const SizedBox(height: 3),
                        DamoaText(damoaKeep(damoaLine(b)),
                            style: big != null
                                ? benefitText(13.5, FontWeight.w500, const Color(0xFF4E5968),
                                    height: 1.45)
                                : benefitText(16.5, FontWeight.w800, BenefitColors.title,
                                    height: 1.35)),
                        if (b.condLine != null) ...[
                          const SizedBox(height: 2),
                          DamoaText(damoaCond(b.condLine!),
                              style: benefitText(12.5, FontWeight.w500, BenefitColors.muted,
                                  height: 1.45)),
                        ],
                        if (ends.isNotEmpty) ...[
                          const SizedBox(height: 9),
                          Wrap(
                              spacing: 5,
                              runSpacing: 5,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: ends),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              tooltip: '찜 해제',
              onPressed: onUnsave,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.favorite_rounded, size: 21, color: BenefitColors.heart),
            ),
          ),
        ]),
      ),
    );
  }

  /// 시계 알약. 3일 안이면 빨강.
  Widget _pill(BenefitTag period) {
    final due = period.tone == BenefitTagTone.due;
    final fg = due ? BenefitColors.due : BenefitColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
          color: due ? const Color(0xFFFFEBEF) : const Color(0xFFEEF0FF),
          borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.schedule_rounded, size: 13, color: fg),
        const SizedBox(width: 4),
        Text(period.label, style: benefitText(11.5, FontWeight.w700, fg, height: 1.3)),
      ]),
    );
  }
}
