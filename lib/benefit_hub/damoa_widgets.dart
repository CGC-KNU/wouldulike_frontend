import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../utils/analytics_logger.dart';
import 'benefit_saves.dart';
import 'benefit_widgets.dart';
import 'damoa_text.dart';
import 'hub_benefit.dart';

/// 「다모아」 화면 조각 — 목업 다모아_최종_1224 기준. 색 · 글자는 [BenefitColors] · [benefitText] 그대로.
///
/// 규칙(허브 12/22): 값이 없는 칸은 그리지 않는다 — 「조건 없음」 · 「매장 없음」 · 「기간 없음」을 쓰지 않는다.

/// 혜택 하나를 눌렀을 때 · 버튼을 눌렀을 때 함께 남기는 값(허브 문서 05 계측).
Map<String, Object> damoaParams(HubBenefit b, String list, int position) => {
      AnalyticsEvents.paramBenefitId: b.id,
      AnalyticsEvents.paramBenefitOrigin: b.origin.wire,
      AnalyticsEvents.paramListName: list,
      AnalyticsEvents.paramPosition: position,
      if (b.group != null) AnalyticsEvents.paramBenefitGroup: b.group!,
      AnalyticsEvents.paramCtaKind: b.cta?.kind.name ?? 'legacy',
      AnalyticsEvents.paramStoreState: b.storeState.name,
    };

/// 시작 전이면 그 날(「12/21부터」). 오늘이거나 지났으면 null.
DateTime? damoaStartsLater(HubBenefit b, DateTime now) {
  final from = b.applyFrom;
  if (from == null || b.always) return null;
  final today = DateTime(now.year, now.month, now.day);
  return from.isAfter(today) ? from : null;
}

/// 기간 칩 한 개. 마감 3일 안 → 빨강 「오늘만」 · 「D-3」, 시작 전 → 파랑 「12/21부터」 · 「곧 열림」,
/// 그 밖 → 회색 「12/24까지」 · 「상시」. 기간을 모르면 칩 없음.
BenefitTag? damoaPeriodTag(HubBenefit b, DateTime now) {
  if (damoaEnded(b, now)) return const BenefitTag('끝났어요');
  final starts = damoaStartsLater(b, now);
  if (starts != null) {
    return BenefitTag('${starts.month}/${starts.day}부터', tone: BenefitTagTone.student);
  }
  if (b.opensLater(now)) {
    return const BenefitTag('곧 열림', tone: BenefitTagTone.student);
  }
  final badge = b.deadlineBadge(now);
  if (badge != null) return BenefitTag(badge, tone: BenefitTagTone.due);
  final d = b.deadline;
  if (d != null) return BenefitTag('${d.month}/${d.day}까지');
  if (b.always) return const BenefitTag('상시');
  return null;
}

/// 마감이 지났는지 — 저장한 혜택만 여기까지 온다(허브 목록은 처음부터 뺀다).
bool damoaEnded(HubBenefit b, DateTime now) =>
    BenefitPeriod.of(b, now).kind == PeriodKind.closed;

/// 대학생 배지 — 학교 · 단과대 한정은 청록, 「대학생 전용」은 파랑.
BenefitTag? damoaStudentTag(HubBenefit b, {bool onCard = false}) {
  final label = b.studentBadge;
  if (label == null) return null;
  return BenefitTag(label,
      onCard: onCard,
      tone: b.college == null && b.campus == null
          ? BenefitTagTone.student
          : BenefitTagTone.campus);
}

/// 카드 · 줄 · 상세의 칩 차례: 우주라이크 쿠폰도 → 대학생 → (할인 숫자가 없으면) 증정 · 응모 → 기간 → 가까운 매장.
List<Widget> damoaTags(HubBenefit b, DateTime now,
    {bool onCard = false, bool near = false, bool storeCoupon = false}) {
  final period = damoaPeriodTag(b, now);
  final label = b.big == null ? damoaLabel(b) : null;
  return [
    // 매장 번호만으로는 쿠폰이 있는지 모른다 — 지금 쓸 쿠폰이 있을 때만 붙인다(허브 문서 v1.2).
    if (storeCoupon)
      const BenefitTag('우주라이크 쿠폰도', tone: BenefitTagTone.wouldulike),
    if (damoaStudentTag(b, onCard: onCard) case final t?) t,
    if (label != null) BenefitTag(label, onCard: onCard),
    if (period != null) BenefitTag(period.label, tone: period.tone, onCard: onCard),
    if (near && b.nearStoreLabel != null) BenefitTag(b.nearStoreLabel!, onCard: onCard),
  ];
}

const _strike = TextDecoration.lineThrough;

/// 「오늘의 추천」 가로 카드. 위 칸에 큰 할인 글자와 그림, 아래에 한 줄 · 가격 · 조건 · 칩.
/// 높이는 글에 맞춰 늘어난다 — 금액 · 조건은 말줄임하지 않는다. 같은 줄 카드는 부르는 쪽에서 높이를 맞춘다.
class DamoaRecoCard extends StatelessWidget {
  const DamoaRecoCard(
      {super.key, required this.benefit, required this.now, required this.onTap, this.storeCoupon = false});

  final HubBenefit benefit;
  final DateTime now;
  final VoidCallback onTap;

  /// 이 혜택을 받는 가게가 우리 매장이고, 거기서 지금 쓸 내 쿠폰이 있는지.
  final bool storeCoupon;

  static const double width = 140;
  static const double minHeight = 178;

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final name = damoaName(b);
    final price = DamoaPriceInfo.of(b);
    final sub = damoaSub(b);
    final tags = damoaTags(b, now, onCard: true, storeCoupon: storeCoupon);
    const inset = EdgeInsets.fromLTRB(4, 3, 4, 0);
    return Material(
      color: BenefitColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: width,
          constraints: const BoxConstraints(minHeight: minHeight),
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _hero(name),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
                child: DamoaText(damoaKeep(damoaLine(b)),
                    maxLines: 3,
                    style: benefitText(12.8, FontWeight.w700, BenefitColors.title,
                        height: 1.3, letterSpacing: -0.5)),
              ),
              if (price != null)
                Padding(
                  padding: inset,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: price.from,
                          style: const TextStyle(
                              decoration: _strike, decorationColor: BenefitColors.muted)),
                      if (sub != null)
                        TextSpan(
                            text: ' $sub',
                            style: benefitText(11.5, FontWeight.w700, BenefitColors.ink)),
                    ]),
                    style: benefitText(11.5, FontWeight.w500, BenefitColors.muted, height: 1.35),
                  ),
                ),
              if (b.condLine != null)
                Padding(
                  padding: inset,
                  child: DamoaText(damoaCond(b.condLine!),
                      style: benefitText(11.5, FontWeight.w500, const Color(0xFF585555),
                          height: 1.35)),
                ),
              const Spacer(),
              if (tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 5, 4, 3),
                  child: Wrap(spacing: 4, runSpacing: 4, children: tags),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(String name) {
    final b = benefit;
    final big = damoaMain(b);
    final long = big != null && big.length > 6;
    final size = big == null || big.length <= 4 ? 27.0 : (long ? 17.0 : 19.0);
    return Container(
      height: 74,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: benefitTile(b), borderRadius: BorderRadius.circular(10)),
      child: Stack(children: [
        if (big == null)
          Positioned(
              left: 0, right: 0, bottom: 6, child: Center(child: BenefitIcon(benefit: b, size: 54)))
        else ...[
          Positioned(
              right: 5, bottom: 4, child: BenefitIcon(benefit: b, size: long ? 30 : 42)),
          Positioned(
            left: 9,
            right: 5,
            bottom: 7,
            child: FittedBox(
              alignment: Alignment.bottomLeft,
              fit: BoxFit.scaleDown,
              child: Text(big,
                  maxLines: 1,
                  style: benefitText(size, FontWeight.w800, BenefitColors.navy,
                      height: 1, letterSpacing: size == 27 ? -1.2 : -0.8)),
            ),
          ),
        ],
        if (name.isNotEmpty)
          Positioned(
            left: 6,
            top: 6,
            right: 6,
            child: Align(
              alignment: Alignment.centerLeft,
              child: DamoaBadge(name, color: const Color(0xB8111827)),
            ),
          ),
      ]),
    );
  }
}

/// 그림 위 작은 이름표(「스타벅스」 · 「쿠폰 있음」).
class DamoaBadge extends StatelessWidget {
  const DamoaBadge(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: benefitText(10, FontWeight.w700, Colors.white, letterSpacing: -0.2)),
      );
}

/// 묶음 목록 한 줄. 왼쪽 그림, 가운데 이름 · 한 줄 · 조건 · 칩, 오른쪽 큰 할인 글자. 줄 전체를 눌러 상세.
class DamoaRow extends StatelessWidget {
  const DamoaRow({
    super.key,
    required this.benefit,
    required this.now,
    required this.onTap,
    this.showDivider = true,
    this.storeCoupon = false,
  });

  final HubBenefit benefit;
  final DateTime now;
  final VoidCallback onTap;
  final bool showDivider;

  /// 이 혜택을 받는 가게가 우리 매장이고, 거기서 지금 쓸 내 쿠폰이 있는지.
  final bool storeCoupon;

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final name = damoaName(b);
    final big = damoaMain(b);
    final price = DamoaPriceInfo.of(b);
    final sub = damoaSub(b);
    final tags = damoaTags(b, now, near: true, storeCoupon: storeCoupon);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: showDivider ? const Border(bottom: BorderSide(color: BenefitColors.line)) : null,
        ),
        child: Row(
          children: [
            BenefitThumb(benefit: b),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isNotEmpty)
                    Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: benefitText(12, FontWeight.w600, BenefitColors.muted, height: 1.4)),
                  DamoaText(damoaKeep(damoaLine(b)),
                      maxLines: 2,
                      style: benefitText(14.5, FontWeight.w700, BenefitColors.ink, height: 1.35)),
                  if (b.condLine != null) ...[
                    const SizedBox(height: 2),
                    DamoaText(damoaCond(b.condLine!),
                        style: benefitText(12.5, FontWeight.w500, BenefitColors.body, height: 1.35)),
                  ],
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(spacing: 4, runSpacing: 4, children: tags),
                  ],
                ],
              ),
            ),
            if (big != null || price != null) ...[
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (big != null)
                      DamoaText(big,
                          textAlign: TextAlign.right,
                          style: benefitText(19, FontWeight.w800, BenefitColors.navy,
                              height: 1.25, letterSpacing: -0.6)),
                    if (price != null)
                      Text(price.from,
                          style: benefitText(11.5, FontWeight.w500, BenefitColors.muted,
                                  letterSpacing: -0.2)
                              .copyWith(
                                  decoration: _strike, decorationColor: BenefitColors.muted)),
                    if (sub != null)
                      Text(sub,
                          style: benefitText(12.5, FontWeight.w700, BenefitColors.ink,
                              letterSpacing: -0.2)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 맨 위 한 줄 띠 — 학사 일정 · 미션.
class DamoaBand extends StatelessWidget {
  const DamoaBand({
    super.key,
    required this.pill,
    required this.title,
    this.sub,
    this.tone = DamoaPillTone.now,
    this.onTap,
  });

  final String pill;
  final DamoaPillTone tone;
  final String title;
  final String? sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: BenefitColors.lavender,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                DamoaPill(pill, tone: tone, onBand: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DamoaText(title,
                          style: benefitText(13.5, FontWeight.w700, BenefitColors.ink, height: 1.35)),
                      if (sub != null)
                        Text(sub!,
                            style: benefitText(12, FontWeight.w600, BenefitColors.muted, height: 1.35)),
                    ],
                  ),
                ),
                if (onTap != null)
                  const Icon(Icons.chevron_right_rounded, size: 20, color: BenefitColors.muted),
              ]),
            ),
          ),
        ),
      );
}

enum DamoaPillTone { now, soon, later }

/// 학사 일정 알약: 「진행 중」 보라 · 일주일 안 빨강 · 그 뒤 회색.
class DamoaPill extends StatelessWidget {
  const DamoaPill(this.label, {super.key, required this.tone, this.onBand = false});

  final String label;
  final DamoaPillTone tone;
  final bool onBand;

  static (String, DamoaPillTone) of(AcademicEvent e, DateTime now) {
    if (e.ongoing(now)) return ('진행 중', DamoaPillTone.now);
    final d = e.startsOn.difference(DateTime(now.year, now.month, now.day)).inDays;
    return ('D-$d', d <= 7 ? DamoaPillTone.soon : DamoaPillTone.later);
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      DamoaPillTone.now => (onBand ? Colors.white : BenefitColors.lavender, BenefitColors.primary),
      DamoaPillTone.soon => (BenefitColors.dueBg, BenefitColors.dueText),
      DamoaPillTone.later => (BenefitColors.tag, BenefitColors.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
      child: Text(label, style: benefitText(12, FontWeight.w800, fg)),
    );
  }
}

/// 학사 일정 띠(허브 academic 의 내 학교 첫 줄). 알약이 남은 날, 아랫줄이 날짜.
class DamoaAcademicBand extends StatelessWidget {
  const DamoaAcademicBand({super.key, required this.event, required this.now, this.onTap});

  final AcademicEvent event;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (label, tone) = DamoaPill.of(event, now);
    return DamoaBand(
        pill: label, tone: tone, title: event.title, sub: event.dateLabel, onTap: onTap);
  }
}

/// 「우리 매장 쿠폰」 카드. 쓸 쿠폰이 있으면 「사용하기」, 없으면 소개와 「매장 보기」.
class DamoaStoreCard extends StatelessWidget {
  const DamoaStoreCard({super.key, required this.store, required this.onTap});

  final DamoaStore store;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = store;
    final coupon = s.couponTitle;
    final small = benefitText(11.5, FontWeight.w500, const Color(0xFF585555), height: 1.35);
    const inset = EdgeInsets.fromLTRB(4, 3, 4, 0);
    return Material(
      color: BenefitColors.card,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: DamoaRecoCard.width,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 80,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                    color: BenefitColors.tag, borderRadius: BorderRadius.circular(10)),
                child: Stack(fit: StackFit.expand, children: [
                  if (s.imageUrl != null)
                    Image.network(s.imageUrl!,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  if (coupon != null)
                    const Positioned(
                        left: 6,
                        top: 6,
                        child: DamoaBadge('쿠폰 있음', color: BenefitColors.primary)),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 7, 4, 0),
                child: DamoaText(s.name,
                    maxLines: 2,
                    style: benefitText(12.8, FontWeight.w700, BenefitColors.title,
                        height: 1.3, letterSpacing: -0.5)),
              ),
              if (coupon != null) ...[
                Padding(
                  padding: inset,
                  child: DamoaText(damoaKeep(coupon),
                      style: small.copyWith(
                          fontWeight: FontWeight.w700, color: BenefitColors.ink)),
                ),
                if (s.couponCond != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    // 조건은 쉼표마다 한 줄 — 줄이지 않는다
                    child: DamoaText(
                        s.couponCond!.split(RegExp(r',\s+')).map(damoaKeep).join(',\n'),
                        style: small),
                  ),
              ] else if (s.description != null)
                Padding(
                    padding: inset,
                    child: DamoaText(damoaKeep(s.description!), maxLines: 3, style: small)),
              const Spacer(),
              const SizedBox(height: 5),
              // 카드 전체가 한 번에 눌리는 칸이라 버튼은 모양만 그린다
              Container(
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: coupon != null ? BenefitColors.primary : Colors.white,
                  border: coupon != null ? null : Border.all(color: const Color(0xFFC7CCFF)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(coupon != null ? '사용하기' : '매장 보기',
                    style: benefitText(12, FontWeight.w700,
                        coupon != null ? Colors.white : BenefitColors.primary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 우리 매장 하나 — 카드와 상세의 「우주라이크 쿠폰도 쓸 수 있어요」 칸이 같이 쓴다.
class DamoaStore {
  const DamoaStore({
    required this.id,
    required this.name,
    this.imageUrl,
    this.description,
    this.couponTitle,
    this.couponCond,
  });

  final int id;
  final String name;
  final String? imageUrl;

  /// 소개 글, 없으면 분류.
  final String? description;

  /// 지금 쓸 수 있는 내 쿠폰. 없으면 null.
  final String? couponTitle;
  final String? couponCond;
}

/// 못 불러왔을 때 「오늘의 추천」 자리(목업 10). 우리 매장 쿠폰은 그대로 쓸 수 있다고 알린다.
class DamoaLoadFailed extends StatelessWidget {
  const DamoaLoadFailed({super.key, required this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(
          color: BenefitColors.tag, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('혜택을 불러오지 못했어요',
                    style: benefitText(14, FontWeight.w700, BenefitColors.ink)),
                const SizedBox(height: 2),
                Text('우리 매장 쿠폰은 쓸 수 있어요',
                    style: benefitText(12.5, FontWeight.w500, BenefitColors.muted)),
              ],
            ),
          ),
          if (onRetry != null)
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                backgroundColor: BenefitColors.title,
                minimumSize: const Size(84, 38),
                tapTargetSize: MaterialTapTargetSize.padded,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('다시 시도', style: benefitText(13.5, FontWeight.w700, Colors.white)),
            ),
        ],
      ),
    );
  }
}

/// 받았는데 0건일 때.
class DamoaNothing extends StatelessWidget {
  const DamoaNothing({super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration:
            BoxDecoration(color: BenefitColors.tag, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('지금 볼 수 있는 혜택이 없어요',
              style: benefitText(14, FontWeight.w700, BenefitColors.ink)),
          const SizedBox(height: 2),
          Text('새 혜택이 올라오면 여기에 보여요',
              style: benefitText(12.5, FontWeight.w500, BenefitColors.muted)),
        ]),
      );
}

/// 불러오는 동안 「오늘의 추천」 자리 — 회색 카드 세 장.
class DamoaRecoSkeleton extends StatelessWidget {
  const DamoaRecoSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DamoaRecoCard.minHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, __) => Container(
          width: DamoaRecoCard.width,
          decoration: BoxDecoration(
              color: BenefitColors.tag, borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}

/// 추천 제목 옆 — 받아 둔 목록이면 「어제 21:05에 받은 목록」, 허브 갱신이 멈췄으면 「12/24 10:30 기준」. 없으면 null.
String? damoaFreshnessNote(BenefitHubFeed feed, DateTime now) {
  final saved = feed.savedAt?.toLocal();
  if (saved != null) {
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(saved.year, saved.month, saved.day))
        .inDays;
    final day = switch (days) { 0 => '오늘', 1 => '어제', _ => '${saved.month}/${saved.day}' };
    return '$day ${_hm(saved)}에 받은 목록';
  }
  final synced = feed.syncedAt;
  return feed.stale && synced != null ? '${damoaStamp(synced)} 기준' : null;
}

String _hm(DateTime l) =>
    '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';

/// 「12/24 10:30」
String damoaStamp(DateTime t) {
  final l = t.toLocal();
  return '${l.month}/${l.day} ${_hm(l)}';
}

/// 혜택 상세 — 아래에서 올라오는 시트(목업 1224). 맨 위 하트로 찜(목업 1227).
/// 우리 매장이 받는 제휴도 같은 시트를 쓰고, 그 안에 우리 쿠폰 칸을 넣는다.
class DamoaDetailSheet extends StatefulWidget {
  const DamoaDetailSheet({
    super.key,
    required this.benefit,
    required this.now,
    required this.list,
    required this.position,
    this.canSave = true,
    this.store,
    this.onOpenStore,
  });

  final HubBenefit benefit;
  final DateTime now;
  final String list;
  final int position;

  /// 하트를 그릴지. 로그인 전 둘러보기는 MY 에 못 들어가 모아 볼 곳이 없어 숨긴다(1223 민찬).
  final bool canSave;

  /// 이 혜택을 받는 가게가 우리 매장이면(허브 restaurant_id) 그 매장.
  final DamoaStore? store;

  /// 「사용하기」 · 「매장 보기」 — 이 시트를 닫고 매장 상세를 연다.
  final VoidCallback? onOpenStore;

  static Future<void> show(BuildContext context, HubBenefit b,
      {required String list,
      required int position,
      DateTime? now,
      bool canSave = true,
      DamoaStore? store,
      VoidCallback? onOpenStore}) {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitCardClick,
        parameters: damoaParams(b, list, position));
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      routeSettings: const RouteSettings(name: ScreenIds.benefitDetail),
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DamoaDetailSheet(
          benefit: b,
          now: now ?? DateTime.now(),
          list: list,
          position: position,
          canSave: canSave,
          store: store,
          onOpenStore: onOpenStore),
    );
  }

  /// 「1) … 2) …」 또는 줄바꿈으로 나눈 받는 법. 나뉘지 않으면 한 줄.
  static List<String> steps(String? howTo) {
    final s = howTo?.trim();
    if (s == null || s.isEmpty) return const [];
    final numbered = RegExp(r'(?:^|\s)(\d{1,2})[).]\s+');
    final marks = numbered.allMatches(s).toList();
    if (marks.length >= 2) {
      return [
        for (var i = 0; i < marks.length; i++)
          s.substring(marks[i].end, i + 1 < marks.length ? marks[i + 1].start : s.length).trim(),
      ].where((e) => e.isNotEmpty).toList();
    }
    final lines = s.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    return lines;
  }

  @override
  State<DamoaDetailSheet> createState() => _DamoaDetailSheetState();
}

class _DamoaDetailSheetState extends State<DamoaDetailSheet> {
  HubBenefit get benefit => widget.benefit;
  DateTime get now => widget.now;
  String get list => widget.list;
  int get position => widget.position;

  final _saves = BenefitSaves.instance;
  String? _toast;
  Timer? _toastTimer;

  /// 큰 버튼을 눌러 페이지가 열리기를 기다리는 중.
  bool _opening = false;
  bool _openFailed = false;

  @override
  void initState() {
    super.initState();
    _saves.addListener(_changed);
    _saves.ensureLoaded();
  }

  @override
  void dispose() {
    _saves.removeListener(_changed);
    _toastTimer?.cancel();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _say(String text) {
    _toastTimer?.cancel();
    setState(() => _toast = text);
    _toastTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  Future<void> _toggleSave() async {
    final b = benefit;
    final saved = _saves.contains(b.id);
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitSaveToggle, parameters: {
      ...damoaParams(b, list, position),
      AnalyticsEvents.paramAction: saved ? 'remove' : 'add',
    });
    if (saved) {
      await _saves.remove(b.id);
      _say('찜을 풀었어요');
    } else if (await _saves.add(b)) {
      _say('찜했어요. MY에서 볼 수 있어요');
    }
  }

  Future<void> _go(String url, {required bool primary}) async {
    if (_opening) return;
    final b = benefit;
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitOutlink, parameters: {
      ...damoaParams(b, list, position),
      AnalyticsEvents.paramHasResult: true,
      AnalyticsEvents.paramButton: primary ? 'cta' : 'source',
    });
    setState(() {
      _opening = primary;
      _openFailed = false;
    });
    var ok = false;
    try {
      final uri = Uri.tryParse(url);
      ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[Damoa] open failed: $e');
    }
    if (!mounted) return;
    // 안내는 버튼 바로 위에 — SnackBar 는 시트 뒤에 가려진다.
    setState(() {
      _opening = false;
      _openFailed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final big = damoaMain(b) ?? damoaLabel(b);
    final price = DamoaPriceInfo.of(b);
    final sub = damoaSub(b);
    final starts = damoaStartsLater(b, now);
    final ended = damoaEnded(b, now);
    final endedOn = b.deadline ?? b.applyUntil;
    // 시작 전 · 끝난 뒤에 잠그는 건 「받는」 버튼(앱 · 쿠폰)뿐. 원문 · 상세 · 이벤트 페이지는 읽을 수 있게 둔다.
    // 열리는 시각(opens_at)만 남았을 때도 잠그지 않는다 — 시트를 열어 둔 채 그 시각이 되면 바로 눌러야 한다.
    final locked = (starts != null || ended) && b.receivesDirectly;
    final opens = b.opensLater(now) ? b.opensAt : null;
    final why = ended && endedOn != null
        ? '${endedOn.month}/${endedOn.day}에 끝난 혜택이에요'
        : locked && starts != null
            ? '${starts.month}/${starts.day}부터 받을 수 있어요'
            : opens != null
                ? '${damoaStamp(opens)}에 열려요'
                : null;
    final saved = _saves.contains(b.id);
    final out = b.outUrl;
    final source = b.sourceUrl;
    // 버튼이 이미 원문으로 가면 「원문 글 보기」를 또 두지 않는다.
    final showSource = source != null && source != out;
    final howTo = DamoaDetailSheet.steps(b.howTo);
    final checked = b.checkedAt;
    final from = b.applyFrom, until = b.deadline;
    final foot = [
      if (until != null)
        from == null
            ? '${until.month}/${until.day}까지'
            : from == until
                ? '${until.month}/${until.day} 하루'
                : '${from.month}/${from.day} ~ ${until.month}/${until.day}까지',
      if (until == null && b.undated && !b.always) '기간은 원문 확인',
      if (checked != null) '${checked.month}/${checked.day} 확인',
    ].join(' · ');
    final tags = damoaTags(b, now, near: true, storeCoupon: widget.store?.couponTitle != null);
    final desc = b.description == b.title ? null : b.description;
    final store = widget.store;
    final sheet = SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 10, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                            color: const Color(0xFFE5E7EB), borderRadius: BorderRadius.circular(99)),
                      ),
                    ),
                    Row(children: [
                      Expanded(
                        child: Text(damoaName(b),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: benefitText(14, FontWeight.w700, BenefitColors.body)),
                      ),
                      if (widget.canSave && b.raw != null)
                        IconButton(
                          tooltip: saved ? '찜 해제' : '찜하기',
                          onPressed: _saves.loaded ? _toggleSave : null,
                          icon: Icon(
                            saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            size: 23,
                            color: saved ? BenefitColors.heart : BenefitColors.muted,
                          ),
                        ),
                      IconButton(
                        tooltip: '닫기',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: BenefitColors.ink),
                      ),
                    ]),
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (big != null)
                                    DamoaText(big,
                                        style: benefitText(
                                            40, FontWeight.w800, BenefitColors.navy,
                                            letterSpacing: -1.2, height: 1.15)),
                                  const SizedBox(height: 6),
                                  DamoaText(damoaKeep(b.title),
                                      style: benefitText(
                                          18, FontWeight.w800, BenefitColors.title,
                                          height: 1.4, letterSpacing: -0.5)),
                                  if (price != null) ...[
                                    const SizedBox(height: 4),
                                    Text.rich(TextSpan(children: [
                                      TextSpan(
                                          text: price.from,
                                          style: benefitText(
                                                  14, FontWeight.w500, BenefitColors.muted)
                                              .copyWith(
                                                  decoration: _strike,
                                                  decorationColor: BenefitColors.muted)),
                                      if (sub != null)
                                        TextSpan(
                                            text: ' $sub',
                                            style: benefitText(
                                                16, FontWeight.w700, BenefitColors.ink)),
                                    ])),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            BenefitThumb(benefit: b, size: 72, radius: 14, iconSize: 60),
                          ]),
                          if (tags.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(spacing: 4, runSpacing: 4, children: tags),
                          ],
                          if (store != null) _storeBox(store),
                          // 조건을 설명보다 먼저 — 안 쓰는 이유 1위가 「조건이 복잡해서」(설문 21/29명)
                          if (b.condLine != null) ...[
                            const SizedBox(height: 14),
                            _line('조건', damoaCond(b.condLine!)),
                          ],
                          if (desc != null) ...[
                            const SizedBox(height: 14),
                            DamoaText(desc,
                                style: benefitText(14, FontWeight.w500, BenefitColors.body,
                                    height: 1.55)),
                          ],
                          if (b.audience != null) ...[
                            const SizedBox(height: 14),
                            _line('대상', b.audience!),
                          ],
                          if (b.verifyMethod != null) ...[
                            const SizedBox(height: 8),
                            _line('인증', b.verifyMethod!),
                          ],
                          if (b.popup && b.where != null) ...[
                            const SizedBox(height: 8),
                            _line('장소', b.where!),
                          ],
                          if (howTo.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Text('받는 법',
                                style: benefitText(13, FontWeight.w700, BenefitColors.muted)),
                            const SizedBox(height: 6),
                            for (final (i, step) in howTo.indexed)
                              _step(howTo.length > 1 ? i + 1 : null, step),
                          ],
                          if (foot.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(foot, style: benefitText(12, FontWeight.w600, BenefitColors.faint)),
                          ],
                          if (b.sourceLabel != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text('출처 · ${b.sourceLabel}',
                                  style: benefitText(12, FontWeight.w600, BenefitColors.faint)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Column(
                children: [
                  if (_openFailed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text('페이지를 열지 못했어요. 다시 눌러 주세요',
                            textAlign: TextAlign.center,
                            style: benefitText(13, FontWeight.w600, BenefitColors.dueText)),
                      ),
                    )
                  else if (why != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(why,
                          style: benefitText(13, FontWeight.w600, BenefitColors.body)),
                    ),
                  if (out != null)
                    BenefitMainButton(
                      label: b.ctaLabel,
                      busy: _opening,
                      onTap: locked ? null : () => _go(out, primary: true),
                    ),
                  if (showSource) ...[
                    const SizedBox(height: 8),
                    BenefitMainButton(
                      label: '원문 글 보기',
                      ghost: true,
                      onTap: () => _go(source, primary: false),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final toast = _toast;
    return Stack(
      children: [
        sheet,
        if (toast != null)
          Positioned(
            left: 20,
            right: 20,
            bottom: MediaQuery.of(context).padding.bottom + (showSource ? 152 : 90),
            child: Center(
              child: Semantics(
                liveRegion: true,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  decoration: BoxDecoration(
                      color: const Color(0xFF1F2937), borderRadius: BorderRadius.circular(12)),
                  child: Text(toast,
                      textAlign: TextAlign.center,
                      style: benefitText(13.5, FontWeight.w600, Colors.white, height: 1.4)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _line(String k, String v) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(k, style: benefitText(13, FontWeight.w700, BenefitColors.muted, height: 1.5)),
          ),
          Expanded(
            child: DamoaText(v, style: benefitText(13.5, FontWeight.w600, BenefitColors.ink, height: 1.5)),
          ),
        ],
      );

  Widget _storeBox(DamoaStore s) {
    final coupon = s.couponTitle;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
          color: BenefitColors.lavender, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(coupon != null ? '우주라이크 쿠폰도 쓸 수 있어요' : '우주라이크 매장이에요',
                style: benefitText(12.5, FontWeight.w700, BenefitColors.primary)),
            DamoaText(coupon ?? s.name,
                style: benefitText(15, FontWeight.w700, BenefitColors.ink, height: 1.45)),
            if (coupon != null && s.couponCond != null)
              DamoaText(s.couponCond!,
                  style: benefitText(12.5, FontWeight.w500, BenefitColors.body, height: 1.45)),
          ]),
        ),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: widget.onOpenStore == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  widget.onOpenStore!();
                },
          style: FilledButton.styleFrom(
            backgroundColor: BenefitColors.primary,
            minimumSize: const Size(80, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(coupon != null ? '사용하기' : '매장 보기',
              style: benefitText(13.5, FontWeight.w700, Colors.white)),
        ),
      ]),
    );
  }

  /// [n] 이 null 이면 한 줄뿐이라 번호를 안 붙인다.
  Widget _step(int? n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (n != null) Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(top: 1, right: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: BenefitColors.tag, borderRadius: BorderRadius.circular(99)),
              child: Text('$n', style: benefitText(11, FontWeight.w700, BenefitColors.muted)),
            ),
            Expanded(
              child: DamoaText(text,
                  style: benefitText(14, FontWeight.w500, BenefitColors.body, height: 1.5)),
            ),
          ],
        ),
      );
}
