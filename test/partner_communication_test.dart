import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/communication_api.dart';
import 'package:new1/services/deep_link_service.dart';

void main() {
  test('notice digest opens the selected store list without a notice UUID', () {
    final target = resolveWouldUlikeDeepLink(
        Uri.parse('wouldulike://partner/notices?restaurant_id=124'))!;
    expect(target.screen, DeepLinkScreen.partnerNotice);
    expect(target.restaurantId, 124);
    expect(target.communicationId, isNull);
    expect(
        resolveWouldUlikeDeepLink(
            Uri.parse('wouldulike://partner/inquiries?restaurant_id=124')),
        isNull);
    expect(resolveWouldUlikeDeepLink(Uri.parse('wouldulike://partner/notices')),
        isNull);
  });
  test('partner deep links retain store and UUID and require both', () {
    const id = '39f27abd-60b1-491f-8eac-9b8c6ebcc13a';
    final target = resolveWouldUlikeDeepLink(
        Uri.parse('wouldulike://partner/inquiries/$id?restaurant_id=123'))!;
    expect(target.screen, DeepLinkScreen.partnerInquiry);
    expect(target.restaurantId, 123);
    expect(target.communicationId, id);
    expect(target.pushesRoute, isTrue);
    expect(
        resolveWouldUlikeDeepLink(
            Uri.parse('wouldulike://partner/inquiries/$id')),
        isNull);
    expect(
        resolveWouldUlikeDeepLink(
            Uri.parse('wouldulike://partner/notices/other?restaurant_id=123')),
        isNull);
    expect(
        resolveWouldUlikeDeepLink(
            Uri.parse('wouldulike://partner/notices/$id?restaurant_id=-1')),
        isNull);
  });
  test('communication request URI carries only typed query and selected store',
      () {
    final uri = CommunicationApi.buildUri(
        Uri.parse('https://app.wouldulike.kr'),
        123,
        'inquiries',
        {'category': 'BILLING_PLAN', 'q': '정산 문의', 'cursor': 'signed:cursor'});
    expect(uri.path, '/api/app/owner/communication/inquiries');
    expect(uri.queryParameters['restaurant_id'], '123');
    expect(uri.queryParameters['q'], '정산 문의');
    expect(
        () => CommunicationApi.buildUri(
            Uri.parse('https://app.wouldulike.kr'), 123, '../../admin', {}),
        throwsArgumentError);
    expect(
        () => CommunicationApi.buildUri(Uri.parse('https://app.wouldulike.kr'),
            123, 'inquiries', {'restaurant_id': '999'}),
        throwsArgumentError);
  });
}
