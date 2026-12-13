import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Playlist (§189): general section in every mode. Folders
/// are playlists; songs/videos arrive from Gallery posts
/// (the post "+" menu), local audio/video files, or links.
class PlaylistPage extends StatefulWidget {
  const PlaylistPage({super.key, this.folderId, this.title = 'Playlist'});

  final int? folderId;
  final String title;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  late final PlaylistRepository _repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<(List<PlaylistFolder>, List<PlaylistItem>)> _future = _load();

  Future<(List<PlaylistFolder>, List<PlaylistItem>)> _load() async => (
    await _repository.folders(parentId: widget.folderId),
    await _repository.items(folderId: widget.folderId),
  );

  @override
  void initState() {
    super.initState();
    PlaylistRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    PlaylistRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  Future<String?> _askText(String title, String label, [String initial = '']) {
    final TextEditingController controller = TextEditingController(
      text: initial,
    );
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _createFolder() async {
    final String? name = await _askText('New playlist folder', 'Folder name');
    if (name == null || name.isEmpty || !mounted) return;
    await _repository.createFolder(name, parentId: widget.folderId);
  }

  Future<void> _addFiles() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Add audio or video files',
      type: FileType.custom,
      allowedExtensions: const [
        'mp3',
        'm4a',
        'aac',
        'ogg',
        'oga',
        'opus',
        'wav',
        'flac',
        'mp4',
        'webm',
        'mov',
        'm4v',
        'mkv',
        'avi',
      ],
      allowMultiple: true,
      withData: true,
    );
    if (result == null || !mounted) return;
    final Directory dir = Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'studio_playlist_files',
      ),
    );
    if (!dir.existsSync()) await dir.create(recursive: true);
    int added = 0;
    for (final PlatformFile file in result.files) {
      final PlaylistMediaKind? kind = playlistMediaKindFor(file.name);
      if (kind == null) continue;
      // Copy into the app (Android picker paths are content
      // URIs that do not survive), like Attach File.
      final String safe = file.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final String stored = p.join(
        dir.path,
        '${DateTime.now().microsecondsSinceEpoch}_$safe',
      );
      if (file.bytes != null) {
        await File(stored).writeAsBytes(file.bytes!);
      } else if (file.path != null) {
        await File(file.path!).copy(stored);
      } else {
        continue;
      }
      await _repository.addItem(
        PlaylistItem(
          folderId: widget.folderId,
          title: p.basenameWithoutExtension(file.name),
          mediaKind: kind,
          sourceKind: PlaylistSourceKind.file,
          filePath: stored,
        ),
      );
      added++;
    }
    if (mounted && added > 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Added $added to Playlist')));
    }
  }

  Future<void> _addLink() async {
    final TextEditingController urlController = TextEditingController();
    final TextEditingController titleController = TextEditingController();
    PlaylistMediaKind kind = PlaylistMediaKind.video;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Import from link'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Link (song or video)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final PlaylistMediaKind? detected = playlistMediaKindFor(
                    value,
                  );
                  if (detected != null) {
                    setDialogState(() => kind = detected);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<PlaylistMediaKind>(
                segments: const [
                  ButtonSegment(
                    value: PlaylistMediaKind.audio,
                    label: Text('Song'),
                    icon: Icon(Icons.music_note),
                  ),
                  ButtonSegment(
                    value: PlaylistMediaKind.video,
                    label: Text('Video'),
                    icon: Icon(Icons.play_circle_outline),
                  ),
                ],
                selected: {kind},
                onSelectionChanged: (s) =>
                    setDialogState(() => kind = s.single),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final String url = urlController.text.trim();
    if (ok != true || url.isEmpty || !mounted) return;
    final Uri? uri = Uri.tryParse(url);
    final String title = titleController.text.trim().isNotEmpty
        ? titleController.text.trim()
        : (uri == null || uri.host.isEmpty ? url : uri.host);
    await _repository.addItem(
      PlaylistItem(
        folderId: widget.folderId,
        title: title,
        mediaKind: kind,
        sourceKind: PlaylistSourceKind.link,
        url: url,
      ),
    );
  }

  Future<void> _folderMenu(PlaylistFolder folder) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Rename folder'),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete folder'),
              subtitle: const Text(
                'Deletes its subfolders and items; your files stay',
              ),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || folder.id == null) return;
    if (action == 'rename') {
      final String? name = await _askText(
        'Rename folder',
        'Folder name',
        folder.name,
      );
      if (name != null && name.isNotEmpty) {
        await _repository.renameFolder(folder.id!, name);
      }
    } else if (action == 'delete') {
      await _repository.deleteFolder(folder.id!);
    }
  }

  Future<void> _itemMenu(PlaylistItem item) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Play'),
              onTap: () => Navigator.of(context).pop('play'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Move to folder…'),
              onTap: () => Navigator.of(context).pop('move'),
            ),
            if (item.url.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Open original'),
                onTap: () => Navigator.of(context).pop('open'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove from Playlist'),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || item.id == null) return;
    switch (action) {
      case 'play':
        _play(item);
      case 'open':
        await launch(item.url);
      case 'delete':
        await _repository.deleteItem(item.id!);
      case 'move':
        final (bool, int?) target = await _pickFolder(context, _repository);
        if (target.$1) await _repository.moveItem(item.id!, target.$2);
    }
  }

  void _play(PlaylistItem item) {
    if (item.sourceKind == PlaylistSourceKind.file) {
      openMediaViewer(
        context,
        file: File(item.filePath),
        title: item.title,
        caption: item.artist.isEmpty ? null : item.artist,
      );
      return;
    }
    openMediaViewer(
      context,
      audioUrl: item.isVideo ? null : item.playableUrl,
      videoUrl: item.isVideo ? item.playableUrl : null,
      posterUrl: item.thumbnailUrl.isEmpty ? null : item.thumbnailUrl,
      title: item.title,
      caption: [
        if (item.artist.isNotEmpty) item.artist,
        if (item.sourceHost.isNotEmpty) item.sourceHost,
      ].join(' • '),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(widget.title),
          actions: [
            IconButton(
              icon: const Icon(Icons.create_new_folder_outlined),
              tooltip: 'New playlist folder',
              onPressed: _createFolder,
            ),
            IconButton(
              icon: const Icon(Icons.audio_file_outlined),
              tooltip: 'Add audio/video file',
              onPressed: _addFiles,
            ),
            IconButton(
              icon: const Icon(Icons.add_link),
              tooltip: 'Import from link',
              onPressed: _addLink,
            ),
          ],
        ),
      ),
      drawer: const RouterDrawer(),
      body: FutureBuilder<(List<PlaylistFolder>, List<PlaylistItem>)>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final (List<PlaylistFolder> folders, List<PlaylistItem> allItems) =
              snapshot.data!;
          final List<PlaylistItem> items = hideNsfw
              ? allItems.where((item) => !item.nsfw).toList()
              : allItems;
          if (folders.isEmpty && items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No playlists yet. Create a folder, add an '
                  'audio/video file, import a link, or send a '
                  'song or video from Gallery with its "+" menu.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              childAspectRatio: 0.78,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: folders.length + items.length,
            itemBuilder: (context, index) {
              if (index < folders.length) {
                final PlaylistFolder folder = folders[index];
                return _PlaylistTile(
                  icon: Icons.folder,
                  title: folder.name,
                  subtitle:
                      '${folder.itemCount} item'
                      '${folder.itemCount == 1 ? '' : 's'}'
                      '${folder.folderCount == 0 ? '' : ' • ${folder.folderCount} folders'}',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          PlaylistPage(folderId: folder.id, title: folder.name),
                    ),
                  ),
                  onMenu: () => _folderMenu(folder),
                );
              }
              final PlaylistItem item = items[index - folders.length];
              return _PlaylistTile(
                icon: item.isVideo
                    ? Icons.play_circle_outline
                    : Icons.music_note,
                title: item.title,
                subtitle: [
                  if (item.artist.isNotEmpty) item.artist,
                  switch (item.sourceKind) {
                    PlaylistSourceKind.gallery => item.sourceHost,
                    PlaylistSourceKind.file => 'File',
                    PlaylistSourceKind.link => 'Link',
                  },
                ].where((part) => part.isNotEmpty).join(' • '),
                thumbnailUrl: item.thumbnailUrl,
                onTap: () => _play(item),
                onMenu: () => _itemMenu(item),
              );
            },
          );
        },
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onMenu,
    this.thumbnailUrl = '',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMenu,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: thumbnailUrl.isEmpty
                  ? Center(child: Icon(icon, size: 56, color: accent))
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: thumbnailUrl,
                          fit: BoxFit.cover,
                          errorWidget: (context, url, error) =>
                              Center(child: Icon(icon, size: 56)),
                        ),
                        Center(
                          child: Icon(
                            icon,
                            size: 44,
                            color: Colors.white,
                            shadows: const [
                              Shadow(blurRadius: 8, color: Color(0xFF000000)),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (subtitle.isNotEmpty)
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.more_vert),
                    tooltip: 'Options',
                    onPressed: onMenu,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks a playlist folder (or the root). Returns
/// (picked, folderId); picked false = cancelled.
Future<(bool, int?)> _pickFolder(
  BuildContext context,
  PlaylistRepository repository,
) async {
  final List<PlaylistFolder> folders = await repository.allFolders();
  if (!context.mounted) return (false, null);
  final Object? picked = await showDialog<Object>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Playlist folder'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop<Object>('root'),
          child: const ListTile(
            leading: Icon(Icons.queue_music),
            title: Text('Playlist (no folder)'),
          ),
        ),
        for (final PlaylistFolder folder in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop<Object>(folder.id),
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(folder.name),
            ),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop<Object>('new'),
          child: const ListTile(
            leading: Icon(Icons.create_new_folder_outlined),
            title: Text('New folder…'),
          ),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return (false, null);
  if (picked == 'root') return (true, null);
  if (picked is int) return (true, picked);
  // New folder, created on the spot.
  final TextEditingController controller = TextEditingController();
  final String? name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('New playlist folder'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Folder name',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('Create'),
        ),
      ],
    ),
  );
  if (name == null || name.isEmpty) return (false, null);
  return (true, await repository.createFolder(name));
}

/// Send a Gallery song/video to Playlist (§189), choosing
/// the folder (or creating one). True when filed.
Future<bool> showAddToPlaylist(
  BuildContext context, {
  required PlaylistItem item,
}) async {
  final PlaylistRepository repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final (bool picked, int? folderId) = await _pickFolder(context, repository);
  if (!picked) return false;
  await repository.addItem(
    folderId == null
        ? item.copyWith(clearFolder: true)
        : item.copyWith(folderId: folderId),
  );
  return true;
}
