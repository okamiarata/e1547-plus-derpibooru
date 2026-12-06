import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class PostList extends StatelessWidget {
  const PostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) => PullToRefresh.noted(
      onRefresh: () async {
        final List<int>? before = query.state.data?.pages.firstOrNull;
        await query.invalidate();
        if (query.state.isError) return const RefreshNote('Failed to refresh');
        if (before != null &&
            listEquals(before, query.state.data?.pages.firstOrNull)) {
          return const RefreshNote('Up to date');
        }
        return null;
      },
      child: CustomScrollView(
        primary: true,
        slivers: [
          // A FurAffinity load that failed on a Cloudflare challenge
          // is not a plain fetch failure: the stored clearance is
          // stale, and only a fresh browser sign-in mints a new
          // one. Offer it here, in place, instead of the bare
          // "Failed to load posts" below.
          if (state.error is BlueskyGuestSearchException ||
              state.error is BlueskySessionExpiredException)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _BlueskySignInBanner(
                  expired: state.error is BlueskySessionExpiredException,
                  onSignedIn: () => query.invalidate(),
                ),
              ),
            ),
          if (state.error is FurAffinityChallengeException ||
              state.error is PixivChallengeException)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _FurAffinityChallengeBanner(
                  pixiv: state.error is PixivChallengeException,
                  onSignedIn: () => query.invalidate(),
                ),
              ),
            ),
          if (_readablePostError(state.error) != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_readablePostError(state.error)!),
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
    ),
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
              child: const Text('Sign in'),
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
    this.pixiv = false,
  });

  final bool pixiv;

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
              pixiv
                  ? 'Pixiv asked for a browser check'
                  : 'FurAffinity asked for a browser check',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Your sign-in is still there, but the browser check it '
              'came with expired. Sign in on the website again to '
              'refresh it.',
            ),
            const SizedBox(height: 12),
            FilledButton(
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
                if (context.mounted) await onSignedIn();
              },
              child: const Text('Sign in again'),
            ),
          ],
        ),
      ),
    );
  }
}

class SliverPostList extends StatelessWidget {
  const SliverPostList({super.key, this.displayType});

  final PostDisplayType? displayType;

  @override
  Widget build(BuildContext context) => PostPageQueryBuilder(
    builder: (context, state, query) => switch (displayType ??
        context.watch<PostDisplayController?>()?.value ??
        PostDisplayType.grid) {
      PostDisplayType.grid => PostGridSliver(
        state: state.paging,
        fetchNextPage: query.getNextPage,
      ),
      PostDisplayType.comic => PostComicSliver(
        state: state.paging,
        fetchNextPage: query.getNextPage,
      ),
      PostDisplayType.timeline => PostTimelineSliver(
        state: state.paging,
        fetchNextPage: query.getNextPage,
      ),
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
      onEmpty: const Text('No posts'),
      onError: const Text('Failed to load posts'),
      onEnd: const Text('No more posts'),
      itemBuilder: itemBuilder,
    );

    Widget itemBuilder(context, item, index) => ImageCacheSizeProvider(
      size: TileLayout.of(context).tileSize * 2,
      child: PostTile(post: item),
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
                (context, item, index) => AspectRatio(
                  aspectRatio: 1 / (item.height / item.width),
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
          onEmpty: const Text('No posts'),
          onError: const Text('Failed to load posts'),
          onEnd: const Text('No more posts'),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostComicTile(post: item),
            ),
          ),
        ),
      ),
    );
  }
}

class PostTimelineSliver extends StatelessWidget {
  const PostTimelineSliver({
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
          onEmpty: const Text('No posts'),
          onError: const Text('Failed to load posts'),
          onEnd: const Text('No more posts'),
          itemBuilder: (context, item, index) => Padding(
            padding:
                LimitedWidthLayout.maybeOf(context)?.padding ?? EdgeInsets.zero,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostFeedTile(post: item),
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
  AnthroArtException(:final message) => message,
  TwitterNitterFailoverException(:final message) => message,
  UnsupportedError(message: final String message) => message,
  _ => null,
};
