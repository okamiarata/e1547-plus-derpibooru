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
    required this.comics,
    required this.folders,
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

  /// Creator-scope comics, stored order (newest last).
  final List<CreatorComic> comics;

  /// Every section folder, stored order (newest last).
  final List<SectionFolder> folders;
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
      List<CreatorComic> comics,
      List<SectionFolder> folders,
    ) = await (
      _repository.allActivity(),
      _repository.allWorks(),
      _repository.allReferences(),
      _repository.allNotes(),
      _repository.allMaterials(),
      _repository.allManualPublished(),
      _repository.allArtistRequests(),
      CreatorComicsStore.all(scope: 'creator'),
      SectionFoldersStore.all(),
    ).wait;
    return _CreatorHomeData(
      activity: activity,
      works: works,
      references: references,
      notes: notes,
      materials: materials,
      manual: manual,
      artistRequests: artistRequests,
      comics: comics,
      folders: folders,
    );
  }

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    ContactRepository.version.addListener(_refresh);
    CreatorComicsStore.version.addListener(_refresh);
    SectionFoldersStore.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    ContactRepository.version.removeListener(_refresh);
    CreatorComicsStore.version.removeListener(_refresh);
    SectionFoldersStore.version.removeListener(_refresh);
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
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Creator Home'))), // §383
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
      floatingActionButton: HomeAddFab(
        tooltip: context.tr('Add to Creator'),
        onPressed: () => showAddCreatorMenu(context),
      ),
      // §1112: same full-width Home as Fiction.
      body: LimitedWidthLayout.builder(
        maxWidth: double.infinity,
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          // §669: silent refresh, same as Fiction Home.
          builder: (context, _, _) => KeepLastDataFutureBuilder<_CreatorHomeData>(
            future: _dataFuture,
            errorBuilder: (context, error) => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Failed to load the studio')),
            ),
            builder: (context, data) {
              final int openRequests = data.works
                  .where(
                    (work) =>
                        work.isOpen && work.kind != StudioWorkKind.project,
                  )
                  .length;
              final int openProjects = data.works
                  .where(
                    (work) =>
                        work.isOpen && work.kind == StudioWorkKind.project,
                  )
                  .length;
              final int finishedWorks = data.works
                  .where((work) => work.isFinished)
                  .length;
              final bool empty =
                  data.activity.isEmpty &&
                  data.works.isEmpty &&
                  data.references.isEmpty &&
                  data.notes.isEmpty &&
                  data.materials.isEmpty &&
                  data.manual.isEmpty &&
                  data.artistRequests.isEmpty &&
                  data.comics.isEmpty &&
                  data.folders.isEmpty;
              if (empty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.brush, size: 48),
                        const SizedBox(height: 16),
                        Text(
                          context.tr('Nothing in the studio yet'),
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Add a request, a project, a reference or a note — recent activity will show up here.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => showAddCreatorMenu(context),
                          icon: const Icon(Icons.add),
                          label: Text(context.tr('Add to Creator')),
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
                    key: const PageStorageKey('creator-home'),
                    padding: LimitedWidthLayout.of(
                      context,
                    ).padding.add(defaultActionListPadding),
                    children: [
                      HomeSectionHeader(
                        icon: Icons.dashboard_outlined,
                        title: context.tr('At a glance'),
                      ),
                      const SizedBox(height: 8),
                      // §411/§416: shared At a glance cards,
                      // one single row at phone width
                      // (including the fifth Artist Requests
                      // card when present), accent icons,
                      // every card selectable.
                      HomeCountGrid(
                        mobileColumns: 5,
                        cards: [
                          HomeCountCard(
                            icon: Icons.mark_email_unread_outlined,
                            label: context.tr('Open Requests'),
                            count: openRequests,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => WorksPage(
                                  kinds: [
                                    StudioWorkKind.request,
                                    StudioWorkKind.trade,
                                    StudioWorkKind.personal,
                                  ],
                                  title: context.tr('Requests'),
                                ),
                              ),
                            ),
                          ),
                          HomeCountCard(
                            icon: Icons.assignment_outlined,
                            label: context.tr('Open Projects'),
                            count: openProjects,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => WorksPage(
                                  kinds: [StudioWorkKind.project],
                                  title: context.tr('Projects'),
                                ),
                              ),
                            ),
                          ),
                          HomeCountCard(
                            icon: Icons.check_circle,
                            label: context.tr('Finished'),
                            count: finishedWorks,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const FinishedPage(),
                              ),
                            ),
                          ),
                          HomeCountCard(
                            icon: Icons.collections_bookmark,
                            label: context.tr('References'),
                            count: data.references.length,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const ReferencesPage(),
                              ),
                            ),
                          ),
                          // Only when outgoing requests exist
                          // at all. There is no artist-requests
                          // list page; the requests live on
                          // their artist's contact detail.
                          if (data.artistRequests.isNotEmpty)
                            HomeCountCard(
                              icon: Icons.outgoing_mail,
                              label: context.tr('Artist Requests'),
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
                        _sectionHeader(context, Icons.priority_high, 'Urgent'),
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
                        _sectionHeader(
                          context,
                          Icons.calendar_today,
                          'Due this week',
                        ),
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
                      for (final PublishedWorkKind kind in <PublishedWorkKind>{
                        ...PublishedWorkKind.values,
                        for (final CustomCategoryDefinition definition
                            in storedCustomCategories(context, creator: true))
                          PublishedWorkKind.custom(definition),
                        ...data.manual
                            .map((entry) => entry.kind)
                            .where((kind) => kind.isCustom),
                      })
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
                      ..._recentComicsSection(context, data, hideNsfw),
                      ..._recentFoldersSection(context, data, hideNsfw),
                      ..._recentMaterialsSection(context, data, hideNsfw),
                      ..._recentReferencesSection(context, data, hideNsfw),
                      const SizedBox(height: 24),
                      HomeSectionHeader(
                        icon: Icons.history,
                        title: context.tr('Recent activity'),
                      ),
                      const SizedBox(height: 8),
                      if (recent.isEmpty)
                        Card(
                          child: ListTile(
                            leading: Icon(Icons.history),
                            title: Text(context.tr('No changes yet')),
                            subtitle: Text(
                              context.tr(
                                'Changes in the creator sections will show up here.',
                              ),
                            ),
                          ),
                        )
                      else
                        for (final StudioActivity entry in recent)
                          StudioActivityTile(entry: entry),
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

  Widget _recentSectionHeader(
    BuildContext context,
    IconData icon,
    String title,
    WidgetBuilder page,
  ) => HomeSectionHeader(
    icon: icon,
    title: title,
    onSeeAll: () =>
        Navigator.of(context).push(MaterialPageRoute(builder: page)),
  );

  List<Widget> _recentComicsSection(
    BuildContext context,
    _CreatorHomeData data,
    bool hideNsfw,
  ) {
    final List<CreatorComic> comics = data.comics.reversed
        .where((comic) => !(hideNsfw && comic.nsfw))
        .take(6)
        .toList();
    if (comics.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      _recentSectionHeader(
        context,
        Icons.auto_stories,
        'Recent Comics',
        (context) => const CreatorComicsPage(),
      ),
      const SizedBox(height: 8),
      _HomeTileGrid(
        tiles: [
          for (final CreatorComic comic in comics)
            _HomeTile(
              title: comic.title,
              subtitle:
                  '${comic.pageCount} files · '
                  '${comic.chapters.length} subfolders'
                  '${comic.nsfw ? ' · NSFW' : ''}'
                  '${comic.ai ? ' · AI' : ''}',
              cover: comic.cover,
              fallbackIcon: Icons.auto_stories,
              badge: MediaKind.folder,
              menuWidget: CreatorComicOptionsButton(comic: comic),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => CreatorComicReaderPage(comic: comic),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _recentFoldersSection(
    BuildContext context,
    _CreatorHomeData data,
    bool hideNsfw,
  ) {
    final List<SectionFolder> folders = _creatorFolders(data.folders)
        .where((folder) => !(hideNsfw && folder.nsfw))
        .toList()
        .reversed
        .take(6)
        .toList();
    if (folders.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      _recentSectionHeader(
        context,
        Icons.folder_outlined,
        'Recent Folders',
        (context) => _CreatorFoldersPage(folders: data.folders),
      ),
      const SizedBox(height: 8),
      _HomeTileGrid(
        tiles: [
          for (int i = 0; i < folders.length; i++)
            _folderTile(
              context,
              folders[i],
              data.folders,
              index: i,
              count: folders.length,
            ),
        ],
      ),
    ];
  }

  List<Widget> _recentMaterialsSection(
    BuildContext context,
    _CreatorHomeData data,
    bool hideNsfw,
  ) {
    final List<StudioMaterial> materials = [...data.materials]
      ..sort((a, b) {
        final int byUpdated = b.updatedAt.compareTo(a.updatedAt);
        return byUpdated != 0 ? byUpdated : (b.id ?? 0).compareTo(a.id ?? 0);
      });
    final List<StudioMaterial> recent = materials
        .where(
          (material) =>
              !(hideNsfw &&
                  ContentMarks.instance.isElementNsfw(
                    'material:${material.id}',
                  )),
        )
        .take(6)
        .toList();
    if (recent.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      _recentSectionHeader(
        context,
        Icons.inventory_2,
        'Recent Materials',
        (context) => const MaterialsPage(),
      ),
      const SizedBox(height: 8),
      _HomeTileGrid(
        tiles: [
          for (final StudioMaterial material in recent)
            _HomeTile(
              title: material.name,
              subtitle: [
                if (material.category.isNotEmpty) material.category,
                if (material.provider.isNotEmpty) material.provider,
                if (material.stock <= 0)
                  'Out of stock'
                else
                  'Stock: ${material.stock}',
              ].join(' · '),
              cover: material.mainImage == null
                  ? null
                  : material.mainImage!.isLocal
                  ? NoteImage.file(material.mainImage!.path)
                  : NoteImage.url(material.mainImage!.path),
              fallbackIcon: Icons.inventory_2,
              // §590: Recent Materials carries the same complete
              // ⋮ options as the Materials section.
              menuWidget: MaterialOptionsButton(material: material),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const MaterialsPage()),
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> _recentReferencesSection(
    BuildContext context,
    _CreatorHomeData data,
    bool hideNsfw,
  ) {
    final List<StudioReference> references = [...data.references]
      ..sort((a, b) {
        final int byCreated = b.createdAt.compareTo(a.createdAt);
        return byCreated != 0 ? byCreated : (b.id ?? 0).compareTo(a.id ?? 0);
      });
    final List<StudioReference> recent = references
        .where(
          (reference) =>
              !(hideNsfw &&
                  ContentMarks.instance.isElementNsfw(
                    'reference:${reference.id}',
                  )),
        )
        .take(6)
        .toList();
    if (recent.isEmpty) return const [];
    return [
      const SizedBox(height: 24),
      _recentSectionHeader(
        context,
        Icons.collections_bookmark,
        'Recent References',
        (context) => const ReferencesPage(),
      ),
      const SizedBox(height: 8),
      _HomeTileGrid(
        tiles: [
          for (final StudioReference reference in recent)
            _HomeTile(
              title: reference.title,
              subtitle: reference.kind.label,
              cover: _referenceCover(reference),
              fallbackIcon: Icons.collections_bookmark,
              menuWidget: ReferenceShareExportMenu(
                reference: reference,
                icon: Icons.more_vert,
                color: Colors.white,
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const ReferencesPage()),
              ),
            ),
        ],
      ),
    ];
  }

  static NoteImage? _referenceCover(StudioReference reference) {
    final String? thumbnail = reference.thumbnailPath;
    if (thumbnail != null && thumbnail.isNotEmpty) {
      return NoteImage.file(thumbnail);
    }
    return switch (reference.kind) {
      StudioReferenceKind.file =>
        reference.path.isEmpty ? null : NoteImage.file(reference.path),
      StudioReferenceKind.url =>
        reference.path.isEmpty ? null : NoteImage.url(reference.path),
      StudioReferenceKind.link || StudioReferenceKind.video =>
        reference.path.isEmpty ? null : NoteImage.post(reference.path),
    };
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
            trailing: overdue ? Chip(label: Text(context.tr('Overdue'))) : null,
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
          '${context.tr('Artist request • Agreed')} ${request.agreedDate == null ? context.tr('no date') : DateFormatting.named(request.agreedDate!)}',
        ),
        trailing: Chip(label: Text(context.tr('Overdue'))),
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

  Widget _sectionHeader(BuildContext context, IconData icon, String title) {
    return HomeSectionHeader(icon: icon, title: title);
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
      _ => kind.label,
    };
    return HomeSectionHeader(
      icon: publishedWorkKindIcon(kind),
      title: 'Recent $title',
      onSeeAll: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (context) => PublishedWorksPage(kind: kind)),
      ),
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
}

/// Creator Home global add selector, mirroring Fiction Home:
/// every Creator category/section with an add flow opens that
/// section's own create/import flow (`autoAdd`), instead of a
/// second implementation here. Published-work categories include
/// the user's custom categories, and the last option creates a
/// new Creator category (available or imported icon) and opens
/// its add/import flow right away. Derived sections with nothing
/// to create (Finished/Unfinished/History) and tools (calculator,
/// Submit) are not add categories.
Future<void> showAddCreatorMenu(BuildContext context) async {
  final List<CustomCategoryDefinition> custom = storedCustomCategories(
    context,
    creator: true,
  );
  final List<PublishedWorkKind> kinds = [
    ...PublishedWorkKind.values,
    for (final CustomCategoryDefinition definition in custom)
      PublishedWorkKind.custom(definition),
  ];
  String plural(PublishedWorkKind kind) => switch (kind) {
    PublishedWorkKind.commission => 'Commissions',
    PublishedWorkKind.artwork => 'Artworks',
    PublishedWorkKind.artTrade => 'Art Trades',
    PublishedWorkKind.fanArt => 'Fan Arts',
    _ => kind.label,
  };
  // §413: same unified Home "+" menu design as Fiction and
  // Multimedia (shared showHomeAddMenu).
  final String? choice = await showHomeAddMenu(
    context,
    title: context.tr('Add to Creator'),
    entries: [
      for (final PublishedWorkKind kind in kinds)
        HomeAddEntry(
          value: 'published:${kind.name}',
          leading: kind.custom != null
              ? CustomCategoryIcon(category: kind.custom!)
              : Icon(publishedWorkKindIcon(kind)),
          title: plural(kind),
          subtitle: context.tr('Add or import a work'),
        ),
      HomeAddEntry(
        value: 'requests',
        icon: Icons.mark_email_unread_outlined,
        title: context.tr('Requests'),
        subtitle: context.tr('Create a request, trade or personal work'),
        dividerBefore: true,
      ),
      HomeAddEntry(
        value: 'projects',
        icon: Icons.assignment_outlined,
        title: context.tr('Projects'),
        subtitle: context.tr('Create a project'),
      ),
      HomeAddEntry(
        value: 'comics',
        icon: Icons.auto_stories,
        title: context.tr('Comics'),
        subtitle: context.tr('Create or import a comic'),
      ),
      HomeAddEntry(
        value: 'references',
        icon: Icons.collections_bookmark,
        title: context.tr('References'),
        subtitle: context.tr('Add a file, image, link or post'),
      ),
      HomeAddEntry(
        value: 'journal',
        icon: Icons.note,
        title: context.tr('Journal / Notes'),
        subtitle: context.tr('Create a note or journal entry'),
      ),
      HomeAddEntry(
        value: 'materials',
        icon: Icons.inventory_2,
        title: context.tr('Materials'),
        subtitle: context.tr('Add a material'),
      ),
      HomeAddEntry(
        value: 'templates',
        icon: Icons.request_page,
        title: context.tr('Custom Templates'),
        subtitle: context.tr('Create a template'),
      ),
      HomeAddEntry(
        value: 'tasks',
        icon: Icons.task_alt,
        title: context.tr('Tasks'),
        subtitle: context.tr('Create a task'),
      ),
      HomeAddEntry(
        value: 'create-category',
        icon: Icons.add,
        title: context.tr('Create new category…'),
        subtitle: context.tr('Pick an available icon or import one'),
        dividerBefore: true,
      ),
    ],
  );
  if (!context.mounted || choice == null) return;
  if (choice.startsWith('published:')) {
    final PublishedWorkKind? kind = PublishedWorkKind.fromName(
      choice.substring('published:'.length),
    );
    if (kind == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => PublishedWorksPage(kind: kind, autoAdd: true),
      ),
    );
    return;
  }
  switch (choice) {
    case 'requests':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WorksPage(
            kinds: [
              StudioWorkKind.request,
              StudioWorkKind.trade,
              StudioWorkKind.personal,
            ],
            title: context.tr('Requests'),
            autoAdd: true,
          ),
        ),
      );
    case 'projects':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WorksPage(
            kinds: [StudioWorkKind.project],
            title: context.tr('Projects'),
            autoAdd: true,
          ),
        ),
      );
    case 'comics':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const CreatorComicsPage(autoAdd: true),
        ),
      );
    case 'references':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const ReferencesPage(autoAdd: true),
        ),
      );
    case 'journal':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const JournalPage(autoAdd: true),
        ),
      );
    case 'materials':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const MaterialsPage(autoAdd: true),
        ),
      );
    case 'templates':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const CustomRequestsPage(autoAdd: true),
        ),
      );
    case 'tasks':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const StudioTasksPage(autoAdd: true),
        ),
      );
    case 'create-category':
      final CustomCategoryDefinition? created = await createCustomCategory(
        context,
        creator: true,
        existingLabels: [
          for (final PublishedWorkKind kind in kinds) ...[
            kind.label,
            plural(kind),
          ],
        ],
      );
      if (created == null || !context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => PublishedWorksPage(
            kind: PublishedWorkKind.custom(created),
            autoAdd: true,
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
    return ValueListenableBuilder<List<String>>(
      valueListenable: context.read<Settings>().gridColumnsByMode,
      builder: (context, _, _) => ValueListenableBuilder<int>(
        valueListenable: context.read<Settings>().tileSize,
        builder: (context, tileSize, _) => LayoutBuilder(
          builder: (context, constraints) {
            final int chosen = chosenGridColumns(
              context,
              context.read<Settings>(),
            );
            final int crossAxisCount = chosen > 0
                ? chosen
                : max(2, (constraints.maxWidth / tileSize).round());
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
                siblings: [
                  for (final ManualPublishedWork entry in entries)
                    CreatorDetailSibling.manual(
                      entry: entry,
                      repository: repository,
                    ),
                ],
                siblingIndex: index,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Creator-mode folder sections (§144): every folder a Creator
/// section can hold. Fiction-only sections (characters,
/// stories, lore) and contacts stay out of Creator Home.
const Set<String> _creatorFolderSections = {
  'commissions',
  'artworks',
  'art-trades',
  'fan-arts',
  'ych',
  'projects',
  'requests',
  'finished',
  'unfinished',
  'notes',
  'references',
  'materials',
  'custom-templates',
  'comics-creator',
};

List<SectionFolder> _creatorFolders(List<SectionFolder> folders) => [
  for (final SectionFolder folder in folders)
    if (_creatorFolderSections.contains(folder.section) ||
        folder.section.startsWith('creator-category:'))
      folder,
];

String _folderSectionLabel(String section) => switch (section) {
  'commissions' => 'Commissions',
  'artworks' => 'Artworks',
  'art-trades' => 'Art Trades',
  'fan-arts' => 'Fan Arts',
  'ych' => 'YCH',
  'projects' => 'Projects',
  'requests' => 'Requests',
  'finished' => 'Finished',
  'unfinished' => 'Unfinished',
  'notes' => 'Journal / Notes',
  'references' => 'References',
  'materials' => 'Materials',
  'custom-templates' => 'Custom Templates',
  'comics-creator' => 'Comics',
  _ when section.startsWith('creator-category:') => section.substring(
    'creator-category:'.length,
  ),
  _ => section,
};

_HomeTile _folderTile(
  BuildContext context,
  SectionFolder folder,
  List<SectionFolder> all, {
  int index = 0,
  int count = 1,
}) => _HomeTile(
  title: folder.title,
  subtitle:
      '${_folderSectionLabel(folder.section)} · '
      '${folder.itemIds.length} files · '
      '${all.where((f) => f.parentId == folder.id).length} subfolders'
      '${folder.nsfw ? ' · NSFW' : ''}',
  cover: folder.cover,
  fallbackIcon: Icons.folder_outlined,
  badge: MediaKind.folder,
  menuWidget: SectionFolderMenuButton(
    folder: folder,
    index: index,
    count: count,
    allFolders: all,
  ),
  onTap: () => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => SectionFoldersPage(
        section: folder.section,
        label: folder.title,
        parentId: folder.id,
      ),
    ),
  ),
);

/// "See all" of Recent Folders: every Creator folder, newest
/// first, opening its own section folder page.
class _CreatorFoldersPage extends StatelessWidget {
  const _CreatorFoldersPage({required this.folders});

  final List<SectionFolder> folders;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(title: Text(context.tr('Folders'))),
      drawer: routerDrawerFor(context),
      body: ValueListenableBuilder<int>(
        valueListenable: SectionFoldersStore.version,
        builder: (context, _, _) => FutureBuilder<List<SectionFolder>>(
          future: SectionFoldersStore.all(),
          builder: (context, snapshot) {
            final List<SectionFolder> all = snapshot.data ?? folders;
            final List<SectionFolder> creator = _creatorFolders(
              all,
            ).reversed.toList();
            if (creator.isEmpty) {
              return Center(child: Text(context.tr('No folders yet')));
            }
            return ListView(
              padding: defaultActionListPadding,
              children: [
                _HomeTileGrid(
                  tiles: [
                    for (int i = 0; i < creator.length; i++)
                      _folderTile(
                        context,
                        creator[i],
                        all,
                        index: i,
                        count: creator.length,
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One Recent Comics/Folders/Materials/References tile (§144),
/// same card shape as the published-work recent grids.
class _HomeTile extends StatelessWidget {
  const _HomeTile({
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.fallbackIcon,
    required this.onTap,
    this.badge,
    this.menuWidget,
  });

  final String title;
  final String subtitle;
  final NoteImage? cover;
  final IconData fallbackIcon;
  final VoidCallback onTap;
  final MediaKind? badge;
  final Widget? menuWidget;

  @override
  Widget build(BuildContext context) {
    // §414 unified Creator-style element tile.
    return ElementTile(
      cover: cover == null
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Icon(fallbackIcon, size: 40),
            )
          : CoverImage(image: cover!, interactive: false),
      title: title,
      subtitle: subtitle,
      sectionIcon: fallbackIcon,
      menuWidget: menuWidget,
      onTap: onTap,
    );
  }
}

/// Grid shell shared by the §144 recent sections, same sizing
/// as [_HomeRecentGrid].
class _HomeTileGrid extends StatelessWidget {
  const _HomeTileGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: context.read<Settings>().gridColumnsByMode,
      builder: (context, _, _) => ValueListenableBuilder<int>(
        valueListenable: context.read<Settings>().tileSize,
        builder: (context, tileSize, _) => LayoutBuilder(
          builder: (context, constraints) {
            final int chosen = chosenGridColumns(
              context,
              context.read<Settings>(),
            );
            final int crossAxisCount = chosen > 0
                ? chosen
                : max(2, (constraints.maxWidth / tileSize).round());
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                childAspectRatio: 1 / 1.2,
              ),
              itemCount: tiles.length,
              itemBuilder: (context, index) => tiles[index],
            );
          },
        ),
      ),
    );
  }
}
