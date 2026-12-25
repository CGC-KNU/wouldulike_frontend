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

    Future<void> scrollMyTo(WidgetTester tester, Finder row) async {
      DeepLinkService.instance.openTab(AppTab.my);
      // MY 는 불러오는 동안 스피너가 돌아 pumpAndSettle 이 끝나지 않는다.
      for (var i = 0; i < 20 && find.byType(MyScreen).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pump(const Duration(milliseconds: 500));
      // 메뉴가 목록 아래쪽이라 스크롤해야 만들어진다.
      await tester.scrollUntilVisible(row, 120,
          scrollable: find.descendant(
              of: find.byType(MyScreen), matching: find.byType(Scrollable)));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> openMyBottom(WidgetTester tester) =>
        scrollMyTo(tester, find.textContaining('앱 버전'));

    Future<void> tapMyPartnerRow(WidgetTester tester) async {
      final row = find.text('파트너 모드로 전환');
      await scrollMyTo(tester, row);
      await tester.tap(row);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('점주가 아니면(비로그인·서버 꺼짐 포함) MY 에 파트너 모드 줄이 없다', (tester) async {
      for (final scenario in ['nonOwner', 'signedOut', 'disabled']) {
        final access = PartnerAccessController(
            loadUser: () async => scenario == 'signedOut' ? null : 1,
            loadMe: () async => scenario == 'nonOwner'
                ? {'is_partner': false, 'stores': []}
                : ownerMe,
            loadEnabled: () async => scenario != 'disabled');
        await open(tester, access);
        await tester.pumpAndSettle();
        await openMyBottom(tester);
        expect(find.text('파트너 모드로 전환'), findsNothing, reason: scenario);
        expect(find.text('사장님 로그인'), findsNothing, reason: scenario);
        await tester.pumpWidget(const SizedBox());
        access.dispose();
      }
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
      expect(find.text('사장님 로그인'), findsNothing);
      await tapMyPartnerRow(tester);
      expect(find.byType(PartnerShell), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });
  });

  group('학생용 가입을 안 마친 사장님', () {
    const gate = Scaffold(body: Text('가입 화면'));

    testWidgets('파트너 모드가 먼저 열리고, 일반 모드로 나올 때 가입 화면을 본다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await tester.pumpWidget(MaterialApp(
          home: MainAppScreen(partnerAccess: access, signupGate: gate)));
      await tester.pumpAndSettle();
      expect(find.byType(PartnerShell), findsOneWidget);
      expect(find.text('가입 화면'), findsNothing);
      await tester.tap(find.byTooltip('일반 모드로 전환'));
      await tester.pumpAndSettle();
      expect(find.byType(PartnerShell), findsNothing);
      expect(find.byType(MapHomeScreen), findsNothing);
      expect(find.text('가입 화면'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('파트너 모드를 열 수 없으면 바로 가입 화면으로 간다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => {'is_partner': false, 'stores': []},
          loadEnabled: () async => true);
      await tester.pumpWidget(MaterialApp(
          home: MainAppScreen(partnerAccess: access, signupGate: gate)));
      await tester.pumpAndSettle();
      expect(find.text('가입 화면'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('파트너 모드에서 로그아웃하면 로그인 화면에 남는다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await tester.pumpWidget(MaterialApp(
        home: MainAppScreen(partnerAccess: access, signupGate: gate),
        routes: {'/login': (_) => const Scaffold(body: Text('로그인 화면'))},
      ));
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .pushNamedAndRemoveUntil('/login', (_) => false);
      await tester.pumpAndSettle();
      expect(find.text('로그인 화면'), findsOneWidget);
      expect(find.text('가입 화면'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });

    testWidgets('가입을 마친 뒤에는 파트너 모드로 되돌려 보내지 않는다', (tester) async {
      final access = PartnerAccessController(
          loadUser: () async => 1,
          loadMe: () async => ownerMe,
          loadEnabled: () async => true);
      await tester.pumpWidget(MaterialApp(
          home: MainAppScreen(partnerAccess: access, autoEnterPartner: false)));
      await tester.pumpAndSettle();
      expect(find.byType(PartnerShell), findsNothing);
      expect(find.byType(MapHomeScreen), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      access.dispose();
    });
  });
}
