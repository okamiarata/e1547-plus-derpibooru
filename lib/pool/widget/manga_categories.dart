import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// §716 (Okami 2026-12-19): Manga / Series Categories
/// on ToonKotsu is the site's own taxonomy — buttons
/// on top, Genres, Themes and Formats, one column
/// with that section's categories; selecting one
/// shows only manga of that category (the site browse
/// filter, toonkotsu.com/browse?tags=Action).
/// §717: each category's cover is obtained from the
/// most recent manga of that category — seeded from
/// one Latest answer, resolved per visible row from
/// its browse answer when Latest has none.
/// §718: MangaDex has the same categories, plus one
/// extra, Content — same page, same column, covers
/// from the most recent manga of each category.
class _Category {
  const _Category({
    required this.name,
    required this.groupLabel,
    required this.query,
    required this.hiddenWithNsfw,
    this.toonkotsu,
    this.mangaDex,
  });

  final String name;
  final String groupLabel;
  final String query;

  /// Explicit category names leave the column while
  /// NSFW is hidden, like the results behind them.
  final bool hiddenWithNsfw;
  final ToonkotsuCategory? toonkotsu;
  final MangaDexCategory? mangaDex;
}

const Set<String> _explicitCategoryNames = {
  'adult',
  'ecchi',
  'erotica',
  'hentai',
  'smut',
  'mature',
  'gore',
  'sexual violence',
  'loli',
  'shota',
};

bool _hiddenWithNsfw(String name) =>
    _explicitCategoryNames.contains(name.trim().toLowerCase());

class MangaCategoriesPage extends StatefulWidget {
  const MangaCategoriesPage({super.key});

  @override
  State<MangaCategoriesPage> createState() => _MangaCategoriesPageState();
}

class _MangaCategoriesPageState extends State<MangaCategoriesPage> {
  String _group = 'Genres';
  Future<List<_Category>>? _categories;

  /// Covers by `$nsfwHidden/${category.query}`: a
  /// cover fetched with NSFW on must not paint once
  /// NSFW is hidden, so the toggle keys the cache.
  final Map<String, ToonkotsuCategoryCover?> _covers = {};
  final Set<String> _coverLoading = {};
  int _coverInFlight = 0;
  final List<Completer<void>> _coverWaiters = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _categories ??= _load();
  }

  Future<List<_Category>> _load() async {
    final Client client = context.read<Client>();
    if (isToonkotsuHost(client.identity.host)) {
      final List<ToonkotsuCategory> categories = await client.posts
          .toonkotsuCategories();
      unawaited(_seedCovers(client, categories));
      return [
        for (final ToonkotsuCategory category in categories)
          _Category(
            name: category.name,
            groupLabel: category.group.label,
            query: category.query,
            hiddenWithNsfw: _hiddenWithNsfw(category.name),
            toonkotsu: category,
          ),
      ];
    }
    if (isNhentaiHost(client.identity.host)) {
      // §994: site categories/languages/tags; the
      // prohibited tags are never listed.
      return [
        for (final category in nhentaiCategories)
          _Category(
            name: category.name,
            groupLabel: category.group,
            query: category.query,
            hiddenWithNsfw: true,
          ),
      ];
    }
    if (isMyGalleryHost(client.identity.host)) {
      // §1008: the site's own categories (HAR
      // /tag/category); all explicit, hidden with
      // NSFW off, minor categories never listed.
      final categories = await client.posts.myGalleryCategoryList();
      return [
        for (final category in categories)
          _Category(
            name: category.name,
            groupLabel: 'Categories',
            query: 'category:${category.id}',
            hiddenWithNsfw: true,
          ),
      ];
    }
    if (isComixHost(client.identity.host)) {
      // §1004: the site's own genre checkboxes
      // (Okami capture 2026-12-25); explicit genres
      // leave the column while NSFW is hidden.
      return [
        for (final String genre in comixGenres)
          _Category(
            name: genre,
            groupLabel: 'Genres',
            query: comixGenreQuery(genre),
            hiddenWithNsfw: _hiddenWithNsfw(genre),
          ),
      ];
    }
    if (isBatCaveHost(client.identity.host)) {
      // §1011: Characters A-Z from the site page
      // proven by HAR; opening one lists its comics.
      final categories = await client.posts.batCaveCategoryList();
      return [
        for (final category in categories)
          _Category(
            name: category.name,
            groupLabel: 'Characters',
            query: category.query,
            hiddenWithNsfw: false,
          ),
      ];
    }
    if (isHanimuHost(client.identity.host)) {
      // §1097: the site's own manga tags (HAR
      // /api/manga/tags); prohibited tags never
      // listed, all explicit, hidden with NSFW off.
      final categories = await client.posts.hanimuCategoryList();
      return [
        for (final category in categories)
          _Category(
            name: category.name,
            groupLabel: 'Tags',
            query: category.query,
            hiddenWithNsfw: true,
          ),
      ];
    }
    if (isTmoHentaiHost(client.identity.host)) {
      // §1035: site types + live `/tags` index;
      // prohibited tags never listed. All explicit,
      // hidden while NSFW is off.
      final categories = await client.posts.tmoHentaiCategoryList();
      return [
        for (final category in categories)
          _Category(
            name: category.name,
            groupLabel: category.group,
            query: category.query,
            hiddenWithNsfw: true,
          ),
      ];
    }
    if (isHentaiDbHost(client.identity.host)) {
      // §1240: the site's own ?tag=/?parody= chips
      // from its guest listing; prohibited names
      // never listed, all explicit, hidden with
      // NSFW off. Guest only (§1209).
      final categories = await client.posts.hentaiDbCategoryList();
      return [
        for (final category in categories)
          _Category(
            name: category.name,
            groupLabel: category.group,
            query: category.query,
            hiddenWithNsfw: true,
          ),
      ];
    }
    if (isMangaDexHost(client.identity.host)) {
      final List<MangaDexCategory> categories = await client.posts
          .mangaDexCategoryList();
      return [
        for (final MangaDexCategory category in categories)
          _Category(
            name: category.name,
            groupLabel: category.group.label,
            query: category.query,
            hiddenWithNsfw: _hiddenWithNsfw(category.name),
            mangaDex: category,
          ),
      ];
    }
    return const [];
  }

  /// One Latest answer covers every category present
  /// there with its most recent manga; the rest load
  /// lazily as their rows appear.
  Future<void> _seedCovers(
    Client client,
    List<ToonkotsuCategory> categories,
  ) async {
    final bool nsfwHidden = nsfwHiddenSwitch.value;
    final Map<String, ToonkotsuCategoryCover> seeded = await client.posts
        .toonkotsuLatestCategoryCovers(categories);
    if (!mounted || seeded.isEmpty) return;
    setState(() {
      for (final MapEntry<String, ToonkotsuCategoryCover> entry
          in seeded.entries) {
        _covers.putIfAbsent('$nsfwHidden/${entry.key}', () => entry.value);
      }
    });
  }

  void _retry() => setState(() {
    _covers.clear();
    _coverLoading.clear();
    _categories = _load();
  });

  void _open(_Category category) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PostsPage(params: PostParams(tags: category.query)),
      ),
    );
  }

  /// At most four browse answers at a time: a fast
  /// scroll through 186 themes must not fire 186
  /// requests at the site.
  Future<void> _acquireCoverSlot() async {
    if (_coverInFlight < 4) {
      _coverInFlight++;
      return;
    }
    final Completer<void> waiter = Completer<void>();
    _coverWaiters.add(waiter);
    await waiter.future;
  }

  void _releaseCoverSlot() {
    if (_coverWaiters.isNotEmpty) {
      _coverWaiters.removeAt(0).complete();
    } else {
      _coverInFlight--;
    }
  }

  void _loadCover(_Category category, bool nsfwHidden) {
    final String key = '$nsfwHidden/${category.query}';
    if (_covers.containsKey(key) || !_coverLoading.add(key)) return;
    final Client client = context.read<Client>();
    unawaited(() async {
      await _acquireCoverSlot();
      try {
        final ToonkotsuCategoryCover? cover = category.toonkotsu != null
            ? await client.posts.toonkotsuCategoryCover(category.toonkotsu!)
            : category.mangaDex != null
            ? await client.posts.mangaDexCategoryCover(category.mangaDex!)
            : null;
        if (mounted) setState(() => _covers[key] = cover);
      } on Object catch (_) {
        // No cover answered: the row keeps its icon;
        // opening the category still shows its manga.
        if (mounted) setState(() => _covers[key] = null);
      } finally {
        _coverLoading.remove(key);
        _releaseCoverSlot();
      }
    }());
  }

  Widget _leading(_Category category, bool nsfwHidden) {
    final String key = '$nsfwHidden/${category.query}';
    if (!_covers.containsKey(key)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadCover(category, nsfwHidden);
      });
    }
    final ToonkotsuCategoryCover? cover = _covers[key];
    return SizedBox(
      width: 40,
      height: 56,
      child: cover == null
          ? Icon(
              _group == 'Genres'
                  ? Icons.category_outlined
                  : Icons.local_offer_outlined,
            )
          : MediaThumbImage(
              url: cover.cover,
              errorIcon: Icons.category_outlined,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    final bool toonkotsu = isToonkotsuHost(client.identity.host);
    final bool mangaDex = isMangaDexHost(client.identity.host);
    final bool nhentai = isNhentaiHost(client.identity.host);
    final bool comix = isComixHost(client.identity.host);
    final bool batCave = isBatCaveHost(client.identity.host);
    final bool myGallery = isMyGalleryHost(client.identity.host);
    final bool tmoHentai = isTmoHentaiHost(client.identity.host);
    final bool hanimu = isHanimuHost(client.identity.host);
    final bool hentaiDb = isHentaiDbHost(client.identity.host);
    // §718: same buttons on both sources; MangaDex
    // adds the extra Content column.
    final List<String> groups = nhentai
        ? const ['Categories', 'Languages', 'Tags']
        : comix
        ? const ['Genres']
        : batCave
        ? const ['Characters']
        : myGallery
        ? const ['Categories']
        : tmoHentai
        ? const ['Types', 'Tags']
        : hanimu
        ? const ['Tags']
        : hentaiDb
        // §1343: Sections (Comics/R34 galleries)
        // beside the site's Tags/Parodies.
        ? const ['Sections', 'Tags', 'Parodies']
        : ['Genres', 'Themes', 'Formats', if (mangaDex) 'Content'];
    if (!groups.contains(_group)) _group = groups.first;
    return RouterDrawerEntry<MangaCategoriesPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Categories')),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: context.tr('Refresh'),
              onPressed: _retry,
            ),
          ],
        ),
        drawer: routerDrawerFor(context),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<String>(
                segments: [
                  for (final String group in groups)
                    ButtonSegment(value: group, label: Text(context.tr(group))),
                ],
                selected: {_group},
                onSelectionChanged: (selection) =>
                    setState(() => _group = selection.first),
              ),
            ),
            Expanded(
              // §1105: Hanimu belongs here too — its
              // Tags load in _load above, but the gate
              // omitted it, so Categories painted the
              // ToonKotsu/MangaDex notice instead of
              // the site's own tags (Okami 2026-12-27).
              child:
                  !toonkotsu &&
                      !mangaDex &&
                      !nhentai &&
                      !comix &&
                      !batCave &&
                      !myGallery &&
                      !tmoHentai &&
                      !hanimu &&
                      !hentaiDb
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          context.tr(
                            'Genres and Themes are ToonKotsu '
                            'and MangaDex categories. Open '
                            'one of them to browse them here.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : FutureBuilder<List<_Category>>(
                      future: _categories,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${snapshot.error}',
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: _retry,
                                    child: Text(context.tr('Retry')),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        return ValueListenableBuilder<bool>(
                          valueListenable: nsfwHiddenSwitch,
                          builder: (context, nsfwHidden, _) {
                            final List<_Category> categories = [
                              for (final _Category category
                                  in snapshot.data ?? const <_Category>[])
                                if (category.groupLabel == _group &&
                                    !(nsfwHidden && category.hiddenWithNsfw))
                                  category,
                            ];
                            if (categories.isEmpty) {
                              return Center(
                                child: Text(
                                  context.tr('No categories answered yet.'),
                                ),
                              );
                            }
                            return ListView.separated(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              itemCount: categories.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final _Category category = categories[index];
                                final ToonkotsuCategoryCover? cover =
                                    _covers['$nsfwHidden/${category.query}'];
                                return ListTile(
                                  leading: _leading(category, nsfwHidden),
                                  title: Text(category.name),
                                  subtitle: cover == null || cover.title.isEmpty
                                      ? null
                                      : Text(
                                          cover.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                  // §720: subscribe to the
                                  // category/tag itself (local
                                  // Subscribe, same query the
                                  // row opens: genre:Action,
                                  // theme:Academy, …); it lands
                                  // in Subscriptions → Tags.
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TagListActions(
                                        tag: category.query,
                                        compactSubscribe: true,
                                        profileMode: true,
                                        showComicsActions: false,
                                      ),
                                      const Icon(Icons.chevron_right),
                                    ],
                                  ),
                                  onTap: () => _open(category),
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
