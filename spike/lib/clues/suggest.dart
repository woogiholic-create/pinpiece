import '../geo/visits.dart';

/// GPS 없는 사진을 어느 방문·도시에 넣을지 추천하는 이유.
enum SuggestReason {
  /// 같은 방문 안, 같은 날 찍은 위치 있는 사진이 있다.
  nearbyInTime,

  /// 방문 기간 안이지만 같은 날 찍은 위치 사진은 없다.
  insideVisit,

  /// 방문 앞뒤 이틀 안(공항, 출발 전날 등).
  edgeOfVisit,
}

class Suggestion {
  const Suggestion({
    required this.photoId,
    required this.visit,
    required this.city,
    required this.reason,
    required this.usedFileNameDate,
    required this.when,
    this.outsideSpan = false,
  });

  /// 여행 첫 위치 사진보다 앞이거나 마지막 위치 사진보다 뒤에 찍었는가(같은 날이어도).
  /// 받은·내려받은 사진은 이럴 때 처음에 빼 둔다(그날 내려받은 전단지 같은 그림이 들어가지 않게).
  final bool outsideSpan;

  final String photoId;

  /// 추천에 쓴 날짜(사진 정보의 찍은 시간, 또는 파일 이름 속 날짜).
  final DateTime when;
  final Visit visit;

  /// 시간상 가장 가까운 위치 사진의 도시. 없으면 null(방문만 추천).
  final String? city;
  final SuggestReason reason;

  /// 찍은 시간 대신 파일 이름 속 날짜를 썼는지(카톡으로 받은 사진 등).
  final bool usedFileNameDate;

  /// 사용자에게 바로 맡겨도 될 만큼 확실한가. 확실하면 "자동 배치", 아니면 "확인 필요".
  bool get confident => reason == SuggestReason.nearbyInTime;
}

/// GPS 없는 사진 하나.
class LoosePhoto {
  const LoosePhoto({required this.id, required this.takenAt, this.nameDate});
  final String id;

  /// 사진 정보의 찍은 시간(없으면 파일 생성 시간일 수 있음).
  final DateTime takenAt;

  /// 파일 이름 속 날짜. 메신저로 받은 사진은 takenAt 이 받은 시간이라 이쪽이 더 맞다.
  final DateTime? nameDate;
}

typedef _Cand = ({Visit visit, SuggestReason reason, int visitDays, int photoDays, Duration gap, String? city, bool outside});

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// 두 날짜 사이의 날 수(달력 날짜로, 서머타임과 상관없이).
int _days(DateTime a, DateTime b) =>
    (DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inHours / 24).round();

/// [visits] 는 groupVisits 결과. 각 사진에 대해 가장 그럴듯한 방문과 도시를 고른다.
/// - 시각이 아니라 날짜로 본다. 여행 기간 안 날짜이거나, 여행 앞뒤 [edgeDays]일 안이면 후보.
/// - 도시는 늘 시간상 가장 가까운 위치 있는 사진의 도시. 그 사진과 같은 날이면 확실(nearbyInTime).
/// - 서로 다른 나라 두 여행에 똑같이 가까우면 추천하지 않고 [ambiguous] 에 넣는다(사용자에게 묻는다).
/// 추천이 없으면 결과에 넣지 않는다(사용자가 직접 배치).
List<Suggestion> suggestForLoosePhotos(
  List<LoosePhoto> loose,
  List<Visit> visits, {
  int edgeDays = 2,
  Set<String>? ambiguous,
}) {
  final out = <Suggestion>[];
  for (final p in loose) {
    // 파일 이름 날짜가 찍은 시간과 하루 넘게 다르면 이름 쪽을 믿는다(받은 사진, 편집본).
    final useName = p.nameDate != null && p.nameDate!.difference(p.takenAt).abs() > const Duration(days: 1);
    final t = useName ? p.nameDate! : p.takenAt;
    final d = _day(t);

    final cands = <_Cand>[];
    for (final v in visits) {
      final before = _days(d, _day(v.start)); // 여행 시작까지 남은 날(양수면 여행 전)
      final after = _days(_day(v.end), d); // 여행 끝난 뒤 지난 날(양수면 여행 뒤)
      final visitDays = before > 0 ? before : (after > 0 ? after : 0);
      if (visitDays > edgeDays) continue;

      // 방문 안에서 시간이 가장 가까운 위치 사진(도시를 아는 사진을 먼저, 공항 사진은 도시가 없다).
      final withCity = v.photos.where((q) => q.city != null && q.city!.isNotEmpty).toList();
      PhotoPoint? closest;
      var gap = const Duration(days: 99999);
      for (final q in withCity.isNotEmpty ? withCity : v.photos) {
        final g = q.takenAt.difference(t).abs();
        if (g < gap) {
          gap = g;
          closest = q;
        }
      }
      final photoDays = closest == null ? 99999 : _days(_day(closest.takenAt), d).abs();
      final reason = visitDays > 0
          ? SuggestReason.edgeOfVisit
          : (photoDays == 0 ? SuggestReason.nearbyInTime : SuggestReason.insideVisit);
      cands.add((
          visit: v,
          reason: reason,
          visitDays: visitDays,
          photoDays: photoDays,
          gap: gap,
          city: closest?.city,
          outside: t.isBefore(v.start) || t.isAfter(v.end)));
    }
    if (cands.isEmpty) continue;
    // 확실한 것 → 여행 안 → 앞뒤 날, 그다음 여행까지 날 수, 가장 가까운 사진까지 날 수, 시간 차이 순.
    int byDays(_Cand a, _Cand b) {
      if (a.reason != b.reason) return a.reason.index.compareTo(b.reason.index);
      if (a.visitDays != b.visitDays) return a.visitDays.compareTo(b.visitDays);
      return a.photoDays.compareTo(b.photoDays);
    }

    cands.sort((a, b) {
      final c = byDays(a, b);
      return c != 0 ? c : a.gap.compareTo(b.gap);
    });
    final best = cands.first;
    // 같은 날 찍은 위치 사진이 없는데 다른 나라 여행과 날 수로 똑같이 가까우면 묻는다.
    final tie = best.reason != SuggestReason.nearbyInTime &&
        cands.skip(1).any((c) => byDays(c, best) == 0 && c.visit.countryCode != best.visit.countryCode);
    if (tie) {
      ambiguous?.add(p.id);
      continue;
    }
    out.add(Suggestion(
      photoId: p.id,
      visit: best.visit,
      city: best.city,
      reason: best.reason,
      usedFileNameDate: useName,
      when: t,
      outsideSpan: best.outside,
    ));
  }
  return out;
}

/// 위치 없는 사진이 갈 수 있는 곳 하나: 여행(방문 번호)과 그 안의 도시('' = 도시 모름).
class PlaceGuess {
  const PlaceGuess(this.visit, this.city, this.gap);
  final int visit;
  final String city;

  /// 그 도시에서 찍은 위치 있는 사진과 시간 차이(가장 가까운 것).
  final Duration gap;
}

/// [t] 에 찍은 사진을 넣을 만한 곳을 그럴듯한 순서로. [first] 여행의 도시들을 먼저(시간이 가까운 순),
/// 그다음 다른 여행을 시간이 가까운 순으로. 사용자가 "다른 폴더"를 고를 때 보여 준다.
List<PlaceGuess> placesFor(DateTime t, List<Visit> visits, {int? first, int max = 8}) {
  final mine = <PlaceGuess>[];
  final others = <PlaceGuess>[];
  for (var i = 0; i < visits.length; i++) {
    final byCity = <String, Duration>{};
    for (final q in visits[i].photos) {
      final c = q.city ?? '';
      final g = q.takenAt.difference(t).abs();
      final old = byCity[c];
      if (old == null || g < old) byCity[c] = g;
    }
    final list = [for (final e in byCity.entries) PlaceGuess(i, e.key, e.value)]
      ..sort((a, b) => a.gap.compareTo(b.gap));
    if (i == first) {
      mine.addAll(list);
    } else if (list.isNotEmpty) {
      others.add(list.first); // 다른 여행은 가장 가까운 도시 하나만
    }
  }
  others.sort((a, b) => a.gap.compareTo(b.gap));
  return [...mine, ...others].take(max).toList();
}
