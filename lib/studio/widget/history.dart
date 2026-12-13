import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The creator's History: recent changes across all studio
/// sections (works, references, notes, tasks, published marks),
/// newest first.
///
/// This is NOT the app's browsing-history page (`HistoriesPage`):
/// in creator mode the drawer entry shows this page instead (see
/// `lib/app/data/navigation.dart`); in viewer mode it still shows
/// the browsing history.
class StudioHistoryPage extends StatefulWidget {
  const StudioHistoryPage({super.key});

  @override
  State<StudioHistoryPage> createState() => _StudioHistoryPageState();
}

class _StudioHistoryPageState extends State<StudioHistoryPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioActivity>> _activityFuture = _repository.allActivity();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    ContactRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    ContactRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _activityFuture = _repository.allActivity());
  }

  Future<void> _confirmClear() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text(
          'This deletes the whole activity log. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.clearActivity();
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('History'),
          actions: [
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'Clear history',
              onPressed: _confirmClear,
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<StudioActivity>>(
            future: _activityFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load history'),
                );
              }
              final List<StudioActivity> activity = snapshot.data ?? [];
              if (activity.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.history, size: 48),
                        SizedBox(height: 16),
                        Text(
                          'No changes yet',
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Changes in the creator sections — adding a '
                          'request, finishing a project, marking a '
                          'published post — will show up here.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ListView.builder(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                itemCount: activity.length,
                itemBuilder: (context, index) => StudioActivityTile(
                  entry: activity[index],
                  onTap: () =>
                      openStudioActivitySection(context, activity[index]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

String studioActivityVerb(String action) => switch (action) {
  'created' => 'Created',
  'updated' => 'Updated',
  'deleted' => 'Deleted',
  'status' => 'Status',
  'marked' => 'Marked',
  'unmarked' => 'Unmarked',
  'synced' => 'Synced',
  _ => action,
};

IconData studioActivityIcon(String section) => switch (section) {
  'request' => Icons.markunread_mailbox,
  'project' => Icons.folder,
  'reference' => Icons.collections_bookmark,
  'note' => Icons.note,
  'task' => Icons.task_alt,
  'material' || 'material-category' => Icons.inventory_2,
  'template' || 'custom-type' => Icons.request_page,
  'published' || 'manual' || 'work-link' => Icons.publish,
  'draft' => Icons.cloud_upload,
  'quote' => Icons.calculate,
  'depicted-character' || 'character' => Icons.pets,
  'story' => Icons.menu_book,
  'artist-request' => Icons.outgoing_mail,
  'contact' => Icons.contacts,
  'lore' => Icons.auto_stories,
  _ => Icons.history,
};

/// The drawer route for the section an activity entry belongs
/// to. The log stores the target's title, not its id, so a tap
/// opens the section rather than the exact item.
String? studioActivityRoute(StudioActivity entry) => switch (entry.section) {
  'request' => '/requests',
  'project' => '/projects',
  'reference' => '/references',
  'note' => '/journal',
  'task' => '/tasks',
  'material' || 'material-category' => '/materials',
  'template' || 'custom-type' => '/custom-templates',
  'quote' => '/calculator',
  'draft' => '/upload',
  'work-link' => '/requests',
  'artist-request' || 'contact' => '/contact-list',
  'lore' => '/lore',
  'story' => '/stories',
  // Character rows carry the type label as detail (task 12).
  'character' => switch (entry.detail) {
    'Fursona' || 'Ponysona' => '/characters/fursona-ponysona',
    'Roleplay Character' => '/characters/roleplay',
    'Media Character' => '/characters/media',
    _ => '/characters/original',
  },
  'published' || 'manual' || 'depicted-character' => switch (entry.detail) {
    'Commission' => '/commissions',
    'Artwork' => '/artworks',
    'Art Trade' => '/art-trades',
    'Fan Art' => '/fan-arts',
    'YCH' => '/ych',
    _ => '/artworks',
  },
  _ => null,
};

void openStudioActivitySection(BuildContext context, StudioActivity entry) {
  final String? route = studioActivityRoute(entry);
  if (route != null) Navigator.of(context).pushNamed(route);
}

/// One activity-log row, shared by History, the creator Home's
/// recent activity and the creator Timeline so the same change
/// reads the same everywhere: section icon, «Created»/«Updated»
/// verb, target, detail and modification date.
class StudioActivityTile extends StatelessWidget {
  const StudioActivityTile({super.key, required this.entry, this.onTap});

  final StudioActivity entry;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final String verb = studioActivityVerb(entry.action);
    return Card(
      child: ListTile(
        leading: Icon(studioActivityIcon(entry.section)),
        title: Text('$verb ${entry.target}'),
        subtitle: Text(
          [
            if (entry.detail != null) entry.detail!,
            DateFormatting.named(entry.createdAt),
          ].join(' • '),
        ),
        onTap: onTap,
      ),
    );
  }
}
