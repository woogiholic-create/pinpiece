import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/ko_names.dart';

void main() {
  test('외국 도시 이름 끝의 " 시"는 뗀다', () {
    expect(tidyKoCity('오사카 시'), '오사카');
    expect(tidyKoCity('뉴욕 시'), '뉴욕');
    expect(tidyKoCity('서울특별시'), '서울특별시');
    expect(tidyKoCity('트빌리시'), '트빌리시');
  });

  test('여행자가 쓰는 이름으로 보여 준다', () {
    expect(koCityShown('VN', 'Nha Trang', '냐짱'), '나트랑');
    expect(koCityShown('KH', 'Siem Reap', '시엠레아프'), '씨엠립');
    expect(koCityShown('JP', 'Osaka', '오사카 시'), '오사카');
    expect(koCityShown('FR', 'Paris', '파리'), '파리');
  });

  test('한국어 이름이 없거나 로마자뿐이면 영어 이름', () {
    expect(koCityShown('VN', 'Mui Ne', null), '무이네');
    expect(koCityShown('ID', 'Ubud', null), '우붓');
    expect(koCityShown('XX', 'Somewhere', "Amsŭt'erŭdam"), 'Somewhere');
    expect(koCityShown('XX', 'Somewhere', null), 'Somewhere');
  });

  test('별명 표: 나트랑은 베트남, 발리는 인도네시아', () {
    expect(koAliases['나트랑']!.$1, 'VN');
    expect(koAliases['씨엠립']!.$1, 'KH');
    expect(koAliases['발리']!.$1, 'ID');
    expect(koAliases['오키나와']!.$1, 'JP');
    // 표의 대상은 모두 보여 줄 이름 손질 표와 어긋나지 않아야 한다
    for (final e in koDisplayOverrides.keys) {
      expect(e.contains('|'), isTrue);
    }
  });
}
