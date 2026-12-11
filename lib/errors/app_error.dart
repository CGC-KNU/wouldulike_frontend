import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/analytics_events.dart';
import '../services/api_client.dart';
import '../utils/analytics_logger.dart';

/// 앱 공통 에러 — 원인을 다섯 갈래로 묶고, 갈래마다 문구 하나를 쓴다(에러 화면 목업 1210 · C 문구 규칙).
///
/// 화면에는 「무엇이 안 됐는지」와 「할 일」만 쓴다. 영어 · 오류 코드 · 예외 내용은 화면에 내지 않고
/// GA4 `app_error`(화면 · 종류 · 상태 코드)로 남긴다.
enum AppErrorKind {
  /// 인터넷 끊김 · 시간 초과
  offline,

  /// 서버 문제(5xx — 앱이 30초까지 다시 해 본 뒤) 또는 알 수 없는 실패
  server,

  /// 로그인이 풀림(긴 토큰까지 만료) — 창 하나로 알린다(session_expiry.dart)
  auth,

  /// 서버가 이유를 준 실패(4xx) — 서버 문구를 그대로 한 줄로
  serverMessage,

  /// 앱 밖으로 못 나감(링크 · 공유)
  external,
}

class AppError {
  const AppError(this.kind, {this.status, this.serverMessage});

  final AppErrorKind kind;

  /// HTTP 상태 코드(있을 때만). GA4 로만 간다.
  final int? status;

  /// [AppErrorKind.serverMessage] 일 때 화면에 그대로 쓰는 서버 문구.
  final String? serverMessage;

  /// 화면 에러 제목(무엇이 안 됐는지).
  String get title => switch (kind) {
        AppErrorKind.offline => '인터넷 연결이 끊겼어요',
        AppErrorKind.server => '잠깐 문제가 생겼어요',
        AppErrorKind.auth => '다시 로그인해 주세요',
        AppErrorKind.serverMessage => serverMessage ?? '잠깐 문제가 생겼어요',
        AppErrorKind.external => '링크를 열지 못했어요',
      };

  /// 설명(할 일). 칸 에러는 이 문장을 제목 아래에 쓴다.
  String get hint => switch (kind) {
        AppErrorKind.offline => '인터넷 연결을 확인하고 다시 시도해 주세요',
        AppErrorKind.server => '잠시 후 다시 시도해 주세요',
        AppErrorKind.auth => '보안을 위해 로그인이 풀렸어요',
        AppErrorKind.serverMessage => '',
        AppErrorKind.external => '',
      };

  /// 「다시 시도」가 뜻이 있는가 — 서버가 이유를 준 실패 · 로그인 풀림은 다시 해도 같다.
  bool get retryable => kind == AppErrorKind.offline || kind == AppErrorKind.server;

  /// 화면 에러에 「계속 안 되면 문의하기」를 붙이는가(민찬 1210) — 앱이 30초까지 다시 해 본 뒤에도 안 될 때.
  bool get offersContact => retryable;

  /// 한 줄(스낵바)용 문장.
  String get snackText => switch (kind) {
        AppErrorKind.offline => '인터넷 연결을 확인해 주세요',
        AppErrorKind.server => '잠깐 문제가 생겼어요. 잠시 후 다시 시도해 주세요',
        AppErrorKind.auth => '다시 로그인해 주세요',
        AppErrorKind.serverMessage => serverMessage ?? '잠깐 문제가 생겼어요',
        AppErrorKind.external => '링크를 열지 못했어요',
      };

  /// 버튼을 눌렀다가 실패한 한 줄. [subject] 는 「초대장을 공유하지 못했어요」처럼 무엇이 안 됐는지.
  /// 인터넷 끊김 · 서버 안내 · 로그인 풀림은 [subject] 보다 그 갈래 문장이 더 쓸모 있어 그대로 쓴다.
  String snackFor(String? subject) {
    if (subject == null) return snackText;
    return switch (kind) {
      AppErrorKind.offline || AppErrorKind.serverMessage || AppErrorKind.auth => snackText,
      AppErrorKind.external => subject,
      AppErrorKind.server => '$subject. 잠시 후 다시 시도해 주세요',
    };
  }

  /// 예외 하나를 갈래로 나눈다. 모르는 예외는 서버 문제로 본다(화면에 예외 내용을 내지 않는다).
  static AppError from(Object error) {
    if (error is AppError) return error;
    if (error is ApiAuthException) return const AppError(AppErrorKind.auth, status: 401);
    if (error is TimeoutException || error is SocketException || error is http.ClientException) {
      return const AppError(AppErrorKind.offline);
    }
    if (error is ApiNetworkException) return const AppError(AppErrorKind.offline);
    if (error is ApiHttpException) {
      final status = error.statusCode;
      if (status >= 500) return AppError(AppErrorKind.server, status: status);
      if (status == 401) return AppError(AppErrorKind.server, status: status); // 갱신 토큰이 살아 있는데 401 — 서버 쪽
      final message = readableServerMessage(error.body);
      return message == null
          ? AppError(AppErrorKind.server, status: status)
          : AppError(AppErrorKind.serverMessage, status: status, serverMessage: message);
    }
    return const AppError(AppErrorKind.server);
  }

  /// GA4 에 남기는 종류 이름.
  String get kindName => kind.name;
}

final _hangul = RegExp(r'[가-힣]');
final _technical = RegExp(r'Exception|Error\b|HTTP|status|Traceback|<[a-z!]', caseSensitive: false);

/// 서버 응답 본문에서 사람에게 보여 줄 한 문장을 꺼낸다. 비었거나 영어 · 기술 문장이면 null
/// (그때는 「잠깐 문제가 생겼어요」).
String? readableServerMessage(String body) {
  String? text;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      for (final key in const ['message', 'detail', 'error', 'msg']) {
        final v = decoded[key];
        if (v is String && v.trim().isNotEmpty) {
          text = v.trim();
          break;
        }
      }
    } else if (decoded is String) {
      text = decoded.trim();
    }
  } catch (_) {
    text = body.trim();
  }
  return readableServerText(text);
}

/// 서버가 준 문장 하나를 화면에 써도 되는지 본다. 한글 문장이고 짧고 기술 문장이 아닐 때만 그대로,
/// 아니면 null(그때는 앱 문구). 예: 「internal error」 · 「not found」 → null.
String? readableServerText(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty || text.length > 80) return null;
  if (!_hangul.hasMatch(text) || _technical.hasMatch(text)) return null;
  return text;
}

/// 에러가 화면에 나갈 때 GA4 `app_error` 로 남긴다 — 어디서 · 어떤 종류가 · 얼마나 나는지 Probe 에서 본다.
/// [screen] 은 ScreenIds 값이나 짧은 영문 이름(예: benefit.hub).
Future<void> reportAppError(String screen, AppError error, {String shape = 'box'}) {
  return AnalyticsLogger.logEvent(AnalyticsEvents.appError, parameters: {
    'screen': screen,
    'kind': error.kindName,
    'status': error.status ?? 0,
    'shape': shape,
  });
}
