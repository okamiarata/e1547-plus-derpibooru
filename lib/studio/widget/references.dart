import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:open_filex/open_filex.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pure filter for the reference library, kept testable outside
/// the widget: [workId] selects one linked work, [categoryValue]
/// one tag/custom category value, [medium] one medium (null = all
/// media — unset references show under All only), [query] matches
/// title, note, path and category value (every word must match).
List<StudioReference> filterReferences(
  List<StudioReference> references, {
  int? workId,
  String? categoryValue,
  StudioMedium? medium,
  String query = '',
}) {
  final String q = query.trim().toLowerCase();
  return references.where((reference) {
    if (workId != null && reference.workId != workId) {
      return false;
    }
    if (categoryValue != null && reference.categoryValue != categoryValue) {
      return false;
    }
    if (!studioMediumMatches(medium, reference.medium)) {
      return false;
    }
    if (q.isEmpty) return true;
    final String haystack = [
      reference.title,
      reference.note,
      reference.path,
      reference.categoryValue,
    ].join(' ').toLowerCase();
    return q.split(RegExp(r'\s+')).every((word) => haystack.contains(word));
  }).toList();
}

/// The category a reference editor starts in: the stored
/// category of an existing reference, the preset work when opened
/// from a work detail page, else Custom — an unlinked new
/// reference has no work to file under.
StudioReferenceCategory initialReferenceCategory({
  StudioReference? reference,
  int? workId,
  String? creatorItemKey,
}) {
  if (reference != null) return reference.categoryType;
  if (creatorItemKey != null && creatorItemKey.isNotEmpty) {
    return StudioReferenceCategory.creator;
  }
  if (workId != null) return StudioReferenceCategory.work;
  return StudioReferenceCategory.custom;
}

/// §409: references linked to one Creator element.
List<StudioReference> creatorReferences(
  List<StudioReference> references,
  String itemKey,
) => [
  for (final StudioReference reference in references)
    if (reference.categoryType == StudioReferenceCategory.creator &&
        reference.categoryValue == itemKey)
      reference,
];

/// Whether [path] is an openable http(s) URL — as opposed to a
/// local file name stored for a file reference or a local video
/// reference.
bool isOpenableReferencePath(String path) {
  final Uri? uri = Uri.tryParse(path.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// §495: one reference as a complete shareable document —
/// the same shape [Share.chooseDocument] takes, built purely
/// so it is testable without the page.
typedef ReferenceDocument = ({
  String title,
  String? subtitle,
  String body,
  List<String> tags,
  List<String> imageUrls,
  String? url,
  String? filePath,
});

/// §495: the complete reference document for Share/Export:
/// title, note, kind/category/medium, its work and its
/// source (the original link, or the local file). An image
/// reference (image URL or local image file) and the
/// assigned thumbnail travel as the document gallery; a
/// post/link/video page URL is the document's original link,
/// never fed to the image gallery as if it were an image.
/// [localFilePath]/[thumbnailFilePath] are the resolved
/// absolute paths so PDF/EPUB embed local files and the
/// chooser can offer the file as-is; unresolved, a local
/// reference keeps its stored file name in the body.
ReferenceDocument referenceDocument(
  StudioReference reference, {
  String? workTitle,
  String? localFilePath,
  String? thumbnailFilePath,
}) {
  final String category = switch (reference.categoryType) {
    StudioReferenceCategory.work => 'Work',
    StudioReferenceCategory.tag => '#${reference.categoryValue}',
    StudioReferenceCategory.custom => reference.categoryValue,
    StudioReferenceCategory.creator =>
      reference.categoryValue.isEmpty
          ? 'Creator'
          : 'Creator: ${reference.categoryValue}',
  };
  final bool openable = isOpenableReferencePath(reference.path);
  final List<String> parts = [];
  if (reference.note.trim().isNotEmpty) parts.add(reference.note.trim());
  parts.add(
    [
      '## Details',
      '',
      'Kind: ${reference.kind.label}',
      if (category.isNotEmpty) 'Category: $category',
      if (reference.medium != null) 'Medium: ${reference.medium!.label}',
      if (workTitle != null && workTitle.isNotEmpty) 'Work: $workTitle',
      if (reference.workId != null) 'Work ID: ${reference.workId}',
      if (reference.thumbnailPath != null &&
          reference.thumbnailPath!.isNotEmpty)
        'Thumbnail: ${reference.thumbnailPath}',
      if (reference.createdAt.millisecondsSinceEpoch != 0)
        'Saved: ${reference.createdAt.toLocal().toString().split('.').first}',
    ].join('\n'),
  );
  if (reference.path.trim().isNotEmpty) {
    parts.add(
      '## Source\n\n${openable ? Share.sanitizeUrl(reference.path.trim()) : 'Local file: ${reference.path.trim()}'}',
    );
  }
  // §513: thumbnail/cover first so the export image is on
  // top (§510), an http thumbnail travels too (it was
  // dropped), then the reference image itself.
  final List<String> images = {
    if (thumbnailFilePath != null && thumbnailFilePath.isNotEmpty)
      thumbnailFilePath,
    if (reference.thumbnailPath != null &&
        isOpenableReferencePath(reference.thumbnailPath!))
      Share.sanitizeUrl(reference.thumbnailPath!.trim()),
    if (reference.kind == StudioReferenceKind.url && openable)
      Share.sanitizeUrl(reference.path.trim()),
    if (!openable && localFilePath != null && _isImagePath(reference.path))
      localFilePath,
  }.toList();
  final String subtitle = [
    reference.kind.label,
    if (category.isNotEmpty) category,
    if (reference.medium != null) reference.medium!.label,
  ].join(' • ');
  return (
    title: reference.title,
    subtitle: subtitle.isEmpty ? null : subtitle,
    body: parts.join('\n\n'),
    tags: [
      if (reference.categoryType == StudioReferenceCategory.tag &&
          reference.categoryValue.trim().isNotEmpty)
        reference.categoryValue.trim(),
    ],
    imageUrls: images,
    url: openable ? Share.sanitizeUrl(reference.path.trim()) : null,
    filePath: openable ? null : localFilePath,
  );
}

/// §495: Share/Export one reference through the shared
/// document chooser, resolving its local file, thumbnail
/// and linked work first.
Future<void> shareOrExportReference(
  BuildContext context,
  StudioReference reference, {
  required bool export,
  StudioRepository? repository,
}) async {
  final StudioRepository repo =
      repository ??
      StudioRepository(database: context.read<AppStorage>().sqlite);
  final bool openable = isOpenableReferencePath(reference.path);
  final String? localFilePath = openable
      ? null
      : (await repo.localReferenceFile(reference.path))?.path;
  final String? thumbnail = reference.thumbnailPath;
  final String? thumbnailFilePath = thumbnail == null || thumbnail.isEmpty
      ? null
      : (await repo.localReferenceFile(thumbnail))?.path;
  final String? workTitle = reference.workId == null
      ? null
      : (await repo.getWork(reference.workId!))?.title;
  if (!context.mounted) return;
  final ReferenceDocument document = referenceDocument(
    reference,
    workTitle: workTitle,
    localFilePath: localFilePath,
    thumbnailFilePath: thumbnailFilePath,
  );
  await Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    body: document.body.isEmpty ? null : document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
    url: document.url,
    filePath: document.filePath,
  );
}

/// §495: the "+" Share/Export menu of one reference, shared
/// by the viewer and the library tile caption.
class ReferenceShareExportMenu extends StatelessWidget {
  const ReferenceShareExportMenu({
    super.key,
    required this.reference,
    this.icon = Icons.add,
    this.color,
  });

  final StudioReference reference;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(icon, color: color),
      tooltip: context.tr('More options'),
      padding: const EdgeInsets.all(6),
      onSelected: (choice) => shareOrExportReference(
        context,
        reference,
        export: choice == 'export',
      ),
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
      ],
    );
  }
}

/// §495: the whole reference collection as one shareable
/// document: every reference with its note, details, source
/// link/file and images inline, plus every image in the
/// document gallery and the union of the category tags.
/// Built from the per-reference documents so a reference
/// reads the same alone or in the collection.
ReferenceDocument referencesCollectionDocument(
  List<ReferenceDocument> documents, {
  String title = 'References',
  String? subtitle,
}) {
  final List<String> parts = [];
  for (final ReferenceDocument document in documents) {
    parts.add(
      [
        '## ${document.title}',
        // §513: each reference image right under its
        // heading, not after all its text.
        for (final String image in document.imageUrls)
          '![${document.title}]($image)',
        if (document.subtitle != null && document.subtitle!.isNotEmpty)
          document.subtitle!,
        if (document.body.isNotEmpty) document.body,
        if (document.url != null && document.url!.isNotEmpty)
          'Original: ${document.url}',
        if (document.filePath != null && document.filePath!.isNotEmpty)
          'File: ${document.filePath}',
      ].join('\n\n'),
    );
  }
  return (
    title: title,
    subtitle:
        subtitle ??
        '${documents.length} '
            '${documents.length == 1 ? 'reference' : 'references'}',
    body: parts.join('\n\n---\n\n'),
    tags: {for (final ReferenceDocument d in documents) ...d.tags}.toList(),
    imageUrls: {
      for (final ReferenceDocument d in documents) ...d.imageUrls,
    }.toList(),
    url: null,
    filePath: null,
  );
}

/// §495: Share/Export a reference collection (the library,
/// or the current filtered view) through the shared
/// document chooser, resolving every local file, thumbnail
/// and linked work first.
Future<void> shareOrExportReferencesCollection(
  BuildContext context,
  List<StudioReference> references, {
  required bool export,
  StudioRepository? repository,
  String? subtitle,
}) async {
  final StudioRepository repo =
      repository ??
      StudioRepository(database: context.read<AppStorage>().sqlite);
  final Map<int, String?> workTitles = {};
  final List<ReferenceDocument> documents = [];
  for (final StudioReference reference in references) {
    final bool openable = isOpenableReferencePath(reference.path);
    final String? localFilePath = openable
        ? null
        : (await repo.localReferenceFile(reference.path))?.path;
    final String? thumbnail = reference.thumbnailPath;
    final String? thumbnailFilePath = thumbnail == null || thumbnail.isEmpty
        ? null
        : (await repo.localReferenceFile(thumbnail))?.path;
    String? workTitle;
    if (reference.workId != null) {
      if (!workTitles.containsKey(reference.workId)) {
        workTitles[reference.workId!] = (await repo.getWork(
          reference.workId!,
        ))?.title;
      }
      workTitle = workTitles[reference.workId];
    }
    documents.add(
      referenceDocument(
        reference,
        workTitle: workTitle,
        localFilePath: localFilePath,
        thumbnailFilePath: thumbnailFilePath,
      ),
    );
  }
  if (!context.mounted) return;
  final ReferenceDocument document = referencesCollectionDocument(
    documents,
    subtitle: subtitle,
  );
  await Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    body: document.body.isEmpty ? null : document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
  );
}

/// Whether [fileName] names an image file, by extension — the
/// editor previews those directly and shows a file icon for the
/// rest (a video reference shows its video icon instead).
bool _isImageFileName(String fileName) {
  final String ext = fileName.toLowerCase().split('.').lastOrNull ?? '';
  return const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'}.contains(ext);
}

/// The reference library: saved images, files, links and videos,
/// each filed under a work, a tag or a free-text custom category.
///
/// Local files are copied into the app support directory's
/// `studio_references/` folder. The library shows as a gallery
/// grid (same tile sizing as the gallery): a file or image URL
/// shows the image, a video shows its first frame, and a link to a
/// post on a supported source resolves to the real post and shows
/// its gallery tile. Tap a tile to view it (a resolved link opens
/// the normal gallery post detail); long-press a tile to edit it.
/// The + button adds a new one.
class ReferencesPage extends StatefulWidget {
  const ReferencesPage({super.key, this.linkResolver, this.autoAdd = false});

  /// Test seam: resolves link references to gallery posts.
  /// Production passes nothing and the page creates its own
  /// resolver.
  final PublicationLinkResolver? linkResolver;

  /// Open the add editor on arrival (Creator Home selector).
  final bool autoAdd;

  @override
  State<ReferencesPage> createState() => _ReferencesPageState();
}

class _ReferencesPageState extends State<ReferencesPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioReference>> _referencesFuture = _load();

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  /// One cached resolution Future per reference id (see
  /// [_linkResolution]): tile rebuilds reuse it, so scrolling
  /// never re-fetches.
  final Map<int, Future<PublicationLinkResolution>> _linkResolutions = {};

  /// The stored FurAffinity session cookies, loaded once for the
  /// link resolutions that need them (see
  /// [furAffinitySessionCookie]).
  Future<String?>? _faCookieFuture;

  final TextEditingController _searchController = TextEditingController();

  int? _workFilter;

  /// Tag/custom category value to filter by (null = all).
  String? _categoryFilter;

  /// Medium to filter by (null = all media).
  StudioMedium? _mediumFilter;

  String _query = '';

  List<ReferenceSmartFolder> _smartFolders = const [];

  Future<List<StudioReference>> _load() => _repository.allReferences();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    _loadSmartFolders();
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openEditor();
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _referencesFuture = _load();
      _worksFuture = _repository.allWorks();
    });
  }

  List<StudioReference> _filtered(List<StudioReference> references) =>
      filterReferences(
        references,
        workId: _workFilter,
        categoryValue: _categoryFilter,
        medium: _mediumFilter,
        query: _query,
      );

  Future<void> _loadSmartFolders() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _smartFolders = decodeReferenceSmartFolders(
        prefs.getString('referenceSmartFolders.v1'),
      );
    });
  }

  Future<void> _saveSmartFolders() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'referenceSmartFolders.v1',
      encodeReferenceSmartFolders(_smartFolders),
    );
  }

  Future<void> _saveCurrentSmartFolder() async {
    final TextEditingController controller = TextEditingController(
      text: _query.trim().isEmpty ? (_categoryFilter ?? '') : _query.trim(),
    );
    final String? name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Save smart folder')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.tr('Smart folder name'),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      _smartFolders = [
        ..._smartFolders.where((folder) => folder.name != name),
        ReferenceSmartFolder(
          name: name,
          query: _query,
          categoryValue: _categoryFilter,
          medium: _mediumFilter,
          workId: _workFilter,
        ),
      ];
    });
    await _saveSmartFolders();
  }

  void _applySmartFolder(ReferenceSmartFolder folder) {
    setState(() {
      _query = folder.query;
      _searchController.text = folder.query;
      _categoryFilter = folder.categoryValue;
      _mediumFilter = folder.medium;
      _workFilter = folder.workId;
    });
  }

  Future<void> _openCanvas() async {
    final List<StudioReference> all = await _referencesFuture;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ReferenceCanvasPage(
          references: _filtered(all),
          repository: _repository,
          resolveLink: _linkResolution,
          onEdit: _openEditor,
          onOpenViewer: (reference, {File? localFile}) =>
              _openViewer(reference, localFile: localFile),
          onRetryLink: _retryLink,
        ),
      ),
    );
    _refresh();
  }

  Future<void> _openEditor([StudioReference? reference]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ReferenceEditorPage(reference: reference),
      ),
    );
    final int? id = reference?.id;
    if (reference != null) {
      // The URL may have changed: drop the cached resolution so
      // the tile resolves the new link.
      _linkResolver.invalidate(reference.path);
      if (id != null) _linkResolutions.remove(id);
    }
    _refresh();
  }

  Future<void> _openViewer(StudioReference reference, {File? localFile}) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ReferenceViewerPage(reference: reference, localFile: localFile),
      ),
    );
    _refresh();
  }

  Future<String?> _faCookie() {
    _faCookieFuture ??= _loadFaCookie();
    return _faCookieFuture!;
  }

  Future<String?> _loadFaCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  /// The cached resolution for [reference]: the same Future on
  /// every build, so a tile rebuild or a scroll back never
  /// re-fetches. Links that are not publications short-circuit
  /// without touching the network (or the FurAffinity cookies);
  /// the cookies are awaited once, up front, and then baked into
  /// the cached Future.
  Future<PublicationLinkResolution> _linkResolution(StudioReference reference) {
    if (parseCharacterPublicationLink(reference.path) == null) {
      return Future.value(const PublicationLinkUnsupported());
    }
    final int? id = reference.id;
    if (id == null) {
      return _linkResolver.resolve(reference.path);
    }
    return _linkResolutions.putIfAbsent(id, () async {
      final String? cookie = await _faCookie();
      return _linkResolver.resolve(reference.path, furAffinityCookie: cookie);
    });
  }

  /// Drops the cached resolution for [reference] (after its fetch
  /// failed, or its URL changed) and rebuilds the grid, so the
  /// tile resolves again.
  void _retryLink(StudioReference reference) {
    _linkResolver.invalidate(reference.path);
    final int? id = reference.id;
    if (id != null) _linkResolutions.remove(id);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('References')),
          actions: [
            // §495: Share/Export the collection — the
            // current filtered view, so a search/filter
            // exports exactly what is on screen.
            PopupMenuButton<String>(
              icon: const Icon(Icons.add),
              tooltip: context.tr('More options'),
              onSelected: (choice) async {
                final List<StudioReference> all = await _referencesFuture;
                if (!context.mounted) return;
                final List<StudioReference> shown = _filtered(all);
                final bool filtered = shown.length != all.length;
                await shareOrExportReferencesCollection(
                  context,
                  shown,
                  export: choice == 'export',
                  repository: _repository,
                  subtitle:
                      '${shown.length} '
                      '${shown.length == 1 ? 'reference' : 'references'}'
                      '${filtered ? ' (filtered view)' : ''}',
                );
              },
              itemBuilder: (context) => [
                Share.popupMenuItem(context: context),
                Share.exportPopupMenuItem(context: context),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.dashboard_customize_outlined),
              tooltip: context.tr('Reference canvas'),
              onPressed: _openCanvas,
            ),
            IconButton(
              icon: const Icon(Icons.bookmark_add_outlined),
              tooltip: context.tr('Save smart folder'),
              onPressed: _saveCurrentSmartFolder,
            ),
            SectionFoldersButton(
              section: 'references',
              label: context.tr('References'),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip: context.tr('Add reference'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'references',
            label: context.tr('References'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) {
                return Column(
                  children: [
                    Padding(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            decoration: InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: context.tr(
                                'Search title, note or category',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          if (_smartFolders.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            HorizontalWheelScrollView(
                              child: Row(
                                children: [
                                  for (final ReferenceSmartFolder folder
                                      in _smartFolders) ...[
                                    InputChip(
                                      avatar: const Icon(
                                        Icons.folder_special_outlined,
                                        size: 18,
                                      ),
                                      label: Text(folder.name),
                                      onPressed: () =>
                                          _applySmartFolder(folder),
                                      onDeleted: () async {
                                        setState(() {
                                          _smartFolders = _smartFolders
                                              .where(
                                                (item) =>
                                                    item.name != folder.name,
                                              )
                                              .toList();
                                        });
                                        await _saveSmartFolders();
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 8),
                          FutureBuilder<List<StudioWork>>(
                            future: _worksFuture,
                            builder: (context, snapshot) {
                              final List<StudioWork> works =
                                  snapshot.data ?? [];
                              return HorizontalWheelScrollView(
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: Text(context.tr('All')),
                                      selected: _workFilter == null,
                                      onSelected: (_) =>
                                          setState(() => _workFilter = null),
                                    ),
                                    for (final StudioWork work in works) ...[
                                      const SizedBox(width: 8),
                                      ChoiceChip(
                                        label: Text(work.title),
                                        selected: _workFilter == work.id,
                                        onSelected: (_) => setState(
                                          () => _workFilter = work.id,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          // Second chip row: the tag/custom category
                          // values present in the library. A value is
                          // shown once even if several references share
                          // it; tag values are prefixed with '#'.
                          FutureBuilder<List<StudioReference>>(
                            future: _referencesFuture,
                            builder: (context, snapshot) {
                              final Map<String, bool> values = {};
                              for (final StudioReference reference
                                  in snapshot.data ?? []) {
                                if (reference.categoryType ==
                                        StudioReferenceCategory.tag ||
                                    reference.categoryType ==
                                        StudioReferenceCategory.custom) {
                                  final String value = reference.categoryValue
                                      .trim();
                                  if (value.isEmpty) continue;
                                  values[value] =
                                      values[value] ??
                                      reference.categoryType ==
                                          StudioReferenceCategory.tag;
                                }
                              }
                              if (values.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              return HorizontalWheelScrollView(
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: Text(context.tr('All categories')),
                                      selected: _categoryFilter == null,
                                      onSelected: (_) => setState(
                                        () => _categoryFilter = null,
                                      ),
                                    ),
                                    for (final MapEntry<String, bool> entry
                                        in values.entries) ...[
                                      const SizedBox(width: 8),
                                      ChoiceChip(
                                        label: Text(
                                          entry.value
                                              ? '#${entry.key}'
                                              : entry.key,
                                        ),
                                        selected: _categoryFilter == entry.key,
                                        onSelected: (_) => setState(
                                          () => _categoryFilter = entry.key,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          // Third chip row: the medium (null = all media;
                          // unset references show under All only).
                          HorizontalWheelScrollView(
                            child: Row(
                              children: [
                                ChoiceChip(
                                  label: Text(context.tr('All media')),
                                  selected: _mediumFilter == null,
                                  onSelected: (_) =>
                                      setState(() => _mediumFilter = null),
                                ),
                                for (final StudioMedium medium
                                    in StudioMedium.values) ...[
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text(medium.label),
                                    selected: _mediumFilter == medium,
                                    onSelected: (_) =>
                                        setState(() => _mediumFilter = medium),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ValueListenableBuilder<int>(
                        valueListenable: StudioRepository.version,
                        builder: (context, _, _) => FutureBuilder<List<StudioReference>>(
                          future: _referencesFuture,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState ==
                                ConnectionState.waiting) {
                              return const Center(
                                child: HexagonalLoadingIndicator(),
                              );
                            }
                            if (snapshot.hasError) {
                              return IconMessage(
                                icon: Icon(Icons.warning_amber),
                                title: Text(
                                  context.tr('Failed to load references'),
                                ),
                              );
                            }
                            final List<StudioReference> references = _filtered(
                              snapshot.data ?? [],
                            );
                            if (references.isEmpty) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.collections_bookmark,
                                        size: 48,
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        (snapshot.data ?? []).isEmpty
                                            ? 'No references yet'
                                            : 'No references match',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        (snapshot.data ?? []).isEmpty
                                            ? 'Save reference images, files, '
                                                  'videos and links here, and '
                                                  'file them under a request, '
                                                  'a project, a tag or a '
                                                  'custom category.'
                                            : 'Try a different search or filter.',
                                        textAlign: TextAlign.center,
                                      ),
                                      if ((snapshot.data ?? []).isEmpty) ...[
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: () => _openEditor(),
                                          icon: const Icon(Icons.add),
                                          label: Text(
                                            context.tr('Add reference'),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            return TileLayout(
                              child: Builder(
                                builder: (context) => GridView.builder(
                                  // §634: full-width desktop
                                  // grid like Creator posts —
                                  // the 600dp limited padding
                                  // with full-width column
                                  // count made tiny centred
                                  // tiles on Linux.
                                  padding: defaultActionListPadding,
                                  // §591: every reference element
                                  // is exactly the same size
                                  // (standard 1/1.2 post tile),
                                  // whatever its kind.
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: TileLayout.of(
                                          context,
                                        ).crossAxisCount,
                                        childAspectRatio: 1 / 1.2,
                                        crossAxisSpacing: 12,
                                        mainAxisSpacing: 12,
                                      ),
                                  itemCount: references.length,
                                  itemBuilder: (context, index) {
                                    final StudioReference reference =
                                        references[index];
                                    return _ReferenceGridTile(
                                      reference: reference,
                                      repository: _repository,
                                      resolveLink: _linkResolution,
                                      onEdit: () => _openEditor(reference),
                                      onOpenViewer: ({File? localFile}) =>
                                          _openViewer(
                                            reference,
                                            localFile: localFile,
                                          ),
                                      onRetryLink: () => _retryLink(reference),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The reference picker: link references from the library to a
/// work (opened from a work detail page's References +). The
/// library shows as the same gallery grid as [ReferencesPage]
/// (same thumbnails, search and category/medium filters), with a
/// checkbox on each tile. References already linked to this work
/// show checked and disabled and cannot be picked twice; the
/// Link button links every chosen reference to the work and pops.
///
/// Linking sets the reference's work link the same way the
/// editor does for a new reference on a work: `workId` to this
/// work, category `work`, value `''` — the editor couples the
/// work link to the category, so keeping a tag/custom category
/// would drop the link on the next edit.
class ReferencePickerPage extends StatefulWidget {
  const ReferencePickerPage({
    super.key,
    this.workId,
    this.creatorItemKey,
    this.linkResolver,
  }) : assert(workId != null || creatorItemKey != null);

  /// The work the chosen references are linked to.
  final int? workId;

  /// §409: the Creator element the chosen references are
  /// linked to instead of a work.
  final String? creatorItemKey;

  /// Test seam: resolves link references to gallery posts.
  /// Production passes nothing and the page creates its own
  /// resolver.
  final PublicationLinkResolver? linkResolver;

  @override
  State<ReferencePickerPage> createState() => _ReferencePickerPageState();
}

class _ReferencePickerPageState extends State<ReferencePickerPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final Future<({List<StudioReference> all, List<StudioReference> linked})>
  _referencesFuture = _load();

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  /// One cached resolution Future per reference id (see
  /// [_linkResolution]): tile rebuilds reuse it, so scrolling
  /// never re-fetches.
  final Map<int, Future<PublicationLinkResolution>> _linkResolutions = {};

  /// The stored FurAffinity session cookies, loaded once for the
  /// link resolutions that need them (see
  /// [furAffinitySessionCookie]).
  Future<String?>? _faCookieFuture;

  final TextEditingController _searchController = TextEditingController();

  /// Tag/custom category value to filter by (null = all).
  String? _categoryFilter;

  /// Medium to filter by (null = all media).
  StudioMedium? _mediumFilter;

  String _query = '';

  /// Ids of the references chosen to link (already-linked ones
  /// are never in here).
  final Set<int> _selected = {};

  bool _busy = false;

  Future<({List<StudioReference> all, List<StudioReference> linked})>
  _load() async {
    final List<StudioReference> all = await _repository.allReferences();
    final List<StudioReference> linked = widget.creatorItemKey != null
        ? creatorReferences(all, widget.creatorItemKey!)
        : await _repository.allReferences(workId: widget.workId);
    return (all: all, linked: linked);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// The cached resolution for [reference]: the same Future on
  /// every build, so a tile rebuild or a scroll back never
  /// re-fetches. Links that are not publications short-circuit
  /// without touching the network (or the FurAffinity cookies);
  /// the cookies are awaited once, up front, and then baked into
  /// the cached Future.
  Future<PublicationLinkResolution> _linkResolution(StudioReference reference) {
    if (parseCharacterPublicationLink(reference.path) == null) {
      return Future.value(const PublicationLinkUnsupported());
    }
    final int? id = reference.id;
    if (id == null) {
      return _linkResolver.resolve(reference.path);
    }
    return _linkResolutions.putIfAbsent(id, () async {
      final String? cookie = await _faCookie();
      return _linkResolver.resolve(reference.path, furAffinityCookie: cookie);
    });
  }

  Future<String?> _faCookie() {
    _faCookieFuture ??= _loadFaCookie();
    return _faCookieFuture!;
  }

  Future<String?> _loadFaCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  void _toggle(StudioReference reference) {
    final int? id = reference.id;
    if (id == null) return;
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _confirm(List<StudioReference> all) async {
    if (_selected.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      for (final int id in _selected) {
        final StudioReference reference = all.firstWhere(
          (reference) => reference.id == id,
        );
        await _repository.updateReference(
          widget.creatorItemKey != null
              ? reference.copyWith(
                  clearWorkId: true,
                  categoryType: StudioReferenceCategory.creator,
                  categoryValue: widget.creatorItemKey!,
                )
              : reference.copyWith(
                  workId: widget.workId,
                  categoryType: StudioReferenceCategory.work,
                  categoryValue: '',
                ),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Pick references')),
          actions: [
            TextButton(
              onPressed: _selected.isEmpty || _busy
                  ? null
                  : () async {
                      final List<StudioReference> all =
                          (await _referencesFuture).all;
                      await _confirm(all);
                    },
              child: Text(
                _selected.isEmpty ? 'Link' : 'Link (${_selected.length})',
              ),
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) {
          return FutureBuilder<
            ({List<StudioReference> all, List<StudioReference> linked})
          >(
            future: _referencesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text(context.tr('Failed to load references')),
                );
              }
              final List<StudioReference> all = snapshot.data!.all;
              final Set<int> linkedIds = snapshot.data!.linked
                  .map((reference) => reference.id)
                  .whereType<int>()
                  .toSet();
              final List<StudioReference> references = filterReferences(
                all,
                categoryValue: _categoryFilter,
                medium: _mediumFilter,
                query: _query,
              );
              return Column(
                children: [
                  Padding(
                    padding: LimitedWidthLayout.of(
                      context,
                    ).padding.add(defaultActionListPadding),
                    child: Column(
                      children: [
                        TextField(
                          controller: _searchController,
                          decoration: InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: context.tr(
                              'Search title, note or category',
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) => setState(() => _query = value),
                        ),
                        const SizedBox(height: 8),
                        _categoryChips(all),
                        const SizedBox(height: 8),
                        _mediumChips(),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  Expanded(
                    child: references.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                all.isEmpty
                                    ? 'No references in the library yet.\n'
                                          'Create one with New first.'
                                    : 'No references match',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : TileLayout(
                            child: Builder(
                              builder: (context) => GridView.builder(
                                // §634: picker full width too.
                                padding: defaultActionListPadding,
                                // §591: picker tiles match the
                                // library size exactly.
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: TileLayout.of(
                                        context,
                                      ).crossAxisCount,
                                      childAspectRatio: 1 / 1.2,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                    ),
                                itemCount: references.length,
                                itemBuilder: (context, index) {
                                  final StudioReference reference =
                                      references[index];
                                  final bool linked =
                                      reference.id != null &&
                                      linkedIds.contains(reference.id);
                                  final bool selected =
                                      reference.id != null &&
                                      _selected.contains(reference.id);
                                  return _PickerTile(
                                    reference: reference,
                                    repository: _repository,
                                    resolveLink: _linkResolution,
                                    linked: linked,
                                    selected: selected,
                                    onToggle: () => _toggle(reference),
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// The tag/custom category values present in the library (same
  /// chips as the library page).
  Widget _categoryChips(List<StudioReference> all) {
    final Map<String, bool> values = {};
    for (final StudioReference reference in all) {
      if (reference.categoryType == StudioReferenceCategory.tag ||
          reference.categoryType == StudioReferenceCategory.custom) {
        final String value = reference.categoryValue.trim();
        if (value.isEmpty) continue;
        values[value] =
            values[value] ??
            reference.categoryType == StudioReferenceCategory.tag;
      }
    }
    if (values.isEmpty) return const SizedBox.shrink();
    return HorizontalWheelScrollView(
      child: Row(
        children: [
          ChoiceChip(
            label: Text(context.tr('All categories')),
            selected: _categoryFilter == null,
            onSelected: (_) => setState(() => _categoryFilter = null),
          ),
          for (final MapEntry<String, bool> entry in values.entries) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(entry.value ? '#${entry.key}' : entry.key),
              selected: _categoryFilter == entry.key,
              onSelected: (_) => setState(() => _categoryFilter = entry.key),
            ),
          ],
        ],
      ),
    );
  }

  /// The medium chips (same as the library page).
  Widget _mediumChips() {
    return HorizontalWheelScrollView(
      child: Row(
        children: [
          ChoiceChip(
            label: Text(context.tr('All media')),
            selected: _mediumFilter == null,
            onSelected: (_) => setState(() => _mediumFilter = null),
          ),
          for (final StudioMedium medium in StudioMedium.values) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(medium.label),
              selected: _mediumFilter == medium,
              onSelected: (_) => setState(() => _mediumFilter = medium),
            ),
          ],
        ],
      ),
    );
  }
}

/// One tile of the picker grid: the library tile itself
/// (visuals only — its own taps are disabled) with a selection
/// overlay on top: tap toggles, the checkbox shows the state,
/// and an already-linked tile shows checked, disabled and marked
/// "Linked".
class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.reference,
    required this.repository,
    required this.resolveLink,
    required this.linked,
    required this.selected,
    required this.onToggle,
  });

  final StudioReference reference;

  final StudioRepository repository;

  final Future<PublicationLinkResolution> Function(StudioReference) resolveLink;

  final bool linked;

  final bool selected;

  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: selected
          ? BoxDecoration(border: Border.all(color: colors.primary, width: 2))
          : const BoxDecoration(),
      child: Stack(
        children: [
          IgnorePointer(
            child: _ReferenceGridTile(
              reference: reference,
              repository: repository,
              resolveLink: resolveLink,
              showFolderMenu: false,
              // Dead in the picker: the overlay below owns taps.
              onEdit: () {},
              onOpenViewer: ({File? localFile}) {},
              onRetryLink: () {},
            ),
          ),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: linked ? null : onToggle,
                child: linked
                    ? ColoredBox(
                        color: colors.surfaceContainerHighest.withValues(
                          alpha: 0.4,
                        ),
                      )
                    : null,
              ),
            ),
          ),
          if (linked)
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  context.tr('Linked'),
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          Positioned(
            top: 4,
            right: 4,
            child: Checkbox(
              value: linked || selected,
              onChanged: linked ? null : (_) => onToggle(),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether [path] ends in a video file extension (a local file
/// name or a direct video URL — the path before any `?`/`#`).
bool _isVideoPath(String path) {
  final String clean =
      Uri.tryParse(path.trim())?.path ?? path.trim().toLowerCase();
  final int dot = clean.lastIndexOf('.');
  if (dot < 0) return false;
  return const {
    'mp4',
    'webm',
    'mov',
    'mkv',
    'avi',
  }.contains(clean.substring(dot + 1).toLowerCase());
}

/// Whether [path] ends in an image file extension.
bool _isImagePath(String path) {
  final String clean = path.trim().toLowerCase();
  final int dot = clean.lastIndexOf('.');
  if (dot < 0) return false;
  return const {
    'png',
    'jpg',
    'jpeg',
    'gif',
    'webp',
    'bmp',
  }.contains(clean.substring(dot + 1));
}

bool _isAudioPath(String path) {
  final String clean =
      Uri.tryParse(path.trim())?.path ?? path.trim().toLowerCase();
  final int dot = clean.lastIndexOf('.');
  if (dot < 0) return false;
  return const {
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
  }.contains(clean.substring(dot + 1).toLowerCase());
}

bool _isPdfPath(String path) =>
    path.trim().toLowerCase().split('?').first.endsWith('.pdf');

/// Opens a local reference file: PDF in the basic in-app
/// viewer (§298), anything else with the system viewer
/// ("Open with"). Failures are shown, never silent.
Future<void> openLocalReferenceFile(
  BuildContext context,
  File file, {
  String? type,
}) async {
  if (isPdfPath(file.path)) {
    await openPdfViewer(context, file: file, title: 'PDF');
    return;
  }
  final OpenResult result = await OpenFilex.open(file.path, type: type);
  if (result.type != ResultType.done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open file: ${result.message}')),
    );
  }
}

/// Opens a resolved link post in the normal gallery detail page —
/// the same [PostDetail] the gallery opens, with tags, source,
/// uploader, favorites and comments. The References page has no
/// post-search context, so (like [defaultPushPostDetail] without
/// params) the standalone detail is pushed; the image cache size
/// is read null-safely because this page has no
/// [ImageCacheSizeProvider] ancestor. A resolved FurAffinity post
/// opens the same way (the parsed post is already complete — the
/// loading page would need the FurAffinity client).
///
/// §627: live actions (Follow/private, like, profile,
/// tags, pool) always go through the post's own
/// source/account — the caller's client only when it IS
/// that source, otherwise the saved identity for the
/// post's host, otherwise a guest client for that host.
/// Never the active/last/global account: a SoFurry song
/// opened while another account was ambient followed
/// through the wrong account and 403'd.
///
/// Public so the manual published-works tile can open its
/// resolved posts the same way instead of duplicating the route
/// boilerplate.
Future<void> pushResolvedPostDetail(
  BuildContext context,
  Post post, {
  Client? clientOverride,
  bool syntheticMultimedia = false,
  // §1119: a downloaded copy is complete offline;
  // never refetch its detail from the source.
  bool downloadedCopy = false,
  String? originHost,
  VoidCallback? onOpenArtist,
  // §879: origin like inside the synthetic detail.
  Future<void> Function(bool liked)? onToggleOriginLike,
  ValueNotifier<bool>? originLiked,
}) async {
  // A FurAffinity list partial resolved on the FurAffinity source
  // itself still needs its full submission fetch.
  // §558: callers in the app shell (the playback bar)
  // sit outside the Navigator but inside the providers,
  // while the Navigator's own context sits outside the
  // providers — reading Client from it threw silently
  // and tapping the bar name opened nothing, song or
  // video. Read providers from the caller's context
  // (null-safe: shell contexts have no cache-size or
  // filter provider) and push through the shell
  // Navigator when the caller has none above it.
  T? readOrNull<T>() {
    try {
      return context.read<T>();
    } on Object {
      return null;
    }
  }

  Client? client = clientOverride;
  if (client == null && !syntheticMultimedia) {
    final String postHost = post.sources
        .map((source) => Uri.tryParse(source)?.host ?? '')
        .firstWhere((host) => host.isNotEmpty, orElse: () => '');
    final Client? ambient = readOrNull<Client?>();
    final String ambientHost =
        Uri.tryParse(ambient?.identity.host ?? '')?.host ??
        ambient?.identity.host ??
        '';
    if (postHost.isEmpty ||
        ambientHost.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') ==
            postHost.toLowerCase().replaceFirst(RegExp(r'^www\.'), '')) {
      client = ambient;
    } else {
      client = await exactSourceClient(context, postHost);
      if (!context.mounted) return;
      if (client == null) {
        try {
          client = context.read<ClientFactory>().create(
            ClientConfig(
              identity: Identity(
                id: -postHost.hashCode.abs(),
                host: postHost,
                username: null,
                headers: null,
              ),
              traits: context.read<TraitsClient>().notifier,
              storage: context.read<AppStorage>(),
            ),
          );
        } on Object {
          client = null;
        }
      }
    }
  }
  client ??= readOrNull<Client?>();
  // §1065: same for an nhentai list card (no tags/artist).
  // §1119: the rebuilt download (file + recorded
  // metadata) paints as-is. Its synthetic source id
  // (Hanimu/Comix/BatCave/…) only resolves in the
  // in-memory registry of a loaded listing, so the
  // partial-detail gate sent a cold Downloads open
  // to a fetch that answered «not loaded yet»
  // instead of showing the downloaded post offline.
  // §1123: a synthetic Multimedia/Streaming detail
  // is already complete (title/artist/tags/playable
  // URL from its own source); it never fetches by id
  // through the ambient client, whose Manga loader
  // answered «not loaded yet» over every Streaming
  // source while the episode played in the bar.
  if (!downloadedCopy &&
      !syntheticMultimedia &&
      client != null &&
      postNeedsDetailFetch(client, post)) {
    pushPostLoadingPage(context, post.id, clientOverride: client);
    return;
  }
  final int? cacheSize = readOrNull<ImageCacheSize?>()?.size;
  final PostFilter? filter = readOrNull<PostFilter?>();
  final NavigatorState? navigator = MenuNavigatorScope.maybeOf(context);
  if (navigator == null) return;
  // §1123: opening a Streaming/Video episode replaces
  // a stale detail/error route left on top by the
  // previous source instead of stacking over it, so
  // closing the new detail never reveals the old
  // source's «Failed to load post» page.
  if (syntheticMultimedia) {
    navigator.popUntil(
      (route) =>
          route.settings.name != 'fluffy-post-detail' &&
          route.settings.name != 'fluffy-post-detail-loading',
    );
  }
  await navigator.push(
    DismissRoute<void>(
      settings: const RouteSettings(name: 'fluffy-post-detail'),
      builder: (context) => ImageCacheSizeProvider(
        size: cacheSize,
        child: PostRouteScope(
          params: null,
          filter: filter,
          client: client,
          child: MultimediaDetailScope(
            synthetic: syntheticMultimedia,
            onOpenArtist: onOpenArtist,
            onToggleOriginLike: onToggleOriginLike,
            originLiked: originLiked,
            originHost:
                originHost ??
                // §1123: the post's own host names its
                // origin, never the ambient client.
                (post.sources
                        .map((source) => Uri.tryParse(source)?.host ?? '')
                        .firstWhere((host) => host.isNotEmpty, orElse: () => '')
                        .isNotEmpty
                    ? post.sources
                          .map((source) => Uri.tryParse(source)?.host ?? '')
                          .firstWhere((host) => host.isNotEmpty)
                    : client == null
                    ? null
                    : (Uri.tryParse(client.identity.host)?.host ??
                          client.identity.host)),
            child: PostDetail(post: post),
          ),
        ),
      ),
    ),
  );
}

/// One tile of the reference grid: the image or video itself, with
/// the reference title and category below it (gallery-style, like
/// [PostImageTile]'s bottom bar). Tap opens the viewer — or the
/// gallery post detail for a resolved link — and long-press opens
/// the editor.
/// Whether reference captions carry the folder menu: the
/// library does (§140), the picker does not (its overlay owns
/// taps and the tile is visuals only).
class _ReferenceFolderMenuScope extends InheritedWidget {
  const _ReferenceFolderMenuScope({required this.show, required super.child});

  final bool show;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ReferenceFolderMenuScope>()
          ?.show ??
      true;

  @override
  bool updateShouldNotify(_ReferenceFolderMenuScope oldWidget) =>
      show != oldWidget.show;
}

class _ReferenceGridTile extends StatelessWidget {
  const _ReferenceGridTile({
    required this.reference,
    required this.repository,
    required this.resolveLink,
    required this.onEdit,
    required this.onOpenViewer,
    required this.onRetryLink,
    this.showFolderMenu = true,
  });

  final StudioReference reference;

  final StudioRepository repository;

  /// The page's cached link resolution (see
  /// [_ReferencesPageState._linkResolution]).
  final Future<PublicationLinkResolution> Function(StudioReference) resolveLink;

  final VoidCallback onEdit;

  final void Function({File? localFile}) onOpenViewer;

  final VoidCallback onRetryLink;

  final bool showFolderMenu;

  @override
  Widget build(BuildContext context) {
    final Widget tile = switch (reference.kind) {
      StudioReferenceKind.file => _LocalFileTile(
        reference: reference,
        repository: repository,
        onEdit: onEdit,
        onOpenViewer: onOpenViewer,
      ),
      StudioReferenceKind.url => _ReferenceTileShell(
        reference: reference,
        media: CachedNetworkImage(
          imageUrl: reference.path,
          // The app's cache manager, like the gallery: the default
          // manager would open its own cache directory.
          cacheManager: context.read<BaseCacheManager>(),
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          placeholder: (context, url) => _loadingMedia(context),
          errorWidget: (context, url, error) =>
              _referenceMediaPlaceholder(context, Icons.image_not_supported),
        ),
        onTap: () => onOpenViewer(),
        onLongPress: onEdit,
      ),
      StudioReferenceKind.video => _videoTile(),
      StudioReferenceKind.link => _linkTile(),
    };
    // §591: file/url/video/link/post tiles all fill the
    // same grid cell, never shrink to their media aspect.
    return _ReferenceFolderMenuScope(
      show: showFolderMenu,
      child: SizedBox.expand(child: tile),
    );
  }

  Widget _linkTile() {
    if (parseCharacterPublicationLink(reference.path) == null) {
      return _ExternalLinkTile(reference: reference, onEdit: onEdit);
    }
    return _ResolvedLinkTile(
      reference: reference,
      resolution: resolveLink(reference),
      onEdit: onEdit,
      onRetry: onRetryLink,
    );
  }

  Widget _videoTile() {
    // A local video file (path is a file name, not a URL).
    if (!isOpenableReferencePath(reference.path)) {
      return _LocalVideoTile(
        reference: reference,
        repository: repository,
        onEdit: onEdit,
        onOpenViewer: onOpenViewer,
      );
    }
    if (parseCharacterPublicationLink(reference.path) != null) {
      return _ResolvedLinkTile(
        reference: reference,
        resolution: resolveLink(reference),
        onEdit: onEdit,
        onRetry: onRetryLink,
      );
    }
    final String? youTubeId = youTubeVideoId(reference.path);
    if (youTubeId != null) {
      return _YouTubeTile(
        reference: reference,
        videoId: youTubeId,
        onEdit: onEdit,
      );
    }
    if (_isVideoPath(reference.path)) {
      return _DirectVideoTile(
        reference: reference,
        repository: repository,
        onEdit: onEdit,
        onOpenViewer: onOpenViewer,
      );
    }
    return _ExternalLinkTile(
      reference: reference,
      icon: Icons.video_library,
      onEdit: onEdit,
    );
  }
}

/// §575: the reference subtitle on the tile strip: its
/// category (tag `#…`, custom text, or `Work`) with the
/// medium, like the subtitle of every other post tile.
String _referenceSubtitle(StudioReference reference) {
  final String category = switch (reference.categoryType) {
    StudioReferenceCategory.work => 'Work',
    StudioReferenceCategory.tag => '#${reference.categoryValue}',
    StudioReferenceCategory.custom => reference.categoryValue,
    StudioReferenceCategory.creator => 'Creator',
  };
  return [
    if (category.isNotEmpty) category,
    if (reference.medium != null) reference.medium!.label,
  ].join(' • ');
}

/// §575: the strip actions of a reference tile, white on
/// the translucent strip like every post tile: Share/Export
/// (+) and the folder ⋮. The picker (folder menu hidden)
/// shows neither — its overlay owns taps.
Widget? _referenceStripMenu(
  BuildContext context,
  StudioReference reference, {
  Widget? trailing,
}) {
  final bool show = _ReferenceFolderMenuScope.of(context);
  if (!show && trailing == null) return null;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (trailing != null) trailing,
      if (show)
        ReferenceShareExportMenu(reference: reference, color: Colors.white),
      if (show && reference.id != null)
        SectionFolderItemMenuButton(
          section: 'references',
          label: context.tr('References'),
          itemId: '${reference.id}',
          compact: true,
          iconColor: Colors.white,
        ),
    ],
  );
}

/// The shared tile frame (§575): the correct post design,
/// ElementTile like Templates/Pools/Characters — cover
/// fills the tile, title/category on the translucent strip,
/// bubble section icon, white + and ⋮ in the strip, never
/// a solid block below the media.
class _ReferenceTileShell extends StatelessWidget {
  const _ReferenceTileShell({
    required this.reference,
    required this.media,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.playable = false,
  });

  final StudioReference reference;

  final Widget media;

  final VoidCallback? onTap;

  final VoidCallback? onLongPress;

  final Widget? trailing;

  /// Video/audio: the play affordance in the corner above
  /// the strip (ElementTile), never dead-center.
  final bool playable;

  @override
  Widget build(BuildContext context) {
    return ElementTile(
      cover: media,
      title: reference.title,
      subtitle: _referenceSubtitle(reference),
      // The picker overlay owns the top-right corner
      // (checkbox), so the bubble only shows in the library.
      sectionIcon: _ReferenceFolderMenuScope.of(context)
          ? Icons.collections_bookmark
          : null,
      playable: playable,
      onTap: onTap,
      onLongPress: onLongPress,
      menuWidget: _referenceStripMenu(context, reference, trailing: trailing),
    );
  }
}

Widget _loadingMedia(BuildContext context) => ColoredBox(
  color: Theme.of(context).colorScheme.surfaceContainerHighest,
  child: const Center(child: CircularProgressIndicator()),
);

Widget _referenceMediaPlaceholder(BuildContext context, IconData icon) =>
    ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: Icon(icon, size: 48, color: dimTextColor(context))),
    );

/// A local file reference: the stored image, the first frame of a
/// stored video, or an icon when the file is neither (or is gone).
class _LocalFileTile extends StatelessWidget {
  const _LocalFileTile({
    required this.reference,
    required this.repository,
    required this.onEdit,
    required this.onOpenViewer,
  });

  final StudioReference reference;

  final StudioRepository repository;

  final VoidCallback onEdit;

  final void Function({File? localFile}) onOpenViewer;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: repository.localReferenceFile(reference.path),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _ReferenceTileShell(
            reference: reference,
            media: _loadingMedia(context),
          );
        }
        final File? file = snapshot.data;
        if (file == null) {
          return _ReferenceTileShell(
            reference: reference,
            media: _referenceMediaPlaceholder(
              context,
              Icons.image_not_supported,
            ),
            onLongPress: onEdit,
          );
        }
        if (_isVideoPath(reference.path)) {
          return _ReferenceTileShell(
            reference: reference,
            media: _ReferenceThumbnail(
              reference: reference,
              repository: repository,
              fallback: _VideoFirstFrame(url: file.path),
            ),
            playable: true,
            onTap: () => onOpenViewer(localFile: file),
            onLongPress: onEdit,
          );
        }
        if (_isAudioPath(reference.path)) {
          return _ReferenceTileShell(
            reference: reference,
            media: _ReferenceThumbnail(
              reference: reference,
              repository: repository,
              fallback: _appIconCover(),
            ),
            playable: true,
            onTap: () => onOpenViewer(localFile: file),
            onLongPress: onEdit,
          );
        }
        if (_isImagePath(reference.path)) {
          return _ReferenceTileShell(
            reference: reference,
            media: Image.file(file, fit: BoxFit.cover),
            onTap: () => onOpenViewer(localFile: file),
            onLongPress: onEdit,
          );
        }
        return _ReferenceTileShell(
          reference: reference,
          media: Stack(
            fit: StackFit.expand,
            children: [
              _ReferenceThumbnail(
                reference: reference,
                repository: repository,
                fallback: _referenceMediaPlaceholder(
                  context,
                  _isPdfPath(reference.path)
                      ? Icons.picture_as_pdf
                      : Icons.attach_file,
                ),
              ),
              const Positioned(
                top: 0,
                right: 0,
                child: ColoredBox(
                  color: Colors.black12,
                  child: Icon(Icons.public, color: Colors.white),
                ),
              ),
            ],
          ),
          onTap: () => onOpenViewer(localFile: file),
          onLongPress: onEdit,
        );
      },
    );
  }
}

/// A local video file reference: its first frame, paused, like the
/// gallery's video thumbnails.
class _LocalVideoTile extends StatelessWidget {
  const _LocalVideoTile({
    required this.reference,
    required this.repository,
    required this.onEdit,
    required this.onOpenViewer,
  });

  final StudioReference reference;

  final StudioRepository repository;

  final VoidCallback onEdit;

  final void Function({File? localFile}) onOpenViewer;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: repository.localReferenceFile(reference.path),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _ReferenceTileShell(
            reference: reference,
            media: _loadingMedia(context),
          );
        }
        final File? file = snapshot.data;
        if (file == null) {
          return _ReferenceTileShell(
            reference: reference,
            media: _referenceMediaPlaceholder(context, Icons.video_library),
            onLongPress: onEdit,
          );
        }
        return _ReferenceTileShell(
          reference: reference,
          media: _ReferenceThumbnail(
            reference: reference,
            repository: repository,
            fallback: _VideoFirstFrame(url: file.path),
          ),
          playable: true,
          onTap: () => onOpenViewer(localFile: file),
          onLongPress: onEdit,
        );
      },
    );
  }
}

/// A video reference that is a direct video file URL: its first
/// frame, paused, with a play affordance. Tap plays it in the
/// viewer.
class _DirectVideoTile extends StatelessWidget {
  const _DirectVideoTile({
    required this.reference,
    required this.repository,
    required this.onEdit,
    required this.onOpenViewer,
  });

  final StudioReference reference;
  final StudioRepository repository;

  final VoidCallback onEdit;

  final void Function({File? localFile}) onOpenViewer;

  @override
  Widget build(BuildContext context) {
    return _ReferenceTileShell(
      reference: reference,
      media: _ReferenceThumbnail(
        reference: reference,
        repository: repository,
        fallback: _VideoFirstFrame(url: reference.path),
      ),
      playable: true,
      onTap: () => onOpenViewer(),
      onLongPress: onEdit,
    );
  }
}

/// A YouTube video reference: YouTube's public thumbnail with a
/// play affordance. YouTube cannot play in-app, so tap opens the
/// video in the browser.
class _YouTubeTile extends StatelessWidget {
  const _YouTubeTile({
    required this.reference,
    required this.videoId,
    required this.onEdit,
  });

  final StudioReference reference;

  final String videoId;

  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return _ReferenceTileShell(
      reference: reference,
      playable: true,
      media: CachedNetworkImage(
        imageUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
        // The app's cache manager, like the gallery: the default
        // manager would open its own cache directory.
        cacheManager: context.read<BaseCacheManager>(),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        placeholder: (context, url) => _loadingMedia(context),
        errorWidget: (context, url, error) =>
            _referenceMediaPlaceholder(context, Icons.play_circle_outline),
      ),
      onTap: () => openInlineLink(context, reference.path),
      onLongPress: onEdit,
    );
  }
}

/// A link that is not a publication on a supported source (a
/// board, a document, another site): an icon tile with the domain.
/// Tap opens it in the browser; long-press edits it.
class _ExternalLinkTile extends StatelessWidget {
  const _ExternalLinkTile({
    required this.reference,
    required this.onEdit,
    this.icon = Icons.link,
  });

  final StudioReference reference;

  final VoidCallback onEdit;

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final String host = Uri.tryParse(reference.path.trim())?.host ?? '';
    return _ReferenceTileShell(
      reference: reference,
      media: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: dimTextColor(context)),
              if (host.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      onTap: () => openInlineLink(context, reference.path),
      onLongPress: onEdit,
    );
  }
}

/// A link reference to a post on a supported source: while the
/// post loads, a loading tile; once resolved, the post's real
/// gallery tile ([PostImageTile]) with the reference caption — tap
/// opens the normal gallery post detail, long-press edits the
/// reference. On failure the tile falls back to a link tile with
/// a retry.
class _ResolvedLinkTile extends StatelessWidget {
  const _ResolvedLinkTile({
    required this.reference,
    required this.resolution,
    required this.onEdit,
    required this.onRetry,
  });

  final StudioReference reference;

  final Future<PublicationLinkResolution> resolution;

  final VoidCallback onEdit;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PublicationLinkResolution>(
      future: resolution,
      builder: (context, snapshot) {
        final PublicationLinkResolution? result = snapshot.data;
        return switch (result) {
          // §575: the post tile fills the tile and the
          // reference title/category sit on the translucent
          // strip over it, like every post tile — never a
          // solid caption block below.
          PublicationLinkResolved(:final post) => GestureDetector(
            onLongPress: onEdit,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: PostImageTile(
                    post: post,
                    onTap: () => pushResolvedPostDetail(context, post),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black54,
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            reference.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          ),
                          if (_referenceSubtitle(reference).isNotEmpty)
                            Text(
                              _referenceSubtitle(reference),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_referenceStripMenu(context, reference) != null)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: _referenceStripMenu(context, reference)!,
                  ),
              ],
            ),
          ),
          PublicationLinkFailed(:final message) => _ReferenceTileShell(
            reference: reference,
            media: _failedMedia(context, message),
            onTap: onRetry,
            onLongPress: onEdit,
            trailing: IconButton(
              icon: const Icon(Icons.refresh, color: Colors.white),
              tooltip: context.tr('Retry'),
              onPressed: onRetry,
            ),
          ),
          PublicationLinkUnsupported() => _ExternalLinkTile(
            reference: reference,
            onEdit: onEdit,
          ),
          null =>
            snapshot.hasError
                ? _ReferenceTileShell(
                    reference: reference,
                    media: _failedMedia(context, 'Could not load post.'),
                    onTap: onRetry,
                    onLongPress: onEdit,
                    trailing: IconButton(
                      icon: const Icon(Icons.refresh, color: Colors.white),
                      tooltip: context.tr('Retry'),
                      onPressed: onRetry,
                    ),
                  )
                : _ReferenceTileShell(
                    reference: reference,
                    media: _loadingMedia(context),
                    onLongPress: onEdit,
                  ),
        };
      },
    );
  }

  Widget _failedMedia(BuildContext context, String message) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link_off, size: 40),
            const SizedBox(height: 8),
            Text(
              context.tr('Could not load post'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              context.tr('Tap to retry'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}

/// User-assigned thumbnail of an imported audio/video
/// reference, or [fallback] when none is assigned (app icon
/// for audio, a video frame for video).
class _ReferenceThumbnail extends StatelessWidget {
  const _ReferenceThumbnail({
    required this.reference,
    required this.repository,
    required this.fallback,
  });

  final StudioReference reference;
  final StudioRepository repository;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final String? thumbnail = reference.thumbnailPath;
    if (thumbnail == null || thumbnail.isEmpty) return fallback;
    return FutureBuilder<File?>(
      future: repository.localReferenceFile(thumbnail),
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file == null) return fallback;
        return Image.file(file, fit: BoxFit.cover);
      },
    );
  }
}

Widget _appIconCover() => ColoredBox(
  color: const Color(0xFF1A1A2E),
  child: Center(
    child: Image.asset('assets/icon/app/icon.png', width: 96, height: 96),
  ),
);

/// The first frame of a video, paused — the same still the gallery
/// shows for video posts (see [PostVideoThumbnail]). The player is
/// leased from the shared [VideoService] (at most 3 loaded), so
/// tiles that scroll away are evicted like gallery tiles.
class _VideoFirstFrame extends StatelessWidget {
  const _VideoFirstFrame({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);
    return SubStream<bool>(
      create: () => player.initialized,
      keys: [player],
      builder: (context, snapshot) {
        final bool initialized = snapshot.data ?? player.isInitialized;
        if (!initialized) {
          return _referenceMediaPlaceholder(context, Icons.video_library);
        }
        return SizedBox.expand(
          child: LeasedVideo(
            player: player,
            fill: Colors.transparent,
            controls: null,
            // §525: videos keep sounding in the
            // background when leaving the app, like
            // songs (media_kit pauses video surfaces
            // on background by default).
            pauseUponEnteringBackgroundMode: false,
            // §636: tile box is not the video aspect —
            // cover it like the image tiles.
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }
}

/// The full view of one reference: the image at full size, or the
/// video playing in-app, with the title, note, category and medium
/// below. Edit lives here (and on long-press of the grid tile);
/// saving an edit closes the viewer, back on the refreshed grid.
/// URLs also get an open-original action.
/// Shared resolver for reference post links (§149), cached by
/// link so reopening the viewer never re-fetches.
final PublicationLinkResolver _referenceLinkResolver =
    PublicationLinkResolver();

class ReferenceViewerPage extends StatefulWidget {
  const ReferenceViewerPage({
    super.key,
    required this.reference,
    this.localFile,
  });

  final StudioReference reference;

  /// The stored local file, already loaded by the tile (file and
  /// local-video references only). May be null — the viewer resolves
  /// it itself then (see [_viewerMedia]), so the image does not
  /// depend on who opened the page.
  final File? localFile;

  @override
  State<ReferenceViewerPage> createState() => _ReferenceViewerPageState();
}

class _ReferenceViewerPageState extends State<ReferenceViewerPage> {
  bool _grayscale = false;
  bool _flip = false;
  bool _grid = false;

  StudioReference get reference => widget.reference;
  File? get localFile => widget.localFile;

  Future<void> _openEditor(BuildContext context) async {
    final bool? saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (context) => ReferenceEditorPage(reference: reference),
      ),
    );
    if (saved == true && context.mounted) Navigator.of(context).pop(true);
  }

  bool get _isAudio => _isAudioPath(reference.path);

  bool get _isVideo {
    if (reference.kind == StudioReferenceKind.video) {
      if (!isOpenableReferencePath(reference.path)) return true;
      return _isVideoPath(reference.path);
    }
    return reference.kind == StudioReferenceKind.file &&
        _isVideoPath(reference.path);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(reference.title),
          actions: [
            ReferenceShareExportMenu(reference: reference),
            if (isOpenableReferencePath(reference.path))
              IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: context.tr('Open original'),
                onPressed: () => launch(reference.path),
              ),
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: context.tr('Edit reference'),
              onPressed: () => _openEditor(context),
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
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 600),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..scaleByDouble(_flip ? -1 : 1, 1, 1, 1),
                    child: _grayscale
                        ? ColorFiltered(
                            colorFilter: const ColorFilter.matrix(<double>[
                              0.2126,
                              0.7152,
                              0.0722,
                              0,
                              0,
                              0.2126,
                              0.7152,
                              0.0722,
                              0,
                              0,
                              0.2126,
                              0.7152,
                              0.0722,
                              0,
                              0,
                              0,
                              0,
                              0,
                              1,
                              0,
                            ]),
                            child: _viewerMedia(context),
                          )
                        : _viewerMedia(context),
                  ),
                  if (_grid)
                    const Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _StudyGridPainter()),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  avatar: const Icon(Icons.contrast, size: 18),
                  label: Text(context.tr('Grayscale study')),
                  selected: _grayscale,
                  onSelected: (value) => setState(() => _grayscale = value),
                ),
                FilterChip(
                  avatar: const Icon(Icons.flip, size: 18),
                  label: Text(context.tr('Flip study')),
                  selected: _flip,
                  onSelected: (value) => setState(() => _flip = value),
                ),
                FilterChip(
                  avatar: const Icon(Icons.grid_3x3, size: 18),
                  label: Text(context.tr('Grid study')),
                  selected: _grid,
                  onSelected: (value) => setState(() => _grid = value),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              reference.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (reference.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(reference.note),
            ],
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.category),
                    title: Text(context.tr('Category')),
                    subtitle: Text(switch (reference.categoryType) {
                      StudioReferenceCategory.work => 'Work',
                      StudioReferenceCategory.tag =>
                        '#${reference.categoryValue}',
                      StudioReferenceCategory.custom => reference.categoryValue,
                      StudioReferenceCategory.creator => 'Creator',
                    }),
                  ),
                  ListTile(
                    leading: const Icon(Icons.style),
                    title: Text(context.tr('Medium')),
                    subtitle: Text(reference.medium?.label ?? 'Not set'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(context.tr('Kind')),
                    subtitle: Text(reference.kind.label),
                  ),
                  ListTile(
                    leading: const Icon(Icons.link),
                    title: Text(context.tr('Source')),
                    subtitle: Text(
                      isOpenableReferencePath(reference.path)
                          ? Uri.tryParse(reference.path.trim())?.host ?? ''
                          : 'Local file',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (reference.id != null)
              AttachmentSection(
                ownerKind: AttachmentOwner.reference,
                ownerId: '${reference.id}',
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _viewerMedia(BuildContext context) {
    final bool isLocal =
        reference.kind == StudioReferenceKind.file ||
        (reference.kind == StudioReferenceKind.video &&
            !isOpenableReferencePath(reference.path));
    if (isLocal) {
      // The References tiles pre-load the file and pass it in; a
      // caller that doesn't (e.g. the journal's linked content)
      // resolves it here instead of showing a broken image — the
      // viewer must not depend on who opened the page.
      final File? file = localFile;
      if (file != null) {
        return _localMedia(context, file);
      }
      return FutureBuilder<File?>(
        future: StudioRepository(
          database: context.read<AppStorage>().sqlite,
        ).localReferenceFile(reference.path),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _loadingMedia(context);
          }
          final File? resolved = snapshot.data;
          if (resolved == null) {
            return _referenceMediaPlaceholder(
              context,
              Icons.image_not_supported,
            );
          }
          return _localMedia(context, resolved);
        },
      );
    }
    if (_isVideo) {
      return _ReferenceVideoPlayer(url: reference.path);
    }
    if (_isAudio) {
      return MediaAudioPlayer(
        url: reference.path,
        fallback: SiteFavicon(url: reference.path, size: 96),
      );
    }
    // §149: a reference saved from a post link stores the post
    // page URL, not an image — resolve it like the tile does
    // and show the post's cover (tap opens the post), instead
    // of feeding the page URL to the image loader, which
    // showed a broken image when opened from a folder.
    if (parseCharacterPublicationLink(reference.path) != null) {
      return FutureBuilder<PublicationLinkResolution>(
        future: _referenceLinkResolver.resolve(reference.path),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return _loadingMedia(context);
          }
          final PublicationLinkResolution? resolution = snapshot.data;
          if (resolution is PublicationLinkResolved) {
            final String? cover = publicationPostCoverUrl(resolution.post);
            if (cover != null) {
              return InkWell(
                onTap: () => pushResolvedPostDetail(context, resolution.post),
                child: CachedNetworkImage(
                  imageUrl: cover,
                  httpHeaders: mediaHttpHeaders(cover),
                  cacheManager: context.read<BaseCacheManager>(),
                  fit: BoxFit.contain,
                  placeholder: (context, url) => _loadingMedia(context),
                  errorWidget: (context, url, error) =>
                      _referenceMediaPlaceholder(
                        context,
                        Icons.image_not_supported,
                      ),
                ),
              );
            }
          }
          if (resolution is PublicationLinkFailed) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.image_not_supported, size: 64),
                    const SizedBox(height: 12),
                    Text(resolution.message, textAlign: TextAlign.center),
                  ],
                ),
              ),
            );
          }
          return _referenceMediaPlaceholder(context, Icons.image_not_supported);
        },
      );
    }
    return InkWell(
      onTap: () => openMediaViewer(
        context,
        imageUrl: reference.path,
        caption: reference.title,
        title: context.tr('Image'),
      ),
      child: CachedNetworkImage(
        imageUrl: reference.path,
        httpHeaders: mediaHttpHeaders(reference.path),
        // The app's cache manager, like the gallery: the default
        // manager would open its own cache directory.
        cacheManager: context.read<BaseCacheManager>(),
        fit: BoxFit.contain,
        placeholder: (context, url) => _loadingMedia(context),
        errorWidget: (context, url, error) =>
            _referenceMediaPlaceholder(context, Icons.image_not_supported),
      ),
    );
  }

  Widget _localMedia(BuildContext context, File file) {
    if (_isVideo) {
      return _ReferenceVideoPlayer(url: file.path);
    }
    if (_isAudio) {
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      return MediaAudioPlayer(
        url: file.path,
        cover: reference.thumbnailPath == null
            ? null
            : _ReferenceThumbnail(
                reference: reference,
                repository: repository,
                fallback: _appIconCover(),
              ),
        fallback: Image.asset(
          'assets/icon/app/icon.png',
          width: 120,
          height: 120,
        ),
      );
    }
    if (!_isImagePath(reference.path)) {
      // PDF opens in the in-app viewer (§298); any other
      // non-image file offers the system viewer instead of a
      // broken image.
      final bool pdf = _isPdfPath(reference.path);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(pdf ? Icons.picture_as_pdf : Icons.attach_file, size: 64),
              const SizedBox(height: 12),
              Text(
                pdf ? 'PDF document' : 'File',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => openLocalReferenceFile(
                  context,
                  file,
                  type: pdf ? 'application/pdf' : null,
                ),
                icon: const Icon(Icons.open_in_new),
                label: Text(context.tr('Open')),
              ),
            ],
          ),
        ),
      );
    }
    return InkWell(
      onTap: () => openMediaViewer(
        context,
        file: file,
        caption: reference.title,
        title: context.tr('Image'),
      ),
      child: Image.file(
        file,
        fit: BoxFit.contain,
        errorBuilder: (context, _, _) =>
            _referenceMediaPlaceholder(context, Icons.image_not_supported),
      ),
    );
  }
}

/// A video playing in-app (see [PostDetailVideo]): tap toggles
/// play/pause, with the gallery's play button overlay.
class _ReferenceVideoPlayer extends StatelessWidget {
  const _ReferenceVideoPlayer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => player.state.playing ? player.pause() : player.play(),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            LeasedVideo(
              player: player,
              fill: Colors.transparent,
              controls: null,
              // §525: videos keep sounding in the
              // background when leaving the app, like
              // songs (media_kit pauses video surfaces
              // on background by default).
              pauseUponEnteringBackgroundMode: false,
            ),
            VideoButton(player: player),
          ],
        ),
      ),
    );
  }
}

class _StudyGridPainter extends CustomPainter {
  const _StudyGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = const Color(0x88FFFFFF)
      ..strokeWidth = 1;
    for (int i = 1; i < 3; i++) {
      final double x = size.width * i / 3;
      final double y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// §664 project canvas: the current filtered references on
/// a pan/zoom board. Drag a tile to arrange the board for
/// this session; opening/editing reuses the same tile.
class ReferenceCanvasPage extends StatefulWidget {
  const ReferenceCanvasPage({
    super.key,
    required this.references,
    required this.repository,
    required this.resolveLink,
    required this.onEdit,
    required this.onOpenViewer,
    required this.onRetryLink,
  });

  final List<StudioReference> references;
  final StudioRepository repository;
  final Future<PublicationLinkResolution> Function(StudioReference) resolveLink;
  final Future<void> Function(StudioReference) onEdit;
  final void Function(StudioReference, {File? localFile}) onOpenViewer;
  final void Function(StudioReference) onRetryLink;

  @override
  State<ReferenceCanvasPage> createState() => _ReferenceCanvasPageState();
}

class _ReferenceCanvasPageState extends State<ReferenceCanvasPage> {
  final Map<int, Offset> _offsets = {};

  Offset _offsetFor(int index, StudioReference reference) {
    return _offsets[reference.id ?? -index - 1] ??
        Offset(24 + (index % 4) * 244, 24 + (index ~/ 4) * 292);
  }

  @override
  Widget build(BuildContext context) {
    final int rows = (widget.references.length / 4).ceil();
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Reference canvas'))),
      ),
      body: widget.references.isEmpty
          ? Center(child: Text(context.tr('No references match')))
          : InteractiveViewer(
              constrained: false,
              minScale: 0.35,
              maxScale: 2.5,
              boundaryMargin: const EdgeInsets.all(240),
              child: SizedBox(
                width: 1024,
                height: 48 + rows * 292,
                child: Stack(
                  children: [
                    for (int i = 0; i < widget.references.length; i++)
                      Positioned(
                        left: _offsetFor(i, widget.references[i]).dx,
                        top: _offsetFor(i, widget.references[i]).dy,
                        width: 220,
                        height: 264,
                        child: GestureDetector(
                          onPanUpdate: (details) {
                            final StudioReference reference =
                                widget.references[i];
                            final int key = reference.id ?? -i - 1;
                            setState(() {
                              _offsets[key] =
                                  _offsetFor(i, reference) + details.delta;
                            });
                          },
                          child: _ReferenceGridTile(
                            reference: widget.references[i],
                            repository: widget.repository,
                            resolveLink: widget.resolveLink,
                            onEdit: () => widget.onEdit(widget.references[i]),
                            onOpenViewer: ({File? localFile}) =>
                                widget.onOpenViewer(
                                  widget.references[i],
                                  localFile: localFile,
                                ),
                            onRetryLink: () =>
                                widget.onRetryLink(widget.references[i]),
                            showFolderMenu: false,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Adds a new reference or edits an existing one.
///
/// A file picked from the device is copied into the app only when
/// the reference is saved, so cancelling leaves no orphan files
/// behind. URL/link references store the URL as-is. A video
/// reference is either a video file from the device (same local
/// flow as a file reference), a video post URL from any supported
/// source, or a YouTube link — the tile opens the link in the
/// browser.
class ReferenceEditorPage extends StatefulWidget {
  const ReferenceEditorPage({
    super.key,
    this.reference,
    this.workId,
    this.creatorItemKey,
  });

  final StudioReference? reference;

  /// Pre-links the new reference to this work (opened from a work
  /// detail page).
  final int? workId;

  /// §409: pre-links the new reference to this Creator element.
  final String? creatorItemKey;

  @override
  State<ReferenceEditorPage> createState() => _ReferenceEditorPageState();
}

class _ReferenceEditorPageState extends State<ReferenceEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<ReferenceEditorPage> {
  Map<String, TextEditingController> get _draftControllers => {
    'title': _titleController,
    'path': _pathController,
    'note': _noteController,
    'categoryValue': _categoryValueController,
  };

  @override
  String get draftKey => widget.reference?.id != null
      ? 'editor_draft_1083_reference_edit_${widget.reference!.id}'
      : 'editor_draft_1083_reference_new';

  @override
  bool get draftIsNew => widget.reference == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'controllers': draftControllersJson(_draftControllers),
    'kind': _kind.name,
    'category': _category.name,
    'workId': _workId,
    'medium': _medium?.name,
    'thumbnailRemoved': _thumbnailRemoved,
    'existingRemoved': _existingRemoved,
    'nsfw': _nsfw,
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    applyDraftControllers(_draftControllers, json);
    setState(() {
      _kind = draftEnum(StudioReferenceKind.values, json['kind'], _kind);
      _category = draftEnum(
        StudioReferenceCategory.values,
        json['category'],
        _category,
      );
      _workId = json['workId'] as int?;
      _medium = draftEnumOrNull(StudioMedium.values, json['medium']);
      _thumbnailRemoved = json['thumbnailRemoved'] as bool? ?? false;
      _existingRemoved = json['existingRemoved'] as bool? ?? false;
      _nsfw = json['nsfw'] as bool? ?? false;
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      draftControllersEmpty(json);

  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.reference?.title ?? '',
  );
  late final TextEditingController _pathController = TextEditingController(
    text: _initialPathText(),
  );
  late final TextEditingController _noteController = TextEditingController(
    text: widget.reference?.note ?? '',
  );
  late final TextEditingController _categoryValueController =
      TextEditingController(
        text: widget.reference?.categoryValue ?? widget.creatorItemKey ?? '',
      );

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late StudioReferenceKind _kind =
      widget.reference?.kind ?? StudioReferenceKind.link;

  late StudioReferenceCategory _category = initialReferenceCategory(
    reference: widget.reference,
    workId: widget.workId,
    creatorItemKey: widget.creatorItemKey,
  );

  late int? _workId = widget.reference?.workId ?? widget.workId;

  /// Optional medium of the referenced work (null = unset). The
  /// picker shows for every kind: a file, image URL, link or
  /// video reference all point at a work, so all of them can
  /// carry a medium.
  late StudioMedium? _medium = widget.reference?.medium;

  PlatformFile? _pendingFile;

  /// User-assigned thumbnail for imported audio/video: a pending
  /// pick, or the stored one unless cleared in this form.
  PlatformFile? _pendingThumbnail;
  bool _thumbnailRemoved = false;

  /// The preview's delete button removed the reference's stored
  /// local file from this form: saving then needs a new pick (a
  /// file reference) or a URL (a video reference), and the old
  /// file is deleted once the save succeeds.
  bool _existingRemoved = false;

  /// The local file the reference being edited was stored with,
  /// if any — regardless of whether the preview's delete button
  /// removed it from this form.
  String? get _storedLocalName {
    final StudioReference? reference = widget.reference;
    if (reference == null) return null;
    if (reference.isLocal) return reference.path;
    if (reference.kind == StudioReferenceKind.video &&
        reference.path.isNotEmpty &&
        !isOpenableReferencePath(reference.path)) {
      return reference.path;
    }
    return null;
  }

  /// The stored local file, resolved once: the editor's preview
  /// reads it from a cached future so a rebuild (typing in a
  /// field) does not re-run the lookup and flash the placeholder.
  late final Future<File?>? _existingFileFuture = _storedLocalName == null
      ? null
      : _repository.localReferenceFile(_storedLocalName!);

  bool _saving = false;
  late bool _nsfw =
      widget.reference?.id != null &&
      ContentMarks.instance.isElementNsfw('reference:${widget.reference!.id}');

  String? _formError;

  /// The URL field starts with the stored path, except for a
  /// local file/video reference, whose path is a file name in the
  /// references folder, not a URL.
  String _initialPathText() {
    final StudioReference? reference = widget.reference;
    if (reference == null) return '';
    if (reference.isLocal) return '';
    if (reference.kind == StudioReferenceKind.video &&
        !isOpenableReferencePath(reference.path)) {
      return '';
    }
    return reference.path;
  }

  /// Whether the reference being edited already has a local file
  /// (a file reference, or a video reference whose path is a file
  /// name rather than a URL) — such a file is kept when saving
  /// without picking a new one, unless the preview's delete
  /// button removed it from this form.
  bool get _hasLocalFile => _storedLocalName != null && !_existingRemoved;

  /// The stored local file name, if the reference being edited has
  /// one.
  String? get _existingLocalName =>
      _hasLocalFile ? widget.reference!.path : null;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers(_draftControllers.values.toList());
  }

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    _pathController.dispose();
    _noteController.dispose();
    _categoryValueController.dispose();
    super.dispose();
  }

  String _kindHelp(StudioReferenceKind kind) => switch (kind) {
    StudioReferenceKind.file => 'A file copied into the app.',
    StudioReferenceKind.url => 'An image URL.',
    StudioReferenceKind.link => 'Any link — a post, a board, a document…',
    StudioReferenceKind.video =>
      'A video file from the device, a video post URL from any '
          'supported source, or a YouTube link. Links open in the '
          'browser.',
  };

  Future<void> _pickFile() async {
    // On Android the picker can return a content URI it cannot
    // resolve to a path (PlatformFile.path == null, e.g. picking
    // from Google Photos): withData keeps the bytes so the file
    // still saves instead of being silently dropped (same fix as
    // the template editor).
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: _kind == StudioReferenceKind.video
            ? 'Pick a video file'
            : 'Pick a reference file',
        // Video references only accept video files; other file
        // references accept any file, as before.
        type: _kind == StudioReferenceKind.video
            ? FileType.video
            : FileType.any,
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Could not pick a file: $e');
      return;
    }
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked == null || !mounted) return;
    if (picked.path == null && picked.bytes == null) {
      setState(
        () => _formError =
            'That file could not be read. Try another file or another app.',
      );
      return;
    }
    setState(() {
      _pendingFile = picked;
      _formError = null;
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = picked.name;
      }
    });
  }

  Future<void> _pickThumbnail() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick a thumbnail image',
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'],
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Could not pick a thumbnail: $e');
      return;
    }
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked == null || !mounted) return;
    if (picked.path == null && picked.bytes == null) {
      setState(
        () =>
            _formError = 'That thumbnail could not be read. Try another file.',
      );
      return;
    }
    setState(() {
      _pendingThumbnail = picked;
      _thumbnailRemoved = false;
      _formError = null;
    });
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the reference a title.');
      return;
    }
    // The category decides what the work link is: Work stores the
    // linked work id (and '' as the value), Tag stores the tag
    // string, Custom stores the free text — both with no work.
    String categoryValue = '';
    int? workId;
    switch (_category) {
      case StudioReferenceCategory.work:
        workId = _workId;
      case StudioReferenceCategory.tag:
        categoryValue = _categoryValueController.text.trim();
        if (categoryValue.isEmpty) {
          setState(() => _formError = 'Write the tag first.');
          return;
        }
      case StudioReferenceCategory.custom:
        categoryValue = _categoryValueController.text.trim();
        if (categoryValue.isEmpty) {
          setState(() => _formError = 'Write the custom category first.');
          return;
        }
      case StudioReferenceCategory.creator:
        categoryValue =
            widget.creatorItemKey ??
            (widget.reference?.categoryType == StudioReferenceCategory.creator
                ? widget.reference!.categoryValue
                : _categoryValueController.text.trim());
        if (categoryValue.isEmpty) {
          setState(
            () => _formError =
                'Open this reference from a Creator element to link it.',
          );
          return;
        }
    }
    String path = _pathController.text.trim();
    if (_kind == StudioReferenceKind.file) {
      if (_pendingFile == null && !_hasLocalFile) {
        setState(() => _formError = 'Pick a file first.');
        return;
      }
    } else if (_kind == StudioReferenceKind.video) {
      if (_pendingFile == null && path.isEmpty && !_hasLocalFile) {
        setState(
          () => _formError = 'Pick a video file or paste a video URL first.',
        );
        return;
      }
      if (_pendingFile == null && path.isNotEmpty) {
        final Uri? uri = Uri.tryParse(path);
        if (uri == null ||
            (uri.scheme != 'http' && uri.scheme != 'https') ||
            uri.host.isEmpty) {
          setState(() => _formError = 'That is not a valid video URL.');
          return;
        }
      }
    } else if (path.isEmpty) {
      setState(() => _formError = 'Paste the URL first.');
      return;
    } else {
      final Uri? uri = Uri.tryParse(path);
      if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
        setState(() => _formError = 'That is not a valid URL.');
        return;
      }
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      if (_pendingFile != null) {
        final PlatformFile pending = _pendingFile!;
        if (pending.path != null) {
          path = await _repository.storeLocalReference(
            File(pending.path!),
            pending.name,
          );
        } else if (pending.bytes != null) {
          // Path-less pick (Android content URI): the bytes kept
          // by withData are what gets stored.
          path = await _repository.storeLocalReferenceBytes(
            pending.bytes!,
            pending.name,
          );
        } else {
          throw StateError('The picked file has no readable data.');
        }
      } else if (_hasLocalFile) {
        path = widget.reference!.path;
      }
      String? thumbnailPath = _thumbnailRemoved
          ? null
          : widget.reference?.thumbnailPath;
      if (_pendingThumbnail != null) {
        final PlatformFile pending = _pendingThumbnail!;
        thumbnailPath = pending.path != null
            ? await _repository.storeLocalReference(
                File(pending.path!),
                pending.name,
              )
            : await _repository.storeLocalReferenceBytes(
                pending.bytes!,
                pending.name,
              );
      }
      // Built directly (not copyWith) so clearing the linked work
      // really clears it — copyWith cannot set a nullable field
      // to null.
      final StudioReference reference = StudioReference(
        id: widget.reference?.id,
        title: title,
        kind: _kind,
        path: path,
        note: _noteController.text.trim(),
        medium: _medium,
        workId: workId,
        categoryType: _category,
        categoryValue: categoryValue,
        thumbnailPath: thumbnailPath,
        createdAt: widget.reference?.createdAt,
      );
      if (reference.id == null) {
        final int newId = await _repository.insertReference(reference);
        if (mounted) {
          await chooseImportFolder(
            context,
            section: 'references',
            label: context.tr('References'),
            itemId: '$newId',
          );
        }
        await ContentMarks.instance.setElementNsfw('reference:$newId', _nsfw);
      } else {
        await _repository.updateReference(reference);
        if (reference.id != null)
          await ContentMarks.instance.setElementNsfw(
            'reference:${reference.id}',
            _nsfw,
          );
      }
      // A replaced or removed local file is deleted once the
      // save succeeded — a failed save never loses the old file,
      // and a kind switch away from a file reference leaves no
      // orphan behind.
      final String? oldLocal = _storedLocalName;
      if (oldLocal != null && oldLocal != path) {
        await _repository.deleteLocalReference(oldLocal);
      }
      final String? oldThumbnail = widget.reference?.thumbnailPath;
      if (oldThumbnail != null && oldThumbnail != thumbnailPath) {
        await _repository.deleteLocalReference(oldThumbnail);
      }
      await finishDraft();
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the reference: $e';
      });
    }
  }

  Future<void> _confirmDelete(StudioReference reference) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${reference.title}?'),
        content: Text(
          context.tr(
            'This deletes the reference and its local file, if any. This cannot be undone.',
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
    if (confirmed ?? false) {
      await _repository.deleteReference(reference.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  /// The attached file as one grid tile: the image itself (a
  /// pending pick from its bytes or path, a stored file from the
  /// references folder), a file/video icon when the file is not
  /// an image, the file name below, and a delete button that
  /// removes the file from the form.
  Widget _attachedFileTile() {
    final PlatformFile? pending = _pendingFile;
    if (pending != null) {
      final Widget image;
      if (_isImageFileName(pending.name) && pending.bytes != null) {
        image = Image.memory(pending.bytes!, fit: BoxFit.cover);
      } else if (_isImageFileName(pending.name) && pending.path != null) {
        image = Image.file(File(pending.path!), fit: BoxFit.cover);
      } else {
        image = _fileIconTile(_kind == StudioReferenceKind.video);
      }
      return _FilePreviewTile(
        fileName: pending.name,
        image: image,
        onDelete: _saving ? null : () => setState(() => _pendingFile = null),
      );
    }
    return FutureBuilder<File?>(
      future: _existingFileFuture,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        final Widget image;
        if (file == null) {
          image = snapshot.connectionState == ConnectionState.waiting
              ? const Center(child: CircularProgressIndicator())
              : _fileIconTile(_kind == StudioReferenceKind.video, broken: true);
        } else if (_isImageFileName(_existingLocalName ?? '')) {
          image = Image.file(file, fit: BoxFit.cover);
        } else {
          image = _fileIconTile(_kind == StudioReferenceKind.video);
        }
        return _FilePreviewTile(
          fileName: _existingLocalName ?? '',
          image: image,
          onDelete: _saving
              ? null
              : () => setState(() => _existingRemoved = true),
        );
      },
    );
  }

  Widget _fileIconTile(bool isVideo, {bool broken = false}) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(
      child: Icon(
        broken
            ? Icons.broken_image
            : isVideo
            ? Icons.video_library
            : Icons.insert_drive_file,
        size: 48,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.reference == null;
    final bool isVideo = _kind == StudioReferenceKind.video;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New reference' : 'Edit reference'),
          actions: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _nsfw,
                  onChanged: (v) => setState(() => _nsfw = v ?? false),
                ),
                const Text('NSFW'),
              ],
            ),
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: context.tr('Delete reference'),
                onPressed: _saving
                    ? null
                    : () => _confirmDelete(widget.reference!),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: context.tr('Save reference'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      body: EditorPreviewLayout(
        preview: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_kind == StudioReferenceKind.url &&
                _pathController.text.trim().isNotEmpty)
              Image.network(
                _pathController.text.trim(),
                height: 240,
                fit: BoxFit.contain,
                errorBuilder: (context, _, _) =>
                    const Icon(Icons.broken_image, size: 64),
              ),
            const SizedBox(height: 16),
            Text(
              _titleController.text.trim().isEmpty
                  ? context.tr('Reference')
                  : _titleController.text.trim(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text('${_kind.label} · ${_category.label}'),
            if (_noteController.text.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(_noteController.text.trim()),
            ],
          ],
        ),
        form: LimitedWidthLayout.builder(
          builder: (context) => ListView(
            padding: LimitedWidthLayout.of(
              context,
            ).padding.add(defaultActionListPadding),
            children: [
              if (draftSavedAt != null) ...[
                draftBanner(context, saving: _saving),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Title *',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Kind'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SegmentedButton<StudioReferenceKind>(
                segments: [
                  for (final StudioReferenceKind kind
                      in StudioReferenceKind.values)
                    ButtonSegment(value: kind, label: Text(kind.label)),
                ],
                selected: {_kind},
                onSelectionChanged: _saving
                    ? null
                    : (Set<StudioReferenceKind> value) => setState(() {
                        _kind = value.single;
                        if (_kind == StudioReferenceKind.file) {
                          _pathController.clear();
                        }
                        if (_kind != StudioReferenceKind.file &&
                            _kind != StudioReferenceKind.video) {
                          _pendingFile = null;
                        }
                      }),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_kindHelp(_kind)),
              ),
              const SizedBox(height: 16),
              if (_kind == StudioReferenceKind.file || isVideo) ...[
                // The attached file previews as an image in a grid
                // — even a single image — with its name below and
                // a delete button, never as a list row.
                if (_pendingFile != null || _hasLocalFile) ...[
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    // The tile is the image plus the file name
                    // below it, so it is taller than wide.
                    childAspectRatio: 0.85,
                    children: [_attachedFileTile()],
                  ),
                  const SizedBox(height: 8),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed: _saving ? null : _pickFile,
                    child: Text(isVideo ? 'Pick video' : 'Pick file'),
                  ),
                ),
                if (isVideo) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _pathController,
                    decoration: const InputDecoration(
                      labelText: 'Video URL (or leave empty)',
                      hintText: 'https://…',
                      border: OutlineInputBorder(),
                    ),
                    enabled: !_saving,
                    onChanged: (_) => setState(() {}),
                  ),
                  if (isYouTubeUrl(_pathController.text.trim())) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(Icons.play_circle_outline, size: 20),
                        SizedBox(width: 8),
                        Text(context.tr('YouTube link')),
                      ],
                    ),
                  ],
                ],
              ] else
                TextField(
                  controller: _pathController,
                  decoration: InputDecoration(
                    labelText: _kind == StudioReferenceKind.url
                        ? 'Image URL *'
                        : 'Link *',
                    hintText: 'https://…',
                    border: const OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
              if (_kind == StudioReferenceKind.file || isVideo) ...[
                const SizedBox(height: 16),
                Text(
                  context.tr('Thumbnail (audio/video)'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _pendingThumbnail != null
                      ? _pendingThumbnail!.name
                      : !_thumbnailRemoved &&
                            widget.reference?.thumbnailPath != null
                      ? 'Custom thumbnail assigned'
                      : isVideo
                      ? 'No thumbnail: a frame of the video is used.'
                      : 'No thumbnail: the app icon is used for audio.',
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton.tonal(
                      onPressed: _saving ? null : _pickThumbnail,
                      child: Text(context.tr('Pick thumbnail')),
                    ),
                    if (_pendingThumbnail != null ||
                        (!_thumbnailRemoved &&
                            widget.reference?.thumbnailPath != null)) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _pendingThumbnail = null;
                                _thumbnailRemoved = true;
                              }),
                        child: Text(context.tr('Remove')),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(
                  labelText: 'Note',
                  hintText: context.tr('What is this reference for?'),
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<StudioMedium?>(
                initialValue: _medium,
                // Expanded so the long hint ('Digital, tradicional o
                // mixto…') never overflows the field's width.
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Medio',
                  hintText: 'Digital, tradicional o mixto (opcional)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<StudioMedium?>(
                    child: Text('Sin definir'),
                  ),
                  for (final StudioMedium medium in StudioMedium.values)
                    DropdownMenuItem(value: medium, child: Text(medium.label)),
                ],
                onChanged: _saving
                    ? null
                    : (StudioMedium? value) => setState(() => _medium = value),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Category'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SegmentedButton<StudioReferenceCategory>(
                segments: [
                  for (final StudioReferenceCategory category
                      in StudioReferenceCategory.values)
                    ButtonSegment(value: category, label: Text(category.label)),
                ],
                selected: {_category},
                onSelectionChanged: _saving
                    ? null
                    : (Set<StudioReferenceCategory> value) => setState(() {
                        final StudioReferenceCategory next = value.single;
                        if (next != widget.reference?.categoryType) {
                          _categoryValueController.clear();
                        }
                        _category = next;
                      }),
              ),
              const SizedBox(height: 16),
              switch (_category) {
                StudioReferenceCategory.work => FutureBuilder<List<StudioWork>>(
                  future: _worksFuture,
                  builder: (context, snapshot) {
                    // The dropdown mounts only once the works are
                    // loaded: while they load, no item matches a
                    // pre-linked work id and the dropdown would
                    // assert that exactly one item has the value.
                    // The value is also clamped to a work that is
                    // actually in the list (a deleted work falls
                    // back to 'No work').
                    if (!snapshot.hasData) {
                      return const LinearProgressIndicator();
                    }
                    final List<StudioWork> works = snapshot.data!;
                    return DropdownButtonFormField<int?>(
                      initialValue: works.any((work) => work.id == _workId)
                          ? _workId
                          : null,
                      // Expanded so a long work title never overflows
                      // the field's width.
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Linked work',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem<int?>(
                          child: Text(context.tr('No work')),
                        ),
                        for (final StudioWork work in works)
                          DropdownMenuItem<int?>(
                            value: work.id,
                            child: Text('${work.kind.label}: ${work.title}'),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (int? value) => setState(() => _workId = value),
                    );
                  },
                ),
                StudioReferenceCategory.tag => TextField(
                  controller: _categoryValueController,
                  decoration: InputDecoration(
                    labelText: 'Tag *',
                    hintText: context.tr('e.g. twilight_sparkle'),
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                StudioReferenceCategory.custom => TextField(
                  controller: _categoryValueController,
                  decoration: InputDecoration(
                    labelText: 'Custom category *',
                    hintText: context.tr('e.g. Pose ideas'),
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                StudioReferenceCategory.creator => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.brush_outlined),
                  title: Text(context.tr('Linked to this Creator element')),
                  subtitle: Text(
                    context.tr(
                      'It will appear in From the artist on that element.',
                    ),
                  ),
                ),
              },
              if (_formError != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('• $_formError'),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(_saving ? 'Saving…' : 'Save reference'),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

/// One attached file in an editor, drawn as a grid tile: the
/// image (or icon) fills the tile, the file name sits below it,
/// and a delete button in the corner removes the file from the
/// form. The manual editor uses the same shape for its attached
/// files.
class _FilePreviewTile extends StatelessWidget {
  const _FilePreviewTile({
    required this.fileName,
    required this.image,
    required this.onDelete,
  });

  final String fileName;

  final Widget image;

  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Theme.of(context).colorScheme.surface.withAlpha(200),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onDelete,
                    child: Tooltip(
                      message: context.tr('Remove file'),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.delete,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
