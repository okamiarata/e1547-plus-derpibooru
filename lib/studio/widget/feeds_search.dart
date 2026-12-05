import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Which tab the feeds search opens on: the subscribed feeds'
/// items, or the wikis (WikiFur EN/ES + MLP Fandom wiki). The
/// drawer Wiki entry opens the search on the Wikis tab.
enum FeedsSearchTab { items, wikis }

/// The feeds-mode Search (`/search` in feeds mode).
///
/// Two tabs, because the two searches work differently — that is
/// the documented decision (see FEEDS.md):
///
/// - **Feed items** searches what is already subscribed: it
///   fetches the feeds once per query and filters their items
///   locally (title, summary, feed name, original tags), with
///   the same every-word-must-match rule as the creator search
///   ([studioMatchesQuery]) — plus the saved marks
///   ([StudioRepository.searchFeedMarks]): an item's custom tags
///   and notes match too, so a saved item is findable by what
///   was written about it.
/// - **Wikis** searches the wiki APIs remotely (WikiFur EN/ES,
///   MLP Fandom wiki): one request per selected wiki, results
///   with title, summary and link.
///
/// The query field is shared; switching tabs with a query typed
/// searches the new tab automatically.
///
/// Tapping a feed item opens the in-app reader ([FeedReaderPage]);
/// wiki results still open in the browser (they are search hits,
/// not feed items with a body to read).
class FeedsSearchPage extends StatefulWidget {
  const FeedsSearchPage({
    super.key,
    this.feedClient,
    this.wikiClient,
    this.initialTab = FeedsSearchTab.items,
  });

  /// Test seams: clients answering with fixtures instead of the
  /// network. Production passes nothing.
  final FeedClient? feedClient;

  final WikiClient? wikiClient;

  final FeedsSearchTab initialTab;

  @override
  State<FeedsSearchPage> createState() => _FeedsSearchPageState();
}

class _FeedsSearchPageState extends State<FeedsSearchPage> {
  final TextEditingController _searchController = TextEditingController();

  String _query = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Same path-based selection as FeedsPage: the search opens
    // through /search and through the drawer's /feeds/wiki entry,
    // and the type lookup cannot tell them apart.
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isFirst && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.index,
      child: Scaffold(
        appBar: const TransparentAppBar(
          child: DefaultAppBar(title: Text('Search feeds')),
        ),
        // The drawer is what opens the menu (and the mode switcher
        // lives in it): without it the hamburger button never shows
        // on this first route and the menu is unreachable.
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout.builder(
          builder: (context) => Column(
            children: [
              // The tabs live in the body, not the app bar:
              // DefaultAppBar has no bottom slot.
              const TabBar(
                tabs: [
                  Tab(text: 'Feed items'),
                  Tab(text: 'Wikis'),
                ],
              ),
              Padding(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                child: TextField(
                  controller: _searchController,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search feed items and wikis',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => setState(() => _query = value.trim()),
                  onChanged: (value) {
                    // Clearing the field clears the results.
                    if (value.trim().isEmpty && _query.isNotEmpty) {
                      setState(() => _query = '');
                    }
                  },
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _FeedItemsTab(query: _query, client: widget.feedClient),
                    _WikiTab(query: _query, client: widget.wikiClient),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FeedItemsTab extends StatefulWidget {
  const _FeedItemsTab({required this.query, this.client});

  final String query;

  final FeedClient? client;

  @override
  State<_FeedItemsTab> createState() => _FeedItemsTabState();
}

class _FeedItemsTabState extends State<_FeedItemsTab> {
  late final FeedRepository _repository = FeedRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final StudioRepository _studio = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final FeedClient _client = widget.client ?? FeedClient();

  List<FeedItem> _items = const [];

  bool _loading = false;

  String? _error;

  String _searchedQuery = '';

  @override
  void didUpdateWidget(_FeedItemsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) {
      _search();
    }
  }

  Future<void> _search() async {
    final String query = widget.query;
    if (query.isEmpty) {
      setState(() {
        _items = const [];
        _error = null;
        _loading = false;
        _searchedQuery = '';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _searchedQuery = query;
    });
    try {
      final List<FeedSubscription> feeds = await _repository.all();
      final List<List<FeedItem>> fetched = await Future.wait(
        feeds.map((feed) async {
          try {
            final FeedParseResult result = await _client.fetchFeed(feed.url);
            return result.items;
          } on FeedParseException {
            // A dead feed contributes nothing to this search; the
            // Feeds page itself is where its error is shown.
            return const <FeedItem>[];
          }
        }),
      );
      if (!mounted) return;
      // The saved marks: an item's custom tags and notes live
      // in feed_marks, not in the feed — searchFeedMarks matches
      // them, and those matches join the live results (a mark
      // whose item is also a live hit shows once, as the live
      // item; journal marks are journals, not feed items, so
      // they stay out of this tab).
      final List<FeedMark> marks = await _studio.searchFeedMarks(query);
      if (!mounted) return;
      setState(() {
        final List<FeedItem> live = fetched
            .expand((items) => items)
            .where(
              (item) => studioMatchesQuery(query, [
                item.title,
                item.summary ?? '',
                item.feedTitle,
                ...item.tags,
              ]),
            )
            .toList();
        final Set<String> liveLinks = live.map((item) => item.link).toSet();
        _items = [
          ...live,
          for (final FeedMark mark in marks)
            if (!mark.key.startsWith('journal:') &&
                !liveLinks.contains(mark.key))
              feedItemFromMark(mark),
        ];
        _loading = false;
      });
    } on Object catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not search the feeds — check the connection.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.query.isEmpty) {
      return const _SearchHint(
        icon: Icons.rss_feed,
        title: 'Search your feeds',
        body:
            'Items from your subscribed feeds — type a query above '
            'to filter them by title, text or tags, including the '
            'tags and notes you added to saved items.',
      );
    }
    if (_loading) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_error != null) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Text(_error!),
      );
    }
    if (_items.isEmpty) {
      return _SearchHint(
        icon: Icons.search_off,
        title: 'No matches',
        body: 'Nothing in your feeds matches "$_searchedQuery".',
      );
    }
    return ListView(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      children: [
        // Feed items render as Cards, never as list rows (the
        // same Card as the Feeds stream — with the like heart
        // and the "+" quick-save).
        for (final FeedItem item in _items)
          FeedItemCard(key: ValueKey(item.link), item: item),
      ],
    );
  }
}

class _WikiTab extends StatefulWidget {
  const _WikiTab({required this.query, this.client});

  final String query;

  final WikiClient? client;

  @override
  State<_WikiTab> createState() => _WikiTabState();
}

class _WikiTabState extends State<_WikiTab> {
  late final WikiClient _client = widget.client ?? WikiClient();

  WikiSite? _wiki;

  List<WikiSearchResult> _results = const [];

  /// Per-wiki errors from the last search: one failing wiki must
  /// not hide the others, so its error is shown as a card above
  /// the results instead of failing the whole search.
  Map<WikiSite, String> _errors = const {};

  bool _loading = false;

  String? _error;

  String _searchedQuery = '';

  @override
  void didUpdateWidget(_WikiTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) {
      _search();
    }
  }

  Future<void> _search() async {
    final String query = widget.query;
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _errors = const {};
        _error = null;
        _loading = false;
        _searchedQuery = '';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _searchedQuery = query;
    });
    try {
      final List<WikiSite> wikis = _wiki == null ? wikiSites : [_wiki!];
      final Map<WikiSite, String> errors = {};
      final List<List<WikiSearchResult>> fetched = await Future.wait(
        wikis.map((wiki) async {
          try {
            return await _client.search(wiki, query);
          } on WikiSearchException catch (error) {
            errors[wiki] = error.message;
            return const <WikiSearchResult>[];
          }
        }),
      );
      if (!mounted) return;
      setState(() {
        _results = fetched.expand((results) => results).toList();
        _errors = errors;
        _loading = false;
      });
    } on Object catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not search the wikis — check the connection.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All wikis'),
                selected: _wiki == null,
                onSelected: (_) {
                  setState(() => _wiki = null);
                  _search();
                },
              ),
              for (final WikiSite wiki in wikiSites)
                ChoiceChip(
                  label: Text(wiki.name),
                  selected: _wiki == wiki,
                  onSelected: (_) {
                    setState(() => _wiki = wiki);
                    _search();
                  },
                ),
            ],
          ),
        ),
        Expanded(child: _resultsView()),
      ],
    );
  }

  Widget _resultsView() {
    if (widget.query.isEmpty) {
      return const _SearchHint(
        icon: Icons.menu_book,
        title: 'Search the wikis',
        body:
            'WikiFur (English and Español) and the MLP Fandom wiki — '
            'type a query above to search their articles.',
      );
    }
    if (_loading) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_error != null) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Text(_error!),
      );
    }
    if (_results.isEmpty && _errors.isEmpty) {
      return _SearchHint(
        icon: Icons.search_off,
        title: 'No matches',
        body: 'No wiki article matches "$_searchedQuery".',
      );
    }
    return ListView(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      children: [
        for (final MapEntry<WikiSite, String> error in _errors.entries)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          error.key.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(error.value),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        for (final WikiSearchResult result in _results)
          WikiSearchResultCard(result: result),
      ],
    );
  }
}

/// One wiki search result as a Card (design-consistency audit —
/// wikis are Cards, never list rows, in every section): the
/// wiki's name as a chip, the FULL title, and the summary
/// preview (up to 3 lines; Fandom results carry no summary, so
/// no preview there). Tapping opens the article in the browser,
/// or calls [onTap] when given (the Lore import dialog picks
/// the result instead of opening it).
class WikiSearchResultCard extends StatelessWidget {
  const WikiSearchResultCard({super.key, required this.result, this.onTap});

  final WikiSearchResult result;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => launch(result.url),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.article, size: 18),
                  const SizedBox(width: 6),
                  Chip(
                    label: Text(result.wiki.name),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                result.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (result.summary.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  result.summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchHint extends StatelessWidget {
  const _SearchHint({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;

  final String title;

  final String body;

  @override
  Widget build(BuildContext context) {
    // Scrollable so the hint can never overflow a short
    // viewport (landscape phone, small desktop window): the
    // wiki tab's empty state used to throw a RenderFlex
    // overflow in a 100px-tall tab view.
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48),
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
      ),
    );
  }
}
