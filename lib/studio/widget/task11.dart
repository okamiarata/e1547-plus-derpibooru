import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Task 11 pages: Reminds (end of the drawer menu, this week by
/// closeness) and the Notifications centre (log, novedades,
/// update check, Notify-me registry). Both global, all modes.

StudioRepository _repo(BuildContext c) =>
    StudioRepository(database: c.read<AppStorage>().sqlite);
NotificationCenterRepository _center(BuildContext c) =>
    NotificationCenterRepository(database: c.read<AppStorage>().sqlite);

class RemindsPage extends StatefulWidget {
  const RemindsPage({super.key});
  @override
  State<RemindsPage> createState() => _RemindsPageState();
}

class _RemindsPageState extends State<RemindsPage> {
  // §245 (Okami 2026-12-13): Reminds also covers Fiction
  // missions and quests, not only Tasks / Events.
  late Future<List<StudioTask>> _future = _load();

  Future<List<StudioTask>> _load() async {
    final StudioRepository repo = _repo(context);
    return [
      ...await repo.allTasks(),
      ...await repo.allTasks(scope: StudioTaskScope.missions),
    ];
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
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Reminds')),
      ),
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => FutureBuilder<List<StudioTask>>(
          future: _future,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            final List<StudioTask> reminds = remindsThisWeek(snapshot.data!);
            if (reminds.isEmpty) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Nothing to remind this week.\n'
                    'Tasks, events, missions and quests due in '
                    'the next 7 days show here, nearest first.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            String? bucket;
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                for (final StudioTask task in reminds) ...[
                  if (remindBucket(task) != bucket) ...[
                    Builder(
                      builder: (context) {
                        bucket = remindBucket(task);
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                          child: Text(
                            bucket!,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        );
                      },
                    ),
                  ],
                  Card(
                    child: ListTile(
                      leading: Icon(
                        task.scope == StudioTaskScope.missions
                            ? (task.isEvent ? Icons.explore : Icons.flag)
                            : (task.isEvent ? Icons.event : Icons.task_alt),
                      ),
                      title: Text(task.title),
                      subtitle: Text(
                        [
                          if (task.scope == StudioTaskScope.missions)
                            task.isEvent ? 'Quest' : 'Mission',
                          DateFormatting.named(task.remindAt!),
                          if (task.location.isNotEmpty) task.location,
                          if (task.notify) 'Notify me on',
                        ].join(' • '),
                      ),
                      trailing: Checkbox(
                        value: task.done,
                        onChanged: (v) async {
                          // §217: linked tasks finish only when
                          // the work is Published.
                          if (!task.isEvent && task.linkedWorkId != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'This task follows its linked '
                                  'request/project: it is finished '
                                  'only when that work is Published',
                                ),
                              ),
                            );
                            return;
                          }
                          // §203: unchecked activities block
                          // finishing.
                          if ((v ?? false) && !task.canFinish) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Check every activity before '
                                  'marking this task finished',
                                ),
                              ),
                            );
                            return;
                          }
                          await _repo(context).setTaskDone(task, v ?? false);
                          if ((v ?? false) && task.id != null) {
                            final plugin = await NotificationHandler.of(
                              context,
                            ).notifications;
                            await TaskNotificationService(
                              plugin,
                            ).cancelTask(task.id!);
                          }
                        },
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => StudioTaskEditorPage(
                            task: task,
                            scope: task.scope,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            );
          },
        ),
      ),
    );
  }
}

class NotificationsCenterPage extends StatefulWidget {
  const NotificationsCenterPage({super.key});
  @override
  State<NotificationsCenterPage> createState() =>
      _NotificationsCenterPageState();
}

class _NotificationsCenterPageState extends State<NotificationsCenterPage> {
  late Future<
    (List<NotificationLogEntry>, List<NotifySubscription>, List<StudioTask>)
  >
  _future = _load();

  Future<
    (List<NotificationLogEntry>, List<NotifySubscription>, List<StudioTask>)
  >
  _load() async => (
    await _center(context).entries(),
    await _center(context).subscriptions(),
    await _repo(context).allTasks(),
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
    if (mounted) setState(() => _future = _load());
  }

  Future<void> _addSubscription() async {
    NotifyKind kind = NotifyKind.artist;
    final TextEditingController key = TextEditingController();
    final TextEditingController label = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Notify me'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<NotifyKind>(
                segments: const [
                  ButtonSegment(
                    value: NotifyKind.artist,
                    label: Text('Artist'),
                    icon: Icon(Icons.person),
                  ),
                  ButtonSegment(
                    value: NotifyKind.feed,
                    label: Text('Feed'),
                    icon: Icon(Icons.rss_feed),
                  ),
                ],
                selected: {kind},
                onSelectionChanged: (s) => setState(() => kind = s.single),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: key,
                decoration: InputDecoration(
                  labelText: kind == NotifyKind.artist
                      ? 'Artist name / handle'
                      : 'Feed name or URL',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: label,
                decoration: const InputDecoration(
                  labelText: 'Label (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Tags are managed in Subscriptions only.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if ((ok ?? false) && key.text.trim().isNotEmpty && mounted) {
      await _center(context).setSubscription(
        NotifySubscription(
          kind: kind,
          key: key.text.trim(),
          label: label.text.trim(),
        ),
      );
    }
  }

  Future<void> _checkUpdate() async {
    final AppInfoClient? updater = context.read<AppInfoClient?>();
    final Settings settings = context.read<Settings>();
    String message;
    NotifyKind kind = NotifyKind.update;
    if (updater == null) {
      message = 'Update check is not available here.';
    } else {
      try {
        final List<AppVersion> versions = await updater.getForkVersions();
        message = versions.isEmpty
            ? 'You have the newest version.'
            : 'A newer version is available: ${versions.first.version}';
      } on Object {
        message = 'Failed to check for updates.';
        kind = NotifyKind.app;
      }
    }
    await _center(context).log(
      NotificationLogEntry(
        kind: kind,
        title: '${displayAppName.value} update',
        body: message,
        createdAt: DateTime.now(),
      ),
    );
    if (settings.notificationsEnabled.value && mounted) {
      final plugin = await NotificationHandler.of(context).notifications;
      await TaskNotificationService(plugin).showNow(
        id: 700000002,
        title: '${displayAppName.value} update',
        body: message,
        globalEnabled: true,
        identity: settings.identity.value,
        style: settings.notificationLarge.value
            ? NotificationStyle.large
            : NotificationStyle.small,
        soundPath: settings.notificationSoundPath.value,
        imagePath: settings.notificationImagePath.value,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  IconData _icon(NotifyKind kind) => switch (kind) {
    NotifyKind.task => Icons.task_alt,
    NotifyKind.event => Icons.event,
    NotifyKind.tag => Icons.sell,
    NotifyKind.artist => Icons.person,
    NotifyKind.feed => Icons.rss_feed,
    NotifyKind.app => Icons.new_releases,
    NotifyKind.update => Icons.system_update,
  };

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Notifications'),
          actions: [
            IconButton(
              icon: const Icon(Icons.done_all),
              tooltip: 'Mark all read',
              onPressed: () => _center(context).markAllRead(),
            ),
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'Clear log',
              onPressed: () => _center(context).clearLog(),
            ),
          ],
        ),
      ),
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: _addSubscription,
        tooltip: 'Notify me: artist or feed',
        child: const Icon(Icons.add_alert),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => FutureBuilder(
          future: _future,
          builder: (context, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            final (entries, subs, tasks) = snapshot.data!;
            final List<StudioTask> notifyTasks = tasks
                .where((t) => t.notify && !t.done)
                .toList();
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(
                      settings.notificationsEnabled.value
                          ? Icons.notifications_active
                          : Icons.notifications_off,
                    ),
                    title: Text(
                      settings.notificationsEnabled.value
                          ? 'Notifications on (opt-in)'
                          : 'Notifications off',
                    ),
                    subtitle: Text(
                      '${settings.notificationLarge.value ? 'Large' : 'Small'}'
                      '${settings.notificationSoundPath.value.isNotEmpty ? ' • custom sound' : ''}'
                      ' — change in Settings',
                    ),
                    onTap: () => Navigator.of(context).pushNamed('/settings'),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _checkUpdate,
                  icon: const Icon(Icons.system_update),
                  label: const Text('Check for updates'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Notify me',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: const Icon(Icons.sell),
                  title: const Text('Tags'),
                  subtitle: const Text('Managed in Subscriptions only'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      Navigator.of(context).pushNamed('/subscriptions'),
                ),
                for (final StudioTask task in notifyTasks)
                  ListTile(
                    leading: Icon(
                      _icon(task.isEvent ? NotifyKind.event : NotifyKind.task),
                    ),
                    title: Text(task.title),
                    subtitle: Text(
                      task.remindAt == null
                          ? 'No reminder date'
                          : DateFormatting.named(task.remindAt!),
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => StudioTaskEditorPage(task: task),
                      ),
                    ),
                  ),
                for (final NotifySubscription sub in subs)
                  ListTile(
                    leading: Icon(_icon(sub.kind)),
                    title: Text(sub.display),
                    subtitle: Text('${sub.kind.name} • ${sub.key}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: sub.enabled,
                          onChanged: (v) => _center(context).setSubscription(
                            NotifySubscription(
                              kind: sub.kind,
                              key: sub.key,
                              label: sub.label,
                              enabled: v,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete),
                          tooltip: 'Remove',
                          onPressed: () =>
                              _center(context).deleteSubscription(sub.id!),
                        ),
                      ],
                    ),
                  ),
                if (notifyTasks.isEmpty && subs.isEmpty)
                  const Text(
                    'Nothing marked yet. Turn on Notify me in a '
                    'task/event, or add an artist/feed with +.',
                  ),
                const SizedBox(height: 16),
                const Divider(),
                Text('Log', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (entries.isEmpty)
                  const Text(
                    'No notifications yet. App news and update '
                    'checks are recorded here.',
                  )
                else
                  for (final NotificationLogEntry entry in entries)
                    Card(
                      child: ListTile(
                        leading: Icon(_icon(entry.kind)),
                        title: Text(
                          entry.title,
                          style: entry.read
                              ? null
                              : const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Text(
                          [
                            if (entry.body.isNotEmpty) entry.body,
                            DateFormatting.named(entry.createdAt),
                          ].join('\n'),
                        ),
                        trailing: entry.read
                            ? null
                            : const Icon(Icons.circle, size: 10),
                        onTap: () {
                          if (entry.id != null) {
                            _center(context).markRead(entry.id!);
                          }
                        },
                      ),
                    ),
                const SizedBox(height: 16),
              ],
            );
          },
        ),
      ),
    );
  }
}
