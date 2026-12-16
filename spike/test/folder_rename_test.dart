import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/folder_rename.dart';
import 'package:spike/storage/folder_rules.dart';
import 'package:spike/storage/folder_name_reader.dart';
import 'package:spike/storage/move_chunks.dart';

void main() {
  test('old folder gets a name from the current style', () {
    const pattern = FolderPattern([FolderPart.date, FolderPart.country, FolderPart.flag]);
    final shots = [
      FolderShot(DateTime(2026, 12, 3), cc: 'CH', country: 'Switzerland', city: 'Zurich'),
      FolderShot(DateTime(2026, 12, 6), cc: 'CH', country: 'Switzerland', city: 'Interlaken'),
      FolderShot(DateTime(2026, 12, 7), cc: 'CH', country: 'Switzerland', city: 'Interlaken'),
      FolderShot(DateTime(2025, 1, 1)), // 받은 사진처럼 위치 없음: 기간에 안 넣는다
    ];
    expect(suggestFolderName(pattern, shots), '26.12_Switzerland_🇨🇭');
    const withCity = FolderPattern([FolderPart.date, FolderPart.city]);
    expect(suggestFolderName(withCity, shots), '26.12_Interlaken');
  });

  test('no located photos: no suggestion', () {
    expect(suggestFolderName(FolderPattern.standard, [FolderShot(DateTime(2026, 1, 1))]), isNull);
  });

  test('only the last folder name changes', () {
    const rel = 'Pictures/여행사진/스위스/26.12_스위스/';
    expect(folderLeaf(rel), '26.12_스위스');
    expect(folderParent(rel), 'Pictures/여행사진/스위스/');
    expect(renamedPath(rel, '26.12_swiss_🇨🇭'), 'Pictures/여행사진/스위스/26.12_swiss_🇨🇭/');
    expect(renamedPath('DCIM/a/', 'b:c'), 'DCIM/b_c/');
    expect(isAppFolder(rel), isTrue);
    expect(isAppFolder('Pictures/Travel Photos/x/'), isTrue);
    expect(isAppFolder('DCIM/Camera/'), isFalse);
  });

  group('name only', () {
    const codes = {'스위스': 'CH', 'switzerland': 'CH', '일본': 'JP', 'japan': 'JP', 'united states': 'US'};
    const en = {'CH': 'Switzerland', 'JP': 'Japan', 'US': 'United States'};
    final cities = <String, List<CityHit>>{
      '인터라켄': [const CityHit(cc: 'CH', name: 'Interlaken', population: 5000)],
      'paris': [
        const CityHit(cc: 'FR', name: 'Paris', population: 2000000),
        const CityHit(cc: 'US', name: 'Paris', population: 25000),
      ],
      'new york': [const CityHit(cc: 'US', name: 'New York', population: 8000000)],
      '오사카': [const CityHit(cc: 'JP', name: 'Osaka', population: 2500000)],
    };
    String? run(FolderPattern p, String leaf) => nameOnlyTarget(p, leaf,
        countryCodeOf: codes, countryName: (c) => en[c] ?? c, citiesOf: (w) => cities[w] ?? const []);
    const dcf = FolderPattern([FolderPart.date, FolderPart.country, FolderPart.flag]);
    const dcc = FolderPattern([FolderPart.date, FolderPart.country, FolderPart.city]);

    test('date forms', () {
      expect(splitFolderName('26.12_스위스').date, '26.12');
      expect(splitFolderName('2026.12 스위스').date, '26.12');
      expect(splitFolderName('2026-02~03_Japan').date, '26.02');
      expect(splitFolderName('26.05.20~06.02_일본').date, '26.05.20');
      expect(splitFolderName('24.01_25.01_greece').date, '24.01');
      expect(splitFolderName('24.01_25.01_greece').words, ['greece']);
      expect(splitFolderName('2024.01-2025.01 Greece').words, ['Greece']);
      expect(splitFolderName('2026년 5월 3일 오사카').date, '26.05.03');
      expect(splitFolderName('🇨🇭_스위스').flagCc, 'CH');
      expect(splitFolderName('스위스').date, isNull);
      expect(splitFolderName('26.13_x').date, isNull);
    });

    test('rebuilds in the current style without reading photos', () {
      expect(run(dcf, '26.12_스위스'), '26.12_Switzerland_🇨🇭');
      expect(run(dcf, '🇨🇭 2026.12'), '26.12_Switzerland_🇨🇭');
      expect(run(dcc, '26.12_스위스_인터라켄'), '26.12_Switzerland_Interlaken');
      expect(run(dcc, '2026.05_오사카'), '26.05_Japan_Osaka');
      expect(run(dcc, '26.03_United_States_New_York'), '26.03_United States_New York');
    });

    test('keeps words it does not know, at the end', () {
      expect(run(dcf, '26.12_스위스_신혼여행'), '26.12_Switzerland_🇨🇭_신혼여행');
    });

    test('city in another country is not used', () {
      expect(run(dcc, '26.04_United_States_Paris'), '26.04_United States_Paris');
      expect(run(dcc, '26.04_Japan_Paris'), '26.04_Japan_Paris'); // Paris 는 모르는 말로 끝에
    });

    test('nothing readable: leave it', () {
      expect(run(dcf, 'Screenshots'), isNull);
      expect(run(dcf, '가족사진'), isNull);
    });

    test('phrases for lookup', () {
      expect(namePhrases(['New', 'York']), ['new', 'new york', 'york']);
      expect(namePhrases(['일본여행']), ['일본여행', '일본']);
    });

    String? runP(FolderPattern p, String leaf, String? photoDate) => nameOnlyTarget(p, leaf,
        countryCodeOf: codes,
        countryName: (c) => en[c] ?? c,
        citiesOf: (w) => cities[w] ?? const [],
        photoDate: photoDate);

    test('glued or plain trip words are dropped once the place is known', () {
      expect(run(dcf, '26.12_스위스여행'), '26.12_Switzerland_🇨🇭');
      expect(run(dcf, '26.12 일본 여행'), '26.12_Japan_🇯🇵');
      expect(run(dcc, '2026.05 오사카 trip'), '26.05_Japan_Osaka');
      expect(run(dcf, '26.12_스위스_신혼여행'), '26.12_Switzerland_🇨🇭_신혼여행', reason: '신혼은 나라·도시가 아니라 그대로');
    });

    test('no month in the name: date from when the photos were taken', () {
      expect(runP(dcf, '일본여행', '23.05'), '23.05_Japan_🇯🇵');
      expect(runP(dcc, '2023 오사카', '23.05'), '23.05_Japan_Osaka');
      expect(run(dcf, '24.01_25.01_japan'), '24.01_Japan_🇯🇵', reason: '두 날짜면 앞선 날짜 하나만');
      expect(runP(dcf, '26.12_스위스', '25.01'), '26.12_Switzerland_🇨🇭', reason: '이름에 날짜가 있으면 그 날짜');
      expect(runP(dcf, '가족사진', '23.05'), isNull, reason: '나라·도시를 모르면 그대로 둔다');
    });

    test('a small town name alone is not sure (Quick Share → Share, Nigeria)', () {
      final c2 = {...cities, 'share': [const CityHit(cc: 'NG', name: 'Share', population: 20000)]};
      final r = readFolderName(dcf, 'Quick Share',
          countryCodeOf: codes, countryName: (c) => en[c] ?? c, citiesOf: (w) => c2[w] ?? const [], photoDate: '26.12');
      expect(r?.cc, 'NG');
      expect(r?.sure, isFalse, reason: '나라 이름 없이 작은 도시 이름만 맞으면 믿지 않는다');
      final osaka = readFolderName(dcc, '2023 오사카',
          countryCodeOf: codes, countryName: (c) => en[c] ?? c, citiesOf: (w) => cities[w] ?? const [], photoDate: '23.05');
      expect(osaka?.sure, isTrue, reason: '큰 도시');
      final swiss = readFolderName(dcf, '스위스 인터라켄',
          countryCodeOf: codes, countryName: (c) => en[c] ?? c, citiesOf: (w) => cities[w] ?? const [], photoDate: '23.05');
      expect(swiss?.sure, isTrue, reason: '나라 이름이 있으면 작은 도시여도');
    });

    test('read result tells whether a place was found', () {
      final r = readFolderName(dcf, '일본여행',
          countryCodeOf: codes, countryName: (c) => en[c] ?? c, citiesOf: (w) => cities[w] ?? const [], photoDate: '23.05');
      expect(r?.place, isTrue);
      expect(r?.dateFromName, isFalse);
    });
  });

  test('moves are sent in chunks', () {
    final pairs = [for (var i = 0; i < 905; i++) (i < 500 ? 'A/' : 'B/', i.isEven ? '$i' : 'v$i')];
    final chunks = chunkMoves(pairs, 400);
    expect(chunks.length, 3);
    expect(chunks.map((c) => c.values.fold<int>(0, (n, l) => n + l.length)), [400, 400, 105]);
    expect(chunks[1].keys, ['A/', 'B/']);
    expect(chunks.expand((c) => c.values.expand((l) => l)).length, 905);
  });

  test('phone and app folders are not travel folders', () {
    expect(isSystemFolderName('Quick Share'), isTrue);
    expect(isSystemFolderName('Camera'), isTrue);
    expect(isSystemFolderName('카카오톡'), isTrue);
    expect(isSystemFolderName('나트랑'), isFalse);
  });
}
