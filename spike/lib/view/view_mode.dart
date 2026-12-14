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
  });
  final AssetEntity asset;
  final DateTime takenAt;
  final String name;
  final double lat;
  final double lon;
  final String cc;
  final String country;
  final String? city;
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
      final c = p.city;
      if (c != null && c.isNotEmpty && !seen.contains(c)) seen.add(c);
    }
    return seen;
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
  List<ViewPhoto> get photos => [for (final t in trips) ...t.photos];
  List<String> get cities => {for (final t in trips) ...t.cities}.toList();
  DateTime get start => trips.map((t) => t.start).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get end => trips.map((t) => t.end).reduce((a, b) => a.isAfter(b) ? a : b);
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
  });

  final List<ViewTrip> trips;
  final AppStore? store;
  final bool showRoute;
  final bool busy;
  final VoidCallback onOrganize;
  final void Function(ViewTrip trip, String photoId) onCoverChanged;
  final ValueChanged<bool> onRouteChanged;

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
    for (final t in widget.trips) {
      final n = await s.note(Scope.visit, ScopeKey.visit(t.visit));
      if (n != null && n.text.trim().isNotEmpty) _notes[ScopeKey.visit(t.visit)] = n.text.trim();
      final c = await s.setting('stamp_cover_${t.cc}');
      if (c != null) _stampCovers[t.cc] = c;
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

  List<_Stamp> get _stamps {
    final map = <String, _Stamp>{};
    for (final t in _trips) {
      (map[t.cc] ??= _Stamp(t.cc, t.country)).trips.add(t);
    }
    return map.values.toList();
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
    _tabs.animateTo(0);
    _goCountry(s.cc);
  }

  Future<void> _setSort(ViewSort? s) async {
    if (s == null) return;
    setState(() => _sort = s);
    await widget.store?.setSetting('view_sort', s.name);
  }

  String _ymd(DateTime d) => '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';
  String _md(DateTime d) => '${d.month}.${d.day}';

  String _caption(ViewPhoto p) =>
      '${flagEmoji(p.cc)} ${p.city ?? p.country} · ${_ymd(p.takenAt)}';

  void _view(List<ViewPhoto> list, int i) =>
      PhotoViewer.open(context, [for (final p in list) p.asset], [for (final p in list) _caption(p)], i);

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
                      border: photos[i].id == current ? Border.all(color: Pin.sky, width: 3) : null,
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
    if (widget.trips.isEmpty) return _empty(l);
    final countries = <String, String>{};
    for (final t in [...widget.trips]..sort((a, b) => a.start.compareTo(b.start))) {
      countries.putIfAbsent(t.cc, () => t.country);
    }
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
          child: Container(
            padding: const EdgeInsets.only(left: 16, right: 8),
            decoration: BoxDecoration(
              color: Pin.cardHi,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Pin.line),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ViewSort>(
                value: _sort,
                isDense: true,
                padding: const EdgeInsets.symmetric(vertical: 10),
                borderRadius: BorderRadius.circular(16),
                dropdownColor: Pin.cardHi,
                icon: const Icon(Icons.arrow_drop_down, color: Pin.text, size: 22),
                style: const TextStyle(color: Pin.text, fontWeight: FontWeight.w700, fontSize: 13.5, fontFamily: 'Pretendard'),
                items: [
                  DropdownMenuItem(value: ViewSort.date, child: Text(l.sortDate)),
                  DropdownMenuItem(value: ViewSort.recent, child: Text(l.sortRecent)),
                  DropdownMenuItem(value: ViewSort.most, child: Text(l.sortMost)),
                  DropdownMenuItem(value: ViewSort.name, child: Text(l.sortName)),
                ],
                onChanged: _setSort,
              ),
            ),
          ),
        ),
      ),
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
        child: IndexedStack(index: _tabs.index, children: [
          _mapTab(l),
          _foldersTab(l),
          _stampsTab(l),
          _photosTab(l),
        ]),
      ),
    ]);
  }

  Widget _chip(String label, bool on, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: PillChip(label: label, selected: on, onTap: onTap),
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
                textAlign: TextAlign.center, style: const TextStyle(color: Pin.sub, fontSize: 15, height: 1.55)),
            const SizedBox(height: 28),
            Center(
              child: SizedBox(
                width: 240,
                child: GradientButton(icon: Icons.photo_library_outlined, label: l.viewEmptyButton, onPressed: widget.onOrganize),
              ),
            ),
          ],
        ],
      );

  // 지도 앨범
  Widget _mapTab(AppLocalizations l) {
    final cities = _cities;
    final route = widget.showRoute
        ? [
            for (final p in [for (final t in widget.trips.where((t) => _country == null || t.cc == _country)) ...t.photos]
              ..sort((a, b) => a.takenAt.compareTo(b.takenAt)))
              MapPinData(p.lat, p.lon, ''),
          ]
        : const <MapPinData>[];
    final raw = _focusCity?.photos ??
        (_focusCountry == null ? null : [for (final c in cities.where((c) => c.cc == _focusCountry)) ...c.photos]);
    final shown = (raw == null || raw.isEmpty) ? null : raw;
    final countryCount = cities.map((c) => c.cc).toSet().length;
    final photoCount = cities.fold<int>(0, (n, c) => n + c.photos.length);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        PinMap(
          key: _mapKey,
          pins: _pinsOf(cities),
          route: route,
          lang: Localizations.localeOf(context).languageCode,
          offlineText: l.mapOffline,
          height: MediaQuery.of(context).size.height * 0.42,
          thumb: _thumb,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 12),
          child: Text(l.mapZoomHint, style: const TextStyle(color: Pin.sub, fontSize: 12.5, height: 1.5)),
        ),
        Row(children: [
          _stat('${l.mapCountries} $countryCount'),
          _stat('${l.mapCities} ${cities.length}'),
          _stat('${l.mapPhotos} $photoCount'),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          child: Text(l.mapCityHint, style: const TextStyle(color: Pin.sub, fontSize: 13)),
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
              if (i > 0) const Divider(height: 1, indent: 60, color: Pin.line),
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
            TextSpan(text: '  ${l.previewCount(shown.length)}', style: const TextStyle(color: Pin.skyText, fontWeight: FontWeight.w700)),
          ])),
        ),
        IconButton(
          icon: const Icon(Icons.close, color: Pin.sub),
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
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: on ? Pin.skyText : Pin.text)),
              GestureDetector(
                onTap: () => _goCountry(c.cc),
                child: Text(c.country, style: const TextStyle(fontSize: 13.5, color: Pin.sub)),
              ),
            ]),
          ),
          Text(l.previewCount(c.photos.length),
              style: const TextStyle(color: Pin.skyText, fontWeight: FontWeight.w800, fontSize: 14)),
        ]),
      ),
    );
  }

  Widget _grid(List<ViewPhoto> photos, {required List<ViewPhoto> all}) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: photos.length,
        itemBuilder: (c, i) => GestureDetector(
          onTap: () => _view(all, all.indexOf(photos[i])),
          child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AssetThumb(photos[i].asset, quality: 500)),
        ),
      );

  // 폴더 미리보기 + 정리 결과 카드
  Widget _foldersTab(AppLocalizations l) {
    final trips = _trips;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      itemCount: trips.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (c, i) => _resultCard(trips[i], l),
    );
  }

  Widget _resultCard(ViewTrip t, AppLocalizations l) {
    final cover = t.photos.firstWhere((p) => p.id == t.coverId, orElse: () => t.photos.first);
    final nights = DateTime(t.end.year, t.end.month, t.end.day)
        .difference(DateTime(t.start.year, t.start.month, t.start.day))
        .inDays;
    final cities = t.cities;
    final note = _notes[ScopeKey.visit(t.visit)];
    final dates = t.start.year == t.end.year
        ? '${t.start.year}.${_md(t.start)} ~ ${_md(t.end)}'
        : '${_ymd(t.start)} ~ ${_ymd(t.end)}';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          onTap: () => _view(t.photos, t.photos.indexOf(cover)),
          onLongPress: () async {
            final id = await _pickCover(t.photos, t.coverId, l);
            if (id != null) widget.onCoverChanged(t, id);
          },
          child: SizedBox(
            height: 210,
            child: Stack(fit: StackFit.expand, children: [
              AssetThumb(cover.asset, quality: 900),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xB3000000)],
                    stops: [0.4, 1],
                  ),
                ),
              ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 14,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${flagEmoji(t.cc)}  ${t.country}',
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                  const SizedBox(height: 2),
                  Text('$dates · ${nights == 0 ? l.dayTrip : l.nights(nights)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (cities.isNotEmpty)
              Text(cities.join('  →  '),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.45)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              _pill('🏙️ ${l.mapCities} ${cities.length}'),
              _pill('📷 ${l.previewCount(t.photos.length)}'),
            ]),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _editNote(t, l),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
            const SizedBox(height: 6),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 10),
                title: Text(l.tabFolders, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                children: [_tree(t, l)],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _pill(String text) => DecoratedBox(
        decoration: BoxDecoration(color: Pin.cardHi, borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ),
      );

  /// 📁 2026 일본 여행 > 🇯🇵 일본 > 📁 도시 (그리고 갤러리에 생길 실제 폴더 이름)
  Widget _tree(ViewTrip t, AppLocalizations l) {
    const sub = TextStyle(color: Pin.sub, fontSize: 12.5);
    Widget row(int depth, String icon, String text, String trailing, {bool strong = false}) => Padding(
          padding: EdgeInsets.only(left: depth * 18.0, top: 5, bottom: 5),
          child: Row(children: [
            Text(icon, style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w600, fontSize: 14)),
            ),
            Text(trailing, style: sub),
          ]),
        );
    final byCity = <String, int>{};
    for (final p in t.photos) {
      final c = (p.city == null || p.city!.isEmpty) ? t.country : p.city!;
      byCity[c] = (byCity[c] ?? 0) + 1;
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: Pin.navy, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row(0, '📁', l.folderTreeTitle(t.start.year.toString(), t.country),
            '${_md(t.start)}~${_md(t.end)} · ${l.previewCount(t.photos.length)}',
            strong: true),
        row(1, flagEmoji(t.cc), t.country, ''),
        for (final e in byCity.entries) row(2, '📁', e.key, l.previewCount(e.value)),
        if (t.folders.isNotEmpty) ...[
          const Divider(height: 18, color: Pin.line),
          Text(l.galleryFolder, style: sub),
          const SizedBox(height: 4),
          for (final f in _merged(t.folders).entries.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text('📁 ${f.key}  ·  ${l.previewCount(f.value)}',
                  style: const TextStyle(fontSize: 13, color: Pin.skyText, fontWeight: FontWeight.w600)),
            ),
        ],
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

  // 나라 스탬프
  Widget _stampsTab(AppLocalizations l) {
    final stamps = _stamps;
    final wide = MediaQuery.of(context).size.width > 700;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(l.stampHint, style: const TextStyle(color: Pin.sub, fontSize: 13)),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: wide ? 2 : 1,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            mainAxisExtent: 352,
          ),
          itemCount: stamps.length,
          itemBuilder: (c, i) => _stampCard(stamps[i], l),
        ),
        const SizedBox(height: 14),
        // 이동 경로 켜기/끄기
        Container(
          decoration: Pin.glass(radius: 18),
          padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
          child: Row(children: [
            const Icon(Icons.map_outlined, color: Pin.sky, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(l.routeTitle, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            Switch(value: widget.showRoute, onChanged: widget.onRouteChanged),
          ]),
        ),
      ],
    );
  }

  Widget _stampCard(_Stamp s, AppLocalizations l) {
    final photos = s.photos;
    final coverId = _stampCovers[s.cc] ?? s.trips.first.coverId;
    final cover = photos.where((p) => p.id == coverId).firstOrNull ?? photos.first;
    final first = s.trips.first;
    final city = s.cities.isEmpty ? s.country : s.cities.join(' · ');
    Future<void> changeCover() async {
      final id = await _pickCover(photos, coverId, l);
      if (id == null) return;
      setState(() => _stampCovers[s.cc] = id);
      await widget.store?.setSetting('stamp_cover_${s.cc}', id);
    }

    return Container(
      decoration: Pin.glass(radius: 20),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 190,
          child: Stack(fit: StackFit.expand, children: [
            GestureDetector(
              onTap: () => _openStamp(s),
              onLongPress: changeCover,
              child: AssetThumb(cover.asset, quality: 900),
            ),
            Positioned(
              right: 10,
              top: 10,
              child: Material(
                color: Colors.white,
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: changeCover,
                  child: Tooltip(
                    message: l.changeCover,
                    child: const SizedBox(
                        width: 38, height: 38, child: Icon(Icons.photo_outlined, size: 20, color: Color(0xFF1A2230))),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              bottom: 12,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  child: Text('${flagEmoji(s.cc)} ${s.country}',
                      style: const TextStyle(color: Color(0xFF1A2230), fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ),
            ),
          ]),
        ),
        InkWell(
          onTap: () => _openStamp(s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(city, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  const SizedBox(height: 4),
                  Text(_ymd(s.start), style: const TextStyle(color: Pin.sub, fontSize: 13)),
                ]),
              ),
              DecoratedBox(
                decoration: BoxDecoration(color: Pin.mint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  child: Text(l.stampCollected(photos.length),
                      style: const TextStyle(color: Pin.mint, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Divider(height: 1),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.folder_rounded, color: Pin.sky, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.folderTreeTitle(first.start.year.toString(), s.country),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 3),
                Text('${_ymd(s.start)} ~ ${_ymd(s.end)} · ${l.previewCount(photos.length)}',
                    style: const TextStyle(color: Pin.sub, fontSize: 12.5)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  // 사진 목록
  Widget _photosTab(AppLocalizations l) {
    final photos = _photos;
    final wide = MediaQuery.of(context).size.width > 700;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: wide ? 4 : 2,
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
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        child: Text('${flagEmoji(p.cc)} ${p.city ?? p.country}',
                            style: const TextStyle(color: Color(0xFF1B2537), fontWeight: FontWeight.w800, fontSize: 12)),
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
                      child: Text(_ymd(p.takenAt), style: const TextStyle(color: Pin.sub, fontSize: 12)),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                          color: Pin.mint.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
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
