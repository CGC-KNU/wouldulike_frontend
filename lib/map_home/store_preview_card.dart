import 'package:flutter/material.dart';

import '../utils/location_helper.dart';
import '../widgets/network_thumb.dart';
import 'map_marker_icons.dart';
import 'restaurant_filter_controller.dart';

/// 마커를 누르면 지도 아래에 뜨는 작은 카드. 누르면 상세가 열린다.
class StorePreviewCard extends StatelessWidget {
  const StorePreviewCard({
    super.key,
    required this.store,
    required this.userLocation,
    required this.onTap,
    required this.onClose,
  });

  final MapStore store;
  final LatLon? userLocation;
  final VoidCallback onTap;
  final VoidCallback onClose;

  static const double height = 104;

  @override
  Widget build(BuildContext context) {
    final r = store.restaurant;
    final distance = (userLocation != null && r.hasCoordinates)
        ? LocationHelper.formatDistance(LocationHelper.distanceMeters(
            userLocation!, LatLon(r.lat!, r.lng!)))
        : null;
    final meta = [
      store.categoryLabel,
      if (distance != null)
        distance
      else if (r.zone.trim().isNotEmpty)
        r.zone.trim(),
    ].where((v) => v.isNotEmpty).join(' · ');

    return Material(
      color: Colors.white,
      elevation: 6,
      shadowColor: const Color(0x40000000),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
            child: Row(
              children: [
                NetworkThumb(
                  url: r.imageUrls.isNotEmpty ? r.imageUrls.first : null,
                  width: 80,
                  height: 80,
                  borderRadius: BorderRadius.circular(12),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        r.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: Color(0xFF111827),
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: _badges(),
                      ),
                    ],
                  ),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkResponse(
                      onTap: onClose,
                      radius: 18,
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded,
                            size: 18, color: Color(0xFF9CA3AF)),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.chevron_right_rounded,
                          size: 22, color: Color(0xFF9CA3AF)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _badges() {
    final badges = <Widget>[];
    if (store.hasCoupon) {
      badges.add(_Badge(
        label: '쿠폰 ${store.usableCoupons}장',
        color: MapMarkerPalette.coupon,
      ));
    }
    if (store.stampTarget > 0 && store.stampCurrent > 0) {
      badges.add(_Badge(
        label: '스탬프 ${store.stampCurrent}/${store.stampTarget}',
        color: MapMarkerPalette.stamp,
      ));
    } else if (store.stampTarget > 0) {
      badges.add(const _Badge(label: '스탬프 적립 매장', color: Color(0xFF6B7280)));
    }
    if (store.isFavorite) {
      badges.add(const _Badge(label: '찜', color: MapMarkerPalette.favorite));
    }
    if (badges.isEmpty) {
      badges
          .add(const _Badge(label: '우주라이크 제휴', color: MapMarkerPalette.plain));
    }
    return badges;
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
