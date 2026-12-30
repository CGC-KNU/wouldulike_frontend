import 'dart:async';
import 'dart:math' as math;

import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:new1/config/analytics_events.dart';
import 'package:new1/utils/analytics_logger.dart';
import 'package:new1/profile_setup_screen.dart';
import 'package:new1/favorite_restaurants_screen.dart';
import 'package:new1/benefit_hub/benefit_hub_source.dart';
import 'package:new1/benefit_hub/benefit_saves.dart';
import 'package:new1/benefit_hub/saved_benefits_screen.dart';

import 'account/withdrawal_screen.dart';
import 'consent/consent_settings.dart';
import 'services/auth_service.dart';
import 'services/coupon_service.dart';
import 'services/deep_link_service.dart';
import 'services/kakao_share_service.dart';
import 'services/user_service.dart';
import 'widgets/referral_code_sheet.dart';
import 'partner/partner_access_controller.dart';
import 'partner/partner_login_screen.dart';
import 'package:new1/config/screen_ids.dart';
import 'errors/support.dart';
import 'errors/app_error.dart';
import 'errors/error_views.dart';

const TextStyle _kSectionTitleStyle = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w800,
  letterSpacing: -0.3,
  color: Color(0xFF191F28),
);

const TextStyle _kItemTitleStyle = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w500,
  color: Color(0xFF4E5968),
);

const TextStyle _kPlaceholderItemStyle = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w500,
  color: Color(0xFF9CA3AF),
);

const TextStyle _kCardSubStyle = TextStyle(
  fontSize: 13,
  color: Color(0xFF6B7280),
);

const double _kItemIndent = 20;

/// 2026-12-18 시행 방침. 앱스토어·플레이 등록 주소도 이 주소로 맞춘다.
const String kPrivacyPolicyUrl = 'https://wouldulike.kr/privacy';
const String kTermsUrl = 'https://wouldulike.kr/terms';

class MyScreen extends StatefulWidget {
  const MyScreen({
    super.key,
    this.onTryPartnerMode,
    this.isPartner = false,
    this.partnerStores = const [],
  });

  /// '파트너 모드' 진입 시도. 권한을 확인하고 점주면 바로 들어간 뒤 결과를 돌려준다.
  /// null 이면 메뉴를 숨긴다(메인 탭 밖에서 MY 를 띄울 때).
  final Future<PartnerAccess> Function()? onTryPartnerMode;

  /// 파트너 계정인가. 손님에게는 파트너 모드 줄을 보이지 않는다. 새 사장님이 매장을 처음 연결하는 길은
  /// 로그인 화면·소개 첫 장의 「사장님 로그인」이다(12/19).
  final bool isPartner;

  /// 이 계정에 붙은 매장 — 탈퇴 화면에서 권한이 사라진다고 알릴 때 쓴다.
  final List<PartnerStore> partnerStores;

  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> {
  bool isLoading = true;
  bool isKakaoLoggedIn = false;
  bool _isInviteLoading = false;
  bool _isShareInProgress = false;
  bool _isKakaoLogoutInProgress = false;
  bool _isPartnerCheckInProgress = false;
  String? inviteCode;
  Object? _inviteError;
  String? _kakaoId;
  String? _appleId;
  String _appVersion = '';

  /// 맨 위 카드에 쓰는 값. 못 불러오면 null 로 두고 그 글자만 뺀다 — 누르는 것은 그대로 된다.
  Map<String, dynamic>? _profile;
  int? _couponCount;
  int? _stampStoreCount;
  bool _isProfileOpening = false;

  @override
  void initState() {
    super.initState();
    _initializeState();
  }

  Future<void> _initializeState() async {
    await _refreshLoginState();
    try {
      final info = await PackageInfo.fromPlatform();
      _appVersion = info.version;
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      isLoading = false;
    });
  }

  Future<void> _refreshLoginState() async {
    final prefs = await SharedPreferences.getInstance();
    final kakaoLoggedIn = prefs.getBool('kakao_logged_in') ?? false;
    final appleLoggedIn = prefs.getBool('apple_logged_in') ?? false;
    final loggedIn = kakaoLoggedIn || appleLoggedIn;
    final kakaoId = prefs.getString('user_kakao_id');
    final appleId = prefs.getString('user_apple_id');
    if (!mounted) return;
    setState(() {
      isKakaoLoggedIn = loggedIn;
      _kakaoId = kakaoId;
      _appleId = appleId;
      if (!loggedIn) {
        inviteCode = null;
        _inviteError = null;
        _kakaoId = null;
        _appleId = null;
        _profile = null;
        _couponCount = null;
        _stampStoreCount = null;
      }
    });
    if (loggedIn) {
      unawaited(_loadProfile());
      unawaited(_loadCouponCount());
      unawaited(_loadStampStoreCount());
      await _loadInviteCode();
    }
  }

  Future<void> _loadProfile() async {
    final profile = await UserService.fetchCurrentUserProfile();
    if (mounted && isKakaoLoggedIn && profile != null) {
      setState(() => _profile = profile);
    }
  }

  Future<void> _loadCouponCount() async {
    try {
      final coupons = await CouponService.fetchMyCoupons(
        status: CouponStatus.issued,
      );
      if (mounted && isKakaoLoggedIn) {
        setState(() => _couponCount = coupons.length);
      }
    } catch (_) {
      // 숫자 없이 「쿠폰」만 보여 준다. 누르면 지갑이 에러를 알려 준다.
    }
  }

  Future<void> _loadStampStoreCount() async {
    try {
      final all = await CouponService.fetchAllStampStatuses();
      final count = all.statuses.values.where((s) => s.current > 0).length;
      if (mounted && isKakaoLoggedIn) {
        setState(() => _stampStoreCount = count);
      }
    } catch (_) {}
  }

  /// 로그아웃 후 재로그인 시 반드시 로그인 화면을 거쳐 카카오/애플 선택 가능하도록 이동
  Future<void> _navigateToLoginScreen() async {
    await Navigator.of(context).pushNamed('/login');
    if (!mounted) return;
    await _refreshLoginState();
  }

  /// 로그아웃하면 보던 화면을 모두 걷고 로그인 화면으로 간다. MY 에 남으면 다른 탭에 이전 계정의 내용이 그대로 보인다.
  Future<void> _handleKakaoLogout() async {
    if (_isKakaoLogoutInProgress || !mounted) return;
    // 로그아웃하는 동안 MY 가 걷혀도 로그인 화면으로 갈 수 있게 먼저 잡아 둔다.
    final navigator = Navigator.of(context, rootNavigator: true);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _isKakaoLogoutInProgress = true;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      // 카카오 로그인 사용자만 카카오 SDK 로그아웃 호출 (애플 로그인 시 불필요)
      if (prefs.getBool('kakao_logged_in') ?? false) {
        try {
          await UserApi.instance.logout().timeout(const Duration(seconds: 5));
        } catch (_) {
          // 카카오 토큰이 이미 만료됐거나 연결이 끊겨도 우리 앱 로그아웃은 그대로 한다.
        }
      }
      await AuthService.logout();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isKakaoLogoutInProgress = false;
      });
      messenger.showSnackBar(
        const SnackBar(
          content: Text('로그아웃 처리 중 문제가 발생했어요. 다시 시도해주세요.'),
        ),
      );
      return;
    }

    if (!navigator.mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('로그아웃이 완료되었어요.')),
    );
    navigator.pushNamedAndRemoveUntil('/login', (_) => false);
  }

  Future<void> _openWithdrawal() async {
    if (!isKakaoLoggedIn) {
      _promptLoginRequired();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: ScreenIds.myWithdrawal),
        builder: (_) => WithdrawalScreen(
          ownerStoreNames: [for (final s in widget.partnerStores) s.name],
        ),
      ),
    );
  }

  /// [name] 은 「개인정보처리방침을」처럼 조사까지 붙인 이름.
  Future<void> _openDocument(String url, String name) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (opened || !mounted) return;
    showErrorSnack(
      context,
      const AppError(AppErrorKind.external),
      screen: ScreenIds.my,
      text: '$name 열지 못했어요. 잠시 후 다시 시도해 주세요',
    );
  }

  Future<String?> _loadInviteCode() async {
    if (!mounted) return inviteCode;
    setState(() {
      _isInviteLoading = true;
      _inviteError = null;
    });
    try {
      final result = await CouponService.fetchInviteCode();
      final code = readInviteCode(result);
      if (!mounted) {
        inviteCode = code;
        _isInviteLoading = false;
        return code;
      }
      setState(() {
        inviteCode = code;
        _isInviteLoading = false;
      });
      return code;
    } catch (e) {
      // 원인은 칸 에러(ErrorBox)가 한국어 문구로 바꾸고 GA4 app_error 로 남긴다(1210)
      _isInviteLoading = false;
      _inviteError = e;
      if (mounted) setState(() {});
      return null;
    }
  }

  Future<void> _copyInviteCode() async {
    final code = inviteCode;
    if (code == null || code.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('초대 코드를 복사했어요.')),
    );
  }

  Future<void> _shareInvite() async {
    if (!isKakaoLoggedIn) {
      _promptLoginRequired();
      return;
    }
    if (_isShareInProgress) return;
    if (!mounted) return;
    setState(() {
      _isShareInProgress = true;
    });
    try {
      final code =
          inviteCode != null && inviteCode!.isNotEmpty ? inviteCode! : null;
      final resolvedCode = code ?? await _loadInviteCode();
      if (!mounted) return;
      if (resolvedCode == null || resolvedCode.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('초대 코드를 불러오지 못했어요. 다시 시도해주세요.')),
        );
        return;
      }
      await KakaoShareService.shareInvite(
        context,
        referralCode: resolvedCode,
        entryPoint: 'my',
      );
    } catch (e) {
      if (!mounted) return;
      showErrorSnack(context, e,
          screen: ScreenIds.my, subject: '초대장을 공유하지 못했어요');
    } finally {
      if (mounted) {
        setState(() {
          _isShareInProgress = false;
        });
      } else {
        _isShareInProgress = false;
      }
    }
  }

  Future<void> _showReferralCodeSheet() async {
    await presentReferralCodeSheet(context);
  }

  void _promptLoginRequired() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('카카오 로그인이 필요합니다.')),
    );
  }

  /// 점주가 아니어도 누를 수 있다. 이미 점주면 바로 들어가고, 아니면 매장 PIN 로그인을 연다.
  Future<void> _tryPartnerMode() async {
    final tryEnter = widget.onTryPartnerMode;
    if (tryEnter == null || _isPartnerCheckInProgress) return;
    var result = await _checkPartner(tryEnter);
    if (!mounted || result == null) return;
    if (result == PartnerAccess.nonOwner) {
      final loggedIn = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          settings: const RouteSettings(name: ScreenIds.partnerLogin),
          builder: (_) => PartnerLoginScreen(
            onInquiry: () => _openKakaoTalkInquiry(),
          ),
        ),
      );
      if (loggedIn != true || !mounted) return;
      // PIN 이 맞아 이 계정이 매장 점주로 붙었다. 권한을 다시 보고 들어간다.
      result = await _checkPartner(tryEnter);
      if (!mounted || result == null) return;
    }
    switch (result) {
      case PartnerAccess.owner:
        return; // 메인 화면이 사장님 화면을 연다.
      case PartnerAccess.signedOut:
        _promptLoginRequired();
      default:
        await _showPartnerUnavailableDialog();
    }
  }

  Future<PartnerAccess?> _checkPartner(
      Future<PartnerAccess> Function() tryEnter) async {
    setState(() => _isPartnerCheckInProgress = true);
    try {
      return await tryEnter();
    } catch (_) {
      return PartnerAccess.unavailable;
    } finally {
      if (mounted) setState(() => _isPartnerCheckInProgress = false);
    }
  }

  Future<void> _showPartnerUnavailableDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            decoration: ShapeDecoration(
              color: const Color(0xFFF2F2F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '지금은 열 수 없어요',
                  style: TextStyle(
                    color: Color(0xFF39393E),
                    fontSize: 19,
                    fontFamily: 'Pretendard',
                    fontWeight: FontWeight.w800,
                    height: 1.21,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '파트너 모드를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.',
                  style: TextStyle(
                    color: Color(0xFF39393E),
                    fontSize: 15,
                    fontFamily: 'Pretendard',
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      foregroundColor: const Color(0xFF39393E),
                      side: const BorderSide(color: Color(0xFFBABAC0)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'Pretendard',
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    child: const Text('확인'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openFavoriteRestaurants() {
    Navigator.of(context).push(
      MaterialPageRoute(
        settings: const RouteSettings(name: ScreenIds.storeFavorites),
        builder: (_) => const FavoriteRestaurantsScreen(),
      ),
    );
  }

  Future<void> _openNotificationSettings() async {
    // 알림 옵트인율은 구매 유도 알림 효과의 상한이라 P0로 남긴다.
    // 다만 이 화면은 OS 설정으로 위임만 하므로 앱이 on/off 결과를 알 수 없다.
    // enabled를 채우려면 복귀 시점에 FirebaseMessaging의 권한 상태를 다시
    // 읽어 보강해야 한다 (후속 작업).
    AnalyticsLogger.logEvent(
      AnalyticsEvents.notificationSettingToggle,
      parameters: {
        AnalyticsEvents.paramChannel: 'event_promo',
        AnalyticsEvents.paramAction: 'open_os_settings',
      },
    );
    try {
      await AppSettings.openAppSettings(
        type: AppSettingsType.notification,
        asAnotherTask: true,
      );
    } catch (e) {
      if (!mounted) return;
      // 기기 설정 화면이 안 열림 — 다시 해도 같으니 할 일을 알려 준다
      showErrorSnack(context, const AppError(AppErrorKind.external),
          screen: ScreenIds.my, text: '알림 설정을 열지 못했어요. 기기 설정에서 알림을 켜 주세요');
    }
  }

  /// 카카오톡 1:1 문의 — 에러 화면의 「문의하기」와 같은 함수(errors/support.dart, 1210)
  Future<void> _openKakaoTalkInquiry() => openKakaoInquiry(context);

  Future<void> _openProfileSetup() async {
    if (_isProfileOpening) return;
    setState(() => _isProfileOpening = true);
    final profile = await UserService.fetchCurrentUserProfile();
    if (!mounted) return;
    setState(() => _isProfileOpening = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileSetupScreen(
          initialProfile: profile,
          isRequiredFlow: false,
        ),
      ),
    );
    if (mounted) unawaited(_loadProfile());
  }

  /// 무엇으로 로그인했는지 — 탈퇴·재로그인 때 어느 계정인지 헷갈리지 않게.
  String? get _linkedAccount {
    if (_kakaoId != null && _kakaoId!.isNotEmpty) return '카카오';
    if (_appleId != null && _appleId!.isNotEmpty) return 'Apple';
    return null;
  }

  Widget _buildPartnerRow(String label) {
    return _buildMenuRow(
      leading: Text(label, style: _kItemTitleStyle),
      trailing: _isPartnerCheckInProgress
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : _buildChevron(),
      onTap: _isPartnerCheckInProgress ? null : _tryPartnerMode,
      indent: _kItemIndent,
    );
  }

  /// 맨 위 프로필 카드 — 누르면 프로필 수정, 로그인 전이면 로그인.
  Widget _buildProfileCard() {
    final nickname = '${_profile?['nickname'] ?? ''}'.trim();
    final campus = '${_profile?['campus'] ?? ''}'.trim();
    final radius = BorderRadius.circular(16);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: const BorderSide(color: Color(0xFFEEF0F4)),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: isKakaoLoggedIn ? _openProfileSetup : _navigateToLoginScreen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 24,
                backgroundColor: Color(0xFFEEF0FF),
                child: Icon(
                  Icons.person_rounded,
                  size: 28,
                  color: Color(0xFF4F46E5),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !isKakaoLoggedIn
                          ? '로그인해 주세요'
                          : (nickname.isEmpty ? '내 프로필' : nickname),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: Color(0xFF191F28),
                      ),
                    ),
                    if (campus.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(campus, style: _kCardSubStyle),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (_isProfileOpening)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else ...[
                Text(
                  isKakaoLoggedIn ? '프로필 수정' : '로그인',
                  style: _kCardSubStyle.copyWith(fontWeight: FontWeight.w600),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Color(0xFF6B7280),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 쿠폰 · 스탬프 숫자 — 누르면 지도 홈의 내 지갑에서 그 탭이 열린다.
  Widget _buildBenefitBar() {
    Widget cell(String label, int? count, String unit, int walletTab) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () =>
              DeepLinkService.instance.openWallet(walletTab: walletTab),
          child: Container(
            constraints: const BoxConstraints(minHeight: 58),
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: label,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF4E5968),
                      ),
                      children: [
                        if (count != null) ...[
                          TextSpan(
                            text: ' $count',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF191F28),
                            ),
                          ),
                          TextSpan(text: unit),
                        ],
                      ],
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: Color(0xFF9CA3AF),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: const Color(0xFFF7F8FA),
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          cell('쿠폰', _couponCount, '장', 0),
          Container(width: 1, height: 26, color: const Color(0xFFE5E7EB)),
          cell('스탬프', _stampStoreCount, '곳', 1),
        ],
      ),
    );
  }

  /// 화면 맨 아래 — 로그아웃 · 탈퇴는 자주 쓰지 않아 끝에 둔다.
  List<Widget> _buildAccountRows() {
    return [
      if (isKakaoLoggedIn && _linkedAccount != null)
        _buildMenuRow(
          leading: const Text('연결된 계정', style: _kItemTitleStyle),
          trailing: Text(
            _linkedAccount!,
            style: _kItemTitleStyle.copyWith(
              fontWeight: FontWeight.w600,
              color: const Color(0xFF191F28),
            ),
          ),
          indent: _kItemIndent,
        ),
      _buildMenuRow(
        leading: Text(
          isKakaoLoggedIn ? '로그아웃' : '로그인',
          style: _kItemTitleStyle,
        ),
        trailing: _isKakaoLogoutInProgress
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : _buildChevron(),
        onTap: _isKakaoLogoutInProgress
            ? null
            : (isKakaoLoggedIn ? _handleKakaoLogout : _navigateToLoginScreen),
        indent: _kItemIndent,
      ),
      if (isKakaoLoggedIn)
        _buildMenuRow(
          leading: const Text('회원 탈퇴', style: _kItemTitleStyle),
          trailing: _buildChevron(),
          onTap: _openWithdrawal,
          indent: _kItemIndent,
        ),
    ];
  }

  Widget _buildInviteCodeInline() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildMenuRow(
          leading: Text(
            '내 초대코드',
            style: isKakaoLoggedIn ? _kItemTitleStyle : _kPlaceholderItemStyle,
          ),
          trailing: const SizedBox.shrink(),
          onTap: null,
          indent: _kItemIndent,
        ),
        Padding(
          padding: const EdgeInsets.only(left: _kItemIndent, top: 6),
          child: _buildInviteCodeBody(),
        ),
      ],
    );
  }

  Widget _buildReferralAcceptTile() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildMenuRow(
          leading: const Text('코드 입력하기', style: _kItemTitleStyle),
          trailing: _buildChevron(),
          onTap: () {
            AnalyticsLogger.logEvent(AnalyticsEvents.referralCodeInputClick);
            if (!isKakaoLoggedIn) {
              _promptLoginRequired();
              return;
            }
            _showReferralCodeSheet();
          },
          indent: _kItemIndent,
        ),
      ],
    );
  }

  Widget _buildInviteCodeBody() {
    if (!isKakaoLoggedIn) {
      return const Text(
        '카카오 로그인을 하면 초대코드를 볼 수 있어요.',
        style: _kPlaceholderItemStyle,
      );
    }

    if (_isInviteLoading) {
      return const Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 12),
          Text(
            '초대코드를 불러오는 중이에요.',
            style: _kPlaceholderItemStyle,
          ),
        ],
      );
    }

    final inviteError = _inviteError;
    if (inviteError != null) {
      return ErrorBox(
        screen: ScreenIds.my,
        subject: '초대 코드를 불러오지 못했어요',
        error: inviteError,
        onRetry: _loadInviteCode,
      );
    }

    final code = inviteCode;
    if (code == null || code.isEmpty) {
      // 응답은 왔는데 코드가 비어 있음 — 서버 쪽 문제로 본다
      return ErrorBox(
        screen: ScreenIds.my,
        subject: '초대 코드를 불러오지 못했어요',
        error: const AppError(AppErrorKind.server),
        onRetry: _loadInviteCode,
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF312E81), width: 1.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              code,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: Color(0xFF312E81),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.content_copy_rounded, size: 22),
            tooltip: '복사하기',
            onPressed: _copyInviteCode,
          ),
        ],
      ),
    );
  }

  Widget _buildMenuRow({
    required Widget leading,
    Widget? trailing,
    VoidCallback? onTap,
    bool enabled = true,
    double indent = 0,
  }) {
    final rowContent = Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(child: leading),
          trailing ??
              Icon(
                Icons.chevron_right,
                color:
                    enabled ? const Color(0xFF9CA3AF) : const Color(0xFFD1D5DB),
              ),
        ],
      ),
    );

    final child =
        enabled ? rowContent : Opacity(opacity: 0.6, child: rowContent);
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: child,
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 8),
      child: Text(title, style: _kSectionTitleStyle),
    );
  }

  Widget _buildChevron() {
    return const Icon(
      Icons.chevron_right,
      color: Color(0xFF9CA3AF),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: CircularProgressIndicator(
            color: Color(0xFF312E81),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        elevation: 0,
        toolbarHeight: 0,
      ),
      body: ListView(
        // 떠 있는 탭바가 마지막 줄을 가리지 않게. paddingOf 는 쓰지 않는다 — 탭바 위젯이 화면 전체 높이를
        // 차지해(extendBody) 그 값이 화면 높이만큼 커지고, 아래로 빈 화면이 생긴다.
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          math.max(140, MediaQuery.viewPaddingOf(context).bottom + 108),
        ),
        children: [
          _buildProfileCard(),
          if (isKakaoLoggedIn) ...[
            const SizedBox(height: 10),
            _buildBenefitBar(),
          ],
          _buildSectionHeader('활동'),
          _buildMenuRow(
            leading: const Text('찜한 식당', style: _kItemTitleStyle),
            trailing: _buildChevron(),
            onTap: _openFavoriteRestaurants,
            indent: _kItemIndent,
          ),
          // 다모아에서 하트로 찜한 혜택(목업 다모아_찜_1227). 다모아가 켜졌을 때만.
          if (BenefitTab.enabled)
            ListenableBuilder(
              listenable: BenefitSaves.instance..ensureLoaded(),
              builder: (context, _) {
                final soon = SavedSections.of(
                        BenefitSaves.instance.items, DateTime.now())
                    .soon
                    .length;
                return _buildMenuRow(
                  leading: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('찜한 혜택', style: _kItemTitleStyle),
                      if (soon > 0)
                        Text('3일 안에 끝나는 혜택 $soon개',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF6B7280))),
                    ],
                  ),
                  trailing: _buildChevron(),
                  onTap: () => SavedBenefitsScreen.open(context),
                  indent: _kItemIndent,
                );
              },
            ),
          _buildSectionHeader('친구 초대'),
          _buildMenuRow(
            leading: const Text('카카오톡 친구 초대하기', style: _kItemTitleStyle),
            trailing: _isShareInProgress
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _buildChevron(),
            onTap: () {
              AnalyticsLogger.logEvent(AnalyticsEvents.kakaoInviteClick);
              if (!isKakaoLoggedIn) {
                _promptLoginRequired();
                return;
              }
              _shareInvite();
            },
            indent: _kItemIndent,
          ),
          _buildReferralAcceptTile(),
          _buildInviteCodeInline(),
          _buildSectionHeader('알림'),
          _buildMenuRow(
            leading: const Text('이벤트/프로모션 알림', style: _kItemTitleStyle),
            onTap: _openNotificationSettings,
            indent: _kItemIndent,
          ),
          if (isKakaoLoggedIn)
            const ConsentSettings(
              titleStyle: _kItemTitleStyle,
              indent: _kItemIndent,
            ),
          _buildSectionHeader('고객 지원'),
          _buildMenuRow(
            leading: const Text('카카오톡 1대1 문의', style: _kItemTitleStyle),
            trailing: _buildChevron(),
            onTap: _openKakaoTalkInquiry,
            indent: _kItemIndent,
          ),
          if (widget.onTryPartnerMode != null && widget.isPartner) ...[
            _buildSectionHeader('사장님'),
            _buildPartnerRow('파트너 모드로 전환'),
          ],
          _buildSectionHeader('앱 정보'),
          _buildMenuRow(
            leading: const Text('이용약관', style: _kItemTitleStyle),
            trailing: _buildChevron(),
            onTap: () => _openDocument(kTermsUrl, '이용약관을'),
            indent: _kItemIndent,
          ),
          _buildMenuRow(
            leading: const Text('개인정보처리방침', style: _kItemTitleStyle),
            trailing: _buildChevron(),
            onTap: () => _openDocument(kPrivacyPolicyUrl, '개인정보처리방침을'),
            indent: _kItemIndent,
          ),
          _buildMenuRow(
            leading: Text(
              '앱 버전 v${_appVersion.isEmpty ? '-' : _appVersion}',
              style: _kItemTitleStyle,
            ),
            trailing: const SizedBox(height: 24),
            indent: _kItemIndent,
          ),
          if (isKakaoLoggedIn && _linkedAccount != null)
            _buildMenuRow(
              leading: Text(
                '우주라이크 ID ${_linkedAccount == '카카오' ? _kakaoId : _appleId}',
                style: _kItemTitleStyle,
              ),
              trailing: const SizedBox(height: 24),
              indent: _kItemIndent,
            ),
          _buildSectionHeader('계정'),
          ..._buildAccountRows(),
        ],
      ),
    );
  }
}
