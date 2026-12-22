import 'dart:async';

import 'package:http/http.dart' as http;

/// 서버(Koyeb)가 쉬다가 첫 요청에 20~40초 503 을 낸다(koyeb-sleep-503). 그동안 읽기 요청은 앱이 알아서
/// 다시 해 보고, 그래도 안 될 때만 에러를 보인다(에러 화면 목업 1210 · A3, 민찬 「30초」).
///
/// - **읽기(GET)만.** 쿠폰 받기 · 스탬프처럼 쓰는 요청은 두 번 받기를 막으려고 다시 안 한다.
/// - 다시 하는 경우: 502 · 503 · 504, 그리고 시간 초과. 인터넷이 아예 끊긴 것(SocketException 등)은
///   기다려도 안 돌아오니 바로 실패로 넘긴다.
/// - 간격 2 · 4 · 8 · 16초, 전체 30초. 한 번 시도는 남은 시간 안에서만 기다린다.
class ReadRetry {
  ReadRetry._();

  static const Duration budget = Duration(seconds: 30);
  static const List<Duration> backoff = [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
  ];

  /// 한 번 시도에 이보다 오래 기다리지 않는다 — 걸려 있는 요청 하나가 30초를 다 먹지 않게.
  static const Duration attemptCap = Duration(seconds: 15);

  static bool isRetryableStatus(int status) => status == 502 || status == 503 || status == 504;

  /// [send] 를 다시 해 가며 부른다. 마지막 응답(502~504 라도)을 돌려주거나, 시간 초과면
  /// [TimeoutException] 을 던진다. [sleep] · [elapsed] 는 테스트용.
  static Future<http.Response> run(
    Future<http.Response> Function() send, {
    Future<void> Function(Duration)? sleep,
    Duration Function()? elapsed,
    Duration total = budget,
  }) async {
    final watch = Stopwatch()..start();
    // 기다린 시간(시간 초과 · 쉰 간격)을 따로 더해 둔다. 실제로는 Stopwatch 가 늘 더 크지만, 시간이
    // 가짜로 흐르는 위젯 테스트(FakeAsync)에서는 Stopwatch 가 멈춰 있어 이 값이 30초를 지켜 준다.
    var spent = Duration.zero;
    final now = elapsed ??
        () {
          final real = watch.elapsed;
          return real > spent ? real : spent;
        };
    final wait = sleep ?? (d) => Future<void>.delayed(d);
    var attempt = 0;
    while (true) {
      final left = total - now();
      final capped = left < attemptCap ? left : attemptCap;
      final limit = capped > Duration.zero ? capped : const Duration(milliseconds: 1);
      http.Response? response;
      Object? timeout;
      try {
        response = await send().timeout(limit);
        if (!isRetryableStatus(response.statusCode)) return response;
      } on TimeoutException catch (e) {
        timeout = e;
        spent += limit;
      }
      final pause = attempt < backoff.length ? backoff[attempt] : null;
      attempt++;
      // 다음 간격을 쉬고 나면 30초를 넘거나 간격을 다 썼으면 여기서 끝낸다
      if (pause == null || now() + pause >= total) {
        if (response != null) return response;
        throw timeout!;
      }
      await wait(pause);
      spent += pause;
    }
  }
}
