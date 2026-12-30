import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/my.dart';
import 'package:new1/services/app_session.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'castor/harness.dart';

void main() {
  final previous = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previous);

  // 테스트에는 카카오 SDK 가 없어 카카오 쪽 로그아웃은 늘 실패한다 — 그래도 로그인 화면으로 가야 한다.
  for (final provider in ['kakao', 'apple']) {
    testWidgets('$provider 계정으로 로그아웃하면 보던 화면을 걷고 로그인 화면으로 간다', (tester) async {
      AppSession.changing = false;
      FakeBackend.reset();
      PackageInfo.setMockInitialValues(
          appName: 't',
          packageName: 't',
          version: '2.7.1',
          buildNumber: '1',
          buildSignature: '');
      SharedPreferences.setMockInitialValues({
        'jwt_access_token': 'a',
        'jwt_refresh_token': 'r',
        'user_id': 1,
        '${provider}_logged_in': true,
        'user_${provider}_id': '1',
      });
      setPhone(tester);
      await tester.pumpWidget(castorApp(routes: {
        '/': (_) => const MyScreen(),
        '/login': (_) => const Scaffold(body: Text('로그인 화면')),
      }));
      await letItLoad(tester);

      await tester.scrollUntilVisible(find.text('회원 탈퇴'), 120,
          scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('로그아웃'));
      await letItLoad(tester, total: const Duration(seconds: 7));

      expect(find.text('로그인 화면'), findsOneWidget);
      expect(find.byType(MyScreen, skipOffstage: false), findsNothing);
      expect(find.textContaining('실패했어요'), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('jwt_access_token'), isNull);
      expect(prefs.getBool('${provider}_logged_in'), isNull);
      // 뒤로 가도 이전 화면이 없다.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isFalse);
    });
  }
}
