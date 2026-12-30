import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/custom_category.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_recommendations.dart';
import 'package:e1547/studio/data/feed_repository.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/manual_published.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/published.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/custom_category.dart';
import 'package:e1547/studio/widget/playlist.dart';
import 'package:e1547/studio/widget/save_to_resources.dart';
import 'package:e1547/studio/widget/section_folders.dart';
import 'package:e1547/studio/widget/task5.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PostDetailFab extends StatelessWidget {
  const PostDetailFab({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §616: no like possible = no empty circle.
    if (!canShowFavoriteButton(context)) return const SizedBox.shrink();
    return FloatingActionButton(
      heroTag: null,
      clipBehavior: Clip.antiAlias,
      backgroundColor: Theme.of(context).cardColor,
      foregroundColor: Theme.of(context).iconTheme.color,
      onPressed: () {},
      // §1168: heart centers itself; the old left-2
      // compensation for the count padding is gone.
      child: FavoriteButton(post: post),
    );
  }
}

/// The post detail's floating actions: the quick-save "+" directly
/// above the heart, so a post can be filed without copying its
/// link by hand. The "+" is local-only, so it shows for guests
/// too; the heart keeps the login gate it always had.
class PostDetailActions extends StatelessWidget {
  const PostDetailActions({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §409 Creator local/direct element: no quick-save,
    // bookmark or favourite pretending it is a source post.
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    if (creator != null &&
        (creator.synthetic ||
            !creator.publishedLink ||
            !creator.clientMatches)) {
      return const SizedBox.shrink();
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        PostDetailQuickSave(post: post),
        const SizedBox(height: 12),
        FloatingActionButton.small(
          heroTag: null,
          clipBehavior: Clip.antiAlias,
          backgroundColor: Theme.of(context).cardColor,
          foregroundColor: Theme.of(context).iconTheme.color,
          tooltip: context.tr('Bookmark locally'),
          onPressed: () {},
          child: LocalBookmarkButton(post: post),
        ),
        // §720: MangaDex has no likes — the heart FAB is
        // the Library Status button (guest too, §714
        // local); the Bookmark FAB above stays.
        if (postIsToonkotsuManga(context, post)) ...[
          // §720: ToonKotsu Liked heart + Status FABs;
          // the Bookmark FAB above stays.
          const SizedBox(height: 12),
          FloatingActionButton.small(
            heroTag: null,
            clipBehavior: Clip.antiAlias,
            backgroundColor: Theme.of(context).cardColor,
            foregroundColor: Theme.of(context).iconTheme.color,
            tooltip: context.tr('Reading status'),
            onPressed: () => showMangaLibraryStatusPicker(context, post),
            child: const Icon(Icons.menu_book),
          ),
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: null,
            clipBehavior: Clip.antiAlias,
            backgroundColor: Theme.of(context).cardColor,
            foregroundColor: Theme.of(context).iconTheme.color,
            onPressed: () {},
            child: ToonkotsuLikeButton(post: post),
          ),
        ] else if (postIsMangaDexManga(context, post)) ...[
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: null,
            clipBehavior: Clip.antiAlias,
            backgroundColor: Theme.of(context).cardColor,
            foregroundColor: Theme.of(context).iconTheme.color,
            tooltip: context.tr('Reading status'),
            onPressed: () => showMangaLibraryStatusPicker(context, post),
            child: const Icon(Icons.menu_book),
          ),
        ]
        // F-List's heart is the character bookmark; its identity
        // may carry only the website session, no username.
        // §879: an origin-synced Streaming like shows
        // inside the video without a Gallery login.
        else if ((MultimediaDetailScope.onToggleOriginLikeOf(context) != null ||
                context.read<Client>().hasLogin ||
                hasFListSession(context.read<Client>().identity.headers) ||
                (isNewgroundsHost(context.read<Client>().identity.host) &&
                    newgroundsHasSessionCookie(
                      context.read<Client>().identity.headers,
                    )) ||
                // §1204: Picarto heart with web session.
                (isPicartoHost(context.read<Client>().identity.host) &&
                    hasPicartoSession(
                      context.read<Client>().identity.headers,
                    ))) &&
            canShowFavoriteButton(context)) ...[
          const SizedBox(height: 12),
          PostDetailFab(post: post),
        ],
      ],
    );
  }
}

/// The "+" quick-save button: a small FAB that opens a menu of
/// local filing actions (a popup menu, not a speed-dial stack:
/// seven actions would cover the post, and the menu dismisses on
/// an outside tap for free). Tapping an action runs it and closes
/// the menu.
class PostDetailQuickSave extends StatelessWidget {
  const PostDetailQuickSave({
    super.key,
    required this.post,
    this.strip = false,
  });

  final Post post;

  /// §649: plain icon form for the Gallery tile strip
  /// (same menu, no bubble over the translucent strip).
  final bool strip;

  @override
  Widget build(BuildContext context) => strip
      ? IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          icon: const Icon(Icons.add, color: Colors.white, size: 20),
          tooltip: context.tr('Save post'),
          onPressed: () => _showMenu(context),
        )
      : FloatingActionButton.small(
          heroTag: null,
          clipBehavior: Clip.antiAlias,
          backgroundColor: Theme.of(context).cardColor,
          foregroundColor: Theme.of(context).iconTheme.color,
          tooltip: context.tr('Save post'),
          onPressed: () => _showMenu(context),
          child: const Icon(Icons.add),
        );

  Future<void> _showMenu(BuildContext context) async {
    // Anchor the menu on the button: with no room below it,
    // showMenu places the menu above the button.
    final RenderBox button = context.findRenderObject()! as RenderBox;
    final RenderBox overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final Future<void> Function()? action =
        await showMenu<Future<void> Function()>(
          context: context,
          position: position,
          items: _menuItems(context),
        );
    await action?.call();
  }

  List<PopupMenuEntry<Future<void> Function()>> _menuItems(
    BuildContext context,
  ) {
    final String host = Uri.parse(context.read<Client>().identity.host).host;
    final String url = postPageUrl(post: post, host: host);
    final String title = manualTitleFromDescription(
      post.description,
      host: host,
      postId: post.id,
    );
    final StudioRepository repository = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    return [
      _menuItem(
        value: () => _saveToReferences(
          context,
          repository: repository,
          url: url,
          title: title,
        ),
        title: context.tr('Save to References'),
        icon: Icons.bookmark_add_outlined,
      ),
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
        _menuItem(
          value: () => _saveAsKind(
            context,
            repository: repository,
            url: url,
            host: host,
            title: title,
            kind: kind,
          ),
          title: 'Save as ${kind.label}',
          icon: _kindIcon(kind),
          iconWidget: kind.custom == null
              ? null
              : CustomCategoryIcon(category: kind.custom!, size: 24),
        ),
      _menuItem(
        value: () async {
          final CustomCategoryDefinition? created = await createCustomCategory(
            context,
            creator: true,
            existingLabels: [
              ...PublishedWorkKind.values.map((kind) => kind.label),
              ...storedCustomCategories(
                context,
                creator: true,
              ).map((category) => category.label),
            ],
          );
          if (created == null || !context.mounted) return;
          await _saveAsKind(
            context,
            repository: repository,
            url: url,
            host: host,
            title: title,
            kind: PublishedWorkKind.custom(created),
          );
        },
        title: context.tr('Create new Creator category…'),
        icon: Icons.add,
      ),
      for (final (String scope, String section) in const [
        ('creator', 'Creator'),
        ('fiction', 'Fiction'),
      ])
        _menuItem(
          value: () => _saveToComics(
            context,
            host: host,
            url: url,
            title: title,
            scope: scope,
          ),
          title: context.tr('Save to Comics'),
          subtitle: section,
          icon: Icons.auto_stories,
        ),
      const PopupMenuDivider(),
      // §478: itch.io projects catalogue into Resources,
      // choosing kind + category.
      if (isItchHost(host))
        _menuItem(
          value: () async {
            final int? saved = await showSaveItchToResources(
              context,
              items: [(post: post, title: title, url: url)],
            );
            if (saved != null && context.mounted) {
              _snack(context, 'Saved to Resources');
            }
          },
          title: context.tr('Save to Resources'),
          icon: Icons.inventory_2_outlined,
        ),
      if (isItchHost(host))
        _menuItem(
          value: () async {
            final String? feedUrl = itchProjectFeedUrl(url);
            if (feedUrl == null) return;
            final FeedRepository feeds = FeedRepository(
              database: context.read<AppStorage>().sqlite,
            );
            if (await feeds.hasUrl(feedUrl)) {
              if (context.mounted) {
                _snack(context, 'Devlog already in Feeds');
              }
              return;
            }
            await feeds.insert(
              FeedSubscription(
                url: feedUrl,
                title: '$title devlog',
                category: FeedCategory.games,
                nsfw: post.rating != Rating.s,
              ),
            );
            if (context.mounted) _snack(context, 'Devlog added to Feeds');
          },
          title: context.tr('Follow devlog in Feeds'),
          icon: Icons.rss_feed,
        ),
      _menuItem(
        value: () => showAddToWishlistServices(
          context,
          name: title,
          provider: host,
          link: url,
          imageUrl: post.sample ?? post.preview ?? post.file ?? '',
          nsfw: post.rating.name == 'e',
          sourceHost: host,
          sourcePostId: post.id,
        ),
        title: context.tr('Add to Wishlist/Services'),
        icon: Icons.favorite_border,
      ),
      // §1203 HAR: Newgrounds account playlist
      // (create with work / add to existing), beside
      // the local Playlist below, never replacing it.
      if (isNewgroundsHost(context.read<Client>().identity.host))
        _menuItem(
          value: () => _newgroundsPlaylist(context),
          title: context.tr('Add to Newgrounds playlist'),
          icon: Icons.playlist_add,
        ),
      // §1204 HAR: Picarto repost/share toggle on the
      // account, beside the local saves, never a local
      // repost. Session-only: guest sees no dead item.
      if (isPicartoHost(context.read<Client>().identity.host) &&
          hasPicartoSession(context.read<Client>().identity.headers))
        _menuItem(
          value: () async {
            try {
              final bool active = await context
                  .read<Client>()
                  .posts
                  .picartoToggleRepost(post);
              if (context.mounted) {
                _snack(
                  context,
                  active ? 'Reposted on Picarto' : 'Repost removed on Picarto',
                );
              }
            } on Object catch (e) {
              if (context.mounted) _snack(context, '$e');
            }
          },
          title: context.tr('Repost on Picarto'),
          icon: Icons.repeat,
        ),
      if (post.type == PostType.audio || post.type == PostType.video)
        _menuItem(
          value: () async {
            final bool added = await showAddToPlaylist(
              context,
              item: PlaylistItem(
                title: title,
                mediaKind: post.type == PostType.video
                    ? PlaylistMediaKind.video
                    : PlaylistMediaKind.audio,
                sourceKind: PlaylistSourceKind.gallery,
                artist:
                    (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
                sourceHost: host,
                sourcePostId: post.id,
                url: url,
                filePath: post.file ?? '',
                thumbnailUrl: post.preview ?? post.sample ?? '',
                nsfw: post.rating != Rating.s,
              ),
            );
            if (added && context.mounted) {
              _snack(context, 'Added to Playlist');
            }
          },
          title: context.tr('Add to Playlist'),
          icon: Icons.queue_music,
        ),
      // §289 Komga: read progress is the real write (no
      // like exists to fake).
      if (isKomgaIdentity(context.read<Client>().identity.headers) &&
          komgaRefForId(post.id) != null) ...[
        _menuItem(
          value: () => _komgaMarkRead(context, completed: true),
          title: context.tr('Mark read on Komga'),
          icon: Icons.done_all,
        ),
        _menuItem(
          value: () => _komgaMarkRead(context, completed: false),
          title: context.tr('Mark unread on Komga'),
          icon: Icons.remove_done,
        ),
      ],
      _menuItem(
        value: () => _copyUrl(context, url),
        title: context.tr('Copy link'),
        icon: Icons.link,
      ),
    ];
  }

  Future<void> _newgroundsPlaylist(BuildContext context) async {
    final Client client = context.read<Client>();
    final TextEditingController controller = TextEditingController();
    List<NewgroundsPlaylistOption> options = const [];
    String? error;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) {
          Future<void> run(Future<void> Function() action) async {
            setState(() {
              busy = true;
              error = null;
            });
            try {
              await action();
            } on Object catch (e) {
              if (dialogContext.mounted) {
                setState(() => error = '$e');
              }
            } finally {
              if (dialogContext.mounted) setState(() => busy = false);
            }
          }

          return AlertDialog(
            title: Text(dialogContext.tr('Add to Newgrounds playlist')),
            content: SizedBox(
              width: 360,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 35,
                    decoration: InputDecoration(
                      labelText: dialogContext.tr('Playlist name'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!),
                    ),
                  for (final NewgroundsPlaylistOption option in options)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.queue_music),
                      title: Text(option.title),
                      onTap: busy
                          ? null
                          : () => run(() async {
                              await client.posts.newgroundsAddToPlaylist(
                                post,
                                playlistId: option.id,
                              );
                              if (dialogContext.mounted) {
                                Navigator.of(dialogContext).pop();
                              }
                              if (context.mounted) {
                                _snack(context, 'Added to playlist');
                              }
                            }),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: Text(dialogContext.tr('Cancel')),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final List<NewgroundsPlaylistOption> found =
                            await client.posts.newgroundsPlaylistSuggest(
                              post,
                              controller.text.trim(),
                            );
                        if (dialogContext.mounted) {
                          setState(() => options = found);
                        }
                      }),
                child: Text(dialogContext.tr('Search existing')),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await client.posts.newgroundsAddToPlaylist(
                          post,
                          newTitle: controller.text,
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                        if (context.mounted) {
                          _snack(context, 'Added to playlist');
                        }
                      }),
                child: Text(dialogContext.tr('Create new')),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
  }

  /// One quick-save menu row: icon + label that wraps instead of
  /// overflowing when the label is wide (long labels, large system
  /// fonts — the shared `PopupMenuTile` row overflows in that
  /// case, and the test font is wider than the production one).
  PopupMenuItem<Future<void> Function()> _menuItem({
    required Future<void> Function() value,
    required IconData icon,
    Widget? iconWidget,
    required String title,
    String? subtitle,
  }) => PopupMenuItem<Future<void> Function()>(
    value: value,
    child: Builder(
      builder: (context) => Row(
        children: [
          iconWidget ?? Icon(icon),
          const SizedBox(width: 16),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(
                        context,
                      ).colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  /// The same badge icons as the published-works pages (see
  /// `publishedWorkKindIcon`).
  static IconData _kindIcon(PublishedWorkKind kind) => switch (kind) {
    PublishedWorkKind.commission => Icons.handshake,
    PublishedWorkKind.artwork => Icons.palette,
    PublishedWorkKind.artTrade => Icons.swap_horiz,
    PublishedWorkKind.fanArt => Icons.favorite,
    PublishedWorkKind.ych => Icons.auto_awesome,
    PublishedWorkKind.musicVideo => Icons.library_music,
    PublishedWorkKind.writing => Icons.menu_book,
    PublishedWorkKind.crafting => Icons.handyman,
    PublishedWorkKind.photography => Icons.photo_camera,
    PublishedWorkKind.mixedMediaOthers => Icons.category,
    _ => customCategoryIconData(kind.custom?.iconName),
  };

  Future<void> _komgaMarkRead(
    BuildContext context, {
    required bool completed,
  }) async {
    final Client client = context.read<Client>();
    final KomgaRef? ref = komgaRefForId(post.id);
    if (ref == null) return;
    try {
      await komgaMarkReadProgress(
        client.dio,
        base:
            normalizeKomgaServerUrl(client.identity.host) ??
            client.identity.host,
        apiKey: komgaApiKey(client.identity.headers),
        bookId: ref.bookId ?? ref.id,
        completed: completed,
      );
      if (context.mounted) {
        _snack(
          context,
          completed ? 'Marked read on Komga' : 'Marked unread on Komga',
        );
      }
    } on KomgaException catch (e) {
      if (context.mounted) _snack(context, e.message);
    }
  }

  Future<void> _saveToReferences(
    BuildContext context, {
    required StudioRepository repository,
    required String url,
    required String title,
  }) async {
    final List<StudioReference> references = await repository.allReferences();
    if (!context.mounted) return;
    final StudioReference? existing = references
        .where((reference) => reference.path == url)
        .firstOrNull;
    if (existing != null) {
      if (existing.id != null) {
        await chooseImportFolder(
          context,
          section: 'references',
          label: context.tr('References'),
          itemId: '${existing.id}',
          moveExisting: true,
        );
      }
      if (context.mounted) _snack(context, 'Already in References');
      return;
    }
    final int referenceId = await repository.insertReference(
      StudioReference(
        title: title,
        path: url,
        // Unlinked, like a reference added from the library
        // itself (see `initialReferenceCategory`).
        categoryType: StudioReferenceCategory.custom,
      ),
    );
    if (!context.mounted) return;
    await chooseImportFolder(
      context,
      section: 'references',
      label: context.tr('References'),
      itemId: '$referenceId',
    );
    if (context.mounted) _snack(context, 'Saved to References');
  }

  Future<void> _saveAsKind(
    BuildContext context, {
    required StudioRepository repository,
    required String url,
    required String host,
    required String title,
    required PublishedWorkKind kind,
  }) async {
    final List<ManualPublishedWork> saved = await repository.allManualPublished(
      kind: kind,
    );
    if (!context.mounted) return;
    final ManualPublishedWork? existing = saved
        .where(
          (entry) =>
              entry.postId == post.id &&
              publishedPostFolderItemId(entry.host, entry.postId!) ==
                  publishedPostFolderItemId(host, post.id),
        )
        .firstOrNull;
    if (existing != null) {
      if (existing.id != null) {
        await chooseImportFolder(
          context,
          section: publishedFolderSection(kind),
          label: kind.label,
          itemId: '${existing.id}',
          moveExisting: true,
        );
      }
      if (context.mounted) _snack(context, 'Already saved as ${kind.label}');
      return;
    }
    // Already in the section through its mark (§140): the
    // existing marked post itself goes into the folder, never
    // re-imported as a manual duplicate.
    final PublishedWorkMark? mark = await repository.getMark(host, post.id);
    if (!context.mounted) return;
    if (mark != null && mark.kind == kind) {
      await chooseImportFolder(
        context,
        section: publishedFolderSection(kind),
        label: kind.label,
        itemId: publishedPostFolderItemId(host, post.id),
        moveExisting: true,
      );
      if (context.mounted) _snack(context, 'Already saved as ${kind.label}');
      return;
    }
    final int entryId = await repository.insertManualPublished(
      ManualPublishedWork(
        host: host,
        postId: post.id,
        kind: kind,
        nsfw: post.rating != Rating.s,
        title: title,
        url: url,
        thumbnailUrl: post.preview ?? post.sample,
      ),
    );
    if (!context.mounted) return;
    await chooseImportFolder(
      context,
      section: publishedFolderSection(kind),
      label: kind.label,
      itemId: '$entryId',
    );
    if (context.mounted) _snack(context, 'Saved as ${kind.label}');
  }

  Future<void> _saveToComics(
    BuildContext context, {
    required String host,
    required String url,
    required String title,
    required String scope,
  }) async {
    final bool added =
        await sendToComicsDestination(
          context,
          CreatorComic(
            id: '$host:${post.id}',
            title: title,
            coverUrl: post.preview ?? post.sample,
            pages: [
              creatorComicPageFromPost(post, host: host, title: title),
              for (final int child in post.relationships.children)
                CreatorComicPage(title: 'Page $child', postUrl: url),
            ],
            nsfw: post.rating != Rating.s,
            sourceKey: 'post:$host:${post.id}',
            scope: scope,
          ),
        ) ??
        false;
    if (context.mounted) {
      _snack(context, added ? 'Saved to Comics' : 'Already in Comics');
    }
  }

  Future<void> _copyUrl(BuildContext context, String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    _snack(context, 'Link copied');
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(duration: const Duration(seconds: 1), content: Text(message)),
    );
  }
}
