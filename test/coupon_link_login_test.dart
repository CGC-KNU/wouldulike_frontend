// 로그인이 풀린 채 쿠폰 링크·QR 을 눌러도, 로그인을 마치면 그 쿠폰을 이어서 받는지.
//
// 로그인 화면은 끝나면 화면을 모두 비우고 `/main` 으로 간다. 그래서 링크를 연 화면은 사라지고,
// 새로 뜬 메인 화면이 남겨 둔 목적지를 이어서 연다.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/errors/session_expiry_dialog.dart';
import 'package:new1/login_screen.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/deep_link_router.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/widgets/referral_code_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

const _accept = 'POST /api/coupons/referrals/accept/';
const _target =
    DeepLinkTarget(screen: DeepLinkScreen.couponCode, couponCode: 'IG1216A');

int _now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

Map<String, Object> _tokens() => {
      'jwt_access_token': 'account-a',
      'jwt_refresh_token': 'refresh-a',
      'user_id': 1,
      'access_expires_at': _now() + 3600,
    };

/// 메인 화면이 뜰 때 하는 일만 옮긴 것(main2.dart initState): 남은 목적지를 꺼내 연다.
class _Shell extends StatefulWidget {
  const _Shell(this.name);
  final String name;
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  @override
  void initState() {
    super.initState();
    final pending = DeepLinkService.instance.consumePendingTarget();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pending != null) DeepLinkRouter.open(context, pending);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Text(widget.name));
}

/// 실제 `/main`(main.dart MainScreen)처럼 스플래시를 잠깐 보여 준 뒤 메인으로 바꾼다.
class _Splash extends StatefulWidget {
  const _Splash();
  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> {
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      Navigator.pushReplacement(context,
          MaterialPageRoute<void>(builder: (_) => const _Shell('새 메인')));
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('스플래시'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previous);

  late List<String> sent;
  late GlobalKey<NavigatorState> nav;

  Object? accepted(FakeRequestInfo req) {
    sent.add(req.jsonBody['ref_code'] as String);
    return {
      'ok': true,
      'code_kind': 'event',
      'event_kind': 'special',
      'issued_coupons': [
        {'code': 'C-1', 'restaurant_id': 1}
      ],
    };
  }

  setUp(() {
    FakeBackend.reset();
    AppSession.changing = false;
    DeepLinkService.instance.consumePendingTarget();
    sent = [];
    nav = GlobalKey<NavigatorState>();
    FakeBackend.routes[_accept] = accepted;
    SharedPreferences.setMockInitialValues({});
  });

  Widget app() => MaterialApp(
        navigatorKey: nav,
        home: const _Shell('처음 화면'),
        routes: {
          '/main': (_) => const _Splash(),
          '/login': (_) => const LoginScreen(),
        },
      );

  /// 로그인 성공이 하는 일: 토큰을 남기고 세션을 바꾼다.
  Future<void> storeLogin() async {
    AppSession.beginChange();
    final prefs = await SharedPreferences.getInstance();
    for (final e in _tokens().entries) {
      final v = e.value;
      v is int ? await prefs.setInt(e.key, v) : await prefs.setString(e.key, '$v');
    }
    AppSession.endChange();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 40));
  }

  testWidgets('로그인 없이 링크를 누르면, 로그인한 뒤 새 메인에서 한 번만 받는다', (tester) async {
    await tester.pumpWidget(app());
    DeepLinkRouter.open(tester.element(find.text('처음 화면')), _target);
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(sent, isEmpty);

    await storeLogin();
    nav.currentState!.pushNamedAndRemoveUntil('/main', (_) => false);
    await settle(tester);

    expect(sent, ['IG1216A']);
    expect(find.text('새 메인', skipOffstage: false), findsOneWidget);
    expect(find.text('스플래시', skipOffstage: false), findsNothing);
    expect(find.byType(LoginScreen), findsNothing);
    expect(DeepLinkService.instance.consumePendingTarget(), isNull);
    await finish(tester);
  });

  testWidgets('로그인하지 않고 돌아오면 코드를 잊는다 — 나중에 로그인해도 갑자기 받지 않는다',
      (tester) async {
    await tester.pumpWidget(app());
    DeepLinkRouter.open(tester.element(find.text('처음 화면')), _target);
    await settle(tester);
    nav.currentState!.pop();
    await settle(tester);

    expect(find.text('처음 화면'), findsOneWidget);
    expect(DeepLinkService.instance.consumePendingTarget(), isNull);
    expect(sent, isEmpty);
    await finish(tester);
  });

  testWidgets('손으로 넣은 코드도 로그인한 뒤 이어서 받는다', (tester) async {
    await tester.pumpWidget(app());
    presentReferralCodeSheet(tester.element(find.text('처음 화면')));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'HAND1');
    await tester.pump();
    await tester.tap(find.byType(ElevatedButton));
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget);

    await storeLogin();
    nav.currentState!.pushNamedAndRemoveUntil('/main', (_) => false);
    await settle(tester);
    expect(sent, ['HAND1']);
    await finish(tester);
  });

  testWidgets('받는 도중 로그인이 만료되면 창이 남고, 다시 로그인하면 이어서 받는다', (tester) async {
    SharedPreferences.setMockInitialValues(
        {..._tokens(), 'refresh_expires_at': _now() - 10});
    FakeBackend.routes[_accept] =
        (_) => FakeResponse.json({'detail': 'expired'}, status: 401);
    final host = SessionExpiryHost(nav)..attach();
    addTearDown(host.detach);
    await tester.pumpWidget(app());
    DeepLinkRouter.open(tester.element(find.text('처음 화면')), _target);
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(SessionExpiredDialog), findsOneWidget);
    expect(find.byType(ReferralCodeSheet), findsOneWidget);

    await tester.tap(find.text('카카오로 다시 로그인'));
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(sent, isEmpty);

    FakeBackend.routes[_accept] = accepted;
    await storeLogin();
    await settle(tester);
    expect(sent, isEmpty, reason: '로그인 화면이 닫히기 전에는 보내지 않는다');
    nav.currentState!.pop(true);
    await settle(tester);
    expect(sent, ['IG1216A']);
    expect(find.byType(ReferralCodeSheet), findsNothing);
    await finish(tester);
  });

  testWidgets('만료 창에서 「나중에」를 누르면 코드와 안내가 남고 저절로 보내지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues(
        {..._tokens(), 'refresh_expires_at': _now() - 10});
    FakeBackend.routes[_accept] =
        (_) => FakeResponse.json({'detail': 'expired'}, status: 401);
    final host = SessionExpiryHost(nav)..attach();
    addTearDown(host.detach);
    await tester.pumpWidget(app());
    DeepLinkRouter.open(tester.element(find.text('처음 화면')), _target);
    await settle(tester);
    FakeBackend.routes[_accept] = accepted;
    await tester.tap(find.text('나중에'));
    await settle(tester);

    expect(find.widgetWithText(TextField, 'IG1216A'), findsOneWidget);
    expect(find.text('로그인하면 이어서 받을 수 있어요.'), findsOneWidget);
    expect(sent, isEmpty);
    await finish(tester);
  });
}
