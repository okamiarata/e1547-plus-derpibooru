import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Icon for a feed item kind: what "multimedia" looks like in
/// the list. Articles get a text icon, videos a play icon,
/// audio/podcasts a music icon.
IconData feedItemKindIcon(FeedItemKind kind) => switch (kind) {
  FeedItemKind.article => Icons.article,
  FeedItemKind.video => Icons.play_circle_outline,
  FeedItemKind.audio => Icons.music_note,
};

/// One feed's fetch outcome: its items, or the readable error
/// when the fetch failed (shown as a card, never a crash — one
/// dead feed must not hide the others).
class _FeedLoad {
  const _FeedLoad({required this.feed, this.items = const [], this.error});

  final FeedSubscription feed;

  final List<FeedItem> items;

  final String? error;
}

class _FeedsData {
  const _FeedsData({required this.feeds, required this.loads});

  final List<FeedSubscription> feeds;

  final List<_FeedLoad> loads;
}

/// The feeds-mode Home and the `/feeds` page: the aggregated
/// items of the subscribed feeds, grouped by feed, newest first
/// inside each group.
///
/// Feeds are fetched live on open and on manual refresh only —
/// there is no background refresh (see FEEDS.md). Tapping an
/// item opens the in-app reader ([FeedReaderPage]) instead of
/// the browser. [manage] controls the manage-feeds button:
/// the `/feeds` route shows it, the Home route does not (Home is
/// the reading view; managing lives on the Feeds page).
/// [initialCategory] pre-filters the page to one category — the
/// drawer category entries (`/feeds/news` and friends) open the
/// page this way, while the plain `/feeds` entry shows all.
class FeedsPage extends StatefulWidget {
  const FeedsPage({
    super.key,
    this.manage = true,
    this.client,
    this.initialCategory,
    this.readerContentBuilder,
  });

  final bool manage;

  /// Test seam: a client answering with fixtures instead of the
  /// network. Production passes nothing and gets a real client.
  final FeedClient? client;

  final FeedCategory? initialCategory;

  /// Test seam: builds the reader's content area instead of the
  /// platform WebView. Forwarded to [FeedReaderPage].
  final Widget Function(BuildContext context, FeedItem item)?
  readerContentBuilder;

  @override
  State<FeedsPage> createState() => _FeedsPageState();
}

class _FeedsPageState extends State<FeedsPage> {
  late final FeedRepository _repository = FeedRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final FeedClient _client = widget.client ?? FeedClient();

  late Future<_FeedsData> _dataFuture = _load();

  FeedCategory? _filter;

  Future<_FeedsData> _load() async {
    final List<FeedSubscription> feeds = await _repository.all();
    final List<_FeedLoad> loads = await Future.wait(
      feeds.map((feed) async {
        try {
          final FeedParseResult result = await _client.fetchFeed(feed.url);
          // Keep the stored title in sync with the feed's own
          // title: a feed that renames itself renames its group
          // header, without touching the URL or category.
          final String? fetchedTitle = result.title?.trim();
          if (fetchedTitle != null &&
              fetchedTitle.isNotEmpty &&
              fetchedTitle != feed.title) {
            await _repository.update(feed.copyWith(title: fetchedTitle));
          }
          return _FeedLoad(feed: feed, items: result.items);
        } on FeedParseException catch (error) {
          return _FeedLoad(feed: feed, error: error.message);
        }
      }),
    );
    return _FeedsData(feeds: feeds, loads: loads);
  }

  @override
  void initState() {
    super.initState();
    _filter = widget.initialCategory;
    FeedRepository.version.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The drawer entry for this page: the category routes all
    // build FeedsPage, so the type lookup in setDrawerSelection
    // cannot tell them apart — select by route path instead
    // (the plain /feeds entry, /feeds/news, ...). Only the
    // first route on the stack owns the selection.
    final ModalRoute<Object?>? route = ModalRoute.of(context);
    final String? path = route?.settings.name;
    if (route != null && route.isFirst && path != null) {
      context.read<RouterDrawerController?>()?.setDrawerSelectionPath(path);
    }
  }

  @override
  void dispose() {
    FeedRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // Block body: the arrow form `() => _dataFuture = _load()`
    // returns the Future, and setState asserts its callback
    // does not return one (thrown whenever a feed update
    // notifies the repository version listener).
    setState(() {
      _dataFuture = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Feeds'),
          actions: [
            ValueListenableBuilder<FeedLayout>(
              valueListenable: context.watch<Settings>().feedLayout,
              builder: (context, layout, _) => IconButton(
                icon: Icon(
                  layout == FeedLayout.list ? Icons.grid_view : Icons.list,
                ),
                tooltip: layout == FeedLayout.list
                    ? 'Show as grid'
                    : 'Show as list',
                onPressed: () => context.read<Settings>().feedLayout.value =
                    layout == FeedLayout.list
                    ? FeedLayout.grid
                    : FeedLayout.list,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh feeds',
              onPressed: _refresh,
            ),
            if (widget.manage)
              IconButton(
                icon: const Icon(Icons.rss_feed),
                tooltip: 'Manage feeds',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const FeedsManagePage(),
                  ),
                ),
              ),
          ],
        ),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: FeedRepository.version,
          builder: (context, _, _) => FutureBuilder<_FeedsData>(
            future: _dataFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the feeds'),
                );
              }
              final _FeedsData data =
                  snapshot.data ?? const _FeedsData(feeds: [], loads: []);
              if (data.feeds.isEmpty) {
                return _emptyState(context);
              }
              final List<_FeedLoad> visible = _filter == null
                  ? data.loads
                  : data.loads
                        .where((load) => load.feed.category == _filter)
                        .toList();
              final List<FeedCategory> present = data.feeds
                  .map((feed) => feed.category)
                  .toSet()
                  .toList();
              return ValueListenableBuilder<FeedLayout>(
                valueListenable: context.watch<Settings>().feedLayout,
                builder: (context, layout, _) => ListView(
                  padding: LimitedWidthLayout.of(
                    context,
                  ).padding.add(defaultActionListPadding),
                  children: [
                    if (present.length > 1) _filterChips(present),
                    for (final _FeedLoad load in visible) ...[
                      _groupHeader(context, load),
                      if (load.error != null)
                        _errorCard(load)
                      else if (load.items.isEmpty)
                        const Card(
                          child: ListTile(
                            leading: Icon(Icons.inbox),
                            title: Text('No items yet'),
                            subtitle: Text(
                              'This feed published nothing the app could read.',
                            ),
                          ),
                        )
                      else if (layout == FeedLayout.grid)
                        _itemGrid(load.items)
                      else
                        for (final FeedItem item in load.items) _itemCard(item),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.rss_feed, size: 48),
            const SizedBox(height: 16),
            const Text(
              'No feeds yet',
              style: TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Subscribe to a news site, a YouTube channel, a '
              'podcast or any RSS, Atom or JSON feed — a feed URL '
              'from RSS-Bridge (rss-bridge.org) works too. New '
              'items from your feeds will show up here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (context) => const FeedsManagePage(),
                ),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add a feed'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChips(List<FeedCategory> present) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: _filter == null,
            onSelected: (_) => setState(() => _filter = null),
          ),
          for (final FeedCategory category in FeedCategory.values)
            if (present.contains(category))
              ChoiceChip(
                label: Text(category.label),
                selected: _filter == category,
                onSelected: (_) => setState(() => _filter = category),
              ),
        ],
      ),
    );
  }

  Widget _groupHeader(BuildContext context, _FeedLoad load) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              load.feed.displayTitle,
              style: Theme.of(context).textTheme.titleMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            load.error != null
                ? 'failed'
                : '${load.items.length} item${load.items.length == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(width: 8),
          Text(
            load.feed.category.label,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _errorCard(_FeedLoad load) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.warning_amber),
        title: Text('Could not load ${load.feed.displayTitle}'),
        subtitle: Text(load.error ?? 'Unknown error'),
        trailing: IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Retry',
          onPressed: _refresh,
        ),
      ),
    );
  }

  void _openReader(BuildContext context, FeedItem item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => FeedReaderPage(
          item: item,
          contentBuilder: widget.readerContentBuilder,
        ),
      ),
    );
  }

  /// One feed's items as a grid of cards (the grid layout): the
  /// item image on top when the feed provides one, else the kind
  /// icon — never a broken tile — with the title and date below.
  Widget _itemGrid(List<FeedItem> items) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 240,
        mainAxisExtent: 250,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => _gridCard(items[index]),
    );
  }

  Widget _gridCard(FeedItem item) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openReader(context, item),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: item.imageUrl != null
                  ? CachedNetworkImage(
                      imageUrl: item.imageUrl!,
                      fit: BoxFit.cover,
                      cacheManager: context.read<BaseCacheManager>(),
                      placeholder: (context, url) => _gridIcon(item),
                      errorWidget: (context, url, error) => _gridIcon(item),
                    )
                  : _gridIcon(item),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (item.published != null)
                        DateFormatting.named(item.published!),
                      item.kind.label,
                    ].join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _gridIcon(FeedItem item) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Icon(feedItemKindIcon(item.kind), size: 40),
  );

  Widget _itemCard(FeedItem item) {
    return Card(
      child: ListTile(
        leading: Icon(feedItemKindIcon(item.kind)),
        title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (item.published != null) DateFormatting.named(item.published!),
            item.kind.label,
            if (item.summary != null) item.summary!,
          ].join(' • '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: () => _openReader(context, item),
      ),
    );
  }
}

/// The manage view: the subscribed feeds with add / remove.
/// Adding fetches the feed once to prove the URL works and to
/// take the feed's own title; a bad URL or a feed that cannot be
/// read is rejected with its error instead of being saved.
class FeedsManagePage extends StatefulWidget {
  const FeedsManagePage({super.key, this.client});

  /// Test seam, like [FeedsPage.client].
  final FeedClient? client;

  @override
  State<FeedsManagePage> createState() => _FeedsManagePageState();
}

class _FeedsManagePageState extends State<FeedsManagePage> {
  late final FeedRepository _repository = FeedRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final FeedClient _client = widget.client ?? FeedClient();

  late Future<List<FeedSubscription>> _feedsFuture = _repository.all();

  @override
  void initState() {
    super.initState();
    FeedRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    FeedRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _feedsFuture = _repository.all());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Manage feeds'),
          actions: [
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'Add a feed',
              onPressed: _showAddDialog,
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: FeedRepository.version,
          builder: (context, _, _) => FutureBuilder<List<FeedSubscription>>(
            future: _feedsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the feeds'),
                );
              }
              final List<FeedSubscription> feeds = snapshot.data ?? const [];
              if (feeds.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.rss_feed, size: 48),
                        const SizedBox(height: 16),
                        const Text(
                          'No feeds yet',
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Add an RSS, Atom or JSON feed URL — a furry news '
                          'site, a YouTube channel feed, a podcast '
                          'feed. A YouTube channel page URL works too: '
                          'paste the channel link and the app builds '
                          'the feed URL from it. An RSS-Bridge URL (a '
                          'bridge feed from rss-bridge.org) works like '
                          'any other feed URL.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _showAddDialog,
                          icon: const Icon(Icons.add),
                          label: const Text('Add a feed'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  for (final FeedSubscription feed in feeds)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.rss_feed),
                        title: Text(feed.displayTitle),
                        subtitle: Text(
                          '${feed.category.label} • ${feed.url}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete),
                          tooltip: 'Remove feed',
                          onPressed: () async {
                            await _repository.delete(feed.id!);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Removed ${feed.displayTitle}'),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showAddDialog() async {
    final TextEditingController urlController = TextEditingController();
    FeedCategory category = FeedCategory.general;
    String? error;
    bool busy = false;
    final bool? added = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add a feed'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                decoration: const InputDecoration(
                  labelText: 'Feed URL',
                  hintText: 'https://www.flayrah.com/rss.xml',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                autofocus: true,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<FeedCategory>(
                initialValue: category,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: FeedCategory.values
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(value.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() => category = value);
                  }
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      String url = urlController.text.trim();
                      if (url.isEmpty) {
                        setDialogState(() => error = 'Enter a feed URL.');
                        return;
                      }
                      if (!url.startsWith('http://') &&
                          !url.startsWith('https://')) {
                        url = 'https://$url';
                      }
                      // A YouTube channel or playlist page URL
                      // becomes its feed URL; anything else is
                      // used as-is.
                      url = youTubeFeedUrlFrom(url) ?? url;
                      setDialogState(() {
                        error = null;
                        busy = true;
                      });
                      if (await _repository.hasUrl(url)) {
                        setDialogState(() {
                          busy = false;
                          error = 'That feed is already subscribed.';
                        });
                        return;
                      }
                      try {
                        final FeedParseResult result = await _client.fetchFeed(
                          url,
                        );
                        final String? title = result.title?.trim();
                        await _repository.insert(
                          FeedSubscription(
                            url: url,
                            title: title != null && title.isNotEmpty
                                ? title
                                : null,
                            category: category,
                          ),
                        );
                        if (context.mounted) {
                          Navigator.of(context).pop(true);
                        }
                      } on FeedParseException catch (parseError) {
                        setDialogState(() {
                          busy = false;
                          error = parseError.message;
                        });
                      }
                    },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    urlController.dispose();
    if (added == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Feed added')));
    }
  }
}
