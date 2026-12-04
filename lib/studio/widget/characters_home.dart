import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// One character as a list row: main image (or a paw fallback),
/// name, and type + species. Shared by the characters-mode Home
/// and Search pages; the gallery (`CharactersPage`) has its own
/// grid tile instead.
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

/// The characters-mode Home: a summarized view of the gallery,
/// not a second gallery — counts by type, the most recently
/// updated characters, and a button into the full gallery
/// (`CharactersPage`). The viewer Home (`HomePage`) is a different
/// page, picked by the route branch in
/// `lib/app/data/navigation.dart`.
class CharactersHomePage extends StatefulWidget {
  const CharactersHomePage({super.key});

  @override
  State<CharactersHomePage> createState() => _CharactersHomePageState();
}

class _CharactersHomePageState extends State<CharactersHomePage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioCharacter>> _charactersFuture = _repository.all();

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _charactersFuture = _repository.all());
  }

  Future<void> _openEditor([StudioCharacter? character]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CharacterEditorPage(character: character),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Home')),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip: 'Add character',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: CharacterRepository.version,
          builder: (context, _, _) => FutureBuilder<List<StudioCharacter>>(
            future: _charactersFuture,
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
              final List<StudioCharacter> characters = snapshot.data ?? [];
              if (characters.isEmpty) {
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
                          onPressed: () => _openEditor(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add character'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final List<StudioCharacter> recent = characters.take(6).toList();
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
                      for (final CharacterType type in CharacterType.values)
                        _TypeCountChip(
                          label: type.label,
                          count: characters
                              .where((character) => character.type == type)
                              .length,
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Recently updated',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final StudioCharacter character in recent)
                    CharacterListTile(
                      character: character,
                      repository: _repository,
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

class _TypeCountChip extends StatelessWidget {
  const _TypeCountChip({required this.label, required this.count});

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Chip(label: Text('$label • $count'));
  }
}
