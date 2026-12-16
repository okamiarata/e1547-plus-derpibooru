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
            : Text(
                context.tr('no description'),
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

/// §568: a pool page's export image — sample/preview tier,
/// else the file itself when it is an image (extensionless
/// CDN files included, §564). Never the post page URL.
String? poolExportPageImage(Post page) {
  final String? tier = page.sample ?? page.preview;
  if (tier != null && tier.trim().isNotEmpty) return tier;
  final String? file = page.file;
  if (file == null || file.trim().isEmpty) return null;
  const Set<String> nonImage = {
    'mp4',
    'webm',
    'mov',
    'mkv',
    'avi',
    'm3u8',
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
    'txt',
    'html',
    'htm',
    'pdf',
    'swf',
    'zip',
    'epub',
  };
  return nonImage.contains(page.ext.toLowerCase()) ? null : file;
}

/// §568: pool export body — every page as its embedded
/// image in reading order with a linked caption, never a
/// bare post URL standing in for the image (phone
/// 2026-12-16). Pure, for tests.
String poolExportBody(
  List<Post> pages, {
  String description = '',
  required String Function(Post page) postUrlFor,
}) => [
  if (description.trim().isNotEmpty) description.trim(),
  if (pages.isNotEmpty) '## Pages (${pages.length})',
  for (int i = 0; i < pages.length; i++) ...[
    if (poolExportPageImage(pages[i]) case final String image)
      '![Page ${i + 1}]($image)',
    '${i + 1}. [Post #${pages[i].id}](${postUrlFor(pages[i])})'
        '${pages[i].description.trim().isEmpty ? '' : ' — ${pages[i].description.trim()}'}',
  ],
].join('\n\n');

/// §495: a pool exports whole, not as a bare .txt of its
/// name: every page in order with its image and link, plus
/// description and the original pool link, in the
/// link/Markdown/PDF/EPUB chooser.
Future<void> shareOrExportPool(
  BuildContext context, {
  required String title,
  String? subtitle,
  String description = '',
  String? url,
  String? cover,
  required Future<List<Post>> Function() loadPages,
  bool export = false,
}) async {
  List<Post> pages = const [];
  try {
    pages = await loadPages();
  } on Object {
    pages = const [];
  }
  if (!context.mounted) return;
  final Client client = context.read<Client>();
  await Share.chooseDocument(
    context,
    export: export,
    title: title,
    subtitle: subtitle,
    body: poolExportBody(
      pages,
      description: description,
      postUrlFor: (page) => client.withHost('/posts/${page.id}'),
    ),
    // §495: the cover first (the first page's image when
    // the caller passed none), then every page image,
    // deduplicated; a video/audio file never poses as an
    // image when it has no preview/sample.
    // §568: cover only — every page image is inline in the
    // body in reading order, not a gallery after URL lines.
    imageUrls: [
      ?cover ?? (pages.isEmpty ? null : poolExportPageImage(pages.first)),
    ],
    url: url,
  );
}

class PoolActions extends StatelessWidget {
  const PoolActions({super.key, required this.pool});

  final Pool pool;

  /// §505: a list tile may carry only its cover id (itch
  /// collections); share/export/comics refresh the full
  /// pool first so they never ship a single page.
  Future<List<int>> _fullPostIds(BuildContext context) async {
    if (pool.postIds.length >= pool.postCount) return pool.postIds;
    try {
      final Pool full = await context.read<Client>().pools.get(id: pool.id);
      if (full.postIds.isNotEmpty) return full.postIds;
    } on Object {
      // Fall through to what the tile already knows.
    }
    return pool.postIds;
  }

  @override
  Widget build(BuildContext context) {
    return HorizontalWheelScrollView(
      primary: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ActionButton(
            icon: const Icon(Icons.share),
            label: Text(context.tr('share')),
            onTap: () => shareOrExportPool(
              context,
              title: tagToName(pool.name),
              description: pool.description,
              url: context.read<Client>().withHost(pool.link),
              // §495: pages in pool order, not API order.
              loadPages: () async {
                final List<int> ids = await _fullPostIds(context);
                final List<Post> posts = await context
                    .read<Client>()
                    .posts
                    .byIds(ids: ids);
                final Map<int, Post> byId = {
                  for (final Post post in posts) post.id: post,
                };
                return [
                  for (final int id in ids)
                    if (byId[id] != null) byId[id]!,
                ];
              },
            ),
          ),
          ActionButton(
            icon: const Icon(Icons.file_download_outlined),
            label: Text(context.tr('export')),
            onTap: () => shareOrExportPool(
              context,
              export: true,
              title: tagToName(pool.name),
              description: pool.description,
              url: context.read<Client>().withHost(pool.link),
              // §495: pages in pool order, not API order.
              loadPages: () async {
                final List<int> ids = await _fullPostIds(context);
                final List<Post> posts = await context
                    .read<Client>()
                    .posts
                    .byIds(ids: ids);
                final Map<int, Post> byId = {
                  for (final Post post in posts) post.id: post,
                };
                return [
                  for (final int id in ids)
                    if (byId[id] != null) byId[id]!,
                ];
              },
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
              final List<int> ids = await _fullPostIds(context);
              List<Post> posts = const [];
              try {
                posts = await creatorComicPostsByIds(client, ids);
              } on Object {
                posts = const [];
              }
              final Map<int, Post> byId = {
                for (final Post post in posts) post.id: post,
              };
              final List<CreatorComicPage> pages = [
                for (final int id in ids)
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
            // §495: share/export even without a public URL.
            ...[
              ActionButton(
                icon: const Icon(Icons.share),
                label: Text(context.tr('share')),
                onTap: () => shareOrExportPool(
                  context,
                  title: title,
                  subtitle: artist,
                  description: description,
                  cover: cover,
                  url: shareUrl,
                  loadPages: () async =>
                      pages ??
                      (followTag != null
                          ? fetchPoolTagPosts(context.read<Client>(), followTag)
                          : const <Post>[]),
                ),
              ),
              ActionButton(
                icon: const Icon(Icons.file_download_outlined),
                label: Text(context.tr('export')),
                onTap: () => shareOrExportPool(
                  context,
                  export: true,
                  title: title,
                  subtitle: artist,
                  description: description,
                  cover: cover,
                  url: shareUrl,
                  loadPages: () async =>
                      pages ??
                      (followTag != null
                          ? fetchPoolTagPosts(context.read<Client>(), followTag)
                          : const <Post>[]),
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
