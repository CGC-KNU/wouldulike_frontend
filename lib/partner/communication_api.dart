import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../services/api_client.dart';
import '../services/app_config_service.dart';
import '../services/app_session.dart';
import 'partner_api_client.dart';

const noticeCategories = <String, String>{
  'OPERATIONS': '운영 안내',
  'SERVICE_UPDATE': '서비스 업데이트',
  'PROMOTION': '프로모션'
};
const inquiryCategories = <String, String>{
  'COUPON_STAMP': '쿠폰 · 스탬프',
  'STORE_INFO': '매장 정보',
  'PROMOTION': '프로모션',
  'BILLING_PLAN': '정산 · 플랜',
  'SERVICE_ERROR': '서비스 오류',
  'OTHER': '기타'
};
Map<String, dynamic> communicationMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Map<String, dynamic>> communicationRows(dynamic value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : [];

class CommunicationApi {
  CommunicationApi(this.restaurantId) : _revision = AppSession.revision.value;
  final int restaurantId;
  final int _revision;
  final Map<String, String> _commands = {};

  void _checkSession() {
    if (_revision != AppSession.revision.value || AppSession.changing) {
      throw StateError('로그인 계정이 변경되었습니다.');
    }
  }

  static Uri buildUri(
      Uri origin, int restaurantId, String route, Map<String, String> query) {
    if (restaurantId <= 0 ||
        !RegExp(r'^[a-z0-9/-]+$').hasMatch(route) ||
        route.startsWith('/') ||
        route.endsWith('/')) {
      throw ArgumentError('communication route');
    }
    const allowed = {
      'q',
      'category',
      'source',
      'status',
      'unread_only',
      'cursor',
      'limit',
      'before_sequence',
      'after_sequence',
      'include_legacy',
      'operation'
    };
    if (query.keys.any((k) => !allowed.contains(k))) {
      throw ArgumentError('communication query');
    }
    return origin.replace(
        path: '/api/app/owner/communication/$route',
        queryParameters: {'restaurant_id': '$restaurantId', ...query});
  }

  Future<Map<String, dynamic>> request(String route,
      {String method = 'GET',
      Map<String, dynamic>? body,
      Map<String, String> query = const {}}) async {
    _checkSession();
    final origin =
        PartnerApiClient.canonicalOrigin(AppConfigService.dashboardUrl);
    final uri = buildUri(origin, restaurantId, route, query);
    final fingerprint = jsonEncode([method, route, body]);
    final needsKey = method != 'GET' &&
        !route.endsWith('/read') &&
        !route.endsWith('/download') &&
        !route.endsWith('/complete') &&
        method != 'DELETE';
    final key = needsKey
        ? _commands.putIfAbsent(fingerprint, () => const Uuid().v4())
        : null;
    final response = await ApiClient.ownerRequest(uri,
        method: method,
        body: body,
        extraHeaders: key == null ? const {} : {'Idempotency-Key': key});
    _checkSession();
    if (response.statusCode == 204) return {};
    dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const FormatException('서버 응답을 확인하지 못했습니다.');
    }
    if (decoded is! Map) throw const FormatException('서버 응답을 확인하지 못했습니다.');
    final data = Map<String, dynamic>.from(decoded);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PartnerApiException(response.statusCode, '${data['code'] ?? ''}',
          '${data['detail'] ?? '요청을 처리하지 못했습니다.'}');
    }
    if (key != null) _commands.remove(fingerprint);
    return data;
  }

  Future<Map<String, dynamic>> upload(
      Uint8List bytes, String filename, String mime) async {
    _checkSession();
    if (bytes.isEmpty ||
        bytes.length > 10485760 ||
        !{'image/jpeg', 'image/png', 'image/webp'}.contains(mime)) {
      throw const FormatException('JPG·PNG·WEBP 사진을 장당 10MiB 이하로 첨부해 주세요.');
    }
    final created = await request('attachments', method: 'POST', body: {
      'filename': filename,
      'mime_type': mime,
      'size': bytes.length,
      'sha256': sha256.convert(bytes).toString()
    });
    var item = communicationMap(created['item']);
    final signed = communicationMap(created['upload']);
    if (signed.isNotEmpty) {
      final uri = Uri.parse('${signed['url']}');
      if (uri.scheme != 'https' ||
          uri.userInfo.isNotEmpty ||
          !uri.host.endsWith('.amazonaws.com')) {
        throw const FormatException('사진 업로드 주소를 확인하지 못했습니다.');
      }
      _checkSession();
      final upload = http.MultipartRequest('POST', uri)
        ..followRedirects = false;
      communicationMap(signed['fields'])
          .forEach((k, v) => upload.fields[k] = '$v');
      upload.files
          .add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
      final client = http.Client();
      try {
        final sent =
            await client.send(upload).timeout(const Duration(seconds: 40));
        await sent.stream.drain<void>();
        if (sent.statusCode < 200 || sent.statusCode >= 300) {
          throw const FormatException('사진 업로드에 실패했습니다.');
        }
      } finally {
        client.close();
      }
    }
    await request('attachments/${item['id']}/complete',
        method: 'POST', body: {});
    for (var attempt = 0; attempt < 45; attempt++) {
      _checkSession();
      item = communicationMap(
          (await request('attachments/${item['id']}'))['item']);
      if (item['state'] == 'READY') return item;
      if (['REJECTED', 'EXPIRED', 'DELETED'].contains(item['state'])) {
        throw const FormatException('사진을 검증하지 못했습니다. 다른 사진을 선택해 주세요.');
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw const FormatException('사진 검증이 지연되고 있습니다. 잠시 뒤 다시 시도해 주세요.');
  }
}
