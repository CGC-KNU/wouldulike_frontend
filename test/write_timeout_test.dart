// 쓰기 요청 시간 제한 · 서버 문구 거르기(1211).
//
// - 서버가 멈추면 쓰기도 20초에 끊고, 스탬프는 「결과 모름」, 쿠폰 사용은 쿠폰 상태를 다시 읽어 가린다.
// - 500 의 「internal error」 · 영어 4xx 문구는 화면에 내지 않는다.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/coupon/stamp_add_dialog.dart';
import 'package:new1/errors/app_error.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/coupon_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previous);
  setUp(() {
    FakeBackend.reset();
    AppSession.changing = false;
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'account-a',
      'jwt_refresh_token': 'refresh-a',
      'user_id': 1,
      'access_expires_at':
          DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
    });
  });

  const stampPath = 'POST /api/coupons/stamps/add/';
  const redeemPath = 'POST /api/coupons/redeem/';
  const checkPath = 'POST /api/coupons/check/';

  /// [run] 을 시작해 두고 가짜 시계를 쓰기 제한보다 조금 더 흘린 뒤 결과를 받는다.
  Future<T> afterWriteTimeout<T>(
      WidgetTester tester, Future<T> Function() run) async {
    T? result;
    Object? error;
    run().then((v) => result = v, onError: (Object e) => error = e);
    await tester.pump(ApiClient.writeTimeout + const Duration(seconds: 1));
    // 시간 초과 뒤 확인 요청 같은 후속 처리가 끝나게 한 번 더
    await tester.pump(const Duration(milliseconds: 10));
    if (error != null) throw error!;
    expect(result, isNotNull, reason: '쓰기 제한 뒤에도 결과가 안 나왔다');
    return result as T;
  }

  group('readableServerText', () {
    test('영어 · 기술 문구는 버리고 한글 문장만 남긴다', () {
      expect(readableServerText('internal error'), isNull);
      expect(readableServerText('not found'), isNull);
      expect(readableServerText("['coupon not active']"), isNull);
      expect(readableServerText(null), isNull);
      expect(readableServerText('  이미 사용한 쿠폰이에요.  '), '이미 사용한 쿠폰이에요.');
    });
  });

  group('스탬프 적립', () {
    testWidgets('서버가 멈추면 20초에 끊고 「결과 모름」으로 돌려준다', (tester) async {
      FakeBackend.routes[stampPath] = (_) => FakeResponse.hang();
      final r = await afterWriteTimeout(
        tester,
        () => CouponService.addStamp(restaurantId: 317, pin: '1234'),
      );
      expect(r.isSuccess, isFalse);
      expect(r.resultUnknown, isTrue);
      expect(r.errorMessage, contains('확인하지 못했어요'));
    });

    testWidgets('500 의 internal error 는 화면 문구로 쓰지 않는다', (tester) async {
      FakeBackend.routes[stampPath] =
          (_) => FakeResponse.json({'detail': 'internal error'}, status: 500);
      final r = await tester.runAsync(
          () => CouponService.addStamp(restaurantId: 317, pin: '1234'));
      expect(r!.isSuccess, isFalse);
      expect(r.resultUnknown, isFalse);
      expect(r.errorMessage, isNot(contains('internal')));
      expect(r.errorMessage, contains('잠시 후 다시 시도'));
    });

    testWidgets('서버가 준 한글 이유(429)는 그대로 쓴다', (tester) async {
      FakeBackend.routes[stampPath] = (_) => FakeResponse.json({
            'detail': '이 식당은 하루 최대 4회까지 스탬프를 적립할 수 있어요.',
            'code': 'stamp_daily_limit_reached',
          }, status: 429);
      final r = await tester.runAsync(
          () => CouponService.addStamp(restaurantId: 317, pin: '1234'));
      expect(r!.errorMessage, '이 식당은 하루 최대 4회까지 스탬프를 적립할 수 있어요.');
    });
  });

  group('쿠폰 사용', () {
    Map<String, dynamic> couponJson(String status) => {
          'code': 'C1',
          'status': status,
          'restaurant_id': 317,
          'coupon_type': {'code': 'T', 'title': '음료'},
        };

    testWidgets('시간 초과 뒤 확인해 보니 쓰였으면 성공으로 본다', (tester) async {
      FakeBackend.routes[redeemPath] = (_) => FakeResponse.hang();
      FakeBackend.routes[checkPath] = (_) => couponJson('REDEEMED');
      final r = await afterWriteTimeout(
        tester,
        () => CouponService.redeemCouponWithoutThrow(
            couponCode: 'C1', restaurantId: 317, pin: '1234'),
      );
      expect(r.isSuccess, isTrue);
      expect(FakeBackend.log, contains('POST /api/coupons/check/'));
    });

    testWidgets('시간 초과 뒤 아직 안 쓰였으면 다시 시도를 안내한다', (tester) async {
      FakeBackend.routes[redeemPath] = (_) => FakeResponse.hang();
      FakeBackend.routes[checkPath] = (_) => couponJson('ISSUED');
      final r = await afterWriteTimeout(
        tester,
        () => CouponService.redeemCouponWithoutThrow(
            couponCode: 'C1', restaurantId: 317, pin: '1234'),
      );
      expect(r.isSuccess, isFalse);
      expect(r.failReason, 'timeout');
      expect(r.errorMessage, contains('다시 시도'));
    });

    testWidgets('확인도 실패하면 쿠폰함 확인을 안내한다', (tester) async {
      FakeBackend.routes[redeemPath] = (_) => FakeResponse.hang();
      FakeBackend.routes[checkPath] =
          (_) => FakeResponse.json({'detail': 'internal error'}, status: 500);
      final r = await afterWriteTimeout(
        tester,
        () => CouponService.redeemCouponWithoutThrow(
            couponCode: 'C1', restaurantId: 317, pin: '1234'),
      );
      expect(r.isSuccess, isFalse);
      expect(r.failReason, 'timeout_unknown');
      expect(r.errorMessage, contains('쿠폰함'));
    });

    testWidgets('영어 404 「not found」 는 화면 문구로 쓰지 않는다', (tester) async {
      FakeBackend.routes[redeemPath] =
          (_) => FakeResponse.json({'detail': 'not found'}, status: 404);
      final r = await tester.runAsync(() =>
          CouponService.redeemCouponWithoutThrow(
              couponCode: 'C1', restaurantId: 317, pin: '1234'));
      expect(r!.isSuccess, isFalse);
      expect(r.errorMessage, isNot(contains('not found')));
    });

    testWidgets('500 의 internal error 는 화면 문구로 쓰지 않는다', (tester) async {
      FakeBackend.routes[redeemPath] =
          (_) => FakeResponse.json({'detail': 'internal error'}, status: 500);
      final r = await tester.runAsync(() =>
          CouponService.redeemCouponWithoutThrow(
              couponCode: 'C1', restaurantId: 317, pin: '1234'));
      expect(r!.errorMessage, isNot(contains('internal')));
    });
  });

  testWidgets('결과 모름 창에는 「다시 시도」가 없다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showStampResultUnknownDialog(context, '안내'),
            child: const Text('열기'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('적립 결과를 확인하지 못했어요'), findsOneWidget);
    expect(find.text('다시 시도'), findsNothing);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(find.text('적립 결과를 확인하지 못했어요'), findsNothing);
  });
}
