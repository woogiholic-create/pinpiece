// 앱 시작 속도 재기(에뮬레이터). 정리된 폴더에 위치 있는 사진을 많이 넣고, 켤 때 화면이 뜰 때까지 걸리는 시간을
// 고치기 전(사진마다 위치를 다시 읽음)과 고친 뒤(지난번 결과를 바로 보여 주고 바뀐 사진만 다시 읽음)로 잰다.
// 실행: run_e2e.sh 다섯 번째 인자가 1 인 환경에서만.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:spike/main.dart';

import 'e2e_jpeg.dart';

void _report(String s) => print('E2E| perf $s'); // ignore: avoid_print

Future<void> _wait(WidgetTester t, bool Function() ok, {Duration timeout = const Duration(minutes: 10)}) async {
  final end = DateTime.now().add(timeout);
  while (!ok()) {
    if (DateTime.now().isAfter(end)) fail('시간 초과');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await t.pump();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('앱 시작 속도', (t) async {
    await t.pumpWidget(const SpikeApp());
    await _wait(t, () => ScanPage.testApi != null, timeout: const Duration(seconds: 30));
    final api = ScanPage.testApi!;
    await _wait(t, () => !api.busy);

    // 정리된 여행 폴더 4개에 위치 있는 사진 600장(도시 주변 몇 km 안에 흩어짐).
    const per = 150;
    final cities = {'Tokyo': (35.68, 139.76), 'Paris': (48.85, 2.35), 'Rome': (41.90, 12.49), 'Bangkok': (13.75, 100.50)};
    final rnd = Random(7);
    final base = DateTime.now().subtract(const Duration(days: 200));
    var k = 0;
    final sw0 = Stopwatch()..start();
    for (final e in cities.entries) {
      final rel = 'Pictures/${api.appFolder}/perf_${e.key}';
      for (var i = 0; i < per; i++) {
        final when = base.add(Duration(days: k ~/ per * 20, minutes: i * 7));
        final lat = e.value.$1 + (rnd.nextDouble() - 0.5) * 0.15;
        final lon = e.value.$2 + (rnd.nextDouble() - 0.5) * 0.15;
        await PhotoManager.editor.saveImage(e2eGpsJpeg(when, lat, lon),
            filename: 'perf_${e.key}_$i.jpg', relativePath: rel, creationDate: when);
        k++;
      }
      await api.rememberFolder('$rel/');
    }
    _report('saved $k photos in ${sw0.elapsedMilliseconds}ms');

    Future<int> fullRead() async {
      final sw = Stopwatch()..start();
      await api.refreshPhotos();
      await _wait(t, () => !api.busy);
      return sw.elapsedMilliseconds;
    }

    // 고치기 전: 켤 때마다 사진마다 위치를 다시 읽고 도시를 찾았다(그동안 '불러오는 중').
    api.scanCacheEnabled = false;
    await api.clearScanCache();
    await fullRead(); // 첫 읽기(사진 목록 준비)는 빼고 한 번 더 잰다
    final before = await fullRead();
    final read = api.idsByName.length;

    // 고친 뒤 첫 실행(아직 지난번 결과가 없을 때): 사진은 다 읽지만 가까운 자리는 도시를 한 번만 찾는다.
    api.scanCacheEnabled = true;
    await api.clearScanCache();
    final first = await fullRead();
    await Future<void>.delayed(const Duration(seconds: 2)); // 저장이 끝나도록

    // 고친 뒤 두 번째 실행부터: 지난번 결과로 화면을 바로 채우고, 바뀐 사진만 뒤에서 다시 읽는다.
    final shown = await api.showSnapshotMs();
    await t.pump();
    final shownCount = api.idsByName.length;
    final check = await fullRead();
    _report('photos $read: before ${before}ms (every launch, screen waits) | '
        'after: first launch ${first}ms, next launches screen ${shown}ms ($shownCount photos) + background check ${check}ms');
    // 정리 화면을 띄운 채로 600장을 다시 읽는다(200장씩 나눠 읽는 사이에 화면이 그려진다, 빌드 186 오류).
    await api.setMode(UiMode.organize);
    api.scanCacheEnabled = false;
    await api.clearScanCache();
    // 다 읽을 때까지 기다리지 않고 읽는 동안 화면을 계속 그린다(폰에서처럼).
    final swo = Stopwatch()..start();
    final reading = api.refreshPhotos();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    while (api.busy) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await t.pump();
    }
    await reading;
    final org = swo.elapsedMilliseconds;
    final err = t.takeException();
    _report('organize screen full read ${org}ms, ui error ${err ?? 'none'}');
    expect(err, isNull, reason: '정리 화면에서 읽는 동안 오류');
    expect(shown, greaterThanOrEqualTo(0), reason: '지난번 결과로 화면을 채우지 못함');
    expect(shownCount, read, reason: '지난번 결과의 사진 수가 다름');
  });
}
