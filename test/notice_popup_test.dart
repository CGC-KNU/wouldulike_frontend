import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/home.dart';
import 'package:new1/main2.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/popup/home_popups.dart';
import 'package:new1/services/popup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

Map<String, dynamic> _popup(int id, String link,
        {String image = 'https://example.test/p.png'}) =>
    {
      'id': id,
      'title': 'p$id',
      'image_url': image,
      'instagram_url': link,
      'is_active': true,
      'display_order': 0,
    };

const _notice = 'https://wouldulike.kr/privacy/';
const _promo = 'https://www.instagram.com/p/abc/';

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() {
    HttpOverrides.global = CastorHttpOverrides();
    // 1x1 PNG
    fakePhotos.add(base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='));
  });
  tearDownAll(() => HttpOverrides.global = previousOverrides);
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'welcome_coupon_dialog_dismissed': true});
    FakeBackend.reset();
    PolicyNoticeFlow.reset();
  });

  final opened = <PartnerAccessController>[];

  // 이벤트 탭에 새로 들어온 것과 같다 — 화면을 버리고 다시 만든다.
  Future<void> enter(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: HomeContent())));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> leave(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (final access in opened) {
      access.dispose();
    }
    opened.clear();
    await tester.pump(const Duration(seconds: 5));
  }

  for (final button in ['닫기', '다시 보지 않기']) {
    testWidgets('약관 안내는 「$button」로 닫으면 다시 뜨지 않는다', (tester) async {
      FakeBackend.routes['/trends/popup_campaigns/'] =
          (_) => [_popup(29, _notice)];
      await enter(tester);
      expect(find.text('다시 보지 않기'), findsOneWidget);
      expect(find.text('오늘 그만 보기'), findsNothing);
      await tap(tester, button);

      await enter(tester);
      expect(find.text('닫기'), findsNothing);

      // 새 안내(다른 번호)는 뜬다.
      FakeBackend.routes['/trends/popup_campaigns/'] =
          (_) => [_popup(30, _notice)];
      await enter(tester);
      expect(find.text('닫기'), findsOneWidget);
      await leave(tester);
    });
  }

  testWidgets('홍보 팝업은 예전처럼 「닫기」 뒤에 다시 뜬다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(28, _promo)];
    await enter(tester);
    expect(find.text('오늘 그만 보기'), findsOneWidget);
    await tap(tester, '닫기');
    await enter(tester);
    expect(find.text('닫기'), findsOneWidget);
    await tap(tester, '오늘 그만 보기');
    await enter(tester);
    expect(find.text('닫기'), findsNothing);
    await leave(tester);
  });

  testWidgets('같이 뜬 안내를 보고 닫으면 다음에는 홍보만 뜬다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(29, _notice), _popup(28, _promo)];
    await enter(tester);
    await tap(tester, '닫기');
    await enter(tester);
    expect(find.text('오늘 그만 보기'), findsOneWidget);
    expect(find.text('다시 보지 않기'), findsNothing);
    await leave(tester);
  });

  testWidgets('그림을 못 받은 안내는 닫아도 다음에 다시 뜬다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(29, _notice, image: 'https://example.test/none')];
    await enter(tester);
    await tap(tester, '닫기');
    await enter(tester);
    expect(find.text('닫기'), findsOneWidget);
    await leave(tester);
  });

  // 앱을 새로 켠 것과 같다.
  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PolicyNoticeFlow.reset();
    final access = PartnerAccessController(
        loadUser: () async => null,
        loadMe: () async => <String, dynamic>{},
        loadEnabled: () async => false);
    opened.add(access);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
        home: MainAppScreen(partnerAccess: access)));
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('앱을 켜면 지도 홈에서 약관 안내만 한 번 뜬다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(28, _promo), _popup(29, _notice)];
    await launch(tester);
    expect(find.text('다시 보지 않기'), findsOneWidget);
    await tap(tester, '닫기');
    expect(find.text('닫기'), findsNothing);

    await launch(tester);
    expect(find.text('닫기'), findsNothing);

    // 이벤트 탭에서도 안내는 빠지고 홍보만 남는다.
    await tester.tap(find.text('이벤트').last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('오늘 그만 보기'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('홍보 팝업만 있으면 지도 홈에는 뜨지 않는다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(28, _promo)];
    await launch(tester);
    expect(find.text('닫기'), findsNothing);
    await leave(tester);
  });

  testWidgets('그림을 못 받으면 지도 홈에 띄우지 않고 다음에 다시 시도한다', (tester) async {
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(29, _notice, image: 'https://example.test/none')];
    await launch(tester);
    expect(find.text('닫기'), findsNothing);
    FakeBackend.routes['/trends/popup_campaigns/'] =
        (_) => [_popup(29, _notice)];
    await launch(tester);
    expect(find.text('다시 보지 않기'), findsOneWidget);
    await leave(tester);
  });

  test('약관·처리방침 주소만 안내로 본다', () {
    bool notice(String url) =>
        HomePopupItem.fromJson(_popup(1, url)).isPolicyNotice;
    expect(notice(_notice), isTrue);
    expect(notice('https://wouldulike.kr/terms/'), isTrue);
    expect(notice('https://wouldulike.kr/'), isFalse);
    expect(notice('https://evil.test/privacy/'), isFalse);
    expect(notice(''), isFalse);
  });
}
