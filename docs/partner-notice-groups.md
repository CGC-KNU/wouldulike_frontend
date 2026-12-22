# 파트너 공지 그룹 클라이언트 변경

2026-12-15. 브랜치 `feat/partner-notice-groups`. 정책과 전체 검증 결과는 [dashboard 구현 기록](../../wouldulike_dashboard/devlogs/261215_파트너모드_공지그룹/08-implementation-results.md)에 있다.

기존 상세 링크 `wouldulike://partner/notices/{uuid}?restaurant_id={id}`와 문의 링크를 유지한다. 새 묶음 링크 `wouldulike://partner/notices?restaurant_id={id}`는 공지 UUID 없이 해당 매장 목록을 연다. 문의 목록 형식이나 매장 ID 없는 링크는 허용하지 않는다.

`main.dart`는 기존처럼 push payload의 `deep_link`를 공통 parser로 전달한다. `PARTNER_NOTICE_DIGEST`의 aggregate UUID는 묶음 ID이므로 공지 상세 ID로 사용하지 않는다. 기존 router의 로그인 대기·현재 매장 접근 검사를 재사용한다. 서버는 사용자·매장별 delivery와 매장별 Android tag/APNs collapse ID를 보낸다.

공지 요청이 거절되면 이전 본문·다음 공지를 지운다. 홈·읽음 요청의 권한 오류도 이전 공지 캐시를 정리한다. 기존 문의는 당시 제목과 대화·답변을 유지하고 `notice.available=false`일 때 ‘현재 열람할 수 없는 공지’를 표시하며 원문 링크를 제공하지 않는다. 그룹 메타데이터는 매장 응답과 UI에 포함하지 않는다.

```text
flutter test --no-pub test/partner_communication_test.dart test/partner_communication_widget_test.dart test/partner_deep_link_exit_test.dart
flutter analyze --no-pub lib/partner/communication_page.dart lib/partner/widgets/communication_entry.dart lib/services/deep_link_service.dart test/partner_communication_test.dart test/partner_communication_widget_test.dart
```

테스트 14개와 변경 파일 정적 분석이 통과했다. 실제 기기의 foreground/background/cold start 수신·OS 알림 병합과 구버전 앱 호환은 배포 단계에서 확인해야 한다. 이번 작업에서는 실제 push 발송·앱 배포를 하지 않았다.
