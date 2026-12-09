import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A user folder grouping items of one section (References,
/// Materials, Characters, Stories/Fanfics, Lore/Wiki). Folders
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
    this.coverUrl,
    this.nsfw = false,
    this.itemIds = const [],
  });

  factory SectionFolder.fromJson(Map<String, dynamic> json) => SectionFolder(
    id: json['id'] as String? ?? '',
    section: json['section'] as String? ?? '',
    title: json['title'] as String? ?? 'Folder',
    parentId: json['parentId'] as String?,
    coverUrl: json['coverUrl'] as String?,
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
  final String? coverUrl;
  final bool nsfw;
  final List<String> itemIds;

  SectionFolder copyWith({List<String>? itemIds}) => SectionFolder(
    id: id,
    section: section,
    title: title,
    parentId: parentId,
    coverUrl: coverUrl,
    nsfw: nsfw,
    itemIds: itemIds ?? this.itemIds,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'section': section,
    'title': title,
    if (parentId != null) 'parentId': parentId,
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

  static Future<void> remove(String id) async {
    final List<SectionFolder> list = await all();
    // Children move up to the removed folder's parent.
    final String? parent = list.where((f) => f.id == id).firstOrNull?.parentId;
    for (int i = 0; i < list.length; i++) {
      if (list[i].parentId == id) {
        list[i] = SectionFolder(
          id: list[i].id,
          section: list[i].section,
          title: list[i].title,
          parentId: parent,
          coverUrl: list[i].coverUrl,
          nsfw: list[i].nsfw,
          itemIds: list[i].itemIds,
        );
      }
    }
    list.removeWhere((f) => f.id == id);
    await _save();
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
  Future<void> _create() async {
    final TextEditingController title = TextEditingController();
    final TextEditingController cover = TextEditingController();
    bool nsfw = false;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(widget.parentId == null ? 'New folder' : 'New subfolder'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Title *'),
              ),
              TextField(
                controller: cover,
                decoration: const InputDecoration(
                  labelText: 'Cover image URL (optional)',
                ),
              ),
              CheckboxListTile(
                title: const Text('NSFW'),
                value: nsfw,
                onChanged: (v) => setState(() => nsfw = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    await SectionFoldersStore.add(
      SectionFolder(
        id: 'folder-${DateTime.now().microsecondsSinceEpoch}',
        section: widget.section,
        title: title.text.trim(),
        parentId: widget.parentId,
        coverUrl: cover.text.trim().isEmpty ? null : cover.text.trim(),
        nsfw: nsfw,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text('${widget.label} folders'),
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
            final List<SectionFolder> folders = (snapshot.data ?? const [])
                .where(
                  (f) =>
                      f.section == widget.section &&
                      f.parentId == widget.parentId &&
                      !(nsfwHiddenSwitch.value && f.nsfw),
                )
                .toList();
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
              itemBuilder: (context, i) {
                final SectionFolder folder = folders[i];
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
                              folder.coverUrl == null
                                  ? const Center(
                                      child: Icon(
                                        Icons.folder_outlined,
                                        size: 64,
                                      ),
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: folder.coverUrl!,
                                      fit: BoxFit.cover,
                                      width: double.infinity,
                                      errorWidget: (_, _, _) => const Center(
                                        child: Icon(
                                          Icons.folder_outlined,
                                          size: 64,
                                        ),
                                      ),
                                    ),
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
                                child: Text(
                                  '${folder.title}\n'
                                  '${folder.itemIds.length} files · '
                                  '${(snapshot.data ?? const []).where((f) => f.parentId == folder.id).length} subfolders'
                                  '${folder.nsfw ? ' · NSFW' : ''}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Delete folder',
                                onPressed: () =>
                                    SectionFoldersStore.remove(folder.id),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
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
}) async {
  final List<SectionFolder> folders = (await SectionFoldersStore.all())
      .where((f) => f.section == section)
      .toList();
  if (folders.isEmpty || !context.mounted) return;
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
  if (folderId == null || folderId.isEmpty) return;
  final List<SectionFolder> list = await SectionFoldersStore.all();
  for (int i = 0; i < list.length; i++) {
    if (list[i].id == folderId && !list[i].itemIds.contains(itemId)) {
      list[i] = list[i].copyWith(itemIds: [...list[i].itemIds, itemId]);
    }
  }
  await SectionFoldersStore._save();
}
