// 넓은 화면(폴드·듀오 펼침, 가로)에서 본문이 가운데 일정 폭으로 모이는지, 일반 폰은 그대로인지.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:new1/widgets/content_width.dart';

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Widget _page() => const MaterialApp(
      home: Scaffold(
        body: ContentWidth(
          child: SizedBox.expand(key: Key('content')),
        ),
      ),
    );

void main() {
  testWidgets('일반 폰(390pt)에서는 폭을 건드리지 않는다', (tester) async {
    _setSize(tester, const Size(390, 844));
    await tester.pumpWidget(_page());
    final rect = tester.getRect(find.byKey(const Key('content')));
    expect(rect, const Rect.fromLTWH(0, 0, 390, 844));
    expect(find.byType(Center), findsNothing);
  });

  for (final size in const [
    Size(750, 832), // Z 폴드 펼침
    Size(832, 750), // Z 폴드 펼침 가로
    Size(626, 890), // 아이폰 듀오 펼침
    Size(890, 626), // 아이폰 듀오 펼침 가로
  ]) {
    testWidgets('넓은 화면 ${size.width.toInt()}×${size.height.toInt()} — 가운데 '
        '${kMaxContentWidth.toInt()}pt, 높이는 그대로', (tester) async {
      _setSize(tester, size);
      await tester.pumpWidget(_page());
      final rect = tester.getRect(find.byKey(const Key('content')));
      expect(rect.width, kMaxContentWidth);
      expect(rect.height, size.height);
      expect(rect.center.dx, closeTo(size.width / 2, 0.01));
    });
  }

  testWidgets('maxWidth 를 따로 줄 수 있다', (tester) async {
    _setSize(tester, const Size(890, 626));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ContentWidth(
          maxWidth: 440,
          child: SizedBox.expand(key: Key('content')),
        ),
      ),
    ));
    expect(tester.getRect(find.byKey(const Key('content'))).width, 440);
  });
}
