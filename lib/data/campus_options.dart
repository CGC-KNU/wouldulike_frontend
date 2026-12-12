/// 대학가(상권) 목록. 백엔드 `Restaurant.CAMPUS_CHOICES`/`User.CAMPUS_CHOICES`와
/// 동일한 문자열을 그대로 사용한다(코드화하지 않음).
const List<String> kCampusOptions = ['경북대', '영남대', '계명대'];

/// 식당 탭 캠퍼스 드롭다운의 '전체' 옵션 값.
const String kCampusFilterAll = 'ALL';

bool isKnownCampus(String? value) {
  return value != null && kCampusOptions.contains(value);
}

/// 대학가 지도 기준점(위도, 경도). 지도 홈에서 대학가를 고르면 이 위치로 이동하고,
/// 위치 권한이 없을 때 프로필 대학가의 기본 위치로 쓴다.
/// 캠퍼스 한가운데가 아니라 제휴 식당이 몰린 상권 가운데다. 캠퍼스 중심을 쓰면
/// 경북대는 북문 식당들이 검색창·필터 칩 밑으로 들어가 보이지 않았다.
const Map<String, (double, double)> kCampusCenters = {
  '경북대': (35.8928, 128.6088), // 북문
  '영남대': (35.8381, 128.7534),
  '계명대': (35.8551, 128.4930),
};
