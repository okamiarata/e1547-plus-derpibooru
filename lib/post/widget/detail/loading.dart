import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class PostLoadingPage extends StatelessWidget {
  const PostLoadingPage(this.id, {super.key});

  final int id;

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
                (isPixivHost(client.identity.host) &&
                    isPixivPartialPost(data)) ||
                (isAnthroArtHost(client.identity.host) &&
                    isAnthroArtPartialPost(data)));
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
        return LoadingPage(
          isLoading:
              (state.isLoading || state.isInitial || partial) && !state.isError,
          isError: state.isError,
          isEmpty: data == null || partial,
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
          onEmpty: const Text('Post not found'),
          child: (context) => PostDetail(post: state.data!),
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

void pushPostLoadingPage(BuildContext context, int id) {
  final filter = context.read<PostFilter?>();
  final Client? client = context.read<Client?>();
  Navigator.of(context).push(
    DismissRoute<void>(
      builder: (context) => PostRouteScope(
        params: null,
        filter: filter,
        client: client,
        child: PostLoadingPage(id),
      ),
    ),
  );
}
