/// 안드로이드 copyToAppFolder 결과. 같은 폴더에 같은 이름·크기 파일이 이미 있으면
/// 새로 복사하지 않고 "exists:<주소>"로 돌아온다(다시 정리해도 "(1)" 사본이 생기지 않게).
class CopyResult {
  const CopyResult(this.uri, {required this.created});
  static const failed = CopyResult(null, created: false);

  final String? uri;

  /// 이번에 새로 만든 사본인가. 되돌리기는 새로 만든 사본만 휴지통에 넣는다.
  final bool created;

  bool get ok => uri != null;
  String? get key => uri == null ? null : mediaKeyFromUri(uri!);
}

const _existsPrefix = 'exists:';

CopyResult parseCopyResult(String? raw) {
  if (raw == null || raw.isEmpty || raw == 'failed') return CopyResult.failed;
  if (raw.startsWith(_existsPrefix)) return CopyResult(raw.substring(_existsPrefix.length), created: false);
  return CopyResult(raw, created: true);
}

/// content://media/…/images/media/12 → "12", …/video/media/12 → "v12". 다른 주소는 null.
String? mediaKeyFromUri(String uri) {
  final m = RegExp(r'/(images|video)/media/(\d+)$').firstMatch(uri);
  if (m == null) return null;
  return m.group(1) == 'video' ? 'v${m.group(2)}' : m.group(2);
}
