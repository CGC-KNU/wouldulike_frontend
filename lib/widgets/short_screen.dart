// 키가 작은 화면(갤럭시 Z 플립 바깥 화면 361×399, 아이폰 듀오 바깥 화면 466×678 등)에서
// 세로 Column 이 넘쳐 버튼이 잘리지 않게 하는 도우미.
//
// 공간이 넉넉한 일반 폰에서는 지금 배치를 그대로 두고, 모자랄 때만 스크롤되게 바꾼다.
import 'package:flutter/material.dart';

/// [child](Spacer · Expanded 를 써도 되는 Column)를 화면 높이만큼 채워 그리되,
/// 내용이 화면보다 길면 잘리는 대신 스크롤된다.
///
/// 안에 ListView 처럼 스스로 스크롤되는 위젯은 넣지 않는다(IntrinsicHeight 가 못 잰다).
/// 그런 목록 화면은 [ShortScreenLayout] 을 쓴다.
class ScrollWhenShort extends StatelessWidget {
  const ScrollWhenShort({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        primary: false,
        physics: const ClampingScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(child: child),
        ),
      ),
    );
  }
}

/// 위아래 고정 칸 사이에 목록(Expanded)이 있는 화면용.
///
/// 높이가 [compactBelow] 보다 작으면 `compact: true` 로 [builder] 를 부르고 전체를 스크롤되게 감싼다.
/// compact 일 때 [builder] 는 Expanded · Spacer 대신 고정 높이([kShortScreenListHeight] 등)를 써야 한다.
class ShortScreenLayout extends StatelessWidget {
  const ShortScreenLayout({
    super.key,
    required this.builder,
    this.compactBelow = 540,
  });

  final Widget Function(BuildContext context, bool compact) builder;

  /// 이 높이(패딩 안쪽 기준)보다 작으면 compact. 기본 540 은 아이폰 SE(667pt) 본문보다 작고
  /// 플립 바깥 화면보다 크다.
  final double compactBelow;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < compactBelow;
        final child = builder(context, compact);
        if (!compact) return child;
        return SingleChildScrollView(
          primary: false,
          physics: const ClampingScrollPhysics(),
          child: child,
        );
      },
    );
  }
}

/// compact 화면에서 목록에 줄 고정 높이(식당 카드 두세 개).
const double kShortScreenListHeight = 220;
