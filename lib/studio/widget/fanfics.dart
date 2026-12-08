import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Fanfics: the Feeds Fanfics tab, the import form with
/// preview, and the chapter reader. Fimfiction, DeviantArt
/// and SoFurry import by link with tags and chapter text when
/// the source serves them; DeviantArt/SoFurry reuse the saved
/// Gallery session. See `data/fanfic.dart`.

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
      final FanficImportResult result = await importFanfic(_repository, fanfic);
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
            labelText: 'Fimfiction, DeviantArt or SoFurry story URL',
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
          label: const Text('Fetch preview'),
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
                Text(
                  fanfic.title,
                  style: Theme.of(context).textTheme.titleMedium,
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

/// The import dialog (Stories page): the same form as the
/// Feeds tab, returning the imported story id.
Future<int?> showFanficImportDialog(
  BuildContext context, {
  FanficClient? client,
  String initialInput = '',
}) {
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Import fanfic'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: FanficImportForm(
            client: client,
            initialInput: initialInput,
            onImported: (storyId, result) => Navigator.of(context).pop(storyId),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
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

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      children: [
        const Text(
          'Import a fanfic by Fimfiction, DeviantArt or '
          'SoFurry link. Chapter text and tags import when the '
          'source serves them; DeviantArt and SoFurry reuse '
          'your saved Gallery session.',
        ),
        const SizedBox(height: 16),
        FanficImportForm(
          client: widget.client,
          initialInput: widget.query,
          onImported: (storyId, result) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  result.alreadyImported
                      ? 'Fanfic updated: ${result.addedChapters} new '
                            '${result.addedChapters == 1 ? 'chapter' : 'chapters'}.'
                      : 'Fanfic imported with ${result.addedChapters} '
                            '${result.addedChapters == 1 ? 'chapter' : 'chapters'}.',
                ),
              ),
            );
            _openStory(storyId);
          },
        ),
        const SizedBox(height: 24),
        Text(
          'Imported fanfics',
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
              return const Card(
                child: ListTile(
                  title: Text('No imported fanfics yet'),
                  subtitle: Text(
                    'Paste a Fimfiction, DeviantArt or SoFurry '
                    'link above to import the first one.',
                  ),
                ),
              );
            }
            return Column(
              children: [
                for (final CharacterStory story in imported)
                  StoryCard(story: story),
              ],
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.addedChapters == 0 && result.refreshedChapters == 0
              ? 'Fanfic is up to date — no new chapters.'
              : 'Fanfic updated: ${result.addedChapters} new '
                    '${result.addedChapters == 1 ? 'chapter' : 'chapters'}'
                    '${result.refreshedChapters == 0 ? '' : ', ${result.refreshedChapters} refreshed with text'}.',
        ),
      ),
    );
  } on FanficException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(error.message)));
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
    });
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
                    tooltip: 'Edit chapter',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => ChapterEditorPage(
                          storyId: widget.storyId,
                          chapter: chapter,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.waiting => const Center(
              child: HexagonalLoadingIndicator(),
            ),
            _ when chapter == null => const IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text('Chapter not found'),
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
                          const Text('This chapter has no text yet.')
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
                            label: const Text('Previous'),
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
                            label: const Text('Next'),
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
  if (host.contains('sofurry')) return soFurrySource;
  if (host.contains('fimfiction')) return fimfictionSource;
  return host;
}
