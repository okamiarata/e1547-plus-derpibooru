import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The character limit on a short note's content (round 25):
/// a note is short — 1000 characters, enforced visibly with a
/// counter in the editor. Journals have no limit.
const int noteContentLimit = 1000;

/// The feed-marks key of a journal entry, for the like and the
/// "+" quick-save (see [JournalEntryCard]).
String journalMarkKey(int journalId) => 'journal:$journalId';

/// The Journal / Notes page (global section, between History
/// and Tasks in all modes): short notes and journal entries.
/// Tap a note to edit it; tap a journal to read it; the +
/// button adds a new one (choosing note or journal first).
class JournalPage extends StatefulWidget {
  const JournalPage({super.key, this.autoAdd = false});

  /// Open the note/journal chooser on arrival (Creator Home).
  final bool autoAdd;

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioNote>> _notesFuture = _load();

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  /// §1083: unsaved new-entry drafts, offered above the list
  /// so a forgotten draft is findable, not only restorable by
  /// reopening the same editor.
  late Future<List<(StudioNoteType, NoteDraft)>> _draftsFuture = _loadDrafts();

  Future<List<(StudioNoteType, NoteDraft)>> _loadDrafts() async {
    final List<(StudioNoteType, NoteDraft)> drafts = [];
    for (final StudioNoteType type in StudioNoteType.values) {
      final NoteDraft? draft = await NoteDraftStore.load(
        noteDraftKey(type: type),
      );
      if (draft != null && !draft.state.isEmptyContent) {
        drafts.add((type, draft));
      }
    }
    return drafts;
  }

  final TextEditingController _searchController = TextEditingController();

  int? _workFilter;

  StudioNoteType? _typeFilter;

  String _query = '';

  Future<List<StudioNote>> _load() => _repository.allNotes();

  @override
  void initState() {
    super.initState();
    // The notes-only signal: bumped by note/journal CRUD,
    // never by feed-mark writes. Listening to the general
    // [StudioRepository.version] here reloaded the whole list
    // on every like tap — and with tied updated_at values the
    // reload reshuffled the order under the user's finger
    // (build 2, item 9). A mark change needs no reload at all:
    // the card setStates its own mark.
    StudioRepository.notesVersion.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _chooseTypeAndCreate();
      });
    }
  }

  @override
  void dispose() {
    StudioRepository.notesVersion.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _notesFuture = _load();
      _worksFuture = _repository.allWorks();
      _draftsFuture = _loadDrafts();
    });
  }

  List<StudioNote> _filtered(List<StudioNote> notes) {
    final String query = _query.trim().toLowerCase();
    return notes.where((note) {
      if (_typeFilter != null && note.type != _typeFilter) return false;
      if (_workFilter != null && note.workId != _workFilter) return false;
      if (query.isEmpty) return true;
      final String haystack = [
        note.title,
        note.body,
        note.subtitle ?? '',
        note.tags.join(' '),
        note.blocksPlainText,
      ].join(' ').toLowerCase();
      return query
          .split(RegExp(r'\s+'))
          .every((word) => haystack.contains(word));
    }).toList();
  }

  Future<void> _openEditor([StudioNote? note, StudioNoteType? type]) async {
    if (note?.id != null &&
        (ContentMarks.instance.isElementNsfw('journal:${note!.id}') ||
            (ContentMarks.instance.isElementNsfw('journal:${note.id}') ||
                ContentMarks.instance.isElementNsfw('note:${note.id}'))) &&
        !await passNsfwGate(context)) {
      return;
    }
    if (!mounted) return;
    final Object? result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            NoteEditorPage(note: note, initialType: type ?? note?.type),
      ),
    );
    if (note == null && result is int && mounted) {
      await chooseImportFolder(
        context,
        section: 'notes',
        label: context.tr('Journal / Notes'),
        itemId: '$result',
      );
    }
    _refresh();
  }

  Future<void> _openJournal(StudioNote note) async {
    if (note.id != null &&
        (ContentMarks.instance.isElementNsfw('journal:${note.id}') ||
            ContentMarks.instance.isElementNsfw('note:${note.id}')) &&
        !await passNsfwGate(context)) {
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => JournalDetailPage(noteId: note.id!),
      ),
    );
    _refresh();
  }

  Future<void> _chooseTypeAndCreate() async {
    final StudioNoteType? type = await showDialog<StudioNoteType>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Add to the journal')),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(StudioNoteType.note),
            child: ListTile(
              leading: Icon(Icons.note),
              title: Text(context.tr('Note')),
              subtitle: Text(context.tr('Short — up to 1000 characters.')),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(StudioNoteType.journal),
            child: ListTile(
              leading: Icon(Icons.book),
              title: Text(context.tr('Journal')),
              subtitle: Text(context.tr('A card with text, images and tags.')),
            ),
          ),
        ],
      ),
    );
    if (type != null) {
      await _openEditor(null, type);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Journal / Notes')),
          actions: [
            SectionFoldersButton(
              section: 'notes',
              label: context.tr('Journal / Notes'),
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      floatingActionButton: FloatingActionButton(
        onPressed: _chooseTypeAndCreate,
        tooltip: context.tr('Add note or journal'),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'notes',
            label: context.tr('Journal / Notes'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              // §1117: full content width so Journal/Notes
              // Cards can use two columns on PC, never the
              // 600px column (Okami 2026-12-27: «En
              // journals y notes tambien serian 2
              // columnas»).
              maxWidth: double.infinity,
              builder: (context) {
                return Column(
                  children: [
                    FutureBuilder<List<(StudioNoteType, NoteDraft)>>(
                      future: _draftsFuture,
                      builder: (context, snapshot) {
                        final List<(StudioNoteType, NoteDraft)> drafts =
                            snapshot.data ?? const [];
                        if (drafts.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Column(
                          children: [
                            for (final (StudioNoteType type, NoteDraft draft)
                                in drafts)
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.drafts),
                                  title: Text(
                                    context.tr(
                                      type == StudioNoteType.journal
                                          ? 'Unsaved journal draft'
                                          : 'Unsaved note draft',
                                    ),
                                  ),
                                  subtitle: Text(
                                    draft.state.title.trim().isEmpty
                                        ? context.tr(
                                            'It stays a draft until you save.',
                                          )
                                        : draft.state.title,
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => _openEditor(null, type),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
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
                          SizedBox(height: 8),
                          // §150: All / Journal / Notes segmented
                          // like the character columns.
                          CategorySegmentedButton<StudioNoteType?>(
                            segments: [
                              (
                                value: null,
                                label: context.tr('All'),
                                icon: Icons.select_all,
                              ),
                              (
                                value: StudioNoteType.journal,
                                label: context.tr('Journal'),
                                icon: Icons.book_outlined,
                              ),
                              (
                                value: StudioNoteType.note,
                                label: context.tr('Notes'),
                                icon: Icons.note_outlined,
                              ),
                            ],
                            selected: _typeFilter,
                            onChanged: (value) =>
                                setState(() => _typeFilter = value),
                          ),
                          const SizedBox(height: 8),
                          FutureBuilder<List<StudioWork>>(
                            future: _worksFuture,
                            builder: (context, snapshot) {
                              final List<StudioWork> works =
                                  snapshot.data ?? [];
                              return HorizontalWheelScrollView(
                                child: Row(
                                  children: [
                                    ChoiceChip(
                                      label: Text(context.tr('All works')),
                                      selected: _workFilter == null,
                                      onSelected: (_) =>
                                          setState(() => _workFilter = null),
                                    ),
                                    for (final StudioWork work in works) ...[
                                      const SizedBox(width: 8),
                                      ChoiceChip(
                                        label: Text(work.title),
                                        selected: _workFilter == work.id,
                                        onSelected: (_) => setState(
                                          () => _workFilter = work.id,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ValueListenableBuilder<int>(
                        valueListenable: StudioRepository.version,
                        builder: (context, _, _) => FutureBuilder<List<StudioNote>>(
                          future: _notesFuture,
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
                                title: Text(context.tr('Failed to load notes')),
                              );
                            }
                            final List<StudioNote> notes = _filtered(
                              snapshot.data ?? [],
                            );
                            if (notes.isEmpty) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(32),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.note, size: 48),
                                      const SizedBox(height: 16),
                                      Text(
                                        (snapshot.data ?? []).isEmpty
                                            ? 'No notes yet'
                                            : 'No notes match',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        (snapshot.data ?? []).isEmpty
                                            ? 'Write down ideas and annotations, '
                                                  'and link them to a request or '
                                                  'a project.'
                                            : 'Try a different search or filter.',
                                        textAlign: TextAlign.center,
                                      ),
                                      if ((snapshot.data ?? []).isEmpty) ...[
                                        const SizedBox(height: 16),
                                        FilledButton.icon(
                                          onPressed: _chooseTypeAndCreate,
                                          icon: const Icon(Icons.add),
                                          label: Text(
                                            context.tr('Add note or journal'),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }
                            // §1117: two Card columns on
                            // PC/wide, one on phone — the
                            // shared Feeds helper §1116, so
                            // Journal/Notes Cards keep their
                            // variable height, never cropped
                            // or stretched.
                            return ListView(
                              padding: LimitedWidthLayout.of(
                                context,
                              ).padding.add(defaultActionListPadding),
                              children: [
                                FeedCardColumns(
                                  cards: [
                                    for (final StudioNote note in notes)
                                      if (note.isJournal)
                                        JournalEntryCard(
                                          key: ValueKey(
                                            'journal:${note.id}',
                                          ),
                                          note: note,
                                          onTap: () => _openJournal(note),
                                        )
                                      else
                                        NoteCard(
                                          key: ValueKey('note:${note.id}'),
                                          note: note,
                                          onTap: () => _openEditor(note),
                                        ),
                                  ],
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

/// A note's header images: the journal hero choice — a single
/// image large, or a grid — falling back to the first attached
/// image. Empty when the note has no image of its own (a plain
/// note with no attached image, or a journal with no hero
/// picked) — the card then falls back to its first linked
/// element's image (see [NoteCard]).
///
/// Shared by [JournalEntryCard] and [NoteCard], so a note's
/// header never depends on which card renders it.
/// Every image that can be a journal hero: attached images,
/// large image blocks, images inside Image grid blocks, post
/// blocks, and link blocks pointing at a direct image or a
/// Gallery post. Deduplicated by kind + value, in content order.
List<NoteImage> journalHeroCandidates(
  List<NoteImage> images,
  List<JournalBlock> blocks,
) {
  final List<NoteImage> candidates = [];
  final Set<String> seen = {};
  void add(NoteImage image) {
    if (image.value.isEmpty) return;
    if (seen.add('${image.kind}:${image.value}')) candidates.add(image);
  }

  for (final NoteImage image in images) {
    add(image);
  }
  for (final JournalBlock block in blocks) {
    switch (block.type) {
      case JournalBlockType.image:
        add(NoteImage(kind: block.imageKind, value: block.imageValue));
      case JournalBlockType.grid:
        for (final JournalBlock image in block.gridImages) {
          add(NoteImage(kind: image.imageKind, value: image.imageValue));
        }
      case JournalBlockType.post:
        final String? url = block.postUrl;
        if (url != null && url.isNotEmpty) add(NoteImage.post(url));
      case JournalBlockType.link:
        final String? url = block.linkUrl;
        if (url != null &&
            (isDirectImageUrl(url) ||
                parseCharacterPublicationLink(url) != null)) {
          add(
            parseCharacterPublicationLink(url) != null
                ? NoteImage.post(url)
                : NoteImage.url(url),
          );
        }
      case JournalBlockType.video:
        final String? poster = block.videoPoster;
        if (poster != null && poster.isNotEmpty) add(NoteImage.url(poster));
      default:
        break;
    }
  }
  return candidates;
}

List<NoteImage> journalHeroImages(StudioNote note) {
  final List<NoteImage> candidates = journalHeroCandidates(
    note.images,
    note.blocks,
  );
  if (note.heroMode == NoteHeroMode.grid) {
    if (candidates.isNotEmpty) return candidates;
  }
  final String? hero = note.heroImage;
  if (hero != null) {
    final NoteImage? match = candidates
        .where((image) => image.value == hero)
        .firstOrNull;
    if (match != null) return [match];
    return [NoteImage.url(hero)];
  }
  if (candidates.isNotEmpty) return [candidates.first];
  return const [];
}

/// §490: the original feed link of a note/journal, if it
/// carries one — shared by the journal card and the plain
/// note options, so Share/Export/Open in browser never drift.
String? noteFeedLink(StudioNote note) {
  for (final NoteLink link in note.links) {
    if (link.targetType == 'feed' && link.targetLink != null) {
      return link.targetLink;
    }
  }
  return null;
}

/// §490: Share/Export one note or journal through the shared
/// document chooser (Markdown/PDF/EPUB with the complete
/// content, §486–§489). Plain notes use the same path as
/// journals — body, attached images and links included.
/// §521: the resolved export document of a note/journal —
/// body with every element in order and its cover image.
Future<({StudioNote note, String body, String? cover})> noteExportDocument(
  BuildContext context,
  StudioNote passed, {
  bool reload = true,
}) async {
  // §516: reload the complete stored note/journal before
  // exporting (editor draft passes reload:false).
  // §521: every element exports in block order with its
  // real image, title and info — local images resolve to
  // their file (never a bare filename), and comic/folder/
  // character/wiki/grid/reference/creator blocks resolve
  // to the element they show in the journal, instead of
  // only their caption or nothing.
  final database = context.read<AppStorage>().sqlite;
  final StudioRepository studio = StudioRepository(database: database);
  final CharacterRepository characters = CharacterRepository(
    database: database,
  );
  final StudioNote note = reload && passed.id != null
      ? await studio.getNote(passed.id!) ?? passed
      : passed;
  final PublicationLinkResolver postResolver = PublicationLinkResolver();

  String cleanAlt(String value) =>
      value.replaceAll('[', '').replaceAll(']', '').trim();
  String imagePart(String source, String alt) => '![${cleanAlt(alt)}]($source)';
  String infoLine(Iterable<String?> values) => values
      .map((value) => (value ?? '').trim())
      .where((value) => value.isNotEmpty)
      .join(' · ');

  Future<String?> postImage(String url) async {
    if (!context.mounted) return null;
    try {
      final PublicationLinkResolution resolution = await resolvePostLinkForTile(
        context,
        url,
        postResolver,
      );
      return switch (resolution) {
        PublicationLinkResolved(:final post) => publicationPostCoverUrl(post),
        _ => null,
      };
    } on Object {
      return null;
    }
  }

  Future<String?> noteImageSource(NoteImage image) async {
    final String value = image.value.trim();
    if (value.isEmpty) return null;
    if (image.isFile) {
      return (await studio.localBlockImageFile(value))?.path;
    }
    if (image.isPost || parseCharacterPublicationLink(value) != null) {
      return await postImage(value) ??
          (value.startsWith('http') && isDirectImageUrl(value) ? value : null);
    }
    return value.startsWith('http') ? Share.sanitizeUrl(value) : null;
  }

  Future<String?> characterImageSource(CharacterImage? image) async {
    if (image == null || image.path.trim().isEmpty) return null;
    if (image.isLocal) {
      return (await characters.localImageFile(image.path))?.path;
    }
    return image.path.startsWith('http') ? Share.sanitizeUrl(image.path) : null;
  }

  Future<List<String>> elementParts(
    String kind,
    String title,
    String info, {
    String? image,
    String? description,
    String? link,
    String? caption,
  }) async => [
    if (image != null && image.isNotEmpty) imagePart(image, title),
    '**${title.trim().isEmpty ? kind : title.trim()}**',
    if (info.trim().isNotEmpty) info.trim(),
    if (description != null && description.trim().isNotEmpty)
      description.trim(),
    if (link != null && link.trim().isNotEmpty)
      '[${cleanAlt(title.trim().isEmpty ? kind : title.trim())}]'
          '(${Share.sanitizeUrl(link.trim())})',
    if (caption != null && caption.trim().isNotEmpty) '*${caption.trim()}*',
  ];

  Future<List<String>> blockParts(JournalBlock block) async {
    switch (block.type) {
      case JournalBlockType.image:
        final String caption = (block.imageCaption ?? '').trim();
        final String? source = await noteImageSource(
          NoteImage(kind: block.imageKind, value: block.imageValue),
        );
        if (source != null) {
          return [
            imagePart(source, caption),
            if (caption.isNotEmpty) '*$caption*',
          ];
        }
        // Unresolved post image: the post link travels, never
        // a bare local filename.
        final String value = block.imageValue.trim();
        return [
          if (value.startsWith('http'))
            '[${cleanAlt(caption.isEmpty ? 'Image' : caption)}]'
                '(${Share.sanitizeUrl(value)})'
          else
            'Image',
          if (caption.isNotEmpty) '*$caption*',
        ];
      case JournalBlockType.grid:
        final List<String> parts = [];
        for (final JournalBlock element in block.gridElements) {
          parts.addAll(await blockParts(element));
        }
        final String caption = (block.blockCaption ?? '').trim();
        if (caption.isNotEmpty) parts.add('*$caption*');
        return parts;
      case JournalBlockType.table:
        final String table = journalBlocksExportBody([
          JournalBlock.table(
            block.tableRows,
            hasHeader: block.tableHasHeader,
            cellSpans: block.tableCellSpans,
          ),
        ]);
        final List<String> parts = [if (table.isNotEmpty) table];
        for (final List<List<JournalBlock>> row in block.tableCellBlocks) {
          for (final List<JournalBlock> cell in row) {
            for (final JournalBlock element in cell) {
              parts.addAll(await blockParts(element));
            }
          }
        }
        final String caption = (block.blockCaption ?? '').trim();
        if (caption.isNotEmpty) parts.add('*$caption*');
        return parts;
      case JournalBlockType.character:
        final StudioCharacter? character = block.characterId == null
            ? null
            : await characters.get(block.characterId!);
        if (character == null) {
          return elementParts(
            'Character',
            'Character',
            '',
            caption: block.blockCaption,
          );
        }
        return elementParts(
          'Character',
          character.name,
          infoLine([
            character.type.label,
            character.species,
            character.franchise,
            if (character.nicknames.isNotEmpty) character.nicknames.join(', '),
            if (character.tags.isNotEmpty) character.tags.join(', '),
          ]),
          image: await characterImageSource(character.images.firstOrNull),
          description: character.description,
          caption: block.blockCaption,
        );
      case JournalBlockType.context:
        final LoreEntry? entry = block.loreEntryId == null
            ? null
            : await studio.getLoreEntry(block.loreEntryId!);
        if (entry == null) {
          return elementParts(
            'Lore / Wiki',
            'Lore / Wiki',
            '',
            caption: block.blockCaption,
          );
        }
        final String? cover = entry.coverImageUrl;
        return elementParts(
          'Lore / Wiki',
          entry.title,
          infoLine([
            'Lore / Wiki',
            entry.source.label,
            if (entry.sourceUrl != null) linkHost(entry.sourceUrl!),
          ]),
          image: cover == null
              ? null
              : await noteImageSource(NoteImage.url(cover)),
          description: entry.plainText,
          link: entry.sourceUrl,
          caption: block.blockCaption,
        );
      case JournalBlockType.comic:
        final CreatorComic? comic = (await CreatorComicsStore.all())
            .where((candidate) => candidate.id == block.comicId)
            .firstOrNull;
        if (comic == null) {
          return elementParts(
            'Comic',
            'Comic',
            infoLine(['Comic', block.comicScope]),
            caption: block.blockCaption,
          );
        }
        return elementParts(
          'Comic',
          comic.title,
          infoLine([
            'Comic',
            comic.scope == 'fiction' ? 'Fiction' : 'Creator',
            '${comic.pageCount} pages',
            if (comic.chapters.isNotEmpty)
              comic.chapters
                  .map(
                    (chapter) =>
                        '${chapter.title} (${chapter.pageCount} pages)',
                  )
                  .join(', '),
          ]),
          image: comic.cover == null
              ? null
              : await noteImageSource(comic.cover!),
          caption: block.blockCaption,
        );
      case JournalBlockType.folder:
        final SectionFolder? folder = block.folderId == null
            ? null
            : await SectionFoldersStore.byId(block.folderId!);
        if (folder == null) {
          return elementParts(
            'Folder',
            'Folder',
            infoLine(['Folder', block.folderSection]),
            caption: block.blockCaption,
          );
        }
        return elementParts(
          'Folder',
          folder.title,
          infoLine([
            'Folder',
            folder.section,
            '${folder.itemIds.length} items',
          ]),
          image: folder.cover == null
              ? null
              : await noteImageSource(folder.cover!),
          caption: block.blockCaption,
        );
      case JournalBlockType.reference:
        final StudioReference? reference = block.referenceId == null
            ? null
            : await studio.getReference(block.referenceId!);
        if (reference == null) {
          return elementParts(
            'Reference',
            'Reference',
            '',
            caption: block.blockCaption,
          );
        }
        String? image;
        final String? thumbnail = reference.thumbnailPath;
        if (thumbnail != null && thumbnail.isNotEmpty) {
          image = (await studio.localReferenceFile(thumbnail))?.path;
        }
        if (image == null && reference.path.startsWith('http')) {
          image = await noteImageSource(NoteImage.url(reference.path));
        }
        if (image == null && reference.isManualFile) {
          final File? file = await studio.localReferenceFile(reference.path);
          if (file != null && isDirectImageUrl(file.path)) image = file.path;
        }
        return elementParts(
          'Reference',
          reference.title,
          infoLine([
            'Reference',
            reference.kind.label,
            reference.categoryValue,
            reference.medium?.label,
          ]),
          image: image,
          description: reference.note,
          link: reference.path.startsWith('http') ? reference.path : null,
          caption: block.blockCaption,
        );
      case JournalBlockType.material:
        final StudioMaterial? material = block.creatorItemId == null
            ? null
            : await studio.getMaterial(block.creatorItemId!);
        if (material == null) {
          return elementParts(
            'Material',
            'Material',
            '',
            caption: block.blockCaption,
          );
        }
        String? image;
        final CharacterImage? main = material.mainImage;
        if (main != null) {
          image = main.isLocal
              ? (await studio.localMaterialFile(main.path))?.path
              : await characterImageSource(main);
        }
        return elementParts(
          'Material',
          material.name,
          infoLine([
            'Material',
            material.category,
            if (material.tags.isNotEmpty) material.tags.join(', '),
            material.provider,
            if (material.price > 0)
              '${material.price} ${material.currency.code}',
            if (material.stock > 0) 'Stock: ${material.stock}',
          ]),
          image: image,
          link: material.link,
          caption: block.blockCaption,
        );
      case JournalBlockType.template:
        final StudioTemplate? template = block.creatorItemId == null
            ? null
            : await studio.getTemplate(block.creatorItemId!);
        if (template == null) {
          return elementParts(
            'Custom Template',
            'Custom Template',
            '',
            caption: block.blockCaption,
          );
        }
        String? image;
        final CharacterImage? main = template.mainImage;
        if (main != null) {
          image = main.isLocal
              ? (await studio.localTemplateFile(main.path))?.path
              : await characterImageSource(main);
        }
        return elementParts(
          'Custom Template',
          template.name,
          infoLine([
            'Custom Template',
            template.type.label,
            template.customType,
            template.medium.label,
          ]),
          image: image,
          caption: block.blockCaption,
        );
      case JournalBlockType.work:
        final StudioWork? work = block.creatorItemId == null
            ? null
            : await studio.getWork(block.creatorItemId!);
        if (work == null) {
          return elementParts(
            'Request / Project',
            'Request / Project',
            '',
            caption: block.blockCaption,
          );
        }
        return elementParts(
          'Request / Project',
          work.title,
          infoLine([
            work.kind.label,
            work.status.label,
            work.requester,
            work.technique,
            if (work.tags.isNotEmpty) work.tags.join(', '),
          ]),
          description: work.description,
          link: work.externalUrl.isNotEmpty
              ? work.externalUrl
              : work.publishedUrls.firstOrNull,
          caption: block.blockCaption,
        );
      case JournalBlockType.manual:
        final ManualPublishedWork? manual = block.creatorItemId == null
            ? null
            : await studio.getManualPublished(block.creatorItemId!);
        if (manual == null) {
          return elementParts(
            'Published work',
            'Published work',
            '',
            caption: block.blockCaption,
          );
        }
        String? image;
        if (manual.cover != null) {
          image = await noteImageSource(manual.cover!);
        }
        image ??= manual.thumbnailUrl == null
            ? null
            : await noteImageSource(NoteImage.url(manual.thumbnailUrl!));
        if (image == null && manual.localFile != null) {
          final File? file = await studio.localManualFile(manual.localFile!);
          if (file != null && isDirectImageUrl(file.path)) image = file.path;
        }
        if (image == null && manual.url.isNotEmpty) {
          image = await postImage(manual.url);
        }
        return elementParts(
          'Published work',
          manual.title,
          infoLine([
            manual.kind.label,
            manual.host,
            if (manual.tags.isNotEmpty) manual.tags.join(', '),
          ]),
          image: image,
          description: manual.description,
          link: manual.url,
          caption: block.blockCaption,
        );
      case JournalBlockType.post:
        final String url = (block.postUrl ?? '').trim();
        final String caption = (block.blockCaption ?? '').trim();
        final String? image = url.isEmpty ? null : await postImage(url);
        return elementParts(
          'Post',
          caption.isEmpty ? 'Post' : caption,
          infoLine(['Post', linkHost(url)]),
          image: image,
          link: url,
        );
      case JournalBlockType.video:
      case JournalBlockType.music:
        final String url = (block.videoUrl ?? '').trim();
        final String label = (block.blockCaption ?? block.musicTitle ?? '')
            .trim();
        String? image;
        final String poster = (block.videoPoster ?? '').trim();
        if (poster.isNotEmpty) {
          image = await noteImageSource(
            NoteImage(kind: block.mediaPosterKind, value: poster),
          );
        }
        if (image == null && block.mediaKind == 'post' && url.isNotEmpty) {
          image = await postImage(url);
        }
        return elementParts(
          block.type.label,
          label.isEmpty ? block.type.label : label,
          infoLine([block.type.label, linkHost(url)]),
          image: image,
          link: url.startsWith('http') ? url : null,
        );
      case JournalBlockType.link:
        final String url = (block.linkUrl ?? '').trim();
        String? image;
        if (url.isNotEmpty && parseCharacterPublicationLink(url) != null) {
          image = await postImage(url);
        }
        return elementParts(
          'Link',
          (block.linkTitle ?? '').trim().isEmpty
              ? linkHost(url)
              : block.linkTitle!.trim(),
          infoLine(['Link', linkHost(url)]),
          image: image,
          description: block.linkDescription,
          link: url,
          caption: block.blockCaption,
        );
      case JournalBlockType.file:
        return elementParts(
          'File',
          block.fileTitle,
          'Attached file',
          caption: block.blockCaption,
        );
      case JournalBlockType.text:
      case JournalBlockType.heading:
        final String text = journalBlocksExportBody([block]);
        return [if (text.isNotEmpty) text];
    }
  }

  // Blocks in their real order; plain body first only when
  // it is not already a text block.
  final List<String> content = [];
  for (final JournalBlock block in note.blocks) {
    content.addAll(await blockParts(block));
  }
  final String plainBody = note.body.trim();
  if (plainBody.isNotEmpty &&
      !content.any((part) => part.trim() == plainBody)) {
    content.insert(0, plainBody);
  }
  // Attached images that are not already in the blocks
  // travel after them, in their stored order, resolved.
  for (final NoteImage attached in note.images) {
    final String? source = await noteImageSource(attached);
    if (source != null && !content.join('\n').contains(source)) {
      content.add(imagePart(source, note.title));
    }
  }
  if (content.isEmpty) {
    content.add(note.title.isEmpty ? note.type.name : note.title);
  }

  // Cover on top: the hero when set, else the first image
  // of the content. Only the cover travels in imageUrls —
  // every other image is already inline in block order, so
  // no gallery repeats or reorders them at the end.
  String? cover;
  if (note.heroImage != null && note.heroImage!.trim().isNotEmpty) {
    final NoteImage hero =
        note.images
            .where((image) => image.value == note.heroImage)
            .firstOrNull ??
        NoteImage.url(note.heroImage!);
    cover = await noteImageSource(hero);
  }
  cover ??= RegExp(
    r'!\[[^\]]*\]\(([^)]+)\)',
  ).firstMatch(content.join('\n\n'))?.group(1);

  final List<String> linked = [];
  for (final NoteLink link in note.links) {
    String? name;
    final int? id = link.targetId;
    if (id != null) {
      name = switch (link.targetType) {
        'character' => (await characters.get(id))?.name,
        'contact' => (await ContactRepository(
          database: database,
        ).all()).where((contact) => contact.id == id).firstOrNull?.name,
        'work' || 'request' || 'project' => (await studio.getWork(id))?.title,
        'note' || 'journal' => (await studio.getNote(id))?.title,
        'reference' => (await studio.getReference(id))?.title,
        'material' => (await studio.getMaterial(id))?.name,
        'template' => (await studio.getTemplate(id))?.name,
        'manual' => (await studio.getManualPublished(id))?.title,
        'lore' || 'wiki' || 'context' => (await studio.getLoreEntry(id))?.title,
        _ => null,
      };
    }
    if (name == null && link.targetLink != null) {
      name = switch (link.targetType) {
        'comic' =>
          (await CreatorComicsStore.all())
              .where((comic) => comic.id == link.targetLink)
              .firstOrNull
              ?.title,
        'folder' => (await SectionFoldersStore.byId(link.targetLink!))?.title,
        _ => null,
      };
    }
    linked.add(
      [
        '${link.targetType}${id == null ? '' : ' #$id'}',
        if (name != null && name.isNotEmpty) name,
        if (link.targetLink != null && link.targetLink!.startsWith('http'))
          Share.sanitizeUrl(link.targetLink!),
      ].join(' — '),
    );
  }
  String? workTitle;
  if (note.workId != null) {
    workTitle = (await studio.getWork(note.workId!))?.title;
  }
  final String body = [
    '## Details\n\n'
        'Type: ${note.type.name}\n'
        'Category: ${note.category.name}'
        '${note.tags.isEmpty ? '' : '\nTags: ${note.tags.join(', ')}'}'
        '${workTitle == null ? '' : '\nWork: $workTitle'}'
        '${note.createdAt.millisecondsSinceEpoch == 0 ? '' : '\nCreated: ${note.createdAt.toIso8601String()}'}'
        '${note.updatedAt.millisecondsSinceEpoch == 0 ? '' : '\nUpdated: ${note.updatedAt.toIso8601String()}'}',
    content.join('\n\n'),
    if (linked.isNotEmpty) '## Linked\n\n${linked.join('\n')}',
  ].join('\n\n');
  return (note: note, body: body, cover: cover);
}

Future<void> shareOrExportNote(
  BuildContext context,
  StudioNote passed, {
  required bool export,
  bool reload = true,
}) async {
  final ({StudioNote note, String body, String? cover}) document =
      await noteExportDocument(context, passed, reload: reload);
  if (!context.mounted) return;
  final StudioNote note = document.note;
  await Share.chooseDocument(
    context,
    export: export,
    title: note.title,
    subtitle: note.subtitle,
    url: noteFeedLink(note),
    body: document.body,
    tags: note.tags,
    imageUrls: [
      if (document.cover != null && document.cover!.isNotEmpty) document.cover!,
    ],
  );
}

/// §531: the complete added-notes section of an exported
/// post/work/character/contact — every linked note/journal
/// resolved through [noteExportDocument] (blocks in order,
/// local images resolved to their real file, cover, details
/// and links), under its own title/subtitle, so PDF/MD/EPUB
/// carry the notes whole instead of dropping them or leaving
/// bare local filenames. Null when there are no notes.
Future<String?> notesExportSection(
  BuildContext context,
  List<StudioNote> notes, {
  String heading = '## Notes',
}) async {
  if (notes.isEmpty) return null;
  final List<String> parts = [if (heading.isNotEmpty) heading];
  for (final StudioNote passed in notes) {
    final ({StudioNote note, String body, String? cover}) document =
        await noteExportDocument(context, passed);
    final StudioNote note = document.note;
    final String title = note.title.trim().isEmpty
        ? 'Untitled'
        : note.title.trim();
    final String? cover = document.cover;
    parts.add(
      [
        '### $title',
        if (note.subtitle != null && note.subtitle!.trim().isNotEmpty)
          '> ${note.subtitle!.trim()}',
        // The note cover travels inline under its title (the
        // post cover already owns imageUrls/on top); skip it
        // only when the resolved body already carries it.
        if (cover != null && cover.isNotEmpty && !document.body.contains(cover))
          '![$title]($cover)',
        document.body,
      ].join('\n\n'),
    );
  }
  return parts.join('\n\n');
}

/// §531: [notesExportSection] for the notes added to one
/// Creator element (manual entry or source post), loaded
/// fresh so a note added in the detail exports at once.
Future<String?> creatorNotesExportSection(
  BuildContext context, {
  required StudioRepository repository,
  required String itemKey,
  int? manualId,
}) async {
  final List<StudioNote> notes = creatorNotesFor(
    await repository.allNotes(),
    itemKey,
    manualId: manualId,
  );
  if (!context.mounted || notes.isEmpty) return null;
  return notesExportSection(context, notes);
}

/// §490: the "+" options of a plain note — the same button
/// journals already had. A note card only offered Move to
/// folder, so a note could not be shared or exported at all;
/// now folder, Share, Export (and Open in browser when the
/// note carries a feed link) live here. Used by [NoteCard]
/// everywhere it renders (Journal / Notes list, work detail,
/// creator search, Creator detail) and by the note/journal
/// editor, which passes [noteBuilder] so Share/Export carry
/// the current draft, not the last saved copy.
class NoteOptionsButton extends StatelessWidget {
  const NoteOptionsButton({super.key, required this.note, this.noteBuilder});

  final StudioNote note;

  /// Builds the note to act on at tap time (editor draft).
  final StudioNote Function()? noteBuilder;

  @override
  Widget build(BuildContext context) {
    final StudioNote current = noteBuilder?.call() ?? note;
    final String? feedLink = noteFeedLink(current);
    return PopupMenuButton<String>(
      icon: const Icon(Icons.add),
      tooltip: context.tr('More options'),
      onSelected: (choice) async {
        final StudioNote acted = noteBuilder?.call() ?? note;
        switch (choice) {
          case 'folder':
            if (acted.id != null) {
              await chooseImportFolder(
                context,
                section: 'notes',
                label: context.tr('Journal / Notes'),
                itemId: '${acted.id}',
                moveExisting: true,
                notifyWhenEmpty: true,
              );
            }
          case 'share':
          case 'export':
            await shareOrExportNote(
              context,
              acted,
              export: choice == 'export',
              reload: noteBuilder == null,
            );
          case 'browser':
            final String? link = noteFeedLink(acted);
            if (link != null) launch(link);
        }
      },
      itemBuilder: (context) => [
        if (current.id != null)
          PopupMenuItem<String>(
            value: 'folder',
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(context.tr('Move to folder')),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
        if (feedLink != null)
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

/// A note as a contact-style Card (build 2, item 8): the image
/// on top, the text below — the same shape as a contact card.
/// The header is the note's own image when it has one (hero,
/// first attached image, first image block), else its first
/// linked element's image (a linked post, image, manual work
/// or reference); a note with no image at all renders as a
/// text-only card, never a file-icon list row.
///
/// Used everywhere a note appears outside the journal card:
/// the Journal / Notes list (plain notes), the work detail's
/// linked Notes, and the creator search results. [onTap] opens
/// the note editor by default.
class NoteCard extends StatefulWidget {
  const NoteCard({
    super.key,
    required this.note,
    this.onTap,
    this.linkResolver,
  });

  final StudioNote note;

  final VoidCallback? onTap;

  final PublicationLinkResolver? linkResolver;

  @override
  State<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends State<NoteCard> {
  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  /// The first linked element's image, only looked up when the
  /// note has no image of its own (see [_syncHeaderImages]).
  Future<NoteImage?>? _linkImageFuture;

  @override
  void initState() {
    super.initState();
    if (_syncHeaderImages(widget.note).isEmpty &&
        widget.note.links.isNotEmpty) {
      _linkImageFuture = _firstLinkImage(
        StudioRepository(database: context.read<AppStorage>().sqlite),
        widget.note,
      );
    }
  }

  /// The note's own header images: the hero/attached images,
  /// else the first image block. Empty when the note carries
  /// no image itself — the card then falls back to
  /// [_linkImageFuture].
  List<NoteImage> _syncHeaderImages(StudioNote note) => journalHeroImages(note);

  /// The first linked element that carries an image, in link
  /// order: an image/feed link's URL (a direct image or a post
  /// link — [CoverImage] resolves it), a manual work's image
  /// URL, or a reference's image URL / link. A local reference
  /// file and a character image live in other folders, so
  /// [CoverImage] cannot render them — they are skipped, not
  /// shown broken.
  Future<NoteImage?> _firstLinkImage(
    StudioRepository repository,
    StudioNote note,
  ) async {
    for (final NoteLink link in note.links) {
      switch (link.targetType) {
        case 'image':
        case 'feed':
          final String? url = link.targetLink;
          if (url != null && url.isNotEmpty) return NoteImage.url(url);
        case 'manual':
          final ManualPublishedWork? manual = link.targetId == null
              ? null
              : await repository.getManualPublished(link.targetId!);
          if (manual != null && manual.url.isNotEmpty) {
            return NoteImage.url(manual.url);
          }
        case 'reference':
          final StudioReference? reference = link.targetId == null
              ? null
              : await repository.getReference(link.targetId!);
          if (reference != null &&
              (reference.kind == StudioReferenceKind.url ||
                  reference.kind == StudioReferenceKind.link) &&
              reference.path.isNotEmpty) {
            return NoteImage.url(reference.path);
          }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final StudioNote note = widget.note;
    final List<NoteImage> headerImages = _syncHeaderImages(note);
    final String preview = note.body.isNotEmpty
        ? note.body
        : note.blocksPlainText;
    // §596: cover (or grey fallback) + translucent box with
    // title, preview, date and options inside — no solid
    // block below, title never duplicated.
    Widget strip() => TranslucentCoverStrip(
      title: note.title,
      trailing: IconTheme(
        data: const IconThemeData(color: Colors.white),
        child: NoteOptionsButton(note: note),
      ),
      details: IgnorePointer(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (preview.isNotEmpty)
              Text(preview, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(
              DateFormatting.named(note.updatedAt),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
    Widget coverHeader(Widget cover) => AspectRatio(
      aspectRatio: preview.isNotEmpty ? 4 / 3 : 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: [
          cover,
          const Positioned(
            top: 4,
            right: 4,
            child: CornerBubbleIcon(icon: Icons.sticky_note_2_outlined),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: strip()),
        ],
      ),
    );
    Widget fallback() => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Center(child: Icon(Icons.sticky_note_2_outlined, size: 40)),
    );
    final Widget header = headerImages.isNotEmpty
        ? coverHeader(
            CoverImage(
              image: headerImages.first,
              linkResolver: _linkResolver,
              interactive: false,
            ),
          )
        : _linkImageFuture == null
        ? coverHeader(fallback())
        : FutureBuilder<NoteImage?>(
            future: _linkImageFuture,
            builder: (context, snapshot) {
              final NoteImage? image = snapshot.data;
              return coverHeader(
                image == null
                    ? fallback()
                    : CoverImage(
                        image: image,
                        linkResolver: _linkResolver,
                        interactive: false,
                      ),
              );
            },
          );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap:
            widget.onTap ??
            () {
              if (note.id == null) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => NoteEditorPage(note: note),
                ),
              );
            },
        child: header,
      ),
    );
  }
}

/// A journal entry as a feed-like Card (round 25): header
/// image, full title, subtitle, text preview, tags (the
/// journal's own tags plus the manually added ones from the
/// Edit dialog, visually distinct), the manual note at the
/// bottom, and the like heart + "+" with the same options as
/// feeds (Watch Later, Mark as read, Edit, Open in browser).
///
/// The like and "+" write to `feed_marks` with the key
/// `'journal:<id>'`, so a favorited journal appears in Feeds
/// Favorites, a watch-later one in Watch Later, and a read one
/// in Feeds History — with this same card.
///
/// [mark] may be passed in (e.g. by a Favorites page that
/// already loaded it); when null the card loads its own mark.
/// [onMarkChanged] fires with the updated mark after every
/// like / "+" change. [onTap] opens the journal (the detail
/// page by default). [linkResolver] is the shared post-link
/// resolver for post-kind header images; when null the card
/// resolves with its own.
class JournalEntryCard extends StatefulWidget {
  const JournalEntryCard({
    super.key,
    required this.note,
    this.mark,
    this.onMarkChanged,
    this.onTap,
    this.linkResolver,
    this.interactiveCover = false,
  });

  final StudioNote note;

  final FeedMark? mark;

  final ValueChanged<FeedMark?>? onMarkChanged;

  final VoidCallback? onTap;

  final PublicationLinkResolver? linkResolver;

  /// True on the detail page, where the hero is content and
  /// opens in the media viewer; false on list cards, where the
  /// card tap opens the journal.
  final bool interactiveCover;

  @override
  State<JournalEntryCard> createState() => _JournalEntryCardState();
}

class _JournalEntryCardState extends State<JournalEntryCard> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  FeedMark? _mark;

  bool _markLoaded = false;

  @override
  void initState() {
    super.initState();
    _mark = widget.mark;
    _markLoaded = widget.mark != null;
    if (!_markLoaded) _loadMark();
  }

  @override
  void didUpdateWidget(JournalEntryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mark != oldWidget.mark) {
      setState(() {
        _mark = widget.mark;
        _markLoaded = widget.mark != null;
      });
    }
  }

  Future<void> _loadMark() async {
    final int? id = widget.note.id;
    if (id == null) return;
    final FeedMark? mark = await _repository.getFeedMark(journalMarkKey(id));
    if (!mounted) return;
    setState(() {
      _mark = mark;
      _markLoaded = true;
    });
  }

  String get _key => journalMarkKey(widget.note.id ?? 0);

  Future<void> _setMarkFields({
    bool? favorite,
    bool? watchLater,
    bool? read,
    bool? nsfw,
    List<String>? customTags,
    String? notes,
  }) async {
    final int? id = widget.note.id;
    if (id == null) return;
    await _repository.setFeedMarkFields(
      _key,
      favorite: favorite,
      watchLater: watchLater,
      read: read,
      nsfw: nsfw,
      customTags: customTags,
      notes: notes,
      title: widget.note.title,
      feedTitle: 'Journal',
      imageUrl: _heroImageValue,
    );
    final FeedMark? mark = await _repository.getFeedMark(_key);
    if (!mounted) return;
    setState(() => _mark = mark);
    widget.onMarkChanged?.call(mark);
  }

  /// The hero image value for the mark snapshot: the chosen
  /// hero, else the first attached image.
  String? get _heroImageValue {
    if (widget.note.heroImage != null) return widget.note.heroImage;
    return widget.note.images.firstOrNull?.value;
  }

  /// The images the header shows — see [journalHeroImages]:
  /// the hero choice, falling back to the attached images.
  List<NoteImage> get _heroImages => journalHeroImages(widget.note);

  String? get _feedLink => noteFeedLink(widget.note);

  Future<void> _editMark() async {
    final FeedMark? updated = await showDialog<FeedMark>(
      context: context,
      builder: (context) => _JournalMarkEditDialog(mark: _mark),
    );
    if (updated == null) return;
    await _setMarkFields(customTags: updated.customTags, notes: updated.notes);
  }

  @override
  Widget build(BuildContext context) {
    final StudioNote note = widget.note;
    final FeedMark? mark = _mark;
    final List<NoteImage> heroImages = _heroImages;
    final String preview = note.blocksPlainText.isNotEmpty
        ? note.blocksPlainText
        : note.body;
    // §596: hero (or grey fallback) + translucent box with
    // title/subtitle, preview, tags, manual note, date and
    // like/"+" inside — no solid block below.
    Widget tagChip(String label, {bool manual = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white24,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (manual) ...[
            const Icon(Icons.edit, size: 12, color: Colors.white70),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
    final bool hasDetails =
        preview.isNotEmpty ||
        note.tags.isNotEmpty ||
        (mark?.customTags.isNotEmpty ?? false) ||
        (mark?.notes.isNotEmpty ?? false);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap:
            widget.onTap ??
            () {
              if (note.id == null) return;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => JournalDetailPage(noteId: note.id!),
                ),
              );
            },
        child: Stack(
          children: [
            if (heroImages.isNotEmpty &&
                note.heroMode == NoteHeroMode.grid &&
                heroImages.length > 1)
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                itemCount: heroImages.length,
                itemBuilder: (context, index) => AspectRatio(
                  aspectRatio: 1,
                  child: _JournalCardImage(
                    image: heroImages[index],
                    linkResolver: _linkResolver,
                    interactive: widget.interactiveCover,
                  ),
                ),
              )
            else
              AspectRatio(
                aspectRatio: hasDetails ? 4 / 3 : 16 / 9,
                child: heroImages.isEmpty
                    ? ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Center(
                          child: Icon(Icons.menu_book, size: 40),
                        ),
                      )
                    : _JournalCardImage(
                        image: heroImages.first,
                        linkResolver: _linkResolver,
                        interactive: widget.interactiveCover,
                      ),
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
                title: note.title,
                subtitle: note.subtitle ?? '',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        (mark?.favorite ?? false)
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: (mark?.favorite ?? false)
                            ? Theme.of(context).colorScheme.error
                            : null,
                      ),
                      tooltip: (mark?.favorite ?? false) ? 'Unlike' : 'Like',
                      onPressed: !_markLoaded
                          ? null
                          : () => _setMarkFields(
                              favorite: !(mark?.favorite ?? false),
                            ),
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.add, color: Colors.white),
                      tooltip: context.tr('More options'),
                      onSelected: (choice) async {
                        switch (choice) {
                          case 'watch_later':
                            await _setMarkFields(
                              watchLater: !(mark?.watchLater ?? false),
                            );
                          case 'read':
                            await _setMarkFields(read: !(mark?.read ?? false));
                          case 'nsfw':
                            final bool next = !(mark?.nsfw ?? false);
                            await _setMarkFields(nsfw: next);
                            await ContentMarks.instance.setElementNsfw(
                              'journal:${note.id}',
                              next,
                            );
                          case 'folder':
                            if (note.id != null) {
                              await chooseImportFolder(
                                context,
                                section: 'notes',
                                label: context.tr('Journal / Notes'),
                                itemId: '${note.id}',
                                moveExisting: true,
                                notifyWhenEmpty: true,
                              );
                            }
                          case 'edit':
                            await _editMark();
                          case 'share':
                          case 'export':
                            await shareOrExportNote(
                              context,
                              note,
                              export: choice == 'export',
                            );
                          case 'browser':
                            final String? link = _feedLink;
                            if (link != null) launch(link);
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem<String>(
                          value: 'watch_later',
                          child: ListTile(
                            // State-aware like the feed menu
                            // (feeds.dart): a check when the
                            // item is already saved, a clock
                            // when it is not — never a static
                            // icon that reads as already-done.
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
                              (mark?.read ?? false)
                                  ? 'Mark as unread'
                                  : 'Mark as read',
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'nsfw',
                          child: ListTile(
                            leading: const Icon(Icons.visibility_off_outlined),
                            title: Text(
                              (mark?.nsfw ?? false)
                                  ? 'Unmark NSFW'
                                  : 'Mark NSFW',
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'folder',
                          child: ListTile(
                            leading: Icon(Icons.folder_outlined),
                            title: Text(context.tr('Move to folder')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem<String>(
                          value: 'edit',
                          child: ListTile(
                            leading: Icon(Icons.edit_outlined),
                            title: Text(context.tr('Edit tags and notes')),
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        Share.popupMenuItem(context: context),
                        Share.exportPopupMenuItem(context: context),
                        if (_feedLink != null)
                          PopupMenuItem<String>(
                            value: 'browser',
                            child: ListTile(
                              leading: Icon(Icons.open_in_browser),
                              title: Text(context.tr('Open in browser')),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                details: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (preview.isNotEmpty)
                        Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (note.tags.isNotEmpty ||
                          (mark?.customTags.isNotEmpty ?? false)) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final String tag in note.tags) tagChip(tag),
                            for (final String tag
                                in mark?.customTags ?? const [])
                              tagChip(tag, manual: true),
                          ],
                        ),
                      ],
                      if (mark?.notes.isNotEmpty ?? false) ...[
                        const SizedBox(height: 6),
                        Text(mark!.notes, style: const TextStyle(fontSize: 12)),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        DateFormatting.named(note.updatedAt),
                        style: const TextStyle(fontSize: 12),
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

/// One header image of a journal card: a thin wrapper around
/// the shared [CoverImage] — the rendering (file, URL, resolved
/// post link) lives there, so journal, story and chapter covers
/// never drift apart. See [CoverImage] for the `interactive`
/// rule: a card's cover never swallows the tap.
class _JournalCardImage extends StatelessWidget {
  const _JournalCardImage({
    required this.image,
    this.linkResolver,
    this.interactive = true,
  });

  final NoteImage image;

  final PublicationLinkResolver? linkResolver;

  final bool interactive;

  @override
  Widget build(BuildContext context) => CoverImage(
    image: image,
    linkResolver: linkResolver,
    interactive: interactive,
  );
}

/// The Edit dialog of a journal's "+" menu: the manual tags
/// and note the Feeds search matches (same as feeds).
class _JournalMarkEditDialog extends StatefulWidget {
  const _JournalMarkEditDialog({this.mark});

  final FeedMark? mark;

  @override
  State<_JournalMarkEditDialog> createState() => _JournalMarkEditDialogState();
}

class _JournalMarkEditDialogState extends State<_JournalMarkEditDialog> {
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.mark?.customTags ?? const []).join(' '),
  );
  late final TextEditingController _notesController = TextEditingController(
    text: widget.mark?.notes ?? '',
  );

  @override
  void dispose() {
    _tagsController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String text) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    return tags;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Edit journal')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _tagsController,
            decoration: InputDecoration(
              labelText: 'Tags',
              hintText: context.tr('space separated'),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _notesController,
            decoration: const InputDecoration(
              labelText: 'Note',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(
            (widget.mark ?? FeedMark(key: '')).copyWith(
              customTags: _parseTags(_tagsController.text),
              notes: _notesController.text.trim(),
            ),
          ),
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}

/// The read view of one journal: hero, title, subtitle, tags,
/// the ordered blocks, and the content it links to.
/// [linkResolver] is the shared post-link resolver for the
/// blocks and the linked content; when null the page resolves
/// with its own.
class JournalDetailPage extends StatefulWidget {
  const JournalDetailPage({super.key, required this.noteId, this.linkResolver});

  final int noteId;

  final PublicationLinkResolver? linkResolver;

  @override
  State<JournalDetailPage> createState() => _JournalDetailPageState();
}

class _JournalDetailPageState extends State<JournalDetailPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  late Future<StudioNote?> _noteFuture = _load();

  Future<StudioNote?> _load() => _repository.getNote(widget.noteId);

  @override
  void initState() {
    super.initState();
    // Notes-only signal, same as the Journal list: a mark
    // write (like, Watch Later) must not reload the note —
    // the card setStates its own mark (build 2, item 9).
    StudioRepository.notesVersion.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.notesVersion.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _noteFuture = _load();
    });
  }

  Future<void> _openEditor(StudioNote note) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => NoteEditorPage(note: note)));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StudioNote?>(
      future: _noteFuture,
      builder: (context, snapshot) {
        final StudioNote? note = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: HexagonalLoadingIndicator()),
          );
        }
        if (note == null) {
          return Scaffold(
            appBar: TransparentAppBar(
              child: DefaultAppBar(title: Text(context.tr('Journal'))),
            ),
            drawer: routerDrawerFor(context),
            body: Center(
              child: Text(context.tr('This journal no longer exists.')),
            ),
          );
        }
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(note.title),
              actions: [
                IconButton(
                  icon: const Icon(Icons.edit),
                  tooltip: context.tr('Edit journal'),
                  onPressed: () => _openEditor(note),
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
                JournalEntryCard(
                  note: note,
                  onTap: () {},
                  interactiveCover: true,
                ),
                const SizedBox(height: 16),
                BlockListView(
                  blocks: displayBlocksForNote(note),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  linkResolver: _linkResolver,
                ),
                if (note.links.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Linked content'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  _LinkedContentList(
                    links: note.links,
                    linkResolver: _linkResolver,
                  ),
                ],
                const SizedBox(height: 24),
                AttachmentSection(
                  ownerKind: AttachmentOwner.journal,
                  ownerId: '${widget.noteId}',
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

/// The content a note/journal links to, as tappable chips.
/// Images and posts render in a grid (see
/// [_LinkedContentGrid]) — never a list — with post links
/// resolved to the post's real image through the shared
/// post-link resolver.
class _LinkedContentList extends StatelessWidget {
  const _LinkedContentList({required this.links, this.linkResolver});

  final List<NoteLink> links;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final List<NoteLink> media = links
        .where(
          (link) => link.targetType == 'image' || link.targetType == 'feed',
        )
        .toList();
    final List<NoteLink> rest = links
        .where(
          (link) => link.targetType != 'image' && link.targetType != 'feed',
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (media.isNotEmpty)
          _LinkedContentGrid(links: media, linkResolver: linkResolver),
        if (rest.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final NoteLink link in rest) _LinkedContentChip(link: link),
            ],
          ),
      ],
    );
  }
}

class _LinkedContentGrid extends StatelessWidget {
  const _LinkedContentGrid({required this.links, this.linkResolver});

  final List<NoteLink> links;

  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
      ),
      itemCount: links.length,
      itemBuilder: (context, index) {
        final NoteLink link = links[index];
        final String? url = link.targetLink;
        if (url == null || url.isEmpty) return const SizedBox.shrink();
        // A direct image URL renders as-is; a post link
        // resolves to the post's real image — an HTML post page
        // can never render as an image (it showed the broken
        // placeholder); anything else is an icon + host tile
        // that opens in the browser, never a bare-URL tile.
        if (isDirectImageUrl(url)) {
          return Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: InkWell(
              onTap: () => openMediaViewer(
                context,
                imageUrl: url,
                title: context.tr('Image'),
              ),
              child: CachedNetworkImage(
                imageUrl: url,
                httpHeaders: mediaHttpHeaders(url),
                cacheManager: context.read<BaseCacheManager>(),
                fit: BoxFit.cover,
                placeholder: (context, url) =>
                    const Center(child: HexagonalLoadingIndicator()),
                errorWidget: (context, url, error) =>
                    const Icon(Icons.image_not_supported, size: 48),
              ),
            ),
          );
        }
        if (parseCharacterPublicationLink(url) != null) {
          return ResolvedPostGridTile(url: url, linkResolver: linkResolver);
        }
        return ExternalLinkGridTile(
          url: url,
          icon: link.targetType == 'feed' ? Icons.article : Icons.image,
        );
      },
    );
  }
}

/// One linked row (work, character, contact, reference, lore,
/// note/journal, manual work): its title, resolved lazily;
/// tap opens it.
class _LinkedContentChip extends StatelessWidget {
  const _LinkedContentChip({required this.link});

  final NoteLink link;

  Future<({String label, VoidCallback? onTap, Widget? avatar})> _resolve(
    BuildContext context,
  ) async {
    final AppStorage storage = context.read<AppStorage>();
    final StudioRepository repository = StudioRepository(
      database: storage.sqlite,
    );
    switch (link.targetType) {
      case 'work':
        final StudioWork? work = link.targetId == null
            ? null
            : await repository.getWork(link.targetId!);
        return (
          label: work == null ? 'Work' : '${work.kind.label}: ${work.title}',
          avatar: null,
          onTap: work == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => WorkDetailPage(workId: work.id!),
                  ),
                ),
        );
      case 'manual':
        final ManualPublishedWork? manual = link.targetId == null
            ? null
            : await repository.getManualPublished(link.targetId!);
        return (
          label: manual?.title ?? 'Manual work',
          avatar: null,
          onTap: manual == null
              ? null
              : () => openCreatorManualDetail(
                  context,
                  entry: manual,
                  repository: repository,
                ),
        );
      case 'creator':
        // §409 source-post Creator element; the note lives on
        // that element's detail, the chip just names it.
        return (label: context.tr('Creator work'), avatar: null, onTap: null);
      case 'character':
        final StudioCharacter? character = link.targetId == null
            ? null
            : await CharacterRepository(
                database: storage.sqlite,
              ).get(link.targetId!);
        return (
          label: character?.name ?? 'Character',
          avatar: null,
          onTap: character == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        CharacterDetailPage(characterId: character.id!),
                  ),
                ),
        );
      case 'contact':
        final Contact? contact = link.targetId == null
            ? null
            : await ContactRepository(
                database: storage.sqlite,
              ).get(link.targetId!);
        return (
          label: contact?.name ?? 'Contact',
          avatar: null,
          onTap: contact == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        ContactDetailPage(contactId: contact.id!),
                  ),
                ),
        );
      case 'reference':
        final StudioReference? reference = link.targetId == null
            ? null
            : await repository.getReference(link.targetId!);
        return (
          label: reference?.title ?? 'Reference',
          avatar: null,
          onTap: reference == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        ReferenceViewerPage(reference: reference),
                  ),
                ),
        );
      case 'lore':
        final LoreEntry? entry = link.targetId == null
            ? null
            : await repository.getLoreEntry(link.targetId!);
        return (
          label: entry?.title ?? 'Lore entry',
          avatar: entry?.sourceUrl == null || entry!.sourceUrl!.isEmpty
              ? null
              : _wikiLinkIcon(entry.sourceUrl!),
          onTap: entry == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        LoreEntryDetailPage(entryId: entry.id!),
                  ),
                ),
        );
      case 'comic':
        final CreatorComic? comic = (await CreatorComicsStore.all())
            .where((candidate) => candidate.id == link.targetLink)
            .firstOrNull;
        final bool comicHidden =
            comic != null && nsfwHiddenSwitch.value && comic.nsfw;
        return (
          label: comic == null
              ? 'Comic'
              : comicHidden
              ? 'NSFW comic hidden'
              : 'Comic · '
                    '${comic.scope == 'fiction' ? 'Fiction' : 'Creator'}: '
                    '${comic.title}',
          avatar: null,
          onTap: comic == null || comicHidden
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => CreatorComicReaderPage(comic: comic),
                  ),
                ),
        );
      case 'folder':
        final SectionFolder? folder = link.targetLink == null
            ? null
            : await SectionFoldersStore.byId(link.targetLink!);
        final bool folderHidden =
            folder != null && nsfwHiddenSwitch.value && folder.nsfw;
        return (
          label: folder == null
              ? 'Folder'
              : folderHidden
              ? 'NSFW folder hidden'
              : 'Folder · ${folder.section}: ${folder.title}',
          avatar: null,
          onTap: folder == null || folderHidden
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => SectionFoldersPage(
                      section: folder.section,
                      label: folder.title,
                      parentId: folder.id,
                    ),
                  ),
                ),
        );
      case 'story':
        final CharacterStory? story = link.targetId == null
            ? null
            : await CharacterRepository(
                database: storage.sqlite,
              ).getStory(link.targetId!);
        final bool storyHidden =
            story != null && nsfwHiddenSwitch.value && story.nsfw;
        return (
          label: story == null
              ? 'Story'
              : storyHidden
              ? 'NSFW story hidden'
              : '${story.kind.label}: ${story.title}',
          avatar: null,
          onTap: story == null || storyHidden
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => StoryDetailPage(storyId: story.id!),
                  ),
                ),
        );
      case 'material':
        final StudioMaterial? material = link.targetId == null
            ? null
            : await repository.getMaterial(link.targetId!);
        return (
          label: material == null ? 'Material' : 'Material: ${material.name}',
          avatar: null,
          onTap: material == null
              ? null
              : () => showMaterialEditDialog(context, material: material),
        );
      case 'wiki':
        final LoreEntry? wiki = link.targetId == null
            ? null
            : await repository.getLoreEntry(link.targetId!);
        return (
          label: wiki == null ? 'Wiki' : 'Wiki: ${wiki.title}',
          // The real icon of that wiki (Okami, 2026-12-12
          // §163), not the generic globe.
          avatar: _wikiLinkIcon(wiki?.sourceUrl ?? link.targetLink),
          onTap: wiki == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        LoreEntryDetailPage(entryId: wiki.id!),
                  ),
                ),
        );
      case 'note':
      case 'journal':
        final StudioNote? note = link.targetId == null
            ? null
            : await repository.getNote(link.targetId!);
        return (
          label: note?.title ?? 'Note',
          avatar: null,
          onTap: note == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => note.isJournal
                        ? JournalDetailPage(noteId: note.id!)
                        : NoteEditorPage(note: note),
                  ),
                ),
        );
      default:
        // An unknown link kind shows its host, never the raw
        // URL; tap opens it in the browser.
        final String host = linkHost(link.targetLink ?? '');
        return (
          label: host.isNotEmpty ? host : link.targetType,
          avatar: null,
          onTap: link.targetLink == null
              ? null
              : () => openInlineLink(context, link.targetLink!),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({String label, VoidCallback? onTap, Widget? avatar})>(
      future: _resolve(context),
      builder: (context, snapshot) {
        final ({String label, VoidCallback? onTap, Widget? avatar}) resolved =
            snapshot.data ??
            (label: link.targetType, onTap: null, avatar: null);
        return ActionChip(
          avatar: resolved.avatar ?? Icon(_linkIcon(link.targetType), size: 18),
          label: Text(resolved.label),
          onPressed: resolved.onTap,
        );
      },
    );
  }

  /// The real icon of the wiki a link points to: the bundled
  /// favicon when there is one (Fandom, Wikipedia…), else the
  /// site's own favicon (WikiFur, custom wikis), else a book —
  /// never the generic globe (Okami, 2026-12-12 §163).
  Widget _wikiLinkIcon(String? url) {
    if (url == null || url.isEmpty) {
      return const Icon(Icons.menu_book, size: 18);
    }
    if (getFaviconHost(url) != null ||
        networkFaviconCandidates.containsKey(
          Uri.tryParse(url)?.host.toLowerCase(),
        )) {
      // §318: known network-favicon hosts (WikiFur, Fanlore,
      // Fimfiction) show their real icon, never the book.
      return SiteFavicon(url: url, size: 18);
    }
    final String? host = Uri.tryParse(url)?.host.toLowerCase();
    if (host == null || host.isEmpty) {
      return const Icon(Icons.menu_book, size: 18);
    }
    return SiteLinkFavicon(url: url, size: 18, fallbackIcon: Icons.menu_book);
  }

  IconData _linkIcon(String type) => switch (type) {
    'work' => Icons.work,
    'manual' => Icons.photo,
    'creator' => Icons.brush_outlined,
    'character' => Icons.person,
    'contact' => Icons.contacts,
    'reference' => Icons.bookmark,
    'lore' => Icons.menu_book,
    'comic' => Icons.auto_stories,
    'folder' => Icons.folder_outlined,
    'story' => Icons.book,
    'material' => Icons.inventory_2_outlined,
    'wiki' => Icons.menu_book,
    'note' || 'journal' => Icons.note,
    'feed' => Icons.article,
    'image' => Icons.image,
    _ => Icons.link,
  };
}

/// Adds a new note or edits an existing one — a short note
/// (1000-character limit, title, linked content, attached
/// images in a grid) or a journal (title, subtitle, tags, hero
/// choice, ordered blocks on the shared engine).
/// [linkResolver] is the shared post-link resolver for the
/// linked-content preview and the attached images; when null
/// the editor resolves with its own.
class NoteEditorPage extends StatefulWidget {
  const NoteEditorPage({
    super.key,
    this.note,
    this.workId,
    this.initialType,
    this.initialLinks = const [],
    this.linkResolver,
  });

  final StudioNote? note;

  /// Pre-links the new note to this work (opened from a work
  /// detail page).
  final int? workId;

  /// The type a new note is created as (the create flow asks
  /// first); an existing note keeps its own type.
  final StudioNoteType? initialType;

  /// §409: links a new note starts with (Creator element).
  final List<NoteLink> initialLinks;

  final PublicationLinkResolver? linkResolver;

  @override
  State<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends State<NoteEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<NoteEditorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final PublicationLinkResolver _linkResolver =
      widget.linkResolver ?? PublicationLinkResolver();

  late final TextEditingController _titleController = TextEditingController(
    text: widget.note?.title ?? '',
  );
  late final TextEditingController _bodyController = TextEditingController(
    text: widget.note?.body ?? '',
  );
  late final TextEditingController _subtitleController = TextEditingController(
    text: widget.note?.subtitle ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.note?.tags ?? const []).join(' '),
  );

  late final Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  late int? _workId = widget.note?.workId ?? widget.workId;

  late final StudioNoteType _type =
      widget.note?.type ?? widget.initialType ?? StudioNoteType.note;

  /// Journals edit ordered blocks; notes keep their text in
  /// the body field. An old body-only note opens as one text
  /// block when its type is journal.
  late List<JournalBlock> _blocks = widget.note == null
      ? const []
      : widget.note!.isJournal
      ? displayBlocksForNote(widget.note!)
      : widget.note!.blocks;

  late List<NoteLink> _links = widget.note?.links ?? widget.initialLinks;

  late List<NoteImage> _images = widget.note?.images ?? const [];

  late NoteHeroMode? _heroMode = widget.note?.heroMode;

  late String? _heroImage = widget.note?.heroImage;

  /// The feed category the journal appears under in Feeds —
  /// picked here, stored on the note (build 2).
  late FeedCategory _category = widget.note?.category ?? FeedCategory.general;

  bool _saving = false;

  /// §1083: autosaved draft via the shared EditorDraftMixin
  /// (journal, lore, stories, characters — same system).
  @override
  String get draftKey => noteDraftKey(
    noteId: widget.note?.id,
    type: _type,
    workId: widget.note?.workId ?? widget.workId,
  );

  @override
  bool get draftIsNew => widget.note == null;
  late bool _nsfw =
      widget.note?.id != null &&
      ContentMarks.instance.isElementNsfw('journal:${widget.note!.id}');

  String? _formError;

  bool get _isJournal => _type == StudioNoteType.journal;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    // §1082 preview live + §1083 autosave on every field.
    listenDraftControllers([
      _titleController,
      _bodyController,
      _subtitleController,
      _tagsController,
    ]);
  }

  @override
  Map<String, dynamic> draftStateJson() => NoteDraftState(
    title: _titleController.text,
    body: _bodyController.text,
    subtitle: _subtitleController.text,
    tagsText: _tagsController.text,
    workId: _workId,
    type: _type,
    category: _category,
    heroImage: _heroImage,
    heroMode: _heroMode,
    blocks: _blocks,
    links: _links,
    images: _images,
    nsfw: _nsfw,
  ).toJson();

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    final NoteDraftState state = NoteDraftState.fromJson(json);
    _titleController.text = state.title;
    _bodyController.text = state.body;
    _subtitleController.text = state.subtitle;
    _tagsController.text = state.tagsText;
    setState(() {
      _workId = state.workId;
      _category = state.category;
      _heroImage = state.heroImage;
      _heroMode = state.heroMode;
      _blocks = state.blocks;
      _links = state.links;
      _images = state.images;
      _nsfw = state.nsfw;
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      NoteDraftState.fromJson(json).isEmptyContent;

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    _bodyController.dispose();
    _subtitleController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String text) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    return tags;
  }

  /// §490: the editor's current draft as a note, so the "+"
  /// options Share/Export what is on screen (unsaved edits
  /// included) and _save persists exactly the same snapshot.
  /// Built directly (not copyWith) so clearing the linked work
  /// really clears it — copyWith cannot set a nullable field
  /// to null.
  StudioNote _currentNote() {
    final String title = _titleController.text.trim();
    return StudioNote(
      id: widget.note?.id,
      title: title.isEmpty ? (widget.note?.title ?? 'Note') : title,
      body: _isJournal
          ? _blocks
                .where((block) => block.type == JournalBlockType.text)
                .map((block) => block.text)
                .join('\n\n')
          : _bodyController.text.trim(),
      workId: _workId,
      type: _type,
      tags: _isJournal ? _parseTags(_tagsController.text) : const [],
      images: _images,
      blocks: _isJournal ? _blocks : const [],
      links: _links,
      subtitle: _isJournal && _subtitleController.text.trim().isNotEmpty
          ? _subtitleController.text.trim()
          : null,
      heroImage: _isJournal ? _heroImage : null,
      heroMode: _isJournal ? _heroMode : null,
      category: _category,
      createdAt: widget.note?.createdAt,
      updatedAt: widget.note?.updatedAt,
    );
  }

  Future<void> _save() async {
    final String title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _formError = 'Give the note a title.');
      return;
    }
    final StudioNote note = _currentNote();
    if (!_isJournal && note.body.length > noteContentLimit) {
      setState(
        () => _formError = 'A note holds up to $noteContentLimit characters.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final int savedId;
      if (note.id == null) {
        savedId = await _repository.insertNote(note);
        await ContentMarks.instance.setElementNsfw('journal:$savedId', _nsfw);
      } else {
        savedId = note.id!;
        await _repository.updateNote(note);
        await ContentMarks.instance.setElementNsfw('journal:$savedId', _nsfw);
      }
      await finishDraft();
      if (mounted) Navigator.of(context).pop(savedId);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the note: $e';
      });
    }
  }

  Future<void> _confirmDelete(StudioNote note) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${note.title}?'),
        content: Text(
          context.tr('This deletes the note. This cannot be undone.'),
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
      await finishDraft();
      await _repository.deleteNote(note.id!);
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  Future<void> _addLink() async {
    final NoteLink? link = await showDialog<NoteLink>(
      context: context,
      builder: (context) => const _AddLinkDialog(),
    );
    if (link == null) return;
    setState(() {
      if (!_links.contains(link)) _links = [..._links, link];
    });
    scheduleDraftAutosave();
  }

  Future<void> _addImage() async {
    final NoteImage? image = await showDialog<NoteImage>(
      context: context,
      builder: (context) => const _AddNoteImageDialog(),
    );
    if (image == null) return;
    setState(() {
      if (!_images.contains(image)) _images = [..._images, image];
    });
    scheduleDraftAutosave();
  }

  /// §1082/§1083: PC/tablet preview right (shared layout);
  /// phone/narrow single column. Short notes keep no preview.
  Widget _editorWithPreview(BuildContext context) {
    if (!_isJournal) return _editorForm(context);
    return EditorPreviewLayout(
      form: _editorForm(context),
      preview: _previewContent(context),
    );
  }

  Widget _previewContent(BuildContext context) {
    final StudioNote draft = _currentNote();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JournalEntryCard(
          note: draft,
          onTap: () {},
          interactiveCover: true,
          linkResolver: _linkResolver,
        ),
        const SizedBox(height: 16),
        BlockListView(
          blocks: displayBlocksForNote(draft),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          linkResolver: _linkResolver,
        ),
        if (draft.links.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            context.tr('Linked content'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          _LinkedContentList(links: draft.links, linkResolver: _linkResolver),
        ],
      ],
    );
  }

  Widget _editorForm(BuildContext context) {
    return LimitedWidthLayout.builder(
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
          if (_isJournal) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _subtitleController,
              decoration: const InputDecoration(
                labelText: 'Subtitle',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            TagInput(controller: _tagsController, labelText: 'Tags'),
            const SizedBox(height: 16),
            FeedCategoryDropdown(
              value: _category,
              labelText: 'Feed category',
              outlined: true,
              enabled: !_saving,
              onChanged: (value) {
                setState(() => _category = value);
                scheduleDraftAutosave();
              },
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('Hero image'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            SizedBox(height: 8),
            SegmentedButton<NoteHeroMode>(
              segments: [
                ButtonSegment(
                  value: NoteHeroMode.single,
                  label: Text(context.tr('Single image')),
                ),
                ButtonSegment(
                  value: NoteHeroMode.grid,
                  label: Text(context.tr('Grid')),
                ),
              ],
              selected: {_heroMode ?? NoteHeroMode.single},
              onSelectionChanged: _saving
                  ? null
                  : (selection) {
                      setState(() => _heroMode = selection.single);
                      scheduleDraftAutosave();
                    },
            ),
            const SizedBox(height: 8),
            _HeroPicker(
              images: _images,
              blocks: _blocks,
              selected: _heroImage,
              onSelected: (value) {
                setState(() => _heroImage = value);
                scheduleDraftAutosave();
              },
            ),
          ] else ...[
            const SizedBox(height: 16),
            TextField(
              controller: _bodyController,
              decoration: InputDecoration(
                labelText: 'Note',
                border: const OutlineInputBorder(),
                counterText:
                    '${_bodyController.text.length} / $noteContentLimit',
              ),
              maxLines: null,
              minLines: 8,
              maxLength: noteContentLimit,
              enabled: !_saving,
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 16),
          if (_isJournal) ...[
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
            const SizedBox(height: 16),
          ],
          Text(
            context.tr('Linked content'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_links.isNotEmpty) ...[
            _LinkedContentList(links: _links, linkResolver: _linkResolver),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: _saving ? null : _addLink,
            icon: const Icon(Icons.add_link),
            label: Text(context.tr('Link content')),
          ),
          const SizedBox(height: 16),
          FutureBuilder<List<StudioWork>>(
            future: _worksFuture,
            builder: (context, snapshot) {
              // The dropdown mounts only once the works are
              // loaded: while they load, no item matches a
              // pre-linked work id and the dropdown would
              // assert that exactly one item has the value.
              // The value is also clamped to a work that is
              // actually in the list (a deleted work falls
              // back to 'No work').
              if (!snapshot.hasData) {
                return const LinearProgressIndicator();
              }
              final List<StudioWork> works = snapshot.data!;
              return DropdownButtonFormField<int?>(
                initialValue: works.any((work) => work.id == _workId)
                    ? _workId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Linked work',
                  border: OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<int?>(child: Text(context.tr('No work'))),
                  for (final StudioWork work in works)
                    DropdownMenuItem<int?>(
                      value: work.id,
                      child: Text('${work.kind.label}: ${work.title}'),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (int? value) {
                        setState(() => _workId = value);
                        scheduleDraftAutosave();
                      },
              );
            },
          ),
          const SizedBox(height: 16),
          Text(
            context.tr('Attached images'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_images.isNotEmpty) ...[
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                // The tile is the image plus its file name
                // below it, so the cell is taller than square.
                childAspectRatio: 0.8,
              ),
              itemCount: _images.length,
              itemBuilder: (context, index) {
                final NoteImage image = _images[index];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Card(
                            clipBehavior: Clip.antiAlias,
                            margin: EdgeInsets.zero,
                            child: _JournalCardImage(
                              image: image,
                              linkResolver: _linkResolver,
                            ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: IconButton(
                              icon: const Icon(Icons.remove_circle),
                              tooltip: context.tr('Remove image'),
                              onPressed: _saving
                                  ? null
                                  : () {
                                      setState(
                                        () => _images = _images
                                            .where((other) => other != image)
                                            .toList(),
                                      );
                                      scheduleDraftAutosave();
                                    },
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _attachedFileName(image),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: _saving ? null : _addImage,
            icon: const Icon(Icons.add_photo_alternate),
            label: Text(context.tr('Attach image')),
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
            label: Text(
              _saving ? 'Saving…' : 'Save ${_isJournal ? 'journal' : 'note'}',
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.note == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            isNew
                ? 'New ${_isJournal ? 'journal' : 'note'}'
                : 'Edit ${_isJournal ? 'journal' : 'note'}',
          ),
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
            NoteOptionsButton(
              note: widget.note ?? StudioNote(title: 'Note', type: _type),
              noteBuilder: _currentNote,
            ),
            if (!isNew)
              IconButton(
                icon: const Icon(Icons.delete),
                tooltip: 'Delete ${_isJournal ? 'journal' : 'note'}',
                onPressed: _saving ? null : () => _confirmDelete(widget.note!),
              ),
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save ${_isJournal ? 'journal' : 'note'}',
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      body: _editorWithPreview(context),
    );
  }
}

/// The file name under an attached-image tile: a stored local
/// file's name without the timestamp prefix the store adds
/// (`<timestamp>_<original>`), or the last URL segment for a
/// remote image or post link.
String _attachedFileName(NoteImage image) {
  if (image.isFile) return _storedDisplayName(image.value);
  final List<String> segments =
      Uri.tryParse(image.value)?.pathSegments ?? const [];
  return segments.isNotEmpty ? segments.last : image.value;
}

/// The display name of a stored local file: the store prefixes
/// every file name with a microsecond timestamp
/// (`<timestamp>_<original>`), which is an implementation detail
/// — the tile shows the original name.
String _storedDisplayName(String stored) =>
    stored.replaceFirst(RegExp(r'^\d+_'), '');

/// The label of a hero-image candidate in the picker: a stored
/// local file's name without its timestamp prefix, or the last
/// segment of a URL — never the raw stored value.
String _heroCandidateLabel(String value) {
  if (value.contains('/')) {
    final List<String> segments = Uri.tryParse(value)?.pathSegments ?? const [];
    return segments.isNotEmpty ? segments.last : value;
  }
  return _storedDisplayName(value);
}

/// Picks the journal's hero image from the attached images
/// and the image blocks (a single image shown large, or the
/// grid — see [NoteHeroMode]).
class _HeroPicker extends StatelessWidget {
  const _HeroPicker({
    required this.images,
    required this.blocks,
    required this.selected,
    required this.onSelected,
  });

  final List<NoteImage> images;

  final List<JournalBlock> blocks;

  final String? selected;

  final ValueChanged<String?> onSelected;

  List<String> get _candidates => journalHeroCandidates(
    images,
    blocks,
  ).map((image) => image.value).toSet().toList();

  @override
  Widget build(BuildContext context) {
    final List<String> candidates = _candidates;
    if (candidates.isEmpty) {
      return Text(
        context.tr(
          'Attach an image or add an image, grid, post or link block first.',
        ),
      );
    }
    return DropdownButtonFormField<String?>(
      initialValue: candidates.contains(selected) ? selected : null,
      decoration: const InputDecoration(
        labelText: 'Hero image',
        border: OutlineInputBorder(),
      ),
      items: [
        DropdownMenuItem<String?>(child: Text(context.tr('No hero image'))),
        for (final String value in candidates)
          DropdownMenuItem<String?>(
            value: value,
            child: Text(
              _heroCandidateLabel(value),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onSelected,
    );
  }
}

/// Links a note/journal to any content of the app: pick the
/// kind, then the item (or paste a link for feeds/images).
class _AddLinkDialog extends StatefulWidget {
  const _AddLinkDialog();

  @override
  State<_AddLinkDialog> createState() => _AddLinkDialogState();
}

class _AddLinkDialogState extends State<_AddLinkDialog> {
  String _type = 'work';

  final TextEditingController _urlController = TextEditingController();

  String? _pickedKey;

  String? _pickedLabel;

  String? _error;

  static const List<(String, String)> _types = [
    ('work', 'Request / Project'),
    ('manual', 'Manual work'),
    ('character', 'Character'),
    ('contact', 'Contact'),
    ('reference', 'Reference'),
    ('lore', 'Lore entry'),
    ('comic', 'Comic'),
    ('folder', 'Folder'),
    ('story', 'Story / Fanfic'),
    ('material', 'Material'),
    ('wiki', 'Wiki'),
    ('note', 'Note / Journal'),
    ('feed', 'Feed item (link)'),
    ('image', 'Image (link)'),
  ];

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pickItem() async {
    final AppStorage storage = context.read<AppStorage>();
    final StudioRepository repository = StudioRepository(
      database: storage.sqlite,
    );
    final (String title, List<(String, String)> items) = switch (_type) {
      'work' => (
        'Pick a request or project',
        [
          for (final StudioWork work in await repository.allWorks())
            ('${work.id!}', '${work.kind.label}: ${work.title}'),
        ],
      ),
      'manual' => (
        'Pick a manual work',
        [
          for (final ManualPublishedWork manual
              in await repository.allManualPublished())
            ('${manual.id!}', manual.title),
        ],
      ),
      'character' => (
        'Pick a character',
        [
          for (final StudioCharacter character in await CharacterRepository(
            database: storage.sqlite,
          ).all())
            ('${character.id!}', character.name),
        ],
      ),
      'contact' => (
        'Pick a contact',
        [
          for (final Contact contact in await ContactRepository(
            database: storage.sqlite,
          ).all())
            ('${contact.id!}', contact.name),
        ],
      ),
      'reference' => (
        'Pick a reference',
        [
          for (final StudioReference reference
              in await repository.allReferences())
            ('${reference.id!}', reference.title),
        ],
      ),
      'lore' => (
        'Pick a lore entry',
        [
          for (final LoreEntry entry in await repository.allLoreEntries())
            ('${entry.id!}', entry.title),
        ],
      ),
      'comic' => (
        'Pick a comic',
        [
          for (final CreatorComic comic in await CreatorComicsStore.all())
            (
              comic.id,
              '${comic.scope == 'fiction' ? 'Fiction' : 'Creator'}: '
                  '${comic.title}',
            ),
        ],
      ),
      'folder' => (
        'Pick a folder',
        [
          for (final SectionFolder folder in await SectionFoldersStore.all())
            (folder.id, '${folder.section}: ${folder.title}'),
        ],
      ),
      'story' => (
        'Pick a story or fanfic',
        [
          for (final CharacterStory story in await CharacterRepository(
            database: storage.sqlite,
          ).allStories())
            ('${story.id!}', '${story.kind.label}: ${story.title}'),
        ],
      ),
      'material' => (
        'Pick a material',
        [
          for (final StudioMaterial material in await repository.allMaterials())
            (
              '${material.id!}',
              material.category.isEmpty
                  ? material.name
                  : '${material.category}: ${material.name}',
            ),
        ],
      ),
      'wiki' => (
        'Pick a wiki entry',
        [
          // §142: not only wikis already imported in Fiction —
          // import a new one (search/paste) or add a link.
          ('__import__', 'Import new wiki…'),
          ('__link__', 'Add wiki link…'),
          for (final LoreEntry entry in await repository.allLoreEntries())
            if (entry.source != LoreSource.local ||
                (entry.sourceUrl ?? '').isNotEmpty)
              ('${entry.id!}', entry.title),
        ],
      ),
      'note' => (
        'Pick a note or journal',
        [
          for (final StudioNote note in await repository.allNotes())
            ('${note.id!}', note.title),
        ],
      ),
      _ => ('', const <(String, String)>[]),
    };
    if (!mounted) return;
    final String? id = await showDialog<String>(
      context: context,
      builder: (context) => _LinkItemPickerDialog(title: title, items: items),
    );
    if (id == null) return;
    if (id == '__import__' || id == '__link__') {
      final LoreEntry? entry = await showWikiImportOrLink(
        context,
        mode: id == '__import__' ? 'import' : 'link',
      );
      if (entry == null || !mounted) return;
      setState(() {
        _pickedKey = '${entry.id!}';
        _pickedLabel = entry.title;
      });
      return;
    }
    setState(() {
      _pickedKey = id;
      _pickedLabel = items.firstWhere((item) => item.$1 == id).$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool needsUrl = _type == 'feed' || _type == 'image';
    return AlertDialog(
      title: Text(context.tr('Link content')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: 'Kind',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final (String value, String label) in _types)
                DropdownMenuItem<String>(value: value, child: Text(label)),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _type = value;
                _pickedKey = null;
                _pickedLabel = null;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 16),
          if (needsUrl)
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: 'Link *',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              keyboardType: TextInputType.url,
            )
          else
            OutlinedButton.icon(
              onPressed: _pickItem,
              icon: const Icon(Icons.search),
              label: Text(_pickedLabel ?? 'Pick an item'),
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
            if (needsUrl) {
              final String url = _urlController.text.trim();
              if (url.isEmpty) {
                setState(() => _error = 'Paste the link.');
                return;
              }
              Navigator.of(
                context,
              ).pop(NoteLink(targetType: _type, targetLink: url));
            } else {
              if (_pickedKey == null) {
                setState(() => _error = 'Pick an item first.');
                return;
              }
              // Comics and folders carry a string id, kept in
              // targetLink; every other kind is a row id (§142).
              Navigator.of(context).pop(
                _type == 'comic' || _type == 'folder'
                    ? NoteLink(targetType: _type, targetLink: _pickedKey)
                    : NoteLink(
                        targetType: _type,
                        targetId: int.tryParse(_pickedKey!),
                      ),
              );
            }
          },
          child: Text(context.tr('Add link')),
        ),
      ],
    );
  }
}

class _LinkItemPickerDialog extends StatelessWidget {
  const _LinkItemPickerDialog({required this.title, required this.items});

  final String title;

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: double.maxFinite,
        child: items.isEmpty
            ? Padding(
                padding: EdgeInsets.all(16),
                child: Text(context.tr('Nothing here yet.')),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final (String, String) item = items[index];
                  return ListTile(
                    title: Text(item.$2),
                    onTap: () => Navigator.of(context).pop(item.$1),
                  );
                },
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

/// Attaches an image to a note/journal: a direct image URL, a
/// post link, or a local file picked from the device (stored in
/// the notes folder — see [StudioRepository.storeLocalNotesFile]).
/// Attached images show in a grid (see [NoteEditorPage]).
class _AddNoteImageDialog extends StatefulWidget {
  const _AddNoteImageDialog();

  @override
  State<_AddNoteImageDialog> createState() => _AddNoteImageDialogState();
}

class _AddNoteImageDialogState extends State<_AddNoteImageDialog> {
  final TextEditingController _urlController = TextEditingController();

  String _kind = 'url';

  String? _error;

  bool _picking = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Picks a local image file, stores it in the notes folder
  /// and returns it as a file-kind image — same bytes fallback
  /// as the manual add (Android content URIs can come back
  /// with no path, only bytes).
  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick an image for this note',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String stored;
      // The bytes are the reliable copy: a path from the picker
      // can point at a file that is already gone (Android
      // content URIs resolve through a cache the system may
      // clean).
      if (file.bytes != null) {
        stored = await repository.storeLocalNotesFileBytes(
          file.bytes!,
          file.name,
        );
      } else if (file.path != null) {
        stored = await repository.storeLocalNotesFile(
          File(file.path!),
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      Navigator.of(context).pop(NoteImage.file(stored));
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Could not pick a file: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Attach image')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'url', label: Text(context.tr('Image URL'))),
              ButtonSegment(
                value: 'post',
                label: Text(context.tr('Post link')),
              ),
              ButtonSegment(value: 'file', label: Text(context.tr('File'))),
            ],
            selected: {_kind},
            onSelectionChanged: (selection) =>
                setState(() => _kind = selection.single),
          ),
          const SizedBox(height: 16),
          if (_kind == 'file') ...[
            FilledButton.icon(
              onPressed: _picking ? null : _pickFile,
              icon: const Icon(Icons.upload_file),
              label: Text(_picking ? 'Storing…' : 'Pick a file'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ] else
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: _kind == 'post' ? 'Post link *' : 'Image URL *',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              keyboardType: TextInputType.url,
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        if (_kind != 'file')
          FilledButton(
            onPressed: () {
              final String value = _urlController.text.trim();
              if (value.isEmpty) {
                setState(
                  () => _error = _kind == 'post'
                      ? 'Paste the post link.'
                      : 'Paste the image URL.',
                );
                return;
              }
              Navigator.of(context).pop(NoteImage(kind: _kind, value: value));
            },
            child: Text(context.tr('Attach')),
          ),
      ],
    );
  }
}
