// 에뮬레이터에서 "이름만 바꾸기"와 "직접 정리한 폴더 스탬프"가 실제로 되는지 본다.
// 사용자가 직접 만든 것 같은 폴더(일본여행, 2023 오사카)를 앱이 만들고(위치 정보 없는 그림),
// 폴더 이름 바꾸기 화면에서 이름만 바꾸기를 눌러 사진 경로가 새 이름으로 옮겨졌는지 확인한다.
// 실행: tools/e2e/run_e2e.sh 가 sort_test 다음에 돌린다.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'dart:typed_data';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:spike/geo/city_db.dart';
import 'package:spike/l10n/gen/app_localizations.dart';
import 'package:spike/storage/folder_rules.dart';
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

Future<Uint8List> _png(int seed) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 64, 64), Paint()..color = Color(0xFF000000 | (seed * 2654435) & 0xFFFFFF));
  final img = await rec.endRecording().toImage(64, 64);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd!.buffer.asUint8List();
}

Future<List<AssetEntity>> _make(String folder, int n, DateTime when, String tag) async {
  final out = <AssetEntity>[];
  for (var i = 0; i < n; i++) {
    out.add(await PhotoManager.editor.saveImage(await _png(i + tag.hashCode),
        filename: 'e2e_${tag}_$i.png', relativePath: 'Pictures/$folder', creationDate: when.add(Duration(hours: i))));
  }
  return out;
}

Future<String> _relOf(String id) async {
  final a = await AssetEntity.fromId(id);
  return a?.relativePath ?? '(없음)';
}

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
      if (ps.hasAccess && mm) break;
      if (DateTime.now().isAfter(permEnd)) fail('권한을 받지 못했어요: photos $ps, manage media $mm');
      await Future<void>.delayed(const Duration(seconds: 1));
    }

    // 1) 사용자가 직접 만든 것 같은 폴더 두 개(위치 정보 없음)
    final japan = await _make('일본여행', 2, DateTime(2024, 10, 2, 10), 'jp');
    final osaka = await _make('2023 오사카', 2, DateTime(2023, 5, 14, 9), 'osaka');
    for (final a in [...japan, ...osaka]) {
      _report('made ${a.title} at ${await _relOf(a.id)} taken ${a.createDateTime}');
    }

    // 2) 직접 만든 폴더로 스탬프가 생긴다(폴더 이름만 읽음, 집 나라가 일본이 아닌 에뮬레이터)
    final db = await CityDb.open();
    final stamps = await loadFolderStamps(db: db, lang: 'ko', home: 'KR');
    final jp = stamps.where((s) => s.cc == 'JP').toList();
    _report('folder stamps ${[for (final s in stamps) '${s.name}=${s.cc}/${s.city}/${s.ids.length}'].join(', ')}');
    expect(jp.map((s) => s.name).toSet(), containsAll(['일본여행', '2023 오사카']), reason: '직접 만든 폴더로 일본 스탬프');

    // 3) 이름만 바꾸기 화면
    const pattern = FolderPattern([FolderPart.date, FolderPart.country, FolderPart.city]);
    await t.pumpWidget(MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: const RenameFoldersPage(pattern: pattern, lang: 'ko'),
    ));
    final btn = find.byType(PinButton);
    await _wait(t, () => btn.evaluate().isNotEmpty && t.widget<PinButton>(btn).onPressed != null,
        timeout: const Duration(minutes: 2), what: '이름 바꾸기 버튼');
    _report('button: ${t.widget<PinButton>(btn).label}');
    await t.tap(btn);
    await t.pump();
    // 다 바뀌면 목록을 다시 읽는다. 옛 경로에 사진이 남지 않을 때까지 기다린다.
    final ids = [...japan, ...osaka].map((a) => a.id).toList();
    final end = DateTime.now().add(const Duration(minutes: 2));
    var rels = <String>[];
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await t.pump();
      rels = [for (final id in ids) await _relOf(id)];
      if (rels.every((r) => !r.contains('일본여행') && !r.contains('2023 오사카'))) break;
      if (DateTime.now().isAfter(end)) break;
    }
    for (var i = 0; i < ids.length; i++) {
      _report('after ${i < 2 ? '일본여행' : '2023 오사카'} -> ${rels[i]}');
    }
    final jpLabel = visitLabel(japan.first.createDateTime, japan.last.createDateTime);
    final osLabel = visitLabel(osaka.first.createDateTime, osaka.last.createDateTime);
    for (final r in rels.sublist(0, 2)) {
      expect(r, startsWith('Pictures/${jpLabel}_'), reason: '일본여행 → 날짜는 사진 찍은 날');
      expect(r, contains('일본'));
      expect(r, isNot(contains('여행')), reason: '여행이라는 말은 빠짐');
    }
    for (final r in rels.sublist(2)) {
      expect(r, startsWith('Pictures/${osLabel}_'), reason: '2023 오사카 → 년도만 있던 이름은 사진 날짜로');
      expect(r, contains('일본'));
      expect(r, isNot(contains('2023 ')));
    }
    expect(t.takeException(), isNull);
    _report('ok');
  });
}
