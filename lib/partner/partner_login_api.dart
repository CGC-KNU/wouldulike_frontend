import 'dart:convert';

import '../services/api_client.dart';
import 'partner_access_controller.dart';

/// 매장 PIN 로그인 결과.
/// blocked: 사장님이 내보낸 계정이라 PIN 으로 다시 못 들어온다(서버 403 removed_by_owner).
enum PartnerPinOutcome { success, wrongPin, locked, blocked, failed }

class PartnerPinResult {
  const PartnerPinResult(this.outcome, [this.message = '']);
  final PartnerPinOutcome outcome;

  /// 사장님에게 그대로 보여 줄 문구. 성공이면 비어 있다.
  final String message;
}

/// 파트너 모드 로그인 — 웹 대시보드의 점주 인증(/auth/verify-pin)과 같은 백엔드를 쓴다.
///
/// 대시보드는 카카오 로그인 → 임시 토큰(pending_token) → 매장 검색·PIN 순서지만, 앱은
/// 이미 로그인돼 있으니 앱 토큰으로 바로 부른다. PIN 이 맞으면 백엔드가 이 계정을 그 매장의
/// 점주(OwnerProfile)로 붙이고, 그 뒤로는 `/api/partner/me/` 가 파트너로 알려 준다.
/// 응답에 같이 오는 대시보드용 토큰(access/refresh)은 앱이 쓰지 않는다.
class PartnerLoginApi {
  const PartnerLoginApi();

  /// 백엔드는 두 글자 이상부터 찾아 준다(목록을 통째로 내주지 않으려고).
  static const int minQueryLength = 2;

  /// 대시보드처럼 최대 10곳만 보여 준다.
  static const int maxResults = 10;

  Future<List<PartnerStore>> searchStores(String query) async {
    final q = query.trim();
    if (q.length < minQueryLength) return const [];
    final res = await ApiClient.getWithoutThrow(
      '/api/dashboard/restaurants/',
      queryParameters: {'search': q},
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('매장 검색 실패 (${res.statusCode})');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final list = decoded is Map ? decoded['restaurants'] : null;
    if (list is! List) return const [];
    final stores = <PartnerStore>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final id = raw['restaurant_id'];
      final name = raw['name'];
      if (id is int && id > 0 && name is String && name.isNotEmpty) {
        stores.add(PartnerStore(id, name));
      }
      if (stores.length >= maxResults) break;
    }
    return stores;
  }

  Future<PartnerPinResult> verifyPin(int restaurantId, String pin) async {
    final res = await ApiClient.postWithoutThrow(
      '/api/dashboard/auth/verify-owner/',
      body: {'restaurant_id': restaurantId, 'pin': pin},
    );
    String message = '';
    var success = false;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) {
        message = (decoded['message'] ?? decoded['detail'] ?? '').toString();
        success = decoded['success'] == true;
      }
    } catch (_) {}
    if (res.statusCode >= 200 && res.statusCode < 300 && success) {
      return const PartnerPinResult(PartnerPinOutcome.success);
    }
    // 429 는 "여러 번 틀려서 잠겼다". "PIN 이 틀렸다" 로 뭉뚱그리면 맞는 번호를 넣고도
    // 계속 틀렸다는 말을 듣게 된다 (대시보드 0924 와 같은 이유).
    if (res.statusCode == 429) {
      return PartnerPinResult(
        PartnerPinOutcome.locked,
        message.isNotEmpty ? message : '여러 번 잘못 입력해서 잠시 잠겼어요. 조금 뒤에 다시 해 주세요.',
      );
    }
    if (res.statusCode == 403 && message.isNotEmpty) {
      return PartnerPinResult(PartnerPinOutcome.blocked, message);
    }
    if (res.statusCode == 400) {
      return PartnerPinResult(
        PartnerPinOutcome.wrongPin,
        message.isNotEmpty ? message : 'PIN이 올바르지 않아요.',
      );
    }
    return const PartnerPinResult(
      PartnerPinOutcome.failed,
      '확인하지 못했어요. 잠시 후 다시 시도해 주세요.',
    );
  }
}
