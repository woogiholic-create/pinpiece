import '../geo/visits.dart';

/// GPS 없는 사진을 어느 방문·도시에 넣을지 추천하는 이유.
enum SuggestReason {
  /// 같은 방문 안, 가까운 시간에 찍은 위치 있는 사진이 있다.
  nearbyInTime,

  /// 방문 기간 안이지만 가까운 위치 사진은 멀다.
  insideVisit,

  /// 방문 앞뒤 하루 안(공항, 출발 전날 등).
  edgeOfVisit,
}

class Suggestion {
  const Suggestion({
    required this.photoId,
    required this.visit,
    required this.city,
    required this.reason,
    required this.usedFileNameDate,
  });

  final String photoId;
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

/// [visits] 는 groupVisits 결과. 각 사진에 대해 가장 그럴듯한 방문과 도시를 고른다.
/// 추천이 없으면 결과에 넣지 않는다(사용자가 직접 배치).
List<Suggestion> suggestForLoosePhotos(
  List<LoosePhoto> loose,
  List<Visit> visits, {
  Duration near = const Duration(hours: 2),
  Duration edge = const Duration(days: 1),
}) {
  final out = <Suggestion>[];
  for (final p in loose) {
    // 파일 이름 날짜가 찍은 시간과 하루 넘게 다르면 이름 쪽을 믿는다(받은 사진, 편집본).
    final useName = p.nameDate != null && p.nameDate!.difference(p.takenAt).abs() > const Duration(days: 1);
    final t = useName ? p.nameDate! : p.takenAt;

    Visit? bestVisit;
    SuggestReason? bestReason;
    Duration bestGap = const Duration(days: 9999);
    String? bestCity;

    for (final v in visits) {
      final inside = !t.isBefore(v.start) && !t.isAfter(v.end);
      final nearEdge = !inside &&
          t.isAfter(v.start.subtract(edge)) &&
          t.isBefore(v.end.add(edge));
      if (!inside && !nearEdge) continue;

      // 방문 안에서 시간이 가장 가까운 위치 사진.
      PhotoPoint? closest;
      var gap = const Duration(days: 9999);
      for (final q in v.photos) {
        final g = q.takenAt.difference(t).abs();
        if (g < gap) {
          gap = g;
          closest = q;
        }
      }
      final reason = !inside
          ? SuggestReason.edgeOfVisit
          : (gap <= near ? SuggestReason.nearbyInTime : SuggestReason.insideVisit);
      if (bestReason == null || reason.index < bestReason.index || (reason == bestReason && gap < bestGap)) {
        bestVisit = v;
        bestReason = reason;
        bestGap = gap;
        bestCity = closest?.city;
      }
    }
    if (bestVisit != null) {
      out.add(Suggestion(
        photoId: p.id,
        visit: bestVisit,
        city: bestReason == SuggestReason.edgeOfVisit ? null : bestCity,
        reason: bestReason!,
        usedFileNameDate: useName,
      ));
    }
  }
  return out;
}
