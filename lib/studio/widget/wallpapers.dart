import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

/// §667 Muzei recommended wallpaper manager links (Android).
const List<(String, String)> muzeiLinks = [
  ('GitHub', 'https://github.com/muzei/muzei'),
  (
    'Google Play',
    'https://play.google.com/store/apps/details?id=net.nurik.roman.muzei',
  ),
  ('F-Droid', 'https://f-droid.org/packages/net.nurik.roman.muzei/'),
];

/// §653 Wallpapers: current/history, folders, add from
/// posts/Downloads/manual, active-folder rotation and
/// preview/apply for still/GIF/video.
class WallpapersPage extends StatefulWidget {
  const WallpapersPage({super.key});

  @override
  State<WallpapersPage> createState() => _WallpapersPageState();
}

class _WallpapersPageState extends State<WallpapersPage> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(() async {
      await WallpapersStore.instance.load();
      await registerWallpaperRotationTask();
    }());
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${context.tr('Wallpapers')}: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _textDialog({
    required String title,
    String initial = '',
    String hint = '',
  }) async {
    final TextEditingController controller = TextEditingController(
      text: initial,
    );
    final String? value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr(title)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: context.tr(hint)),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    return value?.trim();
  }

  Future<void> _addManual() => _run(() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: context.tr('Add wallpaper'),
      type: FileType.custom,
      allowedExtensions: const [
        'jpg',
        'jpeg',
        'png',
        'webp',
        'bmp',
        'avif',
        'gif',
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
    int added = 0;
    for (final PlatformFile picked in result.files) {
      String path = picked.path ?? '';
      if (path.isEmpty && picked.bytes != null) {
        final Directory dir = Directory(
          '${Directory.systemTemp.path}/fluffyhoofs-wallpaper-pick',
        );
        await dir.create(recursive: true);
        final File file = File('${dir.path}/${picked.name}');
        await file.writeAsBytes(picked.bytes!, flush: true);
        path = file.path;
      }
      final WallpaperItem? item = wallpaperItemFromManual(
        title: picked.name,
        filePath: path,
      );
      if (item == null) continue;
      await WallpapersStore.instance.addItem(item);
      added++;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? context.tr('No wallpaper file could be read.')
                : '${context.tr('Added to Wallpapers')}: $added',
          ),
        ),
      );
    }
  });

  Future<void> _addUrl() async {
    final String? url = await _textDialog(
      title: 'Add wallpaper URL',
      hint: 'https://…/image.jpg',
    );
    if (url == null || url.isEmpty || !mounted) return;
    await _run(() async {
      final WallpaperItem? item = wallpaperItemFromManual(
        title: Uri.tryParse(url)?.pathSegments.lastOrNull ?? 'Wallpaper',
        filePath: '',
        mediaUrl: url,
      );
      if (item == null) {
        throw StateError(
          context.tr('That URL is not an image, GIF or video file.'),
        );
      }
      await WallpapersStore.instance.addItem(item);
    });
  }

  Future<void> _addFromDownloads() async {
    final StudioRepository repo = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<StudioDownload> downloads = await repo.allDownloads();
    if (!mounted) return;
    final List<StudioDownload> candidates = [
      for (final StudioDownload download in downloads)
        if (wallpaperItemFromDownload(download) != null) download,
    ];
    final Set<int> selected = {};
    final bool? confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.75,
            child: Column(
              children: [
                ListTile(
                  title: Text(context.tr('Add from Downloads')),
                  subtitle: Text(context.tr('Images, GIF and video downloads')),
                  trailing: FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, true),
                    child: Text(context.tr('Add')),
                  ),
                ),
                Expanded(
                  child: candidates.isEmpty
                      ? Center(
                          child: Text(
                            context.tr('No image, GIF or video downloads yet.'),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(12),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 180,
                                mainAxisExtent: 190,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                          itemCount: candidates.length,
                          itemBuilder: (context, index) {
                            final StudioDownload download = candidates[index];
                            final int key =
                                download.id ?? download.title.hashCode;
                            final bool checked = selected.contains(key);
                            return InkWell(
                              onTap: () => setSheetState(() {
                                checked
                                    ? selected.remove(key)
                                    : selected.add(key);
                              }),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  _DownloadWallpaperThumb(download: download),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: ColoredBox(
                                      color: Colors.black54,
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(
                                          download.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: Icon(
                                      checked
                                          ? Icons.check_circle
                                          : Icons.circle_outlined,
                                      color: checked
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      for (final StudioDownload download in candidates) {
        final int key = download.id ?? download.title.hashCode;
        if (!selected.contains(key)) continue;
        final WallpaperItem? item = wallpaperItemFromDownload(download);
        if (item != null) await WallpapersStore.instance.addItem(item);
      }
    });
  }

  Future<void> _apply(WallpaperItem item, {bool live = false}) =>
      _run(() async {
        final WallpaperResult result = await WallpapersStore.instance.applyItem(
          item,
          live: live,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: Duration(seconds: result.success ? 4 : 7),
              content: Text(result.message),
            ),
          );
        }
        if (result.success) {
          await registerWallpaperRotationTask();
        }
      });

  Future<void> _preview(WallpaperItem item) async {
    final WallpapersState state = WallpapersStore.instance.state;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: Text(item.title)),
          body: Stack(
            fit: StackFit.expand,
            children: [
              _WallpaperPreview(item: item, fit: state.fit),
              if (state.dim > 0)
                ColoredBox(color: Colors.black.withValues(alpha: state.dim)),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        unawaited(_apply(item));
                      },
                      icon: const Icon(Icons.wallpaper),
                      label: Text(
                        context.tr(
                          item.isAnimated
                              ? 'Apply live wallpaper'
                              : 'Apply wallpaper',
                        ),
                      ),
                    ),
                    if (!item.isAnimated)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          unawaited(_apply(item, live: true));
                        },
                        icon: const Icon(Icons.live_tv_outlined),
                        label: Text(context.tr('Apply as live wallpaper')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _itemOptions(WallpaperItem item, WallpaperFolder? folder) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: Text(sheetContext.tr('Preview')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_preview(item));
                },
              ),
              ListTile(
                leading: const Icon(Icons.wallpaper),
                title: Text(sheetContext.tr('Apply wallpaper')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_apply(item));
                },
              ),
              ListTile(
                leading: const Icon(Icons.arrow_upward),
                title: Text(sheetContext.tr('Move earlier')),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await WallpapersStore.instance.moveItem(
                    item.id,
                    -1,
                    folderId: folder?.id,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.arrow_downward),
                title: Text(sheetContext.tr('Move later')),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await WallpapersStore.instance.moveItem(
                    item.id,
                    1,
                    folderId: folder?.id,
                  );
                },
              ),
              if (folder != null)
                ListTile(
                  leading: const Icon(Icons.folder_off_outlined),
                  title: Text(sheetContext.tr('Remove from folder')),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    await WallpapersStore.instance.removeItem(
                      item.id,
                      folderId: folder.id,
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(sheetContext.tr('Delete wallpaper')),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await WallpapersStore.instance.removeItem(item.id);
                },
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Wallpapers')),
          actions: [
            PopupMenuButton<String>(
              tooltip: context.tr('Add wallpaper'),
              onSelected: (value) {
                switch (value) {
                  case 'manual':
                    unawaited(_addManual());
                  case 'downloads':
                    unawaited(_addFromDownloads());
                  case 'url':
                    unawaited(_addUrl());
                  case 'folder':
                    unawaited(() async {
                      final String? name = await _textDialog(
                        title: 'New folder',
                        hint: 'Folder name',
                      );
                      if (name != null && name.isNotEmpty) {
                        await WallpapersStore.instance.createFolder(name);
                      }
                    }());
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'manual',
                  child: Text(context.tr('Add manually')),
                ),
                PopupMenuItem(
                  value: 'downloads',
                  child: Text(context.tr('Add from Downloads')),
                ),
                PopupMenuItem(
                  value: 'url',
                  child: Text(context.tr('Add wallpaper URL')),
                ),
                PopupMenuItem(
                  value: 'folder',
                  child: Text(context.tr('New folder')),
                ),
              ],
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      body: PlaybackBodyPadding(
        child: LimitedWidthLayout(
          child: ValueListenableBuilder<int>(
            valueListenable: WallpapersStore.instance.version,
            builder: (context, _, _) {
              final WallpapersState state = WallpapersStore.instance.state;
              final WallpaperFolder? folder = state.activeFolder;
              final List<WallpaperItem> items = state
                  .itemsIn(folder)
                  .where((item) => !hideNsfw || !item.nsfw)
                  .toList();
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: _CurrentWallpaper(
                      state: state,
                      busy: _busy,
                      onPreview: state.current == null
                          ? null
                          : () => _preview(state.current!),
                      onNext: () => _run(() async {
                        final ScaffoldMessengerState messenger =
                            ScaffoldMessenger.of(context);
                        final WallpaperResult? result = await WallpapersStore
                            .instance
                            .applyNext();
                        if (mounted && result != null) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(result.message)),
                          );
                        }
                      }),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _WallpaperSettings(
                      state: state,
                      onChanged: (change) => _run(() async {
                        await WallpapersStore.instance.update(change);
                        await registerWallpaperRotationTask();
                        if (WallpapersStore.instance.state.muzeiEnabled) {
                          await refreshMuzeiProvider();
                        }
                      }),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr('Folders'),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
                            tooltip: context.tr('New folder'),
                            onPressed: () async {
                              final String? name = await _textDialog(
                                title: 'New folder',
                                hint: 'Folder name',
                              );
                              if (name != null && name.isNotEmpty) {
                                await WallpapersStore.instance.createFolder(
                                  name,
                                );
                              }
                            },
                            icon: const Icon(Icons.create_new_folder_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 132,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: state.folders.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final WallpaperFolder candidate =
                              state.folders[index];
                          final bool active = candidate.id == folder?.id;
                          final WallpaperItem? cover = state
                              .itemsIn(candidate)
                              .firstOrNull;
                          return InkWell(
                            onTap: () => WallpapersStore.instance.update(
                              (state) =>
                                  state.copyWith(activeFolderId: candidate.id),
                            ),
                            onLongPress: () => _folderOptions(candidate),
                            child: Container(
                              width: 150,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: active
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context).dividerColor,
                                  width: active ? 3 : 1,
                                ),
                              ),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (cover != null)
                                    _WallpaperThumb(item: cover)
                                  else
                                    const ColoredBox(
                                      color: Colors.black12,
                                      child: Icon(Icons.folder_outlined),
                                    ),
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: ColoredBox(
                                      color: Colors.black54,
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Text(
                                          '${candidate.name} · ${candidate.itemIds.length}'
                                          '${active ? ' · ${context.tr('Active')}' : ''}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                      child: Text(
                        folder == null
                            ? context.tr('All wallpapers')
                            : folder.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  if (items.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          children: [
                            const Icon(Icons.wallpaper_outlined, size: 56),
                            const SizedBox(height: 12),
                            Text(
                              context.tr('No wallpapers in this folder yet.'),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.tr(
                                'Add from a post menu, Downloads, a file or a URL.',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 220,
                              mainAxisExtent: 240,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                            ),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final WallpaperItem item = items[index];
                          return InkWell(
                            onTap: () => _preview(item),
                            onLongPress: () => _itemOptions(item, folder),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                _WallpaperThumb(item: item),
                                if (item.id == state.currentItemId)
                                  Positioned(
                                    top: 6,
                                    left: 6,
                                    child: Chip(
                                      label: Text(context.tr('Current')),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ),
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: IconButton.filledTonal(
                                    tooltip: context.tr('Wallpaper options'),
                                    onPressed: () => _itemOptions(item, folder),
                                    icon: const Icon(Icons.more_vert),
                                  ),
                                ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: ColoredBox(
                                    color: Colors.black54,
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: Text(
                                        '${item.title}\n${item.kind.name} · ${item.sourceKind.name}',
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  if (state.history.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                context.tr('History'),
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            TextButton(
                              onPressed: WallpapersStore.instance.clearHistory,
                              child: Text(context.tr('Clear history')),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: state.history.length,
                      itemBuilder: (context, index) {
                        final WallpaperHistoryEntry entry =
                            state.history[index];
                        final WallpaperItem? item = state.itemById(
                          entry.itemId,
                        );
                        if (item == null) return const SizedBox.shrink();
                        return ListTile(
                          leading: SizedBox(
                            width: 56,
                            height: 56,
                            child: _WallpaperThumb(item: item),
                          ),
                          title: Text(item.title),
                          subtitle: Text(
                            '${entry.appliedAt} · ${entry.target.name}'
                            '${entry.live ? ' · live' : ''}',
                          ),
                          trailing: IconButton(
                            tooltip: context.tr('Apply again'),
                            onPressed: () => _apply(item, live: entry.live),
                            icon: const Icon(Icons.replay),
                          ),
                          onTap: () => _preview(item),
                        );
                      },
                    ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 32)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _folderOptions(
    WallpaperFolder folder,
  ) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: Text(sheetContext.tr('Make active folder')),
            onTap: () async {
              Navigator.pop(sheetContext);
              await WallpapersStore.instance.update(
                (state) => state.copyWith(activeFolderId: folder.id),
              );
              await registerWallpaperRotationTask();
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: Text(sheetContext.tr('Rename folder')),
            onTap: () async {
              Navigator.pop(sheetContext);
              final String? name = await _textDialog(
                title: 'Rename folder',
                initial: folder.name,
              );
              if (name != null && name.isNotEmpty) {
                await WallpapersStore.instance.renameFolder(folder.id, name);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: Text(sheetContext.tr('Delete folder')),
            subtitle: Text(sheetContext.tr('Wallpapers stay in the library.')),
            onTap: () async {
              Navigator.pop(sheetContext);
              await WallpapersStore.instance.deleteFolder(folder.id);
              await registerWallpaperRotationTask();
            },
          ),
        ],
      ),
    ),
  );
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
  T? get lastOrNull => isEmpty ? null : last;
}

class _CurrentWallpaper extends StatelessWidget {
  const _CurrentWallpaper({
    required this.state,
    required this.busy,
    required this.onPreview,
    required this.onNext,
  });

  final WallpapersState state;
  final bool busy;
  final VoidCallback? onPreview;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final WallpaperItem? current = state.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 220,
              child: current == null
                  ? const ColoredBox(
                      color: Colors.black12,
                      child: Center(
                        child: Icon(Icons.wallpaper_outlined, size: 64),
                      ),
                    )
                  : InkWell(
                      onTap: onPreview,
                      child: _WallpaperPreview(item: current, fit: state.fit),
                    ),
            ),
            ListTile(
              title: Text(
                current == null
                    ? context.tr('No current wallpaper yet')
                    : '${context.tr('Current')}: ${current.title}',
              ),
              subtitle: Text(
                state.activeFolder == null
                    ? context.tr('No active folder')
                    : '${context.tr('Active folder')}: ${state.activeFolder!.name}',
              ),
              trailing: FilledButton.icon(
                onPressed: busy ? null : onNext,
                icon: const Icon(Icons.skip_next),
                label: Text(context.tr('Next')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WallpaperSettings extends StatelessWidget {
  const _WallpaperSettings({required this.state, required this.onChanged});

  final WallpapersState state;
  final ValueChanged<WallpapersState Function(WallpapersState)> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('Rotation and appearance'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Autoplay rotation')),
                subtitle: Text(
                  context.tr(
                    'Advance the active folder automatically. Short intervals run while FluffyHoofs is open; Android background work is limited by the system to at least 15 minutes.',
                  ),
                ),
                value: state.autoplay,
                onChanged: (value) =>
                    onChanged((state) => state.copyWith(autoplay: value)),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  DropdownButton<int>(
                    value:
                        wallpaperRotationIntervalSeconds.contains(
                          state.intervalSeconds,
                        )
                        ? state.intervalSeconds
                        : null,
                    hint: Text(
                      wallpaperIntervalLabel(
                        state.intervalSeconds,
                        spanish: context.isSpanish,
                      ),
                    ),
                    items: [
                      for (final int seconds
                          in wallpaperRotationIntervalSeconds)
                        DropdownMenuItem(
                          value: seconds,
                          child: Text(
                            wallpaperIntervalLabel(
                              seconds,
                              spanish: context.isSpanish,
                            ),
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        onChanged(
                          (state) => state.copyWith(intervalSeconds: value),
                        );
                      }
                    },
                  ),
                  SegmentedButton<WallpaperOrder>(
                    segments: [
                      ButtonSegment(
                        value: WallpaperOrder.sequential,
                        label: Text(context.tr('In order')),
                        icon: const Icon(Icons.format_list_numbered),
                      ),
                      ButtonSegment(
                        value: WallpaperOrder.shuffle,
                        label: Text(context.tr('Shuffle')),
                        icon: const Icon(Icons.shuffle),
                      ),
                    ],
                    selected: {state.order},
                    onSelectionChanged: (values) => onChanged(
                      (state) => state.copyWith(
                        order: values.first,
                        shuffleSeed: DateTime.now().millisecondsSinceEpoch,
                      ),
                    ),
                  ),
                  SegmentedButton<WallpaperTarget>(
                    segments: [
                      ButtonSegment(
                        value: WallpaperTarget.home,
                        label: Text(context.tr('Home')),
                      ),
                      ButtonSegment(
                        value: WallpaperTarget.lock,
                        label: Text(context.tr('Lock')),
                      ),
                      ButtonSegment(
                        value: WallpaperTarget.both,
                        label: Text(context.tr('Both')),
                      ),
                    ],
                    selected: {state.target},
                    onSelectionChanged: (values) => onChanged(
                      (state) => state.copyWith(target: values.first),
                    ),
                  ),
                  SegmentedButton<WallpaperFit>(
                    segments: [
                      ButtonSegment(
                        value: WallpaperFit.cover,
                        label: Text(context.tr('Crop to fill')),
                      ),
                      ButtonSegment(
                        value: WallpaperFit.contain,
                        label: Text(context.tr('Fit whole image')),
                      ),
                    ],
                    selected: {state.fit},
                    onSelectionChanged: (values) =>
                        onChanged((state) => state.copyWith(fit: values.first)),
                  ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Blur')),
                subtitle: Slider(
                  value: state.blur,
                  onChanged: (value) =>
                      onChanged((state) => state.copyWith(blur: value)),
                ),
                trailing: Text('${(state.blur * 100).round()}%'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Dim')),
                subtitle: Slider(
                  value: state.dim,
                  max: 0.85,
                  onChanged: (value) =>
                      onChanged((state) => state.copyWith(dim: value)),
                ),
                trailing: Text('${(state.dim * 100).round()}%'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Muzei provider (optional)')),
                subtitle: Text(
                  context.tr(
                    'Publish active-folder still images to Muzei. Muzei controls its own order and advance; GIF/video use FluffyHoofs live wallpaper.',
                  ),
                ),
                value: state.muzeiEnabled,
                onChanged: (value) =>
                    onChanged((state) => state.copyWith(muzeiEnabled: value)),
              ),
              if (Platform.isAndroid) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.tr(
                      'Muzei is the recommended wallpaper manager to use with FluffyHoofs.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (String label, String url) in muzeiLinks)
                        OutlinedButton.icon(
                          onPressed: () => urls.launchUrl(
                            Uri.parse(url),
                            mode: urls.LaunchMode.externalApplication,
                          ),
                          icon: Icon(switch (label) {
                            'GitHub' => Icons.code,
                            'Google Play' => Icons.play_arrow,
                            _ => Icons.android,
                          }, size: 16),
                          label: Text(label),
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const Divider(),
              Text(
                context.tr(
                  'Limits: Android stills can target home, lock or both. Live GIF/video asks Android to confirm and the picker chooses home/lock; it is muted, loops and pauses when not visible to save battery. Desktop sets a still background (blur/dim baked in; fit is the desktop setting) and rotates while FluffyHoofs runs; animated desktop wallpapers need a per-desktop helper.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WallpaperThumb extends StatelessWidget {
  const _WallpaperThumb({required this.item});

  final WallpaperItem item;

  @override
  Widget build(BuildContext context) {
    final String source = item.previewSource;
    final Widget image = _wallpaperImage(source, BoxFit.cover);
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (item.isAnimated)
          const Positioned(
            top: 6,
            left: 6,
            child: Icon(Icons.play_circle_fill, color: Colors.white),
          ),
      ],
    );
  }
}

class _WallpaperPreview extends StatelessWidget {
  const _WallpaperPreview({required this.item, required this.fit});

  final WallpaperItem item;
  final WallpaperFit fit;

  @override
  Widget build(BuildContext context) {
    final BoxFit boxFit = fit == WallpaperFit.cover
        ? BoxFit.cover
        : BoxFit.contain;
    if (item.kind == WallpaperMediaKind.video) {
      return Stack(
        fit: StackFit.expand,
        children: [
          _wallpaperImage(item.previewSource, boxFit),
          const Center(
            child: Icon(Icons.play_circle_fill, size: 72, color: Colors.white),
          ),
        ],
      );
    }
    return _wallpaperImage(
      item.filePath.isNotEmpty ? item.filePath : item.previewSource,
      boxFit,
    );
  }
}

Widget _wallpaperImage(String source, BoxFit fit) {
  if (source.startsWith('content://')) {
    return FutureBuilder(
      future: postSafImageBytes(source),
      builder: (context, snapshot) => snapshot.hasData
          ? Image.memory(snapshot.data!, fit: fit)
          : const ColoredBox(
              color: Colors.black12,
              child: Center(child: Icon(Icons.wallpaper_outlined)),
            ),
    );
  }
  if (source.startsWith('http')) {
    return CachedNetworkImage(
      imageUrl: source,
      fit: fit,
      errorWidget: (_, _, _) => const ColoredBox(
        color: Colors.black12,
        child: Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  }
  if (source.isNotEmpty && File(source).existsSync()) {
    return Image.file(
      File(source),
      fit: fit,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: Colors.black12,
        child: Center(child: Icon(Icons.broken_image_outlined)),
      ),
    );
  }
  return const ColoredBox(
    color: Colors.black12,
    child: Center(child: Icon(Icons.wallpaper_outlined)),
  );
}

class _DownloadWallpaperThumb extends StatelessWidget {
  const _DownloadWallpaperThumb({required this.download});

  final StudioDownload download;

  @override
  Widget build(BuildContext context) {
    final WallpaperItem? item = wallpaperItemFromDownload(download);
    return item == null
        ? const ColoredBox(color: Colors.black12)
        : _WallpaperThumb(item: item);
  }
}

/// Add a Gallery post to Wallpapers from its menu.
Future<void> addPostToWallpapers(
  BuildContext context,
  Post post, {
  required String host,
  required String postUrl,
}) async {
  final WallpaperItem? item = wallpaperItemFromPost(
    post,
    host: host,
    postUrl: postUrl,
  );
  if (item == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('This post is not an image, GIF or video wallpaper.'),
          ),
        ),
      );
    }
    return;
  }
  try {
    await WallpapersStore.instance.addItem(item);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Added to Wallpapers'))),
      );
    }
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${context.tr('Wallpapers')}: $error')),
      );
    }
  }
}
