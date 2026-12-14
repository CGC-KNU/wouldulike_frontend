import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../errors/read_retry.dart';
import '../errors/session_expiry.dart';
import '../utils/jwt_helper.dart';
import 'app_session.dart';

class ApiAuthException implements Exception {
  const ApiAuthException(this.message);
  final String message;

  @override
  String toString() => 'ApiAuthException: $message';
}

class ApiHttpException implements Exception {
  ApiHttpException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  String toString() => 'ApiHttpException(status: $statusCode, body: $body)';
}

class ApiNetworkException implements Exception {
  ApiNetworkException(this.cause);

  final Object cause;

  /// 응답을 기다리다 시간이 다 됐다. 쓰기 요청이면 서버에서 처리됐는지 모른다 —
  /// 같은 요청을 그냥 다시 보내지 말고 상태를 다시 읽어 확인한다.
  bool get isTimeout => cause is TimeoutException;

  @override
  String toString() => 'ApiNetworkException($cause)';
}

class ApiClient {
  static const String _prodBaseUrl =
      'https://deliberate-lenette-coggiri-5ee7b85e.koyeb.app';

  /// 실험실(맥에서 띄운 로컬 백엔드)에 붙을 때만 넘긴다.
  ///   flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
  /// 릴리스 빌드는 이 값을 무시하고 항상 운영 서버를 쓴다.
  static const String _labBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// 운영이 아닌 서버를 보고 있으면 true. GA4 수집을 끄고 화면에 LAB 띠를 단다.
  static const bool isLab = !kReleaseMode && _labBaseUrl != '';

  static const String baseUrl = isLab ? _labBaseUrl : _prodBaseUrl;

  static final http.Client _http = http.Client();

  /// 쓰기(POST · PATCH · PUT · DELETE) 한 번을 기다리는 최대 시간. 이보다 늦으면
  /// [ApiNetworkException] (isTimeout) 을 던진다. 없으면 서버가 멈췄을 때 로딩이 끝나지 않는다(1211).
  /// 쓰기는 두 번 처리될 수 있어 읽기(ReadRetry)처럼 알아서 다시 보내지 않는다.
  static const Duration writeTimeout = Duration(seconds: 20);
  static Completer<bool>? _refreshCompleter;

  /// Only the canonical owner BFF receives the existing app JWT. No redirects.
  static Future<http.Response> ownerRequest(Uri uri,
      {String method = 'GET',
      Map<String, dynamic>? body,
      Map<String, String> extraHeaders = const {},
      http.Client? transport}) async {
    if (extraHeaders.keys.any((key) =>
        !{'idempotency-key', 'x-request-id'}.contains(key.toLowerCase()))) {
      throw ArgumentError('Unsupported owner request header');
    }
    if (isLab) {
      throw StateError('LAB 환경에서는 파트너 서비스를 사용할 수 없습니다.');
    }
    if (uri.scheme != 'https' ||
        uri.host != 'app.wouldulike.kr' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/api/app/owner/')) {
      throw ArgumentError('Unsupported owner origin');
    }
    final revision = AppSession.revision.value;
    Future<http.Response> send() async {
      if (AppSession.changing || revision != AppSession.revision.value) {
        throw StateError('세션이 변경되었습니다.');
      }
      final headers = await _headers();
      if (AppSession.changing || revision != AppSession.revision.value) {
        throw StateError('세션이 변경되었습니다.');
      }
      final req = http.Request(method, uri)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..headers.addAll(extraHeaders);
      if (body != null) req.body = jsonEncode(body);
      final result =
          await http.Response.fromStream(await (transport ?? _http).send(req))
              .timeout(const Duration(seconds: 35));
      if (revision != AppSession.revision.value) {
        throw StateError('세션이 변경되었습니다.');
      }
      return result;
    }

    return _sendWithAuthRetry(
        authenticated: true, sendRequest: send, maxAuthRetries: 1);
  }

  static Uri _resolve(String path, [Map<String, dynamic>? queryParameters]) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri.parse('$baseUrl$normalizedPath').replace(
      queryParameters: queryParameters?.map(
        (key, value) => MapEntry(key, value.toString()),
      ),
    );
  }

  /// 토큰이 곧 만료될 것 같으면 미리 갱신합니다.
  /// 외부에서도 호출 가능한 공개 메서드입니다.
  /// 서버에서 제공하는 만료 시간을 우선 사용합니다.
  static Future<bool> ensureTokenValid() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('jwt_access_token');

    if (token == null || token.isEmpty) {
      return false;
    }

    // 서버에서 제공하는 만료 시간을 우선 사용하여 확인
    final isExpiringSoon =
        await JwtHelper.isAccessTokenExpiringSoon(bufferMinutes: 5);
    if (isExpiringSoon) {
      return await _refreshAccessToken();
    }

    return true;
  }

  /// 내부에서만 사용하는 private 메서드
  static Future<bool> _ensureTokenValid() async {
    return ensureTokenValid();
  }

  static Future<bool> hasAccessToken() async {
    try {
      // prefs 채널이 응답하지 않으면 호출한 화면이 로딩에서 빠져나오지 못한다.
      // 토큰 검사는 부가 판단이므로 막히면 '없음'으로 보고 흐름을 계속한다.
      final prefs = await SharedPreferences.getInstance()
          .timeout(const Duration(seconds: 2));
      final token = prefs.getString('jwt_access_token');
      return token != null && token.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, String>> _headers({
    bool authenticated = true,
    Map<String, String>? extra,
  }) async {
    final headers = <String, String>{
      HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
      HttpHeaders.acceptHeader: 'application/json',
    };

    if (extra != null && extra.isNotEmpty) {
      headers.addAll(extra);
    }

    if (!authenticated) {
      return headers;
    }

    final prefs = await SharedPreferences.getInstance();
    await _ensureTokenValid();
    final latestToken = prefs.getString('jwt_access_token');
    if (latestToken != null && latestToken.isNotEmpty) {
      headers[HttpHeaders.authorizationHeader] = 'Bearer $latestToken';
    }
    return headers;
  }

  static Future<http.Response> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        // 읽기만 — 서버가 깨는 동안(502~504 · 시간 초과) 30초까지 다시 해 본다(1210)
        return await ReadRetry.run(() => _http.get(uri, headers: requestHeaders));
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    final response = await _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
    _throwIfFailed(response);
    return response;
  }

  /// get과 동일하나 4xx/5xx 시 throw 대신 response를 반환한다.
  /// 콘텐츠 미설정(404)처럼 정상적인 빈 상태를 디버거가 잡지 않게 한다.
  static Future<http.Response> getWithoutThrow(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        // 읽기만 — 서버가 깨는 동안(502~504 · 시간 초과) 30초까지 다시 해 본다(1210)
        return await ReadRetry.run(() => _http.get(uri, headers: requestHeaders));
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    return _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
  }

  static Future<http.Response> post(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    final payload = body == null || body is String ? body : jsonEncode(body);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        return await _http
            .post(uri, headers: requestHeaders, body: payload)
            .timeout(writeTimeout);
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    final response = await _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
    _throwIfFailed(response);
    return response;
  }

  /// post와 동일하나 4xx/5xx 시 throw 대신 response 반환 (스택 트레이스 방지)
  static Future<http.Response> postWithoutThrow(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    final payload = body == null || body is String ? body : jsonEncode(body);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        return await _http
            .post(uri, headers: requestHeaders, body: payload)
            .timeout(writeTimeout);
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    return _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
  }

  static Future<http.Response> patch(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    final payload = body == null || body is String ? body : jsonEncode(body);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        return await _http
            .patch(uri, headers: requestHeaders, body: payload)
            .timeout(writeTimeout);
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    final response = await _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
    _throwIfFailed(response);
    return response;
  }

  static Future<http.Response> put(
    String path, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    final payload = body == null || body is String ? body : jsonEncode(body);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        return await _http
            .put(uri, headers: requestHeaders, body: payload)
            .timeout(writeTimeout);
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    final response = await _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
    _throwIfFailed(response);
    return response;
  }

  static Future<http.Response> delete(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
    Map<String, String>? headers,
  }) async {
    final uri = _resolve(path, queryParameters);
    Future<http.Response> sendRequest() async {
      final requestHeaders =
          await _headers(authenticated: authenticated, extra: headers);
      try {
        return await _http
            .delete(uri, headers: requestHeaders)
            .timeout(writeTimeout);
      } catch (e) {
        throw ApiNetworkException(e);
      }
    }

    final response = await _sendWithAuthRetry(
      authenticated: authenticated,
      sendRequest: sendRequest,
    );
    _throwIfFailed(response);
    return response;
  }

  static Future<http.Response> _sendWithAuthRetry({
    required bool authenticated,
    required Future<http.Response> Function() sendRequest,
    int maxAuthRetries = 2,
  }) async {
    if (!authenticated) {
      return sendRequest();
    }

    final sessionRevision = AppSession.revision.value;
    // 요청 전에 토큰이 유효한지 확인하고 필요시 갱신
    await _ensureTokenValid();

    final prefs = await SharedPreferences.getInstance();
    var accessToken = prefs.getString('jwt_access_token');
    if (accessToken == null || accessToken.isEmpty) {
      await _refreshAccessToken();
      accessToken = prefs.getString('jwt_access_token');
    }
    // 비로그인 상태에서는 throw 하지 않는다. 디버거가 잡힌 예외에서 멈추는 것을 막는다.
    if (accessToken == null || accessToken.isEmpty) {
      return http.Response(
        '{"detail":"로그인이 필요해요. 다시 로그인해 주세요."}',
        401,
        headers: const {
          HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8',
        },
      );
    }

    final maxRetries = maxAuthRetries;
    var retryCount = 0;

    while (retryCount <= maxRetries) {
      if (sessionRevision != AppSession.revision.value) {
        throw StateError('세션이 변경되었습니다.');
      }
      http.Response response;
      try {
        response = await sendRequest();
        if (sessionRevision != AppSession.revision.value) {
          throw StateError('세션이 변경되었습니다.');
        }
      } on ApiAuthException {
        if (sessionRevision != AppSession.revision.value) {
          throw StateError('세션이 변경되었습니다.');
        }
        // ApiAuthException이 발생한 경우 (토큰이 없는 경우)
        if (retryCount >= maxRetries) {
          await _expireSession(sessionRevision);
          rethrow;
        }
        // 토큰 갱신 시도
        final refreshSuccess = await _refreshAccessToken();
        if (!refreshSuccess) {
          final prefs = await SharedPreferences.getInstance();
          final refreshToken = prefs.getString('jwt_refresh_token');
          // refresh token이 만료된 경우에만 로그아웃
          if (refreshToken == null || refreshToken.isEmpty) {
            await _expireSession(sessionRevision);
            rethrow;
          }
          final isRefreshExpired = await JwtHelper.isRefreshTokenExpired();
          if (isRefreshExpired) {
            await _expireSession(sessionRevision);
            rethrow;
          }
        }
        retryCount++;
        continue;
      }

      // 401 에러 처리
      if (response.statusCode == 401) {
        if (retryCount >= maxRetries) {
          final prefs = await SharedPreferences.getInstance();
          final refreshToken = prefs.getString('jwt_refresh_token');
          // refresh token이 만료되었는지 확인 (서버 제공 만료 시간 우선 사용)
          if (refreshToken == null || refreshToken.isEmpty) {
            await _expireSession(sessionRevision);
            throw const ApiAuthException('세션이 만료되었어요. 다시 로그인해 주세요.');
          }
          final isRefreshExpired = await JwtHelper.isRefreshTokenExpired();
          if (isRefreshExpired) {
            await _expireSession(sessionRevision);
            throw const ApiAuthException('세션이 만료되었어요. 다시 로그인해 주세요.');
          }
          // refresh token이 유효한데도 401이면 서버 문제일 수 있음
          throw ApiHttpException(401, response.body);
        }

        // 토큰 갱신 시도
        final refreshSuccess = await _refreshAccessToken();
        if (!refreshSuccess) {
          final prefs = await SharedPreferences.getInstance();
          final refreshToken = prefs.getString('jwt_refresh_token');
          // refresh token이 만료되었는지 확인 (서버 제공 만료 시간 우선 사용)
          if (refreshToken == null || refreshToken.isEmpty) {
            await _expireSession(sessionRevision);
            throw const ApiAuthException('세션이 만료되었어요. 다시 로그인해 주세요.');
          }
          final isRefreshExpired = await JwtHelper.isRefreshTokenExpired();
          if (isRefreshExpired) {
            await _expireSession(sessionRevision);
            throw const ApiAuthException('세션이 만료되었어요. 다시 로그인해 주세요.');
          }
          // 네트워크 문제일 수 있으므로 잠시 대기 후 재시도
          await Future.delayed(const Duration(milliseconds: 500));
        }
        retryCount++;
        continue;
      }

      // 성공적인 응답 반환
      return response;
    }

    // 최대 재시도 횟수 초과
    throw const ApiAuthException('인증에 실패했어요. 다시 시도해 주세요.');
  }

  static Future<bool> _refreshAccessToken() async {
    final inFlight = _refreshCompleter;
    if (inFlight != null) {
      return inFlight.future;
    }

    final completer = Completer<bool>();
    _refreshCompleter = completer;

    _performTokenRefresh().then((success) {
      completer.complete(success);
    }).catchError((_) {
      completer.complete(false);
    }).whenComplete(() {
      _refreshCompleter = null;
    });

    return completer.future;
  }

  static Future<bool> _performTokenRefresh() async {
    final revision = AppSession.revision.value;
    if (AppSession.changing) return false;
    final prefs = await SharedPreferences.getInstance();
    final refreshToken = prefs.getString('jwt_refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) {
      return false;
    }

    // refresh token이 만료되었는지 확인 (서버 제공 만료 시간 우선 사용)
    final isRefreshExpired = await JwtHelper.isRefreshTokenExpired();
    if (isRefreshExpired) {
      // refresh token이 만료되었으면 세션 무효화하지 않고 false만 반환
      // 호출자가 세션 무효화를 결정하도록 함
      return false;
    }

    const candidates = <String>[
      '/api/auth/token/refresh/',
      '/api/auth/refresh',
    ];

    for (final path in candidates) {
      final url = Uri.parse('$baseUrl$path');
      try {
        final response = await _http
            .post(
              url,
              headers: const {
                HttpHeaders.contentTypeHeader:
                    'application/json; charset=utf-8',
                HttpHeaders.acceptHeader: 'application/json',
              },
              body: jsonEncode({'refresh': refreshToken}),
            )
            .timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          if (AppSession.changing || revision != AppSession.revision.value) {
            return false;
          }
          return _storeRefreshedTokens(prefs, response.body, revision);
        }

        if (response.statusCode == 401 || response.statusCode == 403) {
          // 서버에서 401/403을 반환하면 refresh token이 만료된 것으로 간주
          break;
        }
      } on TimeoutException {
        continue;
      } catch (_) {
        continue;
      }
    }

    // 토큰 갱신 실패 - 하지만 세션을 즉시 무효화하지 않음
    // 호출자가 결정하도록 false만 반환
    return false;
  }

  static Future<bool> _storeRefreshedTokens(
      SharedPreferences prefs, String body, int sessionRevision) async {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return false;
      }

      String? accessToken;
      String? refreshToken;
      int? accessExpiresAt;
      int? refreshExpiresAt;

      // 직접 access, refresh 필드 확인
      if (decoded['access'] is String) {
        accessToken = decoded['access'] as String;
      }
      if (decoded['refresh'] is String) {
        refreshToken = decoded['refresh'] as String;
      }
      if (decoded['access_expires_at'] != null) {
        accessExpiresAt = decoded['access_expires_at'] as int?;
      }
      if (decoded['refresh_expires_at'] != null) {
        refreshExpiresAt = decoded['refresh_expires_at'] as int?;
      }

      // token 객체 내부 확인
      if (decoded['token'] is Map) {
        final Map<String, dynamic> tokenMap =
            Map<String, dynamic>.from(decoded['token'] as Map);
        accessToken ??= tokenMap['access']?.toString();
        refreshToken ??= tokenMap['refresh']?.toString();
        if (tokenMap['access_expires_at'] != null) {
          accessExpiresAt ??= tokenMap['access_expires_at'] as int?;
        }
        if (tokenMap['refresh_expires_at'] != null) {
          refreshExpiresAt ??= tokenMap['refresh_expires_at'] as int?;
        }
      }

      if (accessToken == null || accessToken.isEmpty) {
        return false;
      }

      if (sessionRevision != AppSession.revision.value) return false;

      await prefs.setString('jwt_access_token', accessToken);
      if (refreshToken != null && refreshToken.isNotEmpty) {
        if (sessionRevision != AppSession.revision.value) return false;
        await prefs.setString('jwt_refresh_token', refreshToken);
      }
      // 토큰 만료 시간 저장
      if (accessExpiresAt != null) {
        if (sessionRevision != AppSession.revision.value) return false;
        await prefs.setInt('access_expires_at', accessExpiresAt);
      }
      if (refreshExpiresAt != null) {
        if (sessionRevision != AppSession.revision.value) return false;
        await prefs.setInt('refresh_expires_at', refreshExpiresAt);
      }
      // Apple 로그인 사용자는 kakao_logged_in을 덮어쓰지 않음
      final appleLoggedIn = prefs.getBool('apple_logged_in') ?? false;
      if (!appleLoggedIn) {
        if (sessionRevision != AppSession.revision.value) return false;
        await prefs.setBool('kakao_logged_in', true);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 요청 중에 로그인이 풀렸다 — 저장된 토큰을 지우고 앱 맨 위에 알린다(창 하나, 1210).
  static Future<void> _expireSession(int sessionRevision) async {
    if (sessionRevision != AppSession.revision.value) return;
    await _invalidateSession(expectedRevision: sessionRevision);
    SessionExpiry.notify();
  }

  static Future<void> _invalidateSession(
      {SharedPreferences? prefs, int? expectedRevision}) async {
    if (expectedRevision != null &&
        expectedRevision != AppSession.revision.value) {
      return;
    }
    final invalidatingRevision = AppSession.beginChange();
    final resolved = prefs ?? await SharedPreferences.getInstance();
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('jwt_access_token');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('jwt_refresh_token');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('access_expires_at');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('refresh_expires_at');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.setBool('kakao_logged_in', false);
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.setBool('apple_logged_in', false);
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('kakao_access_token');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('user_kakao_id');
    if (invalidatingRevision != AppSession.revision.value) return;
    await resolved.remove('user_apple_id');
    if (invalidatingRevision != AppSession.revision.value) return;
    // 타이머 취소
    _cancelTokenRefreshTimer();
    AppSession.endChange();
  }

  static void _throwIfFailed(http.Response response) {
    if (response.statusCode >= 400) {
      throw ApiHttpException(
        response.statusCode,
        _summarizeErrorBody(response),
      );
    }
    // 게이트웨이/앱 장애 시 200으로 HTML 에러 페이지가 오는 경우가 있다.
    // 그대로 두면 jsonDecode에서 FormatException이 나며 디버그에서 화면이 덮인다.
    if (_isHtmlBody(response)) {
      throw ApiHttpException(
        response.statusCode,
        '서버가 일시적으로 응답하지 않아요. 잠시 후 다시 시도해 주세요.',
      );
    }
  }

  static bool _isHtmlBody(http.Response response) {
    final contentType =
        response.headers[HttpHeaders.contentTypeHeader]?.toLowerCase() ?? '';
    if (contentType.contains('text/html')) {
      return true;
    }
    final trimmed = response.body.trimLeft();
    if (trimmed.isEmpty) {
      return false;
    }
    final head = trimmed.length > 15 ? trimmed.substring(0, 15) : trimmed;
    final lower = head.toLowerCase();
    return lower.startsWith('<!doctype') || lower.startsWith('<html');
  }

  static String _summarizeErrorBody(http.Response response) {
    if (_isHtmlBody(response)) {
      return '서버가 일시적으로 응답하지 않아요. 잠시 후 다시 시도해 주세요.';
    }
    return response.body;
  }

  /// 토큰 검증 API를 호출하여 현재 ACCESS_TOKEN의 유효성을 확인합니다.
  /// 응답 예시: {"valid": true, "expires_at": 1735689600, "expires_in": 86400, "user_id": 123}
  /// 또는: {"valid": false, "detail": "Token is invalid or expired", "code": "token_not_valid"}
  static Future<Map<String, dynamic>?> verifyToken() async {
    try {
      final response = await get(
        '/api/auth/verify',
        authenticated: true,
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;

        // 서버에서 제공하는 만료 시간 업데이트
        if (decoded['expires_at'] != null) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('access_expires_at', decoded['expires_at'] as int);
        }

        return decoded;
      }
      return null;
    } catch (e) {
      // 토큰 검증 실패는 에러로 처리하지 않음
      return null;
    }
  }

  // 타이머 기반 자동 갱신
  static Timer? _tokenRefreshTimer;

  /// 토큰 만료 5분 전에 자동 갱신하도록 타이머를 설정합니다.
  /// 서버에서 제공하는 만료 시간을 사용합니다.
  static Future<void> scheduleTokenRefresh() async {
    // 기존 타이머 취소
    _cancelTokenRefreshTimer();

    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString('jwt_access_token');
    if (accessToken == null || accessToken.isEmpty) {
      return;
    }

    // 서버에서 제공하는 만료 시간 우선 사용
    final expiresAt = await JwtHelper.getAccessTokenExpirationTime();
    if (expiresAt == null) {
      return;
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final expiresIn = expiresAt - now;
    const bufferSeconds = 5 * 60; // 5분
    final refreshIn = expiresIn - bufferSeconds;

    // 이미 만료되었거나 곧 만료되면 즉시 갱신
    if (refreshIn <= 0) {
      await ensureTokenValid();
      // 갱신 후 새 타이머 설정
      await scheduleTokenRefresh();
      return;
    }

    // 타이머 설정 (밀리초 단위)
    _tokenRefreshTimer = Timer(
      Duration(seconds: refreshIn),
      () async {
        await ensureTokenValid();
        // 갱신 후 새 타이머 설정
        await scheduleTokenRefresh();
      },
    );
  }

  /// 토큰 갱신 타이머를 취소합니다.
  static void _cancelTokenRefreshTimer() {
    _tokenRefreshTimer?.cancel();
    _tokenRefreshTimer = null;
  }

  /// 토큰 갱신 타이머를 취소합니다 (외부에서 호출 가능).
  static void cancelTokenRefreshTimer() {
    _cancelTokenRefreshTimer();
  }
}
