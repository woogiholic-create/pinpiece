import 'package:flutter_test/flutter_test.dart';
import 'package:spike/clues/filename_date.dart';
import 'package:spike/geo/visits.dart';
import 'package:spike/storage/folder_rules.dart';

void main() {
  test('file name dates', () {
    expect(dateFromFileName('KakaoTalk_20250512_123456789.jpg'), DateTime(2025, 5, 12, 12, 34, 56));
    expect(dateFromFileName('IMG_20250512_123456.jpg'), DateTime(2025, 5, 12, 12, 34, 56));
    expect(dateFromFileName('Screenshot_2025-05-12-12-34-56.png'), DateTime(2025, 5, 12, 12, 34, 56));
    expect(dateFromFileName('photo_20250231.jpg'), isNull);
    expect(dateFromFileName('DSC01234.JPG'), isNull);
  });

  test('two trips to the same country become two visits', () {
    PhotoPoint pt(String id, DateTime t, String cc, String city) =>
        PhotoPoint(id: id, takenAt: t, countryCode: cc, city: city);
    final visits = groupVisits([
      for (var i = 0; i < 10; i++) pt('h$i', DateTime(2025, 1, i + 1), 'KR', '서울'),
      pt('a', DateTime(2023, 10, 3), 'JP', '오사카'),
      pt('b', DateTime(2023, 10, 5), 'JP', '교토'),
      pt('c', DateTime(2025, 5, 12), 'JP', '오사카'),
    ]);
    expect(visits.length, 2);
    expect(visits.first.folderName(), '2023-10-03~10-05');
    expect(visits.first.cities, {'오사카', '교토'});
  });

  test('folder names read well without the app', () {
    final seg = folderSegments(
      rule: FolderRule.countryThenDate,
      depth: FolderDepth.city,
      country: '일본',
      city: '오사카',
      visitStart: DateTime(2025, 5, 12),
    );
    expect(seg, ['일본', '25.05_일본_오사카']);
  });
}
