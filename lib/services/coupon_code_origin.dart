import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 골라 받는 코드 쿠폰이 어느 코드로, 어떤 링크로 시작됐는지 매장을 고를 때까지 기억한다.
///
/// 코드 입력과 매장 고르기는 화면이 다르고, 고르다 닫으면 다음에 앱을 켤 때 이어진다.
/// 그 사이에 들어온 길을 잃지 않게 기기에 남겼다가 coupon_claim 기록에 싣는다.
/// 분석용 값이라 읽고 쓰기에 실패해도 쿠폰 받기는 막지 않는다.
class CouponCodeOrigin {
  const CouponCodeOrigin({required this.entryCode, required this.linkSource});

  final String entryCode;
  final String linkSource;

  static const _key = 'coupon_code_origins';
  static const _maxEntries = 20;

  static Future<void> save(String couponTypeCode, CouponCodeOrigin origin) async {
    if (couponTypeCode.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final all = _read(prefs)..remove(couponTypeCode);
      all[couponTypeCode] = {
        'code': origin.entryCode,
        'link': origin.linkSource,
        // 한 기기에서 계정을 바꾸면 앞사람이 들어온 길을 쓰지 않는다.
        'user': prefs.getInt('user_id'),
      };
      while (all.length > _maxEntries) {
        all.remove(all.keys.first);
      }
      await prefs.setString(_key, jsonEncode(all));
    } catch (_) {}
  }

  static Future<CouponCodeOrigin?> find(String couponTypeCode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final row = _read(prefs)[couponTypeCode];
      if (row is! Map || row['user'] != prefs.getInt('user_id')) return null;
      return CouponCodeOrigin(
        entryCode: row['code'] as String,
        linkSource: row['link'] as String,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _read(SharedPreferences prefs) {
    try {
      return Map<String, dynamic>.from(
          jsonDecode(prefs.getString(_key) ?? '{}') as Map);
    } catch (_) {
      return {};
    }
  }
}
