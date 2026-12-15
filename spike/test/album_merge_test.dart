import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/visits.dart';

PhotoPoint _p(String id, DateTime t, String cc) => PhotoPoint(id: id, takenAt: t, countryCode: cc, city: null);

void main() {
  final pts = [
    for (var i = 0; i < 10; i++) _p('a$i', DateTime(2019, 12, 16, 9 + i), 'VN'),
    for (var i = 0; i < 3; i++) _p('b$i', DateTime(2024, 4, 8, 10 + i), 'VN'),
    for (var i = 0; i < 4; i++) _p('c$i', DateTime(2022, 5, 24, 10 + i), 'CH'),
  ];

  test('같은 앨범의 같은 나라 여행은 날짜가 멀어도 한 여행이 된다', () {
    final visits = groupVisits(pts, homeCountry: 'KR');
    expect(visits.where((v) => v.countryCode == 'VN').length, 2);
    final albumOf = {for (final p in pts) p.id: p.id.startsWith('c') ? 'swiss' : 'nhatrang'};
    final merged = mergeByAlbum(visits, albumOf, homeCountry: 'KR');
    final vn = merged.where((v) => v.countryCode == 'VN').toList();
    expect(vn.length, 1);
    expect(vn.single.photos.length, 13);
    // 사진이 많은 2019년 여행 날짜(폴더 이름)는 그대로
    expect(vn.single.start, DateTime(2019, 12, 16, 9));
    expect(vn.single.end, DateTime(2019, 12, 16, 18));
    expect(merged.where((v) => v.countryCode == 'CH').length, 1);
  });

  test('다른 앨범이거나 앨범을 고르지 않았으면 합치지 않는다', () {
    final albumOf = {for (final p in pts) p.id: p.id.startsWith('b') ? 'other' : 'nhatrang'};
    expect(mergeByAlbum(groupVisits(pts, homeCountry: 'KR'), albumOf, homeCountry: 'KR')
        .where((v) => v.countryCode == 'VN').length, 2);
    expect(mergeByAlbum(groupVisits(pts, homeCountry: 'KR'), const {}, homeCountry: 'KR')
        .where((v) => v.countryCode == 'VN').length, 2);
  });
}
