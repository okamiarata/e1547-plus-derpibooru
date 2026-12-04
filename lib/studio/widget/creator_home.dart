import 'dart:math';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The creator-mode Home: a local feed of the studio instead of
/// the source's post feed.
///
/// In order: an "At a glance" row with the counts that matter
/// (open works, works finished and waiting, references, notes —
/// each opens its section), then the actionable work sections
/// ("Urgent" — open high-urgency works — and "Due this week" —
/// open works due Monday–Sunday of this week), then one "Recent
/// <kind>" grid per published-work kind (manual entries only,
/// newest first, capped at 6 — see `home_feed.dart` and
/// [ManualPublishedTile]), and finally the recent activity log
/// ([StudioRepository.allActivity], newest first), which already
/// covers works, requests, projects, references, notes, tasks and
/// published marks. A section with nothing in it is not shown at
/// all — no empty header, no empty grid. Nothing here touches a
/// source: the viewer Home (`HomePage`) is a different page,
/// picked by the route branch in `lib/app/data/navigation.dart`.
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
  });

  final List<StudioActivity> activity;
  final List<StudioWork> works;
  final List<StudioReference> references;
  final List<StudioNote> notes;
  final List<StudioMaterial> materials;

  /// Manually added published works, newest first
  /// (`allManualPublished` orders by created_at DESC).
  final List<ManualPublishedWork> manual;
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
    ) = await (
      _repository.allActivity(),
      _repository.allWorks(),
      _repository.allReferences(),
      _repository.allNotes(),
      _repository.allMaterials(),
      _repository.allManualPublished(),
    ).wait;
    return _CreatorHomeData(
      activity: activity,
      works: works,
      references: references,
      notes: notes,
      materials: materials,
      manual: manual,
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
    setState(() => _dataFuture = _load());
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
                  );
              final int openWorks = data.works
                  .where((work) => work.isOpen)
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
                  data.manual.isEmpty;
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
              final List<StudioWork> urgent = urgentHomeWorks(data.works);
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
                            icon: Icons.note,
                            label: 'Notes',
                            count: data.notes.length,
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
                        ],
                      ),
                      if (urgent.isNotEmpty) ...[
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

  /// One row of the Urgent / Due this week sections.
  Widget _workTile(
    StudioWork work, {
    required IconData icon,
    required String subtitle,
  }) {
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(work.title),
        subtitle: Text(subtitle),
        onTap: () => _openWorkDetail(work),
      ),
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
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final int count;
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
            ],
          ),
        ),
      ),
    );
  }
}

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
