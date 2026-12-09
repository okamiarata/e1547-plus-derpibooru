import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/widget/cover_image.dart';
import 'package:e1547/studio/widget/manual_editor.dart';
import 'package:e1547/studio/widget/materials.dart'
    show studioImagePickerExtensions;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// Creator Comics: a comic is a folder of posts/pages of the
/// same comic. Pages come from a local file, a direct image
/// URL, or a source post link; the cover/hover likewise.
/// Chapters are nested subfolders, each with its own cover,
/// title, NSFW/AI marks, pages and subchapters. Stored
/// locally only, deduped by [CreatorComic.sourceKey]. The
/// JSON is a superset of the v1 shape, so existing comics
/// migrate in place without losing pages or relations.
class CreatorComicPage {
  const CreatorComicPage({
    required this.title,
    this.imageUrl,
    this.postUrl,
    this.fileName,
    this.manualWorkId,
  });
  final String title;
  final String? imageUrl;
  final String? postUrl;

  /// Stored local file name (notes folder), from the picker.
  final String? fileName;

  /// Linked Creator manual work (Commission / Artwork / YCH /
  /// Art Trade / Fan Art metadata), if filled in. The page and
  /// the work are the same image; editing either reflects in
  /// both, and the link never duplicates the page.
  final int? manualWorkId;

  CreatorComicPage copyWith({
    String? title,
    String? imageUrl,
    String? postUrl,
    String? fileName,
    int? manualWorkId,
    bool clearManualWork = false,
  }) => CreatorComicPage(
    title: title ?? this.title,
    imageUrl: imageUrl ?? this.imageUrl,
    postUrl: postUrl ?? this.postUrl,
    fileName: fileName ?? this.fileName,
    manualWorkId: clearManualWork ? null : (manualWorkId ?? this.manualWorkId),
  );

  NoteImage? get image => fileName != null
      ? NoteImage.file(fileName!)
      : imageUrl != null
      ? NoteImage.url(imageUrl!)
      : postUrl != null
      ? NoteImage.post(postUrl!)
      : null;

  Map<String, dynamic> toJson() => {
    'title': title,
    'imageUrl': imageUrl,
    'postUrl': postUrl,
    'fileName': fileName,
    'manualWorkId': manualWorkId,
  };
  factory CreatorComicPage.fromJson(Map<String, dynamic> j) => CreatorComicPage(
    title: '${j['title'] ?? ''}',
    imageUrl: j['imageUrl'] as String?,
    postUrl: j['postUrl'] as String?,
    fileName: j['fileName'] as String?,
    manualWorkId: (j['manualWorkId'] as num?)?.toInt(),
  );
}

/// One chapter: a nested subfolder of a comic (or of another
/// chapter), with cover/hover, title, NSFW/AI, ordered pages
/// and ordered subchapters.
class CreatorComicChapter {
  const CreatorComicChapter({
    required this.id,
    required this.title,
    this.coverUrl,
    this.coverPostUrl,
    this.coverFileName,
    this.pages = const [],
    this.children = const [],
    this.nsfw = false,
    this.ai = false,
  });
  final String id;
  final String title;
  final String? coverUrl;
  final String? coverPostUrl;
  final String? coverFileName;
  final List<CreatorComicPage> pages;
  final List<CreatorComicChapter> children;
  final bool nsfw;
  final bool ai;

  NoteImage? get cover => coverFileName != null
      ? NoteImage.file(coverFileName!)
      : coverUrl != null
      ? NoteImage.url(coverUrl!)
      : coverPostUrl != null
      ? NoteImage.post(coverPostUrl!)
      : pages.firstOrNull?.image ?? children.firstOrNull?.cover;

  int get pageCount =>
      pages.length + children.fold(0, (sum, child) => sum + child.pageCount);

  CreatorComicChapter copyWith({
    String? title,
    String? coverUrl,
    String? coverPostUrl,
    String? coverFileName,
    bool clearCover = false,
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? children,
    bool? nsfw,
    bool? ai,
  }) => CreatorComicChapter(
    id: id,
    title: title ?? this.title,
    coverUrl: clearCover ? coverUrl : (coverUrl ?? this.coverUrl),
    coverPostUrl: clearCover
        ? coverPostUrl
        : (coverPostUrl ?? this.coverPostUrl),
    coverFileName: clearCover
        ? coverFileName
        : (coverFileName ?? this.coverFileName),
    pages: pages ?? this.pages,
    children: children ?? this.children,
    nsfw: nsfw ?? this.nsfw,
    ai: ai ?? this.ai,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'coverUrl': coverUrl,
    'coverPostUrl': coverPostUrl,
    'coverFileName': coverFileName,
    'pages': pages.map((p) => p.toJson()).toList(),
    'children': children.map((c) => c.toJson()).toList(),
    'nsfw': nsfw,
    'ai': ai,
  };
  factory CreatorComicChapter.fromJson(Map<String, dynamic> j) =>
      CreatorComicChapter(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        coverUrl: j['coverUrl'] as String?,
        coverPostUrl: j['coverPostUrl'] as String?,
        coverFileName: j['coverFileName'] as String?,
        pages: [
          for (final Object? p in (j['pages'] as List? ?? const []))
            if (p is Map) CreatorComicPage.fromJson(p.cast<String, dynamic>()),
        ],
        children: [
          for (final Object? c in (j['children'] as List? ?? const []))
            if (c is Map)
              CreatorComicChapter.fromJson(c.cast<String, dynamic>()),
        ],
        nsfw: j['nsfw'] == true,
        ai: j['ai'] == true,
      );
}

class CreatorComic {
  const CreatorComic({
    required this.id,
    required this.title,
    this.coverUrl,
    this.coverPostUrl,
    this.coverFileName,
    this.pages = const [],
    this.chapters = const [],
    this.nsfw = false,
    this.ai = false,
    this.sourceKey,
    this.parentId,
    this.childIds = const [],
  });
  final String id;
  final String title;
  final String? coverUrl;
  final String? coverPostUrl;
  final String? coverFileName;
  final List<CreatorComicPage> pages;
  final List<CreatorComicChapter> chapters;
  final bool nsfw;
  final bool ai;
  final String? sourceKey;
  final String? parentId;
  final List<String> childIds;

  NoteImage? get cover => coverFileName != null
      ? NoteImage.file(coverFileName!)
      : coverUrl != null
      ? NoteImage.url(coverUrl!)
      : coverPostUrl != null
      ? NoteImage.post(coverPostUrl!)
      : pages.firstOrNull?.image ?? chapters.firstOrNull?.cover;

  int get pageCount =>
      pages.length +
      chapters.fold(0, (sum, chapter) => sum + chapter.pageCount);

  CreatorComic copyWith({
    String? title,
    String? coverUrl,
    String? coverPostUrl,
    String? coverFileName,
    bool clearCover = false,
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? chapters,
    bool? nsfw,
    bool? ai,
    String? parentId,
    bool clearParent = false,
    List<String>? childIds,
  }) => CreatorComic(
    id: id,
    title: title ?? this.title,
    coverUrl: clearCover ? coverUrl : (coverUrl ?? this.coverUrl),
    coverPostUrl: clearCover
        ? coverPostUrl
        : (coverPostUrl ?? this.coverPostUrl),
    coverFileName: clearCover
        ? coverFileName
        : (coverFileName ?? this.coverFileName),
    pages: pages ?? this.pages,
    chapters: chapters ?? this.chapters,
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
    'coverPostUrl': coverPostUrl,
    'coverFileName': coverFileName,
    'pages': pages.map((p) => p.toJson()).toList(),
    'chapters': chapters.map((c) => c.toJson()).toList(),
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
    coverPostUrl: j['coverPostUrl'] as String?,
    coverFileName: j['coverFileName'] as String?,
    pages: [
      for (final Object? p in (j['pages'] as List? ?? const []))
        if (p is Map) CreatorComicPage.fromJson(p.cast<String, dynamic>()),
    ],
    chapters: [
      for (final Object? c in (j['chapters'] as List? ?? const []))
        if (c is Map) CreatorComicChapter.fromJson(c.cast<String, dynamic>()),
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

/// Pure chapter-tree helpers (unit-tested): find, update,
/// remove, flatten with depth, and cycle-safe moves. A chapter
/// can never be moved into itself or a descendant.
CreatorComicChapter? findCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
) {
  for (final CreatorComicChapter chapter in chapters) {
    if (chapter.id == id) return chapter;
    final CreatorComicChapter? found = findCreatorChapter(chapter.children, id);
    if (found != null) return found;
  }
  return null;
}

Set<String> creatorChapterSubtreeIds(CreatorComicChapter chapter) => {
  chapter.id,
  for (final CreatorComicChapter child in chapter.children)
    ...creatorChapterSubtreeIds(child),
};

List<CreatorComicChapter> updateCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
  CreatorComicChapter Function(CreatorComicChapter chapter) update,
) => [
  for (final CreatorComicChapter chapter in chapters)
    if (chapter.id == id)
      update(chapter)
    else
      chapter.copyWith(
        children: updateCreatorChapter(chapter.children, id, update),
      ),
];

List<CreatorComicChapter> removeCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
) => [
  for (final CreatorComicChapter chapter in chapters)
    if (chapter.id != id)
      chapter.copyWith(children: removeCreatorChapter(chapter.children, id)),
];

/// Chapters flattened with depth, for move-to pickers.
List<({CreatorComicChapter chapter, int depth})> flattenCreatorChapters(
  List<CreatorComicChapter> chapters, [
  int depth = 0,
]) => [
  for (final CreatorComicChapter chapter in chapters) ...[
    (chapter: chapter, depth: depth),
    ...flattenCreatorChapters(chapter.children, depth + 1),
  ],
];

/// Moves chapter [id] under [newParentId] (null = comic root).
/// Returns null when that would create a cycle.
List<CreatorComicChapter>? moveCreatorChapter(
  List<CreatorComicChapter> chapters,
  String id,
  String? newParentId,
) {
  final CreatorComicChapter? moving = findCreatorChapter(chapters, id);
  if (moving == null) return null;
  if (newParentId != null &&
      creatorChapterSubtreeIds(moving).contains(newParentId)) {
    return null;
  }
  final List<CreatorComicChapter> without = removeCreatorChapter(chapters, id);
  if (newParentId == null) return [...without, moving];
  return updateCreatorChapter(
    without,
    newParentId,
    (parent) => parent.copyWith(children: [...parent.children, moving]),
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

  /// Every comic root and chapter as an Add to comic option,
  /// marking where [manualWorkId] already lives.
  static Future<List<ManualComicLinkOption>> linkOptions(
    int? manualWorkId,
  ) async {
    final List<CreatorComic> comics = await all();
    bool hasPage(List<CreatorComicPage> pages) =>
        manualWorkId != null &&
        pages.any((p) => p.manualWorkId == manualWorkId);
    return [
      for (final CreatorComic comic in comics) ...[
        ManualComicLinkOption(
          comicId: comic.id,
          label: comic.title,
          selected: hasPage(comic.pages),
        ),
        for (final entry in flattenCreatorChapters(comic.chapters))
          ManualComicLinkOption(
            comicId: comic.id,
            chapterId: entry.chapter.id,
            label:
                '${comic.title} / ${'  ' * entry.depth}'
                '${entry.chapter.title}',
            selected: hasPage(entry.chapter.pages),
          ),
      ],
    ];
  }

  /// Links [page] (carrying its manualWorkId) into [pick], or
  /// unlinks it everywhere when [pick] is null. An existing
  /// page for the same work is moved/updated, never duplicated;
  /// staying in the same folder keeps its position.
  static Future<void> applyLink(
    CreatorComicPage page,
    ManualComicLinkOption? pick,
  ) async {
    final List<CreatorComic> comics = await all();
    CreatorComicPage? existing;
    String? fromComicId;
    String? fromChapterId;
    int fromIndex = -1;
    List<CreatorComicPage> strip(
      List<CreatorComicPage> pages,
      String comicId,
      String? chapterId,
    ) {
      final List<CreatorComicPage> kept = [];
      for (int i = 0; i < pages.length; i++) {
        if (page.manualWorkId != null &&
            pages[i].manualWorkId == page.manualWorkId) {
          existing = pages[i];
          fromComicId = comicId;
          fromChapterId = chapterId;
          fromIndex = kept.length;
        } else {
          kept.add(pages[i]);
        }
      }
      return kept;
    }

    List<CreatorComicChapter> stripChapters(
      List<CreatorComicChapter> chapters,
      String comicId,
    ) => [
      for (final CreatorComicChapter chapter in chapters)
        chapter.copyWith(
          pages: strip(chapter.pages, comicId, chapter.id),
          children: stripChapters(chapter.children, comicId),
        ),
    ];
    for (int i = 0; i < comics.length; i++) {
      comics[i] = comics[i].copyWith(
        pages: strip(comics[i].pages, comics[i].id, null),
        chapters: stripChapters(comics[i].chapters, comics[i].id),
      );
    }
    if (pick != null) {
      final CreatorComicPage linked = page.copyWith(
        fileName: page.fileName ?? existing?.fileName,
        imageUrl: page.imageUrl ?? existing?.imageUrl,
        postUrl: page.postUrl ?? existing?.postUrl,
      );
      final int i = comics.indexWhere((c) => c.id == pick.comicId);
      if (i >= 0) {
        final bool sameFolder =
            fromComicId == pick.comicId && fromChapterId == pick.chapterId;
        List<CreatorComicPage> insert(List<CreatorComicPage> pages) {
          final List<CreatorComicPage> next = [...pages];
          next.insert(
            sameFolder && fromIndex >= 0 && fromIndex <= next.length
                ? fromIndex
                : next.length,
            linked,
          );
          return next;
        }

        comics[i] = pick.chapterId == null
            ? comics[i].copyWith(pages: insert(comics[i].pages))
            : comics[i].copyWith(
                chapters: updateCreatorChapter(
                  comics[i].chapters,
                  pick.chapterId!,
                  (c) => c.copyWith(pages: insert(c.pages)),
                ),
              );
      }
    }
    await _save();
  }
}

/// Add to comic callbacks for the manual metadata editor, so
/// creating/editing a Commission / Artwork / YCH / Art Trade /
/// Fan Art can link it into a comic/chapter (or unlink it),
/// reflecting the work's title and image on the page.
({
  Future<List<ManualComicLinkOption>> Function(int?) options,
  Future<void> Function(int, ManualComicLinkOption?) apply,
})
creatorComicLinkCallbacks(StudioRepository repository) => (
  options: CreatorComicsStore.linkOptions,
  apply: (manualWorkId, pick) async {
    final ManualPublishedWork? work = await repository.getManualPublished(
      manualWorkId,
    );
    if (work == null) return;
    String? fileName;
    if (pick != null && work.localFile != null) {
      final File? file = await repository.localManualFile(work.localFile!);
      if (file != null) {
        fileName = await repository.storeLocalNotesFile(file, work.localFile!);
      }
    }
    final bool isPost = work.postId != null || work.host.isNotEmpty;
    await CreatorComicsStore.applyLink(
      CreatorComicPage(
        title: work.title.isEmpty ? 'Page' : work.title,
        fileName: fileName,
        postUrl: isPost && work.url.isNotEmpty ? work.url : null,
        imageUrl: !isPost && work.url.isNotEmpty ? work.url : work.thumbnailUrl,
        manualWorkId: manualWorkId,
      ),
      pick,
    );
  },
);

String _newId() => '${DateTime.now().microsecondsSinceEpoch}';

Widget _coverTile(NoteImage? cover) => cover == null
    ? const Center(child: Icon(Icons.folder_outlined, size: 48))
    : CoverImage(image: cover, interactive: false);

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
                        Expanded(child: _coverTile(comic.cover)),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            '${comic.title}\n${comic.pageCount} pages'
                            '${comic.chapters.isEmpty ? '' : ' · ${comic.chapters.length} chapters'}'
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
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: 'New comic',
      initialTitle: '',
      nsfw: false,
      ai: false,
    );
    if (edit == null || edit.title.isEmpty) return;
    await CreatorComicsStore.add(
      CreatorComic(
        id: _newId(),
        title: edit.title,
        coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
        coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
        coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
        nsfw: edit.nsfw,
        ai: edit.ai,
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
        id: _newId(),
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

typedef _FolderEdit = ({String title, NoteImage? cover, bool nsfw, bool ai});

/// Title + cover (file / URL / post) + NSFW/AI for a comic or
/// chapter folder. Cover picking reuses the shared cover
/// dialog (FileType.custom, never FileType.image).
Future<_FolderEdit?> _editFolderDialog(
  BuildContext context, {
  required String title,
  required String initialTitle,
  NoteImage? initialCover,
  required bool nsfw,
  required bool ai,
}) {
  final TextEditingController titleController = TextEditingController(
    text: initialTitle,
  );
  NoteImage? cover = initialCover;
  bool nsfwValue = nsfw;
  bool aiValue = ai;
  return showDialog<_FolderEdit>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(labelText: 'Title *'),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 120,
                child: cover == null
                    ? const Center(child: Icon(Icons.folder_outlined))
                    : CoverImage(image: cover!, interactive: false),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.image_outlined),
                    label: const Text('Cover: file / URL / post'),
                    onPressed: () async {
                      final NoteImage? picked = await showCoverImageDialog(
                        context,
                      );
                      if (picked != null) setState(() => cover = picked);
                    },
                  ),
                  if (cover != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear cover',
                      onPressed: () => setState(() => cover = null),
                    ),
                ],
              ),
              CheckboxListTile(
                title: const Text('NSFW'),
                value: nsfwValue,
                onChanged: (v) => setState(() => nsfwValue = v ?? false),
              ),
              CheckboxListTile(
                title: const Text('AI Content'),
                value: aiValue,
                onChanged: (v) => setState(() => aiValue = v ?? false),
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
              title: titleController.text.trim(),
              cover: cover,
              nsfw: nsfwValue,
              ai: aiValue,
            )),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

/// One comic folder: chapters as pool-like grid cards plus the
/// folder's own pages in grid; tapping a page opens the
/// fullscreen pool reader at natural aspect.
class CreatorComicReaderPage extends StatefulWidget {
  const CreatorComicReaderPage({super.key, required this.comic});
  final CreatorComic comic;
  @override
  State<CreatorComicReaderPage> createState() => _CreatorComicReaderPageState();
}

class _CreatorComicReaderPageState extends State<CreatorComicReaderPage> {
  late CreatorComic _comic = widget.comic;
  String? _chapterId;

  CreatorComicChapter? get _chapter => _chapterId == null
      ? null
      : findCreatorChapter(_comic.chapters, _chapterId!);
  List<CreatorComicPage> get _pages => _chapter?.pages ?? _comic.pages;
  List<CreatorComicChapter> get _chapters =>
      (_chapter?.children ?? _comic.chapters)
          .where(
            (c) =>
                !(nsfwHiddenSwitch.value && c.nsfw) &&
                !(aiHiddenSwitch.value && c.ai),
          )
          .toList();
  String get _title => _chapter?.title ?? _comic.title;

  Future<void> _save(CreatorComic comic) async {
    setState(() => _comic = comic);
    await CreatorComicsStore.update(comic);
  }

  CreatorComic _withFolder({
    List<CreatorComicPage>? pages,
    List<CreatorComicChapter>? chapters,
  }) {
    if (_chapterId == null) {
      return _comic.copyWith(pages: pages, chapters: chapters);
    }
    return _comic.copyWith(
      chapters: updateCreatorChapter(
        _comic.chapters,
        _chapterId!,
        (chapter) => chapter.copyWith(pages: pages, children: chapters),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<CreatorComicChapter> chapters = _chapters;
    final List<CreatorComicPage> pages = _pages;
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(_title),
        leading: _chapterId == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _chapterId = _parentOf()),
              ),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_stories),
            tooltip: 'Pool reader',
            onPressed: pages.isEmpty ? null : () => _openReader(context, 0),
          ),
          PopupMenuButton<String>(
            tooltip: 'Add',
            icon: const Icon(Icons.add),
            onSelected: (value) {
              if (value == 'files') _addPageFiles(context);
              if (value == 'link') _addPageLink(context);
              if (value == 'chapter') _addChapter(context);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'files',
                child: Text('Add pages from files'),
              ),
              PopupMenuItem(
                value: 'link',
                child: Text('Add page by URL / post link'),
              ),
              PopupMenuItem(value: 'chapter', child: Text('Add chapter')),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit folder',
            onPressed: () => _editFolder(context),
          ),
          if (_chapterId == null)
            IconButton(
              icon: const Icon(Icons.account_tree_outlined),
              tooltip: 'Parent / Children',
              onPressed: () => _editRelations(context),
            ),
          if (_chapterId == null)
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
          if (_chapterId == null) _relationsBar(context),
          Expanded(
            child: chapters.isEmpty && pages.isEmpty
                ? const Center(
                    child: Text(
                      'No pages yet. Add pages from files, a URL '
                      'or a post link, or add a chapter.',
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          childAspectRatio: 0.72,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: chapters.length + pages.length,
                    itemBuilder: (context, i) => i < chapters.length
                        ? _chapterCard(context, chapters[i], i)
                        : _pageCard(
                            context,
                            pages[i - chapters.length],
                            i - chapters.length,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  String? _parentOf() {
    String? search(List<CreatorComicChapter> chapters, String? parent) {
      for (final CreatorComicChapter chapter in chapters) {
        if (chapter.id == _chapterId) return parent;
        final String? found = search(chapter.children, chapter.id);
        if (found != null) return found;
      }
      return null;
    }

    return search(_comic.chapters, null);
  }

  Widget _relationsBar(BuildContext context) {
    return FutureBuilder<List<CreatorComic>>(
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
            (c) => c.parentId == _comic.id && !_comic.childIds.contains(c.id),
          ),
        ];
        if (parent == null && children.isEmpty) {
          return const SizedBox.shrink();
        }
        return Wrap(
          spacing: 8,
          children: [
            if (parent != null)
              ActionChip(
                avatar: const Icon(Icons.arrow_upward, size: 16),
                label: Text('Parent: ${parent.title}'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreatorComicReaderPage(comic: parent),
                  ),
                ),
              ),
            for (final CreatorComic child in children)
              ActionChip(
                avatar: const Icon(Icons.arrow_downward, size: 16),
                label: Text('Child: ${child.title}'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreatorComicReaderPage(comic: child),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _chapterCard(
    BuildContext context,
    CreatorComicChapter chapter,
    int index,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _chapterId = chapter.id),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _coverTile(chapter.cover)),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '${chapter.title}\n${chapter.pageCount} pages'
                      '${chapter.children.isEmpty ? '' : ' · ${chapter.children.length} chapters'}'
                      '${chapter.nsfw ? ' · NSFW' : ''}'
                      '${chapter.ai ? ' · AI' : ''}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) =>
                      _chapterAction(context, chapter, index, value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit chapter')),
                    PopupMenuItem(value: 'up', child: Text('Move up')),
                    PopupMenuItem(value: 'down', child: Text('Move down')),
                    PopupMenuItem(value: 'move', child: Text('Move to…')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pageCard(BuildContext context, CreatorComicPage page, int index) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openReader(context, index),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _coverTile(page.image)),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      '${index + 1}. ${page.title}'
                      '${page.manualWorkId == null ? '' : ' · Creator'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) =>
                      _pageAction(context, page, index, value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'details',
                      child: Text('Creator details / category'),
                    ),
                    PopupMenuItem(value: 'up', child: Text('Move up')),
                    PopupMenuItem(value: 'down', child: Text('Move down')),
                    PopupMenuItem(value: 'move', child: Text('Move to…')),
                    PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openReader(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ComicPoolReaderPage(
          title: _title,
          pages: _pages,
          initialIndex: index,
        ),
      ),
    );
  }

  Future<void> _addPageFiles(BuildContext context) async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick comic pages',
        // Never FileType.image: broken round-trip on the phone.
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        allowMultiple: true,
        withData: true,
      );
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick files: $error')));
      }
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !context.mounted) return;
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<CreatorComicPage> added = [];
    for (final PlatformFile file in picked) {
      try {
        final String stored = file.bytes != null
            ? await repository.storeLocalNotesFileBytes(file.bytes!, file.name)
            : file.path != null
            ? await repository.storeLocalNotesFile(File(file.path!), file.name)
            : throw Exception('no readable data');
        added.add(CreatorComicPage(title: file.name, fileName: stored));
      } on Object {
        // Skip unreadable picks; the rest still land.
      }
    }
    if (added.isEmpty) return;
    await _save(_withFolder(pages: [..._pages, ...added]));
  }

  Future<void> _addPageLink(BuildContext context) async {
    final NoteImage? picked = await showCoverImageDialog(context);
    if (picked == null) return;
    final CreatorComicPage page = switch (picked.kind) {
      'file' => CreatorComicPage(title: picked.value, fileName: picked.value),
      'post' => CreatorComicPage(title: 'Post page', postUrl: picked.value),
      _ => CreatorComicPage(title: 'Page', imageUrl: picked.value),
    };
    await _save(_withFolder(pages: [..._pages, page]));
  }

  Future<void> _addChapter(BuildContext context) async {
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: 'New chapter',
      initialTitle: '',
      nsfw: false,
      ai: false,
    );
    if (edit == null || edit.title.isEmpty) return;
    final CreatorComicChapter chapter = CreatorComicChapter(
      id: _newId(),
      title: edit.title,
      coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
      coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
      coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
      nsfw: edit.nsfw,
      ai: edit.ai,
    );
    await _save(
      _withFolder(
        chapters: [...(_chapter?.children ?? _comic.chapters), chapter],
      ),
    );
  }

  Future<void> _editFolder(BuildContext context) async {
    final CreatorComicChapter? chapter = _chapter;
    final _FolderEdit? edit = await _editFolderDialog(
      context,
      title: chapter == null ? 'Edit comic' : 'Edit chapter',
      initialTitle: _title,
      initialCover: chapter?.cover ?? _comic.cover,
      nsfw: chapter?.nsfw ?? _comic.nsfw,
      ai: chapter?.ai ?? _comic.ai,
    );
    if (edit == null || edit.title.isEmpty) return;
    if (chapter == null) {
      await _save(
        _comic.copyWith(
          title: edit.title,
          clearCover: true,
          coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
          coverPostUrl: edit.cover?.kind == 'post' ? edit.cover!.value : null,
          coverFileName: edit.cover?.kind == 'file' ? edit.cover!.value : null,
          nsfw: edit.nsfw,
          ai: edit.ai,
        ),
      );
    } else {
      await _save(
        _comic.copyWith(
          chapters: updateCreatorChapter(
            _comic.chapters,
            chapter.id,
            (c) => c.copyWith(
              title: edit.title,
              clearCover: true,
              coverUrl: edit.cover?.kind == 'url' ? edit.cover!.value : null,
              coverPostUrl: edit.cover?.kind == 'post'
                  ? edit.cover!.value
                  : null,
              coverFileName: edit.cover?.kind == 'file'
                  ? edit.cover!.value
                  : null,
              nsfw: edit.nsfw,
              ai: edit.ai,
            ),
          ),
        ),
      );
    }
  }

  Future<String?> _pickDestination(
    BuildContext context, {
    Set<String> excludeIds = const {},
  }) {
    final List<({CreatorComicChapter chapter, int depth})> flat =
        flattenCreatorChapters(
          _comic.chapters,
        ).where((e) => !excludeIds.contains(e.chapter.id)).toList();
    return showDialog<String?>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Move to…'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Comic root'),
          ),
          for (final entry in flat)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, entry.chapter.id),
              child: Text('${'  ' * entry.depth}${entry.chapter.title}'),
            ),
        ],
      ),
    );
  }

  Future<void> _pageAction(
    BuildContext context,
    CreatorComicPage page,
    int index,
    String action,
  ) async {
    final List<CreatorComicPage> pages = [..._pages];
    switch (action) {
      case 'details':
        await _editPageDetails(context, page);
      case 'up':
        if (index == 0) return;
        pages.insert(index - 1, pages.removeAt(index));
        await _save(_withFolder(pages: pages));
      case 'down':
        if (index >= pages.length - 1) return;
        pages.insert(index + 1, pages.removeAt(index));
        await _save(_withFolder(pages: pages));
      case 'remove':
        pages.removeAt(index);
        await _save(_withFolder(pages: pages));
      case 'move':
        final String? destination = await _pickDestination(context);
        if (destination == null) return;
        final String? destinationId = destination.isEmpty ? null : destination;
        if (destinationId == _chapterId) return;
        pages.removeAt(index);
        CreatorComic comic = _withFolder(pages: pages);
        if (destinationId == null) {
          comic = comic.copyWith(pages: [...comic.pages, page]);
        } else {
          comic = comic.copyWith(
            chapters: updateCreatorChapter(
              comic.chapters,
              destinationId,
              (c) => c.copyWith(pages: [...c.pages, page]),
            ),
          );
        }
        await _save(comic);
    }
  }

  /// Fills this page with Creator data/category through the
  /// shared manual metadata editor (Commission, Artwork, YCH,
  /// Art Trade, Fan Art; title/tags/description/date/requester/
  /// links/NSFW as they apply). Saving links the work to this
  /// page in place; unlinking in the editor removes the page.
  Future<void> _editPageDetails(
    BuildContext context,
    CreatorComicPage page,
  ) async {
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final ManualPublishedWork? existing = page.manualWorkId == null
        ? null
        : await repository.getManualPublished(page.manualWorkId!);
    if (!context.mounted) return;
    ManualWorkPendingSource? source;
    if (existing == null) {
      if (page.fileName != null) {
        final File? file = await repository.localNotesFile(page.fileName!);
        if (file == null) return;
        final String stored = await repository.storeLocalManualFile(
          file,
          page.fileName!,
        );
        source = ManualWorkPendingSource.localFile(
          localFile: stored,
          titleSuggestion: page.title,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else if (page.postUrl != null) {
        source = ManualWorkPendingSource.post(
          host: Uri.tryParse(page.postUrl!)?.host ?? '',
          postId: null,
          url: page.postUrl!,
          titleSuggestion: page.title,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else if (page.imageUrl != null) {
        source = ManualWorkPendingSource.imageUrl(
          url: page.imageUrl!,
          nsfw: _chapter?.nsfw ?? _comic.nsfw,
        );
      } else {
        return;
      }
    }
    if (!context.mounted) return;
    final callbacks = creatorComicLinkCallbacks(repository);
    // A brand-new work has no page link yet: preselect this
    // folder so saving links it here instead of duplicating.
    Future<List<ManualComicLinkOption>> options(int? id) async {
      final List<ManualComicLinkOption> all = await callbacks.options(id);
      if (id != null || page.manualWorkId != null) return all;
      return [
        for (final ManualComicLinkOption option in all)
          ManualComicLinkOption(
            comicId: option.comicId,
            chapterId: option.chapterId,
            label: option.label,
            selected:
                option.comicId == _comic.id && option.chapterId == _chapterId,
          ),
      ];
    }

    Future<void> apply(int id, ManualComicLinkOption? pick) async {
      if (page.manualWorkId == null && pick != null) {
        // The unlinked original page becomes the linked page:
        // remove it first so linking never duplicates it.
        bool removed = false;
        List<CreatorComicPage> strip(List<CreatorComicPage> pages) {
          final List<CreatorComicPage> kept = [];
          for (final CreatorComicPage p in pages) {
            if (!removed &&
                p.manualWorkId == null &&
                p.title == page.title &&
                p.fileName == page.fileName &&
                p.imageUrl == page.imageUrl &&
                p.postUrl == page.postUrl) {
              removed = true;
            } else {
              kept.add(p);
            }
          }
          return kept;
        }

        final CreatorComic stripped = _chapterId == null
            ? _comic.copyWith(pages: strip(_comic.pages))
            : _comic.copyWith(
                chapters: updateCreatorChapter(
                  _comic.chapters,
                  _chapterId!,
                  (c) => c.copyWith(pages: strip(c.pages)),
                ),
              );
        await CreatorComicsStore.update(stripped);
      }
      await callbacks.apply(id, pick);
    }

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ManualWorkEditorPage(
          repository: repository,
          existing: existing,
          source: source,
          comicLinkOptions: options,
          onComicLinkSaved: apply,
        ),
      ),
    );
    final List<CreatorComic> comics = await CreatorComicsStore.all();
    final CreatorComic? fresh = comics
        .where((c) => c.id == _comic.id)
        .firstOrNull;
    if (fresh != null && mounted) setState(() => _comic = fresh);
  }

  Future<void> _chapterAction(
    BuildContext context,
    CreatorComicChapter chapter,
    int index,
    String action,
  ) async {
    final List<CreatorComicChapter> siblings = [
      ...(_chapter?.children ?? _comic.chapters),
    ];
    switch (action) {
      case 'edit':
        setState(() => _chapterId = chapter.id);
        await _editFolder(context);
      case 'up':
        if (index == 0) return;
        siblings.insert(index - 1, siblings.removeAt(index));
        await _save(_withFolder(chapters: siblings));
      case 'down':
        if (index >= siblings.length - 1) return;
        siblings.insert(index + 1, siblings.removeAt(index));
        await _save(_withFolder(chapters: siblings));
      case 'delete':
        await _save(
          _comic.copyWith(
            chapters: removeCreatorChapter(_comic.chapters, chapter.id),
          ),
        );
      case 'move':
        final String? destination = await _pickDestination(
          context,
          excludeIds: creatorChapterSubtreeIds(chapter),
        );
        if (destination == null) return;
        final List<CreatorComicChapter>? moved = moveCreatorChapter(
          _comic.chapters,
          chapter.id,
          destination.isEmpty ? null : destination,
        );
        if (moved == null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('That would create a cycle')),
            );
          }
          return;
        }
        await _save(_comic.copyWith(chapters: moved));
    }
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
}

/// Fullscreen pool reader: one page at a time, natural aspect
/// (contain, never square-cropped), pinch zoom, swipe order.
class _ComicPoolReaderPage extends StatefulWidget {
  const _ComicPoolReaderPage({
    required this.title,
    required this.pages,
    required this.initialIndex,
  });
  final String title;
  final List<CreatorComicPage> pages;
  final int initialIndex;
  @override
  State<_ComicPoolReaderPage> createState() => _ComicPoolReaderPageState();
}

class _ComicPoolReaderPageState extends State<_ComicPoolReaderPage> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${widget.title} · ${_index + 1} / ${widget.pages.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.pages.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) {
          final CreatorComicPage page = widget.pages[i];
          return InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(child: _readerImage(page)),
          );
        },
      ),
    );
  }

  Widget _readerImage(CreatorComicPage page) {
    if (page.fileName != null) {
      return _LocalComicImage(fileName: page.fileName!);
    }
    if (page.imageUrl != null) {
      return Image.network(
        page.imageUrl!,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            const Icon(Icons.image_not_supported, color: Colors.white),
      );
    }
    if (page.postUrl != null) {
      // Post link resolved to its real image by the shared
      // cover resolver; tap opens the post.
      return CoverImage(image: NoteImage.post(page.postUrl!));
    }
    return const Icon(Icons.auto_stories, color: Colors.white, size: 64);
  }
}

class _LocalComicImage extends StatefulWidget {
  const _LocalComicImage({required this.fileName});
  final String fileName;
  @override
  State<_LocalComicImage> createState() => _LocalComicImageState();
}

class _LocalComicImageState extends State<_LocalComicImage> {
  late final Future<File?> _file = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  ).localNotesFile(widget.fileName);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _file,
      builder: (context, snapshot) {
        final File? file = snapshot.data;
        if (file == null) {
          return const Icon(
            Icons.image_not_supported,
            color: Colors.white,
            size: 48,
          );
        }
        return Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.image_not_supported, color: Colors.white),
        );
      },
    );
  }
}
