import 'folder_rules.dart';

/// 이미 있는 폴더 안 사진 한 장에서 읽은 것(찍은 날, 위치로 찾은 나라·도시).
class FolderShot {
  const FolderShot(this.takenAt, {this.cc = '', this.country = '', this.city = ''});
  final DateTime takenAt;
  final String cc;
  final String country;
  final String city;
  bool get hasPlace => cc.isNotEmpty;
}

/// 지금 폴더 구성(조각 순서·이름 언어)으로 이 폴더의 새 이름(맨 끝 폴더 이름)을 만든다.
/// 위치 있는 사진이 하나도 없으면 null(사용자가 직접 적는다).
/// 나라는 가장 많이 찍힌 나라, 도시는 그 나라에서 가장 많이 찍힌 도시, 기간은 위치 있는 사진의 처음~끝.
String? suggestFolderName(FolderPattern pattern, List<FolderShot> shots) {
  final placed = shots.where((s) => s.hasPlace).toList();
  if (placed.isEmpty) return null;
  String top(Iterable<String> keys) {
    final n = <String, int>{};
    for (final k in keys) {
      n[k] = (n[k] ?? 0) + 1;
    }
    return (n.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  final cc = top(placed.map((s) => s.cc));
  final inCc = placed.where((s) => s.cc == cc).toList();
  final cities = inCc.map((s) => s.city.trim()).where((c) => c.isNotEmpty);
  final city = cities.isEmpty ? '' : top(cities);
  final dates = inCc.map((s) => s.takenAt).toList()..sort();
  final segs = folderSegments(
    pattern: pattern,
    countryCode: cc,
    country: inCc.first.country,
    city: city,
    visitStart: dates.first,
    visitEnd: dates.last,
  );
  return segs.last;
}

/// 'Pictures/여행사진/26.12_스위스/' → 'Pictures/여행사진/'
String folderParent(String rel) {
  final t = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
  final i = t.lastIndexOf('/');
  return i < 0 ? '' : t.substring(0, i + 1);
}

/// 'Pictures/여행사진/26.12_스위스/' → '26.12_스위스'
String folderLeaf(String rel) {
  final t = rel.endsWith('/') ? rel.substring(0, rel.length - 1) : rel;
  final i = t.lastIndexOf('/');
  return i < 0 ? t : t.substring(i + 1);
}

/// 같은 자리(부모 폴더)에서 맨 끝 이름만 바꾼 경로. 쓸 수 없는 글자는 '_' 로.
String renamedPath(String rel, String name) => '${folderParent(rel)}${sanitize(name)}/';

/// PinPiece 가 만든 폴더인지(맨 위 앱 폴더 아래). 폴더 이름 언어를 바꿨어도 알아본다.
bool isAppFolder(String rel) {
  for (final lang in folderLangs) {
    if (rel.startsWith('Pictures/${rootFolderName(lang)}/')) return true;
  }
  return false;
}
