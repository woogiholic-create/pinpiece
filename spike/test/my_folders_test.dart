import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/my_folders.dart';

void main() {
  test('경로 모양 맞추기', () {
    expect(normRel('Pictures/여행사진/26.12_프랑스'), 'Pictures/여행사진/26.12_프랑스/');
    expect(normRel('/DCIM//Camera/'), 'DCIM/Camera/');
    expect(normRel(''), '');
  });

  test('없어진 폴더는 빼고 남은 폴더만', () {
    final keys = ['DCIM/Camera/', 'Pictures/여행사진/26.12_프랑스/', 'Pictures/스페인여행/'];
    final live = {'DCIM/Camera/', 'Pictures/여행사진/26.12_프랑스/'};
    expect(missingFolders(keys, live), ['Pictures/스페인여행/']);
    expect(missingFolders(const [], live), isEmpty);
  });

  test('목록: 넣기·다시 지정·이름 바꾸기·빼기', () async {
    final mf = await MyFolders.load(null);
    expect(mf.isEmpty, isTrue);
    mf.add('Pictures/a/', 'a');
    mf.setShown('Pictures/a/', false);
    expect(mf.shownKeys, isEmpty);
    mf.add('Pictures/a/', 'a'); // 다시 지정하면 다시 보인다
    expect(mf.shownKeys, {'Pictures/a/'});
    mf.setShown('Pictures/a/', false);
    mf.rename('Pictures/a/', 'Pictures/b/', 'b');
    expect(mf.contains('Pictures/a/'), isFalse);
    expect(mf['Pictures/b/']!.shown, isFalse); // 지도에 보이기 설정은 그대로
    mf.remove('Pictures/b/');
    expect(mf.isEmpty, isTrue);
  });
}
