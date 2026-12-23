import 'package:flutter/material.dart';

import '../config/screen_ids.dart';
import '../services/deep_link_service.dart';
import 'benefit_saves.dart';
import 'benefit_widgets.dart';
import 'damoa_widgets.dart';

/// MY › 「저장한 혜택 모아보기」(목업 다모아_저장_목업_1223, 안 C).
///
/// 받을 수 있어요 · 시작 전 · 끝났어요 세 칸. 줄 오른쪽 하트로 풀고 「되돌리기」,
/// 끝난 것은 「끝난 혜택 지우기」로 한 번에 지운다. 저장은 기기에만 있어 불러오기 실패가 없다.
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
    _saves.ensureLoaded();
  }

  void _undoSnack(String text, List<SavedBenefit> before) {
    final m = ScaffoldMessenger.of(context);
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 3),
      persist: false,
      action: SnackBarAction(label: '되돌리기', onPressed: () => _saves.restore(before)),
    ));
  }

  Future<void> _unsave(SavedBenefit e) async {
    final before = await _saves.remove(e.id);
    if (mounted) _undoSnack('저장을 풀었어요', before);
  }

  Future<void> _clearEnded() async {
    final (n, before) = await _saves.clearEnded(_now);
    if (mounted && n > 0) _undoSnack('끝난 혜택 $n개를 지웠어요', before);
  }

  void _browse() {
    // 다모아 탭으로 — 이 화면을 닫고(MY 로 돌아감) 탭을 바꾼다.
    Navigator.of(context).maybePop();
    DeepLinkService.instance.openTab(AppTab.event);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _saves,
      builder: (context, _) {
        final count = _saves.count;
        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            title: Row(children: [
              Flexible(
                child: Text('저장한 혜택',
                    overflow: TextOverflow.ellipsis,
                    style: benefitText(17, FontWeight.w700, BenefitColors.title)),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Text('$count건', style: benefitText(13, FontWeight.w600, BenefitColors.faint)),
              ],
            ]),
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            scrolledUnderElevation: 0,
            elevation: 0,
          ),
          body: !_saves.loaded
              ? const SizedBox.shrink()
              : count == 0
                  ? _empty()
                  : _list(SavedSections.of(_saves.items, _now)),
        );
      },
    );
  }

  Widget _list(SavedSections s) {
    final children = <Widget>[
      ..._section('받을 수 있어요', s.now, 'saved_now'),
      ..._section('시작 전', s.upcoming, 'saved_upcoming'),
      ..._section('끝났어요', s.ended, 'saved_ended', dimmed: true),
      if (s.ended.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: BenefitOutlineButton(label: '끝난 혜택 지우기', onTap: _clearEnded),
        ),
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 40), children: children);
  }

  List<Widget> _section(String title, List<SavedBenefit> items, String list,
      {bool dimmed = false}) {
    if (items.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: BenefitSectionHeader(title: title, note: '${items.length}건'),
      ),
      for (final (i, e) in items.indexed)
        DamoaRow(
          key: ValueKey('saved-${e.id}'),
          benefit: e.benefit,
          now: _now,
          dimmed: dimmed,
          showDivider: i < items.length - 1,
          onTap: () => DamoaDetailSheet.show(context, e.benefit, list: list, position: i, now: _now),
          trailing: IconButton(
            tooltip: '저장 풀기',
            onPressed: () => _unsave(e),
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.favorite, size: 21, color: Color(0xFFE11D48)),
          ),
        ),
    ];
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
              child: const Icon(Icons.favorite_border, size: 30, color: BenefitColors.primary),
            ),
            const SizedBox(height: 16),
            Text('저장한 혜택이 없어요', style: benefitText(17, FontWeight.w700, BenefitColors.title)),
            const SizedBox(height: 6),
            Text('혜택을 눌러 ♡를 누르면\n여기에 모여요',
                textAlign: TextAlign.center,
                style: benefitText(14, FontWeight.w500, BenefitColors.muted, height: 1.5)),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: _browse,
                style: FilledButton.styleFrom(
                  backgroundColor: BenefitColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('혜택 보러 가기', style: benefitText(16, FontWeight.w700, Colors.white)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
