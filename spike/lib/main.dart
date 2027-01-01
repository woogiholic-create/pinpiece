import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml show LatLng;
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_flags.dart';
import 'clues/batches.dart';
import 'clues/filename_date.dart';
import 'clues/suggest.dart';
import 'clues/video_meta.dart';
import 'geo/airports.dart';
import 'geo/city_db.dart';
import 'geo/visits.dart';
import 'plan/folder_plan.dart';
import 'plan/loose_review_page.dart';
import 'plan/pin_place_page.dart';
import 'storage/rename_page.dart';
import 'billing/paywall.dart';
import 'legal/attributions.dart';
import 'billing/play_billing.dart';
import 'billing/quota.dart';
import 'plan/plan_page.dart';
import 'l10n/gen/app_localizations.dart';
import 'scan/album_picker_page.dart';
import 'scan/photo_picker_page.dart';
import 'scan/scan_range.dart';
import 'store/app_store.dart';
import 'storage/folder_name_reader.dart';
import 'storage/folder_preview.dart';
import 'storage/folder_rename.dart';
import 'storage/folder_rules.dart';
import 'storage/organizer.dart';
import 'storage/storage_channel.dart';
import 'storage/undo_page.dart';
import 'store/organize_journal.dart';
import 'trip/trip_mode.dart';
import 'trip/trip_page.dart';
import 'ui/gallery_preview.dart';
import 'ui/palette.dart';
import 'ui/photo_color.dart';
import 'view/asset_thumb.dart';
import 'view/folder_stamps.dart';
import 'view/view_mode.dart';
import 'storage/media_access.dart';
import 'storage/media_filter.dart';
import 'storage/my_folders.dart';
import 'storage/short_names.dart';
import 'view/map_folders_page.dart';

/// 빌드 번호(versionCode). GitHub 빌드에서 --dart-define=APP_BUILD 로 넣는다. 기록에 남겨 어느 버전인지 안다.
const appBuild = String.fromEnvironment('APP_BUILD', defaultValue: 'dev');

void main() {
  registerDataLicenses();
  runApp(const SpikeApp());
}

class SpikeApp extends StatefulWidget {
  const SpikeApp({super.key});

  @override
  State<SpikeApp> createState() => _SpikeAppState();
}

class _SpikeAppState extends State<SpikeApp> {
  final _looks = Listenable.merge([skinNotifier, lookNotifier]);

  @override
  void initState() {
    super.initState();
    _looks.addListener(_changed);
  }

  @override
  void dispose() {
    _looks.removeListener(_changed);
    super.dispose();
  }

  /// 스타일·색이 바뀌면 열려 있는 화면까지 모두 다시 그린다(바뀌지 않는 위젯도 새 색으로).
  void _changed() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    // 고른 스타일·색이 바뀌면 앱 전체 색(바탕·카드·버튼·칩·탭·스위치)이 함께 바뀐다.
    final skin = skinNotifier.value;
    return Builder(
      builder: (context) => MaterialApp(
      onGenerateTitle: (c) => AppLocalizations.of(c).appTitle,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: pinTheme(skin),
      themeMode: ThemeMode.light,
      home: const ScanPage(),
    ),
    );
  }
}

class Scanned {
  Scanned(this.asset, this.takenAt, this.place, this.nameDate,
      {this.lat, this.lon, this.name = '', this.received = false, this.screenshot = false, this.source});
  final AssetEntity asset;
  final String name; // 파일 이름
  final DateTime takenAt;
  Place? place; // 폴더 이름 언어를 바꾸면 다시 찾는다
  final DateTime? nameDate;
  final double? lat;
  final double? lon;

  /// 메신저로 받거나 내려받은 사진으로 보이는가(찍은 날 대신 받은 날이 붙는다).
  final bool received;

  /// 화면 캡처. 위치 없는 사진을 여행에 맞출 때 뺀다.
  final bool screenshot;

  /// 카톡·퀵쉐어로 받은 사진이면 그 출처. 설정에서 끄면 위치가 있어도 정리하지 않는다.
  final ReceivedSource? source;
}

/// 화면 위 오른쪽 아이콘 3개로 바꾸는 모드. 마지막 모드를 기억한다.
enum UiMode { view, organize, trip }

/// 아래 탭 바: 홈·지도·폴더·스탬프. 정리와 여행 모드는 홈에서 들어가는 따로 화면이다.
enum NavTab { home, map, folders, stamps }

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  /// 자동 테스트(integration_test)만 쓴다. 화면이 뜨면 여기에 손잡이가 걸린다.
  @visibleForTesting
  static ScanPageTestApi? testApi;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

/// 에뮬레이터 자동 테스트가 실제 앱 흐름(스캔 → 위치 없는 사진 확인 → 정리)을 부르고 결과를 읽는 손잡이.
/// 화면 동작은 바꾸지 않는다.
@visibleForTesting
abstract class ScanPageTestApi {
  bool get busy;
  bool get scanned;
  String get appFolder;
  int get visitCount;
  List<String> get log;

  /// 스캔한 사진의 파일 이름 → 사진 id.
  Map<String, String> get idsByName;
  Future<void> scan();
  Future<void> openPlan();
  Future<void> setMode(UiMode m);
  void setViewTab(int i);
  void goTab(NavTab t);
  Future<void> setTakeReceived(ReceivedSource src, bool v);

  /// 정리를 요청할 폴더를 경로(예: 'DCIM/Camera/')로 고른다(앨범 고르기 화면 대신).
  Future<void> useFolders(Set<String> rels);

  /// 앱이 읽는 "내 폴더" 목록(경로)과 지도에 보이기.
  Map<String, bool> get myFolders;

  /// 지금 스탬프로 보이는 폴더 이름.
  List<String> get folderStampNames;

  /// 사진 새로고침 버튼과 같은 동작.
  Future<void> refreshPhotos();

  /// 내 폴더에 경로를 바로 넣거나(없는 폴더가 빠지는지 보려고) 지도에 보이기를 바꾼다.
  Future<void> rememberFolder(String key);
  Future<void> setFolderShown(String key, bool shown);

  /// 시작 속도 재기: 지난번 읽은 사진 정보 다시 쓰기를 켜고 끈다(끄면 예전처럼 사진마다 다시 읽음).
  set scanCacheEnabled(bool v);
  Future<void> clearScanCache();

  /// 지난번 결과로 화면을 채우는 데 걸린 시간(ms, 앱을 켤 때와 같은 길). 보여 줄 게 없으면 -1.
  Future<int> showSnapshotMs();

  /// 앨범 고르기 화면 열기(정리된 앨범 테두리 캡처용).
  Future<void> pickAlbums();

  /// 한 번에 읽는 사진 수(시험에서 줄여 여러 번 나눠 읽게 한다).
  set scanPageSize(int n);

  /// 정리 화면이 세는 여행 수(지금 정리할 사진만).
  int get orgTripCount;

  /// 정리 화면 여행 카드의 여행지 글.
  String get tripPlacesText;

  /// 정리 화면 미리보기 폴더: '경로 장수'.
  List<String> get previewFolders;

  /// 무료 개수·쿠폰·평생이용권(시험에서 값을 바꾼다).
  Quota get quota;

  /// 이용권 창 열기([need] 0 이면 설정에서 여는 것과 같다).
  Future<PaywallChoice> openPaywall({int need = 0});
}

class _ScanPageState extends State<ScanPage> with WidgetsBindingObserver implements ScanPageTestApi {
  @override
  bool get busy => _busy || _scanRunning;
  @override
  bool get scanned => _scanned;
  @override
  String get appFolder => _organizer.appFolder;
  @override
  int get visitCount => _visits.length;
  @override
  List<String> get log => List.of(_log);
  @override
  Map<String, String> get idsByName => {for (final s in _items) s.name: s.asset.id};
  @override
  Future<void> scan() => _scan();
  @override
  Future<void> openPlan() => _openPlan();
  @override
  Future<void> setMode(UiMode m) => _setMode(m);
  @override
  void setViewTab(int i) => _setViewTab(i);
  @override
  void goTab(NavTab t) => _goTab(t);
  @override
  Future<void> setTakeReceived(ReceivedSource src, bool v) => _setTakeReceived(src, v);
  @override
  Future<void> useFolders(Set<String> rels) async {
    final live = await MyFolders.liveFolders();
    final want = {for (final r in rels) normRel(r)};
    await _useAlbums(AlbumChoice({
      for (final e in live.entries)
        if (want.contains(e.key)) e.value.id: e.value.name,
    }));
  }

  @override
  Map<String, bool> get myFolders => {for (final f in _myFolders?.all ?? <MyFolder>[]) f.key: f.shown};
  @override
  List<String> get folderStampNames => [for (final f in _folderStamps) f.name];
  @override
  Future<void> refreshPhotos() => _refreshPhotos();
  @override
  set scanCacheEnabled(bool v) {
    _cacheOn = v;
    CityDb.memoEnabled = v;
    CityDb.clearMemo();
  }

  @override
  Future<void> clearScanCache() async {
    await _store?.clearScanCache();
    CityDb.clearMemo();
  }

  @override
  Future<void> pickAlbums() => _pickAlbums();
  @override
  set scanPageSize(int n) => _scanPageSize = n < 1 ? 1 : n;
  @override
  int get orgTripCount => _orgVisits.length;
  @override
  String get tripPlacesText => _tripPlaces(AppLocalizations.of(context));
  @override
  List<String> get previewFolders =>
      _orgVisits.isEmpty ? const [] : [for (final e in _previewEntries()) '${e.segments.join('/')} ${e.count}'];
  @override
  Quota get quota => _quota;
  @override
  Future<PaywallChoice> openPaywall({int need = 0}) => showPaywall(context, quota: _quota, store: _store, need: need);

  @override
  Future<int> showSnapshotMs() async {
    final sw = Stopwatch()..start();
    final ok = await _showSnapshot();
    return ok ? sw.elapsedMilliseconds : -1;
  }

  @override
  Future<void> rememberFolder(String key) async {
    final mf = await _folders();
    mf.add(normRel(key), folderLeaf(key));
    await mf.save();
  }

  @override
  Future<void> setFolderShown(String key, bool shown) async {
    final mf = await _folders();
    mf.setShown(normRel(key), shown);
    await mf.save();
  }

  final _log = <String>[];
  late final _organizer = Organizer(
    onPicked: (v) async => _store?.setSetting('picked_folder', v),
    onJournal: (j) async {
      final s = _store;
      if (s != null) await JournalStore(s).add(j);
      if (mounted) setState(() => _lastJournal = j);
    },
  )..log = _addLog;
  final _items = <Scanned>[];
  List<Visit> _visits = [];
  Map<String, Suggestion> _suggestions = {};
  List<LooseBatch> _batches = []; // 위치 없는 사진 묶음(함께 받거나 연달아 찍은 것)
  Quota _quota = Quota();
  StreamSubscription<PurchaseState>? _purchaseSub;
  AppStore? _store;
  int _done = 0;
  int _total = 0;
  bool _busy = false;
  String _folderLangSetting = 'auto'; // 'auto' = 앱 언어 따라가기
  static final _defaultPattern = FolderPattern.standard.copyWith(countryParent: false);
  FolderPattern _pattern = _defaultPattern;
  UiMode _mode = UiMode.view;
  int _viewTab = 0; // 뷰 안의 화면(0 지도 앨범·1 폴더 미리보기·2 나라 스탬프·3 사진 목록)
  NavTab _tab = NavTab.home; // 아래 탭 바에서 고른 탭
  final _viewKey = GlobalKey(); // 탭을 오가도 지도·정렬 상태가 남게 뷰 화면 하나를 계속 쓴다.
  bool _citySub = false; // 설정 > 분류 깊이: 나라 > 도시
  bool _showRoute = false; // 설정 > 지도에 이동 경로(기본 끔)
  LooseConfirm _looseConfirm = LooseConfirm.batch; // 위치 없는 사진 확인 방식
  List<ViewTrip>? _viewCache;
  List<String>? _pickedPhotos; // '사진 고르기'로 고른 사진만 정리할 때
  final Set<String> _organizedIds = {}; // 이번에 정리를 마친 사진·동영상(다시 세지 않는다). 새로 고르거나 되돌리면 비운다.
  bool _manageMedia = false;
  // 전체 스캔 대신 기본은 지난 1달. 앨범과 기간을 골라 필요한 사진만 불러온다.
  PeriodPreset _preset = PeriodPreset.lastMonth;
  AlbumChoice _albums = const AlbumChoice({});
  TripStore? _trips;
  TripPlan? _trip;
  bool _collecting = false;
  bool _devTrip = false; // 개발자 메뉴: 여행자 모드(시험 중) 켜기. 끄면 모드 버튼도 숨고 저절로 모으지도 않는다.

  DateTime? _customStart;
  DateTime? _customEnd;
  bool _scanned = false;
  bool _limited = false; // 사진 접근이 '일부만 허용'
  bool _includeHome = false; // 국내(집 나라) 사진도 정리
  OrganizeJournal? _lastJournal; // 홈의 '최근 정리 되돌리기'(아직 되돌리지 않은 가장 최근 기록)
  bool _farDomestic = true; // 먼 국내 여행(제주·오키나와 등)은 국내 사진을 넣지 않아도 정리
  bool _attachAirport = true; // 출국·귀국 때 국내 공항에서 찍은 사진도 그 여행에 넣기
  AirportIndex _airports = AirportIndex.empty;
  List<FolderStamp> _folderStamps = const []; // 직접 정리한 폴더로 얻은 스탬프
  // 받은 사진도 여행 폴더에 넣을지(출처마다). 기본은 넣지 않음.
  bool _takeKakao = true;
  bool _takeQuickShare = true;

  bool _skipped(Scanned s) =>
      s.screenshot ||
      switch (s.source) {
        ReceivedSource.kakao => !_takeKakao,
        ReceivedSource.quickShare => !_takeQuickShare,
        null => false,
      };
  String? _home;
  List<PhotoPoint> _points = [];

  /// 앨범을 골라 읽었을 때 사진 id → 앨범 id(같은 앨범의 같은 나라 여행을 합치는 데 쓴다).
  final Map<String, String> _albumOf = {};
  String? _pickedSaved; // 저장해 둔 고른 폴더(권한이 사라졌는지 보려고)

  @override
  void initState() {
    super.initState();
    ScanPage.testApi = this;
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _purchaseSub?.cancel();
    super.dispose();
  }

  // 앱이 읽는 폴더 목록("내 폴더"). 정리를 요청한 폴더와 정리가 끝난 폴더만 들어간다(갤러리 전체는 읽지 않음).
  MyFolders? _myFolders;
  bool _seedMyFolders = false; // 처음 실행: 예전에 앱이 만든 폴더와 고른 앨범으로 채운다
  Set<String> _hiddenAlbumIds = {}; // "지도에 보이기"를 끈 폴더의 앨범 id

  Set<String> _viewOnly = {}; // 지도에만 쓰는 내 폴더의 앨범 id(정리 대상이 아님)

  Future<MyFolders> _folders() async => _myFolders ??= await MyFolders.load(_store);

  /// 내 폴더를 지금 갤러리에서 찾는다. 지웠거나 옮긴 폴더는 찾아다니지 않고 목록에서 뺀다.
  /// 처음 한 번은 예전 버전에서 앱이 만든 폴더(맨 위 앱 폴더 아래)와 고른 앨범으로 채운다.
  Future<(MyFolders, Map<String, AssetPathEntity>)> _resolveMyFolders() async {
    final mf = await _folders();
    final live = await MyFolders.liveFolders();
    if (_seedMyFolders) {
      _seedMyFolders = false;
      final roots = {for (final lang in const ['ko', 'en', 'ja', 'zh']) '/${rootFolderName(lang)}/'};
      for (final e in live.entries) {
        final mine = roots.any((r) => '/${e.key}'.contains(r)) || _albums.names.containsKey(e.value.id);
        if (mine) mf.add(e.key, e.value.name);
      }
      await mf.save();
      _addLog('my folders seeded ${mf.all.length}');
    }
    final r = await mf.resolve(live);
    if (r.gone.isNotEmpty) _addLog('my folders gone ${r.gone.length}');
    return (mf, r.found);
  }

  /// 지도에 보이기가 켜진 내 폴더 가운데 정리를 요청한 폴더가 아닌 것.
  Future<List<AssetPathEntity>> _mapOnlyPaths() async {
    if (!Platform.isAndroid && !Platform.isIOS) return const [];
    final (mf, found) = await _resolveMyFolders();
    final shown = mf.shownKeys;
    return [
      for (final e in found.entries)
        if (shown.contains(e.key) && !_albums.names.containsKey(e.value.id)) e.value,
    ];
  }

  /// 갤러리 앨범을 "내 폴더"에 넣는다(다시 지정하면 지도에 보이기도 다시 켠다).
  Future<void> _rememberAlbums(Map<String, String> ids) async {
    if (ids.isEmpty || !(Platform.isAndroid || Platform.isIOS)) return;
    final mf = await _folders();
    final live = await MyFolders.liveFolders();
    for (final e in live.entries) {
      if (ids.containsKey(e.value.id)) mf.add(e.key, e.value.name);
    }
    await mf.save();
  }

  /// 사진 새로고침: 사용자가 누를 때만, 정리를 요청했거나 정리한 폴더만 다시 읽는다.
  Future<void> _refreshPhotos() async {
    if (_busy || _scanRunning) return;
    _addLog('refresh photos');
    await _scan();
  }

  // "미디어 관리" 설정 화면에서 돌아오면 다시 확인한다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshManageMedia();
      _collectTrip();
    }
  }

  /// 평생이용권을 플레이에서 확인한다(다시 깔았을 때 되살리고, 환불됐으면 거둔다).
  /// 나중에 끝나는 결제(편의점 결제 등)도 여기서 받는다.
  Future<void> _checkLifetime() async {
    _purchaseSub ??= PlayBilling.instance.purchases.listen((st) async {
      if (st == PurchaseState.purchased && !_quota.owned) {
        _quota.owned = true;
        await _quota.save(_store);
        if (mounted) setState(() {});
      }
    });
    final st = await PlayBilling.instance.owned();
    if (st == null) return; // 플레이에 연결 못 함: 저장된 값 그대로
    final own = st == PurchaseState.purchased;
    if (own != _quota.owned && st != PurchaseState.pending) {
      _quota.owned = own;
      await _quota.save(_store);
      _addLog('lifetime ${own ? 'restored' : 'not owned'}');
      if (mounted) setState(() {});
    }
  }

  Future<void> _init() async {
    final s = await AppStore.open();
    _store = s;
    _quota = await Quota.load(s);
    unawaited(_checkLifetime());
    lookNotifier.value = lookById(await s.setting('look'));
    // 기본 색이 핑크에서 보라(앱 아이콘 핀 색)로 바뀌었다. 예전 기본(핑크)을 쓰던 사람도 한 번만 보라로 옮긴다.
    if (await s.setting('skin_purple_default') == null) {
      final cur = await s.setting('skin');
      if (cur == null || cur == 'pink') await s.setSetting('skin', 'purple');
      await s.setSetting('skin_purple_default', '1');
    }
    skinNotifier.value = skinFromSetting(await s.setting('skin'), await s.setting('skin_photo'));
    // 한 번 고른 폴더와 폴더 규칙은 기억해서 다시 묻지 않는다.
    _pickedSaved = await s.setting('picked_folder');
    final kept = await _organizer.restorePicked(_pickedSaved);
    final pattern = await s.setting('folder_pattern');
    final style = await s.setting('folder_style');
    final rule = await s.setting('folder_rule');
    final depth = await s.setting('folder_depth');
    final devTrip = await s.setting('dev_trip') == '1';
    final citySub = await s.setting('city_subfolder') == '1';
    final route = await s.setting('show_route') == '1';
    final looseConfirm = await s.setting('loose_confirm');
    final lang = await s.setting('folder_lang');
    final albums = await s.setting('scan_albums');
    final period = await s.setting('period');
    final customStart = await s.setting('period_start');
    final customEnd = await s.setting('period_end');
    _trips = TripStore(s);
    final trip = await _trips!.load();
    final includeHome = await s.setting('include_home') == '1';
    final farDomestic = await s.setting('far_domestic') != '0';
    final attachAirport = await s.setting('attach_airport') != '0';
    // 받은 사진(카톡·퀵쉐어·에어드랍)은 정한 적이 없으면 넣는다(정리 2단계에서 끌 수 있다).
    // 12/20부터 받은 사진은 기본으로 넣는다(정리 화면의 스위치를 없앴다). 예전 화면에서 꺼 둔 값은 한 번만 켜 준다.
    if (await s.setting('received_auto') == null) {
      await s.setSetting('take_kakao', '1');
      await s.setSetting('take_quickshare', '1');
      await s.setSetting('received_auto', '1');
    }
    final takeKakao = await s.setting('take_kakao') != '0';
    final takeQuickShare = await s.setting('take_quickshare') != '0';
    final manage = Platform.isAndroid && await AndroidStorage.canManageMedia();
    _seedMyFolders = !await MyFolders.saved(s);
    await loadShortNames(s);
    _myFolders = await MyFolders.load(s);
    await _loadLastJournal();
    if (!mounted) return;
    setState(() {
      // 예전 버전의 '규칙 + 깊이' 설정은 같은 모양의 새 형식으로 옮겨 준다.
      // '나라 폴더 안에 넣기'는 없앴다. 도시 폴더는 설정의 분류 깊이로 정한다.
      _pattern = (FolderPattern.decode(pattern) ??
              FolderStyle.values.firstWhere((f) => f.name == style, orElse: () => legacyStyle(rule, depth)).pattern)
          .copyWith(countryParent: false);
      _devTrip = travelModeVisible(devMenuEnabled: kDevMenuEnabled, savedEnabled: devTrip);
      // 아래 탭 배치부터는 늘 홈에서 시작한다(정리·여행은 홈에서 들어가는 화면).
      _citySub = citySub;
      _showRoute = route;
      _looseConfirm = looseConfirm == 'each' ? LooseConfirm.each : LooseConfirm.batch;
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
      _farDomestic = farDomestic;
      _attachAirport = attachAirport;
      _takeKakao = takeKakao;
      _takeQuickShare = takeQuickShare;
    });
    // none: 아직 고른 적 없음, kept: 기억함, lost: 저장은 됐지만 권한이 사라짐(앱 재설치 등)
    final picked = _pickedSaved == null ? 'none' : (kept ? 'kept' : 'lost');
    _addLog('app build $appBuild, ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
    _addLog('picked folder: $picked, manage media: $manage');
    await _collectTrip();
    // 사진 권한이 이미 있으면 묻지 않고 기억해 둔 앨범·기간으로 바로 불러온다(뷰모드에 보여 주려고).
    const option = PermissionRequestOption(
      androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: true),
    );
    final ps = await PhotoManager.getPermissionState(requestOption: option);
    if (!ps.hasAccess || !mounted) return;
    // 정리를 요청한 폴더와 내 폴더(정리한 폴더)만 읽는다. 둘 다 없으면 갤러리를 읽지 않는다.
    // 지난번 결과가 있으면 그것부터 바로 보여 주고(기다림 없음), 갤러리에서 바뀐 것은 뒤에서 조용히 다시 읽어 고친다.
    if (await _showSnapshot()) {
      unawaited(_scan(quiet: true));
    } else {
      await _scan();
    }
  }

  Future<void> _setMode(UiMode m) async {
    setState(() => _mode = m);
    await _store?.setSetting('ui_mode', m.name);
  }

  Future<void> _setCitySub(bool v) async {
    setState(() {
      _citySub = v;
      _viewCache = null;
    });
    await _store?.setSetting('city_subfolder', v ? '1' : '0');
  }

  Future<void> _setShowRoute(bool v) async {
    setState(() => _showRoute = v);
    await _store?.setSetting('show_route', v ? '1' : '0');
  }

  /// 뷰모드에 넘길 여행들. 방문·표지·폴더 규칙이 바뀔 때만 새로 만든다.
  List<ViewTrip> get _viewTrips {
    final cached = _viewCache;
    if (cached != null) return cached;
    final all = _summaries();
    final out = <ViewTrip>[];
    for (var i = 0; i < _visits.length; i++) {
      final v = _visits[i];
      // 여행 나라 이름은 그 나라에서 찍은 사진에서. 출국 날 공항 사진이 맨 앞이라 첫 사진을 쓰면 '대한민국'이 됐다.
      final tripCountry = all[i].country;
      final airportIds = {for (final p in v.airportPhotos) p.id};
      final photos = <ViewPhoto>[];
      for (final p in v.photos) {
        // "지도에 보이기"를 끈 폴더의 사진은 지도·스탬프에 넣지 않는다.
        if (_hiddenAlbumIds.contains(_albumOf[p.id])) continue;
        final sc = _byId(p.id);
        final pl = sc.place;
        if (pl == null || sc.lat == null || sc.lon == null) continue;
        final atAirport = airportIds.contains(p.id);
        photos.add(ViewPhoto(
          asset: sc.asset,
          takenAt: sc.takenAt,
          name: sc.name,
          lat: sc.lat!,
          lon: sc.lon!,
          cc: atAirport ? v.countryCode : pl.countryCode,
          country: atAirport ? tripCountry : pl.countryName,
          city: atAirport ? null : pl.cityName,
          airport: atAirport,
        ));
      }
      if (photos.isEmpty) continue;
      photos.sort((a, b) => a.takenAt.compareTo(b.takenAt));
      out.add(ViewTrip(
        visit: v,
        country: tripCountry,
        photos: photos,
        folders: [
          for (final e in all[i].cityCounts.entries)
            FolderEntry(segmentsFor(_pattern, all[i], e.key, all, citySub: _citySub), e.value,
                countryCode: v.countryCode),
        ],
      ));
    }
    return _viewCache = out;
  }

  Future<void> _setCover(ViewTrip t, String id) async {
    setState(() {
      t.visit.coverId = id;
      _viewCache = null;
    });
    await _store?.setCover(Scope.visit, ScopeKey.visit(t.visit), id);
  }

  /// 여행 모드: 앱을 열거나 앱으로 돌아올 때 여행 기간에 찍은 새 사진을 모은다.
  Future<void> _collectTrip() async {
    final t = _trip, ts = _trips;
    if (!_devTrip || t == null || ts == null || _collecting || !t.enabled) return;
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

  /// 정리한 폴더(앱 폴더 아래, 또는 정리로 사진을 넣은 내 폴더)의 앨범 id. 앨범 고르기에서 테두리로 보여 준다.
  Future<Set<String>> _organizedAlbumIds() async {
    if (!Platform.isAndroid) return {};
    final done = <String>{...((jsonDecode(await _store?.setting('organized_folders') ?? '[]') as List).cast<String>())};
    final live = await MyFolders.liveFolders();
    return {
      for (final e in live.entries)
        if (e.key.startsWith('Pictures/${_organizer.appFolder}/') || done.contains(e.key)) e.value.id,
    };
  }

  /// 갤러리처럼 앨범을 골라 그 앨범만 불러온다.
  Future<void> _pickAlbums() async {
    if (!await _ensurePhotoPermission()) {
      if (mounted) _addLog(AppLocalizations.of(context).permissionDenied);
      return;
    }
    final organized = await _organizedAlbumIds();
    if (!mounted) return;
    final r = await Navigator.push<AlbumChoice>(
      context,
      MaterialPageRoute(builder: (_) => AlbumPickerPage(initial: _albums, store: _store, organized: organized)),
    );
    if (r == null || r.isAll) return;
    await _useAlbums(r);
  }

  Future<void> _useAlbums(AlbumChoice r) async {
    setState(() {
      _albums = r;
      _pickedPhotos = null;
      _organizedIds.clear();
    });
    await _store?.setSetting('scan_albums', jsonEncode(r.names));
    await _rememberAlbums(r.names);
    await _scan();
  }

  /// 정리 3단계: 이미 정리된 폴더를 사용자가 직접 고른다. 고른 뒤 GPS 로 다시 나눌지 묻고,
  /// 아니라고 하면 사진은 옮기지 않고 폴더 이름만 바꾼다(이름은 1단계 양식, 사진 위치로 확인하거나 폴더 이름으로 추측).
  Future<void> _pickRenameFolders() async {
    if (!await _ensurePhotoPermission()) {
      if (mounted) _addLog(AppLocalizations.of(context).permissionDenied);
      return;
    }
    if (!mounted) return;
    final r = await Navigator.push<AlbumChoice>(
      context,
      MaterialPageRoute(builder: (_) => AlbumPickerPage(initial: const AlbumChoice({}), store: _store, forRename: true)),
    );
    if (r == null || r.isAll || !mounted) return;
    await _rememberAlbums(r.names);
    if (!mounted) return;
    final regroup = await _askRegroup(r.names.values.toList());
    if (regroup == null || !mounted) return;
    _addLog('organize: picked ${r.names.length} sorted folder(s), regroup $regroup');
    if (regroup) {
      await _useAlbums(r);
    } else {
      await _openRename(r.names.keys.toSet());
    }
  }

  /// 이미 정리된 폴더를 골랐을 때: GPS 로 다시 나눌지(true), 이름만 바꿀지(false), 닫았는지(null).
  Future<bool?> _askRegroup(List<String> names) {
    final l = AppLocalizations.of(context);
    final shown = names.take(4).join(', ') + (names.length > 4 ? ' ${l.regroupMore(names.length - 4)}' : '');
    return showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.regroupTitle),
        content: Text(l.regroupBody(shown), style: const TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.regroupRenameOnly)),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.regroupGps)),
        ],
      ),
    );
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
    setState(() {
      _pattern = f;
      _viewCache = null;
    });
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
    setState(() {
      _pickedPhotos = r;
      _organizedIds.clear();
    });
    await _scan();
  }

  Future<void> _clearPickedPhotos() async {
    setState(() => _pickedPhotos = null);
    await _scan();
  }

  List<PhotoPoint> _buildPoints() => [
        for (final s in _items)
          PhotoPoint(
            id: s.asset.id,
            takenAt: s.takenAt,
            countryCode: s.place?.countryCode,
            city: s.place?.cityName,
            airport: s.lat != null && s.lon != null && _airports.near(s.lat!, s.lon!) != null,
            lat: s.lat,
            lng: s.lon,
          ),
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

  Future<void> _setAttachAirport(bool v) async {
    setState(() => _attachAirport = v);
    await _store?.setSetting('attach_airport', v ? '1' : '0');
    if (_scanned) await _regroup();
  }

  Future<void> _loadLastJournal() async {
    final s = _store;
    if (s == null || !Platform.isAndroid) return;
    final list = await JournalStore(s).load();
    final j = list.where((x) => !x.undone).firstOrNull;
    if (mounted) setState(() => _lastJournal = j);
  }

  /// 되돌리면 사진이 원래 폴더로 돌아가므로 다시 정리할 수 있게 센다.
  Future<void> _afterUndo() async {
    setState(_organizedIds.clear);
    await _refreshPhotos();
  }

  Future<void> _undoLast() async {
    final s = _store, j = _lastJournal;
    if (s == null || j == null) return;
    await undoJournal(context, JournalStore(s), j, onUndone: _afterUndo);
    await _loadLastJournal();
  }

  Future<void> _setFarDomestic(bool v) async {
    setState(() => _farDomestic = v);
    await _store?.setSetting('far_domestic', v ? '1' : '0');
    if (_scanned) await _regroup();
    if (_scanned) unawaited(_loadFolderStamps());
  }

  Future<void> _setIncludeHome(bool v) async {
    setState(() => _includeHome = v);
    await _store?.setSetting('include_home', v ? '1' : '0');
    if (_scanned) await _regroup();
    if (_scanned) unawaited(_loadFolderStamps());
  }

  /// 받은 사진(카톡·퀵쉐어)을 여행 폴더에 넣을지. 다시 스캔하지 않고 다시 묶는다.
  Future<void> _setTakeReceived(ReceivedSource src, bool v) async {
    setState(() {
      if (src == ReceivedSource.kakao) {
        _takeKakao = v;
      } else {
        _takeQuickShare = v;
      }
    });
    await _store?.setSetting(src == ReceivedSource.kakao ? 'take_kakao' : 'take_quickshare', v ? '1' : '0');
    if (_scanned) await _regroup();
  }

  /// 스캔한 사진으로 방문을 다시 묶는다(국내 포함을 바꿀 때 다시 스캔하지 않도록).
  Future<void> _regroup() async {
    _index = null;
    // 사진을 직접 골랐으면 국내 사진이라도 정리한다(고른 뜻이 있으니까).
    // 설정에서 뺀 받은 사진(카톡·퀵쉐어)은 위치가 있어도 여행에 넣지 않는다.
    final skip = {for (final s in _items) if (_skipped(s)) s.asset.id};
    _visits = groupVisits(skip.isEmpty ? _points : [for (final p in _points) if (!skip.contains(p.id)) p],
        homeCountry: _home,
        includeHome: _includeHome || _pickedPhotos != null,
        attachAirport: _attachAirport,
        farDomesticKm: _farDomestic ? farDomesticDefaultKm : null);
    _logTrips();
    // 화면 캡처는 날짜가 여행 중이어도 여행 폴더에 넣자고 하지 않는다.
    final looseScans = _items.where((s) => s.place == null && !s.screenshot && !skip.contains(s.asset.id)).toList();
    final loose = [
      for (final s in looseScans) LoosePhoto(id: s.asset.id, takenAt: s.takenAt, nameDate: s.nameDate),
    ];
    final between = <String>{};
    _suggestions = {for (final g in suggestForLoosePhotos(loose, _visits, ambiguous: between)) g.photoId: g};
    if (between.isNotEmpty) _addLog('loose between two trips ${between.length}');
    _batches = groupLooseBatches([
      for (var k = 0; k < loose.length; k++)
        LooseItem(
          id: loose[k].id,
          when: effectiveTime(loose[k]),
          received: looseScans[k].received,
          suggestion: _suggestions[loose[k].id],
          ambiguous: between.contains(loose[k].id),
        ),
    ], _visits);
    // 직접 고른 앨범 안의 같은 나라 사진은 날짜가 떨어져도 한 여행 폴더로.
    // 위치 없는 사진 추천은 합치기 전 날짜로 맞춘 뒤, 합친 여행으로 옮긴다.
    if (_albumOf.isNotEmpty && _pickedPhotos == null) {
      final before = _visits.length;
      final into = <Visit, Visit>{};
      _visits = mergeByAlbum(_visits, _albumOf, homeCountry: _home, into: into);
      if (into.isNotEmpty) {
        _addLog('album merge: trips $before -> ${_visits.length}');
        _suggestions = {
          for (final e in _suggestions.entries)
            e.key: into[e.value.visit] == null
                ? e.value
                : Suggestion(
                    photoId: e.value.photoId,
                    visit: into[e.value.visit]!,
                    city: e.value.city,
                    reason: e.value.reason,
                    usedFileNameDate: e.value.usedFileNameDate,
                    when: e.value.when,
                  ),
        };
        for (final b in _batches) {
          final t = into[b.visit];
          if (t != null) b.visit = t;
        }
      }
    }
    // 앱 안에 저장해 둔 표지를 다시 불러온다.
    for (final v in _visits) {
      v.coverId = await _store?.cover(Scope.visit, ScopeKey.visit(v));
    }
    _viewCache = null;
    if (mounted) setState(() {});
  }

  /// 여행 묶음을 기록에 남긴다(문제를 찾을 때 쓰는 개발자 기록). 나라 코드·날짜·장수만, 사진 위치는 남기지 않는다.
  void _logTrips() {
    String md(DateTime d) => '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final located = _points.where((p) => p.countryCode != null).length;
    final airport = _points.where((p) => p.airport).length;
    final homeShots = _points.where((p) => p.countryCode == _home).length;
    _addLog('trips: home $_home, located $located, home photos $homeShots, airport photos $airport, '
        'airports loaded ${!_airports.isEmpty}, attach $_attachAirport, include home ${_includeHome || _pickedPhotos != null}');
    for (final v in _visits.take(30)) {
      final edge = v.airportPhotos.length;
      final edgeAirport = v.airportPhotos.where((p) => p.airport && _points.any((q) => q.id == p.id && q.airport)).length;
      _addLog('trip ${v.countryCode} ${md(v.start)}~${md(v.end)} photos ${v.photos.length}, '
          'edge $edge (airport $edgeAirport)${v.countryCode == _home ? ' [home]' : ''}');
    }
  }

  void _addLog(String s) {
    final t = DateTime.now().toIso8601String().substring(11, 19);
    setState(() => _log.insert(0, '$t $s'));
  }

  bool _scanRunning = false;
  bool _scanAgain = false; // 읽는 중에 다시 읽기를 부탁받으면 끝난 뒤 한 번 더
  bool _refreshing = false; // 지난번 결과를 보여 준 채 뒤에서 다시 읽는 중(화면은 막지 않음)
  bool _cacheOn = true; // 지난번 읽은 사진 정보를 다시 쓰기(자동 테스트에서 끄고 시간을 잰다)

  /// 스캔이 이미 돌고 있으면 또 시작하지 않는다(두 스캔이 겹치면 목록이 비어 버림).
  Future<void> _scan({bool quiet = false, bool snapshot = false, Map<String, ScanRow>? cache}) async {
    if (_scanRunning) {
      if (!snapshot) _scanAgain = true;
      return;
    }
    _scanRunning = true;
    try {
      await _scanOnce(quiet: quiet, snapshot: snapshot, cache: cache);
      while (_scanAgain && mounted) {
        _scanAgain = false;
        await _scanOnce();
      }
    } finally {
      _scanRunning = false;
      if (mounted) setState(() {});
    }
  }

  /// 앱을 켜면 지난번에 읽은 결과를 바로 보여 준다(사진을 다시 읽지 않음). 보여 줬으면 true.
  Future<bool> _showSnapshot() async {
    final s = _store;
    if (s == null || !_cacheOn) return false;
    final c = await s.scanCache();
    if (!c.values.any((r) => r.last)) return false;
    final sw = Stopwatch()..start();
    await _scan(snapshot: true, cache: c);
    _addLog('snapshot shown ${_items.length} photos in ${sw.elapsedMilliseconds}ms');
    return _items.isNotEmpty;
  }

  /// [quiet]: 지금 화면을 그대로 둔 채 다시 읽고 끝나면 바꾼다. [snapshot]: 지난번 결과로만 화면을 채운다(사진을 읽지 않음).
  Future<void> _scanOnce({bool quiet = false, bool snapshot = false, Map<String, ScanRow>? cache}) async {
    final l = AppLocalizations.of(context);
    if (!await _ensurePhotoPermission()) {
      _addLog(l.permissionDenied);
      return;
    }
    if (!snapshot && Platform.isAndroid && !await Permission.accessMediaLocation.isGranted) {
      final st = await Permission.accessMediaLocation.request();
      _addLog('ACCESS_MEDIA_LOCATION: $st');
    }
    if (_pickedPhotos == null && _albums.isAll && (await _folders()).shownKeys.isEmpty) {
      // 갤러리 전체는 읽지 않는다. 정리를 요청할 폴더를 고르면 그때 읽는다.
      _addLog('no folders picked');
      setState(() {
        _items.clear();
        _albumOf.clear();
        _visits = [];
        _viewCache = null;
        _scanned = false;
        _busy = false;
        _refreshing = false;
      });
      await _loadFolderStamps();
      return;
    }
    if (quiet) {
      setState(() => _refreshing = true);
    } else {
      setState(() {
        _busy = !snapshot;
        _items.clear();
        _albumOf.clear();
        _index = null;
        _visits = [];
        _suggestions = {};
        _batches = [];
        _viewCache = null;
        _done = 0;
      });
    }
    // 조용히 다시 읽을 때는 새 목록에 모았다가 끝나면 한 번에 바꾼다(그동안 지난 화면이 그대로 보임).
    final items = quiet ? <Scanned>[] : _items;
    final albumOf = quiet ? <String, String>{} : _albumOf;
    // 지난번 읽은 사진 정보: 바뀌지 않은 사진(수정 시각이 같음)은 위치·찍은 날을 다시 읽지 않는다.
    final known = !_cacheOn ? <String, ScanRow>{} : (cache ?? await _store?.scanCache() ?? <String, ScanRow>{});
    final rows = <String, ScanRow>{};
    var reread = 0;
    final sw = Stopwatch()..start();
    final db = await CityDb.open();
    final lang = _folderLang;
    if (_airports.isEmpty) _airports = AirportIndex(await db.airports());
    _addLog('city db open ${sw.elapsedMilliseconds}ms');
    final picked = _pickedPhotos;
    // 사진을 직접 골랐으면 기간과 앨범은 보지 않는다.
    final period = picked != null
        ? ScanPeriod.resolve(PeriodPreset.all, now: DateTime.now())
        : ScanPeriod.resolve(_preset, now: DateTime.now(), customStart: _customStart, customEnd: _customEnd);
    // viewOnly: 지도에만 쓰는 내 폴더 사진(기간을 보지 않고, 위치 없는 사진은 넣지 않는다).
    Future<void> add(AssetEntity a, {bool viewOnly = false, String? album}) async {
      final hit = known[a.id];
      final fresh = hit != null && hit.mod == (a.modifiedDateSecond ?? 0) && hit.type == a.typeInt;
      final title = fresh ? hit.title : await a.titleAsync;
      final nameDate = dateFromFileName(title);
      if (!viewOnly && !period.contains(a.createDateTime, nameDate: nameDate)) return;
      double lat, lon;
      DateTime taken;
      if (fresh) {
        lat = hit.lat;
        lon = hit.lon;
        taken = DateTime.fromMillisecondsSinceEpoch(hit.taken);
      } else {
        reread++;
        final ll = await a.latlngAsync();
        lat = ll?.latitude ?? 0;
        lon = ll?.longitude ?? 0;
        taken = a.createDateTime;
        // 안드로이드는 동영상 위치를 사진처럼 주지 않는다. 동영상 안에 적힌 위치·날짜를 직접 읽는다.
        if (Platform.isAndroid && a.type == AssetType.video && lat == 0 && lon == 0) {
          final meta = await AndroidStorage.videoMeta(mediaKey(a));
          final at = parseIso6709(meta?['location']);
          if (at != null) (lat, lon) = at;
          final d = parseVideoDate(meta?['date'])?.toLocal();
          if (d != null && d.difference(taken).abs() > const Duration(days: 1)) taken = d;
        }
      }
      final row = rows[a.id] = ScanRow(
        id: a.id,
        mod: a.modifiedDateSecond ?? 0,
        type: a.typeInt,
        w: a.width,
        h: a.height,
        created: a.createDateSecond ?? 0,
        rel: Platform.isAndroid ? a.relativePath : null,
        title: title,
        lat: lat,
        lon: lon,
        taken: taken.millisecondsSinceEpoch,
        album: album,
        viewOnly: viewOnly,
      );
      Place? place;
      if (lat != 0 || lon != 0) {
        place = await db.nearest(lat, lon, lang: lang);
      }
      if (viewOnly && place == null) return;
      final rel = Platform.isAndroid ? a.relativePath : null;
      row.last = true;
      items.add(Scanned(a, taken, place, place == null ? nameDate : null,
          lat: place == null ? null : lat,
          lon: place == null ? null : lon,
          name: title,
          received: place == null && looksReceived(relativePath: rel, title: title),
          source: receivedSource(relativePath: rel, title: title),
          // 캡처·화면 녹화는 위치가 있어도 여행 사진이 아니라서 옮기지 않는다(정리 2단계).
          screenshot: looksScreenshot(relativePath: rel, title: title, isIos: Platform.isIOS, iosSubtype: a.subtype)));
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
      await _finishScan(sw, all: false, rows: rows, quiet: quiet, snapshot: snapshot, reread: reread, items: items, albumOf: albumOf);
      return;
    }
    if (snapshot) {
      // 지난번 결과만으로 채운다(갤러리를 읽지 않으므로 바로 끝난다).
      final last = [for (final r in known.values) if (r.last) r];
      _viewOnly = {for (final r in last) if (r.viewOnly && r.album != null) r.album!};
      for (final r in last) {
        final a = AssetEntity(
          id: r.id,
          typeInt: r.type,
          width: r.w,
          height: r.h,
          createDateSecond: r.created,
          modifiedDateSecond: r.mod,
          relativePath: r.rel,
          title: r.title,
        );
        if (r.album != null) albumOf[r.id] = r.album!;
        await add(a, viewOnly: r.viewOnly, album: r.album);
      }
      await _finishScan(sw, all: true, rows: rows, quiet: quiet, snapshot: true, reread: reread, items: items, albumOf: albumOf);
      return;
    }
    _addLog('period ${_preset.name} ${period.from ?? '-'} ~ ${period.to ?? '-'}');
    // 기기 목록에서는 넓게 거르고(빠름), 정확한 판정은 사진마다 한다(파일 이름 날짜까지 반영).
    // 크기 정보가 비어 있는 사진도 빠지지 않게 한다(media_filter.dart).
    var filter = allMediaFilter();
    if (!period.isAll) {
      final w = period.widened();
      filter = allMediaFilter(
        created: DateTimeCond(
          min: w.from ?? DateTime(1970),
          max: w.to ?? DateTime.now().add(const Duration(days: 1)),
        ),
      );
    }
    // 정리를 요청한 폴더만 읽는다(갤러리 전체는 읽지 않음). 동영상도 함께(동영상 권한을 거절하면 사진만).
    final type = await mediaTypeAllowed(ask: true);
    _addLog('media ${type == RequestType.common ? 'photos+videos' : 'photos only (video permission off)'}');
    var paths = _albums.isAll
        ? <AssetPathEntity>[]
        : await PhotoManager.getAssetPathList(type: type, hasAll: false, filterOption: filter);
    if (!_albums.isAll) {
      // 지웠거나 옮긴 폴더는 찾아다니지 않고 고른 목록에서 뺀다(안드로이드는 폴더 이름이 바뀌면 앨범 id 도 바뀐다).
      final live = {for (final p in paths) p.id};
      final gone = _albums.names.keys.where((k) => !live.contains(k)).toList();
      if (gone.isNotEmpty) {
        _addLog('albums gone ${gone.length}');
        final kept = Map.of(_albums.names)..removeWhere((k, _) => gone.contains(k));
        _albums = AlbumChoice(kept);
        await _store?.setSetting('scan_albums', jsonEncode(kept));
      }
      paths = paths.where((p) => _albums.names.containsKey(p.id)).toList();
    }
    // 정리가 끝난 내 폴더 가운데 지도에 보이기가 켜진 폴더: 지도·스탬프에만 쓴다(기간과 상관없이, 정리 대상은 아님).
    final mapOnly = await _mapOnlyPaths();
    _viewOnly = {for (final p in mapOnly) p.id};
    _addLog('albums ${_albums.names.values.join(', ')}, my folders ${mapOnly.length}');
    if (paths.isEmpty && mapOnly.isEmpty) {
      setState(() {
        _busy = false;
        _refreshing = false;
        _scanned = !_albums.isAll;
        _visits = [];
      });
      await _loadFolderStamps();
      return;
    }
    _total = 0;
    for (final pth in [...paths, ...mapOnly]) {
      _total += await pth.assetCountAsync;
    }
    final size = _scanPageSize;
    var checked = 0;
    final seen = <String>{}; // iOS 는 한 사진이 여러 앨범에 있을 수 있다
    for (final (pth, viewOnly) in [for (final p in paths) (p, false), for (final p in mapOnly) (p, true)]) {
      final count = await pth.assetCountAsync;
      for (var page = 0; page * size < count; page++) {
      final batch = await pth.getAssetListPaged(page: page, size: size);
      for (final a in batch) {
        checked++;
        if (!seen.add(a.id)) continue;
        albumOf[a.id] = pth.id;
        await add(a, viewOnly: viewOnly, album: pth.id);
      }
      if (!quiet) setState(() => _done = checked);
      }
    }
    await _finishScan(sw,
        all: period.isAll, rows: rows, quiet: quiet, snapshot: snapshot, reread: reread, items: items, albumOf: albumOf);
  }

  Future<void> _finishScan(Stopwatch sw,
      {required bool all,
      Map<String, ScanRow> rows = const {},
      bool quiet = false,
      bool snapshot = false,
      int reread = 0,
      List<Scanned>? items,
      Map<String, String>? albumOf}) async {
    if (quiet && items != null && albumOf != null) {
      // 다시 읽은 결과로 한 번에 바꾼다.
      _items
        ..clear()
        ..addAll(items);
      _albumOf
        ..clear()
        ..addAll(albumOf);
      _index = null;
      _viewCache = null;
    }
    // 다음에 켤 때 바로 보여 주고, 다시 읽을 때 바뀌지 않은 사진은 건너뛰도록 저장한다.
    if (!snapshot && _cacheOn) unawaited(_store?.saveScanCache(rows.values));
    _points = _buildPoints();
    // "집" 나라: 고른 폴더나 고른 사진은 여행 사진만 있을 수 있어 사진으로 정하지 않는다
    // (뉴질랜드 앨범만 고르면 뉴질랜드가 집이 되고, 대한민국 공항 사진이 '대한민국 여행'으로 묶였다).
    // 예전 버전이 그렇게 잘못 저장했을 수 있어 새 키(home_country2)를 쓴다.
    // 갤러리 전체를 읽지 않으므로(고른 폴더는 여행 사진만 있을 수 있음) 저장된 값이나 폰 지역 설정을 쓴다.
    final home = await _store?.setting('home_country2') ?? _localeCountry() ?? mostFrequentCountry(_points);
    _addLog('home country $home');
    _home = home;
    _scanned = true;
    await _regroup();
    unawaited(_loadFolderStamps());
    _addLog('scan ${_items.length} photos in ${sw.elapsedMilliseconds}ms, '
        'visits ${_visits.length}, suggestions ${_suggestions.length}, include home $_includeHome, '
        'videos ${_items.where((x) => x.asset.type == AssetType.video).length}, '
        '${snapshot ? 'from last time' : quiet ? 'quiet refresh' : 'full'}, re-read $reread');
    setState(() {
      _busy = false;
      _refreshing = false;
    });
  }

  /// "내 폴더"에서 지도에 보이기가 켜진 폴더의 이름으로 스탬프를 찾는다(폴더 이름만 읽음).
  /// 지웠거나 옮긴 폴더는 찾아다니지 않고 목록에서 뺀다. 갤러리의 다른 폴더는 보지 않는다.
  Future<void> _loadFolderStamps() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      final (mf, found) = await _resolveMyFolders();
      final shown = mf.shownKeys;
      final hidden = {for (final e in found.entries) if (!shown.contains(e.key)) e.value.id};
      final paths = [for (final e in found.entries) if (shown.contains(e.key)) e.value];
      final db = await CityDb.open();
      final home = _home ?? await _store?.setting('home_country2') ?? _localeCountry();
      final list = paths.isEmpty
          ? <FolderStamp>[]
          : await loadFolderStamps(db: db, lang: _folderLang, home: home, includeHome: _includeHome || _farDomestic, only: paths);
      if (!mounted) return;
      setState(() {
        _folderStamps = list;
        _hiddenAlbumIds = hidden;
        _viewCache = null;
      });
      _addLog('my folders ${mf.all.length} (shown ${shown.length}), folder stamps ${list.length}');
    } catch (e) {
      _addLog('folder stamps failed: $e');
    }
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


  Map<String, Scanned>? _index;
  int _indexLen = -1;

  /// id 로 읽은 사진 찾기. 읽는 동안에도 화면이 그려지면서 사진이 계속 늘어나므로,
  /// 목록이 바뀌었거나 없는 id 를 찾으면 찾기표를 다시 만든다(예전 표를 쓰다 없는 id 에서 멈췄다).
  Scanned? _findById(String id) {
    var idx = _index;
    if (idx == null || _indexLen != _items.length || !idx.containsKey(id)) {
      idx = _index = {for (final s in _items) s.asset.id: s};
      _indexLen = _items.length;
    }
    return idx[id];
  }

  Scanned _byId(String id) => _findById(id)!;

  /// 화면의 방문을 폴더 계획용 요약으로. 정리와 "샘플 보기"가 같은 이름 규칙을 쓴다.
  List<VisitSummary> _summaries([List<Visit>? visits]) => [
        for (final v in visits ?? _visits)
          VisitSummary(
            countryCode: v.countryCode,
            country: _countryNameOf(v),
            start: v.start,
            end: v.end,
            cityCounts: {
              for (final c in v.cities) c: v.photos.where((p) => p.city == c).length,
            },
          ),
      ];

  /// 방문한 나라 이름. 붙인 공항 사진(국내)이 아니라 그 나라에서 찍은 사진에서 읽는다.
  String _countryNameOf(Visit v) {
    for (final p in v.photos) {
      final pl = _byId(p.id).place;
      if (pl != null && pl.countryCode == v.countryCode) return pl.countryName;
    }
    return _byId(v.photos.first.id).place!.countryName;
  }

  /// 정리 전 검토 화면에 넘길 폴더 목록. 같은 폴더로 가는 도시는 한 줄로 합친다.
  List<PlanItem> _planItems({List<LooseEntry> loose = const []}) {
    final all = _summaries();
    final map = <String, PlanItem>{};
    for (var i = 0; i < _visits.length; i++) {
      final v = _visits[i];
      final byCity = <String, List<String>>{};
      for (final p in v.photos) {
        if (_viewOnly.contains(_albumOf[p.id])) continue; // 지도에만 쓰는 내 폴더 사진은 정리하지 않는다
        if (_organizedIds.contains(p.id)) continue; // 방금 정리를 마친 사진·동영상
        if (_alreadySorted(p.id)) continue; // 이미 정리된 여행 폴더 안의 사진(다시 고른 정리된 폴더 등)
        byCity.putIfAbsent(p.city ?? '', () => []).add(p.id);
      }
      byCity.forEach((city, ids) {
        final seg = segmentsFor(_pattern, all[i], city, all, citySub: _citySub);
        final key = seg.join('/');
        (map[key] ??= PlanItem(key: key, defaultSegments: seg, start: v.start)).assetIds.addAll(ids);
      });
    }
    // 위치 없는 사진 중 확인한 것: 고른 여행·도시 폴더로.
    for (final x in loose) {
      final o = x.picked;
      if (o == null) continue;
      final rel = o.targetRel;
      final key = rel != null ? 'rel:$rel' : o.segments.join('/');
      (map[key] ??= PlanItem(key: key, defaultSegments: o.segments, start: o.start, targetRel: rel))
          .assetIds
          .addAll(x.ids);
    }
    return map.values.toList()..sort((a, b) => a.key.compareTo(b.key));
  }

  /// 위치 없는 사진 묶음마다 맞춘 결과(확인 화면에 보여 줄 것).
  List<LooseEntry> _looseEntries() {
    final all = _summaries();
    final out = <LooseEntry>[];
    for (final b in _batches) {
      if (b.ids.every((id) => _organizedIds.contains(id) || _alreadySorted(id))) continue; // 이미 정리된 묶음
      final first = b.visit == null ? null : _visits.indexOf(b.visit!);
      final seen = <String>{};
      final opts = <LooseOption>[];
      void add(int visit, String city) {
        final seg = segmentsFor(_pattern, all[visit], city, all, citySub: _citySub);
        if (seen.add(seg.join('/'))) {
          opts.add(LooseOption(segments: seg, flag: flagEmoji(_visits[visit].countryCode), start: _visits[visit].start));
        }
      }

      // 맞춘 곳을 맨 앞에, 그다음 가까운 시간의 다른 곳.
      if (first != null && first >= 0) add(first, b.city ?? '');
      for (final p in placesFor(b.start, _visits, first: first != null && first >= 0 ? first : null, max: 6)) {
        add(p.visit, p.city);
      }
      out.add(LooseEntry(
        ids: b.ids,
        assets: [for (final id in b.ids) _byId(id).asset],
        start: b.start,
        end: b.end,
        reason: b.reason,
        detail: b.detail,
        outside: b.outside,
        usedName: b.usedName,
        received: b.received,
        options: opts,
      ));
      // 어느 여행인지 모르는 묶음: 같은 앨범의 다른 사진이 들어가는 폴더를 맨 앞에 둔다.
      final e = out.last;
      if (e.picked == null) {
        final same = _sameFolderFor(b.ids, all);
        if (same != null) {
          e.options
            ..removeWhere((o) => o.label == same.label)
            ..insert(0, same);
          e.choice = 0; // 넣을지는 사용자가 고른다(한 번에 보기에서는 체크, 하나씩 보기에서는 '같은 폴더에 넣기')
        }
      }
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }

  /// 같은 폴더: 이 사진들과 같은 앨범에서 온 위치 있는 사진이 가장 많이 들어가는 폴더.
  /// 앨범을 모르거나(사진을 직접 고른 경우) 그 앨범에 위치 있는 사진이 없으면, 정리할 폴더가 하나뿐일 때 그 폴더.
  LooseOption? _sameFolderFor(List<String> ids, List<VisitSummary> all) {
    final albums = {for (final id in ids) _albumOf[id]}..remove(null);
    final counts = <String, int>{};
    final pick = <String, LooseOption>{};
    final anyCounts = <String, int>{};
    for (var i = 0; i < _visits.length; i++) {
      final v = _visits[i];
      for (final p in v.photos) {
        if (_viewOnly.contains(_albumOf[p.id]) || _organizedIds.contains(p.id) || _alreadySorted(p.id)) continue;
        final seg = segmentsFor(_pattern, all[i], p.city ?? '', all, citySub: _citySub);
        final key = seg.join('/');
        pick[key] ??= LooseOption(segments: seg, flag: flagEmoji(v.countryCode), start: v.start, sameFolder: true);
        anyCounts[key] = (anyCounts[key] ?? 0) + 1;
        if (albums.contains(_albumOf[p.id])) counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final src = counts.isNotEmpty ? counts : (anyCounts.length == 1 ? anyCounts : const <String, int>{});
    if (src.isEmpty) return null;
    final best = src.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return pick[best];
  }

  /// 이미 앱 폴더(정리된 여행 폴더) 안에 있는 사진: 다시 정리할 대상으로 세지 않는다.
  bool _alreadySorted(String id) {
    if (!Platform.isAndroid) return false;
    final s = _findById(id);
    return s != null && _inAppFolder(s);
  }

  bool _inAppFolder(Scanned s) =>
      Platform.isAndroid && (s.asset.relativePath ?? '').startsWith('Pictures/${_organizer.appFolder}/');

  /// 지금 정리할 사진인지. 앱은 지도·스탬프를 그리려고 예전에 정리한 내 폴더도 함께 읽는다.
  /// 그 사진, 방금 정리를 마친 사진, 이미 정리된 여행 폴더 안의 사진은 정리 화면에서 세지도 보여 주지도 않는다.
  bool _toOrganize(String id) => !_viewOnly.contains(_albumOf[id]) && !_organizedIds.contains(id) && !_alreadySorted(id);

  /// [_toOrganize] 와 같되 사진을 바로 받는다(찾기표를 거치지 않음).
  bool _toOrganizeScan(Scanned s) =>
      !_viewOnly.contains(_albumOf[s.asset.id]) && !_organizedIds.contains(s.asset.id) && !_inAppFolder(s);

  /// 한 번에 읽는 사진 수(읽는 동안 이만큼마다 화면을 다시 그린다). 시험에서 줄여 여러 번 나눠 읽게 한다.
  int _scanPageSize = 200;

  List<Visit>? _orgCache;
  Object? _orgKey;

  /// 정리 화면 전용 여행 목록: 지금 정리할 사진만 남긴 여행들(여행 수·여행지·미리보기·사진 수가 모두 이걸 본다).
  /// 지도·스탬프·폴더 탭은 [_visits](읽은 사진 전부)를 그대로 쓴다.
  List<Visit> get _orgVisits {
    final key = (identityHashCode(_visits), _visits.length, _organizedIds.length, _viewOnly.length, _items.length);
    if (_orgCache != null && _orgKey == key) return _orgCache!;
    _orgKey = key;
    return _orgCache = [for (final v in _visits) v.keepOnly(_toOrganize)].whereType<Visit>().toList();
  }

  /// 정리 화면에서 셀 사진(위치 있음·없음 모두). [_toOrganize] 와 같은 기준.
  List<Scanned> get _orgItems => [for (final s in _items) if (_toOrganizeScan(s)) s];

  /// '이대로 정리 실행 (n)' 의 n: 고른 앨범 가운데 정리할 사진이 남은 앨범 수(사진을 직접 골랐으면 여행 수).
  int get _runCount {
    final org = _orgVisits;
    if (org.isEmpty) return 0;
    if (_pickedPhotos == null && !_albums.isAll) {
      final albums = {for (final v in org) for (final p in v.photos) _albumOf[p.id]}..remove(null);
      if (albums.isNotEmpty) return albums.length;
    }
    return org.length;
  }

  /// 정리 화면에 보여 줄 폴더(이름·장수). 실제 정리 계획과 같은 것을 보여 준다.
  /// 정리할 사진이 없으면 예시 여행으로 보여 준다.
  List<FolderEntry> _previewEntries() {
    if (_orgVisits.isEmpty) return planFolders(_pattern, exampleVisits(lang: _folderLang), citySub: _citySub);
    String cc(List<String> ids) {
      for (final id in ids) {
        final c = _byId(id).place?.countryCode;
        if (c != null && c != _home) return c;
      }
      return _byId(ids.first).place?.countryCode ?? '';
    }

    return [
      for (final p in _planItems())
        if (p.targetRel == null && p.assetIds.isNotEmpty) FolderEntry(p.defaultSegments, p.assetIds.length, countryCode: cc(p.assetIds)),
    ];
  }

  /// 지도에서 핀을 꽂아 묶음을 넣을 곳을 만든다. 같은 나라 여행이 가까운 때에 있으면 그 여행 폴더로,
  /// 없으면 묶음 날짜로 새 폴더를 만든다.
  Future<LooseOption?> _pickOnMap(LooseEntry x) async {
    final l = AppLocalizations.of(context);
    final lang = _folderLang;
    // 짐작한 여행이 있으면 그 여행의 사진 위치 근처에서 시작한다.
    ml.LatLng? center;
    final guess = x.picked;
    if (guess != null && !guess.pinned) {
      for (final v in _visits) {
        if (v.start != guess.start) continue;
        for (final p in v.photos) {
          final s = _byId(p.id);
          if (s.lat != null && s.lon != null) {
            center = ml.LatLng(s.lat!, s.lon!);
            break;
          }
        }
        if (center != null) break;
      }
    }
    final pinned = await Navigator.push<PinnedPlace>(
      context,
      MaterialPageRoute(
        builder: (_) => PinPlacePage(
          lang: lang,
          center: center,
          title: l.pinFor(x.count),
          lookup: (lat, lon) async => (await CityDb.open()).nearest(lat, lon, lang: lang),
        ),
      ),
    );
    if (pinned == null) return null;
    final place = pinned.place;
    final all = _summaries();
    // 같은 나라, 묶음 날짜가 여행 앞 3일 ~ 뒤 14일 안이면 그 여행.
    int? best;
    var bestGap = const Duration(days: 9999);
    for (var i = 0; i < _visits.length; i++) {
      final v = _visits[i];
      if (v.countryCode != place.countryCode) continue;
      if (x.start.isBefore(v.start.subtract(const Duration(days: 3)))) continue;
      if (x.start.isAfter(v.end.add(const Duration(days: 14)))) continue;
      final gap = x.start.isBefore(v.start)
          ? v.start.difference(x.start)
          : x.start.isAfter(v.end)
              ? x.start.difference(v.end)
              : Duration.zero;
      if (gap < bestGap) {
        best = i;
        bestGap = gap;
      }
    }
    if (best != null) {
      return LooseOption(
        segments: segmentsFor(_pattern, all[best], place.cityName, all, citySub: _citySub),
        flag: flagEmoji(place.countryCode),
        start: _visits[best].start,
        pinned: true,
      );
    }
    return LooseOption(
      segments: folderSegments(
        pattern: _pattern,
        countryCode: place.countryCode,
        country: place.countryName,
        city: place.cityName,
        visitStart: x.start,
        visitEnd: x.end,
        citySub: _citySub,
      ),
      flag: flagEmoji(place.countryCode),
      start: x.start,
      pinned: true,
    );
  }

  /// 위치 없는 사진을 이미 있는 내 폴더에 넣기: 사진 폴더(DCIM·Pictures) 목록에서 고른다.
  Future<LooseOption?> _pickMyFolder(LooseEntry x) async {
    final l = AppLocalizations.of(context);
    final paths = await PhotoManager.getAssetPathList(type: await mediaTypeAllowed(), hasAll: false, filterOption: allMediaFilter());
    final folders = <(String, int)>[];
    for (final p in paths) {
      final n = await p.assetCountAsync;
      if (n == 0) continue;
      final first = await p.getAssetListRange(start: 0, end: 1);
      final rel = first.isEmpty ? null : first.first.relativePath;
      if (rel == null || rel.isEmpty) continue;
      final r = rel.endsWith('/') ? rel : '$rel/';
      // 사진은 DCIM, Pictures 아래에만 둘 수 있다. 카메라·스크린샷 같은 시스템 폴더는 뺀다.
      if (!r.startsWith('DCIM/') && !r.startsWith('Pictures/')) continue;
      if (isSystemFolderName(folderLeaf(r))) continue;
      folders.add((r, n));
    }
    folders.sort((a, b) => folderLeaf(a.$1).toLowerCase().compareTo(folderLeaf(b.$1).toLowerCase()));
    if (!mounted) return null;
    final rel = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(l.looseMyFolderTitle, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            for (final (r, n) in folders)
              ListTile(
                leading: const Icon(Icons.folder_rounded),
                title: Text(folderLeaf(r), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${folderParent(r)} · ${l.previewCount(n)}', style: const TextStyle(fontSize: 12)),
                onTap: () => Navigator.pop(c, r),
              ),
          ]),
        ),
      ),
    );
    if (rel == null) return null;
    return LooseOption(segments: [folderLeaf(rel)], flag: '📁', start: x.start, pinned: true, targetRel: rel);
  }

  Future<void> _setLooseConfirm(LooseConfirm v) async {
    setState(() => _looseConfirm = v);
    await _store?.setSetting('loose_confirm', v.name);
  }

  /// 정리 전 안내: GPS가 잘못 적힌 사진이나 앱이 날짜로 추정한 사진은 다른 폴더에 들어갈 수 있다.
  /// '다시 보지 않기'를 고르기 전까지 정리할 때마다 띄운다. 계속하면 true.
  Future<bool> _sortGuide() async {
    if (await _store?.setting('sort_guide_hide') == '1') return true;
    if (!mounted) return false;
    final l = AppLocalizations.of(context);
    var hide = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(l.sortGuideTitle),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.sortGuideBody, style: const TextStyle(height: 1.5)),
            const SizedBox(height: 8),
            CheckboxListTile(
              key: const ValueKey('sort-guide-hide'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: hide,
              title: Text(l.sortGuideHide),
              onChanged: (v) => set(() => hide = v ?? false),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.cancel)),
            FilledButton(key: const ValueKey('sort-guide-ok'), onPressed: () => Navigator.pop(c, true), child: Text(l.sortGuideGo)),
          ],
        ),
      ),
    );
    if (ok == true && hide) await _store?.setSetting('sort_guide_hide', '1');
    return ok == true;
  }

  Future<void> _openPlan() async {
    if (!await _sortGuide() || !mounted) return;
    // 먼저 위치 없는 사진을 날짜로 맞춘 결과를 확인받는다(설정에 따라 한 번에 / 사진마다).
    var loose = const <LooseEntry>[];
    final entries = _looseEntries();
    if (entries.isNotEmpty) {
      final picked = await Navigator.push<List<LooseEntry>>(
        context,
        MaterialPageRoute(
          builder: (_) => LooseReviewPage(
            entries: entries,
            mode: _looseConfirm,
            pickOnMap: _pickOnMap,
            pickMyFolder: Platform.isAndroid ? _pickMyFolder : null,
          ),
        ),
      );
      if (picked == null || !mounted) return; // 뒤로 가면 정리하지 않는다
      loose = picked;
      final mine = loose.where((x) => x.picked?.targetRel != null).length;
      _addLog('loose batches added ${loose.length}/${entries.length} (my folders $mine), '
          'photos ${loose.fold<int>(0, (n, x) => n + x.count)}');
    }
    // 나라·도시 이름이 너무 길면(예: United States of America) 줄인 이름을 쓸지 먼저 고르게 한다.
    // 폴더 이름에 들어가는 조각만 묻는다(나라를 안 쓰면 나라 이름은, 도시를 안 쓰면 도시 이름은 묻지 않는다).
    final names = shortNameCandidates(_pattern, _summaries(_orgVisits), citySub: _citySub);
    if (await askShortNames(context, _store, names)) {
      _viewCache = null;
      _addLog('short names ${folderShortNames.length}');
    }
    if (!mounted) return;
    final items = _planItems(loose: loose);
    await PlanPage.applySavedNames(_store, items);
    if (!mounted) return;
    final done = <String, String>{}; // 정리가 끝난 폴더(경로 → 이름)
    final ran = <String>[]; // 정리를 마친 사진·동영상 id
    var undone = false; // 결과 창에서 바로 되돌렸으면 세지 않는다
    final log = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => PlanPage(
          items: items,
          organizer: _organizer,
          store: _store,
          assetById: (id) => _byId(id).asset,
          onFolderDone: (rel, name) => done[normRel(rel)] = name,
          onItemDone: ran.addAll,
          onUndone: () => undone = true,
          quota: _quota,
        ),
      ),
    );
    for (final line in log ?? const <String>[]) {
      _addLog(line);
    }
    await _loadLastJournal(); // 결과 창에서 되돌렸으면 홈의 '최근 정리 되돌리기'도 바뀐다
    if (mounted) {
      // 정리를 마친 사진은 '이대로 정리 실행' 숫자에서 뺀다(모두 끝났으면 0).
      setState(() => undone ? _organizedIds.clear() : _organizedIds.addAll(ran));
      _addLog('organized ${ran.length}${undone ? ' (undone)' : ''}, left ${_planItems().length}');
    }
    if (done.isNotEmpty) {
      // 정리가 끝난 폴더를 앱이 읽는 내 폴더에 넣는다(iOS 는 앨범 이름으로 찾는다).
      final mf = await _folders();
      if (Platform.isAndroid) {
        done.forEach(mf.add);
      } else {
        final live = await MyFolders.liveFolders();
        final names = done.values.toSet();
        for (final e in live.entries) {
          if (names.contains(e.value.name)) mf.add(e.key, e.value.name);
        }
      }
      await mf.save();
      // 정리로 사진을 넣은 폴더를 기억한다(앨범 고르기에서 '정리됨' 테두리).
      final kept = <String>{...((jsonDecode(await _store?.setting('organized_folders') ?? '[]') as List).cast<String>())};
      kept.addAll(done.keys);
      await _store?.setSetting('organized_folders', jsonEncode(kept.toList()));
      _addLog('my folders +${done.length}');
      unawaited(_loadFolderStamps());
    }
    // 정리가 끝나면 고른 폴더·사진을 비운다. '이대로 정리 실행'은 숫자 없이 꺼지고,
    // 다음에 폴더를 고르면 그 폴더만 센다(정리한 폴더는 내 폴더로 지도·스탬프에만 쓴다).
    if (ran.isNotEmpty && !undone && mounted) {
      setState(() {
        _albums = const AlbumChoice({});
        _pickedPhotos = null;
        _organizedIds.clear();
      });
      await _store?.setSetting('scan_albums', jsonEncode(<String, String>{}));
      _addLog('selection cleared after organize');
      await _scan();
    }
  }

  /// 지도에 보일 폴더 고르기. 바뀐 게 있으면 그 폴더들을 다시 읽는다(사용자가 바꾼 것이라).
  Future<void> _openMapFolders() async {
    final mf = await _folders();
    if (!mounted) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => MapFoldersPage(folders: mf, store: _store)),
    );
    if (changed != true || !mounted) return;
    _addLog('map folders changed: ${mf.all.length} (shown ${mf.shownKeys.length})');
    await _refreshPhotos();
  }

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
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: _Logo(size: 44, tagline: l.brandTagline),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                child: Text(l.settingsTitle,
                    style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              ),
              if (Platform.isAndroid && _store != null)
                ListTile(
                  key: const ValueKey('settings-undo'),
                  leading: const Icon(Icons.history),
                  title: Text(l.undoTitle),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    Navigator.pop(c);
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => UndoPage(store: JournalStore(_store!), onUndone: _afterUndo)),
                    );
                    await _loadLastJournal();
                  },
                ),
              ListTile(
                key: const ValueKey('settings-pass'),
                leading: const Icon(Icons.all_inclusive),
                title: Text(l.quotaTitle),
                subtitle: Text(_quota.owned
                    ? l.lifetimeOwned
                    : [l.quotaUsage(_quota.limit, _quota.used), if (_quota.bonus > 0) l.quotaCouponIncluded(_quota.bonus)]
                        .join(' · ')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await showPaywall(c, quota: _quota, store: _store);
                  setSheet(() {});
                },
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
              if (!_includeHome)
                SwitchListTile(
                  key: const ValueKey('settings-far-domestic'),
                  secondary: const Icon(Icons.sailing_outlined),
                  title: Text(l.farDomestic),
                  subtitle: Text(l.farDomesticHint),
                  value: _farDomestic,
                  onChanged: _busy
                      ? null
                      : (v) async {
                          await _setFarDomestic(v);
                          setSheet(() {});
                        },
                ),
              _section(c, l.settingsLook),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                child: Text(l.lookHint, style: TextStyle(color: Pin.sub, fontSize: 13)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(children: [
                  for (final k in looks) ...[
                    Expanded(
                      child: _LookCard(
                        look: k,
                        label: _lookName(k, l),
                        selected: k.id == Pin.look.id,
                        onTap: () async {
                          await _setLook(k);
                          setSheet(() {});
                        },
                      ),
                    ),
                    if (k != looks.last) const SizedBox(width: 10),
                  ],
                ]),
              ),
              // 자주 바꾸지 않는 설정은 '고급 설정'에 접어 둔다.
              ExpansionTile(
                key: const ValueKey('settings-advanced'),
                leading: const Icon(Icons.tune),
                title: Text(l.settingsAdvanced),
                shape: const Border(),
                children: [
                  _section(c, l.settingsSkin),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                    child: Text(l.skinHint, style: TextStyle(color: Pin.sub, fontSize: 13)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Wrap(spacing: 10, runSpacing: 12, children: [
                      for (final k in skins)
                        _SkinSwatch(
                          skin: k,
                          label: _skinName(k, l),
                          selected: k.id == Pin.skin.id,
                          onTap: () async {
                            await _setSkin(k);
                            setSheet(() {});
                          },
                        ),
                      // 사진색: 내 여행 사진에서 뽑은 색. 누를 때마다 다시 뽑는다.
                      _SkinSwatch(
                        skin: Pin.skin.id == 'photo' ? Pin.skin : const Skin('photo', Color(0xFFB0B0B0), Color(0xFF6E6E73), Color(0xFFEDEDED)),
                        label: l.skinPhoto,
                        selected: Pin.skin.id == 'photo',
                        icon: Icons.photo_outlined,
                        onTap: () async {
                          final ok = await _usePhotoColor();
                          if (!ok && c.mounted) {
                            ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(l.skinPhotoNone)));
                          }
                          setSheet(() {});
                        },
                      ),
                    ]),
                  ),
                  _section(c, l.settingsFolders),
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
                  // 분류 깊이: 기본은 나라까지만
                  ListTile(
                    leading: const Icon(Icons.account_tree_outlined),
                    title: Text(l.settingsDepth),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: false, label: Text(l.depthCountry)),
                          ButtonSegment(value: true, label: Text(l.depthCity)),
                        ],
                        selected: {_citySub},
                        onSelectionChanged: (v) async {
                          await _setCitySub(v.first);
                          setSheet(() {});
                        },
                      ),
                    ),
                  ),
                  // 이름 바꿀 폴더 고르기는 정리 3단계와 폴더 탭에 있어 설정에는 두지 않는다(중복).
                  // 줄인 이름 고른 것 지우기(다음 정리 때 다시 묻는다)
                  if (folderShortNames.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.short_text_rounded),
                      title: Text(l.shortNameReset),
                      subtitle: Text(folderShortNames.entries
                          .where((e) => e.key != e.value)
                          .map((e) => '${e.key} → ${e.value}')
                          .take(3)
                          .join(', ')),
                      onTap: () async {
                        await resetShortNames(_store);
                        both(() => _viewCache = null);
                      },
                    ),
                  // 앱이 읽는 폴더(정리를 요청했거나 정리한 폴더) 가운데 지도·스탬프에 보일 폴더
                  ListTile(
                    key: const ValueKey('settings-map-folders'),
                    leading: const Icon(Icons.map_outlined),
                    title: Text(l.mapFoldersTitle),
                    subtitle: Text(l.mapFoldersHint),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy
                        ? null
                        : () {
                            Navigator.pop(c);
                            _openMapFolders();
                          },
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.flight_takeoff),
                    title: Text(l.attachAirport),
                    subtitle: Text(l.attachAirportHint),
                    value: _attachAirport,
                    onChanged: _busy
                        ? null
                        : (v) async {
                            await _setAttachAirport(v);
                            setSheet(() {});
                          },
                  ),
                  // 받은 사진: 출처마다 여행 폴더에 넣을지(기본 켬)
                  ListTile(
                    leading: const Icon(Icons.move_to_inbox_outlined),
                    title: Text(l.takeReceivedHead),
                    subtitle: Text(l.takeReceivedHint),
                  ),
                  for (final src in ReceivedSource.values)
                    SwitchListTile(
                      contentPadding: const EdgeInsetsDirectional.only(start: 72, end: 16),
                      title: Text(src == ReceivedSource.kakao ? l.takeKakao : l.takeQuickShare),
                      value: src == ReceivedSource.kakao ? _takeKakao : _takeQuickShare,
                      onChanged: _busy
                          ? null
                          : (v) async {
                              await _setTakeReceived(src, v);
                              setSheet(() {});
                            },
                    ),
                  // 위치 없는 사진(카톡·다른 폰에서 받은 사진 등)을 날짜로 맞춘 뒤 확인하는 방식
                  ListTile(
                    leading: const Icon(Icons.event_note_outlined),
                    title: Text(l.settingsLoose),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 8),
                        child: Text(l.looseModeHint, style: const TextStyle(fontSize: 12.5)),
                      ),
                      SegmentedButton<LooseConfirm>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(value: LooseConfirm.batch, label: Text(l.looseModeBatch)),
                          ButtonSegment(value: LooseConfirm.each, label: Text(l.looseModeEach)),
                        ],
                        selected: {_looseConfirm},
                        onSelectionChanged: (v) async {
                          await _setLooseConfirm(v.first);
                          setSheet(() {});
                        },
                      ),
                    ]),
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
                  _section(c, l.settingsMap),
                  SwitchListTile(
                    secondary: const Icon(Icons.route_outlined),
                    title: Text(l.settingsRoute),
                    value: _showRoute,
                    onChanged: (v) async {
                      await _setShowRoute(v);
                      setSheet(() {});
                    },
                  ),
                ],
              ),
              if (privacyPolicyVisible(kPrivacyPolicyUrl))
                ListTile(
                  key: const ValueKey('settings-privacy'),
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: Text(l.privacyPolicy),
                  subtitle: const Text(kPrivacyPolicyUrl),
                  trailing: const Icon(Icons.open_in_new),
                  // 브라우저로 연다. 열 수 없으면 주소를 복사해 둔다.
                  onTap: () async {
                    final ok = await launchUrl(Uri.parse(kPrivacyPolicyUrl), mode: LaunchMode.externalApplication)
                        .catchError((_) => false);
                    if (!ok) await Clipboard.setData(const ClipboardData(text: kPrivacyPolicyUrl));
                  },
                ),
              ListTile(
                key: const ValueKey('settings-licenses'),
                leading: const Icon(Icons.description_outlined),
                title: Text(l.settingsLicenses),
                subtitle: Text(l.settingsLicensesSub),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openLicenses(c, legalese: l.licensesLegalese),
              ),
              if (kDevMenuEnabled) const Divider(height: 24),
              if (kDevMenuEnabled)
              ExpansionTile(
                leading: const Icon(Icons.code),
                title: Text(l.devMenu),
                subtitle: Text(l.devMenuHint),
                shape: const Border(),
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.luggage_outlined),
                    title: Text(l.devTrip),
                    subtitle: Text(l.devTripHint),
                    value: _devTrip,
                    onChanged: (v) async {
                      both(() {
                        _devTrip = v;
                        if (!v && _mode == UiMode.trip) _mode = UiMode.view;
                      });
                      await _store?.setSetting('dev_trip', v ? '1' : '0');
                      await _store?.setSetting('ui_mode', _mode.name);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(l.appBuild(appBuild)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.copy_all),
                    title: Text(l.copyLog),
                    onTap: () => Clipboard.setData(ClipboardData(
                        text: sanitizeLogForSharing(['PinPiece $appBuild', Platform.operatingSystemVersion, ..._log].join('\n')))),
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

  Future<void> _setSkin(Skin k) async {
    skinNotifier.value = k;
    setState(() {});
    await _store?.setSetting('skin', k.id);
  }

  Future<void> _setLook(Look k) async {
    lookNotifier.value = k;
    setState(() {});
    await _store?.setSetting('look', k.id);
  }

  /// '사진색': 여행 사진(없으면 최근 사진) 몇 장의 작은 미리보기에서 가장 많이 보이는 선명한 색을 고른다.
  /// 사진은 기기 안에서만 읽는다. 못 찾으면 false.
  Future<bool> _usePhotoColor() async {
    var assets = [for (final s in _items) if (s.place != null && !s.screenshot) s.asset];
    if (assets.isEmpty) {
      if (!await _ensurePhotoPermission()) return false;
      final all = await PhotoManager.getAssetPathList(type: RequestType.image, onlyAll: true);
      if (all.isEmpty) return false;
      assets = await all.first.getAssetListRange(start: 0, end: 24);
    }
    if (assets.length > 24) {
      final step = assets.length / 24;
      assets = [for (var i = 0; i < 24; i++) assets[(i * step).floor()]];
    }
    final c = await dominantPhotoColor(assets);
    _addLog('photo color: ${c == null ? 'none' : 'found'} from ${assets.length}');
    if (c == null) return false;
    await _store?.setSetting('skin_photo', c.toARGB32().toRadixString(16));
    await _setSkin(photoSkin(c));
    return true;
  }

  String _lookName(Look k, AppLocalizations l) => k.id == 'clean' ? l.lookClean : l.lookPaper;

  String _skinName(Skin k, AppLocalizations l) => switch (k.id) {
        'purple' => l.skinPurple,
        'pink' => l.skinPink,
        'green' => l.skinGreen,
        'blue' => l.skinBlue,
        'lavender' => l.skinLavender,
        'peach' => l.skinPeach,
        'system' => l.skinSystem,
        'mono' => l.skinMono,
        'photo' => l.skinPhoto,
        _ => l.skinPurple,
      };

  Widget _section(BuildContext c, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: TextStyle(color: Pin.accentDeep, fontWeight: FontWeight.w800, fontSize: 13)),
      );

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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    // 태블릿·펼친 폴드(짧은 변이 600dp 이상)는 위쪽 헤더에 같은 네 탭. 폰(접은 폴드 포함)은 아래 탭 바.
    final wide = MediaQuery.sizeOf(context).shortestSide >= 600;
    return PopScope(
      // 정리·여행 화면에서 뒤로 가면 홈으로, 홈이 아닌 탭에서 뒤로 가면 홈 탭으로.
      canPop: _mode == UiMode.view && _tab == NavTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _goHome();
      },
      child: wide ? _wideScaffold(l) : _phoneScaffold(l),
    );
  }

  void _goHome() {
    if (_mode != UiMode.view) {
      _setMode(UiMode.view);
    } else {
      setState(() => _tab = NavTab.home);
    }
  }

  void _goTab(NavTab t) {
    setState(() {
      _tab = t;
      switch (t) {
        case NavTab.map:
          _viewTab = 0;
        case NavTab.stamps:
          _viewTab = 2;
        case NavTab.folders:
          if (_viewTab != 1 && _viewTab != 3) _viewTab = 1;
        case NavTab.home:
          break;
      }
    });
    if (_mode != UiMode.view) _setMode(UiMode.view);
  }

  String _tabTitle(AppLocalizations l) => switch (_tab) {
        NavTab.home => l.navHome,
        NavTab.map => l.navMap,
        NavTab.folders => l.navFolders,
        NavTab.stamps => l.navStamps,
      };

  Widget _settingsDot(AppLocalizations l) => _ModeDot(
        icon: Icons.settings_outlined,
        tooltip: l.settingsTitle,
        selected: false,
        framed: true,
        onTap: () => _openSettings(l),
      );

  /// 사진 새로고침: 누를 때만 정리를 요청했거나 정리한 폴더를 다시 읽는다(앱이 저절로 다시 읽지 않음).
  Widget _refreshDot(AppLocalizations l) => _busy || _scanRunning
      ? const SizedBox(
          key: ValueKey('photo-refresh-busy'),
          width: 40,
          height: 40,
          child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2.4)),
        )
      : _ModeDot(
          key: const ValueKey('photo-refresh'),
          icon: Icons.refresh_rounded,
          tooltip: l.refreshPhotos,
          selected: false,
          framed: true,
          onTap: () async {
            await _refreshPhotos();
            if (!mounted) return;
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(l.refreshPhotosDone)));
          },
        );

  Widget _phoneScaffold(AppLocalizations l) {
    // 정리·여행: 뒤로 가기 단추가 있는 따로 화면(아래 탭 바 없이).
    if (_mode != UiMode.view) {
      return Scaffold(
        appBar: AppBar(
          toolbarHeight: 60,
          leading: IconButton(icon: const Icon(Icons.arrow_back), tooltip: l.navHome, onPressed: _goHome),
          titleSpacing: 0,
          title: Text(_mode == UiMode.organize ? l.homeOrganizeTitle : l.tripTitle,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Pin.text)),
          actions: [_settingsDot(l), const SizedBox(width: 12)],
        ),
        body: _mode == UiMode.organize ? _organizeBody(l) : _tripBody(l),
        bottomNavigationBar: _mode == UiMode.organize ? _runBar(l) : null,
      );
    }
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        toolbarHeight: 68,
        // 홈은 로고, 나머지 탭은 큰 제목.
        title: _tab == NavTab.home
            ? const _Logo()
            : Text(_tabTitle(l),
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: Pin.text)),
        actions: [_refreshDot(l), const SizedBox(width: 8), _settingsDot(l), const SizedBox(width: 12)],
      ),
      body: _tabBody(l),
      bottomNavigationBar: _navBar(l),
    );
  }

  /// 홈과 뷰 화면을 같이 쌓아 두어, 탭을 오가도 지도와 목록 상태가 남는다.
  Widget _tabBody(AppLocalizations l, {bool wide = false}) => IndexedStack(
        sizing: StackFit.expand,
        index: _tab == NavTab.home ? 0 : 1,
        children: [
          wide
              ? Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: _homeBody(l)))
              : _homeBody(l),
          Column(children: [
            if (_tab == NavTab.folders) _folderBar(l),
            Expanded(child: _viewMode(wide: wide)),
          ]),
        ],
      );

  /// 폴더 탭 위쪽: 폴더 미리보기 / 사진 목록 고르기 + 이미 정리된 폴더 이름 바꾸기.
  Widget _folderBar(AppLocalizations l) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 2),
        child: Row(children: [
          Expanded(
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 1, label: FittedBox(child: Text(l.tabFolders))),
                ButtonSegment(value: 3, label: FittedBox(child: Text(l.tabPhotos))),
              ],
              selected: {_viewTab == 3 ? 3 : 1},
              onSelectionChanged: (v) => setState(() => _viewTab = v.first),
            ),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: _busy ? null : _pickRenameFolders,
            icon: const Icon(Icons.drive_file_rename_outline, size: 20),
            label: Text(l.renameShort),
          ),
        ]),
      );

  Widget _navBar(AppLocalizations l) {
    NavigationDestination d(IconData o, IconData f, String label) => NavigationDestination(
          icon: Icon(o, color: Pin.sub),
          selectedIcon: Icon(f, color: Pin.accentDeep),
          label: label,
        );
    return NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith((st) => TextStyle(
            fontSize: 12,
            fontWeight: st.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
            color: st.contains(WidgetState.selected) ? Pin.accentDeep : Pin.sub)),
      ),
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Pin.line))),
        child: NavigationBar(
          height: 66,
          backgroundColor: Pin.paper,
          surfaceTintColor: Colors.transparent,
          indicatorColor: Pin.accentSoft,
          selectedIndex: _tab.index,
          onDestinationSelected: (i) => _goTab(NavTab.values[i]),
          destinations: [
            d(Icons.home_outlined, Icons.home_rounded, l.navHome),
            d(Icons.map_outlined, Icons.map, l.navMap),
            d(Icons.folder_outlined, Icons.folder, l.navFolders),
            d(Icons.approval_outlined, Icons.approval, l.navStamps),
          ],
        ),
      ),
    );
  }

  // ---------- 홈 ----------

  Widget _homeBody(AppLocalizations l) {
    final trips = _viewTrips;
    final countries = {for (final t in trips) t.cc, for (final f in _folderStamps) f.cc};
    final cities = {
      for (final t in trips)
        for (final c in t.cities) '${t.cc}/$c',
      for (final f in _folderStamps)
        if (f.city.isNotEmpty) '${f.cc}/${f.city}',
    };
    final photos = {
      for (final t in trips)
        for (final p in t.photos) p.id,
      for (final f in _folderStamps) ...f.ids,
    };
    final recent = [...trips]..sort((a, b) => b.start.compareTo(a.start));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(l.homeTagline, style: TextStyle(fontSize: 15, color: Pin.sub)),
        const SizedBox(height: 14),
        _startCard(l),
        if (_busy) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 3),
        ],
        if (_lastJournal != null) ...[
          const SizedBox(height: 10),
          _homeTile(
            icon: Icons.history,
            title: l.homeUndoTitle,
            sub: [
              MaterialLocalizations.of(context).formatMediumDate(_lastJournal!.at),
              l.undoCounts(_lastJournal!.moved, _lastJournal!.copied),
              if (_lastJournal!.renamed > 0) l.undoRenamedCount(_lastJournal!.renamed),
            ].join(' · '),
            onTap: _busy ? () {} : _undoLast,
          ),
        ],
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: _statBox('${countries.length}', l.homeCountries)),
          const SizedBox(width: 10),
          Expanded(child: _statBox('${cities.length}', l.homeCities)),
          const SizedBox(width: 10),
          Expanded(child: _statBox(_count(photos.length), l.homePhotos)),
        ]),
        const SizedBox(height: 22),
        Row(children: [
          Expanded(child: Text(l.homeRecent, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Pin.text))),
          if (recent.isNotEmpty)
            TextButton(onPressed: () => _goTab(NavTab.folders), child: Text(l.homeSeeAll)),
        ]),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          _homeEmpty(l)
        else
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: recent.length.clamp(0, 8),
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => _recentCard(recent[i], l),
            ),
          ),
        if (_devTrip) ...[
          const SizedBox(height: 22),
          Text(l.tripTitle, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Pin.text)),
          const SizedBox(height: 10),
          _homeTile(
            icon: Icons.luggage_outlined,
            title: l.tripTitle,
            sub: l.homeTripSub,
            onTap: () => _setMode(UiMode.trip),
          ),
        ],
      ],
    );
  }

  static String _count(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  /// 홈 맨 위 큰 카드: 정리 3단계로 들어가는 곳.
  Widget _startCard(AppLocalizations l) => Material(
        color: Pin.accentDeep,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          key: const ValueKey('home-start'),
          borderRadius: BorderRadius.circular(22),
          onTap: () => _setMode(UiMode.organize),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.homeOrganizeTitle,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(height: 6),
                  Text(l.homeOrganizeSub,
                      style: TextStyle(fontSize: 13, color: Colors.white.withValues(alpha: 0.85))),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                    child: Text(l.homeStart,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Pin.accentDeep)),
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.drive_folder_upload_outlined, size: 52, color: Colors.white),
            ]),
          ),
        ),
      );

  Widget _homeCardBox({required Widget child, EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Pin.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Pin.glassLine),
        ),
        child: child,
      );

  Widget _statBox(String n, String label) => _homeCardBox(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(children: [
          FittedBox(child: Text(n, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pin.text))),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(fontSize: 13, color: Pin.sub)),
        ]),
      );

  Widget _recentCard(ViewTrip t, AppLocalizations l) {
    final cover = t.photos.firstWhere((p) => p.id == t.coverId, orElse: () => t.photos.first);
    final route = t.route;
    return SizedBox(
      width: 168,
      child: Material(
        color: Pin.card,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _goTab(NavTab.folders),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Pin.glassLine),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(height: 112, width: double.infinity, child: AssetThumb(cover.asset, quality: 300)),
              ),
              const SizedBox(height: 8),
              Text(l.tripCardTitle('${t.start.year}', t.country),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Pin.text)),
              const SizedBox(height: 2),
              Text(route.isEmpty ? l.tripPhotoCount(t.photos.length) : route,
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.3, color: Pin.sub)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _homeEmpty(AppLocalizations l) => _homeCardBox(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_busy ? l.viewLoading : l.viewEmptyTitle,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Pin.text)),
          if (!_busy) ...[
            const SizedBox(height: 6),
            Text(l.viewEmptySub, style: TextStyle(fontSize: 13.5, height: 1.4, color: Pin.sub)),
          ],
        ]),
      );

  Widget _homeTile({required IconData icon, required String title, required String sub, required VoidCallback onTap}) =>
      Material(
        color: Pin.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Pin.glassLine),
            ),
            child: Row(children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Pin.accentSoft, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: Pin.accentDeep),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Pin.text)),
                  const SizedBox(height: 3),
                  Text(sub, style: TextStyle(fontSize: 13, color: Pin.sub)),
                ]),
              ),
              Icon(Icons.chevron_right, color: Pin.sub),
            ]),
          ),
        ),
      );

  Widget _viewMode({bool wide = false}) => ViewMode(
        key: _viewKey,
        tabsOutside: !wide,
        trips: _viewTrips,
        store: _store,
        showRoute: _showRoute,
        busy: _busy,
        onOrganize: () => _setMode(UiMode.organize),
        onCoverChanged: _setCover,
        onRouteChanged: _setShowRoute,
        folderStamps: _folderStamps,
        wide: wide,
        tab: _viewTab,
        onTab: _setViewTab,
      );

  /// 이미 정리한 폴더 이름 바꾸기(지금 폴더 구성과 폴더 이름 언어를 넘긴다).
  Future<void> _openRename(Set<String> folders) async {
    final renamed = <String, String>{};
    await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => RenameFoldersPage(
              pattern: _pattern,
              lang: _folderLang,
              folders: folders,
              store: _store,
              onRenamed: (oldRel, newRel) => renamed[normRel(oldRel)] = normRel(newRel),
              onLog: (s) {
                if (mounted) _addLog(s);
              })),
    );
    await _loadLastJournal();
    if (renamed.isNotEmpty) {
      // 이름을 바꾼 폴더는 새 경로로 내 폴더에 둔다(지도에 보이기 설정은 그대로). 예전 경로는 없어지면 저절로 빠진다.
      final mf = await _folders();
      renamed.forEach((o, n) {
        final shown = mf[o]?.shown ?? true;
        mf.add(n, folderLeaf(n));
        mf.setShown(n, shown);
      });
      await mf.save();
    }
    // 이름이 바뀐 폴더도 스탬프에 바로 보이게.
    unawaited(_loadFolderStamps());
  }

  /// 뷰 안의 화면을 고른다(0 지도 앨범·1 폴더 미리보기·2 나라 스탬프·3 사진 목록). 아래 탭도 같이 맞춘다.
  void _setViewTab(int i) {
    setState(() {
      _viewTab = i;
      _tab = switch (i) { 0 => NavTab.map, 2 => NavTab.stamps, _ => NavTab.folders };
    });
    if (_mode != UiMode.view) _setMode(UiMode.view);
  }

  /// 아래 큰 "이대로 정리 실행" 버튼 줄.
  Widget _runBar(AppLocalizations l, {EdgeInsets padding = const EdgeInsets.fromLTRB(16, 10, 16, 12)}) {
    // 지금 정리할 사진이 있는 앨범 수로 버튼을 켠다(정리를 마친 앨범·지도용 내 폴더는 세지 않는다).
    final n = _runCount;
    return Container(
        decoration: BoxDecoration(
          color: Pin.paper,
          border: Border(top: BorderSide(color: Pin.line)),
        ),
        child: SafeArea(
          child: Padding(
            padding: padding,
            child: PinButton(
              icon: Icons.auto_awesome,
              label: n == 0 ? l.runOrganize : l.runOrganizeN(n),
              onPressed: _busy || _refreshing || n == 0 ? null : _openPlan,
            ),
          ),
        ),
      );
  }

  // ---------- 넓은 화면(태블릿·펼친 폴드) ----------

  /// 위쪽 한 줄 헤더(로고 · 가운데 홈·지도·폴더·스탬프 탭 · 설정) + 아래 화면.
  /// 정리·여행 화면에서는 가운데 탭 대신 뒤로 가기와 제목.
  Widget _wideScaffold(AppLocalizations l) {
    final tabs = [l.navHome, l.navMap, l.navFolders, l.navStamps];
    final sub = _mode != UiMode.view;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          Container(
            height: 78,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Pin.line))),
            child: Row(children: [
              if (sub) ...[
                IconButton(icon: const Icon(Icons.arrow_back), tooltip: l.navHome, onPressed: _goHome),
                const SizedBox(width: 4),
                Text(_mode == UiMode.organize ? l.homeOrganizeTitle : l.tripTitle,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Pin.text)),
                const Spacer(),
              ] else ...[
                const _Logo(size: 38),
                const SizedBox(width: 16),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (var i = 0; i < tabs.length; i++) ...[
                          if (i > 0) SizedBox(height: 20, child: VerticalDivider(width: 2, color: Pin.line)),
                          _TopTab(
                            label: tabs[i],
                            selected: _tab.index == i,
                            onTap: () => _goTab(NavTab.values[i]),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
              _refreshDot(l),
              const SizedBox(width: 8),
              _settingsDot(l),
            ]),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: KeyedSubtree(
                key: ValueKey(_mode),
                child: switch (_mode) {
                  UiMode.view => _tabBody(l, wide: true),
                  UiMode.organize => _organizeWide(l),
                  UiMode.trip => Center(
                      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _tripBody(l)),
                    ),
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }

  /// 넓은 화면 정리 모드: 왼쪽은 시작 우표 카드와 폴더 구성, 오른쪽은 정리 미리보기와 실행 버튼.
  Widget _organizeWide(AppLocalizations l) {
    final w = MediaQuery.sizeOf(context).width;
    final leftW = (w * 0.4).clamp(320.0, 480.0).toDouble();
    final org = _orgVisits;
    final withGps = _orgItems.where((s) => s.place != null).length;
    final noGps = _orgItems.where((s) => s.place == null).toList();
    final total = org.fold<int>(0, (n, v) => n + v.photos.length);
    final entries = _previewEntries();
    final Widget right;
    if (!_scanned && !_busy) {
      right = Center(child: SingleChildScrollView(child: _noPhotos(l, big: true)));
    } else {
      right = ListView(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
        children: [
          if (_busy) _progress(l),
          if (_limited) _notice(l.limitedNotice(_items.length), l.allowAll, _allowAllPhotos),
          if (_scanned && !_busy && org.isEmpty) _emptyReason(l, withGps),
          if (org.isNotEmpty) ...[
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(l.resultLooks, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  const SizedBox(height: 14),
                  LayoutBuilder(builder: (c, box) => _resultStrip(l, total, height: 300, single: box.maxWidth)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            _foundCard(l, withGps),
          ],
          if (noGps.isNotEmpty) _noGpsTile(l, noGps),
        ],
      );
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: leftW,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
          children: [
            _stepTitle(1, l.step1Title, l.step1Sub, top: false),
            if (_scanned && !_busy) ...[
              _rulesCard(context, l, () => setState(() {})),
              const SizedBox(height: 14),
              FolderPathRows(entries: entries, root: _organizer.appFolder),
            ] else
              _rulesRow(l),
            _stepTitle(2, l.step2Title, l.step2Sub),
            _heroCard(l),
            const SizedBox(height: 12),
            _appliedCard(l),
            if (!_scanned || _busy) ...[
              const SizedBox(height: 12),
              DashedCard(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
                child: Text(_busy ? l.viewLoading : l.wideNothingPicked,
                    textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ],
            _stepTitle(3, l.step3Title, l.step3Sub),
            DashedButton(icon: Icons.drive_file_rename_outline, label: l.renameEntry, onPressed: _pickRenameFolders),
          ],
        ),
      ),
      VerticalDivider(width: 1, thickness: 1, color: Pin.line),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: right),
          _runBar(l, padding: const EdgeInsets.fromLTRB(24, 14, 24, 18)),
        ]),
      ),
    ]);
  }


  /// 정리 모드: 사진 고르기와 폴더 이름만. 지도는 없다.
  Widget _organizeBody(AppLocalizations l) {
    final org = _orgVisits;
    final withGps = _orgItems.where((s) => s.place != null).length;
    final noGps = _orgItems.where((s) => s.place == null).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _stepTitle(1, l.step1Title, l.step1Sub, top: false),
        _rulesRow(l),
        _stepTitle(2, l.step2Title, l.step2Sub),
        _heroCard(l),
        const SizedBox(height: 12),
        _appliedCard(l),
        if (_busy) _progress(l),
        if (!_scanned && !_busy) _noPhotos(l),
        if (_limited) _notice(l.limitedNotice(_items.length), l.allowAll, _allowAllPhotos),
        if (_scanned && !_busy && org.isEmpty) _emptyReason(l, withGps),
        if (org.isNotEmpty) _foundCard(l, withGps),
        if (noGps.isNotEmpty) _noGpsTile(l, noGps),
        _stepTitle(3, l.step3Title, l.step3Sub),
        DashedButton(icon: Icons.drive_file_rename_outline, label: l.renameEntry, onPressed: _pickRenameFolders),
      ],
    );
  }

  /// 정리 화면의 단계 제목: 번호 동그라미 + 제목 + 한 줄 설명.
  Widget _stepTitle(int n, String title, String sub, {bool top = true}) => Padding(
        padding: EdgeInsets.fromLTRB(4, top ? 26 : 4, 4, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: Pin.accentDeep, shape: BoxShape.circle),
            child: Text('$n', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.4)),
            ]),
          ),
        ]),
      );

  /// 2단계에서 적용되는 규칙: 공항 사진·여행 기간 추측, 받은 사진(카톡·퀵쉐어·에어드랍), 캡처 빼기.
  Widget _appliedCard(AppLocalizations l) {
    final received = _takeKakao && _takeQuickShare;
    Widget info(IconData icon, String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: Pin.sub),
            const SizedBox(width: 14),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5, height: 1.45))),
          ]),
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          info(Icons.date_range_outlined, l.appliedPeriod),
          SwitchListTile(
            dense: true,
            secondary: const Icon(Icons.flight_takeoff, size: 20),
            title: Text(l.attachAirport, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            subtitle: Text(l.attachAirportHint, style: const TextStyle(fontSize: 12.5)),
            value: _attachAirport,
            onChanged: _busy ? null : _setAttachAirport,
          ),
          // 받은 사진(카톡·퀵쉐어)은 기본으로 넣고 미리보기에서 '추정'으로 보여 준다. 끄는 스위치는 설정 > 고급 설정에.
          if (received) info(Icons.move_to_inbox_outlined, l.appliedReceivedHint),
          info(Icons.screenshot_outlined, l.appliedNoCapture),
        ]),
      ),
    );
  }

  /// 찾은 여행지: 최근 여행부터 3곳(나라 + 가장 많이 찍은 도시), 더 있으면 '외 n곳'.
  String _tripPlaces(AppLocalizations l) {
    final all = _summaries(_orgVisits);
    final order = [for (var i = 0; i < all.length; i++) i]..sort((a, b) => all[b].start.compareTo(all[a].start));
    String name(VisitSummary v) {
      if (v.cityCounts.isEmpty) return v.country;
      final top = v.cityCounts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
      return top.isEmpty || top == v.country ? v.country : '${v.country} $top';
    }

    final shown = [for (final i in order.take(3)) name(all[i])];
    final more = order.length - shown.length;
    return [shown.join(' · '), if (more > 0) l.tripsMore(more)].join(' ');
  }

  /// 찾은 여행 수 카드.
  Widget _foundCard(AppLocalizations l, int withGps) {
    final countries = _orgItems.map((s) => s.place?.countryCode).whereType<String>().toSet();
    final cities = _orgItems.map((s) => s.place?.cityName).whereType<String>().toSet();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
        child: Row(children: [
          const Text('🧳', style: TextStyle(fontSize: 30)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.tripsFound(_orgVisits.length), style: Theme.of(context).textTheme.titleMedium),
              if (_tripPlaces(l).isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(_tripPlaces(l),
                    key: const ValueKey('trip-places'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Pin.accentDeep, fontSize: 13.5, fontWeight: FontWeight.w700)),
              ],
              const SizedBox(height: 2),
              Text(l.tripsFoundSub(countries.length, cities.length, withGps),
                  style: TextStyle(color: Pin.sub, fontSize: 13)),
            ]),
          ),
          TextButton(onPressed: () => _goTab(NavTab.map), child: Text(l.seeInView)),
        ]),
      ),
    );
  }

  /// 위치 없는 사진 목록(접었다 펴기).
  Widget _noGpsTile(AppLocalizations l, List<Scanned> noGps) => Card(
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
                leading: _Thumb(s.asset, size: 44),
                title: Text(s.takenAt.toIso8601String().substring(0, 16).replaceFirst('T', ' ')),
                subtitle: Text(_suggestionText(s, l)),
              ),
          ],
        ),
      );

  /// 여행 모드: 다가오는 여행 기간과 모을 폴더.
  Widget _tripBody(AppLocalizations l) {
    final t = _trip;
    String ymd(DateTime d) => '${d.year}.${d.month}.${d.day}';
    final where = t == null
        ? ''
        : t.action == PlanAction.copyToPicked
            ? l.tripWherePicked(t.folder)
            : '${_organizer.appFolder}/${t.folder}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(l.tripHeadline, style: Theme.of(context).textTheme.headlineSmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 18),
          child: Text(l.tripHint, style: TextStyle(color: Pin.sub, fontSize: 15, height: 1.55)),
        ),
        if (t == null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(children: [
                const Text('🧳', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 10),
                Text(l.tripEmpty, textAlign: TextAlign.center, style: TextStyle(color: Pin.sub, height: 1.5)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(220, 52)),
                  icon: const Icon(Icons.date_range),
                  label: Text(l.tripSetup),
                  onPressed: _openTrip,
                ),
              ]),
            ),
          )
        else ...[
          _tripCard(l),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _infoRow(Icons.event_outlined, l.tripDates, '${ymd(t.start)} ~ ${ymd(t.end)}'),
                const SizedBox(height: 12),
                _infoRow(Icons.folder_outlined, l.tripFolder, where),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            icon: const Icon(Icons.edit_outlined),
            label: Text(l.tripEdit),
            onPressed: _openTrip,
          ),
        ],
      ],
    );
  }

  Widget _infoRow(IconData icon, String title, String value) => Row(children: [
        Icon(icon, color: Pin.accentDeep, size: 22),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: Pin.sub, fontSize: 12.5)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          ]),
        ),
      ]);

  /// 정리 화면 맨 위 카드: 무엇을 하는지, 사진은 밖으로 안 나간다는 안내, 앨범·사진·기간 고르기.
  Widget _heroCard(AppLocalizations l) {
    final info = <String>[
      if (_pickedPhotos != null) l.photosPicked(_pickedPhotos!.length) else if (!_albums.isAll) l.pickedAlbums(_albums.names.values.join(', ')),
    ];
    // 우표 모양 카드: 가장자리 톱니 구멍 + 안쪽 점선.
    return StampBox(
      padding: const EdgeInsets.fromLTRB(26, 26, 26, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.heroTitle,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.4, fontSize: 21)),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.verified_user_outlined, size: 15, color: Pin.sub),
          ),
          const SizedBox(width: 6),
          Expanded(child: Text(l.heroPrivacy, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.5))),
        ]),
        const SizedBox(height: 16),
        PinButton(icon: Icons.photo_album_outlined, label: l.pickAlbum, onPressed: _busy ? null : _pickAlbums),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            flex: 3,
            child: DashedButton(
              icon: Icons.photo_library_outlined,
              label: l.pickPhotos,
              onPressed: _busy ? null : _pickPhotos,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: DashedButton(label: l.sampleView, onPressed: () => _openSample(l)),
          ),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in const [PeriodPreset.all, PeriodPreset.last7Days, PeriodPreset.lastMonth, PeriodPreset.custom])
            PillChip(
              label: p == PeriodPreset.all ? l.periodAllShort : _periodLabel(p, l),
              selected: _pickedPhotos == null && _preset == p,
              trailing: p == PeriodPreset.custom
                  ? Icon(Icons.calendar_month_outlined,
                      size: 16, color: _pickedPhotos == null && _preset == p ? Colors.white : Pin.sub)
                  : null,
              onTap: _busy ? null : () => _pickPeriod(p),
            ),
        ]),
        if (info.isNotEmpty || _scanned) ...[
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text(info.isEmpty ? l.renamePickNone : info.first,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Pin.sub, fontSize: 12.5)),
            ),
            if (_pickedPhotos != null)
              IconButton(
                tooltip: l.photosClear,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: Pin.sub),
                onPressed: _busy ? null : _clearPickedPhotos,
              ),
            if (_scanned)
              IconButton(
                tooltip: l.reloadPhotos,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.refresh, size: 20, color: Pin.accentDeep),
                onPressed: _busy ? null : _refreshPhotos,
              ),
          ]),
        ],
      ]),
    );
  }

  /// 아직 사진이 없을 때: 우표·여권·소인으로 만든 작은 여행 그림(그림은 코드로 그린다).
  Widget _noPhotos(AppLocalizations l, {bool big = false}) {
    final art = SizedBox(
          width: 230,
          height: 150,
          child: Stack(clipBehavior: Clip.none, children: [
            // 여권(스킨 색)
            Positioned(
              left: 18,
              top: 34,
              child: Transform.rotate(
                angle: -0.16,
                child: Container(
                  width: 62,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Pin.accent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: const [BoxShadow(color: Color(0x33785532), blurRadius: 6, offset: Offset(0, 3))],
                  ),
                  child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.public, color: Color(0xFFFFF6EC), size: 30),
                    SizedBox(height: 6),
                    SizedBox(width: 32, height: 3, child: ColoredBox(color: Color(0xCCFFF6EC))),
                  ]),
                ),
              ),
            ),
            // 가운데 큰 우표(폴더)
            Positioned(
              left: 70,
              top: 14,
              child: Transform.rotate(
                angle: 0.05,
                child: SizedBox(
                  width: 92,
                  height: 112,
                  child: StampBox(
                    padding: const EdgeInsets.all(12),
                    color: Pin.button2,
                    hole: 4,
                    pitch: 12,
                    dashInset: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Pin.mintSoft, borderRadius: BorderRadius.circular(6)),
                      child: const Center(child: Icon(Icons.folder_rounded, color: Pin.yellow, size: 44)),
                    ),
                  ),
                ),
              ),
            ),
            // 작은 하늘색 우표
            Positioned(
              left: 150,
              top: 82,
              child: Transform.rotate(
                angle: 0.18,
                child: SizedBox(
                  width: 46,
                  height: 54,
                  child: StampBox(
                    padding: EdgeInsets.all(7),
                    color: Pin.button2,
                    hole: 2.5,
                    pitch: 8,
                    dashInset: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Pin.blueChip, borderRadius: BorderRadius.all(Radius.circular(4))),
                      child: Center(child: Icon(Icons.location_on_rounded, color: Colors.white, size: 20)),
                    ),
                  ),
                ),
              ),
            ),
            // 소인 + 물결선
            const Positioned(left: 160, top: 0, child: Postmark(size: 62, icon: Icons.flight_rounded)),
            const Positioned(left: 0, top: 6, child: WavyLines(width: 40, height: 22, lines: 3)),
            const Positioned(left: 200, top: 70, child: Icon(Icons.auto_awesome, size: 16, color: Pin.yellow)),
            const Positioned(left: 58, top: 6, child: Icon(Icons.auto_awesome, size: 13, color: Pin.yellow)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 24, 8, 12),
      child: Column(children: [
        // 넓은 화면에서는 그림과 글씨를 1.6배로.
        big ? SizedBox(width: 230 * 1.6, height: 150 * 1.6, child: FittedBox(child: art)) : art,
        SizedBox(height: big ? 22 : 14),
        Text(l.noPhotosTitle, style: TextStyle(fontWeight: FontWeight.w800, fontSize: big ? 24 : 16)),
        SizedBox(height: big ? 8 : 4),
        Text(l.noPhotosSub, textAlign: TextAlign.center, style: TextStyle(color: Pin.sub, fontSize: big ? 16 : 13)),
      ]),
    );
  }

  /// 폴더 구성 화면으로 가는 줄. 지금 규칙으로 만든 폴더 이름 하나를 미리 보여 준다.
  Widget _rulesRow(AppLocalizations l) {
    final entries = _previewEntries();
    final sample = entries.isEmpty ? '' : entries.first.segments.join('/');
    final row = Material(
      color: Pin.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: Pin.glassLine)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openRules(l),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(children: [
            const Icon(Icons.folder_rounded, color: Pin.yellow, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.rulesTitle, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                if (sample.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(sample, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Pin.accentDeep, fontSize: 13, fontWeight: FontWeight.w600)),
                ],
              ]),
            ),
            Icon(Icons.chevron_right, color: Pin.sub),
          ]),
        ),
      ),
    );
    // 폴더 이름 조각(날짜·국기·나라·도시)을 여기서 바로 켜고 끈다. 자세한 미리보기는 줄을 눌러 본다.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _partChips(l, () => setState(() {})),
      const SizedBox(height: 10),
      row,
    ]);
  }

  /// 샘플 보기: 예시 여행이 지금 규칙으로 어떻게 정리되는지.
  Future<void> _openSample(AppLocalizations l) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.sampleTitle, style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(l.sampleSub, style: TextStyle(color: Pin.sub, fontSize: 13)),
            const SizedBox(height: 14),
            GalleryPreview(
              entries: planFolders(_pattern, exampleVisits(lang: _folderLang), citySub: _citySub),
              countLabel: l.previewCount,
              root: _organizer.appFolder,
            ),
          ]),
        ),
      );


  /// 폴더 이름 조각 고르기 카드(폴더 구성 화면과 넓은 화면 왼쪽 칸에서 같이 쓴다).
  /// 폴더 이름 조각 칩. 누르면 맨 뒤에 붙고, 다시 누르면 빠진다. 칩 안 숫자는 이름에 들어가는 순서.
  Widget _partChips(AppLocalizations l, VoidCallback refresh) {
    final parts = _pattern.parts;
    // 이름 조각마다 다른 파스텔 색(날짜=스킨 색, 국기=민트, 나라=하늘, 도시=베이지).
    Color partColor(FolderPart p) => switch (p) {
          FolderPart.date => Pin.accent,
          FolderPart.flag => Pin.mintChip,
          FolderPart.country => Pin.blueChip,
          FolderPart.city => const Color(0xFFD9B98F),
        };
    return Wrap(spacing: 8, runSpacing: 10, children: [
      for (final p in FolderPart.values)
        PillChip(
          key: Key('part-${p.name}'),
          label: _partLabel(p, l),
          selected: parts.contains(p),
          color: partColor(p),
          outline: false,
          leading: parts.contains(p)
              ? Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Text('${parts.indexOf(p) + 1}',
                      style: TextStyle(color: partColor(p), fontWeight: FontWeight.w800, fontSize: 12.5)),
                )
              : null,
          onTap: () {
            _togglePart(p);
            refresh();
          },
        ),
    ]);
  }

  Widget _rulesCard(BuildContext c, AppLocalizations l, VoidCallback refresh) {
    final entries = _previewEntries();
    return DashedCard(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(l.styleTitle,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: Pin.cardHi,
                foregroundColor: Pin.text,
                side: BorderSide(color: Pin.edge),
                visualDensity: VisualDensity.compact,
              ),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: Text(l.styleReset),
              onPressed: _pattern == _defaultPattern
                  ? null
                  : () async {
                      await _setPattern(_defaultPattern);
                      refresh();
                    },
            ),
          ]),
          const SizedBox(height: 6),
          Text(l.styleBuildHint, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.45)),
          const SizedBox(height: 14),
          _partChips(l, refresh),
          const SizedBox(height: 18),
          GalleryTiles(
            title: _orgVisits.isEmpty ? l.styleExampleCaption : l.galleryLooks,
            entries: entries,
            countLabel: l.previewCount,
          ),
        ]),
      );
  }

  /// 폴더 구성 화면: 이름 조각 고르기, 갤러리에서 보일 모습, 실제 폴더 경로, 정리될 사진.
  Future<void> _openRules(AppLocalizations l) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => StatefulBuilder(builder: (c, setPage) {
            final entries = _previewEntries();
            final total = _orgVisits.fold<int>(0, (n, v) => n + v.photos.length);
            return Scaffold(
              appBar: AppBar(
                titleSpacing: 0,
                toolbarHeight: 64,
                title: const _Logo(),
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                    child: Text(l.rulesTitle,
                        style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, fontSize: 24)),
                  ),
                  _rulesCard(c, l, () => setPage(() {})),
                  const SizedBox(height: 14),
                  FolderPathRows(entries: entries, root: _organizer.appFolder),
                  const SizedBox(height: 12),
                  DashedButton(icon: Icons.drive_file_rename_outline, label: l.renameEntry, onPressed: _pickRenameFolders),
                  if (_orgVisits.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(l.resultLooks, style: Theme.of(c).textTheme.titleMedium),
                    const SizedBox(height: 10),
                    _resultStrip(l, total),
                  ],
                ],
              ),
              bottomNavigationBar: Container(
                decoration: BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: PinButton(
                      icon: Icons.auto_awesome,
                      label: _runCount == 0 ? l.runOrganize : l.runOrganizeN(_runCount),
                      onPressed: _busy || _runCount == 0 ? null : _openPlan,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      );

  /// 정리될 사진 몇 장을 가로로.
  Widget _resultStrip(AppLocalizations l, int total, {double height = 150, double? single}) {
    final ids = [for (final v in _orgVisits) ...v.photos.map((p) => p.id)].take(8).toList();
    return SizedBox(
      height: height,
      child: Stack(children: [
        ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: ids.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (c, i) => ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: ids.length == 1 ? (single ?? MediaQuery.of(c).size.width - 32) : height,
              child: AssetThumb(_byId(ids[i]).asset, quality: 500),
            ),
          ),
        ),
        Positioned(
          left: 10,
          top: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Pin.paper.withValues(alpha: 0.93),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Pin.glassLine),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              child: Text(l.photoCountBadge(total),
                  style: TextStyle(color: Pin.text, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ),
        ),
      ]),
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

  String _partLabel(FolderPart p, AppLocalizations l) => switch (p) {
        FolderPart.date => l.partDate,
        FolderPart.flag => l.partFlag,
        FolderPart.country => l.partCountry,
        FolderPart.city => l.partCity,
      };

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
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.asset, {required this.size});
  final AssetEntity asset;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: AssetThumb(asset, quality: 300)),
      );
}

/// 퍼즐 핀 로고 + PinPiece. [tagline] 이 있으면 아래에 작게(설정 화면 위쪽 브랜드 로고).
class _Logo extends StatelessWidget {
  const _Logo({this.size = 34, this.tagline});
  final double size;
  final String? tagline;

  @override
  Widget build(BuildContext context) {
    final mark = Image.asset(
      'assets/logo.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Icon(Icons.location_on_rounded, color: Pin.accent, size: size),
    );
    // 갈색 세리프 글씨(빌드할 때 받는 PinSerif 글꼴, 없으면 기본 세리프 모양 없이 굵게).
    final name = Text('PinPiece',
        style: TextStyle(
            fontFamily: 'PinSerif',
            fontWeight: FontWeight.w400,
            fontSize: size * 0.86,
            letterSpacing: -0.2,
            color: const Color(0xFF6B4A35),
            height: 1.1));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      mark,
      SizedBox(width: size * 0.22),
      if (tagline == null)
        // 아주 좁은 폰(320dp 안팎)에서 위쪽 아이콘과 겹쳐 넘치지 않게 글씨만 살짝 줄인다. 보통 폰에선 그대로.
        Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: name))
      else
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          name,
          const SizedBox(height: 2),
          Text(tagline!, style: TextStyle(color: Pin.sub, fontSize: size * 0.3, fontWeight: FontWeight.w600)),
        ]),
    ]);
  }
}


/// 넓은 화면 헤더 가운데 탭 한 개: 고르면 굵은 글씨와 아래 스킨 색 밑줄.
class _TopTab extends StatelessWidget {
  const _TopTab({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: IntrinsicWidth(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 17,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                          color: selected ? Pin.text : Pin.sub)),
                ),
              ),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 3,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: selected ? Pin.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ]),
        ),
      );
}

/// 위쪽 모드 아이콘 한 개. 고른 모드는 베이지 동그라미 위에 스킨 색으로 보인다.
class _ModeDot extends StatelessWidget {
  const _ModeDot({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.framed = false,
  });
  final IconData icon;
  final String tooltip;
  final bool selected;
  final bool framed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? Pin.cardHi : (framed ? Pin.card : Colors.transparent),
              border: framed ? Border.all(color: Pin.glassLine) : null,
            ),
            child: Icon(icon, size: 22, color: selected ? Pin.accentDeep : Pin.sub),
          ),
        ),
      );
}

/// 설정의 스킨 색 고르기 한 칸: 우표 모양 색 견본 + 이름.
class _SkinSwatch extends StatelessWidget {
  const _SkinSwatch({required this.skin, required this.label, required this.selected, required this.onTap, this.icon});
  final Skin skin;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon; // 고르지 않았을 때 가운데 그림(사진색)

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 66,
          child: Column(children: [
            SizedBox(
              width: 58,
              height: 58,
              child: StampBox(
                padding: const EdgeInsets.all(7),
                color: selected ? skin.soft : Pin.button2,
                hole: 3,
                pitch: 9,
                dashInset: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: skin.main, borderRadius: BorderRadius.circular(8)),
                  child: selected
                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 22)
                      : (icon == null ? null : Icon(icon, color: Colors.white, size: 22)),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  color: selected ? skin.deep : Pin.text,
                )),
          ]),
        ),
      );
}

/// 스타일 고르기 카드: 바탕·카드 색과 버튼 모양을 작게 보여 준다.
class _LookCard extends StatelessWidget {
  const _LookCard({required this.look, required this.label, required this.selected, required this.onTap});
  final Look look;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: look.paper,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? Pin.accent : look.edge, width: selected ? 2.4 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 46,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: look.card,
                borderRadius: BorderRadius.circular(look.flat ? 10 : 6),
                border: look.flat ? null : Border.all(color: look.glassLine),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 46, height: 7, color: look.text.withValues(alpha: 0.8)),
                const SizedBox(height: 5),
                Container(width: 70, height: 5, color: look.sub.withValues(alpha: 0.6)),
              ]),
            ),
            const SizedBox(height: 6),
            Container(
              height: 18,
              decoration: BoxDecoration(color: Pin.accent, borderRadius: BorderRadius.circular(look.flat ? 6 : 9)),
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (selected) ...[Icon(Icons.check_circle, size: 16, color: Pin.accentDeep), const SizedBox(width: 4)],
              Flexible(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: look.text)),
              ),
            ]),
          ]),
        ),
      );
}
