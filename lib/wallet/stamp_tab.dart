import 'package:new1/widgets/category_strip.dart';
import 'package:flutter/material.dart';
import 'package:new1/coupon/visit_feedback_sheet.dart';

import 'package:new1/config/analytics_events.dart';
import 'package:new1/coupon/stamp_add_dialog.dart';
import 'package:new1/services/affiliate_service.dart';
import 'package:new1/services/api_client.dart';
import 'package:new1/services/app_config_service.dart';
import 'package:new1/services/coupon_service.dart';
import 'package:new1/services/demo_wallet.dart';
import 'package:new1/services/master_content.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/errors/error_views.dart';
import 'package:new1/config/screen_ids.dart';

/// 지갑 스탬프 탭: 매장별 스탬프 현황 카드 목록.
/// /api/coupons/stamps/my/all/ 결과를 제휴 식당 목록과 restaurant_id로 매칭한다.
class StampTab extends StatefulWidget {
  const StampTab({super.key, this.onGoToAffiliate});

  /// 빈 상태에서 "제휴 식당 보러 가기" 탭 이동 콜백
  final VoidCallback? onGoToAffiliate;

  @override
  State<StampTab> createState() => _StampTabState();
}

class _StampEntry {
  const _StampEntry({
    required this.restaurantId,
    required this.status,
    this.restaurant,
  });

  final int restaurantId;
  final StampStatus status;
  final AffiliateRestaurantSummary? restaurant;
}

class _StampTabState extends State<StampTab> {
  String _selectedCategory = 'ALL';
  bool _isLoading = true;
  bool _requiresLogin = false;
  Object? _error;
  List<_StampEntry> _entries = const [];
  int? _defaultTarget;
  bool _stampFlowOpen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _requiresLogin = false;
      _error = null;
    });

    try {
      final results = await Future.wait([
        CouponService.fetchAllStampStatuses(),
        AffiliateService.fetchRestaurants(),
      ]).timeout(const Duration(seconds: 10));
      if (!mounted) return;

      final collection = results[0] as StampStatusCollection;
      final restaurants = results[1] as List<AffiliateRestaurantSummary>;
      final byId = {for (final r in restaurants) r.id: r};

      final entries = collection.statuses.entries
          // 스탬프를 1개라도 적립한 매장만 보여준다.
          // (서버는 0개 매장도 함께 내려주므로 여기서 걸러야 목록이 비지 않는다)
          .where((e) => e.value.current > 0)
          .map((e) => _StampEntry(
                restaurantId: e.key,
                status: e.value,
                restaurant: byId[e.key],
              ))
          .toList()
        // 진행도가 높은 매장을 위로
        ..sort((a, b) => b.status.current.compareTo(a.status.current));

      setState(() {
        _entries = entries;
        _defaultTarget = collection.defaultTarget;
        _isLoading = false;
      });
    } on ApiAuthException {
      if (!mounted) return;
      setState(() {
        _requiresLogin = true;
        _isLoading = false;
        _entries = const [];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _isLoading = false;
        _entries = const [];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return RefreshIndicator(
      color: const Color(0xFF6366F1),
      backgroundColor: Colors.white,
      strokeWidth: 2,
      onRefresh: _load,
      child: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_requiresLogin) {
      return _buildMessage(
        icon: Icons.lock_outline,
        message: '로그인하면 적립한 스탬프를 확인할 수 있어요.',
        buttonLabel: '카카오로 로그인',
        onPressed: () async {
          final result = await Navigator.of(context).pushNamed(
            '/login',
            arguments: const {'redirect': 'wallet_stamp'},
          );
          if (result != null) await _load();
        },
      );
    }

    final error = _error;
    if (error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 140),
        children: [
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.5,
            child: ErrorScreen(
              screen: ScreenIds.walletStamp,
              error: error,
              reassure: '모은 스탬프는 그대로 있어요.',
              onRetry: _load,
            ),
          ),
        ],
      );
    }

    if (_entries.isEmpty) {
      return _buildMessage(
        icon: Icons.local_cafe_outlined,
        message: '아직 적립한 스탬프가 없어요.\n제휴 식당에서 방문 스탬프를 모아보세요.',
        buttonLabel: widget.onGoToAffiliate != null ? '제휴 식당 보러 가기' : null,
        onPressed: widget.onGoToAffiliate,
      );
    }

    // 쿠폰 탭과 같은 카테고리 줄. 선택하면 해당 분류 매장만 남긴다.
    final visible = _selectedCategory == 'ALL'
        ? _entries
        : _entries
            .where((e) =>
                normalizeCategoryKey(e.restaurant?.category ?? '') ==
                _selectedCategory)
            .toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(left: 16, right: 16, top: 12, bottom: 140),
      children: [
        CategoryStrip(
          selected: _selectedCategory,
          onSelect: (key) => setState(() => _selectedCategory = key),
        ),
        const SizedBox(height: 12),
        if (visible.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 56),
            child: Center(
              child: Text(
                '${MasterContent.labelOf(_selectedCategory)} 스탬프가 아직 없어요',
                style: const TextStyle(
                  fontSize: 14,
                  fontFamily: 'Pretendard',
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF8B95A1),
                ),
              ),
            ),
          )
        else
          for (final entry in visible) _buildStampCard(entry),
      ],
    );
  }

  Widget _buildMessage({
    required IconData icon,
    required String message,
    String? buttonLabel,
    VoidCallback? onPressed,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 140),
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.4,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 48, color: const Color(0xFF312E81)),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontFamily: 'Pretendard',
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF39393E),
                    ),
                  ),
                ),
                if (buttonLabel != null) ...[
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: onPressed,
                    child: Text(buttonLabel),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 매장별 스탬프 티켓. 식당 상세와 같은 도장 에셋·절취선 구성을 쓴다.
  Widget _buildStampCard(_StampEntry entry) {
    final status = entry.status;
    // 칸 수·리워드 위치·남은 개수는 모두 서버 응답(target + rewards)에서 파생시킨다.
    final board = status.boardLength > 0
        ? status.boardLength
        : (_defaultTarget ?? AppConfigService.stampDefaultCycleTarget);
    final current = status.current.clamp(0, board);
    final name = entry.restaurant?.name ?? '매장 ${entry.restaurantId}';
    final category = entry.restaurant?.category ?? '';
    final nextReward = status.nextReward;
    final remaining = status.remainingToNextReward;
    // 보상이 하나도 등록되지 않은 매장은 "준비 중"으로 보여준다 (시안 12).
    final noReward =
        status.thresholdRewards.isEmpty && status.visitRewards.isEmpty;
    // 진행 막대는 "가장 가까운 보상"까지 기준. 최대 보상 기준이면 막대가 늘 짧아 보인다.
    final step = nextReward?.stamps ?? nextReward?.minVisit ?? board;
    final fraction = step <= 0 ? 0.0 : (current / step).clamp(0.0, 1.0);
    final ready = !noReward && (nextReward == null || remaining <= 0);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D191F28),
            blurRadius: 2,
            offset: Offset(0, 1),
          ),
          BoxShadow(
            color: Color(0x14191F28),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: Color(0xFF191F28),
                        ),
                      ),
                      if (category.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          category,
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'Pretendard',
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF8B95A1),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$current',
                        style: const TextStyle(
                          fontSize: 28,
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                          color: Color(0xFF4F46E5),
                        ),
                      ),
                      TextSpan(
                        text: ' / $board',
                        style: const TextStyle(
                          fontSize: 16,
                          fontFamily: 'Pretendard',
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF191F28),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (noReward)
              _buildNextRewardBox(
                label: '준비 중',
                text: '사장님이 보상을 준비하고 있어요',
                muted: true,
              )
            else ...[
              _buildNextRewardBox(
                label: ready ? '보상 도착' : '다음 보상',
                text: ready
                    ? '리워드를 받을 수 있어요'
                    : '$remaining개 더 모으면 ${stampRewardBenefitText(nextReward!)}',
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ready ? 1.0 : fraction,
                  minHeight: 8,
                  backgroundColor: const Color(0xFFEEEDFC),
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF4F46E5)),
                ),
              ),
            ],
            const SizedBox(height: 14),
            _buildAddStampButton(entry),
          ],
        ),
      ),
    );
  }

  /// "다음 보상 · 1개 더 모으면 에이드 1잔" 박스.
  Widget _buildNextRewardBox({
    required String label,
    required String text,
    bool muted = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: muted ? const Color(0xFFF4F5F8) : const Color(0xFFEEEDFC),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'Pretendard',
              fontWeight: FontWeight.w800,
              color: muted ? const Color(0xFF8B95A1) : const Color(0xFF4F46E5),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontFamily: 'Pretendard',
                fontWeight: FontWeight.w700,
                color:
                    muted ? const Color(0xFF8B95A1) : const Color(0xFF191F28),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 카드에서 바로 스탬프를 적립한다.
  /// PIN 입력·적립 처리는 식당 상세 시트의 기존 플로우를 그대로 재사용한다.
  Widget _buildAddStampButton(_StampEntry entry) {
    final restaurant = entry.restaurant;
    return SizedBox(
      width: double.infinity,
      height: 44,
      child: ElevatedButton.icon(
        // 제휴 식당 목록에 없는 매장은 상세 시트를 열 수 없으므로 비활성화한다.
        onPressed: restaurant == null || _stampFlowOpen
            ? null
            : () => _openStampAdd(entry),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF4F46E5),
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE5E7EB),
          disabledForegroundColor: const Color(0xFF9CA3AF),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
        icon: const Icon(Icons.add_circle_outline, size: 18),
        label: const Text('적립하기'),
      ),
    );
  }

  /// 매장 상세를 열지 않고, 기존 스탬프 적립 창에서 바로 적립한다.
  Future<void> _openStampAdd(_StampEntry entry) async {
    final restaurant = entry.restaurant;
    if (restaurant == null || _stampFlowOpen) return;
    setState(() => _stampFlowOpen = true);
    try {
      await _addStampFromDialog(entry, restaurant);
    } finally {
      if (mounted) setState(() => _stampFlowOpen = false);
    }
  }

  Future<void> _addStampFromDialog(
    _StampEntry entry,
    AffiliateRestaurantSummary restaurant,
  ) async {
    final request = kDemoWallet
        ? const StampAddRequest(pin: 'demo', count: 1)
        : await showStampAddDialog(context, restaurantName: restaurant.name);
    if (request == null || !mounted) return;

    final addResult = await CouponService.addStamp(
      restaurantId: entry.restaurantId,
      pin: request.pin,
      count: request.count,
    );
    if (!mounted) return;

    if (!addResult.isSuccess) {
      final failureMessage = addResult.errorMessage ?? '요청이 실패했어요.';
      AnalyticsLogger.logEvent(
        AnalyticsEvents.stampAddFailed,
        parameters: {
          AnalyticsEvents.paramRestaurantId: restaurant.id,
          AnalyticsEvents.paramRestaurantName: restaurant.name,
          AnalyticsEvents.paramFailReason: addResult.errorCode ??
              (addResult.statusCode == 429
                  ? 'daily_limit'
                  : 'http_${addResult.statusCode ?? 0}'),
          AnalyticsEvents.paramCount: request.count,
        },
      );
      if (addResult.resultUnknown) {
        // 적립됐는지 모른다 — 목록을 새로 불러오고, 다시 시도(새 요청)는 권하지 않는다.
        await _load();
        if (!mounted) return;
        await showStampResultUnknownDialog(context, failureMessage);
      } else if (addResult.statusCode == 429 ||
          addResult.errorCode == 'stamp_daily_limit_reached') {
        await showStampDailyLimitDialog(context, failureMessage);
      } else {
        final retry = await showStampAddFailedDialog(context, failureMessage);
        if (retry == true && mounted) {
          _stampFlowOpen = false;
          await _openStampAdd(entry);
        }
      }
      return;
    }

    final result = addResult.result!;
    AnalyticsLogger.logEvent(
      AnalyticsEvents.stampIssued,
      parameters: {
        AnalyticsEvents.paramRestaurantId: restaurant.id,
        AnalyticsEvents.paramRestaurantName: restaurant.name,
        AnalyticsEvents.paramStampCountAfter: result.status.current,
        AnalyticsEvents.paramStampAddedCount:
            result.added > 0 ? result.added : request.count,
      },
    );
    StampStatus status;
    try {
      status = await CouponService.fetchStampStatus(
        restaurantId: entry.restaurantId,
      );
    } catch (_) {
      status = StampStatus(
        current: result.status.current,
        target: result.status.target,
        rewardCoupons: result.status.rewardCoupons,
        rewards: entry.status.rewards,
        notes: entry.status.notes,
      );
    }
    if (!mounted) return;
    final currentAfter = status.current;
    final total =
        status.boardLength > 0 ? status.boardLength : result.status.target;
    final nextReward = status.nextReward;
    await showStampStampedDialog(
      context,
      added: result.added > 0 ? result.added : request.count,
      current: currentAfter,
      total: total,
      remaining: status.remainingToNextReward,
      cycleReset: status.boardLength > 0 && currentAfter < result.status.current,
      nextRewardText:
          nextReward != null ? stampRewardBenefitText(nextReward) : null,
    );
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    await maybeAskVisitFeedback(
      context,
      restaurantId: entry.restaurantId,
      restaurantName: restaurant.name,
      trigger: 'stamp',
    );
  }
}
