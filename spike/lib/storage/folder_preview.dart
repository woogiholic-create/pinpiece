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
  const FolderEntry(this.segments, this.count);
  final List<String> segments;
  final int count;
}

/// 같은 나라를 같은 달(도시 규칙은 같은 달·같은 도시)에 두 번 갔으면 날짜까지 붙인다.
bool needDayFor(FolderRule rule, VisitSummary v, String city, List<VisitSummary> all) {
  switch (rule) {
    case FolderRule.countryThenDate:
    case FolderRule.dateThenCountry:
      final label = visitLabel(v.start, v.end);
      return all.any((o) =>
          !identical(o, v) && o.countryCode == v.countryCode && visitLabel(o.start, o.end) == label);
    case FolderRule.countryVisitCity:
      return all.any((o) =>
          !identical(o, v) &&
          o.countryCode == v.countryCode &&
          o.start.year == v.start.year &&
          o.start.month == v.start.month &&
          o.cityCounts.containsKey(city));
    case FolderRule.countryCity:
    case FolderRule.yearCountryCity:
      return false;
  }
}

List<String> segmentsFor(FolderRule rule, VisitSummary v, String city, List<VisitSummary> all) => folderSegments(
      rule: rule,
      countryCode: v.countryCode,
      country: v.country,
      city: city,
      visitStart: v.start,
      visitEnd: v.end,
      needDay: needDayFor(rule, v, city, all),
    );

/// 방문들을 [rule]로 정리하면 생길 폴더와 사진 수. 같은 폴더로 가는 도시는 합친다.
List<FolderEntry> planFolders(FolderRule rule, List<VisitSummary> visits) {
  final counts = <String, int>{};
  final segs = <String, List<String>>{};
  for (final v in visits) {
    final cities = v.cityCounts.isEmpty ? {'': 0} : v.cityCounts;
    cities.forEach((city, n) {
      final s = segmentsFor(rule, v, city, visits);
      final key = s.join('/');
      segs[key] = s;
      counts[key] = (counts[key] ?? 0) + n;
    });
  }
  final keys = counts.keys.toList()..sort();
  return [for (final k in keys) FolderEntry(segs[k]!, counts[k]!)];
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

/// 스캔 전 "샘플 보기"에 쓰는 예시 여행: 그리스(1월, 12월), 2월 말~3월 초 스위스 한 번.
List<VisitSummary> exampleVisits({String greece = '그리스', String swiss = '스위스'}) => [
      VisitSummary(
          countryCode: 'GR',
          country: greece,
          start: DateTime(2026, 1, 10),
          end: DateTime(2026, 1, 15),
          cityCounts: const {'아테네': 42, '산토리니': 31}),
      VisitSummary(
          countryCode: 'CH',
          country: swiss,
          start: DateTime(2026, 2, 24),
          end: DateTime(2026, 3, 3),
          cityCounts: const {'인터라켄': 58, '체르마트': 27}),
      VisitSummary(
          countryCode: 'GR',
          country: greece,
          start: DateTime(2026, 12, 20),
          end: DateTime(2026, 12, 24),
          cityCounts: const {'아테네': 19}),
    ];
