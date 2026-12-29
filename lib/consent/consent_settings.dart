import 'package:flutter/material.dart';

import '../config/screen_ids.dart';
import '../errors/error_views.dart';
import '../onboarding/onboarding_style.dart';
import 'consent_form.dart';
import 'consent_service.dart';

/// MY 의 광고 수신 설정. 서버 스위치가 꺼져 있거나 상태를 모르면 아무것도 그리지 않는다.
class ConsentSettings extends StatefulWidget {
  const ConsentSettings({super.key, required this.titleStyle, this.indent = 0});

  final TextStyle titleStyle;
  final double indent;

  @override
  State<ConsentSettings> createState() => _ConsentSettingsState();
}

class _ConsentSettingsState extends State<ConsentSettings> {
  ConsentState? _state;

  /// 저장 중인 값 — 응답이 오기 전에 스위치를 먼저 옮기고, 실패하면 버린다.
  Map<ConsentItem, bool>? _saving;

  @override
  void initState() {
    super.initState();
    ConsentService.fetch().then((state) {
      if (mounted) setState(() => _state = state);
    });
  }

  bool _isOn(ConsentItem item) => _saving?[item] ?? _state![item].agreed;

  Future<void> _save(
      Map<ConsentItem, bool> items, String Function(String date) message) async {
    if (_saving != null) return;
    setState(() => _saving = items);
    try {
      final saved = await ConsentService.save(items, ConsentSource.my);
      if (!mounted) return;
      setState(() {
        _state = saved;
        _saving = null;
      });
      final date = saved[items.keys.first].dateLabel ?? '';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message('\n($date)'))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = null);
      showErrorSnack(context, e,
          screen: ScreenIds.my, subject: '알림 설정을 저장하지 못했어요');
    }
  }

  void _togglePush() {
    final on = !_isOn(ConsentItem.push);
    final withNight = !on && _isOn(ConsentItem.night);
    _save(
      {ConsentItem.push: on, if (withNight) ConsentItem.night: false},
      (date) =>
          '우주라이크 광고성 정보 수신${withNight ? '(야간 포함)' : ''}${on ? '에 동의했어요' : '을 껐어요'}$date',
    );
  }

  void _toggleNight() {
    final on = !_isOn(ConsentItem.night);
    _save({ConsentItem.night: on},
        (date) => '우주라이크 야간 광고성 정보 수신${on ? '에 동의했어요' : '을 껐어요'}$date');
  }

  Future<void> _openMarketing() async {
    if (_saving != null) return;
    final record = _state![ConsentItem.marketing];
    final on = record.agreed;
    final change = await showMarketingInfo<bool>(
      context,
      note: on
          ? '${record.dateLabel}에 동의했어요. 철회하면 광고성 정보 수신도 함께 꺼져요.'
          : '동의하면 「광고성 정보 수신」을 켤 수 있어요.',
      actions: (context) => [
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          style: on
              ? OnboardingStyle.primaryButton().copyWith(
                  backgroundColor:
                      const WidgetStatePropertyAll(Color(0xFFF3F4F6)),
                  foregroundColor: const WidgetStatePropertyAll(consentInk))
              : OnboardingStyle.primaryButton(),
          child: Text(on ? '동의 철회하기' : '동의하기'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
              foregroundColor: consentSub,
              minimumSize: const Size.fromHeight(48)),
          child: const Text('닫기'),
        ),
      ],
    );
    if (change != true || !mounted) return;
    final push = _isOn(ConsentItem.push), night = _isOn(ConsentItem.night);
    await _save(
      {
        ConsentItem.marketing: !on,
        if (on) ConsentItem.push: false,
        if (on) ConsentItem.night: false,
      },
      (date) => on
          ? '마케팅을 위한 개인정보 이용 동의를 철회했어요$date${push ? '\n광고성 정보 수신${night ? '(야간 포함)' : ''}도 함께 껐어요' : ''}'
          : '마케팅을 위한 개인정보 이용에 동의했어요$date',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null || !state.enabled) return const SizedBox.shrink();
    final marketing = _isOn(ConsentItem.marketing);
    final push = _isOn(ConsentItem.push);
    final marketingRecord = state[ConsentItem.marketing];
    String record(ConsentItem item) {
      final r = state[item];
      return r.date == null
          ? '동의한 적 없음'
          : '${r.dateLabel} ${r.agreed ? '수신 동의' : '수신 거부'}';
    }

    const note = TextStyle(fontSize: 12, height: 1.55, color: consentSub2);
    return Padding(
      padding: EdgeInsets.only(left: widget.indent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row(
            title: '마케팅을 위한 개인정보 이용',
            caption: marketingRecord.date == null
                ? '동의한 적 없음'
                : '${marketingRecord.dateLabel} ${marketingRecord.agreed ? '동의' : '철회'}',
            onTap: _openMarketing,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(marketing ? '동의함' : '동의 안 함',
                    style: const TextStyle(fontSize: 14, color: consentSub)),
                const Icon(Icons.chevron_right, color: Color(0xFF9CA3AF)),
              ],
            ),
          ),
          _switchRow(
            title: '광고성 정보 수신 · 앱 푸시',
            caption: marketing ? '쿠폰·이벤트 소식' : '위 항목에 동의하면 켤 수 있어요',
            on: push,
            onTap: marketing ? _togglePush : null,
          ),
          _switchRow(
            title: '밤 9시 ~ 아침 8시에도 받기',
            caption: push ? null : '광고성 정보 수신을 켜면 고를 수 있어요',
            on: _isOn(ConsentItem.night),
            onTap: push ? _toggleNight : null,
            indent: 16,
          ),
          const SizedBox(height: 4),
          Text('광고성 정보 · ${record(ConsentItem.push)}', style: note),
          Text('야간 · ${record(ConsentItem.night)}', style: note),
        ],
      ),
    );
  }

  Widget _switchRow({
    required String title,
    required bool on,
    String? caption,
    VoidCallback? onTap,
    double indent = 0,
  }) {
    return MergeSemantics(
      child: _row(
        title: title,
        caption: caption,
        indent: indent,
        onTap: onTap,
        trailing: Switch(
          value: on,
          onChanged: onTap == null || _saving != null ? null : (_) => onTap(),
          activeTrackColor: OnboardingStyle.primary,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }

  Widget _row({
    required String title,
    required Widget trailing,
    String? caption,
    VoidCallback? onTap,
    double indent = 0,
  }) {
    return InkWell(
      onTap: _saving == null ? onTap : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsets.fromLTRB(indent, 6, 0, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: onTap == null
                          ? widget.titleStyle
                              .copyWith(color: const Color(0xFFB0B8C1))
                          : widget.titleStyle),
                  if (caption != null)
                    Text(caption,
                        style: const TextStyle(
                            fontSize: 12, height: 1.45, color: consentSub2)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}
