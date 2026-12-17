import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Kind of a post for badges/play signs, classified by the real
/// file/extension first so a video with a JPG thumbnail (or a
/// container this platform cannot play) still reads as video.
MediaKind postMediaKind(PostSummary post) {
  // Reading posts carry a JPG cover/avatar: the ext wins, so
  // the corner sign is the book, never the image icon.
  if (post.ext == 'txt') return MediaKind.book;
  // Pixiv ugoira: some payloads carry only the Ugoira tag,
  // no illustType/ext (Okami 2026-12-11) — still video.
  if (post.ext == 'ugoira' ||
      post.allTags.any((tag) => tag.toLowerCase() == 'ugoira')) {
    return MediaKind.video;
  }
  // Yerf archive GIFs are still images: no play sign in pools.
  if (post.ext == 'gif' &&
      [
        post.file,
        post.sample,
        post.preview,
      ].any((url) => url != null && isYerfHost(url))) {
    return MediaKind.image;
  }
  final MediaKind kind = mediaKindForNames([
    post.ext,
    post.file,
    post.sample,
    post.preview,
  ]);
  return kind == MediaKind.file
      ? switch (post.type) {
          PostType.video => MediaKind.video,
          PostType.audio => MediaKind.audio,
          PostType.image => MediaKind.image,
          PostType.unsupported => MediaKind.web,
        }
      : kind;
}

class PostImageTile extends StatelessWidget {
  const PostImageTile({
    super.key,
    required this.post,
    this.size,
    this.fit,
    this.showProgress,
    this.withLowRes,
    this.onTap,
    this.bottomBar,
    this.rectangular = false,
    this.prominentVideo = false,
    this.exactSize = false,
  });

  final Post post;
  final VoidCallback? onTap;
  final PostImageSize? size;
  final BoxFit? fit;
  final bool? showProgress;
  final bool? withLowRes;
  final Widget? bottomBar;

  /// Square corners (pool reader pages): no cut corners.
  final bool rectangular;

  /// Large reader page: a video also gets a centered play sign,
  /// not only the corner badge.
  final bool prominentVideo;

  /// Reader pages load exactly [size] (§141).
  final bool exactSize;

  @override
  Widget build(BuildContext context) {
    if (isSkeleton(context)) {
      final CardThemeData card = Theme.of(context).cardTheme;
      final ShapeBorder? shape = card.shape;
      return Padding(
        padding: card.margin ?? const EdgeInsets.all(4),
        child: Bone(
          width: double.infinity,
          height: double.infinity,
          borderRadius: shape is RoundedRectangleBorder
              ? shape.borderRadius
              : BorderRadius.circular(AppStyle.of(context).smallRadius),
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      // Reader pages: no card surface behind the contained
      // image, so no grey box under a long page.
      color: rectangular ? Colors.transparent : null,
      elevation: rectangular ? 0 : null,
      shape: rectangular ? const RoundedRectangleBorder() : null,
      child: SelectionItemOverlay(
        item: post,
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: PostTileOverlay(
                    post: post,
                    child: ContentHero(
                      tag: post.link,
                      content: FittedContent(
                        fit: fit ?? BoxFit.cover,
                        aspectRatio: post.safeAspectRatio,
                      ),
                      child: _videoPreview(post)
                          ? PostVideoThumbnail(
                              post: post,
                              fit: fit ?? BoxFit.cover,
                            )
                          : post.type == PostType.video && !_hasImageCover(post)
                          ? PostAudioCover(
                              post: post,
                              fit: fit ?? BoxFit.cover,
                              fallbackIcon: Icons.play_arrow,
                            )
                          : post.type == PostType.audio
                          ? PostAudioCover(post: post, fit: fit ?? BoxFit.cover)
                          : post.ext == 'txt'
                          ? PostAudioCover(
                              post: post,
                              fit: fit ?? BoxFit.cover,
                              fallbackIcon: Icons.menu_book,
                            )
                          : post.type == PostType.unsupported
                          ? PostAudioCover(
                              post: post,
                              fit: fit ?? BoxFit.cover,
                              fallbackIcon: mediaKindIcon(postMediaKind(post)),
                            )
                          : PostImageWidget(
                              post: post,
                              // §145: sample again (sharp,
                              // decode capped by cacheSize);
                              // the small thumbnail only
                              // bridges while it loads.
                              // §499: no sample (e621 small
                              // posts) must not make every
                              // Home/bookmark tile download
                              // the original file — the
                              // preview is tile-sized and
                              // paints at once; the detail
                              // still loads the full image.
                              // With a sample, the preview
                              // bridges while it arrives
                              // instead of a white/black tile.
                              size:
                                  size ??
                                  (post.sample == null && post.preview != null
                                      ? PostImageSize.preview
                                      : PostImageSize.sample),
                              fit: fit ?? BoxFit.cover,
                              showProgress: showProgress ?? false,
                              withLowRes: withLowRes ?? true,
                              cacheSize: context.watch<ImageCacheSize?>()?.size,
                            ),
                    ),
                  ),
                ),
                if (bottomBar != null) bottomBar!,
              ],
            ),
            Positioned(top: 4, right: 4, child: PostImageTag(post: post)),
            if (prominentVideo && postMediaKind(post) == MediaKind.video)
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: Material(
                      color: Colors.black38,
                      shape: CircleBorder(),
                      child: Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(
                          Icons.play_arrow,
                          color: Colors.white,
                          size: 54,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (onTap != null)
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
          ],
        ),
      ),
    );
  }
}

class PostImageTag extends StatelessWidget {
  const PostImageTag({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return MediaKindBadge(kind: postMediaKind(post));
  }
}

class PostTileOverlay extends StatelessWidget {
  const PostTileOverlay({super.key, required this.post, required this.child});

  final PostSummary post;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (postFileIcon(context, post)) {
    final IconData icon => Center(
      child: Icon(icon, color: dimTextColor(context)),
    ),
    null => child,
  };
}

class PostInfoBar extends StatelessWidget {
  const PostInfoBar({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return IconTheme(
      data: Theme.of(context).iconTheme.copyWith(size: 16),
      child: ColoredBox(
        color: Theme.of(context).cardColor,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(post.score.toString()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(
                            post.score >= 0
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                            color: switch (post.vote) {
                              1 => Colors.deepOrange,
                              -1 => Colors.blue,
                              _ => null,
                            },
                          ),
                        ),
                      ],
                    ),
                    if (supportsPostFavorite(
                      context.read<Client>().identity.host,
                      headers: context.read<Client>().identity.headers,
                    ))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(post.favCount.toString()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              Icons.favorite,
                              color: post.isFavorited
                                  ? Colors.pinkAccent
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${post.commentCount}'),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(Icons.comment),
                        ),
                      ],
                    ),
                    LocalBookmarkButton(post: post, compact: true),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(post.rating.name.toUpperCase()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: post.rating.icon,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// True when the post is a video whose preview is itself a video
/// file (Derpibooru serves video thumbnails as `.webm`): the image
/// widget cannot decode those, so the tile shows a paused video
/// thumbnail instead. Posts with a static preview keep the image
/// path.
bool _hasImageCover(PostSummary post) {
  bool imageLike(String? url) {
    if (url == null || url.isEmpty) return false;
    final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return !const {
      '.mp3',
      '.ogg',
      '.oga',
      '.opus',
      '.wav',
      '.flac',
      '.m4a',
      '.aac',
      '.mp4',
      '.webm',
      '.mov',
      '.mkv',
      '.avi',
      '.m3u8',
    }.any(path.endsWith);
  }

  return imageLike(post.preview) || imageLike(post.sample);
}

bool _videoPreview(PostSummary post) {
  final String? preview = post.preview;
  return post.type == PostType.video &&
      preview != null &&
      (preview.endsWith('.webm') || preview.endsWith('.mp4'));
}

void defaultPushPostDetail(BuildContext context, Post post) {
  int? cacheSize = context.read<ImageCacheSize>().size;
  final params = context.read<PostParamsController?>();
  final filter = context.read<PostFilter?>();
  final Client? client = context.read<Client?>();
  // §467: every Gallery source opens the swipeable detail
  // gallery. Partial list items (FurAffinity carries only the
  // thumb) fetch their full detail inside their page of the
  // gallery (PostLoadingPage), so swiping to the previous/next
  // post works there too instead of a single-post route.
  Navigator.of(context).push(
    DismissRoute<void>(
      builder: (context) => ImageCacheSizeProvider(
        size: cacheSize,
        child: PostRouteScope(
          params: params,
          filter: filter,
          client: client,
          child: params != null
              ? PostDetailGallery(initialPostId: post.id)
              : PostDetail(post: post),
        ),
      ),
    ),
  );
}

class PostTile extends StatelessWidget {
  const PostTile({super.key, required this.post, this.onTap});

  final Post post;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget tile = PostImageTile(
      post: post,
      onTap: onTap ?? () => defaultPushPostDetail(context, post),
      bottomBar: ValueListenableBuilder<bool>(
        valueListenable: context.watch<Settings>().showPostInfo,
        builder: (context, value, child) =>
            value ? PostInfoBar(post: post) : const SizedBox(),
      ),
    );
    // §606: on desktop / large tablet a post tile can be
    // dragged (press-hold, so click and long-press menus
    // stay intact) onto a tab, the split panel or a
    // compatible section. It carries its panel's exact
    // mode + source/account.
    if (MediaQuery.sizeOf(context).width < 1024) return tile;
    final DrawerModeScope? scope = DrawerModeScope.maybeOf(context);
    return LongPressDraggable<FluffyDragItem>(
      data: FluffyDragItem(
        post: post,
        mode: scope?.mode ?? DrawerMode.viewer,
        identityId: scope?.identityId ?? 0,
      ),
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: 120,
          height: 120,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: PostImageTile(post: post),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );
  }
}

/// One pool page in the large-image reader: full page at the
/// available width, natural aspect, never cropped. Sources
/// without real dimensions (Tailspace pages arrive 400x400)
/// used to render in a square box with BoxFit.cover, cutting
/// vertical pages top and bottom; the page image itself is
/// resolved for its intrinsic aspect instead.
class PostComicTile extends StatefulWidget {
  const PostComicTile({
    super.key,
    required this.post,
    this.onTap,
    this.size = PostImageSize.file,
    this.keepAlive = false,
  });

  final Post post;
  final VoidCallback? onTap;

  /// Tier this reader page loads (§141): Read down passes
  /// [postComicReadDownSize], Sideways/fullscreen keep file.
  final PostImageSize size;

  /// Keep the loaded page alive in Read down / Sideways so
  /// scrolling back never reloads it (§141).
  final bool keepAlive;

  @override
  State<PostComicTile> createState() => _PostComicTileState();
}

class _PostComicTileState extends State<PostComicTile>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => widget.keepAlive;

  double? _intrinsicAspect;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((image, _) {
    final double aspect = image.image.width / image.image.height;
    image.dispose();
    if (mounted && aspect > 0 && aspect != _intrinsicAspect) {
      setState(() => _intrinsicAspect = aspect);
    }
  }, onError: (_, _) {});

  // Probe the file the tile actually displays: a sample or
  // preview with a different aspect (cropped mini) sized the
  // box taller than the contained image and left a grey
  // band under a long page (Okami, 2026-12-12).
  // §556: probe exactly the URL the tile paints
  // (postImageDisplayUrl): a FurAffinity pool page paints
  // the @600 detail thumb at the page's real aspect, but
  // probing the cropped list thumb sized the box to the
  // crop and the image never adapted to the width.
  String? get _probeUrl => postImageDisplayUrl(widget.post, widget.size);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(PostComicTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id ||
        oldWidget.post.sample != widget.post.sample ||
        oldWidget.post.file != widget.post.file ||
        oldWidget.post.preview != widget.post.preview ||
        oldWidget.size != widget.size) {
      _intrinsicAspect = null;
      _resolve();
    }
  }

  void _resolve() {
    _stream?.removeListener(_listener);
    _stream = null;
    final String? url = _probeUrl;
    if (url == null || widget.post.type == PostType.video) return;
    // §554 E-Hentai sprite thumb: the page aspect is the
    // crop rect's, never the shared sheet's.
    final ({int x, int y, int w, int h})? crop = mediaSpriteCrop(url);
    if (crop != null) {
      _intrinsicAspect = crop.w / crop.h;
      return;
    }
    _stream = CachedNetworkImageProvider(
      resolveMediaUrl(url),
      cacheKey: url,
      headers: mediaHttpHeaders(url),
      cacheManager: context.read<BaseCacheManager>(),
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final Post post = widget.post;
    final double aspect =
        _intrinsicAspect ?? (post.height > 0 ? post.safeAspectRatio : 1);
    return AspectRatio(
      aspectRatio: aspect,
      child: PostImageTile(
        post: post,
        size: post.type == PostType.video ? PostImageSize.sample : widget.size,
        exactSize: true,
        fit: BoxFit.contain,
        rectangular: true,
        prominentVideo: true,
        withLowRes: true,
        showProgress: false,
        onTap: widget.onTap ?? () => defaultPushPostDetail(context, post),
      ),
    );
  }
}

class PostFeedTile extends StatelessWidget {
  const PostFeedTile({super.key, required this.post, this.compact = false});

  final Post post;

  /// Half-width Gallery Timeline column (§232): same
  /// Timeline format, action row scaled down to fit instead
  /// of overflowing.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    int? cacheSize = context.read<ImageCacheSize>().size;

    Widget actions() {
      final bool canFavorite = supportsPostFavorite(
        context.read<Client>().identity.host,
        headers: context.read<Client>().identity.headers,
      );
      return Dimmed(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.comment),
                  // Thread sources (Bluesky/Twitter/Reddit) open
                  // the comment-style thread view, not the
                  // generic comments page that throws for them.
                  onPressed: () => pushPostComments(context, post),
                ),
                const SizedBox(width: 12),
                Text(post.commentCount.toString()),
              ],
            ),
            MutationBuilder(
              mutation: context.watch<Client>().posts.useVote(id: post.id),
              builder: (context, state, mutate) {
                final client = context.watch<Client>();
                final messenger = ScaffoldMessenger.of(context);
                final enabled = client.hasLogin && !state.isLoading;

                return VoteDisplay(
                  vote: post.vote,
                  score: post.score,
                  onUpvote: enabled
                      ? (isLiked) async {
                          if ((await mutate((
                            upvote: true,
                            replace: !isLiked,
                          ))).isError) {
                            messenger.showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 1),
                                content: Text(
                                  'Failed to upvote Post #${post.id}',
                                ),
                              ),
                            );
                            return isLiked;
                          }
                          return !isLiked;
                        }
                      : null,
                  onDownvote: enabled
                      ? (isLiked) async {
                          if ((await mutate((
                            upvote: false,
                            replace: !isLiked,
                          ))).isError) {
                            messenger.showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 1),
                                content: Text(
                                  'Failed to downvote Post #${post.id}',
                                ),
                              ),
                            );
                            return isLiked;
                          }
                          return !isLiked;
                        }
                      : null,
                );
              },
            ),
            if (canFavorite)
              Row(
                children: [
                  FavoriteButton(post: post),
                  const SizedBox(width: 4),
                  Text(post.favCount.toString()),
                ],
              ),
            LocalBookmarkButton(post: post),
            IconButton(
              icon: const Icon(Icons.share),
              // §491: same format chooser as the detail.
              onPressed: () => shareOrExportPostSummary(
                context,
                post,
                export: false,
                shareUrl: postPageUrl(
                  post: post,
                  host: context.read<Client>().identity.host,
                ),
                host: context.read<Client>().identity.host,
              ),
            ),
          ],
        ),
      );
    }

    Widget menu() {
      return PopupMenuButton<VoidCallback>(
        icon: Icon(Icons.more_vert, color: dimTextColor(context)),
        iconSize: 18,
        onSelected: (value) => value(),
        itemBuilder: (context) => [
          // §491: Share/Export with the format chooser,
          // like the detail menu.
          PopupMenuTile(
            value: () async => shareOrExportPostSummary(
              context,
              post,
              export: false,
              shareUrl: postPageUrl(
                post: post,
                host: context.read<Client>().identity.host,
              ),
              host: context.read<Client>().identity.host,
            ),
            title: context.tr('Share'),
            icon: Icons.share,
          ),
          PopupMenuTile(
            value: () async => shareOrExportPostSummary(
              context,
              post,
              export: true,
              shareUrl: postPageUrl(
                post: post,
                host: context.read<Client>().identity.host,
              ),
              host: context.read<Client>().identity.host,
            ),
            title: context.tr('Export'),
            icon: Icons.file_download_outlined,
          ),
          if (post.file != null)
            PopupMenuTile(
              value: () => postDownloadingNotification(context, {post}),
              title: context.tr('Download'),
              icon: Icons.file_download,
            ),
          PopupMenuTile(
            value: () => LocalPostBookmarks.instance.toggle(
              post: post,
              host: context.read<Client>().identity.host,
              url: postPageUrl(
                post: post,
                host: context.read<Client>().identity.host,
              ),
            ),
            title:
                LocalPostBookmarks.instance.isBookmarked(
                  host: context.read<Client>().identity.host,
                  postId: post.id,
                )
                ? 'Remove local bookmark'
                : 'Bookmark locally',
            icon: Icons.bookmark_border,
          ),
          PopupMenuTile(
            value: () => launch(
              postPageUrl(
                post: post,
                host: context.read<Client>().identity.host,
              ),
            ),
            title: context.tr('Browse'),
            icon: Icons.open_in_browser,
          ),
          PopupMenuTile(
            value: () async {
              final String url = postPageUrl(
                post: post,
                host: context.read<Client>().identity.host,
              );
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 2),
                    content: Text('Copied URL: $url'),
                  ),
                );
              }
            },
            title: context.tr('Copy URL'),
            icon: Icons.link,
          ),
        ],
      );
    }

    Widget image() {
      final params = context.read<PostParamsController?>();
      final filter = context.read<PostFilter?>();
      final Client? client = context.read<Client?>();
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 400),
        child: AspectRatio(
          aspectRatio: max(post.safeAspectRatio, 0.9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              PostImageTile(
                post: post,
                // A FurAffinity list post only carries its @200
                // thumb: at Timeline width that is blurry, so ask
                // for the file size, which stands in the @600
                // detail thumb (with the served sizes as fallback).
                size: isFurAffinityPartialPost(post)
                    ? PostImageSize.file
                    : null,
                onTap: () => Navigator.of(context).push(
                  DismissRoute<void>(
                    builder: (context) => ImageCacheSizeProvider(
                      size: cacheSize,
                      child: PostRouteScope(
                        params: params,
                        filter: filter,
                        client: client,
                        child: params != null
                            ? PostFullscreenGallery(initialPostId: post.id)
                            : PostFullscreen(post: post),
                      ),
                    ),
                  ),
                ),
              ),
              // §583 Timeline: source bubble on top of the
              // image with the kind/category bubble beside
              // it, same as Feeds (§581).
              Positioned(
                top: 4,
                left: 4,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Colors.black45,
                          shape: BoxShape.circle,
                        ),
                        child: SiteFavicon(
                          url: context.read<Client>().identity.host,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    MediaKindBadge(kind: postMediaKind(post)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => defaultPushPostDetail(context, post),
            child: Padding(
              padding: const EdgeInsets.all(8).copyWith(bottom: 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 4),
                      Expanded(
                        child: TimedText(
                          // A FurAffinity list post's date is the
                          // epoch partial marker; the real Posted
                          // time is encoded in its thumbnail URL.
                          created: post.createdAt.millisecondsSinceEpoch == 0
                              ? furAffinityThumbnailDate(
                                      post.sample ?? post.preview,
                                    ) ??
                                    post.createdAt
                              : post.createdAt,
                          child: DefaultTextStyle(
                            style: Theme.of(context).textTheme.bodyMedium!
                                .copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                            child: ArtistName(post: post),
                          ),
                        ),
                      ),
                      menu(),
                    ],
                  ),
                  if (post.description.isNotEmpty)
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: DText(post.description.ellipse(200)),
                          ),
                        ),
                      ],
                    ),
                  // Text-only Timeline posts show their text
                  // only — never a placeholder for an image
                  // that does not exist.
                  if (post.file != null ||
                      (post.sample?.isNotEmpty ?? false) ||
                      (post.preview?.isNotEmpty ?? false))
                    image(),
                  const SizedBox(height: 8),
                  if (compact)
                    FittedBox(fit: BoxFit.scaleDown, child: actions())
                  else
                    actions(),
                ],
              ),
            ),
          ),
        ),
        const Divider(indent: 8, endIndent: 8),
      ],
    );
  }
}
