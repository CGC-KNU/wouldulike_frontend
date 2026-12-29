// 로그인 화면의 「사장님 로그인」과, 탈퇴한 지 7일이 안 된 계정의 로그인 거절.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/account/social_sign_in.dart';
import 'package:new1/login_screen.dart';
import 'package:new1/onboarding/onboarding_intro_screen.dart';
import 'package:new1/partner/owner_login_entry.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/partner/partner_login_screen.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

/// 카카오·Apple 창 대신 정해 둔 결과를 준다. 성공이면 토큰을 저장해 로그인한 상태로 만든다.
class FakeSignIn extends SocialSignIn {
  FakeSignIn({this.error});
  Object? error;
  final calls = <SocialProvider>[];

  @override
  Future<Map<String, dynamic>> signIn(SocialProvider provider) async {
    calls.add(provider);
    if (error != null) throw error!;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('jwt_access_token', 'a');
    await prefs.setString('jwt_refresh_token', 'r');
    await prefs.setInt('user_id', 1);
    return {'is_new': false};
  }
}

Future<String?> token() async =>
    (await SharedPreferences.getInstance()).getString('jwt_access_token');

void main() {
  final shots = Platform.environment['CASTOR_SHOTS_DIR'] != null;
  final previous = HttpOverrides.current;
  setUpAll(() async {
    HttpOverrides.global = CastorHttpOverrides();
    if (shots) await loadCastorFonts();
  });
  tearDownAll(() => HttpOverrides.global = previous);
  setUp(() {
    AppSession.changing = false;
    SharedPreferences.setMockInitialValues({});
    FakeBackend.reset();
    FakeBackend.routes['GET /api/partner/me/'] =
        (_) => {'is_partner': false, 'stores': []};
    FakeBackend.routes['GET /api/dashboard/restaurants/'] = (_) => {
          'restaurants': [
            {'restaurant_id': 30, 'name': '고니식탁'}
          ]
        };
    FakeBackend.routes['POST /api/dashboard/auth/verify-owner/'] = (req) =>
        req.body.contains('"pin":"1234"')
            ? {'success': true}
            : FakeResponse.json(
                {'success': false, 'message': 'PIN이 올바르지 않습니다.'},
                status: 400);
  });

  Future<void> openOwner(WidgetTester tester, FakeSignIn signIn) async {
    setPhone(tester);
    await tester.pumpWidget(castorApp(routes: {
      '/': (_) => Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openOwnerLogin(context, signIn: signIn),
                child: const Text('열기'),
              ),
            ),
          ),
      '/main': (_) => const Scaffold(body: Text('메인 화면')),
    }));
    await tester.tap(find.text('열기'));
    await letItLoad(tester);
  }

  Future<void> tapKakao(WidgetTester tester) async {
    await tester.tap(find.text('카카오로 로그인'));
    await letItLoad(tester);
  }

  testWidgets('계정 로그인 → 매장 + PIN 을 마치면 메인으로 간다', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await openOwner(tester, FakeSignIn());
    expect(find.text('Apple로 로그인'), findsOneWidget);
    if (shots) await captureScreen(tester, 'owner_account');
    await tapKakao(tester);
    debugDefaultTargetPlatformOverride = null;
    expect(find.text('카카오 계정으로 로그인했어요'), findsOneWidget);
    if (shots) await captureScreen(tester, 'owner_store');

    await tester.enterText(find.byType(TextField), '고니');
    await letItLoad(tester);
    await tester.tap(find.text('고니식탁'));
    await letItLoad(tester);
    await tester.enterText(find.byType(TextField), '0000');
    await tester.pump();
    await tester.tap(find.text('로그인'));
    await letItLoad(tester);
    expect(find.text('PIN이 올바르지 않습니다.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1234');
    await tester.pump();
    await tester.tap(find.text('로그인'));
    await letItLoad(tester);
    expect(find.text('메인 화면'), findsOneWidget);
    expect(await token(), 'a');
  });

  testWidgets('이미 매장이 연결된 계정은 PIN 없이 메인으로 간다', (tester) async {
    FakeBackend.routes['GET /api/partner/me/'] = (_) => {
          'is_partner': true,
          'stores': [
            {'restaurant_id': 30, 'name': '고니식탁'}
          ]
        };
    await openOwner(tester, FakeSignIn());
    await tapKakao(tester);
    expect(find.text('메인 화면'), findsOneWidget);
  });

  testWidgets('매장 확인에서 닫으면 로그아웃하고 원래 화면으로 돌아간다', (tester) async {
    await openOwner(tester, FakeSignIn());
    await tapKakao(tester);
    expect(await token(), 'a');
    await tester.binding.handlePopRoute();
    await letItLoad(tester);
    expect(find.byType(PartnerLoginScreen), findsNothing);
    expect(find.text('열기'), findsOneWidget);
    expect(await token(), isNull);
  });

  testWidgets('계정 바꾸기는 로그아웃하고 첫 단계로 돌아간다', (tester) async {
    await openOwner(tester, FakeSignIn());
    await tapKakao(tester);
    await tester.tap(find.text('계정 바꾸기'));
    await letItLoad(tester);
    expect(find.text('카카오로 로그인'), findsOneWidget);
    expect(await token(), isNull);
  });

  testWidgets('매장 연결 여부를 확인하지 못하면 로그인하지 않은 채로 다시 하게 한다', (tester) async {
    FakeBackend.routes['GET /api/partner/me/'] =
        (_) => FakeResponse.json({'detail': 'boom'}, status: 400);
    await openOwner(tester, FakeSignIn());
    await tapKakao(tester);
    expect(find.text('로그인하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('카카오로 로그인'), findsOneWidget);
    expect(await token(), isNull);
  });

  testWidgets('취소는 오류로 보이지 않고, 재가입 제한은 날짜를 알려 준다', (tester) async {
    final signIn = FakeSignIn(error: const SignInCancelled());
    await openOwner(tester, signIn);
    await tapKakao(tester);
    expect(find.textContaining('못했어요'), findsNothing);
    signIn.error = const RejoinRestrictedException(rejoinDate: '2026-12-31');
    await tapKakao(tester);
    expect(find.text('탈퇴한 카카오 계정은 12월 31일부터 다시 가입할 수 있어요.'), findsOneWidget);
    if (shots) await captureScreen(tester, 'owner_rejoin');
  });

  testWidgets('로그인 화면: 재가입 제한 창을 닫으면 로그인 화면에 남는다', (tester) async {
    setPhone(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await tester.pumpWidget(castorApp(
        home: LoginScreen(
            signIn: FakeSignIn(
                error: const RejoinRestrictedException(
                    rejoinDate: '2026-12-31')))));
    await letItLoad(tester);
    if (shots) await captureScreen(tester, 'login');
    await tester.tap(find.text('카카오로 간편로그인'));
    await letItLoad(tester);
    expect(find.text('아직 다시 가입할 수 없어요'), findsOneWidget);
    expect(find.textContaining('12월 31일부터 가입할 수 있어요.'), findsOneWidget);
    if (shots) await captureScreen(tester, 'login_rejoin');
    await tester.tap(find.text('확인'));
    await letItLoad(tester);
    debugDefaultTargetPlatformOverride = null;
    expect(find.text('카카오로 간편로그인').hitTestable(), findsOneWidget);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('로그인 화면 · 소개 첫 장에서 사장님 로그인이 열린다', (tester) async {
    setPhone(tester);
    for (final home in <Widget>[
      const LoginScreen(),
      OnboardingIntroScreen(onFinished: () {}),
    ]) {
      await tester.pumpWidget(castorApp(home: home));
      await letItLoad(tester);
      if (shots && home is OnboardingIntroScreen) {
        await captureScreen(tester, 'intro');
      }
      await tester.tap(find.text('사장님 로그인'));
      await letItLoad(tester);
      expect(find.byType(PartnerLoginScreen), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await letItLoad(tester);
      expect(find.byType(PartnerLoginScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('기존 회원용 소개에는 사장님 로그인이 없다', (tester) async {
    setPhone(tester);
    await tester.pumpWidget(castorApp(
        home: OnboardingIntroScreen(
            variant: OnboardingIntroVariant.renewal, onFinished: () {})));
    await letItLoad(tester);
    expect(find.text('사장님 로그인'), findsNothing);
  });

  testWidgets('매장이 붙어 있고 서버가 켜져 있을 때만 파트너 모드를 먼저 연다', (tester) async {
    SharedPreferences.setMockInitialValues(
        {'jwt_access_token': 'a', 'jwt_refresh_token': 'r', 'user_id': 1});
    const store = {'restaurant_id': 30, 'name': '고니식탁'};
    for (final (partner, stores, enabled, expected) in [
      (true, [store], true, true),
      (true, <Object>[], true, false), // 매장 없는 팀 계정
      (false, <Object>[], true, false),
      (true, [store], false, false),
    ]) {
      FakeBackend.routes['GET /api/partner/me/'] =
          (_) => {'is_partner': partner, 'stores': stores};
      FakeBackend.routes['GET /api/app/owner/config'] =
          (_) => {'enabled': enabled};
      final result = await tester
          .runAsync(() => PartnerAccessController.opensPartnerFirst());
      expect(result, expected, reason: '$partner $stores $enabled');
    }
    FakeBackend.routes.clear();
    expect(
        await tester
            .runAsync(() => PartnerAccessController.opensPartnerFirst()),
        isFalse);
  });

  group('서버의 재가입 거절(403 rejoin_restricted)', () {
    final refused = FakeResponse.json({
      'detail': '탈퇴한 계정이에요',
      'code': 'rejoin_restricted',
      'rejoin_date': '2026-12-31',
    }, status: 403);

    for (final (name, path, login) in [
      (
        '카카오',
        'POST /api/auth/kakao',
        () => AuthService.loginWithKakao('token')
      ),
      (
        'Apple',
        'POST /api/auth/apple/login/',
        () => AuthService.loginWithApple('token')
      ),
    ]) {
      testWidgets('$name — 날짜를 담은 예외를 던지고 자동 로그인 흔적을 지운다', (tester) async {
        SharedPreferences.setMockInitialValues(
            {'kakao_logged_in': true, 'kakao_access_token': 'old'});
        FakeBackend.routes[path] = (_) => refused;
        Object? thrown;
        await tester.runAsync(() async {
          try {
            await login();
          } catch (e) {
            thrown = e;
          }
        });
        expect(thrown, isA<RejoinRestrictedException>());
        expect((thrown as RejoinRestrictedException).rejoinDate, '2026-12-31');
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('kakao_logged_in'), isNull);
        expect(prefs.getString('kakao_access_token'), isNull);
      });
    }
  });
}
