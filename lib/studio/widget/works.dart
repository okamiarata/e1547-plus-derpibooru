import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';

/// The Requests page (commission requests, art trades and personal
/// works) and the Projects page (personal projects) share this
/// page: one list of [StudioWork] filtered by [kinds].
///
/// A work's life is Pending → In progress → Done (it then waits on
/// the Finished page) → Delivered / Published. Tap a work to open
/// its detail page; the + button adds a new one.
class WorksPage extends StatefulWidget {
  const WorksPage({super.key, required this.kinds, required this.title});

  final List<StudioWorkKind> kinds;

  final String title;

  @override
  State<WorksPage> createState() => _WorksPageState();
}

class _WorksPageState extends State<WorksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioWork>> _worksFuture = _load();

  final TextEditingController _searchController = TextEditingController();

  StudioWorkStatus? _statusFilter;

  /// Medium chip filter (null = All).
  StudioMedium? _mediumFilter;

  String _query = '';

  Future<List<StudioWork>> _load() => _repository.allWorks(kinds: widget.kinds);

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
    setState(() => _worksFuture = _load());
  }

  List<StudioWork> _filtered(List<StudioWork> works) {
    final String query = _query.trim().toLowerCase();
    return works.where((work) {
      if (_statusFilter != null && work.status != _statusFilter) {
        return false;
      }
      if (!studioMediumMatches(_mediumFilter, work.medium)) {
        return false;
      }
      if (query.isEmpty) return true;
      final String haystack = [
        work.title,
        work.requester,
        work.description,
        work.technique,
        ...work.tags,
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

  Future<void> _openEditor([StudioWork? work]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            WorkEditorPage(work: work, allowedKinds: widget.kinds),
      ),
    );
    _refresh();
  }

  Future<void> _openDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(widget.title)),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip:
            widget.kinds.length == 1 &&
                widget.kinds.single == StudioWorkKind.project
            ? 'Add project'
            : 'Add request',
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
                        hintText: 'Search title, requester or tags',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: _statusFilter == null,
                            onSelected: (_) =>
                                setState(() => _statusFilter = null),
                          ),
                          for (final StudioWorkStatus status
                              in StudioWorkStatus.values) ...[
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(status.label),
                              selected: _statusFilter == status,
                              onSelected: (_) =>
                                  setState(() => _statusFilter = status),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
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
                  builder: (context, _, _) => FutureBuilder<List<StudioWork>>(
                    future: _worksFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: HexagonalLoadingIndicator());
                      }
                      if (snapshot.hasError) {
                        return const IconMessage(
                          icon: Icon(Icons.warning_amber),
                          title: Text('Failed to load works'),
                        );
                      }
                      final List<StudioWork> works = _filtered(
                        snapshot.data ?? [],
                      );
                      if (works.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.folder, size: 48),
                                const SizedBox(height: 16),
                                Text(
                                  (snapshot.data ?? []).isEmpty
                                      ? 'No ${widget.title.toLowerCase()} yet'
                                      : 'No works match',
                                  style: Theme.of(context).textTheme.titleLarge,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  (snapshot.data ?? []).isEmpty
                                      ? 'Track who asked for it, the '
                                            'references, tags, urgency '
                                            'and technique here.'
                                      : 'Try a different search or filter.',
                                  textAlign: TextAlign.center,
                                ),
                                if ((snapshot.data ?? []).isEmpty) ...[
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: () => _openEditor(),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Add one'),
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
                        itemCount: works.length,
                        itemBuilder: (context, index) =>
                            _workTile(works[index]),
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

  Widget _workTile(StudioWork work) {
    return Card(
      child: ListTile(
        leading: Icon(
          work.kind == StudioWorkKind.project
              ? Icons.folder
              : Icons.markunread_mailbox,
        ),
        title: Text(work.title),
        subtitle: Text(
          [
            work.kind.label,
            if (work.medium != null) work.medium!.label,
            if (work.requester.isNotEmpty) 'for ${work.requester}',
            if (work.dueDate != null)
              'due ${DateFormatting.named(work.dueDate!)}',
          ].join(' • '),
        ),
        trailing: Chip(label: Text(work.status.label)),
        onTap: () => _openDetail(work),
      ),
    );
  }
}

/// The detail page of one work item: all its fields, status
/// actions, its linked references and notes, and — once it is
/// done — the way to Submit (publish) it.
class WorkDetailPage extends StatefulWidget {
  const WorkDetailPage({super.key, required this.workId});

  final int workId;

  @override
  State<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends State<WorkDetailPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<StudioWork?> _workFuture = _repository.getWork(widget.workId);

  late Future<List<StudioReference>> _referencesFuture = _repository
      .allReferences(workId: widget.workId);

  late Future<List<StudioNote>> _notesFuture = _repository.allNotes(
    workId: widget.workId,
  );

  late Future<List<StudioWorkLink>> _linksFuture = _repository.allWorkLinks(
    widget.workId,
  );

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _workFuture = _repository.getWork(widget.workId);
      _referencesFuture = _repository.allReferences(workId: widget.workId);
      _notesFuture = _repository.allNotes(workId: widget.workId);
      _linksFuture = _repository.allWorkLinks(widget.workId);
    });
  }

  Future<void> _openEditor(StudioWork work) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => WorkEditorPage(work: work)));
    _refresh();
  }

  Future<void> _openSubmit(StudioWork work) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => UploadPage(work: work)));
  }

  Future<void> _openCalculator(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => PriceCalculatorPage(work: work)),
    );
    _refresh();
  }

  Future<void> _confirmDelete(StudioWork work) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${work.title}?'),
        content: const Text(
          'This deletes the work and everything linked to it — '
          'its references, notes and tasks. This cannot be undone.',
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
      await _repository.deleteWork(work.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _setStatus(StudioWork work, StudioWorkStatus status) async {
    await _repository.setWorkStatus(work, status);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Work'),
          actions: [
            FutureBuilder<StudioWork?>(
              future: _workFuture,
              builder: (context, snapshot) {
                final StudioWork? work = snapshot.data;
                if (work == null) return const SizedBox.shrink();
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit),
                      tooltip: 'Edit work',
                      onPressed: () => _openEditor(work),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      tooltip: 'Delete work',
                      onPressed: () => _confirmDelete(work),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
      body: FutureBuilder<StudioWork?>(
        future: _workFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final StudioWork? work = snapshot.data;
          if (work == null) {
            return const Center(
              child: IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text('This work no longer exists'),
              ),
            );
          }
          return LimitedWidthLayout.builder(
            builder: (context) => ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                Text(
                  work.title,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(label: Text(work.kind.label)),
                    Chip(label: Text(work.status.label)),
                    Chip(label: Text('Urgency: ${work.urgency.label}')),
                    if (work.medium != null)
                      Chip(label: Text('Medio: ${work.medium!.label}')),
                    if (work.technique.isNotEmpty)
                      Chip(label: Text(work.technique)),
                    if (work.requestType.isNotEmpty)
                      Chip(label: Text(work.requestType)),
                    if (work.displaySoftware.isNotEmpty)
                      Chip(label: Text(work.displaySoftware)),
                    if (work.price != null)
                      Chip(
                        label: Text(
                          'Price: ${formatCurrencyAmount(work.price!, work.currency?.code)}',
                        ),
                      ),
                    if (work.budget != null)
                      Chip(
                        label: Text(
                          'Budget: ${formatCurrencyAmount(work.budget!, work.currency?.code)}',
                        ),
                      ),
                  ],
                ),
                if (work.requester.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _field('Requested by', work.requester),
                ],
                if (work.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _field('Description', work.description),
                ],
                if (work.dueDate != null) ...[
                  const SizedBox(height: 16),
                  _field('Due date', DateFormatting.named(work.dueDate!)),
                ],
                if (work.tags.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Tags',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final String tag in work.tags)
                        Chip(label: Text(tag)),
                    ],
                  ),
                ],
                if (work.materials.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Materials',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  for (final WorkMaterial material in work.materials)
                    ListTile(
                      leading: const Icon(Icons.inventory_2),
                      title: Text(material.label),
                      subtitle: Text(
                        material.includePrice
                            ? 'Included in the price'
                            : 'Not charged to the client',
                      ),
                      trailing: Text(
                        formatCurrencyAmount(
                          material.price,
                          material.currency.code,
                        ),
                      ),
                    ),
                  if (work.materialsTotalsByCurrency.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Materials in the price: ${work.materialsTotalsByCurrency.entries.map((entry) => formatCurrencyAmount(entry.value, entry.key)).join(' + ')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                const Divider(),
                const Text(
                  'Status',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (work.status == StudioWorkStatus.pending)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.inProgress),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Start work'),
                      ),
                    if (work.isOpen)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.done),
                        icon: const Icon(Icons.check),
                        label: const Text('Mark done'),
                      ),
                    if (work.status == StudioWorkStatus.done) ...[
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.delivered),
                        icon: const Icon(Icons.send),
                        label: const Text('Mark delivered'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.published),
                        icon: const Icon(Icons.publish),
                        label: const Text('Mark published'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _openSubmit(work),
                        icon: const Icon(Icons.cloud_upload),
                        label: const Text('Submit'),
                      ),
                    ],
                    if (work.status == StudioWorkStatus.delivered ||
                        work.status == StudioWorkStatus.published)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.done),
                        icon: const Icon(Icons.undo),
                        label: const Text('Back to finished'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () => _openCalculator(work),
                      icon: const Icon(Icons.calculate),
                      label: Text(
                        work.kind == StudioWorkKind.project
                            ? 'Calculate budget'
                            : 'Calculate price',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(),
                _linkedSection<StudioReference>(
                  title: 'References',
                  future: _referencesFuture,
                  emptyText: 'No references linked yet.',
                  tile: (reference) => ListTile(
                    leading: Icon(
                      reference.kind == StudioReferenceKind.file
                          ? Icons.image
                          : Icons.link,
                    ),
                    title: Text(reference.title),
                    subtitle: reference.note.isNotEmpty
                        ? Text(reference.note)
                        : null,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              ReferenceEditorPage(reference: reference),
                        ),
                      );
                      _refresh();
                    },
                  ),
                  onAdd: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            ReferenceEditorPage(workId: work.id),
                      ),
                    );
                    _refresh();
                  },
                ),
                const SizedBox(height: 16),
                _publishedWorksSection(work),
                const SizedBox(height: 16),
                _linkedSection<StudioNote>(
                  title: 'Notes',
                  future: _notesFuture,
                  emptyText: 'No notes linked yet.',
                  tile: (note) => ListTile(
                    leading: const Icon(Icons.note),
                    title: Text(note.title),
                    subtitle: note.body.isNotEmpty ? Text(note.body) : null,
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => NoteEditorPage(note: note),
                        ),
                      );
                      _refresh();
                    },
                  ),
                  onAdd: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => NoteEditorPage(workId: work.id),
                      ),
                    );
                    _refresh();
                  },
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _field(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(value),
    ],
  );

  Future<void> _addWorkLink(StudioWork work) async {
    final StudioWorkLink? link = await showDialog<StudioWorkLink>(
      context: context,
      builder: (context) => _AddWorkLinkDialog(workId: work.id!),
    );
    if (link == null) return;
    await _repository.insertWorkLink(link);
    _refresh();
  }

  Future<void> _confirmDeleteLink(StudioWorkLink link) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${link.title}?'),
        content: const Text(
          'This removes the link from the work. The post itself '
          'is not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteWorkLink(link.id!);
      _refresh();
    }
  }

  /// The work's linked published posts, plus the published URLs
  /// recorded when the work was marked published — both open in
  /// the browser.
  Widget _publishedWorksSection(StudioWork work) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Published works',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Link a published work',
            onPressed: () => _addWorkLink(work),
          ),
        ],
      ),
      FutureBuilder<List<StudioWorkLink>>(
        future: _linksFuture,
        builder: (context, snapshot) {
          final List<StudioWorkLink> links = snapshot.data ?? [];
          if (links.isEmpty && work.publishedUrls.isEmpty) {
            return const Text('No published works linked yet.');
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final StudioWorkLink link in links)
                ListTile(
                  leading: Icon(switch (link.kind) {
                    PublishedWorkKind.commission => Icons.badge,
                    PublishedWorkKind.artTrade => Icons.swap_horiz,
                    PublishedWorkKind.artwork => Icons.image,
                    PublishedWorkKind.fanArt => Icons.favorite,
                    PublishedWorkKind.ych => Icons.auto_awesome,
                  }),
                  title: Text(link.title),
                  subtitle: Text([link.host, link.kind.label].join(' • ')),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.open_in_new),
                        tooltip: 'Open post',
                        onPressed: () => launch(link.url),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete),
                        tooltip: 'Remove link',
                        onPressed: () => _confirmDeleteLink(link),
                      ),
                    ],
                  ),
                  onTap: () => launch(link.url),
                ),
              if (work.publishedUrls.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Text(
                  'Published URLs',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (final String url in work.publishedUrls)
                  ListTile(
                    leading: const Icon(Icons.link),
                    title: Text(url, overflow: TextOverflow.ellipsis),
                    onTap: () => launch(url),
                  ),
              ],
            ],
          );
        },
      ),
    ],
  );

  Widget _linkedSection<T>({
    required String title,
    required Future<List<T>> future,
    required String emptyText,
    required Widget Function(T item) tile,
    required VoidCallback onAdd,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Add ${title.toLowerCase()}',
            onPressed: onAdd,
          ),
        ],
      ),
      FutureBuilder<List<T>>(
        future: future,
        builder: (context, snapshot) {
          final List<T> items = snapshot.data ?? [];
          if (items.isEmpty) return Text(emptyText);
          return Column(children: [for (final T item in items) tile(item)]);
        },
      ),
    ],
  );
}

/// Dialog to link a published post to a work, either by pasting
/// a post URL (parsed with [parsePublishedPostUrl] — anything else
/// shows an error) or by picking one of the user's marked
/// published posts, listed across every identity host. The title
/// is `Post #<id> on <host>` when the post's title is unknown —
/// no post is fetched to find it.
class _AddWorkLinkDialog extends StatefulWidget {
  const _AddWorkLinkDialog({required this.workId});

  final int workId;

  @override
  State<_AddWorkLinkDialog> createState() => _AddWorkLinkDialogState();
}

class _MarkEntry {
  const _MarkEntry({
    required this.host,
    required this.postId,
    required this.kind,
  });

  final String host;

  final int postId;

  final PublishedWorkKind kind;
}

class _AddWorkLinkDialogState extends State<_AddWorkLinkDialog> {
  final TextEditingController _urlController = TextEditingController();

  PublishedWorkKind _kind = PublishedWorkKind.artwork;

  String? _error;

  bool _showMarks = false;

  late final Future<List<_MarkEntry>> _marksFuture = _loadMarks();

  /// All marks, across every identity host — the repository only
  /// reads one host at a time (`allMarks(host)`), so this loops
  /// over the user's identities' hosts.
  Future<List<_MarkEntry>> _loadMarks() async {
    final IdentityClient identitiesClient = context.read<IdentityClient>();
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<Identity> identities = await identitiesClient.all();
    final List<_MarkEntry> entries = [];
    final Set<String> hosts = {
      for (final Identity identity in identities) identity.host,
    };
    for (final String host in hosts) {
      final Map<int, PublishedWorkKind> marks = await repository.allMarks(host);
      for (final MapEntry<int, PublishedWorkKind> mark in marks.entries) {
        entries.add(_MarkEntry(host: host, postId: mark.key, kind: mark.value));
      }
    }
    entries.sort(
      (a, b) => a.host != b.host
          ? a.host.compareTo(b.host)
          : b.postId.compareTo(a.postId),
    );
    return entries;
  }

  void _addFromUrl() {
    final ({String host, int? postId, String url})? parsed =
        parsePublishedPostUrl(_urlController.text.trim());
    if (parsed == null || parsed.postId == null) {
      setState(() => _error = 'That is not a post URL on a supported source.');
      return;
    }
    Navigator.of(context).pop(
      StudioWorkLink(
        workId: widget.workId,
        host: parsed.host,
        postId: parsed.postId,
        url: parsed.url,
        title: 'Post #${parsed.postId} on ${parsed.host}',
        kind: _kind,
      ),
    );
  }

  void _addFromMark(_MarkEntry entry) {
    Navigator.of(context).pop(
      StudioWorkLink(
        workId: widget.workId,
        host: entry.host,
        postId: entry.postId,
        url: manualPublishedUrl(host: entry.host, postId: entry.postId),
        title: 'Post #${entry.postId} on ${entry.host}',
        kind: entry.kind,
      ),
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Link a published work'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'Post URL',
                  hintText: 'https://derpibooru.org/images/…',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<PublishedWorkKind>(
                initialValue: _kind,
                decoration: const InputDecoration(
                  labelText: 'Kind',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final PublishedWorkKind kind in PublishedWorkKind.values)
                    DropdownMenuItem(value: kind, child: Text(kind.label)),
                ],
                onChanged: (PublishedWorkKind? value) =>
                    setState(() => _kind = value ?? PublishedWorkKind.artwork),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () => setState(() => _showMarks = !_showMarks),
                icon: Icon(_showMarks ? Icons.expand_less : Icons.expand_more),
                label: const Text('Or pick a marked post'),
              ),
              if (_showMarks)
                SizedBox(
                  height: 280,
                  child: FutureBuilder<List<_MarkEntry>>(
                    future: _marksFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: HexagonalLoadingIndicator());
                      }
                      final List<_MarkEntry> marks = snapshot.data ?? [];
                      if (marks.isEmpty) {
                        return const Center(
                          child: Text('No published posts marked yet.'),
                        );
                      }
                      return ListView.builder(
                        shrinkWrap: true,
                        itemCount: marks.length,
                        itemBuilder: (context, index) {
                          final _MarkEntry entry = marks[index];
                          return ListTile(
                            leading: Icon(switch (entry.kind) {
                              PublishedWorkKind.commission => Icons.badge,
                              PublishedWorkKind.artTrade => Icons.swap_horiz,
                              PublishedWorkKind.artwork => Icons.image,
                              PublishedWorkKind.fanArt => Icons.favorite,
                              PublishedWorkKind.ych => Icons.auto_awesome,
                            }),
                            title: Text(
                              'Post #${entry.postId} on ${entry.host}',
                            ),
                            subtitle: Text(entry.kind.label),
                            onTap: () => _addFromMark(entry),
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _addFromUrl, child: const Text('Add link')),
      ],
    );
  }
}

/// Adds a new work item or edits an existing one.
class WorkEditorPage extends StatefulWidget {
  const WorkEditorPage({super.key, this.work, this.allowedKinds});

  final StudioWork? work;

  /// Which kinds the picker offers (the Requests page offers
  /// request/trade/personal, the Projects page offers project);
  /// null means all kinds (editing from the detail page).
  final List<StudioWorkKind>? allowedKinds;

  @override
  State<WorkEditorPage> createState() => _WorkEditorPageState();
}

class _WorkEditorPageState extends State<WorkEditorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.work?.title ?? '',
  );
  late final TextEditingController _requesterController = TextEditingController(
    text: widget.work?.requester ?? '',
  );
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.work?.description ?? '');
  late final TextEditingController _techniqueController = TextEditingController(
    text: widget.work?.technique ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.work?.tags ?? []).join(' '),
  );
  late final TextEditingController _priceController = TextEditingController(
    text: widget.work?.price == null
        ? ''
        : widget.work!.price!.toStringAsFixed(2),
  );
  late final TextEditingController _budgetController = TextEditingController(
    text: widget.work?.budget == null
        ? ''
        : widget.work!.budget!.toStringAsFixed(2),
  );

  late StudioWorkKind _kind =
      widget.work?.kind ??
      (widget.allowedKinds?.first ?? StudioWorkKind.request);
  late StudioWorkUrgency _urgency =
      widget.work?.urgency ?? StudioWorkUrgency.medium;
  late StudioMedium? _medium = widget.work?.medium;
  late StudioWorkStatus _status =
      widget.work?.status ?? StudioWorkStatus.pending;
  late DateTime? _dueDate = widget.work?.dueDate;

  /// The currency of the price/budget (round 24, D3).
  late StudioCurrency _currency = widget.work?.currency ?? StudioCurrency.mxn;

  /// The software, when the medium is digital (round 24, D4).
  late StudioSoftware? _software = widget.work?.software;

  late final TextEditingController _softwareCustomController =
      TextEditingController(text: widget.work?.softwareCustom ?? '');

  /// The commission type label (round 24, D1/D2): a built-in
  /// label, a saved custom type, or the `other` label with the
  /// typed name in [_customTypeController].
  late String? _typeChoice = _initialTypeChoice(widget.work?.requestType);
  late final TextEditingController _customTypeController =
      TextEditingController(text: _initialCustomType(widget.work?.requestType));

  /// The materials picked for this work (round 24, D6).
  late List<WorkMaterial> _materials = List<WorkMaterial>.of(
    widget.work?.materials ?? [],
  );

  /// The template this work was created from, if any.
  late int? _templateId = widget.work?.templateId;

  List<StudioTemplate> _templates = [];
  List<String> _customTypes = [];
  List<StudioMaterial> _libraryMaterials = [];

  static String? _initialTypeChoice(String? requestType) {
    if (requestType == null || requestType.isEmpty) return null;
    for (final StudioTemplateType type in StudioTemplateType.values) {
      if (type.label == requestType) return type.label;
    }
    // A custom name: show the Other choice with the name typed.
    return StudioTemplateType.other.label;
  }

  static String _initialCustomType(String? requestType) {
    if (requestType == null || requestType.isEmpty) return '';
    for (final StudioTemplateType type in StudioTemplateType.values) {
      if (type.label == requestType) return '';
    }
    return requestType;
  }

  bool _saving = false;

  String? _formError;

  @override
  void initState() {
    super.initState();
    _loadLookups();
  }

  Future<void> _loadLookups() async {
    final (
      List<StudioTemplate> templates,
      List<String> customTypes,
      List<StudioMaterial> materials,
    ) = await (
      _repository.allTemplates(),
      _repository.allCustomTypes(),
      _repository.allMaterials(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _templates = templates;
      _customTypes = customTypes;
      _libraryMaterials = materials;
      // A saved custom type that matches the work's type is a
      // choice, not an "Other" — re-resolve after loading.
      final String? requestType = widget.work?.requestType;
      if (requestType != null &&
          requestType.isNotEmpty &&
          _typeChoice == StudioTemplateType.other.label &&
          customTypes.contains(requestType)) {
        _typeChoice = requestType;
        _customTypeController.text = '';
      }
    });
  }

  /// Applies [template] to the new work (round 24, D1): its type,
  /// cost (as price or budget), currency, medium, software and
  /// materials. The title and requester stay the artist's own.
  void _applyTemplate(StudioTemplate template) {
    final bool isProject = _kind == StudioWorkKind.project;
    setState(() {
      _templateId = template.id;
      _typeChoice = template.type.label;
      _customTypeController.text = template.customType;
      if (isProject) {
        _budgetController.text = template.cost.toStringAsFixed(2);
      } else {
        _priceController.text = template.cost.toStringAsFixed(2);
      }
      _currency = template.currency;
      _medium = template.medium == StudioTemplateMedium.digital
          ? StudioMedium.digital
          : StudioMedium.traditional;
      _software = template.software;
      _softwareCustomController.text = template.softwareCustom;
      _materials = template.materials
          .map((material) => material.copyWith())
          .toList();
    });
  }

  /// The type dropdown's value: the choice, or null while a
  /// saved custom type is still loading (the value must be one
  /// of the items, or the dropdown throws).
  String? get _typeDropdownValue {
    final String? choice = _typeChoice;
    if (choice == null) return null;
    final Set<String> values = {
      for (final StudioTemplateType type in StudioTemplateType.values)
        type.label,
      ..._customTypes,
    };
    return values.contains(choice) ? choice : null;
  }

  /// The type label to store: the typed name for "Other", the
  /// chosen label otherwise, '' when nothing is picked.
  String get _requestTypeToSave {
    if (_typeChoice == StudioTemplateType.other.label) {
      return _customTypeController.text.trim();
    }
    return _typeChoice ?? '';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _requesterController.dispose();
    _descriptionController.dispose();
    _techniqueController.dispose();
    _tagsController.dispose();
    _priceController.dispose();
    _budgetController.dispose();
    _softwareCustomController.dispose();
    _customTypeController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String text) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    return tags;
  }

  /// Parses a price/budget field: empty means no price/budget
  /// (null), anything else must be a non-negative number.
  double? _parseAmount(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final double? value = double.tryParse(trimmed.replaceAll(',', '.'));
    if (value == null || value < 0) return double.nan;
    return value;
  }

  Future<void> _pickDueDate() async {
    final DateTime now = DateTime.now();
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    setState(() => _dueDate = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the work a title.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    // Requests talk about "precio", projects about
    // "presupuesto": only one of the two fields applies, by kind.
    final double? price = _kind == StudioWorkKind.project
        ? null
        : _parseAmount(_priceController.text);
    final double? budget = _kind == StudioWorkKind.project
        ? _parseAmount(_budgetController.text)
        : null;
    if ((price != null && price.isNaN) || (budget != null && budget.isNaN)) {
      setState(() {
        _saving = false;
        _formError = _kind == StudioWorkKind.project
            ? 'The budget must be a number (or left empty).'
            : 'The price must be a number (or left empty).';
      });
      return;
    }
    // A newly typed "Other" type is saved as a custom type so
    // it shows up in the dropdown afterwards (round 24, D2).
    if (_typeChoice == StudioTemplateType.other.label &&
        _customTypeController.text.trim().isNotEmpty) {
      try {
        await _repository.insertCustomType(_customTypeController.text.trim());
      } on Object {
        // The name is already saved — keep saving the work.
      }
    }
    try {
      // Built directly (not copyWith) so clearing the due date
      // really clears it — copyWith cannot set a nullable field
      // to null.
      final StudioWork work = StudioWork(
        id: widget.work?.id,
        title: title,
        kind: _kind,
        requester: _requesterController.text.trim(),
        description: _descriptionController.text.trim(),
        tags: _parseTags(_tagsController.text),
        urgency: _urgency,
        technique: _techniqueController.text.trim(),
        medium: _medium,
        dueDate: _dueDate,
        status: _status,
        price: price,
        budget: budget,
        currency: _currency,
        software: _medium == StudioMedium.digital ? _software : null,
        softwareCustom: _medium == StudioMedium.digital
            ? _softwareCustomController.text.trim()
            : '',
        requestType: _requestTypeToSave,
        materials: _medium == StudioMedium.traditional ? _materials : const [],
        templateId: _templateId,
        createdAt: widget.work?.createdAt,
        updatedAt: widget.work?.updatedAt,
      );
      if (work.id == null) {
        await _repository.insertWork(work);
      } else {
        await _repository.updateWork(work);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the work: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.work == null;
    final List<StudioWorkKind> kinds =
        widget.allowedKinds ?? StudioWorkKind.values;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New work' : 'Edit work'),
          actions: [
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save work',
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
            if (_templates.isNotEmpty) ...[
              DropdownButtonFormField<StudioTemplate>(
                decoration: const InputDecoration(
                  labelText: 'Use a Custom Request template',
                  hintText: 'Pick a template to fill in this request',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final StudioTemplate template in _templates)
                    DropdownMenuItem(
                      value: template,
                      child: Text(
                        '${template.name} — ${template.displayType} '
                        '(${formatCurrencyAmount(template.cost, template.currency.code)})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (StudioTemplate? value) {
                        if (value != null) _applyTemplate(value);
                      },
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Fills in the type, price, currency, medium, '
                  'software and materials from the template.',
                ),
              ),
              const SizedBox(height: 16),
            ],
            const Text('Kind', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            SegmentedButton<StudioWorkKind>(
              segments: [
                for (final StudioWorkKind kind in kinds)
                  ButtonSegment(value: kind, label: Text(kind.label)),
              ],
              selected: {_kind},
              onSelectionChanged: _saving
                  ? null
                  : (Set<StudioWorkKind> value) =>
                        setState(() => _kind = value.single),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _requesterController,
              decoration: const InputDecoration(
                labelText: 'Requested by',
                hintText: 'Who asked for it (requests and trades)',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                labelText: 'Description',
                border: OutlineInputBorder(),
              ),
              maxLines: 4,
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            TagInput(controller: _tagsController, labelText: 'Tags'),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Separate tags with spaces; use _ inside a tag name.',
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Urgency',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            SegmentedButton<StudioWorkUrgency>(
              segments: [
                for (final StudioWorkUrgency urgency
                    in StudioWorkUrgency.values)
                  ButtonSegment(value: urgency, label: Text(urgency.label)),
              ],
              selected: {_urgency},
              onSelectionChanged: _saving
                  ? null
                  : (Set<StudioWorkUrgency> value) =>
                        setState(() => _urgency = value.single),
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
            TextField(
              controller: _techniqueController,
              decoration: const InputDecoration(
                labelText: 'Technique',
                hintText: 'Digital illustration, watercolor, 3D…',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(_customTypes.length),
              initialValue: _typeDropdownValue,
              decoration: const InputDecoration(
                labelText: 'Type',
                hintText: 'What kind of commission is this?',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final StudioTemplateType type in StudioTemplateType.values)
                  DropdownMenuItem(value: type.label, child: Text(type.label)),
                for (final String custom in _customTypes)
                  if (!StudioTemplateType.values
                      .map((type) => type.label)
                      .contains(custom))
                    DropdownMenuItem(value: custom, child: Text(custom)),
              ],
              onChanged: _saving
                  ? null
                  : (String? value) => setState(() => _typeChoice = value),
            ),
            if (_typeChoice == StudioTemplateType.other.label) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _customTypeController,
                decoration: const InputDecoration(
                  labelText: 'Custom type *',
                  hintText: 'e.g. Animated YCH',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Saved as a new type — it will show up in this '
                  'dropdown afterwards.',
                ),
              ),
            ],
            if (_medium == StudioMedium.digital) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<StudioSoftware>(
                initialValue: _software,
                decoration: const InputDecoration(
                  labelText: 'Software',
                  hintText: 'What you draw in (digital work)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final StudioSoftware software in StudioSoftware.values)
                    DropdownMenuItem(
                      value: software,
                      child: Text(software.label),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (StudioSoftware? value) =>
                          setState(() => _software = value),
              ),
              if (_software == StudioSoftware.other) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _softwareCustomController,
                  decoration: const InputDecoration(
                    labelText: 'Custom software',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
              ],
            ],
            if (_medium == StudioMedium.traditional) ...[
              const SizedBox(height: 16),
              WorkMaterialsPicker(
                materials: _libraryMaterials,
                selected: _materials,
                onChanged: (List<WorkMaterial> value) =>
                    setState(() => _materials = value),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _kind == StudioWorkKind.project
                      ? TextField(
                          controller: _budgetController,
                          decoration: const InputDecoration(
                            labelText: 'Budget',
                            hintText: 'Planned budget (optional)',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          enabled: !_saving,
                        )
                      : TextField(
                          controller: _priceController,
                          decoration: const InputDecoration(
                            labelText: 'Price',
                            hintText: 'Price for this request (optional)',
                            border: OutlineInputBorder(),
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          enabled: !_saving,
                        ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<StudioCurrency>(
                    initialValue: _currency,
                    decoration: const InputDecoration(
                      labelText: 'Currency',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final StudioCurrency currency
                          in StudioCurrency.values)
                        DropdownMenuItem(
                          value: currency,
                          child: Text(currency.displayLabel),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (StudioCurrency? value) => setState(
                            () => _currency = value ?? StudioCurrency.mxn,
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.calendar_today),
              title: Text(
                _dueDate == null
                    ? 'No due date'
                    : 'Due ${DateFormatting.named(_dueDate!)}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_dueDate != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear due date',
                      onPressed: _saving
                          ? null
                          : () => setState(() => _dueDate = null),
                    ),
                  FilledButton.tonal(
                    onPressed: _saving ? null : _pickDueDate,
                    child: const Text('Pick date'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<StudioWorkStatus>(
              initialValue: _status,
              decoration: const InputDecoration(
                labelText: 'Status',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final StudioWorkStatus status in StudioWorkStatus.values)
                  DropdownMenuItem(value: status, child: Text(status.label)),
              ],
              onChanged: _saving
                  ? null
                  : (StudioWorkStatus? value) => setState(
                      () => _status = value ?? StudioWorkStatus.pending,
                    ),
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
              label: Text(_saving ? 'Saving…' : 'Save work'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
