import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/analytics_events.dart';
import '../utils/analytics_logger.dart';
import 'benefit_widgets.dart';
import 'damoa_text.dart';
import 'damoa_widgets.dart';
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

/// 목업 ④ — 단과대 고르기. 처음 들어올 때 한 번, 그리고 앱바 칩을 누르면.
/// 돌려주는 값: 고른 단과대(저장하기), null(나중에 · 닫음).
class CollegePickerSheet extends StatefulWidget {
  const CollegePickerSheet({
    super.key,
    required this.campus,
    required this.colleges,
    required this.counts,
    required this.current,
    this.firstVisit = false,
  });

  final String campus;
  final List<String> colleges;

  /// 단과대 → 지금 받을 수 있는 제휴 수
  final Map<String, int> counts;
  final String? current;

  /// 다모아에 처음 들어와 저절로 뜬 것 — 다모아가 무엇인지 한 줄을 붙인다.
  final bool firstVisit;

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
    // 고른 단과대가 접힌 줄에 숨지 않게
    final at = widget.current == null ? -1 : _ordered.indexOf(widget.current!);
    final shown = _expanded
        ? _ordered
        : _ordered.take(at >= _firstShown ? at + 1 : _firstShown).toList();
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
              DamoaText(
                  widget.firstVisit
                      ? '다모아에는 학교 밖 할인과 학생회 제휴를 모아 뒀어요.\n단과대를 고르면 우리 학생회 제휴를 위에서 보여 드려요.'
                      : '학생회 제휴는 단과대마다 달라요.\n고르면 우리 단과대 제휴를 위에서 보여 드려요.',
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
                        Expanded(
                          child: Row(children: [
                        Flexible(
                          child: Text(c,
                            style: benefitText(
                                15,
                                FontWeight.w700,
                                _picked == c
                                    ? BenefitColors.primary
                                    : BenefitColors.ink))),
                        const SizedBox(width: 6),
                        if ((widget.counts[c] ?? 0) > 0)
                          Text('제휴 ${widget.counts[c]}',
                            style: benefitText(
                                12, FontWeight.w600, BenefitColors.faint)),
                          ]),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          _picked == c
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: _picked == c
                              ? BenefitColors.primary
                              : const Color(0xFF9CA3AF),
                        ),
                      ],
                    ),
                  ),
                ),
              if (hidden > 0)
                TextButton(
                  onPressed: () => setState(() => _expanded = true),
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: Text('단과대 더 보기 ($hidden곳)',
                      style: benefitText(
                          14, FontWeight.w600, BenefitColors.faint)),
                ),
              const SizedBox(height: 16),
              if (_picked == null)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('단과대를 먼저 골라 주세요',
                        style: benefitText(13, FontWeight.w600, BenefitColors.body)),
                  ),
                ),
              BenefitMainButton(
                label: '저장하기',
                onTap: _picked == null ? null : () => _close(_picked, 'saved'),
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

/// 학사 일정 띠를 누르면 뜨는 시트 — 이 학교의 남은 일정. 줄을 누르면 학교 공지.
class AcademicCalendarSheet extends StatefulWidget {
  const AcademicCalendarSheet({super.key, required this.calendar, required this.now});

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

  @override
  State<AcademicCalendarSheet> createState() => _AcademicCalendarSheetState();
}

class _AcademicCalendarSheetState extends State<AcademicCalendarSheet> {
  static const _firstShown = 6;
  bool _expanded = false;
  bool _openFailed = false;

  Future<void> _openNotice(String url) async {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitOutlink, parameters: {
      AnalyticsEvents.paramButton: 'calendar',
      AnalyticsEvents.paramCampus: widget.calendar.campus,
    });
    var ok = false;
    try {
      final uri = Uri.tryParse(url);
      ok = uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[Damoa] notice open failed: $e');
    }
    if (mounted) setState(() => _openFailed = !ok);
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.calendar.upcoming(widget.now);
    final shown = _expanded ? events : events.take(_firstShown).toList();
    final hidden = events.length - shown.length;
    final linked = events.any((e) => (e.url ?? widget.calendar.sourceUrl) != null);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _handle(),
              Row(children: [
                Expanded(
                  child: Text('${widget.calendar.campus} 학사 일정',
                      style: benefitText(20, FontWeight.w800, BenefitColors.title,
                          letterSpacing: -0.5)),
                ),
                IconButton(
                  tooltip: '닫기',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: BenefitColors.ink),
                ),
              ]),
              DamoaText(
                  linked ? '날짜는 바뀔 수 있어요. 줄을 누르면 학교 공지가 열려요.' : '날짜는 바뀔 수 있어요.',
                  style: benefitText(13.5, FontWeight.w500, BenefitColors.muted, height: 1.5)),
              const SizedBox(height: 8),
              for (final e in shown) _row(e),
              if (hidden > 0)
                TextButton(
                  onPressed: () => setState(() => _expanded = true),
                  style: TextButton.styleFrom(
                      padding: EdgeInsets.zero, minimumSize: const Size(0, 44)),
                  child: Text('남은 일정 더 보기 ($hidden개)',
                      style: benefitText(14, FontWeight.w600, BenefitColors.muted)),
                ),
              if (_openFailed)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Semantics(
                      liveRegion: true,
                      child: Text('페이지를 열지 못했어요. 다시 눌러 주세요',
                          style: benefitText(13, FontWeight.w600, BenefitColors.dueText)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(AcademicEvent e) {
    final url = e.url ?? widget.calendar.sourceUrl;
    final (label, tone) = DamoaPill.of(e, widget.now);
    return InkWell(
      onTap: url == null ? null : () => _openNotice(url),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration:
            const BoxDecoration(border: Border(bottom: BorderSide(color: BenefitColors.line))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DamoaText(e.title,
                  style: benefitText(15, FontWeight.w700, BenefitColors.ink, height: 1.4)),
              const SizedBox(height: 2),
              Text(e.dateLabel, style: benefitText(12.5, FontWeight.w600, BenefitColors.muted)),
              if (e.note != null)
                DamoaText(e.note!,
                    style: benefitText(12, FontWeight.w500, BenefitColors.muted, height: 1.4)),
            ]),
          ),
          const SizedBox(width: 10),
          DamoaPill(label, tone: tone),
          if (url != null) ...[
            const SizedBox(width: 10),
            const Icon(Icons.open_in_new_rounded, size: 18, color: BenefitColors.muted),
          ],
        ]),
      ),
    );
  }
}
