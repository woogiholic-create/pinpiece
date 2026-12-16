import 'package:flutter_test/flutter_test.dart';
import 'package:spike/clues/batches.dart';
import 'package:spike/clues/suggest.dart';
import 'package:spike/geo/visits.dart';

Visit visit(String cc, String city, DateTime a, DateTime b) =>
    Visit(cc, PhotoPoint(id: '${cc}1', takenAt: a, countryCode: cc, city: city))
      ..add(PhotoPoint(id: '${cc}2', takenAt: b, countryCode: cc, city: city));

void main() {
  final ch = visit('CH', '취리히', DateTime(2026, 12, 1, 9), DateTime(2026, 12, 6, 20));
  final jp = visit('JP', '도쿄', DateTime(2026, 12, 20, 9), DateTime(2026, 12, 23, 20));

  Suggestion sug(String id, Visit v, DateTime t, SuggestReason r) =>
      Suggestion(photoId: id, visit: v, city: v.cities.first, reason: r, usedFileNameDate: false, when: t);

  test('photos received together form one batch', () {
    final t = DateTime(2026, 12, 3, 12);
    final b = groupLooseBatches([
      LooseItem(id: 'a', when: t),
      LooseItem(id: 'b', when: t.add(const Duration(minutes: 3))),
      LooseItem(id: 'c', when: t.add(const Duration(minutes: 30))),
    ], [ch]);
    expect(b.length, 2);
    expect(b.first.ids, ['a', 'b']);
  });

  test('majority decides the batch', () {
    final t = DateTime(2026, 12, 3, 12);
    final b = groupLooseBatches([
      LooseItem(id: 'a', when: t, suggestion: sug('a', ch, t, SuggestReason.nearbyInTime)),
      LooseItem(id: 'b', when: t.add(const Duration(minutes: 1)), suggestion: sug('b', ch, t, SuggestReason.insideVisit)),
      LooseItem(id: 'c', when: t.add(const Duration(minutes: 2))),
    ], [ch]);
    expect(b.single.reason, BatchReason.matched);
    expect(b.single.visit, same(ch));
    expect(b.single.detail, SuggestReason.nearbyInTime);
  });

  test('received a few days after a trip goes to that trip, unticked', () {
    final t = DateTime(2026, 12, 9, 22);
    final b = groupLooseBatches([
      LooseItem(id: 'a', when: t, received: true),
      LooseItem(id: 'b', when: t.add(const Duration(minutes: 1)), received: true),
    ], [ch, jp]);
    expect(b.single.reason, BatchReason.receivedAfter);
    expect(b.single.visit, same(ch));
  });

  test('not received, too late, or another trip in between: unknown', () {
    final mine = groupLooseBatches([LooseItem(id: 'a', when: DateTime(2026, 12, 9))], [ch]);
    expect(mine.single.reason, BatchReason.none);
    final late = groupLooseBatches([LooseItem(id: 'a', when: DateTime(2027, 1, 30), received: true)], [ch]);
    expect(late.single.reason, BatchReason.none);
    final after = groupLooseBatches([LooseItem(id: 'a', when: DateTime(2026, 12, 25), received: true)], [ch, jp]);
    expect(after.single.visit, same(jp)); // 가장 최근 여행
  });

  test('between two trips in different countries: the batch asks', () {
    final t = DateTime(2026, 12, 13, 12);
    final b = groupLooseBatches([
      LooseItem(id: 'a', when: t, received: true, ambiguous: true),
      LooseItem(id: 'b', when: t.add(const Duration(minutes: 1)), received: true, ambiguous: true),
    ], [ch, jp]);
    expect(b.single.reason, BatchReason.between);
    expect(b.single.visit, isNull);
    expect(looseOnByDefault(b.single.reason, null, received: true, hasOptions: true), isFalse);
  });

  test('screenshots and received photos', () {
    expect(looksScreenshot(title: 'Screenshot_20261203-101010.png'), isTrue);
    expect(looksScreenshot(relativePath: 'Pictures/Screenshots/', title: 'a.png'), isTrue);
    expect(looksScreenshot(isIos: true, iosSubtype: 4, title: 'IMG_1.PNG'), isTrue);
    expect(looksScreenshot(relativePath: 'DCIM/Camera/', title: '20261203_101010.jpg'), isFalse);
    // 화면 녹화와 캡처(한글 이름)도 옮기지 않는다.
    expect(looksScreenshot(relativePath: 'DCIM/Screen recordings/', title: 'Screen_Recording_20261203.mp4'), isTrue);
    expect(looksScreenshot(relativePath: 'Movies/', title: 'screenrecord-2026.mp4'), isTrue);
    expect(looksScreenshot(relativePath: 'Pictures/', title: '화면 녹화 2026-12-03.mp4'), isTrue);
    expect(looksScreenshot(relativePath: 'Pictures/캡처/', title: 'a.png'), isTrue);
    expect(looksScreenshot(relativePath: 'DCIM/Camera/', title: 'VID_20261203_101010.mp4'), isFalse);
    expect(looksReceived(relativePath: 'Pictures/KakaoTalk/', title: 'KakaoTalk_20261203_1.jpg'), isTrue);
    expect(looksReceived(relativePath: 'Download/', title: 'a.jpg'), isTrue);
    expect(looksReceived(relativePath: 'DCIM/Camera/', title: 'a.jpg'), isFalse);
    expect(looksReceived(title: 'IMG_1.HEIC'), isFalse);
  });

  test('received source: KakaoTalk and Quick Share', () {
    expect(receivedSource(relativePath: 'Pictures/KakaoTalk/', title: 'a.jpg'), ReceivedSource.kakao);
    expect(receivedSource(relativePath: 'DCIM/', title: 'KakaoTalk_20261203_1.jpg'), ReceivedSource.kakao);
    expect(receivedSource(relativePath: 'Download/Quick Share/', title: 'IMG_1.jpg'), ReceivedSource.quickShare);
    expect(receivedSource(relativePath: 'Download/Nearby Share/', title: 'IMG_1.jpg'), ReceivedSource.quickShare);
    expect(receivedSource(relativePath: 'Download/', title: 'flyer.jpg'), isNull);
    expect(receivedSource(relativePath: 'DCIM/Camera/', title: 'IMG_1.jpg'), isNull);
  });
}
