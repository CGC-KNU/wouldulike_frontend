import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:new1/map_home/map_home_screen.dart';
import 'home.dart';
import 'my.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/services/deep_link_router.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/config/analytics_events.dart';
import 'package:new1/config/screen_ids.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/coupon/limited_coupon_offer_flow.dart';
import 'package:new1/widgets/liquid_glass_bottom_bar.dart';

class MainAppScreen extends StatefulWidget {
  const MainAppScreen({super.key});

  @override
  State<MainAppScreen> createState() => _MainAppScreenState();
}

class _MainAppScreenState extends State<MainAppScreen> with WidgetsBindingObserver {
  // 하단 탭: 이벤트(예전 홈) / 지도 홈(가운데, 기본) / MY. 번호는 [AppTab].
  // 시연 빌드에서 시작 탭 지정: --dart-define=DEMO_NAV=0 (0 이벤트/1 지도 홈/2 MY)
  int _selectedIndex =
      const int.fromEnvironment('DEMO_NAV', defaultValue: AppTab.home);
  static const List<String> _tabNames = <String>['event', 'home_map', 'my'];

  /// 지도 홈은 한 번 열면 살려 둔다 — 지도·시트 위치·필터가 탭을 오가도 유지되게.
  bool _mapHomeBuilt = false;
  StreamSubscription<int>? _deepLinkTabSub;
  StreamSubscription<DeepLinkTarget>? _deepLinkTargetSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final pending = DeepLinkService.instance.consumePendingTarget();
    if (pending != null) _selectedIndex = pending.tabIndex;
    _deepLinkTabSub = DeepLinkService.instance.tabStream.listen((tabIndex) {
      if (!mounted) return;
      setState(() => _selectedIndex = tabIndex);
      // 딥링크·QR 로 탭이 바뀌어도 탭 화면 기록을 남긴다(Castor QR 흐름).
      _logTabView(tabIndex);
    });
    _deepLinkTargetSub =
        DeepLinkService.instance.targetStream.listen(_onDeepLinkTarget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkTokenIfNeeded();
      _logTabView(_selectedIndex);
      if (pending != null) _openDeepLink(pending);
      LimitedCouponOfferFlow.maybePresent(context);
    });
  }

  @override
  void dispose() {
    _deepLinkTabSub?.cancel();
    _deepLinkTargetSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    ApiClient.cancelTokenRefreshTimer();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // 앱이 포그라운드로 돌아올 때 토큰 상태 확인 및 타이머 재설정
      _checkTokenIfNeeded();
      LimitedCouponOfferFlow.maybePresent(context);
    } else if (state == AppLifecycleState.paused) {
      // 백그라운드로 갈 때 타이머 취소 (배터리 절약)
      ApiClient.cancelTokenRefreshTimer();
    }
  }

  /// 토큰이 필요하면 확인하고 갱신
  Future<void> _checkTokenIfNeeded() async {
    try {
      await ApiClient.ensureTokenValid();
      // 토큰 갱신 타이머 재설정
      await ApiClient.scheduleTokenRefresh();
    } catch (e) {
      // 토큰 갱신 실패는 조용히 처리 (API 요청 시 다시 시도됨)
      debugPrint('[MainAppScreen] Token validation error: $e');
    }
  }

  void _onDeepLinkTarget(DeepLinkTarget target) {
    if (!mounted) return;
    _popToThisRoute();
    setState(() => _selectedIndex = target.tabIndex);
    _logTabView(target.tabIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _openDeepLink(target);
      // 앱이 이미 포그라운드인 채로 딥링크(푸시 탭 등)를 받은 경우.
      // 화·목 골라받기처럼 쿠폰 탭 진입 시 바로 보여야 하는 오퍼를 놓치지 않게
      // 콜드 스타트·앱 재개 때와 같이 여기서도 다시 확인한다.
      if (mounted) LimitedCouponOfferFlow.maybePresent(context);
    });
  }

  void _popToThisRoute() {
    final here = ModalRoute.of(context);
    if (here == null) return;
    Navigator.of(context).popUntil((route) => route == here);
  }

  Future<void> _openDeepLink(DeepLinkTarget target) {
    return DeepLinkRouter.open(context, target);
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
    _logTabView(index);
  }

  void _logTabView(int index) {
    // 탭은 라우트가 아니라 자동 screen_view 가 없다. 화면 ID 로 직접 남긴다.
    // 지도 홈은 시트 안 탭(식당·내 지갑)까지 스스로 남긴다.
    const tabScreens = {
      AppTab.event: ScreenIds.event,
      AppTab.my: ScreenIds.my,
    };
    final screenId = tabScreens[index];
    if (screenId != null) AnalyticsLogger.logScreen(screenId);
    final tabName =
        index >= 0 && index < _tabNames.length ? _tabNames[index] : 'unknown';
    AnalyticsLogger.logEvent(
      AnalyticsEvents.tabView,
      parameters: {
        'tab_index': index,
        'tab_name': tabName,
      },
    );
  }

  /// 이벤트·MY 는 예전처럼 탭에 들어올 때마다 새로 그린다(들어올 때 새 데이터).
  Widget _buildSideScreen() {
    switch (_selectedIndex) {
      case AppTab.event:
        return const HomeContent();
      case AppTab.my:
        return const MyScreen();
      default:
        return const SizedBox.shrink();
    }
  }

  /// 지도 홈은 상태바 뒤까지 지도를 깐다(SafeArea 없음). 다른 탭은 그 위에 덮는다.
  Widget _buildBody() {
    final onMapHome = _selectedIndex == AppTab.home;
    if (onMapHome) _mapHomeBuilt = true;
    return Stack(
      children: [
        if (_mapHomeBuilt)
          Positioned.fill(
            child: Offstage(
              offstage: !onMapHome,
              child: TickerMode(
                enabled: onMapHome,
                child: const MapHomeScreen(),
              ),
            ),
          ),
        if (!onMapHome)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.white,
              child: SafeArea(
                top: true,
                bottom: false,
                child: _buildSideScreen(),
              ),
            ),
          ),
      ],
    );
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
    // 선택된 탭: 기존 남색 유지, 미선택 탭: 좀 더 투명하게 표시
    const Color selectedColor = Color(0xFF312E81);
    const Color unselectedColor = Color(0x999CA3AF); // 기존 색상에서 알파(투명도)만 낮춤
    const TextStyle selectedLabelStyle = TextStyle(
      fontFamily: 'Pretendard',
      fontWeight: FontWeight.w600,
      fontSize: 11.5,
      height: 1.5,
      letterSpacing: -0.2,
    );
    const TextStyle unselectedLabelStyle = TextStyle(
      fontFamily: 'Pretendard',
      fontWeight: FontWeight.w500,
      fontSize: 11.0,
      height: 1.5,
      letterSpacing: -0.2,
    );

    return Scaffold(
      extendBody: true,
      // 지도 홈은 키보드가 올라와도 지도·시트 비율을 그대로 둔다(검색창은 맨 위라 가리지 않는다).
      resizeToAvoidBottomInset: _selectedIndex != AppTab.home,
      body: _buildBody(),
      bottomNavigationBar: LiquidGlassBottomBar(
        // 탭이 셋이라 좌우 폭을 줄였다.
        widthFactor: 0.72,
        maxWidth: 400,
        tabs: const [
          LiquidGlassTab(
            label: '이벤트',
            assetPath: 'assets/images/nav_event.svg',
          ),
          LiquidGlassTab(
            label: '홈',
            assetPath: 'assets/images/nav_map.svg',
          ),
          LiquidGlassTab(
            label: 'MY',
            assetPath: 'assets/images/my.svg',
          ),
        ],
        selectedIndex: _selectedIndex,
        onTap: _onItemTapped,
        iconBuilder: _navIcon,
        selectedColor: selectedColor,
        unselectedColor: unselectedColor,
        selectedLabelStyle: selectedLabelStyle,
        unselectedLabelStyle: unselectedLabelStyle,
      ),
    );
  }
}