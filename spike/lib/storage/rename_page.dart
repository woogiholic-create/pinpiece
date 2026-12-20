import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../geo/city_db.dart';
import '../l10n/gen/app_localizations.dart';
import '../store/app_store.dart';
import '../ui/palette.dart';
import '../view/asset_thumb.dart';
import 'consent_moves.dart';
import 'folder_name_reader.dart';
import 'folder_rename.dart';
import 'folder_rules.dart';
import 'media_access.dart';
import 'move_chunks.dart';
import 'short_names.dart';
import 'storage_channel.dart';
import '../store/organize_journal.dart';
import 'media_filter.dart';

/// 갤러리에 이미 있는 폴더 하나.
class _Folder {
  _Folder(this.path, this.rel, this.count, this.cover, {this.photoDate});
  final AssetPathEntity path;
  final String rel; // 'Pictures/여행사진/26.12_스위스/'
  final int count; // 사진과 동영상
  final AssetEntity cover;

  /// 폴더 사진·동영상의 찍은 날(가장 이른~늦은)로 만든 날짜. 이름에 년·월이 없을 때 쓴다.
  final String? photoDate;
  String get name => folderLeaf(rel);
  bool get app => isAppFolder(rel);

  /// 폴더 이름을 읽어 지금 양식으로 고친 이름(못 읽으면 null). 이름으로 "추측"한 것.
  String? readName;
  bool sure = false; // 이름에서 나라나 도시를 알아봤다

  /// 폴더 사진의 GPS 로 만든 이름(위치 있는 사진이 없으면 null). 사진 위치로 "확정"한 것.
  String? gpsName;
  List<FolderShot> shots = const []; // GPS 이름을 만든 사진들(줄인 이름을 고르면 다시 만든다)
  bool checking = false;
  bool edited = false; // 사용자가 직접 고쳤다

  /// 화면에 보이는 새 이름: 직접 고친 이름 > GPS 로 확정한 이름 > 폴더 이름으로 추측한 이름.
  String? quick;
  bool quickOn = false;
  bool get quickChanges => quick != null && quick != name;
  bool get byGps => !edited && gpsName != null && quick == gpsName;
}

/// 이미 정리한 폴더의 이름만 바꾸는 화면. 사진은 그대로 두고 맨 끝 폴더 이름만 바뀐다.
/// 새 이름은 지금 폴더 구성(조각 순서·이름 언어)으로 만든다. 폴더 사진에 GPS 가 있으면 그 위치로 이름을 확정하고,
/// 없으면 지금 폴더 이름을 읽어 추측한다. 눌러서 직접 고칠 수도 있다.
/// 사용자가 고른 폴더만 다룬다.
/// 안드로이드만: 사진 경로(RELATIVE_PATH)를 새 폴더로 바꾼다. 시스템 확인 창은 한 번.
class RenameFoldersPage extends StatefulWidget {
  const RenameFoldersPage({super.key, required this.pattern, required this.lang, required this.folders, this.onLog, this.onRenamed, this.store});
  final FolderPattern pattern;
  final String lang;

  /// 사용자가 직접 고른 폴더(앨범 id). 이 폴더만 보여 주고 이름을 바꾼다(자동으로 찾지 않는다).
  final Set<String> folders;

  /// 앱 기록(설정 > 개발자 메뉴)에 남길 줄. 실제 폰에서 안 될 때 원인을 보려고. 사진 위치는 넣지 않는다.
  final void Function(String line)? onLog;

  /// 폴더 이름을 바꾼 뒤 불린다(예전 경로, 새 경로). 앱이 읽는 "내 폴더" 목록을 새 경로로 맞추는 데 쓴다.
  final void Function(String oldRel, String newRel)? onRenamed;

  /// 줄인 이름 고른 것을 저장하는 데 쓴다.
  final AppStore? store;

  @override
  State<RenameFoldersPage> createState() => _RenameFoldersPageState();
}

class _RenameFoldersPageState extends State<RenameFoldersPage> {
  List<_Folder>? _folders;
  bool _busy = false;
  CityDb? _db;

  /// 시스템 확인 요청 한 번에 보내는 사진 수.
  static const _chunk = 400;

  bool _quickReady = false;
  bool _gpsDone = false; // 사진 위치 확인이 끝났다(끝나야 바꾸기 버튼이 켜진다)

  /// 폴더마다 GPS 를 확인할 사진 수(처음·끝 포함, 고르게).
  static const _gpsSample = 40;
  bool _limited = false; // 사진 접근이 '일부만 허용'이면 일부 폴더만 보인다

  void _log(String s) => widget.onLog?.call('rename: $s');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Platform.isAndroid) {
      setState(() => _folders = const []);
      return;
    }
    final perm = await PhotoManager.requestPermissionExtend(
      requestOption: const PermissionRequestOption(
        androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: true),
      ),
    );
    _limited = perm == PermissionState.limited;
    _log('photo permission ${perm.name}');
    if (!perm.hasAccess) {
      if (mounted) setState(() => _folders = const []);
      return;
    }
    final type = await mediaTypeAllowed(ask: true);
    // 동영상도 함께 옮겨야 예전 폴더가 갤러리에 남지 않는다. 찍은 날 최신순으로 받아 처음·끝으로 기간을 안다.
    final paths = await PhotoManager.getAssetPathList(
      type: type,
      hasAll: false,
      filterOption: allMediaFilter(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]),
    );
    final list = <_Folder>[];
    for (final p in paths) {
      if (!widget.folders.contains(p.id)) continue;
      final n = await p.assetCountAsync;
      if (n == 0) continue;
      final first = await p.getAssetListRange(start: 0, end: 1);
      if (first.isEmpty) continue;
      final rel = first.first.relativePath;
      if (rel == null || rel.isEmpty) continue;
      final last = n > 1 ? await p.getAssetListRange(start: n - 1, end: n) : first;
      final newest = first.first.createDateTime;
      final oldest = last.isEmpty ? newest : last.first.createDateTime;
      final date = newest.year < 1990
          ? null
          : visitLabel(oldest.isBefore(newest) ? oldest : newest, oldest.isBefore(newest) ? newest : oldest);
      list.add(_Folder(p, rel.endsWith('/') ? rel : '$rel/', n, first.first, photoDate: date));
    }
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _folders = list;
      _quickReady = false;
      _gpsDone = false;
    });
    await _readNames(list);
    await _checkGps(list);
  }

  /// 이름만 바꾸기: 폴더 이름을 읽어 지금 양식으로 고친다. 사진은 열지 않는다.
  /// PinPiece 폴더와, 다른 폴더 중 날짜와 나라를 모두 읽은 폴더는 처음부터 골라 둔다.
  Future<void> _readNames(List<_Folder> list) async {
    final db = _db ??= await CityDb.open();
    final reader = await FolderNameReader.load(db, widget.lang, list.map((f) => f.name));
    for (final f in list) {
      final r = reader.read(widget.pattern, f.name, photoDate: f.photoDate);
      f.readName = r?.name;
      f.sure = r?.sure ?? false;
      f.quick = f.readName;
      _pick(f);
    }
    final cand = list.where((f) => f.quickChanges).length;
    final on = list.where((f) => f.quickOn).length;
    final unread = list.where((f) => f.quick == null).length;
    _log('folders ${list.length}, can change $cand, picked $on, unread $unread');
    if (mounted) setState(() => _quickReady = true);
  }

  /// 사용자가 고른 폴더라서, 새 이름이 지금 이름과 다르면 처음부터 체크해 둔다.
  void _pick(_Folder f) => f.quickOn = f.quickChanges;

  /// 폴더 사진의 GPS 를 확인해 이름을 확정한다. 위치 있는 사진이 없으면 폴더 이름으로 추측한 이름을 그대로 쓴다.
  /// 사진 위치는 기기 안에서만 읽는다.
  Future<void> _checkGps(List<_Folder> list) async {
    final db = _db ??= await CityDb.open();
    var gps = 0;
    for (final f in list) {
      if (!mounted) return;
      setState(() => f.checking = true);
      final shots = <FolderShot>[];
      final n = f.count;
      final want = math.min(n, _gpsSample);
      final idx = <int>{for (var k = 0; k < want; k++) want <= 1 ? 0 : (k * (n - 1) / (want - 1)).round()};
      // 작은 폴더는 한 번에 받고, 큰 폴더는 고른 자리만 하나씩 받는다.
      final whole = n <= 200 ? await f.path.getAssetListRange(start: 0, end: n) : null;
      for (final i in idx) {
        final AssetEntity a;
        if (whole != null) {
          if (i >= whole.length) continue;
          a = whole[i];
        } else {
          final one = await f.path.getAssetListRange(start: i, end: i + 1);
          if (one.isEmpty) continue;
          a = one.first;
        }
        final ll = await a.latlngAsync();
        final lat = ll?.latitude ?? 0;
        final lon = ll?.longitude ?? 0;
        final pl = (lat != 0 || lon != 0) ? await db.nearest(lat, lon, lang: widget.lang) : null;
        shots.add(pl == null
            ? FolderShot(a.createDateTime)
            : FolderShot(a.createDateTime, cc: pl.countryCode, country: pl.countryName, city: pl.cityName));
      }
      f.shots = shots;
      f.gpsName = suggestFolderName(widget.pattern, shots);
      if (f.gpsName != null) gps++;
      if (!f.edited && f.gpsName != null) f.quick = f.gpsName;
      f.checking = false;
      _pick(f);
      if (mounted) setState(() {});
    }
    _log('gps checked: by gps $gps, picked ${list.where((f) => f.quickOn).length}');
    if (mounted) setState(() => _gpsDone = true);
  }

  List<_Folder> get _selected => [for (final f in _folders ?? const <_Folder>[]) if (f.quickOn && f.quickChanges) f];

  String _to(_Folder f) => f.quick!;

  bool _merges(_Folder f) {
    final to = renamedPath(f.rel, _to(f));
    return (_folders ?? const <_Folder>[]).any((o) => !identical(o, f) && o.rel == to);
  }

  /// 이름만 바꾸기: 목록의 새 이름을 직접 고치거나, 이름을 읽지 못한 폴더에 새 이름을 쓴다.
  Future<void> _editQuick(_Folder f, AppLocalizations l) async {
    final ctrl = TextEditingController(text: f.quick ?? f.name);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameEditTitle),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.name, style: TextStyle(color: Pin.sub, fontSize: 13)),
          const SizedBox(height: 10),
          TextField(controller: ctrl, autofocus: true),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(l.renameCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: Text(l.renameSave)),
        ],
      ),
    );
    if (v == null) return;
    final t = sanitize(v);
    if (t.isEmpty) return;
    setState(() {
      f.quick = t;
      f.edited = true;
      f.quickOn = f.quickChanges;
    });
  }

  /// 바꾸기 전에 바뀔 이름을 한 번 더 보여 준다. 줄의 연필을 누르면 이름을 직접 고칠 수 있다.
  Future<bool> _confirm(AppLocalizations l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, redraw) {
        final sel = _selected;
        return AlertDialog(
          title: Text(l.renameConfirmTitle),
          content: SizedBox(
            width: 440,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.renameConfirmHint, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
              const SizedBox(height: 12),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final f in sel)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Material(
                        color: Pin.card,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12), side: BorderSide(color: Pin.glassLine)),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 2, 6),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(f.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: Pin.sub, fontSize: 12.5, decoration: TextDecoration.lineThrough)),
                                Text('→ ${_to(f)}',
                                    style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 14.5)),
                                if (_merges(f))
                                  Text(l.renameMerge, style: TextStyle(color: Pin.sub, fontSize: 12)),
                              ]),
                            ),
                            IconButton(
                              key: ValueKey('confirm-edit-${f.name}'),
                              tooltip: l.renameEditTitle,
                              onPressed: () async {
                                await _editQuick(f, l);
                                redraw(() {});
                              },
                              icon: Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.renameCancel)),
            FilledButton(
              key: const ValueKey('rename-confirm'),
              onPressed: sel.isEmpty ? null : () => Navigator.pop(c, true),
              child: Text(l.renameConfirmOk),
            ),
          ],
        );
      }),
    );
    return ok == true;
  }

  /// DCIM·Pictures 아래 폴더는 폴더 접근을 허락받지 못해도 사진을 하나씩 옮기는 방법으로 바꿀 수 있다.
  static bool _inMediaDirs(String rel) => rel.startsWith('DCIM/') || rel.startsWith('Pictures/');

  /// 폴더 접근을 묻기 전 설명. [at] 은 허락받을 폴더('SdCardBackUp'), [self] 는 바꿀 폴더 자신을 고르는 경우.
  Future<bool> _askTree(AppLocalizations l, String at, bool self) async {
    final shown = at.replaceAll('/', ' › ');
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameTreeTitle),
        content: Text(self ? l.renameTreeBodySelf(shown) : l.renameTreeBody(shown),
            style: const TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.renameCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.renameTreeOpen)),
        ],
      ),
    );
    return go == true;
  }

  /// 폴더째 이름 바꾸기. (바꿨는지, 못 바꾼 이유, 사진을 하나씩 옮기는 방법으로 다시 해 볼지)
  Future<(bool, String?, bool)> _renameBySaf(_Folder f, AppLocalizations l, Set<String> refused,
      [JournalRecorder? rec]) async {
    final rel = f.rel.replaceAll(RegExp(r'/+$'), '');
    final inMedia = _inMediaDirs(f.rel);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final r = await AndroidStorage.renameDir(rel, sanitize(_to(f)));
        final newRel = '${r['rel'] ?? renamedPath(f.rel, _to(f))}';
        final left = (r['left'] as int?) ?? 0;
        // 미디어 목록이 새 경로로 바뀌었는지 확인(사진·동영상 수). 옛 경로가 비기까지 잠깐 기다린다.
        var old = await _storeKeys(f.rel);
        for (var i = 0; i < 10 && old.isNotEmpty && left == 0; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          old = await _storeKeys(f.rel);
        }
        final now = await _storeKeys(newRel);
        _log('folder ${f.name}: renamed whole folder, now ${now.length} (videos ${now.where((k) => k.startsWith('v')).length}), '
            'old left ${old.length}, merge moved ${r['moved']} left $left');
        if (left > 0) return (false, l.renameWhyLeftN(left), false);
        rec?.renamed(f.rel, newRel); // 정리 되돌리기에서 옛 이름으로 돌릴 수 있게
        return (true, null, false);
      } on PlatformException catch (e) {
        _log('folder ${f.name}: whole-folder rename ${e.code}');
        switch (e.code) {
          case 'need_tree':
            if (attempt > 0) return (false, l.renameWhyWrongTree, inMedia);
            final at = (e.message ?? '').isEmpty ? folderParent(f.rel).replaceAll(RegExp(r'/+$'), '') : e.message!;
            if (refused.contains(at)) return (false, l.renameWhyAccess, inMedia);
            if (!mounted || !await _askTree(l, at, at == rel)) {
              refused.add(at);
              return (false, l.renameWhyAccess, inMedia);
            }
            final tree = await AndroidStorage.pickTreeAt(at);
            _log('folder access ${tree == null ? 'not given' : 'given'}');
            if (tree == null) {
              refused.add(at);
              return (false, l.renameWhyAccess, inMedia);
            }
          case 'exists':
            return (false, l.renameWhyExists, false);
          case 'gone':
            return (false, l.renameWhyGone, false);
          default:
            return (false, l.renameWhyOther, inMedia);
        }
      } on MissingPluginException {
        return (false, l.renameWhyOther, inMedia);
      }
    }
    return (false, l.renameWhyWrongTree, inMedia);
  }

  Future<void> _apply(AppLocalizations l) async {
    if (_selected.isEmpty) return;
    // 나라·도시 이름이 너무 길면 줄인 이름을 쓸지 먼저 고르게 하고, 고른 대로 새 이름을 다시 만든다.
    final names = <String>{
      for (final f in _selected)
        for (final s in f.shots) ...[s.country, s.city],
    };
    if (await askShortNames(context, widget.store, names)) {
      for (final f in _folders ?? const <_Folder>[]) {
        if (f.shots.isEmpty) continue;
        final was = f.gpsName;
        f.gpsName = suggestFolderName(widget.pattern, f.shots);
        if (!f.edited && f.gpsName != null && (f.quick == was || f.quick == null)) f.quick = f.gpsName;
      }
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    // 바뀔 이름을 보여 주고 확인을 받는다(여기서 이름을 직접 고칠 수도 있다).
    if (!await _confirm(l)) return;
    final sel = _selected;
    if (sel.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final fails = <String>[];
    final notes = <String>[];
    var ok = 0;
    final rec = JournalRecorder();
    try {
      // 1) 폴더째 이름 바꾸기: 폴더 안 사진·동영상이 모두 함께 간다. DCIM·Pictures 밖 폴더도 된다.
      final refused = <String>{};
      final byStore = <_Folder>[];
      final why = <_Folder, String>{};
      for (final f in sel) {
        final (done, reason, retry) = await _renameBySaf(f, l, refused, rec);
        if (done) {
          ok++;
          widget.onRenamed?.call(f.rel, renamedPath(f.rel, _to(f)));
        } else if (retry) {
          byStore.add(f);
          why[f] = reason ?? l.renameWhyOther;
        } else {
          fails.add(l.renameWhyLine(f.name, reason ?? l.renameWhyOther));
        }
      }
      // 2) 폴더 접근을 못 받은 DCIM·Pictures 폴더: 사진·동영상을 하나씩 새 폴더로 옮긴다(시스템 확인 창 한 번).
      if (byStore.isNotEmpty) {
        final (n, lines, note) = await _moveByStore(byStore, l, rec);
        if (n == null) return; // 확인 창이 안 떠서 도움말을 보여 줬다
        ok += n;
        if (n > 0) {
          for (final f in byStore) {
            widget.onRenamed?.call(f.rel, renamedPath(f.rel, _to(f)));
          }
        }
        fails.addAll(lines);
        if (note != null) notes.add(note);
      }
      _log('renamed $ok of ${sel.length}, not renamed ${fails.length}');
    } on PlatformException catch (e) {
      _log('failed ${e.code} ${e.message}');
      fails.add(l.renameFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
      final store = widget.store;
      if (store != null && !rec.isEmpty) await JournalStore(store).add(rec.finish(DateTime.now()));
    }
    if (!mounted) return;
    setState(() => _folders = null);
    await _load();
    if (!mounted) return;
    await _showResult(l, ok, fails, notes);
  }

  /// 사진·동영상을 하나씩 새 폴더(RELATIVE_PATH)로 옮겨 이름을 바꾼다. DCIM·Pictures 아래에서만 된다.
  /// (바뀐 폴더 수, 못 바꾼 폴더 줄, 알림) — 확인 창이 아예 안 떴으면 바뀐 수가 null.
  Future<(int?, List<String>, String?)> _moveByStore(List<_Folder> sel, AppLocalizations l, [JournalRecorder? rec]) async {
    // 동영상도 함께 옮기려면 동영상 접근이 필요하다. 없으면 한 번 묻는다.
    final type = await mediaTypeAllowed(ask: true);
    final videos = type != RequestType.image;
    final note = videos ? null : l.renameVideoOff;
    // 사진은 id, 동영상은 'v'+id. 한 번에 너무 많이 보내면 시스템 요청이 실패하므로 나눠 보낸다.
    final pairs = <(String, String)>[];
    final from = <String, String>{}; // 키 → 옛 폴더(되돌리기 기록용)
    for (final f in sel) {
      final to = renamedPath(f.rel, _to(f));
      final all = await f.path.getAssetListRange(start: 0, end: f.count);
      final keys = <String>{for (final a in all) a.type == AssetType.video ? 'v${a.id}' : a.id};
      // 사진 목록에서 빠지는 파일(크기 정보 없음 등)도 MediaStore 에서 바로 찾아 함께 옮긴다.
      final store = await _storeKeys(f.rel);
      final extra = store.where((k) => !keys.contains(k)).length;
      keys.addAll(store);
      _log('folder ${f.name}: listed ${all.length}, store ${store.length} (videos ${keys.where((k) => k.startsWith('v')).length}), '
          'extra $extra, video access $videos');
      for (final k in keys) {
        pairs.add((to, k));
        from[k] = f.rel;
      }
    }
    try {
      // 확인 창이 안 뜨고 바로 거절로 오면 묶음을 나눠 다시 묻는다(consent_moves.dart).
      final (n, noDialog) = await moveWithConsent(chunkMoves(pairs, _chunk), AndroidStorage.moveGroups, log: _log);
      _log('asked ${sel.length} folders, ${pairs.length} items, moved ${n ?? 'declined'}${noDialog ? ' (no dialog)' : ''}');
      if (n == null && noDialog) {
        if (mounted) {
          setState(() => _busy = false);
          await showNoConsentDialogHelp(context);
        }
        return (null, const <String>[], null);
      }
      if (n == null) {
        return (0, [for (final f in sel) l.renameWhyLine(f.name, l.renameWhyDeclined)], note);
      }
      // 일부만 옮겨졌을 수 있다. 되돌릴 때 지금 위치를 다시 확인하므로 모두 적어 둔다.
      for (final (to, k) in pairs) {
        rec?.moved([(k, from[k])], to);
      }
    } on PlatformException catch (e) {
      _log('failed ${e.code} ${e.message}');
      final blocked = (e.message ?? '').contains('not allowed');
      return (0, [for (final f in sel) l.renameWhyLine(f.name, blocked ? l.renameWhyBlocked : l.renameWhyOther)], note);
    }
    // 예전 폴더에 남은 파일을 MediaStore 에서 바로 센다(사진 목록에서 빠지는 파일까지).
    var ok = 0;
    final lines = <String>[];
    for (final f in sel) {
      final left = (await _storeKeys(f.rel)).length;
      if (left == 0) {
        ok++;
      } else {
        lines.add(l.renameWhyLine(f.name, l.renameWhyLeftN(left)));
        _log('still there: ${f.name} -> ${_to(f)}, $left/${f.count} left');
      }
    }
    return (ok, lines, note);
  }

  Future<List<String>> _storeKeys(String rel) async {
    try {
      return await AndroidStorage.listFolder(rel);
    } on PlatformException catch (e) {
      _log('list folder failed ${e.code} ${e.message}');
      return const <String>[];
    } on MissingPluginException {
      return const <String>[];
    }
  }

  /// 바꾼 결과: 몇 개 바뀌었는지와, 바꾸지 못한 폴더와 그 이유.
  Future<void> _showResult(AppLocalizations l, int ok, List<String> left, List<String> notes) async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameDone(ok)),
        content: left.isEmpty && notes.isEmpty
            ? null
            : SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (left.isNotEmpty) ...[
                    Text(l.renameLeftHead, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
                    const SizedBox(height: 8),
                    for (final t in left)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.4)),
                      ),
                  ],
                  for (final t in notes)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(t, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
                    ),
                ]),
              ),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(l.renameResultOk))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final folders = _folders;
    final sel = _selected;
    Widget body;
    if (folders == null) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 14),
          Text(l.renameLoading, style: TextStyle(color: Pin.sub)),
        ]),
      );
    } else if (!Platform.isAndroid) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(l.renameIosOnly, textAlign: TextAlign.center, style: TextStyle(color: Pin.sub, fontSize: 15)),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          DashedCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.renameHead, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
              const SizedBox(height: 6),
              Text(l.renameGpsNote,
                  style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.5)),
            ]),
          ),
          if (_limited) ...[
            const SizedBox(height: 12),
            Material(
              color: Pin.card,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14), side: BorderSide(color: Pin.glassLine)),
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(l.renameLimited, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                trailing: TextButton(onPressed: PhotoManager.openSetting, child: Text(l.renameLimitedFix)),
              ),
            ),
          ],
          const SizedBox(height: 16),
          ..._quickBody(l, folders),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.renameTitle)),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body)),
      bottomNavigationBar: Platform.isAndroid
          ? Container(
              decoration: BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 728),
                      child: PinButton(
                        icon: Icons.drive_file_rename_outline,
                        label: l.renameApplyN(sel.length),
                        onPressed: _busy || sel.isEmpty || !_gpsDone ? null : () => _apply(l),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  List<Widget> _quickBody(AppLocalizations l, List<_Folder> folders) {
    if (!_quickReady) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(l.renameReading, style: TextStyle(color: Pin.sub)),
          ]),
        ),
      ];
    }
    final sel = _selected;
    final named = folders.where((f) => f.quick != null).toList();
    final unread = folders.where((f) => f.quick == null).toList();
    return [
      _head(l.renameQuickHead(sel.length)),
      if (named.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: Text(l.renameQuickTip, style: TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.4)),
        ),
      for (final f in named) _quickRow(f, l),
      if (unread.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
          child: Text(l.renameUnreadHint, style: TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.4)),
        ),
        for (final f in unread) _unreadRow(f, l),
      ],
    ];
  }

  Widget _unreadRow(_Folder f, AppLocalizations l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Pin.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Pin.glassLine)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _busy ? null : () => _editQuick(f, l),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(width: 40, height: 40, child: AssetThumb(f.cover, quality: 160)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text([if (f.checking) l.renameChecking, l.previewCount(f.count), folderParent(f.rel)].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Pin.sub, fontSize: 12)),
                  ]),
                ),
                Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
              ]),
            ),
          ),
        ),
      );

  Widget _quickRow(_Folder f, AppLocalizations l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Pin.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Pin.glassLine)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
            child: Row(children: [
              Checkbox(
                value: f.quickOn,
                onChanged: _busy || !f.quickChanges ? null : (v) => setState(() => f.quickOn = v ?? false),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(width: 40, height: 40, child: AssetThumb(f.cover, quality: 160)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Pin.sub, fontSize: 13, decoration: f.quickChanges ? TextDecoration.lineThrough : null)),
                  Text(f.quickChanges ? '→ ${f.quick}' : l.renameSame,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 14.5)),
                  Text(
                    [
                      f.checking ? l.renameChecking : (f.edited ? l.renameEdited : (f.byGps ? l.renameByGps : l.renameByName)),
                      if (f.quickOn && _merges(f)) l.renameMerge,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: f.byGps ? Pin.accentDeep : Pin.sub, fontSize: 12),
                  ),
                ]),
              ),
              IconButton(
                tooltip: l.renameEditTitle,
                onPressed: _busy ? null : () => _editQuick(f, l),
                icon: Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
              ),
            ]),
          ),
        ),
      );

  Widget _head(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );
}
