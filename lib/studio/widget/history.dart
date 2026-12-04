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
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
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
                itemBuilder: (context, index) => _activityTile(activity[index]),
              );
            },
          ),
        ),
      ),
    );
  }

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
