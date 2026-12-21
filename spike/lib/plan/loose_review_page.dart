import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../clues/batches.dart';
import '../clues/suggest.dart';
import '../l10n/gen/app_localizations.dart';
import '../ui/palette.dart';
import '../view/asset_thumb.dart';

/// 위치 없는 사진을 어떻게 확인할지(설정).
enum LooseConfirm { batch, each }

/// 넣을 수 있는 곳 하나: 만들 폴더(경로 조각)와 화면에 보여 줄 이름.
class LooseOption {
  const LooseOption(
      {required this.segments,
      required this.flag,
      required this.start,
      this.pinned = false,
      this.targetRel,
      this.sameFolder = false});
  final List<String> segments;
  final String flag;

  /// 정리 검토 화면에서 폴더를 늘어놓는 순서에 쓰는 날짜(여행 시작일).
  final DateTime start;

  /// 지도에 핀을 찍어 고른 곳인가.
  final bool pinned;

  /// 이미 있는 내 폴더(예: 'DCIM/나트랑/')에 넣을 때. 이때는 앱 폴더 아래에 새로 만들지 않는다.
  final String? targetRel;

  /// 어느 여행인지 모를 때: 같은 앨범(또는 함께 고른 사진)의 다른 사진이 들어가는 폴더.
  final bool sameFolder;

  String get label => targetRel != null ? targetRel!.replaceAll(RegExp(r'/+$'), '') : segments.join('/');
}

/// 확인 화면의 한 줄: 함께 받거나 연달아 찍은 위치 없는 사진 묶음.
class LooseEntry {
  LooseEntry({
    required this.ids,
    required this.assets,
    required this.start,
    required this.end,
    required this.reason,
    required this.options,
    this.detail,
    this.usedName = false,
    this.received = false,
    bool outside = false,
  })  // 처음부터 켤지는 looseOnByDefault 가 정한다(받은 사진이 여행 앞뒤 날이나 여행 시각 밖이면 꺼 둔다).
      : on = looseOnByDefault(reason, detail, received: received, hasOptions: options.isNotEmpty, outside: outside),
        choice = reason == BatchReason.none || reason == BatchReason.between ? -1 : 0;

  final List<String> ids;
  final List<AssetEntity> assets;
  final DateTime start;
  final DateTime end;
  final BatchReason reason;
  final SuggestReason? detail;
  final bool usedName;
  final bool received;

  /// 고를 수 있는 곳. 지도에서 고르면 맨 앞에 더해진다.
  final List<LooseOption> options;

  /// 고른 곳(options 번호, 아직 없으면 -1)과 넣을지 여부. 확실하지 않은 묶음은 처음에 빼 둔다.
  int choice;
  bool on;

  LooseOption? get picked => choice < 0 || choice >= options.length ? null : options[choice];
  int get count => ids.length;
}

/// GPS 없는 사진을 묶음마다 여행에 맞춘 결과를 확인하는 화면.
/// [mode] 가 batch 면 한 번에 보고 고치고, each 면 묶음 하나씩 묻는다.
/// [pickOnMap] 은 지도에서 장소를 골라 넣을 곳을 만든다(취소하면 null).
/// 돌려주는 값: 넣기로 한 묶음(취소하면 null).
class LooseReviewPage extends StatefulWidget {
  const LooseReviewPage(
      {super.key, required this.entries, required this.mode, required this.pickOnMap, this.pickMyFolder});
  final List<LooseEntry> entries;
  final LooseConfirm mode;
  final Future<LooseOption?> Function(LooseEntry entry) pickOnMap;

  /// 이미 있는 내 폴더에서 고르기(안드로이드만, 취소하면 null).
  final Future<LooseOption?> Function(LooseEntry entry)? pickMyFolder;

  @override
  State<LooseReviewPage> createState() => _LooseReviewPageState();
}

class _LooseReviewPageState extends State<LooseReviewPage> {
  late final List<LooseEntry> _e = widget.entries;
  // 어느 여행인지 모르는 묶음(장소를 골라도 자리를 옮기지 않도록 처음에 정해 둔다).
  late final Set<LooseEntry> _unknown = {for (final x in widget.entries) if (x.reason == BatchReason.none || x.reason == BatchReason.between) x};
  // 날짜로 추정해 처음부터 넣기로 한 묶음(접어서 보여 준다). 체크를 바꿔도 자리를 옮기지 않도록 처음에 정해 둔다.
  late final Set<LooseEntry> _estimated = {
    for (final x in widget.entries)
      if (!_unknown.contains(x) && x.on && x.picked != null) x
  };
  int _i = 0; // 하나씩 볼 때 지금 묶음

  int get _onCount => _e.where((x) => x.on && x.picked != null).fold(0, (n, x) => n + x.count);
  int get _photoCount => _e.fold(0, (n, x) => n + x.count);

  void _finish() => Navigator.pop(context, _e.where((x) => x.on && x.picked != null).toList());

  String _two(int n) => n.toString().padLeft(2, '0');
  String _day(DateTime d) => '${d.year}.${_two(d.month)}.${_two(d.day)}';
  String _time(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  String _when(LooseEntry x) {
    final a = '${_day(x.start)} ${_time(x.start)}';
    if (x.end.difference(x.start).inMinutes < 1) return a;
    final sameDay = x.start.year == x.end.year && x.start.month == x.end.month && x.start.day == x.end.day;
    return sameDay ? '$a~${_time(x.end)}' : '$a~${_day(x.end)}';
  }

  String _reason(LooseEntry x, AppLocalizations l) {
    if (x.picked?.targetRel != null) return l.looseMyFolderTitle;
    if (x.picked?.pinned ?? false) return l.loosePinned;
    if (x.picked?.sameFolder ?? false) return [l.looseSameFolderWhy, if (x.received) l.looseReceived].join(' · ');
    return [
      switch (x.reason) {
        BatchReason.matched => '${l.looseEstimated} · ${switch (x.detail) {
            SuggestReason.nearbyInTime => l.looseNear,
            SuggestReason.edgeOfVisit => l.looseEdge,
            _ => l.looseInside,
          }}',
        BatchReason.receivedAfter => l.looseAfterTrip,
        BatchReason.none => l.looseUnknown,
        BatchReason.between => l.looseBetween,
      },
      if (x.received) l.looseReceived,
      if (x.usedName && x.reason == BatchReason.matched) l.looseByName,
    ].join(' · ');
  }

  /// 지도에서 고르기. 고르면 그곳을 맨 앞에 두고 넣기로 바꾼다.
  Future<bool> _pin(LooseEntry x) => _use(x, widget.pickOnMap);

  /// 지도나 내 폴더에서 고른 곳을 맨 앞에 두고 넣기로 바꾼다.
  Future<bool> _use(LooseEntry x, Future<LooseOption?> Function(LooseEntry) pick) async {
    final o = await pick(x);
    if (o == null || !mounted) return false;
    setState(() {
      x.options.removeWhere((y) => y.pinned || y.label == o.label);
      x.options.insert(0, o);
      x.choice = 0;
      x.on = true;
    });
    return true;
  }

  /// 다른 폴더 고르기. 고르면 true(넣기로 바뀜), '넣지 않기'면 false, 닫으면 null.
  Future<bool?> _change(LooseEntry x, AppLocalizations l) async {
    final r = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(l.looseChangeTitle, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
          ),
          ListTile(
            leading: Icon(Icons.add_location_alt_rounded, color: Pin.accentDeep),
            title: Text(l.loosePickOnMap, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(l.loosePickOnMapHint, style: const TextStyle(fontSize: 12)),
            onTap: () => Navigator.pop(c, 'map'),
          ),
          if (widget.pickMyFolder != null)
            ListTile(
              leading: Icon(Icons.folder_open_rounded, color: Pin.accentDeep),
              title: Text(l.looseMyFolder, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(l.looseMyFolderHint, style: const TextStyle(fontSize: 12)),
              onTap: () => Navigator.pop(c, 'mine'),
            ),
          for (var k = 0; k < x.options.length; k++)
            ListTile(
              leading: Text(x.options[k].flag, style: const TextStyle(fontSize: 22)),
              title: Text(x.options[k].label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              trailing: x.on && k == x.choice ? Icon(Icons.check_rounded, color: Pin.accentDeep) : null,
              onTap: () => Navigator.pop(c, k),
            ),
          ListTile(
            leading: Icon(Icons.block_rounded, color: Pin.sub),
            title: Text(l.looseDontAdd),
            onTap: () => Navigator.pop(c, false),
          ),
        ]),
      ),
    );
    if (r == 'map') return await _pin(x) ? true : null;
    if (r == 'mine') return await _use(x, widget.pickMyFolder!) ? true : null;
    if (r is int) {
      setState(() {
        x.choice = r;
        x.on = true;
      });
      return true;
    }
    if (r == false) {
      setState(() => x.on = false);
      return false;
    }
    return null;
  }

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
        decoration: BoxDecoration(color: Pin.paper, border: Border(top: BorderSide(color: Pin.line))),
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
                  child: Text(l.looseSkipAll, style: TextStyle(color: Pin.sub)),
                ),
            ]),
          ),
        ),
      );

  /// 묶음 사진 몇 장을 나란히(넘치면 +N).
  Widget _strip(LooseEntry x, {double size = 56, int max = 4}) => LayoutBuilder(builder: (context, c) {
        // 좁은 폰(320dp)에서도 넘치지 않게, 들어가는 만큼만 보여 주고 나머지는 +N 으로.
        final fit = c.maxWidth.isFinite ? ((c.maxWidth + 4) / (size + 4)).floor().clamp(1, max) : max;
        return _stripRow(x, size: size, max: fit);
      });

  Widget _stripRow(LooseEntry x, {required double size, required int max}) {
    final shown = x.assets.take(max).toList();
    final more = x.count - shown.length;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var k = 0; k < shown.length; k++)
        Padding(
          padding: EdgeInsets.only(right: k == shown.length - 1 ? 0 : 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: SizedBox(
              width: size,
              height: size,
              child: Stack(fit: StackFit.expand, children: [
                AssetThumb(shown[k], quality: 240),
                if (more > 0 && k == shown.length - 1)
                  ColoredBox(
                    color: const Color(0x88000000),
                    child: Center(
                      child: Text('+$more',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                  ),
              ]),
            ),
          ),
        ),
    ]);
  }

  Widget _placeChip(LooseEntry x, AppLocalizations l) {
    final p = x.picked;
    final active = x.on && p != null;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _change(x, l),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: active ? Pin.accentSoft : Pin.cardHi, borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (p == null) ...[
            Icon(Icons.add_location_alt_rounded, size: 15, color: Pin.accentDeep),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(p == null ? l.loosePickPlace : '${p.flag} ${p.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: active || p == null ? Pin.accentDeep : Pin.sub,
                )),
          ),
          const SizedBox(width: 2),
          Icon(Icons.expand_more_rounded, size: 16, color: Pin.sub),
        ]),
      ),
    );
  }

  Widget _card(LooseEntry x, AppLocalizations l) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          decoration: Pin.glass(radius: 16),
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${_when(x)} · ${l.loosePhotosN(x.count)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 6),
                _strip(x),
                const SizedBox(height: 8),
                _placeChip(x, l),
                const SizedBox(height: 3),
                Text(_reason(x, l), style: TextStyle(color: Pin.sub, fontSize: 11.5)),
              ]),
            ),
            Checkbox(
              value: x.on && x.picked != null,
              onChanged: (v) async {
                if (x.picked == null) {
                  await _change(x, l);
                } else {
                  setState(() => x.on = v ?? false);
                }
              },
            ),
          ]),
        ),
      );

  // 한 번에 확인: 직접 골라야 할 묶음만 펼쳐 두고, 날짜로 추정해 넣은 묶음은 접어 둔다.
  Widget _batch(AppLocalizations l) {
    final estimated = _e.where(_estimated.contains).toList();
    final check = _e.where((x) => !_estimated.contains(x)).toList(); // 꺼 둔 묶음 + 어느 여행인지 모르는 묶음
    int photos(List<LooseEntry> xs) => xs.fold(0, (n, x) => n + x.count);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        DashedCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.looseHeadBatches(_photoCount, _e.length),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.4)),
            const SizedBox(height: 6),
            Text(l.looseHintBatches, style: TextStyle(color: Pin.sub, fontSize: 13, height: 1.5)),
          ]),
        ),
        const SizedBox(height: 10),
        if (check.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(l.looseCheckHead(photos(check), check.length),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          for (final x in check) _card(x, l),
        ],
        if (estimated.isNotEmpty)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('loose-estimated'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 4),
              childrenPadding: EdgeInsets.zero,
              initiallyExpanded: check.isEmpty && estimated.length <= 2,
              title: Text(l.looseEstimatedHead(photos(estimated), estimated.length),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              subtitle: Text(l.looseEstimatedHint, style: TextStyle(color: Pin.sub, fontSize: 12)),
              children: [
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  TextButton(
                    onPressed: () => setState(() {
                      for (final x in estimated) {
                        x.on = x.picked != null;
                      }
                    }),
                    child: Text(l.looseSelectAll),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      for (final x in estimated) {
                        x.on = false;
                      }
                    }),
                    child: Text(l.looseSelectNone),
                  ),
                ]),
                for (final x in estimated) _card(x, l),
              ],
            ),
          ),
      ],
    );
  }

  // 묶음마다 확인: 하나씩 크게 보고 넣기 / 다른 폴더 / 건너뛰기.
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
    final shown = x.assets.take(9).toList();
    final p = x.picked;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(l.loosePos(_i + 1, _e.length), style: TextStyle(color: Pin.sub, fontSize: 13))),
            if (rest > 1)
              TextButton(
                onPressed: () {
                  for (final y in _e.skip(_i)) {
                    if (y.picked != null && y.reason == BatchReason.matched) y.on = true;
                  }
                  _finish();
                },
                child: Text(l.looseAddRestMatched),
              ),
          ]),
          const SizedBox(height: 4),
          Expanded(
            child: StampBox(
              padding: const EdgeInsets.all(12),
              child: shown.length == 1
                  ? ClipRRect(borderRadius: BorderRadius.circular(8), child: AssetThumb(shown.first, quality: 900))
                  : GridView.count(
                      crossAxisCount: 3,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                      children: [
                        for (final a in shown)
                          ClipRRect(borderRadius: BorderRadius.circular(6), child: AssetThumb(a, quality: 300)),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Text('${_when(x)} · ${l.loosePhotosN(x.count)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 2),
          Text(_reason(x, l), style: TextStyle(color: Pin.sub, fontSize: 12.5)),
          const SizedBox(height: 10),
          Text(p == null ? l.looseAskWhere : l.looseAskBatch, style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 6),
          if (p != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: Pin.glass(radius: 14),
              child: Text('${p.flag} ${p.label}',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Pin.accentDeep)),
            ),
          const SizedBox(height: 12),
          // 어느 여행인지 모르면 지도에서 고르지 않고 같은 폴더에 넣는다(같은 폴더를 모르면 다른 폴더·건너뛰기만).
          if (p != null) ...[
            PinButton(
              key: const Key('loose-add'),
              icon: p.sameFolder ? Icons.folder_rounded : Icons.check_rounded,
              label: p.sameFolder ? l.looseSameFolder : l.looseAdd,
              onPressed: () {
                x.on = true;
                next();
              },
            ),
            const SizedBox(height: 10),
          ],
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
