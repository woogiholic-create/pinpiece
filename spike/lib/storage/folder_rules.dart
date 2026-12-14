/// 폴더 이름 규칙.
///
/// 원칙: 앱 없이 갤러리·파일 앱·PC 로 봐도 바로 알아볼 수 있어야 한다.
/// 안드로이드 갤러리는 폴더를 계층 없이 맨 끝 폴더 이름만으로 나열하므로,
/// 맨 끝 폴더 이름만 보고도 언제·어디인지 알 수 있게 만든다.
enum FolderStyle {
  /// 기본값: 그리스/26.01_그리스 (나라 폴더 안에 여행)
  countryThenDate,

  /// 26.01_그리스 (이름순 = 시간순)
  dateCountry,

  /// 26.01_🇬🇷_그리스
  dateFlagCountry,

  /// 26.01_그리스_아테네 (여행 안 도시마다 한 폴더)
  dateCountryCity,

  /// 그리스/26.01_그리스_아테네
  countryThenDateCity,

  /// 그리스_아테네 (날짜 없이 도시마다 한 폴더, 여러 번 가도 한 폴더)
  countryCity,
}

/// 예전 설정(폴더 규칙 + 깊이)을 새 형식으로.
FolderStyle legacyStyle(String? rule, String? depth) {
  final city = depth == 'city' || const ['countryVisitCity', 'countryCity', 'yearCountryCity'].contains(rule);
  if (rule == 'dateThenCountry') return city ? FolderStyle.dateCountryCity : FolderStyle.dateCountry;
  return city ? FolderStyle.countryThenDateCity : FolderStyle.countryThenDate;
}

/// 폴더 이름을 쓸 수 있는 언어. 'auto' 는 앱 화면 언어를 따른다.
const folderLangs = ['ko', 'en', 'ja', 'zh'];

/// 폴더 이름 언어를 정한다. [setting] 이 'auto' 거나 비어 있으면 [uiLang] 을 쓰고,
/// 지원하지 않는 언어면 영어로.
String resolveFolderLang(String? setting, String uiLang) {
  final v = (setting == null || setting == 'auto') ? uiLang : setting;
  return folderLangs.contains(v) ? v : 'en';
}

/// 앱 폴더(맨 위 폴더) 이름. 폴더 이름 언어를 따른다.
String rootFolderName(String lang) => switch (lang) {
      'en' => 'Travel Photos',
      'ja' => '旅行写真',
      'zh' => '旅行照片',
      _ => '여행사진',
    };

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

/// 폴더 경로 조각을 만든다.
///
/// 안드로이드 갤러리는 맨 끝 폴더 이름만 보여 주므로, 맨 끝 이름만 봐도 언제·어디인지 알 수 있게 만든다.
/// 같은 나라를 같은 달에 두 번 갔으면 [needDay] 로 날짜까지 붙인다.
List<String> folderSegments({
  required FolderStyle style,
  String countryCode = '',
  required String country,
  required String city,
  required DateTime visitStart,
  DateTime? visitEnd,
  bool needDay = false,
}) {
  final label = visitLabel(visitStart, visitEnd ?? visitStart, needDay: needDay);
  final hasCity = city.trim().isNotEmpty;
  final trip = sanitize('${label}_$country');
  final tripCity = hasCity ? sanitize('${label}_${country}_$city') : trip;
  switch (style) {
    case FolderStyle.countryThenDate:
      return [sanitize(country), trip];
    case FolderStyle.dateCountry:
      return [trip];
    case FolderStyle.dateFlagCountry:
      {
        final flag = flagEmoji(countryCode);
        return [sanitize(flag.isEmpty ? trip : '${label}_${flag}_$country')];
      }
    case FolderStyle.dateCountryCity:
      return [tripCity];
    case FolderStyle.countryThenDateCity:
      return [sanitize(country), tripCity];
    case FolderStyle.countryCity:
      return [sanitize(hasCity ? '${country}_$city' : country)];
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
