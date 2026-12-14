import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';

import 'clues/filename_date.dart';
import 'clues/suggest.dart';
import 'geo/city_db.dart';
import 'geo/visits.dart';
import 'map/world_map_page.dart';
import 'plan/folder_plan.dart';
import 'plan/plan_page.dart';
import 'l10n/gen/app_localizations.dart';
import 'scan/album_picker_page.dart';
import 'scan/scan_range.dart';
import 'store/app_store.dart';
import 'store/sidecar.dart';
import 'storage/folder_preview.dart';
import 'storage/folder_rules.dart';
import 'storage/organizer.dart';
import 'storage/storage_channel.dart';
import 'trip/trip_mode.dart';
import 'trip/trip_page.dart';

void main() => runApp(const SpikeApp());

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (c) => AppLocalizations.of(c).appTitle,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const ScanPage(),
    );
  }
}

class Scanned {
  Scanned(this.asset, this.takenAt, this.place, this.nameDate, {this.lat, this.lon});
  final AssetEntity asset;
  final DateTime takenAt;
  Place? place; // 폴더 이름 언어를 바꾸면 다시 찾는다
  final DateTime? nameDate;
  final double? lat;
  final double? lon;
}

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver {
  final _log = <String>[];
  late final _organizer = Organizer(onPicked: (v) async => _store?.setSetting('picked_folder', v));
  final _items = <Scanned>[];
  List<Visit> _visits = [];
  Map<String, Suggestion> _suggestions = {};
  AppStore? _store;
  int _done = 0;
  int _total = 0;
  bool _busy = false;
  String _folderLangSetting = 'auto'; // 'auto' = 앱 언어 따라가기
  FolderRule _rule = FolderRule.countryThenDate;
  FolderDepth _depth = FolderDepth.country;
  bool _showSample = false;
  bool _manageMedia = false;
  // 전체 스캔 대신 기본은 지난 1달. 앨범과 기간을 골라 필요한 사진만 불러온다.
  PeriodPreset _preset = PeriodPreset.lastMonth;
  AlbumChoice _albums = const AlbumChoice({});
  TripStore? _trips;
  TripPlan? _trip;
  bool _collecting = false;
  DateTime? _customStart;
  DateTime? _customEnd;
  bool _scanned = false;
  bool _limited = false; // 사진 접근이 '일부만 허용'
  bool _includeHome = false; // 국내(집 나라) 사진도 정리
  String? _home;
  List<PhotoPoint> _points = [];
  String? _pickedSaved; // 저장해 둔 고른 폴더(권한이 사라졌는지 보려고)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // "미디어 관리" 설정 화면에서 돌아오면 다시 확인한다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshManageMedia();
      _collectTrip();
    }
  }

  Future<void> _init() async {
    final s = await AppStore.open();
    _store = s;
    // 한 번 고른 폴더와 폴더 규칙은 기억해서 다시 묻지 않는다.
    _pickedSaved = await s.setting('picked_folder');
    final kept = await _organizer.restorePicked(_pickedSaved);
    final rule = await s.setting('folder_rule');
    final depth = await s.setting('folder_depth');
    final lang = await s.setting('folder_lang');
    final albums = await s.setting('scan_albums');
    final period = await s.setting('period');
    final customStart = await s.setting('period_start');
    final customEnd = await s.setting('period_end');
    _trips = TripStore(s);
    final trip = await _trips!.load();
    final includeHome = await s.setting('include_home') == '1';
    final manage = Platform.isAndroid && await AndroidStorage.canManageMedia();
    if (!mounted) return;
    setState(() {
      _rule = FolderRule.values.firstWhere((r) => r.name == rule, orElse: () => _rule);
      // 예전 버전의 도시 규칙을 골랐던 사람은 '나라 안에 도시'로 옮겨 준다.
      final legacyCity = const ['countryVisitCity', 'countryCity', 'yearCountryCity'].contains(rule);
      _depth = FolderDepth.values.firstWhere((d) => d.name == depth,
          orElse: () => legacyCity ? FolderDepth.city : FolderDepth.country);
      _folderLangSetting = lang ?? 'auto';
      _organizer.appFolder = rootFolderName(_folderLang);
      if (albums != null && albums.isNotEmpty) {
        _albums = AlbumChoice((jsonDecode(albums) as Map).cast<String, String>());
      }
      _customStart = customStart == null ? null : DateTime.tryParse(customStart);
      _customEnd = customEnd == null ? null : DateTime.tryParse(customEnd);
      final pp = PeriodPreset.values.firstWhere((p) => p.name == period, orElse: () => _preset);
      _preset = pp == PeriodPreset.custom && (_customStart == null || _customEnd == null) ? _preset : pp;
      _trip = trip;
      _manageMedia = manage;
      _includeHome = includeHome;
    });
    // none: 아직 고른 적 없음, kept: 기억함, lost: 저장은 됐지만 권한이 사라짐(앱 재설치 등)
    final picked = _pickedSaved == null ? 'none' : (kept ? 'kept' : 'lost');
    _addLog('picked folder: $picked, manage media: $manage');
    await _collectTrip();
  }

  /// 여행 모드: 앱을 열거나 앱으로 돌아올 때 여행 기간에 찍은 새 사진을 모은다.
  Future<void> _collectTrip() async {
    final t = _trip, ts = _trips;
    if (t == null || ts == null || _collecting || !t.enabled) return;
    _collecting = true;
    try {
      final r = await collectTrip(t, ts, _organizer);
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      if (r.collected > 0) {
        _addLog('trip ${t.folder}: ${r.collected} (${r.detail})');
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l.tripCollected(r.collected, t.folder))));
      } else if (r.needsFolder) {
        _addLog('trip ${t.folder}: needs folder');
      }
    } catch (e) {
      _addLog('trip error: $e');
    } finally {
      _collecting = false;
    }
  }

  Future<void> _openTrip() async {
    final ts = _trips;
    if (ts == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => TripPage(trips: ts, organizer: _organizer, initial: _trip)),
    );
    final t = await ts.load();
    if (mounted) setState(() => _trip = t);
  }

  /// 사진 권한. 이미 허용돼 있으면 다시 묻지 않는다(묻는 창은 처음 한 번만).
  Future<bool> _ensurePhotoPermission() async {
    const option = PermissionRequestOption(
      androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: true),
    );
    var ps = await PhotoManager.getPermissionState(requestOption: option);
    if (!ps.hasAccess) ps = await PhotoManager.requestPermissionExtend(requestOption: option);
    _addLog('photo permission: $ps');
    setState(() => _limited = ps == PermissionState.limited);
    return ps.hasAccess;
  }

  /// 갤러리처럼 앨범을 골라 그 앨범만 불러온다.
  Future<void> _pickAlbums() async {
    if (!await _ensurePhotoPermission()) {
      if (mounted) _addLog(AppLocalizations.of(context).permissionDenied);
      return;
    }
    if (!mounted) return;
    final r = await Navigator.push<AlbumChoice>(
      context,
      MaterialPageRoute(builder: (_) => AlbumPickerPage(initial: _albums)),
    );
    if (r == null) return;
    setState(() => _albums = r);
    await _store?.setSetting('scan_albums', jsonEncode(r.names));
    await _scan();
  }

  /// 실제로 폴더 이름에 쓸 언어.
  String get _folderLang =>
      resolveFolderLang(_folderLangSetting, Localizations.localeOf(context).languageCode);

  String _langName(String code, AppLocalizations l) => switch (code) {
        'auto' => l.folderLangAuto,
        'ko' => '한국어',
        'en' => 'English',
        'ja' => '日本語',
        'zh' => '中文',
        _ => code,
      };

  /// 폴더 이름 언어를 바꾼다. 이미 스캔했으면 다시 스캔하지 않고 나라·도시 이름만 새 언어로 찾는다.
  Future<void> _setFolderLang(String v) async {
    setState(() {
      _folderLangSetting = v;
      _organizer.appFolder = rootFolderName(_folderLang);
    });
    await _store?.setSetting('folder_lang', v);
    if (!_scanned || _items.isEmpty) return;
    setState(() => _busy = true);
    final db = await CityDb.open();
    final lang = _folderLang;
    for (final s in _items) {
      if (s.lat == null || s.lon == null) continue;
      s.place = await db.nearest(s.lat!, s.lon!, lang: lang) ?? s.place;
    }
    _points = _buildPoints();
    await _regroup();
    setState(() => _busy = false);
    _addLog('folder names: $lang');
  }

  Future<void> _setDepth(FolderDepth d) async {
    setState(() => _depth = d);
    await _store?.setSetting('folder_depth', d.name);
  }

  List<PhotoPoint> _buildPoints() => [
        for (final s in _items)
          PhotoPoint(id: s.asset.id, takenAt: s.takenAt, countryCode: s.place?.countryCode, city: s.place?.cityName),
      ];

  Future<void> _refreshManageMedia() async {
    if (!Platform.isAndroid) return;
    final m = await AndroidStorage.canManageMedia();
    if (mounted) setState(() => _manageMedia = m);
  }

  /// '일부만 허용'에서 설정으로 보내 전체 허용을 고르게 한다. 돌아오면 다시 스캔하면 된다.
  Future<void> _allowAllPhotos() async {
    await PhotoManager.openSetting();
  }

  Future<void> _setIncludeHome(bool v) async {
    setState(() => _includeHome = v);
    await _store?.setSetting('include_home', v ? '1' : '0');
    if (_scanned) await _regroup();
  }

  /// 스캔한 사진으로 방문을 다시 묶는다(국내 포함을 바꿀 때 다시 스캔하지 않도록).
  Future<void> _regroup() async {
    _visits = groupVisits(_points, homeCountry: _home, includeHome: _includeHome);
    final loose = [
      for (final s in _items.where((s) => s.place == null))
        LoosePhoto(id: s.asset.id, takenAt: s.takenAt, nameDate: s.nameDate),
    ];
    _suggestions = {for (final g in suggestForLoosePhotos(loose, _visits)) g.photoId: g};
    // 앱 안에 저장해 둔 표지를 다시 불러온다.
    for (final v in _visits) {
      v.coverId = await _store?.cover(Scope.visit, ScopeKey.visit(v));
    }
    if (mounted) setState(() {});
  }

  void _openMap() {
    final photos = [
      for (final s in _items)
        if (s.lat != null && s.place != null) MapPhoto(s.lat!, s.lon!, s.place!.countryCode, s.place!.countryName, city: s.place!.cityName),
    ];
    Navigator.push(context, MaterialPageRoute(builder: (_) => WorldMapPage(photos: photos)));
  }

  void _addLog(String s) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    setState(() => _log.insert(0, '$t $s'));
  }

  Future<void> _scan() async {
    final l = AppLocalizations.of(context);
    if (!await _ensurePhotoPermission()) {
      _addLog(l.permissionDenied);
      return;
    }
    if (Platform.isAndroid && !await Permission.accessMediaLocation.isGranted) {
      final st = await Permission.accessMediaLocation.request();
      _addLog('ACCESS_MEDIA_LOCATION: $st');
    }
    setState(() {
      _busy = true;
      _items.clear();
      _done = 0;
    });
    final sw = Stopwatch()..start();
    final db = await CityDb.open();
    final lang = _folderLang;
    _addLog('city db open ${sw.elapsedMilliseconds}ms');
    final period = ScanPeriod.resolve(_preset, now: DateTime.now(), customStart: _customStart, customEnd: _customEnd);
    _addLog('period ${_preset.name} ${period.from ?? '-'} ~ ${period.to ?? '-'}');
    // 기기 목록에서는 넓게 거르고(빠름), 정확한 판정은 사진마다 한다(파일 이름 날짜까지 반영).
    FilterOptionGroup? filter;
    if (!period.isAll) {
      final w = period.widened();
      filter = FilterOptionGroup(
        createTimeCond: DateTimeCond(
          min: w.from ?? DateTime(1970),
          max: w.to ?? DateTime.now().add(const Duration(days: 1)),
        ),
      );
    }
    // 고른 앨범만. 고른 게 없으면 모든 사진.
    var paths = await PhotoManager.getAssetPathList(
        type: RequestType.image, onlyAll: _albums.isAll, filterOption: filter);
    if (!_albums.isAll) {
      paths = paths.where((p) => _albums.names.containsKey(p.id)).toList();
    }
    _addLog('albums ${_albums.isAll ? 'all' : _albums.names.values.join(', ')}');
    if (paths.isEmpty) {
      setState(() {
        _busy = false;
        _scanned = true;
        _visits = [];
      });
      return;
    }
    _total = 0;
    for (final pth in paths) {
      _total += await pth.assetCountAsync;
    }
    const size = 200;
    var checked = 0;
    final seen = <String>{}; // iOS 는 한 사진이 여러 앨범에 있을 수 있다
    for (final pth in paths) {
      final count = await pth.assetCountAsync;
      for (var page = 0; page * size < count; page++) {
      final batch = await pth.getAssetListPaged(page: page, size: size);
      for (final a in batch) {
        checked++;
        if (!seen.add(a.id)) continue;
        final title = await a.titleAsync;
        final nameDate = dateFromFileName(title);
        if (!period.contains(a.createDateTime, nameDate: nameDate)) continue;
        final ll = await a.latlngAsync();
        final lat = ll?.latitude ?? 0;
        final lon = ll?.longitude ?? 0;
        Place? place;
        if (lat != 0 || lon != 0) {
          place = await db.nearest(lat, lon, lang: lang);
        }
        _items.add(Scanned(a, a.createDateTime, place, place == null ? nameDate : null,
            lat: place == null ? null : lat, lon: place == null ? null : lon));
      }
      setState(() => _done = checked);
      }
    }
    _points = _buildPoints();
    // "집" 나라: 전체 스캔이면 사진이 가장 많은 나라로 정해 저장하고,
    // 기간을 좁힌 스캔이면(여행 중 7일만 고르면 여행지가 1등이 되므로) 저장된 값이나 폰 지역 설정을 쓴다.
    String? home;
    if (period.isAll) {
      home = mostFrequentCountry(_points);
      if (home != null) await _store?.setSetting('home_country', home);
    } else {
      home = await _store?.setting('home_country') ?? _localeCountry();
    }
    _addLog('home country $home');
    _home = home;
    _scanned = true;
    await _regroup();
    _addLog('scan ${_items.length} photos in ${sw.elapsedMilliseconds}ms, '
        'visits ${_visits.length}, suggestions ${_suggestions.length}, include home $_includeHome');
    setState(() => _busy = false);
  }

  String? _localeCountry() {
    final parts = Platform.localeName.split(RegExp('[_-]'));
    return parts.length > 1 && parts.last.length == 2 ? parts.last.toUpperCase() : null;
  }

  String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

  String _periodLabel(PeriodPreset p, AppLocalizations l) => switch (p) {
        PeriodPreset.all => l.periodAll,
        PeriodPreset.last7Days => l.periodLast7Days,
        PeriodPreset.lastMonth => l.periodLastMonth,
        PeriodPreset.custom => (_customStart != null && _customEnd != null)
            ? l.periodRange(_ymd(_customStart!), _ymd(_customEnd!))
            : l.periodCustom,
      };

  /// 기간을 고르면 저장하고 바로 그 기간 사진을 불러온다.
  Future<void> _pickPeriod(PeriodPreset? p) async {
    if (p == null) return;
    if (p == PeriodPreset.custom) {
      final now = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1990),
        lastDate: now,
        initialDateRange: _customStart != null && _customEnd != null
            ? DateTimeRange(start: _customStart!, end: _customEnd!)
            : DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
      );
      if (r == null) return; // 취소하면 이전 선택 유지
      setState(() {
        _customStart = r.start;
        _customEnd = r.end;
      });
      await _store?.setSetting('period_start', r.start.toIso8601String());
      await _store?.setSetting('period_end', r.end.toIso8601String());
    }
    setState(() => _preset = p);
    await _store?.setSetting('period', p.name);
    await _scan();
  }


  Scanned _byId(String id) => _items.firstWhere((s) => s.asset.id == id);

  /// 화면의 방문을 폴더 계획용 요약으로. 정리와 "샘플 보기"가 같은 이름 규칙을 쓴다.
  List<VisitSummary> _summaries() => [
        for (final v in _visits)
          VisitSummary(
            countryCode: v.countryCode,
            country: _byId(v.photos.first.id).place!.countryName,
            start: v.start,
            end: v.end,
            cityCounts: {
              for (final c in v.cities) c: v.photos.where((p) => p.city == c).length,
            },
          ),
      ];

  List<String> _segments(Visit v, String city) {
    final all = _summaries();
    return segmentsFor(_rule, all[_visits.indexOf(v)], city, all, depth: _depth);
  }

  /// 정리 전 검토 화면에 넘길 폴더 목록. 같은 폴더로 가는 도시는 한 줄로 합친다.
  List<PlanItem> _planItems() {
    final all = _summaries();
    final map = <String, PlanItem>{};
    for (var i = 0; i < _visits.length; i++) {
      final v = _visits[i];
      final byCity = <String, List<String>>{};
      for (final p in v.photos) {
        byCity.putIfAbsent(p.city ?? '', () => []).add(p.id);
      }
      byCity.forEach((city, ids) {
        final seg = segmentsFor(_rule, all[i], city, all, depth: _depth);
        final key = seg.join('/');
        (map[key] ??= PlanItem(key: key, defaultSegments: seg, start: v.start)).assetIds.addAll(ids);
      });
    }
    return map.values.toList()..sort((a, b) => a.key.compareTo(b.key));
  }

  Future<void> _openPlan() async {
    final items = _planItems();
    await PlanPage.applySavedNames(_store, items);
    if (!mounted) return;
    final log = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanPage(
          items: items,
          organizer: _organizer,
          store: _store,
          assetById: (id) => _byId(id).asset,
        ),
      ),
    );
    for (final line in log ?? const <String>[]) {
      _addLog(line);
    }
  }

  String _ruleLabel(FolderRule r, AppLocalizations l) => switch (r) {
        FolderRule.countryThenDate => l.ruleCountryThenDate,
        FolderRule.dateThenCountry => l.ruleDateThenCountry,
      };

  Widget _samplePanel(AppLocalizations l) {
    final example = _visits.isEmpty;
    final visits = example ? exampleVisits(lang: _folderLang) : _summaries();
    final lines = previewLines(_organizer.appFolder, planFolders(_rule, visits, depth: _depth),
        countLabel: l.previewCount, moreLabel: l.previewMore);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (example) Text(l.previewExample, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          for (final line in lines) Text(line, style: const TextStyle(fontFamily: 'monospace', height: 1.4)),
          if (!example) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.edit_note),
              label: Text(l.planReview),
              onPressed: _busy ? null : _openPlan,
            ),
          ],
        ]),
      ),
    );
  }

  String _suggestionText(Scanned s, AppLocalizations l) {
    final g = _suggestions[s.asset.id];
    final parts = <String>[
      if (s.nameDate != null) l.guessFromName(s.nameDate!.toIso8601String().substring(0, 10)),
      if (g == null)
        l.noSuggestion
      else
        '${l.suggestedPlace('${flagEmoji(g.visit.countryCode)} ${g.city ?? ''} ${g.visit.folderName()}'.trim())}'
            '${g.confident ? '' : ' · ${l.needsCheck}'}',
    ];
    return parts.join(' · ');
  }

  Future<void> _editNote(Visit v, AppLocalizations l) async {
    final store = _store;
    if (store == null) return;
    final key = ScopeKey.visit(v);
    final old = await store.note(Scope.visit, key);
    if (!mounted) return;
    final ctrl = TextEditingController(text: old?.text ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.tripNote),
        content: TextField(controller: ctrl, maxLines: 4, decoration: InputDecoration(hintText: l.noteHint)),
        actions: [TextButton(onPressed: () => Navigator.pop(c, true), child: Text(l.save))],
      ),
    );
    if (saved == true) {
      await store.setNote(Scope.visit, key, ctrl.text);
      _addLog('note saved $key');
    }
  }

  Future<void> _run(String label, Future<String> Function() job) async {
    final sw = Stopwatch()..start();
    try {
      final r = await job();
      _addLog('$label → $r (${sw.elapsedMilliseconds}ms)');
    } catch (e) {
      _addLog('$label ERROR $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final withGps = _items.where((s) => s.place != null).length;
    final countries = _items.map((s) => s.place?.countryCode).whereType<String>().toSet();
    final cities = _items.map((s) => s.place?.cityName).whereType<String>().toSet();
    final noGps = _items.where((s) => s.place == null).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(l.appTitle),
        actions: [
          IconButton(
            tooltip: l.tripTitle,
            icon: Icon(_trip == null ? Icons.luggage_outlined : Icons.luggage),
            onPressed: _openTrip,
          ),
          IconButton(
            tooltip: l.mapTitle,
            icon: const Icon(Icons.public),
            onPressed: _items.isEmpty ? null : _openMap,
          ),
          IconButton(
            tooltip: l.log,
            icon: const Icon(Icons.copy_all),
            onPressed: () => Clipboard.setData(ClipboardData(text: _log.join('\n'))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _sourceCard(l),
          if (_trip != null) _tripCard(l),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            // 폴더 이름 언어는 앱 화면 언어와 따로 고를 수 있다(기본: 앱 언어 따라가기).
            DropdownButton<String>(
              value: _folderLangSetting,
              items: ['auto', ...folderLangs]
                  .map((c) => DropdownMenuItem(value: c, child: Text(l.folderLang(_langName(c, l)))))
                  .toList(),
              onChanged: _busy ? null : (v) => _setFolderLang(v ?? 'auto'),
            ),
            DropdownButton<FolderRule>(
              value: _rule,
              items: FolderRule.values
                  .map((r) => DropdownMenuItem(value: r, child: Text(_ruleLabel(r, l))))
                  .toList(),
              onChanged: (v) {
                if (v == null) return;
                setState(() => _rule = v);
                _store?.setSetting('folder_rule', v.name);
              },
            ),
            DropdownButton<FolderDepth>(
              value: _depth,
              items: [
                DropdownMenuItem(value: FolderDepth.country, child: Text(l.depthCountry)),
                DropdownMenuItem(value: FolderDepth.city, child: Text(l.depthCity)),
              ],
              onChanged: (v) {
                if (v != null) _setDepth(v);
              },
            ),
            // 다시 누르면 닫힌다.
            OutlinedButton.icon(
              icon: Icon(_showSample ? Icons.close : Icons.account_tree_outlined),
              label: Text(_showSample ? l.previewHide : l.previewShow),
              onPressed: () => setState(() => _showSample = !_showSample),
            ),
            if (_organizer.hasPicked)
              TextButton(
                onPressed: () => setState(_organizer.forgetPicked),
                child: Text(l.changeFolder),
              ),
            if (Platform.isAndroid)
              _manageMedia
                  ? Chip(avatar: const Icon(Icons.check, size: 16), label: Text(l.manageMediaOn))
                  : TextButton(
                      onPressed: () async {
                        await AndroidStorage.openManageMediaSettings();
                      },
                      child: Text(l.manageMedia),
                    ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.includeHome),
            value: _includeHome,
            onChanged: _busy ? null : _setIncludeHome,
          ),
          Text(
            '${l.saveTo(_organizer.appFolder)} · ${_organizer.hasPicked ? l.pickedKept : (_pickedSaved != null ? l.pickedLost : l.pickedNone)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_showSample) _samplePanel(l),
          if (_busy) Text(l.scanning(_done, _total)),
          if (_limited) _notice(l.limitedNotice(_items.length), l.allowAll, _allowAllPhotos),
          if (_items.isNotEmpty)
            Text(l.summary(_items.length, withGps, countries.length, cities.length)),
          if (_scanned && !_busy && _visits.isEmpty) _emptyReason(l, withGps),
          const Divider(),
          for (final v in _visits) _visitTile(v, l),
          if (noGps.isNotEmpty)
            ExpansionTile(
              title: Text('${l.noLocation} · ${noGps.length}'),
              children: [
                for (final s in noGps.take(50))
                  ListTile(
                    dense: true,
                    title: Text(s.takenAt.toIso8601String().substring(0, 16)),
                    subtitle: Text(_suggestionText(s, l)),
                  ),
              ],
            ),
          const Divider(),
          Text(l.log, style: Theme.of(context).textTheme.titleSmall),
          for (final line in _log.take(100)) Text(line, style: const TextStyle(fontSize: 11)),
        ],
      ),
      // 정리 실행은 언제나 화면 아래에 있다: 정리하기 → 검토 화면 → 이대로 정리
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            icon: const Icon(Icons.auto_awesome_mosaic),
            label: Text(!_scanned
                ? l.organizeNeedScan
                : _visits.isEmpty
                    ? l.organizeNothing
                    : l.organizeButton(_planItems().length)),
            onPressed: _busy || _visits.isEmpty ? null : _openPlan,
          ),
        ),
      ),
    );
  }

  /// 어떤 사진을 정리할지: 앨범(갤러리처럼 골라요)과 기간(빠른 선택 또는 달력).
  Widget _sourceCard(AppLocalizations l) {
    final scheme = Theme.of(context).colorScheme;
    final albumText = _albums.isAll ? l.albumsAll : _albums.names.values.join(', ');
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.sourceTitle, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(l.albumsTitle),
            subtitle: Text(albumText, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _pickAlbums,
          ),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final p in const [PeriodPreset.last7Days, PeriodPreset.lastMonth, PeriodPreset.custom, PeriodPreset.all])
              ChoiceChip(
                avatar: p == PeriodPreset.custom ? const Icon(Icons.calendar_month, size: 18) : null,
                label: Text(_periodLabel(p, l)),
                selected: _preset == p,
                onSelected: _busy ? null : (_) => _pickPeriod(p),
              ),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.refresh),
              label: Text(_scanned ? l.reloadPhotos : l.loadPhotos),
              onPressed: _busy ? null : _scan,
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tripCard(AppLocalizations l) {
    final t = _trip!;
    String md(DateTime d) => '${d.month}.${d.day}';
    final now = DateTime.now();
    final state = t.over(now) ? l.tripStateOver : (t.started(now) ? l.tripStateOn : l.tripStateSoon);
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.tertiaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ListTile(
        leading: const Icon(Icons.flight_takeoff),
        title: Text('${t.name} · ${md(t.start)}~${md(t.end)}'),
        subtitle: Text(state),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openTrip,
      ),
    );
  }

  Widget _notice(String text, String action, VoidCallback onPressed) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(text),
            const SizedBox(height: 6),
            OutlinedButton(onPressed: onPressed, child: Text(action)),
          ]),
        ),
      );

  /// 정리할 여행이 없을 때 이유를 쉬운 말로 보여 준다.
  Widget _emptyReason(AppLocalizations l, int withGps) {
    if (_items.isEmpty) return _notice(l.emptyNoPhotos, l.widenPeriod, () => _pickPeriod(PeriodPreset.all));
    if (withGps == 0) return Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(l.emptyNoGps)));
    final homeName = _items.firstWhere((s) => s.place?.countryCode == _home, orElse: () => _items.first).place?.countryName ?? '';
    if (!_includeHome) return _notice(l.emptyOnlyHome(homeName), l.includeHome, () => _setIncludeHome(true));
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(l.emptyNoGps)));
  }

  Widget _visitTile(Visit v, AppLocalizations l) {
    final cover = _byId(v.effectiveCoverId).asset;
    final country = _byId(v.photos.first.id).place!.countryName;
    return ExpansionTile(
      leading: _Thumb(cover, size: 48),
      title: Text('${flagEmoji(v.countryCode)} $country · ${v.folderName()}'),
      subtitle: Text('${v.cities.join(', ')} · ${v.photos.length}'),
      children: [
        // 표지 고르기: 사진을 누르면 이 방문의 표지가 된다(앱 안에만 저장).
        SizedBox(
          height: 72,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final pnt in v.photos.take(30))
                GestureDetector(
                  onTap: () {
                    setState(() => v.coverId = pnt.id);
                    _store?.setCover(Scope.visit, ScopeKey.visit(v), pnt.id);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: _Thumb(_byId(pnt.id).asset, size: 68, selected: pnt.id == v.effectiveCoverId),
                  ),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.edit_note),
          title: Text(l.tripNote),
          onTap: () => _editNote(v, l),
        ),
        for (final city in v.cities) _cityActions(v, city, l),
      ],
    );
  }

  Widget _cityActions(Visit v, String city, AppLocalizations l) {
    final assets = [
      for (final pnt in v.photos.where((x) => x.city == city)) _byId(pnt.id).asset,
    ];
    final seg = _segments(v, city);
    return ListTile(
      title: Text('$city · ${assets.length}'),
      subtitle: Text(seg.join(' / ')),
      trailing: PopupMenuButton<String>(
        onSelected: (k) async {
          switch (k) {
            case 'copy':
              await _run('copy app ${seg.join('/')}', () async {
                var ok = 0;
                for (final a in assets) {
                  await _organizer.copyToAppFolder(a, seg);
                  ok++;
                }
                return 'copied $ok';
              });
            case 'move':
              await _run('move app ${seg.join('/')}', () => _organizer.moveToAppFolder(assets, seg));
            case 'picked':
              await _run('copy picked ${seg.join('/')}', () => _organizer.copyToPickedFolder(assets, seg));
            case 'note':
              await _run('note to folder ${seg.join('/')}', () async {
                final notes = await _store?.notesForVisit(v) ?? {};
                final country = _byId(v.photos.first.id).place!.countryName;
                final text = visitSidecarText(visit: v, countryName: country, notes: notes);
                return _organizer.writeNoteToPickedFolder(seg, text);
              });
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'copy', child: Text(l.copyToAppFolder)),
          PopupMenuItem(value: 'move', child: Text(l.moveToAppFolder)),
          PopupMenuItem(value: 'picked', child: Text(l.copyToPickedFolder)),
          PopupMenuItem(value: 'note', child: Text(l.saveNoteToFolder)),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.asset, {required this.size, this.selected = false});
  final AssetEntity asset;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(const ThumbnailSize(200, 200)),
      builder: (c, s) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          border: selected ? Border.all(color: Colors.teal, width: 3) : null,
          borderRadius: BorderRadius.circular(8),
        ),
        clipBehavior: Clip.antiAlias,
        child: s.data == null ? const ColoredBox(color: Colors.black12) : Image.memory(s.data!, fit: BoxFit.cover),
      ),
    );
  }
}
