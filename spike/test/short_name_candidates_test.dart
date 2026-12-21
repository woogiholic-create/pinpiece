import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/folder_preview.dart';
import 'package:spike/storage/folder_rules.dart';

void main() {
  final usa = VisitSummary(
    countryCode: 'US',
    country: 'United States of America',
    start: DateTime(2024, 6, 1),
    end: DateTime(2024, 6, 5),
    cityCounts: {'Washington': 10},
  );

  test('나라를 안 쓰고 도시만 쓰면 나라 이름은 묻지 않는다', () {
    const p = FolderPattern([FolderPart.date, FolderPart.city, FolderPart.flag]);
    expect(shortNameCandidates(p, [usa]), {'Washington'});
  });

  test('나라 조각이나 나라 폴더가 있으면 나라 이름도 묻는다', () {
    expect(shortNameCandidates(const FolderPattern([FolderPart.date, FolderPart.country]), [usa]),
        {'United States of America'});
    expect(shortNameCandidates(const FolderPattern([FolderPart.date], countryParent: true), [usa]),
        {'United States of America'});
  });

  test('도시를 모르는데 도시만 쓰면 나라 이름으로 채우니 나라를 묻는다', () {
    final noCity = VisitSummary(
        countryCode: 'US', country: 'United States of America', start: usa.start, end: usa.end, cityCounts: const {});
    expect(shortNameCandidates(const FolderPattern([FolderPart.city, FolderPart.flag]), [noCity]),
        {'United States of America'});
  });

  test('나라 > 도시 폴더면 도시 이름도 묻는다', () {
    expect(shortNameCandidates(FolderPattern.standard, [usa], citySub: true),
        {'United States of America', 'Washington'});
    expect(shortNameCandidates(FolderPattern.standard, [usa]), {'United States of America'});
  });
}
