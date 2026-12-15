/// (새 경로, id) 목록을 시스템 요청 한 번에 보낼 크기로 나눈다. 순서와 경로는 그대로.
List<Map<String, List<String>>> chunkMoves(List<(String, String)> pairs, int size) {
  final out = <Map<String, List<String>>>[];
  for (var i = 0; i < pairs.length; i += size) {
    final m = <String, List<String>>{};
    for (final (to, id) in pairs.sublist(i, i + size > pairs.length ? pairs.length : i + size)) {
      (m[to] ??= []).add(id);
    }
    out.add(m);
  }
  return out;
}
