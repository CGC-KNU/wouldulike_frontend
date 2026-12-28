import 'package:flutter/material.dart';

import 'package:new1/config/screen_ids.dart';
import 'package:new1/favorite_restaurants_screen.dart';
import 'package:new1/featured/featured_campaign_screen.dart';
import 'package:new1/login_screen.dart';
import 'package:new1/mileage/mileage_shop_screen.dart';
import 'package:new1/mileage/my_raffle_entries_screen.dart';
import 'package:new1/mileage/raffle_terms_screen.dart';
import 'package:new1/mileage/raffle_winners_screen.dart';
import 'package:new1/mission/invite_friend.dart';
import 'package:new1/mission/mission_track_screen.dart';
import 'package:new1/profile_setup_screen.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/services/promotion_service.dart';
import 'package:new1/services/survey_service.dart';
import 'package:new1/services/user_service.dart';
import 'package:new1/survey/survey_screen.dart';
import 'package:new1/widgets/referral_code_sheet.dart';
import '../partner/communication_page.dart';
import '../partner/partner_access_controller.dart';
import 'api_client.dart';

/// MainAppScreen 위에서 딥링크 목적 화면을 연다.
class DeepLinkRouter {
  DeepLinkRouter._();

  static Future<void> open(BuildContext context, DeepLinkTarget target) async {
    if (!target.pushesRoute) return;
    if (!context.mounted) return;

    switch (target.screen) {
      case DeepLinkScreen.partnerNotice:
      case DeepLinkScreen.partnerInquiry:
        await _openPartner(context, target);
        return;
      case DeepLinkScreen.featured:
        await _openFeatured(context, target.campaignCode);
        return;
      case DeepLinkScreen.survey:
        await _openSurvey(context, target);
        return;
      case DeepLinkScreen.couponCode:
        await _openCouponCode(context, target);
        return;
      case DeepLinkScreen.mission:
        _push(context, const MissionTrackScreen(entry: 'deeplink'),
            name: ScreenIds.homeMission);
        return;
      case DeepLinkScreen.invite:
        _push(context, const InviteFriendScreen());
        return;
      case DeepLinkScreen.shop:
        _push(context, const MileageShopScreen(), name: ScreenIds.mileageShop);
        return;
      case DeepLinkScreen.raffleEntries:
        _push(context, const MyRaffleEntriesScreen());
        return;
      case DeepLinkScreen.raffleWinners:
        _push(context, const RaffleWinnersScreen());
        return;
      case DeepLinkScreen.raffleTerms:
        _push(context, const RaffleTermsScreen(), name: ScreenIds.raffleTerms);
        return;
      case DeepLinkScreen.favorites:
        _push(context, const FavoriteRestaurantsScreen(),
            name: ScreenIds.storeFavorites);
        return;
      case DeepLinkScreen.profile:
        await _openProfile(context);
        return;
      case DeepLinkScreen.login:
        if (!context.mounted) return;
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        );
        return;
      case DeepLinkScreen.home:
      case DeepLinkScreen.restaurants:
      case DeepLinkScreen.restaurantDetail:
      case DeepLinkScreen.wallet:
      case DeepLinkScreen.my:
        return;
    }
  }

  static Future<void> _openSurvey(
    BuildContext context,
    DeepLinkTarget target,
  ) async {
    var code = target.surveyCode;
    if (code == null || code.isEmpty) {
      code = (await SurveyService.fetchActive())?.code;
    }
    if (code == null || code.isEmpty || !context.mounted) return;
    await SurveyScreen.open(context,
        code: code, entry: target.entry ?? 'deeplink');
  }

  /// 링크·QR 쿠폰 코드. 로그인부터 시키고 바로 받는다(1216 결정: 링크·QR 은 「바로 발급」).
  /// 받는 동안·실패했을 때는 코드가 채워진 「코드 입력」 창이 보인다. 골라 받는 코드면 매장 고르기로 이어진다.
  static Future<void> _openCouponCode(
      BuildContext context, DeepLinkTarget target) async {
    final code = target.couponCode;
    if (code == null || code.isEmpty) return;
    if (!await ApiClient.hasAccessToken()) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('로그인하면 쿠폰을 바로 받을 수 있어요.')));
      final navigator = Navigator.of(context);
      await DeepLinkService.instance.openAfterLogin(
        target,
        () => navigator.push<void>(
          MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    await presentReferralCodeSheet(
      context,
      initialCode: code,
      autoSubmit: true,
      claimSource: target.couponClaimSource,
      linkSource: target.couponLinkSource,
    );
  }

  static Future<void> _openPartner(
      BuildContext context, DeepLinkTarget target) async {
    if (!await ApiClient.hasAccessToken()) {
      if (!context.mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute(
          settings:
              const RouteSettings(arguments: {'redirect': 'session_expired'}),
          builder: (_) => const LoginScreen()));
      if (!context.mounted || !await ApiClient.hasAccessToken()) return;
    }
    final access = PartnerAccessController();
    access.start();
    try {
      final allowed = await access.check();
      if (!context.mounted) return;
      if (!allowed ||
          !access.stores.any((store) => store.id == target.restaurantId)) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('현재 계정에 연결된 매장인지 확인해 주세요.')));
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(
          settings: const RouteSettings(name: 'partner.communication'),
          builder: (_) => PartnerCommunicationPage(
              access: access,
              restaurantId: target.restaurantId!,
              initialTab: target.screen == DeepLinkScreen.partnerNotice
                  ? 'notices'
                  : 'inquiries',
              initialId: target.communicationId)));
    } finally {
      access.dispose();
    }
  }

  static void _push(BuildContext context, Widget screen, {String? name}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: name == null ? null : RouteSettings(name: name),
        builder: (_) => screen,
      ),
    );
  }

  static Future<void> _openFeatured(BuildContext context, String? code) async {
    final campaigns = await PromotionService.fetchCurrentFeatured();
    if (!context.mounted) return;
    FeaturedCampaign? campaign;
    if (code != null && code.isNotEmpty) {
      for (final item in campaigns) {
        if (item.code.toLowerCase() == code.toLowerCase()) {
          campaign = item;
          break;
        }
      }
    }
    campaign ??= campaigns.isEmpty ? null : campaigns.first;
    if (campaign == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('진행 중인 기획전이 없어요.')),
      );
      return;
    }
    _push(context, FeaturedCampaignScreen(campaign: campaign),
        name: ScreenIds.featuredDetail);
  }

  static Future<void> _openProfile(BuildContext context) async {
    try {
      final profile = await UserService.fetchCurrentUserProfile();
      if (!context.mounted) return;
      _push(
        context,
        ProfileSetupScreen(
          initialProfile: profile,
          isRequiredFlow: false,
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('프로필을 불러오지 못했어요.')),
      );
    }
  }
}
