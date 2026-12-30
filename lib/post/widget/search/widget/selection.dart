import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/pool/data/local_pools.dart';
import 'package:e1547/pool/widget/local_pools.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/custom_category.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/custom_category.dart';
import 'package:e1547/studio/widget/save_to_resources.dart';
import 'package:e1547/studio/widget/section_folders.dart';
import 'package:e1547/studio/widget/task5.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
        // §425: the + quick-save options from the post
        // detail, for the whole selection — they were
        // missing from the selection app bar.
        PostSelectionQuickSave(data: data),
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
              // §1168: no count, no 3px count padding shift.
              likeCountPadding: EdgeInsets.zero,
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

/// §425: "+" in the Gallery selection app bar — the same
/// filing options as the post detail's quick-save, applied
/// to every selected post.
class PostSelectionQuickSave extends StatelessWidget {
  const PostSelectionQuickSave({super.key, required this.data});

  final SelectionLayoutData<Post> data;

  @override
  Widget build(BuildContext context) {
    final String host = Uri.parse(context.read<Client>().identity.host).host;
    final List<Post> posts = data.selections.toList();
    String url(Post post) => postPageUrl(post: post, host: host);
    String title(Post post) => manualTitleFromDescription(
      post.description,
      host: host,
      postId: post.id,
    );
    StudioRepository repository() =>
        StudioRepository(database: context.read<AppStorage>().sqlite);

    Future<void> done(String message) async {
      data.onChanged({});
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(message),
          ),
        );
      }
    }

    PopupMenuItem<Future<void> Function()> item(
      String label,
      IconData icon,
      Future<void> Function() action,
    ) => PopupMenuItem<Future<void> Function()>(
      value: action,
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 16),
          Flexible(child: Text(label)),
        ],
      ),
    );

    return PopupMenuButton<Future<void> Function()>(
      icon: const Icon(Icons.add),
      tooltip: context.tr('Save selected'),
      onSelected: (action) => action(),
      itemBuilder: (context) => [
        item('Save to References', Icons.bookmark_add_outlined, () async {
          final StudioRepository repo = repository();
          final Set<String> existing = {
            for (final StudioReference r in await repo.allReferences()) r.path,
          };
          int added = 0;
          for (final Post post in posts) {
            if (existing.contains(url(post))) continue;
            await repo.insertReference(
              StudioReference(
                title: title(post),
                path: url(post),
                categoryType: StudioReferenceCategory.custom,
              ),
            );
            added++;
          }
          await done(
            added == 0 ? 'Already in References' : 'Saved $added to References',
          );
        }),
        // §425: multiple selection -> a local pool, listed
        // in Pools · My Pools. The created message carries
        // a View action that opens the pool.
        if (posts.length >= 2)
          item('Create local pool', Icons.collections, () async {
            final LocalPool? pool = await createLocalPoolFromSelection(
              context,
              host: host,
              posts: posts,
              initialTitle: title(posts.first),
            );
            if (pool != null) data.onChanged({});
          }),
        const PopupMenuDivider(),
        for (final PublishedWorkKind kind in <PublishedWorkKind>[
          PublishedWorkKind.ych,
          PublishedWorkKind.artTrade,
          PublishedWorkKind.commission,
          PublishedWorkKind.artwork,
          PublishedWorkKind.fanArt,
          PublishedWorkKind.musicVideo,
          PublishedWorkKind.writing,
          PublishedWorkKind.crafting,
          PublishedWorkKind.photography,
          PublishedWorkKind.mixedMediaOthers,
          for (final CustomCategoryDefinition definition
              in storedCustomCategories(context, creator: true))
            PublishedWorkKind.custom(definition),
        ])
          item('Save as ${kind.label}', Icons.palette, () async {
            final StudioRepository repo = repository();
            final List<ManualPublishedWork> saved = await repo
                .allManualPublished(kind: kind);
            int added = 0;
            for (final Post post in posts) {
              final bool exists = saved.any(
                (entry) =>
                    entry.postId == post.id &&
                    publishedPostFolderItemId(entry.host, entry.postId!) ==
                        publishedPostFolderItemId(host, post.id),
              );
              if (exists) continue;
              final PublishedWorkMark? mark = await repo.getMark(host, post.id);
              if (mark != null && mark.kind == kind) continue;
              await repo.insertManualPublished(
                ManualPublishedWork(
                  host: host,
                  postId: post.id,
                  kind: kind,
                  nsfw: post.rating != Rating.s,
                  title: title(post),
                  url: url(post),
                  thumbnailUrl: post.preview ?? post.sample,
                ),
              );
              added++;
            }
            await done(
              added == 0
                  ? 'Already saved as ${kind.label}'
                  : 'Saved $added as ${kind.label}',
            );
          }),
        for (final (String scope, String section) in const [
          ('creator', 'Creator'),
          ('fiction', 'Fiction'),
        ])
          item('Save to Comics · $section', Icons.auto_stories, () async {
            final bool added =
                await sendToComicsDestination(
                  context,
                  CreatorComic(
                    id: 'selection:$host:${posts.map((p) => p.id).join('-')}',
                    title: title(posts.first),
                    coverUrl: posts.first.preview ?? posts.first.sample,
                    pages: [
                      for (final Post post in posts)
                        creatorComicPageFromPost(
                          post,
                          host: host,
                          title: title(post),
                        ),
                    ],
                    nsfw: posts.any((post) => post.rating != Rating.s),
                    sourceKey:
                        'selection:$host:${posts.map((p) => p.id).join('-')}',
                    scope: scope,
                  ),
                ) ??
                false;
            await done(added ? 'Saved to Comics' : 'Already in Comics');
          }),
        // §478: itch.io selection catalogues into
        // Resources, choosing kind + category once.
        if (isItchHost(host))
          item('Save to Resources', Icons.inventory_2_outlined, () async {
            final int? saved = await showSaveItchToResources(
              context,
              items: [
                for (final Post post in posts)
                  (post: post, title: title(post), url: url(post)),
              ],
            );
            if (saved != null) await done('Saved $saved to Resources');
          }),
        if (posts.length == 1)
          item('Add to Wishlist/Services', Icons.favorite_border, () async {
            final Post post = posts.single;
            await showAddToWishlistServices(
              context,
              name: title(post),
              provider: host,
              link: url(post),
              imageUrl: post.sample ?? post.preview ?? post.file ?? '',
              nsfw: post.rating.name == 'e',
              sourceHost: host,
              sourcePostId: post.id,
            );
            data.onChanged({});
          }),
        if (posts.any(
          (post) => post.type == PostType.audio || post.type == PostType.video,
        ))
          item('Add to Playlist', Icons.queue_music, () async {
            final PlaylistRepository repo = PlaylistRepository(
              database: context.read<AppStorage>().sqlite,
            );
            int added = 0;
            for (final Post post in posts) {
              if (post.type != PostType.audio && post.type != PostType.video) {
                continue;
              }
              await repo.addItem(
                PlaylistItem(
                  title: title(post),
                  mediaKind: post.type == PostType.video
                      ? PlaylistMediaKind.video
                      : PlaylistMediaKind.audio,
                  sourceKind: PlaylistSourceKind.gallery,
                  artist:
                      (post.tags['artist'] ?? const <String>[]).firstOrNull ??
                      '',
                  sourceHost: host,
                  sourcePostId: post.id,
                  url: url(post),
                  filePath: post.file ?? '',
                  thumbnailUrl: post.preview ?? post.sample ?? '',
                  nsfw: post.rating != Rating.s,
                ),
              );
              added++;
            }
            await done('Added $added to Playlist');
          }),
        item(
          posts.length == 1 ? 'Copy link' : 'Copy links',
          Icons.link,
          () async {
            await Clipboard.setData(
              ClipboardData(text: posts.map(url).join('\n')),
            );
            await done(posts.length == 1 ? 'Link copied' : 'Links copied');
          },
        ),
      ],
    );
  }
}
