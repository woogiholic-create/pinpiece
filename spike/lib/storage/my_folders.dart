import 'dart:convert';
import 'dart:io';

import 'package:photo_manager/photo_manager.dart';

import '../store/app_store.dart';
import 'folder_rename.dart' show folderLeaf;
import 'media_access.dart';
import 'media_filter.dart';

/// 앱이 읽는 폴더 목록("내 폴더"). 갤러리 전체를 읽지 않고, 정리를 요청한 폴더와
/// 정리가 끝난 폴더만 여기에 넣어 둔다. 지도·스탬프는 이 목록에서 "지도에 보이기"가 켜진 폴더만 쓴다.
///
/// 열쇠: 안드로이드는 폴더 경로(예: 'Pictures/여행사진/26.12_프랑스/'),
/// iOS 는 앨범 id('id:…'). 안드로이드 앨범 id 는 폴더 이름이 바뀌면 달라져서 경로를 쓴다.
class MyFolder {
  MyFolder({required this.key, required this.name, this.shown = true});
  final String key;
  String name;
  bool shown;

  Map<String, Object> toJson() => {'n': name, 's': shown ? 1 : 0};
}

/// 폴더 경로를 'a/b/' 모양으로 맞춘다.
String normRel(String rel) {
  final t = rel.replaceAll('\\', '/').replaceAll(RegExp(r'/+'), '/').replaceAll(RegExp(r'^/|/$'), '');
  return t.isEmpty ? '' : '$t/';
}

/// 목록 가운데 지금 갤러리에 없는 폴더를 고른다(지웠거나 옮긴 폴더). 찾아다니지 않고 목록에서 뺀다.
List<String> missingFolders(Iterable<String> keys, Set<String> live) => [for (final k in keys) if (!live.contains(k)) k];

class MyFolders {
  MyFolders._(this._store, this._items);

  static const settingKey = 'my_folders';
  final AppStore? _store;
  final Map<String, MyFolder> _items;

  /// 저장된 목록을 읽는다. 처음이면(저장된 적 없음) [seed]로 채운다.
  static Future<MyFolders> load(AppStore? store) async {
    final raw = await store?.setting(settingKey);
    final items = <String, MyFolder>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final m = (jsonDecode(raw) as Map).cast<String, dynamic>();
        m.forEach((k, v) {
          final j = (v as Map).cast<String, dynamic>();
          items[k] = MyFolder(key: k, name: (j['n'] as String?) ?? folderLeaf(k), shown: j['s'] != 0);
        });
      } catch (_) {}
    }
    return MyFolders._(store, items);
  }

  static Future<bool> saved(AppStore? store) async => (await store?.setting(settingKey)) != null;

  List<MyFolder> get all => _items.values.toList();
  bool get isEmpty => _items.isEmpty;
  bool contains(String key) => _items.containsKey(key);
  MyFolder? operator [](String key) => _items[key];
  Set<String> get shownKeys => {for (final f in _items.values) if (f.shown) f.key};

  /// 넣는다. 이미 있으면 다시 "지도에 보이기"로 켠다(다시 지정한 경우).
  void add(String key, String name) {
    if (key.isEmpty) return;
    final f = _items[key];
    if (f == null) {
      _items[key] = MyFolder(key: key, name: name);
    } else {
      f
        ..name = name
        ..shown = true;
    }
  }

  void remove(String key) => _items.remove(key);

  void setShown(String key, bool v) => _items[key]?.shown = v;

  /// 폴더 이름을 바꿨으면 같은 폴더로 옮겨 적는다(지도에 보이기 설정은 그대로).
  void rename(String oldKey, String newKey, String newName) {
    final f = _items.remove(oldKey);
    if (newKey.isEmpty) return;
    _items[newKey] = MyFolder(key: newKey, name: newName, shown: f?.shown ?? true);
  }

  Future<void> save() async {
    await _store?.setSetting(settingKey, jsonEncode({for (final f in _items.values) f.key: f.toJson()}));
  }

  /// 갤러리 폴더(앨범)의 열쇠. 안드로이드는 첫 사진의 폴더 경로, iOS 는 앨범 id.
  static Future<String?> keyOf(AssetPathEntity p) async {
    if (!Platform.isAndroid) return 'id:${p.id}';
    final first = await p.getAssetListRange(start: 0, end: 1);
    final rel = first.isEmpty ? null : first.first.relativePath;
    return rel == null || rel.isEmpty ? null : normRel(rel);
  }

  /// 지금 갤러리의 폴더(앨범)를 열쇠로 찾는다. 앨범 하나마다 사진 한 장만 본다.
  static Future<Map<String, AssetPathEntity>> liveFolders() async {
    final paths = await PhotoManager.getAssetPathList(
      type: await mediaTypeAllowed(),
      hasAll: false,
      filterOption: allMediaFilter(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]),
    );
    final out = <String, AssetPathEntity>{};
    for (final p in paths) {
      final k = await keyOf(p);
      if (k != null) out[k] = p;
    }
    return out;
  }

  /// 목록의 폴더를 지금 갤러리에서 찾는다. 없는 폴더는 목록에서 빼고(찾아다니지 않음) 뺀 열쇠를 돌려준다.
  Future<({Map<String, AssetPathEntity> found, List<String> gone})> resolve(
      Map<String, AssetPathEntity> live) async {
    final gone = missingFolders(_items.keys, live.keys.toSet());
    for (final k in gone) {
      _items.remove(k);
    }
    for (final k in _items.keys) {
      _items[k]!.name = live[k]!.name;
    }
    if (gone.isNotEmpty) await save();
    return (found: {for (final k in _items.keys) k: live[k]!}, gone: gone);
  }
}
