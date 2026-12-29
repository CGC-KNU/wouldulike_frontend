// 쿠폰 사용: PIN → (스탬프 있는 매장만) 직원이 개수 → 사용 완료 (1228).
//
// 지키려는 것
//  1) 스탬프가 없는 매장은 개수 단계 없이 바로 사용 완료.
//  2) 있는 매장은 개수를 고르거나 「안 찍기」를 눌러야 사용 완료.
//  3) 쿠폰은 PIN 때 한 번만 쓰인다. 스탬프가 실패해도 다시 쓰지 않는다.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/coupon/redeem_pin_dialog.dart';
import 'package:new1/services/app_config_service.dart';
import 'package:new1/services/coupon_service.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/castor_screens_test.dart' show installCommonRoutes;
import 'castor/fixtures.dart';
import 'castor/harness.dart';

const _statusPath = '/api/coupons/stamps/my/';
const _addPath = '/api/coupons/stamps/add/';
const _redeemPath = '/api/coupons/redeem/';

CouponRedeemOutcome? _outcome;

Future<void> _open(WidgetTester tester, {bool fromQr = false}) async {
  _outcome = null;
  setPhone(tester);
  SharedPreferences.setMockInitialValues(loggedInPrefs());
  await tester.pumpWidget(castorApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async => _outcome = await showCouponRedeemPinDialog(
            context: context,
            coupon: UserCoupon(
              code: 'ABCD1234',
              status: CouponStatus.issued,
              couponTypeCode: 'POSTA',
              expiresAt: DateTime.now().add(const Duration(days: 2)),
            ),
            restaurantId: 105,
            restaurantName: '라라더',
            fromScreen: 'test',
            initialAddStamp: fromQr,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await _tap(tester, 'open');
  await letItLoad(tester, total: const Duration(seconds: 1));
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await tester.pump();
  await letItLoad(tester, total: const Duration(seconds: 1));
}

Future<void> _typePin(WidgetTester tester) async {
  for (var i = 0; i < AppConfigService.pinLength; i++) {
    await tester.tap(find.text('${(i % 9) + 1}'));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await letItLoad(tester, total: const Duration(seconds: 2));
}

int _calls(String path) =>
    FakeBackend.log.where((l) => l.startsWith('POST $path')).length;

const _ask = '스탬프 몇 개 찍을까요?';

void main() {
  setUpAll(() async {
    HttpOverrides.global = CastorHttpOverrides();
    await loadCastorFonts();
    await buildFakePhotos();
  });

  setUp(() {
    FakeBackend.reset();
    installCommonRoutes();
    final r = FakeBackend.routes;
    r[_statusPath] = (_) => {'current': 3, 'target': 10, 'stamp_enabled': true};
    r['POST $_redeemPath'] = (_) => {'ok': true, 'coupon_code': 'ABCD1234'};
    r['POST $_addPath'] =
        (_) => {'ok': true, 'added': 2, 'current': 5, 'target': 10};
  });

  testWidgets('스탬프 없는 매장: PIN 다음 바로 사용 완료', (tester) async {
    FakeBackend.routes[_statusPath] =
        (_) => {'current': null, 'target': null, 'stamp_enabled': false};
    await _open(tester);
    await _typePin(tester);

    expect(find.text(_ask), findsNothing);
    expect(find.text('사용 완료!'), findsOneWidget);
    expect(find.textContaining('스탬프'), findsNothing);
    await _tap(tester, '확인');
    expect(_outcome!.redeemed, isTrue);
    expect(_outcome!.stampResult, isNull);
    expect(_calls(_addPath), 0);
  });

  testWidgets('스탬프 있는 매장: 개수를 골라 찍어야 사용 완료', (tester) async {
    await _open(tester);
    await _typePin(tester);

    expect(find.text(_ask), findsOneWidget);
    expect(find.text('사용 완료!'), findsNothing);
    expect(_calls(_redeemPath), 1);

    await _tap(tester, '개수를 골라 주세요'); // 아직 꺼진 버튼
    expect(_calls(_addPath), 0);

    await _tap(tester, '2개');
    await _tap(tester, '스탬프 2개 찍기');
    expect(find.text('사용 완료!'), findsOneWidget);
    expect(find.text('스탬프 2개 적립'), findsOneWidget);
    expect(find.text('지금 5 / 10'), findsOneWidget);
    await _tap(tester, '확인');
    expect(_outcome!.stampResult!.added, 2);
    expect(_calls(_redeemPath), 1);
    expect(_calls(_addPath), 1);
  });

  testWidgets('이번에는 안 찍기: 적립 요청 없이 사용 완료', (tester) async {
    await _open(tester);
    await _typePin(tester);
    await _tap(tester, '이번에는 안 찍기');

    expect(find.text('사용 완료!'), findsOneWidget);
    expect(_calls(_addPath), 0);
  });

  testWidgets('하루 한도에 걸리면 이유를 보여 주고 개수를 다시 고를 수 있다', (tester) async {
    FakeBackend.routes['POST $_addPath'] = (_) => FakeResponse.json({
          'detail': '이 식당은 하루 최대 4회까지 스탬프를 적립할 수 있어요.',
          'code': 'stamp_daily_limit_reached',
        }, status: 429);
    await _open(tester);
    await _typePin(tester);
    await _tap(tester, '4개');
    await _tap(tester, '스탬프 4개 찍기');

    expect(find.textContaining('하루 최대 4회'), findsOneWidget);
    expect(find.text(_ask), findsOneWidget);
    await _tap(tester, '이번에는 안 찍기');
    expect(find.text('사용 완료!'), findsOneWidget);
    expect(_calls(_redeemPath), 1);
  });

  testWidgets('PIN이 틀리면 개수 단계로 가지 않는다', (tester) async {
    FakeBackend.routes['POST $_redeemPath'] = (_) =>
        FakeResponse.json({'detail': 'invalid merchant code', 'code': 'invalid_pin'}, status: 403);
    await _open(tester);
    await _typePin(tester);
    expect(find.text(_ask), findsNothing);
    expect(find.text('쿠폰 사용'), findsOneWidget);
  });

  testWidgets('스탬프 현황을 못 불러오면 건너뛴다. QR로 스탬프 매장임을 알면 연다', (tester) async {
    FakeBackend.routes[_statusPath] = (_) => FakeResponse.json({'detail': 'x'}, status: 500);
    await _open(tester);
    await _typePin(tester);
    expect(find.text('사용 완료!'), findsOneWidget);
    await _tap(tester, '확인');

    await _open(tester, fromQr: true);
    await _typePin(tester);
    expect(find.text(_ask), findsOneWidget);
  });

  testWidgets('키 작은 화면(플립 바깥)에서도 넘치지 않는다', (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(361, 399) * tester.view.devicePixelRatio;
    await _typePin(tester);
    expect(find.text(_ask), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('이번에는 안 찍기'));
    await tester.pump();
    await _tap(tester, '이번에는 안 찍기');
    expect(find.text('사용 완료!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('쿠폰을 쓴 기록에 쿠폰 종류 코드가 남는다 — 게시물 코드 쿠폰은 이 값이 그 코드다', (tester) async {
    final events = <String, Map<String, Object>>{};
    AnalyticsLogger.debugOnEvent = (name, p) => events[name] = p;
    addTearDown(() => AnalyticsLogger.debugOnEvent = null);
    await _open(tester);
    await _typePin(tester);
    for (final name in [
      'coupon_use_screen_view',
      'coupon_redeem_attempt',
      'coupon_redeemed',
    ]) {
      expect(events[name]?['coupon_type_code'], 'POSTA', reason: name);
      expect(events[name]?['coupon_code'], 'ABCD1234', reason: name);
    }
  });
}
