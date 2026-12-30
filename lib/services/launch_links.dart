import 'package:app_links/app_links.dart';

import 'deep_link_service.dart';

/// 앱을 연 링크가 다시 와도 같은 것으로 보는 시간.
const Duration launchLinkRepeatWindow = Duration(seconds: 10);

/// 앱을 연 링크와, 켜진 뒤 들어오는 링크를 한 번씩만 넘긴다.
///
/// 앱을 연 링크는 여러 번 온다. app_links 7 이 [getInitialLink] 와 스트림 첫 값으로 두 번 주고,
/// iOS 27 시뮬레이터에서는 시스템이 켜진 직후(0.3~4초) 한 번 더 보냈다(1230).
/// 그대로 받으면 QR 방문 적립 요청이 두 번 나간다. 그래서 켜진 뒤 [launchLinkRepeatWindow]
/// 안에 온 같은 링크는 모두 건너뛴다. 그 뒤에 같은 링크를 또 누른 것은 그대로 받는다.
Future<void> listenAppLinks(
  void Function(Uri uri, DeepLinkChannel channel) onLink, {
  Future<Uri?> Function()? getInitialLink,
  Stream<Uri>? linkStream,
  Duration repeatWindow = launchLinkRepeatWindow,
}) async {
  Uri? initial;
  try {
    initial = await (getInitialLink ?? AppLinks().getInitialLink)();
    if (initial != null) onLink(initial, DeepLinkChannel.initialLink);
  } on Exception {
    // 플랫폼이 아직 준비되지 않았다. 스트림이 앱을 연 링크를 대신 넘긴다.
  }
  final sinceLaunch = Stopwatch()..start();
  var first = true;
  (linkStream ?? AppLinks().uriLinkStream).listen((uri) {
    // 스트림 첫 값은 플러그인이 다시 준 것이라 시간과 상관없이 거른다.
    final repeated =
        uri == initial && (first || sinceLaunch.elapsed < repeatWindow);
    first = false;
    if (!repeated) onLink(uri, DeepLinkChannel.linkStream);
  });
}
