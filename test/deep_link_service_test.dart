import 'package:flutter_test/flutter_test.dart';
import 'package:new1/services/deep_link_service.dart';

void main() {
  test('브릿지 type=restaurants 는 식당 탭만 연다', () {
    final target = resolveWouldUlikeDeepLink(
      Uri.parse(
        'https://cgc-knu.github.io/wouldulike_deeplink/?type=restaurants',
      ),
    );
    expect(target?.tabIndex, AppTab.home);
    expect(target?.homeSheetTab, HomeSheetTab.restaurants);
    expect(target?.screen, DeepLinkScreen.restaurants);
    expect(target?.restaurantId, isNull);
  });

  test('ID 없는 wouldulike://restaurant 는 식당 탭만 연다', () {
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://restaurant'))?.tabIndex,
      1,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike:///restaurant'))
          ?.tabIndex,
      1,
    );
  });

  test('특정 식당은 상세 id를 남긴다', () {
    final target = resolveWouldUlikeDeepLink(
      Uri.parse(
        'https://cgc-knu.github.io/wouldulike_deeplink/?type=restaurant&id=56',
      ),
    );
    expect(target?.tabIndex, 1);
    expect(target?.screen, DeepLinkScreen.restaurantDetail);
    expect(target?.restaurantId, 56);
  });

  test('쿠폰함 브릿지', () {
    final target = resolveWouldUlikeDeepLink(
      Uri.parse('https://cgc-knu.github.io/wouldulike_deeplink/?type=coupons'),
    );
    expect(target?.tabIndex, AppTab.home);
    expect(target?.homeSheetTab, HomeSheetTab.wallet);
    expect(target?.walletTabIndex, 0);
  });

  test('지갑 하위 탭과 상점', () {
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://stamps'))
          ?.walletTabIndex,
      1,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://mileage'))
          ?.walletTabIndex,
      2,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://wallet/shop'))?.screen,
      DeepLinkScreen.shop,
    );
  });

  test('앱 안 화면 딥링크', () {
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://my'))?.screen,
      DeepLinkScreen.my,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://featured/spring'))
          ?.campaignCode,
      'spring',
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://mission'))?.screen,
      DeepLinkScreen.mission,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://invite'))?.screen,
      DeepLinkScreen.invite,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://raffle/winners'))
          ?.screen,
      DeepLinkScreen.raffleWinners,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://favorites'))?.screen,
      DeepLinkScreen.favorites,
    );
    expect(
      resolveWouldUlikeDeepLink(Uri.parse('wouldulike://profile'))?.screen,
      DeepLinkScreen.profile,
    );
    expect(
      resolveWouldUlikeDeepLink(
        Uri.parse(
          'https://cgc-knu.github.io/wouldulike_deeplink/?type=login',
        ),
      )?.screen,
      DeepLinkScreen.login,
    );
  });

  test('쿠폰 코드 링크는 코드(대문자)를 채울 입력 창을 연다', () {
    final viaBridge = resolveWouldUlikeDeepLink(Uri.parse(
      'https://cgc-knu.github.io/wouldulike_deeplink/?type=code&id=ig1216a&src=ig_story',
    ));
    expect(viaBridge?.screen, DeepLinkScreen.couponCode);
    expect(viaBridge?.couponCode, 'IG1216A');
    expect(viaBridge?.pushesRoute, isTrue);

    final direct = resolveWouldUlikeDeepLink(
        Uri.parse('wouldulike://code/IG1216A?src=code_qr'));
    expect(direct?.screen, DeepLinkScreen.couponCode);
    expect(direct?.couponCode, 'IG1216A');
    // 지갑을 미리 열지 않는다 — 받은 뒤 발급 창의 「쿠폰함」 버튼으로 간다.
    expect(direct?.homeSheetTab, isNull);
    expect(
        resolveDeepLinkSource(
            Uri.parse('wouldulike://code/IG1216A?src=code_qr')),
        'code_qr');
  });

  test('쿠폰 코드 링크: 코드가 없거나 이상하면 무시한다', () {
    expect(resolveWouldUlikeDeepLink(Uri.parse('wouldulike://code')), isNull);
    expect(resolveWouldUlikeDeepLink(Uri.parse('wouldulike://code/A%2Fb')),
        isNull);
    expect(
      resolveWouldUlikeDeepLink(Uri.parse(
          'https://cgc-knu.github.io/wouldulike_deeplink/?type=code')),
      isNull,
    );
  });

  test('쿠폰 코드 링크는 매장 방문 적립 출처로 보지 않는다', () {
    expect(qrVisitServerSource('code_qr'), isNull);
    expect(qrVisitServerSource('ig_story'), isNull);
  });
}
