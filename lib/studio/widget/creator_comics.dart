import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Creator Comics: manual local pools (title, cover, ordered
/// pages, NSFW/AI), plus imported existing pools/posts.
/// Stored locally only, deduped by [CreatorComic.sourceKey].
class CreatorComicPage {
  const CreatorComicPage({required this.title, this.imageUrl, this.postUrl});
  final String title;
  final String? imageUrl;
  final String? postUrl;
  Map<String, dynamic> toJson() => {
    'title': title,
    'imageUrl': imageUrl,
    'postUrl': postUrl,
  };
  factory CreatorComicPage.fromJson(Map<String, dynamic> j) => CreatorComicPage(
    title: '${j['title'] ?? ''}',
    imageUrl: j['imageUrl'] as String?,
    postUrl: j['postUrl'] as String?,
  );
}

class CreatorComic {
  const CreatorComic({
    required this.id,
    required this.title,
    this.coverUrl,
    this.pages = const [],
    this.nsfw = false,
    this.ai = false,
    this.sourceKey,
    this.parentId,
    this.childIds = const [],
  });
  final String id;
  final String title;
  final String? coverUrl;
  final List<CreatorComicPage> pages;
  final bool nsfw;
  final bool ai;
  final String? sourceKey;
  final String? parentId;
  final List<String> childIds;
  CreatorComic copyWith({
    List<CreatorComicPage>? pages,
    bool? nsfw,
    bool? ai,
    String? parentId,
    bool clearParent = false,
    List<String>? childIds,
  }) => CreatorComic(
    id: id,
    title: title,
    coverUrl: coverUrl,
    pages: pages ?? this.pages,
    nsfw: nsfw ?? this.nsfw,
    ai: ai ?? this.ai,
    sourceKey: sourceKey,
    parentId: clearParent ? null : (parentId ?? this.parentId),
    childIds: childIds ?? this.childIds,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'pages': pages.map((p) => p.toJson()).toList(),
    'nsfw': nsfw,
    'ai': ai,
    'sourceKey': sourceKey,
    'parentId': parentId,
    'childIds': childIds,
  };
  factory CreatorComic.fromJson(Map<String, dynamic> j) => CreatorComic(
    id: '${j['id']}',
    title: '${j['title'] ?? ''}',
    coverUrl: j['coverUrl'] as String?,
    pages: [
      for (final Object? p in (j['pages'] as List? ?? const []))
        if (p is Map) CreatorComicPage.fromJson(p.cast<String, dynamic>()),
    ],
    nsfw: j['nsfw'] == true,
    ai: j['ai'] == true,
    sourceKey: j['sourceKey'] as String?,
    parentId: j['parentId'] as String?,
    childIds: [
      for (final Object? e in (j['childIds'] as List? ?? const [])) '$e',
    ],
  );
}

class CreatorComicsStore {
  static final ValueNotifier<int> version = ValueNotifier<int>(0);
  static List<CreatorComic>? _cache;
  static Future<List<CreatorComic>> all() async {
    if (_cache != null) return _cache!;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('creatorComics.v1');
      _cache = raw == null
          ? []
          : [
              for (final Object? e in jsonDecode(raw) as List)
                if (e is Map) CreatorComic.fromJson(e.cast<String, dynamic>()),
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
        'creatorComics.v1',
        jsonEncode(_cache!.map((c) => c.toJson()).toList()),
      );
    } on Object {}
    version.value++;
  }

  /// Adds unless [CreatorComic.sourceKey] already exists.
  /// Returns true when added.
  static Future<bool> add(CreatorComic comic) async {
    final List<CreatorComic> list = await all();
    if (comic.sourceKey != null &&
        list.any((c) => c.sourceKey == comic.sourceKey)) {
      return false;
    }
    list.add(comic);
    await _save();
    return true;
  }

  static Future<void> update(CreatorComic comic) async {
    final List<CreatorComic> list = await all();
    final int i = list.indexWhere((c) => c.id == comic.id);
    if (i >= 0) list[i] = comic;
    await _save();
  }

  static bool wouldCycle(
    List<CreatorComic> all,
    String comicId,
    String? parentId,
  ) {
    if (parentId == null) return false;
    if (parentId == comicId) return true;
    final Map<String, CreatorComic> byId = {for (final c in all) c.id: c};
    String? cur = parentId;
    final Set<String> seen = {};
    while (cur != null && seen.add(cur)) {
      if (cur == comicId) return true;
      cur = byId[cur]?.parentId;
    }
    return false;
  }

  static Future<bool> setRelations(
    CreatorComic comic, {
    String? parentId,
    required List<String> childIds,
  }) async {
    final List<CreatorComic> list = await all();
    if (wouldCycle(list, comic.id, parentId)) return false;
    if (childIds.contains(comic.id)) return false;
    for (final String child in childIds) {
      if (wouldCycle(list, child, comic.id)) return false;
    }
    await update(
      comic.copyWith(
        parentId: parentId,
        clearParent: parentId == null,
        childIds: childIds,
      ),
    );
    return true;
  }

  static Future<void> remove(String id) async {
    (await all()).removeWhere((c) => c.id == id);
    await _save();
  }
}

class CreatorComicsPage extends StatefulWidget {
  const CreatorComicsPage({super.key});
  @override
  State<CreatorComicsPage> createState() => _CreatorComicsPageState();
}

class _CreatorComicsPageState extends State<CreatorComicsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: const Text('Comics'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'New comic',
            onPressed: () => _create(context),
          ),
          IconButton(
            icon: const Icon(Icons.download_outlined),
            tooltip: 'Import pool',
            onPressed: () => _import(context),
          ),
        ],
      ),
      drawer: const RouterDrawer(),
      body: ValueListenableBuilder<int>(
        valueListenable: CreatorComicsStore.version,
        builder: (context, _, _) => FutureBuilder<List<CreatorComic>>(
          future: CreatorComicsStore.all(),
          builder: (context, snapshot) {
            final List<CreatorComic> comics = (snapshot.data ?? const [])
                .where(
                  (c) =>
                      !(nsfwHiddenSwitch.value && c.nsfw) &&
                      !(aiHiddenSwitch.value && c.ai),
                )
                .toList();
            if (comics.isEmpty) {
              return const Center(child: Text('No comics yet'));
            }
            return GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                childAspectRatio: 0.72,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: comics.length,
              itemBuilder: (context, i) {
                final CreatorComic comic = comics[i];
                final String? cover =
                    comic.coverUrl ?? comic.pages.firstOrNull?.imageUrl;
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CreatorComicReaderPage(comic: comic),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: cover == null
                              ? const Center(child: Icon(Icons.auto_stories))
                              : Image.network(cover, fit: BoxFit.cover),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            '${comic.title}\n${comic.pages.length} pages'
                            '${comic.nsfw ? ' · NSFW' : ''}'
                            '${comic.ai ? ' · AI' : ''}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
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

  Future<void> _create(BuildContext context) async {
    final TextEditingController title = TextEditingController();
    final TextEditingController cover = TextEditingController();
    final TextEditingController pages = TextEditingController();
    bool nsfw = false;
    bool ai = false;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('New comic'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: 'Title *'),
                ),
                TextField(
                  controller: cover,
                  decoration: const InputDecoration(labelText: 'Cover URL'),
                ),
                TextField(
                  controller: pages,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Page image URLs (one per line)',
                  ),
                ),
                CheckboxListTile(
                  title: const Text('NSFW'),
                  value: nsfw,
                  onChanged: (v) => setState(() => nsfw = v ?? false),
                ),
                CheckboxListTile(
                  title: const Text('AI Content'),
                  value: ai,
                  onChanged: (v) => setState(() => ai = v ?? false),
                ),
              ],
            ),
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
    final List<String> urls = pages.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    await CreatorComicsStore.add(
      CreatorComic(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        title: title.text.trim(),
        coverUrl: cover.text.trim().isEmpty ? null : cover.text.trim(),
        pages: [
          for (int i = 0; i < urls.length; i++)
            CreatorComicPage(title: 'Page ${i + 1}', imageUrl: urls[i]),
        ],
        nsfw: nsfw,
        ai: ai,
      ),
    );
  }

  Future<void> _import(BuildContext context) async {
    final TextEditingController url = TextEditingController();
    final TextEditingController title = TextEditingController();
    bool nsfw = false;
    bool ai = false;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Import pool'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              TextField(
                controller: url,
                decoration: const InputDecoration(
                  labelText: 'Pool / comic URL',
                ),
              ),
              CheckboxListTile(
                title: const Text('NSFW'),
                value: nsfw,
                onChanged: (v) => setState(() => nsfw = v ?? false),
              ),
              CheckboxListTile(
                title: const Text('AI Content'),
                value: ai,
                onChanged: (v) => setState(() => ai = v ?? false),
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
              child: const Text('Import'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || url.text.trim().isEmpty) return;
    final String link = url.text.trim();
    final bool added = await CreatorComicsStore.add(
      CreatorComic(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        title: title.text.trim().isEmpty ? link : title.text.trim(),
        pages: [CreatorComicPage(title: 'Pool', postUrl: link)],
        nsfw: nsfw,
        ai: ai,
        sourceKey: 'url:$link',
      ),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(added ? 'Imported to Comics' : 'Already in Comics'),
        ),
      );
    }
  }
}

class CreatorComicReaderPage extends StatefulWidget {
  const CreatorComicReaderPage({super.key, required this.comic});
  final CreatorComic comic;
  @override
  State<CreatorComicReaderPage> createState() => _CreatorComicReaderPageState();
}

class _CreatorComicReaderPageState extends State<CreatorComicReaderPage> {
  late CreatorComic _comic = widget.comic;
  bool _reader = true;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_comic.title),
        actions: [
          IconButton(
            icon: Icon(_reader ? Icons.grid_view : Icons.auto_stories),
            tooltip: _reader ? 'Grid' : 'Pool reader',
            onPressed: () => setState(() => _reader = !_reader),
          ),
          IconButton(
            icon: const Icon(Icons.account_tree_outlined),
            tooltip: 'Parent / Children',
            onPressed: () => _editRelations(context),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete comic',
            onPressed: () async {
              await CreatorComicsStore.remove(_comic.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          FutureBuilder<List<CreatorComic>>(
            future: CreatorComicsStore.all(),
            builder: (context, snapshot) {
              final List<CreatorComic> all = snapshot.data ?? const [];
              final CreatorComic? parent = all
                  .where((c) => c.id == _comic.parentId)
                  .firstOrNull;
              final List<CreatorComic> children = [
                for (final String id in _comic.childIds)
                  ...all.where((c) => c.id == id),
                ...all.where(
                  (c) =>
                      c.parentId == _comic.id &&
                      !_comic.childIds.contains(c.id),
                ),
              ];
              if (parent == null && children.isEmpty)
                return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (parent != null)
                    ListTile(
                      leading: const Icon(Icons.arrow_upward),
                      title: const Text('Parent'),
                      subtitle: Text(parent.title),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CreatorComicReaderPage(comic: parent),
                        ),
                      ),
                    ),
                  for (final CreatorComic child in children)
                    ListTile(
                      leading: const Icon(Icons.arrow_downward),
                      title: const Text('Child'),
                      subtitle: Text(child.title),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => CreatorComicReaderPage(comic: child),
                        ),
                      ),
                    ),
                  const Divider(),
                ],
              );
            },
          ),
          Expanded(
            child: _reader
                ? ListView.builder(
                    itemCount: _comic.pages.length,
                    itemBuilder: (context, i) => _pageTile(i, large: true),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          childAspectRatio: 0.8,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: _comic.pages.length,
                    itemBuilder: (context, i) => _pageTile(i, large: false),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _pageTile(int i, {required bool large}) {
    final CreatorComicPage page = _comic.pages[i];
    return Column(
      children: [
        if (page.imageUrl != null)
          Image.network(
            page.imageUrl!,
            fit: large ? BoxFit.contain : BoxFit.cover,
          )
        else
          ListTile(
            leading: const Icon(Icons.auto_stories),
            title: Text(page.title),
            subtitle: Text(page.postUrl ?? ''),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_upward),
              tooltip: 'Move page up',
              onPressed: i == 0 ? null : () => _move(i, -1),
            ),
            Text('${i + 1} / ${_comic.pages.length}'),
            IconButton(
              icon: const Icon(Icons.arrow_downward),
              tooltip: 'Move page down',
              onPressed: i == _comic.pages.length - 1
                  ? null
                  : () => _move(i, 1),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _editRelations(BuildContext context) async {
    final List<CreatorComic> all = await CreatorComicsStore.all();
    if (!context.mounted) return;
    String? parentId = _comic.parentId;
    final Set<String> childIds = {..._comic.childIds};
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Parent / Children'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Parent comic'),
                DropdownButton<String?>(
                  value: parentId,
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(value: null, child: Text('None')),
                    for (final CreatorComic c in all)
                      if (c.id != _comic.id &&
                          !CreatorComicsStore.wouldCycle(all, _comic.id, c.id))
                        DropdownMenuItem(value: c.id, child: Text(c.title)),
                  ],
                  onChanged: (v) => setState(() => parentId = v),
                ),
                const SizedBox(height: 12),
                const Text('Child comics'),
                for (final CreatorComic c in all)
                  if (c.id != _comic.id)
                    CheckboxListTile(
                      title: Text(c.title),
                      value: childIds.contains(c.id),
                      onChanged:
                          CreatorComicsStore.wouldCycle(all, c.id, _comic.id)
                          ? null
                          : (v) => setState(() {
                              if (v ?? false) {
                                childIds.add(c.id);
                              } else {
                                childIds.remove(c.id);
                              }
                            }),
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final bool saved = await CreatorComicsStore.setRelations(
      _comic,
      parentId: parentId,
      childIds: childIds.toList(),
    );
    if (!saved && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That would create a cycle')),
      );
      return;
    }
    final List<CreatorComic> refreshed = await CreatorComicsStore.all();
    if (mounted) {
      setState(() {
        _comic =
            refreshed.where((c) => c.id == _comic.id).firstOrNull ?? _comic;
      });
    }
  }

  Future<void> _move(int i, int delta) async {
    final List<CreatorComicPage> pages = [..._comic.pages];
    final CreatorComicPage page = pages.removeAt(i);
    pages.insert(i + delta, page);
    setState(() => _comic = _comic.copyWith(pages: pages));
    await CreatorComicsStore.update(_comic);
  }
}
