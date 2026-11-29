import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/partner/partner_members_page.dart';
import 'package:new1/partner/partner_shell.dart';
import 'package:new1/services/app_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

Map<String, dynamic> member(int id, String role, String name,
        {bool me = false, String? removedAt}) =>
    {
      'id': id,
      'role': role,
      'nickname': name,
      'via': 'kakao',
      'joined_at': '2026-11-01T10:00:00+09:00',
      'removed_at': removedAt,
      'is_me': me,
    };

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previousOverrides);
  setUp(() {
    AppSession.changing = false;
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'app-token',
      'jwt_refresh_token': 'app-refresh',
      'user_id': 1,
    });
    FakeBackend.reset();
  });

  PartnerAccessController accessFor(Map<String, dynamic> me) {
    final stores = [
      for (final s in me['stores'] as List)
        PartnerStore(s['restaurant_id'] as int, s['name'] as String,
            role: s['role'] as String? ?? '')
    ];
    return PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () async => me,
        loadEnabled: () async => true)
      ..state = PartnerAccess.owner
      ..userId = 1
      ..stores = stores
      ..allAccess = me['all_access'] == true;
  }

  Future<void> openShell(
      WidgetTester tester, PartnerAccessController access) async {
    await tester.pumpWidget(MaterialApp(home: PartnerShell(access: access)));
    await tester.pumpAndSettle();
  }

  group('직원 관리 버튼', () {
    testWidgets('사장님에게만 보인다', (tester) async {
      final access = accessFor({
        'is_partner': true,
        'stores': [
          {'restaurant_id': 11, 'name': '고니식탁', 'role': 'OWNER'}
        ],
      });
      await openShell(tester, access);
      expect(find.byTooltip('직원 관리'), findsOneWidget);
    });

    testWidgets('직원에게는 보이지 않는다', (tester) async {
      final access = accessFor({
        'is_partner': true,
        'stores': [
          {'restaurant_id': 11, 'name': '고니식탁', 'role': 'STAFF'}
        ],
      });
      await openShell(tester, access);
      expect(find.text('고니식탁'), findsWidgets);
      expect(find.byTooltip('직원 관리'), findsNothing);
    });
  });

  testWidgets('모든 매장 계정은 대학가 → 매장 드롭다운으로 골라 들어가고 직원 관리도 연다', (tester) async {
    FakeBackend.routes['GET /api/partner/all-stores/'] = (_) => {
          'stores': [
            {'restaurant_id': 22, 'name': '가나다 분식', 'campus': '영남대'},
            {'restaurant_id': 11, 'name': '고니식탁', 'campus': '경북대'},
            {'restaurant_id': 44, 'name': '대학가 모름', 'campus': ''},
          ]
        };
    final me = {'is_partner': true, 'stores': [], 'all_access': true};
    final access = accessFor(me);
    await openShell(tester, access);

    expect(find.text('관리자 · 모든 매장'), findsOneWidget);
    expect(find.text('전체 대학가'), findsOneWidget);
    expect(find.text('매장 선택 (3곳)'), findsOneWidget);

    // 대학가 드롭다운 — 대학가별 매장 수, 모르는 매장은 '기타'로 묶인다.
    await tester.tap(find.byKey(const ValueKey('admin-campus-field')));
    await tester.pumpAndSettle();
    expect(find.text('경북대 · 1곳'), findsOneWidget);
    expect(find.text('기타 · 1곳'), findsOneWidget);
    await tester.tap(find.text('경북대 · 1곳'));
    await tester.pumpAndSettle();
    expect(find.text('매장 선택 (1곳)'), findsOneWidget);

    // 매장 드롭다운에는 고른 대학가의 매장만 나온다.
    await tester.tap(find.byKey(const ValueKey('admin-store-field')));
    await tester.pumpAndSettle();
    expect(find.text('가나다 분식'), findsNothing);
    await tester.tap(find.text('고니식탁').last);
    await tester.pumpAndSettle();

    // 대학가를 바꾸면 그 대학가에 없는 매장 선택은 풀린다.
    await tester.tap(find.byKey(const ValueKey('admin-campus-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('영남대 · 1곳'));
    await tester.pumpAndSettle();
    expect(find.text('매장 선택 (1곳)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('admin-campus-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('경북대 · 1곳'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-store-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('고니식탁').last);
    await tester.pumpAndSettle();

    // 이름 검색 — 고른 대학가(지금 경북대) 안에서 매장 드롭다운을 좁힌다.
    await tester.enterText(
        find.byKey(const ValueKey('admin-store-search')), '없는이름');
    await tester.pump();
    expect(find.text('고니식탁'), findsOneWidget); // 이미 고른 매장은 그대로 보인다
    await tester.enterText(
        find.byKey(const ValueKey('admin-store-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('admin-campus-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('전체 대학가 · 3곳'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('admin-store-search')), '가나');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('admin-store-field')));
    await tester.pumpAndSettle();
    expect(find.text('가나다 분식 · 영남대'), findsOneWidget);
    expect(find.text('고니식탁 · 경북대'), findsNothing);
    await tester.tap(find.text('가나다 분식 · 영남대'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('들어가기'));
    await tester.pumpAndSettle();

    // 매장 화면으로 들어갔다 — 직원 관리·매장 변경 버튼.
    expect(find.text('관리자 · 모든 매장'), findsNothing);
    expect(find.byTooltip('직원 관리'), findsOneWidget);
    expect(find.byTooltip('매장 변경'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    access.dispose(); // 들어갈 때 권한 확인이 남긴 만료 타이머 정리
  });

  testWidgets('직원 관리에서 직원을 내보내고 다시 허용한다', (tester) async {
    var removed = false;
    final calls = <String>[];
    FakeBackend.routes['GET /api/partner/members/'] = (req) {
      expect(req.uri.queryParameters['restaurant_id'], '11');
      return {
        'restaurant_id': 11,
        'members': [
          member(1, 'OWNER', '사장', me: true),
          if (!removed) member(2, 'STAFF', '알바'),
        ],
        'removed': [
          if (removed)
            member(2, 'STAFF', '알바', removedAt: '2026-11-29T10:00:00+09:00'),
        ],
      };
    };
    FakeBackend.routes['POST /api/partner/members/2/remove/'] = (_) {
      calls.add('remove');
      removed = true;
      return {'success': true};
    };
    FakeBackend.routes['POST /api/partner/members/2/allow/'] = (_) {
      calls.add('allow');
      return {'success': true};
    };

    await tester.pumpWidget(const MaterialApp(
        home: PartnerMembersPage(store: PartnerStore(11, '고니식탁'))));
    await tester.pumpAndSettle();
    expect(find.text('사장님'), findsOneWidget);
    expect(find.text('직원'), findsOneWidget);
    expect(find.text('나'), findsOneWidget);
    // 사장님 자신 줄에는 내보내기가 없고, 직원 줄에만 있다.
    expect(find.text('내보내기'), findsOneWidget);

    await tester.tap(find.text('내보내기'));
    await tester.pumpAndSettle();
    expect(find.text('직원을 내보낼까요?'), findsOneWidget);
    await tester.tap(find.text('내보내기').last);
    await tester.pumpAndSettle();
    expect(calls, ['remove']);
    expect(find.text('내보낸 계정'), findsOneWidget);
    expect(find.text('다시 허용'), findsOneWidget);

    await tester.tap(find.text('다시 허용'));
    await tester.pumpAndSettle();
    expect(calls, ['remove', 'allow']);
  });

  testWidgets('직원이 직원 관리를 부르면 서버의 사장님 전용 안내를 보여 준다', (tester) async {
    FakeBackend.routes['GET /api/partner/members/'] = (_) => FakeResponse.json(
        {'detail': '인원 관리는 사장님만 할 수 있어요.', 'code': 'owner_only'},
        status: 403);
    await tester.pumpWidget(const MaterialApp(
        home: PartnerMembersPage(store: PartnerStore(11, '고니식탁'))));
    await tester.pumpAndSettle();
    expect(find.text('인원 관리는 사장님만 할 수 있어요.'), findsOneWidget);
  });

  test('me 의 all_access 는 붙은 매장이 없어도 파트너로 본다', () async {
    final c = PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () async =>
            {'is_partner': true, 'stores': [], 'all_access': true},
        loadEnabled: () async => true);
    expect(await c.check(), isTrue);
    expect(c.allAccess, isTrue);
    expect(c.stores, isEmpty);
    c.dispose();
  });

  test('me 의 매장 역할을 읽는다', () async {
    final c = PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () async => {
              'is_partner': true,
              'stores': [
                {'restaurant_id': 11, 'name': '고니식탁', 'role': 'STAFF'}
              ],
            },
        loadEnabled: () async => true);
    expect(await c.check(), isTrue);
    expect(c.allAccess, isFalse);
    expect(c.stores.single.isStoreOwner, isFalse);
    c.dispose();
  });
}
