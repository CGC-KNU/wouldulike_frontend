/// 혜택 한 건 → 그림. 목업 「혜택아이콘_모음집_1224」의 규칙(rules.py)과 그림 목록을 옮기고
/// 1229 에 가구 · 우유 · 가전 그림 3개를 더한 것.
///
/// 허브가 `icon` 칸을 보내면 그것을 쓰고, 없으면 글에서 고른다. **차례가 규칙이다** — 위에서부터 먼저 맞는 것.
library;

import 'hub_benefit.dart';

/// 그림 이름 → 바탕색(그림마다 고정).
const Map<String, int> damoaIconTiles = {
  'all': 0xFFEEF4FF,
  'food': 0xFFFFF4D6,
  'cafe': 0xFFEEF4FF,
  'cvs': 0xFFE0F2FE,
  'life': 0xFFFDECEC,
  'play': 0xFFFFF4D6,
  'subscription': 0xFFF3E8FF,
  'youth': 0xFFE7F5EC,
  'council': 0xFFEEF4FF,
  'store': 0xFFF3E8FF,
  'popup': 0xFFFDECEC,
  'pizza': 0xFFFFF4D6,
  'chicken': 0xFFFDECEC,
  'hamburger': 0xFFFFF4D6,
  'meat': 0xFFFDECEC,
  'sushi': 0xFFFDECEC,
  'rice': 0xFFFFF4D6,
  'stew': 0xFFFFF4D6,
  'noodle': 0xFFFDECEC,
  'snack': 0xFFE7F5EC,
  'lunchbox': 0xFFE7F5EC,
  'salad': 0xFFE0F2FE,
  'sandwich': 0xFFE7F5EC,
  'fruit': 0xFFFDECEC,
  'hotsnack': 0xFFFFF4D6,
  'bread': 0xFFFFF4D6,
  'donut': 0xFFE0F2FE,
  'cake': 0xFFFDECEC,
  'icecream': 0xFFE0F2FE,
  'chips': 0xFFE0F2FE,
  'tea': 0xFFFFF4D6,
  'bubbletea': 0xFFF3E8FF,
  'drink': 0xFFE7F5EC,
  'dairy': 0xFFE0F2FE,
  'beer': 0xFFFFF4D6,
  'wine': 0xFFF3E8FF,
  'movie': 0xFFEEF4FF,
  'art': 0xFFFFF4D6,
  'stage': 0xFFF3E8FF,
  'festival': 0xFFF3E8FF,
  'fireworks': 0xFFF3E8FF,
  'xmas': 0xFFFDECEC,
  'nature': 0xFFE0F2FE,
  'sports': 0xFFEEF4FF,
  'gym': 0xFFFDECEC,
  'game': 0xFFEEF4FF,
  'stream': 0xFFF3E8FF,
  'book': 0xFFE7F5EC,
  'camera': 0xFFF3E8FF,
  'emoticon': 0xFFF3E8FF,
  'travel': 0xFFE0F2FE,
  'plane': 0xFFE0F2FE,
  'hotel': 0xFFEEF4FF,
  'train': 0xFFE7F5EC,
  'car': 0xFFFFF4D6,
  'ship': 0xFFEEF4FF,
  'clothes': 0xFFE0F2FE,
  'outer': 0xFFFFF4D6,
  'shoes': 0xFFE7F5EC,
  'bag': 0xFFE7F5EC,
  'jewelry': 0xFFF3E8FF,
  'glasses': 0xFFE7F5EC,
  'beauty': 0xFFFDECEC,
  'skincare': 0xFFFDECEC,
  'nail': 0xFFE0F2FE,
  'goods': 0xFFFDECEC,
  'figure': 0xFFE0F2FE,
  'sticker': 0xFFEEF4FF,
  'calendar': 0xFFE7F5EC,
  'tumbler': 0xFFFDECEC,
  'home': 0xFFE0F2FE,
  'interior': 0xFFE8F5EC,
  'appliance': 0xFFF3E8FF,
  'mart': 0xFFFFF4D6,
  'health': 0xFFE7F5EC,
  'pet': 0xFFFFF4D6,
  'parcel': 0xFFFFF4D6,
  'delivery': 0xFFE0F2FE,
  'study': 0xFFFFF4D6,
  'class': 0xFFFFF4D6,
  'job': 0xFFE0F2FE,
  'suit': 0xFFE0F2FE,
  'startup': 0xFFF3E8FF,
  'counsel': 0xFFE7F5EC,
  'money': 0xFFE7F5EC,
  'house': 0xFFE7F5EC,
  'pay': 0xFFE7F5EC,
  'global': 0xFFFDECEC,
  'phone': 0xFFEEF4FF,
  'laptop': 0xFFEEF4FF,
  'free': 0xFFF3E8FF,
  'percent': 0xFFFDECEC,
  'won': 0xFFFFF4D6,
  'bogo': 0xFFE7F5EC,
  'gift': 0xFFFDECEC,
  'point': 0xFFFFF4D6,
  'stamp': 0xFFFDECEC,
  'draw': 0xFFF3E8FF,
  'fast': 0xFFE0F2FE,
};

String damoaIconAsset(String key) => 'assets/benefit_hub/icons/$key.svg';

/// 굿즈를 물건별로 나눈 것. 허브가 popup 으로 표시한 글에는 이것만 보고, 나머지 글에는 다른 품목이 없을 때 본다.
final List<(String, RegExp)> _goods = [
  ('xmas', RegExp(r'산타')),
  ('clothes', RegExp(r'펜필드|티셔츠')),
  ('emoticon', RegExp(r'이모티콘|배경화면')),
  ('figure', RegExp(r'피규어|프라모델|건프라|다마고치|히퍼')),
  ('calendar', RegExp(r'달력|캘린더|다이어리|일력|스케줄러')),
  ('tumbler', RegExp(r'텀블러|머그|콜드컵')),
  ('sticker', RegExp(r'스티커(?! 더)|포토카드|포카|띠부씰|포스터|아트카드|오리지널 티켓|엽서|배지')),
  ('bag', RegExp(r'토트백|쇼퍼백')),
];

/// 품목: 받거나 사는 물건. 좁은 말이 먼저.
final List<(String, RegExp)> _items = [
  ('gym', RegExp(r'러닝 출석|휘트니스|짐박스')),
  ('health', RegExp(r'라식|라섹')),
  ('beauty', RegExp(r'미용실|유키니언|밀크터치|릴리바이레드')),
  ('tumbler', RegExp(r'각인 텀블러')),
  ('stamp', RegExp(r'스탬프 코스')),
  ('goods', RegExp(r'라인프렌즈|스퀘어 앱')),
  ('class', RegExp(r'클래스101|학점교류|훈련비')),
  ('job', RegExp(r'구직 응시료')),
  ('money', RegExp(r'참여수당|평균임금')),
  ('point', RegExp(r'CJ ONE')),
  ('gift', RegExp(r'선물 교환|기프트위크')),
  ('subscription', RegExp(r'G마켓 (?:멤버십 쇼핑|큐레이터)')),
  ('appliance', RegExp(r'삼성스토어|삼세페|다이슨|(?:^| )가전|세탁기|냉장고|청소기')),
  ('job', RegExp(r'이력서|청년 ?인턴|시급')),
  ('suit', RegExp(r'면접 ?정장')),
  ('counsel', RegExp(r'상담|멘토링|컨설팅')),
  ('startup', RegExp(r'창업')),
  ('emoticon', RegExp(r'이모티콘|배경화면')),
  ('fireworks', RegExp(r'불꽃|드론쇼|빛 ?(?:축제|예술제|거리|조형)')),
  ('nature', RegExp(r'산책|둘레길|해맞이(?!축전)|케이블카|관음도|수목원')),
  ('stage', RegExp(r'공연|음악회|연극|콘서트|뮤지컬|오케스트라|재즈나|예스24티켓|티켓링크')),
  ('art', RegExp(r'무료 관람|작품전|서예전|박물관|전시|展')),
  ('glasses', RegExp(r'(?<!프)렌즈(?!카)|아큐브|안경(?!만두)')),
  ('figure', RegExp(r'피규어|프라모델|건프라|다마고치')),
  ('goods', RegExp(r'키링|피규어|굿즈|프라모델|건프라|다마고치|반다이|대원샵|라인프렌즈|BT21')),
  ('pet', RegExp(r'몰리스|사료|반려')),
  ('delivery', RegExp(r'쿠팡이츠 (100%|매일|슈켓팅|와우회원 (선착순|5번)|슈퍼이츠)|땡겨요 쿠폰')),
  ('parcel', RegExp(r'택배|무료배송, |올라잇')),
  ('cake', RegExp(r'케이크|티라미수')),
  ('icecream', RegExp(r'배라|배스킨|아이스크림|미니컵|꾸덕바')),
  ('pizza', RegExp(r'피자|파파존스')),
  ('chicken', RegExp(r'치킨|멕시카나|치필링|통닭|푸라닭|bhc|교촌|두찜|윙박스|굽네|BBQ(?! 폭립)')),
  ('hamburger', RegExp(r'버거|와퍼|롯데리아|맘스터치|쉐이크쉑')),
  ('noodle', RegExp(r'(?<!신)라면|볶음면|짬뽕|칼면|우동|쌀국수')),
  ('snack', RegExp(r'떡볶이|떡참|라볶이|엽떡|엽기|핫도그|만두')),
  ('hotsnack', RegExp(r'붕어빵|군고구마|겨울 ?간식|호빵|핫바|탕바오')),
  ('salad', RegExp(r'샐러드|샐러디|포케|슬로우캘리')),
  ('stew', RegExp(r'본죽|감자탕|팥죽|떡국(?! ?나눔)|국밥|찌개|어묵|솥밥')),
  ('chips', RegExp(r'과자|초콜릿|초코파이|유물Z|초판제과|슬라이스 치즈|감자칩|오징어집')),
  ('sushi', RegExp(r'방어회|생연어|물회|초밥|스시')),
  ('meat', RegExp(r'보쌈|이차돌|우삼겹|스테이크|삼겹살|살치살|폭립|갈비(?!비빔밥)|한우|플래터|족발|바베큐|포차 직화|안주')),
  ('dairy', RegExp(r'요거트(?!맛)|그릭타임|우유(?!.*(?:빵|도넛|크림))')),
  ('fruit', RegExp(r'딸기|감귤|사과|과일')),
  ('lunchbox', RegExp(r'도시락|삼각김밥|간편식|비빔밥|냉장밥')),
  ('rice', RegExp(r'백미밥|달걀|덮밥|해쉬브라운')),
  ('donut', RegExp(r'도넛|던킨')),
  ('sandwich', RegExp(r'샌드위치|써브웨이|토스트|산도 ')),
  ('bread', RegExp(r'빵|뚜레쥬르|파리바게뜨|파바|와플|휘낭시에|마카롱|디저트|프레즐')),
  ('wine', RegExp(r'와인|리슬링|조니워커|위스키|글렌|양주|전통주|초이스 술|행사 술')),
  ('beer', RegExp(r'맥주|라거|하이볼|칭따오|버드와이저|소주|막 2개|주류')),
  ('health', RegExp(r'숙취|건강관리|건강검진|영양제|홍삼|구강')),
  ('bubbletea', RegExp(r'밀크티|버블티|아마스빈')),
  ('tea', RegExp(r'티백|오설록|유자차|홍차')),
  ('cafe', RegExp(r'커피|아메리카노|아메|라떼|스타벅스|투썸|이디야|할리스|컴포즈|메가MGC|더벤티|폴 바셋|아아|카페25|제조 ?음료')),
  ('drink', RegExp(r'음료|잠바주스|펩시|사이다|제로|비타500|에너지|콜라|썬키스트')),
  ('laptop', RegExp(r'Notion|Gemini|Adobe|챗GPT|GitHub|Figma|JetBrains|뤼튼|구글 ?플레이|기프트카드')),
  ('stream', RegExp(r'Apple Music|Spotify|디즈니\+|웨이브|OTT|TVING')),
  ('movie', RegExp(r'영화|씨네큐|상영회|CGV|메가박스|롯데시네마|돌비|듄(?! eBook)|시네마')),
  ('book', RegExp(r'교보|영풍|예스24|알라딘|리디|도서|북펀드|(?<!패)밀리(?!터)|사락|(?<!산)책|eBook|에세이|뮤지션')),
  ('game', RegExp(r'레고|PS5|플스|게임기|스위치|크레인|레드버튼')),
  ('ship', RegExp(r'여객선|뱃삯|유람선')),
  ('train', RegExp(r'코레일|철도|기차|KTX|티머니 |버스(?!킹)')),
  ('car', RegExp(r'렌트카|택시|티맵|정비')),
  ('plane', RegExp(r'항공|공항')),
  ('hotel', RegExp(r'숙소|호텔|리조트|인피니티풀')),
  ('global', RegExp(r'트래블|해외 ?(?:결제|ATM|[0-9])|환전')),
  ('travel', RegExp(r'숙소|호텔|렌트카|리얼트립|노랑풍선|와그|여기어때|아고다|클룩|트래블|항공|로밍|웰니스|제주|여행|여객선')),
  ('xmas', RegExp(r'크리스마스 (?:행사|빌리지|상품|체험)|산타|오너먼트|트리숲')),
  ('festival', RegExp(r'축제|네이처파크|스파크랜드|워터파크|테마파크|축전|이월드|경주월드|빛|타종|플리마켓|크리스마스 행사|산타|정원|온천')),
  ('art', RegExp(r'전시|미술관|역사관|공연|사진전|문화예술패스|문화패스|문학관|민속촌|K-Heritage')),
  ('camera', RegExp(r'증명사진|폴라로이드|시현하다|사진관')),
  ('sports', RegExp(r'테니스|골프|볼링|야구|축구|농구|배구|출전권')),
  ('gym', RegExp(r'짐 |헬스|필라테스|체력|러닝|자전거')),
  ('nail', RegExp(r'네일|오호라|데싱디바')),
  ('skincare', RegExp(r'(?<!BB)크림(?!빵|치즈)|세럼|마스크|로션|토리든|이즈앤트리|넘버즈인|메디큐브|스킨케어|에스테틱|믹순|아이소이|프라나롬')),
  ('beauty', RegExp(r'롬앤|올리브영|올영|에뛰드|립(?:세럼|케어|밤|스틱)|(?:^| )립 (?!플)|틴트|세럼|크림(?!빵)|마스크|넘버즈인|이즈앤트리|믹순|오호라|데싱디바|바닐라코|아이소이|뷰티|로션|에스테틱|동국제약|맨즈(?!핏)|포밍뮤즈|탈취')),
  ('jewelry', RegExp(r'주얼리|반지|스톤헨지|목걸이|시계')),
  ('interior', RegExp(r'침구|오늘의집|가구|인테리어')),
  ('bag', RegExp(r'가방|백팩|토트백|쇼퍼백|짐백|잡화')),
  ('outer', RegExp(r'후리스|아우터|패딩|코트|점퍼|자켓|재킷|방한')),
  ('shoes', RegExp(r'신발|킥스|ABC마트|슈마커')),
  ('clothes', RegExp(r'스파오|스컬프터|하이츠|셀렉트샵|W컨셉|유니클로|무신사|무탠다드|29CM|지그재그|에이블리|펜필드|루시드|후리스|아우터|slow.and|슬로우앤드|SSF|패딩|데님|니트|코트|점퍼|KREAM|HAGO|로엠|하고하우스|마르디|르셉템버|오아이오아이|헤인트|파자마')),
  ('home', RegExp(r'화장지|수거함|생필품|티슈|소독')),
  ('phone', RegExp(r'KT |LG U|헬로비전|통신요금|요금제|데이터|모바일 .*(개통|가입|LTE|납부)')),
  ('house', RegExp(r'전세|월세|전월세|주거|청년주택|희망주택|기숙사|공공분양|임대|이사비|중개수수료|무주택')),
  ('class', RegExp(r'특강|교육|부트캠프|원데이 ?클래스|수강료|강좌|직업훈련')),
  ('study', RegExp(r'영단기|YBM|자격증|모의면접|문구|독서대|모나미|로이텀|미도리작업실|카지트')),
  ('job', RegExp(r'일자리|직업훈련|면접|인턴|창업|취업')),
  ('money', RegExp(r'장학|등록금|지원금|활동비|자금|체류')),
  ('pay', RegExp(r'케이뱅크|NH카드|체크카드|KB .*카드|농협카드|Less Go|청구할인|해외결제|토스 ?페이|신한|카카오뱅크|페이스페이')),
  ..._goods,
  ('mart', RegExp(r'장보기|마트&|컬리(?!지)|노브랜드|씨푸드|와우샵|코스트코')),
  ('stamp', RegExp(r'출석|스탬프')),
];

final _draw = RegExp(r'추첨|응모|룰렛|럭키박스|당첨|행운권|체험단|\d명 댓글|(?<!선착순 )(?<!\d)\d+명$');
final _photo = RegExp(r'포토이즘|포토그레이|네컷|포토시그니처');
final List<(String, RegExp)> _ways = [
  ('gift', RegExp(r'증정|사은품|선물|굿즈|키링')),
  ('point', RegExp(r'적립|포인트|캐시|리워드|페이백')),
  ('fast', RegExp(r'선착순')),
];

final Expando<String> _picked = Expando();

/// 이 혜택에 붙일 그림 이름. 늘 [damoaIconTiles] 에 있는 값.
String damoaIconOf(HubBenefit b) => _picked[b] ??= _known(b.icon) ?? _known(_pick(b)) ?? 'all';

String? _known(String? key) => damoaIconTiles.containsKey(key) ? key : null;

String _pick(HubBenefit b) {
  final t = b.summary;
  if (_draw.hasMatch(t) && !t.contains('100% ')) return 'draw';
  if (t.contains('팝업') && !t.contains('앱 팝업')) return 'popup';
  if (_photo.hasMatch(t)) return 'camera';
  if (b.popup) {
    for (final (k, re) in _goods) {
      if (re.hasMatch(t)) return k;
    }
    return 'goods';
  }
  for (final (k, re) in _items) {
    if (re.hasMatch(t)) return k;
  }
  if (b.big == null) {
    final all = '$t${b.strengthLabel ?? ''}';
    for (final (k, re) in _ways) {
      if (re.hasMatch(all)) return k;
    }
  }
  if (b.origin == BenefitOrigin.council) return 'council';
  return b.group ?? 'all';
}
