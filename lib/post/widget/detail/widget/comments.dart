import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Sources whose replies are a thread, shown as comments in
/// the e621 style (author, text, media only when present)
/// instead of a post grid: Bluesky, Twitter and Reddit.
bool isThreadCommentsHost(String host) =>
    isBlueskyHost(host) || isTwitterHost(host) || isRedditHost(host);

/// Opens the comments of [post] the way its source serves
/// them: thread sources get the comment-style thread view,
/// everything else the regular comments page.
void pushPostComments(BuildContext context, Post post) {
  final String host = context.read<Client>().identity.host;
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => preserveClientRoute(
        context,
        isThreadCommentsHost(host)
            ? ThreadCommentsPage(post: post)
            : PostCommentsPage(postId: post.id),
      ),
    ),
  );
}

class CommentDisplay extends StatelessWidget {
  const CommentDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §409 Creator replaces Comments with Notes.
    if (CreatorDetailScope.of(context) != null) {
      return const SizedBox.shrink();
    }
    // anthro.art comments need an account this guest source
    // does not use: no comments button, no section below.
    // db.fursuit.me has no comments at all.
    final client = context.watch<Client>();
    // §979: known non-booru sources without their own
    // comment route (Newgrounds, Pawchive, Tumblr, …)
    // get no button; thread sources keep theirs.
    if ((!hostHasInAppComments(client.identity.host) &&
            !isThreadCommentsHost(client.identity.host)) ||
        isAnthroArtHost(client.identity.host) ||
        isInkbunnyHost(client.identity.host) ||
        isRule34Host(client.identity.host) ||
        isFursuitDbHost(client.identity.host) ||
        isReadOnlyCustomHostGalleryHost(client.identity.host) ||
        isWildDreamHost(client.identity.host) ||
        isBoothHost(client.identity.host) ||
        isItchHost(client.identity.host) ||
        isSoFurryHost(client.identity.host) ||
        isPixivHost(client.identity.host) ||
        isYerfHost(client.identity.host) ||
        // DeviantArt comments are OAuth-only; guest RSS/oEmbed
        // carry counts but no bodies, so no dead-end button.
        (isDeviantArtHost(client.identity.host) &&
            !client.deviantArtSession.hasSession)) {
      return const SizedBox();
    }
    if (post.commentCount <= 0) return const SizedBox();
    // Bluesky/Twitter replies and Reddit comments open as a
    // comment-style thread (text/media), never as a post grid:
    // text-only replies used to show as empty grid tiles.
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => pushPostComments(context, post),
                style: ButtonStyle(
                  foregroundColor: WidgetStateProperty.all(
                    Theme.of(context).textTheme.bodyMedium!.color,
                  ),
                  overlayColor: WidgetStateProperty.all(
                    Theme.of(context).splashColor,
                  ),
                ),
                child: Text('COMMENTS (${post.commentCount})'),
              ),
            ),
          ],
        ),
        const Divider(),
      ],
    );
  }
}

class SliverPostCommentSection extends StatelessWidget {
  const SliverPostCommentSection({super.key, required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) {
    if (CreatorDetailScope.of(context) != null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final client = context.watch<Client>();
    // Thread sources (Bluesky/Twitter/Reddit) show their
    // replies from the COMMENTS button, not inline below.
    if (isThreadCommentsHost(client.identity.host) ||
        // §979: no inline section where the source has no
        // comment route (it asked Newgrounds for the booru
        // `/comments.json` and 404ed).
        !hostHasInAppComments(client.identity.host) ||
        isPixivHost(client.identity.host) ||
        isAnthroArtHost(client.identity.host) ||
        isInkbunnyHost(client.identity.host) ||
        isRule34Host(client.identity.host) ||
        isFursuitDbHost(client.identity.host) ||
        isReadOnlyCustomHostGalleryHost(client.identity.host) ||
        isWildDreamHost(client.identity.host) ||
        isBoothHost(client.identity.host) ||
        isItchHost(client.identity.host) ||
        isSoFurryHost(client.identity.host) ||
        isYerfHost(client.identity.host) ||
        (isDeviantArtHost(client.identity.host) &&
            !client.deviantArtSession.hasSession)) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return FilterControllerProvider(
      create: (_) => CommentFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => CommentParamsController(
          CommentParams(
            postId: postId,
            groupBy: CommentGroupBy.comment,
            order: CommentOrder.oldest,
          ),
        ),
        builder: (context, _) => SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              context.tr('Comments'),
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                          CommentListDropdown(),
                        ],
                      ),
                    ),
                    SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
              ).add(const EdgeInsets.only(bottom: 30)),
              sliver: const SliverCommentList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// A thread (Bluesky/Twitter replies, Reddit comments) as a
/// comments list in the e621 style: avatar, author, time,
/// text, and the entry's media below the text when it has
/// any. Text-only entries show text only — no grid, no empty
/// image placeholder.
class ThreadCommentsPage extends StatefulWidget {
  const ThreadCommentsPage({super.key, required this.post, this.loader});

  final Post post;

  /// Test seam: loads the entries instead of the source client.
  final Future<List<ThreadCommentEntry>> Function()? loader;

  @override
  State<ThreadCommentsPage> createState() => _ThreadCommentsPageState();
}

class _ThreadCommentsPageState extends State<ThreadCommentsPage> {
  late Future<List<ThreadCommentEntry>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.loader?.call() ?? _load();
  }

  Future<List<ThreadCommentEntry>> _load() {
    final client = context.read<Client>();
    final String host = client.identity.host;
    if (isBlueskyHost(host)) {
      return client.posts.blueskyThreadComments(id: widget.post.id);
    }
    if (isTwitterHost(host)) {
      return client.posts.twitterThreadComments(id: widget.post.id);
    }
    return client.posts.redditComments(id: widget.post.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Comments'))),
      body: FutureBuilder<List<ThreadCommentEntry>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to load comments.\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final List<ThreadCommentEntry>? entries = snapshot.data;
          if (entries == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (entries.isEmpty) {
            return Center(child: Text(context.tr('No comments')));
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: entries.length,
            itemBuilder: (context, index) =>
                ThreadCommentTile(entry: entries[index]),
          );
        },
      ),
    );
  }
}

/// One comment-style thread entry, mirroring the e621
/// [CommentTile] layout (avatar, header, body, divider).
class ThreadCommentTile extends StatelessWidget {
  const ThreadCommentTile({super.key, required this.entry});

  final ThreadCommentEntry entry;

  @override
  Widget build(BuildContext context) {
    final Post? media = entry.mediaPost;
    return Padding(
      padding: EdgeInsets.only(left: min(entry.depth, 6) * 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8, top: 4),
                child: _avatar(context),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TimedText(
                      created: entry.createdAt,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          entry.authorHandle == null
                              ? entry.authorName
                              : '${entry.authorName} '
                                    '@${entry.authorHandle}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (entry.body.trim().isNotEmpty)
                      SelectableText(entry.body.trim()),
                    if (entry.isOriginal)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          context.tr('Original post'),
                          style: TextStyle(
                            fontSize: 12,
                            color: dimTextColor(context),
                          ),
                        ),
                      ),
                    if (media != null) _media(context, media),
                    if (entry.score != 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Dimmed(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                entry.score >= 0
                                    ? Icons.arrow_upward
                                    : Icons.arrow_downward,
                                size: smallIconSize(context),
                              ),
                              const SizedBox(width: 4),
                              Text('${entry.score}'),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
  }

  Widget _avatar(BuildContext context) {
    final String? url = entry.authorAvatarUrl;
    if (url != null && url.isNotEmpty) {
      return CircleAvatar(
        radius: 12,
        backgroundImage: CachedNetworkImageProvider(
          url,
          headers: mediaHttpHeaders(url),
          cacheManager: context.read<BaseCacheManager>(),
        ),
      );
    }
    final String name = entry.authorName.trim();
    return CircleAvatar(
      radius: 12,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: const TextStyle(fontSize: 11),
      ),
    );
  }

  /// The entry's media under its text; tapping it opens the
  /// Gallery viewer (fullscreen post view) on that media.
  Widget _media(BuildContext context, Post media) {
    final double aspect = media.width > 0 && media.height > 0
        ? media.width / media.height
        : 1;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 400, maxWidth: 520),
        child: AspectRatio(
          aspectRatio: max(aspect, 0.5),
          child: PostImageTile(
            post: media,
            onTap: () => Navigator.of(context).push(
              DismissRoute<void>(
                builder: (_) =>
                    preserveClientRoute(context, PostFullscreen(post: media)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
