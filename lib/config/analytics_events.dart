/// 이벤트 **이름**. 문자열이 아니라 전용 타입이다.
///
/// 왜 문자열이 아닌가 — 예전에는 `logEvent('mission_banner_tap', …)` 처럼
/// 문자열을 직접 넘길 수 있었다. 그러면 오타가 나도 컴파일이 통과하고
/// **데이터만 조용히 사라진다.** 그리고 아래 목록이 「이 앱이 찍는 것의 목록」
/// 구실을 못 하게 된다 — 2026-09 수집 점검 때 이 목록만 보고 판정했다가
/// 「안 부르는 이벤트 5개」를 잘못 세었다(문자열로 찍던 6개를 놓쳤다).
///
/// 생성자가 비공개라 **이 파일 밖에서는 새로 만들 수 없다.** 새 이벤트는
/// 반드시 아래에 한 줄로 선언해야 하고, 그러면 목록이 다시 사실이 된다.
class AnalyticsEvent {
  const AnalyticsEvent._(this.name);

  /// Firebase 에 보내는 실제 이름.
  final String name;

  @override
  String toString() => name;
}

/// Firebase Analytics 이벤트명 및 파라미터 키 상수
class AnalyticsEvents {
  AnalyticsEvents._();
  static const AnalyticsEvent partnerAccessFailed = AnalyticsEvent._('partner_access_failed');
  static const AnalyticsEvent partnerModeEnter = AnalyticsEvent._('partner_mode_enter');
  /// MY 의 '파트너 모드' 진입 시도. result: owner / non_owner / signed_out / unavailable.
  static const AnalyticsEvent partnerModeEntryTry = AnalyticsEvent._('partner_mode_entry_try');
  /// 파트너 모드 로그인(매장 PIN). result: success / wrongPin / locked / blocked / failed.
  static const AnalyticsEvent partnerPinLogin = AnalyticsEvent._('partner_pin_login');
  /// 회원 탈퇴가 끝난 순간. withdraw_reason: 고른 이유 코드, 안 골랐으면 none.
  static const AnalyticsEvent accountWithdraw = AnalyticsEvent._('account_withdraw');

  /// 약관 · 광고 수신 동의 저장. entry_point: signup · notice · owner · my, result: success · error.
  /// 무엇에 동의했는지는 서버에만 남긴다.
  static const AnalyticsEvent consentSave = AnalyticsEvent._('consent_save');
  static const AnalyticsEvent partnerRequestFailed = AnalyticsEvent._('partner_request_failed');
  static const AnalyticsEvent partnerReportOpenFailed = AnalyticsEvent._('partner_report_open_failed');
  /// 화면에 에러가 나갔다(1210 에러 화면 통일). screen · kind(offline/server/auth/serverMessage/external) ·
  /// status(HTTP, 없으면 0) · shape(box/screen/snack/dialog). 화면에는 원인을 쓰지 않고 여기로만 남긴다.
  static const AnalyticsEvent appError = AnalyticsEvent._('app_error');

  // ========== 이벤트명 ==========
  // ----- 혜택 탭(왼쪽 탭, 준비 단계 · BENEFIT_TAB 빌드에서만) -----
  /// 혜택 탭 카드 · 줄을 누름. benefit_id · benefit_origin(council/brand/public) · list_name(섹션) · position.
  static const AnalyticsEvent benefitCardClick = AnalyticsEvent._('benefit_card_click');
  /// 다모아 카드 · 줄 노출(절반 이상 1초, 세션에 한 번). 추천 · 묶음 · 우리 매장(benefit_origin=store).
  static const AnalyticsEvent benefitImpression = AnalyticsEvent._('benefit_impression');
  /// 다모아 카테고리 칩. benefit_group(전체는 all).
  static const AnalyticsEvent benefitGroupSelect = AnalyticsEvent._('benefit_group_select');
  /// 다모아 목록을 못 받아 「다시 시도」를 누름.
  static const AnalyticsEvent benefitRetry = AnalyticsEvent._('benefit_retry');
  /// 받기 ↗ — 외부 사이트로 보냄. 방학 베타에서 클릭이 많은 수집처만 남기는 근거(목업 ② 4번).
  static const AnalyticsEvent benefitOutlink = AnalyticsEvent._('benefit_outlink');
  /// 단과대 고르기 시트를 닫음. result: saved / later, college.
  static const AnalyticsEvent benefitCollegeSelect = AnalyticsEvent._('benefit_college_select');
  /// 다모아 하트(찜) — action: add / remove. 찜한 혜택은 기기에만 있어 찜 수는 이 이벤트로만 센다.
  static const AnalyticsEvent benefitSaveToggle = AnalyticsEvent._('benefit_save_toggle');
  static const AnalyticsEvent benefitCalendarOpen = AnalyticsEvent._('benefit_calendar_open');
  /// 로그인 전 둘러보기에서 로그인하러 감. entry_point: signup_card / damoa / tab_home / tab_my.
  static const AnalyticsEvent benefitGuestLogin = AnalyticsEvent._('benefit_guest_login');
  static const AnalyticsEvent couponRedeemed = AnalyticsEvent._('coupon_redeemed');
  /// 쿠폰 발급 (전환율 계산용: restaurant_id, coupon_issue_source)
  ///
  /// **사용자의 행동이 아니다.** 지갑 목록을 이전과 비교해 새로 보인 쿠폰에 찍는다
  /// (coupon_service.dart `_logNewCouponsFromDiff`). 자동 지급 쿠폰이 화면에
  /// 처음 보이기만 해도 찍히므로, 전환율의 **분모로 쓰면 안 된다** —
  /// 9월 발급 780건 중 489건이 추천코드 자동 지급이었고 그중 쓰인 건 1장이다.
  /// 「받았다」는 아래 [couponClaim] 이 맡는다. 이 이벤트는 「보였다」로 남긴다
  /// (바꾸면 과거 데이터와 뜻이 달라져 비교가 끊긴다).
  static const AnalyticsEvent couponIssued = AnalyticsEvent._('coupon_issued');
  /// 사용자가 「받기」를 눌러 **발급이 성공한 순간**. 화면에 보인 것은 찍지 않는다.
  ///
  /// [couponIssued] 와 달리 분모·분자로 쓸 수 있다. 심은 곳은 네 군데 —
  /// 한정쿠폰 시트 · 추천코드 시트 · 환영 미션 보상 · 스탬프 리워드.
  /// 서버 응답이 성공일 때만 찍어, 실패한 시도가 수령으로 섞이지 않게 한다.
  static const AnalyticsEvent couponClaim = AnalyticsEvent._('coupon_claim');
  static const AnalyticsEvent backButtonClick = AnalyticsEvent._('back_button_click');
  static const AnalyticsEvent appSessionStart = AnalyticsEvent._('app_session_start');
  static const AnalyticsEvent appRevisit = AnalyticsEvent._('app_revisit');
  static const AnalyticsEvent stampIssued = AnalyticsEvent._('stamp_issued');
  static const AnalyticsEvent stampRewardCouponIssued = AnalyticsEvent._('stamp_reward_coupon_issued');
  static const AnalyticsEvent restaurantFavoriteToggle = AnalyticsEvent._('restaurant_favorite_toggle');
  static const AnalyticsEvent restaurantDetailScroll = AnalyticsEvent._('restaurant_detail_scroll');
  static const AnalyticsEvent restaurantDetailOpen = AnalyticsEvent._('restaurant_detail_open');
  static const AnalyticsEvent restaurantDetailClose = AnalyticsEvent._('restaurant_detail_close');
  static const AnalyticsEvent restaurantDetailCtaClick = AnalyticsEvent._('restaurant_detail_cta_click');
  static const AnalyticsEvent userSignupCompleted = AnalyticsEvent._('user_signup_completed');
  /// 쿠폰 발급 경로별 보유량 (issue_key 기반)
  static const AnalyticsEvent couponIssueBreakdown = AnalyticsEvent._('coupon_issue_breakdown');

  // ===== 온보딩(튜토리얼) =====
  /// 로그인 전 인삿말 컷 노출 (step: 1부터)
  static const AnalyticsEvent onboardingIntroView = AnalyticsEvent._('onboarding_intro_view');
  static const AnalyticsEvent onboardingIntroComplete = AnalyticsEvent._('onboarding_intro_complete');
  /// 보상 플로우에서 식당 선택
  static const AnalyticsEvent onboardingRestaurantPick = AnalyticsEvent._('onboarding_restaurant_pick');
  /// 룰렛 연출 후 쿠폰 공개 (coupon_count: 0이면 조회 실패/미발급)
  static const AnalyticsEvent onboardingCouponReveal = AnalyticsEvent._('onboarding_coupon_reveal');
  static const AnalyticsEvent onboardingGuideView = AnalyticsEvent._('onboarding_guide_view');
  static const AnalyticsEvent onboardingComplete = AnalyticsEvent._('onboarding_complete');

  // ===== 기존 발화부 상수화 =====
  // 아래 둘은 코드에 문자열 리터럴로 박혀 있던 것을 상수로 끌어올린 것이다.
  // 이벤트명은 그대로라 기존 데이터와 이어진다.
  static const AnalyticsEvent homeBannerClick = AnalyticsEvent._('home_banner_click');
  /// 푸시 알림 탭. 'notification_open'은 Firebase 예약 이벤트명이라 logEvent가
  /// ArgumentError로 거부해 한 건도 쌓이지 않았다 — 같은 이름으로 되돌리지 말 것.
  static const AnalyticsEvent pushOpen = AnalyticsEvent._('push_open');
  static const AnalyticsEvent tabView = AnalyticsEvent._('tab_view');
  static const AnalyticsEvent couponPageView = AnalyticsEvent._('coupon_page_view');
  static const AnalyticsEvent affiliateCategoryClick = AnalyticsEvent._('affiliate_category_click');
  static const AnalyticsEvent affiliateRestaurantClick = AnalyticsEvent._('affiliate_restaurant_click');
  static const AnalyticsEvent referralCodeInputClick = AnalyticsEvent._('referral_code_input_click');
  static const AnalyticsEvent kakaoInviteClick = AnalyticsEvent._('kakao_invite_click');
  /// 친구 초대 공유 시도의 결과 (method: kakao · copy, result: launched · failed · copied, entry_point: my · invite_screen).
  /// kakao 의 launched 는 카카오톡(또는 웹 공유)을 **열었다**는 뜻이지 친구에게 보냈다는 보장은 아니다 —
  /// SDK 가 전송 완료를 알려주지 않는다. kakao_invite_click 은 버튼 탭이고 이쪽은 그 다음 결과다.
  static const AnalyticsEvent inviteShare = AnalyticsEvent._('invite_share');

  // ===== 첫 쿠폰 보강 (룰렛·로그인) =====
  /// 룰렛 회전 시작 (연출 시작 시점, attempt_no: 1부터)
  static const AnalyticsEvent rouletteSpin = AnalyticsEvent._('roulette_spin');
  /// 로그인 전 당첨 화면에서 "로그인하고 쿠폰 받기" 탭
  static const AnalyticsEvent rouletteClaimClick = AnalyticsEvent._('roulette_claim_click');
  /// 카카오 인증 시작
  static const AnalyticsEvent loginStart = AnalyticsEvent._('login_start');
  /// 인증 종료 — 성공·취소·오류를 result로 구분한다
  static const AnalyticsEvent loginCompleted = AnalyticsEvent._('login_completed');

  // ===== 마일리지 · 식사권 응모 =====
  // 적립 건수·금액의 정본은 서버 원장(MileageEvent)이다. 앱 로그는 누락될 수
  // 있어 계약 수치로 쓰지 않는다. 그래서 'mileage_earn' 같은 적립 합계 이벤트는
  // 두지 않고, 앱에서만 보이는 흐름(링크 진입 → 적립 시도 결과)만 남긴다.
  /// OS 밖에서 들어온 딥링크 처리 (source: link_stream · initial_link · push_tap)
  static const AnalyticsEvent deepLinkOpen = AnalyticsEvent._('deep_link_open');
  /// QR 방문 적립 시도 결과. 적립 실패·한도 초과·비로그인까지 result로 남긴다.
  /// 푸시 탭은 적립을 요청하지 않으므로 남지 않는다.
  static const AnalyticsEvent qrVisitCredit = AnalyticsEvent._('qr_visit_credit');
  /// 기획전 상세 열림 (store_count = 그 기획전에 걸린 매장 수). 0이면 "선별 매장 0곳" 결함이다.
  static const AnalyticsEvent featuredView = AnalyticsEvent._('featured_view');
  /// QR 링크로 앱이 열림 (restaurant_id, link_source=src). 적립·발급 응답을 기다리지 않고 바로 남긴다.
  static const AnalyticsEvent qrEntry = AnalyticsEvent._('qr_entry');
  /// QR 방문 처리 결과 (result: credited · daily_limit_reached · network_error 등, coupon_issued)
  static const AnalyticsEvent qrVisitResult = AnalyticsEvent._('qr_visit_result');
  /// QR 진입 후 분기 시트가 열림 (branch: reward_ready · coupon_arrived · coupon_held · stamp_progress · stamp_done_today)
  static const AnalyticsEvent qrEntryShown = AnalyticsEvent._('qr_entry_shown');
  /// 분기 시트에서 고른 행동 (action: use_coupon · add_stamp · later · view_store)
  static const AnalyticsEvent qrEntryAction = AnalyticsEvent._('qr_entry_action');
  /// 쿠폰 PIN 다음 "스탬프 몇 개 찍을까요?" 선택 (action: add_stamp · skip, count: 고른 개수)
  static const AnalyticsEvent couponDoneStampPrompt = AnalyticsEvent._('coupon_done_stamp_prompt');
  /// 쿠폰·스탬프 직후 한 줄 만족도 시트가 열림 (trigger: coupon · stamp, 1214)
  static const AnalyticsEvent visitFeedbackShown = AnalyticsEvent._('visit_feedback_shown');
  /// 한 줄 만족도 보냄 (tags: 고른 코드 쉼표, has_comment: 0·1, reward: 보상 쿠폰 받음 0·1 — 글 본문은 보내지 않는다)
  static const AnalyticsEvent visitFeedbackSubmit = AnalyticsEvent._('visit_feedback_submit');
  /// 한 줄 만족도 「다음에 할게요」·바깥 눌러 닫음
  static const AnalyticsEvent visitFeedbackSkip = AnalyticsEvent._('visit_feedback_skip');
  /// 마일리지 상점(응모 목록) 진입
  static const AnalyticsEvent ticketPurchaseView = AnalyticsEvent._('ticket_purchase_view');
  /// 식사권 응모 확정 (마일리지 차감 성공)
  static const AnalyticsEvent ticketPurchase = AnalyticsEvent._('ticket_purchase');
  /// 응모 실패 — fail_reason으로 사유를 구분한다
  static const AnalyticsEvent ticketPurchaseFailed = AnalyticsEvent._('ticket_purchase_failed');
  /// 추첨 결과 확인
  static const AnalyticsEvent drawResultView = AnalyticsEvent._('draw_result_view');
  // 식사권은 당첨되면 쿠폰함의 일반 쿠폰(issue_key RAFFLE_WIN:)이 되어 PIN 으로 쓴다.
  // 별도 승인 화면이 없으므로 사용은 coupon_redeem_* 에서 coupon_issue_source=RAFFLE_WIN 으로 거른다.

  // ===== 미션 트랙 =====
  static const AnalyticsEvent missionTrackView = AnalyticsEvent._('mission_track_view');
  /// 개별 미션 달성 (서버 응답 기준)
  static const AnalyticsEvent missionCompleted = AnalyticsEvent._('mission_completed');
  /// "리워드 받기" 요청 결과 (result: success · error) — 달성과 반드시 분리해 집계한다.
  /// 수령 수는 result=success 로 거른다.
  static const AnalyticsEvent missionRewardClaim = AnalyticsEvent._('mission_reward_claim');

  // ===== 쿠폰 사용 =====
  static const AnalyticsEvent couponUseScreenView = AnalyticsEvent._('coupon_use_screen_view');
  /// PIN 확인 요청 시점 (성공·실패 이전)
  static const AnalyticsEvent couponRedeemAttempt = AnalyticsEvent._('coupon_redeem_attempt');
  /// 차감 실패 — fail_reason으로 사유를 구분한다
  static const AnalyticsEvent couponRedeemFailed = AnalyticsEvent._('coupon_redeem_failed');

  // ===== 노출 · 탐색 =====
  /// 홈 배너 노출 (뷰포트 50% · 1초 · 인상당 1회).
  /// banner_type 으로 가른다 — promo(트렌드 가로배너) · featured(기획전 세로배너). 클릭(home_banner_click)도 같다.
  static const AnalyticsEvent homeBannerImpression = AnalyticsEvent._('home_banner_impression');
  /// 매장 카드 노출 (동일 규칙)
  static const AnalyticsEvent restaurantListImpression = AnalyticsEvent._('restaurant_list_impression');
  /// 검색어 확정 (엔터·디바운스 종료)
  static const AnalyticsEvent restaurantSearchSubmit = AnalyticsEvent._('restaurant_search_submit');
  /// 매장 목록 필터 선택 (카테고리·혜택 칩)
  static const AnalyticsEvent affiliateFilterClick = AnalyticsEvent._('affiliate_filter_click');
  /// 매장 목록 대학가 필터 선택
  static const AnalyticsEvent affiliateCampusFilterClick = AnalyticsEvent._('affiliate_campus_filter_click');
  /// 매장 목록 정렬 변경
  static const AnalyticsEvent affiliateSortClick = AnalyticsEvent._('affiliate_sort_click');

  // ===== 지도 홈 =====
  /// 지도 마커 탭 (restaurant_id, benefit: coupon|stamp|none)
  static const AnalyticsEvent mapMarkerClick = AnalyticsEvent._('map_marker_click');
  /// 마커 미리보기 카드 탭 → 상세
  static const AnalyticsEvent mapPreviewClick = AnalyticsEvent._('map_preview_click');
  /// 지도 홈 하단 시트 탭 전환 (tab: restaurants|wallet)
  static const AnalyticsEvent homeSheetTabClick = AnalyticsEvent._('home_sheet_tab_click');
  /// 현재 위치 버튼 (granted: 위치를 받았는지)
  static const AnalyticsEvent mapLocateClick = AnalyticsEvent._('map_locate_click');

  // ===== 홈 배너 · 블록 =====
  // 아래 넷은 2026-09 까지 **문자열로만** 찍혀 상수 목록에 없었다. 그래서 이
  // 파일을 「찍는 것의 목록」으로 믿을 수 없었다(수집 점검 0924).
  /// 홈 미션 배너 탭
  static const AnalyticsEvent missionBannerTap = AnalyticsEvent._('mission_banner_tap');
  /// 홈 기획전 블록 탭
  static const AnalyticsEvent promoBlockTap = AnalyticsEvent._('promo_block_tap');
  /// 친구 초대 배너 탭
  static const AnalyticsEvent inviteBannerTap = AnalyticsEvent._('invite_banner_tap');
  /// 친구 초대 배너 닫기
  static const AnalyticsEvent inviteBannerDismiss = AnalyticsEvent._('invite_banner_dismiss');

  // ===== 앱 내 설문 (서버설계 Rev.6 7절) =====
  /// 설문 화면 열림. entry = push · home_promo · home_featured · wallet_card · deeplink
  static const AnalyticsEvent surveyView = AnalyticsEvent._('survey_view');
  /// 시작하기 누름
  static const AnalyticsEvent surveyStart = AnalyticsEvent._('survey_start');
  /// 응답 제출 성공
  static const AnalyticsEvent surveySubmit = AnalyticsEvent._('survey_submit');
  /// 제출 뒤 보상 쿠폰을 받음
  static const AnalyticsEvent surveyCouponClaim = AnalyticsEvent._('survey_coupon_claim');

  // ===== 실패 · 설정 =====
  /// 스탬프 적립 실패
  static const AnalyticsEvent stampAddFailed = AnalyticsEvent._('stamp_add_failed');
  /// 이벤트/프로모션 알림 on·off
  static const AnalyticsEvent notificationSettingToggle = AnalyticsEvent._('notification_setting_toggle');

  // ========== 파라미터 키 ==========
  static const String paramCouponCode = 'coupon_code';
  static const String paramRestaurantId = 'restaurant_id';
  static const String paramRestaurantName = 'restaurant_name';
  static const String paramFromScreen = 'from_screen';
  static const String paramIsReturning = 'is_returning';
  static const String paramInactiveMinutes = 'inactive_minutes';
  static const String paramStampCountAfter = 'stamp_count_after';
  static const String paramCouponCount = 'coupon_count';
  static const String paramAction = 'action';
  static const String paramTrigger = 'trigger';
  static const String paramScore = 'score';
  static const String paramTags = 'tags';
  static const String paramHasComment = 'has_comment';
  static const String paramReward = 'reward';
  static const String paramScrollDepth = 'scroll_depth';
  static const String paramSchoolCode = 'school_code';
  static const String paramCollegeCode = 'college_code';
  static const String paramDepartmentCode = 'department_code';
  static const String paramCampus = 'campus';
  static const String paramIssueSource = 'issue_source';
  static const String paramCount = 'count';
  static const String paramDetailSessionId = 'detail_session_id';
  static const String paramDurationMs = 'duration_ms';
  static const String paramExitType = 'exit_type';
  static const String paramCta = 'cta';
  static const String paramSource = 'source';
  /// 혜택 탭 항목 id (세틀라이트 허브 항목)
  static const String paramBenefitId = 'benefit_id';
  /// council · brand · public
  static const String paramBenefitOrigin = 'benefit_origin';
  /// 다모아 묶음 키(허브 group: food · cafe · cvs …)
  static const String paramBenefitGroup = 'benefit_group';
  /// 다모아 주 버튼 종류(허브 cta.kind: app · coupon · detail · event · source · none)
  static const String paramCtaKind = 'cta_kind';
  /// 다모아 가까운 매장 상태(near · none · unknown · na)
  static const String paramStoreState = 'store_state';
  /// 다모아에서 밖으로 나간 버튼(cta · source · calendar)
  static const String paramButton = 'button';
  /// 단과대 이름(혜택 탭 학생회 제휴)
  static const String paramCollege = 'college';
  static const String paramPrevRestaurantId = 'prev_restaurant_id';
  static const String paramPrevSource = 'prev_source';
  /// 쿠폰 사용 시 발급 경로 (기획전 쿠폰 처리량 분석용, campaign_code 우선)
  static const String paramCouponIssueSource = 'coupon_issue_source';
  /// 쿠폰 타입 코드 (WELCOME_3000 등)
  static const String paramCouponTypeCode = 'coupon_type_code';
  /// 이번 요청으로 적립된 스탬프 수량
  static const String paramStampAddedCount = 'stamp_added_count';
  /// 온보딩 컷/단계 번호 (1부터)
  static const String paramStep = 'step';
  /// 사용자가 건너뛰기로 종료했는지
  static const String paramSkipped = 'skipped';

  // ===== 조인 키 =====
  /// 온보딩~첫 쿠폰 구간을 잇는 세션 키. 온보딩 진입 시 1회 생성한다.
  static const String paramFirstpickSessionId = 'firstpick_session_id';
  /// 추첨 회차 식별자
  static const String paramDrawRound = 'draw_round';
  /// 응모 대상 식사권(래플) id
  static const String paramRaffleId = 'raffle_id';

  // ===== 결과 · 실패 =====
  /// 실패 사유 (insufficient_points · network 등)
  static const String paramFailReason = 'fail_reason';
  /// 처리 결과 (success · cancelled · error 등)
  static const String paramResult = 'result';
  static const String paramWithdrawReason = 'withdraw_reason';

  // ===== 로그인 =====
  static const String paramMethod = 'method';
  static const String paramEntryPoint = 'entry_point';
  static const String paramIsNewUser = 'is_new_user';
  static const String paramAuthState = 'auth_state';

  // ===== 룰렛 =====
  /// 룰렛 시도 횟수 (1부터)
  static const String paramAttemptNo = 'attempt_no';

  // ===== 마일리지 =====
  static const String paramPoints = 'points';
  static const String paramPointsSpent = 'points_spent';
  static const String paramBalance = 'balance';
  static const String paramBalanceAfter = 'balance_after';
  /// 적립 유형 (qr · first_visit_bonus 등)
  static const String paramEarnType = 'earn_type';
  /// 해당 래플의 누적 응모 수
  static const String paramEntriesCount = 'entries_count';
  static const String paramIsWinner = 'is_winner';
  static const String paramPrizeType = 'prize_type';

  // ===== 딥링크 · QR 방문 =====
  /// 링크 자체에 붙은 출처 표기 (src=qr · share 등, 없으면 none).
  /// 앱에 들어온 통로(source)와 다르다 — 같은 QR도 link_stream·initial_link 로 들어온다.
  static const String paramLinkSource = 'link_source';
  /// 사용자가 넣은 학생회·이벤트 쿠폰 코드 (coupon_claim) — 어느 게시물에서 왔는지 가른다.
  /// 친구 초대 코드는 개인에게 묶인 값이라 싣지 않는다.
  /// 같은 이벤트의 link_source 는 code_link · code_qr · manual(직접 입력) · none(src 없는 링크).
  static const String paramEntryCode = 'entry_code';
  /// 딥링크가 연 화면 (DeepLinkScreen 이름)
  static const String paramTargetScreen = 'target_screen';

  // ===== 식사권 =====
  static const String paramVoucherId = 'voucher_id';
  static const String paramFaceValue = 'face_value';

  // ===== 미션 =====
  static const String paramMissionId = 'mission_id';
  static const String paramStepIndex = 'step_index';
  static const String paramRewardType = 'reward_type';
  static const String paramDoneCount = 'done_count';
  static const String paramTotalCount = 'total_count';
  /// 미션 화면 진입 경로 (home_banner · wallet 등)
  static const String paramEntry = 'entry';

  // ===== 쿠폰 사용 =====
  /// 만료 임박 여부 (normal · soon)
  static const String paramExpiryState = 'expiry_state';

  // ===== 노출 · 탐색 =====
  static const String paramBannerType = 'banner_type';
  static const String paramBannerId = 'banner_id';
  static const String paramBannerIndex = 'banner_index';
  // 노출과 클릭을 붙여서 CTR을 내려면 **이름과 값이 같아야** 한다.
  // 예전에는 home_banner_click 쪽에서 문자열로 직접 써서, 오타가 나도
  // 컴파일이 통과하고 데이터만 조용히 사라졌다.
  static const String paramBannerTitle = 'banner_title';
  static const String paramBannerUrl = 'banner_url';
  static const String paramBannerSource = 'banner_source';
  /// 기획전 코드 (featured_view · 기획전 배너 노출·클릭)
  static const String paramCampaignCode = 'campaign_code';
  static const String paramListIndex = 'list_index';
  static const String paramListType = 'list_type';
  /// 어느 목록인지 (affiliate · affiliate_general · home · search)
  static const String paramListName = 'list_name';
  /// 목록에서 몇 번째 자리인지 (0부터)
  static const String paramPosition = 'position';
  static const String paramZone = 'zone';
  static const String paramCategory = 'category';
  static const String paramKeyword = 'keyword';
  static const String paramResultCount = 'result_count';
  static const String paramHasResult = 'has_result';

  // ===== 설정 · 알림 =====
  static const String paramChannel = 'channel';
  static const String paramEnabled = 'enabled';
  /// 알림 캠페인 구분 (draw_result · mission_remind 등)
  static const String paramCampaign = 'campaign';

  // ===== 상세 =====
  /// 스크롤 도달 비율 (%) — px 기반 scroll_depth와 별도로 기기 간 비교에 쓴다
  static const String paramScrollRatio = 'scroll_ratio';
}
