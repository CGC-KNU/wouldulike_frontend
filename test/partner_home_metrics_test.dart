import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/partner_design.dart';
import 'package:new1/partner/widgets/home_metrics.dart';

void main() {
  final bucket = {
    'views': 1234,
    'reach': 890,
    'status': 'ok',
    'captured_at': '2026-11-11T09:00:00+09:00'
  };
  final data = <String, dynamic>{
    'store': {'stamp_enabled': true},
    'metrics': {
      'since': '2026-04-01',
      'coupon_used': {'month': 3, 'total': 17},
      'stamp': {'month': 8, 'total': 45},
      'promotion': {
        'month': bucket,
        'total': {...bucket, 'views': 4567}
      },
      'instagram': {...bucket, 'views': 98765},
      'store_views': {
        'month': 56,
        'total': 789,
        'month_status': 'ok',
        'total_status': 'partial',
        'through': '2026-11-10',
        'available_from': '2026-05-05'
      },
    },
  };

  Widget app(Map<String, dynamic> payload, {double scale = 1}) => MaterialApp(
        theme: PartnerDesign.theme,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Scaffold(
            body: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(children: [
                      PartnerHomeMetrics(data: payload),
                      PartnerInstagramSummary(data: payload)
                    ])))),
      );

  testWidgets('공통 네 카드에 월간·누적을 표시하고 전체 인스타와 일부 기간을 구분한다', (tester) async {
    await tester.pumpWidget(app(data));
    expect(find.text('홍보 게시물 도달·조회'), findsOneWidget);
    expect(find.text('매장 상세 열람'), findsOneWidget);
    expect(find.text('이번 달'), findsNothing);
    expect(find.text('입점 후 누적'), findsNothing);
    expect(find.text('3장 / 누적 17장'), findsOneWidget);
    expect(find.text('8개 / 누적 45개'), findsOneWidget);
    expect(find.textContaining('조회 1,234회'), findsOneWidget);
    expect(find.textContaining('일부 기간입니다.'), findsOneWidget);
    expect(find.text('우주라이크 전체 인스타 성과'), findsOneWidget);
    expect(find.text('조회 98,765회'), findsOneWidget);
    expect(find.text('재방문'), findsNothing);
    expect(find.text('단골 누적'), findsNothing);
  });

  testWidgets('스탬프 미사용과 수집 실패를 실제 0으로 표시하지 않는다', (tester) async {
    await tester.pumpWidget(app({
      'store': {'stamp_enabled': false},
      'metrics': {
        'since': null,
        'promotion': {'status': 'unavailable'},
        'instagram': {'status': 'unavailable'},
        'store_views': {
          'month_status': 'pending',
          'total_status': 'unknown_start'
        }
      },
    }));
    expect(find.text('미사용'), findsOneWidget);
    expect(find.textContaining('집계 준비 중'), findsOneWidget);
    expect(find.textContaining('입점 기준일 미등록'), findsOneWidget);
    expect(find.text('0회'), findsNothing);
    expect(find.text('조회 0회'), findsNothing);
    expect(find.byIcon(Icons.error_outline), findsNWidgets(2));
    for (final text in tester.widgetList<Text>(find.byWidgetPredicate(
        (widget) =>
            widget is Text && (widget.data?.contains('집계 미확인') ?? false)))) {
      expect(text.style?.color, PartnerDesign.red);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('발급이 오면 쿠폰 카드에 발급을 먼저, 사용을 아래에 둔다', (tester) async {
    await tester.pumpWidget(app({
      ...data,
      'metrics': {
        ...data['metrics'] as Map<String, dynamic>,
        'coupon_issued': {'month': 40, 'total': 1200},
      },
    }));
    expect(find.text('쿠폰 발급·사용'), findsOneWidget);
    expect(find.text('쿠폰 사용'), findsNothing);
    expect(find.text('발급 40장 / 누적 1,200장'), findsOneWidget);
    expect(find.text('사용 3장 / 누적 17장'), findsOneWidget);
    expect(find.textContaining('쿠폰 발급은 손님이 받은 쿠폰 수'), findsOneWidget);
  });

  testWidgets('쿠폰·스탬프도 8 미만이면 숨긴다 — 사용만 적으면 발급이 대신 보인다', (tester) async {
    Map<String, dynamic> pay({Map? issued, Map? used, Map? stamp, Map? fav}) =>
        {
          ...data,
          'metrics': {
            ...data['metrics'] as Map<String, dynamic>,
            'coupon_issued': issued,
            'coupon_used': used ?? {'month': 3, 'total': 17},
            'stamp': stamp ?? {'month': 8, 'total': 45},
            if (fav != null) 'favorites': fav,
          },
        };
    // 사용 1장·발급 44장 → 발급만, 숨겨진 게 없으니 대체 카드도 없다
    await tester.pumpWidget(app(pay(
        issued: {'month': 5, 'total': 44}, used: {'month': 1, 'total': 1})));
    expect(find.text('쿠폰 발급'), findsOneWidget);
    expect(find.text('5장 / 누적 44장'), findsOneWidget);
    expect(find.textContaining('사용 '), findsNothing);
    expect(find.text('쿠폰 사용'), findsNothing);
    expect(find.text('손님 반응'), findsNothing);
    expect(find.text('매장을 찜한 손님'), findsNothing);
    // 스탬프도 같다 — 숨기고 그 자리에 찜 수가 온다
    await tester.pumpWidget(app(
        pay(stamp: {'month': 1, 'total': 4}, fav: {'month': 2, 'total': 9})));
    expect(find.text('스탬프 적립'), findsNothing);
    expect(find.text('매장을 찜한 손님'), findsOneWidget);
    expect(find.text('9명'), findsOneWidget);
  });

  testWidgets('적어서 숨긴 자리는 찜 수로, 찜도 없으면 「모으는 중」으로 채운다', (tester) async {
    Map<String, dynamic> pay(Map<String, dynamic> m) => {
          ...data,
          'metrics': {
            ...data['metrics'] as Map<String, dynamic>,
            'coupon_issued': {'month': 0, 'total': 3},
            'coupon_used': {'month': 0, 'total': 1},
            'store_views': {'month': 0, 'total': null},
            ...m,
          },
        };
    // 발급·사용·열람이 모두 적다 → 쿠폰·열람 카드 없이 찜 한 칸
    await tester.pumpWidget(app(pay({
      'favorites': {'month': 0, 'total': 4}
    })));
    expect(find.text('쿠폰 발급·사용'), findsNothing);
    expect(find.text('쿠폰 발급'), findsNothing);
    expect(find.text('매장 상세 열람'), findsNothing);
    expect(find.text('매장을 찜한 손님'), findsOneWidget);
    expect(find.text('4명'), findsOneWidget);
    expect(find.text('지금 찜해 둔 손님 수예요'), findsOneWidget);
    // 찜이 없으면 안내 한 칸
    await tester.pumpWidget(app(pay({})));
    expect(find.text('매장 상세 열람'), findsNothing);
    expect(find.text('손님 반응'), findsOneWidget);
    expect(find.text('모으는 중'), findsOneWidget);
    expect(find.text('0회'), findsNothing);
  });

  testWidgets('보여 줄 지표가 없으면 홍보 게시물 카드 하나만 크게 보인다', (tester) async {
    Map<String, dynamic> sparse({Map<String, dynamic>? promotion}) => {
          'store': {'stamp_enabled': false},
          'metrics': {
            'as_of': '2026-11-29T10:00:00+09:00',
            'coupon_issued': {'month': 0, 'total': 1},
            'coupon_used': {'month': 0, 'total': 0},
            'store_views': {'month': 0, 'total': null},
            'promotion': promotion ??
                {
                  'month': {...bucket, 'views': 1872, 'reach': 687, 'posts': 1},
                  'total': {...bucket, 'views': 1872, 'reach': 687, 'posts': 1},
                },
          },
        };
    await tester.pumpWidget(app(sparse()));
    expect(find.text('홍보 게시물 도달·조회'), findsOneWidget);
    expect(find.text('미사용'), findsNothing);
    expect(find.text('손님 반응'), findsNothing);
    expect(find.text('매장 상세 열람'), findsNothing);
    expect(find.text('스탬프 적립'), findsNothing);
    // 크게: 둘째 줄(도달)도 큰 글자
    final reach = tester.widget<Text>(find.byWidgetPredicate((w) =>
        w is Text &&
        (w.textSpan?.toPlainText().startsWith('도달 687') ?? false)));
    expect(reach.style?.fontSize, 26);
    // 홍보 수치가 없으면 안내 카드로 돌아간다
    await tester.pumpWidget(app(sparse(promotion: {'status': 'unavailable'})));
    expect(find.text('손님 반응'), findsOneWidget);
  });

  testWidgets('이번 달 게시물이 없으면 홍보는 누적만, 새 게시물이 올라온 달은 그 달과 누적을 보인다',
      (tester) async {
    Map<String, dynamic> withPromo(int monthPosts, {String? status}) => {
          ...data,
          'metrics': {
            ...data['metrics'] as Map<String, dynamic>,
            'as_of': '2026-11-29T10:00:00+09:00',
            'promotion': {
              'month': {
                ...bucket,
                'posts': monthPosts,
                if (monthPosts == 0) ...{'views': 0, 'reach': 0},
                if (status != null) 'status': status,
                if (status == 'unmapped') ...{'views': null, 'reach': null},
              },
              'total': {...bucket, 'views': 4567, 'posts': 3},
            },
          },
        };

    await tester.pumpWidget(app(withPromo(0)));
    expect(find.text('누적 조회 4,567회'), findsOneWidget);
    expect(find.text('누적 도달 890'), findsOneWidget);
    expect(find.textContaining('조회 0회'), findsNothing);
    expect(find.textContaining('11월'), findsNothing);
    expect(find.text('2026-11-11 수집'), findsOneWidget);

    await tester.pumpWidget(app(withPromo(1)));
    expect(find.text('11월 조회 1,234회 / 누적 4,567회'), findsOneWidget);
    expect(find.text('도달 890 / 누적 890'), findsOneWidget);

    // 동명 매장 게시물이 연결을 기다리면 이번 달 게시물이 있을 수 있다 — 누적만으로 바꾸지 않는다.
    await tester.pumpWidget(app(withPromo(0, status: 'unmapped')));
    expect(find.text('11월 조회 — / 누적 4,567회'), findsOneWidget);
    expect(find.textContaining('게시물 연결 확인 필요'), findsOneWidget);
  });

  testWidgets('매장 상세 열람 누적이 8회 미만이면 카드를 숨기고, 모르면 숨기지 않는다', (tester) async {
    Map<String, dynamic> withViews(Map<String, dynamic> v) => {
          ...data,
          'metrics': {
            ...data['metrics'] as Map<String, dynamic>,
            'store_views': v
          },
        };
    await tester.pumpWidget(app(withViews({'month': 2, 'total': 7})));
    expect(find.text('매장 상세 열람'), findsNothing);
    await tester.pumpWidget(app(withViews({'month': 2, 'total': 8})));
    expect(find.text('매장 상세 열람'), findsOneWidget);
    await tester.pumpWidget(app(
        withViews({'month': null, 'total': null, 'month_status': 'pending'})));
    expect(find.text('매장 상세 열람'), findsOneWidget);
  });

  testWidgets('320px·큰 글자에서도 지표가 넘치지 않는다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app({
      ...data,
      'metrics': {
        ...data['metrics'] as Map<String, dynamic>,
        'as_of': '2026-11-29T10:00:00+09:00',
        'coupon_issued': {'month': 12345, 'total': 1234567},
      },
    }, scale: 2));
    expect(tester.takeException(), isNull);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -1500));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
