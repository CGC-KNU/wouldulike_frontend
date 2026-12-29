import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../config/analytics_events.dart';
import '../services/api_client.dart';
import '../services/app_session.dart';
import '../utils/analytics_logger.dart';

/// 동의 항목. [key] 는 서버와 주고받는 이름이다.
enum ConsentItem {
  age14('age14'),
  terms('terms'),
  marketing('marketing'),
  push('push'),
  night('night');

  const ConsentItem(this.key);
  final String key;

  bool get required => this == age14 || this == terms;
}

/// 어디에서 받은 동의인지. [name] 을 그대로 서버에 보낸다.
enum ConsentSource { signup, notice, owner, my }

@immutable
class ConsentRecord {
  const ConsentRecord({this.agreed = false, this.date});

  final bool agreed;

  /// 마지막으로 동의하거나 끈 한국 날짜(2026-12-24). null 이면 동의한 적이 없다.
  final String? date;

  String? get dateLabel => date?.replaceAll('-', '.');
}

@immutable
class ConsentState {
  const ConsentState({
    required this.enabled,
    required this.needsPrompt,
    required this.termsUrl,
    required this.privacyUrl,
    required this.items,
  });

  factory ConsentState.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    ConsentRecord read(ConsentItem item) {
      final value = raw is Map ? raw[item.key] : null;
      if (value is! Map) return const ConsentRecord();
      return ConsentRecord(
          agreed: value['agreed'] == true, date: value['date'] as String?);
    }

    return ConsentState(
      enabled: json['enabled'] == true,
      needsPrompt: json['needs_prompt'] == true,
      termsUrl: '${json['terms_url'] ?? ''}',
      privacyUrl: '${json['privacy_url'] ?? ''}',
      items: {for (final item in ConsentItem.values) item: read(item)},
    );
  }

  /// 서버 스위치. 꺼져 있으면 동의 화면도 MY 의 수신 설정도 보이지 않는다.
  final bool enabled;

  /// 필수 두 항목을 아직 안 받았거나 약관이 바뀌었다.
  final bool needsPrompt;
  final String termsUrl;
  final String privacyUrl;
  final Map<ConsentItem, ConsentRecord> items;

  ConsentRecord operator [](ConsentItem item) =>
      items[item] ?? const ConsentRecord();
}

/// GET·POST /api/users/me/consents/
class ConsentService {
  ConsentService._();

  static const String path = '/api/users/me/consents/';

  /// 이 로그인에서 더 물을 것이 없다고 확인한 세션 — 화면을 오갈 때마다 다시 묻지 않는다.
  static int? _settledRevision;

  static bool get settled => _settledRevision == AppSession.revision.value;

  @visibleForTesting
  static void reset() => _settledRevision = null;

  /// 동의를 받아야 하면 지금 상태, 아니면 null.
  ///
  /// 확인하지 못했을 때도 null 이다 — 서버가 잠깐 안 된다고 앱을 막지 않고 다음에 다시 묻는다.
  static Future<ConsentState?> pending() async {
    if (settled) return null;
    final revision = AppSession.revision.value;
    final state = await fetch();
    if (state == null || revision != AppSession.revision.value) return null;
    if (state.needsPrompt) return state;
    _settledRevision = revision;
    return null;
  }

  static Future<ConsentState?> fetch() async {
    final revision = AppSession.revision.value;
    try {
      if (!await ApiClient.hasAccessToken()) return null;
      final response =
          await ApiClient.get(path).timeout(const Duration(seconds: 8));
      return _parse(response.bodyBytes);
    } on ApiHttpException catch (e) {
      // 동의 기능이 아직 없는 서버. 이번 로그인에서는 다시 묻지 않는다 — 홈에 올 때마다 요청이 나간다.
      if (e.statusCode == 404) _settledRevision = revision;
      debugPrint('[Consent] 상태를 확인하지 못함: $e');
      return null;
    } catch (e) {
      debugPrint('[Consent] 상태를 확인하지 못함: $e');
      return null;
    }
  }

  /// 실패하면 예외를 던진다.
  static Future<ConsentState> save(
      Map<ConsentItem, bool> items, ConsentSource source) async {
    void log(String result) => AnalyticsLogger.logEvent(
          AnalyticsEvents.consentSave,
          parameters: {
            AnalyticsEvents.paramEntryPoint: source.name,
            AnalyticsEvents.paramResult: result,
          },
        );
    try {
      final response = await ApiClient.post(path, body: {
        'source': source.name,
        'items': {for (final e in items.entries) e.key.key: e.value},
      });
      final state = _parse(response.bodyBytes);
      if (!state.needsPrompt) _settledRevision = AppSession.revision.value;
      log('success');
      return state;
    } catch (_) {
      log('error');
      rethrow;
    }
  }

  static ConsentState _parse(List<int> bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic>) {
      throw const FormatException('동의 응답 형식이 올바르지 않아요.');
    }
    return ConsentState.fromJson(data);
  }
}
