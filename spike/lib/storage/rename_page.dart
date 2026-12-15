import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../geo/city_db.dart';
import '../l10n/gen/app_localizations.dart';
import '../ui/palette.dart';
import '../view/asset_thumb.dart';
import 'consent_moves.dart';
import 'folder_name_reader.dart';
import 'folder_rename.dart';
import 'folder_rules.dart';
import 'media_access.dart';
import 'move_chunks.dart';
import 'storage_channel.dart';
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

  String? suggested; // 지금 폴더 구성으로 만든 이름(위치 있는 사진이 없으면 null)
  String? custom; // 사용자가 직접 고친 이름
  bool loading = false;
  bool loaded = false;
  bool on = false;
  String? get target {
    final t = custom ?? suggested;
    if (t == null) return null;
    final s = sanitize(t);
    return s.isEmpty ? null : s;
  }

  bool get changes => target != null && target != name;

  // 이름만 바꾸기: 지금 이름을 읽어 지금 양식으로 고친 이름(못 읽으면 null).
  String? quick;
  bool quickOn = false;
  bool get quickChanges => quick != null && quick != name;
}

/// 이미 정리한 폴더의 이름만 바꾸는 화면. 사진은 그대로 두고 맨 끝 폴더 이름만 바뀐다.
/// 새 이름은 지금 폴더 구성(조각 순서·이름 언어)으로 만들고, 눌러서 직접 고칠 수도 있다.
/// 안드로이드만: 사진 경로(RELATIVE_PATH)를 새 폴더로 바꾼다. 시스템 확인 창은 한 번.
class RenameFoldersPage extends StatefulWidget {
  const RenameFoldersPage({super.key, required this.pattern, required this.lang, this.onLog});
  final FolderPattern pattern;
  final String lang;

  /// 앱 기록(설정 > 개발자 메뉴)에 남길 줄. 실제 폰에서 안 될 때 원인을 보려고. 사진 위치는 넣지 않는다.
  final void Function(String line)? onLog;

  @override
  State<RenameFoldersPage> createState() => _RenameFoldersPageState();
}

class _RenameFoldersPageState extends State<RenameFoldersPage> {
  List<_Folder>? _folders;
  bool _showOther = false;
  bool _busy = false;
  CityDb? _db;

  /// 시스템 확인 요청 한 번에 보내는 사진 수.
  static const _chunk = 400;

  /// true: 이름만 바꾸기(사진 위치를 읽지 않음, 검토 없이 한 번에). false: 사진 위치로 새 이름 만들기.
  bool _nameOnly = true;
  bool _quickReady = false;
  bool _limited = false; // 사진 접근이 '일부만 허용'이면 일부 폴더만 보인다
  bool _showUnread = false; // 이름을 읽지 못한 폴더 펼치기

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
        androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: false),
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
    });
    await _readNames(list);
    if (!_nameOnly) await _suggestApp();
  }

  /// 사진 위치로 새 이름: PinPiece 폴더는 처음부터 골라 두고 새 이름을 만든다.
  Future<void> _suggestApp() async {
    for (final f in (_folders ?? const <_Folder>[]).where((f) => f.app)) {
      if (!f.loaded) f.on = true;
      await _suggest(f);
    }
  }

  /// 이름만 바꾸기: 폴더 이름을 읽어 지금 양식으로 고친다. 사진은 열지 않는다.
  /// PinPiece 폴더와, 다른 폴더 중 날짜와 나라를 모두 읽은 폴더는 처음부터 골라 둔다.
  Future<void> _readNames(List<_Folder> list) async {
    final db = _db ??= await CityDb.open();
    final reader = await FolderNameReader.load(db, widget.lang, list.map((f) => f.name));
    for (final f in list) {
      final r = reader.read(widget.pattern, f.name, photoDate: f.photoDate);
      f.quick = r?.name;
      // PinPiece 폴더는 바뀌면 고른다. 다른 폴더는 나라나 도시를 알아봤을 때 고른다
      // (날짜는 이름에 없으면 사진 찍은 날로 채운다).
      f.quickOn = f.quickChanges && (f.app || (r?.sure ?? false));
    }
    final cand = list.where((f) => f.quickChanges).length;
    final on = list.where((f) => f.quickOn).length;
    final unread = list.where((f) => f.quick == null && !isSystemFolderName(f.name)).length;
    _log('folders ${list.length}, can change $cand, picked $on, unread $unread');
    if (mounted) setState(() => _quickReady = true);
  }

  void _setMode(bool nameOnly) {
    if (_nameOnly == nameOnly) return;
    setState(() => _nameOnly = nameOnly);
    if (!nameOnly) _suggestApp();
  }

  Future<void> _suggest(_Folder f) async {
    if (f.loaded || f.loading) return;
    setState(() => f.loading = true);
    final db = _db ??= await CityDb.open();
    final assets = await f.path.getAssetListRange(start: 0, end: math.min(f.count, 300));
    final shots = <FolderShot>[];
    for (final a in assets) {
      final ll = await a.latlngAsync();
      final lat = ll?.latitude ?? 0;
      final lon = ll?.longitude ?? 0;
      final pl = (lat != 0 || lon != 0) ? await db.nearest(lat, lon, lang: widget.lang) : null;
      shots.add(pl == null
          ? FolderShot(a.createDateTime)
          : FolderShot(a.createDateTime, cc: pl.countryCode, country: pl.countryName, city: pl.cityName));
    }
    f.suggested = suggestFolderName(widget.pattern, shots);
    f.loading = false;
    f.loaded = true;
    if (mounted) setState(() {});
  }

  List<_Folder> get _selected => _nameOnly
      ? [for (final f in _folders ?? const <_Folder>[]) if (f.quickOn && f.quickChanges) f]
      : [for (final f in _folders ?? const <_Folder>[]) if (f.on && f.changes) f];

  String _to(_Folder f) => _nameOnly ? f.quick! : f.target!;

  bool _merges(_Folder f) {
    final to = renamedPath(f.rel, _to(f));
    return (_folders ?? const <_Folder>[]).any((o) => !identical(o, f) && o.rel == to);
  }

  Future<void> _edit(_Folder f, AppLocalizations l) async {
    final ctrl = TextEditingController(text: f.target ?? f.name);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameEditTitle),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.name, style: const TextStyle(color: Pin.sub, fontSize: 13)),
          const SizedBox(height: 10),
          TextField(controller: ctrl, autofocus: true),
        ]),
        actions: [
          if (f.suggested != null)
            TextButton(onPressed: () => Navigator.pop(c, '\u0000'), child: Text(l.renameUseSuggest)),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(l.renameCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: Text(l.renameSave)),
        ],
      ),
    );
    if (v == null) return;
    setState(() {
      f.custom = v == '\u0000' ? null : v;
      f.on = true;
    });
  }

  /// 이름만 바꾸기: 목록의 새 이름을 직접 고치거나, 이름을 읽지 못한 폴더에 새 이름을 쓴다.
  Future<void> _editQuick(_Folder f, AppLocalizations l) async {
    final ctrl = TextEditingController(text: f.quick ?? f.name);
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameEditTitle),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.name, style: const TextStyle(color: Pin.sub, fontSize: 13)),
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
      f.quickOn = f.quickChanges;
    });
  }

  Future<void> _apply(AppLocalizations l) async {
    final sel = _selected;
    if (sel.isEmpty) return;
    // 이름만 바꾸기는 화면에 보이는 목록이 곧 확인이라 따로 묻지 않는다(시스템 확인 창은 그대로).
    final ok = _nameOnly ||
        (await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameConfirmTitle),
        content: SizedBox(
          width: 440,
          child: ListView(shrinkWrap: true, children: [
            Text(l.renameConfirmHint, style: const TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
            const SizedBox(height: 12),
            for (final f in sel)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.name, style: const TextStyle(color: Pin.sub, decoration: TextDecoration.lineThrough)),
                  Text('→ ${f.target}', style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800)),
                  if (_merges(f)) Text(l.renameMerge, style: const TextStyle(color: Pin.sub, fontSize: 12)),
                ]),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.renameCancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.renameConfirmOk)),
        ],
      ),
    )) ==
            true;
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    String msg;
    try {
      // 사진은 id, 동영상은 'v'+id. 한 번에 너무 많이 보내면 시스템 요청이 실패하므로 나눠 보낸다.
      final pairs = <(String, String)>[];
      for (final f in sel) {
        final to = renamedPath(f.rel, _to(f));
        final all = await f.path.getAssetListRange(start: 0, end: f.count);
        final keys = <String>{for (final a in all) a.type == AssetType.video ? 'v${a.id}' : a.id};
        // 사진 목록에서 빠지는 파일(크기 정보 없음 등)도 MediaStore 에서 바로 찾아 함께 옮긴다.
        final store = await _storeKeys(f.rel);
        final extra = store.where((k) => !keys.contains(k)).length;
        keys.addAll(store);
        _log('folder ${f.name}: listed ${all.length}, store ${store.length}, extra $extra');
        for (final k in keys) {
          pairs.add((to, k));
        }
      }
      // 확인 창이 안 뜨고 바로 거절로 오면 묶음을 나눠 다시 묻는다(consent_moves.dart).
      final (n, noDialog) = await moveWithConsent(chunkMoves(pairs, _chunk), AndroidStorage.moveGroups, log: _log);
      _log('asked ${sel.length} folders, ${pairs.length} items, moved ${n ?? 'declined'}${noDialog ? ' (no dialog)' : ''}');
      if (n == null && noDialog) {
        if (!mounted) return;
        setState(() => _busy = false);
        await showNoConsentDialogHelp(context);
        return;
      }
      if (n == null) {
        msg = l.renameDeclined;
      } else {
        // 다시 읽어서 예전 이름이 남은 폴더를 찾는다(잠긴 파일, 다른 저장소의 사진 등).
        final before = {for (final f in sel) f.rel: (f.name, _to(f), f.count)};
        // 예전 폴더에 남은 파일을 MediaStore 에서 바로 센다(사진 목록에서 빠지는 파일까지).
        final remain = <String, int>{for (final f in sel) f.rel: (await _storeKeys(f.rel)).length};
        setState(() => _folders = null);
        await _load();
        final left = <String>[];
        final seen = <String>{};
        for (final f in _folders ?? const <_Folder>[]) {
          final b = before[f.rel];
          if (b == null) continue;
          seen.add(f.rel);
          final n = math.max(f.count, remain[f.rel] ?? 0);
          left.add(l.renameLeft(b.$1, n));
          _log('still there: ${b.$1} -> ${b.$2}, $n/${b.$3} left');
        }
        for (final e in remain.entries) {
          if (e.value == 0 || seen.contains(e.key)) continue;
          final b = before[e.key]!;
          left.add(l.renameLeft(b.$1, e.value));
          _log('still there (store): ${b.$1} -> ${b.$2}, ${e.value} left');
        }
        final ok = sel.length - left.length;
        if (!mounted) return;
        setState(() => _busy = false);
        await _showResult(l, ok, left);
        return;
      }
    } on PlatformException catch (e) {
      _log('failed ${e.code} ${e.message}');
      msg = l.renameFailed;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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

  /// 바꾼 결과: 몇 개 바뀌었는지와, 그대로 남은 폴더.
  Future<void> _showResult(AppLocalizations l, int ok, List<String> left) async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.renameDone(ok)),
        content: left.isEmpty
            ? null
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.renameLeftHead, style: const TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
                const SizedBox(height: 8),
                for (final t in left) Text(t, style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(l.renameResultOk))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final folders = _folders;
    final app = folders?.where((f) => f.app).toList() ?? const <_Folder>[];
    final other = folders?.where((f) => !f.app).toList() ?? const <_Folder>[];
    final sel = _selected;
    Widget body;
    if (folders == null) {
      body = Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 14),
          Text(l.renameLoading, style: const TextStyle(color: Pin.sub)),
        ]),
      );
    } else if (!Platform.isAndroid) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(l.renameIosOnly, textAlign: TextAlign.center, style: const TextStyle(color: Pin.sub, fontSize: 15)),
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
              Text(_nameOnly ? l.renameQuickNote : l.renameHint,
                  style: const TextStyle(color: Pin.sub, fontSize: 13, height: 1.5)),
            ]),
          ),
          const SizedBox(height: 12),
          _modeCard(l),
          if (_limited) ...[
            const SizedBox(height: 12),
            Material(
              color: Pin.card,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Pin.glassLine)),
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(l.renameLimited, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                trailing: TextButton(onPressed: PhotoManager.openSetting, child: Text(l.renameLimitedFix)),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (_nameOnly) ..._quickBody(l, folders) else ...[
          _head(l.renameAppFolders),
          if (app.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
              child: Text(l.renameEmpty, style: const TextStyle(color: Pin.sub)),
            ),
          for (final f in app) _row(f, l),
          const SizedBox(height: 10),
          if (other.isNotEmpty) ...[
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              title: Text(l.renameShowOther(other.length), style: const TextStyle(fontWeight: FontWeight.w700)),
              value: _showOther,
              onChanged: (v) => setState(() => _showOther = v),
            ),
            if (_showOther) for (final f in other) _row(f, l),
          ],
          ],
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.renameTitle)),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: body)),
      bottomNavigationBar: Platform.isAndroid
          ? Container(
              decoration: const BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 728),
                      child: PinButton(
                        icon: Icons.drive_file_rename_outline,
                        label: l.renameApplyN(sel.length),
                        onPressed: _busy || sel.isEmpty ? null : () => _apply(l),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _modeCard(AppLocalizations l) {
    Widget opt(bool v, String title, String hint) => RadioListTile<bool>(
          value: v,
          groupValue: _nameOnly,
          onChanged: _busy ? null : (x) => _setMode(x ?? true),
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(hint, style: const TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.4)),
        );
    return Material(
      color: Pin.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Pin.glassLine)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          opt(true, l.renameModeQuick, l.renameModeQuickHint),
          opt(false, l.renameModeGps, l.renameModeGpsHint),
        ]),
      ),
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
            Text(l.renameReading, style: const TextStyle(color: Pin.sub)),
          ]),
        ),
      ];
    }
    final sel = _selected;
    // 고른 폴더를 먼저, 그다음 고르지 않은 폴더. 모두 처음부터 보여 준다(숨겨 두면 바꿀 게 없는 줄 안다).
    final cand = [
      ...folders.where((f) => f.quickChanges && f.quickOn),
      ...folders.where((f) => f.quickChanges && !f.quickOn),
    ];
    final unread = folders.where((f) => f.quick == null && !isSystemFolderName(f.name)).toList();
    return [
      _head(l.renameQuickHead(sel.length)),
      if (cand.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
          child: Text(l.renameQuickNone, style: const TextStyle(color: Pin.sub, height: 1.45)),
        )
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
          child: Text(l.renameQuickTip, style: const TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.4)),
        ),
      for (final f in cand) _quickRow(f, l),
      if (unread.isNotEmpty) ...[
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          title: Text(l.renameUnread(unread.length), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(l.renameUnreadHint, style: const TextStyle(color: Pin.sub, fontSize: 12.5)),
          value: _showUnread,
          onChanged: (v) => setState(() => _showUnread = v),
        ),
        if (_showUnread) for (final f in unread) _unreadRow(f, l),
      ],
    ];
  }

  Widget _unreadRow(_Folder f, AppLocalizations l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Pin.card,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Pin.glassLine)),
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
                    Text([l.previewCount(f.count), folderParent(f.rel)].join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Pin.sub, fontSize: 12)),
                  ]),
                ),
                const Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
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
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Pin.glassLine)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 4, 6),
            child: Row(children: [
              Checkbox(
                value: f.quickOn,
                onChanged: _busy ? null : (v) => setState(() => f.quickOn = v ?? false),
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
                      style: const TextStyle(color: Pin.sub, fontSize: 13, decoration: TextDecoration.lineThrough)),
                  Text('→ ${f.quick}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 14.5)),
                  if (f.quickOn && _merges(f))
                    Text(l.renameMerge, style: const TextStyle(color: Pin.sub, fontSize: 12)),
                ]),
              ),
              IconButton(
                tooltip: l.renameEditTitle,
                onPressed: _busy ? null : () => _editQuick(f, l),
                icon: const Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
              ),
            ]),
          ),
        ),
      );

  Widget _head(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );

  Widget _row(_Folder f, AppLocalizations l) {
    final String status;
    if (f.loading) {
      status = l.renameFinding;
    } else if (f.target == null) {
      status = f.loaded ? l.renameNoGps : '';
    } else if (!f.changes) {
      status = l.renameSame;
    } else if (_merges(f)) {
      status = l.renameMerge;
    } else {
      status = '';
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Pin.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Pin.glassLine)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: _busy ? null : () => _edit(f, l),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 8, 10),
            child: Row(children: [
              Checkbox(
                value: f.on,
                onChanged: _busy
                    ? null
                    : (v) {
                        setState(() => f.on = v ?? false);
                        if (f.on) _suggest(f);
                      },
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(width: 52, height: 52, child: AssetThumb(f.cover, quality: 200)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: f.on && f.changes ? Pin.sub : Pin.text,
                          fontWeight: f.on && f.changes ? FontWeight.w500 : FontWeight.w800,
                          decoration: f.on && f.changes ? TextDecoration.lineThrough : null)),
                  if (f.changes)
                    Text('→ ${f.target}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 15)),
                  Text(
                    [l.previewCount(f.count), folderParent(f.rel), if (status.isNotEmpty) status].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Pin.sub, fontSize: 12),
                  ),
                ]),
              ),
              const Icon(Icons.edit_outlined, size: 20, color: Pin.sub),
            ]),
          ),
        ),
      ),
    );
  }
}
