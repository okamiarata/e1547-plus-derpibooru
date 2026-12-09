import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

Future<void> showPoolPrompt({
  required BuildContext context,
  required Pool pool,
}) => showPrompt<void>(
  context,
  dialogWidth: 800,
  pinnedHeader: true,
  header: (context) => PromptHeader(
    title: Text(
      tagToName(pool.name),
      style: Theme.of(context).textTheme.titleLarge,
      softWrap: true,
    ),
    actions: PoolActions(pool: pool),
  ),
  body: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: pool.description.isNotEmpty
            ? DText(pool.description)
            : const Text(
                'no description',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
      ),
      const Divider(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: PoolInfo(pool: pool),
      ),
    ],
  ),
);

class PoolActions extends StatelessWidget {
  const PoolActions({super.key, required this.pool});

  final Pool pool;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      primary: false,
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ActionButton(
            icon: const Icon(Icons.share),
            label: const Text('share'),
            onTap: () async =>
                Share.text(context, context.read<Client>().withHost(pool.link)),
          ),
          TagListActions(tag: 'pool:${pool.id}'),
          ValueListenableBuilder<int>(
            valueListenable: ContentMarks.instance.version,
            builder: (context, _, _) {
              final String host = context.read<Client>().identity.host;
              final bool sub = ContentMarks.instance.isPoolSubscribed(
                host: host,
                poolKey: 'pool:${pool.id}',
              );
              return ActionButton(
                icon: Icon(
                  sub ? Icons.person_remove_alt_1 : Icons.person_add_alt_1,
                ),
                label: Text(sub ? 'Unsubscribe' : 'Subscribe'),
                onTap: () => ContentMarks.instance.togglePoolSubscription(
                  host: host,
                  poolKey: 'pool:${pool.id}',
                  title: tagToName(pool.name),
                  artist: pool.description.isEmpty ? null : pool.description,
                  count: pool.postCount,
                  url: context.read<Client>().withHost(pool.link),
                ),
              );
            },
          ),
          ContentMarkButtons(
            host: context.read<Client>().identity.host,
            poolKey: 'pool:${pool.id}',
          ),
          ActionButton(
            icon: const Icon(Icons.auto_stories),
            label: const Text('Send to Comics'),
            onTap: () async {
              final Client client = context.read<Client>();
              final String host = client.identity.host;
              // Load the pool posts so each page persists its
              // preview/sample/full, artist, host and id; a
              // title-only page renders as a folder tile.
              List<Post> posts = const [];
              try {
                posts = await client.posts.byIds(ids: pool.postIds);
              } on Object {
                posts = const [];
              }
              final Map<int, Post> byId = {
                for (final Post post in posts) post.id: post,
              };
              final List<CreatorComicPage> pages = [
                for (final int id in pool.postIds)
                  if (byId[id] != null)
                    creatorComicPageFromPost(byId[id]!, host: host)
                  else
                    CreatorComicPage(
                      title: 'Post $id',
                      host: host,
                      sourcePostId: id,
                    ),
              ];
              final bool added = await CreatorComicsStore.add(
                CreatorComic(
                  id: 'pool:$host:${pool.id}',
                  title: tagToName(pool.name),
                  coverUrl:
                      pages.firstOrNull?.previewUrl ??
                      pages.firstOrNull?.sampleUrl,
                  pages: pages,
                  nsfw: posts.any((post) => post.rating != Rating.s),
                  sourceKey: 'pool:$host:${pool.id}',
                ),
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      added ? 'Sent to Comics' : 'Already in Comics',
                    ),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

/// About for synthetic/local pools (Tailspace, FurAffinity,
/// Philomena comic:/series:): share, Follow via [followTag]
/// when the source supports tag follows, otherwise a local
/// Subscribe, plus local NSFW/AI pool marks. Bookmark/Block/
/// Watch wiki only appear through TagListActions where they
/// apply (a real follow tag).
Future<void> showSyntheticPoolAbout({
  required BuildContext context,
  required String title,
  String description = '',
  String? shareUrl,
  String? followTag,
  required String poolKey,
  String? artist,
  String? cover,
  int? count,
  List<Post>? pages,
}) {
  final String host = context.read<Client>().identity.host;
  return showPrompt<void>(
    context,
    dialogWidth: 800,
    pinnedHeader: true,
    header: (context) => PromptHeader(
      title: Text(
        title,
        style: Theme.of(context).textTheme.titleLarge,
        softWrap: true,
      ),
      actions: SingleChildScrollView(
        primary: false,
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (shareUrl != null)
              ActionButton(
                icon: const Icon(Icons.share),
                label: const Text('share'),
                onTap: () async => Share.text(context, shareUrl),
              ),
            if (followTag != null) TagListActions(tag: followTag),
            ValueListenableBuilder<int>(
              valueListenable: ContentMarks.instance.version,
              builder: (context, _, _) {
                final bool sub = ContentMarks.instance.isPoolSubscribed(
                  host: host,
                  poolKey: poolKey,
                );
                return ActionButton(
                  icon: Icon(
                    sub ? Icons.person_remove_alt_1 : Icons.person_add_alt_1,
                  ),
                  label: Text(sub ? 'Unsubscribe' : 'Subscribe'),
                  onTap: () => ContentMarks.instance.togglePoolSubscription(
                    host: host,
                    poolKey: poolKey,
                    title: title,
                    artist: artist,
                    cover: cover,
                    count: count,
                    url: shareUrl,
                  ),
                );
              },
            ),
            ContentMarkButtons(host: host, poolKey: poolKey),
            if (pages != null && pages.isNotEmpty)
              ActionButton(
                icon: const Icon(Icons.auto_stories),
                label: const Text('Send to Comics'),
                onTap: () async {
                  final List<CreatorComicPage> comicPages = [
                    for (final Post post in pages)
                      creatorComicPageFromPost(post, host: host),
                  ];
                  final bool added = await CreatorComicsStore.add(
                    CreatorComic(
                      id: 'pool:$host:$poolKey',
                      title: title,
                      coverUrl:
                          cover ??
                          comicPages.firstOrNull?.previewUrl ??
                          comicPages.firstOrNull?.sampleUrl,
                      pages: comicPages,
                      nsfw: pages.any((post) => post.rating != Rating.s),
                      sourceKey: 'pool:$host:$poolKey',
                    ),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          added ? 'Sent to Comics' : 'Already in Comics',
                        ),
                      ),
                    );
                  }
                },
              ),
          ],
        ),
      ),
    ),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(description.isEmpty ? 'no description' : description),
    ),
  );
}
