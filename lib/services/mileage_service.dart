import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'coupon_service.dart' show UserCoupon;

/// 마일리지 잔액 요약 (GET /api/mileage/summary/)
class MileageSummary {
  const MileageSummary({required this.balance, required this.monthEarned});

  factory MileageSummary.fromJson(Map<String, dynamic> json) {
    return MileageSummary(
      balance: _asInt(json['balance']),
      monthEarned: _asInt(json['month_earned']),
    );
  }

  final int balance;
  final int monthEarned;
}

/// 지갑 배지 수치 (GET /api/wallet/overview/)
class WalletOverview {
  const WalletOverview({
    required this.mileage,
    required this.usableCoupons,
    required this.expiringSoon,
    required this.activeStampStores,
  });

  factory WalletOverview.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic> section(String key) {
      final raw = json[key];
      return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    }

    final mileage = section('mileage');
    final coupons = section('coupons');
    final stamps = section('stamps');
    return WalletOverview(
      mileage: MileageSummary(
        balance: _asInt(mileage['balance']),
        monthEarned: _asInt(mileage['month_earned']),
      ),
      usableCoupons: _asInt(coupons['usable']),
      expiringSoon: _asInt(coupons['expiring_soon']),
      activeStampStores: _asInt(stamps['active_stores']),
    );
  }

  final MileageSummary mileage;
  final int usableCoupons;
  final int expiringSoon;
  final int activeStampStores;
}

/// 마일리지 원장 1건 (GET /api/mileage/history/)
class MileageEvent {
  const MileageEvent({
    required this.delta,
    required this.reason,
    required this.memo,
    this.createdAt,
  });

  factory MileageEvent.fromJson(Map<String, dynamic> json) {
    return MileageEvent(
      delta: _asInt(json['delta']),
      reason: json['reason']?.toString() ?? '',
      memo: json['memo']?.toString() ?? '',
      createdAt: _asDate(json['created_at']),
    );
  }

  final int delta;
  final String reason;
  final String memo;
  final DateTime? createdAt;

  bool get isEarn => delta > 0;

  /// 메모가 비어 있을 때 사유 코드로 대체 표기 (스펙 5.1 REASON)
  String get label {
    if (memo.isNotEmpty) return memo;
    switch (reason) {
      case 'VISIT':
      case 'STAMP_VISIT':
        return '방문 적립';
      case 'COUPON_USE':
        return '쿠폰 사용 적립';
      case 'MISSION':
        return '미션 보상';
      case 'RAFFLE':
        return '응모 차감';
      case 'COUPON_EXCHANGE':
        return '쿠폰 교환 사용';
      case 'ADMIN':
        return '운영 조정';
      default:
        return '마일리지 변동';
    }
  }
}

class MileageHistoryPage {
  const MileageHistoryPage({required this.events, this.nextCursor});

  final List<MileageEvent> events;
  final String? nextCursor;

  bool get hasMore => nextCursor != null && nextCursor!.isNotEmpty;
}

/// 응모 가능한 식사권 (GET /api/raffles/)
class RaffleBoard {
  const RaffleBoard({required this.raffles, this.nextOpensAt});

  final List<Raffle> raffles;
  final DateTime? nextOpensAt;
}

class Raffle {
  const Raffle({
    required this.id,
    required this.title,
    required this.prizeAmount,
    required this.costMileage,
    required this.restaurantName,
    required this.entriesCount,
    required this.entered,
    this.myTickets = 0,
    this.allStores = true,
    this.closesAt,
  });

  factory Raffle.fromJson(Map<String, dynamic> json) {
    final myTickets = _asInt(json['my_tickets']);
    return Raffle(
      id: _asInt(json['id']),
      title: json['title']?.toString() ?? '식사권',
      prizeAmount: _asInt(json['prize_amount']),
      costMileage: _asInt(json['cost_mileage']),
      restaurantName: json['restaurant_name']?.toString() ?? '',
      entriesCount: _asInt(json['participant_count']),
      entered: json['entered'] == true || myTickets > 0,
      myTickets: myTickets,
      // 서버가 all_stores를 안 주는 구버전이면 매장명 유무로 판단한다.
      allStores: json['all_stores'] == true ||
          (json['all_stores'] == null && json['restaurant_id'] == null),
      closesAt: _asDate(json['closes_at']),
    );
  }

  final int id;
  final String title;
  final int prizeAmount;
  final int costMileage;
  final String restaurantName;
  final int entriesCount;

  /// 내가 이 대회에 1장 이상 응모했는지. 서버가 my_tickets를 안 주는 구버전과도
  /// 호환되도록 남겨 둔다 (그때는 정확한 장수 대신 이 불리언만 참고).
  final bool entered;

  /// 내가 이 대회에 산 티켓 장수. 0이면 아직 응모 전.
  final int myTickets;

  /// 전 매장에서 쓸 수 있는 식사권인지 (마일리지는 매장 구분 없이 사용)
  final bool allStores;
  final DateTime? closesAt;

  Raffle copyWith({
    int? entriesCount,
    bool? entered,
    int? myTickets,
  }) {
    return Raffle(
      id: id,
      title: title,
      prizeAmount: prizeAmount,
      costMileage: costMileage,
      restaurantName: restaurantName,
      entriesCount: entriesCount ?? this.entriesCount,
      entered: entered ?? this.entered,
      myTickets: myTickets ?? this.myTickets,
      allStores: allStores,
      closesAt: closesAt,
    );
  }
}

/// 내 응모 1건 (GET /api/raffles/my/)
class MyRaffleEntry {
  const MyRaffleEntry({
    required this.raffleId,
    required this.title,
    required this.prizeAmount,
    required this.costMileage,
    required this.status,
    required this.won,
    required this.allStores,
    this.closesAt,
    this.createdAt,
  });

  factory MyRaffleEntry.fromJson(Map<String, dynamic> json) {
    return MyRaffleEntry(
      raffleId: _asInt(json['raffle_id']),
      title: json['title']?.toString() ?? '식사권',
      prizeAmount: _asInt(json['prize_amount']),
      costMileage: _asInt(json['cost_mileage']),
      status: json['status']?.toString() ?? 'OPEN',
      won: json['won'] == true,
      allStores: json['all_stores'] != false,
      closesAt: _asDate(json['closes_at']),
      createdAt: _asDate(json['created_at']),
    );
  }

  final int raffleId;
  final String title;
  final int prizeAmount;
  final int costMileage;

  /// OPEN(진행중) · CLOSED(마감) · DRAWN(추첨완료)
  final String status;
  final bool won;
  final bool allStores;
  final DateTime? closesAt;
  final DateTime? createdAt;

  /// 추첨 전이면 결과를 확정 표기하지 않는다.
  String get resultLabel {
    if (status != 'DRAWN') return '추첨 대기';
    return won ? '당첨' : '미당첨';
  }
}

/// 아직 확인하지 않은 당첨 팝업 (GET /api/raffles/win-popups/)
class RaffleWinPopup {
  const RaffleWinPopup({
    required this.id,
    required this.raffleId,
    required this.title,
    required this.prizeAmount,
    this.won = true,
  });

  factory RaffleWinPopup.fromJson(Map<String, dynamic> json) {
    return RaffleWinPopup(
      id: _asInt(json['id'] ?? json['popup_id']),
      raffleId: _asInt(json['raffle_id']),
      title: json['title']?.toString() ?? '식사권',
      prizeAmount: _asInt(json['prize_amount']),
      won: json['won'] != false,
    );
  }

  final int id;
  final int raffleId;
  final String title;
  final int prizeAmount;
  final bool won;
}

/// 당첨자 발표 1건 (GET /api/raffles/winners/)
class RaffleWinner {
  const RaffleWinner({
    required this.raffleId,
    required this.title,
    required this.prizeAmount,
    required this.costMileage,
    required this.entriesCount,
    required this.winnerNickname,
    required this.allStores,
    required this.restaurantName,
    this.drawnAt,
  });

  factory RaffleWinner.fromJson(Map<String, dynamic> json) {
    return RaffleWinner(
      raffleId: _asInt(json['raffle_id']),
      title: json['title']?.toString() ?? '식사권',
      prizeAmount: _asInt(json['prize_amount']),
      costMileage: _asInt(json['cost_mileage']),
      entriesCount: _asInt(json['participant_count']),
      winnerNickname: json['winner_nickname']?.toString() ?? '당첨자 미정',
      allStores: json['all_stores'] != false,
      restaurantName: json['restaurant_name']?.toString() ?? '',
      drawnAt: _asDate(json['drawn_at']),
    );
  }

  final int raffleId;
  final String title;
  final int prizeAmount;
  final int costMileage;
  final int entriesCount;

  /// 서버가 첫 글자만 남기고 마스킹해 내려주는 닉네임
  final String winnerNickname;
  final bool allStores;
  final String restaurantName;
  final DateTime? drawnAt;
}

/// 응모 결과. 실패 시 code로 사유 구분 (스펙 6.2)
class RaffleEnterResult {
  const RaffleEnterResult({
    required this.ok,
    this.balanceAfter,
    this.entriesCount,
    this.code,
    this.message,
    this.balance,
  });

  final bool ok;
  final int? balanceAfter;
  final int? entriesCount;

  /// INSUFFICIENT_MILEAGE · ALREADY_ENTERED · RAFFLE_CLOSED (서버)
  /// TIMEOUT · NETWORK_ERROR (앱이 붙임 — 서버 처리 여부를 모르는 실패)
  final String? code;
  final String? message;

  /// 잔액 부족 시 서버가 알려주는 현재 잔액
  final int? balance;

  bool get isAlreadyEntered => code == 'ALREADY_ENTERED';
}

class MileageService {
  static Future<MileageSummary?> fetchSummary() async {
    try {
      if (!await ApiClient.hasAccessToken()) return null;
      final response = await ApiClient.get('/api/mileage/summary/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      if (decoded is Map<String, dynamic>) {
        return MileageSummary.fromJson(decoded);
      }
    } catch (_) {}
    // API 미배포 구간의 UI 확인용. 릴리스 빌드에서는 동작하지 않는다. (배포 후 삭제)
    if (kDebugMode)
      return const MileageSummary(balance: 12400, monthEarned: 1800);
    return null;
  }

  /// 지갑 진입 시 탭 배지 수치 일괄 조회. 미배포면 null이라 배지를 숨긴다.
  static Future<WalletOverview?> fetchWalletOverview() async {
    try {
      if (!await ApiClient.hasAccessToken()) return null;
      final response = await ApiClient.get('/api/wallet/overview/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      if (decoded is Map<String, dynamic>) {
        return WalletOverview.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  /// 커서 페이지네이션 20건 (스펙 7.1)
  static Future<MileageHistoryPage> fetchHistory({String? cursor}) async {
    try {
      final response = await ApiClient.get(
        '/api/mileage/history/',
        queryParameters: cursor != null ? {'cursor': cursor} : null,
      ).timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      if (decoded is Map<String, dynamic>) {
        final raw = decoded['results'];
        final events = raw is List
            ? raw
                .whereType<Map>()
                .map((e) => MileageEvent.fromJson(Map<String, dynamic>.from(e)))
                .toList()
            : <MileageEvent>[];
        return MileageHistoryPage(
          events: events,
          nextCursor: _cursorFrom(decoded['next']),
        );
      }
    } catch (_) {}
    if (kDebugMode && cursor == null) {
      return MileageHistoryPage(events: _devEvents());
    }
    return const MileageHistoryPage(events: []);
  }

  static Future<List<Raffle>> fetchRaffles() async =>
      (await fetchRaffleBoard()).raffles;

  /// 응모 목록 + 아직 열리지 않은 다음 회차의 시작 시각(없으면 null).
  /// 진행 중인 응모가 없을 때 "다음 응모 ○시 시작"을 보여주는 데 쓴다.
  static Future<RaffleBoard> fetchRaffleBoard() async {
    try {
      final response = await ApiClient.get('/api/raffles/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final raw =
          decoded is Map<String, dynamic> ? decoded['results'] : decoded;
      if (raw is List) {
        final nextRaw =
            decoded is Map<String, dynamic> ? decoded['next_opens_at'] : null;
        return RaffleBoard(
          raffles: raw
              .whereType<Map>()
              .map((e) => Raffle.fromJson(Map<String, dynamic>.from(e)))
              .toList(),
          nextOpensAt:
              nextRaw is String ? DateTime.tryParse(nextRaw)?.toLocal() : null,
        );
      }
    } catch (_) {}
    if (kDebugMode) return RaffleBoard(raffles: _devRaffles());
    return const RaffleBoard(raffles: []);
  }

  static Future<List<MyRaffleEntry>> fetchMyEntries() async {
    try {
      final response = await ApiClient.get('/api/raffles/my/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final raw =
          decoded is Map<String, dynamic> ? decoded['results'] : decoded;
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => MyRaffleEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    if (kDebugMode) return _devMyEntries();
    return const [];
  }

  static Future<List<RaffleWinPopup>> fetchUnseenWinPopups() async {
    try {
      final response = await ApiClient.get('/api/raffles/win-popups/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final raw =
          decoded is Map<String, dynamic> ? decoded['results'] : decoded;
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => RaffleWinPopup.fromJson(Map<String, dynamic>.from(e)))
            .where((e) => e.id > 0)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  static Future<void> markWinPopupsSeen(List<int> ids) async {
    if (ids.isEmpty) return;
    try {
      await ApiClient.post(
        '/api/raffles/win-popups/',
        body: {'ids': ids},
      );
    } catch (e) {
      debugPrint('[Raffle] mark win popups failed: $e');
    }
  }

  static Future<List<RaffleWinner>> fetchWinners() async {
    try {
      final response = await ApiClient.get('/api/raffles/winners/')
          .timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final raw =
          decoded is Map<String, dynamic> ? decoded['results'] : decoded;
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => RaffleWinner.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    if (kDebugMode) return _devWinners();
    return const [];
  }

  /// 응모. 재시도 시 중복 차감을 막기 위해 멱등 키를 항상 보낸다 (스펙 6.2).
  /// quantity로 한 번에 여러 장 응모할 수 있다 (기본 1장).
  static Future<RaffleEnterResult> enterRaffle(
    int raffleId, {
    String? idempotencyKey,
    int quantity = 1,
  }) async {
    try {
      final response = await ApiClient.postWithoutThrow(
        '/api/raffles/$raffleId/enter/',
        body: {
          'idempotency_key': idempotencyKey ?? generateRaffleKey(raffleId),
          'quantity': quantity,
        },
      ).timeout(const Duration(seconds: 15));
      final decoded = _decode(response);
      final map =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode >= 400) {
        return RaffleEnterResult(
          ok: false,
          code: map['code']?.toString(),
          message: map['detail']?.toString(),
          balance: map['balance'] == null ? null : _asInt(map['balance']),
        );
      }
      final raffle = map['raffle'] is Map
          ? Map<String, dynamic>.from(map['raffle'])
          : null;
      return RaffleEnterResult(
        ok: true,
        balanceAfter: _asInt(map['balance']),
        entriesCount: raffle?['participant_count'] == null
            ? null
            : _asInt(raffle!['participant_count']),
      );
    } on TimeoutException {
      // 서버는 이미 차감했을 수 있다. 같은 키로 재시도하면 서버가 첫 성공 응답을
      // 그대로 돌려주므로(enter_raffle 멱등 처리) 구매는 그때 ticket_purchase 로 잡힌다.
      // 응답이 늦는 빈도를 보려고 네트워크 오류와 구분해 둔다(화면 문구는 동일).
      return const RaffleEnterResult(
        ok: false,
        code: 'TIMEOUT',
        message: '네트워크 오류로 응모하지 못했어요.',
      );
    } catch (_) {
      return const RaffleEnterResult(
        ok: false,
        code: 'NETWORK_ERROR',
        message: '네트워크 오류로 응모하지 못했어요.',
      );
    }
  }

  /// QR 스캔 딥링크로 식당 화면에 진입했을 때 방문 마일리지 적립 + 그 식당
  /// 일반쿠폰 최초 1회 발급을 시도한다.
  /// 하루 최대 적립 횟수를 넘겨도 credited: false로 정상 응답이 오므로,
  /// 화면 이동 자체는 이 결과와 무관하게 계속 진행하면 된다.
  ///
  /// [source]는 유입 경로(qr · share)로 원장 MileageEvent.source 에 저장된다.
  /// 모르면 보내지 않는다 — 서버는 빈 값으로 저장하고 적립은 그대로 한다.
  static Future<QrVisitResult> creditQrVisit(
    int restaurantId, {
    String? idempotencyKey,
    String? source,
  }) async {
    try {
      final response = await ApiClient.postWithoutThrow(
        '/api/mileage/qr-visit/',
        body: {
          'restaurant_id': restaurantId,
          if (source != null) 'source': source,
        },
        headers: {
          'Idempotency-Key': idempotencyKey ?? generateQrVisitKey(restaurantId),
          // 이 앱은 첫 방문(coupon_arrived) 시트에도 스탬프(PIN) 버튼이 있다. 이 표시가 없는 옛 앱에는
          // 서버가 첫 방문도 스탬프 시트로 내려 PIN 입력 길을 열어 준다.
          'X-Client-Caps': 'qr_stamp_buttons',
        },
      ).timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final map =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode >= 400) {
        // 코드 없는 에러(401 등)도 qr_visit_credit 에서 사유가 보이게 상태코드를 남긴다.
        return QrVisitResult(
          credited: false,
          code: map['code']?.toString() ?? 'http_${response.statusCode}',
        );
      }
      final rawCoupons = map['coupons'];
      final issuedCoupons = rawCoupons is List
          ? rawCoupons
              .whereType<Map>()
              .map((c) => UserCoupon.fromJson(Map<String, dynamic>.from(c)))
              .toList()
          : const <UserCoupon>[];
      return QrVisitResult(
        credited: map['credited'] == true,
        code: map['code']?.toString(),
        delta: _asInt(map['delta']),
        balance: map['balance'] == null ? null : _asInt(map['balance']),
        couponIssued: map['coupon_issued'] == true,
        issuedCoupons: issuedCoupons,
        entry: map['entry'] is Map
            ? QrEntry.fromJson(Map<String, dynamic>.from(map['entry'] as Map))
            : null,
      );
    } catch (e) {
      debugPrint('[Mileage] QR visit credit failed: $e');
      return const QrVisitResult(credited: false, code: 'network_error');
    }
  }
}

/// 스탬프 없는 매장의 방문 적립 카드 값 (GET /api/mileage/visit/).
class StoreVisitStatus {
  const StoreVisitStatus({
    required this.available,
    required this.points,
    required this.doubled,
    required this.creditedToday,
    required this.dailyLimit,
    required this.balance,
  });

  factory StoreVisitStatus.fromJson(Map<String, dynamic> json) =>
      StoreVisitStatus(
        available: json['available'] == true,
        points: _asInt(json['points']),
        doubled: json['doubled'] == true,
        creditedToday: json['credited_today'] == true,
        dailyLimit: _asInt(json['daily_limit']),
        balance: _asInt(json['balance']),
      );

  /// 이 매장이 방문 적립 대상인지(스탬프를 꺼 둔 매장).
  final bool available;

  /// 이번에 받을 점수(2배 주간이면 이미 곱한 값).
  final int points;
  final bool doubled;
  final bool creditedToday;
  final int dailyLimit;
  final int balance;

  StoreVisitStatus copyWith({bool? creditedToday, int? balance}) =>
      StoreVisitStatus(
        available: available,
        points: points,
        doubled: doubled,
        creditedToday: creditedToday ?? this.creditedToday,
        dailyLimit: dailyLimit,
        balance: balance ?? this.balance,
      );
}

/// 방문 적립 결과 (POST /api/mileage/visit/).
class StoreVisitResult {
  const StoreVisitResult({
    required this.ok,
    this.delta = 0,
    this.balance,
    this.code,
    this.message,
    this.statusCode,
  });

  final bool ok;
  final int delta;
  final int? balance;

  /// invalid_pin · pin_locked · visit_daily_limit_reached · network_error 등
  final String? code;
  final String? message;
  final int? statusCode;
}

class StoreVisitService {
  static Future<StoreVisitStatus?> fetchStatus(int restaurantId) async {
    try {
      final response = await ApiClient.get(
        '/api/mileage/visit/',
        queryParameters: {'restaurant_id': restaurantId},
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final decoded = _decode(response);
      return decoded is Map<String, dynamic>
          ? StoreVisitStatus.fromJson(decoded)
          : null;
    } catch (e) {
      debugPrint('[Mileage] store visit status failed: $e');
      return null;
    }
  }

  static Future<StoreVisitResult> credit(int restaurantId, String pin) async {
    final key =
        'visit-$restaurantId-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
    try {
      final response = await ApiClient.postWithoutThrow(
        '/api/mileage/visit/',
        body: {'restaurant_id': restaurantId, 'pin': pin},
        headers: {'Idempotency-Key': key},
      ).timeout(const Duration(seconds: 8));
      final decoded = _decode(response);
      final map =
          decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode >= 400 || map['ok'] == false) {
        return StoreVisitResult(
          ok: false,
          code: map['code']?.toString() ?? 'http_${response.statusCode}',
          message: map['detail']?.toString() ?? '적립하지 못했어요. 다시 확인해 주세요.',
          statusCode: response.statusCode,
          balance: map['balance'] == null ? null : _asInt(map['balance']),
        );
      }
      final delta = map['delta'];
      final balance = map['balance'];
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          map['ok'] != true ||
          map['credited'] != true ||
          delta is! int ||
          delta <= 0 ||
          balance is! int ||
          balance < 0) {
        return const StoreVisitResult(
            ok: false,
            code: 'invalid_response',
            message: '적립 결과를 확인하지 못했어요. 잔액을 확인해 주세요.');
      }
      return StoreVisitResult(
        ok: true,
        delta: delta,
        balance: balance,
        statusCode: response.statusCode,
      );
    } catch (e) {
      debugPrint('[Mileage] store visit credit failed: $e');
      return const StoreVisitResult(
        ok: false,
        code: 'network_error',
        message: '네트워크 오류로 적립하지 못했어요.',
      );
    }
  }
}

/// QR 진입 후 보여 줄 화면 분기 (서버 coupons/qr_entry.py 와 같은 값).
enum QrEntryBranch {
  couponArrived('coupon_arrived'),
  couponHeld('coupon_held'),
  stampProgress('stamp_progress'),
  stampDoneToday('stamp_done_today'),
  none('none');

  const QrEntryBranch(this.value);
  final String value;

  static QrEntryBranch parse(String? raw) => QrEntryBranch.values
      .firstWhere((b) => b.value == raw, orElse: () => QrEntryBranch.none);
}

class QrEntryStamp {
  const QrEntryStamp({
    this.enabled = false,
    this.current = 0,
    this.target = 0,
    this.remaining = 0,
    this.nextReward = '',
    this.stampedToday = false,
    this.lastVisitAt,
  });

  factory QrEntryStamp.fromJson(Map<String, dynamic> json) => QrEntryStamp(
        enabled: json['enabled'] == true,
        current: _asInt(json['current']),
        target: _asInt(json['target']),
        remaining: _asInt(json['remaining']),
        nextReward: json['next_reward']?.toString() ?? '',
        stampedToday: json['stamped_today'] == true,
        lastVisitAt: DateTime.tryParse(json['last_visit_at']?.toString() ?? '')
            ?.toLocal(),
      );

  final bool enabled;
  final int current;
  final int target;

  /// 가장 가까운 보상까지 남은 개수.
  final int remaining;
  final String nextReward;
  final bool stampedToday;
  final DateTime? lastVisitAt;
}

class QrEntry {
  const QrEntry({
    required this.branch,
    required this.restaurantId,
    this.couponCode,
    this.couponIsReward = false,
    this.stamp = const QrEntryStamp(),
  });

  factory QrEntry.fromJson(Map<String, dynamic> json) => QrEntry(
        branch: QrEntryBranch.parse(json['branch']?.toString()),
        restaurantId: _asInt(json['restaurant_id']),
        couponCode: json['coupon_code']?.toString(),
        couponIsReward: json['coupon_is_reward'] == true,
        stamp: json['stamp'] is Map
            ? QrEntryStamp.fromJson(
                Map<String, dynamic>.from(json['stamp'] as Map))
            : const QrEntryStamp(),
      );

  final QrEntryBranch branch;
  final int restaurantId;

  /// 함께 쓰도록 유도할 쿠폰 (첫 방문이면 방금 발급된 것, 재방문이면 아직 안 쓴 것).
  final String? couponCode;

  /// couponCode 가 스탬프 보상 쿠폰인지.
  final bool couponIsReward;
  final QrEntryStamp stamp;
}

/// QR 딥링크 방문 적립 결과 (POST /api/mileage/qr-visit/)
class QrVisitResult {
  const QrVisitResult({
    required this.credited,
    this.code,
    this.delta = 0,
    this.balance,
    this.couponIssued = false,
    this.issuedCoupons = const [],
    this.entry,
  });

  final bool credited;

  /// 서버가 정한 QR 진입 화면 분기. 구 서버 응답이면 null.
  final QrEntry? entry;

  /// disabled · daily_limit_reached · network_error 등
  final String? code;
  final int delta;
  final int? balance;

  /// 이 요청으로 그 식당 일반쿠폰이 새로 발급됐는지 (최초 1회만 true).
  final bool couponIssued;
  final List<UserCoupon> issuedCoupons;
}

/// 추첨 회차 식별자(draw_round). 서버가 회차 개념을 내려주지 않아 마감일의
/// 주차로 파생한다 (같은 주 마감 건을 한 회차로 묶는다). 상점·응모 내역이
/// 같은 값을 써야 이벤트끼리 이어지므로 여기 한 곳에만 둔다.
///
/// 주의: ISO 8601 주차가 아니라 1월 1일 기준 단순 주차다. 수·금 주 2회 추첨이
/// 같은 값으로 묶이는 한계가 있다. 서버가 회차를 내려주기 시작하면 그 값으로
/// 교체해야 하며, 그 전까지 BigQuery 집계는 이 규칙과 동일하게 맞춰야 한다.
String? drawRoundFromClosesAt(DateTime? closesAt) {
  if (closesAt == null) return null;
  final d = DateTime.utc(closesAt.year, closesAt.month, closesAt.day);
  final week = ((d.difference(DateTime.utc(d.year, 1, 1)).inDays +
              DateTime.utc(d.year, 1, 1).weekday -
              1) ~/
          7) +
      1;
  return '${d.year}-W${week.toString().padLeft(2, '0')}';
}

/// qr-visit-<restaurantId>-<난수>. 같은 딥링크 오픈 이벤트를 재시도할 때
/// 동일 키를 넘겨야 중복 적립이 막힌다.
String generateQrVisitKey(int restaurantId) {
  final random = Random.secure();
  final suffix =
      List.generate(12, (_) => '0123456789abcdef'[random.nextInt(16)]).join();
  return 'qr-visit-$restaurantId-$suffix';
}

/// 디버그 전용 샘플 (프로토타입 화면 11 기준). 배포 후 아래 두 함수를 삭제할 것.
List<MileageEvent> _devEvents() {
  final now = DateTime.now();
  return [
    MileageEvent(
        delta: 500, reason: 'VISIT', memo: '고니식탁 방문 적립', createdAt: now),
    MileageEvent(
        delta: -500,
        reason: 'RAFFLE',
        memo: '식사권 응모',
        createdAt: now.subtract(const Duration(days: 1))),
    MileageEvent(
        delta: 300,
        reason: 'MISSION',
        memo: '미션 보상',
        createdAt: now.subtract(const Duration(days: 2))),
    MileageEvent(
        delta: 500,
        reason: 'VISIT',
        memo: '혜화문식당 방문 적립',
        createdAt: now.subtract(const Duration(days: 3))),
  ];
}

List<Raffle> _devRaffles() {
  final now = DateTime.now();
  return [
    Raffle(
        id: 1,
        title: '식사권',
        prizeAmount: 5000,
        costMileage: 500,
        restaurantName: '',
        entriesCount: 1240,
        entered: false,
        closesAt: now.add(const Duration(days: 3))),
    Raffle(
        id: 2,
        title: '식사권',
        prizeAmount: 10000,
        costMileage: 1000,
        restaurantName: '',
        entriesCount: 860,
        entered: false,
        closesAt: now.add(const Duration(days: 3))),
  ];
}

List<MyRaffleEntry> _devMyEntries() {
  final now = DateTime.now();
  return [
    MyRaffleEntry(
        raffleId: 91,
        title: '식사권',
        prizeAmount: 10000,
        costMileage: 1000,
        status: 'DRAWN',
        won: true,
        allStores: true,
        closesAt: now.subtract(const Duration(days: 4)),
        createdAt: now.subtract(const Duration(days: 7))),
    MyRaffleEntry(
        raffleId: 90,
        title: '식사권',
        prizeAmount: 5000,
        costMileage: 500,
        status: 'DRAWN',
        won: false,
        allStores: true,
        closesAt: now.subtract(const Duration(days: 11)),
        createdAt: now.subtract(const Duration(days: 14))),
    MyRaffleEntry(
        raffleId: 1,
        title: '식사권',
        prizeAmount: 5000,
        costMileage: 500,
        status: 'OPEN',
        won: false,
        allStores: true,
        closesAt: now.add(const Duration(days: 3)),
        createdAt: now.subtract(const Duration(days: 1))),
  ];
}

List<RaffleWinner> _devWinners() {
  final now = DateTime.now();
  return [
    RaffleWinner(
        raffleId: 91,
        title: '식사권',
        prizeAmount: 10000,
        costMileage: 1000,
        entriesCount: 934,
        winnerNickname: '김**',
        allStores: true,
        restaurantName: '',
        drawnAt: now.subtract(const Duration(days: 4))),
    RaffleWinner(
        raffleId: 90,
        title: '식사권',
        prizeAmount: 5000,
        costMileage: 500,
        entriesCount: 1187,
        winnerNickname: '이**',
        allStores: true,
        restaurantName: '',
        drawnAt: now.subtract(const Duration(days: 11))),
  ];
}

/// raffle-<id>-<난수>. 한 번의 응모 시도에 대해 호출부가 키를 보관했다가
/// 재시도 시 같은 키를 넘겨야 중복 차감이 막힌다.
String generateRaffleKey(int raffleId) {
  final random = Random.secure();
  final suffix =
      List.generate(12, (_) => '0123456789abcdef'[random.nextInt(16)]).join();
  return 'raffle-$raffleId-$suffix';
}

String? _cursorFrom(dynamic next) {
  if (next is String && next.isNotEmpty) {
    return Uri.tryParse(next)?.queryParameters['cursor'];
  }
  return null;
}

dynamic _decode(http.Response response) {
  if (response.bodyBytes.isEmpty) return null;
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } catch (_) {
    return null;
  }
}

int _asInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

DateTime? _asDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  return null;
}
