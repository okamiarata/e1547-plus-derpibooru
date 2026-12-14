import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter/material.dart';
import 'package:like_button/like_button.dart';

class PostSelectionAppBar extends StatelessWidget with AppBarBuilderWidget {
  const PostSelectionAppBar({super.key, required this.child});

  @override
  final PreferredSizeWidget child;

  @override
  Widget build(BuildContext context) {
    return SelectionAppBar<Post>(
      child: child,
      titleBuilder: (context, data) => data.selections.length == 1
          ? Text('post #${data.selections.first.id}')
          : Text('${data.selections.length} posts'),
      actionBuilder: (context, data) => [
        ValueListenableBuilder<int>(
          valueListenable: LocalPostBookmarks.instance.version,
          builder: (context, _, _) {
            final String host = context.read<Client>().identity.host;
            final bool allBookmarked =
                data.selections.isNotEmpty &&
                data.selections.every(
                  (post) => LocalPostBookmarks.instance.isBookmarked(
                    host: host,
                    postId: post.id,
                  ),
                );
            return IconButton(
              icon: Icon(
                allBookmarked ? Icons.bookmark : Icons.bookmark_border,
              ),
              tooltip: allBookmarked
                  ? 'Remove local bookmarks'
                  : 'Bookmark locally',
              onPressed: () async {
                await LocalPostBookmarks.instance.setBookmarked([
                  for (final Post post in data.selections)
                    LocalPostBookmark(
                      host: LocalPostBookmarks.normalizeHost(host),
                      url: postPageUrl(post: post, host: host),
                      bookmarkedAt: DateTime.now(),
                      post: post,
                    ),
                ], bookmarked: !allBookmarked);
                data.onChanged({});
              },
            );
          },
        ),
        IconButton(
          icon: const Icon(Icons.file_download),
          onPressed: () {
            postDownloadingNotification(context, Set.from(data.selections));
            data.onChanged({});
          },
        ),
        if (supportsPostFavorite(
          context.read<Client>().identity.host,
          headers: context.read<Client>().identity.headers,
        ))
          InkResponse(
            onTap: () {},
            child: LikeButton(
              isLiked:
                  data.selections.isNotEmpty &&
                  data.selections.every((post) => post.isFavorited),
              circleColor: const CircleColor(
                start: Colors.pink,
                end: Colors.red,
              ),
              bubblesColor: const BubblesColor(
                dotPrimaryColor: Colors.pink,
                dotSecondaryColor: Colors.red,
              ),
              likeBuilder: (bool isLiked) => Icon(
                Icons.favorite,
                color: isLiked
                    ? Colors.pinkAccent
                    : Theme.of(context).iconTheme.color,
              ),
              onTap: (isLiked) async {
                postFavoritingNotification(
                  context,
                  Set.from(data.selections),
                  isLiked,
                );
                data.onChanged({});
                return !isLiked;
              },
            ),
          ),
      ],
    );
  }
}
