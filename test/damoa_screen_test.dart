import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:new1/benefit_hub/benefit_saves.dart';
import 'package:new1/benefit_hub/benefit_hub_sections.dart';
import 'package:new1/benefit_hub/damoa_widgets.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';

final now = DateTime(2026, 12, 23, 10);

/// 허브 앱 API 한 줄 모양(값은 만든 것).
Map<String, dynamic> item(
  String id, {
  String group = 'cafe',
  String origin = 'brand',
  String? title,
  String? big = '1+1',
  String? from,
  String? until = '2026-12-30',
  Map<String, dynamic>? cta,
  String? college,
  String? campus,
  String scope = 'anyone',
  String? howTo,
}) =>
    {
      'id': id,
      'origin': origin,
      'group': group,
      'title': title ?? '혜택 $id',
      'summary': '한 줄 $id',
      'provider': '브랜드$id',
      'big': big,
      'strength_label': big,
      'apply_from': from,
      'apply_until': until,
      'student_scope': scope,
      'campus': campus,
      'college': college,
      'how_to': howTo,
      'source_url': 'https://example.com/src/$id',
      'source_label': '@brand$id 인스타',
      'cta': cta ?? {'kind': 'app', 'label': '브랜드$id 앱에서 받기', 'url': 'https://example.com/app/$id'},
      'store_state': 'na',
    };

BenefitHubFeed feed(List<Map<String, dynamic>> items, {DateTime? savedAt}) {
  final f = BenefitHubFeed.fromJson({
    'items': items,
    'today': '2026-12-23',
    'synced_at': '2026-12-23T09:00:00+09:00',
    'groups': [
      {'key': 'food', 'label': '음식', 'count': 0},
      {'key': 'cvs', 'label': '편의점', 'count': 1},
      {'key': 'cafe', 'label': '카페 · 디저트', 'count': 3},
    ],
  });
  return savedAt == null ? f : f.copyWith(savedAt: savedAt);
}

Future<void> pump(WidgetTester tester, BenefitHubFeed f,
    {String? college = '공과대학', bool loading = false, VoidCallback? onRetry}) async {
  tester.view.physicalSize = const Size(1170, 5000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: BenefitHubSections(
          feed: f,
          campus: '경북대',
          college: college,
          now: now,
          loading: loading,
          onRetry: onRetry,
          onPickCollege: () {},
          wouldulikeSection: const Text('우리 매장 쿠폰'),
          partners: PartnerBenefitInfo(
            restaurants: const [],
            isInProgress: (_) => false,
            stampLabel: (_) => '',
            couponLabel: (_) => '',
            onOpen: (_) {},
            onOpenCouncilMatch: (_, __) {},
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BenefitSaves.instance.resetForTest();
  });

  testWidgets('첫 화면: 추천 → 우리 매장 → 내 단과대 → 묶음(허브 차례, 0건 숨김)', (tester) async {
    await pump(
      tester,
      feed([
        item('a'),
        item('b', group: 'cvs', big: '50%'),
        item('c', title: '우리 공대 제휴', origin: 'council', college: '공과대학', campus: '경북대', scope: 'student_only'),
        item('d', title: 'IT대 제휴', origin: 'council', college: 'IT대학', campus: '경북대'),
      ]),
    );
    expect(find.text('오늘의 추천'), findsOneWidget);
    expect(find.text('우리 매장 쿠폰'), findsOneWidget);
    expect(find.text('내 단과대 제휴'), findsOneWidget);
    expect(find.text('공과대학 한정'), findsWidgets);
    // 다른 단과대 제휴도 거르지 않는다(1223) — 내 단과대 칸에만 안 들어간다
    expect(find.text('IT대 제휴'), findsWidgets);
    // 묶음: 허브 차례(편의점 → 카페), count 0 인 음식은 칩도 칸도 없음
    expect(find.text('음식'), findsNothing);
    final cvs = tester.getTopLeft(find.text('편의점').last).dy;
    final cafe = tester.getTopLeft(find.text('카페 · 디저트').last).dy;
    expect(cvs < cafe, isTrue);
    // 순서 확인: 화면 위에서부터 추천 → 우리 매장 → 내 단과대
    final y = [
      for (final t in ['오늘의 추천', '우리 매장 쿠폰', '내 단과대 제휴']) tester.getTopLeft(find.text(t)).dy
    ];
    expect(y, orderedEquals([...y]..sort()));
  });

  testWidgets('칩을 누르면 그 묶음만', (tester) async {
    await pump(tester, feed([item('a'), item('b', group: 'cvs'), item('c')]));
    await tester.tap(find.widgetWithText(InkWell, '편의점').first);
    await tester.pumpAndSettle();
    expect(find.text('1건'), findsOneWidget);
    expect(find.text('카페 · 디저트'), findsOneWidget, reason: '칩만 남고 카페 칸은 사라진다');
  });

  testWidgets('못 받았을 때: 추천 자리에 다시 시도, 우리 매장은 그대로', (tester) async {
    var retried = 0;
    await pump(tester, BenefitHubFeed.failedEmpty, onRetry: () => retried++);
    expect(find.text('혜택을 불러오지 못했어요'), findsOneWidget);
    expect(find.text('우리 매장 쿠폰'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    expect(retried, 1);
  });

  testWidgets('불러오는 중이면 빈 글 대신 회색 카드', (tester) async {
    await pump(tester, BenefitHubFeed.empty, loading: true);
    expect(find.byType(DamoaRecoSkeleton), findsOneWidget);
    expect(find.text('지금 볼 수 있는 혜택이 없어요'), findsNothing);
  });

  testWidgets('저장한 목록이면 머리에 저장 시각', (tester) async {
    await pump(tester, feed([item('a')], savedAt: DateTime(2026, 12, 23, 9, 5)));
    expect(find.text('12/23 09:05에 저장한 목록이에요'), findsOneWidget);
  });

  testWidgets('상세 시트: 받는 법 순서, 버튼은 허브 문구, 원문은 따로', (tester) async {
    await pump(tester, feed([item('a', howTo: '1) 앱 설치 2) 쿠폰함 확인 3) 매장에서 보여 주기')]));
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    expect(find.text('받는 법'), findsOneWidget);
    expect(find.text('쿠폰함 확인'), findsOneWidget);
    expect(find.text('브랜드a 앱에서 받기'), findsOneWidget);
    expect(find.text('원문 글 보기'), findsOneWidget);
    expect(find.text('출처 · @branda 인스타'), findsOneWidget);
  });

  testWidgets('시작 전이면 받기 비활성 + 안내, 원문은 볼 수 있음', (tester) async {
    await pump(tester, feed([item('a', from: '2026-12-26')]));
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    expect(find.text('12/26부터 받을 수 있어요'), findsOneWidget);
    final btn = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '브랜드a 앱에서 받기'));
    expect(btn.onPressed, isNull);
    final src = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '원문 글 보기'));
    expect(src.onPressed, isNotNull);
  });

  testWidgets('시작 전이어도 버튼이 원문 보기면 잠그지 않는다', (tester) async {
    await pump(tester, feed([
      item('a', from: '2026-12-26', cta: {'kind': 'source', 'label': '상세 보기', 'url': 'https://example.com/src/a'}),
    ]));
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    final btn = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '상세 보기'));
    expect(btn.onPressed, isNotNull);
    expect(find.text('12/26부터 받을 수 있어요'), findsNothing);
    expect(find.text('12/26부터'), findsWidgets, reason: '기간 칩으로는 알린다');
  });

  testWidgets('버튼 없음(none)이면 주 버튼을 안 그리고, 원문 버튼이 주 버튼과 같으면 하나만', (tester) async {
    await pump(tester, feed([
      item('a', cta: {'kind': 'none'}),
      item('b', cta: {'kind': 'source', 'label': '상세 보기', 'url': 'https://example.com/src/b'}),
    ]));
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, '원문 글 보기'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    Navigator.of(tester.element(find.text('원문 글 보기'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DamoaRecoCard).at(1));
    await tester.pumpAndSettle();
    expect(find.text('상세 보기'), findsOneWidget);
    expect(find.text('원문 글 보기'), findsNothing);
  });

  test('받는 법 나누기', () {
    expect(DamoaDetailSheet.steps('1) 가 2) 나'), ['가', '나']);
    expect(DamoaDetailSheet.steps('한 줄만'), ['한 줄만']);
    expect(DamoaDetailSheet.steps('첫째\n둘째'), ['첫째', '둘째']);
    expect(DamoaDetailSheet.steps(null), isEmpty);
    // 「2) 매장에서 1+1」처럼 숫자가 하나뿐이면 나누지 않는다
    expect(DamoaDetailSheet.steps('쿠폰 1) 하나'), ['쿠폰 1) 하나']);
  });

  test('기간 칩: 시작 전 · 3일 안 · 그 뒤 · 모름', () {
    final f = feed([
      item('a', from: '2026-12-26'),
      item('b', until: '2026-12-25'),
      item('c', until: '2026-12-31'),
      item('d', until: null),
    ]);
    String? label(int i) => damoaPeriodTag(f.items[i], now)?.label;
    expect(label(0), '12/26부터');
    expect(label(1), 'D-2');
    expect(label(2), '12/31까지');
    expect(label(3), isNull, reason: '「기간 없음」이라고 쓰지 않는다');
  });
}
