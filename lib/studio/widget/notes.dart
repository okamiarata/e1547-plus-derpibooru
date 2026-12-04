import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The Journal / Notes page: annotations, optionally linked to a
/// request or a project. Tap a note to edit it; the + button adds
/// a new one.
class JournalPage extends StatefulWidget {
  const JournalPage({super.key});

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioNote>> _notesFuture = _load();

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  final TextEditingController _searchController = TextEditingController();

  int? _workFilter;

  String _query = '';

  Future<List<StudioNote>> _load() => _repository.allNotes();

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
      _notesFuture = _load();
      _worksFuture = _repository.allWorks();
    });
  }

  List<StudioNote> _filtered(List<StudioNote> notes) {
    final String query = _query.trim().toLowerCase();
    return notes.where((note) {
      if (_workFilter != null && note.workId != _workFilter) return false;
      if (query.isEmpty) return true;
      final String haystack = [note.title, note.body].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

  Future<void> _openEditor([StudioNote? note]) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => NoteEditorPage(note: note)));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Journal / Notes')),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip: 'Add note',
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
                        hintText: 'Search title or text',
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
                  builder: (context, _, _) => FutureBuilder<List<StudioNote>>(
                    future: _notesFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: HexagonalLoadingIndicator());
                      }
                      if (snapshot.hasError) {
                        return const IconMessage(
                          icon: Icon(Icons.warning_amber),
                          title: Text('Failed to load notes'),
                        );
                      }
                      final List<StudioNote> notes = _filtered(
                        snapshot.data ?? [],
                      );
                      if (notes.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.note, size: 48),
                                const SizedBox(height: 16),
                                Text(
                                  (snapshot.data ?? []).isEmpty
                                      ? 'No notes yet'
                                      : 'No notes match',
                                  style: Theme.of(context).textTheme.titleLarge,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  (snapshot.data ?? []).isEmpty
                                      ? 'Write down ideas and annotations, '
                                            'and link them to a request or '
                                            'a project.'
                                      : 'Try a different search or filter.',
                                  textAlign: TextAlign.center,
                                ),
                                if ((snapshot.data ?? []).isEmpty) ...[
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: () => _openEditor(),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add note'),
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
                        itemCount: notes.length,
                        itemBuilder: (context, index) =>
                            _noteTile(notes[index]),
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

  Widget _noteTile(StudioNote note) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.note),
        title: Text(note.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (note.body.isNotEmpty)
              Text(note.body, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              DateFormatting.named(note.updatedAt),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        onTap: () => _openEditor(note),
      ),
    );
  }
}

/// Adds a new note or edits an existing one.
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({super.key, this.note, this.workId});

  final StudioNote? note;

  /// Pre-links the new note to this work (opened from a work
  /// detail page).
  final int? workId;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.note?.title ?? '',
  );
  late final TextEditingController _bodyController = TextEditingController(
    text: widget.note?.body ?? '',
  );

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late int? _workId = widget.note?.workId ?? widget.workId;

  bool _saving = false;

  String? _formError;

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the note a title.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      // Built directly (not copyWith) so clearing the linked work
      // really clears it — copyWith cannot set a nullable field
      // to null.
      final StudioNote note = StudioNote(
        id: widget.note?.id,
        title: title,
        body: _bodyController.text.trim(),
        workId: _workId,
        createdAt: widget.note?.createdAt,
        updatedAt: widget.note?.updatedAt,
      );
      if (note.id == null) {
        await _repository.insertNote(note);
      } else {
        await _repository.updateNote(note);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the note: $e';
      });
    }
  }

  Future<void> _confirmDelete(StudioNote note) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${note.title}?'),
        content: const Text('This deletes the note. This cannot be undone.'),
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
      await _repository.deleteNote(note.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.note == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New note' : 'Edit note'),
          actions: [
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: 'Delete note',
                onPressed: _saving ? null : () => _confirmDelete(widget.note!),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save note',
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
            TextField(
              controller: _bodyController,
              decoration: const InputDecoration(
                labelText: 'Note',
                border: OutlineInputBorder(),
              ),
              maxLines: null,
              minLines: 8,
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<StudioWork>>(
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
              label: Text(_saving ? 'Saving…' : 'Save note'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
