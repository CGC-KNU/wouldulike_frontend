import 'package:flutter/foundation.dart';

/// 로그인이 풀렸다는 신호 — 짧은 토큰을 조용히 새로 받는 데 실패하고 긴 토큰까지 끝났을 때만 울린다
/// (api_client `_sendWithAuthRetry`). 사용자가 직접 로그아웃한 것은 여기로 안 온다.
///
/// 앱 맨 위(main.dart)가 듣고 창 하나를 띄운다(에러 화면 목업 1210 · B2, 민찬 「창으로」).
/// 여러 요청이 한꺼번에 실패해도 창은 한 번 — [count] 가 올라가는 것만 보고, 창이 떠 있는 동안은 무시한다.
class SessionExpiry {
  SessionExpiry._();

  static final ValueNotifier<int> count = ValueNotifier<int>(0);

  static void notify() => count.value++;
}
