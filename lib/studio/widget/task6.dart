import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Task 6 (Okami 2026-12-12, §175): Resources catalogue +
/// the shared Attach File section. Useful Sites lives in
/// useful_pages.dart and shares the import dialog below.

Task6Repository _repo(BuildContext c) =>
    Task6Repository(database: c.read<AppStorage>().sqlite);

IconData resourceKindIcon(ResourceKind kind) => switch (kind) {
  ResourceKind.tool => Icons.build,
  ResourceKind.app => Icons.apps,
  ResourceKind.game => Icons.sports_esports,
  ResourceKind.download => Icons.download,
  ResourceKind.extension => Icons.extension,
  ResourceKind.mod => Icons.handyman,
  ResourceKind.other => Icons.inventory_2,
};

/// Paste-a-list import dialog shared by Useful Sites and
/// Resources: JSON or plain text lines. [onImport] parses and
/// stores, returning the message to show (added/skipped).
Future<bool> showTask6ImportDialog(
  BuildContext context, {
  required String title,
  required String hint,
  required Future<String> Function(String text) onImport,
}) async {
  final TextEditingController controller = TextEditingController();
  final bool? done = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(hint, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 10,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                hintText: context.tr('Paste the list here'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () async {
            final String message = await onImport(controller.text);
            if (!context.mounted) return;
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(message)));
            Navigator.of(context).pop(true);
          },
          child: Text(context.tr('Import')),
        ),
      ],
    ),
  );
  controller.dispose();
  return done ?? false;
}

// ---------------------------------------------------------------------
// Attach File (shared)
// ---------------------------------------------------------------------

/// The shared Attach File section (§175): the same widget in
/// references, journals, characters, resources and
/// stories/fanfics. Android/iOS copy the picked file into the
/// app's `studio_attachments` folder after a warning (a picked
/// path may not stay readable there); desktop links the
/// original in place. Removing never deletes the original —
/// only the app's own copy. A missing file offers Relink.
class AttachmentSection extends StatefulWidget {
  const AttachmentSection({
    super.key,
    required this.ownerKind,
    required this.ownerId,
  });

  final String ownerKind;
  final String ownerId;

  @override
  State<AttachmentSection> createState() => _AttachmentSectionState();
}

class _AttachmentSectionState extends State<AttachmentSection> {
  late final Task6Repository _repository = _repo(context);
  late Future<List<StudioAttachment>> _future = _load();

  Future<List<StudioAttachment>> _load() =>
      _repository.attachmentsFor(widget.ownerKind, widget.ownerId);

  @override
  void initState() {
    super.initState();
    Task6Repository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    Task6Repository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  bool get _copies => Platform.isAndroid || Platform.isIOS;

  Future<Directory> _attachmentsDir() async => Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      AttachmentFiles.folderName,
    ),
  );

  /// Picks one file and stores it per platform. Returns the
  /// stored (name, path, originalPath, mode, size), or null
  /// when cancelled / unreadable (the reason is shown).
  Future<
    ({
      String name,
      String path,
      String original,
      AttachmentMode mode,
      int size,
    })?
  >
  _pickAndStore() async {
    if (_copies) {
      // Warning BEFORE copying, as agreed: the copy lives in
      // the app and uses its storage; the original is untouched.
      final bool? go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.tr('Attach file')),
          content: Text(
            context.tr(
              'On this device the file will be copied into the app (studio_attachments) so it stays available. The copy uses app storage; your original file is not changed or deleted.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Pick file')),
            ),
          ],
        ),
      );
      if (go != true || !mounted) return null;
    }
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Attach file',
        // Bytes as fallback: on Android the picker may return
        // a content URI with no path (same as References).
        withData: _copies,
      );
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick a file: $e')));
      }
      return null;
    }
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked == null || !mounted) return null;
    final AttachmentMode mode = AttachmentFiles.modeFor(isAndroid: _copies);
    if (mode == AttachmentMode.linked) {
      if (picked.path == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('That file has no path to link. Try another file.'),
            ),
          ),
        );
        return null;
      }
      return (
        name: picked.name,
        path: picked.path!,
        original: picked.path!,
        mode: mode,
        size: picked.size,
      );
    }
    final Directory dir = await _attachmentsDir();
    await dir.create(recursive: true);
    final File dest = File(
      p.join(dir.path, AttachmentFiles.uniqueName(dir, picked.name)),
    );
    if (picked.path != null) {
      await File(picked.path!).copy(dest.path);
    } else if (picked.bytes != null) {
      await dest.writeAsBytes(picked.bytes!);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'That file could not be read. Try another file or another app.',
              ),
            ),
          ),
        );
      }
      return null;
    }
    return (
      name: picked.name,
      path: dest.path,
      original: picked.path ?? '',
      mode: mode,
      size: await dest.length(),
    );
  }

  Future<void> _attach() async {
    final stored = await _pickAndStore();
    if (stored == null) return;
    await _repository.addAttachment(
      StudioAttachment(
        ownerKind: widget.ownerKind,
        ownerId: widget.ownerId,
        name: stored.name,
        path: stored.path,
        originalPath: stored.original,
        mode: stored.mode,
        sizeBytes: stored.size,
      ),
    );
  }

  Future<void> _relink(StudioAttachment attachment) async {
    final stored = await _pickAndStore();
    if (stored == null) return;
    await _repository.relinkAttachment(
      attachment,
      name: stored.name,
      path: stored.path,
      originalPath: stored.original,
      mode: stored.mode,
      sizeBytes: stored.size,
    );
    // The old copy is the app's own; drop it so relinks do not
    // pile up orphans. A linked original is never deleted.
    if (attachment.path != stored.path) {
      await AttachmentFiles.deleteOwnCopy(attachment, await _attachmentsDir());
    }
  }

  Future<void> _remove(StudioAttachment attachment) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove "${attachment.name}"?'),
        content: Text(
          attachment.mode == AttachmentMode.copied
              ? 'The copy inside the app is deleted. Your '
                    'original file is never deleted.'
              : 'Only the link is removed. The original file '
                    'is never deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Remove')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _repository.removeAttachment(attachment.id!);
    await AttachmentFiles.deleteOwnCopy(attachment, await _attachmentsDir());
  }

  Future<void> _open(StudioAttachment attachment) async {
    if (!attachment.exists) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('This file is missing — relink or remove it.'),
          ),
        ),
      );
      return;
    }
    if (isPdfPath(attachment.path)) {
      await openPdfViewer(
        context,
        file: File(attachment.path),
        title: attachment.name,
      );
      return;
    }
    final OpenResult result = await OpenFilex.open(attachment.path);
    if (result.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: ${result.message}')),
      );
    }
  }

  static const Set<String> _imageExts = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  };
  static const Set<String> _videoExts = {
    'mp4',
    'webm',
    'mov',
    'm4v',
    'mkv',
    'avi',
  };
  static const Set<String> _audioExts = {
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
  };
  static const Set<String> _textExts = {
    'txt',
    'md',
    'json',
    'csv',
    'log',
    'xml',
    'html',
    'htm',
    'yaml',
    'yml',
    'ini',
    'srt',
  };

  /// Tap opens media in the shared Gallery viewer; documents
  /// and other files keep the external opener (§282).
  Future<void> _openPreview(StudioAttachment a) async {
    if (!a.exists) {
      await _open(a);
      return;
    }
    final String ext = a.extension;
    if (_imageExts.contains(ext) ||
        _videoExts.contains(ext) ||
        _audioExts.contains(ext)) {
      await openMediaViewer(context, file: File(a.path), title: a.name);
      return;
    }
    await _open(a);
  }

  String _textSnippet(StudioAttachment a) {
    try {
      final RandomAccessFile raf = File(a.path).openSync();
      try {
        final List<int> bytes = raf.readSync(2048);
        return utf8.decode(bytes, allowMalformed: true).trim();
      } finally {
        raf.closeSync();
      }
    } on Object {
      return '';
    }
  }

  Widget _attachmentPreview(StudioAttachment a) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    if (!a.exists) {
      return ColoredBox(
        color: colors.surfaceContainerHighest,
        child: const Center(child: Icon(Icons.broken_image_outlined, size: 44)),
      );
    }
    final String ext = a.extension;
    if (_imageExts.contains(ext)) {
      return Image.file(
        File(a.path),
        fit: BoxFit.cover,
        cacheWidth: 480,
        errorBuilder: (context, error, stackTrace) => ColoredBox(
          color: colors.surfaceContainerHighest,
          child: const Center(
            child: Icon(Icons.image_not_supported_outlined, size: 44),
          ),
        ),
      );
    }
    if (_textExts.contains(ext)) {
      final String snippet = _textSnippet(a);
      if (snippet.isNotEmpty) {
        return ColoredBox(
          color: colors.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              snippet,
              maxLines: 7,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, height: 1.25),
            ),
          ),
        );
      }
    }
    final IconData icon = _videoExts.contains(ext)
        ? Icons.play_circle_outline
        : _audioExts.contains(ext)
        ? Icons.music_note
        : ext == 'pdf' || ext == 'epub'
        ? Icons.menu_book_outlined
        : _textExts.contains(ext)
        ? Icons.description_outlined
        : Icons.insert_drive_file_outlined;
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(child: Icon(icon, size: 52)),
    );
  }

  Widget _attachmentTile(StudioAttachment a) {
    final String meta = [
      if (!a.exists) 'Missing file',
      if (a.mode == AttachmentMode.copied) 'Copy in app' else 'Linked original',
      if (_sizeLabel(a.sizeBytes).isNotEmpty) _sizeLabel(a.sizeBytes),
    ].join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => _openPreview(a),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _attachmentPreview(a),
                  if (a.extension.isNotEmpty)
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Chip(
                        label: Text(a.extension.toUpperCase()),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 2, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: context.tr('Attachment actions'),
                    onSelected: (action) {
                      switch (action) {
                        case 'open':
                          _openPreview(a);
                        case 'relink':
                          _relink(a);
                        case 'remove':
                          _remove(a);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'open',
                        child: Text(context.tr('Open')),
                      ),
                      PopupMenuItem(
                        value: 'relink',
                        child: Text(context.tr('Relink…')),
                      ),
                      PopupMenuItem(
                        value: 'remove',
                        child: Text(context.tr('Remove')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Attached files'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _attach,
              icon: const Icon(Icons.attach_file),
              label: Text(context.tr('Attach file')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<StudioAttachment>>(
          future: _future,
          builder: (context, snapshot) {
            final List<StudioAttachment> items = snapshot.data ?? const [];
            if (items.isEmpty) {
              return Text(context.tr('No files attached yet.'));
            }
            // §282 (Okami 2026-12-13): attachments are content,
            // not a list — grid tiles with a real preview
            // (image thumbnail, text snippet, type icon).
            return LayoutBuilder(
              builder: (context, constraints) {
                final int columns = constraints.maxWidth > 720
                    ? 4
                    : constraints.maxWidth > 460
                    ? 3
                    : 2;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    mainAxisExtent: 216,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) =>
                      _attachmentTile(items[index]),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Resources
// ---------------------------------------------------------------------

/// The Resources catalogue (§175): apps, games, download pages,
/// extensions and mods, categorized, tagged and searchable,
/// added by hand or imported from a pasted JSON/text list.
class ResourcesPage extends StatefulWidget {
  const ResourcesPage({super.key});

  @override
  State<ResourcesPage> createState() => _ResourcesPageState();
}

class _ResourcesPageState extends State<ResourcesPage> {
  late final Task6Repository _repository = _repo(context);
  late Future<List<StudioResource>> _future = _load();

  bool _seedStarted1269 = false;

  Future<List<StudioResource>> _load() async {
    await ensureUsefulSeed372(_repository.database);
    await ensureUsefulSeed1187(_repository.database);
    await ensureBronyMusicianDatabase1420(_repository.database);
    await ensureBronyMusicianDirectory1422(_repository.database);
    await ensureAwoominatiRecords1423(_repository.database);
    await ensureFurryFandomNews1430(_repository.database);
    // §1269 (Okami 2026-12-31 01:18 CST: «Se trabo la
    // version de pc al abrirla»): network directory seeds
    // (GoFurry games + eight categories, FurryGuides) run
    // behind the page, single-flight in useful_seed.dart,
    // never blocking first paint on 14 sequential fetches.
    // Stored resources paint now; one refresh lands the
    // seeded entries when the legs finish.
    if (!_seedStarted1269) {
      _seedStarted1269 = true;
      unawaited(
        Future<void>(() async {
          try {
            await ensureGoFurryGames1264(_repository.database);
            await ensureDirectoryLinks1264(_repository.database);
          } on Object catch (_) {
            // Seed legs log their own outcome; page stays.
          } finally {
            if (mounted) _refresh();
          }
        }),
      );
    }
    return _repository.allResources();
  }

  final TextEditingController _search = TextEditingController();
  ResourceKind? _kind;

  @override
  void initState() {
    super.initState();
    Task6Repository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    Task6Repository.version.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
  }

  Future<void> _import() async {
    await showTask6ImportDialog(
      context,
      title: context.tr('Import resources'),
      hint:
          'Paste a JSON list (title/name, url, kind/type: app, '
          'game, download, extension, mod; category, tags, '
          'platform, version, author…) or one resource per '
          'line: Title | url | category | tags.',
      onImport: (text) async {
        final parsed = parseResourcesImport(text);
        final result = await _repository.importResources(parsed.resources);
        return 'Imported ${result.added} resource(s), '
            'updated ${result.updated}; '
            '${parsed.skipped} skipped (unreadable).';
      },
    );
  }

  Future<void> _edit(StudioResource? resource) async {
    final StudioResource? saved = await showDialog<StudioResource>(
      context: context,
      builder: (context) => _ResourceEditDialog(resource: resource),
    );
    if (saved != null) await _repository.saveResource(saved);
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Resources')),
          actions: [
            IconButton(
              icon: const Icon(Icons.playlist_add),
              tooltip: context.tr('Import list'),
              onPressed: _import,
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('Add a resource'),
              onPressed: () => _edit(null),
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) => FutureBuilder<List<StudioResource>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            if (snapshot.hasError) {
              return IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text(context.tr('Failed to load the resources')),
              );
            }
            final List<StudioResource> all = (snapshot.data ?? const [])
                .where((r) => !hideNsfw || !r.nsfw)
                .toList();
            final List<StudioResource> visible = all
                .where(
                  (r) =>
                      (_kind == null || r.kind == _kind) &&
                      r.matches(_search.text),
                )
                .toList();
            return Padding(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'Search resources',
                      hintText: context.tr('Title, tag, platform, author…'),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  CategorySegmentedButton<ResourceKind?>(
                    segments: [
                      (
                        value: null,
                        label: context.tr('All'),
                        icon: Icons.select_all,
                      ),
                      for (final ResourceKind kind in ResourceKind.values)
                        (
                          value: kind,
                          label: kind.label,
                          icon: resourceKindIcon(kind),
                        ),
                    ],
                    selected: _kind,
                    onChanged: (value) => setState(() => _kind = value),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: visible.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.inventory_2, size: 48),
                                  const SizedBox(height: 16),
                                  Text(
                                    all.isEmpty
                                        ? 'No resources yet'
                                        : 'Nothing matches',
                                    style: const TextStyle(fontSize: 20),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    context.tr(
                                      'Catalogue apps, games, download pages, extensions and mods — by hand or importing a list.',
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: () => _edit(null),
                                    icon: const Icon(Icons.add),
                                    label: Text(context.tr('Add a resource')),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : GridView.builder(
                            padding: EdgeInsets.zero,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 0.75,
                                ),
                            itemCount: visible.length,
                            itemBuilder: (context, index) =>
                                _card(visible[index]),
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _card(StudioResource r) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => ResourceDetailPage(resource: r),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                // §1275: a game cover fills the tile; it is
                // not a 64px icon centered in empty space.
                child: r.coverFillsCard1275
                    ? SizedBox.expand(
                        child: CoverImage(
                          image: r.iconImage!,
                          interactive: false,
                          fit: BoxFit.cover,
                        ),
                      )
                    : Center(
                        // §601: chosen icon (file / URL / post)
                        // wins; none keeps the automatic favicon.
                        child: r.iconImage == null
                            ? SiteLinkFavicon(
                                url: r.url,
                                size: 64,
                                fallbackIcon: resourceKindIcon(r.kind),
                                fallbackSize: 48,
                              )
                            : SizedBox(
                                width: 64,
                                height: 64,
                                child: CoverImage(
                                  image: r.iconImage!,
                                  interactive: false,
                                  fit: BoxFit.contain,
                                ),
                              ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.title,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      r.kind.label,
                      if (r.category.isNotEmpty) r.category,
                      if (r.platform.isNotEmpty) r.platform,
                      if (r.version.isNotEmpty) r.version,
                      r.audience.label,
                      if (r.nsfw) 'NSFW',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (r.tags.isNotEmpty)
                    Text(
                      r.tags.map((t) => '#$t').join(' '),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

/// One resource in full: every field, open/edit/delete, and
/// its attached files.
class ResourceDetailPage extends StatefulWidget {
  const ResourceDetailPage({super.key, required this.resource});

  final StudioResource resource;

  @override
  State<ResourceDetailPage> createState() => _ResourceDetailPageState();
}

class _ResourceDetailPageState extends State<ResourceDetailPage> {
  late StudioResource _resource = widget.resource;

  Future<void> _edit() async {
    final StudioResource? saved = await showDialog<StudioResource>(
      context: context,
      builder: (context) => _ResourceEditDialog(resource: _resource),
    );
    if (saved == null || !mounted) return;
    await _repo(context).saveResource(saved);
    setState(() => _resource = saved);
  }

  Future<void> _delete() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${_resource.title}"?'),
        content: Text(
          context.tr(
            'The catalogue entry is deleted. Attached files keep their rows until removed from a detail page; originals are never deleted.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _repo(context).deleteResource(_resource.id!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final StudioResource r = _resource;
    final List<(String, String)> fields = [
      ('Kind', r.kind.label),
      if (r.category.isNotEmpty) ('Category', r.category),
      if (r.platform.isNotEmpty) ('Platform', r.platform),
      if (r.version.isNotEmpty) ('Version', r.version),
      if (r.author.isNotEmpty) ('Author', r.author),
      if (r.license.isNotEmpty) ('License', r.license),
      if (r.price.isNotEmpty) ('Price', r.price),
      if (r.url.isNotEmpty) ('URL', r.url),
    ];
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(r.title),
          actions: [
            if (r.url.isNotEmpty)
              IconButton(
                // §1293: same open-in-browser button as the
                // other sections (Feeds/Stories/Notes).
                icon: const Icon(Icons.open_in_browser),
                tooltip: context.tr('Open in browser'),
                onPressed: () => launch(r.url),
              ),
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: context.tr('Edit resource'),
              onPressed: _edit,
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: context.tr('Delete resource'),
              onPressed: _delete,
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          children: [
            // §1275: game cover full width in the detail too,
            // never only the 40px header icon.
            if (r.coverFillsCard1275) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: CoverImage(
                    image: r.iconImage!,
                    interactive: false,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                if (r.iconImage == null)
                  SiteLinkFavicon(
                    url: r.url,
                    size: 40,
                    fallbackIcon: resourceKindIcon(r.kind),
                  )
                else
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: CoverImage(
                      image: r.iconImage!,
                      interactive: false,
                      fit: BoxFit.contain,
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    r.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (r.nsfw) const Chip(label: Text('NSFW')),
              ],
            ),
            if (r.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(r.description),
            ],
            if (r.tags.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final String tag in r.tags)
                    Chip(
                      label: Text('#$tag'),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  for (final (String label, String value) in fields)
                    if (label == 'URL')
                      // §1293: the URL itself is clickable,
                      // accent + underline like hyperlinks
                      // elsewhere in the app.
                      ListTile(
                        title: Text(label),
                        subtitle: Text(
                          value,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                        trailing: const Icon(Icons.open_in_browser),
                        onTap: () => launch(value),
                      )
                    else
                      ListTile(title: Text(label), subtitle: Text(value)),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (r.id != null)
              AttachmentSection(
                ownerKind: AttachmentOwner.resource,
                ownerId: '${r.id}',
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _ResourceEditDialog extends StatefulWidget {
  const _ResourceEditDialog({required this.resource});

  final StudioResource? resource;

  @override
  State<_ResourceEditDialog> createState() => _ResourceEditDialogState();
}

class _ResourceEditDialogState extends State<_ResourceEditDialog> {
  late final Map<String, TextEditingController> _c = {
    'title': TextEditingController(text: widget.resource?.title),
    'url': TextEditingController(text: widget.resource?.url),
    'description': TextEditingController(text: widget.resource?.description),
    'category': TextEditingController(text: widget.resource?.category),
    'tags': TextEditingController(
      text: (widget.resource?.tags ?? const []).join(', '),
    ),
    'platform': TextEditingController(text: widget.resource?.platform),
    'version': TextEditingController(text: widget.resource?.version),
    'author': TextEditingController(text: widget.resource?.author),
    'license': TextEditingController(text: widget.resource?.license),
    'price': TextEditingController(text: widget.resource?.price),
  };
  late ResourceKind _kind = widget.resource?.kind ?? ResourceKind.other;

  /// §601: icon from file, image URL or post link — the
  /// shared cover picker, with preview and Remove.
  late NoteImage? _icon = widget.resource?.iconImage;
  late bool _nsfw = widget.resource?.nsfw ?? false;
  late UsefulAudience _audience =
      widget.resource?.audience ?? UsefulAudience.general;
  String? _error;

  @override
  void dispose() {
    for (final TextEditingController c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(String key, String label, {String? hint, int maxLines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: _c[key],
          maxLines: maxLines,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      );

  void _save() {
    final String title = _c['title']!.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'A title is needed.');
      return;
    }
    final String rawUrl = _c['url']!.text.trim();
    final String? url = rawUrl.isEmpty ? '' : normalizeImportedUrl(rawUrl);
    if (url == null) {
      setState(() => _error = 'That URL does not look valid.');
      return;
    }
    Navigator.of(context).pop(
      StudioResource(
        id: widget.resource?.id,
        kind: _kind,
        title: title,
        url: url,
        description: _c['description']!.text.trim(),
        category: _c['category']!.text.trim(),
        tags: parseTagList(_c['tags']!.text),
        platform: _c['platform']!.text.trim(),
        version: _c['version']!.text.trim(),
        author: _c['author']!.text.trim(),
        license: _c['license']!.text.trim(),
        price: _c['price']!.text.trim(),
        imageUrl: encodeNoteImageField(_icon),
        nsfw: _nsfw,
        audience: _audience,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.resource == null ? 'Add a resource' : 'Edit resource'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field('title', 'Title', hint: 'Krita'),
              DropdownButtonFormField<ResourceKind>(
                initialValue: _kind,
                decoration: const InputDecoration(
                  labelText: 'Kind',
                  border: OutlineInputBorder(),
                ),
                items: ResourceKind.values
                    .map(
                      (k) => DropdownMenuItem(value: k, child: Text(k.label)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _kind = value);
                },
              ),
              const SizedBox(height: 12),
              _field('url', 'URL / download page'),
              _field('category', 'Category', hint: 'Drawing, Fursuit…'),
              _field('tags', 'Tags', hint: 'comma, separated'),
              _field('description', 'Description', maxLines: 3),
              _field('platform', 'Platform', hint: 'Android, Windows, Web…'),
              _field('version', 'Version'),
              _field('author', 'Author / developer'),
              _field('license', 'License', hint: 'GPL, Freeware…'),
              _field('price', 'Price', hint: r'Free, $10…'),
              CoverImageField(
                cover: _icon,
                label: 'Image / icon',
                onChanged: (icon) => setState(() => _icon = icon),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<UsefulAudience>(
                initialValue: _audience,
                decoration: const InputDecoration(
                  labelText: 'Audience',
                  border: OutlineInputBorder(),
                ),
                items: UsefulAudience.values
                    .map(
                      (a) => DropdownMenuItem(value: a, child: Text(a.label)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _audience = value);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Checkbox(
                    value: _nsfw,
                    onChanged: (v) => setState(() => _nsfw = v ?? false),
                  ),
                  const Text('NSFW'),
                ],
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}
