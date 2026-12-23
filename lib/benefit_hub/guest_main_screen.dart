import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../data/campus_options.dart';
import '../onboarding/onboarding_prefs.dart';
import '../services/affiliate_service.dart';
import '../services/deep_link_service.dart' show AppTab;
import '../utils/analytics_logger.dart';
import '../widgets/liquid_glass_bottom_bar.dart';
import '../widgets/wouldulike_wordmark.dart';
import 'benefit_hub_sections.dart';
import 'benefit_hub_source.dart';
import 'benefit_widgets.dart';
import 'damoa_widgets.dart';
import 'hub_benefit.dart';

/// 로그인 전 둘러보기(BENEFIT_TAB 빌드에서만). 로그인 화면 「지금은 괜찮아요」로 들어온다.
///
/// 12/10 결정(목업 비로그인_매거진_목업_1210):
/// - 입구는 로그인 화면에만 둔다.
/// - 혜택 탭만 열린다. 홈(지도) · MY 를 누르면 로그인 화면으로 간다.
/// - 맨 위에 가입 카드를 늘 둔다(닫기 없음).
/// - 매거진은 흐리게 보여 주고, 로그인하면 볼 수 있다. 🔔 · ♡ 도 로그인 뒤에.
/// - 대조군은 두지 않는다.
///
/// 로그인 API 를 하나도 부르지 않는다 — 매장 목록(affiliate-restaurants/)은 토큰 없이 열려 있다.
class GuestMainScreen extends StatefulWidget {
  const GuestMainScreen({super.key});

  /// 로그인 화면에 넘기는 redirect 값의 머리. 로그인 화면은 이 값이면 「지금은 괜찮아요」에서
  /// 둘러보기로 그냥 돌아온다(pop).
  static const String entryPrefix = 'benefit_guest';

  @override
  State<GuestMainScreen> createState() => _GuestMainScreenState();
}

class _GuestMainScreenState extends State<GuestMainScreen> {
  static const List<String> _tabNames = <String>['event', 'home_map', 'my'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AnalyticsLogger.logScreen(ScreenIds.event);
      AnalyticsLogger.logEvent(AnalyticsEvents.tabView, parameters: {
        'tab_index': AppTab.event,
        'tab_name': _tabNames[AppTab.event],
        AnalyticsEvents.paramAuthState: 'guest',
      });
    });
  }

  /// [entry]: 무엇을 눌러 로그인하러 갔는지(가입 카드 · 흐린 매거진 · 홈 탭 · MY 탭).
  Future<void> _openLogin(String entry) async {
    AnalyticsLogger.logEvent(AnalyticsEvents.benefitGuestLogin, parameters: {
      AnalyticsEvents.paramEntryPoint: entry,
    });
    await Navigator.of(context).pushNamed(
      '/login',
      arguments: {'redirect': '${GuestMainScreen.entryPrefix}_$entry'},
    );
  }

  void _onTabTapped(int index) {
    if (index == AppTab.event) return;
    _openLogin(index == AppTab.home ? 'tab_home' : 'tab_my');
  }

  Widget _navIcon(String assetPath, Color color) {
    return SvgPicture.asset(
      assetPath,
      width: 20,
      height: 20,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 하단 바 모양 · 색은 MainAppScreen 과 같다.
    return Scaffold(
      extendBody: true,
      backgroundColor: Colors.white,
      body: SafeArea(
        bottom: false,
        child: GuestBenefitView(onLogin: _openLogin),
      ),
      bottomNavigationBar: LiquidGlassBottomBar(
        widthFactor: 0.72,
        maxWidth: 400,
        tabs: const [
          LiquidGlassTab(
            label: BenefitTab.label,
            assetPath: 'assets/images/nav_event.svg',
          ),
          LiquidGlassTab(label: '홈', assetPath: 'assets/images/nav_map.svg'),
          LiquidGlassTab(label: 'MY', assetPath: 'assets/images/my.svg'),
        ],
        selectedIndex: AppTab.event,
        onTap: _onTabTapped,
        iconBuilder: _navIcon,
        selectedColor: const Color(0xFF312E81),
        unselectedColor: const Color(0x999CA3AF),
        selectedLabelStyle: const TextStyle(
          fontFamily: 'Pretendard',
          fontWeight: FontWeight.w600,
          fontSize: 11.5,
          height: 1.5,
          letterSpacing: -0.2,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Pretendard',
          fontWeight: FontWeight.w500,
          fontSize: 11.0,
          height: 1.5,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

/// 로그인 전 혜택 탭 본문: 가입 카드(맨 위, 늘) + 흐린 매거진 + 로그인 안내.
class GuestBenefitView extends StatefulWidget {
  const GuestBenefitView({super.key, required this.onLogin, this.now});

  final void Function(String entry) onLogin;

  /// 테스트에서 날짜를 고정할 때.
  final DateTime? now;

  @override
  State<GuestBenefitView> createState() => _GuestBenefitViewState();
}

class _GuestBenefitViewState extends State<GuestBenefitView> {
  /// 흐린 미리보기는 이 높이까지만 그린다 — 읽히지 않는 화면을 길게 내리게 하지 않는다.
  static const double _previewHeight = 1100;

  BenefitHubFeed _feed = BenefitHubFeed.empty;
  List<AffiliateRestaurantSummary> _partners = const [];
  String? _campus;
  String? _pickedName;
  bool _loading = true;

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait<Object?>([
      OnboardingPrefs.pickedRestaurantId(),
      OnboardingPrefs.pickedRestaurantName(),
      OnboardingPrefs.pickedCampus(),
      AffiliateService.fetchRestaurants()
          .catchError((Object _) => const <AffiliateRestaurantSummary>[]),
    ]);
    final pickedId = results[0] as int?;
    final savedCampus = results[2] as String?;
    final partners = results[3] as List<AffiliateRestaurantSummary>;
    // 로그인 전에는 프로필이 없다. 학교는 룰렛 전에 고른 식당의 학교로 본다.
    // 식당을 안 고르고 건너뛰었으면 식당 고르기에서 고른 대학가('전체'는 모름).
    String? campus;
    for (final r in partners) {
      if (r.id == pickedId) campus = r.campus;
    }
    if (campus == null && isKnownCampus(savedCampus)) campus = savedCampus;
    final feed = await BenefitHubSource.instance.load(campus: campus);
    if (!mounted) return;
    setState(() {
      _pickedName = results[1] as String?;
      _partners = partners;
      _campus = campus;
      _feed = feed;
      _loading = false;
    });
  }

  Widget _preview() {
    final band = _feed.academicBand(_campus, _now);
    // 로그인한 혜택 탭(HomeContent)과 같은 좌우 여백.
    final side = MediaQuery.of(context).size.width * 0.04;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (band != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DamoaAcademicBand(event: band, now: _now),
            ),
          BenefitHubSections(
            feed: _feed,
            campus: _campus,
            college: null,
            now: _now,
            // 로그인 전에는 MY(저장한 혜택)에 못 들어가므로 하트를 숨긴다.
            canSave: false,
            loading: _loading,
            onPickCollege: () {},
            wouldulikeSection: const SizedBox.shrink(),
            partners: PartnerBenefitInfo(
              restaurants: _partners,
              isInProgress: (_) => false,
              stampLabel: (_) => '',
              couponLabel: (_) => '',
              onOpen: (_) {},
              onOpenCouncilMatch: (_, __) {},
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const WouldULikeWordmark(),
                  const Spacer(),
                  if (_campus != null)
                    BenefitChip(label: _campus!, selected: false, onTap: () {}),
                ],
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: GuestSignupCard(
              pickedRestaurant: _pickedName,
              onTap: () => widget.onLogin('signup_card'),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onLogin('magazine'),
            child: SizedBox(
              height: _previewHeight,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        maxHeight: double.infinity,
                        child: ExcludeSemantics(
                          child: IgnorePointer(
                            child: ImageFiltered(
                              imageFilter:
                                  ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                              child: _preview(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // 아래로 갈수록 흰색으로 덮어 끝을 숨긴다.
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0, 0.55, 0.9],
                            colors: [
                              Color(0x00FFFFFF),
                              Color(0x66FFFFFF),
                              Colors.white,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 24,
                    right: 24,
                    top: 120,
                    child: GuestMagazineLock(
                      campus: _campus,
                      onTap: () => widget.onLogin('magazine'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // 하단 바에 가리지 않게.
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}

/// 맨 위 가입 카드. 룰렛에서 뽑은 식당이 있으면 그 쿠폰을 말한다. 닫기 없음(12/10 결정).
class GuestSignupCard extends StatelessWidget {
  const GuestSignupCard({
    super.key,
    required this.pickedRestaurant,
    required this.onTap,
  });

  final String? pickedRestaurant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final picked = pickedRestaurant?.trim();
    final hasPick = picked != null && picked.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: BenefitColors.lavender,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(hasPick ? '룰렛에서 뽑은 쿠폰' : '가입 혜택',
              style: benefitText(12, FontWeight.w700, BenefitColors.primary)),
          const SizedBox(height: 4),
          Text(
            hasPick ? '$picked 첫 쿠폰이 기다려요' : '가입하면 바로 쓰는 쿠폰이 있어요',
            style: benefitText(17, FontWeight.w800, BenefitColors.title),
          ),
          const SizedBox(height: 4),
          Text(
            hasPick ? '로그인하면 바로 지갑에 담아 드려요' : '로그인하면 혜택 매거진도 함께 열려요',
            style: benefitText(13, FontWeight.w500, BenefitColors.body),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: BenefitColors.primary,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text(hasPick ? '로그인하고 쿠폰 받기' : '로그인하고 시작하기',
                  style: benefitText(15, FontWeight.w700, Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 흐린 매거진 위 안내.
class GuestMagazineLock extends StatelessWidget {
  const GuestMagazineLock(
      {super.key, required this.campus, required this.onTap});

  final String? campus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final who = campus == null ? '우리 학교' : campus!;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
              color: Color(0x1F111827), blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: BenefitColors.lavender,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.lock_rounded,
                color: BenefitColors.primary, size: 22),
          ),
          const SizedBox(height: 12),
          Text('로그인하면 혜택 매거진을 볼 수 있어요',
              textAlign: TextAlign.center,
              style: benefitText(16, FontWeight.w800, BenefitColors.title)),
          const SizedBox(height: 6),
          Text('$who 학사 일정 · 학생회 제휴 · 대학생 혜택을\n한곳에 모아 뒀어요',
              textAlign: TextAlign.center,
              style: benefitText(13, FontWeight.w500, BenefitColors.muted,
                  height: 1.45)),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: BenefitColors.primary),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('로그인하고 보기',
                  style:
                      benefitText(14, FontWeight.w700, BenefitColors.primary)),
            ),
          ),
        ],
      ),
    );
  }
}
