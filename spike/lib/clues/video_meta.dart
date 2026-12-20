/// 동영상 안에 적힌 위치·날짜 읽기. 안드로이드는 사진처럼 EXIF로 동영상 위치를 주지 않아서
/// MediaMetadataRetriever 가 돌려준 글자를 여기서 푼다(뮤즈 앱과 같은 방식).

/// "+35.6895+139.6917/" 같은 ISO 6709 위치. 0,0 이나 범위 밖이면 null.
(double, double)? parseIso6709(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)').firstMatch(s.trim());
  if (m == null) return null;
  final lat = double.tryParse(m.group(1)!);
  final lon = double.tryParse(m.group(2)!);
  if (lat == null || lon == null) return null;
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  if (lat == 0 && lon == 0) return null;
  return (lat, lon);
}

/// "20261130T030000.000Z" 같은 동영상 날짜(UTC). 1904년 같은 기본값이면 null.
DateTime? parseVideoDate(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})').firstMatch(s.trim());
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  if (v[0] < 1990) return null;
  return DateTime.utc(v[0], v[1], v[2], v[3], v[4], v[5]);
}
