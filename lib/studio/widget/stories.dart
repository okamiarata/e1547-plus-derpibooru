import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// The Stories / Fanfics list in Characters mode, copying the
/// Lore / Wiki design (Okami, 2026-12-07): search field,
/// filter chips and ONE floating `+`
/// button whose menu offers writing or importing — inspired
/// by Journal's single add button. The cards themselves are
/// the previous full-width format with the big cover header
/// (Okami, 2026-12-08: only the button arrangement changed,
/// the Card format returns). NSFW stories disappear
/// while Settings' `hideNsfwPublished` is on.
class StoriesPage extends StatefulWidget {
  const StoriesPage({super.key, this.initialMark, this.autoAdd = false});

  /// Open the add menu on arrival (Fiction Home selector).
  final bool autoAdd;

  /// Drawer entry view: 'favorites', 'read' or 'watchLater'.
  final String? initialMark;

  @override
  State<StoriesPage> createState() => _StoriesPageState();
}

enum _StorySourceFilter { all, local, imported }

enum _StoryStatusFilter { all, finished, unfinished }

enum _StoryRatingFilter { all, sfw, nsfw }

/// Fiction mark views (Okami 2026-12-08): the like / mark as
/// read / watch later marks live here, not in Feeds. Existing
/// `story:<id>` marks are read as-is.
enum _StoryMarkFilter { all, favorites, read, watchLater }

class _StoryTileData {
  const _StoryTileData(this.story, this.chapters, this.cast, [this.mark]);

  final CharacterStory story;
  final int chapters;
  final int cast;
  final FeedMark? mark;
}

class _StoriesPageState extends State<StoriesPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<
    ({
      List<_StoryTileData> stories,
      List<CreatorComic> comics,
      List<StudioCharacter> characters,
      List<LoreEntry> lore,
    })
  >
  _storiesFuture = _load();

  final TextEditingController _searchController = TextEditingController();

  String _query = '';

  _StorySourceFilter _sourceFilter = _StorySourceFilter.all;

  _StoryStatusFilter _statusFilter = _StoryStatusFilter.all;

  _StoryRatingFilter _ratingFilter = _StoryRatingFilter.all;

  late _StoryMarkFilter _markFilter = switch (widget.initialMark) {
    'favorites' => _StoryMarkFilter.favorites,
    'read' => _StoryMarkFilter.read,
    'watchLater' => _StoryMarkFilter.watchLater,
    _ => _StoryMarkFilter.all,
  };

  Future<
    ({
      List<_StoryTileData> stories,
      List<CreatorComic> comics,
      List<StudioCharacter> characters,
      List<LoreEntry> lore,
    })
  >
  _load() async {
    final StudioRepository marks = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<CharacterStory> stories = await _repository.allStories();
    final List<_StoryTileData> tiles = [];
    for (final CharacterStory story in stories) {
      final int chapters = story.id == null
          ? 0
          : (await _repository.chaptersForStory(story.id!)).length;
      final int cast = story.id == null
          ? 0
          : (await _repository.storyCast(story.id!)).length;
      tiles.add(
        _StoryTileData(
          story,
          chapters,
          cast,
          story.id == null
              ? null
              : await marks.getFeedMark('story:${story.id}'),
        ),
      );
    }
    // §243: Fiction comics carry their own liked/read/
    // watchLater marks; the mark views (Favorites, Read,
    // Watch Later) must include them, not only stories.
    final List<CreatorComic> comics = await CreatorComicsStore.all(
      scope: 'fiction',
    );
    // §650: liked Fiction characters appear in Favourites
    // beside stories and comics.
    final List<StudioCharacter> characters = [];
    for (final StudioCharacter character in await _repository.all()) {
      if (character.id == null) continue;
      final FeedMark? mark = await marks.getFeedMark(
        characterMarkKey(character.id!),
      );
      if (mark?.favorite ?? false) characters.add(character);
    }
    // §654: liked lore appears in Favourites beside
    // stories, comics and characters (same mark as its
    // section card and the Fiction Home tile).
    final List<LoreEntry> lore = [];
    for (final LoreEntry entry in await marks.allLoreEntries()) {
      if (entry.id == null) continue;
      final FeedMark? mark = await marks.getFeedMark(loreMarkKey(entry.id!));
      if (mark?.favorite ?? false) lore.add(entry);
    }
    return (stories: tiles, comics: comics, characters: characters, lore: lore);
  }

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
    StudioRepository.version.addListener(_refresh);
    CreatorComicsStore.version.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAddMenu();
      });
    }
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    StudioRepository.version.removeListener(_refresh);
    CreatorComicsStore.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _storiesFuture = _load();
    });
  }

  bool _matches(CharacterStory story, bool hideNsfw) {
    if (!publishedWorkShown(hideNsfw: hideNsfw, isNsfw: story.nsfw)) {
      return false;
    }
    switch (_sourceFilter) {
      case _StorySourceFilter.local:
        if (story.source != null) return false;
      case _StorySourceFilter.imported:
        if (story.source == null) return false;
      case _StorySourceFilter.all:
        break;
    }
    switch (_statusFilter) {
      case _StoryStatusFilter.finished:
        if (!story.finished) return false;
      case _StoryStatusFilter.unfinished:
        if (story.finished) return false;
      case _StoryStatusFilter.all:
        break;
    }
    switch (_ratingFilter) {
      case _StoryRatingFilter.sfw:
        if (story.nsfw) return false;
      case _StoryRatingFilter.nsfw:
        if (!story.nsfw) return false;
      case _StoryRatingFilter.all:
        break;
    }
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) return true;
    // Title, author and saved tags, with space/underscore/
    // hyphen folded and tag:/author: prefixes accepted, so
    // `tag:anthro_characters` finds the stored tag.
    String fold(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), ' ');
    final String haystack = fold(
      [
        story.title,
        story.author ?? '',
        story.synopsis,
        story.tags.join(' '),
        fanficSourceLabel(story.source),
      ].join(' '),
    );
    return query
        .split(RegExp(r'\s+'))
        .map(
          (word) => fold(
            word.replaceFirst(
              RegExp(r'^(tag|tags|author|user|uploader|artist|by):'),
              '',
            ),
          ),
        )
        .where((word) => word.isNotEmpty)
        .every(haystack.contains);
  }

  Future<void> _editStory([CharacterStory? story]) async {
    final CharacterStory? saved = await showStoryEditDialog(
      context,
      story: story,
    );
    if (saved == null) return;
    if (story?.id == null) {
      final int storyId = await _repository.insertStory(saved);
      if (mounted) {
        await chooseImportFolder(
          context,
          section: 'stories',
          label: context.tr('Stories'),
          itemId: '$storyId',
        );
      }
    } else {
      await _repository.updateStory(saved);
    }
  }

  Future<void> _importFanfic({bool saved = false}) async {
    final int? storyId = await showFanficImportDialog(
      context,
      initialSaved: saved,
    );
    if (storyId == null || !mounted) return;
    await chooseImportFolder(
      context,
      section: 'stories',
      label: context.tr('Stories'),
      itemId: '$storyId',
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => StoryDetailPage(storyId: storyId),
      ),
    );
  }

  Future<void> _showAddMenu() async {
    final String? choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Add to Stories')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('write'),
            child: ListTile(
              leading: Icon(Icons.edit_note),
              title: Text(context.tr('Write a story')),
              subtitle: Text(
                context.tr('Story or fan fic, chapter by chapter'),
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('import'),
            child: ListTile(
              leading: Icon(Icons.download),
              title: Text(context.tr('Import a fanfic')),
              subtitle: Text(
                context.tr(
                  'Fimfiction, DeviantArt, SoFurry, FurAffinity, WildDream, Wattpad, FanFiction.net, Archive of Our Own, MLP Fictions or FSE link',
                ),
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('saved'),
            child: ListTile(
              leading: Icon(Icons.favorite),
              title: Text(context.tr('Import from Favourites / Bookmarks')),
              subtitle: Text(
                context.tr(
                  'Writing liked or bookmarked on DeviantArt, SoFurry, FurAffinity, Pixiv or WildDream',
                ),
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('book'),
            child: ListTile(
              leading: Icon(Icons.book),
              title: Text(context.tr('Import EPUB / PDF')),
              subtitle: Text(
                context.tr(
                  'EPUB imports its content; PDF stays attached and opens externally',
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'write':
        await _editStory();
      case 'import':
        await _importFanfic();
      case 'saved':
        await _importFanfic(saved: true);
      case 'book':
        final int? storyId = await importBookToStories(context);
        if (storyId != null && mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => StoryDetailPage(storyId: storyId),
            ),
          );
        }
    }
  }

  Future<void> _openDetail(CharacterStory story) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => StoryDetailPage(storyId: story.id!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(switch (widget.initialMark) {
            'favorites' => 'Favorites',
            'read' => 'Read',
            'watchLater' => 'Watch Later',
            _ => 'Stories / Fanfics',
          }),
          actions: [
            SectionFoldersButton(
              section: 'stories',
              label: context.tr('Stories'),
            ),
            CharactersSourcesButton(),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this
      // page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddMenu,
        tooltip: context.tr('Add story or import fanfic'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(section: 'stories', label: context.tr('Stories')),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) {
                return Column(
                  children: [
                    Padding(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: _searchController,
                            decoration: InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: context.tr(
                                'Search title, author or tag',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          SizedBox(height: 8),
                          // §150: All/Local/Imported segmented on
                          // its own row; status/rating/mark chips
                          // below keep the normal style.
                          CategorySegmentedButton<_StorySourceFilter>(
                            segments: [
                              (
                                value: _StorySourceFilter.all,
                                label: context.tr('All'),
                                icon: Icons.select_all,
                              ),
                              (
                                value: _StorySourceFilter.local,
                                label: 'Local',
                                icon: Icons.folder_outlined,
                              ),
                              (
                                value: _StorySourceFilter.imported,
                                label: context.tr('Imported'),
                                icon: Icons.download_outlined,
                              ),
                            ],
                            selected: _sourceFilter,
                            onChanged: (value) =>
                                setState(() => _sourceFilter = value),
                          ),
                          const SizedBox(height: 8),
                          // §150: each category line below the
                          // other, so none hides off-screen.
                          ListenableBuilder(
                            listenable: nsfwHiddenSwitch,
                            builder: (context, _) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                HorizontalWheelScrollView(
                                  child: Row(
                                    children: [
                                      for (final _StoryStatusFilter filter
                                          in _StoryStatusFilter.values) ...[
                                        if (filter != _StoryStatusFilter.all)
                                          const SizedBox(width: 8),
                                        ChoiceChip(
                                          label: Text(switch (filter) {
                                            _StoryStatusFilter.all => 'All',
                                            _StoryStatusFilter.finished =>
                                              'Finished',
                                            _StoryStatusFilter.unfinished =>
                                              'Unfinished',
                                          }),
                                          selected: _statusFilter == filter,
                                          onSelected: (_) => setState(
                                            () => _statusFilter = filter,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                HorizontalWheelScrollView(
                                  child: Row(
                                    children: [
                                      for (final _StoryRatingFilter filter
                                          in _StoryRatingFilter.values)
                                        if (!nsfwHiddenSwitch.value ||
                                            filter !=
                                                _StoryRatingFilter.nsfw) ...[
                                          if (filter != _StoryRatingFilter.all)
                                            const SizedBox(width: 8),
                                          ChoiceChip(
                                            label: Text(switch (filter) {
                                              _StoryRatingFilter.all => 'All',
                                              _StoryRatingFilter.sfw => 'SFW',
                                              _StoryRatingFilter.nsfw => 'NSFW',
                                            }),
                                            selected: _ratingFilter == filter,
                                            onSelected: (_) async {
                                              if (filter ==
                                                      _StoryRatingFilter.nsfw &&
                                                  !await passNsfwGate(
                                                    context,
                                                  )) {
                                                return;
                                              }
                                              setState(
                                                () => _ratingFilter = filter,
                                              );
                                            },
                                          ),
                                        ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                HorizontalWheelScrollView(
                                  child: Row(
                                    children: [
                                      for (final _StoryMarkFilter filter
                                          in _StoryMarkFilter.values) ...[
                                        if (filter != _StoryMarkFilter.all)
                                          const SizedBox(width: 8),
                                        ChoiceChip(
                                          label: Text(switch (filter) {
                                            _StoryMarkFilter.all => 'All',
                                            _StoryMarkFilter.favorites =>
                                              'Favorites',
                                            _StoryMarkFilter.read => 'Read',
                                            _StoryMarkFilter.watchLater =>
                                              'Watch Later',
                                          }),
                                          selected: _markFilter == filter,
                                          onSelected: (_) => setState(
                                            () => _markFilter = filter,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ValueListenableBuilder<bool>(
                        valueListenable: context
                            .read<Settings>()
                            .hideNsfwPublished,
                        builder: (context, hideNsfw, _) =>
                            FutureBuilder<
                              ({
                                List<_StoryTileData> stories,
                                List<CreatorComic> comics,
                                List<StudioCharacter> characters,
                                List<LoreEntry> lore,
                              })
                            >(
                              future: _storiesFuture,
                              builder: (context, snapshot) {
                                if (snapshot.connectionState ==
                                    ConnectionState.waiting) {
                                  return const Center(
                                    child: HexagonalLoadingIndicator(),
                                  );
                                }
                                if (snapshot.hasError) {
                                  return IconMessage(
                                    icon: Icon(Icons.warning_amber),
                                    title: Text(
                                      context.tr('Failed to load stories'),
                                    ),
                                  );
                                }
                                final List<_StoryTileData> all =
                                    snapshot.data?.stories ?? const [];
                                final List<CreatorComic> comics =
                                    _markFilter == _StoryMarkFilter.all
                                    ? const []
                                    : (snapshot.data?.comics ?? const [])
                                          .where(
                                            (comic) =>
                                                !(hideNsfw && comic.nsfw) &&
                                                switch (_markFilter) {
                                                  _StoryMarkFilter.favorites =>
                                                    comic.liked,
                                                  _StoryMarkFilter.read =>
                                                    comic.read,
                                                  _StoryMarkFilter.watchLater =>
                                                    comic.watchLater,
                                                  _StoryMarkFilter.all => false,
                                                } &&
                                                (_query.trim().isEmpty ||
                                                    comic.title
                                                        .toLowerCase()
                                                        .contains(
                                                          _query
                                                              .trim()
                                                              .toLowerCase(),
                                                        )),
                                          )
                                          .toList();
                                final List<_StoryTileData> stories = all
                                    .where(
                                      (tile) => _matches(tile.story, hideNsfw),
                                    )
                                    .where(
                                      (tile) => switch (_markFilter) {
                                        _StoryMarkFilter.all => true,
                                        _StoryMarkFilter.favorites =>
                                          tile.mark?.favorite ?? false,
                                        _StoryMarkFilter.read =>
                                          tile.mark?.read ?? false,
                                        _StoryMarkFilter.watchLater =>
                                          tile.mark?.watchLater ?? false,
                                      },
                                    )
                                    .toList();
                                final List<StudioCharacter> characters =
                                    _markFilter != _StoryMarkFilter.favorites
                                    ? const []
                                    : (snapshot.data?.characters ?? const [])
                                          .where(
                                            (character) =>
                                                !(hideNsfw &&
                                                    character.isNsfw) &&
                                                (_query.trim().isEmpty ||
                                                    character.name
                                                        .toLowerCase()
                                                        .contains(
                                                          _query
                                                              .trim()
                                                              .toLowerCase(),
                                                        )),
                                          )
                                          .toList();
                                final List<LoreEntry> lore =
                                    _markFilter != _StoryMarkFilter.favorites
                                    ? const []
                                    : (snapshot.data?.lore ?? const [])
                                          .where(
                                            (entry) =>
                                                _query.trim().isEmpty ||
                                                entry.title
                                                    .toLowerCase()
                                                    .contains(
                                                      _query
                                                          .trim()
                                                          .toLowerCase(),
                                                    ),
                                          )
                                          .toList();
                                if (stories.isEmpty &&
                                    comics.isEmpty &&
                                    characters.isEmpty &&
                                    lore.isEmpty) {
                                  return Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(32),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.menu_book, size: 48),
                                          const SizedBox(height: 16),
                                          Text(
                                            all.isEmpty
                                                ? 'No stories yet'
                                                : 'No stories match',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.titleLarge,
                                            textAlign: TextAlign.center,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            all.isEmpty
                                                ? 'Write a story, or import a '
                                                      'fanfic from Fimfiction, '
                                                      'DeviantArt or SoFurry.'
                                                : 'Try a different search or '
                                                      'filter.',
                                            textAlign: TextAlign.center,
                                          ),
                                          if (all.isEmpty) ...[
                                            const SizedBox(height: 16),
                                            FilledButton.icon(
                                              onPressed: _showAddMenu,
                                              icon: const Icon(Icons.add),
                                              label: Text(context.tr('Add')),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }
                                return ListView(
                                  padding: LimitedWidthLayout.of(
                                    context,
                                  ).padding.add(defaultActionListPadding),
                                  children: [
                                    if (characters.isNotEmpty) ...[
                                      Text(
                                        context.tr('Characters'),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 8),
                                      GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        gridDelegate:
                                            const SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: 2,
                                              mainAxisSpacing: 8,
                                              crossAxisSpacing: 8,
                                              childAspectRatio: 1 / 1.2,
                                            ),
                                        itemCount: characters.length,
                                        itemBuilder: (context, index) =>
                                            CharacterPostTile(
                                              character: characters[index],
                                              repository: _repository,
                                            ),
                                      ),
                                      const SizedBox(height: 16),
                                    ],
                                    if (comics.isNotEmpty) ...[
                                      Text(
                                        context.tr('Comics'),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 8),
                                      GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        gridDelegate:
                                            const SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: 2,
                                              mainAxisSpacing: 8,
                                              crossAxisSpacing: 8,
                                              childAspectRatio: 1 / 1.2,
                                            ),
                                        itemCount: comics.length,
                                        itemBuilder: (context, index) =>
                                            _MarkedComicTile(
                                              comic: comics[index],
                                            ),
                                      ),
                                      const SizedBox(height: 16),
                                    ],
                                    if (lore.isNotEmpty) ...[
                                      Text(
                                        'Lore / Wiki',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleMedium,
                                      ),
                                      const SizedBox(height: 8),
                                      GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        gridDelegate:
                                            const SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: 2,
                                              mainAxisSpacing: 8,
                                              crossAxisSpacing: 8,
                                              childAspectRatio: 1 / 1.2,
                                            ),
                                        itemCount: lore.length,
                                        itemBuilder: (context, index) =>
                                            LorePostTile(entry: lore[index]),
                                      ),
                                      const SizedBox(height: 16),
                                    ],
                                    // §579 Writings: post tiles in
                                    // a grid, never a list of
                                    // full-width cards.
                                    if (stories.isNotEmpty)
                                      GridView.builder(
                                        shrinkWrap: true,
                                        physics:
                                            const NeverScrollableScrollPhysics(),
                                        gridDelegate:
                                            const SliverGridDelegateWithFixedCrossAxisCount(
                                              crossAxisCount: 2,
                                              mainAxisSpacing: 8,
                                              crossAxisSpacing: 8,
                                              childAspectRatio: 1 / 1.2,
                                            ),
                                        itemCount: stories.length,
                                        itemBuilder: (context, index) =>
                                            StoryCard(
                                              story: stories[index].story,
                                              tile: true,
                                              onTap: () => _openDetail(
                                                stories[index].story,
                                              ),
                                            ),
                                      ),
                                  ],
                                );
                              },
                            ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// §243/§598 one marked Fiction comic in Favorites/Read/
/// Watch Later: the shared comic tile (correct post design
/// + options), tap opens the reader.
class _MarkedComicTile extends StatelessWidget {
  const _MarkedComicTile({required this.comic});

  final CreatorComic comic;

  @override
  Widget build(BuildContext context) =>
      CreatorComicTile(comic: comic, scope: 'fiction');
}

/// §537: story options menu (Watch Later / read / NSFW /
/// folder / Share / Export / browser), shared by the
/// Stories card ("+") and the Fiction Home story tile
/// (white ⋮ in the strip — Home had no options button).
class StoryOptionsButton extends StatefulWidget {
  const StoryOptionsButton({
    super.key,
    required this.story,
    this.icon = Icons.more_vert,
    this.color,
  });

  final CharacterStory story;
  final IconData icon;
  final Color? color;

  @override
  State<StoryOptionsButton> createState() => _StoryOptionsButtonState();
}

class _StoryOptionsButtonState extends State<StoryOptionsButton> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late final StudioRepository _marks = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  FeedMark? _mark;

  String get _key => 'story:${widget.story.id ?? 0}';

  @override
  void initState() {
    super.initState();
    _loadMark();
  }

  Future<void> _loadMark() async {
    if (widget.story.id == null) return;
    final FeedMark? mark = await _marks.getFeedMark(_key);
    if (mounted) setState(() => _mark = mark);
  }

  Future<void> _setMarkFields({
    bool? watchLater,
    bool? read,
    bool? nsfw,
  }) async {
    await _marks.setFeedMarkFields(
      _key,
      watchLater: watchLater,
      read: read,
      nsfw: nsfw,
      title: widget.story.title,
    );
    await _loadMark();
  }

  @override
  Widget build(BuildContext context) {
    final FeedMark? mark = _mark;
    return PopupMenuButton<String>(
      icon: Icon(widget.icon, color: widget.color),
      tooltip: context.tr('Story options'),
      padding: const EdgeInsets.all(6),
      onSelected: (choice) async {
        switch (choice) {
          case 'watch_later':
            await _setMarkFields(watchLater: !(mark?.watchLater ?? false));
          case 'read':
            await _setMarkFields(read: !(mark?.read ?? false));
          case 'nsfw':
            final bool next = !(mark?.nsfw ?? false);
            await _setMarkFields(nsfw: next);
            if (widget.story.id != null) {
              await ContentMarks.instance.setElementNsfw(
                'story:${widget.story.id}',
                next,
              );
            }
          case 'folder':
            if (widget.story.id != null) {
              await moveSectionItemToFolder(
                context,
                section: 'stories',
                label: context.tr('Stories'),
                itemId: '${widget.story.id}',
              );
            }
          case 'unfolder':
            if (widget.story.id != null) {
              await removeSectionItemFromFolder(
                section: 'stories',
                itemId: '${widget.story.id}',
              );
            }
          case 'share':
          case 'export':
            final List<CharacterChapter> chapters = widget.story.id == null
                ? const []
                : await _repository.chaptersForStory(widget.story.id!);
            if (!context.mounted) return;
            final StudioRepository studio = StudioRepository(
              database: context.read<AppStorage>().sqlite,
            );
            final List<String> images = [];
            for (final String image in characterStoryExportImages(
              widget.story,
              chapters,
            )) {
              if (image.startsWith('http')) {
                images.add(image);
              } else {
                final file = await studio.localBlockImageFile(image);
                images.add(file?.path ?? image);
              }
            }
            if (!context.mounted) return;
            await Share.chooseDocument(
              context,
              export: choice == 'export',
              title: widget.story.title,
              subtitle: widget.story.author,
              url: shareableOriginalUrl(widget.story.sourceUrl),
              body: characterStoryExportBody(widget.story, chapters),
              tags: widget.story.tags,
              imageUrls: images,
            );
          case 'browser':
            final String? link = widget.story.sourceUrl;
            if (link != null) launch(link);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: 'watch_later',
          child: ListTile(
            leading: Icon(
              (mark?.watchLater ?? false)
                  ? Icons.check
                  : Icons.watch_later_outlined,
            ),
            title: Text(
              (mark?.watchLater ?? false)
                  ? 'Remove from Watch Later'
                  : 'Watch Later',
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem<String>(
          value: 'read',
          child: ListTile(
            leading: Icon(
              (mark?.read ?? false)
                  ? Icons.remove_circle_outline
                  : Icons.mark_email_read_outlined,
            ),
            title: Text(
              (mark?.read ?? false) ? 'Mark as unread' : 'Mark as read',
            ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem<String>(
          value: 'nsfw',
          child: ListTile(
            leading: const Icon(Icons.visibility_off_outlined),
            title: Text((mark?.nsfw ?? false) ? 'Unmark NSFW' : 'Mark NSFW'),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem<String>(
          value: 'folder',
          child: ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(context.tr('Move to…')),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem<String>(
          value: 'unfolder',
          child: ListTile(
            leading: const Icon(Icons.folder_off_outlined),
            title: Text(context.tr('Remove from folder')),
            contentPadding: EdgeInsets.zero,
          ),
        ),
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
        if (widget.story.sourceUrl != null)
          PopupMenuItem<String>(
            value: 'browser',
            child: ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: Text(context.tr('Open in browser')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }
}

/// One story as a card: the cover header when it has one,
/// title with its status chips, synopsis, tags, modification
/// date and chapter/cast counts. Shared by the stories list
/// and the Feeds stream — one card, so a story looks the same
/// in both. Tapping opens the story detail unless [onTap] is
/// given.
class StoryCard extends StatefulWidget {
  const StoryCard({
    super.key,
    required this.story,
    this.onTap,
    this.tile = false,
  });

  final CharacterStory story;

  final VoidCallback? onTap;

  /// §579: post-tile design (cover fills, translucent
  /// strip, bubble icon) for the Writings grid; the Feeds
  /// stream keeps the Card with the same strip (§577).
  final bool tile;

  @override
  State<StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends State<StoryCard> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  late final StudioRepository _marks = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  FeedMark? _mark;
  bool _markLoaded = false;

  String get _key => 'story:${widget.story.id ?? 0}';

  @override
  void initState() {
    super.initState();
    // §654: Home/detail like changes refresh this card.
    StudioRepository.version.addListener(_loadMark);
    _loadMark();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_loadMark);
    super.dispose();
  }

  Future<void> _loadMark() async {
    if (widget.story.id == null) return;
    final FeedMark? mark = await _marks.getFeedMark(_key);
    if (!mounted) return;
    setState(() {
      _mark = mark;
      _markLoaded = true;
    });
  }

  Future<void> _setMarkFields({
    bool? favorite,
    bool? watchLater,
    bool? read,
    bool? nsfw,
  }) async {
    await _marks.setFeedMarkFields(
      _key,
      favorite: favorite,
      watchLater: watchLater,
      read: read,
      nsfw: nsfw,
      title: widget.story.title,
    );
    await _loadMark();
  }

  /// The journal card buttons (like + the "+" menu), without
  /// Download: a story's content is already stored locally.
  Widget _markButtons(BuildContext context) {
    final FeedMark? mark = _mark;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: Icon(
            (mark?.favorite ?? false) ? Icons.favorite : Icons.favorite_border,
            color: (mark?.favorite ?? false)
                ? Theme.of(context).colorScheme.error
                : Colors.white,
          ),
          tooltip: (mark?.favorite ?? false) ? 'Unlike' : 'Like',
          onPressed: !_markLoaded
              ? null
              : () => _setMarkFields(favorite: !(mark?.favorite ?? false)),
        ),
        StoryOptionsButton(
          story: widget.story,
          icon: Icons.add,
          color: Colors.white,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final CharacterStory story = widget.story;
    if (widget.tile) {
      return ElementTile(
        cover: story.cover == null
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Center(child: Icon(Icons.menu_book, size: 40)),
              )
            : CoverImage(image: story.cover!, interactive: false),
        title: story.title,
        subtitle: [
          story.kind.label,
          if (story.finished) 'Finished',
          if (story.nsfw) 'NSFW',
          if (story.author != null) 'by ${story.author}',
          if (story.synopsis.isNotEmpty) story.synopsis,
        ].join(' • '),
        sectionIcon: Icons.menu_book,
        liked: _mark?.favorite ?? false,
        onLike: !_markLoaded
            ? null
            : () => _setMarkFields(favorite: !(_mark?.favorite ?? false)),
        menuWidget: StoryOptionsButton(story: story, color: Colors.white),
        onTap:
            widget.onTap ??
            () {
              if (story.id == null) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => StoryDetailPage(storyId: story.id!),
                ),
              );
            },
      );
    }
    // §596 sweep: story stream card = cover/fallback +
    // translucent box with all info and like/+ inside,
    // like Feeds/Journals/Notes — no solid block below.
    Widget tagChip(String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap:
            widget.onTap ??
            () {
              if (story.id == null) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => StoryDetailPage(storyId: story.id!),
                ),
              );
            },
        child: Stack(
          children: [
            AspectRatio(
              aspectRatio: 4 / 3,
              child: story.cover == null
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Center(
                        child: Icon(Icons.menu_book, size: 40),
                      ),
                    )
                  : CoverImage(image: story.cover!, interactive: false),
            ),
            const Positioned(
              top: 4,
              right: 4,
              child: CornerBubbleIcon(icon: Icons.menu_book),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TranslucentCoverStrip(
                title: story.title,
                subtitle: story.kind.label,
                trailing: IconTheme(
                  data: const IconThemeData(color: Colors.white),
                  child: _markButtons(context),
                ),
                details: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          tagChip(
                            story.finished
                                ? context.tr('Finished')
                                : context.tr('Unfinished'),
                          ),
                          if (story.nsfw) tagChip('NSFW'),
                          for (final String tag in story.tags) tagChip(tag),
                        ],
                      ),
                      if (story.author != null || story.rating != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (story.author != null) 'by ${story.author}',
                            if (story.rating != null) story.rating!,
                            if (story.source != null)
                              fanficSourceLabel(story.source),
                          ].join(' \u2022 '),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                      if (story.synopsis.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          story.synopsis,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 4),
                      FutureBuilder<List<CharacterChapter>>(
                        future: story.id == null
                            ? Future.value(const <CharacterChapter>[])
                            : _repository.chaptersForStory(story.id!),
                        builder: (context, chaptersSnapshot) {
                          final int chapters =
                              chaptersSnapshot.data?.length ?? 0;
                          return FutureBuilder<List<StudioCharacter>>(
                            future: story.id == null
                                ? Future.value(const <StudioCharacter>[])
                                : _repository.storyCast(story.id!),
                            builder: (context, castSnapshot) {
                              final int cast = castSnapshot.data?.length ?? 0;
                              return Text(
                                '$chapters ${chapters == 1 ? 'chapter' : 'chapters'}'
                                ' \u2022 $cast in cast'
                                ' \u2022 ${DateFormatting.named(story.updatedAt)}',
                                style: const TextStyle(fontSize: 12),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StoryDetailPage extends StatefulWidget {
  const StoryDetailPage({super.key, required this.storyId});

  final int storyId;

  @override
  State<StoryDetailPage> createState() => _StoryDetailPageState();
}

class _StoryDetailPageState extends State<StoryDetailPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<CharacterStory?> _storyFuture = _repository.getStory(
    widget.storyId,
  );

  late Future<List<CharacterChapter>> _chaptersFuture = _repository
      .chaptersForStory(widget.storyId);

  late Future<List<StudioCharacter>> _castFuture = _repository.storyCast(
    widget.storyId,
  );

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _storyFuture = _repository.getStory(widget.storyId);
      _chaptersFuture = _repository.chaptersForStory(widget.storyId);
      _castFuture = _repository.storyCast(widget.storyId);
    });
  }

  Future<void> _editStory(CharacterStory story) async {
    final CharacterStory? saved = await showStoryEditDialog(
      context,
      story: story,
    );
    if (saved == null) return;
    await _repository.updateStory(saved);
  }

  Future<void> _confirmDelete(CharacterStory story) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${story.title}"?'),
        content: Text(
          context.tr(
            'This deletes the story, its chapters and its cast. This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteStory(story.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _openChapterReader(CharacterChapter chapter) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChapterReaderPage(storyId: widget.storyId, chapterId: chapter.id!),
      ),
    );
  }

  Future<void> _openChapterEditor([CharacterChapter? chapter]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            ChapterEditorPage(storyId: widget.storyId, chapter: chapter),
      ),
    );
  }

  Future<void> _confirmDeleteChapter(CharacterChapter chapter) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${chapter.title}"?'),
        content: Text(context.tr('This cannot be undone.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteChapter(chapter.id!);
    }
  }

  Future<void> _addToCast() async {
    final CharacterStory? story = await _storyFuture;
    final List<StudioCharacter> characters = await _repository.all();
    // A fan fic casts mainstream characters too; a plain
    // story casts only the user's own characters.
    final List<StudioCharacter> available = story != null && story.isFanfic
        ? characters
        : characters
              .where((character) => character.type != CharacterType.mainstream)
              .toList();
    final List<StudioCharacter> cast = await _castFuture;
    final Set<int> castIds = {
      for (final StudioCharacter c in cast)
        if (c.id != null) c.id!,
    };
    if (!mounted) return;
    final int? picked = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Add to cast')),
        content: SizedBox(
          width: double.maxFinite,
          child: available.isEmpty
              ? Text(
                  context.tr(
                    'No characters yet — add one in the Characters gallery first.',
                  ),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (story != null && story.isFanfic)
                      Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          context.tr(
                            'A fan fic — mainstream characters can join the cast too.',
                          ),
                        ),
                      ),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: available.length,
                        itemBuilder: (context, index) {
                          final StudioCharacter character = available[index];
                          final bool inCast =
                              character.id != null &&
                              castIds.contains(character.id);
                          return ListTile(
                            leading: CharacterAvatar(
                              character: character,
                              repository: _repository,
                            ),
                            title: Text(character.name),
                            subtitle: Text(characterPickerSubtitle(character)),
                            trailing: inCast
                                ? const Icon(Icons.check)
                                : const Icon(Icons.add),
                            enabled: !inCast,
                            onTap: inCast
                                ? null
                                : () => Navigator.of(context).pop(character.id),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Close')),
          ),
        ],
      ),
    );
    if (picked != null) {
      await _repository.addToCast(widget.storyId, picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<CharacterStory?>(
      future: _storyFuture,
      builder: (context, snapshot) {
        final CharacterStory? story = snapshot.data;
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(story?.title ?? 'Story'),
              actions: [
                // §654: same shared like as section/Home.
                if (story?.id != null)
                  FictionLikeButton(
                    markKey: storyMarkKey(story!.id!),
                    title: story.title,
                  ),
                if (story != null)
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: context.tr('Edit story'),
                    onPressed: () => _editStory(story),
                  ),
                if (story != null)
                  IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: context.tr('Delete story'),
                    onPressed: () => _confirmDelete(story),
                  ),
              ],
            ),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.waiting => const Center(
              child: HexagonalLoadingIndicator(),
            ),
            _ when snapshot.hasError => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Failed to load story')),
            ),
            _ when story == null => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Story not found')),
            ),
            _ => _body(story),
          },
        );
      },
    );
  }

  Widget _body(CharacterStory story) {
    return LimitedWidthLayout.builder(
      builder: (context) => ListView(
        padding: LimitedWidthLayout.of(
          context,
        ).padding.add(defaultActionListPadding),
        children: [
          if (story.cover != null) ...[
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Card(
                clipBehavior: Clip.antiAlias,
                margin: EdgeInsets.zero,
                child: CoverImage(image: story.cover!),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(label: Text(story.finished ? 'Finished' : 'Unfinished')),
              Chip(label: Text(story.kind.label)),
              if (story.nsfw) const Chip(label: Text('NSFW')),
              if (story.rating != null) Chip(label: Text(story.rating!)),
              if (story.source != null)
                Chip(label: Text(fanficSourceLabel(story.source))),
              if (story.wordCount != null)
                Chip(label: Text('${story.wordCount} words')),
            ],
          ),
          if (story.author != null) ...[
            const SizedBox(height: 8),
            Text('by ${story.author}'),
          ],
          if (story.isImportedFanfic) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (story.source != epubSource && story.source != pdfSource)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        updateFanficWithFeedback(context, _repository, story),
                    icon: const Icon(Icons.refresh),
                    label: Text(context.tr('Update fanfic')),
                  ),
                if (story.sourceUrl != null &&
                    (story.source == epubSource || story.source == pdfSource))
                  OutlinedButton.icon(
                    onPressed: () => openStoredBook(context, story.sourceUrl!),
                    icon: const Icon(Icons.open_in_new),
                    label: Text(
                      story.source == pdfSource ? 'Open PDF' : 'Open EPUB file',
                    ),
                  )
                else if (story.sourceUrl != null)
                  OutlinedButton.icon(
                    onPressed: () => launch(story.sourceUrl!),
                    icon: const Icon(Icons.open_in_browser),
                    label: Text('Open on ${fanficSourceLabel(story.source)}'),
                  ),
              ],
            ),
          ],
          if (story.synopsis.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(story.synopsis),
          ],
          if (story.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final String tag in story.tags)
                  Chip(label: Text(tag), visualDensity: VisualDensity.compact),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Updated ${DateFormatting.named(story.updatedAt)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Chapters'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (story.source == mlpFictionsSource) ...[
                FilledButton.tonalIcon(
                  onPressed: () => downloadMlpFictionsEpubWithFeedback(
                    context,
                    _repository,
                    story,
                  ),
                  icon: const Icon(Icons.download),
                  label: Text(context.tr('Download EPUB')),
                ),
                const SizedBox(width: 8),
              ],
              FilledButton.tonalIcon(
                onPressed: () => _openChapterEditor(),
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add chapter')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<CharacterChapter>>(
            future: _chaptersFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              final List<CharacterChapter> chapters = snapshot.data ?? [];
              if (chapters.isEmpty) {
                return Card(
                  child: ListTile(
                    title: Text(context.tr('No chapters yet')),
                    subtitle: Text(
                      context.tr('Add the first chapter to start writing.'),
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  for (final CharacterChapter chapter in chapters)
                    Card(
                      child: ListTile(
                        leading: chapter.cover != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: CoverImage(image: chapter.cover!),
                                ),
                              )
                            : CircleAvatar(
                                child: Text('${chapters.indexOf(chapter) + 1}'),
                              ),
                        title: Text(chapter.title),
                        subtitle: chapter.body.isNotEmpty
                            ? Text(
                                chapter.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward),
                              tooltip: context.tr('Move up'),
                              onPressed: chapters.indexOf(chapter) == 0
                                  ? null
                                  : () => _repository.moveChapter(
                                      chapter,
                                      up: true,
                                    ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.arrow_downward),
                              tooltip: context.tr('Move down'),
                              onPressed:
                                  chapters.indexOf(chapter) ==
                                      chapters.length - 1
                                  ? null
                                  : () => _repository.moveChapter(
                                      chapter,
                                      up: false,
                                    ),
                            ),
                            PopupMenuButton<String>(
                              tooltip: context.tr('Chapter actions'),
                              onSelected: (action) {
                                switch (action) {
                                  case 'read':
                                    _openChapterReader(chapter);
                                  case 'edit':
                                    _openChapterEditor(chapter);
                                  case 'delete':
                                    _confirmDeleteChapter(chapter);
                                }
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(
                                  value: 'read',
                                  child: Text(context.tr('Read')),
                                ),
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text(context.tr('Edit')),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(context.tr('Delete')),
                                ),
                              ],
                            ),
                          ],
                        ),
                        onTap: () => _openChapterReader(chapter),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('Cast'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _addToCast,
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add to cast')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<StudioCharacter>>(
            future: _castFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              final List<StudioCharacter> cast = snapshot.data ?? [];
              if (cast.isEmpty) {
                return Card(
                  child: ListTile(
                    title: Text(context.tr('No cast yet')),
                    subtitle: Text(
                      context.tr(
                        'Pick the characters that appear in this story.',
                      ),
                    ),
                  ),
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final StudioCharacter character in cast)
                    InputChip(
                      label: Text(character.name),
                      avatar: const Icon(Icons.pets, size: 16),
                      onDeleted: () => _repository.removeFromCast(
                        widget.storyId,
                        character.id!,
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          AttachmentSection(
            ownerKind: AttachmentOwner.story,
            ownerId: '${widget.storyId}',
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

/// The "Add a story" / "Edit story" dialog, shared by the
/// stories list and the story detail — one dialog, so the
/// Story / Fan Fic choice lives in the CREATE dialog itself,
/// not only in edit/detail. Returns the saved story, or null
/// when the user cancels or leaves the title empty.
Future<CharacterStory?> showStoryEditDialog(
  BuildContext context, {
  CharacterStory? story,
  CharacterStoryKind? initialKind,
}) => showDialog<CharacterStory>(
  context: context,
  builder: (context) =>
      _StoryEditDialog(story: story, initialKind: initialKind),
);

/// §1083: the story dialog as a real editor state, so it
/// carries the shared draft/autosave + preview system like
/// journal/lore/chapters/characters.
class _StoryEditDialog extends StatefulWidget {
  const _StoryEditDialog({this.story, this.initialKind});

  final CharacterStory? story;
  final CharacterStoryKind? initialKind;

  @override
  State<_StoryEditDialog> createState() => _StoryEditDialogState();
}

class _StoryEditDialogState extends State<_StoryEditDialog>
    with WidgetsBindingObserver, EditorDraftMixin<_StoryEditDialog> {
  late final TextEditingController _titleController = TextEditingController(
    text: widget.story?.title ?? '',
  );
  late final TextEditingController _synopsisController = TextEditingController(
    text: widget.story?.synopsis ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.story?.tags ?? const []).join(' '),
  );
  late bool _finished = widget.story?.finished ?? false;
  late bool _nsfw = widget.story?.nsfw ?? false;
  late CharacterStoryKind _kind =
      widget.story?.kind ?? widget.initialKind ?? CharacterStoryKind.story;
  late NoteImage? _cover = widget.story?.cover;
  late FeedCategory _category = widget.story?.category ?? FeedCategory.general;

  @override
  String get draftKey => widget.story?.id != null
      ? 'editor_draft_1083_story_edit_${widget.story!.id}'
      : 'editor_draft_1083_story_new';

  @override
  bool get draftIsNew => widget.story == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'title': _titleController.text,
    'synopsis': _synopsisController.text,
    'tags': _tagsController.text,
    'finished': _finished,
    'nsfw': _nsfw,
    'kind': _kind.name,
    'cover': _cover?.toJson(),
    'category': _category.name,
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    _titleController.text = json['title'] as String? ?? '';
    _synopsisController.text = json['synopsis'] as String? ?? '';
    _tagsController.text = json['tags'] as String? ?? '';
    setState(() {
      _finished = json['finished'] as bool? ?? false;
      _nsfw = json['nsfw'] as bool? ?? false;
      _kind = CharacterStoryKind.fromName(json['kind'] as String?);
      final Object? cover = json['cover'];
      _cover = cover is Map
          ? NoteImage.fromJson(cover.map((k, v) => MapEntry('$k', v)))
          : null;
      _category = FeedCategory.fromName(json['category'] as String?);
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      (json['title'] as String? ?? '').trim().isEmpty &&
      (json['synopsis'] as String? ?? '').trim().isEmpty &&
      (json['tags'] as String? ?? '').trim().isEmpty &&
      json['cover'] == null;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers([
      _titleController,
      _synopsisController,
      _tagsController,
    ]);
  }

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    _synopsisController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  CharacterStory _currentStory() {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in _tagsController.text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    final CharacterStory? story = widget.story;
    return CharacterStory(
      id: story?.id,
      title: _titleController.text.trim().isEmpty
          ? context.tr('Story')
          : _titleController.text.trim(),
      synopsis: _synopsisController.text.trim(),
      finished: _finished,
      nsfw: _nsfw,
      kind: _kind,
      cover: _cover,
      tags: tags,
      category: _category,
      // Imported-fanfic metadata survives an edit (see save).
      author: story?.author,
      authorUrl: story?.authorUrl,
      source: story?.source,
      sourceUrl: story?.sourceUrl,
      externalId: story?.externalId,
      rating: story?.rating,
      wordCount: story?.wordCount,
      createdAt: story?.createdAt,
      updatedAt: story?.updatedAt,
    );
  }

  Future<void> _save() async {
    if (_titleController.text.trim().isEmpty) return;
    final CharacterStory saved = _currentStory();
    await finishDraft();
    if (mounted) Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final bool wide =
        MediaQuery.sizeOf(context).width >= 900 &&
        MediaQuery.sizeOf(context).shortestSide >= 600;
    final Widget form = SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draftSavedAt != null) ...[
            draftBanner(context),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Title *',
              border: OutlineInputBorder(),
            ),
            autofocus: widget.story == null,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _synopsisController,
            decoration: const InputDecoration(
              labelText: 'Synopsis',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          CoverImageField(
            cover: _cover,
            onChanged: (value) {
              setState(() => _cover = value);
              scheduleDraftAutosave();
            },
          ),
          const SizedBox(height: 16),
          TagInput(controller: _tagsController, labelText: 'Tags'),
          const SizedBox(height: 16),
          FeedCategoryDropdown(
            value: _category,
            labelText: 'Feed category',
            outlined: true,
            onChanged: (value) {
              setState(() => _category = value);
              scheduleDraftAutosave();
            },
          ),
          const SizedBox(height: 16),
          Text(
            context.tr('Kind'),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          SegmentedButton<CharacterStoryKind>(
            segments: [
              for (final CharacterStoryKind value in CharacterStoryKind.values)
                ButtonSegment(value: value, label: Text(value.label)),
            ],
            selected: {_kind},
            onSelectionChanged: (Set<CharacterStoryKind> value) {
              setState(() => _kind = value.single);
              scheduleDraftAutosave();
            },
          ),
          if (_kind == CharacterStoryKind.fanfic)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                context.tr('A fan fic can cast mainstream characters too.'),
              ),
            ),
          SwitchListTile(
            title: Text(context.tr('Finished')),
            value: _finished,
            onChanged: (value) {
              setState(() => _finished = value);
              scheduleDraftAutosave();
            },
          ),
          SwitchListTile(
            title: const Text('NSFW'),
            value: _nsfw,
            onChanged: (value) {
              setState(() => _nsfw = value);
              scheduleDraftAutosave();
            },
          ),
        ],
      ),
    );
    return AlertDialog(
      title: Text(widget.story == null ? 'Add a story' : 'Edit story'),
      content: wide
          ? SizedBox(
              width: 900,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: form),
                  const SizedBox(width: 24),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.tr('Preview'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          StoryCard(story: _currentStory(), onTap: () {}),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          : form,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}

/// The chapter editor: a title plus the shared text/block
/// engine (see [BlockEditor]) — the same ordered-elements
/// editor as Journals, with text, image, character, post,
/// reference and Context blocks (a Context block links to a
/// Lore / Wiki entry). The chapter's order is managed from
/// the story detail (move up / down) — a new chapter is
/// appended at the end of the story.
class ChapterEditorPage extends StatefulWidget {
  const ChapterEditorPage({super.key, required this.storyId, this.chapter});

  final int storyId;

  final CharacterChapter? chapter;

  @override
  State<ChapterEditorPage> createState() => _ChapterEditorPageState();
}

class _ChapterEditorPageState extends State<ChapterEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<ChapterEditorPage> {
  @override
  String get draftKey => widget.chapter?.id != null
      ? 'editor_draft_1083_chapter_edit_${widget.chapter!.id}'
      : 'editor_draft_1083_chapter_new_${widget.storyId}';

  @override
  bool get draftIsNew => widget.chapter == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'title': _titleController.text,
    'blocks': journalBlocksToJson(_blocks),
    'cover': _cover?.toJson(),
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    _titleController.text = json['title'] as String? ?? '';
    setState(() {
      _blocks = journalBlocksFromJson(json['blocks'] as String?);
      final Object? cover = json['cover'];
      _cover = cover is Map
          ? NoteImage.fromJson(cover.map((k, v) => MapEntry('$k', v)))
          : null;
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      (json['title'] as String? ?? '').trim().isEmpty &&
      journalBlocksFromJson(
        json['blocks'] as String?,
      ).every((b) => b.text.trim().isEmpty) &&
      json['cover'] == null;

  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.chapter?.title ?? '',
  );

  /// The chapter's content as ordered blocks. A body-only
  /// chapter (written before schema v22) starts as one text
  /// block from its body (see [CharacterChapter.displayBlocks]);
  /// the editor owns the list after construction and reports
  /// every change through `onChanged` (see [BlockEditor]).
  late List<JournalBlock> _blocks = List.of(
    widget.chapter?.displayBlocks ?? const [],
  );

  /// The chapter's cover image, picked in this editor.
  late NoteImage? _cover = widget.chapter?.cover;

  bool _saving = false;

  String? _formError;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers([_titleController]);
  }

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the chapter a title.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      // The plain body stays in sync with the text blocks, so
      // old readers and the chapter list keep working (the
      // repository does the same sync on write).
      final String body = _blocks
          .where((block) => block.type == JournalBlockType.text)
          .map((block) => block.text)
          .join('\n\n');
      final CharacterChapter chapter = CharacterChapter(
        id: widget.chapter?.id,
        storyId: widget.storyId,
        title: title,
        body: body,
        blocks: _blocks,
        position: widget.chapter?.position ?? 0,
        cover: _cover,
        externalId: widget.chapter?.externalId,
        sourceUrl: widget.chapter?.sourceUrl,
        // Keep the original dates: building a fresh chapter
        // without them wrote created_at as the epoch (1970)
        // on every edit. updateChapter still bumps updated_at
        // to now, and touchStory resurfaces the story.
        createdAt: widget.chapter?.createdAt,
        updatedAt: widget.chapter?.updatedAt,
      );
      if (chapter.id == null) {
        await _repository.insertChapter(chapter);
      } else {
        await _repository.updateChapter(chapter);
      }
      await finishDraft();
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the chapter: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final CharacterChapter? chapter = widget.chapter;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            chapter == null
                ? 'New chapter'
                : 'Chapter ${chapter.position + 1}: ${chapter.title}',
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: context.tr('Save chapter'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      body: EditorPreviewLayout(
        preview: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_cover != null) ...[
              SizedBox(height: 220, child: CoverImage(image: _cover!)),
              const SizedBox(height: 16),
            ],
            Text(
              _titleController.text.trim().isEmpty
                  ? context.tr('Chapter')
                  : _titleController.text.trim(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            BlockListView(
              blocks: _blocks,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
            ),
          ],
        ),
        form: LimitedWidthLayout.builder(
          builder: (context) => ListView(
            padding: LimitedWidthLayout.of(
              context,
            ).padding.add(defaultActionListPadding),
            children: [
              if (draftSavedAt != null) ...[
                draftBanner(context, saving: _saving),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Title *',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              CoverImageField(
                cover: _cover,
                onChanged: (value) {
                  setState(() => _cover = value);
                  scheduleDraftAutosave();
                },
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              BlockEditor(
                key: ValueKey(draftBlocksEpoch),
                initialBlocks: _blocks,
                onChanged: (blocks) {
                  setState(() => _blocks = blocks);
                  scheduleDraftAutosave();
                },
                enabled: !_saving,
              ),
              if (_formError != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('• $_formError'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
