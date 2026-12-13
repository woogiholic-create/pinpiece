/// 폴더 이름 규칙.
///
/// 원칙: 앱 없이 갤러리·파일 앱·PC 로 봐도 바로 알아볼 수 있어야 한다.
/// 안드로이드 갤러리는 폴더를 계층 없이 맨 끝 폴더 이름만으로 나열하므로,
/// 맨 끝 폴더 이름만 보고도 언제·어디인지 알 수 있게 만든다.
enum FolderRule {
  /// 기본값: 여행사진/그리스/26.01, 여행사진/스위스/26.02~03 (나라 → 날짜)
  countryThenDate,

  /// 여행사진/26.01_그리스, 여행사진/26.02~03_스위스 (날짜_나라, 이름순 = 시간순)
  dateThenCountry,

  /// 도시까지: 여행사진/🇯🇵 일본/2025-05 오사카
  /// 같은 나라를 여러 번 가도 방문마다 따로 묶이고, 나중에 폴더를 옮길 일이 없다.
  countryVisitCity,

  /// 여행사진/🇯🇵 일본/오사카 (방문을 나누지 않음)
  countryCity,

  /// 여행사진/2025/일본 오사카
  yearCountryCity,
}

/// 방문 기간 표기. 월을 두 자리로 써서 이름순 정렬이 시간순과 같게 한다
/// (26.1, 26.12, 26.2 처럼 섞이지 않도록).
/// - 한 달 안: 26.01
/// - 달이 바뀐 한 번의 여행: 26.02~03, 해가 바뀌면 25.12~26.01
/// - 같은 나라를 같은 달에 두 번 갔으면 [needDay]: 26.05.03, 26.05.20~06.02
String visitLabel(DateTime start, DateTime end, {bool needDay = false}) {
  String two(int n) => n.toString().padLeft(2, '0');
  String yy(DateTime d) => two(d.year % 100);
  final sameMonth = start.year == end.year && start.month == end.month;
  if (needDay) {
    final s = '${yy(start)}.${two(start.month)}.${two(start.day)}';
    if (start.year == end.year && start.month == end.month && start.day == end.day) return s;
    final e = start.year == end.year
        ? '${two(end.month)}.${two(end.day)}'
        : '${yy(end)}.${two(end.month)}.${two(end.day)}';
    return '$s~$e';
  }
  final s = '${yy(start)}.${two(start.month)}';
  if (sameMonth) return s;
  final e = start.year == end.year ? two(end.month) : '${yy(end)}.${two(end.month)}';
  return '$s~$e';
}

/// [visitStart] 는 그 나라 방문의 첫날. 같은 달에 같은 도시를 두 번 갔으면
/// [needDay] 를 true 로 넘겨 날짜까지 붙인다(2025-05-03 오사카).
List<String> folderSegments({
  required FolderRule rule,
  required String countryCode,
  required String country,
  required String city,
  required DateTime visitStart,
  DateTime? visitEnd,
  bool withFlag = true,
  bool needDay = false,
}) {
  final flag = withFlag ? flagEmoji(countryCode) : '';
  final c = flag.isEmpty ? country : '$flag $country';
  String two(int n) => n.toString().padLeft(2, '0');
  final ym = '${visitStart.year}-${two(visitStart.month)}';
  final when = needDay ? '$ym-${two(visitStart.day)}' : ym;
  final label = visitLabel(visitStart, visitEnd ?? visitStart, needDay: needDay);
  switch (rule) {
    case FolderRule.countryThenDate:
      return [sanitize(country), sanitize(label)];
    case FolderRule.dateThenCountry:
      return [sanitize('${label}_$country')];
    case FolderRule.countryVisitCity:
      return [sanitize(c), sanitize('$when $city')];
    case FolderRule.countryCity:
      return [sanitize(c), sanitize(city)];
    case FolderRule.yearCountryCity:
      return ['${visitStart.year}', sanitize('$country $city')];
  }
}

/// 안드로이드·윈도우·NAS 에서 문제 되는 글자를 바꾼다.
String sanitize(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();

/// 국가 코드 → 국기 이모지.
String flagEmoji(String countryCode) {
  if (countryCode.length != 2) return '';
  final cc = countryCode.toUpperCase();
  return String.fromCharCodes(cc.codeUnits.map((u) => 0x1F1E6 + u - 0x41));
}
