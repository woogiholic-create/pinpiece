import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/visits.dart';

PhotoPoint _p(String id, String day, String cc, [String? city]) =>
    PhotoPoint(id: id, takenAt: DateTime.parse(day), countryCode: cc, city: city ?? cc);

void main() {
  final photos = [
    _p('1', '2026-12-08', 'KR', '서울'),
    _p('2', '2026-12-09', 'KR', '서울'),
    _p('3', '2026-12-20', 'KR', '제주'),
    _p('4', '2026-12-21', 'JP', '도쿄'),
  ];

  test('집 사진은 기본으로 빼고 해외만 방문으로 묶는다', () {
    final v = groupVisits(photos, homeCountry: 'KR');
    expect(v.map((x) => x.countryCode), ['JP']);
  });

  test('국내 사진도 정리하면 3일 안으로 이어진 사진끼리 묶는다', () {
    final v = groupVisits(photos, homeCountry: 'KR', includeHome: true);
    expect(v.map((x) => '${x.countryCode}${x.photos.length}'), ['KR2', 'KR1', 'JP1']);
  });
}
