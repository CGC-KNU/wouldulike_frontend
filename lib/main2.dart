import 'partner/partner_access_controller.dart';
import 'partner/partner_shell.dart';
import 'services/app_session.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:new1/map_home/map_home_screen.dart';
import 'home.dart';
import 'consent/consent_screens.dart';
import 'consent/consent_service.dart';
import 'my.dart';
import 'popup/home_popups.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/services/deep_link_router.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/config/analytics_events.dart';
import 'package:new1/config/screen_ids.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/coupon/limited_coupon_offer_flow.dart';
import 'package:new1/widgets/liquid_glass_bottom_bar.dart';
import 'package:new1/benefit_hub/benefit_hub_source.dart';

class MainAppScreen extends StatefulWidget {
  const MainAppScreen({
    super.key,
    this.partnerAccess,
    this.autoEnterPartner = true,
    this.signupGate,
  });

  /// 매장이 붙은 계정이면 열자마자 파트너 모드로 들어갈지.
  final bool autoEnterPartner;

  /// 학생용 가입(닉네임·학교)을 아직 안 한 사장님이면, 일반 모드를 처음 쓸 때 보여 줄 화면.
  final Widget? signupGate;

  final PartnerAccessController? partnerAccess;

  @override
  State<MainAppScreen> createState() => _MainAppScreenState();
}

class _MainAppScreenState extends State<MainAppScreen>
    with WidgetsBindingObserver {
  // 하단 탭: 이벤트(예전 홈) / 지도 홈(가운데, 기본) / MY. 번호는 [AppTab].
  // 시연 빌드에서 시작 탭 지정: --dart-define=DEMO_NAV=0 (0 이벤트/1 지도 홈/2 MY)
  int _selectedIndex =
      const int.fromEnvironment('DEMO_NAV', defaultValue: AppTab.home);
  static const List<String> _tabNames = <String>['event', 'home_map', 'my'];

  /// 지도 홈은 한 번 열면 살려 둔다 — 지도·시트 위치·필터가 탭을 오가도 유지되게.
  bool _mapHomeBuilt = false;

  late final _partnerAccess = widget.partnerAccess ?? PartnerAccessController();
  bool _enteringPartner = false;
  bool _partnerRouteOpen = false;
  bool _initializingMode = true;

  /// 로그인된 채로 업데이트한 사장님에게 파트너 모드보다 먼저 받을 동의(2.7.1).
  ConsentState? _ownerConsent;
  Completer<void>? _ownerConsentDone;
  bool _consentNoticeRunning = false;
  final _partnerShellKey = GlobalKey<PartnerShellState>();
  DeepLinkTarget? _queuedDeepLink;
  bool _handlingDeepLink = false;
  int _navigationGeneration = 0;
  void _partnerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _enterPartner({bool revalidate = true}) async {
    if (_enteringPartner || _partnerRouteOpen) return;
    _enteringPartner = true;
    final revision = AppSession.revision.value;
    final navigation = _navigationGeneration;
    try {
      final allowed = revalidate
          ? await _partnerAccess.check(quiet: true)
          : _partnerAccess.isOwner;
      if (!allowed ||
          !mounted ||
          revision != AppSession.revision.value ||
          navigation != _navigationGeneration) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route == null || !route.isCurrent) return;
      // MainScreen replaces the splash route. A fast owner response can arrive
      // during that route's zoom/snapshot transition; wait before pushing again.
      await _waitForEntryTransition(route);
      if (!mounted ||
          !route.isCurrent ||
          !_partnerAccess.isOwner ||
          revision != AppSession.revision.value ||
          navigation != _navigationGeneration) {
        return;
      }
      _partnerRouteOpen = true;
      // 사장님 모드에서 돌아오면 '파트너' 스위치가 있는 지도 홈(로고 줄 오른쪽)에 둔다.
      _selectedIndex = AppTab.home;
      AnalyticsLogger.logEvent(AnalyticsEvents.partnerModeEnter);
      await Navigator.of(context).push(MaterialPageRoute<void>(
          allowSnapshotting: false,
          builder: (_) =>
              PartnerShell(key: _partnerShellKey, access: _partnerAccess)));
    } finally {
      final wasOpen = _partnerRouteOpen;
      _enteringPartner = false;
      _partnerRouteOpen = false;
      if (mounted && wasOpen && widget.signupGate != null) {
        _openSignupGate();
      } else if (mounted && (wasOpen || !_initializingMode)) {
        // A cancelled link can supersede _initializeMode while this route is
        // open. Returning from partner mode must still finish initialization.
        setState(() => _initializingMode = false);
        _logTabView(_selectedIndex);
        _presentGeneralOffers();
      }
    }
  }

  /// MY 의 '파트너 모드' 진입 시도. 점주가 아니어도 누를 수 있고, 권한을 새로 확인한 뒤
  /// 점주면 바로 들어간다. 결과를 돌려줘서 MY 가 로그인 안내·점주 전용 안내를 띄운다.
  Future<PartnerAccess> _tryEnterPartner() async {
    final allowed = await _partnerAccess.check();
    final result = !mounted
        ? PartnerAccess.unavailable
        : allowed
            ? PartnerAccess.owner
            : switch (_partnerAccess.state) {
                PartnerAccess.signedOut => PartnerAccess.signedOut,
                PartnerAccess.nonOwner => PartnerAccess.nonOwner,
                _ => PartnerAccess.unavailable,
              };
    AnalyticsLogger.logEvent(
      AnalyticsEvents.partnerModeEntryTry,
      parameters: {
        AnalyticsEvents.paramResult: switch (result) {
          PartnerAccess.owner => 'owner',
          PartnerAccess.nonOwner => 'non_owner',
          PartnerAccess.signedOut => 'signed_out',
          _ => 'unavailable',
        },
      },
    );
    if (result == PartnerAccess.owner) {
      // 사장님 화면이 닫힐 때까지 기다리지 않는다 — MY 의 로딩 표시는 바로 끝낸다.
      unawaited(_enterPartner(revalidate: false));
    }
    return result;
  }

  bool _signupGateOpened = false;

  /// 이 화면을 가입 화면으로 바꾼다. 로그아웃·탈퇴로 이미 걷힌 화면이면 아무것도 하지 않는다.
  void _openSignupGate() {
    final route = ModalRoute.of(context);
    if (_signupGateOpened || route == null || !route.isActive) return;
    _signupGateOpened = true;
    Navigator.of(context).replace(
      oldRoute: route,
      newRoute: MaterialPageRoute<void>(builder: (_) => widget.signupGate!),
    );
  }

  Future<void> _waitForEntryTransition(ModalRoute<dynamic> route) async {
    final animation = route.animation;
    if (animation == null || animation.status == AnimationStatus.completed) {
      return;
    }
    final finished = Completer<void>();
    void onStatus(AnimationStatus status) {
      if ((status == AnimationStatus.completed ||
              status == AnimationStatus.dismissed) &&
          !finished.isCompleted) {
        finished.complete();
      }
    }

    animation.addStatusListener(onStatus);
    try {
      await Future.any<void>([
        finished.future,
        route.completed.then<void>((_) {}),
      ]);
    } finally {
      animation.removeStatusListener(onStatus);
    }
  }

  Future<void> _initializeMode(DeepLinkTarget? pending) async {
    final navigation = _navigationGeneration;
    final owner = _partnerAccess.isOwner || await _partnerAccess.check();
    if (!mounted || navigation != _navigationGeneration) return;
    // An explicit destination keeps its existing deep-link behavior. Otherwise
    // enter once per app screen; periodic checks must not undo a manual switch.
    // 붙은 매장 없이 '모든 매장 계정'(팀)만인 경우는 자동으로 들이지 않는다 — MY 에서 들어간다.
    if (owner &&
        widget.autoEnterPartner &&
        (pending == null || widget.signupGate != null) &&
        _partnerAccess.stores.isNotEmpty) {
      final consent = await ConsentService.pending();
      if (!mounted || navigation != _navigationGeneration) return;
      if (consent != null) {
        await _askOwnerConsent(consent);
        if (!mounted || navigation != _navigationGeneration) return;
      }
      await _enterPartner(revalidate: false);
    }
    if (!mounted || navigation != _navigationGeneration) return;
    if (widget.signupGate != null) return _openSignupGate();
    setState(() => _initializingMode = false);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || navigation != _navigationGeneration) return;
      _logTabView(_selectedIndex);
      if (pending != null) {
        // 링크로 연 매장 상세가 안내 창을 가리지 않게 먼저 묻는다.
        await _presentConsentNotice();
        if (!mounted || navigation != _navigationGeneration) return;
        // 안내 창에서 로그아웃했다 — 이 화면은 이미 걷혔고, 열면 로그인 화면 위에 겹친다.
        if (ModalRoute.of(context)?.isActive != true) return;
        await _openDeepLink(pending);
      }
      _presentGeneralOffers();
    });
  }

  Future<void> _askOwnerConsent(ConsentState state) {
    final done = _ownerConsentDone = Completer<void>();
    setState(() => _ownerConsent = state);
    return done.future;
  }

  void _finishOwnerConsent() {
    setState(() => _ownerConsent = null);
    _ownerConsentDone?.complete();
    _ownerConsentDone = null;
  }

  /// 아직 동의하지 않은 기존 회원에게 안내 창을 띄운다. 띄웠으면 true.
  Future<bool> _presentConsentNotice() async {
    if (_consentNoticeRunning) return true;
    if (ConsentService.settled) return false;
    _consentNoticeRunning = true;
    try {
      final state = await ConsentService.pending();
      if (state == null ||
          !mounted ||
          _initializingMode ||
          _partnerRouteOpen ||
          ModalRoute.of(context)?.isCurrent != true) {
        return false;
      }
      await showConsentNotice(context, state,
          storeNames: [for (final s in _partnerAccess.stores) s.name]);
      return true;
    } finally {
      _consentNoticeRunning = false;
    }
  }

  void _presentGeneralOffers() {
    if (!mounted || _initializingMode || _partnerRouteOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // 안내 창을 띄운 직후에는 홈 팝업을 겹쳐 띄우지 않는다.
      if (await _presentConsentNotice()) return;
      if (mounted &&
          !_initializingMode &&
          !_partnerRouteOpen &&
          ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_presentNoticeThenOffers());
      }
    });
  }

  /// 약관 안내 → 쿠폰 안내 순서. 한 번에 하나만 띄운다.
  Future<void> _presentNoticeThenOffers() async {
    bool isFree() =>
        mounted &&
        !_initializingMode &&
        !_partnerRouteOpen &&
        ModalRoute.of(context)?.isCurrent == true;
    if (_selectedIndex == AppTab.home &&
        await PolicyNoticeFlow.maybePresent(context,
            canShow: () => isFree() && _selectedIndex == AppTab.home)) {
      return;
    }
    if (!mounted || !isFree()) return;
    LimitedCouponOfferFlow.maybePresent(context);
  }

  StreamSubscription<int>? _deepLinkTabSub;
  StreamSubscription<DeepLinkTarget>? _deepLinkTargetSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _partnerAccess.addListener(_partnerChanged);
    _partnerAccess.start();
    final pending = DeepLinkService.instance.consumePendingTarget();
    if (pending != null) _selectedIndex = pending.tabIndex;
    _deepLinkTabSub = DeepLinkService.instance.tabStream.listen((tabIndex) {
      if (!mounted) return;
      DeepLinkService.instance.acknowledgeTab(tabIndex);
      if (_partnerRouteOpen) {
        // 사장님 모드 위에서 탭 이동 요청이 오면 나가기 확인을 거치도록 목적지로 바꾼다.
        // 지도 홈은 openWallet/openRestaurants 가 먼저 남긴 시트 탭을 따른다.
        final service = DeepLinkService.instance;
        final DeepLinkTarget? target = switch (tabIndex) {
          AppTab.event => const DeepLinkTarget(screen: DeepLinkScreen.home),
          AppTab.home =>
            service.pendingHomeSheetTab.value == HomeSheetTab.wallet
                ? DeepLinkTarget(
                    screen: DeepLinkScreen.wallet,
                    walletTabIndex: service.pendingWalletTab.value)
                : const DeepLinkTarget(screen: DeepLinkScreen.restaurants),
          AppTab.my => const DeepLinkTarget(screen: DeepLinkScreen.my),
          _ => null,
        };
        if (target != null) _onDeepLinkTarget(target);
        return;
      }
      setState(() => _selectedIndex = tabIndex);
      // 딥링크·QR 로 탭이 바뀌어도 탭 화면 기록을 남긴다(Castor QR 흐름).
      _logTabView(tabIndex);
    });
    _deepLinkTargetSub =
        DeepLinkService.instance.targetStream.listen(_onDeepLinkTarget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_checkTokenIfNeeded());
      unawaited(_initializeMode(pending));
    });
  }

  @override
  void dispose() {
    _partnerAccess.removeListener(_partnerChanged);
    if (widget.partnerAccess == null) _partnerAccess.dispose();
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
      _presentGeneralOffers();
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
    _navigationGeneration++;
    _queuedDeepLink = target;
    if (!_handlingDeepLink) unawaited(_handleQueuedDeepLinks());
  }

  Future<void> _handleQueuedDeepLinks() async {
    _handlingDeepLink = true;
    try {
      while (mounted && _queuedDeepLink != null) {
        var target = _queuedDeepLink!;
        _queuedDeepLink = null;
        final allowed = await (_partnerShellKey.currentState?.confirmExit() ??
            Future.value(true));
        if (!mounted) return;
        // Coalesce links received while the same discard dialog is open.
        target = _queuedDeepLink ?? target;
        _queuedDeepLink = null;
        DeepLinkService.instance.acknowledgeTarget(target, cancelled: !allowed);
        if (!allowed) continue;
        final navigation = _navigationGeneration;
        _popToThisRoute();
        setState(() {
          _initializingMode = false;
          _selectedIndex = target.tabIndex;
        });
        DeepLinkService.instance.activateTarget(target);
        _logTabView(target.tabIndex);
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || navigation != _navigationGeneration) return;
          await _openDeepLink(target);
          _presentGeneralOffers();
        });
      }
    } finally {
      _handlingDeepLink = false;
    }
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
        // 파트너 모드 스위치는 이벤트 탭이 아니라 지도 홈 로고 줄 오른쪽에 있다.
        return const HomeContent();
      case AppTab.my:
        return MyScreen(
          onTryPartnerMode: _tryEnterPartner,
          isPartner: _partnerAccess.isOwner,
          partnerStores: _partnerAccess.stores,
        );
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
                child: MapHomeScreen(
                  onEnterPartner: _partnerAccess.isOwner
                      ? () => unawaited(_enterPartner())
                      : null,
                ),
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
    if (_initializingMode) {
      final consent = _ownerConsent;
      if (consent != null) {
        return OwnerConsentScreen(
          state: consent,
          onDone: _finishOwnerConsent,
          storeNames: [for (final s in _partnerAccess.stores) s.name],
        );
      }
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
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
        tabs: [
          // 혜택 탭(준비 단계): 켜졌을 때만 이름과 아이콘이 바뀐다. tab_name 은 'event' 그대로(지표 연속).
          LiquidGlassTab(
            label: BenefitTab.enabled ? BenefitTab.label : '이벤트',
            assetPath: BenefitTab.enabled
                ? BenefitTab.iconAsset
                : 'assets/images/nav_event.svg',
          ),
          const LiquidGlassTab(
            label: '홈',
            assetPath: 'assets/images/nav_map.svg',
          ),
          const LiquidGlassTab(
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
