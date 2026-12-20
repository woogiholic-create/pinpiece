// 에뮬레이터에서 "이름만 바꾸기"와 "직접 정리한 폴더 스탬프"가 실제로 되는지 본다.
// 사용자가 직접 만든 것 같은 폴더(일본여행, 2023 오사카)를 앱이 만들고(위치 정보 없고 찍은 날만 있는 JPEG),
// 폴더 이름 바꾸기 화면에서 이름만 바꾸기를 눌러 사진 경로가 새 이름으로 옮겨졌는지 확인한다.
// 실행: tools/e2e/run_e2e.sh 가 sort_test 다음에 돌린다.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:spike/geo/city_db.dart';
import 'package:spike/l10n/gen/app_localizations.dart';
import 'package:spike/plan/folder_plan.dart';
import 'package:spike/plan/plan_page.dart';
import 'package:spike/storage/folder_rules.dart';
import 'package:spike/storage/organizer.dart';
import 'package:spike/storage/rename_page.dart';
import 'package:spike/storage/storage_channel.dart';
import 'package:spike/ui/palette.dart';
import 'package:spike/view/folder_stamps.dart';

void _report(String s) => print('E2E| rename: $s'); // ignore: avoid_print

Future<void> _wait(WidgetTester t, bool Function() ok, {required Duration timeout, required String what}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('시간 초과: $what');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await t.pump();
  }
}

// 찍은 날(EXIF DateTimeOriginal)이 들어 있는 16×16 JPEG. 날짜 자리 '2000:01:01 00:00:00'을 바꿔 쓴다.
// 위치 정보는 없다. PNG 는 찍은 날 정보가 없어 폰이 미디어 스캔 뒤 오늘 날짜로 바꿔 버린다.
const _jpegTemplate =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QCIRXhpZgAATU0AKgAAAAgAAgEyAAIAAAAUAAAAJodpAAQAAAABAAAAOgAAAAAyMDAwOjAxOjAxIDAwOjAwOjAwAAACkAMAAgAAABQAAABYkAQAAgAAABQAAABsAAAAADIwMDA6MDE6MDEgMDA6MDA6MDAAMjAwMDowMTowMSAwMDowMDowMAD/2wBDAAYEBQYFBAYGBQYHBwYIChAKCgkJChQODwwQFxQYGBcUFhYaHSUfGhsjHBYWICwgIyYnKSopGR8tMC0oMCUoKSj/2wBDAQcHBwoIChMKChMoGhYaKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCj/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDoaKKK988U/9k=';

Uint8List _jpeg(DateTime when) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${when.year}:${two(when.month)}:${two(when.day)} ${two(when.hour)}:${two(when.minute)}:${two(when.second)}';
  final bytes = Uint8List.fromList(base64Decode(_jpegTemplate));
  final from = '2000:01:01 00:00:00'.codeUnits;
  final to = stamp.codeUnits;
  for (var i = 0; i + from.length <= bytes.length; i++) {
    var hit = true;
    for (var k = 0; k < from.length && hit; k++) {
      if (bytes[i + k] != from[k]) hit = false;
    }
    if (hit) bytes.setRange(i, i + to.length, to);
  }
  return bytes;
}

Future<List<AssetEntity>> _make(String folder, int n, DateTime when, String tag) async {
  final out = <AssetEntity>[];
  for (var i = 0; i < n; i++) {
    final at = when.add(Duration(hours: i));
    out.add(await PhotoManager.editor.saveImage(_jpeg(at),
        filename: 'e2e_${tag}_$i.jpg', relativePath: 'Pictures/$folder', creationDate: at));
  }
  return out;
}

Future<String> _relOf(String id) async {
  final a = await AssetEntity.fromId(id);
  return a?.relativePath ?? '(없음)';
}

/// 폴더째 이름을 바꾸면 미디어 목록이 새로 읽혀 id 가 바뀔 수 있다. id 로 못 찾으면 파일 이름으로 찾는다.
Future<String> _where(AssetEntity a) async {
  final r = await _relOf(a.id);
  if (r != '(없음)') return r;
  final all = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true);
  if (all.isEmpty) return r;
  final n = await all.first.assetCountAsync;
  for (final x in await all.first.getAssetListRange(start: 0, end: n)) {
    if (x.title == a.title) return x.relativePath ?? r;
  }
  return r;
}

/// 미디어 관리 권한 없이 돌리는지(run_e2e.sh 네 번째 인자).
const _consent = bool.fromEnvironment('E2E_CONSENT');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('직접 만든 폴더: 스탬프가 생기고 이름만 바꾸기로 이름이 바뀐다', (t) async {
    const option = PermissionRequestOption(
      androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true),
    );
    final permEnd = DateTime.now().add(const Duration(minutes: 3));
    while (true) {
      final ps = await PhotoManager.getPermissionState(requestOption: option);
      final mm = await AndroidStorage.canManageMedia();
      // E2E_CONSENT: 미디어 관리 권한 없이(허용 창이 뜨는 길로) 돌린다.
      if (ps.hasAccess && (_consent ? !mm : mm)) break;
      if (DateTime.now().isAfter(permEnd)) fail('권한을 받지 못했어요: photos $ps, manage media $mm');
      await Future<void>.delayed(const Duration(seconds: 1));
    }

    // 1) 사용자가 직접 만든 것 같은 폴더 세 개(위치 정보 없음)
    final japan = await _make('일본여행', 2, DateTime(2024, 10, 2, 10), 'jp');
    final osaka = await _make('2023 오사카', 2, DateTime(2023, 5, 14, 9), 'osaka');
    final nhatrang = await _make('나트랑', 2, DateTime(2025, 3, 8, 11), 'nhatrang');
    for (final a in [...japan, ...osaka, ...nhatrang]) {
      _report('made ${a.title} at ${await _relOf(a.id)} taken ${a.createDateTime}');
    }

    // 2) 직접 만든 폴더로 스탬프가 생긴다(폴더 이름만 읽음, 집 나라가 일본이 아닌 에뮬레이터)
    final db = await CityDb.open();
    final stamps = await loadFolderStamps(db: db, lang: 'ko', home: 'KR');
    final jp = stamps.where((s) => s.cc == 'JP').toList();
    final vn = stamps.where((s) => s.cc == 'VN').toList();
    _report('folder stamps ${[for (final s in stamps) '${s.name}=${s.cc}/${s.city}/${s.ids.length}'].join(', ')}');
    // 스탬프 확인이 어긋나도 이름 바꾸기까지는 끝까지 확인하고, 마지막에 함께 실패로 알린다.
    final misses = <String>[];
    for (final n in ['일본여행', '2023 오사카']) {
      if (!jp.any((s) => s.name == n)) misses.add('일본 스탬프에 $n 없음');
    }
    if (!vn.any((s) => s.name == '나트랑')) misses.add('베트남 스탬프에 나트랑 없음');

    // 기대 날짜는 폰이 기억하는 찍은 날로 계산한다. 테스트 그림(PNG)은 찍은 날 정보가 없어서
    // 미디어 스캔 뒤 폰이 오늘 날짜로 바꿔 두기도 한다(실제 카메라 사진은 찍은 날이 그대로 남는다).
    Future<String> label(List<AssetEntity> xs) async {
      final ds = <DateTime>[];
      for (final a in xs) {
        final f = await AssetEntity.fromId(a.id);
        ds.add((f ?? a).createDateTime);
      }
      ds.sort();
      _report('dates ${xs.first.title}: ${ds.first} ~ ${ds.last}');
      return visitLabel(ds.first, ds.last);
    }

    // 일본여행 폴더에는 동영상(2024-10-02)도 있어 기간은 사진과 동영상 날짜를 함께 본다(아래에서 다시 계산).
    var jpLabel = await label(japan);
    final osLabel = await label(osaka);
    final vnLabel = await label(nhatrang);

    // 3) 이름만 바꾸기 화면: 사용자가 고른 폴더(앨범)만 넘긴다(정리 3단계).
    // 세부여행: DCIM·Pictures 밖(SdCardBackUp/세부여행) 폴더, 사진 2장(세부 GPS)과 동영상 1개. run_e2e.sh 가 넣는다.
    // 일본여행에는 동영상도 하나 있다(run_e2e.sh). 사진과 동영상이 함께 새 이름 폴더로 가야 한다.
    const pattern = FolderPattern([FolderPart.date, FolderPart.country, FolderPart.city]);
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common, hasAll: false);
    const names = {'일본여행', '2023 오사카', '나트랑', '세부여행'};
    final folderIds = {for (final p in paths) if (names.contains(p.name)) p.id};
    _report('picked folders ${folderIds.length}');
    expect(folderIds.length, 4, reason: '시험 폴더 네 개를 앨범 목록에서 찾지 못했어요');
    Future<List<AssetEntity>> assetsOf(String name) async {
      final p = paths.firstWhere((p) => p.name == name);
      return p.getAssetListRange(start: 0, end: await p.assetCountAsync);
    }

    final jpVideos = [for (final a in await assetsOf('일본여행')) if (a.type == AssetType.video) a];
    jpLabel = await label([...japan, ...jpVideos]);
    final cebu = await assetsOf('세부여행');
    final cebuVideos = cebu.where((a) => a.type == AssetType.video).length;
    _report('videos: 일본여행 ${jpVideos.length}, 세부여행 $cebuVideos of ${cebu.length}, at ${cebu.isEmpty ? '-' : await _relOf(cebu.first.id)}');
    expect(jpVideos.length, 1, reason: '일본여행 동영상');
    expect(cebuVideos, 1, reason: '세부여행 동영상');
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: RenameFoldersPage(pattern: pattern, lang: 'ko', folders: folderIds),
    ));
    final btn = find.byType(PinButton);
    await _wait(t, () => btn.evaluate().isNotEmpty && t.widget<PinButton>(btn).onPressed != null,
        timeout: const Duration(minutes: 2), what: '이름 바꾸기 버튼');
    final btnLabel = t.widget<PinButton>(btn).label;
    _report('button: $btnLabel');
    // 버튼에 적힌 폴더 수(영어 환경에서는 앱이 만든 영어 폴더도 한국어 양식으로 함께 바뀐다).
    final picked = int.parse(RegExp(r'\d+').firstMatch(btnLabel)!.group(0)!);
    final ko = await AppLocalizations.delegate.load(const Locale('ko'));
    await t.tap(btn);
    await t.pump();
    // 바꾸기 전 확인 창: 바뀔 이름이 보이고, 연필로 직접 고칠 수 있다. '2023 오사카'는 직접 '오사카 먹방'으로.
    await _wait(t, () => find.byKey(const ValueKey('rename-confirm')).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 20), what: '바꾸기 확인 창');
    Finder inDialog(Finder f) => find.descendant(of: find.byType(AlertDialog), matching: f);
    final arrows = inDialog(find.textContaining('→ ')).evaluate().length;
    _report('confirm dialog: $arrows new names');
    expect(arrows, picked, reason: '확인 창에 바뀔 이름이 모두 보임');
    await t.tap(find.byKey(const ValueKey('confirm-edit-2023 오사카')));
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byType(TextField).last, '오사카 먹방');
    await t.tap(find.text(ko.renameSave));
    await t.pump(const Duration(milliseconds: 400));
    expect(inDialog(find.text('→ 오사카 먹방')), findsOneWidget, reason: '직접 고친 이름이 확인 창에 보임');
    await t.tap(find.byKey(const ValueKey('rename-confirm')));
    await t.pump();
    // 폴더째 이름 바꾸기: 처음에는 폴더 접근을 묻는다(Pictures, SdCardBackUp 한 번씩). 설명 창의 "폴더 열기"를
    // 누르면 시스템 폴더 고르기 화면이 뜨고, run_e2e.sh 가 "이 폴더 사용"과 "허용"을 눌러 준다.
    final tracked = <(String, AssetEntity)>[
      for (final a in japan) ('일본여행', a),
      for (final a in jpVideos) ('일본여행 동영상', a),
      for (final a in osaka) ('2023 오사카', a),
      for (final a in nhatrang) ('나트랑', a),
      for (final a in cebu) (a.type == AssetType.video ? '세부여행 동영상' : '세부여행', a),
    ];
    var asked = 0;
    final until = DateTime.now().add(const Duration(minutes: 3));
    while (find.text(ko.renameDone(picked)).evaluate().isEmpty && find.text(ko.renameLeftHead).evaluate().isEmpty) {
      if (DateTime.now().isAfter(until)) fail('시간 초과: 이름 바꾸기 결과 창 (폴더 접근 $asked번 물음)');
      final open = find.text(ko.renameTreeOpen);
      if (open.evaluate().isNotEmpty) {
        asked++;
        await t.tap(open);
        // 설명 창이 닫힐 때까지 기다린다(같은 창을 두 번 누르지 않게).
        for (var i = 0; i < 40 && open.evaluate().isNotEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await t.pump();
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await t.pump();
    }
    final leftLines = [
      for (final e in find.byType(Text).evaluate())
        if (((e.widget as Text).data ?? '').contains(': ')) (e.widget as Text).data!,
    ];
    _report('result dialog: done ${find.text(ko.renameDone(picked)).evaluate().isNotEmpty}, folder access asked $asked, '
        'not renamed ${leftLines.join(' / ')}');
    final rels = [for (final (_, a) in tracked) await _where(a)];
    for (var i = 0; i < tracked.length; i++) {
      _report('after ${tracked[i].$1} -> ${rels[i]}');
    }
    final oldCebu = await AndroidStorage.listFolder('SdCardBackUp/세부여행/');
    final oldJp = await AndroidStorage.listFolder('Pictures/일본여행/');
    _report('old folders left: 세부여행 ${oldCebu.length}, 일본여행 ${oldJp.length}');
    expect(find.text(ko.renameDone(picked)), findsOneWidget, reason: '$picked개 폴더가 모두 바뀜');
    await t.tap(find.text(ko.renameResultOk));
    await t.pump();
    String relOf(String what) => rels[tracked.indexWhere((e) => e.$1 == what)];
    expect(oldCebu, isEmpty, reason: 'SdCardBackUp/세부여행 에 남은 파일 없음');
    expect(oldJp, isEmpty, reason: 'Pictures/일본여행 에 남은 파일 없음(동영상 포함)');
    expect(relOf('일본여행 동영상'), relOf('일본여행'), reason: '동영상도 사진과 같은 새 폴더로');
    expect(relOf('세부여행 동영상'), relOf('세부여행'), reason: '세부 동영상도 사진과 같은 새 폴더로');
    final cebuRel = relOf('세부여행');
    expect(cebuRel, startsWith('SdCardBackUp/18.10_'), reason: 'DCIM·Pictures 밖 폴더도 이름이 바뀜');
    expect(cebuRel, anyOf(contains('필리핀'), contains('세부')));
    for (var i = 0; i < tracked.length; i++) {
      final (what, _) = tracked[i];
      final r = rels[i];
      if (what.startsWith('일본여행')) {
        expect(r, startsWith('Pictures/${jpLabel}_'), reason: '일본여행 → 날짜는 사진 찍은 날');
        expect(r, contains('일본'));
        expect(r, isNot(contains('여행')), reason: '여행이라는 말은 빠짐');
      } else if (what == '2023 오사카') {
        expect(r, 'Pictures/오사카 먹방/', reason: '확인 창에서 직접 고친 이름');
      }
    }
    _report('osaka label would be $osLabel');
    for (final r in [for (var i = 0; i < tracked.length; i++) if (tracked[i].$1 == '나트랑') rels[i]]) {
      expect(r, startsWith('Pictures/${vnLabel}_'), reason: '나트랑 → 사진 날짜와 나라가 붙음');
      expect(r, contains('베트남'));
      expect(r, contains('나트랑'));
    }
    expect(misses, isEmpty, reason: '직접 만든 폴더 스탬프');
    expect(t.takeException(), isNull);
    _report('ok');
  });

  testWidgets('위치 없는 사진을 이미 있는 내 폴더로 옮긴다', (t) async {
    // 사용자가 만든 폴더 하나와, 그 폴더에 넣을 위치 없는 사진 두 장(다른 폴더에 있음)
    final mine = await _make('내 바다여행', 1, DateTime(2024, 7, 1, 10), 'mine');
    final loose = await _make('Download 사진', 2, DateTime(2024, 7, 2, 10), 'loose');
    final target = (await AssetEntity.fromId(mine.first.id))?.relativePath ?? 'Pictures/내 바다여행/';
    _report('my folder $target, loose at ${await _relOf(loose.first.id)}');
    final byId = {for (final a in loose) a.id: a};
    final item = PlanItem(
        key: 'rel:$target', defaultSegments: const ['내 바다여행'], start: DateTime(2024, 7, 2), targetRel: target)
      ..assetIds.addAll(byId.keys);
    final ko = await AppLocalizations.delegate.load(const Locale('ko'));
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: PlanPage(items: [item], organizer: Organizer(), store: null, assetById: (id) => byId[id]!),
    ));
    await t.pump();
    // 기본 방식이 '앱 폴더로 옮기기'라 따로 고르지 않는다(다른 방식은 접혀 있다).
    if (find.text(ko.moveToAppFolder).evaluate().isNotEmpty) await t.tap(find.text(ko.moveToAppFolder));
    await t.pump();
    await t.tap(find.text(ko.planRun));
    try {
      await _wait(t, () => find.text(ko.planResultTitle).evaluate().isNotEmpty,
          timeout: const Duration(minutes: 1), what: '정리 결과 창');
    } finally {
      // 허용 창이 떴는지(걸린 시간), 창 없이 거절됐는지 남긴다.
      _report('move consent: ${await AndroidStorage.lastConsent()}, no-dialog help ${find.text(ko.moveNoDialogTitle).evaluate().isNotEmpty}');
    }
    final line = ko.planResultLine(target.replaceAll(RegExp(r'/+$'), ''), '2/2');
    _report('result line ${find.text(line).evaluate().isNotEmpty ? 'ok' : 'missing'}: $line');
    final rels = [for (final a in loose) await _relOf(a.id)];
    _report('loose after -> ${rels.join(', ')}');
    for (final r in rels) {
      expect(r, target, reason: '위치 없는 사진이 고른 내 폴더로 감');
    }
    expect(find.text(line), findsOneWidget, reason: '결과 창에 몇 장 들어갔는지 보임');
    await t.tap(find.text(ko.renameResultOk));
    await t.pump();
    expect(t.takeException(), isNull);
    _report('my folder ok');
  });
}
