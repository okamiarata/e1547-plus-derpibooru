import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class PostsPage extends StatelessWidget {
  const PostsPage({
    super.key,
    this.params,
    this.drawerActions = const [],
    this.header,
  });

  final PostParams? params;
  final List<Widget> drawerActions;

  /// Optional control row rendered inside the scaffold, below
  /// the app bar and above the content-type chips. Page-level
  /// controls must go here, never in a Column wrapping the
  /// whole page: outside the scaffold they lose the app text
  /// theme and overlap the status/app bar area.
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return RouterDrawerEntry<PostsPage>(
      child: FilterControllerProvider(
        create: (_) => PostFilter(client),
        keys: (_) => [client],
        child: ChangeNotifierProvider(
          // §653: source/account switch recreates params +
          // chip together for that identity/section.
          key: ValueKey('posts-params-${client.identity.id}'),
          create: (_) => PostParamsController(initial: params),
          child: ChangeNotifierProvider(
            key: ValueKey('posts-type-${client.identity.id}'),
            create: (_) => GalleryContentTypeController(
              galleryContentTypeFromTags(params?.tags),
            ),
            child: ChangeNotifierProvider(
              create: (_) => (params?.isPoolReaderSearch ?? false)
                  ? PostDisplayController(PostDisplayType.comic, true)
                  : PostDisplayController(),
              child: PostPageHistoryConnector(
                child: FollowSeenConnector(
                  child: PostPageQueryBuilder(
                    builder: (context, state, query) => SelectionLayout<Post>(
                      items: state.data?.pages.expand((p) => p).toList(),
                      keyOf: (post) => post.id,
                      child: AdaptiveScaffold(
                        appBar: const PostSelectionAppBar(
                          child: PostPageAppBar(),
                        ),
                        floatingActionButton: const PostsPageFab(),
                        drawer: routerDrawerFor(context),
                        endDrawer: ContextDrawer(
                          title: Text(context.tr('Posts')),
                          children: [
                            ...drawerActions,
                            if (drawerActions.isNotEmpty) const Divider(),
                            if (context
                                    .watch<PostParamsController>()
                                    .value
                                    .poolId !=
                                null) ...[
                              const PoolOrderSwitch(),
                            ],
                            const DrawerDenySwitch(),
                            DrawerTagCounter(
                              posts: state.data?.pages
                                  .expand((p) => p)
                                  .toList(),
                              error: state.error,
                            ),
                          ],
                        ),
                        body: ChangeNotifierProvider(
                          key: ValueKey('posts-reading-${client.identity.id}'),
                          create: (_) => MangaReadingFilterController(),
                          child: Column(
                            children: [
                              ?header,
                              const GalleryContentTypeBar(),
                              Expanded(
                                child: LimitedWidthLayout(
                                  child: ListenableBuilder(
                                    listenable: context
                                        .watch<Settings>()
                                        .tileSize,
                                    builder: (context, child) => TileLayout(
                                      tileSize: context
                                          .watch<Settings>()
                                          .tileSize
                                          .value,
                                      child: const MangaReadingBody(
                                        child: PostList(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Content-type buttons below the Gallery top bar (Okami,
/// 2026-12-08): All (default), image, video, music, reading
/// and web content, with the agreed corner icons.
class GalleryContentTypeBar extends StatelessWidget {
  const GalleryContentTypeBar({super.key});

  @override
  Widget build(BuildContext context) {
    // §1461 (Okami 2027-01-02 10:29 CST): en Manga no
    // van botones de tipo de archivo arriba; solo All /
    // Continue Reading / Readed. Gallery intacta.
    final DrawerMode mode =
        DrawerModeScope.maybeOf(context)?.mode ??
        context.read<Settings>().drawerMode.value;
    if (mode == DrawerMode.manga) {
      return const _MangaReadingBar();
    }
    final GalleryContentTypeController controller = context
        .watch<GalleryContentTypeController>();
    // §653: chip + query restore atomically. When the
    // restored/switched query itself carries a category
    // token (animated:true, type:video, category:music…)
    // that token is the selected chip, whatever the
    // controller was created with; sync it so the list
    // filter and the chip can never disagree (All over
    // Video results). Local-filter sources write no
    // token, so the controller stays the truth there.
    final PostParamsController? params = context.watch<PostParamsController?>();
    final Set<GalleryContentType> fromQuery = galleryContentTypesFromTags(
      params?.value.tags,
    );
    final GalleryContentType selected = fromQuery.isEmpty
        ? controller.value
        : fromQuery.first;
    if (fromQuery.isNotEmpty && controller.value != selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (controller.value != selected) controller.value = selected;
      });
    }
    const List<(GalleryContentType, IconData, String)> options = [
      (GalleryContentType.all, Icons.apps, 'All'),
      (GalleryContentType.image, Icons.image, 'Image'),
      (GalleryContentType.video, Icons.play_arrow, 'Video'),
      (GalleryContentType.music, Icons.music_note, 'Music'),
      (GalleryContentType.reading, Icons.menu_book, 'Reading'),
      (GalleryContentType.web, Icons.public, 'Web content'),
    ];
    // §425/§443 mobile: the category row spans the full
    // width under the search bar, but every file-type
    // button keeps its natural width. Equal fixed widths
    // clipped the longest label ("Reading") against its
    // border; when the natural row is wider than the
    // screen it scrolls horizontally instead.
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool mobile = constraints.maxWidth < 600;
        final double available = constraints.maxWidth - 32;
        Widget chip(
          GalleryContentType type,
          IconData icon,
          String label,
        ) => CenteredChoiceChip(
          icon: icon,
          iconSize: mobile ? 16 : 18,
          label: mobile && type == GalleryContentType.web ? 'Web' : label,
          labelStyle: mobile ? const TextStyle(fontSize: 12) : null,
          selected: selected == type,
          onSelected: (_) {
            controller.value = type;
            // §1066: clear restored chip tokens first so
            // the tap always wins; branches below re-add
            // their server-side token for the new chip.
            final PostParamsController? chipParams = context
                .read<PostParamsController?>();
            if (chipParams != null) {
              chipParams.update(
                (value) =>
                    value.copyWith(tags: stripGalleryChipTokens(value.tags)),
              );
            }
            // SoFurry filters server-side by browse category
            // (loaded-page filtering showed an empty Video):
            // All=browse latest, Image=artwork+photography,
            // Reading=writing, Web=threedee+games.
            final client = context.read<Client>();
            if (isPhilomenaHost(client.identity.host)) {
              // §446 Tantabus/Derpibooru/Furbooru: Image
              // and Video search server-side (animated
              // field), never local page filtering.
              final params = context.read<PostParamsController>();
              params.update(
                (value) => value.copyWith(
                  tags: philomenaAnimatedTags(
                    value.tags,
                    animated: switch (type) {
                      GalleryContentType.video => true,
                      GalleryContentType.image => false,
                      _ => null,
                    },
                  ),
                ),
              );
            }
            if (isFurAffinityHost(client.identity.host)) {
              // FurAffinity filters server-side by the search
              // form's type checkboxes (a visual-only home
              // page filtered locally showed Reading/Music
              // as "No posts"): Image=art+photo,
              // Reading=story+poetry, Video=video,
              // Web=flash.
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where((t) => t.isNotEmpty && !t.startsWith('type:'))
                  .toList();
              final String? token = switch (type) {
                GalleryContentType.all => null,
                GalleryContentType.image => 'type:image',
                GalleryContentType.video => 'type:video',
                GalleryContentType.music => 'type:music',
                GalleryContentType.reading => 'type:reading',
                GalleryContentType.web => 'type:web',
              };
              if (token != null) tags.add(token);
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isDeviantArtHost(client.identity.host)) {
              // Existing DeviantArt Image/Reading/Video use
              // Okami's predefined searches (2026-12-09),
              // expanded server-side from their type
              // tokens; other types keep the local filter.
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where(
                    (t) =>
                        t.isNotEmpty &&
                        t.toLowerCase() != 'type:image' &&
                        t.toLowerCase() != 'type:reading' &&
                        t.toLowerCase() != 'type:video',
                  )
                  .toList();
              if (type == GalleryContentType.image) {
                tags.add('type:image');
              } else if (type == GalleryContentType.reading) {
                tags.add('type:reading');
              } else if (type == GalleryContentType.video) {
                tags.add('type:video');
              }
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isPixivHost(client.identity.host)) {
              // Pixiv filters server-side too: Video is the
              // advanced-search ugoira-only filter Pixiv
              // hides (Okami, 2026-12-10), Reading is
              // Novels, Image is Illustrations (Manga,
              // type:manga, shares the Image chip — the
              // mobile R-18 categories map onto existing
              // chips, no new Gallery category). Other
              // chips clear the tokens.
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where(
                    (t) =>
                        t.isNotEmpty &&
                        t.toLowerCase() != 'type:video' &&
                        t.toLowerCase() != 'type:ugoira' &&
                        t.toLowerCase() != 'type:image' &&
                        t.toLowerCase() != 'type:manga' &&
                        t.toLowerCase() != 'type:reading',
                  )
                  .toList();
              if (type == GalleryContentType.video) {
                tags.add('type:video');
              } else if (type == GalleryContentType.reading) {
                tags.add('type:reading');
              } else if (type == GalleryContentType.image) {
                tags.add('type:image');
              }
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isSoFurryHost(client.identity.host)) {
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where((t) => t.isNotEmpty && !t.startsWith('category:'))
                  .toList();
              final String? category = switch (type) {
                GalleryContentType.all => null,
                GalleryContentType.image => 'artwork,photography',
                GalleryContentType.video => 'video',
                GalleryContentType.music => 'music',
                GalleryContentType.reading => 'writing',
                GalleryContentType.web => 'threedee,games',
              };
              if (category != null) tags.add('category:$category');
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isNewgroundsHost(client.identity.host)) {
              // §874: Newgrounds sections onto the
              // existing chips, server-side — Image=Art,
              // Video=Movies, Music=Music+Voice+Podcasts,
              // Web=Games; Reading points at Pools
              // (Comics live there, Okami 2026-12-21).
              // All = every section combined.
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where(
                    (t) => t.isNotEmpty && !t.toLowerCase().startsWith('type:'),
                  )
                  .toList();
              final String? token = switch (type) {
                GalleryContentType.image => 'type:image',
                GalleryContentType.music => 'type:music',
                GalleryContentType.reading => 'type:reading',
                GalleryContentType.video => 'type:video',
                GalleryContentType.web => 'type:web',
                _ => null,
              };
              if (token != null) tags.add(token);
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isItchHost(client.identity.host)) {
              // §1024: itch chips are its HAR shop
              // categories server-side (Reading=comics+
              // books, Music=soundtracks, Web=games,
              // Image=game-assets); without writing the
              // token the chip classified nothing.
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where(
                    (t) => t.isNotEmpty && !t.toLowerCase().startsWith('type:'),
                  )
                  .toList();
              final String? token = switch (type) {
                GalleryContentType.image => 'type:image',
                GalleryContentType.music => 'type:music',
                GalleryContentType.reading => 'type:reading',
                GalleryContentType.video => 'type:video',
                GalleryContentType.web => 'type:web',
                _ => null,
              };
              if (token != null) tags.add(token);
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
            if (isBoothHost(client.identity.host)) {
              // BOOTH browse categories onto existing
              // chips (HAR 2026-12-11): Image=
              // Illustration, Music=Music (General),
              // Reading=Novels & Books, Video=Animation,
              // Web=Software. All server-side; the local
              // ext filter is off for BOOTH (list.dart).
              final params = context.read<PostParamsController>();
              final List<String> tags = (params.value.tags ?? '')
                  .split(RegExp(r'\s+'))
                  .where(
                    (t) => t.isNotEmpty && !t.toLowerCase().startsWith('type:'),
                  )
                  .toList();
              final String? token = switch (type) {
                GalleryContentType.image => 'type:image',
                GalleryContentType.music => 'type:music',
                GalleryContentType.reading => 'type:reading',
                GalleryContentType.video => 'type:video',
                GalleryContentType.web => 'type:web',
                _ => null,
              };
              if (token != null) tags.add(token);
              params.update((value) => value.copyWith(tags: tags.join(' ')));
            }
          },
        );
        return HorizontalWheelScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: available),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (type, icon, label) in options) ...[
                  chip(type, icon, label),
                  if (type != options.last.$1) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// §1461: fila superior Manga — All (lista normal de la
/// fuente), Continue Reading (pools empezados) y Readed
/// (pools al 100 %), progreso local de esta fuente.
class _MangaReadingBar extends StatelessWidget {
  const _MangaReadingBar();

  @override
  Widget build(BuildContext context) {
    final MangaReadingFilterController? controller = context
        .watch<MangaReadingFilterController?>();
    final MangaReadingFilter selected =
        controller?.value ?? MangaReadingFilter.all;
    // All en Manga nunca hereda un chip de tipo de
    // Gallery que esconda posts de la lista normal.
    final GalleryContentTypeController? type = context
        .watch<GalleryContentTypeController?>();
    if (type != null && type.value != GalleryContentType.all) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (type.value != GalleryContentType.all) {
          type.value = GalleryContentType.all;
        }
      });
    }
    const List<(MangaReadingFilter, IconData, String)> options = [
      (MangaReadingFilter.all, Icons.apps, 'All'),
      (MangaReadingFilter.continueReading, Icons.menu_book, 'Continue Reading'),
      (MangaReadingFilter.readed, Icons.done_all, 'Readed'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          for (final (filter, icon, label) in options) ...[
            Expanded(
              child: CenteredChoiceChip(
                icon: icon,
                label: context.tr(label),
                expand: true,
                selected: selected == filter,
                onSelected: (_) {
                  controller?.value = filter;
                  if (filter == MangaReadingFilter.all) {
                    final PostParamsController? params = context
                        .read<PostParamsController?>();
                    params?.update(
                      (value) => value.copyWith(
                        tags: stripGalleryChipTokens(value.tags),
                      ),
                    );
                  }
                },
              ),
            ),
            if (filter != options.last.$1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// §1461: en Manga con Continue Reading/Readed el cuerpo
/// es la rejilla de pools por progreso; All (y Gallery)
/// muestra la lista normal sin tocar.
class MangaReadingBody extends StatelessWidget {
  const MangaReadingBody({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final DrawerMode mode =
        DrawerModeScope.maybeOf(context)?.mode ??
        context.read<Settings>().drawerMode.value;
    final MangaReadingFilter filter =
        context.watch<MangaReadingFilterController?>()?.value ??
        MangaReadingFilter.all;
    if (mode != DrawerMode.manga || filter == MangaReadingFilter.all) {
      return child;
    }
    return MangaReadingPoolsView(filter: filter);
  }
}
