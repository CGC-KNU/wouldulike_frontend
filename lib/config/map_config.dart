/// 네이버 지도(NCP Maps) 설정.
///
/// Client ID 는 NCP 콘솔 > Maps > Application 의 "Client ID" 값이다.
/// iOS 번들 ID / Android 패키지명이 등록된 앱에서만 동작하므로, 카카오 네이티브 키처럼
/// 앱에 넣어 두어도 된다. 빌드 때 `--dart-define=NAVER_MAP_CLIENT_ID=...` 로 덮어쓸 수 있다.
library;

const String _kNaverMapClientIdDefault = '3a0yeaalv6';

const String kNaverMapClientId = String.fromEnvironment(
  'NAVER_MAP_CLIENT_ID',
  defaultValue: _kNaverMapClientIdDefault,
);

/// Client ID 가 없으면 지도 대신 안내 배경을 그린다(목록·지갑 시트는 그대로 동작).
bool get isNaverMapConfigured => kNaverMapClientId.trim().isNotEmpty;

/// main() 에서 FlutterNaverMap().init() 이 성공하면 true. 초기화 전에 NaverMap 을 그리면
/// assert 로 죽으므로(초기화 실패·위젯 테스트) 그때는 안내 배경을 그린다.
bool naverMapReady = false;
