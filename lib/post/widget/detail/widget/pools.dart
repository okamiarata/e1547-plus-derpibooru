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
    final Client client = context.watch<Client>();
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
          const RelationHeader(title: 'Pools'),
          ...poolTags.map((tag) => PhilomenaPoolRelationTile(tag: tag)),
          const Divider(),
        ],
      );
    }
    if (isTailspaceHost(client.host) &&
        post.sources.any((s) => s.contains('tailspace.com/c/'))) {
      final Pool pool = tailspacePoolFromPost(post);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RelationHeader(title: 'Pools'),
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
    if (client.host.contains('furaffinity') &&
        ((post.pools?.isNotEmpty ?? false) ||
            post.relationships.parentId != null ||
            post.relationships.children.isNotEmpty)) {
      final int root =
          post.pools?.firstOrNull ?? post.relationships.parentId ?? post.id;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const RelationHeader(title: 'Pools'),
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
            subtitle: const Text('Open pool'),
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
    final List<int> pools = post.pools ?? const [];
    if (pools.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const RelationHeader(title: 'Pools'),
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
