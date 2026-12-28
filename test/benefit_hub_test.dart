import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/benefit_hub/benefit_sheets.dart';
import 'package:new1/benefit_hub/guest_main_screen.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';

BenefitHubFeed _sample() => BenefitHubFeed.fromJson(jsonDecode(
        File('assets/benefit_hub/sample_feed.json').readAsStringSync())
    as Map<String, dynamic>);

HubBenefit _b({
  bool always = false,
  String? from,
  String? until,
}) =>
    HubBenefit.tryParse({
      'id': 'x',
      'origin': 'brand',
      'title': 't',
      'summary': 's',
      'always': always,
      'apply_from': from,
      'apply_until': until,
    })!;

void main() {
  final dec9 = DateTime(2026, 12, 9, 15);

  group('샘플 데이터', () {
    test('모든 줄이 읽히고 id 가 겹치지 않는다', () {
      final raw = jsonDecode(
              File('assets/benefit_hub/sample_feed.json').readAsStringSync())
          as Map<String, dynamic>;
      final feed = _sample();
      expect(feed.isSample, isTrue);
      expect(feed.items.length, (raw['items'] as List).length,
          reason: '읽지 못하고 빠진 줄이 있다');
      expect(feed.items.map((b) => b.id).toSet().length, feed.items.length);
    });

    test('학생회 줄은 학교가 있고, 받기 링크가 있다', () {
      for (final b in _sample().items) {
        if (b.origin == BenefitOrigin.council) {
          expect(b.campus, isNotNull, reason: b.id);
        }
        expect(b.outUrl, isNotNull, reason: '${b.id} 받기 링크 없음');
      }
    });

    test('경북대 공과대학 · 총학 제휴 수', () {
      final feed = _sample();
      expect(feed.councilCount('경북대', '공과대학', dec9), 12);
      expect(feed.councilCount('경북대', null, dec9), 1);
      expect(feed.councilCount('영남대', '공과대학', dec9), 0);
    });

    test('지금 쓰기 좋은 혜택에 다른 단과대 학생회 제휴는 안 섞인다', () {
      final feed = _sample();
      final eng = feed.goodNow('경북대', '공과대학', dec9).map((b) => b.id);
      expect(eng, contains('c-eng-7'));
      final it = feed.goodNow('경북대', 'IT대학', dec9).map((b) => b.id);
      expect(it, isNot(contains('c-eng-7')));
      expect(it, contains('b-2'));
    });

    test('학사력 띠: 세 학교 모두 기말 D-5, 끝나면 다음 시기로 넘어간다', () {
      final feed = _sample();
      for (final campus in ['경북대', '영남대', '계명대']) {
        final term = feed.termFor(campus, dec9);
        expect(term?.shortName, '시험기간', reason: campus);
        expect(term?.ddayLabel(dec9), 'D-5', reason: campus);
      }
      expect(feed.termFor('경북대', DateTime(2026, 12, 15))?.ddayLabel(
              DateTime(2026, 12, 15)),
          '진행 중');
      expect(feed.termFor('경북대', DateTime(2026, 12, 19))?.shortName, '방학');
      expect(feed.termFor('영남대', DateTime(2026, 12, 19))?.shortName, '계절학기');
      expect(feed.termFor('경북대', DateTime(2027, 2, 1)), isNull);
      expect(feed.termFor('대구대', dec9), isNull);
    });

    test('학사력: 학교마다 남은 일정만, 시작 순서로', () {
      final feed = _sample();
      final knu = feed.academicFor('경북대', dec9)!;
      expect(knu.sourceUrl, startsWith('https://www.knu.ac.kr'));
      expect(knu.upcoming(dec9).map((e) => e.title).toList(),
          ['보강 기간', '기말고사', '동계방학 시작', '겨울 계절수업 개강']);
      // 12/12 이면 보강은 지났다.
      expect(knu.upcoming(DateTime(2026, 12, 12)).first.title, '기말고사');
      final kmu = feed.academicFor('계명대', dec9)!.upcoming(dec9);
      expect(kmu.first.statusLabel(dec9), '진행 중');
      expect(kmu.firstWhere((e) => e.title == '2학기 휴학 마감').statusLabel(
              DateTime(2026, 12, 11)),
          '오늘');
      final yu = feed.academicFor('영남대', dec9)!.upcoming(dec9);
      expect(yu.first.dateLabel, '12/14 (월) ~ 12/18 (금)');
      expect(yu.first.statusLabel(dec9), 'D-5');
      expect(yu[1].dateLabel, '12/21 (월) · 12/23 (수)');
      expect(feed.academicFor('영남대', DateTime(2027, 1, 14)), isNull);
      expect(feed.academicFor('대구대', dec9), isNull);
    });

    test('접수 끝난 공공 지원은 다음 회차 안내가 있으면 남는다', () {
      final ids = _sample().publicSupport(dec9).map((b) => b.id);
      expect(ids, contains('p-4'));
    });
  });

  group('기간 표시', () {
    test('상시 · 기간 없음 · 임박 · 넉넉 · 예정 · 마감', () {
      expect(BenefitPeriod.of(_b(always: true), dec9).label, '상시');
      expect(BenefitPeriod.of(_b(), dec9).label, '기간 글에 없음');
      final soon = BenefitPeriod.of(_b(until: '2026-12-31'), dec9);
      expect((soon.label, soon.isUrgent), ('D-22', true));
      expect(BenefitPeriod.of(_b(until: '2026-12-09'), dec9).label, '오늘 마감');
      expect(BenefitPeriod.of(_b(until: '2027-03-01'), dec9).label, '3/1까지');
      expect(BenefitPeriod.of(_b(from: '2026-12-15'), dec9).label, '12/15 열림');
      expect(BenefitPeriod.of(_b(until: '2026-12-08'), dec9).kind,
          PeriodKind.closed);
    });

    test('출처 · 제목이 없으면 줄을 버린다', () {
      expect(HubBenefit.tryParse({'id': 1, 'origin': 'x', 'title': 'a', 'summary': 'b'}),
          isNull);
      expect(HubBenefit.tryParse({'id': 1, 'origin': 'brand', 'summary': 'b'}),
          isNull);
      expect(HubBenefit.tryParse('nope'), isNull);
    });
  });


  testWidgets('로그인 전 가입 카드: 룰렛 식당이 있으면 그 쿠폰, 닫기 없음', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GuestSignupCard(pickedRestaurant: '한끼갈비', onTap: () => taps++),
      ),
    ));
    expect(find.text('한끼갈비 첫 쿠폰이 기다려요'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing);
    await tester.tap(find.text('로그인하고 쿠폰 받기'));
    expect(taps, 1);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GuestSignupCard(pickedRestaurant: null, onTap: () {}),
      ),
    ));
    expect(find.text('가입하면 바로 쓰는 쿠폰이 있어요'), findsOneWidget);
  });

  testWidgets('단과대 고르기: 제휴 있는 곳이 위, 동그라미는 한 줄로, 고르기 전에는 저장 못 함', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: CollegePickerSheet(
          campus: '경북대',
          colleges: ['가대학', '이름이 아주 긴 단과대학', '다대학', '라대학', '마대학', '바대학'],
          counts: {'바대학': 3},
          current: null,
          firstVisit: true,
        ),
      ),
    ));
    expect(find.text('제휴 3'), findsOneWidget);
    expect(find.textContaining('준비 중'), findsNothing);
    expect(tester.getTopLeft(find.text('바대학')).dy < tester.getTopLeft(find.text('가대학')).dy, isTrue);
    final x = {
      for (final e in find.byIcon(Icons.radio_button_off_rounded).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dx
    };
    expect(x, hasLength(1));
    expect(find.text('단과대를 먼저 골라 주세요'), findsOneWidget);
    await tester.tap(find.text('바대학'));
    await tester.pump();
    expect(find.text('단과대를 먼저 골라 주세요'), findsNothing);
  });
}
