import 'package:app_links/app_links.dart';

import 'deep_link_service.dart';

/// 앱을 연 링크와, 켜진 뒤 들어오는 링크를 한 번씩만 넘긴다.
///
/// app_links 7 은 앱을 연 링크를 [getInitialLink] 로도 주고 스트림 첫 값으로도 다시 준다.
/// 그대로 받으면 열람 기록과 방문 적립이 두 번 돈다. 그래서 첫 값이 앱을 연 링크와
/// 같을 때만 한 번 건너뛴다. 나중에 같은 링크를 또 누른 것은 그대로 받는다.
Future<void> listenAppLinks(
  void Function(Uri uri, DeepLinkChannel channel) onLink, {
  Future<Uri?> Function()? getInitialLink,
  Stream<Uri>? linkStream,
}) async {
  Uri? initial;
  try {
    initial = await (getInitialLink ?? AppLinks().getInitialLink)();
    if (initial != null) onLink(initial, DeepLinkChannel.initialLink);
  } on Exception {
    // 플랫폼이 아직 준비되지 않았다. 스트림이 앱을 연 링크를 대신 넘긴다.
  }
  var first = true;
  (linkStream ?? AppLinks().uriLinkStream).listen((uri) {
    final replayed = first && uri == initial;
    first = false;
    if (!replayed) onLink(uri, DeepLinkChannel.linkStream);
  });
}
