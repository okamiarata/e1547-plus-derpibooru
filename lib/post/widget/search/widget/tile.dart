import 'dart:math';

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/published.dart';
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

String _tileHost(BuildContext context) {
  try {
    return context.read<Client>().identity.host;
  } on Object {
    return '';
  }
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
    this.showActions = false,
    this.actionClient,
    this.actionsBookmark = true,
    this.actionsStrip = true,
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

  /// §638: Gallery grid bubbles (like + local bookmark)
  /// over the cover, like Multimedia tiles. Reader/detail
  /// surfaces leave this off.
  final bool showActions;

  /// §638: exact source/account of this post when it is not
  /// the panel's active client (follows timeline).
  final Client? actionClient;

  /// §638: Bookmarks tiles already carry the bookmark in
  /// their strip; only the like bubble is added there.
  final bool actionsBookmark;

  /// §638: translucent title/artist strip with + / ⋮.
  /// Bookmarks tiles already wear their own strip.
  final bool actionsStrip;

  @override
  Widget build(BuildContext context) {
    // §650: clean post tiles hide strip/bubbles live when
    // the Posts-menu switch flips.
    Settings? settings;
    try {
      settings = context.read<Settings?>();
    } on Object catch (_) {
      settings = null;
    }
    if (settings == null || !showActions) {
      return _maybeFirstPage(context, false);
    }
    return ValueListenableBuilder<bool>(
      valueListenable: settings.cleanPostTiles,
      builder: (context, clean, _) => _maybeFirstPage(context, clean),
    );
  }

  /// §682 MangaDex chapter tiles resolve their first page
  /// (data-saver, cached) once visible, instead of every
  /// chapter painting the same manga cover. §703: reader
  /// tiles (read down / sideways, no actions) ask too —
  /// sideways repeated the cover on every chapter while
  /// the grid was correct (Okami, 2026-12-18 20:41 CST).
  /// The cover + chapter badge stay until/if the preview
  /// lands; a chapter whose pages already resolved has no
  /// cover stand-in and asks nothing.
  Widget _maybeFirstPage(BuildContext context, bool clean) {
    // §764: an EH/EX pool page whose thumb never parsed
    // (preview/sample/file all null) painted the
    // broken-image icon in grid, while reader modes
    // resolved the full page and loaded. A visible grid
    // tile resolves its thumb window (gallery HTML, no
    // image quota) like the reader resolves the page.
    if (showActions &&
        isEhentaiPartialPost(post) &&
        post.preview == null &&
        post.sample == null &&
        post.file == null) {
      return _EhentaiThumbTile(
        post: post,
        client: actionClient,
        builder: (display) => _build(context, clean, display),
      );
    }
    final bool coverStandIn = (post.preview ?? '').contains(
      'uploads.mangadex.org/covers/',
    );
    if (!isMangaDexChapterPost(post) || !coverStandIn) {
      return _build(context, clean);
    }
    return _MangaDexFirstPageTile(
      post: post,
      client: actionClient,
      builder: (display) => _build(context, clean, display),
    );
  }

  Widget _build(BuildContext context, bool clean, [Post? displayPost]) {
    final Post post = displayPost ?? this.post;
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
                              // §712: video/audio tiles paint
                              // their thumbnail alone (see
                              // postTileImageSize); stacking
                              // the sample under every video
                              // tile stuttered the scroll.
                              // §759: an E-Hentai pool page in
                              // grid is a sprite-crop thumb;
                              // paint the preview tier alone.
                              // Sample+low-res stacked the same
                              // shared sheet twice per tile and
                              // most tiles timed out in error
                              // while reader modes loaded.
                              size:
                                  size ??
                                  (mediaSpriteCrop(post.preview) != null
                                      ? PostImageSize.preview
                                      : postTileImageSize(post)),
                              fit: fit ?? BoxFit.cover,
                              showProgress: showProgress ?? false,
                              withLowRes:
                                  withLowRes ??
                                  (post.type == PostType.image &&
                                      mediaSpriteCrop(post.preview) == null),
                              cacheSize: context.watch<ImageCacheSize?>()?.size,
                            ),
                    ),
                  ),
                ),
                if (bottomBar != null && !clean) bottomBar!,
              ],
            ),
            // §1398: barra de progreso abajo de la portada
            // en videos/música ya empezados (misma que pools).
            if (!clean &&
                (post.type == PostType.video || post.type == PostType.audio))
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: MediaProgressCoverBar(
                  progressKey: mediaProgressKey(
                    actionClient?.identity.host ?? _tileHost(context),
                    post.id,
                  ),
                ),
              ),
            if (!clean)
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
            // §638: bubbles sit above the open-post tap so
            // liking/bookmarking never opens the detail.
            if (showActions && !clean)
              Positioned(
                top: 4,
                left: 4,
                child: PostTileActions(
                  post: post,
                  client: actionClient,
                  bookmark: actionsBookmark,
                ),
              ),
            if (showActions && actionsStrip && !clean)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: PostTileStrip(post: post, client: actionClient),
              ),
            // §682 chapter badge above the strip: chapters
            // sharing one cover stay tellable apart even
            // before the first-page preview resolves.
            if (showActions && !clean)
              if ((mangaDexChapterBadgeFromPost(post) ??
                      toonkotsuChapterBadgeFromPost(post))
                  case final String badge)
                Positioned(
                  left: 8,
                  bottom: actionsStrip ? 58 : 8,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// §682 visible MangaDex chapter tile: after a short
/// settle (fast scrolling past chapters asks nothing),
/// resolve the first page through the shared cache and
/// swap it in over the manga cover. Disposal cancels the
/// pending ask; failure keeps the cover.
class _MangaDexFirstPageTile extends StatefulWidget {
  const _MangaDexFirstPageTile({
    required this.post,
    required this.client,
    required this.builder,
  });

  final Post post;
  final Client? client;
  final Widget Function(Post display) builder;

  @override
  State<_MangaDexFirstPageTile> createState() => _MangaDexFirstPageTileState();
}

class _MangaDexFirstPageTileState extends State<_MangaDexFirstPageTile> {
  Timer? _settle;
  CancelToken? _cancel;
  String? _firstPage;

  @override
  void initState() {
    super.initState();
    _settle = Timer(const Duration(milliseconds: 400), _resolve);
  }

  @override
  void didUpdateWidget(_MangaDexFirstPageTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _firstPage = null;
      _cancel?.cancel();
      _settle?.cancel();
      _settle = Timer(const Duration(milliseconds: 400), _resolve);
    }
  }

  Future<void> _resolve() async {
    if (!mounted) return;
    final Client? client = widget.client ?? context.read<Client?>();
    if (client == null) return;
    _cancel = CancelToken();
    final String? url = await mangaDexFirstPagePreview(
      client.dio,
      widget.post,
      cancelToken: _cancel,
    );
    if (!mounted || url == null) return;
    setState(() => _firstPage = url);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _cancel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String? url = _firstPage;
    return widget.builder(
      url == null
          ? widget.post
          : widget.post.copyWith(file: url, sample: url, preview: url),
    );
  }
}

/// §764 visible EH/EX grid tile with no thumb: after a
/// short settle, resolve the page thumb through byIds
/// (gallery HTML window, cached, no quota) and swap it
/// in. Failure keeps the honest icon; disposal cancels.
class _EhentaiThumbTile extends StatefulWidget {
  const _EhentaiThumbTile({
    required this.post,
    required this.client,
    required this.builder,
  });

  final Post post;
  final Client? client;
  final Widget Function(Post display) builder;

  @override
  State<_EhentaiThumbTile> createState() => _EhentaiThumbTileState();
}

class _EhentaiThumbTileState extends State<_EhentaiThumbTile> {
  Timer? _settle;
  CancelToken? _cancel;
  Post? _resolved;

  @override
  void initState() {
    super.initState();
    _settle = Timer(const Duration(milliseconds: 400), _resolve);
  }

  @override
  void didUpdateWidget(_EhentaiThumbTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.id != widget.post.id) {
      _resolved = null;
      _cancel?.cancel();
      _settle?.cancel();
      _settle = Timer(const Duration(milliseconds: 400), _resolve);
    }
  }

  Future<void> _resolve() async {
    if (!mounted) return;
    final Client? client = widget.client ?? context.read<Client?>();
    if (client == null || !isEhentaiFamilyHost(client.identity.host)) {
      return;
    }
    _cancel = CancelToken();
    try {
      final List<Post> found = await client.posts.byIds(
        ids: [widget.post.id],
        cancelToken: _cancel,
      );
      if (!mounted) return;
      for (final Post post in found) {
        if (post.id == widget.post.id && post.preview != null) {
          setState(() => _resolved = post);
          return;
        }
      }
    } on Object {
      // Keep the honest icon; reopening retries.
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    _cancel?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_resolved ?? widget.post);
}

class PostImageTag extends StatelessWidget {
  const PostImageTag({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    return MediaKindBadge(kind: postMediaKind(post));
  }
}

/// §638: like + local bookmark bubbles on a Gallery tile,
/// same dark circle as Multimedia's ElementTile heart.
/// Like only when the exact account can sync it (source +
/// session, no empty circle); bookmark is local and always
/// available. Both act on the post's own source/account
/// and share the detail's optimistic cache/bookmark store.
class PostTileActions extends StatelessWidget {
  const PostTileActions({
    super.key,
    required this.post,
    this.client,
    this.bookmark = true,
  });

  final Post post;
  final Client? client;
  final bool bookmark;

  @override
  Widget build(BuildContext context) {
    // While multi-selecting, taps belong to selection.
    final SelectionLayoutData<Post>? selection = SelectionLayout.maybeOf<Post>(
      context,
    );
    if (selection != null && selection.selections.isNotEmpty) {
      return const SizedBox.shrink();
    }
    final Client? exact = client ?? context.read<Client?>();
    if (exact == null) return const SizedBox.shrink();
    Widget bubble(Widget child) => Material(
      color: Colors.black45,
      shape: const CircleBorder(),
      child: SizedBox(width: 36, height: 36, child: Center(child: child)),
    );
    return Provider<Client>.value(
      value: exact,
      child: IconTheme(
        data: const IconThemeData(color: Colors.white, size: 20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // §720: MangaDex has no likes — the heart
            // bubble is the Library Status button (guest
            // too, §714 local); Bookmarks stays.
            if (postIsMangaDexManga(context, post)) ...[
              bubble(MangaDexStatusButton(post: post, compact: true)),
              if (bookmark) const SizedBox(width: 6),
            ] else if (postIsToonkotsuManga(context, post)) ...[
              // §720: ToonKotsu Liked heart + Status too.
              bubble(ToonkotsuLikeButton(post: post, compact: true)),
              const SizedBox(width: 6),
              bubble(MangaDexStatusButton(post: post, compact: true)),
              if (bookmark) const SizedBox(width: 6),
            ] else if (canShowTileFavorite(exact)) ...[
              bubble(FavoriteButton(post: post)),
              if (bookmark) const SizedBox(width: 6),
            ],
            if (bookmark)
              bubble(
                // §1168: same 20px glyph / 36px target as
                // the heart bubble beside it, centered.
                LocalBookmarkButton(
                  post: post,
                  host: exact.identity.host,
                  compact: true,
                  size: 20,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// §638: translucent strip on a Gallery tile — title and
/// artist on the left, quick-save "+" and options "⋮"
/// plain icons on the right (§649: no bubble over the
/// strip), same menus as the post detail.
/// Buttons act on the exact source/account and never open
/// the post.
class PostTileStrip extends StatelessWidget {
  const PostTileStrip({super.key, required this.post, this.client});

  final Post post;
  final Client? client;

  @override
  Widget build(BuildContext context) {
    final Client? exact = client ?? context.read<Client?>();
    if (exact == null) return const SizedBox.shrink();
    final String host =
        Uri.tryParse(exact.identity.host)?.host ?? exact.identity.host;
    final String title = manualTitleFromDescription(
      post.description,
      host: host,
      postId: post.id,
    );
    // §682 chapter tiles subtitle scanlator + date; the
    // manga author repeated on every chapter said nothing.
    final String? artist =
        mangaDexChapterTileSubtitle(post) ??
        (post.tags['artist'] ?? const <String>[]).firstOrNull?.replaceAll(
          '_',
          ' ',
        ) ??
        post.uploaderName;
    final SelectionLayoutData<Post>? selection = SelectionLayout.maybeOf<Post>(
      context,
    );
    final bool selecting = selection != null && selection.selections.isNotEmpty;
    return Provider<Client>.value(
      value: exact,
      child: Container(
        color: Colors.black54,
        padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: IgnorePointer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                    if (artist != null && artist.isNotEmpty)
                      Text(
                        artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (!selecting) ...[
              PostDetailQuickSave(post: post, strip: true),
              const SizedBox(width: 6),
              SizedBox(
                width: 36,
                height: 36,
                // §1055: options sheet, no tile anchor (the
                // anchored menu sometimes killed the grid
                // body with a RenderBox layout error).
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.more_vert,
                    color: Colors.white,
                    size: 20,
                  ),
                  tooltip: context.tr('Options'),
                  onPressed: () => showPostOptionsSheet(context, post),
                ),
              ),
            ],
          ],
        ),
      ),
    );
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
    // §650: shared like state, in sync with bar/detail.
    return ValueListenableBuilder<int>(
      valueListenable: PostFavoriteState.instance.version,
      builder: (context, _, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final Client client = context.read<Client>();
    final bool liked =
        PostFavoriteState.instance.liked(
          host: client.identity.host,
          username: client.identity.username,
          postId: post.id,
        ) ??
        post.isFavorited;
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
                              liked ? Icons.favorite : Icons.favorite_border,
                              color: liked ? Colors.pinkAccent : null,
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
              // §1065: no-params surfaces (Status/Following/
              // Random) must not paint a partial card as
              // detail either (nhentai no tags/artist).
              : postNeedsDetailFetch(client, post)
              ? PostLoadingPage(post.id)
              : PostDetail(post: post),
        ),
      ),
    ),
  );
}

class PostTile extends StatelessWidget {
  const PostTile({
    super.key,
    required this.post,
    this.onTap,
    this.showActions = true,
    this.actionClient,
  });

  final Post post;
  final VoidCallback? onTap;

  /// §638: like/bookmark bubbles (Gallery grids). Creator
  /// Published turns them off; it is not a Gallery surface.
  final bool showActions;
  final Client? actionClient;

  @override
  Widget build(BuildContext context) {
    final Widget tile = PostImageTile(
      post: post,
      showActions: showActions,
      actionClient: actionClient,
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
  // §671 EH/EX pool reader: thumb posts resolve to the
  // full page when the tile is actually shown (quota
  // only for visible pages), instead of painting the
  // blurry thumb / broken sprite as the page.
  Post? _resolvedPost;
  int? _resolvingId;
  Object? _resolveError;

  Post get _post => _resolvedPost ?? widget.post;

  void _maybeResolveEhentai() {
    final Post post = widget.post;
    if (!isEhentaiPartialPost(post) ||
        _resolvedPost?.id == post.id ||
        _resolvingId == post.id) {
      return;
    }
    final Client? client = context.read<Client?>();
    if (client == null || !isEhentaiFamilyHost(client.identity.host)) {
      return;
    }
    _resolvingId = post.id;
    client.posts
        .get(id: post.id)
        .then((full) {
          if (!mounted || widget.post.id != post.id) return;
          setState(() {
            _resolvedPost = full;
            _resolveError = null;
            _intrinsicAspect = null;
          });
          _resolve();
        })
        .catchError((Object error) {
          if (!mounted || widget.post.id != post.id) return;
          setState(() => _resolveError = error);
        })
        .whenComplete(() {
          if (_resolvingId == post.id) _resolvingId = null;
        });
  }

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
  String? get _probeUrl => postImageDisplayUrl(_post, widget.size);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeResolveEhentai();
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
      if (oldWidget.post.id != widget.post.id) {
        _resolvedPost = null;
        _resolveError = null;
      }
      _maybeResolveEhentai();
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
      cacheKey: mediaCacheKeyForUrl(url),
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
    final Post post = _post;
    final double aspect =
        _intrinsicAspect ?? (post.height > 0 ? post.safeAspectRatio : 1);
    final Widget tile = AspectRatio(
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
    if (_resolveError == null) return tile;
    // §671 honest retry over the thumb, never a silent
    // black broken-image page.
    return Stack(
      children: [
        tile,
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: FilledButton.icon(
            onPressed: () {
              setState(() => _resolveError = null);
              _maybeResolveEhentai();
            },
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Retry page')),
          ),
        ),
      ],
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
                  // §979: sources without their own comment
                  // route (Newgrounds, …) get no dead button.
                  onPressed:
                      hostHasInAppComments(
                            context.read<Client>().identity.host,
                          ) ||
                          isThreadCommentsHost(
                            context.read<Client>().identity.host,
                          )
                      ? () => pushPostComments(context, post)
                      : null,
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
            // §720: MangaDex feed tile: Status instead of
            // the heart; Bookmarks stays below.
            if (postIsMangaDexManga(context, post))
              MangaDexStatusButton(post: post)
            else if (postIsToonkotsuManga(context, post))
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ToonkotsuLikeButton(post: post),
                  MangaDexStatusButton(post: post),
                ],
              )
            else if (canFavorite)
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
      // §1055: options sheet, no tile anchor.
      return IconButton(
        icon: Icon(Icons.more_vert, color: dimTextColor(context)),
        iconSize: 18,
        tooltip: context.tr('Options'),
        onPressed: () => showPopupEntriesSheet(context, [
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
        ]),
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
