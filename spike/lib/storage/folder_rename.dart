import 'folder_rules.dart';

/// 이미 있는 폴더 안 사진 한 장에서 읽은 것(찍은 날, 위치로 찾은 나라·도시).
class FolderShot {
  const FolderShot(this.takenAt, {this.cc = '', this.country = '', this.city = ''});
  final DateTime takenAt;
  final String cc;
  final String country;
  final String city;
  bool get hasPlace => cc.isNotEmpty;
}

/// 지금 폴더 구성(조각 순서·이름 언어)으로 이 폴더의 새 이름(맨 끝 폴더 이름)을 만든다.
/// 위치 있는 사진이 하나도 없으면 null(사용자가 직접 적는다).
/// 나라는 가장 많이 찍힌 나라, 도시는 그 나라에서 가장 많이 찍힌 도시, 기간은 위치 있는 사진의 처음~끝.
String? suggestFolderName(FolderPattern pattern, List<FolderShot> shots) {
  final placed = shots.where((s) => s.hasPlace).toList();
  if (placed.isEmpty) return null;
  String top(Iterable<String> keys) {
    final n = <String, int>{};
    for (final k in keys) {
      n[k] = (n[k] ?? 0) + 1;
    }
    return (n.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  final cc = top(placed.map((s) => s.cc));
  final inCc = placed.where((s) => s.cc == cc).toList();
  final cities = inCc.map((s) => s.city.trim()).where((c) => c.isNotEmpty);
  final city = cities.isEmpty ? '' : top(cities);
  final dates = inCc.map((s) => s.takenAt).toList()..sort();
  final segs = folderSegments(
    pattern: pattern,
    countryCode: cc,
    country: inCc.first.country,
    city: city,
    visitStart: dates.first,
    visitEnd: dates.last,
  );
  return segs.last;
}

/// 'Pictures/여행사진/26.12_스위스/' → 'Pictures/여행사진/'
String folderParent(String rel) {
  final t = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
  final i = t.lastIndexOf('/');
  return i < 0 ? '' : t.substring(0, i + 1);
}

/// 'Pictures/여행사진/26.12_스위스/' → '26.12_스위스'
String folderLeaf(String rel) {
  final t = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
  final i = t.lastIndexOf('/');
  return i < 0 ? t : t.substring(i + 1);
}

/// 같은 자리(부모 폴더)에서 맨 끝 이름만 바꾼 경로. 쓸 수 없는 글자는 '_' 로.
String renamedPath(String rel, String name) => '${folderParent(rel)}${sanitize(name)}/';

/// PinPiece 가 만든 폴더인지(맨 위 앱 폴더 아래). 폴더 이름 언어를 바꿨어도 알아본다.
bool isAppFolder(String rel) {
  for (final lang in folderLangs) {
    if (rel.startsWith('Pictures/${rootFolderName(lang)}/')) return true;
  }
  return false;
}

// ───────────────────────── 이름만 바꾸기 ─────────────────────────
// 사진 위치는 읽지 않고, 지금 폴더 이름(예: 26.12_스위스)을 읽어 지금 양식으로 다시 쓴다.

/// 폴더 이름 속 도시 후보 하나(도시 DB 에서 이름으로 찾은 것).
class CityHit {
  const CityHit({required this.cc, required this.name, this.population = 0});
  final String cc;

  /// 폴더 이름 언어로 쓴 도시 이름.
  final String name;
  final int population;
}

/// 나라 이름이 아니지만 흔히 쓰는 말 → 나라 코드.
const countryAliases = <String, String>{
  'swiss': 'CH',
  'usa': 'US',
  'u.s.a.': 'US',
  'america': 'US',
  'uk': 'GB',
  'england': 'GB',
  'britain': 'GB',
  'uae': 'AE',
  'holland': 'NL',
  'czechia': 'CZ',
  '영국': 'GB',
  '미국': 'US',
  '체코': 'CZ',
  '대만': 'TW',
  '홍콩': 'HK',
  '마카오': 'MO',
};

final _dateRe = RegExp(
  r'(?<![\d.])((?:19|20)?\d{2})[.\-/](\d{1,2})(?:[.\-/](\d{1,2}))?'
  r'(?:\s?[~～]\s?(\d{1,4}(?:[.\-/]\d{1,2}){0,2}))?(?![\d])',
);
final _dateKoRe = RegExp(r'(?<!\d)((?:19|20)?\d{2})년\s?(\d{1,2})월(?:\s?(\d{1,2})일)?');
final _flagRe = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);
final _splitRe = RegExp(r'[_\s,·]+');

/// 폴더 이름을 날짜·국기·나머지 말로 나눈 것.
class NameBits {
  const NameBits({this.date, this.flagCc = '', this.words = const []});

  /// 앱 표기로 고친 날짜(26.12, 26.05.03). 기간이면 앞선 날짜. 없으면 null.
  final String? date;
  final String flagCc;
  final List<String> words;
}

String _two(int n) => (n % 100).toString().padLeft(2, '0');

/// 맨 끝 폴더 이름을 읽는다. '2026.12 스위스' → 26.12 / [스위스]
NameBits splitFolderName(String leaf) {
  var rest = leaf;
  String? date;
  final m = _dateRe.firstMatch(rest);
  if (m != null) {
    final y = int.parse(m[1]!), mo = int.parse(m[2]!);
    final d = m[3] == null ? null : int.parse(m[3]!);
    if (mo >= 1 && mo <= 12 && (d == null || (d >= 1 && d <= 31))) {
      // 기간(26.02~03)이어도 앞선 날짜 하나만 쓴다.
      date = '${_two(y)}.${_two(mo)}${d == null ? '' : '.${_two(d)}'}';
      rest = rest.replaceRange(m.start, m.end, ' ');
      // '24.01_25.01_그리스'처럼 뒤에 붙은 다른 날짜도 뺀다(앞선 날짜 하나만 남긴다).
      rest = rest.replaceAllMapped(_dateRe, (x) {
        final mo2 = int.parse(x[2]!);
        return mo2 >= 1 && mo2 <= 12 ? ' ' : x[0]!;
      });
    }
  } else {
    final k = _dateKoRe.firstMatch(rest);
    if (k != null) {
      final mo = int.parse(k[2]!);
      if (mo >= 1 && mo <= 12) {
        date = '${_two(int.parse(k[1]!))}.${_two(mo)}${k[3] == null ? '' : '.${_two(int.parse(k[3]!))}'}';
        rest = rest.replaceRange(k.start, k.end, ' ');
      }
    }
  }
  var flag = '';
  final f = _flagRe.firstMatch(rest);
  if (f != null) {
    flag = String.fromCharCodes(f[0]!.runes.map((r) => r - 0x1F1E6 + 0x41));
  }
  rest = rest.replaceAll(_flagRe, ' ');
  // 날짜를 뺀 자리에 남은 '-'·'~' 같은 글자만 있는 말은 버린다.
  final words = rest
      .split(_splitRe)
      .map((w) => w.trim())
      .where((w) => w.isNotEmpty && !RegExp(r'^[\-~～.]+$').hasMatch(w))
      .toList();
  return NameBits(date: date, flagCc: flag, words: words);
}

/// 여행이라는 뜻만 있는 말. 나라·도시를 알아보면 새 이름에서 뺀다('일본 여행' → 일본).
const tripWords = {'여행', '여행기', '투어', 'trip', 'travel', 'tour', 'journey'};

/// '일본여행'처럼 붙여 쓴 여행 말을 떼어 낸 앞부분. 붙어 있지 않으면 null.
String? stripTripSuffix(String word) {
  final w = word.toLowerCase();
  for (final t in const ['여행기', '여행', '투어', 'trip', 'travel', 'tour']) {
    if (w.length > t.length && w.endsWith(t)) return w.substring(0, w.length - t.length).replaceAll(RegExp(r'[-_.]+$'), '');
  }
  return null;
}

final _yearRe = RegExp(r'^(?:19|20)\d{2}년?$');

/// 나라·도시를 찾아볼 말 묶음(붙은 말 3개까지). 'New_York' 처럼 '_' 로 나뉜 이름도 찾도록.
/// '일본여행'은 '일본'으로도 찾는다.
List<String> namePhrases(List<String> words) => [
      for (var i = 0; i < words.length; i++)
        for (var w = 1; w <= 3 && i + w <= words.length; w++) words.sublist(i, i + w).join(' ').toLowerCase(),
      for (final w in words)
        if (stripTripSuffix(w) case final s? when s.isNotEmpty) s,
    ];

/// 이름만 바꾸기: 지금 이름을 읽어 지금 양식으로 다시 쓴 이름. 날짜도 나라도 못 읽으면 null(그대로 둔다).
/// - [countryCodeOf]: 소문자 나라 이름(어느 언어든) → 나라 코드
/// - [countryName]: 나라 코드 → 폴더 이름 언어로 쓴 나라 이름
/// - [citiesOf]: 소문자 이름 → 그 이름의 도시들
/// 알아본 조각(날짜·국기·나라·도시)은 양식을 따르고, 못 알아본 말(예: 신혼여행)은 끝에 그대로 붙인다.
/// [photoDate]: 이름에 년·월이 없을 때 쓸 날짜(폴더 사진들의 찍은 날로 만든 것, 예: 23.05). 위치는 읽지 않는다.
String? nameOnlyTarget(
  FolderPattern pattern,
  String leaf, {
  required Map<String, String> countryCodeOf,
  required String Function(String cc) countryName,
  required List<CityHit> Function(String phrase) citiesOf,
  String? photoDate,
}) =>
    readFolderName(pattern, leaf,
            countryCodeOf: countryCodeOf, countryName: countryName, citiesOf: citiesOf, photoDate: photoDate)
        ?.name;

/// 이름만 바꾸기로 읽은 결과.
class NameRead {
  const NameRead(
    this.name, {
    required this.place,
    required this.dateFromName,
    this.cc = '',
    this.city = '',
    this.countryFromName = false,
    this.cityPopulation = 0,
  });
  final String name;

  /// 나라를 나라 이름·국기로 알아봤는가(도시 이름만으로 짐작한 게 아니라).
  final bool countryFromName;

  /// 알아본 도시의 인구(도시를 못 찾았으면 0).
  final int cityPopulation;

  /// 믿을 만한가: 나라 이름이 들어 있거나, 꽤 큰 도시(인구 10만 이상) 이름이다.
  /// 'Quick Share'의 Share(나이지리아의 작은 도시)처럼 우연히 같은 말을 나라로 착각하지 않으려고.
  bool get sure => countryFromName || cityPopulation >= 100000;

  /// 알아본 나라 코드(없으면 '')와 도시 이름(없으면 '').
  final String cc;
  final String city;

  /// 나라나 도시를 알아봤는가.
  final bool place;

  /// 날짜를 폴더 이름에서 읽었는가(아니면 사진 날짜로 채움).
  final bool dateFromName;
}

NameRead? readFolderName(
  FolderPattern pattern,
  String leaf, {
  required Map<String, String> countryCodeOf,
  required String Function(String cc) countryName,
  required List<CityHit> Function(String phrase) citiesOf,
  String? photoDate,
}) {
  final bits = splitFolderName(leaf);
  String? codeOf(String p) => countryCodeOf[p] ?? countryAliases[p];
  bool known(String p) => codeOf(p) != null || citiesOf(p).isNotEmpty;
  // '일본여행' → '일본'(나라·도시일 때만. '신혼여행'은 그대로)
  final words = [
    for (final w in bits.words)
      if (stripTripSuffix(w) case final s? when s.isNotEmpty && known(s)) s else w,
  ];
  final used = List<bool>.filled(words.length, false);
  var cc = bits.flagCc;

  // 1) 나라: 긴 묶음부터.
  for (var i = 0; i < words.length; i++) {
    if (used[i]) continue;
    for (var w = 3; w >= 1; w--) {
      if (i + w > words.length || used.sublist(i, i + w).contains(true)) continue;
      final code = codeOf(words.sublist(i, i + w).join(' ').toLowerCase());
      if (code == null) continue;
      if (cc.isEmpty) cc = code;
      if (code == cc) for (var j = i; j < i + w; j++) used[j] = true; // 다른 나라 이름은 말로 남긴다
      break;
    }
  }

  final countryFromName = cc.isNotEmpty;

  // 2) 도시: 같은 나라 도시를 먼저, 없으면 인구가 많은 곳.
  var city = '';
  var cityPopulation = 0;
  for (var i = 0; i < words.length && city.isEmpty; i++) {
    if (used[i]) continue;
    for (var w = 3; w >= 1; w--) {
      if (i + w > words.length || used.sublist(i, i + w).contains(true)) continue;
      final hits = citiesOf(words.sublist(i, i + w).join(' ').toLowerCase());
      if (hits.isEmpty) continue;
      final same = hits.where((h) => cc.isNotEmpty && h.cc == cc).toList();
      if (cc.isNotEmpty && same.isEmpty) continue; // 다른 나라에 있는 같은 이름 도시는 무시
      final pool = same.isNotEmpty ? same : hits;
      final best = pool.reduce((a, b) => b.population > a.population ? b : a);
      city = best.name;
      cityPopulation = best.population;
      if (cc.isEmpty) cc = best.cc;
      for (var j = i; j < i + w; j++) used[j] = true;
      break;
    }
  }

  final place = cc.isNotEmpty;
  // 년도만 있는 이름('2023 오사카')은 사진 날짜로 월까지 채우고 년도 말은 뺀다.
  final date = bits.date ?? (place ? photoDate : null);
  if (date == null && !place) return null;
  if (place) {
    for (var i = 0; i < words.length; i++) {
      if (used[i]) continue;
      final w = words[i].toLowerCase();
      if (tripWords.contains(w) || (date != null && bits.date == null && _yearRe.hasMatch(w))) used[i] = true;
    }
  }
  final country = cc.isEmpty ? '' : countryName(cc);
  final out = <String>[
    for (final p in pattern.parts)
      switch (p) {
        FolderPart.date => date ?? '',
        FolderPart.flag => flagEmoji(cc),
        FolderPart.country => country,
        FolderPart.city => city,
      },
    for (var i = 0; i < words.length; i++)
      if (!used[i]) words[i],
  ].where((b) => b.isNotEmpty).toList();
  // 양식이 도시만 쓰는데 도시를 못 찾았으면 나라라도.
  if (!pattern.parts.contains(FolderPart.country) && city.isEmpty && country.isNotEmpty) {
    final at = pattern.parts.contains(FolderPart.date) && date != null ? 1 : 0;
    out.insert(at, country);
  }
  if (out.isEmpty) return null;
  final name = sanitize(out.join('_'));
  return name.isEmpty
      ? null
      : NameRead(name,
          place: place,
          dateFromName: bits.date != null,
          cc: cc,
          city: city,
          countryFromName: countryFromName,
          cityPopulation: cityPopulation);
}
