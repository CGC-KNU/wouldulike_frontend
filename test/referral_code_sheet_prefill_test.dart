import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:new1/services/app_session.dart';
import 'package:new1/widgets/referral_code_sheet.dart';

import 'castor/harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = HttpOverrides.current;
  setUpAll(() => HttpOverrides.global = CastorHttpOverrides());
  tearDownAll(() => HttpOverrides.global = previous);
  setUp(() {
    FakeBackend.reset();
    AppSession.changing = false;
    SharedPreferences.setMockInitialValues({
      'jwt_access_token': 'account-a',
      'jwt_refresh_token': 'refresh-a',
      'user_id': 1,
      'access_expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
    });
  });

  /// 버튼을 누르면 [presentReferralCodeSheet] 를 연다. 결과는 [results] 에 쌓인다.
  Widget host(List<ReferralSheetResult?> results,
      {String? code, bool autoSubmit = false}) {
    return MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              results.add(await presentReferralCodeSheet(
                context,
                initialCode: code,
                autoSubmit: autoSubmit,
                claimSource: 'code_link',
              ));
            },
            child: const Text('열기'),
          ),
        ),
      ),
    );
  }

  testWidgets('링크·QR 은 열자마자 그 코드로 받는다 (바로 발급)', (tester) async {
    final sent = <Map<String, dynamic>>[];
    FakeBackend.routes['POST /api/coupons/referrals/accept/'] = (req) {
      sent.add(req.jsonBody);
      return {
        'ok': true,
        'code_kind': 'event',
        'event_kind': 'special',
        'issued_coupons': [
          {'code': 'C-1', 'restaurant_id': 1}
        ],
      };
    };
    final results = <ReferralSheetResult?>[];
    await tester.pumpWidget(host(results, code: 'IG1216A', autoSubmit: true));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(sent, [
      {'ref_code': 'IG1216A'}
    ]);
    // 「쿠폰 받기」를 누르지 않았는데 입력 창이 닫히고 발급 창이 떴다.
    expect(find.text('나중에 할게요'), findsNothing);
    expect(find.textContaining('쿠폰'), findsWidgets);
  });

  testWidgets('바로 받기가 실패하면 코드와 이유를 보여 준 채 남고 다시 누를 수 있다', (tester) async {
    FakeBackend.routes['POST /api/coupons/referrals/accept/'] = (_) =>
        FakeResponse.json({'detail': 'invalid referral code'}, status: 400);
    final results = <ReferralSheetResult?>[];
    await tester.pumpWidget(host(results, code: 'NOPE1', autoSubmit: true));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'NOPE1'), findsOneWidget);
    expect(find.text('없는 코드예요'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNotNull);
    expect(results, isEmpty);
  });

  testWidgets('손으로 여는 창은 예전처럼 비어 있고 아무것도 보내지 않는다', (tester) async {
    final results = <ReferralSheetResult?>[];
    await tester.pumpWidget(host(results));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, isEmpty);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
    expect(
        FakeBackend.log.where((l) => l.contains('referrals/accept')), isEmpty);
  });
}
