import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/analytics_events.dart';
import '../utils/analytics_logger.dart';
import 'partner_access_controller.dart';
import 'partner_design.dart';
import 'partner_login_api.dart';

/// 파트너 모드 로그인 — 매장 이름을 찾아 고르고 매장 PIN 4자리를 넣는다.
///
/// 웹 대시보드의 점주 인증 화면(/auth/verify-pin)을 옮겼다. 앱에서는 이미 로그인돼 있어서
/// 카카오 로그인 단계·관리자 접속·대시보드 토큰 저장은 뺐다. 성공하면 `true` 로 닫힌다.
class PartnerLoginScreen extends StatefulWidget {
  const PartnerLoginScreen({
    super.key,
    this.api = const PartnerLoginApi(),
    this.onInquiry,
  });

  final PartnerLoginApi api;

  /// 'PIN 을 모르시면' 안내의 1대1 문의. null 이면 문의 링크를 숨긴다.
  final VoidCallback? onInquiry;

  @override
  State<PartnerLoginScreen> createState() => _PartnerLoginScreenState();
}

class _PartnerLoginScreenState extends State<PartnerLoginScreen> {
  final _queryController = TextEditingController();
  final _pinController = TextEditingController();
  Timer? _debounce;
  int _searchSeq = 0;

  List<PartnerStore> _results = const [];
  PartnerStore? _selected;
  bool _searching = false;
  bool _searchFailed = false;
  bool _verifying = false;
  String? _error;

  String get _query => _queryController.text.trim();
  bool get _canSubmit =>
      _selected != null && _pinController.text.length == 4 && !_verifying;

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    _pinController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    final seq = ++_searchSeq;
    if (_query.length < PartnerLoginApi.minQueryLength) {
      setState(() {
        _results = const [];
        _searching = false;
        _searchFailed = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      List<PartnerStore> found = const [];
      var failed = false;
      try {
        found = await widget.api.searchStores(_query);
      } catch (_) {
        failed = true;
      }
      // 늦게 온 예전 검색 결과가 새 결과를 덮지 않게 한다.
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = found;
        _searchFailed = failed;
        _searching = false;
      });
    });
  }

  void _select(PartnerStore store) {
    _debounce?.cancel();
    _searchSeq++;
    setState(() {
      _selected = store;
      _results = const [];
      _searching = false;
      _error = null;
      _queryController.clear();
      _pinController.clear();
    });
  }

  void _clearSelection() {
    setState(() {
      _selected = null;
      _error = null;
      _pinController.clear();
    });
  }

  Future<void> _submit() async {
    final store = _selected;
    if (store == null || !_canSubmit) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _verifying = true;
      _error = null;
    });
    PartnerPinResult result;
    try {
      result = await widget.api.verifyPin(store.id, _pinController.text);
    } catch (_) {
      result = const PartnerPinResult(
          PartnerPinOutcome.failed, '확인하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
    AnalyticsLogger.logEvent(
      AnalyticsEvents.partnerPinLogin,
      parameters: {AnalyticsEvents.paramResult: result.outcome.name},
    );
    if (!mounted) return;
    if (result.outcome == PartnerPinOutcome.success) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _verifying = false;
      _error = result.message;
      _pinController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: PartnerDesign.theme,
      child: Scaffold(
        backgroundColor: PartnerDesign.background,
        appBar: AppBar(
          backgroundColor: PartnerDesign.background,
          leading: IconButton(
            tooltip: '닫기',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const Text(
                '파트너 모드 로그인',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: PartnerDesign.navy,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '매장을 찾아 고르고 4자리 PIN을 입력하세요',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: PartnerDesign.muted),
              ),
              const SizedBox(height: 28),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0F111827),
                      blurRadius: 12,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _FieldLabel('매장 선택'),
                    if (_selected != null)
                      _buildSelectedStore(_selected!)
                    else
                      _buildSearch(),
                    if (_selected != null) ...[
                      const SizedBox(height: 20),
                      const _FieldLabel('4자리 PIN'),
                      _buildPinField(),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        style: const TextStyle(
                            fontSize: 12.5, color: PartnerDesign.red),
                      ),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 50,
                      child: FilledButton(
                        onPressed: _canSubmit ? _submit : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: PartnerDesign.periwinkle,
                          disabledBackgroundColor:
                              PartnerDesign.periwinkle.withValues(alpha: 0.4),
                          foregroundColor: Colors.white,
                          disabledForegroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: Text(_verifying ? '확인 중...' : '로그인'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'PIN을 모르시면 담당자에게 말씀해 주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: PartnerDesign.muted),
              ),
              if (widget.onInquiry != null)
                Center(
                  child: TextButton(
                    onPressed: widget.onInquiry,
                    child: const Text(
                      '카카오톡 1대1 문의',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: PartnerDesign.navy,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedStore(PartnerStore store) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
      decoration: BoxDecoration(
        color: PartnerDesign.periwinkle.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PartnerDesign.periwinkle),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              store.name,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: PartnerDesign.navy,
              ),
            ),
          ),
          TextButton(
            onPressed: _verifying ? null : _clearSelection,
            child: const Text(
              '변경',
              style: TextStyle(fontSize: 12.5, color: PartnerDesign.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch() {
    final query = _query;
    String? hint;
    if (query.length == 1) {
      hint = '매장 이름을 두 글자 이상 입력해 주세요.';
    } else if (query.length >= PartnerLoginApi.minQueryLength && !_searching) {
      if (_searchFailed) {
        hint = '검색하지 못했어요. 잠시 후 다시 시도해 주세요.';
      } else if (_results.isEmpty) {
        hint = '검색 결과가 없어요.';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _queryController,
          onChanged: _onQueryChanged,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '매장 이름 두 글자 이상',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint,
              style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
        ],
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: PartnerDesign.border),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < _results.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, color: PartnerDesign.tint),
                  Material(
                    color: Colors.white,
                    child: InkWell(
                      onTap: () => _select(_results[i]),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 13),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _results[i].name,
                            style: const TextStyle(
                                fontSize: 14, color: PartnerDesign.ink),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPinField() {
    return TextField(
      controller: _pinController,
      autofocus: true,
      obscureText: true,
      obscuringCharacter: '•',
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      maxLength: 4,
      enabled: !_verifying,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      style: const TextStyle(
        fontSize: 22,
        letterSpacing: 12,
        fontWeight: FontWeight.w700,
      ),
      decoration: const InputDecoration(
        hintText: '• • • •',
        counterText: '',
      ),
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _submit(),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF374151),
        ),
      ),
    );
  }
}
