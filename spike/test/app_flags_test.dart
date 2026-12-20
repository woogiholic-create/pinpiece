import 'package:flutter_test/flutter_test.dart';
import 'package:spike/app_flags.dart';

void main() {
  test('개발자 메뉴: 릴리스 빌드에서는 숨기고, 디버그나 PINPIECE_DEV 빌드에서만 보인다', () {
    expect(devMenuVisible(releaseMode: true, devFlag: false), isFalse);
    expect(devMenuVisible(releaseMode: false, devFlag: false), isTrue);
    expect(devMenuVisible(releaseMode: true, devFlag: true), isTrue);
  });

  test('여행 모드: 저장값이 켜져 있어도 개발자 메뉴가 없으면 꺼진다 (#46 E-1)', () {
    expect(travelModeVisible(devMenuEnabled: false, savedEnabled: true), isFalse);
    expect(travelModeVisible(devMenuEnabled: true, savedEnabled: true), isTrue);
    expect(travelModeVisible(devMenuEnabled: true, savedEnabled: false), isFalse);
  });

  test('문의용 로그는 주소·경로·파일 이름·좌표를 가린다', () {
    const raw = 'copy failed content://media/external/images/media/123 '
        '/storage/emulated/0/DCIM/Camera/IMG_0001.jpg '
        'clip.MP4 at 37.56651, 126.97801 JP x3';
    final out = sanitizeLogForSharing(raw);
    expect(out, isNot(contains('content://')));
    expect(out, isNot(contains('/storage/')));
    expect(out, isNot(contains('IMG_0001')));
    expect(out, isNot(contains('clip.MP4')));
    expect(out, isNot(contains('37.56651')));
    expect(out, contains('[uri]'));
    expect(out, contains('[path]'));
    expect(out, contains('[file]'));
    expect(out, contains('[coord]'));
    expect(out, contains('JP x3'));
  });

  test('개인정보처리방침 항목은 주소가 있을 때만 보인다', () {
    expect(privacyPolicyVisible(''), isFalse);
    expect(privacyPolicyVisible('https://example.org/privacy'), isTrue);
  });
}
