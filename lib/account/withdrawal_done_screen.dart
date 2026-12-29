import 'package:flutter/material.dart';

import '../config/screen_ids.dart';
import '../utils/analytics_logger.dart';
import 'rejoin.dart';
import 'social_sign_in.dart';

/// 탈퇴 완료 화면. 「확인」이나 뒤로 가기는 모두 로그인 화면으로 간다 — 이미 계정이 없다.
class WithdrawalDoneScreen extends StatefulWidget {
  const WithdrawalDoneScreen({super.key, this.rejoinDate, this.unlinkFailed});

  /// 서버가 준 재가입 가능 날짜(YYYY-MM-DD). 없으면 날짜 문장을 뺀다.
  final String? rejoinDate;

  /// 연결을 자동으로 끊지 못한 로그인 수단. 다 끊겼으면 null.
  final SocialProvider? unlinkFailed;

  @override
  State<WithdrawalDoneScreen> createState() => _WithdrawalDoneScreenState();
}

class _WithdrawalDoneScreenState extends State<WithdrawalDoneScreen> {
  static const _ink = Color(0xFF191F28);
  static const _sub = Color(0xFF6B7280);
  static const _primary = Color(0xFF4F46E5);

  @override
  void initState() {
    super.initState();
    AnalyticsLogger.logScreen(ScreenIds.myWithdrawalDone);
  }

  void _goLogin() =>
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);

  @override
  Widget build(BuildContext context) {
    final day = rejoinDayLabel(widget.rejoinDate);
    final failed = widget.unlinkFailed;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goLogin();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                    child: Column(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(
                              color: _primary, shape: BoxShape.circle),
                          child: const Icon(Icons.check_rounded,
                              size: 36, color: Colors.white),
                        ),
                        const SizedBox(height: 20),
                        const Text('탈퇴가 완료됐어요',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.6,
                                color: _ink)),
                        const SizedBox(height: 10),
                        Text.rich(
                          TextSpan(children: [
                            const TextSpan(text: '그동안 우주라이크를 이용해 주셔서 고마워요.'),
                            if (day != null) ...[
                              TextSpan(
                                  text: '\n$day부터',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: _ink)),
                              const TextSpan(text: ' 다시 가입할 수 있어요.'),
                            ],
                          ]),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 14.5, height: 1.6, color: _sub),
                        ),
                        if (failed != null) _buildUnlinkGuide(failed),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: _goLogin,
                    style: FilledButton.styleFrom(
                      backgroundColor: _primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 16,
                          fontWeight: FontWeight.w700),
                    ),
                    child: const Text('확인'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnlinkGuide(SocialProvider provider) {
    final (where, path) = switch (provider) {
      SocialProvider.kakao => ('카카오톡에서', '설정 › 카카오계정 › 연결된 서비스 관리 › 우주라이크'),
      SocialProvider.apple => (
          'iPhone에서',
          '설정 › 내 이름 › 로그인 및 보안 › Apple로 로그인 › 우주라이크'
        ),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 28),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F8FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${provider.label} 연결은 직접 끊어 주세요',
              style: const TextStyle(
                  fontSize: 14.5, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 3),
          const Text('자동으로 끊지 못했어요.',
              style: TextStyle(fontSize: 13.5, height: 1.5, color: _sub)),
          const SizedBox(height: 10),
          Text(where,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: _sub)),
          const SizedBox(height: 3),
          Text(path,
              style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: _ink)),
        ],
      ),
    );
  }
}

/// 서버가 연결을 끊지 못한 로그인 수단. 다 끊겼거나 옛 서버(값 없음)면 null.
SocialProvider? unlinkFailed(Object? unlinked) {
  if (unlinked is! Map) return null;
  bool left(String key) => unlinked[key] != null && unlinked[key] != 'ok';
  if (left('apple')) return SocialProvider.apple;
  if (left('kakao')) return SocialProvider.kakao;
  return null;
}
