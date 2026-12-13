import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../geo/visits.dart';

/// 표지와 "그때 마음"을 담는 묶음 단위.
enum Scope { country, visit, city, day, photo }

/// 각 묶음을 가리키는 키. 사진을 다시 스캔해도 같은 값이 나오게 만든다.
class ScopeKey {
  static String country(String cc) => cc;

  /// JP@2025-05-12 처럼 나라 + 방문 첫날.
  static String visit(Visit v) => '${v.countryCode}@${_d(v.start)}';

  static String city(Visit v, String city) => '${visit(v)}/$city';

  static String day(Visit v, DateTime day) => '${visit(v)}#${_d(day)}';

  static String photo(String assetId) => assetId;

  static String _d(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}

class Note {
  const Note({required this.text, this.mood, required this.updatedAt});
  final String text;

  /// 그날 기분 이모지 하나(선택).
  final String? mood;
  final DateTime updatedAt;
}

/// 앱 안에만 저장하는 사용자 데이터(표지, 그때 마음). 기기 밖으로 나가지 않는다.
class AppStore {
  AppStore._(this._db);
  final Database _db;

  static Future<AppStore> open({String? path}) async {
    final dbPath = path ?? p.join(await getDatabasesPath(), 'pinpiece.sqlite');
    final db = await openDatabase(dbPath, version: 2, onUpgrade: (db, from, _) async {
      if (from < 2) await db.execute(_settingTable);
    }, onCreate: (db, _) async {
      await db.execute(_settingTable);
      await db.execute('CREATE TABLE cover (scope TEXT NOT NULL, key TEXT NOT NULL, asset_id TEXT NOT NULL, '
          'PRIMARY KEY (scope, key))');
      await db.execute('CREATE TABLE note (scope TEXT NOT NULL, key TEXT NOT NULL, text TEXT NOT NULL, '
          'mood TEXT, updated_at INTEGER NOT NULL, PRIMARY KEY (scope, key))');
    });
    return AppStore._(db);
  }

  static const _settingTable = 'CREATE TABLE setting (key TEXT PRIMARY KEY, value TEXT NOT NULL)';

  /// 간단한 설정 값(예: home_country). 기간을 좁혀 스캔할 때도 "집" 나라를 유지하려고 저장한다.
  Future<void> setSetting(String key, String value) => _db.insert(
        'setting',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<String?> setting(String key) async {
    final r = await _db.query('setting', where: 'key = ?', whereArgs: [key], limit: 1);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  Future<void> setCover(Scope s, String key, String assetId) => _db.insert(
        'cover',
        {'scope': s.name, 'key': key, 'asset_id': assetId},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> clearCover(Scope s, String key) =>
      _db.delete('cover', where: 'scope = ? AND key = ?', whereArgs: [s.name, key]);

  Future<String?> cover(Scope s, String key) async {
    final r = await _db.query('cover', where: 'scope = ? AND key = ?', whereArgs: [s.name, key]);
    return r.isEmpty ? null : r.first['asset_id'] as String;
  }

  Future<void> setNote(Scope s, String key, String text, {String? mood}) async {
    if (text.trim().isEmpty && mood == null) {
      await _db.delete('note', where: 'scope = ? AND key = ?', whereArgs: [s.name, key]);
      return;
    }
    await _db.insert(
      'note',
      {
        'scope': s.name,
        'key': key,
        'text': text,
        'mood': mood,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Note?> note(Scope s, String key) async {
    final r = await _db.query('note', where: 'scope = ? AND key = ?', whereArgs: [s.name, key]);
    if (r.isEmpty) return null;
    return Note(
      text: r.first['text'] as String,
      mood: r.first['mood'] as String?,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r.first['updated_at'] as int),
    );
  }

  /// 한 방문의 기록(방문 전체 + 날짜별)을 모은다. 폴더에 함께 저장할 때 쓴다.
  Future<Map<String, Note>> notesForVisit(Visit v) async {
    final prefix = ScopeKey.visit(v);
    final rows = await _db.query('note',
        where: "(scope = 'visit' AND key = ?) OR (scope = 'day' AND key LIKE ?)", whereArgs: [prefix, '$prefix#%']);
    return {
      for (final r in rows)
        r['key'] as String: Note(
          text: r['text'] as String,
          mood: r['mood'] as String?,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
        ),
    };
  }
}
