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
import 'scan/photo_picker_page.dart';
import 'scan/scan_range.dart';
import 'store/app_store.dart';
import 'store/sidecar.dart';
import 'storage/folder_preview.dart';
import 'storage/folder_rules.dart';
import 'storage/organizer.dart';
import 'storage/storage_channel.dart';
import 'trip/trip_mode.dart';
import 'trip/trip_page.dart';
import 'ui/folder_mockup.dart';
import 'ui/palette.dart';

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
      theme: pinTheme(),
      darkTheme: pinTheme(),
      themeMode: ThemeMode.dark,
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
  FolderPattern _pattern = FolderPattern.standard;
  List<String>? _pickedPhotos; // '사진 고르기'로 고른 사진만 정리할 때
  bool _devMode = false; // 설정 > 개발자 메뉴: 도시별 직접 정리 버튼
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
    final pattern = await s.setting('folder_pattern');
    final style = await s.setting('folder_style');
    final rule = await s.setting('folder_rule');
    final depth = await s.setting('folder_depth');
    final dev = await s.setting('dev_mode') == '1';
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
      // 예전 버전의 '규칙 + 깊이' 설정은 같은 모양의 새 형식으로 옮겨 준다.
      _pattern = FolderPattern.decode(pattern) ??
          FolderStyle.values.firstWhere((f) => f.name == style, orElse: () => legacyStyle(rule, depth)).pattern;
      _devMode = dev;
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
      MaterialPageRoute(builder: (_) => AlbumPickerPage(initial: _albums, store: _store)),
    );
    if (r == null) return;
    setState(() {
      _albums = r;
      _pickedPhotos = null;
    });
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

  Future<void> _setPattern(FolderPattern f) async {
    setState(() => _pattern = f);
    await _store?.setSetting('folder_pattern', f.encode());
  }

  /// 조각을 누르면 맨 뒤에 붙고, 다시 누르면 빠진다(마지막 하나는 남긴다).
  void _togglePart(FolderPart p) {
    final parts = [..._pattern.parts];
    if (parts.contains(p)) {
      if (parts.length == 1) return;
      parts.remove(p);
    } else {
      parts.add(p);
    }
    _setPattern(_pattern.copyWith(parts: parts));
  }

  /// 사진을 한 장씩 골라 그 사진만 정리한다.
  Future<void> _pickPhotos() async {
    if (!await _ensurePhotoPermission()) return;
    if (!mounted) return;
    final r = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => PhotoPickerPage(initial: _pickedPhotos ?? const [])),
    );
    if (r == null || r.isEmpty) return;
    setState(() => _pickedPhotos = r);
    await _scan();
  }

  Future<void> _clearPickedPhotos() async {
    setState(() => _pickedPhotos = null);
    await _scan();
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
    // 사진을 직접 골랐으면 국내 사진이라도 정리한다(고른 뜻이 있으니까).
    _visits = groupVisits(_points, homeCountry: _home, includeHome: _includeHome || _pickedPhotos != null);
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
        if (s.lat != null && s.place != null)
          MapPhoto(s.lat!, s.lon!, s.place!.countryCode, s.place!.countryName,
              city: s.place!.cityName, id: s.asset.id, takenAt: s.takenAt),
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
    final picked = _pickedPhotos;
    // 사진을 직접 골랐으면 기간과 앨범은 보지 않는다.
    final period = picked != null
        ? ScanPeriod.resolve(PeriodPreset.all, now: DateTime.now())
        : ScanPeriod.resolve(_preset, now: DateTime.now(), customStart: _customStart, customEnd: _customEnd);
    Future<void> add(AssetEntity a) async {
      final title = await a.titleAsync;
      final nameDate = dateFromFileName(title);
      if (!period.contains(a.createDateTime, nameDate: nameDate)) return;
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

    if (picked != null) {
      _total = picked.length;
      var n = 0;
      for (final id in picked) {
        final a = await AssetEntity.fromId(id);
        if (a != null) await add(a);
        if (++n % 20 == 0) setState(() => _done = n);
      }
      setState(() => _done = n);
      _addLog('picked photos ${picked.length}');
      await _finishScan(sw, all: false);
      return;
    }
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
        await add(a);
      }
      setState(() => _done = checked);
      }
    }
    await _finishScan(sw, all: period.isAll);
  }

  Future<void> _finishScan(Stopwatch sw, {required bool all}) async {
    _points = _buildPoints();
    // "집" 나라: 전체 스캔이면 사진이 가장 많은 나라로 정해 저장하고,
    // 기간을 좁힌 스캔이면(여행 중 7일만 고르면 여행지가 1등이 되므로) 저장된 값이나 폰 지역 설정을 쓴다.
    String? home;
    if (all) {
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
    setState(() {
      _preset = p;
      _pickedPhotos = null;
    });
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
    return segmentsFor(_pattern, all[_visits.indexOf(v)], city, all);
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
        final seg = segmentsFor(_pattern, all[i], city, all);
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

  /// 폴더 모양 미리보기에 쓸 여행: 불러온 사진이 있으면 내 여행, 없으면 예시 여행.
  List<VisitSummary> _mockVisits() => _visits.isEmpty ? exampleVisits(lang: _folderLang) : _summaries();

  /// 설정: 자주 안 바꾸는 것들과 개발자 메뉴는 여기로 모은다.
  Future<void> _openSettings(AppLocalizations l) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, setSheet) {
        void both(VoidCallback f) {
          setState(f);
          setSheet(() {});
        }

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.95,
          builder: (c, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(l.settingsTitle,
                    style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
              // 폴더 이름 언어는 앱 화면 언어와 따로 고를 수 있다(기본: 앱 언어 따라가기).
              ListTile(
                leading: const Icon(Icons.translate),
                title: Text(l.folderLanguage),
                trailing: DropdownButton<String>(
                  value: _folderLangSetting,
                  underline: const SizedBox(),
                  items: ['auto', ...folderLangs]
                      .map((code) => DropdownMenuItem(value: code, child: Text(_langName(code, l))))
                      .toList(),
                  onChanged: _busy
                      ? null
                      : (v) async {
                          await _setFolderLang(v ?? 'auto');
                          setSheet(() {});
                        },
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.home_outlined),
                title: Text(l.includeHome),
                value: _includeHome,
                onChanged: _busy
                    ? null
                    : (v) async {
                        await _setIncludeHome(v);
                        setSheet(() {});
                      },
              ),
              ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(l.saveTo(_organizer.appFolder)),
                subtitle: Text(_organizer.hasPicked
                    ? l.pickedKept
                    : (_pickedSaved != null ? l.pickedLost : l.pickedNone)),
                trailing: _organizer.hasPicked
                    ? TextButton(onPressed: () => both(_organizer.forgetPicked), child: Text(l.changeFolder))
                    : null,
              ),
              if (Platform.isAndroid)
                ListTile(
                  leading: const Icon(Icons.bolt_outlined),
                  title: Text(_manageMedia ? l.manageMediaOn : l.manageMedia),
                  trailing: _manageMedia ? const Icon(Icons.check_circle, color: Colors.green) : const Icon(Icons.chevron_right),
                  onTap: _manageMedia ? null : AndroidStorage.openManageMediaSettings,
                ),
              const Divider(height: 24),
              ExpansionTile(
                leading: const Icon(Icons.code),
                title: Text(l.devMenu),
                subtitle: Text(l.devMenuHint),
                shape: const Border(),
                children: [
                  SwitchListTile(
                    title: Text(l.devCityActions),
                    value: _devMode,
                    onChanged: (v) {
                      both(() => _devMode = v);
                      _store?.setSetting('dev_mode', v ? '1' : '0');
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.copy_all),
                    title: Text(l.copyLog),
                    onTap: () => Clipboard.setData(ClipboardData(text: _log.join('\n'))),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      for (final line in _log.take(60))
                        Text(line, style: const TextStyle(fontSize: 11, fontFamily: 'monospace')),
                    ]),
                  ),
                ],
              ),
            ],
          ),
        );
      }),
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Icon(Icons.location_on, color: scheme.primary),
          const SizedBox(width: 4),
          Text(l.appTitle),
        ]),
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
            tooltip: l.settingsTitle,
            icon: const Icon(Icons.tune),
            onPressed: () => _openSettings(l),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (!_scanned && !_busy) _hero(l),
          _sourceCard(l),
          if (_trip != null) _tripCard(l),
          _styleCard(l),
          if (_busy) _progress(l),
          if (_limited) _notice(l.limitedNotice(_items.length), l.allowAll, _allowAllPhotos),
          if (_scanned && !_busy && _visits.isEmpty) _emptyReason(l, withGps),
          if (_visits.isNotEmpty) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(l.tripsFound(_visits.length),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
              child: Text(l.tripsFoundSub(countries.length, cities.length, withGps),
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            ),
            for (final v in _visits) _visitTile(v, l),
          ],
          if (noGps.isNotEmpty)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                shape: const Border(),
                leading: const Text('🧭', style: TextStyle(fontSize: 22)),
                title: Text(l.noLocationTitle(noGps.length)),
                subtitle: Text(l.noLocationHint),
                children: [
                  for (final s in noGps.take(50))
                    ListTile(
                      dense: true,
                      leading: _Thumb(s.asset, size: 40),
                      title: Text(s.takenAt.toIso8601String().substring(0, 16).replaceFirst('T', ' ')),
                      subtitle: Text(_suggestionText(s, l)),
                    ),
                ],
              ),
            ),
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
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.sourceTitle, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(Icons.photo_library_outlined, color: scheme.onPrimaryContainer),
            ),
            title: Text(l.albumsTitle),
            subtitle: Text(albumText, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _pickAlbums,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: scheme.secondaryContainer,
              child: Icon(Icons.touch_app_outlined, color: scheme.onSecondaryContainer),
            ),
            title: Text(l.photosTitle),
            subtitle: Text(_pickedPhotos == null ? l.photosHint : l.photosPicked(_pickedPhotos!.length)),
            trailing: _pickedPhotos == null
                ? const Icon(Icons.chevron_right)
                : IconButton(tooltip: l.photosClear, icon: const Icon(Icons.close), onPressed: _busy ? null : _clearPickedPhotos),
            onTap: _busy ? null : _pickPhotos,
          ),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final p in const [PeriodPreset.last7Days, PeriodPreset.lastMonth, PeriodPreset.custom, PeriodPreset.all])
              ChoiceChip(
                avatar: p == PeriodPreset.custom ? const Icon(Icons.calendar_month, size: 18) : null,
                label: Text(_periodLabel(p, l)),
                selected: _pickedPhotos == null && _preset == p,
                onSelected: _busy ? null : (_) => _pickPeriod(p),
              ),
          ]),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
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
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
        leading: const Text('🧳', style: TextStyle(fontSize: 26)),
        title: Text('${t.name} · ${md(t.start)}~${md(t.end)}'),
        subtitle: Text(state),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openTrip,
      ),
    );
  }

  Widget _notice(String text, String action, VoidCallback onPressed, {String emoji = '🌤️'}) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(height: 8),
            Text(text, style: const TextStyle(height: 1.4)),
            const SizedBox(height: 10),
            FilledButton.tonal(onPressed: onPressed, child: Text(action)),
          ]),
        ),
      );

  Widget _soft(String text, String emoji) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
          ]),
        ),
      );

  /// 처음 화면: 무엇을 하는 앱인지 한눈에. 파스텔 동그라미와 핀으로 만든 작은 그림.
  Widget _hero(AppLocalizations l) {
    final scheme = Theme.of(context).colorScheme;
    Widget dot(double s, Color c, String e) => Container(
          width: s,
          height: s,
          decoration: BoxDecoration(color: c.withValues(alpha: 0.85), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Text(e, style: TextStyle(fontSize: s * 0.42)),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 120,
          child: Stack(children: [
            Positioned(left: 0, top: 18, child: dot(84, pastels[1], '🗺️')),
            Positioned(left: 70, top: 0, child: dot(56, pastels[0], '📍')),
            Positioned(left: 110, top: 52, child: dot(64, pastels[2], '📷')),
            Positioned(left: 168, top: 14, child: dot(40, pastels[3], '✈️')),
            Positioned(left: 200, top: 62, child: dot(32, pastels[4], '💌')),
          ]),
        ),
        const SizedBox(height: 8),
        // 앞의 두 단어는 하늘색에 노란 밑줄로 강조
        Builder(builder: (context) {
          final words = l.helloTitle.split(' ');
          final head = words.take(2).join(' ');
          final tail = words.length > 2 ? ' ${words.skip(2).join(' ')}' : '';
          return Text.rich(
            TextSpan(children: [
              TextSpan(
                text: head,
                style: TextStyle(
                  color: Pin.skyText,
                  decoration: TextDecoration.underline,
                  decorationColor: Pin.yellow.withValues(alpha: 0.55),
                  decorationThickness: 3,
                ),
              ),
              TextSpan(text: tail),
            ]),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900, letterSpacing: -0.5, height: 1.3),
          );
        }),
        const SizedBox(height: 6),
        Text(l.helloSub, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45)),
      ]),
    );
  }

  String _partLabel(FolderPart p, AppLocalizations l) => switch (p) {
        FolderPart.date => l.partDate,
        FolderPart.flag => l.partFlag,
        FolderPart.country => l.partCountry,
        FolderPart.city => l.partCity,
      };

  /// 폴더 이름: 날짜·국기·나라·도시를 누른 순서대로 이어 붙이고, 갤러리에서 보일 모습을 바로 보여 준다.
  Widget _styleCard(AppLocalizations l) {
    final scheme = Theme.of(context).colorScheme;
    final parts = _pattern.parts;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(l.styleTitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            if (_pattern != FolderPattern.standard)
              TextButton(onPressed: () => _setPattern(FolderPattern.standard), child: Text(l.styleReset)),
          ]),
          Text(l.styleBuildHint, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in FolderPart.values)
              FilterChip(
                showCheckmark: false,
                avatar: parts.contains(p)
                    ? CircleAvatar(
                        backgroundColor: scheme.primary,
                        child: Text('${parts.indexOf(p) + 1}',
                            style: TextStyle(fontSize: 12, color: scheme.onPrimary, fontWeight: FontWeight.w700)),
                      )
                    : null,
                label: Text(_partLabel(p, l)),
                selected: parts.contains(p),
                onSelected: (_) => _togglePart(p),
              ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(l.styleCountryParent),
            value: _pattern.countryParent,
            onChanged: (v) => _setPattern(_pattern.copyWith(countryParent: v)),
          ),
          FolderMockup(
            entries: planFolders(_pattern, _mockVisits()),
            countLabel: l.previewCount,
            columns: 4,
            max: 4,
            compact: true,
            title: _visits.isEmpty ? l.styleExampleCaption : l.galleryLooks,
          ),
        ]),
      ),
    );
  }

  Widget _progress(AppLocalizations l) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.scanningFriendly, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(minHeight: 8, value: _total == 0 ? null : _done / _total),
            ),
            const SizedBox(height: 6),
            Text(l.scanning(_done, _total), style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
      );

  /// 정리할 여행이 없을 때 이유를 쉬운 말로 보여 준다.
  Widget _emptyReason(AppLocalizations l, int withGps) {
    if (_items.isEmpty) {
      return _notice(l.emptyNoPhotos, l.widenPeriod, () => _pickPeriod(PeriodPreset.all), emoji: '🫙');
    }
    if (withGps == 0) return _soft(l.emptyNoGps, '🧭');
    final homeName = _items.firstWhere((s) => s.place?.countryCode == _home, orElse: () => _items.first).place?.countryName ?? '';
    if (!_includeHome) {
      return _notice(l.emptyOnlyHome(homeName), l.includeHome, () => _setIncludeHome(true), emoji: '🏡');
    }
    return _soft(l.emptyNoGps, '🧭');
  }

  Widget _visitTile(Visit v, AppLocalizations l) {
    final cover = _byId(v.effectiveCoverId).asset;
    final country = _byId(v.photos.first.id).place!.countryName;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 큰 표지 사진 위에 나라와 날짜
      SizedBox(
        height: 190,
        child: Stack(fit: StackFit.expand, children: [
          _Thumb(cover, size: double.infinity, radius: 0, quality: 900),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0x99000000)],
                stops: [0.45, 1],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 12,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(flagEmoji(v.countryCode), style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(country,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                  Text('${v.folderName()} · ${l.previewCount(v.photos.length)}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
              ),
            ]),
          ),
        ]),
      ),
      ExpansionTile(
      shape: const Border(),
      title: Text(v.cities.take(4).join(' · ') + (v.cities.length > 4 ? ' …' : ''),
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(l.coverHint),
      children: [
        // 표지 고르기: 사진을 누르면 이 방문의 표지가 된다(앱 안에만 저장).
        SizedBox(
          height: 112,
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    child: _Thumb(_byId(pnt.id).asset, size: 104, radius: 14, selected: pnt.id == v.effectiveCoverId),
                  ),
                ),
            ],
          ),
        ),
        ListTile(
          leading: const Text('💭', style: TextStyle(fontSize: 20)),
          title: Text(l.tripNote),
          subtitle: Text(l.noteHint),
          onTap: () => _editNote(v, l),
        ),
        if (_devMode) for (final city in v.cities) _cityActions(v, city, l),
      ],
    ),
      ]),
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
  const _Thumb(this.asset, {required this.size, this.selected = false, this.radius = 10, this.quality = 300});
  final AssetEntity asset;
  final double size;
  final bool selected;
  final double radius;

  /// 불러올 섬네일 크기(px). 큰 표지는 크게.
  final int quality;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(ThumbnailSize(quality, quality)),
      builder: (c, s) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          border: selected ? Border.all(color: Theme.of(context).colorScheme.primary, width: 3) : null,
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: s.data == null
            ? ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest)
            : Image.memory(s.data!, fit: BoxFit.cover),
      ),
    );
  }
}
