import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/benefit_hub/benefit_hub_api_source.dart';
import 'package:new1/benefit_hub/benefit_hub_source.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';
import 'package:new1/utils/location_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 허브 앱 API 한 줄 모양(12/23 운영 응답의 칸 그대로, 값은 만든 것).
Map<String, dynamic> item(String id,
        {String group = 'cafe',
        String? until = '2026-12-24',
        int? daysLeft,
        Map<String, dynamic>? cta,
        String scope = 'anyone',
        String? campus,
        int? priceFrom,
        int? priceTo,
        String storeState = 'na',
        Map<String, dynamic>? nearStore,
        String? iosUrl,
        String? androidUrl}) =>
    {
      'id': id,
      'origin': 'brand',
      'category': 'cafe',
      'group': group,
      'title': '혜택 $id',
      'summary': '한 줄 $id',
      'apply_until': until,
      'days_left': daysLeft,
      'big': '1+1',
      'strength_label': '1+1',
      'cond_line': null,
      'price_from': priceFrom,
      'price_to': priceTo,
      'student_scope': scope,
      'campus': campus,
      'source_url': 'https://example.com/src/$id',
      'source_label': '@brand 인스타',
      'cta': cta ?? {'kind': 'source', 'label': '상세 보기', 'url': 'https://example.com/src/$id'},
      'app_url_ios': iosUrl,
      'app_url_android': androidUrl,
      'store_state': storeState,
      'near_store': nearStore,
      'some_new_field': {'x': 1},
    };

Map<String, dynamic> page(List<Map<String, dynamic>> items,
        {int? next, String synced = '2026-12-22T23:36:37+09:00', int total = 3}) =>
    {
      'items': items,
      'count': items.length,
      'total': total,
      'next_offset': next,
      'synced_at': synced,
      'stale': false,
      'stale_days': 0,
      'today': '2026-12-23',
      'groups': [
        {'key': 'food', 'label': '음식', 'count': 0},
        {'key': 'cafe', 'label': '카페 · 디저트', 'count': 2},
        {'key': 'cvs', 'label': '편의점', 'count': 1},
      ],
      'academic': {
        '경북대': [
          {'key': 'exam', 'label': '기말고사', 'from': '2026-12-14', 'to': '2026-12-18', 'phase': 'now'},
          {'key': 'grade', 'label': '성적 확인', 'from': '2026-12-31', 'to': '2027-01-07', 'phase': 'soon', 'days_left': 8},
          {'key': 'season', 'label': '겨울계절학기', 'from': '2026-12-22', 'to': '2027-01-13', 'phase': 'now'},
        ],
      },
    };

class MemCache implements HubFeedCache {
  HubFeedSnapshot? snap;
  @override
  Future<HubFeedSnapshot?> read() async => snap;
  @override
  Future<void> write(HubFeedSnapshot s) async => snap = s;
}

final today = DateTime(2026, 12, 23, 10);

void main() {
  group('허브 한 줄 읽기', () {
    test('모르는 칸이 있어도 읽고, 마감 배지는 0~3일만', () {
      final f = BenefitHubFeed.fromJson(page([
        item('a', until: '2026-12-23'),
        item('b', until: '2026-12-26'),
        item('c', until: '2026-12-27'),
        item('d', until: null, daysLeft: 1),
        item('e', until: null),
      ]));
      final by = {for (final b in f.items) b.id: b};
      expect(by['a']!.deadlineBadge(today), '오늘만');
      expect(by['b']!.deadlineBadge(today), 'D-3');
      expect(by['c']!.deadlineBadge(today), isNull);
      // apply_until 이 없으면 today + days_left 로 센다
      expect(by['d']!.daysLeftOn(today), 1);
      expect(by['e']!.deadlineBadge(today), isNull);
    });

    test('저장한 목록을 다음 날 보면 D-day 를 다시 세고 지난 건 뺀다', () {
      final f = BenefitHubFeed.fromJson(page([item('a', until: '2026-12-23'), item('b', until: '2026-12-25')]));
      final tomorrow = DateTime(2026, 12, 24);
      expect([for (final b in f.live(tomorrow)) b.id], ['b']);
      expect(f.items.last.deadlineBadge(tomorrow), 'D-1');
    });

    test('대학생 배지 · 가격 · 가까운 매장', () {
      final f = BenefitHubFeed.fromJson(page([
        item('a', scope: 'student_only', campus: '경북대', priceFrom: 7400, priceTo: 4900,
            storeState: 'near', nearStore: {'name': '경북대', 'm': 441, 'lat': 35.89, 'lng': 128.6}),
        item('b', scope: 'student_only', priceFrom: 7400, storeState: 'unknown'),
        item('c', scope: 'student_ok', storeState: 'near', nearStore: {'name': '북문점', 'm': 1234}),
      ]));
      final [a, b, c] = f.items;
      expect(a.studentBadge, '경북대 한정');
      expect(b.studentBadge, '대학생 전용');
      expect(c.studentBadge, isNull);
      expect(a.priceLine, '7,400원 → 4,900원');
      expect(b.priceLine, isNull);
      expect(a.nearStoreLabel, '경북대 441m');
      expect(b.nearStoreLabel, isNull, reason: 'unknown 은 「매장 없음」이 아니라 아무것도 안 쓴다');
      expect(c.nearStoreLabel, '북문점 1.2km');
    });

    test('단과대 이름이 아닌 college 는 학교 이름으로', () {
      String? badge(String? college, {String? campus = '영남대'}) => BenefitHubFeed.fromJson(page([
            {...item('a', scope: 'student_only', campus: campus), 'college': college},
          ])).items.single.studentBadge;
      expect(badge('IT대학'), 'IT대학 한정');
      expect(badge('자율전공학부'), '자율전공학부 한정');
      expect(badge('간호학과'), '간호학과 한정');
      expect(badge('총동아리연합회'), '영남대 한정');
      expect(badge('총동아리연합회', campus: null), '대학생 전용');
      expect(badge(null), '영남대 한정');
    });

    test('버튼: none 이면 없음, 모르는 종류는 그대로, 앱 버튼은 안드로이드 주소로', () {
      final f = BenefitHubFeed.fromJson(page([
        item('a', cta: {'kind': 'none'}),
        item('b', cta: {'kind': 'brand_new', 'label': '새 버튼', 'url': 'https://example.com/n'}),
        item('c',
            cta: {'kind': 'app', 'label': '앱에서 받기', 'url': 'https://apps.apple.com/kr/app/id1'},
            iosUrl: 'https://apps.apple.com/kr/app/id1',
            androidUrl: 'https://play.google.com/store/apps/details?id=x'),
        item('d',
            cta: {'kind': 'app', 'label': '앱에서 받기', 'url': 'https://apps.apple.com/kr/app/id2'},
            iosUrl: 'https://apps.apple.com/kr/app/id2'),
      ]));
      final [a, b, c, d] = f.items;
      expect(a.hasButton, isFalse);
      expect(b.cta!.kind, CtaKind.unknown);
      expect(b.ctaLabel, '새 버튼');
      expect(b.outUrl, 'https://example.com/n');

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(c.outUrl, 'https://apps.apple.com/kr/app/id1');
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(c.outUrl, 'https://play.google.com/store/apps/details?id=x');
      expect(d.outUrl, 'https://example.com/src/d', reason: '안드로이드에 iOS 스토어를 열지 않는다');
      expect(d.ctaLabel, '상세 보기');
      expect(d.receivesDirectly, isFalse);
      expect(c.ctaLabel, '앱에서 받기');
      debugDefaultTargetPlatformOverride = null;
    });

    test('대상 「원문에 없음」은 빈칸, 열리는 시각은 앞으로 올 때만', () {
      final f = BenefitHubFeed.fromJson(page([
        {...item('a'), 'audience': '원문에 없음', 'opens_at': '2026-12-23 11:00'},
        {...item('b'), 'audience': '누구나(조건은 원문에 없음)', 'opens_at': '2026-12-23 09:00'},
        {...item('c'), 'opens_at': null},
      ]));
      final [a, b, c] = f.items;
      expect(a.audience, isNull);
      expect(b.audience, '누구나(조건은 원문에 없음)');
      expect([a, b, c].map((e) => e.opensLater(today)), [true, false, false]);
      expect(a.opensLater(DateTime(2026, 12, 23, 11)), isFalse);
    });

    test('묶음은 허브 차례 그대로, 0 건은 숨김 · 묶음 안 순서도 그대로', () {
      final f = BenefitHubFeed.fromJson(page([item('z'), item('y', group: 'cvs'), item('x')]));
      expect([for (final g in f.visibleGroups(today)) g.key], ['cafe', 'cvs']);
      expect([for (final b in f.inGroup('cafe', today)) b.id], ['z', 'x']);
      expect([for (final b in f.featured(today, count: 2)) b.id], ['z', 'y']);
    });

    test('학사력 띠: 내 학교의 첫 줄(끝난 줄은 건너뜀), 날짜로 다시 센다', () {
      final f = BenefitHubFeed.fromJson(page([item('a')]));
      final band = f.academicBand('경북대', today)!;
      expect(band.title, '성적 확인');
      expect(band.bandLabel(today), '시작까지 8일');
      expect(f.academicBand('영남대', today), isNull);
      expect(f.academicBand('경북대', DateTime(2027, 1, 7))!.bandLabel(DateTime(2027, 1, 7)), '오늘 마감');
    });
  });

  group('끝까지 받기', () {
    test('next_offset 이 null 이 될 때까지, 위치 넷째 자리 + 학교', () async {
      final calls = <Map<String, String>>[];
      final src = HubApiSource(
        cache: MemCache(),
        location: () async => const LatLon(35.888612, 128.610345),
        fetchPage: (q) async {
          calls.add(q);
          return switch (q['offset']) {
            '0' => page([item('a'), item('b')], next: 2),
            _ => page([item('c')]),
          };
        },
      );
      final feed = await src.load(campus: '경북대');
      expect([for (final b in feed.items) b.id], ['a', 'b', 'c']);
      expect(calls.first, {'lat': '35.8886', 'lng': '128.6103', 'campus': '경북대', 'limit': '200', 'offset': '0'});
      expect(calls.map((q) => q['offset']), ['0', '2']);
      expect(feed.fromCache, isFalse);
    });

    test('받는 중 synced_at 이 바뀌면 처음부터, 겹친 id 는 한 번만', () async {
      var round = 0;
      final src = HubApiSource(
        cache: MemCache(),
        location: () async => null,
        fetchPage: (q) async {
          if (q['offset'] == '0') round++;
          if (round == 1) {
            return q['offset'] == '0'
                ? page([item('a'), item('b')], next: 2)
                : page([item('b'), item('c')], synced: 'NEW'); // 갱신이 끼어듦
          }
          return q['offset'] == '0'
              ? page([item('a'), item('b')], next: 2, synced: 'NEW')
              : page([item('b'), item('c')], synced: 'NEW');
        },
      );
      final feed = await src.load();
      expect(round, 2);
      expect([for (final b in feed.items) b.id], ['a', 'b', 'c']);
    });

    test('갱신이 계속 겹치면 두 번까지만 다시 받는다', () async {
      var n = 0;
      final src = HubApiSource(
        cache: MemCache(),
        location: () async => null,
        fetchPage: (q) async => page([item('i${n++}')], next: q['offset'] == '0' ? 1 : null, synced: 's$n'),
      );
      final feed = await src.load();
      expect(feed.items, hasLength(2));
      expect(n, 6); // 처음 + 다시 두 번, 한 번에 두 쪽
    });
  });

  group('연결이 안 될 때', () {
    test('같은 학교로 저장한 목록을 보이고, 없으면 실패 표시', () async {
      final cache = MemCache();
      var fail = false;
      var clock = DateTime(2026, 12, 23, 9);
      final src = HubApiSource(
        cache: cache,
        location: () async => null,
        clock: () => clock,
        fetchPage: (q) async {
          if (fail) throw Exception('offline');
          return page([item('a', until: '2026-12-23'), item('b', until: '2026-12-30')]);
        },
      );
      expect((await src.load(campus: '경북대')).fromCache, isFalse);
      expect(cache.snap!.campus, '경북대');

      fail = true;
      clock = clock.add(const Duration(hours: 1));
      final cached = await src.load(campus: '경북대');
      expect(cached.fromCache, isTrue);
      expect(cached.savedAt, DateTime(2026, 12, 23, 9));
      expect([for (final b in cached.live(DateTime(2026, 12, 24))) b.id], ['b']);

      final other = await src.load(campus: '계명대');
      expect(other.failed, isTrue, reason: '다른 학교 목록은 보이지 않는다');
      expect(other.items, isEmpty);
    });

    testWidgets('5초 넘게 답이 없으면 저장본 먼저, 늦게 온 새 목록은 onUpdate 로', (tester) async {
      final cache = MemCache()
        ..snap = HubFeedSnapshot(
            json: page([item('old', until: null)]), savedAt: DateTime(2026, 12, 23, 7), campus: '경북대');
      final src = HubApiSource(
        cache: cache,
        location: () async => null,
        clock: () => today,
        fetchPage: (q) => Future.delayed(const Duration(seconds: 8), () => page([item('new')])),
      );
      BenefitHubFeed? first, late;
      src.load(campus: '경북대', onUpdate: (f) => late = f).then((f) => first = f);
      await tester.pump(const Duration(seconds: 4));
      expect(first, isNull);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(first!.fromCache, isTrue);
      expect(first!.items.single.id, 'old');
      expect(late, isNull);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(late!.items.single.id, 'new');
      expect(late!.fromCache, isFalse);
      expect((cache.snap!.json['items'] as List).single['id'], 'new');
    });

    testWidgets('저장본이 없으면 5초가 지나도 기다린다', (tester) async {
      final src = HubApiSource(
        cache: MemCache(),
        location: () async => null,
        clock: () => today,
        fetchPage: (q) => Future.delayed(const Duration(seconds: 8), () => page([item('new')])),
      );
      BenefitHubFeed? first;
      src.load(campus: '경북대').then((f) => first = f);
      await tester.pump(const Duration(seconds: 6));
      expect(first, isNull);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(first!.items.single.id, 'new');
    });

    test('items 가 없는 응답은 저장본을 덮지 않는다', () async {
      final kept = HubFeedSnapshot(
          json: page([item('old', until: null)]), savedAt: DateTime(2026, 12, 23, 7), campus: '경북대');
      final cache = MemCache()..snap = kept;
      final src = HubApiSource(
        cache: cache,
        location: () async => null,
        clock: () => today,
        fetchPage: (q) async => {'detail': 'x'},
      );
      final feed = await src.load(campus: '경북대');
      expect(feed.items.single.id, 'old');
      expect(feed.fromCache, isTrue);
      expect(cache.snap, same(kept));
    });

    test('같은 조건으로 10분 안이면 다시 받지 않는다', () async {
      var calls = 0;
      var clock = DateTime(2026, 12, 23, 9);
      final src = HubApiSource(
        cache: MemCache(),
        location: () async => null,
        clock: () => clock,
        fetchPage: (q) async {
          calls++;
          return page([item('a')]);
        },
      );
      await src.load(campus: '경북대');
      clock = clock.add(const Duration(minutes: 9));
      final again = await src.load(campus: '경북대');
      expect(calls, 1);
      expect(again.fromCache, isFalse, reason: '새것과 같아 「저장한 목록」 표시를 달지 않는다');
      await src.load(campus: '계명대');
      expect(calls, 2, reason: '조건이 다르면 새로 받는다');
      clock = clock.add(const Duration(minutes: 11));
      await src.load(campus: '계명대');
      expect(calls, 3);
    });

    test('마지막 학교는 계정마다 따로 기억한다', () async {
      String token(int id) => 'h.${base64Url.encode(utf8.encode('{"user_id":$id}'))}.s';
      SharedPreferences.setMockInitialValues({'jwt_access_token': token(1)});
      final prefs = await SharedPreferences.getInstance();
      expect(await BenefitProfile.lastCampus(), isNull);
      await BenefitProfile.setLastCampus('경북대');
      await BenefitProfile.setLastCampus('');
      expect(await BenefitProfile.lastCampus(), '경북대');
      await prefs.setString('jwt_access_token', token(2));
      expect(await BenefitProfile.lastCampus(), isNull);
      await prefs.remove('jwt_access_token');
      expect(await BenefitProfile.lastCampus(), isNull, reason: '로그인 전에는 모른다');
    });

    test('저장본 모양이 틀리면 버린다', () {
      expect(HubFeedSnapshot.tryParse({'v': 2, 'feed': {}}), isNull);
      expect(HubFeedSnapshot.tryParse('x'), isNull);
    });
  });
}
