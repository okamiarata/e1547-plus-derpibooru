import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// One character as a list row: main image (or a paw fallback),
/// name, and type + species. Shared by the characters-mode Search
/// page; the gallery (`CharactersPage`) and the Home use the grid
/// tile instead ([_CharacterGridTile]).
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
Future<void> showAddFictionMenu(BuildContext context) async {
  final Widget? page = await showModalBottomSheet<Widget>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.pets),
            title: const Text('Character'),
            onTap: () => Navigator.of(context).pop(const CharacterEditorPage()),
          ),
          ListTile(
            leading: const Icon(Icons.menu_book),
            title: const Text('Story / Fanfic'),
            onTap: () => Navigator.of(context).pop(const StoriesPage()),
          ),
          ListTile(
            leading: const Icon(Icons.auto_stories),
            title: const Text('Comic'),
            onTap: () => Navigator.of(
              context,
            ).pop(const CreatorComicsPage(scope: 'fiction')),
          ),
          ListTile(
            leading: const Icon(Icons.psychology),
            title: const Text('Lore / Wiki'),
            onTap: () => Navigator.of(context).pop(const LoreWikiPage()),
          ),
          ListTile(
            leading: const Icon(Icons.flag),
            title: const Text('Mission / Quest'),
            onTap: () => Navigator.of(
              context,
            ).pop(const StudioTasksPage(scope: StudioTaskScope.missions)),
          ),
        ],
      ),
    ),
  );
  if (page != null && context.mounted) {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => page));
  }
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
  });

  final List<StudioCharacter> characters;
  final List<CharacterStory> stories;
  final List<LoreEntry> loreEntries;

  /// §238 Fiction-scope comics, stored order (newest last).
  final List<CreatorComic> comics;

  /// §383 Fiction Missions / Quests, recent first.
  final List<StudioTask> missions;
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
    return _CharactersHomeData(
      characters: characters,
      stories: stories,
      loreEntries: loreEntries,
      comics: comics,
      missions: missions,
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
      appBar: const TransparentAppBar(
        child: DefaultAppBar(
          title: Text('Fiction Home'), // §383
          actions: [CharactersSourcesButton()],
        ),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => showAddFictionMenu(context),
        tooltip: 'Add to Fiction',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: CharacterRepository.version,
          builder: (context, _, _) => FutureBuilder<_CharactersHomeData>(
            future: _dataFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load characters'),
                );
              }
              final _CharactersHomeData data =
                  snapshot.data ??
                  const _CharactersHomeData(
                    characters: [],
                    stories: [],
                    loreEntries: [],
                    comics: [],
                    missions: [],
                  );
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
                        const Text(
                          'No characters yet',
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Add your OCs, fursonas and ponysonas — '
                          'with their stories, lore and details.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => showAddFictionMenu(context),
                          icon: const Icon(Icons.add),
                          label: const Text('Add to Fiction'),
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
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  Text(
                    'Your characters',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // CharacterType.values already includes
                      // mainstream (round 25) — no special case.
                      for (final CharacterType type in CharacterType.values)
                        _TypeCountChip(
                          type: type,
                          label: type.label,
                          count: characters
                              .where((character) => character.type == type)
                              .length,
                        ),
                    ],
                  ),
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      'Recently updated',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    _CharacterGrid(characters: recent, repository: _repository),
                  ],
                  if (mainstream.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Media Characters',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const CharactersPage(
                                section: CharacterSection.media,
                              ),
                            ),
                          ),
                          child: const Text('See all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _CharacterGrid(
                      characters: mainstream,
                      repository: _repository,
                    ),
                  ],
                  if (stories.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Stories / Fanfics',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const StoriesPage(),
                            ),
                          ),
                          child: const Text('See all'),
                        ),
                      ],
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Comics',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) =>
                                  const CreatorComicsPage(scope: 'fiction'),
                            ),
                          ),
                          child: const Text('See all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 8,
                            crossAxisSpacing: 8,
                            childAspectRatio: 1 / 1.2,
                          ),
                      itemCount: comics.length,
                      itemBuilder: (context, index) =>
                          _ComicHomeTile(comic: comics[index]),
                    ),
                  ],
                  if (loreEntries.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Lore / Wiki',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const LoreWikiPage(),
                            ),
                          ),
                          child: const Text('See all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _HomeGrid(
                      tiles: [
                        for (final LoreEntry entry in loreEntries)
                          _LoreCard(entry: entry),
                      ],
                    ),
                  ],
                  if (missions.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Missions / Quests',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        TextButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => const StudioTasksPage(
                                scope: StudioTaskScope.missions,
                              ),
                            ),
                          ),
                          child: const Text('See all'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _HomeGrid(
                      tiles: [
                        for (final StudioTask mission in missions.take(6))
                          _MissionCard(mission: mission),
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
                      title: const Text('Gallery Favourites & Bookmarks'),
                      subtitle: const Text(
                        'Characters from F-List and writing '
                        'favourites/bookmarks',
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
                    label: const Text('Open gallery'),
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

/// §238 one Fiction comic on Home: cover grid tile like
/// Creator Home's Recent Comics, tap opens the reader.
class _ComicHomeTile extends StatelessWidget {
  const _ComicHomeTile({required this.comic});

  final CreatorComic comic;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => CreatorComicReaderPage(comic: comic),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: comic.cover == null
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Center(
                        child: Icon(Icons.auto_stories, size: 40),
                      ),
                    )
                  : CoverImage(image: comic.cover!, interactive: false),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${comic.title}\n'),
                    TextSpan(
                      text:
                          '${comic.pageCount} files · '
                          '${comic.chapters.length} subfolders'
                          '${comic.nsfw ? ' · NSFW' : ''}'
                          '${comic.ai ? ' · AI' : ''}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §383 one recent Mission/Quest on Fiction Home.
class _MissionCard extends StatelessWidget {
  const _MissionCard({required this.mission});

  final StudioTask mission;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) =>
                const StudioTasksPage(scope: StudioTaskScope.missions),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                mission.isQuest ? Icons.flag : Icons.assignment_outlined,
                size: 40,
                color: Theme.of(context).colorScheme.primary,
              ),
              const Spacer(),
              Text(
                mission.title,
                style: Theme.of(context).textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                mission.done
                    ? 'Finished'
                    : mission.isQuest
                    ? 'Quest'
                    : 'Mission',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeCountChip extends StatelessWidget {
  const _TypeCountChip({
    required this.type,
    required this.label,
    required this.count,
  });

  final CharacterType type;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Chip(
      avatar: CharacterTypeIcon(type, size: 18),
      label: Text('$label • $count'),
    );
  }
}

/// A 2-column mosaic of characters, same proportions as the
/// Characters gallery (aspect 0.75) — characters are images, so
/// the Home shows them as a grid, never as a list.
class _CharacterGrid extends StatelessWidget {
  const _CharacterGrid({required this.characters, required this.repository});

  final List<StudioCharacter> characters;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.75,
      ),
      itemCount: characters.length,
      itemBuilder: (context, index) => _CharacterGridTile(
        character: characters[index],
        repository: repository,
      ),
    );
  }
}

/// One mosaic card: the character's first image as the cover,
/// with the name and the type below — the same tile the
/// Characters gallery uses (see `CharactersPage`).
class _CharacterGridTile extends StatelessWidget {
  const _CharacterGridTile({required this.character, required this.repository});

  final StudioCharacter character;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    final CharacterImage? mainImage = character.mainImage;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) =>
                CharacterDetailPage(characterId: character.id!),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: mainImage == null
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Icon(Icons.pets, size: 48),
                    )
                  : CharacterImageView(
                      repository: repository,
                      image: mainImage,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    character.name,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    character.type == CharacterType.mainstream &&
                            character.franchise != null &&
                            character.franchise!.isNotEmpty
                        ? '${character.type.label} • ${character.franchise!}'
                        : character.type.label,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §242 two-column grid shell for Home story/lore tiles.
class _HomeGrid extends StatelessWidget {
  const _HomeGrid({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1 / 1.2,
      ),
      itemCount: tiles.length,
      itemBuilder: (context, index) => tiles[index],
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
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => StoryDetailPage(storyId: story.id!),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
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
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    story.title,
                    style: Theme.of(context).textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      story.kind.label,
                      if (story.finished) 'Finished',
                      if (story.nsfw) 'NSFW',
                    ].join(' • '),
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (story.synopsis.isNotEmpty)
                    Text(
                      story.synopsis,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §242 one Lore / Wiki entry as a grid tile: hover/cover
/// (first content image) on top, title/source/date below.
class _LoreCard extends StatelessWidget {
  const _LoreCard({required this.entry});

  final LoreEntry entry;

  @override
  Widget build(BuildContext context) {
    final String? cover = entry.coverImageUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: cover == null || cover.isEmpty
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: const Center(
                        child: Icon(Icons.menu_book, size: 40),
                      ),
                    )
                  : CoverImage(image: NoteImage.url(cover), interactive: false),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    style: Theme.of(context).textTheme.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '${entry.source.label} • '
                    '${DateFormatting.named(entry.updatedAt)}',
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (entry.plainText.isNotEmpty)
                    Text(
                      entry.plainText,
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
