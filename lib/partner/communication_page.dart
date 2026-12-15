import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'communication_api.dart';
import 'partner_api_client.dart';
import 'partner_access_controller.dart';
import 'partner_design.dart';

String partnerDate(dynamic value) {
  final parsed = DateTime.tryParse('$value');
  if (parsed == null) return '—';
  final date = parsed.toUtc().add(const Duration(hours: 9));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year}.${two(date.month)}.${two(date.day)} ${two(date.hour)}:${two(date.minute)}';
}

class PartnerCommunicationPage extends StatefulWidget {
  const PartnerCommunicationPage(
      {super.key,
      required this.access,
      required this.restaurantId,
      this.initialTab = 'notices',
      this.initialId,
      this.api});
  final PartnerAccessController access;
  final int restaurantId;
  final String initialTab;
  final String? initialId;
  final CommunicationApi? api;
  @override
  State<PartnerCommunicationPage> createState() =>
      _PartnerCommunicationPageState();
}

class _PartnerCommunicationPageState extends State<PartnerCommunicationPage>
    with WidgetsBindingObserver {
  late final CommunicationApi _api =
      widget.api ?? CommunicationApi(widget.restaurantId);
  late String _tab = widget.initialTab;
  late String? _selected = widget.initialId;
  final _search = TextEditingController();
  final _reply = TextEditingController();
  final _replyDrafts = <String, String>{};
  final _newDrafts = <String, Map<String, dynamic>>{};
  Map<String, dynamic> _summary = {}, _detail = {};
  List<Map<String, dynamic>> _items = [], _messages = [];
  String? _error, _cursor, _nextCursor, _before;
  String _after = '0', _category = '', _status = 'ALL', _source = '';
  int _count = 0, _epoch = 0, _tick = 0;
  bool _unreadOnly = false,
      _loading = false,
      _writing = false,
      _foreground = true,
      _hasOlder = false;
  Timer? _timer, _debounce;
  late final int? _user = widget.access.userId;
  bool get _allowed => widget.access.isOwner && widget.access.userId == _user;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.access.addListener(_accessChanged);
    unawaited(_refresh(force: true));
    unawaited(_loadSummary());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      _tick++;
      if (_foreground && _allowed) {
        if (_selected != null || _tick % 6 == 0) unawaited(_refresh());
        if (_tick % 6 == 0) unawaited(_loadSummary());
      }
    });
  }

  void _accessChanged() {
    if (!mounted) return;
    if (!_allowed) {
      _epoch++;
      _items = [];
      _messages = [];
      _detail = {};
      _summary = {};
      _reply.clear();
      _replyDrafts.clear();
      _newDrafts.clear();
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && _allowed) {
      unawaited(_refresh());
      unawaited(_loadSummary());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _debounce?.cancel();
    _search.dispose();
    _reply.dispose();
    widget.access.removeListener(_accessChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadSummary() async {
    try {
      final data = await _api.request('summary');
      if (mounted && _allowed) setState(() => _summary = data);
    } on PartnerApiException catch (e) {
      if (mounted && _allowed && [401, 403, 404].contains(e.status)) {
        setState(() => _summary = {});
      }
    } catch (_) {/* The main request displays transport failures. */}
  }

  Future<void> _refresh({bool force = false}) async {
    if (!_allowed || !_foreground || (_loading && !force)) return;
    final epoch = _epoch, id = _selected, tab = _tab;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var data = id == null
          ? await _api.request(tab, query: {
              if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
              if (_category.isNotEmpty) 'category': _category,
              if (tab == 'inquiries') 'status': _status,
              if (tab == 'inquiries' && _source.isNotEmpty) 'source': _source,
              if (tab == 'notices' && _unreadOnly) 'unread_only': '1',
              if (_cursor != null) 'cursor': _cursor!
            })
          : tab == 'notices'
              ? await _api.request('notices/$id')
              : await _api.request('inquiries/$id/messages',
                  query: _after == '0' ? const {} : {'after_sequence': _after});
      if (!mounted || epoch != _epoch || !_allowed) return;
      if (id != null &&
          tab == 'inquiries' &&
          _after != '0' &&
          communicationMap(_detail['inquiry'])['history_revision'] !=
              communicationMap(data['inquiry'])['history_revision']) {
        setState(() {
          _messages = [];
          _after = '0';
        });
        data = await _api.request('inquiries/$id/messages');
        if (!mounted || epoch != _epoch || !_allowed) return;
      }
      setState(() {
        if (id == null) {
          _items = communicationRows(data['items']);
          _count = (data['total_count'] as num?)?.toInt() ?? 0;
          _nextCursor = data['next_cursor'] as String?;
        } else if (tab == 'notices') {
          _detail = data;
        } else {
          _detail = data;
          final incoming = communicationRows(data['items']);
          final merged = <String, Map<String, dynamic>>{
            for (final item in [..._messages, ...incoming])
              '${item['id']}': item
          };
          _messages = merged.values.toList()
            ..sort((a, b) => BigInt.parse('${a['sequence']}')
                .compareTo(BigInt.parse('${b['sequence']}')));
          if (_after == '0') {
            _hasOlder = data['has_older'] == true;
            _before = data['before_sequence'] as String?;
          }
          if (incoming.isNotEmpty) _after = '${data['after_sequence']}';
        }
      });
      if (id != null) {
        final readBody = tab == 'notices'
            ? {
                'content_revision':
                    communicationMap(data['item'])['content_revision']
              }
            : {
                'last_seen_sequence':
                    _messages.isEmpty ? '0' : '${_messages.last['sequence']}'
              };
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || epoch != _epoch || !_allowed || !_foreground) return;
          try {
            await _api.request('$tab/$id/read', method: 'POST', body: readBody);
            await _loadSummary();
          } on PartnerApiException catch (e) {
            if (mounted &&
                epoch == _epoch &&
                tab == 'notices' &&
                [401, 403, 404].contains(e.status)) {
              setState(() {
                _detail = {};
                _error = '$e';
              });
            }
          } catch (_) {/* A failed receipt remains unread on the server. */}
        });
      }
      if (tab == 'inquiries' && id != null && data['has_more_after'] == true) {
        scheduleMicrotask(() => _refresh(force: true));
      }
    } catch (e) {
      if (mounted && epoch == _epoch && _allowed) {
        setState(() {
          _error = '$e';
          if (tab == 'notices') {
            _detail = {};
            _items = [];
            _summary = {};
          }
        });
      }
    } finally {
      if (mounted && epoch == _epoch) setState(() => _loading = false);
    }
  }

  void _navigate(String tab, [String? id]) {
    if (_selected != null) _replyDrafts[_selected!] = _reply.text;
    setState(() {
      _tab = tab;
      _selected = id;
      _epoch++;
      _loading = false;
      _error = null;
      _detail = {};
      _messages = [];
      _items = [];
      _cursor = null;
      _after = '0';
      _before = null;
      _hasOlder = false;
      _reply.text = id == null ? '' : _replyDrafts[id] ?? '';
      if (tab != 'inquiries') _category = '';
    });
    unawaited(_refresh(force: true));
  }

  void _filter(VoidCallback update) {
    setState(() {
      update();
      _cursor = null;
      _epoch++;
    });
    unawaited(_refresh(force: true));
  }

  Future<void> _older() async {
    final id = _selected, epoch = _epoch;
    if (id == null || _before == null || _loading) return;
    setState(() => _loading = true);
    try {
      final page = await _api.request('inquiries/$id/messages',
          query: {'before_sequence': _before!});
      if (!mounted || epoch != _epoch || !_allowed) return;
      setState(() {
        _messages = [...communicationRows(page['items']), ..._messages];
        _hasOlder = page['has_older'] == true;
        _before = page['before_sequence'] as String?;
      });
    } catch (e) {
      if (mounted && epoch == _epoch) setState(() => _error = '$e');
    } finally {
      if (mounted && epoch == _epoch) setState(() => _loading = false);
    }
  }

  Future<void> _compose([Map<String, dynamic>? notice]) async {
    final key = notice?['id']?.toString() ?? 'general';
    final draft = _newDrafts[key] ??
        {
          'category':
              notice?['category'] == 'PROMOTION' ? 'PROMOTION' : 'OTHER',
          'title': notice == null
              ? ''
              : String.fromCharCodes(
                  '[공지 문의] ${notice['title']}'.runes.take(80)),
          'body': '',
          'files': <Map<String, dynamic>>[]
        };
    final id = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => _InquiryForm(
            api: _api,
            initial: draft,
            notice: notice,
            changed: (value) => _newDrafts[key] = value)));
    if (!mounted || !_allowed || id == null) return;
    _newDrafts.remove(key);
    _search.clear();
    _category = '';
    _status = 'ALL';
    _source = '';
    _navigate('inquiries', id);
    unawaited(_loadSummary());
  }

  Future<void> _send() async {
    final id = _selected, body = _reply.text.trim(), epoch = _epoch;
    if (id == null ||
        _writing ||
        !_allowed ||
        body.isEmpty ||
        body.runes.length > 2000) {
      return;
    }
    setState(() {
      _writing = true;
      _error = null;
    });
    try {
      await _api.request('inquiries/$id/messages',
          method: 'POST', body: {'body': body});
      if (!mounted || epoch != _epoch || !_allowed) return;
      _reply.clear();
      _replyDrafts.remove(id);
      await _refresh(force: true);
      await _loadSummary();
    } catch (e) {
      if (mounted && epoch == _epoch) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Widget _badge(Map<String, dynamic> item) => PartnerBadge(
      item['needs_reply'] == true
          ? item['status'] == 'REVIEWING'
              ? '미답변 · 확인 중'
              : '답변 대기'
          : '답변 완료',
      color: item['needs_reply'] == true
          ? PartnerDesign.amber
          : PartnerDesign.green,
      background: PartnerDesign.tint);
  Widget _noticeArticle(Map<String, dynamic> item) => PartnerPanel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
            '${item['is_pinned'] == true ? '중요 · ' : ''}${noticeCategories[item['category']] ?? ''}',
            style: const TextStyle(color: PartnerDesign.navy, fontSize: 12)),
        const SizedBox(height: 10),
        Text('${item['title'] ?? ''}',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text('우주라이크 운영팀 · ${partnerDate(item['published_at'])}',
            style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
        const Divider(height: 32),
        SelectableText('${item['body'] ?? ''}',
            style: const TextStyle(height: 1.9)),
        const SizedBox(height: 20),
        FilledButton(
            onPressed: () => _compose(item),
            child: const Text('이 공지에 대해 문의하기')),
      ]));
  List<Widget> _list() => [
        TextField(
            controller: _search,
            decoration: const InputDecoration(
                labelText: '제목·내용 검색', prefixIcon: Icon(Icons.search)),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(
                  const Duration(milliseconds: 300), () => _filter(() {}));
            }),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '분류'),
            items: [
              const DropdownMenuItem(value: '', child: Text('모든 분류')),
              ...(_tab == 'notices' ? noticeCategories : inquiryCategories)
                  .entries
                  .map((e) =>
                      DropdownMenuItem(value: e.key, child: Text(e.value)))
            ],
            onChanged: (value) => _filter(() => _category = value ?? '')),
        if (_tab == 'notices')
          CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('안 읽은 공지만'),
              value: _unreadOnly,
              onChanged: (value) =>
                  _filter(() => _unreadOnly = value ?? false)),
        if (_tab == 'inquiries') ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final e in {
              'ALL': '전체',
              'PENDING': '답변 대기',
              'ANSWERED': '답변 완료'
            }.entries)
              ChoiceChip(
                  label: Text(e.value),
                  selected: _status == e.key,
                  onSelected: (_) => _filter(() => _status = e.key))
          ]),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: _source,
              decoration: const InputDecoration(labelText: '문의 경로'),
              items: [
                for (final e in {
                  '': '모든 경로',
                  'GENERAL': '일반 문의',
                  'NOTICE': '공지 관련 문의',
                  'LEGACY_CHAT': '기존 매장 대화'
                }.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value))
              ],
              onChanged: (value) => _filter(() => _source = value ?? '')),
        ],
        const SizedBox(height: 16),
        Text('$_count건',
            style: const TextStyle(color: PartnerDesign.muted, fontSize: 12)),
        for (final item in _items)
          Padding(
              padding: const EdgeInsets.only(top: 10),
              child: PartnerPanel(
                  child: InkWell(
                      onTap: () => _navigate(_tab, '${item['id']}'),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_tab == 'inquiries')
                              Wrap(spacing: 8, runSpacing: 6, children: [
                                _badge(item),
                                if ((item['unread_team_message_count']
                                            as num? ??
                                        0) >
                                    0)
                                  const Text('새 답변',
                                      style: TextStyle(
                                          color: PartnerDesign.periwinkle)),
                                Text(inquiryCategories[item['category']] ?? '')
                              ])
                            else
                              Text(
                                  '${item['is_pinned'] == true ? '중요 · ' : ''}${noticeCategories[item['category']] ?? ''}${item['is_unread'] == true ? ' · 안 읽음' : ''}',
                                  style: const TextStyle(
                                      color: PartnerDesign.navy, fontSize: 12)),
                            const SizedBox(height: 10),
                            Text('${item['title']}',
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700)),
                            if (_tab == 'inquiries') ...[
                              const SizedBox(height: 8),
                              Text('${item['last_message_preview'] ?? ''}',
                                  maxLines: 2, overflow: TextOverflow.ellipsis)
                            ],
                            const SizedBox(height: 10),
                            Text(
                                partnerDate(item[_tab == 'notices'
                                    ? 'published_at'
                                    : 'last_activity_at']),
                                style: const TextStyle(
                                    fontSize: 12, color: PartnerDesign.muted)),
                          ])))),
        if (!_loading && _items.isEmpty && _error == null)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Text('조건에 맞는 내역이 없습니다.', textAlign: TextAlign.center)),
        const SizedBox(height: 16),
        Wrap(spacing: 8, children: [
          if (_cursor != null)
            OutlinedButton(
                onPressed: () => _filter(() => _cursor = null),
                child: const Text('처음으로')),
          if (_nextCursor != null)
            OutlinedButton(
                onPressed: () {
                  setState(() {
                    _cursor = _nextCursor;
                    _epoch++;
                  });
                  unawaited(_refresh(force: true));
                },
                child: const Text('다음 페이지'))
        ]),
      ];
  List<Widget> _thread() {
    final item = communicationMap(_detail['inquiry']);
    final notice = communicationMap(item['notice']);
    return [
      if (item.isNotEmpty)
        PartnerPanel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _badge(item),
          const SizedBox(height: 10),
          Text('${item['title']}',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          if (notice.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('관련 공지 · ${notice['title_snapshot']}'),
                      if (notice['available'] == true && notice['id'] != null)
                        TextButton(
                            onPressed: () =>
                                _navigate('notices', '${notice['id']}'),
                            child: const Text('공지 원문 보기'))
                      else
                        const Text('현재 열람할 수 없는 공지',
                            style: TextStyle(color: Colors.grey)),
                    ]))
        ])),
      if (_hasOlder)
        TextButton(
            onPressed: _loading ? null : _older, child: const Text('이전 대화 보기')),
      for (final entry in _messages)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Align(
                alignment: entry['sender_side'] == 'OWNER'
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                        crossAxisAlignment: entry['sender_side'] == 'OWNER'
                            ? CrossAxisAlignment.end
                            : CrossAxisAlignment.start,
                        children: [
                          Text('${entry['sender_label']}',
                              style: const TextStyle(
                                  fontSize: 12, color: PartnerDesign.muted)),
                          const SizedBox(height: 5),
                          Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                  color: entry['sender_side'] == 'TEAM'
                                      ? PartnerDesign.navy
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16)),
                              child: SelectableText('${entry['body']}',
                                  style: TextStyle(
                                      color: entry['sender_side'] == 'TEAM'
                                          ? Colors.white
                                          : PartnerDesign.ink,
                                      height: 1.7))),
                          for (final file
                              in communicationRows(entry['attachments']))
                            TextButton.icon(
                                onPressed: () =>
                                    openCommunicationPhoto(context, _api, file),
                                icon: const Icon(Icons.photo_outlined),
                                label: Text('${file['filename']} · 사진 보기')),
                          const SizedBox(height: 5),
                          Text(partnerDate(entry['created_at']),
                              style: const TextStyle(
                                  fontSize: 11, color: PartnerDesign.muted)),
                        ])))),
      const SizedBox(height: 12),
      TextField(
          controller: _reply,
          minLines: 3,
          maxLines: 8,
          decoration: const InputDecoration(
              labelText: '대화 이어가기', hintText: '같은 문의에 대해 계속 이야기해 주세요.'),
          onChanged: (value) {
            if (_selected != null) _replyDrafts[_selected!] = value;
          }),
      const SizedBox(height: 12),
      FilledButton.icon(
          onPressed: _writing ? null : _send,
          icon: const Icon(Icons.send_outlined),
          label: Text(_writing ? '등록 중…' : '전송')),
    ];
  }

  @override
  Widget build(BuildContext context) => Theme(
      data: PartnerDesign.theme,
      child: Scaffold(
          appBar: AppBar(title: const Text('파트너 알림/문의'), actions: [
            IconButton(
                tooltip: '알림 수신 설정',
                onPressed: _allowed
                    ? () => openCommunicationPreferences(context, _api)
                    : null,
                icon: const Icon(Icons.notifications_outlined))
          ]),
          body: !_allowed
              ? const Center(child: Text('현재 매장의 점주 권한을 확인해 주세요.'))
              : RefreshIndicator(
                  onRefresh: () => _refresh(force: true),
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    SegmentedButton<String>(
                        segments: [
                          const ButtonSegment(
                              value: 'notices', label: Text('공지사항')),
                          ButtonSegment(
                              value: 'inquiries',
                              label: Text(
                                  '문의 ${_summary['inquiry_total_count'] ?? ''}'))
                        ],
                        selected: {
                          _tab
                        },
                        onSelectionChanged: _writing
                            ? null
                            : (value) {
                                _category = '';
                                _navigate(value.first);
                              }),
                    const SizedBox(height: 14),
                    Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.icon(
                            onPressed: _writing ? null : () => _compose(),
                            icon: const Icon(Icons.add_comment_outlined),
                            label: const Text('문의하기'))),
                    if (_selected != null)
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                              onPressed:
                                  _writing ? null : () => _navigate(_tab),
                              icon: const Icon(Icons.arrow_back),
                              label: const Text('목록으로'))),
                    if (_error != null)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text('$_error',
                              style:
                                  const TextStyle(color: PartnerDesign.red))),
                    if (_loading) const LinearProgressIndicator(),
                    if (_selected == null)
                      ..._list()
                    else if (_tab == 'notices' && _detail['item'] != null)
                      _noticeArticle(communicationMap(_detail['item']))
                    else if (_tab == 'inquiries')
                      ..._thread(),
                    if (_tab == 'notices' &&
                        _selected != null &&
                        _detail['next_notice'] != null)
                      TextButton(
                          onPressed: () => _navigate('notices',
                              '${communicationMap(_detail['next_notice'])['id']}'),
                          child: Text(
                              '다음 공지 · ${communicationMap(_detail['next_notice'])['title']}')),
                    const SizedBox(height: 24),
                  ]))));
}

class _InquiryForm extends StatefulWidget {
  const _InquiryForm(
      {required this.api,
      required this.initial,
      required this.notice,
      required this.changed});
  final CommunicationApi api;
  final Map<String, dynamic> initial;
  final Map<String, dynamic>? notice;
  final ValueChanged<Map<String, dynamic>> changed;
  @override
  State<_InquiryForm> createState() => _InquiryFormState();
}

class _InquiryFormState extends State<_InquiryForm> {
  late final _title =
      TextEditingController(text: '${widget.initial['title'] ?? ''}');
  late final _body =
      TextEditingController(text: '${widget.initial['body'] ?? ''}');
  late String _category = '${widget.initial['category']}';
  late final List<Map<String, dynamic>> _files =
      communicationRows(widget.initial['files']);
  bool _busy = false;
  String? _error;
  void _remember() => widget.changed({
        'category': _category,
        'title': _title.text,
        'body': _body.text,
        'files': _files
      });
  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _photos() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final selected = await ImagePicker().pickMultiImage();
      if (selected.length + _files.length > 3) {
        throw const FormatException('사진은 최대 3장까지 첨부할 수 있습니다.');
      }
      for (final file in selected) {
        final name = file.name.toLowerCase();
        final mime = name.endsWith('.png')
            ? 'image/png'
            : name.endsWith('.webp')
                ? 'image/webp'
                : name.endsWith('.jpg') || name.endsWith('.jpeg')
                    ? 'image/jpeg'
                    : '';
        final uploaded =
            await widget.api.upload(await file.readAsBytes(), file.name, mime);
        if (!mounted) return;
        setState(() => _files.add(uploaded));
        _remember();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty ||
        _title.text.trim().runes.length > 80 ||
        _body.text.trim().isEmpty ||
        _body.text.trim().runes.length > 2000) {
      setState(() => _error = '제목은 1~80자, 내용은 1~2,000자로 입력해 주세요.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response =
          await widget.api.request('inquiries', method: 'POST', body: {
        'category': _category,
        'title': _title.text,
        'body': _body.text,
        if (widget.notice != null) 'notice_id': widget.notice!['id'],
        'attachment_ids': _files.map((e) => e['id']).toList()
      });
      if (mounted) {
        Navigator.of(context)
            .pop('${communicationMap(response['item'])['id']}');
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !_busy,
      child: Scaffold(
          appBar: AppBar(title: const Text('문의하기')),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            if (widget.notice != null)
              Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text('관련 공지 · ${widget.notice!['title']}')),
            DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: '문의 유형'),
                items: [
                  for (final e in inquiryCategories.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value))
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        setState(() => _category = value!);
                        _remember();
                      }),
            const SizedBox(height: 16),
            TextField(
                controller: _title,
                enabled: !_busy,
                decoration: const InputDecoration(labelText: '제목 (80자 이내)'),
                onChanged: (_) => _remember()),
            const SizedBox(height: 16),
            TextField(
                controller: _body,
                enabled: !_busy,
                minLines: 6,
                maxLines: 12,
                decoration:
                    const InputDecoration(labelText: '문의 내용 (2,000자 이내)'),
                onChanged: (_) => _remember()),
            const SizedBox(height: 16),
            Text('사진 ${_files.length}/3장 · JPG·PNG·WEBP · 장당 10MiB'),
            for (final file in _files)
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${file['filename']}'),
                  onTap: () =>
                      openCommunicationPhoto(context, widget.api, file),
                  trailing: IconButton(
                      tooltip: '사진 제거',
                      onPressed: _busy
                          ? null
                          : () {
                              setState(() => _files.remove(file));
                              _remember();
                              unawaited(widget.api
                                  .request('attachments/${file['id']}',
                                      method: 'DELETE')
                                  .catchError((_) => <String, dynamic>{}));
                            },
                      icon: const Icon(Icons.close))),
            OutlinedButton.icon(
                onPressed: _busy || _files.length >= 3 ? null : _photos,
                icon: const Icon(Icons.photo_outlined),
                label: const Text('사진 추가')),
            if (_busy)
              const Padding(
                  padding: EdgeInsets.all(12),
                  child: LinearProgressIndicator()),
            if (_error != null)
              Text('$_error', style: const TextStyle(color: PartnerDesign.red)),
            const SizedBox(height: 16),
            const Text('뒤로 가도 이 화면에서 작성 중인 내용은 유지됩니다. 화면을 종료하면 초기화됩니다.',
                style: TextStyle(fontSize: 12, color: PartnerDesign.muted)),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: _busy ? null : _submit,
                child: Text(_busy ? '처리 중…' : '문의 접수하기')),
          ])));
}

Future<void> openCommunicationPhoto(BuildContext context, CommunicationApi api,
    Map<String, dynamic> file) async {
  try {
    final result = await api.request('attachments/${file['id']}/download',
        method: 'POST', body: {});
    final uri = Uri.parse('${result['download_url']}');
    if (uri.scheme != 'https' || !uri.host.endsWith('.amazonaws.com')) {
      throw const FormatException('사진 주소를 확인하지 못했습니다.');
    }
    if (!context.mounted) return;
    await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text('${file['filename']}'),
                content: InteractiveViewer(
                    child: Image.network(uri.toString(),
                        errorBuilder: (_, __, ___) =>
                            const Text('사진을 불러오지 못했습니다. 다시 열어 주세요.'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('닫기'))
                ]));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

Future<void> openCommunicationPreferences(
    BuildContext context, CommunicationApi api) async {
  try {
    final loaded = await api.request('preferences');
    var item = communicationMap(loaded['item']);
    var busy = false;
    String? error;
    if (!context.mounted) return;
    await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                    title: const Text('파트너 알림 수신'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text(
                          '공지와 문의 답변을 앱 푸시로 받을 수 있습니다. 수신을 꺼도 공지·문의 내역은 언제든 확인할 수 있어요.'),
                      for (final e in {
                        'notice_push_enabled': '공지 알림',
                        'inquiry_reply_push_enabled': '문의 답변 알림'
                      }.entries)
                        SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(e.value),
                            value: item[e.key] == true,
                            onChanged: busy
                                ? null
                                : (value) async {
                                    update(() {
                                      busy = true;
                                      error = null;
                                    });
                                    try {
                                      final saved = await api.request(
                                          'preferences',
                                          method: 'PATCH',
                                          body: {
                                            e.key: value,
                                            'policy_version': 'v1'
                                          });
                                      if (context.mounted) {
                                        update(() => item =
                                            communicationMap(saved['item']));
                                      }
                                    } catch (e) {
                                      if (context.mounted) {
                                        update(() => error = '$e');
                                      }
                                    } finally {
                                      if (context.mounted) {
                                        update(() => busy = false);
                                      }
                                    }
                                  }),
                      if (error != null)
                        Text(error!,
                            style: const TextStyle(color: PartnerDesign.red)),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: busy ? null : () => Navigator.pop(context),
                          child: const Text('닫기'))
                    ])));
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}
