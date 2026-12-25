import 'package:flutter/material.dart';

import '../account/social_sign_in.dart';
import '../config/screen_ids.dart';
import '../errors/support.dart';
import 'partner_login_screen.dart';

/// 로그인 전 화면(로그인 · 소개 첫 장)의 「사장님 로그인」.
/// 새 사장님이 매장을 처음 연결하는 길이다. 이미 연결한 계정이면 매장 확인 없이 들어간다.
class OwnerLoginButton extends StatelessWidget {
  const OwnerLoginButton({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => openOwnerLogin(context),
      icon: const Icon(Icons.storefront_outlined, size: 18),
      label: const Text('사장님 로그인'),
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

/// 사장님 로그인 창을 연다. 매장까지 확인되면 메인으로 가고, 메인이 파트너 모드를 바로 연다.
Future<void> openOwnerLogin(BuildContext context,
    {SocialSignIn signIn = const SocialSignIn()}) async {
  final navigator = Navigator.of(context);
  final done = await navigator.push<bool>(
    MaterialPageRoute(
      settings: const RouteSettings(name: ScreenIds.partnerLogin),
      builder: (screenContext) => PartnerLoginScreen(
        signIn: signIn,
        onInquiry: () => openKakaoInquiry(screenContext),
      ),
    ),
  );
  if (done != true || !navigator.mounted) return;
  navigator.pushNamedAndRemoveUntil('/main', (_) => false);
}
