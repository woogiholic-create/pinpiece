import '../geo/visits.dart';
import 'app_store.dart';

/// 방문 폴더에 함께 둘 "여행기록.txt" 내용. 사용자가 켰을 때만 만든다.
/// 앱이 없어도 읽히게 평범한 텍스트로 쓴다.
String visitSidecarText({
  required Visit visit,
  required String countryName,
  required Map<String, Note> notes,
}) {
  final b = StringBuffer()
    ..writeln('$countryName · ${visit.folderName()}')
    ..writeln(visit.cities.join(', '))
    ..writeln();
  final whole = notes[ScopeKey.visit(visit)];
  if (whole != null) {
    b.writeln([if (whole.mood != null) whole.mood, whole.text].join(' '));
    b.writeln();
  }
  final days = notes.keys.where((k) => k.contains('#')).toList()..sort();
  for (final k in days) {
    final n = notes[k]!;
    b.writeln('[${k.split('#').last}] ${[if (n.mood != null) n.mood, n.text].join(' ')}');
  }
  return b.toString().trimRight() + '\n';
}
