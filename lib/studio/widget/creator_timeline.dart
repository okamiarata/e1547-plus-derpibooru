import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The creator-mode Timeline: what changed in the studio,
/// newest first, with due task reminders pinned above the log.
///
/// This is the creator counterpart of the viewer's followed-post
/// Timeline — the same `/timeline` drawer entry, branched by
/// mode in `lib/app/data/navigation.dart`. The history itself is
/// the shared activity log ([StudioRepository.allActivity], the
/// same one History and the creator Home read), rendered with
/// the shared [StudioActivityTile] so a change reads the same
/// everywhere.
///
/// Reminders due ([StudioTask.isReminderDue]) sit in their own
/// card at the top instead of interleaved by due date: a
/// reminder is actionable now, and interleaving would bury an
/// old one under newer activity. Tapping one opens its task
/// editor; the checkbox marks it done, like the Tasks page.
class CreatorTimelinePage extends StatefulWidget {
  const CreatorTimelinePage({super.key});

  @override
  State<CreatorTimelinePage> createState() => _CreatorTimelinePageState();
}

class _CreatorTimelineData {
  const _CreatorTimelineData({required this.activity, required this.tasks});

  final List<StudioActivity> activity;
  final List<StudioTask> tasks;

  List<StudioTask> get remindersDue {
    final List<StudioTask> due = tasks
        .where((task) => task.isReminderDue)
        .toList();
    due.sort((a, b) => a.reminderAt!.compareTo(b.reminderAt!));
    return due;
  }
}

class _CreatorTimelinePageState extends State<CreatorTimelinePage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<_CreatorTimelineData> _dataFuture = _load();

  Future<_CreatorTimelineData> _load() async {
    final (List<StudioActivity> activity, List<StudioTask> tasks) = await (
      _repository.allActivity(),
      _repository.allTasks(),
    ).wait;
    return _CreatorTimelineData(activity: activity, tasks: tasks);
  }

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
    setState(() {
      _dataFuture = _load();
    });
  }

  Future<void> _openTask(StudioTask task) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => StudioTaskEditorPage(task: task)),
    );
    _refresh();
  }

  Future<void> _toggleTask(StudioTask task, bool done) async {
    await _repository.setTaskDone(task, done);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Timeline')),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => FutureBuilder<_CreatorTimelineData>(
          future: _dataFuture,
          builder: (context, snapshot) {
            final _CreatorTimelineData? data = snapshot.data;
            if (data == null) {
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load timeline'),
                );
              }
              return const Center(child: HexagonalLoadingIndicator());
            }
            final List<StudioTask> remindersDue = data.remindersDue;
            if (data.activity.isEmpty && remindersDue.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.feed, size: 48),
                      SizedBox(height: 16),
                      Text(
                        'No changes yet',
                        style: TextStyle(fontSize: 20),
                        textAlign: TextAlign.center,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Changes in the creator sections — adding a '
                        'request, editing a reference, finishing a '
                        'project — and due task reminders will show '
                        'up here.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              );
            }
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                if (remindersDue.isNotEmpty) ...[
                  _remindersCard(context, remindersDue),
                  const SizedBox(height: 24),
                ],
                Text(
                  'Recent changes',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (data.activity.isEmpty)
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
                  for (final StudioActivity entry in data.activity)
                    StudioActivityTile(
                      entry: entry,
                      onTap: () => openStudioActivitySection(context, entry),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _remindersCard(BuildContext context, List<StudioTask> remindersDue) {
    return Card(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active),
                const SizedBox(width: 8),
                Text(
                  'Reminders due',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final StudioTask task in remindersDue)
              ListTile(
                leading: const Icon(Icons.alarm),
                title: Text(task.title),
                subtitle: Text(
                  'Reminder was ${DateFormatting.named(task.reminderAt!)}',
                ),
                trailing: Checkbox(
                  value: task.done,
                  onChanged: (value) => _toggleTask(task, value ?? false),
                ),
                onTap: () => _openTask(task),
              ),
          ],
        ),
      ),
    );
  }
}
