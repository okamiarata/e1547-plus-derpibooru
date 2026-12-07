import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The Pools page for a Bluesky identity: Bluesky has no pools,
/// so this page lists custom feeds instead — the counterpart of
/// Twitter lists.
///
/// Signed in, the account's saved/pinned custom feeds come first
/// (`app.bsky.actor.getPreferences`); guests have no saved feeds,
/// so the page says so honestly and shows popular custom feeds
/// instead. The search box searches popular feeds by name either
/// way. Tapping a feed opens it (`feed:<at-uri>` search, grid).
class BlueskyFeedsPage extends StatefulWidget {
  const BlueskyFeedsPage({super.key});

  @override
  State<BlueskyFeedsPage> createState() => _BlueskyFeedsPageState();
}

class _BlueskyFeedsPageState extends State<BlueskyFeedsPage> {
  final TextEditingController _searchController = TextEditingController();
  List<BlueskyFeedGenerator> _saved = const [];
  List<BlueskyFeedGenerator> _popular = const [];
  String? _cursor;
  String? _query;
  bool _signedIn = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  BlueskyApiClient get _api {
    final Client client = context.read<Client>();
    return BlueskyApiClient(dio: client.dio, store: client.blueskySession);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _loadMoreError = null;
    });
    try {
      final BlueskyApiClient api = _api;
      _signedIn = api.hasSession;
      final List<BlueskyFeedGenerator> saved = _signedIn
          ? await api.savedFeedGenerators()
          : const [];
      final ({List<BlueskyFeedGenerator> feeds, String? cursor}) popular =
          await api.popularFeedGenerators(query: _query);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _popular = popular.feeds;
        _cursor = popular.cursor;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  Future<void> _search() async {
    final String query = _searchController.text.trim();
    _query = query.isEmpty ? null : query;
    await _load();
  }

  Future<void> _loadMore() async {
    final String? cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final ({List<BlueskyFeedGenerator> feeds, String? cursor}) popular =
          await _api.popularFeedGenerators(query: _query, cursor: cursor);
      if (!mounted) return;
      setState(() {
        final Set<String> seen = _popular.map((feed) => feed.uri).toSet();
        _popular = [
          ..._popular,
          ...popular.feeds.where((feed) => seen.add(feed.uri)),
        ];
        _cursor = popular.cursor;
        _loadingMore = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loadMoreError = e;
        _loadingMore = false;
      });
    }
  }

  void _openFeed(BlueskyFeedGenerator feed) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            PostsPage(params: PostParams(tags: 'feed:${feed.uri}')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Object? error = _error;
    final bool searching = _query != null;
    return Column(
      children: [
        Padding(
          padding: defaultListPadding.copyWith(bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Search custom feeds, e.g. furry art',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward),
                    tooltip: 'Search',
                    onPressed: _search,
                  ),
                ),
              ),
              Text(
                _signedIn
                    ? 'Bluesky has no pools, so this page shows '
                          'custom feeds instead: your saved feeds '
                          'first, then popular ones. Tap a feed to '
                          'open it.'
                    : 'Bluesky has no pools, so this page shows '
                          'custom feeds instead. Saved feeds need '
                          'sign-in (app password), so as a guest '
                          'you see popular feeds; tap one to open '
                          'it.',
                style: TextStyle(fontSize: 12, color: dimTextColor(context)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : error != null && _saved.isEmpty && _popular.isEmpty
              ? IconMessage(
                  title: Text(
                    'Failed to load feeds: $error',
                    textAlign: TextAlign.center,
                  ),
                  icon: const Icon(Icons.error_outline),
                  action: FilledButton(
                    onPressed: _load,
                    child: const Text('Try again'),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: defaultActionListPadding,
                    children: [
                      if (_signedIn && !searching) ...[
                        const ListTile(
                          title: Text(
                            'Your saved feeds',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        if (_saved.isEmpty)
                          const ListTile(
                            leading: Icon(Icons.rss_feed),
                            title: Text('No saved custom feeds yet'),
                            subtitle: Text(
                              'Save a feed on Bluesky and it will '
                              'appear here. Popular feeds are below.',
                            ),
                          )
                        else
                          for (final BlueskyFeedGenerator feed in _saved)
                            BlueskyFeedTile(
                              feed: feed,
                              onPressed: () => _openFeed(feed),
                            ),
                      ],
                      ListTile(
                        title: Text(
                          searching
                              ? 'Feeds matching "$_query"'
                              : 'Popular feeds',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (_popular.isEmpty)
                        ListTile(
                          leading: const Icon(Icons.rss_feed),
                          title: Text(
                            searching
                                ? 'No feeds found for "$_query"'
                                : 'No popular feeds right now',
                          ),
                        )
                      else
                        for (final BlueskyFeedGenerator feed in _popular)
                          BlueskyFeedTile(
                            feed: feed,
                            onPressed: () => _openFeed(feed),
                          ),
                      if (_loadMoreError != null)
                        ListTile(
                          leading: const Icon(Icons.error_outline),
                          title: Text('Failed to load more: $_loadMoreError'),
                          trailing: FilledButton(
                            onPressed: _loadMore,
                            child: const Text('Retry'),
                          ),
                        )
                      else if (_cursor != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: _loadingMore
                                ? const CircularProgressIndicator()
                                : FilledButton(
                                    onPressed: _loadMore,
                                    child: const Text('Load more'),
                                  ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// One custom-feed row: its avatar, name, creator and like count,
/// and its description when it has one. Pinned saved feeds carry
/// a pin icon.
class BlueskyFeedTile extends StatelessWidget {
  const BlueskyFeedTile({super.key, required this.feed, this.onPressed});

  final BlueskyFeedGenerator feed;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final String? avatarUrl = feed.avatarUrl;
    final String creator = feed.creatorHandle == null
        ? 'Unknown creator'
        : 'by @${feed.creatorHandle}';
    final String likes = feed.likeCount == null
        ? ''
        : ' · ${feed.likeCount} likes';
    return ListTile(
      leading: avatarUrl == null
          ? const Icon(Icons.rss_feed)
          : ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                width: 56,
                height: 56,
                child: CachedNetworkImage(
                  imageUrl: avatarUrl,
                  fit: BoxFit.cover,
                  errorWidget: defaultErrorBuilder,
                  cacheManager: context.read<BaseCacheManager>(),
                ),
              ),
            ),
      title: Text(feed.displayName),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$creator$likes',
            style: TextStyle(fontSize: 12, color: dimTextColor(context)),
          ),
          if (feed.description != null)
            Text(
              feed.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
      trailing: feed.pinned ? const Icon(Icons.push_pin, size: 18) : null,
      onTap: onPressed,
    );
  }
}
