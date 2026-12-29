// 키가 작은 화면(갤럭시 Z 플립 바깥 화면, 아이폰 듀오 바깥 화면 등)에서 버튼이 잘리지 않는지.
//
// 크기는 기기 픽셀을 논리 크기로 옮긴 어림값이다.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:new1/benefit_hub/benefit_hub_source.dart';
import 'package:new1/login_screen.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:new1/widgets/short_screen.dart';

class _Device {
  const _Device(this.name, this.width, this.height, this.top, this.bottom);
  final String name;
  final double width, height, top, bottom;
}

const _devices = [
  _Device('iPhone 15', 390, 844, 47, 34),
  _Device('iPhone SE', 375, 667, 20, 0),
  _Device('Z 플립 바깥 화면', 361, 399, 24, 0),
  _Device('Z 폴드 바깥 화면', 369, 905, 32, 24),
  _Device('Z 폴드 펼침 가로', 832, 750, 24, 24),
  _Device('아이폰 듀오 바깥 화면', 466, 678, 54, 34),
  _Device('아이폰 듀오 펼침 가로', 890, 626, 24, 21),
];

void _setDevice(WidgetTester tester, _Device d) {
  tester.view.physicalSize = Size(d.width, d.height) * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(top: d.top * 3, bottom: d.bottom * 3);
  tester.view.viewPadding =
      FakeViewPadding(top: d.top * 3, bottom: d.bottom * 3);
  addTearDown(tester.view.reset);
}

void main() {
  for (final damoa in [false, true]) {
    group('로그인 화면(다모아 ${damoa ? '켬' : '끔'}) — 버튼이 화면 안에 다 보인다', () {
      for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
        for (final d in _devices) {
          testWidgets('${platform.name} · ${d.name}', (tester) async {
            BenefitTab.debugEnabled = damoa;
            addTearDown(() => BenefitTab.debugEnabled = null);
            _setDevice(tester, d);
            debugDefaultTargetPlatformOverride = platform;
            await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
            await tester.pump();
            debugDefaultTargetPlatformOverride = null;

            expect(tester.takeException(), isNull);
            // 「지금은 괜찮아요」는 둘러볼 곳(다모아)이 켜졌을 때만 있다.
            final skip = find.text('지금은 괜찮아요');
            expect(skip, damoa ? findsOneWidget : findsNothing);
            final buttons = [
              if (damoa) skip,
              find.byType(ElevatedButton),
              if (platform == TargetPlatform.iOS)
                find.byType(SignInWithAppleButton),
            ];
            for (final button in buttons) {
              expect(button, findsOneWidget);
              expect(tester.getRect(button).bottom,
                  lessThanOrEqualTo(d.height - d.bottom));
              // 버튼이 다른 것에 가리지 않고 눌린다.
              expect(button.hitTestable(), findsOneWidget);
            }
          });
        }
      }
    });
  }

  Widget pickScreen() => MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: ShortScreenLayout(
              builder: (context, compact) => Column(
                children: [
                  const SizedBox(height: 260, child: Text('고정 머리')),
                  if (compact)
                    SizedBox(
                      height: kShortScreenListHeight,
                      child: ListView(
                        children: [
                          for (var i = 0; i < 30; i++) Text('식당 $i'),
                        ],
                      ),
                    )
                  else
                    Expanded(
                      child: ListView(
                        children: [
                          for (var i = 0; i < 30; i++) Text('식당 $i'),
                        ],
                      ),
                    ),
                  ElevatedButton(onPressed: () {}, child: const Text('받기')),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('ShortScreenLayout — 넉넉하면 목록이 남는 자리를 채우고 스크롤 없음', (tester) async {
    _setDevice(tester, _devices.first);
    await tester.pumpWidget(pickScreen());
    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsNothing);
    expect(find.text('받기').hitTestable(), findsOneWidget);
  });

  testWidgets('ShortScreenLayout — 플립 바깥 화면에서 넘치지 않고 스크롤로 버튼에 닿는다',
      (tester) async {
    _setDevice(tester, _devices[2]);
    await tester.pumpWidget(pickScreen());
    expect(tester.takeException(), isNull);
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    await tester.scrollUntilVisible(find.text('받기'), 100,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('받기').hitTestable(), findsOneWidget);
  });

  Widget doneScreen() => MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: ScrollWhenShort(
              child: Column(
                children: [
                  const Spacer(),
                  const SizedBox(height: 200, child: Text('사용 완료')),
                  const Spacer(),
                  const SizedBox(height: 260, child: Text('스탬프 카드')),
                  TextButton(onPressed: () {}, child: const Text('괜찮아요')),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('ScrollWhenShort — 넉넉하면 Spacer 로 버튼이 맨 아래에 붙는다', (tester) async {
    final d = _devices.first;
    _setDevice(tester, d);
    await tester.pumpWidget(doneScreen());
    expect(tester.takeException(), isNull);
    final rect = tester.getRect(find.byType(TextButton));
    expect(rect.bottom, closeTo(d.height - d.bottom, 0.5));
  });

  testWidgets('ScrollWhenShort — 플립 바깥 화면에서 넘치지 않고 스크롤로 버튼에 닿는다',
      (tester) async {
    _setDevice(tester, _devices[2]);
    await tester.pumpWidget(doneScreen());
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('괜찮아요'), 100,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('괜찮아요').hitTestable(), findsOneWidget);
  });
}
