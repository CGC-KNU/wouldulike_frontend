import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/widgets/referral_code_sheet.dart';

void main() {
  testWidgets('링크로 연 코드 입력 창은 코드가 채워져 「쿠폰 받기」가 바로 눌린다', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ReferralCodeSheet(initialCode: 'IG1216A')),
    ));
    expect(find.widgetWithText(TextField, 'IG1216A'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('손으로 여는 창은 예전처럼 비어 있고 버튼이 꺼져 있다', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: ReferralCodeSheet()),
    ));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller?.text, isEmpty);
    final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
    expect(button.onPressed, isNull);
  });
}
