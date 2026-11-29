import 'dart:convert';

import 'package:http/http.dart' as http;

import '../services/api_client.dart';
import 'partner_access_controller.dart';

/// 매장에 붙은 계정 하나 — 사장님(OWNER) / 직원(STAFF).
class PartnerMember {
  const PartnerMember({
    required this.id,
    required this.role,
    required this.nickname,
    required this.via,
    required this.isMe,
    this.joinedAt,
    this.removedAt,
  });

  final int id;
  final String role;
  final String nickname;

  /// 로그인 수단 — kakao / apple / 기타.
  final String via;
  final bool isMe;
  final DateTime? joinedAt;
  final DateTime? removedAt;

  bool get isOwner => role == 'OWNER';

  static PartnerMember? fromJson(Object? raw) {
    if (raw is! Map || raw['id'] is! int) return null;
    return PartnerMember(
      id: raw['id'] as int,
      role: raw['role']?.toString() ?? '',
      nickname: raw['nickname']?.toString() ?? '',
      via: raw['via']?.toString() ?? '',
      isMe: raw['is_me'] == true,
      joinedAt:
          DateTime.tryParse(raw['joined_at']?.toString() ?? '')?.toLocal(),
      removedAt:
          DateTime.tryParse(raw['removed_at']?.toString() ?? '')?.toLocal(),
    );
  }
}

class PartnerMembers {
  const PartnerMembers(this.members, this.removed);
  final List<PartnerMember> members;

  /// 사장님이 내보내서 PIN 으로 다시 못 들어오는 계정.
  final List<PartnerMember> removed;
}

class PartnerMembersException implements Exception {
  const PartnerMembersException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// 인원 관리(사장님만)와 모든 매장 계정의 매장 목록. 백엔드 `/api/partner/` 를 앱 토큰으로 바로 부른다.
class PartnerMembersApi {
  const PartnerMembersApi();

  Future<List<PartnerStore>> allStores() async {
    final data = await _decode(
        await ApiClient.getWithoutThrow('/api/partner/all-stores/'));
    final list = data['stores'];
    if (list is! List) return const [];
    return [
      for (final raw in list)
        if (raw is Map && raw['restaurant_id'] is int && raw['name'] is String)
          PartnerStore(raw['restaurant_id'] as int, raw['name'] as String,
              campus: raw['campus'] is String ? raw['campus'] as String : ''),
    ];
  }

  Future<PartnerMembers> members(int restaurantId) async {
    final data = await _decode(await ApiClient.getWithoutThrow(
        '/api/partner/members/',
        queryParameters: {'restaurant_id': '$restaurantId'}));
    List<PartnerMember> parse(Object? list) => list is List
        ? list.map(PartnerMember.fromJson).whereType<PartnerMember>().toList()
        : const [];
    return PartnerMembers(parse(data['members']), parse(data['removed']));
  }

  Future<void> remove(int memberId) async =>
      _decode(await ApiClient.postWithoutThrow(
          '/api/partner/members/$memberId/remove/'));

  Future<void> allow(int memberId) async =>
      _decode(await ApiClient.postWithoutThrow(
          '/api/partner/members/$memberId/allow/'));

  Future<Map<String, dynamic>> _decode(http.Response res) async {
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {}
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final detail = map['detail']?.toString();
      throw PartnerMembersException(
        res.statusCode,
        detail != null && detail.isNotEmpty ? detail : '요청을 처리하지 못했어요.',
      );
    }
    return map;
  }
}
