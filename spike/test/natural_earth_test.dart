import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:spike/map/world_map_page.dart';

void main() {
  test('Natural Earth 투영은 가로 0~1, 세로 0~1/aspect 안에 들어간다', () {
    expect(NaturalEarth.unit(-180, 0).dx, closeTo(0, 1e-9));
    expect(NaturalEarth.unit(180, 0).dx, closeTo(1, 1e-9));
    expect(NaturalEarth.unit(0, NaturalEarth.latTop).dy, closeTo(0, 1e-9));
    expect(NaturalEarth.unit(0, NaturalEarth.latBottom).dy, closeTo(1 / NaturalEarth.aspect, 1e-9));
    expect(NaturalEarth.aspect, greaterThan(1.6));
    // 위도가 높을수록 옆선이 안쪽으로 둥글게 들어온다.
    expect(NaturalEarth.unit(180, 70).dx, lessThan(NaturalEarth.unit(180, 0).dx));
  });

  test('꼭짓점 둥글게 하기는 점을 두 배로 만든다', () {
    final r = smoothRing(const [Offset(0, 0), Offset(1, 0), Offset(1, 1), Offset(0, 1)]);
    expect(r.length, 8);
    expect(r.first, const Offset(0.25, 0));
  });
}
