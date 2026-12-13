/// GPS 가 없는 사진의 단서: 파일 이름 속 날짜.
/// 예) KakaoTalk_20250512_123456789.jpg, IMG_20250512_123456.jpg,
///     PXL_20250512_123456789.jpg, Screenshot_2025-05-12-12-34-56.png
DateTime? dateFromFileName(String name) {
  final patterns = <RegExp>[
    RegExp(r'(20\d{2})(\d{2})(\d{2})[_-]?(\d{2})(\d{2})(\d{2})'),
    RegExp(r'(20\d{2})-(\d{2})-(\d{2})[-_ ](\d{2})[-.](\d{2})[-.](\d{2})'),
    RegExp(r'(20\d{2})(\d{2})(\d{2})'),
    RegExp(r'(20\d{2})-(\d{2})-(\d{2})'),
  ];
  for (final re in patterns) {
    for (final m in re.allMatches(name)) {
      final y = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      final d = int.parse(m.group(3)!);
      final hasTime = m.groupCount >= 6;
      final h = hasTime ? int.parse(m.group(4)!) : 0;
      final mi = hasTime ? int.parse(m.group(5)!) : 0;
      final s = hasTime ? int.parse(m.group(6)!) : 0;
      if (mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || s > 59) {
        continue;
      }
      final dt = DateTime(y, mo, d, h, mi, s);
      // DateTime 이 31일 → 다음 달로 넘기는 경우를 걸러낸다.
      if (dt.month != mo || dt.day != d) continue;
      return dt;
    }
  }
  return null;
}
