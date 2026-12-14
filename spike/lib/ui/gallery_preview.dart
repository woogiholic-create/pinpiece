import 'package:flutter/material.dart';

import '../storage/folder_preview.dart';
import '../storage/folder_rules.dart';
import 'palette.dart';

/// 정리하면 갤러리에서 어떻게 보일지: 하늘색 폴더 그림과, 그 아래 실제 폴더 경로 줄.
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
  Widget build(BuildContext context) {
    final shown = entries.take(max).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: Pin.glass(radius: 18),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(title!, style: const TextStyle(color: Pin.sub, fontSize: 12.5)),
            ),
          LayoutBuilder(builder: (c, box) {
            const gap = 12.0;
            final cols = box.maxWidth > 520 ? 4 : 2;
            final w = (box.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: 14, children: [
              for (final e in shown) SizedBox(width: w, child: _Tile(entry: e, count: countLabel(e.count))),
            ]);
          }),
        ]),
      ),
      const SizedBox(height: 12),
      for (final e in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 16, 13),
            decoration: BoxDecoration(
              color: Pin.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Pin.glassLine),
            ),
            child: Row(children: [
              const Icon(Icons.folder_rounded, color: Color(0xFFFFC24B), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text('$root/${e.segments.join('/')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
              const SizedBox(width: 8),
              Text('${e.count}', style: const TextStyle(color: Pin.sub, fontSize: 13)),
            ]),
          ),
        ),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.count});
  final FolderEntry entry;
  final String count;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AspectRatio(
        aspectRatio: 1.55,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF8ED0FF), Pin.skySoft],
            ),
            boxShadow: [BoxShadow(color: Pin.sky.withValues(alpha: 0.25), blurRadius: 12, offset: const Offset(0, 4))],
          ),
          alignment: Alignment.center,
          child: Text(flagEmoji(entry.countryCode), style: const TextStyle(fontSize: 26)),
        ),
      ),
      const SizedBox(height: 8),
      Text(entry.segments.last,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.25)),
      const SizedBox(height: 2),
      Text(count, style: const TextStyle(fontSize: 12, color: Pin.sub)),
    ]);
  }
}
