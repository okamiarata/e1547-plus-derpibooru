import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PostLoadingPage extends StatelessWidget {
  const PostLoadingPage(this.id, {super.key, this.onTapImage});

  final int id;

  /// §467: tapping the loaded image keeps the enclosing
  /// gallery's swipe (fullscreen gallery at this post) instead
  /// of a single-post fullscreen with no neighbours.
  final VoidCallback? onTapImage;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.posts.useGet(id: id);
    final Widget page = QueryBuilder(
      query: query,
      builder: (context, state) {
        // A cached FurAffinity list partial is not a loaded
        // detail: it stays in the loading/error state until the
        // full submission replaces it, instead of showing the
        // enlarged thumbnail with epoch date and 0 B as if done.
        final Post? data = state.data;
        final bool partial =
            data != null &&
            ((isFurAffinityHost(client.identity.host) &&
                    isFurAffinityPartialPost(data)) ||
                (isFursuitDbHost(client.identity.host) &&
                    isFursuitDbPartialPost(data)) ||
                (isTailspaceHost(client.identity.host) &&
                    isTailspacePartialPost(data)) ||
                (isCustomHostGalleryHost(client.identity.host) &&
                    isCustomHostPartialPost(data)) ||
                (isWildDreamHost(client.identity.host) &&
                    isWildDreamPartialPost(data)) ||
                (isSoFurryHost(client.identity.host) &&
                    isSoFurryPartialPost(data)) ||
                (isEhentaiFamilyHost(client.identity.host) &&
                    isEhentaiPartialPost(data)) ||
                (isPixivHost(client.identity.host) &&
                    isPixivPartialPost(data)) ||
                (isAnthroArtHost(client.identity.host) &&
                    isAnthroArtPartialPost(data)) ||
                (isNewgroundsHost(client.identity.host) &&
                    (isNewgroundsPartialPost(data) ||
                        newgroundsArtNeedsDetail(data))) ||
                // §1050: nhentai list card has no tags;
                // skeleton until the detail replaces it.
                (isNhentaiHost(client.identity.host) &&
                    isNhentaiPartialPost(data)) ||
                // §1072: HentaiDB listing book card is a
                // partial; skeleton until detail replaces it.
                (isHentaiDbHost(client.identity.host) &&
                    isHentaiDbPartialPost(data)) ||
                // §1097: Hanimu list card is a partial;
                // skeleton until detail replaces it.
                (isHanimuHost(client.identity.host) &&
                    isHanimuPartialPost(data)) ||
                // §1188: Nyiff list card is a partial.
                (isNyiffHost(client.identity.host) &&
                    isNyiffPartialPost(data)) ||
                (isLionWebsiteHost(client.identity.host) &&
                    isLionWebsitePartialPost(data)) ||
                (isYiffPartyHost(client.identity.host) &&
                    isYiffPartyPartialPost(data)) ||
                // §1395: Ver listing card is a partial.
                ((isVerComicsPornoHost(client.identity.host) ||
                        isVerMangaPornoHost(client.identity.host)) &&
                    isVerPartialPost(data)));
        final Object? error = state.error;
        // Hard prohibited category (Okami, 2026-12-12): a
        // direct link is denied soberly, with no image and
        // no skeleton thumbnail, even from a cached summary.
        final PostSummary? summary =
            client.posts.partialPostCache.get(id) ?? data;
        if ((data != null &&
                postIsProhibited(host: client.identity.host, post: data)) ||
            (summary != null &&
                postIsProhibited(host: client.identity.host, post: summary))) {
          return const Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  prohibitedContentMessage,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        // §704: an EH/EX list post already carries the
        // full gdata metadata (tags/author/title/pool);
        // only the page image is a thumb. Show that detail
        // while the full page loads instead of a metadata
        // skeleton, and let the image upgrade in place.
        // Errors still surface with Retry below.
        // §1090: a partial that the finished query
        // returned is the loaded detail (e.g. nhentai
        // gallery with pages but no tags): skeleton
        // only while the fetch is actually running,
        // never eternal after success.
        final bool partialLoading =
            partial && (state.isLoading || state.isInitial);
        final bool ehMetadataReady =
            partial &&
            isEhentaiFamilyHost(client.identity.host) &&
            data.tags.values.any((tags) => tags.isNotEmpty) &&
            state.isLoading &&
            !state.isError;
        return LoadingPage(
          isLoading:
              (state.isLoading || state.isInitial || partialLoading) &&
              !state.isError,
          isError: state.isError,
          isEmpty: (data == null || partialLoading) && !ehMetadataReady,
          skeleton: (context) => PostDetail(
            post: const PostGhost(),
            summary: client.posts.partialPostCache.get(id) ?? data,
          ),
          onError: Text(
            error == null
                ? 'Failed to load post'
                : isNetworkError(error)
                ? 'Failed to load post: '
                      '${networkErrorMessage(error, host: client.identity.host)}'
                : 'Failed to load post: $error',
          ),
          onRetry: () {
            // A cached miss must not replay forever: forget it
            // so Try again asks the original source again.
            client.posts.postLoader.forget(id);
            query.invalidate();
          },
          onEmpty: Text(context.tr('Post not found')),
          child: (context) =>
              PostDetail(post: state.data!, onTapImage: onTapImage),
        );
      },
    );
    if (context.watch<PostFilter?>() != null) return page;
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: page,
    );
  }
}

/// Fullscreen twin of [PostLoadingPage] (§467): a partial list
/// item (FurAffinity thumb, DeviantArt/SoFurry/WildDream/
/// Tailspace/Custom Host partial) swiped to in the fullscreen
/// gallery fetches its full post and shows it fullscreen, so
/// the swipe never dead-ends on a thumbnail or a detail page.
class PostFullscreenLoadingPage extends StatelessWidget {
  const PostFullscreenLoadingPage(this.id, {super.key});

  final int id;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.posts.useGet(id: id);
    return QueryBuilder(
      query: query,
      builder: (context, state) {
        final Post? data = state.data;
        final bool partial =
            data != null &&
            ((isFurAffinityHost(client.identity.host) &&
                    isFurAffinityPartialPost(data)) ||
                (isFursuitDbHost(client.identity.host) &&
                    isFursuitDbPartialPost(data)) ||
                (isTailspaceHost(client.identity.host) &&
                    isTailspacePartialPost(data)) ||
                (isCustomHostGalleryHost(client.identity.host) &&
                    isCustomHostPartialPost(data)) ||
                (isWildDreamHost(client.identity.host) &&
                    isWildDreamPartialPost(data)) ||
                (isSoFurryHost(client.identity.host) &&
                    isSoFurryPartialPost(data)) ||
                (isEhentaiFamilyHost(client.identity.host) &&
                    isEhentaiPartialPost(data)) ||
                (isPixivHost(client.identity.host) &&
                    isPixivPartialPost(data)) ||
                (isAnthroArtHost(client.identity.host) &&
                    isAnthroArtPartialPost(data)) ||
                (isNewgroundsHost(client.identity.host) &&
                    (isNewgroundsPartialPost(data) ||
                        newgroundsArtNeedsDetail(data))) ||
                // §1050: nhentai list card has no tags;
                // skeleton until the detail replaces it.
                (isNhentaiHost(client.identity.host) &&
                    isNhentaiPartialPost(data)) ||
                // §1072: HentaiDB listing book card is a
                // partial; skeleton until detail replaces it.
                (isHentaiDbHost(client.identity.host) &&
                    isHentaiDbPartialPost(data)) ||
                // §1097: Hanimu list card is a partial;
                // skeleton until detail replaces it.
                (isHanimuHost(client.identity.host) &&
                    isHanimuPartialPost(data)) ||
                // §1188: Nyiff list card is a partial.
                (isNyiffHost(client.identity.host) &&
                    isNyiffPartialPost(data)) ||
                (isLionWebsiteHost(client.identity.host) &&
                    isLionWebsitePartialPost(data)) ||
                (isYiffPartyHost(client.identity.host) &&
                    isYiffPartyPartialPost(data)) ||
                // §1395: Ver listing card is a partial.
                ((isVerComicsPornoHost(client.identity.host) ||
                        isVerMangaPornoHost(client.identity.host)) &&
                    isVerPartialPost(data)));
        if (data != null &&
            postIsProhibited(host: client.identity.host, post: data)) {
          return const Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  prohibitedContentMessage,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        if (data == null ||
            (partial &&
                (state.isLoading || state.isInitial || state.isError))) {
          return Scaffold(
            body: Center(
              child: state.isError
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Failed to load post: ${state.error}',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () {
                              client.posts.postLoader.forget(id);
                              query.invalidate();
                            },
                            child: Text(context.tr('Retry')),
                          ),
                        ],
                      ),
                    )
                  : const HexagonalLoadingIndicator(),
            ),
          );
        }
        return PostFullscreen(post: data);
      },
    );
  }
}

void pushPostLoadingPage(
  BuildContext context,
  int id, {
  Client? clientOverride,
}) {
  // §558: shell callers (playback bar) have providers
  // but no Navigator above them; read null-safe and
  // push through the shell Navigator.
  T? readOrNull<T>() {
    try {
      return context.read<T>();
    } on Object {
      return null;
    }
  }

  final filter = readOrNull<PostFilter?>();
  // §526: cross-source detail (Fluffle result while another
  // source is active) loads through its exact account.
  final Client? client = clientOverride ?? readOrNull<Client?>();
  final NavigatorState? navigator = MenuNavigatorScope.maybeOf(context);
  if (navigator == null) return;
  navigator.push(
    DismissRoute<void>(
      // §1123: named so a new Streaming detail can
      // replace this page instead of stacking over
      // a stale error from the previous source.
      settings: const RouteSettings(name: 'fluffy-post-detail-loading'),
      builder: (context) => PostRouteScope(
        params: null,
        filter: filter,
        client: client,
        child: PostLoadingPage(id),
      ),
    ),
  );
}
