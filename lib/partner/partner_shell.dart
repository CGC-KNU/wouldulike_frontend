import 'dart:async';
import 'package:flutter/material.dart';
import '../data/campus_options.dart';
import 'partner_access_controller.dart';
import 'partner_api_client.dart';
import 'partner_members_api.dart';
import 'partner_members_page.dart';
import 'partner_pages.dart';
import 'partner_design.dart';
import 'widgets/partner_mode_toggle.dart';

class PartnerShell extends StatefulWidget {
  const PartnerShell(
      {super.key,
      required this.access,
      this.membersApi = const PartnerMembersApi()});
  final PartnerAccessController access;

  /// 모든 매장 계정의 매장 목록과 직원 관리 요청.
  final PartnerMembersApi membersApi;
  @override
  State<PartnerShell> createState() => PartnerShellState();
}

class PartnerShellState extends State<PartnerShell> {
  PartnerStore? _store;
  PartnerStore? _previousStore;
  PartnerSection _section = PartnerSection.home;
  int _storeGeneration = 0;
  bool _leaving = false;
  bool _closing = false;
  Future<bool>? _exitConfirmation;
  final _pageKey = GlobalKey<PartnerPageState>();
  @override
  void initState() {
    super.initState();
    // 모든 매장 계정은 붙은 매장이 하나여도 드롭다운에서 고르게 첫 화면(매장 선택)에서 시작한다.
    if (widget.access.stores.length == 1 && !widget.access.allAccess) {
      _store = widget.access.stores.single;
    }
    widget.access.addListener(_accessChanged);
  }

  void _accessChanged() {
    if (!mounted) return;
    final access = widget.access;
    if ([
      PartnerAccess.nonOwner,
      PartnerAccess.signedOut,
      PartnerAccess.unavailable
    ].contains(access.state)) {
      if (_closing) return;
      setState(() => _closing = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final own = ModalRoute.of(context);
        Navigator.of(context).popUntil((route) => route == own);
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }
    if (access.isOwner &&
        !access.allAccess &&
        _store != null &&
        !access.stores.any((s) => s.id == _store!.id)) {
      _store = null;
      _storeGeneration++;
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.access.removeListener(_accessChanged);
    super.dispose();
  }

  Future<void> _back() async {
    final previous = _previousStore;
    if (_store == null &&
        previous != null &&
        widget.access.isOwner &&
        _canOpen(previous)) {
      setState(() {
        _store = previous;
        _previousStore = null;
        _section = PartnerSection.home;
        _storeGeneration++;
      });
      return;
    }
    await _leave();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    final ok = await confirmExit();
    _leaving = false;
    if (ok && mounted) {
      setState(() => _closing = true);
      Navigator.of(context).pop();
    }
  }

  Future<bool> confirmExit() async {
    final pending = _exitConfirmation;
    if (pending != null) return pending;
    final confirmation =
        _pageKey.currentState?.confirmDiscard() ?? Future.value(true);
    _exitConfirmation = confirmation;
    try {
      return await confirmation;
    } finally {
      if (identical(_exitConfirmation, confirmation)) _exitConfirmation = null;
    }
  }

  Future<void> _choose(PartnerStore store) async {
    final ok =
        await (_pageKey.currentState?.confirmDiscard() ?? Future.value(true));
    if (!ok || !await widget.access.check() || !mounted) return;
    if (!_canOpen(store)) return;
    setState(() {
      _store = store;
      _previousStore = null;
      _section = PartnerSection.home;
      _storeGeneration++;
    });
  }

  /// 붙은 매장이거나, 모든 매장 계정이면 어느 매장이든.
  bool _canOpen(PartnerStore store) =>
      widget.access.allAccess ||
      widget.access.stores.any((s) => s.id == store.id);

  /// 직원 관리는 그 매장의 사장님(또는 모든 매장 계정)만.
  bool _canManageMembers(PartnerStore store) {
    if (widget.access.allAccess) return true;
    final mine = widget.access.stores.where((s) => s.id == store.id);
    return mine.isNotEmpty && mine.first.isStoreOwner;
  }

  Future<void> _openMembers() async {
    final store = _store;
    if (store == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'partner.members'),
        builder: (_) =>
            PartnerMembersPage(store: store, api: widget.membersApi)));
  }

  Future<Map<String, dynamic>> _request(String route,
      {String method = 'GET', Map<String, dynamic>? body}) async {
    final store = _store;
    final generation = _storeGeneration;
    final user = widget.access.userId;
    final accessGeneration = widget.access.generation;
    if (store == null || !widget.access.isOwner) {
      throw Exception('권한을 확인하고 있습니다.');
    }
    try {
      final result = await PartnerApiClient()
          .request(route, restaurantId: store.id, method: method, body: body);
      if (!mounted ||
          generation != _storeGeneration ||
          user != widget.access.userId ||
          accessGeneration != widget.access.generation ||
          !widget.access.isOwner) {
        throw Exception('매장 정보가 변경되었습니다.');
      }
      return result;
    } on PartnerApiException catch (e) {
      if (e.status == 403) {
        final valid = await widget.access.check();
        if (valid && widget.access.stores.any((s) => s.id == store.id)) {
          widget.access.clear();
        }
      } else if (e.code == 'owner_mode_disabled' ||
          e.code == 'store_context_mismatch') {
        widget.access.clear();
        unawaited(widget.access.check());
      }
      rethrow;
    }
  }

  Future<void> _selectSection(PartnerSection section) async {
    if (section == _section) return;
    if (!await (_pageKey.currentState?.confirmDiscard() ??
            Future.value(true)) ||
        !mounted) {
      return;
    }
    setState(() {
      _section = section;
      _storeGeneration++;
    });
  }

  @override
  Widget build(BuildContext context) =>
      Theme(data: PartnerDesign.theme, child: Builder(builder: _buildShell));

  Widget _buildShell(BuildContext context) {
    final access = widget.access;
    return PopScope(
      canPop: _closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          toolbarHeight: 56 +
              (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 40) *
                  2,
          titleSpacing: 16,
          bottom: _section == PartnerSection.home || _store == null
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(56),
                  child: PartnerModeToggle(
                    partnerMode: true,
                    onChanged:
                        access.isOwner ? (_) => unawaited(_leave()) : null,
                  ),
                )
              : null,
          title:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('우주라이크 파트너',
                style: TextStyle(
                    fontSize: 10,
                    color: PartnerDesign.muted,
                    fontWeight: FontWeight.w600)),
            Text(_store?.name ?? '내 매장 선택',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ]),
          shape: const Border(bottom: BorderSide(color: PartnerDesign.border)),
          actions: [
            if (_store != null && _canManageMembers(_store!))
              IconButton(
                  tooltip: '직원 관리',
                  icon: const Icon(Icons.group_outlined),
                  onPressed: () => unawaited(_openMembers())),
            if (_store != null &&
                (access.stores.length > 1 || access.allAccess))
              IconButton(
                  tooltip: '매장 변경',
                  icon: const Icon(Icons.storefront),
                  onPressed: () async {
                    if (!await (_pageKey.currentState?.confirmDiscard() ??
                            Future.value(true)) ||
                        !mounted) {
                      return;
                    }
                    setState(() {
                      _previousStore = _store;
                      _store = null;
                      _storeGeneration++;
                    });
                  })
          ],
        ),
        body: Stack(children: [
          ExcludeSemantics(
              excluding: !access.isOwner,
              child: IgnorePointer(
                ignoring: !access.isOwner,
                child: _store == null
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 600),
                            child: ListView(
                                padding: const EdgeInsets.all(20),
                                children: [
                                  if (access.allAccess)
                                    _AdminStorePicker(
                                        api: widget.membersApi,
                                        onChoose: _choose),
                                  if (access.allAccess && access.stores.isEmpty)
                                    const SizedBox.shrink()
                                  else
                                    const Padding(
                                        padding: EdgeInsets.only(
                                            top: 12, bottom: 24),
                                        child: Text('관리할 매장을 선택해 주세요.',
                                            style: TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w700,
                                                color: PartnerDesign.navy))),
                                  ...access.stores.map((s) => Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 12),
                                      child: PartnerPanel(
                                          child: ListTile(
                                              leading: const CircleAvatar(
                                                  backgroundColor:
                                                      PartnerDesign.tint,
                                                  child: Icon(
                                                      Icons.storefront_outlined,
                                                      color:
                                                          PartnerDesign.navy)),
                                              title: Text(s.name),
                                              subtitle: Text('매장 ${s.id}'),
                                              trailing: const Icon(
                                                  Icons.chevron_right),
                                              onTap: () => _choose(s)))))
                                ])))
                    : PartnerPage(
                        key: _pageKey,
                        section: _section,
                        onStoreSectionChanged:
                            access.isOwner ? _selectSection : null,
                        scope:
                            '${access.userId}:${_store!.id}:$_storeGeneration',
                        request: _request,
                        access: access),
              )),
          if (!access.isOwner)
            const Positioned.fill(
                child: ColoredBox(
                    color: Colors.white,
                    child: Center(child: CircularProgressIndicator()))),
        ]),
        bottomNavigationBar: _store == null
            ? null
            : PartnerNavigation(
                selected: _section,
                onSelected: access.isOwner ? _selectSection : null),
      ),
    );
  }
}

/// 모든 매장 계정(서버 PartnerAllAccess)의 관리자 진입 — 대학가를 먼저 고르고, 그 대학가의 매장을 골라 들어간다.
///
/// 드롭다운은 앱 식당 탭의 대학가 드롭다운과 같은 모양(흰 카드 메뉴 · 고른 항목 인디고 + 체크)이다.
class _AdminStorePicker extends StatefulWidget {
  const _AdminStorePicker({required this.api, required this.onChoose});
  final PartnerMembersApi api;
  final Future<void> Function(PartnerStore store) onChoose;

  @override
  State<_AdminStorePicker> createState() => _AdminStorePickerState();
}

class _AdminStorePickerState extends State<_AdminStorePicker> {
  static const _all = kCampusFilterAll;

  /// 대학가를 모르는 매장(서버 campus 가 비어 있음)을 묶는 값.
  static const _unknown = '기타';
  static const _accent = Color(0xFF4F46E5);

  List<PartnerStore>? _stores;
  String _campus = _all;
  PartnerStore? _selected;
  bool _failed = false;
  bool _entering = false;

  /// 매장 이름 검색 — 고른 대학가 안에서 매장 드롭다운을 좁힌다.
  final _search = TextEditingController();
  String get _query => _search.text.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final stores = await widget.api.allStores();
      if (mounted) setState(() => _stores = stores);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  static String _campusOf(PartnerStore s) =>
      isKnownCampus(s.campus) ? s.campus : _unknown;

  List<String> get _campusOptions {
    final stores = _stores ?? const <PartnerStore>[];
    return [
      _all,
      ...kCampusOptions,
      if (stores.any((s) => _campusOf(s) == _unknown)) _unknown,
    ];
  }

  int _countIn(String campus) {
    final stores = _stores ?? const <PartnerStore>[];
    return campus == _all
        ? stores.length
        : stores.where((s) => _campusOf(s) == campus).length;
  }

  List<PartnerStore> get _visibleStores {
    final stores = _stores ?? const <PartnerStore>[];
    final q = _query;
    return stores
        .where((s) => _campus == _all || _campusOf(s) == _campus)
        .where((s) => q.isEmpty || s.name.toLowerCase().contains(q))
        .toList();
  }

  void _pickCampus(String campus) {
    setState(() {
      _campus = campus;
      // 고른 매장이 새 대학가에 없으면 비운다.
      if (_selected != null &&
          campus != _all &&
          _campusOf(_selected!) != campus) {
        _selected = null;
      }
    });
  }

  Future<void> _enter() async {
    final store = _selected;
    if (store == null || _entering) return;
    setState(() => _entering = true);
    try {
      await widget.onChoose(store);
    } finally {
      if (mounted) setState(() => _entering = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stores = _stores;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: PartnerPanel(
        child: LayoutBuilder(
          builder: (context, c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(children: [
                Icon(Icons.admin_panel_settings_outlined,
                    size: 18, color: PartnerDesign.navy),
                SizedBox(width: 6),
                Text('관리자 · 모든 매장',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: PartnerDesign.navy)),
              ]),
              const SizedBox(height: 4),
              const Text('대학가를 고르고, 이름으로 찾아 들어갈 매장을 골라 주세요.',
                  style: TextStyle(fontSize: 12, color: PartnerDesign.muted)),
              const SizedBox(height: 14),
              if (stores == null && !_failed)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator()))
              else if (_failed)
                Row(children: [
                  const Expanded(
                      child: Text('매장 목록을 불러오지 못했어요.',
                          style: TextStyle(
                              fontSize: 12.5, color: PartnerDesign.red))),
                  TextButton(onPressed: _load, child: const Text('다시 시도')),
                ])
              else ...[
                _label('대학가'),
                _menu<String>(
                  width: c.maxWidth,
                  fieldKey: const ValueKey('admin-campus-field'),
                  text: _campus == _all ? '전체 대학가' : _campus,
                  icon: Icons.school_outlined,
                  selected: _campus,
                  options: _campusOptions,
                  itemLabel: (v) =>
                      '${v == _all ? '전체 대학가' : v} · ${_countIn(v)}곳',
                  onSelected: _pickCampus,
                ),
                const SizedBox(height: 12),
                _label('매장'),
                TextField(
                  key: const ValueKey('admin-store-search'),
                  controller: _search,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: '매장 이름 검색',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '검색어 지우기',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                _menu<PartnerStore>(
                  width: c.maxWidth,
                  fieldKey: const ValueKey('admin-store-field'),
                  text: _selected?.name,
                  placeholder: _visibleStores.isEmpty
                      ? (_query.isNotEmpty ? '검색 결과가 없어요' : '이 대학가에 매장이 없어요')
                      : _query.isNotEmpty
                          ? '검색 결과 ${_visibleStores.length}곳'
                          : '매장 선택 (${_visibleStores.length}곳)',
                  icon: Icons.storefront_outlined,
                  selected: _selected,
                  options: _visibleStores,
                  itemLabel: (s) => _campus == _all && s.campus.isNotEmpty
                      ? '${s.name} · ${s.campus}'
                      : s.name,
                  onSelected: (s) => setState(() => _selected = s),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: _selected == null || _entering ? null : _enter,
                    style: FilledButton.styleFrom(
                        backgroundColor: PartnerDesign.navy,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12))),
                    child: Text(_entering ? '확인 중...' : '들어가기'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF374151))),
      );

  /// 앱 식당 탭 대학가 드롭다운과 같은 메뉴. 필드는 매장 고르기(StoreSelectField)처럼 테두리 상자.
  Widget _menu<T>({
    required double width,
    required Key fieldKey,
    required String? text,
    String placeholder = '',
    required IconData icon,
    required T? selected,
    required List<T> options,
    required String Function(T) itemLabel,
    required ValueChanged<T> onSelected,
  }) {
    final enabled = options.isNotEmpty;
    final field = Container(
      key: fieldKey,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: enabled ? Colors.white : const Color(0xFFF6F6F6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PartnerDesign.border, width: 1.5),
      ),
      child: Row(children: [
        Icon(icon, size: 18, color: PartnerDesign.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text ?? placeholder,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: text == null ? FontWeight.w500 : FontWeight.w700,
              color: text == null ? const Color(0xFF9A9AA0) : PartnerDesign.ink,
            ),
          ),
        ),
        const Icon(Icons.keyboard_arrow_down_rounded,
            size: 20, color: PartnerDesign.muted),
      ]),
    );
    if (!enabled) return field;
    return PopupMenuButton<T>(
      tooltip: '',
      offset: const Offset(0, 50),
      color: Colors.white,
      elevation: 3,
      position: PopupMenuPosition.over,
      constraints:
          BoxConstraints(minWidth: width, maxWidth: width, maxHeight: 360),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final value in options)
          PopupMenuItem<T>(
            value: value,
            height: 42,
            child: Row(children: [
              Expanded(
                child: Text(
                  itemLabel(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight:
                        value == selected ? FontWeight.w700 : FontWeight.w500,
                    color: value == selected ? _accent : PartnerDesign.ink,
                  ),
                ),
              ),
              if (value == selected)
                const Icon(Icons.check_rounded, size: 18, color: _accent),
            ]),
          ),
      ],
      child: field,
    );
  }
}
