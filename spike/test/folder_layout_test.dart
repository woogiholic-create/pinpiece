import 'package:flutter_test/flutter_test.dart';
import 'package:spike/geo/visits.dart';
import 'package:spike/storage/folder_preview.dart';
import 'package:spike/storage/folder_rules.dart';

PhotoPoint pt(String id, DateTime t, String cc, [String city = '']) =>
    PhotoPoint(id: id, takenAt: t, countryCode: cc, city: city);

void main() {
  test('기간 표기: 월 두 자리, 달이 바뀌면 물결', () {
    expect(visitLabel(DateTime(2026, 1, 10), DateTime(2026, 1, 15)), '26.01');
    expect(visitLabel(DateTime(2026, 2, 24), DateTime(2026, 3, 3)), '26.02~03');
    expect(visitLabel(DateTime(2025, 12, 28), DateTime(2026, 1, 2)), '25.12~26.01');
    expect(visitLabel(DateTime(2026, 5, 3), DateTime(2026, 5, 6), needDay: true), '26.05.03~05.06');
  });

  test('나라 → 날짜, 날짜_나라', () {
    final all = exampleVisits();
    expect(planFolders(FolderStyle.countryThenDate.pattern, all).map((e) => e.segments.join('/')).toList(),
        ['그리스/26.01_그리스', '그리스/26.12_그리스', '스위스/26.02~03_스위스']);
    expect(planFolders(FolderStyle.dateCountry.pattern, all).map((e) => e.segments.join('/')).toList(),
        ['26.01_그리스', '26.02~03_스위스', '26.12_그리스']);
    expect(planFolders(FolderStyle.countryThenDate.pattern, all).first.count, 73); // 아테네+산토리니
  });

  test('같은 달 같은 나라 두 번이면 날짜까지', () {
    final a = VisitSummary(
        countryCode: 'JP', country: '일본', start: DateTime(2026, 5, 2), end: DateTime(2026, 5, 4), cityCounts: const {'오사카': 1});
    final b = VisitSummary(
        countryCode: 'JP', country: '일본', start: DateTime(2026, 5, 20), end: DateTime(2026, 5, 22), cityCounts: const {'도쿄': 1});
    expect(planFolders(FolderStyle.dateCountry.pattern, [a, b]).map((e) => e.segments.first).toList(),
        ['26.05.02~05.04_일본', '26.05.20~05.22_일본']);
  });

  test('2월 말~3월 초 이어진 스위스 여행은 한 방문, 이탈리아를 거쳐도', () {
    final visits = groupVisits([
      for (var i = 0; i < 20; i++) pt('h$i', DateTime(2026, 1, i + 1), 'KR'),
      pt('a', DateTime(2026, 2, 24), 'CH'),
      pt('b', DateTime(2026, 2, 27), 'IT'),
      pt('c', DateTime(2026, 3, 2), 'IT'),
      pt('d', DateTime(2026, 3, 6), 'CH'), // 스위스 사진끼리는 10일 차이, 사이에 집 사진 없음
      pt('h', DateTime(2026, 3, 9), 'KR'),
      pt('e', DateTime(2026, 3, 20), 'CH'), // 집에 다녀온 뒤 다시 스위스 → 새 방문
    ], homeCountry: 'KR');
    final ch = visits.where((v) => v.countryCode == 'CH').toList();
    expect(ch.length, 2);
    expect(visitLabel(ch.first.start, ch.first.end), '26.02~03');
  });

  test('미리보기 트리', () {
    final lines = previewLines('여행사진', planFolders(FolderStyle.countryThenDate.pattern, exampleVisits()));
    expect(lines, [
      '여행사진/',
      '   그리스/',
      '      26.01_그리스  (73)',
      '      26.12_그리스  (19)',
      '   스위스/',
      '      26.02~03_스위스  (85)',
    ]);
  });

  test('나라 안에 도시: 맨 끝 폴더 이름만 봐도 날짜·나라·도시를 알 수 있다', () {
    final all = exampleVisits();
    expect(
        planFolders(FolderStyle.countryThenDateCity.pattern, all)
            .map((e) => e.segments.join('/'))
            .toList(),
        [
          '그리스/26.01_그리스_산토리니',
          '그리스/26.01_그리스_아테네',
          '그리스/26.12_그리스_아테네',
          '스위스/26.02~03_스위스_인터라켄',
          '스위스/26.02~03_스위스_체르마트',
        ]);
    expect(
        planFolders(FolderStyle.dateCountryCity.pattern, all).map((e) => e.segments.join('/')).first,
        '26.01_그리스_산토리니');
    expect(planFolders(FolderStyle.countryCity.pattern, all).map((e) => e.segments.join('/')).toList(),
        ['그리스_산토리니', '그리스_아테네', '스위스_인터라켄', '스위스_체르마트']);
    expect(planFolders(FolderStyle.countryCity.pattern, all).firstWhere((e) => e.segments.first == '그리스_아테네').count, 61);
    expect(planFolders(FolderStyle.dateFlagCountry.pattern, all).first.segments, ['26.01_🇬🇷_그리스']);
    expect(legacyStyle('dateThenCountry', 'city'), FolderStyle.dateCountryCity);
    expect(legacyStyle(null, null), FolderStyle.countryThenDate);
  });

  test('폴더 이름 언어는 앱 언어와 따로', () {
    expect(resolveFolderLang('auto', 'ko'), 'ko');
    expect(resolveFolderLang(null, 'ko'), 'ko');
    expect(resolveFolderLang('en', 'ko'), 'en');
    expect(resolveFolderLang('auto', 'fr'), 'en');
    expect(rootFolderName('en'), 'Travel Photos');
    expect(
        planFolders(FolderStyle.countryThenDate.pattern, exampleVisits(lang: 'en'))
            .map((e) => e.segments.join('/'))
            .toList(),
        ['Greece/26.01_Greece', 'Greece/26.12_Greece', 'Switzerland/26.02~03_Switzerland']);
  });

  test('누른 순서대로 폴더 이름을 조합하고 저장했다 다시 읽는다', () {
    final all = exampleVisits();
    const p = FolderPattern([FolderPart.flag, FolderPart.country, FolderPart.city, FolderPart.date]);
    expect(planFolders(p, all).map((e) => e.segments.join('/')), contains('🇬🇷_그리스_산토리니_26.01'));
    const q = FolderPattern([FolderPart.city], countryParent: true);
    expect(planFolders(q, all).map((e) => e.segments.join('/')).toList(),
        ['그리스/산토리니', '그리스/아테네', '스위스/인터라켄', '스위스/체르마트']);
    expect(FolderPattern.decode(p.encode()), p);
    expect(FolderPattern.decode(FolderPattern.standard.encode()), FolderPattern.standard);
    expect(FolderPattern.decode('nonsense'), isNull);
  });

  test('분류 깊이 나라 > 도시: 이름에 도시가 없으면 도시 폴더를 하나 더', () {
    final all = exampleVisits();
    final flat = FolderStyle.dateCountry.pattern;
    final deep = planFolders(flat, all, citySub: true).map((e) => e.segments.join('/')).toList();
    expect(deep, contains('26.01_그리스/산토리니'));
    expect(deep.every((k) => k.contains('/')), isTrue);
    // 이름에 이미 도시가 있으면 더 넣지 않는다
    final withCity = flat.copyWith(parts: [FolderPart.date, FolderPart.country, FolderPart.city]);
    expect(planFolders(withCity, all, citySub: true).every((e) => e.segments.length == 1), isTrue);
  });
}
