import 'package:flutter/material.dart';

import '../l10n/gen/app_localizations.dart';
import '../scan/album_picker_page.dart';
import '../storage/folder_rename.dart' show folderParent;
import '../storage/my_folders.dart';
import '../store/app_store.dart';

/// "지도에 보일 폴더": 앱이 읽는 내 폴더(정리를 요청했거나 정리한 폴더) 목록.
/// 폴더마다 지도·스탬프에 보일지 켜고 끈다. 목록에서 빼도 사진은 그대로다.
/// 지웠거나 옮긴 폴더는 찾아다니지 않고 목록에서 뺀다. 다시 추가하면 다시 보인다.
/// 닫을 때 바뀐 것이 있으면 true 를 돌려준다.
class MapFoldersPage extends StatefulWidget {
  const MapFoldersPage({super.key, required this.folders, this.store});
  final MyFolders folders;
  final AppStore? store;

  @override
  State<MapFoldersPage> createState() => _MapFoldersPageState();
}

class _MapFoldersPageState extends State<MapFoldersPage> {
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final live = await MyFolders.liveFolders();
    final r = await widget.folders.resolve(live);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (r.gone.isNotEmpty) _changed = true;
    });
  }

  Future<void> _save() async {
    _changed = true;
    await widget.folders.save();
    if (mounted) setState(() {});
  }

  Future<void> _add(AppLocalizations l) async {
    final r = await Navigator.push<AlbumChoice>(
      context,
      MaterialPageRoute(builder: (_) => AlbumPickerPage(initial: const AlbumChoice({}), store: widget.store, title: l.mapFoldersAdd)),
    );
    if (r == null || r.isAll || !mounted) return;
    final live = await MyFolders.liveFolders();
    for (final e in live.entries) {
      if (r.names.containsKey(e.value.id)) widget.folders.add(e.key, e.value.name);
    }
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final list = widget.folders.all..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l.mapFoldersTitle)),
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('map-folders-add'),
          onPressed: _loading ? null : () => _add(l),
          icon: const Icon(Icons.create_new_folder_outlined),
          label: Text(l.mapFoldersAdd),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(8, 4, 8, 96), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: Text(l.mapFoldersSub, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.45)),
                ),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
                    child: Text(l.mapFoldersEmpty, textAlign: TextAlign.center),
                  ),
                for (final f in list)
                  ListTile(
                    key: ValueKey('map-folder-${f.key}'),
                    leading: Icon(f.shown ? Icons.folder_rounded : Icons.folder_off_outlined,
                        color: f.shown ? scheme.primary : scheme.onSurfaceVariant),
                    title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: f.key.startsWith('id:')
                        ? null
                        : Text(folderParent(f.key), maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Switch(
                        value: f.shown,
                        onChanged: (v) {
                          widget.folders.setShown(f.key, v);
                          _save();
                        },
                      ),
                      IconButton(
                        tooltip: l.mapFoldersRemove,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          widget.folders.remove(f.key);
                          _save();
                        },
                      ),
                    ]),
                  ),
              ]),
      ),
    );
  }
}
