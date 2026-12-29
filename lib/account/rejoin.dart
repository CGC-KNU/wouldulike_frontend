import 'package:flutter/material.dart';

/// 탈퇴한 계정으로 다시 가입할 수 있을 때까지의 날수. 서버가 막는 기준이고, 앱은 안내에만 쓴다.
const int kRejoinDays = 7;

/// 서버가 준 날짜(YYYY-MM-DD)를 「12월 31일」로. 없거나 못 읽으면 null — 화면은 날짜 문장만 뺀다.
String? rejoinDayLabel(Object? value) {
  final match = RegExp(r'^\d{4}-(\d{2})-(\d{2})').firstMatch('${value ?? ''}');
  if (match == null) return null;
  return '${int.parse(match[1]!)}월 ${int.parse(match[2]!)}일';
}

/// 지금 탈퇴하면 재가입이 제한되는지. 제한은 서버가 시행일부터 켜므로 앱이 스스로 정하지 않는다.
enum RejoinLimit {
  /// 불러오는 중 — 아무 말도 하지 않는다.
  loading,

  /// 서버가 꺼져 있다고 했다 — 안내를 띄우지 않는다.
  off,

  /// 서버가 날짜를 줬다.
  on,

  /// 못 불러왔거나 옛 서버다 — 제한이 있을 수 있다고만 알린다.
  unknown,
}

/// 내 정보(GET /api/users/me/) 응답에서 재가입 제한과 날짜를 읽는다.
(RejoinLimit, String?) readRejoinLimit(Map<String, dynamic>? profile) {
  const key = 'rejoin_date_if_withdrawn';
  if (profile == null || !profile.containsKey(key)) {
    return (RejoinLimit.unknown, null);
  }
  if (profile[key] == null) return (RejoinLimit.off, null);
  final day = rejoinDayLabel(profile[key]);
  return (day == null ? RejoinLimit.unknown : RejoinLimit.on, day);
}

/// 지금 탈퇴하면 쓴 기록을 번호만 지워 남기는지(true), 함께 지우는지(false).
/// 처리방침 시행일에 바뀌므로 서버가 정한다. 못 불러왔거나 옛 서버면 null.
bool? readKeepsUsedRecords(Map<String, dynamic>? profile) =>
    switch (profile?['keeps_used_records_on_withdrawal']) {
      final bool keeps => keeps,
      _ => null,
    };

/// 탈퇴하고 7일이 안 된 계정으로 로그인했을 때의 안내. 닫으면 로그인 화면에 그대로 남는다.
Future<void> showRejoinRestrictedDialog(
  BuildContext context, {
  required String provider,
  String? rejoinDate,
}) {
  final day = rejoinDayLabel(rejoinDate);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('아직 다시 가입할 수 없어요',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                    color: Color(0xFF191F28))),
            const SizedBox(height: 10),
            Text(
                '탈퇴한 $provider 계정은 $kRejoinDays일 동안\n다시 가입할 수 없어요.'
                '${day == null ? '' : '\n$day부터 가입할 수 있어요.'}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14.5, height: 1.5, color: Color(0xFF6B7280))),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  textStyle: const TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 15,
                      fontWeight: FontWeight.w700),
                ),
                child: const Text('확인'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
