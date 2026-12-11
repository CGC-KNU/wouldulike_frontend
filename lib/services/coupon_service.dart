import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'dart:async'; // Added for TimeoutException
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_wallet.dart';

import 'package:new1/config/analytics_events.dart';
import 'package:new1/utils/analytics_logger.dart';

import 'api_client.dart';
import 'app_config_service.dart';
import '../errors/app_error.dart';

/// 이유 없이 실패한 응답의 한 줄 문구 — HTTP 코드를 화면에 쓰지 않는다(1210 에러 화면 통일).
String _failText(int statusCode) => AppError.from(ApiHttpException(statusCode, '')).snackText;

const String _kSeenCouponCodesKey = 'coupon_analytics_seen_codes';

const String kCouponBenefitFallbackTitle = '혜택 정보가 준비 중이에요';
const String kCouponBenefitFallbackSubtitle = '쿠폰 상세 정보를 확인하려면 매장에 문의해 주세요.';

enum CouponStatus { issued, redeemed, expired, canceled, unknown }

extension CouponStatusName on CouponStatus {
  String get apiValue {
    switch (this) {
      case CouponStatus.issued:
        return 'ISSUED';
      case CouponStatus.redeemed:
        return 'REDEEMED';
      case CouponStatus.expired:
        return 'EXPIRED';
      case CouponStatus.canceled:
        return 'CANCELED';
      case CouponStatus.unknown:
        return 'UNKNOWN';
    }
  }

  static CouponStatus from(String? raw) {
    switch (raw) {
      case 'ISSUED':
        return CouponStatus.issued;
      case 'REDEEMED':
        return CouponStatus.redeemed;
      case 'EXPIRED':
        return CouponStatus.expired;
      case 'CANCELED':
        return CouponStatus.canceled;
      default:
        return CouponStatus.unknown;
    }
  }
}

class UserCoupon {
  const UserCoupon({
    required this.code,
    required this.status,
    this.restaurantId,
    this.restaurantCategory,
    this.benefit,
    this.expiresAt,
    this.issuedAt,
    this.updatedAt,
    this.issueKey,
    this.campaignCode,
    this.couponTypeCode,
    this.campaignBucket,
    this.campaignBucketName,
  });

  factory UserCoupon.fromJson(Map<String, dynamic> json) {
    int? parseRestaurant(dynamic value) {
      if (value is int) return value;
      if (value is double) return value.round();
      if (value is String) {
        final trimmed = value.trim();
        if (trimmed.isEmpty) return null;
        return int.tryParse(trimmed);
      }
      return null;
    }

    var benefit = _parseCouponBenefit(json);
    final resolvedRestaurantId =
        parseRestaurant(json['restaurant_id']) ?? benefit?.restaurantId;
    final topRestaurantName = _normalizeString(json['restaurant_name']);
    if (topRestaurantName != null) {
      benefit = benefit == null
          ? CouponBenefitInfo(
              restaurantId: resolvedRestaurantId,
              restaurantName: topRestaurantName,
            )
          : benefit.copyWith(
              restaurantId: benefit.restaurantId ?? resolvedRestaurantId,
              restaurantName: benefit.restaurantName ?? topRestaurantName,
            );
    }
    final rawIssueKey = json['issue_key'];
    final issueKey = (rawIssueKey is String && rawIssueKey.trim().isNotEmpty)
        ? rawIssueKey.trim()
        : null;
    final campaignCode = _normalizeString(json['campaign_code']);

    return UserCoupon(
      code: json['code']?.toString() ?? '',
      status: CouponStatusName.from(json['status']?.toString()),
      restaurantId: resolvedRestaurantId,
      restaurantCategory: _normalizeString(json['restaurant_category']) ??
          benefit?.restaurantCategory,
      benefit: benefit,
      expiresAt: _parseDate(json['expires_at']),
      issuedAt: _parseDate(json['issued_at'] ?? json['created_at']),
      updatedAt: _parseDate(json['updated_at'] ?? json['redeemed_at']),
      issueKey: issueKey,
      campaignCode: campaignCode,
      couponTypeCode: _normalizeString(json['coupon_type_code']),
      campaignBucket: _normalizeString(json['campaign_bucket']),
      campaignBucketName: _normalizeString(json['campaign_bucket_name']),
    );
  }

  final String code;
  final CouponStatus status;
  final int? restaurantId;
  final String? restaurantCategory;
  final CouponBenefitInfo? benefit;
  final DateTime? expiresAt;

  /// 쿠폰 발급 시각 (최신순 정렬용)
  final DateTime? issuedAt;

  /// 사용/갱신 시각 (사용 완료 쿠폰 최신순 정렬용)
  final DateTime? updatedAt;

  /// 쿠폰 발급 경로 식별 (APP_OPEN:, STAMP_REWARD:, FLASH:, FINAL_EXAM: 등)
  final String? issueKey;

  /// 캠페인 코드 (기획전·발급 경로 구분, Firebase coupon_issue_source 우선 사용)
  final String? campaignCode;

  /// 쿠폰 타입 코드 (웰컴/스탬프 보상 등 판별용)
  final String? couponTypeCode;

  final String? campaignBucket;
  final String? campaignBucketName;

  /// Firebase coupon_issue_source: campaign_code 우선, 없으면 issue_key 기반
  String get couponIssueSource => resolveCouponIssueSourceFor(
        campaignCode: campaignCode,
        issueKey: issueKey,
      );

  bool get isWelcomeType {
    final code = couponTypeCode?.trim().toUpperCase() ?? '';
    if (code.isEmpty) return false;
    return code.startsWith('WELCOME') || code.startsWith('SIGNUP');
  }

  /// 한정쿠폰 사용 보너스 1장. 선택 UI를 다시 띄우지 않는다.
  bool get isLimitedBonus {
    if (benefit?.isBonus == true) return true;
    final key = issueKey?.trim() ?? '';
    return key.startsWith('LIMITED_BONUS:');
  }
}

/// 만료 임박 여부. 만료일 자체는 서버 `expires_at`만 쓰고, 임박 창만 여기서 본다.
bool isCouponExpiringSoon(
  UserCoupon coupon, {
  Duration window = const Duration(days: 3),
}) {
  final expiresAt = coupon.expiresAt;
  if (expiresAt == null) return false;
  final diff = expiresAt.difference(AppConfigService.now());
  return !diff.isNegative && diff <= window;
}

/// issue_key prefix로 쿠폰 발급 경로 반환 (레거시)
/// @see wouldulike_backend/docs/쿠폰_issue_key_프론트엔드_가이드.md
String getCouponIssuanceSource(String? issueKey) {
  if (issueKey == null || issueKey.isEmpty) return 'unknown';
  if (issueKey.startsWith('APP_OPEN:')) return 'app_open';
  if (issueKey.startsWith('AMBASSADOR:')) return 'bulk';
  if (issueKey.startsWith('REFERRAL_REFERRER:')) return 'referrer';
  if (issueKey.startsWith('REFERRAL_REFEREE:')) return 'referee';
  if (issueKey.startsWith('EVENT_REWARD:')) return 'event_referral';
  if (issueKey.startsWith('SIGNUP:')) return 'signup';
  if (issueKey.startsWith('STAMP_REWARD:')) return 'stamp';
  if (issueKey.startsWith('FLASH:')) return 'flash';
  if (issueKey.startsWith('FINAL_EXAM:')) return 'final_exam';
  if (issueKey.startsWith('LIMITED_BONUS:')) return 'limited_bonus';
  if (issueKey.startsWith('LIMITED:')) return 'limited';
  if (issueKey.startsWith('QR_VISIT_COUPON:')) return 'qr_visit';
  if (issueKey.startsWith('RAFFLE_WIN:')) return 'raffle_win';
  return 'other';
}

/// coupon_issue_source 최종 값. QR 방문 쿠폰은 캠페인에 묶여 있어도 먼저 "QR_VISIT"으로
/// 가른다 — 캠페인 코드로 뭉뚱그리면 QR 퍼널에서 빠진다. (대시보드 _issue_source 와 같은 규칙)
String resolveCouponIssueSourceFor({String? campaignCode, String? issueKey}) {
  if (issueKey != null && issueKey.startsWith('QR_VISIT_COUPON:')) {
    return 'QR_VISIT';
  }
  return campaignCode ?? resolveCouponIssueSource(issueKey);
}

/// Firebase coupon_issue_source: campaign_code 스타일 값 반환
/// campaign_code 없을 때 issue_key를 campaign_code 값으로 매핑
String resolveCouponIssueSource(String? issueKey) {
  if (issueKey == null || issueKey.isEmpty) return 'unknown';
  if (issueKey.startsWith('APP_OPEN:') || issueKey.startsWith('SIGNUP:')) {
    return 'SIGNUP_WELCOME';
  }
  if (issueKey.startsWith('AMBASSADOR:')) return 'BULK_EVENT';
  if (issueKey.startsWith('REFERRAL_REFERRER:') ||
      issueKey.startsWith('REFERRAL_REFEREE:')) {
    return 'REFERRAL';
  }
  if (issueKey.startsWith('EVENT_REWARD:')) return 'EVENT_REWARD_SIGNUP';
  if (issueKey.startsWith('STAMP_REWARD:')) return 'STAMP_REWARD';
  if (issueKey.startsWith('FLASH:')) return 'FLASH_8PM';
  if (issueKey.startsWith('FINAL_EXAM:')) return 'FINAL_EXAM_EVENT';
  if (issueKey.startsWith('LIMITED_BONUS:')) return 'LIMITED_BONUS';
  if (issueKey.startsWith('LIMITED:')) return 'LIMITED_CAMPAIGN';
  // 마일리지 식사권 응모 당첨 쿠폰. 따로 가르지 않으면 'other' 로 섞여 식사권 사용률을 못 센다.
  if (issueKey.startsWith('RAFFLE_WIN:')) return 'RAFFLE_WIN';
  return 'other';
}

class CouponBenefitInfo {
  const CouponBenefitInfo({
    this.title,
    this.subtitle,
    this.description,
    this.notes,
    this.restaurantId,
    this.restaurantName,
    this.restaurantCategory,
    this.allStores = false,
    this.isBonus = false,
    this.bonusSourceCouponCode,
  });

  factory CouponBenefitInfo.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? details;
    final rawDetails = json['benefit'];
    if (rawDetails is Map<String, dynamic>) {
      details = rawDetails;
    } else if (rawDetails is Map) {
      details = Map<String, dynamic>.from(rawDetails);
    }

    return CouponBenefitInfo(
      title: _normalizeString(json['title']),
      subtitle: _normalizeString(json['subtitle']),
      description: details != null
          ? _normalizeString(details['description'])
          : _normalizeString(json['description']),
      notes: _normalizeString(json['notes']),
      restaurantId: _parseOptionalInt(json['restaurant_id']),
      restaurantName: _normalizeString(json['restaurant_name']),
      restaurantCategory: _normalizeString(json['restaurant_category']),
      // 식사권 응모 당첨 쿠폰은 매장이 정해져 있지 않고 전 매장에서 쓴다.
      // 백엔드는 이를 benefit.open_venue로 내려준다 (scope 필드는 존재하지 않음).
      allStores: json['open_venue'] == true,
      isBonus: json['is_bonus'] == true || details?['is_bonus'] == true,
      bonusSourceCouponCode:
          _normalizeString(json['bonus_source_coupon_code']) ??
              (details != null
                  ? _normalizeString(details['bonus_source_coupon_code'])
                  : null),
    );
  }

  final String? title;
  final String? subtitle;
  final String? description;
  final String? notes;
  final int? restaurantId;
  final String? restaurantName;
  final String? restaurantCategory;

  /// 전 매장 공통 쿠폰 (마일리지 식사권 당첨분)
  final bool allStores;

  /// 한정쿠폰 사용 보너스로 추가 발급된 쿠폰
  final bool isBonus;
  final String? bonusSourceCouponCode;

  CouponBenefitInfo copyWith({
    String? title,
    String? subtitle,
    String? description,
    String? notes,
    int? restaurantId,
    String? restaurantName,
    String? restaurantCategory,
    bool? allStores,
    bool? isBonus,
    String? bonusSourceCouponCode,
  }) {
    return CouponBenefitInfo(
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      description: description ?? this.description,
      notes: notes ?? this.notes,
      restaurantId: restaurantId ?? this.restaurantId,
      restaurantName: restaurantName ?? this.restaurantName,
      restaurantCategory: restaurantCategory ?? this.restaurantCategory,
      allStores: allStores ?? this.allStores,
      isBonus: isBonus ?? this.isBonus,
      bonusSourceCouponCode:
          bonusSourceCouponCode ?? this.bonusSourceCouponCode,
    );
  }

  String get resolvedTitle => (title != null && title!.isNotEmpty)
      ? title!
      : kCouponBenefitFallbackTitle;

  String get resolvedSubtitle => (subtitle != null && subtitle!.isNotEmpty)
      ? subtitle!
      : kCouponBenefitFallbackSubtitle;

  String? get descriptionText =>
      (description != null && description!.isNotEmpty) ? description : null;

  /// 쿠폰 사용 조건 (예: "최소 주문 1만원", "음료만 사용 가능", "1인 1회 한정")
  String? get notesText => (notes != null && notes!.isNotEmpty) ? notes : null;

  String? get restaurantNameText =>
      (restaurantName != null && restaurantName!.isNotEmpty)
          ? restaurantName
          : null;
}

CouponBenefitInfo? _parseCouponBenefit(Map<String, dynamic> json) {
  final dynamic raw = json['benefit'] ?? json['benefit_snapshot'];
  if (raw == null) {
    // benefit/benefit_snapshot 없을 때 쿠폰 JSON 최상위에 title 등이 있는지 확인
    if (_normalizeString(json['title']) != null ||
        _normalizeString(json['subtitle']) != null ||
        _normalizeString(json['restaurant_name']) != null) {
      return CouponBenefitInfo.fromJson(json);
    }
    return null;
  }

  Map<String, dynamic> toParse;
  if (raw is Map<String, dynamic>) {
    toParse = raw;
  } else if (raw is Map) {
    toParse = Map<String, dynamic>.from(raw);
  } else {
    return null;
  }

  // 사용 완료 쿠폰: benefit_snapshot이 { benefit: { title, subtitle, ... } } 형태일 수 있음.
  // 상위에 title/subtitle/restaurant_name이 없고 중첩 benefit이 있으면 그걸 사용.
  final hasTopLevelInfo = _normalizeString(toParse['title']) != null ||
      _normalizeString(toParse['subtitle']) != null ||
      _normalizeString(toParse['restaurant_name']) != null;

  if (!hasTopLevelInfo) {
    final nested = toParse['benefit'];
    if (nested is Map<String, dynamic>) {
      toParse = nested;
    } else if (nested is Map) {
      toParse = Map<String, dynamic>.from(nested);
    }
  }

  return CouponBenefitInfo.fromJson(toParse);
}

class StampRewardCoupon {
  const StampRewardCoupon({
    required this.threshold,
    required this.couponCode,
    required this.couponType,
  });

  factory StampRewardCoupon.fromJson(Map<String, dynamic> json) {
    return StampRewardCoupon(
      threshold: _parseInt(json['threshold']),
      couponCode: json['coupon_code']?.toString() ?? '',
      couponType: json['coupon_type']?.toString() ?? '',
    );
  }

  final int threshold;
  final String couponCode;
  final String couponType;
}

/// GET 스탬프 현황 API의 rewards 배열 항목 (N개 적립 시 ~ 혜택 표시용)
class StampReward {
  const StampReward({
    this.stamps,
    this.visitRange,
    this.minVisit,
    this.maxVisit,
    this.title,
    this.subtitle,
    this.notes,
    this.benefit,
    this.couponTypeCode,
  });

  factory StampReward.fromJson(Map<String, dynamic> json) {
    final visitRange = _normalizeString(json['visit_range']);
    int? minVisit = _parseOptionalInt(json['min_visit']);
    int? maxVisit = _parseOptionalInt(json['max_visit']);

    // visit_range만 있으면 "1_4" 또는 "1-4" 형식으로 파싱
    if ((minVisit == null || maxVisit == null) &&
        visitRange != null &&
        visitRange.isNotEmpty) {
      final parsed = _parseVisitRange(visitRange);
      minVisit ??= parsed.$1;
      maxVisit ??= parsed.$2;
    }

    return StampReward(
      stamps: _parseOptionalInt(json['stamps']),
      visitRange: visitRange,
      minVisit: minVisit,
      maxVisit: maxVisit,
      title: _normalizeString(json['title']),
      subtitle: _normalizeString(json['subtitle']),
      notes: _normalizeString(json['notes']),
      benefit: json['benefit'],
      couponTypeCode: json['coupon_type_code']?.toString(),
    );
  }

  /// THRESHOLD 패턴: stamps 개수 도달 시 발급
  final int? stamps;

  /// VISIT 패턴: visit_range (예: "1_4")
  final String? visitRange;
  final int? minVisit;
  final int? maxVisit;
  final String? title;
  final String? subtitle;
  final String? notes;
  final dynamic benefit;
  final String? couponTypeCode;

  /// THRESHOLD 패턴: stamps 값. VISIT 패턴이면 null
  int? get threshold => stamps;
  bool get isVisitPattern => visitRange != null && visitRange!.isNotEmpty;
}

class StampStatus {
  const StampStatus({
    required this.current,
    required this.target,
    this.updatedAt,
    this.rewardCoupons = const [],
    this.rewards = const [],
    this.notes,
  });

  factory StampStatus.fromJson(Map<String, dynamic> json) {
    List<StampRewardCoupon> parseRewardCoupons() {
      final dynamic value = json['reward_coupons'];
      if (value is List) {
        return value
            .map((item) {
              if (item is Map<String, dynamic>) {
                return StampRewardCoupon.fromJson(item);
              }
              if (item is Map) {
                return StampRewardCoupon.fromJson(
                    Map<String, dynamic>.from(item));
              }
              return null;
            })
            .whereType<StampRewardCoupon>()
            .toList();
      }
      return const [];
    }

    List<StampReward> parseRewards() {
      final dynamic value = json['rewards'];
      if (value is List) {
        return value
            .map((item) {
              if (item is Map<String, dynamic>) {
                return StampReward.fromJson(item);
              }
              if (item is Map) {
                return StampReward.fromJson(Map<String, dynamic>.from(item));
              }
              return null;
            })
            .whereType<StampReward>()
            .toList();
      }
      return const [];
    }

    final notesRaw = json['notes'];
    final notesStr = notesRaw is String ? notesRaw.trim() : null;
    final notes = (notesStr != null && notesStr.isNotEmpty) ? notesStr : null;

    return StampStatus(
      current: _parseInt(json['current']),
      target: _parseInt(json['target']),
      updatedAt: _parseDate(json['updated_at']),
      rewardCoupons: parseRewardCoupons(),
      rewards: parseRewards(),
      notes: notes,
    );
  }

  final int current;
  final int target;
  final DateTime? updatedAt;
  final List<StampRewardCoupon> rewardCoupons;

  /// 해당 식당 스탬프 프로그램 전체에 대한 유의사항 (인원 제한, 최소 주문 금액 등)
  final String? notes;

  /// GET 스탬프 현황 API의 rewards 배열 (식당별 N개 적립 시 ~ 혜택 목록)
  final List<StampReward> rewards;
}

/// 스탬프 리워드 혜택 문구. 받을 혜택 이름(title)을 쓰고, 이름이 없거나
/// "8개 모으면"·"6" 같은 자리표시일 때만 subtitle 을 쓴다.
String stampRewardBenefitText(StampReward r) {
  final title = _usableRewardName(r.title);
  if (title.isNotEmpty) return title;
  final subtitle = _usableRewardName(r.subtitle);
  if (subtitle.isNotEmpty) return subtitle;
  return '리워드 쿠폰';
}

String _usableRewardName(String? raw) {
  final cleaned = cleanStampRewardName(raw ?? '');
  if (cleaned.isEmpty) return '';
  if (cleaned.contains('개 모으면')) return '';
  if (RegExp(r'^\d+$').hasMatch(cleaned)) return '';
  if (!RegExp(r'[0-9A-Za-z가-힣%]').hasMatch(cleaned)) return '';
  return cleaned;
}

/// 매장이 등록한 보상명만 남긴다. 화면에서 "OO 제공"을 덧붙여도 "제공 제공"이
/// 되지 않도록 끝의 "제공"을 떼고, "Stamp Reward (10)"·"N개 모으면" 같은
/// 자리표시 문구는 빈 문자열로 돌려 호출부가 대체 문구를 쓰게 한다.
String cleanStampRewardName(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  final lower = text.toLowerCase();
  if (lower.startsWith('stamp reward') ||
      lower.startsWith('stamp_reward') ||
      text.contains('N개 모으면')) {
    return '';
  }
  final stripped = text.replaceAll(RegExp(r'(\s*제공)+$'), '').trim();
  return stripped.isEmpty ? text : stripped;
}

/// 서버 스탬프 현황(GET /api/coupons/stamps/my/)만으로 도장판을 그리기 위한 파생값.
/// 화면마다 따로 계산하면 "몇 개 모으면 리워드" 문구가 서로 달라지므로 여기 모은다.
extension StampStatusBoard on StampStatus {
  /// THRESHOLD 리워드 (N개 적립 시). 개수 오름차순.
  List<StampReward> get thresholdRewards {
    final list = rewards.where((r) => (r.stamps ?? 0) > 0).toList()
      ..sort((a, b) => (a.stamps ?? 0).compareTo(b.stamps ?? 0));
    return list;
  }

  /// VISIT 리워드 (N~M회 방문). 시작 회차 오름차순.
  List<StampReward> get visitRewards {
    final list = rewards
        .where((r) => r.isVisitPattern && r.minVisit != null)
        .toList()
      ..sort((a, b) => (a.minVisit ?? 0).compareTo(b.minVisit ?? 0));
    return list;
  }

  /// 도장판 칸 수 = 서버 target(cycle_target)과 최상단 리워드 중 큰 값.
  /// 규칙이 어긋난 매장에서도 리워드 칸이 판 밖으로 밀려나지 않게 한다.
  int get boardLength {
    final top =
        thresholdRewards.isNotEmpty ? (thresholdRewards.last.stamps ?? 0) : 0;
    return target > top ? target : top;
  }

  /// 아직 못 받은 가장 가까운 리워드. 없으면 null(= 이번 판 리워드 모두 받음).
  StampReward? get nextReward {
    for (final r in thresholdRewards) {
      if ((r.stamps ?? 0) > current) return r;
    }
    for (final r in visitRewards) {
      if ((r.minVisit ?? 0) > current) return r;
    }
    return null;
  }

  /// 다음 리워드까지 남은 개수. 리워드 목록이 비어 있으면 판 기준.
  int get remainingToNextReward {
    final r = nextReward;
    final at = r != null ? (r.stamps ?? r.minVisit ?? 0) : boardLength;
    final remain = at - current;
    return remain > 0 ? remain : 0;
  }
}

class StampStatusCollection {
  const StampStatusCollection({
    required this.statuses,
    this.defaultTarget,
    required this.hasResults,
  });

  final Map<int, StampStatus> statuses;
  final int? defaultTarget;
  final bool hasResults;
}

/// 스탬프 적립 API 결과 (throw 대신 반환으로 스택 트레이스 방지)
class StampAddResult {
  const StampAddResult._({
    this.result,
    this.errorMessage,
    this.errorCode,
    this.statusCode,
  }) : assert(result != null || errorMessage != null);

  factory StampAddResult.success(StampActionResult r) =>
      StampAddResult._(result: r);

  factory StampAddResult.failure(
    String msg, {
    String? errorCode,
    int? statusCode,
  }) =>
      StampAddResult._(
        errorMessage: msg,
        errorCode: errorCode,
        statusCode: statusCode,
      );

  /// 응답이 늦어(시간 초과) 서버에서 적립됐는지 모를 때의 errorCode.
  static const String resultUnknownCode = 'result_unknown';

  final StampActionResult? result;
  final String? errorMessage;
  final String? errorCode;
  final int? statusCode;

  /// 적립됐는지 모른다 — 「다시 시도」 대신 스탬프 현황을 다시 불러와 보여 준다.
  bool get resultUnknown => errorCode == resultUnknownCode;
  bool get isSuccess => result != null;
}

class StampActionResult {
  const StampActionResult({
    required this.ok,
    required this.added,
    required this.current,
    required this.target,
    this.rewardCouponCode,
    this.rewardCouponCodes = const [],
    this.rewardCoupons = const [],
  });

  factory StampActionResult.fromJson(Map<String, dynamic> json) {
    List<String> parseRewardCouponCodes() {
      final dynamic value = json['reward_coupon_codes'];
      if (value is List) {
        return value
            .map((item) => item?.toString() ?? '')
            .where((code) => code.isNotEmpty)
            .toList();
      }
      return const [];
    }

    List<StampRewardCoupon> parseRewardCoupons() {
      final dynamic value = json['reward_coupons'];
      if (value is List) {
        return value
            .map((item) {
              if (item is Map<String, dynamic>) {
                return StampRewardCoupon.fromJson(item);
              }
              if (item is Map) {
                return StampRewardCoupon.fromJson(
                    Map<String, dynamic>.from(item));
              }
              return null;
            })
            .whereType<StampRewardCoupon>()
            .toList();
      }
      return const [];
    }

    return StampActionResult(
      ok: json['ok'] is bool ? json['ok'] as bool : true,
      added: _parseInt(json['added']),
      current: _parseInt(json['current']),
      target: _parseInt(json['target']),
      rewardCouponCode: json['reward_coupon_code']?.toString(),
      rewardCouponCodes: parseRewardCouponCodes(),
      rewardCoupons: parseRewardCoupons(),
    );
  }

  StampStatus get status => StampStatus(
        current: current,
        target: target,
        updatedAt: null,
        rewardCoupons: rewardCoupons,
      );

  final bool ok;
  final int added;
  final int current;
  final int target;
  final String? rewardCouponCode;
  final List<String> rewardCouponCodes;
  final List<StampRewardCoupon> rewardCoupons;
}

class CouponRedeemResult {
  const CouponRedeemResult({
    required this.ok,
    required this.couponCode,
    this.bonusCoupon,
  });

  factory CouponRedeemResult.fromJson(Map<String, dynamic> json) {
    UserCoupon? bonus;
    final raw = json['bonus_coupon'];
    if (raw is Map<String, dynamic>) {
      bonus = UserCoupon.fromJson(raw);
    } else if (raw is Map) {
      bonus = UserCoupon.fromJson(Map<String, dynamic>.from(raw));
    }
    if (bonus != null && bonus.code.isEmpty) {
      bonus = null;
    }
    return CouponRedeemResult(
      ok: json['ok'] is bool ? json['ok'] as bool : true,
      couponCode: json['coupon_code']?.toString() ?? '',
      bonusCoupon: bonus,
    );
  }

  final bool ok;
  final String couponCode;

  /// 한정쿠폰 사용 시 같은 기획전 풀에서 랜덤 발급된 보너스 1장.
  /// 없으면 기존 사용 완료 UI만 보여 준다.
  final UserCoupon? bonusCoupon;
}

/// GET /api/coupons/limited/offers/ 의 식당 후보.
/// 프론트에서 추가로 필터하지 않고 이 목록만 보여 준다.
class LimitedCouponRestaurant {
  const LimitedCouponRestaurant({
    required this.restaurantId,
    required this.name,
    this.category,
    this.zone,
    this.campus,
    this.imageUrl,
    this.title,
    this.subtitle,
    this.notes,
  });

  factory LimitedCouponRestaurant.fromJson(Map<String, dynamic> json) {
    String? firstImage(dynamic value) {
      if (value is String) {
        final trimmed = value.trim();
        return trimmed.isEmpty ? null : trimmed;
      }
      if (value is List) {
        for (final item in value) {
          final s = item?.toString().trim();
          if (s != null && s.isNotEmpty) return s;
        }
      }
      return null;
    }

    return LimitedCouponRestaurant(
      restaurantId: _parseInt(json['restaurant_id']),
      name: json['name']?.toString() ?? '',
      category: _normalizeString(json['category']),
      zone: _normalizeString(json['zone']),
      campus: _normalizeString(json['campus']),
      imageUrl:
          firstImage(json['image_url']) ?? firstImage(json['s3_image_urls']),
      title: _normalizeString(json['title']),
      subtitle: _normalizeString(json['subtitle']),
      notes: _normalizeString(json['notes']),
    );
  }

  final int restaurantId;
  final String name;
  final String? category;
  final String? zone;
  final String? campus;
  final String? imageUrl;
  final String? title;
  final String? subtitle;
  final String? notes;

  String get metaLabel {
    return [category, zone].where((s) => s != null && s.isNotEmpty).join(' · ');
  }

  String? get benefitLine {
    final parts = <String>[
      if (title != null && title!.isNotEmpty) title!,
      if (subtitle != null && subtitle!.isNotEmpty) subtitle!,
    ];
    if (parts.isEmpty) return notes;
    return parts.join(' · ');
  }
}

class LimitedCouponOffer {
  const LimitedCouponOffer({
    required this.couponTypeCode,
    this.couponTypeTitle,
    this.validDays,
    this.validHours,
    this.period,
    this.startAt,
    this.endAt,
    this.claimEndsAt,
    required this.claimed,
    required this.redeemBonus,
    this.source,
    this.eventKind,
    this.pickCount = 1,
    this.remainingCount = 1,
    this.restaurants = const [],
    this.issuedCoupons = const [],
    this.userCampus,
    this.campusRequired = false,
  });

  factory LimitedCouponOffer.fromJson(Map<String, dynamic> json) {
    List<LimitedCouponRestaurant> parseRestaurants() {
      final value = json['restaurants'];
      if (value is! List) return const [];
      return value
          .map((item) {
            if (item is Map<String, dynamic>) {
              return LimitedCouponRestaurant.fromJson(item);
            }
            if (item is Map) {
              return LimitedCouponRestaurant.fromJson(
                  Map<String, dynamic>.from(item));
            }
            return null;
          })
          .whereType<LimitedCouponRestaurant>()
          .where((r) => r.restaurantId > 0)
          .toList();
    }

    List<IssuedCouponInfo> parseIssued() {
      final value = json['issued_coupons'];
      if (value is! List) return const [];
      return value
          .map((item) {
            if (item is Map<String, dynamic>) {
              return IssuedCouponInfo.fromJson(item);
            }
            if (item is Map) {
              return IssuedCouponInfo.fromJson(Map<String, dynamic>.from(item));
            }
            return null;
          })
          .whereType<IssuedCouponInfo>()
          .where((c) => c.code.isNotEmpty)
          .toList();
    }

    return LimitedCouponOffer(
      couponTypeCode: _normalizeString(json['coupon_type_code']) ?? '',
      couponTypeTitle: _normalizeString(json['coupon_type_title']),
      validDays: _parseOptionalInt(json['valid_days']),
      validHours: _parseOptionalInt(json['valid_hours']),
      period: _normalizeString(json['period']),
      startAt: _parseDate(json['start_at']),
      endAt: _parseDate(json['end_at']),
      claimEndsAt: _parseDate(json['claim_ends_at']),
      claimed: json['claimed'] == true,
      redeemBonus: json['redeem_bonus'] == true,
      source: _normalizeString(json['source']),
      eventKind: _normalizeString(json['event_kind']),
      pickCount: _parseOptionalInt(json['pick_count']) ?? 1,
      remainingCount: _parseOptionalInt(json['remaining_count']) ?? 1,
      restaurants: parseRestaurants(),
      issuedCoupons: parseIssued(),
      userCampus: _normalizeString(json['user_campus']),
      campusRequired: json['campus_required'] == true,
    );
  }

  final String couponTypeCode;
  final String? couponTypeTitle;
  final int? validDays;

  /// 받은 뒤 유효 시간(시간 단위). 화·목 골라받기처럼 하루 안에 만료되는
  /// 쿠폰에 쓰인다. validDays와 동시에 내려오면 validHours를 우선한다.
  final int? validHours;

  /// "ONCE" = 기간 내 1회. "DAILY" = 하루 1장, 다음날 다시 받을 수 있음.
  final String? period;
  final DateTime? startAt;
  final DateTime? endAt;

  /// 오늘 받을 수 있는 마감 시각 (period == DAILY일 때 오늘 23:59:59 KST).
  final DateTime? claimEndsAt;
  final bool claimed;
  final bool redeemBonus;

  /// "CODE" = 학생회·이벤트 코드를 입력해 받은 선택권. 없으면 앱 접속 기획전.
  final String? source;

  /// source == CODE 일 때 "student_council" | "special"
  final String? eventKind;

  /// 이 오퍼로 고를 수 있는 식당 수 전체 / 아직 남은 수. 앱 접속 기획전은 1.
  final int pickCount;
  final int remainingCount;
  final List<LimitedCouponRestaurant> restaurants;
  final List<IssuedCouponInfo> issuedCoupons;

  /// 유저의 등록된 대학가. 미등록이면 null.
  final String? userCampus;

  /// true면 restaurants가 비어 있고, 대학가를 먼저 등록해야 받을 수 있다.
  final bool campusRequired;

  bool get isStudentCouncil => eventKind?.toLowerCase() == 'student_council';

  bool get isTueThuGeneralSelect => couponTypeCode == 'TUE_THU_GENERAL_SELECT';

  /// 이번 화면에서 골라야 하는 식당 수. 후보가 모자라면 후보 수까지만.
  int get picksNeeded {
    final remaining = remainingCount < 1 ? 1 : remainingCount;
    return restaurants.length < remaining ? restaurants.length : remaining;
  }

  bool get isMultiPick => picksNeeded > 1;

  /// 발급 팝업·선택 화면 태그.
  /// 앱 내 설문 보상(설문 참여 감사 쿠폰). 설문을 마친 사람에게만 오퍼가 내려온다.
  bool get isSurveyReward => couponTypeCode == 'SURVEY_GENERAL_SELECT';

  String get tagLabel {
    if (isTueThuGeneralSelect) return '화·목 골라받기 쿠폰';
    if (isSurveyReward) return '설문 참여 쿠폰';
    if (isStudentCouncil) return '학생회 쿠폰';
    if (source?.toUpperCase() == 'CODE') return '이벤트 쿠폰';
    return '한정쿠폰';
  }

  bool get needsSelection =>
      !claimed && couponTypeCode.isNotEmpty && restaurants.isNotEmpty;

  /// 아직 안 받았는데 대학가 미등록이라 후보 식당이 비어 있는 상태.
  /// 이땐 피커 대신 대학가 등록 안내를 보여준다.
  bool get needsCampusRegistration => !claimed && campusRequired;
}

class LimitedCouponClaimResult {
  const LimitedCouponClaimResult._({
    this.couponCode,
    this.issuedCoupons = const [],
    this.errorMessage,
    this.errorCode,
  });

  factory LimitedCouponClaimResult.success({
    required String couponCode,
    List<IssuedCouponInfo> issuedCoupons = const [],
  }) =>
      LimitedCouponClaimResult._(
        couponCode: couponCode,
        issuedCoupons: issuedCoupons,
      );

  factory LimitedCouponClaimResult.failure(String message, {String? code}) =>
      LimitedCouponClaimResult._(errorMessage: message, errorCode: code);

  final String? couponCode;
  final List<IssuedCouponInfo> issuedCoupons;
  final String? errorMessage;
  final String? errorCode;
  bool get isSuccess => errorMessage == null;
}

String limitedClaimErrorMessage(String? code, String? detail) {
  final trimmed = detail?.trim();
  if (trimmed != null && trimmed.isNotEmpty) return trimmed;
  switch (code) {
    case 'coupon_type_required':
      return '쿠폰 정보가 없어요. 다시 시도해 주세요.';
    case 'restaurant_required':
      return '식당을 선택해 주세요.';
    case 'campus_required':
      return '대학가를 먼저 등록하면 쿠폰을 받을 수 있어요.';
    case 'in_progress':
      return '쿠폰을 받는 중이에요. 잠시 후 다시 시도해 주세요.';
    case 'invalid_restaurant':
      return '이 식당은 한정쿠폰 대상이 아니에요.';
    case 'not_in_window':
      return '기획전 기간이 아니에요.';
    case 'invalid_coupon_type':
      return '선택형 한정쿠폰이 아니에요.';
    case 'inactive':
    case 'not_configured':
      return '아직 준비되지 않은 기획전이에요.';
    case 'not_found':
      return '쿠폰 정보를 찾지 못했어요.';
    case 'not_entitled':
      return '코드를 먼저 입력해 주세요.';
    case 'already_claimed':
      return '이미 쿠폰을 모두 받았어요.';
    case 'too_many':
      return '고를 수 있는 식당 수를 넘었어요.';
    default:
      return '쿠폰을 받지 못했어요. 잠시 후 다시 시도해 주세요.';
  }
}

/// 쿠폰 사용 시도 결과 (throw 없이 반환)
class CouponRedeemAttemptResult {
  const CouponRedeemAttemptResult._({
    this.result,
    this.errorMessage,
    this.failReason,
    this.attemptsLeft,
    this.locked = false,
  });

  factory CouponRedeemAttemptResult.success(CouponRedeemResult r) =>
      CouponRedeemAttemptResult._(result: r);

  factory CouponRedeemAttemptResult.failure(
    String msg, {
    String? failReason,
    int? attemptsLeft,
    bool locked = false,
  }) =>
      CouponRedeemAttemptResult._(
        errorMessage: msg,
        failReason: failReason,
        attemptsLeft: attemptsLeft,
        locked: locked,
      );

  /// PIN 오류 시 서버가 알려주는 잠금까지 남은 시도 횟수. 구 서버 응답이면 null.
  final int? attemptsLeft;

  /// 식당 PIN 입력이 잠긴 상태 (연속 실패). 이때는 맞는 PIN도 통과하지 않는다.
  final bool locked;

  final CouponRedeemResult? result;
  final String? errorMessage;

  /// 실패 사유의 안정적인 분류값 (invalid_pin · expired · network 등).
  /// errorMessage는 사용자에게 보여줄 한국어 문구라 집계 키로 쓰면 문구가
  /// 바뀔 때마다 지표가 끊긴다.
  final String? failReason;

  bool get isSuccess => result != null;
}

/// 백엔드 응답의 issued_coupons 항목 (쿠폰 발급 시 반환)
class IssuedCouponInfo {
  const IssuedCouponInfo({
    required this.code,
    this.restaurantId,
    this.issueKey,
    this.campaignCode,
    this.couponTypeCode,
  });

  factory IssuedCouponInfo.fromJson(Map<String, dynamic> json) {
    return IssuedCouponInfo(
      code: json['code']?.toString() ?? '',
      restaurantId: _parseOptionalInt(json['restaurant_id']),
      issueKey: _normalizeString(json['issue_key']),
      campaignCode: _normalizeString(json['campaign_code']),
      couponTypeCode: _normalizeString(json['coupon_type_code']),
    );
  }

  final String code;
  final int? restaurantId;
  final String? issueKey;

  /// 캠페인 코드 (기획전·발급 경로 구분, coupon_issue_source 우선 사용)
  final String? campaignCode;
  final String? couponTypeCode;

  /// coupon_issue_source 값: campaign_code 우선, 없으면 issue_key 기반
  String get couponIssueSource => resolveCouponIssueSourceFor(
        campaignCode: campaignCode,
        issueKey: issueKey,
      );
}

class ReferralAcceptResponse {
  const ReferralAcceptResponse({
    required this.ok,
    this.referralId,
    this.codeKind,
    this.eventKind,
    this.issuedCoupons = const [],
    this.selectOffer,
  });

  factory ReferralAcceptResponse.fromJson(Map<String, dynamic> json) {
    final rawOffer = json['select_offer'];
    List<IssuedCouponInfo> parseIssuedCoupons() {
      final value = json['issued_coupons'];
      if (value is! List) return const [];
      return value
          .map((item) {
            if (item is Map<String, dynamic>) {
              return IssuedCouponInfo.fromJson(item);
            }
            if (item is Map) {
              return IssuedCouponInfo.fromJson(Map<String, dynamic>.from(item));
            }
            return null;
          })
          .whereType<IssuedCouponInfo>()
          .where((c) => c.code.isNotEmpty)
          .toList();
    }

    return ReferralAcceptResponse(
      ok: json['ok'] is bool ? json['ok'] as bool : true,
      referralId: _parseOptionalInt(json['referral_id']),
      codeKind: _normalizeString(json['code_kind']),
      eventKind: _normalizeString(json['event_kind']),
      issuedCoupons: parseIssuedCoupons(),
      selectOffer: rawOffer is Map
          ? LimitedCouponOffer.fromJson(Map<String, dynamic>.from(rawOffer))
          : null,
    );
  }

  final bool ok;
  final int? referralId;

  /// "event" = 학생회·기획 이벤트 코드, "referral" = 친구 초대 코드.
  /// 종류 판단은 서버 응답만 따른다.
  final String? codeKind;

  /// code_kind가 event일 때만. "student_council" | "special"
  final String? eventKind;

  /// 이번 입력으로 나간 쿠폰 요약. 매장명·혜택 제목은 부족할 수 있음.
  final List<IssuedCouponInfo> issuedCoupons;

  /// 바로 발급하지 않고 식당을 골라 받는 코드(학생회 코드 등)일 때만 온다.
  final LimitedCouponOffer? selectOffer;

  bool get isEvent => codeKind?.toLowerCase() == 'event';
  bool get isReferral => codeKind?.toLowerCase() == 'referral';
  bool get isStudentCouncil => eventKind?.toLowerCase() == 'student_council';
  bool get isSpecialEvent => eventKind?.toLowerCase() == 'special';

  List<String> get issuedCouponCodes =>
      issuedCoupons.map((c) => c.code).where((c) => c.isNotEmpty).toList();
}

/// 공용 쿠폰 팝업 카피. 서버 code_kind / event_kind만 본다.
({String tag, String title}) referralIssuedCopy(ReferralAcceptResponse result) {
  if (result.isEvent && result.isStudentCouncil) {
    return (tag: '학생회 쿠폰 발급', title: '학생회 쿠폰 발급');
  }
  if (result.isEvent) {
    return (tag: '이벤트 쿠폰 발급', title: '이벤트 쿠폰 발급');
  }
  if (result.isReferral) {
    return (tag: '친구 초대 쿠폰 발급', title: '친구 초대 쿠폰 발급');
  }
  return (tag: '쿠폰 발급', title: '쿠폰이 발급되었어요');
}

/// GET /api/coupons/invite/my/ 본문에서 공유용 코드를 읽는다.
String? readInviteCode(Map<String, dynamic> json) {
  for (final key in ['code', 'invite_code', 'coupon_code']) {
    final value = json[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

/// issued_coupons 코드와 맞추고, benefit 있는 카드 중 issued_at 최신을 고른다.
UserCoupon? pickIssuedCouponCard(
  List<UserCoupon> coupons, {
  Iterable<String> issuedCodes = const [],
}) {
  final codes =
      issuedCodes.map((c) => c.trim()).where((c) => c.isNotEmpty).toSet();
  var pool = coupons;
  if (codes.isNotEmpty) {
    final matched = coupons.where((c) => codes.contains(c.code)).toList();
    if (matched.isNotEmpty) pool = matched;
  }
  final withBenefit = pool.where((c) => c.benefit != null).toList();
  final ranked = withBenefit.isNotEmpty ? withBenefit : pool;
  if (ranked.isEmpty) return null;
  final sorted = [...ranked]..sort((a, b) =>
      (b.issuedAt?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.issuedAt?.millisecondsSinceEpoch ?? 0));
  return sorted.first;
}

/// issued_coupons 파싱·로깅. 로깅한 코드 집합 반환 (diff 중복 방지용)
Set<String> _logIssuedCouponsFromResponse(Map<String, dynamic> json) {
  final value = json['issued_coupons'];
  if (value is! List) return {};
  final logged = <String>{};
  for (final item in value) {
    final map = item is Map<String, dynamic>
        ? item
        : (item is Map ? Map<String, dynamic>.from(item) : null);
    if (map == null) continue;
    final c = IssuedCouponInfo.fromJson(map);
    if (c.code.isEmpty) continue;
    final params = <String, Object>{
      AnalyticsEvents.paramRestaurantId: c.restaurantId ?? 0,
      AnalyticsEvents.paramCouponIssueSource: c.couponIssueSource,
      AnalyticsEvents.paramCouponCode: c.code,
    };
    if (c.couponTypeCode != null && c.couponTypeCode!.isNotEmpty) {
      params[AnalyticsEvents.paramCouponTypeCode] = c.couponTypeCode!;
    }
    AnalyticsLogger.logEvent(AnalyticsEvents.couponIssued, parameters: params);
    logged.add(c.code);
  }
  return logged;
}

/// 조건 충족 시 자동 발급되는 쿠폰(플래시 등): fetch 시 이전 목록과 diff하여
/// 새로 추가된 쿠폰에 대해 coupon_issued 로깅
Future<void> _logNewCouponsFromDiff(
  List<UserCoupon> coupons, {
  Set<String> alreadyLogged = const {},
}) async {
  if (coupons.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final seenJson = prefs.getString(_kSeenCouponCodesKey);
    final seen = seenJson != null
        ? (jsonDecode(seenJson) as List<dynamic>?)
                ?.map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toSet() ??
            <String>{}
        : <String>{};

    final excluded = seen.union(alreadyLogged);
    final newCoupons =
        coupons.where((c) => c.code.isNotEmpty && !excluded.contains(c.code));

    for (final c in newCoupons) {
      final params = <String, Object>{
        AnalyticsEvents.paramRestaurantId: c.restaurantId ?? 0,
        AnalyticsEvents.paramCouponIssueSource: c.couponIssueSource,
        AnalyticsEvents.paramCouponCode: c.code,
      };
      AnalyticsLogger.logEvent(AnalyticsEvents.couponIssued,
          parameters: params);
    }

    final currentCodes =
        coupons.map((c) => c.code).where((s) => s.isNotEmpty).toSet();
    final updated = excluded.union(currentCodes);
    await prefs.setString(_kSeenCouponCodesKey, jsonEncode(updated.toList()));
  } catch (_) {
    // 로깅 실패는 쿠폰 조회를 막지 않음
  }
}

class CouponService {
  static Future<List<UserCoupon>> fetchMyCoupons({CouponStatus? status}) async {
    // 시연 빌드(--dart-define=DEMO_WALLET=true)에서는 서버 대신 데모 쿠폰 반환
    if (kDemoWallet) {
      return demoCouponsJson().map(UserCoupon.fromJson).toList();
    }
    if (!await ApiClient.hasAccessToken()) {
      return const <UserCoupon>[];
    }
    final Map<String, dynamic>? params;
    if (status != null && status != CouponStatus.unknown) {
      params = {'status': status.apiValue};
    } else {
      params = null;
    }

    try {
      // 최대 10초까지 응답을 기다리고, 그 이상 걸리면
      // 명시적으로 네트워크 타임아웃 에러를 발생시킨다.
      final http.Response response = await ApiClient.get(
        '/api/coupons/my/',
        queryParameters: params,
      ).timeout(
        const Duration(seconds: 10),
      );

      final decoded = _decodeResponseBody(response);
      List<UserCoupon> coupons;
      Set<String> alreadyLogged = {};
      if (decoded is List) {
        coupons = decoded
            .map((item) => UserCoupon.fromJson(Map<String, dynamic>.from(item)))
            .toList();
      } else if (decoded is Map<String, dynamic>) {
        alreadyLogged = _logIssuedCouponsFromResponse(decoded);
        if (decoded['results'] is List) {
          coupons = (decoded['results'] as List)
              .map((item) =>
                  UserCoupon.fromJson(Map<String, dynamic>.from(item)))
              .toList();
        } else {
          coupons = const [];
        }
      } else {
        coupons = const [];
      }
      coupons = coupons.where(_isVisibleCouponType).toList();
      await _logNewCouponsFromDiff(coupons, alreadyLogged: alreadyLogged);
      return coupons;
    } on TimeoutException catch (e) {
      // 쿠폰 전용 타임아웃은 10초로 제한하고, UI에서 새로고침을 안내하기 위해
      // 네트워크 예외로 변환해 상위에서 처리하도록 전달한다.
      throw ApiNetworkException('쿠폰 조회 요청 시간 초과: $e');
    } catch (e) {
      // 실제 사용자 쿠폰 리스트에서는 더 이상 테스트용 목업 쿠폰을 노출하지 않기 위해
      // 네트워크/인증 오류를 상위 호출자로 전달한다.
      print('CouponService: Fetch failed ($e)');
      rethrow;
    }
  }

  /// 운영 종료된 쿠폰 종류. 서버 데이터 정리(마이그레이션 0093) 전까지 앱에서 가린다.
  /// 이미 발급된 쿠폰이라 서버 혜택 비활성만으로는 사라지지 않는다.
  static const _hiddenCampaignCodes = {
    'APP_OPEN_MON_EVENT',
    'APP_OPEN_WED_EVENT',
  };
  static const _hiddenCouponKeywords = ['월요병 치료 쿠폰', '술요일 쿠폰'];

  static bool _isVisibleCouponType(UserCoupon coupon) {
    final buckets = <String>[
      coupon.campaignBucket?.trim().toUpperCase() ?? '',
      coupon.campaignCode?.trim().toUpperCase() ?? '',
      coupon.couponTypeCode?.trim().toUpperCase() ?? '',
    ];
    if (buckets.any(_hiddenCampaignCodes.contains)) {
      return false;
    }
    final issueKey = coupon.issueKey?.toUpperCase() ?? '';
    if (issueKey.contains('APP_OPEN_MON') ||
        issueKey.contains('APP_OPEN_WED')) {
      return false;
    }
    final bucketName = coupon.campaignBucketName ?? '';
    if (_hiddenCouponKeywords.any(bucketName.contains)) {
      return false;
    }
    // 캠페인 코드가 안 내려오는 과거 발급분은 문구로 거른다.
    final text =
        '${coupon.benefit?.title ?? ''} ${coupon.benefit?.subtitle ?? ''}';
    return !_hiddenCouponKeywords.any(text.contains);
  }

  static List<UserCoupon> _getMockCoupons() {
    return [
      UserCoupon(
        code: 'TEST-COUPON-1234',
        status: CouponStatus.issued,
        restaurantId: 999,
        benefit: const CouponBenefitInfo(
          title: 'Test Coupon',
          subtitle: 'Welcome!',
          description: 'A mock coupon for testing purposes',
          restaurantName: 'Test Restaurant',
        ),
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      ),
    ];
  }

  static Future<StampStatus> fetchStampStatus(
      {required int restaurantId}) async {
    // 데모는 고니식탁만 가짜로 채운다. 다른 매장은 실제 API를 그대로 태워
    // "적립은 됐다는데 도장이 안 찍히는" 반쪽 상태를 만들지 않는다.
    if (kDemoWallet && restaurantId == kDemoRestaurantId) {
      return StampStatus.fromJson(demoStampStatusJson());
    }
    final response = await ApiClient.get(
      '/api/coupons/stamps/my/',
      queryParameters: {'restaurant_id': restaurantId},
    );
    final decoded = _decodeResponseBody(response);
    // 적립 직후 값이 0으로 돌아오는 현상 추적용 (디버그 빌드 전용)
    assert(() {
      debugPrint('[stamp][GET r=$restaurantId] ${response.statusCode} '
          '${response.body.length > 400 ? '${response.body.substring(0, 400)}…' : response.body}');
      return true;
    }());
    if (decoded is Map<String, dynamic>) {
      return StampStatus.fromJson(decoded);
    }
    return const StampStatus(current: 0, target: 0);
  }

  static Future<StampStatusCollection> fetchAllStampStatuses() async {
    if (kDemoWallet) {
      return StampStatusCollection(
        statuses: <int, StampStatus>{
          kDemoRestaurantId: StampStatus.fromJson(demoStampStatusJson()),
        },
        defaultTarget: AppConfigService.stampDefaultCycleTarget,
        hasResults: true,
      );
    }
    final response = await ApiClient.get(
      '/api/coupons/stamps/my/all/',
    );
    final decoded = _decodeResponseBody(response);
    Map<int, StampStatus> parseStatuses(dynamic value) {
      if (value is! List) return const <int, StampStatus>{};
      final result = <int, StampStatus>{};
      for (final item in value) {
        if (item is! Map) continue;
        final mapItem = Map<String, dynamic>.from(item);
        final restaurantId = _parseInt(mapItem['restaurant_id']);
        if (restaurantId == 0) continue;
        Map<String, dynamic> statusJson;
        final statusValue = mapItem['status'];
        if (statusValue is Map<String, dynamic>) {
          statusJson = statusValue;
        } else if (statusValue is Map) {
          statusJson = Map<String, dynamic>.from(statusValue);
        } else {
          statusJson = Map<String, dynamic>.from(mapItem)
            ..remove('restaurant_id');
        }
        result[restaurantId] = StampStatus.fromJson(statusJson);
      }
      return result;
    }

    if (decoded is Map<String, dynamic>) {
      final resultsRaw = decoded['results'];
      final statuses = parseStatuses(resultsRaw);
      final defaultTarget = _parseInt(decoded['default_target']);
      final hasResults =
          resultsRaw is List && resultsRaw.isNotEmpty && statuses.isNotEmpty;
      return StampStatusCollection(
        statuses: statuses,
        defaultTarget: defaultTarget > 0 ? defaultTarget : null,
        hasResults: hasResults,
      );
    }
    return const StampStatusCollection(
      statuses: <int, StampStatus>{},
      defaultTarget: null,
      hasResults: false,
    );
  }

  /// 스탬프 적립 결과. 성공 시 result, 실패 시 errorMessage (throw 없이 반환)
  static Future<StampAddResult> addStamp({
    required int restaurantId,
    required String pin,
    int count = 1,
    String? idemKey,
  }) async {
    final maxPerScan = AppConfigService.stampMaxPerScan;
    final safeCount = count.clamp(1, maxPerScan).toInt();
    // 데모 모드는 서버를 안 쓴다. 메모리 상태를 올려 도장이 실제로 찍히게 한다.
    if (kDemoWallet && restaurantId == kDemoRestaurantId) {
      return StampAddResult.success(
        StampActionResult.fromJson(demoAddStampJson(safeCount)),
      );
    }
    final resolvedIdemKey = (idemKey != null && idemKey.trim().isNotEmpty)
        ? idemKey.trim()
        : _generateIdempotencyKey();
    final body = <String, dynamic>{
      'restaurant_id': restaurantId,
      'pin': pin,
      'count': safeCount,
    };

    try {
      final response = await ApiClient.postWithoutThrow(
        '/api/coupons/stamps/add/',
        body: body,
        headers: {'Idempotency-Key': resolvedIdemKey},
      );
      if (response.statusCode >= 400) {
        final error = _extractApiErrorFromBody(response.body);
        final msg = _userFacingDetail(response) ??
            (response.statusCode == 403 || error?.code == 'invalid_pin'
                ? 'PIN 번호가 올바르지 않아요. 다시 확인해 주세요.'
                : response.statusCode == 429
                    ? '이 식당은 ${AppConfigService.stampDailyLimitLabel}까지만 스탬프를 적립할 수 있어요.'
                    : response.statusCode == 400 &&
                            error?.code == 'invalid_stamp_count'
                        ? '스탬프 적립 개수는 1개 이상 ${AppConfigService.stampMaxPerScan}개 이하만 가능해요.'
                        : _failText(response.statusCode));
        return StampAddResult.failure(
          msg,
          errorCode: error?.code,
          statusCode: response.statusCode,
        );
      }
      final decoded = _decodeResponseBody(response);
      if (decoded is Map<String, dynamic>) {
        return StampAddResult.success(StampActionResult.fromJson(decoded));
      }
      return StampAddResult.success(
          const StampActionResult(ok: true, added: 0, current: 0, target: 0));
    } on ApiAuthException catch (e) {
      return StampAddResult.failure(e.message);
    } on ApiNetworkException catch (e) {
      if (e.isTimeout) {
        // 서버에서 적립됐을 수도 있다. 「다시 시도」로 새 요청을 보내면 두 번 찍힐 수 있어
        // 화면이 현황을 다시 불러와 보여 주게 한다.
        return StampAddResult.failure(
          '응답이 늦어 적립됐는지 확인하지 못했어요. 스탬프 현황을 확인해 주세요.',
          errorCode: StampAddResult.resultUnknownCode,
        );
      }
      return StampAddResult.failure(AppError.from(e).snackText);
    } catch (e) {
      return StampAddResult.failure(AppError.from(e).snackText);
    }
  }

  /// POST /api/coupons/check/ - 쿠폰 조회/검증 (사용 직전 benefit.notes 등 최신 정보 조회)
  static Future<UserCoupon> checkCoupon({required String couponCode}) async {
    final response = await ApiClient.post(
      '/api/coupons/check/',
      body: {'coupon_code': couponCode},
    );
    final decoded = _decodeResponseBody(response);
    if (decoded is Map<String, dynamic>) {
      return UserCoupon.fromJson(decoded);
    }
    throw ApiHttpException(response.statusCode, response.body);
  }

  static Future<CouponRedeemResult> redeemCoupon({
    required String couponCode,
    required int restaurantId,
    required String pin,
  }) async {
    final response = await ApiClient.post(
      '/api/coupons/redeem/',
      body: {
        'coupon_code': couponCode,
        'restaurant_id': restaurantId,
        'pin': pin,
      },
    );
    final decoded = _decodeResponseBody(response);
    if (decoded is Map<String, dynamic>) {
      return CouponRedeemResult.fromJson(decoded);
    }
    return CouponRedeemResult(ok: true, couponCode: couponCode);
  }

  /// 쿠폰 사용 시도. throw 없이 성공/실패 반환 (PIN 오류 등 입력창 내 에러 표시용)
  static Future<CouponRedeemAttemptResult> redeemCouponWithoutThrow({
    required String couponCode,
    required int restaurantId,
    required String pin,
  }) async {
    try {
      final response = await ApiClient.postWithoutThrow(
        '/api/coupons/redeem/',
        body: {
          'coupon_code': couponCode,
          'restaurant_id': restaurantId,
          'pin': pin,
        },
      );
      if (response.statusCode >= 400) {
        final error = _extractApiErrorFromBody(response.body);
        final attempts = _parseRedeemPinState(response.body);
        final codeMsg = _redeemMessageForCode(
          error?.code,
          lockSeconds: attempts.lockSeconds,
        );
        final msg = codeMsg ??
            _userFacingDetail(response) ??
            (response.statusCode == 400 || response.statusCode == 401
                ? 'PIN이 올바르지 않아요. 다시 확인해 주세요.'
                : _failText(response.statusCode));
        return CouponRedeemAttemptResult.failure(
          msg,
          failReason: _redeemFailReasonForCode(error?.code) ??
              _redeemFailReason(response.statusCode, response.body),
          attemptsLeft: attempts.attemptsLeft,
          locked: error?.code == 'pin_locked' || attempts.locked,
        );
      }
      final decoded = _decodeResponseBody(response);
      if (decoded is Map<String, dynamic>) {
        final result = CouponRedeemResult.fromJson(decoded);
        final bonus = result.bonusCoupon;
        if (bonus != null && bonus.code.isNotEmpty) {
          final logged = _logIssuedCouponsFromResponse({
            'issued_coupons': [
              {
                'code': bonus.code,
                'restaurant_id': bonus.restaurantId,
                'issue_key': bonus.issueKey,
                'campaign_code': bonus.campaignCode,
                'coupon_type_code': bonus.couponTypeCode,
              },
            ],
          });
          await markCouponsAsSeen(logged);
        }
        return CouponRedeemAttemptResult.success(result);
      }
      return CouponRedeemAttemptResult.success(
          CouponRedeemResult(ok: true, couponCode: couponCode));
    } on ApiAuthException catch (e) {
      return CouponRedeemAttemptResult.failure(e.message, failReason: 'auth');
    } on ApiNetworkException catch (e) {
      if (e.isTimeout) return _resolveTimedOutRedeem(couponCode);
      return CouponRedeemAttemptResult.failure(
        AppError.from(e).snackText,
        failReason: 'network',
      );
    } catch (e) {
      return CouponRedeemAttemptResult.failure(
        AppError.from(e).snackText,
        failReason: 'unknown',
      );
    }
  }

  /// 쿠폰 사용 요청이 시간 초과 — 서버에서 쓰였는지 모른다. 쿠폰 상태를 다시 읽어 가린다(1211).
  /// 서버 확인(/api/coupons/check/)은 쿠폰 행을 잠그고 읽어서, 앞 요청이 아직 처리 중이면
  /// 그게 끝난 뒤의 상태를 준다.
  static Future<CouponRedeemAttemptResult> _resolveTimedOutRedeem(
    String couponCode,
  ) async {
    try {
      final coupon = await checkCoupon(couponCode: couponCode);
      if (coupon.status == CouponStatus.redeemed) {
        return CouponRedeemAttemptResult.success(
            CouponRedeemResult(ok: true, couponCode: couponCode));
      }
      if (coupon.status == CouponStatus.issued) {
        return CouponRedeemAttemptResult.failure(
          '응답이 늦어 쿠폰을 사용하지 못했어요. 다시 시도해 주세요.',
          failReason: 'timeout',
        );
      }
    } catch (_) {
      // 확인도 안 되면 아래 문구로
    }
    return CouponRedeemAttemptResult.failure(
      '응답이 늦어 쿠폰이 사용됐는지 확인하지 못했어요. 쿠폰함에서 확인해 주세요.',
      failReason: 'timeout_unknown',
    );
  }

  /// 서버가 내려주는 `code`별 사용자 문구. 모르는 code면 null (기존 문구로 폴백).
  static String? _redeemMessageForCode(String? code, {int? lockSeconds}) {
    switch (code) {
      case 'invalid_pin':
        return 'PIN이 올바르지 않아요. 다시 확인해 주세요.';
      case 'pin_locked':
        final minutes = lockSeconds != null && lockSeconds >= 60
            ? (lockSeconds / 60).ceil()
            : 10;
        return 'PIN을 여러 번 틀려서 $minutes분간 멈췄어요. 쿠폰은 그대로 있어요.';
      case 'coupon_used':
        return '이미 사용한 쿠폰이에요.';
      case 'coupon_expired':
        return '유효기간이 지난 쿠폰이에요.';
      case 'restaurant_mismatch':
        return '이 매장에서 쓸 수 있는 쿠폰이 아니에요.';
    }
    return null;
  }

  static String? _redeemFailReasonForCode(String? code) {
    switch (code) {
      case 'invalid_pin':
        return 'invalid_pin';
      case 'pin_locked':
        return 'pin_locked';
      case 'coupon_used':
        return 'already_used';
      case 'coupon_expired':
        return 'expired';
      case 'restaurant_mismatch':
        return 'restaurant_mismatch';
    }
    return null;
  }

  static ({int? attemptsLeft, bool locked, int? lockSeconds})
      _parseRedeemPinState(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final left = decoded['attempts_left'];
        final lock = decoded['lock_seconds'];
        return (
          attemptsLeft: left is num ? left.toInt() : null,
          locked: decoded['locked'] == true,
          lockSeconds: lock is num ? lock.toInt() : null,
        );
      }
    } catch (_) {}
    return (attemptsLeft: null, locked: false, lockSeconds: null);
  }

  /// 사용 실패 사유 분류. 매장 마찰(만료·중복 사용·PIN 오류)을 구분해야
  /// 시도 대비 차감 성공률이 낮은 매장의 원인을 알 수 있다.
  static String _redeemFailReason(int statusCode, String body) {
    final lower = body.toLowerCase();
    if (lower.contains('expired') || lower.contains('만료')) return 'expired';
    if (lower.contains('already') ||
        lower.contains('used') ||
        lower.contains('이미')) {
      return 'already_used';
    }
    if (statusCode == 400 || statusCode == 401) return 'invalid_pin';
    if (statusCode == 404) return 'not_found';
    if (statusCode >= 500) return 'server_error';
    return 'http_$statusCode';
  }

  static Future<Map<String, dynamic>> fetchInviteCode() async {
    Future<Map<String, dynamic>> request(String path) async {
      final response = await ApiClient.get(
        path,
        authenticated: true,
      );
      final decoded = _decodeResponseBody(response);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      throw ApiHttpException(response.statusCode, response.body);
    }

    try {
      return await request('/api/coupons/invite/my/');
    } on ApiHttpException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) {
        return request('/api/coupons/invite-code/');
      }
      rethrow;
    }
  }

  static Future<ReferralAcceptResponse> acceptReferralCode({
    required String refCode,
  }) async {
    final response = await ApiClient.post(
      '/api/coupons/referrals/accept/',
      body: {'ref_code': refCode},
    );
    final decoded = _decodeResponseBody(response);
    if (decoded is Map<String, dynamic>) {
      final logged = _logIssuedCouponsFromResponse(decoded);
      await markCouponsAsSeen(logged);
      return ReferralAcceptResponse.fromJson(decoded);
    }
    return const ReferralAcceptResponse(ok: true);
  }

  /// 입력 성공 직후 지갑용 카드. ISSUED 목록을 새로 받아 benefit이 있는 최신을 고른다.
  static Future<UserCoupon?> fetchIssuedCouponCard({
    Iterable<String> issuedCodes = const [],
  }) async {
    try {
      final issued = await fetchMyCoupons(status: CouponStatus.issued);
      final picked = pickIssuedCouponCard(issued, issuedCodes: issuedCodes);
      if (picked != null) return picked;
    } catch (_) {}
    try {
      final all = await fetchMyCoupons();
      return pickIssuedCouponCard(all, issuedCodes: issuedCodes);
    } catch (_) {
      return null;
    }
  }

  /// POST /api/coupons/signup/complete/ - 회원가입 완료 시 쿠폰 발급.
  /// restaurantId(가입 시 고른 식당, 온보딩 룰렛에서 선택)는 서버가 필수로 받는다 —
  /// 안 실으면 신규 계정은 restaurant_required(400)로 실패한다. 이미 가입 쿠폰을
  /// 받은 계정은 서버가 restaurant_id 없이도 기존 쿠폰을 그대로 반환한다(멱등).
  static Future<Map<String, dynamic>> signupComplete(
      {int? restaurantId}) async {
    final response = await ApiClient.post(
      '/api/coupons/signup/complete/',
      body: <String, dynamic>{
        if (restaurantId != null) 'restaurant_id': restaurantId,
      },
    );
    final decoded = _decodeResponseBody(response);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    final logged = _logIssuedCouponsFromResponse(map);
    await markCouponsAsSeen(logged);
    return map;
  }

  /// POST /api/coupons/referrals/qualify/ - 친구초대 자격 확인 시 쿠폰 발급
  static Future<Map<String, dynamic>> referralsQualify() async {
    final response = await ApiClient.post(
      '/api/coupons/referrals/qualify/',
      body: <String, dynamic>{},
    );
    final decoded = _decodeResponseBody(response);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    final logged = _logIssuedCouponsFromResponse(map);
    await markCouponsAsSeen(logged);
    return map;
  }

  /// POST /api/coupons/flash/claim/ - 플래시 쿠폰 수령
  static Future<Map<String, dynamic>> flashClaim() async {
    final response = await ApiClient.post(
      '/api/coupons/flash/claim/',
      body: <String, dynamic>{},
    );
    final decoded = _decodeResponseBody(response);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    final logged = _logIssuedCouponsFromResponse(map);
    await markCouponsAsSeen(logged);
    return map;
  }

  /// POST /api/coupons/final-exam/claim/ - 기말고사 쿠폰 수령
  static Future<Map<String, dynamic>> finalExamClaim() async {
    final response = await ApiClient.post(
      '/api/coupons/final-exam/claim/',
      body: <String, dynamic>{},
    );
    final decoded = _decodeResponseBody(response);
    final map = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    final logged = _logIssuedCouponsFromResponse(map);
    await markCouponsAsSeen(logged);
    return map;
  }

  /// GET /api/coupons/limited/offers/ — 기간 한정 기획전 선택형 한정쿠폰.
  /// 앱 접속 시 자동 발급하지 않고, claimed == false 이고 식당 목록이 있을 때만 선택 UI.
  static Future<List<LimitedCouponOffer>> fetchLimitedOffers() async {
    if (kDemoWallet) return const [];
    if (!await ApiClient.hasAccessToken()) {
      return const [];
    }
    final response = await ApiClient.get('/api/coupons/limited/offers/');
    final decoded = _decodeResponseBody(response);
    if (decoded is! Map<String, dynamic>) return const [];
    final results = decoded['results'];
    if (results is! List) return const [];
    return results
        .map((item) {
          if (item is Map<String, dynamic>) {
            return LimitedCouponOffer.fromJson(item);
          }
          if (item is Map) {
            return LimitedCouponOffer.fromJson(Map<String, dynamic>.from(item));
          }
          return null;
        })
        .whereType<LimitedCouponOffer>()
        .toList();
  }

  /// POST /api/coupons/limited/claim/
  /// 여러 곳을 고르는 오퍼(학생회 코드 등)는 [restaurantIds]를 한 번에 보낸다.
  static Future<LimitedCouponClaimResult> claimLimitedCoupon({
    required String couponTypeCode,
    required int restaurantId,
    List<int>? restaurantIds,
  }) {
    return postLimitedClaim(
      '/api/coupons/limited/claim/',
      {
        'coupon_type_code': couponTypeCode,
        'restaurant_id': restaurantId,
        if (restaurantIds != null && restaurantIds.isNotEmpty)
          'restaurant_ids': restaurantIds,
      },
    );
  }

  /// Only a matching offer with an explicit status can resolve an unknown POST.
  /// An absent offer (expired/filtered) does not prove that issuance failed.
  static Future<bool?> checkLimitedClaimed(LimitedCouponOffer offer) async {
    try {
      final response = await ApiClient.get('/api/coupons/limited/offers/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decodeResponseBody(response);
      if (decoded is! Map || decoded['results'] is! List) return null;
      for (final raw in decoded['results'] as List) {
        if (raw is! Map || raw['coupon_type_code'] != offer.couponTypeCode) {
          continue;
        }
        // A DAILY offer on the next day describes a different issuance period.
        if (offer.claimEndsAt != null &&
            _parseDate(raw['claim_ends_at']) != offer.claimEndsAt) {
          return null;
        }
        return raw['claimed'] is bool ? raw['claimed'] as bool : null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 골라 받는 쿠폰 수령 응답({coupon_code, issued_coupons} 또는 {detail, code})을 해석한다.
  /// 한정쿠폰 수령과 설문 완료(/api/surveys/<code>/complete/)가 같이 쓴다.
  static Future<LimitedCouponClaimResult> postLimitedClaim(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      // These endpoints deduplicate by user/coupon on the server; they do not
      // implement Idempotency-Key. Unknown outcomes are resolved with GET only.
      final response = await ApiClient.postWithoutThrow(path, body: body)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 500) {
        return LimitedCouponClaimResult.failure(
            '처리 결과를 확인하지 못했어요. 쿠폰함을 확인해 주세요.',
            code: 'uncertain');
      }
      if (response.statusCode >= 400) {
        final error = _extractApiErrorFromBody(response.body);
        return LimitedCouponClaimResult.failure(
          limitedClaimErrorMessage(
              error?.code, readableServerText(error?.detail)),
          code: error?.code,
        );
      }
      final decoded = _decodeResponseBody(response);
      final map =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          map.isEmpty ||
          map['ok'] == false) {
        return LimitedCouponClaimResult.failure(
            '처리 결과를 확인하지 못했어요. 쿠폰함을 확인해 주세요.',
            code: 'uncertain');
      }
      final logged = _logIssuedCouponsFromResponse(map);
      await markCouponsAsSeen(logged);
      final issued = <IssuedCouponInfo>[];
      final rawIssued = map['issued_coupons'];
      if (rawIssued is List) {
        for (final item in rawIssued) {
          if (item is Map<String, dynamic>) {
            issued.add(IssuedCouponInfo.fromJson(item));
          } else if (item is Map) {
            issued.add(
                IssuedCouponInfo.fromJson(Map<String, dynamic>.from(item)));
          }
        }
      }
      final couponCode = map['coupon_code']?.toString() ??
          (issued.isNotEmpty ? issued.first.code : '');
      if (couponCode.isEmpty && issued.every((c) => c.code.isEmpty)) {
        return LimitedCouponClaimResult.failure(
            '처리 결과를 확인하지 못했어요. 쿠폰함을 확인해 주세요.',
            code: 'uncertain');
      }
      return LimitedCouponClaimResult.success(
        couponCode: couponCode,
        issuedCoupons: issued.where((c) => c.code.isNotEmpty).toList(),
      );
    } on TimeoutException {
      return LimitedCouponClaimResult.failure(
          '처리 결과를 확인하지 못했어요. 잠시 후 결과를 확인해 주세요.',
          code: 'uncertain');
    } on ApiAuthException catch (e) {
      return LimitedCouponClaimResult.failure(e.message, code: 'auth');
    } on ApiNetworkException {
      // 받기 요청이 나갔는지 모른다 — 쿠폰함을 보라고 안내한다
      return LimitedCouponClaimResult.failure(
        '인터넷 연결이 끊겨 결과를 확인하지 못했어요. 쿠폰함을 확인해 주세요.',
        code: 'uncertain',
      );
    } catch (e) {
      return LimitedCouponClaimResult.failure('처리 결과를 확인하지 못했어요. 쿠폰함을 확인해 주세요.',
          code: 'uncertain');
    }
  }

  /// 다른 경로(추천인 입력 등)에서 coupon_issued 로깅한 코드를 등록.
  /// 이후 fetchMyCoupons diff 시 중복 로깅 방지.
  static Future<void> markCouponsAsSeen(Iterable<String> codes) async {
    if (codes.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final seenJson = prefs.getString(_kSeenCouponCodesKey);
      final seen = seenJson != null
          ? (jsonDecode(seenJson) as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .where((s) => s.isNotEmpty)
                  .toSet() ??
              <String>{}
          : <String>{};
      final updated = seen.union(codes.where((s) => s.isNotEmpty).toSet());
      await prefs.setString(_kSeenCouponCodesKey, jsonEncode(updated.toList()));
    } catch (_) {}
  }

  static dynamic _decodeResponseBody(http.Response response) {
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      return null;
    }
  }
}

String _generateIdempotencyKey() {
  final random = Random.secure();
  String part(int len) {
    const chars = '0123456789abcdef';
    return List.generate(len, (_) => chars[random.nextInt(chars.length)])
        .join();
  }

  // UUID v4 형태(8-4-4-4-12)로 생성해 중복 요청 방지 키로 사용.
  return '${part(8)}-${part(4)}-${part(4)}-${part(4)}-${part(12)}';
}

int? _parseOptionalInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed);
  }
  return null;
}

String? _normalizeString(dynamic value) {
  if (value is String) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return trimmed;
  }
  return null;
}

/// 실패 응답에서 화면에 그대로 써도 되는 서버 문구만 꺼낸다. 5xx 는 쓰지 않고(「internal error」),
/// 4xx 도 한글 문장일 때만(「not found」 · 영어 검증 문구는 앱 문구로). 1211.
String? _userFacingDetail(http.Response response) {
  if (response.statusCode >= 500) return null;
  return readableServerText(_extractDetailFromBody(response.body));
}

String? _extractDetailFromBody(String body) {
  if (body.isEmpty) return null;
  final trimmed = body.trim();
  // JSON이 아니면 (ValidationError 등) 기술 문구를 사용자 친화 문구로 변환
  if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
    final friendly = _toUserFriendlyMessage(trimmed);
    return friendly != trimmed ? friendly : null;
  }
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      for (final key in ['detail', 'message', 'error']) {
        final value = decoded[key];
        if (value is String && value.isNotEmpty) {
          return _toUserFriendlyMessage(value);
        }
        if (value is List && value.isNotEmpty) {
          final first = value.first;
          if (first is String && first.isNotEmpty) {
            return _toUserFriendlyMessage(first);
          }
        }
      }
    }
  } catch (_) {}
  return null;
}

class _ApiErrorPayload {
  const _ApiErrorPayload({
    this.detail,
    this.code,
  });

  final String? detail;
  final String? code;
}

_ApiErrorPayload? _extractApiErrorFromBody(String body) {
  if (body.isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final detail = _extractDetailFromBody(body);
    final rawCode = decoded['code'];
    final code = rawCode is String && rawCode.isNotEmpty ? rawCode : null;
    return _ApiErrorPayload(detail: detail, code: code);
  } catch (_) {
    return null;
  }
}

/// 기술적 에러 문구를 사용자 친화 문구로 변환 (식당 상세 진입 후이므로 PIN 관련 문구만)
String _toUserFriendlyMessage(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('invalid merchant code') ||
      (lower.contains('invalid') &&
          (lower.contains('pin') || lower.contains('password'))) ||
      lower.contains('validationerror') ||
      lower.contains('request method') ||
      lower.contains('/api/')) {
    return 'PIN이 올바르지 않아요. 다시 확인해 주세요.';
  }
  return raw;
}

/// visit_range "1_4" 또는 "1-4" 형식 파싱 → (minVisit, maxVisit)
(int?, int?) _parseVisitRange(String s) {
  final parts = s.split(RegExp(r'[_\-\s]+'));
  if (parts.length >= 2) {
    final min = int.tryParse(parts[0].trim());
    final max = int.tryParse(parts[1].trim());
    if (min != null && max != null) return (min, max);
  }
  if (parts.length == 1) {
    final single = int.tryParse(parts[0].trim());
    if (single != null) return (single, single);
  }
  return (null, null);
}

int _parseInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _parseDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}
