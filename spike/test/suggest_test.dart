import 'package:flutter_test/flutter_test.dart';
import 'package:spike/clues/suggest.dart';
import 'package:spike/geo/visits.dart';
import 'package:spike/store/app_store.dart';
import 'package:spike/store/sidecar.dart';

void main() {
  PhotoPoint pt(String id, DateTime t, String cc, String city) =>
      PhotoPoint(id: id, takenAt: t, countryCode: cc, city: city);

  final visits = groupVisits([
    for (var i = 0; i < 20; i++) pt('h$i', DateTime(2025, 1, i + 1), 'KR', '서울'),
    pt('o1', DateTime(2025, 5, 12, 10), 'JP', '오사카'),
    pt('o2', DateTime(2025, 5, 13, 18), 'JP', '오사카'),
    pt('k1', DateTime(2025, 5, 14, 11), 'JP', '교토'),
    pt('k2', DateTime(2025, 5, 16, 15), 'JP', '교토'),
  ]);

  test('photo taken near a located photo gets its city, confidently', () {
    final s = suggestForLoosePhotos(
      [LoosePhoto(id: 'x', takenAt: DateTime(2025, 5, 14, 12))],
      visits,
    ).single;
    expect(s.city, '교토');
    expect(s.reason, SuggestReason.nearbyInTime);
    expect(s.confident, isTrue);
  });

  test('messenger photo uses the date in its file name', () {
    final s = suggestForLoosePhotos(
      [LoosePhoto(id: 'y', takenAt: DateTime(2025, 6, 1), nameDate: DateTime(2025, 5, 12, 11))],
      visits,
    ).single;
    expect(s.usedFileNameDate, isTrue);
    expect(s.city, '오사카');
  });

  test('up to two days before the trip gets the first city, but needs a check; three days is nothing', () {
    final r = suggestForLoosePhotos([
      LoosePhoto(id: 'z', takenAt: DateTime(2025, 5, 10, 8)),
      LoosePhoto(id: 'v', takenAt: DateTime(2025, 5, 9, 23)),
      LoosePhoto(id: 'w', takenAt: DateTime(2025, 8, 1)),
    ], visits);
    expect(r.length, 1);
    expect(r.single.photoId, 'z');
    expect(r.single.reason, SuggestReason.edgeOfVisit);
    expect(r.single.city, '오사카');
    expect(r.single.confident, isFalse);
  });

  test('dates, not hours: same day as a located photo is sure, another day inside the trip still gets the nearest city', () {
    final r = suggestForLoosePhotos([
      LoosePhoto(id: 'a', takenAt: DateTime(2025, 5, 13, 7)), // o2 는 같은 날 18시
      LoosePhoto(id: 'b', takenAt: DateTime(2025, 5, 15, 12)), // 같은 날 위치 사진 없음, 가장 가까운 건 교토
      LoosePhoto(id: 'c', takenAt: DateTime(2025, 5, 16, 23, 50)), // 마지막 날 밤
    ], visits);
    final by = {for (final s in r) s.photoId: s};
    expect(by['a']!.reason, SuggestReason.nearbyInTime);
    expect(by['a']!.city, '오사카');
    expect(by['b']!.reason, SuggestReason.insideVisit);
    expect(by['b']!.city, '교토');
    expect(by['b']!.confident, isFalse);
    expect(by['c']!.reason, SuggestReason.nearbyInTime);
  });

  test('equally close to two trips in different countries: ask instead of guessing', () {
    final two = groupVisits([
      for (var i = 0; i < 20; i++) pt('h$i', DateTime(2025, 1, i + 1), 'KR', '서울'),
      pt('o1', DateTime(2025, 5, 12, 10), 'JP', '오사카'),
      pt('o2', DateTime(2025, 5, 16, 18), 'JP', '오사카'),
      pt('t1', DateTime(2025, 5, 18, 9), 'TH', '방콕'),
      pt('t2', DateTime(2025, 5, 20, 9), 'TH', '방콕'),
    ]);
    expect(two.length, 2);
    final asked = <String>{};
    final r = suggestForLoosePhotos([
      LoosePhoto(id: 'mid', takenAt: DateTime(2025, 5, 17, 12)),
      LoosePhoto(id: 'jp', takenAt: DateTime(2025, 5, 16, 22)),
    ], two, ambiguous: asked);
    expect(asked, {'mid'});
    expect(r.single.photoId, 'jp');
    expect(r.single.visit.countryCode, 'JP');
  });

  test('sidecar text reads without the app', () {
    final v = visits.single;
    final text = visitSidecarText(visit: v, countryName: '일본', notes: {
      ScopeKey.visit(v): Note(text: '첫 가족 여행', mood: '😊', updatedAt: DateTime(2025, 5, 20)),
      ScopeKey.day(v, DateTime(2025, 5, 14)): Note(text: '비 오는 교토', updatedAt: DateTime(2025, 5, 20)),
    });
    expect(text, '일본 · 2025-05-12~05-16\n오사카, 교토\n\n😊 첫 가족 여행\n\n[2025-05-14] 비 오는 교토\n');
  });

  test('places for a loose photo: its trip cities first, nearest city first', () {
    final jp = visits.indexWhere((v) => v.countryCode == 'JP');
    final p = placesFor(DateTime(2025, 5, 15, 9), visits, first: jp);
    expect(p.first.visit, jp);
    expect(p.first.city, '교토');
    expect(p.map((g) => g.city).take(2), ['교토', '오사카']);
  });
}
