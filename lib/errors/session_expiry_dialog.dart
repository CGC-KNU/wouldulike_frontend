import 'package:flutter/material.dart';

import 'app_error.dart';
import 'session_expiry.dart';

/// 로그인이 풀렸을 때의 창 — 앱 전체에서 창은 이것 하나다(에러 화면 목업 1210 · B2, 민찬 「창으로」).
///
/// 예전에는 화면마다 쿠폰 칸을 비우고 「세션이 만료되었어요」 한 줄만 떠서, 학생 눈에는 쿠폰이 사라진 것처럼
/// 보였다. 「받은 쿠폰과 스탬프는 그대로예요」를 같이 쓰고, 로그인하면 보던 화면으로 돌아온다
/// (로그인 화면 redirect `session_expired`).
class SessionExpiryHost {
  SessionExpiryHost(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;
  bool _open = false;

  void attach() => SessionExpiry.count.addListener(_onExpired);
  void detach() => SessionExpiry.count.removeListener(_onExpired);

  Future<void> _onExpired() async {
    final context = navigatorKey.currentContext;
    if (_open || context == null) return;
    _open = true;
    reportAppError('session', const AppError(AppErrorKind.auth, status: 401), shape: 'dialog');
    try {
      final login = await showDialog<bool>(
        context: context,
        builder: (context) => const SessionExpiredDialog(),
      );
      if (login == true) {
        await navigatorKey.currentState?.pushNamed('/login', arguments: const {'redirect': 'session_expired'});
      }
    } finally {
      _open = false;
    }
  }
}

class SessionExpiredDialog extends StatelessWidget {
  const SessionExpiredDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('다시 로그인해 주세요',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF191F28))),
            const SizedBox(height: 8),
            const Text('보안을 위해 로그인이 풀렸어요.\n받은 쿠폰과 스탬프는 그대로예요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.45, color: Color(0xFF6B7684))),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFEE500),
                  foregroundColor: const Color(0xFF191F28),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('카카오로 다시 로그인', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('나중에', style: TextStyle(color: Color(0xFF8B95A1))),
            ),
          ],
        ),
      ),
    );
  }
}
