import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

/// Whether a post-list error paints its banner: only when
/// there is no content on screen to show instead (Okami,
/// 2026-12-12). A background leg failing over loaded posts
/// stays silent; pull-to-refresh notes a failed refresh.
bool postListShowsErrorBanner({
  required bool hasPosts,
  required Object? error,
}) => !hasPosts && error != null;

class PostList extends StatelessWidget {
  const PostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) {
      // A background leg failing (next page, refresh, one
      // host of a fallback pair) must not paint an error
      // banner over posts already on screen (Okami,
      // 2026-12-12: WildDream Favorites loaded fine under a
      // "did not answer" banner). Error banners show only
      // when there is no content to show; pull-to-refresh
      // already notes a failed refresh.
      final bool hasPosts =
          state.data?.pages.any((page) => page.isNotEmpty) ?? false;
      final bool showErrorBanner = postListShowsErrorBanner(
        hasPosts: hasPosts,
        error: state.error,
      );
      // §703: changing the vision mode (grid / read down /
      // sideways) while scrolled deep kept the old offset
      // over a sliver whose extent is one viewport; the
      // sideways fill-remaining then asked the PageView
      // viewport for intrinsic height and the whole body
      // died ("RenderBox was not laid out:
      // RenderFractionalTranslation", Okami 2026-12-18
      // 20:39 CST, MangaDex pool). A fresh scroll view per
      // mode starts the new mode at the top.
      final PostDisplayType effectiveDisplay =
          displayType ??
          context.watch<PostDisplayController?>()?.value ??
          PostDisplayType.grid;
      return PullToRefresh.noted(
        onRefresh: () async {
          final List<int>? before = query.state.data?.pages.firstOrNull;
          await query.invalidate();
          if (query.state.isError)
            return const RefreshNote('Failed to refresh');
          if (before != null &&
              listEquals(before, query.state.data?.pages.firstOrNull)) {
            return const RefreshNote('Up to date');
          }
          return null;
        },
        child: CustomScrollView(
          key: ValueKey('post-list-$effectiveDisplay'),
          primary: true,
          slivers: [
            // A FurAffinity load that failed on a Cloudflare challenge
            // is not a plain fetch failure: the stored clearance is
            // stale, and only a fresh browser sign-in mints a new
            // one. Offer it here, in place, instead of the bare
            // "Failed to load posts" below.
            if (showErrorBanner &&
                (state.error is BlueskyGuestSearchException ||
                    state.error is BlueskySessionExpiredException))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: _BlueskySignInBanner(
                    expired: state.error is BlueskySessionExpiredException,
                    onSignedIn: () => query.invalidate(),
                  ),
                ),
              ),
            if (showErrorBanner &&
                (state.error is FurAffinityChallengeException ||
                    state.error is PixivChallengeException))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: _FurAffinityChallengeBanner(
                    pixiv: state.error is PixivChallengeException,
                    diagnostic: state.error is PixivChallengeException
                        ? (state.error! as PixivChallengeException).diagnostic
                        : null,
                    onSignedIn: () => query.invalidate(),
                    onRetry: () => query.invalidate(),
                  ),
                ),
              ),
            if (showErrorBanner &&
                state.error is TwitterNitterFailoverException &&
                (state.error! as TwitterNitterFailoverException)
                    .challengedInstances
                    .isNotEmpty &&
                !philomenaDesktopWebView)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: _NitterChallengeBanner(
                    instance: (state.error! as TwitterNitterFailoverException)
                        .challengedInstances
                        .first,
                    onResolved: () => query.invalidate(),
                  ),
                ),
              ),
            if (showErrorBanner &&
                state.error is BoothException &&
                isBoothHost(context.read<IdentityClient>().identity.host))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(_readablePostError(state.error)!),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: () async {
                              final Identity identity = context
                                  .read<IdentityClient>()
                                  .identity;
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      hostSessionCapturePage(context, identity),
                                ),
                              );
                              await query.invalidate();
                            },
                            icon: const Icon(Icons.add),
                            label: Text(context.tr('Reconnect BOOTH session')),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (showErrorBanner &&
                state.error is CustomHostException &&
                isFurTrackHost(context.read<IdentityClient>().identity.host))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: _FurTrackActionBanner(
                    message: _readablePostError(state.error)!,
                    onChanged: () => query.invalidate(),
                  ),
                ),
              )
            else if (showErrorBanner && _readablePostError(state.error) != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  // §621: readable source errors get the
                  // grey alert with Retry, plus direct
                  // Sign in when the message asks for a
                  // session — never text alone.
                  child: SessionErrorCard(
                    title: context.tr('Failed to load posts'),
                    message: friendlySourceError(
                      _readablePostError(state.error)!,
                    ),
                    onRetry: () => query.invalidate(),
                    onSignIn:
                        sessionErrorNeedsSignIn(
                          _readablePostError(state.error)!,
                        )
                        ? () async {
                            final Identity identity = context
                                .read<IdentityClient>()
                                .identity;
                            await openIdentitySignIn(context, identity);
                            await query.invalidate();
                          }
                        : null,
                  ),
                ),
              ),
            SliverPadding(
              padding: defaultActionListPadding,
              sliver: SliverPostList(displayType: displayType),
            ),
          ],
        ),
      );
    },
  );
}

/// Banner shown above the post list when a Bluesky load needs a
/// session: guest search is not available on the public API, and
/// an expired session needs a fresh app-password sign-in.
class _BlueskySignInBanner extends StatelessWidget {
  const _BlueskySignInBanner({required this.expired, required this.onSignedIn});

  final bool expired;
  final Future<void> Function() onSignedIn;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              expired
                  ? 'Your Bluesky session expired'
                  : 'Bluesky search needs sign-in',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              expired
                  ? 'Sign in again with an app password to restore '
                        'search, your timeline and likes. Guest reading '
                        'still works.'
                  : 'As guest you can browse profiles, author feeds '
                        'and the What\'s Hot feed, but hashtag and text '
                        'search need a Bluesky sign-in with an app '
                        'password.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                final Identity identity = context
                    .read<IdentityClient>()
                    .identity;
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => IdentityPage(identity: identity),
                  ),
                );
                if (context.mounted) await onSignedIn();
              },
              child: Text(context.tr('Sign in')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner shown above the post list when a FurAffinity load failed
/// on a Cloudflare challenge. Tapping "Sign in again" opens the
/// visible website sign-in; when it returns, the list retries.
class _FurAffinityChallengeBanner extends StatelessWidget {
  const _FurAffinityChallengeBanner({
    required this.onSignedIn,
    this.onRetry,
    this.pixiv = false,
    this.diagnostic,
  });

  final VoidCallback? onRetry;

  final bool pixiv;

  /// Safe block diagnostic (`HTTP 403 · challenge-page`), shown
  /// so a screenshot carries the status/block type. Never
  /// contains cookie names or values.
  final String? diagnostic;

  final Future<void> Function() onSignedIn;

  @override
  Widget build(BuildContext context) {
    // §621: same grey alert as everywhere (§618), Retry
    // beside the direct Website-session Sign in for the
    // exact active account; the stored clearance is only
    // replaced when the user confirms the fresh capture,
    // never deleted by the failed check itself.
    return SessionErrorCard(
      title: pixiv
          ? 'Pixiv asked for a browser check'
          : 'FurAffinity asked for a browser check',
      message: [
        context.tr(
          'Your sign-in is still there, but the browser check it came with expired. Sign in on the website again to refresh it.',
        ),
        if (diagnostic != null) diagnostic!,
      ].join('\n'),
      onRetry: onRetry,
      signInLabel: 'Sign in again',
      onSignIn: () async {
        final Identity identity = context.read<IdentityClient>().identity;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => hostSessionCapturePage(context, identity),
          ),
        );
        if (context.mounted) await onSignedIn();
      },
    );
  }
}

/// Banner when every search-capable Nitter instance answered
/// with a bot challenge: opens the visible WebView resolver for
/// the first challenged instance so the user solves the captcha
/// themselves (never automated), folds the captured cookie into
/// the per-instance jar, then retries the list.
class _NitterChallengeBanner extends StatelessWidget {
  const _NitterChallengeBanner({
    required this.instance,
    required this.onResolved,
  });

  final String instance;
  final Future<void> Function() onResolved;

  @override
  Widget build(BuildContext context) {
    final String host = Uri.parse(instance).host;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$host asked for a bot check',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Solve it in the browser view; the app keeps the cookie for this instance and retries the search.',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                final IdentityClient client = context.read<IdentityClient>();
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        twitterNitterChallengeCapturePage(context, instance),
                  ),
                );
                if (!context.mounted) return;
                // The capture page stored the instance cookies as
                // the identity Cookie header: fold them into the
                // per-instance jar and remove the raw header.
                final Identity identity = client.identity;
                final Map<String, String> headers = Map.of(
                  identity.headers ?? {},
                );
                final String? cookie = headers.remove(HttpHeaders.cookieHeader);
                if (cookie != null && cookie.isNotEmpty) {
                  twitterRememberNitterCookieHeader(host, cookie);
                  headers[twitterNitterCookiesHeader] =
                      twitterEncodeNitterCookies();
                  await client.replaceSilently(
                    identity.copyWith(headers: headers),
                  );
                }
                if (context.mounted) await onResolved();
              },
              child: Text(context.tr('Solve bot check')),
            ),
          ],
        ),
      ),
    );
  }
}

/// FurTrack dead-end replacement: its FAQ requires approval/API
/// for automated reading, so instead of a bare failure the user
/// can open the site, add the optional website session, or read
/// the FAQ/API route.
class _FurTrackActionBanner extends StatelessWidget {
  const _FurTrackActionBanner({required this.message, required this.onChanged});

  final String message;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('FurTrack needs approval/API access'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(message),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: () => urls.launchUrl(
                    Uri.parse('https://www.furtrack.com/'),
                    mode: urls.LaunchMode.externalApplication,
                  ),
                  child: Text(context.tr('Open FurTrack')),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final Identity identity = context
                        .read<IdentityClient>()
                        .identity;
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => IdentityPage(identity: identity),
                      ),
                    );
                    if (context.mounted) await onChanged();
                  },
                  child: Text(context.tr('Add website session')),
                ),
                OutlinedButton(
                  onPressed: () => urls.launchUrl(
                    Uri.parse('https://www.furtrack.com/faq'),
                    mode: urls.LaunchMode.externalApplication,
                  ),
                  child: Text(context.tr('API / FAQ')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// §650: a locally filtered page (Video chip, blacklist)
/// must never read as the end of the source. While the raw
/// query still has a next page, keep fetching when the
/// visible remainder is too small to fill the screen or
/// the last raw page added nothing visible at all (the
/// paging grid cannot re-trigger on an unchanged item
/// count). Only a raw empty page ends the list.
bool shouldAutoFetchNextPostPage({
  required int visibleCount,
  required int lastPageVisibleCount,
  required bool hasNextPage,
  required bool isLoading,
  required bool hasError,
}) =>
    hasNextPage &&
    !isLoading &&
    !hasError &&
    (visibleCount < 24 || lastPageVisibleCount == 0);

class SliverPostList extends StatefulWidget {
  const SliverPostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  State<SliverPostList> createState() => _SliverPostListState();
}

class _SliverPostListState extends State<SliverPostList> {
  String? _autoFetchSignature;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) {
      // SoFurry already filtered server-side by browse
      // category; re-filtering loaded pages would drop
      // category content (e.g. Video, 3D, games). BOOTH
      // likewise: its chips are browse categories and a
      // music/reading item's card is a JPG cover, so the
      // local ext filter emptied Music/Reading (phone
      // 2026-12-11 night).
      final String host = context.watch<Client>().identity.host;
      final bool serverFiltered =
          isSoFurryHost(host) ||
          isFurAffinityHost(host) ||
          isBoothHost(host) ||
          // §874: Newgrounds chips are its section
          // listings server-side (Art/Movies/Games/
          // audio); a movie/audio card's cover ext
          // would be dropped by the local filter.
          isNewgroundsHost(host) ||
          isItchHost(host);
      final GalleryContentType chip =
          context.watch<GalleryContentTypeController?>()?.value ??
          GalleryContentType.all;
      final GalleryContentType filter = serverFiltered
          ? GalleryContentType.all
          : chip;
      final PagingState<int, Post> paging = serverFiltered
          ? state.paging
          : PagingState(
              pages: state.paging.pages
                  ?.map(
                    (page) => page
                        .where((post) => postVisibleInGallery(post, filter))
                        .toList(),
                  )
                  .toList(),
              keys: state.paging.keys,
              error: state.paging.error,
              isLoading: state.paging.isLoading,
              hasNextPage: state.paging.hasNextPage,
            );
      // §650 blep Video score:>20: the raw page held mostly
      // images, the Video filter left 4 tiles and the grid
      // declared "No more posts" although the source had
      // more pages. Auto-fetch raw pages until enough is
      // visible; the signature guard stops a retry loop on
      // an unchanged (failed) page.
      final int visibleCount =
          paging.pages?.fold<int>(0, (sum, page) => sum + page.length) ?? 0;
      final int lastPageVisibleCount = paging.pages?.lastOrNull?.length ?? 0;
      if (shouldAutoFetchNextPostPage(
        visibleCount: visibleCount,
        lastPageVisibleCount: lastPageVisibleCount,
        hasNextPage: paging.hasNextPage,
        isLoading: paging.isLoading,
        hasError: paging.error != null,
      )) {
        final String signature =
            '${paging.keys?.join(',')}|$visibleCount|$filter';
        if (_autoFetchSignature != signature) {
          _autoFetchSignature = signature;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) query.getNextPage();
          });
        }
      }
      // §672: a filtered/empty Home must never be silent
      // black (Tailspace + shop/game sources, Okami
      // 2026-12-17): terminal empty shows No posts + Retry;
      // while more raw pages exist auto-fetch above keeps
      // paging instead of declaring the end.
      if (visibleCount == 0 &&
          !paging.isLoading &&
          !paging.hasNextPage &&
          paging.error == null) {
        // §925 (Okami 2026-12-22 11:43 CST): a
        // category the source does not have in
        // Gallery (Newgrounds Reading — comics live
        // in Pools) is just «No Posts», no Retry;
        // a filtered empty keeps its Retry (§672).
        final bool categoryAbsent =
            isNewgroundsHost(host) && chip == GalleryContentType.reading;
        return SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.tr('No posts')),
                if (!categoryAbsent) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => query.invalidate(),
                    child: Text(context.tr('Retry')),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return switch (widget.displayType ??
          context.watch<PostDisplayController?>()?.value ??
          PostDisplayType.grid) {
        PostDisplayType.grid => PostGridSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
        PostDisplayType.comic => PostComicSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
        PostDisplayType.lateral => PostLateralSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
        PostDisplayType.timeline => PostTimelineSliver(
          state: paging,
          fetchNextPage: query.getNextPage,
        ),
      };
    },
  );
}

class PostGridSliver extends StatelessWidget {
  const PostGridSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    PagedChildBuilderDelegate<Post> buildBuilderDelegate(
      ItemWidgetBuilder<Post> itemBuilder,
    ) => defaultPagedChildBuilderDelegate<Post>(
      onRetry: fetchNextPage,
      onEmpty: Text(context.tr('No posts')),
      // FurTrack already shows its approval/API action
      // banner above; no duplicate generic failure below.
      onError: Text(context.tr('Failed to load posts')),
      hideError:
          isFurTrackHost(
            context.read<IdentityClient?>()?.identity.host ?? '',
          ) ||
          _readablePostError(state.error) != null ||
          state.error is PixivChallengeException ||
          state.error is FurAffinityChallengeException,
      onEnd: Text(context.tr('No more posts')),
      itemBuilder: itemBuilder,
    );

    // §712: each tile paints in its own layer, so a
    // thumbnail landing or a heart flipping repaints one
    // tile, not the visible grid while scrolling.
    Widget itemBuilder(BuildContext context, Post item, int index) =>
        RepaintBoundary(
          child: ImageCacheSizeProvider(
            size: TileLayout.of(context).tileSize * 2,
            child: PostTile(post: item),
          ),
        );

    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) =>
          switch (TileLayout.of(context).stagger) {
            GridQuilt.square => PagedSliverGrid<int, Post>(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(itemBuilder),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: TileLayout.of(context).crossAxisCount,
                childAspectRatio: 1 / TileLayout.of(context).tileHeightFactor,
              ),
            ),
            GridQuilt.vertical => PagedSliverMasonryGrid<int, Post>.count(
              showNewPageErrorIndicatorAsGridChild: false,
              showNewPageProgressIndicatorAsGridChild: false,
              showNoMoreItemsIndicatorAsGridChild: false,
              state: state,
              fetchNextPage: fetchNextPage,
              builderDelegate: buildBuilderDelegate(
                // §813: tiles learn the real aspect from
                // the decoded image; FA/SoFurry list
                // dimensions cropped the picture.
                (context, item, index) => PostMasonryAspect(
                  post: item,
                  child: itemBuilder(context, item, index),
                ),
              ),
              crossAxisCount: TileLayout.of(context).crossAxisCount,
            ),
          },
    );
  }
}

class PostComicSliver extends StatelessWidget {
  const PostComicSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: Text(context.tr('No posts')),
          onError: Text(context.tr('Failed to load posts')),
          hideError:
              isFurTrackHost(
                context.read<IdentityClient?>()?.identity.host ?? '',
              ) ||
              _readablePostError(state.error) != null ||
              state.error is PixivChallengeException ||
              state.error is FurAffinityChallengeException,
          onEnd: Text(context.tr('No more posts')),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 1200,
              child: PostComicTile(
                post: item,
                size: postComicReadDownSize(item),
                keepAlive: true,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sideways pool reading: one post page at a time, swipe
/// order, counter, fetching the next pool page near the end.
/// The third mode beside grid and downward comic reading
/// (Okami, 2026-12-12).
class PostLateralSliver extends StatelessWidget {
  const PostLateralSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  @override
  Widget build(BuildContext context) {
    final List<Post> posts = state.pages?.expand((page) => page).toList() ?? [];
    if (posts.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: state.isLoading
              ? const HexagonalLoadingIndicator()
              : Text(context.tr('No posts')),
        ),
      );
    }
    // §703: never SliverFillRemaining around the PageView.
    // Entered with a deep scroll offset (mode switch), its
    // remaining extent goes negative and it queries the
    // PageView viewport's intrinsic height, which a
    // viewport cannot answer — the body crashed. A box
    // exactly one viewport tall (minus what precedes it)
    // needs no intrinsics and the viewport clamps any
    // stale offset instead.
    return SliverLayoutBuilder(
      builder: (context, constraints) => SliverToBoxAdapter(
        child: SizedBox(
          height:
              (constraints.viewportMainAxisExtent -
                      constraints.precedingScrollExtent)
                  .clamp(0.0, double.infinity),
          child: _PostLateralReader(
            posts: posts,
            hasNextPage: state.hasNextPage,
            fetchNextPage: fetchNextPage,
          ),
        ),
      ),
    );
  }
}

class _PostLateralReader extends StatefulWidget {
  const _PostLateralReader({
    required this.posts,
    required this.hasNextPage,
    required this.fetchNextPage,
  });
  final List<Post> posts;
  final bool hasNextPage;
  final VoidCallback fetchNextPage;
  @override
  State<_PostLateralReader> createState() => _PostLateralReaderState();
}

class _PostLateralReaderState extends State<_PostLateralReader> {
  final PageController _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int index = _index.clamp(0, widget.posts.length - 1);
    return Stack(
      children: [
        SidewaysPageScope(
          controller: _controller,
          counterCount: widget.posts.length,
          child: PageView.builder(
            controller: _controller,
            itemCount: widget.posts.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              if (widget.hasNextPage && i >= widget.posts.length - 3) {
                widget.fetchNextPage();
              }
            },
            itemBuilder: (context, i) => LateralComicPage(
              pageKey: widget.posts[i].id,
              child: ImageCacheSizeProvider(
                size: 1600,
                child: PostComicTile(post: widget.posts[i], keepAlive: true),
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12,
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 700
                ? const SizedBox.shrink()
                : LateralPageCounter(index: index, count: widget.posts.length),
          ),
        ),
      ],
    );
  }
}

class PostTimelineSliver extends StatelessWidget {
  const PostTimelineSliver({
    super.key,
    required this.state,
    required this.fetchNextPage,
    this.compact = false,
    this.emptyText = 'No posts',
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;

  /// Half-width Gallery Timeline column (§232): tiles scale
  /// their action row to fit.
  final bool compact;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    return SliverSkeletonPaging<Post>(
      state: state,
      fetchNextPage: fetchNextPage,
      ghost: PostGhost.new,
      builder: (context, state, fetchNextPage) => PagedSliverList(
        state: state,
        fetchNextPage: fetchNextPage,
        builderDelegate: defaultPagedChildBuilderDelegate<Post>(
          onRetry: fetchNextPage,
          onEmpty: Text(emptyText),
          onError: Text(context.tr('Failed to load posts')),
          hideError:
              isFurTrackHost(
                context.read<IdentityClient?>()?.identity.host ?? '',
              ) ||
              _readablePostError(state.error) != null ||
              state.error is PixivChallengeException ||
              state.error is FurAffinityChallengeException,
          onEnd: Text(context.tr('No more posts')),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostFeedTile(post: item, compact: compact),
            ),
          ),
        ),
      ),
    );
  }
}

/// The exact readable message of a source failure, when the
/// adapter produced one. The paging error state below only says
/// "Failed to load posts", which hides whether the site blocked
/// the request, rate-limited it, or never answered — the banner
/// above carries the adapter's own diagnosis.
String? _readablePostError(Object? error) => switch (error) {
  FursuitDbException(:final message) => message,
  RedditException(:final message) => message,
  TailspaceException(:final message) => message,
  FurPicException(:final message) => message,
  AnthroArtException(:final message) => message,
  InkbunnyException(:final message) => message,
  Rule34Exception(:final message) => message,
  WildDreamException(:final message) => message,
  SoFurryException(:final message) => message,
  BoothException(:final message) => message,
  ItchException(:final message) => message,
  CustomHostException(:final message) => message,
  TwitterNitterFailoverException(:final message) => message,
  UnsupportedError(message: final String message) => message,
  _ => null,
};
