import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/onboarding/onboarding_prefs.dart';
import 'package:new1/onboarding/onboarding_reward_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 로그인 전 식당 고르기에서 고른 대학가는 기기에 남는다.
/// 전에는 화면 상태에만 있어, 앱이 백그라운드에서 정리됐다가 다시 열리면 또 물었다(1210 실험실 재현).
void main() {
  Future<void> pumpFlow(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: OnboardingRewardFlow(preLogin: true, onFinished: () {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('고른 대학가가 있으면 다시 묻지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_picked_campus': '계명대'});
    await pumpFlow(tester);
    expect(find.text('먼저 대학가를 선택해주세요.'), findsNothing);
    expect(find.text('원하는 식당을 선택해 주세요.'), findsOneWidget);
    expect(find.text('계명대'), findsOneWidget);
  });

  testWidgets('처음이면 대학가부터 묻는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpFlow(tester);
    expect(find.text('먼저 대학가를 선택해주세요.'), findsOneWidget);
  });

  testWidgets('모르는 값은 버린다 — 예전 이름이거나 깨진 값', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_picked_campus': '서울대'});
    await pumpFlow(tester);
    expect(find.text('먼저 대학가를 선택해주세요.'), findsOneWidget);
  });

  test('고른 식당과 같이 지운다 — 다음 사람에게 남지 않게', () async {
    SharedPreferences.setMockInitialValues({});
    await OnboardingPrefs.savePickedCampus('영남대');
    expect(await OnboardingPrefs.pickedCampus(), '영남대');
    await OnboardingPrefs.clearAccountScoped();
    expect(await OnboardingPrefs.pickedCampus(), isNull);
  });
}
