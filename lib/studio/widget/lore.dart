import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §495: the original URL that may travel in a Share/Export
/// document — http(s) only, sanitized by [Share.sanitizeUrl]
/// (userinfo and secret query parameters stripped). Local
/// lore (`lore:<id>`), imported books (`pdf:<path>`) and any
/// other internal scheme have no original link to share, so
/// they export as text/documents instead of leaking an
/// internal identifier or file path.
String? shareableOriginalUrl(String? raw) {
  final String value = raw?.trim() ?? '';
  final Uri? uri = Uri.tryParse(value);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  return Share.sanitizeUrl(value);
}

/// §495: linked text runs as Markdown — a run with an
/// http(s) link keeps it (sanitized), an internal link keeps
/// only its words.
String _exportSpans(List<JournalTextSpan> spans, String fallback) {
  if (spans.isEmpty) return fallback;
  return spans.map((span) {
    final String? url = shareableOriginalUrl(span.url);
    if (url == null || span.text.trim().isEmpty) return span.text;
    return '[${span.text.replaceAll('[', '').replaceAll(']', '')}]($url)';
  }).join();
}

/// §495: the complete exportable body of ordered journal
/// blocks (the Lore/Wiki, wiki-article and fanfic-chapter
/// content — those models carry no `exportBody` of their
/// own, unlike [StudioNote]): text with its links, headings,
/// images with captions, grids, tables (with cell links and
/// cell elements), link/video/music/post blocks and the
/// caption or label of linked-element blocks, in block
/// order. Internal ids (character/reference/lore/folder/
/// creator-item rows, stored file names) never travel.
String journalBlocksExportBody(List<JournalBlock> blocks) {
  final List<String> parts = [];

  void addImage(JournalBlock block) {
    final String value = block.imageValue.trim();
    if (value.isEmpty) return;
    final String caption = (block.imageCaption ?? '').trim();
    final String source = shareableOriginalUrl(value) ?? value;
    parts.add('![$caption]($source)');
    if (caption.isNotEmpty) parts.add('*$caption*');
  }

  void addBlock(JournalBlock block) {
    switch (block.type) {
      case JournalBlockType.text:
        final String text = _exportSpans(block.textSpans, block.text).trim();
        if (text.isNotEmpty) parts.add(text);
      case JournalBlockType.heading:
        final String text = _exportSpans(block.textSpans, block.text).trim();
        if (text.isNotEmpty) {
          parts.add('${'#' * block.headingLevel} $text');
        }
      case JournalBlockType.image:
        addImage(block);
      case JournalBlockType.grid:
        for (final JournalBlock element in block.gridElements) {
          addBlock(element);
        }
        final String caption = (block.blockCaption ?? '').trim();
        if (caption.isNotEmpty) parts.add('*$caption*');
      case JournalBlockType.table:
        final List<List<String>> rows = block.tableRows;
        if (rows.isNotEmpty) {
          final List<List<List<JournalTextSpan>>> cellSpans =
              block.tableCellSpans;
          String cell(int r, int c) {
            final String raw = c < rows[r].length ? rows[r][c] : '';
            final List<JournalTextSpan> spans =
                r < cellSpans.length && c < cellSpans[r].length
                ? cellSpans[r][c]
                : const [];
            return _exportSpans(
              spans,
              raw,
            ).replaceAll('|', r'\|').replaceAll('\n', ' ').trim();
          }

          final int width = rows
              .map((row) => row.length)
              .fold(0, (a, b) => a > b ? a : b);
          if (width > 0) {
            parts.add([for (int c = 0; c < width; c++) cell(0, c)].join(' | '));
            parts.add([for (int c = 0; c < width; c++) '---'].join(' | '));
            for (int r = 1; r < rows.length; r++) {
              parts.add(
                [for (int c = 0; c < width; c++) cell(r, c)].join(' | '),
              );
            }
          }
          // Elements living inside cells (images, links…)
          // travel after the table instead of vanishing.
          for (final List<List<JournalBlock>> row in block.tableCellBlocks) {
            for (final List<JournalBlock> cellBlocks in row) {
              for (final JournalBlock element in cellBlocks) {
                addBlock(element);
              }
            }
          }
        }
        final String caption = (block.blockCaption ?? '').trim();
        if (caption.isNotEmpty) parts.add('*$caption*');
      case JournalBlockType.link:
        final String? url = shareableOriginalUrl(block.linkUrl);
        final String title = (block.linkTitle ?? '').trim();
        if (url != null) {
          parts.add('[${title.isEmpty ? url : title}]($url)');
        } else if (title.isNotEmpty) {
          parts.add(title);
        }
        final String description = (block.linkDescription ?? '').trim();
        if (description.isNotEmpty) parts.add(description);
      case JournalBlockType.video:
      case JournalBlockType.music:
      case JournalBlockType.post:
        final String? url = shareableOriginalUrl(
          block.type == JournalBlockType.post ? block.postUrl : block.videoUrl,
        );
        final String label = (block.blockCaption ?? block.musicTitle ?? '')
            .trim();
        if (url != null) {
          parts.add('[${label.isEmpty ? block.type.label : label}]($url)');
        } else if (label.isNotEmpty) {
          parts.add(label);
        }
      case JournalBlockType.file:
        // The user's label travels; the stored file name
        // (an internal path) does not.
        final String caption = (block.blockCaption ?? '').trim();
        parts.add(caption.isEmpty ? block.fileTitle : caption);
      case JournalBlockType.character:
      case JournalBlockType.reference:
      case JournalBlockType.context:
      case JournalBlockType.folder:
      case JournalBlockType.comic:
      case JournalBlockType.material:
      case JournalBlockType.template:
      case JournalBlockType.work:
      case JournalBlockType.manual:
        final String caption = (block.blockCaption ?? '').trim();
        if (caption.isNotEmpty) parts.add('**$caption**');
    }
  }

  for (final JournalBlock block in blocks) {
    addBlock(block);
  }
  return parts.join('\n\n');
}

/// §495: every image of ordered journal blocks for export —
/// [extra] covers first, then image/grid/table-cell images
/// and video/music posters, deduplicated. http(s) sources
/// are sanitized; local file names stay as references (the
/// document builders embed them when the file resolves).
List<String> journalBlocksExportImages(
  List<JournalBlock> blocks, {
  Iterable<String?> extra = const [],
}) {
  final Set<String> images = {
    for (final String? image in extra)
      if (image != null && image.trim().isNotEmpty)
        shareableOriginalUrl(image) ?? image.trim(),
  };

  void collect(JournalBlock block) {
    switch (block.type) {
      case JournalBlockType.image:
        final String value = block.imageValue.trim();
        if (value.isNotEmpty) {
          images.add(shareableOriginalUrl(value) ?? value);
        }
      case JournalBlockType.grid:
        for (final JournalBlock element in block.gridElements) {
          collect(element);
        }
      case JournalBlockType.table:
        for (final List<List<JournalBlock>> row in block.tableCellBlocks) {
          for (final List<JournalBlock> cellBlocks in row) {
            for (final JournalBlock element in cellBlocks) {
              collect(element);
            }
          }
        }
      case JournalBlockType.video:
      case JournalBlockType.music:
        final String poster = (block.videoPoster ?? '').trim();
        if (poster.isNotEmpty) {
          images.add(shareableOriginalUrl(poster) ?? poster);
        }
      default:
        break;
    }
  }

  for (final JournalBlock block in blocks) {
    collect(block);
  }
  return images.toList();
}

/// §495: the complete exportable body of one lore entry —
/// its blocks, preceded by the linked characters' names
/// ("About: …") when [characterName] resolves them. Lore
/// entries carry no tags of their own; the linked entities
/// are their metadata, so they travel in the body.
Future<String> loreEntryExportBody(
  LoreEntry entry, {
  Future<String?> Function(int characterId)? characterName,
}) async {
  final List<String> names = [];
  if (characterName != null) {
    for (final LoreLinkedEntity entity in entry.linkedEntities) {
      if (entity.type != 'character' || entity.id == null) continue;
      final String? name = await characterName(entity.id!);
      if (name != null && name.trim().isNotEmpty) names.add(name.trim());
    }
  }
  final String blocksBody = journalBlocksExportBody(entry.blocks);
  return [
    if (names.isNotEmpty) 'About: ${names.join(', ')}',
    if (blocksBody.isNotEmpty) blocksBody,
  ].join('\n\n');
}

/// §495: Share/Export one lore entry through the shared
/// document chooser (original link when it has one, else
/// text, or a complete Markdown/PDF/EPUB document). Used by
/// the entry detail and by the editor, which passes the
/// current draft as [entry] so Share/Export carry what is
/// on screen, not the last saved copy.

/// §538: lore ⋮ options for Home tiles (Share / Export /
/// Open; Edit/Delete stay in the entry's "+" menu).
class LoreOptionsButton extends StatelessWidget {
  const LoreOptionsButton({super.key, required this.entry});

  final LoreEntry entry;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert, color: Colors.white),
    tooltip: context.tr('Lore options'),
    padding: const EdgeInsets.all(6),
    onSelected: (choice) async {
      switch (choice) {
        case 'open':
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => LoreEntryDetailPage(entryId: entry.id!),
            ),
          );
        case 'share':
        case 'export':
          await shareOrExportLoreEntry(
            context,
            entry,
            export: choice == 'export',
            characterName: (id) async => (await CharacterRepository(
              database: context.read<AppStorage>().sqlite,
            ).get(id))?.name,
          );
      }
    },
    itemBuilder: (context) => [
      PopupMenuItem<String>(value: 'open', child: Text(context.tr('Open'))),
      Share.popupMenuItem(context: context),
      Share.exportPopupMenuItem(context: context),
    ],
  );
}

Future<void> shareOrExportLoreEntry(
  BuildContext context,
  LoreEntry entry, {
  required bool export,
  Future<String?> Function(int characterId)? characterName,
}) async {
  final String body = await loreEntryExportBody(
    entry,
    characterName: characterName,
  );
  if (!context.mounted) return;
  await Share.chooseDocument(
    context,
    export: export,
    title: entry.title,
    subtitle: entry.source.label,
    url: shareableOriginalUrl(entry.sourceUrl),
    body: body.isEmpty ? null : body,
    imageUrls: journalBlocksExportImages(
      entry.blocks,
      extra: [entry.coverImageUrl],
    ),
  );
}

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
        title: Text(context.tr('Add wiki')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('import'),
            child: ListTile(
              leading: Icon(Icons.download),
              title: Text(context.tr('Import new wiki')),
              subtitle: Text(
                context.tr('Search the Feeds / Gallery wikis or paste a link'),
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('link'),
            child: ListTile(
              leading: Icon(Icons.link),
              title: Text(context.tr('Add wiki link')),
              subtitle: Text(context.tr('Title and URL of an external wiki')),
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
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddMenu(context),
        tooltip: context.tr('Add lore entry'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(section: 'lore', label: 'Lore / Wiki'),
          Expanded(
            // §1114: Lore/Wiki fills the content width
            // like Stories/Fanfics (§1113), never the
            // 600px column; entries use the shared
            // responsive delegate (phone keeps 2).
            child: LimitedWidthLayout.builder(
              maxWidth: double.infinity,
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
                            decoration: InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: context.tr('Search title or text'),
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
                                label: context.tr('All'),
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
                              return IconMessage(
                                icon: Icon(Icons.warning_amber),
                                title: Text(
                                  context.tr('Failed to load lore entries'),
                                ),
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
                                      Text(
                                        context.tr(
                                          'Write lore about characters, places and more — or import it from a wiki.',
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      if ((snapshot.data ?? []).isEmpty) ...[
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: () => _openEditor(),
                                          icon: const Icon(Icons.add),
                                          label: Text(
                                            context.tr('Write an entry'),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            // §1114: the same wiki Cards in
                            // responsive columns, never one
                            // stretched full-width column.
                            // 188 = the Card's 180px cover
                            // plus its margins.
                            return GridView.builder(
                              padding: LimitedWidthLayout.of(
                                context,
                              ).padding.add(defaultActionListPadding),
                              gridDelegate: homeGridDelegate(
                                context,
                                LimitedWidthLayout.of(context).contentWidth,
                                mainAxisExtent: 188,
                              ),
                              itemCount: entries.length,
                              itemBuilder: (context, index) =>
                                  _loreTile(entries[index]),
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
        title: Text(context.tr('Add lore entry')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('local'),
            child: ListTile(
              leading: Icon(Icons.edit),
              title: Text(context.tr('Write an entry')),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('import'),
            child: ListTile(
              leading: Icon(Icons.download),
              title: Text(context.tr('Import from a wiki')),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('book'),
            child: ListTile(
              leading: Icon(Icons.menu_book),
              title: Text(context.tr('Import EPUB / PDF')),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('link'),
            child: ListTile(
              leading: Icon(Icons.link),
              title: Text(context.tr('Add a link to a wiki')),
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
      // §495: Share/Export in the "+" carry the complete
      // entry (all blocks + images), never only the plain
      // text preview, and never a fake `lore:<id>` /
      // `pdf:<path>` original link. The loader resolves the
      // linked characters' names at share time.
      shareBody: journalBlocksExportBody(entry.blocks),
      shareImages: journalBlocksExportImages(
        entry.blocks,
        extra: [entry.coverImageUrl],
      ),
      shareUrl: shareableOriginalUrl(entry.sourceUrl),
      shareContentLoader: () async => (
        body: await loreEntryExportBody(
          entry,
          characterName: (id) async => (await CharacterRepository(
            database: context.read<AppStorage>().sqlite,
          ).get(id))?.name,
        ),
        imageUrls: journalBlocksExportImages(
          entry.blocks,
          extra: [entry.coverImageUrl],
        ),
        tags: const <String>[],
        url: shareableOriginalUrl(entry.sourceUrl),
      ),
      footerText: DateFormatting.named(entry.updatedAt),
      markKeyOverride: 'lore:${entry.id}',
      // §389: folder options inside the "+" menu, no ⋮.
      extraMenuItems: entry.id == null
          ? []
          : [
              PopupMenuItem<String>(
                value: 'folder-move',
                child: Row(
                  children: [
                    Icon(Icons.drive_file_move_outline),
                    SizedBox(width: 16),
                    Flexible(child: Text(context.tr('Move to…'))),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'folder-remove',
                child: Row(
                  children: [
                    Icon(Icons.folder_off_outlined),
                    SizedBox(width: 16),
                    Flexible(child: Text(context.tr('Remove from folder'))),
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
        content: Text(
          context.tr('This deletes the lore entry. This cannot be undone.'),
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
          return Scaffold(
            appBar: TransparentAppBar(
              child: DefaultAppBar(title: Text(context.tr('Lore entry'))),
            ),
            drawer: routerDrawerFor(context),
            body: Center(
              child: Text(context.tr('This entry no longer exists.')),
            ),
          );
        }
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(entry.title),
              actions: [
                // §654: same shared like as section/Home.
                if (entry.id != null)
                  FictionLikeButton(
                    markKey: loreMarkKey(entry.id!),
                    title: entry.title,
                  ),
                // §495: everything lives in the "+" (the
                // Lore/Wiki rule — no ⋮): Share/Export of
                // the complete entry beside Edit/Delete.
                PopupMenuButton<String>(
                  icon: const Icon(Icons.add),
                  tooltip: context.tr('More options'),
                  onSelected: (choice) async {
                    switch (choice) {
                      case 'share':
                      case 'export':
                        await shareOrExportLoreEntry(
                          context,
                          entry,
                          export: choice == 'export',
                          characterName: (id) async =>
                              (await CharacterRepository(
                                database: context.read<AppStorage>().sqlite,
                              ).get(id))?.name,
                        );
                      case 'edit':
                        await _openEditor(entry);
                      case 'delete':
                        await _confirmDelete(entry);
                    }
                  },
                  itemBuilder: (context) => [
                    Share.popupMenuItem(context: context),
                    Share.exportPopupMenuItem(context: context),
                    PopupMenuItem<String>(
                      value: 'edit',
                      child: Row(
                        children: [
                          const Icon(Icons.edit_outlined),
                          const SizedBox(width: 16),
                          Flexible(child: Text(context.tr('Edit entry'))),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'delete',
                      child: Row(
                        children: [
                          const Icon(Icons.delete_outline),
                          const SizedBox(width: 16),
                          Flexible(child: Text(context.tr('Delete entry'))),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          drawer: routerDrawerFor(context),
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
                  Text(
                    context.tr('About'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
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

class _LoreEntryEditorPageState extends State<LoreEntryEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<LoreEntryEditorPage> {
  @override
  String get draftKey => widget.entry?.id != null
      ? 'editor_draft_1083_lore_edit_${widget.entry!.id}'
      : 'editor_draft_1083_lore_new';

  @override
  bool get draftIsNew => widget.entry == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'title': _titleController.text,
    'blocks': journalBlocksToJson(_blocks),
    'entities': _entities.map((e) => e.toJson()).toList(),
    'nsfw': _nsfw,
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    _titleController.text = json['title'] as String? ?? '';
    setState(() {
      _blocks = journalBlocksFromJson(json['blocks'] as String?);
      _entities = [
        for (final Object? e in (json['entities'] as List? ?? const []))
          if (e is Map)
            LoreLinkedEntity.fromJson(e.map((k, v) => MapEntry('$k', v))),
      ];
      _nsfw = json['nsfw'] as bool? ?? false;
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      (json['title'] as String? ?? '').trim().isEmpty &&
      journalBlocksFromJson(
        json['blocks'] as String?,
      ).every((b) => b.text.trim().isEmpty) &&
      ((json['entities'] as List?) ?? const []).isEmpty;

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
      await finishDraft();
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
    scheduleDraftAutosave();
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
                  onChanged: (v) {
                    setState(() => _nsfw = v ?? false);
                    scheduleDraftAutosave();
                  },
                ),
                const Text('NSFW'),
              ],
            ),
            // §495: Share/Export in the "+" carry the
            // current draft, not the last saved copy.
            PopupMenuButton<String>(
              icon: const Icon(Icons.add),
              tooltip: context.tr('More options'),
              onSelected: (choice) async {
                await shareOrExportLoreEntry(
                  context,
                  LoreEntry(
                    id: widget.entry?.id,
                    title: _titleController.text.trim().isEmpty
                        ? context.tr('Lore entry')
                        : _titleController.text.trim(),
                    blocks: _blocks,
                    linkedEntities: _entities,
                    source: widget.entry?.source ?? LoreSource.local,
                    sourceUrl: widget.entry?.sourceUrl,
                  ),
                  export: choice == 'export',
                  characterName: (id) async => (await CharacterRepository(
                    database: context.read<AppStorage>().sqlite,
                  ).get(id))?.name,
                );
              },
              itemBuilder: (context) => [
                Share.popupMenuItem(context: context),
                Share.exportPopupMenuItem(context: context),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: context.tr('Save entry'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      body: EditorPreviewLayout(
        preview: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _titleController.text.trim().isEmpty
                  ? context.tr('Lore entry')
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
                context.tr('About (characters)'),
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
                        onDelete: () {
                          setState(() {
                            _entities = _entities
                                .where((other) => other != entity)
                                .toList();
                          });
                          scheduleDraftAutosave();
                        },
                      ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: Text(context.tr('Add character')),
                    onPressed: _saving ? null : _addCharacter,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Content'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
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
      title: Text(context.tr('Pick a character')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: context.tr('Search'),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(context.tr('No characters yet.')),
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
          child: Text(context.tr('Cancel')),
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
      title: Text(context.tr('Import from a wiki')),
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
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: context.tr('Search the wiki'),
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
              decoration: InputDecoration(
                prefixIcon: Icon(Icons.link),
                hintText: context.tr('Or paste a wiki link'),
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
              onSubmitted: (_) => _importFromLink(),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _importing ? null : _importFromLink,
              icon: const Icon(Icons.download),
              label: Text(context.tr('Import from link')),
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
          child: Text(context.tr('Cancel')),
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
      title: Text(context.tr('Add a link to a wiki')),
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
          child: Text(context.tr('Cancel')),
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
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}
