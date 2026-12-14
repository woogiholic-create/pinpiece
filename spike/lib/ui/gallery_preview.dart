import 'package:flutter/material.dart';

import '../storage/folder_preview.dart';
import '../storage/folder_rules.dart';
import 'palette.dart';

/// 정리하면 갤러리에서 어떻게 보일지: 우표 모양 폴더 그림과, 그 아래 실제 폴더 경로 줄.
/// 안드로이드 갤러리는 맨 끝 폴더 이름만 보이므로 그 이름을 크게 적는다.
class GalleryPreview extends StatelessWidget {
  const GalleryPreview({
    super.key,
    required this.entries,
    required this.countLabel,
    required this.root,
    this.title,
    this.max = 4,
  });

  final List<FolderEntry> entries;
  final String Function(int n) countLabel;
  final String root;
  final String? title;
  final int max;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GalleryTiles(entries: entries, countLabel: countLabel, title: title, max: max),
        const SizedBox(height: 12),
        FolderPathRows(entries: entries, root: root, max: max),
      ]);
}

/// 베이지 안쪽 칸: "갤러리에서 이렇게 보여요" + 우표 모양 폴더 그림.
class GalleryTiles extends StatelessWidget {
  const GalleryTiles({super.key, required this.entries, required this.countLabel, this.title, this.max = 4});
  final List<FolderEntry> entries;
  final String Function(int n) countLabel;
  final String? title;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = entries.take(max).toList();
    return Container(
      decoration: BoxDecoration(
        color: Pin.navy,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Pin.line),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(children: [
              const Icon(Icons.photo_library_outlined, size: 19, color: Pin.sub),
              const SizedBox(width: 8),
              Expanded(
                child: Text(title!, style: const TextStyle(color: Pin.text, fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        LayoutBuilder(builder: (c, box) {
          const gap = 14.0;
          final cols = box.maxWidth > 520 ? 4 : 2;
          final w = (box.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(spacing: gap, runSpacing: 14, children: [
            for (final e in shown) SizedBox(width: w, child: _Tile(entry: e, count: countLabel(e.count))),
          ]);
        }),
      ]),
    );
  }
}

/// 실제로 생길 폴더 경로 줄.
class FolderPathRows extends StatelessWidget {
  const FolderPathRows({super.key, required this.entries, required this.root, this.max = 4});
  final List<FolderEntry> entries;
  final String root;
  final int max;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final e in entries.take(max))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 15, 18, 15),
              decoration: Pin.glass(radius: 18),
              child: Row(children: [
                const Icon(Icons.folder_rounded, color: Pin.yellow, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('$root/${e.segments.join('/')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                ),
                const SizedBox(width: 8),
                Text('${e.count}', style: const TextStyle(color: Pin.sub, fontSize: 14)),
              ]),
            ),
          ),
      ]);
}

class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.count});
  final FolderEntry entry;
  final String count;

  @override
  Widget build(BuildContext context) {
    final tint = Color.lerp(countryColor(entry.countryCode), Colors.white, 0.45)!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AspectRatio(
        aspectRatio: 1.6,
        child: StampBox(
          padding: const EdgeInsets.all(9),
          color: const Color(0xFFFCF7EE),
          hole: 3,
          pitch: 10,
          dashInset: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(6)),
            child: Center(child: Text(flagEmoji(entry.countryCode), style: const TextStyle(fontSize: 28))),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(entry.segments.last,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.25)),
      const SizedBox(height: 2),
      Text(count, style: const TextStyle(fontSize: 12.5, color: Pin.sub)),
    ]);
  }
}
