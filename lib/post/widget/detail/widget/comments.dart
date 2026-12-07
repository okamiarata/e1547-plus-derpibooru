import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class CommentDisplay extends StatelessWidget {
  const CommentDisplay({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // Twitter replies are threads, not a comments section: the
    // detail page shows no comments button (and no section below).
    // Bluesky replies are a thread too: a THREAD button opens it.
    final client = context.watch<Client>();
    if (isTwitterHost(client.identity.host)) return const SizedBox();
    // anthro.art comments need an account this guest source
    // does not use: no comments button, no section below.
    // db.fursuit.me has no comments at all.
    if (isAnthroArtHost(client.identity.host) ||
        isFursuitDbHost(client.identity.host) ||
        isTailspaceHost(client.identity.host) ||
        isWildDreamHost(client.identity.host)) {
      return const SizedBox();
    }
    if (isBlueskyHost(client.identity.host)) {
      if (post.commentCount <= 0) return const SizedBox();
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => BlueskyThreadPage(post: post),
                    ),
                  ),
                  child: Text('THREAD (${post.commentCount})'),
                ),
              ),
            ],
          ),
          const Divider(),
        ],
      );
    }
    if (post.commentCount <= 0) return const SizedBox();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => PostCommentsPage(postId: post.id),
                  ),
                ),
                style: ButtonStyle(
                  foregroundColor: WidgetStateProperty.all(
                    Theme.of(context).textTheme.bodyMedium!.color,
                  ),
                  overlayColor: WidgetStateProperty.all(
                    Theme.of(context).splashColor,
                  ),
                ),
                child: Text(
                  'COMMENTS'
                  ' (${post.commentCount})',
                ),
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
    final client = context.watch<Client>();
    // Twitter and Bluesky replies are threads, not a comments
    // section.
    if (isTwitterHost(client.identity.host) ||
        isBlueskyHost(client.identity.host) ||
        isPixivHost(client.identity.host) ||
        isRedditHost(client.identity.host) ||
        isAnthroArtHost(client.identity.host) ||
        isFursuitDbHost(client.identity.host) ||
        isTailspaceHost(client.identity.host) ||
        isWildDreamHost(client.identity.host)) {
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
            const SliverToBoxAdapter(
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
                              'Comments',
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

/// A Bluesky post's thread (parents and replies) as a post grid.
class BlueskyThreadPage extends StatefulWidget {
  const BlueskyThreadPage({super.key, required this.post});

  final Post post;

  @override
  State<BlueskyThreadPage> createState() => _BlueskyThreadPageState();
}

class _BlueskyThreadPageState extends State<BlueskyThreadPage> {
  late Future<List<Post>> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<Client>().posts.blueskyThread(id: widget.post.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Thread')),
      body: FutureBuilder<List<Post>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Failed to load the thread.\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final List<Post>? posts = snapshot.data;
          if (posts == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (posts.isEmpty) {
            return const Center(child: Text('No replies'));
          }
          return GridView.builder(
            padding: const EdgeInsets.all(4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
            ),
            itemCount: posts.length,
            itemBuilder: (context, index) => PostTile(post: posts[index]),
          );
        },
      ),
    );
  }
}
