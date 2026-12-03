import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The character gallery: the user's own characters (OCs, fursonas
/// and ponysonas), stored locally on the device.
///
/// A grid of main image + name, filterable by type and searchable
/// by name, species or tags. Tap a character to open its detail
/// page; the + button adds a new one.
class CharactersPage extends StatefulWidget {
  const CharactersPage({super.key});

  @override
  State<CharactersPage> createState() => _CharactersPageState();
}

class _CharactersPageState extends State<CharactersPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioCharacter>> _charactersFuture = _repository.all();

  final TextEditingController _searchController = TextEditingController();

  CharacterType? _typeFilter;

  String _query = '';

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _charactersFuture = _repository.all());
  }

  List<StudioCharacter> _filtered(List<StudioCharacter> characters) {
    final String query = _query.trim().toLowerCase();
    return characters.where((character) {
      if (_typeFilter != null && character.type != _typeFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final String haystack = [
        character.name,
        character.species,
        ...character.tags,
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

  Future<void> _openEditor([StudioCharacter? character]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CharacterEditorPage(character: character),
      ),
    );
  }

  Future<void> _openDetail(StudioCharacter character) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CharacterDetailPage(characterId: character.id!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Characters')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        tooltip: 'Add character',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) {
          return Column(
            children: [
              Padding(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Search name, species or tags',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: _typeFilter == null,
                            onSelected: (_) =>
                                setState(() => _typeFilter = null),
                          ),
                          for (final CharacterType type
                              in CharacterType.values) ...[
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: Text(type.label),
                              selected: _typeFilter == type,
                              onSelected: (_) =>
                                  setState(() => _typeFilter = type),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: CharacterRepository.version,
                  builder: (context, _, _) =>
                      FutureBuilder<List<StudioCharacter>>(
                        future: _charactersFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: HexagonalLoadingIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return const IconMessage(
                              icon: Icon(Icons.warning_amber),
                              title: Text('Failed to load characters'),
                            );
                          }
                          final List<StudioCharacter> characters = _filtered(
                            snapshot.data ?? [],
                          );
                          if (characters.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(32),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.pets, size: 48),
                                    const SizedBox(height: 16),
                                    Text(
                                      (snapshot.data ?? []).isEmpty
                                          ? 'No characters yet'
                                          : 'No characters match',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      (snapshot.data ?? []).isEmpty
                                          ? 'Add your OCs, fursonas and '
                                                'ponysonas — with their stories, '
                                                'lore and details.'
                                          : 'Try a different search or filter.',
                                      textAlign: TextAlign.center,
                                    ),
                                    if ((snapshot.data ?? []).isEmpty) ...[
                                      const SizedBox(height: 16),
                                      FilledButton.icon(
                                        onPressed: () => _openEditor(),
                                        icon: const Icon(Icons.add),
                                        label: const Text('Add character'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }
                          return GridView.builder(
                            padding: LimitedWidthLayout.of(
                              context,
                            ).padding.add(defaultActionListPadding),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 0.8,
                                ),
                            itemCount: characters.length,
                            itemBuilder: (context, index) =>
                                _characterTile(characters[index]),
                          );
                        },
                      ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _characterTile(StudioCharacter character) {
    final CharacterImage? mainImage = character.mainImage;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openDetail(character),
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
                      repository: _repository,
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
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      character.type.label,
                      if (character.species.isNotEmpty) character.species,
                    ].join(' • '),
                    style: Theme.of(context).textTheme.bodySmall,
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
