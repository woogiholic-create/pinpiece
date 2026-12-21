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
    final db = await openDatabase(dbPath, version: 3, onUpgrade: (db, from, _) async {
      if (from < 2) await db.execute(_settingTable);
      if (from < 3) await db.execute(_scanTable);
    }, onCreate: (db, _) async {
      await db.execute(_settingTable);
      await db.execute(_scanTable);
      await db.execute('CREATE TABLE cover (scope TEXT NOT NULL, key TEXT NOT NULL, asset_id TEXT NOT NULL, '
          'PRIMARY KEY (scope, key))');
      await db.execute('CREATE TABLE note (scope TEXT NOT NULL, key TEXT NOT NULL, text TEXT NOT NULL, '
          'mood TEXT, updated_at INTEGER NOT NULL, PRIMARY KEY (scope, key))');
    });
    return AppStore._(db);
  }

  static const _settingTable = 'CREATE TABLE setting (key TEXT PRIMARY KEY, value TEXT NOT NULL)';

  /// 지난번에 읽은 사진 정보(앱을 켤 때 바로 보여 주고, 다시 읽을 때 바뀌지 않은 사진은 건너뛴다).
  /// 위치와 찍은 날만 기기 안에 둔다. mod 가 달라지면(사진이 바뀌면) 다시 읽는다.
  static const _scanTable = 'CREATE TABLE scan_cache (id TEXT PRIMARY KEY, mod INTEGER NOT NULL, type INTEGER NOT NULL, '
      'w INTEGER NOT NULL, h INTEGER NOT NULL, created INTEGER NOT NULL, rel TEXT, title TEXT NOT NULL, '
      'lat REAL NOT NULL, lon REAL NOT NULL, taken INTEGER NOT NULL, album TEXT, view_only INTEGER NOT NULL, '
      'last INTEGER NOT NULL)';

  Future<Map<String, ScanRow>> scanCache() async {
    final rows = await _db.query('scan_cache');
    return {for (final r in rows) r['id'] as String: ScanRow.fromMap(r)};
  }

  /// 이번에 읽은 사진으로 바꾼다. [last] 가 참인 줄이 다음에 켤 때 바로 보여 줄 사진.
  Future<void> saveScanCache(Iterable<ScanRow> rows) async {
    await _db.transaction((tx) async {
      await tx.delete('scan_cache');
      final b = tx.batch();
      for (final r in rows) {
        b.insert('scan_cache', r.toMap());
      }
      await b.commit(noResult: true);
    });
  }

  Future<void> clearScanCache() => _db.delete('scan_cache');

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

/// 사진 한 장을 읽은 결과(사진 목록에서 바로 얻는 값 + 따로 읽어야 하는 위치·찍은 날).
class ScanRow {
  ScanRow({
    required this.id,
    required this.mod,
    required this.type,
    required this.w,
    required this.h,
    required this.created,
    required this.rel,
    required this.title,
    required this.lat,
    required this.lon,
    required this.taken,
    this.album,
    this.viewOnly = false,
    this.last = false,
  });

  final String id;
  final int mod, type, w, h, created;
  final String? rel;
  final String title;
  final double lat, lon;
  final int taken; // ms
  String? album;
  bool viewOnly;
  bool last;

  Map<String, Object?> toMap() => {
        'id': id,
        'mod': mod,
        'type': type,
        'w': w,
        'h': h,
        'created': created,
        'rel': rel,
        'title': title,
        'lat': lat,
        'lon': lon,
        'taken': taken,
        'album': album,
        'view_only': viewOnly ? 1 : 0,
        'last': last ? 1 : 0,
      };

  static ScanRow fromMap(Map<String, Object?> m) => ScanRow(
        id: m['id'] as String,
        mod: m['mod'] as int,
        type: m['type'] as int,
        w: m['w'] as int,
        h: m['h'] as int,
        created: m['created'] as int,
        rel: m['rel'] as String?,
        title: m['title'] as String,
        lat: (m['lat'] as num).toDouble(),
        lon: (m['lon'] as num).toDouble(),
        taken: m['taken'] as int,
        album: m['album'] as String?,
        viewOnly: m['view_only'] == 1,
        last: m['last'] == 1,
      );
}
