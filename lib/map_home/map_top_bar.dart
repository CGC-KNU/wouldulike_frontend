import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../config/analytics_events.dart';
import '../services/master_content.dart';
import '../utils/analytics_logger.dart';
import '../widgets/wouldulike_wordmark.dart';
import 'restaurant_filter_controller.dart';

/// 지도 홈 상단: 로고 → [검색창][쿠폰함] → [쿠폰][스탬프][찜] | 카테고리… (가로 슬라이드).
class MapTopBar extends StatelessWidget {
  const MapTopBar({
    super.key,
    required this.filters,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchSubmitted,
    required this.onOpenCoupons,
    this.onEnterPartner,
  });

  final RestaurantFilterController filters;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onOpenCoupons;

  /// 사장님 계정일 때 로고 줄 오른쪽에 '파트너' 스위치를 둔다. null 이면 숨긴다.
  final VoidCallback? onEnterPartner;

  static const double logoHeight = 34;
  static const double searchHeight = 48;
  static const double chipsHeight = 34;

  /// 상단 영역 전체 높이(상태바 아래부터). 시트가 최대로 올라와도 이 아래에서 멈춘다.
  static const double contentHeight =
      6 + logoHeight + 4 + searchHeight + 10 + chipsHeight + 10;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 6),
        SizedBox(
          height: logoHeight,
          child: Padding(
            padding: const EdgeInsets.only(left: 18, right: 16),
            child: Row(
              children: [
                const WouldULikeWordmark(
                  scale: 0.95,
                  shadows: [
                    Shadow(color: Colors.white, blurRadius: 6),
                    Shadow(color: Colors.white, blurRadius: 12),
                  ],
                ),
                const Spacer(),
                if (onEnterPartner != null)
                  _PartnerSwitch(onTurnOn: onEnterPartner!),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: searchHeight,
            child: Row(
              children: [
                Expanded(child: _buildSearchField(context)),
                const SizedBox(width: 8),
                _CouponButton(onTap: onOpenCoupons),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: chipsHeight,
          child: ListenableBuilder(
            listenable: filters,
            builder: (context, _) => _buildChips(),
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _buildSearchField(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
              color: Color(0x26000000), blurRadius: 10, offset: Offset(0, 2)),
        ],
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([searchController, searchFocusNode]),
        builder: (context, _) {
          final hasText = searchController.text.isNotEmpty;
          return TextField(
            controller: searchController,
            focusNode: searchFocusNode,
            textInputAction: TextInputAction.search,
            onChanged: (value) => filters.searchQuery = value,
            onSubmitted: onSearchSubmitted,
            style: const TextStyle(
              color: Color(0xFF111827),
              fontSize: 15,
              fontFamily: 'Pretendard',
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              isCollapsed: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              hintText: '우주라이크 식당·메뉴 검색',
              hintStyle: const TextStyle(
                color: Color(0xFF9CA3AF),
                fontSize: 15,
                fontFamily: 'Pretendard',
                fontWeight: FontWeight.w500,
              ),
              prefixIcon: const Icon(Icons.search_rounded,
                  color: Color(0xFF4F46E5), size: 22),
              suffixIcon: hasText
                  ? IconButton(
                      onPressed: () {
                        searchController.clear();
                        filters.searchQuery = '';
                        onSearchSubmitted('');
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                      color: const Color(0xFF6B7280),
                      tooltip: '검색어 지우기',
                    )
                  : null,
            ),
          );
        },
      ),
    );
  }

  Widget _buildChips() {
    final categories = filters.categories;
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        _MapChip(
          label: '쿠폰',
          icon: Icons.confirmation_number_outlined,
          selected: filters.couponOnly,
          onTap: () {
            _logFilter('coupon_only', !filters.couponOnly);
            filters.couponOnly = !filters.couponOnly;
          },
        ),
        const SizedBox(width: 6),
        _MapChip(
          label: '스탬프',
          icon: Icons.workspace_premium_outlined,
          selected: filters.stampOnly,
          onTap: () {
            _logFilter('stamp_only', !filters.stampOnly);
            filters.stampOnly = !filters.stampOnly;
          },
        ),
        const SizedBox(width: 6),
        _MapChip(
          label: '찜',
          icon: filters.favoriteOnly
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          selected: filters.favoriteOnly,
          onTap: () {
            _logFilter('favorite_only', !filters.favoriteOnly);
            filters.favoriteOnly = !filters.favoriteOnly;
          },
        ),
        Center(
          child: Container(
            width: 1,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            color: const Color(0x33111827),
          ),
        ),
        for (final category in categories) ...[
          _buildCategoryChip(category),
          const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _buildCategoryChip(String category) {
    final key = MasterContent.normalize(category, unknownAsEtc: false);
    final known = MasterContent.knownCodes.contains(key);
    final label = known
        ? MasterContent.labelOf(key)
        : (category.trim().isEmpty ? '기타' : category.trim());
    final svg = known ? MasterContent.svgOf(key) : MasterContent.svgOf('ALL');
    final selected = filters.category == category;
    return _MapChip(
      label: label,
      svgAsset: svg,
      selected: selected,
      onTap: () {
        if (selected) return;
        AnalyticsLogger.logEvent(
          AnalyticsEvents.affiliateCategoryClick,
          parameters: {
            'category': category,
            'from_category': filters.category,
            'surface': 'map',
          },
        );
        filters.category = category;
      },
    );
  }

  void _logFilter(String filter, bool enabled) {
    AnalyticsLogger.logEvent(
      AnalyticsEvents.affiliateFilterClick,
      parameters: {'filter': filter, 'enabled': enabled, 'surface': 'map'},
    );
  }
}

/// 사장님 계정의 '파트너 모드' 켜기 — 지도 홈 로고 줄 오른쪽 끝. 일반 모드 화면이라 늘 꺼진 모습이다.
/// 켜면 사장님 화면으로 들어가고, 거기서 끄면 다시 이 지도 홈으로 돌아온다.
class _PartnerSwitch extends StatelessWidget {
  const _PartnerSwitch({required this.onTurnOn});

  final VoidCallback onTurnOn;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '파트너 모드로 전환',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        child: InkWell(
          borderRadius: BorderRadius.circular(17),
          onTap: onTurnOn,
          child: Container(
            height: 30,
            padding: const EdgeInsets.only(left: 10, right: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 8,
                    offset: Offset(0, 2)),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '파트너',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF050072),
                  ),
                ),
                Transform.scale(
                  scale: 0.72,
                  child: Switch.adaptive(
                    value: false,
                    activeTrackColor: const Color(0xFF050072),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (_) => onTurnOn(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CouponButton extends StatelessWidget {
  const _CouponButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '쿠폰함',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        elevation: 0,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: MapTopBar.searchHeight,
            height: MapTopBar.searchHeight,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 10,
                    offset: Offset(0, 2)),
              ],
              color: Colors.white,
            ),
            alignment: Alignment.center,
            child: Image.asset(
              'assets/images/coupon.png',
              width: 24,
              height: 27,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}

/// 지도 위 작은 칩. 기존 식당 탭 카테고리(58px 일러스트)보다 작게 한 줄로 둔다.
class _MapChip extends StatelessWidget {
  const _MapChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.svgAsset,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final String? svgAsset;

  @override
  Widget build(BuildContext context) {
    const primary = Color(0xFF4F46E5);
    final fg = selected ? Colors.white : const Color(0xFF374151);
    return Material(
      color: selected ? primary : Colors.white,
      borderRadius: BorderRadius.circular(999),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              (icon != null || svgAsset != null) ? 9 : 12, 0, 12, 0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (svgAsset != null) ...[
                SvgPicture.asset(svgAsset!, width: 18, height: 18),
                const SizedBox(width: 4),
              ] else if (icon != null) ...[
                Icon(icon, size: 15, color: selected ? Colors.white : primary),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
