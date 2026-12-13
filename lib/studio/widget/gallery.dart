import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The character gallery: the user's own characters (OCs, fursonas,
/// ponysonas and roleplay characters) and mainstream characters
/// (franchise characters — see [CharacterType.mainstream]), stored
/// locally on the device.
///
/// A mosaic like the Custom Templates one: each card shows the
/// character's first image (its main image) as the cover, with the
/// name and the type below — a placeholder tile (paw icon) when
/// the character has no image, never a broken tile. Filterable by
/// type and by profile source (All / F-List / Wolfery / Local),
/// and searchable by name, species or tags. Tap a character to
/// open its detail page; the + button adds a new one.

/// The Add-character menu, Lore/Wiki style: create by hand,
/// import from the Characters sources (F-List / D&D Beyond / Kiln), or
/// import an EPUB/PDF. Shared by the Characters sections and
/// Characters Home so every create entry point offers import.
Future<void> showAddCharacterMenu(
  BuildContext context, {
  CharacterSection? section,
}) async {
  final String? choice = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Add character'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('write'),
          child: const ListTile(
            leading: Icon(Icons.edit),
            title: Text('Create character'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('import'),
          child: const ListTile(
            leading: Icon(Icons.download),
            title: Text('Import from Characters sources'),
            subtitle: Text('F-List, D&D Beyond or Kiln profile link'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('flist-search'),
          child: const ListTile(
            leading: Icon(Icons.search),
            title: Text('Search F-List'),
            subtitle: Text('Find a character, then import its profile'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('book'),
          child: const ListTile(
            leading: Icon(Icons.book),
            title: Text('Import EPUB / PDF'),
            subtitle: Text(
              'EPUB imports its content; PDF stays attached '
              'and opens externally',
            ),
          ),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  switch (choice) {
    case 'write':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) =>
              CharacterEditorPage(initialType: section?.defaultType),
        ),
      );
    case 'import':
      final CharacterProfileSyncResult? result =
          await showCharacterProfileSyncDialog(context);
      if (result == null || !context.mounted) return;
      final CharacterRepository repository = CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final StudioCharacter character = result.applyTo(
        StudioCharacter(
          name: result.name,
          type: section?.defaultType ?? CharacterType.oc,
        ),
      );
      final int id = await repository.insert(character);
      if (!context.mounted) return;
      await chooseImportFolder(
        context,
        section: 'characters',
        label: 'Characters',
        itemId: '$id',
      );
      if (!context.mounted) return;
      final int downloadId = await recordCharacterDownload(context, result, id);
      if (!context.mounted) return;
      showDownloadRecordedSnackBar(
        context,
        message: 'Imported ${result.name} from ${result.source}.',
        category: DownloadCategory.characters,
        downloadId: downloadId,
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => CharacterDetailPage(characterId: id),
        ),
      );
    case 'flist-search':
      final CharacterProfileSyncResult? result = await showFListSearchPage(
        context,
      );
      if (result == null || !context.mounted) return;
      final CharacterRepository repository = CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final StudioCharacter character = result.applyTo(
        StudioCharacter(
          name: result.name,
          type: section?.defaultType ?? CharacterType.oc,
        ),
      );
      final int id = await repository.insert(character);
      if (!context.mounted) return;
      await chooseImportFolder(
        context,
        section: 'characters',
        label: 'Characters',
        itemId: '$id',
      );
      if (!context.mounted) return;
      final int downloadId = await recordCharacterDownload(context, result, id);
      if (!context.mounted) return;
      showDownloadRecordedSnackBar(
        context,
        message: 'Imported ${result.name} from ${result.source}.',
        category: DownloadCategory.characters,
        downloadId: downloadId,
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => CharacterDetailPage(characterId: id),
        ),
      );
    case 'book':
      final int? id = await importBookToCharacters(
        context,
        type: section?.defaultType ?? CharacterType.oc,
      );
      if (id != null && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => CharacterDetailPage(characterId: id),
          ),
        );
      }
  }
}

class CharactersPage extends StatefulWidget {
  const CharactersPage({super.key, this.section});

  /// When set, only this section's characters show and new
  /// characters default to its type. Null keeps the legacy
  /// all-characters gallery (deep links/tests).
  final CharacterSection? section;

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

  /// Source filter: F-List / Wolfery / Local (or all). Like the
  /// type filter, it composes with the search query in
  /// [_filtered] — a character must pass all three to show.
  CharacterSource? _sourceFilter;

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
    setState(() {
      _charactersFuture = _repository.all();
    });
  }

  List<StudioCharacter> _filtered(List<StudioCharacter> characters) {
    return characters.where((character) {
      if (widget.section != null && !widget.section!.contains(character)) {
        return false;
      }
      if (_typeFilter != null && character.type != _typeFilter) {
        return false;
      }
      if (_sourceFilter != null &&
          CharacterSource.of(character) != _sourceFilter) {
        return false;
      }
      return characterMatchesQuery(character, _query);
    }).toList();
  }

  Future<void> _showAddMenu() =>
      showAddCharacterMenu(context, section: widget.section);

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
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(widget.section?.title ?? 'Characters'),
          actions: const [
            SectionFoldersButton(section: 'characters', label: 'Characters'),
            CharactersSourcesButton(),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddMenu,
        tooltip: 'Add character',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(section: 'characters', label: 'Characters'),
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
                        children: [
                          TextField(
                            controller: _searchController,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText:
                                  'Search name, nickname, species or tags',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          const SizedBox(height: 8),
                          CategorySegmentedButton<CharacterType?>(
                            segments: [
                              (
                                value: null,
                                label: 'All',
                                icon: Icons.select_all,
                              ),
                              for (final CharacterType type
                                  in CharacterType.values)
                                (
                                  value: type,
                                  label: type.label,
                                  icon: characterTypeIcon(type),
                                ),
                            ],
                            selected: _typeFilter,
                            onChanged: (value) =>
                                setState(() => _typeFilter = value),
                          ),
                          const SizedBox(height: 8),
                          // Source filter (like the galleries' source
                          // picker): where the character's profile came
                          // from — F-List, Wolfery, or Local when it was
                          // created by hand in the app.
                          HorizontalWheelScrollView(
                            child: Row(
                              children: [
                                ChoiceChip(
                                  label: const Text('All'),
                                  selected: _sourceFilter == null,
                                  onSelected: (_) =>
                                      setState(() => _sourceFilter = null),
                                ),
                                for (final CharacterSource source
                                    in CharacterSource.values) ...[
                                  const SizedBox(width: 8),
                                  ChoiceChip(
                                    label: Text(source.label),
                                    selected: _sourceFilter == source,
                                    onSelected: (_) =>
                                        setState(() => _sourceFilter = source),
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
                        builder: (context, _, _) => FutureBuilder<List<StudioCharacter>>(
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
                                            ? 'Add your OCs, fursonas, '
                                                  'ponysonas, roleplay characters '
                                                  'and mainstream characters — '
                                                  'with their stories, lore and '
                                                  'details.'
                                            : 'Try a different search or filter.',
                                        textAlign: TextAlign.center,
                                      ),
                                      if ((snapshot.data ?? []).isEmpty) ...[
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: _showAddMenu,
                                          icon: const Icon(Icons.add),
                                          label: const Text('Add character'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            // A mosaic, not a list, like the Custom
                            // Templates one: same 2-column grid and
                            // card proportions.
                            return GridView.builder(
                              padding: LimitedWidthLayout.of(
                                context,
                              ).padding.add(defaultActionListPadding),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    mainAxisSpacing: 8,
                                    crossAxisSpacing: 8,
                                    childAspectRatio: 0.75,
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
          ),
        ],
      ),
    );
  }

  /// One mosaic card: the character's first image as the cover,
  /// with the name and the type below — like a Custom Template
  /// card (name, type, cost). The image view stays
  /// [CharacterImageView], not `TemplateImageView`: template
  /// images resolve local files from the templates folder, while
  /// a character's local images live in the characters folder.
  /// No image means a placeholder tile (paw icon), never a
  /// broken tile.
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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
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
                          // A mainstream character shows its franchise
                          // under its name, like the fan-art character
                          // cards (name + franchise).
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
                  if (character.id != null)
                    SectionFolderItemMenuButton(
                      section: 'characters',
                      label: 'Characters',
                      itemId: '${character.id}',
                      compact: true,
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
