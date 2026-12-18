/// 혜택 탭(왼쪽 탭) 한 줄 = 세틀라이트 허브의 「게시 가능한 혜택」 하나.
///
/// 지금(2026-12 준비 단계)은 허브에 앱용 API 가 없어 [SampleBenefitHubSource] 의 샘플로 채운다.
/// 이 모양이 **앱이 허브에 바라는 칸**이다 — 허브 항목(대시보드 hubApi.ts HubItem)과 다른 점:
///   - 내부 검수 칸(evidence · verify_note · trust · review_state …)은 받지 않는다.
///   - 화면에 필요한데 허브에 아직 없는 칸: [category](칩 분류) · [studentScope](학생 전용/학생도 가능)
///     · [restaurantId](우리 파트너 매장과 같은 가게) · [linkUrl](받는 페이지, 원문과 따로)
///     · [checkedAt](마지막 확인일) · [college](단과대) · [imageUrl].
///   - 마감 · D-day 는 서버 스냅샷 값을 믿지 않고 [applyUntil] 로 앱이 다시 센다(맥이 꺼지면 스냅샷이 낡는다).
library;

/// 카드 왼쪽 위 출처 배지 · 섹션 나누기.
enum BenefitOrigin {
  /// 학생회 · 단과대 제휴 (허브 lv campus · dept)
  council,

  /// 전국 브랜드 · 플랫폼 학생 혜택 (허브 lv nation, layer brand)
  brand,

  /// 청년 지원 · 공공 (허브 layer public · local)
  publicSupport;

  static BenefitOrigin? parse(Object? raw) => switch (raw) {
        'council' => BenefitOrigin.council,
        'brand' => BenefitOrigin.brand,
        'public' => BenefitOrigin.publicSupport,
        _ => null,
      };

  String get wire => switch (this) {
        BenefitOrigin.council => 'council',
        BenefitOrigin.brand => 'brand',
        BenefitOrigin.publicSupport => 'public',
      };
}

/// 카테고리 칩. 목업 ⑤: 먹기 · 카페 · 놀기·문화 · 생활 · 구독 · 청년 지원.
enum BenefitCategory {
  food('먹기'),
  cafe('카페'),
  play('놀기·문화'),
  life('생활'),
  subscription('구독'),
  youth('청년 지원');

  const BenefitCategory(this.label);
  final String label;

  static BenefitCategory? parse(Object? raw) {
    for (final c in values) {
      if (c.name == raw) return c;
    }
    return null;
  }
}

/// 목업 ⑦: 「학생 전용」과 「학생도 가능」을 나눠 보인다.
enum StudentScope {
  studentOnly('학생 전용'),
  studentOk('학생도 가능'),
  anyone('누구나');

  const StudentScope(this.label);
  final String label;

  static StudentScope parse(Object? raw) => switch (raw) {
        'student_only' => StudentScope.studentOnly,
        'student_ok' => StudentScope.studentOk,
        _ => StudentScope.anyone,
      };
}

/// 기간 표시. 오늘 날짜를 받아 계산한다(테스트에서 날짜를 고정할 수 있게).
enum PeriodKind { always, unknown, upcoming, open, closingSoon, closed }

class BenefitPeriod {
  const BenefitPeriod(this.kind, this.label, {this.daysLeft});

  final PeriodKind kind;
  final String label;
  final int? daysLeft;

  bool get isUrgent => kind == PeriodKind.closingSoon;

  /// 마감 임박으로 보는 날 수(목업 D-22 도 빨간 칩이라 넉넉히 잡지 않고 한 달).
  static const int urgentDays = 30;

  static BenefitPeriod of(HubBenefit b, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    if (b.always) return const BenefitPeriod(PeriodKind.always, '상시');
    final from = b.applyFrom;
    final until = b.applyUntil;
    if (from != null && today.isBefore(from)) {
      return BenefitPeriod(PeriodKind.upcoming, '${from.month}/${from.day} 열림');
    }
    if (until != null) {
      final left = until.difference(today).inDays;
      if (left < 0) return const BenefitPeriod(PeriodKind.closed, '마감');
      if (left == 0) {
        return const BenefitPeriod(PeriodKind.closingSoon, '오늘 마감', daysLeft: 0);
      }
      if (left <= urgentDays) {
        return BenefitPeriod(PeriodKind.closingSoon, 'D-$left', daysLeft: left);
      }
      return BenefitPeriod(PeriodKind.open, '${until.month}/${until.day}까지',
          daysLeft: left);
    }
    // 학생회 글은 대부분 기간을 안 적는다(경북대 228곳 중 86곳). 숨기지 않고 그대로 알린다.
    return const BenefitPeriod(PeriodKind.unknown, '기간 글에 없음');
  }
}

class HubBenefit {
  const HubBenefit({
    required this.id,
    required this.origin,
    required this.title,
    required this.summary,
    this.category,
    this.description,
    this.emoji,
    this.imageUrl,
    this.provider,
    this.receiveAt,
    this.audience,
    this.studentScope = StudentScope.anyone,
    this.verifyMethod,
    this.applyFrom,
    this.applyUntil,
    this.always = false,
    this.budgetLimited = false,
    this.linkUrl,
    this.sourceUrl,
    this.sourceLabel,
    this.checkedAt,
    this.campus,
    this.college,
    this.restaurantId,
    this.goodNow = false,
    this.nextRoundNotice,
  });

  /// 허브 항목 id. 같은 캠페인 묶음(group_key)은 서버에서 한 줄로 합쳐 온다고 본다.
  final String id;
  final BenefitOrigin origin;
  final BenefitCategory? category;

  /// 가게 · 혜택 이름 (「한끼갈비」, 「스타벅스 Campus Buddy」)
  final String title;

  /// 한 줄 혜택 (허브 one · oneliner)
  final String summary;
  final String? description;

  /// 이미지가 아직 없어서 쓰는 그림 자리. [imageUrl] 이 있으면 그걸 쓴다.
  final String? emoji;
  final String? imageUrl;

  /// 받는 곳 이름 — 받기 버튼 문구(「톡학생증에서 받기」)와 칩에 쓴다.
  final String? provider;

  /// 받는 곳 경로 — 상세 「받는 곳」 줄(「카카오 톡학생증 › 혜택」).
  final String? receiveAt;
  final String? audience;
  final StudentScope studentScope;

  /// 인증 방법(「학생증 · 공대 인증」). 허브 verify_method.
  final String? verifyMethod;
  final DateTime? applyFrom;
  final DateTime? applyUntil;
  final bool always;

  /// 예산 소진형이면 기간 줄에 「예산 소진 시 끝」을 붙인다(목업 ② 2번).
  final bool budgetLimited;

  /// 받는 페이지. 없으면 원문([sourceUrl])으로 보낸다.
  final String? linkUrl;
  final String? sourceUrl;

  /// 출처 표시(「@knu_engineering 인스타」)
  final String? sourceLabel;
  final DateTime? checkedAt;

  /// 학생회 제휴의 학교 · 단과대. [college] 가 null 이면 학교 전체(총학생회).
  final String? campus;
  final String? college;

  /// 우리 파트너 매장과 같은 가게면 그 매장 id → 「우주라이크 쿠폰도」 배지와 ③ 시트.
  final int? restaurantId;

  /// 「지금 쓰기 좋은 혜택」 줄 후보.
  final bool goodNow;

  /// 접수가 끝난 공공 지원의 다음 회차 안내(「2026년 접수는 끝났어요 …」). 있으면 「알림 받기」.
  final String? nextRoundNotice;

  /// 받기 버튼이 갈 곳.
  String? get outUrl {
    final link = linkUrl?.trim();
    if (link != null && link.isNotEmpty) return link;
    final src = sourceUrl?.trim();
    return (src == null || src.isEmpty) ? null : src;
  }

  bool get isSchoolWide => origin == BenefitOrigin.council && college == null;

  static DateTime? _date(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  static String? _text(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }

  /// 모르는 출처이거나 제목 · 한 줄이 비면 null — 목록에서 빠진다(화면이 깨지지 않게).
  static HubBenefit? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final origin = BenefitOrigin.parse(m['origin']);
    final id = _text(m['id']);
    final title = _text(m['title']);
    final summary = _text(m['summary']);
    if (origin == null || id == null || title == null || summary == null) {
      return null;
    }
    final rid = m['restaurant_id'];
    return HubBenefit(
      id: id,
      origin: origin,
      category: BenefitCategory.parse(m['category']),
      title: title,
      summary: summary,
      description: _text(m['description']),
      emoji: _text(m['emoji']),
      imageUrl: _text(m['image_url']),
      provider: _text(m['provider']),
      receiveAt: _text(m['receive_at']),
      audience: _text(m['audience']),
      studentScope: StudentScope.parse(m['student_scope']),
      verifyMethod: _text(m['verify_method']),
      applyFrom: _date(m['apply_from']),
      applyUntil: _date(m['apply_until']),
      always: m['always'] == true,
      budgetLimited: m['budget_limited'] == true,
      linkUrl: _text(m['link_url']),
      sourceUrl: _text(m['source_url']),
      sourceLabel: _text(m['source_label']),
      checkedAt: _date(m['checked_at']),
      campus: _text(m['campus']),
      college: _text(m['college']),
      restaurantId: rid is int ? rid : int.tryParse('${rid ?? ''}'),
      goodNow: m['good_now'] == true,
      nextRoundNotice: _text(m['next_round_notice']),
    );
  }
}

/// 학사력 띠(목업 ① 2번). 시험 · 종강 · 방학 · 개강 때만 보이고, 없으면 숨긴다.
class TermBand {
  const TermBand({
    required this.title,
    required this.subtitle,
    required this.startsOn,
    required this.endsOn,
    required this.shortName,
    this.campus,
  });

  /// 「기말고사 기간이 다가와요」
  final String title;
  final String subtitle;

  /// 시기 시작일 — D-day 를 여기까지 센다.
  final DateTime startsOn;

  /// 이 날이 지나면 띠를 숨긴다.
  final DateTime endsOn;

  /// 「지금 쓰기 좋은 혜택」 줄 제목에 쓴다(「시험기간」).
  final String shortName;
  final String? campus;

  bool visibleOn(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return !today.isAfter(endsOn);
  }

  /// 시작 전이면 「D-5」, 기간 중이면 「진행 중」.
  String ddayLabel(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final left = startsOn.difference(today).inDays;
    return left > 0 ? 'D-$left' : '진행 중';
  }

  static TermBand? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final starts = HubBenefit._date(m['starts_on']);
    final ends = HubBenefit._date(m['ends_on']);
    final title = HubBenefit._text(m['title']);
    if (starts == null || ends == null || title == null) return null;
    return TermBand(
      title: title,
      subtitle: HubBenefit._text(m['subtitle']) ?? '',
      startsOn: starts,
      endsOn: ends,
      shortName: HubBenefit._text(m['short_name']) ?? '지금',
      campus: HubBenefit._text(m['campus']),
    );
  }
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

String _md(DateTime d) => '${d.month}/${d.day} (${_weekdays[d.weekday - 1]})';

/// 학사력 한 줄(시험 · 보강 · 방학 · 계절학기 · 성적). 띠를 누르면 시트로 보인다.
class AcademicEvent {
  const AcademicEvent({
    required this.title,
    required this.startsOn,
    required this.endsOn,
    this.note,
    this.dateText,
  });

  final String title;
  final DateTime startsOn;
  final DateTime endsOn;

  /// 「추석·개천절·한글날 휴강분」처럼 한 줄 덧붙임.
  final String? note;

  /// 날짜가 띄엄띄엄이면(12/21 · 12/23) 범위 대신 이 글을 쓴다.
  final String? dateText;

  static DateTime _day(DateTime now) => DateTime(now.year, now.month, now.day);

  bool endedBy(DateTime now) => _day(now).isAfter(endsOn);

  bool ongoing(DateTime now) =>
      !_day(now).isBefore(startsOn) && !_day(now).isAfter(endsOn);

  /// 「12/14 (월) ~ 12/18 (금)」 · 하루면 「12/21 (월)」.
  String get dateLabel =>
      dateText ??
      (startsOn == endsOn ? _md(startsOn) : '${_md(startsOn)} ~ ${_md(endsOn)}');

  /// 「D-4」 · 「진행 중」 · 「오늘까지」 · 「오늘」 · 「지남」.
  String statusLabel(DateTime now) {
    if (endedBy(now)) return '지남';
    final today = _day(now);
    if (ongoing(now)) {
      if (startsOn == endsOn) return '오늘';
      return today == endsOn ? '오늘까지' : '진행 중';
    }
    return 'D-${startsOn.difference(today).inDays}';
  }

  static AcademicEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final title = HubBenefit._text(m['title']);
    final starts = HubBenefit._date(m['starts_on']);
    if (title == null || starts == null) return null;
    final ends = HubBenefit._date(m['ends_on']) ?? starts;
    return AcademicEvent(
      title: title,
      startsOn: starts,
      endsOn: ends.isBefore(starts) ? starts : ends,
      note: HubBenefit._text(m['note']),
      dateText: HubBenefit._text(m['date_text']),
    );
  }
}

/// 한 학교의 학사력. 출처는 학교 공지 · 학사력 파일이고, 언제 옮겨 적었는지 같이 보인다.
class AcademicCalendar {
  const AcademicCalendar({
    required this.campus,
    required this.events,
    this.termLabel,
    this.sourceLabel,
    this.sourceUrl,
    this.checkedAt,
  });

  final String campus;
  final List<AcademicEvent> events;

  /// 「2026학년도 2학기」
  final String? termLabel;
  final String? sourceLabel;
  final String? sourceUrl;
  final DateTime? checkedAt;

  /// 끝나지 않은 것만, 시작이 이른 순서로.
  List<AcademicEvent> upcoming(DateTime now) {
    final list = [for (final e in events) if (!e.endedBy(now)) e];
    list.sort((a, b) {
      final d = a.startsOn.compareTo(b.startsOn);
      return d != 0 ? d : a.endsOn.compareTo(b.endsOn);
    });
    return list;
  }

  static AcademicCalendar? tryParse(String campus, Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final events = <AcademicEvent>[
      for (final e in (m['events'] as List?) ?? const [])
        if (AcademicEvent.tryParse(e) case final ev?) ev,
    ];
    if (events.isEmpty) return null;
    final source = m['source'] is Map
        ? Map<String, dynamic>.from(m['source'] as Map)
        : const <String, dynamic>{};
    return AcademicCalendar(
      campus: campus,
      events: events,
      termLabel: HubBenefit._text(m['term_label']),
      sourceLabel: HubBenefit._text(source['label']),
      sourceUrl: HubBenefit._text(source['url']),
      checkedAt: HubBenefit._date(source['checked_at']),
    );
  }
}

/// 혜택 탭 한 번 그리는 데 필요한 것 전부.
class BenefitHubFeed {
  const BenefitHubFeed({
    required this.items,
    this.terms = const [],
    this.academic = const {},
    this.colleges = const {},
    this.syncedAt,
    this.isSample = false,
  });

  static const empty = BenefitHubFeed(items: []);

  final List<HubBenefit> items;
  final List<TermBand> terms;

  /// 학교 → 학사력(띠를 누르면 보이는 시트).
  final Map<String, AcademicCalendar> academic;

  /// 학교 → 단과대 목록(목업 ④ 고르기 순서). 제휴 수는 [councilCount] 로 센다.
  final Map<String, List<String>> colleges;
  final DateTime? syncedAt;

  /// 샘플 데이터면 화면에 「샘플」 표시를 단다 — 실제 허브와 헷갈리지 않게.
  final bool isSample;

  factory BenefitHubFeed.fromJson(Map<String, dynamic> json) {
    final items = <HubBenefit>[];
    final seen = <String>{};
    for (final raw in (json['items'] as List?) ?? const []) {
      final item = HubBenefit.tryParse(raw);
      if (item != null && seen.add(item.id)) items.add(item);
    }
    final terms = <TermBand>[
      for (final raw in (json['terms'] as List?) ?? const [])
        if (TermBand.tryParse(raw) case final t?) t,
    ];
    final academic = <String, AcademicCalendar>{};
    final rawAcademic = json['academic'];
    if (rawAcademic is Map) {
      rawAcademic.forEach((k, v) {
        if (AcademicCalendar.tryParse('$k', v) case final cal?) {
          academic['$k'] = cal;
        }
      });
    }
    final colleges = <String, List<String>>{};
    final rawColleges = json['colleges'];
    if (rawColleges is Map) {
      rawColleges.forEach((k, v) {
        if (v is List) {
          colleges['$k'] = [for (final c in v) if ('$c'.trim().isNotEmpty) '$c'];
        }
      });
    }
    return BenefitHubFeed(
      items: items,
      terms: terms,
      academic: academic,
      colleges: colleges,
      syncedAt: DateTime.tryParse('${json['synced_at'] ?? ''}'),
      isSample: json['sample'] == true,
    );
  }

  /// 마감된 것은 처음부터 뺀다(허브 화면 게시 기준과 같다).
  List<HubBenefit> live(DateTime now) => [
        for (final b in items)
          if (BenefitPeriod.of(b, now).kind != PeriodKind.closed ||
              b.nextRoundNotice != null)
            b,
      ];

  TermBand? termFor(String? campus, DateTime now) {
    for (final t in terms) {
      if ((t.campus == null || t.campus == campus) && t.visibleOn(now)) return t;
    }
    return null;
  }

  /// 띠를 눌렀을 때 보일 학사력. 남은 일정이 없으면 null(띠도 누를 수 없게).
  AcademicCalendar? academicFor(String? campus, DateTime now) {
    final cal = academic[campus];
    if (cal == null || cal.upcoming(now).isEmpty) return null;
    return cal;
  }

  /// 단과대 학생회 제휴. [college] 가 null 이면 학교 전체(총학) 것만.
  List<HubBenefit> council(String? campus, String? college, DateTime now) => [
        for (final b in live(now))
          if (b.origin == BenefitOrigin.council &&
              b.campus == campus &&
              b.college == college)
            b,
      ];

  int councilCount(String? campus, String? college, DateTime now) =>
      council(campus, college, now).length;

  List<HubBenefit> brand(DateTime now) => [
        for (final b in live(now))
          if (b.origin == BenefitOrigin.brand) b,
      ];

  List<HubBenefit> publicSupport(DateTime now) => [
        for (final b in live(now))
          if (b.origin == BenefitOrigin.publicSupport) b,
      ];

  /// 「지금 쓰기 좋은 혜택」 줄의 외부 · 학생회 몫. 우리 매장은 화면이 앞에 붙인다.
  /// 내 학교 · 단과대 것이 아닌 학생회 제휴는 넣지 않는다.
  List<HubBenefit> goodNow(String? campus, String? college, DateTime now) => [
        for (final b in live(now))
          if (b.goodNow &&
              BenefitPeriod.of(b, now).kind != PeriodKind.closed &&
              (b.origin != BenefitOrigin.council ||
                  (b.campus == campus &&
                      (b.college == null || b.college == college))))
            b,
      ];
}
