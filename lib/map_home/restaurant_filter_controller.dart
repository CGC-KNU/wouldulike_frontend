import 'package:flutter/foundation.dart';

import '../data/campus_options.dart';
import '../services/affiliate_service.dart';
import '../utils/location_helper.dart';

/// 식당 목록 정렬 기준. 앱이 가진 값(보유 쿠폰·스탬프·좌표)으로만 정의한다.
enum RestaurantSort {
  benefit('받은 혜택 많은 순'),
  stampSoon('스탬프 적립 임박순'),
  distance('가까운 순'),
  name('이름순');

  const RestaurantSort(this.label);

  final String label;
}

/// 지도에 찍을 제휴 식당 한 곳 + 혜택 상태(마커 색·미리보기 카드용).
@immutable
class MapStore {
  const MapStore({
    required this.restaurant,
    required this.usableCoupons,
    required this.stampCurrent,
    required this.stampTarget,
    required this.isFavorite,
    required this.categoryLabel,
  });

  final AffiliateRestaurantSummary restaurant;
  final int usableCoupons;
  final int stampCurrent;
  final int stampTarget;
  final bool isFavorite;
  final String categoryLabel;

  int get id => restaurant.id;
  bool get hasCoupon => usableCoupons > 0;
  bool get isEarningStamp => stampCurrent > 0;

  /// 마커 색을 가르는 상태. 쿠폰이 스탬프보다 먼저다(바로 쓸 수 있는 혜택).
  MapStoreBenefit get benefit {
    if (hasCoupon) return MapStoreBenefit.coupon;
    if (isEarningStamp) return MapStoreBenefit.stamp;
    return MapStoreBenefit.none;
  }

  /// 지도 마커를 다시 그려야 하는지 판단하는 값.
  String get signature =>
      '$id:${restaurant.lat}:${restaurant.lng}:${benefit.name}:$isFavorite';
}

enum MapStoreBenefit { coupon, stamp, none }

/// 지도 홈의 필터 상태. 지도 상단 칩, 시트의 식당 목록, 지도 마커가 같은 값을 본다.
///
/// - 지도 상단: 검색어 · 쿠폰/스탬프/찜 토글 · 카테고리
/// - 시트 목록 머리: 대학가 · 정렬
/// - 식당 목록이 서버에서 받아 거른 결과를 [stores]·[categories]로 다시 내보낸다.
class RestaurantFilterController extends ChangeNotifier {
  RestaurantFilterController({bool favoriteOnly = false})
      : _favoriteOnly = favoriteOnly;

  String _searchQuery = '';
  String _category = 'ALL';
  bool _couponOnly = false;
  bool _stampOnly = false;
  bool _favoriteOnly;
  RestaurantSort _sort = RestaurantSort.benefit;
  String _campus = kCampusFilterAll;
  LatLon? _userLocation;
  List<String> _categories = const ['ALL'];

  /// 식당 목록이 내보내는 지도용 결과(필터 적용 후, 좌표 있는 곳만).
  final ValueNotifier<List<MapStore>> stores = ValueNotifier(const []);

  /// 지도(마커·미리보기 카드)에서 상세를 열어 달라는 요청. 목록이 소비하고 null로 되돌린다.
  final ValueNotifier<int?> detailRequest = ValueNotifier(null);

  /// 사용자가 대학가 드롭다운에서 직접 고른 값. 지도가 그 상권으로 이동한다.
  final ValueNotifier<String?> campusPicked = ValueNotifier(null);

  /// [stores] 가 어떤 검색어로 받은 결과인지. 목록이 서버 응답을 다 반영하고 지도용 결과를
  /// 내보낸 뒤에 채운다 — 지도는 이 값이 방금 검색한 말과 같아질 때 카메라를 맞춘다.
  final ValueNotifier<String?> publishedQuery = ValueNotifier(null);

  String get searchQuery => _searchQuery;
  String get category => _category;
  bool get couponOnly => _couponOnly;
  bool get stampOnly => _stampOnly;
  bool get favoriteOnly => _favoriteOnly;
  RestaurantSort get sort => _sort;
  String get campus => _campus;
  LatLon? get userLocation => _userLocation;
  List<String> get categories => _categories;

  bool get hasBenefitFilter => _couponOnly || _stampOnly;

  /// 위치를 알 때만 '가까운 순'을 고를 수 있다.
  List<RestaurantSort> get availableSorts => [
        for (final s in RestaurantSort.values)
          if (s != RestaurantSort.distance || _userLocation != null) s,
      ];

  set searchQuery(String value) {
    if (value == _searchQuery) return;
    _searchQuery = value;
    notifyListeners();
  }

  set category(String value) {
    if (value == _category) return;
    _category = value;
    notifyListeners();
  }

  set couponOnly(bool value) {
    if (value == _couponOnly) return;
    _couponOnly = value;
    notifyListeners();
  }

  set stampOnly(bool value) {
    if (value == _stampOnly) return;
    _stampOnly = value;
    notifyListeners();
  }

  set favoriteOnly(bool value) {
    if (value == _favoriteOnly) return;
    _favoriteOnly = value;
    notifyListeners();
  }

  set sort(RestaurantSort value) {
    if (value == _sort) return;
    _sort = value;
    notifyListeners();
  }

  set campus(String value) {
    if (value == _campus) return;
    _campus = value;
    notifyListeners();
  }

  /// 드롭다운에서 사용자가 직접 고른 경우. 지도 이동 이벤트를 같이 낸다.
  void pickCampus(String value) {
    campus = value;
    campusPicked.value = value;
  }

  set userLocation(LatLon? value) {
    if (value == _userLocation) return;
    _userLocation = value;
    if (value == null && _sort == RestaurantSort.distance) {
      _sort = RestaurantSort.benefit;
    }
    notifyListeners();
  }

  /// 목록이 받은 데이터로 만든 카테고리 칩 목록.
  void setCategories(List<String> value) {
    if (listEquals(value, _categories)) return;
    _categories = List.unmodifiable(value);
    if (!_categories.contains(_category)) _category = 'ALL';
    notifyListeners();
  }

  /// 지도 마커 결과. 바뀐 게 없으면 알리지 않는다(마커를 다시 그리지 않게).
  void setStores(List<MapStore> value) {
    final current = stores.value;
    if (current.length == value.length) {
      var same = true;
      for (var i = 0; i < value.length; i++) {
        if (current[i].signature != value[i].signature) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    stores.value = List.unmodifiable(value);
  }

  void requestDetail(int restaurantId) {
    // 같은 식당을 연달아 눌러도 다시 열리게 먼저 비운다.
    detailRequest.value = null;
    detailRequest.value = restaurantId;
  }

  @override
  void dispose() {
    stores.dispose();
    detailRequest.dispose();
    campusPicked.dispose();
    publishedQuery.dispose();
    super.dispose();
  }
}

/// 쿠폰·스탬프·찜 칩 판단. 지도 위에 한 묶음으로 놓인 '내 혜택' 칩이라
/// **고른 것 중 하나라도 맞으면 보인다(OR)**. 아무것도 안 고르면 모두 보인다.
/// (예전에는 AND 라 쿠폰을 켠 채 스탬프·찜을 눌러도 결과가 그대로이거나 0건이 됐다.)
///
/// [requireFavorite]: 마이페이지 '찜한 식당'처럼 찜이 고정 조건이면 찜 AND (쿠폰 OR 스탬프).
bool matchesBenefitChips({
  required bool hasCoupon,
  required bool earningStamp,
  required bool isFavorite,
  required bool couponOnly,
  required bool stampOnly,
  required bool favoriteOnly,
  bool requireFavorite = false,
}) {
  final benefitPicked = couponOnly || stampOnly;
  final benefitMatch = (couponOnly && hasCoupon) || (stampOnly && earningStamp);
  if (requireFavorite) {
    if (!isFavorite) return false;
    return !benefitPicked || benefitMatch;
  }
  if (!benefitPicked && !favoriteOnly) return true;
  return benefitMatch || (favoriteOnly && isFavorite);
}
