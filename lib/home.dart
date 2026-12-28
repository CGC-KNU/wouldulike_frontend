import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:new1/coupon/visit_feedback_sheet.dart';
import 'package:new1/widgets/wouldulike_wordmark.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:new1/utils/location_helper.dart';
import 'package:new1/utils/distance_calculator.dart';
import 'package:new1/config/analytics_events.dart';
import 'package:new1/config/screen_ids.dart';
import 'package:new1/services/remote_text_service.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/utils/impression_tracker.dart';
import 'package:new1/widgets/my_benefit_summary_card.dart';
import 'affiliate_benefits_screen.dart';
import 'coupon_list_screen.dart';
import 'featured/featured_banner_analytics.dart';
import 'featured/featured_campaign_screen.dart';
import 'mission/mission_track_screen.dart';
import 'mission/invite_friend.dart';
import 'mission/promo_block.dart';
import 'mission/welcome_missions.dart';
import 'coupon/redeem_pin_dialog.dart';
import 'coupon/limited_coupon_offer_flow.dart';
import 'services/affiliate_service.dart';
import 'services/coupon_service.dart';
import 'services/favorites_service.dart';
import 'services/api_client.dart';
import 'services/mission_service.dart';
import 'services/popup_service.dart';
import 'services/promotion_service.dart';
import 'services/trend_service.dart';
import 'services/user_service.dart';
import 'services/deep_link_service.dart';
import 'partner/widgets/partner_mode_toggle.dart';
import 'services/survey_service.dart';
import 'survey/survey_screen.dart';
import 'benefit_hub/benefit_hub_sections.dart';
import 'benefit_hub/benefit_hub_source.dart';
import 'benefit_hub/benefit_saves.dart';
import 'benefit_hub/benefit_sheets.dart';
import 'benefit_hub/benefit_widgets.dart';
import 'benefit_hub/damoa_widgets.dart';
import 'benefit_hub/hub_benefit.dart';
import 'data/college_options.dart';

bool _isValidHttpImageUrl(String? value) {
  if (value == null) return false;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  final hasHttpScheme = uri.scheme == 'http' || uri.scheme == 'https';
  return hasHttpScheme && uri.host.isNotEmpty;
}

// URL 열기 도구
class UrlLauncherUtil {
  static Future<void> launchURL(String urlString) async {
    final Uri url = Uri.parse(urlString);
    if (DeepLinkService.instance.tryHandle(url)) return;

    try {
      if (await canLaunchUrl(url)) {
        final bool launched = await launchUrl(
          url,
          mode: LaunchMode.platformDefault,
          webViewConfiguration: const WebViewConfiguration(
            enableJavaScript: true,
            enableDomStorage: true,
          ),
        );

        if (!launched) {
          throw 'URL 실행 실패: $urlString';
        }
      } else {
        throw 'URL 실행 불가: $urlString';
      }
    } catch (e) {
      print('URL 실행 중 에러: $e');
      rethrow;
    }
  }
}

/// 하단 '이벤트' 탭. 예전 홈에서 로고·쿠폰 버튼·「현재 진행 중인 우주라이크 혜택」(식당 카드)을
/// 뺐다 — 식당과 쿠폰함은 가운데 지도 홈이 맡는다. 프로모·미션·기획전·가로배너는 그대로다.
class HomeContent extends StatefulWidget {
  const HomeContent({super.key, this.onEnterPartner});

  final VoidCallback? onEnterPartner;
  @override
  _HomeContentState createState() => _HomeContentState();
}

class _HomeContentState extends State<HomeContent> {
  static const String _kWelcomeCouponDismissedKey =
      'welcome_coupon_dialog_dismissed';
  static const String _kPopupDismissedPrefix = 'home_popup_dismissed';
  static const String _kInviteBannerDismissedKey = 'invite_banner_dismissed';
  static const String _kFavoriteRestaurantIdsKey =
      'affiliate_favorite_restaurant_ids';
  static const List<String> _kWelcomeCouponKeywords = <String>[
    '신규가입',
    '회원가입',
    '가입축하',
    '환영',
    'welcome',
    'new member',
    '가입 축하',
  ];
  static const String _defaultPromotionTitle = '우주라이크 사용 가이드';
  late SharedPreferences prefs;
  List<TrendItem> _trends = [];
  final PageController _bannerController = PageController();
  List<AffiliateRestaurantSummary> _affiliateRestaurants = [];
  bool _isAffiliateLoading = false;
  String? _affiliateError;
  List<UserCoupon> _affiliateCoupons = [];
  List<UserCoupon> _homeCouponShowcase = const [];
  Map<int, StampStatus> _affiliateStampStatuses = {};
  bool _affiliateRequiresLogin = false;
  String _affiliateSource = 'all';
  Future<void>? _affiliateUserDataFuture;
  bool get _hasAffiliateContent =>
      _isAffiliateLoading ||
      _affiliateError != null ||
      _affiliateRestaurants.isNotEmpty;
  int _currentBannerIndex = 0;
  bool _isTrendLoading = false;
  bool _isCheckingWelcomeCoupon = false;
  bool _welcomeDialogVisible = false;
  bool _welcomePromptScheduled = false;
  bool _popupDialogVisible = false;
  bool _popupPromptScheduled = false;
  bool _suppressWelcomeCoupon = false;
  bool _inviteBannerDismissed = false;
  bool _isOpeningAffiliateDetail = false;
  String? _processingHomeCouponCode;
  Set<int> _favoriteRestaurantIds = <int>{};
  Timer? _bannerAutoScrollTimer;
  /// 자동 넘김 간격. 원격 설정 banner_autoplay_seconds (0이면 끔, 기본 5초).
  Duration get _bannerAutoScrollDuration =>
      Duration(seconds: RemoteText.intValue('banner_autoplay_seconds').clamp(0, 60));
  List<FeaturedCampaign> _featuredCampaigns = const [];
  MissionTrack? _missionTrack;

  /// 미션 배너 카운트다운용 서버 시각 보정값. 기기 시간을 그대로 쓰지 않는다.
  Duration _missionServerOffset = Duration.zero;
  int _featuredBannerIndex = 0;
  final PageController _featuredBannerController = PageController();

  // ===== 다모아(원격 설정 benefit_tab_enabled 가 켜졌을 때만) =====
  // 학사 일정 · 미션 띠 → 추천 → 우리 매장 → 내 단과대 → 기획전 · 배너 → 카테고리(목업 다모아_최종_1224).
  final bool _benefitTab = BenefitTab.enabled;
  BenefitHubFeed _benefitFeed = BenefitHubFeed.empty;
  bool _benefitLoading = false;
  String? _benefitCampus;
  String? _benefitCollege;

  /// 「우리 매장 쿠폰」 칸과 학생회 제휴 ↔ 우리 매장 맞추기용 전체 매장 목록. [_affiliateRestaurants] 는
  /// 로그인 사용자면 「적립 중」 매장만 올 수 있어 따로 받는다.
  List<AffiliateRestaurantSummary> _benefitPartners = const [];
  bool _benefitPartnersLoading = false;

  /// 배너류(프로모션/기획전/팝업)가 각자 대학가 필터링에 쓸 사용자 campus.
  /// 여러 곳에서 동시에 필요해 한 번만 조회해 공유한다.
  Future<String?>? _userCampusFuture;

  Future<String?> _resolveUserCampus() {
    return _userCampusFuture ??= UserService.fetchCurrentUserProfile().then((profile) {
      // 못 받은 결과를 붙들고 있으면 앱을 껐다 켤 때까지 학교를 모른다 — 다음에 다시 묻게 비운다.
      if (profile == null) _userCampusFuture = null;
      return profile?['campus']?.toString();
    });
  }

  @override
  void initState() {
    super.initState();
    _initializePrefs();
    _loadTrends();
    _loadFeaturedCampaign();
    _loadMissionTrack();
    _loadActiveSurvey();
    SurveyService.changes.addListener(_onSurveyChanged);
    _startBannerAutoScroll();
    if (_benefitTab) {
      // 내 쿠폰은 예전 이벤트 탭이 쓰던 길로 받는다.
      _loadAffiliateRestaurants();
      _loadBenefitPartners();
      _loadBenefitHub(askCollege: true);
    }
  }

  /// 허브(최대 30초)를 기다리지 않고 우리 매장부터 보이게 따로 받는다.
  Future<void> _loadBenefitPartners() async {
    if (mounted) setState(() => _benefitPartnersLoading = true);
    var list = const <AffiliateRestaurantSummary>[];
    try {
      list = List.of(await AffiliateService.fetchRestaurants())
        ..shuffle(math.Random());
    } catch (e) {
      debugPrint('[Damoa] stores load failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _benefitPartnersLoading = false;
      if (list.isNotEmpty) _benefitPartners = list;
    });
  }

  /// 늦게 온 목록이 그 뒤에 새로 부른 것(학교 바꿈 · 다시 시도)을 덮지 않게 센다.
  int _benefitLoadSeq = 0;

  Future<void> _loadBenefitHub({bool askCollege = false}) async {
    final seq = ++_benefitLoadSeq;
    if (mounted) setState(() => _benefitLoading = true);
    // 지난번 학교를 알면 프로필을 기다리지 않는다. 서버가 느리거나 끊겨도 내 학교의 저장 목록이 나온다.
    final known = await BenefitProfile.lastCampus();
    final profileCampus = _resolveUserCampus();
    final campus = known ?? await profileCampus;
    if (known == null) {
      if (campus != null) await BenefitProfile.setLastCampus(campus);
    } else {
      unawaited(profileCampus.then((now) async {
        if (now == null || now == known) return;
        await BenefitProfile.setLastCampus(now);
        // 학교가 바뀌었다 — 새 학교로 다시 받는다.
        if (mounted && seq == _benefitLoadSeq) _loadBenefitHub(askCollege: askCollege);
      }));
    }
    final college = campus == null ? null : await BenefitProfile.college(campus);
    if (!mounted || seq != _benefitLoadSeq) return;
    setState(() {
      _benefitCampus = campus;
      _benefitCollege = college;
    });
    final feed = await BenefitHubSource.instance.load(
      campus: campus,
      onUpdate: (late) {
        if (!mounted || seq != _benefitLoadSeq) return;
        setState(() => _benefitFeed = late);
        BenefitSaves.instance.refreshFrom(late);
      },
    );
    if (!mounted || seq != _benefitLoadSeq) return;
    setState(() {
      _benefitLoading = false;
      _benefitFeed = feed;
    });
    // 찜한 혜택이 새 목록에 있으면 저장본을 새 내용으로(문구 · 마감 수정 반영).
    BenefitSaves.instance.refreshFrom(_benefitFeed);
    if (!askCollege || campus == null || _benefitCollege != null) return;
    if (_collegesOf(campus).isEmpty) return;
    if (await BenefitProfile.wasAsked()) return;
    // 처음 한 번만 묻는다. 팝업 · 쿠폰 창이 떠 있으면 이번엔 넘기고 다음에 묻는다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      _pickBenefitCollege(firstVisit: true);
    });
  }

  void _retryBenefitHub() {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitRetry);
    // 실패 칸 대신 회색 자리를 보인다.
    setState(() => _benefitFeed = BenefitHubFeed.empty);
    _loadBenefitHub();
  }

  /// 학교 단과대 전체. 허브는 제휴가 있는 곳만 보내서 앱이 가진 목록을 쓴다.
  List<String> _collegesOf(String campus) =>
      kCollegeOptions[campus] ?? _benefitFeed.colleges[campus] ?? const [];

  Future<void> _pickBenefitCollege({bool firstVisit = false}) async {
    final campus = _benefitCampus;
    if (campus == null) {
      _showHomeSnack('MY 에서 학교를 먼저 골라 주세요');
      return;
    }
    final colleges = _collegesOf(campus);
    final now = DateTime.now();
    final picked = await CollegePickerSheet.show(
      context,
      CollegePickerSheet(
        campus: campus,
        colleges: colleges,
        counts: {
          for (final c in colleges) c: _benefitFeed.councilCount(campus, c, now),
        },
        current: _benefitCollege,
        firstVisit: firstVisit,
      ),
    );
    await BenefitProfile.markAsked();
    if (picked == null || !mounted) return;
    await BenefitProfile.setCollege(campus, picked);
    if (!mounted) return;
    setState(() => _benefitCollege = picked);
    _showHomeSnack(_benefitFeed.councilCount(campus, picked, now) > 0
        ? '$picked 제휴를 위에서 보여 드릴게요'
        : '저장했어요. $picked 제휴가 올라오면 위에서 보여 드릴게요');
  }

  /// 이 매장에서 지금 쓸 수 있는 내 쿠폰, 곧 끝나는 것부터.
  List<UserCoupon> _usableCoupons(int restaurantId) {
    final now = DateTime.now();
    return _shuffleCouponsForHome([
      for (final c in _couponsForAffiliate(restaurantId))
        if (c.expiresAt == null || !c.expiresAt!.isBefore(now)) c,
    ]);
  }

  DamoaStore _damoaStore(AffiliateRestaurantSummary r) {
    final benefit = _usableCoupons(r.id).firstOrNull?.benefit;
    final hasCoupon = _usableCoupons(r.id).isNotEmpty;
    final desc = r.description.trim(), category = r.category.trim();
    return DamoaStore(
      id: r.id,
      name: r.name,
      imageUrl: r.imageUrls.where(_isValidHttpImageUrl).firstOrNull,
      description: desc.isNotEmpty ? desc : (category.isEmpty ? null : category),
      couponTitle: hasCoupon ? (benefit?.resolvedTitle ?? '우주라이크 쿠폰') : null,
      couponCond: benefit?.notesText ?? benefit?.subtitle,
    );
  }

  AffiliateRestaurantSummary? _benefitPartner(int id) =>
      _benefitPartners.where((r) => r.id == id).firstOrNull;

  DamoaStores _damoaStores() {
    final mine = [
      for (final r in _benefitPartners)
        if (_benefitCampus == null || r.campus == _benefitCampus) r,
    ];
    final cards = [for (final r in mine) _damoaStore(r)];
    return DamoaStores(
      // 쓸 쿠폰이 있는 매장이 앞
      shown: [
        ...cards.where((s) => s.couponTitle != null),
        ...cards.where((s) => s.couponTitle == null),
      ],
      loading: _benefitPartnersLoading,
      couponCount: mine.fold(0, (n, r) => n + _usableCoupons(r.id).length),
      byId: (id) => switch (_benefitPartner(id)) { final r? => _damoaStore(r), null => null },
      onOpen: (id, {benefitId}) {
        final r = _benefitPartner(id);
        if (r != null) {
          _openAffiliateRestaurantDetail(r, source: 'damoa', benefitId: benefitId);
        }
      },
      onOpenAll: DeepLinkService.instance.openRestaurants,
    );
  }

  /// 기획전 · 가로배너 · 친구 초대. 차례는 이벤트 탭과 같은 원격 설정(home_block_order).
  Widget? _damoaPromo(double width) {
    final blocks = [
      for (final block
          in RemoteText.resolveBlockOrder(RemoteText.string('home_block_order')))
        if (block == 'mission')
          (_welcomeMission == null ? _buildMissionBanner() : const SizedBox.shrink())
        else
          _buildHomeBlock(block, width),
    ].where((w) => w is! SizedBox).toList();
    if (blocks.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: blocks),
    );
  }

  Widget _buildDamoaBody(double padding, double width) {
    final now = DateTime.now();
    final band = _benefitFeed.academicBand(_benefitCampus, now);
    final calendar = _benefitFeed.academicFor(_benefitCampus, now);
    final welcome = _welcomeMission;
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(padding, 4, padding, 0),
          sliver: SliverToBoxAdapter(
            child: Column(children: [
              if (band != null)
                DamoaAcademicBand(
                  event: band,
                  now: now,
                  onTap: calendar == null
                      ? null
                      : () => AcademicCalendarSheet.show(
                          context, AcademicCalendarSheet(calendar: calendar, now: now)),
                ),
              if (welcome != null)
                DamoaBand(
                  pill: welcome.rewardReady ? '완료' : '${welcome.remainingCount}개 남음',
                  title: welcome.rewardReady ? '선물이 도착했어요' : '미션 깨고 쿠폰 받아가세요',
                  onTap: () => _openMissionScreen('welcome', welcome.remainingCount),
                ),
            ]),
          ),
        ),
        BenefitHubSections(
          feed: _benefitFeed,
          campus: _benefitCampus,
          college: _benefitCollege,
          stores: _damoaStores(),
          promo: _damoaPromo(width),
          sidePadding: padding,
          loading: _benefitLoading,
          onRetry: _retryBenefitHub,
        ),
        // 하단 바와 겹치지 않도록
        const SliverToBoxAdapter(child: SizedBox(height: 140)),
      ],
    );
  }

  /// 지금 열린 설문. 홈 세로배너(기획전 캐러셀)의 설문 배너는 참여 전일 때만 보인다.
  /// 기획전 API 는 로그인 없이 캐시로 내려와 서버가 「답한 사람」을 모르므로 앱이 가린다.
  ActiveSurvey? _activeSurvey;

  Future<void> _loadActiveSurvey() async {
    final survey = await SurveyService.fetchActive();
    if (mounted) setState(() => _activeSurvey = survey);
  }

  void _onSurveyChanged() {
    _loadActiveSurvey();
    _loadMissionTrack(); // 프로모 블록은 서버가 참여 전인 사람에게만 내려준다
  }

  Future<void> _openSurvey(String code, String entry) =>
      SurveyScreen.open(context, code: code, entry: entry);

  /// 홈 미션 배너용. 미션 트랙 화면과 같은 응답을 쓰고 별도 호출을 만들지 않는다 (스펙 7.3).
  Future<void> _loadMissionTrack() async {
    try {
      final track = await MissionService.fetchTrack();
      if (!mounted) return;
      // 응답은 그대로 보관한다. 배너·프로모 블록이 각자 노출 여부를 판단한다.
      setState(() {
        _missionTrack = track;
        final serverTime = track?.serverTime;
        _missionServerOffset = serverTime != null
            ? serverTime.difference(DateTime.now())
            : Duration.zero;
      });
    } catch (e) {
      debugPrint('Failed to load mission track: $e');
    }
  }

  Future<void> _loadFeaturedCampaign() async {
    try {
      final campus = await _resolveUserCampus();
      if (!mounted) return;
      final campaigns = await PromotionService.fetchCurrentFeatured(
        campus: campus,
      );
      if (!mounted) return;
      setState(() {
        _featuredCampaigns = campaigns;
        _featuredBannerIndex = 0;
      });
      if (_featuredBannerController.hasClients) {
        _featuredBannerController.jumpToPage(0);
      }
    } catch (e) {
      // 진행 중 기획전 확인 실패 시 섹션만 숨긴다 (스펙 7.4).
      debugPrint('Failed to load featured campaign: $e');
      if (!mounted) return;
      setState(() => _featuredCampaigns = const []);
    }
  }

  Future<void> _initializePrefs() async {
    prefs = await SharedPreferences.getInstance();
    _suppressWelcomeCoupon =
        prefs.getBool(_kWelcomeCouponDismissedKey) ?? false;
    _inviteBannerDismissed =
        prefs.getBool(_kInviteBannerDismissedKey) ?? false;
    final rawFavoriteIds = await FavoritesService.loadIds();
    _favoriteRestaurantIds = rawFavoriteIds;
    _scheduleHomePopupCheck();
    if (!_suppressWelcomeCoupon) {
      await _checkWelcomeCouponStatus();
    }
  }

  bool _isFavoriteRestaurant(int restaurantId) {
    return _favoriteRestaurantIds.contains(restaurantId);
  }

  Future<void> _setFavoriteRestaurant(int restaurantId, bool isFavorite) async {
    final next = Set<int>.from(_favoriteRestaurantIds);
    if (isFavorite) {
      next.add(restaurantId);
    } else {
      next.remove(restaurantId);
    }
    _favoriteRestaurantIds = next;
    await FavoritesService.setFavorite(restaurantId, isFavorite);
    String restaurantName = '';
    for (final r in _affiliateRestaurants) {
      if (r.id == restaurantId) {
        restaurantName = r.name;
        break;
      }
    }
    AnalyticsLogger.logEvent(
      AnalyticsEvents.restaurantFavoriteToggle,
      parameters: {
        AnalyticsEvents.paramRestaurantId: restaurantId,
        AnalyticsEvents.paramRestaurantName: restaurantName,
        AnalyticsEvents.paramAction: isFavorite ? 'add' : 'remove',
      },
    );
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleHomePopupCheck() {
    if (_popupPromptScheduled) return;
    _popupPromptScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _popupPromptScheduled = false;
      await _checkAndShowHomePopup();
    });
  }

  Future<void> _checkAndShowHomePopup() async {
    if (!mounted || _popupDialogVisible) return;
    try {
      final campus = await _resolveUserCampus();
      if (!mounted || _popupDialogVisible) return;
      final popups = await PopupService.fetchVisiblePopups(campus: campus);
      if (!mounted || popups.isEmpty) return;
      final candidates = popups
          .where((item) => !_isPopupDismissedToday(item.id))
          .toList(growable: false);
      if (!mounted || candidates.isEmpty) return;
      final preloadedImages = await _preloadPopupImages(candidates);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await _showHomePopupDialog(candidates, preloadedImages);
    } catch (_) {
      // Ignore popup failures; main content should remain unaffected.
    }
  }

  Future<Map<int, Uint8List?>> _preloadPopupImages(
    List<HomePopupItem> popups,
  ) async {
    final Map<int, Uint8List?> results = <int, Uint8List?>{};
    await Future.wait(
      popups.map((popup) async {
        results[popup.id] = await _fetchPopupImageBytes(popup.imageUrl);
      }),
    );
    return results;
  }

  Future<Uint8List?> _fetchPopupImageBytes(String imageUrl) async {
    final uri = Uri.tryParse(imageUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return null;
    }
    try {
      final response = await http.get(uri);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  bool _isPopupDismissedToday(int popupId) {
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final key = '$_kPopupDismissedPrefix:$popupId:$today';
    return prefs.getBool(key) ?? false;
  }

  Future<void> _markPopupDismissedToday(int popupId) async {
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final key = '$_kPopupDismissedPrefix:$popupId:$today';
    await prefs.setBool(key, true);
  }

  Future<void> _showHomePopupDialog(
    List<HomePopupItem> popups,
    Map<int, Uint8List?> preloadedImages,
  ) async {
    if (!mounted || _popupDialogVisible) return;
    _popupDialogVisible = true;
    await showGeneralDialog<void>(
      context: context,
      barrierLabel: 'popup',
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.62),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Material(
              color: Colors.transparent,
              child: _HomePopupCarouselDialog(
                popups: popups,
                preloadedImages: preloadedImages,
                onTapPopup: (popup) async {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                  if (popup.hasLink) await _launchURL(popup.instagramUrl);
                },
                onDismissToday: (popup) async {
                  await _markPopupDismissedToday(popup.id);
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
                onClose: () {
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                },
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curve =
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curve,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curve),
            child: child,
          ),
        );
      },
    );
    _popupDialogVisible = false;
  }

  Future<void> _loadTrends() async {
    if (_isTrendLoading) return;
    if (!mounted) return;
    setState(() {
      _isTrendLoading = true;
    });
    try {
      // 로그인 상태면 사용자의 대학가를 실어 보낸다 — 이 API는 비로그인도
      // 열려 있어 서버가 request.user로 대학가를 알 수 없다.
      final campus = await _resolveUserCampus();
      if (!mounted) return;
      final items = await TrendService.fetchTrends(campus: campus);
      if (!mounted) return;
      setState(() {
        _trends = items;
        _currentBannerIndex = 0;
      });
      if (_bannerController.hasClients && items.isNotEmpty) {
        _bannerController.jumpToPage(0);
      }
    } catch (e, stackTrace) {
      debugPrint('Failed to load promotion banners: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('프로모션 배너를 불러오지 못했어요.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isTrendLoading = false;
        });
      }
    }
  }

  Future<void> _loadAffiliateRestaurants() async {
    if (_isAffiliateLoading) return;
    if (!mounted) return;
    setState(() {
      _isAffiliateLoading = true;
      _affiliateError = null;
    });
    try {
      List<AffiliateRestaurantSummary> restaurants;
      String source = 'all';
      bool requiresLogin = false;
      try {
        final response = await AffiliateService.fetchActiveRestaurants();
        restaurants = response.restaurants;
        source = response.source;
      } on ApiAuthException {
        // 로그인 전에는 active API를 사용할 수 없어 전체 목록으로 폴백한다.
        restaurants = await AffiliateService.fetchRestaurants();
        source = 'all';
        requiresLogin = true;
      }
      if (!mounted) return;
      setState(() {
        final shuffled = List<AffiliateRestaurantSummary>.from(restaurants);
        shuffled.shuffle(math.Random());
        _affiliateRestaurants = shuffled;
        _affiliateSource = source;
        _affiliateRequiresLogin = requiresLogin;
        if (requiresLogin) {
          _affiliateCoupons = const <UserCoupon>[];
          _affiliateStampStatuses = const <int, StampStatus>{};
        }
      });
      if (!requiresLogin) {
        await _loadAffiliateProgressData();
      }
    } on ApiNetworkException catch (e) {
      debugPrint('Failed to load affiliate restaurants: $e');
      if (!mounted) return;
      setState(() {
        _affiliateError = '제휴 식당을 불러오지 못했어요. 네트워크 상태를 확인해주세요.';
      });
    } on ApiHttpException catch (e) {
      debugPrint('HTTP error while loading affiliate restaurants: $e');
      if (!mounted) return;
      setState(() {
        _affiliateError = '제휴 식당을 불러오지 못했어요. (HTTP ${e.statusCode})';
      });
    } catch (e, stackTrace) {
      debugPrint('Unexpected error while loading affiliate restaurants: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _affiliateError = '제휴 식당을 불러오지 못했어요. 잠시 후 다시 시도해주세요.';
      });
    } finally {
      if (!mounted) return;
      setState(() {
        _isAffiliateLoading = false;
      });
    }
  }

  Future<void> _loadAffiliateProgressData() async {
    try {
      final results = await Future.wait<dynamic>([
        CouponService.fetchMyCoupons(status: CouponStatus.issued),
        CouponService.fetchAllStampStatuses(),
      ]);
      if (!mounted) return;
      final coupons = results[0] as List<UserCoupon>;
      final stampCollection = results[1] as StampStatusCollection;
      final showcaseCoupons = _shuffleCouponsForHome(coupons);
      setState(() {
        _affiliateCoupons = coupons;
        _homeCouponShowcase = showcaseCoupons;
        _affiliateStampStatuses = stampCollection.statuses;
        _affiliateRequiresLogin = false;
      });
    } on ApiAuthException {
      if (!mounted) return;
      setState(() {
        _affiliateRequiresLogin = true;
        _affiliateCoupons = const <UserCoupon>[];
        _homeCouponShowcase = const <UserCoupon>[];
        _affiliateStampStatuses = const <int, StampStatus>{};
      });
    } on ApiNetworkException catch (e) {
      // 홈 화면에서는 제휴 진행 데이터(쿠폰/스탬프) 로딩 실패가 치명적이지 않으므로
      // 스택 트레이스는 출력하지 않고 조용히 무시한다.
      debugPrint('Failed to load affiliate progress data (network): $e');
    } on ApiHttpException catch (e) {
      debugPrint(
          'Failed to load affiliate progress data (http ${e.statusCode})');
    } on TimeoutException catch (e) {
      debugPrint('Failed to load affiliate progress data (timeout): $e');
    } catch (e) {
      debugPrint('Failed to load affiliate progress data: $e');
      // 디버그 환경에서도 과도한 스택 트레이스 출력은 사용자 혼란을 유발할 수 있어
      // 여기서는 출력하지 않는다.
    }
  }

  List<UserCoupon> _shuffleCouponsForHome(List<UserCoupon> coupons) {
    final issued = coupons
        .where((coupon) => coupon.status == CouponStatus.issued)
        .toList();
    // 만료일이 가까운 쿠폰을 앞에 배치하여 사용을 유도
    issued.sort((a, b) {
      final aExpiry = a.expiresAt;
      final bExpiry = b.expiresAt;
      if (aExpiry == null && bExpiry == null) return 0;
      if (aExpiry == null) return 1; // 만료일 없는 쿠폰은 뒤로
      if (bExpiry == null) return -1;
      return aExpiry.compareTo(bExpiry); // 만료일 가까운 순
    });
    return issued;
  }

  Future<void> _ensureAffiliateUserData() async {
    if (_affiliateRequiresLogin) return;
    if (_affiliateCoupons.isNotEmpty) return;
    final existing = _affiliateUserDataFuture;
    if (existing != null) {
      try {
        await existing;
      } catch (_) {}
      return;
    }
    final future = _loadAffiliateCoupons();
    _affiliateUserDataFuture = future;
    try {
      await future;
    } finally {
      if (identical(_affiliateUserDataFuture, future)) {
        _affiliateUserDataFuture = null;
      }
    }
  }

  Future<void> _loadAffiliateCoupons() async {
    try {
      final coupons =
          await CouponService.fetchMyCoupons(status: CouponStatus.issued);
      if (!mounted) return;
      setState(() {
        _affiliateCoupons = coupons;
        _homeCouponShowcase = _shuffleCouponsForHome(coupons);
        _affiliateRequiresLogin = false;
      });
    } on ApiAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _affiliateRequiresLogin = true;
        _affiliateCoupons = const <UserCoupon>[];
        _homeCouponShowcase = const <UserCoupon>[];
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } on ApiNetworkException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('네트워크 연결을 확인해주세요. (${e.cause})')),
      );
    } on ApiHttpException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('쿠폰 정보를 불러오지 못했어요. (HTTP ${e.statusCode})')),
      );
    } catch (e) {
      debugPrint('Failed to load affiliate coupons: $e');
    }
  }

  List<UserCoupon> _couponsForAffiliate(int restaurantId) {
    if (_affiliateCoupons.isEmpty) return const <UserCoupon>[];
    return _affiliateCoupons
        .where((coupon) => coupon.restaurantId == restaurantId)
        .toList();
  }

  int _issuedCouponCountForAffiliate(int restaurantId) {
    if (_affiliateCoupons.isEmpty) return 0;
    final now = DateTime.now();
    return _affiliateCoupons.where((coupon) {
      if (coupon.restaurantId != restaurantId) return false;
      if (coupon.status != CouponStatus.issued) return false;
      final expiresAt = coupon.expiresAt;
      return expiresAt == null || !expiresAt.isBefore(now);
    }).length;
  }

  StampStatus _resolvedStampStatusForAffiliate(
      AffiliateRestaurantSummary restaurant) {
    final fromServer = _affiliateStampStatuses[restaurant.id];
    if (fromServer != null) return fromServer;
    return StampStatus(
      current: restaurant.stampCurrent,
      target: restaurant.stampTarget,
    );
  }

  bool _isAffiliateInProgress(AffiliateRestaurantSummary restaurant) {
    final issuedCoupons = _issuedCouponCountForAffiliate(restaurant.id);
    final stampStatus = _resolvedStampStatusForAffiliate(restaurant);
    return issuedCoupons > 0 ||
        (!_affiliateRequiresLogin && stampStatus.current > 0);
  }

  String _buildHomeStampLabel(AffiliateRestaurantSummary restaurant) {
    if (_affiliateRequiresLogin) return '스탬프 확인은 로그인 필요';
    final stamp = _resolvedStampStatusForAffiliate(restaurant);
    if (stamp.target > 0) return '스탬프 ${stamp.current}/${stamp.target}';
    if (stamp.current > 0) return '스탬프 ${stamp.current}개';
    return '스탬프 적립 없음';
  }

  String _buildHomeCouponLabel(int restaurantId) {
    if (_affiliateRequiresLogin) return '쿠폰 확인은 로그인 필요';
    final issued = _issuedCouponCountForAffiliate(restaurantId);
    if (issued <= 0) return '사용 가능 쿠폰 없음';
    return '사용 가능 쿠폰 ${issued}장';
  }

  List<AffiliateRestaurantSummary> get _displayAffiliateRestaurants {
    // 적립 중 3개 미만(제휴식당 전체)이든 3개 이상(적립 중)이든, 로드 시 한 번 셔플된 목록 사용
    return _affiliateRestaurants;
  }

  String? _formatCouponExpiry(DateTime? expiresAt) {
    if (expiresAt == null) return null;
    final now = DateTime.now();
    final difference = expiresAt.difference(now);
    if (difference.isNegative) return '만료됨';
    if (difference.inHours < 24) {
      if (difference.inHours > 0) return '${difference.inHours}시간 남음';
      if (difference.inMinutes > 0) return '${difference.inMinutes}분 남음';
      return '곧 만료';
    }
    if (difference.inDays < 7) return '${difference.inDays}일 남음';
    return '${expiresAt.year}.${expiresAt.month.toString().padLeft(2, '0')}.${expiresAt.day.toString().padLeft(2, '0')}까지';
  }

  void _handleAffiliateCouponRedeemed(String couponCode, int restaurantId) {
    if (!mounted) return;
    setState(() {
      _affiliateCoupons = _affiliateCoupons
          .where((coupon) => coupon.code != couponCode)
          .toList();
    });
  }

  void _handleAffiliateRewardCouponsIssued(
      List<String> couponCodes, int restaurantId) {
    if (couponCodes.isEmpty) return;
    final existingCodes =
        _affiliateCoupons.map((coupon) => coupon.code).toSet();
    final newCoupons = couponCodes
        .where((code) => !existingCodes.contains(code))
        .map(
          (code) => UserCoupon(
            code: code,
            status: CouponStatus.issued,
            restaurantId: restaurantId,
            issueKey: 'STAMP_REWARD:reward',
          ),
        )
        .toList();
    if (newCoupons.isEmpty) return;
    if (!mounted) return;
    setState(() {
      _affiliateCoupons = List<UserCoupon>.from(_affiliateCoupons)
        ..addAll(newCoupons);
    });
  }

  void _handleAffiliateStampStatusUpdated(
      int restaurantId, StampStatus status) {
    if (!mounted) return;
    setState(() {
      _affiliateStampStatuses =
          Map<int, StampStatus>.from(_affiliateStampStatuses)
            ..[restaurantId] = status;
    });
  }

  Future<void> _openAffiliateRestaurantDetail(
      AffiliateRestaurantSummary restaurant,
      {String source = 'home',
      String? benefitId}) async {
    // Prevent multiple rapid clicks
    if (_isOpeningAffiliateDetail) return;

    setState(() => _isOpeningAffiliateDetail = true);

    try {
      await _ensureAffiliateUserData();
      if (!mounted) return;

      await showModalBottomSheet<void>(
        context: context,
        routeSettings: const RouteSettings(name: ScreenIds.storeDetail),
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) {
          return AffiliateRestaurantDetailSheet(
            restaurant: restaurant,
            coupons: _couponsForAffiliate(restaurant.id),
            requiresLogin: _affiliateRequiresLogin,
            source: source,
            benefitId: benefitId,
            isFavorite: _isFavoriteRestaurant(restaurant.id),
            onFavoriteChanged: (isFavorite) {
              _setFavoriteRestaurant(restaurant.id, isFavorite);
            },
            initialStampStatus: _affiliateStampStatuses[restaurant.id],
            onStampStatusUpdated: (status) =>
                _handleAffiliateStampStatusUpdated(restaurant.id, status),
            onCouponRedeemed: (code) =>
                _handleAffiliateCouponRedeemed(code, restaurant.id),
            onRewardCouponsIssued: (codes) =>
                _handleAffiliateRewardCouponsIssued(codes, restaurant.id),
          );
        },
      );
    } finally {
      // Reset flag after bottom sheet is closed
      if (mounted) {
        setState(() => _isOpeningAffiliateDetail = false);
      }
    }
  }

  Future<void> _checkWelcomeCouponStatus() async {
    if (_suppressWelcomeCoupon || _isCheckingWelcomeCoupon) return;
    _isCheckingWelcomeCoupon = true;
    try {
      final coupons =
          await CouponService.fetchMyCoupons(status: CouponStatus.issued);
      if (!mounted) return;
      final hasWelcomeCoupon = coupons.any(_isWelcomeCoupon);
      if (!hasWelcomeCoupon ||
          _welcomeDialogVisible ||
          _welcomePromptScheduled) {
        return;
      }
      _welcomePromptScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          _welcomePromptScheduled = false;
          return;
        }
        _showWelcomeCouponDialog();
      });
    } catch (_) {
      // Ignore coupon fetch failures for the welcome dialog.
    } finally {
      _isCheckingWelcomeCoupon = false;
    }
  }

  bool _isWelcomeCoupon(UserCoupon coupon) {
    if (coupon.isWelcomeType) return true;
    final benefit = coupon.benefit;
    final candidates = <String>[
      coupon.code,
      benefit?.title ?? '',
      benefit?.subtitle ?? '',
      benefit?.descriptionText ?? '',
    ];
    for (final value in candidates) {
      if (value.isEmpty) continue;
      final lower = value.toLowerCase();
      for (final keyword in _kWelcomeCouponKeywords) {
        if (lower.contains(keyword.toLowerCase())) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> _showWelcomeCouponDialog() async {
    if (!mounted ||
        _welcomeDialogVisible ||
        ModalRoute.of(context)?.isCurrent != true) {
      _welcomePromptScheduled = false;
      return;
    }
    _welcomeDialogVisible = true;
    bool dontShowAgain = false;
    final bool? shouldSuppress = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(builder: (context, setState) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                decoration: ShapeDecoration(
                  color: const Color(0xFFF2F2F2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '신규가입 쿠폰이 도착했어요\n',
                      style: TextStyle(
                        color: Color(0xFF39393E),
                        fontSize: 19,
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w800,
                        height: 1.21,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      '회원가입을 축하드려요!\n신규가입 쿠폰이 발급되었어요.\n쿠폰함에서 확인하고 사용해 보세요.',
                      style: TextStyle(
                        color: Color(0xFF39393E),
                        fontSize: 15,
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 26),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(true),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              foregroundColor: const Color(0xFF39393E),
                              side: const BorderSide(color: Color(0xFFBABAC0)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: const TextStyle(
                                fontFamily: 'Pretendard',
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            child: const Text('확인'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () =>
                                Navigator.of(dialogContext).pop(dontShowAgain),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1C203C),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                              textStyle: const TextStyle(
                                fontFamily: 'Pretendard',
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                letterSpacing: -0.32,
                              ),
                            ),
                            child: const Text('다시 보지 않기'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        });
      },
    );
    _welcomeDialogVisible = false;
    _welcomePromptScheduled = false;
    if (shouldSuppress == true) {
      _suppressWelcomeCoupon = true;
      await prefs.setBool(_kWelcomeCouponDismissedKey, true);
    }
  }

  /// 배너 하나를 가리키는 파라미터 묶음.
  ///
  /// **노출과 클릭이 같은 함수를 쓴다.** 두 이벤트의 키나 값이 조금이라도
  /// 어긋나면 붙여서 CTR 을 낼 수 없다. 예전에는 클릭 쪽에서 문자열로 직접
  /// 써서, 오타가 나도 컴파일은 통과하고 데이터만 조용히 사라졌다.
  Map<String, Object?> _bannerParams(TrendItem item, int index) {
    final String title = (item.title != null && item.title!.trim().isNotEmpty)
        ? item.title!.trim()
        : _defaultPromotionTitle;
    return {
      // 미션·기획전·프로모 배너가 한 이벤트로 뭉쳐 있어 종류별 CTR을
      // 나눌 수 없었다. banner_type으로 분해한다.
      AnalyticsEvents.paramBannerType: 'promo',
      AnalyticsEvents.paramBannerIndex: index,
      AnalyticsEvents.paramBannerTitle: title,
      AnalyticsEvents.paramBannerUrl: item.blogLink ?? '',
      AnalyticsEvents.paramBannerSource: 'remote',
    };
  }

  /// 배너가 절반 이상 1초 넘게 보인 순간. CTR 의 분모다.
  ///
  /// 분자(home_banner_click)는 있는데 이 분모가 없어서 4주간 클릭 24건을
  /// 아무것과도 나눌 수 없었다 — 선언만 있고 부르는 곳이 없었다.
  void _logBannerImpression(TrendItem item, int index) {
    AnalyticsLogger.logEvent(
      AnalyticsEvents.homeBannerImpression,
      parameters: _bannerParams(item, index),
    );
  }

  void _handleTrendTap(TrendItem item, int index) {
    final String url = item.blogLink ?? '';
    AnalyticsLogger.logEvent(
      AnalyticsEvents.homeBannerClick,
      parameters: _bannerParams(item, index),
    );
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    _launchURL(trimmed);
  }

  void _openCouponList() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: ScreenIds.walletCoupon),
        builder: (_) => const CouponListScreen(source: 'home'),
      ),
    );
  }

  void _showHomeSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String? _extractDetailMessage(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        const keys = ['detail', 'message', 'error'];
        for (final key in keys) {
          final value = decoded[key];
          if (value is String && value.isNotEmpty) return value;
          if (value is List && value.isNotEmpty) {
            final first = value.first;
            if (first is String && first.isNotEmpty) return first;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  // _promptForCouponPin 제거됨 → _showRedeemPinDialog 사용 (입력창 내 에러 표시)

  Future<void> _handleHomeCouponUse(UserCoupon coupon) async {
    if (_processingHomeCouponCode == coupon.code) return;
    final restaurantId = coupon.restaurantId;
    // 전 매장 쿠폰(마일리지 식사권 당첨분)은 매장이 안 정해져 있다.
    // 쓸 매장은 PIN 다이얼로그 안 드롭다운에서 고른다 — PIN이 그 매장 것이라 같이 둬야 한다.
    if (restaurantId == null && coupon.benefit?.allStores != true) {
      _showHomeSnack('이 쿠폰은 사용 가능한 매장 정보가 없어요.');
      return;
    }

    UserCoupon? checkedCoupon;
    try {
      checkedCoupon = await CouponService.checkCoupon(couponCode: coupon.code);
    } on ApiAuthException catch (e) {
      _showHomeSnack(e.message);
      return;
    } on ApiHttpException catch (e) {
      _showHomeSnack(_extractDetailMessage(e.body) ?? '쿠폰 확인에 실패했어요.');
      return;
    } on ApiNetworkException catch (e) {
      _showHomeSnack('네트워크 오류: $e');
      return;
    }

    if (!mounted) return;
    setState(() => _processingHomeCouponCode = coupon.code);
    try {
      final outcome = await showCouponRedeemPinDialog(
        context: context,
        coupon: coupon,
        restaurantId: restaurantId,
        restaurantName: coupon.benefit?.restaurantNameText,
        notes: checkedCoupon.benefit?.notesText,
        couponIssueSource: getCouponIssuanceSource(coupon.issueKey),
        fromScreen: 'home',
      );
      if (!mounted) return;
      if (outcome != null && outcome.redeemed) {
        setState(() {
          _affiliateCoupons = _affiliateCoupons
              .where((element) => element.code != coupon.code)
              .toList();
          _homeCouponShowcase = _homeCouponShowcase
              .where((element) => element.code != coupon.code)
              .toList();
        });
        if (outcome.stampFailureText != null) {
          _showHomeSnack(outcome.stampFailureText!);
        } else if (outcome.stampResult != null) {
          final added = outcome.stampResult!.added > 0
              ? outcome.stampResult!.added
              : outcome.stampCount;
          _showHomeSnack('쿠폰을 사용하고 스탬프 ${added}개를 적립했어요.');
        } else {
          _showHomeSnack('쿠폰을 사용했어요.');
        }
        if (!mounted) return;
        await presentLimitedBonusIfAny(
          context,
          outcome.bonusCoupon,
          onCouponsChanged: () {
            if (mounted) _loadAffiliateCoupons();
          },
        );
        if (!mounted) return;
        final rewarded = await maybeAskVisitFeedback(
          context,
          restaurantId: outcome.restaurantId,
          restaurantName: outcome.restaurantName,
          trigger: 'coupon',
          couponCode: coupon.code,
        );
        if (rewarded && mounted) _loadAffiliateCoupons();
      }
    } finally {
      if (mounted && _processingHomeCouponCode == coupon.code) {
        setState(() => _processingHomeCouponCode = null);
      }
    }
  }

  // URL 열기 함수
  Future<void> _launchURL(String url) async {
    try {
      await UrlLauncherUtil.launchURL(url);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('URL을 열 수 없습니다: $e'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _refreshFoodsAndRestaurants() async {
    await Future.wait(<Future<void>>[
      _loadTrends(),
      _loadFeaturedCampaign(),
      if (_benefitTab) _loadAffiliateRestaurants(),
      if (_benefitTab) _loadBenefitPartners(),
      if (_benefitTab) _loadBenefitHub(),
    ]);
    if (!_suppressWelcomeCoupon) {
      await _checkWelcomeCouponStatus();
    }
  }

  Widget _buildPromotionBanner(double width) {
    final List<TrendItem> items = _trends
        .where((item) => _isValidHttpImageUrl(item.imageUrl))
        .toList();
    // 배너 비율: 가로:세로 = 5:2 → 세로 = 가로 * (2 / 5)
    final double bannerHeight = width <= 0 ? 0 : width * (2 / 5);

    // 로딩 중에는 해상도 표시(placehold) 대신 빈 영역만 표시
    if (_isTrendLoading && items.isEmpty) {
      return Padding(
        // 위 섹션(식당 목록)과 20, 다른 섹션 간격과 같게. 위쪽 간격이 없어 붙어 보였다.
      padding: const EdgeInsets.only(top: 20, bottom: 20),
        child: SizedBox(
          height: bannerHeight,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              color: Colors.grey.shade100,
            ),
          ),
        ),
      );
    }

    // 서버에 가로배너가 없으면 섹션(여백 포함)을 숨긴다. 더미 데이터로 대체하지 않는다.
    if (items.isEmpty) {
      return const SizedBox.shrink();
    }

    final int itemCount = items.length;

    return Padding(
      // 위 섹션(식당 목록)과 20, 다른 섹션 간격과 같게. 위쪽 간격이 없어 붙어 보였다.
      padding: const EdgeInsets.only(top: 20, bottom: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: bannerHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: PageView.builder(
                key: ValueKey('remote-$itemCount'),
                controller: _bannerController,
                itemCount: itemCount,
                physics: itemCount > 1
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  if (_currentBannerIndex != index) {
                    setState(() {
                      _currentBannerIndex = index;
                    });
                    // 사용자가 수동으로 넘기면 타이머 재시작
                    _startBannerAutoScroll();
                  }
                },
                itemBuilder: (context, index) {
                  final TrendItem item = items[index];
                  return _buildPromotionSlide(item, index);
                },
              ),
            ),
          ),
          if (itemCount > 1)
            Padding(
              // 인디케이터 아래 간격은 바깥 Padding(bottom: 20) 하나만 쓴다.
              // 여기에도 아래 패딩을 두면 식당 블록과의 간격이 다른 섹션 간격(20)보다
              // 벌어진다.
              padding: const EdgeInsets.only(top: 6),
              child: _buildBannerIndicators(itemCount),
            ),
        ],
      ),
    );
  }

  Widget _buildPromotionSlide(TrendItem item, int index) {
    final bool hasLink = item.hasBlogLink;

    // 캐러셀은 5초마다 저절로 넘어간다. 그래서 「그 장이 절반 이상 1초 넘게
    // 보였을 때 · 한 세션에 한 번」으로 잠근다 — 홈에 오래 있어도 배너 수만큼만
    // 쌓인다. 구분 키는 배너의 링크·이미지다. 순서(index)는 서버에서 바뀌므로
    // 키에 쓰면 같은 배너가 자리만 옮겨도 다시 노출로 센다.
    final String link = item.blogLink?.trim() ?? '';
    final String image = item.imageUrl.trim();
    final String key = 'banner:${link.isNotEmpty ? link : image}';

    return ImpressionDetector(
      dedupKey: key,
      onImpression: () => _logBannerImpression(item, index),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: hasLink ? () => _handleTrendTap(item, index) : null,
            child: _buildTrendImage(item.imageUrl),
          ),
        ),
      ),
    );
  }

  Widget _buildTrendArrowButton(VoidCallback? onPressed) {
    final bool isEnabled = onPressed != null;
    return SizedBox(
      width: 39.7,
      height: 40.99,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.arrow_forward,
                size: 24,
                color: isEnabled ? Colors.black : Colors.black26,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBannerIndicators(int itemCount) {
    if (itemCount <= 1) {
      return const SizedBox.shrink();
    }

    final int activeIndex = _currentBannerIndex % itemCount;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F2F7),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          '${activeIndex + 1} / $itemCount',
          style: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF7C8090),
          ),
        ),
      ),
    );
  }

  Widget _buildTrendImage(String imageUrl) {
    if (!_isValidHttpImageUrl(imageUrl)) {
      return const ColoredBox(color: _placeholderGray);
    }
    return Image.network(
      imageUrl.trim(),
      width: double.infinity,
      fit: BoxFit.cover,
      alignment: Alignment.center,
      errorBuilder: (_, __, ___) => const ColoredBox(color: _placeholderGray),
    );
  }

  /// 현재 혜택이 있는 식당 가로 스크롤. 서버가 내려주는 source가 'all'이면
  /// (적립 진행 중인 식당이 적어 전체 제휴 식당으로 폴백된 상태) 진행 뱃지 없이
  /// 그냥 식당만 쭉 보여주고, 'all'이 아니면(적립 진행 중인 식당이 충분히 있으면)
  /// 스탬프·쿠폰 진행 정보를 함께 표기한다 — 임계치 판단은 서버가 한다.
  Widget _buildAffiliateRestaurantsSection() {
    const header = Text(
      '현재 진행 중인 우주라이크 혜택',
      style: TextStyle(
        color: Color(0xFF111827),
        fontSize: 18,
        fontFamily: 'Pretendard',
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
    );

    if (_isAffiliateLoading && _affiliateRestaurants.isEmpty) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          SizedBox(height: 12),
          SizedBox(
            height: 256,
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }

    if (_affiliateError != null && _affiliateRestaurants.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _affiliateError!,
              style: const TextStyle(
                color: Color(0xFF6B7280),
                fontSize: 13,
                fontFamily: 'Pretendard',
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    }

    // 식당 목록이 비어도 내 혜택 요약은 보여준다.
    if (_affiliateRestaurants.isEmpty) {
      return _buildMyBenefitSummary();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        const SizedBox(height: 12),
        // 쿠폰·스탬프 현황판. "현재 진행 중인 우주라이크 혜택" 문구 바로 아래.
        // 받은 혜택이 있을 때만 보인다.
        _buildMyBenefitSummary(),
        Container(
          height: 256,
          width: double.infinity,
          color: Colors.white,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.zero,
            physics: const BouncingScrollPhysics(),
            itemCount: _displayAffiliateRestaurants.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final restaurant = _displayAffiliateRestaurants[index];
              final showProgressInfo = _affiliateSource != 'all';
              return _AffiliateRestaurantCard(
                restaurant: restaurant,
                stampLabel: _buildHomeStampLabel(restaurant),
                couponLabel: _buildHomeCouponLabel(restaurant.id),
                isInProgress: _isAffiliateInProgress(restaurant),
                showProgressInfo: showProgressInfo,
                onTap: () => _openAffiliateRestaurantDetail(restaurant),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMenuCard(String imagePath, String title, double width,
      {VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: width,
        margin: EdgeInsets.only(right: width * 0.05),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F4F4),
          borderRadius: BorderRadius.circular(25),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withOpacity(0.2),
              spreadRadius: 1,
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(12)),
              child: _isValidHttpImageUrl(imagePath)
                  ? Image.network(
                      imagePath.trim(),
                      height: width * 0.8,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Center(
                          child: CircularProgressIndicator(
                            value: loadingProgress.expectedTotalBytes != null
                                ? loadingProgress.cumulativeBytesLoaded /
                                    loadingProgress.expectedTotalBytes!
                                : null,
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) {
                        return Image.asset(
                          'assets/images/food_image0.png',
                          height: width * 0.8,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        );
                      },
                    )
                  : Image.asset(
                      imagePath,
                      height: width * 0.8,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
            ),
            Padding(
              padding: EdgeInsets.all(width * 0.05),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: width * 0.08,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _startBannerAutoScroll() {
    _bannerAutoScrollTimer?.cancel();
    // 원격 설정이 0초면 자동 넘김을 끈다 (Duration.zero 로 돌리면 타이머가 폭주한다).
    final interval = _bannerAutoScrollDuration;
    if (interval <= Duration.zero) return;

    _bannerAutoScrollTimer = Timer.periodic(interval, (timer) {
      if (!mounted || !_bannerController.hasClients) {
        timer.cancel();
        return;
      }

      final itemCount = _trends.length;
      if (itemCount <= 1) return;

      final nextPage = (_currentBannerIndex + 1) % itemCount;

      _bannerController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  void _stopBannerAutoScroll() {
    _bannerAutoScrollTimer?.cancel();
    _bannerAutoScrollTimer = null;
  }

  @override
  void dispose() {
    SurveyService.changes.removeListener(_onSurveyChanged);
    _stopBannerAutoScroll();
    _bannerController.dispose();
    _featuredBannerController.dispose();
    super.dispose();
  }

  // ===== 기획전 캐러셀 (스펙 7.4·7.5, 프로토타입 화면 4) =====

  List<_FeaturedBannerSlide> get _featuredBannerSlides {
    return [
      for (final campaign in _featuredCampaigns)
        for (final item in campaign.items)
          if (surveyCodeFromLink(item.linkUrl) == null ||
              (_activeSurvey?.showEntry ?? false))
            _FeaturedBannerSlide(campaign: campaign, item: item),
    ];
  }

  void _openFeaturedCampaign(FeaturedCampaign campaign) {
    AnalyticsLogger.logEvent(
      AnalyticsEvents.featuredView,
      parameters: {
        AnalyticsEvents.paramCampaignCode: campaign.code,
        // 매장이 걸린 항목 수. 0이면 상세 화면이 비어 "선별 매장 0곳"으로 보인다.
        'store_count': campaign.items
            .where((item) => item.restaurantId != null)
            .length,
      },
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: ScreenIds.featuredDetail),
        builder: (_) => FeaturedCampaignScreen(campaign: campaign),
      ),
    );
  }

  /// 독립형 배너는 자기 이미지를 그대로 쓰고, 식당 연결형은 연결된 식당 사진을 조회한다.
  String? _resolveFeaturedItemImage(FeaturedCampaignItem item) {
    if (item.imageUrl != null) return item.imageUrl;
    final restaurantId = item.restaurantId;
    if (restaurantId == null) return null;
    for (final r in _affiliateRestaurants) {
      if (r.id == restaurantId && r.imageUrls.isNotEmpty) {
        return r.imageUrls.first;
      }
    }
    return null;
  }

  /// 독립형 배너는 자기 링크를 열고, 식당 연결형은 그 배너가 속한 기획전 상세 화면을 연다.
  /// 어느 쪽이든 먼저 클릭을 남긴다 — 독립형은 링크만 열고 끝나서 예전엔 아무 기록도 없었다.
  void _handleFeaturedItemTap(_FeaturedBannerSlide slide, int index) {
    AnalyticsLogger.logEvent(
      AnalyticsEvents.homeBannerClick,
      parameters: featuredBannerParams(slide.campaign, slide.item, index),
    );
    final link = slide.item.linkUrl;
    final surveyCode = surveyCodeFromLink(link);
    if (surveyCode != null) {
      // 설문 링크는 밖(브라우저)이 아니라 앱 안 설문 화면으로 연다.
      _openSurvey(surveyCode, 'home_featured');
      return;
    }
    if (link != null) {
      _launchURL(link.toString());
      return;
    }
    _openFeaturedCampaign(slide.campaign);
  }

  Widget _buildFeaturedCarousel(double width) {
    final slides = _featuredBannerSlides;
    // 진행 중 기획전이 없으면 섹션 전체를 숨긴다. 빈 캐러셀 노출 금지 (스펙 7.4).
    if (slides.isEmpty) {
      return const SizedBox.shrink();
    }

    // 기본(트렌드) 배너와 같은 좌우 폭. 에셋 비율(1080×1250 = 1 : 1.157)로 높이만 잡는다.
    final double bannerHeight = (width * 1.157).clamp(0.0, 480.0).toDouble();

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: bannerHeight,
            child: PageView.builder(
              key: ValueKey('featured-${slides.length}'),
              controller: _featuredBannerController,
              // 수동 스와이프만 지원. 자동 넘김 타이머 없음 (스펙 7.5).
              physics: slides.length > 1
                  ? const PageScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              itemCount: slides.length,
              onPageChanged: (index) {
                if (_featuredBannerIndex != index) {
                  setState(() => _featuredBannerIndex = index);
                }
              },
              itemBuilder: (context, index) {
                final slide = slides[index];
                final item = slide.item;
                // 트렌드 배너와 같은 규칙 — 절반 이상 1초 · 한 세션에 한 번.
                // 자동 넘김이 없어 옆 장은 스와이프해야 보이고, 그때 센다.
                return ImpressionDetector(
                  dedupKey: featuredBannerDedupKey(slide.campaign, item),
                  onImpression: () => AnalyticsLogger.logEvent(
                    AnalyticsEvents.homeBannerImpression,
                    parameters: featuredBannerParams(slide.campaign, item, index),
                  ),
                  child: _FeaturedBannerCard(
                    imageUrl: _resolveFeaturedItemImage(item),
                    fallbackAsset: _kFeaturedFallbackAssets[
                        index % _kFeaturedFallbackAssets.length],
                    onTap: () => _handleFeaturedItemTap(slide, index),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(slides.length, (index) {
              final bool isActive = index == _featuredBannerIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: isActive ? 12 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isActive
                      ? const Color(0xFF312E81)
                      : const Color(0xFFD1D5DB),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }

  void _openMissionScreen(String stage, int remaining) {
    AnalyticsLogger.logEvent(AnalyticsEvents.missionBannerTap, parameters: {
      'stage': stage,
      'remaining': remaining,
    });
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: ScreenIds.homeMission),
        builder: (_) => const MissionTrackScreen(),
      ),
    );
  }

  Widget _buildHomeBlock(String block, double width) {
    switch (block) {
      case 'promo':
        // 프로모 블록. 운영이 켰을 때만 배너 위에 붙는다.
        return _buildPromoBlock();
      case 'mission':
        // 미션 배너: 환영 미션 → (종료 후) 친구 초대
        return _buildMissionBanner();
      case 'featured':
        // 기획전 세로배너. 진행 중 기획전이 있을 때만 노출한다.
        return _buildFeaturedCarousel(width);
      case 'restaurants':
        // 이벤트 탭에서는 식당 블록을 그리지 않는다(지도 홈으로 옮겨 갔다).
        // 원격 설정 home_block_order 에 남아 있어도 무시한다.
        return const SizedBox.shrink();
      case 'banner':
        // 일반 가로배너(트렌드). 서버 항목이 있을 때만.
        return _buildPromotionBanner(width);
    }
    return const SizedBox.shrink();
  }

  // ===== 내 혜택 요약 (시안 10) =====
  Widget _buildMyBenefitSummary() {
    if (_affiliateRequiresLogin) return const SizedBox.shrink();
    final names = {for (final r in _affiliateRestaurants) r.id: r.name};
    final summary = MyBenefitSummary.from(
      coupons: _affiliateCoupons,
      stampStatuses: _affiliateStampStatuses,
      restaurantName: (id) => names[id] ?? '매장 $id',
      now: DateTime.now(),
    );
    if (summary.isEmpty) return const SizedBox.shrink();
    return MyBenefitSummaryCard(summary: summary, onTap: _openCouponList);
  }

  // ===== 프로모 블록 (기존 튜토리얼 블록 자리) =====
  // 운영이 켰을 때만 노출한다. 꺼져 있거나 기간 밖이면 여백도 남기지 않는다.
  Widget _buildPromoBlock() {
    final block = _missionTrack?.promoBlock;
    if (block == null) return const SizedBox.shrink();
    // 노출 기간 판정도 기기 시간이 아닌 서버 보정 시각 기준.
    if (!block.isVisibleAt(DateTime.now().add(_missionServerOffset))) {
      return const SizedBox.shrink();
    }
    // link는 https + 허용 도메인만 통과한 값이다 (PromoBlock.sanitizeLink).
    final link = block.link;
    return PromoBlockCard(
      block: block,
      onTap: link == null
          ? null
          : () {
              AnalyticsLogger.logEvent(AnalyticsEvents.promoBlockTap, parameters: {
                'title': block.title,
              });
              final surveyCode = surveyCodeFromLink(link);
              if (surveyCode != null) {
                _openSurvey(surveyCode, 'home_promo');
                return;
              }
              UrlLauncherUtil.launchURL(link.toString());
            },
    );
  }

  // ===== 미션 배너 =====
  // 미션은 환영 미션 하나뿐. 끝나면 친구 초대 배너가 자리를 이어받는다.
  /// 진행 중인 환영 미션. 3일이 지나 닫혔거나 리워드를 이미 수령했으면 null — 친구 초대로 넘긴다.
  WelcomeMissions? get _welcomeMission {
    final track = _missionTrack;
    final welcome = track?.welcome;
    return track?.stage == MissionStage.welcome &&
            welcome != null &&
            !welcome.rewardClaimed &&
            !welcome.isClosedAt(DateTime.now().add(_missionServerOffset))
        ? welcome
        : null;
  }

  Widget _buildMissionBanner() {
    if (_missionTrack == null) return const SizedBox.shrink();

    final welcome = _welcomeMission;
    if (welcome != null) {
      return WelcomeMissionBanner(
        welcome: welcome,
        serverOffset: _missionServerOffset,
        onTap: () => _openMissionScreen('welcome', welcome.remainingCount),
      );
    }
    if (_inviteBannerDismissed) return const SizedBox.shrink();
    return InviteFriendBanner(
      onTap: () {
        AnalyticsLogger.logEvent(AnalyticsEvents.inviteBannerTap);
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const InviteFriendScreen()),
        );
      },
      onDismiss: () {
        AnalyticsLogger.logEvent(AnalyticsEvents.inviteBannerDismiss);
        setState(() => _inviteBannerDismissed = true);
        prefs.setBool(_kInviteBannerDismissedKey, true);
      },
    );
  }

  /// 배너 하단 진행 트랙 (프로토타입 .trk): 노드 + 연결선, 마지막은 리워드 노드.
  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final double padding = screenWidth * 0.04;

    return Scaffold(
      backgroundColor: Colors.white,
      // 이벤트 탭: 예전 홈처럼 왼쪽 위 로고는 두고, 쿠폰 버튼은 뺐다(쿠폰함은 지도 홈 상단에 있다).
      appBar: AppBar(
        bottom: widget.onEnterPartner == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(56),
                child: PartnerModeToggle(
                  partnerMode: false,
                  onChanged: (_) => widget.onEnterPartner?.call(),
                ),
              ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white, // 스크롤 시 붉은/보라 tint 제거
        scrolledUnderElevation: 0, // 스크롤해도 그림자/색 변화 없도록
        elevation: 0,
        centerTitle: false,
        titleSpacing: padding,
        toolbarHeight: 56,
        title: const Align(
          alignment: Alignment.centerLeft,
          child: WouldULikeWordmark(),
        ),
        actions: [
          // 혜택 탭: 학교 · 단과대 칩(목업 ① 1번). 누르면 단과대 고르기.
          if (_benefitTab)
            Padding(
              padding: EdgeInsets.only(right: padding),
              child: Center(
                child: CampusCollegeChip(
                  campus: _benefitCampus,
                  college: _benefitCollege,
                  onTap: _pickBenefitCollege,
                ),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        // 홈 화면 진입 시 로딩 스타일과 통일된 새로고침 인디케이터
        color: const Color(0xFF6366F1),
        backgroundColor: Colors.white,
        strokeWidth: 2,
        onRefresh: _refreshFoodsAndRestaurants,
        child: _benefitTab
            ? _buildDamoaBody(padding, screenWidth - padding * 2)
            : SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              padding,
              padding,
              padding,
              140, // 하단 바와 겹치지 않도록 홈 화면도 동일한 여백 부여
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 블록 순서는 원격 설정 home_block_order 로 바꾼다 (기본: 프로모 → 미션 →
                // 기획전 → 식당 → 가로배너). 각 블록의 노출 조건은 그대로다.
                for (final block in RemoteText.resolveBlockOrder(
                    RemoteText.string('home_block_order')))
                  _buildHomeBlock(block, screenWidth - padding * 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedBannerSlide {
  const _FeaturedBannerSlide({
    required this.campaign,
    required this.item,
  });

  final FeaturedCampaign campaign;
  final FeaturedCampaignItem item;
}

/// 이미지 준비 전까지 배너/썸네일 자리를 채우는 회색 플레이스홀더 색상.
/// 기획전 배너 폴백 이미지. 배너 순서대로 돌려 쓴다.
const List<String> _kFeaturedFallbackAssets = <String>[
  'assets/images/food_image0.png',
  'assets/images/food1.png',
  'assets/images/onboarding_hero_plate.png',
];

const Color _placeholderGray = Color(0xFFD9D9D9);

class _FeaturedBannerCard extends StatelessWidget {
  const _FeaturedBannerCard({
    required this.imageUrl,
    required this.fallbackAsset,
    required this.onTap,
  });

  final String? imageUrl;

  /// 기획전 매장 사진이 없을 때 쓸 로컬 이미지. 배너가 회색으로 비지 않게 한다.
  final String fallbackAsset;
  final VoidCallback onTap;

  Widget _buildBackground() {
    final fallback = Image.asset(
      fallbackAsset,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const ColoredBox(color: _placeholderGray),
    );
    if (!_isValidHttpImageUrl(imageUrl)) return fallback;
    return Image.network(
      imageUrl!.trim(),
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 이미지 로딩 전 바탕. 그 위에 기획전 매장 사진(없으면 로컬 이미지)을 채운다.
            const ColoredBox(color: _placeholderGray),
            _buildBackground(),
          ],
        ),
      ),
    );
  }
}

class _AffiliateRestaurantCard extends StatelessWidget {
  const _AffiliateRestaurantCard({
    required this.restaurant,
    required this.stampLabel,
    required this.couponLabel,
    required this.isInProgress,
    required this.showProgressInfo,
    required this.onTap,
  });

  final AffiliateRestaurantSummary restaurant;
  final String stampLabel;
  final String couponLabel;
  final bool isInProgress;
  final bool showProgressInfo;
  final VoidCallback onTap;

  String get _description {
    final raw = restaurant.description.trim();
    if (raw.isNotEmpty) {
      return raw;
    }
    return '상세 설명이 준비 중입니다.';
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl =
        restaurant.imageUrls.isNotEmpty ? restaurant.imageUrls.first : null;
    return Stack(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 140,
              height: 256,
              decoration: ShapeDecoration(
                color: const Color(0xFFECEDEF),
                shape: RoundedRectangleBorder(
                  side: BorderSide(
                    color: showProgressInfo && isInProgress
                        ? const Color(0xFF6366F1)
                        : Colors.transparent,
                    width: showProgressInfo && isInProgress ? 1.5 : 0,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 128,
                    height: 121,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: _buildImage(imageUrl),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: 104,
                    child: Text(
                      restaurant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 12.6,
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: SizedBox(
                      width: 128,
                      child: showProgressInfo
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _StatusChip(
                                  icon: Icons.local_activity_outlined,
                                  text: stampLabel,
                                ),
                                const SizedBox(height: 4),
                                _StatusChip(
                                  icon: Icons.confirmation_num_outlined,
                                  text: couponLabel,
                                ),
                              ],
                            )
                          : Align(
                              alignment: Alignment.topLeft,
                              child: Text(
                                _description,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF585555),
                                  fontSize: 11.5,
                                  fontFamily: 'Pretendard',
                                  fontWeight: FontWeight.w400,
                                  height: 1.3,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 22,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        backgroundColor: const Color(0xFF4F46E5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      onPressed: onTap,
                      child: const Text(
                        '자세히 보기 >',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10.3,
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w800,
                          height: 1.46,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showProgressInfo && isInProgress)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                '진행중',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontFamily: 'Pretendard',
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildImage(String? imageUrl) {
    final fallback = Image.asset(
      'assets/images/food_image0.png',
      width: 128,
      height: 121,
      fit: BoxFit.cover,
    );

    if (!_isValidHttpImageUrl(imageUrl)) {
      return fallback;
    }

    return Image.network(
      imageUrl!.trim(),
      width: 128,
      height: 121,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.text,
  });

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF4FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 11,
            color: const Color(0xFF4F46E5),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF1F2937),
                fontSize: 10.2,
                fontFamily: 'Pretendard',
                fontWeight: FontWeight.w600,
                letterSpacing: -0.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeCouponCard extends StatelessWidget {
  const _HomeCouponCard({
    required this.coupon,
    required this.expiryText,
    required this.isProcessing,
    required this.onUsePressed,
  });

  final UserCoupon coupon;
  final String? expiryText;
  final bool isProcessing;
  final VoidCallback onUsePressed;

  @override
  Widget build(BuildContext context) {
    final benefit = coupon.benefit;
    final title = benefit?.resolvedTitle ?? kCouponBenefitFallbackTitle;
    final subtitle =
        benefit?.resolvedSubtitle ?? kCouponBenefitFallbackSubtitle;
    final restaurantName = benefit?.restaurantNameText;
    final restaurantLabel =
        (restaurantName != null && restaurantName.isNotEmpty)
            ? restaurantName
            : (coupon.restaurantId != null
                ? '적용 매장 ID: ${coupon.restaurantId}'
                : null);

    // 만료 임박 여부 — 서버 expires_at 기준, 임박 창은 3일
    final isExpiringSoon = isCouponExpiringSoon(coupon);
    final isExpiryDateUrgent = isExpiringSoon;
    final expiryColor =
        isExpiryDateUrgent ? const Color(0xFFB87270) : const Color(0xFFE1B53E);

    return Container(
      width: 268,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: const Color(0xFF192132),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (restaurantLabel != null) ...[
            Text(
              restaurantLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              color: Colors.white,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: expiryText != null
                    ? Row(
                        children: [
                          Icon(
                            isExpiringSoon
                                ? Icons.warning_amber_rounded
                                : Icons.access_time,
                            size: 14,
                            color: expiryColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              expiryText!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: expiryColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 28,
                child: ElevatedButton(
                  onPressed: isProcessing ? null : onUsePressed,
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isExpiringSoon ? const Color(0xFFFFE082) : Colors.white,
                    foregroundColor: isExpiringSoon
                        ? const Color(0xFF7F1D1D)
                        : const Color(0xFF0B1033),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 0,
                    ),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: isProcessing
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: isExpiringSoon
                                ? const Color(0xFF7F1D1D)
                                : const Color(0xFF0B1033),
                          ),
                        )
                      : Text(isExpiringSoon ? '지금 사용' : '사용'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class FoodRestaurantListScreen extends StatefulWidget {
  const FoodRestaurantListScreen(
      {super.key, required this.foodName, this.imageUrl});

  final String foodName;
  final String? imageUrl;

  @override
  State<FoodRestaurantListScreen> createState() =>
      _FoodRestaurantListScreenState();
}

class _FoodRestaurantListScreenState extends State<FoodRestaurantListScreen> {
  List<Map<String, dynamic>> _restaurants = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadRestaurants();
  }

  Future<void> _loadRestaurants() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final response = await http.post(
        Uri.parse('${ApiClient.baseUrl}/restaurants/get-random-restaurants/'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({
          'food_names': [widget.foodName],
        }),
      );

      if (response.statusCode == 200) {
        final decoded =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final restaurants =
            (decoded['random_restaurants'] as List<dynamic>? ?? const [])
                .map<Map<String, dynamic>>(
                    (item) => Map<String, dynamic>.from(item as Map))
                .toList();

        final position = await LocationHelper.getLatLon();
        final defaults = LocationHelper.getDefaultLatLon();
        final userLat = position?['lat'] ?? defaults['lat']!;
        final userLon = position?['lon'] ?? defaults['lon']!;

        final mapped = restaurants.map<Map<String, dynamic>>((restaurant) {
          final restLat =
              double.tryParse(restaurant['y']?.toString() ?? '') ??
                  defaults['lat']!;
          final restLon =
              double.tryParse(restaurant['x']?.toString() ?? '') ??
                  defaults['lon']!;
          final distance =
              DistanceCalculator.haversine(userLat, userLon, restLat, restLon);
          return {
            'name': restaurant['name'] ?? '이름 없음',
            'road_address': restaurant['road_address'] ?? '주소 정보 없음',
            'category_2': restaurant['category_2'] ??
                restaurant['category_1'] ??
                '카테고리 정보 없음',
            'distance': distance,
          };
        }).toList();

        if (!mounted) return;
        setState(() {
          _restaurants = mapped;
          _isLoading = false;
        });
      } else if (response.statusCode == 400 || response.statusCode == 404) {
        if (!mounted) return;
        setState(() {
          _restaurants = const [];
          _errorMessage = '추천할 만한 맛집을 찾지 못했어요.';
          _isLoading = false;
        });
      } else {
        throw Exception('음식점 정보를 불러오지 못했어요. (status ${response.statusCode})');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '음식점 정보를 불러오지 못했어요. 다시 시도해주세요.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        title: Text('${widget.foodName} 추천 맛집'),
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadRestaurants,
              child: const Text('다시 시도'),
            ),
          ],
        ),
      );
    }

    if (_restaurants.isEmpty) {
      return const Center(child: Text('추천할 만한 맛집을 찾지 못했어요.'));
    }

    final hasHeaderImage =
        widget.imageUrl != null && widget.imageUrl!.isNotEmpty;
    final itemCount = _restaurants.length + (hasHeaderImage ? 1 : 0);

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        int dataIndex = index;
        if (hasHeaderImage) {
          if (index == 0) {
            return _FoodHeader(
                imageUrl: widget.imageUrl!, foodName: widget.foodName);
          }
          dataIndex -= 1;
        }

        final restaurant = _restaurants[dataIndex];
        final distance = restaurant['distance'];
        final distanceText =
            distance is num ? '거리 ${distance.toStringAsFixed(1)} km' : null;

        return Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            title: Text(restaurant['name'] ?? '이름 없음'),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  restaurant['road_address'] ?? '주소 정보 없음',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
                if (distanceText != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    distanceText,
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  restaurant['category_2'] ?? '카테고리 정보 없음',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FoodHeader extends StatelessWidget {
  const _FoodHeader({required this.imageUrl, required this.foodName});

  final String imageUrl;
  final String foodName;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: _isValidHttpImageUrl(imageUrl)
              ? Image.network(
                  imageUrl.trim(),
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Image.asset(
                    'assets/images/food_image0.png',
                    height: 180,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                )
              : Image.asset(
                  imageUrl,
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
        ),
        const SizedBox(height: 12),
        Text(
          foodName,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _HomePopupCarouselDialog extends StatefulWidget {
  const _HomePopupCarouselDialog({
    required this.popups,
    required this.preloadedImages,
    required this.onTapPopup,
    required this.onDismissToday,
    required this.onClose,
  });

  final List<HomePopupItem> popups;
  final Map<int, Uint8List?> preloadedImages;
  final Future<void> Function(HomePopupItem popup) onTapPopup;
  final Future<void> Function(HomePopupItem popup) onDismissToday;
  final VoidCallback onClose;

  @override
  State<_HomePopupCarouselDialog> createState() =>
      _HomePopupCarouselDialogState();
}

class _HomePopupCarouselDialogState extends State<_HomePopupCarouselDialog> {
  late final PageController _controller;
  Timer? _autoSlideTimer;
  int _currentIndex = 0;
  static const Duration _autoSlideDuration = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    _startAutoSlide();
  }

  @override
  void dispose() {
    _stopAutoSlide();
    _controller.dispose();
    super.dispose();
  }

  void _startAutoSlide() {
    _autoSlideTimer?.cancel();
    if (widget.popups.length <= 1) return;

    _autoSlideTimer = Timer.periodic(_autoSlideDuration, (timer) {
      if (!mounted || !_controller.hasClients) {
        timer.cancel();
        return;
      }

      final itemCount = widget.popups.length;
      if (itemCount <= 1) return;

      final nextPage = (_currentIndex + 1) % itemCount;
      _controller.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
    });
  }

  void _stopAutoSlide() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    final currentPopup = widget.popups[_currentIndex];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 310,
            child: AspectRatio(
              // 에셋 규격 1080×1250 px (1 : 1.157) 기준
              aspectRatio: 1 / 1.157,
              child: PageView.builder(
                controller: _controller,
                itemCount: widget.popups.length,
                physics: widget.popups.length > 1
                    ? const PageScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (index) {
                  if (_currentIndex != index) {
                    setState(() {
                      _currentIndex = index;
                    });
                    _startAutoSlide();
                  }
                },
                itemBuilder: (context, index) {
                  final popup = widget.popups[index];
                  return GestureDetector(
                    onTap: () => widget.onTapPopup(popup),
                    child: Container(
                      color: const Color(0xFF111827),
                      child: _PopupImageView(
                        imageBytes: widget.preloadedImages[popup.id],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (widget.popups.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.popups.length, (index) {
              final active = index == _currentIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: active ? 10 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.white38,
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          width: 310,
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => widget.onDismissToday(currentPopup),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    '오늘 그만 보기',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              Container(width: 1, height: 18, color: Colors.white38),
              Expanded(
                child: TextButton(
                  onPressed: widget.onClose,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text(
                    '닫기',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PopupImageView extends StatelessWidget {
  const _PopupImageView({required this.imageBytes});

  final Uint8List? imageBytes;

  @override
  Widget build(BuildContext context) {
    if (imageBytes == null || imageBytes!.isEmpty) {
      return const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Colors.white70,
        ),
      );
    }
    return Image.memory(
      imageBytes!,
      fit: BoxFit.cover,
      gaplessPlayback: true,
    );
  }
}
