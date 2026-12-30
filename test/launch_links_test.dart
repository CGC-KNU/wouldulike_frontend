import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:new1/services/deep_link_service.dart';
import 'package:new1/services/launch_links.dart';

void main() {
  final a = Uri.parse('wouldulike://restaurant/1');
  final b = Uri.parse('wouldulike://restaurant/2');

  Future<List<(Uri, DeepLinkChannel)>> run(
      Future<Uri?> Function() initial, List<Uri> events,
      {Duration window = launchLinkRepeatWindow}) async {
    final got = <(Uri, DeepLinkChannel)>[];
    final stream = StreamController<Uri>();
    await listenAppLinks((u, c) => got.add((u, c)),
        getInitialLink: initial,
        linkStream: stream.stream,
        repeatWindow: window);
    events.forEach(stream.add);
    await stream.close();
    return got;
  }

  test('앱을 연 링크가 스트림으로 다시 와도 한 번만 처리한다', () async {
    expect(await run(() async => a, [a]), [(a, DeepLinkChannel.initialLink)]);
  });

  test('켜진 직후 시스템이 같은 링크를 또 보내도 한 번만 처리한다', () async {
    expect(
        await run(() async => a, [a, a]), [(a, DeepLinkChannel.initialLink)]);
  });

  test('같은 링크를 나중에 또 누르면 다시 처리한다', () async {
    expect(await run(() async => a, [a, a], window: Duration.zero), [
      (a, DeepLinkChannel.initialLink),
      (a, DeepLinkChannel.linkStream),
    ]);
  });

  test('다른 링크와 링크 없이 연 경우는 그대로 받는다', () async {
    expect(await run(() async => a, [b]), [
      (a, DeepLinkChannel.initialLink),
      (b, DeepLinkChannel.linkStream),
    ]);
    expect(await run(() async => null, [a]), [(a, DeepLinkChannel.linkStream)]);
  });

  test('초기 링크를 못 읽어도 스트림으로 받는다', () async {
    expect(await run(() async => throw Exception('x'), [a]),
        [(a, DeepLinkChannel.linkStream)]);
  });
}
