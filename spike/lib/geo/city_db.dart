import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'airports.dart';
import 'ko_names.dart';

/// 한 지점에 대한 판정 결과.
class Place {
  const Place({
    required this.countryCode,
    required this.countryName,
    required this.cityName,
    required this.distanceKm,
    required this.timezone,
  });

  final String countryCode;
  final String countryName;
  final String cityName;
  final double distanceKm;
  final String timezone;
}

/// tools/build_city_db.py 가 만든 assets/cities.sqlite 를 읽는 오프라인 판정기.
class CityDb {
  CityDb._(this._db);

  final Database _db;

  /// assets 안의 DB 를 앱 DB 폴더로 한 번 복사한 뒤 읽기 전용으로 연다.
  /// 앱을 새로 깔 때마다 다시 복사한다(업데이트로 설치하면 예전 DB가 남아 새 표(공항 등)가 없을 수 있어서).
  static Future<CityDb> open({String bundledVersion = '3-${const String.fromEnvironment('APP_BUILD', defaultValue: 'dev')}'}) async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, 'cities.sqlite');
    final versionFile = File('$path.version');
    final needsCopy = !await File(path).exists() ||
        !await versionFile.exists() ||
        (await versionFile.readAsString()) != bundledVersion;
    if (needsCopy) {
      await Directory(dir).create(recursive: true);
      final data = await rootBundle.load('assets/cities.sqlite');
      await File(path).writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      await versionFile.writeAsString(bundledVersion);
    }
    return CityDb._(await openDatabase(path, readOnly: true));
  }

  static String _nameColumn(String lang) {
    switch (lang) {
      case 'ko':
        return 'name_ko';
      case 'ja':
        return 'name_ja';
      case 'zh':
        return 'name_zh';
      default:
        return 'name_en';
    }
  }

  /// 나라 목록: 코드, 폴더 이름 언어로 쓴 이름, 모든 언어 이름.
  Future<List<({String code, String name, List<String> all})>> countries({String lang = 'ko'}) async {
    final col = _nameColumn(lang);
    final rows = await _db.rawQuery('SELECT * FROM country');
    return [
      for (final r in rows)
        (
          code: r['code'] as String,
          name: (r[col] as String?) ?? (r['name_en'] as String),
          all: [
            for (final c in const ['name_en', 'name_ko', 'name_ja', 'name_zh'])
              if (r[c] is String && (r[c] as String).isNotEmpty) r[c] as String,
          ],
        ),
    ];
  }

  /// 이름(어느 언어든, 영어는 대소문자 무시)으로 도시를 찾는다. 이름 → (나라 코드, 폴더 이름 언어 이름, 인구) 목록.
  /// 이름을 한 번에 모아 한 번 훑는다(이름 색인이 없어서).
  Future<Map<String, List<({String cc, String name, int population})>>> citiesNamed(
    Iterable<String> names, {
    String lang = 'ko',
  }) async {
    final col = _nameColumn(lang);
    final want = names.map((n) => n.toLowerCase()).toSet().toList();
    final out = <String, List<({String cc, String name, int population})>>{};
    String shown(Map<String, Object?> r) {
      final cc = r['country_code'] as String;
      final en = r['name_en'] as String;
      if (lang == 'ko') return koCityShown(cc, en, r['name_ko'] as String?);
      return (r[col] as String?) ?? en;
    }

    for (var i = 0; i < want.length; i += 200) {
      final part = want.sublist(i, math.min(i + 200, want.length));
      // GeoNames 한국어 이름은 "오사카 시"처럼 " 시"가 붙은 게 많아서, 붙인 꼴로도 찾는다.
      final koPart = [...part, for (final n in part) '$n 시'];
      final q = List.filled(part.length, '?').join(',');
      final qk = List.filled(koPart.length, '?').join(',');
      final rows = await _db.rawQuery(
        'SELECT country_code, population, name_en, name_ko, name_ja, name_zh FROM city '
        'WHERE lower(name_en) IN ($q) OR name_ko IN ($qk) OR name_ja IN ($q) OR name_zh IN ($q)',
        [...part, ...koPart, ...part, ...part],
      );
      final set = part.toSet();
      for (final r in rows) {
        final hit = (
          cc: r['country_code'] as String,
          name: shown(r),
          population: (r['population'] as num?)?.toInt() ?? 0,
        );
        final keys = <String>{};
        for (final c in const ['name_en', 'name_ko', 'name_ja', 'name_zh']) {
          var v = (r[c] as String?)?.toLowerCase();
          if (v == null) continue;
          if (c == 'name_ko') v = tidyKoCity(v);
          if (set.contains(v)) keys.add(v);
        }
        for (final k in keys) {
          (out[k] ??= []).add(hit);
        }
      }
    }

    // 여행자가 흔히 쓰는 이름(나트랑, 씨엠립, 발리…)은 별명 표로 찾는다. 보여 주는 이름은 사용자가 쓴 그대로.
    final aliasWant = {for (final n in want) if (!out.containsKey(n) && koAliases.containsKey(n)) n: koAliases[n]!};
    for (final e in aliasWant.entries) {
      final (cc, en) = e.value;
      final rows = await _db.rawQuery(
        'SELECT population FROM city WHERE country_code = ? AND name_en = ? ORDER BY population DESC LIMIT 1',
        [cc, en],
      );
      final pop = rows.isEmpty ? 0 : ((rows.first['population'] as num?)?.toInt() ?? 0);
      final name = lang == 'ko' ? e.key : en;
      // 별명 표에 있는 이름은 여행지로 알려진 곳이라, 작은 도시라도 믿을 만한 이름으로 친다.
      out[e.key] = [(cc: cc, name: name, population: math.max(pop, 100000))];
    }
    return out;
  }

  Future<List<Airport>> airports() async {
    try {
      final rows = await _db.rawQuery('SELECT iata, lat, lon, size FROM airport');
      return [
        for (final r in rows)
          Airport((r['iata'] as String?) ?? '', (r['lat'] as num).toDouble(), (r['lon'] as num).toDouble(),
              large: r['size'] == 'large'),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 큰 도시로 묶을 때 찾는 거리(km)와, 후보로 보는 도시의 최소 인구.
  static const hubKm = 150.0;
  static const hubMinPopulation = 50000;

  /// 마을(나라 코드·좌표·언어) → 묶을 큰 도시 이름. 같은 마을 사진은 늘 같은 도시로 가도록 마을 단위로 기억한다.
  final Map<String, String> _hubCache = {};

  /// 사진이 찍힌 곳(가장 가까운 마을) 둘레 [hubKm] 안, 같은 나라 도시 중에서 묶을 도시를 고른다.
  /// 인구 ÷ (거리+10km)² 가 가장 큰 곳. 그래서 큰 도시 옆 작은 마을은 큰 도시로 묶이고(베르사유 → 파리),
  /// 큰 도시 안이나 그 자체로 큰 곳은 제 이름을 쓰고(교토는 오사카가 아니라 교토),
  /// 둘레에 큰 도시가 없는 외딴곳은 그 마을 이름을 쓴다(산토리니, 퀸스타운).
  Future<String> _hubName(String cc, double lat, double lon, int population, String townName, String lang) async {
    final key = '$lang|$cc|$lat|$lon';
    final hit = _hubCache[key];
    if (hit != null) return hit;
    final col = _nameColumn(lang);
    final dLat = hubKm / 111.0;
    final cosLat = math.cos(lat * math.pi / 180).abs();
    final dLon = cosLat < 0.01 ? 180.0 : math.min(180.0, hubKm / (111.0 * cosLat));
    final rows = await _db.rawQuery(
      'SELECT lat, lon, population, name_en, name_ko, COALESCE($col, name_en) AS city FROM city '
      'WHERE country_code = ? AND population >= ? AND population > ? '
      'AND lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?',
      [cc, hubMinPopulation, population, lat - dLat, lat + dLat, lon - dLon, lon + dLon],
    );
    var best = townName;
    var bestScore = hubScore(population, 0);
    for (final r in rows) {
      final km = haversineKm(lat, lon, (r['lat'] as num).toDouble(), (r['lon'] as num).toDouble());
      if (km > hubKm) continue;
      final score = hubScore((r['population'] as num?)?.toInt() ?? 0, km);
      if (score > bestScore) {
        bestScore = score;
        best = lang == 'ko' ? koCityShown(cc, r['name_en'] as String, r['name_ko'] as String?) : r['city'] as String;
      }
    }
    return _hubCache[key] = best;
  }

  /// 가장 가까운 큰 도시. 사진에서 가장 가까운 인구 1천 명 이상 마을을 찾은 뒤([nearestTown]),
  /// 그 마을 둘레의 큰 도시로 묶는다. 나라·거리·시간대는 그 마을 것을 쓴다(국경 근처 사진이 옆 나라로 가지 않게).
  /// 같은 자리(약 200m 안) 사진은 같은 도시라서 한 번 찾은 결과를 다시 쓴다(사진이 많을 때 빨라진다).
  static final _memo = <String, Place?>{};
  static bool memoEnabled = true;
  static void clearMemo() => _memo.clear();

  Future<Place?> nearest(double lat, double lon, {String lang = 'ko'}) async {
    if (!memoEnabled) return _nearest(lat, lon, lang: lang);
    final key = '$lang|${(lat * 500).round()}|${(lon * 500).round()}';
    if (_memo.containsKey(key)) return _memo[key];
    if (_memo.length > 20000) _memo.clear();
    return _memo[key] = await _nearest(lat, lon, lang: lang);
  }

  Future<Place?> _nearest(double lat, double lon, {String lang = 'ko'}) async {
    final t = await nearestTown(lat, lon, lang: lang);
    if (t == null) return null;
    final city = await _hubName(t.place.countryCode, t.lat, t.lon, t.population, t.place.cityName, lang);
    if (city == t.place.cityName) return t.place;
    return Place(
      countryCode: t.place.countryCode,
      countryName: t.place.countryName,
      cityName: city,
      distanceKm: t.place.distanceKm,
      timezone: t.place.timezone,
    );
  }

  /// 가장 가까운 인구 1천 명 이상 마을(큰 도시로 묶기 전). 범위를 넓혀 가며 찾는다.
  /// 날짜변경선(경도 ±180) 근처는 아직 처리하지 않는다.
  Future<({Place place, double lat, double lon, int population})?> nearestTown(double lat, double lon,
      {String lang = 'ko'}) async {
    final col = _nameColumn(lang);
    for (final d in const [0.25, 1.0, 3.0]) {
      final rows = await _db.rawQuery(
        'SELECT c.lat, c.lon, c.population, c.country_code, c.timezone, c.name_en, c.name_ko, '
        'COALESCE(c.$col, c.name_en) AS city, '
        'COALESCE(k.$col, k.name_en) AS country '
        'FROM city c JOIN country k ON k.code = c.country_code '
        'WHERE c.lat BETWEEN ? AND ? AND c.lon BETWEEN ? AND ?',
        [lat - d, lat + d, lon - d, lon + d],
      );
      ({Place place, double lat, double lon, int population})? best;
      for (final r in rows) {
        final clat = (r['lat'] as num).toDouble();
        final clon = (r['lon'] as num).toDouble();
        final km = haversineKm(lat, lon, clat, clon);
        if (best == null || km < best.place.distanceKm) {
          best = (
            place: Place(
              countryCode: r['country_code'] as String,
              countryName: r['country'] as String,
              cityName: lang == 'ko'
                  ? koCityShown(r['country_code'] as String, r['name_en'] as String, r['name_ko'] as String?)
                  : r['city'] as String,
              distanceKm: km,
              timezone: (r['timezone'] as String?) ?? '',
            ),
            lat: clat,
            lon: clon,
            population: (r['population'] as num?)?.toInt() ?? 0,
          );
        }
      }
      if (best != null) return best;
    }
    return null;
  }
}

/// 큰 도시로 묶을 때의 점수: 인구 ÷ (거리 + 10km)². 거리 0 은 사진이 찍힌 마을 자신.
double hubScore(int population, double km) => population / ((km + 10) * (km + 10));

double haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(a.toDouble()));
}
