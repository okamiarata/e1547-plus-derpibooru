import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

Widget _poolCover(String? url, {MediaKind kind = MediaKind.image}) =>
    url == null
    ? const Icon(Icons.auto_stories)
    : ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: MediaKindOverlay(
          kind: kind,
          child: Image.network(
            url,
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            headers: mediaHttpHeaders(url),
            errorBuilder: (_, _, _) => const Icon(Icons.auto_stories),
          ),
        ),
      );

class PoolDisplay extends StatelessWidget {
  const PoolDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §409 Creator Pool is the folder holding the element.
    if (CreatorDetailScope.of(context) != null) {
      return const SizedBox.shrink();
    }
    final Client client = context.watch<Client>();
    if (isPixivHost(client.host)) {
      // A multi-page Pixiv work is a pool (Okami 2026-12-11):
      // the browser's Read view scrolls its pages
      // continuously, and the app already has that reader in
      // [SyntheticChainPoolPage] — no new Read button, the
      // existing Pools section opens it, with the shared
      // reader/grid toggle and About (Subscribe, NSFW/AI
      // marks, Send to Comics). One detail + `/pages` fetch
      // serves every page, chained in reading order; a page
      // opened on its own pools to its parent the same way.
      // This is any multi-image work, not only manga: a plain
      // multi-image illustration (e.g. #153082651, 1/4 with
      // "Show all" on the site, Okami 2026-12-11) appears as
      // a pool too, as well as a post — never pool-only.
      final int? rootId = post.relationships.children.isNotEmpty
          ? post.id
          : post.relationships.parentId;
      if (rootId != null) {
        final int pageCount = post.relationships.children.isNotEmpty
            ? post.relationships.children.length + 1
            : 0;
        final String title = post.description.split('\n').first.trim().isEmpty
            ? 'Pixiv artwork'
            : post.description.split('\n').first.trim();
        // Manga opens as a sliding reader; a multi-image
        // illustration opens as an expandable grid with "Show
        // all" (Okami 2026-12-11). The type comes from the
        // parsers' illustType record; unknown (HTML fallbacks
        // serve no illustType) reads as illustration, so its
        // pages still unfold in the grid. Both open through
        // the shared [openPixivMultiPagePool], also used by
        // the Pools page search.
        final bool isManga = pixivIllustTypeOf(rootId) == 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RelationHeader(title: context.tr('Pools')),
            ListTile(
              leading: _poolCover(
                post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(title, maxLines: 2),
              subtitle: Text(
                pageCount > 0
                    ? '$pageCount pages · ${isManga ? 'Open pool' : 'Show all'}'
                    : isManga
                    ? 'Open pool'
                    : 'Show all',
              ),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => openPixivMultiPagePool(
                context,
                client,
                rootId: rootId,
                title: title,
              ),
            ),
            const Divider(),
          ],
        );
      }
    }
    if (isPhilomenaHost(client.host)) {
      // Philomena has no pools: a comic is a set of images sharing a
      // `comic:<name>` tag (a series, `series:<name>`), so the Pools
      // section is built from those tags instead.
      final List<String> poolTags = philomenaPoolTags(
        post.tags.values.expand((tags) => tags),
      );
      if (poolTags.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          ...poolTags.map((tag) => PhilomenaPoolRelationTile(tag: tag)),
          const Divider(),
        ],
      );
    }
    if (isTailspaceHost(client.host)) {
      // Comics and artist collections are both pools (Okami,
      // 2026-12-11): a post in a collection ("My Little Pony
      // · 3 of 568", collection=13) shows its collection
      // here, not only "tailspace post" and the artist.
      final bool isComic = post.sources.any(
        (s) => s.contains('tailspace.com/c/'),
      );
      final List<TailspaceCollectionPool> collections =
          tailspaceCollectionsForPost(post.id);
      if (!isComic && collections.isEmpty) {
        return const SizedBox.shrink();
      }
      final Pool? pool = isComic ? tailspacePoolFromPost(post) : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          for (final TailspaceCollectionPool collection in collections)
            ListTile(
              leading: _poolCover(
                collection.cover ?? post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(collection.title, maxLines: 2),
              subtitle: Text(
                collection.count == null
                    ? 'Collection pool · ${collection.artist}'
                    : 'Collection pool · ${collection.count} posts · '
                          '${collection.artist}',
              ),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => Provider<Client>.value(
                    value: client,
                    child: TailspaceCollectionPoolPage(pool: collection),
                  ),
                ),
              ),
            ),
          if (pool != null)
            ListTile(
              leading: _poolCover(
                post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(pool.name, maxLines: 2),
              subtitle: Text(
                pool.postCount > 0
                    ? '${pool.postCount} pages · Open pool'
                    : 'Open pool',
              ),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => Provider<Client>.value(
                    value: client,
                    child: TailspacePoolReaderPage(
                      pool: pool,
                      cover: post.preview,
                      url: post.sources.firstOrNull,
                    ),
                  ),
                ),
              ),
            ),
          const Divider(),
        ],
      );
    }
    if (client.host.contains('furaffinity')) {
      // Folders count as pools too (Okami, 2026-12-09), alongside
      // the parent/children chain pool; Parent/Children stay in
      // their own section either way.
      final List<FurAffinityFolder> folders = furAffinityFoldersForPost(
        post.id,
      );
      final bool inChain =
          (post.pools?.isNotEmpty ?? false) ||
          post.relationships.parentId != null ||
          post.relationships.children.isNotEmpty;
      if (folders.isEmpty && !inChain) return const SizedBox.shrink();
      final int root =
          post.pools?.firstOrNull ?? post.relationships.parentId ?? post.id;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          for (final FurAffinityFolder folder in folders)
            ListTile(
              leading: _poolCover(
                post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(folder.title, maxLines: 2),
              subtitle: Text(
                folder.count == null
                    ? 'Folder pool · ${folder.username}'
                    : 'Folder pool · ${folder.count} pages · '
                          '${folder.username}',
              ),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => Provider<Client>.value(
                    value: client,
                    child: FurAffinityFolderPoolPage(folder: folder),
                  ),
                ),
              ),
            ),
          if (inChain)
            ListTile(
              leading: _poolCover(
                post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(
                post.description.split('\n').first.trim().isEmpty
                    ? 'FurAffinity pool'
                    : post.description.split('\n').first.trim(),
                maxLines: 2,
              ),
              subtitle: Text(context.tr('Open pool')),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => Provider<Client>.value(
                    value: client,
                    child: SyntheticChainPoolPage(
                      title: 'Pool',
                      rootId: root,
                      poolKey: 'parent:$root',
                      shareUrl: 'https://www.furaffinity.net/view/$root/',
                    ),
                  ),
                ),
              ),
            ),
          const Divider(),
        ],
      );
    }
    if (isSoFurryHost(client.host)) {
      // Author folders are synthetic pools (Okami, 2026-12-09),
      // titled by folder name — never the old hashed numeric
      // pool tile with its warning icon.
      final List<SoFurryFolderPool> folders = soFurryFoldersForPost(post.id);
      if (folders.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          for (final SoFurryFolderPool folder in folders)
            ListTile(
              leading: _poolCover(
                folder.cover ?? post.preview ?? post.sample,
                kind: postMediaKind(post),
              ),
              title: Text(folder.title, maxLines: 2),
              subtitle: Text(
                folder.count == null
                    ? 'Folder pool · ${folder.username}'
                    : 'Folder pool · ${folder.count} pages · '
                          '${folder.username}',
              ),
              trailing: const Icon(Icons.arrow_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => Provider<Client>.value(
                    value: client,
                    child: SoFurryFolderPoolPage(folder: folder),
                  ),
                ),
              ),
            ),
          const Divider(),
        ],
      );
    }
    if (isYerfHost(client.host)) {
      // Each artist's posts are a synthetic pool (Okami,
      // 2026-12-09); the gallery slug rides in sources.
      final String? slug = post.sources.isEmpty
          ? null
          : parseYerfLink(post.sources.first)?.slug;
      if (slug == null) return const SizedBox.shrink();
      final YerfArtistPool pool = YerfArtistPool(
        slug: slug,
        name: post.uploaderName ?? slug,
        cover: post.preview ?? post.sample,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          ListTile(
            leading: _poolCover(
              post.preview ?? post.sample,
              kind: postMediaKind(post),
            ),
            title: Text(pool.name, maxLines: 2),
            subtitle: Text(context.tr('Artist pool · Open pool')),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => Provider<Client>.value(
                  value: client,
                  child: YerfArtistPoolPage(pool: pool),
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      );
    }
    if (isFListHost(client.host)) {
      // The images linked to this character are its pool
      // (Okami, 2026-12-11).
      final String? name = post.uploaderName?.trim();
      if (name == null || name.isEmpty) return const SizedBox.shrink();
      final FListCharacterPool pool = FListCharacterPool(name: name);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          ListTile(
            // Pool cover is the character's profile image,
            // not this linked image (Okami, 2026-12-11).
            leading: _poolCover(pool.cover, kind: postMediaKind(post)),
            title: Text(pool.name, maxLines: 2),
            subtitle: Text(context.tr('Character pool · Open pool')),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => Provider<Client>.value(
                  value: client,
                  child: FListCharacterPoolPage(pool: pool),
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      );
    }
    if (isBoothHost(client.host) || isItchHost(client.host)) {
      // A multi-image BOOTH item is a pool (Okami,
      // 2026-12-11 night, item 8483779): its images chain
      // in the shared pool reader, like a multi-image
      // Pixiv work. The item stays a normal post too.
      final int? rootId = post.relationships.children.isNotEmpty
          ? post.id
          : post.relationships.parentId;
      if (rootId == null) return const SizedBox.shrink();
      final int imageCount = post.relationships.children.isNotEmpty
          ? post.relationships.children.length + 1
          : 0;
      final String title = post.description.split('\n').first.trim().isEmpty
          ? isItchHost(client.host)
                ? 'itch.io project'
                : 'BOOTH item'
          : post.description.split('\n').first.trim();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          ListTile(
            leading: _poolCover(
              post.preview ?? post.sample,
              kind: postMediaKind(post),
            ),
            title: Text(title, maxLines: 2),
            subtitle: Text(
              imageCount > 0 ? '$imageCount images · Open pool' : 'Open pool',
            ),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => Provider<Client>.value(
                  value: client,
                  child: SyntheticChainPoolPage(
                    title: title,
                    rootId: rootId,
                    poolKey: 'booth-item:$rootId',
                    shareUrl: boothItemUrl(rootId),
                  ),
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      );
    }
    if (JsonGallerySpecs.instance.forHost(client.host) != null) {
      // §277: a JSON item with `images` is a pool, like a
      // multi-image Pixiv/BOOTH work; its extra images are
      // the child pages chained in order.
      final int? rootId = post.relationships.children.isNotEmpty
          ? post.id
          : post.relationships.parentId;
      if (rootId == null) return const SizedBox.shrink();
      final int imageCount = post.relationships.children.isNotEmpty
          ? post.relationships.children.length + 1
          : 0;
      final String title = post.description.split('\n').first.trim().isEmpty
          ? 'Gallery item'
          : post.description.split('\n').first.trim();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RelationHeader(title: context.tr('Pools')),
          ListTile(
            leading: _poolCover(
              post.preview ?? post.sample,
              kind: postMediaKind(post),
            ),
            title: Text(title, maxLines: 2),
            subtitle: Text(
              imageCount > 0 ? '$imageCount images · Open pool' : 'Open pool',
            ),
            trailing: const Icon(Icons.arrow_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => Provider<Client>.value(
                  value: client,
                  child: SyntheticChainPoolPage(
                    title: title,
                    rootId: rootId,
                    poolKey: 'json-gallery:$rootId',
                    shareUrl: post.sources.firstOrNull,
                  ),
                ),
              ),
            ),
          ),
          const Divider(),
        ],
      );
    }
    final List<int> pools = post.pools ?? const [];
    if (pools.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RelationHeader(title: context.tr('Pools')),
        ...pools.map((id) => PoolRelationTile(id: id)),
        const Divider(),
      ],
    );
  }
}

/// A comic/series tag shown like an e621 pool: its name, how many
/// images it holds, and a preview of its first image in reading
/// (oldest-first) order. Tapping it opens the comic's images oldest
/// first.
class PhilomenaPoolRelationTile extends StatelessWidget {
  const PhilomenaPoolRelationTile({super.key, required this.tag});

  final String tag;

  static const double previewSize = 56;

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    // The tag name holds spaces (`comic:friendship is dragons`);
    // searches split on whitespace, so the query uses underscores,
    // which Philomena reads as spaces in tag names.
    final String queryTag = tag.replaceAll(' ', '_');
    void open() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => Provider<Client>.value(
          value: client,
          child: PostsPage(params: PostParams(tags: '$queryTag order:id')),
        ),
      ),
    );

    return QueryBuilder(
      query: Query(
        cache: client.posts.queryCache,
        key: [...client.posts.queryKey, 'philomena_pool', tag],
        queryFn: () => client.posts.philomenaPool(tag: tag),
      ),
      builder: (context, state) {
        final int? total = state.data?.total;
        final Post? first = state.data?.first;
        return InkWell(
          onTap: open,
          child: Row(
            children: [
              if (first != null)
                PostRelationPreview(
                  id: first.id,
                  size: previewSize,
                  onTap: open,
                )
              else
                RelationPreviewCard(
                  size: previewSize,
                  onTap: open,
                  child: RelationPreviewIcon(
                    icon: state.error != null
                        ? Icons.warning_amber_outlined
                        : null,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tagToName(tag),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    CrossFade(
                      showChild: total != null,
                      child: total == null
                          ? const SizedBox.shrink()
                          : Text(
                              '$total ${total == 1 ? 'post' : 'posts'}',
                              style: TextStyle(color: dimTextColor(context)),
                            ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_right),
            ],
          ),
        );
      },
    );
  }
}

/// Pool shown with its name and size, previewed by its first post.
class PoolRelationTile extends StatelessWidget {
  const PoolRelationTile({super.key, required this.id});

  final int id;

  static const double previewSize = 56;

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    void open() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => preserveClientRoute(context, PoolLoadingPage(id)),
      ),
    );

    return QueryBuilder(
      query: client.pools.useGet(id: id),
      builder: (context, state) {
        final Pool? pool = state.data;
        final int? preview = pool?.postIds.firstOrNull;
        return InkWell(
          onTap: open,
          child: Row(
            children: [
              if (preview != null)
                PostRelationPreview(id: preview, size: previewSize, onTap: open)
              else
                RelationPreviewCard(
                  size: previewSize,
                  onTap: open,
                  child: RelationPreviewIcon(
                    icon: state.error != null
                        ? Icons.warning_amber_outlined
                        : null,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pool == null ? '#$id' : tagToName(pool.name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    CrossFade(
                      showChild: pool != null,
                      child: pool == null
                          ? const SizedBox.shrink()
                          : Text(
                              '${pool.postCount} ${pool.postCount == 1 ? 'post' : 'posts'}',
                              style: TextStyle(color: dimTextColor(context)),
                            ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_right),
            ],
          ),
        );
      },
    );
  }
}
