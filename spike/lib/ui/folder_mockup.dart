import 'package:flutter/material.dart';

import '../storage/folder_preview.dart';
import '../storage/folder_rules.dart';
import 'palette.dart';

/// 정리하면 갤러리 앱에서 어떻게 보일지 그림처럼 보여 준다.
/// 안드로이드 갤러리는 맨 끝 폴더 이름만 보이므로 그 이름을 크게, 위 폴더는 작게 적는다.
class FolderMockup extends StatelessWidget {
  const FolderMockup({
    super.key,
    required this.entries,
    required this.countLabel,
    this.columns = 3,
    this.max = 6,
    this.title,
    this.compact = false,
  });

  /// 작게: 칸을 납작하게, 글자도 작게.
  final bool compact;

  final List<FolderEntry> entries;
  final String Function(int n) countLabel;
  final int columns;
  final int max;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = entries.take(max).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: Row(children: [
              Icon(Icons.photo_album_outlined, size: 14, color: scheme.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(title!, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ]),
          ),
        LayoutBuilder(builder: (c, box) {
          const gap = 10.0;
          final w = (box.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(spacing: gap, runSpacing: 10, children: [
            for (final e in shown)
              SizedBox(width: w, child: _Tile(entry: e, count: countLabel(e.count), compact: compact)),
          ]);
        }),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.count, this.compact = false});
  final FolderEntry entry;
  final String count;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = countryColor(entry.countryCode);
    final leaf = entry.segments.last;
    final parent = entry.segments.length > 1 ? entry.segments.sublist(0, entry.segments.length - 1).join(' › ') : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AspectRatio(
        aspectRatio: compact ? 1.5 : 1,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 12 : 16),
            border: Border.all(color: color.withValues(alpha: 0.45)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color.withValues(alpha: 0.35), Pin.cardHi],
            ),
          ),
          alignment: Alignment.center,
          child: Text(flagEmoji(entry.countryCode), style: TextStyle(fontSize: compact ? 18 : 30)),
        ),
      ),
      const SizedBox(height: 4),
      if (parent != null)
        Text('$parent ›', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 9 : 10, color: scheme.onSurfaceVariant)),
      Text(leaf, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 10.5 : 12, fontWeight: FontWeight.w600, height: 1.2)),
      Text(count, style: TextStyle(fontSize: compact ? 9.5 : 11, color: scheme.onSurfaceVariant)),
    ]);
  }
}
