import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/task/task.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// One thing due on a calendar day: either a studio work
/// (request/project) or a manual to-do task.
typedef _DueItem = ({
  String title,
  String subtitle,
  bool done,
  StudioWork? work,
  StudioTask? task,
});

/// Tasks / Events (task 11): one global to-do list + calendar
/// in every mode.
///
/// Requests and projects appear on their due dates; extra manual
/// tasks can be added with their own due date and an in-app
/// reminder. Reminders are surfaced here (the "Reminders due"
/// section) — no OS notification is scheduled for them (the app
/// has no timezone setup for scheduled notifications; see
/// PHILOMENA.md round 18).
///
/// Character tasks and the download-jobs queue (`TasksPage`)
/// stay reachable from this page's app-bar menu.
class StudioTasksPage extends StatefulWidget {
  const StudioTasksPage({super.key, this.autoAdd = false});

  /// Open the add-task editor on arrival (Creator Home).
  final bool autoAdd;

  @override
  State<StudioTasksPage> createState() => _StudioTasksPageState();
}

class _StudioTasksPageState extends State<StudioTasksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioTask>> _tasksFuture = _repository.allTasks();

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  DateTime _selectedDay = _dayOf(DateTime.now());

  static DateTime _dayOf(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openEditor(null, _selectedDay);
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _tasksFuture = _repository.allTasks();
      _worksFuture = _repository.allWorks();
    });
  }

  List<_DueItem> _dueItems(
    DateTime day,
    List<StudioTask> tasks,
    List<StudioWork> works,
  ) {
    final List<_DueItem> items = [];
    for (final StudioWork work in works) {
      if (work.isOpen && work.dueOn(day)) {
        items.add((
          title: work.title,
          subtitle: '${work.kind.label} • due',
          done: false,
          work: work,
          task: null,
        ));
      }
    }
    for (final StudioTask task in tasks) {
      if (task.dueOn(day)) {
        items.add((
          title: task.title,
          subtitle: task.notes.isNotEmpty ? task.notes : 'To-do',
          done: task.done,
          work: null,
          task: task,
        ));
      }
    }
    return items;
  }

  bool _hasDue(DateTime day, List<StudioTask> tasks, List<StudioWork> works) =>
      _dueItems(day, tasks, works).isNotEmpty;

  Future<void> _openEditor([StudioTask? task, DateTime? dueDate]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            StudioTaskEditorPage(task: task, dueDate: dueDate),
      ),
    );
    _refresh();
  }

  Future<void> _openWorkDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  Future<void> _toggleTask(StudioTask task, bool done) async {
    await _repository.setTaskDone(task, done);
    if (done && task.id != null && mounted) {
      final plugin = await NotificationHandler.of(context).notifications;
      await TaskNotificationService(plugin).cancelTask(task.id!);
    }
    _refresh();
  }

  Future<void> _importIcs() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['ics'],
    );
    final String? path = result?.files.single.path;
    if (path == null || !mounted) return;
    try {
      final List<StudioTask> parsed = parseIcs(await File(path).readAsString());
      final int added = await _repository.importCalendarTasks(parsed);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added == 0
                ? 'Nothing new to import (already imported or empty).'
                : 'Imported $added task(s)/event(s). '
                      'Recurring events import their first date only.',
          ),
        ),
      );
      _refresh();
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not import calendar: $e')));
    }
  }

  void _previousMonth() => setState(
    () => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1),
  );

  void _nextMonth() => setState(
    () => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Tasks / Events'),
          actions: [
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (value) async {
                switch (value) {
                  case 'import-ics':
                    await _importIcs();
                  case 'export-ics':
                    final List<StudioTask> tasks = await _repository.allTasks();
                    if (mounted) {
                      await Share.asFile(
                        context,
                        exportIcs(tasks),
                        'fluffyhoof-tasks-events.ics',
                      );
                    }
                  case 'character-tasks':
                    if (mounted) {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const CharacterTasksPage(),
                        ),
                      );
                    }
                  case 'download-jobs':
                    if (mounted) {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const TasksPage(),
                        ),
                      );
                    }
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'import-ics',
                  child: ListTile(
                    leading: Icon(Icons.file_upload),
                    title: Text('Import calendar (.ics)'),
                  ),
                ),
                PopupMenuItem(
                  value: 'export-ics',
                  child: ListTile(
                    leading: Icon(Icons.file_download),
                    title: Text('Export calendar (.ics)'),
                  ),
                ),
                PopupMenuItem(
                  value: 'character-tasks',
                  child: ListTile(
                    leading: Icon(Icons.pets),
                    title: Text('Character tasks'),
                  ),
                ),
                PopupMenuItem(
                  value: 'download-jobs',
                  child: ListTile(
                    leading: Icon(Icons.download),
                    title: Text('Download jobs'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(null, _selectedDay),
        tooltip: 'Add task / event',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<StudioTask>>(
            future: _tasksFuture,
            builder: (context, tasksSnapshot) => FutureBuilder<List<StudioWork>>(
              future: _worksFuture,
              builder: (context, worksSnapshot) {
                if (tasksSnapshot.connectionState == ConnectionState.waiting ||
                    worksSnapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: HexagonalLoadingIndicator());
                }
                final List<StudioTask> tasks = tasksSnapshot.data ?? [];
                final List<StudioWork> works = worksSnapshot.data ?? [];
                final List<StudioTask> remindersDue = tasks
                    .where((task) => task.isReminderDue)
                    .toList();
                final List<_DueItem> selectedItems = _dueItems(
                  _selectedDay,
                  tasks,
                  works,
                );
                // Art events are reference data, not due items: they
                // get their own section under the day's dues.
                final List<ArtEvent> selectedDayEvents = artEventsOn(
                  _selectedDay,
                );
                return ListView(
                  padding: LimitedWidthLayout.of(
                    context,
                  ).padding.add(defaultActionListPadding),
                  children: [
                    if (remindersDue.isNotEmpty)
                      Card(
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
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              for (final StudioTask task in remindersDue)
                                ListTile(
                                  leading: const Icon(Icons.alarm),
                                  title: Text(task.title),
                                  subtitle: Text(
                                    'Reminder was '
                                    '${DateFormatting.named(task.reminderAt!)}',
                                  ),
                                  trailing: Checkbox(
                                    value: task.done,
                                    onChanged: (value) =>
                                        _toggleTask(task, value ?? false),
                                  ),
                                  onTap: () => _openEditor(task),
                                ),
                            ],
                          ),
                        ),
                      ),
                    _calendarHeader(),
                    const SizedBox(height: 8),
                    _calendarGrid(tasks, works),
                    const SizedBox(height: 16),
                    Text(
                      'Due ${DateFormatting.named(_selectedDay)}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (selectedItems.isEmpty && selectedDayEvents.isEmpty)
                      const Text('Nothing due this day.')
                    else
                      for (final _DueItem item in selectedItems) _dueTile(item),
                    if (selectedDayEvents.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'Art events',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      for (final ArtEvent event in selectedDayEvents)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.palette),
                            title: Text(event.name),
                            subtitle: Text(
                              '${event.dateLabel(_selectedDay.year)} • '
                              '${event.blurb}',
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                    const Divider(),
                    Text(
                      'All tasks & events',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (tasks.isEmpty)
                      const Text(
                        'No tasks or events yet — add one with the + button.',
                      )
                    else
                      for (final StudioTask task in tasks) _taskTile(task),
                    const SizedBox(height: 16),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _calendarHeader() {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Previous month',
          onPressed: _previousMonth,
        ),
        Expanded(
          child: Text(
            DateFormat.yMMMM().format(
              DateTime(_focusedMonth.year, _focusedMonth.month),
            ),
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Next month',
          onPressed: _nextMonth,
        ),
      ],
    );
  }

  Widget _calendarGrid(List<StudioTask> tasks, List<StudioWork> works) {
    final DateTime first = DateTime(_focusedMonth.year, _focusedMonth.month);
    final int daysInMonth = DateTime(
      _focusedMonth.year,
      _focusedMonth.month + 1,
    ).difference(first).inDays;
    // Monday-first weeks (DateTime.weekday: Monday = 1).
    final int leadingBlanks = first.weekday - 1;
    final DateTime today = _dayOf(DateTime.now());
    const List<String> weekdays = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    return Column(
      children: [
        Row(
          children: [
            for (final String day in weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    day,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
          ),
          itemCount: leadingBlanks + daysInMonth,
          itemBuilder: (context, index) {
            if (index < leadingBlanks) return const SizedBox.shrink();
            final int dayNumber = index - leadingBlanks + 1;
            final DateTime day = DateTime(
              _focusedMonth.year,
              _focusedMonth.month,
              dayNumber,
            );
            final bool selected = day == _selectedDay;
            final bool isToday = day == today;
            final bool hasDue = _hasDue(day, tasks, works);
            // Art events mark the day with a second dot in the
            // theme's tertiary color — distinct from the primary
            // dot of due works/tasks. A day can show both.
            final bool hasEvent = artEventsOn(day).isNotEmpty;
            return InkWell(
              onTap: () => setState(() => _selectedDay = day),
              customBorder: const CircleBorder(),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: selected
                        ? Theme.of(context).colorScheme.primary
                        : isToday
                        ? Theme.of(context).colorScheme.primaryContainer
                        : null,
                    child: Text(
                      '$dayNumber',
                      style: TextStyle(
                        color: selected
                            ? Theme.of(context).colorScheme.onPrimary
                            : null,
                        fontWeight: isToday ? FontWeight.bold : null,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 6,
                    child: (hasDue || hasEvent)
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (hasDue)
                                Icon(
                                  Icons.circle,
                                  size: 5,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              if (hasDue && hasEvent) const SizedBox(width: 2),
                              if (hasEvent)
                                Icon(
                                  Icons.circle,
                                  size: 5,
                                  color: Theme.of(context).colorScheme.tertiary,
                                ),
                            ],
                          )
                        : null,
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _dueTile(_DueItem item) {
    final StudioWork? work = item.work;
    final StudioTask? task = item.task;
    if (work != null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.folder),
          title: Text(item.title),
          subtitle: Text(item.subtitle),
          onTap: () => _openWorkDetail(work),
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: Checkbox(
          value: item.done,
          onChanged: (value) => _toggleTask(task!, value ?? false),
        ),
        title: Text(
          item.title,
          style: item.done
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Text(item.subtitle),
        onTap: () => _openEditor(task),
      ),
    );
  }

  Widget _taskTile(StudioTask task) {
    return Card(
      child: ListTile(
        leading: Checkbox(
          value: task.done,
          onChanged: (value) => _toggleTask(task, value ?? false),
        ),
        title: Text(
          task.title,
          style: task.done
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Text(
          [
            if (task.dueDate != null)
              'Due ${DateFormatting.named(task.dueDate!)}',
            if (task.reminderAt != null)
              'Reminder ${DateFormatting.named(task.reminderAt!)}',
            if (task.isEvent) 'Event',
            if (task.location.isNotEmpty) task.location,
            if (task.notify) 'Notify me',
            if (task.notes.isNotEmpty) task.notes,
          ].join(' • '),
        ),
        onTap: () => _openEditor(task),
      ),
    );
  }
}

/// Adds a new to-do task or edits an existing one.
class StudioTaskEditorPage extends StatefulWidget {
  const StudioTaskEditorPage({super.key, this.task, this.dueDate});

  final StudioTask? task;

  /// Pre-fills the due date (adding from a calendar day).
  final DateTime? dueDate;

  @override
  State<StudioTaskEditorPage> createState() => _StudioTaskEditorPageState();
}

class _StudioTaskEditorPageState extends State<StudioTaskEditorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.task?.title ?? '',
  );
  late final TextEditingController _notesController = TextEditingController(
    text: widget.task?.notes ?? '',
  );

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late DateTime? _dueDate = widget.task?.dueDate ?? widget.dueDate;

  late DateTime? _reminderAt = widget.task?.reminderAt;

  late int? _workId = widget.task?.workId;

  late bool _done = widget.task?.done ?? false;

  late StudioTaskKind _kind = widget.task?.kind ?? StudioTaskKind.task;

  late bool _notify = widget.task?.notify ?? false;

  late final TextEditingController _locationController = TextEditingController(
    text: widget.task?.location ?? '',
  );

  bool _saving = false;

  String? _formError;

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    _locationController.dispose();
    super.dispose();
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

  Future<void> _pickReminder() async {
    final DateTime now = DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _reminderAt ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_reminderAt ?? now),
    );
    if (time == null || !mounted) return;
    setState(
      () => _reminderAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give it a title.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      // Built directly (not copyWith) so clearing the due date or
      // the reminder really clears it — copyWith cannot set a
      // nullable field to null.
      final StudioTask task = StudioTask(
        id: widget.task?.id,
        title: title,
        notes: _notesController.text.trim(),
        dueDate: _dueDate,
        reminderAt: _reminderAt,
        done: _done,
        workId: _workId,
        kind: _kind,
        notify: _notify,
        location: _locationController.text.trim(),
        externalUid: widget.task?.externalUid ?? '',
        createdAt: widget.task?.createdAt,
        updatedAt: widget.task?.updatedAt,
      );
      final int id = task.id ?? await _repository.insertTask(task);
      if (task.id != null) await _repository.updateTask(task);
      // Opt-in scheduling: global switch + this item's Notify me.
      if (mounted) {
        final Settings settings = context.read<Settings>();
        final plugin = await NotificationHandler.of(context).notifications;
        final StudioTask? saved = await _repository.getTask(id);
        if (saved != null) {
          final bool scheduled = await TaskNotificationService(plugin)
              .scheduleTask(
                task: saved,
                globalEnabled: settings.notificationsEnabled.value,
                identity: settings.identity.value,
                style: settings.notificationLarge.value
                    ? NotificationStyle.large
                    : NotificationStyle.small,
                soundPath: settings.notificationSoundPath.value,
                imagePath: settings.notificationImagePath.value,
              );
          if (scheduled && mounted) {
            await NotificationCenterRepository(
              database: context.read<AppStorage>().sqlite,
            ).log(
              NotificationLogEntry(
                kind: saved.isEvent ? NotifyKind.event : NotifyKind.task,
                title: saved.title,
                body:
                    'Reminder set for '
                    '${DateFormatting.named(saved.remindAt!)}',
                createdAt: DateTime.now(),
              ),
            );
          }
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the task: $e';
      });
    }
  }

  Future<void> _confirmDelete(StudioTask task) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${task.title}?'),
        content: const Text('This deletes the task. This cannot be undone.'),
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
      if (mounted) {
        final plugin = await NotificationHandler.of(context).notifications;
        await TaskNotificationService(plugin).cancelTask(task.id!);
      }
      await _repository.deleteTask(task.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.task == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New task / event' : 'Edit task / event'),
          actions: [
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: 'Delete task',
                onPressed: _saving ? null : () => _confirmDelete(widget.task!),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save task',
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
            TextField(
              controller: _notesController,
              decoration: const InputDecoration(
                labelText: 'Notes',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            SegmentedButton<StudioTaskKind>(
              segments: const [
                ButtonSegment(
                  value: StudioTaskKind.task,
                  label: Text('Task'),
                  icon: Icon(Icons.task_alt),
                ),
                ButtonSegment(
                  value: StudioTaskKind.event,
                  label: Text('Event'),
                  icon: Icon(Icons.event),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: _saving
                  ? null
                  : (s) => setState(() => _kind = s.single),
            ),
            if (_kind == StudioTaskKind.event) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _locationController,
                decoration: const InputDecoration(
                  labelText: 'Location (optional)',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
            ],
            SwitchListTile(
              title: const Text('Notify me'),
              subtitle: const Text(
                'Needs notifications on in Settings; fires at '
                'the reminder (or due date).',
              ),
              secondary: const Icon(Icons.notifications),
              value: _notify,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _notify = value),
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
            ListTile(
              leading: const Icon(Icons.alarm),
              title: Text(
                _reminderAt == null
                    ? 'No reminder'
                    : 'Remind ${DateFormatting.named(_reminderAt!)}',
              ),
              subtitle: const Text(
                'Shown in Reminds; with Notify me it also '
                'sends a notification.',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_reminderAt != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear reminder',
                      onPressed: _saving
                          ? null
                          : () => setState(() => _reminderAt = null),
                    ),
                  FilledButton.tonal(
                    onPressed: _saving ? null : _pickReminder,
                    child: const Text('Pick time'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FutureBuilder<List<StudioWork>>(
              future: _worksFuture,
              builder: (context, snapshot) {
                final List<StudioWork> works = snapshot.data ?? [];
                return DropdownButtonFormField<int?>(
                  initialValue: _workId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Linked work',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(child: Text('No work')),
                    for (final StudioWork work in works)
                      DropdownMenuItem<int?>(
                        value: work.id,
                        child: Text('${work.kind.label}: ${work.title}'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (int? value) => setState(() => _workId = value),
                );
              },
            ),
            if (!isNew) ...[
              const SizedBox(height: 16),
              CheckboxListTile(
                title: const Text('Done'),
                value: _done,
                onChanged: _saving
                    ? null
                    : (bool? value) => setState(() => _done = value ?? false),
              ),
            ],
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
              label: Text(_saving ? 'Saving…' : 'Save task'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
