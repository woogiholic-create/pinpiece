import '../geo/city_db.dart';
import 'folder_rename.dart';
import 'folder_rules.dart';

/// 폴더 이름에서 나라·도시·날짜를 읽는다(사진 위치는 읽지 않는다).
/// 이름만 바꾸기와, 직접 정리한 폴더로 스탬프를 만들 때 함께 쓴다.
class FolderNameReader {
  FolderNameReader._(this._codes, this._names, this._found);

  final Map<String, String> _codes; // 소문자 나라 이름 → 코드
  final Map<String, String> _names; // 코드 → 폴더 이름 언어의 나라 이름
  final Map<String, List<({String cc, String name, int population})>> _found;

  static Future<FolderNameReader> load(CityDb db, String lang, Iterable<String> leaves) async {
    final codes = <String, String>{};
    final names = <String, String>{};
    for (final c in await db.countries(lang: lang)) {
      names[c.code] = c.name;
      for (final n in c.all) {
        codes[n.toLowerCase()] = c.code;
      }
    }
    final phrases = <String>{
      for (final l in leaves) ...namePhrases(splitFolderName(l).words),
    }..removeWhere((p) => codes.containsKey(p) || countryAliases.containsKey(p));
    final found = await db.citiesNamed(phrases, lang: lang);
    return FolderNameReader._(codes, names, found);
  }

  String countryName(String cc) => _names[cc] ?? cc;

  /// 휴대폰·앱이 만드는 폴더(카메라, 스크린샷, Quick Share…)는 여행 폴더가 아니므로 읽지 않는다.
  NameRead? read(FolderPattern pattern, String leaf, {String? photoDate}) =>
      isSystemFolderName(leaf) ? null : _read(pattern, leaf, photoDate: photoDate);

  NameRead? _read(FolderPattern pattern, String leaf, {String? photoDate}) => readFolderName(
        pattern,
        leaf,
        countryCodeOf: _codes,
        countryName: countryName,
        citiesOf: (p) => [
          for (final h in _found[p] ?? const <({String cc, String name, int population})>[])
            CityHit(cc: h.cc, name: h.name, population: h.population),
        ],
        photoDate: photoDate,
      );
}

/// 휴대폰·앱이 만드는 폴더 이름(소문자). 여행 폴더로 보지 않는다.
const systemFolderNames = {
  'camera', 'dcim', 'pictures', 'screenshots', 'screenshot', 'screen recordings', 'screenrecorder',
  'download', 'downloads', 'quick share', 'nearby share', 'bluetooth', 'kakaotalk', '카카오톡',
  'instagram', 'whatsapp images', 'whatsapp', 'telegram', 'snapchat', 'facebook', 'messenger', 'line',
  'twitter', 'x', 'tiktok', 'edited', 'restored', 'wallpapers', 'recordings', 'movies', 'videos',
  '스크린샷', '카메라', '다운로드', '편집됨',
};

bool isSystemFolderName(String leaf) => systemFolderNames.contains(leaf.trim().toLowerCase());
