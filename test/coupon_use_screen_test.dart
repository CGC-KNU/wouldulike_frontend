import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/coupon/redeem_pin_dialog.dart';
import 'package:new1/services/coupon_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> openScreen(WidgetTester tester, {bool withStamp = false}) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showCouponRedeemPinDialog(
                context: context,
                coupon: UserCoupon(
                  code: 'ABCD1234',
                  status: CouponStatus.issued,
                  expiresAt: DateTime.now().add(const Duration(days: 2)),
                ),
                restaurantId: 7,
                restaurantName: '라라더',
                fromScreen: 'test',
                initialAddStamp: withStamp,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // 미리 불러오는 스탬프 현황 요청(5초 제한)을 흘려보낸다
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('전체 화면으로 열리고 직원 안내·매장 PIN·도움말을 보여준다', (tester) async {
    await openScreen(tester);

    expect(find.text('쿠폰 사용'), findsOneWidget);
    expect(find.text('라라더'), findsOneWidget);
    expect(find.text('직원에게 이 화면을 보여주세요'), findsOneWidget);
    expect(find.text('매장 PIN'), findsOneWidget);
    expect(find.text('PIN은 계산대 안내문에 있어요'), findsOneWidget);
    expect(find.textContaining('관리자'), findsNothing);
  });

  testWidgets('PIN 화면에는 스탬프 개수를 고르는 곳이 없다 (QR 「스탬프도 찍기」로 와도)', (tester) async {
    await openScreen(tester, withStamp: true);

    expect(find.byType(Switch), findsNothing);
    expect(find.textContaining('몇 명이'), findsNothing);
    expect(find.textContaining('몇 개'), findsNothing);
  });

  testWidgets('숫자 패드를 누르면 PIN 칸이 채워지고 지우면 줄어든다', (tester) async {
    await openScreen(tester);

    await tester.tap(find.text('1'));
    await tester.tap(find.text('2'));
    await tester.pump();
    expect(find.text('•'), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(find.text('•'), findsOneWidget);
  });
}
