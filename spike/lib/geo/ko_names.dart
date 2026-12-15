/// 한국어 도시 이름 손질.
///
/// GeoNames 의 한국어 이름은 "오사카 시"처럼 끝에 " 시"가 붙거나, "냐짱"처럼 표기법은 맞지만
/// 여행자가 실제로 쓰는 이름(나트랑)과 다른 경우가 많다. 그래서 사용자가 만든 폴더 이름
/// ("2023 오사카", "나트랑")을 못 알아보고, 앱이 만드는 폴더 이름도 "오사카 시"가 된다.
/// 여기서 (1) 보여 줄 이름을 다듬고 (2) 여행자가 흔히 쓰는 이름을 도시에 이어 준다.
library;

/// 보여 줄 이름을 바꿀 도시. 키는 '나라코드|영어 이름'.
const Map<String, String> koDisplayOverrides = {
  'VN|Nha Trang': '나트랑',
  'VN|Phu Quoc': '푸꾸옥',
  'VN|Hạ Long': '하롱베이',
  'VN|Ðà Lạt': '달랏',
  'VN|Haiphong': '하이퐁',
  'VN|Mui Ne': '무이네',
  'VN|Phan Thiết': '판티엣',
  'KH|Siem Reap': '씨엠립',
  'NL|Amsterdam': '암스테르담',
  'PT|Porto': '포르투',
  'ID|Ubud': '우붓',
  'ID|Kuta': '쿠타',
};

/// 여행자가 흔히 쓰는 이름 → (나라코드, 영어 이름). 폴더 이름을 읽을 때만 쓴다.
/// 섬·지역 이름(발리, 하와이, 오키나와)은 대표 도시에 잇는다. 나라 판정용이고,
/// 폴더 이름에는 사용자가 쓴 이름을 그대로 보여 준다.
const Map<String, (String, String)> koAliases = {
  '나트랑': ('VN', 'Nha Trang'),
  '냐짱': ('VN', 'Nha Trang'),
  '푸꾸옥': ('VN', 'Phu Quoc'),
  '푸꼭': ('VN', 'Phu Quoc'),
  '하롱': ('VN', 'Hạ Long'),
  '하롱베이': ('VN', 'Hạ Long'),
  '할롱': ('VN', 'Hạ Long'),
  '달랏': ('VN', 'Ðà Lạt'),
  '달라트': ('VN', 'Ðà Lạt'),
  '하이퐁': ('VN', 'Haiphong'),
  '무이네': ('VN', 'Mui Ne'),
  '판티엣': ('VN', 'Phan Thiết'),
  '호이안': ('VN', 'Hoi An'),
  '호치민시': ('VN', 'Ho Chi Minh City'),
  '사이공': ('VN', 'Ho Chi Minh City'),
  '씨엠립': ('KH', 'Siem Reap'),
  '시엠립': ('KH', 'Siem Reap'),
  '시엠레아프': ('KH', 'Siem Reap'),
  '코타키나발루': ('MY', 'Kota Kinabalu'),
  '코타': ('MY', 'Kota Kinabalu'),
  '세부': ('PH', 'Cebu City'),
  '발리': ('ID', 'Denpasar'),
  '우붓': ('ID', 'Ubud'),
  '쿠타': ('ID', 'Kuta'),
  '하와이': ('US', 'Honolulu'),
  '엘에이': ('US', 'Los Angeles'),
  '라스베가스': ('US', 'Las Vegas'),
  '뉴욕': ('US', 'New York City'),
  '오키나와': ('JP', 'Naha'),
  '비엔나': ('AT', 'Vienna'),
  '타이페이': ('TW', 'Taipei'),
  '상해': ('CN', 'Shanghai'),
  '북경': ('CN', 'Beijing'),
  '베네치아': ('IT', 'Venice'),
  '암스테르담': ('NL', 'Amsterdam'),
  '포르투': ('PT', 'Porto'),
};

/// 한국어 이름 다듬기: 외국 도시 이름 끝의 " 시"(띄어 쓴 것)를 뗀다.
/// 띄어 쓰지 않은 "서울특별시", "트빌리시"는 그대로 둔다.
String tidyKoCity(String name) {
  if (name.length > 3 && name.endsWith(' 시')) return name.substring(0, name.length - 2);
  return name;
}

/// 폴더 이름 언어가 한국어일 때 보여 줄 도시 이름.
String koCityShown(String cc, String nameEn, String? nameKo) {
  final o = koDisplayOverrides['$cc|$nameEn'];
  if (o != null) return o;
  if (nameKo == null || nameKo.isEmpty) return nameEn;
  // 로마자로만 된 이상한 한국어 이름(예: "Amsŭt'erŭdam")은 영어 이름으로.
  if (!RegExp(r'[가-힣]').hasMatch(nameKo)) return nameEn;
  return tidyKoCity(nameKo);
}
