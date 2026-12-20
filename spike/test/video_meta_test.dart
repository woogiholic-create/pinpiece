import 'package:flutter_test/flutter_test.dart';
import 'package:spike/clues/video_meta.dart';

void main() {
  test('동영상 위치(ISO 6709) 읽기', () {
    expect(parseIso6709('+35.6895+139.6917/'), (35.6895, 139.6917));
    expect(parseIso6709('-33.8688+151.2093+012.000/'), (-33.8688, 151.2093));
    expect(parseIso6709('+37.5665-122.4194/'), (37.5665, -122.4194));
    expect(parseIso6709(null), isNull);
    expect(parseIso6709(''), isNull);
    expect(parseIso6709('+00.0000+000.0000/'), isNull); // 위치 없음으로 채워 둔 값
    expect(parseIso6709('+95.0+10.0/'), isNull);
  });

  test('동영상 찍은 날짜 읽기', () {
    expect(parseVideoDate('20261130T030000.000Z'), DateTime.utc(2026, 11, 30, 3));
    expect(parseVideoDate('20261130T030000'), DateTime.utc(2026, 11, 30, 3));
    expect(parseVideoDate('19040101T000000.000Z'), isNull); // 날짜 없는 영상의 기본값
    expect(parseVideoDate(null), isNull);
    expect(parseVideoDate('garbage'), isNull);
  });
}
