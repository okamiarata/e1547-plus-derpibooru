import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The Tasks page in characters mode: two tabs with two jobs.
///
/// - **Creation**: tasks about making characters (a reference
///   sheet, a backstory, a design decision) — each optionally
///   linked to one character, or general creation work.
/// - **Campaigns**: one bitácora ("mission log") per campaign —
///   each campaign holds its own pending-missions list, and
///   missions check off as done.
///
/// The creation tasks and the campaigns live in their own
/// tables (`character_creation_tasks_table`,
/// `character_campaigns_table`, `character_missions_table` —
/// schema v21), not in `studio_tasks_table`: the creator Tasks
/// page lists every studio task, so character tasks kept there
/// would leak into creator mode. Checking a task or a mission
/// off only flips its done flag, like the studio tasks.
class CharacterTasksPage extends StatelessWidget {
  const CharacterTasksPage({super.key});

  @override
  Widget build(BuildContext context) {
    // Not const: the body builder below is a closure, so this
    // subtree cannot be a constant expression.
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TransparentAppBar(
          child: DefaultAppBar(title: Text(context.tr('Tasks'))),
        ),
        // Sections keep the menu button: the drawer lives on this
        // page.
        drawer: routerDrawerFor(context),
        body: LimitedWidthLayout.builder(
          builder: (context) => const Column(
            children: [
              // The tabs live in the body, not the app bar:
              // DefaultAppBar has no bottom slot.
              TabBar(
                tabs: [
                  Tab(text: 'Creation'),
                  Tab(text: 'Campaigns'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [_CreationTasksTab(), _CampaignsTab()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CreationTasksTab extends StatefulWidget {
  const _CreationTasksTab();

  @override
  State<_CreationTasksTab> createState() => _CreationTasksTabState();
}

class _CreationTasksTabState extends State<_CreationTasksTab> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<CharacterCreationTask>> _tasksFuture = _repository
      .allCreationTasks();

  late Future<List<StudioCharacter>> _charactersFuture = _repository.all();

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _tasksFuture = _repository.allCreationTasks();
      _charactersFuture = _repository.all();
    });
  }

  Future<void> _editTask([CharacterCreationTask? task]) async {
    final List<StudioCharacter> characters = await _charactersFuture;
    if (!mounted) return;
    final TextEditingController titleController = TextEditingController(
      text: task?.title ?? '',
    );
    final TextEditingController notesController = TextEditingController(
      text: task?.notes ?? '',
    );
    int? characterId = task?.characterId;
    DateTime? dueDate = task?.dueDate;
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(task == null ? 'Add a task' : 'Edit task'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title *',
                    border: OutlineInputBorder(),
                  ),
                  autofocus: task == null,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int?>(
                  initialValue: characterId,
                  decoration: const InputDecoration(
                    labelText: 'Character (optional)',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem<int?>(child: Text(context.tr('No character'))),
                    for (final StudioCharacter character in characters)
                      DropdownMenuItem<int?>(
                        value: character.id,
                        child: Row(
                          children: [
                            CharacterAvatar(
                              character: character,
                              repository: _repository,
                              radius: 12,
                            ),
                            const SizedBox(width: 8),
                            Flexible(child: Text(character.name)),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => characterId = value),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        dueDate == null
                            ? 'No due date'
                            : 'Due ${dueDate!.day}/${dueDate!.month}/${dueDate!.year}',
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final DateTime? picked = await showDatePicker(
                          context: context,
                          initialDate: dueDate ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setDialogState(() => dueDate = picked);
                        }
                      },
                      child: Text(context.tr('Set date')),
                    ),
                    if (dueDate != null)
                      TextButton(
                        onPressed: () => setDialogState(() => dueDate = null),
                        child: Text(context.tr('Clear')),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final String title = titleController.text.trim();
    if (title.isEmpty) return;
    final CharacterCreationTask stored = CharacterCreationTask(
      id: task?.id,
      characterId: characterId,
      title: title,
      notes: notesController.text.trim(),
      dueDate: dueDate,
      done: task?.done ?? false,
    );
    if (task?.id == null) {
      await _repository.insertCreationTask(stored);
    } else {
      await _repository.updateCreationTask(stored);
    }
  }

  Future<void> _confirmDelete(CharacterCreationTask task) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${task.title}"?'),
        content: Text(context.tr('This cannot be undone.')),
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
      await _repository.deleteCreationTask(task.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CharacterCreationTask>>(
      future: _tasksFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: HexagonalLoadingIndicator());
        }
        if (snapshot.hasError) {
          return IconMessage(
            icon: Icon(Icons.warning_amber),
            title: Text(context.tr('Failed to load tasks')),
          );
        }
        final List<CharacterCreationTask> tasks = snapshot.data ?? [];
        return FutureBuilder<List<StudioCharacter>>(
          future: _charactersFuture,
          builder: (context, charactersSnapshot) {
            final Map<int, String> names = {
              for (final StudioCharacter character
                  in charactersSnapshot.data ?? [])
                if (character.id != null) character.id!: character.name,
            };
            return Column(
              children: [
                Padding(
                  padding: LimitedWidthLayout.of(
                    context,
                  ).padding.add(defaultActionListPadding),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(context.tr('Things to do while making your characters.'),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _editTask(),
                        icon: const Icon(Icons.add),
                        label: Text(context.tr('Add task')),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: tasks.isEmpty
                      ? IconMessage(
                          icon: Icon(Icons.check_circle_outline),
                          title: Text(context.tr('No creation tasks')),
                        )
                      : ListView.builder(
                          padding: LimitedWidthLayout.of(
                            context,
                          ).padding.add(defaultActionListPadding),
                          itemCount: tasks.length,
                          itemBuilder: (context, index) {
                            final CharacterCreationTask task = tasks[index];
                            final int? characterId = task.characterId;
                            final String? characterName = characterId == null
                                ? null
                                : names[characterId];
                            return Card(
                              child: ListTile(
                                leading: Checkbox(
                                  value: task.done,
                                  onChanged: (value) =>
                                      _repository.setCreationTaskDone(
                                        task,
                                        value ?? false,
                                      ),
                                ),
                                title: Text(
                                  task.title,
                                  style: task.done
                                      ? const TextStyle(
                                          decoration:
                                              TextDecoration.lineThrough,
                                        )
                                      : null,
                                ),
                                subtitle: Text(
                                  [
                                    if (characterName != null) characterName,
                                    if (task.notes.isNotEmpty) task.notes,
                                    if (task.dueDate != null)
                                      'Due ${task.dueDate!.day}/${task.dueDate!.month}/${task.dueDate!.year}',
                                  ].join(' • '),
                                ),
                                trailing: PopupMenuButton<String>(
                                  tooltip: context.tr('Task actions'),
                                  onSelected: (action) {
                                    switch (action) {
                                      case 'edit':
                                        _editTask(task);
                                      case 'delete':
                                        _confirmDelete(task);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    PopupMenuItem(
                                      value: 'edit',
                                      child: Text(context.tr('Edit')),
                                    ),
                                    PopupMenuItem(
                                      value: 'delete',
                                      child: Text(context.tr('Delete')),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _CampaignsTab extends StatefulWidget {
  const _CampaignsTab();

  @override
  State<_CampaignsTab> createState() => _CampaignsTabState();
}

class _CampaignsTabState extends State<_CampaignsTab> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<CharacterCampaign>> _campaignsFuture = _repository
      .allCampaigns();

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _campaignsFuture = _repository.allCampaigns();
    });
  }

  Future<void> _editCampaign([CharacterCampaign? campaign]) async {
    final TextEditingController nameController = TextEditingController(
      text: campaign?.name ?? '',
    );
    final TextEditingController systemController = TextEditingController(
      text: campaign?.system ?? '',
    );
    final TextEditingController notesController = TextEditingController(
      text: campaign?.notes ?? '',
    );
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(campaign == null ? 'Add a campaign' : 'Edit campaign'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: InputDecoration(
                    labelText: 'Name *',
                    hintText: context.tr('The Starfall campaign'),
                    border: OutlineInputBorder(),
                  ),
                  autofocus: campaign == null,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: systemController,
                  decoration: const InputDecoration(
                    labelText: 'System',
                    hintText: 'D&D 5e, Pathfinder 2e…',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final String system in kRoleplaySystems)
                      ActionChip(
                        label: Text(system),
                        onPressed: () => setDialogState(
                          () => systemController.text = system,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final String name = nameController.text.trim();
    if (name.isEmpty) return;
    final CharacterCampaign stored = CharacterCampaign(
      id: campaign?.id,
      name: name,
      system: systemController.text.trim(),
      notes: notesController.text.trim(),
    );
    if (campaign?.id == null) {
      await _repository.insertCampaign(stored);
    } else {
      await _repository.updateCampaign(stored);
    }
  }

  Future<void> _confirmDeleteCampaign(CharacterCampaign campaign) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${campaign.name}"?'),
        content: Text(context.tr('This deletes the campaign and its missions. This cannot be undone.'),
        ),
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
      await _repository.deleteCampaign(campaign.id!);
    }
  }

  Future<void> _editMission(
    CharacterCampaign campaign, [
    CharacterMission? mission,
  ]) async {
    final TextEditingController titleController = TextEditingController(
      text: mission?.title ?? '',
    );
    final TextEditingController notesController = TextEditingController(
      text: mission?.notes ?? '',
    );
    final bool? saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(mission == null ? 'Add a mission' : 'Edit mission'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title *',
                  border: OutlineInputBorder(),
                ),
                autofocus: mission == null,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: notesController,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    );
    if (saved != true) return;
    final String title = titleController.text.trim();
    if (title.isEmpty) return;
    final CharacterMission stored = CharacterMission(
      id: mission?.id,
      campaignId: campaign.id!,
      title: title,
      notes: notesController.text.trim(),
      done: mission?.done ?? false,
      position: mission?.position ?? 0,
    );
    if (mission?.id == null) {
      await _repository.insertMission(stored);
    } else {
      await _repository.updateMission(stored);
    }
  }

  Future<void> _confirmDeleteMission(CharacterMission mission) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${mission.title}"?'),
        content: Text(context.tr('This cannot be undone.')),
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
      await _repository.deleteMission(mission.id!);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CharacterCampaign>>(
      future: _campaignsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: HexagonalLoadingIndicator());
        }
        if (snapshot.hasError) {
          return IconMessage(
            icon: Icon(Icons.warning_amber),
            title: Text(context.tr('Failed to load campaigns')),
          );
        }
        final List<CharacterCampaign> campaigns = snapshot.data ?? [];
        return Column(
          children: [
            Padding(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: Row(
                children: [
                  Expanded(
                    child: Text(context.tr('A mission log ("bitácora") per campaign — check missions off as they are done.'),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _editCampaign(),
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('New campaign')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: campaigns.isEmpty
                  ? IconMessage(
                      icon: Icon(Icons.map),
                      title: Text(context.tr('No campaigns yet')),
                    )
                  : ListView.builder(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      itemCount: campaigns.length,
                      itemBuilder: (context, index) =>
                          _campaignTile(campaigns[index]),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _campaignTile(CharacterCampaign campaign) {
    return Card(
      child: FutureBuilder<List<CharacterMission>>(
        future: _repository.missionsForCampaign(campaign.id!),
        builder: (context, snapshot) {
          final List<CharacterMission> missions = snapshot.data ?? [];
          final int done = missions.where((m) => m.done).length;
          return ExpansionTile(
            title: Text(campaign.name),
            subtitle: Text(
              [
                if (campaign.system.isNotEmpty) campaign.system,
                if (missions.isEmpty)
                  'No missions yet'
                else
                  '$done of ${missions.length} missions done',
              ].join(' • '),
            ),
            children: [
              if (campaign.notes.isNotEmpty)
                ListTile(title: Text(campaign.notes)),
              for (final CharacterMission mission in missions)
                ListTile(
                  leading: Checkbox(
                    value: mission.done,
                    onChanged: (value) =>
                        _repository.setMissionDone(mission, value ?? false),
                  ),
                  title: Text(
                    mission.title,
                    style: mission.done
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          )
                        : null,
                  ),
                  subtitle: mission.notes.isNotEmpty
                      ? Text(mission.notes)
                      : null,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_upward),
                        tooltip: context.tr('Move up'),
                        onPressed: missions.indexOf(mission) == 0
                            ? null
                            : () => _repository.moveMission(mission, up: true),
                      ),
                      IconButton(
                        icon: Icon(Icons.arrow_downward),
                        tooltip: context.tr('Move down'),
                        onPressed:
                            missions.indexOf(mission) == missions.length - 1
                            ? null
                            : () => _repository.moveMission(mission, up: false),
                      ),
                      PopupMenuButton<String>(
                        tooltip: context.tr('Mission actions'),
                        onSelected: (action) {
                          switch (action) {
                            case 'edit':
                              _editMission(campaign, mission);
                            case 'delete':
                              _confirmDeleteMission(mission);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(value: 'edit', child: Text(context.tr('Edit'))),
                          PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
                        ],
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                // A Wrap, not a Row: on a narrow screen the edit
                // and delete buttons flow to a second line instead
                // of overflowing.
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () => _editMission(campaign),
                      icon: const Icon(Icons.add),
                      label: Text(context.tr('Add mission')),
                    ),
                    TextButton.icon(
                      onPressed: () => _editCampaign(campaign),
                      icon: const Icon(Icons.edit),
                      label: Text(context.tr('Edit campaign')),
                    ),
                    TextButton.icon(
                      onPressed: () => _confirmDeleteCampaign(campaign),
                      icon: const Icon(Icons.delete),
                      label: Text(context.tr('Delete')),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
