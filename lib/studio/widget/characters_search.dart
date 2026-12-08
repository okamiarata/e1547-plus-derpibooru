import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The characters-mode Search: characters by name, species, tags
/// or type — the same matching as the gallery
/// ([characterMatchesQuery]), as a list instead of a grid. The
/// gallery itself (`CharactersPage`) already has its own search
/// field; this page is the `/search` route in characters mode,
/// picked by the route branch in `lib/app/data/navigation.dart`.
/// Local only — no source is queried.
class CharactersSearchPage extends StatefulWidget {
  const CharactersSearchPage({super.key});

  @override
  State<CharactersSearchPage> createState() => _CharactersSearchPageState();
}

class _CharactersSearchPageState extends State<CharactersSearchPage> {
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
    return characters.where((character) {
      if (_typeFilter != null && character.type != _typeFilter) {
        return false;
      }
      return characterMatchesQuery(character, _query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(
          title: Text('Search'),
          actions: [CharactersSourcesButton()],
        ),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => Column(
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
                          onSelected: (_) => setState(() => _typeFilter = null),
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
                        final List<StudioCharacter> characters =
                            snapshot.data ?? [];
                        if (_query.trim().isEmpty && _typeFilter == null) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.search, size: 48),
                                  SizedBox(height: 16),
                                  Text(
                                    'Search your characters',
                                    style: TextStyle(fontSize: 20),
                                    textAlign: TextAlign.center,
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'By name, species, tags or type — '
                                    'local only, nothing is sent to any '
                                    'source.',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        final List<StudioCharacter> filtered = _filtered(
                          characters,
                        );
                        if (filtered.isEmpty) {
                          return const Center(
                            child: Padding(
                              padding: EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.search_off, size: 48),
                                  SizedBox(height: 16),
                                  Text(
                                    'No characters match',
                                    style: TextStyle(fontSize: 20),
                                    textAlign: TextAlign.center,
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    'Try a different search or filter.',
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }
                        return ListView.builder(
                          padding: LimitedWidthLayout.of(
                            context,
                          ).padding.add(defaultActionListPadding),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) => CharacterListTile(
                            character: filtered[index],
                            repository: _repository,
                          ),
                        );
                      },
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
