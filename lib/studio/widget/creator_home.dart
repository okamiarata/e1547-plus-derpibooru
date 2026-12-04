import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The creator-mode Home: a local feed of the studio instead of
/// the source's post feed.
///
/// Two parts: an "At a glance" row with the counts that matter
/// (open works, works finished and waiting, references, notes —
/// each opens its section) and the recent activity log
/// ([StudioRepository.allActivity], newest first), which already
/// covers works, requests, projects, references, notes, tasks and
/// published marks. Nothing here touches a source: the viewer
/// Home (`HomePage`) is a different page, picked by the route
/// branch in `lib/app/data/navigation.dart`.
///
/// Materials (round 24, worker 2) are wired in: the materials
/// count joins the "At a glance" row and material activity
/// (`section: 'material'` in the log) shows in the feed below,
/// with the same section → icon mapping as `StudioHistoryPage`.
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
  });

  final List<StudioActivity> activity;
  final List<StudioWork> works;
  final List<StudioReference> references;
  final List<StudioNote> notes;
  final List<StudioMaterial> materials;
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
    ) = await (
      _repository.allActivity(),
      _repository.allWorks(),
      _repository.allReferences(),
      _repository.allNotes(),
      _repository.allMaterials(),
    ).wait;
    return _CreatorHomeData(
      activity: activity,
      works: works,
      references: references,
      notes: notes,
      materials: materials,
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
                  data.materials.isEmpty;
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
          ),
        ),
      ),
    );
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
