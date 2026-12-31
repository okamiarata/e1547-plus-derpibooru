import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Fanfics: the Feeds Fanfics tab, the import form with
/// preview, and the chapter reader. Fimfiction, DeviantArt
/// and SoFurry import by link with tags and chapter text when
/// the source serves them; DeviantArt/SoFurry reuse the saved
/// Gallery session. See `data/fanfic.dart`.

/// §495: the "+" Share/Export menu every fanfic surface
/// carries (preview, search result, saved writing, chapter
/// reader) — no ⋮ anywhere in Fanfics either.
class FanficShareMenuButton extends StatelessWidget {
  const FanficShareMenuButton({
    super.key,
    required this.onShareExport,
    this.color,
  });

  /// White on a post tile's translucent strip (§579).
  final Color? color;

  /// Called with `export: false` for Share, true for Export.
  final Future<void> Function(bool export) onShareExport;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: Icon(Icons.add, color: color),
      tooltip: context.tr('More options'),
      padding: const EdgeInsets.all(6),
      onSelected: (choice) => onShareExport(choice == 'export'),
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
      ],
    );
  }
}

/// §495: the complete exportable body of a remote fanfic
/// preview — synopsis/description, rating/status/words and
/// every chapter (its full block text when the source
/// served it, else its reading link, never a silent gap).
String fanficStoryExportBody(FanficStory fanfic) {
  final List<String> meta = [
    if (fanfic.author.isNotEmpty) 'by ${fanfic.author}',
    fanficSourceLabel(fanfic.source),
    if (fanfic.rating.isNotEmpty) fanfic.rating,
    if (fanfic.status.isNotEmpty) fanfic.status,
    if (fanfic.wordCount > 0) '${fanfic.wordCount} words',
  ];
  final List<String> parts = [
    if (meta.isNotEmpty) meta.join(' · '),
    if (fanfic.synopsis.trim().isNotEmpty) fanfic.synopsis.trim(),
    if (fanfic.description.trim().isNotEmpty &&
        fanfic.description.trim() != fanfic.synopsis.trim())
      fanfic.description.trim(),
  ];
  for (int i = 0; i < fanfic.chapters.length; i++) {
    final FanficChapterMeta chapter = fanfic.chapters[i];
    // §514: writings chapters numbered, with words/date and
    // their reading link even when the full text travels.
    parts.add('## ${i + 1}. ${chapter.title}');
    final List<String> chapterMeta = [
      if (chapter.words > 0) '${chapter.words} words',
      if (chapter.dateModified != null) chapter.dateModified!.toIso8601String(),
    ];
    if (chapterMeta.isNotEmpty) parts.add(chapterMeta.join(' · '));
    final String chapterBody = journalBlocksExportBody(chapter.blocks);
    final String? chapterUrl = shareableOriginalUrl(chapter.link);
    if (chapterBody.isNotEmpty) parts.add(chapterBody);
    if (chapterUrl != null) {
      parts.add('[Read this chapter]($chapterUrl)');
    }
  }
  return parts.join('\n\n');
}

/// §495: cover + every chapter-block image of a fanfic.
List<String> fanficStoryExportImages(
  FanficStory fanfic,
) => journalBlocksExportImages(
  [for (final FanficChapterMeta chapter in fanfic.chapters) ...chapter.blocks],
  extra: [fanfic.coverUrl],
);

/// §495: Share/Export a remote fanfic (preview, before or
/// without importing) as a complete document.
Future<void> shareOrExportFanficStory(
  BuildContext context,
  FanficStory fanfic, {
  required bool export,
}) => Share.chooseDocument(
  context,
  export: export,
  title: fanfic.title,
  subtitle: fanfic.author.isEmpty
      ? fanficSourceLabel(fanfic.source)
      : 'by ${fanfic.author}',
  url: shareableOriginalUrl(fanfic.sourceUrl),
  body: fanficStoryExportBody(fanfic),
  tags: fanfic.tags,
  imageUrls: fanficStoryExportImages(fanfic),
);

/// §495: Share/Export one fanfic search result with what
/// the result itself carries (synopsis, tags, cover,
/// original link); chapter text joins once the preview is
/// fetched — the preview card shares the complete story.
Future<void> shareOrExportFanficSearchResult(
  BuildContext context,
  FanficSearchResult result, {
  required bool export,
}) => Share.chooseDocument(
  context,
  export: export,
  title: result.title,
  subtitle: result.author.isEmpty
      ? fanficSourceLabel(result.source)
      : 'by ${result.author}',
  url: shareableOriginalUrl(result.url),
  body: [
    [
      fanficSourceLabel(result.source),
      if (result.rating.isNotEmpty) result.rating,
      if (result.wordCount > 0) '${result.wordCount} words',
    ].join(' · '),
    if (result.synopsis.trim().isNotEmpty) result.synopsis.trim(),
  ].join('\n\n'),
  tags: result.tags,
  imageUrls: [if (result.coverUrl != null) result.coverUrl!],
);

/// §495: Share/Export one saved-writing candidate
/// (Favourites/Bookmarks) with what the candidate carries.
Future<void> shareOrExportWritingCandidate(
  BuildContext context,
  WritingGalleryCandidate candidate, {
  required bool export,
}) => Share.chooseDocument(
  context,
  export: export,
  title: candidate.title,
  subtitle: candidate.author.isEmpty
      ? candidate.sourceLabel
      : 'by ${candidate.author}',
  url: shareableOriginalUrl(candidate.url),
  body: [
    candidate.sourceLabel,
    if (candidate.author.isNotEmpty) 'by ${candidate.author}',
  ].join('\n\n'),
  imageUrls: [
    if (candidate.coverUrl != null && candidate.coverUrl!.isNotEmpty)
      candidate.coverUrl!,
  ],
);

/// §495: cover values that are images (url/file kinds); a
/// post-kind cover is a post link, not an image file.
List<String> _coverExportImages(NoteImage? cover) => [
  if (cover != null && !cover.isPost && cover.value.trim().isNotEmpty)
    cover.value.trim(),
];

/// §495: the complete exportable body of an imported
/// fanfic/story — synopsis, rating/status and every
/// chapter's full blocks (or its source link when the
/// chapter imported as metadata only).
String characterStoryExportBody(
  CharacterStory story,
  List<CharacterChapter> chapters,
) {
  final List<CharacterChapter> ordered = [...chapters]
    ..sort((a, b) => a.position.compareTo(b.position));
  final List<String> parts = [
    if (story.author != null && story.author!.trim().isNotEmpty)
      'by ${story.author!.trim()}'
          '${story.authorUrl == null || story.authorUrl!.isEmpty ? '' : ' (${Share.sanitizeUrl(story.authorUrl!)})'}',
    if (story.synopsis.trim().isNotEmpty) story.synopsis.trim(),
    [
      'Kind: ${story.kind.name}',
      'Category: ${story.category.name}',
      if (story.source != null && story.source!.isNotEmpty)
        'Source: ${story.source}',
      if (story.rating != null && story.rating!.isNotEmpty)
        'Rating: ${story.rating}',
      'Status: ${story.finished ? 'Finished' : 'Unfinished'}',
      if (story.wordCount != null && story.wordCount! > 0)
        '${story.wordCount} words',
      '${ordered.length} ${ordered.length == 1 ? 'chapter' : 'chapters'}',
      if (story.tags.isNotEmpty) 'Tags: ${story.tags.join(', ')}',
      if (story.createdAt.millisecondsSinceEpoch != 0)
        'Created: ${story.createdAt.toIso8601String()}',
      if (story.updatedAt.millisecondsSinceEpoch != 0)
        'Updated: ${story.updatedAt.toIso8601String()}',
    ].join('\n'),
  ];
  for (int i = 0; i < ordered.length; i++) {
    final CharacterChapter chapter = ordered[i];
    // §514: every chapter numbered, its cover right under
    // the heading, full blocks/body and its source link.
    parts.add('## ${i + 1}. ${chapter.title}');
    for (final String cover in _coverExportImages(chapter.cover)) {
      parts.add('![${chapter.title}]($cover)');
    }
    final String chapterBody = journalBlocksExportBody(chapter.displayBlocks);
    if (chapterBody.isNotEmpty) {
      parts.add(chapterBody);
    } else if (chapter.body.trim().isNotEmpty) {
      parts.add(chapter.body.trim());
    }
    final String? chapterUrl = shareableOriginalUrl(chapter.sourceUrl);
    if (chapterUrl != null) {
      parts.add('[Read this chapter]($chapterUrl)');
    }
  }
  return parts.join('\n\n');
}

/// §495: story cover + chapter covers + every chapter
/// block image, deduplicated.
List<String> characterStoryExportImages(
  CharacterStory story,
  List<CharacterChapter> chapters,
) => journalBlocksExportImages(
  [for (final CharacterChapter chapter in chapters) ...chapter.displayBlocks],
  extra: [
    ..._coverExportImages(story.cover),
    for (final CharacterChapter chapter in chapters)
      ..._coverExportImages(chapter.cover),
  ],
);

/// The import form shared by the Feeds Fanfics tab and the
/// Stories import dialog: paste a Fimfiction, DeviantArt or
/// SoFurry link, fetch a preview, then import
/// (preview-then-apply, like the profile sync). [onImported]
/// receives the local story id.
class FanficImportForm extends StatefulWidget {
  const FanficImportForm({
    super.key,
    this.client,
    this.initialInput = '',
    required this.onImported,
  });

  /// Test seam: a client answering with fixtures.
  final FanficClient? client;

  final String initialInput;

  final void Function(int storyId, FanficImportResult result) onImported;

  @override
  State<FanficImportForm> createState() => _FanficImportFormState();
}

class _FanficImportFormState extends State<FanficImportForm> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final Future<FanficClient> _clientFuture = fanficClientForContext(
    context,
    override: widget.client,
  );

  late final TextEditingController _controller = TextEditingController(
    text: widget.initialInput,
  );

  FanficStory? _preview;
  bool _nsfwImport = false;

  bool _busy = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    if (isFanficImportInput(widget.initialInput)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fetch());
      });
    }
  }

  @override
  void didUpdateWidget(FanficImportForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The Feeds search field doubles as the import input: a
    // pasted link/ID there lands here ready to fetch.
    if (widget.initialInput != oldWidget.initialInput &&
        widget.initialInput.isNotEmpty &&
        isFanficImportInput(widget.initialInput)) {
      _controller.text = widget.initialInput;
      unawaited(_fetch());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
    });
    try {
      final FanficClient client = await _clientFuture;
      final FanficStory fanfic = await client.fetchStory(_controller.text);
      if (!mounted) return;
      setState(() {
        _preview = fanfic;
        _nsfwImport =
            fanfic.nsfw ||
            nsfwSuggested(tags: fanfic.tags, rating: fanfic.rating);
        _busy = false;
      });
    } on FanficException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _busy = false;
      });
    }
  }

  Future<void> _import() async {
    final FanficStory? fanfic = _preview;
    if (fanfic == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final FanficImportResult result = await importFanfic(
        _repository,
        fanfic.copyWith(nsfw: _nsfwImport),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onImported(result.storyId, result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not import the fanfic: $error';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final FanficStory? preview = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _controller,
          decoration: const InputDecoration(
            labelText:
                'Fanfic story URL (Fimfiction, DeviantArt, SoFurry, FurAffinity, WildDream, Wattpad, FanFiction.net, Archive of Our Own, MLP Fictions, FSE, Linpx, Pixiv, Inkbunny)',
            hintText: 'https://sofurry.com/s/…',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.link),
          ),
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _busy ? null : _fetch(),
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _fetch,
          icon: const Icon(Icons.search),
          label: Text(context.tr('Fetch preview')),
        ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const Center(child: HexagonalLoadingIndicator()),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!),
            ),
          ),
        ],
        if (preview != null) ...[
          const SizedBox(height: 16),
          FanficPreviewCard(fanfic: preview),
          NsfwImportCheckbox(
            value: _nsfwImport,
            onChanged: (value) => setState(() => _nsfwImport = value),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _import,
            icon: const Icon(Icons.download),
            label: Text(
              'Import ${preview.chapters.length} '
              '${preview.chapters.length == 1 ? 'chapter' : 'chapters'}',
            ),
          ),
        ],
      ],
    );
  }
}

/// One remote fanfic as a Card: cover, title, author, rating /
/// status / words / chapters chips and the synopsis — the
/// preview shown before importing.
class FanficPreviewCard extends StatelessWidget {
  const FanficPreviewCard({super.key, required this.fanfic});

  final FanficStory fanfic;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fanfic.coverUrl != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: CoverImage(
                image: NoteImage.url(fanfic.coverUrl!),
                interactive: false,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        fanfic.title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    // §495: Share/Export the complete
                    // preview story from the "+".
                    FanficShareMenuButton(
                      onShareExport: (export) => shareOrExportFanficStory(
                        context,
                        fanfic,
                        export: export,
                      ),
                    ),
                  ],
                ),
                if (fanfic.author.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('by ${fanfic.author}'),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(label: Text(fanficSourceLabel(fanfic.source))),
                    if (fanfic.nsfw) const Chip(label: Text('NSFW')),
                    if (fanfic.rating.isNotEmpty)
                      Chip(label: Text(fanfic.rating)),
                    if (fanfic.status.isNotEmpty)
                      Chip(label: Text(fanfic.status)),
                    Chip(
                      label: Text(
                        '${fanfic.chapters.length} '
                        '${fanfic.chapters.length == 1 ? 'chapter' : 'chapters'}',
                      ),
                    ),
                    if (fanfic.wordCount > 0)
                      Chip(label: Text('${fanfic.wordCount} words')),
                  ],
                ),
                if (fanfic.synopsis.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    fanfic.synopsis,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (fanfic.tags.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final String tag in fanfic.tags.take(12))
                        Chip(label: Text(tag)),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  fanfic.contentNote ??
                      (fanfic.hasChapterText
                          ? 'Chapter text and tags import into '
                                'Stories, readable in the app.'
                          : 'Chapters import as metadata with a '
                                'link to read them on '
                                '${fanficSourceLabel(fanfic.source)}.'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Browser-download-style confirmation for a writing just
/// imported into Fanfics: a floating snackbar whose **Ver**
/// action opens the exact imported story ([storyId]).
void showFanficImportedSnackBar({
  required ScaffoldMessengerState messenger,
  required NavigatorState navigator,
  required int storyId,
}) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      content: const Row(
        children: [
          Icon(Icons.download_done),
          SizedBox(width: 12),
          Expanded(child: Text('Writing importado a Fanfics')),
        ],
      ),
      action: SnackBarAction(
        label: 'Ver',
        onPressed: () {
          navigator.push(
            MaterialPageRoute<void>(
              builder: (context) => StoryDetailPage(storyId: storyId),
            ),
          );
        },
      ),
    ),
  );
}

/// The import dialog (Stories page): import by link or
/// search by title, returning the imported story id.
Future<int?> showFanficImportDialog(
  BuildContext context, {
  FanficClient? client,
  String initialInput = '',
  bool initialSearch = false,
  bool initialSaved = false,
}) {
  return showDialog<int>(
    context: context,
    builder: (context) => _FanficImportDialog(
      client: client,
      initialInput: initialInput,
      initialSearch: initialSearch,
      initialSaved: initialSaved,
    ),
  );
}

enum _FanficImportMode { link, search, saved }

class _FanficImportDialog extends StatefulWidget {
  const _FanficImportDialog({
    this.client,
    this.initialInput = '',
    this.initialSearch = false,
    this.initialSaved = false,
  });

  final FanficClient? client;
  final String initialInput;
  final bool initialSearch;
  final bool initialSaved;

  @override
  State<_FanficImportDialog> createState() => _FanficImportDialogState();
}

class _FanficImportDialogState extends State<_FanficImportDialog> {
  late _FanficImportMode _mode = widget.initialSaved
      ? _FanficImportMode.saved
      : widget.initialSearch
      ? _FanficImportMode.search
      : _FanficImportMode.link;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Import fanfic')),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_FanficImportMode>(
                segments: [
                  ButtonSegment(
                    value: _FanficImportMode.link,
                    icon: Icon(Icons.link),
                    label: Text(context.tr('Link')),
                  ),
                  ButtonSegment(
                    value: _FanficImportMode.search,
                    icon: Icon(Icons.search),
                    label: Text(context.tr('Search')),
                  ),
                  ButtonSegment(
                    value: _FanficImportMode.saved,
                    icon: Icon(Icons.favorite),
                    label: Text(context.tr('Saved')),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (value) =>
                    setState(() => _mode = value.single),
              ),
              const SizedBox(height: 16),
              switch (_mode) {
                _FanficImportMode.search => FanficSearchPanel(
                  client: widget.client,
                  onImported: (storyId, result) =>
                      Navigator.of(context).pop(storyId),
                ),
                _FanficImportMode.saved => FanficSavedWritingPanel(
                  client: widget.client,
                  onImported: (storyId, result) =>
                      Navigator.of(context).pop(storyId),
                ),
                _FanficImportMode.link => FanficImportForm(
                  client: widget.client,
                  initialInput: widget.initialInput,
                  onImported: (storyId, result) =>
                      Navigator.of(context).pop(storyId),
                ),
              },
            ],
          ),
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

/// §357: import writing from Favourites or Bookmarks.
/// Favourites are the synced likes of the Gallery sources
/// whose writing Stories imports exactly (DeviantArt,
/// SoFurry, FurAffinity, Pixiv novels, WildDream articles),
/// read with each saved session; Bookmarks are the local
/// FluffyHoofs post bookmarks (§323) on those sources.
/// Segmented Favourites/Bookmarks, one Cards list at a
/// time (Stories style); tapping a Card opens the exact
/// preview/import flow for that writing. NSFW hides while
/// the switch is off and prohibited content never paints.
enum FanficSavedTab { favourites, bookmarks }

class FanficSavedWritingPanel extends StatefulWidget {
  const FanficSavedWritingPanel({
    super.key,
    this.client,
    this.initialTab = FanficSavedTab.favourites,
    this.showTabs = true,
    required this.onImported,
  });

  /// §385: Fiction page owns the Favourites/Bookmarks
  /// segmented (identical copy of Feeds); the panel is
  /// keyed by tab and hides its own segmented.
  final FanficSavedTab initialTab;
  final bool showTabs;

  final FanficClient? client;
  final void Function(int storyId, FanficImportResult result) onImported;

  @override
  State<FanficSavedWritingPanel> createState() =>
      _FanficSavedWritingPanelState();
}

class _FanficSavedWritingPanelState extends State<FanficSavedWritingPanel> {
  late FanficSavedTab _tab = widget.initialTab;
  List<WritingGalleryCandidate> _candidates = const [];
  Map<String, String> _errors = const {};
  bool _loading = false;
  bool _loaded = false;
  int _page = 0;
  bool _hasMore = false;
  NewSubmissionsSource? _source;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    nsfwHiddenSwitch.addListener(_reloadForNsfw);
  }

  @override
  void dispose() {
    nsfwHiddenSwitch.removeListener(_reloadForNsfw);
    _source?.dispose();
    super.dispose();
  }

  void _reloadForNsfw() {
    if (mounted && _loaded) _load();
  }

  Client? get _activeClient {
    try {
      return context.read<Client>();
    } on Object {
      return null;
    }
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      if (!more) {
        _candidates = const [];
        _errors = const {};
        _page = 0;
        _hasMore = false;
      }
    });
    try {
      if (_tab == FanficSavedTab.bookmarks) {
        await LocalPostBookmarks.instance.load();
        if (!mounted) return;
        setState(() {
          _candidates = writingCandidatesFromBookmarks(
            LocalPostBookmarks.instance.all,
            nsfwHidden: nsfwHiddenSwitch.value,
          );
          _loaded = true;
        });
        return;
      }
      final AppStorage storage = context.read<AppStorage>();
      _source ??= NewSubmissionsSource(
        storage: storage,
        subscriptions: TagSubscriptionRepository(database: storage.sqlite),
        identities: IdentityRepository(storage.sqlite),
        activeClient: _activeClient,
      );
      final int page = more ? _page + 1 : 1;
      final NewSubmissionsLoad load = await _source!.fetchFavouritesPage(
        page,
        includeIdentity: (identity) =>
            isWritingGalleryImportHost(identity.host),
        querySuffix: 'type:reading',
        onPartial: more
            ? null
            : (partial) {
                if (!mounted) return;
                setState(() {
                  _candidates = writingCandidatesFromFavourites(
                    partial.posts.map(
                      (item) => (host: item.identity.host, post: item.post),
                    ),
                    nsfwHidden: nsfwHiddenSwitch.value,
                  );
                  _errors = partial.errors;
                });
              },
      );
      if (!mounted) return;
      final List<WritingGalleryCandidate> fetched =
          writingCandidatesFromFavourites(
            load.posts.map(
              (item) => (host: item.identity.host, post: item.post),
            ),
            nsfwHidden: nsfwHiddenSwitch.value,
          );
      setState(() {
        _page = page;
        _hasMore = load.posts.isNotEmpty;
        _errors = load.errors;
        _loaded = true;
        if (more) {
          final Set<String> seen = _candidates.map((c) => c.key).toSet();
          _candidates = [
            ..._candidates,
            ...fetched.where((c) => seen.add(c.key)),
          ];
        } else {
          _candidates = fetched;
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _errors = {'Saved writing': error.toString()};
        _loaded = true;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _import(WritingGalleryCandidate candidate) async {
    if (candidate.nsfw && !await passNsfwGate(context)) return;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Import writing')),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: FanficImportForm(
              client: widget.client,
              initialInput: candidate.url,
              onImported: (storyId, result) {
                Navigator.of(dialogContext).pop();
                widget.onImported(storyId, result);
              },
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.tr('Cancel')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool favourites = _tab == FanficSavedTab.favourites;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showTabs)
          SegmentedButton<FanficSavedTab>(
            segments: [
              ButtonSegment(
                value: FanficSavedTab.favourites,
                icon: Icon(Icons.favorite),
                label: Text(context.tr('Favourites')),
              ),
              ButtonSegment(
                value: FanficSavedTab.bookmarks,
                icon: Icon(Icons.bookmark),
                label: Text(context.tr('Bookmarks')),
              ),
            ],
            selected: {_tab},
            onSelectionChanged: (value) {
              setState(() => _tab = value.single);
              _load();
            },
          ),
        const SizedBox(height: 8),
        Text(
          favourites
              ? 'Writing you liked on DeviantArt, SoFurry, '
                    'FurAffinity, Pixiv (novels) or WildDream, '
                    'read with your saved session on each source.'
              : 'Writing posts you bookmarked locally in '
                    'FluffyHoofs on those sources. Bookmarks '
                    'stay local; Favourites sync with the source.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        if (_loading && _candidates.isEmpty)
          const Center(child: HexagonalLoadingIndicator())
        else ...[
          for (final MapEntry<String, String> error in _errors.entries) ...[
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(
                leading: const Icon(Icons.warning_amber),
                title: Text(error.key),
                subtitle: Text(error.value),
              ),
            ),
            const SizedBox(height: 8),
          ],
          if (_loaded && _candidates.isEmpty)
            Card(
              child: ListTile(
                leading: Icon(
                  favourites ? Icons.favorite_border : Icons.bookmark_border,
                ),
                title: Text(
                  favourites
                      ? 'No writing in Favourites'
                      : 'No writing in Bookmarks',
                ),
                subtitle: Text(
                  favourites
                      ? 'Like a story, novel or article on '
                            'DeviantArt, SoFurry, FurAffinity, '
                            'Pixiv or WildDream with your session '
                            'connected, then come back.'
                      : 'Bookmark a writing post in Gallery '
                            'and it will be offered here.',
                ),
              ),
            ),
          // §579 Writings: post tiles in a grid (cover
          // fills, translucent strip, bubble icon, source
          // in the subtitle), never list rows — same in
          // Gallery Favourites Writing and Saved import.
          if (_candidates.isNotEmpty)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1 / 1.2,
              ),
              itemCount: _candidates.length,
              itemBuilder: (context, index) {
                final WritingGalleryCandidate candidate = _candidates[index];
                return ElementTile(
                  cover:
                      candidate.coverUrl == null || candidate.coverUrl!.isEmpty
                      ? ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: const Center(
                            child: Icon(Icons.menu_book, size: 40),
                          ),
                        )
                      : CoverImage(
                          image: NoteImage.url(candidate.coverUrl!),
                          interactive: false,
                        ),
                  title: candidate.title,
                  subtitle: [
                    candidate.sourceLabel,
                    if (candidate.author.isNotEmpty) 'by ${candidate.author}',
                    if (candidate.nsfw) 'NSFW',
                  ].join(' • '),
                  sectionIcon: Icons.menu_book,
                  menuWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FanficShareMenuButton(
                        color: Colors.white,
                        onShareExport: (export) =>
                            shareOrExportWritingCandidate(
                              context,
                              candidate,
                              export: export,
                            ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.download, color: Colors.white),
                        tooltip: context.tr('Import'),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(6),
                        constraints: const BoxConstraints.tightFor(
                          width: 36,
                          height: 36,
                        ),
                        onPressed: () => _import(candidate),
                      ),
                    ],
                  ),
                  onTap: () => _import(candidate),
                );
              },
            ),
          if (favourites && _hasMore)
            AutoLoadMoreFooter(
              onLoadMore: () => _load(more: true),
              loading: _loading,
              error: _errors.isEmpty ? null : _errors.values.first,
            ),
        ],
      ],
    );
  }
}

/// The Feeds Fanfics tab: import by URL/ID on top, the
/// already-imported fanfics below as Cards (tap opens the
/// story; the update button fetches new chapters).
class FanficsTab extends StatefulWidget {
  const FanficsTab({super.key, required this.query, this.client});

  /// The shared Feeds search query: a pasted fanfic link/ID
  /// is taken as the import input.
  final String query;

  final FanficClient? client;

  @override
  State<FanficsTab> createState() => _FanficsTabState();
}

class _FanficsTabState extends State<FanficsTab> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<CharacterStory>> _importedFuture = _loadImported();

  _FanficImportMode _mode = _FanficImportMode.link;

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

  Future<List<CharacterStory>> _loadImported() async {
    final List<CharacterStory> stories = await _repository.allStories();
    return stories.where((story) => story.isImportedFanfic).toList();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _importedFuture = _loadImported();
    });
  }

  void _openStory(int storyId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => StoryDetailPage(storyId: storyId),
      ),
    );
  }

  void _onImported(int storyId, FanficImportResult result) {
    showFanficDownloadSnackBar(
      context,
      storyId: storyId,
      message: result.alreadyImported
          ? 'Fanfic updated: ${result.addedChapters} new '
                '${result.addedChapters == 1 ? 'chapter' : 'chapters'}.'
          : 'Fanfic imported with ${result.addedChapters} '
                '${result.addedChapters == 1 ? 'chapter' : 'chapters'}.',
    );
    _openStory(storyId);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      children: [
        Text(
          context.tr(
            'Search fanfics by title, author or tag, or paste a Fimfiction, DeviantArt, SoFurry, FurAffinity, WildDream, Wattpad, FanFiction.net, Archive of Our Own, MLP Fictions, Furry Search Engine, Linpx, Pixiv novel or Inkbunny writing link. Chapter text and tags import when the source serves them; DeviantArt and SoFurry reuse your saved Gallery session.',
          ),
        ),
        SizedBox(height: 16),
        SegmentedButton<_FanficImportMode>(
          segments: [
            ButtonSegment(
              value: _FanficImportMode.link,
              icon: Icon(Icons.link),
              label: Text(context.tr('Link')),
            ),
            ButtonSegment(
              value: _FanficImportMode.search,
              icon: Icon(Icons.search),
              label: Text(context.tr('Search')),
            ),
            ButtonSegment(
              value: _FanficImportMode.saved,
              icon: Icon(Icons.favorite),
              label: Text(context.tr('Saved')),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (value) => setState(() => _mode = value.single),
        ),
        const SizedBox(height: 16),
        if (_mode == _FanficImportMode.saved)
          FanficSavedWritingPanel(
            client: widget.client,
            onImported: _onImported,
          )
        else if (_mode == _FanficImportMode.search &&
            !isFanficImportInput(widget.query))
          FanficSearchPanel(
            client: widget.client,
            initialQuery: widget.query,
            onImported: _onImported,
          )
        else
          FanficImportForm(
            client: widget.client,
            initialInput: widget.query,
            onImported: _onImported,
          ),
        const SizedBox(height: 24),
        Text(
          context.tr('Imported fanfics'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<CharacterStory>>(
          future: _importedFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            final List<CharacterStory> imported = snapshot.data ?? const [];
            if (imported.isEmpty) {
              return Card(
                child: ListTile(
                  title: Text(context.tr('No imported fanfics yet')),
                  subtitle: Text(
                    context.tr(
                      'Paste a fanfic link above to import the first one.',
                    ),
                  ),
                ),
              );
            }
            // §579 Writings: imported fanfics as post tiles
            // in a grid, never a list.
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1 / 1.2,
              ),
              itemCount: imported.length,
              itemBuilder: (context, index) =>
                  StoryCard(story: imported[index], tile: true),
            );
          },
        ),
      ],
    );
  }
}

/// Updates an imported fanfic from its source (new chapters
/// only) and reports the outcome in a SnackBar. Shared by the
/// story detail's update button.
Future<void> updateFanficWithFeedback(
  BuildContext context,
  CharacterRepository repository,
  CharacterStory story, {
  FanficClient? client,
}) async {
  try {
    final FanficClient resolved = await fanficClientForContext(
      context,
      override: client,
    );
    final FanficImportResult result = await updateImportedFanfic(
      repository,
      story,
      client: resolved,
    );
    if (!context.mounted) return;
    showFanficDownloadSnackBar(
      context,
      storyId: result.storyId,
      message: result.addedChapters == 0 && result.refreshedChapters == 0
          ? 'Fanfic is up to date — no new chapters.'
          : 'Fanfic updated: ${result.addedChapters} new '
                '${result.addedChapters == 1 ? 'chapter' : 'chapters'}'
                '${result.refreshedChapters == 0 ? '' : ', ${result.refreshedChapters} refreshed with text'}.',
    );
  } on FanficException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.message)));
  }
}

/// MLP Fictions Download EPUB (Okami, 2026-12-07): in the
/// chapter selector, download the EPUB the site offers and
/// import its content as chapters, refreshing the metadata
/// placeholders without overwriting edited chapters.
Future<void> downloadMlpFictionsEpubWithFeedback(
  BuildContext context,
  CharacterRepository repository,
  CharacterStory story,
) async {
  try {
    final String sourceUrl = story.sourceUrl ?? '';
    final List<String> segments = Uri.parse(sourceUrl).pathSegments;
    if (segments.length < 3) {
      throw const FanficException(
        'This MLP Fictions import has no story URL to '
        'download the EPUB from.',
      );
    }
    final String slug = segments[2].replaceAll('.html', '');
    final String epubUrl = 'https://mlpfictions.com/story/epub/$slug.epub';
    final Response<List<int>> response = await Dio().get<List<int>>(
      epubUrl,
      options: Options(responseType: ResponseType.bytes),
    );
    final Uint8List bytes = Uint8List.fromList(response.data ?? const []);
    if (bytes.length < 2 || bytes[0] != 0x50 || bytes[1] != 0x4b) {
      throw const FanficException(
        'MLP Fictions did not serve an EPUB for this story.',
      );
    }
    final EpubBook book = parseEpub(bytes, fallbackTitle: story.title);
    final FanficClient client = await fanficClientForContext(context);
    final FanficStory metadata = await client.fetchStory(sourceUrl);
    final List<FanficChapterMeta> merged = [
      for (int i = 0; i < metadata.chapters.length; i++)
        metadata.chapters[i].copyWith(
          blocks: i < book.chapters.length
              ? book.chapters[i].blocks
              : metadata.chapters[i].blocks,
          words: i < book.chapters.length
              ? book.chapters[i].words
              : metadata.chapters[i].words,
        ),
      if (book.chapters.length > metadata.chapters.length)
        ...book.chapters.skip(metadata.chapters.length),
    ];
    final FanficImportResult result = await importFanfic(
      repository,
      metadata.copyWith(chapters: merged, wordCount: book.wordCount),
    );
    if (!context.mounted) return;
    showFanficDownloadSnackBar(
      context,
      storyId: result.storyId,
      message:
          'EPUB imported: ${result.refreshedChapters} '
          'chapters refreshed with text, '
          '${result.addedChapters} added.',
    );
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.toString())));
  }
}

/// The chapter reader: one chapter's blocks rendered read-only
/// (the shared [BlockListView]), with previous/next chapter
/// navigation, the source link for imported chapters, and the
/// editor one tap away. Tapping a chapter in the story detail
/// opens this reader — editing is the explicit action.
class ChapterReaderPage extends StatefulWidget {
  const ChapterReaderPage({
    super.key,
    required this.storyId,
    required this.chapterId,
  });

  final int storyId;

  final int chapterId;

  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late int _chapterId = widget.chapterId;

  late Future<List<CharacterChapter>> _chaptersFuture = _repository
      .chaptersForStory(widget.storyId);

  /// §495: the story behind the chapter, for Share/Export
  /// metadata (author, tags, cover, original link).
  late Future<CharacterStory?> _storyFuture = _repository.getStory(
    widget.storyId,
  );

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
    setState(() {
      _chaptersFuture = _repository.chaptersForStory(widget.storyId);
      _storyFuture = _repository.getStory(widget.storyId);
    });
  }

  /// §495: Share/Export this chapter, or the whole story
  /// with every chapter, as a complete document.
  Future<void> _shareOrExport(
    CharacterChapter chapter,
    List<CharacterChapter> chapters, {
    required bool export,
    required bool wholeStory,
  }) async {
    final CharacterStory? story = await _storyFuture;
    if (!mounted) return;
    if (wholeStory && story != null) {
      await Share.chooseDocument(
        context,
        export: export,
        title: story.title,
        subtitle: story.author,
        url: shareableOriginalUrl(story.sourceUrl),
        body: characterStoryExportBody(story, chapters),
        tags: story.tags,
        imageUrls: characterStoryExportImages(story, chapters),
      );
      return;
    }
    final String chapterBody = journalBlocksExportBody(chapter.displayBlocks);
    await Share.chooseDocument(
      context,
      export: export,
      title: chapter.title,
      subtitle: story == null
          ? null
          : [
              story.title,
              if (story.author != null && story.author!.trim().isNotEmpty)
                'by ${story.author!.trim()}',
            ].join(' · '),
      url:
          shareableOriginalUrl(chapter.sourceUrl) ??
          shareableOriginalUrl(story?.sourceUrl),
      body: chapterBody.isEmpty ? null : chapterBody,
      tags: story?.tags ?? const [],
      imageUrls: journalBlocksExportImages(
        chapter.displayBlocks,
        extra: [
          ..._coverExportImages(chapter.cover),
          ..._coverExportImages(story?.cover),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<CharacterChapter>>(
      future: _chaptersFuture,
      builder: (context, snapshot) {
        final List<CharacterChapter> chapters = snapshot.data ?? const [];
        final int index = chapters.indexWhere(
          (chapter) => chapter.id == _chapterId,
        );
        final CharacterChapter? chapter = index < 0 ? null : chapters[index];
        final String? chapterSourceUrl = chapter?.sourceUrl;
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(chapter?.title ?? 'Chapter'),
              actions: [
                if (chapterSourceUrl != null)
                  IconButton(
                    icon: const Icon(Icons.open_in_browser),
                    tooltip:
                        'Read on ${fanficSourceLabel(_sourceForUrl(chapterSourceUrl))}',
                    onPressed: () => launch(chapterSourceUrl),
                  ),
                if (chapter != null)
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: context.tr('Edit chapter'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => ChapterEditorPage(
                          storyId: widget.storyId,
                          chapter: chapter,
                        ),
                      ),
                    ),
                  ),
                if (chapter != null)
                  // §495: Share/Export in the "+" — this
                  // chapter, or the whole story complete.
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.add),
                    tooltip: context.tr('More options'),
                    onSelected: (choice) => _shareOrExport(
                      chapter,
                      chapters,
                      export: choice.startsWith('export'),
                      wholeStory: choice.endsWith('-story'),
                    ),
                    itemBuilder: (context) => [
                      Share.popupMenuItem(context: context),
                      Share.exportPopupMenuItem(context: context),
                      PopupMenuItem<String>(
                        value: 'share-story',
                        child: Row(
                          children: [
                            const Icon(Icons.share_outlined),
                            const SizedBox(width: 16),
                            Flexible(
                              child: Text(context.tr('Share whole story')),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'export-story',
                        child: Row(
                          children: [
                            const Icon(Icons.file_download_outlined),
                            const SizedBox(width: 16),
                            Flexible(
                              child: Text(context.tr('Export whole story')),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.waiting => const Center(
              child: HexagonalLoadingIndicator(),
            ),
            _ when chapter == null => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Chapter not found')),
            ),
            _ => LimitedWidthLayout.builder(
              builder: (context) => Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      children: [
                        Text(
                          'Chapter ${index + 1} of ${chapters.length}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          chapter.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 16),
                        if (chapter.displayBlocks.isEmpty)
                          Text(context.tr('This chapter has no text yet.'))
                        else
                          BlockListView(
                            blocks: chapter.displayBlocks,
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: LimitedWidthLayout.of(
                      context,
                    ).padding.add(defaultActionListPadding),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: index <= 0
                                ? null
                                : () => setState(
                                    () => _chapterId = chapters[index - 1].id!,
                                  ),
                            icon: const Icon(Icons.arrow_back),
                            label: Text(context.tr('Previous')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: index >= chapters.length - 1
                                ? null
                                : () => setState(
                                    () => _chapterId = chapters[index + 1].id!,
                                  ),
                            icon: const Icon(Icons.arrow_forward),
                            label: Text(context.tr('Next')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          },
        );
      },
    );
  }
}

String _sourceForUrl(String url) {
  final String host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  if (host.contains('deviantart')) return deviantArtSource;
  if (host.contains('mlpfictions')) return mlpFictionsSource;
  if (host.contains('anthro.fr')) return furrySearchEngineSource;
  if (host.contains('sofurry')) return soFurrySource;
  if (host.contains('furaffinity')) return furAffinitySource;
  if (host.contains('wattpad')) return wattpadSource;
  if (host.contains('fanfiction.net')) return fanFictionNetSource;
  if (host.contains('archiveofourown')) return ao3Source;
  if (host.contains('wilddream') || host.contains('zjuapa')) {
    return wildDreamSource;
  }
  if (host.contains('fimfiction')) return fimfictionSource;
  return host;
}

/// Fanfic search panel: title/text search across Fimfiction
/// (guest), DeviantArt (guest RSS; saved session for text)
/// and SoFurry Writing (saved Gallery session). Results are
/// Cards; tapping one fetches the full preview, then imports
/// through the same pipeline as link import. Per-source
/// errors never hide the other sources.
class FanficSearchPanel extends StatefulWidget {
  const FanficSearchPanel({
    super.key,
    this.client,
    this.initialQuery = '',
    required this.onImported,
  });

  final FanficClient? client;
  final String initialQuery;
  final void Function(int storyId, FanficImportResult result) onImported;

  @override
  State<FanficSearchPanel> createState() => _FanficSearchPanelState();
}

class _FanficSearchPanelState extends State<FanficSearchPanel> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final Future<FanficClient> _clientFuture = fanficClientForContext(
    context,
    override: widget.client,
  );

  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery,
  );

  String? _sourceFilter;

  bool _busy = false;

  /// Search generation (§106): closing the dialog or
  /// starting a new search invalidates the in-flight
  /// one, whose late answer must not repaint or strand
  /// the spinner.
  int _searchGeneration = 0;

  FanficSearchPage? _page;
  int _searchPage = 1;
  String _searchQuery = '';
  String? _searchSourceFilter;

  FanficStory? _preview;
  bool _nsfwImport = false;
  String? _selectedResultKey;

  String? _error;

  ScrollController? _scrollController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ScrollController? controller = PrimaryScrollController.maybeOf(
      context,
    );
    if (!identical(controller, _scrollController)) {
      _scrollController?.removeListener(_maybeLoadMoreOnScroll);
      _scrollController = controller;
      controller?.addListener(_maybeLoadMoreOnScroll);
    }
  }

  void _maybeLoadMoreOnScroll() {
    final ScrollController? controller = _scrollController;
    if (_busy || _page?.hasMore != true || controller == null) return;
    // Pagination by scrolling down: near the end of the
    // outer ListView/dialog scroll, load the next page
    // (SoFurry changes &page=, likewise the other sources).
    // Load more stays as a fallback button.
    final bool nearEnd = controller.positions.any(
      (position) =>
          position.axis == Axis.vertical && position.extentAfter < 400,
    );
    if (nearEnd) unawaited(_loadMore());
  }

  @override
  void initState() {
    super.initState();
    JsonSourceSpecs.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    if (widget.initialQuery.trim().isNotEmpty &&
        !isFanficImportInput(widget.initialQuery)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_search());
      });
    }
  }

  @override
  void didUpdateWidget(FanficSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery &&
        widget.initialQuery.trim().isNotEmpty &&
        !isFanficImportInput(widget.initialQuery)) {
      _controller.text = widget.initialQuery;
      unawaited(_search());
    }
  }

  @override
  void dispose() {
    _searchGeneration++;
    _scrollController?.removeListener(_maybeLoadMoreOnScroll);
    _controller.dispose();
    super.dispose();
  }

  /// §294: every searchable fanfic source, in menu order. The
  /// source picker beside the search field (like Wikis §152/§162)
  /// and the All search both read this one list, including the
  /// §267 user-declared fanfic JSON sources.
  List<String> get _availableSources => [
    // §1281: shared list — Linpx (§1218) was searchable in
    // the client but missing from this picker copy.
    ...fanficSearchSources,
    for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
      JsonSourceKind.fanfic,
    ))
      jsonFanficSourceKey(spec),
  ];

  Set<String> get _searchSources =>
      _sourceFilter == null ? _availableSources.toSet() : {_sourceFilter!};

  String _sourceHost(String source) {
    if (source.startsWith('json-fanfic:')) {
      return source.substring('json-fanfic:'.length);
    }
    return switch (source) {
      fimfictionSource => 'www.fimfiction.net',
      deviantArtSource => 'www.deviantart.com',
      soFurrySource => 'sofurry.com',
      furAffinitySource => 'www.furaffinity.net',
      wildDreamSource => 'www.wilddream.net',
      furrySearchEngineSource => 'fse.anthro.fr',
      mlpFictionsSource => 'mlpfictions.com',
      ao3Source => 'archiveofourown.org',
      iwiftpSource => 'iwiftp.yerf.org',
      linpxSource => 'linpx.ink',
      pixivSource => 'www.pixiv.net',
      inkbunnySource => 'inkbunny.net',
      weasylSource => 'www.weasyl.com',
      _ => source,
    };
  }

  Widget _sourceIcon(String? source, {double size = 26}) {
    if (source == null) return Icon(Icons.select_all, size: size);
    final String host = _sourceHost(source);
    final String url = 'https://$host';
    if (getFaviconHost(url) != null ||
        networkFaviconCandidates.containsKey(host)) {
      // §318: Fimfiction's real icon lives on
      // static.fimfiction.net; SiteFavicon knows it through
      // networkFaviconCandidates instead of the book glyph.
      return SiteFavicon(url: url, size: size);
    }
    // MLP Fictions / FSE / JSON hosts have no bundled
    // favicon: try the site's own, then the book glyph the old
    // segmented selector used — never a broken image.
    return SiteLinkFavicon(
      url: url,
      size: size,
      fallbackIcon: Icons.menu_book_outlined,
    );
  }

  void _selectSource(String? source) {
    setState(() => _sourceFilter = source);
    // Like the wiki picker: changing source with a query typed
    // searches the newly selected source right away.
    if (_controller.text.trim().isNotEmpty && !_busy) {
      unawaited(_search());
    }
  }

  /// §294: mini sources-style menu for fanfics — All sources
  /// plus every searchable source with its icon and check, the
  /// same presentation as the Wikis menu (§152).
  Future<void> _showSourceMenu() async {
    final String? selected = _sourceFilter;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SourceMenuSheet(
        title: context.tr('Fanfic sources'),
        children: [
          SourceMenuTile(
            leading: _sourceIcon(null),
            title: context.tr('All sources'),
            subtitle: context.tr('Search every fanfic source'),
            selected: selected == null,
            onTap: () {
              Navigator.of(sheetContext).pop();
              _selectSource(null);
            },
          ),
          for (final String source in _availableSources)
            SourceMenuTile(
              leading: _sourceIcon(source),
              title: fanficSourceLabel(source),
              subtitle: _sourceHost(source),
              selected: selected == source,
              onTap: () {
                Navigator.of(sheetContext).pop();
                _selectSource(source);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _search() async {
    final String query = _controller.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
      // A new query never keeps the previous query's results
      // on screen (stale identical lists, 2026-12-08).
      _page = null;
      _searchPage = 1;
      _searchQuery = query;
      _searchSourceFilter = _sourceFilter;
    });
    final int generation = ++_searchGeneration;
    try {
      final FanficClient client = await _clientFuture;
      // Bounded total (§106): never an infinite spinner.
      // Per-source reads are bounded in the client; this
      // is the backstop that resolves to an honest error.
      final FanficSearchPage page = await client
          .search(query, sources: _searchSources)
          .timeout(const Duration(seconds: 75));
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _page = page;
        _busy = false;
      });
    } on TimeoutException {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error =
            'Fanfic search took too long and was stopped. '
            'A source (often Fimfiction behind Cloudflare) '
            'did not answer; try again or import by link.';
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  Future<void> _loadMore() async {
    final FanficSearchPage? current = _page;
    if (current == null || !current.hasMore || _busy) return;
    final int nextPage = _searchPage + 1;
    setState(() => _busy = true);
    try {
      final FanficClient client = await _clientFuture;
      final FanficSearchPage page = await client.search(
        _searchQuery,
        sources: _searchSourceFilter == null
            ? _searchSources
            : {_searchSourceFilter!},
        page: nextPage,
      );
      if (!mounted) return;
      final Set<String> seen = {
        for (final FanficSearchResult result in current.results)
          '${result.source}:${result.externalId}',
      };
      setState(() {
        _searchPage = nextPage;
        _page = FanficSearchPage(
          results: [
            ...current.results,
            for (final FanficSearchResult result in page.results)
              if (seen.add('${result.source}:${result.externalId}')) result,
          ],
          errors: page.errors,
          hasMore: page.hasMore,
        );
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  Future<void> _openResult(FanficSearchResult result) async {
    setState(() {
      _busy = true;
      _error = null;
      _preview = null;
      _selectedResultKey = '${result.source}:${result.externalId}';
    });
    try {
      final FanficClient client = await _clientFuture;
      final FanficStory fanfic = await client.fetchStory(result.url);
      if (!mounted) return;
      setState(() {
        _preview = fanfic;
        _nsfwImport =
            fanfic.nsfw ||
            nsfwSuggested(tags: fanfic.tags, rating: fanfic.rating);
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _busy = false;
      });
    }
  }

  Future<void> _import() async {
    final FanficStory? fanfic = _preview;
    if (fanfic == null) return;
    setState(() => _busy = true);
    try {
      final FanficImportResult result = await importFanfic(
        _repository,
        fanfic.copyWith(nsfw: _nsfwImport),
      );
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onImported(result.storyId, result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not import the fanfic: $error';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final FanficSearchPage? page = _page;
    final FanficStory? preview = _preview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                decoration: const InputDecoration(
                  labelText: 'Search title, author or tag',
                  hintText: 'furry, tag:dragon, author:name',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _busy ? null : _search(),
              ),
            ),
            const SizedBox(width: 8),
            // §294: source picker beside the search field, like
            // Wikis (§152/§162): selected source icon (All =
            // select_all) with chevron; wide screens name it,
            // narrow keeps icon-only with the name as tooltip.
            _FanficSourceButton(
              label: _sourceFilter == null
                  ? 'All sources'
                  : fanficSourceLabel(_sourceFilter),
              icon: _sourceIcon(_sourceFilter),
              onTap: _busy ? null : _showSourceMenu,
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _search,
          icon: const Icon(Icons.search),
          label: Text(context.tr('Search')),
        ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const Center(child: HexagonalLoadingIndicator()),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!),
            ),
          ),
        ],
        if (page != null) ...[
          for (final MapEntry<String, String> error in page.errors.entries) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.warning_amber),
                title: Text(fanficSourceLabel(error.key)),
                subtitle: Text(error.value),
              ),
            ),
          ],
          if (page.results.isEmpty && page.errors.isEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                title: Text(context.tr('No fanfics found')),
                subtitle: Text(
                  context.tr(
                    'Try another title, author, tag or source. WildDream keywords are verbatim and its tags are mostly Chinese.',
                  ),
                ),
              ),
            ),
          ],
          for (final FanficSearchResult result in page.results) ...[
            const SizedBox(height: 8),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: result.coverUrl == null
                    ? const Icon(Icons.menu_book)
                    : SizedBox(
                        width: 48,
                        height: 48,
                        child: CoverImage(
                          image: NoteImage.url(result.coverUrl!),
                          interactive: false,
                        ),
                      ),
                title: Text(result.title),
                subtitle: Text(
                  [
                    fanficSourceLabel(result.source),
                    if (result.author.isNotEmpty) 'by ${result.author}',
                    if (result.rating.isNotEmpty) result.rating,
                    if (result.nsfw) 'NSFW',
                    if (result.tags.isNotEmpty) result.tags.take(4).join(', '),
                    if (result.synopsis.isNotEmpty) result.synopsis,
                  ].join(' • '),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // §495: Share/Export from the "+".
                    FanficShareMenuButton(
                      onShareExport: (export) =>
                          shareOrExportFanficSearchResult(
                            context,
                            result,
                            export: export,
                          ),
                    ),
                    const Icon(Icons.download),
                  ],
                ),
                onTap: _busy ? null : () => _openResult(result),
              ),
            ),
            if (preview != null &&
                _selectedResultKey ==
                    '${result.source}:${result.externalId}') ...[
              const SizedBox(height: 8),
              FanficPreviewCard(fanfic: preview),
              NsfwImportCheckbox(
                value: _nsfwImport,
                onChanged: (value) => setState(() => _nsfwImport = value),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _import,
                icon: const Icon(Icons.download),
                label: Text(
                  'Import ${preview.chapters.length} '
                  '${preview.chapters.length == 1 ? 'chapter' : 'chapters'}',
                ),
              ),
            ],
          ],
          if (page.hasMore)
            AutoLoadMoreFooter(
              onLoadMore: _loadMore,
              loading: _busy,
              error: _error,
            ),
        ],
      ],
    );
  }
}

/// §294: the fanfic source picker as a source-style button,
/// mirroring the wiki picker (§162): the selected source's icon
/// — or the All icon for All sources — with a chevron; wide
/// screens also name it, narrow keeps icon-only with the name
/// as tooltip.
class _FanficSourceButton extends StatelessWidget {
  const _FanficSourceButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final Widget icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bool showLabel =
        Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width >= 600;
    return DropdownZoneButton(
      tooltip: label,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon,
          if (showLabel) ...[
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
          const SizedBox(width: 2),
          const Dimmed(child: Icon(Icons.keyboard_arrow_down, size: 18)),
        ],
      ),
    );
  }
}
