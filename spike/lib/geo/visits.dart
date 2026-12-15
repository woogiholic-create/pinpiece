/// 같은 나라를 여러 번 간 경우 방문(visit) 단위로 나눈다.
class PhotoPoint {
  const PhotoPoint({
    required this.id,
    required this.takenAt,
    required this.countryCode,
    required this.city,
    this.airport = false,
  });

  final String id;
  final DateTime takenAt;
  final String? countryCode;
  final String? city;

  /// 공항 근처에서 찍었는가(출국·귀국 사진을 여행에 붙일 때 쓴다).
  final bool airport;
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

  /// 출국·귀국 때 국내 공항에서 찍은 사진. 여행 날짜(시작·끝)는 늘리지 않고,
  /// 도시 폴더 대신 여행 폴더 바로 아래로 가도록 도시를 비운다.
  final List<PhotoPoint> airportPhotos = [];

  void attachAirport(PhotoPoint p) {
    final q = PhotoPoint(id: p.id, takenAt: p.takenAt, countryCode: p.countryCode, city: null, airport: true);
    photos.add(q);
    airportPhotos.add(q);
  }

  /// 다른 여행의 사진을 이 여행에 넣는다(같은 앨범의 같은 나라). 날짜(폴더 이름)는 늘리지 않는다.
  void absorb(Visit o) {
    for (final p in o.photos) {
      photos.add(p);
      if (p.city != null) cities.add(p.city!);
    }
    airportPhotos.addAll(o.airportPhotos);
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
///
/// [attachAirport]이면 해외 여행 기간(첫 해외 사진~마지막 해외 사진)을 기준으로 그 둘레의 국내 사진도 여행에 붙인다.
/// - 여행 기간 안에 찍힌 국내 사진(위치가 잠깐 한국으로 잡힌 사진 등)은 그 여행에.
/// - 출국 쪽: 첫 해외 사진 전 [edgeWindow](24시간) 안의 국내 사진. 거꾸로 훑으며 사진 사이가 [sessionGap](6시간)보다
///   벌어지면 멈춘다(전날 저녁 집에서 찍은 사진까지 끌려오지 않게). 귀국 쪽도 같다.
/// - 공항 근처([PhotoPoint.airport]) 사진은 [airportWindow](3일) 안이면 붙인다(장거리 비행은 도착 다음 날에야 첫 사진을 찍기도 해서).
/// 여행 날짜(시작·끝)는 늘리지 않는다. 한 장이 두 여행에 다 맞으면(귀국 뒤 바로 출국) 시간이 가까운 쪽.
/// 경유지(제3국) 공항에서만 찍은 묶음은 따로 여행이 되지 않고, [airportWindow] 안의 가장 가까운 여행에 붙는다.
List<Visit> groupVisits(
  List<PhotoPoint> photos, {
  String? homeCountry,
  Duration maxGap = const Duration(days: 3),
  Duration tripGap = const Duration(days: 10),
  bool includeHome = false,
  bool attachAirport = false,
  Duration airportWindow = const Duration(hours: 72),
  Duration edgeWindow = const Duration(hours: 24),
  Duration sessionGap = const Duration(hours: 6),
}) {
  final located = photos.where((p) => p.countryCode != null).toList()
    ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  final home = homeCountry ?? mostFrequentCountry(located);
  if (!attachAirport) return _group(located, home, maxGap, tripGap, includeHome, const {});
  final abroad = _group(located, home, maxGap, tripGap, false, const {});
  final picks = _edgePicks(located, home, abroad, airportWindow, edgeWindow, sessionGap);
  if (picks.isEmpty) {
    return _absorbTransit(
        includeHome ? _group(located, home, maxGap, tripGap, true, const {}) : abroad, home, airportWindow);
  }
  var visits = abroad;
  if (includeHome) {
    // 국내 묶음에서는 붙인 공항 사진을 빼고, 해외 방문은 같은 것을 찾아 붙인다.
    visits = _group(located, home, maxGap, tripGap, true, picks.keys.toSet());
    final byKey = {for (final v in visits) if (v.countryCode != home) '${v.countryCode}|${v.start}': v};
    for (final e in picks.entries) {
      final target = byKey['${e.value.visit.countryCode}|${e.value.visit.start}'];
      if (target != null) target.attachAirport(e.value.photo);
    }
  } else {
    for (final e in picks.values) {
      e.visit.attachAirport(e.photo);
    }
  }
  return _absorbTransit(visits, home, airportWindow);
}

/// 공항 사진만 있는 해외 묶음(경유지).
bool _isTransit(Visit v, String? home) => v.countryCode != home && v.photos.every((p) => p.airport);

/// 경유지 묶음을 [window] 안의 가장 가까운 진짜 여행에 붙이고 목록에서 뺀다. 여행 날짜는 늘리지 않는다.
List<Visit> _absorbTransit(List<Visit> visits, String? home, Duration window) {
  final real = [for (final v in visits) if (v.countryCode != home && !_isTransit(v, home)) v];
  if (real.isEmpty) return visits;
  final drop = <Visit>{};
  for (final t in visits.where((v) => _isTransit(v, home))) {
    Visit? best;
    Duration? bestGap;
    for (final r in real) {
      final gap = t.end.isBefore(r.start)
          ? r.start.difference(t.end)
          : t.start.isAfter(r.end)
              ? t.start.difference(r.end)
              : Duration.zero;
      if (gap > window) continue;
      if (bestGap == null || gap < bestGap) {
        best = r;
        bestGap = gap;
      }
    }
    if (best == null) continue;
    for (final p in List.of(t.photos)) {
      best.attachAirport(p);
    }
    drop.add(t);
  }
  return [for (final v in visits) if (!drop.contains(v)) v];
}

class _Pick {
  _Pick(this.photo, this.visit, this.distance);
  final PhotoPoint photo;
  final Visit visit;
  final Duration distance;
}

Map<String, _Pick> _edgePicks(List<PhotoPoint> located, String? home, List<Visit> abroad, Duration airportWindow,
    Duration edgeWindow, Duration sessionGap) {
  final index = {for (var i = 0; i < located.length; i++) located[i].id: i};
  final picks = <String, _Pick>{};
  void offer(PhotoPoint p, Visit v, Duration d) {
    final old = picks[p.id];
    if (old == null || d < old.distance) picks[p.id] = _Pick(p, v, d);
  }

  for (final v in abroad) {
    if (_isTransit(v, home)) continue; // 경유지 묶음은 나중에 가까운 여행에 붙는다
    final first = index[v.photos.first.id];
    final last = index[v.photos.last.id];
    if (first == null || last == null) continue;
    // 여행 기간 안의 국내 사진
    for (var i = first + 1; i < last; i++) {
      final p = located[i];
      if (p.countryCode == home && !p.takenAt.isBefore(v.start) && !p.takenAt.isAfter(v.end)) {
        offer(p, v, Duration.zero);
      }
    }
    // 출국(거꾸로)·귀국(앞으로) 쪽으로 훑는다.
    for (final step in const [-1, 1]) {
      DateTime? prev; // 바로 앞에 붙인 국내 사진 시각
      for (var i = (step < 0 ? first : last) + step; i >= 0 && i < located.length; i += step) {
        final p = located[i];
        final d = (step < 0 ? v.start.difference(p.takenAt) : p.takenAt.difference(v.end)).abs();
        if (p.countryCode != home) {
          // 경유지 공항 사진(다른 나라)은 건너뛰고 계속 본다. 다른 여행 사진을 만나면 멈춘다.
          if (p.airport && d <= airportWindow) continue;
          break;
        }
        final byAirport = p.airport && d <= airportWindow;
        final bySession = d <= edgeWindow && (prev == null || p.takenAt.difference(prev).abs() <= sessionGap);
        if (!byAirport && !bySession) break;
        offer(p, v, d);
        prev = p.takenAt;
      }
    }
  }
  return picks;
}

List<Visit> _group(List<PhotoPoint> located, String? home, Duration maxGap, Duration tripGap, bool includeHome,
    Set<String> skipHome) {
  final visits = <Visit>[];
  final open = <String, Visit>{};
  DateTime? lastHome;
  for (final p in located) {
    final atHome = p.countryCode == home;
    if (atHome && (!includeHome || skipHome.contains(p.id))) {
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
      current.add(p);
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

/// 직접 고른 앨범 안에서 같은 나라 여행은 날짜가 떨어져 있어도 한 여행으로 합친다
/// (예: 나트랑 앨범에 2019년 12월 사진과 2024년 4월 사진이 같이 있으면 한 폴더로).
/// [albumOf]: 사진 id → 고른 앨범 id. 고른 앨범이 없으면(모든 사진) 비워서 부른다.
/// 여행의 앨범은 사진 절반 넘게가 들어 있는 앨범. 집 나라 여행은 합치지 않는다.
/// 가장 사진이 많은 여행 쪽으로 합치고, 그 여행의 날짜(폴더 이름)는 그대로 둔다.
/// [into]를 주면 합쳐져 없어진 여행 → 합친 여행을 적어 준다(위치 없는 사진 추천을 옮길 때 쓴다).
List<Visit> mergeByAlbum(List<Visit> visits, Map<String, String> albumOf,
    {String? homeCountry, Map<Visit, Visit>? into}) {
  if (albumOf.isEmpty || visits.length < 2) return visits;
  String? albumFor(Visit v) {
    final counts = <String, int>{};
    for (final p in v.photos) {
      final a = albumOf[p.id];
      if (a != null) counts[a] = (counts[a] ?? 0) + 1;
    }
    for (final e in counts.entries) {
      if (e.value * 2 > v.photos.length) return e.key;
    }
    return null;
  }

  final groups = <String, List<Visit>>{};
  for (final v in visits) {
    if (v.countryCode == homeCountry) continue;
    final a = albumFor(v);
    if (a == null) continue;
    (groups['${v.countryCode}|$a'] ??= []).add(v);
  }
  final gone = <Visit>{};
  for (final g in groups.values) {
    if (g.length < 2) continue;
    final target = g.reduce((a, b) => b.photos.length > a.photos.length ? b : a);
    for (final v in g) {
      if (identical(v, target)) continue;
      target.absorb(v);
      gone.add(v);
      into?[v] = target;
    }
  }
  if (gone.isEmpty) return visits;
  return [for (final v in visits) if (!gone.contains(v)) v];
}
