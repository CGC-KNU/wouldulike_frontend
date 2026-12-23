import 'dart:async';
import 'dart:math' as math;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';

import '../affiliate_benefits_screen.dart';
import '../config/analytics_events.dart';
import '../config/map_config.dart';
import '../config/screen_ids.dart';
import '../coupon_list_screen.dart';
import '../data/campus_options.dart';
import '../services/deep_link_service.dart';
import '../services/user_service.dart';
import '../utils/analytics_logger.dart';
import '../utils/location_helper.dart';
import '../wallet/wallet_screen.dart';
import 'map_marker_icons.dart';
import 'map_top_bar.dart';
import 'restaurant_filter_controller.dart';
import 'store_preview_card.dart';
import '../widgets/content_width.dart';

/// 가운데 홈 탭: 네이버 지도 위에 우주라이크 제휴 식당을 찍고, 아래 시트에
/// [식당 | 내 지갑] 두 탭을 둔다.
///
/// 시트는 [DraggableScrollableSheet] 세 단(접힘·기본·펼침)에 붙는다(snap).
/// - 식당 탭: 목록이 시트의 스크롤 컨트롤러를 쓰므로 목록을 끌어도 시트가 움직인다.
/// - 내 지갑 탭: 안쪽에 쿠폰·스탬프·마일리지 탭이 각자 스크롤하므로 시트 머리(손잡이·탭)로 끈다.
///   고르면 시트를 끝까지 올린다.
/// 펼침은 상단 검색·칩 줄 바로 아래에서 멈춰, 목록을 보면서도 필터를 바꿀 수 있다.
class MapHomeScreen extends StatefulWidget {
  const MapHomeScreen({super.key, this.onEnterPartner});

  /// 사장님 계정일 때만 — 로고 줄 오른쪽 '파트너 모드' 스위치. null 이면 스위치를 숨긴다.
  final VoidCallback? onEnterPartner;

  @override
  State<MapHomeScreen> createState() => _MapHomeScreenState();
}

class _MapHomeScreenState extends State<MapHomeScreen> {
  /// 기본 시트 비율. 네이버 지도(42%)보다 지도를 넓게 — 시트 윗변이 화면의 65% 지점(시트 35%).
  static const double _kMidFraction = 0.35;

  /// 시트 머리(손잡이 + [식당|내 지갑] 탭) 높이.
  static const double _kSheetHeaderHeight = 74;
  static const double _kDefaultZoom = 15;

  final _filters = RestaurantFilterController();
  final _sheet = DraggableScrollableController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _icons = MapMarkerIcons();

  /// 시트가 차지하는 비율(0~1). 현재 위치 버튼·미리보기 카드만 이 값을 따라 움직인다.
  final ValueNotifier<double> _extent = ValueNotifier(_kMidFraction);

  NaverMapController? _map;
  bool _iconsReady = false;
  HomeSheetTab _sheetTab = HomeSheetTab.restaurants;
  bool _walletBuilt = false;
  int? _selectedId;

  final Map<int, NClusterableMarker> _markers = {};
  final Map<int, String> _markerSignatures = {};
  bool _syncingMarkers = false;
  bool _syncAgain = false;

  LatLon? _startTarget;

  /// 검색창에서 확정한 검색어. 그 결과가 도착하면 카메라를 맞추고 비운다.
  String? _pendingFitQuery;

  // 시트 단계(비율). build 에서 화면 크기로 다시 계산한다.
  double _minSize = 0.18;
  double _midSize = _kMidFraction;
  double _maxSize = 0.8;

  /// 평소(식당 탭) 최대 높이 — 상단 검색·칩 줄 바로 아래.
  double _restMax = 0.8;

  /// 내 지갑 탭은 검색바까지 덮고 화면 끝까지 올라간다(최대 높이 1.0).
  bool _allowFull = false;

  /// 화면 끝까지 올렸을 때 시트 안에 둘 상태바 높이.
  double _statusBarInset = 0;
  double _height = 800;

  @override
  void initState() {
    super.initState();
    _filters.stores.addListener(_onStoresChanged);
    _filters.publishedQuery.addListener(_maybeFitResults);
    _filters.campusPicked.addListener(_onCampusPicked);
    _filters.addListener(_syncSearchText);
    DeepLinkService.instance.pendingHomeSheetTab
        .addListener(_consumePendingSheetTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumePendingSheetTab();
      AnalyticsLogger.logScreen(ScreenIds.homeMap);
    });
    unawaited(_initLocation());
  }

  @override
  void dispose() {
    DeepLinkService.instance.pendingHomeSheetTab
        .removeListener(_consumePendingSheetTab);
    _filters.stores.removeListener(_onStoresChanged);
    _filters.publishedQuery.removeListener(_maybeFitResults);
    _filters.campusPicked.removeListener(_onCampusPicked);
    _filters.removeListener(_syncSearchText);
    _filters.dispose();
    _sheet.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _extent.dispose();
    super.dispose();
  }

  // ───────────────────────── 위치 ─────────────────────────

  /// 시작 위치: 현재 위치 → (권한 없음) 프로필 대학가 중심 → 앱 기본 좌표.
  Future<void> _initLocation() async {
    String? campus;
    try {
      final profile = await UserService.fetchCurrentUserProfile();
      campus = profile?['campus']?.toString();
    } catch (_) {}
    final fallback = LocationHelper.fallbackFor(campus).$1;
    if (mounted && _startTarget == null) {
      setState(() => _startTarget = fallback);
      _moveCamera(fallback, animate: false);
    }

    final here = await LocationHelper.getCurrentLatLon();
    if (!mounted || here == null) return;
    _filters.userLocation = here;
    _showMyLocation(here);
    _moveCamera(here, animate: false);
  }

  Future<void> _onLocatePressed() async {
    final here = await LocationHelper.getCurrentLatLon();
    AnalyticsLogger.logEvent(
      AnalyticsEvents.mapLocateClick,
      parameters: {'granted': here != null},
    );
    if (!mounted) return;
    if (here == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('위치 권한을 허용하면 내 주변 우주라이크 식당을 볼 수 있어요.'),
            action: SnackBarAction(
              label: '설정',
              onPressed: () =>
                  AppSettings.openAppSettings(type: AppSettingsType.location),
            ),
          ),
        );
      return;
    }
    _filters.userLocation = here;
    _showMyLocation(here);
    _moveCamera(here, zoom: _kDefaultZoom);
  }

  void _showMyLocation(LatLon here) {
    final map = _map;
    if (map == null) return;
    map.getLocationOverlay()
      ..setPosition(NLatLng(here.lat, here.lon))
      ..setIsVisible(true);
  }

  void _moveCamera(LatLon target, {double? zoom, bool animate = true}) {
    final map = _map;
    if (map == null) {
      _startTarget = target;
      return;
    }
    final update = NCameraUpdate.scrollAndZoomTo(
      target: NLatLng(target.lat, target.lon),
      zoom: zoom,
    );
    if (animate) {
      update.setAnimation(duration: const Duration(milliseconds: 450));
    } else {
      update.setAnimation(duration: Duration.zero);
    }
    unawaited(map.updateCamera(update));
  }

  void _zoomBy(double delta) {
    final map = _map;
    if (map == null) return;
    final update = NCameraUpdate.zoomBy(delta)
      ..setAnimation(duration: const Duration(milliseconds: 250));
    unawaited(map.updateCamera(update));
  }

  void _onCampusPicked() {
    final campus = _filters.campusPicked.value;
    final center = campus == null ? null : kCampusCenters[campus];
    if (center == null) return;
    _clearSelection();
    _moveCamera(LatLon(center.$1, center.$2), zoom: 14.5);
  }

  // ───────────────────────── 마커 ─────────────────────────

  Future<void> _onMapReady(NaverMapController controller) async {
    _map = controller;
    final start = _startTarget;
    if (start != null) _moveCamera(start, animate: false);
    final here = _filters.userLocation;
    if (here != null) _showMyLocation(here);
    await _icons.warmUp(context);
    _iconsReady = true;
    await _syncMarkers();
  }

  void _onStoresChanged() => unawaited(_syncMarkers());

  /// 목록이 내보낸 결과([RestaurantFilterController.stores])에 맞춰 마커를 더하고 뺀다.
  Future<void> _syncMarkers() async {
    final map = _map;
    if (map == null || !_iconsReady || !mounted) return;
    if (_syncingMarkers) {
      _syncAgain = true;
      return;
    }
    _syncingMarkers = true;
    try {
      do {
        _syncAgain = false;
        final stores = _filters.stores.value;
        final nextIds = {for (final s in stores) s.id};

        for (final id in _markers.keys.toList()) {
          if (nextIds.contains(id)) continue;
          final marker = _markers.remove(id)!;
          _markerSignatures.remove(id);
          await map.deleteOverlay(marker.info);
        }

        final toAdd = <NAddableOverlay>{};
        for (final store in stores) {
          final signature = store.signature;
          if (_markerSignatures[store.id] == signature) continue;
          final old = _markers.remove(store.id);
          if (old != null) await map.deleteOverlay(old.info);
          if (!mounted) return;
          final marker = await _buildMarker(store);
          _markers[store.id] = marker;
          _markerSignatures[store.id] = signature;
          toAdd.add(marker);
        }
        if (toAdd.isNotEmpty) {
          await map.addOverlayAll(toAdd);
          // 검색 결과 1곳을 고른 직후처럼 마커보다 선택이 먼저 오면 아이콘을 다시 맞춘다.
          if (_selectedId != null && _markers.containsKey(_selectedId)) {
            await _refreshMarkerIcon(_selectedId);
          }
        }

        if (_selectedId != null && !nextIds.contains(_selectedId)) {
          if (mounted) setState(() => _selectedId = null);
        }
      } while (_syncAgain && mounted);
    } catch (e) {
      debugPrint('[MapHome] 마커 동기화 실패: $e');
    } finally {
      _syncingMarkers = false;
    }
  }

  Future<NClusterableMarker> _buildMarker(MapStore store) async {
    final icon = await _icons.iconFor(
      context,
      store.benefit,
      selected: store.id == _selectedId,
      favorite: store.isFavorite,
    );
    final r = store.restaurant;
    final marker = NClusterableMarker(
      id: 'store_${store.id}',
      position: NLatLng(r.lat!, r.lng!),
      icon: icon,
      anchor: const NPoint(0.5, 1),
      caption: NOverlayCaption(
        text: r.name,
        textSize: 11.5,
        color: const Color(0xFF111827),
        haloColor: Colors.white,
        minZoom: 15,
      ),
      isHideCollidedCaptions: true,
      tags: {'benefit': store.benefit.name},
    );
    marker.setOnTapListener((_) => _selectStore(store.id));
    return marker;
  }

  void _applyClusterMarker(NClusterInfo info, NClusterMarker marker) {
    final bubble = _icons.cluster;
    if (bubble != null) marker.setIcon(bubble);
    marker
      ..setCaption(NOverlayCaption(
        text: '${info.size}',
        textSize: 13,
        color: Colors.white,
        haloColor: Colors.transparent,
      ))
      ..setCaptionAligns(const [NAlign.center]);
  }

  MapStore? get _selectedStore {
    final id = _selectedId;
    if (id == null) return null;
    for (final s in _filters.stores.value) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> _selectStore(int id,
      {double? zoom, String source = 'marker'}) async {
    final store = _filters.stores.value.where((s) => s.id == id).firstOrNull;
    if (store == null) return;
    AnalyticsLogger.logEvent(
      AnalyticsEvents.mapMarkerClick,
      parameters: {
        AnalyticsEvents.paramRestaurantId: id,
        AnalyticsEvents.paramRestaurantName: store.restaurant.name,
        'benefit': store.benefit.name,
        'source': source,
      },
    );
    final previous = _selectedId;
    setState(() => _selectedId = id);
    await _refreshMarkerIcon(previous);
    await _refreshMarkerIcon(id);
    _animateSheetTo(_minSize);
    _moveCamera(
      LatLon(store.restaurant.lat!, store.restaurant.lng!),
      zoom: zoom,
    );
  }

  void _clearSelection() {
    final previous = _selectedId;
    if (previous == null) return;
    setState(() => _selectedId = null);
    unawaited(_refreshMarkerIcon(previous));
  }

  Future<void> _refreshMarkerIcon(int? id) async {
    if (id == null) return;
    final marker = _markers[id];
    final store = _filters.stores.value.where((s) => s.id == id).firstOrNull;
    if (marker == null || store == null || !mounted) return;
    final icon = await _icons.iconFor(
      context,
      store.benefit,
      selected: id == _selectedId,
      favorite: store.isFavorite,
    );
    marker.setIcon(icon);
    // 고른 마커가 묶음·다른 마커에 가려지지 않게 위로 올린다.
    marker.setGlobalZIndex(id == _selectedId ? 300000 : 200000);
  }

  void _openSelectedDetail() {
    final store = _selectedStore;
    if (store == null) return;
    AnalyticsLogger.logEvent(
      AnalyticsEvents.mapPreviewClick,
      parameters: {AnalyticsEvents.paramRestaurantId: store.id},
    );
    _switchSheetTab(HomeSheetTab.restaurants, expand: false);
    _filters.requestDetail(store.id);
  }

  /// 검색 결과로 카메라를 옮긴다. 방금 확정한 검색어의 결과가 지도에 도착했을 때 한 번만.
  /// - 1곳: 그 매장으로 확대해 이동하고 마커를 골라 미리보기 카드를 띄운다.
  /// - 여러 곳(같은 대학가의 비슷한 이름 등): 모두 화면에 들어오게 맞추고 시트를 기본 높이로.
  ///   대학가를 골라 두었으면 서버 검색이 이미 그 대학가로 좁혀 준다.
  void _maybeFitResults() {
    final pending = _pendingFitQuery;
    if (pending == null || _map == null) return;
    if (_filters.publishedQuery.value != pending) return; // 아직 이 검색어의 결과가 아니다
    _pendingFitQuery = null;
    final stores = _filters.stores.value;
    if (stores.isEmpty) return; // 결과 없음은 목록의 빈 화면이 안내한다

    if (stores.length == 1) {
      unawaited(_selectStore(stores.first.id, zoom: 16.5, source: 'search'));
      return;
    }

    final points = stores
        .map((s) => NLatLng(s.restaurant.lat!, s.restaurant.lng!))
        .toList();
    _animateSheetTo(_midSize);
    final bounds = NLatLngBounds.from(points);
    // 몇 십 m 안에 몰려 있으면 fitBounds 가 최대 배율까지 당긴다 — 가운데로 적당히 확대만.
    final span = LocationHelper.distanceMeters(
      LatLon(bounds.southWest.latitude, bounds.southWest.longitude),
      LatLon(bounds.northEast.latitude, bounds.northEast.longitude),
    );
    if (span < 150) {
      _moveCamera(
        LatLon(
          (bounds.southWest.latitude + bounds.northEast.latitude) / 2,
          (bounds.southWest.longitude + bounds.northEast.longitude) / 2,
        ),
        zoom: 17,
      );
      return;
    }
    final update = NCameraUpdate.fitBounds(
      bounds,
      padding: const EdgeInsets.fromLTRB(48, 56, 48, 56),
    )..setAnimation(duration: const Duration(milliseconds: 450));
    unawaited(_map!.updateCamera(update));
  }

  // ───────────────────────── 검색 ─────────────────────────

  /// 빈 결과 화면의 '필터 초기화' 등으로 검색어가 바뀌면 검색창도 맞춘다.
  void _syncSearchText() {
    if (_searchController.text != _filters.searchQuery) {
      _searchController.value = TextEditingValue(
        text: _filters.searchQuery,
        selection: TextSelection.collapsed(offset: _filters.searchQuery.length),
      );
    }
  }

  void _onSearchSubmitted(String value) {
    _filters.searchQuery = value;
    _searchFocus.unfocus();
    _clearSelection();
    final query = value.trim();
    _pendingFitQuery = query.isEmpty ? null : query;
    _switchSheetTab(HomeSheetTab.restaurants, expand: false);
    // 지도에서 결과를 볼 수 있게 시트를 기본 높이로(결과가 1곳이면 카드와 함께 접힌다).
    if (query.isNotEmpty) _animateSheetTo(_midSize);
    // 같은 검색어를 다시 확정해 결과가 그대로면 새 알림이 오지 않으니 바로 맞춘다.
    _maybeFitResults();
  }

  void _openCoupons() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const CouponListScreen(source: 'home'),
      ),
    );
  }

  // ───────────────────────── 시트 ─────────────────────────

  void _consumePendingSheetTab() {
    final tab = DeepLinkService.instance.pendingHomeSheetTab.value;
    if (tab == null || !mounted) return;
    DeepLinkService.instance.pendingHomeSheetTab.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _switchSheetTab(tab, expand: true, log: false);
    });
  }

  void _switchSheetTab(HomeSheetTab tab,
      {bool expand = true, bool log = true}) {
    if (log && tab != _sheetTab) {
      AnalyticsLogger.logEvent(
        AnalyticsEvents.homeSheetTabClick,
        parameters: {'tab': tab.name},
      );
    }
    if (tab != _sheetTab || (tab == HomeSheetTab.wallet && !_allowFull)) {
      setState(() {
        _sheetTab = tab;
        if (tab == HomeSheetTab.wallet) {
          _walletBuilt = true;
          _allowFull = true;
        }
      });
      AnalyticsLogger.logScreen(
        tab == HomeSheetTab.restaurants
            ? ScreenIds.storeList
            : ScreenIds.walletCoupon,
      );
    }
    if (tab == HomeSheetTab.restaurants) {
      unawaited(_leaveFullScreen(expand: expand));
      return;
    }
    if (!expand) return;
    // 최대 높이를 1.0 으로 넓힌 빌드가 끝난 뒤에 끝까지 올린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sheetTab != HomeSheetTab.wallet) return;
      _animateSheetTo(1.0, duration: const Duration(milliseconds: 420));
    });
  }

  /// 식당 탭으로. 내 지갑(화면 가득)에서 오면 먼저 검색바 아래 높이로 내려온 뒤 최대 높이를
  /// 되돌린다(반대로 하면 시트가 한 프레임에 뚝 잘린다).
  Future<void> _leaveFullScreen({required bool expand}) async {
    // 탭을 바꾼 직후에는 컨트롤러가 머리 → 목록으로 옮겨 붙는 중이라 한 프레임 기다린다.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _sheetTab != HomeSheetTab.restaurants) return;
    if (_allowFull) {
      if (_sheet.isAttached && _sheet.size > _restMax + 0.005) {
        await _animateSheetTo(_restMax,
            duration: const Duration(milliseconds: 320));
      }
      if (!mounted || _sheetTab != HomeSheetTab.restaurants) return;
      setState(() => _allowFull = false);
    }
    // '식당' 탭을 누르면 검색·칩 줄 바로 아래까지(평소 최대) 올려 목록으로 화면을 채운다.
    // 위쪽 검색·필터는 그대로 쓸 수 있다.
    final now = _sheet.isAttached ? _sheet.size : _extent.value;
    if (expand && now < _restMax - 0.005) {
      await _animateSheetTo(_restMax,
          duration: const Duration(milliseconds: 380));
    }
  }

  Future<void> _animateSheetTo(double size,
      {Duration duration = const Duration(milliseconds: 280)}) async {
    if (!_sheet.isAttached) return;
    await _sheet.animateTo(
      size.clamp(_minSize, _maxSize),
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }

  /// 시트 머리를 끌 때. 내 지갑 탭처럼 목록이 시트 컨트롤러를 안 쓰는 경우에도 움직인다.
  void _onHeaderDragUpdate(DragUpdateDetails details) {
    if (!_sheet.isAttached) return;
    final delta = (details.primaryDelta ?? 0) / _height;
    _sheet.jumpTo((_sheet.size - delta).clamp(_minSize, _maxSize));
  }

  void _onHeaderDragEnd(DragEndDetails details) {
    if (!_sheet.isAttached) return;
    final v = details.primaryVelocity ?? 0;
    final stops = [_minSize, _midSize, _maxSize];
    final now = _sheet.size;
    double target;
    if (v < -400) {
      target = stops.firstWhere((s) => s > now + 0.01, orElse: () => _maxSize);
    } else if (v > 400) {
      target = stops.lastWhere((s) => s < now - 0.01, orElse: () => _minSize);
    } else {
      target =
          stops.reduce((a, b) => (a - now).abs() <= (b - now).abs() ? a : b);
    }
    _animateSheetTo(target);
  }

  /// 떠 있는 하단 바(LiquidGlassBottomBar 기본 barHeight)와 그 아래 여유.
  static const double _kBottomBarHeight = 72;
  static const double _kBottomBarGap = 8;

  void _computeSheetSizes(BoxConstraints constraints, MediaQueryData media) {
    final h = constraints.maxHeight;
    _height = h;
    final overlayBottom = media.padding.top + MapTopBar.contentHeight;
    // Scaffold(extendBody)가 넣어 주는 padding.bottom 은 쓰지 않는다 — 하단 바가 Align 으로
    // 감싸여 있어 Scaffold 는 바 높이를 화면 전체로 잡는다(그러면 시트가 거의 끝까지 열렸다).
    // 기기 안전영역(viewPadding)은 Scaffold 가 건드리지 않으므로 바 높이를 직접 더한다.
    final bottomBarArea =
        media.viewPadding.bottom + _kBottomBarHeight + _kBottomBarGap;
    final minPx = bottomBarArea + _kSheetHeaderHeight;
    _statusBarInset = media.padding.top;
    _restMax = ((h - overlayBottom) / h).clamp(0.3, 0.95);
    _maxSize = _allowFull ? 1.0 : _restMax;
    _minSize = (minPx / h).clamp(0.08, _restMax - 0.2);
    _midSize = _kMidFraction.clamp(_minSize + 0.08, _restMax - 0.08);
  }

  // ───────────────────────── 화면 ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _computeSheetSizes(constraints, media);
        final overlayBottom = media.padding.top + MapTopBar.contentHeight;
        return Stack(
          children: [
            Positioned.fill(child: _buildMap(overlayBottom)),
            Positioned(
              left: 0,
              right: 0,
              top: media.padding.top,
              // 넓은 화면(폴드 펼침 등)에서는 지도만 화면 전체, 검색줄·시트는 가운데 폭으로.
              child: ContentWidth(
                child: MapTopBar(
                filters: _filters,
                searchController: _searchController,
                searchFocusNode: _searchFocus,
                onSearchSubmitted: _onSearchSubmitted,
                onOpenCoupons: _openCoupons,
                onEnterPartner: widget.onEnterPartner,
              ),
              ),
            ),
            _buildFloatingAboveSheet(),
            Positioned.fill(
              child: ContentWidth(
                child: NotificationListener<DraggableScrollableNotification>(
              onNotification: (n) {
                _extent.value = n.extent;
                return false;
              },
              child: DraggableScrollableSheet(
                controller: _sheet,
                initialChildSize: _midSize,
                minChildSize: _minSize,
                maxChildSize: _maxSize,
                snap: true,
                snapSizes: [_midSize],
                snapAnimationDuration: const Duration(milliseconds: 240),
                builder: _buildSheet,
              ),
            ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMap(double overlayBottom) {
    // SDK 초기화 전(초기화 실패·위젯 테스트)에 NaverMap 을 그리면 assert 로 죽는다.
    if (!isNaverMapConfigured || !naverMapReady) {
      return const _MapPlaceholder();
    }
    final start = _startTarget ?? LocationHelper.fallbackFor(null).$1;
    return NaverMap(
      options: NaverMapViewOptions(
        initialCameraPosition: NCameraPosition(
          target: NLatLng(start.lat, start.lon),
          zoom: _kDefaultZoom,
        ),
        // 카메라 중심·네이버 로고가 상단 검색 영역과 기본 시트 사이에 오도록.
        contentPadding: EdgeInsets.only(
          top: overlayBottom,
          bottom: _height * _midSize,
        ),
        locale: const Locale('ko'),
        rotationGesturesEnable: false,
        tiltGesturesEnable: false,
        scaleBarEnable: false,
        locationButtonEnable: false,
        indoorEnable: false,
        consumeSymbolTapEvents: false,
        minZoom: 10,
      ),
      clusterOptions: NaverMapClusteringOptions(
        // 15 이상 확대하면 묶지 않고 매장 하나하나를 보여준다.
        enableZoomRange: const NInclusiveRange(0, 14),
        clusterMarkerBuilder: _applyClusterMarker,
      ),
      onMapReady: _onMapReady,
      onMapTapped: (_, __) {
        _searchFocus.unfocus();
        _clearSelection();
      },
    );
  }

  /// 시트 바로 위에 붙어 다니는 현재 위치 버튼과 마커 미리보기 카드.
  Widget _buildFloatingAboveSheet() {
    // Stack 은 빈 곳을 통과시키므로 아래 지도 조작을 막지 않는다.
    return Positioned.fill(
      child: ValueListenableBuilder<double>(
        valueListenable: _extent,
        builder: (context, extent, _) => Stack(
          children: [_buildFloatingContent(extent)],
        ),
      ),
    );
  }

  Widget _buildFloatingContent(double extent) {
    {
      final sheetTop = _height * extent;
      // 시트가 거의 다 올라오면 숨긴다.
      final visible = extent < _restMax - 0.05;
      final store = _selectedStore;
      return Positioned(
        left: 0,
        right: 0,
        bottom: sheetTop + 10,
        child: ContentWidth(
        child: IgnorePointer(
          ignoring: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // 임시: 에뮬레이터에서 핀치 줌이 불편해 둔 확대·축소 버튼. 디버그 빌드에만 보인다.
                      if (kDebugMode)
                        _DebugZoomButtons(
                          onZoomIn: () => _zoomBy(1),
                          onZoomOut: () => _zoomBy(-1),
                        ),
                      const Spacer(),
                      _LocateButton(onTap: _onLocatePressed),
                    ],
                  ),
                ),
                if (store != null) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: StorePreviewCard(
                      store: store,
                      userLocation: _filters.userLocation,
                      onTap: _openSelectedDetail,
                      onClose: _clearSelection,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        ),
      );
    }
  }

  Widget _buildSheet(BuildContext context, ScrollController scrollController) {
    // 검색바 아래(평소 최대) → 화면 끝 구간에서만 모서리를 펴고 상태바 여백을 채운다.
    // 안쪽 목록은 child 로 넘겨 매 프레임 다시 만들지 않는다.
    return ValueListenableBuilder<double>(
      valueListenable: _extent,
      child: _buildSheetBody(scrollController),
      builder: (context, extent, child) {
        final span = 1.0 - _restMax;
        final t = (_allowFull && span > 0)
            ? ((extent - _restMax) / span).clamp(0.0, 1.0)
            : 0.0;
        return Material(
          color: Colors.white,
          elevation: 10,
          shadowColor: const Color(0x33000000),
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(22 * (1 - t)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: EdgeInsets.only(top: _statusBarInset * t),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildSheetBody(ScrollController scrollController) {
    final header = _SheetHeader(
      tab: _sheetTab,
      onSelect: (tab) => _switchSheetTab(tab),
    );
    return Column(
      children: [
        // 시트 컨트롤러는 **언제나 정확히 한 스크롤 뷰**에 붙어 있어야 animateTo·jumpTo 가 먹는다.
        // 식당 탭은 목록에, 내 지갑 탭은(안쪽 목록이 각자 스크롤하므로) 시트 머리에 붙인다.
        // 머리는 스크롤할 내용이 없어, 끌면 시트가 그대로 따라 움직인다.
        if (_sheetTab == HomeSheetTab.wallet)
          SizedBox(
            height: _kSheetHeaderHeight,
            child: SingleChildScrollView(
              controller: scrollController,
              physics: const ClampingScrollPhysics(),
              child: header,
            ),
          )
        else
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: _onHeaderDragUpdate,
            onVerticalDragEnd: _onHeaderDragEnd,
            child: header,
          ),
        Expanded(
          child: IndexedStack(
            index: _sheetTab.index,
            children: [
              AffiliateBenefitsScreen(
                embedded: true,
                filterController: _filters,
                // 보이는 탭만 시트 컨트롤러를 쓴다(한 컨트롤러에 목록 둘을 붙일 수 없다).
                scrollController: _sheetTab == HomeSheetTab.restaurants
                    ? scrollController
                    : null,
              ),
              if (_walletBuilt)
                WalletScreen(
                  embedded: true,
                  onGoToRestaurants: () =>
                      _switchSheetTab(HomeSheetTab.restaurants),
                )
              else
                const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

/// 손잡이 + [식당 | 내 지갑] 세그먼트 탭.
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.tab, required this.onSelect});

  final HomeSheetTab tab;
  final ValueChanged<HomeSheetTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _MapHomeScreenState._kSheetHeaderHeight,
      child: Column(
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4.5,
            decoration: BoxDecoration(
              color: const Color(0xFFD1D5DB),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 44,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  _segment(
                      HomeSheetTab.restaurants, Icons.storefront_rounded, '식당'),
                  _segment(HomeSheetTab.wallet,
                      Icons.account_balance_wallet_rounded, '내 지갑'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _segment(HomeSheetTab value, IconData icon, String label) {
    final selected = tab == value;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onSelect(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: selected
                ? const [
                    BoxShadow(
                        color: Color(0x1A000000),
                        blurRadius: 6,
                        offset: Offset(0, 1)),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? const Color(0xFF4F46E5)
                    : const Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? const Color(0xFF111827)
                      : const Color(0xFF6B7280),
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 임시(디버그 전용) 확대·축소 버튼. 에뮬레이터 확인이 끝나면 지운다.
class _DebugZoomButtons extends StatelessWidget {
  const _DebugZoomButtons({required this.onZoomIn, required this.onZoomOut});

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tooltip, VoidCallback onTap) => InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Tooltip(
              message: tooltip,
              child: Icon(icon, size: 22, color: const Color(0xFF374151)),
            ),
          ),
        );
    return Material(
      color: Colors.white,
      elevation: 4,
      shadowColor: const Color(0x40000000),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.add_rounded, '확대', onZoomIn),
          const SizedBox(
            width: 28,
            child: Divider(height: 1, thickness: 1, color: Color(0xFFE5E7EB)),
          ),
          button(Icons.remove_rounded, '축소', onZoomOut),
        ],
      ),
    );
  }
}

class _LocateButton extends StatelessWidget {
  const _LocateButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 4,
      shadowColor: const Color(0x40000000),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const SizedBox(
          width: 46,
          height: 46,
          child: Icon(Icons.my_location_rounded,
              size: 22, color: Color(0xFF4F46E5)),
        ),
      ),
    );
  }
}

/// 네이버 지도 Client ID 가 아직 없을 때의 배경. 목록·지갑 시트는 그대로 쓸 수 있다.
class _MapPlaceholder extends StatelessWidget {
  const _MapPlaceholder();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEEF0FF), Color(0xFFF8FAFC)],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, c) => Padding(
          padding: EdgeInsets.only(top: math.max(0, c.maxHeight * 0.32)),
          child: const Align(
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.map_outlined, size: 40, color: Color(0xFF9CA3AF)),
                SizedBox(height: 8),
                Text(
                  '지도를 준비하고 있어요',
                  style: TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF6B7280),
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
