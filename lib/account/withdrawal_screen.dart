import 'dart:async';
import 'dart:convert';

import 'package:app_settings/app_settings.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../errors/app_error.dart';
import '../errors/error_views.dart';
import '../errors/support.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/coupon_service.dart';
import '../services/favorites_service.dart';
import '../services/mileage_service.dart';
import '../services/user_service.dart';
import '../utils/analytics_logger.dart';
import 'rejoin.dart';
import 'social_sign_in.dart';
import 'withdrawal_done_screen.dart';

/// 떠나는 이유. 화면 문구가 바뀌어도 집계가 이어지게 [code] 로만 남긴다.
enum WithdrawalReason {
  fewBenefits('few_benefits', '혜택이 적어요'),
  fewStores('few_stores', '우리 학교 매장이 적어요'),
  rarelyUse('rarely_use', '자주 안 써요'),
  tooManyPushes('too_many_pushes', '알림이 많아요'),
  otherApp('other_app', '다른 앱을 써요'),
  etc('etc', '기타');

  const WithdrawalReason(this.code, this.label);
  final String code;
  final String label;
}

/// 회원 탈퇴 한 화면(전체 목업 1213 Rev.5) — 사라지는 것 · 이유(선택) · 동의 체크 1개.
///
/// 잃는 것의 숫자는 못 불러와도 탈퇴를 막지 않는다. 탈퇴는 이용자의 권리라 조회 실패가 문턱이 되면 안 된다.
class WithdrawalScreen extends StatefulWidget {
  const WithdrawalScreen({super.key, this.ownerStoreNames = const []});

  /// 사장님 계정이면 붙어 있는 매장 이름. 비어 있으면 안내를 띄우지 않는다.
  final List<String> ownerStoreNames;

  @override
  State<WithdrawalScreen> createState() => _WithdrawalScreenState();
}

class _WithdrawalScreenState extends State<WithdrawalScreen> {
  static const _ink = Color(0xFF191F28);
  static const _sub = Color(0xFF6B7280);
  static const _hint = Color(0xFF8B95A1);
  static const _body = Color(0xFF4E5968);
  static const _primary = Color(0xFF4F46E5);
  static const _red = Color(0xFFE11D48);

  int? _coupons;
  int? _stamps;
  int? _stampStores;
  int? _favorites;
  int? _mileage;
  int? _openEntries;
  String? _inviteCode;

  /// 무엇으로 로그인했는지. 모르면 두 이름을 다 적는다.
  SocialProvider? _provider;

  /// 지금 탈퇴하면 재가입이 제한되는지와, 다시 가입할 수 있는 날.
  RejoinLimit _rejoin = RejoinLimit.loading;
  String? _rejoinDay;

  /// 쓴 기록을 남기는지. 모르면 null.
  bool? _keepsRecords;

  /// 휴대폰 설정에서 우주라이크 알림을 이미 껐는가.
  bool _pushOff = false;
  WithdrawalReason? _reason;
  bool _agreed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AnalyticsLogger.logScreen(ScreenIds.myWithdrawal);
    unawaited(_loadCoupons());
    unawaited(_loadStamps());
    unawaited(_loadFavorites());
    unawaited(_loadMileage());
    unawaited(_loadEntries());
    unawaited(_loadInviteCode());
    unawaited(_loadProvider());
    unawaited(_loadPushOff());
    unawaited(_loadRejoin());
  }

  Future<void> _loadRejoin() async {
    final profile = await UserService.fetchCurrentUserProfile();
    final (limit, day) = readRejoinLimit(profile);
    if (!mounted) return;
    setState(() {
      _rejoin = limit;
      _rejoinDay = day;
      _keepsRecords = readKeepsUsedRecords(profile);
    });
  }

  Future<void> _loadFavorites() async {
    try {
      final ids = await FavoritesService.fetchRemoteIds();
      if (mounted) setState(() => _favorites = ids.length);
    } catch (_) {}
  }

  Future<void> _loadMileage() async {
    final wallet = await MileageService.fetchWalletOverview();
    if (wallet == null || !mounted) return;
    setState(() => _mileage = wallet.mileage.balance);
  }

  /// 추첨을 기다리는 응모만 센다. 추첨이 끝난 응모는 이용자가 잃는 것이 아니다.
  Future<void> _loadEntries() async {
    try {
      final response = await ApiClient.get('/api/raffles/my/');
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final raw = decoded is Map ? decoded['results'] : decoded;
      if (raw is! List || !mounted) return;
      final waiting = raw
          .whereType<Map>()
          .map((e) => MyRaffleEntry.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.status == 'OPEN' || e.status == 'CLOSED');
      setState(() => _openEntries = waiting.length);
    } catch (_) {}
  }

  Future<void> _loadInviteCode() async {
    try {
      final code = readInviteCode(await CouponService.fetchInviteCode());
      if (mounted) setState(() => _inviteCode = code);
    } catch (_) {}
  }

  Future<void> _loadProvider() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _provider = switch (prefs) {
          _ when (prefs.getString('user_kakao_id') ?? '').isNotEmpty =>
            SocialProvider.kakao,
          _ when (prefs.getString('user_apple_id') ?? '').isNotEmpty =>
            SocialProvider.apple,
          _ => null,
        });
  }

  Future<void> _loadPushOff() async {
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      if (!mounted) return;
      setState(() => _pushOff =
          settings.authorizationStatus == AuthorizationStatus.denied);
    } catch (_) {
      // 모르면 끄는 길을 보여 준다
    }
  }

  Future<void> _openPushSettings() async {
    try {
      await AppSettings.openAppSettings(
          type: AppSettingsType.notification, asAnotherTask: true);
    } catch (_) {
      if (!mounted) return;
      showErrorSnack(context, const AppError(AppErrorKind.external),
          screen: ScreenIds.myWithdrawal,
          text: '알림 설정을 열지 못했어요. 기기 설정에서 알림을 꺼 주세요');
      return;
    }
    // 설정에서 끄고 돌아왔을 수 있다.
    await _loadPushOff();
  }

  Future<void> _loadCoupons() async {
    try {
      final coupons =
          await CouponService.fetchMyCoupons(status: CouponStatus.issued);
      if (mounted) setState(() => _coupons = coupons.length);
    } catch (_) {
      // 숫자 없이 「모두」로 보여 준다
    }
  }

  Future<void> _loadStamps() async {
    try {
      final all = await CouponService.fetchAllStampStatuses();
      final counts =
          all.statuses.values.map((s) => s.current).where((n) => n > 0);
      if (!mounted) return;
      setState(() {
        _stamps = counts.fold<int>(0, (sum, n) => sum + n);
        _stampStores = counts.length;
      });
    } catch (_) {}
  }

  Future<void> _withdraw() async {
    if (!_agreed || _busy) return;
    setState(() => _busy = true);
    try {
      final result = await UserService.deleteMyAccount();
      AnalyticsLogger.logEvent(
        AnalyticsEvents.accountWithdraw,
        parameters: {
          AnalyticsEvents.paramWithdrawReason: _reason?.code ?? 'none',
        },
      );
      await _signOut();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: ScreenIds.myWithdrawalDone),
          builder: (_) => WithdrawalDoneScreen(
            rejoinDate: result['rejoin_date']?.toString(),
            unlinkFailed: unlinkFailed(result['unlinked']),
          ),
        ),
        (_) => false,
      );
    } on ApiAuthException catch (e) {
      await _signOut();
      if (mounted) _goLogin(e.message);
    } on ApiHttpException catch (e) {
      if (e.statusCode == 401) {
        await _signOut();
        if (mounted) _goLogin('세션이 만료되었어요. 다시 로그인해 주세요.');
        return;
      }
      _failed(e);
    } catch (e) {
      _failed(e);
    }
  }

  Future<void> _signOut() async {
    try {
      await AuthService.logout();
    } catch (_) {}
  }

  void _failed(Object error) {
    if (!mounted) return;
    setState(() => _busy = false);
    showErrorSnack(context, error,
        screen: ScreenIds.myWithdrawal, subject: '탈퇴하지 못했어요');
  }

  void _goLogin(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          title: const Text('회원 탈퇴',
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            const Text('탈퇴하면 아래 혜택이\n모두 사라져요',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    height: 1.38,
                    color: _ink)),
            const SizedBox(height: 8),
            const Text('다시 가입해도 되돌릴 수 없어요.',
                style: TextStyle(fontSize: 13.5, height: 1.55, color: _sub)),
            const SizedBox(height: 18),
            _buildLosses(),
            _buildInfo(),
            if (widget.ownerStoreNames.isNotEmpty) _buildOwnerNotice(),
            const SizedBox(height: 26),
            const Text.rich(TextSpan(
                text: '떠나는 이유',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: _ink),
                children: [
                  TextSpan(
                      text: '  선택 · 건너뛰어도 돼요',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _hint)),
                ])),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in WithdrawalReason.values) _buildChip(r)
              ],
            ),
            if (_reason == WithdrawalReason.tooManyPushes) _buildPushHint(),
            const SizedBox(height: 22),
            const Divider(height: 1, color: Color(0xFFF2F3F6)),
            _buildAgreement(),
          ],
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    _agreed
                        ? '누르면 바로 탈퇴돼요. 확인 창은 더 없어요.'
                        : '위 내용에 동의하면 탈퇴할 수 있어요.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: _sub)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _agreed && !_busy ? _withdraw : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: _red,
                      disabledBackgroundColor: const Color(0xFFFBC4D0),
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 16,
                          fontWeight: FontWeight.w700),
                    ),
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2.5, color: Colors.white),
                          )
                        : const Text('탈퇴하기'),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: _sub,
                    minimumSize: const Size.fromHeight(44),
                    textStyle: const TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 15,
                        fontWeight: FontWeight.w600),
                  ),
                  child: const Text('더 써 볼게요'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLosses() {
    final rows = [
      (
        Icons.confirmation_number_outlined,
        '쓸 수 있는 쿠폰',
        _coupons == null ? '모두' : '$_coupons장'
      ),
      (
        Icons.workspace_premium_outlined,
        '모은 스탬프',
        _stamps == null ? '모두' : '$_stamps개 · $_stampStores곳'
      ),
      (
        Icons.favorite_border_rounded,
        '찜한 식당',
        _favorites == null ? '모두' : '$_favorites곳'
      ),
      (
        Icons.toll_outlined,
        '마일리지 · 추첨 기다리는 응모',
        _mileage == null || _openEntries == null
            ? '모두'
            : '${_comma(_mileage!)}M · $_openEntries건'
      ),
      (Icons.card_giftcard_rounded, '내 초대 코드', _inviteCode ?? '삭제'),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final (i, (icon, label, value)) in rows.indexed)
            Container(
              constraints: const BoxConstraints(minHeight: 44),
              decoration: i == rows.length - 1
                  ? null
                  : const BoxDecoration(
                      border:
                          Border(bottom: BorderSide(color: Color(0xFFEEF0F4)))),
              child: Row(
                children: [
                  Icon(icon, size: 20, color: const Color(0xFF9CA3AF)),
                  const SizedBox(width: 10),
                  Expanded(
                    // 좁은 화면에서 긴 이름이 「응/모」로 잘려 넘어가지 않게 줄여 그린다.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(label,
                          style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                              color: _body)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _ink)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String _comma(int n) =>
      '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

  Widget _buildInfo() {
    const title = TextStyle(
        fontSize: 13.5, fontWeight: FontWeight.w800, height: 1.5, color: _ink);
    const text = TextStyle(fontSize: 13, height: 1.5, color: _body);
    final via = _provider?.label ?? '카카오 · Apple';
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE5E7EB)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_rejoin == RejoinLimit.on) ...[
            const Text('$kRejoinDays일 동안 다시 가입할 수 없어요', style: title),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: '$_rejoinDay부터',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: _ink)),
                const TextSpan(
                    text: ' 가입할 수 있어요.\n쿠폰을 되풀이해 받는 걸 막기 위해서예요.\n'
                        '그동안 로그인 식별값만 암호화해 보관하고, $kRejoinDays일 뒤 지워요.'),
              ]),
              style: text,
            ),
            const SizedBox(height: 12),
          ] else if (_rejoin == RejoinLimit.unknown) ...[
            const Text('$kRejoinDays일 동안 다시 가입하지 못할 수 있어요', style: title),
            const SizedBox(height: 2),
            const Text('제한이 있으면 탈퇴한 뒤에\n다시 가입할 수 있는 날을 알려 드려요.',
                style: text),
            const SizedBox(height: 12),
          ],
          Text('$via 연결도 함께 끊어요', style: title),
          const SizedBox(height: 2),
          const Text('자동으로 끊지 못하면 탈퇴 뒤에\n직접 끊는 방법을 알려 드려요.', style: text),
          // 불러오는 동안은 말하지 않는다. 문구가 바뀌어 보이지 않게.
          if (_rejoin != RejoinLimit.loading) ...[
            const SizedBox(height: 12),
            Text(
                switch (_keepsRecords) {
                  true => '이미 쓴 기록은 내 계정과 연결을 끊어요',
                  false => '이미 쓴 기록도 함께 지워요',
                  null => '이미 쓴 기록에는 회원 번호가 남지 않아요',
                },
                style: title),
            const SizedBox(height: 2),
            Text(
                switch (_keepsRecords) {
                  true =>
                    '쿠폰 · 스탬프 · 마일리지를 쓴 기록은 회원 번호를 지우고 「탈퇴한 사용자」로 남겨요.',
                  false => '쿠폰 · 스탬프 · 마일리지를 쓴 기록까지 지워요.',
                  null =>
                    '쿠폰 · 스탬프 · 마일리지를 쓴 기록은 지우거나, 회원 번호를 지우고 「탈퇴한 사용자」로 남겨요.',
                },
                style: text),
          ],
        ],
      ),
    );
  }

  /// 「알림이 많아요」를 고른 사람에게만 — 탈퇴 말고 알림만 끄는 길.
  Widget _buildPushHint() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: EdgeInsets.fromLTRB(16, 14, 16, _pushOff ? 14 : 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_pushOff ? '우주라이크 알림은 이미 꺼져 있어요' : '알림만 끌 수도 있어요',
              style: const TextStyle(
                  fontSize: 13.5, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 3),
          Text(
              _pushOff
                  ? '탈퇴하지 않아도 쿠폰 · 이벤트 알림이 오지 않아요.'
                  : '휴대폰 설정에서 우주라이크 알림을 끄면 쿠폰 · 이벤트 알림이 오지 않아요.',
              style: const TextStyle(fontSize: 13, height: 1.5, color: _body)),
          if (!_pushOff)
            TextButton(
              onPressed: _busy ? null : _openPushSettings,
              style: TextButton.styleFrom(
                foregroundColor: _primary,
                padding: EdgeInsets.zero,
                textStyle: const TextStyle(
                    fontFamily: 'Pretendard',
                    fontSize: 13,
                    fontWeight: FontWeight.w800),
              ),
              child: const Text('알림 설정 열기 ›'),
            ),
        ],
      ),
    );
  }

  Widget _buildOwnerNotice() {
    final names = widget.ownerStoreNames;
    final who = names.length == 1
        ? names.first
        : '${names.first} 외 ${names.length - 1}곳';
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        border: Border.all(color: const Color(0xFFFED7AA)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$who 파트너 계정이에요',
              style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF9A3412))),
          const SizedBox(height: 2),
          const Text(
            '탈퇴하면 이 매장의 파트너 모드 권한이 사라져요. 매장을 계속 운영하신다면 먼저 담당자에게 계정을 바꿔 달라고 말씀해 주세요.',
            style: TextStyle(
                fontSize: 13.5, height: 1.55, color: Color(0xFF9A3412)),
          ),
          TextButton(
            onPressed: () => openKakaoInquiry(context),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFC2410C),
              padding: EdgeInsets.zero,
              textStyle: const TextStyle(
                  fontFamily: 'Pretendard',
                  fontSize: 13,
                  fontWeight: FontWeight.w800),
            ),
            child: const Text('담당자에게 문의 ›'),
          ),
        ],
      ),
    );
  }

  Widget _buildChip(WithdrawalReason reason) {
    final on = _reason == reason;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap:
            _busy ? null : () => setState(() => _reason = on ? null : reason),
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFEEF0FF) : Colors.white,
            border: Border.all(color: on ? _primary : const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(reason.label,
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                    color: on ? const Color(0xFF312E81) : _body)),
          ),
        ),
      ),
    );
  }

  Widget _buildAgreement() {
    return Semantics(
      checked: _agreed,
      child: InkWell(
        onTap: _busy ? null : () => setState(() => _agreed = !_agreed),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(
            children: [
              Icon(
                _agreed
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: _agreed ? _primary : const Color(0xFFC5CAD3),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('위 내용을 확인했고, 탈퇴에 동의해요',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
