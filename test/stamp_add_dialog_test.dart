import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/coupon/pin_entry_widgets.dart';
import 'package:new1/coupon/stamp_add_dialog.dart';
import 'package:new1/coupon/stamp_count_step.dart';
import 'package:new1/services/app_config_service.dart';

void main() {
  StampAddRequest? result;
  var closed = false;

  Future<void> open(WidgetTester tester) async {
    result = null;
    closed = false;
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showStampAddDialog(context, restaurantName: '라라더');
              closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('쿠폰 사용 화면과 같은 전체 화면: 매장명·직원 안내·매장 PIN·숫자 패드', (tester) async {
    await open(tester);

    expect(find.text('스탬프 적립'), findsOneWidget); // 상단 제목
    expect(find.text('라라더'), findsOneWidget);
    expect(find.text('직원에게 이 화면을 보여주세요'), findsOneWidget);
    expect(find.text('매장 PIN'), findsOneWidget);
    expect(find.byType(PinBoxes), findsOneWidget);
    expect(find.byType(PinKeypad), findsOneWidget);
    // 예전 작은 팝업의 요소는 더 이상 없다
    expect(find.text('적립하기'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  Future<void> typePin(WidgetTester tester) async {
    for (var i = 0; i < AppConfigService.pinLength; i++) {
      await tester.tap(find.text('${(i % 9) + 1}'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('PIN을 누르기 전에는 개수를 고를 수 없다', (tester) async {
    await open(tester);
    expect(find.byType(StampCountStep), findsNothing);
    expect(find.text('4개'), findsNothing);
    expect(find.text('4명'), findsNothing);
  });

  testWidgets('PIN 다음에 개수 단계가 열리고, 고르기 전에는 닫히지 않는다', (tester) async {
    await open(tester);
    await typePin(tester);

    expect(closed, isFalse);
    expect(find.text('스탬프 몇 개 찍을까요?'), findsOneWidget);
    // 미리 골라 둔 개수가 없다
    await tester.tap(find.text('개수를 골라 주세요'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
  });

  testWidgets('고른 개수가 PIN과 함께 돌아온다', (tester) async {
    await open(tester);
    await typePin(tester);
    await tester.tap(find.text('2개'));
    await tester.pump();
    await tester.tap(find.text('스탬프 2개 찍기'));
    await tester.pumpAndSettle();

    expect(closed, isTrue);
    expect(result!.pin.length, AppConfigService.pinLength);
    expect(result!.count, 2);
  });

  testWidgets('X로 닫으면 null', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(result, isNull);
  });
}
