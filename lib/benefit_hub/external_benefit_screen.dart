import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../utils/analytics_logger.dart';
import 'benefit_hub_source.dart';
import 'benefit_widgets.dart';
import 'hub_benefit.dart';

/// 외부 혜택 상세(목업 ②). 받는 것은 원래 사이트에서 — 우주라이크는 연결만 한다.
class ExternalBenefitScreen extends StatefulWidget {
  const ExternalBenefitScreen({super.key, required this.benefit});

  final HubBenefit benefit;

  static Future<void> open(BuildContext context, HubBenefit benefit) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: ScreenIds.benefitDetail),
      builder: (_) => ExternalBenefitScreen(benefit: benefit),
    ));
  }

  @override
  State<ExternalBenefitScreen> createState() => _ExternalBenefitScreenState();
}

class _ExternalBenefitScreenState extends State<ExternalBenefitScreen> {
  bool _saved = false;

  HubBenefit get b => widget.benefit;

  @override
  void initState() {
    super.initState();
    BenefitSaves.load().then((ids) {
      if (mounted) setState(() => _saved = ids.contains(b.id));
    });
  }

  String get _providerName =>
      b.provider ?? (b.origin == BenefitOrigin.council ? '학생회' : '원래 사이트');

  String get _heroLabel => switch (b.origin) {
        BenefitOrigin.council => b.sourceLabel ?? '학생회 제휴',
        BenefitOrigin.brand => '${b.provider ?? '브랜드'} 혜택',
        BenefitOrigin.publicSupport => '${b.provider ?? '공공'} 지원',
      };

  String _periodText(DateTime now) {
    final p = BenefitPeriod.of(b, now);
    String text;
    if (b.always) {
      text = '상시';
    } else if (b.applyUntil != null) {
      final u = b.applyUntil!;
      final f = b.applyFrom;
      final range = f == null
          ? '${u.month}/${u.day}까지'
          : '${f.month}/${f.day} ~ ${u.month}/${u.day}';
      text = p.kind == PeriodKind.closingSoon ? '$range (${p.label})' : range;
    } else {
      text = p.label;
    }
    return b.budgetLimited ? '$text · 예산 소진 시 끝' : text;
  }

  Future<void> _go() async {
    final url = b.outUrl;
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitOutlink, parameters: {
      AnalyticsEvents.paramBenefitId: b.id,
      AnalyticsEvents.paramBenefitOrigin: b.origin.wire,
      AnalyticsEvents.paramHasResult: url != null,
    });
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('링크를 열 수 없어요. 잠시 후 다시 시도해 주세요.')));
    }
  }

  Future<void> _share() async {
    // 단톡방 공유 링크(구성안 ⑤)는 아직 없다 — 준비 단계라 받는 곳 링크를 복사만 한다.
    final url = b.outUrl;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: '${b.title}\n$url'));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('링크를 복사했어요')));
  }

  Future<void> _toggleSave() async {
    final next = !_saved;
    setState(() => _saved = next);
    await BenefitSaves.set(b.id, next);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final p = BenefitPeriod.of(b, now);
    final tags = <Widget>[
      if (b.studentScope != StudentScope.anyone)
        BenefitTag(b.studentScope.label,
            tone: b.studentScope == StudentScope.studentOnly
                ? BenefitTagTone.student
                : BenefitTagTone.plain),
      if (b.category != null) BenefitTag(b.category!.label),
      BenefitTag(p.label,
          tone: p.isUrgent ? BenefitTagTone.due : BenefitTagTone.plain),
    ];
    final checked = b.checkedAt;
    final rows = <(String, String)>[
      ('기간', _periodText(now)),
      if (b.audience != null) ('대상', b.audience!),
      if (b.verifyMethod != null) ('인증', b.verifyMethod!),
      if (b.receiveAt != null) ('받는 곳', b.receiveAt!),
      if (b.sourceLabel != null) ('출처', b.sourceLabel!),
      if (checked != null)
        ('확인', '${checked.month}/${checked.day} 우주라이크가 확인했어요'),
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          if (b.outUrl != null)
            IconButton(
              tooltip: '공유',
              icon: const Icon(Icons.ios_share_rounded, size: 22),
              onPressed: _share,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Container(
            height: 210,
            color: benefitTint(b.title),
            child: Stack(
              children: [
                Center(child: BenefitThumb(
                    benefit: b, size: 120, radius: 24, fontSize: 64)),
                Positioned(
                  left: 16,
                  bottom: 14,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                        color: const Color(0xB8111827),
                        borderRadius: BorderRadius.circular(99)),
                    child: Text(_heroLabel,
                        style: benefitText(11, FontWeight.w700, Colors.white)),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(spacing: 5, runSpacing: 5, children: tags),
                const SizedBox(height: 10),
                Text(b.title,
                    style: benefitText(22, FontWeight.w800, BenefitColors.title,
                        height: 1.3, letterSpacing: -0.6)),
                const SizedBox(height: 6),
                Text(b.description ?? b.summary,
                    style: benefitText(14.5, FontWeight.w500, BenefitColors.body,
                        height: 1.55)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Column(
              children: [
                const Divider(height: 1, color: BenefitColors.line),
                for (final (k, v) in rows)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: const BoxDecoration(
                        border: Border(
                            bottom: BorderSide(color: BenefitColors.line))),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 78,
                          child: Text(k,
                              style: benefitText(
                                  13.5, FontWeight.w600, BenefitColors.faint,
                                  height: 1.45)),
                        ),
                        Expanded(
                          child: Text(v,
                              style: benefitText(
                                  13.5, FontWeight.w600, BenefitColors.ink,
                                  height: 1.45)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // 목업 ② 3번 「지도에서 근처 매장 보기」는 1차에서 뺄 수 있는 칸이라(결정 대기) 아직 두지 않는다.
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: BenefitColors.line))),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: OutlinedButton(
                      onPressed: _toggleSave,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        side: const BorderSide(color: Color(0xFFE5E7EB)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Icon(
                        _saved
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: _saved ? BenefitColors.due : BenefitColors.title,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton(
                        onPressed: b.outUrl == null ? null : _go,
                        style: FilledButton.styleFrom(
                          backgroundColor: BenefitColors.primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('$_providerName에서 받기 ↗',
                            style: benefitText(16, FontWeight.w700, Colors.white)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text('받기는 $_providerName 화면에서 해요 · 우주라이크는 연결만',
                  style: benefitText(11.5, FontWeight.w600,
                      const Color(0xFF9CA3AF))),
            ],
          ),
        ),
      ),
    );
  }
}
