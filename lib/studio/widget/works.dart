import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// One icon per work status (§159, Okami 2026-12-12: every
/// Requests category had the same assignment icon).
IconData studioWorkStatusIcon(StudioWorkStatus status) => switch (status) {
  StudioWorkStatus.pending => Icons.schedule,
  StudioWorkStatus.inProgress => Icons.construction,
  StudioWorkStatus.done => Icons.check_circle_outline,
  StudioWorkStatus.delivered => Icons.local_shipping_outlined,
  StudioWorkStatus.published => Icons.publish,
};

/// The Requests page (commission requests, art trades and personal
/// works) and the Projects page (personal projects) share this
/// page: one list of [StudioWork] filtered by [kinds].
///
/// A work's life is Pending → In progress → Done (it then waits on
/// the Finished page) → Delivered / Published. Tap a work to open
/// its detail page; the + button adds a new one.
class WorksPage extends StatefulWidget {
  const WorksPage({
    super.key,
    required this.kinds,
    required this.title,
    this.linkResolver,
    this.autoAdd = false,
    this.platformId,
  });

  final List<StudioWorkKind> kinds;

  final String title;

  /// Resolves attachment thumbnails for the list strip (tests
  /// inject a fake; the app uses the shared resolver).
  final PublicationLinkResolver? linkResolver;

  /// Open the add editor on arrival (Creator Home selector).
  final bool autoAdd;

  /// Task 7: only works tracked for this commission platform
  /// (the platform hub's View requests). Null = every platform.
  final String? platformId;

  @override
  State<WorksPage> createState() => _WorksPageState();
}

/// One thumbnail for the list strip: a local file or a remote
/// image URL (a reference file, a reference image URL, or a
/// resolved post's preview).
typedef _AttachmentPreview = ({File? file, String? url});

/// A work's attachments for the list strip: the total count
/// (references + published works) and the first few thumbnails.
typedef _WorkAttachments = ({int total, List<_AttachmentPreview> previews});

/// Thumbnails shown in a list row's attachment strip at most.
const int _maxStripThumbs = 3;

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
      _worksFuture = _load();
      _attachmentsCache.clear();
    });
  }

  /// One cached attachments load per work id, so list rebuilds
  /// (search, filters, version bumps) never re-fetch or
  /// re-resolve. Cleared on [_refresh].
  final Map<int, Future<_WorkAttachments>> _attachmentsCache = {};

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  /// The stored FurAffinity session cookies, loaded once for the
  /// link resolutions that need them (see
  /// [furAffinitySessionCookie]).
  Future<String?>? _faCookieFuture;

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

  /// A work's attachments for the list strip: its references and
  /// published-work links, with thumbnails for the first few.
  /// The resolver is cached per link, so scrolling never
  /// re-fetches; a link that does not resolve simply has no
  /// thumbnail — it still counts in the total.
  Future<_WorkAttachments> _loadAttachments(int workId) async {
    final List<StudioReference> references = await _repository.allReferences(
      workId: workId,
    );
    final List<StudioWorkLink> links = await _repository.allWorkLinks(workId);
    final int total = references.length + links.length;
    final List<_AttachmentPreview> previews = [];
    for (final StudioReference reference in references) {
      if (previews.length >= _maxStripThumbs) break;
      final _AttachmentPreview? preview = await _referencePreview(reference);
      if (preview != null) previews.add(preview);
    }
    for (final StudioWorkLink link in links) {
      if (previews.length >= _maxStripThumbs) break;
      final _AttachmentPreview? preview = await _linkPreview(link);
      if (preview != null) previews.add(preview);
    }
    return (total: total, previews: previews);
  }

  Future<_AttachmentPreview?> _referencePreview(
    StudioReference reference,
  ) async {
    switch (reference.kind) {
      case StudioReferenceKind.file:
        final File? file = await _repository.localReferenceFile(reference.path);
        return file == null ? null : (file: file, url: null);
      case StudioReferenceKind.url:
        return (file: null, url: reference.path);
      case StudioReferenceKind.link:
      case StudioReferenceKind.video:
        if (parseCharacterPublicationLink(reference.path) == null) {
          return null;
        }
        return _resolvedPreview(reference.path);
    }
  }

  Future<_AttachmentPreview?> _linkPreview(StudioWorkLink link) async {
    if (link.url.isEmpty) return null;
    return _resolvedPreview(link.url);
  }

  Future<_AttachmentPreview?> _resolvedPreview(String url) async {
    final Uri? uri = Uri.tryParse(url);
    final String? cookie = uri != null && isFurAffinityHost(uri.host)
        ? await _faCookie()
        : null;
    final PublicationLinkResolution result = await _linkResolver.resolve(
      url,
      furAffinityCookie: cookie,
    );
    if (result is! PublicationLinkResolved) return null;
    final String? thumbnail = result.post.preview ?? result.post.sample;
    return thumbnail == null ? null : (file: null, url: thumbnail);
  }

  List<StudioWork> _filtered(List<StudioWork> works) {
    final String query = _query.trim().toLowerCase();
    return works.where((work) {
      if (widget.platformId != null && work.platform != widget.platformId) {
        return false;
      }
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
        commissionPlatformLabel(work.platform),
        work.externalUrl,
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
        child: DefaultAppBar(
          title: Text(widget.title),
          actions: [
            if (!widget.kinds.contains(StudioWorkKind.project))
              IconButton(
                icon: const Icon(Icons.storefront_outlined),
                tooltip: context.tr('Commission platforms'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const CommissionPlatformsPage(),
                  ),
                ),
              ),
            SectionFoldersButton(
              section: widget.kinds.contains(StudioWorkKind.project)
                  ? 'projects'
                  : 'requests',
              label: widget.title,
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip:
            widget.kinds.length == 1 &&
                widget.kinds.single == StudioWorkKind.project
            ? 'Add project'
            : 'Add request',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: widget.kinds.contains(StudioWorkKind.project)
                ? 'projects'
                : 'requests',
            label: widget.title,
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
                                'Search title, requester or tags',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          const SizedBox(height: 8),
                          CategorySegmentedButton<StudioWorkStatus?>(
                            segments: [
                              (
                                value: null,
                                label: context.tr('All'),
                                icon: Icons.select_all,
                              ),
                              for (final StudioWorkStatus status
                                  in StudioWorkStatus.values)
                                (
                                  value: status,
                                  label: status.label,
                                  icon: studioWorkStatusIcon(status),
                                ),
                            ],
                            selected: _statusFilter,
                            onChanged: (value) =>
                                setState(() => _statusFilter = value),
                          ),
                          const SizedBox(height: 8),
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
                        builder: (context, _, _) => FutureBuilder<List<StudioWork>>(
                          future: _worksFuture,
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
                                title: Text(context.tr('Failed to load works')),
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
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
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
                                          label: Text(context.tr('Add one')),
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
          ),
        ],
      ),
    );
  }

  Widget _workTile(StudioWork work) {
    // Round 25 overdue rule: a due date that has passed and a
    // status that is not delivered / published.
    final bool overdue = isWorkOverdue(
      dueDate: work.dueDate,
      status: work.status.name,
    );
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(
              work.kind == StudioWorkKind.project
                  ? Icons.folder
                  : Icons.markunread_mailbox,
            ),
            title: Text(work.title),
            subtitle: Text(
              [
                work.kind.label,
                if (work.platform.isNotEmpty)
                  commissionPlatformLabel(work.platform),
                if (work.medium != null) work.medium!.label,
                if (work.requester.isNotEmpty) 'for ${work.requester}',
                if (work.dueDate != null)
                  'due ${DateFormatting.named(work.dueDate!)}',
              ].join(' • '),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (overdue) Chip(label: Text(context.tr('Overdue'))),
                if (overdue) const SizedBox(width: 8),
                Chip(label: Text(work.status.label)),
                // §495: Share/Export the complete work.
                WorkShareMenuButton(work: work, repository: _repository),
                if (work.id != null)
                  SectionFolderItemMenuButton(
                    section: work.kind == StudioWorkKind.project
                        ? 'projects'
                        : 'requests',
                    label: widget.title,
                    itemId: '${work.id}',
                    compact: true,
                  ),
              ],
            ),
            onTap: () => _openDetail(work),
          ),
          if (work.id != null)
            FutureBuilder<_WorkAttachments>(
              future: _attachmentsCache.putIfAbsent(
                work.id!,
                () => _loadAttachments(work.id!),
              ),
              builder: (context, snapshot) {
                final _WorkAttachments? attachments = snapshot.data;
                if (attachments == null || attachments.total == 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _attachmentStrip(attachments),
                );
              },
            ),
        ],
      ),
    );
  }

  /// The row's attachment strip: up to three 48x48 thumbnails of
  /// the work's references and published works, plus a count chip.
  /// `+N` when there are more attachments than thumbnails shown;
  /// when no thumbnail could be shown at all, the chip carries
  /// the total count instead, so the attachments stay visible.
  /// Rows with no attachments show no strip.
  Widget _attachmentStrip(_WorkAttachments attachments) {
    final int shown = attachments.previews.length;
    final Widget? countChip = shown == 0
        ? Chip(
            avatar: const Icon(Icons.attach_file, size: 16),
            label: Text('${attachments.total}'),
          )
        : attachments.total > shown
        ? Chip(label: Text('+${attachments.total - shown}'))
        : null;
    return Row(
      children: [
        for (final _AttachmentPreview preview in attachments.previews)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 48,
                height: 48,
                child: preview.file != null
                    ? Image.file(preview.file!, fit: BoxFit.cover)
                    : CachedNetworkImage(
                        imageUrl: preview.url!,
                        cacheManager: context.read<BaseCacheManager>(),
                        fit: BoxFit.cover,
                        placeholder: (context, url) => ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                        ),
                        errorWidget: (context, url, error) =>
                            const Icon(Icons.broken_image),
                      ),
              ),
            ),
          ),
        if (countChip != null) countChip,
      ],
    );
  }
}

/// The detail page of one work item: all its fields, status
/// actions, its linked references and notes, and — once it is
/// done — the way to Submit (publish) it.
class WorkDetailPage extends StatefulWidget {
  const WorkDetailPage({super.key, required this.workId, this.linkResolver});

  final int workId;

  /// Resolves linked posts for the gallery detail (tests inject
  /// a fake; the app uses the shared resolver).
  final PublicationLinkResolver? linkResolver;

  @override
  State<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends State<WorkDetailPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final CharacterRepository _charactersRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<StudioWork?> _workFuture = _repository.getWork(widget.workId);

  /// The gallery character of the loaded work (when it has one):
  /// the future is (re)created only when the character id
  /// changes, so rebuilds don't refetch it.
  int? _loadedCharacterId;
  Future<StudioCharacter?>? _characterFuture;

  late Future<List<StudioReference>> _referencesFuture = _repository
      .allReferences(workId: widget.workId);

  late Future<List<StudioNote>> _notesFuture = _repository.allNotes(
    workId: widget.workId,
  );

  late Future<List<StudioWorkLink>> _linksFuture = _repository.allWorkLinks(
    widget.workId,
  );

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  /// One cached resolution Future per reference id (same as the
  /// References page): tile rebuilds reuse it, so scrolling never
  /// re-fetches.
  final Map<int, Future<PublicationLinkResolution>> _linkResolutions = {};

  /// One cached resolution Future per work-link URL, for the same
  /// reason.
  final Map<String, Future<PublicationLinkResolution>> _workLinkResolutions =
      {};

  /// The stored FurAffinity session cookies, loaded once for the
  /// link resolutions that need them (see
  /// [furAffinitySessionCookie]).
  Future<String?>? _faCookieFuture;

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

  /// The cached resolution for a work [link], same caching as
  /// [_linkResolution] but keyed by URL (links have no stable id
  /// for the cache until they are stored).
  Future<PublicationLinkResolution> _linkResolutionForWorkLink(
    StudioWorkLink link,
  ) {
    return _workLinkResolutions.putIfAbsent(link.url, () async {
      final String? cookie = await _faCookie();
      return _linkResolver.resolve(link.url, furAffinityCookie: cookie);
    });
  }

  /// Drops the cached resolution for [reference] (after its fetch
  /// failed, or its URL changed) and rebuilds, so the tile
  /// resolves again.
  void _retryLink(StudioReference reference) {
    _linkResolver.invalidate(reference.path);
    final int? id = reference.id;
    if (id != null) _linkResolutions.remove(id);
    setState(() {});
  }

  Future<void> _openReferenceEditor([StudioReference? reference]) async {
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
        content: Text(
          context.tr(
            'This deletes the work and everything linked to it — its references, notes and tasks. This cannot be undone.',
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
          title: Text(context.tr('Work')),
          actions: [
            FutureBuilder<StudioWork?>(
              future: _workFuture,
              builder: (context, snapshot) {
                final StudioWork? work = snapshot.data;
                if (work == null) return const SizedBox.shrink();
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // §495: Share/Export the complete work
                    // (references, notes, published links).
                    IconButton(
                      icon: const Icon(Icons.share_outlined),
                      tooltip: context.tr('Share'),
                      onPressed: () => shareOrExportWork(
                        context,
                        work,
                        repository: _repository,
                        export: false,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.file_download_outlined),
                      tooltip: context.tr('Export'),
                      onPressed: () => shareOrExportWork(
                        context,
                        work,
                        repository: _repository,
                        export: true,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit),
                      tooltip: context.tr('Edit work'),
                      onPressed: () => _openEditor(work),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      tooltip: context.tr('Delete work'),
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
            return Center(
              child: IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text(context.tr('This work no longer exists')),
              ),
            );
          }
          // The character future follows the loaded work's id
          // (assigned here, no setState — the inner FutureBuilder
          // reads it in this same build pass).
          if (work.characterId != null &&
              work.characterId != _loadedCharacterId) {
            _loadedCharacterId = work.characterId;
            _characterFuture = _charactersRepository.get(work.characterId!);
          }
          if (work.characterId == null) {
            _loadedCharacterId = null;
            _characterFuture = null;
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
                    if (work.platform.isNotEmpty)
                      Chip(
                        avatar: const Icon(Icons.storefront_outlined, size: 16),
                        label: Text(commissionPlatformLabel(work.platform)),
                      ),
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
                if (work.externalUrl.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ListTile(
                    leading: const Icon(Icons.open_in_new),
                    title: Text(context.tr('Open on platform')),
                    subtitle: Text(work.externalUrl),
                    contentPadding: EdgeInsets.zero,
                    onTap: () => launch(work.externalUrl),
                  ),
                ],
                if (work.hasCharacter) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Character'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (work.characterId != null)
                    FutureBuilder<StudioCharacter?>(
                      future: _characterFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        final StudioCharacter? character = snapshot.data;
                        if (character == null) {
                          return Text(
                            context.tr('That character no longer exists.'),
                          );
                        }
                        return ListTile(
                          leading: character.mainImage == null
                              ? const Icon(Icons.pets)
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CharacterImageView(
                                    repository: _charactersRepository,
                                    image: character.mainImage!,
                                    width: 48,
                                    height: 48,
                                  ),
                                ),
                          title: Text(character.name),
                          subtitle: Text(
                            character.species.isEmpty
                                ? character.type.label
                                : '${character.type.label} • ${character.species}',
                          ),
                          contentPadding: EdgeInsets.zero,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => CharacterDetailPage(
                                characterId: character.id!,
                              ),
                            ),
                          ),
                        );
                      },
                    )
                  else if (work.sourceCharacter != null)
                    Row(
                      children: [
                        // TagCard expects the search-form tag
                        // (underscored): it displays it spaced and
                        // searches it on tap. A Derpibooru name
                        // holds spaces, so underscore it first (a
                        // no-op for e621 names).
                        TagCard(
                          tag: work.sourceCharacter!.tag.replaceAll(' ', '_'),
                          category: 'character',
                        ),
                        const SizedBox(width: 8),
                        Text('on ${work.sourceCharacter!.host.label}'),
                      ],
                    ),
                ],
                if (work.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _field('Description', work.description),
                ],
                if (work.dueDate != null) ...[
                  const SizedBox(height: 16),
                  _field('Due date', DateFormatting.named(work.dueDate!)),
                  if (isWorkOverdue(
                    dueDate: work.dueDate,
                    status: work.status.name,
                  )) ...[
                    const SizedBox(height: 8),
                    Chip(label: Text(context.tr('Overdue'))),
                  ],
                ],
                if (work.tags.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Tags'),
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
                  Text(
                    context.tr('Materials'),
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
                Text(
                  context.tr('Status'),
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
                        label: Text(context.tr('Start work')),
                      ),
                    if (work.isOpen)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.done),
                        icon: const Icon(Icons.check),
                        label: Text(context.tr('Mark done')),
                      ),
                    if (work.status == StudioWorkStatus.done) ...[
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.delivered),
                        icon: const Icon(Icons.send),
                        label: Text(context.tr('Mark delivered')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.published),
                        icon: const Icon(Icons.publish),
                        label: Text(context.tr('Mark published')),
                      ),
                      FilledButton.icon(
                        onPressed: () => _openSubmit(work),
                        icon: const Icon(Icons.cloud_upload),
                        label: Text(context.tr('Submit')),
                      ),
                    ],
                    if (work.status == StudioWorkStatus.delivered ||
                        work.status == StudioWorkStatus.published)
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _setStatus(work, StudioWorkStatus.done),
                        icon: const Icon(Icons.undo),
                        label: Text(context.tr('Back to finished')),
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
                _referencesGridSection(work),
                const SizedBox(height: 16),
                _publishedWorksSection(work),
                const SizedBox(height: 16),
                _linkedSection<StudioNote>(
                  title: context.tr('Notes'),
                  future: _notesFuture,
                  emptyText: 'No notes linked yet.',
                  tile: (note) => NoteCard(
                    note: note,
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

  /// Adds a reference to this work: "Pick one" links references
  /// already in the library, "New" creates one pre-linked to the
  /// work (the previous + behavior).
  Future<void> _addReference(StudioWork work) async {
    final int? workId = work.id;
    if (workId == null) return;
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.checklist),
            title: Text(context.tr('Pick one')),
            subtitle: Text(context.tr('Link a reference from the library')),
            onTap: () => Navigator.of(context).pop('pick'),
          ),
          ListTile(
            leading: const Icon(Icons.add),
            title: Text(context.tr('New')),
            subtitle: Text(context.tr('Create a new reference for this work')),
            onTap: () => Navigator.of(context).pop('new'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'pick') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ReferencePickerPage(workId: workId),
        ),
      );
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ReferenceEditorPage(workId: workId),
        ),
      );
    }
    _refresh();
  }

  Future<void> _addWorkLink(StudioWork work) async {
    final StudioWorkLink? link = await showDialog<StudioWorkLink>(
      context: context,
      builder: (context) => _AddWorkLinkDialog(workId: work.id!),
    );
    if (link == null) return;
    await _repository.insertWorkLink(link);
    if (work.status == StudioWorkStatus.published) {
      // A post linked to an already-published work appears on
      // its kind's page at once.
      await _repository.setWorkLinkMark(link);
    }
    _refresh();
  }

  Future<void> _confirmDeleteLink(StudioWork work, StudioWorkLink link) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${link.title}?'),
        content: Text(
          context.tr(
            'This removes the link from the work. The post itself is not deleted.',
          ),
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
    if (confirmed ?? false) {
      await _repository.deleteWorkLink(link.id!);
      if (work.status == StudioWorkStatus.published) {
        // The mark goes away with the link — unless the user
        // re-marked the post to another kind by hand.
        await _repository.clearWorkLinkMark(link);
      }
      _refresh();
    }
  }

  /// The work's references as a grid of image thumbnails — the
  /// same tile look and sizing as the References page — instead
  /// of a list. Tap a tile opens the reference editor, exactly
  /// as the list row did.
  Widget _referencesGridSection(StudioWork work) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              context.tr('References'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: context.tr('Add references'),
            onPressed: () => _addReference(work),
          ),
        ],
      ),
      FutureBuilder<List<StudioReference>>(
        future: _referencesFuture,
        builder: (context, snapshot) {
          final List<StudioReference> references = snapshot.data ?? [];
          if (references.isEmpty) {
            return Text(context.tr('No references linked yet.'));
          }
          return _DetailTileLayout(
            child: Builder(
              builder: (context) => GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: TileLayout.of(context).crossAxisCount,
                  childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
                ),
                itemCount: references.length,
                itemBuilder: (context, index) {
                  final StudioReference reference = references[index];
                  return _WorkReferenceTile(
                    reference: reference,
                    repository: _repository,
                    resolveLink: _linkResolution,
                    onEdit: () => _openReferenceEditor(reference),
                    onRetryLink: () => _retryLink(reference),
                  );
                },
              ),
            ),
          );
        },
      ),
    ],
  );

  /// The work's linked published posts, plus the published URLs
  /// recorded when the work was marked published. A linked post
  /// opens in the gallery detail (browser fallback); the plain
  /// published URLs still open in the browser.
  Widget _publishedWorksSection(StudioWork work) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              context.tr('Published works'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: context.tr('Link a published work'),
            onPressed: () => _addWorkLink(work),
          ),
        ],
      ),
      FutureBuilder<List<StudioWorkLink>>(
        future: _linksFuture,
        builder: (context, snapshot) {
          final List<StudioWorkLink> links = snapshot.data ?? [];
          if (links.isEmpty && work.publishedUrls.isEmpty) {
            return Text(context.tr('No published works linked yet.'));
          }
          return _DetailTileLayout(
            child: Builder(
              builder: (context) => GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: TileLayout.of(context).crossAxisCount,
                  childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
                ),
                itemCount: links.length + work.publishedUrls.length,
                itemBuilder: (context, index) {
                  if (index < links.length) {
                    final StudioWorkLink link = links[index];
                    return _WorkLinkTile(
                      link: link,
                      resolveLink: _linkResolutionForWorkLink,
                      onDelete: () => _confirmDeleteLink(work, link),
                    );
                  }
                  final String url = work.publishedUrls[index - links.length];
                  return _WorkGridTileShell(
                    title: url,
                    media: _workGridPlaceholder(context, Icons.link),
                    onTap: () => openInlineLink(context, url),
                  );
                },
              ),
            ),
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
/// Like [TileLayout] but for a grid inside a vertically
/// scrolling page: the height is unbounded there, so
/// [TileLayout]'s main-axis count (`maxHeight / tileSize`)
/// throws on infinity. Only the width decides the column
/// count of a shrink-wrapped grid, so the main-axis count is
/// 1 and the quilt setting rides through untouched.
class _DetailTileLayout extends StatelessWidget {
  const _DetailTileLayout({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<List<String>>(
      valueListenable: settings.gridColumnsByMode,
      builder: (context, _, child) => ValueListenableBuilder<int>(
        valueListenable: settings.tileSize,
        builder: (context, tileSize, child) =>
            ValueListenableBuilder<GridQuilt>(
              valueListenable: settings.quilt,
              builder: (context, stagger, child) => LayoutBuilder(
                builder: (context, constraints) {
                  final int gridColumns = chosenGridColumns(context, settings);
                  final int crossAxisCount = gridColumns > 0
                      ? gridColumns
                      : max(1, constraints.maxWidth / tileSize).round();
                  return TileLayoutData(
                    tileHeightFactor: 1.2,
                    tileSize: tileSize,
                    mainAxisCount: 1,
                    crossAxisCount: crossAxisCount,
                    stagger: stagger,
                    gridColumns: gridColumns,
                    child: this.child,
                  );
                },
              ),
            ),
      ),
    );
  }
}

/// The shared tile frame for the work detail grids: a card with
/// the media filling the tile and the title caption below it —
/// the same look as the References page tiles.
class _WorkGridTileShell extends StatelessWidget {
  const _WorkGridTileShell({
    required this.title,
    required this.media,
    this.onTap,
    this.trailing,
  });

  final String title;

  final Widget media;

  final VoidCallback? onTap;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: media),
            _WorkGridCaption(title: title, trailing: trailing),
          ],
        ),
      ),
    );
  }
}

/// The caption under a grid tile's media: the title, one line.
class _WorkGridCaption extends StatelessWidget {
  const _WorkGridCaption({required this.title, this.trailing});

  final String title;

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).cardColor,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

/// A tile's media when there is no image to show: a muted panel
/// with an icon.
Widget _workGridPlaceholder(BuildContext context, IconData icon) => ColoredBox(
  color: Theme.of(context).colorScheme.surfaceContainerHighest,
  child: Center(child: Icon(icon, size: 40)),
);

/// One reference on the work detail page, as a grid tile: a local
/// file or image URL shows the image, a link to a post on a
/// supported source resolves to the real post and shows its
/// gallery tile, anything else shows an icon tile. Tap opens the
/// reference editor, exactly as the list row did.
class _WorkReferenceTile extends StatelessWidget {
  const _WorkReferenceTile({
    required this.reference,
    required this.repository,
    required this.resolveLink,
    required this.onEdit,
    required this.onRetryLink,
  });

  final StudioReference reference;

  final StudioRepository repository;

  /// The detail page's cached link resolution (see
  /// [_WorkDetailPageState._linkResolution]).
  final Future<PublicationLinkResolution> Function(StudioReference) resolveLink;

  final VoidCallback onEdit;

  final VoidCallback onRetryLink;

  @override
  Widget build(BuildContext context) {
    switch (reference.kind) {
      case StudioReferenceKind.file:
        return FutureBuilder<File?>(
          future: repository.localReferenceFile(reference.path),
          builder: (context, snapshot) {
            final File? file = snapshot.data;
            final Widget media = file != null
                ? Image.file(
                    file,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  )
                : _workGridPlaceholder(context, Icons.image_not_supported);
            return _WorkGridTileShell(
              title: reference.title,
              media: media,
              onTap: onEdit,
            );
          },
        );
      case StudioReferenceKind.url:
        return _WorkGridTileShell(
          title: reference.title,
          media: CachedNetworkImage(
            imageUrl: reference.path,
            // The app's cache manager, like the gallery: the
            // default manager would open its own cache directory.
            cacheManager: context.read<BaseCacheManager>(),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            placeholder: (context, url) =>
                const Center(child: CircularProgressIndicator()),
            errorWidget: (context, url, error) =>
                _workGridPlaceholder(context, Icons.image_not_supported),
          ),
          onTap: onEdit,
        );
      case StudioReferenceKind.link:
        return _linkTile(context);
      case StudioReferenceKind.video:
        return _videoTile(context);
    }
  }

  Widget _linkTile(BuildContext context) {
    if (parseCharacterPublicationLink(reference.path) == null) {
      return _WorkGridTileShell(
        title: reference.title,
        media: _workGridPlaceholder(context, Icons.link),
        onTap: onEdit,
      );
    }
    return FutureBuilder<PublicationLinkResolution>(
      future: resolveLink(reference),
      builder: (context, snapshot) {
        return switch (snapshot.data) {
          PublicationLinkResolved(:final post) => PostImageTile(
            post: post,
            bottomBar: _WorkGridCaption(title: reference.title),
            onTap: onEdit,
          ),
          PublicationLinkFailed() => _WorkGridTileShell(
            title: reference.title,
            media: _workGridPlaceholder(context, Icons.link_off),
            onTap: onRetryLink,
            trailing: IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.tr('Retry'),
              onPressed: onRetryLink,
            ),
          ),
          PublicationLinkUnsupported() => _WorkGridTileShell(
            title: reference.title,
            media: _workGridPlaceholder(context, Icons.link),
            onTap: onEdit,
          ),
          null => _WorkGridTileShell(
            title: reference.title,
            media: snapshot.hasError
                ? _workGridPlaceholder(context, Icons.link_off)
                : const Center(child: CircularProgressIndicator()),
            onTap: onEdit,
          ),
        };
      },
    );
  }

  Widget _videoTile(BuildContext context) {
    // A local video file (path is a file name, not a URL) and
    // remote videos without a post to resolve show a play tile;
    // a post link resolves to the real post like a link.
    final Uri? uri = Uri.tryParse(reference.path.trim());
    final bool isUrl =
        uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    if (isUrl && parseCharacterPublicationLink(reference.path) != null) {
      return _linkTile(context);
    }
    return _WorkGridTileShell(
      title: reference.title,
      media: _workGridPlaceholder(context, Icons.play_circle_outline),
      onTap: onEdit,
    );
  }
}

/// One linked published post on the work detail page, as a grid
/// tile: the resolved post's gallery tile (tap opens the post in
/// the gallery detail, browser fallback when the link does not
/// resolve — the same behaviour as the manual published-works
/// tiles), with a small delete button overlaid at the top-right.
/// An unresolvable link shows a placeholder tile instead.
class _WorkLinkTile extends StatefulWidget {
  const _WorkLinkTile({
    required this.link,
    required this.resolveLink,
    required this.onDelete,
  });

  final StudioWorkLink link;

  /// The detail page's cached link resolution (see
  /// [_WorkDetailPageState._linkResolutionForWorkLink]).
  final Future<PublicationLinkResolution> Function(StudioWorkLink) resolveLink;

  final VoidCallback onDelete;

  @override
  State<_WorkLinkTile> createState() => _WorkLinkTileState();
}

class _WorkLinkTileState extends State<_WorkLinkTile> {
  bool _resolving = false;

  Future<void> _open() async {
    final StudioWorkLink link = widget.link;
    final String url = link.url;
    if (url.isEmpty) return;
    setState(() => _resolving = true);
    try {
      final PublicationLinkResolution result = await widget.resolveLink(link);
      if (!mounted) return;
      switch (result) {
        case PublicationLinkResolved(:final post):
          pushResolvedPostDetail(context, post);
        case PublicationLinkFailed():
        case PublicationLinkUnsupported():
          await openInlineLink(context, url);
      }
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final StudioWorkLink link = widget.link;
    return FutureBuilder<PublicationLinkResolution>(
      future: widget.resolveLink(link),
      builder: (context, snapshot) {
        final PublicationLinkResolution? result = snapshot.data;
        final Widget tile = switch (result) {
          PublicationLinkResolved(:final post) => PostImageTile(
            post: post,
            bottomBar: _WorkGridCaption(title: link.title),
            onTap: _open,
          ),
          PublicationLinkFailed() ||
          PublicationLinkUnsupported() => _WorkGridTileShell(
            title: link.title,
            media: _workGridPlaceholder(context, Icons.link_off),
            onTap: _open,
          ),
          null => _WorkGridTileShell(
            title: link.title,
            media: snapshot.hasError
                ? _workGridPlaceholder(context, Icons.link_off)
                : const Center(child: CircularProgressIndicator()),
            onTap: _open,
          ),
        };
        return Stack(
          children: [
            tile,
            Positioned(top: 4, right: 4, child: _deleteButton(context)),
            if (_resolving) const Center(child: CircularProgressIndicator()),
          ],
        );
      },
    );
  }

  Widget _deleteButton(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
      shape: BoxShape.circle,
    ),
    child: IconButton(
      icon: const Icon(Icons.delete),
      iconSize: 18,
      tooltip: context.tr('Remove link'),
      onPressed: widget.onDelete,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    ),
  );
}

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
      title: Text(context.tr('Link a published work')),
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
              CreatorCategoryDropdown(
                value: _kind,
                labelText: 'Kind',
                outlined: true,
                onChanged: (value) => setState(() => _kind = value),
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
                label: Text(context.tr('Or pick a marked post')),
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
                        return Center(
                          child: Text(
                            context.tr('No published posts marked yet.'),
                          ),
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
                              PublishedWorkKind.musicVideo =>
                                Icons.library_music,
                              PublishedWorkKind.writing => Icons.menu_book,
                              PublishedWorkKind.crafting => Icons.handyman,
                              PublishedWorkKind.photography =>
                                Icons.photo_camera,
                              PublishedWorkKind.mixedMediaOthers =>
                                Icons.category,
                              _ => customCategoryIconData(
                                entry.kind.custom?.iconName,
                              ),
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
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _addFromUrl,
          child: Text(context.tr('Add link')),
        ),
      ],
    );
  }
}

/// Adds a new work item or edits an existing one.
class WorkEditorPage extends StatefulWidget {
  const WorkEditorPage({
    super.key,
    this.work,
    this.allowedKinds,
    this.sourceCharacterSearch,
    this.initialPlatformId,
  });

  final StudioWork? work;

  /// Which kinds the picker offers (the Requests page offers
  /// request/trade/personal, the Projects page offers project);
  /// null means all kinds (editing from the detail page).
  final List<StudioWorkKind>? allowedKinds;

  /// Searches a source's character tags (the "Search sources"
  /// character picker). Defaults to [searchSourceCharacters] —
  /// the live Derpibooru/e621 search; tests pass a canned
  /// function instead.
  final Future<List<Tag>> Function({
    required String query,
    required SourceCharacterHost host,
  })?
  sourceCharacterSearch;

  /// Task 7: preselected commission platform for a new work
  /// (the platform hub's Add manual request).
  final String? initialPlatformId;

  @override
  State<WorkEditorPage> createState() => _WorkEditorPageState();
}

class _WorkEditorPageState extends State<WorkEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<WorkEditorPage> {
  Map<String, TextEditingController> get _draftControllers => {
    'title': _titleController,
    'requester': _requesterController,
    'description': _descriptionController,
    'technique': _techniqueController,
    'tags': _tagsController,
    'price': _priceController,
    'externalUrl': _externalUrlController,
    'budget': _budgetController,
    'softwareCustom': _softwareCustomController,
    'customType': _customTypeController,
  };

  @override
  String get draftKey => widget.work?.id != null
      ? 'editor_draft_1083_work_edit_${widget.work!.id}'
      : 'editor_draft_1083_work_new';

  @override
  bool get draftIsNew => widget.work == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'controllers': draftControllersJson(_draftControllers),
    'platformId': _platformId,
    'kind': _kind.name,
    'urgency': _urgency.name,
    'medium': _medium?.name,
    'status': _status.name,
    'dueDate': _dueDate?.toIso8601String(),
    'currency': _currency.name,
    'software': _software?.name,
    'typeChoice': _typeChoice,
    'materials': _materials.map((m) => m.toJson()).toList(),
    'templateId': _templateId,
    'requesterContactId': _requesterContactId,
    'characterId': _characterId,
    'characterTag': _characterTag,
    'characterSource': _characterSource?.key,
    'nsfw': _nsfw,
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    applyDraftControllers(_draftControllers, json);
    setState(() {
      _platformId = json['platformId'] as String? ?? '';
      _kind = draftEnum(StudioWorkKind.values, json['kind'], _kind);
      _urgency = draftEnum(StudioWorkUrgency.values, json['urgency'], _urgency);
      _medium = draftEnumOrNull(StudioMedium.values, json['medium']);
      _status = draftEnum(StudioWorkStatus.values, json['status'], _status);
      _dueDate = DateTime.tryParse(json['dueDate'] as String? ?? '');
      _currency = draftEnum(StudioCurrency.values, json['currency'], _currency);
      _software = draftEnumOrNull(StudioSoftware.values, json['software']);
      _typeChoice = json['typeChoice'] as String?;
      _materials = [
        for (final Object? m in (json['materials'] as List? ?? const []))
          if (m is Map)
            WorkMaterial.fromJson(m.map((k, v) => MapEntry('$k', v))),
      ];
      _templateId = json['templateId'] as int?;
      _requesterContactId = json['requesterContactId'] as int?;
      _characterId = json['characterId'] as int?;
      _characterTag = json['characterTag'] as String?;
      _characterSource = SourceCharacterHost.fromKey(
        json['characterSource'] as String?,
      );
      _nsfw = json['nsfw'] as bool? ?? false;
      _selectedCharacterFuture = _characterId == null
          ? null
          : _charactersRepository.get(_characterId!);
    });
    _loadRequesterContact();
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      draftControllersEmpty(json);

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
  late final TextEditingController _externalUrlController =
      TextEditingController(text: widget.work?.externalUrl ?? '');

  /// Task 7: the commission platform id, '' for none.
  late String _platformId =
      widget.work?.platform ?? widget.initialPlatformId ?? '';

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

  late final ContactRepository _contactsRepository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late final CharacterRepository _charactersRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// The requester as a saved contact (schema v20): the id
  /// stored on the work, the loaded contact for the chip and
  /// its linked characters. Null for a free-typed name.
  late int? _requesterContactId = widget.work?.requesterContactId;
  Contact? _requesterContact;

  /// The work's character: a gallery character id, or a source
  /// character (tag + host) — never both at once. Nulls mean no
  /// character (existing works, and every kind except Fan Art /
  /// YCH, where the editor requires one).
  late int? _characterId = widget.work?.characterId;
  late String? _characterTag = widget.work?.characterTag;
  late SourceCharacterHost? _characterSource = SourceCharacterHost.fromKey(
    widget.work?.characterSource,
  );

  /// The picked contact's linked characters (gallery), loaded
  /// when a contact is picked; null when no contact is picked.
  Future<List<StudioCharacter>>? _linkedCharactersFuture;

  /// The selected gallery character, for its name + thumbnail
  /// in the character section; null when none is selected.
  Future<StudioCharacter?>? _selectedCharacterFuture;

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
  late bool _nsfw =
      widget.work?.id != null &&
      ContentMarks.instance.isElementNsfw('work:${widget.work!.id}');

  String? _formError;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers(_draftControllers.values.toList());
    _loadLookups();
    _loadRequesterContact();
    if (_characterId != null) {
      _selectedCharacterFuture = _charactersRepository.get(_characterId!);
    }
  }

  /// Loads the saved requester contact (editing an existing
  /// work) and its linked characters, for the chip + the
  /// character section's "From <contact>" picks.
  Future<void> _loadRequesterContact() async {
    final int? id = _requesterContactId;
    if (id == null) return;
    final Contact? contact = await _contactsRepository.get(id);
    if (!mounted) return;
    setState(() {
      _requesterContact = contact;
      _linkedCharactersFuture = contact == null
          ? null
          : _loadLinkedCharacters(contact);
    });
  }

  /// The contact's linked characters, in gallery order — ids
  /// that no longer exist (deleted characters) are skipped.
  /// (`ContactRepository.linkedCharacters` does not exist yet —
  /// the Contacts agent's doc points at it — so the editor
  /// resolves the ids itself through the character repository.)
  Future<List<StudioCharacter>> _loadLinkedCharacters(Contact contact) async {
    final List<StudioCharacter?> found = await Future.wait(
      contact.characterIds.map(_charactersRepository.get),
    );
    return found.whereType<StudioCharacter>().toList();
  }

  /// Whether the type picked so far needs a character (Fan Art /
  /// YCH) — the character section shows the * and the save
  /// refuses without one.
  bool get _characterRequired =>
      StudioWork.requiresCharacterForType(_requestTypeToSave);

  bool get _hasCharacter =>
      _characterId != null ||
      (_characterTag != null &&
          _characterTag!.trim().isNotEmpty &&
          _characterSource != null);

  void _selectGalleryCharacter(StudioCharacter character) {
    setState(() {
      _characterId = character.id;
      _characterTag = null;
      _characterSource = null;
      _selectedCharacterFuture = character.id == null
          ? null
          : _charactersRepository.get(character.id!);
    });
  }

  void _selectSourceCharacter(SourceCharacterRef ref) {
    setState(() {
      _characterId = null;
      _selectedCharacterFuture = null;
      _characterTag = ref.tag;
      _characterSource = ref.host;
    });
  }

  void _clearCharacter() {
    setState(() {
      _characterId = null;
      _selectedCharacterFuture = null;
      _characterTag = null;
      _characterSource = null;
    });
  }

  /// Picks the requester from the Contact List: the contact's id
  /// is stored next to the display name, and its linked
  /// characters become quick picks in the character section.
  Future<void> _pickRequesterContact() async {
    final Contact? picked = await showDialog<Contact>(
      context: context,
      builder: (context) =>
          _ContactPickerDialog(repository: _contactsRepository),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _requesterContactId = picked.id;
      _requesterContact = picked;
      _requesterController.text = picked.name;
      _linkedCharactersFuture = _loadLinkedCharacters(picked);
    });
  }

  Future<void> _pickGalleryCharacter() async {
    final StudioCharacter? picked = await showDialog<StudioCharacter>(
      context: context,
      builder: (context) => _GalleryCharacterPickerDialog(
        repository: _charactersRepository,
        selectedId: _characterId,
      ),
    );
    if (picked == null || !mounted) return;
    _selectGalleryCharacter(picked);
  }

  Future<void> _pickSourceCharacter() async {
    final SourceCharacterRef? picked = await showDialog<SourceCharacterRef>(
      context: context,
      builder: (context) => _SourceCharacterSearchDialog(
        search:
            widget.sourceCharacterSearch ??
            ({required String query, required SourceCharacterHost host}) =>
                searchSourceCharacters(query: query, host: host),
      ),
    );
    if (picked == null || !mounted) return;
    _selectSourceCharacter(picked);
  }

  /// Creates a character right here, without leaving the work
  /// editor (round 25, requirement 7): the character editor
  /// pops the saved character, which is selected straight away.
  Future<void> _createGalleryCharacter() async {
    final StudioCharacter? created = await Navigator.of(context)
        .push<StudioCharacter>(
          MaterialPageRoute(builder: (context) => const CharacterEditorPage()),
        );
    if (created == null || created.id == null) return;
    _selectGalleryCharacter(created);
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

  /// The work's character: required for Fan Art / YCH types,
  /// optional everywhere else. Three sources — the picked
  /// contact's linked characters, the Characters gallery, and a
  /// source-character search (Derpibooru / e621 tags). A gallery
  /// character and a source character never coexist: picking one
  /// clears the other.
  Widget _characterSection() {
    final bool required = _characterRequired;
    final SourceCharacterRef? source =
        _characterTag != null &&
            _characterTag!.trim().isNotEmpty &&
            _characterSource != null
        ? SourceCharacterRef(tag: _characterTag!, host: _characterSource!)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Character${required ? ' *' : ''}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_characterId != null)
          FutureBuilder<StudioCharacter?>(
            future: _selectedCharacterFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              final StudioCharacter? character = snapshot.data;
              if (character == null) {
                return Text(
                  context.tr(
                    'That character no longer exists — pick another one.',
                  ),
                );
              }
              return _characterTile(
                leading: character.mainImage == null
                    ? null
                    : CharacterImageView(
                        repository: _charactersRepository,
                        image: character.mainImage!,
                        width: 48,
                        height: 48,
                      ),
                title: character.name,
                subtitle: character.species.isEmpty
                    ? character.type.label
                    : '${character.type.label} • ${character.species}',
              );
            },
          )
        else if (source != null)
          _characterTile(
            leading: const Icon(Icons.tag),
            title: source.tag,
            subtitle: 'Source character • ${source.host.label}',
          )
        else
          Text(
            required
                ? 'Fan Art and YCH works need a character — pick one below.'
                : 'No character assigned (optional).',
            style: required
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
        if (_requesterContact != null) ...[
          const SizedBox(height: 8),
          FutureBuilder<List<StudioCharacter>>(
            future: _linkedCharactersFuture,
            builder: (context, snapshot) {
              final List<StudioCharacter> linked = snapshot.data ?? const [];
              if (linked.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('From ${_requesterContact!.name}:'),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final StudioCharacter character in linked)
                        ChoiceChip(
                          label: Text(character.name),
                          selected: _characterId == character.id,
                          onSelected: _saving
                              ? null
                              : (_) => _selectGalleryCharacter(character),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _saving ? null : _pickGalleryCharacter,
              icon: const Icon(Icons.pets),
              label: Text(context.tr('Gallery')),
            ),
            FilledButton.tonalIcon(
              onPressed: _saving ? null : _pickSourceCharacter,
              icon: const Icon(Icons.search),
              label: Text(context.tr('Search sources')),
            ),
            FilledButton.tonalIcon(
              onPressed: _saving ? null : _createGalleryCharacter,
              icon: const Icon(Icons.person_add),
              label: Text(context.tr('Create new')),
            ),
          ],
        ),
      ],
    );
  }

  /// The selected character's row: thumbnail (or icon), name,
  /// subtitle, and an X that clears the character.
  Widget _characterTile({
    required Widget? leading,
    required String title,
    required String subtitle,
  }) {
    return ListTile(
      leading: leading == null
          ? null
          : ClipRRect(borderRadius: BorderRadius.circular(8), child: leading),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: IconButton(
        icon: const Icon(Icons.clear),
        tooltip: context.tr('Remove character'),
        onPressed: _saving ? null : _clearCharacter,
      ),
      contentPadding: EdgeInsets.zero,
    );
  }

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    _requesterController.dispose();
    _descriptionController.dispose();
    _techniqueController.dispose();
    _tagsController.dispose();
    _priceController.dispose();
    _budgetController.dispose();
    _externalUrlController.dispose();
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
    // Fan Art and YCH works are OF a character: refuse to save
    // one without it (every other type keeps the character
    // optional). The check runs before any write — including
    // saving a newly typed custom type below.
    if (StudioWork.requiresCharacterForType(_requestTypeToSave) &&
        !_hasCharacter) {
      setState(
        () => _formError =
            'Fan Art and YCH works need a character — pick one before saving.',
      );
      return;
    }
    if (!isValidExternalWorkUrl(_externalUrlController.text)) {
      setState(
        () => _formError =
            'The platform link must be an http(s) URL (or left empty).',
      );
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
        requesterContactId: _requesterContactId,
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
        characterId: _characterId,
        characterTag: _characterTag,
        characterSource: _characterSource?.key,
        platform: _platformId,
        externalUrl: _externalUrlController.text.trim(),
        createdAt: widget.work?.createdAt,
        updatedAt: widget.work?.updatedAt,
      );
      if (work.id == null) {
        final int newId = await _repository.insertWork(work);
        if (work.materials.isNotEmpty)
          await _repository.ensureShopListForWork(
            workId: newId,
            title: work.title,
            materials: [
              for (final m in work.materials)
                (
                  materialId: m.materialId,
                  name: m.label,
                  price: m.price,
                  currency: m.currency.code,
                ),
            ],
          );
        await ContentMarks.instance.setElementNsfw('work:$newId', _nsfw);
        if (mounted) {
          await chooseImportFolder(
            context,
            section: _kind == StudioWorkKind.project ? 'projects' : 'requests',
            label: _kind == StudioWorkKind.project ? 'Projects' : 'Requests',
            itemId: '$newId',
          );
        }
      } else {
        await _repository.updateWork(work);
        if (work.id != null && work.materials.isNotEmpty)
          await _repository.ensureShopListForWork(
            workId: work.id!,
            title: work.title,
            materials: [
              for (final m in work.materials)
                (
                  materialId: m.materialId,
                  name: m.label,
                  price: m.price,
                  currency: m.currency.code,
                ),
            ],
          );
        if (work.id != null)
          await ContentMarks.instance.setElementNsfw('work:${work.id}', _nsfw);
      }
      await finishDraft();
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
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: context.tr('Save work'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      body: EditorPreviewLayout(
        preview: _workPreview(context),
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
              if (_templates.isNotEmpty) ...[
                DropdownButtonFormField<StudioTemplate>(
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Use a Custom Template',
                    hintText: context.tr(
                      'Pick a template to fill in this request',
                    ),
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
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      'Fills in the type, price, currency, medium, software and materials from the template.',
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                context.tr('Kind'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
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
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _requesterController,
                      decoration: InputDecoration(
                        labelText: 'Requested by',
                        hintText: context.tr(
                          'Who asked for it (requests and trades)',
                        ),
                        border: OutlineInputBorder(),
                      ),
                      enabled: !_saving,
                      // Typing a different name unlinks the picked
                      // contact: the id only ever sits next to the
                      // contact's own name (setting the text from
                      // the picker keeps the name, so it keeps the
                      // link).
                      onChanged: (value) {
                        final Contact? contact = _requesterContact;
                        if (contact != null && value.trim() != contact.name) {
                          setState(() {
                            _requesterContactId = null;
                            _requesterContact = null;
                            _linkedCharactersFuture = null;
                          });
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.contacts),
                    tooltip: context.tr('Pick a contact'),
                    onPressed: _saving ? null : _pickRequesterContact,
                  ),
                ],
              ),
              if (_requesterContact != null) ...[
                const SizedBox(height: 8),
                InputChip(
                  avatar: ContactAvatar(
                    contact: _requesterContact!,
                    repository: _contactsRepository,
                    radius: 12,
                  ),
                  label: Text(
                    'Contact: ${_requesterContact!.name} '
                    '(${_requesterContact!.categoryLabel})',
                  ),
                  onDeleted: _saving
                      ? null
                      : () => setState(() {
                          _requesterContactId = null;
                          _requesterContact = null;
                          _linkedCharactersFuture = null;
                        }),
                ),
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      'The name stays editable — changing it unlinks the contact.',
                    ),
                  ),
                ),
              ],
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
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _platformId,
                decoration: InputDecoration(
                  labelText: 'Commission platform (manual/link)',
                  hintText: context.tr('Where this request lives, if anywhere'),
                  border: OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(value: '', child: Text(context.tr('None'))),
                  for (final CommissionPlatform platform in commissionPlatforms)
                    DropdownMenuItem(
                      value: platform.id,
                      child: Text(platform.name),
                    ),
                  if (_platformId.isNotEmpty &&
                      commissionPlatformById(_platformId) == null)
                    DropdownMenuItem(
                      value: _platformId,
                      child: Text(_platformId),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (String? value) =>
                          setState(() => _platformId = value ?? ''),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _externalUrlController,
                decoration: InputDecoration(
                  labelText: 'Platform link (manual)',
                  hintText: context.tr(
                    'Paste the listing / order / profile link',
                  ),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                enabled: !_saving,
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Manual/link only: the app opens this link externally and sends nothing to the platform.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              // No autofocus: TagInput autofocuses by default, which
              // pops the keyboard (and opens the tag suggestions box)
              // the moment the editor opens — the Title is the first
              // field, not Tags. It also leaves the box open across
              // the whole session, and its close animation calls
              // setState when it finishes, which throws after dispose
              // if the editor pops with the box still open
              // (flutter_typeahead race). The box still opens when
              // the user taps the field.
              TagInput(
                controller: _tagsController,
                labelText: 'Tags',
                autofocus: false,
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Separate tags with spaces; use _ inside a tag name.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Urgency'),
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
                isExpanded: true,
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
                decoration: InputDecoration(
                  labelText: 'Technique',
                  hintText: context.tr('Digital illustration, watercolor, 3D…'),
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey(_customTypes.length),
                initialValue: _typeDropdownValue,
                decoration: InputDecoration(
                  labelText: 'Type',
                  hintText: context.tr('What kind of commission is this?'),
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final StudioTemplateType type
                      in StudioTemplateType.values)
                    DropdownMenuItem(
                      value: type.label,
                      child: Text(type.label),
                    ),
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
                  decoration: InputDecoration(
                    labelText: 'Custom type *',
                    hintText: context.tr('e.g. Animated YCH'),
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      'Saved as a new type — it will show up in this dropdown afterwards.',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _characterSection(),
              if (_medium == StudioMedium.digital) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<StudioSoftware>(
                  isExpanded: true,
                  initialValue: _software,
                  decoration: InputDecoration(
                    labelText: 'Software',
                    hintText: context.tr('What you draw in (digital work)'),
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
                            decoration: InputDecoration(
                              labelText: 'Budget',
                              hintText: context.tr('Planned budget (optional)'),
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            enabled: !_saving,
                          )
                        : TextField(
                            controller: _priceController,
                            decoration: InputDecoration(
                              labelText: 'Price',
                              hintText: context.tr(
                                'Price for this request (optional)',
                              ),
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
                      isExpanded: true,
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
                        tooltip: context.tr('Clear due date'),
                        onPressed: _saving
                            ? null
                            : () => setState(() => _dueDate = null),
                      ),
                    FilledButton.tonal(
                      onPressed: _saving ? null : _pickDueDate,
                      child: Text(context.tr('Pick date')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<StudioWorkStatus>(
                isExpanded: true,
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
      ),
    );
  }

  /// §1083 preview: the work as it will read saved.
  Widget _workPreview(BuildContext context) {
    Widget row(String label, String value) => value.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr(label),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(value.trim()),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _titleController.text.trim().isEmpty
              ? context.tr('Work')
              : _titleController.text.trim(),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 4),
        Text(
          [
            _kind.label,
            _status.label,
            if (_medium != null) _medium!.label,
            if (_dueDate != null)
              '${_dueDate!.year}-${_dueDate!.month.toString().padLeft(2, '0')}-${_dueDate!.day.toString().padLeft(2, '0')}',
          ].join(' · '),
        ),
        row('Requester', _requesterController.text),
        row('Description', _descriptionController.text),
        row('Technique', _techniqueController.text),
        row('Price', _priceController.text),
        if (_parseTags(_tagsController.text).isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final String tag in _parseTags(_tagsController.text))
                Chip(label: Text(tag)),
            ],
          ),
        ],
      ],
    );
  }
}

/// Picks a saved contact as the requester: search by name, one
/// row per contact (avatar, name, category, how to reach them).
/// Returns null when dismissed — the editor then keeps the
/// free-typed name.
class _ContactPickerDialog extends StatefulWidget {
  const _ContactPickerDialog({required this.repository});

  final ContactRepository repository;

  @override
  State<_ContactPickerDialog> createState() => _ContactPickerDialogState();
}

class _ContactPickerDialogState extends State<_ContactPickerDialog> {
  late final Future<List<Contact>> _contactsFuture = widget.repository.all();

  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Pick a contact')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search contacts',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<Contact>>(
                future: _contactsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(context.tr('Could not load the contacts.')),
                    );
                  }
                  final String query = _query.trim().toLowerCase();
                  final List<Contact> contacts = (snapshot.data ?? const [])
                      .where(
                        (contact) =>
                            query.isEmpty ||
                            contact.name.toLowerCase().contains(query),
                      )
                      .toList();
                  if (contacts.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'No contacts match — add one from the Contact List, or close this and type any name.',
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: contacts.length,
                    itemBuilder: (context, index) {
                      final Contact contact = contacts[index];
                      return ListTile(
                        leading: ContactAvatar(
                          contact: contact,
                          repository: widget.repository,
                        ),
                        title: Text(contact.name),
                        subtitle: Text(
                          '${contact.categoryLabel}'
                          '${contact.methodsSummary.isEmpty ? '' : ' • ${contact.methodsSummary}'}',
                        ),
                        onTap: () => Navigator.of(context).pop(contact),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// Picks a character from the Characters gallery: search by name
/// or species, one row per character — a contact-style row
/// ([CharacterAvatar], name, type • species/franchise).
/// Returns null when dismissed.
class _GalleryCharacterPickerDialog extends StatefulWidget {
  const _GalleryCharacterPickerDialog({
    required this.repository,
    this.selectedId,
  });

  final CharacterRepository repository;

  final int? selectedId;

  @override
  State<_GalleryCharacterPickerDialog> createState() =>
      _GalleryCharacterPickerDialogState();
}

class _GalleryCharacterPickerDialogState
    extends State<_GalleryCharacterPickerDialog> {
  late final Future<List<StudioCharacter>> _charactersFuture = widget.repository
      .all();

  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Pick a character')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search characters',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<StudioCharacter>>(
                future: _charactersFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(context.tr('Could not load the characters.')),
                    );
                  }
                  final List<StudioCharacter> characters =
                      (snapshot.data ?? const [])
                          .where(
                            (character) =>
                                characterMatchesQuery(character, _query),
                          )
                          .toList();
                  if (characters.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'No characters match — add one in the Characters gallery first.',
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: characters.length,
                    itemBuilder: (context, index) {
                      final StudioCharacter character = characters[index];
                      final bool selected =
                          character.id != null &&
                          character.id == widget.selectedId;
                      return ListTile(
                        leading: CharacterAvatar(
                          character: character,
                          repository: widget.repository,
                        ),
                        title: Text(character.name),
                        subtitle: Text(characterPickerSubtitle(character)),
                        trailing: selected ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.of(context).pop(character),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// Searches Derpibooru / e621 character tags for a source
/// character: type a name (at least 3 characters), pick the
/// canonical tag. Returns null when dismissed.
class _SourceCharacterSearchDialog extends StatefulWidget {
  const _SourceCharacterSearchDialog({required this.search});

  final Future<List<Tag>> Function({
    required String query,
    required SourceCharacterHost host,
  })
  search;

  @override
  State<_SourceCharacterSearchDialog> createState() =>
      _SourceCharacterSearchDialogState();
}

class _SourceCharacterSearchDialogState
    extends State<_SourceCharacterSearchDialog> {
  final TextEditingController _queryController = TextEditingController();

  SourceCharacterHost _host = SourceCharacterHost.derpibooru;

  Future<List<Tag>>? _resultsFuture;

  String? _error;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  void _runSearch() {
    final String query = _queryController.text.trim();
    if (query.length < 3) {
      setState(() {
        _error = 'Type at least 3 characters.';
        _resultsFuture = null;
      });
      return;
    }
    setState(() {
      _error = null;
      _resultsFuture = widget.search(query: query, host: _host);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Search source characters')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            SegmentedButton<SourceCharacterHost>(
              segments: [
                for (final SourceCharacterHost host
                    in SourceCharacterHost.values)
                  ButtonSegment(value: host, label: Text(host.label)),
              ],
              selected: {_host},
              onSelectionChanged: (Set<SourceCharacterHost> value) {
                setState(() => _host = value.single);
                if (_queryController.text.trim().length >= 3) {
                  _runSearch();
                }
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryController,
                    decoration: InputDecoration(
                      labelText: 'Character name',
                      hintText: context.tr('e.g. twilight sparkle'),
                      border: OutlineInputBorder(),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: context.tr('Search characters'),
                  onPressed: _runSearch,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (_resultsFuture == null)
              Text(
                context.tr(
                  'Searches Derpibooru or e621 character tags — the work stores the tag + source, not a gallery character.',
                ),
              )
            else
              Expanded(
                child: FutureBuilder<List<Tag>>(
                  future: _resultsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(child: Text(snapshot.error.toString()));
                    }
                    final List<Tag> tags = snapshot.data ?? const [];
                    if (tags.isEmpty) {
                      return Center(
                        child: Text(
                          context.tr(
                            'No character tags found for "${_queryController.text.trim()}" on ${_host.label} — try the other source.',
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      itemCount: tags.length,
                      itemBuilder: (context, index) {
                        final Tag tag = tags[index];
                        return ListTile(
                          leading: const Icon(Icons.tag),
                          title: Text(tag.name),
                          subtitle: Text('${tag.count} posts'),
                          onTap: () => Navigator.of(
                            context,
                          ).pop(SourceCharacterRef(tag: tag.name, host: _host)),
                        );
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}
