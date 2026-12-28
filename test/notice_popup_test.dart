import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/home.dart';
import 'package:new1/services/popup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

Map<String, dynamic> _popup(int id, String link) => {
      'id': id,
      'title': 'p$id',
      // 가짜 서버가 404 를 주는 주소 — 그림 대신 빈 아이콘으로 그린다.
      'image_url': 'https://example.test/p$id',
      'instagram_url': link,
      'is_active': true,
      'display_order': 0,
    };

const _notice = 'https://wouldulike.kr/privacy/';
const _promo = 'https://www.instagram.com/p/abc/';

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previousOverrides);
  setUp(() {
    SharedPreferences.setMockInitialValues(
        {'welcome_coupon_dialog_dismissed': true});
    FakeBackend.reset();
  });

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
