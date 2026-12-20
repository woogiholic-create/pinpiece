import 'dart:convert';
import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import '../plan/plan_page.dart' show PlanAction;
import '../storage/folder_rules.dart';
import '../storage/organizer.dart';
import '../store/app_store.dart';
import '../storage/media_filter.dart';

/// 여행 모드: 정해 둔 기간에 찍은 사진을 한 폴더에 모은다.
/// 앱을 열 때(그리고 앱으로 돌아올 때)마다 새로 찍은 사진만 모은다.
class TripPlan {
  const TripPlan({
    required this.name,
    required this.start,
    required this.end,
    this.action = PlanAction.copyToApp,
    this.enabled = true,
  });

  final String name;
  final DateTime start; // 첫날(날짜만)
  final DateTime end; // 마지막 날(날짜만)
  final PlanAction action;
  final bool enabled;

  DateTime get from => DateTime(start.year, start.month, start.day);
  DateTime get to => DateTime(end.year, end.month, end.day, 23, 59, 59, 999);

  /// [now] 가 여행 기간 안이거나 지난 뒤인지(모을 사진이 있을 수 있는지).
  bool started(DateTime now) => !now.isBefore(from);
  bool over(DateTime now) => now.isAfter(to);

  String get folder => sanitize(name);

  TripPlan copyWith({String? name, DateTime? start, DateTime? end, PlanAction? action, bool? enabled}) => TripPlan(
        name: name ?? this.name,
        start: start ?? this.start,
        end: end ?? this.end,
        action: action ?? this.action,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'start': start.toIso8601String(),
        'end': end.toIso8601String(),
        'action': action.name,
        'enabled': enabled,
      };

  static TripPlan? fromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return TripPlan(
        name: j['name'] as String,
        start: DateTime.parse(j['start'] as String),
        end: DateTime.parse(j['end'] as String),
        action: PlanAction.values.firstWhere((a) => a.name == j['action'], orElse: () => PlanAction.copyToApp),
        enabled: j['enabled'] as bool? ?? true,
      );
    } catch (_) {
      return null;
    }
  }

  /// 기본 이름: "여행 26.12" 처럼 첫날의 연·월.
  static String defaultName(DateTime start, String word) =>
      '$word ${visitLabel(start, start)}';
}

/// 여행 모드 설정과 이미 모은 사진을 앱 DB 설정에 저장한다.
class TripStore {
  TripStore(this.store);
  final AppStore store;

  Future<TripPlan?> load() async => TripPlan.fromJson(await store.setting('trip'));

  Future<void> save(TripPlan? t) async {
    await store.setSetting('trip', t == null ? '' : jsonEncode(t.toJson()));
    if (t == null) await store.setSetting('trip_done', '[]');
  }

  Future<Set<String>> done() async {
    final raw = await store.setting('trip_done');
    if (raw == null || raw.isEmpty) return {};
    return {...(jsonDecode(raw) as List).cast<String>()};
  }

  Future<void> addDone(Iterable<String> ids) async {
    final d = await done();
    d.addAll(ids);
    await store.setSetting('trip_done', jsonEncode(d.toList()));
  }
}

class TripResult {
  const TripResult(this.collected, {this.needsFolder = false, this.detail = ''});
  final int collected;

  /// 고른 폴더로 모으도록 했는데 아직 폴더를 고르지 않았다.
  final bool needsFolder;
  final String detail;
}

/// 여행 기간에 찍은 사진 중 아직 모으지 않은 것을 모은다.
/// [interactive] 가 false 면(앱을 열 때 저절로) 폴더 고르는 창을 띄우지 않는다.
Future<TripResult> collectTrip(TripPlan t, TripStore ts, Organizer organizer,
    {DateTime? now, bool interactive = false}) async {
  final n = now ?? DateTime.now();
  if (!t.enabled || !t.started(n)) return const TripResult(0);
  if (t.action == PlanAction.copyToPicked && !organizer.hasPicked && !interactive) {
    return const TripResult(0, needsFolder: true);
  }
  final ps = await PhotoManager.getPermissionState(
    requestOption: const PermissionRequestOption(androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: false)),
  );
  if (!ps.hasAccess) return const TripResult(0);
  final to = n.isBefore(t.to) ? n : t.to;
  final paths = await PhotoManager.getAssetPathList(
    type: RequestType.image,
    onlyAll: true,
    filterOption: allMediaFilter(created: DateTimeCond(min: t.from, max: to)),
  );
  if (paths.isEmpty) return const TripResult(0);
  final done = await ts.done();
  final total = await paths.first.assetCountAsync;
  final picked = <AssetEntity>[];
  const size = 200;
  for (var page = 0; page * size < total; page++) {
    for (final a in await paths.first.getAssetListPaged(page: page, size: size)) {
      if (done.contains(a.id)) continue;
      // 이미 여행 폴더 안에 있는 사진(우리가 복사해 둔 것)은 다시 모으지 않는다.
      if (Platform.isAndroid && (a.relativePath ?? '').contains('/${t.folder}/')) continue;
      // 카메라로 찍은 사진만. 캡처, 메신저로 받은 사진, 내려받거나 복사한 사진은 뺀다.
      if (!isCameraPhoto(relativePath: a.relativePath, title: await a.titleAsync, isIos: Platform.isIOS, iosSubtype: a.subtype)) {
        continue;
      }
      picked.add(a);
    }
  }
  if (picked.isEmpty) return const TripResult(0);
  String detail;
  organizer.beginJournal();
  try {
    detail = await _collect(t, organizer, picked);
  } finally {
    await organizer.endJournal();
  }
  if (detail == 'declined') return TripResult(0, detail: detail);
  if (detail == 'cancelled') return TripResult(0, needsFolder: true, detail: detail);
  await ts.addDone(picked.map((a) => a.id));
  return TripResult(picked.length, detail: detail);
}

Future<String> _collect(TripPlan t, Organizer organizer, List<AssetEntity> picked) async {
  String detail;
  switch (t.action) {
    case PlanAction.copyToApp:
      {
        var ok = 0;
        for (final a in picked) {
          if (await organizer.copyToAppFolder(a, [t.folder]) != 'failed') ok++;
        }
        detail = 'copied $ok';
      }
    case PlanAction.moveToApp:
      detail = await organizer.moveToAppFolder(picked, [t.folder]);
    case PlanAction.copyToPicked:
      detail = await organizer.copyToPickedFolder(picked, [t.folder]);
  }
  return detail;
}

/// 이 기기 카메라로 찍은 사진인지.
/// - 안드로이드: DCIM 아래(카메라 폴더)만. DCIM/Screenshots 같은 캡처 폴더와 Pictures/KakaoTalk, Download 등은 뺀다.
/// - 파일 이름이 캡처(Screenshot, 스크린샷)면 뺀다.
/// - 아이폰: 앨범 경로가 없어 캡처(사진 종류 표시)만 뺀다.
bool isCameraPhoto({String? relativePath, String? title, bool isIos = false, int iosSubtype = 0}) {
  final name = (title ?? '').toLowerCase();
  if (name.contains('screenshot') || name.contains('스크린샷') || name.contains('screen_') || name.startsWith('capture')) {
    return false;
  }
  if (isIos) return iosSubtype & 4 == 0; // PHAssetMediaSubtype.photoScreenshot
  final rel = (relativePath ?? '').toLowerCase();
  if (!rel.startsWith('dcim/')) return false;
  const notCamera = ['screenshot', 'screen record', 'screenrecord', 'capture', 'kakaotalk', 'download', 'edited'];
  return !notCamera.any(rel.contains);
}
