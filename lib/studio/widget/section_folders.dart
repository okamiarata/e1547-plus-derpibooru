import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Folder section key for a published-works category.
String publishedFolderSection(PublishedWorkKind kind) => switch (kind) {
  PublishedWorkKind.commission => 'commissions',
  PublishedWorkKind.artwork => 'artworks',
  PublishedWorkKind.artTrade => 'art-trades',
  PublishedWorkKind.fanArt => 'fan-arts',
  PublishedWorkKind.ych => 'ych',
  _ => 'creator-category:${kind.name}',
};

/// A user folder grouping items of one section (References,
/// Materials, Characters, Stories/Fanfics, Lore/Wiki,
/// Journal/Notes, Contacts and every Creator category). Folders
/// nest via [parentId], carry a cover/hover image and a manual
/// NSFW mark, and are linkable content: Journals and other
/// block surfaces link them with a `folder` block
/// ({'folder_id': id, 'section': section}).
class SectionFolder {
  const SectionFolder({
    required this.id,
    required this.section,
    required this.title,
    this.parentId,
    this.cover,
    this.nsfw = false,
    this.itemIds = const [],
  });

  factory SectionFolder.fromJson(Map<String, dynamic> json) => SectionFolder(
    id: json['id'] as String? ?? '',
    section: json['section'] as String? ?? '',
    title: json['title'] as String? ?? 'Folder',
    parentId: json['parentId'] as String?,
    cover: json['cover'] is Map
        ? NoteImage.fromJson((json['cover'] as Map).cast<String, dynamic>())
        : json['coverUrl'] is String
        ? NoteImage.url(json['coverUrl'] as String)
        : null,
    nsfw: json['nsfw'] == true,
    itemIds: [
      for (final Object? e in (json['itemIds'] as List? ?? const []))
        e.toString(),
    ],
  );

  final String id;
  final String section;
  final String title;
  final String? parentId;
  final NoteImage? cover;

  /// Legacy direct-URL view of [cover], for older callers/data.
  String? get coverUrl => cover?.kind == 'url' ? cover!.value : null;
  final bool nsfw;
  final List<String> itemIds;

  SectionFolder copyWith({
    String? title,
    String? parentId,
    bool clearParent = false,
    NoteImage? cover,
    bool clearCover = false,
    bool? nsfw,
    List<String>? itemIds,
  }) => SectionFolder(
    id: id,
    section: section,
    title: title ?? this.title,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    cover: clearCover ? null : (cover ?? this.cover),
    nsfw: nsfw ?? this.nsfw,
    itemIds: itemIds ?? this.itemIds,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'section': section,
    'title': title,
    if (parentId != null) 'parentId': parentId,
    if (cover != null) 'cover': cover!.toJson(),
    if (coverUrl != null) 'coverUrl': coverUrl,
    'nsfw': nsfw,
    'itemIds': itemIds,
  };
}

class SectionFoldersStore {
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static List<SectionFolder>? _cache;

  static Future<List<SectionFolder>> all() async {
    if (_cache != null) return _cache!;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('sectionFolders.v1');
      _cache = raw == null
          ? []
          : [
              for (final Object? e in jsonDecode(raw) as List)
                if (e is Map) SectionFolder.fromJson(e.cast<String, dynamic>()),
            ];
    } on Object {
      _cache = [];
    }
    return _cache!;
  }

  static Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'sectionFolders.v1',
        jsonEncode(_cache!.map((f) => f.toJson()).toList()),
      );
    } on Object {}
    version.value++;
  }

  static Future<void> add(SectionFolder folder) async {
    (await all()).add(folder);
    await _save();
  }

  static Future<void> update(SectionFolder folder) async {
    final List<SectionFolder> list = await all();
    final int index = list.indexWhere((f) => f.id == folder.id);
    if (index < 0) return;
    list[index] = folder;
    await _save();
  }

  static Future<void> remove(String id) async {
    final List<SectionFolder> list = await all();
    // Children move up to the removed folder's parent.
    final String? parent = list.where((f) => f.id == id).firstOrNull?.parentId;
    for (int i = 0; i < list.length; i++) {
      if (list[i].parentId == id) {
        list[i] = list[i].copyWith(
          parentId: parent,
          clearParent: parent == null,
        );
      }
    }
    list.removeWhere((f) => f.id == id);
    await _save();
  }

  /// Assigns [itemId] to [folderId] within [section]. A null
  /// or empty folder is the section root. With [moveExisting],
  /// the item is first removed from every other folder of the
  /// section, so root/folder choices are a real move.
  static Future<void> assignItem({
    required String section,
    required String itemId,
    String? folderId,
    bool moveExisting = false,
  }) async {
    final List<SectionFolder> list = await all();
    bool changed = false;
    for (int i = 0; i < list.length; i++) {
      final SectionFolder folder = list[i];
      if (folder.section != section) continue;
      final bool shouldContain = folder.id == folderId;
      if (shouldContain && !folder.itemIds.contains(itemId)) {
        list[i] = folder.copyWith(itemIds: [...folder.itemIds, itemId]);
        changed = true;
      } else if (!shouldContain &&
          moveExisting &&
          folder.itemIds.contains(itemId)) {
        list[i] = folder.copyWith(
          itemIds: folder.itemIds.where((id) => id != itemId).toList(),
        );
        changed = true;
      }
    }
    if (changed) await _save();
  }

  static Future<SectionFolder?> byId(String id) async =>
      (await all()).where((f) => f.id == id).firstOrNull;
}

/// App-bar entry opening the folders of [section].
class SectionFoldersButton extends StatelessWidget {
  const SectionFoldersButton({
    super.key,
    required this.section,
    required this.label,
  });
  final String section;
  final String label;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.folder_outlined),
    tooltip: '$label folders',
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SectionFoldersPage(section: section, label: label),
      ),
    ),
  );
}

class SectionFoldersPage extends StatefulWidget {
  const SectionFoldersPage({
    super.key,
    required this.section,
    required this.label,
    this.parentId,
  });
  final String section;
  final String label;
  final String? parentId;

  @override
  State<SectionFoldersPage> createState() => _SectionFoldersPageState();
}

class _SectionFoldersPageState extends State<SectionFoldersPage> {
  late final StudioRepository _studioRepository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late final CharacterRepository _characterRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late final ContactRepository _contactRepository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );

  Future<List<_SectionFolderItem>>? _itemsFuture;

  @override
  void initState() {
    super.initState();
    if (widget.parentId != null) {
      _itemsFuture = _loadItems();
    }
    SectionFoldersStore.version.addListener(_refreshItems);
    StudioRepository.version.addListener(_refreshItems);
    StudioRepository.notesVersion.addListener(_refreshItems);
    CharacterRepository.version.addListener(_refreshItems);
    ContactRepository.version.addListener(_refreshItems);
  }

  @override
  void didUpdateWidget(SectionFoldersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section ||
        oldWidget.parentId != widget.parentId) {
      _itemsFuture = widget.parentId == null ? null : _loadItems();
    }
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refreshItems);
    StudioRepository.version.removeListener(_refreshItems);
    StudioRepository.notesVersion.removeListener(_refreshItems);
    CharacterRepository.version.removeListener(_refreshItems);
    ContactRepository.version.removeListener(_refreshItems);
    super.dispose();
  }

  void _refreshItems() {
    if (!mounted || widget.parentId == null) return;
    setState(() {
      _itemsFuture = _loadItems();
    });
  }

  Future<List<_SectionFolderItem>> _loadItems() async {
    final SectionFolder? folder = await SectionFoldersStore.byId(
      widget.parentId!,
    );
    if (folder == null || folder.itemIds.isEmpty) return const [];
    final Map<String, _SectionFolderItem> resolved = switch (widget.section) {
      'notes' => await _noteItems(),
      'characters' => await _characterItems(),
      'references' => await _referenceItems(),
      'materials' => await _materialItems(),
      'stories' => await _storyItems(),
      'lore' => await _loreItems(),
      'contacts' => await _contactItems(),
      'projects' ||
      'requests' ||
      'finished' ||
      'unfinished' => await _workItems(),
      'custom-templates' => await _templateItems(),
      'commissions' ||
      'artworks' ||
      'art-trades' ||
      'fan-arts' ||
      'ych' => await _publishedItems(),
      _ when widget.section.startsWith('creator-category:') =>
        await _publishedItems(),
      _ => const {},
    };
    return [
      for (final String itemId in folder.itemIds)
        resolved[itemId] ??
            _SectionFolderItem(
              id: itemId,
              title: 'Missing item',
              subtitle: 'No longer in ${widget.label} · ID $itemId',
              icon: Icons.broken_image_outlined,
            ),
    ];
  }

  Future<Map<String, _SectionFolderItem>> _noteItems() async {
    final List<StudioNote> notes = await _studioRepository.allNotes();
    return {
      for (final StudioNote note in notes)
        if (note.id != null)
          '${note.id}': _SectionFolderItem(
            id: '${note.id}',
            title: note.title.isEmpty ? 'Untitled' : note.title,
            subtitle: [
              note.type.label,
              if ((note.subtitle ?? '').trim().isNotEmpty)
                note.subtitle!.trim()
              else if (note.body.trim().isNotEmpty)
                note.body.trim(),
            ].join(' · '),
            icon: note.type == StudioNoteType.journal
                ? Icons.book_outlined
                : Icons.note_outlined,
            cover: (note.heroImage ?? '').trim().isNotEmpty
                ? CoverImage(
                    image: NoteImage.url(note.heroImage!.trim()),
                    interactive: false,
                  )
                : note.images.isEmpty
                ? null
                : CoverImage(image: note.images.first, interactive: false),
            open: (context) async {
              if ((ContentMarks.instance.isElementNsfw('journal:${note.id}') ||
                      ContentMarks.instance.isElementNsfw('note:${note.id}')) &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => note.type == StudioNoteType.journal
                      ? JournalDetailPage(noteId: note.id!)
                      : NoteEditorPage(note: note),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _characterItems() async {
    final List<StudioCharacter> characters = await _characterRepository.all();
    return {
      for (final StudioCharacter character in characters)
        if (character.id != null)
          '${character.id}': _SectionFolderItem(
            id: '${character.id}',
            title: character.name,
            subtitle: [
              character.type.label,
              if (character.species.trim().isNotEmpty) character.species.trim(),
              if (character.isNsfw) 'NSFW',
            ].join(' · '),
            icon: Icons.pets_outlined,
            cover: character.images.isEmpty
                ? null
                : CharacterImageView(
                    repository: _characterRepository,
                    image: character.images.first,
                  ),
            open: (context) async {
              if (character.isNsfw && !await passNsfwGate(context)) return;
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      CharacterDetailPage(characterId: character.id!),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _referenceItems() async {
    final List<StudioReference> references = await _studioRepository
        .allReferences();
    return {
      for (final StudioReference reference in references)
        if (reference.id != null)
          '${reference.id}': _SectionFolderItem(
            id: '${reference.id}',
            title: reference.title.isEmpty ? 'Untitled' : reference.title,
            subtitle: [
              if (reference.categoryValue.trim().isNotEmpty)
                reference.categoryValue.trim(),
              if (reference.note.trim().isNotEmpty) reference.note.trim(),
              if (ContentMarks.instance.isElementNsfw(
                'reference:${reference.id}',
              ))
                'NSFW',
            ].join(' · '),
            icon: Icons.image_outlined,
            cover: _ReferenceFolderCover(
              reference: reference,
              repository: _studioRepository,
            ),
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw(
                    'reference:${reference.id}',
                  ) &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ReferenceViewerPage(reference: reference),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _materialItems() async {
    final List<StudioMaterial> materials = await _studioRepository
        .allMaterials();
    return {
      for (final StudioMaterial material in materials)
        if (material.id != null)
          '${material.id}': _SectionFolderItem(
            id: '${material.id}',
            title: material.name,
            subtitle: [
              if (material.category.trim().isNotEmpty) material.category.trim(),
              if (material.provider.trim().isNotEmpty) material.provider.trim(),
              if (ContentMarks.instance.isElementNsfw(
                'material:${material.id}',
              ))
                'NSFW',
            ].join(' · '),
            icon: Icons.inventory_2_outlined,
            cover: material.images.isEmpty
                ? null
                : MaterialImageView(
                    image: material.images.first,
                    repository: _studioRepository,
                  ),
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw(
                    'material:${material.id}',
                  ) &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await showMaterialEditDialog(context, material: material);
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _storyItems() async {
    final List<CharacterStory> stories = await _characterRepository
        .allStories();
    return {
      for (final CharacterStory story in stories)
        if (story.id != null)
          '${story.id}': _SectionFolderItem(
            id: '${story.id}',
            title: story.title,
            subtitle: [
              if ((story.author ?? '').trim().isNotEmpty) story.author!.trim(),
              if (story.synopsis.trim().isNotEmpty) story.synopsis.trim(),
              if (story.nsfw) 'NSFW',
            ].join(' · '),
            icon: Icons.menu_book_outlined,
            cover: story.cover == null
                ? null
                : CoverImage(image: story.cover!, interactive: false),
            open: (context) async {
              if (story.nsfw && !await passNsfwGate(context)) return;
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => StoryDetailPage(storyId: story.id!),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _loreItems() async {
    final List<LoreEntry> entries = await _studioRepository.allLoreEntries();
    return {
      for (final LoreEntry entry in entries)
        if (entry.id != null)
          '${entry.id}': _SectionFolderItem(
            id: '${entry.id}',
            title: entry.title,
            subtitle: [
              entry.source.label,
              if (entry.plainText.trim().isNotEmpty) entry.plainText.trim(),
              if (ContentMarks.instance.isElementNsfw('lore:${entry.id}'))
                'NSFW',
            ].join(' · '),
            icon: Icons.menu_book_outlined,
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw('lore:${entry.id}') &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LoreEntryDetailPage(entryId: entry.id!),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _contactItems() async {
    final List<Contact> contacts = await _contactRepository.all();
    return {
      for (final Contact contact in contacts)
        if (contact.id != null)
          '${contact.id}': _SectionFolderItem(
            id: '${contact.id}',
            title: contact.name,
            subtitle: [
              contact.customLabel?.trim().isNotEmpty == true
                  ? contact.customLabel!.trim()
                  : contact.category.label,
              if (contact.isArtist) 'Artist',
              if (ContentMarks.instance.isElementNsfw('contact:${contact.id}'))
                'NSFW',
            ].join(' · '),
            icon: Icons.contacts_outlined,
            cover: ContactImageView(
              contact: contact,
              repository: _contactRepository,
            ),
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw(
                    'contact:${contact.id}',
                  ) &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ContactDetailPage(contactId: contact.id!),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _workItems() async {
    final List<StudioWork> works = await _studioRepository.allWorks();
    bool inSection(StudioWork work) => switch (widget.section) {
      'projects' => work.kind == StudioWorkKind.project,
      'requests' => work.kind != StudioWorkKind.project,
      'finished' =>
        work.status == StudioWorkStatus.done ||
            work.status == StudioWorkStatus.published,
      'unfinished' => work.isOpen,
      _ => false,
    };
    return {
      for (final StudioWork work in works.where(inSection))
        if (work.id != null)
          '${work.id}': _SectionFolderItem(
            id: '${work.id}',
            title: work.title.isEmpty ? 'Untitled' : work.title,
            subtitle: [
              work.kind.label,
              work.status.label,
              if (work.requester.trim().isNotEmpty) work.requester.trim(),
              if (ContentMarks.instance.isElementNsfw('work:${work.id}'))
                'NSFW',
            ].join(' · '),
            icon: widget.section == 'projects'
                ? Icons.folder_outlined
                : Icons.markunread_mailbox_outlined,
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw('work:${work.id}') &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WorkDetailPage(workId: work.id!),
                ),
              );
            },
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _templateItems() async {
    final List<StudioTemplate> templates = await _studioRepository
        .allTemplates();
    return {
      for (final StudioTemplate template in templates)
        if (template.id != null)
          '${template.id}': _SectionFolderItem(
            id: '${template.id}',
            title: template.name,
            subtitle: [
              template.displayType,
              if (ContentMarks.instance.isElementNsfw(
                'template:${template.id}',
              ))
                'NSFW',
            ].join(' · '),
            icon: Icons.request_page_outlined,
            cover: template.images.isEmpty
                ? null
                : CharacterImageView(
                    repository: _characterRepository,
                    image: template.images.first,
                  ),
          ),
    };
  }

  Future<Map<String, _SectionFolderItem>> _publishedItems() async {
    final PublishedWorkKind kind = switch (widget.section) {
      'commissions' => PublishedWorkKind.commission,
      'artworks' => PublishedWorkKind.artwork,
      'art-trades' => PublishedWorkKind.artTrade,
      'fan-arts' => PublishedWorkKind.fanArt,
      'ych' => PublishedWorkKind.ych,
      _ =>
        PublishedWorkKind.fromName(
              widget.section.substring('creator-category:'.length),
            ) ??
            PublishedWorkKind.artwork,
    };
    final List<ManualPublishedWork> entries = await _studioRepository
        .allManualPublished(kind: kind);
    return {
      for (final ManualPublishedWork entry in entries)
        if (entry.id != null)
          '${entry.id}': _SectionFolderItem(
            id: '${entry.id}',
            title: entry.title.isEmpty ? 'Untitled' : entry.title,
            subtitle: [
              entry.kind.label,
              if (entry.host.trim().isNotEmpty) entry.host.trim(),
              if (entry.nsfw) 'NSFW',
            ].join(' · '),
            icon: Icons.image_outlined,
            cover: (entry.thumbnailUrl ?? '').trim().isEmpty
                ? null
                : CoverImage(
                    image: NoteImage.url(entry.thumbnailUrl!.trim()),
                    interactive: false,
                  ),
            open: (context) async {
              if (entry.nsfw && !await passNsfwGate(context)) return;
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ManualWorkEditorPage(
                    repository: _studioRepository,
                    existing: entry,
                  ),
                ),
              );
            },
          ),
    };
  }

  Future<void> _create() async {
    final _SectionFolderEdit? edit = await showDialog<_SectionFolderEdit>(
      context: context,
      builder: (_) => _SectionFolderDialog(
        title: widget.parentId == null ? 'New folder' : 'New subfolder',
        actionLabel: 'Create',
      ),
    );
    if (edit == null || edit.title.isEmpty) return;
    await SectionFoldersStore.add(
      SectionFolder(
        id: 'folder-${DateTime.now().microsecondsSinceEpoch}',
        section: widget.section,
        title: edit.title,
        parentId: widget.parentId,
        cover: edit.cover,
        nsfw: edit.nsfw,
      ),
    );
  }

  Future<void> _edit(SectionFolder folder) async {
    final _SectionFolderEdit? edit = await showDialog<_SectionFolderEdit>(
      context: context,
      builder: (_) => _SectionFolderDialog(
        title: 'Edit folder',
        actionLabel: 'Save',
        initialTitle: folder.title,
        initialCover: folder.cover,
        initialNsfw: folder.nsfw,
      ),
    );
    if (edit == null || edit.title.isEmpty) return;
    await SectionFoldersStore.update(
      folder.copyWith(
        title: edit.title,
        cover: edit.cover,
        clearCover: edit.cover == null,
        nsfw: edit.nsfw,
      ),
    );
  }

  Widget _folderCard(
    BuildContext context,
    SectionFolder folder,
    List<SectionFolder> allFolders,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SectionFoldersPage(
              section: widget.section,
              label: folder.title,
              parentId: folder.id,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (folder.cover == null)
                    const Center(child: Icon(Icons.folder_outlined, size: 64))
                  else
                    CoverImage(image: folder.cover!, interactive: false),
                  const Positioned(
                    top: 0,
                    right: 0,
                    child: MediaKindBadge(kind: MediaKind.folder),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: FolderCountsText(
                      title: folder.title,
                      fileCount: folder.itemIds.length,
                      subfolderCount: allFolders
                          .where((f) => f.parentId == folder.id)
                          .length,
                      suffix: folder.nsfw ? ' · NSFW' : '',
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Edit folder',
                    onPressed: () => _edit(folder),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete folder',
                    onPressed: () => SectionFoldersStore.remove(folder.id),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCard(BuildContext context, _SectionFolderItem item) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: item.open == null
            ? null
            : () async {
                await item.open!(context);
                _refreshItems();
              },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.cover == null)
                    Center(child: Icon(item.icon, size: 64))
                  else
                    item.cover!,
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.subtitle.isEmpty
                          ? item.title
                          : '${item.title}\n${item.subtitle}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.folder_off_outlined),
                    tooltip: 'Remove from folder',
                    onPressed: () => SectionFoldersStore.assignItem(
                      section: widget.section,
                      itemId: item.id,
                      moveExisting: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<Widget> children) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        crossAxisCount: (constraints.maxWidth / 220).floor().clamp(2, 6),
        childAspectRatio: 0.72,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(
          widget.parentId == null ? '${widget.label} folders' : widget.label,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: 'New folder',
            onPressed: _create,
          ),
        ],
      ),
      drawer: const RouterDrawer(),
      body: ValueListenableBuilder<int>(
        valueListenable: SectionFoldersStore.version,
        builder: (context, _, _) => FutureBuilder<List<SectionFolder>>(
          future: SectionFoldersStore.all(),
          builder: (context, snapshot) {
            final List<SectionFolder> allFolders = snapshot.data ?? const [];
            final List<SectionFolder> folders = allFolders
                .where(
                  (f) =>
                      f.section == widget.section &&
                      f.parentId == widget.parentId &&
                      !(nsfwHiddenSwitch.value && f.nsfw),
                )
                .toList();
            if (widget.parentId == null) {
              if (folders.isEmpty) {
                return const Center(
                  child: Text('No folders yet. Create one with + folder.'),
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  childAspectRatio: 0.72,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemCount: folders.length,
                itemBuilder: (context, i) =>
                    _folderCard(context, folders[i], allFolders),
              );
            }
            return FutureBuilder<List<_SectionFolderItem>>(
              future: _itemsFuture,
              builder: (context, itemSnapshot) {
                final List<_SectionFolderItem> items =
                    itemSnapshot.data ?? const [];
                if (itemSnapshot.connectionState == ConnectionState.waiting &&
                    folders.isEmpty &&
                    items.isEmpty) {
                  return const Center(child: HexagonalLoadingIndicator());
                }
                if (folders.isEmpty && items.isEmpty) {
                  return const Center(
                    child: Text(
                      'This folder is empty. Create a subfolder with '
                      '+ folder, or assign items to it.',
                    ),
                  );
                }
                return ListView(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: Text(
                        'Items',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (itemSnapshot.hasError)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('Failed to load folder items.'),
                      )
                    else if (items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text('No items assigned to this folder.'),
                      )
                    else
                      _grid([
                        for (final _SectionFolderItem item in items)
                          _itemCard(context, item),
                      ]),
                    if (folders.isNotEmpty) ...[
                      const Padding(
                        padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                        child: Text(
                          'Subfolders',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      _grid([
                        for (final SectionFolder folder in folders)
                          _folderCard(context, folder, allFolders),
                      ]),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _SectionFolderItem {
  const _SectionFolderItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.cover,
    this.open,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget? cover;
  final Future<void> Function(BuildContext context)? open;
}

class _ReferenceFolderCover extends StatefulWidget {
  const _ReferenceFolderCover({
    required this.reference,
    required this.repository,
  });

  final StudioReference reference;
  final StudioRepository repository;

  @override
  State<_ReferenceFolderCover> createState() => _ReferenceFolderCoverState();
}

class _ReferenceFolderCoverState extends State<_ReferenceFolderCover> {
  Future<File?>? _localFile;

  @override
  void initState() {
    super.initState();
    final String? localName =
        widget.reference.thumbnailPath ??
        (isOpenableReferencePath(widget.reference.path)
            ? null
            : widget.reference.path);
    if (localName != null && localName.isNotEmpty) {
      _localFile = widget.repository.localReferenceFile(localName);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_localFile != null) {
      return FutureBuilder<File?>(
        future: _localFile,
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return const Center(child: Icon(Icons.image_outlined, size: 64));
          }
          return Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.image_not_supported, size: 48),
          );
        },
      );
    }
    if (widget.reference.path.trim().isEmpty) {
      return const Center(child: Icon(Icons.image_outlined, size: 64));
    }
    return CoverImage(
      image: parseCharacterPublicationLink(widget.reference.path) != null
          ? NoteImage.post(widget.reference.path)
          : NoteImage.url(widget.reference.path),
      interactive: false,
    );
  }
}

typedef _SectionFolderEdit = ({String title, NoteImage? cover, bool nsfw});

/// Create/edit dialog shared by every section-folder surface
/// (Characters, References, Materials, Stories/Fanfics and
/// Lore/Wiki). The cover uses the same file / image URL /
/// post-link picker and preview as Creator/Fiction Comics.
class _SectionFolderDialog extends StatefulWidget {
  const _SectionFolderDialog({
    required this.title,
    required this.actionLabel,
    this.initialTitle = '',
    this.initialCover,
    this.initialNsfw = false,
  });

  final String title;
  final String actionLabel;
  final String initialTitle;
  final NoteImage? initialCover;
  final bool initialNsfw;

  @override
  State<_SectionFolderDialog> createState() => _SectionFolderDialogState();
}

class _SectionFolderDialogState extends State<_SectionFolderDialog> {
  late final TextEditingController _title = TextEditingController(
    text: widget.initialTitle,
  );
  late NoteImage? _cover = widget.initialCover;
  late bool _nsfw = widget.initialNsfw;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Title *'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 120,
            width: double.infinity,
            child: _cover == null
                ? const Center(child: Icon(Icons.folder_outlined, size: 64))
                : CoverImage(image: _cover!, interactive: false),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.image_outlined),
                label: const Text('Cover: file / URL / post'),
                onPressed: () async {
                  final NoteImage? picked = await showCoverImageDialog(context);
                  if (picked != null && mounted) {
                    setState(() => _cover = picked);
                  }
                },
              ),
              if (_cover != null)
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear cover',
                  onPressed: () => setState(() => _cover = null),
                ),
            ],
          ),
          CheckboxListTile(
            title: const Text('NSFW'),
            value: _nsfw,
            onChanged: (v) => setState(() => _nsfw = v ?? false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          title: _title.text.trim(),
          cover: _cover,
          nsfw: _nsfw,
        )),
        child: Text(widget.actionLabel),
      ),
    ],
  );
}

/// Shared import destination selector (Okami, 2026-12-09):
/// root of the section by default, or an existing
/// folder/subfolder of that same section. No selection (or
/// cancel) imports normally at the root.
Future<void> chooseImportFolder(
  BuildContext context, {
  required String section,
  required String label,
  required String itemId,
  bool moveExisting = false,
  bool notifyWhenEmpty = false,
}) async {
  final List<SectionFolder> folders = (await SectionFoldersStore.all())
      .where((f) => f.section == section)
      .toList();
  if (!context.mounted) return;
  if (folders.isEmpty) {
    if (notifyWhenEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Create a $label folder first.')));
    }
    return;
  }
  int depthOf(SectionFolder folder) {
    int depth = 0;
    String? parent = folder.parentId;
    final Set<String> seen = {};
    while (parent != null && seen.add(parent)) {
      depth++;
      parent = folders.where((f) => f.id == parent).firstOrNull?.parentId;
    }
    return depth;
  }

  final String? folderId = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text('Import into $label'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, ''),
          child: const ListTile(
            leading: Icon(Icons.home_outlined),
            title: Text('Root (no folder)'),
          ),
        ),
        for (final SectionFolder folder in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, folder.id),
            child: Padding(
              padding: EdgeInsets.only(left: 24.0 * depthOf(folder)),
              child: ListTile(
                leading: const Icon(Icons.folder_outlined),
                title: Text(folder.title),
                subtitle: Text('${folder.itemIds.length} items'),
              ),
            ),
          ),
      ],
    ),
  );
  if (folderId == null) return;
  await SectionFoldersStore.assignItem(
    section: section,
    itemId: itemId,
    folderId: folderId.isEmpty ? null : folderId,
    moveExisting: moveExisting,
  );
}
