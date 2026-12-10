import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_client.dart';
import '../services/app_config_service.dart';

/// 카카오톡 1:1 문의 열기 — MY 탭에 있던 것을 에러 화면의 「계속 안 되면 문의하기」도 같이 쓴다(1210).
/// 주소는 앱 설정(카카오 채널 → 고객센터) → 서버 `/api/url/` 순서로 찾는다.
Future<void> openKakaoInquiry(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
  try {
    var url = AppConfigService.kakaoChannelUrl;
    if (url.isEmpty) url = AppConfigService.csUrl;
    if (url.isEmpty) {
      final response = await ApiClient.get('/api/url/', authenticated: false);
      final data = jsonDecode(response.body);
      url = data is Map ? (data['url']?.toString() ?? '') : '';
    }
    if (url.isEmpty) {
      say('카카오톡 1대1 문의를 열지 못했어요');
      return;
    }
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      say('카카오톡 1대1 문의를 열지 못했어요');
    }
  } catch (_) {
    say('카카오톡 1대1 문의를 열지 못했어요');
  }
}
