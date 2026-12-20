import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/gen/app_localizations.dart';
import '../store/organize_journal.dart';
import 'consent_moves.dart';
import 'move_chunks.dart';
import 'storage_channel.dart';

/// 설정 > 정리 되돌리기: 최근 정리 기록을 보여 주고, 고른 기록을 되돌린다(안드로이드).
class UndoPage extends StatefulWidget {
  const UndoPage({super.key, required this.store, this.onUndone});
  final JournalStore store;

  /// 되돌린 뒤 불린다(사진 다시 읽기 등).
  final Future<void> Function()? onUndone;

  @override
  State<UndoPage> createState() => _UndoPageState();
}

class _UndoPageState extends State<UndoPage> {
  List<OrganizeJournal>? _list;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.store.load();
    if (mounted) setState(() => _list = list);
  }

  String _when(BuildContext c, DateTime t) {
    final l = MaterialLocalizations.of(c);
    return '${l.formatMediumDate(t)} ${l.formatTimeOfDay(TimeOfDay.fromDateTime(t))}';
  }

  Future<void> _undo(AppLocalizations l, OrganizeJournal j) async {
    setState(() => _busy = true);
    try {
      if (await undoJournal(context, widget.store, j, onUndone: widget.onUndone)) await _reload();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final list = _list;
    return Scaffold(
      appBar: AppBar(title: Text(l.undoTitle)),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(l.undoEmpty)))
              : ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(l.undoHint, style: Theme.of(context).textTheme.bodySmall),
                    ),
                    for (final j in list)
                      ListTile(
                        key: ValueKey('undo-${j.id}'),
                        leading: Icon(j.undone ? Icons.check : Icons.history),
                        title: Text(_when(context, j.at)),
                        subtitle: Text(j.undone
                            ? l.undoDoneLabel
                            : [l.undoCounts(j.moved, j.copied), if (j.renamed > 0) l.undoRenamedCount(j.renamed)]
                                .join(' · ')),
                        trailing: j.undone
                            ? null
                            : TextButton(
                                key: ValueKey('undo-run-${j.id}'),
                                onPressed: _busy ? null : () => _undo(l, j),
                                child: Text(l.undoRun)),
                      ),
                  ],
                ),
    );
  }
}

Future<void> _info(BuildContext context, String text) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(key: const ValueKey('undo-ok'), onPressed: () => Navigator.pop(c), child: const Text('OK')),
        ],
      ),
    );

/// 정리 기록 하나를 되돌린다(확인 창 → 이동·폴더 이름·휴지통 → 결과 알림). 되돌렸으면 true.
/// 설정의 되돌리기 목록과 정리 결과 창의 되돌리기 버튼이 같이 쓴다.
Future<bool> undoJournal(BuildContext context, JournalStore store, OrganizeJournal j,
    {Future<void> Function()? onUndone}) async {
  final l = AppLocalizations.of(context);
  try {
    final folders = <String, Set<String>>{};
    for (final rel in j.foldersToCheck()) {
      folders[rel] = (await AndroidStorage.listFolder(rel)).toSet();
    }
    final plan = planUndo(j, folders);
    if (!context.mounted) return false;
    if (plan.isEmpty) {
      await _info(context, plan.cantReturn > 0 ? l.undoConfirmCantReturn(plan.cantReturn) : l.undoNothing);
      return false;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.undoConfirmTitle),
        content: Text([
          if (plan.moveCount > 0) l.undoConfirmMove(plan.moveCount),
          if (plan.renames.isNotEmpty) l.undoConfirmRename(plan.renames.length),
          if (plan.trash.isNotEmpty) l.undoConfirmTrash(plan.trash.length),
          if (plan.skipped > 0) l.undoConfirmSkipped(plan.skipped),
          if (plan.keptOnlyCopy > 0) l.undoConfirmKept(plan.keptOnlyCopy),
          if (plan.cantReturn > 0) l.undoConfirmCantReturn(plan.cantReturn),
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.undoCancel)),
          FilledButton(
              key: const ValueKey('undo-confirm'), onPressed: () => Navigator.pop(c, true), child: Text(l.undoRun)),
        ],
      ),
    );
    if (go != true) return false;
    var moved = 0;
    if (plan.moveBack.isNotEmpty) {
      final pairs = [for (final e in plan.moveBack.entries) for (final k in e.value) (e.key, k)];
      final (n, noDialog) = await moveWithConsent(chunkMoves(pairs, 400), AndroidStorage.moveGroups);
      if (n == null) {
        if (noDialog && context.mounted) await showNoConsentDialogHelp(context);
        return false; // 거절하면 기록을 그대로 두어 다시 시도할 수 있게 한다
      }
      moved = n;
    }
    var renamed = 0, renameFailed = 0;
    for (final e in plan.renames.entries) {
      try {
        await AndroidStorage.renameDir(e.key.replaceAll(RegExp(r'/+$'), ''), e.value);
        renamed++;
      } on PlatformException {
        renameFailed++;
      }
    }
    var trashed = 0;
    for (var i = 0; i < plan.trash.length; i += 400) {
      final part = plan.trash.sublist(i, i + 400 > plan.trash.length ? plan.trash.length : i + 400);
      final n = await AndroidStorage.trash(part);
      if (n == null) break;
      trashed += n;
    }
    await store.setUndone(j.id);
    await onUndone?.call();
    if (!context.mounted) return true;
    await _info(context, [
      l.undoDone(moved, trashed),
      if (renamed > 0) l.undoDoneRenamed(renamed),
      if (renameFailed > 0) l.undoRenameFailed(renameFailed),
    ].join('\n'));
    return true;
  } on PlatformException catch (e) {
    // 기록은 그대로 두어 다시 시도할 수 있게 한다. 이미 돌아간 사진은 다음 시도 때 건너뛴다.
    if (context.mounted) await _info(context, l.undoFailed(e.code));
    return false;
  }
}
