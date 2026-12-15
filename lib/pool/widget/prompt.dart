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
    return HorizontalWheelScrollView(
      primary: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ActionButton(
            icon: const Icon(Icons.share),
            label: const Text('share'),
            onTap: () async =>
                Share.text(context, context.read<Client>().withHost(pool.link)),
          ),
          ActionButton(
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('export'),
            onTap: () async => Share.content(
              context,
              export: true,
              title: pool.name,
              url: context.read<Client>().withHost(pool.link),
            ),
          ),
          TagListActions(tag: 'pool:${pool.id}', showComicsActions: false),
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
          SendToComicsButtons(
            onSend: (scope) async {
              if (!context.mounted) return;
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
              final bool added =
                  await sendToComicsDestination(
                    context,
                    CreatorComic(
                      id: 'pool:$host:${pool.id}',
                      title: tagToName(pool.name),
                      coverUrl:
                          pages.firstOrNull?.previewUrl ??
                          pages.firstOrNull?.sampleUrl,
                      pages: pages,
                      nsfw: posts.any((post) => post.rating != Rating.s),
                      sourceKey: 'pool:$host:${pool.id}',
                      scope: scope,
                    ),
                  ) ??
                  false;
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

/// Sends a whole pool (already-loaded [posts]) to Creator
/// Comics with media/metadata per page.
Future<bool> sendPostsToComics({
  required BuildContext context,
  required String host,
  required String poolKey,
  required String title,
  required List<Post> posts,
  String? cover,
  String scope = 'creator',
}) {
  final List<CreatorComicPage> pages = [
    for (final Post post in posts) creatorComicPageFromPost(post, host: host),
  ];
  return sendToComicsDestination(
    context,
    CreatorComic(
      id: 'pool:$host:$poolKey',
      title: title,
      coverUrl:
          cover ??
          pages.firstOrNull?.previewUrl ??
          pages.firstOrNull?.sampleUrl,
      pages: pages,
      nsfw: posts.any((post) => post.rating != Rating.s),
      sourceKey: 'pool:$host:$poolKey',
      scope: scope,
    ),
  ).then((added) => added ?? false);
}

/// About for synthetic/local pools (Tailspace, FurAffinity, SoFurry folders,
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
      actions: HorizontalWheelScrollView(
        primary: false,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (shareUrl != null) ...[
              ActionButton(
                icon: const Icon(Icons.share),
                label: const Text('share'),
                onTap: () async => Share.text(context, shareUrl),
              ),
              ActionButton(
                icon: const Icon(Icons.file_download_outlined),
                label: const Text('export'),
                onTap: () async => Share.content(
                  context,
                  export: true,
                  title: title,
                  url: shareUrl,
                ),
              ),
            ],
            if (followTag != null)
              TagListActions(tag: followTag, showComicsActions: false),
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
                    coverExt: pages?.firstOrNull?.ext,
                    count: count,
                    url: shareUrl,
                  ),
                );
              },
            ),
            ContentMarkButtons(host: host, poolKey: poolKey),
            SendToComicsButtons(
              onSend: (scope) async {
                try {
                  List<Post> posts = pages ?? const [];
                  if (posts.isEmpty) {
                    final String? tag =
                        followTag ??
                        (poolKey.startsWith('comic:') ||
                                poolKey.startsWith('series:') ||
                                poolKey.startsWith('pool:')
                            ? poolKey
                            : null);
                    if (tag != null) {
                      posts = await fetchPoolTagPosts(
                        context.read<Client>(),
                        tag,
                      );
                    } else if (poolKey.startsWith('tailspace:')) {
                      final int id = int.tryParse(poolKey.substring(10)) ?? 0;
                      posts = await context.read<Client>().posts.byIds(
                        ids: [id],
                      );
                    } else if (poolKey.startsWith('parent:')) {
                      final int id = int.tryParse(poolKey.substring(7)) ?? 0;
                      posts = await context.read<Client>().posts.byIds(
                        ids: [id],
                      );
                    } else if (poolKey.startsWith('sf-folder:') &&
                        shareUrl != null) {
                      final SoFurryFolderPool? folder = parseSoFurryFolderUrl(
                        shareUrl,
                        title: title,
                      );
                      if (folder != null) {
                        posts =
                            (await context
                                    .read<Client>()
                                    .posts
                                    .soFurryFolderPool(folder: folder))
                                .posts;
                      }
                    } else if (poolKey.startsWith('yerf-artist:')) {
                      final YerfArtistPool? pool = yerfArtistPoolFromKey(
                        poolKey,
                        title: title,
                      );
                      if (pool != null) {
                        posts =
                            (await context.read<Client>().posts.yerfArtistPool(
                              pool: pool,
                            )).posts;
                      }
                    } else if (poolKey.startsWith('flist-character:')) {
                      final FListCharacterPool? pool =
                          fListCharacterPoolFromKey(poolKey, title: title);
                      if (pool != null) {
                        posts =
                            (await context
                                    .read<Client>()
                                    .posts
                                    .fListCharacterPool(pool: pool))
                                .posts;
                      }
                    } else if (poolKey.startsWith('fa-folder:') &&
                        shareUrl != null) {
                      final FurAffinityFolder? folder =
                          parseFurAffinityFolderUrl(shareUrl, title: title);
                      if (folder != null) {
                        posts =
                            (await context
                                    .read<Client>()
                                    .posts
                                    .furAffinityFolderPool(folder: folder))
                                .posts;
                      }
                    }
                  }
                  if (posts.isEmpty) throw StateError('no pages loaded');
                  if (!context.mounted) return;
                  final bool added = await sendPostsToComics(
                    context: context,
                    host: host,
                    poolKey: poolKey,
                    title: title,
                    posts: posts,
                    cover: cover,
                    scope: scope,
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
                } on Object catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not send to Comics: $error'),
                      ),
                    );
                  }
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
