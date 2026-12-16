import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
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
  PublishedWorkKind.musicVideo => 'music-video',
  PublishedWorkKind.writing => 'writing',
  PublishedWorkKind.crafting => 'crafting',
  PublishedWorkKind.photography => 'photography',
  PublishedWorkKind.mixedMediaOthers => 'mixed-media-others',
  _ => 'creator-category:${kind.name}',
};

/// Folder item id of a marked source post (§140): a post
/// already in the section through its mark enters a folder as
/// itself, never re-imported as a manual duplicate. The host
/// is canonicalized like the marks table (bare, no `www.`).
String publishedPostFolderItemId(String host, int postId) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return 'post:$name:$postId';
}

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

  /// Moves every [itemIds] entry to [folderId] (null = root),
  /// removing each from every other folder of the section.
  static Future<void> assignItems({
    required String section,
    required Iterable<String> itemIds,
    String? folderId,
  }) async {
    final Set<String> ids = itemIds.toSet();
    if (ids.isEmpty) return;
    final List<SectionFolder> list = await all();
    bool changed = false;
    for (int i = 0; i < list.length; i++) {
      final SectionFolder folder = list[i];
      if (folder.section != section) continue;
      if (folder.id == folderId) {
        final List<String> merged = [
          ...folder.itemIds,
          for (final String id in ids)
            if (!folder.itemIds.contains(id)) id,
        ];
        if (merged.length != folder.itemIds.length) {
          list[i] = folder.copyWith(itemIds: merged);
          changed = true;
        }
      } else if (folder.itemIds.any(ids.contains)) {
        list[i] = folder.copyWith(
          itemIds: folder.itemIds.where((id) => !ids.contains(id)).toList(),
        );
        changed = true;
      }
    }
    if (changed) await _save();
  }

  /// Moves [itemId] one step inside [folderId] (§140): the
  /// Comics page menu (Move up / Move down) replicated for
  /// every section folder. The stored item order is the
  /// folder order, so the swap persists.
  static Future<void> moveItemInFolder({
    required String folderId,
    required String itemId,
    required int delta,
  }) async {
    final List<SectionFolder> list = await all();
    final int folderIndex = list.indexWhere((f) => f.id == folderId);
    if (folderIndex < 0) return;
    final List<String> itemIds = [...list[folderIndex].itemIds];
    final int index = itemIds.indexOf(itemId);
    final int target = index + delta;
    if (index < 0 || target < 0 || target >= itemIds.length) return;
    itemIds.insert(target, itemIds.removeAt(index));
    list[folderIndex] = list[folderIndex].copyWith(itemIds: itemIds);
    await _save();
  }

  /// Moves a folder one step among its siblings (§140), the
  /// same Move up / Move down a Comics chapter gets. Folder
  /// order is the stored list order within section + parent.
  static Future<void> moveFolder(String folderId, int delta) async {
    final List<SectionFolder> list = await all();
    final int index = list.indexWhere((f) => f.id == folderId);
    if (index < 0) return;
    final SectionFolder folder = list[index];
    final List<int> siblings = [
      for (int i = 0; i < list.length; i++)
        if (list[i].section == folder.section &&
            list[i].parentId == folder.parentId)
          i,
    ];
    final int position = siblings.indexOf(index);
    final int targetPosition = position + delta;
    if (targetPosition < 0 || targetPosition >= siblings.length) return;
    final int target = siblings[targetPosition];
    final SectionFolder moved = list[index];
    list[index] = list[target];
    list[target] = moved;
    await _save();
  }

  /// Removes [itemId] from every published-category folder
  /// except [exceptSection] (§140): recategorizing a work in
  /// Creator All must not leave it filed under its old
  /// category. Other sections (notes, characters, …) keep
  /// their own numeric ids and are never touched.
  static Future<void> removePublishedItem(
    String itemId, {
    required String exceptSection,
  }) async {
    const Set<String> published = {
      'commissions',
      'artworks',
      'art-trades',
      'fan-arts',
      'ych',
    };
    final List<SectionFolder> list = await all();
    bool changed = false;
    for (int i = 0; i < list.length; i++) {
      final SectionFolder folder = list[i];
      if (folder.section == exceptSection) continue;
      if (!published.contains(folder.section) &&
          !folder.section.startsWith('creator-category:')) {
        continue;
      }
      if (folder.itemIds.contains(itemId)) {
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

/// Creates a folder/subfolder of [section] via the shared dialog.
Future<SectionFolder?> createSectionFolder(
  BuildContext context, {
  required String section,
  String? parentId,
}) async {
  final _SectionFolderEdit? edit = await showDialog<_SectionFolderEdit>(
    context: context,
    builder: (_) => _SectionFolderDialog(
      title: parentId == null ? 'New folder' : 'New subfolder',
      actionLabel: 'Create',
    ),
  );
  if (edit == null || edit.title.isEmpty) return null;
  final SectionFolder folder = SectionFolder(
    id: 'folder-${DateTime.now().microsecondsSinceEpoch}',
    section: section,
    title: edit.title,
    parentId: parentId,
    cover: edit.cover,
    nsfw: edit.nsfw,
  );
  await SectionFoldersStore.add(folder);
  return folder;
}

/// Edits a folder via the shared dialog (strip, folder page
/// and folder menu all land here).
Future<void> editSectionFolder(
  BuildContext context,
  SectionFolder folder,
) async {
  final _SectionFolderEdit? edit = await showDialog<_SectionFolderEdit>(
    context: context,
    builder: (_) => _SectionFolderDialog(
      title: context.tr('Edit folder'),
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

typedef _FolderDestination = ({bool chosen, String? folderId});

/// Shared folder destination picker (§140): root, every
/// folder/subfolder of the section (indented), and optionally
/// a new folder. Cancel is `chosen: false`; root is a chosen
/// null folder, so "no folder = section root" stays explicit.
Future<_FolderDestination> _chooseFolderDestination(
  BuildContext context, {
  required String section,
  required String title,
  bool allowNew = true,
  Set<String> excludeIds = const {},
}) async {
  final List<SectionFolder> folders = (await SectionFoldersStore.all())
      .where((f) => f.section == section && !excludeIds.contains(f.id))
      .toList();
  if (!context.mounted) return (chosen: false, folderId: null);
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
      title: Text(title),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, ''),
          child: ListTile(
            leading: Icon(Icons.home_outlined),
            title: Text(context.tr('Root (no folder)')),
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
        if (allowNew)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, '__new__'),
            child: ListTile(
              leading: Icon(Icons.create_new_folder_outlined),
              title: Text(context.tr('New folder…')),
            ),
          ),
      ],
    ),
  );
  if (folderId == null || !context.mounted) {
    return (chosen: false, folderId: null);
  }
  if (folderId == '__new__') {
    final SectionFolder? created = await createSectionFolder(
      context,
      section: section,
    );
    return created == null
        ? (chosen: false, folderId: null)
        : (chosen: true, folderId: created.id);
  }
  return (chosen: true, folderId: folderId.isEmpty ? null : folderId);
}

/// Moves one existing section item to a folder/root (§140):
/// the per-element organization tool Comics pages have,
/// shared by every section card. The item keeps its identity;
/// nothing is re-imported or duplicated.
Future<void> moveSectionItemToFolder(
  BuildContext context, {
  required String section,
  required String label,
  required String itemId,
}) async {
  final _FolderDestination destination = await _chooseFolderDestination(
    context,
    section: section,
    title: context.tr('Move to…'),
  );
  if (!destination.chosen) return;
  await SectionFoldersStore.assignItems(
    section: section,
    itemIds: [itemId],
    folderId: destination.folderId,
  );
}

/// Removes one item from every folder of its section (back
/// to the section root; the item itself is never deleted).
Future<void> removeSectionItemFromFolder({
  required String section,
  required String itemId,
}) => SectionFoldersStore.assignItem(
  section: section,
  itemId: itemId,
  moveExisting: true,
);

/// Per-element folder menu for section cards (§140), the
/// Comics ⋮ pattern outside a folder: Move to… / Remove from
/// folder. Inside a folder the page adds Move up / Move down.
class SectionFolderItemMenuButton extends StatelessWidget {
  const SectionFolderItemMenuButton({
    super.key,
    required this.section,
    required this.label,
    required this.itemId,
    this.compact = false,
    this.onOpen,
    this.iconColor,
  });

  final String section;
  final String label;
  final String itemId;
  final bool compact;

  /// §575: white on the translucent tile strip (References);
  /// null keeps the theme icon color everywhere else.
  final Color? iconColor;

  /// Opens the item itself (§149); null hides the row.
  final Future<void> Function(BuildContext context)? onOpen;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert, color: iconColor),
      tooltip: context.tr('Organize item'),
      padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      constraints: compact
          ? const BoxConstraints(minWidth: 32, minHeight: 32)
          : null,
      onSelected: (value) async {
        if (value == 'open') {
          await onOpen?.call(context);
        } else if (value == 'move') {
          await moveSectionItemToFolder(
            context,
            section: section,
            label: label,
            itemId: itemId,
          );
        } else if (value == 'remove') {
          await removeSectionItemFromFolder(section: section, itemId: itemId);
        }
      },
      itemBuilder: (context) => [
        if (onOpen != null)
          PopupMenuItem(value: 'open', child: Text(context.tr('Open'))),
        PopupMenuItem(value: 'move', child: Text(context.tr('Move to…'))),
        PopupMenuItem(
          value: 'remove',
          child: Text(context.tr('Remove from folder')),
        ),
      ],
    );
  }
}

/// Per-folder ⋮ menu (§140), mirroring a Comics chapter:
/// Edit folder / Move up / Move down / Move to… / Delete.
/// Move to… reparents the folder (root or another folder,
/// never itself or a descendant).
class _SectionFolderMenuButton extends StatelessWidget {
  const _SectionFolderMenuButton({
    required this.folder,
    required this.index,
    required this.count,
    required this.allFolders,
    this.compact = false,
    this.iconColor,
  });

  final SectionFolder folder;
  final int index;
  final int count;
  final List<SectionFolder> allFolders;
  final bool compact;
  final Color? iconColor;

  Set<String> get _selfAndDescendants {
    final Set<String> excluded = {folder.id};
    bool grew = true;
    while (grew) {
      grew = false;
      for (final SectionFolder candidate in allFolders) {
        if (candidate.parentId != null &&
            excluded.contains(candidate.parentId) &&
            excluded.add(candidate.id)) {
          grew = true;
        }
      }
    }
    return excluded;
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: context.tr('Organize folder'),
      icon: Icon(Icons.more_vert, color: iconColor),
      padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      constraints: compact
          ? const BoxConstraints(minWidth: 32, minHeight: 32)
          : null,
      onSelected: (value) async {
        switch (value) {
          case 'edit':
            await editSectionFolder(context, folder);
          case 'up':
            await SectionFoldersStore.moveFolder(folder.id, -1);
          case 'down':
            await SectionFoldersStore.moveFolder(folder.id, 1);
          case 'move':
            final _FolderDestination destination =
                await _chooseFolderDestination(
                  context,
                  section: folder.section,
                  title: context.tr('Move to…'),
                  allowNew: false,
                  excludeIds: _selfAndDescendants,
                );
            if (destination.chosen) {
              await SectionFoldersStore.update(
                folder.copyWith(
                  parentId: destination.folderId,
                  clearParent: destination.folderId == null,
                ),
              );
            }
          case 'delete':
            await SectionFoldersStore.remove(folder.id);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(value: 'edit', child: Text(context.tr('Edit folder'))),
        PopupMenuItem(
          value: 'up',
          enabled: index > 0,
          child: Text(context.tr('Move up')),
        ),
        PopupMenuItem(
          value: 'down',
          enabled: index < count - 1,
          child: Text(context.tr('Move down')),
        ),
        PopupMenuItem(value: 'move', child: Text(context.tr('Move to…'))),
        PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
      ],
    );
  }
}

/// §572: folder ⋮ for Home tiles (Creator Home Recent
/// Folders / See all), same menu as in the sections:
/// Edit / Move up / Move down / Move to… / Delete, white
/// on the tile strip like Comics/References Home menus.
class SectionFolderMenuButton extends StatelessWidget {
  const SectionFolderMenuButton({
    super.key,
    required this.folder,
    required this.index,
    required this.count,
    required this.allFolders,
  });

  final SectionFolder folder;
  final int index;
  final int count;
  final List<SectionFolder> allFolders;

  @override
  Widget build(BuildContext context) => _SectionFolderMenuButton(
    folder: folder,
    index: index,
    count: count,
    allFolders: allFolders,
    compact: true,
    iconColor: Colors.white,
  );
}

/// Folders of a section, visible in the section itself (§139):
/// a header with create/select actions and a horizontal grid of
/// folder cards (cover + counter), never hidden behind an icon.
class SectionFoldersStrip extends StatelessWidget {
  const SectionFoldersStrip({
    super.key,
    required this.section,
    required this.label,
    this.hideWhenEmpty = false,
  });
  final String section;
  final String label;

  /// Creator All (§140): one strip per category, shown only
  /// for categories that actually have folders.
  final bool hideWhenEmpty;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: SectionFoldersStore.version,
      builder: (context, _, _) => FutureBuilder<List<SectionFolder>>(
        future: SectionFoldersStore.all(),
        builder: (context, snapshot) {
          final List<SectionFolder> all = snapshot.data ?? const [];
          final List<SectionFolder> folders = all
              .where(
                (f) =>
                    f.section == section &&
                    f.parentId == null &&
                    !(nsfwHiddenSwitch.value && f.nsfw),
              )
              .toList();
          if (hideWhenEmpty && folders.isEmpty) {
            return const SizedBox.shrink();
          }
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      hideWhenEmpty ? '$label folders' : 'Folders',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.checklist_outlined),
                      label: Text(context.tr('Select items')),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SectionFoldersPage(
                            section: section,
                            label: label,
                            selectItems: true,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.create_new_folder_outlined),
                      tooltip: context.tr('New folder'),
                      onPressed: () =>
                          createSectionFolder(context, section: section),
                    ),
                    IconButton(
                      icon: const Icon(Icons.folder_open_outlined),
                      tooltip: 'All $label folders',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SectionFoldersPage(
                            section: section,
                            label: label,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (folders.isEmpty)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.tr(
                        'No folders yet. Create one, then select items to move into it.',
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: folders.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (context, i) {
                        final SectionFolder folder = folders[i];
                        return SizedBox(
                          width: 120,
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => SectionFoldersPage(
                                    section: section,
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
                                          const Center(
                                            child: Icon(
                                              Icons.folder_outlined,
                                              size: 40,
                                            ),
                                          )
                                        else
                                          CoverImage(
                                            image: folder.cover!,
                                            interactive: false,
                                          ),
                                        const Positioned(
                                          top: 4,
                                          right: 4,
                                          child: MediaKindBadge(
                                            kind: MediaKind.folder,
                                          ),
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
                                            subfolderCount: all
                                                .where(
                                                  (f) =>
                                                      f.parentId == folder.id,
                                                )
                                                .length,
                                            suffix: folder.nsfw
                                                ? ' · NSFW'
                                                : '',
                                          ),
                                        ),
                                        _SectionFolderMenuButton(
                                          folder: folder,
                                          index: i,
                                          count: folders.length,
                                          allFolders: all,
                                          compact: true,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class SectionFoldersPage extends StatefulWidget {
  const SectionFoldersPage({
    super.key,
    required this.section,
    required this.label,
    this.parentId,
    this.selectItems = false,
    this.moveTargetId,
  });
  final String section;
  final String label;
  final String? parentId;

  /// Multi-select every item of the section to move them into
  /// a folder, another folder or the root (§139).
  final bool selectItems;

  /// Folder the selection is added to directly (the + button
  /// inside an opened folder, §139).
  final String? moveTargetId;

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
  final Set<String> _selected = {};

  /// Resolved source posts for folder/selection tiles (§149),
  /// keyed by folder item id, for the session.
  static final Map<String, Post> _folderPostCache = {};

  @override
  void initState() {
    super.initState();
    if (widget.selectItems) {
      _itemsFuture = _loadAllItems();
    } else if (widget.parentId != null) {
      _itemsFuture = _loadItems();
    }
    SectionFoldersStore.version.addListener(_refreshItems);
    StudioRepository.version.addListener(_refreshItems);
    StudioRepository.notesVersion.addListener(_refreshItems);
    CharacterRepository.version.addListener(_refreshItems);
    ContactRepository.version.addListener(_refreshItems);
    CreatorComicsStore.version.addListener(_refreshItems);
  }

  @override
  void didUpdateWidget(SectionFoldersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section ||
        oldWidget.parentId != widget.parentId) {
      _itemsFuture = widget.selectItems
          ? _loadAllItems()
          : widget.parentId == null
          ? null
          : _loadItems();
    }
  }

  @override
  void dispose() {
    SectionFoldersStore.version.removeListener(_refreshItems);
    StudioRepository.version.removeListener(_refreshItems);
    StudioRepository.notesVersion.removeListener(_refreshItems);
    CharacterRepository.version.removeListener(_refreshItems);
    ContactRepository.version.removeListener(_refreshItems);
    CreatorComicsStore.version.removeListener(_refreshItems);
    super.dispose();
  }

  void _refreshItems() {
    if (!mounted || (widget.parentId == null && !widget.selectItems)) return;
    setState(() {
      _itemsFuture = widget.selectItems ? _loadAllItems() : _loadItems();
    });
  }

  Future<List<_SectionFolderItem>> _loadAllItems() async =>
      (await _resolveAll()).values.where((item) => !item.alias).toList();

  Future<Map<String, _SectionFolderItem>> _resolveAll() async {
    return switch (widget.section) {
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
      'wishlist' => await _wishlistItems(),
      'commissions' ||
      'artworks' ||
      'art-trades' ||
      'fan-arts' ||
      'ych' ||
      'music-video' ||
      'writing' ||
      'crafting' ||
      'photography' ||
      'mixed-media-others' => await _publishedItems(),
      'comics-creator' => await _comicItems('creator'),
      'comics-fiction' => await _comicItems('fiction'),
      _ when widget.section.startsWith('creator-category:') =>
        await _publishedItems(),
      _ => const {},
    };
  }

  Future<List<_SectionFolderItem>> _loadItems() async {
    final SectionFolder? folder = await SectionFoldersStore.byId(
      widget.parentId!,
    );
    if (folder == null || folder.itemIds.isEmpty) return const [];
    final Map<String, _SectionFolderItem> resolved = await _resolveAll();
    return [
      for (final String itemId in folder.itemIds)
        resolved[itemId]?.inFolder(itemId) ??
            _SectionFolderItem(
              id: itemId,
              folderItemId: itemId,
              title: context.tr('Missing item'),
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

  /// §200: Wishlist items in folders — the same item, never
  /// a copy; opening it goes to its link or its edit form.
  Future<Map<String, _SectionFolderItem>> _wishlistItems() async {
    final List<StudioService> items = await _studioRepository.allServices(
      ServiceScope.wishlist,
    );
    return {
      for (final StudioService item in items)
        if (item.id != null)
          '${item.id}': _SectionFolderItem(
            id: '${item.id}',
            title: item.name,
            subtitle: [
              if (item.productTypeLabel.isNotEmpty) item.productTypeLabel,
              if (item.provider.isNotEmpty) item.provider,
              if (item.giftLabel.isNotEmpty) item.giftLabel,
              if (item.nsfw) 'NSFW',
              formatCurrencyAmount(item.price, item.currency),
              item.wishlistStatusLabel,
            ].join(' · '),
            icon: wishlistIconData,
            cover: item.effectiveImages.isEmpty
                ? null
                : CoverImage(
                    image: item.effectiveImages.first,
                    interactive: false,
                  ),
            open: (context) async {
              if (item.nsfw && !await passNsfwGate(context)) return;
              if (!context.mounted) return;
              if (item.link.isEmpty) {
                await showWishlistItemEdit(context, item);
              } else {
                await openInlineLink(context, item.link);
              }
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
                : TemplateImageView(
                    image: template.images.first,
                    repository: _studioRepository,
                  ),
            open: (context) async {
              if (ContentMarks.instance.isElementNsfw(
                    'template:${template.id}',
                  ) &&
                  !await passNsfwGate(context)) {
                return;
              }
              if (!context.mounted) return;
              await showStudioTemplateDetail(
                context,
                template: template,
                repository: _studioRepository,
              );
            },
          ),
    };
  }

  /// Cover of a manual work in a folder/selection tile (§149):
  /// the same image the manual tile itself shows — hover
  /// cover, local file, YouTube thumbnail or thumbnail URL —
  /// never a placeholder when the work has an image.
  Widget? _manualFolderCover(ManualPublishedWork entry) {
    if (entry.cover != null) {
      return CoverImage(image: entry.cover!, interactive: false);
    }
    if (entry.localFile != null && entry.contentType == 'image') {
      return FutureBuilder<File?>(
        future: _studioRepository.localManualFile(entry.localFile!),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return const Center(
              child: Icon(Icons.broken_image_outlined, size: 64),
            );
          }
          return Image.file(
            file,
            fit: BoxFit.cover,
            errorBuilder: (context, _, _) => const Center(
              child: Icon(Icons.broken_image_outlined, size: 64),
            ),
          );
        },
      );
    }
    final String? thumb =
        youtubeThumbnailUrl(entry.url) ??
        ((entry.thumbnailUrl ?? '').trim().isEmpty
            ? null
            : entry.thumbnailUrl!.trim());
    if (thumb == null) return null;
    return Image.network(
      thumb,
      headers: mediaHttpHeaders(thumb),
      fit: BoxFit.cover,
      errorBuilder: (context, _, _) =>
          const Center(child: Icon(Icons.broken_image_outlined, size: 64)),
    );
  }

  Future<Map<String, _SectionFolderItem>> _publishedItems() async {
    final PublishedWorkKind kind = switch (widget.section) {
      'commissions' => PublishedWorkKind.commission,
      'artworks' => PublishedWorkKind.artwork,
      'art-trades' => PublishedWorkKind.artTrade,
      'fan-arts' => PublishedWorkKind.fanArt,
      'ych' => PublishedWorkKind.ych,
      'music-video' => PublishedWorkKind.musicVideo,
      'writing' => PublishedWorkKind.writing,
      'crafting' => PublishedWorkKind.crafting,
      'photography' => PublishedWorkKind.photography,
      'mixed-media-others' => PublishedWorkKind.mixedMediaOthers,
      _ =>
        PublishedWorkKind.fromName(
              widget.section.substring('creator-category:'.length),
            ) ??
            PublishedWorkKind.artwork,
    };
    final List<ManualPublishedWork> entries = await _studioRepository
        .allManualPublished(kind: kind);
    final List<ManualPublishedWork> allManual = await _studioRepository
        .allManualPublished();
    final List<PublishedWorkMark> marks =
        (await _studioRepository.allPublishedMarks())
            .where((mark) => mark.kind == kind)
            .toList();
    final Map<String, String> renamed = await _studioRepository
        .allPublishedTitleOverrides();
    // Dedupe by post/source (§140): when a manual entry of this
    // kind already represents the marked post, the manual item
    // is the folder item and the mark adds no second copy. A
    // manual entry of another kind only lends its title and
    // thumbnail to the marked post's tile.
    ManualPublishedWork? manualFor(
      PublishedWorkMark mark, {
      bool sameKind = false,
    }) {
      for (final ManualPublishedWork entry in sameKind ? entries : allManual) {
        if (entry.postId == mark.postId &&
            publishedPostFolderItemId(entry.host, entry.postId!) ==
                publishedPostFolderItemId(mark.host, mark.postId)) {
          return entry;
        }
      }
      return null;
    }

    // §467: siblings for swipe, filled once resolved posts
    // are known (below); open closures read it at tap time.
    List<CreatorDetailSibling> siblings = const [];
    int siblingIndexOf(String key) {
      final int index = siblings.indexWhere((s) => s.swipeKey == key);
      return index < 0 ? 0 : index;
    }

    _SectionFolderItem manualItem(
      ManualPublishedWork entry, {
      String? id,
      bool alias = false,
    }) => _SectionFolderItem(
      id: id ?? '${entry.id}',
      alias: alias,
      title: entry.title.isEmpty ? 'Untitled' : entry.title,
      subtitle: [
        entry.kind.label,
        if (entry.host.trim().isNotEmpty) entry.host.trim(),
        if (entry.nsfw) 'NSFW',
      ].join(' · '),
      icon: Icons.image_outlined,
      cover: _manualFolderCover(entry),
      open: (context) async {
        if (entry.nsfw && !await passNsfwGate(context)) return;
        if (!context.mounted) return;
        await openCreatorManualDetail(
          context,
          entry: entry,
          repository: _studioRepository,
          siblings: siblings,
          initialIndex: siblingIndexOf(creatorManualItemKey(entry)),
        );
      },
    );

    // §149: a marked source post with no manual entry lending
    // it a thumbnail resolves through the identity on its host
    // — real cover, real title and a tap that opens the post —
    // instead of the placeholder tile that neither loaded nor
    // opened. Posts are cached per host:id for the session.
    final Map<String, Post> resolvedPosts = {};
    final Map<String, Identity> identityByHost = {};
    final List<PublishedWorkMark> unresolved = [
      for (final PublishedWorkMark mark in marks)
        if (manualFor(mark, sameKind: true) == null) mark,
    ];
    if (unresolved.isNotEmpty) {
      try {
        final AppStorage storage = context.read<AppStorage>();
        final ClientFactory factory = context.read<ClientFactory>();
        final IdentityClient identities = context.read<IdentityClient>();
        for (final Identity identity in await identities.all()) {
          identityByHost[publishedHostKey(identity.host)] = identity;
        }
        final Map<String, List<PublishedWorkMark>> byHost = {};
        for (final PublishedWorkMark mark in unresolved) {
          final String key = publishedPostFolderItemId(mark.host, mark.postId);
          final Post? cached = _folderPostCache[key];
          if (cached != null) {
            resolvedPosts[key] = cached;
          } else {
            byHost.putIfAbsent(publishedHostKey(mark.host), () => []).add(mark);
          }
        }
        for (final MapEntry<String, List<PublishedWorkMark>> entry
            in byHost.entries) {
          final Identity? identity = identityByHost[entry.key];
          if (identity == null) continue;
          final (
            TraitsClient traits,
            Client client,
          ) = await createClientForIdentity(
            identity: identity,
            storage: storage,
            factory: factory,
            identities: identities,
          );
          try {
            await Future.wait([
              for (final PublishedWorkMark mark in entry.value)
                () async {
                  try {
                    final Post post = await client.posts.get(id: mark.postId);
                    final String key = publishedPostFolderItemId(
                      mark.host,
                      mark.postId,
                    );
                    resolvedPosts[key] = post;
                    _folderPostCache[key] = post;
                  } on Object {
                    // Honest placeholder below; the tap explains.
                  }
                }(),
            ]);
          } finally {
            client.dispose();
            traits.dispose();
          }
        }
      } on Object {
        // No identity providers (tests) or a dead source: the
        // tiles keep their placeholder and explain on tap.
      }
    }
    siblings = [
      for (final ManualPublishedWork entry in entries)
        CreatorDetailSibling.manual(
          entry: entry,
          repository: _studioRepository,
        ),
      for (final PublishedWorkMark mark in marks)
        if (manualFor(mark, sameKind: true) == null)
          if (resolvedPosts[publishedPostFolderItemId(mark.host, mark.postId)]
              case final Post post)
            CreatorDetailSibling.source(
              host: mark.host,
              post: post,
              repository: _studioRepository,
              kind: kind,
              mark: mark,
              renamedTitle:
                  renamed['${publishedHostKey(mark.host)}:${mark.postId}'],
            )
          else if (manualFor(mark) case final ManualPublishedWork metadata)
            CreatorDetailSibling.manual(
              entry: metadata,
              repository: _studioRepository,
            ),
    ];
    return {
      for (final ManualPublishedWork entry in entries)
        if (entry.id != null) '${entry.id}': manualItem(entry),
      for (final PublishedWorkMark mark in marks)
        if (manualFor(mark, sameKind: true) == null)
          publishedPostFolderItemId(mark.host, mark.postId): () {
            final ManualPublishedWork? metadata = manualFor(mark);
            final String itemKey = publishedPostFolderItemId(
              mark.host,
              mark.postId,
            );
            final Post? post = resolvedPosts[itemKey];
            final String? coverUrl =
                (metadata?.thumbnailUrl ?? '').trim().isNotEmpty
                ? metadata!.thumbnailUrl!.trim()
                : post?.preview ?? post?.sample;
            return _SectionFolderItem(
              id: itemKey,
              // Local rename (§148) wins over the imported
              // name, here inside the folder too.
              title:
                  renamed['${publishedHostKey(mark.host)}:${mark.postId}'] ??
                  ((metadata?.title.trim().isNotEmpty ?? false)
                      ? metadata!.title.trim()
                      : post != null
                      ? publishedPostTitle(post, mark.host)
                      : '#${mark.postId}'),
              subtitle: [
                kind.label,
                mark.host,
                if (mark.nsfw) 'NSFW',
              ].join(' · '),
              icon: Icons.image_outlined,
              cover: coverUrl == null || coverUrl.isEmpty
                  ? null
                  : Image.network(
                      coverUrl,
                      headers: mediaHttpHeaders(coverUrl),
                      fit: BoxFit.cover,
                      errorBuilder: (context, _, _) => const Center(
                        child: Icon(Icons.broken_image_outlined, size: 64),
                      ),
                    ),
              // §149: the tile always opens — the resolved post
              // in the gallery detail, the manual editor when a
              // manual entry lends the metadata, or an honest
              // message when the source could not be read.
              open: (context) async {
                if (mark.nsfw && !await passNsfwGate(context)) return;
                if (!context.mounted) return;
                if (post != null) {
                  final Identity? identity =
                      identityByHost[publishedHostKey(mark.host)];
                  if (identity == null) {
                    await openCreatorSourceDetail(
                      context,
                      host: mark.host,
                      post: post,
                      kind: kind,
                      mark: mark,
                      repository: _studioRepository,
                      siblings: siblings,
                      initialIndex: siblingIndexOf(
                        creatorSourceItemKey(mark.host, mark.postId),
                      ),
                    );
                    return;
                  }
                  final (
                    TraitsClient traits,
                    Client client,
                  ) = await createClientForIdentity(
                    identity: identity,
                    storage: context.read<AppStorage>(),
                    factory: context.read<ClientFactory>(),
                    identities: context.read<IdentityClient>(),
                  );
                  try {
                    if (!context.mounted) return;
                    await openCreatorSourceDetail(
                      context,
                      host: mark.host,
                      post: post,
                      kind: kind,
                      mark: mark,
                      repository: _studioRepository,
                      clientOverride: client,
                      renamedTitle:
                          renamed['${publishedHostKey(mark.host)}:${mark.postId}'],
                      siblings: siblings,
                      initialIndex: siblingIndexOf(
                        creatorSourceItemKey(mark.host, mark.postId),
                      ),
                    );
                  } finally {
                    client.dispose();
                    traits.dispose();
                  }
                  return;
                }
                if (metadata != null) {
                  await openCreatorManualDetail(
                    context,
                    entry: metadata,
                    repository: _studioRepository,
                    siblings: siblings,
                    initialIndex: siblingIndexOf(
                      creatorManualItemKey(metadata),
                    ),
                  );
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Could not load post #${mark.postId} from '
                      '${mark.host}. Check that source account and '
                      'try again.',
                    ),
                  ),
                );
              },
            );
          }(),
      // A folder assigned by post id before the manual entry
      // existed still resolves to that entry (§140).
      for (final PublishedWorkMark mark in marks)
        if (manualFor(mark, sameKind: true)
            case final ManualPublishedWork entry)
          publishedPostFolderItemId(mark.host, mark.postId): manualItem(
            entry,
            id: publishedPostFolderItemId(mark.host, mark.postId),
            alias: true,
          ),
    };
  }

  /// Comics of one scope as folder items (§140): Comics
  /// Creator/Fiction had posters but no visible folders and no
  /// way to send a comic to one.
  Future<Map<String, _SectionFolderItem>> _comicItems(String scope) async {
    final List<CreatorComic> comics = await CreatorComicsStore.all(
      scope: scope,
    );
    return {
      for (final CreatorComic comic in comics)
        comic.id: _SectionFolderItem(
          id: comic.id,
          title: comic.title.isEmpty ? 'Untitled' : comic.title,
          subtitle: [
            '${comic.pageCount} pages',
            if (comic.chapters.isNotEmpty) '${comic.chapters.length} chapters',
            if (comic.nsfw) 'NSFW',
            if (comic.ai) 'AI',
          ].join(' · '),
          icon: Icons.auto_stories_outlined,
          cover: comic.cover == null
              ? null
              : CoverImage(image: comic.cover!, interactive: false),
          open: (context) async {
            if (comic.nsfw && !await passNsfwGate(context)) return;
            if (!context.mounted) return;
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CreatorComicReaderPage(comic: comic),
              ),
            );
          },
        ),
    };
  }

  Future<void> _create() => createSectionFolder(
    context,
    section: widget.section,
    parentId: widget.parentId,
  );

  Widget _folderCard(
    BuildContext context,
    SectionFolder folder,
    List<SectionFolder> allFolders, {
    required int index,
    required int count,
  }) {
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
                    top: 4,
                    right: 4,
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
                  _SectionFolderMenuButton(
                    folder: folder,
                    index: index,
                    count: count,
                    allFolders: allFolders,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemCard(
    BuildContext context,
    _SectionFolderItem item, {
    bool selectable = false,
    int index = 0,
    int count = 1,
  }) {
    final bool selected = _selected.contains(item.id);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: selected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 3,
              ),
            )
          : null,
      child: InkWell(
        onTap: selectable
            ? () => setState(() {
                if (selected) {
                  _selected.remove(item.id);
                } else {
                  _selected.add(item.id);
                }
              })
            : item.open == null
            ? null
            : () async {
                await item.open!(context);
                _refreshItems();
              },
        onLongPress: selectable
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SectionFoldersPage(
                    section: widget.section,
                    label: widget.label,
                    selectItems: true,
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
                  if (item.cover == null)
                    Center(child: Icon(item.icon, size: 64))
                  else
                    item.cover!,
                  if (selectable)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                    ),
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
                  if (selectable)
                    SectionFolderItemMenuButton(
                      section: widget.section,
                      label: widget.label,
                      itemId: item.id,
                      compact: true,
                      onOpen: item.open,
                    )
                  else
                    PopupMenuButton<String>(
                      tooltip: context.tr('Organize item'),
                      onSelected: (value) => _itemAction(item, value),
                      itemBuilder: (context) => [
                        if (item.open != null)
                          PopupMenuItem(
                            value: 'open',
                            child: Text(context.tr('Open')),
                          ),
                        PopupMenuItem(
                          value: 'up',
                          enabled: index > 0,
                          child: Text(context.tr('Move up')),
                        ),
                        PopupMenuItem(
                          value: 'down',
                          enabled: index < count - 1,
                          child: Text(context.tr('Move down')),
                        ),
                        PopupMenuItem(
                          value: 'move',
                          child: Text(context.tr('Move to…')),
                        ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text(context.tr('Remove')),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Comics page tools inside a folder (§140): Move up /
  /// Move down reorder the stored folder order, Move to…
  /// files the same item elsewhere, Remove takes it out of
  /// the folder without deleting it.
  Future<void> _itemAction(_SectionFolderItem item, String value) async {
    final String itemId = item.folderItemId ?? item.id;
    switch (value) {
      case 'open':
        await item.open?.call(context);
        _refreshItems();
      case 'up':
        await SectionFoldersStore.moveItemInFolder(
          folderId: widget.parentId!,
          itemId: itemId,
          delta: -1,
        );
      case 'down':
        await SectionFoldersStore.moveItemInFolder(
          folderId: widget.parentId!,
          itemId: itemId,
          delta: 1,
        );
      case 'move':
        await moveSectionItemToFolder(
          context,
          section: widget.section,
          label: widget.label,
          itemId: itemId,
        );
      case 'remove':
        await removeSectionItemFromFolder(
          section: widget.section,
          itemId: itemId,
        );
    }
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

  Future<void> _addSelectedToTarget() async {
    await SectionFoldersStore.assignItems(
      section: widget.section,
      itemIds: _selected,
      folderId: widget.moveTargetId,
    );
    if (!mounted) return;
    final int count = _selected.length;
    setState(_selected.clear);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Added $count items.')));
    Navigator.of(context).pop();
  }

  Future<void> _moveSelected() async {
    final _FolderDestination destination = await _chooseFolderDestination(
      context,
      section: widget.section,
      title: 'Move ${_selected.length} items to',
    );
    if (!destination.chosen || !mounted) return;
    await SectionFoldersStore.assignItems(
      section: widget.section,
      itemIds: _selected,
      folderId: destination.folderId,
    );
    if (!mounted) return;
    final int count = _selected.length;
    setState(_selected.clear);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Moved $count items.')));
  }

  Widget _buildSelectItems(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(
          _selected.isEmpty
              ? 'Select ${widget.label} items'
              : '${_selected.length} selected',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: context.tr('New folder'),
            onPressed: _create,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      body: FutureBuilder<List<_SectionFolderItem>>(
        future: _itemsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final List<_SectionFolderItem> items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return Center(
              child: Text(context.tr('No items in this section yet.')),
            );
          }
          return ListView(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Text(
                  context.tr(
                    'Tap items to select them, then move them to a folder or the root.',
                  ),
                ),
              ),
              _grid([
                for (final _SectionFolderItem item in items)
                  _itemCard(context, item, selectable: true),
              ]),
            ],
          );
        },
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    if (widget.moveTargetId != null) ...[
                      Expanded(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.add),
                          label: Text(
                            'Add ${_selected.length} items to folder',
                          ),
                          onPressed: _addSelectedToTarget,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.drive_file_move_outlined),
                        label: Text('Move ${_selected.length} items to…'),
                        onPressed: _moveSelected,
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.selectItems) return _buildSelectItems(context);
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(
          widget.parentId == null ? '${widget.label} folders' : widget.label,
        ),
        actions: [
          if (widget.parentId != null)
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('Add items to this folder'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SectionFoldersPage(
                    section: widget.section,
                    label: widget.label,
                    selectItems: true,
                    moveTargetId: widget.parentId,
                  ),
                ),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: context.tr('New folder'),
            onPressed: _create,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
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
                return Center(
                  child: Text(
                    context.tr('No folders yet. Create one with + folder.'),
                  ),
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: customGridDelegate(
                  context,
                  aspectRatio: 0.72,
                  spacing: 12,
                ),
                itemCount: folders.length,
                itemBuilder: (context, i) => _folderCard(
                  context,
                  folders[i],
                  allFolders,
                  index: i,
                  count: folders.length,
                ),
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
                  return Center(
                    child: Text(
                      context.tr(
                        'This folder is empty. Tap + to choose items from the section, or create a subfolder.',
                      ),
                    ),
                  );
                }
                return ListView(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: Text(
                        context.tr('Items'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (itemSnapshot.hasError)
                      Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(context.tr('Failed to load folder items.')),
                      )
                    else if (items.isEmpty)
                      Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          context.tr('No items assigned to this folder.'),
                        ),
                      )
                    else
                      _grid([
                        for (int i = 0; i < items.length; i++)
                          _itemCard(
                            context,
                            items[i],
                            index: i,
                            count: items.length,
                          ),
                      ]),
                    if (folders.isNotEmpty) ...[
                      Padding(
                        padding: EdgeInsets.fromLTRB(12, 12, 12, 0),
                        child: Text(
                          context.tr('Subfolders'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      _grid([
                        for (int i = 0; i < folders.length; i++)
                          _folderCard(
                            context,
                            folders[i],
                            allFolders,
                            index: i,
                            count: folders.length,
                          ),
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
    this.alias = false,
    this.folderItemId,
  });

  final String id;

  /// Id stored in the opened folder when it differs from
  /// [id] (§140 alias: folder assigned by post id, manual
  /// entry represents it). Organization acts on this id.
  final String? folderItemId;

  _SectionFolderItem inFolder(String assignmentId) => _SectionFolderItem(
    id: id,
    title: title,
    subtitle: subtitle,
    icon: icon,
    cover: cover,
    open: open,
    alias: alias,
    folderItemId: assignmentId,
  );

  /// Resolution alias of another item (§140: a folder assigned
  /// by post id whose manual entry now represents it). Aliases
  /// resolve inside folders but never list as a second item.
  final bool alias;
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
                label: Text(context.tr('Cover: file / URL / post')),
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
                  tooltip: context.tr('Clear cover'),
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
        child: Text(context.tr('Cancel')),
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
          child: ListTile(
            leading: Icon(Icons.home_outlined),
            title: Text(context.tr('Root (no folder)')),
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
