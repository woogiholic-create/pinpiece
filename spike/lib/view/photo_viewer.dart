import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import 'asset_thumb.dart';

/// 사진을 화면 가득 보고 옆으로 넘긴다. 두 손가락으로 확대.
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({super.key, required this.assets, required this.captions, this.initial = 0});
  final List<AssetEntity> assets;
  final List<String> captions;
  final int initial;

  static Future<void> open(BuildContext context, List<AssetEntity> assets, List<String> captions, int index) =>
      Navigator.push(
        context,
        PageRouteBuilder(
          opaque: true,
          transitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, __, ___) => PhotoViewer(assets: assets, captions: captions, initial: index),
          transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        ),
      );

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final _page = PageController(initialPage: widget.initial);
  late int _i = widget.initial;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        PageView.builder(
          controller: _page,
          itemCount: widget.assets.length,
          onPageChanged: (i) => setState(() => _i = i),
          itemBuilder: (c, i) => InteractiveViewer(
            maxScale: 4,
            child: Center(child: AssetThumb(widget.assets[i], quality: 1600, fit: BoxFit.contain)),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: IconButton.filledTonal(
              style: IconButton.styleFrom(backgroundColor: Colors.black45, foregroundColor: Colors.white),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(children: [
                Expanded(
                  child: Text(
                    _i < widget.captions.length ? widget.captions[_i] : '',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                ),
                Text('${_i + 1} / ${widget.assets.length}', style: const TextStyle(color: Colors.white70)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
