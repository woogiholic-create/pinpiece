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
}
