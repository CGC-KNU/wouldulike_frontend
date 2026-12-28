import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/account/rejoin.dart';
import 'package:new1/account/social_sign_in.dart';
import 'package:new1/account/withdrawal_done_screen.dart';
import 'package:new1/account/withdrawal_screen.dart';
import 'package:new1/my.dart';
import 'package:new1/partner/partner_access_controller.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/widgets/liquid_glass_bottom_bar.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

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
    FakeBackend.reset();
    PackageInfo.setMockInitialValues(
        appName: 't',
        packageName: 't',
        version: '2.7.0',
        buildNumber: '1',
        buildSignature: '');
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'a',
      'jwt_refresh_token': 'r',
      'user_id': 1,
      'kakao_logged_in': true,
      'user_kakao_id': '1',
    });
    FakeBackend.routes['GET /api/users/me/'] = (_) => {
          'id': 1,
          'nickname': '배고픈다람쥐',
          'campus': '경북대',
          'rejoin_date_if_withdrawn': '2027-02-03',
        };
    FakeBackend.routes['GET /api/coupons/my/'] = (_) => [
          for (var i = 0; i < 3; i++)
            {'code': 'C$i', 'status': 'ISSUED', 'restaurant_id': 1}
        ];
    FakeBackend.routes['GET /api/coupons/stamps/my/all/'] = (_) => {
          'results': [
            {
              'restaurant_id': 1,
              'status': {'current': 4, 'target': 10}
            },
            {
              'restaurant_id': 2,
              'status': {'current': 2, 'target': 10}
            },
            {
              'restaurant_id': 3,
              'status': {'current': 0, 'target': 10}
            },
          ]
        };
    FakeBackend.routes['GET /api/users/me/favorites'] = (_) => {
          'restaurant_ids': [1, 2, 3, 4]
        };
    FakeBackend.routes['GET /api/wallet/overview/'] = (_) => {
          'mileage': {'balance': 3200, 'month_earned': 0},
          'coupons': {'usable': 3},
          'stamps': {'active_stores': 2}
        };
    FakeBackend.routes['GET /api/raffles/my/'] = (_) => {
          'results': [
            for (final status in ['OPEN', 'CLOSED', 'DRAWN'])
              {'raffle_id': 1, 'title': '식사권', 'status': status}
          ]
        };
    FakeBackend.routes['GET /api/coupons/invite/my/'] =
        (_) => {'code': 'SPACE24'};
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    setPhone(tester);
    await tester.pumpWidget(castorApp(routes: {
      '/': (_) => screen,
      '/login': (_) => const Scaffold(body: Text('로그인 화면')),
    }));
    await letItLoad(tester);
  }

  /// 목록이 길어 아래쪽은 스크롤해야 만들어진다.
  Future<void> show(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(target, 120,
        scrollable: find.byType(Scrollable).first);
    await tester.pump(const Duration(milliseconds: 300));
  }

  Finder button() => find.widgetWithText(FilledButton, '탈퇴하기');
  bool enabled(WidgetTester t) =>
      t.widget<FilledButton>(button()).onPressed != null;
  int deletes() => FakeBackend.log
      .where((l) => l.startsWith('DELETE /api/users/me/'))
      .length;

  Future<void> agreeAndGo(WidgetTester tester) async {
    final row = find.text('위 내용을 확인했고, 탈퇴에 동의해요');
    await show(tester, row);
    await tester.tap(row);
    await tester.pump();
    await tester.tap(button());
    await letItLoad(tester);
  }

  testWidgets('잃는 것을 숫자로 보여 주고, 동의해야 탈퇴할 수 있다', (tester) async {
    FakeBackend.routes['DELETE /api/users/me/'] = (_) => {
          'ok': true,
          'unlinked': {'kakao': 'ok'},
          'rejoin_date': '2026-12-31',
        };
    await open(tester, const WithdrawalScreen());
    expect(find.text('4곳'), findsOneWidget);
    // 추첨이 끝난 응모(DRAWN)는 세지 않는다.
    expect(find.text('3,200M · 2건'), findsOneWidget);
    expect(find.text('SPACE24'), findsOneWidget);
    expect(find.text('카카오 연결도 함께 끊어요'), findsOneWidget);
    expect(find.text('7일 동안 다시 가입할 수 없어요'), findsOneWidget);
    expect(find.textContaining('2월 3일부터 가입할 수 있어요.'), findsOneWidget);
    if (shots) await captureScreen(tester, 'withdrawal_first');
    expect(find.text('3장'), findsOneWidget);
    expect(find.text('6개 · 2곳'), findsOneWidget);
    expect(enabled(tester), isFalse);
    if (shots) {
      await show(tester, find.text('자주 안 써요'));
      await tester.tap(find.text('자주 안 써요'));
      await show(tester, find.text('위 내용을 확인했고, 탈퇴에 동의해요'));
      await tester.tap(find.text('위 내용을 확인했고, 탈퇴에 동의해요'));
      await tester.pump();
      await captureScreen(tester, 'withdrawal');
      await tester.tap(find.text('위 내용을 확인했고, 탈퇴에 동의해요'));
      await tester.pump();
    }
    await agreeAndGo(tester);
    expect(deletes(), 1);
    expect(find.byType(WithdrawalDoneScreen), findsOneWidget);
    expect(find.textContaining('12월 31일부터 다시 가입할 수 있어요.'), findsOneWidget);
    expect(find.textContaining('직접 끊어 주세요'), findsNothing);
    if (shots) await captureScreen(tester, 'withdrawal_done');
    expect(
        (await SharedPreferences.getInstance()).getString('jwt_access_token'),
        isNull);
    // 뒤로 가기도 로그인 화면으로 — 이미 계정이 없다.
    await tester.binding.handlePopRoute();
    await letItLoad(tester);
    expect(find.text('로그인 화면'), findsOneWidget);
  });

  testWidgets('숫자를 못 불러와도 탈퇴할 수 있다', (tester) async {
    FakeBackend.routes.clear();
    FakeBackend.routes['DELETE /api/users/me/'] = (_) => {'ok': true};
    await open(tester, const WithdrawalScreen());
    expect(find.text('모두'), findsNWidgets(4));
    expect(find.text('삭제'), findsOneWidget);
    // 제한이 켜졌는지 모르면 단정하지 않는다.
    expect(find.text('7일 동안 다시 가입할 수 없어요'), findsNothing);
    expect(find.text('7일 동안 다시 가입하지 못할 수 있어요'), findsOneWidget);
    if (shots) await captureScreen(tester, 'withdrawal_rejoin_unknown');
    await agreeAndGo(tester);
    // 옛 서버는 재가입 날짜를 주지 않는다 — 날짜 문장만 빠진다.
    expect(find.text('탈퇴가 완료됐어요'), findsOneWidget);
    expect(find.textContaining('다시 가입할 수 있어요'), findsNothing);
    await tester.tap(find.text('확인'));
    await letItLoad(tester);
    expect(find.text('로그인 화면'), findsOneWidget);
  });

  testWidgets('재가입 제한이 꺼져 있으면 7일 이야기를 하지 않는다', (tester) async {
    FakeBackend.routes['GET /api/users/me/'] =
        (_) => {'id': 1, 'rejoin_date_if_withdrawn': null};
    await open(tester, const WithdrawalScreen());
    // 쓴 기록을 어떻게 하는지 모르는 옛 서버 — 단정하지 않는다.
    expect(find.text('이미 쓴 기록에는 회원 번호가 남지 않아요'), findsOneWidget);
    expect(find.textContaining('카카오 연결도'), findsOneWidget);
    expect(find.textContaining('7일'), findsNothing);
    expect(find.textContaining('식별값'), findsNothing);
    if (shots) await captureScreen(tester, 'withdrawal_rejoin_off');
  });

  testWidgets('쓴 기록은 서버가 하는 대로 말한다', (tester) async {
    for (final (keeps, line) in [
      (false, '이미 쓴 기록도 함께 지워요'),
      (true, '이미 쓴 기록은 내 계정과 연결을 끊어요'),
    ]) {
      FakeBackend.routes['GET /api/users/me/'] = (_) => {
            'id': 1,
            'rejoin_date_if_withdrawn': null,
            'keeps_used_records_on_withdrawal': keeps,
          };
      await tester.pumpWidget(const SizedBox());
      await open(tester, const WithdrawalScreen());
      expect(find.text(line), findsOneWidget);
      expect(find.textContaining('「탈퇴한 사용자」'),
          keeps ? findsOneWidget : findsNothing);
      if (shots) await captureScreen(tester, 'withdrawal_keeps_$keeps');
    }
  });

  testWidgets('서버가 실패하면 로그인한 채로 남고 다시 누를 수 있다', (tester) async {
    FakeBackend.routes['DELETE /api/users/me/'] = (_) =>
        FakeResponse.json({'detail': 'failed to delete account'}, status: 500);
    await open(tester, const WithdrawalScreen());
    await agreeAndGo(tester);
    expect(find.byType(WithdrawalScreen), findsOneWidget);
    expect(enabled(tester), isTrue);
    expect(find.textContaining('failed to delete'), findsNothing);
    expect(
        (await SharedPreferences.getInstance()).getString('jwt_access_token'),
        isNotNull);
  });

  testWidgets('Apple 연결을 못 끊었으면 직접 끊는 법을 알려 준다', (tester) async {
    FakeBackend.routes['DELETE /api/users/me/'] = (_) => {
          'ok': true,
          'unlinked': {'apple': 'no_token'}
        };
    await open(tester, const WithdrawalScreen());
    await agreeAndGo(tester);
    expect(find.text('Apple 연결은 직접 끊어 주세요'), findsOneWidget);
    expect(find.textContaining('Apple로 로그인'), findsOneWidget);
    if (shots) await captureScreen(tester, 'withdrawal_unlink');
    await tester.tap(find.text('확인'));
    await letItLoad(tester);
    expect(find.text('로그인 화면'), findsOneWidget);
  });

  test('연결 해제 안내는 못 끊은 것이 있을 때만', () {
    expect(unlinkFailed(null), isNull); // 옛 서버
    expect(unlinkFailed({'kakao': 'ok'}), isNull);
    expect(unlinkFailed({'kakao': 'failed'}), SocialProvider.kakao);
    expect(unlinkFailed({'apple': 'no_token'}), SocialProvider.apple);
  });

  test('재가입 날짜는 한국 날짜로 읽는다', () {
    expect(rejoinDayLabel('2027-01-05'), '1월 5일');
    expect(rejoinDayLabel(null), isNull);
    expect(rejoinDayLabel('soon'), isNull);
  });

  test('재가입 제한은 서버가 준 대로만 말한다', () {
    const key = 'rejoin_date_if_withdrawn';
    expect(readRejoinLimit({key: '2027-02-03'}), (RejoinLimit.on, '2월 3일'));
    expect(readRejoinLimit({key: null}), (RejoinLimit.off, null));
    expect(readRejoinLimit({'id': 1}), (RejoinLimit.unknown, null)); // 옛 서버
    expect(readRejoinLimit(null), (RejoinLimit.unknown, null));
  });

  testWidgets('알림 설정은 「알림이 많아요」를 골랐을 때만 보인다', (tester) async {
    await open(tester, const WithdrawalScreen());
    expect(find.text('알림 설정 열기 ›'), findsNothing);
    await show(tester, find.text('알림이 많아요'));
    await tester.tap(find.text('알림이 많아요'));
    await tester.pump();
    expect(find.text('알림 설정 열기 ›'), findsOneWidget);
    if (shots) {
      await show(tester, find.text('위 내용을 확인했고, 탈퇴에 동의해요'));
      await captureScreen(tester, 'withdrawal_push');
    }
    await tester.tap(find.text('다른 앱을 써요'));
    await tester.pump();
    expect(find.text('알림 설정 열기 ›'), findsNothing);
  });

  testWidgets('사장님 계정이면 권한이 사라진다고 알린다', (tester) async {
    await open(
        tester, const WithdrawalScreen(ownerStoreNames: ['매장 A', '매장 B']));
    await show(tester, find.text('담당자에게 문의 ›'));
    expect(find.text('매장 A 외 1곳 파트너 계정이에요'), findsOneWidget);
    if (shots) await captureScreen(tester, 'withdrawal_owner');
  });

  testWidgets('MY: 손님에게는 사장님 메뉴가 없다', (tester) async {
    Future<PartnerAccess> enter() async => PartnerAccess.nonOwner;
    await open(tester, MyScreen(onTryPartnerMode: enter));
    expect(find.text('계정 삭제'), findsNothing);
    if (shots) await captureScreen(tester, 'my_top');
    await show(tester, find.text('개인정보처리방침'));
    expect(find.text('사장님'), findsNothing);
    await show(tester, find.text('회원 탈퇴'));
    expect(find.text('연결된 계정'), findsOneWidget);
    expect(find.text('카카오'), findsOneWidget);
    expect(find.text('사장님 로그인'), findsNothing);
    expect(find.text('파트너 모드로 전환'), findsNothing);
    expect(find.text('개인정보처리방침'), findsOneWidget);
    if (shots) await captureScreen(tester, 'my_bottom');
  });

  testWidgets('MY: 점주에게는 파트너 모드로 전환이 보인다', (tester) async {
    Future<PartnerAccess> enter() async => PartnerAccess.owner;
    await open(tester, MyScreen(onTryPartnerMode: enter, isPartner: true));
    await show(tester, find.text('파트너 모드로 전환'));
    expect(find.text('파트너 모드로 전환'), findsOneWidget);
    expect(find.text('사장님 로그인'), findsNothing);
  });

  testWidgets('MY: 끝까지 내려도 탭바 아래로 빈 화면이 생기지 않는다', (tester) async {
    // 탭바 위젯은 화면 전체 높이를 차지한다 — 실제 앱(main2)처럼 extendBody 로 함께 띄운다
    await open(
      tester,
      Scaffold(
        extendBody: true,
        body: const MyScreen(),
        bottomNavigationBar: LiquidGlassBottomBar(
          tabs: const [
            LiquidGlassTab(label: '홈', assetPath: 'a'),
            LiquidGlassTab(label: 'MY', assetPath: 'b'),
          ],
          selectedIndex: 1,
          onTap: (_) {},
          iconBuilder: (_, __) => const SizedBox(),
          selectedColor: Colors.black,
          unselectedColor: Colors.grey,
          selectedLabelStyle: const TextStyle(fontSize: 11),
          unselectedLabelStyle: const TextStyle(fontSize: 11),
        ),
      ),
    );
    final list = find.descendant(
        of: find.byType(MyScreen), matching: find.byType(Scrollable));
    final position = tester.state<ScrollableState>(list.first).position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pump(const Duration(milliseconds: 300));
    final last = tester.getBottomLeft(find.text('회원 탈퇴')).dy;
    final screen =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(screen - last, inInclusiveRange(100, 220));
  });

  testWidgets('MY: 회원 탈퇴를 누르면 탈퇴 화면이 열린다', (tester) async {
    await open(tester, const MyScreen());
    await show(tester, find.text('회원 탈퇴'));
    await tester.tap(find.text('회원 탈퇴'));
    await letItLoad(tester);
    expect(find.byType(WithdrawalScreen), findsOneWidget);
    expect(deletes(), 0);
  });

  testWidgets('MY: 프로필과 쿠폰 · 스탬프 숫자를 맨 위에 보여 준다', (tester) async {
    await open(tester, const MyScreen());
    expect(find.text('배고픈다람쥐'), findsOneWidget);
    expect(find.text('경북대'), findsOneWidget);
    expect(find.text('쿠폰 3장', findRichText: true), findsOneWidget);
    // 0개인 매장은 세지 않는다.
    expect(find.text('스탬프 2곳', findRichText: true), findsOneWidget);
  });

  testWidgets('MY: 숫자를 누르면 지갑의 그 탭이 열린다', (tester) async {
    final links = DeepLinkService.instance;
    await open(tester, const MyScreen());
    await tester.tap(find.text('스탬프 2곳', findRichText: true));
    expect(links.pendingWalletTab.value, 1);
    expect(links.pendingHomeSheetTab.value, HomeSheetTab.wallet);
    await tester.tap(find.text('쿠폰 3장', findRichText: true));
    expect(links.pendingWalletTab.value, 0);
  });

  testWidgets('MY: 값을 못 불러와도 숫자만 빠지고 메뉴는 남는다', (tester) async {
    for (final path in [
      '/api/users/me/',
      '/api/coupons/my/',
      '/api/coupons/stamps/my/all/',
    ]) {
      FakeBackend.routes['GET $path'] = (_) => throw const SocketException('x');
    }
    await open(tester, const MyScreen());
    expect(find.text('내 프로필'), findsOneWidget);
    expect(find.text('쿠폰', findRichText: true), findsOneWidget);
    expect(find.text('찜한 식당'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MY: 로그인 전에는 로그인만 권하고 숫자 · 탈퇴는 없다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await open(tester, const MyScreen());
    expect(find.text('로그인해 주세요'), findsOneWidget);
    expect(find.textContaining('스탬프', findRichText: true), findsNothing);
    if (shots) await captureScreen(tester, 'my_guest');
    await show(tester, find.text('계정'));
    expect(find.text('회원 탈퇴'), findsNothing);
  });

  testWidgets('MY: 좁은 화면 · 큰 글자 · 긴 닉네임에서도 넘치지 않는다', (tester) async {
    FakeBackend.routes['GET /api/users/me/'] = (_) => {
          'id': 1,
          'nickname': '가나다라마바사아자차카타파하가나',
          'campus': '경북대',
        };
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    setPhone(tester);
    tester.view.physicalSize = Size(
      320 * tester.view.devicePixelRatio,
      568 * tester.view.devicePixelRatio,
    );
    await tester.pumpWidget(castorApp(routes: {'/': (_) => const MyScreen()}));
    await letItLoad(tester);
    if (shots) await captureScreen(tester, 'my_small');
    await show(tester, find.text('회원 탈퇴'));
    expect(tester.takeException(), isNull);
  });
}
