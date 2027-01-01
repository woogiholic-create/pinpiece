// 에뮬레이터 자동 테스트: 사용자 입장에서 "여러 종류 사진이 제대로 정리되는가"를 본다.
//
// 시험 사진(가짜 위치·날짜)은 tools/e2e/make_test_photos.py 가 만들어 에뮬레이터에 넣고,
// 사진마다 "어디로 가야 하는지"를 E2E_SPEC(base64 JSON)으로 넘긴다.
// 이 테스트는 실제 앱을 띄워 스캔 → 위치 없는 사진 확인 → "앱 폴더로 옮기기" 정리까지 화면을 눌러 진행하고,
// 끝난 뒤 사진마다 실제 폴더(RELATIVE_PATH)를 읽어 기대와 맞는지 본다.
// 실행: .github/workflows/e2e.yml (요청할 때만, Actions 탭에서 Run workflow)
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:spike/billing/paywall.dart';
import 'package:spike/billing/play_billing.dart';
import 'package:spike/billing/quota.dart';
import 'package:spike/clues/batches.dart';
import 'package:spike/l10n/gen/app_localizations.dart';
import 'package:spike/main.dart';
import 'package:spike/plan/loose_review_page.dart';
import 'package:spike/plan/plan_page.dart';
import 'package:spike/storage/copy_result.dart';
import 'package:spike/storage/organizer.dart';
import 'package:spike/storage/storage_channel.dart';
import 'package:spike/storage/undo_page.dart';
import 'package:spike/store/app_store.dart';
import 'package:spike/store/organize_journal.dart';

import 'e2e_jpeg.dart';

const _spec = String.fromEnvironment('E2E_SPEC');
const _profile = String.fromEnvironment('E2E_PROFILE', defaultValue: 'phone');
// 설정 "받은 사진도 여행 폴더에 넣기"(카톡·퀵쉐어)를 켜고 돌릴지. 기본은 꺼진 채(앱 기본값).
const _takeReceived = bool.fromEnvironment('E2E_TAKE_RECEIVED');

class _Case {
  _Case(Map<String, dynamic> j)
      : name = j['name'] as String,
        dir = j['dir'] as String,
        expect = j['expect'] as String,
        why = j['why'] as String;
  final String name;
  final String dir; // 넣은 폴더(예: DCIM/Camera)
  final String expect; // 'stay'(그대로) 또는 들어가야 할 나라 폴더 이름(예: Japan)
  final String why;
}

void _report(String s) => print('E2E| $s'); // ignore: avoid_print

/// id → 이름·폴더·촬영/추가/수정 시각(MediaStore).
Future<Map<int, Map<Object?, Object?>>> _mediaDates() async =>
    {for (final m in await AndroidStorage.mediaDates()) m['id'] as int: m};

String _trim(String? p) => (p ?? '').replaceAll(RegExp(r'/+$'), '');

Future<void> _wait(WidgetTester t, bool Function() ok, {required Duration timeout, required String what}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('시간 초과: $what');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await t.pump();
  }
}

Future<void> _settle(WidgetTester t, [Duration d = const Duration(milliseconds: 1500)]) async {
  final end = DateTime.now().add(d);
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await t.pump();
  }
}

// 화면 오류(넘침 등)가 어느 위젯에서 났는지 로그에 남기려고 오류 처리기를 잠깐 감싼다.
FlutterExceptionHandler? _origOnError;
bool _hooked = false;

void _hookUiErrors() {
  _origOnError = FlutterError.onError;
  _hooked = true;
  FlutterError.onError = (d) {
    final where = d.toString().split('\n').where((s) => s.contains('file:///')).take(3).join(' / ');
    _report('ui error: ${d.exceptionAsString().split('\n').first} @ $where');
    _origOnError?.call(d);
  };
}

void _unhookUiErrors() {
  if (!_hooked) return;
  FlutterError.onError = _origOnError;
  _hooked = false;
}

void _noUiError(WidgetTester t, String where) {
  final e = t.takeException();
  if (e != null) {
    _unhookUiErrors();
    fail('화면 오류($where): $e');
  }
}

Future<void> _tapText(WidgetTester t, Finder f, String what) async {
  await _wait(t, () => f.evaluate().isNotEmpty, timeout: const Duration(seconds: 30), what: '$what 버튼');
  await t.ensureVisible(f.first);
  await t.pump();
  await t.tap(f.first);
  await t.pump();
}

/// 미디어 관리 권한 없이 돌리는지(run_e2e.sh 네 번째 인자).
const _consent = bool.fromEnvironment('E2E_CONSENT');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('시험 사진이 기대한 폴더로 정리된다 ($_profile)', (t) async {
    expect(_spec, isNotEmpty, reason: 'E2E_SPEC 이 없어요. tools/e2e/run_e2e.sh 로 실행하세요.');
    final cases = [
      for (final j in jsonDecode(utf8.decode(base64.decode(_spec))) as List) _Case(j as Map<String, dynamic>),
    ];
    _report('profile $_profile, take received $_takeReceived, photos ${cases.length}');
    final failed = <String>[];

    // 1) 권한: 실행 스크립트가 설치 직후 adb 로 준다(사람이 누르는 창 없이). 받을 때까지 기다린다.
    const option = PermissionRequestOption(
      androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: true),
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
    _report('permissions ok (sdk ${await AndroidStorage.sdkInt()})');

    // 2) 앱은 갤러리 전체를 읽지 않는다. 고르지 않은 '스페인여행' 폴더(나라 이름이라 예전엔 스탬프가 됐다)를 하나 두고,
    //    앱을 띄운 뒤 시험 사진 폴더만 "정리할 폴더"로 고른다.
    final decoy = await PhotoManager.editor.saveImage(e2eJpeg(DateTime.now().subtract(const Duration(days: 3))),
        filename: 'e2e_decoy.jpg', relativePath: 'Pictures/스페인여행', creationDate: DateTime.now().subtract(const Duration(days: 3)));
    _report('decoy folder saved ${decoy.relativePath}');
    _hookUiErrors();
    await t.pumpWidget(const SpikeApp());
    await _wait(t, () => ScanPage.testApi != null, timeout: const Duration(seconds: 30), what: '첫 화면');
    final api = ScanPage.testApi!;
    await _settle(t, const Duration(seconds: 4));
    await _wait(t, () => !api.busy, timeout: const Duration(minutes: 2), what: '첫 화면 준비');
    final readAtStart = api.idsByName.length;
    _report('at start: read $readAtStart photos, my folders ${api.myFolders.length}');
    if (readAtStart != 0) failed.add('고르기 전에 사진을 읽음($readAtStart장)');
    final dirs = {for (final c in cases) c.dir};
    // 사진이 많으면 여러 번 나눠 읽고 그때마다 정리 화면을 다시 그린다(빌드 186에서 그 사이에 빨간 오류 화면이 떴다).
    // 시험 사진은 적으니 4장씩 나눠 읽어 같은 상황을 만든다.
    await api.setMode(UiMode.organize);
    api.scanPageSize = 4;
    // 읽기가 끝날 때까지 기다리지 않고, 읽는 동안 화면을 계속 그리게 한다(폰에서처럼).
    final picking = api.useFolders(dirs);
    var drawn = 0;
    final pickEnd = DateTime.now().add(const Duration(minutes: 3));
    while (!(api.scanned && !api.busy)) {
      if (DateTime.now().isAfter(pickEnd)) fail('시간 초과: 고른 폴더 스캔');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await t.pump();
      drawn++;
    }
    await picking;
    _noUiError(t, '여러 번 나눠 읽는 동안 정리 화면');
    _report('paged scan frames drawn while reading: $drawn');
    _report('paged scan in organize mode: ok (${api.idsByName.length} photos, 4 per page)');
    api.scanPageSize = 200;
    await api.setMode(UiMode.view);
    await _settle(t);
    final keys = api.myFolders.keys.toSet();
    final missingDirs = [for (final d in dirs) if (!keys.contains('${_trim(d)}/')) d];
    _report('my folders after pick: ${keys.join(', ')}');
    if (missingDirs.isNotEmpty) failed.add('고른 폴더가 내 폴더에 없음: $missingDirs');
    _noUiError(t, '첫 화면');
    // 받은 사진은 기본이 '넣기'라서, 프로필마다 정한 값을 직접 맞춘다.
    for (final src in ReceivedSource.values) {
      await api.setTakeReceived(src, _takeReceived);
    }
    await _settle(t);
    final l = AppLocalizations.of(t.element(find.byType(ScanPage)));
    _report('locale ${l.localeName}');
    final names = api.idsByName;
    _report('scanned ${names.length} photos, visits ${api.visitCount}, root ${api.appFolder}');
    expect(names, isNotEmpty, reason: '스캔에서 사진을 하나도 못 찾았어요');
    for (final line in api.log.take(12).toList().reversed) {
      _report('log $line');
    }

    // 3) 화면 둘러보기: 모드와 탭마다 그려 보고 넘침·오류가 없는지 본다.
    for (final m in [UiMode.organize, UiMode.view]) {
      await api.setMode(m);
      await _settle(t);
      _noUiError(t, 'mode ${m.name}');
    }
    for (var i = 0; i < 4; i++) {
      api.setViewTab(i);
      await _settle(t);
      _noUiError(t, 'view tab $i');
    }
    // 아래 탭 바: 홈·지도·폴더·스탬프를 차례로 눌러 본다(홈에는 정리 시작 카드가 있어야 한다).
    for (final tab in NavTab.values) {
      api.goTab(tab);
      await _settle(t);
      _noUiError(t, 'nav tab ${tab.name}');
    }
    api.goTab(NavTab.home);
    await _settle(t);
    expect(find.byKey(const ValueKey('home-start')), findsOneWidget, reason: '홈에 사진 정리하기 카드가 보임');
    _report('ui ok: modes, view tabs and nav tabs');

    // 스탬프 지우기: 전체 초기화 → 되돌리기, 하나 지우기 → 되돌리기. 사진은 건드리지 않는다(목록에서만 뺌).
    api.goTab(NavTab.stamps);
    await _settle(t);
    final menus = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('stamp-menu-'));
    final before = menus.evaluate().length;
    if (before == 0) {
      _report('stamps: none to delete');
    } else {
      await _tapText(t, find.byKey(const ValueKey('stamp-reset')), '스탬프 전체 초기화');
      await _tapText(t, find.byKey(const ValueKey('stamp-delete-ok')), '초기화 확인');
      await _settle(t);
      final afterReset = menus.evaluate().length;
      expect(afterReset, 0, reason: '전체 초기화 뒤 스탬프 없음');
      // 지운 스탬프 목록을 열어 '모두 되살리기'.
      await _tapText(t, find.byKey(const ValueKey('stamp-restore')), '지운 스탬프 목록');
      await _settle(t);
      await _tapText(t, find.byKey(const ValueKey('stamp-restore-all')), '모두 되살리기');
      await _settle(t);
      final restored = menus.evaluate().length;
      expect(restored, before, reason: '되살리기로 스탬프가 돌아옴');
      await _tapText(t, menus.first, '스탬프 메뉴');
      await _settle(t);
      await _tapText(t, find.text(l.stampDelete), '스탬프 지우기');
      await _tapText(t, find.byKey(const ValueKey('stamp-delete-ok')), '지우기 확인');
      await _settle(t);
      final afterOne = menus.evaluate().length;
      expect(afterOne, before - 1, reason: '하나만 지워짐');
      // 지운 바로 뒤 아래에 뜨는 '되돌리기'로 바로 살린다.
      await _tapText(t, find.byKey(const ValueKey('stamp-undo')), '지운 스탬프 되돌리기(바로)');
      await _settle(t, const Duration(seconds: 2));
      final undone = menus.evaluate().length;
      expect(undone, before, reason: '바로 되돌리기로 스탬프가 돌아옴');
      // 하나 지운 뒤 지운 스탬프 목록에서 그 나라만 되살리기.
      await _tapText(t, menus.first, '스탬프 메뉴 2');
      await _settle(t);
      await _tapText(t, find.text(l.stampDelete), '스탬프 지우기 2');
      await _tapText(t, find.byKey(const ValueKey('stamp-delete-ok')), '지우기 확인 2');
      await _settle(t);
      ScaffoldMessenger.of(t.element(find.byType(ScanPage))).hideCurrentSnackBar();
      await _settle(t);
      // 메뉴를 누를 때 목록이 내려가 맨 위 줄이 화면 밖으로 나간다. 맨 위로 올린다.
      // 좁은 화면은 'stamps-list-0', 넓은 화면(태블릿·폴드)은 열 수가 붙은 키라서 앞부분으로 찾는다.
      await t.fling(
          find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('stamps-list-')),
          const Offset(0, 2000),
          4000);
      await _settle(t);
      await _tapText(t, find.byKey(const ValueKey('stamp-restore')), '지운 스탬프 목록 2');
      await _settle(t);
      await _tapText(
          t,
          find.byWidgetPredicate((w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('stamp-restore-') &&
              (w.key! as ValueKey<String>).value != 'stamp-restore-all'),
          '한 나라 되살리기');
      await _settle(t);
      final one = menus.evaluate().length;
      if (one != before) failed.add('지운 스탬프 한 나라 되살리기: $one / $before');
      _noUiError(t, 'stamps delete');
      _report('stamps ok: $before, reset $afterReset, restored $restored, one deleted $afterOne, undo $undone, restore one $one');
    }

    // 폴더 탭: 여행 카드의 도시 폴더를 누르면 사진·동영상 목록 → 누르면 크게 보기 → 옆으로 넘기기.
    api.goTab(NavTab.folders);
    await _settle(t);
    bool keyStarts(Widget w, String p) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(p);
    final cityFolders = find.byWidgetPredicate((w) => keyStarts(w, 'city-folder-'));
    if (cityFolders.evaluate().isEmpty) {
      _report('folder photos: no city folder');
    } else {
      final name = (cityFolders.evaluate().first.widget.key! as ValueKey<String>).value.substring('city-folder-'.length);
      await t.ensureVisible(cityFolders.first);
      await _settle(t);
      await _tapText(t, cityFolders.first, '도시 폴더 열기');
      await _wait(t, () => find.byKey(const ValueKey('folder-photos')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20), what: '폴더 사진 목록');
      await _settle(t);
      _noUiError(t, 'folder photos grid');
      final tiles = find.byWidgetPredicate((w) => keyStarts(w, 'folder-photo-'));
      final videoTiles = find.ancestor(of: find.byIcon(Icons.play_arrow_rounded), matching: tiles);
      final nTiles = tiles.evaluate().length;
      final nVideos = videoTiles.evaluate().length;
      if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 16));
      await _tapText(t, tiles.first, '사진 크게 보기');
      await _wait(t, () => find.byType(PageView).evaluate().isNotEmpty, timeout: const Duration(seconds: 20), what: '크게 보기');
      await _settle(t, const Duration(seconds: 2));
      _noUiError(t, 'photo viewer');
      var swiped = 'single';
      if (nTiles > 1) {
        await t.fling(find.byType(PageView), const Offset(-600, 0), 2000);
        await _settle(t, const Duration(seconds: 2));
        swiped = 'next';
        await t.fling(find.byType(PageView), const Offset(600, 0), 2000);
        await _settle(t, const Duration(seconds: 2));
        swiped = 'next+prev';
        _noUiError(t, 'photo viewer swipe');
      }
      Navigator.of(t.element(find.byType(PageView))).pop();
      await _settle(t);
      var played = 'no video';
      if (nVideos > 0) {
        await _tapText(t, videoTiles.first, '동영상 열기');
        await _wait(t, () => find.byKey(const ValueKey('video-tap')).evaluate().isNotEmpty,
            timeout: const Duration(seconds: 20), what: '동영상 화면');
        await _settle(t, const Duration(seconds: 1));
        await _tapText(t, find.byKey(const ValueKey('video-tap')).first, '동영상 재생');
        await _settle(t, const Duration(seconds: 4));
        _noUiError(t, 'video play');
        played = find.byIcon(Icons.error_outline).evaluate().isNotEmpty ? 'error' : 'played';
        if (played == 'error') failed.add('동영상 재생 실패');
        if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 16));
        Navigator.of(t.element(find.byType(PageView))).pop();
        await _settle(t);
      }
      Navigator.of(t.element(find.byKey(const ValueKey('folder-photos')))).pop();
      await _settle(t);
      _report('folder photos ok: $name, $nTiles items, $nVideos videos, swipe $swiped, video $played');
    }

    // 4) 정리: 정리 모드 → 위치 없는 사진 확인(처음 표시 그대로) → 앱 폴더로 옮기기 → 이대로 정리.
    await api.setMode(UiMode.organize);
    await _settle(t);
    final places = find.byKey(const ValueKey('trip-places'));
    if (places.evaluate().isNotEmpty) {
      await t.ensureVisible(places.first);
      await _settle(t);
      _report('trip places: ${(places.evaluate().first.widget as Text).data}');
      // 한국어 환경은 캡처되게 잠깐 둔다.
      if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 16));
    }
    unawaited(api.openPlan());
    // 정리 전 안내 창(GPS가 틀리거나 추정한 사진은 잘못 들어갈 수 있음)이 먼저 뜬다. 확인을 누른다.
    await _wait(t, () => find.byKey(const ValueKey('sort-guide-ok')).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 30), what: '정리 전 안내 창');
    _report('sort guide shown');
    // 한국어 환경에서는 15초마다 찍는 화면 캡처에 안내 창이 남도록 잠깐 둔다.
    if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 17));
    await _tapText(t, find.byKey(const ValueKey('sort-guide-ok')), '안내 확인');
    await _wait(
      t,
      () => find.byType(LooseReviewPage).evaluate().isNotEmpty || find.byType(PlanPage).evaluate().isNotEmpty,
      timeout: const Duration(seconds: 30),
      what: '정리 화면',
    );
    await _settle(t);
    _noUiError(t, '위치 없는 사진 확인 화면');
    if (find.byType(LooseReviewPage).evaluate().isNotEmpty) {
      // "n장 넣고 계속" 버튼(언어마다 글이 달라 앱 문구에서 앞뒤를 떼어 찾는다)
      final parts = l.looseApplyN(987654).split('987654');
      final add = find.textContaining(
          RegExp('^${RegExp.escape(parts.first)}\\d+${RegExp.escape(parts.last)}\$'));
      final skip = find.text(l.looseSkipAll);
      final w = add.evaluate().isNotEmpty ? add.evaluate().first.widget : null;
      final label = w is Text ? w.data : (w is RichText ? w.text.toPlainText() : l.looseSkipAll);
      _report('loose review: $label');
      await _tapText(t, add.evaluate().isNotEmpty ? add : skip, '위치 없는 사진 확인');
    }
    // 나라·도시 이름이 길면 줄인 이름을 고르는 창이 뜬다. 시험에서는 그대로 쓰기를 누른다.
    final planEnd = DateTime.now().add(const Duration(seconds: 60));
    while (find.byType(PlanPage).evaluate().isEmpty) {
      if (DateTime.now().isAfter(planEnd)) fail('시간 초과: 정리 미리보기');
      final keep = find.byKey(const ValueKey('short-name-keep'));
      if (keep.evaluate().isNotEmpty) {
        _report('short name dialog: keep');
        await t.tap(keep.first);
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await t.pump();
    }
    await _settle(t);
    _noUiError(t, '정리 미리보기');
    // 기본 방식이 '앱 폴더로 옮기기'라 버튼은 '다른 방식' 안에 접혀 있다. 보이면 눌러 확실히 고른다.
    if (find.text(l.moveToAppFolder).evaluate().isNotEmpty) await _tapText(t, find.text(l.moveToAppFolder), '앱 폴더로 옮기기');
    final datesBefore = await _mediaDates();
    await _tapText(t, find.text(l.planRun), '이대로 정리');
    // 정리가 끝나면 폴더마다 몇 장 들어갔는지 결과 창이 뜬다. 확인을 눌러 닫는다.
    await _wait(t, () => find.text(l.planResultTitle).evaluate().isNotEmpty || find.byType(PlanPage).evaluate().isEmpty,
        timeout: const Duration(minutes: 3), what: '정리 결과 창');
    if (find.text(l.planResultTitle).evaluate().isNotEmpty) {
      _report('plan result dialog shown');
      await _tapText(t, find.text(l.renameResultOk), '결과 확인');
    }
    await _wait(t, () => find.byType(PlanPage).evaluate().isEmpty,
        timeout: const Duration(minutes: 3), what: '정리 끝');
    // 정리가 끝나면 앱이 고른 폴더를 비우고 다시 읽는다. 그게 끝날 때까지 기다린다.
    await _wait(t, () => api.log.any((x) => x.contains('selection cleared after organize')) && !api.busy,
        timeout: const Duration(minutes: 3), what: '정리 뒤 고른 폴더 비우기');
    await _settle(t);
    _noUiError(t, '정리 뒤');
    for (final line in api.log.take(12).toList().reversed) {
      _report('log $line');
    }
    // 옮긴 사진·동영상의 시각(갤러리 '최근 항목' 정렬에 쓰는 값)이 그대로인지 본다.
    {
      final after = await _mediaDates();
      var moved = 0;
      final diff = <String, int>{'taken': 0, 'added': 0, 'modified': 0, 'file': 0};
      final examples = <String>[];
      for (final e in after.entries) {
        final b = datesBefore[e.key];
        if (b == null || b['rel'] == e.value['rel']) continue;
        moved++;
        final a = e.value;
        final ch = <String>[
          if (a['taken'] != b['taken']) 'taken',
          if (a['added'] != b['added']) 'added',
          if (a['modified'] != b['modified']) 'modified',
          if (((a['fileMs'] as int) - (b['fileMs'] as int)).abs() > 2000) 'file',
        ];
        for (final c in ch) {
          diff[c] = diff[c]! + 1;
        }
        if (ch.isNotEmpty && examples.length < 3) {
          examples.add('${a['name']} ${ch.map((c) => '$c ${b[c == 'file' ? 'fileMs' : c]}->${a[c == 'file' ? 'fileMs' : c]}').join(', ')}');
        }
      }
      _report('dates after move: moved $moved, changed $diff${examples.isEmpty ? '' : ' e.g. ${examples.join(' / ')}'}');
      if (diff['taken']! > 0) failed.add('옮긴 사진 촬영 시각 바뀜 ${diff['taken']}');
      if (diff['modified']! > 0 || diff['file']! > 0) failed.add('옮긴 사진 수정 시각 바뀜 ${diff['modified']}/${diff['file']}');
    }
    // 정리를 마친 뒤에는 '이대로 정리 실행' 숫자가 남지 않아야 한다(정리한 사진은 다시 세지 않는다).
    final runLabels = [
      for (final w in find.byType(Text).evaluate().map((e) => e.widget as Text))
        if ((w.data ?? '').startsWith(l.runOrganize)) w.data!
    ];
    _report('run button after organize: ${runLabels.join(' | ')}, part chips ${find.byKey(const Key('part-city')).evaluate().length}');
    expect(runLabels.where((x) => x != l.runOrganize), isEmpty, reason: '정리 뒤 실행 버튼 숫자가 남음: $runLabels');
    // 정리가 끝나면 고른 폴더가 비워진다. 뒤 단계(새로고침·스탬프)를 위해 처음 고른 폴더를 다시 고른다.
    await api.useFolders(dirs);
    await _wait(t, () => api.scanned && !api.busy, timeout: const Duration(minutes: 3), what: '정리 뒤 처음 폴더 다시 고르기');

    _unhookUiErrors();

    // 5) 결과: 기기의 모든 사진을 다시 읽어 시험 사진마다 지금 폴더를 본다.
    // 동영상도 사진과 같이 옮겨져야 하므로 사진+동영상을 모두 읽는다.
    final paths = await PhotoManager.getAssetPathList(type: RequestType.common, onlyAll: true);
    final now = <String, String>{};
    for (final p in paths) {
      final n = await p.assetCountAsync;
      for (var page = 0; page * 200 < n; page++) {
        for (final a in await p.getAssetListPaged(page: page, size: 200)) {
          final fresh = await AssetEntity.fromId(a.id) ?? a;
          now[await fresh.titleAsync] = _trim(fresh.relativePath);
        }
      }
    }
    final root = 'Pictures/${api.appFolder}';
    for (final c in cases) {
      final at = now[c.name];
      final ok = at != null &&
          (c.expect == 'stay' ? at == _trim(c.dir) : at.startsWith('$root/') && at.contains(c.expect));
      final want = c.expect == 'stay' ? '그대로(${_trim(c.dir)})' : '$root/…${c.expect}…';
      _report('${ok ? 'PASS' : 'FAIL'} | ${c.name} | ${c.why} | 기대 $want | 결과 ${at ?? '사진 없음'}');
      if (!ok) failed.add('${c.name}: 기대 $want, 결과 ${at ?? '사진 없음'}');
    }
    _report('summary ${cases.length - failed.length}/${cases.length} passed');

    // 6) 내 폴더: 정리한 폴더가 목록에 들어가고 스탬프로 보인다. 고르지 않은 폴더는 스탬프가 되지 않는다.
    await _wait(t, () => !api.busy, timeout: const Duration(minutes: 2), what: '정리 뒤 준비');
    await api.refreshPhotos();
    await _wait(t, () => !api.busy, timeout: const Duration(minutes: 2), what: '새로고침');
    await _settle(t, const Duration(seconds: 3));
    final sorted = api.myFolders.keys.where((k) => k.startsWith('$root/')).toList();
    final stampNames = api.folderStampNames;
    _report('my folders ${api.myFolders.length}, sorted ${sorted.length}: ${sorted.take(6).join(', ')}');
    _report('folder stamps: ${stampNames.join(', ')}');
    final countries = {for (final c in cases) if (c.expect != 'stay') c.expect};
    final stampOfSorted = stampNames.any((n) => countries.any(n.contains));
    if (sorted.isEmpty) failed.add('정리한 폴더가 내 폴더에 없음');
    if (!stampOfSorted) failed.add('정리한 폴더가 스탬프로 안 보임: $stampNames');
    if (stampNames.any((n) => n.contains('스페인'))) failed.add('고르지 않은 스페인여행 폴더가 스탬프로 보임');
    // 지웠거나 옮긴 폴더(목록에만 있는 없는 경로)는 찾지 않고 목록에서 뺀다.
    await api.rememberFolder('Pictures/없는폴더_e2e');
    // 정리한 폴더 하나를 지도에서 끄면 그 스탬프가 사라진다.
    final hideName = stampNames.firstWhere((n) => countries.any(n.contains), orElse: () => '');
    final hideKey = sorted.firstWhere((k) => k.endsWith('/$hideName/'), orElse: () => '');
    if (hideKey.isNotEmpty) await api.setFolderShown(hideKey, false);
    await api.refreshPhotos();
    await _wait(t, () => !api.busy, timeout: const Duration(minutes: 2), what: '새로고침 2');
    await _settle(t, const Duration(seconds: 3));
    final pruned = !api.myFolders.containsKey('Pictures/없는폴더_e2e/');
    final hidden = hideKey.isEmpty || !api.folderStampNames.contains(hideName);
    _report('missing folder dropped $pruned, hidden "$hideName" gone from stamps $hidden');
    if (!pruned) failed.add('없는 폴더가 목록에 남음');
    if (!hidden) failed.add('지도에서 끈 폴더가 스탬프에 남음');
    if (hideKey.isNotEmpty) await api.setFolderShown(hideKey, true);
    if (failed.isEmpty) _report('my folders ok');

    // 7) 앱으로 돌아와도 저절로 다시 읽지 않고, 사진 새로고침 버튼을 누를 때만 고른·정리한 폴더를 다시 읽는다.
    await api.setMode(UiMode.view);
    api.goTab(NavTab.home);
    await _settle(t);
    final when = DateTime.now().subtract(const Duration(hours: 1));
    // 저장한 사진의 파일 이름은 폰이 바꿀 수 있어서 id 로 찾는다. 정리 뒤에도 남는 고른 폴더(화면 캡처)에 넣는다.
    final saved = await PhotoManager.editor.saveImage(e2eJpeg(when),
        filename: 'e2e_resume_0.jpg', relativePath: 'Pictures/Screenshots', creationDate: when);
    bool hasNew() => api.idsByName.containsValue(saved.id);
    // 뒤로 간 동안은 화면을 그리지 않으므로 사이에 pump 하지 않는다.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(t, const Duration(seconds: 6));
    final readOnReturn = hasNew() || api.busy;
    await _tapText(t, find.byKey(const ValueKey('photo-refresh')), '사진 새로고침');
    var refreshOk = true;
    try {
      await _wait(t, () => hasNew() && !api.busy, timeout: const Duration(minutes: 2), what: '새로고침 뒤 새 사진');
    } catch (_) {
      refreshOk = false;
    }
    _noUiError(t, '사진 새로고침');
    _report('return: read by itself $readOnReturn; refresh button: read new photo ${hasNew()}');
    if (!readOnReturn && refreshOk) {
      _report('refresh button ok');
    } else {
      failed.add('사진 새로고침: 돌아오자 저절로 읽음 $readOnReturn, 버튼 뒤 새 사진 ${hasNew()}');
    }

    // 7-1) 정리를 마친 폴더를 다시 고르고 새 폴더를 하나 더 고르면, '이대로 정리 실행' 숫자는 새로 정리할 폴더 수(1)만.
    final doneFolder = sorted.isEmpty ? '' : _trim(sorted.first);
    if (doneFolder.isNotEmpty) {
      await api.setMode(UiMode.organize);
      await api.useFolders({doneFolder, 'Pictures/e2e_more'});
      await _wait(t, () => api.scanned && !api.busy, timeout: const Duration(minutes: 3), what: '정리한 폴더 + 새 폴더 스캔');
      await _settle(t);
      final again = [
        for (final w in find.byType(Text).evaluate().map((e) => e.widget as Text))
          if ((w.data ?? '').startsWith(l.runOrganize)) w.data!
      ];
      _report('picked sorted $doneFolder + new folder: ${again.join(' | ')}');
      if (!again.contains(l.runOrganizeN(1))) failed.add('정리한 폴더를 다시 고르면 실행 숫자가 1이 아님: $again');
      // Lian 이 쓴 순서: 정리를 마친 뒤 새 폴더 하나만 고르면 (1).
      await api.useFolders({'Pictures/e2e_more'});
      await _wait(t, () => api.scanned && !api.busy, timeout: const Duration(minutes: 3), what: '새 폴더 하나만');
      await _settle(t);
      final onlyNew = [
        for (final w in find.byType(Text).evaluate().map((e) => e.widget as Text))
          if ((w.data ?? '').startsWith(l.runOrganize)) w.data!
      ];
      _report('picked only new folder: ${onlyNew.join(' | ')}');
      if (!onlyNew.contains(l.runOrganizeN(1))) failed.add('새 폴더 하나만 고르면 실행 숫자가 1이 아님: $onlyNew');
      // 같은 경우에 여행 수·여행지·사진 수·미리보기 폴더도 새 폴더 것만이어야 한다(예전에 정리한 폴더가 섞이면 안 됨).
      final tripForms = {for (var k = 0; k <= 60; k++) l.tripsFound(k)};
      final tripTexts = [
        for (final w in find.byType(Text).evaluate().map((e) => e.widget as Text))
          if (tripForms.contains(w.data)) w.data!
      ];
      // 여행 카드가 화면 아래쪽이면 아직 안 그려져 있을 수 있어 내려서 찾는다.
      final placesF = find.byKey(const ValueKey('trip-places'));
      if (placesF.evaluate().isEmpty) {
        try {
          await t.scrollUntilVisible(placesF, 300, scrollable: find.byType(Scrollable).first, maxScrolls: 20);
        } catch (_) {}
        await _settle(t);
      }
      final places = placesF.evaluate().isEmpty ? api.tripPlacesText : ((placesF.evaluate().first.widget as Text).data ?? '');
      final sub = find.text(l.tripsFoundSub(1, 1, 1)).evaluate().length;
      _report('only new folder: trips ${tripTexts.join(' | ')}, places "$places", sub(1,1,1) $sub, '
          'org trips ${api.orgTripCount}, preview ${api.previewFolders.join(' ; ')}');
      if (api.orgTripCount != 1) failed.add('새 폴더 하나만: 여행 수가 1곳이 아님 ${api.orgTripCount}');
      if (tripTexts.isNotEmpty && (tripTexts.length != 1 || tripTexts.first != l.tripsFound(1))) {
        failed.add('새 폴더 하나만: 화면의 여행 수 글이 1곳이 아님 $tripTexts');
      }
      if (places.isEmpty || places.contains('·')) failed.add('새 폴더 하나만: 여행지가 새 폴더 하나가 아님 "$places"');
      if (tripTexts.isNotEmpty && sub != 1) failed.add('새 폴더 하나만: 나라·도시·사진 수가 1·1·1 이 아님');
      if (api.previewFolders.length != 1 || !api.previewFolders.first.endsWith(' 1')) {
        failed.add('새 폴더 하나만: 미리보기 폴더가 새 폴더 것만이 아님 ${api.previewFolders}');
      }
      if (l.localeName.startsWith('ko') && placesF.evaluate().isNotEmpty) {
        await t.ensureVisible(placesF.first);
        await _settle(t, const Duration(seconds: 16));
      }
      await api.useFolders(dirs);
      await _wait(t, () => api.scanned && !api.busy, timeout: const Duration(minutes: 3), what: '처음 고른 폴더로 되돌리기');
      // 앨범 고르기: 정리한 앨범은 테마 색 테두리와 '정리됨', 고른 앨범은 체크와 옅은 색(한국어 환경은 캡처되게 잠깐 둔다).
      unawaited(api.pickAlbums());
      final orgBadge = find.byKey(const ValueKey('album-organized'));
      await _wait(t, () => orgBadge.evaluate().isNotEmpty, timeout: const Duration(seconds: 30), what: '정리된 앨범 표시');
      _report('album picker: organized ${orgBadge.evaluate().length}');
      if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 17));
      Navigator.of(t.element(orgBadge.first)).pop();
      await _settle(t);
      await api.setMode(UiMode.view);
      await _settle(t);
    }

    // 이용권: 정리한 수가 세졌는지, 무료 수가 모자랄 때 창(정가 줄긋기·할인가·쿠폰·남은 수만 정리), 쿠폰, 구매(가짜 결제).
    {
      final q = api.quota;
      _report('quota after organize: used ${q.used}, limit ${q.limit}, owned ${q.owned}');
      if (q.used <= 0) failed.add('정리한 수가 세지지 않음');
      final realBilling = PlayBilling.instance;
      final saved = (q.used, q.bonus, q.owned);
      PlayBilling.instance = FakePlayBilling(
          offer: const LifetimeOffer(
              price: '₩1,400', priceMicros: 1400000000, fullPrice: '₩7,000', fullPriceMicros: 7000000000, offerToken: 't'));
      q
        ..used = freePhotoLimit - 5
        ..bonus = 0
        ..owned = false;
      final r1 = api.openPaywall(need: 30);
      await _wait(t, () => find.byKey(const ValueKey('lifetime-price')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20), what: '이용권 창');
      await _settle(t);
      _noUiError(t, 'paywall');
      String txt(String k) => (find.byKey(ValueKey(k)).evaluate().first.widget as Text).data ?? '';
      final partial = find.byKey(const ValueKey('paywall-partial'));
      _report('paywall: full ${txt('lifetime-full-price')}, price ${txt('lifetime-price')}, '
          'promo ${find.byKey(const ValueKey('lifetime-promo')).evaluate().length}, partial ${partial.evaluate().length}, '
          'coupon ${find.byKey(const ValueKey('coupon-field')).evaluate().length}');
      if (l.localeName.startsWith('ko')) await _settle(t, const Duration(seconds: 16));
      await t.enterText(find.byKey(const ValueKey('coupon-field')), 'WRONG');
      await _tapText(t, find.byKey(const ValueKey('coupon-apply')), '틀린 쿠폰');
      await _settle(t);
      final wrong = txt('paywall-msg');
      // 두 번째 글자 넣기는 기기 키보드와 엉켜 안 들어갈 때가 있어 입력 칸 값을 바로 바꾼다.
      (t.widget(find.byKey(const ValueKey('coupon-field'))) as TextField).controller!.text = 'jwyyyj';
      await t.pump();
      final typed = (t.widget(find.byKey(const ValueKey('coupon-field'))) as TextField).controller?.text;
      // 키보드가 올라오며 창이 움직이는 중이면 누름이 빗나갈 수 있어, 안 들어갔으면 두 번까지 다시 누른다.
      FocusManager.instance.primaryFocus?.unfocus();
      await _settle(t);
      for (var k = 0; k < 3 && q.bonus == 0 && find.byKey(const ValueKey('coupon-apply')).evaluate().isNotEmpty; k++) {
        await _tapText(t, find.byKey(const ValueKey('coupon-apply')), '쿠폰 넣기');
        await _settle(t);
      }
      _report('coupon typed "$typed", bonus ${q.bonus}, sheet ${find.byKey(const ValueKey('paywall')).evaluate().length}');
      // 창이 닫히는 움직임이 끝나야 결과가 온다(화면을 그려 줘야 끝난다).
      await _wait(t, () => find.byKey(const ValueKey('paywall')).evaluate().isEmpty,
          timeout: const Duration(seconds: 15), what: '쿠폰 넣은 뒤 창 닫힘');
      final choice = await r1.timeout(const Duration(seconds: 5));
      await _settle(t);
      _report('coupon: wrong "$wrong", then ${choice.name}, bonus ${q.bonus}, remaining ${q.remaining}');
      if (q.bonus != couponBonus || choice != PaywallChoice.all) failed.add('쿠폰 적용 안 됨');
      // 설정에서 여는 창으로 평생이용권 사기(가짜 결제).
      final r2 = api.openPaywall();
      await _wait(t, () => find.byKey(const ValueKey('lifetime-buy')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 20), what: '이용권 창 2');
      await _settle(t);
      await _tapText(t, find.byKey(const ValueKey('lifetime-buy')), '평생이용권 사기');
      await _wait(t, () => find.byKey(const ValueKey('paywall')).evaluate().isEmpty,
          timeout: const Duration(seconds: 15), what: '구매 뒤 창 닫힘');
      final c2 = await r2.timeout(const Duration(seconds: 5));
      await _settle(t, const Duration(seconds: 2));
      _report('lifetime buy: ${c2.name}, owned ${q.owned}, remaining ${q.remaining}');
      if (!q.owned) failed.add('평생이용권 구매가 반영 안 됨');
      ScaffoldMessenger.of(t.element(find.byType(ScanPage))).hideCurrentSnackBar();
      q
        ..used = saved.$1
        ..bonus = saved.$2
        ..owned = saved.$3;
      await q.save(await AppStore.open());
      PlayBilling.instance = realBilling;
      await _settle(t);
    }

    // 8) 같은 폴더로 두 번 복사하면 두 번째는 새 사본을 만들지 않는다. 그리고 정리 되돌리기.
    final store = await AppStore.open();
    final journals = JournalStore(store);
    final copyRel = 'Pictures/${api.appFolder}/e2e_copy/';
    final org = Organizer(onJournal: journals.add);
    final src = await AssetEntity.fromId(saved.id) ?? saved; // 원래 폴더(relativePath)까지 읽힌 것으로
    org.beginJournal();
    final c1 = await org.copyToRel(src, copyRel);
    final c2 = await org.copyToRel(src, copyRel);
    await org.endJournal();
    final copies = await AndroidStorage.listFolder(copyRel);
    for (final k in copies) {
      final a = await AssetEntity.fromId(k.startsWith('v') ? k.substring(1) : k);
      _report('copy folder item: ${a == null ? '?' : await a.titleAsync} ${a?.size}');
    }
    // 두 번째 복사는 새 파일을 만들지 않고 첫 번째 사본 주소를 그대로 돌려준다.
    // 새로 만든 주소는 external_primary, 찾은 주소는 external 로 올 수 있어 id 로 비교한다.
    final sameFile = c1 != 'failed' && mediaKeyFromUri(c1) != null && mediaKeyFromUri(c1) == mediaKeyFromUri(c2);
    _report('copy twice: first ${c1 == 'failed' ? 'failed' : 'ok'}, second reused first $sameFile, '
        'files in folder ${copies.length}');
    if (!sameFile || copies.length != 1) {
      failed.add('같은 폴더 두 번 복사: 같은 파일 다시 씀 $sameFile, 폴더 안 ${copies.length}개');
    }
    final list = await journals.load();
    final moveJ = list.where((j) => j.moved > 0).toList();
    final copyJ = list.where((j) => j.copied > 0).toList();
    _report('journals ${list.length}: move runs ${moveJ.length} (${moveJ.isEmpty ? 0 : moveJ.first.moved} photos), '
        'copy runs ${copyJ.length}');
    if (moveJ.isEmpty) failed.add('정리(옮기기) 기록이 없음');
    if (copyJ.isEmpty || copyJ.first.entries.length != 2 || copyJ.first.copied != 1) {
      failed.add('복사 기록: ${copyJ.isEmpty ? '없음' : '항목 ${copyJ.first.entries.length}, 새 사본 ${copyJ.first.copied}'}');
    }
    _hookUiErrors();
    unawaited(t.state<NavigatorState>(find.byType(Navigator).first).push(
        MaterialPageRoute<void>(builder: (_) => UndoPage(store: journals))));
    await _settle(t, const Duration(seconds: 2));
    Future<bool> runUndo(OrganizeJournal j, String what) async {
      await _tapText(t, find.byKey(ValueKey('undo-run-${j.id}')), '$what 되돌리기');
      await _tapText(t, find.byKey(const ValueKey('undo-confirm')), '$what 되돌리기 확인');
      try {
        await _wait(t, () => find.byKey(const ValueKey('undo-ok')).evaluate().isNotEmpty,
            timeout: const Duration(minutes: 3), what: '$what 되돌리기 결과');
      } catch (_) {
        return false;
      }
      await _tapText(t, find.byKey(const ValueKey('undo-ok')), '$what 결과 확인');
      await _settle(t);
      return true;
    }

    // 복사본 휴지통은 미디어 관리 권한이 없으면 시스템 창이 다르게 떠서, 권한 있는 환경에서만 누른다.
    if (copyJ.isNotEmpty && !_consent) {
      final ok = await runUndo(copyJ.first, '복사');
      final left = await AndroidStorage.listFolder(copyRel);
      final original = await AssetEntity.fromId(saved.id);
      _report('undo copy: finished $ok, copies left ${left.length}, original kept ${original != null}');
      if (!ok || left.isNotEmpty || original == null) {
        failed.add('복사 되돌리기: 끝남 $ok, 남은 사본 ${left.length}, 원본 ${original != null}');
      }
    }
    if (moveJ.isNotEmpty) {
      final ok = await runUndo(moveJ.first, '정리');
      var back = 0, notBack = <String>[];
      var kept = 0;
      for (final c in cases.where((c) => c.expect != 'stay')) {
        final id = names[c.name];
        final a = id == null ? null : await AssetEntity.fromId(id);
        // 안드로이드는 사진을 Download 같은 곳으로는 옮기지 못하게 해서, 그런 사진은 정리한 폴더에 남는다.
        final returnable = canReturnTo(c.name.toLowerCase().endsWith('.mp4') ? 'v' : '1', '${_trim(c.dir)}/');
        if (!returnable && a != null && _trim(a.relativePath).startsWith('Pictures/${api.appFolder}/')) {
          kept++;
        } else if (returnable && a != null && _trim(a.relativePath) == _trim(c.dir)) {
          back++;
        } else {
          notBack.add('${c.name}→${a == null ? '없음' : _trim(a.relativePath)}');
        }
      }
      final after = await journals.load();
      final marked = after.any((j) => j.id == moveJ.first.id && j.undone);
      _report('undo organize: finished $ok, back in original folder $back, kept (folder not allowed) $kept, '
          'not back ${notBack.length}, marked $marked');
      if (!ok || notBack.isNotEmpty || !marked) {
        failed.add('정리 되돌리기: 끝남 $ok, 안 돌아온 사진 ${notBack.take(5).join(', ')}, 기록 표시 $marked');
      }
    }
    _noUiError(t, '정리 되돌리기');
    if (failed.isEmpty) _report('undo ok');

    _unhookUiErrors();
    expect(failed, isEmpty, reason: failed.join('\n'));
  });
}
