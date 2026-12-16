import '../geo/visits.dart';
import 'suggest.dart';

/// 화면 캡처나 화면 녹화로 보이는 사진·동영상. 위치나 날짜가 여행 중이어도 여행 폴더로 옮기지 않는다.
bool looksScreenshot({String? relativePath, String? title, bool isIos = false, int iosSubtype = 0}) {
  final name = (title ?? '').toLowerCase();
  final rel = (relativePath ?? '').toLowerCase();
  if (isIos && iosSubtype & 4 != 0) return true; // PHAssetMediaSubtype.photoScreenshot
  // 화면 캡처와 화면 녹화(파일 이름이나 폴더로). 여행 사진이 아니라서 옮기지 않는다.
  const words = ['screenshot', '스크린샷', '캡처', '캡쳐', 'screenrecord', 'screen_record', 'screen-record', 'screen record', '화면 녹화', '화면녹화', 'screencapture', 'screen_capture'];
  for (final w in words) {
    if (name.contains(w) || rel.contains(w)) return true;
  }
  return name.startsWith('screen_') || name.startsWith('capture');
}

/// 메신저로 받거나 내려받은 사진으로 보이는가(안드로이드). 이런 사진은 찍은 날이 아니라 받은 날이 붙는다.
bool looksReceived({String? relativePath, String? title}) {
  final name = (title ?? '').toLowerCase();
  final rel = (relativePath ?? '').toLowerCase();
  if (name.startsWith('kakaotalk_') || rel.contains('kakaotalk')) return true;
  if (rel.isEmpty) return false; // 아이폰 등 경로를 모르면 판단하지 않는다
  return !rel.startsWith('dcim/');
}

/// 다른 사람에게서 받은 사진의 출처. 설정에서 출처마다 여행 폴더에 넣을지 고른다.
enum ReceivedSource { kakao, quickShare }

/// 파일 이름·폴더로 출처를 짐작한다(안드로이드). 모르면 null.
/// 카카오톡: KakaoTalk_ 이름이나 KakaoTalk 폴더. 퀵쉐어: 삼성 'Download/Quick Share', 'Nearby Share' 폴더.
/// 구글 퀵쉐어처럼 Download 에 바로 저장되는 사진은 내려받은 사진과 구별할 수 없다.
ReceivedSource? receivedSource({String? relativePath, String? title}) {
  final name = (title ?? '').toLowerCase();
  final rel = (relativePath ?? '').toLowerCase();
  if (name.startsWith('kakaotalk_') || rel.contains('kakaotalk')) return ReceivedSource.kakao;
  final flat = rel.replaceAll(RegExp(r'[\s_-]'), '');
  if (flat.contains('quickshare') || flat.contains('nearbyshare')) return ReceivedSource.quickShare;
  return null;
}

/// 받은 사진과 [suggestForLoosePhotos] 에 쓰는 날짜: 파일 이름 날짜가 하루 넘게 다르면 이름 쪽.
DateTime effectiveTime(LoosePhoto p) =>
    p.nameDate != null && p.nameDate!.difference(p.takenAt).abs() > const Duration(days: 1)
        ? p.nameDate!
        : p.takenAt;

/// 확인 화면에서 묶음을 처음부터 켜 둘지.
/// 여행 기간 안이거나 여행 앞뒤 이틀 안에 찍은 묶음은 켠다(동영상·위치 없는 사진이 빠지지 않게).
/// 다만 내려받거나 받은 사진(카메라 폴더 밖)이 여행 앞뒤 날에만 걸치면 꺼 둔다.
/// 그날 내려받은 전단지 같은 그림이 여행 폴더로 들어가지 않게.
/// [outside]: 여행 첫·마지막 위치 사진의 시각 밖(여행 첫날·마지막 날이어도).
bool looseOnByDefault(BatchReason reason, SuggestReason? detail,
    {required bool received, required bool hasOptions, bool outside = false}) {
  if (reason != BatchReason.matched || !hasOptions) return false;
  if (received && (detail == SuggestReason.edgeOfVisit || outside)) return false;
  return true;
}

/// 묶음을 어떻게 맞췄는가.
enum BatchReason {
  /// 묶음 사진 절반 넘게가 같은 여행·도시로 맞춰졌다.
  matched,

  /// 여행이 끝난 뒤 며칠 안에 함께 받은 사진(친구가 여행 사진을 보내 준 경우 등). 처음에는 빼 둔다.
  receivedAfter,

  /// 어느 여행인지 모른다. 지도에서 장소를 골라야 한다.
  none,

  /// 서로 다른 나라 두 여행 사이에 똑같이 가깝다. 어느 쪽인지 사용자가 고른다.
  between,
}

/// 묶음으로 나눌 위치 없는 사진 하나.
class LooseItem {
  const LooseItem({required this.id, required this.when, this.received = false, this.suggestion, this.ambiguous = false});
  final String id;
  final DateTime when;
  final bool received;
  final Suggestion? suggestion;

  /// 두 나라 여행 사이에 똑같이 가까워 추천하지 않은 사진.
  final bool ambiguous;
}

/// 함께 받거나 연달아 찍은 위치 없는 사진 묶음.
class LooseBatch {
  LooseBatch(this.items);
  final List<LooseItem> items;
  BatchReason reason = BatchReason.none;
  Visit? visit;
  String? city;

  /// matched 일 때 가장 확실한 이유.
  SuggestReason? detail;

  /// matched 일 때, 고른 추천이 여행 첫·마지막 위치 사진의 시각 밖인가.
  bool outside = false;
  bool usedName = false;

  DateTime get start => items.first.when;
  DateTime get end => items.last.when;
  List<String> get ids => [for (final x in items) x.id];
  bool get received => items.any((x) => x.received);
}

/// 위치 없는 사진을 시간 순으로 [gap] 넘게 벌어지는 곳에서 끊어 묶고, 묶음마다 여행을 하나 고른다.
///
/// 1. 묶음 사진 절반 넘게가 같은 여행·도시로 맞춰졌으면 그곳(matched).
/// 2. 아니면, 받은 사진이 든 묶음이 여행이 끝나고 [after] 안이고 그사이 다른 여행이 없으면 그 여행(receivedAfter).
/// 3. 그래도 없으면 모름(none).
List<LooseBatch> groupLooseBatches(
  List<LooseItem> items,
  List<Visit> visits, {
  Duration gap = const Duration(minutes: 10),
  Duration after = const Duration(days: 14),
}) {
  final sorted = [...items]..sort((a, b) => a.when.compareTo(b.when));
  final out = <LooseBatch>[];
  for (final x in sorted) {
    if (out.isEmpty || x.when.difference(out.last.end) > gap) {
      out.add(LooseBatch([x]));
    } else {
      out.last.items.add(x);
    }
  }
  for (final b in out) {
    // 1. 다수결
    final count = <String, int>{};
    final best = <String, Suggestion>{};
    for (final x in b.items) {
      final s = x.suggestion;
      if (s == null) continue;
      final k = '${visits.indexOf(s.visit)}|${s.city ?? ''}';
      count[k] = (count[k] ?? 0) + 1;
      final old = best[k];
      if (old == null || s.reason.index < old.reason.index) best[k] = s;
    }
    String? top;
    for (final k in count.keys) {
      if (top == null ||
          count[k]! > count[top]! ||
          (count[k] == count[top] && best[k]!.reason.index < best[top]!.reason.index)) {
        top = k;
      }
    }
    if (top != null && count[top]! * 2 > b.items.length) {
      final s = best[top]!;
      b
        ..reason = BatchReason.matched
        ..visit = s.visit
        ..city = s.city
        ..detail = s.reason
        ..outside = s.outsideSpan
        ..usedName = b.items.any((x) => x.suggestion?.usedFileNameDate ?? false);
      continue;
    }
    // 두 나라 여행 사이라 추천하지 않은 사진이 절반 넘으면 사용자에게 묻는다.
    if (b.items.where((x) => x.ambiguous).length * 2 > b.items.length) {
      b.reason = BatchReason.between;
      continue;
    }
    // 2. 여행 뒤에 받은 사진
    if (!b.received) continue;
    Visit? last;
    for (final v in visits) {
      if (v.end.isAfter(b.start)) continue;
      if (last == null || v.end.isAfter(last.end)) last = v;
    }
    if (last == null || b.start.difference(last.end) > after) continue;
    // 그 여행과 묶음 사이(또는 묶음 동안)에 시작한 다른 여행이 있으면 어느 쪽인지 모른다.
    final l = last;
    final between = visits.any((v) => !identical(v, l) && v.start.isAfter(l.end) && !v.start.isAfter(b.end));
    if (between) continue;
    b
      ..reason = BatchReason.receivedAfter
      ..visit = l;
  }
  return out;
}
