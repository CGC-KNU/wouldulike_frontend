import 'package:flutter/material.dart';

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
  static const faint = Color(0xFF8B95A1);
  static const line = Color(0xFFF1F2F4);
  static const lavender = Color(0xFFEEEDFC);
  static const studentBg = Color(0xFFEEF4FF);
  static const dueBg = Color(0xFFFDECEC);
  static const due = Color(0xFFE11D48);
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

/// 그림 자리 바탕색. 이미지가 생기기 전까지 이름으로 고정된 파스텔을 고른다.
Color benefitTint(String key) {
  const tints = [
    Color(0xFFFFF4D6),
    Color(0xFFE7F5EC),
    Color(0xFFEEF4FF),
    Color(0xFFFDECEC),
    Color(0xFFF3E8FF),
    Color(0xFFE0F2FE),
  ];
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return tints[h % tints.length];
}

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
      padding: const EdgeInsets.only(bottom: 12),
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
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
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
  const BenefitTag(this.label, {super.key, this.tone = BenefitTagTone.plain});

  final String label;
  final BenefitTagTone tone;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      BenefitTagTone.plain => (const Color(0xFFF3F4F6), BenefitColors.muted),
      BenefitTagTone.student => (BenefitColors.studentBg, BenefitColors.primary),
      BenefitTagTone.wouldulike => (BenefitColors.indigo, Colors.white),
      BenefitTagTone.due => (BenefitColors.dueBg, BenefitColors.due),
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

/// 46×46 그림 칸. 이미지 URL 이 있으면 그걸, 없으면 이모지.
class BenefitThumb extends StatelessWidget {
  const BenefitThumb({
    super.key,
    required this.benefit,
    this.size = 46,
    this.radius = 12,
    this.fontSize = 22,
  });

  final HubBenefit benefit;
  final double size;
  final double radius;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final url = benefit.imageUrl;
    final emoji = benefit.emoji ?? '🎁';
    final fallback = Center(
      child: Text(
        emoji,
        style: emoji.runes.length == 1 && emoji.codeUnitAt(0) < 128
            // 「N」 같은 글자 로고는 굵게
            ? benefitText(fontSize, FontWeight.w800, const Color(0xFF03C75A))
            : TextStyle(fontSize: fontSize),
      ),
    );
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: benefitTint(benefit.title),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: url == null
          ? fallback
          : Image.network(url,
              fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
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
    final fg = selected ? Colors.white : const Color(0xFF374151);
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
