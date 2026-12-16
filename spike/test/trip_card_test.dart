import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:spike/geo/visits.dart';
import 'package:spike/l10n/gen/app_localizations.dart';
import 'package:spike/view/view_mode.dart';

ViewPhoto photo(String id, DateTime t, String? city, {bool airport = false}) => ViewPhoto(
      asset: AssetEntity(id: id, typeInt: 1, width: 1, height: 1),
      takenAt: t,
      name: '$id.jpg',
      lat: 0,
      lon: 0,
      cc: 'CH',
      country: '스위스',
      city: city,
      airport: airport,
    );

ViewTrip trip(List<ViewPhoto> ps) {
  final v = Visit('CH', PhotoPoint(id: ps.first.asset.id, takenAt: ps.first.takenAt, countryCode: 'CH', city: null));
  for (final p in ps.skip(1)) {
    v.add(PhotoPoint(id: p.asset.id, takenAt: p.takenAt, countryCode: 'CH', city: null));
  }
  return ViewTrip(visit: v, country: '스위스', photos: ps, folders: const []);
}

void main() {
  final ko = lookupAppLocalizations(const Locale('ko'));

  test('여행 카드: 간 순서대로 도시를 잇고 몇 박 며칠을 붙인다', () {
    final t = trip([
      photo('a', DateTime(2022, 5, 24, 9), '취리히', airport: true),
      photo('b', DateTime(2022, 5, 24, 15), '제네바'),
      photo('c', DateTime(2022, 5, 25, 10), '그린델발트'),
      photo('d', DateTime(2022, 5, 26, 11), '제네바'),
      photo('e', DateTime(2022, 5, 27, 9), null),
      photo('f', DateTime(2022, 5, 28, 20), '인터라켄'),
    ]);
    expect(t.route, '제네바 → 그린델발트 → 인터라켄');
    expect(t.dateLine(ko), '2022년 5월 24일 – 5월 28일 · 4박 5일');
    expect(ko.tripCityCount(t.cities.length), '도시 3곳');
    expect(ko.tripPhotoCount(t.photos.length), '사진 6장');
  });

  test('당일 여행과 해를 넘기는 여행', () {
    final day = trip([photo('a', DateTime(2024, 3, 2, 9), '바젤'), photo('b', DateTime(2024, 3, 2, 18), '바젤')]);
    expect(day.dateLine(ko), '2024년 3월 2일 – 3월 2일 · 당일');
    final ny = trip([photo('a', DateTime(2024, 12, 30, 9), '루체른'), photo('b', DateTime(2025, 1, 2, 18), '베른')]);
    expect(ny.dateLine(ko), '2024년 12월 30일 – 2025년 1월 2일 · 3박 4일');
  });
}
