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
  imageUrl: mark.imageUrl,
  feedTitle: mark.feedTitle ?? '',
  feedUrl: mark.key,
);

/// Which saved-marks list a [_FeedMarksPage] shows.
enum _FeedMarksMode { favorites, history }

/// The Feeds Favorites page (`/feeds/favorites`): all feed items
/// (and journals) marked as favorite, as Cards. The filter chips
/// switch between Favorites and Watch Later — a Watch Later item
/// is findable here even when it was never liked.
class FeedFavoritesPage extends StatelessWidget {
  const FeedFavoritesPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _FeedMarksPage(title: 'Favorites', mode: _FeedMarksMode.favorites);
}

/// The Feeds History page (`/feeds/history`): all feed items
/// (and journals) marked as read, as Cards — like the Gallery
/// mode History.
class FeedHistoryPage extends StatelessWidget {
  const FeedHistoryPage({super.key});

  @override
  Widget build(BuildContext context) =>
      const _FeedMarksPage(title: 'History', mode: _FeedMarksMode.history);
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
    if (route != null && route.isFirst && path != null) {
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

  Future<List<FeedMark>> _load() {
    if (widget.mode == _FeedMarksMode.history) {
      return _repository.listReadFeedMarks();
    }
    return _watchLaterOnly
        ? _repository.listWatchLaterFeedMarks()
        : _repository.listFavoriteFeedMarks();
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
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<FeedMark>>(
            future: _marksFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the saved items'),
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
                    for (final FeedMark mark in marks) _markCard(mark),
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
            label: const Text('Favorites'),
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
            label: const Text('Watch Later'),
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
  /// card, a feed mark with the feed card built from its
  /// snapshot.
  Widget _markCard(FeedMark mark) {
    final int? journalId = mark.journalId;
    if (journalId != null) {
      return _JournalMarkCard(mark: mark, journalId: journalId);
    }
    return FeedItemCard(key: ValueKey(mark.key), item: feedItemFromMark(mark));
  }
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
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(Icons.note),
                  SizedBox(width: 12),
                  Text('Loading journal…'),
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
                  const Text('This journal was deleted.'),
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
