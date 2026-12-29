// 약관 · 광고 수신 동의(2.7.1) — 가입, 기존 회원 안내 창, 사장님, MY.
// 캡처: CASTOR_SHOTS_DIR=... flutter test test/consent_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/account/withdrawal_done_screen.dart';
import 'package:new1/account/withdrawal_screen.dart';
import 'package:new1/consent/consent_form.dart';
import 'package:new1/consent/consent_screens.dart';
import 'package:new1/consent/consent_service.dart';
import 'package:new1/consent/consent_settings.dart';
import 'package:new1/main2.dart';
import 'package:new1/map_home/map_home_screen.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/partner/partner_login_screen.dart';
import 'package:new1/partner/partner_shell.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';
import 'owner_login_test.dart' show FakeSignIn, token;

const _path = '/api/users/me/consents/';

Map<String, dynamic> consentJson(
        {bool enabled = true, bool needs = true, Set<String> on = const {}}) =>
    {
      'enabled': enabled,
      'needs_prompt': needs,
      'terms_url': 'https://wouldulike.kr/terms',
      'privacy_url': 'https://wouldulike.kr/privacy',
      'items': {
        for (final k in ['age14', 'terms', 'marketing', 'push', 'night'])
          k: {'agreed': on.contains(k), 'date': on.contains(k) ? '2026-12-24' : null}
      },
    };

void main() {
  final shots = Platform.environment['CASTOR_SHOTS_DIR'] != null;
  final previous = HttpOverrides.current;
  final posts = <Map<String, dynamic>>[];
  setUpAll(() async {
    HttpOverrides.global = CastorHttpOverrides();
    if (shots) await loadCastorFonts();
  });
  tearDownAll(() => HttpOverrides.global = previous);
  setUp(() {
    AppSession.changing = false;
    ConsentService.reset();
    DeepLinkService.instance.consumePendingTarget();
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'a',
      'jwt_refresh_token': 'r',
      'user_id': 1,
      'welcome_coupon_dialog_dismissed': true,
    });
    posts.clear();
    FakeBackend.reset();
    var on = <String>{};
    FakeBackend.routes['GET $_path'] = (_) => consentJson();
    FakeBackend.routes['POST $_path'] = (req) {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      posts.add(body);
      final items = (body['items'] as Map).cast<String, bool>();
      on = {...on.where((k) => items[k] != false), ...items.keys.where((k) => items[k]!)};
      return consentJson(needs: false, on: on);
    };
  });

  Finder row(ConsentItem item) => find.byKey(ValueKey('consent_${item.key}'));
  Finder tapArea(ConsentItem item) =>
      find.descendant(of: row(item), matching: find.byType(InkWell)).first;
  Future<void> pick(WidgetTester tester, List<ConsentItem> items) async {
    for (final item in items) {
      await tester.ensureVisible(row(item));
      await tester.pump();
      await tester.tap(tapArea(item));
      await tester.pump();
    }
  }

  bool enabled(WidgetTester tester, String label) =>
      tester
          .widget<ElevatedButton>(find.ancestor(
              of: find.text(label), matching: find.byType(ElevatedButton)))
          .onPressed !=
      null;

  late PartnerAccessController mainAccess;
  // 권한 재확인 타이머가 남지 않게 끝낼 때 부른다.
  Future<void> closeMain(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    mainAccess.dispose();
  }

  Future<void> openMain(WidgetTester tester, {bool owner = false}) async {
    setPhone(tester);
    final access = PartnerAccessController(
      loadUser: () async => 1,
      loadMe: () async => {
        'is_partner': owner,
        'stores': [
          if (owner) {'restaurant_id': 1, 'name': '매장 A'}
        ],
      },
      loadEnabled: () async => true,
    );
    mainAccess = access;
    await tester.pumpWidget(castorApp(routes: {
      '/': (_) => MainAppScreen(partnerAccess: access),
      '/login': (_) => const Scaffold(body: Text('로그인 화면')),
    }));
    await letItLoad(tester);
  }

  const required = [ConsentItem.age14, ConsentItem.terms];

  test('앞 항목을 끄면 뒤 항목도 꺼진다', () {
    final c = ConsentController(
        ConsentState.fromJson(consentJson()), ConsentSource.signup);
    c.toggle(ConsentItem.push);
    expect(c.isOn(ConsentItem.push), isFalse);
    c.toggleAll();
    expect(c.allOn && c.ready, isTrue);
    c.toggle(ConsentItem.marketing);
    expect(c.isOn(ConsentItem.push) || c.isOn(ConsentItem.night), isFalse);
    expect(c.ready, isTrue);
  });

  test('약관이 바뀌어 다시 물을 때 전에 고른 선택 항목은 켜 둔다', () {
    final c = ConsentController(
        ConsentState.fromJson(consentJson(on: {'age14', 'terms', 'marketing', 'push'})),
        ConsentSource.notice);
    expect(c.ready, isFalse);
    expect(c.isOn(ConsentItem.push), isTrue);
    expect(c.isOn(ConsentItem.night), isFalse);
  });

  group('가입', () {
    Future<void> openGate(WidgetTester tester) async {
      setPhone(tester);
      await tester.pumpWidget(castorApp(routes: {
        '/': (_) =>
            const ConsentGate(child: Scaffold(body: Text('프로필 설정'))),
      }));
      await letItLoad(tester);
    }

    testWidgets('필수만 동의해도 넘어가고 선택은 false 로 보낸다', (tester) async {
      await openGate(tester);
      expect(enabled(tester, '동의하고 시작하기'), isFalse);
      expect(find.text('필수 두 항목에 동의하면 시작할 수 있어요.'), findsOneWidget);
      if (shots) await captureScreen(tester, 'consent_signup');
      await pick(tester, required);
      await tester.tap(find.text('동의하고 시작하기'));
      await letItLoad(tester);
      expect(find.text('프로필 설정'), findsOneWidget);
      expect(posts.single, {
        'source': 'signup',
        'items': {'age14': true, 'terms': true, 'marketing': false, 'push': false, 'night': false},
      });
    });

    testWidgets('동의하지 않는 새 회원도 탈퇴하거나 로그아웃할 수 있다', (tester) async {
      setPhone(tester);
      await tester.pumpWidget(castorApp(routes: {
        '/': (_) => const ConsentGate(child: Scaffold(body: Text('프로필 설정'))),
        '/login': (_) => const Scaffold(body: Text('로그인 화면')),
      }));
      await letItLoad(tester);
      await tester.tap(find.text('회원 탈퇴'));
      await letItLoad(tester);
      expect(find.byType(WithdrawalScreen), findsOneWidget);
      await tester.tap(find.text('더 써 볼게요'));
      await letItLoad(tester);
      expect(find.text('동의하고 시작하기'), findsOneWidget);
      await tester.tap(find.text('로그아웃'));
      await letItLoad(tester);
      await tester.tap(find.text('로그아웃').last);
      await letItLoad(tester);
      expect(find.text('로그인 화면'), findsOneWidget);
      expect(await token(), isNull);
      expect(posts, isEmpty);
    });

    testWidgets('서버가 없거나 스위치가 꺼져 있으면 바로 지나간다', (tester) async {
      FakeBackend.routes.clear();
      await openGate(tester);
      expect(find.text('프로필 설정'), findsOneWidget);
      FakeBackend.routes['GET $_path'] =
          (_) => consentJson(enabled: false, needs: false);
      await tester.pumpWidget(const SizedBox());
      await openGate(tester);
      expect(find.text('프로필 설정'), findsOneWidget);
    });
  });

  group('기존 회원 안내 창', () {
    testWidgets('바깥 · 뒤로로 안 닫히고, 실패하면 고른 것이 남고, 성공하면 닫힌다', (tester) async {
      final ok = FakeBackend.routes['POST $_path']!;
      FakeBackend.routes['POST $_path'] =
          (_) => FakeResponse.json({'detail': 'x'}, status: 400);
      await openMain(tester);
      expect(find.text('동의하고 계속하기'), findsOneWidget);
      if (shots) await captureScreen(tester, 'consent_notice');
      await tester.tapAt(const Offset(195, 20));
      await tester.binding.handlePopRoute();
      await letItLoad(tester);
      expect(find.text('동의하고 계속하기'), findsOneWidget);

      await pick(tester, [...required, ConsentItem.marketing, ConsentItem.push]);
      if (shots) await captureScreen(tester, 'consent_notice_picked');
      await tester.tap(find.text('동의하고 계속하기'));
      await letItLoad(tester);
      expect(find.text('동의를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(enabled(tester, '동의하고 계속하기'), isTrue);

      FakeBackend.routes['POST $_path'] = ok;
      await tester.tap(find.text('동의하고 계속하기'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('동의하고 계속하기'), findsNothing);
      expect(find.textContaining('광고성 정보 수신에 동의했어요\n(2026.12.24)'), findsOneWidget);
      expect(posts.single['source'], 'notice');
      expect(posts.single['items']['push'], isTrue);
      expect(ConsentService.settled, isTrue);
      await letItLoad(tester, total: const Duration(seconds: 6));
      await closeMain(tester);
    });

    testWidgets('로그아웃하면 로그인 화면으로 간다', (tester) async {
      await openMain(tester);
      await tester.tap(find.text('로그아웃'));
      await letItLoad(tester);
      await tester.tap(find.text('취소'));
      await letItLoad(tester);
      expect(find.text('동의하고 계속하기'), findsOneWidget);
      await tester.tap(find.text('로그아웃'));
      await letItLoad(tester);
      await tester.tap(find.text('로그아웃').last);
      await letItLoad(tester);
      expect(find.text('로그인 화면'), findsOneWidget);
      expect(await token(), isNull);
      expect(posts, isEmpty);
      await closeMain(tester);
    });

    testWidgets('동의하지 않아도 탈퇴할 수 있고, 그만두면 안내 창으로 돌아온다', (tester) async {
      FakeBackend.routes['DELETE /api/users/me/'] =
          (_) => {'detail': 'ok', 'unlinked': {'kakao': 'ok'}};
      await openMain(tester);
      if (shots) await captureScreen(tester, 'consent_notice_exits');
      await tester.tap(find.text('회원 탈퇴'));
      await letItLoad(tester);
      expect(find.byType(WithdrawalScreen), findsOneWidget);
      await tester.tap(find.text('더 써 볼게요'));
      await letItLoad(tester);
      expect(find.byType(WithdrawalScreen), findsNothing);
      expect(find.text('동의하고 계속하기'), findsOneWidget);

      await tester.tap(find.text('회원 탈퇴'));
      await letItLoad(tester);
      final agree = find.text('위 내용을 확인했고, 탈퇴에 동의해요');
      await tester.scrollUntilVisible(agree, 200,
          scrollable: find
              .descendant(
                  of: find.byType(WithdrawalScreen),
                  matching: find.byType(Scrollable))
              .first);
      await tester.tap(agree);
      await tester.pump();
      await tester.tap(find.text('탈퇴하기'));
      await letItLoad(tester, total: const Duration(seconds: 6));
      expect(find.byType(WithdrawalDoneScreen), findsOneWidget);
      expect(find.text('동의하고 계속하기'), findsNothing);
      expect(await token(), isNull);
      expect(posts, isEmpty);
      await closeMain(tester);
    });

    testWidgets('이미 동의했거나 서버가 응답하지 않으면 뜨지 않는다', (tester) async {
      FakeBackend.routes['GET $_path'] = (_) => consentJson(needs: false);
      await openMain(tester);
      expect(find.text('동의하고 계속하기'), findsNothing);
      expect(find.byType(MapHomeScreen), findsOneWidget);
      await closeMain(tester);
    });

    int asks() => FakeBackend.log.where((l) => l.startsWith('GET $_path')).length;

    testWidgets('동의 기능이 없는 서버(404)에는 로그인마다 한 번만 묻는다', (tester) async {
      FakeBackend.routes['GET $_path'] =
          (_) => FakeResponse.json({'detail': 'Not found.'}, status: 404);
      await openMain(tester);
      expect(find.text('동의하고 계속하기'), findsNothing);
      expect(find.byType(MapHomeScreen), findsOneWidget);
      expect(ConsentService.settled, isTrue);
      DeepLinkService.instance.tryHandle(Uri.parse('wouldulike://home'));
      await letItLoad(tester);
      expect(asks(), 1);
      await closeMain(tester);
    });

    testWidgets('서버가 잠깐 안 되면(500) 다음에 다시 묻는다', (tester) async {
      FakeBackend.routes['GET $_path'] =
          (_) => FakeResponse.json({'detail': 'x'}, status: 500);
      expect(await tester.runAsync(ConsentService.pending), isNull);
      expect(ConsentService.settled, isFalse);
    });

    // 쿠폰 링크로 로그인한 회원(#37)은 동의 창과 쿠폰 창이 한꺼번에 기다린다.
    group('쿠폰 링크', () {
      const accept = 'POST /api/coupons/referrals/accept/';
      late List<String> sent;
      setUp(() {
        sent = [];
        FakeBackend.routes[accept] = (req) {
          sent.add(req.jsonBody['ref_code'] as String);
          return {
            'ok': true,
            'code_kind': 'event',
            'event_kind': 'special',
            'issued_coupons': [
              {'code': 'C-1', 'restaurant_id': 1}
            ],
          };
        };
      });

      Future<void> openWithCoupon(WidgetTester tester) async {
        // 로그인 화면이 남겨 둔 목적지를 새 메인이 이어받는 상황
        await DeepLinkService.instance.openAfterLogin(
          const DeepLinkTarget(
              screen: DeepLinkScreen.couponCode, couponCode: 'IG1216A'),
          () async {
            AppSession.beginChange();
            AppSession.endChange();
          },
        );
        await openMain(tester);
      }

      testWidgets('동의를 먼저 받고, 이어서 쿠폰을 한 번만 받는다', (tester) async {
        await openWithCoupon(tester);
        expect(find.text('동의하고 계속하기'), findsOneWidget);
        expect(sent, isEmpty);
        await pick(tester, required);
        await tester.tap(find.text('동의하고 계속하기'));
        await letItLoad(tester, total: const Duration(seconds: 6));
        expect(find.text('동의하고 계속하기'), findsNothing);
        expect(sent, ['IG1216A']);
        await closeMain(tester);
      });

      testWidgets('동의하지 않고 로그아웃하면 쿠폰을 받지 않는다', (tester) async {
        await openWithCoupon(tester);
        await tester.tap(find.text('로그아웃'));
        await letItLoad(tester);
        await tester.tap(find.text('로그아웃').last);
        await letItLoad(tester, total: const Duration(seconds: 6));
        expect(find.text('로그인 화면'), findsOneWidget);
        expect(sent, isEmpty);
        expect(DeepLinkService.instance.consumePendingTarget(), isNull);
        await closeMain(tester);
      });
    });

    testWidgets('링크가 창을 걷어 내면 다시 띄운다', (tester) async {
      await openMain(tester);
      DeepLinkService.instance.tryHandle(Uri.parse('wouldulike://home'));
      await letItLoad(tester);
      expect(find.text('동의하고 계속하기'), findsOneWidget);
      await closeMain(tester);
    });
  });

  group('사장님', () {
    testWidgets('로그인된 사장님은 파트너 모드 전에 한 번 동의한다', (tester) async {
      await openMain(tester, owner: true);
      expect(find.byType(OwnerConsentScreen), findsOneWidget);
      expect(find.byType(PartnerShell), findsNothing);
      if (shots) await captureScreen(tester, 'consent_owner_boot');
      await pick(tester, required);
      await tester.ensureVisible(find.text('다음'));
      await tester.tap(find.text('다음'));
      await letItLoad(tester);
      expect(find.byType(PartnerShell), findsOneWidget);
      expect(posts.single['source'], 'owner');
      await tester.tap(find.byTooltip('일반 모드로 전환'));
      await letItLoad(tester);
      expect(find.byType(MapHomeScreen), findsOneWidget);
      expect(find.text('동의하고 계속하기'), findsNothing);
      await closeMain(tester);
    });

    testWidgets('동의하지 않는 사장님도 탈퇴 화면으로 가고 매장 권한 안내를 본다', (tester) async {
      await openMain(tester, owner: true);
      await tester.ensureVisible(find.text('회원 탈퇴'));
      await tester.tap(find.text('회원 탈퇴'));
      await letItLoad(tester);
      expect(
          tester
              .widget<WithdrawalScreen>(find.byType(WithdrawalScreen))
              .ownerStoreNames,
          ['매장 A']);
      await closeMain(tester);
    });

    Future<void> openLogin(WidgetTester tester, {required bool linked}) async {
      SharedPreferences.setMockInitialValues({});
      setPhone(tester);
      await tester.pumpWidget(castorApp(routes: {
        '/': (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                    builder: (_) => PartnerLoginScreen(
                        signIn: FakeSignIn(),
                        isLinkedAccount: () async => linked))),
                child: const Text('열기'),
              ),
            ),
      }));
      await tester.tap(find.text('열기'));
      await letItLoad(tester);
      await tester.tap(find.text('카카오로 로그인'));
      await letItLoad(tester);
    }

    testWidgets('로그인하면 동의 다음에 매장을 확인한다', (tester) async {
      await openLogin(tester, linked: false);
      expect(find.text('매장 선택'), findsNothing);
      expect(enabled(tester, '다음'), isFalse);
      if (shots) await captureScreen(tester, 'consent_owner_login');
      await pick(tester, required);
      await tester.ensureVisible(find.text('다음'));
      await tester.tap(find.text('다음'));
      await letItLoad(tester);
      expect(find.text('매장 선택'), findsOneWidget);
    });

    testWidgets('이미 연결한 계정도 동의하고 나서 들어간다', (tester) async {
      await openLogin(tester, linked: true);
      expect(find.byType(PartnerLoginScreen), findsOneWidget);
      await pick(tester, required);
      await tester.ensureVisible(find.text('다음'));
      await tester.tap(find.text('다음'));
      await letItLoad(tester);
      expect(find.byType(PartnerLoginScreen), findsNothing);
      expect(await token(), 'a');
    });

    testWidgets('동의하지 않고 닫으면 로그아웃한다', (tester) async {
      await openLogin(tester, linked: true);
      await tester.tap(find.byTooltip('닫기'));
      await letItLoad(tester);
      expect(find.text('열기'), findsOneWidget);
      expect(await token(), isNull);
      expect(posts, isEmpty);
    });
  });

  group('MY', () {
    Future<void> openMy(WidgetTester tester) async {
      setPhone(tester);
      await tester.pumpWidget(castorApp(routes: {
        '/': (_) => const Scaffold(
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(24),
                  child: ConsentSettings(
                      titleStyle:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
      }));
      await letItLoad(tester);
    }

    bool on(WidgetTester tester, int i) =>
        tester.widget<Switch>(find.byType(Switch).at(i)).value;

    testWidgets('스위치가 꺼진 서버에서는 보이지 않는다', (tester) async {
      FakeBackend.routes['GET $_path'] =
          (_) => consentJson(enabled: false, needs: false);
      await openMy(tester);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('마케팅에 동의해야 수신을 켤 수 있고, 철회하면 함께 꺼진다', (tester) async {
      await openMy(tester);
      expect(tester.widget<Switch>(find.byType(Switch).first).onChanged, isNull);
      await tester.tap(find.text('마케팅을 위한 개인정보 이용'));
      await letItLoad(tester);
      await tester.tap(find.text('동의하기'));
      await letItLoad(tester);
      await tester.tap(find.byType(Switch).first);
      await letItLoad(tester, total: const Duration(seconds: 6));
      await tester.tap(find.byType(Switch).last);
      await letItLoad(tester, total: const Duration(seconds: 6));
      expect([on(tester, 0), on(tester, 1)], [true, true]);
      if (shots) await captureScreen(tester, 'consent_my');
      await tester.tap(find.text('마케팅을 위한 개인정보 이용'));
      await letItLoad(tester);
      if (shots) await captureScreen(tester, 'consent_marketing');
      await tester.tap(find.text('동의 철회하기'));
      await letItLoad(tester);
      expect([on(tester, 0), on(tester, 1)], [false, false]);
      expect(posts.last['items'],
          {'marketing': false, 'push': false, 'night': false});
    });

    testWidgets('저장하지 못하면 스위치가 돌아온다', (tester) async {
      FakeBackend.routes['GET $_path'] = (_) =>
          consentJson(needs: false, on: {'age14', 'terms', 'marketing', 'push'});
      FakeBackend.routes['POST $_path'] =
          (_) => FakeResponse.json({'detail': 'x'}, status: 400);
      await openMy(tester);
      await tester.tap(find.byType(Switch).first);
      await letItLoad(tester);
      expect(on(tester, 0), isTrue);
      expect(find.textContaining('알림 설정을 저장하지 못했어요'), findsOneWidget);
    });
  });
}
