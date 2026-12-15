import '../storage/folder_rules.dart';

/// 정리 전 검토 화면의 한 줄: 하나의 폴더와 그 폴더로 갈 사진들.
class PlanItem {
  PlanItem(
      {required this.key,
      required List<String> defaultSegments,
      required this.start,
      List<String>? assetIds,
      this.targetRel})
      : defaultSegments = List.unmodifiable(defaultSegments),
        segments = List.of(defaultSegments),
        assetIds = assetIds ?? [];

  /// 규칙이 만든 원래 경로. 사용자가 바꾼 이름을 저장할 때 열쇠로 쓴다.
  final String key;
  final List<String> defaultSegments;
  final DateTime start;
  final List<String> assetIds;

  /// 이미 있는 내 폴더(예: 'DCIM/나트랑/')로 넣을 때. 이 줄은 앱 폴더 아래가 아니라 그 폴더로 간다.
  final String? targetRel;

  /// 사용자가 고친 경로(처음엔 원래 경로와 같다).
  List<String> segments;

  bool get edited => segments.join('/') != defaultSegments.join('/');

  void reset() => segments = List.of(defaultSegments);

  void rename(List<String> names) {
    segments = [for (final s in names) sanitize(s)].where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) reset();
  }
}

/// 실제로 만들 경로. [numbered]면 사용자가 정한 순서대로 각 단계 앞에 01_, 02_ 를 붙여
/// 갤러리·파일 앱에서도 그 순서로 보이게 한다(폴더는 이름순으로만 정렬되므로).
List<List<String>> finalPaths(List<PlanItem> items, {bool numbered = false}) {
  if (!numbered) return [for (final i in items) i.segments];
  final order = <String, Map<String, int>>{}; // 부모 경로 → (이름 → 번호)
  return [
    for (final i in items)
      [
        for (var d = 0; d < i.segments.length; d++)
          () {
            final parent = i.segments.sublist(0, d).join('/');
            final siblings = order.putIfAbsent(parent, () => {});
            final n = siblings.putIfAbsent(i.segments[d], () => siblings.length + 1);
            return '${n.toString().padLeft(2, '0')}_${i.segments[d]}';
          }(),
      ],
  ];
}

/// 이름을 같게 고쳐서 한 폴더로 합쳐지는 줄들의 경로.
Set<String> mergedPaths(List<List<String>> paths) {
  final seen = <String>{};
  final dup = <String>{};
  for (final p in paths) {
    final k = p.join('/');
    if (!seen.add(k)) dup.add(k);
  }
  return dup;
}
