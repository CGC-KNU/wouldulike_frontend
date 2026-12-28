import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:new1/coupon/pin_entry_widgets.dart';
import 'package:new1/services/app_config_service.dart';
import 'package:new1/widgets/short_screen.dart';

/// 매장 PIN 다음에 직원이 스탬프 개수를 누르는 단계(1228).
///
/// 예전에는 손님이 개수를 먼저 고르고 직원은 PIN만 눌러서, 1개를 시키고 4개를 찍는 일이 가능했다.
/// 그래서 PIN을 누른 직원이 폰을 든 채로 개수까지 고르게 순서를 바꿨다.
/// - 미리 골라 둔 개수는 없다. 직원이 눌러야만 버튼이 켜진다.
/// - 쿠폰 사용 화면과 스탬프 적립 화면이 같이 쓴다.
class StampCountStep extends StatefulWidget {
  const StampCountStep({
    super.key,
    required this.onConfirm,
    this.onSkip,
    this.restaurantName,
    this.checkedLabel = 'PIN 확인',
    this.busy = false,
    this.error,
  });

  final ValueChanged<int> onConfirm;

  /// 「이번에는 안 찍기」. null 이면 버튼을 두지 않는다(스탬프만 찍으러 온 화면).
  final VoidCallback? onSkip;
  final String? restaurantName;

  /// 맨 위 알약 문구. 앞 단계가 끝났다는 표시다.
  final String checkedLabel;
  final bool busy;
  final String? error;

  @override
  State<StampCountStep> createState() => _StampCountStepState();
}

class _StampCountStepState extends State<StampCountStep> {
  int? _count;

  @override
  Widget build(BuildContext context) {
    final name = widget.restaurantName;
    final count = _count;
    return SafeArea(
      top: false,
      child: ScrollWhenShort(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            children: [
              const Spacer(),
              _checkedPill(),
              const SizedBox(height: 18),
              if (name != null && name.isNotEmpty) ...[
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: _style(14, FontWeight.w600, PinEntryColors.sub),
                ),
                const SizedBox(height: 6),
              ],
              Text(
                '스탬프 몇 개 찍을까요?',
                textAlign: TextAlign.center,
                style: _style(26, FontWeight.w800, PinEntryColors.ink)
                    .copyWith(height: 1.25, letterSpacing: -0.8),
              ),
              const SizedBox(height: 8),
              Text(
                '직원분이 개수를 눌러 주세요',
                textAlign: TextAlign.center,
                style: _style(14, FontWeight.w700, PinEntryColors.primary),
              ),
              const SizedBox(height: 24),
              _countGrid(),
              const Spacer(),
              if (widget.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  widget.error!,
                  textAlign: TextAlign.center,
                  style: _style(13, FontWeight.w700, PinEntryColors.red),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: widget.busy || count == null
                      ? null
                      : () => widget.onConfirm(count),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: PinEntryColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFC7C3F5),
                    disabledForegroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    textStyle: _style(16, FontWeight.w800, Colors.white),
                  ),
                  child: widget.busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(count == null ? '개수를 골라 주세요' : '스탬프 $count개 찍기'),
                ),
              ),
              if (widget.onSkip != null) ...[
                const SizedBox(height: 4),
                TextButton(
                  onPressed: widget.busy ? null : widget.onSkip,
                  child: Text(
                    '이번에는 안 찍기',
                    style: _style(14, FontWeight.w700, PinEntryColors.sub),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _checkedPill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: PinEntryColors.lav,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_rounded,
                size: 16, color: PinEntryColors.primary),
            const SizedBox(width: 5),
            Text(
              widget.checkedLabel,
              style: _style(12.5, FontWeight.w800, PinEntryColors.primary),
            ),
          ],
        ),
      );

  /// 한 줄에 두 개씩 큰 버튼. 계산대에서 한 손으로 누른다.
  /// (ScrollWhenShort 안이라 LayoutBuilder 는 쓸 수 없다)
  Widget _countGrid() {
    final max = AppConfigService.stampMaxPerScan;
    return Column(
      children: [
        for (var n = 1; n <= max; n += 2)
          Padding(
            padding: EdgeInsets.only(top: n == 1 ? 0 : 10),
            child: Row(
              children: [
                Expanded(child: _countButton(n)),
                if (max > 1) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: n + 1 <= max
                        ? _countButton(n + 1)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _countButton(int n) {
    final selected = n == _count;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.busy
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _count = n);
              },
        child: Container(
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? PinEntryColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? PinEntryColors.primary : PinEntryColors.line,
              width: 1.5,
            ),
          ),
          child: Text(
            '$n개',
            style: _style(22, FontWeight.w800,
                selected ? Colors.white : PinEntryColors.ink),
          ),
        ),
      ),
    );
  }

  static TextStyle _style(double size, FontWeight weight, Color color) =>
      TextStyle(
        fontFamily: 'Pretendard',
        fontSize: size,
        fontWeight: weight,
        color: color,
      );
}
