import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:new1/benefit_hub/benefit_saves.dart';
import 'package:new1/benefit_hub/benefit_hub_sections.dart';
import 'package:new1/benefit_hub/benefit_widgets.dart';
import 'package:new1/benefit_hub/damoa_text.dart';
import 'package:new1/benefit_hub/damoa_widgets.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';
import 'package:new1/utils/impression_tracker.dart';

final now = DateTime(2026, 12, 23, 10);

/// 허브 앱 API 한 줄 모양(값은 만든 것).
Map<String, dynamic> item(
  String id, {
  String group = 'cafe',
  String origin = 'brand',
  String? title,
  String? summary,
  String? cond,
  int? from1,
  int? to1,
  int? store,
  String? desc,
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
      'summary': summary ?? '한 줄 $id',
      'cond_line': cond,
      'price_from': from1,
      'price_to': to1,
      'restaurant_id': store,
      'description': desc,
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

/// [DamoaText] 는 보이지 않는 이음 글자를 넣어 그리므로 원래 글로 찾는다.
Finder txt(String t) => find.byWidgetPredicate((w) =>
    (w is Text && w.data == t) || (w is DamoaText && w.text.replaceAll('\u00a0', ' ') == t));

const store = DamoaStore(id: 7, name: '샘플식당', couponTitle: '음료 1캔 제공', couponCond: '2인 이상, 평일');

Future<void> pump(WidgetTester tester, BenefitHubFeed f,
    {String? college = '공과대학',
    bool loading = false,
    VoidCallback? onRetry,
    DamoaStores? stores,
    double height = 5000}) async {
  tester.view.physicalSize = Size(1170, height);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: CustomScrollView(slivers: [
        BenefitHubSections(
          feed: f,
          campus: '경북대',
          college: college,
          now: now,
          loading: loading,
          onRetry: onRetry,
          stores: stores ?? const DamoaStores(shown: [store], couponCount: 1),
        ),
      ]),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BenefitSaves.instance.resetForTest();
    ImpressionSession.resetForTest();
  });

  testWidgets('첫 화면: 추천 → 우리 매장 → 내 단과대 → 묶음(허브 차례, 0건 숨김)', (tester) async {
    await pump(
      tester,
      feed([
        item('a'),
        item('b', group: 'cvs', big: '50%'),
        item('c', title: '우리 공대 제휴', summary: '우리 공대 음료 제공', origin: 'council', college: '공과대학', campus: '경북대', scope: 'student_only'),
        item('d', title: 'IT대 제휴', summary: 'IT대 음료 제공', origin: 'council', college: 'IT대학', campus: '경북대'),
      ]),
    );
    expect(find.text('오늘의 추천'), findsOneWidget);
    expect(find.text('우리 매장 쿠폰'), findsOneWidget);
    expect(find.text('내 단과대 제휴'), findsOneWidget);
    expect(find.text('공과대학 한정'), findsWidgets);
    // 다른 단과대 제휴도 거르지 않는다(1223) — 내 단과대 칸에만 안 들어간다
    expect(txt('IT대 음료 제공'), findsWidgets);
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
    await tester.tap(find.widgetWithText(BenefitChip, '편의점'));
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

  testWidgets('받아 둔 목록이면 추천 옆에 받은 때', (tester) async {
    await pump(tester, feed([item('a')], savedAt: DateTime(2026, 12, 23, 9, 5)));
    expect(find.text('오늘 09:05에 받은 목록'), findsOneWidget);
  });

  testWidgets('상세 시트: 받는 법 순서, 버튼은 허브 문구, 원문은 따로', (tester) async {
    await pump(tester, feed([item('a', howTo: '1) 앱 설치 2) 쿠폰함 확인 3) 매장에서 보여 주기')]));
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    expect(find.text('받는 법'), findsOneWidget);
    expect(txt('쿠폰함 확인'), findsOneWidget);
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

  testWidgets('추천은 허브가 고른 것(picks), 묶음 첫 줄에는 추천에 나온 것을 또 넣지 않는다', (tester) async {
    final raw = [for (final id in ['a', 'b', 'c', 'd', 'e']) item(id)];
    final f = BenefitHubFeed.fromJson({
      'items': raw,
      'today': '2026-12-23',
      'groups': [
        {'key': 'cafe', 'label': '카페 · 디저트', 'count': 5}
      ],
      'picks': [
        {'id': 'c', 'why': 'near', 'item': raw[2]},
        {'id': 'a', 'why': 'big', 'item': raw[0]},
      ],
    });
    await pump(tester, f);
    expect([for (final c in tester.widgetList<DamoaRecoCard>(find.byType(DamoaRecoCard))) c.benefit.id],
        ['c', 'a']);
    expect([for (final c in tester.widgetList<DamoaRow>(find.byType(DamoaRow))) c.benefit.id],
        ['b', 'd', 'e']);
    expect(find.text('전체 5 ›'), findsOneWidget, reason: '전체 목록에는 모두 있다');
  });

  testWidgets('우리 매장: 쿠폰이 있으면 사용하기, 없으면 매장 보기 · 불러오는 중 · 없음', (tester) async {
    int? opened;
    await pump(
      tester,
      feed([item('a')]),
      stores: DamoaStores(
        shown: const [store, DamoaStore(id: 8, name: '빈식당', description: '한식')],
        couponCount: 1,
        onOpen: (id, {benefitId}) => opened = id,
      ),
    );
    expect(find.text('쓸 수 있는 쿠폰 1장'), findsOneWidget);
    expect(find.text('사용하기'), findsOneWidget);
    await tester.tap(find.text('매장 보기'));
    expect(opened, 8);
    await pump(tester, feed([item('a')]), stores: const DamoaStores(loading: true));
    expect(find.byType(DamoaRecoSkeleton), findsOneWidget);
    await pump(tester, feed([item('a')]), stores: DamoaStores.none);
    expect(find.textContaining('우리 매장'), findsNothing);
  });

  testWidgets('우리 매장이 받는 제휴: 같은 상세 시트 안에 우리 쿠폰 칸', (tester) async {
    (int, String?)? opened;
    await pump(
      tester,
      feed([item('a', store: 7)]),
      stores: DamoaStores(
        byId: (id) => id == 7 ? store : null,
        onOpen: (id, {benefitId}) => opened = (id, benefitId),
      ),
    );
    await tester.tap(find.byType(DamoaRecoCard));
    await tester.pumpAndSettle();
    expect(find.text('우주라이크 쿠폰도 쓸 수 있어요'), findsOneWidget);
    expect(find.byTooltip('찜하기'), findsOneWidget);
    await tester.tap(find.text('사용하기'));
    await tester.pumpAndSettle();
    expect(opened, (7, 'a'));
    expect(find.byType(DamoaDetailSheet), findsNothing);
  });

  testWidgets('「우주라이크 쿠폰도」는 쓸 쿠폰이 있을 때만, 없어도 매장 칸은 남는다', (tester) async {
    DamoaStores stores(String? coupon) => DamoaStores(
        byId: (id) => id == 7 ? DamoaStore(id: 7, name: '샘플식당', couponTitle: coupon) : null);
    await pump(tester, feed([item('a', store: 7)]), stores: stores('음료 1캔 제공'));
    expect(find.text('우주라이크 쿠폰도'), findsWidgets);
    await pump(tester, feed([item('a', store: 7)]), stores: stores(null));
    expect(find.text('우주라이크 쿠폰도'), findsNothing);
    await tester.tap(find.byType(DamoaRecoCard));
    await tester.pumpAndSettle();
    expect(find.text('우주라이크 쿠폰도'), findsNothing);
    expect(find.text('우주라이크 매장이에요'), findsOneWidget);
    expect(find.text('매장 보기'), findsOneWidget);
  });

  testWidgets('기간이 원문에 없으면 상세에만 알린다', (tester) async {
    await pump(tester, feed([{...item('a', until: null), 'undated': true}]));
    expect(find.textContaining('기간은 원문 확인'), findsNothing);
    await tester.tap(find.byType(DamoaRecoCard).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('기간은 원문 확인'), findsOneWidget);
  });

  testWidgets('페이지를 못 열면 시트 안, 버튼 위에 알린다', (tester) async {
    await pump(tester, feed([item('a', cta: {'kind': 'detail', 'label': '자세히', 'url': '::::'})]));
    await tester.tap(find.byType(DamoaRecoCard));
    await tester.pumpAndSettle();
    await tester.tap(find.text('자세히'));
    await tester.pumpAndSettle();
    expect(find.text('페이지를 열지 못했어요. 다시 눌러 주세요'), findsOneWidget);
    expect(find.byType(DamoaDetailSheet), findsOneWidget);
  });

  testWidgets('상세: 설명과 받는 법을 둘 다, 조건이 설명보다 먼저, 뜻 없는 「혜택」은 크게 안 쓴다', (tester) async {
    await pump(tester, feed([
      item('a', cond: '앱 주문', desc: '자세한 설명', howTo: '앱에서 받기')..addAll({'big': null, 'strength_label': '혜택'}),
    ]));
    await tester.tap(find.byType(DamoaRecoCard));
    await tester.pumpAndSettle();
    expect(find.text('혜택'), findsNothing);
    expect(txt('앱에서 받기'), findsOneWidget);
    expect(tester.getTopLeft(find.text('조건')).dy < tester.getTopLeft(txt('자세한 설명')).dy, isTrue);
  });

  testWidgets('칩 줄은 내려도 위에 남고, 다른 칩을 누르면 새 목록 처음부터', (tester) async {
    await pump(
        tester,
        feed([
          for (var i = 0; i < 18; i++) item('c$i'),
          for (var i = 0; i < 18; i++) item('v$i', group: 'cvs'),
        ]),
        height: 2400);
    await tester.tap(find.widgetWithText(BenefitChip, '카페 · 디저트'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.widgetWithText(BenefitChip, '편의점')).dy, lessThan(20));
    await tester.tap(find.widgetWithText(BenefitChip, '편의점'));
    await tester.pumpAndSettle();
    expect(find.text('18건'), findsOneWidget);
    expect(tester.getTopLeft(find.text('18건')).dy, inInclusiveRange(40, 120));
  });

  testWidgets('0건이면 추천 자리에 안내, 칩은 없다', (tester) async {
    await pump(tester, feed([]));
    expect(find.text('지금 볼 수 있는 혜택이 없어요'), findsOneWidget);
    expect(find.byType(BenefitChip), findsNothing);
  });

  test('가격: 할인율과 맞을 때만, 퍼센트보다 가격을 크게. 1+1 은 그대로 크게', () {
    HubBenefit b(String? big, int? f, int? t) => feed([item('x', big: big, from1: f, to1: t)]).items.single;
    (String?, String?) of(HubBenefit b) => (damoaMain(b), damoaSub(b));
    expect(of(b('50%', 14000, 7000)), ('7,000원', '50%'));
    expect(of(b('30%', 14000, 7000)), ('30%', null), reason: '계산이 안 맞으면 가격을 숨긴다');
    expect(of(b('1+1', 16000, 15250)), ('1+1', '15,250원'));
    expect(of(b('50%', 14000, null)), ('50%', null));
  });

  test('글 다듬기: 이름 · 「기간 미표기」 · 칩과 같은 날짜를 뗀다', () {
    String line(String provider, String summary, {String? until, String origin = 'brand'}) => damoaLine(
        feed([item('x', summary: summary, until: until, origin: origin)..['provider'] = provider]).items.single);
    expect(line('CU (씨유)', 'CU 콜라 1+1 행사'), '콜라 1+1 행사');
    expect(line('가게', '아메리카노 무료 · 기간 미표기'), '아메리카노 무료');
    expect(line('가게', '아메리카노 무료 · 12/30까지', until: '2026-12-30'), '아메리카노 무료');
    expect(line('가게', '아메리카노 무료 · 12/29까지', until: '2026-12-30'), '아메리카노 무료 · 12/29까지');
    expect(line('한끼집', '한끼집: 학생증 제시 음료 제공', origin: 'council'), '학생증 제시 음료 제공');
  });

  test('줄바꿈: 금액은 붙이고, 한글 낱말 안에는 이음 글자', () {
    expect(damoaKeep('3만 원 이상 결제하면 할인을 받아요').startsWith('3만\u00a0원\u00a0이상 결제하면'), isTrue);
    expect(DamoaText.joined('무료 쿠폰').$1, '무\u2060료 쿠\u2060폰');
    expect(DamoaText.joined('1+1').$2, 0);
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
