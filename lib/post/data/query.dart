import 'dart:math';

import 'package:e1547/logs/logs.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';

final Expando<QueryLoader<int, Post>> _postLoaders = Expando();

/// §1025 (Okami, 2026-12-25 20:03 CST): several sources
/// answered an empty first page on entry and only loaded
/// after a manual reload — the first request warms the
/// session/clearance and the identical second one returns
/// posts. Retry an empty page 1 exactly once, bounded,
/// never a loop; a still-empty retry is the honest empty,
/// and later pages never retry (their empty is the end).
Future<List<int>> retryEmptyFirstPostPage(
  int page,
  Future<List<int>> Function() fetch, {
  Duration delay = const Duration(milliseconds: 700),
}) async {
  final List<int> first = await fetch();
  if (page != 1 || first.isNotEmpty) return first;
  await Future<void>.delayed(delay);
  final List<int> second = await fetch();
  Logger('PostPage').info('PostPage leg', {
    'outcome': second.isEmpty ? 'empty-after-retry' : 'retry-loaded',
    'posts': second.length,
  });
  return second;
}

/// §1271 (Okami 2026-12-31 08:44 CST, PC build
/// §1251–§1265: «Revise itaku, la feed de home y hot
/// no se actualiza»): a stored Itaku infinite query
/// revalidates by refetching *every* loaded page in
/// sequence (cached_query InfiniteFetch), each page
/// a list call plus detail enrichment — the burst
/// that trips Itaku's 429 (§1270 log: Home pages
/// 1–5, then Hot failed). When that refetch fails,
/// the error keeps the stored pages painted, so
/// Home/Hot look frozen on last night's posts. An
/// Itaku refresh therefore keeps only the fresh
/// first page and drops the stored rest; scrolling
/// re-pages from the fresh cursor (§1169), and one
/// page is the whole refresh burst.
InfiniteQueryData<List<int>, int>? itakuFirstPageOnlyRefetch(
  List<int> page,
  InfiniteQueryData<List<int>, int> currentResult,
  InfiniteQueryData<List<int>, int> cachedData,
) => currentResult.pages.length == 1 ? currentResult : null;

extension PostQuerying on PostClient {
  static const queryDomain = 'posts';

  List<Object> get queryKey => dio.identityQueryKey(queryDomain);

  CachedQuery get queryCache => dio.queryCache!;

  QueryBridge<Post, int> get postCache => queryCache.bridge(
    queryKey,
    fromJson: Post.fromJson,
    // A FurAffinity list page carries thumbnail partials: saving
    // one must never overwrite the full submission a detail fetch
    // already cached (that is how the detail kept showing the
    // enlarged thumb, epoch date and 0 B).
    merge: isFurAffinityHost(identity.host)
        ? (existing, incoming) =>
              isFurAffinityPartialPost(incoming) &&
                  !isFurAffinityPartialPost(existing)
              ? existing
              : incoming
        : isFursuitDbHost(identity.host)
        ? (existing, incoming) =>
              isFursuitDbPartialPost(incoming) &&
                  !isFursuitDbPartialPost(existing)
              ? existing
              : incoming
        : isTailspaceHost(identity.host)
        ? (existing, incoming) =>
              isTailspacePartialPost(incoming) &&
                  !isTailspacePartialPost(existing)
              ? existing
              : incoming
        : isWildDreamHost(identity.host)
        ? (existing, incoming) =>
              isWildDreamPartialPost(incoming) &&
                  !isWildDreamPartialPost(existing)
              ? existing
              : incoming
        : isBoothHost(identity.host)
        ? (existing, incoming) =>
              isBoothPartialPost(incoming) && !isBoothPartialPost(existing)
              ? existing
              : incoming
        : isItchHost(identity.host)
        ? (existing, incoming) =>
              isItchPartialPost(incoming) && !isItchPartialPost(existing)
              ? existing
              : incoming
        : isSoFurryHost(identity.host)
        ? (existing, incoming) {
            if (isSoFurryPartialPost(incoming) &&
                !isSoFurryPartialPost(existing)) {
              return existing;
            }
            // Detail must not erase the list thumbnail or
            // downgrade a known video/music post to its JPG
            // cover (SoFurry phone evidence 2026-12-09).
            final String? preview =
                soFurryImagePreview(incoming.preview) ??
                soFurryImagePreview(existing.preview) ??
                soFurryImagePreview(existing.sample);
            final String? sample =
                soFurryImagePreview(incoming.sample) ??
                preview ??
                soFurryImagePreview(existing.sample);
            final bool keepExt =
                existing.contentType != GalleryContentType.image &&
                incoming.contentType == GalleryContentType.image;
            return incoming.copyWith(
              preview: preview,
              sample: sample,
              ext: keepExt ? existing.ext : incoming.ext,
              file: keepExt && incoming.type == PostType.image
                  ? existing.file
                  : incoming.file,
            );
          }
        : isPixivHost(identity.host)
        ? (existing, incoming) =>
              isPixivPartialPost(incoming) && !isPixivPartialPost(existing)
              ? existing
              : incoming
        : isAnthroArtHost(identity.host)
        ? (existing, incoming) =>
              isAnthroArtPartialPost(incoming) &&
                  !isAnthroArtPartialPost(existing)
              ? existing
              : incoming
        : isDeviantArtHost(identity.host)
        ? (existing, incoming) =>
              isDeviantArtPartialPost(incoming) &&
                  !isDeviantArtPartialPost(existing)
              ? existing
              : incoming
        // §925: a Newgrounds cover-only card must
        // never overwrite the resolved movie/audio.
        : isNewgroundsHost(identity.host)
        ? (existing, incoming) =>
              isNewgroundsPartialPost(incoming) &&
                  !isNewgroundsPartialPost(existing)
              ? existing
              : incoming
        // §1050: an nhentai list card (no tags) must
        // never overwrite the detail already cached.
        : isNhentaiHost(identity.host)
        ? (existing, incoming) =>
              isNhentaiPartialPost(incoming) && !isNhentaiPartialPost(existing)
              ? existing
              : incoming
        // §1072: an HentaiDB listing book card must
        // never overwrite the detail already cached.
        : isHentaiDbHost(identity.host)
        ? (existing, incoming) =>
              isHentaiDbPartialPost(incoming) &&
                  !isHentaiDbPartialPost(existing)
              ? existing
              : incoming
        // §1188: a Nyiff list card (no tags) must
        // never overwrite the detail already cached.
        : isNyiffHost(identity.host)
        ? (existing, incoming) =>
              isNyiffPartialPost(incoming) && !isNyiffPartialPost(existing)
              ? existing
              : incoming
        // §1395: a Ver listing card must never
        // overwrite the detail already cached.
        : isVerComicsPornoHost(identity.host) ||
              isVerMangaPornoHost(identity.host)
        ? (existing, incoming) =>
              isVerPartialPost(incoming) && !isVerPartialPost(existing)
              ? existing
              : incoming
        // §1280: a LionWebsite card (no pages) must
        // never overwrite the detail already cached.
        : isLionWebsiteHost(identity.host)
        ? (existing, incoming) =>
              isLionWebsitePartialPost(incoming) &&
                  !isLionWebsitePartialPost(existing)
              ? existing
              : incoming
        // §1097: a Hanimu list card must never
        // overwrite the detail already cached.
        : isHanimuHost(identity.host)
        ? (existing, incoming) =>
              isHanimuPartialPost(incoming) && !isHanimuPartialPost(existing)
              ? existing
              : incoming
        // §672: EH/EX pool thumbs must never overwrite the
        // full page detail already cached.
        : isEhentaiFamilyHost(identity.host)
        ? (existing, incoming) {
            if (isEhentaiPartialPost(incoming) &&
                !isEhentaiPartialPost(existing)) {
              return existing;
            }
            // §764: a thumb-less EH/EX partial must never
            // overwrite a cached post that has a thumb
            // (grid broken-image icons while the reader,
            // resolving the full page, loaded).
            if (incoming.preview == null &&
                incoming.sample == null &&
                incoming.file == null &&
                existing.preview != null) {
              return incoming.copyWith(
                preview: existing.preview,
                sample: existing.sample,
                file: existing.file,
              );
            }
            return incoming;
          }
        : null,
  );

  QueryBridge<PartialPost, int> get partialPostCache => queryCache.bridge([
    ...queryKey,
    'partial',
  ], fromJson: PartialPost.fromJson);

  QueryLoader<int, Post> get postLoader => _postLoaders[this] ??= postCache
      .loader((ids) => byIds(ids: ids, hidden: true), limit: maxPageLimit);

  bool get _isPartialDetailHost =>
      isFurAffinityHost(identity.host) ||
      isFursuitDbHost(identity.host) ||
      isTailspaceHost(identity.host) ||
      isWildDreamHost(identity.host) ||
      isBoothHost(identity.host) ||
      isItchHost(identity.host) ||
      isSoFurryHost(identity.host) ||
      // List/ranking cards are partials on these too: opening
      // the detail must fetch the full post, never serve the
      // seeded card from the stale window (Pixiv phone
      // evidence 2026-12-07: 0/0, epoch, no tags).
      isPixivHost(identity.host) ||
      isAnthroArtHost(identity.host) ||
      isInkbunnyHost(identity.host) ||
      isRule34Host(identity.host) ||
      isFurPicHost(identity.host) ||
      isCustomHostGalleryHost(identity.host) ||
      isDeviantArtHost(identity.host) ||
      // §672: EH/EX detail was missing here, so useGet served
      // the cached pool thumb as a successful query and the
      // metadata skeleton never ended (sharp page, skeleton
      // tags/author, Okami 2026-12-17). Direct get() fetches
      // gallery metadata + full page or surfaces Retry.
      isEhentaiFamilyHost(identity.host) ||
      // §925: Newgrounds movie/audio detail resolves
      // its media file on open, never the seeded card.
      isNewgroundsHost(identity.host) ||
      // §1050: nhentai list cards carry no tags or
      // artist; detail fetches on open, never the
      // seeded card (Okami: «No aparecen los tags»).
      isNhentaiHost(identity.host) ||
      // §1188: Nyiff list cards carry no tags;
      // detail fetches on open, never the card.
      isNyiffHost(identity.host) ||
      // §1280: LionWebsite cards carry no pages.
      isLionWebsiteHost(identity.host) ||
      // §1280: Yiff Party cards carry no tags.
      isYiffPartyHost(identity.host) ||
      // §1072: HentaiDB manga list cards carry no
      // tags/description/pages; detail fetches on open.
      isHentaiDbHost(identity.host) ||
      // §1097: Hanimu list cards carry no tags;
      // detail fetches on open, never the card.
      isHanimuHost(identity.host) ||
      // §1437 (Okami 2027-01-02 01:38 CST, Android
      // build §1407–§1432: «Vercomicsporno y
      // vermangaporno sigue sin tags ni artista»,
      // detalle «no artist» sin tags ambas hermanas):
      // §1395 wired gallery/loading/merge but not this
      // gate, so useGet served the seeded listing card
      // from the stale window as a successful query
      // and the detail fetch (tags/artist/pages)
      // never ran — the nhentai §1050 shape.
      isVerComicsPornoHost(identity.host) ||
      isVerMangaPornoHost(identity.host) ||
      isYerfHost(identity.host) ||
      isRedditHost(identity.host);

  Query<Post> useGet({required int id, bool? vendored}) => Query(
    cache: queryCache,
    key: [...queryKey, id],
    // FurAffinity detail reads go straight to get(): the batch
    // loader swallows per-id failures (byIds skips unavailable
    // submissions), which left the cached list partial on screen
    // with no error and no retry. A direct fetch replaces the
    // partial with the full submission or surfaces the failure.
    queryFn: _isPartialDetailHost
        ? () => get(id: id)
        : () => postLoader.require(id),
    // A list page seeds this same key with a partial post. With
    // the default stale window, opening the detail right after
    // the grid loaded returned that partial as a successful
    // query without fetching, and the loading page rendered it
    // as "Post not found". Partial-detail sources always fetch
    // the full post on open.
    config: postCache.getConfig(
      vendored: vendored,
      staleDuration: _isPartialDetailHost ? Duration.zero : null,
    ),
  );

  Query<List<PartialPost>> useArtistRecommendations({
    required int id,
    List<String> artistQueries = const [],
  }) => Query(
    cache: queryCache,
    key: [
      ...queryKey,
      'recommendations',
      'artist',
      id,
      artistQueries.join('|'),
    ],
    queryFn: () async {
      final List<PartialPost> posts = await artistRecommendations(
        id: id,
        artistQueries: artistQueries,
      );
      partialPostCache.savePage(posts);
      return posts;
    },
  );

  InfiniteQuery<List<int>, int> usePageOfIds({required List<int> ids}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, 'page_of_ids', ids.join(',')],
        getNextArg: (state) => state == null || state.args.isEmpty ? 1 : null,
        config: pagedIdConfig(),
        queryFn: (_) => byIds(ids: ids).then(postCache.savePage),
      );

  InfiniteQuery<List<int>, int> usePage({required QueryMap? query}) {
    final normalized = _normalize(query);
    final tags = TagMap(normalized?['tags']);
    final order = tags['order'];
    final username = identity.username;

    // §505: itch collections page through the official API
    // in _searchItch (pool:<id>); useByPool + byIds dropped
    // every game whose URL was never cached ("No posts").
    if (tags.length == 2 && order == 'pool' && !isItchHost(identity.host)) {
      final poolId = int.tryParse(tags['pool'] ?? '');
      if (poolId != null) return useByPool(id: poolId);
    }
    if (tags['id'] case final id? when tags.length == 1 && id.contains(',')) {
      final List<int?> ids = id.split(',').map(int.tryParse).toList();
      if (!ids.contains(null)) return usePageOfIds(ids: ids.nonNulls.toList());
    }
    if (tags.length == 2 && order == 'id') {
      final parentId = int.tryParse(tags['parent'] ?? '');
      if (parentId != null) return useByParent(id: parentId);
    }
    if (tags.length == 2 &&
        order == 'fav' &&
        username != null &&
        tags['fav'] == username) {
      return useFavorites();
    }

    return _usePage(query: normalized);
  }

  /// Server-side NSFW-off searches (Danbooru `rating:s`,
  /// Philomena tag exclusions, Pixiv safe mode) must not share
  /// cached pages with NSFW-on searches: toggling the switch
  /// selects the other cache entry and restores its content.
  String get _nsfwCacheKey => nsfwHiddenSwitch.value ? 'nsfw-off' : 'nsfw-on';

  QueryMap? _normalize(QueryMap? query) {
    final tags = TagMap(query?['tags']);
    if (tags.length != 1) return query;
    if (tags['order'] != null) return query;

    if (int.tryParse(tags['pool'] ?? '') != null) {
      tags['order'] = 'pool';
      return {...?query, 'tags': tags.toString()};
    }
    final username = identity.username;
    if (username != null && tags['fav'] == username) {
      tags['order'] = 'fav';
      return {...?query, 'tags': tags.toString()};
    }
    return query;
  }

  InfiniteQuery<List<int>, int> _usePage({required QueryMap? query}) {
    // The FurAffinity empty Gallery home used to be watched
    // submissions and is now global Recent Submissions: a distinct
    // key keeps a stored watched page from posing as the home.
    final bool faRecent =
        isFurAffinityHost(identity.host) &&
        (query?['tags'] ?? '').trim().isEmpty;
    // §1192: Itaku Home showed stale rows instead of the
    // site's Newest; a distinct key keeps the stored
    // (1-day) page from posing as the newest Home.
    // §1271: key bumped again — pages stored by the
    // §1251–§1265 build (whose all-pages refetch died
    // on 429 and kept painting them) must not pose as
    // the current Home/Hot feed either.
    // §1276: bumped once more — §1266–§1275 pages
    // served no NSFW and must not pose as the
    // NSFW-inclusive feed.
    // §1323: bumped again — stored Hot pages were
    // Newest repeated / failed all-time `-num_likes`
    // and must not pose as Trending
    // (`-hotness_score` + `date_range=3_days`).
    final bool itakuNewest = isItakuHost(identity.host);
    return InfiniteQuery<List<int>, int>(
      cache: queryCache,
      key: [
        ...queryKey,
        if (faRecent) 'fa-recent',
        if (itakuNewest) 'itaku-feed-1323',
        _nsfwCacheKey,
        query,
      ],
      getNextArg: (state) => state.nextPage,
      // §1271: refresh = fresh first page only, never
      // an all-pages burst into the rate limit.
      onPageRefetched: itakuNewest ? itakuFirstPageOnlyRefetch : null,
      config: pagedIdConfig(),
      queryFn: (page) => retryEmptyFirstPostPage(
        page,
        () => this.page(page: page, query: query).then(postCache.savePage),
      ),
    );
  }

  /// Watched submissions on FurAffinity, for the viewer Timeline:
  /// the Gallery home is global Recent Submissions, so watched
  /// artists live here (and in the Feeds FurAffinity feed).
  InfiniteQuery<List<int>, int> useFurAffinityWatched() =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, 'fa-watched'],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (page) => retryEmptyFirstPostPage(
          page,
          () => furAffinityHomeFeed(page: page).then(postCache.savePage),
        ),
      );

  InfiniteQuery<List<int>, int> useFavorites() => InfiniteQuery<List<int>, int>(
    cache: queryCache,
    key: [...queryKey, 'favorites', _nsfwCacheKey],
    getNextArg: (state) => state.nextPage,
    // §1271: same first-page-only refresh on Itaku
    // Favorites (sibling of Home/Hot, same 429 burst).
    onPageRefetched: isItakuHost(identity.host)
        ? itakuFirstPageOnlyRefetch
        : null,
    config: pagedIdConfig(),
    queryFn: (page) => retryEmptyFirstPostPage(
      page,
      () => favorites(page: page).then(postCache.savePage),
    ),
  );

  InfiniteQuery<List<int>, int> useByPool({required int id}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, 'by_pool', id],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (page) async {
          final poolQuery = pools.useGet(id: id);
          await poolQuery.fetch();
          final pool = poolQuery.state.data;
          if (pool == null) return const [];
          final perPage = traits.value.perPage ?? 75;
          final ids = pool.postIds;
          final lower = (page - 1) * perPage;
          if (lower >= ids.length) return const [];
          final slice = ids.sublist(lower, min(lower + perPage, ids.length));
          final fetched = await byIds(ids: slice);
          return postCache.savePage(fetched);
        },
      );

  InfiniteQuery<List<int>, int> useByParent({required int id}) {
    final QueryMap query = {'tags': 'parent:$id order:id'};
    final List<int> children =
        postCache.get(id)?.relationships.children ?? const [];
    return InfiniteQuery<List<int>, int>(
      cache: queryCache,
      key: [...queryKey, _nsfwCacheKey, query],
      getNextArg: (state) {
        if (state == null || state.args.isEmpty) return 1;
        if (children.isNotEmpty && children.length <= maxPageLimit) {
          return null;
        }
        return state.nextPage;
      },
      config: pagedIdConfig(),
      queryFn: (page) => retryEmptyFirstPostPage(
        page,
        () => this
            .page(page: page, limit: maxPageLimit, query: query)
            .then(postCache.savePage),
      ),
    );
  }

  InfiniteQuery<List<int>, int> useTimeline() => InfiniteQuery<List<int>, int>(
    cache: queryCache,
    key: [...queryKey, 'timeline', _nsfwCacheKey],
    getNextArg: (state) => state.nextPage,
    config: pagedIdConfig(),
    queryFn: (page) => retryEmptyFirstPostPage(
      page,
      () => timelinePage(page: page).then(postCache.savePage),
    ),
  );

  InfiniteQuery<List<int>, int> useByTags({required List<String> tags}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, 'by_tags', _nsfwCacheKey, tags],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (page) => retryEmptyFirstPostPage(
          page,
          () => byTags(tags: tags, page: page).then(postCache.savePage),
        ),
      );

  Query<List<Post>> useByIds({required List<int> ids}) => Query(
    cache: queryCache,
    key: [...queryKey, 'ids', ids],
    queryFn: () => byIds(ids: ids, hidden: true).then((fetched) {
      postCache.savePage(fetched);
      return fetched;
    }),
  );

  Mutation<void, PostEdit> useUpdate({required int id}) => Mutation(
    mutationFn: (edit) {
      final body = edit.toForm();
      if (body == null) return Future.value();
      return postCache.optimistic(
        id,
        edit.applyTo,
        () => update(id: id, data: body),
      );
    },
    onSuccess: (_, _) => get(id: id).then(postCache.set).ignore(),
  );

  Mutation<void, VoteRequest> useVote({required int id}) => Mutation(
    mutationFn: (p) {
      final (:upvote, :replace) = p;
      return postCache.optimistic(
        id,
        (post) => post.withVote(upvote: upvote, replace: replace),
        () => vote(id: id, upvote: upvote, replace: replace),
      );
    },
  );

  Mutation<void, int> useAddFavorite() =>
      Mutation(mutationFn: (postId) => setFavorite(postId, liked: true));

  Mutation<void, int> useRemoveFavorite() =>
      Mutation(mutationFn: (postId) => setFavorite(postId, liked: false));

  /// §650: idempotent like/unlike on this exact account,
  /// shared by tile, detail and playback bar. Updates the
  /// shared [PostFavoriteState] and this client's post
  /// cache optimistically; already-liked is success, and
  /// a write that errors after the server saved it is
  /// verified against the post instead of reporting
  /// Failed for a favourite that exists.
  Future<void> setFavorite(int postId, {required bool liked}) async {
    final PostFavoriteState shared = PostFavoriteState.instance;
    final bool? known = shared.liked(
      host: identity.host,
      username: identity.username,
      postId: postId,
    );
    final Post? cached = postCache.get(postId);
    final bool previous = known ?? cached?.isFavorited ?? !liked;
    shared.set(
      host: identity.host,
      username: identity.username,
      postId: postId,
      liked: liked,
    );
    postCache.update(
      postId,
      (post) => post.copyWith(
        isFavorited: liked,
        favCount: post.isFavorited == liked
            ? post.favCount
            : post.favCount + (liked ? 1 : -1),
      ),
    );
    try {
      if (liked) {
        await addFavorite(postId);
      } else {
        await removeFavorite(postId);
      }
      // §1179 (Okami 2026-12-30 09:11 CST, Newgrounds
      // Favorites not updating after a like): the
      // Favorites page is a stored paged query (a day
      // of storage), so a successful like/unlike must
      // invalidate it — and any fav: search page —
      // instead of serving the pre-like list. Shared
      // by every source whose heart syncs.
      queryCache.invalidateKey([...queryKey, 'favorites']);
      for (final String nsfw in const ['nsfw-on', 'nsfw-off']) {
        queryCache.invalidateKey([
          ...queryKey,
          nsfw,
        ], where: (params) => (params['tags'] ?? '').contains('fav:'));
      }
    } on Object {
      // The server may have saved it and only the answer
      // failed (or a retry hit "already favourited"):
      // verify before calling it a failure.
      bool verified = false;
      try {
        final Post fresh = await get(id: postId);
        verified = fresh.isFavorited == liked;
        if (verified) postCache.set(fresh);
      } on Object {
        verified = false;
      }
      if (!verified) {
        shared.set(
          host: identity.host,
          username: identity.username,
          postId: postId,
          liked: previous,
        );
        postCache.update(
          postId,
          (post) => post.copyWith(
            isFavorited: previous,
            favCount: post.isFavorited == previous
                ? post.favCount
                : post.favCount + (previous ? 1 : -1),
          ),
        );
        rethrow;
      }
    }
  }
}
