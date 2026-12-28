/// 「다모아」 탭 한 줄 = 세틀라이트 허브 앱용 API(`GET /api/hub/app/items/`)의 혜택 하나.
///
/// 칸 뜻은 허브 「앱 연결 문서」(12/22 v0.2, 12/29 v1)를 따른다. 지켜야 할 것:
///   - **순서는 허브 순서 그대로.** 앱에서 다시 정렬하지 않는다(「오늘의 추천」도 앞쪽 그대로).
///   - **값이 없는 칸은 그리지 않는다.** 「조건 없음」 · 「매장 없음」처럼 없는 걸 글로 채우지 않는다.
///   - 마감 · D-day 는 [deadline] 으로 앱이 다시 센다 — 저장해 둔 목록을 다음 날 보여 줄 때 서버 값이 낡는다.
///   - 모르는 칸 · 묶음 · 버튼 종류가 와도 멈추지 않는다(모르는 값은 null · unknown).
///
/// 12/09 샘플(assets/benefit_hub/sample_feed.json)의 옛 칸(image_url · link_url · good_now …)도 계속 읽는다.
library;

import 'package:flutter/foundation.dart';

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
    final until = b.deadline ?? b.applyUntil;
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

/// 주 버튼 종류. 허브가 앱 · 쿠폰 · 상세 · 이벤트 · 원문 중에서 골라 준다.
enum CtaKind {
  app,
  coupon,
  detail,
  event,
  source,
  none,

  /// 이 앱이 모르는 새 종류 — 버튼은 그대로 그린다(문구 · 주소는 허브 것).
  unknown;

  static CtaKind parse(Object? raw) {
    for (final k in values) {
      if (k != unknown && k.name == raw) return k;
    }
    return unknown;
  }
}

/// 주 버튼. [label] · [url] 은 허브 것 그대로 쓴다.
class HubCta {
  const HubCta({required this.kind, required this.label, this.url});

  final CtaKind kind;
  final String label;
  final String? url;

  static HubCta? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final kind = CtaKind.parse(raw['kind']);
    final label = HubBenefit._text(raw['label']);
    if (kind == CtaKind.none) return const HubCta(kind: CtaKind.none, label: '');
    if (label == null) return null;
    return HubCta(kind: kind, label: label, url: HubBenefit._text(raw['url']));
  }
}

/// 가까운 매장을 아는지. **unknown 은 「모른다」라서 「매장 없음」이라고 쓰지 않는다.**
enum StoreState {
  /// 가까이 있다 — [HubBenefit.nearStore] 로 「경북대 441m」.
  near,

  /// 매장 자료는 있는데 반경 안에 없다.
  none,

  /// 매장 자료가 없는 브랜드(유니클로 · 교보문고 …).
  unknown,

  /// 매장과 상관없는 혜택(온라인 · 공공 지원).
  na;

  static StoreState parse(Object? raw) => switch (raw) {
        'near' => StoreState.near,
        'none' => StoreState.none,
        'unknown' => StoreState.unknown,
        _ => StoreState.na,
      };
}

class NearStore {
  const NearStore({required this.name, required this.meters, this.lat, this.lng});

  final String name;
  final int meters;
  final double? lat;
  final double? lng;

  /// 「경북대 441m」 · 「대구경대북문점 1.2km」
  String get label => meters < 1000
      ? '$name ${meters}m'
      : '$name ${(meters / 1000).toStringAsFixed(1)}km';

  static NearStore? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final name = HubBenefit._text(raw['name']);
    final m = HubBenefit._int(raw['m']);
    if (name == null || m == null) return null;
    double? d(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return NearStore(name: name, meters: m, lat: d(raw['lat']), lng: d(raw['lng']));
  }
}

/// 카테고리 묶음(허브 groups). 이름 · 차례는 허브 그대로, [count] 가 0 이면 숨긴다.
class BenefitGroup {
  const BenefitGroup({required this.key, required this.label, required this.count});

  final String key;
  final String label;
  final int count;

  static BenefitGroup? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = HubBenefit._text(raw['key']);
    final label = HubBenefit._text(raw['label']);
    if (key == null || label == null) return null;
    return BenefitGroup(key: key, label: label, count: HubBenefit._int(raw['count']) ?? 0);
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
    this.group,
    this.big,
    this.strengthLabel,
    this.condLine,
    this.priceFrom,
    this.priceTo,
    this.cta,
    this.appUrlIos,
    this.appUrlAndroid,
    this.nearStore,
    this.storeState = StoreState.na,
    this.deadline,
    this.popup = false,
    this.popupInfo,
    this.where,
    this.imageCredit,
    this.howTo,
    this.brand,
    this.icon,
    this.opensAt,
    this.undated = false,
    this.raw,
  });

  /// 받은 그대로의 항목(마감일은 날짜로 채움). 저장한 혜택이 허브 목록에서 빠져도 다시 그리려고 둔다.
  final Map<String, dynamic>? raw;

  /// 허브 묶음 키(food · cafe · cvs …). 묶음 이름은 [BenefitHubFeed.groups] 에서 찾는다.
  final String? group;

  /// 카드에서 가장 큰 글자 — 「20%」 · 「1+1」 · 「3,000원」. 없으면 [strengthLabel] 을 작은 배지로.
  final String? big;
  final String? strengthLabel;

  /// 상세 맨 위 조건 한 줄. 없으면 줄을 그리지 않는다.
  final String? condLine;
  final int? priceFrom;
  final int? priceTo;

  /// 주 버튼. null 이면(옛 샘플) [linkUrl] · [sourceUrl] 로 대신한다.
  final HubCta? cta;

  /// 허브의 `cta.url` 은 앱 종류일 때 iOS 앱스토어 주소라(12/23 확인, 앱 종류 전부) 안드로이드는 이걸 쓴다.
  final String? appUrlIos;
  final String? appUrlAndroid;
  final NearStore? nearStore;
  final StoreState storeState;

  /// 마감일. [applyUntil] 이 있으면 그것, 없으면 받은 날(today) + days_left.
  final DateTime? deadline;
  final bool popup;

  /// 팝업 정보(brand · addr · gift · venue …). 모양이 아직 바뀌는 중이라 통째로 둔다.
  final Map<String, dynamic>? popupInfo;
  final String? where;

  /// 사진 출처 — 공공누리 사진은 출처를 꼭 같이 보인다.
  final String? imageCredit;
  final String? howTo;

  /// 브랜드 이름(허브 brand). 없으면 [provider] 를 다듬어 쓴다.
  final String? brand;

  /// 그림 이름. 아직 허브가 안 보내는 칸 — 오면 앱의 규칙보다 먼저 쓴다(damoa_icons.dart).
  final String? icon;

  /// 열리는 시각(선착순 · 행사). 지난 시각도 그대로 온다 — 화면에는 [opensLater] 일 때만 쓴다.
  final DateTime? opensAt;

  /// 원문에 기간이 없다 — 상세에만 「기간은 원문 확인」을 쓴다(목록의 40% 라 줄마다 쓰지 않는다).
  final bool undated;

  bool opensLater(DateTime now) => opensAt?.isAfter(now) ?? false;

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

  /// 안드로이드인데 Google Play 주소가 없고 버튼 주소가 App Store 뿐이다 — 원문으로 보내고 문구도 「상세 보기」로.
  bool get _noAndroidApp {
    final c = cta;
    if (c == null || c.kind != CtaKind.app || appUrlAndroid != null) return false;
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    final url = c.url;
    return url != null && (url == appUrlIos || Uri.tryParse(url)?.host == 'apps.apple.com');
  }

  /// 누르면 바로 받는 버튼(앱 · 쿠폰)인지. 원문 · 상세로 가는 버튼은 시작 전에도 잠그지 않는다.
  bool get receivesDirectly =>
      !_noAndroidApp && (cta?.kind == CtaKind.app || cta?.kind == CtaKind.coupon);

  /// 받기 버튼이 갈 곳. 버튼이 없는 혜택(cta.kind none)이면 null.
  String? get outUrl {
    final c = cta;
    if (c != null) {
      if (c.kind == CtaKind.none) return null;
      if (_noAndroidApp) return sourceUrl;
      if (c.kind == CtaKind.app && defaultTargetPlatform == TargetPlatform.android) {
        return appUrlAndroid ?? c.url ?? sourceUrl;
      }
      return c.url ?? sourceUrl;
    }
    final link = linkUrl?.trim();
    if (link != null && link.isNotEmpty) return link;
    final src = sourceUrl?.trim();
    return (src == null || src.isEmpty) ? null : src;
  }

  bool get isSchoolWide => origin == BenefitOrigin.council && college == null;

  /// 버튼을 그릴지. 문구는 [ctaLabel].
  bool get hasButton => outUrl != null;

  /// 버튼 문구 — 허브 것 그대로. 안드로이드 앱 주소가 없으면 「상세 보기」, 옛 샘플은 「받으러 가기」.
  String get ctaLabel => _noAndroidApp ? '상세 보기' : cta?.label ?? '받으러 가기';

  /// 마감까지 남은 날. 지났으면 음수, 마감이 없으면 null. 저장한 목록도 오늘 기준으로 다시 센다.
  int? daysLeftOn(DateTime now) {
    final d = deadline;
    if (d == null) return null;
    return d.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  /// 마감 배지 — 0일 「오늘만」, 1~3일 「D-3」, 그 밖에는 배지 없음(허브 12/22).
  String? deadlineBadge(DateTime now) {
    final left = daysLeftOn(now);
    if (left == null || left < 0 || left > 3) return null;
    return left == 0 ? '오늘만' : 'D-$left';
  }

  /// 대학생 배지 — 학생 전용일 때만. 단과대 제휴는 「IT대학 한정」, 학교만 알면 「경북대 한정」, 없으면 「대학생 전용」.
  /// college 에는 「총동아리연합회」 같은 이름도 와서 대학 · 학부 · 학과로 끝날 때만 쓴다(허브 문서 v1.2).
  String? get studentBadge {
    if (studentScope != StudentScope.studentOnly) return null;
    final c = college;
    final where = c != null && RegExp(r'(대학|학부|학과)$').hasMatch(c) ? c : campus;
    return where == null ? '대학생 전용' : '$where 한정';
  }

  /// 「7,400원 → 4,900원」 — 두 값이 다 있을 때만.
  String? get priceLine {
    final from = priceFrom, to = priceTo;
    if (from == null || to == null) return null;
    return '${won(from)} → ${won(to)}';
  }

  /// 「경북대 441m」 — 가까이 있을 때만. unknown · none 은 아무것도 쓰지 않는다.
  String? get nearStoreLabel => storeState == StoreState.near ? nearStore?.label : null;

  /// 「16,900원」
  static String won(int v) {
    final s = v.abs().toString();
    final b = StringBuffer(v < 0 ? '-' : '');
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return '$b원';
  }

  static int? _int(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    return int.tryParse('${raw ?? ''}'.trim());
  }

  /// 허브가 대상을 못 찾으면 「원문에 없음」이라고 적어 보낸다 — 빈칸으로 본다.
  static String? _audience(Object? raw) {
    final s = _text(raw);
    return s == '원문에 없음' ? null : s;
  }

  static DateTime? _date(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String? _text(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    return s.isEmpty ? null : s;
  }

  /// 모르는 출처이거나 제목 · 한 줄이 비면 null — 목록에서 빠진다(화면이 깨지지 않게).
  /// [today] 는 응답의 `today`(허브가 days_left 를 센 날). 마감일이 없고 days_left 만 있을 때 쓴다.
  static HubBenefit? tryParse(Object? raw, {DateTime? today}) {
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
    final applyUntil = _date(m['apply_until']);
    final serverLeft = _int(m['days_left']);
    final deadline = applyUntil ??
        (serverLeft != null && today != null
            ? DateTime(today.year, today.month, today.day + serverLeft)
            : null);
    final popupInfo = m['popup_info'];
    // days_left 는 받은 날 기준이라 저장본에는 날짜로 바꿔 둔다.
    final snapshot = Map<String, dynamic>.from(m);
    if (applyUntil == null && deadline != null) {
      snapshot['apply_until'] = _ymd(deadline);
      snapshot.remove('days_left');
    }
    return HubBenefit(
      raw: snapshot,
      id: id,
      origin: origin,
      category: BenefitCategory.parse(m['category']),
      title: title,
      summary: summary,
      description: _text(m['description']),
      emoji: _text(m['emoji']),
      imageUrl: m['image'] is String ? _text(m['image']) : _text(m['image_url']),
      provider: _text(m['provider']),
      receiveAt: _text(m['receive_at']),
      audience: _audience(m['audience']),
      studentScope: StudentScope.parse(m['student_scope']),
      verifyMethod: _text(m['verify_method']),
      applyFrom: _date(m['apply_from']),
      applyUntil: applyUntil,
      always: m['always'] == true,
      undated: m['undated'] == true,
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
      group: _text(m['group']),
      big: _text(m['big']),
      strengthLabel: _text(m['strength_label']),
      condLine: _text(m['cond_line']),
      priceFrom: _int(m['price_from']),
      priceTo: _int(m['price_to']),
      cta: HubCta.tryParse(m['cta']),
      appUrlIos: _text(m['app_url_ios']),
      appUrlAndroid: _text(m['app_url_android']),
      nearStore: NearStore.tryParse(m['near_store']),
      storeState: StoreState.parse(m['store_state']),
      deadline: deadline,
      popup: m['popup'] == true,
      popupInfo: popupInfo is Map ? Map<String, dynamic>.from(popupInfo) : null,
      where: _text(m['where']),
      imageCredit: _text(m['image_credit']),
      howTo: _text(m['how_to']),
      brand: _text(m['brand']),
      icon: _text(m['icon']),
      opensAt: DateTime.tryParse(_text(m['opens_at']) ?? ''),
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
    this.url,
    this.key,
  });

  final String title;
  final DateTime startsOn;
  final DateTime endsOn;

  /// 이 줄의 원문(학교 공지 · 학사력 파일). 허브 `url`.
  final String? url;

  /// 허브 줄 종류(grade · return · season …). 계측용.
  final String? key;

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

  /// 띠 문구 — 시작 전이면 「시작까지 8일」, 진행 중이면 「마감까지 21일」 · 「오늘 마감」.
  /// 허브 phase · days_left 를 그대로 쓰지 않고 오늘 날짜로 다시 센다(저장한 목록 대비).
  String? bandLabel(DateTime now) {
    if (endedBy(now)) return null;
    final today = _day(now);
    if (today.isBefore(startsOn)) {
      return '시작까지 ${startsOn.difference(today).inDays}일';
    }
    final left = endsOn.difference(today).inDays;
    return left == 0 ? '오늘 마감' : '마감까지 $left일';
  }

  /// 허브 모양(label · from · to · url)과 12/09 샘플 모양(title · starts_on · ends_on)을 둘 다 읽는다.
  static AcademicEvent? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final m = Map<String, dynamic>.from(raw);
    final title = HubBenefit._text(m['label']) ?? HubBenefit._text(m['title']);
    final starts = HubBenefit._date(m['from']) ?? HubBenefit._date(m['starts_on']);
    if (title == null || starts == null) return null;
    final ends = HubBenefit._date(m['to']) ?? HubBenefit._date(m['ends_on']) ?? starts;
    return AcademicEvent(
      title: title,
      startsOn: starts,
      endsOn: ends.isBefore(starts) ? starts : ends,
      note: HubBenefit._text(m['note']),
      dateText: HubBenefit._text(m['date_text']),
      url: HubBenefit._text(m['url']),
      key: HubBenefit._text(m['key']),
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

  /// 허브 차례 그대로 첫 줄(끝난 줄은 건너뜀) — 「학사력 띠」에 쓴다. 없으면 띠를 숨긴다.
  AcademicEvent? firstLive(DateTime now) {
    for (final e in events) {
      if (!e.endedBy(now)) return e;
    }
    return null;
  }

  static AcademicCalendar? tryParse(String campus, Object? raw) {
    // 허브 앱 API: 학교 → 줄 목록(차례는 허브가 정함)
    if (raw is List) {
      final events = <AcademicEvent>[
        for (final e in raw)
          if (AcademicEvent.tryParse(e) case final ev?) ev,
      ];
      if (events.isEmpty) return null;
      return AcademicCalendar(campus: campus, events: events);
    }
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
    this.groups = const [],
    this.stale = false,
    this.staleDays = 0,
    this.today,
    this.total,
    this.savedAt,
    this.failed = false,
    this.picks = const [],
  });

  static const empty = BenefitHubFeed(items: []);

  /// 카테고리 묶음 — 이름 · 차례는 허브 그대로. 화면에는 [visibleGroups] 를 쓴다.
  final List<BenefitGroup> groups;

  /// 허브 갱신이 멈췄다. 목록은 그대로 두고 갱신 날짜만 작게 보인다.
  final bool stale;
  final int staleDays;

  /// 허브가 days_left 를 센 날(응답 `today`).
  final DateTime? today;

  /// 서버가 센 전체 건수(받은 [items] 보다 많으면 덜 받은 것).
  final int? total;

  /// 저장해 둔 목록을 보여 주는 중이면 그때 저장한 시각. 새로 받은 목록이면 null.
  final DateTime? savedAt;

  bool get fromCache => savedAt != null;

  /// 받지 못했고 저장해 둔 목록도 없다 — 화면은 공통 에러(다시 시도)를 보인다.
  final bool failed;

  static const failedEmpty = BenefitHubFeed(items: [], failed: true);

  BenefitHubFeed copyWith({DateTime? savedAt}) => BenefitHubFeed(
        items: items,
        terms: terms,
        academic: academic,
        colleges: colleges,
        syncedAt: syncedAt,
        isSample: isSample,
        groups: groups,
        stale: stale,
        staleDays: staleDays,
        today: today,
        total: total,
        savedAt: savedAt ?? this.savedAt,
        picks: picks,
      );

  final List<HubBenefit> items;

  /// 허브가 고른 「오늘의 추천」(12/28 부터 옴, 브랜드가 안 겹친다). [items] 에 있으면 같은 객체.
  final List<HubBenefit> picks;
  final List<TermBand> terms;

  /// 학교 → 학사력(띠를 누르면 보이는 시트).
  final Map<String, AcademicCalendar> academic;

  /// 학교 → 단과대 목록(목업 ④ 고르기 순서). 제휴 수는 [councilCount] 로 센다.
  final Map<String, List<String>> colleges;
  final DateTime? syncedAt;

  /// 샘플 데이터면 화면에 「샘플」 표시를 단다 — 실제 허브와 헷갈리지 않게.
  final bool isSample;

  factory BenefitHubFeed.fromJson(Map<String, dynamic> json) {
    final today = HubBenefit._date(json['today']);
    final items = <HubBenefit>[];
    final seen = <String>{};
    for (final raw in (json['items'] as List?) ?? const []) {
      final item = HubBenefit.tryParse(raw, today: today);
      if (item != null && seen.add(item.id)) items.add(item);
    }
    final byId = {for (final b in items) b.id: b};
    final picks = <HubBenefit>[];
    final rawPicks = json['picks'];
    if (rawPicks is List) {
      for (final raw in rawPicks) {
        if (raw is! Map) continue;
        final b = byId['${raw['id']}'] ?? HubBenefit.tryParse(raw['item'], today: today);
        if (b != null && !picks.contains(b)) picks.add(b);
      }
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
      groups: [
        for (final raw in (json['groups'] as List?) ?? const [])
          if (BenefitGroup.tryParse(raw) case final g?) g,
      ],
      stale: json['stale'] == true,
      staleDays: HubBenefit._int(json['stale_days']) ?? 0,
      today: today,
      total: HubBenefit._int(json['total']),
      picks: picks,
    );
  }

  /// 「오늘의 추천」 — 허브가 고른 [picks] 그대로. 없으면(옛 저장본) 목록 앞에서 [count] 개. 마감 지난 건 뺀다.
  List<HubBenefit> featured(DateTime now, {int count = 10}) {
    final chosen = [for (final b in picks) if (_isLive(b, now)) b];
    return (chosen.isNotEmpty ? chosen : live(now)).take(count).toList();
  }

  static bool _isLive(HubBenefit b, DateTime now) =>
      BenefitPeriod.of(b, now).kind != PeriodKind.closed || b.nextRoundNotice != null;

  /// 보일 묶음 — 허브 차례 그대로, 0 건 묶음은 숨긴다. 저장한 목록이면 마감이 빠져 0 이 될 수 있어 다시 센다.
  List<BenefitGroup> visibleGroups(DateTime now) {
    final counts = <String, int>{};
    for (final b in live(now)) {
      final g = b.group;
      if (g != null) counts[g] = (counts[g] ?? 0) + 1;
    }
    return [
      for (final g in groups)
        if (g.count > 0 && (counts[g.key] ?? 0) > 0) g,
    ];
  }

  /// 한 묶음의 혜택 — 허브 순서 그대로.
  List<HubBenefit> inGroup(String key, DateTime now) => [
        for (final b in live(now))
          if (b.group == key) b,
      ];

  /// 학사력 띠 — 내 학교의 첫 줄. 없으면 null(띠 숨김).
  AcademicEvent? academicBand(String? campus, DateTime now) =>
      academic[campus]?.firstLive(now);

  /// 마감된 것은 처음부터 뺀다(허브 화면 게시 기준과 같다).
  List<HubBenefit> live(DateTime now) => [
        for (final b in items)
          if (_isLive(b, now)) b,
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
