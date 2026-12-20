import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/visits.dart';

PhotoPoint kr(String id, DateTime t, String city, double lat, double lng) =>
    PhotoPoint(id: id, takenAt: t, countryCode: 'KR', city: city, lat: lat, lng: lng);

const seoul = (37.5665, 126.9780);
const jeju = (33.4996, 126.5312);
const gangneung = (37.7519, 128.8761);

/// 서울에서 1월 1일부터 매일 한 장(집으로 보일 만큼). 여행 날짜와 겹치지 않게 일찍 끝난다.
List<PhotoPoint> seoulDaily({int days = 60}) => [
      for (var d = 0; d < days; d++)
        kr('s$d', DateTime(2026, 1, 1).add(Duration(days: d, hours: 12)), '서울', seoul.$1 + d * 1e-4, seoul.$2),
    ];

List<PhotoPoint> trip(String prefix, DateTime start, int days, String city, (double, double) at) => [
      for (var d = 0; d < days; d++)
        for (var h = 0; h < 3; h++)
          kr('$prefix$d-$h', start.add(Duration(days: d, hours: 9 + h * 3)), city, at.$1 + h * 1e-3, at.$2),
    ];

List<Visit> domestic(List<Visit> v) => [for (final x in v) if (x.countryCode == 'KR') x];

void main() {
  test('서울에 사는 사람의 제주 3일은 국내 여행 하나', () {
    final photos = [...seoulDaily(), ...trip('j', DateTime(2026, 4, 10), 3, '제주', jeju)];
    final v = groupVisits(photos, homeCountry: 'KR', farDomesticKm: 300);
    final d = domestic(v);
    expect(d.length, 1);
    expect(d.single.photos.length, 9);
    expect(d.single.cities, {'제주'});
  });

  test('서울→강릉(약 170km)은 일상 이동이라 여행이 아니다', () {
    final photos = [...seoulDaily(), ...trip('g', DateTime(2026, 4, 10), 2, '강릉', gangneung)];
    expect(domestic(groupVisits(photos, homeCountry: 'KR', farDomesticKm: 300)), isEmpty);
  });

  test('먼 국내 여행 설정을 끄면 예전처럼 국내 사진은 빠진다', () {
    final photos = [...seoulDaily(), ...trip('j', DateTime(2026, 4, 10), 3, '제주', jeju)];
    expect(domestic(groupVisits(photos, homeCountry: 'KR')), isEmpty);
  });

  test('앨범이 제주 여행뿐이라 집을 모를 때도 제주는 여행', () {
    final photos = trip('j', DateTime(2026, 4, 10), 4, '제주', jeju);
    expect(domestic(groupVisits(photos, homeCountry: 'KR', farDomesticKm: 300)).length, 1);
  });

  test('residence-like region is not a trip: 제주에 사는 사람의 제주 일상은 여행이 아니다', () {
    final photos = [
      for (var d = 0; d < 120; d += 3)
        kr('j$d', DateTime(2026, 1, 1).add(Duration(days: d, hours: 10)), '제주', jeju.$1, jeju.$2),
    ];
    expect(domestic(groupVisits(photos, homeCountry: 'KR', farDomesticKm: 300)), isEmpty);
  });

  test('국내 사진 모두 넣기를 켜면 먼 국내 여행 설정과 상관없이 같다', () {
    final photos = [...seoulDaily(days: 20), ...trip('j', DateTime(2026, 4, 10), 3, '제주', jeju)];
    final a = groupVisits(photos, homeCountry: 'KR', includeHome: true);
    final b = groupVisits(photos, homeCountry: 'KR', includeHome: true, farDomesticKm: 300);
    expect(b.map((v) => v.photos.length), a.map((v) => v.photos.length));
  });

  test('해외 여행 묶음은 바뀌지 않는다', () {
    final jp = [
      for (var d = 0; d < 3; d++)
        PhotoPoint(
            id: 'o$d',
            takenAt: DateTime(2026, 5, 2 + d, 12),
            countryCode: 'JP',
            city: '오사카',
            lat: 34.69,
            lng: 135.50),
    ];
    final photos = [...seoulDaily(days: 90), ...trip('j', DateTime(2026, 4, 10), 3, '제주', jeju), ...jp]
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    final off = groupVisits(photos, homeCountry: 'KR', attachAirport: true);
    final on = groupVisits(photos, homeCountry: 'KR', attachAirport: true, farDomesticKm: 300);
    final jpOff = off.where((v) => v.countryCode == 'JP').map((v) => v.photos.length).toList();
    final jpOn = on.where((v) => v.countryCode == 'JP').map((v) => v.photos.length).toList();
    expect(jpOn, jpOff);
    expect(domestic(on).length, 1);
  });

  test('집 기준 좌표는 가장 자주 찍은 도시 사진 위치의 가운데 값', () {
    final base = inferHomeBase(seoulDaily(), 'KR');
    expect(base, isNotNull);
    expect(base!.lat, closeTo(seoul.$1, 0.01));
    expect(inferHomeBase(trip('j', DateTime(2026, 4, 10), 3, '제주', jeju), 'KR'), isNull);
  });
}
