import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n/gen/app_localizations.dart';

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
  const AlbumPickerPage({super.key, required this.initial});
  final AlbumChoice initial;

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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final paths = await PhotoManager.getAssetPathList(type: RequestType.image);
    final out = <_Album>[];
    for (final p in paths) {
      final n = await p.assetCountAsync;
      if (n == 0) continue;
      out.add(_Album(p, n, p.isAll));
    }
    // "모든 사진"을 맨 앞에, 나머지는 사진이 많은 순.
    out.sort((a, b) {
      if (a.isAll != b.isAll) return a.isAll ? -1 : 1;
      return b.count.compareTo(a.count);
    });
    if (mounted) setState(() => _albums = out);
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
    return Scaffold(
      appBar: AppBar(
        title: Text(l.albumsTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, AlbumChoice(Map.of(_picked))),
            child: Text(_picked.isEmpty ? l.albumsDoneAll : l.albumsDone(_picked.length)),
          ),
        ],
      ),
      body: albums == null
          ? const Center(child: CircularProgressIndicator())
          : GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: wide ? 4 : 2,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 0.78,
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
                  onTap: () => _toggle(a),
                );
              },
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
  });

  final Future<Uint8List?> cover;
  final String name;
  final String count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Stack(fit: StackFit.expand, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: FutureBuilder<Uint8List?>(
                future: cover,
                builder: (c, s) => s.data == null
                    ? ColoredBox(color: scheme.surfaceContainerHighest)
                    : Image.memory(s.data!, fit: BoxFit.cover),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected ? scheme.primary : Colors.black26,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: selected ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(count, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
      ]),
    );
  }
}
