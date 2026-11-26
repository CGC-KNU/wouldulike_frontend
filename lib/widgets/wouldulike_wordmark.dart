import 'package:flutter/material.dart';

/// 'WouldULike' 워드마크(Alkatra). 예전 홈 AppBar 의 로고를 그대로 옮겼다.
class WouldULikeWordmark extends StatelessWidget {
  const WouldULikeWordmark({
    super.key,
    this.scale = 1.0,
    this.color,
    this.shadows,
  });

  final double scale;
  final Color? color;
  final List<Shadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Colors.black.withValues(alpha: 0.87);
    TextStyle style(double size, FontWeight weight) => TextStyle(
          color: ink,
          fontSize: size * scale,
          fontFamily: 'Alkatra',
          fontWeight: weight,
          height: 1.1,
          letterSpacing: -0.5,
          shadows: shadows,
        );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Would', style: style(23, FontWeight.w400)),
          TextSpan(text: 'U', style: style(27, FontWeight.w500)),
          TextSpan(text: 'Like', style: style(23, FontWeight.w500)),
        ],
      ),
      textAlign: TextAlign.left,
    );
  }
}
