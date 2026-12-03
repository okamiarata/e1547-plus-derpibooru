import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// The reference library: saved images, files and links, each
/// optionally linked to a request or a project.
///
/// Local files are copied into the app support directory's
/// `studio_references/` folder. Tap a reference to edit it; the
/// open button on URL/link references opens the URL in the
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

  List<StudioReference> _filtered(List<StudioReference> references) {
    final String query = _query.trim().toLowerCase();
    return references.where((reference) {
      if (_workFilter != null && reference.workId != _workFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final String haystack = [
        reference.title,
        reference.note,
        reference.path,
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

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
                        hintText: 'Search title or note',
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
                                          ? 'Save reference images, files '
                                                'and links here, and link '
                                                'them to a request or a '
                                                'project.'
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
        }),
        title: Text(reference.title),
        subtitle: Text(
          [
            reference.kind.label,
            if (reference.note.isNotEmpty) reference.note,
          ].join(' • '),
        ),
        trailing: reference.isLocal
            ? null
            : IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: 'Open link',
                onPressed: () => launch(reference.path),
              ),
        onTap: () => _openEditor(reference),
      ),
    );
  }
}

/// Adds a new reference or edits an existing one.
///
/// A file picked from the device is copied into the app only when
/// the reference is saved, so cancelling leaves no orphan files
/// behind. URL/link references store the URL as-is.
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
    text: widget.reference?.isLocal ?? false
        ? ''
        : widget.reference?.path ?? '',
  );
  late final TextEditingController _noteController = TextEditingController(
    text: widget.reference?.note ?? '',
  );

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late StudioReferenceKind _kind =
      widget.reference?.kind ?? StudioReferenceKind.link;

  late int? _workId = widget.reference?.workId ?? widget.workId;

  PlatformFile? _pendingFile;

  bool _saving = false;

  String? _formError;

  @override
  void dispose() {
    _titleController.dispose();
    _pathController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick a reference file',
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
    String path = _pathController.text.trim();
    if (_kind == StudioReferenceKind.file) {
      if (_pendingFile == null && widget.reference?.isLocal != true) {
        setState(() => _formError = 'Pick a file first.');
        return;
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
      } else if (widget.reference?.isLocal ?? false) {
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
        workId: _workId,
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
                    }),
            ),
            const SizedBox(height: 16),
            if (_kind == StudioReferenceKind.file) ...[
              Card(
                child: ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(
                    _pendingFile?.name ??
                        widget.reference?.path ??
                        'No file picked',
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: _saving ? null : _pickFile,
                    child: const Text('Pick file'),
                  ),
                ),
              ),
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
            FutureBuilder<List<StudioWork>>(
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
