import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../ui/palette.dart';

/// 사진 섬네일. 같은 사진·크기는 한 번만 불러온다.
class AssetThumb extends StatefulWidget {
  const AssetThumb(this.asset, {super.key, this.quality = 400, this.fit = BoxFit.cover});
  final AssetEntity asset;
  final int quality;
  final BoxFit fit;

  static final _cache = <String, Future<Uint8List?>>{};

  static Future<Uint8List?> load(AssetEntity a, int q) {
    final k = '${a.id}@$q';
    if (_cache.length > 600) _cache.clear();
    return _cache[k] ??= a.thumbnailDataWithSize(ThumbnailSize(q, q));
  }

  @override
  State<AssetThumb> createState() => _AssetThumbState();
}

class _AssetThumbState extends State<AssetThumb> {
  late Future<Uint8List?> _f = AssetThumb.load(widget.asset, widget.quality);

  @override
  void didUpdateWidget(AssetThumb old) {
    super.didUpdateWidget(old);
    if (old.asset.id != widget.asset.id || old.quality != widget.quality) {
      _f = AssetThumb.load(widget.asset, widget.quality);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _f,
        builder: (c, s) => s.data == null
            ? const ColoredBox(color: Pin.cardHi)
            : Image.memory(s.data!, fit: widget.fit, gaplessPlayback: true),
      );
}
