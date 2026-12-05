import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The creator-mode Home: a local feed of the studio instead of
/// the source's post feed.
///
/// In order: an "At a glance" row with the counts that matter
/// (open works, works finished and waiting, references,
/// journal/notes, materials — plus an "Artist Requests" card
/// when outgoing artist requests exist at all — each opens its
/// section), then the actionable work sections ("Urgent" — open
/// high-urgency works AND open works past their due date, with
/// the Overdue badge, plus overdue outgoing artist requests —
/// and "Due this week" — open works due Monday–Sunday of this
/// week), then one "Recent <kind>" grid per published-work kind
/// (manual entries only, newest first, capped at 6 — see
/// `home_feed.dart` and [ManualPublishedTile]), and finally the
/// recent activity log ([StudioRepository.allActivity], newest
/// first), which already covers works, requests, projects,
/// references, notes, tasks and published marks. A section with
/// nothing in it is not shown at all — no empty header, no empty
/// grid. Nothing here touches a source: the viewer Home
/// (`HomePage`) is a different page, picked by the route branch
/// in `lib/app/data/navigation.dart`.
///
/// Work rows carry the same preview strip as the Requests list
/// (up to 3 attachment thumbnails + a count chip — the
/// fix-round item-5 pattern in `works.dart`; the strip is
/// rebuilt here because that widget is private to `WorksPage`,
/// same resolver, same thumbnail rules).
///
/// Materials (round 24, worker 2) are wired in: the materials
/// count joins the "At a glance" row and material activity
/// (`section: 'material'` in the log) shows in the feed below,
/// with the same section → icon mapping as `StudioHistoryPage`.
///
/// The recent grids show manually added published works only.
/// Marked source posts are not resolved here — that would need a
/// client per identity on every Home open; the per-kind pages
/// already list them. The quick-save "+" on a post detail creates
/// manual entries, so works saved that way do show up here.
class CreatorHomePage extends StatefulWidget {
  const CreatorHomePage({super.key});

  @override
  State<CreatorHomePage> createState() => _CreatorHomePageState();
}

class _CreatorHomeData {
  const _CreatorHomeData({
    required this.activity,
    required this.works,
    required this.references,
    required this.notes,
    required this.materials,
    required this.manual,
    required this.artistRequests,
  });

  final List<StudioActivity> activity;
  final List<StudioWork> works;
  final List<StudioReference> references;
  final List<StudioNote> notes;
  final List<StudioMaterial> materials;

  /// Manually added published works, newest first
  /// (`allManualPublished` orders by created_at DESC).
  final List<ManualPublishedWork> manual;

  /// Outgoing requests made to artist contacts.
  final List<ArtistRequest> artistRequests;
}

class _CreatorHomePageState extends State<CreatorHomePage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<_CreatorHomeData> _dataFuture = _load();

  Future<_CreatorHomeData> _load() async {
    final (
      List<StudioActivity> activity,
      List<StudioWork> works,
      List<StudioReference> references,
      List<StudioNote> notes,
      List<StudioMaterial> materials,
      List<ManualPublishedWork> manual,
      List<ArtistRequest> artistRequests,
    ) = await (
      _repository.allActivity(),
      _repository.allWorks(),
      _repository.allReferences(),
      _repository.allNotes(),
      _repository.allMaterials(),
      _repository.allManualPublished(),
      _repository.allArtistRequests(),
    ).wait;
    return _CreatorHomeData(
      activity: activity,
      works: works,
      references: references,
      notes: notes,
      materials: materials,
      manual: manual,
      artistRequests: artistRequests,
    );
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
      _dataFuture = _load();
      _previewsCache.clear();
    });
  }

  /// One cached preview load per work id, so list rebuilds
  /// (version bumps) never re-fetch or re-resolve. Cleared on
  /// [_refresh].
  final Map<int, Future<_WorkPreviewLoad>> _previewsCache = {};

  late final PublicationLinkResolver _linkResolver = PublicationLinkResolver();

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

  /// A work's attachments for the preview strip: its references
  /// and published-work links, with thumbnails for the first few
  /// — the fix-round item-5 pattern from `WorksPage`
  /// (`works.dart`): the resolver is cached per link, so
  /// scrolling never re-fetches; a link that does not resolve
  /// simply has no thumbnail — it still counts in the total.
  Future<_WorkPreviewLoad> _loadPreviews(int workId) async {
    final List<StudioReference> references = await _repository.allReferences(
      workId: workId,
    );
    final List<StudioWorkLink> links = await _repository.allWorkLinks(workId);
    final int total = references.length + links.length;
    final List<_WorkPreview> previews = [];
    for (final StudioReference reference in references) {
      if (previews.length >= _maxStripThumbs) break;
      final _WorkPreview? preview = await _referencePreview(reference);
      if (preview != null) previews.add(preview);
    }
    for (final StudioWorkLink link in links) {
      if (previews.length >= _maxStripThumbs) break;
      final _WorkPreview? preview = await _linkPreview(link);
      if (preview != null) previews.add(preview);
    }
    return (total: total, previews: previews);
  }

  Future<_WorkPreview?> _referencePreview(StudioReference reference) async {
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

  Future<_WorkPreview?> _linkPreview(StudioWorkLink link) async {
    if (link.url.isEmpty) return null;
    return _resolvedPreview(link.url);
  }

  Future<_WorkPreview?> _resolvedPreview(String url) async {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Home')),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<_CreatorHomeData>(
            future: _dataFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the studio'),
                );
              }
              final _CreatorHomeData data =
                  snapshot.data ??
                  const _CreatorHomeData(
                    activity: [],
                    works: [],
                    references: [],
                    notes: [],
                    materials: [],
                    manual: [],
                    artistRequests: [],
                  );
              final int openWorks = data.works
                  .where((work) => work.isOpen)
                  .length;
              final int finishedWorks = data.works
                  .where((work) => work.isFinished)
                  .length;
              final int noteCount = data.notes
                  .where((note) => !note.isJournal)
                  .length;
              final int journalCount = data.notes
                  .where((note) => note.isJournal)
                  .length;
              final bool empty =
                  data.activity.isEmpty &&
                  data.works.isEmpty &&
                  data.references.isEmpty &&
                  data.notes.isEmpty &&
                  data.materials.isEmpty &&
                  data.manual.isEmpty &&
                  data.artistRequests.isEmpty;
              if (empty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.brush, size: 48),
                        SizedBox(height: 16),
                        Text(
                          'Nothing in the studio yet',
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Add a request, a project, a reference or a '
                          'note from the creator menu — recent activity '
                          'will show up here.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }
              final List<StudioActivity> recent = data.activity
                  .take(15)
                  .toList();
              // Urgent is the high-urgency works PLUS any open work
              // past its due date (the round-25 overdue rule — an
              // overdue work is urgent even at low urgency), soonest
              // due first. Overdue artist requests join the same
              // section as their own rows below.
              final List<StudioWork> urgent = {
                ...urgentHomeWorks(data.works),
                ...data.works.where(
                  (work) =>
                      work.isOpen &&
                      isWorkOverdue(
                        dueDate: work.dueDate,
                        status: work.status.name,
                      ),
                ),
              }.toList()..sort(_CreatorHomePageState._byDueDate);
              final List<ArtistRequest> overdueRequests = data.artistRequests
                  .where((request) => request.isOverdue)
                  .toList();
              final List<StudioWork> dueThisWeek = dueThisWeekHomeWorks(
                data.works,
              );
              // The NSFW switch hides NSFW manual entries from the
              // recent grids, like the published-works pages do.
              return ValueListenableBuilder<bool>(
                valueListenable: context.read<Settings>().hideNsfwPublished,
                builder: (context, hideNsfw, _) {
                  return ListView(
                    padding: LimitedWidthLayout.of(
                      context,
                    ).padding.add(defaultActionListPadding),
                    children: [
                      Text(
                        'At a glance',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _SummaryCard(
                            icon: Icons.pending_actions,
                            label: 'Open works',
                            count: openWorks,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const WorksPage(
                                  kinds: StudioWorkKind.values,
                                  title: 'Works',
                                ),
                              ),
                            ),
                          ),
                          _SummaryCard(
                            icon: Icons.check_circle,
                            label: 'Finished',
                            count: finishedWorks,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const FinishedPage(),
                              ),
                            ),
                          ),
                          _SummaryCard(
                            icon: Icons.collections_bookmark,
                            label: 'References',
                            count: data.references.length,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const ReferencesPage(),
                              ),
                            ),
                          ),
                          _SummaryCard(
                            icon: Icons.book,
                            label: 'Journal / Notes',
                            count: data.notes.length,
                            subtitle:
                                '$noteCount ${noteCount == 1 ? 'note' : 'notes'} • '
                                '$journalCount ${journalCount == 1 ? 'journal' : 'journals'}',
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const JournalPage(),
                              ),
                            ),
                          ),
                          _SummaryCard(
                            icon: Icons.inventory_2,
                            label: 'Materials',
                            count: data.materials.length,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const MaterialsPage(),
                              ),
                            ),
                          ),
                          // Only when outgoing requests exist at
                          // all — per-source-sections-only-when-
                          // non-empty. There is no artist-requests
                          // list page; the requests live on their
                          // artist's contact detail, reached from
                          // the contact list.
                          if (data.artistRequests.isNotEmpty)
                            _SummaryCard(
                              icon: Icons.outgoing_mail,
                              label: 'Artist Requests',
                              count: data.artistRequests.length,
                              subtitle: '${overdueRequests.length} overdue',
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => const ContactListPage(),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (urgent.isNotEmpty || overdueRequests.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _sectionHeader(context, 'Urgent'),
                        const SizedBox(height: 8),
                        for (final StudioWork work in urgent)
                          _workTile(
                            work,
                            icon: Icons.priority_high,
                            subtitle:
                                '${work.kind.label} • ${work.status.label} • '
                                '${_dueText(work)}',
                          ),
                        for (final ArtistRequest request in overdueRequests)
                          _artistRequestTile(request),
                      ],
                      if (dueThisWeek.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _sectionHeader(context, 'Due this week'),
                        const SizedBox(height: 8),
                        for (final StudioWork work in dueThisWeek)
                          _workTile(
                            work,
                            icon: Icons.calendar_today,
                            subtitle:
                                '${work.kind.label} • ${work.status.label} • '
                                'Due ${DateFormatting.named(work.dueDate!)}',
                          ),
                      ],
                      for (final PublishedWorkKind kind
                          in PublishedWorkKind.values)
                        if (_recentManual(
                          data.manual,
                          kind,
                          hideNsfw,
                        ).isNotEmpty) ...[
                          const SizedBox(height: 24),
                          _recentHeader(context, kind),
                          const SizedBox(height: 8),
                          _HomeRecentGrid(
                            entries: _recentManual(data.manual, kind, hideNsfw),
                            repository: _repository,
                          ),
                        ],
                      const SizedBox(height: 24),
                      Text(
                        'Recent activity',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (recent.isEmpty)
                        const Card(
                          child: ListTile(
                            leading: Icon(Icons.history),
                            title: Text('No changes yet'),
                            subtitle: Text(
                              'Changes in the creator sections will show up here.',
                            ),
                          ),
                        )
                      else
                        for (final StudioActivity entry in recent)
                          _activityTile(entry),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  /// Opens a work's detail page, like the Tasks page does.
  Future<void> _openWorkDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  /// Due-date order, soonest first; no due date sorts last
  /// (same rule as `home_feed.dart`).
  static int _byDueDate(StudioWork a, StudioWork b) {
    final DateTime? aDue = a.dueDate;
    final DateTime? bDue = b.dueDate;
    if (aDue == null && bDue == null) return 0;
    if (aDue == null) return 1;
    if (bDue == null) return -1;
    return aDue.compareTo(bDue);
  }

  /// Opens an overdue artist request's editor, so the urgent
  /// row acts on the request itself.
  Future<void> _openArtistRequest(ArtistRequest request) async {
    await showArtistRequestEditor(
      context,
      repository: _repository,
      artistContactId: request.artistContactId,
      request: request,
    );
    _refresh();
  }

  /// One row of the Urgent / Due this week sections: the work
  /// with an Overdue badge when the round-25 rule says so, and
  /// the same preview strip as the Requests list (up to 3
  /// thumbnails + count chip).
  Widget _workTile(
    StudioWork work, {
    required IconData icon,
    required String subtitle,
  }) {
    final bool overdue = isWorkOverdue(
      dueDate: work.dueDate,
      status: work.status.name,
    );
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: Icon(icon),
            title: Text(work.title),
            subtitle: Text(subtitle),
            trailing: overdue ? const Chip(label: Text('Overdue')) : null,
            onTap: () => _openWorkDetail(work),
          ),
          if (work.id != null)
            FutureBuilder<_WorkPreviewLoad>(
              future: _previewsCache.putIfAbsent(
                work.id!,
                () => _loadPreviews(work.id!),
              ),
              builder: (context, snapshot) {
                final _WorkPreviewLoad? previews = snapshot.data;
                if (previews == null || previews.total == 0) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _previewStrip(previews),
                );
              },
            ),
        ],
      ),
    );
  }

  /// One overdue artist-request row in the Urgent section:
  /// description, agreed date, Overdue badge; tap opens the
  /// request editor.
  Widget _artistRequestTile(ArtistRequest request) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.outgoing_mail),
        title: Text(
          request.description.isNotEmpty
              ? request.description
              : 'Request to artist',
        ),
        subtitle: Text(
          'Artist request • '
          'Agreed ${request.agreedDate == null ? 'no date' : DateFormatting.named(request.agreedDate!)}',
        ),
        trailing: const Chip(label: Text('Overdue')),
        onTap: () => _openArtistRequest(request),
      ),
    );
  }

  /// The row's preview strip: up to three 48x48 thumbnails of
  /// the work's references and published works, plus a count
  /// chip. `+N` when there are more attachments than thumbnails
  /// shown; when no thumbnail could be shown at all, the chip
  /// carries the total count instead, so the attachments stay
  /// visible. Rows with no attachments show no strip.
  Widget _previewStrip(_WorkPreviewLoad previews) {
    final int shown = previews.previews.length;
    final Widget? countChip = shown == 0
        ? Chip(
            avatar: const Icon(Icons.attach_file, size: 16),
            label: Text('${previews.total}'),
          )
        : previews.total > shown
        ? Chip(label: Text('+${previews.total - shown}'))
        : null;
    return Row(
      children: [
        for (final _WorkPreview preview in previews.previews)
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

  static String _dueText(StudioWork work) {
    final DateTime? due = work.dueDate;
    if (due == null) return 'No due date';
    return 'Due ${DateFormatting.named(due)}';
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(title, style: Theme.of(context).textTheme.titleMedium);
  }

  /// The header of a "Recent <kind>" grid, with a "See all" that
  /// opens the kind's published-works page.
  Widget _recentHeader(BuildContext context, PublishedWorkKind kind) {
    final String title = switch (kind) {
      PublishedWorkKind.commission => 'Commissions',
      PublishedWorkKind.artwork => 'Artworks',
      PublishedWorkKind.artTrade => 'Art Trades',
      PublishedWorkKind.fanArt => 'Fan Arts',
      PublishedWorkKind.ych => 'YCH',
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            'Recent $title',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => PublishedWorksPage(kind: kind),
            ),
          ),
          child: const Text('See all'),
        ),
      ],
    );
  }

  /// The newest manual entries of [kind] for a recent grid:
  /// NSFW entries are hidden when the portfolio switch is on,
  /// capped at 6 tiles. The repository already orders newest
  /// first, so this only filters and caps.
  List<ManualPublishedWork> _recentManual(
    List<ManualPublishedWork> manual,
    PublishedWorkKind kind,
    bool hideNsfw,
  ) {
    return manual
        .where(
          (entry) =>
              entry.kind == kind &&
              publishedWorkShown(hideNsfw: hideNsfw, isNsfw: entry.nsfw),
        )
        .take(6)
        .toList();
  }

  // Mirrors the section → icon mapping of StudioHistoryPage's
  // `_activityTile` (same log, shorter list); keep both in sync
  // when a section is added.
  Widget _activityTile(StudioActivity entry) {
    final (IconData icon, String verb) = switch (entry.section) {
      'request' => (Icons.markunread_mailbox, _verb(entry.action)),
      'project' => (Icons.folder, _verb(entry.action)),
      'reference' => (Icons.collections_bookmark, _verb(entry.action)),
      'note' => (Icons.note, _verb(entry.action)),
      'task' => (Icons.task_alt, _verb(entry.action)),
      'material' => (Icons.inventory_2, _verb(entry.action)),
      'template' => (Icons.request_page, _verb(entry.action)),
      'published' => (Icons.publish, _verb(entry.action)),
      'character' => (Icons.pets, _verb(entry.action)),
      _ => (Icons.history, _verb(entry.action)),
    };
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text('$verb ${entry.target}'),
        subtitle: Text(
          [
            if (entry.detail != null) entry.detail!,
            DateFormatting.named(entry.createdAt),
          ].join(' • '),
        ),
      ),
    );
  }

  String _verb(String action) => switch (action) {
    'created' => 'Created',
    'updated' => 'Updated',
    'deleted' => 'Deleted',
    'status' => 'Status',
    'marked' => 'Marked',
    'unmarked' => 'Unmarked',
    _ => action,
  };
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.icon,
    required this.label,
    required this.count,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;

  /// A second line under the label (e.g. the notes/journals
  /// split of the Journal / Notes card).
  final String? subtitle;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon),
              const SizedBox(height: 4),
              Text(
                count.toString(),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              if (subtitle != null)
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

/// One thumbnail for a work row's preview strip: a local file
/// or a remote image URL (a reference file, a reference image
/// URL, or a resolved post's preview).
typedef _WorkPreview = ({File? file, String? url});

/// A work's attachments for the preview strip: the total count
/// (references + published works) and the first few thumbnails.
typedef _WorkPreviewLoad = ({int total, List<_WorkPreview> previews});

/// Thumbnails shown in a row's preview strip at most.
const int _maxStripThumbs = 3;

/// One "Recent <kind>" grid: the same tiles the
/// published-works pages use ([ManualPublishedTile]), in the same
/// gallery sizing (the user's tile-size setting, 1.2 height
/// factor — the `TileLayout` defaults).
///
/// This does not use `TileLayout` itself: `TileLayout` reads the
/// available height to compute its row count, and this grid lives
/// in a `ListView`, where the height is unbounded.
class _HomeRecentGrid extends StatelessWidget {
  const _HomeRecentGrid({required this.entries, required this.repository});

  final List<ManualPublishedWork> entries;

  final StudioRepository repository;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: context.read<Settings>().tileSize,
      builder: (context, tileSize, _) => LayoutBuilder(
        builder: (context, constraints) {
          final int crossAxisCount = max(
            2,
            (constraints.maxWidth / tileSize).round(),
          );
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              childAspectRatio: 1 / 1.2,
            ),
            itemCount: entries.length,
            itemBuilder: (context, index) => ManualPublishedTile(
              entry: entries[index],
              repository: repository,
            ),
          );
        },
      ),
    );
  }
}
