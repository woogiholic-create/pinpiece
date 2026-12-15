import 'dart:convert';

import 'package:flutter/material.dart';

import '../l10n/gen/app_localizations.dart';
import '../store/app_store.dart';
import 'folder_rules.dart';

/// 긴 나라·도시 이름을 폴더 이름으로 쓰기 좋게 줄인다. 줄일지는 사용자가 고른다(처음 한 번).
/// 고른 값은 'short_names' 설정에 원래 이름 → 쓸 이름으로 저장한다(그대로 쓰기로 했으면 같은 이름).

const shortNamesKey = 'short_names';

/// 폴더 이름으로 쓰기에 길다고 보는 너비(한글·한자는 두 칸으로 센다).
const longNameWidth = 12;

/// 화면에서 차지하는 너비. 한글·한자·가나는 두 칸, 나머지는 한 칸.
int nameWidth(String s) {
  var w = 0;
  for (final r in s.runes) {
    final wide = (r >= 0x1100 && r <= 0x11FF) ||
        (r >= 0x2E80 && r <= 0xA4CF) ||
        (r >= 0xAC00 && r <= 0xD7A3) ||
        (r >= 0xF900 && r <= 0xFAFF) ||
        (r >= 0xFF00 && r <= 0xFF60);
    w += wide ? 2 : 1;
  }
  return w;
}

bool isLongName(String s) => nameWidth(s.trim()) > longNameWidth;

/// 널리 쓰는 줄임말. 소문자 영어 이름이나 한국어 이름 → 줄인 이름.
const Map<String, String> _known = {
  'united states of america': 'USA',
  'united state of america': 'USA',
  'united states': 'USA',
  'united kingdom': 'UK',
  'united kingdom of great britain and northern ireland': 'UK',
  'united arab emirates': 'UAE',
  'bosnia and herzegovina': 'Bosnia',
  'democratic republic of the congo': 'DR Congo',
  'republic of the congo': 'Congo',
  'central african republic': 'CAR',
  'papua new guinea': 'PNG',
  'czech republic': 'Czechia',
  'dominican republic': 'Dominican Rep.',
  'trinidad and tobago': 'Trinidad',
  'antigua and barbuda': 'Antigua',
  'saint kitts and nevis': 'St Kitts',
  'saint vincent and the grenadines': 'St Vincent',
  'sao tome and principe': 'Sao Tome',
  'south georgia and the south sandwich islands': 'South Georgia',
  'british virgin islands': 'BVI',
  'u.s. virgin islands': 'USVI',
  'ho chi minh city': 'HCMC',
  '미합중국': '미국',
  '아메리카 합중국': '미국',
  '그레이트브리튼 북아일랜드 연합왕국': '영국',
  '보스니아 헤르체고비나': '보스니아',
  '중앙아프리카 공화국': '중앙아프리카',
  '콩고 민주 공화국': '민주콩고',
  '콩고 공화국': '콩고',
  '도미니카 공화국': '도미니카',
  '남아프리카 공화국': '남아공',
  '오스트레일리아': '호주',
  '사우디아라비아': '사우디',
  '아랍에미리트 연합국': 'UAE',
  '세인트빈센트 그레나딘': '세인트빈센트',
  '트리니다드 토바고': '트리니다드',
  '앤티가 바부다': '앤티가',
  '호찌민 시': '호찌민',
};

const _small = {'of', 'the', 'and', 'de', 'da', 'do', 'del', 'la', 'le', 'di', 'du', 'des', 'y', 'et'};

/// 줄인 이름 후보(좋은 순, 원래 이름은 빼고 최대 3개). 줄일 만한 게 없으면 빈 목록.
List<String> suggestShort(String name) {
  final t = name.trim();
  if (!isLongName(t)) return const [];
  final out = <String>[];
  void add(String s) {
    final v = s.trim();
    if (v.isNotEmpty && v != t && !out.contains(v)) out.add(v);
  }

  final known = _known[t.toLowerCase()];
  if (known != null) add(known);
  // 한국어: '…공화국' 떼기
  final noRep = t.replaceAll(RegExp(r'\s*(민주\s*)?공화국$'), '');
  if (noRep != t) add(noRep);
  final words = t.split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toList();
  final latin = RegExp(r'^[A-Za-z][A-Za-z.\-]*$');
  if (words.length >= 2 && words.every(latin.hasMatch)) {
    // 머리글자(United Arab Emirates → UAE). 'of', 'the' 같은 작은 낱말은 뺀다.
    final big = words.where((w) => !_small.contains(w.toLowerCase())).toList();
    if (big.length >= 2 && big.length <= 5) add(big.map((w) => w[0].toUpperCase()).join());
  }
  if (known == null && words.length >= 3) {
    // 앞 낱말만(너비 안에 들 때까지): Rio de Janeiro → Rio
    var s = '';
    for (final w in words.take(words.length - 1)) {
      final next = s.isEmpty ? w : '$s $w';
      if (nameWidth(next) > longNameWidth) break;
      s = next;
    }
    // 끝에 남은 작은 낱말은 뗀다('Rio de' → 'Rio').
    final keep = s.split(' ');
    while (keep.isNotEmpty && _small.contains(keep.last.toLowerCase())) {
      keep.removeLast();
    }
    s = keep.join(' ');
    if (s.isNotEmpty) add(s);
  }
  return out.take(3).toList();
}

/// 저장해 둔 고른 이름을 읽어 폴더 이름 만들기에 쓴다.
Future<void> loadShortNames(AppStore? store) async {
  final raw = await store?.setting(shortNamesKey);
  folderShortNames.clear();
  if (raw == null || raw.isEmpty) return;
  try {
    folderShortNames.addAll((jsonDecode(raw) as Map).cast<String, String>());
  } catch (_) {}
}

Future<void> _save(AppStore? store) => store?.setSetting(shortNamesKey, jsonEncode(folderShortNames)) ?? Future.value();

/// 고른 이름을 모두 지운다(다음 정리 때 다시 묻는다).
Future<void> resetShortNames(AppStore? store) async {
  folderShortNames.clear();
  await _save(store);
}

/// 아직 정하지 않은 긴 이름마다 줄일지 묻는다. 무엇이든 바뀌었으면 true.
Future<bool> askShortNames(BuildContext context, AppStore? store, Iterable<String> names) async {
  var changed = false;
  final seen = <String>{};
  for (final raw in names) {
    final name = raw.trim();
    if (name.isEmpty || !seen.add(name) || folderShortNames.containsKey(name)) continue;
    final options = suggestShort(name);
    if (options.isEmpty) continue;
    if (!context.mounted) break;
    final pick = await showShortNameDialog(context, name, options);
    if (pick == null) continue; // 닫으면 이번엔 그대로 쓰고 다음에 다시 묻는다
    folderShortNames[name] = pick;
    changed = true;
    await _save(store);
  }
  return changed;
}

/// 긴 이름 하나를 어떻게 쓸지 고르는 창. 고른 이름(그대로 쓰기면 원래 이름), 닫으면 null.
Future<String?> showShortNameDialog(BuildContext context, String name, List<String> options) async {
  final l = AppLocalizations.of(context);
  final r = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      key: const ValueKey('short-name-dialog'),
      title: Text(l.shortNameTitle),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Text(l.shortNameBody(name), style: const TextStyle(height: 1.45)),
        ),
        for (final o in options)
          SimpleDialogOption(
            key: ValueKey('short-name-$o'),
            onPressed: () => Navigator.pop(c, o),
            child: Row(children: [
              const Icon(Icons.short_text_rounded, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(l.shortNameUse(o), style: const TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
        SimpleDialogOption(
          key: const ValueKey('short-name-keep'),
          onPressed: () => Navigator.pop(c, name),
          child: Row(children: [
            const Icon(Icons.text_fields_rounded, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(l.shortNameKeep)),
          ]),
        ),
        SimpleDialogOption(
          key: const ValueKey('short-name-type'),
          onPressed: () => Navigator.pop(c, '\u0000type'),
          child: Row(children: [
            const Icon(Icons.edit_outlined, size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(l.shortNameType)),
          ]),
        ),
      ],
    ),
  );
  if (r != '\u0000type') return r;
  if (!context.mounted) return null;
  final ctrl = TextEditingController(text: options.first);
  final typed = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(l.shortNameType),
      content: TextField(controller: ctrl, autofocus: true, decoration: InputDecoration(helperText: name)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(l.cancel)),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: Text(l.renameResultOk)),
      ],
    ),
  );
  final v = sanitize(typed ?? '');
  return v.isEmpty ? null : v;
}
