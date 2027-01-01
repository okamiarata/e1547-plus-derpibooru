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
      final Widget list = PullToRefresh.noted(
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
                  child: AutoWebSessionOpener(
                    errorText:
                        'This source needs a website session. '
                        'Please sign in again.',
                    identity: context.read<IdentityClient>().identity,
                    onReturn: () => query.invalidate(),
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
                  // §1145: the BOOTH banner bypassed the
                  // §1132 auto-opener, so on PC the website
                  // session never opened by itself — only
                  // the manual Reconnect button showed.
                  child: AutoWebSessionOpener(
                    errorText: _readablePostError(state.error)!,
                    identity: context.read<IdentityClient>().identity,
                    onReturn: () => query.invalidate(),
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
                                        hostSessionCapturePage(
                                          context,
                                          identity,
                                        ),
                                  ),
                                );
                                await query.invalidate();
                              },
                              icon: const Icon(Icons.add),
                              label: Text(
                                context.tr('Reconnect BOOTH session'),
                              ),
                            ),
                          ],
                        ),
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
                  child: AutoWebSessionOpener(
                    errorText: friendlySourceError(
                      _readablePostError(state.error)!,
                    ),
                    identity: context.read<IdentityClient>().identity,
                    onReturn: () => query.invalidate(),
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
              ),
            SliverPadding(
              padding: defaultActionListPadding,
              sliver: SliverPostList(displayType: displayType),
            ),
          ],
        ),
      );
      // §1396: pool en lectura vertical — barra inferior
      // + pastilla y regreso directo a la página guardada.
      // Sin scope (búsqueda general) o en grid/lateral, la
      // lista va como antes (lateral ya trae su overlay).
      final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
      if (scope == null || effectiveDisplay != PostDisplayType.comic) {
        return list;
      }
      return _PoolReadingChrome(
        loaded:
            state.data?.pages.fold<int>(0, (sum, page) => sum + page.length) ??
            0,
        hasNextPage: state.paging.hasNextPage,
        fetchNextPage: query.getNextPage,
        child: list,
      );
    },
  );
}

/// §1396 (Okami 2027-01-01): chrome del pool vertical —
/// barra de progreso inferior + pastilla pág. X/Y, guarda
/// vía _ReadingPageReporter (§1085) y al reabrir salta
/// directo a la página guardada (fracción de scroll +
/// ensureVisible de la página exacta; si aún no carga por
/// paginación, pide páginas hasta alcanzarla). Terminado
/// conserva aviso Releer. Nunca en grid.
class _PoolReadingChrome extends StatefulWidget {
  const _PoolReadingChrome({
    required this.loaded,
    required this.hasNextPage,
    required this.fetchNextPage,
    required this.child,
  });

  final int loaded;
  final bool hasNextPage;
  final VoidCallback fetchNextPage;
  final Widget child;

  @override
  State<_PoolReadingChrome> createState() => _PoolReadingChromeState();
}

class _PoolReadingChromeState extends State<_PoolReadingChrome> {
  ReadingProgressEntry? _entry;
  bool _resumed = false;
  bool _banner = false;
  double _fraction = 0;
  int _fetchSignature = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
      if (scope == null) return;
      final ReadingProgressEntry? entry = await ReadingProgressStore.get(
        scope.progressKey,
      );
      if (!mounted || entry == null) return;
      setState(() {
        _entry = entry;
        _banner = entry.finished;
      });
      _maybeResume();
    });
  }

  @override
  void didUpdateWidget(_PoolReadingChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loaded != widget.loaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeResume());
    }
  }

  void _maybeResume() {
    final ReadingProgressEntry? entry = _entry;
    if (!mounted || _resumed || entry == null || widget.loaded <= 0) return;
    if (readingResumeNeedsFetch(entry, widget.loaded, widget.hasNextPage)) {
      if (_fetchSignature != widget.loaded) {
        _fetchSignature = widget.loaded;
        widget.fetchNextPage();
      }
      return;
    }
    if (!readingAutoResume(entry)) return;
    _resumed = true;
    _jump(entry, 0);
  }

  void _jump(ReadingProgressEntry entry, int attempt) {
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    final ScrollPosition? position = scope?.scrollPosition;
    if (position != null && position.hasContentDimensions) {
      position.jumpTo(
        (entry.fraction * position.maxScrollExtent).clamp(
          0.0,
          position.maxScrollExtent,
        ),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final BuildContext? pageContext =
          scope?.pageKeys[entry.pageIndex]?.currentContext;
      if (pageContext != null) {
        Scrollable.ensureVisible(pageContext, alignment: 0.02);
      } else if (attempt < 3) {
        _jump(entry, attempt + 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    final int loaded = widget.loaded;
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.maxScrollExtent > 0) {
          final double fraction =
              (notification.metrics.pixels /
                      notification.metrics.maxScrollExtent)
                  .clamp(0.0, 1.0);
          if ((fraction - _fraction).abs() > 0.001) {
            setState(() => _fraction = fraction);
          }
        }
        return false;
      },
      child: Stack(
        children: [
          Positioned.fill(child: widget.child),
          if (loaded > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<int?>(
                valueListenable: scope!.visibleIndex,
                builder: (context, visible, _) => ReadingProgressOverlay(
                  index: (visible ?? _entry?.pageIndex ?? 0).clamp(
                    0,
                    loaded - 1,
                  ),
                  total: loaded,
                  finished: _entry?.finished ?? false,
                  fraction: _fraction,
                ),
              ),
            ),
          if (_banner && _entry != null)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: ListTile(
                  dense: true,
                  title: const Text('Ya lo terminaste'),
                  trailing: TextButton(
                    onPressed: () {
                      setState(() => _banner = false);
                      scope?.scrollPosition?.jumpTo(0);
                    },
                    child: const Text('Releer'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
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
          itemBuilder: (context, item, index) => _ReadingPageReporter(
            index: index,
            post: item,
            total: state.pages?.expand((page) => page).length ?? index + 1,
            hasNextPage: state.hasNextPage,
            child: Padding(
              padding:
                  LimitedWidthLayout.maybeOf(context)?.padding ??
                  EdgeInsets.zero,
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
  ReadingProgressEntry? _entry;
  bool _banner = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
      if (scope == null) return;
      final ReadingProgressEntry? entry = await ReadingProgressStore.get(
        scope.progressKey,
      );
      if (!mounted || entry == null) return;
      setState(() {
        _entry = entry;
        _banner = entry.finished;
      });
      // §1396: reabrir en lectura regresa directo.
      if (scope.autoResume || readingAutoResume(entry)) _jump(entry);
    });
  }

  void _jump(ReadingProgressEntry entry) {
    final int index = entry.finished
        ? 0
        : readingResumeIndex(entry, [for (final p in widget.posts) p.id]);
    setState(() {
      _index = index;
      _banner = false;
    });
    if (_controller.hasClients) _controller.jumpToPage(index);
  }

  void _record(int i) {
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    if (scope == null || widget.posts.isEmpty) return;
    final Post post = widget.posts[i];
    ReadingProgressStore.record(
      key: scope.progressKey,
      host: scope.host,
      title: scope.title,
      cover: widget.posts.first.preview ?? widget.posts.first.sample,
      poolId: scope.poolId,
      poolTag: scope.poolTag,
      pageId: post.id,
      pageIndex: i,
      // Con más páginas por cargar el total aún no es el
      // final: no marcar terminado sobre un total parcial.
      total: widget.hasNextPage ? widget.posts.length + 1 : widget.posts.length,
      fraction: widget.posts.length <= 1 ? 1 : i / (widget.posts.length - 1),
      nsfw: widget.posts.any((p) => p.rating != Rating.s),
      prohibited: postIsProhibited(host: scope.host, post: post),
    );
  }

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
              _record(i);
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
          left: 0,
          right: 0,
          bottom: 0,
          child: ReadingProgressOverlay(
            index: index,
            total: widget.posts.length,
            finished: _entry?.finished ?? false,
          ),
        ),
        if (_banner && _entry != null)
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                dense: true,
                title: Text(
                  _entry!.finished
                      ? 'Ya lo terminaste'
                      : 'Te quedaste en la pág. ${_entry!.pageIndex + 1}',
                ),
                trailing: TextButton(
                  onPressed: () => _jump(_entry!),
                  child: Text(_entry!.finished ? 'Releer' : 'Continuar'),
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

/// §1085: reporta la página vertical visible al lector
/// compartido. Sin scope (búsqueda general) no registra:
/// la marca es de la obra/pool, no de cualquier lista.
class _ReadingPageReporter extends StatefulWidget {
  const _ReadingPageReporter({
    required this.index,
    required this.post,
    required this.total,
    required this.hasNextPage,
    required this.child,
  });
  final int index;
  final Post post;
  final int total;
  final bool hasNextPage;
  final Widget child;
  @override
  State<_ReadingPageReporter> createState() => _ReadingPageReporterState();
}

class _ReadingPageReporterState extends State<_ReadingPageReporter> {
  ScrollPosition? _position;
  bool _scheduled = false;
  int _reported = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ScrollPosition? position = Scrollable.maybeOf(context)?.position;
    if (!identical(position, _position)) {
      _position?.removeListener(_schedule);
      _position = position;
      _position?.addListener(_schedule);
    }
    _schedule();
  }

  @override
  void dispose() {
    _position?.removeListener(_schedule);
    super.dispose();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      _check();
    });
  }

  void _check() {
    if (!mounted || _reported == widget.index) return;
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    if (scope == null) return;
    final RenderObject? render = context.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) return;
    final double top = render.localToGlobal(Offset.zero).dy;
    final double viewport = MediaQuery.sizeOf(context).height;
    if (top < -render.size.height * 0.5 || top > viewport * 0.6) return;
    _reported = widget.index;
    if (scope.visibleIndex.value != widget.index) {
      scope.visibleIndex.value = widget.index;
    }
    scope.scrollPosition = _position;
    final ScrollPosition? position = _position;
    final double scrollFraction =
        position != null &&
            position.hasContentDimensions &&
            position.maxScrollExtent > 0
        ? (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0)
        : widget.total <= 1
        ? 1
        : widget.index / (widget.total - 1);
    ReadingProgressStore.record(
      key: scope.progressKey,
      host: scope.host,
      title: scope.title,
      cover: widget.post.preview ?? widget.post.sample,
      poolId: scope.poolId,
      poolTag: scope.poolTag,
      pageId: widget.post.id,
      pageIndex: widget.index,
      total: widget.hasNextPage ? widget.total + 1 : widget.total,
      fraction: scrollFraction,
      nsfw: widget.post.rating != Rating.s,
      prohibited: postIsProhibited(host: scope.host, post: widget.post),
    );
  }

  @override
  Widget build(BuildContext context) {
    _schedule();
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    if (scope == null) return widget.child;
    // §1396: llave por página para regreso exacto.
    return KeyedSubtree(
      key: scope.pageKeys.putIfAbsent(widget.index, GlobalKey.new),
      child: widget.child,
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
  // §1165: Manga guest/session exceptions name
  // themselves in the banner, never the bare
  // «Failed to load posts» (VerComicsPorno phone).
  VerComicsPornoException(:final message) => message,
  EhentaiException(:final message) => message,
  MyGalleryException(:final message) => message,
  NhentaiException(:final message) => message,
  HentaiDbException(:final message) => message,
  ComixException(:final message) => message,
  BatCaveException(:final message) => message,
  TmoHentaiException(:final message) => message,
  // §1147: a plain Bluesky failure (guest Home 403/429/
  // network) names itself with Retry/Sign in instead of
  // the bare «Failed to load posts» Okami saw on PC; the
  // guest-search/expired subclasses keep their banner.
  BlueskyException(:final message) => message,
  ItchException(:final message) => message,
  CustomHostException(:final message) => message,
  TwitterNitterFailoverException(:final message) => message,
  UnsupportedError(message: final String message) => message,
  // §1132: a bare 401/403 (FurAffinity PC, Okami
  // 2026-12-28) is a session failure, not a generic
  // one: friendlySourceError names sign-in, so the
  // card and the auto-open below can act on it.
  final Object error
      when sessionErrorNeedsSignIn(friendlySourceError('$error')) =>
    friendlySourceError('$error'),
  _ => null,
};
