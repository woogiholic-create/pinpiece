import 'package:flutter_test/flutter_test.dart';
import 'package:spike/storage/consent_moves.dart';
import 'package:spike/storage/move_chunks.dart';

List<(String, String)> _pairs(int n) => [for (var i = 0; i < n; i++) ('Pictures/A/', '$i')];

void main() {
  test('확인 창 기록에서 걸린 시간을 읽는다', () {
    expect(consentMs('code=0 ms=85 n=400'), 85);
    expect(consentMs(''), isNull);
  });

  test('창이 안 뜨고 바로 거절되면 나눠서 다시 묻고, 작은 묶음은 옮겨진다', () async {
    final sizes = <int>[];
    final (n, noDialog) = await moveWithConsent(
      chunkMoves(_pairs(400), 400),
      (c) async {
        final size = c.values.fold<int>(0, (s, l) => s + l.length);
        sizes.add(size);
        return size > 100 ? null : size; // 큰 요청은 휴대폰이 막는다고 가정
      },
      lastConsent: () async => 'code=0 ms=40 n=0',
    );
    expect(n, 400);
    expect(noDialog, isFalse);
    expect(sizes.first, 400);
    expect(sizes.where((s) => s <= 100).fold<int>(0, (a, b) => a + b), 400);
  });

  test('작은 묶음까지 창이 안 뜨면 미디어 관리 안내용으로 알린다', () async {
    final (n, noDialog) = await moveWithConsent(
      chunkMoves(_pairs(200), 200),
      (c) async => null,
      lastConsent: () async => 'code=0 ms=30 n=0',
    );
    expect(n, isNull);
    expect(noDialog, isTrue);
  });

  test('사용자가 창을 보고 거절하면 다시 묻지 않는다', () async {
    var calls = 0;
    final (n, noDialog) = await moveWithConsent(
      chunkMoves(_pairs(200), 200),
      (c) async {
        calls++;
        return null;
      },
      lastConsent: () async => 'code=0 ms=4200 n=200',
    );
    expect(calls, 1);
    expect(n, isNull);
    expect(noDialog, isFalse);
  });
}
