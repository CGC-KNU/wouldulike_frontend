import 'package:flutter_test/flutter_test.dart';
import 'package:new1/map_home/restaurant_filter_controller.dart';
import 'package:new1/services/affiliate_service.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/utils/location_helper.dart';

AffiliateRestaurantSummary _store(int id, {double? lat, double? lng}) =>
    AffiliateRestaurantSummary(
      id: id,
      name: '가게$id',
      description: '',
      address: '',
      category: '한식',
      zone: '',
      phoneNumber: '',
      url: null,
      imageUrls: const [],
      stampCurrent: 0,
      stampTarget: 0,
      lat: lat,
      lng: lng,
    );

MapStore _mapStore(int id,
        {int coupons = 0, int stamps = 0, bool fav = false}) =>
    MapStore(
      restaurant: _store(id, lat: 35.88, lng: 128.61),
      usableCoupons: coupons,
      stampCurrent: stamps,
      stampTarget: 10,
      isFavorite: fav,
      categoryLabel: '한식',
    );

void main() {
  group('AffiliateRestaurantSummary 좌표', () {
    test('lat·lng 를 숫자·문자열 모두 읽는다', () {
      final a = AffiliateRestaurantSummary.fromJson(
          {'restaurant_id': 1, 'lat': 35.88, 'lng': 128.61});
      final b = AffiliateRestaurantSummary.fromJson(
          {'restaurant_id': 2, 'lat': '35.5', 'lng': '128.5'});
      expect(a.hasCoordinates, isTrue);
      expect(b.lat, 35.5);
      expect(b.lng, 128.5);
    });

    test('좌표가 없거나 0이면 지도에 올리지 않는다', () {
      expect(
          AffiliateRestaurantSummary.fromJson({'restaurant_id': 1})
              .hasCoordinates,
          isFalse);
      expect(
          AffiliateRestaurantSummary.fromJson(
              {'restaurant_id': 1, 'lat': 0, 'lng': 0}).hasCoordinates,
          isFalse);
    });
  });

  group('RestaurantFilterController', () {
    test('같은 값으로 바꾸면 알리지 않는다', () {
      final c = RestaurantFilterController();
      var calls = 0;
      c.addListener(() => calls++);
      c.couponOnly = true;
      c.couponOnly = true;
      c.category = 'ALL';
      expect(calls, 1);
    });

    test('가까운 순은 위치를 알 때만 고를 수 있고, 위치를 잃으면 기본 정렬로 돌아간다', () {
      final c = RestaurantFilterController();
      expect(c.availableSorts, isNot(contains(RestaurantSort.distance)));
      c.userLocation = const LatLon(35.88, 128.61);
      expect(c.availableSorts, contains(RestaurantSort.distance));
      c.sort = RestaurantSort.distance;
      c.userLocation = null;
      expect(c.sort, RestaurantSort.benefit);
    });

    test('목록에 없는 카테고리가 골라져 있으면 전체로 되돌린다', () {
      final c = RestaurantFilterController();
      c.setCategories(const ['ALL', 'KOREAN', 'CHINESE']);
      c.category = 'CHINESE';
      c.setCategories(const ['ALL', 'KOREAN']);
      expect(c.category, 'ALL');
    });

    test('지도 결과가 그대로면 마커를 다시 그리지 않는다', () {
      final c = RestaurantFilterController();
      var calls = 0;
      c.stores.addListener(() => calls++);
      c.setStores([_mapStore(1), _mapStore(2)]);
      c.setStores([_mapStore(1), _mapStore(2)]);
      expect(calls, 1);
      c.setStores([_mapStore(1, coupons: 1), _mapStore(2)]);
      expect(calls, 2);
    });

    test('대학가를 직접 고르면 지도 이동 이벤트를 낸다', () {
      final c = RestaurantFilterController();
      c.pickCampus('영남대');
      expect(c.campus, '영남대');
      expect(c.campusPicked.value, '영남대');
    });

    test('같은 식당 상세 요청을 연달아 보내도 다시 알린다', () {
      final c = RestaurantFilterController();
      var calls = 0;
      c.detailRequest.addListener(() {
        if (c.detailRequest.value != null) calls++;
      });
      c.requestDetail(3);
      c.requestDetail(3);
      expect(calls, 2);
    });
  });

  group('쿠폰·스탬프·찜 칩은 OR', () {
    bool m({
      bool coupon = false,
      bool stamp = false,
      bool fav = false,
      bool c = false,
      bool s = false,
      bool f = false,
      bool lock = false,
    }) =>
        matchesBenefitChips(
          hasCoupon: coupon,
          earningStamp: stamp,
          isFavorite: fav,
          couponOnly: c,
          stampOnly: s,
          favoriteOnly: f,
          requireFavorite: lock,
        );

    test('아무것도 안 고르면 모두 보인다', () {
      expect(m(), isTrue);
    });

    test('쿠폰을 켠 채 스탬프를 켜면 스탬프만 있는 곳도 더해진다', () {
      expect(m(stamp: true, c: true), isFalse);
      expect(m(stamp: true, c: true, s: true), isTrue);
      expect(m(coupon: true, c: true, s: true), isTrue);
      expect(m(c: true, s: true), isFalse);
    });

    test('쿠폰을 켠 채 찜을 켜면 찜한 곳도 더해진다', () {
      expect(m(fav: true, c: true), isFalse);
      expect(m(fav: true, c: true, f: true), isTrue);
      expect(m(coupon: true, c: true, f: true), isTrue);
    });

    test('마이페이지 찜한 식당은 찜 AND (쿠폰 OR 스탬프)', () {
      expect(m(coupon: true, c: true, lock: true), isFalse);
      expect(m(fav: true, lock: true), isTrue);
      expect(m(fav: true, c: true, lock: true), isFalse);
      expect(m(fav: true, stamp: true, c: true, s: true, lock: true), isTrue);
    });
  });

  group('MapStore 마커 상태', () {
    test('쿠폰이 스탬프보다 먼저다', () {
      expect(
          _mapStore(1, coupons: 1, stamps: 3).benefit, MapStoreBenefit.coupon);
      expect(_mapStore(1, stamps: 3).benefit, MapStoreBenefit.stamp);
      expect(_mapStore(1).benefit, MapStoreBenefit.none);
    });
  });

  group('LocationHelper', () {
    test('거리 문구', () {
      expect(LocationHelper.formatDistance(234), '230m');
      expect(LocationHelper.formatDistance(1234), '1.2km');
      expect(LocationHelper.formatDistance(15400), '15km');
    });

    test('경북대 정문~영남대 거리는 약 14km', () {
      final d = LocationHelper.distanceMeters(
        const LatLon(35.8888, 128.6103),
        const LatLon(35.8326, 128.7543),
      );
      expect(d, inInclusiveRange(13000, 15000));
    });

    test('DEV_LOCATION 형식', () {
      expect(LocationHelper.parseLatLon('35.8888,128.6103'),
          const LatLon(35.8888, 128.6103));
      expect(LocationHelper.parseLatLon(' 35.8 , 128.6 '),
          const LatLon(35.8, 128.6));
      expect(LocationHelper.parseLatLon(''), isNull);
      expect(LocationHelper.parseLatLon('경북대'), isNull);
      expect(LocationHelper.parseLatLon('128.6,35.8,1'), isNull);
      expect(LocationHelper.parseLatLon('135.8,128.6'), isNull);
    });

    test('위치가 없으면 프로필 대학가 중심에서 시작한다', () {
      final (start, source) = LocationHelper.fallbackFor('계명대');
      expect(source, LocationSource.campus);
      expect(start.lat, closeTo(35.85, 0.05));
    });
  });

  group('딥링크 → 지도 홈 시트', () {
    test('식당·지갑 딥링크는 모두 가운데 홈 탭으로 간다', () {
      final restaurant =
          resolveWouldUlikeDeepLink(Uri.parse('wouldulike://restaurant'));
      final stamps =
          resolveWouldUlikeDeepLink(Uri.parse('wouldulike://stamps'));
      expect(restaurant?.tabIndex, AppTab.home);
      expect(restaurant?.homeSheetTab, HomeSheetTab.restaurants);
      expect(stamps?.tabIndex, AppTab.home);
      expect(stamps?.homeSheetTab, HomeSheetTab.wallet);
    });

    test('openWallet 은 홈 탭 + 지갑 시트 + 하위 탭을 같이 연다', () async {
      int? opened;
      final sub = DeepLinkService.instance.tabStream.listen((i) => opened = i);
      DeepLinkService.instance.openWallet(walletTab: 1);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(opened, AppTab.home);
      expect(DeepLinkService.instance.pendingHomeSheetTab.value,
          HomeSheetTab.wallet);
      expect(DeepLinkService.instance.pendingWalletTab.value, 1);
      DeepLinkService.instance.pendingHomeSheetTab.value = null;
      DeepLinkService.instance.pendingWalletTab.value = null;
    });
  });
}
