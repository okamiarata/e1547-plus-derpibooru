import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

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
}) {
  if (reference != null) return reference.categoryType;
  if (workId != null) return StudioReferenceCategory.work;
  return StudioReferenceCategory.custom;
}

/// Whether [path] is an openable http(s) URL — as opposed to a
/// local file name stored for a file reference or a local video
/// reference.
bool isOpenableReferencePath(String path) {
  final Uri? uri = Uri.tryParse(path.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

/// The reference library: saved images, files, links and videos,
/// each filed under a work, a tag or a free-text custom category.
///
/// Local files are copied into the app support directory's
/// `studio_references/` folder. Tap a reference to edit it; the
/// open button on URL/link/video references opens the URL in the
/// browser. The + button adds a new one.
class ReferencesPage extends StatefulWidget {
  const ReferencesPage({super.key});

  @override
  State<ReferencesPage> createState() => _ReferencesPageState();
}

class _ReferencesPageState extends State<ReferencesPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioReference>> _referencesFuture = _load();

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  final TextEditingController _searchController = TextEditingController();

  int? _workFilter;

  /// Tag/custom category value to filter by (null = all).
  String? _categoryFilter;

  /// Medium to filter by (null = all media).
  StudioMedium? _mediumFilter;

  String _query = '';

  Future<List<StudioReference>> _load() => _repository.allReferences();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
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

  Future<void> _openEditor([StudioReference? reference]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ReferenceEditorPage(reference: reference),
      ),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('References')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip: 'Add reference',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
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
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search title, note or category',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: 8),
                    FutureBuilder<List<StudioWork>>(
                      future: _worksFuture,
                      builder: (context, snapshot) {
                        final List<StudioWork> works = snapshot.data ?? [];
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: const Text('All'),
                                selected: _workFilter == null,
                                onSelected: (_) =>
                                    setState(() => _workFilter = null),
                              ),
                              for (final StudioWork work in works) ...[
                                const SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text(work.title),
                                  selected: _workFilter == work.id,
                                  onSelected: (_) =>
                                      setState(() => _workFilter = work.id),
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
                            final String value = reference.categoryValue.trim();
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
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: const Text('All categories'),
                                selected: _categoryFilter == null,
                                onSelected: (_) =>
                                    setState(() => _categoryFilter = null),
                              ),
                              for (final MapEntry<String, bool> entry
                                  in values.entries) ...[
                                const SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text(
                                    entry.value ? '#${entry.key}' : entry.key,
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
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All media'),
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
                  builder: (context, _, _) =>
                      FutureBuilder<List<StudioReference>>(
                        future: _referencesFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: HexagonalLoadingIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return const IconMessage(
                              icon: Icon(Icons.warning_amber),
                              title: Text('Failed to load references'),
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
                                        label: const Text('Add reference'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }
                          return ListView.builder(
                            padding: LimitedWidthLayout.of(
                              context,
                            ).padding.add(defaultActionListPadding),
                            itemCount: references.length,
                            itemBuilder: (context, index) =>
                                _referenceTile(references[index]),
                          );
                        },
                      ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _referenceTile(StudioReference reference) {
    return Card(
      child: ListTile(
        leading: Icon(switch (reference.kind) {
          StudioReferenceKind.file => Icons.image,
          StudioReferenceKind.url => Icons.image_search,
          StudioReferenceKind.link => Icons.link,
          StudioReferenceKind.video => Icons.video_library,
        }),
        title: Text(reference.title),
        subtitle: Text(
          [
            reference.kind.label,
            if (reference.medium != null) reference.medium!.label,
            if (reference.kind == StudioReferenceKind.video &&
                isYouTubeUrl(reference.path))
              'YouTube',
            if (reference.categoryType == StudioReferenceCategory.tag &&
                reference.categoryValue.isNotEmpty)
              '#${reference.categoryValue}',
            if (reference.categoryType == StudioReferenceCategory.custom &&
                reference.categoryValue.isNotEmpty)
              reference.categoryValue,
            if (reference.note.isNotEmpty) reference.note,
          ].join(' • '),
        ),
        trailing: isOpenableReferencePath(reference.path)
            ? IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: 'Open link',
                onPressed: () => launch(reference.path),
              )
            : null,
        onTap: () => _openEditor(reference),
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
  const ReferenceEditorPage({super.key, this.reference, this.workId});

  final StudioReference? reference;

  /// Pre-links the new reference to this work (opened from a work
  /// detail page).
  final int? workId;

  @override
  State<ReferenceEditorPage> createState() => _ReferenceEditorPageState();
}

class _ReferenceEditorPageState extends State<ReferenceEditorPage> {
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
      TextEditingController(text: widget.reference?.categoryValue ?? '');

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late StudioReferenceKind _kind =
      widget.reference?.kind ?? StudioReferenceKind.link;

  late StudioReferenceCategory _category = initialReferenceCategory(
    reference: widget.reference,
    workId: widget.workId,
  );

  late int? _workId = widget.reference?.workId ?? widget.workId;

  /// Optional medium of the referenced work (null = unset). The
  /// picker shows for every kind: a file, image URL, link or
  /// video reference all point at a work, so all of them can
  /// carry a medium.
  late StudioMedium? _medium = widget.reference?.medium;

  PlatformFile? _pendingFile;

  bool _saving = false;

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
  /// without picking a new one.
  bool get _hasLocalFile {
    final StudioReference? reference = widget.reference;
    if (reference == null) return false;
    if (reference.isLocal) return true;
    return reference.kind == StudioReferenceKind.video &&
        reference.path.isNotEmpty &&
        !isOpenableReferencePath(reference.path);
  }

  /// The stored local file name, if the reference being edited has
  /// one.
  String? get _existingLocalName =>
      _hasLocalFile ? widget.reference!.path : null;

  @override
  void dispose() {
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
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: _kind == StudioReferenceKind.video
          ? 'Pick a video file'
          : 'Pick a reference file',
      // Video references only accept video files; other file
      // references accept any file, as before.
      type: _kind == StudioReferenceKind.video ? FileType.video : FileType.any,
    );
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked == null || picked.path == null || !mounted) return;
    setState(() {
      _pendingFile = picked;
      if (_titleController.text.trim().isEmpty) {
        _titleController.text = picked.name;
      }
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
        path = await _repository.storeLocalReference(
          File(_pendingFile!.path!),
          _pendingFile!.name,
        );
      } else if (_hasLocalFile) {
        path = widget.reference!.path;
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
        createdAt: widget.reference?.createdAt,
      );
      if (reference.id == null) {
        await _repository.insertReference(reference);
      } else {
        await _repository.updateReference(reference);
      }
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
        content: const Text(
          'This deletes the reference and its local file, if any. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteReference(reference.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.reference == null;
    final bool isVideo = _kind == StudioReferenceKind.video;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New reference' : 'Edit reference'),
          actions: [
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: 'Delete reference',
                onPressed: _saving
                    ? null
                    : () => _confirmDelete(widget.reference!),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save reference',
              onPressed: _saving ? null : _save,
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
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title *',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            const Text('Kind', style: TextStyle(fontWeight: FontWeight.bold)),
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
              Card(
                child: ListTile(
                  leading: Icon(
                    isVideo ? Icons.video_library : Icons.attach_file,
                  ),
                  title: Text(
                    _pendingFile?.name ??
                        _existingLocalName ??
                        'No file picked',
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: _saving ? null : _pickFile,
                    child: Text(isVideo ? 'Pick video' : 'Pick file'),
                  ),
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
                  const Row(
                    children: [
                      Icon(Icons.play_circle_outline, size: 20),
                      SizedBox(width: 8),
                      Text('YouTube link'),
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
            const SizedBox(height: 16),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'What is this reference for?',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<StudioMedium?>(
              initialValue: _medium,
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
            const Text(
              'Category',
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
                  final List<StudioWork> works = snapshot.data ?? [];
                  return DropdownButtonFormField<int?>(
                    initialValue: _workId,
                    decoration: const InputDecoration(
                      labelText: 'Linked work',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(child: Text('No work')),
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
                decoration: const InputDecoration(
                  labelText: 'Tag *',
                  hintText: 'e.g. twilight_sparkle',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              StudioReferenceCategory.custom => TextField(
                controller: _categoryValueController,
                decoration: const InputDecoration(
                  labelText: 'Custom category *',
                  hintText: 'e.g. Pose ideas',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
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
    );
  }
}
