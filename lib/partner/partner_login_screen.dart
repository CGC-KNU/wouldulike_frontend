import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../account/rejoin.dart';
import '../account/social_sign_in.dart';
import '../config/analytics_events.dart';
import '../config/screen_ids.dart';
import '../consent/consent_form.dart';
import '../consent/consent_screens.dart';
import '../consent/consent_service.dart';
import '../errors/app_error.dart';
import '../onboarding/onboarding_prefs.dart';
import '../onboarding/onboarding_style.dart';
import '../services/auth_service.dart';
import '../utils/analytics_logger.dart';
import 'partner_access_controller.dart';
import 'partner_design.dart';
import 'partner_login_api.dart';

/// 파트너 모드 로그인 — 매장 이름을 찾아 고르고 매장 PIN 4자리를 넣는다.
///
/// 웹 대시보드의 점주 인증 화면(/auth/verify-pin)을 옮겼다. 앱에서는 이미 로그인돼 있어서
/// 카카오 로그인 단계·관리자 접속·대시보드 토큰 저장은 뺐다. 성공하면 `true` 로 닫힌다.
///
/// [signIn] 을 주면 로그인 전에 여는 「사장님 로그인」이 된다(12/19): ① 계정 로그인 → ② 매장 확인.
/// 이미 매장이 연결된 계정이면 ② 없이 닫힌다. ② 에서 그만두면 로그아웃해 원래 화면으로 돌아간다.
class PartnerLoginScreen extends StatefulWidget {
  const PartnerLoginScreen({
    super.key,
    this.api = const PartnerLoginApi(),
    this.onInquiry,
    this.signIn,
    this.isLinkedAccount = PartnerAccessController.isLinkedAccount,
  });

  final PartnerLoginApi api;

  /// 'PIN 을 모르시면' 안내의 1대1 문의. null 이면 문의 링크를 숨긴다.
  final VoidCallback? onInquiry;

  /// null 이면 이미 로그인한 상태에서 연 것이라 매장 확인만 한다.
  final SocialSignIn? signIn;

  /// 방금 로그인한 계정에 매장이 붙어 있는가. 확인하지 못하면 예외를 던진다.
  final Future<bool> Function() isLinkedAccount;

  @override
  State<PartnerLoginScreen> createState() => _PartnerLoginScreenState();
}

class _PartnerLoginScreenState extends State<PartnerLoginScreen> {
  final _queryController = TextEditingController();
  final _pinController = TextEditingController();
  Timer? _debounce;
  int _searchSeq = 0;

  List<PartnerStore> _results = const [];
  PartnerStore? _selected;
  bool _searching = false;
  bool _searchFailed = false;
  bool _verifying = false;
  String? _error;

  /// 「사장님 로그인」에서 로그인한 계정. 아직이면 null.
  SocialProvider? _account;

  /// 계정 로그인·로그아웃 중 — 두 번 눌리거나 도중에 닫히지 않게 한다.
  bool _accountBusy = false;

  /// 이 계정에 아직 받지 못한 동의. 받을 것이 없으면 null.
  ConsentController? _consent;
  bool _isNewAccount = false;
  bool _linked = false;

  bool get _withAccount => widget.signIn != null;
  bool get _onAccountStep => _withAccount && _account == null;

  String get _query => _queryController.text.trim();
  bool get _canSubmit =>
      _selected != null &&
      _pinController.text.length == 4 &&
      !_verifying &&
      !_accountBusy;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    _pinController.dispose();
    _consent?.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    final seq = ++_searchSeq;
    if (_query.length < PartnerLoginApi.minQueryLength) {
      setState(() {
        _results = const [];
        _searching = false;
        _searchFailed = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      List<PartnerStore> found = const [];
      var failed = false;
      try {
        found = await widget.api.searchStores(_query);
      } catch (_) {
        failed = true;
      }
      // 늦게 온 예전 검색 결과가 새 결과를 덮지 않게 한다.
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = found;
        _searchFailed = failed;
        _searching = false;
      });
    });
  }

  void _select(PartnerStore store) {
    _debounce?.cancel();
    _searchSeq++;
    setState(() {
      _selected = store;
      _results = const [];
      _searching = false;
      _error = null;
      _queryController.clear();
      _pinController.clear();
    });
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _error = null;
      _pinController.clear();
    });
  }

  Future<void> _signIn(SocialProvider provider) async {
    if (_accountBusy) return;
    setState(() {
      _accountBusy = true;
      _error = null;
    });
    final params = <String, Object?>{
      AnalyticsEvents.paramMethod: provider.name,
      AnalyticsEvents.paramEntryPoint: 'partner_login',
    };
    void log(String result, [Object? isNew]) => AnalyticsLogger.logEvent(
          AnalyticsEvents.loginCompleted,
          parameters: {
            ...params,
            AnalyticsEvents.paramResult: result,
            if (isNew is bool) AnalyticsEvents.paramIsNewUser: isNew,
          },
        );
    AnalyticsLogger.logEvent(AnalyticsEvents.loginStart, parameters: params);
    String? error;
    var signedIn = false;
    try {
      final data = await widget.signIn!.signIn(provider);
      signedIn = true;
      log('success', data['is_new']);
      if (data['is_new'] == true) {
        await OnboardingPrefs.pushLocalRewardFlagsForNewAccount();
      }
      await OnboardingPrefs.pullFromServer();
      final linked = await widget.isLinkedAccount();
      // 일반 모드로 바꿔도 다시 묻지 않도록 매장 확인 전에 동의를 함께 받는다(12/24).
      final consent = await ConsentService.pending();
      if (!mounted) return;
      if (linked && consent == null) {
        Navigator.of(context).pop(true);
        return;
      }
      setState(() {
        _account = provider;
        _accountBusy = false;
        _isNewAccount = data['is_new'] == true;
        _linked = linked;
        _consent = consent == null
            ? null
            : ConsentController(consent, ConsentSource.owner);
      });
      return;
    } on SignInCancelled {
      log('cancelled');
    } on RejoinRestrictedException catch (e) {
      log('rejoin_restricted');
      final day = rejoinDayLabel(e.rejoinDate);
      error = day == null
          ? '탈퇴한 ${provider.label} 계정은 $kRejoinDays일 동안 다시 가입할 수 없어요.'
          : '탈퇴한 ${provider.label} 계정은 $day부터 다시 가입할 수 있어요.';
    } catch (e) {
      if (signedIn) {
        // 매장이 연결된 계정인지 모르면 PIN 을 다시 묻지 않고 처음부터 다시 하게 한다.
        await _signOut();
      } else {
        log('error');
      }
      final kind = e is SignInWithAppleAuthorizationException
          ? const AppError(AppErrorKind.server)
          : AppError.from(e);
      reportAppError(ScreenIds.partnerLogin, kind, shape: 'inline');
      error = kind.kind == AppErrorKind.offline
          ? '${kind.snackText}.'
          : '로그인하지 못했어요. 잠시 후 다시 시도해 주세요.';
    }
    if (!mounted) return;
    setState(() {
      _accountBusy = false;
      _error = error;
    });
  }

  Future<void> _submitConsent() async {
    final messenger = ScaffoldMessenger.of(context);
    final consent = _consent;
    final saved = await consent?.save();
    if (saved == null || !mounted || !identical(consent, _consent)) return;
    showConsentResult(messenger, saved);
    if (_linked) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _consent = null);
    consent?.dispose();
  }

  Future<void> _signOut() async {
    try {
      await AuthService.logout();
    } catch (_) {}
  }

  /// 매장을 확인하지 않고 그만둘 때 — 로그인한 채로 로그인 화면에 돌아가지 않게 로그아웃한다.
  Future<void> _leaveAccount({required bool close}) async {
    if (_accountBusy || _verifying || (_consent?.busy ?? false)) return;
    setState(() => _accountBusy = true);
    await _signOut();
    if (!mounted) return;
    _clearSelection();
    _consent?.dispose();
    setState(() {
      _consent = null;
      _account = null;
      _accountBusy = false;
      _queryController.clear();
      _results = const [];
    });
    if (close) Navigator.of(context).pop(false);
  }

  void _close() {
    if (_accountBusy) return;
    if (_account != null) {
      unawaited(_leaveAccount(close: true));
    } else {
      Navigator.of(context).pop(false);
    }
  }

  Future<void> _submit() async {
    final store = _selected;
    if (store == null || !_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _verifying = true;
      _error = null;
    });
    PartnerPinResult result;
    try {
      result = await widget.api.verifyPin(store.id, _pinController.text);
    } catch (_) {
      result = const PartnerPinResult(
          PartnerPinOutcome.failed, '확인하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
    AnalyticsLogger.logEvent(
      AnalyticsEvents.partnerPinLogin,
      parameters: {AnalyticsEvents.paramResult: result.outcome.name},
    );
    if (!mounted) return;
    if (result.outcome == PartnerPinOutcome.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _verifying = false;
      _error = result.message;
      _pinController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _account == null && !_accountBusy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Theme(
        data: PartnerDesign.theme,
        child: Scaffold(
          backgroundColor: PartnerDesign.background,
          appBar: AppBar(
            backgroundColor: PartnerDesign.background,
            leading: IconButton(
              tooltip: '닫기',
              icon: const Icon(Icons.close_rounded),
              onPressed: _close,
            ),
          ),
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Text(
                  _withAccount ? '사장님 로그인' : '파트너 모드 로그인',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: PartnerDesign.navy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _onAccountStep
                      ? '매장을 운영하는 분만 이용할 수 있어요'
                      : _consent != null
                      ? (_isNewAccount
                          ? '처음 오셨네요. 아래에 동의해 주세요'
                          : '이용약관과 개인정보처리방침이 새로워졌어요')
                      : '매장을 찾아 고르고 4자리 PIN을 입력하세요',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 13.5, color: PartnerDesign.muted),
                ),
                if (_withAccount) ...[
                  const SizedBox(height: 18),
                  _Steps(storeStep: !_onAccountStep && _consent == null),
                  const SizedBox(height: 18),
                ] else
                  const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0F111827),
                        blurRadius: 12,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: _onAccountStep
                      ? _buildAccountStep()
                      : _consent != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildAccountLine(_account!),
                            OwnerConsentForm(
                                controller: _consent!,
                                onSubmit: _submitConsent),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_account != null) _buildAccountLine(_account!),
                            const _FieldLabel('매장 선택'),
                            if (_selected != null)
                              _buildSelectedStore(_selected!)
                            else
                              _buildSearch(),
                            if (_selected != null) ...[
                              const SizedBox(height: 20),
                              const _FieldLabel('4자리 PIN'),
                              _buildPinField(),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _error!,
                                style: const TextStyle(
                                    fontSize: 12.5, color: PartnerDesign.red),
                              ),
                            ],
                            const SizedBox(height: 20),
                            SizedBox(
                              height: 50,
                              child: FilledButton(
                                onPressed: _canSubmit ? _submit : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: PartnerDesign.periwinkle,
                                  disabledBackgroundColor: PartnerDesign
                                      .periwinkle
                                      .withValues(alpha: 0.4),
                                  foregroundColor: Colors.white,
                                  disabledForegroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  textStyle: const TextStyle(
                                    fontFamily: 'Pretendard',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                child: Text(_verifying ? '확인 중...' : '로그인'),
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'PIN을 모르시면 담당자에게 말씀해 주세요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: PartnerDesign.muted),
                ),
                if (widget.onInquiry != null)
                  Center(
                    child: TextButton(
                      onPressed: widget.onInquiry,
                      child: const Text(
                        '카카오톡 1대1 문의',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: PartnerDesign.navy,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAccountStep() {
    final hasApple = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            onPressed:
                _accountBusy ? null : () => _signIn(SocialProvider.kakao),
            style: OnboardingStyle.kakaoButton(),
            icon: SvgPicture.asset('assets/icons/kakaotalk.svg',
                width: 22, height: 20),
            label: const Text('카카오로 로그인'),
          ),
        ),
        if (hasApple) ...[
          const SizedBox(height: 10),
          // 로그인 중에는 카카오 버튼처럼 흐리게 하고 누르지 못하게 한다.
          IgnorePointer(
            ignoring: _accountBusy,
            child: Opacity(
              opacity: _accountBusy ? 0.45 : 1,
              child: SignInWithAppleButton(
                onPressed: () => _signIn(SocialProvider.apple),
                text: 'Apple로 로그인',
                height: 50,
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.5, color: PartnerDesign.red)),
        ],
        const SizedBox(height: 14),
        Text(
          _accountBusy
              ? '로그인하고 있어요...'
              : '처음이면 다음 화면에서 매장과 PIN을 확인해요. 이미 매장을 연결한 계정이면 바로 들어가요.',
          style: const TextStyle(
              fontSize: 12.5, height: 1.55, color: PartnerDesign.muted),
        ),
      ],
    );
  }

  Widget _buildAccountLine(SocialProvider account) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: Text('${account.label} 계정으로 로그인했어요',
                style:
                    const TextStyle(fontSize: 13, color: PartnerDesign.muted)),
          ),
          TextButton(
            onPressed: _accountBusy || _verifying
                ? null
                : () => _leaveAccount(close: false),
            child: const Text('계정 바꾸기',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: PartnerDesign.navy)),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedStore(PartnerStore store) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: PartnerDesign.periwinkle.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PartnerDesign.periwinkle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              store.name,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: PartnerDesign.navy,
              ),
            ),
          ),
          TextButton(
            onPressed: _verifying ? null : _clearSelection,
            child: const Text(
              '변경',
              style: TextStyle(fontSize: 12.5, color: PartnerDesign.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch() {
    final query = _query;
    String? hint;
    if (query.length == 1) {
      hint = '매장 이름을 두 글자 이상 입력해 주세요.';
    } else if (query.length >= PartnerLoginApi.minQueryLength && !_searching) {
      if (_searchFailed) {
        hint = '검색하지 못했어요. 잠시 후 다시 시도해 주세요.';
      } else if (_results.isEmpty) {
        hint = '검색 결과가 없어요.';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _queryController,
          onChanged: _onQueryChanged,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '매장 이름 두 글자 이상',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint,
              style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
        ],
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: PartnerDesign.border),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < _results.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: PartnerDesign.tint),
                  Material(
                    color: Colors.white,
                    child: InkWell(
                      onTap: () => _select(_results[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _results[i].name,
                            style: const TextStyle(
                                fontSize: 14, color: PartnerDesign.ink),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPinField() {
    return TextField(
      controller: _pinController,
      autofocus: true,
      obscureText: true,
      obscuringCharacter: '•',
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 4,
      enabled: !_verifying,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: const TextStyle(
        fontSize: 22,
        letterSpacing: 12,
        fontWeight: FontWeight.w700,
      ),
      decoration: const InputDecoration(
        hintText: '• • • •',
        counterText: '',
      ),
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _submit(),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF374151),
        ),
      ),
    );
  }
}

/// 「사장님 로그인」의 두 단계 — 계정 로그인 → 매장 확인.
class _Steps extends StatelessWidget {
  const _Steps({required this.storeStep});

  final bool storeStep;

  @override
  Widget build(BuildContext context) {
    Widget step(Widget mark, String label, bool on) {
      final color = on ? PartnerDesign.navy : PartnerDesign.muted;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? PartnerDesign.periwinkle : const Color(0xFFD1D5DB),
            ),
            child: mark,
          ),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: color)),
        ],
      );
    }

    Widget number(String n) => Text(n,
        style: const TextStyle(
            fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white));

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          step(
              storeStep
                  ? const Icon(Icons.check_rounded,
                      size: 14, color: Colors.white)
                  : number('1'),
              '계정 로그인',
              true),
          Container(
              width: 24,
              height: 1,
              margin: const EdgeInsets.symmetric(horizontal: 8),
              color: const Color(0xFFD1D5DB)),
          step(number('2'), '매장 확인', storeStep),
        ],
      ),
    );
  }
}
