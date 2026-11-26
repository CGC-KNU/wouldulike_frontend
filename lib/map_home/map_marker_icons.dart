import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';

import 'restaurant_filter_controller.dart';

/// 지도 마커 색. 쿠폰(바로 쓸 수 있는 혜택) > 스탬프 적립 중 > 일반 제휴.
class MapMarkerPalette {
  static const coupon = Color(0xFF4F46E5);
  static const stamp = Color(0xFFF59E0B);
  static const plain = Color(0xFF312E81);
  static const favorite = Color(0xFFF43F5E);

  static Color of(MapStoreBenefit benefit) => switch (benefit) {
        MapStoreBenefit.coupon => coupon,
        MapStoreBenefit.stamp => stamp,
        MapStoreBenefit.none => plain,
      };

  static IconData iconOf(MapStoreBenefit benefit) => switch (benefit) {
        MapStoreBenefit.coupon => Icons.confirmation_number_rounded,
        MapStoreBenefit.stamp => Icons.workspace_premium_rounded,
        MapStoreBenefit.none => Icons.restaurant_rounded,
      };
}

/// 마커 이미지 캐시. 위젯을 이미지로 굽는 데 수십 ms 가 걸려 상태 조합별로 한 번만 만든다.
class MapMarkerIcons {
  final Map<String, NOverlayImage> _cache = {};
  NOverlayImage? _cluster;

  static const double pinSize = 34;
  static const double selectedPinSize = 44;

  NOverlayImage? cached(MapStoreBenefit benefit,
          {required bool selected, required bool favorite}) =>
      _cache[_key(benefit, selected, favorite)];

  NOverlayImage? get cluster => _cluster;

  static String _key(MapStoreBenefit b, bool selected, bool favorite) =>
      '${b.name}:$selected:$favorite';

  /// 지도에 올리기 전에 필요한 조합을 미리 굽는다.
  Future<void> warmUp(BuildContext context) async {
    for (final benefit in MapStoreBenefit.values) {
      for (final favorite in const [false, true]) {
        for (final selected in const [false, true]) {
          if (!context.mounted) return;
          await iconFor(context, benefit,
              selected: selected, favorite: favorite);
        }
      }
    }
    if (!context.mounted) return;
    _cluster ??= await NOverlayImage.fromWidget(
      widget: const _ClusterBubble(),
      size: const Size(44, 44),
      context: context,
    );
  }

  Future<NOverlayImage> iconFor(
    BuildContext context,
    MapStoreBenefit benefit, {
    required bool selected,
    required bool favorite,
  }) async {
    final key = _key(benefit, selected, favorite);
    final hit = _cache[key];
    if (hit != null) return hit;
    final size = selected ? selectedPinSize : pinSize;
    final image = await NOverlayImage.fromWidget(
      widget: MapPin(
        benefit: benefit,
        selected: selected,
        favorite: favorite,
        size: size,
      ),
      size: MapPin.canvasSize(size),
      context: context,
    );
    _cache[key] = image;
    return image;
  }
}

/// 물방울 모양 핀: 동그라미 + 아래 꼬리. 혜택 종류별 색·아이콘, 찜이면 오른쪽 위 하트.
class MapPin extends StatelessWidget {
  const MapPin({
    super.key,
    required this.benefit,
    required this.selected,
    required this.favorite,
    required this.size,
  });

  final MapStoreBenefit benefit;
  final bool selected;
  final bool favorite;
  final double size;

  /// 그림 전체 크기. 꼬리 끝이 그림 맨 아래 가운데라 마커 anchor(0.5, 1)와 맞는다.
  static Size canvasSize(double size) => Size(size + 6, size + 9);

  @override
  Widget build(BuildContext context) {
    final color = MapMarkerPalette.of(benefit);
    final ring = selected ? 3.0 : 2.0;
    final canvas = canvasSize(size);
    return SizedBox(
      width: canvas.width,
      height: canvas.height,
      child: Stack(
        children: [
          Positioned(
            left: canvas.width / 2 - 6,
            top: canvas.height - 12,
            child: CustomPaint(
              size: const Size(12, 12),
              painter: _PinTailPainter(color),
            ),
          ),
          Positioned(
            left: 3,
            top: 3,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: ring),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Icon(
                MapMarkerPalette.iconOf(benefit),
                color: Colors.white,
                size: size * 0.5,
              ),
            ),
          ),
          if (favorite)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                width: size * 0.42,
                height: size * 0.42,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFFFE4E6), width: 1),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.favorite_rounded,
                  size: size * 0.28,
                  color: MapMarkerPalette.favorite,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinTailPainter extends CustomPainter {
  _PinTailPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PinTailPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// 여러 매장이 겹칠 때의 묶음 마커 배경. 숫자는 캡션으로 올린다.
class _ClusterBubble extends StatelessWidget {
  const _ClusterBubble();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: MapMarkerPalette.coupon.withValues(alpha: 0.92),
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [
          BoxShadow(
              color: Color(0x40000000), blurRadius: 5, offset: Offset(0, 2)),
        ],
      ),
    );
  }
}
