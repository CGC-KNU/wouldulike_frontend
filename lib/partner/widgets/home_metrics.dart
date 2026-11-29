import 'package:flutter/material.dart';
import '../partner_design.dart';

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
String _number(dynamic value, String unit) => value is num
    ? '${value.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}$unit'
    : '—';
String _status(dynamic value) => switch (value) {
      'pending' => '집계 준비 중',
      'partial' => '일부 데이터만 집계',
      'stale' => '수집 지연',
      'unavailable' => '집계 미확인',
      'unknown_start' => '입점 기준일 미등록',
      'unmapped' => '게시물 연결 확인 필요',
      _ => '',
    };
String _date(dynamic value) =>
    value is String && value.length >= 10 ? value.substring(0, 10) : '';

/// `as_of`(KST ISO)의 달 — 「11월」. 못 읽으면 「이번 달」.
String _monthLabel(dynamic asOf) {
  final month = asOf is String && asOf.length >= 7
      ? int.tryParse(asOf.substring(5, 7))
      : null;
  return month == null || month < 1 || month > 12 ? '이번 달' : '$month월';
}

class PartnerHomeMetrics extends StatelessWidget {
  const PartnerHomeMetrics({super.key, required this.data});

  /// 누적(없으면 이번 달)이 이 값 미만이면 그 지표를 보이지 않는다.
  static const minViewsToShow = 8;

  /// 적은 수인가. 누적을 모르면 이번 달로 가늠하고, 둘 다 모르면 「적다」고 단정하지 않는다.
  static bool _few(Map<String, dynamic> m, dynamic monthFallback) {
    final v = m['total'] is num ? m['total'] : (m['month'] ?? monthFallback);
    return v is num && v < minViewsToShow;
  }

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final metrics = _map(data['metrics']),
        fallback = _map(_map(data['stats'])['this']);
    final promo = _map(metrics['promotion']),
        month = _map(promo['month']),
        total = _map(promo['total']);
    final views = _map(metrics['store_views']),
        coupons = _map(metrics['coupon_used']),
        stamps = _map(metrics['stamp']);
    // 발급은 1129 에 생긴 칸이다. 구 서버(또는 칸을 안 넘기는 BFF)면 예전처럼 사용만 보인다.
    final hasIssued = metrics['coupon_issued'] is Map;
    final issued = _map(metrics['coupon_issued']);
    final stampOn = _map(data['store'])['stamp_enabled'] != false;
    // 이번 달에 올린 게시물이 없으면 「이번 달」 칸은 늘 0 이라 의미가 없다 — 누적만 보인다.
    // 새 게시물이 올라온 달에는 그 달 수치와 누적을 같이 보인다.
    // 동명 매장 게시물이 연결을 기다리는 중(unmapped)이면 이번 달 게시물이 있을 수 있어 그대로 둔다.
    final promoTotalOnly = month['posts'] == 0 && month['status'] != 'unmapped';
    final monthLabel = _monthLabel(metrics['as_of']);
    // 기준치(8) 미만인 지표는 보이지 않고, 그 자리를 아래 대체 카드가 채운다.
    // 누적을 모르면 이번 달로 가늠하고, 둘 다 모르면(집계 준비 중) 숨기지 않는다.
    final viewsTooFew = _few(views, null);
    final usedMonth = coupons['month'] ?? fallback['coupon_used'];
    final showIssued = hasIssued && !_few(issued, null);
    final showUsed = !_few(coupons, fallback['coupon_used']);
    final stampTooFew = stampOn && _few(stamps, fallback['stamp']);
    // 숨겨진 지표 수 — 쿠폰은 발급·사용이 둘 다 적을 때만 한 칸으로 센다.
    final hidden = (viewsTooFew ? 1 : 0) +
        (!showIssued && !showUsed ? 1 : 0) +
        (stampTooFew ? 1 : 0);
    // 대체 지표: 이 매장을 찜한 손님. 이것도 없으면 「모으는 중」 안내 한 칸.
    final fav = _map(metrics['favorites']);
    final favTotal = fav['total'];
    final favShown = favTotal is num && favTotal > 0;
    // 홍보 카드 말고 보여 줄 만한 지표가 하나도 없으면(스탬프 미사용 카드는 정보일 뿐이다)
    // 안내 카드 대신 홍보 성과 하나를 크게 보인다. 홍보 수치도 없으면 예전대로 안내 카드.
    final promoHasData = total['views'] is num || month['views'] is num;
    final onlyPromo = promoHasData &&
        viewsTooFew &&
        !showIssued &&
        !showUsed &&
        !(stampOn && !stampTooFew) &&
        !favShown;
    final items = [
      promoTotalOnly
          ? _metric('홍보 게시물 도달·조회', '', '조회 ${_number(total['views'], '회')}',
              secondPair: ('', '도달 ${_number(total['reach'], '')}'),
              note: [
                _status(total['status']),
                if (_date(total['captured_at']).isNotEmpty)
                  '${_date(total['captured_at'])} 수집'
              ].where((s) => s.isNotEmpty).toSet().join(' · '),
              compact: true,
              big: onlyPromo)
          : _metric(
              '홍보 게시물 도달·조회',
              '$monthLabel 조회 ${_number(month['views'], '회')}',
              _number(total['views'], '회'),
              secondPair: (
                '도달 ${_number(month['reach'], '')}',
                _number(total['reach'], '')
              ),
              note: [
                _status(month['status'] ?? promo['status']),
                _status(total['status']),
                if (_date(month['captured_at']).isNotEmpty)
                  '${_date(month['captured_at'])} 수집'
              ].where((s) => s.isNotEmpty).toSet().join(' · '),
              compact: true,
              big: onlyPromo),
      if (!viewsTooFew)
        _metric('매장 상세 열람', _number(views['month'], '회'),
            _number(views['total'], '회'),
            note: [
              _status(views['month_status']),
              _status(views['total_status']),
              if (views['through'] != null) '${views['through']}까지'
            ].where((s) => s.isNotEmpty).toSet().join(' · ')),
      // 쿠폰·스탬프도 열람과 같은 기준이다 — 적은 수는 칸마다 따로 숨긴다.
      // 발급이 충분하면 사용이 적어도 발급이 대신 보인다(사용 0장을 단독으로 걸지 않는다).
      if (showIssued && showUsed)
        _metric('쿠폰 발급·사용', '발급 ${_number(issued['month'], '장')}',
            _number(issued['total'], '장'),
            secondPair: (
              '사용 ${_number(usedMonth, '장')}',
              _number(coupons['total'], '장')
            ),
            compact: true)
      else if (showIssued)
        _metric('쿠폰 발급', _number(issued['month'], '장'),
            _number(issued['total'], '장'))
      else if (showUsed)
        _metric(
            '쿠폰 사용', _number(usedMonth, '장'), _number(coupons['total'], '장')),
      if (!stampTooFew)
        _metric(
            '스탬프 적립',
            stampOn
                ? _number(stamps['month'] ?? fallback['stamp'], '개')
                : '미사용',
            stampOn ? _number(stamps['total'], '개') : '미사용',
            disabled: !stampOn),
      if (hidden > 0)
        if (favShown)
          _simple(
              '매장을 찜한 손님',
              _number(favTotal, '명'),
              fav['month'] is num && fav['month'] > 0
                  ? '$monthLabel에 ${_number(fav['month'], '명')} 늘었어요'
                  : '지금 찜해 둔 손님 수예요')
        else
          _simple('손님 반응', '모으는 중', '쿠폰 사용·상세 열람·찜이 쌓이면 이 자리에 보여드려요'),
    ];
    if (onlyPromo) items.removeRange(1, items.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, box) {
        final columns = box.maxWidth < 330 &&
                MediaQuery.textScalerOf(context).scale(13) > 19
            ? 1
            : 2;
        return Column(children: [
          for (var start = 0; start < items.length; start += columns)
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: IntrinsicHeight(
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      for (var i = start;
                          i < start + columns && i < items.length;
                          i++) ...[
                        if (i > start) const SizedBox(width: 10),
                        Expanded(child: items[i]),
                      ],
                    ]))),
        ]);
      }),
      Text(
          '홍보 성과는 매장에 연결된 게시물 중 각 기간에 게시한 글의 최신 수치입니다. 이번 달에 올린 게시물이 없으면 누적만 표시합니다. 도달은 게시물 간 중복을 포함합니다. '
          '${!showIssued ? '' : '쿠폰 발급은 손님이 받은 쿠폰 수(취소 제외)이고, 사용은 그중 매장에서 쓴 수입니다. '}'
          '${metrics['since'] == null ? '입점 기준일이 등록되면 누적을 표시합니다.' : '누적 기준일 ${metrics['since']}(계약 시작일).'}'
          '${views['total_status'] == 'partial' ? ' 상세 열람은 ${views['available_from']}부터 집계한 일부 기간입니다.' : ''}',
          style: const TextStyle(
              fontSize: 11.5, height: 1.5, color: PartnerDesign.muted)),
      const SizedBox(height: 18),
    ]);
  }

  /// 값 한 개짜리 대체 카드 — 누적 쌍이 없는 지표(찜 수)와 안내용.
  Widget _simple(String title, String value, String note) => PartnerPanel(
      padding: const EdgeInsets.all(14),
      child: Semantics(
          label: '$title, $value, $note',
          child: ExcludeSemantics(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 13, color: PartnerDesign.muted)),
                const SizedBox(height: 12),
                Text(value,
                    style: const TextStyle(
                        fontSize: 26,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5)),
                const SizedBox(height: 8),
                _MetricNote(note),
              ]))));

  Widget _metric(String title, String month, String total,
          {String note = '',
          bool compact = false,
          bool big = false,
          bool disabled = false,
          (String, String)? secondPair}) =>
      PartnerPanel(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 13, color: PartnerDesign.muted)),
            const SizedBox(height: 12),
            _valuePair(title, month, total,
                compact: compact && !big, disabled: disabled),
            if (secondPair != null) ...[
              const SizedBox(height: 5),
              _valuePair(title, secondPair.$1, secondPair.$2, compact: !big),
            ],
            if (note.isNotEmpty) ...[
              const SizedBox(height: 8),
              _MetricNote(note),
            ],
          ]));

  /// `month` 가 비면 누적만 한 줄로 그린다(이번 달에 올린 게시물이 없는 홍보 카드).
  Widget _valuePair(String title, String month, String total,
          {bool compact = false, bool disabled = false}) =>
      Semantics(
        label: disabled
            ? '$title 미사용'
            : month.isEmpty
                ? '$title, 입점 후 누적 $total'
                : '$title, 이번 달 $month, 입점 후 누적 $total',
        child: ExcludeSemantics(
            child: Text.rich(
                TextSpan(children: [
                  if (month.isEmpty && !disabled)
                    TextSpan(text: '누적 $total')
                  else
                    TextSpan(text: month),
                  if (!disabled && month.isNotEmpty) ...[
                    TextSpan(
                        text: ' / ',
                        style: TextStyle(
                            fontSize: compact ? 11.5 : 14,
                            color: PartnerDesign.muted,
                            fontWeight: FontWeight.w400)),
                    TextSpan(
                        text: '누적 $total',
                        style: TextStyle(
                            fontSize: compact ? 11.5 : 14,
                            color: PartnerDesign.navy,
                            fontWeight: FontWeight.w600)),
                  ],
                ]),
                style: TextStyle(
                    fontSize: compact ? 14 : 26,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5))),
      );
}

class _MetricNote extends StatelessWidget {
  const _MetricNote(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final unavailable = message.contains('집계 미확인');
    final text = Text(message,
        style: TextStyle(
            fontSize: 11.5,
            height: 1.4,
            color: unavailable ? PartnerDesign.red : PartnerDesign.muted,
            fontWeight: unavailable ? FontWeight.w600 : FontWeight.w400));
    if (!unavailable) return text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(7)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const ExcludeSemantics(
            child:
                Icon(Icons.error_outline, size: 15, color: PartnerDesign.red)),
        const SizedBox(width: 4),
        Expanded(child: text),
      ]),
    );
  }
}

class PartnerInstagramSummary extends StatelessWidget {
  const PartnerInstagramSummary({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final ig = _map(_map(data['metrics'])['instagram']);
    return PartnerPanel(
        color: PartnerDesign.tint,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('우주라이크 전체 인스타 성과',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: PartnerDesign.navy)),
          const SizedBox(height: 9),
          Text('조회 ${_number(ig['views'], '회')}',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text('게시물 도달 합계 ${_number(ig['reach'], '')} · 게시물 간 중복 포함',
              style: const TextStyle(fontSize: 12, color: PartnerDesign.muted)),
          const SizedBox(height: 8),
          Text(
              '수집된 전체 게시물의 최신 누적 성과 · 내 매장 성과와 별도'
              '${_date(ig['captured_at']).isNotEmpty ? ' · ${_date(ig['captured_at'])} 수집' : ''}',
              style: const TextStyle(
                  fontSize: 11.5, height: 1.5, color: PartnerDesign.muted)),
          if (_status(ig['status']).isNotEmpty) ...[
            const SizedBox(height: 8),
            _MetricNote(_status(ig['status'])),
          ],
        ]));
  }
}
