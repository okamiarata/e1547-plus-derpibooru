import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Builds an imported lore entry from a Feeds wiki search
/// result (WikiFur EN/ES, MLP Wiki — the wiki search already in
/// Feeds mode, reused here, not rebuilt): the article title
/// becomes the entry title, its summary the first text block,
/// and the article link the recorded source.
LoreEntry loreEntryFromWikiResult(WikiSearchResult result) {
  return LoreEntry(
    title: result.title,
    blocks: cleanWikiExcerpt(result.summary).isEmpty
        ? const []
        : [JournalBlock.text(cleanWikiExcerpt(result.summary))],
    source: LoreSource.imported,
    sourceUrl: result.url,
  );
}

/// Imported entry from the fetched destination article, so a
/// redirect imports the destination title/blocks/URL instead
/// of a REDIRECT stub.
LoreEntry loreEntryFromWikiArticle(WikiArticle article) {
  return LoreEntry(
    title: article.title,
    blocks: article.blocks,
    source: LoreSource.imported,
    sourceUrl: article.articleUrl,
  );
}

/// Title for a pasted wiki link: the last meaningful path
/// segment (or the `title`/`term` query), underscores as spaces.
String wikiTitleFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return url.trim();
  final String? queryTitle =
      uri.queryParameters['title'] ?? uri.queryParameters['term'];
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final String raw = (queryTitle != null && queryTitle.isNotEmpty)
      ? queryTitle
      : (segments.isEmpty ? uri.host : segments.last);
  return Uri.decodeComponent(raw).replaceAll('_', ' ').trim();
}

/// The known wiki (Feeds or Gallery) a pasted link belongs to,
/// matched by host, or null for an unknown wiki.
WikiSite? wikiSiteForUrl(String url, Iterable<WikiSite> sites) {
  final String? host = Uri.tryParse(url.trim())?.host.toLowerCase();
  if (host == null || host.isEmpty) return null;
  for (final WikiSite site in sites) {
    final Set<String> hosts = {
      if (site.sourceHost != null) site.sourceHost!.toLowerCase(),
      Uri.tryParse(site.articleUrl)?.host.toLowerCase() ?? '',
      Uri.tryParse(site.apiUrl)?.host.toLowerCase() ?? '',
    }..remove('');
    if (hosts.contains(host)) return site;
  }
  return null;
}

/// Import a new wiki entry by searching the Feeds/Gallery
/// wikis or pasting a wiki link (Okami 2026-12-12 §122);
/// returns the entry plus its NSFW mark, not yet saved.
Future<(LoreEntry, bool)?> showWikiImportDialog(
  BuildContext context, {
  String initialQuery = '',
}) => showDialog<(LoreEntry, bool)>(
  context: context,
  builder: (context) => _WikiImportDialog(initialQuery: initialQuery),
);

/// Add a link to an external wiki (title + URL), not yet saved.
Future<(LoreEntry, bool)?> showWikiLinkDialog(BuildContext context) =>
    showDialog<(LoreEntry, bool)>(
      context: context,
      builder: (context) => const _AddLoreLinkDialog(),
    );

/// Imports a NEW wiki (search or paste a link) or adds an
/// external wiki link, saves it and returns the saved entry
/// (§142: journals/notes put wikis this way, not only the
/// ones already imported in Fiction — the §122 flow).
/// [mode] is `'import'` or `'link'`; without it the user
/// chooses. An already-imported entry with the same source
/// URL is reused instead of duplicated.
Future<LoreEntry?> showWikiImportOrLink(
  BuildContext context, {
  String? mode,
  String initialQuery = '',
}) async {
  String? choice = mode;
  if (choice == null) {
    choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add wiki'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('import'),
            child: const ListTile(
              leading: Icon(Icons.download),
              title: Text('Import new wiki'),
              subtitle: Text(
                'Search the Feeds / Gallery wikis or paste a link',
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('link'),
            child: const ListTile(
              leading: Icon(Icons.link),
              title: Text('Add wiki link'),
              subtitle: Text('Title and URL of an external wiki'),
            ),
          ),
        ],
      ),
    );
  }
  if (choice == null || !context.mounted) return null;
  final (LoreEntry, bool)? imported = choice == 'import'
      ? await showWikiImportDialog(context, initialQuery: initialQuery)
      : await showWikiLinkDialog(context);
  if (imported == null || !context.mounted) return null;
  final StudioRepository repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<LoreEntry> entries = await repository.allLoreEntries();
  final LoreEntry? existing = entries
      .where(
        (entry) =>
            (imported.$1.sourceUrl?.isNotEmpty ?? false) &&
            entry.sourceUrl == imported.$1.sourceUrl,
      )
      .firstOrNull;
  if (existing != null) return existing;
  final int id = await repository.insertLoreEntry(imported.$1);
  await ContentMarks.instance.setElementNsfw('lore:$id', imported.$2);
  await repository.setFeedMarkFields(
    'lore:$id',
    nsfw: imported.$2,
    title: imported.$1.title,
  );
  return repository.getLoreEntry(id);
}

/// The Lore / Wiki section (round 25): lore about characters,
/// places and more, written with the same text/block engine as
/// Journals ([BlockEditor]).
///
/// Characters mode only (drawer entry near Stories — the
/// `/lore` route points here). Entries are local (written in
/// the app), imported from the Feeds wiki search (WikiFur EN/ES,
/// MLP Wiki) or links to external wikis (Fandom, WikiFur, D&D
/// Beyond…); [LoreSource] records which, per entry.
class LoreWikiPage extends StatefulWidget {
  const LoreWikiPage({super.key, this.autoAdd = false});

  /// Open the add menu on arrival (Fiction Home selector).
  final bool autoAdd;

  @override
  State<LoreWikiPage> createState() => _LoreWikiPageState();
}

class _LoreWikiPageState extends State<LoreWikiPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<LoreEntry>> _entriesFuture = _load();

  final TextEditingController _searchController = TextEditingController();

  LoreSource? _sourceFilter;

  String _query = '';

  Future<List<LoreEntry>> _load() => _repository.allLoreEntries();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAddMenu(context);
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _entriesFuture = _load();
    });
  }

  List<LoreEntry> _filtered(List<LoreEntry> entries) {
    final String query = _query.trim().toLowerCase();
    return entries.where((entry) {
      if (nsfwHiddenSwitch.value &&
          entry.id != null &&
          ContentMarks.instance.isElementNsfw('lore:${entry.id}')) {
        return false;
      }
      if (_sourceFilter != null && entry.source != _sourceFilter) {
        return false;
      }
      if (query.isEmpty) return true;
      final String haystack = [
        entry.title,
        entry.plainText,
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

  Future<void> _openDetail(LoreEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
      ),
    );
    _refresh();
  }

  Future<void> _openEditor([LoreEntry? entry]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => LoreEntryEditorPage(entry: entry),
      ),
    );
    _refresh();
  }

  Future<void> _importFromWiki() async {
    final (LoreEntry, bool)? imported = await showWikiImportDialog(context);
    if (imported == null || !mounted) return;
    final int id = await _repository.insertLoreEntry(imported.$1);
    if (mounted) {
      await chooseImportFolder(
        context,
        section: 'lore',
        label: 'Lore / Wiki',
        itemId: '$id',
      );
    }
    await ContentMarks.instance.setElementNsfw('lore:$id', imported.$2);
    await _repository.setFeedMarkFields(
      'lore:$id',
      nsfw: imported.$2,
      title: imported.$1.title,
    );
    final LoreEntry? saved = await _repository.getLoreEntry(id);
    if (saved != null && mounted) {
      await _openEditor(saved);
    }
    _refresh();
  }

  Future<void> _addLink() async {
    final (LoreEntry, bool)? entry = await showWikiLinkDialog(context);
    if (entry == null || !mounted) return;
    final int id = await _repository.insertLoreEntry(entry.$1);
    if (mounted) {
      await chooseImportFolder(
        context,
        section: 'lore',
        label: 'Lore / Wiki',
        itemId: '$id',
      );
    }
    await ContentMarks.instance.setElementNsfw('lore:$id', entry.$2);
    await _repository.setFeedMarkFields(
      'lore:$id',
      nsfw: entry.$2,
      title: entry.$1.title,
    );
    final LoreEntry? saved = await _repository.getLoreEntry(id);
    if (saved != null && mounted) {
      await _openDetail(saved);
    }
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(
          title: Text('Lore / Wiki'),
          actions: [
            SectionFoldersButton(section: 'lore', label: 'Lore / Wiki'),
            CharactersSourcesButton(),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddMenu(context),
        tooltip: 'Add lore entry',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(section: 'lore', label: 'Lore / Wiki'),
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
                              hintText: 'Search title or text',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) =>
                                setState(() => _query = value),
                          ),
                          const SizedBox(height: 8),
                          CategorySegmentedButton<LoreSource?>(
                            segments: [
                              (
                                value: null,
                                label: 'All',
                                icon: Icons.select_all,
                              ),
                              for (final LoreSource source in LoreSource.values)
                                (
                                  value: source,
                                  label: source.label,
                                  icon: switch (source) {
                                    LoreSource.local => Icons.folder_outlined,
                                    LoreSource.imported =>
                                      Icons.download_outlined,
                                    LoreSource.link => Icons.link,
                                  },
                                ),
                            ],
                            selected: _sourceFilter,
                            onChanged: (value) =>
                                setState(() => _sourceFilter = value),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ValueListenableBuilder<int>(
                        valueListenable: StudioRepository.version,
                        builder: (context, _, _) => FutureBuilder<List<LoreEntry>>(
                          future: _entriesFuture,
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
                                title: Text('Failed to load lore entries'),
                              );
                            }
                            final List<LoreEntry> entries = _filtered(
                              snapshot.data ?? [],
                            );
                            if (entries.isEmpty) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.menu_book, size: 48),
                                      const SizedBox(height: 16),
                                      Text(
                                        (snapshot.data ?? []).isEmpty
                                            ? 'No lore yet'
                                            : 'No entries match',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Write lore about characters, places '
                                        'and more — or import it from a wiki.',
                                        textAlign: TextAlign.center,
                                      ),
                                      if ((snapshot.data ?? []).isEmpty) ...[
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: () => _openEditor(),
                                          icon: const Icon(Icons.add),
                                          label: const Text('Write an entry'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            return ListView.builder(
                              padding: LimitedWidthLayout.of(
                                context,
                              ).padding.add(defaultActionListPadding),
                              itemCount: entries.length,
                              itemBuilder: (context, index) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _loreTile(entries[index]),
                              ),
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

  Future<void> _showAddMenu(BuildContext context) async {
    final String? choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add lore entry'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('local'),
            child: const ListTile(
              leading: Icon(Icons.edit),
              title: Text('Write an entry'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('import'),
            child: const ListTile(
              leading: Icon(Icons.download),
              title: Text('Import from a wiki'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('book'),
            child: const ListTile(
              leading: Icon(Icons.menu_book),
              title: Text('Import EPUB / PDF'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('link'),
            child: const ListTile(
              leading: Icon(Icons.link),
              title: Text('Add a link to a wiki'),
            ),
          ),
        ],
      ),
    );
    switch (choice) {
      case 'local':
        await _openEditor();
      case 'import':
        await _importFromWiki();
      case 'book':
        await importBookToLore(context);
        _refresh();
      case 'link':
        await _addLink();
    }
  }

  Widget _loreTile(LoreEntry entry) {
    // Same shared wiki Card as Feeds Wikis / Gallery Wiki /
    // Journal: cover first, like + "+" actions, no reorder
    // on like (entry order is the stored order).
    return WikiArticleCard(
      key: ValueKey('lore-${entry.id}'),
      title: entry.title,
      wikiName: entry.sourceUrl == null
          ? entry.source.label
          : '${entry.source.label} · '
                '${Uri.tryParse(entry.sourceUrl!)?.host ?? entry.sourceUrl}',
      url: entry.sourceUrl ?? 'lore://${entry.id}',
      summary: entry.plainText,
      imageUrl: entry.coverImageUrl,
      footerText: DateFormatting.named(entry.updatedAt),
      markKeyOverride: 'lore:${entry.id}',
      // §389: folder options inside the "+" menu, no ⋮.
      extraMenuItems: entry.id == null
          ? const []
          : const [
              PopupMenuItem<String>(
                value: 'folder-move',
                child: Row(
                  children: [
                    Icon(Icons.drive_file_move_outline),
                    SizedBox(width: 16),
                    Flexible(child: Text('Move to…')),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'folder-remove',
                child: Row(
                  children: [
                    Icon(Icons.folder_off_outlined),
                    SizedBox(width: 16),
                    Flexible(child: Text('Remove from folder')),
                  ],
                ),
              ),
            ],
      onExtraAction: entry.id == null
          ? null
          : (action) async {
              if (action == 'folder-move') {
                await moveSectionItemToFolder(
                  context,
                  section: 'lore',
                  label: 'Lore / Wiki',
                  itemId: '${entry.id}',
                );
              } else if (action == 'folder-remove') {
                await removeSectionItemFromFolder(
                  section: 'lore',
                  itemId: '${entry.id}',
                );
              }
            },
      onTap: () {
        final String? source = entry.sourceUrl;
        if (source != null && source.startsWith('pdf:')) {
          openStoredBook(context, source.substring(4));
        } else {
          _openDetail(entry);
        }
      },
    );
  }
}

/// The detail page of one lore entry: source, linked entities
/// and the ordered blocks.
class LoreEntryDetailPage extends StatefulWidget {
  const LoreEntryDetailPage({super.key, required this.entryId});

  final int entryId;

  @override
  State<LoreEntryDetailPage> createState() => _LoreEntryDetailPageState();
}

class _LoreEntryDetailPageState extends State<LoreEntryDetailPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<LoreEntry?> _entryFuture = _load();

  Future<LoreEntry?> _load() => _repository.getLoreEntry(widget.entryId);

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _entryFuture = _load();
    });
  }

  Future<void> _openEditor(LoreEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => LoreEntryEditorPage(entry: entry),
      ),
    );
    _refresh();
  }

  Future<void> _confirmDelete(LoreEntry entry) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${entry.title}?'),
        content: const Text(
          'This deletes the lore entry. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteLoreEntry(entry.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LoreEntry?>(
      future: _entryFuture,
      builder: (context, snapshot) {
        final LoreEntry? entry = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }
        if (entry == null) {
          return const Scaffold(
            appBar: TransparentAppBar(
              child: DefaultAppBar(title: Text('Lore entry')),
            ),
            drawer: RouterDrawer(),
            body: Center(child: Text('This entry no longer exists.')),
          );
        }
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(entry.title),
              actions: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  tooltip: 'Edit entry',
                  onPressed: () => _openEditor(entry),
                ),
                IconButton(
                  icon: const Icon(Icons.delete),
                  tooltip: 'Delete entry',
                  onPressed: () => _confirmDelete(entry),
                ),
              ],
            ),
          ),
          drawer: const RouterDrawer(),
          body: LimitedWidthLayout.builder(
            builder: (context) => ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                Row(
                  children: [
                    Chip(label: Text(entry.source.label)),
                    const SizedBox(width: 8),
                    Text(
                      DateFormatting.named(entry.updatedAt),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
                if (entry.sourceUrl != null) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => openInlineLink(context, entry.sourceUrl!),
                    icon: const Icon(Icons.menu_book),
                    label: Text(
                      entry.source == LoreSource.link
                          ? 'Open wiki'
                          : 'Open source article',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    Uri.tryParse(entry.sourceUrl!)?.host ?? entry.sourceUrl!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (entry.linkedEntities.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('About', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  _LinkedEntitiesRow(entities: entry.linkedEntities),
                ],
                const SizedBox(height: 16),
                BlockListView(
                  blocks: entry.blocks,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The linked characters of a lore entry, as tappable chips.
class _LinkedEntitiesRow extends StatelessWidget {
  const _LinkedEntitiesRow({required this.entities});

  final List<LoreLinkedEntity> entities;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final LoreLinkedEntity entity in entities)
          if (entity.type == 'character' && entity.id != null)
            _CharacterEntityChip(characterId: entity.id!),
      ],
    );
  }
}

class _CharacterEntityChip extends StatelessWidget {
  const _CharacterEntityChip({required this.characterId});

  final int characterId;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StudioCharacter?>(
      future: CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      ).get(characterId),
      builder: (context, snapshot) {
        final StudioCharacter? character = snapshot.data;
        if (character == null) return const SizedBox.shrink();
        return ActionChip(
          avatar: const Icon(Icons.person, size: 18),
          label: Text(character.name),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) =>
                  CharacterDetailPage(characterId: character.id!),
            ),
          ),
        );
      },
    );
  }
}

/// Adds a new lore entry or edits an existing one, on the
/// shared block engine.
class LoreEntryEditorPage extends StatefulWidget {
  const LoreEntryEditorPage({super.key, this.entry});

  final LoreEntry? entry;

  @override
  State<LoreEntryEditorPage> createState() => _LoreEntryEditorPageState();
}

class _LoreEntryEditorPageState extends State<LoreEntryEditorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _titleController = TextEditingController(
    text: widget.entry?.title ?? '',
  );

  late List<JournalBlock> _blocks = widget.entry?.blocks ?? const [];

  late List<LoreLinkedEntity> _entities =
      widget.entry?.linkedEntities ?? const [];

  bool _saving = false;
  late bool _nsfw =
      widget.entry?.id != null &&
      ContentMarks.instance.isElementNsfw('lore:${widget.entry!.id}');

  String? _formError;

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the entry a title.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final LoreEntry entry = LoreEntry(
        id: widget.entry?.id,
        title: title,
        blocks: _blocks,
        linkedEntities: _entities,
        source: widget.entry?.source ?? LoreSource.local,
        sourceUrl: widget.entry?.sourceUrl,
        createdAt: widget.entry?.createdAt,
        updatedAt: widget.entry?.updatedAt,
      );
      if (entry.id == null) {
        final int newId = await _repository.insertLoreEntry(entry);
        await ContentMarks.instance.setElementNsfw('lore:$newId', _nsfw);
      } else {
        await _repository.updateLoreEntry(entry);
        if (entry.id != null)
          await ContentMarks.instance.setElementNsfw('lore:${entry.id}', _nsfw);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the entry: $e';
      });
    }
  }

  Future<void> _addCharacter() async {
    final List<StudioCharacter> characters = await CharacterRepository(
      database: context.read<AppStorage>().sqlite,
    ).all();
    if (!mounted) return;
    final int? id = await showDialog<int>(
      context: context,
      builder: (context) => _LoreCharacterPickerDialog(characters: characters),
    );
    if (id == null) return;
    setState(() {
      if (!_entities.any(
        (entity) => entity.type == 'character' && entity.id == id,
      )) {
        _entities = [..._entities, LoreLinkedEntity(type: 'character', id: id)];
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.entry == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New lore entry' : 'Edit lore entry'),
          actions: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: _nsfw,
                  onChanged: (v) => setState(() => _nsfw = v ?? false),
                ),
                const Text('NSFW'),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save entry',
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          children: [
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                labelText: 'Title *',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            if (widget.entry?.source != null &&
                widget.entry!.source != LoreSource.local) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Chip(label: Text(widget.entry!.source.label)),
                  if (widget.entry!.sourceUrl != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.entry!.sourceUrl!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'About (characters)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final LoreLinkedEntity entity in _entities)
                  if (entity.type == 'character' && entity.id != null)
                    _EditableCharacterChip(
                      characterId: entity.id!,
                      onDelete: () => setState(() {
                        _entities = _entities
                            .where((other) => other != entity)
                            .toList();
                      }),
                    ),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('Add character'),
                  onPressed: _saving ? null : _addCharacter,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Content', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            BlockEditor(
              initialBlocks: _blocks,
              onChanged: (blocks) => setState(() => _blocks = blocks),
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
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Saving…' : 'Save entry'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _EditableCharacterChip extends StatelessWidget {
  const _EditableCharacterChip({
    required this.characterId,
    required this.onDelete,
  });

  final int characterId;

  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StudioCharacter?>(
      future: CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      ).get(characterId),
      builder: (context, snapshot) {
        final StudioCharacter? character = snapshot.data;
        if (character == null) return const SizedBox.shrink();
        return InputChip(
          avatar: const Icon(Icons.person, size: 18),
          label: Text(character.name),
          onDeleted: onDelete,
        );
      },
    );
  }
}

/// Picks one character to link to a lore entry.
class _LoreCharacterPickerDialog extends StatefulWidget {
  const _LoreCharacterPickerDialog({required this.characters});

  final List<StudioCharacter> characters;

  @override
  State<_LoreCharacterPickerDialog> createState() =>
      _LoreCharacterPickerDialogState();
}

class _LoreCharacterPickerDialogState
    extends State<_LoreCharacterPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final String query = _query.trim().toLowerCase();
    final List<StudioCharacter> filtered = widget.characters.where((character) {
      if (query.isEmpty) return true;
      return query
          .split(RegExp(r'\s+'))
          .every((word) => character.name.toLowerCase().contains(word));
    }).toList();
    return AlertDialog(
      title: const Text('Pick a character'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search',
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: filtered.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No characters yet.'),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final StudioCharacter character = filtered[index];
                        return ListTile(
                          title: Text(character.name),
                          subtitle: Text(character.type.label),
                          onTap: () => Navigator.of(context).pop(character.id),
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
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Imports a lore entry from the Feeds wiki search (WikiFur
/// EN/ES, MLP Wiki): pick a wiki, search, pick a result. The
/// search itself is [WikiClient] — the same one Feeds uses.
class _WikiImportDialog extends StatefulWidget {
  const _WikiImportDialog({this.initialQuery = ''});

  /// Prefilled search (the character name from Link wiki).
  final String initialQuery;

  @override
  State<_WikiImportDialog> createState() => _WikiImportDialogState();
}

class _WikiImportDialogState extends State<_WikiImportDialog> {
  final WikiClient _client = WikiClient();

  WikiSite _wiki = builtInWikiSites.first;

  List<WikiSite> _customWikis = const [];

  bool _importing = false;

  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );

  final TextEditingController _linkController = TextEditingController();

  List<WikiSearchResult> _results = const [];

  bool _searching = false;

  String? _error;
  bool _nsfw = false;

  @override
  void initState() {
    super.initState();
    _loadCustomWikis();
  }

  Future<void> _loadCustomWikis() async {
    try {
      await JsonSourceSpecs.instance.load();
      final List<CustomWiki> customs = await StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).allCustomWikis();
      if (!mounted) return;
      setState(
        () => _customWikis = [
          ...customs.map((wiki) => wiki.asSite),
          ...WikiSite.jsonSourceSites(),
        ],
      );
    } on Object catch (_) {
      // Built-ins still work without the custom list.
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _linkController.dispose();
    super.dispose();
  }

  Future<void> _pick(WikiSearchResult result) async {
    setState(() {
      _importing = true;
      _error = null;
    });
    try {
      final WikiArticle article = await fetchWikiSearchResult(
        result,
        wikiClient: _client,
      );
      if (!mounted) return;
      Navigator.of(context).pop((loreEntryFromWikiArticle(article), _nsfw));
    } on Object catch (_) {
      if (!mounted) return;
      // A fetch failure still imports the summary rather than
      // losing the pick entirely.
      Navigator.of(context).pop((loreEntryFromWikiResult(result), _nsfw));
    }
  }

  /// Paste a wiki link: a known Feeds/Gallery wiki imports
  /// its article; an unknown wiki still imports as a link
  /// entry, never losing the paste.
  Future<void> _importFromLink() async {
    final String url = _linkController.text.trim();
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      setState(() => _error = 'Paste a wiki link (https://…).');
      return;
    }
    setState(() {
      _importing = true;
      _error = null;
    });
    final WikiSite? site = wikiSiteForUrl(url, [
      ...builtInWikiSites,
      ..._customWikis,
    ]);
    if (site != null) {
      try {
        final WikiArticle? article = await fetchWikiArticleForSite(
          site,
          wikiTitleFromUrl(url),
          wikiClient: _client,
        );
        if (!mounted) return;
        if (article != null) {
          Navigator.of(context).pop((loreEntryFromWikiArticle(article), _nsfw));
          return;
        }
      } on Object catch (_) {
        // Falls through to the link entry below.
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop((
      LoreEntry(
        title: wikiTitleFromUrl(url),
        source: LoreSource.link,
        sourceUrl: url,
      ),
      _nsfw,
    ));
  }

  Future<void> _search() async {
    final String query = _searchController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final List<WikiSearchResult> results = await searchWikiSite(
        _wiki,
        query,
        wikiClient: _client,
      );
      if (!mounted) return;
      setState(() {
        _results = results;
        _searching = false;
        _nsfw = results.any(
          (result) => nsfwSuggested(tags: [result.title, result.summary]),
        );
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import from a wiki'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<WikiSite>(
              initialValue: _wiki,
              decoration: const InputDecoration(
                labelText: 'Wiki',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final WikiSite site in [
                  ...builtInWikiSites,
                  ..._customWikis,
                ])
                  DropdownMenuItem<WikiSite>(
                    value: site,
                    child: Text(site.name),
                  ),
              ],
              onChanged: (site) {
                if (site != null) setState(() => _wiki = site);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search the wiki',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 12),
            NsfwImportCheckbox(
              value: _nsfw,
              onChanged: (value) => setState(() => _nsfw = value),
            ),
            FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: const Icon(Icons.search),
              label: Text(_searching ? 'Searching…' : 'Search'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _linkController,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.link),
                hintText: 'Or paste a wiki link',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _importFromLink(),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _importing ? null : _importFromLink,
              icon: const Icon(Icons.download),
              label: const Text('Import from link'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 8),
            Flexible(
              child: _searching || _importing
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: HexagonalLoadingIndicator(),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final WikiSearchResult result = _results[index];
                        return WikiSearchResultCard(
                          key: ValueKey(result.url),
                          result: result,
                          showActions: false,
                          onTap: _importing ? null : () => _pick(result),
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
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Adds a lore entry that is a link to an external wiki
/// (Fandom, WikiFur, D&D Beyond…): title + URL, source `link`.
class _AddLoreLinkDialog extends StatefulWidget {
  const _AddLoreLinkDialog();

  @override
  State<_AddLoreLinkDialog> createState() => _AddLoreLinkDialogState();
}

class _AddLoreLinkDialogState extends State<_AddLoreLinkDialog> {
  final TextEditingController _titleController = TextEditingController();

  final TextEditingController _urlController = TextEditingController();

  String? _error;
  bool _nsfw = false;

  @override
  void dispose() {
    _titleController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a link to a wiki'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _titleController,
            decoration: const InputDecoration(
              labelText: 'Title *',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _urlController,
            decoration: InputDecoration(
              labelText: 'Wiki URL *',
              hintText: 'https://…',
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
            keyboardType: TextInputType.url,
            onChanged: (value) =>
                setState(() => _nsfw = nsfwSuggested(tags: [value])),
          ),
          NsfwImportCheckbox(
            value: _nsfw,
            onChanged: (value) => setState(() => _nsfw = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final String title = _titleController.text.trim();
            final String url = _urlController.text.trim();
            if (title.isEmpty || url.isEmpty) {
              setState(
                () => _error = title.isEmpty
                    ? 'Give the entry a title.'
                    : 'Paste the wiki URL.',
              );
              return;
            }
            final Uri? uri = Uri.tryParse(url);
            if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
              setState(() => _error = 'That does not look like a URL.');
              return;
            }
            Navigator.of(context).pop((
              LoreEntry(title: title, source: LoreSource.link, sourceUrl: url),
              _nsfw,
            ));
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
