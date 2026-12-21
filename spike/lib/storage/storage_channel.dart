import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

/// 안드로이드 쪽에 넘기는 키. 동영상은 앞에 "v"를 붙여 동영상 목록에서 찾게 한다.
String mediaKey(AssetEntity a) => a.type == AssetType.video ? 'v${a.id}' : a.id;

/// native/android/MainActivity.kt 의 안드로이드 저장소 기능.
class AndroidStorage {
  static const _ch = MethodChannel('pinpiece/storage');

  /// 마지막 시스템 확인 창 결과("code=… ms=… n=…"). 창이 안 뜨고 바로 돌아왔는지 보는 데 쓴다.
  static Future<String> lastConsent() async {
    try {
      return await _ch.invokeMethod<String>('lastConsent') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// 시험용: 모든 사진·동영상의 이름·폴더·촬영/추가/수정 시각.
  static Future<List<Map<Object?, Object?>>> mediaDates() async =>
      (await _ch.invokeMethod<List<Object?>>('mediaDates') ?? const []).cast<Map<Object?, Object?>>();

  static Future<int> sdkInt() async => await _ch.invokeMethod<int>('sdkInt') ?? 0;

  /// 동영상 안의 위치·날짜 글자({location, date}). 읽지 못하면 null.
  static Future<Map<String, String?>?> videoMeta(String key) async {
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('videoMeta', {'id': key});
      return m == null ? null : {for (final e in m.entries) e.key as String: e.value as String?};
    } catch (_) {
      return null;
    }
  }

  /// 정리하는 동안 화면 켜 두기. 실패해도 정리는 계속한다.
  static Future<void> keepScreenOn(bool on) async {
    try {
      await _ch.invokeMethod<bool>('keepScreenOn', {'on': on});
    } catch (_) {}
  }

  /// Pictures/<앱>/... 에 복사. 새 파일 URI 를 돌려준다.
  static Future<String?> copyToAppFolder(String id, String relativePath) =>
      _ch.invokeMethod<String>('copyToAppFolder', {'id': id, 'relativePath': relativePath});

  /// 다른 앱 사진이면 시스템 확인 창이 뜬다. 거절하면 null.
  static Future<int?> moveInMediaStore(List<String> ids, String relativePath) =>
      _ch.invokeMethod<int>('moveInMediaStore', {'ids': ids, 'relativePath': relativePath});

  /// 시스템 폴더 선택 창. 고른 폴더의 트리 URI, 취소하면 null.
  static Future<String?> pickTree() => _ch.invokeMethod<String>('pickTree');

  /// 시스템 폴더 선택 창을 [rel] 폴더(예: 'SdCardBackUp')에서 연다. 고른 폴더의 트리 URI, 취소하면 null.
  static Future<String?> pickTreeAt(String rel) => _ch.invokeMethod<String>('pickTreeAt', {'rel': rel});

  /// 폴더째 이름 바꾸기(허락받은 폴더 안에서). 사진·동영상·다른 파일이 모두 함께 간다.
  /// 돌려주는 값: rel(새 경로), moved/left(같은 이름 폴더로 합칠 때 옮긴·남은 수).
  /// 오류 코드: need_tree(메시지 = 허락받을 폴더 경로), exists, gone, rename_failed.
  static Future<Map<String, Object?>> renameDir(String rel, String newName) async =>
      Map<String, Object?>.from(
          await _ch.invokeMethod<Map<Object?, Object?>>('renameDir', {'rel': rel, 'newName': newName}) ?? const {});

  /// 예전에 고른 폴더의 영구 권한이 아직 있는지.
  static Future<bool> hasTreePermission(String treeUri) async =>
      await _ch.invokeMethod<bool>('hasTreePermission', {'treeUri': treeUri}) ?? false;

  /// "미디어 관리" 권한(Android 12+). true면 이동·휴지통 때 확인 창이 뜨지 않는다.
  static Future<bool> canManageMedia() async => await _ch.invokeMethod<bool>('canManageMedia') ?? false;

  static Future<bool> openManageMediaSettings() async =>
      await _ch.invokeMethod<bool>('openManageMediaSettings') ?? false;

  static Future<String?> copyToTree(String id, String treeUri, List<String> segments) =>
      _ch.invokeMethod<String>('copyToTree', {'id': id, 'treeUri': treeUri, 'segments': segments});

  /// 고른 폴더 안 방문 폴더에 텍스트 파일(여행기록.txt)을 쓴다.
  static Future<String?> writeTextToTree(String treeUri, List<String> segments, String name, String text) =>
      _ch.invokeMethod<String>('writeTextToTree', {'treeUri': treeUri, 'segments': segments, 'name': name, 'text': text});

  /// 원본을 휴지통으로(복사 후 '이동' 처리용). 시스템 확인 창이 뜬다.
  /// 여러 묶음을 각자 새 경로로 옮긴다(키: 새 RELATIVE_PATH). 시스템 확인 창은 한 번. 거절하면 null.
  static Future<int?> moveGroups(Map<String, List<String>> groups) =>
      _ch.invokeMethod<int>('moveGroups', {'groups': groups});

  /// 폴더(RELATIVE_PATH) 안 사진·동영상 id(동영상은 'v'+id). 크기 정보가 비어 있는 파일까지 MediaStore 에서 바로 찾는다.
  static Future<List<String>> listFolder(String relativePath) async =>
      (await _ch.invokeListMethod<String>('listFolder', {'relativePath': relativePath})) ?? const <String>[];

  static Future<int?> trash(List<String> ids) =>
      _ch.invokeMethod<int>('trash', {'ids': ids});
}
