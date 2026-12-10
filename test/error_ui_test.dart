import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:new1/errors/app_error.dart';
import 'package:new1/errors/error_views.dart';
import 'package:new1/errors/read_retry.dart';
import 'package:new1/errors/session_expiry.dart';
import 'package:new1/errors/session_expiry_dialog.dart';
import 'package:new1/services/api_client.dart';

/// 에러 화면 통일(1210) — 원인 갈래 · 문구 · 읽기 재시도 · 칸/화면 에러 · 로그인 풀림 창.
void main() {
  group('원인 갈래', () {
    test('예외마다 갈래가 정해진다 — 모르는 예외는 서버 문제', () {
      expect(AppError.from(ApiNetworkException(const SocketException('x'))).kind, AppErrorKind.offline);
      expect(AppError.from(ApiNetworkException(TimeoutException('t'))).kind, AppErrorKind.offline);
      expect(AppError.from(TimeoutException('t')).kind, AppErrorKind.offline);
      expect(AppError.from(const ApiAuthException('세션')).kind, AppErrorKind.auth);
      expect(AppError.from(ApiHttpException(503, '')).kind, AppErrorKind.server);
      expect(AppError.from(ApiHttpException(503, '')).status, 503);
      expect(AppError.from(StateError('뭔가')).kind, AppErrorKind.server);
    });

    test('4xx 는 서버 문구가 읽을 만하면 그대로, 아니면 서버 문제', () {
      final ok = AppError.from(ApiHttpException(409, '{"detail":"이미 받은 쿠폰이에요"}'));
      expect(ok.kind, AppErrorKind.serverMessage);
      expect(ok.title, '이미 받은 쿠폰이에요');
      expect(ok.retryable, isFalse);
      for (final body in ['', '{"detail":"Not found."}', '{"detail":"ValueError at line 3"}', '<html>', '{"detail":"HTTP 400 잘못"}']) {
        expect(AppError.from(ApiHttpException(400, body)).kind, AppErrorKind.server, reason: body);
      }
    });

    test('화면에 영어 · 코드가 안 나간다', () {
      for (final e in AppErrorKind.values) {
        final err = AppError(e);
        for (final t in [err.title, err.hint, err.snackText]) {
          expect(t, isNot(matches(RegExp(r'[A-Za-z]{3,}|\d{3}'))), reason: '$e: $t');
        }
      }
    });
  });

  group('읽기 재시도(30초)', () {
    http.Response r(int code) => http.Response('', code);

    test('503 두 번 뒤 200 — 2초 · 4초 쉬고 성공', () async {
      final codes = [503, 503, 200];
      final waits = <Duration>[];
      var t = Duration.zero;
      final res = await ReadRetry.run(() async => r(codes.removeAt(0)),
          sleep: (d) async { waits.add(d); t += d; }, elapsed: () => t);
      expect(res.statusCode, 200);
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4)]);
    });

    test('계속 503 이면 30초 안에서 멈추고 마지막 응답을 준다', () async {
      final waits = <Duration>[];
      var t = Duration.zero;
      var calls = 0;
      final res = await ReadRetry.run(() async { calls++; return r(503); },
          sleep: (d) async { waits.add(d); t += d; }, elapsed: () => t);
      expect(res.statusCode, 503);
      expect(waits.fold<Duration>(Duration.zero, (a, b) => a + b) < ReadRetry.budget, isTrue);
      expect(waits, [const Duration(seconds: 2), const Duration(seconds: 4), const Duration(seconds: 8)]);
      expect(calls, 4);
    });

    test('다시 해도 소용없는 응답(404 · 500)은 바로 돌려준다', () async {
      for (final code in [404, 500, 200]) {
        var calls = 0;
        final res = await ReadRetry.run(() async { calls++; return r(code); }, sleep: (_) async {});
        expect(res.statusCode, code);
        expect(calls, 1);
      }
    });

    test('인터넷이 끊긴 것은 기다리지 않고 바로 실패', () async {
      var calls = 0;
      await expectLater(
        ReadRetry.run(() async { calls++; throw const SocketException('down'); }, sleep: (_) async {}),
        throwsA(isA<SocketException>()),
      );
      expect(calls, 1);
    });

    test('시간 초과가 계속되면 TimeoutException', () async {
      var t = Duration.zero;
      await expectLater(
        ReadRetry.run(() async => throw TimeoutException('slow'),
            sleep: (d) async => t += d, elapsed: () => t),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('칸 · 화면 에러', () {
    Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('칸: 무엇이 안 됐는지 + 할 일 + 다시 시도', (tester) async {
      var retried = 0;
      await tester.pumpWidget(wrap(ErrorBox(
        screen: 'test', subject: '학생회 · 전국 혜택을 불러오지 못했어요',
        error: ApiHttpException(503, ''), onRetry: () => retried++,
      )));
      expect(find.text('학생회 · 전국 혜택을 불러오지 못했어요'), findsOneWidget);
      expect(find.text('잠시 후 다시 시도해 주세요'), findsOneWidget);
      await tester.tap(find.text('↻ 다시 시도'));
      expect(retried, 1);
    });

    testWidgets('칸: 서버가 이유를 준 실패는 다시 시도가 없다', (tester) async {
      await tester.pumpWidget(wrap(ErrorBox(
        screen: 'test', subject: '쿠폰을 받지 못했어요',
        error: ApiHttpException(409, '{"detail":"이미 받은 쿠폰이에요"}'), onRetry: () {},
      )));
      expect(find.text('이미 받은 쿠폰이에요'), findsOneWidget);
      expect(find.text('↻ 다시 시도'), findsNothing);
    });

    testWidgets('화면: 서버 문제면 다시 시도 + 문의하기, 걱정 한 줄', (tester) async {
      await tester.pumpWidget(wrap(ErrorScreen(
        screen: 'test', error: ApiHttpException(503, ''), reassure: '받은 쿠폰은 그대로 있어요.', onRetry: () {},
      )));
      expect(find.text('잠깐 문제가 생겼어요'), findsOneWidget);
      expect(find.text('받은 쿠폰은 그대로 있어요.'), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
      expect(find.text('계속 안 되면 문의하기 ›'), findsOneWidget);
    });

    testWidgets('화면: 앱 시작 실패는 제목을 바꾼다 · 인터넷 끊김', (tester) async {
      await tester.pumpWidget(wrap(ErrorScreen(
        screen: 'app.start', error: ApiNetworkException(const SocketException('x')),
        title: '앱을 시작하지 못했어요', onRetry: () {},
      )));
      expect(find.text('앱을 시작하지 못했어요'), findsOneWidget);
      expect(find.text('인터넷 연결을 확인하고 다시 시도해 주세요.'), findsOneWidget);
      expect(find.text('계속 안 되면 문의하기 ›'), findsOneWidget);
    });
  });

  group('로그인 풀림 창', () {
    testWidgets('여러 번 울려도 창은 하나 · 로그인을 누르면 보던 화면으로 돌아올 로그인 화면', (tester) async {
      final key = GlobalKey<NavigatorState>();
      final pushed = <Object?>[];
      final host = SessionExpiryHost(key)..attach();
      addTearDown(host.detach);
      await tester.pumpWidget(MaterialApp(
        navigatorKey: key,
        home: const Scaffold(body: Text('보던 화면')),
        onGenerateRoute: (s) {
          pushed.add(s.arguments);
          return MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('로그인')));
        },
      ));
      SessionExpiry.notify();
      SessionExpiry.notify();
      await tester.pumpAndSettle();
      expect(find.byType(SessionExpiredDialog), findsOneWidget);
      expect(find.textContaining('받은 쿠폰과 스탬프는 그대로예요'), findsOneWidget);
      await tester.tap(find.text('카카오로 다시 로그인'));
      await tester.pumpAndSettle();
      expect(pushed, [const {'redirect': 'session_expired'}]);
      expect(find.text('로그인'), findsOneWidget);
    });

    testWidgets('나중에 — 창만 닫고 화면은 그대로', (tester) async {
      final key = GlobalKey<NavigatorState>();
      final host = SessionExpiryHost(key)..attach();
      addTearDown(host.detach);
      await tester.pumpWidget(MaterialApp(navigatorKey: key, home: const Scaffold(body: Text('보던 화면'))));
      SessionExpiry.notify();
      await tester.pumpAndSettle();
      await tester.tap(find.text('나중에'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionExpiredDialog), findsNothing);
      expect(find.text('보던 화면'), findsOneWidget);
    });
  });

  group('한 줄 문구(snackFor)', () {
    test('서버 문제는 무엇이 안 됐는지 + 할 일', () {
      expect(const AppError(AppErrorKind.server).snackFor('초대장을 공유하지 못했어요'),
          '초대장을 공유하지 못했어요. 잠시 후 다시 시도해 주세요');
    });
    test('인터넷 끊김 · 서버 안내는 그 갈래 문장을 쓴다', () {
      expect(const AppError(AppErrorKind.offline).snackFor('x'), '인터넷 연결을 확인해 주세요');
      expect(
          const AppError(AppErrorKind.serverMessage, serverMessage: '이미 받은 쿠폰이에요')
              .snackFor('x'),
          '이미 받은 쿠폰이에요');
    });
    test('주제가 없으면 기본 문장', () {
      expect(const AppError(AppErrorKind.server).snackFor(null),
          const AppError(AppErrorKind.server).snackText);
    });
  });
}
