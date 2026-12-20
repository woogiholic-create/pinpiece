import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

import '../store/organize_journal.dart';
import 'consent_moves.dart';
import 'copy_result.dart';
import 'move_chunks.dart';
import 'storage_channel.dart';

/// 플랫폼별 정리 동작을 한곳에 모은다. 1주차 확인용이라 오류는 그대로 올린다.
class Organizer {
  Organizer({this.appFolder = '여행사진', this.onPicked, this.onJournal});

  /// 정리 한 번이 끝나면 기록을 넘긴다(설정 > 정리 되돌리기에서 쓴다).
  Future<void> Function(OrganizeJournal journal)? onJournal;

  JournalRecorder? _recorder;

  /// 정리 시작. 이 뒤의 이동·복사는 [endJournal]까지 한 기록으로 모인다. 그동안 화면을 켜 둔다.
  void beginJournal() {
    _recorder = JournalRecorder();
    if (Platform.isAndroid) AndroidStorage.keepScreenOn(true);
  }

  /// 정리 끝. 되돌릴 수 있는 항목이 있으면 기록을 저장한다.
  Future<OrganizeJournal?> endJournal() async {
    final r = _recorder;
    _recorder = null;
    if (Platform.isAndroid) await AndroidStorage.keepScreenOn(false);
    if (r == null || r.isEmpty) return null;
    final j = r.finish(DateTime.now());
    await onJournal?.call(j);
    return j;
  }

  /// 맨 위 폴더 이름. 폴더 이름 언어를 바꾸면 따라 바뀐다.
  String appFolder;

  /// 문제 찾기용 기록(확인 창 결과 등). 사진 위치는 남기지 않는다.
  void Function(String)? log;

  /// 폴더를 새로 고르면 불린다. 앱 DB에 저장해 두었다가 다음 실행 때 [restorePicked]로 되살린다.
  final Future<void> Function(String picked)? onPicked;

  /// 저장해 둔 폴더를 되살린다. 안드로이드는 영구 권한이 아직 있을 때만 쓴다.
  Future<bool> restorePicked(String? picked) async {
    if (picked == null) return false;
    if (Platform.isAndroid) {
      if (!await AndroidStorage.hasTreePermission(picked)) return false;
      _pickedTree = picked;
    } else {
      if (!await Directory(picked).exists()) return false;
      _pickedDir = picked;
    }
    return true;
  }

  /// 다음 정리 때 폴더를 다시 고르게 한다("저장 폴더 바꾸기").
  void forgetPicked() {
    _pickedTree = null;
    _pickedDir = null;
  }

  bool get hasPicked => _pickedTree != null || _pickedDir != null;

  /// 고른 폴더(안드로이드 SAF 트리)의 갤러리 경로(예: 'Pictures/내여행/'). 내장 저장소가 아니면 null.
  String? get pickedRel => treeRel(_pickedTree);

  Future<String?> _tree() async {
    if (_pickedTree != null) return _pickedTree;
    final t = await AndroidStorage.pickTree();
    if (t != null) {
      _pickedTree = t;
      await onPicked?.call(t);
    }
    return t;
  }

  Future<String?> _dir() async {
    if (_pickedDir != null) return _pickedDir;
    final d = await FilePicker.getDirectoryPath();
    if (d != null) {
      _pickedDir = d;
      await onPicked?.call(d);
    }
    return d;
  }

  /// iOS 에서 이번 실행 중 만든 폴더·앨범. 확인용이라 기존 앨범 재사용은 아직 안 함.
  final Map<String, AssetPathEntity> _iosPaths = {};

  /// 앱 폴더로 복사. 안드로이드는 실제 파일 복사, iOS 는 앨범에 넣기(복제 없음).
  Future<String> copyToAppFolder(AssetEntity a, List<String> segments) async {
    if (Platform.isAndroid) {
      final rel = 'Pictures/$appFolder/${segments.join('/')}/';
      return _copyTo(a, rel);
    }
    final album = await _iosAlbum(segments);
    await PhotoManager.editor.copyAssetToPath(asset: a, pathEntity: album);
    return 'album:${segments.join('/')}';
  }

  /// 앱 폴더로 이동. 안드로이드는 경로 변경(시스템 확인 창), iOS 는 앨범 정리와 같다.
  Future<String> moveToAppFolder(List<AssetEntity> assets, List<String> segments) async {
    if (Platform.isAndroid) {
      final rel = 'Pictures/$appFolder/${segments.join('/')}/';
      return _move(assets, rel);
    }
    for (final a in assets) {
      await copyToAppFolder(a, segments);
    }
    return 'album ${assets.length}';
  }

  String? _pickedTree;
  String? _pickedDir;

  /// 이미 있는 내 폴더(예: 'DCIM/나트랑/')로 복사(안드로이드만).
  Future<String> copyToRel(AssetEntity a, String rel) => _copyTo(a, rel.endsWith('/') ? rel : '$rel/');

  /// 같은 이름·크기 파일이 이미 있으면 새로 만들지 않는다(그 경우 되돌리기도 그 파일을 지우지 않는다).
  Future<String> _copyTo(AssetEntity a, String rel) async {
    final res = parseCopyResult(await AndroidStorage.copyToAppFolder(mediaKey(a), rel));
    if (!res.ok) return 'failed';
    _recorder?.copied(mediaKey(a), a.relativePath, rel, res.key, created: res.created);
    return res.uri!;
  }

  /// 이미 있는 내 폴더로 이동(안드로이드만, 시스템 확인 창).
  Future<String> moveToRel(List<AssetEntity> assets, String rel) async {
    return _move(assets, rel.endsWith('/') ? rel : '$rel/');
  }

  /// 확인 창을 거쳐 옮긴다. 창이 안 뜨고 바로 거절로 오면 나눠서 다시 묻는다.
  /// 끝까지 창이 안 뜨면 'declined-no-dialog'(미디어 관리 권한 안내용).
  Future<String> _move(List<AssetEntity> assets, String rel) async {
    final pairs = [for (final a in assets) (rel, mediaKey(a))];
    final (n, noDialog) = await moveWithConsent(chunkMoves(pairs, 400), AndroidStorage.moveGroups, log: log);
    if (n == null) return noDialog ? 'declined-no-dialog' : 'declined';
    // 일부만 옮겨졌을 수 있다. 되돌릴 때 지금 위치를 다시 확인하므로 모두 적어 둔다.
    _recorder?.moved([for (final a in assets) (mediaKey(a), a.relativePath)], rel);
    return 'moved $n';
  }

  /// 사용자가 고른 폴더로 복사.
  Future<String> copyToPickedFolder(List<AssetEntity> assets, List<String> segments) async {
    if (Platform.isAndroid) {
      final tree = await _tree();
      if (tree == null) return 'cancelled';
      var ok = 0;
      for (final a in assets) {
        if (await AndroidStorage.copyToTree(mediaKey(a), tree, segments) != null) ok++;
      }
      return 'copied $ok/${assets.length}';
    }
    // iOS: 파일 앱 폴더 선택. 보안 범위 접근이 유지되는지가 1주차 확인 항목.
    final dir = await _dir();
    if (dir == null) return 'cancelled';
    final target = Directory(p.joinAll([dir, ...segments]));
    await target.create(recursive: true);
    var ok = 0;
    for (final a in assets) {
      final f = await a.originFile;
      if (f == null) continue;
      final name = (await a.titleAsync).isNotEmpty ? await a.titleAsync : '${a.id}${a.type == AssetType.video ? '.mp4' : '.jpg'}';
      await f.copy(p.join(target.path, name));
      ok++;
    }
    return 'copied $ok/${assets.length}';
  }

  /// 고른 폴더 안 [segments] 폴더에 여행기록.txt 를 쓴다. 고른 폴더가 없으면 먼저 고르게 한다.
  /// 앱 폴더(안드로이드 Pictures, iOS 사진 앨범)에는 텍스트 파일을 둘 수 없다.
  Future<String> writeNoteToPickedFolder(List<String> segments, String text,
      {String fileName = '여행기록.txt'}) async {
    if (Platform.isAndroid) {
      final tree = await _tree();
      if (tree == null) return 'cancelled';
      final uri = await AndroidStorage.writeTextToTree(tree, segments, fileName, text);
      return uri ?? 'failed';
    }
    final dir = await _dir();
    if (dir == null) return 'cancelled';
    final target = Directory(p.joinAll([dir, ...segments]));
    await target.create(recursive: true);
    final f = File(p.join(target.path, fileName));
    await f.writeAsString(text, flush: true);
    return f.path;
  }

  Future<AssetPathEntity> _iosAlbum(List<String> segments) async {
    final key = segments.join('/');
    final cached = _iosPaths[key];
    if (cached != null) return cached;
    AssetPathEntity? parent = _iosPaths[appFolder] ??=
        (await PhotoManager.editor.darwin.createFolder(appFolder))!;
    for (var i = 0; i < segments.length - 1; i++) {
      final k = segments.sublist(0, i + 1).join('/');
      parent = _iosPaths[k] ??=
          (await PhotoManager.editor.darwin.createFolder(segments[i], parent: parent))!;
    }
    final album = (await PhotoManager.editor.darwin.createAlbum(segments.last, parent: parent))!;
    _iosPaths[key] = album;
    return album;
  }
}

/// SAF 트리 주소(…/tree/primary%3APictures%2F내여행)를 갤러리 경로('Pictures/내여행/')로 바꾼다.
String? treeRel(String? tree) {
  if (tree == null) return null;
  final i = tree.indexOf('/tree/');
  if (i < 0) return null;
  var id = tree.substring(i + 6);
  final j = id.indexOf('/');
  if (j >= 0) id = id.substring(0, j);
  id = Uri.decodeComponent(id);
  if (!id.startsWith('primary:')) return null;
  final rest = id.substring(8).replaceAll(RegExp(r'^/+|/+$'), '');
  return rest.isEmpty ? null : '$rest/';
}
