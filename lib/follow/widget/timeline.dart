import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class FollowsTimelinePage extends StatelessWidget {
  const FollowsTimelinePage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    // FurAffinity has no followed tags: its Timeline is watched
    // submissions (the Gallery home is global Recent Submissions).
    if (isFurAffinityHost(client.identity.host)) {
      return RouterDrawerEntry<FollowsTimelinePage>(
        child: FilterControllerProvider(
          create: (_) => PostFilter(client),
          keys: (_) => [client],
          child: AdaptiveScaffold(
            appBar: DefaultAppBar(
              title: Text(context.tr('Timeline')),
              actions: [ContextDrawerButton()],
            ),
            drawer: routerDrawerFor(context),
            body: LimitedWidthLayout(
              child: ListenableBuilder(
                listenable: context.watch<Settings>().tileSize,
                builder: (context, child) => TileLayout(
                  tileSize: context.watch<Settings>().tileSize.value,
                  child: const FurAffinityWatchedTimeline(),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Bluesky/Twitter/Reddit Timelines are the source's own
    // followed/recent stream (text posts included, no
    // placeholder image), not followed tags.
    if (isBlueskyHost(client.identity.host) ||
        isTwitterHost(client.identity.host) ||
        isRedditHost(client.identity.host)) {
      return RouterDrawerEntry<FollowsTimelinePage>(
        child: FilterControllerProvider(
          create: (_) => PostFilter(client),
          keys: (_) => [client],
          child: AdaptiveScaffold(
            appBar: DefaultAppBar(
              title: Text(context.tr('Timeline')),
              actions: [ContextDrawerButton()],
            ),
            drawer: routerDrawerFor(context),
            body: LimitedWidthLayout(
              child: ListenableBuilder(
                listenable: context.watch<Settings>().tileSize,
                builder: (context, child) => TileLayout(
                  tileSize: context.watch<Settings>().tileSize.value,
                  child: const SourceTimelinePostList(),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return RouterDrawerEntry<FollowsTimelinePage>(
      child: FilterControllerProvider(
        create: (_) => PostFilter(client),
        keys: (_) => [client],
        child: QueryBuilder(
          query: client.follows.useTimelineTags(),
          builder: (context, tagsState) {
            final tags = tagsState.data;
            if (tags == null) {
              return Scaffold(
                appBar: DefaultAppBar(
                  title: Text(context.tr('Timeline')),
                  actions: [ContextDrawerButton()],
                ),
                body: Center(child: HexagonalLoadingIndicator()),
              );
            }
            final followedTags = [
              ...tags[FollowType.update] ?? const <String>[],
              ...tags[FollowType.notify] ?? const <String>[],
            ];
            return AdaptiveScaffold(
              appBar: DefaultAppBar(
                title: Text(context.tr('Timeline')),
                actions: [ContextDrawerButton()],
              ),
              drawer: routerDrawerFor(context),
              endDrawer: ContextDrawer(
                title: Text(context.tr('Timeline')),
                children: [FollowEditingTile(), Divider(), DrawerDenySwitch()],
              ),
              body: LimitedWidthLayout(
                child: ListenableBuilder(
                  listenable: context.watch<Settings>().tileSize,
                  builder: (context, child) => TileLayout(
                    tileSize: context.watch<Settings>().tileSize.value,
                    child: FollowTimelinePostList(tags: followedTags),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class FollowTimelinePostList extends StatelessWidget {
  const FollowTimelinePostList({super.key, required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    if (tags.isEmpty) {
      // No subscriptions on this source yet: say so instead of
      // an unexplained empty Timeline (§224).
      return Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            context.tr(
              'No subscriptions on this source yet. Subscribe to a tag or an artist and their new posts will show up here.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ValueListenableBuilder<bool>(
      valueListenable: nsfwHiddenSwitch,
      builder: (context, _, _) {
        final query = client.posts.useByTags(tags: tags);
        return PagedQueryBuilder(
          query: query,
          getItem: (id) => client.posts.useGet(id: id, vendored: true),
          builder: (context, state) => QueryFilter(
            state: state,
            builder: (context, state) => GalleryTimelinePosts(
              state: state.paging,
              fetchNextPage: query.getNextPage,
              onRefresh: query.invalidate,
            ),
          ),
        );
      },
    );
  }
}

/// Watched submissions: the FurAffinity viewer Timeline, in
/// the same Timeline format as every other source (author,
/// date, title/description, full-width image and actions —
/// Okami 2026-12-13 §223: it showed the Gallery grid instead).
class FurAffinityWatchedTimeline extends StatelessWidget {
  const FurAffinityWatchedTimeline({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final query = client.posts.useFurAffinityWatched();
    return PagedQueryBuilder(
      query: query,
      getItem: (id) => client.posts.useGet(id: id, vendored: true),
      builder: (context, state) => QueryFilter(
        state: state,
        builder: (context, state) => GalleryTimelinePosts(
          state: state.paging,
          fetchNextPage: query.getNextPage,
          onRefresh: query.invalidate,
        ),
      ),
    );
  }
}

/// New Submissions: the feeds-mode Timeline (dedicated build 3,
/// Part 3). The viewer Timeline shows the followed posts of the
/// active source only; this page aggregates the new images of
/// ALL subscribed tags on ALL gallery sources (see
/// [NewSubmissionsSource]), newest first, in a grid — one
/// header above each item with the source's icon in full color
/// and the source name in gray, slightly opaque text (the icon
/// itself is never grayed).
///
/// Tapping a tile opens the in-app gallery detail for that post
/// ([pushResolvedPostDetail] — the post is already fetched, and
/// the detail must not go through the active source's loading
/// page, which would fetch the wrong post on another host).
/// Denied posts are hidden with the active source's filter, like
/// the Timeline ([PostFilter]).
///
/// The Manage Subscriptions button at the top opens
/// [TagSubscriptionsManagePage]: sources expandable, their
/// subscriptions with add/remove and the per-tag add-to-feed
/// toggle. A toggle change refreshes this page through
/// [TagSubscriptionRepository.version].
///
/// Task 12 modes of this same page (no duplicate fetch logic):
/// [activeSourceOnly] is the Gallery-mode New Submissions —
/// the active source's subscriptions only, same grid.
/// [timeline] is the Feeds Timeline below New Submissions —
/// every source's subscriptions as a text stream
/// ([PostFeedTile], text posts included) instead of the grid,
/// each item headed by its source icon + name in dark gray,
/// with the same Manage Subscriptions button. The only
/// difference between the Gallery and Feeds variants is the
/// source scope (and grid vs text stream).

class NewSubmissionsPage extends StatefulWidget {
  const NewSubmissionsPage({
    super.key,
    this.source,
    this.activeSourceOnly = false,
    this.timeline = false,
    this.favourites = false,
    this.multimediaFavourites = false,
    this.multimediaNewSubmissions = false,
    this.multimediaTimeline = false,
    this.scopedIdentityId,
    this.comicsTimeline = false,
    this.activeIdentityId,
  });

  /// Test seam: the source answering instead of the live post
  /// clients. Production passes nothing and the page builds a
  /// real one from the stored identities.
  final NewSubmissionsSource? source;

  /// Gallery mode (task 12): only the active source's
  /// subscribed tags, instead of every source's.
  final bool activeSourceOnly;

  /// Feeds Timeline mode (task 12): text stream of every
  /// source's subscriptions instead of the image grid.
  final bool timeline;

  /// Gallery Favourites & Bookmarks (§227/§327, below New
  /// Comics in Feeds): segmented Favourites / Bookmarks, one
  /// full-width grid at a time, both across every Gallery
  /// source — favourites are synced likes, bookmarks are
  /// the local §323 saves.
  final bool favourites;

  /// §369 Multimedia Gallery Favourites: synced likes from
  /// compatible Gallery sources, only music/video, with
  /// Music/Video buttons. Session, NSFW and prohibited
  /// rules match Gallery Favourites; tiles can play, import
  /// to Playlist or save to Watch Later.
  final bool multimediaFavourites;

  bool get _anyFavourites => favourites || multimediaFavourites;

  /// §369 Multimedia New Submissions / Timeline: the
  /// Gallery/Feeds subscription logic, filtered to
  /// music/video only, Music/Video buttons, same session,
  /// NSFW and prohibited rules.
  final bool multimediaNewSubmissions;
  final bool multimediaTimeline;

  /// §370: one Gallery account's audio/video (Streaming
  /// source tile), reusing its stored session.
  final int? scopedIdentityId;

  bool get _multimediaMedia =>
      multimediaFavourites || multimediaNewSubmissions || multimediaTimeline;
  bool get _timelineLayout => timeline || multimediaTimeline;

  /// §230 Comics Timeline (Feeds): the posts of the
  /// subscribed pools/comics behind New Comics, as a
  /// Timeline stream instead of the deduped pool grid.
  final bool comicsTimeline;

  /// The active identity for [activeSourceOnly]; production
  /// reads it from the active client, tests pass it directly.
  final int? activeIdentityId;

  String get title => multimediaTimeline
      ? 'Timeline'
      : multimediaFavourites
      ? 'Gallery Favourites & Bookmarks'
      : favourites
      ? 'Gallery Favourites & Bookmarks'
      : comicsTimeline
      ? 'Comics Timeline'
      : timeline
      ? 'Timeline'
      : 'New Submissions';

  @override
  State<NewSubmissionsPage> createState() => _NewSubmissionsPageState();
}

class _NewSubmissionsPageState extends State<NewSubmissionsPage> {
  late final TagSubscriptionRepository _tagRepository =
      TagSubscriptionRepository(database: context.read<AppStorage>().sqlite);

  late final NewSubmissionsSource _source =
      widget.source ??
      NewSubmissionsSource(
        storage: context.read<AppStorage>(),
        subscriptions: _tagRepository,
        identities: IdentityRepository(context.read<AppStorage>().sqlite),
        activeClient: _maybeClient(context),
      );

  /// The source is owned by this page unless the test injected
  /// one — only the owned one is disposed here.
  bool get _ownsSource => widget.source == null;

  /// The active client, or null when the tree provides none
  /// (a bare test context) — the page still loads, through
  /// throwaway clients only, without the denylist filter.
  static Client? _maybeClient(BuildContext context) {
    try {
      return context.read<Client>();
    } on Object catch (_) {
      return null;
    }
  }

  /// The identity [NewSubmissionsPage.activeSourceOnly]
  /// narrows to, or null in the all-sources modes (and when
  /// no client is provided — then nothing can be shown).
  int? get _onlyIdentityId => widget.scopedIdentityId != null
      ? widget.scopedIdentityId
      : !widget.activeSourceOnly
      ? null
      : widget.activeIdentityId ??
            _NewSubmissionsPageState._maybeClient(context)?.identity.id;

  /// §430: Multimedia asks only sources that can hold
  /// audio/video (never E-Hentai/ExHentai, Tailspace &
  /// friends, no error card) — even an explicitly scoped
  /// source must be audio/video compatible.
  bool _includeIdentity(Identity identity) {
    final int? only = _onlyIdentityId;
    if (only != null && identity.id != only) return false;
    if (widget._multimediaMedia) {
      return sourceHasAudioVideoContent(
        identity.host,
        headers: identity.headers,
      );
    }
    return true;
  }

  List<SourcedPost> _posts = [];

  Map<String, String> _errors = {};

  bool _hasSubscriptions = false;

  bool _loading = true;

  bool _loadingMore = false;

  bool _hasMore = false;

  int _page = 0;

  /// §314 Comics Timeline tab: 0 Pools, 1 Parents — the
  /// same segmented split as New Comics, one view at a time
  /// so parents never fill the Pools section.
  int _comicsTab = 0;

  /// §327 Favourites & Bookmarks tab: 0 Favourites (synced
  /// likes, every Gallery source), 1 Bookmarks (local §323
  /// saves, every Gallery source). One grid at a time.
  int _favTab = 0;

  /// §369: 0 Music, 1 Video.
  int _multimediaTab = 0;

  @override
  void initState() {
    super.initState();
    TagSubscriptionRepository.version.addListener(_refresh);
    if (widget._anyFavourites) LocalPostBookmarks.instance.load();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    TagSubscriptionRepository.version.removeListener(_refresh);
    if (_ownsSource) _source.dispose();
    super.dispose();
  }

  /// Reloads page 1 (and whether any tag is subscribed at all):
  /// pull-to-refresh, a toggle change, or a subscription
  /// add/remove behind this page.
  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _page = 0;
    });
    try {
      final int? onlyIdentityId = _onlyIdentityId;
      final bool hasSubscriptions = widget._anyFavourites
          ? await _source.hasFavouriteAccounts()
          : (await _tagRepository.all()).any(
              (s) => onlyIdentityId == null || s.identityId == onlyIdentityId,
            );
      if (mounted) setState(() => _hasSubscriptions = hasSubscriptions);
      // §153: paint each source as it lands; a hung source
      // times out into its error card instead of holding the
      // spinner over everything.
      final NewSubmissionsLoad load = widget._anyFavourites
          ? await _source.fetchFavouritesPage(
              1,
              includeIdentity: _includeIdentity,
              onPartial: (partial) {
                if (!mounted) return;
                setState(() {
                  _posts = partial.posts;
                  _errors = partial.errors;
                });
              },
            )
          : await _source.fetchPage(
              1,
              onlyIdentityId: onlyIdentityId,
              includeIdentity: _includeIdentity,
              onPartial: (partial) {
                if (!mounted) return;
                setState(() {
                  _posts = partial.posts;
                  _errors = partial.errors;
                });
              },
            );
      if (!mounted) return;
      setState(() {
        _posts = load.posts;
        _errors = load.errors;
        _hasSubscriptions = hasSubscriptions;
        _page = 1;
        _hasMore = load.posts.isNotEmpty;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _errors = {'New Submissions': '$error'});
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Appends the next page of every source, deduped against
  /// what is already shown.
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _errors = const {};
    });
    final NewSubmissionsLoad load;
    try {
      load = widget._anyFavourites
          ? await _source.fetchFavouritesPage(
              _page + 1,
              includeIdentity: _includeIdentity,
            )
          : await _source.fetchPage(
              _page + 1,
              onlyIdentityId: _onlyIdentityId,
              includeIdentity: _includeIdentity,
            );
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _errors = {'New Submissions': '$error'};
        });
      }
      return;
    }
    if (!mounted) return;
    final Set<String> seen = _posts
        .map((item) => '${item.identity.host}:${item.post.id}')
        .toSet();
    setState(() {
      _loadingMore = false;
      _errors = load.errors;
      _page++;
      _hasMore = load.posts.isNotEmpty;
      for (final SourcedPost item in load.posts) {
        if (seen.add('${item.identity.host}:${item.post.id}')) {
          _posts.add(item);
        }
      }
    });
  }

  void _openManage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) =>
            TagSubscriptionsManagePage(onlyIdentityId: _onlyIdentityId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Client? client = _maybeClient(context);
    final Widget page = RouterDrawerEntry<NewSubmissionsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(title: Text(widget.title)),
        drawer: routerDrawerFor(context),
        body: _body(context),
      ),
    );
    // The denylist filter, like the Timeline's: without a
    // client there is no denylist to apply.
    if (client == null) return page;
    return FilterControllerProvider(
      create: (_) => PostFilter(client),
      keys: (_) => [client],
      child: page,
    );
  }

  Widget _body(BuildContext context) {
    if (_loading &&
        _posts.isEmpty &&
        _errors.isEmpty &&
        !(widget._anyFavourites && _favTab == 1)) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    return TileLayout(
      child: Builder(
        builder: (context) {
          // Denied posts hide, like the Timeline — the filter
          // is the active source's, applied to every source's
          // posts (a denied tag means the same everywhere).
          final PostFilter? filter = context.watch<PostFilter?>();
          final List<SourcedPost> allowed = filter == null
              ? _posts
              : _posts.where((item) => filter.allows(item.post)).toList();
          // Timeline: text-only posts only from the text
          // sources (Bluesky/Reddit/Telegram/Twitter) — a
          // writing post from an image source stays in its
          // reading sections, not as a blank stream item.
          final List<SourcedPost> visible = widget.comicsTimeline
              ? allowed
                    .where((item) => comicKeyForPost(item.post) != null)
                    .toList()
              : widget._multimediaMedia
              ? allowed
                    .where(
                      (item) =>
                          (item.post.type == PostType.audio ||
                              item.post.type == PostType.video) &&
                          !postIsProhibited(
                            host: item.identity.host,
                            post: item.post,
                          ) &&
                          (!nsfwHiddenSwitch.value ||
                              item.post.rating == Rating.s),
                    )
                    .toList()
              : widget.timeline
              ? allowed
                    .where(
                      (item) =>
                          feedsTimelineShowsPost(item.post, item.identity.host),
                    )
                    .toList()
              : widget._anyFavourites && nsfwHiddenSwitch.value
              ? allowed.where((item) => item.post.rating == Rating.s).toList()
              : allowed;
          final List<SourcedPost> multimediaVisible = widget._multimediaMedia
              ? visible
                    .where(
                      (item) =>
                          !postIsProhibited(
                            host: item.identity.host,
                            post: item.post,
                          ) &&
                          (_multimediaTab == 0
                              ? item.post.type == PostType.audio
                              : item.post.type == PostType.video),
                    )
                    .toList()
              : visible;
          final int multimediaMusicCount = widget._multimediaMedia
              ? visible
                    .where(
                      (item) =>
                          item.post.type == PostType.audio &&
                          !postIsProhibited(
                            host: item.identity.host,
                            post: item.post,
                          ),
                    )
                    .length
              : 0;
          final int multimediaVideoCount = widget._multimediaMedia
              ? visible
                    .where(
                      (item) =>
                          item.post.type == PostType.video &&
                          !postIsProhibited(
                            host: item.identity.host,
                            post: item.post,
                          ),
                    )
                    .length
              : 0;
          final split = widget.comicsTimeline
              ? comicsTimelineSplit(visible)
              : null;
          final selectedGroups = split == null
              ? const <({SourcedPost item, String key, int newPages})>[]
              : _comicsTab == 0
              ? split.pools
              : split.parents;
          final Widget content = PullToRefresh(
            onRefresh: _refresh,
            child: CustomScrollView(
              primary: true,
              slivers: [
                // The top button is redundant while the empty
                // state shows its own — it only renders once a
                // subscription exists.
                if (_loading)
                  const SliverToBoxAdapter(child: LinearProgressIndicator()),
                if (_hasSubscriptions && !widget._anyFavourites)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: FilledButton.tonalIcon(
                        onPressed: _openManage,
                        icon: const Icon(Icons.manage_accounts),
                        label: Text(context.tr('Manage Subscriptions')),
                      ),
                    ),
                  ),
                if (widget.comicsTimeline && _hasSubscriptions)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: SegmentedButton<int>(
                        segments: [
                          ButtonSegment(
                            value: 0,
                            label: SegmentCountLabel(
                              'Pools',
                              split!.pools.length,
                            ),
                            icon: const Icon(Icons.auto_stories),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: SegmentCountLabel(
                              'Parents',
                              split.parents.length,
                            ),
                            icon: const Icon(Icons.account_tree),
                          ),
                        ],
                        selected: {_comicsTab},
                        onSelectionChanged: (selection) =>
                            setState(() => _comicsTab = selection.first),
                      ),
                    ),
                  ),
                for (final MapEntry<String, String> error in _errors.entries)
                  SliverToBoxAdapter(child: _errorCard(error)),
                if (!_hasSubscriptions)
                  SliverToBoxAdapter(child: _emptySubscriptions(context))
                else if ((widget.comicsTimeline
                        ? selectedGroups.isEmpty
                        : multimediaVisible.isEmpty) &&
                    _errors.isEmpty)
                  SliverToBoxAdapter(
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.inbox),
                        title: Text(
                          widget._anyFavourites
                              ? 'No favourites yet'
                              : widget.comicsTimeline
                              ? _comicsTab == 0
                                    ? 'No pools yet'
                                    : 'No parents yet'
                              : widget.timeline
                              ? 'No timeline posts'
                              : 'No new submissions',
                        ),
                        subtitle: Text(
                          widget.multimediaFavourites
                              ? 'Music and video you like on compatible '
                                    'Gallery sources will show up here.'
                              : widget.favourites
                              ? 'Posts you like on any Gallery source '
                                    'will show up here.'
                              : widget.comicsTimeline
                              ? _comicsTab == 0
                                    ? 'New pages of your subscribed pools '
                                          'and comics will show up here.'
                                    : 'New pages of parent/children '
                                          'comics will show up here.'
                              : widget.timeline
                              ? 'None of your subscribed tags has new '
                                    'posts yet.'
                              : 'None of your subscribed tags has new '
                                    'images yet.',
                        ),
                      ),
                    ),
                  )
                else if (widget.comicsTimeline && widget.activeSourceOnly)
                  // §314 Gallery Comics Timeline: grid like
                  // Gallery New Comics, Pools/Parents split.
                  SliverPadding(
                    padding: defaultActionListPadding,
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: TileLayout.of(context).crossAxisCount,
                        childAspectRatio:
                            1 / TileLayout.of(context).tileHeightFactor,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                      ),
                      delegate: SliverChildBuilderDelegate((context, index) {
                        final group = selectedGroups[index];
                        return _ComicGroupGridTile(
                          item: group.item,
                          poolKey: group.key,
                          newPages: group.newPages,
                        );
                      }, childCount: selectedGroups.length),
                    ),
                  )
                else if (widget.comicsTimeline)
                  // §233/§314 Feeds Comics Timeline: Cards, one
                  // entry per pool/comic (Pools tab) or per
                  // parent/children comic (Parents tab), newest
                  // page as cover, tap opens the pool/parent.
                  SliverPadding(
                    padding: defaultActionListPadding,
                    sliver: SliverList.builder(
                      itemCount: selectedGroups.length,
                      itemBuilder: (context, index) {
                        final group = selectedGroups[index];
                        return _PoolTimelineTile(
                          item: group.item,
                          poolKey: group.key,
                          newPages: group.newPages,
                          showSource: true,
                        );
                      },
                    ),
                  )
                else if (widget._timelineLayout)
                  SliverPadding(
                    padding: defaultActionListPadding,
                    sliver: SliverList.builder(
                      itemCount: multimediaVisible.length,
                      itemBuilder: (context, index) => _FeedsTimelineTile(
                        item: multimediaVisible[index],
                        multimediaActions: widget.multimediaTimeline,
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: defaultActionListPadding,
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: TileLayout.of(context).crossAxisCount,
                        childAspectRatio:
                            1 / TileLayout.of(context).tileHeightFactor,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _NewSubmissionTile(
                          item: multimediaVisible[index],
                          multimediaActions: widget._multimediaMedia,
                        ),
                        childCount: multimediaVisible.length,
                      ),
                    ),
                  ),
                if (_hasMore)
                  SliverToBoxAdapter(
                    child: AutoLoadMoreFooter(
                      onLoadMore: _loadMore,
                      loading: _loadingMore,
                      error: _errors.isEmpty ? null : _errors.values.first,
                    ),
                  )
                else if (multimediaVisible.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: Text(context.tr('No more posts'))),
                    ),
                  ),
              ],
            ),
          );
          if (widget._multimediaMedia) {
            // §384: Multimedia Gallery Favourites is the
            // exact Feeds Gallery Favourites & Bookmarks
            // page filtered to audio/video — same
            // Favourites/Bookmarks segmented buttons and
            // counts, same local bookmarks grid, plus the
            // Music/Video split. Favourites are only real
            // synced likes, bookmarks only local saves;
            // neither mixes in recent posts.
            final Widget mediaContent = Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 0,
                        label: SegmentCountLabel('Music', multimediaMusicCount),
                        icon: const Icon(Icons.music_note),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: SegmentCountLabel('Video', multimediaVideoCount),
                        icon: const Icon(Icons.play_circle_outline),
                      ),
                    ],
                    selected: {_multimediaTab},
                    onSelectionChanged: (selection) =>
                        setState(() => _multimediaTab = selection.first),
                  ),
                ),
                Expanded(
                  child: widget.multimediaFavourites && _favTab == 1
                      ? FollowsBookmarkPage(
                          embeddedAllSources: true,
                          multimediaTab: _multimediaTab,
                        )
                      : content,
                ),
              ],
            );
            if (!widget.multimediaFavourites) return mediaContent;
            return ValueListenableBuilder<int>(
              valueListenable: LocalPostBookmarks.instance.version,
              builder: (context, _, _) => ValueListenableBuilder<bool>(
                valueListenable: context.watch<Settings>().hideNsfwPublished,
                builder: (context, nsfwHidden, _) {
                  final int bookmarkCount = LocalPostBookmarks.instance
                      .records(nsfwHidden: nsfwHidden)
                      .where(
                        (record) =>
                            (record.post.type == PostType.audio ||
                                record.post.type == PostType.video) &&
                            !postIsProhibited(
                              host: record.host,
                              post: record.post,
                            ),
                      )
                      .length;
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: SegmentedButton<int>(
                          segments: [
                            ButtonSegment(
                              value: 0,
                              label: SegmentCountLabel(
                                'Favourites',
                                visible.length,
                              ),
                              icon: const Icon(Icons.favorite),
                            ),
                            ButtonSegment(
                              value: 1,
                              label: SegmentCountLabel(
                                'Bookmarks',
                                bookmarkCount,
                              ),
                              icon: const Icon(Icons.bookmark),
                            ),
                          ],
                          selected: {_favTab},
                          onSelectionChanged: (selection) =>
                              setState(() => _favTab = selection.first),
                        ),
                      ),
                      Expanded(child: mediaContent),
                    ],
                  );
                },
              ),
            );
          }
          if (!widget.favourites) return content;
          // §327: segmented Favourites / Bookmarks above one
          // full-width grid; counts after the NSFW filter.
          return ValueListenableBuilder<int>(
            valueListenable: LocalPostBookmarks.instance.version,
            builder: (context, _, _) => ValueListenableBuilder<bool>(
              valueListenable: context.watch<Settings>().hideNsfwPublished,
              builder: (context, nsfwHidden, _) {
                final int bookmarkCount = LocalPostBookmarks.instance
                    .records(nsfwHidden: nsfwHidden)
                    .length;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: SegmentedButton<int>(
                        segments: [
                          ButtonSegment(
                            value: 0,
                            label: SegmentCountLabel(
                              'Favourites',
                              visible.length,
                            ),
                            icon: const Icon(Icons.favorite),
                          ),
                          ButtonSegment(
                            value: 1,
                            label: SegmentCountLabel(
                              'Bookmarks',
                              bookmarkCount,
                            ),
                            icon: const Icon(Icons.bookmark),
                          ),
                        ],
                        selected: {_favTab},
                        onSelectionChanged: (selection) =>
                            setState(() => _favTab = selection.first),
                      ),
                    ),
                    Expanded(
                      child: _favTab == 1
                          ? const FollowsBookmarkPage(embeddedAllSources: true)
                          : content,
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _errorCard(MapEntry<String, String> error) {
    // §236: a source asking to sign in again (DeviantArt's
    // expired session and friends) gets a Sign in button that
    // opens that account's Edit account page, then retries.
    final bool needsSignIn = sessionErrorNeedsSignIn(error.value);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(Icons.warning_amber),
              title: Text('Could not load ${error.key}'),
              subtitle: Text(friendlySourceError(error.value)),
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Retry'),
                onPressed: _refresh,
              ),
            ),
            if (needsSignIn)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: FilledButton.icon(
                  onPressed: () => _signInAgain(error.key),
                  icon: const Icon(Icons.login),
                  label: Text(context.tr('Sign in')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _signInAgain(String hostKey) async {
    final Identity? identity = await _source.identityForErrorHost(hostKey);
    if (!mounted) return;
    if (identity == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('No saved account found for this source.')),
        ),
      );
      return;
    }
    // §395/Gallery Favourites capture: direct Sign in for that source (website
    // session capture for FA/BOOTH/Pixiv…), not Edit account.
    await openIdentitySignIn(context, identity);
    if (mounted) await _refresh();
  }

  Widget _emptySubscriptions(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              widget._anyFavourites ? Icons.favorite : Icons.fiber_new,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              widget._anyFavourites
                  ? 'No Gallery accounts yet'
                  : 'No subscriptions yet',
              style: const TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              widget._anyFavourites
                  ? 'Sign in on a Gallery source and the posts '
                        'you like there will show up here, '
                        'together with every other source.'
                  : widget.activeSourceOnly
                  ? 'Subscribe to a tag on this source and its '
                        'new images will show up here. Other '
                        'sources\' subscriptions live in the '
                        'Feeds New Submissions.'
                  : 'Subscribe to a tag on any of your gallery '
                        'sources — Derpibooru, e621, FurAffinity '
                        'and the rest — and its new posts will '
                        'show up here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (!widget._anyFavourites)
              FilledButton.icon(
                onPressed: _openManage,
                icon: const Icon(Icons.add),
                label: Text(context.tr('Manage Subscriptions')),
              ),
          ],
        ),
      ),
    );
  }
}

/// One New Submissions grid cell: the source header above the
/// post tile — the source's icon in FULL COLOR (never grayed)
/// and the source name in gray, slightly opaque text (the
/// correction: only the text is gray, and it stays readable).
/// Tapping the tile opens the in-app gallery detail.
class _NewSubmissionTile extends StatelessWidget {
  const _NewSubmissionTile({
    required this.item,
    this.multimediaActions = false,
  });

  final SourcedPost item;
  final bool multimediaActions;

  PlaylistItem _playlistItem({bool watchLater = false}) {
    final Post post = item.post;
    final String host = item.identity.host;
    final String description = post.description.split('\n').first.trim();
    return PlaylistItem(
      title: description.isEmpty ? 'Post ${post.id}' : description,
      mediaKind: post.type == PostType.video
          ? PlaylistMediaKind.video
          : PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      artist: (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
      sourceHost: host,
      sourcePostId: post.id,
      url: postPageUrl(post: post, host: host),
      filePath: post.file ?? '',
      thumbnailUrl: post.preview ?? post.sample ?? '',
      nsfw: post.rating != Rating.s,
      liked: true,
      watchLater: watchLater,
    );
  }

  Future<void> _action(BuildContext context, String action) async {
    final PlaylistItem playlistItem = _playlistItem(
      watchLater: action == 'watchLater',
    );
    switch (action) {
      case 'play':
        if (!playPlaylistQueueItem(context, playlistItem)) {
          pushResolvedPostDetail(
            context,
            item.post,
            clientOverride: clientForIdentity(context, item.identity),
          );
        }
      case 'playlist':
        final bool added = await showAddToPlaylist(context, item: playlistItem);
        if (added && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('Added to Playlist'))),
          );
        }
      case 'watchLater':
        final PlaylistRepository repository = PlaylistRepository(
          database: context.read<AppStorage>().sqlite,
        );
        final List<PlaylistItem> existing = await repository.allItems();
        final PlaylistItem? found = existing
            .where(
              (entry) =>
                  entry.sourceHost == playlistItem.sourceHost &&
                  entry.sourcePostId == playlistItem.sourcePostId,
            )
            .firstOrNull;
        if (found?.id != null) {
          await repository.setWatchLater(found!.id!, true);
        } else {
          await repository.addItem(playlistItem);
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('Added to Watch Later'))),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: Row(
            children: [
              SiteFavicon(url: item.identity.host, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Dimmed(
                  opacity: 0.6,
                  child: Text(
                    linkToDisplay(item.identity.host),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              if (multimediaActions)
                PopupMenuButton<String>(
                  tooltip: context.tr('Multimedia actions'),
                  icon: Icon(Icons.more_vert, size: 20),
                  onSelected: (action) => _action(context, action),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'play',
                      child: ListTile(
                        leading: Icon(Icons.play_arrow),
                        title: Text(context.tr('Play')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'playlist',
                      child: ListTile(
                        leading: Icon(Icons.queue_music),
                        title: Text(context.tr('Add to Playlist')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'watchLater',
                      child: ListTile(
                        leading: Icon(Icons.watch_later_outlined),
                        title: Text(context.tr('Watch Later')),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        Expanded(
          child: ImageCacheSizeProvider(
            size: TileLayout.of(context).tileSize * 2,
            child: PostTile(
              post: item.post,
              onTap: () => pushResolvedPostDetail(
                context,
                item.post,
                clientOverride: clientForIdentity(context, item.identity),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The Feeds Timeline (task 12): [NewSubmissionsPage] in
/// timeline mode — below New Submissions in the Feeds drawer,
/// every source's subscriptions as a text stream with the
/// source icon + name in dark gray above each post and the
/// Manage Subscriptions button on top.
class FeedsTimelinePage extends NewSubmissionsPage {
  const FeedsTimelinePage({super.key, super.source}) : super(timeline: true);
}

/// §230 Comics Timeline in Feeds: Timeline stream of the
/// posts belonging to the subscribed pools/comics that New
/// Comics dedupes into its grid. §314: Pools/Parents
/// segmented split like New Comics; [activeSourceOnly] is
/// the Gallery Comics Timeline (active source only, grid),
/// separate from the Gallery Timeline of normal posts.
class ComicsTimelinePage extends NewSubmissionsPage {
  const ComicsTimelinePage({
    super.key,
    super.source,
    super.activeSourceOnly,
    super.activeIdentityId,
  }) : super(comicsTimeline: true);
}

/// Whether [post] from [host] belongs in the Feeds Timeline:
/// posts with an image always do; text-only posts only from
/// the text sources — Bluesky, Reddit, Telegram and Twitter
/// (Threads replies ride as comments inside those posts, see
/// [PostFeedTile]). A writing post from an image source has
/// its own reading sections and must not appear as a blank
/// stream item here.
bool feedsTimelineShowsPost(Post post, String host) {
  final bool hasImage =
      post.file != null ||
      (post.sample?.isNotEmpty ?? false) ||
      (post.preview?.isNotEmpty ?? false);
  if (hasImage) return true;
  final String name = host.toLowerCase();
  return isBlueskyHost(host) ||
      isTwitterHost(host) ||
      isRedditHost(host) ||
      name.contains('telegram') ||
      name.contains('t.me');
}

/// §314 Gallery Timeline posts: only normal subscription
/// posts. Pool/parent/comic pages live in the separate
/// Gallery Comics Timeline (Pools/Parents), superseding the
/// §280 Posts/Pools buttons inside Gallery Timeline — the
/// two timelines stay differentiated and parents never fill
/// a pools section (Okami 2026-12-13).
List<Post> galleryTimelinePosts(List<Post> posts) => [
  for (final Post post in posts)
    if (comicKeyForPost(post) == null) post,
];

/// The Gallery Timeline: the active source's subscription
/// posts in Timeline format, normal posts only (§314).
class GalleryTimelinePosts extends StatelessWidget {
  const GalleryTimelinePosts({
    super.key,
    required this.state,
    required this.fetchNextPage,
    required this.onRefresh,
  });

  final PagingState<int, Post> state;
  final VoidCallback fetchNextPage;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final PagingState<int, Post> postsState = PagingState(
      pages: state.pages?.map(galleryTimelinePosts).toList(),
      keys: state.keys,
      error: state.error,
      isLoading: state.isLoading,
      hasNextPage: state.hasNextPage,
    );
    return PullToRefresh(
      onRefresh: onRefresh,
      child: CustomScrollView(
        primary: true,
        slivers: [
          SliverPadding(
            padding: defaultActionListPadding,
            sliver: PostTimelineSliver(
              state: postsState,
              fetchNextPage: fetchNextPage,
              emptyText: 'No posts yet',
            ),
          ),
        ],
      ),
    );
  }
}

/// §233 Comics Timeline grouping: one entry per pool/comic
/// (host + key), newest subscribed page first, counting how
/// many of its pages are in the stream.
List<({SourcedPost item, String key, int newPages})> comicsTimelinePools(
  List<SourcedPost> allowed,
) {
  final List<({SourcedPost item, String key, int newPages})> groups = [];
  final Map<String, int> indexByKey = {};
  for (final SourcedPost item in allowed) {
    final String? key = comicKeyForPost(item.post);
    if (key == null) continue;
    final String groupKey = '${item.identity.host}|$key';
    final int? existing = indexByKey[groupKey];
    if (existing == null) {
      indexByKey[groupKey] = groups.length;
      groups.add((item: item, key: key, newPages: 1));
    } else {
      final group = groups[existing];
      groups[existing] = (
        item: group.item,
        key: group.key,
        newPages: group.newPages + 1,
      );
    }
  }
  return groups;
}

/// §314 Comics Timeline split, shared by Feeds and Gallery:
/// Pools are real pools/comics/series/folders; Parents are
/// parent/children chains. One group never appears in both,
/// so parents cannot fill the Pools section — the same
/// classification New Comics uses for its tabs.
({
  List<({SourcedPost item, String key, int newPages})> pools,
  List<({SourcedPost item, String key, int newPages})> parents,
})
comicsTimelineSplit(List<SourcedPost> allowed) {
  final groups = comicsTimelinePools(allowed);
  return (
    pools: [
      for (final group in groups)
        if (!group.key.startsWith('parent:')) group,
    ],
    parents: [
      for (final group in groups)
        if (group.key.startsWith('parent:')) group,
    ],
  );
}

/// Human title for a pool/comic entry, from its newest page.
String comicPoolTitle(SourcedPost item, String key) {
  final String first = item.post.description.split('\n').first.trim();
  if (first.isNotEmpty && !first.contains('pages')) return first;
  final List<String>? artists = item.post.tags['artist'];
  if (artists != null && artists.isNotEmpty) {
    return '${artists.first.replaceAll('_', ' ')} comic';
  }
  if (item.post.uploaderName != null && item.post.uploaderName!.isNotEmpty) {
    return '${item.post.uploaderName} comic';
  }
  if (key.startsWith('comic:') || key.startsWith('series:')) {
    return key.substring(key.indexOf(':') + 1).replaceAll('_', ' ');
  }
  return 'Comic';
}

/// Opens the pool/comic behind [item] under its own source
/// client — shared by New Comics, Comics Timeline (§233)
/// and the Gallery Timeline Pools column (§232).
void openComicPool(BuildContext context, SourcedPost item, String key) {
  if (!context.mounted) return;
  void push(Widget page) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => withIdentityClient(context, item.identity, page),
    ),
  );
  if (key.startsWith('sf-folder:')) {
    final SoFurryFolderPool? folder = soFurryFoldersForPost(
      item.post.id,
    ).firstOrNull;
    if (folder != null) {
      push(SoFurryFolderPoolPage(folder: folder));
      return;
    }
  }
  if (key.startsWith('fa-folder:')) {
    final FurAffinityFolder? folder = furAffinityFoldersForPost(
      item.post.id,
    ).firstOrNull;
    if (folder != null) {
      push(FurAffinityFolderPoolPage(folder: folder));
      return;
    }
  }
  if (key.startsWith('comic:') || key.startsWith('series:')) {
    push(PhilomenaPoolPage(tag: key, title: key));
  } else if (isTailspaceHost(item.identity.host)) {
    push(
      TailspacePoolReaderPage(
        pool: tailspacePoolFromPost(item.post),
        cover: item.post.preview,
        url: item.post.sources.firstOrNull,
      ),
    );
  } else if (key.startsWith('parent:')) {
    final int root = int.tryParse(key.substring(7)) ?? item.post.id;
    push(
      SyntheticChainPoolPage(
        title: comicPoolTitle(item, key),
        rootId: root,
        poolKey: key,
      ),
    );
  } else if (key.startsWith('pool:')) {
    final int id = int.tryParse(key.substring(5)) ?? 0;
    push(
      PoolPage(
        pool: Pool(
          id: id,
          name: comicPoolTitle(item, key),
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
          description: '',
          postIds: const [],
          postCount: 0,
          active: true,
        ),
      ),
    );
  } else {
    pushResolvedPostDetail(
      context,
      item.post,
      clientOverride: clientForIdentity(context, item.identity),
    );
  }
}

/// One pool/comic entry in Timeline shape (§233): source
/// header (cross-source lists), pool title, artist and date,
/// cover, and a Pool badge with the new-page count — never
/// a normal post tile with vote/favorite actions. Tap opens
/// the pool.
class _PoolTimelineTile extends StatelessWidget {
  const _PoolTimelineTile({
    required this.item,
    required this.poolKey,
    this.newPages,
    this.showSource = false,
  });

  final SourcedPost item;
  final String poolKey;
  final int? newPages;
  final bool showSource;

  @override
  Widget build(BuildContext context) {
    final Post post = item.post;
    final String? cover = post.sample ?? post.preview;
    final List<String>? artists = post.tags['artist'];
    final String? artist = artists != null && artists.isNotEmpty
        ? artists.first.replaceAll('_', ' ')
        : post.uploaderName;
    final int children = post.relationships.children.length;
    final String count = newPages != null
        ? '$newPages new ${newPages == 1 ? 'page' : 'pages'}'
        : children > 0
        ? '${children + 1} pages'
        : 'Pages';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSource)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                SiteFavicon(url: item.identity.host, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Dimmed(
                    opacity: 0.6,
                    child: Text(
                      linkToDisplay(item.identity.host),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openComicPool(context, item, poolKey),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            poolKey.startsWith('parent:')
                                ? Icons.account_tree
                                : Icons.auto_stories,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              comicPoolTitle(item, poolKey),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      TimedText(
                        created: post.createdAt,
                        child: Text(
                          artist ?? 'Pool',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: cover == null || cover.isEmpty
                      ? const Center(child: Icon(Icons.auto_stories, size: 48))
                      : Image.network(
                          cover,
                          fit: BoxFit.cover,
                          headers: mediaHttpHeaders(cover),
                          errorBuilder: (_, _, _) => const Center(
                            child: Icon(Icons.broken_image, size: 48),
                          ),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Row(
                    children: [
                      Icon(
                        poolKey.startsWith('parent:')
                            ? Icons.account_tree
                            : Icons.collections_bookmark,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${poolKey.startsWith('parent:') ? 'Parent' : 'Pool'}'
                        ' · $count',
                      ),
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
}

/// §314 Gallery Comics Timeline grid cell: source header,
/// real cover from the group's newest page, title and new
/// page count; tap opens the pool/parent under its own
/// source client, like New Comics.
class _ComicGroupGridTile extends StatelessWidget {
  const _ComicGroupGridTile({
    required this.item,
    required this.poolKey,
    required this.newPages,
  });

  final SourcedPost item;
  final String poolKey;
  final int newPages;

  @override
  Widget build(BuildContext context) {
    final String? cover = item.post.preview ?? item.post.sample;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openComicPool(context, item, poolKey),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  SiteFavicon(url: item.identity.host, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      linkToDisplay(item.identity.host),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(
                    poolKey.startsWith('parent:')
                        ? Icons.account_tree
                        : Icons.auto_stories,
                    size: 16,
                  ),
                ],
              ),
            ),
            Expanded(
              child: MediaKindOverlay(
                kind: postMediaKind(item.post),
                child: cover == null || cover.isEmpty
                    ? const Center(child: Icon(Icons.auto_stories))
                    : Image.network(
                        cover,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        headers: mediaHttpHeaders(cover),
                        errorBuilder: (_, _, _) =>
                            const Center(child: Icon(Icons.broken_image)),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '${comicPoolTitle(item, poolKey)} · '
                '$newPages new ${newPages == 1 ? 'page' : 'pages'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One Feeds Timeline item: the source header (favicon in
/// full color, source name in dark gray — same header as the
/// New Submissions grid cell) above the shared feed tile, so
/// text posts show their text and image posts their image +
/// description. The tile runs under the post's own source
/// client, never the active one: detail, comments (Threads),
/// votes and favorites belong to that source.
class _FeedsTimelineTile extends StatelessWidget {
  const _FeedsTimelineTile({
    required this.item,
    this.multimediaActions = false,
  });

  final SourcedPost item;
  final bool multimediaActions;

  @override
  Widget build(BuildContext context) {
    final Client? client = clientForIdentity(context, item.identity);
    final Widget tile = client == null
        ? Card(
            child: ListTile(
              leading: const Icon(Icons.article_outlined),
              title: Text(
                item.post.description.trim().isEmpty
                    ? 'Post ${item.post.id}'
                    : item.post.description.trim(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
        : Provider<Client>.value(
            value: client,
            child: ImageCacheSizeProvider(
              size: 800,
              child: PostFeedTile(post: item.post),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Row(
            children: [
              SiteFavicon(url: item.identity.host, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Dimmed(
                  opacity: 0.6,
                  child: Text(
                    linkToDisplay(item.identity.host),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
              if (multimediaActions)
                PopupMenuButton<String>(
                  tooltip: context.tr('Multimedia actions'),
                  icon: Icon(Icons.more_vert, size: 20),
                  onSelected: (action) => _NewSubmissionTile(
                    item: item,
                    multimediaActions: true,
                  )._action(context, action),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'play',
                      child: ListTile(
                        leading: Icon(Icons.play_arrow),
                        title: Text(context.tr('Play')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'playlist',
                      child: ListTile(
                        leading: Icon(Icons.queue_music),
                        title: Text(context.tr('Add to Playlist')),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'watchLater',
                      child: ListTile(
                        leading: Icon(Icons.watch_later_outlined),
                        title: Text(context.tr('Watch Later')),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        tile,
      ],
    );
  }
}

/// Manage Subscriptions: every gallery source (identity)
/// expandable, with its subscribed tags (follows of type
/// `update` or `notify`), add / remove per source, and the
/// per-tag add-to-feed toggle (default OFF).
///
/// Add and remove go through [FollowRepository] directly —
/// the follow belongs to that identity, not necessarily to the
/// active source — and the toggle through
/// [TagSubscriptionRepository]. Any of the three bumps
/// [TagSubscriptionRepository.version], so the New Submissions
/// page and the main feed behind this page refresh when it
/// closes.
class TagSubscriptionsManagePage extends StatefulWidget {
  const TagSubscriptionsManagePage({super.key, this.onlyIdentityId});

  /// §229: from Gallery New Submissions/New Comics, only
  /// the selected source's subscriptions; null (Feeds) shows
  /// every source.
  final int? onlyIdentityId;

  @override
  State<TagSubscriptionsManagePage> createState() =>
      _TagSubscriptionsManagePageState();
}

class _TagSubscriptionsManagePageState
    extends State<TagSubscriptionsManagePage> {
  late final TagSubscriptionRepository _tagRepository =
      TagSubscriptionRepository(database: context.read<AppStorage>().sqlite);

  late final FollowRepository _followRepository = FollowRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final IdentityRepository _identityRepository = IdentityRepository(
    context.read<AppStorage>().sqlite,
  );

  /// The loaded data, kept across reloads: a toggle or an
  /// add/remove reloads the rows in the background while the
  /// list stays mounted — swapping the list for a spinner on
  /// every reload would collapse every expanded source.
  _ManageData? _data;

  bool _loading = true;

  Object? _error;

  /// §322 selected class, shared across every source section
  /// (Gallery: only the active source via [onlyIdentityId];
  /// Feeds: all sources — scope unchanged).
  SubscriptionClass _cls = SubscriptionClass.tags;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<_ManageData> _load() async {
    final int? only = widget.onlyIdentityId;
    final List<Identity> identities = (await _identityRepository.all())
        .where((identity) => only == null || identity.id == only)
        .toList();
    final List<TagSubscription> subscriptions = (await _tagRepository.all())
        .where((sub) => only == null || sub.identityId == only)
        .toList();
    return _ManageData(identities: identities, subscriptions: subscriptions);
  }

  Future<void> _reload() async {
    try {
      final _ManageData data = await _load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// The cross-page refresh signal: the toggle bumps it itself
  /// (see `setAddToFeed`); add/remove bump it here, since
  /// [FollowRepository] has no version notifier of its own.
  void _subscriptionsChanged() {
    TagSubscriptionRepository.version.value++;
    unawaited(_reload());
  }

  Future<void> _toggle(TagSubscription subscription, bool value) async {
    await _tagRepository.setAddToFeed(
      identityId: subscription.identityId,
      tag: subscription.tag,
      value: value,
    );
    await _reload();
  }

  Future<void> _remove(TagSubscription subscription) async {
    final Follow? follow = await _followRepository.getByTags(
      subscription.tag,
      subscription.identityId,
    );
    if (follow != null) {
      await _followRepository.remove(follow.id);
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Removed ${subscription.tag}')));
    }
    _subscriptionsChanged();
  }

  Future<void> _add(Identity identity, String tag) async {
    tag = subscriptionValueForClass(_cls, tag);
    await _followRepository.add(FollowRequest(tags: tag), identity.id);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Subscribed to $tag')));
    }
    _subscriptionsChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Manage Subscriptions')),
          actions: [ContextDrawerButton()],
        ),
      ),
      // The drawer keeps the menu button (☰) on this pushed
      // page too, next to the back button — the menu is
      // reachable from every section instead of the back arrow
      // replacing it (see FeedReaderPage).
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) {
          if (_loading && _data == null) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          if (_error != null && _data == null) {
            return IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Failed to load the subscriptions')),
            );
          }
          final _ManageData data = _data!;
          if (data.identities.isEmpty) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  context.tr(
                    'No gallery sources yet — add a source first, then subscribe to its tags here.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          int count(SubscriptionClass c) =>
              data.subscriptions
                  .where((s) => subscriptionClassOf(s.tag) == c)
                  .length +
              (c == SubscriptionClass.pools
                  ? data.identities.fold<int>(
                      0,
                      (sum, identity) =>
                          sum +
                          ContentMarks.instance
                              .poolSubscriptions(host: identity.host)
                              .length,
                    )
                  : 0);
          return ListView(
            padding: LimitedWidthLayout.of(
              context,
            ).padding.add(defaultActionListPadding),
            children: [
              SegmentedButton<SubscriptionClass>(
                segments: [
                  ButtonSegment(
                    value: SubscriptionClass.tags,
                    icon: const Icon(Icons.sell),
                    label: Text('Tags ${count(SubscriptionClass.tags)}'),
                  ),
                  ButtonSegment(
                    value: SubscriptionClass.pools,
                    icon: const Icon(Icons.auto_stories),
                    label: Text('Pools ${count(SubscriptionClass.pools)}'),
                  ),
                  ButtonSegment(
                    value: SubscriptionClass.artists,
                    icon: const Icon(Icons.person),
                    label: Text('Artists ${count(SubscriptionClass.artists)}'),
                  ),
                ],
                selected: {_cls},
                onSelectionChanged: (selected) =>
                    setState(() => _cls = selected.first),
              ),
              const SizedBox(height: 8),
              for (final Identity identity in data.identities)
                _SourceSection(
                  identity: identity,
                  cls: _cls,
                  subscriptions: data.subscriptions
                      .where((s) => s.identityId == identity.id)
                      .toList(),
                  onToggle: _toggle,
                  onRemove: _remove,
                  onAdd: (tag) => _add(identity, tag),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ManageData {
  const _ManageData({required this.identities, required this.subscriptions});

  final List<Identity> identities;

  final List<TagSubscription> subscriptions;
}

/// One expandable source in the manage page: its favicon +
/// name, its subscribed tags with the add-to-feed toggle and
/// remove, and the add-tag row at the bottom.
class _SourceSection extends StatelessWidget {
  const _SourceSection({
    required this.identity,
    required this.cls,
    required this.subscriptions,
    required this.onToggle,
    required this.onRemove,
    required this.onAdd,
  });

  final Identity identity;

  final SubscriptionClass cls;

  final List<TagSubscription> subscriptions;

  final Future<void> Function(TagSubscription subscription, bool value)
  onToggle;

  final Future<void> Function(TagSubscription subscription) onRemove;

  final Future<void> Function(String tag) onAdd;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        leading: SiteFavicon(url: identity.host, size: 26),
        title: Text(linkToDisplay(identity.host)),
        subtitle: identity.username == null
            ? null
            : Text(identity.usernameOrAnon),
        children: [
          if (subscriptions
                  .where((s) => subscriptionClassOf(s.tag) == cls)
                  .isEmpty &&
              (cls != SubscriptionClass.pools ||
                  ContentMarks.instance
                      .poolSubscriptions(host: identity.host)
                      .isEmpty))
            ListTile(
              title: Text(context.tr('No subscriptions on this source yet')),
            ),
          if (cls == SubscriptionClass.pools)
            for (final PoolSubscriptionRecord record
                in ContentMarks.instance.poolSubscriptions(host: identity.host))
              ListTile(
                leading: const Icon(Icons.auto_stories),
                title: Text(record.title),
                subtitle: Text(
                  [
                    'Pool',
                    if (record.artist != null) record.artist!,
                    if (record.count != null && record.count! > 0)
                      '${record.count} pages',
                  ].join(' · '),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  tooltip: context.tr('Remove pool subscription'),
                  onPressed: () async {
                    await ContentMarks.instance.removePoolSubscription(
                      host: record.host,
                      poolKey: record.poolKey,
                    );
                    TagSubscriptionRepository.version.value++;
                  },
                ),
              ),
          for (final TagSubscription subscription in subscriptions.where(
            (s) => subscriptionClassOf(s.tag) == cls,
          ))
            ListTile(
              leading: cls == SubscriptionClass.artists
                  ? const CircleAvatar(child: Icon(Icons.person))
                  : null,
              title: Text(
                cls == SubscriptionClass.artists
                    ? subscriptionArtistName(subscription.tag)
                    : subscription.tag,
                style: cls == SubscriptionClass.artists
                    ? Theme.of(context).textTheme.titleMedium
                    : null,
              ),
              subtitle: Text(
                [
                  if (cls == SubscriptionClass.artists &&
                      subscriptionArtistExtraTags(subscription.tag).isNotEmpty)
                    '+ ${subscriptionArtistExtraTags(subscription.tag)}',
                  subscription.addToFeed
                      ? 'Also in the main feed'
                      : 'New Submissions only',
                ].join(' · '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(context.tr('Add to feed')),
                  Switch(
                    value: subscription.addToFeed,
                    onChanged: (value) => onToggle(subscription, value),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: context.tr('Remove subscription'),
                    onPressed: () => onRemove(subscription),
                  ),
                ],
              ),
            ),
          _AddTagRow(subscriptions: subscriptions, cls: cls, onAdd: onAdd),
        ],
      ),
    );
  }
}

/// The add-tag row at the bottom of one source's section,
/// subscribed as an `update` follow. §452: spaces are a
/// combined query (`artist:okami animated`, or a spaced tag
/// name) and fetch as one search; only Pools stay single.
class _AddTagRow extends StatefulWidget {
  const _AddTagRow({
    required this.subscriptions,
    required this.cls,
    required this.onAdd,
  });

  final List<TagSubscription> subscriptions;

  final SubscriptionClass cls;

  final Future<void> Function(String tag) onAdd;

  @override
  State<_AddTagRow> createState() => _AddTagRowState();
}

class _AddTagRowState extends State<_AddTagRow> {
  final TextEditingController _controller = TextEditingController();

  String? _error;

  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final String tag = _controller.text.trim();
    if (tag.isEmpty) {
      setState(() => _error = 'Enter a tag.');
      return;
    }
    if (widget.cls == SubscriptionClass.pools && tag.contains(' ')) {
      setState(() => _error = 'Use a single pool, no spaces.');
      return;
    }
    if (widget.subscriptions.any(
      (s) => s.tag.toLowerCase() == tag.toLowerCase(),
    )) {
      setState(() => _error = 'Already subscribed to $tag.');
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    await widget.onAdd(tag);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  decoration: InputDecoration(
                    labelText: switch (widget.cls) {
                      SubscriptionClass.tags => 'Tag',
                      SubscriptionClass.pools => 'Pool id',
                      SubscriptionClass.artists => 'Artist (local Subscribe)',
                    },
                    hintText: switch (widget.cls) {
                      SubscriptionClass.tags => 'wolf',
                      SubscriptionClass.pools => '12345',
                      SubscriptionClass.artists =>
                        'artist, or artist + tags (okami animated)',
                    },
                    border: const OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _busy ? null : _add(),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: FilledButton(
                  onPressed: _busy ? null : _add,
                  child: Text(context.tr('Subscribe')),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 4),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}

/// Bluesky/Twitter/Reddit Timeline list: the source stream in
/// feed tiles, text posts included without placeholder image.
class SourceTimelinePostList extends StatelessWidget {
  const SourceTimelinePostList({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return ValueListenableBuilder<bool>(
      valueListenable: nsfwHiddenSwitch,
      builder: (context, _, _) {
        final query = client.posts.useTimeline();
        return PagedQueryBuilder(
          query: query,
          getItem: (id) => client.posts.useGet(id: id, vendored: true),
          builder: (context, state) => QueryFilter(
            state: state,
            builder: (context, state) => GalleryTimelinePosts(
              state: state.paging,
              fetchNextPage: query.getNextPage,
              onRefresh: query.invalidate,
            ),
          ),
        );
      },
    );
  }
}

/// Pool/comic key for a post, or null when not in a pool/comic.
String? comicKeyForPost(Post post) {
  final List<FurAffinityFolder> folders = furAffinityFoldersForPost(post.id);
  if (folders.isNotEmpty) return folders.first.poolKey;
  final List<SoFurryFolderPool> sfFolders = soFurryFoldersForPost(post.id);
  if (sfFolders.isNotEmpty) return sfFolders.first.poolKey;
  if (post.pools?.isNotEmpty ?? false) return 'pool:${post.pools!.first}';
  for (final String tag in post.allTags) {
    if (tag.startsWith('comic:') || tag.startsWith('series:')) return tag;
  }
  if (post.relationships.parentId != null) {
    return 'parent:${post.relationships.parentId}';
  }
  if (post.relationships.children.isNotEmpty) return 'parent:${post.id}';
  return null;
}

/// Feeds New Comics: subscribed pools/comics from all sources
/// (posts in pools, comic:/series: tags, parent/children),
/// deduped by host+pool, source icon/name, NSFW/AI marks
/// respected. Manage reuses Manage Subscriptions (tags and
/// artists/users per source).
/// Wraps [child] with a Client built for [identity] without
/// activating it globally: activating rebuilds the router and
/// drops the user on the mode Home instead of the pool.
Client? clientForIdentity(BuildContext context, Identity identity) {
  final Client? active = context.read<Client?>();
  if (active?.identity.id == identity.id) return active;
  try {
    return context.read<ClientFactory>().create(
      ClientConfig(
        identity: identity,
        traits: context.read<TraitsClient>().notifier,
        storage: context.read<AppStorage>(),
      ),
    );
  } on Object {
    return active;
  }
}

Widget withIdentityClient(
  BuildContext context,
  Identity identity,
  Widget child,
) {
  final Client? client = clientForIdentity(context, identity);
  if (client == null ||
      client.identity.id == context.read<Client?>()?.identity.id) {
    return child;
  }
  return Provider<Client>.value(value: client, child: child);
}

Widget _wrapRecord(BuildContext context, Identity? identity, Widget child) =>
    identity == null ? child : withIdentityClient(context, identity, child);

class NewComicsPage extends StatefulWidget {
  const NewComicsPage({
    super.key,
    this.source,
    this.activeSourceOnly = false,
    this.activeIdentityId,
    this.activeHost,
  });
  final NewSubmissionsSource? source;

  /// §228 Gallery New Comics (below Gallery New
  /// Submissions): only the selected source's subscribed
  /// pools/comics, instead of every source's (Feeds).
  final bool activeSourceOnly;
  final int? activeIdentityId;
  final String? activeHost;
  @override
  State<NewComicsPage> createState() => _NewComicsPageState();
}

class _NewComicsPageState extends State<NewComicsPage> {
  late final TagSubscriptionRepository _tagRepository =
      TagSubscriptionRepository(database: context.read<AppStorage>().sqlite);
  late final NewSubmissionsSource _source =
      widget.source ??
      NewSubmissionsSource(
        storage: context.read<AppStorage>(),
        subscriptions: _tagRepository,
        identities: IdentityRepository(context.read<AppStorage>().sqlite),
        activeClient: _NewSubmissionsPageState._maybeClient(context),
      );
  List<SourcedPost> _items = [];
  List<PoolSubscriptionRecord> _records = [];
  int _tab = 0;
  bool _loading = true;

  int? get _onlyIdentityId => !widget.activeSourceOnly
      ? null
      : widget.activeIdentityId ??
            _NewSubmissionsPageState._maybeClient(context)?.identity.id;

  String? get _onlyHost {
    if (!widget.activeSourceOnly) return null;
    final String? host =
        widget.activeHost ??
        _NewSubmissionsPageState._maybeClient(context)?.identity.host;
    if (host == null) return null;
    final String bare = Uri.tryParse(host)?.host ?? host;
    return bare.startsWith('www.') ? bare.substring(4) : bare;
  }

  @override
  void initState() {
    super.initState();
    TagSubscriptionRepository.version.addListener(_refresh);
    ContentMarks.instance.version.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    TagSubscriptionRepository.version.removeListener(_refresh);
    ContentMarks.instance.version.removeListener(_refresh);
    if (widget.source == null) _source.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() => _loading = true);
    final NewSubmissionsLoad load;
    try {
      load = await _source.fetchPage(1, onlyIdentityId: _onlyIdentityId);
    } on Object {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!mounted) return;
    final Set<String> seen = {};
    final List<SourcedPost> items = [];
    for (final SourcedPost item in load.posts) {
      final String? key = comicKeyForPost(item.post);
      if (key == null) continue;
      if (!seen.add('${item.identity.host}|$key')) continue;
      final String host = item.identity.host;
      if (nsfwHiddenSwitch.value &&
          (item.post.rating != Rating.s ||
              ContentMarks.instance.postPoolMarked(
                host: host,
                poolKeys: [key],
                ai: false,
              ))) {
        continue;
      }
      if (aiHiddenSwitch.value &&
          ContentMarks.instance.postPoolMarked(
            host: host,
            poolKeys: [key],
            ai: true,
          )) {
        continue;
      }
      items.add(item);
    }
    await ContentMarks.instance.load();
    // Every explicit pool/comic/series subscription appears
    // here, whatever its Add-to-feed toggle (that toggle
    // only controls the main feed): Manage lists them as
    // tag subscriptions, so synthesize records from those
    // too and dedupe against stored pool records.
    final String? onlyHost = _onlyHost;
    final List<PoolSubscriptionRecord> records = [
      ...ContentMarks.instance.poolSubscriptions().where(
        (r) => onlyHost == null || r.host == onlyHost,
      ),
    ];
    try {
      for (final TagSubscription sub in await _tagRepository.all()) {
        if (_onlyIdentityId != null && sub.identityId != _onlyIdentityId) {
          continue;
        }
        final String tag = sub.tag;
        if (!tag.startsWith('pool:') &&
            !tag.startsWith('comic:') &&
            !tag.startsWith('series:') &&
            !tag.startsWith('parent:') &&
            !tag.startsWith('fa-folder:') &&
            !tag.startsWith('sf-folder:') &&
            !tag.startsWith('yerf-artist:') &&
            !tag.startsWith('flist-character:') &&
            !tag.startsWith('tailspace:')) {
          continue;
        }
        final String host = Uri.tryParse(sub.host)?.host ?? sub.host;
        final String bare = host.startsWith('www.') ? host.substring(4) : host;
        if (records.any((r) => r.host == bare && r.poolKey == tag)) {
          continue;
        }
        records.add(
          PoolSubscriptionRecord(
            host: bare,
            poolKey: tag,
            title: poolSubscriptionTitle(tag),
          ),
        );
      }
    } on Object catch (_) {}
    // §153: paint what we have before the cover backfill —
    // a hung backfill read kept New Comics on the spinner.
    if (!mounted) return;
    setState(() {
      _items = items;
      _records = _visibleRecords(records);
      _loading = false;
    });
    // Backfill legacy records without cover/title from the
    // saved identity for their host (first page cover), each
    // with a deadline, updating the grid as covers land.
    try {
      final List<Identity> identities = await context
          .read<IdentityClient>()
          .all();
      final DateTime backfillDeadline = DateTime.now().add(
        const Duration(seconds: 30),
      );
      for (int i = 0; i < records.length; i++) {
        if (DateTime.now().isAfter(backfillDeadline)) break;
        final PoolSubscriptionRecord r = records[i];
        if (r.cover != null &&
            r.cover!.isNotEmpty &&
            r.coverExt != null &&
            r.coverExt!.isNotEmpty) {
          continue;
        }
        Identity? identity;
        for (final Identity e in identities) {
          final String h = Uri.tryParse(e.host)?.host ?? e.host;
          final String bare = h.startsWith('www.') ? h.substring(4) : h;
          if (bare != r.host) continue;
          if (identity == null ||
              (e.username != null && identity.username == null)) {
            identity = e;
          }
        }
        if (identity == null || !mounted) continue;
        final Client client = context.read<ClientFactory>().create(
          ClientConfig(
            identity: identity,
            traits: context.read<TraitsClient>().notifier,
            storage: context.read<AppStorage>(),
          ),
        );
        try {
          String? cover = r.cover;
          String? coverExt = r.coverExt;
          String title = r.title;
          int? count = r.count;
          if (r.poolKey.startsWith('pool:')) {
            final int id = int.tryParse(r.poolKey.substring(5)) ?? 0;
            try {
              final Pool pool = await client.pools.get(id: id);
              title = tagToName(pool.name);
              count = pool.postCount;
              if (pool.postIds.isNotEmpty) {
                final List<Post> first = await client.posts.byIds(
                  ids: [pool.postIds.first],
                );
                cover = first.firstOrNull?.preview ?? first.firstOrNull?.sample;
                coverExt = first.firstOrNull?.ext;
              }
            } on Object {
              final List<Post> first = await client.posts.page(
                page: 1,
                limit: 1,
                query: {'tags': '${r.poolKey} order:pool'},
              );
              cover = first.firstOrNull?.preview ?? first.firstOrNull?.sample;
              coverExt = first.firstOrNull?.ext;
            }
          } else if (r.poolKey.startsWith('comic:') ||
              r.poolKey.startsWith('series:')) {
            final List<Post> first = await client.posts.page(
              page: 1,
              limit: 1,
              query: {'tags': '${r.poolKey.replaceAll(' ', '_')} order:id'},
            );
            cover = first.firstOrNull?.preview ?? first.firstOrNull?.sample;
            coverExt = first.firstOrNull?.ext;
            title = poolSubscriptionTitle(r.poolKey);
          } else if (r.poolKey.startsWith('sf-folder:')) {
            final SoFurryFolderPool? folder = r.url == null
                ? null
                : parseSoFurryFolderUrl(r.url!, title: r.title);
            if (folder != null) {
              final result = await client.posts.soFurryFolderPool(
                folder: folder,
              );
              cover =
                  result.folder.cover ??
                  result.posts.firstOrNull?.preview ??
                  result.posts.firstOrNull?.sample;
              coverExt = result.posts.firstOrNull?.ext;
              title = result.folder.title;
              count = result.posts.length;
            }
          } else if (r.poolKey.startsWith('fa-folder:')) {
            final FurAffinityFolder? folder = r.url == null
                ? null
                : parseFurAffinityFolderUrl(r.url!, title: r.title);
            if (folder != null) {
              final result = await client.posts.furAffinityFolderPool(
                folder: folder,
              );
              cover =
                  result.posts.firstOrNull?.preview ??
                  result.posts.firstOrNull?.sample;
              coverExt = result.posts.firstOrNull?.ext;
              title = result.folder.title;
              count = result.posts.length;
            }
          } else if (r.poolKey.startsWith('yerf-artist:')) {
            final YerfArtistPool? pool = yerfArtistPoolFromKey(
              r.poolKey,
              title: r.title,
            );
            if (pool != null) {
              final YerfArtistPool preview = await client.posts
                  .yerfArtistPoolPreview(pool: pool);
              cover = preview.cover;
              title = preview.name;
              count = preview.count;
            }
          } else if (r.poolKey.startsWith('flist-character:')) {
            final FListCharacterPool? pool = fListCharacterPoolFromKey(
              r.poolKey,
              title: r.title,
            );
            if (pool != null) {
              cover = pool.avatar;
              title = pool.name;
            }
          } else {
            final int id = int.tryParse(r.poolKey.split(':').last) ?? 0;
            if (id > 0) {
              final List<Post> first = await client.posts.byIds(ids: [id]);
              cover = first.firstOrNull?.preview ?? first.firstOrNull?.sample;
              coverExt = first.firstOrNull?.ext;
              final String desc =
                  first.firstOrNull?.description.split('\n').first.trim() ?? '';
              if (desc.isNotEmpty && desc.length <= 120) title = desc;
            }
          }
          if (cover != null && cover.isNotEmpty) {
            records[i] = PoolSubscriptionRecord(
              host: r.host,
              poolKey: r.poolKey,
              title: title,
              artist: r.artist,
              cover: cover,
              coverExt: coverExt,
              count: count,
              url: r.url,
            );
            await ContentMarks.instance.updatePoolSubscriptionRecord(
              records[i],
            );
            if (mounted) {
              setState(() => _records = _visibleRecords(records));
            }
          }
        } on Object {
          continue;
        }
      }
    } on Object catch (_) {}
    if (!mounted) return;
    setState(() {
      _items = items;
      _records = _visibleRecords(records);
      _loading = false;
    });
  }

  List<PoolSubscriptionRecord> _visibleRecords(
    List<PoolSubscriptionRecord> records,
  ) => records
      .where(
        (r) =>
            !(nsfwHiddenSwitch.value &&
                ContentMarks.instance.isPoolMarked(
                  host: r.host,
                  poolKey: r.poolKey,
                  ai: false,
                )) &&
            !(aiHiddenSwitch.value &&
                ContentMarks.instance.isPoolMarked(
                  host: r.host,
                  poolKey: r.poolKey,
                  ai: true,
                )),
      )
      .toList();

  String _humanTitle(SourcedPost item, String key) => comicPoolTitle(item, key);

  String _countLabel(SourcedPost item) {
    final int children = item.post.relationships.children.length;
    if (children > 0) return '${children + 1} pages';
    return 'Pages';
  }

  @override
  Widget build(BuildContext context) {
    final Set<String> recordTitles = {
      for (final PoolSubscriptionRecord r in _records)
        '${r.host}|${r.title.toLowerCase()}',
    };
    final List<SourcedPost> poolsRelated = _items.where((item) {
      final String key = comicKeyForPost(item.post)!;
      if (key.startsWith('parent:')) return false;
      final String host =
          Uri.tryParse(item.identity.host)?.host ?? item.identity.host;
      final String bare = host.startsWith('www.') ? host.substring(4) : host;
      return !recordTitles.contains(
        '$bare|${_humanTitle(item, key).toLowerCase()}',
      );
    }).toList();
    final List<SourcedPost> parents = _items
        .where((item) => comicKeyForPost(item.post)!.startsWith('parent:'))
        .toList();
    final int poolsCount = _records.length + poolsRelated.length;
    return RouterDrawerEntry<NewComicsPage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(title: Text(context.tr('New Comics'))),
        drawer: routerDrawerFor(context),
        body: _loading
            ? const Center(child: HexagonalLoadingIndicator())
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TagSubscriptionsManagePage(
                            onlyIdentityId: _onlyIdentityId,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.manage_accounts),
                      label: Text(context.tr('Manage Subscriptions')),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: SegmentedButton<int>(
                      segments: [
                        ButtonSegment(
                          value: 0,
                          label: SegmentCountLabel('Pools', poolsCount),
                          icon: const Icon(Icons.auto_stories),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: SegmentCountLabel('Parents', parents.length),
                          icon: const Icon(Icons.account_tree),
                        ),
                      ],
                      selected: {_tab},
                      onSelectionChanged: (s) => setState(() => _tab = s.first),
                    ),
                  ),
                  Expanded(
                    child: (_tab == 0 ? poolsCount == 0 : parents.isEmpty)
                        ? Center(
                            child: Text(
                              _tab == 0
                                  ? 'No subscribed or related pools yet'
                                  : 'No parent/children comics yet',
                            ),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.all(12),
                            gridDelegate: customGridDelegate(
                              context,
                              aspectRatio: 0.72,
                              spacing: 12,
                            ),
                            itemCount: _tab == 0 ? poolsCount : parents.length,
                            itemBuilder: (context, i) {
                              if (_tab == 0 && i < _records.length) {
                                final PoolSubscriptionRecord r = _records[i];
                                return Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => _openRecord(context, r),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Row(
                                            children: [
                                              SiteFavicon(
                                                url: 'https://${r.host}',
                                                size: 18,
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  r.host,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: MediaKindOverlay(
                                            kind: mediaKindForNames([
                                              r.coverExt,
                                              r.cover,
                                            ]),
                                            child: r.cover == null
                                                ? const Center(
                                                    child: Icon(
                                                      Icons.auto_stories,
                                                    ),
                                                  )
                                                : Image.network(
                                                    r.cover!,
                                                    fit: BoxFit.cover,
                                                    width: double.infinity,
                                                    headers: mediaHttpHeaders(
                                                      r.cover!,
                                                    ),
                                                    errorBuilder: (_, _, _) =>
                                                        const Center(
                                                          child: Icon(
                                                            Icons.broken_image,
                                                          ),
                                                        ),
                                                  ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: Text(
                                            [
                                              poolSubscriptionTitle(
                                                r.poolKey,
                                                stored: r.title,
                                              ),
                                              if (r.artist != null) r.artist!,
                                              if (r.count != null &&
                                                  r.count! > 0)
                                                '${r.count} pages',
                                            ].join(' · '),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }
                              final SourcedPost item = _tab == 0
                                  ? poolsRelated[i - _records.length]
                                  : parents[i];
                              final String key = comicKeyForPost(item.post)!;
                              return Card(
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () => _open(context, item, key),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Row(
                                          children: [
                                            SiteFavicon(
                                              url: item.identity.host,
                                              size: 18,
                                            ),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                linkToDisplay(
                                                  item.identity.host,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: MediaKindOverlay(
                                          kind: postMediaKind(item.post),
                                          child: item.post.preview == null
                                              ? const Center(
                                                  child: Icon(
                                                    Icons.auto_stories,
                                                  ),
                                                )
                                              : Image.network(
                                                  item.post.preview!,
                                                  fit: BoxFit.cover,
                                                  width: double.infinity,
                                                  headers: mediaHttpHeaders(
                                                    item.post.preview!,
                                                  ),
                                                  errorBuilder: (_, _, _) =>
                                                      const Center(
                                                        child: Icon(
                                                          Icons.broken_image,
                                                        ),
                                                      ),
                                                ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Text(
                                          '${_humanTitle(item, key)} · ${_countLabel(item)}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _open(BuildContext context, SourcedPost item, String key) async {
    openComicPool(context, item, key);
  }

  Future<void> _openRecord(
    BuildContext context,
    PoolSubscriptionRecord r,
  ) async {
    // Cross-source opening: switch internally to the saved
    // identity for this host (named/session preferred)
    // instead of telling the user to switch manually.
    Identity? matchedIdentity;
    final String activeHost =
        Uri.tryParse(context.read<Client>().identity.host)?.host ?? '';
    final String bareActive = activeHost.startsWith('www.')
        ? activeHost.substring(4)
        : activeHost;
    if (bareActive != r.host) {
      try {
        final IdentityClient identities = context.read<IdentityClient>();
        final List<Identity> all = await identities.all();
        Identity? match;
        for (final Identity e in all) {
          final String h = Uri.tryParse(e.host)?.host ?? e.host;
          final String bare = h.startsWith('www.') ? h.substring(4) : h;
          if (bare != r.host) continue;
          if (match == null || (e.username != null && match.username == null)) {
            match = e;
          }
        }
        if (match == null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Add the ${r.host} source first to open this pool',
                ),
              ),
            );
          }
          return;
        }
        matchedIdentity = match;
      } on Object catch (error) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not open pool: $error')),
          );
        }
        return;
      }
    }
    if (!context.mounted) return;
    if (isTailspaceHost(r.host)) {
      final int id =
          int.tryParse(r.poolKey.replaceFirst('tailspace:', '')) ?? 0;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _wrapRecord(
            context,
            matchedIdentity,
            TailspacePoolReaderPage(
              pool: Pool(
                id: id,
                name: r.title,
                createdAt: DateTime.fromMillisecondsSinceEpoch(0),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
                description: r.artist ?? '',
                postIds: [id],
                postCount: r.count ?? 0,
                active: true,
              ),
              cover: r.cover,
              url: r.url,
            ),
          ),
        ),
      );
    } else if (r.poolKey.startsWith('sf-folder:')) {
      final SoFurryFolderPool? folder = r.url == null
          ? null
          : parseSoFurryFolderUrl(r.url!, title: r.title);
      if (folder != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _wrapRecord(
              context,
              matchedIdentity,
              SoFurryFolderPoolPage(folder: folder),
            ),
          ),
        );
      }
    } else if (r.poolKey.startsWith('fa-folder:')) {
      final FurAffinityFolder? folder = r.url == null
          ? null
          : parseFurAffinityFolderUrl(r.url!, title: r.title);
      if (folder != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _wrapRecord(
              context,
              matchedIdentity,
              FurAffinityFolderPoolPage(folder: folder),
            ),
          ),
        );
      }
    } else if (r.poolKey.startsWith('yerf-artist:')) {
      final YerfArtistPool? pool = yerfArtistPoolFromKey(
        r.poolKey,
        title: r.title,
      );
      if (pool != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _wrapRecord(
              context,
              matchedIdentity,
              YerfArtistPoolPage(
                pool: YerfArtistPool(
                  slug: pool.slug,
                  name: pool.name,
                  cover: r.cover,
                  count: r.count,
                ),
              ),
            ),
          ),
        );
      }
    } else if (r.poolKey.startsWith('flist-character:')) {
      final FListCharacterPool? pool = fListCharacterPoolFromKey(
        r.poolKey,
        title: r.title,
      );
      if (pool != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _wrapRecord(
              context,
              matchedIdentity,
              FListCharacterPoolPage(
                // Cover is the profile image, derived from
                // the name; a stored cover never overrides it.
                pool: FListCharacterPool(name: pool.name, count: r.count),
              ),
            ),
          ),
        );
      }
    } else if (r.poolKey.startsWith('comic:') ||
        r.poolKey.startsWith('series:')) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _wrapRecord(
            context,
            matchedIdentity,
            PhilomenaPoolPage(tag: r.poolKey, title: r.title),
          ),
        ),
      );
    } else if (r.poolKey.startsWith('parent:')) {
      final int root = int.tryParse(r.poolKey.substring(7)) ?? 0;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _wrapRecord(
            context,
            matchedIdentity,
            SyntheticChainPoolPage(
              title: r.title,
              rootId: root,
              poolKey: r.poolKey,
              shareUrl: r.url,
            ),
          ),
        ),
      );
    } else if (r.poolKey.startsWith('pool:')) {
      final int id = int.tryParse(r.poolKey.substring(5)) ?? 0;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _wrapRecord(
            context,
            matchedIdentity,
            PoolPage(
              pool: Pool(
                id: id,
                name: r.title,
                createdAt: DateTime.fromMillisecondsSinceEpoch(0),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
                description: r.artist ?? '',
                postIds: const [],
                postCount: r.count ?? 0,
                active: true,
              ),
            ),
          ),
        ),
      );
    }
  }
}

/// Human title for a pool subscription key, backfilling
/// legacy records stored with the raw key as title
/// (`tailspace:6096`, `pool:44148`, `comic:a_storm's_lullaby`).
String poolSubscriptionTitle(String poolKey, {String? stored}) {
  if (stored != null && stored.isNotEmpty && stored != poolKey) {
    return stored;
  }
  final int split = poolKey.indexOf(':');
  if (split < 0) return poolKey;
  final String kind = poolKey.substring(0, split);
  final String rest = poolKey.substring(split + 1);
  return switch (kind) {
    'comic' || 'series' => rest.replaceAll('_', ' '),
    'pool' => 'Pool $rest',
    'tailspace' => 'Tailspace comic $rest',
    'parent' => 'Comic $rest',
    'fa-folder' => 'FurAffinity folder ${rest.split(':').last}',
    'sf-folder' => 'SoFurry folder ${rest.split(':').last}',
    'yerf-artist' => rest,
    'flist-character' => Uri.decodeComponent(rest),
    _ => poolKey,
  };
}

/// §325 Comic Updates: pools/parents with new pages from
/// artists followed on the source itself (the Post Updates
/// listing, split Pools/Parents with the §314 logic — one
/// view at a time, parents never fill Pools). Grid like
/// Gallery Comics Timeline.
class FollowedComicUpdatesPage extends StatefulWidget {
  const FollowedComicUpdatesPage({super.key, required this.tags});

  /// The followed-artists listing tags for this source
  /// (see followedSectionForHost); empty for Bluesky, whose
  /// followed stream is its own timeline query.
  final String tags;

  @override
  State<FollowedComicUpdatesPage> createState() =>
      _FollowedComicUpdatesPageState();
}

class _FollowedComicUpdatesPageState extends State<FollowedComicUpdatesPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return RouterDrawerEntry<FollowedComicUpdatesPage>(
      child: FilterControllerProvider(
        create: (_) => PostFilter(client),
        keys: (_) => [client],
        child: AdaptiveScaffold(
          appBar: DefaultAppBar(title: Text(context.tr('Comic Updates'))),
          drawer: routerDrawerFor(context),
          // §349 the grid reads TileLayout.of(context); without
          // this ancestor selecting Parents (non-empty grid)
          // crashed to a grey screen while empty Pools painted.
          body: TileLayout(
            child: ValueListenableBuilder<bool>(
              valueListenable: nsfwHiddenSwitch,
              builder: (context, _, _) {
                final query = isFurAffinityHost(client.identity.host)
                    ? client.posts.useFurAffinityWatched()
                    : isBlueskyHost(client.identity.host)
                    ? client.posts.useTimeline()
                    : client.posts.useByTags(tags: [widget.tags]);
                return PagedQueryBuilder(
                  query: query,
                  getItem: (id) => client.posts.useGet(id: id, vendored: true),
                  builder: (context, state) => QueryFilter(
                    state: state,
                    builder: (context, state) {
                      final List<Post> posts = [
                        for (final page in state.paging.pages ?? const [])
                          ...page,
                      ];
                      final split = comicsTimelineSplit([
                        for (final Post post in posts)
                          if (comicKeyForPost(post) != null)
                            (post: post, identity: client.identity),
                      ]);
                      final groups = _tab == 0 ? split.pools : split.parents;
                      return PullToRefresh(
                        onRefresh: query.invalidate,
                        child: CustomScrollView(
                          primary: true,
                          slivers: [
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  4,
                                ),
                                child: SegmentedButton<int>(
                                  segments: [
                                    ButtonSegment(
                                      value: 0,
                                      label: SegmentCountLabel(
                                        'Pools',
                                        split.pools.length,
                                      ),
                                      icon: const Icon(Icons.auto_stories),
                                    ),
                                    ButtonSegment(
                                      value: 1,
                                      label: SegmentCountLabel(
                                        'Parents',
                                        split.parents.length,
                                      ),
                                      icon: const Icon(Icons.account_tree),
                                    ),
                                  ],
                                  selected: {_tab},
                                  onSelectionChanged: (selection) =>
                                      setState(() => _tab = selection.first),
                                ),
                              ),
                            ),
                            if (state.paging.isLoading)
                              const SliverToBoxAdapter(
                                child: LinearProgressIndicator(),
                              ),
                            if (state.paging.error != null && groups.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        context.tr(
                                          'Could not load comic updates: ${state.paging.error}',
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton(
                                        onPressed: query.invalidate,
                                        child: Text(context.tr('Retry')),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else if (groups.isEmpty)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Text(
                                    state.paging.isLoading
                                        ? 'Loading comic updates…'
                                        : _tab == 0
                                        ? 'No pool updates from artists '
                                              'you follow yet.'
                                        : 'No parent/children comic '
                                              'updates from artists you '
                                              'follow yet.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              )
                            else
                              SliverPadding(
                                padding: defaultActionListPadding,
                                sliver: SliverGrid(
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: TileLayout.of(
                                          context,
                                        ).crossAxisCount,
                                        childAspectRatio:
                                            1 /
                                            TileLayout.of(
                                              context,
                                            ).tileHeightFactor,
                                        mainAxisSpacing: 4,
                                        crossAxisSpacing: 4,
                                      ),
                                  delegate: SliverChildBuilderDelegate((
                                    context,
                                    index,
                                  ) {
                                    final group = groups[index];
                                    return _ComicGroupGridTile(
                                      item: group.item,
                                      poolKey: group.key,
                                      newPages: group.newPages,
                                    );
                                  }, childCount: groups.length),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
