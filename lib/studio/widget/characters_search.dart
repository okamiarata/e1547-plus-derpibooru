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
  const CharactersSearchPage({super.key, this.initialQuery = ''});

  /// §1080: query typed on the browser-style new tab.
  final String initialQuery;

  @override
  State<CharactersSearchPage> createState() => _CharactersSearchPageState();
}

class _CharactersSearchPageState extends State<CharactersSearchPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioCharacter>> _charactersFuture = _repository.all();

  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );

  CharacterType? _typeFilter;

  late String _query = widget.initialQuery;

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
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Search')),
          actions: [CharactersSourcesButton()],
        ),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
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
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: context.tr('Search name, species or tags'),
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 8),
                  CategorySegmentedButton<CharacterType?>(
                    segments: [
                      (
                        value: null,
                        label: context.tr('All'),
                        icon: Icons.select_all,
                      ),
                      for (final CharacterType type in CharacterType.values)
                        (
                          value: type,
                          label: type.label,
                          icon: characterTypeIcon(type),
                        ),
                    ],
                    selected: _typeFilter,
                    onChanged: (value) => setState(() => _typeFilter = value),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: CharacterRepository.version,
                builder: (context, _, _) => FutureBuilder<List<StudioCharacter>>(
                  future: _charactersFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    if (snapshot.hasError) {
                      return IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(context.tr('Failed to load characters')),
                      );
                    }
                    final List<StudioCharacter> characters =
                        snapshot.data ?? [];
                    if (_query.trim().isEmpty && _typeFilter == null) {
                      return Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search, size: 48),
                              SizedBox(height: 16),
                              Text(
                                context.tr('Search your characters'),
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: 8),
                              Text(
                                context.tr(
                                  'By name, species, tags or type — local only, nothing is sent to any source.',
                                ),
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
                      return Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search_off, size: 48),
                              SizedBox(height: 16),
                              Text(
                                context.tr('No characters match'),
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: 8),
                              Text(
                                context.tr('Try a different search or filter.'),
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
