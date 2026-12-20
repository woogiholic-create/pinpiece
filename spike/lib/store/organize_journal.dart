import 'dart:convert';

import 'app_store.dart';

/// 정리 기록과 되돌리기 (뮤즈 앱 #40~#43에서 정한 규칙).
/// - 이동은 경로만 바꾼 것이라, 지금도 옮긴 폴더에 있는 사진만 원래 폴더로 돌려놓는다.
/// - 복사는 이번에 새로 만든 사본만, 원본이 아직 원래 폴더에 있을 때만 휴지통으로 보낸다(하나뿐인 사본은 남긴다).
/// - 사진 위치(좌표)는 기록하지 않는다. 기록은 앱 안에만 두고 자동 백업에서 뺀다.

/// move: 사진 경로 바꾸기, copy: 복사본 만들기, rename: 폴더 이름 바꾸기(fromRel=옛 폴더, toRel=새 폴더).
enum JournalKind { move, copy, rename }

String _dir(String rel) => rel.endsWith('/') ? rel : '$rel/';

class JournalEntry {
  JournalEntry({
    required this.key,
    required this.kind,
    required String fromRel,
    required String toRel,
    this.copyKey,
    this.created = true,
  })  : fromRel = _dir(fromRel),
        toRel = _dir(toRel);

  /// 원본 사진 키(사진은 MediaStore id, 동영상은 'v' + id).
  final String key;
  final JournalKind kind;
  final String fromRel;
  final String toRel;

  /// 복사로 만든(또는 이미 있던) 사본의 키.
  final String? copyKey;

  /// 이번 정리에서 새로 만든 사본인가.
  final bool created;

  Map<String, Object?> toJson() => {
        'k': key,
        't': kind.name,
        'f': fromRel,
        'to': toRel,
        if (copyKey != null) 'c': copyKey,
        if (!created) 'e': 1,
      };

  factory JournalEntry.fromJson(Map<String, Object?> m) => JournalEntry(
        key: m['k'] as String,
        kind: JournalKind.values.firstWhere((k) => k.name == m['t'], orElse: () => JournalKind.move),
        fromRel: m['f'] as String,
        toRel: m['to'] as String,
        copyKey: m['c'] as String?,
        created: m['e'] == null,
      );
}

class OrganizeJournal {
  OrganizeJournal({required this.id, required this.at, required this.entries, this.undone = false});

  final String id;
  final DateTime at;
  final List<JournalEntry> entries;
  final bool undone;

  int get moved => entries.where((e) => e.kind == JournalKind.move).length;
  int get copied => entries.where((e) => e.kind == JournalKind.copy && e.created).length;
  int get renamed => entries.where((e) => e.kind == JournalKind.rename).length;

  /// 되돌리기 전에 지금 내용을 읽어야 하는 폴더들.
  Set<String> foldersToCheck() => {for (final e in entries) ...[e.fromRel, e.toRel]};

  OrganizeJournal copyWith({bool? undone}) =>
      OrganizeJournal(id: id, at: at, entries: entries, undone: undone ?? this.undone);

  Map<String, Object?> toJson() => {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        if (undone) 'u': 1,
        'e': [for (final e in entries) e.toJson()],
      };

  factory OrganizeJournal.fromJson(Map<String, Object?> m) => OrganizeJournal(
        id: m['id'] as String,
        at: DateTime.fromMillisecondsSinceEpoch(m['at'] as int),
        undone: m['u'] != null,
        entries: [for (final e in m['e'] as List) JournalEntry.fromJson(Map<String, Object?>.from(e as Map))],
      );
}

const maxJournals = 10;

/// 새 기록을 맨 앞에 넣고 최근 [maxJournals]개만 남긴다. 빈 기록은 넣지 않는다.
List<OrganizeJournal> keepRecent(List<OrganizeJournal> list, OrganizeJournal j) {
  if (j.entries.isEmpty) return list;
  return [j, ...list.where((x) => x.id != j.id)].take(maxJournals).toList();
}

List<OrganizeJournal> markUndone(List<OrganizeJournal> list, String id) =>
    [for (final j in list) j.id == id ? j.copyWith(undone: true) : j];

/// 안드로이드는 사진을 DCIM·Pictures 아래에만, 동영상은 DCIM·Movies·Pictures 아래에만 경로를 바꿔 둘 수 있다.
/// (Download 등에 있던 사진을 정리했다면 그 폴더로는 되돌릴 수 없다.) 키가 'v'로 시작하면 동영상.
bool canReturnTo(String key, String rel) {
  final top = rel.split('/').first.toLowerCase();
  const images = {'dcim', 'pictures'};
  const videos = {'dcim', 'movies', 'pictures'};
  return (key.startsWith('v') ? videos : images).contains(top);
}

class UndoPlan {
  UndoPlan(
      {required this.moveBack,
      required this.trash,
      required this.skipped,
      required this.keptOnlyCopy,
      this.cantReturn = 0,
      this.renames = const {}});

  /// 원래 폴더 → 그 폴더로 돌려놓을 키.
  final Map<String, List<String>> moveBack;

  /// 휴지통으로 보낼 사본 키.
  final List<String> trash;

  /// 이미 다른 곳으로 옮겨졌거나 없어져서 건드리지 않는 항목 수.
  final int skipped;

  /// 원본이 없어 남겨 두는 사본 수.
  final int keptOnlyCopy;

  /// 원래 폴더가 안드로이드가 사진을 둘 수 없는 곳(Download 등)이라 지금 폴더에 두는 수.
  final int cantReturn;

  /// 지금 폴더(rel) → 되돌릴 옛 이름(폴더 이름만).
  final Map<String, String> renames;

  int get moveCount => moveBack.values.fold(0, (s, l) => s + l.length);
  bool get isEmpty => moveBack.isEmpty && trash.isEmpty && renames.isEmpty;
}

/// [folderKeys]: 폴더(rel) → 지금 그 폴더에 있는 키. [OrganizeJournal.foldersToCheck]의 폴더를 모두 읽어 넘긴다.
UndoPlan planUndo(OrganizeJournal j, Map<String, Set<String>> folderKeys) {
  Set<String> inDir(String rel) => folderKeys[_dir(rel)] ?? const {};
  final moveBack = <String, List<String>>{};
  final trash = <String>[];
  var skipped = 0;
  var kept = 0;
  var cant = 0;
  final renames = <String, String>{};
  for (final e in j.entries) {
    switch (e.kind) {
      case JournalKind.move:
        if (!inDir(e.toRel).contains(e.key)) {
          skipped++;
        } else if (!canReturnTo(e.key, e.fromRel)) {
          cant++;
        } else {
          (moveBack[e.fromRel] ??= []).add(e.key);
        }
      case JournalKind.rename:
        // 새 이름 폴더에 아직 사진이 있고, 옛 이름 자리가 비어 있을 때만 되돌린다(다른 폴더와 겹치지 않게).
        if (inDir(e.toRel).isNotEmpty && inDir(e.fromRel).isEmpty) {
          renames[e.toRel] = e.fromRel.split('/').where((x) => x.isNotEmpty).last;
        } else {
          skipped++;
        }
      case JournalKind.copy:
        if (!e.created || e.copyKey == null) continue;
        if (!inDir(e.toRel).contains(e.copyKey)) {
          skipped++;
        } else if (!inDir(e.fromRel).contains(e.key)) {
          kept++;
        } else {
          trash.add(e.copyKey!);
        }
    }
  }
  return UndoPlan(
      moveBack: moveBack, trash: trash, skipped: skipped, keptOnlyCopy: kept, cantReturn: cant, renames: renames);
}

/// 정리하는 동안 기록을 모은다. 원래 폴더를 모르는 항목(iOS, 고른 폴더로 복사)은 되돌릴 수 없으니 남기지 않는다.
class JournalRecorder {
  final List<JournalEntry> _entries = [];

  /// [items]: (키, 원래 폴더). 실제로 옮겨진 것만 넘긴다.
  void moved(Iterable<(String, String?)> items, String toRel) {
    for (final (key, from) in items) {
      if (from == null || from.isEmpty) continue;
      if (_dir(from) == _dir(toRel)) continue; // 이미 그 폴더에 있던 사진
      _entries.add(JournalEntry(key: key, kind: JournalKind.move, fromRel: from, toRel: toRel));
    }
  }

  void copied(String key, String? fromRel, String toRel, String? copyKey, {required bool created}) {
    if (fromRel == null || fromRel.isEmpty || copyKey == null) return;
    _entries.add(JournalEntry(
        key: key, kind: JournalKind.copy, fromRel: fromRel, toRel: toRel, copyKey: copyKey, created: created));
  }

  /// 폴더째 이름을 바꿨을 때(옛 폴더 → 새 폴더).
  void renamed(String fromRel, String toRel) {
    if (_dir(fromRel) == _dir(toRel)) return;
    _entries.add(JournalEntry(key: '', kind: JournalKind.rename, fromRel: fromRel, toRel: toRel));
  }

  bool get isEmpty => _entries.isEmpty;

  OrganizeJournal finish(DateTime at) =>
      OrganizeJournal(id: at.microsecondsSinceEpoch.toString(), at: at, entries: List.of(_entries));
}

/// 앱 DB(설정 표)에 기록을 둔다.
class JournalStore {
  JournalStore(this._store);
  final AppStore _store;
  static const _key = 'organize_journals';

  Future<List<OrganizeJournal>> load() async {
    final raw = await _store.setting(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return [for (final m in jsonDecode(raw) as List) OrganizeJournal.fromJson(Map<String, Object?>.from(m as Map))];
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(List<OrganizeJournal> list) =>
      _store.setSetting(_key, jsonEncode([for (final j in list) j.toJson()]));

  Future<void> add(OrganizeJournal j) async => _write(keepRecent(await load(), j));

  Future<void> setUndone(String id) async => _write(markUndone(await load(), id));
}
