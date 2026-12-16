import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/city_db.dart';

/// 큰 도시로 묶기: 인구 ÷ (거리+10km)² 가 가장 큰 곳(거리 0 은 사진이 찍힌 마을 자신).
void main() {
  String pick(Map<String, (int, double)> c) =>
      (c.entries.toList()..sort((a, b) => hubScore(b.value.$1, b.value.$2).compareTo(hubScore(a.value.$1, a.value.$2))))
          .first
          .key;

  test('큰 도시 옆 작은 마을은 큰 도시로', () {
    expect(pick({'베르사유': (85000, 0), '파리': (2100000, 17)}), '파리');
    expect(pick({'하코네': (11000, 0), '오다와라': (190000, 15), '요코하마': (3600000, 50)}), '요코하마');
    expect(pick({'신주쿠': (340000, 0), '도쿄': (8300000, 5)}), '도쿄');
  });

  test('그 자체로 큰 도시는 제 이름', () {
    expect(pick({'교토': (1460000, 0), '오사카': (2590000, 43)}), '교토');
    expect(pick({'샌프란시스코': (870000, 0), '산호세': (1030000, 70)}), '샌프란시스코');
    expect(pick({'파타야': (100000, 0), '방콕': (5100000, 120)}), '파타야');
  });

  test('큰 도시가 멀면 그 마을 이름', () {
    // 크라이스트처치(36만)는 퀸스타운에서 150km 넘게 떨어져 후보에도 들지 않는다.
    expect(pick({'퀸스타운': (16000, 0), '더니든(11만)': (114000, 0 + 190)}), '퀸스타운');
  });
}
