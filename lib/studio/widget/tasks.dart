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
  const StudioTasksPage({
    super.key,
    this.autoAdd = false,
    this.scope = StudioTaskScope.tasks,
  });

  /// Open the add-task editor on arrival (Creator Home).
  final bool autoAdd;

  /// §218: Tasks / Events, or Fiction Missions / Quests
  /// (roleplay mission tasks + quests as adventures).
  final StudioTaskScope scope;

  bool get isMissions => scope == StudioTaskScope.missions;

  @override
  State<StudioTasksPage> createState() => _StudioTasksPageState();
}

class _StudioTasksPageState extends State<StudioTasksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioTask>> _tasksFuture = _repository.allTasks(
    scope: widget.scope,
  );

  late Future<List<StudioWork>> _worksFuture = widget.isMissions
      ? Future.value(const <StudioWork>[])
      : _repository.allWorks();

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
      _tasksFuture = _repository.allTasks(scope: widget.scope);
      _worksFuture = widget.isMissions
          ? Future.value(const <StudioWork>[])
          : _repository.allWorks();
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
          subtitle: task.notes.isNotEmpty
              ? task.notes
              : widget.isMissions
              ? (task.isQuest ? 'Quest' : 'Mission')
              : 'To-do',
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
        builder: (context) => StudioTaskEditorPage(
          task: task,
          dueDate: dueDate,
          scope: widget.scope,
        ),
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
    // §217: linked to a request/project, the task finishes
    // only when that work is Published — not by hand.
    if (!task.isEvent && task.linkedWorkId != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'This task follows its linked request/project: it is finished only when that work is Published',
            ),
          ),
        ),
      );
      return;
    }
    // §203: unchecked activities block finishing.
    if (done && !task.canFinish) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isMissions
                ? 'Check every activity before marking this mission finished'
                : 'Check every activity before marking this task finished',
          ),
        ),
      );
      return;
    }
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
      final int added = await _repository.importCalendarTasks([
        for (final StudioTask t in parsed) t.copyWith(scope: widget.scope),
      ]);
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

  /// §305/§306: import events from a public furry
  /// calendar (FurryGuides, FurryCons, FurMeetsLA,
  /// WikiFur upcoming events, mlpcon.info,
  /// ponycon.info) — pick
  /// from the upcoming
  /// list (search + multi select); dedupe by external
  /// uid on re-import.
  Future<void> _importExternalEvents(
    String sourceLabel,
    String noun,
    Future<List<ImportableEvent>> Function() fetch,
  ) async {
    final List<ImportableEvent> events;
    try {
      events = (await fetch()).where((event) => event.isUpcoming).toList();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$sourceLabel: $e')));
      }
      return;
    }
    if (!mounted) return;
    final List<ImportableEvent>? picked =
        await showDialog<List<ImportableEvent>>(
          context: context,
          builder: (context) => _ExternalEventsImportDialog(
            sourceLabel: sourceLabel,
            noun: noun,
            events: events,
          ),
        );
    if (picked == null || picked.isEmpty || !mounted) return;
    final int added = await _repository.importCalendarTasks([
      for (final ImportableEvent event in picked) event.toStudioTask(),
    ]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'Nothing new to import (already imported).'
              : 'Imported $added $noun(s) from $sourceLabel.',
        ),
      ),
    );
    _refresh();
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
          title: Text(
            widget.isMissions ? 'Missions / Quests' : 'Tasks / Events',
          ),
          actions: [
            PopupMenuButton<String>(
              tooltip: context.tr('More'),
              onSelected: (value) async {
                switch (value) {
                  case 'import-ics':
                    await _importIcs();
                  case 'import-furryguides':
                    await _importExternalEvents(
                      'FurryGuides',
                      'convention',
                      fetchFurryGuidesEvents,
                    );
                  case 'import-furrycons':
                    await _importExternalEvents(
                      'FurryCons',
                      'convention',
                      fetchFurryConsEvents,
                    );
                  case 'import-furmeetsla':
                    await _importExternalEvents(
                      'FurMeetsLA',
                      'event',
                      fetchFurMeetsLaEvents,
                    );
                  case 'import-wikifur':
                    await _importExternalEvents(
                      'WikiFur',
                      'event',
                      fetchWikiFurUpcomingEvents,
                    );
                  case 'import-mlpcon':
                    await _importExternalEvents(
                      'mlpcon.info',
                      'convention',
                      fetchMlpConEvents,
                    );
                  case 'import-ponycon':
                    await _importExternalEvents(
                      'ponycon.info',
                      'convention',
                      fetchPonyConEvents,
                    );
                  case 'export-ics':
                    final List<StudioTask> tasks = await _repository.allTasks(
                      scope: widget.scope,
                    );
                    if (mounted) {
                      await Share.exportText(
                        context,
                        exportIcs(tasks),
                        widget.isMissions
                            ? 'fluffyhoof-missions-quests.ics'
                            : 'fluffyhoof-tasks-events.ics',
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
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'import-ics',
                  child: ListTile(
                    leading: Icon(Icons.file_upload),
                    title: Text(context.tr('Import calendar (.ics)')),
                  ),
                ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-furryguides',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from FurryGuides')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-furrycons',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from FurryCons')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-furmeetsla',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from FurMeetsLA')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-wikifur',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from WikiFur')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-mlpcon',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from mlpcon.info')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'import-ponycon',
                    child: ListTile(
                      leading: Icon(Icons.event),
                      title: Text(context.tr('Import from ponycon.info')),
                    ),
                  ),
                PopupMenuItem(
                  value: 'export-ics',
                  child: ListTile(
                    leading: Icon(Icons.file_download),
                    title: Text(context.tr('Export calendar (.ics)')),
                  ),
                ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'character-tasks',
                    child: ListTile(
                      leading: Icon(Icons.pets),
                      title: Text(context.tr('Character tasks')),
                    ),
                  ),
                if (!widget.isMissions)
                  PopupMenuItem(
                    value: 'download-jobs',
                    child: ListTile(
                      leading: Icon(Icons.download),
                      title: Text(context.tr('Download jobs')),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(null, _selectedDay),
        tooltip: widget.isMissions ? 'Add mission / quest' : 'Add task / event',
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
                // §597: only the FIRST load shows the spinner.
                // A refresh (selecting/toggling a mission)
                // keeps the previous list — and its cover
                // images — on screen instead of blanking the
                // page for a frame and flickering every image.
                if ((tasksSnapshot.connectionState == ConnectionState.waiting &&
                        !tasksSnapshot.hasData) ||
                    (worksSnapshot.connectionState == ConnectionState.waiting &&
                        !worksSnapshot.hasData)) {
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
                final List<ArtEvent> selectedDayEvents = widget.isMissions
                    ? const []
                    : artEventsOn(_selectedDay);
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
                                    context.tr('Reminders due'),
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
                                    context.tr(
                                      'Reminder was ${DateFormatting.named(task.reminderAt!)}',
                                    ),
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
                      Text(context.tr('Nothing due this day.'))
                    else
                      for (final _DueItem item in selectedItems) _dueTile(item),
                    if (selectedDayEvents.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        context.tr('Art events'),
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
                      widget.isMissions
                          ? 'All missions & quests'
                          : 'All tasks & events',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (tasks.isEmpty)
                      Text(
                        widget.isMissions
                            ? 'No missions or quests yet — add one '
                                  'with the + button.'
                            : 'No tasks or events yet — add one '
                                  'with the + button.',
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
          tooltip: context.tr('Previous month'),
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
          tooltip: context.tr('Next month'),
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
    return StudioTaskCard(
      // §597: stable identity across refreshes/day selection
      // so the cover image state is never recreated (flicker).
      key: ValueKey('task-${task.id ?? task.title}'),
      task: task,
      subtitle: [
        if (task.dueDate != null) 'Due ${DateFormatting.named(task.dueDate!)}',
        if (task.reminderAt != null)
          'Reminder ${DateFormatting.named(task.reminderAt!)}',
        if (task.isEvent)
          task.eventTypeLabel.isEmpty
              ? (widget.isMissions ? 'Quest' : 'Event')
              : '${widget.isMissions ? 'Quest' : 'Event'} · '
                    '${task.eventTypeLabel}',
        if (!task.isEvent && widget.isMissions) 'Mission',
        if (task.location.isNotEmpty) task.location,
        if (task.notify) 'Notify me',
        if (task.attendees.isNotEmpty)
          '${task.attendees.length} attendee'
              '${task.attendees.length == 1 ? '' : 's'}',
        if (task.activities.isNotEmpty)
          'Activities ${task.activitiesDone}'
              '/${task.activities.length}',
        if (task.linkedItems.isNotEmpty) '${task.linkedItems.length} linked',
        if (task.notes.isNotEmpty) task.notes,
      ].join(' • '),
      onTap: () => _openEditor(task),
      onToggle: (value) => _toggleTask(task, value),
    );
  }
}

/// One task/event/mission/quest card (§557): the Tasks
/// hover design — cover image 16/9 on top when the task has
/// one (tapping it opens the task too, §244), checkbox,
/// title and subtitle below. Shared by Tasks and Reminds
/// so Reminds shows the same hover instead of a plain
/// icon row (Okami, 2026-12-16: "Tasks hover bien, Reminds
/// igual").
class StudioTaskCard extends StatelessWidget {
  const StudioTaskCard({
    super.key,
    required this.task,
    required this.subtitle,
    required this.onTap,
    required this.onToggle,
  });

  final StudioTask task;
  final String subtitle;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    // §577: with a hover, title/subtitle/checkbox ride the
    // translucent strip over it, no solid block below;
    // without one, the plain row stays.
    if (task.cover != null) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                  key: ValueKey(
                    'task-cover-${task.id ?? task.title}-${task.cover!.value}',
                  ),
                  image: task.cover!,
                  interactive: false,
                ),
                // §577 Missions/Tasks: kind bubble in the
                // corner over the hover, like every post.
                Positioned(
                  top: 4,
                  right: 4,
                  child: CornerBubbleIcon(
                    icon: task.isQuest
                        ? Icons.flag
                        : task.isMissionScope
                        ? Icons.assignment_outlined
                        : task.isEvent
                        ? Icons.event_outlined
                        : Icons.check_circle_outline,
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: TranslucentCoverStrip(
                    title: task.title,
                    subtitle: subtitle,
                    titleStyle: TextStyle(
                      color: Colors.white,
                      decoration: task.done ? TextDecoration.lineThrough : null,
                    ),
                    trailing: Checkbox(
                      value: task.done,
                      side: const BorderSide(color: Colors.white),
                      onChanged: (value) => onToggle(value ?? false),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: Checkbox(
              value: task.done,
              onChanged: (value) => onToggle(value ?? false),
            ),
            title: Text(
              task.title,
              style: task.done
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: subtitle.isEmpty ? null : Text(subtitle),
            onTap: onTap,
          ),
        ],
      ),
    );
  }
}

/// Searchable picker for linking an app element to a
/// task/event (§187), plus a pasted-link row.
class _TaskLinkPickerDialog extends StatefulWidget {
  const _TaskLinkPickerDialog({required this.options, required this.iconFor});

  final List<StudioTaskLink> options;
  final IconData Function(String kind) iconFor;

  @override
  State<_TaskLinkPickerDialog> createState() => _TaskLinkPickerDialogState();
}

class _TaskLinkPickerDialogState extends State<_TaskLinkPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _linkController = TextEditingController();

  /// §219: what a pasted link is linked as.
  String _pasteKind = 'link';

  @override
  void dispose() {
    _searchController.dispose();
    _linkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String query = _searchController.text.trim().toLowerCase();
    final List<StudioTaskLink> shown = widget.options
        .where(
          (o) =>
              query.isEmpty ||
              o.title.toLowerCase().contains(query) ||
              o.label.toLowerCase().contains(query),
        )
        .toList();
    return AlertDialog(
      title: Text(context.tr('Link element')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Search elements',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(context.tr('No elements match.')),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final StudioTaskLink option = shown[index];
                        return ListTile(
                          leading: Icon(widget.iconFor(option.kind)),
                          title: Text(
                            option.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(option.label),
                          onTap: () => Navigator.of(context).pop(option),
                        );
                      },
                    ),
            ),
            const Divider(),
            // §219: a pasted link can be a post, image, video,
            // music or wiki, like the Journal blocks; a local
            // file links as image/file by extension.
            Wrap(
              spacing: 6,
              children: [
                for (final (String kind, String label) in const [
                  ('link', 'Link'),
                  ('post', 'Post'),
                  ('image', 'Image'),
                  ('video', 'Video'),
                  ('music', 'Music'),
                  ('wiki', 'Wiki'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _pasteKind == kind,
                    onSelected: (_) => setState(() => _pasteKind = kind),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.attach_file, size: 18),
                  label: Text(context.tr('File / image')),
                  onPressed: () async {
                    final FilePickerResult? result = await FilePicker.platform
                        .pickFiles();
                    final String? path = result?.files.single.path;
                    if (path == null || !context.mounted) return;
                    final String name = path.split('/').last;
                    final bool image = RegExp(
                      r'\.(png|jpe?g|gif|webp|bmp|avif)$',
                      caseSensitive: false,
                    ).hasMatch(name);
                    Navigator.of(context).pop(
                      StudioTaskLink(
                        kind: image ? 'image' : 'file',
                        ref: 'file:$path',
                        title: name,
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _linkController,
                    decoration: const InputDecoration(
                      labelText: 'Or paste a link',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.url,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    final String url = _linkController.text.trim();
                    if (url.isEmpty) return;
                    Navigator.of(context).pop(
                      StudioTaskLink(kind: _pasteKind, ref: url, title: url),
                    );
                  },
                  child: Text(context.tr('Link')),
                ),
              ],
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

/// Adds a new to-do task or edits an existing one.
class StudioTaskEditorPage extends StatefulWidget {
  const StudioTaskEditorPage({
    super.key,
    this.task,
    this.dueDate,
    this.scope = StudioTaskScope.tasks,
  });

  final StudioTask? task;

  /// §218: missions scope relabels task/event as
  /// mission/quest and links characters/Stories/Lore.
  final StudioTaskScope scope;

  bool get isMissions => scope == StudioTaskScope.missions;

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

  late StudioEventType? _eventType = widget.task?.eventType;

  late StudioQuestType? _questType = widget.task?.questType;

  bool get _isMissions => widget.isMissions;

  String get _kindLabel => _isMissions
      ? (_kind == StudioTaskKind.event ? 'quest' : 'mission')
      : (_kind == StudioTaskKind.event ? 'event' : 'task');

  late final TextEditingController _eventTypeCustomController =
      TextEditingController(text: widget.task?.eventTypeCustom ?? '');

  late bool _notify = widget.task?.notify ?? false;

  late String _notificationSoundPath = widget.task?.notificationSoundPath ?? '';

  late NoteImage? _cover = widget.task?.cover;

  late List<StudioTaskLink> _linkedItems = [...?widget.task?.linkedItems];

  late List<StudioTaskAttendee> _attendees = [...?widget.task?.attendees];

  /// §203 checkable activities (tasks only).
  late List<StudioTaskActivity> _activities = [...?widget.task?.activities];

  final TextEditingController _activityController = TextEditingController();

  bool get _canFinish => _activities.every((a) => a.done);

  /// §217: works, to resolve the linked request/project's
  /// phase for the auto-created activities.
  List<StudioWork> _works = [];

  int? get _linkedWorkId {
    if (_workId != null) return _workId;
    for (final StudioTaskLink link in _linkedItems) {
      if (link.kind == 'work') return int.tryParse(link.ref);
    }
    return null;
  }

  StudioWork? get _linkedWork {
    final int? id = _linkedWorkId;
    if (id == null) return null;
    for (final StudioWork work in _works) {
      if (work.id == id) return work;
    }
    return null;
  }

  /// §217: linked to a request/project, activities are its
  /// phases and their check-in is locked.
  bool get _phaseLocked =>
      !_isMissions && _kind == StudioTaskKind.task && _linkedWorkId != null;

  void _applyPhaseActivities() {
    final StudioWork? work = _linkedWork;
    if (work != null) {
      _activities = phaseActivitiesFor(work.status);
      _done = work.status == StudioWorkStatus.published;
    } else if (_linkedWorkId == null) {
      // Unlinked: phase activities become manual again.
      _activities = [
        for (final StudioTaskActivity a in _activities) a.copyWith(phase: ''),
      ];
    }
  }

  @override
  void initState() {
    super.initState();
    _worksFuture.then((works) {
      if (!mounted) return;
      setState(() {
        _works = works;
        _applyPhaseActivities();
      });
    });
  }

  /// Row id once saved (attaching a file to a new task saves
  /// it first, so the shared Attach File section has an owner).
  late int? _savedId = widget.task?.id;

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
    _eventTypeCustomController.dispose();
    _activityController.dispose();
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

  /// The form as a task (not saved yet). Built directly (not
  /// copyWith) so clearing the due date, reminder or cover
  /// really clears it — copyWith cannot set null.
  StudioTask _currentTask(String title) => StudioTask(
    id: _savedId,
    title: title,
    notes: _notesController.text.trim(),
    dueDate: _dueDate,
    reminderAt: _reminderAt,
    done: _done && _canFinish,
    workId: _isMissions ? null : _workId,
    kind: _kind,
    scope: widget.scope,
    notify: _notify,
    location: _locationController.text.trim(),
    eventType: _kind == StudioTaskKind.event && !_isMissions
        ? _eventType
        : null,
    rawTypeName: _kind == StudioTaskKind.event
        ? (_isMissions ? (_questType?.name ?? '') : (_eventType?.name ?? ''))
        : '',
    eventTypeCustom:
        _kind == StudioTaskKind.event &&
            (_isMissions
                ? _questType == StudioQuestType.other
                : _eventType == StudioEventType.other)
        ? _eventTypeCustomController.text.trim()
        : '',
    notificationSoundPath: _notificationSoundPath,
    cover: _cover,
    linkedItems: _linkedItems,
    attendees: _kind == StudioTaskKind.event && !_isMissions
        ? _attendees
        : const [],
    activities: _kind == StudioTaskKind.task ? _activities : const [],
    externalUid: widget.task?.externalUid ?? '',
    createdAt: widget.task?.createdAt,
    updatedAt: widget.task?.updatedAt,
  );

  /// Saves and returns the row id, or null on error.
  /// [pop] false keeps the editor open (attach-file first save).
  Future<int?> _save({bool pop = true}) async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give it a title.');
      return null;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final StudioTask task = _currentTask(title);
      final int id = task.id ?? await _repository.insertTask(task);
      if (task.id != null) await _repository.updateTask(task);
      _savedId = id;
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
                // §379: the task/event hover is the large image.
                contentImage: await notificationImageForTask(
                  saved,
                  repository: _repository,
                ),
                hideNsfw: settings.hideNsfwPublished.value,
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
      if (!mounted) return id;
      if (pop) {
        Navigator.of(context).pop(true);
      } else {
        setState(() => _saving = false);
      }
      return id;
    } on Object catch (e) {
      if (!mounted) return null;
      setState(() {
        _saving = false;
        _formError = 'Could not save the $_kindLabel: $e';
      });
      return null;
    }
  }

  /// §203: add one checkable activity to the task.
  void _addActivity() {
    final String title = _activityController.text.trim();
    if (title.isEmpty) return;
    setState(() {
      _activities = [..._activities, StudioTaskActivity(title: title)];
      _activityController.clear();
    });
  }

  /// Add to calendar (§187): shares this one task/event as an
  /// .ics file the calendar app can import. Needs a date.
  Future<void> _addToCalendar() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give it a title.');
      return;
    }
    if (_dueDate == null && _reminderAt == null) {
      setState(
        () => _formError =
            'Pick a due date or a reminder first, then add it '
            'to the calendar.',
      );
      return;
    }
    setState(() => _formError = null);
    await Share.exportText(
      context,
      exportIcs([_currentTask(title)]),
      'fluffyhoof-$_kindLabel.ics',
    );
  }

  IconData _linkIcon(String kind) => switch (kind) {
    'work' => Icons.work_outline,
    'character' => Icons.pets,
    'note' => Icons.note_outlined,
    'material' => Icons.inventory_2_outlined,
    'reference' => Icons.photo_library_outlined,
    'story' => Icons.menu_book_outlined,
    'lore' => Icons.auto_stories_outlined,
    'contact' => Icons.person_outline,
    'comic' => Icons.auto_stories_outlined,
    'folder' => Icons.folder_outlined,
    'template' => Icons.description_outlined,
    'manual' => Icons.palette_outlined,
    'post' => Icons.photo_outlined,
    'image' => Icons.image_outlined,
    'video' => Icons.videocam_outlined,
    'music' => Icons.music_note_outlined,
    'wiki' => Icons.menu_book_outlined,
    'file' => Icons.attach_file,
    'service' => Icons.subscriptions_outlined,
    'wishlist' => wishlistIconData,
    'shopList' => Icons.shopping_cart_outlined,
    'playlist' => Icons.queue_music,
    'resource' => Icons.inventory_2_outlined,
    'useful' => Icons.bookmark_add_outlined,
    'download' => Icons.download_outlined,
    'task' => Icons.task_alt,
    'mission' => Icons.explore_outlined,
    _ => Icons.link,
  };

  Future<void> _openLink(StudioTaskLink link) async {
    final int? id = int.tryParse(link.ref);
    Widget? page;
    switch (link.kind) {
      case 'work':
        if (id != null) page = WorkDetailPage(workId: id);
      case 'character':
        if (id != null) page = CharacterDetailPage(characterId: id);
      case 'contact':
        if (id != null) page = ContactDetailPage(contactId: id);
      case 'lore':
        if (id != null) page = LoreEntryDetailPage(entryId: id);
      case 'story':
        if (id != null) page = StoryDetailPage(storyId: id);
      case 'note':
        final StudioNote? note = id == null
            ? null
            : await _repository.getNote(id);
        if (note != null) page = NoteEditorPage(note: note);
      case 'reference':
        final StudioReference? reference = id == null
            ? null
            : await _repository.getReference(id);
        if (reference != null) {
          page = ReferenceViewerPage(reference: reference);
        }
      case 'material':
        final StudioMaterial? material = id == null
            ? null
            : await _repository.getMaterial(id);
        if (material != null) page = MaterialOffersPage(material: material);
      case 'comic':
        final String comicId = link.ref.split(':').skip(1).join(':');
        final CreatorComic? comic = (await CreatorComicsStore.all())
            .where((c) => c.id == comicId)
            .firstOrNull;
        if (comic != null) page = CreatorComicReaderPage(comic: comic);
      case 'folder':
        final String folderId = link.ref.split(':').skip(1).join(':');
        final SectionFolder? folder = await SectionFoldersStore.byId(folderId);
        if (folder != null) {
          page = SectionFoldersPage(
            section: folder.section,
            label: folder.title,
            parentId: folder.id,
          );
        }
      case 'template':
        if (id != null && await _repository.getTemplate(id) != null) {
          page = const CustomRequestsPage();
        }
      case 'manual':
        final ManualPublishedWork? manual = id == null
            ? null
            : await _repository.getManualPublished(id);
        if (manual != null) {
          page = CreatorManualDetailPage(
            entry: manual,
            repository: _repository,
          );
        }
      case 'service':
        page = const ServicesPage();
      case 'wishlist':
        page = const WishlistPage();
      case 'shopList':
        page = const ShopListsPage();
      case 'playlist':
        page = const PlaylistPage();
      case 'download':
        page = const DownloadsPage();
      case 'resource':
        final StudioResource? resource = (await Task6Repository(
          database: context.read<AppStorage>().sqlite,
        ).allResources()).where((r) => r.id == id).firstOrNull;
        if (resource != null) page = ResourceDetailPage(resource: resource);
      case 'useful':
        await openInlineLink(context, link.ref);
        return;
      case 'task':
      case 'mission':
        final StudioTask? linked = id == null
            ? null
            : await _repository.getTask(id);
        if (linked != null) {
          page = StudioTaskEditorPage(task: linked, scope: linked.scope);
        }
      case 'post':
      case 'wiki':
        await openInlineLink(context, link.ref);
        return;
      case 'image':
        if (link.ref.startsWith('file:')) {
          await openMediaViewer(
            context,
            file: File(link.ref.substring(5)),
            title: link.title,
          );
        } else {
          await openMediaViewer(context, imageUrl: link.ref, title: link.title);
        }
        return;
      case 'video':
        await openMediaViewer(context, videoUrl: link.ref, title: link.title);
        return;
      case 'music':
        await openMediaViewer(context, audioUrl: link.ref, title: link.title);
        return;
      case 'file':
        await launch(
          link.ref.startsWith('file:')
              ? Uri.file(link.ref.substring(5)).toString()
              : link.ref,
        );
        return;
      case 'link':
        await openInlineLink(context, link.ref);
        return;
    }
    if (!mounted) return;
    if (page == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('That linked element no longer exists.')),
        ),
      );
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page!));
  }

  /// Link an app element (§187): searchable picker over works,
  /// characters, notes/journals, materials, references,
  /// stories, wiki/lore and contacts, plus a pasted link.
  Future<void> _addLink() async {
    final db = context.read<AppStorage>().sqlite;
    final List<StudioTaskLink> options = [
      if (!_isMissions)
        for (final StudioWork w in await _repository.allWorks())
          if (w.id != null)
            StudioTaskLink(kind: 'work', ref: '${w.id}', title: w.title),
      for (final StudioCharacter c in await CharacterRepository(
        database: db,
      ).all())
        if (c.id != null)
          StudioTaskLink(kind: 'character', ref: '${c.id}', title: c.name),
      for (final StudioNote n in await _repository.allNotes())
        if (n.id != null)
          StudioTaskLink(kind: 'note', ref: '${n.id}', title: n.title),
      for (final StudioMaterial m in await _repository.allMaterials())
        if (m.id != null)
          StudioTaskLink(kind: 'material', ref: '${m.id}', title: m.name),
      for (final StudioReference r in await _repository.allReferences())
        if (r.id != null)
          StudioTaskLink(kind: 'reference', ref: '${r.id}', title: r.title),
      for (final CharacterStory st in await CharacterRepository(
        database: db,
      ).allStories())
        if (st.id != null)
          StudioTaskLink(kind: 'story', ref: '${st.id}', title: st.title),
      for (final LoreEntry e in await _repository.allLoreEntries())
        if (e.id != null)
          StudioTaskLink(kind: 'lore', ref: '${e.id}', title: e.title),
      for (final Contact c in await ContactRepository(database: db).all())
        if (c.id != null)
          StudioTaskLink(kind: 'contact', ref: '${c.id}', title: c.name),
      // §219: everything Journals can link, plus the rest of
      // the app's content.
      for (final CreatorComic c in await CreatorComicsStore.all())
        StudioTaskLink(
          kind: 'comic',
          ref: '${c.scope}:${c.id}',
          title: '${c.title} (${c.scope == 'fiction' ? 'Fiction' : 'Creator'})',
        ),
      for (final SectionFolder f in await SectionFoldersStore.all())
        StudioTaskLink(
          kind: 'folder',
          ref: '${f.section}:${f.id}',
          title: '${f.title} (${f.section})',
        ),
      for (final StudioTemplate t in await _repository.allTemplates())
        if (t.id != null)
          StudioTaskLink(kind: 'template', ref: '${t.id}', title: t.name),
      for (final ManualPublishedWork m
          in await _repository.allManualPublished())
        if (m.id != null)
          StudioTaskLink(kind: 'manual', ref: '${m.id}', title: m.title),
      for (final CustomWiki w in await _repository.allCustomWikis())
        StudioTaskLink(kind: 'wiki', ref: w.articleUrl, title: w.name),
      for (final StudioService sv in await _repository.allServices(
        ServiceScope.service,
      ))
        if (sv.id != null)
          StudioTaskLink(kind: 'service', ref: '${sv.id}', title: sv.name),
      for (final StudioService sv in await _repository.allServices(
        ServiceScope.wishlist,
      ))
        if (sv.id != null)
          StudioTaskLink(kind: 'wishlist', ref: '${sv.id}', title: sv.name),
      for (final ShopList l in await _repository.allShopLists())
        if (l.id != null)
          StudioTaskLink(kind: 'shopList', ref: '${l.id}', title: l.name),
      for (final PlaylistFolder f in await PlaylistRepository(
        database: db,
      ).allFolders())
        if (f.id != null)
          StudioTaskLink(kind: 'playlist', ref: '${f.id}', title: f.name),
      for (final StudioResource r in await Task6Repository(
        database: db,
      ).allResources())
        if (r.id != null)
          StudioTaskLink(kind: 'resource', ref: '${r.id}', title: r.title),
      for (final UsefulPage u in await UsefulPagesRepository(
        database: db,
      ).all())
        StudioTaskLink(kind: 'useful', ref: u.url, title: u.title),
      for (final StudioDownload d in await _repository.allDownloads())
        if (d.id != null)
          StudioTaskLink(kind: 'download', ref: '${d.id}', title: d.title),
      for (final StudioTask t in await _repository.allTasks())
        if (t.id != null && t.id != _savedId)
          StudioTaskLink(kind: 'task', ref: '${t.id}', title: t.title),
      for (final StudioTask t in await _repository.allTasks(
        scope: StudioTaskScope.missions,
      ))
        if (t.id != null && t.id != _savedId)
          StudioTaskLink(kind: 'mission', ref: '${t.id}', title: t.title),
    ];
    if (_isMissions) {
      options.removeWhere(
        (o) => !const {
          'character',
          'story',
          'lore',
          'comic',
          'folder',
          'wiki',
          'mission',
        }.contains(o.kind),
      );
    }
    if (!mounted) return;
    final StudioTaskLink? picked = await showDialog<StudioTaskLink>(
      context: context,
      builder: (context) =>
          _TaskLinkPickerDialog(options: options, iconFor: _linkIcon),
    );
    if (picked == null || !mounted) return;
    if (!_linkedItems.contains(picked)) {
      setState(() {
        _linkedItems = [..._linkedItems, picked];
        _applyPhaseActivities();
      });
    }
  }

  /// Attendees (§188): pick an existing contact or create a
  /// new one (the shared contact editor), then file it here.
  Future<void> _addAttendee() async {
    final ContactRepository contacts = ContactRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<Contact> all = await contacts.all();
    if (!mounted) return;
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (context) => _AttendeePickerDialog(
        contacts: all
            .where(
              (c) =>
                  c.id != null && !_attendees.any((a) => a.contactId == c.id),
            )
            .toList(),
      ),
    );
    if (!mounted || picked == null) return;
    Contact? contact = picked is Contact ? picked : null;
    if (picked == 'new') {
      final Set<int> before = {
        for (final Contact c in all)
          if (c.id != null) c.id!,
      };
      final bool? saved = await showContactEditDialog(context, contacts);
      if (!mounted || saved != true) return;
      final List<Contact> after = await contacts.all();
      contact = after
          .where((c) => c.id != null && !before.contains(c.id))
          .lastOrNull;
      if (contact == null) return;
    }
    final Contact chosen = contact!;
    if (chosen.id == null) return;
    setState(
      () => _attendees = [
        ..._attendees,
        StudioTaskAttendee(contactId: chosen.id!, name: chosen.name),
      ],
    );
  }

  /// Notify me (§188): the switch opts this item into a
  /// system notification; turning it on asks the OS for
  /// permission right there (explicit opt-in).
  Future<void> _setNotify(bool value) async {
    setState(() => _notify = value);
    if (!value) return;
    try {
      final plugin = await NotificationHandler.of(context).notifications;
      await TaskNotificationService(plugin).requestPermission();
    } on Object {
      // No notification surface (desktop/test): the flag
      // still saves; delivery stays honest in Settings.
    }
  }

  Future<void> _confirmDelete() async {
    final int? taskId = _savedId;
    if (taskId == null) return;
    final StudioTask task = _currentTask(_titleController.text.trim());
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${task.title}?'),
        content: Text('This deletes the $_kindLabel. This cannot be undone.'),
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
      if (mounted) {
        final plugin = await NotificationHandler.of(context).notifications;
        await TaskNotificationService(plugin).cancelTask(taskId);
      }
      await _repository.deleteTask(taskId);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = _savedId == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            _isMissions
                ? (isNew ? 'New mission / quest' : 'Edit mission / quest')
                : (isNew ? 'New task / event' : 'Edit task / event'),
          ),
          actions: [
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: _isMissions ? 'Delete mission / quest' : 'Delete task',
                onPressed: _saving ? null : _confirmDelete,
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: _isMissions ? 'Save mission / quest' : 'Save task',
              onPressed: _saving ? null : () => _save(),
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
            CoverImageField(
              cover: _cover,
              label: context.tr('Hover image'),
              enabled: !_saving,
              onChanged: (cover) => setState(() => _cover = cover),
            ),
            const SizedBox(height: 16),
            SegmentedButton<StudioTaskKind>(
              segments: [
                ButtonSegment(
                  value: StudioTaskKind.task,
                  label: Text(_isMissions ? 'Mission' : 'Task'),
                  icon: Icon(
                    _isMissions ? Icons.flag_outlined : Icons.task_alt,
                  ),
                ),
                ButtonSegment(
                  value: StudioTaskKind.event,
                  label: Text(_isMissions ? 'Quest' : 'Event'),
                  icon: Icon(
                    _isMissions ? Icons.explore_outlined : Icons.event,
                  ),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: _saving
                  ? null
                  : (s) => setState(() => _kind = s.single),
            ),
            if (_kind == StudioTaskKind.event) ...[
              const SizedBox(height: 16),
              if (_isMissions)
                DropdownButtonFormField<StudioQuestType?>(
                  initialValue: _questType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Quest type',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem<StudioQuestType?>(
                      child: Text(context.tr('No type')),
                    ),
                    for (final StudioQuestType type in StudioQuestType.values)
                      DropdownMenuItem<StudioQuestType?>(
                        value: type,
                        child: Row(
                          children: [
                            Icon(_questTypeIcon(type), size: 20),
                            const SizedBox(width: 12),
                            Text(type.label),
                          ],
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (StudioQuestType? value) =>
                            setState(() => _questType = value),
                )
              else
                DropdownButtonFormField<StudioEventType?>(
                  initialValue: _eventType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Event type',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem<StudioEventType?>(
                      child: Text(context.tr('No type')),
                    ),
                    for (final StudioEventType type in StudioEventType.values)
                      DropdownMenuItem<StudioEventType?>(
                        value: type,
                        child: Row(
                          children: [
                            Icon(_eventTypeIcon(type), size: 20),
                            const SizedBox(width: 12),
                            Text(type.label),
                          ],
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (StudioEventType? value) =>
                            setState(() => _eventType = value),
                ),
              if ((_isMissions && _questType == StudioQuestType.other) ||
                  (!_isMissions && _eventType == StudioEventType.other)) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _eventTypeCustomController,
                  decoration: InputDecoration(
                    labelText: _isMissions
                        ? 'Custom quest type'
                        : 'Custom event type',
                    border: const OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _locationController,
                decoration: InputDecoration(
                  labelText: _isMissions
                      ? 'Place (optional)'
                      : 'Location (optional)',
                  border: const OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              if (!_isMissions) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('Attendees'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addAttendee,
                      icon: const Icon(Icons.person_add_outlined),
                      label: Text(context.tr('Add attendee')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_attendees.isEmpty)
                  Text(
                    context.tr(
                      'No attendees yet — add a contact you already have, or create a new one.',
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final StudioTaskAttendee attendee in _attendees)
                        InputChip(
                          avatar: const Icon(Icons.person_outline, size: 18),
                          label: Text(attendee.name),
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ContactDetailPage(
                                contactId: attendee.contactId,
                              ),
                            ),
                          ),
                          onDeleted: _saving
                              ? null
                              : () => setState(
                                  () => _attendees = _attendees
                                      .where((a) => a != attendee)
                                      .toList(),
                                ),
                        ),
                    ],
                  ),
              ],
            ],
            if (_kind == StudioTaskKind.task) ...[
              const SizedBox(height: 16),
              Text(
                context.tr('Activities'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              Text(
                _phaseLocked
                    ? 'Created from the phases of the linked '
                          'request/project. The check-in follows '
                          'its status and cannot be changed here; '
                          'the task is finished only when it is '
                          'Published.'
                    : _activities.isEmpty
                    ? 'Add activities with a check-in box; the '
                          '${_isMissions ? "mission" : "task"} cannot '
                          'be marked finished until every activity '
                          'is checked.'
                    : 'Activities ${_activities.where((a) => a.done).length}'
                          '/${_activities.length} checked'
                          '${_canFinish ? "" : " — check them all "
                                    "to finish the ${_isMissions ? "mission" : "task"}"}',
              ),
              for (int i = 0; i < _activities.length; i++)
                CheckboxListTile(
                  value: _activities[i].done,
                  title: Text(
                    _activities[i].title,
                    style: _activities[i].done
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          )
                        : null,
                  ),
                  secondary: _phaseLocked
                      ? const Icon(Icons.lock_outline)
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          tooltip: context.tr('Remove activity'),
                          onPressed: _saving
                              ? null
                              : () => setState(
                                  () => _activities = [
                                    for (int j = 0; j < _activities.length; j++)
                                      if (j != i) _activities[j],
                                  ],
                                ),
                        ),
                  onChanged: _saving || _phaseLocked
                      ? null
                      : (bool? value) => setState(
                          () => _activities = [
                            for (int j = 0; j < _activities.length; j++)
                              j == i
                                  ? _activities[j].copyWith(
                                      done: value ?? false,
                                    )
                                  : _activities[j],
                          ],
                        ),
                ),
              if (!_phaseLocked)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _activityController,
                        decoration: const InputDecoration(
                          labelText: 'New activity',
                          border: OutlineInputBorder(),
                        ),
                        enabled: !_saving,
                        onSubmitted: (_) => _addActivity(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addActivity,
                      icon: const Icon(Icons.add_task_outlined),
                      label: Text(context.tr('Add activity')),
                    ),
                  ],
                ),
            ],
            SwitchListTile(
              title: Text(context.tr('Notify me')),
              subtitle: Text(
                context.tr(
                  'System notification at the reminder (or due date). Also needs notifications on in Settings.',
                ),
              ),
              secondary: const Icon(Icons.notifications),
              value: _notify,
              onChanged: _saving ? null : _setNotify,
            ),
            ListTile(
              leading: const Icon(Icons.music_note),
              title: Text(context.tr('Custom notification audio')),
              subtitle: Text(
                _notificationSoundPath.isEmpty
                    ? 'Uses the notification sound from Settings'
                    : _notificationSoundPath.split('/').last,
              ),
              trailing: _notificationSoundPath.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: context.tr('Use Settings sound'),
                      onPressed: _saving
                          ? null
                          : () => setState(() => _notificationSoundPath = ''),
                    ),
              onTap: _saving
                  ? null
                  : () async {
                      final result = await FilePicker.platform.pickFiles(
                        type: FileType.audio,
                      );
                      final picked = result?.files.single.path;
                      if (picked != null && mounted) {
                        setState(() => _notificationSoundPath = picked);
                      }
                    },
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
            ListTile(
              leading: const Icon(Icons.alarm),
              title: Text(
                _reminderAt == null
                    ? 'No reminder'
                    : 'Remind ${DateFormatting.named(_reminderAt!)}',
              ),
              subtitle: Text(
                context.tr(
                  'Shown in Reminds; with Notify me it also sends a notification.',
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_reminderAt != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: context.tr('Clear reminder'),
                      onPressed: _saving
                          ? null
                          : () => setState(() => _reminderAt = null),
                    ),
                  FilledButton.tonal(
                    onPressed: _saving ? null : _pickReminder,
                    child: Text(context.tr('Pick time')),
                  ),
                ],
              ),
            ),
            if (!_isMissions) ...[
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
                      DropdownMenuItem<int?>(
                        child: Text(context.tr('No work')),
                      ),
                      for (final StudioWork work in works)
                        DropdownMenuItem<int?>(
                          value: work.id,
                          child: Text('${work.kind.label}: ${work.title}'),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (int? value) => setState(() {
                            _workId = value;
                            _applyPhaseActivities();
                          }),
                  );
                },
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('Linked elements'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : _addLink,
                  icon: const Icon(Icons.add_link),
                  label: Text(context.tr('Link element')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_linkedItems.isEmpty)
              Text(
                context.tr(
                  'No elements linked yet — link a work, character, note, material, reference, story, wiki, contact or a link.',
                ),
              )
            else
              for (final StudioTaskLink link in _linkedItems)
                Card(
                  child: ListTile(
                    leading: Icon(_linkIcon(link.kind)),
                    title: Text(
                      link.title.isEmpty ? link.ref : link.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(link.label),
                    onTap: () => _openLink(link),
                    trailing: IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: context.tr('Unlink'),
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _linkedItems = _linkedItems
                                  .where((l) => l != link)
                                  .toList(),
                            ),
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            if (_savedId != null)
              AttachmentSection(
                ownerKind: AttachmentOwner.task,
                ownerId: '$_savedId',
              )
            else ...[
              Text(
                context.tr('Attached files'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _saving ? null : () => _save(pop: false),
                icon: const Icon(Icons.attach_file),
                label: Text(context.tr('Save & attach file')),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _saving ? null : _addToCalendar,
              icon: const Icon(Icons.event_available),
              label: Text(context.tr('Add to calendar (.ics)')),
            ),
            if (!isNew) ...[
              const SizedBox(height: 16),
              CheckboxListTile(
                title: Text(context.tr('Finished')),
                subtitle: _phaseLocked
                    ? Text(
                        context.tr(
                          'Finished only when the linked request/project is Published',
                        ),
                      )
                    : _canFinish
                    ? null
                    : Text(
                        context.tr(
                          'Check every activity first — the task cannot be finished yet',
                        ),
                      ),
                value: _done && _canFinish,
                onChanged: _saving || _phaseLocked || !_canFinish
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
              onPressed: _saving ? null : () => _save(),
              icon: const Icon(Icons.check),
              label: Text(
                _saving
                    ? 'Saving…'
                    : _isMissions
                    ? 'Save mission / quest'
                    : 'Save task',
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// Icon per event type (§185), editor dropdown only.
IconData _eventTypeIcon(StudioEventType type) => switch (type) {
  StudioEventType.meet => Icons.groups_outlined,
  StudioEventType.expo => Icons.storefront_outlined,
  StudioEventType.convention => Icons.celebration_outlined,
  StudioEventType.bazaar => Icons.shopping_bag_outlined,
  StudioEventType.appointment => Icons.schedule_outlined,
  StudioEventType.workshop => Icons.handyman_outlined,
  StudioEventType.classCourse => Icons.school_outlined,
  StudioEventType.stream => Icons.live_tv_outlined,
  StudioEventType.concert => Icons.music_note_outlined,
  StudioEventType.photoshoot => Icons.photo_camera_outlined,
  StudioEventType.travel => Icons.flight_outlined,
  StudioEventType.other => Icons.more_horiz,
};

/// Icon per quest type (§218), editor dropdown only.
IconData _questTypeIcon(StudioQuestType type) => switch (type) {
  StudioQuestType.adventure => Icons.explore_outlined,
  StudioQuestType.exploration => Icons.map_outlined,
  StudioQuestType.rescue => Icons.health_and_safety_outlined,
  StudioQuestType.escort => Icons.shield_outlined,
  StudioQuestType.delivery => Icons.inventory_2_outlined,
  StudioQuestType.investigation => Icons.search_outlined,
  StudioQuestType.battle => Icons.sports_martial_arts_outlined,
  StudioQuestType.social => Icons.groups_outlined,
  StudioQuestType.other => Icons.more_horiz,
};

/// Attendee picker (§188): existing contacts, searchable,
/// plus creating a new contact. Pops a [Contact] or 'new'.
class _AttendeePickerDialog extends StatefulWidget {
  const _AttendeePickerDialog({required this.contacts});

  final List<Contact> contacts;

  @override
  State<_AttendeePickerDialog> createState() => _AttendeePickerDialogState();
}

class _AttendeePickerDialogState extends State<_AttendeePickerDialog> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String query = _searchController.text.trim().toLowerCase();
    final List<Contact> shown = widget.contacts
        .where((c) => query.isEmpty || c.name.toLowerCase().contains(query))
        .toList();
    return AlertDialog(
      title: Text(context.tr('Add attendee')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                labelText: 'Search contacts',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        context.tr(
                          'No contacts match. Create a new one below.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final Contact contact = shown[index];
                        return ListTile(
                          leading: ContactAvatar(contact: contact),
                          title: Text(contact.name),
                          subtitle: Text(contact.category.label),
                          onTap: () =>
                              Navigator.of(context).pop<Object>(contact),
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
        FilledButton.tonalIcon(
          onPressed: () => Navigator.of(context).pop<Object>('new'),
          icon: const Icon(Icons.person_add_outlined),
          label: Text(context.tr('Create new contact')),
        ),
      ],
    );
  }
}

/// §305/§306: pick upcoming calendar events to import
/// into Tasks / Events (search by name/place, multi
/// select). Source attribution stays visible; nothing
/// imports until Import is tapped.
class _ExternalEventsImportDialog extends StatefulWidget {
  const _ExternalEventsImportDialog({
    required this.sourceLabel,
    required this.noun,
    required this.events,
  });
  final String sourceLabel;
  final String noun;
  final List<ImportableEvent> events;
  @override
  State<_ExternalEventsImportDialog> createState() =>
      _ExternalEventsImportDialogState();
}

class _ExternalEventsImportDialogState
    extends State<_ExternalEventsImportDialog> {
  String _query = '';
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim().toLowerCase();
    final List<ImportableEvent> shown = [
      for (final ImportableEvent event in widget.events)
        if (query.isEmpty ||
            '${event.name} ${event.location}'.toLowerCase().contains(query))
          event,
    ];
    String day(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    return AlertDialog(
      title: Text('Import from ${widget.sourceLabel}'),
      content: SizedBox(
        width: 520,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Upcoming ${widget.noun}s from ${widget.sourceLabel}. '
              'Pick the ones to add to Tasks / Events.',
            ),
            const SizedBox(height: 8),
            TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: context.tr('Search name or place'),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text('No ${widget.noun}s match.'))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final ImportableEvent event = shown[index];
                        return CheckboxListTile(
                          value: _selected.contains(event.externalUid),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(event.externalUid);
                            } else {
                              _selected.remove(event.externalUid);
                            }
                          }),
                          title: Text(event.name),
                          subtitle: Text(
                            '${day(event.start)}'
                            '${event.end != null && day(event.end!) != day(event.start) ? ' to ${day(event.end!)}' : ''}'
                            '${event.location.isEmpty ? '' : '\n${event.location}'}',
                          ),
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
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop([
                  for (final ImportableEvent event in widget.events)
                    if (_selected.contains(event.externalUid)) event,
                ]),
          child: Text('Import ${_selected.length}'),
        ),
      ],
    );
  }
}
