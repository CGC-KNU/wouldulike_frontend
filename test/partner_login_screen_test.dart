import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/partner_login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

const _stores = [
  {'restaurant_id': 30, 'name': '고니식탁'},
  {'restaurant_id': 31, 'name': '고니식탁 2호점'},
];

/// 매장 검색 + PIN. 정답은 30번 매장 1234. [lockAfterWrong] 번 틀리면 429.
void installFakePartnerAuth({int lockAfterWrong = 99}) {
  var wrong = 0;
  FakeBackend.routes['GET /api/dashboard/restaurants/'] = (req) {
    final q = req.uri.queryParameters['search'] ?? '';
    if (q.length < 2) {
      return {'restaurants': [], 'detail': '매장 이름을 두 글자 이상 입력해 주세요.'};
    }
    return {
      'restaurants':
          _stores.where((s) => (s['name'] as String).contains(q)).toList(),
    };
  };
  FakeBackend.routes['POST /api/dashboard/auth/verify-owner/'] = (req) {
    if (wrong >= lockAfterWrong) {
      return FakeResponse.json({
        'success': false,
        'message': 'PIN 을 여러 번 잘못 입력해서 이 매장은 잠시 잠겼습니다. 15분 뒤에 다시 해 주세요.',
      }, status: 429);
    }
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    if (body['restaurant_id'] == 30 && body['pin'] == '1234') {
      return {'success': true, 'access': 'a', 'refresh': 'r'};
    }
    wrong++;
    return FakeResponse.json({'success': false, 'message': 'PIN이 올바르지 않습니다.'},
        status: 400);
  };
}

Future<void> searchAndSelect(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField), query);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
  await tester.tap(find.text('고니식탁'));
  await tester.pumpAndSettle();
}

Future<void> enterPin(WidgetTester tester, String pin) async {
  await tester.enterText(find.byType(TextField), pin);
  await tester.pump();
  await tester.tap(find.text('로그인'));
  await tester.pumpAndSettle();
}

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previousOverrides);
  setUp(() {
    // 앱에 로그인한 상태에서만 이 화면에 온다. 토큰이 없으면 ApiClient 가 보내지도 않는다.
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'app-token',
      'jwt_refresh_token': 'app-refresh',
      'user_id': 1,
    });
    FakeBackend.reset();
  });

  Future<List<bool?>> open(WidgetTester tester) async {
    final popped = <bool?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped.add(await Navigator.of(context).push<
                  bool>(
              MaterialPageRoute(builder: (_) => const PartnerLoginScreen()))),
          child: const Text('열기'),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    return popped;
  }

  testWidgets('한 글자로는 찾지 않고, 두 글자부터 매장을 보여 준다', (tester) async {
    installFakePartnerAuth();
    await open(tester);
    expect(find.text('로그인'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '고');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('매장 이름을 두 글자 이상 입력해 주세요.'), findsOneWidget);
    expect(FakeBackend.log.where((l) => l.contains('/restaurants/')), isEmpty);

    await tester.enterText(find.byType(TextField), '고니');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('고니식탁'), findsOneWidget);
    expect(find.text('고니식탁 2호점'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '없는매장');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요.'), findsOneWidget);
  });

  testWidgets('매장을 고르고 맞는 PIN 을 넣으면 true 로 닫힌다', (tester) async {
    installFakePartnerAuth();
    final popped = await open(tester);
    await searchAndSelect(tester, '고니');
    // 매장을 고르면 검색창 대신 고른 매장과 PIN 칸이 나온다.
    expect(find.text('변경'), findsOneWidget);
    expect(find.text('4자리 PIN'), findsOneWidget);

    await enterPin(tester, '1234');
    expect(popped, [true]);
    expect(find.byType(PartnerLoginScreen), findsNothing);
  });

  testWidgets('틀린 PIN 은 서버 문구를 보여 주고 PIN 칸을 비운다', (tester) async {
    installFakePartnerAuth();
    final popped = await open(tester);
    await searchAndSelect(tester, '고니');
    await enterPin(tester, '0000');
    expect(find.text('PIN이 올바르지 않습니다.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(popped, isEmpty);
  });

  testWidgets('여러 번 틀려 잠기면(429) 잠금 안내를 보여 준다', (tester) async {
    installFakePartnerAuth(lockAfterWrong: 1);
    await open(tester);
    await searchAndSelect(tester, '고니');
    await enterPin(tester, '0000');
    await enterPin(tester, '1234');
    expect(find.textContaining('잠시 잠겼습니다'), findsOneWidget);
  });

  testWidgets('네 자리를 다 넣기 전에는 로그인 버튼이 꺼져 있다', (tester) async {
    installFakePartnerAuth();
    await open(tester);
    await searchAndSelect(tester, '고니');
    await tester.enterText(find.byType(TextField), '12');
    await tester.pump();
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('사장님이 내보낸 계정은 서버 안내(403)를 그대로 보여 준다', (tester) async {
    installFakePartnerAuth();
    FakeBackend.routes['POST /api/dashboard/auth/verify-owner/'] =
        (_) => FakeResponse.json({
              'success': false,
              'code': 'removed_by_owner',
              'message': '사장님이 내보낸 계정이라 PIN으로 다시 들어올 수 없어요. 사장님께 문의해 주세요.',
            }, status: 403);
    final popped = await open(tester);
    await searchAndSelect(tester, '고니');
    await enterPin(tester, '1234');
    expect(find.textContaining('사장님이 내보낸 계정'), findsOneWidget);
    expect(popped, isEmpty);
  });
}
