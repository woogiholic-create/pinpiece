import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/media_filter.dart';

void main() {
  test('동영상 길이 한도는 안드로이드 int(밀리초)에 들어간다', () {
    // 넘으면 getAssetPathList 가 "Long cannot be cast to Integer" 로 실패한다.
    expect(anySize.durationConstraint.max.inMilliseconds, lessThan(1 << 31));
    expect(anySize.durationConstraint.allowNullable, isTrue);
    expect(anySize.sizeConstraint.ignoreSize, isTrue);
  });
}
