import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §703 (Okami 2026-12-18): MangaDex/ToonKotsu reuse the
/// Creator/Fiction Comics nesting — the manga title is a
/// folder, volumes are subfolders, and each chapter is a
/// pool of its pages. Before, the manga pool was one flat
/// grid of chapter covers (sideways repeated the cover,
/// and only the first volume was in reach), so vision
/// modes read chapters, not pages.
///
/// Grouping reuses [CreatorComicChapter] (the Comics
/// chapter/subfolder model): a volume folder's children
/// are its chapter pools. Chapters keep reading order;
/// volumes sort numerically, volume-less chapters last.
List<CreatorComicChapter> mangaVolumeFolders(List<Post> chapters) {
  final Map<String, List<Post>> byVolume = {};
  for (final Post chapter in chapters) {
    String? volume;
    for (final String tag in chapter.tags['general'] ?? const <String>[]) {
      if (tag.startsWith('volume:')) {
        volume = tag.substring('volume:'.length);
        break;
      }
    }
    byVolume.putIfAbsent(volume ?? '', () => []).add(chapter);
  }
  final List<String> volumes = byVolume.keys.toList()
    ..sort((a, b) {
      if (a.isEmpty) return 1;
      if (b.isEmpty) return -1;
      final double? na = double.tryParse(a);
      final double? nb = double.tryParse(b);
      if (na != null && nb != null) return na.compareTo(nb);
      return a.compareTo(b);
    });
  return [
    for (final String volume in volumes)
      CreatorComicChapter(
        id: 'volume:$volume',
        title: volume.isEmpty ? 'No volume' : 'Volume $volume',
        coverUrl: byVolume[volume]!.first.preview,
        children: [
          for (final Post chapter in byVolume[volume]!)
            CreatorComicChapter(
              // Chapter pool id (§703): opening it reads
              // the chapter's pages in every vision mode.
              id: '${chapter.pools?.firstOrNull ?? chapter.id}',
              title: chapter.description.split('\n').first,
              coverUrl: chapter.preview,
              pages: [
                CreatorComicPage(
                  title: chapter.description.split('\n').first,
                  imageUrl: chapter.preview,
                ),
              ],
            ),
        ],
      ),
  ];
}

/// True when [pool] is a MangaDex/ToonKotsu manga folder
/// (not a chapter pool, which reads pages in [PoolPage]).
bool isMangaFolderPool(Client client, Pool pool) {
  if (isMangaDexHost(client.identity.host)) {
    return mangaDexRefForId(pool.id)?.kind == 'pool';
  }
  if (isToonkotsuHost(client.identity.host)) {
    final ToonkotsuRef? ref = toonkotsuRefForId(pool.id);
    return ref == null || ref.kind == 'pool' || ref.kind == 'manga';
  }
  return false;
}

/// The manga title folder: volume subfolder tiles in the
/// Creator/Fiction Comics tile style ([ElementTile]).
class MangaFolderPage extends StatefulWidget {
  const MangaFolderPage({super.key, required this.pool});

  final Pool pool;

  @override
  State<MangaFolderPage> createState() => _MangaFolderPageState();
}

class _MangaFolderPageState extends State<MangaFolderPage> {
  late Future<List<Post>> _chapters;

  @override
  void initState() {
    super.initState();
    _chapters = _load();
  }

  Future<List<Post>> _load() {
    final Client client = context.read<Client>();
    // Every chapter of every volume in one read; the
    // folder page groups them, nothing is truncated to
    // the first volume/page.
    return client.posts.page(
      page: 1,
      query: {'tags': 'pool:${widget.pool.id} order:pool'},
    );
  }

  void _retry() => setState(() => _chapters = _load());

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(tagToName(widget.pool.name)),
        actions: [
          // §720: MangaDex has no likes/Favourites; the
          // manga folder carries the Library Status
          // button instead.
          if (isMangaDexHost(context.read<Client>().identity.host) &&
              mangaDexRefForId(widget.pool.id)?.mangaId != null)
            IconButton(
              icon: const Icon(Icons.menu_book),
              tooltip: context.tr('Reading status'),
              onPressed: () => showMangaDexLibraryStatusPicker(
                context,
                mangaDexRefForId(widget.pool.id)!.mangaId!,
              ),
            ),
          MangaDexPoolLanguageButton(pool: widget.pool),
          IconButton(
            icon: const Icon(Icons.info_outline),
            tooltip: 'Info',
            onPressed: () =>
                showPoolPrompt(context: context, pool: widget.pool),
          ),
        ],
      ),
      body: FutureBuilder<List<Post>>(
        future: _chapters,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _MangaFolderError(
              message: '${snapshot.error}',
              onRetry: _retry,
            );
          }
          final List<Post> chapters = snapshot.data ?? const [];
          if (chapters.isEmpty) {
            return Center(child: Text(context.tr('No chapters yet')));
          }
          final List<CreatorComicChapter> volumes = mangaVolumeFolders(
            chapters,
          );
          final Map<String, List<Post>> postsByVolume = {
            for (final CreatorComicChapter volume in volumes)
              volume.id: [
                for (final CreatorComicChapter chapter in volume.children)
                  chapters.firstWhere(
                    (post) =>
                        '${post.pools?.firstOrNull ?? post.id}' == chapter.id,
                  ),
              ],
          };
          return _MangaFolderGrid(
            children: [
              for (final CreatorComicChapter volume in volumes)
                ElementTile(
                  cover: _chapterCover(postsByVolume[volume.id]!.first),
                  title: volume.title,
                  subtitle:
                      '${volume.children.length} '
                      '${volume.children.length == 1 ? 'chapter' : 'chapters'}',
                  sectionIcon: Icons.folder_outlined,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MangaVolumeFolderPage(
                        title:
                            '${tagToName(widget.pool.name)} · ${volume.title}',
                        chapters: postsByVolume[volume.id]!,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One volume folder: its chapter pools. Tapping a
/// chapter opens its pool, whose posts are the pages.
class MangaVolumeFolderPage extends StatelessWidget {
  const MangaVolumeFolderPage({
    super.key,
    required this.title,
    required this.chapters,
  });

  final String title;
  final List<Post> chapters;

  Future<void> _openChapter(BuildContext context, Post chapter) async {
    final Client client = context.read<Client>();
    final int? poolId = chapter.pools?.firstOrNull;
    if (poolId == null) return;
    try {
      final Pool pool = await client.pools.get(id: poolId);
      if (!context.mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => PoolPage(pool: pool)));
    } on Object catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveScaffold(
      appBar: DefaultAppBar(title: Text(title)),
      body: _MangaFolderGrid(
        children: [
          for (final Post chapter in chapters)
            Stack(
              fit: StackFit.expand,
              children: [
                ElementTile(
                  // §703: first page, not the repeated manga
                  // cover (same resolve as grid/sideways tiles).
                  cover: _chapterCover(chapter),
                  title: chapter.description.split('\n').first,
                  subtitle: _chapterSubtitle(chapter),
                  sectionIcon: Icons.auto_stories,
                  onTap: () => _openChapter(context, chapter),
                ),
                // §1397: misma barra de portada que Pools,
                // llave/total del pool del capítulo.
                if (chapter.pools?.firstOrNull != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ReadingProgressCoverBar(
                      progressKey:
                          '${context.read<Client>().identity.host}'
                          '|pool:${chapter.pools!.first}',
                      currentTotal: chapter.relationships.children.length + 1,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

Widget _chapterCover(Post chapter) => SizedBox.expand(
  child: PostImageTile(post: chapter, fit: BoxFit.cover, rectangular: true),
);

String _chapterSubtitle(Post chapter) {
  final int pages = chapter.relationships.children.length + 1;
  final List<String> groups = chapter.tags['scanlator'] ?? const [];
  return [
    if (pages > 1) '$pages pages',
    if (groups.isNotEmpty) groups.join(', ').replaceAll('_', ' '),
  ].join(' · ');
}

class _MangaFolderGrid extends StatelessWidget {
  const _MangaFolderGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int count = (constraints.maxWidth / 180).floor().clamp(2, 6);
        return GridView.count(
          crossAxisCount: count,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          padding: const EdgeInsets.all(8),
          childAspectRatio: 0.72,
          children: children,
        );
      },
    );
  }
}

class _MangaFolderError extends StatelessWidget {
  const _MangaFolderError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: Text(context.tr('Retry'))),
          ],
        ),
      ),
    );
  }
}
