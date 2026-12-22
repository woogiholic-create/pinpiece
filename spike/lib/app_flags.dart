import 'package:flutter/foundation.dart';

/// 개발자 메뉴 표시 여부 (뮤즈 앱 #45 D-1과 같은 규칙). 릴리스 빌드에서는 숨기고,
/// 디버그 빌드나 --dart-define=PINPIECE_DEV=true 로 만든 내부 테스트 빌드에서만 보인다.
bool devMenuVisible({required bool releaseMode, required bool devFlag}) => !releaseMode || devFlag;

const bool kDevMenuEnabled = !kReleaseMode || bool.fromEnvironment('PINPIECE_DEV');

/// 여행 모드(시험 중) 사용 여부 (#46 E-1). 스위치가 개발자 메뉴 안에 있으므로,
/// 메뉴가 없는 빌드에서는 전에 켜 둔 저장값이 있어도 끈다(끌 방법이 없는 기능을 남기지 않게).
bool travelModeVisible({required bool devMenuEnabled, required bool savedEnabled}) =>
    devMenuEnabled && savedEnabled;

/// 개인정보처리방침 주소(운영: 웰링에셋). 저장소 docs/privacy-policy.md 를 GitHub Pages 로 공개한 주소.
/// 비어 있으면 설정에 항목을 보이지 않는다.
const String kPrivacyPolicyUrl = 'https://woogiholic-create.github.io/pinpiece/privacy-policy.html';

bool privacyPolicyVisible(String url) => url.trim().isNotEmpty;

/// 로그를 문의용으로 복사할 때 개인정보를 가린다. 실패한 파일 이름, 기기 경로,
/// MediaStore 주소, 예외 메시지에 섞인 좌표가 들어갈 수 있다.
String sanitizeLogForSharing(String log) {
  var out = log;
  out = out.replaceAll(RegExp(r'content://\S+'), '[uri]');
  out = out.replaceAll(RegExp(r'/(storage|data|sdcard|mnt|private|var)/\S*'), '[path]');
  out = out.replaceAll(
      RegExp(r'[^\s:/\[\]]+\.(jpe?g|png|heic|heif|webp|gif|dng|mp4|mov|m4v|3gp)\b', caseSensitive: false), '[file]');
  out = out.replaceAll(RegExp(r'-?\d{1,3}\.\d{4,}\s*,\s*-?\d{1,3}\.\d{4,}'), '[coord]');
  return out;
}
