// lib/utils/location_helper.dart
// 저장된 좌표(SharedPreferences) + 지도 홈용 현재 위치(geolocator).
// 지도 홈에서 위치 권한을 받으면 현재 위치를 user_lat/user_lon 에 저장해 다른 화면도 같이 쓴다.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/campus_options.dart';
import '../services/app_config_service.dart';

/// 위도·경도 한 쌍.
@immutable
class LatLon {
  const LatLon(this.lat, this.lon);

  final double lat;
  final double lon;

  @override
  bool operator ==(Object other) =>
      other is LatLon && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'LatLon($lat, $lon)';
}

/// 개발용 고정 위치: `--dart-define=DEV_LOCATION=35.8888,128.6103` (위도,경도).
/// 릴리스 빌드에서는 무시한다 — 실기기·에뮬레이터 설정과 상관없이 그 자리에 있는 것처럼 동작한다.
const String _kDevLocation = String.fromEnvironment('DEV_LOCATION');

/// 지도 홈 시작 위치를 어디서 가져왔는지.
enum LocationSource { device, campus, fallback }

class LocationHelper {
  // 위도 가져오기
  static Future<double?> getLatitude() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble('user_lat');
  }

  // 경도 가져오기
  static Future<double?> getLongitude() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble('user_lon');
  }

  // 위도+경도 Map으로 가져오기 (저장된 값 없으면 null)
  static Future<Map<String, double>?> getLatLon() async {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble('user_lat');
    final lon = prefs.getDouble('user_lon');
    if (lat != null && lon != null) {
      return {'lat': lat, 'lon': lon};
    }
    return null;
  }

  // 기본 좌표 반환 (앱 설정 API default_region, 없으면 경북대)
  static Map<String, double> getDefaultLatLon() => {
        'lat': AppConfigService.defaultLat,
        'lon': AppConfigService.defaultLng,
      };

  /// 위치 권한을 확인하고(필요하면 요청) 현재 위치를 돌려준다.
  /// 위치 서비스가 꺼져 있거나 권한이 거부되면 null. 성공하면 user_lat/user_lon 에 저장한다.
  static Future<LatLon?> getCurrentLatLon({bool requestPermission = true}) async {
    final dev = devLocation;
    if (dev != null) return dev;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever ||
          permission == LocationPermission.unableToDetermine) {
        return null;
      }
      Position? position = await Geolocator.getLastKnownPosition();
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 6),
          ),
        );
      } catch (_) {
        // 시간 초과 등은 마지막 위치로 대신한다.
      }
      if (position == null) return null;
      final result = LatLon(position.latitude, position.longitude);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('user_lat', result.lat);
      await prefs.setDouble('user_lon', result.lon);
      return result;
    } catch (e) {
      debugPrint('[LocationHelper] 현재 위치 실패: $e');
      return null;
    }
  }

  /// `DEV_LOCATION` 으로 고정한 개발용 위치. 릴리스 빌드이거나 값이 없으면 null.
  static LatLon? get devLocation =>
      kReleaseMode ? null : parseLatLon(_kDevLocation);

  /// '35.8888,128.6103' → LatLon. 형식이 틀리면 null.
  static LatLon? parseLatLon(String raw) {
    final parts = raw.split(',').map((p) => double.tryParse(p.trim())).toList();
    if (parts.length != 2 || parts.contains(null)) return null;
    final lat = parts[0]!, lon = parts[1]!;
    if (lat.abs() > 90 || lon.abs() > 180) return null;
    return LatLon(lat, lon);
  }

  /// 위치를 못 받을 때의 시작 위치: 프로필 대학가 중심 → 앱 설정 기본 좌표.
  static (LatLon, LocationSource) fallbackFor(String? campus) {
    final center = campus == null ? null : kCampusCenters[campus];
    if (center != null) {
      return (LatLon(center.$1, center.$2), LocationSource.campus);
    }
    final d = getDefaultLatLon();
    return (LatLon(d['lat']!, d['lon']!), LocationSource.fallback);
  }

  /// 두 좌표 사이 거리(m).
  static double distanceMeters(LatLon a, LatLon b) {
    const earth = 6371000.0;
    double rad(double deg) => deg * math.pi / 180;
    final dLat = rad(b.lat - a.lat);
    final dLon = rad(b.lon - a.lon);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
    return 2 * earth * math.asin(math.min(1, math.sqrt(h)));
  }

  /// 목록 카드용 거리 문구: 950m / 1.2km.
  static String formatDistance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10}m';
    final km = meters / 1000;
    return km < 10 ? '${km.toStringAsFixed(1)}km' : '${km.round()}km';
  }
}
