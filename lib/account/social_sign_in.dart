import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../services/api_client.dart';
import '../services/auth_service.dart';

enum SocialProvider {
  kakao('카카오'),
  apple('Apple');

  const SocialProvider(this.label);
  final String label;
}

/// 이용자가 카카오·Apple 창을 닫았다. 오류가 아니라서 오류 문구를 띄우지 않는다.
class SignInCancelled implements Exception {
  const SignInCancelled({this.talkInstalled = true});

  /// 카카오톡이 깔려 있는가 — 취소 안내에서 설치 버튼을 보일지 정한다.
  final bool talkInstalled;
}

/// 카카오·Apple 로 앱에 로그인한다. 로그인 화면과 사장님 로그인이 같이 쓴다.
/// 성공하면 서버 응답을 돌려준다. 이동·안내 문구는 부르는 화면이 정한다.
class SocialSignIn {
  const SocialSignIn();

  Future<Map<String, dynamic>> signIn(SocialProvider provider) async {
    final data = switch (provider) {
      SocialProvider.kakao => await _kakao(),
      SocialProvider.apple => await _apple(),
    };
    try {
      await ApiClient.scheduleTokenRefresh();
    } catch (e) {
      // 타이머 설정 실패는 로그인 성공을 막지 않는다.
      debugPrint('[SignIn] Failed to schedule token refresh: $e');
    }
    return data;
  }

  Future<Map<String, dynamic>> _kakao() async {
    final talkInstalled = await isKakaoTalkInstalled();
    OAuthToken token;
    if (talkInstalled) {
      try {
        token = await UserApi.instance.loginWithKakaoTalk();
      } catch (error) {
        // 사용자가 권한 화면에서 취소한 경우
        if (error is PlatformException && error.code == 'CANCELED') {
          throw const SignInCancelled();
        }
        // 기타 오류 시 계정(웹) 로그인으로 폴백
        debugPrint('[Kakao] loginWithKakaoTalk failed: $error');
        token = await UserApi.instance.loginWithKakaoAccount();
      }
    } else {
      try {
        token = await UserApi.instance.loginWithKakaoAccount();
      } on PlatformException catch (e) {
        if (e.code == 'CANCELED') {
          throw const SignInCancelled(talkInstalled: false);
        }
        rethrow;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    return AuthService.loginWithKakao(
      token.accessToken,
      guestUuid: prefs.getString('user_uuid'),
    );
  }

  Future<Map<String, dynamic>> _apple() async {
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        throw const SignInCancelled();
      }
      rethrow;
    }
    final prefs = await SharedPreferences.getInstance();
    return AuthService.loginWithApple(
      credential.identityToken ?? '',
      authorizationCode: credential.authorizationCode,
      userIdentifier: credential.userIdentifier,
      email: credential.email,
      guestUuid: prefs.getString('user_uuid'),
    );
  }
}
