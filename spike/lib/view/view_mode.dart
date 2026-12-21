import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../geo/visits.dart';
import '../l10n/gen/app_localizations.dart';
import '../storage/folder_preview.dart';
import '../storage/folder_rules.dart';
import '../store/app_store.dart';
import '../ui/palette.dart';
import 'asset_thumb.dart';
import 'folder_photos_page.dart';
import 'folder_stamps.dart';
import 'map_style.dart';
import 'photo_viewer.dart';
import 'pin_map.dart';

/// 뷰모드에 보여 줄 사진 한 장.
class ViewPhoto {
  ViewPhoto({
    required this.asset,
    required this.takenAt,
    required this.name,
    required this.lat,
    required this.lon,
    required this.cc,
    required this.country,
    this.city,
    this.airport = false,
  });
  final AssetEntity asset;
  final DateTime takenAt;
  final String name;
  final double lat;
  final double lon;
  final String cc;
  final String country;
  final String? city;

  /// 출국·귀국 날 국내 공항에서 찍어 이 여행에 붙인 사진. 여행 나라로 보이고, 도시·지도 핀에는 넣지 않는다.
  final bool airport;
  String get id => asset.id;
}

/// 뷰모드에 보여 줄 여행(한 나라 한 번 방문).
class ViewTrip {
  ViewTrip({required this.visit, required this.country, required this.photos, required this.folders});
  final Visit visit;
  final String country;
  final List<ViewPhoto> photos; // 찍은 순서
  final List<FolderEntry> folders; // 이 여행이 만들 폴더
  String get cc => visit.countryCode;
  DateTime get start => visit.start;
  DateTime get end => visit.end;
  String get coverId => visit.effectiveCoverId;

  /// 다녀온 순서대로 도시.
  List<String> get cities {
    final seen = <String>[];
    for (final p in photos) {
      if (p.airport) continue;
      final c = p.city;
      if (c != null && c.isNotEmpty && !seen.contains(c)) seen.add(c);
    }
    return seen;
  }

  /// 다녀온 도시를 간 순서대로 이은 줄: 제네바 → 인터라켄.
  String get route => cities.join(' → ');

  /// 몇 박인지(달력 날짜로 셈). 0이면 당일.
  int get nights => DateTime(end.year, end.month, end.day).difference(DateTime(start.year, start.month, start.day)).inDays;

  /// 카드의 날짜 줄: 2022년 5월 24일 – 5월 28일 · 4박 5일
  String dateLine(AppLocalizations l) {
    final range = start.year == end.year
        ? l.tripDateRange('${start.year}', '${start.month}', '${start.day}', '${end.month}', '${end.day}')
        : l.tripDateRangeYears('${start.year}', '${start.month}', '${start.day}', '${end.year}', '${end.month}', '${end.day}');
    final n = nights;
    return '$range · ${n == 0 ? l.dayTrip : l.tripNightsDays(n, n + 1)}';
  }
}

enum ViewSort { date, recent, most, name }

class _City {
  _City(this.cc, this.country, this.city);
  final String cc;
  final String country;
  final String city;
  final photos = <ViewPhoto>[];
  double get lat => photos.map((p) => p.lat).reduce((a, b) => a + b) / photos.length;
  double get lon => photos.map((p) => p.lon).reduce((a, b) => a + b) / photos.length;
  DateTime get first => photos.first.takenAt;
}

class _Stamp {
  _Stamp(this.cc, this.country);
  final String cc;
  final String country;
  final trips = <ViewTrip>[];

  /// 사용자가 직접 정리한 폴더(이름으로 나라를 알아본 것). 스캔 기간 밖이어도 스탬프가 된다.
  final folders = <FolderStamp>[];
  List<ViewPhoto> get photos => [for (final t in trips) ...t.photos];
  List<String> get cities => {
        for (final t in trips) ...t.cities,
        for (final f in folders)
          if (f.city.isNotEmpty) f.city,
      }.toList();
  Iterable<DateTime> get _starts => [for (final t in trips) t.start, for (final f in folders) f.start];
  Iterable<DateTime> get _ends => [for (final t in trips) t.end, for (final f in folders) f.end];
  DateTime get start => _starts.reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get end => _ends.reduce((a, b) => a.isAfter(b) ? a : b);

  /// 모은 사진 수. 스캔한 사진과 폴더 사진이 겹치면 한 번만 센다.
  int get count => {for (final p in photos) p.id, for (final f in folders) ...f.ids}.length;
}

/// 뷰모드: 세계지도와 정리 결과를 감상하는 화면.
class ViewMode extends StatefulWidget {
  const ViewMode({
    super.key,
    required this.trips,
    required this.store,
    required this.showRoute,
    required this.busy,
    required this.onOrganize,
    required this.onCoverChanged,
    required this.onRouteChanged,
    this.folderStamps = const [],
    this.wide = false,
    this.tab = 0,
    this.onTab,
    this.tabsOutside = false,
  });

  final List<ViewTrip> trips;
  final AppStore? store;
  final bool showRoute;
  final bool busy;
  final VoidCallback onOrganize;
  final void Function(ViewTrip trip, String photoId) onCoverChanged;
  final ValueChanged<bool> onRouteChanged;

  /// 직접 정리한 폴더로 얻은 스탬프(폴더 이름으로 나라를 알아본 것).
  final List<FolderStamp> folderStamps;

  /// 태블릿·펼친 폴드: 탭은 위쪽 헤더가 고르고, 화면은 좌우 두 칸으로.
  final bool wide;
  final int tab;
  final ValueChanged<int>? onTab;

  /// 폰: 아래 탭 바(홈·지도·폴더·스탬프)가 [tab]을 고른다. 이 화면 안의 위쪽 탭 줄은 숨긴다.
  final bool tabsOutside;

  @override
  State<ViewMode> createState() => _ViewModeState();
}

class _ViewModeState extends State<ViewMode> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 4, vsync: this);
  final _mapKey = GlobalKey<PinMapState>();
  String? _country; // 위쪽 나라 칩(없으면 전체)
  ViewSort _sort = ViewSort.date;
  _City? _focusCity;
  String? _focusCountry;
  final _notes = <String, String>{};
  final _stampCovers = <String, String>{};

  /// 지운 스탬프: 나라 → 지울 때 마지막 사진 시각(ms). 그 뒤에 찍은 여행이 생기면 스탬프가 다시 생긴다.
  /// 사진은 건드리지 않고 스탬프 목록에서만 뺀다.
  final _hidden = <String, int>{};

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => setState(() {}));
    _loadExtras();
    widget.store?.setting('view_sort').then((v) {
      if (!mounted || v == null) return;
      setState(() => _sort = ViewSort.values.firstWhere((s) => s.name == v, orElse: () => _sort));
    });
  }

  @override
  void didUpdateWidget(ViewMode old) {
    super.didUpdateWidget(old);
    if (!identical(old.folderStamps, widget.folderStamps)) _loadExtras();
    if (!identical(old.trips, widget.trips)) {
      if (_country != null && !widget.trips.any((t) => t.cc == _country)) _country = null;
      _focusCity = null;
      _focusCountry = null;
      _loadExtras();
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// 여행 메모와 나라 스탬프 표지를 불러온다.
  Future<void> _loadExtras() async {
    final s = widget.store;
    if (s == null) return;
    final h = await s.setting('stamp_hidden');
    if (h != null && h.isNotEmpty) {
      try {
        _hidden
          ..clear()
          ..addAll({for (final e in (jsonDecode(h) as Map<String, dynamic>).entries) e.key: (e.value as num).toInt()});
      } catch (_) {}
    }
    for (final t in widget.trips) {
      final n = await s.note(Scope.visit, ScopeKey.visit(t.visit));
      if (n != null && n.text.trim().isNotEmpty) _notes[ScopeKey.visit(t.visit)] = n.text.trim();
      final c = await s.setting('stamp_cover_${t.cc}');
      if (c != null) _stampCovers[t.cc] = c;
    }
    for (final f in widget.folderStamps) {
      final c = await s.setting('stamp_cover_${f.cc}');
      if (c != null) _stampCovers[f.cc] = c;
    }
    if (mounted) setState(() {});
  }

  // ---------- 고르고 정렬한 데이터 ----------

  List<ViewTrip> get _trips {
    final list = widget.trips.where((t) => _country == null || t.cc == _country).toList();
    switch (_sort) {
      case ViewSort.date:
        list.sort((a, b) => a.start.compareTo(b.start));
      case ViewSort.recent:
        list.sort((a, b) => b.start.compareTo(a.start));
      case ViewSort.most:
        list.sort((a, b) => b.photos.length.compareTo(a.photos.length));
      case ViewSort.name:
        list.sort((a, b) => a.country.compareTo(b.country));
    }
    return list;
  }

  List<ViewPhoto> get _photos {
    final list = [for (final t in widget.trips.where((t) => _country == null || t.cc == _country)) ...t.photos];
    switch (_sort) {
      case ViewSort.date:
        list.sort((a, b) => a.takenAt.compareTo(b.takenAt));
      case ViewSort.recent:
        list.sort((a, b) => b.takenAt.compareTo(a.takenAt));
      case ViewSort.most:
        final n = <String, int>{};
        for (final p in list) {
          n['${p.cc}|${p.city}'] = (n['${p.cc}|${p.city}'] ?? 0) + 1;
        }
        list.sort((a, b) {
          final d = n['${b.cc}|${b.city}']!.compareTo(n['${a.cc}|${a.city}']!);
          return d != 0 ? d : a.takenAt.compareTo(b.takenAt);
        });
      case ViewSort.name:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    return list;
  }

  List<_City> get _cities {
    final map = <String, _City>{};
    final ordered = [for (final t in widget.trips.where((t) => _country == null || t.cc == _country)) ...t.photos]
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    for (final p in ordered) {
      if (p.airport) continue; // 공항 사진은 여행 사진 목록에만, 국내 도시 핀은 만들지 않는다
      final city = (p.city == null || p.city!.isEmpty) ? p.country : p.city!;
      (map['${p.cc}|$city'] ??= _City(p.cc, p.country, city)).photos.add(p);
    }
    final list = map.values.toList();
    switch (_sort) {
      case ViewSort.date:
        list.sort((a, b) => a.first.compareTo(b.first));
      case ViewSort.recent:
        list.sort((a, b) => b.first.compareTo(a.first));
      case ViewSort.most:
        list.sort((a, b) => b.photos.length.compareTo(a.photos.length));
      case ViewSort.name:
        list.sort((a, b) => a.city.compareTo(b.city));
    }
    return list;
  }

  bool _isHidden(String cc, DateTime end) => (_hidden[cc] ?? -1) >= end.millisecondsSinceEpoch;

  List<_Stamp> get _stamps {
    final map = <String, _Stamp>{};
    for (final t in _trips) {
      if (_isHidden(t.cc, t.end)) continue;
      (map[t.cc] ??= _Stamp(t.cc, t.country)).trips.add(t);
    }
    for (final f in widget.folderStamps.where((f) => _country == null || f.cc == _country)) {
      if (_isHidden(f.cc, f.end)) continue;
      (map[f.cc] ??= _Stamp(f.cc, f.country)).folders.add(f);
    }
    final list = map.values.toList();
    switch (_sort) {
      case ViewSort.date:
        list.sort((a, b) => a.start.compareTo(b.start));
      case ViewSort.recent:
        list.sort((a, b) => b.start.compareTo(a.start));
      case ViewSort.most:
        list.sort((a, b) => b.count.compareTo(a.count));
      case ViewSort.name:
        list.sort((a, b) => a.country.compareTo(b.country));
    }
    return list;
  }

  List<MapPinData> _pinsOf(Iterable<_City> cities) => [
        for (final c in cities) MapPinData(c.lat, c.lon, c.city, count: c.photos.length, imageId: c.photos.first.id),
      ];

  /// 지도 말풍선에 넣을 작은 사진.
  Future<Uint8List?> _thumb(String id) async {
    for (final t in widget.trips) {
      for (final p in t.photos) {
        if (p.id == id) return p.asset.thumbnailDataWithSize(const ThumbnailSize.square(240));
      }
    }
    return null;
  }

  // ---------- 동작 ----------

  void _pickCountry(String? cc) {
    setState(() {
      _country = cc;
      _focusCity = null;
      _focusCountry = cc;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _mapKey.currentState?.fit(_pinsOf(_cities)));
  }

  void _goCity(_City c) {
    setState(() {
      _focusCity = c;
      _focusCountry = null;
    });
    _mapKey.currentState?.flyTo(c.lat, c.lon, zoom: 9);
  }

  void _goCountry(String cc) {
    setState(() {
      _focusCountry = cc;
      _focusCity = null;
    });
    _mapKey.currentState?.fit(_pinsOf(_cities.where((c) => c.cc == cc)));
  }

  void _openStamp(_Stamp s) {
    // 폴더로만 얻은 스탬프는 지도에 찍을 위치가 없으니 그 폴더 사진을 연다.
    if (s.trips.isEmpty) {
      _openFolderStamp(s);
      return;
    }
    if (widget.wide) {
      widget.onTab?.call(0);
      setState(() {
        _focusCountry = s.cc;
        _focusCity = null;
      });
      // 지도가 새로 그려진 다음 그 나라로 맞춘다.
      Future.delayed(const Duration(milliseconds: 600), () {
        if (mounted) _mapKey.currentState?.fit(_pinsOf(_cities.where((c) => c.cc == s.cc)));
      });
      return;
    }
    if (widget.tabsOutside) {
      widget.onTab?.call(0);
    } else {
      _tabs.animateTo(0);
    }
    _goCountry(s.cc);
  }

  Future<void> _openFolderStamp(_Stamp s) async {
    final assets = <AssetEntity>[];
    final captions = <String>[];
    for (final f in s.folders) {
      final n = await f.path.assetCountAsync;
      for (final a in await f.path.getAssetListRange(start: 0, end: n > 500 ? 500 : n)) {
        assets.add(a);
        captions.add('${flagEmoji(s.cc)} ${f.name} · ${_ymd(a.createDateTime)}');
      }
    }
    if (assets.isEmpty || !mounted) return;
    await PhotoViewer.open(context, assets, captions, 0);
  }

  Future<void> _setSort(ViewSort? s) async {
    if (s == null) return;
    setState(() => _sort = s);
    await widget.store?.setSetting('view_sort', s.name);
  }

  String _ymd(DateTime d) => '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

  String _caption(ViewPhoto p) =>
      '${flagEmoji(p.cc)} ${p.city ?? p.country} · ${_ymd(p.takenAt)}';

  void _view(List<ViewPhoto> list, int i) =>
      PhotoViewer.open(context, [for (final p in list) p.asset], [for (final p in list) _caption(p)], i);

  /// 폴더 하나의 사진·동영상 목록 화면(누르면 크게 보기·재생, 옆으로 넘기기).
  void _openFolder(String title, List<ViewPhoto> list) {
    final sorted = [...list]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    FolderPhotosPage.open(context, title, [for (final p in sorted) p.asset], [for (final p in sorted) _caption(p)]);
  }

  Future<void> _editNote(ViewTrip t, AppLocalizations l) async {
    final s = widget.store;
    if (s == null) return;
    final key = ScopeKey.visit(t.visit);
    final ctrl = TextEditingController(text: _notes[key] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.tripNote),
        content: TextField(controller: ctrl, maxLines: 4, autofocus: true, decoration: InputDecoration(hintText: l.noteHint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.save)),
        ],
      ),
    );
    if (ok != true) return;
    await s.setNote(Scope.visit, key, ctrl.text);
    setState(() {
      final text = ctrl.text.trim();
      if (text.isEmpty) {
        _notes.remove(key);
      } else {
        _notes[key] = text;
      }
    });
  }

  Future<String?> _pickCover(List<ViewPhoto> photos, String? current, AppLocalizations l) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SizedBox(
          height: MediaQuery.of(c).size.height * 0.6,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(l.coverPick, style: Theme.of(c).textTheme.titleMedium),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8),
                itemCount: photos.length,
                itemBuilder: (c, i) => GestureDetector(
                  onTap: () => Navigator.pop(c, photos[i].id),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: photos[i].id == current ? Border.all(color: Pin.accent, width: 3) : null,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: AssetThumb(photos[i].asset, quality: 300),
                  ),
                ),
              ),
            ),
          ]),
        ),
      );

  // ---------- 화면 ----------

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    if (widget.trips.isEmpty && widget.folderStamps.isEmpty) return _empty(l);
    final countries = <String, String>{};
    for (final t in [...widget.trips]..sort((a, b) => a.start.compareTo(b.start))) {
      countries.putIfAbsent(t.cc, () => t.country);
    }
    for (final f in [...widget.folderStamps]..sort((a, b) => a.start.compareTo(b.start))) {
      countries.putIfAbsent(f.cc, () => f.country);
    }
    if (widget.wide) return _wideBody(l, countries);
    return Column(children: [
      // 나라 칩
      SizedBox(
        height: 54,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          children: [
            _chip(l.filterAll, _country == null, () => _pickCountry(null)),
            for (final e in countries.entries)
              _chip('${flagEmoji(e.key)} ${e.value}', _country == e.key, () => _pickCountry(e.key)),
          ],
        ),
      ),
      // 정렬: 오른쪽 알약
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
          child: _sortPill(l),
        ),
      ),
      if (!widget.tabsOutside)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TabBar(
          controller: _tabs,
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorWeight: 3,
          labelPadding: const EdgeInsets.symmetric(horizontal: 2),
          tabs: [
            Tab(child: FittedBox(child: Text(l.tabMap))),
            Tab(child: FittedBox(child: Text(l.tabFolders))),
            Tab(child: FittedBox(child: Text(l.tabStamps))),
            Tab(child: FittedBox(child: Text(l.tabPhotos))),
          ],
        ),
      ),
      if (widget.busy) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: IndexedStack(index: widget.tabsOutside ? widget.tab.clamp(0, 3) : _tabs.index, children: [
          _mapTab(l),
          _foldersTab(l),
          _stampsTab(l),
          _photosTab(l),
        ]),
      ),
    ]);
  }


  /// 정렬 고르기(오른쪽 알약).
  Widget _sortPill(AppLocalizations l) => Container(
        padding: const EdgeInsets.only(left: 16, right: 8),
        decoration: BoxDecoration(
          color: Pin.card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Pin.glassLine),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<ViewSort>(
            value: _sort,
            isDense: true,
            padding: const EdgeInsets.symmetric(vertical: 10),
            borderRadius: BorderRadius.circular(16),
            dropdownColor: Pin.card,
            icon: Icon(Icons.arrow_drop_down, color: Pin.text, size: 22),
            style: TextStyle(color: Pin.text, fontWeight: FontWeight.w700, fontSize: 13.5, fontFamily: 'Pretendard'),
            items: [
              DropdownMenuItem(value: ViewSort.date, child: Text(l.sortDate)),
              DropdownMenuItem(value: ViewSort.recent, child: Text(l.sortRecent)),
              DropdownMenuItem(value: ViewSort.most, child: Text(l.sortMost)),
              DropdownMenuItem(value: ViewSort.name, child: Text(l.sortName)),
            ],
            onChanged: _setSort,
          ),
        ),
      );

  // ---------- 넓은 화면(태블릿·펼친 폴드) ----------

  /// 좌우 두 칸. 지도·폴더·사진 탭은 왼쪽에 여행 목록, 나라 스탬프 탭은 왼쪽에 스탬프와 오른쪽에 폴더 나무.
  Widget _wideBody(AppLocalizations l, Map<String, String> countries) {
    final w = MediaQuery.sizeOf(context).width;
    final tab = widget.tab.clamp(0, 3);
    final leftW = (w * (tab == 2 ? 0.46 : 0.37)).clamp(300.0, tab == 2 ? 520.0 : 440.0).toDouble();
    final Widget left;
    final Widget right;
    switch (tab) {
      case 0:
        left = _wideLeft(l, countries, withCities: true);
        right = LayoutBuilder(builder: (c, box) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _map(l, (box.maxHeight - 80).clamp(240.0, 2000.0).toDouble()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
              child: Text(l.mapZoomHint, maxLines: 3, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.5)),
            ),
          ]);
        });
      case 1:
        left = _wideLeft(l, countries);
        right = _foldersTab(l);
      case 2:
        left = _stampsTab(l, cols: 1, route: false);
        right = _foldersTab(l);
      default:
        left = _wideLeft(l, countries);
        right = _photosTab(l, cols: w - leftW > 760 ? 4 : 3);
    }
    return Column(children: [
      if (widget.busy) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: leftW, child: left),
          VerticalDivider(width: 1, thickness: 1, color: Pin.line),
          Expanded(child: right),
        ]),
      ),
    ]);
  }

  /// 왼쪽 칸: 나라 칩 + 정렬, 지도에 기록된 앨범(여행), 지도 탭이면 도시 목록.
  Widget _wideLeft(AppLocalizations l, Map<String, String> countries, {bool withCities = false}) {
    final trips = _trips;
    final cities = _cities;
    final raw = _focusCity?.photos ??
        (_focusCountry == null ? null : [for (final c in cities.where((c) => c.cc == _focusCountry)) ...c.photos]);
    final shown = (!withCities || raw == null || raw.isEmpty) ? null : raw;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _chip(l.filterAll, _country == null, () => _pickCountry(null)),
                  for (final e in countries.entries)
                    _chip('${flagEmoji(e.key)} ${e.value}', _country == e.key, () => _pickCountry(e.key)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _sortPill(l),
        ]),
      ),
      Divider(height: 1, indent: 20, endIndent: 20, color: Pin.line),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
              child: Text(l.wideAlbums, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            ),
            for (final t in trips) ...[
              _tripTile(t, l),
              const SizedBox(height: 12),
            ],
            if (withCities) ...[
              if (shown != null) ...[
                const SizedBox(height: 4),
                _focusHeader(l, shown),
                _grid(shown.take(12).toList(), all: shown, cols: 3),
                if (shown.length > 12)
                  Align(
                    alignment: Alignment.center,
                    child: TextButton(onPressed: () => _view(shown, 12), child: Text(l.seeAll(shown.length))),
                  ),
                const SizedBox(height: 8),
              ],
              Card(
                margin: EdgeInsets.zero,
                child: Column(children: [
                  for (var i = 0; i < cities.length; i++) ...[
                    if (i > 0) Divider(height: 1, indent: 60, color: Pin.line),
                    _cityRow(cities[i], l),
                  ],
                ]),
              ),
            ],
          ],
        ),
      ),
    ]);
  }

  /// 왼쪽 칸의 여행 한 줄: 표지 사진, 이름, 기간, 장수.
  Widget _tripTile(ViewTrip t, AppLocalizations l) {
    final cover = t.photos.firstWhere((p) => p.id == t.coverId, orElse: () => t.photos.first);
    final route = t.route;
    final on = _focusCountry == t.cc && _focusCity == null;
    return Material(
      color: on ? Pin.cardHi : Pin.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          if (widget.tab == 0) {
            _goCountry(t.cc);
          } else {
            _pickCountry(t.cc);
          }
        },
        child: DashedCard(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
          color: Colors.transparent,
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(width: 76, height: 76, child: AssetThumb(cover.asset, quality: 300)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.tripCardTitle('${t.start.year}', t.country),
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
                const SizedBox(height: 4),
                Text(t.dateLine(l),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Pin.sub, fontSize: 13)),
                if (route.isNotEmpty)
                  Text(route,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Pin.text, fontSize: 13, fontWeight: FontWeight.w600)),
                Text('${route.isEmpty ? '' : '${l.tripCityCount(t.cities.length)} · '}${l.tripPhotoCount(t.photos.length)}',
                    style: TextStyle(color: Pin.sub, fontSize: 12.5)),
              ]),
            ),
            Icon(Icons.chevron_right, color: Pin.sub),
          ]),
        ),
      ),
    );
  }

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: PillChip(label: label, selected: on, outline: false, onTap: onTap),
      );

  Widget _empty(AppLocalizations l) => ListView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        children: [
          Center(
            child: Image.asset('assets/logo.png',
                width: 96, height: 96, errorBuilder: (_, __, ___) => const Text('🗺️', style: TextStyle(fontSize: 56))),
          ),
          const SizedBox(height: 16),
          Text(widget.busy ? l.viewLoading : l.viewEmptyTitle,
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 10),
          if (widget.busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 48, vertical: 8),
              child: LinearProgressIndicator(minHeight: 6, borderRadius: BorderRadius.all(Radius.circular(6))),
            )
          else ...[
            Text(l.viewEmptySub,
                textAlign: TextAlign.center, style: TextStyle(color: Pin.sub, fontSize: 15, height: 1.55)),
            const SizedBox(height: 28),
            Center(
              child: SizedBox(
                width: 240,
                child: PinButton(icon: Icons.photo_library_outlined, label: l.viewEmptyButton, onPressed: widget.onOrganize),
              ),
            ),
          ],
        ],
      );

  List<MapPinData> get _route => widget.showRoute
      ? [
          for (final p in [for (final t in widget.trips.where((t) => _country == null || t.cc == _country)) ...t.photos]
            ..sort((a, b) => a.takenAt.compareTo(b.takenAt)))
            MapPinData(p.lat, p.lon, ''),
        ]
      : const <MapPinData>[];

  Widget _map(AppLocalizations l, double height, {List<_City>? cities, List<MapPinData>? route}) => PinMap(
        key: _mapKey,
        pins: _pinsOf(cities ?? _cities),
        route: route ?? _route,
        lang: Localizations.localeOf(context).languageCode,
        offlineText: l.mapOffline,
        height: height,
        thumb: _thumb,
      );

  // 지도 앨범
  Widget _mapTab(AppLocalizations l) {
    final cities = _cities;
    final route = _route;
    final raw = _focusCity?.photos ??
        (_focusCountry == null ? null : [for (final c in cities.where((c) => c.cc == _focusCountry)) ...c.photos]);
    final shown = (raw == null || raw.isEmpty) ? null : raw;
    final countryCount = cities.map((c) => c.cc).toSet().length;
    final photoCount = cities.fold<int>(0, (n, c) => n + c.photos.length);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        _map(l, MediaQuery.of(context).size.height * 0.42, cities: cities, route: route),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
          child: Text(l.mapZoomHint, style: TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.5)),
        ),
        Row(children: [
          _stat('${l.mapCountries} $countryCount'),
          _stat('${l.mapCities} ${cities.length}'),
          _stat('${l.mapPhotos} $photoCount'),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          child: Text(l.mapCityHint, style: TextStyle(color: Pin.sub, fontSize: 13)),
        ),
        if (shown != null) ...[
          _focusHeader(l, shown),
          _grid(shown.take(24).toList(), all: shown),
          if (shown.length > 24)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => _view(shown, 24),
                child: Text(l.seeAll(shown.length)),
              ),
            ),
          const SizedBox(height: 12),
        ],
        Card(
          child: Column(children: [
            for (var i = 0; i < cities.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 60, color: Pin.line),
              _cityRow(cities[i], l),
            ],
          ]),
        ),
      ],
    );
  }

  Widget _stat(String text) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: DecoratedBox(
          decoration: BoxDecoration(color: Pin.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: Pin.line)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ),
      );

  Widget _focusHeader(AppLocalizations l, List<ViewPhoto> shown) {
    final c = _focusCity;
    final title = c != null
        ? '${flagEmoji(c.cc)} ${c.city}'
        : '${flagEmoji(_focusCountry!)} ${shown.first.country}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 8),
      child: Row(children: [
        Expanded(
          child: Text.rich(TextSpan(children: [
            TextSpan(text: title, style: Theme.of(context).textTheme.titleLarge),
            TextSpan(text: '  ${l.previewCount(shown.length)}', style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w700)),
          ])),
        ),
        IconButton(
          icon: Icon(Icons.close, color: Pin.sub),
          onPressed: () {
            setState(() {
              _focusCity = null;
              _focusCountry = null;
            });
            _mapKey.currentState?.fit(_pinsOf(_cities));
          },
        ),
      ]),
    );
  }

  Widget _cityRow(_City c, AppLocalizations l) {
    final on = identical(_focusCity, c) || (_focusCity?.city == c.city && _focusCity?.cc == c.cc);
    return InkWell(
      onTap: () => _goCity(c),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(children: [
          SizedBox(width: 32, child: Text(flagEmoji(c.cc), style: const TextStyle(fontSize: 24))),
          const SizedBox(width: 12),
          Expanded(
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
              Text(c.city,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: on ? Pin.accentDeep : Pin.text)),
              GestureDetector(
                onTap: () => _goCountry(c.cc),
                child: Text(c.country, style: TextStyle(fontSize: 13.5, color: Pin.sub)),
              ),
            ]),
          ),
          Text(l.previewCount(c.photos.length),
              style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 14)),
        ]),
      ),
    );
  }

  Widget _grid(List<ViewPhoto> photos, {required List<ViewPhoto> all, int? cols}) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols ?? (MediaQuery.of(context).size.width > 700 ? 4 : 2),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: photos.length,
        itemBuilder: (c, i) => GestureDetector(
          onTap: () => _view(all, all.indexOf(photos[i])),
          child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AssetThumb(photos[i].asset, quality: 500)),
        ),
      );

  // 폴더 미리보기: 여행마다 점선 카드 안에 폴더 나무(여행 > 나라 > 도시)와 항공 우표.
  Widget _foldersTab(AppLocalizations l) {
    final trips = _trips;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        for (final t in trips) ...[
          _folderCard(t, l),
          const SizedBox(height: 14),
        ],
        _routeRow(l),
      ],
    );
  }

  /// 이동 경로 켜기/끄기(스킨 색 스위치).
  Widget _routeRow(AppLocalizations l) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 0, 0),
        child: Row(children: [
          Icon(Icons.route_outlined, color: Pin.accentDeep, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(l.routeTitle, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
          Switch(value: widget.showRoute, onChanged: widget.onRouteChanged),
        ]),
      );

  Widget _folderCard(ViewTrip t, AppLocalizations l) {
    final note = _notes[ScopeKey.visit(t.visit)];
    final cover = t.photos.firstWhere((p) => p.id == t.coverId, orElse: () => t.photos.first);
    final route = t.route;
    final byCity = <String, List<ViewPhoto>>{};
    for (final p in t.photos) {
      final c = (p.city == null || p.city!.isEmpty) ? t.country : p.city!;
      (byCity[c] ??= []).add(p);
    }
    Widget tag(String text, {Color? color}) => DecoratedBox(
          decoration: BoxDecoration(
            color: color ?? Pin.cardHi,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Pin.edge.withValues(alpha: 0.7)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
          ),
        );
    Widget count(int n) => DecoratedBox(
          decoration: BoxDecoration(color: Pin.mintSoft, borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(l.previewCount(n),
                style: const TextStyle(color: Pin.mint, fontSize: 13, fontWeight: FontWeight.w800)),
          ),
        );
    Widget pill(String text) => DecoratedBox(
          decoration: BoxDecoration(
            color: Pin.cardHi,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Pin.edge.withValues(alpha: 0.7)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            child: Text(text, style: TextStyle(color: Pin.sub, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        );
    // 나무 줄: 왼쪽에 점선 가지
    Widget branch(Widget child, {double indent = 0}) => Padding(
          padding: EdgeInsets.only(left: indent, top: 10),
          child: Row(children: [
            Text('└', style: TextStyle(color: Pin.edge, fontSize: 18, height: 1)),
            const SizedBox(width: 8),
            Flexible(child: child),
          ]),
        );

    return DashedCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 16),
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // 표지 사진과 장수
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _view(t.photos, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 180,
                width: double.infinity,
                child: Stack(fit: StackFit.expand, children: [
                  AssetThumb(cover.asset, quality: 500),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(20)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: Text(l.tripPhotoCount(t.photos.length),
                            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _view(t.photos, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('📁', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.folderTreeTitle(t.start.year.toString(), t.country),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 3),
                  Text(t.dateLine(l), style: TextStyle(color: Pin.sub, fontSize: 13)),
                  if (route.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(route, style: TextStyle(color: Pin.text, fontSize: 14.5, fontWeight: FontWeight.w700, height: 1.35)),
                  ],
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if (route.isNotEmpty) pill(l.tripCityCount(t.cities.length)),
                    pill(l.tripPhotoCount(t.photos.length)),
                  ]),
                ]),
              ),
            ]),
          ),
          branch(tag('${flagEmoji(t.cc)} ${t.country}'), indent: 10),
          for (final e in byCity.entries)
            branch(
              InkWell(
                key: ValueKey('city-folder-${e.key}'),
                borderRadius: BorderRadius.circular(20),
                onTap: () => _openFolder(e.key, e.value),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: tag('📁 ${e.key}', color: Pin.button2)),
                  const SizedBox(width: 8),
                  count(e.value.length),
                ]),
              ),
              indent: 40,
            ),
          if (t.folders.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(l.galleryFolder, style: TextStyle(color: Pin.sub, fontSize: 12.5)),
            const SizedBox(height: 4),
            for (final f in _merged(t.folders).entries.take(4))
              InkWell(
                borderRadius: BorderRadius.circular(8),
                // 갤러리에 생길 폴더: 이름에 들어간 도시의 사진을 보여 준다(도시를 못 찾으면 이 여행 사진 전부).
                onTap: () {
                  final city = byCity.keys.where((c) => c.isNotEmpty && f.key.contains(c)).fold<String?>(
                      null, (best, c) => best == null || c.length > best.length ? c : best);
                  _openFolder(f.key, city == null ? t.photos : byCity[city]!);
                },
                child: Padding(
                  padding: const EdgeInsets.only(right: 96, top: 4, bottom: 4),
                  child: Text('📁 ${f.key}  ·  ${l.previewCount(f.value)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: Pin.accentDeep, fontWeight: FontWeight.w600)),
                ),
              ),
          ],
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _editNote(t, l),
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(right: 88),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(color: Pin.navy, borderRadius: BorderRadius.circular(14)),
              child: Text(
                note == null ? '💭  ${l.memoAdd}' : '💭  $note',
                style: TextStyle(
                  color: note == null ? Pin.sub : Pin.text,
                  fontSize: 14,
                  height: 1.5,
                  fontStyle: note == null ? FontStyle.normal : FontStyle.italic,
                ),
              ),
            ),
          ),
        ]),
        const Positioned(right: 0, bottom: 0, child: AirmailMark()),
      ]),
    );
  }

  /// 같은 폴더로 가는 도시는 한 줄로.
  Map<String, int> _merged(List<FolderEntry> folders) {
    final m = <String, int>{};
    for (final f in folders) {
      final k = f.segments.join(' / ');
      m[k] = (m[k] ?? 0) + f.count;
    }
    return m;
  }

  Future<void> _saveHidden() async => widget.store?.setSetting('stamp_hidden', jsonEncode(_hidden));

  Future<bool> _ask(String title, String body, String ok, AppLocalizations l) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body, style: const TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.stampCancel)),
          FilledButton(key: const ValueKey('stamp-delete-ok'), onPressed: () => Navigator.pop(c, true), child: Text(ok)),
        ],
      ),
    );
    return go == true;
  }

  /// 스탬프 하나 지우기(확인 후). 사진은 그대로. 지운 바로 뒤에 '되돌리기'를 누를 수 있다.
  Future<void> _deleteStamp(_Stamp s, AppLocalizations l) async {
    if (!await _ask(l.stampDeleteTitle(s.country), l.stampDeleteBody, l.stampDeleteOk, l)) return;
    final before = _hidden[s.cc];
    setState(() => _hidden[s.cc] = s.end.millisecondsSinceEpoch);
    await _saveHidden();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(l.stampDeleted(s.country)),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          key: const ValueKey('stamp-undo'),
          label: l.stampUndo,
          onPressed: () async {
            setState(() => before == null ? _hidden.remove(s.cc) : _hidden[s.cc] = before);
            await _saveHidden();
          },
        ),
      ));
  }

  /// 지금 지워져 있는 스탬프(나라 코드 → 나라 이름). 그 뒤에 새 여행이 생긴 나라는 이미 다시 보이므로 빠진다.
  Map<String, String> get _hiddenNow {
    final m = <String, String>{};
    for (final t in _trips) {
      if (_isHidden(t.cc, t.end)) m[t.cc] = t.country;
    }
    for (final f in widget.folderStamps) {
      if (_isHidden(f.cc, f.end)) m[f.cc] = f.country;
    }
    for (final s in _stamps) {
      m.remove(s.cc); // 새 여행으로 이미 다시 보이는 나라
    }
    return m;
  }

  Future<void> _restoreOne(String cc) async {
    setState(() => _hidden.remove(cc));
    await _saveHidden();
  }

  /// 지운 스탬프 목록: 나라마다 되살리기, 또는 모두 되살리기.
  Future<void> _openHidden(AppLocalizations l) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final hidden = _hiddenNow.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
        return SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(l.stampHiddenTitle(hidden.length), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            for (final e in hidden)
              ListTile(
                leading: Text(flagEmoji(e.key), style: const TextStyle(fontSize: 22)),
                title: Text(e.value, style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: TextButton(
                  key: ValueKey('stamp-restore-${e.key}'),
                  onPressed: () async {
                    await _restoreOne(e.key);
                    if (_hiddenNow.isEmpty && c.mounted) {
                      Navigator.pop(c);
                    } else {
                      set(() {});
                    }
                  },
                  child: Text(l.stampRestoreOne),
                ),
              ),
            if (hidden.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: FilledButton.icon(
                  key: const ValueKey('stamp-restore-all'),
                  onPressed: () async {
                    await _restoreStamps();
                    if (c.mounted) Navigator.pop(c);
                  },
                  icon: const Icon(Icons.undo, size: 18),
                  label: Text(l.stampRestoreAll),
                ),
              ),
          ]),
        );
      }),
    );
  }

  /// 지금 보이는 스탬프를 모두 지우기(확인 후). 사진은 그대로, 다음 여행부터 다시 모은다.
  Future<void> _resetStamps(AppLocalizations l) async {
    final all = _stamps;
    if (all.isEmpty) return;
    if (!await _ask(l.stampResetTitle, l.stampResetBody(all.length), l.stampDeleteOk, l)) return;
    setState(() {
      for (final s in all) {
        _hidden[s.cc] = s.end.millisecondsSinceEpoch;
      }
    });
    await _saveHidden();
  }

  Future<void> _restoreStamps() async {
    setState(_hidden.clear);
    await _saveHidden();
  }

  // 나라 스탬프: 톱니 우표 카드 + 큰 사진 + TRAVEL MEMORIES 소인.
  Widget _stampsTab(AppLocalizations l, {int? cols, bool route = true}) {
    final stamps = _stamps;
    final wide = MediaQuery.of(context).size.width > 700;
    return ListView(
      key: ValueKey('stamps-list-${cols ?? 0}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 10),
          child: Row(children: [
            Expanded(child: Text(l.stampHint, style: TextStyle(color: Pin.sub, fontSize: 13))),
            if (stamps.isNotEmpty)
              TextButton.icon(
                key: const ValueKey('stamp-reset'),
                onPressed: () => _resetStamps(l),
                icon: const Icon(Icons.restart_alt, size: 18),
                label: Text(l.stampReset),
              ),
          ]),
        ),
        if (_hiddenNow.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('stamp-restore'),
                onPressed: () => _openHidden(l),
                icon: const Icon(Icons.undo, size: 18),
                label: Text(l.stampRestoreN(_hiddenNow.length)),
              ),
            ),
          ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols ?? (wide ? 2 : 1),
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            mainAxisExtent: 360,
          ),
          itemCount: stamps.length,
          itemBuilder: (c, i) => _stampCard(stamps[i], l),
        ),
        if (route) ...[
          const SizedBox(height: 14),
          _routeRow(l),
        ],
      ],
    );
  }

  Widget _stampCard(_Stamp s, AppLocalizations l) {
    final photos = s.photos;
    final coverId = _stampCovers[s.cc] ?? s.trips.firstOrNull?.coverId;
    final cover = photos.where((p) => p.id == coverId).firstOrNull?.asset ??
        s.folders.where((f) => f.cover.id == coverId).firstOrNull?.cover ??
        photos.firstOrNull?.asset ??
        s.folders.first.cover;
    final city = s.cities.isEmpty ? s.country : s.cities.join(' · ');
    final dateLabel = '${s.start.year}.${s.start.month.toString().padLeft(2, '0')}';
    Future<void> changeCover() async {
      if (photos.isEmpty) return; // 폴더로만 얻은 스탬프는 폴더 첫 사진이 대표
      final id = await _pickCover(photos, coverId, l);
      if (id == null) return;
      setState(() => _stampCovers[s.cc] = id);
      await widget.store?.setSetting('stamp_cover_${s.cc}', id);
    }

    return StampBox(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
            GestureDetector(
              onTap: () => _openStamp(s),
              onLongPress: changeCover,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AssetThumb(cover, quality: 900),
              ),
            ),
            // 오른쪽 위 소인(가운데를 누르면 대표 사진 바꾸기)
            Positioned(
              right: -6,
              top: -6,
              child: Tooltip(
                message: l.changeCover,
                child: GestureDetector(
                  onTap: changeCover,
                  child: Container(
                    decoration: BoxDecoration(color: Pin.paper.withValues(alpha: 0.9), shape: BoxShape.circle),
                    child: Postmark(
                      size: 78,
                      date: dateLabel,
                      child: const Icon(Icons.photo_outlined, size: 20, color: Color(0xCC6E5B4B)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Pin.paper.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Pin.glassLine),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  child: Text('${flagEmoji(s.cc)} ${s.country}',
                      style: TextStyle(color: Pin.text, fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ),
            ),
          ]),
        ),
        InkWell(
          onTap: () => _openStamp(s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(city,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 4),
                  Text('${_ymd(s.start)} ~ ${_ymd(s.end)}', style: TextStyle(color: Pin.sub, fontSize: 13)),
                ]),
              ),
              DecoratedBox(
                decoration: BoxDecoration(color: Pin.mintSoft, borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Text(l.stampCollected(s.count),
                      style: const TextStyle(color: Pin.mint, fontSize: 12.5, fontWeight: FontWeight.w800)),
                ),
              ),
              PopupMenuButton<int>(
                key: ValueKey('stamp-menu-${s.cc}'),
                tooltip: l.stampMore,
                icon: Icon(Icons.more_vert, color: Pin.sub),
                onSelected: (v) => v == 0 ? changeCover() : _deleteStamp(s, l),
                itemBuilder: (c) => [
                  if (photos.isNotEmpty) PopupMenuItem(value: 0, child: Text(l.changeCover)),
                  PopupMenuItem(value: 1, child: Text(l.stampDelete)),
                ],
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  // 사진 목록
  Widget _photosTab(AppLocalizations l, {int? cols}) {
    final photos = _photos;
    final wide = MediaQuery.of(context).size.width > 700;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols ?? (wide ? 4 : 2),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.7,
      ),
      itemCount: photos.length,
      itemBuilder: (c, i) {
        final p = photos[i];
        return GestureDetector(
          onTap: () => _view(photos, i),
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: Stack(fit: StackFit.expand, children: [
                  AssetThumb(p.asset, quality: 500),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Pin.paper.withValues(alpha: 0.95),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Pin.glassLine),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text('${flagEmoji(p.cc)} ${p.city ?? p.country}',
                            style: TextStyle(color: Pin.text, fontWeight: FontWeight.w800, fontSize: 12)),
                      ),
                    ),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Expanded(
                      child: Text(_ymd(p.takenAt), style: TextStyle(color: Pin.sub, fontSize: 12)),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(color: Pin.mintSoft, borderRadius: BorderRadius.circular(8)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(l.gpsBadge,
                            style: const TextStyle(color: Pin.mint, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ]),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}
