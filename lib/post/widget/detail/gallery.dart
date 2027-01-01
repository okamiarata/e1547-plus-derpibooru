import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

/// Closes the enclosing route once its list stops holding what it shows.
/// [close] is latched, so repeated calls from build close once.
mixin PostSearchRouteAware<T extends StatefulWidget> on State<T> {
  String? _openedWith;
  bool _closing = false;

  void closeWhenSearchChanged(BuildContext context) {
    final tags = context.watch<PostParamsController>().value.tags ?? '';
    _openedWith ??= tags;
    if (_openedWith != tags) close();
  }

  void close() {
    if (_closing) return;
    _closing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route == null) return;
      if (route.isCurrent) {
        Navigator.of(context).maybePop();
      } else {
        Navigator.of(context).removeRoute(route);
      }
    });
  }
}

/// §1123 (Okami 2026-12-28 00:50 CST teléfono,
/// HentaiLa reproduciendo en la barra y detalle
/// «That Hanimu manga is not loaded yet» en todas
/// las fuentes Streaming): a detail fetch may only
/// run through the post's own source. The ambient
/// client (last Manga/Gallery source) must never
/// claim a Streaming/Video post from another host
/// and send its synthetic id to that source's
/// Manga loader (Okami 2026-12-28 00:51 CST: solo
/// pasa si en Manga se queda seleccionada Hanimu;
/// con otra fuente en Manga, HentaiLa abre bien).
/// A post whose canonical sources
/// name a host fetches only when one matches the
/// client; no source host keeps the old behaviour.
bool postDetailFetchHostMatches(String clientHost, Post post) {
  String norm(String value) {
    final Uri? uri = Uri.tryParse(value);
    // Internal fluffy-* schemes carry no real host;
    // only http(s) sources name an origin host.
    if (uri != null &&
        uri.scheme.isNotEmpty &&
        uri.scheme != 'http' &&
        uri.scheme != 'https') {
      return '';
    }
    final String host = uri?.host ?? value;
    return host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  }

  final List<String> hosts = [
    for (final String source in post.sources)
      if (norm(source).isNotEmpty) norm(source),
  ];
  if (hosts.isEmpty) return true;
  return hosts.contains(norm(clientHost));
}

bool postNeedsDetailFetch(Client? client, Post post) {
  if (client == null) return false;
  final String host = client.identity.host;
  if (!postDetailFetchHostMatches(host, post)) return false;
  return (isFurAffinityHost(host) && isFurAffinityPartialPost(post)) ||
      (isFursuitDbHost(host) && isFursuitDbPartialPost(post)) ||
      (isTailspaceHost(host) && isTailspacePartialPost(post)) ||
      (isCustomHostGalleryHost(host) && isCustomHostPartialPost(post)) ||
      (isWildDreamHost(host) && isWildDreamPartialPost(post)) ||
      // §925: a Newgrounds movie/audio card is its
      // cover only; detail resolves the media file.
      (isNewgroundsHost(host) &&
          (isNewgroundsPartialPost(post) || newgroundsArtNeedsDetail(post))) ||
      (isSoFurryHost(host) && isSoFurryPartialPost(post)) ||
      // §671: EH/EX list/pool posts are thumbs only;
      // detail must fetch the full page, not paint the
      // blurry thumb / broken sprite as the page.
      (isEhentaiFamilyHost(host) && isEhentaiPartialPost(post)) ||
      // §1065 (Okami 2026-12-25 23:37 CST: «Siguen sin
      // tener tags tambien», detalle no artist sin tags
      // en build con §1050): §1050 wired useGet/loading
      // but not this gate, so the grid tap painted the
      // list card (no tags/artist) straight as detail.
      (isNhentaiHost(host) && isNhentaiPartialPost(post)) ||
      // §1072: same for HentaiDB manga — the listing
      // book card (no tags/description/pages) painted
      // as detail, «no artist», pool «Page, not, found».
      (isHentaiDbHost(host) && isHentaiDbPartialPost(post)) ||
      // §1097: same for Hanimu manga — list rows
      // carry no tags; detail must load on open.
      (isHanimuHost(host) && isHanimuPartialPost(post)) ||
      // §1188: same for Nyiff — list card no tags.
      (isNyiffHost(host) && isNyiffPartialPost(post)) ||
      // §1280: same for LionWebsite — card has no pages.
      (isLionWebsiteHost(host) && isLionWebsitePartialPost(post)) ||
      // §1280: same for Yiff Party — card has no tags.
      (isYiffPartyHost(host) && isYiffPartyPartialPost(post)) ||
      // §1395: same for VerComicsPorno/VerMangaPorno —
      // listing card painted as detail, «no artist»
      // without the site tags.
      ((isVerComicsPornoHost(host) || isVerMangaPornoHost(host)) &&
          isVerPartialPost(post)) ||
      // DeviantArt list items carry no tags: the detail fetch
      // (oEmbed/metadata) fills them, so never render the seeded
      // list post.
      isDeviantArtHost(host);
}

class PostDetailGallery extends StatefulWidget {
  const PostDetailGallery({
    super.key,
    this.initialPostId,
    this.pageController,
    this.onPageChanged,
  }) : assert(
         initialPostId == null || pageController == null,
         'Cannot pass both initialPostId and pageController',
       );

  final int? initialPostId;
  final PageController? pageController;
  final ValueChanged<int>? onPageChanged;

  @override
  State<PostDetailGallery> createState() => _PostDetailGalleryState();
}

class _PostDetailGalleryState extends State<PostDetailGallery>
    with PostSearchRouteAware<PostDetailGallery> {
  late int? postId = widget.initialPostId;
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    closeWhenSearchChanged(context);
    return PostPageQueryBuilder(
      builder: (context, state, query) {
        final items = state.paging.items;
        final index = postId == null
            ? 0
            : items?.indexWhere((post) => post.id == postId) ?? -1;

        if (index < 0) {
          final int? id = postId;
          if (items != null) {
            if (!_shown && id != null) return PostLoadingPage(id);
            close();
          }
          if (id != null) {
            if (context.read<Client>().posts.postCache.get(id)
                case final Post post) {
              // A cached FurAffinity list partial is not a detail:
              // fetch the full submission instead of showing it.
              if (postNeedsDetailFetch(context.read<Client>(), post)) {
                return PostLoadingPage(id);
              }
              return PostDetail(post: post);
            }
            return SkeletonPage(
              child: PostDetail(
                post: const PostGhost(),
                summary: context.read<Client>().posts.partialPostCache.get(id),
              ),
            );
          }
          return const Scaffold(
            appBar: TransparentAppBar(child: DefaultAppBar()),
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }

        _shown = true;
        final Client queueClient = context.read<Client>();
        return SubDefault<PageController>(
          value: widget.pageController,
          create: () => PageController(initialPage: index),
          builder: (context, pageController) => GalleryButtons(
            controller: pageController,
            child: SidewaysPageScope(
              showArrows: false,
              controller: pageController,
              // §624: bar next/back step through this
              // search/filter context in visible order,
              // paging it at the loaded end.
              child: MediaQueueScope(
                posts: items ?? const [],
                host: context.read<Client>().identity.host,
                // §635: exact account resolves list
                // partials (cover-only music rows) when
                // next/back steps onto them.
                resolvePost: _queuePostResolver(context.read<Client>()),
                loader: () async {
                  final Client client = context.read<Client>();
                  final Set<int> before = {
                    for (final Post post in items ?? const <Post>[]) post.id,
                  };
                  query.getNextPage();
                  for (int i = 0; i < 100; i++) {
                    await Future<void>.delayed(
                      const Duration(milliseconds: 100),
                    );
                    final List<int> ids = [
                      for (final List<int> page
                          in query.state.data?.pages ?? const <List<int>>[])
                        ...page,
                    ];
                    final List<Post> fresh = [
                      for (final int id in ids)
                        if (!before.contains(id) &&
                            client.posts.postCache.get(id) != null)
                          client.posts.postCache.get(id)!,
                    ];
                    if (fresh.isNotEmpty) return fresh;
                    if (query.state.isError) return const [];
                  }
                  return const [];
                },
                // §648: capture the exact client value, not
                // this page's context — leaving search/detail
                // unmounts it and bar like silently reverted.
                onToggleLike: (item, liked) async {
                  final Client client = queueClient;
                  if (item.sourcePostId == null) return;
                  // §653: this callback belongs to its queue's
                  // exact account; another source's playing
                  // post must not like through it.
                  if (PostFavoriteState.keyFor(
                        host: item.sourceHost,
                        username: null,
                        postId: 0,
                      ) !=
                      PostFavoriteState.keyFor(
                        host: client.identity.host,
                        username: null,
                        postId: 0,
                      )) {
                    throw StateError('wrong source');
                  }
                  await client.posts.setFavorite(
                    item.sourcePostId!,
                    liked: liked,
                  );
                },
                child: PagedPageView(
                  pageController: pageController,
                  state: state.paging,
                  fetchNextPage: query.getNextPage,
                  builderDelegate: defaultPagedChildBuilderDelegate<Post>(
                    onRetry: query.getNextPage,
                    pageBuilder: (context, child) => Scaffold(
                      appBar: const TransparentAppBar(child: DefaultAppBar()),
                      body: child,
                    ),
                    onEmpty: Text(context.tr('No posts')),
                    onError: Text(context.tr('Failed to load posts')),
                    itemBuilder: (context, item, index) =>
                        postNeedsDetailFetch(context.read<Client>(), item)
                        ? PostLoadingPage(
                            item.id,
                            onTapImage: () =>
                                _pushFullscreen(context, item, pageController),
                          )
                        : SubScrollController(
                            builder: (context, scrollController) =>
                                PrimaryScrollController(
                                  controller: scrollController,
                                  child: PostDetail(
                                    post: item,
                                    onTapImage: () => _pushFullscreen(
                                      context,
                                      item,
                                      pageController,
                                    ),
                                  ),
                                ),
                          ),
                  ),
                  onPageChanged: (index) {
                    final items = state.paging.items;
                    if (items != null && index < items.length) {
                      postId = items[index].id;
                    }
                    widget.onPageChanged?.call(index);
                    preloadPostImages(
                      context: context,
                      index: index,
                      posts: items ?? [],
                      size: PostImageSize.sample,
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _pushFullscreen(
    BuildContext context,
    Post post,
    PageController pageController,
  ) {
    final params = context.read<PostParamsController>();
    final filter = context.read<PostFilter?>();
    final Client? client = context.read<Client?>();
    Navigator.of(context).push(
      DismissRoute<void>(
        builder: (context) => PostRouteScope(
          params: params,
          filter: filter,
          client: client,
          child: PostFullscreenGallery(
            initialPostId: post.id,
            onPageSettled: pageController.jumpToPage,
          ),
        ),
      ),
    );
  }
}

/// Detail gallery for a fixed, already-loaded post list (synthetic
/// pools: FurAffinity parent/children chains and folders). Search
/// pools get swipe from [PostDetailGallery] over the query; these
/// pools have no query, so the loaded pages themselves are the
/// gallery — opening one page swipes to the previous/next page,
/// exactly like an e621 pool post. List partials still fetch their
/// full detail per page.
class PostListDetailGallery extends StatefulWidget {
  const PostListDetailGallery({
    super.key,
    required this.posts,
    required this.initialIndex,
    this.queueLoader,
    this.queueOnToggleLike,
  });

  final List<Post> posts;
  final int initialIndex;

  /// §624: page the opened-from context (Multimedia
  /// source section) and sync bar like with its account.
  final Future<List<Post>> Function()? queueLoader;
  final Future<void> Function(PlaylistItem item, bool liked)? queueOnToggleLike;

  @override
  State<PostListDetailGallery> createState() => _PostListDetailGalleryState();
}

class _PostListDetailGalleryState extends State<PostListDetailGallery> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex.clamp(0, widget.posts.length - 1),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pushFullscreen(BuildContext context, int index) {
    final PostFilter? filter = context.read<PostFilter?>();
    final Client? client = context.read<Client?>();
    Navigator.of(context).push(
      DismissRoute<void>(
        builder: (context) => PostRouteScope(
          params: null,
          filter: filter,
          client: client,
          child: PostListFullscreenGallery(
            posts: widget.posts,
            initialIndex: index,
            onPageSettled: _controller.jumpToPage,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Client? queueClient = context.read<Client?>();
    return GalleryButtons(
      controller: _controller,
      child: SidewaysPageScope(
        showArrows: false,
        controller: _controller,
        // §624: queue = this visible list (folder, pool,
        // Multimedia New/Follows/Subscriptions/Favourites)
        // in visible order.
        child: MediaQueueScope(
          posts: widget.posts,
          host: context.read<Client?>()?.identity.host ?? '',
          // §635: exact account (Multimedia source
          // clientOverride) resolves cover-only list
          // partials on next/back.
          resolvePost: _queuePostResolver(context.read<Client?>()),
          loader: widget.queueLoader,
          onToggleLike:
              widget.queueOnToggleLike ??
              (item, liked) async {
                final Client? client = queueClient;
                if (client == null || item.sourcePostId == null) return;
                // §653: exact queue account only (see above).
                if (PostFavoriteState.keyFor(
                      host: item.sourceHost,
                      username: null,
                      postId: 0,
                    ) !=
                    PostFavoriteState.keyFor(
                      host: client.identity.host,
                      username: null,
                      postId: 0,
                    )) {
                  throw StateError('wrong source');
                }
                await client.posts.setFavorite(
                  item.sourcePostId!,
                  liked: liked,
                );
              },
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.posts.length,
            onPageChanged: (index) => preloadPostImages(
              context: context,
              index: index,
              posts: widget.posts,
              size: PostImageSize.sample,
            ),
            itemBuilder: (context, index) {
              final Post post = widget.posts[index];
              if (postNeedsDetailFetch(context.read<Client?>(), post)) {
                return PostLoadingPage(
                  post.id,
                  onTapImage: () => _pushFullscreen(context, index),
                );
              }
              return SubScrollController(
                builder: (context, scrollController) => PrimaryScrollController(
                  controller: scrollController,
                  child: PostDetail(
                    post: post,
                    onTapImage: () => _pushFullscreen(context, index),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Fullscreen twin of [PostListDetailGallery]: swipe keeps working
/// after tapping the image, and settling syncs the detail gallery.
class PostListFullscreenGallery extends StatefulWidget {
  const PostListFullscreenGallery({
    super.key,
    required this.posts,
    required this.initialIndex,
    this.onPageSettled,
  });

  final List<Post> posts;
  final int initialIndex;
  final ValueChanged<int>? onPageSettled;

  @override
  State<PostListFullscreenGallery> createState() =>
      _PostListFullscreenGalleryState();
}

class _PostListFullscreenGalleryState extends State<PostListFullscreenGallery> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex.clamp(0, widget.posts.length - 1),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldFrame(
      child: GalleryButtons(
        controller: _controller,
        child: NotificationListener<ScrollEndNotification>(
          onNotification: (notification) {
            final metrics = notification.metrics;
            final page = metrics is PageMetrics ? metrics.page : null;
            if (notification.depth == 0 && page != null) {
              widget.onPageSettled?.call(page.round());
            }
            return false;
          },
          child: SidewaysPageScope(
            showArrows: false,
            controller: _controller,
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.posts.length,
              onPageChanged: (index) => preloadPostImages(
                context: context,
                index: index,
                posts: widget.posts,
                size: PostImageSize.file,
              ),
              itemBuilder: (context, index) {
                final Post post = widget.posts[index];
                return postNeedsDetailFetch(context.read<Client?>(), post)
                    ? PostFullscreenLoadingPage(post.id)
                    : PostFullscreen(post: post);
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens [posts] as a swipeable detail gallery at [initialIndex],
/// preserving the current source client/filter/cache (cross-source
/// pool pages keep their original source).
void pushPostListDetailGallery(
  BuildContext context, {
  required List<Post> posts,
  required int initialIndex,
  Client? clientOverride,
  Future<List<Post>> Function()? queueLoader,
  Future<void> Function(PlaylistItem item, bool liked)? queueOnToggleLike,
}) {
  if (posts.isEmpty) return;
  final int? cacheSize = context.read<ImageCacheSize?>()?.size;
  final PostFilter? filter = context.read<PostFilter?>();
  // §467/§465: a list from another source (Multimedia Bluesky
  // while FurAffinity is active in Gallery) keeps its own
  // client for like/bookmark/detail fetch while swiping.
  final Client? client = clientOverride ?? context.read<Client?>();
  final List<Post> snapshot = List<Post>.unmodifiable(posts);
  Navigator.of(context).push(
    DismissRoute<void>(
      builder: (context) => ImageCacheSizeProvider(
        size: cacheSize,
        child: PostRouteScope(
          params: null,
          filter: filter,
          client: client,
          child: PostListDetailGallery(
            posts: snapshot,
            initialIndex: initialIndex,
            queueLoader: queueLoader,
            queueOnToggleLike: queueOnToggleLike,
          ),
        ),
      ),
    ),
  );
}

void pushPostGallery(
  BuildContext context, {
  required PostParams params,
  required int initialPostId,
}) {
  final PostFilter? filter = context.read<PostFilter?>();
  final Client? client = context.read<Client?>();
  Navigator.of(context).push(
    DismissRoute<void>(
      builder: (context) => ChangeNotifierProvider(
        create: (_) => PostParamsController(initial: params, canSearch: false),
        child: PostRouteScope(
          params: null,
          filter: filter,
          client: client,
          child: PostDetailGallery(initialPostId: initialPostId),
        ),
      ),
    ),
  );
}

/// §635: capture the exact [Client] itself (not the
/// BuildContext, which dies when the detail closes) so
/// bar next/back can resolve cover-only list partials
/// with the origin account while playing in background.
Future<Post?> Function(int postId)? _queuePostResolver(Client? client) =>
    client == null ? null : (postId) => client.posts.get(id: postId);
