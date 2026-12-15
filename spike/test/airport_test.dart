import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/airports.dart';
import 'package:spike/geo/visits.dart';

PhotoPoint _p(String id, String t, String cc, {String? city, bool airport = false}) =>
    PhotoPoint(id: id, takenAt: DateTime.parse(t), countryCode: cc, city: city ?? cc, airport: airport);

void main() {
  group('공항 근처 판정', () {
    final idx = AirportIndex(const [
      Airport('ICN', 37.4691, 126.4510, large: true),
      Airport('CJU', 33.5121, 126.4925, large: true),
      Airport('YNY', 38.0613, 128.6690),
    ]);
    test('인천공항 터미널 안은 공항', () => expect(idx.near(37.4492, 126.4508)?.iata, 'ICN'));
    test('서울 시내는 공항 아님', () => expect(idx.near(37.5665, 126.9780), isNull));
    test('중간 공항은 3km 안만', () {
      expect(idx.near(38.07, 128.67)?.iata, 'YNY');
      expect(idx.near(38.11, 128.67), isNull);
    });
    test('표가 비면 언제나 아님', () => expect(AirportIndex.empty.near(37.4691, 126.4510), isNull));
  });

  group('출국·귀국 공항 사진 붙이기', () {
    final photos = [
      _p('home', '2026-05-09T20:00', 'KR', city: '서울'),
      _p('icn1', '2026-05-10T07:30', 'KR', city: '인천', airport: true),
      _p('icn2', '2026-05-10T08:10', 'KR', city: '인천', airport: true),
      _p('jp1', '2026-05-10T13:00', 'JP', city: '오사카'),
      _p('jp2', '2026-05-13T18:00', 'JP', city: '교토'),
      _p('icn3', '2026-05-13T22:40', 'KR', city: '인천', airport: true),
      _p('home2', '2026-05-14T09:00', 'KR', city: '서울'),
    ];

    test('끄면 예전처럼 해외 사진만', () {
      final v = groupVisits(photos, homeCountry: 'KR');
      expect(v.single.photos.map((p) => p.id), ['jp1', 'jp2']);
    });

    test('켜면 앞뒤 공항 사진이 같은 여행에 들어가고 날짜는 그대로', () {
      final v = groupVisits(photos, homeCountry: 'KR', attachAirport: true).single;
      expect(v.photos.map((p) => p.id).toSet(), {'jp1', 'jp2', 'icn1', 'icn2', 'icn3'});
      expect(v.start, DateTime.parse('2026-05-10T13:00'));
      expect(v.end, DateTime.parse('2026-05-13T18:00'));
      expect(v.photos.first.id, 'jp1', reason: '표지는 여행지 사진');
      expect(v.airportPhotos.every((p) => p.city == null), isTrue, reason: '도시 폴더 대신 여행 폴더로');
      expect(v.cities, {'오사카', '교토'});
    });

    test('공항으로 안 잡힌 출국 날 국내 사진도 붙는다(공항 가는 길·공항 카페)', () {
      final v = groupVisits([
        _p('icn', '2026-05-10T06:00', 'KR', airport: true),
        _p('cafe', '2026-05-10T09:00', 'KR'),
        _p('jp', '2026-05-10T13:00', 'JP'),
      ], homeCountry: 'KR', attachAirport: true).single;
      expect(v.photos.map((p) => p.id).toSet(), {'jp', 'cafe', 'icn'});
    });

    test('공항 표시가 하나도 없어도 출국·귀국 날 사진은 여행에 들어간다', () {
      final v = groupVisits([
        _p('dinner', '2026-07-01T19:00', 'KR', city: '서울'),
        _p('bus', '2026-07-02T06:30', 'KR', city: '인천'),
        _p('gate', '2026-07-02T08:00', 'KR', city: '인천'),
        _p('vn1', '2026-07-02T14:00', 'VN', city: '나트랑'),
        _p('vn2', '2026-07-06T20:00', 'VN', city: '나트랑'),
        _p('arrive', '2026-07-07T05:00', 'KR', city: '인천'),
        _p('home', '2026-07-07T09:00', 'KR', city: '서울'),
        _p('nextDay', '2026-07-08T12:00', 'KR', city: '서울'),
      ], homeCountry: 'KR', includeHome: true, attachAirport: true);
      final vn = v.firstWhere((x) => x.countryCode == 'VN');
      expect(vn.photos.map((p) => p.id).toSet(), {'bus', 'gate', 'vn1', 'vn2', 'arrive', 'home'});
      expect(vn.start, DateTime.parse('2026-07-02T14:00'), reason: '여행 날짜는 해외 사진 기준');
      final kr = v.where((x) => x.countryCode == 'KR').expand((x) => x.photos).map((p) => p.id).toSet();
      expect(kr, {'dinner', 'nextDay'}, reason: '전날 저녁·다음 날 사진은 집 사진');
    });

    test('여행 중에 위치가 한국으로 잡힌 사진도 그 여행에 들어간다', () {
      final v = groupVisits([
        _p('fr1', '2026-08-01T10:00', 'FR'),
        _p('odd', '2026-08-02T12:00', 'KR'),
        _p('fr2', '2026-08-03T10:00', 'FR'),
      ], homeCountry: 'KR', includeHome: true, attachAirport: true);
      expect(v.length, 1);
      expect(v.single.photos.map((p) => p.id).toSet(), {'fr1', 'odd', 'fr2'});
    });

    test('하루보다 먼 국내 사진은 공항이 아니면 붙이지 않는다', () {
      final v = groupVisits([
        _p('before', '2026-05-09T10:00', 'KR'),
        _p('jp', '2026-05-10T13:00', 'JP'),
      ], homeCountry: 'KR', attachAirport: true).single;
      expect(v.photos.map((p) => p.id), ['jp']);
    });

    test('3일보다 멀면 붙이지 않는다', () {
      final v = groupVisits([
        _p('icn', '2026-05-06T10:00', 'KR', airport: true),
        _p('jp', '2026-05-10T13:00', 'JP'),
      ], homeCountry: 'KR', attachAirport: true).single;
      expect(v.photos.map((p) => p.id), ['jp']);
    });

    test('장거리 비행: 도착 다음 날 첫 사진이어도 출국 공항 사진이 붙는다', () {
      final v = groupVisits([
        _p('home', '2026-11-26T12:00', 'KR', city: '서울'),
        _p('icn', '2026-11-26T18:30', 'KR', city: '인천', airport: true),
        _p('nz1', '2026-11-28T09:00', 'NZ', city: '오클랜드'),
        _p('nz2', '2026-12-05T19:00', 'NZ', city: '퀸스타운'),
        _p('icnBack', '2026-12-07T05:30', 'KR', city: '인천', airport: true),
      ], homeCountry: 'KR', includeHome: true, attachAirport: true);
      final nz = v.firstWhere((x) => x.countryCode == 'NZ');
      expect(nz.photos.map((p) => p.id).toSet(), {'nz1', 'nz2', 'icn', 'icnBack'});
      expect(v.where((x) => x.countryCode == 'KR').expand((x) => x.photos).map((p) => p.id), ['home']);
    });

    test('국내 사진도 정리할 때 공항 사진은 국내 묶음에서 빠진다', () {
      final v = groupVisits(photos, homeCountry: 'KR', includeHome: true, attachAirport: true);
      final kr = v.where((x) => x.countryCode == 'KR').expand((x) => x.photos).map((p) => p.id).toSet();
      final jp = v.firstWhere((x) => x.countryCode == 'JP').photos.map((p) => p.id).toSet();
      expect(kr, {'home', 'home2'});
      expect(jp, {'jp1', 'jp2', 'icn1', 'icn2', 'icn3'});
    });

    test('귀국하자마자 다시 출국하면 시간이 가까운 여행에 붙는다', () {
      final v = groupVisits([
        _p('jp', '2026-05-10T10:00', 'JP'),
        _p('icnBack', '2026-05-10T15:00', 'KR', airport: true),
        _p('icnOut', '2026-05-11T06:00', 'KR', airport: true),
        _p('th', '2026-05-11T12:00', 'TH'),
      ], homeCountry: 'KR', attachAirport: true);
      expect(v.firstWhere((x) => x.countryCode == 'JP').photos.map((p) => p.id), ['jp', 'icnBack']);
      expect(v.firstWhere((x) => x.countryCode == 'TH').photos.map((p) => p.id), ['th', 'icnOut']);
    });

    test('공항 사진도 집 사진이라 같은 나라 두 여행을 하나로 합치지 않는다', () {
      final v = groupVisits([
        _p('jp1', '2026-05-01T10:00', 'JP'),
        _p('icn', '2026-05-01T20:00', 'KR', airport: true),
        _p('jp2', '2026-05-06T10:00', 'JP'),
      ], homeCountry: 'KR', includeHome: true, attachAirport: true);
      expect(v.where((x) => x.countryCode == 'JP').length, 2);
    });

    test('경유지 공항 사진은 따로 여행이 되지 않고 가까운 여행에 붙는다', () {
      final v = groupVisits([
        _p('icn', '2026-06-01T09:00', 'KR', airport: true),
        _p('dxb', '2026-06-01T20:00', 'AE', airport: true),
        _p('fr1', '2026-06-02T10:00', 'FR', city: '파리'),
        _p('fr2', '2026-06-06T18:00', 'FR', city: '니스'),
        _p('dxbBack', '2026-06-07T03:00', 'AE', airport: true),
        _p('icnBack', '2026-06-07T19:00', 'KR', airport: true),
      ], homeCountry: 'KR', attachAirport: true);
      expect(v.length, 1, reason: '두바이 경유는 여행이 아님');
      final fr = v.single;
      expect(fr.countryCode, 'FR');
      expect(fr.photos.map((p) => p.id).toSet(), {'icn', 'dxb', 'fr1', 'fr2', 'dxbBack', 'icnBack'});
      expect(fr.start, DateTime.parse('2026-06-02T10:00'), reason: '여행 날짜는 늘리지 않음');
    });

    test('국내 사진도 정리할 때도 경유지 공항 사진이 여행에 붙는다', () {
      final v = groupVisits([
        _p('home', '2026-06-01T07:00', 'KR', city: '서울'),
        _p('icn', '2026-06-01T09:00', 'KR', airport: true),
        _p('hkg', '2026-06-01T14:00', 'HK', airport: true),
        _p('au1', '2026-06-02T08:00', 'AU', city: '시드니'),
      ], homeCountry: 'KR', includeHome: true, attachAirport: true);
      expect(v.where((x) => x.countryCode == 'HK'), isEmpty);
      expect(v.firstWhere((x) => x.countryCode == 'AU').photos.map((p) => p.id).toSet(), {'icn', 'hkg', 'au1'});
      expect(v.firstWhere((x) => x.countryCode == 'KR').photos.map((p) => p.id), ['home']);
    });
  });
}
