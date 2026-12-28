import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../services/api_client.dart';
import '../utils/location_helper.dart';
import 'benefit_hub_source.dart';
import 'hub_benefit.dart';

/// 허브 한 쪽을 받아 온다. 테스트는 가짜를 넣는다.
typedef HubPageFetcher = Future<Map<String, dynamic>> Function(Map<String, String> query);

/// 마지막으로 받은 목록을 기기에 둔다 — 연결이 안 될 때 보여 준다(허브 12/22 확정).
abstract class HubFeedCache {
  Future<HubFeedSnapshot?> read();
  Future<void> write(HubFeedSnapshot snapshot);
}

class HubFeedSnapshot {
  const HubFeedSnapshot({required this.json, required this.savedAt, this.campus, this.query});

  /// 쪽을 합친 응답 그대로(모르는 칸도 남긴다 — 다음 버전 앱이 읽을 수 있게).
  final Map<String, dynamic> json;
  final DateTime savedAt;

  /// 어느 학교로 받았는지. 학교가 바뀌면 남의 학교 목록이라 쓰지 않는다.
  final String? campus;

  /// 받을 때 보낸 조건(위치 · 학교). 같은 조건이면 [HubApiSource.reuseFor] 안에서 다시 받지 않는다.
  final String? query;

  Map<String, dynamic> toJson() => {
        'v': 1,
        'saved_at': savedAt.toIso8601String(),
        'campus': campus,
        'query': query,
        'feed': json,
      };

  static HubFeedSnapshot? tryParse(Object? raw) {
    if (raw is! Map || raw['v'] != 1 || raw['feed'] is! Map) return null;
    final savedAt = DateTime.tryParse('${raw['saved_at'] ?? ''}');
    if (savedAt == null) return null;
    return HubFeedSnapshot(
      json: Map<String, dynamic>.from(raw['feed'] as Map),
      savedAt: savedAt,
      campus: raw['campus'] as String?,
      query: raw['query'] as String?,
    );
  }
}

/// 앱 지원 폴더의 파일 하나. 대구 한 번에 ~1.5MB 라 SharedPreferences 에 두지 않는다.
class FileHubFeedCache implements HubFeedCache {
  static const _name = 'benefit_hub_feed.json';

  Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/$_name');

  @override
  Future<HubFeedSnapshot?> read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return HubFeedSnapshot.tryParse(jsonDecode(await f.readAsString()));
    } catch (e) {
      debugPrint('[BenefitHub] cache read failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(HubFeedSnapshot snapshot) async {
    try {
      final f = await _file();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('[BenefitHub] cache write failed: $e');
    }
  }
}

/// 허브 앱용 API 에서 「다모아」 목록을 끝까지 받는다.
///
/// - 200 건씩 `next_offset` 이 null 이 될 때까지. 받는 도중 `synced_at` 이 바뀌면(허브 매시간 갱신)
///   순서가 달라졌을 수 있어 처음부터 다시 받는다 — 12/23 0시 15분 실제로 1쪽과 2쪽 사이에 바뀌었다.
/// - 한 쪽마다 ApiClient 의 읽기 재시도(한 번 15초 · 전체 30초, 서버 깸 503)를 탄다.
/// - 위치는 지도 홈이 저장해 둔 좌표만 쓴다 — 이 화면에서 권한을 묻지 않는다. 서버는 저장하지 않는다.
/// - 학교를 알면 `campus` 도 늘 보낸다. 위치만 보내면 학사력(academic)이 비어 온다.
class HubApiSource implements BenefitHubSource {
  HubApiSource({
    HubPageFetcher? fetchPage,
    HubFeedCache? cache,
    Future<LatLon?> Function()? location,
    DateTime Function()? clock,
  })  : _fetchPage = fetchPage ?? _apiFetch,
        _cache = cache ?? FileHubFeedCache(),
        _location = location ?? _savedLocation,
        _clock = clock ?? DateTime.now;

  static const String path = '/api/hub/app/items/';
  static const int pageSize = 200;

  /// 한 지역 600~900 건이라 넉넉히. 서버가 끝을 안 알려도 여기서 멈춘다.
  static const int maxPages = 15;

  /// 받는 중 갱신이 이 횟수보다 많이 겹치면 다시 받지 않고 그대로 합친다(id 로 겹침은 거른다).
  static const int maxRestarts = 2;

  /// 같은 조건으로 이 안에 받은 게 있으면 그대로 쓴다. 한 번에 ~1.5MB 이고 허브는 한 시간에 한 번 바뀐다.
  static const Duration reuseFor = Duration(minutes: 10);

  /// 이만큼 기다려도 안 오면 저장해 둔 목록을 먼저 보인다(허브 문서 v1.1). 저장본이 없으면 끝까지 기다린다.
  static const Duration slowAfter = Duration(seconds: 5);

  final HubPageFetcher _fetchPage;
  final HubFeedCache _cache;
  final Future<LatLon?> Function() _location;
  final DateTime Function() _clock;

  static Future<Map<String, dynamic>> _apiFetch(Map<String, String> query) async {
    final res = await ApiClient.get(path, queryParameters: query, authenticated: false);
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('hub app items: not an object');
    }
    return decoded;
  }

  static Future<LatLon?> _savedLocation() async {
    final dev = LocationHelper.devLocation;
    if (dev != null) return dev;
    final saved = await LocationHelper.getLatLon();
    return saved == null ? null : LatLon(saved['lat']!, saved['lon']!);
  }

  /// 소수 넷째 자리(약 10m) — 「441m」 거리에는 충분하고 더 자세히 보낼 까닭은 없다.
  static String _coord(double v) => v.toStringAsFixed(4);

  @override
  Future<BenefitHubFeed> load(
      {String? campus, void Function(BenefitHubFeed)? onUpdate}) async {
    final base = <String, String>{};
    try {
      final loc = await _location();
      if (loc != null) {
        base['lat'] = _coord(loc.lat);
        base['lng'] = _coord(loc.lon);
      }
    } catch (e) {
      debugPrint('[BenefitHub] location skipped: $e');
    }
    if (campus != null && campus.isNotEmpty) base['campus'] = campus;
    final query = Uri(queryParameters: base).query;

    final snap = await _cache.read();
    final now = _clock();
    if (snap != null &&
        snap.query == query &&
        !now.isBefore(snap.savedAt) &&
        now.difference(snap.savedAt) < reuseFor) {
      return BenefitHubFeed.fromJson(snap.json);
    }

    // 마감 지난 혜택은 feed.live() 가 오늘 날짜로 다시 걸러 낸다.
    final saved = snap != null && snap.campus == campus
        ? BenefitHubFeed.fromJson(snap.json).copyWith(savedAt: snap.savedAt)
        : null;
    final fresh = _fetchFresh(base, campus: campus, query: query);
    if (saved == null || saved.live(now).isEmpty) {
      return await fresh ?? saved ?? BenefitHubFeed.failedEmpty;
    }

    var slow = false;
    final feed = await fresh.timeout(slowAfter, onTimeout: () {
      slow = true;
      return null;
    });
    if (slow) {
      // 요청은 그대로 두고, 늦게라도 오면 화면을 새 목록으로 바꾼다. 끝내 실패하면 저장본이 남는다.
      unawaited(fresh.then((late) {
        if (late != null) onUpdate?.call(late);
      }));
    }
    return feed ?? saved;
  }

  /// 새로 받아 저장까지 한다. 던지지 않고, 못 받으면 null.
  Future<BenefitHubFeed?> _fetchFresh(Map<String, String> base,
      {required String? campus, required String query}) async {
    try {
      final merged = await fetchAll(base);
      final feed = BenefitHubFeed.fromJson(merged);
      await _cache.write(
          HubFeedSnapshot(json: merged, savedAt: _clock(), campus: campus, query: query));
      return feed;
    } catch (e) {
      debugPrint('[BenefitHub] load failed: $e');
      return null;
    }
  }

  /// 쪽을 끝까지 받아 첫 쪽의 머리 칸 + 모든 items 로 합친다.
  @visibleForTesting
  Future<Map<String, dynamic>> fetchAll(Map<String, String> base) async {
    var restarts = 0;
    while (true) {
      Map<String, dynamic>? head;
      final items = <Object?>[];
      Object? stamp;
      var offset = 0;
      var restarted = false;
      for (var page = 0; page < maxPages; page++) {
        final r = await _fetchPage({...base, 'limit': '$pageSize', 'offset': '$offset'});
        final list = r['items'];
        // 모양이 틀린 응답으로 저장해 둔 목록을 덮어쓰지 않게 여기서 멈춘다.
        if (list is! List) throw const FormatException('hub app items: no items');
        final synced = r['synced_at'];
        if (head != null && synced != stamp && restarts < maxRestarts) {
          restarts++;
          restarted = true;
          break;
        }
        head ??= r;
        stamp ??= synced;
        items.addAll(list);
        final next = r['next_offset'];
        final nextOffset = next is int ? next : int.tryParse('${next ?? ''}');
        // 끝(null)이거나 앞으로 안 가면 멈춘다
        if (nextOffset == null || nextOffset <= offset) break;
        offset = nextOffset;
      }
      if (restarted) continue;
      if (head == null) throw StateError('hub app items: no page');
      return {...head, 'items': items, 'count': items.length, 'next_offset': null};
    }
  }
}
