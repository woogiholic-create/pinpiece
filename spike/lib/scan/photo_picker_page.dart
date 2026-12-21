import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../l10n/gen/app_localizations.dart';
import '../storage/media_access.dart';
import '../storage/media_filter.dart';

/// 사진·동영상을 한 장씩 골라 그것만 정리한다. 최근 사진부터 갤러리처럼 보여 준다.
/// 고른 사진의 id 목록을 돌려준다(취소하면 null).
class PhotoPickerPage extends StatefulWidget {
  const PhotoPickerPage({super.key, this.initial = const []});
  final List<String> initial;

  @override
  State<PhotoPickerPage> createState() => _PhotoPickerPageState();
}

class _PhotoPickerPageState extends State<PhotoPickerPage> {
  static const _page = 120;
  AssetPathEntity? _all;
  int _count = 0;
  final _assets = <AssetEntity>[];
  final _picked = <String>{};
  final _thumbs = <String, Future<Uint8List?>>{};
  bool _loading = false;
  bool _ready = false;
  int _cols = 4;
  final _pointers = <int, Offset>{};
  double? _pinchStart;

  @override
  void initState() {
    super.initState();
    _picked.addAll(widget.initial);
    _init();
  }

  Future<void> _init() async {
    // 동영상도 사진과 함께 고를 수 있게(동영상 권한이 없으면 사진만).
    final paths = await PhotoManager.getAssetPathList(type: await mediaTypeAllowed(), onlyAll: true, filterOption: allMediaFilter());
    if (paths.isNotEmpty) {
      _all = paths.first;
      _count = await _all!.assetCountAsync;
      await _more();
    }
    if (mounted) setState(() => _ready = true);
  }

  /// 아래로 내리면 다음 묶음을 불러온다(한꺼번에 다 띄우지 않는다).
  Future<void> _more() async {
    final p = _all;
    if (p == null || _loading || _assets.length >= _count) return;
    _loading = true;
    final next = await p.getAssetListPaged(page: _assets.length ~/ _page, size: _page);
    _assets.addAll(next);
    _loading = false;
    if (mounted) setState(() {});
  }

  Future<Uint8List?> _thumb(AssetEntity a) =>
      _thumbs[a.id] ??= a.thumbnailDataWithSize(const ThumbnailSize(240, 240));

  void _setCols(int n) => setState(() => _cols = n.clamp(2, 6));

  double? _spread() {
    if (_pointers.length < 2) return null;
    final ps = _pointers.values.take(2).toList();
    return (ps[0] - ps[1]).distance;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.photosTitle),
        actions: [
          if (_picked.isNotEmpty)
            IconButton(
              tooltip: l.photosClear,
              icon: const Icon(Icons.deselect),
              onPressed: () => setState(_picked.clear),
            ),
          TextButton(
            onPressed: _picked.isEmpty ? null : () => Navigator.pop(context, _picked.toList()),
            child: Text(l.photosDone(_picked.length)),
          ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _more();
                return false;
              },
              child: Listener(
                // 두 손가락으로 벌리면 크게, 오므리면 작게
                onPointerDown: (e) {
                  _pointers[e.pointer] = e.position;
                  if (_pointers.length == 2) _pinchStart = _spread();
                },
                onPointerMove: (e) {
                  _pointers[e.pointer] = e.position;
                  final d = _spread(), s0 = _pinchStart;
                  if (d == null || s0 == null || s0 < 1) return;
                  if (d / s0 > 1.3) {
                    _setCols(_cols - 1);
                    _pinchStart = d;
                  } else if (d / s0 < 0.77) {
                    _setCols(_cols + 1);
                    _pinchStart = d;
                  }
                },
                onPointerUp: (e) => _pointers.remove(e.pointer),
                onPointerCancel: (e) => _pointers.remove(e.pointer),
                child: GridView.builder(
                  padding: const EdgeInsets.all(4),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: _cols,
                    mainAxisSpacing: 3,
                    crossAxisSpacing: 3,
                  ),
                  itemCount: _assets.length,
                  itemBuilder: (c, i) {
                    final a = _assets[i];
                    final on = _picked.contains(a.id);
                    return GestureDetector(
                      onTap: () => setState(() => on ? _picked.remove(a.id) : _picked.add(a.id)),
                      child: Stack(fit: StackFit.expand, children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: FutureBuilder<Uint8List?>(
                            future: _thumb(a),
                            builder: (c, s) => s.data == null
                                ? ColoredBox(color: scheme.surfaceContainerHighest)
                                : Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true),
                          ),
                        ),
                        if (a.type == AssetType.video)
                          const Positioned(
                            left: 6,
                            bottom: 5,
                            child: Icon(Icons.play_circle_fill, size: 20, color: Colors.white,
                                shadows: [Shadow(color: Colors.black54, blurRadius: 4)]),
                          ),
                        if (on)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: scheme.primary, width: 3),
                              color: scheme.primary.withValues(alpha: 0.18),
                            ),
                          ),
                        Positioned(
                          top: 5,
                          right: 5,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: on ? scheme.primary : Colors.black26,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: on ? const Icon(Icons.check, size: 13, color: Colors.white) : null,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
