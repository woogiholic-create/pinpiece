import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../ui/palette.dart';
import 'asset_thumb.dart';
import 'photo_viewer.dart';

/// 폴더 하나의 사진·동영상 목록(찍은 순서). 누르면 화면 가득 보고, 옆으로 넘겨 다음·이전 장으로 간다.
class FolderPhotosPage extends StatelessWidget {
  const FolderPhotosPage({super.key, required this.title, required this.assets, required this.captions});
  final String title;
  final List<AssetEntity> assets;
  final List<String> captions;

  static Future<void> open(BuildContext context, String title, List<AssetEntity> assets, List<String> captions) =>
      Navigator.push(
          context, MaterialPageRoute(builder: (_) => FolderPhotosPage(title: title, assets: assets, captions: captions)));

  String _dur(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final videos = assets.where((a) => a.type == AssetType.video).length;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            videos == 0 ? '${assets.length}' : '${assets.length - videos} · ▶ $videos',
            style: TextStyle(fontSize: 12.5, color: Pin.sub, fontWeight: FontWeight.w600),
          ),
        ]),
      ),
      body: GridView.builder(
        key: const ValueKey('folder-photos'),
        padding: const EdgeInsets.all(6),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: MediaQuery.sizeOf(context).width >= 700 ? 180 : 130,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: assets.length,
        itemBuilder: (c, i) {
          final a = assets[i];
          return GestureDetector(
            key: ValueKey('folder-photo-$i'),
            onTap: () => PhotoViewer.open(context, assets, captions, i),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(fit: StackFit.expand, children: [
                AssetThumb(a, quality: 300),
                if (a.type == AssetType.video)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.play_arrow_rounded, size: 14, color: Colors.white),
                        if (a.duration > 0)
                          Text(_dur(a.duration),
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
