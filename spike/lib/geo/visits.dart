/// 같은 나라를 여러 번 간 경우 방문(visit) 단위로 나눈다.
class PhotoPoint {
  const PhotoPoint({
    required this.id,
    required this.takenAt,
    required this.countryCode,
    required this.city,
  });

  final String id;
  final DateTime takenAt;
  final String? countryCode;
  final String? city;
}

class Visit {
  Visit(this.countryCode, PhotoPoint first)
      : start = first.takenAt,
        end = first.takenAt {
    add(first);
  }

  final String countryCode;
  DateTime start;
  DateTime end;
  final List<PhotoPoint> photos = [];
  final Set<String> cities = {};

  /// 사용자가 고른 표지 사진. 없으면 첫 사진.
  String? coverId;

  void add(PhotoPoint p) {
    photos.add(p);
    if (p.city != null) cities.add(p.city!);
    if (p.takenAt.isBefore(start)) start = p.takenAt;
    if (p.takenAt.isAfter(end)) end = p.takenAt;
  }

  String get effectiveCoverId => coverId ?? photos.first.id;

  /// 폴더 이름: 2025-05-12~05-16 (해가 바뀌면 2024-12-30~2025-01-03)
  String folderName() {
    String two(int n) => n.toString().padLeft(2, '0');
    final s = '${start.year}-${two(start.month)}-${two(start.day)}';
    final e = start.year == end.year
        ? '${two(end.month)}-${two(end.day)}'
        : '${end.year}-${two(end.month)}-${two(end.day)}';
    return s == '${end.year}-${two(end.month)}-${two(end.day)}' ? s : '$s~$e';
  }
}

/// 집(가장 사진이 많은 나라, 또는 지정한 나라) 밖의 사진을 시간순으로 훑어
/// 같은 나라 사진을 한 방문으로 묶는다. 이렇게 이어 붙인다:
/// - 앞 사진과 [maxGap] 안이면 항상 같은 방문
/// - 그 사이에 집에서 찍은 사진이 없고 [tripGap] 안이면 같은 방문
///   (스위스 → 이탈리아 → 스위스처럼 다른 나라를 거쳐도, 2월 말~3월 초처럼 달이 바뀌어도 한 번의 여행)
/// - 집에서 찍은 사진이 사이에 있거나 [tripGap]보다 길게 비면 새 방문
/// [includeHome]이면 집(국내) 사진도 [maxGap] 기준으로 묶어 정리 대상에 넣는다.
List<Visit> groupVisits(
  List<PhotoPoint> photos, {
  String? homeCountry,
  Duration maxGap = const Duration(days: 3),
  Duration tripGap = const Duration(days: 10),
  bool includeHome = false,
}) {
  final located = photos.where((p) => p.countryCode != null).toList()
    ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final home = homeCountry ?? mostFrequentCountry(located);
  final visits = <Visit>[];
  final open = <String, Visit>{};
  DateTime? lastHome;
  for (final p in located) {
    final atHome = p.countryCode == home;
    if (atHome && !includeHome) {
      lastHome = p.takenAt;
      continue;
    }
    final current = open[p.countryCode!];
    final gap = current == null ? null : p.takenAt.difference(current.end);
    final homeBetween = current != null && lastHome != null && lastHome.isAfter(current.end);
    // 국내 사진은 [maxGap] 안으로 이어질 때만 한 묶음(집 사진은 매일 있으니 여행 규칙을 쓰지 않는다).
    final joins = current != null && (gap! <= maxGap || (!atHome && !homeBetween && gap <= tripGap));
    if (atHome) lastHome = p.takenAt;
    if (joins) {
      current!.add(p);
    } else {
      final v = Visit(p.countryCode!, p);
      visits.add(v);
      open[p.countryCode!] = v;
    }
  }
  return visits;
}

/// 위치가 있는 사진이 가장 많은 나라. 전체 스캔에서 "집"을 정할 때 쓴다.
String? mostFrequentCountry(List<PhotoPoint> located) {
  located = located.where((p) => p.countryCode != null).toList();
  final counts = <String, int>{};
  for (final p in located) {
    counts[p.countryCode!] = (counts[p.countryCode!] ?? 0) + 1;
  }
  String? best;
  var bestCount = -1;
  counts.forEach((k, v) {
    if (v > bestCount) {
      best = k;
      bestCount = v;
    }
  });
  return best;
}
