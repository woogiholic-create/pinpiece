import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n/gen/app_localizations.dart';
import '../store/app_store.dart';
import '../storage/media_access.dart';
import '../storage/media_filter.dart';

/// 고른 앨범. 비어 있으면 "모든 사진".
class AlbumChoice {
  const AlbumChoice(this.names);

  /// 앨범 id → 이름
  final Map<String, String> names;

  bool get isAll => names.isEmpty;
}

/// 갤러리 앱처럼 앨범(폴더)을 표지 사진·사진 수와 함께 보여 주고 고르게 한다.
/// 사진 하나하나를 다 보여 주지 않고 앨범 단위로만 고른다. 여러 개 고를 수 있다.
class AlbumPickerPage extends StatefulWidget {
  const AlbumPickerPage(
      {super.key, required this.initial, this.store, this.forRename = false, this.title, this.organized = const {}});
  final AlbumChoice initial;

  /// 이미 정리한 앨범(앨범 id). 테마 색 테두리와 '정리됨' 표시를 단다(고른 표시와는 따로).
  final Set<String> organized;

  /// 화면 제목(없으면 '앨범'). "모든 사진"은 고를 수 없고 하나 이상 골라야 끝낼 수 있다
  /// (앱은 갤러리 전체를 읽지 않고 고른 폴더만 읽는다).
  final String? title;

  /// 이름 바꿀 폴더 고르기(정리 3단계): "모든 사진"은 빼고, 하나 이상 골라야 끝낼 수 있다.
  final bool forRename;

  /// 표지 크기(열 수)를 기억하는 데 쓴다.
  final AppStore? store;

  @override
  State<AlbumPickerPage> createState() => _AlbumPickerPageState();
}

class _Album {
  _Album(this.path, this.count, this.isAll);
  final AssetPathEntity path;
  final int count;
  final bool isAll;
}

class _AlbumPickerPageState extends State<AlbumPickerPage> {
  List<_Album>? _albums;
  late final Map<String, String> _picked = {...widget.initial.names};
  final _covers = <String, Future<Uint8List?>>{}; // 고를 때마다 표지를 다시 읽지 않도록

  Future<Uint8List?> _cover(AssetPathEntity p) => _covers[p.id] ??= () async {
        final first = await p.getAssetListRange(start: 0, end: 1);
        if (first.isEmpty) return null;
        return first.first.thumbnailDataWithSize(const ThumbnailSize(400, 400));
      }();

  int? _cols; // 한 줄에 놓는 앨범 수. 작을수록 표지가 크다.
  final _pointers = <int, Offset>{};
  double? _pinchStart;

  @override
  void initState() {
    super.initState();
    _load();
    widget.store?.setting('album_cols').then((v) {
      final n = int.tryParse(v ?? '');
      if (n != null && mounted) setState(() => _cols = n.clamp(2, 6));
    });
  }

  void _setCols(int n) {
    final c = n.clamp(2, 6);
    if (c == _cols) return;
    setState(() => _cols = c);
    widget.store?.setSetting('album_cols', '$c');
  }

  // 두 손가락으로 벌리면 크게, 오므리면 작게(갤러리 앱처럼). 스크롤은 그대로 둔다.
  double? _spread() {
    if (_pointers.length < 2) return null;
    final ps = _pointers.values.take(2).toList();
    return (ps[0] - ps[1]).distance;
  }

  void _onMove(int cols) {
    final d = _spread();
    final s0 = _pinchStart;
    if (d == null || s0 == null || s0 < 1) return;
    if (d / s0 > 1.3) {
      _setCols(cols - 1);
      _pinchStart = d;
    } else if (d / s0 < 0.77) {
      _setCols(cols + 1);
      _pinchStart = d;
    }
  }

  Future<void> _load() async {
    // 갤러리 앱과 같은 장 수가 보이도록 동영상도 센다(동영상 권한이 없으면 사진만).
    final paths = await PhotoManager.getAssetPathList(type: await mediaTypeAllowed(), filterOption: allMediaFilter());
    final out = <_Album>[];
    for (final p in paths) {
      final n = await p.assetCountAsync;
      if (n == 0) continue;
      if (p.isAll) continue;
      out.add(_Album(p, n, p.isAll));
    }
    // 사진이 많은 순.
    out.sort((a, b) => b.count.compareTo(a.count));
    if (!mounted) return;
    setState(() {
      _albums = out;
      // 폴더 이름을 바꾸면 앨범 id 가 바뀌어 예전 앨범은 목록에서 사라진다.
      // 지금 없는 앨범은 고른 목록에서 빼고, 남은 앨범은 지금 이름으로 맞춘다.
      final live = {for (final a in out) if (!a.isAll) a.path.id: a.path.name};
      _picked.removeWhere((id, _) => !live.containsKey(id));
      for (final id in _picked.keys.toList()) {
        _picked[id] = live[id]!;
      }
    });
  }

  void _toggle(_Album a) {
    setState(() {
      if (a.isAll) {
        _picked.clear();
      } else if (_picked.containsKey(a.path.id)) {
        _picked.remove(a.path.id);
      } else {
        _picked[a.path.id] = a.path.name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final albums = _albums;
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final cols = _cols ?? (wide ? 5 : 3);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? (widget.forRename ? l.renamePickTitle : l.albumsTitle)),
        actions: [
          TextButton(
            onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, AlbumChoice(Map.of(_picked))),
            child: Text(_picked.isEmpty ? l.renamePickNone : l.albumsDone(_picked.length)),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              const Icon(Icons.grid_view, size: 18),
              Expanded(
                child: Slider(
                  value: (8 - cols).toDouble(),
                  min: 2,
                  max: 6,
                  divisions: 4,
                  label: l.albumsSize,
                  onChanged: (v) => _setCols(8 - v.round()),
                ),
              ),
              const Icon(Icons.crop_square, size: 22),
            ]),
          ),
        ),
      ),
      body: albums == null
          ? const Center(child: CircularProgressIndicator())
          : Listener(
              onPointerDown: (e) {
                _pointers[e.pointer] = e.position;
                if (_pointers.length == 2) _pinchStart = _spread();
              },
              onPointerMove: (e) {
                _pointers[e.pointer] = e.position;
                _onMove(cols);
              },
              onPointerUp: (e) => _pointers.remove(e.pointer),
              onPointerCancel: (e) => _pointers.remove(e.pointer),
              child: GridView.builder(
              padding: const EdgeInsets.all(14),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: cols >= 4 ? 10 : 14,
                crossAxisSpacing: cols >= 4 ? 8 : 12,
                childAspectRatio: 0.74,
              ),
              itemCount: albums.length,
              itemBuilder: (c, i) {
                final a = albums[i];
                final on = a.isAll ? _picked.isEmpty : _picked.containsKey(a.path.id);
                return _AlbumTile(
                  cover: _cover(a.path),
                  name: a.isAll ? l.albumsAll : a.path.name,
                  count: l.previewCount(a.count),
                  selected: on,
                  organized: !a.isAll && widget.organized.contains(a.path.id),
                  organizedLabel: l.albumOrganized,
                  onTap: () => _toggle(a),
                  small: cols >= 4,
                );
              },
            ),
            ),
    );
  }
}

class _AlbumTile extends StatelessWidget {
  const _AlbumTile({
    required this.cover,
    required this.name,
    required this.count,
    required this.selected,
    required this.onTap,
    this.small = false,
    this.organized = false,
    this.organizedLabel = '',
  });

  /// 이미 정리한 앨범: 테마 색 테두리 + 왼쪽 아래 '정리됨'. 고르면 따로 체크와 옅은 색이 덮인다.
  final bool organized;
  final String organizedLabel;

  final bool small;

  final Future<Uint8List?> cover;
  final String name;
  final String count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final r = BorderRadius.circular(small ? 12 : 18);
    return Semantics(
      label: [name, if (organized) organizedLabel].join(', '),
      selected: selected,
      button: true,
      child: GestureDetector(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            // 테두리는 '정리한 앨범' 표시로만 쓴다. 고른 앨범은 체크와 옅은 색 덮개로 따로 보인다.
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: r,
                border: Border.all(color: organized ? scheme.primary : Colors.transparent, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: FutureBuilder<Uint8List?>(
                future: cover,
                builder: (c, s) => s.data == null
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image.memory(s.data!, fit: BoxFit.cover),
              ),
            ),
            if (selected)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(borderRadius: r, color: scheme.primary.withValues(alpha: 0.32)),
                ),
              ),
            if (organized)
              Positioned(
                left: small ? 5 : 8,
                bottom: small ? 5 : 8,
                child: Container(
                  key: const ValueKey('album-organized'),
                  padding: EdgeInsets.symmetric(horizontal: small ? 5 : 8, vertical: small ? 2 : 3),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.folder_rounded, size: small ? 10 : 13, color: Colors.white),
                    if (!small) ...[
                      const SizedBox(width: 3),
                      Text(organizedLabel,
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                    ],
                  ]),
                ),
              ),
            Positioned(
              top: small ? 5 : 8,
              right: small ? 5 : 8,
              child: Container(
                width: small ? 20 : 26,
                height: small ? 20 : 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? scheme.primary : Colors.black26,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: selected ? Icon(Icons.check, size: small ? 12 : 16, color: Colors.white) : null,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: small ? 12 : 14)),
        Text(count, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: small ? 10 : 12)),
      ]),
      ),
    );
  }
}
