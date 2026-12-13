import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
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
/// §247 (Okami 2026-12-13): what Playlist is playing right
/// now, so a playback bar can sit at the bottom of the app
/// and control it while navigating (drawer included).
class PlaylistPlayback extends ChangeNotifier {
  PlaylistPlayback._();
  static final PlaylistPlayback instance = PlaylistPlayback._();

  PlaylistItem? item;
  String? playerKey;

  /// §249: Play All / Shuffle queue.
  List<PlaylistItem> queue = const [];
  int queueIndex = -1;

  bool get hasNext => queueIndex >= 0 && queueIndex + 1 < queue.length;
  bool get hasPrevious => queueIndex > 0;

  void start(
    PlaylistItem item,
    String playerKey, {
    List<PlaylistItem> queue = const [],
    int queueIndex = -1,
  }) {
    this.item = item;
    this.playerKey = playerKey;
    this.queue = queue;
    this.queueIndex = queueIndex;
    notifyListeners();
  }

  void clear() {
    item = null;
    playerKey = null;
    queue = const [];
    queueIndex = -1;
    notifyListeners();
  }
}

/// §249: play [item] as part of [queue] (Play All /
/// Shuffle / next / previous). Direct media only; returns
/// false when the item has no direct file to control.
bool playPlaylistQueueItem(
  BuildContext context,
  PlaylistItem item, {
  List<PlaylistItem> queue = const [],
  int queueIndex = -1,
}) {
  final String key = item.playableUrl;
  final bool direct =
      item.sourceKind == PlaylistSourceKind.file ||
      isDirectAudioUrl(key) ||
      isDirectVideoUrl(key);
  if (!direct || key.isEmpty) return false;
  PlaylistPlayback.instance.start(
    item,
    key,
    queue: queue,
    queueIndex: queueIndex,
  );
  context.read<VideoService>().getVideo(key).play();
  return true;
}

void _playlistStep(BuildContext context, int delta) {
  final PlaylistPlayback playback = PlaylistPlayback.instance;
  final int next = playback.queueIndex + delta;
  if (next < 0 || next >= playback.queue.length) return;
  playPlaylistQueueItem(
    context,
    playback.queue[next],
    queue: playback.queue,
    queueIndex: next,
  );
}

/// Bottom playback bar for Playlist (§247): cover/icon,
/// title/artist, play/pause, seek (shared [VideoBar]),
/// volume and close (stops playback). Hidden when nothing
/// from Playlist is playing. Mounted once in the app shell
/// so it stays while navigating.
class PlaylistPlaybackBar extends StatelessWidget {
  const PlaylistPlaybackBar({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistPlayback.instance,
      builder: (context, _) {
        final PlaylistItem? item = PlaylistPlayback.instance.item;
        final String? key = PlaylistPlayback.instance.playerKey;
        if (item == null || key == null) return const SizedBox.shrink();
        final VideoPlayer player = context.watch<VideoService>().getVideo(key);
        return Material(
          elevation: 8,
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 12),
                    Icon(
                      item.isVideo
                          ? Icons.play_circle_outline
                          : Icons.music_note,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (item.artist.isNotEmpty)
                            Text(
                              item.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (PlaylistPlayback.instance.hasPrevious)
                      IconButton(
                        icon: const Icon(Icons.skip_previous),
                        tooltip: 'Previous',
                        onPressed: () => _playlistStep(context, -1),
                      ),
                    StreamBuilder<bool>(
                      stream: player.stream.playing,
                      initialData: player.state.playing,
                      builder: (context, snapshot) {
                        final bool playing = snapshot.data ?? false;
                        return IconButton(
                          icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                          tooltip: playing ? 'Pause' : 'Play',
                          onPressed: () =>
                              playing ? player.pause() : player.play(),
                        );
                      },
                    ),
                    if (PlaylistPlayback.instance.hasNext)
                      IconButton(
                        icon: const Icon(Icons.skip_next),
                        tooltip: 'Next',
                        onPressed: () => _playlistStep(context, 1),
                      ),
                    // §249: queue advances when a track ends.
                    StreamBuilder<bool>(
                      stream: player.stream.completed,
                      builder: (context, snapshot) {
                        if (snapshot.data == true &&
                            PlaylistPlayback.instance.hasNext) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted) {
                              _playlistStep(context, 1);
                            }
                          });
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Stop',
                      onPressed: () {
                        player.pause();
                        PlaylistPlayback.instance.clear();
                      },
                    ),
                  ],
                ),
                VideoBar(
                  player: player,
                  showFullscreen: false,
                  frameBound: false,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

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

  late Future<
    (
      List<PlaylistFolder>,
      List<PlaylistItem>,
      List<PlaylistFolder>,
      List<PlaylistItem>,
    )
  >
  _future = _load();

  // §249: search/sort/favorites state.
  String _query = '';
  PlaylistSort _sort = PlaylistSort.date;
  bool _ascending = true;
  bool _favoritesOnly = false;

  Future<
    (
      List<PlaylistFolder>,
      List<PlaylistItem>,
      List<PlaylistFolder>,
      List<PlaylistItem>,
    )
  >
  _load() async => (
    await _repository.folders(parentId: widget.folderId),
    await _repository.items(folderId: widget.folderId),
    await _repository.allFolders(),
    await _repository.allItems(),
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
    // §252: folders belong to the Audio or Video column.
    final String? kind = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.music_note),
              title: const Text('Audio folder'),
              onTap: () => Navigator.of(context).pop('audio'),
            ),
            ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Video folder'),
              onTap: () => Navigator.of(context).pop('video'),
            ),
          ],
        ),
      ),
    );
    if (kind == null || !mounted) return;
    final String? name = await _askText('New playlist folder', 'Folder name');
    if (name == null || name.isEmpty || !mounted) return;
    await _repository.createFolder(name, parentId: widget.folderId, kind: kind);
  }

  Future<void> _addFiles() async {
    // §283 (Okami 2026-12-13): no extension filter — the
    // Android picker greys out files whose MIME it cannot map
    // (e.g. .opus in Lost & Found), so any file can be picked
    // and the audio/video check happens here instead.
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Add audio or video files',
        type: FileType.any,
        allowMultiple: true,
        withData: true,
      );
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick a file: $e')));
      }
      return;
    }
    if (result == null || !mounted) return;
    final Directory dir = Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'studio_playlist_files',
      ),
    );
    if (!dir.existsSync()) await dir.create(recursive: true);
    int added = 0;
    int skipped = 0;
    for (final PlatformFile file in result.files) {
      final PlaylistMediaKind? kind = playlistMediaKindFor(file.name);
      if (kind == null) {
        skipped++;
        continue;
      }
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
        skipped++;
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
    if (mounted && (added > 0 || skipped > 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? 'Added $added to Playlist'
                      '${skipped > 0 ? ' ($skipped skipped: not audio/video)' : ''}'
                : 'No audio or video files were added '
                      '($skipped skipped).',
          ),
        ),
      );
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
    String title = titleController.text.trim();
    String artist = '';
    String thumbnail = '';
    // §252: video title/image from oEmbed (YouTube/Vimeo)
    // when the user did not type a title.
    final ({String title, String author, String thumbnail})? meta =
        await _oEmbed(url);
    if (meta != null) {
      if (title.isEmpty) title = meta.title;
      artist = meta.author;
      thumbnail = meta.thumbnail;
    }
    if (title.isEmpty) {
      title = uri == null || uri.host.isEmpty ? url : uri.host;
    }
    await _repository.addItem(
      PlaylistItem(
        folderId: widget.folderId,
        title: title,
        mediaKind: kind,
        sourceKind: PlaylistSourceKind.link,
        artist: artist,
        url: url,
        thumbnailUrl: thumbnail,
      ),
    );
  }

  Future<({String title, String author, String thumbnail})?> _oEmbed(
    String url,
  ) async {
    final String? endpoint = youTubeVideoId(url) != null
        ? 'https://www.youtube.com/oembed'
        : (Uri.tryParse(url)?.host.contains('vimeo.com') ?? false)
        ? 'https://vimeo.com/api/oembed.json'
        : null;
    if (endpoint == null) return null;
    try {
      final Response<dynamic> response = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      ).get<dynamic>(endpoint, queryParameters: {'url': url, 'format': 'json'});
      final Object? data = response.data;
      if (data is Map) {
        return (
          title: data['title']?.toString() ?? '',
          author: data['author_name']?.toString() ?? '',
          thumbnail: data['thumbnail_url']?.toString() ?? '',
        );
      }
    } on Object {
      // Honest fallback: host title, no image.
    }
    return null;
  }

  Future<void> _folderMenu(PlaylistFolder folder) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Play All'),
              onTap: () => Navigator.of(context).pop('playAll'),
            ),
            ListTile(
              leading: const Icon(Icons.shuffle),
              title: const Text('Shuffle'),
              onTap: () => Navigator.of(context).pop('shuffle'),
            ),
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
    if (action == 'playAll' || action == 'shuffle') {
      await _playFolder(folder, shuffle: action == 'shuffle');
    } else if (action == 'rename') {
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
              leading: Icon(
                item.liked ? Icons.favorite : Icons.favorite_border,
              ),
              title: Text(item.liked ? 'Remove from favorites' : 'Like'),
              onTap: () => Navigator.of(context).pop('like'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit info / metadata / tags'),
              onTap: () => Navigator.of(context).pop('edit'),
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
      case 'like':
        await _repository.setLiked(item.id!, !item.liked);
      case 'edit':
        await _editItem(item);
      case 'open':
        await launch(item.url);
      case 'delete':
        await _repository.deleteItem(item.id!);
      case 'move':
        final (bool, int?) target = await _pickFolder(context, _repository);
        if (target.$1) await _repository.moveItem(item.id!, target.$2);
    }
  }

  Future<void> _playFolder(
    PlaylistFolder folder, {
    required bool shuffle,
  }) async {
    final List<PlaylistItem> items = await _repository.itemsRecursive(
      folder.id,
    );
    if (!mounted) return;
    final List<PlaylistItem> queue = [...items];
    if (shuffle) queue.shuffle(Random());
    for (int i = 0; i < queue.length; i++) {
      if (playPlaylistQueueItem(
        context,
        queue[i],
        queue: queue,
        queueIndex: i,
      )) {
        return;
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nothing directly playable in this folder')),
    );
  }

  /// §249: edit metadata — title, artist, tags, NSFW and a
  /// manual cover by file or URL.
  Future<void> _editItem(PlaylistItem item) async {
    final TextEditingController title = TextEditingController(text: item.title);
    final TextEditingController artist = TextEditingController(
      text: item.artist,
    );
    final TextEditingController tags = TextEditingController(
      text: item.tags.join(', '),
    );
    final TextEditingController coverUrl = TextEditingController(
      text: item.thumbnailUrl,
    );
    String coverPath = item.coverPath;
    bool nsfw = item.nsfw;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit info'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: artist,
                  decoration: const InputDecoration(
                    labelText: 'Artist',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tags,
                  decoration: const InputDecoration(
                    labelText: 'Tags (comma separated)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: coverUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Cover URL',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        coverPath.isEmpty
                            ? 'No cover file'
                            : 'Cover file: ${p.basename(coverPath)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Cover file'),
                      onPressed: () async {
                        final FilePickerResult? result = await FilePicker
                            .platform
                            .pickFiles(
                              type: FileType.custom,
                              allowedExtensions: studioImagePickerExtensions,
                            );
                        final String? path = result?.files.first.path;
                        if (path != null) {
                          setDialogState(() => coverPath = path);
                        }
                      },
                    ),
                    if (coverPath.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Remove cover file',
                        onPressed: () => setDialogState(() => coverPath = ''),
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('NSFW'),
                  value: nsfw,
                  onChanged: (value) => setDialogState(() => nsfw = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _repository.updateItem(
      item.copyWith(
        title: title.text.trim().isEmpty ? item.title : title.text.trim(),
        artist: artist.text.trim(),
        tags: tags.text
            .split(',')
            .map((tag) => tag.trim())
            .where((tag) => tag.isNotEmpty)
            .toList(),
        thumbnailUrl: coverUrl.text.trim(),
        coverPath: coverPath,
        nsfw: nsfw,
      ),
    );
  }

  void _play(PlaylistItem item) {
    // §247: direct media plays under the bottom playback
    // bar. Audio stays in Playlist (the bar controls it);
    // video also opens the viewer, with the bar below.
    // Embed/link items without a direct file keep the
    // viewer-only path (nothing local to control).
    final String key = item.playableUrl;
    final bool direct =
        item.sourceKind == PlaylistSourceKind.file ||
        isDirectAudioUrl(key) ||
        isDirectVideoUrl(key);
    if (direct && key.isNotEmpty) {
      PlaylistPlayback.instance.start(item, key);
      context.read<VideoService>().getVideo(key).play();
      if (!item.isVideo) return;
    }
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
      body: Column(
        children: [
          // §248: Currently Playing at the top of Playlist.
          const _CurrentlyPlayingSection(),
          // §249: search (name/tag/folder), sort, favorites.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Column(
              children: [
                TextField(
                  decoration: const InputDecoration(
                    // §250: also by artist.
                    labelText: 'Search name, artist, tag or folder',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Date'),
                      selected: _sort == PlaylistSort.date,
                      onSelected: (_) =>
                          setState(() => _sort = PlaylistSort.date),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('Name'),
                      selected: _sort == PlaylistSort.name,
                      onSelected: (_) =>
                          setState(() => _sort = PlaylistSort.name),
                    ),
                    IconButton(
                      icon: Icon(
                        _ascending ? Icons.arrow_upward : Icons.arrow_downward,
                      ),
                      tooltip: _ascending ? 'Ascending' : 'Descending',
                      onPressed: () => setState(() => _ascending = !_ascending),
                    ),
                    const Spacer(),
                    FilterChip(
                      avatar: const Icon(Icons.favorite, size: 18),
                      label: const Text('Favorites'),
                      selected: _favoritesOnly,
                      onSelected: (value) =>
                          setState(() => _favoritesOnly = value),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child:
                FutureBuilder<
                  (
                    List<PlaylistFolder>,
                    List<PlaylistItem>,
                    List<PlaylistFolder>,
                    List<PlaylistItem>,
                  )
                >(
                  future: _future,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    final (
                      List<PlaylistFolder> currentFolders,
                      List<PlaylistItem> currentItems,
                      List<PlaylistFolder> everyFolder,
                      List<PlaylistItem> everyItem,
                    ) = snapshot.data!;
                    final Map<int?, String> folderNames = {
                      for (final PlaylistFolder folder in everyFolder)
                        folder.id: folder.name,
                    };
                    final bool searching =
                        _query.trim().isNotEmpty || _favoritesOnly;
                    final List<PlaylistFolder> folders = searching
                        ? everyFolder
                              .where(
                                (folder) =>
                                    !_favoritesOnly &&
                                    folder.name.toLowerCase().contains(
                                      _query.trim().toLowerCase(),
                                    ),
                              )
                              .toList()
                        : currentFolders;
                    List<PlaylistItem> items = searching
                        ? everyItem
                              .where(
                                (item) =>
                                    (!_favoritesOnly || item.liked) &&
                                    playlistItemMatches(
                                      item,
                                      _query,
                                      folderName:
                                          folderNames[item.folderId] ?? '',
                                    ),
                              )
                              .toList()
                        : currentItems;
                    if (hideNsfw) {
                      items = items.where((item) => !item.nsfw).toList();
                    }
                    items = sortPlaylistItems(
                      items,
                      _sort,
                      ascending: _ascending,
                    );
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
                    Widget folderTile(PlaylistFolder folder) => _PlaylistTile(
                      icon: Icons.folder,
                      title: folder.name,
                      subtitle:
                          '${folder.itemCount} item'
                          '${folder.itemCount == 1 ? '' : 's'}'
                          '${folder.folderCount == 0 ? '' : ' • ${folder.folderCount} folders'}',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PlaylistPage(
                            folderId: folder.id,
                            title: folder.name,
                          ),
                        ),
                      ),
                      onMenu: () => _folderMenu(folder),
                    );
                    Widget itemTile(PlaylistItem item) => ListenableBuilder(
                      listenable: PlaylistPlayback.instance,
                      builder: (context, _) => _PlaylistTile(
                        // §250: playing indicator on the track.
                        playing:
                            PlaylistPlayback.instance.item?.id != null &&
                            PlaylistPlayback.instance.item?.id == item.id,
                        icon: item.isVideo
                            ? Icons.play_circle_outline
                            : Icons.music_note,
                        title: item.title,
                        subtitle: [
                          if (item.artist.isNotEmpty) item.artist,
                          if (searching &&
                              (folderNames[item.folderId] ?? '').isNotEmpty)
                            folderNames[item.folderId]!,
                          if (item.tags.isNotEmpty) item.tags.join(', '),
                          switch (item.sourceKind) {
                            PlaylistSourceKind.gallery => item.sourceHost,
                            PlaylistSourceKind.file => 'File',
                            PlaylistSourceKind.link => 'Link',
                          },
                        ].where((part) => part.isNotEmpty).join(' • '),
                        thumbnailUrl: item.thumbnailUrl,
                        coverPath: item.coverPath,
                        liked: item.liked,
                        onLike: item.id == null
                            ? null
                            : () => _repository.setLiked(item.id!, !item.liked),
                        onTap: () => _play(item),
                        onMenu: () => _itemMenu(item),
                      ),
                    );
                    Widget grid(
                      List<PlaylistFolder> gridFolders,
                      List<PlaylistItem> gridItems,
                    ) => GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 190,
                            childAspectRatio: 0.78,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      itemCount: gridFolders.length + gridItems.length,
                      itemBuilder: (context, index) =>
                          index < gridFolders.length
                          ? folderTile(gridFolders[index])
                          : itemTile(gridItems[index - gridFolders.length]),
                    );
                    // §252: root Playlist is two columns, Audio
                    // and Video, each with its own folders.
                    // Inside a folder, and while searching, one
                    // grid as before.
                    if (widget.folderId == null && !searching) {
                      Widget column(
                        String title,
                        IconData icon,
                        bool Function(PlaylistFolder) folderIn,
                        bool Function(PlaylistItem) itemIn,
                      ) => Expanded(
                        child: Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                              child: Row(
                                children: [
                                  Icon(
                                    icon,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: grid(
                                folders.where(folderIn).toList(),
                                items.where(itemIn).toList(),
                              ),
                            ),
                          ],
                        ),
                      );
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          column(
                            'Audio',
                            Icons.music_note,
                            (folder) => folder.isAudio,
                            (item) => !item.isVideo,
                          ),
                          const VerticalDivider(width: 1),
                          column(
                            'Video',
                            Icons.play_circle_outline,
                            (folder) => folder.isVideo,
                            (item) => item.isVideo,
                          ),
                        ],
                      );
                    }
                    return grid(folders, items);
                  },
                ),
          ),
        ],
      ),
    );
  }
}

/// §248 (Okami 2026-12-13): "Currently Playing" section at
/// the top of Playlist — what is playing, with the same
/// controls as the bottom bar (§247). Hidden when nothing
/// from Playlist is playing.
class _CurrentlyPlayingSection extends StatelessWidget {
  const _CurrentlyPlayingSection();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistPlayback.instance,
      builder: (context, _) {
        final PlaylistItem? item = PlaylistPlayback.instance.item;
        final String? key = PlaylistPlayback.instance.playerKey;
        if (item == null || key == null) return const SizedBox.shrink();
        final VideoPlayer player = context.watch<VideoService>().getVideo(key);
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      item.isVideo
                          ? Icons.play_circle_outline
                          : Icons.music_note,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Currently Playing',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: item.artist.isEmpty
                      ? null
                      : Text(
                          item.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StreamBuilder<bool>(
                        stream: player.stream.playing,
                        initialData: player.state.playing,
                        builder: (context, snapshot) {
                          final bool playing = snapshot.data ?? false;
                          return IconButton(
                            icon: Icon(
                              playing ? Icons.pause : Icons.play_arrow,
                            ),
                            tooltip: playing ? 'Pause' : 'Play',
                            onPressed: () =>
                                playing ? player.pause() : player.play(),
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Stop',
                        onPressed: () {
                          player.pause();
                          PlaylistPlayback.instance.clear();
                        },
                      ),
                    ],
                  ),
                ),
                VideoBar(
                  player: player,
                  showFullscreen: false,
                  frameBound: false,
                ),
              ],
            ),
          ),
        );
      },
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
    this.coverPath = '',
    this.liked = false,
    this.onLike,
    this.playing = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final String coverPath;
  final bool liked;
  final bool playing;
  final VoidCallback? onLike;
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
              child: coverPath.isEmpty && thumbnailUrl.isEmpty
                  ? Center(child: Icon(icon, size: 56, color: accent))
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        if (coverPath.isNotEmpty)
                          Image.file(
                            File(coverPath),
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Center(child: Icon(icon, size: 56)),
                          )
                        else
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
                        if (playing)
                          Row(
                            children: [
                              Icon(Icons.graphic_eq, size: 16, color: accent),
                              const SizedBox(width: 4),
                              Text(
                                'Playing',
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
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
                  if (onLike != null)
                    IconButton(
                      icon: Icon(
                        liked ? Icons.favorite : Icons.favorite_border,
                        color: liked
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      tooltip: liked ? 'Remove from favorites' : 'Like',
                      onPressed: onLike,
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
