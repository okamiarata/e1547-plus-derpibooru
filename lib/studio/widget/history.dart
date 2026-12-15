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
                itemBuilder: (context, index) =>
                    StudioActivityTile(entry: activity[index]),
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

/// Human label of the section an activity entry belongs to
/// (§225/§226: the Timeline must say not only what was done,
/// but in what — «Updated Journal: …», not just «Updated …»).
String studioActivitySectionLabel(StudioActivity entry) =>
    switch (entry.section) {
      'request' => 'Request',
      'project' => 'Project',
      'reference' => 'Reference',
      'note' => 'Journal / Note',
      'task' => 'Task',
      'material' => 'Material',
      'material-category' => 'Material category',
      'template' => 'Template',
      'custom-type' => 'Custom type',
      'published' || 'manual' => 'Published work',
      'draft' => 'Upload draft',
      'quote' => 'Quote',
      'depicted-character' => 'Depicted character',
      'character' => 'Character',
      'story' => 'Story / Fanfic',
      'artist-request' => 'Artist request',
      'contact' => 'Contact',
      'lore' => 'Lore / Wiki',
      'work-link' => 'Work link',
      _ => entry.section,
    };

/// The exact item an activity entry cites, resolved by section
/// + target title (the log stores the title, not the id):
/// its section label, hover/cover image and the page that
/// opens it. Null when the item no longer exists (deleted, or
/// renamed since) — the tile then falls back to the section.
class _ActivityTarget {
  const _ActivityTarget({this.label, this.cover, this.page});

  final String? label;
  final Widget? cover;
  final Widget? page;
}

Future<_ActivityTarget?> _resolveActivityTarget(
  BuildContext context,
  StudioActivity entry,
) async {
  if (entry.action == 'deleted') return null;
  final database = context.read<AppStorage>().sqlite;
  final StudioRepository repo = StudioRepository(database: database);
  final String target = entry.target.trim().toLowerCase();
  bool matches(String title) => title.trim().toLowerCase() == target;
  Widget coverOf(NoteImage? image) => image == null
      ? const SizedBox.shrink()
      : CoverImage(image: image, interactive: false);
  try {
    switch (entry.section) {
      case 'note':
        final List<StudioNote> notes = await repo.allNotes();
        final StudioNote? note = notes
            .where((note) => matches(note.title))
            .fold<StudioNote?>(
              null,
              (best, note) =>
                  best == null || note.updatedAt.isAfter(best.updatedAt)
                  ? note
                  : best,
            );
        if (note?.id == null) return null;
        final List<NoteImage> hero = journalHeroImages(note!);
        return _ActivityTarget(
          label: note.type == StudioNoteType.journal ? 'Journal' : 'Note',
          cover: hero.isEmpty ? null : coverOf(hero.first),
          page: JournalDetailPage(noteId: note.id!),
        );
      case 'request' || 'project':
        final List<StudioWork> works = await repo.allWorks();
        final StudioWork? work = works
            .where((work) => matches(work.title))
            .fold<StudioWork?>(
              null,
              (best, work) =>
                  best == null || work.updatedAt.isAfter(best.updatedAt)
                  ? work
                  : best,
            );
        if (work?.id == null) return null;
        return _ActivityTarget(page: WorkDetailPage(workId: work!.id!));
      case 'reference':
        final List<StudioReference> refs = await repo.allReferences();
        final StudioReference? ref = refs
            .where((ref) => matches(ref.title))
            .firstOrNull;
        if (ref == null) return null;
        return _ActivityTarget(
          cover: ref.thumbnailPath != null
              ? coverOf(NoteImage.file(ref.thumbnailPath!))
              : (ref.path.startsWith('http')
                    ? coverOf(NoteImage.url(ref.path))
                    : null),
          page: ReferenceViewerPage(reference: ref),
        );
      case 'task':
        final List<StudioTask> tasks = await repo.allTasks();
        final StudioTask? task = tasks
            .where((task) => matches(task.title))
            .fold<StudioTask?>(
              null,
              (best, task) =>
                  best == null || task.updatedAt.isAfter(best.updatedAt)
                  ? task
                  : best,
            );
        if (task == null) return null;
        return _ActivityTarget(
          label: task.isEvent ? 'Event' : 'Task',
          cover: task.cover == null ? null : coverOf(task.cover),
          page: StudioTaskEditorPage(task: task, scope: task.scope),
        );
      case 'material':
        final List<StudioMaterial> materials = await repo.allMaterials();
        final StudioMaterial? material = materials
            .where((material) => matches(material.name))
            .firstOrNull;
        if (material == null) return null;
        return _ActivityTarget(
          cover: material.images.isEmpty
              ? null
              : CharacterImageView(
                  repository: CharacterRepository(database: database),
                  image: material.images.first,
                ),
        );
      case 'template':
        final List<StudioTemplate> templates = await repo.allTemplates();
        final StudioTemplate? template = templates
            .where((template) => matches(template.name))
            .firstOrNull;
        if (template == null) return null;
        return _ActivityTarget(
          cover: template.images.isEmpty
              ? null
              : CharacterImageView(
                  repository: CharacterRepository(database: database),
                  image: template.images.first,
                ),
        );
      case 'manual' || 'published':
        final List<ManualPublishedWork> works = await repo.allManualPublished();
        final ManualPublishedWork? work = works
            .where((work) => matches(work.title))
            .firstOrNull;
        if (work == null) return null;
        return _ActivityTarget(
          cover: work.cover == null
              ? (work.thumbnailUrl == null
                    ? null
                    : coverOf(NoteImage.url(work.thumbnailUrl!)))
              : coverOf(work.cover),
          page: CreatorManualDetailPage(entry: work, repository: repo),
        );
      case 'lore':
        final List<LoreEntry> entries = await repo.allLoreEntries();
        final LoreEntry? lore = entries
            .where((lore) => matches(lore.title))
            .firstOrNull;
        if (lore?.id == null) return null;
        return _ActivityTarget(
          cover: lore!.coverImageUrl == null
              ? null
              : coverOf(NoteImage.url(lore.coverImageUrl!)),
          page: LoreEntryDetailPage(entryId: lore.id!),
        );
      case 'story':
        final CharacterRepository characters = CharacterRepository(
          database: database,
        );
        final List<CharacterStory> stories = await characters.allStories();
        final CharacterStory? story = stories
            .where((story) => matches(story.title))
            .fold<CharacterStory?>(
              null,
              (best, story) =>
                  best == null || story.updatedAt.isAfter(best.updatedAt)
                  ? story
                  : best,
            );
        if (story?.id == null) return null;
        return _ActivityTarget(
          cover: story!.cover == null ? null : coverOf(story.cover),
          page: StoryDetailPage(storyId: story.id!),
        );
      case 'character':
        final CharacterRepository characters = CharacterRepository(
          database: database,
        );
        final List<StudioCharacter> all = await characters.all();
        final StudioCharacter? character = all
            .where((character) => matches(character.name))
            .fold<StudioCharacter?>(
              null,
              (best, character) =>
                  best == null || character.updatedAt.isAfter(best.updatedAt)
                  ? character
                  : best,
            );
        if (character?.id == null) return null;
        return _ActivityTarget(
          cover: character!.mainImage == null
              ? null
              : CharacterImageView(
                  repository: characters,
                  image: character.mainImage!,
                ),
          page: CharacterDetailPage(characterId: character.id!),
        );
      case 'contact' || 'artist-request':
        final ContactRepository contacts = ContactRepository(
          database: database,
        );
        final List<Contact> all = await contacts.all();
        final Contact? contact = all
            .where((contact) => matches(contact.name))
            .firstOrNull;
        if (contact?.id == null) return null;
        return _ActivityTarget(
          cover: contact!.image == null
              ? null
              : CharacterImageView(
                  repository: CharacterRepository(database: database),
                  image: contact.image!,
                ),
          page: ContactDetailPage(contactId: contact.id!),
        );
    }
  } on Object {
    // A resolver failure must never break the Timeline row:
    // the section fallback below still opens.
    return null;
  }
  return null;
}

/// One activity-log row, shared by History, the creator Home's
/// recent activity and the Creator/Fiction Timelines so the
/// same change reads the same everywhere (§225/§226): hover/
/// cover of the cited element when it has one, «Updated
/// Journal: <title>» — what was done and in what — detail and
/// date, and a tap that opens the exact element (falling back
/// to its section when it was deleted or renamed).
class StudioActivityTile extends StatefulWidget {
  const StudioActivityTile({super.key, required this.entry, this.onTap});

  final StudioActivity entry;
  final VoidCallback? onTap;

  @override
  State<StudioActivityTile> createState() => _StudioActivityTileState();
}

class _StudioActivityTileState extends State<StudioActivityTile> {
  late final Future<_ActivityTarget?> _target = _resolveActivityTarget(
    context,
    widget.entry,
  );

  @override
  Widget build(BuildContext context) {
    final StudioActivity entry = widget.entry;
    final String verb = studioActivityVerb(entry.action);
    return FutureBuilder<_ActivityTarget?>(
      future: _target,
      builder: (context, snapshot) {
        final _ActivityTarget? target = snapshot.data;
        final String label = target?.label ?? studioActivitySectionLabel(entry);
        final Widget? cover = target?.cover;
        return Card(
          child: ListTile(
            leading: cover == null
                ? Icon(studioActivityIcon(entry.section))
                : ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(width: 56, height: 56, child: cover),
                  ),
            title: Text('$verb $label: ${entry.target}'),
            subtitle: Text(
              [
                if (entry.detail != null) entry.detail!,
                DateFormatting.named(entry.createdAt),
              ].join(' • '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap:
                widget.onTap ??
                () {
                  final Widget? page = target?.page;
                  if (page != null) {
                    Navigator.of(
                      context,
                    ).push(MaterialPageRoute(builder: (context) => page));
                  } else {
                    openStudioActivitySection(context, entry);
                  }
                },
          ),
        );
      },
    );
  }
}
