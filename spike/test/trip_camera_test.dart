import 'package:flutter_test/flutter_test.dart';
import 'package:spike/trip/trip_mode.dart';

void main() {
  test('only camera photos go into travel mode', () {
    expect(isCameraPhoto(relativePath: 'DCIM/Camera/', title: '20261212_101010.jpg'), isTrue);
    expect(isCameraPhoto(relativePath: 'DCIM/Screenshots/', title: 'Screenshot_20261212.jpg'), isFalse);
    expect(isCameraPhoto(relativePath: 'DCIM/Camera/', title: 'Screenshot_20261212.jpg'), isFalse);
    expect(isCameraPhoto(relativePath: 'Pictures/KakaoTalk/', title: 'KakaoTalk_20261212_1.jpg'), isFalse);
    expect(isCameraPhoto(relativePath: 'Download/', title: 'a.jpg'), isFalse);
    expect(isCameraPhoto(relativePath: 'Pictures/여행사진/26.12_스위스/', title: 'a.jpg'), isFalse);
    expect(isCameraPhoto(isIos: true, title: 'IMG_0001.HEIC'), isTrue);
    expect(isCameraPhoto(isIos: true, title: 'IMG_0002.PNG', iosSubtype: 4), isFalse);
  });
}
