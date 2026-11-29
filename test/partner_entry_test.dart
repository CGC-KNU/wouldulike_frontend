import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:new1/home.dart';
import 'package:new1/main2.dart';
import 'package:new1/my.dart';
import 'package:new1/map_home/map_home_screen.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/partner/partner_login_screen.dart';
import 'package:new1/partner/partner_shell.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/deep_link_service.dart';

import 'castor/harness.dart';

const ownerMe = {
  'is_partner': true,
  'stores': [
    {'restaurant_id': 1, 'name': '매장 A'},
    {'restaurant_id': 2, 'name': '매장 B'},
  ],
};

class _EntryTransitionObserver extends NavigatorObserver {
  _EntryTransitionObserver(this.mainRoute);
  final MaterialPageRoute<void> mainRoute;
  AnimationStatus? statusAtPartnerPush;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == mainRoute) {
      statusAtPartnerPush = mainRoute.animation!.status;
    }
  }
}

void main() {
  final previousOverrides = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previousOverrides);
  setUp(() {
    AppSession.changing = false;
    DeepLinkService.instance.consumePendingTarget();
    SharedPreferences.setMockInitialValues({
      'welcome_coupon_dialog_dismissed': true,
    });
    FakeBackend.reset();
  });

  Future<void> open(WidgetTester tester, PartnerAccessController access) async {
    await tester
        .pumpWidget(MaterialApp(home: MainAppScreen(partnerAccess: access)));
  }

  testWidgets('점주는 권한 확인 후 자동 진입하며 홈 토글로 왕복한다', (tester) async {
    final me = Completer<Map<String, dynamic>>();
    var enabled = true;
    final access = PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () => me.future,
        loadEnabled: () async => enabled);
    await open(tester, access);
    await tester.pump();
    expect(find.byType(HomeContent), findsNothing);
    expect(find.byType(PartnerShell), findsNothing);

    me.complete(ownerMe);
    await tester.pumpAndSettle();
    expect(find.byType(PartnerShell), findsOneWidget);
    expect(find.byType(HomeContent), findsNothing);
    expect(find.byTooltip('일반 모드로 전환'), findsOneWidget);

    await tester.tap(find.byTooltip('일반 모드로 전환'));
    await tester.pumpAndSettle();
    expect(find.byType(MapHomeScreen), findsOneWidget);
    expect(find.byType(PartnerShell), findsNothing);
    expect(find.byTooltip('파트너 모드로 전환'), findsOneWidget);

    // A periodic permission refresh must preserve the user's general-mode choice.
    await tester.pump(const Duration(seconds: 26));
    await tester.pumpAndSettle();
    expect(find.byType(PartnerShell), findsNothing);
    await tester.tap(find.byTooltip('파트너 모드로 전환'));
    await tester.pumpAndSettle();
    expect(find.byType(PartnerShell), findsOneWidget);

    await tester.tap(find.byTooltip('일반 모드로 전환'));
    await tester.pumpAndSettle();
    enabled = false;
    await tester.tap(find.byTooltip('파트너 모드로 전환'));
    await tester.pumpAndSettle();
    expect(find.byType(PartnerShell), findsNothing);
    expect(find.byTooltip('파트너 모드로 전환'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    access.dispose();
  });

  testWidgets('비로그인·비점주·서버 비활성·권한 오류는 일반 홈만 연다', (tester) async {
    for (final scenario in ['signedOut', 'nonOwner', 'disabled', 'error']) {
      final access = PartnerAccessController(
          loadUser: () async => scenario == 'signedOut' ? null : 1,
          loadMe: () async {
            if (scenario == 'error') throw StateError('offline');
            return scenario == 'nonOwner'
                ? {'is_partner': false, 'stores': []}
                : ownerMe;
          },
          loadEnabled: () async => scenario != 'disabled');
      await open(tester, access);
      await tester.pumpAndSettle();
      // 일반 사용자는 가운데 지도 홈으로 연다.
      expect(find.byType(MapHomeScreen), findsOneWidget, reason: scenario);
      expect(find.byType(PartnerShell), findsNothing, reason: scenario);
      expect(find.byTooltip('파트너 모드로 전환'), findsNothing, reason: scenario);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    }
  });

  testWidgets('앱 재진입 시에는 점주 모드를 기본으로 연다', (tester) async {
    for (var launch = 0; launch < 2; launch++) {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await open(tester, access);
      await tester.pumpAndSettle();
      expect(find.byType(PartnerShell), findsOneWidget);
      await tester.tap(find.byTooltip('일반 모드로 전환'));
      await tester.pumpAndSettle();
      expect(find.byType(MapHomeScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    }
  });

  testWidgets('스플래시 교체 전환이 끝난 뒤에 점주 화면을 연다', (tester) async {
    final access = PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () async => ownerMe,
        loadEnabled: () async => true);
    final mainRoute = MaterialPageRoute<void>(
        builder: (_) => MainAppScreen(partnerAccess: access));
    final observer = _EntryTransitionObserver(mainRoute);
    await tester.pumpWidget(MaterialApp(
        navigatorObservers: [observer],
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    onPressed: () =>
                        Navigator.of(context).pushReplacement(mainRoute),
                    child: const Text('스플래시 완료'))))));
    await tester.tap(find.text('스플래시 완료'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(mainRoute.animation!.status, AnimationStatus.forward);
    expect(find.byType(PartnerShell), findsNothing);
    await tester.pumpAndSettle();
    expect(observer.statusAtPartnerPush, AnimationStatus.completed);
    expect(find.byType(PartnerShell), findsOneWidget);
    expect(find.byTooltip('일반 모드로 전환'), findsOneWidget);
    await tester.tap(find.byTooltip('일반 모드로 전환'));
    await tester.pumpAndSettle();
    expect(find.byType(MapHomeScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    access.dispose();
  });

  testWidgets('권한 확인 중 받은 딥링크가 자동 진입보다 우선한다', (tester) async {
    final me = Completer<Map<String, dynamic>>();
    final access = PartnerAccessController(
        loadUser: () async => 1,
        loadMe: () => me.future,
        loadEnabled: () async => true);
    await open(tester, access);
    DeepLinkService.instance.tryHandle(Uri.parse('wouldulike://home'));
    await tester.pumpAndSettle();
    me.complete(ownerMe);
    await tester.pumpAndSettle();
    expect(find.byType(HomeContent), findsOneWidget);
    expect(find.byType(PartnerShell), findsNothing);
    // 딥링크가 연 이벤트 탭에는 스위치가 없고, 지도 홈 로고 줄 오른쪽에 있다.
    expect(find.byTooltip('파트너 모드로 전환'), findsNothing);
    DeepLinkService.instance.openTab(AppTab.home);
    await tester.pumpAndSettle();
    expect(find.byTooltip('파트너 모드로 전환'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    access.dispose();
  });

  group('MY 의 파트너 모드 진입 시도', () {
    setUp(() => PackageInfo.setMockInitialValues(
        appName: 'test',
        packageName: 'test',
        version: '1',
        buildNumber: '1',
        buildSignature: ''));

    Future<void> tapMyPartnerRow(WidgetTester tester) async {
      DeepLinkService.instance.openTab(AppTab.my);
      // MY 는 불러오는 동안 스피너가 돌아 pumpAndSettle 이 끝나지 않는다.
      for (var i = 0; i < 20 && find.byType(MyScreen).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 500));
      // 메뉴가 목록 아래쪽이라 스크롤해야 만들어진다.
      final row = find.text('파트너 모드로 전환');
      await tester.scrollUntilVisible(row, 120,
          scrollable: find.descendant(
              of: find.byType(MyScreen), matching: find.byType(Scrollable)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(row);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('점주가 아니면 매장 PIN 로그인을 열고, 맞으면 파트너 모드로 들어간다', (tester) async {
      SharedPreferences.setMockInitialValues({
        'welcome_coupon_dialog_dismissed': true,
        'jwt_access_token': 'app-token',
        'jwt_refresh_token': 'app-refresh',
        'user_id': 1,
      });
      // PIN 이 맞으면 백엔드가 이 계정을 매장 점주로 붙인다 → 다음 me 부터 파트너.
      var linked = false;
      FakeBackend.routes['GET /api/dashboard/restaurants/'] = (_) => {
            'restaurants': [
              {'restaurant_id': 1, 'name': '매장 A'}
            ]
          };
      FakeBackend.routes['POST /api/dashboard/auth/verify-owner/'] = (req) {
        linked = req.body.contains('"pin":"1234"');
        return linked
            ? {'success': true}
            : FakeResponse.json(
                {'success': false, 'message': 'PIN이 올바르지 않습니다.'},
                status: 400);
      };
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async =>
              linked ? ownerMe : {'is_partner': false, 'stores': []},
          loadEnabled: () async => true);
      await open(tester, access);
      await tester.pumpAndSettle();
      await tapMyPartnerRow(tester);
      expect(find.byType(PartnerLoginScreen), findsOneWidget);
      expect(find.byType(PartnerShell), findsNothing);

      await tester.enterText(find.byType(TextField), '매장');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('매장 A'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1234');
      await tester.pump();
      await tester.tap(find.text('로그인'));
      await tester.pumpAndSettle();

      expect(find.byType(PartnerLoginScreen), findsNothing);
      expect(find.byType(PartnerShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('PIN 로그인을 닫으면 MY 에 그대로 남는다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => {'is_partner': false, 'stores': []},
          loadEnabled: () async => true);
      await open(tester, access);
      await tester.pumpAndSettle();
      await tapMyPartnerRow(tester);
      expect(find.byType(PartnerLoginScreen), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.byType(PartnerLoginScreen), findsNothing);
      expect(find.byType(MyScreen), findsOneWidget);
      expect(find.byType(PartnerShell), findsNothing);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('비로그인이면 로그인 안내를 띄운다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => null,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await open(tester, access);
      await tester.pumpAndSettle();
      await tapMyPartnerRow(tester);
      expect(find.text('카카오 로그인이 필요합니다.'), findsOneWidget);
      expect(find.byType(PartnerShell), findsNothing);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('서버가 꺼져 있으면 잠시 후 다시 시도 안내', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => false);
      await open(tester, access);
      await tester.pumpAndSettle();
      await tapMyPartnerRow(tester);
      expect(find.text('지금은 열 수 없어요'), findsOneWidget);
      expect(find.byType(PartnerShell), findsNothing);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('점주는 MY 에서 바로 파트너 모드로 들어간다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await open(tester, access);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('일반 모드로 전환'));
      await tester.pumpAndSettle();
      expect(find.byType(PartnerShell), findsNothing);
      await tapMyPartnerRow(tester);
      expect(find.byType(PartnerShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });
  });
}
