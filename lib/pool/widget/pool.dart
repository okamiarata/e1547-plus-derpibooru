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

class PoolPage extends StatelessWidget {
  const PoolPage({
    super.key,
    required this.pool,
    this.orderByOldest,
    this.autoResumeReading = false,
  });

  final Pool pool;
  final bool? orderByOldest;

  /// §1085: viene de History/Continuar leyendo.
  final bool autoResumeReading;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    // §703: a MangaDex/ToonKotsu manga pool is the title
    // folder (volume subfolders, chapter pools of pages),
    // reusing Creator/Fiction Comics nesting. Chapter
    // pools fall through to the page reader below.
    if (isMangaFolderPool(client, pool)) {
      return MangaFolderPage(pool: pool);
    }
    final oldestFirst = orderByOldest ?? true;
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(
            tags: oldestFirst
                ? 'pool:${pool.id} order:pool'
                : 'pool:${pool.id} order:${PostOrder.newest.value}',
          ),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic, true),
          child: ReadingProgressScope(
            progressKey: '${client.identity.host}|pool:${pool.id}',
            host: client.identity.host,
            title: tagToName(pool.name),
            poolId: pool.id,
            autoResume: autoResumeReading,
            child: PoolHistoryConnector(
              pool: pool,
              child: FollowSeenConnector(
                child: PostPageQueryBuilder(
                  builder: (context, state, query) => SelectionLayout<Post>(
                    items: state.data?.pages.expand((p) => p).toList(),
                    keyOf: (post) => post.id,
                    child: AdaptiveScaffold(
                      appBar: PostSelectionAppBar(
                        child: DefaultAppBar(
                          title: Text(tagToName(pool.name)),
                          actions: [
                            const PoolReaderMenuButton(),
                            // §682 language choice visible on
                            // opening the pool, not buried in
                            // the end drawer (Okami 2026-12-18).
                            MangaDexPoolLanguageButton(pool: pool),
                            IconButton(
                              icon: const Icon(Icons.info_outline),
                              tooltip: 'Info',
                              onPressed: () =>
                                  showPoolPrompt(context: context, pool: pool),
                            ),
                            const ContextDrawerButton(),
                          ],
                        ),
                      ),
                      endDrawer: ContextDrawer(
                        title: const Text('Pool'),
                        children: [
                          const PoolOrderSwitch(),
                          MangaDexPoolLanguageSwitch(pool: pool),
                          const DrawerDenySwitch(),
                          DrawerTagCounter(
                            posts: state.data?.pages.expand((p) => p).toList(),
                            error: state.error,
                          ),
                        ],
                      ),
                      body: LimitedWidthLayout(
                        child: ListenableBuilder(
                          listenable: context.watch<Settings>().tileSize,
                          builder: (context, child) => TileLayout(
                            tileSize: context.watch<Settings>().tileSize.value,
                            child: const PostList(),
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

/// Derpibooru (Philomena) pools are `comic:`/`series:` tags, so there
/// is no pool object to open — but they still get the pool reader
/// page: the same reader/grid switch, pool order and tag counter as
/// e621 pools, with the pool's display name as the title instead of
/// the raw search query.
class PhilomenaPoolPage extends StatelessWidget {
  const PhilomenaPoolPage({
    super.key,
    required this.tag,
    required this.title,
    this.autoResumeReading = false,
  });

  final bool autoResumeReading;

  /// Full tag, e.g. `series:nnaly's_daily_luna`.
  final String tag;

  /// Display name, e.g. `series:nnaly's daily luna`.
  final String title;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: ChangeNotifierProvider(
        create: (_) => PostParamsController(
          initial: PostParams(tags: '$tag order:id'),
          canSearch: false,
        ),
        child: ChangeNotifierProvider(
          create: (_) => PostDisplayController(PostDisplayType.comic, true),
          child: ReadingProgressScope(
            progressKey: '${client.identity.host}|poolTag:$tag',
            host: client.identity.host,
            title: tagToName(title),
            poolTag: tag,
            autoResume: autoResumeReading,
            child: PostPageQueryBuilder(
              builder: (context, state, query) => SelectionLayout<Post>(
                items: state.data?.pages.expand((p) => p).toList(),
                keyOf: (post) => post.id,
                child: AdaptiveScaffold(
                  appBar: PostSelectionAppBar(
                    child: DefaultAppBar(
                      title: Text(tagToName(title)),
                      actions: [
                        const PoolReaderMenuButton(),
                        IconButton(
                          icon: const Icon(Icons.info_outline),
                          tooltip: context.tr('About'),
                          onPressed: () => showSyntheticPoolAbout(
                            context: context,
                            title: tagToName(title),
                            description: tag,
                            followTag: tag,
                            poolKey: tag,
                            pages: state.data?.pages.expand((p) => p).toList(),
                          ),
                        ),
                        const ContextDrawerButton(),
                      ],
                    ),
                  ),
                  endDrawer: ContextDrawer(
                    title: const Text('Pool'),
                    children: [
                      const PhilomenaPoolOrderSwitch(),
                      const DrawerDenySwitch(),
                      DrawerTagCounter(
                        posts: state.data?.pages.expand((p) => p).toList(),
                        error: state.error,
                      ),
                    ],
                  ),
                  body: LimitedWidthLayout(
                    child: ListenableBuilder(
                      listenable: context.watch<Settings>().tileSize,
                      builder: (context, child) => TileLayout(
                        tileSize: context.watch<Settings>().tileSize.value,
                        child: const PostList(),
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

/// Pool order for Philomena pools: `order:id` reads oldest first
/// (ids increase with creation time), `order:id_desc` newest first.
/// e621's `order:pool` / `order:newest` tokens do not exist on
/// Philomena (see [philomenaSortOrders]).
class PhilomenaPoolOrderSwitch extends StatelessWidget {
  const PhilomenaPoolOrderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final oldestFirst = TagMap(controller.value.tags)['order'] == 'id';
    return SwitchListTile(
      secondary: const Icon(Icons.sort),
      title: Text(context.tr('Pool order')),
      subtitle: Text(oldestFirst ? 'oldest first' : 'newest first'),
      value: oldestFirst,
      onChanged: (value) {
        final next = TagMap(controller.value.tags);
        next['order'] = value ? 'id' : 'id_desc';
        controller.update((p) => p.copyWith(tags: next.toString()));
      },
    );
  }
}

class PoolOrderSwitch extends StatelessWidget {
  const PoolOrderSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<PostParamsController>();
    final oldestFirst = controller.value.poolOldestFirst;
    return SwitchListTile(
      secondary: const Icon(Icons.sort),
      title: Text(context.tr('Pool order')),
      subtitle: Text(oldestFirst ? 'oldest first' : 'newest first'),
      value: oldestFirst,
      onChanged: (value) {
        final next = TagMap(controller.value.tags);
        if (value) {
          next['order'] = 'pool';
        } else {
          next['order'] = PostOrder.newest.value;
        }
        controller.update((p) => p.copyWith(tags: next.toString()));
      },
    );
  }
}

/// The three reading modes (grid / read down / sideways) as a
/// dropdown on the book button in the top bar of a Gallery
/// pool, remembering the same local preference as
/// Creator/Fiction Comics.
class PoolReaderMenuButton extends StatelessWidget {
  const PoolReaderMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final display = context.watch<PostDisplayController>();
    return ComicViewModeMenuButton(
      mode: display.value.comicViewMode,
      onChanged: (mode) {
        display.value = mode.postDisplayType;
        saveComicViewMode(mode);
      },
    );
  }
}

/// §661/§682 MangaDex pool language chooser: one pool
/// per manga + language. The preferred language follows
/// the app locale and is listed first; choosing another
/// language opens that language's pool (chapters never
/// mix languages across the switch). §682: visible as an
/// app-bar button on opening the pool (Okami 2026-12-18:
/// buried in the drawer it read as no choice at all),
/// with the drawer dropdown kept in sync.
({MangaDexRef ref, String current, List<String> languages})?
_mangaDexPoolLanguages(BuildContext context, Pool pool) {
  final Client client = context.read<Client>();
  if (!isMangaDexHost(client.identity.host)) return null;
  final MangaDexRef? ref = mangaDexRefForId(pool.id);
  if (ref == null || ref.mangaId == null || ref.languages.length < 2) {
    return null;
  }
  final List<String> preferred = mangaDexLanguageVariants(mangaDexPreferred);
  final List<String> languages = [
    for (final String code in preferred)
      if (ref.languages.contains(code)) code,
    for (final String code in ref.languages)
      if (!preferred.contains(code)) code,
  ];
  return (
    ref: ref,
    current: ref.language ?? languages.first,
    languages: languages,
  );
}

Future<void> _openMangaDexPoolLanguage(
  BuildContext context,
  Pool pool,
  String code,
) async {
  final Client client = context.read<Client>();
  final MangaDexRef? ref = mangaDexRefForId(pool.id);
  if (ref == null || ref.mangaId == null || code == ref.language) return;
  final int poolId = mangaDexPoolId(ref.mangaId!, code);
  registerMangaDexRef(
    poolId,
    MangaDexRef(
      kind: 'pool',
      id: ref.mangaId!,
      mangaId: ref.mangaId,
      language: code,
      name: ref.name,
      languages: ref.languages,
    ),
  );
  try {
    final Pool next = await client.pools.get(id: poolId);
    if (!context.mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => PoolPage(pool: next)),
    );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }
}

class MangaDexPoolLanguageButton extends StatelessWidget {
  const MangaDexPoolLanguageButton({super.key, required this.pool});

  final Pool pool;

  @override
  Widget build(BuildContext context) {
    context.watch<Client>();
    final choice = _mangaDexPoolLanguages(context, pool);
    if (choice == null) return const SizedBox.shrink();
    final List<String> preferred = mangaDexLanguageVariants(mangaDexPreferred);
    return PopupMenuButton<String>(
      tooltip: context.tr('Pool language'),
      icon: const Icon(Icons.translate),
      onSelected: (code) => _openMangaDexPoolLanguage(context, pool, code),
      itemBuilder: (context) => [
        for (final String code in choice.languages)
          PopupMenuItem<String>(
            value: code,
            child: Row(
              children: [
                Icon(
                  code == choice.current ? Icons.check : Icons.translate,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(mangaDexLanguageName(code))),
                if (preferred.contains(code)) const Icon(Icons.star, size: 16),
              ],
            ),
          ),
      ],
    );
  }
}

class MangaDexPoolLanguageSwitch extends StatelessWidget {
  const MangaDexPoolLanguageSwitch({super.key, required this.pool});

  final Pool pool;

  @override
  Widget build(BuildContext context) {
    context.watch<Client>();
    final choice = _mangaDexPoolLanguages(context, pool);
    if (choice == null) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.translate),
      title: Text(context.tr('Pool language')),
      subtitle: DropdownButton<String>(
        value: choice.languages.contains(choice.current)
            ? choice.current
            : choice.languages.first,
        isExpanded: true,
        items: [
          for (final String code in choice.languages)
            DropdownMenuItem<String>(
              value: code,
              child: Text(mangaDexLanguageName(code)),
            ),
        ],
        onChanged: (code) {
          if (code != null) _openMangaDexPoolLanguage(context, pool, code);
        },
      ),
    );
  }
}
