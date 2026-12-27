import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// A [FeedItem] rebuilt from a [FeedMark] snapshot: the saved
/// sections render from the mark after the feed refreshes (the
/// live feed may no longer carry the item), so the title, feed
/// name and image come from the mark. The mark stores no feed
/// URL, so the item link stands in as [FeedItem.feedUrl] — its
/// origin is the best favicon source available here.
FeedItem feedItemFromMark(FeedMark mark) => FeedItem(
  title: mark.title ?? mark.key,
  link: mark.key,
  content: isWikiArticleUrl(mark.key) ? null : mark.content,
  isExcerpt:
      !isWikiArticleUrl(mark.key) &&
      feedContentIsExcerpt(mark.content, mark.key),
  imageUrl: mark.imageUrl,
  feedTitle: mark.feedTitle ?? '',
  feedUrl: mark.key,
);

/// Which saved-marks list a [_FeedMarksPage] shows.
enum _FeedMarksMode { favorites, history, saved, watchLater }

/// The Feeds Favorites page (`/feeds/favorites`): all feed items
/// (and journals) marked as favorite, as Cards. The filter chips
/// switch between Favorites and Watch Later — a Watch Later item
/// is findable here even when it was never liked.
class FeedFavoritesPage extends StatelessWidget {
  const FeedFavoritesPage({super.key});

  @override
  Widget build(BuildContext context) => _FeedMarksPage(
    title: context.tr('Favorites'),
    mode: _FeedMarksMode.favorites,
  );
}

/// The Feeds History page (`/feeds/history`): all feed items
/// (and journals) marked as read, as Cards — like the Gallery
/// mode History.
/// The Feeds Watch Later page (`/feeds/watch-later`).
class FeedWatchLaterPage extends StatelessWidget {
  const FeedWatchLaterPage({super.key});

  @override
  Widget build(BuildContext context) => _FeedMarksPage(
    title: context.tr('Watch Later'),
    mode: _FeedMarksMode.watchLater,
  );
}

class FeedHistoryPage extends StatelessWidget {
  const FeedHistoryPage({super.key});

  @override
  Widget build(BuildContext context) => _FeedMarksPage(
    title: context.tr('History'),
    mode: _FeedMarksMode.history,
  );
}

/// The Feeds Saved page (`/feeds/saved`): all downloaded feed
/// items and wiki articles, as Cards — the offline copies
/// (Download in the "+" menu), newest download first. A saved
/// wiki article opens in the wiki reader from its stored
/// blocks; a saved feed item opens in the feed reader from its
/// stored body (see [WikiReaderPage] and [FeedReaderPage]).
class FeedSavedPage extends StatelessWidget {
  const FeedSavedPage({super.key});

  @override
  Widget build(BuildContext context) =>
      _FeedMarksPage(title: context.tr('Saved'), mode: _FeedMarksMode.saved);
}

/// One saved mark as a Card, shared by the saved sections and
/// the Feeds page's Saved view: a journal mark renders with
/// the journal card, a wiki mark with the wiki article card
/// (opening the reader from the stored blocks offline), a feed
/// mark with the feed card built from its snapshot.
class FeedMarkCard extends StatelessWidget {
  const FeedMarkCard({super.key, required this.mark});

  final FeedMark mark;

  @override
  Widget build(BuildContext context) {
    final int? journalId = mark.journalId;
    if (journalId != null) {
      return _JournalMarkCard(mark: mark, journalId: journalId);
    }
    if (isWikiArticleUrl(mark.key)) {
      return _WikiMarkCard(mark: mark);
    }
    return FeedItemCard(key: ValueKey(mark.key), item: feedItemFromMark(mark));
  }
}

/// One saved wiki article as the shared wiki Card, opening
/// the reader from stored blocks offline. A stored example
/// cover (or the stored example ids) keeps the hover.
class _WikiMarkCard extends StatelessWidget {
  const _WikiMarkCard({required this.mark});

  final FeedMark mark;

  @override
  Widget build(BuildContext context) {
    final WikiArticle? stored = wikiArticleFromStoredContent(
      mark.content,
      fallbackTitle: mark.title ?? mark.key,
      fallbackWikiName: mark.feedTitle ?? 'Wiki',
      fallbackArticleUrl: mark.key,
    );
    final String title = stored?.title ?? mark.title ?? mark.key;
    final String wikiName = stored?.wikiName ?? mark.feedTitle ?? 'Wiki';
    return WikiArticleCard(
      title: title,
      wikiName: wikiName,
      url: mark.key,
      summary: stored?.excerpt ?? '',
      imageUrl: mark.imageUrl ?? stored?.headerImageUrl,
      sourceKind: stored?.sourceKind ?? 'mediawiki',
      sourceHost: stored?.sourceHost,
      tag: stored?.tag ?? title,
      examplePostIds: stored?.examplePostIds ?? const [],
      saved: mark.saved,
      footerText: stored == null
          ? 'No stored copy — tap to load it in the app.'
          : null,
      onTap: () {
        if (stored != null) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => WikiReaderPage(article: stored),
            ),
          );
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => WikiReaderPage.load(
                title: title,
                wikiName: wikiName,
                articleUrl: mark.key,
                loader: () => fetchWikiArticleByUrl(mark.key),
              ),
            ),
          );
        }
      },
      contentSnapshotLoader: () async {
        if (stored != null) return wikiArticleToStoredJson(stored);
        final WikiArticle? article = await fetchWikiArticleByUrl(mark.key);
        return article == null ? null : wikiArticleToStoredJson(article);
      },
    );
  }
}

class _FeedMarksPage extends StatefulWidget {
  const _FeedMarksPage({required this.title, required this.mode});

  final String title;

  final _FeedMarksMode mode;

  @override
  State<_FeedMarksPage> createState() => _FeedMarksPageState();
}

class _FeedMarksPageState extends State<_FeedMarksPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<FeedMark>> _marksFuture = _load();

  /// The Favorites filter: all favorites, or only the
  /// Watch Later ones (Favorites page only).
  bool _watchLaterOnly = false;

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Same path-based selection as FeedsPage: the drawer entry
    // for this page is selected by route path.
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isCurrent && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _marksFuture = _load();
    });
  }

  Future<List<FeedMark>> _load() async {
    final List<FeedMark> marks;
    if (widget.mode == _FeedMarksMode.history) {
      marks = await _repository.listReadFeedMarks();
    } else if (widget.mode == _FeedMarksMode.saved) {
      marks = await _repository.listSavedFeedMarks();
    } else if (widget.mode == _FeedMarksMode.watchLater) {
      marks = await _repository.listWatchLaterFeedMarks();
    } else {
      marks = _watchLaterOnly
          ? await _repository.listWatchLaterFeedMarks()
          : await _repository.listFavoriteFeedMarks();
    }
    // Stories/Fanfics/Characters marks belong to Fiction, not
    // Feeds (Okami 2026-12-08): excluded here without deleting
    // them; Fiction reads the same marks.
    return marks
        .where(
          (mark) =>
              !mark.key.startsWith('story:') &&
              !mark.key.startsWith('character:') &&
              !mark.key.startsWith('lore:') &&
              // §485: NSFW marks (journals included) hide
              // while the NSFW switch is off.
              !(nsfwHiddenSwitch.value && mark.nsfw),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(widget.title)),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        // §1116: full content width, two Card columns
        // on PC like the Feeds stream.
        maxWidth: double.infinity,
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<FeedMark>>(
            future: _marksFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text(context.tr('Failed to load the saved items')),
                );
              }
              final List<FeedMark> marks = snapshot.data ?? const [];
              return ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  if (widget.mode == _FeedMarksMode.favorites) _filterChips(),
                  if (marks.isEmpty)
                    _emptyState()
                  else
                    FeedCardColumns(
                      cards: [
                        for (final FeedMark mark in marks) _markCard(mark),
                      ],
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _filterChips() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: Text(context.tr('Favorites')),
            selected: !_watchLaterOnly,
            onSelected: (_) {
              if (_watchLaterOnly) {
                setState(() {
                  _watchLaterOnly = false;
                  _marksFuture = _load();
                });
              }
            },
          ),
          ChoiceChip(
            label: Text(context.tr('Watch Later')),
            selected: _watchLaterOnly,
            onSelected: (_) {
              if (!_watchLaterOnly) {
                setState(() {
                  _watchLaterOnly = true;
                  _marksFuture = _load();
                });
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    final (String title, String body) = switch (widget.mode) {
      _FeedMarksMode.history => (
        'Nothing read yet',
        'Items you mark as read (the "+" menu on a feed card) '
            'show up here.',
      ),
      _FeedMarksMode.watchLater => (
        'Nothing saved for later',
        'Items you flag Watch Later (the "+" menu on a '
            'feed card) show up here.',
      ),
      _FeedMarksMode.saved => (
        'Nothing downloaded yet',
        'Items you download (the "+" menu on a feed card or a '
            'wiki article) show up here, and open offline from '
            'their stored copy.',
      ),
      _FeedMarksMode.favorites =>
        _watchLaterOnly
            ? (
                'Nothing saved for later',
                'Items you flag Watch Later (the "+" menu on a '
                    'feed card) show up here.',
              )
            : (
                'No favorites yet',
                'Items you like (the heart on a feed card) show '
                    'up here.',
              ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.favorite_border, size: 48),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  /// One saved item: a journal mark renders with the journal
  /// card, a wiki mark with the wiki article card, a feed mark
  /// with the feed card built from its snapshot (see
  /// [FeedMarkCard]).
  Widget _markCard(FeedMark mark) => FeedMarkCard(mark: mark);
}

/// One saved journal entry in the Favorites / History lists,
/// rendered with E's journal card ([JournalEntryCard],
/// lib/studio/widget/notes.dart) — the mark is passed in so the
/// card does not load it twice. The card carries the journal's
/// own like heart and "+" quick-save, the same as [FeedItemCard]
/// does for feed items, and writes to `feed_marks` with the key
/// `'journal:<id>'`, so un-liking here drops the row from this
/// list (the page refreshes on [StudioRepository.version]).
class _JournalMarkCard extends StatefulWidget {
  const _JournalMarkCard({required this.mark, required this.journalId});

  final FeedMark mark;

  final int journalId;

  @override
  State<_JournalMarkCard> createState() => _JournalMarkCardState();
}

class _JournalMarkCardState extends State<_JournalMarkCard> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final Future<StudioNote?> _noteFuture = _repository.getNote(
    widget.journalId,
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StudioNote?>(
      future: _noteFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.note),
                  SizedBox(width: 12),
                  Text(context.tr('Loading journal…')),
                ],
              ),
            ),
          );
        }
        final StudioNote? note = snapshot.data;
        if (note == null) {
          // The journal was deleted after it was saved — the
          // mark outlived it. Show the saved title instead of
          // dropping the row silently.
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.note),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          widget.mark.title ?? 'Journal',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(context.tr('This journal was deleted.')),
                ],
              ),
            ),
          );
        }
        return JournalEntryCard(note: note, mark: widget.mark);
      },
    );
  }
}
