// 하단 탭이 화면 전체 높이를 차지하면 탭 화면의 안내(SnackBar)가 화면 위로 밀려나 보이지 않는다.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/widgets/liquid_glass_bottom_bar.dart';

void main() {
  testWidgets('탭 화면의 안내는 하단 탭 바로 위에 보인다', (tester) async {
    tester.view.physicalSize = const Size(411, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        extendBody: true,
        body: const SizedBox.expand(),
        bottomNavigationBar: LiquidGlassBottomBar(
          tabs: const [
            LiquidGlassTab(label: '홈', assetPath: ''),
            LiquidGlassTab(label: 'MY', assetPath: ''),
          ],
          selectedIndex: 0,
          onTap: (_) {},
          iconBuilder: (_, __) => const SizedBox.square(dimension: 24),
          selectedColor: Colors.black,
          unselectedColor: Colors.grey,
          selectedLabelStyle: const TextStyle(fontSize: 12),
          unselectedLabelStyle: const TextStyle(fontSize: 12),
        ),
      ),
    ));
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
        .showSnackBar(const SnackBar(content: Text('안내')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('안내').hitTestable(), findsOneWidget);
    final gap = tester.getRect(find.text('MY').last).top -
        tester.getRect(find.text('안내')).bottom;
    expect(gap, inInclusiveRange(0, 100));
  });
}
