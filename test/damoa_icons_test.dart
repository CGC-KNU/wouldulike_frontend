import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/benefit_hub/benefit_widgets.dart';
import 'package:new1/benefit_hub/damoa_icons.dart';
import 'package:new1/benefit_hub/hub_benefit.dart';

HubBenefit benefit(String summary, {String? icon}) => HubBenefit.tryParse({
      'id': summary,
      'origin': 'brand',
      'category': 'life',
      'title': summary,
      'summary': summary,
      'group': 'life',
      'big': '30%',
      'icon': icon,
    })!;

void main() {
  test('그림 이름과 파일이 하나씩 맞는다', () {
    final files = Directory('assets/benefit_hub/icons')
        .listSync()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.svg'))
        .map((n) => n.substring(0, n.length - 4))
        .toSet();
    expect(files, damoaIconTiles.keys.toSet());
  });

  test('허브가 새 그림 이름을 보내면 그대로 쓴다', () {
    for (final k in ['interior', 'dairy', 'appliance']) {
      expect(damoaIconOf(benefit('아무 혜택', icon: k)), k);
    }
    expect(damoaIconOf(benefit('인기 가구 할인', icon: '모르는이름')), 'interior');
  });

  test('이름이 없으면 글에서 가구 · 우유 · 가전을 고른다', () {
    const want = {
      '오늘의집 최대 33% 할인 쿠폰': 'interior',
      'SSF SHOP 침구·가전·주방용품 최대 82% 할인': 'interior',
      '분리수거함 30% 쿠폰': 'home',
      '오늘의집 합격 이력서 무료 받기': 'job',
      '그릭요거트 2종 40% 할인': 'dairy',
      '요거트월드 생딸기 2인 메뉴 반값': 'dairy',
      '펩시 제로 요거트맛 1+1': 'drink',
      '소잘우유 크림빵 2개 5천원': 'bread',
      '다이슨 V8 28만원 할인': 'appliance',
      '삼성스토어 2품목 이상 구매 시 포인트': 'appliance',
      '신진 작가전 무료 관람': 'art',
    };
    want.forEach((text, icon) => expect(damoaIconOf(benefit(text)), icon, reason: text));
  });

  testWidgets('새 그림 3개가 오류 없이 그려진다', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Row(children: [
        for (final k in ['interior', 'dairy', 'appliance']) BenefitThumb(benefit: benefit(k, icon: k)),
      ]),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
