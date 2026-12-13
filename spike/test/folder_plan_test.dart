import 'package:flutter_test/flutter_test.dart';
import 'package:spike/plan/folder_plan.dart';

void main() {
  PlanItem item(String path) => PlanItem(key: path, defaultSegments: path.split('/'), start: DateTime(2026));

  test('이름 고치기와 되돌리기', () {
    final i = item('그리스/26.01');
    i.rename(['그리스', '26.01 신혼여행']);
    expect(i.edited, isTrue);
    expect(i.segments, ['그리스', '26.01 신혼여행']);
    i.rename(['그리스', 'a/b']);
    expect(i.segments.last, 'a_b'); // 폴더 이름에 못 쓰는 글자는 바꾼다
    i.reset();
    expect(i.edited, isFalse);
  });

  test('순서대로 번호 붙이기', () {
    final items = [item('스위스/26.02~03'), item('그리스/26.12'), item('그리스/26.01')];
    expect(finalPaths(items, numbered: true).map((p) => p.join('/')).toList(),
        ['01_스위스/01_26.02~03', '02_그리스/01_26.12', '02_그리스/02_26.01']);
  });

  test('이름을 같게 고치면 합쳐짐 표시', () {
    final a = item('스위스/26.02'), b = item('스위스/26.03');
    b.rename(['스위스', '26.02']);
    expect(mergedPaths(finalPaths([a, b])), {'스위스/26.02'});
  });
}
