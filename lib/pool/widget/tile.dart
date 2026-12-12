import 'package:e1547/client/client.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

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
    final Widget title = Text(
      titleText,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, height: titleLineHeight / 14),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(
                  AppStyle.of(context).smallRadius,
                ),
                child: staggered
                    ? philomenaCover
                          ? PhilomenaPoolCover(
                              tag: pool.name,
                              adaptive: true,
                              emptyRatio:
                                  PostGhost.ratios[pool.id.abs() %
                                      PostGhost.ratios.length],
                            )
                          : PoolCover(
                              id: pool.postIds.firstOrNull,
                              adaptive: true,
                              emptyRatio:
                                  PostGhost.ratios[pool.id.abs() %
                                      PostGhost.ratios.length],
                            )
                    : AspectRatio(
                        aspectRatio: 1 / layout.tileHeightFactor,
                        child: philomenaCover
                            ? PhilomenaPoolCover(tag: pool.name)
                            : PoolCover(id: pool.postIds.firstOrNull),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (staggered)
                      title
                    else
                      SizedBox(
                        height: titleLineHeight * 2,
                        child: Align(
                          alignment: AlignmentDirectional.topStart,
                          child: title,
                        ),
                      ),
                    Text(
                      '${pool.postCount} posts',
                      style: TextStyle(
                        fontSize: 12,
                        color: dimTextColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onPressed,
                onLongPress: () => showPoolPrompt(context: context, pool: pool),
                onSecondaryTap: () =>
                    showPoolPrompt(context: context, pool: pool),
                borderRadius: BorderRadius.circular(
                  AppStyle.of(context).smallRadius,
                ),
              ),
            ),
          ),
        ],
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
              Positioned(
                top: 0,
                right: 0,
                child: MediaKindBadge(kind: postMediaKind(post)),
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
    Widget cover = thumbnailId == null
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
                  Positioned(
                    top: 0,
                    right: 0,
                    child: MediaKindBadge(kind: postMediaKind(post)),
                  ),
                ],
              );
            },
          );
    if (staggered) {
      cover = AspectRatio(
        aspectRatio:
            PostGhost.ratios[gallery.id.abs() % PostGhost.ratios.length],
        child: cover,
      );
    } else {
      cover = AspectRatio(
        aspectRatio: 1 / layout.tileHeightFactor,
        child: cover,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(
                  AppStyle.of(context).smallRadius,
                ),
                child: cover,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      gallery.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 20 / 14),
                    ),
                    Text(
                      gallery.creator,
                      style: TextStyle(
                        fontSize: 12,
                        color: dimTextColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onPressed,
                borderRadius: BorderRadius.circular(
                  AppStyle.of(context).smallRadius,
                ),
              ),
            ),
          ),
        ],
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
              Positioned(
                top: 0,
                right: 0,
                child: MediaKindBadge(kind: postMediaKind(post)),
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
