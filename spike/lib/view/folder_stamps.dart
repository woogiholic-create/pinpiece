import 'package:photo_manager/photo_manager.dart';

import '../geo/city_db.dart';
import '../storage/folder_name_reader.dart';
import '../storage/folder_rules.dart';
import '../storage/media_access.dart';
import '../storage/media_filter.dart';

/// 사용자가 직접 만든 폴더(예: '나트랑')로 얻은 스탬프. 폴더 이름만 읽고 사진 위치는 읽지 않는다.
class FolderStamp {
  FolderStamp({
    required this.path,
    required this.name,
    required this.cc,
    required this.country,
    required this.city,
    required this.start,
    required this.end,
    required this.ids,
    required this.cover,
  });
  final AssetPathEntity path;
  final String name; // 폴더 이름
  final String cc;
  final String country;
  final String city; // 이름에서 읽은 도시(없으면 '')
  final DateTime start;
  final DateTime end;
  final Set<String> ids; // 폴더 안 사진·동영상(스캔한 사진과 겹쳐 세지 않으려고)
  final AssetEntity cover;
}

/// 갤러리 폴더 이름을 읽어 나라를 알아본 폴더마다 스탬프를 만든다. 집 나라 폴더는 [includeHome]일 때만.
/// [only]를 주면 그 폴더만 본다(앱은 "내 폴더"에서 지도에 보이기가 켜진 폴더만 넘긴다).
Future<List<FolderStamp>> loadFolderStamps({
  required CityDb db,
  required String lang,
  String? home,
  bool includeHome = false,
  List<AssetPathEntity>? only,
}) async {
  final paths = only ??
      await PhotoManager.getAssetPathList(
        type: await mediaTypeAllowed(),
        hasAll: false,
        filterOption: allMediaFilter(orders: [const OrderOption(type: OrderOptionType.createDate, asc: false)]),
      );
  if (paths.isEmpty) return const [];
  final reader = await FolderNameReader.load(db, lang, paths.map((p) => p.name));
  final out = <FolderStamp>[];
  for (final p in paths) {
    final r = reader.read(FolderPattern.standard, p.name);
    if (r == null || r.cc.isEmpty || !r.sure) continue;
    if (!includeHome && home != null && r.cc == home) continue;
    final n = await p.assetCountAsync;
    if (n == 0) continue;
    final all = await p.getAssetListRange(start: 0, end: n);
    if (all.isEmpty) continue;
    final times = [for (final a in all) a.createDateTime]..sort();
    out.add(FolderStamp(
      path: p,
      name: p.name,
      cc: r.cc,
      country: reader.countryName(r.cc),
      city: r.city,
      start: times.first,
      end: times.last,
      ids: {for (final a in all) a.id},
      cover: all.first,
    ));
  }
  return out;
}
