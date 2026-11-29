import 'package:flutter/material.dart';

import 'partner_access_controller.dart';
import 'partner_design.dart';
import 'partner_members_api.dart';

/// 직원 관리 — 이 매장에 붙은 계정을 보고 직원을 내보내거나 다시 허용한다. **사장님만** 연다.
///
/// 매장에 처음 붙은 계정이 사장님이고 그다음부터는 직원이다(백엔드 OwnerProfile.attach).
/// 내보낸 직원은 매장 PIN 을 알아도 다시 못 들어오고, '다시 허용'하면 PIN 으로 직원으로 다시 붙는다.
class PartnerMembersPage extends StatefulWidget {
  const PartnerMembersPage({
    super.key,
    required this.store,
    this.api = const PartnerMembersApi(),
  });

  final PartnerStore store;
  final PartnerMembersApi api;

  @override
  State<PartnerMembersPage> createState() => _PartnerMembersPageState();
}

class _PartnerMembersPageState extends State<PartnerMembersPage> {
  PartnerMembers? _data;
  String? _error;
  bool _loading = true;
  int? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.api.members(widget.store.id);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is PartnerMembersException ? e.message : '불러오지 못했어요.';
        _loading = false;
      });
    }
  }

  Future<void> _act(PartnerMember m, {required bool remove}) async {
    if (remove) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('직원을 내보낼까요?'),
          content: Text('${_name(m)} 님은 이 매장의 파트너 모드를 더 쓸 수 없어요.\n'
              '매장 PIN을 알아도 다시 들어올 수 없고, 아래 \'내보낸 계정\'에서 다시 허용할 수 있어요.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(c).pop(false),
                child: const Text('취소')),
            TextButton(
                onPressed: () => Navigator.of(c).pop(true),
                child: const Text('내보내기',
                    style: TextStyle(color: PartnerDesign.red))),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busyId = m.id);
    try {
      if (remove) {
        await widget.api.remove(m.id);
      } else {
        await widget.api.allow(m.id);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(remove
              ? '${_name(m)} 님을 내보냈어요.'
              : '${_name(m)} 님이 매장 PIN으로 다시 들어올 수 있어요.')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(e is PartnerMembersException ? e.message : '처리하지 못했어요.')));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  static String _name(PartnerMember m) =>
      m.nickname.isNotEmpty ? m.nickname : '계정 ${m.id}';

  static String _date(DateTime? d) => d == null
      ? ''
      : '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: PartnerDesign.theme,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('직원 관리',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              Text(widget.store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11,
                      color: PartnerDesign.muted,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          shape: const Border(bottom: BorderSide(color: PartnerDesign.border)),
        ),
        body: RefreshIndicator(onRefresh: _load, child: _buildBody()),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _data == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _data == null) {
      return ListView(padding: const EdgeInsets.all(20), children: [
        PartnerEmpty(_error!, icon: Icons.error_outline),
        Center(child: TextButton(onPressed: _load, child: const Text('다시 시도'))),
      ]);
    }
    final data = _data!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            '매장 PIN으로 처음 들어온 계정이 사장님이고, 그다음부터는 직원이에요. '
            '직원 내보내기는 사장님만 할 수 있어요.',
            style: TextStyle(fontSize: 12.5, color: PartnerDesign.muted),
          ),
        ),
        PartnerPanel(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (var i = 0; i < data.members.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: PartnerDesign.border),
              _memberTile(data.members[i]),
            ],
            if (data.members.isEmpty)
              const PartnerEmpty('연결된 계정이 없어요.', icon: Icons.group_outlined),
          ]),
        ),
        if (data.removed.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 24, 4, 8),
            child: Text('내보낸 계정',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: PartnerDesign.ink)),
          ),
          PartnerPanel(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (var i = 0; i < data.removed.length; i++) ...[
                if (i > 0)
                  const Divider(height: 1, color: PartnerDesign.border),
                _removedTile(data.removed[i]),
              ],
            ]),
          ),
        ],
      ],
    );
  }

  Widget _memberTile(PartnerMember m) {
    final busy = _busyId == m.id;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: m.isOwner ? PartnerDesign.navy : PartnerDesign.tint,
        child: Icon(m.isOwner ? Icons.star_rounded : Icons.person_outline,
            color: m.isOwner ? Colors.white : PartnerDesign.navy, size: 20),
      ),
      title: Row(children: [
        Flexible(
            child: Text(_name(m),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700))),
        const SizedBox(width: 6),
        PartnerBadge(m.isOwner ? '사장님' : '직원',
            color: m.isOwner ? Colors.white : PartnerDesign.navy,
            background:
                m.isOwner ? PartnerDesign.periwinkle : PartnerDesign.tint),
        if (m.isMe) ...[
          const SizedBox(width: 4),
          const PartnerBadge('나'),
        ],
      ]),
      subtitle: Text('${_date(m.joinedAt)} 연결',
          style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
      trailing: m.isOwner || m.isMe
          ? null
          : busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : TextButton(
                  onPressed:
                      _busyId == null ? () => _act(m, remove: true) : null,
                  child: const Text('내보내기',
                      style: TextStyle(color: PartnerDesign.red)),
                ),
    );
  }

  Widget _removedTile(PartnerMember m) {
    final busy = _busyId == m.id;
    return ListTile(
      leading: const CircleAvatar(
        backgroundColor: PartnerDesign.tint,
        child: Icon(Icons.block, color: PartnerDesign.muted, size: 20),
      ),
      title: Text(_name(m),
          style: const TextStyle(fontSize: 14, color: PartnerDesign.muted)),
      subtitle: Text('${_date(m.removedAt)} 내보냄',
          style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
      trailing: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2))
          : TextButton(
              onPressed: _busyId == null ? () => _act(m, remove: false) : null,
              child: const Text('다시 허용'),
            ),
    );
  }
}
