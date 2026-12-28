import 'package:flutter/material.dart';

import '../account/withdrawal_screen.dart';
import '../config/screen_ids.dart';
import '../onboarding/onboarding_style.dart';
import '../partner/partner_design.dart';
import '../services/auth_service.dart';
import '../utils/analytics_logger.dart';
import 'consent_form.dart';
import 'consent_service.dart';

/// 새 회원이 닉네임 · 학교를 고르기 전에 동의를 받는다. 받을 것이 없으면 바로 [child].
class ConsentGate extends StatefulWidget {
  const ConsentGate({super.key, required this.child});

  final Widget child;

  @override
  State<ConsentGate> createState() => _ConsentGateState();
}

class _ConsentGateState extends State<ConsentGate> {
  bool _checking = !ConsentService.settled;
  ConsentController? _controller;

  @override
  void initState() {
    super.initState();
    if (_checking) _check();
  }

  Future<void> _check() async {
    final state = await ConsentService.pending();
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (state != null) {
        _controller = ConsentController(state, ConsentSource.signup);
      }
    });
    if (state != null) AnalyticsLogger.logScreen(ScreenIds.authConsent);
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await _controller?.save();
    if (saved == null || !mounted) return;
    showConsentResult(messenger, saved);
    final done = _controller;
    setState(() => _controller = null);
    done?.dispose();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
            child: CircularProgressIndicator(color: OnboardingStyle.primary)),
      );
    }
    final c = _controller;
    if (c == null) return widget.child;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 48, 20, 16),
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text('우주라이크를 시작할게요',
                          style: OnboardingStyle.title),
                    ),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(4, 8, 4, 26),
                      child: Text('필수 항목만 동의해도 쓸 수 있어요.',
                          style: TextStyle(
                              fontSize: 14, height: 1.55, color: consentSub)),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F8FA),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: ConsentRow(
                          key: const ValueKey('consent_all'),
                          on: c.allOn,
                          bold: true,
                          label: '전체 동의',
                          caption: '아래 선택 항목까지 모두 포함해요',
                          onTap: c.busy ? null : c.toggleAll,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: ConsentRows(controller: c),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 8),
                          const Text(
                              '서비스에 꼭 필요한 정보(로그인 식별값, 닉네임, 학교·캠퍼스, 이용 기록)는 계약 이행을 위해 처리해요.',
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.55,
                                  color: consentSub2)),
                          Transform.translate(
                            offset: const Offset(-12, 0),
                            child: ConsentLink('개인정보처리방침 보기',
                                onTap: () => openConsentDoc(context,
                                    c.state.privacyUrl, '개인정보처리방침')),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConsentSubmit(
                      controller: c,
                      label: '동의하고 시작하기',
                      blockedReason: '필수 두 항목에 동의하면 시작할 수 있어요.',
                      onSubmit: _submit,
                    ),
                    // 로그인한 순간 계정은 이미 만들어졌다.
                    _ConsentExits(controller: c, color: consentSub),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 동의하지 않는 사람이 나갈 길. 확인하면 로그아웃하고 로그인 화면으로 간다.
Future<void> confirmConsentLogout(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      title: const Text('로그아웃',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: const Text('동의하지 않으면 우주라이크를 쓸 수 없어요.\n쿠폰과 스탬프는 그대로 남아 있어요.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('취소')),
        TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('로그아웃')),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await AuthService.logout();
  } catch (_) {}
  if (!navigator.mounted) return;
  navigator.pushNamedAndRemoveUntil('/login', (_) => false);
}

/// 동의하지 않는 사람이 고를 두 길 — 로그아웃 · 회원 탈퇴.
/// 이 화면을 넘어가야 MY 에 갈 수 있으므로, 약관(3조 · 18조)대로 언제든 탈퇴할 수 있게 여기에도 둔다.
class _ConsentExits extends StatelessWidget {
  const _ConsentExits(
      {required this.controller,
      required this.color,
      this.ownerStoreNames = const []});

  final ConsentController controller;
  final Color color;
  final List<String> ownerStoreNames;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
        foregroundColor: color, minimumSize: const Size(96, 44));
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          TextButton(
            onPressed:
                controller.busy ? null : () => confirmConsentLogout(context),
            style: style,
            child: const Text('로그아웃'),
          ),
          TextButton(
            onPressed: controller.busy
                ? null
                : () => Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute<void>(
                        settings:
                            const RouteSettings(name: ScreenIds.myWithdrawal),
                        builder: (_) =>
                            WithdrawalScreen(ownerStoreNames: ownerStoreNames),
                      ),
                    ),
            style: style,
            child: const Text('회원 탈퇴'),
          ),
        ],
      ),
    );
  }
}

/// 기존 회원 안내 창. 필수 두 항목에 동의해야 닫힌다.
/// 동의해서 닫히면 true, 딥링크가 걷어 냈으면 null — 그때는 다음에 다시 띄운다.
Future<bool?> showConsentNotice(BuildContext context, ConsentState state,
    {List<String> storeNames = const []}) {
  AnalyticsLogger.logScreen(ScreenIds.sheetConsent);
  return showModalBottomSheet<bool>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _ConsentNotice(state, storeNames),
  );
}

class _ConsentNotice extends StatefulWidget {
  const _ConsentNotice(this.state, this.storeNames);
  final ConsentState state;
  final List<String> storeNames;

  @override
  State<_ConsentNotice> createState() => _ConsentNoticeState();
}

class _ConsentNoticeState extends State<_ConsentNotice> {
  late final _c = ConsentController(widget.state, ConsentSource.notice);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await _c.save();
    if (saved == null || !mounted) return;
    Navigator.of(context).pop(true);
    showConsentResult(messenger, saved);
  }

  @override
  Widget build(BuildContext context) {
    const note = TextStyle(fontSize: 12, height: 1.55, color: consentSub2);
    // 안드로이드 뒤로 가기로 닫히지 않게 한다.
    return PopScope(
      canPop: false,
      child: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: _c,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('이용약관과 개인정보처리방침이\n새로워졌어요',
                          style: TextStyle(
                              fontSize: 20,
                              height: 1.4,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              color: consentInk)),
                      const SizedBox(height: 6),
                      const Text('필수 두 항목에 동의하면 계속 쓸 수 있어요.',
                          style: TextStyle(
                              fontSize: 14, height: 1.5, color: consentSub)),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Transform.translate(
                          offset: const Offset(-12, 0),
                          child: ConsentLink('개인정보처리방침 보기',
                              onTap: () => openConsentDoc(context,
                                  widget.state.privacyUrl, '개인정보처리방침')),
                        ),
                      ),
                      ConsentRows(controller: _c),
                      const SizedBox(height: 8),
                      const Text('선택 항목은 고르지 않아도 그대로 쓸 수 있어요.', style: note),
                      const Text('쿠폰·이벤트 소식은 동의한 분께만 보내요.', style: note),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConsentSubmit(
                      controller: _c,
                      label: '동의하고 계속하기',
                      blockedReason: '필수 두 항목에 동의하면 계속할 수 있어요.',
                      onSubmit: _submit,
                    ),
                    _ConsentExits(
                      controller: _c,
                      color: consentSub,
                      ownerStoreNames: widget.storeNames,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 사장님 로그인 창의 동의 단계. 카드 안쪽만 그린다.
class OwnerConsentForm extends StatelessWidget {
  const OwnerConsentForm(
      {super.key, required this.controller, required this.onSubmit});

  final ConsentController controller;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConsentRows(controller: controller, accent: PartnerDesign.periwinkle),
            const SizedBox(height: 10),
            const Text('일반 모드에서도 같은 동의를 써요.\n선택 항목은 고르지 않아도 돼요.',
                style: TextStyle(
                    fontSize: 12.5, height: 1.55, color: PartnerDesign.muted)),
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-12, 0),
                child: ConsentLink('개인정보처리방침 보기',
                    onTap: () => openConsentDoc(
                        context, controller.state.privacyUrl, '개인정보처리방침')),
              ),
            ),
            const SizedBox(height: 4),
            ConsentSubmit(
              controller: controller,
              label: '다음',
              blockedReason: '필수 두 항목에 동의하면 넘어갈 수 있어요.',
              color: PartnerDesign.periwinkle,
              onSubmit: onSubmit,
            ),
          ],
        ),
      ),
    );
  }
}

/// 로그인된 채로 업데이트한 사장님 — 파트너 모드에 들어가기 전에 한 번.
/// 로그인 과정을 다시 거치지 않으므로 여기서 받는다.
class OwnerConsentScreen extends StatefulWidget {
  const OwnerConsentScreen(
      {super.key,
      required this.state,
      required this.onDone,
      this.storeNames = const []});

  final ConsentState state;

  /// 탈퇴를 고르면 이 매장들의 파트너 권한이 사라진다고 알린다.
  final List<String> storeNames;
  final VoidCallback onDone;

  @override
  State<OwnerConsentScreen> createState() => _OwnerConsentScreenState();
}

class _OwnerConsentScreenState extends State<OwnerConsentScreen> {
  late final _c = ConsentController(widget.state, ConsentSource.owner);

  @override
  void initState() {
    super.initState();
    AnalyticsLogger.logScreen(ScreenIds.partnerConsent);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await _c.save();
    if (saved == null || !mounted) return;
    showConsentResult(messenger, saved);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: PartnerDesign.theme,
      child: Scaffold(
        backgroundColor: PartnerDesign.background,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 56, 24, 32),
            children: [
              const Text('이용약관과 개인정보처리방침이\n새로워졌어요',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 20,
                      height: 1.4,
                      fontWeight: FontWeight.w800,
                      color: PartnerDesign.navy)),
              const SizedBox(height: 6),
              const Text('동의하면 파트너 모드로 들어가요',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: PartnerDesign.muted)),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x0F111827),
                        blurRadius: 12,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: OwnerConsentForm(controller: _c, onSubmit: _submit),
              ),
              const SizedBox(height: 4),
              _ConsentExits(
                controller: _c,
                color: PartnerDesign.navy,
                ownerStoreNames: widget.storeNames,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
