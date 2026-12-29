import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/coupon/limited_coupon_offer_flow.dart';
import 'package:new1/coupon/limited_coupon_pick_sheet.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/coupon_code_origin.dart';
import 'package:new1/services/deep_link_router.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/widgets/referral_code_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

const _accept = 'POST /api/coupons/referrals/accept/';
const _claim = 'POST /api/coupons/limited/claim/';
const _offers = '/api/coupons/limited/offers/';

const _offer = {
  'coupon_type_code': 'POSTA',
  'coupon_type_title': '게시물 쿠폰',
  'source': 'CODE',
  'event_kind': 'special',
  'claimed': false,
  'pick_count': 1,
  'remaining_count': 1,
  'restaurants': [
    {'restaurant_id': 7, 'name': '검증 식당', 'title': '음료'}
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = HttpOverrides.current;
  late List<Map<String, Object>> claims;

  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previous);
  setUp(() {
    claims = [];
    AnalyticsLogger.debugOnEvent = (name, p) {
      if (name == 'coupon_claim') claims.add(p);
    };
    FakeBackend.reset();
    AppSession.changing = false;
    DeepLinkService.instance.consumePendingTarget();
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'a',
      'jwt_refresh_token': 'r',
      'user_id': 1,
      'access_expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
    });
    FakeBackend.routes[_claim] = (_) => {
          'ok': true,
          'issued_coupons': [
            {'code': 'C-7', 'restaurant_id': 7, 'coupon_type_code': 'POSTA'}
          ],
        };
  });
  tearDown(() => AnalyticsLogger.debugOnEvent = null);

  void acceptWith(Map<String, Object?> extra) =>
      FakeBackend.routes[_accept] = (_) => {
            'ok': true,
            'code_kind': 'event',
            'event_kind': 'special',
            ...extra,
          };

  Future<BuildContext> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('홈'))));
    return tester.element(find.text('홈'));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 40));
  }

  /// OS 가 넘긴 주소를 실제 경로(handleUri → 라우터)로 연다.
  Future<void> openLink(WidgetTester tester, String url) async {
    final context = await open(tester);
    DeepLinkService.instance.handleUri(Uri.parse(url));
    final target = DeepLinkService.instance.consumePendingTarget()!;
    DeepLinkRouter.open(context, target);
    await settle(tester);
  }

  Future<void> pick(WidgetTester tester) async {
    await tester.tap(find.text('검증 식당'));
    await tester.pump();
    await tester.tap(find.text('이 식당 쿠폰 받기'));
    await settle(tester);
  }

  const bridge =
      'https://cgc-knu.github.io/wouldulike_deeplink/?type=code&id=posta&src=';

  testWidgets('바로 받는 쿠폰: 게시물 코드와 링크 종류가 남는다', (tester) async {
    acceptWith({
      'issued_coupons': [
        {'code': 'C-1', 'restaurant_id': 1}
      ]
    });
    await openLink(tester, '${bridge}code_qr');
    expect(claims, hasLength(1));
    expect(claims.single['coupon_code'], 'C-1');
    expect(claims.single['entry_code'], 'POSTA');
    expect(claims.single['link_source'], 'code_qr');
    expect(claims.single['source'], 'code_link', reason: '전부터 쓰던 값은 그대로');
    await finish(tester);
  });

  testWidgets('골라 받는 쿠폰: 매장을 고른 뒤에도 코드와 링크 종류가 남는다', (tester) async {
    acceptWith({'select_offer': _offer});
    await openLink(tester, '${bridge}code_link');
    expect(claims, isEmpty, reason: '고르기 전에는 받은 게 아니다');
    await pick(tester);
    expect(claims, hasLength(1));
    expect(claims.single['coupon_code'], 'C-7');
    expect(claims.single['restaurant_id'], 7);
    expect(claims.single['entry_code'], 'POSTA');
    expect(claims.single['link_source'], 'code_link');
    expect(claims.single['source'], 'limited_coupon_sheet');
    await finish(tester);
  });

  testWidgets('고르다 닫고 앱을 다시 켜 이어 받아도 남는다', (tester) async {
    acceptWith({'select_offer': _offer});
    await openLink(tester, '${bridge}code_link');
    Navigator.of(tester.element(find.byType(LimitedCouponPickSheet))).pop();
    await settle(tester);
    expect(claims, isEmpty);

    FakeBackend.routes[_offers] = (_) => {
          'results': [_offer]
        };
    final context = await open(tester);
    LimitedCouponOfferFlow.maybePresent(context);
    await settle(tester);
    await pick(tester);
    expect(claims.single['entry_code'], 'POSTA');
    expect(claims.single['link_source'], 'code_link');
    await finish(tester);
  });

  testWidgets('손으로 넣은 코드는 manual 로 남는다', (tester) async {
    acceptWith({
      'issued_coupons': [
        {'code': 'C-1', 'restaurant_id': 1}
      ]
    });
    presentReferralCodeSheet(await open(tester));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'posta');
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await settle(tester);
    expect(claims.single['entry_code'], 'POSTA');
    expect(claims.single['link_source'], 'manual');
    expect(claims.single['source'], 'referral_code_sheet');
    await finish(tester);
  });

  testWidgets('친구 초대 코드는 기록에 싣지 않는다', (tester) async {
    acceptWith({
      'code_kind': 'referral',
      'event_kind': null,
      'issued_coupons': [
        {'code': 'C-1', 'restaurant_id': 1}
      ]
    });
    await openLink(tester, '${bridge}code_link');
    expect(claims.single.containsKey('entry_code'), isFalse);
    expect(claims.single.values, isNot(contains('POSTA')));
    await finish(tester);
  });

  test('계정을 바꾸면 앞사람이 들어온 길을 쓰지 않는다', () async {
    await CouponCodeOrigin.save('POSTA',
        const CouponCodeOrigin(entryCode: 'POSTA', linkSource: 'code_link'));
    expect((await CouponCodeOrigin.find('POSTA'))?.linkSource, 'code_link');
    (await SharedPreferences.getInstance()).setInt('user_id', 2);
    expect(await CouponCodeOrigin.find('POSTA'), isNull);
  });

  test('저장된 값이 깨져 있어도 쿠폰 받기를 막지 않는다', () async {
    (await SharedPreferences.getInstance())
        .setString('coupon_code_origins', '깨진 값');
    expect(await CouponCodeOrigin.find('POSTA'), isNull);
    await CouponCodeOrigin.save('POSTA',
        const CouponCodeOrigin(entryCode: 'POSTA', linkSource: 'code_qr'));
    expect((await CouponCodeOrigin.find('POSTA'))?.linkSource, 'code_qr');
  });
}
