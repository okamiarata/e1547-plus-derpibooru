import 'package:e1547/client/client.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:relative_time/relative_time.dart';

/// Forums on a Philomena host, from `GET /api/v1/json/forums`.
///
/// e621 lists topics directly, but Philomena nests topics under
/// forums, so the Topics page on a Philomena host shows the forums
/// first; each forum opens its topics, and each topic its posts.
/// Read-only: posting and replying stay out of scope.
class PhilomenaForumsPage extends StatelessWidget {
  const PhilomenaForumsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.topics.usePhilomenaForums();
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(context.tr('Forums')),
        actions: [ContextDrawerButton()],
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout(
        child: QueryBuilder(
          query: query,
          builder: (context, state) => LoadingPage(
            isLoading: state.isLoading || state.isInitial,
            isError: state.isError,
            isEmpty: state.data == null || state.data!.isEmpty,
            onRetry: query.invalidate,
            onError: Text(context.tr('Failed to load forums')),
            onEmpty: Text(context.tr('No forums')),
            child: (context) => PullToRefresh(
              onRefresh: query.invalidate,
              child: ListView(
                primary: true,
                padding: defaultActionListPadding,
                children: [
                  for (final forum in state.data!)
                    PhilomenaForumTile(
                      forum: forum,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              PhilomenaForumTopicsPage(forum: forum),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PhilomenaForumTile extends StatelessWidget {
  const PhilomenaForumTile({super.key, required this.forum, this.onPressed});

  final PhilomenaForum forum;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        forum.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (forum.description.isNotEmpty)
                        Dimmed(
                          child: Text(
                            forum.description,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
                Dimmed(
                  child: Text(
                    '${forum.topicCount} topics • ${forum.postCount} posts',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(indent: 8, endIndent: 8),
      ],
    );
  }
}

/// Topics of one Philomena forum, from
/// `GET /api/v1/json/forums/:forum/topics`.
class PhilomenaForumTopicsPage extends StatelessWidget {
  const PhilomenaForumTopicsPage({super.key, required this.forum});

  final PhilomenaForum forum;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.topics.usePhilomenaTopics(forum: forum.shortName);
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(forum.name),
        actions: const [ContextDrawerButton()],
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout(
        child: PullToRefresh(
          onRefresh: query.invalidate,
          child: CustomScrollView(
            primary: true,
            slivers: [
              SliverPadding(
                padding: defaultActionListPadding,
                sliver: QueryBuilder(
                  query: query,
                  builder: (context, state) => SliverSkeletonPaging(
                    state: state.paging,
                    fetchNextPage: query.getNextPage,
                    ghost: (_) => PhilomenaForumTopic.ghost(),
                    builder: (context, paging, fetchNextPage) =>
                        PagedSliverList<int, PhilomenaForumTopic>(
                          state: paging,
                          fetchNextPage: fetchNextPage,
                          builderDelegate: defaultPagedChildBuilderDelegate(
                            onRetry: query.getNextPage,
                            itemBuilder: (context, topic, index) =>
                                PhilomenaForumTopicTile(
                                  topic: topic,
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          PhilomenaForumTopicPage(topic: topic),
                                    ),
                                  ),
                                ),
                            onEmpty: Text(context.tr('No topics')),
                            onError: Text(context.tr('Failed to load topics')),
                          ),
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhilomenaForumTopicTile extends StatelessWidget {
  const PhilomenaForumTopicTile({
    super.key,
    required this.topic,
    this.onPressed,
  });

  final PhilomenaForumTopic topic;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        InkWell(
          onTap: onPressed,
          child: IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (topic.sticky)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.push_pin, size: 16),
                              ),
                            if (topic.locked)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.lock, size: 16),
                              ),
                            Expanded(
                              child: Text(
                                topic.title,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        Dimmed(
                          child: Text.rich(
                            TextSpan(
                              style: Theme.of(context).textTheme.bodySmall,
                              children: [
                                TextSpan(text: topic.author),
                                if (topic.lastRepliedAt != null) ...[
                                  const TextSpan(text: ' • '),
                                  TextSpan(
                                    text: topic.lastRepliedAt!.relativeTime(
                                      context,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    left: 8,
                    right: 16,
                    top: 6,
                    bottom: 6,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        topic.postCount.toString(),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Dimmed(
                        child: Text(
                          '${topic.viewCount} views',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(indent: 8, endIndent: 8),
      ],
    );
  }
}

/// Posts of one Philomena forum topic, oldest first, from
/// `GET /api/v1/json/forums/:forum/topics/:topic/posts`.
class PhilomenaForumTopicPage extends StatelessWidget {
  const PhilomenaForumTopicPage({super.key, required this.topic});

  final PhilomenaForumTopic topic;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.topics.usePhilomenaTopicPosts(
      forum: topic.forum,
      topic: topic.slug,
    );
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(topic.title),
        actions: const [ContextDrawerButton()],
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout(
        child: PullToRefresh(
          onRefresh: query.invalidate,
          child: CustomScrollView(
            primary: true,
            slivers: [
              SliverPadding(
                padding: defaultActionListPadding,
                sliver: QueryBuilder(
                  query: query,
                  builder: (context, state) => SliverSkeletonPaging(
                    state: state.paging,
                    fetchNextPage: query.getNextPage,
                    ghost: (_) => PhilomenaForumPost.ghost(),
                    builder: (context, paging, fetchNextPage) =>
                        PagedSliverList<int, PhilomenaForumPost>(
                          state: paging,
                          fetchNextPage: fetchNextPage,
                          builderDelegate: defaultPagedChildBuilderDelegate(
                            onRetry: query.getNextPage,
                            itemBuilder: (context, post, index) =>
                                PhilomenaForumPostTile(post: post),
                            onEmpty: Text(context.tr('No posts')),
                            onError: Text(context.tr('Failed to load posts')),
                          ),
                        ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PhilomenaForumPostTile extends StatelessWidget {
  const PhilomenaForumPostTile({super.key, required this.post});

  final PhilomenaForumPost post;

  void _openUser(BuildContext context) {
    final id = post.authorId;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => id != null
            ? UserLoadingPage(id)
            : UserLoadingPage.name(post.author),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () => _openUser(context),
                borderRadius: BorderRadius.circular(999),
                child: Avatar(post.avatarUrl),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _openUser(context),
                            child: Text(
                              post.author,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        ),
                        Dimmed(
                          child: Text(
                            post.createdAt.relativeTime(context),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    PhilomenaMarkup(body: post.body),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(indent: 8, endIndent: 8),
      ],
    );
  }
}
