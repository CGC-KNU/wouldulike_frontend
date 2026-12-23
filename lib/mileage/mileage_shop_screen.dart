import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:new1/mileage/my_raffle_entries_screen.dart';
import 'package:new1/mileage/raffle_terms_screen.dart';
import 'package:new1/mileage/raffle_winners_screen.dart';
import 'package:new1/services/app_config_service.dart';
import 'package:new1/services/mileage_service.dart';
import '../config/analytics_events.dart';
import '../utils/analytics_logger.dart';
import '../widgets/ticket_shell.dart';
import '../config/screen_ids.dart';
import 'package:new1/widgets/content_width.dart';

/// 마일리지 상점 (프로토타입 화면 11, 스펙 7.2).
/// 지갑 마일리지 탭에 [embedded]로 들어가고, 딥링크(type=shop)는 단독 화면으로 연다.
class MileageShopScreen extends StatefulWidget {
  const MileageShopScreen({
    super.key,
    this.initialSummary,
    this.embedded = false,
    this.header,
    this.footer,
    this.onRefresh,
    this.onEntered,
  });

  final MileageSummary? initialSummary;

  /// 지갑 탭 안에 넣을 때. 앱바 없이 그리고, 앱바의 '내 응모'는 본문 버튼으로 옮긴다.
  final bool embedded;

  /// 목록 맨 위·맨 아래에 붙는 위젯. 상점과 한 스크롤로 움직인다.
  final Widget? header;
  final Widget? footer;

  /// 당겨서 새로고침할 때 상점과 함께 다시 불러올 것 (지갑 내역 등).
  final Future<void> Function()? onRefresh;

  /// 응모가 새로 처리됐을 때. 차감 내역을 바로 보여주려고 쓴다.
  final VoidCallback? onEntered;

  @override
  State<MileageShopScreen> createState() => _MileageShopScreenState();
}

class _MileageShopScreenState extends State<MileageShopScreen> {
  static const _ink = Color(0xFF191F28);
  static const _sub = Color(0xFF4E5968);
  static const _faint = Color(0xFF8B95A1);
  static const _line = Color(0xFFE7E9EF);
  static const _primary = Color(0xFF4F46E5);
  static const _tint = Color(0xFFEEF1FE);
  static const _bg = Color(0xFFFAFAFD);

  MileageSummary? _summary;
  List<Raffle> _raffles = const [];
  DateTime? _nextOpensAt;

  /// "마일리지 쌓는 법" 카드. 응모 일정 카드와 같이 접고 펼 수 있고(상태 저장), 기본은 접힘.
  static const _earnGuideCollapsedKey = 'wallet_mileage_earn_guide_collapsed';
  bool _earnGuideCollapsed = true;

  Future<void> _loadEarnGuideCollapsed() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() =>
          _earnGuideCollapsed = prefs.getBool(_earnGuideCollapsedKey) ?? true);
    }
  }

  Future<void> _toggleEarnGuide() async {
    setState(() => _earnGuideCollapsed = !_earnGuideCollapsed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_earnGuideCollapsedKey, _earnGuideCollapsed);
  }
  bool _isLoading = true;
  int? _submittingId;

  /// 응모 진행 중인 건의 멱등 키. 같은 수량으로 재시도할 때만 같은 키를 보내
  /// 중복 차감을 막는다. 구매 성공 또는 수량 변경 시 지워서, 다음 시도는 새
  /// 키로 시작한다 — 그렇지 않으면 수량을 바꿔 다시 응모해도 서버가 이전 시도의
  /// 재시도로 오인해 "이미 처리된 응모"로 조용히 무시해 버린다.
  final Map<int, String> _pendingKeys = {};

  /// 카드별로 고른 응모 수량 (기본 1장).
  final Map<int, int> _quantities = {};

  /// 티켓 노치를 절취선 높이에 맞추기 위한 앵커. 카드마다 하나씩 유지한다.
  final Map<int, GlobalKey> _notchKeys = {};

  static const int _maxQuantityPerPurchase = 20;

  /// 확인 다이얼로그가 완전히 뜨기 전(비동기 await 시작 직후)의 짧은 틈에
  /// 버튼이 연타되면 `_enter`가 두 번 동시에 실행돼 같은 멱등 키로 요청이
  /// 두 번 나갈 수 있다 — `_submittingId`는 다이얼로그 이후에야 세팅되므로
  /// 그 틈을 못 막는다. 이 셋은 함수 진입 시점에 동기적으로 체크해 막는다.
  final Set<int> _enteringRaffleIds = {};

  /// ticket_purchase_view는 목록 로드 뒤 1회만 보낸다 (새로고침마다 부풀지 않게).
  bool _viewLogged = false;

  @override
  void initState() {
    super.initState();
    _summary = widget.initialSummary;
    _loadEarnGuideCollapsed();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      MileageService.fetchSummary(),
      MileageService.fetchRaffleBoard(),
    ]);
    if (!mounted) return;
    final board = results[1] as RaffleBoard;
    setState(() {
      _summary = (results[0] as MileageSummary?) ?? _summary;
      _raffles = board.raffles;
      _nextOpensAt = board.nextOpensAt;
      _isLoading = false;
    });
    _logShopView();
  }

  /// 응모 화면 진입. 잔액 대비 응모 가능 건수를 함께 실어, 마일리지가 모자라
  /// 되돌아가는 이탈과 그냥 둘러보는 이탈을 구분할 수 있게 한다.
  /// 같은 대회에 여러 장 추가 응모할 수 있으므로 이미 응모한 대회도 센다.
  void _logShopView() {
    if (_viewLogged) return;
    _viewLogged = true;
    final balance = _summary?.balance ?? 0;
    final affordable =
        _raffles.where((r) => r.costMileage <= balance).length;
    AnalyticsLogger.logEvent(
      AnalyticsEvents.ticketPurchaseView,
      parameters: {
        AnalyticsEvents.paramBalance: balance,
        'affordable_raffles': affordable,
        AnalyticsEvents.paramCount: _raffles.length,
      },
    );
  }

  /// 마감까지 남은 일수. 서버가 준 closes_at 기준으로만 계산한다.
  int? _dday(DateTime? closesAt) {
    if (closesAt == null) return null;
    final diff = closesAt.difference(AppConfigService.now());
    if (diff.isNegative) return 0;
    return diff.inHours ~/ 24;
  }

  int _quantityFor(Raffle raffle) => _quantities[raffle.id] ?? 1;

  void _changeQuantity(Raffle raffle, int delta) {
    final next =
        (_quantityFor(raffle) + delta).clamp(1, _maxQuantityPerPurchase);
    if (next == _quantityFor(raffle)) return;
    setState(() => _quantities[raffle.id] = next);
    // 수량을 바꾸면 이전 시도와 다른 새 구매이므로, 남아있던 재시도용 키를 버려
    // 다음 응모하기 탭에서 새 멱등 키가 발급되게 한다.
    _pendingKeys.remove(raffle.id);
  }

  Future<void> _enter(Raffle raffle) async {
    if (!_enteringRaffleIds.add(raffle.id)) return;
    try {
      await _enterInternal(raffle);
    } finally {
      _enteringRaffleIds.remove(raffle.id);
    }
  }

  Future<void> _enterInternal(Raffle raffle) async {
    final quantity = _quantityFor(raffle);
    final totalCost = raffle.costMileage * quantity;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '응모할까요?',
          style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 17,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        content: Text(
          '${_comma(quantity)}장 · ${_comma(totalCost)} M 차감 · 취소와 환급은 안 돼요.\n'
          '당첨되면 쿠폰함으로 발급해 드려요.',
          style: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: _sub,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('응모하기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submittingId = raffle.id);
    final key =
        _pendingKeys.putIfAbsent(raffle.id, () => generateRaffleKey(raffle.id));
    final result = await MileageService.enterRaffle(
      raffle.id,
      idempotencyKey: key,
      quantity: quantity,
    );
    if (!mounted) return;

    setState(() => _submittingId = null);

    // 중복 응모 응답은 이미 처리된 구매로 해석한다 (스펙 6.2 멱등 키).
    if (result.ok || result.isAlreadyEntered) {
      _pendingKeys.remove(raffle.id);
      setState(() {
        // 새 구매를 시작할 수 있도록 수량은 1로 되돌린다.
        _quantities[raffle.id] = 1;
        if (result.balanceAfter != null) {
          _summary = MileageSummary(
            balance: result.balanceAfter!,
            monthEarned: _summary?.monthEarned ?? 0,
          );
        }
        _raffles = _raffles
            .map((r) => r.id == raffle.id
                ? r.copyWith(
                    entriesCount: result.entriesCount ?? r.entriesCount,
                    entered: true,
                    myTickets: result.ok
                        ? r.myTickets + quantity
                        : (r.myTickets == 0 ? quantity : r.myTickets),
                  )
                : r)
            .toList();
      });
      // 중복 응모(멱등 키 재사용)는 마일리지 차감이 없으므로 구매로 세지 않는다.
      // 타임아웃 뒤 같은 키 재시도는 서버가 첫 성공 응답을 그대로 주므로 ok 로 잡힌다.
      if (result.ok) {
        final drawRound = drawRoundFromClosesAt(raffle.closesAt);
        widget.onEntered?.call();
        AnalyticsLogger.logEvent(
          AnalyticsEvents.ticketPurchase,
          parameters: {
            AnalyticsEvents.paramRaffleId: raffle.id,
            if (drawRound != null) AnalyticsEvents.paramDrawRound: drawRound,
            AnalyticsEvents.paramCount: quantity,
            AnalyticsEvents.paramPointsSpent: totalCost,
            if (result.balanceAfter != null)
              AnalyticsEvents.paramBalanceAfter: result.balanceAfter,
            if (result.entriesCount != null)
              AnalyticsEvents.paramEntriesCount: result.entriesCount,
            AnalyticsEvents.paramFaceValue: raffle.prizeAmount,
            AnalyticsEvents.paramEntryPoint: 'mileage_shop',
          },
        );
      }
      _snack(result.ok
          ? '${_comma(quantity)}장 응모 완료! 당첨되면 쿠폰함으로 드려요.'
          : '이미 처리된 응모예요.');
      return;
    }

    // 잔액 부족은 다이얼로그 대신 스낵바로 안내 (스펙 7.2).
    if (result.code == 'INSUFFICIENT_MILEAGE') {
      final balance = result.balance;
      _logPurchaseFailed(
        raffle,
        reason: 'insufficient_points',
        balance: balance,
        totalCost: totalCost,
      );
      _snack(balance != null
          ? '마일리지가 부족해요. (보유 ${_comma(balance)} M)'
          : '마일리지가 부족해요.');
      return;
    }
    _logPurchaseFailed(
      raffle,
      reason: result.code ?? 'unknown',
      totalCost: totalCost,
    );
    _snack(result.message ?? '응모하지 못했어요. 잠시 후 다시 시도해 주세요.');
  }

  /// 응모 실패. 성공 분기에서만 로깅하면 마일리지가 모자라 되돌아간 사용자가
  /// 통째로 보이지 않으므로, 사유별로 반드시 함께 남긴다.
  void _logPurchaseFailed(
    Raffle raffle, {
    required String reason,
    required int totalCost,
    int? balance,
  }) {
    final shortfall = balance != null ? totalCost - balance : null;
    final drawRound = drawRoundFromClosesAt(raffle.closesAt);
    AnalyticsLogger.logEvent(
      AnalyticsEvents.ticketPurchaseFailed,
      parameters: {
        AnalyticsEvents.paramRaffleId: raffle.id,
        if (drawRound != null) AnalyticsEvents.paramDrawRound: drawRound,
        AnalyticsEvents.paramFailReason: reason,
        AnalyticsEvents.paramPointsSpent: totalCost,
        if (balance != null) AnalyticsEvents.paramBalance: balance,
        if (shortfall != null && shortfall > 0) 'shortfall_points': shortfall,
      },
    );
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    await Future.wait([
      _load(),
      if (widget.onRefresh != null) widget.onRefresh!(),
    ]);
  }

  void _openMyEntries() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const MyRaffleEntriesScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildBody();
    if (widget.embedded) return ColoredBox(color: _bg, child: body);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          '마일리지 상점',
          style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: _ink,
          ),
        ),
        iconTheme: const IconThemeData(color: _ink),
        actions: [
          TextButton(
            onPressed: _openMyEntries,
            child: const Text(
              '내 응모',
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: _primary,
              ),
            ),
          ),
        ],
      ),
      body: ContentWidth(child: body),
    );
  }

  Widget _buildBody() {
    if (_isLoading && widget.header == null) {
      return const Center(child: CircularProgressIndicator(color: _primary));
    }
    return RefreshIndicator(
      color: _primary,
      backgroundColor: Colors.white,
      strokeWidth: 2,
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // 지갑 탭은 하단 글래스 탭바에 가리지 않게 여백을 더 둔다.
        padding: EdgeInsets.fromLTRB(18, 16, 18, widget.embedded ? 140 : 40),
        children: [
          if (widget.header != null) ...[
            widget.header!,
            const SizedBox(height: 16),
          ],
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(
                child: CircularProgressIndicator(color: _primary),
              ),
            )
          else ...[
            FadeSlideIn(delayMs: 0, child: _buildHero()),
            const SizedBox(height: 12),
            FadeSlideIn(delayMs: 30, child: _buildEarnGuide()),
            const SizedBox(height: 26),
            FadeSlideIn(
              delayMs: 60,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '식사권 응모',
                    style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: _ink,
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _line),
                    ),
                    child: const Text(
                      '매주 추첨',
                      style: TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _sub,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_raffles.isEmpty)
              _buildEmpty()
            else
              for (var i = 0; i < _raffles.length; i += 2)
                FadeSlideIn(
                  delayMs: 120 + (i ~/ 2) * 70,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _buildRaffleCard(_raffles[i])),
                          const SizedBox(width: 12),
                          Expanded(
                            child: i + 1 < _raffles.length
                                ? _buildRaffleCard(_raffles[i + 1])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            const SizedBox(height: 6),
            FadeSlideIn(delayMs: 240, child: _buildLinks()),
            if (widget.embedded) ...[
              const SizedBox(height: 12),
              FadeSlideIn(delayMs: 280, child: _buildMyEntriesButton()),
            ],
          ],
          if (widget.footer != null) ...[
            const SizedBox(height: 28),
            widget.footer!,
          ],
        ],
      ),
    );
  }

  Widget _buildMyEntriesButton() {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton.icon(
        onPressed: _openMyEntries,
        icon: const Icon(Icons.confirmation_num_rounded, size: 18),
        label: const Text('내 응모 현황'),
        style: OutlinedButton.styleFrom(
          foregroundColor: _primary,
          backgroundColor: Colors.white,
          side: const BorderSide(color: _line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
      ),
    );
  }

  Widget _buildHero() {
    final balance = _summary?.balance ?? 0;
    final monthEarned = _summary?.monthEarned ?? 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        color: _tint,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '보유 마일리지',
                      style: TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _sub,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      // 잔액이 0에서 차오르며 카운트업된다.
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey(balance),
                        tween: Tween(begin: 0, end: balance.toDouble()),
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        builder: (context, value, _) => Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: _comma(value.round()),
                                style: const TextStyle(
                                  fontFamily: 'Pretendard',
                                  fontSize: 36,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.2,
                                  color: _ink,
                                  height: 1,
                                ),
                              ),
                              const TextSpan(
                                text: ' M',
                                style: TextStyle(
                                  fontFamily: 'Pretendard',
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: _primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: 58,
                height: 58,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x1A312E81),
                      blurRadius: 14,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: const Text(
                  'M',
                  style: TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: _primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 17,
                  height: 17,
                  decoration: const BoxDecoration(
                    color: _primary,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    'M',
                    style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  '이번 달 +${_comma(monthEarned)} M · 전 매장 공통',
                  style: const TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: _sub,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    final next = _nextOpensAt;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.confirmation_num_outlined, size: 44, color: _faint),
          const SizedBox(height: 12),
          // 열린 응모가 없어도 다음 시작 시각을 알면 막다른 화면 대신 그걸 보여준다.
          Text(
            next != null
                ? '다음 응모 ${formatRaffleOpenTime(next)} 시작'
                : '진행 중인 응모가 없어요.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _sub,
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 4),
            const Text(
              '마일리지를 미리 모아 두세요',
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: _faint,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// "쌓는 법" 3줄. 값은 서버 정책(/api/config/policy/)을 따른다.
  Widget _buildEarnGuide() {
    final rows = [
      (
        title: '매장 QR 찍기',
        sub: '하루 ${AppConfigService.mileageQrVisitDailyLimit}회까지',
        points: AppConfigService.mileageQrVisitPoints,
      ),
      (
        title: '스탬프 적립',
        sub: '스탬프 1개마다',
        points: AppConfigService.mileageStampVisitPoints,
      ),
      (
        title: '쿠폰 사용',
        sub: '제휴 매장 쿠폰',
        points: AppConfigService.mileageCouponUsePoints,
      ),
    ];
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _toggleEarnGuide,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  const Icon(Icons.savings_outlined, size: 18, color: _primary),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      '마일리지 쌓는 법',
                      style: TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                  ),
                  Text(
                    _earnGuideCollapsed ? '펼치기' : '접기',
                    style: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _faint,
                    ),
                  ),
                  AnimatedRotation(
                    turns: _earnGuideCollapsed ? 0 : 0.5,
                    duration: const Duration(milliseconds: 200),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        size: 20, color: _faint),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _earnGuideCollapsed
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        for (var i = 0; i < rows.length; i++) ...[
                          const Divider(
                              height: 1, thickness: 1, color: Color(0xFFF1F2F7)),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        rows[i].title,
                                        style: const TextStyle(
                                          fontFamily: 'Pretendard',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: _ink,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        rows[i].sub,
                                        style: const TextStyle(
                                          fontFamily: 'Pretendard',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: _sub,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  '+${_comma(rows[i].points)}M',
                                  style: const TextStyle(
                                    fontFamily: 'Pretendard',
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: _primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }


  /// 티켓형 응모 카드. 가운데 절취선(점선 + 좌우 노치)으로 쿠폰 느낌을 준다.
  Widget _buildRaffleCard(Raffle raffle) {
    final dday = _dday(raffle.closesAt);
    final isSoon = dday != null && dday <= 1;
    final isSubmitting = _submittingId == raffle.id;
    final quantity = _quantityFor(raffle);

    return TicketShell(
      borderRadius: 20,
      notchRadius: 8,
      notchAnchorKey: _notchKeys.putIfAbsent(raffle.id, GlobalKey.new),
      shadows: const [
        BoxShadow(
          color: Color(0x0A191F28),
          blurRadius: 2,
          offset: Offset(0, 1),
        ),
        BoxShadow(
          color: Color(0x0F191F28),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _tint,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          raffle.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: _primary,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                    if (dday != null) ...[
                      const Spacer(),
                      Text(
                        dday <= 0 ? '오늘 마감' : 'D-$dday',
                        style: TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isSoon ? const Color(0xFFE11D48) : _faint,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 11),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _comma(raffle.prizeAmount),
                          style: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.4,
                            color: _ink,
                            height: 1.1,
                          ),
                        ),
                        const TextSpan(
                          text: '원',
                          style: TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: _ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 13, color: _primary),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        raffle.allStores || raffle.restaurantName.isEmpty
                            ? '전 매장 공통'
                            : raffle.restaurantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: _sub,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TicketPerforation(
            key: _notchKeys[raffle.id],
            dashColor: _line,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 12, 15, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_comma(raffle.costMileage)} M / 장',
                        maxLines: 1,
                        style: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: _primary,
                        ),
                      ),
                    ),
                    Text(
                      '${_comma(raffle.entriesCount)}명',
                      maxLines: 1,
                      style: const TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _faint,
                      ),
                    ),
                  ],
                ),
                if (raffle.myTickets > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '내 응모 ${_comma(raffle.myTickets)}장',
                    maxLines: 1,
                    style: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _sub,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _buildQuantityStepper(raffle, quantity, isSubmitting),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    onPressed: isSubmitting ? null : () => _enter(raffle),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: _tint,
                      disabledForegroundColor: _primary,
                      elevation: 0,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: animation,
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              key: ValueKey('loading'),
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              '${_comma(quantity)}장 응모하기',
                              key: const ValueKey('idle'),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 응모 수량 선택 스테퍼. 백엔드는 quantity로 한 번에 여러 장 응모를 지원한다.
  Widget _buildQuantityStepper(Raffle raffle, int quantity, bool isSubmitting) {
    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          _quantityButton(
            icon: Icons.remove_rounded,
            onTap: isSubmitting || quantity <= 1
                ? null
                : () => _changeQuantity(raffle, -1),
          ),
          Expanded(
            child: Center(
              child: Text(
                '$quantity장',
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
            ),
          ),
          _quantityButton(
            icon: Icons.add_rounded,
            onTap: isSubmitting || quantity >= _maxQuantityPerPurchase
                ? null
                : () => _changeQuantity(raffle, 1),
          ),
        ],
      ),
    );
  }

  Widget _quantityButton({required IconData icon, VoidCallback? onTap}) {
    return SizedBox(
      width: 36,
      height: 36,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Icon(
          icon,
          size: 16,
          color: onTap == null ? _faint : _ink,
        ),
      ),
    );
  }

  Widget _buildLinks() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _buildLinkRow(
            icon: Icons.emoji_events_rounded,
            title: '당첨자 발표',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const RaffleWinnersScreen()),
            ),
          ),
          const Divider(height: 1, thickness: 1, indent: 58, color: _line),
          _buildLinkRow(
            icon: Icons.description_rounded,
            title: '응모 유의사항',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                settings: const RouteSettings(name: ScreenIds.raffleTerms),
                builder: (_) => const RaffleTermsScreen()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLinkRow({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15, 12, 15),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: _tint,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 16, color: _primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: _ink,
                ),
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20, color: _faint),
          ],
        ),
      ),
    );
  }
}

/// 진입 시 아래에서 살짝 올라오며 나타난다. 목록에 지연을 주면 순차 등장이 된다.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delayMs = 0});

  final Widget child;
  final int delayMs;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved =
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.06), end: Offset.zero)
            .animate(curved),
        child: widget.child,
      ),
    );
  }
}

/// 티켓 절취선의 점선. 좌우 노치는 [TicketShell]이 카드 모양에서 파낸다.
class TicketPerforation extends StatelessWidget {
  const TicketPerforation({super.key, required this.dashColor});

  final Color dashColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 16,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final count = (constraints.maxWidth / 7).floor().clamp(1, 40);
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(
                  count,
                  (_) => Container(width: 3, height: 1, color: dashColor),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

String _comma(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// "10월 6일(월) 11시". 분이 있으면 "11시 30분".
String formatRaffleOpenTime(DateTime t) {
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  final time = t.minute == 0 ? '${t.hour}시' : '${t.hour}시 ${t.minute}분';
  return '${t.month}월 ${t.day}일(${weekdays[t.weekday - 1]}) $time';
}
