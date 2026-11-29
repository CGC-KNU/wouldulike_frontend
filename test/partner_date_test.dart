import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/partner_pages.dart';

void main() {
  test('서버 시각(UTC)을 한국 날짜로 — 자정을 넘기면 다음 날', () {
    expect(partnerDate('2026-11-25T04:35:36.658000+00:00'), '2026.11.25');
    expect(partnerDate('2026-11-25T16:10:00+00:00'), '2026.11.26'); // KST 01:10
    expect(partnerDate('2026-11-25T23:59:00+09:00'), '2026.11.25');
  });

  test('날짜만 온 값은 그대로, 못 읽으면 받은 글자, 없으면 —', () {
    expect(partnerDate('2026-11-25'), '2026.11.25');
    expect(partnerDate('어제'), '어제');
    expect(partnerDate(null), '—');
  });

  test('받은 리포트가 있으면 월간 카드는 「받으신 리포트 N건」 — 계약 시작일이 비어도', () {
    final s = reportStatusWithReceived({'state': 'unknown_start'}, 1);
    expect(s['state'], 'available');
    expect(s['available_count'], 1);
    expect(reportStatusWithReceived({'state': 'unknown_start'}, 0)['state'],
        'unknown_start');
    expect(
        reportStatusWithReceived(
            {'state': 'available', 'available_count': 3}, 1)['available_count'],
        3);
  });
}
