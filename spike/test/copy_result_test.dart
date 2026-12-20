import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/copy_result.dart';

void main() {
  test('복사 결과: 실패, 새로 만듦, 이미 있음', () {
    expect(parseCopyResult(null).ok, isFalse);
    expect(parseCopyResult('failed').ok, isFalse);
    final made = parseCopyResult('content://media/external_primary/images/media/5');
    expect(made.ok, isTrue);
    expect(made.created, isTrue);
    expect(made.key, '5');
    final had = parseCopyResult('exists:content://media/external_primary/video/media/12');
    expect(had.ok, isTrue);
    expect(had.created, isFalse);
    expect(had.key, 'v12');
  });

  test('MediaStore 주소에서 키 읽기: 사진은 숫자, 동영상은 v + 숫자', () {
    expect(mediaKeyFromUri('content://media/external/images/media/77'), '77');
    expect(mediaKeyFromUri('content://media/external/video/media/8'), 'v8');
    expect(mediaKeyFromUri('content://com.android.externalstorage.documents/tree/x'), isNull);
  });
}
