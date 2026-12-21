import 'folder_rules.dart';

/// 폴더 계획과 미리보기("샘플 보기")에 쓰는 방문 요약. 앱 화면과 실제 정리가 같은 규칙을 쓰도록
/// 폴더 이름은 모두 여기서 정한다.
class VisitSummary {
  const VisitSummary({
    required this.countryCode,
    required this.country,
    required this.start,
    required this.end,
    required this.cityCounts,
  });

  final String countryCode;
  final String country;
  final DateTime start;
  final DateTime end;

  /// 도시 이름 → 사진 수
  final Map<String, int> cityCounts;
}

class FolderEntry {
  const FolderEntry(this.segments, this.count, {this.countryCode = ''});
  final List<String> segments;
  final int count;

  /// 미리보기 그림의 색과 국기에 쓴다.
  final String countryCode;
}

/// 같은 나라를 같은 달에 두 번 갔으면 날짜까지 붙인다(폴더가 섞이지 않도록).
bool needDayFor(VisitSummary v, List<VisitSummary> all) {
  final label = visitLabel(v.start, v.end);
  return all.any((o) =>
      !identical(o, v) && o.countryCode == v.countryCode && visitLabel(o.start, o.end) == label);
}

List<String> segmentsFor(FolderPattern pattern, VisitSummary v, String city, List<VisitSummary> all,
        {bool citySub = false}) =>
    folderSegments(
      pattern: pattern,
      countryCode: v.countryCode,
      country: v.country,
      city: city,
      visitStart: v.start,
      visitEnd: v.end,
      needDay: pattern.hasDate && needDayFor(v, all),
      citySub: citySub,
    );

/// 방문들을 [pattern]으로 정리하면 생길 폴더와 사진 수. 같은 폴더로 가는 도시는 합친다.
List<FolderEntry> planFolders(FolderPattern pattern, List<VisitSummary> visits, {bool citySub = false}) {
  final counts = <String, int>{};
  final segs = <String, List<String>>{};
  final codes = <String, String>{};
  for (final v in visits) {
    final cities = v.cityCounts.isEmpty ? {'': 0} : v.cityCounts;
    cities.forEach((city, n) {
      final s = segmentsFor(pattern, v, city, visits, citySub: citySub);
      final key = s.join('/');
      segs[key] = s;
      codes[key] = v.countryCode;
      counts[key] = (counts[key] ?? 0) + n;
    });
  }
  final keys = counts.keys.toList()..sort();
  return [for (final k in keys) FolderEntry(segs[k]!, counts[k]!, countryCode: codes[k]!)];
}

/// 폴더 트리를 글자로 그린다. 맨 끝 폴더에만 사진 수를 붙인다.
/// [maxFolders]를 넘으면 나머지는 "외 N개 폴더"로 줄인다.
List<String> previewLines(String root, List<FolderEntry> entries,
    {int maxFolders = 12, String Function(int n)? countLabel, String Function(int n)? moreLabel}) {
  final cl = countLabel ?? (n) => '$n';
  final lines = <String>['$root/'];
  final shown = entries.take(maxFolders).toList();
  List<String> prev = const [];
  for (final e in shown) {
    var same = 0;
    while (same < prev.length && same < e.segments.length - 1 && prev[same] == e.segments[same]) {
      same++;
    }
    for (var i = same; i < e.segments.length; i++) {
      final indent = '   ' * (i + 1);
      final last = i == e.segments.length - 1;
      lines.add(last ? '$indent${e.segments[i]}  (${cl(e.count)})' : '$indent${e.segments[i]}/');
    }
    prev = e.segments;
  }
  final rest = entries.length - shown.length;
  if (rest > 0) lines.add('   ${moreLabel?.call(rest) ?? '… +$rest'}');
  return lines;
}

/// 샘플에 쓰는 나라·도시 이름(폴더 이름 언어별).
const _exampleNames = {
  'ko': ['그리스', '아테네', '산토리니', '스위스', '인터라켄', '체르마트'],
  'en': ['Greece', 'Athens', 'Santorini', 'Switzerland', 'Interlaken', 'Zermatt'],
  'ja': ['ギリシャ', 'アテネ', 'サントリーニ', 'スイス', 'インターラーケン', 'ツェルマット'],
  'zh': ['希腊', '雅典', '圣托里尼', '瑞士', '因特拉肯', '采尔马特'],
};

/// 스캔 전 "샘플 보기"에 쓰는 예시 여행: 그리스(1월, 12월), 2월 말~3월 초 스위스 한 번.
List<VisitSummary> exampleVisits({String lang = 'ko'}) {
  final n = _exampleNames[lang] ?? _exampleNames['ko']!;
  return [
    VisitSummary(
        countryCode: 'GR',
        country: n[0],
        start: DateTime(2026, 1, 10),
        end: DateTime(2026, 1, 15),
        cityCounts: {n[1]: 42, n[2]: 31}),
    VisitSummary(
        countryCode: 'CH',
        country: n[3],
        start: DateTime(2026, 2, 24),
        end: DateTime(2026, 3, 3),
        cityCounts: {n[4]: 58, n[5]: 27}),
    VisitSummary(
        countryCode: 'GR',
        country: n[0],
        start: DateTime(2026, 12, 20),
        end: DateTime(2026, 12, 24),
        cityCounts: {n[1]: 19}),
  ];
}

/// 폴더 이름에 실제로 들어가는 나라·도시 이름(긴 이름을 줄일지 물을 후보).
/// 나라는 '나라' 조각이나 나라 폴더가 있을 때, 또는 다른 조각이 비어 나라 이름으로 채울 때만 들어간다.
/// 도시는 '도시' 조각이나 '나라 > 도시' 폴더가 있을 때만 들어간다.
Set<String> shortNameCandidates(FolderPattern pattern, List<VisitSummary> visits, {bool citySub = false}) {
  final parts = pattern.parts;
  final out = <String>{};
  for (final v in visits) {
    final cities = v.cityCounts.isEmpty ? const [''] : v.cityCounts.keys;
    for (final city in cities) {
      final hasCity = city.trim().isNotEmpty;
      // folderSegments 와 같은 규칙: 날짜나 (아는) 도시가 없으면 나라 이름으로 채운다.
      final filler = !parts.any((p) => p == FolderPart.date || (p == FolderPart.city && hasCity));
      if (parts.contains(FolderPart.country) || pattern.countryParent || filler) out.add(v.country);
      if (hasCity && (parts.contains(FolderPart.city) || citySub)) out.add(city);
    }
  }
  return out;
}
