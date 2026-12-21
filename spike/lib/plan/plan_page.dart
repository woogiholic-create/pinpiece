import '../billing/paywall.dart';
import '../billing/quota.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n/gen/app_localizations.dart';
import '../store/app_store.dart';
import '../storage/folder_preview.dart';
import '../storage/folder_rename.dart';
import '../storage/consent_moves.dart';
import '../storage/organizer.dart';
import '../storage/undo_page.dart';
import '../store/organize_journal.dart';
import 'folder_plan.dart';

enum PlanAction { copyToApp, moveToApp, copyToPicked }

/// 정리 전 검토 화면. 만들어질 폴더를 먼저 보여 주고, 사용자가 이름·순서를 고친 뒤
/// "이대로 정리"를 눌러야 실제로 복사·이동한다.
class PlanPage extends StatefulWidget {
  const PlanPage({
    super.key,
    required this.items,
    required this.organizer,
    required this.store,
    required this.assetById,
    this.onFolderDone,
    this.onItemDone,
    this.onUndone,
    this.quota,
  });

  final List<PlanItem> items;
  final Organizer organizer;
  final AppStore? store;
  final AssetEntity Function(String id) assetById;

  /// 사진이 들어간 폴더마다 불린다(갤러리 경로, 폴더 이름). 앱이 읽을 "내 폴더"에 넣는 데 쓴다.
  final void Function(String rel, String name)? onFolderDone;

  /// 정리가 끝난 묶음의 사진·동영상 id. 앱이 '이대로 정리 실행' 숫자에서 빼는 데 쓴다.
  final void Function(List<String> ids)? onItemDone;

  /// 결과 창에서 바로 되돌렸을 때.
  final VoidCallback? onUndone;

  /// 무료 개수·평생이용권. null 이면 세지 않는다.
  final Quota? quota;

  /// 사용자가 고친 이름을 저장해 둔 값으로 되살린다(원래 경로 → 고친 경로).
  static Future<void> applySavedNames(AppStore? store, List<PlanItem> items) async {
    final raw = await store?.setting('folder_names');
    if (raw == null) return;
    final saved = (jsonDecode(raw) as Map<String, dynamic>).map((k, v) => MapEntry(k, List<String>.from(v as List)));
    for (final i in items) {
      final s = saved[i.key];
      if (s != null) i.rename(s);
    }
  }

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  late final List<PlanItem> _items = List.of(widget.items);
  bool _numbered = false;
  // 기본은 '앱 폴더로 옮기기' 하나만 보인다. 다른 방식(복사·고른 폴더·번호)은 '다른 방식'을 눌러야 보인다.
  // 마지막에 고른 방식은 기억한다.
  PlanAction _action = PlanAction.moveToApp;
  bool _showOther = false;

  @override
  void initState() {
    super.initState();
    widget.store?.setting('plan_action').then((v) {
      final a = PlanAction.values.where((x) => x.name == v).firstOrNull;
      if (a == null || !mounted) return;
      setState(() {
        _action = a;
        _showOther = a != PlanAction.moveToApp;
      });
    });
  }

  void _setAction(PlanAction a) {
    setState(() => _action = a);
    widget.store?.setSetting('plan_action', a.name);
  }
  bool _running = false;
  int _done = 0;

  int get _total => _items.fold(0, (n, i) => n + i.assetIds.length);

  Future<void> _saveNames() async {
    final raw = await widget.store?.setting('folder_names');
    final saved = raw == null ? <String, dynamic>{} : jsonDecode(raw) as Map<String, dynamic>;
    for (final i in widget.items) {
      if (i.edited) {
        saved[i.key] = i.segments;
      } else {
        saved.remove(i.key);
      }
    }
    await widget.store?.setSetting('folder_names', jsonEncode(saved));
  }

  Future<void> _edit(PlanItem item, AppLocalizations l) async {
    final ctrls = [for (final s in item.segments) TextEditingController(text: s)];
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.planEditTitle),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final t in ctrls) TextField(controller: t, autofocus: t == ctrls.last),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'reset'), child: Text(l.planReset)),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: Text(l.save)),
        ],
      ),
    );
    if (result == null) return;
    setState(() {
      if (result == 'reset') {
        item.reset();
      } else {
        item.rename([for (final t in ctrls) t.text]);
      }
    });
    await _saveNames();
  }

  Future<void> _run(AppLocalizations l) async {
    // 무료로 남은 수보다 많으면 이용권 창을 먼저 띄운다.
    int? cap;
    final q = widget.quota;
    if (q != null) {
      final total = _items.fold<int>(0, (a, i) => a + i.assetIds.length);
      if (!q.allows(total)) {
        final choice = await showPaywall(context, quota: q, store: widget.store, need: total);
        if (!mounted) return;
        if (choice == PaywallChoice.cancel) return;
        if (choice == PaywallChoice.partial) cap = q.remaining ?? 0;
        if (choice == PaywallChoice.all && !q.allows(total)) return;
      }
    }
    setState(() {
      _running = true;
      _done = 0;
    });
    final paths = finalPaths(_items, numbered: _numbered);
    widget.organizer.beginJournal();
    (List<(String, String, int)>, List<String>)? out;
    OrganizeJournal? journal;
    try {
      out = await _runItems(l, paths, cap);
    } finally {
      journal = await widget.organizer.endJournal();
    }
    if (out == null || !mounted) return;
    final (results, log) = out;
    setState(() => _running = false);
    // 확인 창이 아예 안 떴으면 미디어 관리 권한을 안내한다.
    if (results.any((x) => x.$2 == 'declined-no-dialog')) {
      await showNoConsentDialogHelp(context);
      if (!mounted) return;
    }
    final undo = await _showResult(l, results, canUndo: journal != null && widget.store != null && Platform.isAndroid);
    if (!mounted) return;
    if (undo && journal != null) {
      await undoJournal(context, JournalStore(widget.store!), journal);
      widget.onUndone?.call();
      if (!mounted) return;
    }
    Navigator.pop(context, log);
  }

  Future<(List<(String, String, int)>, List<String>)?> _runItems(
      AppLocalizations l, List<List<String>> paths, int? cap) async {
    final log = <String>[];
    final results = <(String, String, int)>[];
    // 남은 무료 수만큼만 정리할 때: 앞 폴더부터 채운다.
    final caps = cap == null ? null : capCounts([for (final i in _items) i.assetIds.length], cap);
    final q = widget.quota;
    for (var k = 0; k < _items.length; k++) {
      final full = _items[k].assetIds;
      final take = caps == null ? full.length : caps[k];
      if (take == 0) continue;
      final assets = [for (final id in full.take(take)) widget.assetById(id)];
      // 정리한 수를 센다(무료 개수). 묶음마다 바로 저장해 중간에 멈춰도 맞게 둔다.
      Future<void> count(String r) async {
        if (q == null || q.owned) return;
        final m = RegExp(r'^(moved|copied|album) (\d+)').firstMatch(r);
        if (m == null) return;
        q.used += int.parse(m.group(2)!);
        await q.save(widget.store);
      }

      final seg = paths[k];
      final rel = _items[k].targetRel;
      String r;
      if (rel != null) {
        // 이미 있는 내 폴더: 그 폴더로 바로 넣는다. '고른 폴더로 복사'면 고른 폴더 안 같은 이름 폴더로.
        switch (_action) {
          case PlanAction.copyToApp:
            var ok = 0;
            for (final a in assets) {
              if (await widget.organizer.copyToRel(a, rel) != 'failed') ok++;
            }
            r = 'copied $ok/${assets.length}';
          case PlanAction.moveToApp:
            r = await widget.organizer.moveToRel(assets, rel);
          case PlanAction.copyToPicked:
            r = await widget.organizer.copyToPickedFolder(assets, [folderLeaf(rel)]);
        }
        final label = _label(_items[k], seg);
        if (_ok(r)) {
          final picked = widget.organizer.pickedRel;
          final dest = _action == PlanAction.copyToPicked
              ? (picked == null ? null : '$picked${folderLeaf(rel)}/')
              : rel;
          if (dest != null) widget.onFolderDone?.call(dest, folderLeaf(rel));
          if (_all(r, full.length)) widget.onItemDone?.call(_items[k].assetIds);
        }
        await count(r);
        log.add('$label: $r');
        results.add((label, r, assets.length));
        if (!mounted) return null;
        setState(() => _done += assets.length);
        if (r == 'cancelled' || r.startsWith('declined')) break;
        continue;
      }
      switch (_action) {
        case PlanAction.copyToApp:
          var ok = 0;
          for (final a in assets) {
            if (await widget.organizer.copyToAppFolder(a, seg) != 'failed') ok++;
          }
          r = 'copied $ok/${assets.length}';
        case PlanAction.moveToApp:
          r = await widget.organizer.moveToAppFolder(assets, seg);
        case PlanAction.copyToPicked:
          r = await widget.organizer.copyToPickedFolder(assets, seg);
      }
      if (_ok(r) && seg.isNotEmpty) {
        final picked = widget.organizer.pickedRel;
        final dest = _action == PlanAction.copyToPicked
            ? (picked == null ? null : '$picked${seg.join('/')}/')
            : 'Pictures/${widget.organizer.appFolder}/${seg.join('/')}/';
        if (dest != null) widget.onFolderDone?.call(dest, seg.last);
      }
      await count(r);
      if (_all(r, full.length)) widget.onItemDone?.call(_items[k].assetIds); // 일부만 됐으면 다시 셀 수 있게 둔다
      log.add('${seg.join('/')}: $r');
      results.add((_label(_items[k], seg), r, assets.length));
      if (!mounted) return null;
      setState(() => _done += assets.length);
      if (r == 'cancelled' || r.startsWith('declined')) break; // 폴더 선택·확인 창을 취소하면 멈춘다
    }
    return (results, log);
  }

  /// 한 장이라도 들어갔는지('moved 3', 'copied 2/5', 'album 4').
  /// 묶음의 사진·동영상이 모두 들어갔는지.
  static bool _all(String r, int n) {
    final m = RegExp(r'^(moved|copied|album) (\d+)').firstMatch(r);
    return m != null && int.parse(m.group(2)!) >= n;
  }

  static bool _ok(String r) {
    final m = RegExp(r'^(moved|copied|album) (\d+)').firstMatch(r);
    return m != null && int.parse(m.group(2)!) > 0;
  }

  String _label(PlanItem item, List<String> seg) =>
      item.targetRel != null ? item.targetRel!.replaceAll(RegExp(r'/+$'), '') : seg.join(' / ');

  /// 정리 결과: 폴더마다 몇 장이 들어갔는지. 안 된 폴더는 따로 보인다.
  /// 되돌리기를 눌렀으면 true.
  Future<bool> _showResult(AppLocalizations l, List<(String, String, int)> results, {bool canUndo = false}) async {
    if (results.isEmpty) return false;
    String count(String r, int total) {
      final m = RegExp(r'(\d+)(?:/(\d+))?').firstMatch(r);
      if (m == null) return '';
      final done = m.group(1)!;
      return m.group(2) != null ? '$done/${m.group(2)}' : '$done/$total';
    }

    final undo = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.planResultTitle),
        content: SizedBox(
          width: 440,
          child: ListView(shrinkWrap: true, children: [
            for (final (label, r, total) in results)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  count(r, total).isEmpty ? l.planResultFailed(label) : l.planResultLine(label, count(r, total)),
                  style: const TextStyle(fontSize: 13.5, height: 1.35),
                ),
              ),
          ]),
        ),
        actions: [
          if (canUndo)
            TextButton(
                key: const ValueKey('plan-undo'), onPressed: () => Navigator.pop(c, true), child: Text(l.planUndo)),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(l.renameResultOk)),
        ],
      ),
    );
    return undo == true;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final paths = finalPaths(_items, numbered: _numbered);
    final merged = mergedPaths(paths);
    final tree = previewLines(
      widget.organizer.appFolder,
      [
        for (var k = 0; k < _items.length; k++)
          if (_items[k].targetRel == null) FolderEntry(paths[k], _items[k].assetIds.length)
      ]
        ..sort((a, b) => a.segments.join('/').compareTo(b.segments.join('/'))),
      maxFolders: 40,
      countLabel: l.previewCount,
      moreLabel: l.previewMore,
    );
    return Scaffold(
      appBar: AppBar(title: Text(l.planTitle)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(l.planHint, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: ReorderableListView(
            buildDefaultDragHandles: !_running,
            onReorder: (from, to) => setState(() {
              if (to > from) to -= 1;
              _items.insert(to, _items.removeAt(from));
            }),
            children: [
              for (var k = 0; k < _items.length; k++)
                ListTile(
                  key: ValueKey(_items[k].key),
                  leading: _items[k].targetRel != null ? const Icon(Icons.folder_open_rounded) : null,
                  title: Text(_label(_items[k], paths[k])),
                  subtitle: Text([
                    l.previewCount(_items[k].assetIds.length),
                    if (_items[k].edited) l.planEdited,
                    if (merged.contains(paths[k].join('/'))) l.planMerged,
                  ].join(' · ')),
                  onTap: _running || _items[k].targetRel != null ? null : () => _edit(_items[k], l),
                  trailing: const Icon(Icons.drag_handle),
                ),
            ],
          ),
        ),
        ExpansionTile(
          title: Text(l.previewShow),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final line in tree) Text(line, style: const TextStyle(fontFamily: 'monospace', height: 1.4)),
              ]),
            ),
          ],
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_showOther) ...[
              SegmentedButton<PlanAction>(
                segments: [
                  ButtonSegment(value: PlanAction.moveToApp, label: Text(l.moveToAppFolder)),
                  ButtonSegment(value: PlanAction.copyToApp, label: Text(l.copyToAppFolder)),
                  ButtonSegment(value: PlanAction.copyToPicked, label: Text(l.copyToPickedFolder)),
                ],
                selected: {_action},
                onSelectionChanged: _running ? null : (s) => _setAction(s.first),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l.planNumbered),
                value: _numbered,
                onChanged: _running ? null : (v) => setState(() => _numbered = v),
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const ValueKey('plan-other'),
                onPressed: _running ? null : () => setState(() => _showOther = !_showOther),
                child: Text(_showOther ? l.planOtherHide : l.planOther),
              ),
            ),
            FilledButton(
              onPressed: _running || _items.isEmpty ? null : () => _run(l),
              child: Text(_running ? l.planRunning(_done, _total) : l.planRun),
            ),
          ]),
        ),
      ),
    );
  }
}
