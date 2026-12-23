// 넓은 화면(갤럭시 Z 폴드 펼침, 아이폰 듀오 펼침, 태블릿, 가로 화면)에서
// 카드·버튼이 화면 끝까지 늘어나지 않게 가운데에 일정 폭으로 모은다.
//
// 폭이 [kMaxContentWidth] 이하인 일반 폰에서는 child 를 그대로 돌려줘 배치가 바뀌지 않는다.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 넓은 화면에서 본문이 차지할 최대 폭.
const double kMaxContentWidth = 600;

/// [child] 를 가운데에 최대 [maxWidth] 폭으로 놓는다. 높이는 부모가 준 만큼 그대로 쓴다.
///
/// 배경(Scaffold 색)은 화면 전체에 그대로 깔리고, 안쪽 내용만 가운데로 모인다.
class ContentWidth extends StatelessWidget {
  const ContentWidth({
    super.key,
    required this.child,
    this.maxWidth = kMaxContentWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedWidth || constraints.maxWidth <= maxWidth) {
          return child;
        }
        final width = math.min(maxWidth, constraints.maxWidth);
        return Center(
          child: SizedBox(
            width: width,
            height: constraints.hasBoundedHeight ? constraints.maxHeight : null,
            child: child,
          ),
        );
      },
    );
  }
}
