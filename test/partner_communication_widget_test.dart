import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:new1/partner/communication_api.dart';
import 'package:new1/partner/communication_page.dart';
import 'package:new1/partner/partner_access_controller.dart';

class MemoryCommunicationApi extends CommunicationApi {
  MemoryCommunicationApi() : super(123);
  int noticeReads = 0;
  int historyRevision = 1;
  bool noticeAvailable = true;
  Map<String, dynamic>? relatedNotice;
  final messages = <Map<String, dynamic>>[
    {
      'id': 'msg:1',
      'sequence': '1',
      'sender_side': 'OWNER',
      'sender_label': '점주',
      'body': '첫 질문',
      'created_at': '2026-12-14T01:00:00Z',
      'attachments': []
    },
    {
      'id': 'msg:2',
      'sequence': '2',
      'sender_side': 'TEAM',
      'sender_label': '우주라이크 운영팀',
      'body': '운영팀 답변',
      'created_at': '2026-12-14T02:00:00Z',
      'attachments': []
    },
  ];
  @override
  Future<Map<String, dynamic>> request(String route,
      {String method = 'GET',
      Map<String, dynamic>? body,
      Map<String, String> query = const {}}) async {
    final item = {
      'id': 'inquiry-1',
      'history_revision': '$historyRevision',
      'title': '문의 테스트',
      'needs_reply': messages.last['sender_side'] == 'OWNER',
      'status':
          messages.last['sender_side'] == 'OWNER' ? 'RECEIVED' : 'ANSWERED',
      'notice': relatedNotice
    };
    if (route == 'summary') {
      return {
        'inquiry_total_count': 1,
        'notice_unread_count': noticeReads == 0 ? 1 : 0
      };
    }
    if (route == 'notices') {
      return {
        'items': [
          {
            'id': 'notice-1',
            'title': '실제 공지',
            'category': 'OPERATIONS',
            'is_pinned': true,
            'is_unread': noticeReads == 0,
            'published_at': '2026-12-14T01:00:00Z'
          }
        ],
        'total_count': 1,
        'next_cursor': null
      };
    }
    if (route == 'notices/notice-1') {
      if (!noticeAvailable) throw StateError('현재 열람할 수 없는 공지');
      return {
        'item': {
          'id': 'notice-1',
          'title': '실제 공지',
          'body': '공지 본문을 읽었습니다',
          'category': 'OPERATIONS',
          'content_revision': 1,
          'published_at': '2026-12-14T01:00:00Z'
        }
      };
    }
    if (route == 'notices/notice-1/read') {
      noticeReads++;
      return {};
    }
    if (route == 'inquiries') {
      return {
        'items': [item],
        'total_count': 1,
        'next_cursor': null
      };
    }
    if (route.endsWith('/read')) return {};
    if (route == 'inquiries/inquiry-1/messages') {
      if (method == 'POST') {
        final sequence = '${messages.length + 1}';
        messages.add({
          'id': 'msg:$sequence',
          'sequence': sequence,
          'sender_side': 'OWNER',
          'sender_label': '점주',
          'body': body!['body'],
          'created_at': '2026-12-14T03:00:00Z',
          'attachments': []
        });
        return {'item': item};
      }
      final after = int.tryParse(query['after_sequence'] ?? '0') ?? 0;
      return {
        'inquiry': item,
        'items': messages
            .where((m) => int.parse('${m['sequence']}') > after)
            .toList(),
        'has_older': false,
        'after_sequence': '${messages.length}',
        'before_sequence': '1',
        'has_more_after': false
      };
    }
    throw StateError('Unexpected test request: $route');
  }
}

PartnerAccessController access() => PartnerAccessController()
  ..userId = 7
  ..state = PartnerAccess.owner
  ..stores = const [PartnerStore(123, '테스트 매장')];
void main() {
  testWidgets(
      'a rejected notice refresh removes the cached body and next actions',
      (tester) async {
    final controller = access(), api = MemoryCommunicationApi();
    await tester.pumpWidget(MaterialApp(
        home: PartnerCommunicationPage(
            access: controller,
            restaurantId: 123,
            api: api,
            initialId: 'notice-1')));
    await tester.pumpAndSettle();
    expect(find.text('공지 본문을 읽었습니다'), findsOneWidget);
    api.noticeAvailable = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('공지 본문을 읽었습니다'), findsNothing);
    expect(find.textContaining('현재 열람할 수 없는 공지'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets(
      'inquiry keeps its title and replies after notice access is removed',
      (tester) async {
    final controller = access(), api = MemoryCommunicationApi();
    api.relatedNotice = {
      'id': 'notice-1',
      'title_snapshot': '당시 공지 제목',
      'available': false
    };
    await tester.pumpWidget(MaterialApp(
        home: PartnerCommunicationPage(
            access: controller,
            restaurantId: 123,
            api: api,
            initialTab: 'inquiries',
            initialId: 'inquiry-1')));
    await tester.pumpAndSettle();
    expect(find.text('관련 공지 · 당시 공지 제목'), findsOneWidget);
    expect(find.text('현재 열람할 수 없는 공지'), findsOneWidget);
    expect(find.text('공지 원문 보기'), findsNothing);
    expect(find.text('운영팀 답변'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets('redacted history replaces already displayed message bodies',
      (tester) async {
    final controller = access(), api = MemoryCommunicationApi();
    await tester.pumpWidget(MaterialApp(
        home: PartnerCommunicationPage(
            access: controller,
            restaurantId: 123,
            api: api,
            initialTab: 'inquiries',
            initialId: 'inquiry-1')));
    await tester.pumpAndSettle();
    expect(find.text('운영팀 답변'), findsOneWidget);
    api.messages[1]['body'] = '삭제된 내용';
    api.historyRevision++;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('운영팀 답변'), findsNothing);
    expect(find.text('삭제된 내용'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets(
      'notice opens, renders the body, and records only a displayed revision',
      (tester) async {
    final controller = access(), api = MemoryCommunicationApi();
    await tester.pumpWidget(MaterialApp(
        home: PartnerCommunicationPage(
            access: controller, restaurantId: 123, api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('실제 공지'));
    await tester.pumpAndSettle();
    expect(find.text('공지 본문을 읽었습니다'), findsOneWidget);
    expect(api.noticeReads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
  testWidgets(
      'owner can append a follow-up and loses access immediately on revocation',
      (tester) async {
    final controller = access(), api = MemoryCommunicationApi();
    await tester.pumpWidget(MaterialApp(
        home: PartnerCommunicationPage(
            access: controller,
            restaurantId: 123,
            api: api,
            initialTab: 'inquiries',
            initialId: 'inquiry-1')));
    await tester.pumpAndSettle();
    expect(find.text('운영팀 답변'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '추가 질문입니다');
    await tester.scrollUntilVisible(find.text('전송'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('전송'));
    await tester.pumpAndSettle();
    expect(api.messages.last['body'], '추가 질문입니다');
    controller.clear(PartnerAccess.nonOwner);
    await tester.pump();
    expect(find.text('현재 매장의 점주 권한을 확인해 주세요.'), findsOneWidget);
    expect(find.text('운영팀 답변'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
