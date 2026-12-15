import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/gen/app_localizations.dart';
import 'move_chunks.dart';
import 'storage_channel.dart';

/// 시스템 확인 창이 화면에 뜨지도 않고 거절로 돌아온 것으로 보는 시간.
/// 사람이 창을 보고 누르려면 이보다 오래 걸린다.
const fastDeclineMs = 1200;

/// 이보다 작은 묶음은 더 나누지 않는다.
const minConsentChunk = 50;

/// "code=0 ms=85 n=400" 에서 ms 를 읽는다.
int? consentMs(String lastConsent) => int.tryParse(RegExp(r'ms=(\d+)').firstMatch(lastConsent)?.group(1) ?? '');

/// 묶음을 차례로 보내 옮긴다. 확인 창이 뜨지도 않고 바로 거절로 돌아오면(휴대폰이 큰 요청을 막은 경우)
/// 묶음을 반으로 나눠 다시 묻는다. 사용자가 창에서 거절하면 거기서 멈춘다.
/// 돌려주는 값: (옮긴 수, 하나도 못 옮겼으면 null), 작은 묶음까지 창이 안 떴는지.
Future<(int?, bool)> moveWithConsent(
  List<Map<String, List<String>>> chunks,
  Future<int?> Function(Map<String, List<String>> chunk) send, {
  void Function(String)? log,
  Future<String> Function() lastConsent = AndroidStorage.lastConsent,
}) async {
  final queue = [...chunks];
  var moved = 0;
  var any = false;
  while (queue.isNotEmpty) {
    final c = queue.removeAt(0);
    int? r;
    var failed = false;
    try {
      r = await send(c);
    } on PlatformException catch (e) {
      if (e.code != 'consent_failed') rethrow;
      failed = true; // 요청 자체를 만들지 못함(너무 큰 요청 등): 창이 안 뜬 것과 같게 본다
    }
    if (r != null) {
      moved += r;
      any = true;
      continue;
    }
    final lc = await lastConsent();
    final ms = consentMs(lc);
    final size = c.values.fold<int>(0, (s, l) => s + l.length);
    final fast = failed || (ms != null && ms < fastDeclineMs);
    log?.call('consent declined: $lc');
    if (fast && size > minConsentChunk) {
      final pairs = [for (final e in c.entries) for (final id in e.value) (e.key, id)];
      queue.insertAll(0, chunkMoves(pairs, (size + 1) ~/ 2));
      continue;
    }
    return (any ? moved : null, fast);
  }
  return (moved, false);
}

/// 확인 창이 아예 안 떴을 때: 미디어 관리 권한을 켜면 창 없이 옮길 수 있다고 알려 주고 설정을 연다.
Future<void> showNoConsentDialogHelp(BuildContext context) async {
  final l = AppLocalizations.of(context);
  final open = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(l.moveNoDialogTitle),
      content: Text(l.moveNoDialogBody),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(l.moveNoDialogLater)),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(l.moveNoDialogOpen)),
      ],
    ),
  );
  if (open == true) await AndroidStorage.openManageMediaSettings();
}
