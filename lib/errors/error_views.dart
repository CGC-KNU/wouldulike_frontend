import 'package:flutter/material.dart';

import 'app_error.dart';
import 'support.dart';

/// 에러 모양 셋(에러 화면 목업 1210) — 칸 · 화면 · 한 줄. 넷째 모양(창)은 로그인 풀림 하나뿐이다
/// (session_expiry_dialog.dart).
///
/// - 칸 [ErrorBox]: 한 화면 안의 한 칸만 실패. 「무엇을 못 불러왔는지」 + 할 일 + 다시 시도.
/// - 화면 [ErrorScreen]: 보여 줄 게 하나도 없을 때만. 원인 제목 + 걱정할 것 한 줄 + 다시 시도 + 문의하기.
/// - 한 줄 [showErrorSnack]: 버튼을 눌렀는데 실패.
///
/// 셋 다 나갈 때 GA4 `app_error` 를 남긴다. 빈 칸(보여 줄 게 없음)은 에러가 아니다 — 이 위젯을 쓰지 않는다.

const _ink = Color(0xFF191F28);
const _sub = Color(0xFF6B7684);
const _line = Color(0xFFE5E8EB);
const _soft = Color(0xFFF9FAFB);
const _accent = Color(0xFF3182F6);

/// 칸 에러. [subject] 는 「학생회 · 전국 혜택을 불러오지 못했어요」처럼 무엇이 안 됐는지.
class ErrorBox extends StatefulWidget {
  const ErrorBox({
    super.key,
    required this.screen,
    required this.subject,
    required this.error,
    this.onRetry,
  });

  final String screen;
  final String subject;
  final Object error;
  final VoidCallback? onRetry;

  @override
  State<ErrorBox> createState() => _ErrorBoxState();
}

class _ErrorBoxState extends State<ErrorBox> {
  late AppError _error = AppError.from(widget.error);

  @override
  void initState() {
    super.initState();
    reportAppError(widget.screen, _error, shape: 'box');
  }

  @override
  void didUpdateWidget(covariant ErrorBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.error, widget.error)) _error = AppError.from(widget.error);
  }

  @override
  Widget build(BuildContext context) {
    final hint = _error.kind == AppErrorKind.serverMessage ? _error.title : _error.hint;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: _soft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: _line, shape: BoxShape.circle),
            child: const Text('!', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _sub)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.subject,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _ink)),
                if (hint.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(hint, style: const TextStyle(fontSize: 13, color: _sub)),
                ],
                if (widget.onRetry != null && _error.retryable) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: widget.onRetry,
                    behavior: HitTestBehavior.opaque,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('↻ 다시 시도',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _accent)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 화면 에러. [reassure] 는 걱정할 것 한 줄(예: 「받은 쿠폰은 그대로 있어요.」).
class ErrorScreen extends StatefulWidget {
  const ErrorScreen({
    super.key,
    required this.screen,
    required this.error,
    this.title,
    this.reassure,
    this.onRetry,
  });

  final String screen;
  final Object error;

  /// 원인 제목 대신 쓸 제목(예: 앱 시작 실패 「앱을 시작하지 못했어요」).
  final String? title;
  final String? reassure;
  final VoidCallback? onRetry;

  @override
  State<ErrorScreen> createState() => _ErrorScreenState();
}

class _ErrorScreenState extends State<ErrorScreen> {
  late AppError _error = AppError.from(widget.error);

  @override
  void initState() {
    super.initState();
    reportAppError(widget.screen, _error, shape: 'screen');
  }

  @override
  void didUpdateWidget(covariant ErrorScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.error, widget.error)) _error = AppError.from(widget.error);
  }

  @override
  Widget build(BuildContext context) {
    final icon = _error.kind == AppErrorKind.offline ? '📡' : '🔧';
    final hint = _error.kind == AppErrorKind.serverMessage ? '' : _error.hint;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(icon, style: const TextStyle(fontSize: 40)),
            const SizedBox(height: 14),
            Text(widget.title ?? _error.title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
            if (hint.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('$hint.', textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: _sub)),
            ],
            if (widget.reassure != null) ...[
              const SizedBox(height: 2),
              Text(widget.reassure!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: _sub)),
            ],
            if (widget.onRetry != null && _error.retryable) ...[
              const SizedBox(height: 20),
              SizedBox(
                width: 160,
                height: 44,
                child: FilledButton(
                  onPressed: widget.onRetry,
                  style: FilledButton.styleFrom(
                    backgroundColor: _ink,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('다시 시도', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
            // 앱이 30초까지 다시 해 본 뒤에도 안 될 때 — 민찬 1210 「문의하기 넣기」
            if (_error.offersContact) ...[
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () => openKakaoInquiry(context),
                behavior: HitTestBehavior.opaque,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Text('계속 안 되면 문의하기 ›', style: TextStyle(fontSize: 13, color: _sub)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 한 줄 에러. [subject] 는 무엇이 안 됐는지(「초대장을 공유하지 못했어요」, [AppError.snackFor]),
/// [text] 는 문장을 통째로 정할 때. [action] 은 오른쪽의 바로 할 수 있는 다음 행동(「링크 복사」 · 「다시 시도」).
void showErrorSnack(
  BuildContext context,
  Object error, {
  required String screen,
  String? subject,
  String? text,
  SnackBarAction? action,
}) {
  final e = AppError.from(error);
  reportAppError(screen, e, shape: 'snack');
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(text ?? e.snackFor(subject)), action: action),
  );
}
