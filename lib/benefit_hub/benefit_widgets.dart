import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'damoa_icons.dart';
import 'hub_benefit.dart';

/// 혜택 탭 공통 조각. 값은 목업(혜택탭_목업_1209) CSS 와 앱 기존 컴포넌트 값을 그대로 옮겼다.
abstract final class BenefitColors {
  static const primary = Color(0xFF4F46E5);
  static const indigo = Color(0xFF6366F1);
  static const navy = Color(0xFF312E81);
  static const ink = Color(0xFF191F28);
  static const title = Color(0xFF111827);
  static const body = Color(0xFF4B5563);
  static const muted = Color(0xFF6B7280);
  /// 작은 회색 글자. #8B95A1 은 흰 바탕에서 흐려(대비 3.0) [muted] 와 같은 값으로 맞췄다(목업 1224).
  static const faint = Color(0xFF6B7280);
  static const line = Color(0xFFF1F2F4);
  static const lavender = Color(0xFFEEEDFC);
  static const studentBg = Color(0xFFEEF4FF);
  static const dueBg = Color(0xFFFDECEC);
  static const due = Color(0xFFE11D48);

  /// 연분홍 바탕 위 작은 빨간 글자
  static const dueText = Color(0xFFC8143C);
  static const tag = Color(0xFFF3F4F6);
  static const disabled = Color(0xFFC7D2FE);
  static const heart = Color(0xFFE11D48);
  static const teal = Color(0xFF0F766E);
  static const tealBg = Color(0xFFE6F4F1);
  static const card = Color(0xFFECEDEF);
}

const _font = 'Pretendard';

TextStyle benefitText(double size, FontWeight weight, Color color,
        {double? height, double letterSpacing = -0.3}) =>
    TextStyle(
      fontFamily: _font,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );

/// 섹션 머리: 「경북대 학생회 제휴   27곳 ›」
class BenefitSectionHeader extends StatelessWidget {
  const BenefitSectionHeader({
    super.key,
    required this.title,
    this.note,
    this.moreLabel,
    this.onMore,
  });

  final String title;

  /// 제목 옆 작은 회색 글(「새로 2」)
  final String? note;
  final String? moreLabel;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // 제목 칸이 남는 폭을 다 가져야 「전체 ›」가 오른쪽 끝에 붙는다.
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: benefitText(
                        18, FontWeight.w700, BenefitColors.title,
                        letterSpacing: -0.5),
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(note!,
                        style: benefitText(
                            12.5, FontWeight.w600, BenefitColors.faint)),
                  ),
                ],
              ],
            ),
          ),
          if (moreLabel != null)
            InkWell(
              onTap: onMore,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 14, 0, 0),
                child: Text('$moreLabel ›',
                    style: benefitText(13, FontWeight.w600, BenefitColors.muted)),
              ),
            ),
        ],
      ),
    );
  }
}

enum BenefitTagTone { plain, student, wouldulike, due, campus }


class BenefitTag extends StatelessWidget {
  const BenefitTag(this.label,
      {super.key, this.tone = BenefitTagTone.plain, this.onCard = false});

  final String label;
  final BenefitTagTone tone;

  /// 회색 카드 위면 보통 칩을 흰색으로.
  final bool onCard;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      BenefitTagTone.plain => (onCard ? Colors.white : BenefitColors.tag, BenefitColors.body),
      BenefitTagTone.student => (BenefitColors.studentBg, BenefitColors.primary),
      BenefitTagTone.wouldulike => (BenefitColors.primary, Colors.white),
      BenefitTagTone.due => (BenefitColors.dueBg, BenefitColors.dueText),
      BenefitTagTone.campus => (BenefitColors.tealBg, BenefitColors.teal),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Text(label,
          maxLines: 1,
          style: benefitText(10.5, FontWeight.w700, fg, letterSpacing: -0.2)),
    );
  }
}

/// 혜택 그림(SVG) 한 장. 바탕색은 그림마다 고정([damoaIconTiles]).
class BenefitThumb extends StatelessWidget {
  const BenefitThumb({
    super.key,
    required this.benefit,
    this.size = 46,
    this.radius = 12,
    this.iconSize = 38,
  });

  final HubBenefit benefit;
  final double size;
  final double radius;
  final double iconSize;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: benefitTile(benefit),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: BenefitIcon(benefit: benefit, size: iconSize),
      );
}

class BenefitIcon extends StatelessWidget {
  const BenefitIcon({super.key, required this.benefit, required this.size});

  final HubBenefit benefit;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        damoaIconAsset(damoaIconOf(benefit)),
        width: size,
        height: size,
        excludeFromSemantics: true,
      );
}

Color benefitTile(HubBenefit b) => Color(damoaIconTiles[damoaIconOf(b)]!);

/// 다모아 시트 · 빈 화면의 큰 버튼. 높이 54 · 모서리 14 로 하나만 쓴다(목업 1224).
class BenefitMainButton extends StatelessWidget {
  const BenefitMainButton({
    super.key,
    required this.label,
    required this.onTap,
    this.ghost = false,
    this.busy = false,
  });

  final String label;

  /// null 이면 비활성.
  final VoidCallback? onTap;

  /// 회색 바탕(「원문 글 보기」).
  final bool ghost;

  /// 여는 중 — 두 번 눌리지 않게 막고 도는 표시.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final fg = onTap == null && !busy
        ? BenefitColors.navy
        : ghost
            ? BenefitColors.ink
            : Colors.white;
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: ghost ? BenefitColors.tag : BenefitColors.primary,
          disabledBackgroundColor: BenefitColors.disabled,
          minimumSize: const Size(0, 54),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: busy
            ? Semantics(
                label: '여는 중',
                child: const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                ),
              )
            : Text(label,
                textAlign: TextAlign.center,
                style: benefitText(16, FontWeight.w700, fg)),
      ),
    );
  }
}

/// 「공과대학 제휴 27곳 모두 보기」(목업 .outbtn)
class BenefitOutlineButton extends StatelessWidget {
  const BenefitOutlineButton(
      {super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        width: double.infinity,
        height: 44,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFFBABAC0)),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text(label,
              style: benefitText(14, FontWeight.w700, const Color(0xFF39393E))),
        ),
      ),
    );
  }
}

/// 카테고리 칩(목업 ⑤ = 지도 홈 _MapChip 모양).
class BenefitChip extends StatelessWidget {
  const BenefitChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailingIcon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : BenefitColors.body;
    return Material(
      color: selected ? BenefitColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(999),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: benefitText(13,
                      selected ? FontWeight.w700 : FontWeight.w600, fg,
                      letterSpacing: -0.2)),
              if (trailingIcon != null) ...[
                const SizedBox(width: 2),
                Icon(trailingIcon, size: 16, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 앱바 오른쪽 「경북대 · 공과대학 ⌄」 칩(목업 ① 1번).
class CampusCollegeChip extends StatelessWidget {
  const CampusCollegeChip({
    super.key,
    required this.campus,
    required this.college,
    required this.onTap,
  });

  final String? campus;
  final String? college;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = campus == null
        ? '학교 고르기'
        : college == null
            ? campus!
            : '$campus · $college';
    return BenefitChip(
      label: label,
      selected: false,
      onTap: onTap,
      trailingIcon: Icons.keyboard_arrow_down_rounded,
    );
  }
}
