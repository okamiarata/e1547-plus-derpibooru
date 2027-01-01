import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §638: local Subscribe bubble on a pool tile, before
/// opening it — white when not subscribed, accent/yellow
/// when subscribed (same state as the pool About). Acts
/// on the exact [host]/[poolKey]; tapping never opens.
class PoolSubscribeBubble extends StatelessWidget {
  const PoolSubscribeBubble({
    super.key,
    required this.host,
    required this.poolKey,
    required this.title,
    this.artist,
    this.cover,
    this.coverExt,
    this.count,
    this.url,
  });

  final String host;
  final String poolKey;
  final String title;
  final String? artist;
  final String? cover;
  final String? coverExt;
  final int? count;
  final String? url;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ContentMarks.instance.version,
      builder: (context, _, _) {
        final bool sub = ContentMarks.instance.isPoolSubscribed(
          host: host,
          poolKey: poolKey,
        );
        return Material(
          color: Colors.black45,
          shape: const CircleBorder(),
          child: IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 36),
            icon: Icon(
              sub ? Icons.person_remove_alt_1 : Icons.person_add_alt_1,
              color: sub ? Theme.of(context).colorScheme.primary : Colors.white,
              size: 20,
            ),
            tooltip: sub ? 'Unsubscribe' : 'Subscribe',
            onPressed: () async {
              await ContentMarks.instance.togglePoolSubscription(
                host: host,
                poolKey: poolKey,
                title: title,
                artist: artist,
                cover: cover,
                coverExt: coverExt,
                count: count,
                url: url,
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 2),
                    content: Text(
                      sub ? 'Unsubscribed locally' : 'Subscribed locally',
                    ),
                  ),
                );
              }
            },
          ),
        );
      },
    );
  }
}

/// §498: pools wear the agreed post design (ElementTile,
/// §414): cover fills the tile, title/count on the
/// semi-transparent strip, section icon top-right and the
/// pool prompt on long-press / the strip ⋮ — never a solid
/// info block under the cover.
class PoolTile extends StatelessWidget {
  const PoolTile({super.key, required this.pool, this.onPressed});

  final Pool pool;
  final VoidCallback? onPressed;

  static const double titleLineHeight = 20;

  @override
  Widget build(BuildContext context) {
    final TileLayoutData layout = TileLayout.of(context);
    final bool staggered = layout.stagger == GridQuilt.vertical;
    final Client client = context.watch<Client>();
    // Philomena pools are comic:/series: tags, so they carry no post
    // ids; their cover is the first image of the tag instead.
    final bool philomenaCover =
        isPhilomenaHost(client.host) && pool.postIds.isEmpty;
    // A Philomena pool name is one multi-word tag
    // ("comic:adorkable twilight and friends"); tagToName would split
    // it on spaces and join it with commas, so show the name as-is.
    final String titleText = isPhilomenaHost(client.host)
        ? pool.name.replaceAll('_', ' ')
        : tagToName(pool.name);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AspectRatio(
        aspectRatio: staggered
            ? PostGhost.ratios[pool.id.abs() % PostGhost.ratios.length]
            : 1 / layout.tileHeightFactor,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ElementTile(
              cover: philomenaCover
                  ? PhilomenaPoolCover(tag: pool.name)
                  : PoolCover(id: pool.postIds.firstOrNull),
              title: titleText,
              subtitle: '${pool.postCount} posts',
              sectionIcon: Icons.auto_stories,
              sourceIcon: SiteFavicon(url: client.identity.host, size: 18),
              topLeftAction: PoolSubscribeBubble(
                host: client.identity.host,
                poolKey: 'pool:${pool.id}',
                title: titleText,
                artist: pool.description.isEmpty ? null : pool.description,
                count: pool.postCount,
                url: client.withHost(pool.link),
              ),
              onTap: onPressed,
              onLongPress: () => showPoolPrompt(context: context, pool: pool),
              onMenu: () => showPoolPrompt(context: context, pool: pool),
            ),
            // §1397: barra de progreso abajo de la portada
            // en pools ya empezados; el conteo actual del
            // tile es el denominador (páginas nuevas la
            // actualizan). Llave = la del lector (§1396):
            // Philomena por tag, el resto por id.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ReadingProgressCoverBar(
                progressKey: isPhilomenaHost(client.host)
                    ? '${client.identity.host}|poolTag:'
                          '${pool.name.replaceAll(' ', '_')}'
                    : '${client.identity.host}|pool:${pool.id}',
                currentTotal: pool.postCount,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PoolCover extends StatelessWidget {
  const PoolCover({
    super.key,
    required this.id,
    this.adaptive = false,
    this.emptyRatio = 0.8,
  });

  final int? id;
  final bool adaptive;
  final double emptyRatio;

  @override
  Widget build(BuildContext context) {
    final Widget empty = ColoredBox(color: AppStyle.of(context).skeleton);
    Widget shape(Widget child, [double? ratio]) => adaptive
        ? AspectRatio(aspectRatio: ratio ?? emptyRatio, child: child)
        : SizedBox.expand(child: child);
    if (isSkeleton(context)) {
      return shape(const Bone(width: double.infinity, height: double.infinity));
    }
    final int? id = this.id;
    if (id == null) return shape(empty);
    final Client client = context.watch<Client>();
    return QueryBuilder(
      query: client.posts.useGet(id: id, vendored: true),
      builder: (context, state) {
        final Post? post = state.data;
        if (post == null) return shape(empty);
        final FilterController<Post>? filter = context
            .watch<FilterController<Post>?>();
        if (filter != null && !filter.filter(post)) {
          return shape(
            Stack(
              fit: StackFit.expand,
              children: [
                empty,
                Center(child: Icon(Icons.block, color: dimTextColor(context))),
              ],
            ),
          );
        }
        return shape(
          Stack(
            fit: StackFit.expand,
            children: [
              empty,
              PostTileOverlay(
                post: post,
                child: PostImageWidget(
                  post: post,
                  // §145: sharp sample, decode capped by
                  // cacheSize, thumbnail bridges the load.
                  size: PostImageSize.sample,
                  fit: BoxFit.cover,
                  showProgress: false,
                  withLowRes: postSampleIsFile(post),
                  cacheSize: context.watch<ImageCacheSize?>()?.size,
                ),
              ),
            ],
          ),
          post.file == null
              ? emptyRatio
              : (post.safeAspectRatio).clamp(0.6, 1.4),
        );
      },
    );
  }
}

/// Tile for a Philomena gallery: its thumbnail image (or a skeleton
/// while it loads), the title, and the creator's name. Tapping it
/// opens the gallery's images oldest first, the reading order.
class GalleryTile extends StatelessWidget {
  const GalleryTile({super.key, required this.gallery, this.onPressed});

  final PhilomenaGallery gallery;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final TileLayoutData layout = TileLayout.of(context);
    final bool staggered = layout.stagger == GridQuilt.vertical;
    final Client client = context.watch<Client>();
    final Widget empty = ColoredBox(color: AppStyle.of(context).skeleton);
    if (isSkeleton(context)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: AspectRatio(
          aspectRatio: staggered
              ? PostGhost.ratios[gallery.id.abs() % PostGhost.ratios.length]
              : 1 / layout.tileHeightFactor,
          child: const Bone(width: double.infinity, height: double.infinity),
        ),
      );
    }
    final int? thumbnailId = gallery.thumbnailId;
    final Widget cover = thumbnailId == null
        ? empty
        : QueryBuilder(
            query: client.posts.useGet(id: thumbnailId, vendored: true),
            builder: (context, state) {
              final Post? post = state.data;
              if (post == null) return empty;
              return Stack(
                fit: StackFit.expand,
                children: [
                  PostTileOverlay(
                    post: post,
                    child: _philomenaCoverIsVideo(post)
                        ? PostVideoThumbnail(post: post, fit: BoxFit.cover)
                        : PostImageWidget(
                            post: post,
                            size: PostImageSize.preview,
                            fit: BoxFit.cover,
                            showProgress: false,
                            withLowRes: false,
                          ),
                  ),
                ],
              );
            },
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AspectRatio(
        aspectRatio: staggered
            ? PostGhost.ratios[gallery.id.abs() % PostGhost.ratios.length]
            : 1 / layout.tileHeightFactor,
        child: ElementTile(
          cover: cover,
          title: gallery.title,
          subtitle: gallery.creator,
          sectionIcon: Icons.collections_bookmark,
          sourceIcon: SiteFavicon(url: client.identity.host, size: 18),
          onTap: onPressed,
        ),
      ),
    );
  }
}

/// Cover for a Philomena pool tile: Philomena pools are `comic:` /
/// `series:` tags, so the cover is the tag's first image (oldest),
/// fetched with the same search the pool tile on a post detail uses.
/// Renders like [PoolCover] once the image is known.
class PhilomenaPoolCover extends StatelessWidget {
  const PhilomenaPoolCover({
    super.key,
    required this.tag,
    this.adaptive = false,
    this.emptyRatio = 0.8,
  });

  final String tag;
  final bool adaptive;
  final double emptyRatio;

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final Widget empty = ColoredBox(color: AppStyle.of(context).skeleton);
    Widget shape(Widget child, [double? ratio]) => adaptive
        ? AspectRatio(aspectRatio: ratio ?? emptyRatio, child: child)
        : SizedBox.expand(child: child);
    if (isSkeleton(context)) {
      return shape(const Bone(width: double.infinity, height: double.infinity));
    }
    return QueryBuilder(
      query: Query(
        cache: client.posts.queryCache,
        key: [...client.posts.queryKey, 'philomena_pool', tag],
        queryFn: () => client.posts.philomenaPool(tag: tag),
      ),
      builder: (context, state) {
        final Post? post = state.data?.first;
        if (post == null) return shape(empty);
        final FilterController<Post>? filter = context
            .watch<FilterController<Post>?>();
        if (filter != null && !filter.filter(post)) {
          return shape(
            Stack(
              fit: StackFit.expand,
              children: [
                empty,
                Center(child: Icon(Icons.block, color: dimTextColor(context))),
              ],
            ),
          );
        }
        return shape(
          Stack(
            fit: StackFit.expand,
            children: [
              empty,
              PostTileOverlay(
                post: post,
                // Covers use the small thumbnail, not the sample: the
                // sample of a large image is the full-resolution file,
                // which made every cover slow and heavy. A video cover
                // shows the paused player's first frame instead of a
                // black tile (its thumbnail is a webm, which the
                // image widget cannot decode).
                child: _philomenaCoverIsVideo(post)
                    ? PostVideoThumbnail(post: post, fit: BoxFit.cover)
                    : PostImageWidget(
                        post: post,
                        size: PostImageSize.preview,
                        fit: BoxFit.cover,
                        showProgress: false,
                        withLowRes: false,
                      ),
              ),
            ],
          ),
          post.file == null
              ? emptyRatio
              : (post.safeAspectRatio).clamp(0.6, 1.4),
        );
      },
    );
  }
}

bool _philomenaCoverIsVideo(Post post) {
  final String? preview = post.preview;
  return post.type == PostType.video &&
      preview != null &&
      (preview.endsWith('.webm') || preview.endsWith('.mp4'));
}
