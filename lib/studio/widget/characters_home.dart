import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §650: Fiction character like mark, same FeedMark store
/// as story likes (`story:<id>`), so Favourites can list
/// liked characters beside stories and comics.
String characterMarkKey(int characterId) => 'character:$characterId';

/// §650: heart for one Fiction character — outline until
/// liked, filled when liked, persisted in the FeedMark
/// store and refreshed live wherever it shows (Home,
/// sections, detail, Favourites).
class CharacterLikeButton extends StatefulWidget {
  const CharacterLikeButton({
    super.key,
    required this.characterId,
    this.compact = false,
  });

  final int characterId;
  final bool compact;

  @override
  State<CharacterLikeButton> createState() => _CharacterLikeButtonState();
}

class _CharacterLikeButtonState extends State<CharacterLikeButton> {
  StudioRepository? _marks;
  bool _liked = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    try {
      _marks = StudioRepository(database: context.read<AppStorage>().sqlite);
    } on Object {
      _marks = null;
    }
    StudioRepository.version.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final StudioRepository? marks = _marks;
    if (marks == null) return;
    final FeedMark? mark = await marks.getFeedMark(
      characterMarkKey(widget.characterId),
    );
    if (mounted) setState(() => _liked = mark?.favorite ?? false);
  }

  Future<void> _toggle() async {
    final StudioRepository? marks = _marks;
    if (marks == null || _busy) return;
    final bool liked = !_liked;
    setState(() {
      _liked = liked;
      _busy = true;
    });
    try {
      await marks.setFeedMarkFields(
        characterMarkKey(widget.characterId),
        favorite: liked,
      );
    } on Object {
      if (mounted) setState(() => _liked = !liked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: widget.compact ? VisualDensity.compact : null,
      padding: widget.compact ? EdgeInsets.zero : null,
      constraints: widget.compact
          ? const BoxConstraints(minWidth: 36, minHeight: 36)
          : null,
      icon: Icon(
        _liked ? Icons.favorite : Icons.favorite_border,
        color: _liked ? Theme.of(context).colorScheme.primary : null,
      ),
      tooltip: _liked ? 'Remove from favourites' : 'Like',
      onPressed: _busy ? null : _toggle,
    );
  }
}

/// One character as a list row: main image (or a paw fallback),
/// name, and type + species. Shared by the characters-mode Search
/// page; the gallery (`CharactersPage`) and the Home use the grid
/// tile instead ([CharacterPostTile]).
class CharacterListTile extends StatelessWidget {
  const CharacterListTile({
    super.key,
    required this.character,
    required this.repository,
  });

  final StudioCharacter character;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    final CharacterImage? mainImage = character.mainImage;
    return Card(
      child: ListTile(
        leading: SizedBox(
          width: 48,
          height: 48,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: mainImage == null
                ? ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.pets),
                  )
                : CharacterImageView(repository: repository, image: mainImage),
          ),
        ),
        title: Text(character.name),
        subtitle: Text(
          [
            character.type.label,
            if (character.species.isNotEmpty) character.species,
          ].join(' • '),
        ),
        // §495: Share/Export the complete character, same
        // document as the detail page. §650: like heart
        // beside it, same mark as the tile/detail.
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (character.id != null)
              CharacterLikeButton(characterId: character.id!, compact: true),
            CharacterShareExportMenu(
              character: character,
              repository: repository,
            ),
          ],
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) =>
                CharacterDetailPage(characterId: character.id!),
          ),
        ),
      ),
    );
  }
}

/// Add-to-Fiction menu (§238/§242): one entry per Fiction
/// section, opening that section's own add flow.
///
/// §412: like Creator Home's add selector, choosing a section
/// opens that section WITH its add/create menu (or editor)
/// already open (`autoAdd`), not just the section — e.g.
/// Story / Fanfic lands on Stories with 'Add to Stories'
/// open, and Character lands on the Characters section with
/// its 'Add character' menu open instead of jumping straight
/// into the character editor.
Future<void> showAddFictionMenu(BuildContext context) async {
  // §413: same unified Home "+" menu design as Creator and
  // Multimedia.
  final String? choice = await showHomeAddMenu(
    context,
    title: context.tr('Add to Fiction'),
    entries: [
      HomeAddEntry(
        value: 'character',
        icon: Icons.pets,
        title: context.tr('Character'),
        subtitle: context.tr('Create or import a character'),
      ),
      HomeAddEntry(
        value: 'story',
        icon: Icons.menu_book,
        title: context.tr('Story / Fanfic'),
        subtitle: context.tr('Write or import a story or fanfic'),
      ),
      HomeAddEntry(
        value: 'comic',
        icon: Icons.auto_stories,
        title: context.tr('Comic'),
        subtitle: context.tr('Create or import a comic'),
      ),
      HomeAddEntry(
        value: 'lore',
        icon: Icons.psychology,
        title: 'Lore / Wiki',
        subtitle: context.tr('Create or import a lore / wiki entry'),
      ),
      HomeAddEntry(
        value: 'mission',
        icon: Icons.flag,
        title: context.tr('Mission / Quest'),
        subtitle: context.tr('Create a mission or quest'),
      ),
    ],
  );
  if (choice == null || !context.mounted) return;
  final Widget page = switch (choice) {
    'character' => const CharactersPage(autoAdd: true),
    'story' => const StoriesPage(autoAdd: true),
    'comic' => const CreatorComicsPage(scope: 'fiction', autoAdd: true),
    'lore' => const LoreWikiPage(autoAdd: true),
    _ => const StudioTasksPage(scope: StudioTaskScope.missions, autoAdd: true),
  };
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
}

/// The characters-mode Home: a summarized view of the gallery,
/// not a second gallery — counts by type, the most recently
/// updated characters, and a button into the full gallery
/// (`CharactersPage`). The viewer Home (`HomePage`) is a different
/// page, picked by the route branch in
/// `lib/app/data/navigation.dart`.
///
/// Section order (round 25): type counts, then Recently updated,
/// then Mainstream Characters, then Stories, then Lore / Wiki,
/// then the gallery button. Recency first (the Home's summary
/// job), then the round's new character kind in the same grid
/// language as the gallery, then the text-first sections
/// (stories and lore) as cards — they are read, not looked at —
/// and the gallery button last as the exit to the full gallery.
/// Characters are images, so every character section is a grid
/// (the general rule forbids the list); stories and lore are
/// text, so they are cards. A section with nothing in it is not
/// shown at all.
class CharactersHomePage extends StatefulWidget {
  const CharactersHomePage({super.key});

  @override
  State<CharactersHomePage> createState() => _CharactersHomePageState();
}

class _CharactersHomeData {
  const _CharactersHomeData({
    required this.characters,
    required this.stories,
    required this.loreEntries,
    required this.comics,
    required this.missions,
    required this.favourites,
    required this.watchLater,
    required this.readed,
  });

  final List<StudioCharacter> characters;
  final List<CharacterStory> stories;
  final List<LoreEntry> loreEntries;

  /// §238 Fiction-scope comics, stored order (newest last).
  final List<CreatorComic> comics;

  /// §383 Fiction Missions / Quests, recent first.
  final List<StudioTask> missions;

  /// §416 mark counts for the At a glance buttons, same
  /// universe as the Stories mark views (§243): story marks
  /// plus Fiction comics' own liked/watchLater/read.
  final int favourites;
  final int watchLater;
  final int readed;
}

class _CharactersHomePageState extends State<CharactersHomePage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final StudioRepository _studioRepository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<_CharactersHomeData> _dataFuture = _load();

  Future<_CharactersHomeData> _load() async {
    final (
      List<StudioCharacter> characters,
      List<CharacterStory> stories,
      List<LoreEntry> loreEntries,
      List<CreatorComic> comics,
      List<StudioTask> missions,
    ) = await (
      _repository.all(),
      _repository.allStories(),
      _studioRepository.allLoreEntries(),
      CreatorComicsStore.all(scope: 'fiction'),
      _studioRepository.allTasks(scope: StudioTaskScope.missions),
    ).wait;
    int favourites = comics.where((comic) => comic.liked).length;
    int watchLater = comics.where((comic) => comic.watchLater).length;
    int readed = comics.where((comic) => comic.read).length;
    for (final CharacterStory story in stories) {
      if (story.id == null) continue;
      final FeedMark? mark = await _studioRepository.getFeedMark(
        'story:${story.id}',
      );
      if (mark == null) continue;
      if (mark.favorite) favourites++;
      if (mark.watchLater) watchLater++;
      if (mark.read) readed++;
    }
    // §654: liked lore counts in Favourites too (its
    // section card already carries the same mark).
    for (final LoreEntry entry in loreEntries) {
      if (entry.id == null) continue;
      final FeedMark? mark = await _studioRepository.getFeedMark(
        loreMarkKey(entry.id!),
      );
      if (mark?.favorite ?? false) favourites++;
    }
    // §650: liked Fiction characters count in Favourites.
    for (final StudioCharacter character in characters) {
      if (character.id == null) continue;
      final FeedMark? mark = await _studioRepository.getFeedMark(
        characterMarkKey(character.id!),
      );
      if (mark?.favorite ?? false) favourites++;
    }
    return _CharactersHomeData(
      characters: characters,
      stories: stories,
      loreEntries: loreEntries,
      comics: comics,
      missions: missions,
      favourites: favourites,
      watchLater: watchLater,
      readed: readed,
    );
  }

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
    StudioRepository.version.addListener(_refresh);
    CreatorComicsStore.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    StudioRepository.version.removeListener(_refresh);
    CreatorComicsStore.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _dataFuture = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Fiction Home')), // §383
          actions: [CharactersSourcesButton()],
        ),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
      floatingActionButton: HomeAddFab(
        tooltip: context.tr('Add to Fiction'),
        onPressed: () => showAddFictionMenu(context),
      ),
      // §1112: Home fills the content width (PC/tablet),
      // never the 600px reading column: At a glance and
      // every section grid use the whole window.
      body: LimitedWidthLayout.builder(
        maxWidth: double.infinity,
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: CharacterRepository.version,
          // §669: silent refresh — a like bumps the
          // repository version and reloads counts, but the
          // Home stays painted in place (no hexagon, no
          // lost scroll, At a glance never disappears).
          builder: (context, _, _) => KeepLastDataFutureBuilder<_CharactersHomeData>(
            future: _dataFuture,
            errorBuilder: (context, error) => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Failed to load characters')),
            ),
            builder: (context, data) {
              final List<StudioCharacter> characters = data.characters;
              if (characters.isEmpty &&
                  data.stories.isEmpty &&
                  data.loreEntries.isEmpty &&
                  data.comics.isEmpty &&
                  data.missions.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.pets, size: 48),
                        const SizedBox(height: 16),
                        Text(
                          context.tr('No characters yet'),
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Add your OCs, fursonas and ponysonas — with their stories, lore and details.',
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => showAddFictionMenu(context),
                          icon: const Icon(Icons.add),
                          label: Text(context.tr('Add to Fiction')),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final List<StudioCharacter> recent = characters.take(6).toList();
              final List<StudioCharacter> mainstream = characters
                  .where(
                    (character) => character.type == CharacterType.mainstream,
                  )
                  .take(6)
                  .toList();
              final List<CharacterStory> stories = data.stories
                  .take(6)
                  .toList();
              final List<LoreEntry> loreEntries = data.loreEntries
                  .take(6)
                  .toList();
              // §238: newest Fiction comics first, like Creator
              // Home's Recent Comics (§144); NSFW hidden with
              // NSFW off.
              final bool hideNsfw = context
                  .watch<Settings>()
                  .hideNsfwPublished
                  .value;
              final List<CreatorComic> comics = data.comics.reversed
                  .where((comic) => !(hideNsfw && comic.nsfw))
                  .take(6)
                  .toList();
              final List<StudioTask> missions = [...data.missions]
                ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
              return ListView(
                key: const PageStorageKey('fiction-home'),
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  // §416: quantities use the shared At a
                  // glance design (accent icon, count,
                  // selectable), not character-type tag
                  // chips. Fiction is summarized in 8
                  // buttons — Characters, Stories, Comics,
                  // Lore, Missions, Favourites, Watch
                  // Later, Readed — 2 rows of 4 on mobile.
                  HomeSectionHeader(
                    icon: Icons.dashboard_outlined,
                    title: context.tr('At a glance'),
                  ),
                  const SizedBox(height: 8),
                  HomeCountGrid(
                    cards: [
                      HomeCountCard(
                        icon: Icons.pets,
                        label: context.tr('Characters'),
                        count: characters.length,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const CharactersPage(),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.menu_book,
                        label: context.tr('Stories'),
                        count: data.stories.length,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const StoriesPage(),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.auto_stories,
                        label: context.tr('Comics'),
                        count: data.comics.length,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                const CreatorComicsPage(scope: 'fiction'),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.psychology,
                        label: 'Lore',
                        count: data.loreEntries.length,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const LoreWikiPage(),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.flag,
                        label: context.tr('Missions'),
                        count: data.missions.length,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const StudioTasksPage(
                              scope: StudioTaskScope.missions,
                            ),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.favorite,
                        label: context.tr('Favourites'),
                        count: data.favourites,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                const StoriesPage(initialMark: 'favorites'),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.watch_later,
                        label: context.tr('Watch Later'),
                        count: data.watchLater,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                const StoriesPage(initialMark: 'watchLater'),
                          ),
                        ),
                      ),
                      HomeCountCard(
                        icon: Icons.done_all,
                        label: context.tr('Readed'),
                        count: data.readed,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) =>
                                const StoriesPage(initialMark: 'read'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.history,
                      title: context.tr('Recently updated'),
                    ),
                    const SizedBox(height: 8),
                    _CharacterGrid(characters: recent, repository: _repository),
                  ],
                  if (mainstream.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.movie_outlined,
                      title: context.tr('Media Characters'),
                      onSeeAll: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const CharactersPage(
                            section: CharacterSection.media,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _CharacterGrid(
                      characters: mainstream,
                      repository: _repository,
                    ),
                  ],
                  if (stories.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.menu_book,
                      title: context.tr('Stories / Fanfics'),
                      onSeeAll: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const StoriesPage(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // §242: grid tiles with hover/cover, never
                    // a list of rows.
                    _HomeGrid(
                      tiles: [
                        for (final CharacterStory story in stories)
                          _StoryCard(story: story),
                      ],
                    ),
                  ],
                  if (comics.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.auto_stories,
                      title: context.tr('Comics'),
                      onSeeAll: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              const CreatorComicsPage(scope: 'fiction'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HomeGrid(
                      tiles: [
                        for (final CreatorComic comic in comics)
                          _ComicHomeTile(comic: comic),
                      ],
                    ),
                  ],
                  if (loreEntries.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.psychology,
                      title: 'Lore / Wiki',
                      onSeeAll: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const LoreWikiPage(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HomeGrid(
                      tiles: [
                        for (final LoreEntry entry in loreEntries)
                          LorePostTile(entry: entry),
                      ],
                    ),
                  ],
                  if (missions.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    HomeSectionHeader(
                      icon: Icons.flag,
                      title: context.tr('Missions / Quests'),
                      onSeeAll: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) => const StudioTasksPage(
                            scope: StudioTaskScope.missions,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HomeGrid(
                      tiles: [
                        for (final StudioTask mission in missions.take(6))
                          _MissionCard(
                            // §597: stable identity, no cover flicker.
                            key: ValueKey(
                              'mission-${mission.id ?? mission.title}',
                            ),
                            mission: mission,
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  // §385: Fiction Gallery Favourites & Bookmarks
                  // entry (Characters F-List / Writing), same
                  // remote-entry pattern as Multimedia Home.
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.favorite),
                      title: Text(context.tr('Gallery Favourites & Bookmarks')),
                      subtitle: Text(
                        context.tr(
                          'Characters from F-List and writing favourites/bookmarks',
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              const FictionGalleryFavouritesPage(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const CharactersPage(),
                      ),
                    ),
                    icon: const Icon(Icons.grid_view),
                    label: Text(context.tr('Open gallery')),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// §238/§594 one Fiction comic on Home: shared comic tile.
class _ComicHomeTile extends StatelessWidget {
  const _ComicHomeTile({required this.comic});

  final CreatorComic comic;

  @override
  Widget build(BuildContext context) =>
      CreatorComicTile(comic: comic, scope: 'fiction');
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({super.key, required this.mission});

  final StudioTask mission;

  @override
  Widget build(BuildContext context) {
    return ElementTile(
      // §577 Missions: the assigned hover fills the post
      // tile; the kind icon placeholder only without one.
      cover: mission.cover == null
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Center(
                child: Icon(
                  mission.isQuest ? Icons.flag : Icons.assignment_outlined,
                  size: 48,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            )
          : CoverImage(image: mission.cover!, interactive: false),
      title: mission.title,
      subtitle: mission.done
          ? 'Finished'
          : mission.isQuest
          ? 'Quest'
          : 'Mission',
      sectionIcon: mission.isQuest ? Icons.flag : Icons.assignment_outlined,
      // §538: Missions/Quests Home tile carries its ⋮.
      menuWidget: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        tooltip: context.tr('Mission options'),
        padding: const EdgeInsets.all(6),
        onSelected: (choice) async {
          if (choice == 'open') {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    const StudioTasksPage(scope: StudioTaskScope.missions),
              ),
            );
            return;
          }
          await Share.chooseDocument(
            context,
            export: choice == 'export',
            title: mission.title,
            subtitle: mission.isQuest ? 'Quest' : 'Mission',
            body: [
              if (mission.notes.trim().isNotEmpty) mission.notes.trim(),
              'Status: ${mission.done ? 'Finished' : 'Open'}',
              if (mission.linkedItems.isNotEmpty)
                'Linked: ${mission.linkedItems.map((l) => '${l.label}: ${l.title.isEmpty ? l.ref : l.title}').join(', ')}',
            ].join('\n\n'),
          );
        },
        itemBuilder: (context) => [
          PopupMenuItem<String>(value: 'open', child: Text(context.tr('Open'))),
          Share.popupMenuItem(context: context),
          Share.exportPopupMenuItem(context: context),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) =>
              const StudioTasksPage(scope: StudioTaskScope.missions),
        ),
      ),
    );
  }
}

/// A 2-column mosaic of characters, same proportions as the
/// Characters gallery and Creator post grids (aspect 1/1.2) — characters are images, so
/// the Home shows them as a grid, never as a list.
/// §1112: Home section columns follow the available
/// width and the user's tile-size setting (the shared
/// Gallery sizing), never a fixed 2: phone keeps 2,
/// PC/tablet fill the row. An exact column choice for
/// the mode (§961) still wins.
SliverGridDelegate homeGridDelegate(
  BuildContext context,
  double maxWidth, {
  // §1114: fixed-height cards (the wiki Card's 180px
  // cover) keep their height at any column width
  // instead of the tile aspect.
  double? mainAxisExtent,
}) {
  final Settings settings = context.read<Settings>();
  final int chosen = chosenGridColumns(context, settings);
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: chosen > 0
        ? chosen
        : tileCrossAxisCount(maxWidth, settings.tileSize.value),
    mainAxisSpacing: 8,
    crossAxisSpacing: 8,
    childAspectRatio: 1 / 1.2,
    mainAxisExtent: mainAxisExtent,
  );
}

class _CharacterGrid extends StatelessWidget {
  const _CharacterGrid({required this.characters, required this.repository});

  final List<StudioCharacter> characters;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: homeGridDelegate(context, constraints.maxWidth),
      itemCount: characters.length,
      itemBuilder: (context, index) => CharacterPostTile(
        character: characters[index],
        repository: repository,
      ),
      ),
    );
  }
}

/// §517: one character with the exact post design
/// ([ElementTile] §414/§498, same as Creator/Gallery posts):
/// cover fills the tile, name/type on the translucent strip,
/// type glyph in the black circle top-right (painted, never
/// a tofu box for horseshoe/d20), and a white ⋮ in the
/// strip — never a "+". Shared by Fiction Home and the
/// Characters gallery so both stay identical.
class CharacterPostTile extends StatefulWidget {
  const CharacterPostTile({
    super.key,
    required this.character,
    required this.repository,
    this.onTap,
  });

  final StudioCharacter character;
  final CharacterRepository repository;
  final VoidCallback? onTap;

  @override
  State<CharacterPostTile> createState() => _CharacterPostTileState();
}

class _CharacterPostTileState extends State<CharacterPostTile> {
  StudioRepository? _marks;
  bool _liked = false;

  StudioCharacter get character => widget.character;
  CharacterRepository get repository => widget.repository;

  @override
  void initState() {
    super.initState();
    _marks = StudioRepository(database: repository.database);
    StudioRepository.version.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final StudioRepository? marks = _marks;
    final int? id = character.id;
    if (marks == null || id == null) return;
    final FeedMark? mark = await marks.getFeedMark(characterMarkKey(id));
    if (mounted) setState(() => _liked = mark?.favorite ?? false);
  }

  Future<void> _toggleLike() async {
    final StudioRepository? marks = _marks;
    final int? id = character.id;
    if (marks == null || id == null) return;
    final bool liked = !_liked;
    setState(() => _liked = liked);
    try {
      await marks.setFeedMarkFields(characterMarkKey(id), favorite: liked);
    } on Object {
      if (mounted) setState(() => _liked = !liked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final CharacterImage? mainImage = character.mainImage;
    return ElementTile(
      // §650: like heart on the tile (outline/filled),
      // persisted and listed in Favourites.
      liked: _liked,
      onLike: character.id == null || _marks == null ? null : _toggleLike,
      cover: mainImage == null
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Center(child: Icon(Icons.pets, size: 48)),
            )
          : CharacterImageView(repository: repository, image: mainImage),
      title: character.name,
      subtitle:
          character.type == CharacterType.mainstream &&
              character.franchise != null &&
              character.franchise!.isNotEmpty
          ? '${character.type.label} • ${character.franchise!}'
          : character.type.label,
      sectionIconWidget: IconTheme(
        data: const IconThemeData(color: Colors.white, size: 18),
        child: CharacterTypeIcon(character.type, size: 18),
      ),
      menuWidget: _CharacterPostMenu(
        character: character,
        repository: repository,
      ),
      onTap:
          widget.onTap ??
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) =>
                  CharacterDetailPage(characterId: character.id!),
            ),
          ),
    );
  }
}

/// §517: the strip ⋮ of a character post tile, same white
/// compact button as [ElementTile.onMenu]: Share/Export the
/// complete character (§495/§511) plus folder organize.
class _CharacterPostMenu extends StatelessWidget {
  const _CharacterPostMenu({required this.character, required this.repository});

  final StudioCharacter character;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, color: Colors.white),
      tooltip: context.tr('Options'),
      padding: const EdgeInsets.all(6),
      onSelected: (choice) async {
        switch (choice) {
          case 'share':
            await shareOrExportCharacter(
              context,
              character,
              repository,
              export: false,
            );
          case 'export':
            await shareOrExportCharacter(
              context,
              character,
              repository,
              export: true,
            );
          case 'move':
            await moveSectionItemToFolder(
              context,
              section: 'characters',
              label: context.tr('Characters'),
              itemId: '${character.id}',
            );
          case 'remove':
            await removeSectionItemFromFolder(
              section: 'characters',
              itemId: '${character.id}',
            );
        }
      },
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
        if (character.id != null) ...[
          PopupMenuItem(value: 'move', child: Text(context.tr('Move to…'))),
          PopupMenuItem(
            value: 'remove',
            child: Text(context.tr('Remove from folder')),
          ),
        ],
      ],
    );
  }
}

class _HomeGrid extends StatelessWidget {
  const _HomeGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: homeGridDelegate(context, constraints.maxWidth),
        itemCount: tiles.length,
        itemBuilder: (context, index) => tiles[index],
      ),
    );
  }
}

/// §242 one story as a grid tile: hover/cover on top (book
/// fallback), title and kind below — never a list row.
class _StoryCard extends StatelessWidget {
  const _StoryCard({required this.story});

  final CharacterStory story;

  @override
  Widget build(BuildContext context) {
    // §654: same shared like as the Stories section.
    return FictionLikeTile(
      markKey: story.id == null ? null : storyMarkKey(story.id!),
      title: story.title,
      builder: (liked, onLike) => ElementTile(
        liked: liked,
        onLike: onLike,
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
          if (story.synopsis.isNotEmpty) story.synopsis,
        ].join(' • '),
        sectionIcon: Icons.menu_book,
        // §537: Fiction Home story tile carries its ⋮ options
        // in the strip, same menu as the Stories section.
        menuWidget: StoryOptionsButton(story: story, color: Colors.white),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => StoryDetailPage(storyId: story.id!),
          ),
        ),
      ),
    );
  }
}

/// §654: lore post tile shared by Fiction Home and
/// Favourites, with the section's shared like.
class LorePostTile extends StatelessWidget {
  const LorePostTile({super.key, required this.entry});

  final LoreEntry entry;

  @override
  Widget build(BuildContext context) {
    final String? cover = entry.coverImageUrl;
    // §654: same shared like as the Lore section card.
    return FictionLikeTile(
      markKey: entry.id == null ? null : loreMarkKey(entry.id!),
      title: entry.title,
      builder: (liked, onLike) => ElementTile(
        liked: liked,
        onLike: onLike,
        cover: cover == null || cover.isEmpty
            ? ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Center(child: Icon(Icons.menu_book, size: 40)),
              )
            : CoverImage(image: NoteImage.url(cover), interactive: false),
        title: entry.title,
        subtitle:
            '${entry.source.label} • ${DateFormatting.named(entry.updatedAt)}'
            '${entry.plainText.isEmpty ? '' : ' • ${entry.plainText}'}',
        sectionIcon: Icons.psychology,
        menuWidget: LoreOptionsButton(entry: entry),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
          ),
        ),
      ),
    );
  }
}
