import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'master_content.dart';

/// GET /api/config/policy/, /app/, /server-time/ 캐시.
/// 앱 시작 시 한 번 받아 두고, 실패하면 기존 하드코딩 기본값을 쓴다.
class AppConfigService {
  AppConfigService._();

  static const int fallbackStampMaxPerScan = 4;
  static const int fallbackStampDailyLimit = 5;
  static const int fallbackStampCycleTarget = 10;
  static const int fallbackPinLength = 4;
  static const int fallbackNicknameMaxLength = 15;
  static const String fallbackNicknamePattern = r'^[A-Za-z0-9가-힣]+$';
  static const double fallbackRegionLat = 35.8714;
  static const double fallbackRegionLng = 128.6014;
  static const String fallbackRegionName = '경북대학교';
  static const String fallbackDashboardUrl =
      'https://wouldulike-dashboard.vercel.app/';

  static Map<String, dynamic> _policy = const {};
  static Map<String, dynamic> _app = const {};
  static Duration _serverOffset = Duration.zero;
  static bool _loaded = false;

  static bool get isLoaded => _loaded;

  static const String _damoaKey = 'feature_damoa';
  static bool _damoa = false;

  /// 허브 「다모아」 화면의 「앱에 보이기」 스위치. 기본은 꺼짐.
  /// 못 받으면(오프라인 · 서버 오류) 마지막으로 받은 값을 쓴다.
  static bool get damoaEnabled => _damoa;

  /// 앱 시작 때 지난번에 받은 값을 되살린다.
  static void restore(SharedPreferences prefs) =>
      _damoa = prefs.getBool(_damoaKey) ?? false;

  static Future<void> applyFeatures(Map<String, dynamic> app) async {
    final on = _map(app['features'])['damoa'];
    if (on is! bool) return;
    _damoa = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_damoaKey, on);
  }

  static Future<void> prefetch() async {
    await Future.wait([
      _loadPolicy(),
      loadApp(),
      _loadServerTime(),
      MasterContent.prefetch(),
    ]);
    _loaded = true;
  }

  static Future<void> _loadPolicy() async {
    try {
      final response = await ApiClient.get(
        '/api/config/policy/',
        authenticated: false,
      );
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        _policy = decoded;
      }
    } catch (e) {
      debugPrint('[AppConfig] policy fetch failed: $e');
    }
  }

  static Future<void> loadApp() async {
    try {
      final response = await ApiClient.get(
        '/api/config/app/',
        authenticated: false,
      );
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        _app = decoded;
        await applyFeatures(decoded);
      }
    } catch (e) {
      debugPrint('[AppConfig] app fetch failed: $e');
    }
  }

  static Future<void> _loadServerTime() async {
    try {
      final response = await ApiClient.get(
        '/api/config/server-time/',
        authenticated: false,
      );
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final epochMs = decoded['epoch_ms'];
        if (epochMs is num) {
          final server =
              DateTime.fromMillisecondsSinceEpoch(epochMs.toInt(), isUtc: true);
          _serverOffset = server.difference(DateTime.now().toUtc());
          return;
        }
        final iso = decoded['iso']?.toString();
        if (iso != null && iso.isNotEmpty) {
          final parsed = DateTime.tryParse(iso);
          if (parsed != null) {
            _serverOffset = parsed.toUtc().difference(DateTime.now().toUtc());
          }
        }
      }
    } catch (e) {
      debugPrint('[AppConfig] server-time fetch failed: $e');
    }
  }

  static DateTime now() => DateTime.now().add(_serverOffset);

  static Duration get serverOffset => _serverOffset;

  static Map<String, dynamic> _map(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }

  static int _int(dynamic raw, int fallback) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static double _double(dynamic raw, double fallback) {
    if (raw is double) return raw;
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static Map<String, dynamic> get _stamp => _map(_policy['stamp']);
  static Map<String, dynamic> get _pin => _map(_policy['pin']);
  static Map<String, dynamic> get _nickname => _map(_policy['nickname']);
  static Map<String, dynamic> get _links => _map(_app['links']);
  static Map<String, dynamic> get _versionRoot => _map(_app['version']);
  static Map<String, dynamic> get _defaultRegion => _map(_app['default_region']);

  static int get stampMaxPerScan =>
      _int(_stamp['max_per_scan'], fallbackStampMaxPerScan).clamp(1, 20);

  static int get stampDailyLimitPerRestaurant =>
      _int(_stamp['daily_limit_per_restaurant'], fallbackStampDailyLimit)
          .clamp(1, 99);

  /// 안내 문구용. 1회면 "같은 매장 하루 1회", 그 외는 "하루 최대 N회".
  static String get stampDailyLimitLabel {
    final n = stampDailyLimitPerRestaurant;
    return n == 1 ? '같은 매장 하루 1회' : '하루 최대 $n회';
  }

  static Map<String, dynamic> get _mileage => _map(_policy['mileage']);

  /// 지갑 마일리지 탭 "쌓는 법" 안내용. 서버 관리자 설정값을 따라간다.
  static int get mileageQrVisitPoints =>
      _int(_mileage['qr_visit_points'], 100).clamp(0, 100000);
  static int get mileageQrVisitDailyLimit =>
      _int(_mileage['qr_visit_daily_limit'], 2).clamp(0, 99);
  static int get mileageStampVisitPoints =>
      _int(_mileage['stamp_visit_points'], 100).clamp(0, 100000);
  static int get mileageCouponUsePoints =>
      _int(_mileage['coupon_use_points'], 100).clamp(0, 100000);

  static int get stampDefaultCycleTarget =>
      _int(_stamp['default_cycle_target'], fallbackStampCycleTarget)
          .clamp(1, 50);

  static int get pinLength =>
      _int(_pin['length'], fallbackPinLength).clamp(1, 12);

  static int get nicknameMaxLength =>
      _int(_nickname['max_length'], fallbackNicknameMaxLength).clamp(1, 50);

  static String get nicknamePattern {
    final raw = _nickname['pattern']?.toString().trim();
    if (raw == null || raw.isEmpty) return fallbackNicknamePattern;
    return raw;
  }

  static double get defaultLat =>
      _double(_defaultRegion['lat'], fallbackRegionLat);

  static double get defaultLng =>
      _double(_defaultRegion['lng'] ?? _defaultRegion['lon'], fallbackRegionLng);

  static String get defaultRegionName {
    final raw = _defaultRegion['name']?.toString().trim();
    if (raw == null || raw.isEmpty) return fallbackRegionName;
    return raw;
  }

  static String get kakaoChannelUrl =>
      _links['kakao_channel_url']?.toString().trim() ?? '';

  static String get csUrl => _links['cs_url']?.toString().trim() ?? '';

  static String get dashboardUrl {
    final raw = _links['dashboard_url']?.toString().trim() ?? '';
    return raw.isNotEmpty ? raw : fallbackDashboardUrl;
  }

  static String get appleAppId =>
      _links['apple_app_id']?.toString().trim() ?? '';

  static Map<String, dynamic> platformVersionConfig() {
    if (kIsWeb) return const {};
    if (Platform.isIOS) return _map(_versionRoot['ios']);
    if (Platform.isAndroid) return _map(_versionRoot['android']);
    return const {};
  }

  static String minSupportedVersion() =>
      platformVersionConfig()['min_supported']?.toString().trim() ?? '';

  static bool forceUpdateFlag() => platformVersionConfig()['force_update'] == true;

  static String storeUrl() =>
      platformVersionConfig()['store_url']?.toString().trim() ?? '';

  static int compareVersions(String a, String b) {
    List<int> normalize(String version) {
      return version
          .split('.')
          .map((part) =>
              int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
          .toList();
    }

    final left = normalize(a);
    final right = normalize(b);
    final maxLen = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < maxLen; i++) {
      final lv = i < left.length ? left[i] : 0;
      final rv = i < right.length ? right[i] : 0;
      if (lv != rv) return lv.compareTo(rv);
    }
    return 0;
  }

  static bool isBelowMinSupported(String currentVersion) {
    final min = minSupportedVersion();
    if (min.isEmpty) return false;
    return compareVersions(currentVersion, min) < 0;
  }
}
