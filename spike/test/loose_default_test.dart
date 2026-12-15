import 'package:flutter_test/flutter_test.dart';
import 'package:spike/clues/batches.dart';
import 'package:spike/clues/suggest.dart';

void main() {
  test('카메라로 찍은 묶음은 여행 앞뒤 하루여도 처음부터 켠다', () {
    expect(looseOnByDefault(BatchReason.matched, SuggestReason.edgeOfVisit, received: false, hasOptions: true), isTrue);
    expect(looseOnByDefault(BatchReason.matched, SuggestReason.insideVisit, received: false, hasOptions: true), isTrue);
  });

  test('내려받은 그림이 여행 앞뒤 하루에만 걸치면 꺼 둔다', () {
    expect(looseOnByDefault(BatchReason.matched, SuggestReason.edgeOfVisit, received: true, hasOptions: true), isFalse);
    expect(looseOnByDefault(BatchReason.matched, SuggestReason.nearbyInTime, received: true, hasOptions: true), isTrue);
  });

  test('맞출 여행이 없거나 여행 뒤에 받은 묶음은 꺼 둔다', () {
    expect(looseOnByDefault(BatchReason.none, null, received: false, hasOptions: true), isFalse);
    expect(looseOnByDefault(BatchReason.receivedAfter, null, received: true, hasOptions: true), isFalse);
    expect(looseOnByDefault(BatchReason.matched, SuggestReason.insideVisit, received: false, hasOptions: false), isFalse);
  });
}
