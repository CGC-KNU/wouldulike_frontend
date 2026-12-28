import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/remote_text_service.dart';
import '../utils/jwt_helper.dart';
import 'benefit_hub_api_source.dart';
import 'hub_benefit.dart';

/// 왼쪽 탭을 「다모아」로 켤지. 원격 설정 `benefit_tab_enabled`(기본 꺼짐) — 문제가 생기면 앱 업데이트 없이 끈다.
/// 개발 중에는 `--dart-define=BENEFIT_TAB=true` 로 늘 켠다.
///
/// 앱이 켜져 있는 동안에는 처음 읽은 값을 그대로 쓴다 — 도중에 바뀌면 탭 · MY · 로그인 화면이 서로 어긋난다.
/// 그래서 원격에서 바꾼 값은 **받은 다음 실행부터** 보인다.
abstract final class BenefitTab {
  static const bool _forced = bool.fromEnvironment('BENEFIT_TAB');

  static bool get enabled => debugEnabled ?? _latched;
  static final bool _latched = _forced || RemoteText.boolValue('benefit_tab_enabled');

  @visibleForTesting
  static bool? debugEnabled;

  /// 하단 바 · 화면 제목 — 「다모아」(허브 12/22 확정).
  static const String label = '다모아';
  static const String iconAsset = 'assets/images/nav_damoa.svg';

  /// 허브 대신 12/09 샘플을 쓴다 — `--dart-define=BENEFIT_HUB_SAMPLE=true`. 화면만 볼 때.
  static const bool useSample = bool.fromEnvironment('BENEFIT_HUB_SAMPLE');
}

/// 「다모아」 데이터 창구. 기본은 허브 앱용 API([HubApiSource]), 샘플 빌드만 [SampleBenefitHubSource].
///
/// [load] 는 던지지 않는다 — 못 받으면 저장해 둔 목록([BenefitHubFeed.fromCache]),
/// 그것도 없으면 [BenefitHubFeed.failedEmpty].
/// 느려서 저장해 둔 목록을 먼저 돌려준 뒤 새 목록이 오면 [onUpdate] 로 한 번 더 알린다.
abstract class BenefitHubSource {
  Future<BenefitHubFeed> load({String? campus, void Function(BenefitHubFeed)? onUpdate});

  static BenefitHubSource instance =
      BenefitTab.useSample ? SampleBenefitHubSource() : HubApiSource();
}

class SampleBenefitHubSource implements BenefitHubSource {
  SampleBenefitHubSource({this.assetPath = 'assets/benefit_hub/sample_feed.json'});

  final String assetPath;

  @override
  Future<BenefitHubFeed> load(
      {String? campus, void Function(BenefitHubFeed)? onUpdate}) async {
    try {
      final raw = await rootBundle.loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return BenefitHubFeed.empty;
      return BenefitHubFeed.fromJson(decoded);
    } catch (e) {
      debugPrint('[BenefitHub] sample load failed: $e');
      return BenefitHubFeed.empty;
    }
  }
}

/// 내 단과대(목업 ④). 지금 프로필에는 학교만 있어 **기기에만** 저장한다.
/// 백엔드 User 에 단과대 칸이 생기면 그쪽으로 옮긴다.
abstract final class BenefitProfile {
  static const _collegePrefix = 'benefit_college_';
  static const _askedKey = 'benefit_college_asked';
  static const _campusPrefix = 'benefit_last_campus_';

  /// 지난번에 서버가 알려 준 내 학교. 연결이 안 되거나 느릴 때 프로필을 기다리지 않고
  /// 저장해 둔 내 학교 목록을 바로 보이려고 둔다. 계정마다 따로(계정을 바꿔도 안 섞이게).
  static Future<String?> lastCampus() async {
    final prefs = await SharedPreferences.getInstance();
    final id = _userId(prefs);
    return id == null ? null : prefs.getString('$_campusPrefix$id');
  }

  static Future<void> setLastCampus(String campus) async {
    final prefs = await SharedPreferences.getInstance();
    final id = _userId(prefs);
    if (id != null && campus.isNotEmpty) await prefs.setString('$_campusPrefix$id', campus);
  }

  static Object? _userId(SharedPreferences prefs) {
    final token = prefs.getString('jwt_access_token');
    return token == null ? null : JwtHelper.getUserId(token);
  }

  static Future<String?> college(String campus) async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getString('$_collegePrefix$campus');
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> setCollege(String campus, String? college) async {
    final prefs = await SharedPreferences.getInstance();
    if (college == null || college.isEmpty) {
      await prefs.remove('$_collegePrefix$campus');
    } else {
      await prefs.setString('$_collegePrefix$campus', college);
    }
  }

  /// 처음 들어올 때 한 번만 묻는다. 「나중에 할게요」도 물은 것으로 친다.
  static Future<bool> wasAsked() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_askedKey) ?? false;
  }

  static Future<void> markAsked() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_askedKey, true);
  }
}
