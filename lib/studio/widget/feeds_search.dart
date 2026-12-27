import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Which tab the feeds search opens on: the subscribed feeds'
/// items, the wikis (WikiFur EN/ES + MLP Fandom wiki), or the
/// fanfics (Fimfiction import by URL/ID — phase 1 has no
/// fanfic search). The drawer Wiki entry opens the search on
/// the Wikis tab; the drawer Fanfics entry on the Fanfics tab.
enum FeedsSearchTab { items, wikis, fanfics }

/// The feeds-mode Search (`/search` in feeds mode).
///
/// Three tabs, because the searches work differently — that is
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
///   MLP Fandom wiki, Wikipedia EN/ES, the e621 wiki and any
///   user-added wiki): one request per selected wiki, results
///   with title, summary and link.
/// - **Fanfics** imports a Fimfiction fanfic by URL/ID (no
///   search endpoint exists yet) and lists the imported ones.
///
/// The query field is shared; switching tabs with a query typed
/// searches the new tab automatically.
///
/// Tapping a feed item opens the in-app reader ([FeedReaderPage]);
/// tapping a wiki result opens the in-app wiki reader
/// ([WikiReaderPage]) — the browser is never the default for a
/// wiki article anymore (the Lore import still picks the result
/// instead of opening it, via its own onTap).
class FeedsSearchPage extends StatefulWidget {
  const FeedsSearchPage({
    super.key,
    this.feedClient,
    this.wikiClient,
    this.fanficClient,
    this.initialTab = FeedsSearchTab.items,
    this.initialQuery = '',
  });

  /// §1080: query typed on the browser-style new tab.
  final String initialQuery;

  /// Test seams: clients answering with fixtures instead of the
  /// network. Production passes nothing.
  final FeedClient? feedClient;

  final WikiClient? wikiClient;

  final FanficClient? fanficClient;

  final FeedsSearchTab initialTab;

  @override
  State<FeedsSearchPage> createState() => _FeedsSearchPageState();
}

class _FeedsSearchPageState extends State<FeedsSearchPage>
    with SingleTickerProviderStateMixin {
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialQuery,
  );

  late String _query = widget.initialQuery;

  late final TabController _tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab.index,
  )..addListener(() => setState(() {}));

  final GlobalKey<_WikiTabState> _wikiTabKey = GlobalKey<_WikiTabState>();

  /// The wiki selected in the Wikis tab (null = All wikis),
  /// mirrored here so the picker button beside the search bar
  /// shows its icon like the source button (§162).
  WikiSite? _selectedWiki;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Same path-based selection as FeedsPage: the search opens
    // through /search and through the drawer's /feeds/wiki entry,
    // and the type lookup cannot tell them apart.
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isCurrent && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Search feeds'))),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        // §1116: full content width, two Card columns
        // on PC like the Feeds stream.
        maxWidth: double.infinity,
        builder: (context) => Column(
          children: [
            // The tabs live in the body, not the app bar:
            // DefaultAppBar has no bottom slot.
            TabBar(
              controller: _tabs,
              tabs: const [
                Tab(text: 'Feed items'),
                Tab(text: 'Wikis'),
                Tab(text: 'Fanfics'),
              ],
            ),
            Padding(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: context.tr(
                          'Search feed items and wikis, or paste a fanfic URL',
                        ),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (value) =>
                          setState(() => _query = value.trim()),
                      onChanged: (value) {
                        // Clearing the field clears the results.
                        if (value.trim().isEmpty && _query.isNotEmpty) {
                          setState(() => _query = '');
                        }
                      },
                    ),
                  ),
                  // §152/§162: the wiki picker is a button like
                  // the source button at the top — the selected
                  // wiki's own icon (All wikis = select_all)
                  // with a chevron, so the selection is visible
                  // — beside the search bar, not the giant chip
                  // bar under it.
                  if (_tabs.index == FeedsSearchTab.wikis.index) ...[
                    const SizedBox(width: 8),
                    _WikiSwitcherButton(
                      wiki: _selectedWiki,
                      onTap: () => _wikiTabKey.currentState?.showWikiMenu(),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _FeedItemsTab(query: _query, client: widget.feedClient),
                  _WikiTab(
                    key: _wikiTabKey,
                    query: _query,
                    client: widget.wikiClient,
                    onSelectionChanged: (wiki) {
                      if (mounted && wiki != _selectedWiki) {
                        setState(() => _selectedWiki = wiki);
                      }
                    },
                  ),
                  FanficsTab(query: _query, client: widget.fanficClient),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §162: the wiki picker as a source-style button (like the
/// source button at the top of Gallery): the selected wiki's
/// favicon — or the All icon for All wikis — with a chevron;
/// wide screens also name it, narrow keeps icon-only with the
/// name as tooltip.
class _WikiSwitcherButton extends StatelessWidget {
  const _WikiSwitcherButton({required this.wiki, required this.onTap});

  final WikiSite? wiki;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool showLabel =
        Theme.of(context).isDesktop || MediaQuery.sizeOf(context).width >= 600;
    final String label = wiki?.name ?? 'All wikis';
    return DropdownZoneButton(
      tooltip: label,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wiki == null)
            const Icon(Icons.select_all, size: 26)
          else
            SiteFavicon(url: wiki!.articleUrl, size: 26),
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

  int _searchGeneration = 0;

  @override
  void didUpdateWidget(_FeedItemsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) {
      _search();
    }
  }

  Future<void> _search() async {
    final int generation = ++_searchGeneration;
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
            final FeedParseResult result = await _client.fetchFeed(
              feed.url,
              nsfw: feed.nsfw,
            );
            return [
              for (final FeedItem item in result.items)
                if (item.nsfw == feed.nsfw)
                  item
                else
                  item.copyWith(nsfw: feed.nsfw),
            ];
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
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = 'Could not search the feeds — check the connection.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.query.isEmpty) {
      return _SearchHint(
        icon: Icons.rss_feed,
        title: context.tr('Search your feeds'),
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
        title: context.tr('No matches'),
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
        // and the "+" quick-save). §1116: two columns on PC.
        FeedCardColumns(
          cards: [
            for (final FeedItem item in _items)
              FeedItemCard(key: ValueKey(item.link), item: item),
          ],
        ),
      ],
    );
  }
}

class _WikiTab extends StatefulWidget {
  const _WikiTab({
    super.key,
    required this.query,
    this.client,
    this.onSelectionChanged,
  });

  final String query;

  final WikiClient? client;

  /// Reports the selected wiki (null = All wikis) so the
  /// picker button can show its icon (§162).
  final void Function(WikiSite? wiki)? onSelectionChanged;

  @override
  State<_WikiTab> createState() => _WikiTabState();
}

class _WikiTabState extends State<_WikiTab> {
  late final WikiClient _client = widget.client ?? WikiClient();

  late final StudioRepository _studio = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  WikiSite? _wiki;

  /// The user-added wikis ([CustomWiki.asSite]), after the
  /// built-ins in the chips and in the 'All wikis' search.
  List<WikiSite> _customWikis = const [];

  /// The downloaded wiki articles (saved marks whose key is a
  /// wiki article link), shown in the Saved section at the top.
  List<FeedMark> _savedWikis = const [];

  List<WikiSearchResult> _results = const [];

  /// Per-wiki errors from the last search: one failing wiki must
  /// not hide the others, so its error is shown as a card above
  /// the results instead of failing the whole search.
  Map<WikiSite, String> _errors = const {};

  bool _loading = false;

  String? _error;

  String _searchedQuery = '';

  int _searchGeneration = 0;

  /// Every wiki the tab searches: the built-ins plus the
  /// user-added ones.
  List<WikiSite> get _allWikis => [...builtInWikiSites, ..._customWikis];

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_onMarksChanged);
    _reloadCustomWikis();
    _reloadSavedWikis();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_onMarksChanged);
    super.dispose();
  }

  void _onMarksChanged() {
    unawaited(_reloadSavedWikis());
  }

  Future<void> _reloadCustomWikis() async {
    await JsonSourceSpecs.instance.load();
    final List<CustomWiki> customs = await _studio.allCustomWikis();
    if (!mounted) return;
    setState(() {
      _customWikis = [
        ...customs.map((wiki) => wiki.asSite),
        ...WikiSite.jsonSourceSites(),
      ];
      // A deleted custom wiki stops being the selection.
      if (_wiki != null && !_allWikis.contains(_wiki)) {
        _wiki = null;
        widget.onSelectionChanged?.call(null);
      }
    });
  }

  Future<void> _reloadSavedWikis() async {
    final List<FeedMark> saved = await _studio.listSavedFeedMarks();
    if (!mounted) return;
    setState(() {
      _savedWikis = saved.where((mark) => isWikiArticleUrl(mark.key)).toList();
    });
  }

  @override
  void didUpdateWidget(_WikiTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) {
      _search();
    }
  }

  Future<void> _search() async {
    final int generation = ++_searchGeneration;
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
      final List<WikiSite> wikis = _wiki == null ? _allWikis : [_wiki!];
      final Map<WikiSite, String> errors = {};
      final List<WikiSearchResult> results = [];
      bool anyCompleted = false;
      await Future.wait(
        wikis.map((wiki) async {
          try {
            final List<WikiSearchResult> found = await searchWikiSite(
              wiki,
              query,
              wikiClient: _client,
            );
            if (!mounted || generation != _searchGeneration) return;
            results.addAll(found);
          } on WikiSearchException catch (error) {
            if (!mounted || generation != _searchGeneration) return;
            errors[wiki] = error.message;
          }
          anyCompleted = true;
          if (!mounted || generation != _searchGeneration) return;
          setState(() {
            _results = List<WikiSearchResult>.of(results);
            _errors = Map<WikiSite, String>.of(errors);
          });
        }),
      );
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _results = results;
        _errors = errors;
        _loading = false;
      });
      if (!anyCompleted) return;
    } on Object catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _error = 'Could not search the wikis — check the connection.';
        _loading = false;
      });
    }
  }

  /// §152: mini sources-style menu for the wikis — All
  /// wikis plus every wiki with its favicon and check, then
  /// Add wiki (like Add sources) and Manage wikis for the
  /// manually added ones.
  Future<void> showWikiMenu() async {
    final WikiSite? selected = _wiki;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SourceMenuSheet(
        title: 'Wikis',
        children: [
          SourceMenuTile(
            leading: const Icon(Icons.select_all),
            title: context.tr('All wikis'),
            subtitle: context.tr('Search every wiki'),
            selected: selected == null,
            onTap: () {
              Navigator.of(sheetContext).pop();
              setState(() => _wiki = null);
              widget.onSelectionChanged?.call(null);
              _search();
            },
          ),
          for (final WikiSite wiki in _allWikis)
            SourceMenuTile(
              leading: SiteFavicon(url: wiki.articleUrl, size: 26),
              title: wiki.name,
              subtitle: Uri.tryParse(wiki.articleUrl)?.host,
              selected: selected == wiki,
              onTap: () {
                Navigator.of(sheetContext).pop();
                setState(() => _wiki = wiki);
                widget.onSelectionChanged?.call(wiki);
                _search();
              },
            ),
          const Divider(),
          SourceMenuTile(
            leading: const Icon(Icons.add),
            title: context.tr('Add wiki'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              _manageWikis();
            },
          ),
          SourceMenuTile(
            leading: const Icon(Icons.manage_accounts),
            title: context.tr('Manage wikis'),
            subtitle: context.tr('Wikis added manually'),
            onTap: () {
              Navigator.of(sheetContext).pop();
              _manageWikis();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _manageWikis() async {
    final bool? changed = await showDialog<bool>(
      context: context,
      builder: (context) => const _ManageWikisDialog(),
    );
    if (changed == true) _reloadCustomWikis();
  }

  @override
  Widget build(BuildContext context) => _resultsView();

  Widget _resultsView() {
    if (widget.query.isEmpty) {
      if (_savedWikis.isEmpty) {
        return _SearchHint(
          icon: Icons.menu_book,
          title: context.tr('Search the wikis'),
          body:
              'WikiFur, MLP, Equestripedia, Therian, Bronies, Fanlore, '
              'Wikipedia, the Gallery source wikis (e621 and '
              'Philomena tag descriptions), Urban Dictionary, '
              'getfursu.it creators and '
              'your own added wikis — type a query above to search.',
        );
      }
      return ListView(
        padding: LimitedWidthLayout.of(
          context,
        ).padding.add(defaultActionListPadding),
        children: [
          _savedSection(),
          _SearchHint(
            icon: Icons.menu_book,
            title: context.tr('Search the wikis'),
            body:
                'WikiFur, MLP, Equestripedia, Therian, Bronies, Fanlore, '
                'Wikipedia, the Gallery source wikis (e621 and '
                'Philomena tag descriptions), Urban Dictionary, '
                'getfursu.it creators and '
                'your own added wikis — type a query above to search.',
          ),
        ],
      );
    }
    if (_loading && _results.isEmpty && _errors.isEmpty) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_error != null) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Text(_error!),
      );
    }
    if (_results.isEmpty && _errors.isEmpty) {
      return ListView(
        padding: LimitedWidthLayout.of(
          context,
        ).padding.add(defaultActionListPadding),
        children: [
          if (_savedWikis.isNotEmpty) _savedSection(),
          _SearchHint(
            icon: Icons.search_off,
            title: context.tr('No matches'),
            body: 'No wiki article matches "$_searchedQuery".',
          ),
        ],
      );
    }
    return ListView(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      children: [
        if (_savedWikis.isNotEmpty) _savedSection(),
        FeedCardColumns(
          cards: [
            for (final WikiSearchResult result in _results)
              WikiSearchResultCard(
                key: ValueKey(result.url),
                result: result,
                wikiClient: _client,
              ),
          ],
        ),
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
      ],
    );
  }

  /// The Saved section at the top: the downloaded wiki
  /// articles, opening in the reader from their stored blocks
  /// (offline — no fetch).
  Widget _savedSection() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr('Saved'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          FeedCardColumns(
            cards: [
              for (final FeedMark mark in _savedWikis)
                FeedMarkCard(mark: mark),
            ],
          ),
        ],
      ),
    );
  }
}

/// One wiki search result as a Card (design-consistency audit —
/// wikis are Cards, never list rows, in every section): the
/// wiki's name as a chip, the FULL title, and the summary
/// preview (up to 3 lines; Fandom results carry no summary, so
/// no preview there). Tapping opens the article in the in-app
/// wiki reader ([WikiReaderPage]), or calls [onTap] when given
/// (the Lore import dialog picks the result instead of opening
/// it).
class WikiSearchResultCard extends StatelessWidget {
  const WikiSearchResultCard({
    super.key,
    required this.result,
    this.onTap,
    this.wikiClient,
    this.showActions = true,
  });

  final WikiSearchResult result;
  final VoidCallback? onTap;
  final WikiClient? wikiClient;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    return WikiArticleCard(
      title: result.title,
      wikiName: result.wiki.name,
      url: result.url,
      summary: result.summary,
      imageUrl: result.imageUrl,
      sourceKind: switch (result.wiki.kind) {
        WikiSiteKind.e621 => 'e621',
        WikiSiteKind.philomena => 'philomena',
        WikiSiteKind.rule34 => 'rule34',
        WikiSiteKind.urbanDictionary => 'urban-dictionary',
        WikiSiteKind.getFursuit => 'getfursuit',
        WikiSiteKind.mediaWiki => 'mediawiki',
        WikiSiteKind.jsonSource => 'json',
      },
      sourceHost: result.sourceHost ?? result.wiki.sourceHost,
      tag: result.tag ?? result.title,
      examplePostIds: result.examplePostIds,
      showActions: showActions,
      coverInteractive: showActions,
      onTap:
          onTap ??
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => WikiReaderPage.load(
                title: result.title,
                wikiName: result.wiki.name,
                articleUrl: result.url,
                loader: () =>
                    fetchWikiSearchResult(result, wikiClient: wikiClient),
              ),
            ),
          ),
      contentSnapshotLoader: () async {
        final WikiArticle article = await fetchWikiSearchResult(
          result,
          wikiClient: wikiClient,
        );
        return wikiArticleToStoredJson(
          await wikiArticleWithResolvedCover(article),
        );
      },
    );
  }
}

/// The Add / manage wikis dialog (the "Add wiki" chip next to
/// the wiki search chips): lists the user-added wikis with a
/// delete button each, and the add form — name, `api.php` URL
/// and article base URL (any MediaWiki wiki). Returns true when
/// anything changed, so the tab reloads its chips.
class _ManageWikisDialog extends StatefulWidget {
  const _ManageWikisDialog();

  @override
  State<_ManageWikisDialog> createState() => _ManageWikisDialogState();
}

class _ManageWikisDialogState extends State<_ManageWikisDialog> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  final TextEditingController _nameController = TextEditingController();

  final TextEditingController _apiController = TextEditingController();

  final TextEditingController _articleController = TextEditingController();

  late Future<List<CustomWiki>> _wikisFuture = _load();

  bool _changed = false;

  String? _error;

  Future<List<CustomWiki>> _load() => _repository.allCustomWikis();

  @override
  void dispose() {
    _nameController.dispose();
    _apiController.dispose();
    _articleController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final String name = _nameController.text.trim();
    final String apiUrl = _apiController.text.trim();
    final String articleUrl = _articleController.text.trim();
    if (name.isEmpty || apiUrl.isEmpty || articleUrl.isEmpty) {
      setState(() => _error = 'Name, API URL and article URL are all needed.');
      return;
    }
    if (Uri.tryParse(apiUrl)?.hasScheme != true ||
        Uri.tryParse(articleUrl)?.hasScheme != true) {
      setState(() => _error = 'Both URLs need a scheme (https://…).');
      return;
    }
    await _repository.addCustomWiki(
      name: name,
      apiUrl: apiUrl,
      articleUrl: articleUrl,
    );
    if (!mounted) return;
    setState(() {
      _changed = true;
      _error = null;
      _wikisFuture = _load();
      _nameController.clear();
      _apiController.clear();
      _articleController.clear();
    });
  }

  Future<void> _delete(CustomWiki wiki) async {
    await _repository.deleteCustomWiki(wiki.id);
    if (!mounted) return;
    setState(() {
      _changed = true;
      _wikisFuture = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Your wikis')),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FutureBuilder<List<CustomWiki>>(
                future: _wikisFuture,
                builder: (context, snapshot) {
                  final List<CustomWiki> wikis = snapshot.data ?? const [];
                  if (wikis.isEmpty) {
                    return Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(context.tr('No wikis added yet.')),
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final CustomWiki wiki in wikis)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.menu_book),
                          title: Text(wiki.name),
                          subtitle: Text(
                            wiki.apiUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete),
                            tooltip: context.tr('Delete wiki'),
                            onPressed: () => _delete(wiki),
                          ),
                        ),
                      const Divider(),
                    ],
                  );
                },
              ),
              Text(
                context.tr('Add a wiki'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: context.tr('My Wiki'),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _apiController,
                decoration: const InputDecoration(
                  labelText: 'API URL',
                  hintText: 'https://example.com/w/api.php',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _articleController,
                decoration: const InputDecoration(
                  labelText: 'Article URL',
                  hintText: 'https://example.com/wiki/',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add wiki')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_changed),
          child: Text(context.tr('Done')),
        ),
      ],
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
