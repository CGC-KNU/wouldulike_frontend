import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../errors/app_error.dart';
import '../errors/error_views.dart';
import '../onboarding/onboarding_style.dart';
import 'consent_service.dart';

const consentInk = Color(0xFF191F28);
const consentSub = Color(0xFF6B7280);
const consentSub2 = Color(0xFF8B95A1);
const _off = Color(0xFFB0B8C1);

/// 가입 화면 · 기존 회원 안내 창 · 사장님 로그인이 함께 쓰는 고른 값과 저장.
class ConsentController extends ChangeNotifier {
  /// 약관이 바뀌어 다시 묻는 회원이면 전에 고른 선택 항목을 그대로 켜 둔다.
  ConsentController(this.state, this.source)
      : _on = {
          for (final item in ConsentItem.values)
            if (!item.required && state[item].agreed) item,
        };

  final ConsentState state;
  final ConsentSource source;
  final Set<ConsentItem> _on;

  bool busy = false;
  AppError? error;
  bool _disposed = false;

  bool isOn(ConsentItem item) => _on.contains(item);
  bool get allOn => _on.length == ConsentItem.values.length;
  bool get ready => isOn(ConsentItem.age14) && isOn(ConsentItem.terms);

  /// 뒤 항목은 앞 항목에 동의해야 고를 수 있다.
  bool canPick(ConsentItem item) => switch (item) {
        ConsentItem.push => isOn(ConsentItem.marketing),
        ConsentItem.night => isOn(ConsentItem.push),
        _ => true,
      };

  void toggle(ConsentItem item) {
    if (busy || !canPick(item)) return;
    if (!_on.remove(item)) _on.add(item);
    if (!isOn(ConsentItem.marketing)) _on.remove(ConsentItem.push);
    if (!isOn(ConsentItem.push)) _on.remove(ConsentItem.night);
    notifyListeners();
  }

  void toggleAll() {
    if (busy) return;
    final all = !allOn;
    _on.clear();
    if (all) _on.addAll(ConsentItem.values);
    notifyListeners();
  }

  /// 저장되면 새 상태. 실패하면 null 이고 고른 값은 그대로 남는다.
  Future<ConsentState?> save() async {
    if (busy || !ready) return null;
    busy = true;
    error = null;
    notifyListeners();
    ConsentState? saved;
    try {
      saved = await ConsentService.save(
          {for (final item in ConsentItem.values) item: isOn(item)}, source);
    } catch (e) {
      error = AppError.from(e);
      reportAppError('consent.${source.name}', error!, shape: 'inline');
    }
    busy = false;
    if (!_disposed) notifyListeners();
    return saved;
  }

  String? get errorText => switch (error?.kind) {
        null => null,
        AppErrorKind.offline => '${error!.snackText}.',
        _ => '동의를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.',
      };

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 고른 광고 수신 동의를 날짜와 함께 알린다. 선택 항목을 안 골랐으면 아무것도 띄우지 않는다.
void showConsentResult(ScaffoldMessengerState messenger, ConsentState state) {
  final push = state[ConsentItem.push], marketing = state[ConsentItem.marketing];
  final String text;
  if (push.agreed) {
    final night = state[ConsentItem.night].agreed ? '(야간 포함)' : '';
    text = '우주라이크 광고성 정보 수신$night에 동의했어요\n(${push.dateLabel})';
  } else if (marketing.agreed) {
    text = '마케팅을 위한 개인정보 이용에 동의했어요\n(${marketing.dateLabel})';
  } else {
    return;
  }
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

Future<void> openConsentDoc(BuildContext context, String url, String name) async {
  var opened = false;
  try {
    opened =
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (opened || !context.mounted) return;
  showErrorSnack(context, const AppError(AppErrorKind.external),
      screen: 'consent', text: '$name을 열지 못했어요. 잠시 후 다시 시도해 주세요');
}

/// 필수 2개 · 선택 3개. 화면마다 바탕이 달라 강조색만 바꾼다.
class ConsentRows extends StatelessWidget {
  const ConsentRows({
    super.key,
    required this.controller,
    this.accent = OnboardingStyle.primary,
  });

  final ConsentController controller;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    ConsentRow row(ConsentItem item, String label,
            {String? caption, String? blocked, double indent = 0, VoidCallback? onView}) =>
        ConsentRow(
          key: ValueKey('consent_${item.key}'),
          on: c.isOn(item),
          tag: item.required ? '(필수)' : '(선택)',
          label: label,
          caption: c.canPick(item) ? caption : blocked,
          accent: accent,
          indent: indent,
          onTap: c.busy || !c.canPick(item) ? null : () => c.toggle(item),
          dimmed: !c.canPick(item),
          onView: onView,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(ConsentItem.age14, '만 14세 이상이에요'),
        row(ConsentItem.terms, '이용약관에 동의해요',
            onView: () => openConsentDoc(context, c.state.termsUrl, '이용약관')),
        row(ConsentItem.marketing, '마케팅을 위한\n개인정보 이용에 동의해요',
            onView: () => showMarketingInfo(context)),
        row(ConsentItem.push, '광고성 정보 수신에 동의해요 · 앱 푸시',
            caption: '쿠폰·이벤트 소식이에요. MY에서 언제든 끌 수 있어요',
            blocked: '위 항목에 동의하면 고를 수 있어요'),
        row(ConsentItem.night, '밤 9시 ~ 아침 8시에도 받을게요',
            indent: 32, blocked: '광고성 정보 수신에 동의하면 고를 수 있어요'),
      ],
    );
  }
}

class ConsentRow extends StatelessWidget {
  const ConsentRow({
    super.key,
    required this.on,
    required this.label,
    required this.onTap,
    this.tag,
    this.caption,
    this.accent = OnboardingStyle.primary,
    this.indent = 0,
    this.dimmed = false,
    this.bold = false,
    this.onView,
  });

  final bool on;
  final String label;
  final String? tag;
  final String? caption;
  final Color accent;
  final double indent;
  final bool dimmed;
  final bool bold;
  final VoidCallback? onTap;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final view = onView;
    return Row(
      children: [
        Expanded(
          child: Semantics(
            checked: on,
            enabled: onTap != null,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(indent, 9, 0, 9),
                  child: Row(
                    children: [
                      Icon(
                        on
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 22,
                        color: on
                            ? accent
                            : dimmed
                                ? OnboardingStyle.line
                                : const Color(0xFFC5CAD3),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(children: [
                                if (tag != null)
                                  TextSpan(
                                    text: '$tag ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: dimmed
                                          ? _off
                                          : tag == '(필수)'
                                              ? accent
                                              : consentSub2,
                                    ),
                                  ),
                                TextSpan(text: label),
                              ]),
                              style: TextStyle(
                                fontSize: bold ? 16 : 14.5,
                                height: 1.4,
                                letterSpacing: -0.2,
                                fontWeight:
                                    bold ? FontWeight.w800 : FontWeight.w600,
                                color: dimmed ? _off : consentInk,
                              ),
                            ),
                            if (caption != null) ...[
                              const SizedBox(height: 2),
                              Text(caption!,
                                  style: const TextStyle(
                                      fontSize: 12,
                                      height: 1.45,
                                      fontWeight: FontWeight.w500,
                                      color: consentSub2)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (view != null) ConsentLink('보기', onTap: view),
      ],
    );
  }
}

/// 밑줄 글자 버튼 — 「보기」 · 「개인정보처리방침 보기」.
class ConsentLink extends StatelessWidget {
  const ConsentLink(this.text, {super.key, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: consentSub,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.only(left: 12),
        alignment: Alignment.centerRight,
        textStyle: const TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 13,
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.underline,
        ),
      ),
      child: Text(text),
    );
  }
}

/// 비활성 이유 · 오류 한 줄과 큰 버튼. 세 화면이 같이 쓴다.
class ConsentSubmit extends StatelessWidget {
  const ConsentSubmit({
    super.key,
    required this.controller,
    required this.label,
    required this.blockedReason,
    required this.onSubmit,
    this.color = OnboardingStyle.primary,
  });

  final ConsentController controller;
  final String label;
  final String blockedReason;
  final VoidCallback onSubmit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final error = c.errorText;
    final enabled = c.ready && !c.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!c.ready || error != null) ...[
          Semantics(
            liveRegion: error != null,
            child: Text(
              c.ready ? error! : blockedReason,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  color: c.ready ? OnboardingStyle.danger : consentSub),
            ),
          ),
          const SizedBox(height: 8),
        ],
        ElevatedButton(
          onPressed: enabled ? onSubmit : null,
          style: OnboardingStyle.primaryButton().copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.disabled)
                    ? const Color(0xFFC7D2FE)
                    : color),
          ),
          child: c.busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                      semanticsLabel: '저장 중'),
                )
              : Text(label),
        ),
      ],
    );
  }
}

/// 마케팅 개인정보 이용의 목적 · 항목 · 기간 · 거부. 가입 · 안내 창 · MY 가 같이 쓴다.
Future<T?> showMarketingInfo<T>(BuildContext context,
    {String? note, List<Widget> Function(BuildContext)? actions}) {
  const rows = [
    ('목적', '쿠폰·이벤트 소식을 학교와 관심 매장에 맞춰 보내 드리기'),
    ('항목', '회원 ID, 푸시 알림용 기기 토큰, 학교·캠퍼스, 찜한 매장, 쿠폰·스탬프 이용 기록'),
    ('기간', '동의를 철회하거나 탈퇴할 때까지'),
    ('거부', '동의하지 않아도 우주라이크를 그대로 쓸 수 있어요. 쿠폰·이벤트 소식은 받지 못해요.'),
  ];
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('마케팅을 위한 개인정보 이용',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: consentInk)),
            const SizedBox(height: 18),
            for (final (name, text) in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 48,
                      child: Text(name,
                          style: const TextStyle(
                              fontSize: 14,
                              height: 1.5,
                              fontWeight: FontWeight.w700,
                              color: consentInk)),
                    ),
                    Expanded(
                      child: Text(text,
                          style: const TextStyle(
                              fontSize: 14, height: 1.5, color: consentSub)),
                    ),
                  ],
                ),
              ),
            if (note != null)
              Text(note,
                  style: const TextStyle(
                      fontSize: 13, height: 1.5, color: consentSub2)),
            const SizedBox(height: 12),
            ...actions?.call(context) ??
                [
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OnboardingStyle.primaryButton(),
                    child: const Text('확인'),
                  ),
                ],
          ],
        ),
      ),
    ),
  );
}
