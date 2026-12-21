import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

import 'asset_thumb.dart';

/// 사진·동영상을 화면 가득 보고 옆으로 넘긴다. 사진은 두 손가락으로 확대, 동영상은 눌러 재생.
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
          itemBuilder: (c, i) => widget.assets[i].type == AssetType.video
              ? _VideoPage(key: ValueKey('video-${widget.assets[i].id}'), asset: widget.assets[i], active: i == _i)
              : InteractiveViewer(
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

/// 동영상 한 편: 처음엔 미리보기 그림과 재생 버튼, 누르면 그 자리에서 재생한다.
/// 옆으로 넘겨 다른 장으로 가면 멈춘다.
class _VideoPage extends StatefulWidget {
  const _VideoPage({super.key, required this.asset, required this.active});
  final AssetEntity asset;
  final bool active;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  VideoPlayerController? _c;
  bool _loading = false;
  bool _failed = false;

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (!widget.active) _c?.pause();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    final c = _c;
    if (c != null) {
      c.value.isPlaying ? await c.pause() : await c.play();
      if (mounted) setState(() {});
      return;
    }
    setState(() => _loading = true);
    try {
      final f = await widget.asset.file;
      if (f == null) throw StateError('no file');
      final nc = VideoPlayerController.file(f);
      await nc.initialize();
      nc.addListener(() {
        if (mounted) setState(() {});
      });
      if (!mounted) {
        await nc.dispose();
        return;
      }
      setState(() {
        _c = nc;
        _loading = false;
      });
      await nc.play();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ready = c != null && c.value.isInitialized;
    return GestureDetector(
      key: const ValueKey('video-tap'),
      behavior: HitTestBehavior.opaque,
      onTap: _failed ? null : _play,
      child: Stack(fit: StackFit.expand, children: [
        Center(
          child: ready
              ? AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c))
              : AssetThumb(widget.asset, quality: 1600, fit: BoxFit.contain),
        ),
        if (_loading) const Center(child: CircularProgressIndicator(color: Colors.white)),
        if (!_loading && !(ready && c.value.isPlaying))
          Center(
            child: Icon(_failed ? Icons.error_outline : Icons.play_circle_fill,
                size: 76, color: Colors.white.withValues(alpha: 0.9)),
          ),
        if (ready)
          Positioned(
            left: 16,
            right: 16,
            bottom: 70,
            child: VideoProgressIndicator(c, allowScrubbing: true, colors: const VideoProgressColors(playedColor: Colors.white)),
          ),
      ]),
    );
  }
}
