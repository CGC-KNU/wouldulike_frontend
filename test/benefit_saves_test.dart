import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/benefit_hub/benefit_saves.dart';
import 'package:new1/benefit_hub/damoa_widgets.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';
import 'package:new1/benefit_hub/saved_benefits_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

final now = DateTime(2026, 12, 23, 10);
final today = DateTime(2026, 12, 23);

/// 허브 앱 API 한 줄 모양(값은 만든 것).
Map<String, dynamic> item(String id,
        {String? from, String? until = '2026-12-30', int? daysLeft, String kind = 'app'}) =>
    {
      'id': id,
      'origin': 'brand',
      'group': 'cafe',
      'title': '혜택 $id',
      'summary': '한 줄 $id',
      'provider': '브랜드$id',
      'big': '1+1',
      'apply_from': from,
      'apply_until': until,
      if (daysLeft != null) 'days_left': daysLeft,
      'source_url': 'https://example.com/src/$id',
      'cta': {'kind': kind, 'label': '브랜드$id 앱에서 받기', 'url': 'https://example.com/app/$id'},
      'store_state': 'na',
    };

HubBenefit b(String id, {String? from, String? until = '2026-12-30', int? daysLeft, String kind = 'app'}) =>
    HubBenefit.tryParse(item(id, from: from, until: until, daysLeft: daysLeft, kind: kind),
        today: today)!;

final saves = BenefitSaves.instance;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    saves.resetForTest();
  });

  test('저장 → 앱을 다시 켜도 그대로, days_left 만 있던 마감도 날짜로 남는다', () async {
    expect(await saves.add(b('a', until: null, daysLeft: 3), now: now), isTrue);
    await saves.add(b('b'), now: now);
    await saves.add(b('a'), now: now); // 같은 것은 한 번만
    expect(saves.count, 2);

    saves.resetForTest(); // 앱을 다시 켠 것처럼
    await saves.ensureLoaded();
    expect(saves.items.map((e) => e.id), ['a', 'b']);
    expect(saves.items.first.benefit.deadline, DateTime(2026, 12, 26));
    expect(saves.items.first.savedAt, now);
  });

  test('세 칸: 받을 수 있어요(곧 끝나는 순) · 시작 전 · 끝났어요', () async {
    await saves.add(b('far', until: '2027-01-31'), now: now);
    await saves.add(b('soon', until: '2026-12-24'), now: now);
    await saves.add(b('always', until: null), now: now);
    await saves.add(b('later', from: '2026-12-28'), now: now);
    await saves.add(b('gone', until: '2026-12-20'), now: now);
    final s = SavedSections.of(saves.items, now);
    expect(s.now.map((e) => e.id), ['soon', 'far', 'always']);
    expect(s.upcoming.map((e) => e.id), ['later']);
    expect(s.ended.map((e) => e.id), ['gone']);
  });

  test('끝난 혜택 지우기와 되돌리기', () async {
    await saves.add(b('a'), now: now);
    await saves.add(b('gone', until: '2026-12-20'), now: now);
    final (n, before) = await saves.clearEnded(now);
    expect(n, 1);
    expect(saves.items.map((e) => e.id), ['a']);
    await saves.restore(before);
    expect(saves.items.map((e) => e.id), ['a', 'gone']);
  });

  test('새 허브 목록에 같은 혜택이 있으면 저장본을 새 내용으로', () async {
    await saves.add(b('a'), now: now);
    final changed = item('a')..['title'] = '고친 제목';
    await saves.refreshFrom(BenefitHubFeed.fromJson({
      'items': [changed],
      'today': '2026-12-23',
    }));
    expect(saves.items.single.benefit.title, '고친 제목');
    expect(saves.items.single.savedAt, now, reason: '저장한 때는 그대로');
    final prefs = await SharedPreferences.getInstance();
    expect(jsonDecode(prefs.getString('benefit_saved_v1')!)[0]['item']['title'], '고친 제목');
  });

  Future<void> pumpSaved(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SavedBenefitsScreen(now: now)));
    await tester.pumpAndSettle();
  }

  testWidgets('상세 시트 하트: 저장하면 빨간 하트 + 어디서 보는지 안내, 다시 누르면 풀림', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => DamoaDetailSheet.show(context, b('a'), list: 'test', position: 0, now: now),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    await tester.tap(find.byTooltip('저장하기'));
    await tester.pump();
    expect(saves.contains('a'), isTrue);
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(find.text('저장했어요 · MY › 저장한 혜택에서 볼 수 있어요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.textContaining('저장했어요'), findsNothing, reason: '안내는 잠깐만');

    await tester.tap(find.byTooltip('저장 풀기'));
    await tester.pump();
    expect(saves.contains('a'), isFalse);
    expect(find.text('저장을 풀었어요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('로그인 전(canSave false)에는 하트가 없다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => DamoaDetailSheet.show(context, b('a'),
              list: 'test', position: 0, now: now, canSave: false),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('저장하기'), findsNothing);
    expect(find.byIcon(Icons.favorite_border), findsNothing);
  });

  testWidgets('끝난 혜택 상세: 받는 버튼은 잠그고 끝난 날을 알린다, 원문은 열린다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => DamoaDetailSheet.show(context, b('gone', until: '2026-12-20'),
              list: 'test', position: 0, now: now),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('12/20에 끝난 혜택이에요'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '브랜드gone 앱에서 받기')).onPressed,
        isNull);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '원문 글 보기')).onPressed,
        isNotNull);
  });

  testWidgets('저장 목록: 세 칸, 줄 하트로 풀고 되돌리기', (tester) async {
    await saves.add(b('a'), now: now);
    await saves.add(b('later', from: '2026-12-28'), now: now);
    await saves.add(b('gone', until: '2026-12-20'), now: now);
    await pumpSaved(tester);
    expect(find.text('3건'), findsOneWidget);
    for (final t in ['받을 수 있어요', '시작 전']) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text('끝났어요'), findsNWidgets(2), reason: '칸 제목 + 줄의 기간 칩');
    expect(find.text('끝난 혜택 지우기'), findsOneWidget);

    await tester.tap(find.byTooltip('저장 풀기').first);
    await tester.pumpAndSettle();
    expect(saves.contains('a'), isFalse);
    expect(find.text('혜택 a'), findsNothing);
    expect(find.text('저장을 풀었어요'), findsOneWidget);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(saves.contains('a'), isTrue);
    expect(find.text('혜택 a'), findsOneWidget);
  });

  testWidgets('끝난 혜택 지우기를 누르면 끝났어요 칸이 사라진다', (tester) async {
    await saves.add(b('a'), now: now);
    await saves.add(b('gone', until: '2026-12-20'), now: now);
    await pumpSaved(tester);
    await tester.tap(find.text('끝난 혜택 지우기'));
    await tester.pumpAndSettle();
    expect(find.text('끝났어요'), findsNothing);
    expect(find.text('끝난 혜택 1개를 지웠어요'), findsOneWidget);
  });

  testWidgets('저장한 게 없으면 빈 화면과 혜택 보러 가기', (tester) async {
    await pumpSaved(tester);
    expect(find.text('저장한 혜택이 없어요'), findsOneWidget);
    expect(find.text('혜택 보러 가기'), findsOneWidget);
  });
}
