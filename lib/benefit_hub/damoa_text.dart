import 'package:flutter/material.dart';

import 'hub_benefit.dart';

/// 허브 글을 카드 · 줄에 맞게 다듬는 규칙(목업 다모아_최종_1224 의 name · line · price 함수).
/// 허브 값을 바꾸는 게 아니라 겹치는 말만 뗀다. 원래 글은 상세에 그대로 나온다.

/// 1 이름: 브랜드, 없으면 제공처에서 괄호와 덧붙은 말을 뗀 것.
String damoaName(HubBenefit b) => b.brand ?? _base(b.provider) ?? b.sourceLabel ?? '';

String? _base(String? s) {
  if (s == null) return null;
  final head = s.split(RegExp(r'\s*\(|\s[·×]\s')).first.trim();
  return head.isEmpty ? s : head;
}

final _unknownPeriod = RegExp(
    r'\s*[·,]\s*(신청\s*)?(종료일|기한|기간|마감|일정)\s*(은|는)?\s*(원문 확인|링크 확인|미표기|미정|미확인|미공개)$');
final _tailDate = RegExp(r'\s*[·,~]\s*(?:27년\s*)?(\d+)(?:월\s?|/)(\d+)일?(?:까지)?$');

/// 카드와 줄의 한 줄(summary).
String damoaLine(HubBenefit b) {
  var t = b.summary;
  final n = damoaName(b);
  final first = n.split(' ').first;
  // 2 이름이 바로 위에 있으니 앞에서 뺀다(학생회 제휴)
  if (b.origin == BenefitOrigin.council && n.isNotEmpty) {
    final at = t.indexOf(n);
    final at1 = first.length > 1 ? t.indexOf(first) : -1;
    final cut = at >= 0 ? at + n.length : (at1 >= 0 ? at1 + first.length : 0);
    final rest = t.substring(cut).replaceFirst(RegExp(r'^[\s:,·-]+'), '');
    if (cut > 0 && rest.length >= 4 && !rest.startsWith('제휴')) t = rest;
  }
  // 3 「기간 미표기」 같은 말을 뗀다
  t = t.replaceFirst(_unknownPeriod, '');
  // 4 날짜 칩과 같은 날짜를 뗀다
  final until = b.applyUntil;
  final m = _tailDate.firstMatch(t);
  if (m != null &&
      until != null &&
      int.parse(m[1]!) == until.month &&
      int.parse(m[2]!) == until.day) {
    t = t.substring(0, m.start);
  }
  if (b.origin != BenefitOrigin.council &&
      n.isNotEmpty &&
      t.startsWith('$n ') &&
      t.length - n.length >= 5) {
    t = t.substring(n.length + 1);
  }
  return t;
}

/// 할인 숫자(big)가 없을 때의 작은 말 — 증정 · 응모 …. 「혜택」 · 「행사」처럼 뜻 없는 말은 쓰지 않는다.
String? damoaLabel(HubBenefit b) =>
    const {'혜택', '행사', '이용권'}.contains(b.strengthLabel) ? null : b.strengthLabel;

double? _percent(HubBenefit b) {
  final big = b.big;
  if (big == null || !RegExp(r'^[\d.]+%$').hasMatch(big)) return null;
  final v = double.tryParse(big.substring(0, big.length - 1));
  return v == 0 ? null : v;
}

/// 보일 가격. 두 값이 다 있고, 퍼센트 할인이면 계산한 할인율과 맞을 때만(차이 1.5%p 안).
class DamoaPriceInfo {
  const DamoaPriceInfo(this.from, this.to, {required this.lead});

  final String from;
  final String to;

  /// 할인 가격을 퍼센트보다 크게 보일지(설문 22/29명). 무료 · 1+1 은 그 말이 크다.
  final bool lead;

  static DamoaPriceInfo? of(HubBenefit b) {
    final from = b.priceFrom, to = b.priceTo;
    if (from == null || to == null || from <= 0 || to <= 0) return null;
    final pct = _percent(b);
    if (pct != null && (100 * (1 - to / from) - pct).abs() > 1.5) return null;
    return DamoaPriceInfo(HubBenefit.won(from), HubBenefit.won(to),
        lead: b.big == null || pct != null);
  }
}

/// 카드에서 가장 큰 글자 — 할인 가격이 있으면 가격, 아니면 허브 big. 없으면 null.
String? damoaMain(HubBenefit b) {
  final p = DamoaPriceInfo.of(b);
  return p != null && p.lead ? p.to : b.big;
}

/// 큰 글자 옆 작은 글자 — 가격이 크면 퍼센트, 아니면 할인 가격.
String? damoaSub(HubBenefit b) {
  final p = DamoaPriceInfo.of(b);
  if (p == null) return null;
  return p.lead ? b.big : p.to;
}

const _nbsp = '\u00a0', _join = '\u2060';

/// 금액(3만 원) · 짧은 조건(1인 1회) · 마지막 짧은 말이 갈라지지 않게.
String damoaKeep(String s) => s
    .replaceAllMapped(RegExp(r'(\d[\d,.]*[만천]?) (원|개|잔|장|명|매|일|회|권|캔|팩|병)'),
        (m) => '${m[1]}$_nbsp${m[2]}')
    .replaceAllMapped(RegExp(r'(\d+인) (\d+회)'), (m) => '${m[1]}$_nbsp${m[2]}')
    .replaceAllMapped(RegExp(r' (이상|이하|한도|한정)'), (m) => '$_nbsp${m[1]}')
    .replaceFirstMapped(
        RegExp(r'([·/~])(\S{1,2})$'), (m) => '$_join${m[1]}$_join${m[2]}')
    .replaceFirstMapped(RegExp(r'([↓↑~])$'), (m) => '$_join${m[1]}')
    .replaceFirstMapped(RegExp(r' (\S{1,3}) (\S{1,2})$'), (m) => ' ${m[1]}$_nbsp${m[2]}')
    .replaceFirstMapped(RegExp(r' (\S{1,4})$'), (m) => '$_nbsp${m[1]}');

/// 조건 한 줄 — 「 · 」 앞에서는 줄을 바꾸지 않고, 짧은 조건은 한 덩어리로.
String damoaCond(String s) => s
    .split(' · ')
    .map((x) => damoaKeep(x.length <= 9 ? x.replaceAll(' ', _nbsp) : x))
    .join('$_nbsp· ');

bool _hangul(int c) => c >= 0xAC00 && c <= 0xD7A3;
bool _breaks(int c) =>
    c == 0x20 || c == 0x0A || c == 0xA0 || c == 0x2060 || c == 0x2F || c == 0x2D;

/// 한글을 낱말 단위로 줄바꿈한다. Flutter 는 한글 글자 사이 어디서나 줄을 바꾸고 끄는 옵션이 없어서,
/// 낱말 안에 보이지 않는 이음 글자를 넣는다.
///
/// 이음 글자에도 자간이 붙으므로 그만큼 자간을 나눠 보정한다. 화면 읽기에는 원래 글을 준다.
class DamoaText extends StatelessWidget {
  const DamoaText(this.text, {super.key, required this.style, this.maxLines, this.textAlign});

  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextAlign? textAlign;

  static (String, int) joined(String s) {
    final out = StringBuffer();
    var added = 0;
    int? prev;
    for (final c in s.runes) {
      if (prev != null && !_breaks(prev) && !_breaks(c) && (_hangul(prev) || _hangul(c))) {
        out.write(_join);
        added++;
      }
      out.writeCharCode(c);
      prev = c;
    }
    return (out.toString(), added);
  }

  @override
  Widget build(BuildContext context) {
    final (t, added) = joined(text);
    final spacing = style.letterSpacing;
    final n = text.length;
    return Text(
      t,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      textAlign: textAlign,
      semanticsLabel: text.replaceAll(_nbsp, ' ').replaceAll(_join, ''),
      style: spacing == null || n == 0
          ? style
          : style.copyWith(letterSpacing: spacing * n / (n + added)),
    );
  }
}
