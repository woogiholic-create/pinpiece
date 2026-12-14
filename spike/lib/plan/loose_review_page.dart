import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../clues/suggest.dart';
import '../l10n/gen/app_localizations.dart';
import '../ui/palette.dart';
import '../view/asset_thumb.dart';

/// 위치 없는 사진을 어떻게 확인할지(설정).
enum LooseConfirm { batch, each }

/// 넣을 수 있는 곳 하나: 여행·도시와 화면에 보여 줄 폴더 이름.
class LooseOption {
  const LooseOption({required this.guess, required this.label, required this.flag});
  final PlaceGuess guess;
  final String label;
  final String flag;
}

/// 확인 화면의 사진 한 장.
class LooseEntry {
  LooseEntry({
    required this.id,
    required this.asset,
    required this.when,
    required this.reason,
    required this.usedName,
    required this.options,
  }) : on = reason != SuggestReason.edgeOfVisit;

  final String id;
  final AssetEntity asset;
  final DateTime when;
  final SuggestReason reason;
  final bool usedName;
  final List<LooseOption> options;

  /// 고른 곳(options 번호)과 넣을지 여부. 여행 앞뒤 날 사진은 처음에 빼 둔다.
  int choice = 0;
  bool on;

  LooseOption get picked => options[choice];
}

/// GPS 없는 사진을 찍은 날짜로 맞춘 결과를 확인하는 화면.
/// [mode] 가 batch 면 한 번에 보고 고치고, each 면 한 장씩 묻는다.
/// 돌려주는 값: 넣기로 한 사진(취소하면 null).
class LooseReviewPage extends StatefulWidget {
  const LooseReviewPage({super.key, required this.entries, required this.mode});
  final List<LooseEntry> entries;
  final LooseConfirm mode;

  @override
  State<LooseReviewPage> createState() => _LooseReviewPageState();
}

class _LooseReviewPageState extends State<LooseReviewPage> {
  late final List<LooseEntry> _e = widget.entries;
  int _i = 0; // 한 장씩 볼 때 지금 사진

  int get _onCount => _e.where((x) => x.on).length;

  void _finish() => Navigator.pop(context, _e.where((x) => x.on).toList());

  String _when(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}.${two(d.month)}.${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  String _reason(LooseEntry x, AppLocalizations l) => [
        switch (x.reason) {
          SuggestReason.nearbyInTime => l.looseNear,
          SuggestReason.insideVisit => l.looseInside,
          SuggestReason.edgeOfVisit => l.looseEdge,
        },
        if (x.usedName) l.looseByName,
      ].join(' · ');

  /// 다른 폴더 고르기. 고르면 true(넣기로 바뀜), '넣지 않기'면 false.
  Future<bool?> _change(LooseEntry x, AppLocalizations l) => showModalBottomSheet<bool>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(l.looseChangeTitle, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            ),
            for (var k = 0; k < x.options.length; k++)
              ListTile(
                leading: Text(x.options[k].flag, style: const TextStyle(fontSize: 22)),
                title: Text(x.options[k].label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                trailing: x.on && k == x.choice ? Icon(Icons.check_rounded, color: Pin.accentDeep) : null,
                onTap: () {
                  setState(() {
                    x.choice = k;
                    x.on = true;
                  });
                  Navigator.pop(c, true);
                },
              ),
            ListTile(
              leading: const Icon(Icons.block_rounded, color: Pin.sub),
              title: Text(l.looseDontAdd),
              onTap: () {
                setState(() => x.on = false);
                Navigator.pop(c, false);
              },
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.looseTitle)),
      body: widget.mode == LooseConfirm.each ? _each(l) : _batch(l),
      bottomNavigationBar: widget.mode == LooseConfirm.each ? null : _bottom(l),
    );
  }

  Widget _bottom(AppLocalizations l) => Container(
        decoration: const BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              PinButton(
                icon: Icons.check_rounded,
                label: _onCount == 0 ? l.looseSkipAll : l.looseApplyN(_onCount),
                onPressed: _finish,
              ),
              if (_onCount > 0)
                TextButton(
                  onPressed: () => Navigator.pop(context, <LooseEntry>[]),
                  child: Text(l.looseSkipAll, style: const TextStyle(color: Pin.sub)),
                ),
            ]),
          ),
        ),
      );

  // 한 번에 확인: 넣을 곳별로 묶어서 보여 준다.
  Widget _batch(AppLocalizations l) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        DashedCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.looseHead(_e.length), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.4)),
            const SizedBox(height: 6),
            Text(l.looseHint, style: const TextStyle(color: Pin.sub, fontSize: 13, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
            onPressed: () => setState(() {
              for (final x in _e) {
                x.on = true;
              }
            }),
            child: Text(l.looseSelectAll),
          ),
          TextButton(
            onPressed: () => setState(() {
              for (final x in _e) {
                x.on = false;
              }
            }),
            child: Text(l.looseSelectNone),
          ),
        ]),
        for (final x in _e)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              decoration: Pin.glass(radius: 16),
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 64, height: 64, child: AssetThumb(x.asset, quality: 300)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_when(x.when), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    const SizedBox(height: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _change(x, l),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: x.on ? Pin.accentSoft : Pin.cardHi,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                            child: Text('${x.picked.flag} ${x.picked.label}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: x.on ? Pin.accentDeep : Pin.sub,
                                )),
                          ),
                          const SizedBox(width: 2),
                          const Icon(Icons.expand_more_rounded, size: 16, color: Pin.sub),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(_reason(x, l), style: const TextStyle(color: Pin.sub, fontSize: 11.5)),
                  ]),
                ),
                Checkbox(value: x.on, onChanged: (v) => setState(() => x.on = v ?? false)),
              ]),
            ),
          ),
      ],
    );
  }

  // 사진마다 확인: 한 장씩 크게 보고 넣기 / 다른 폴더 / 건너뛰기.
  Widget _each(AppLocalizations l) {
    if (_i >= _e.length) return const SizedBox();
    final x = _e[_i];
    void next() {
      if (_i + 1 >= _e.length) {
        _finish();
      } else {
        setState(() => _i++);
      }
    }

    final rest = _e.length - _i;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(l.loosePos(_i + 1, _e.length), style: const TextStyle(color: Pin.sub, fontSize: 13))),
            if (rest > 1)
              TextButton(
                onPressed: () {
                  for (final y in _e.skip(_i)) {
                    y.on = true;
                  }
                  _finish();
                },
                child: Text(l.looseAddRest(rest)),
              ),
          ]),
          const SizedBox(height: 4),
          Expanded(
            child: StampBox(
              padding: const EdgeInsets.all(16),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: AssetThumb(x.asset, quality: 900),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(_when(x.when), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 2),
          Text(_reason(x, l), style: const TextStyle(color: Pin.sub, fontSize: 12.5)),
          const SizedBox(height: 12),
          Text(l.looseAsk, style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: Pin.glass(radius: 14),
            child: Text('${x.picked.flag} ${x.picked.label}',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Pin.accentDeep)),
          ),
          const SizedBox(height: 14),
          PinButton(
            icon: Icons.check_rounded,
            label: l.looseAdd,
            onPressed: () {
              x.on = true;
              next();
            },
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: DashedButton(
                label: l.looseOther,
                icon: Icons.folder_open_rounded,
                onPressed: () async {
                  final r = await _change(x, l);
                  if (r != null) next();
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DashedButton(
                label: l.looseSkip,
                onPressed: () {
                  x.on = false;
                  next();
                },
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
