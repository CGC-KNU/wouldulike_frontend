import 'dart:async';
import 'package:flutter/material.dart';
import '../communication_api.dart';
import '../communication_page.dart';
import '../partner_api_client.dart';
import '../partner_access_controller.dart';
import '../partner_design.dart';

class PartnerCommunicationEntry extends StatefulWidget {
  const PartnerCommunicationEntry(
      {super.key, required this.restaurantId, required this.access});
  final int restaurantId;
  final PartnerAccessController access;
  @override
  State<PartnerCommunicationEntry> createState() =>
      _PartnerCommunicationEntryState();
}

class _PartnerCommunicationEntryState extends State<PartnerCommunicationEntry>
    with WidgetsBindingObserver {
  late final _api = CommunicationApi(widget.restaurantId);
  late final _userId = widget.access.userId;
  Map<String, dynamic> _summary = {};
  String? _error;
  Timer? _timer;
  bool _running = false, _foreground = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.access.addListener(_accessChanged);
    unawaited(_load());
    _timer =
        Timer.periodic(const Duration(seconds: 60), (_) => unawaited(_load()));
  }

  void _accessChanged() {
    if (mounted) {
      setState(() {
        if (!widget.access.isOwner || widget.access.userId != _userId) {
          _summary = {};
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.access.removeListener(_accessChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (_running ||
        !_foreground ||
        !widget.access.isOwner ||
        widget.access.userId != _userId) {
      return;
    }
    _running = true;
    try {
      final data = await _api.request('summary');
      if (mounted && widget.access.isOwner && widget.access.userId == _userId) {
        setState(() {
          _summary = data;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted &&
          e is PartnerApiException &&
          [401, 403, 404].contains(e.status)) {
        setState(() => _summary = {});
      }
      if (mounted) setState(() => _error = '소식을 불러오지 못했습니다.');
    } finally {
      _running = false;
    }
  }

  Future<void> _open(String tab, [String? id]) async {
    if (!await widget.access.check(quiet: true) || !mounted) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => PartnerCommunicationPage(
            access: widget.access,
            restaurantId: widget.restaurantId,
            initialTab: tab,
            initialId: id)));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isOwner || widget.access.userId != _userId) {
      return const SizedBox.shrink();
    }
    final latest = communicationMap(_summary['latest_notice']);
    return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PartnerPanel(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              Row(children: [
                const Icon(Icons.campaign_outlined,
                    size: 18, color: PartnerDesign.navy),
                const SizedBox(width: 8),
                const Expanded(
                    child: Text('파트너 알림/문의',
                        style: TextStyle(fontWeight: FontWeight.w700))),
                if ((_summary['notice_unread_count'] as num? ?? 0) > 0)
                  PartnerBadge('${_summary['notice_unread_count']}',
                      color: PartnerDesign.navy, background: PartnerDesign.tint)
              ]),
              if (latest.isNotEmpty)
                TextButton(
                    style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: EdgeInsets.zero),
                    onPressed: () => _open('notices', '${latest['id']}'),
                    child: Text(
                        '${latest['is_pinned'] == true ? '중요 · ' : ''}${latest['title']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis)),
              if (_error != null)
                Row(children: [
                  Expanded(
                      child: Text(_error!,
                          style: const TextStyle(
                              fontSize: 12, color: PartnerDesign.muted))),
                  TextButton(onPressed: _load, child: const Text('다시 시도'))
                ]),
              Wrap(spacing: 8, children: [
                TextButton(
                    onPressed: () => _open('notices'),
                    child: const Text('공지 전체 보기')),
                TextButton(
                    onPressed: () => _open('inquiries'),
                    child: Text(
                        '문의 내역${(_summary['inquiry_with_new_reply_count'] as num? ?? 0) > 0 ? ' · 새 답변 ${_summary['inquiry_with_new_reply_count']}건' : ''}'))
              ]),
            ])));
  }
}
