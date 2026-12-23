import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../utils/analytics_logger.dart';
import 'benefit_saves.dart';
import 'benefit_widgets.dart';
import 'hub_benefit.dart';

/// 「다모아」 화면 조각 — 목업 다모아_목업_1220 기준. 색 · 글자는 [BenefitColors] · [benefitText] 그대로.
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

/// 기간 칩 한 개. 마감 3일 안 → 빨강 「오늘만」 · 「D-3」, 시작 전 → 파랑 「12/21부터」,
/// 그 밖 → 회색 「12/24까지」 · 「상시」. 기간을 모르면 칩 없음.
BenefitTag? damoaPeriodTag(HubBenefit b, DateTime now) {
  if (damoaEnded(b, now)) return const BenefitTag('끝났어요');
  final starts = damoaStartsLater(b, now);
  if (starts != null) {
    return BenefitTag('${starts.month}/${starts.day}부터', tone: BenefitTagTone.student);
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

/// 대학생 배지 — 학생회 제휴는 청록, 그 밖은 파랑.
BenefitTag? damoaStudentTag(HubBenefit b) {
  final label = b.studentBadge;
  if (label == null) return null;
  return BenefitTag(label,
      tone: b.origin == BenefitOrigin.council ? BenefitTagTone.campus : BenefitTagTone.student);
}

/// 카드 윗줄 작은 이름 — 브랜드 · 제공처.
String? damoaProvider(HubBenefit b) => b.provider ?? b.sourceLabel;

/// 「오늘의 추천」 가로 카드(목업 01). 그림 대신 큰 글자([HubBenefit.big]).
class DamoaRecoCard extends StatelessWidget {
  const DamoaRecoCard({super.key, required this.benefit, required this.now, required this.onTap});

  final HubBenefit benefit;
  final DateTime now;
  final VoidCallback onTap;

  static const double width = 140;
  static const double height = 222;

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final big = b.big ?? b.strengthLabel;
    final provider = damoaProvider(b);
    final period = damoaPeriodTag(b, now);
    final hero = Container(
      width: double.infinity,
      height: 104,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: benefitTint(b.provider ?? b.title),
        borderRadius: BorderRadius.circular(10),
      ),
      child: b.imageUrl != null
          ? Image.network(b.imageUrl!,
              fit: BoxFit.cover, errorBuilder: (_, __, ___) => _bigText(big))
          : _bigText(big),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
              color: BenefitColors.card, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(children: [
                hero,
                if (provider != null)
                  Positioned(
                    top: 6,
                    left: 6,
                    right: 6,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                            color: const Color(0xB8111827),
                            borderRadius: BorderRadius.circular(999)),
                        child: Text(provider,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: benefitText(10, FontWeight.w700, Colors.white,
                                letterSpacing: -0.2)),
                      ),
                    ),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: Text(b.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: benefitText(12.8, FontWeight.w700, BenefitColors.title,
                        height: 1.3, letterSpacing: -0.5)),
              ),
              if (b.priceLine != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 3, 4, 0),
                  child: DamoaPrice(benefit: b, inline: true),
                ),
              const Spacer(),
              if (period != null)
                Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 4), child: period),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bigText(String? big) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(big ?? b0,
                maxLines: 1,
                style: benefitText(34, FontWeight.w800, BenefitColors.navy,
                    letterSpacing: -1)),
          ),
        ),
      );

  /// 큰 글자도 배지도 없을 때 그림 자리 — 이모지.
  String get b0 => benefit.emoji ?? '🎁';
}

/// 「7,400원 → 4,900원」. [inline] 이면 한 줄(앞 값 취소선), 아니면 두 줄(목록 오른쪽).
class DamoaPrice extends StatelessWidget {
  const DamoaPrice({super.key, required this.benefit, this.inline = false});

  final HubBenefit benefit;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final from = benefit.priceFrom, to = benefit.priceTo;
    if (from == null || to == null) return const SizedBox.shrink();
    final line = benefit.priceLine!;
    final parts = line.split(' → ');
    final old = Text(parts.first,
        style: benefitText(11.5, FontWeight.w500, BenefitColors.faint).copyWith(
            decoration: TextDecoration.lineThrough, decorationColor: BenefitColors.faint));
    final now = Text(parts.last, style: benefitText(12.5, FontWeight.w700, BenefitColors.ink));
    if (inline) {
      return Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [old, now]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [old, now]);
  }
}

/// 묶음 목록 한 줄(목업 02 · 07). 오른쪽에 큰 글자 · 가격, 줄 전체를 눌러 상세.
class DamoaRow extends StatelessWidget {
  const DamoaRow({
    super.key,
    required this.benefit,
    required this.now,
    required this.onTap,
    this.showDivider = true,
    this.trailing,
    this.dimmed = false,
  });

  final HubBenefit benefit;
  final DateTime now;
  final VoidCallback onTap;
  final bool showDivider;

  /// 맨 오른쪽(저장 목록의 하트). 흐리게 하지 않는다.
  final Widget? trailing;

  /// 끝난 혜택 — 글 · 그림만 흐리게(목업 1223).
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final provider = damoaProvider(b);
    final big = b.big;
    final tags = <Widget>[
      if (damoaStudentTag(b) case final t?) t,
      if (damoaPeriodTag(b, now) case final t?) t,
      if (b.nearStoreLabel case final near?) BenefitTag(near),
    ];
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: showDivider ? const Border(bottom: BorderSide(color: BenefitColors.line)) : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Opacity(
                opacity: dimmed ? 0.55 : 1,
                child: Row(
          children: [
            BenefitThumb(benefit: b),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (provider != null)
                    Text(provider,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: benefitText(11.5, FontWeight.w600, BenefitColors.faint)),
                  Text(b.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: benefitText(14.5, FontWeight.w700, BenefitColors.ink, height: 1.35)),
                  if (big == null && b.strengthLabel != null) ...[
                    const SizedBox(height: 3),
                    BenefitTag(b.strengthLabel!),
                  ],
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Wrap(spacing: 4, runSpacing: 4, children: tags),
                  ],
                ],
              ),
            ),
            if (big != null || b.priceLine != null) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (big != null)
                      Text(big,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: benefitText(19, FontWeight.w800, BenefitColors.navy,
                              letterSpacing: -0.6)),
                    DamoaPrice(benefit: b),
                  ],
                ),
              ),
            ],
          ],
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// 학사력 띠(목업 01 맨 위). 허브 academic 의 내 학교 첫 줄.
class DamoaAcademicBand extends StatelessWidget {
  const DamoaAcademicBand({super.key, required this.event, required this.now, this.onTap});

  final AcademicEvent event;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final today = DateTime(now.year, now.month, now.day);
    final before = today.isBefore(event.startsOn);
    final chip = before ? 'D-${event.startsOn.difference(today).inDays}' : '진행 중';
    final sub = [
      if (event.bandLabel(now) case final l?) l,
      if (onTap != null) '학사 일정 보기',
    ].join(' · ');
    return Material(
      color: BenefitColors.lavender,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: before ? BenefitColors.dueBg : Colors.white,
                    borderRadius: BorderRadius.circular(99)),
                child: Text(chip,
                    style: benefitText(12, FontWeight.w800,
                        before ? BenefitColors.due : BenefitColors.primary)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: benefitText(13.5, FontWeight.w700, BenefitColors.ink, height: 1.35)),
                    if (sub.isNotEmpty)
                      Text(sub,
                          style: benefitText(12, FontWeight.w600, BenefitColors.faint, height: 1.35)),
                  ],
                ),
              ),
              if (onTap != null)
                const Icon(Icons.chevron_right_rounded, size: 20, color: BenefitColors.faint),
            ],
          ),
        ),
      ),
    );
  }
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
          color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(14)),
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
                minimumSize: const Size(0, 38),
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

/// 불러오는 동안 「오늘의 추천」 자리 — 회색 카드 세 장.
class DamoaRecoSkeleton extends StatelessWidget {
  const DamoaRecoSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: DamoaRecoCard.height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 3,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, __) => Container(
          width: DamoaRecoCard.width,
          decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }
}

/// 「12/23 09:05에 저장한 목록이에요」 · 「12/22 23:36 이후 새 혜택을 못 받고 있어요」 — 없으면 null.
String? damoaFreshnessNote(BenefitHubFeed feed) {
  String hm(DateTime t) {
    final l = t.toLocal();
    return '${l.month}/${l.day} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
  }

  final saved = feed.savedAt;
  if (saved != null) return '${hm(saved)}에 저장한 목록이에요';
  final synced = feed.syncedAt;
  if (feed.stale && synced != null) return '${hm(synced)} 기준 목록이에요';
  return null;
}

/// 혜택 상세 — 아래에서 올라오는 시트(목업 03 · 04). 맨 위 하트로 저장(목업 1223).
class DamoaDetailSheet extends StatefulWidget {
  const DamoaDetailSheet({
    super.key,
    required this.benefit,
    required this.now,
    required this.list,
    required this.position,
    this.canSave = true,
  });

  final HubBenefit benefit;
  final DateTime now;
  final String list;
  final int position;

  /// 하트를 그릴지. 로그인 전 둘러보기는 MY 에 못 들어가 모아 볼 곳이 없어 숨긴다(1223 민찬).
  final bool canSave;

  static Future<void> show(BuildContext context, HubBenefit b,
      {required String list, required int position, DateTime? now, bool canSave = true}) {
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
          canSave: canSave),
    );
  }

  /// 「1) … 2) …」 또는 줄바꿈으로 나눈 받는 법. 나뉘지 않으면 한 줄.
  static List<String> steps(String? howTo) {
    final s = howTo?.trim();
    if (s == null || s.isEmpty) return const [];
    final numbered = RegExp(r'(?:^|\s)(\d{1,2})[).]\s*');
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
      _say('저장을 풀었어요');
    } else if (await _saves.add(b)) {
      _say('저장했어요 · MY › 저장한 혜택에서 볼 수 있어요');
    }
  }

  Future<void> _go(BuildContext context, String url, {required bool primary}) async {
    final b = benefit;
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitOutlink, parameters: {
      ...damoaParams(b, list, position),
      AnalyticsEvents.paramHasResult: true,
      AnalyticsEvents.paramButton: primary ? 'cta' : 'source',
    });
    final uri = Uri.tryParse(url);
    final ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('페이지를 열지 못했어요. 잠시 뒤 다시 해 주세요')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = benefit;
    final big = b.big ?? b.strengthLabel;
    final starts = damoaStartsLater(b, now);
    final ended = damoaEnded(b, now);
    final endedOn = b.deadline ?? b.applyUntil;
    // 시작 전 · 끝난 뒤에 잠그는 건 「받는」 버튼(앱 · 쿠폰)뿐. 원문 · 상세 · 이벤트 페이지는 읽을 수 있게 둔다.
    final kind = b.cta?.kind;
    final receives = kind == CtaKind.app || kind == CtaKind.coupon;
    final locked = (starts != null || ended) && receives;
    final why = ended && endedOn != null
        ? '${endedOn.month}/${endedOn.day}에 끝난 혜택이에요'
        : locked && starts != null
            ? '${starts.month}/${starts.day}부터 받을 수 있어요'
            : null;
    final saved = _saves.contains(b.id);
    final out = b.outUrl;
    final source = b.sourceUrl;
    // 버튼이 이미 원문으로 가면 「원문 글 보기」를 또 두지 않는다.
    final showSource = source != null && source != out;
    final howTo = DamoaDetailSheet.steps(b.howTo);
    final checked = b.checkedAt;
    final foot = [
      if (b.applyFrom != null && b.deadline != null)
        '${b.applyFrom!.month}/${b.applyFrom!.day} ~ ${b.deadline!.month}/${b.deadline!.day}까지'
      else if (b.deadline != null)
        '${b.deadline!.month}/${b.deadline!.day}까지',
      if (checked != null) '${checked.month}/${checked.day} 확인',
    ].join(' · ');
    final tags = <Widget>[
      if (damoaPeriodTag(b, now) case final t?) t,
      if (damoaStudentTag(b) case final t?) t,
      if (b.nearStoreLabel case final near?) BenefitTag(near),
    ];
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
                        child: Text(damoaProvider(b) ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: benefitText(14, FontWeight.w700, BenefitColors.body)),
                      ),
                      if (widget.canSave && b.raw != null)
                        IconButton(
                          tooltip: saved ? '저장 풀기' : '저장하기',
                          onPressed: _saves.loaded ? _toggleSave : null,
                          icon: Icon(
                            saved ? Icons.favorite : Icons.favorite_border,
                            size: 21,
                            color: saved ? const Color(0xFFE11D48) : const Color(0xFF9CA3AF),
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
                          if (big != null)
                            Text(big,
                                style: benefitText(40, FontWeight.w800, BenefitColors.navy,
                                    letterSpacing: -1.2, height: 1.15)),
                          const SizedBox(height: 6),
                          Text(b.title,
                              style: benefitText(18, FontWeight.w800, BenefitColors.title,
                                  height: 1.4, letterSpacing: -0.5)),
                          if (b.priceLine != null) ...[
                            const SizedBox(height: 4),
                            DamoaPrice(benefit: b, inline: true),
                          ],
                          if (tags.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(spacing: 4, runSpacing: 4, children: tags),
                          ],
                          if (b.condLine != null) ...[
                            const SizedBox(height: 14),
                            _line('조건', b.condLine!),
                          ],
                          if (b.audience != null) ...[
                            const SizedBox(height: 8),
                            _line('대상', b.audience!),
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
                            for (final (i, step) in howTo.indexed) _step(i + 1, step),
                          ] else if (b.description != null) ...[
                            const SizedBox(height: 16),
                            Text(b.description!,
                                style: benefitText(14, FontWeight.w500, BenefitColors.body, height: 1.55)),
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
                          if (b.imageUrl != null && b.imageCredit != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text('사진 · ${b.imageCredit}',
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
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                children: [
                  if (why != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(why,
                          style: benefitText(13, FontWeight.w600, BenefitColors.body)),
                    ),
                  if (out != null)
                    _button(
                      label: b.ctaLabel,
                      filled: true,
                      onTap: locked ? null : () => _go(context, out, primary: true),
                    ),
                  if (showSource) ...[
                    const SizedBox(height: 8),
                    _button(
                      label: '원문 글 보기',
                      filled: false,
                      onTap: () => _go(context, source, primary: false),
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
            bottom: MediaQuery.of(context).padding.bottom + 84,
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
            width: 36,
            child: Text(k, style: benefitText(13, FontWeight.w700, BenefitColors.muted, height: 1.5)),
          ),
          Expanded(
            child: Text(v, style: benefitText(13.5, FontWeight.w600, BenefitColors.ink, height: 1.5)),
          ),
        ],
      );

  Widget _step(int n, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(top: 1, right: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(99)),
              child: Text('$n', style: benefitText(11, FontWeight.w700, BenefitColors.muted)),
            ),
            Expanded(
              child: Text(text,
                  style: benefitText(14, FontWeight.w500, BenefitColors.body, height: 1.5)),
            ),
          ],
        ),
      );

  Widget _button({required String label, required bool filled, required VoidCallback? onTap}) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: filled ? BenefitColors.primary : const Color(0xFFF3F4F6),
          disabledBackgroundColor: const Color(0xFFC7D2FE),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: benefitText(16, FontWeight.w700, filled ? Colors.white : BenefitColors.ink)),
      ),
    );
  }
}
