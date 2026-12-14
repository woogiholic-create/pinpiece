import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/folder_rename.dart';
import 'package:spike/storage/folder_rules.dart';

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
      expect(splitFolderName('2026-02~03_Japan').date, '26.02~03');
      expect(splitFolderName('26.05.20~06.02_일본').date, '26.05.20~06.02');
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
    });
  });
}

