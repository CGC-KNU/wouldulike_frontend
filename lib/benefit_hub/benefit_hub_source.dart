import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'benefit_hub_api_source.dart';
import 'hub_benefit.dart';

/// 혜택 탭을 켤지. **준비 단계라 빌드 옵션으로만 켠다** — `--dart-define=BENEFIT_TAB=true`.
///
/// 원격 설정으로 켜지 않는 이유: 지금 데이터는 샘플이라 운영 사용자에게 보이면 안 된다.
/// 허브 앱용 API 가 붙으면 그때 원격 설정 키(benefit_tab_enabled)로 옮긴다.
abstract final class BenefitTab {
  static const bool enabled = bool.fromEnvironment('BENEFIT_TAB');

  /// 하단 바 · 화면 제목 — 「다모아」(허브 12/22 확정).
  static const String label = '다모아';

  /// 허브 대신 12/09 샘플을 쓴다 — `--dart-define=BENEFIT_HUB_SAMPLE=true`. 화면만 볼 때.
  static const bool useSample = bool.fromEnvironment('BENEFIT_HUB_SAMPLE');
}

/// 「다모아」 데이터 창구. 기본은 허브 앱용 API([HubApiSource]), 샘플 빌드만 [SampleBenefitHubSource].
///
/// [load] 는 던지지 않는다 — 못 받으면 저장해 둔 목록([BenefitHubFeed.fromCache]),
/// 그것도 없으면 [BenefitHubFeed.failedEmpty].
abstract class BenefitHubSource {
  Future<BenefitHubFeed> load({String? campus});

  static BenefitHubSource instance =
      BenefitTab.useSample ? SampleBenefitHubSource() : HubApiSource();
}

class SampleBenefitHubSource implements BenefitHubSource {
  SampleBenefitHubSource({this.assetPath = 'assets/benefit_hub/sample_feed.json'});

  final String assetPath;

  @override
  Future<BenefitHubFeed> load({String? campus}) async {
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

/// 외부 혜택 저장(목업 ② 하트). 찜과 같은 모양, 기기에만 둔다.
abstract final class BenefitSaves {
  static const _key = 'benefit_saved_ids';

  static Future<Set<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key) ?? const <String>[]).toSet();
  }

  static Future<void> set(String id, bool saved) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = (prefs.getStringList(_key) ?? const <String>[]).toSet();
    saved ? ids.add(id) : ids.remove(id);
    await prefs.setStringList(_key, ids.toList());
  }
}
