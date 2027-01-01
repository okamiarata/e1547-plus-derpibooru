import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/foundation.dart';

/// §1336: marker to skip plain Dio on a known-walled ToonKotsu route.
class _ToonkotsuDioWalled implements Exception {
  const _ToonkotsuDioWalled();
}


class PoolClient {
  PoolClient({
    required this.dio,
    required this.identity,
    this.twitterRetryDelay,
    this.twitterNitterInstances,
    DeviantArtSessionStore? deviantArtSession,
    SoFurrySessionStore? soFurrySession,
  }) : deviantArtSession =
           deviantArtSession ??
           DeviantArtSessionStore(headers: identity.headers),
       soFurrySession =
           soFurrySession ?? SoFurrySessionStore(headers: identity.headers);

  final Dio dio;
  final Identity identity;

  // §1002: same ToonKotsuRead log as the post client.
  static final Logger _toonkotsuLogger = Logger('ToonKotsuRead');

  /// §1336: same Dio-wall memory as the post client —
  /// a route plain Dio already refused 401/403 goes
  /// straight to the hidden leg for 3 minutes.
  static final Map<String, DateTime> _toonkotsuDioWalledAt = {};

  /// The DeviantArt OAuth session for this identity (the Pools
  /// page lists collections/gallery folders through it).
  final DeviantArtSessionStore deviantArtSession;

  /// The SoFurry sign-in (the Pools page lists own folders).
  final SoFurrySessionStore soFurrySession;

  /// Test hooks for Twitter failover pacing/instance order.
  final TwitterRetryDelay? twitterRetryDelay;
  final List<String>? twitterNitterInstances;

  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Whether this client talks to FurAffinity instead of an
  /// e621/Danbooru host. FurAffinity has no pools.
  bool get _isFurAffinity => isFurAffinityHost(identity.host);

  /// Whether this client talks to Twitter / X instead of an
  /// e621/Danbooru host. Twitter has no pools — the Pools page
  /// lists Twitter lists instead (see [searchTwitterLists] and
  /// TWITTER.md).
  bool get _isTwitter => isTwitterHost(identity.host);

  /// Whether this client talks to DeviantArt instead of an
  /// e621/Danbooru host. DeviantArt has no pools — the Pools
  /// page lists collections and gallery folders instead.
  bool get _isDeviantArt => isDeviantArtHost(identity.host);

  /// Whether this client talks to the Yerf Historical Archive
  /// instead of an e621/Danbooru host. Yerf has no pools.
  bool get _isYerf => isYerfHost(identity.host);

  /// §678 Yerf VCL: pools exist in its API but are not
  /// wired yet; answer honestly instead of the generic
  /// Danbooru route's 404.
  bool get _isYerfVcl => isYerfVclHost(identity.host);

  /// §689/§887 Pawchive: no site pools, so a post with
  /// several images is its pool (Okami 2026-12-21:
  /// «No muestra pools aunque hay post con varias
  /// imagenes» — page() had no Pawchive branch and fell
  /// through to the generic `/pools.json`).
  bool get _isPawchive => isPawchiveHost(identity.host);

  bool get _isVerComicsPorno => isVerComicsPornoHost(identity.host);

  bool get _isVerMangaPorno => isVerMangaPornoHost(identity.host);

  bool get _isNhentai => isNhentaiHost(identity.host);

  bool get _isNyiff => isNyiffHost(identity.host);

  bool get _isLionWebsite => isLionWebsiteHost(identity.host);

  bool get _isTmoHentai => isTmoHentaiHost(identity.host);

  bool get _isComix => isComixHost(identity.host);

  bool get _isBatCave => isBatCaveHost(identity.host);

  bool get _isMyGallery => isMyGalleryHost(identity.host);

  bool get _isHentaiDb => isHentaiDbHost(identity.host);

  bool get _isHanimu => isHanimuHost(identity.host);

  /// §679 IWIFTP folders are browsed with folder:<path>
  /// search, not pools.
  bool get _isIwiftp => isIwiftpHost(identity.host);

  bool get _isBluesky => isBlueskyHost(identity.host);

  bool get _isPixiv => isPixivHost(identity.host);

  bool get _isReddit => isRedditHost(identity.host);

  bool get _isAnthroArt => isAnthroArtHost(identity.host);

  bool get _isInkbunny => isInkbunnyHost(identity.host);

  bool get _isRule34 => isRule34Host(identity.host);

  bool get _isWeasyl => isWeasylHost(identity.host);

  bool get _isItaku => isItakuHost(identity.host);

  bool get _isKomga => isKomgaIdentity(identity.headers);

  bool get _isMangaDex => isMangaDexHost(identity.host);

  /// §694 ToonKotsu: manga are pools, chapters pool posts.
  bool get _isToonkotsu => isToonkotsuHost(identity.host);

  String get _komgaBase =>
      normalizeKomgaServerUrl(identity.host) ?? identity.host;

  bool get _isEhentai => isEhentaiFamilyHost(identity.host);

  bool get _isFursuitDb => isFursuitDbHost(identity.host);

  bool get _isTailspace => isTailspaceHost(identity.host);

  bool get _isFurPic => isFurPicHost(identity.host);

  bool get _isCustomHost => isCustomHostGalleryHost(identity.host);

  bool get _isWildDream => isWildDreamHost(identity.host);

  bool get _isBooth => isBoothHost(identity.host);

  bool get _isItch => isItchHost(identity.host);

  bool get _isSoFurry => isSoFurryHost(identity.host);

  bool get _isFList => isFListHost(identity.host);

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  /// Dates of Philomena pools (comic:/series: tags) by tag name: the
  /// newest (or oldest) image date of each pool. Filled by the Pools
  /// page — the OR search dates the most active pools exactly, the
  /// background fill dates the rest — so a revisit re-sorts from the
  /// cache without new lookups. Only dates that were actually read
  /// are stored: a failed lookup stays missing and is retried on the
  /// next page load.
  final Map<String, DateTime> philomenaPoolDates = {};

  /// Bumps whenever the background fill adds new pool dates; the
  /// Pools page re-sorts when it changes.
  final ValueNotifier<int> philomenaPoolDatesVersion = ValueNotifier(0);

  Future<Pool> get({required int id, CancelToken? cancelToken}) {
    if (_isTwitter) {
      // Twitter has no pools.
      throw UnsupportedError('Pools are not available on Twitter / X.');
    }
    if (_isDeviantArt) {
      throw UnsupportedError(
        'Pools are not available on DeviantArt; collections and gallery folders are on the Pools page.',
      );
    }
    if (_isYerf) {
      // Yerf has no pools.
      throw UnsupportedError('Pools are not available on Yerf.');
    }
    if (_isYerfVcl) {
      throw UnsupportedError(
        'Yerf VCL pools are not wired in the app yet; '
        'search by tag or artist instead.',
      );
    }
    if (_isPawchive) {
      return _getPawchivePool(id: id, cancelToken: cancelToken);
    }
    if (_isIwiftp) {
      throw UnsupportedError(
        'IWIFTP folders are not pools: search '
        'folder:<path> (for example folder:Furry/Comics) '
        'or plain words instead.',
      );
    }
    if (_isBluesky) {
      throw UnsupportedError('Pools are not available on Bluesky.');
    }
    if (_isPixiv) {
      throw UnsupportedError('Pools are not available on Pixiv.');
    }
    if (_isReddit) {
      throw UnsupportedError('Pools are not available on Reddit.');
    }
    if (_isAnthroArt) {
      throw UnsupportedError('Pools are not available on anthro.art.');
    }
    if (_isInkbunny) {
      return _getInkbunnyPool(id: id, cancelToken: cancelToken);
    }
    if (_isRule34) {
      throw UnsupportedError(
        'Pools are not available on Rule34 (Kurosearch) in the app: '
        'search by tags or parent:<id> instead.',
      );
    }
    if (_isWeasyl) {
      throw UnsupportedError(
        'Pools are not available on Weasyl in the app: '
        'browse the artist gallery instead.',
      );
    }
    if (_isItaku) {
      return _getItakuPool(id: id, cancelToken: cancelToken);
    }
    if (_isKomga) {
      return _getKomgaPool(id: id, cancelToken: cancelToken);
    }
    if (_isMangaDex) {
      return _getMangaDexPool(id: id, cancelToken: cancelToken);
    }
    if (_isToonkotsu) {
      return _getToonkotsuPool(id: id, cancelToken: cancelToken);
    }
    if (_isVerMangaPorno) {
      return _getVerMangaPornoPool(id: id, cancelToken: cancelToken);
    }
    if (_isVerComicsPorno) {
      return _getVerComicsPornoPool(id: id, cancelToken: cancelToken);
    }
    if (_isNhentai) {
      return _getNhentaiPool(id: id, cancelToken: cancelToken);
    }
    if (_isNyiff) {
      return _getNyiffPool(id: id, cancelToken: cancelToken);
    }
    if (_isLionWebsite) {
      return _getLionWebsitePool(id: id, cancelToken: cancelToken);
    }
    if (_isTmoHentai) {
      return _getTmoHentaiPool(id: id, cancelToken: cancelToken);
    }
    if (_isHentaiDb) {
      return _getHentaiDbPool(id: id, cancelToken: cancelToken);
    }
    if (_isMyGallery) {
      return _getMyGalleryPool(id: id, cancelToken: cancelToken);
    }
    if (_isBatCave) {
      return _getBatCavePool(id: id, cancelToken: cancelToken);
    }
    if (_isHanimu) {
      return _getHanimuPool(id: id, cancelToken: cancelToken);
    }
    if (_isComix) {
      return _getComixPool(id: id, cancelToken: cancelToken);
    }
    if (_isFursuitDb) {
      throw UnsupportedError('Pools are not available on db.fursuit.me.');
    }
    if (_isTailspace) {
      throw UnsupportedError('Pools are not available on Tailspace.');
    }
    if (_isFurPic) {
      throw UnsupportedError('Pools are not available on FurPic.');
    }
    if (_isEhentai) {
      return _getEhentaiPool(id: id, cancelToken: cancelToken);
    }
    if (_isCustomHost) {
      throw UnsupportedError(
        'Pools are not available on '
        '${customHostDisplayName(identity.host)}.',
      );
    }
    if (_isWildDream) {
      throw UnsupportedError(
        'WildDream pools are Collection (Comic) folders on the Pools page.',
      );
    }
    if (_isFList) {
      throw UnsupportedError(
        'F-List pools are character image pools on the Pools page.',
      );
    }
    if (_isBooth) {
      throw UnsupportedError(
        'BOOTH pools are multi-image items on the post detail.',
      );
    }
    if (_isItch) {
      return _getItchCollection(id: id, cancelToken: cancelToken);
    }
    if (_isSoFurry) {
      throw UnsupportedError(
        'Pools are not available on SoFurry; your folders are on the Pools page.',
      );
    }
    if (_isFurAffinity) {
      // FurAffinity has no pools (its folders are not pools).
      throw UnsupportedError('Pools are not available on FurAffinity.');
    }
    if (_isPhilomena) {
      return _getPhilomena(id: id, cancelToken: cancelToken);
    }
    return dio
        .get('/pools/$id.json', cancelToken: cancelToken)
        .then((response) => E621Pool.fromJson(response.data));
  }

  Future<List<Pool>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (_isPawchive) {
      return _pagePawchivePools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTwitter) {
      throw UnsupportedError('Pools are not available on Twitter / X.');
    }
    if (_isDeviantArt) {
      throw UnsupportedError(
        'Pools are not available on DeviantArt; collections and gallery folders are on the Pools page.',
      );
    }
    if (_isYerf) {
      throw UnsupportedError('Pools are not available on Yerf.');
    }
    if (_isYerfVcl) {
      throw UnsupportedError(
        'Yerf VCL pools are not wired in the app yet; '
        'search by tag or artist instead.',
      );
    }
    if (_isIwiftp) {
      throw UnsupportedError(
        'IWIFTP folders are not pools: search '
        'folder:<path> (for example folder:Furry/Comics) '
        'or plain words instead.',
      );
    }
    if (_isBluesky) {
      throw UnsupportedError('Pools are not available on Bluesky.');
    }
    if (_isPixiv) {
      throw UnsupportedError('Pools are not available on Pixiv.');
    }
    if (_isReddit) {
      throw UnsupportedError('Pools are not available on Reddit.');
    }
    if (_isAnthroArt) {
      throw UnsupportedError('Pools are not available on anthro.art.');
    }
    if (_isInkbunny) {
      throw UnsupportedError(
        'Inkbunny has no pool list in the guest API: open a '
        'pool from a submission or search pool:<id> instead.',
      );
    }
    if (_isRule34) {
      throw UnsupportedError(
        'Pools are not available on Rule34 (Kurosearch) in the app: '
        'search by tags or parent:<id> instead.',
      );
    }
    if (_isWeasyl) {
      throw UnsupportedError(
        'Pools are not available on Weasyl in the app: '
        'browse the artist gallery instead.',
      );
    }
    if (_isFursuitDb) {
      throw UnsupportedError('Pools are not available on db.fursuit.me.');
    }
    if (_isTailspace) {
      throw UnsupportedError('Pools are not available on Tailspace.');
    }
    if (_isKomga) {
      return _pageKomgaPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isToonkotsu) {
      return _pageToonkotsuPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isVerMangaPorno) {
      return _pageVerMangaPornoPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isVerComicsPorno) {
      return _pageVerComicsPornoPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isNhentai) {
      return _pageNhentaiPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isNyiff) {
      return _pageNyiffPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isLionWebsite) {
      return _pageLionWebsitePools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTmoHentai) {
      return _pageTmoHentaiPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isHentaiDb) {
      return _pageHentaiDbPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isMyGallery) {
      return _pageMyGalleryPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isBatCave) {
      return _pageBatCavePools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isHanimu) {
      return _pageHanimuPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isComix) {
      return _pageComixPools(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isMangaDex) {
      return _pageMangaDexPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isEhentai) {
      return _pageEhentaiPools(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isFurPic) {
      throw UnsupportedError('Pools are not available on FurPic.');
    }
    if (_isCustomHost) {
      throw UnsupportedError(
        'Pools are not available on '
        '${customHostDisplayName(identity.host)}.',
      );
    }
    if (_isWildDream) {
      throw UnsupportedError(
        'WildDream pools are Collection (Comic) folders on the Pools page.',
      );
    }
    if (_isFList) {
      throw UnsupportedError(
        'F-List pools are character image pools on the Pools page.',
      );
    }
    if (_isBooth) {
      throw UnsupportedError(
        'BOOTH pools are multi-image items on the post detail.',
      );
    }
    if (_isItch) {
      return _pageItchCollections(page: page, cancelToken: cancelToken);
    }
    if (_isSoFurry) {
      throw UnsupportedError(
        'Pools are not available on SoFurry; your folders are on the Pools page.',
      );
    }
    if (_isFurAffinity) {
      throw UnsupportedError('Pools are not available on FurAffinity.');
    }
    if (_isPhilomena) {
      return _pagePhilomena(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    return dio
        .get(
          '/pools.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<Pool>((e) => E621Pool.fromJson(e))
              .toList(),
        );
  }

  String get _itchApiKeyOrThrow {
    final String? key = itchApiKey(identity.headers);
    if (key == null) {
      throw const ItchException(
        'itch.io collections need sign-in: add your username '
        'and your own API key in Edit account.',
      );
    }
    return key;
  }

  Pool _itchPool(ItchCollection c, List<int> postIds) => Pool(
    id: c.id,
    name: c.title,
    createdAt: c.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: c.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    description: [
      if (c.description.isNotEmpty) c.description,
      if (c.isPrivate) 'Private collection',
      c.url,
    ].join('\n'),
    postIds: postIds,
    postCount: c.gamesCount,
    active: true,
  );

  Future<List<Pool>> _pageItchCollections({
    int? page,
    CancelToken? cancelToken,
  }) async {
    if ((page ?? 1) > 1) return const [];
    final String apiKey = _itchApiKeyOrThrow;
    final List<ItchCollection> collections = await itchApiCollections(
      dio,
      apiKey: apiKey,
      cancelToken: cancelToken,
    );
    // §505: the tile cover is the first game of the
    // collection; with no post id every tile painted gray.
    // One game per non-empty collection, in parallel; a
    // single failure never sinks the whole list.
    final List<int?> covers = await Future.wait([
      for (final ItchCollection c in collections)
        if (c.gamesCount <= 0)
          Future<int?>.value(null)
        else
          itchApiCollectionGames(
                dio,
                apiKey: apiKey,
                collectionId: c.id,
                perPage: 1,
                cancelToken: cancelToken,
              )
              .then((posts) => posts.firstOrNull?.id)
              .catchError((Object _) => null),
    ]);
    return [
      for (int i = 0; i < collections.length; i++)
        _itchPool(collections[i], [?covers[i]]),
    ];
  }

  Future<Pool> _getItchCollection({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String apiKey = _itchApiKeyOrThrow;
    final List<ItchCollection> collections = await itchApiCollections(
      dio,
      apiKey: apiKey,
      cancelToken: cancelToken,
    );
    final ItchCollection? match = collections
        .where((c) => c.id == id)
        .firstOrNull;
    // §505: every game, not just the first API page —
    // collections run past 100 (Artbook 105, 281…).
    final List<Post> games = [];
    for (int page = 1; ; page++) {
      final List<Post> batch = await itchApiCollectionGames(
        dio,
        apiKey: apiKey,
        collectionId: id,
        page: page,
        perPage: 500,
        cancelToken: cancelToken,
      );
      games.addAll(batch);
      if (batch.length < 500) break;
    }
    return _itchPool(
      match ??
          ItchCollection(
            id: id,
            title: 'Collection $id',
            url: '$itchBaseUrl/c/$id',
            gamesCount: games.length,
            isPrivate: false,
          ),
      [for (final Post g in games) g.id],
    );
  }

  Future<List<Pool>> byIds({
    required List<int> ids,
    CancelToken? cancelToken,
  }) async {
    if (_isKomga ||
        _isMangaDex ||
        _isToonkotsu ||
        _isVerComicsPorno ||
        _isVerMangaPorno ||
        _isNhentai ||
        _isNyiff ||
        _isLionWebsite ||
        _isTmoHentai ||
        _isComix ||
        _isBatCave ||
        _isMyGallery ||
        _isHentaiDb ||
        _isHanimu ||
        _isPawchive) {
      final List<Pool> pools = [];
      for (final int id in ids) {
        try {
          pools.add(await get(id: id, cancelToken: cancelToken));
        } on Object {
          continue;
        }
      }
      return pools;
    }
    if (_isEhentai) {
      final List<Pool> pools = [];
      for (final int id in ids) {
        try {
          pools.add(await get(id: id, cancelToken: cancelToken));
        } on Object {
          continue;
        }
      }
      return pools;
    }
    if (_isPhilomena) {
      // No bulk lookup: one tag search per id, skipping tags that no
      // longer resolve instead of failing the whole page.
      final List<Pool?> pools = await Future.wait(
        ids.map((id) async {
          try {
            return await get(id: id, cancelToken: cancelToken);
          } on Object catch (_) {
            return null;
          }
        }),
      );
      return pools.whereType<Pool>().toList();
    }
    return page(
      limit: ids.length,
      query: {'search[id]': ids.join(',')},
      cancelToken: cancelToken,
    );
  }

  /// The Nitter instance this identity searches Twitter through.
  String get _twitterNitterInstance => twitterNitterInstance(identity.headers);

  /// Twitter lists: `GET {instance}/search?f=lists&q=...`, the
  /// Nitter instance's HTML parsed back into lists (see
  /// [twitterListsFromHtml]).
  ///
  /// Twitter has no comics, so the Pools page lists these instead
  /// of pools: a list is a user-curated timeline, the closest
  /// Twitter equivalent of a comic/series. The search is by list
  /// name — there is no "everything" search and no per-user lists
  /// page (`/{handle}/lists` answers Nitter's "Unsupported
  /// feature" page, see TWITTER.md). Pages walk forward with the
  /// instance's `cursor` (the "Load more" link), like the post
  /// search. A bot-challenge page, a refusal, or a server error
  /// becomes a readable error telling the user the instance did
  /// not answer and can be changed in the source's settings.
  Future<({List<TwitterList> lists, String? nextCursor})> searchTwitterLists({
    required String query,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    if (!_isTwitter) {
      throw UnsupportedError(
        'Twitter lists are only available on Twitter / X.',
      );
    }
    final String q = query.trim();
    // An empty query matches nothing on Twitter (there is no
    // "everything" search), so it returns no lists instead of
    // erroring — the same rule as the post search.
    if (q.isEmpty) return (lists: const <TwitterList>[], nextCursor: null);
    try {
      final fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: _twitterNitterInstance,
        path: '/search',
        queryParameters: {
          'f': 'lists',
          'q': q,
          if (cursor != null) 'cursor': cursor,
        },
        cancelToken: cancelToken,
        instances: twitterNitterInstances,
        delay: twitterRetryDelay ?? Future.delayed,
        parse: twitterListsFromHtml,
      );
      return fetched.value;
    } on TwitterNitterFailoverException catch (e) {
      throw UnsupportedError(e.message);
    } on DioException catch (e) {
      throw UnsupportedError(_twitterNitterError(e, _twitterNitterInstance));
    }
  }

  /// The timeline of a Twitter list: `GET {instance}/i/lists/{id}`.
  /// A list page is a standard Nitter timeline, so its items are
  /// parsed with the search parser ([twitterSearchPageFromHtml]) —
  /// media URLs included (the round 24 relative-URL fix applies
  /// here too). Pages walk forward with the instance's `cursor`
  /// (the "Load more" link), like the post search. Errors are the
  /// same readable instance errors as [searchTwitterLists].
  Future<({List<Post> posts, String? nextCursor})> twitterListTimeline({
    required int id,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    if (!_isTwitter) {
      throw UnsupportedError(
        'Twitter lists are only available on Twitter / X.',
      );
    }
    try {
      final fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: _twitterNitterInstance,
        path: '/i/lists/$id',
        queryParameters: {if (cursor != null) 'cursor': cursor},
        cancelToken: cancelToken,
        instances: twitterNitterInstances,
        delay: twitterRetryDelay ?? Future.delayed,
        parse: twitterSearchPageFromHtml,
      );
      return (
        posts: fetched.value.posts.where((post) => post.file != null).toList(),
        nextCursor: fetched.value.nextCursor,
      );
    } on TwitterNitterFailoverException catch (e) {
      throw UnsupportedError(e.message);
    } on DioException catch (e) {
      throw UnsupportedError(_twitterNitterError(e, _twitterNitterInstance));
    }
  }

  /// A readable error for a Nitter request that did not answer:
  /// the instance is down, rate-limited, or challenging, and the
  /// user can switch instances in the source's settings. Mirrors
  /// `PostClient._twitterSearchError`.
  String _twitterNitterError(DioException e, String instance) {
    final int? status = e.response?.statusCode;
    if (status == 403 || status == 429) {
      return 'The Nitter instance refused the request (HTTP $status, '
          'bot check). $twitterNitterInstanceHelp';
    }
    if (status != null) {
      return 'The Nitter instance answered with HTTP $status. '
          '$twitterNitterInstanceHelp';
    }
    return 'Could not reach the Nitter instance $instance: '
        '${e.message ?? e.type.name}. $twitterNitterInstanceHelp';
  }

  /// Philomena has no pools, so the Pools page lists `comic:` and
  /// `series:` tags as pools (see `PhilomenaPool`). The tag search
  /// sorts by image count descending by default, which is the order
  /// the page shows; a name search matches inside the tag name
  /// (`comic:*<name>*`). The `updated_at` and `created_at` orders
  /// come from the pools' images instead (see
  /// `philomenaTagImageDate`): tags carry no dates.

  /// §887 Pawchive read headers, same shape as the post
  /// client: guest by default, the optional website
  /// session cookie only to pawchive.pw.
  Map<String, String> get _pawchiveHeaders {
    final String? cookie = identity.headers?['cookie']?.trim();
    return {
      'User-Agent': pawchiveUserAgent,
      'Accept': 'application/json',
      if (cookie != null && cookie.isNotEmpty) 'cookie': cookie,
    };
  }

  Future<Response> _pawchiveGet(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      return await dio.get(
        '$pawchiveBaseUrl$path',
        queryParameters: queryParameters,
        options: Options(headers: _pawchiveHeaders),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      if (error.response?.statusCode == 429) {
        pawchiveProfileGate.noteRateLimited(
          retryAfter: pawchiveRetryAfter(
            error.response?.headers.value('retry-after'),
          ),
        );
      }
      throw UnsupportedError(pawchiveErrorMessage(error.response?.statusCode));
    }
  }

  /// §887 one multi-image Pawchive post as its pool:
  /// the post is page 1 and its attachment children are
  /// the rest, in order. Single-image posts are not
  /// pools and answer null. Refs register so the tile
  /// cover and every page resolve in the post client.
  Pool? _pawchivePoolFromRow(Map<String, dynamic> row) {
    final built = pawchivePostFromJson(row);
    if (built.children.isEmpty) return null;
    if (postIsProhibited(
      host: identity.host,
      post: built.post,
      headers: identity.headers,
    )) {
      return null;
    }
    final PawchiveRef ref = PawchiveRef(
      service: '${row['service'] ?? ''}',
      creatorId: '${row['user'] ?? ''}',
      postId: '${row['id'] ?? ''}',
    );
    pawchiveRegisterRef(ref);
    pawchiveRegisterCreator(ref.service, ref.creatorId);
    for (int i = 0; i < built.children.length; i++) {
      pawchiveRegisterRef(ref, attachment: i + 1);
    }
    final List<int> postIds = [
      built.post.id,
      for (final Post child in built.children) child.id,
    ];
    final String title = '${row['title'] ?? ''}'.trim();
    return Pool(
      id: built.post.id,
      name: title.isEmpty ? 'Pawchive post ${ref.postId}' : title,
      createdAt: built.post.createdAt,
      updatedAt: built.post.updatedAt ?? built.post.createdAt,
      description: [
        '${postIds.length} images',
        'by ${built.post.uploaderName}',
        ref.url,
      ].join(' · '),
      postIds: postIds,
      postCount: postIds.length,
      active: true,
    );
  }

  /// §887 Pools page on Pawchive: recent (or name
  /// searched) posts with several images, walking API
  /// offsets until the page fills or the listing ends,
  /// so a page of single-image posts never paints empty
  /// while multi-image posts exist further down.
  Future<List<Pool>> _pagePawchivePools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final PoolParams params = PoolParams.fromQuery(query);
    final String name = (params.name ?? '').trim();
    final int perPage = (limit ?? 30).clamp(1, 50);
    final int wanted = perPage * (page ?? 1);
    int offset = 0;
    final List<Pool> out = [];
    // Walk from the start and slice, so page 2 never
    // repeats page 1 pools (multi-image density varies).
    for (
      int fetch = 0;
      fetch < 6 * (page ?? 1) && out.length < wanted;
      fetch++
    ) {
      final Response response = await _pawchiveGet(
        '/api/v1/posts',
        queryParameters: {if (name.isNotEmpty) 'q': name, 'o': offset},
        cancelToken: cancelToken,
      );
      final List<Map<String, dynamic>> rows = pawchivePostRows(response.data);
      if (rows.isEmpty) break;
      for (final Map<String, dynamic> row in rows) {
        final Pool? pool = _pawchivePoolFromRow(row);
        if (pool != null && !out.any((p) => p.id == pool.id)) out.add(pool);
      }
      offset += 50;
      if (rows.length < 50) break;
    }
    return out.skip(wanted - perPage).take(perPage).toList();
  }

  /// §887 open one Pawchive pool: refetch the post
  /// detail so every image page resolves in order.
  Future<Pool> _getPawchivePool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final entry = pawchiveRefForAppId(id);
    if (entry == null) {
      throw UnsupportedError(
        'That Pawchive pool is not loaded yet. Open it '
        'from the Pools page or a post first.',
      );
    }
    final PawchiveRef ref = entry.ref;
    final Response response = await _pawchiveGet(
      '/api/v1/${ref.service}/user/${ref.creatorId}'
      '/post/${ref.postId}',
      cancelToken: cancelToken,
    );
    final Object? data = response.data;
    final Map<String, dynamic>? row = switch (data) {
      Map() when data['post'] is Map =>
        (data['post'] as Map).cast<String, dynamic>(),
      Map() => data.cast<String, dynamic>(),
      _ => null,
    };
    final Pool? pool = row == null ? null : _pawchivePoolFromRow(row);
    if (pool == null) {
      throw UnsupportedError(
        'That Pawchive post has a single image, so it '
        'is not a pool. Open it in the gallery instead.',
      );
    }
    return pool;
  }

  Pool _ehentaiPool(EhentaiGallery gallery) => Pool(
    id: gallery.gid,
    name: gallery.title.isEmpty
        ? '${ehentaiDisplayName(identity.host)} gallery ${gallery.gid}'
        : gallery.title,
    createdAt: gallery.posted,
    updatedAt: gallery.posted,
    description: [
      gallery.category,
      if (gallery.uploader != null) 'by ${gallery.uploader}',
      '${gallery.fileCount} pages',
    ].join(' · '),
    postIds: gallery.pagePostIds,
    postCount: gallery.fileCount,
    active: true,
  );

  Future<Pool> _getEhentaiPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final EhentaiGallery? gallery;
    try {
      gallery = await ehentaiGalleryById(
        dio,
        identity.host,
        id,
        cancelToken: cancelToken,
      );
    } on EhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
    if (gallery == null) {
      throw UnsupportedError(
        'That ${ehentaiDisplayName(identity.host)} gallery is '
        'not loaded yet. Open it from a search or its link '
        'first.',
      );
    }
    return _ehentaiPool(gallery);
  }

  Future<List<Pool>> _pageEhentaiPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String? name = query?['search[name_matches]'];
    final EhentaiSearchQuery search = ehentaiSearchQuery(
      name == null || name.trim().isEmpty ? '' : name.trim(),
    );
    try {
      final result = await ehentaiListingPage(
        dio,
        identity.host,
        search,
        page: page ?? 1,
        cancelToken: cancelToken,
        signedIn: hasCustomHostSession(identity.headers),
        seedCookies: hiddenSeedCookies(identity.headers),
      );
      return result.galleries
          .take(limit ?? result.galleries.length)
          .map(_ehentaiPool)
          .toList();
    } on EhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Pool> _getInkbunnyPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final InkbunnySession session = InkbunnySession(
      dio,
      username: identity.username,
      sid: inkbunnySidFromHeaders(identity.headers),
      userId: inkbunnyUserIdFromHeaders(identity.headers),
    );
    final InkbunnySearchQuery query = inkbunnySearchQuery('pool:$id');
    final List<int> postIds = [];
    String? rid;
    int page = 1;
    int pagesCount = 0;
    String name = 'Inkbunny pool $id';
    String description = '';
    DateTime? createdAt;
    DateTime? updatedAt;
    while (page <= 20 && (pagesCount == 0 || page <= pagesCount)) {
      final InkbunnySearchPage result;
      try {
        result = await inkbunnySearchPage(
          session,
          query,
          page: page,
          limit: 100,
          rid: rid,
          cancelToken: cancelToken,
        );
      } on InkbunnyException catch (e) {
        throw UnsupportedError(e.message);
      }
      rid = result.rid;
      pagesCount = result.pagesCount;
      if (result.posts.isEmpty) break;
      for (final Post post in result.posts) {
        if (postIsProhibited(
          host: identity.host,
          post: post,
          headers: identity.headers,
        ))
          continue;
        if (!postIds.contains(post.id)) postIds.add(post.id);
        createdAt ??= post.createdAt;
        updatedAt = post.createdAt;
      }
      page++;
    }
    if (postIds.isEmpty) {
      throw UnsupportedError(
        'That Inkbunny pool is empty or unavailable to guests.',
      );
    }
    final DateTime now = DateTime.now();
    return Pool(
      id: id,
      name: name,
      createdAt: createdAt ?? now,
      updatedAt: updatedAt ?? now,
      description: description,
      postIds: postIds,
      postCount: postIds.length,
      active: true,
    );
  }

  /// Itaku gallery section as a pool (§255): walk the
  /// section search cursor, prohibited rows excluded.
  Future<Pool> _getItakuPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final List<int> postIds = [];
    String? cursor;
    DateTime? createdAt;
    DateTime? updatedAt;
    for (int attempt = 0; attempt < 10; attempt++) {
      final ItakuSearchPage result;
      try {
        result = await itakuSearchPage(
          dio,
          itakuSearchQuery('pool:$id'),
          cursor: cursor,
          limit: 30,
          cancelToken: cancelToken,
        );
      } on ItakuException catch (e) {
        throw UnsupportedError(e.message);
      }
      for (final Post post in result.posts) {
        if (postIsProhibited(
          host: identity.host,
          post: post,
          headers: identity.headers,
        ))
          continue;
        if (!postIds.contains(post.id)) postIds.add(post.id);
        createdAt ??= post.createdAt;
        updatedAt = post.createdAt;
      }
      cursor = result.nextCursor;
      if (cursor == null) break;
    }
    if (postIds.isEmpty) {
      throw UnsupportedError(
        'That Itaku section is empty or unavailable to guests.',
      );
    }
    final DateTime now = DateTime.now();
    return Pool(
      id: id,
      name: 'Itaku section $id',
      createdAt: createdAt ?? now,
      updatedAt: updatedAt ?? now,
      description: '',
      postIds: postIds,
      postCount: postIds.length,
      active: true,
    );
  }

  /// Komga series/collection/read list as a pool (§289):
  /// its books in order, prohibited rows excluded.
  Future<Pool> _getKomgaPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final KomgaRef? ref = komgaRefForId(id);
    if (ref == null ||
        (ref.kind != 'series' &&
            ref.kind != 'collection' &&
            ref.kind != 'readlist' &&
            ref.kind != 'bookPool')) {
      throw UnsupportedError(
        'That Komga series is not loaded yet. Open it from '
        'a Gallery search on your Komga source first.',
      );
    }
    try {
      // §738: a book pool holds the book's pages (root +
      // children), resolved by the real book id — never
      // by title/hash, which 404ed opening hash-titled
      // books.
      if (ref.kind == 'bookPool') {
        final Object? data = await komgaApi(
          dio,
          base: _komgaBase,
          apiKey: komgaApiKey(identity.headers),
          path: '/books/${Uri.encodeComponent(ref.id)}',
          cancelToken: cancelToken,
        );
        final Post? root = data is Map
            ? komgaPostFromBook(_komgaBase, data.cast<String, dynamic>())
            : null;
        if (root == null) {
          throw UnsupportedError(
            'That Komga book is unavailable on your server.',
          );
        }
        final List<int> pageIds = [root.id, ...root.relationships.children];
        final DateTime now = DateTime.now();
        return Pool(
          id: id,
          name: ref.name ?? root.description.split('\n').first,
          createdAt: root.createdAt,
          updatedAt: root.updatedAt ?? now,
          description: root.description,
          postIds: pageIds,
          postCount: pageIds.length,
          active: true,
        );
      }
      final List<Map<String, dynamic>> books = await komgaPoolBooks(
        dio,
        base: _komgaBase,
        apiKey: komgaApiKey(identity.headers),
        kind: ref.kind,
        id: ref.id,
        cancelToken: cancelToken,
      );
      final List<int> postIds = [];
      DateTime? createdAt;
      DateTime? updatedAt;
      for (final Map<String, dynamic> book in books) {
        final Post? post = komgaPostFromBook(_komgaBase, book);
        if (post == null) continue;
        if (postIsProhibited(
          host: identity.host,
          post: post,
          headers: identity.headers,
        ))
          continue;
        if (!postIds.contains(post.id)) postIds.add(post.id);
        createdAt ??= post.createdAt;
        updatedAt = post.createdAt;
      }
      if (postIds.isEmpty) {
        throw UnsupportedError(
          'That Komga ${ref.kind} has no readable books for '
          'your user.',
        );
      }
      final DateTime now = DateTime.now();
      return Pool(
        id: id,
        name: ref.name ?? 'Komga ${ref.kind}',
        createdAt: createdAt ?? now,
        updatedAt: updatedAt ?? now,
        description: '',
        postIds: postIds,
        postCount: postIds.length,
        active: true,
      );
    } on KomgaException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// Pools page on Komga: series as pools, name search.
  Future<List<Pool>> _pageKomgaPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final PoolParams params = PoolParams.fromQuery(query);
    try {
      final Object? data = await komgaApi(
        dio,
        base: _komgaBase,
        apiKey: komgaApiKey(identity.headers),
        path: '/series/list',
        method: 'POST',
        query: {
          'page': (page ?? 1) - 1,
          'size': (limit ?? 30).clamp(1, 60),
          'sort': 'metadata.titleSort,asc',
        },
        // §702: SeriesSearch has no `deleted` condition
        // (that leaf is books-only and 400s here).
        body: {
          if ((params.name ?? '').trim().isNotEmpty)
            'fullTextSearch': params.name!.trim(),
        },
        cancelToken: cancelToken,
      );
      final Object? content = data is Map ? data['content'] : null;
      return [
        if (content is List)
          for (final Object? item in content)
            if (item is Map && item['id'] is String)
              _komgaSeriesPool(item.cast<String, dynamic>()),
      ];
    } on KomgaException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _komgaSeriesPool(Map<String, dynamic> series) {
    final String seriesId = series['id'] as String;
    final Object? meta = series['metadata'];
    final String name =
        (meta is Map ? meta['title'] as String? : null) ??
        series['name'] as String? ??
        'Komga series';
    final int poolId = komgaSeriesPoolId(_komgaBase, seriesId);
    registerKomgaRef(
      poolId,
      KomgaRef(base: _komgaBase, kind: 'series', id: seriesId, name: name),
    );
    final DateTime created =
        DateTime.tryParse('${series['created'] ?? ''}') ?? DateTime.now();
    final DateTime updated =
        DateTime.tryParse('${series['lastModified'] ?? ''}') ?? created;
    return Pool(
      id: poolId,
      name: name,
      createdAt: created,
      updatedAt: updated,
      description: (meta is Map ? meta['summary'] as String? : null) ?? '',
      postIds: const [],
      postCount: series['booksCount'] is num
          ? (series['booksCount'] as num).round()
          : 0,
      active: true,
    );
  }

  /// §661 MangaDex pool: one manga in one chapter
  /// language; chapters are the pool posts in reading
  /// order, scanlator credited on each chapter.
  Future<Pool> _getMangaDexPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    await hydrateMangaDexRefs();
    final MangaDexRef? ref = mangaDexRefForId(id);
    if (ref == null || ref.mangaId == null) {
      throw UnsupportedError(
        'That MangaDex pool is not loaded yet. Open it from '
        'a Gallery search or the Pools page first.',
      );
    }
    try {
      final Map<String, dynamic> manga = await mangaDexManga(
        dio,
        ref.mangaId!,
        cancelToken: cancelToken,
      );
      final String language =
          ref.language ?? mangaDexPoolLanguage(manga, mangaDexPreferred);
      // §703: a chapter pool holds the chapter's pages
      // (chapter post = page 1, children = the rest), so
      // grid/read-down/sideways read pages, not chapter
      // covers. The manga pool above it is the folder.
      if (ref.kind == 'chapterPool' && ref.chapterId != null) {
        // §734/§735: opening one chapter must not load
        // every chapter of the manga first, and its
        // pages resolve as one cached bundle registered
        // as known posts — resolving each page post on
        // its own re-ran chapter+manga+at-home per page
        // and the reader never left the skeletons.
        final List<Post> pages = await mangaDexChapterPages(
          dio,
          ref.chapterId!,
          preferredLanguage: mangaDexPreferred,
          cancelToken: cancelToken,
        );
        final Post chapter = pages.first;
        if (postIsProhibited(
          host: identity.host,
          post: chapter,
          headers: identity.headers,
        )) {
          throw UnsupportedError(prohibitedContentMessage);
        }
        final List<int> pageIds = [for (final Post page in pages) page.id];
        final DateTime now = DateTime.now();
        return Pool(
          id: id,
          name: ref.name ?? chapter.description.split('\n').first,
          createdAt: chapter.createdAt,
          updatedAt: chapter.updatedAt ?? now,
          description: [
            chapter.description,
            mangaDexChapterUrl(ref.chapterId!),
          ].join('\n'),
          postIds: pageIds,
          postCount: pageIds.length,
          active: true,
        );
      }
      final List<Post> chapters = await mangaDexChapters(
        dio,
        manga: manga,
        language: language,
        preferredLanguage: mangaDexPreferred,
        cancelToken: cancelToken,
      );
      final List<int> postIds = [
        for (final Post post in chapters)
          if (!postIsProhibited(
            host: identity.host,
            post: post,
            headers: identity.headers,
          ))
            post.id,
      ];
      final Post? mangaPost = mangaDexPostFromManga(
        manga,
        preferredLanguage: mangaDexPreferred,
        poolLanguage: language,
      );
      if (mangaPost != null &&
          postIsProhibited(
            host: identity.host,
            post: mangaPost,
            headers: identity.headers,
          )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      final DateTime now = DateTime.now();
      return Pool(
        id: id,
        name:
            '${ref.name ?? mangaPost?.description.split('\n').first ?? 'MangaDex'} (${mangaDexLanguageName(language)})',
        createdAt: mangaPost?.createdAt ?? now,
        updatedAt: mangaPost?.updatedAt ?? now,
        description: [
          'Language: ${mangaDexLanguageName(language)}',
          // §682 available languages from the manga itself,
          // so the pool language chooser works even when
          // the pool was opened from a chapter/detail ref
          // that carried no language list.
          if (mangaDexAvailableLanguages(manga, mangaDexPreferred)
              case final List<String> available when available.isNotEmpty)
            'Available: ${available.map(mangaDexLanguageName).join(', ')}',
          'Chapters via MangaDex; scanlation groups are credited on each chapter.',
          mangaDexMangaUrl(ref.mangaId!),
        ].join('\n'),
        postIds: postIds,
        postCount: postIds.length,
        active: true,
      );
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// Pools page on MangaDex: manga as pools in the
  /// preferred language, name search.
  Future<List<Pool>> _pageMangaDexPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final PoolParams params = PoolParams.fromQuery(query);
    try {
      final List<Post> posts = await mangaDexSearchPage(
        dio,
        query: MangaDexSearchQuery(title: (params.name ?? '').trim()),
        preferredLanguage: mangaDexPreferred,
        page: page ?? 1,
        limit: (limit ?? 30).clamp(1, 60),
        cancelToken: cancelToken,
      );
      return [
        for (final Post post in posts)
          if (!postIsProhibited(
                host: identity.host,
                post: post,
                headers: identity.headers,
              ) &&
              (post.pools?.isNotEmpty ?? false))
            Pool(
              id: post.pools!.first,
              name:
                  '${post.description.split('\n').first}'
                  ' (${mangaDexLanguageName(mangaDexRefForId(post.pools!.first)?.language ?? mangaDexPreferred)})',
              createdAt: post.createdAt,
              updatedAt: post.updatedAt ?? post.createdAt,
              description: post.description,
              postIds: [post.id],
              postCount: 0,
              active: true,
            ),
      ];
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §694 ToonKotsu read headers (non-browser agent;
  /// optional website session only to toonkotsu.com).
  Map<String, String> get _toonkotsuHeaders {
    // §1002 (Okami 2026-12-24 21:49 CST, Android:
    // «Toonkotsu da error al abrir el manga»): the
    // pool client still read only lowercase 'cookie'
    // — §926 fixed that in the post client, so the
    // detail loaded with the saved session while
    // opening its pool went guest and hit the bot
    // check. Same helper, same header name.
    final String? cookie = customHostCookieHeader(identity.headers)?.trim();
    return {
      'User-Agent': toonkotsuUserAgent,
      'Accept': 'application/json',
      if (cookie != null && cookie.isNotEmpty) HttpHeaders.cookieHeader: cookie,
    };
  }

  Future<Response> _toonkotsuGet(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    bool rsc = false,
    String? rscMarker,
  }) async {
    // §838: same refusal chain as the post client —
    // a 403 or a 200 shell/challenge without the RSC
    // payload retries document-shaped without the
    // cookie, then reads through the hidden WebView
    // (two passes, §837) before failing honestly.
    bool usable(Response response) {
      if (!rsc || rscMarker == null) return true;
      final String body = '${response.data ?? ''}';
      return toonkotsuRscPayloadPresent(body, rscMarker) ||
          body.contains('/manga/');
    }

    Future<Response> attempt(
      Map<String, String> headers, {
      bool documentShape = false,
    }) => dio
        .get(
          '$toonkotsuBaseUrl$path',
          queryParameters: queryParameters,
          options: Options(
            headers: {
              ...headers,
              if (rsc && !documentShape) 'Accept': 'text/x-component',
              if (rsc && !documentShape) 'RSC': '1',
            },
            responseType: rsc ? ResponseType.plain : null,
          ),
          cancelToken: cancelToken,
        )
        .timeout(const Duration(seconds: 12));
    int? refusalStatus;
    final DateTime? walledAt = _toonkotsuDioWalledAt['$rsc:$path'];
    final bool dioWalled = walledAt != null &&
        DateTime.now().difference(walledAt) < const Duration(minutes: 3);
    try {
      if (dioWalled) throw const _ToonkotsuDioWalled();
      final Response first = await attempt(_toonkotsuHeaders);
      if (usable(first)) {
        _toonkotsuDioWalledAt.remove('$rsc:$path');
        return first;
      }
      refusalStatus = 403;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      refusalStatus = error.response?.statusCode;
    } on TimeoutException {
      refusalStatus = null;
    } on _ToonkotsuDioWalled {
      refusalStatus = 403;
    }
    if (refusalStatus != 401 && refusalStatus != 403) {
      throw UnsupportedError(
        toonkotsuErrorMessage(
          refusalStatus,
          hasSession: hasCustomHostSession(identity.headers),
        ),
      );
    }
    final Map<String, String> headers = Map.of(_toonkotsuHeaders)
      ..remove(HttpHeaders.cookieHeader);
    headers['Referer'] = '$toonkotsuBaseUrl/';
    headers['Accept'] = rsc
        ? 'text/html,application/xhtml+xml,*/*;q=0.8'
        : '*/*';
    int? retryStatus;
    try {
      if (dioWalled) throw const _ToonkotsuDioWalled();
      final Response retry = await attempt(headers, documentShape: true);
      if (usable(retry)) {
        _toonkotsuDioWalledAt.remove('$rsc:$path');
        return retry;
      }
      retryStatus = 403;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      retryStatus = error.response?.statusCode;
    } on TimeoutException {
      retryStatus = null;
    } on _ToonkotsuDioWalled {
      retryStatus = 403;
    }
    if (retryStatus == 401 || retryStatus == 403) {
      _toonkotsuDioWalledAt['$rsc:$path'] = DateTime.now();
    }
    final Uri uri = Uri.parse('$toonkotsuBaseUrl$path').replace(
      queryParameters: queryParameters?.map(
        (key, value) => MapEntry(key, '$value'),
      ),
    );
    for (int pass = 0; pass < 2; pass++) {
      try {
        if (rsc) {
          final WebsiteDocumentReader? reader = websiteDocumentReader;
          if (reader == null) break;
          final String html = await reader(
            host: '$toonkotsuBaseUrl/',
            url: uri.toString(),
          ).timeout(const Duration(seconds: 15));
          final String lower = html.toLowerCase();
          if (html.trim().isEmpty ||
              (rscMarker != null &&
                  !toonkotsuRscPayloadPresent(html, rscMarker) &&
                  !html.contains('/manga/')) ||
              (lower.contains('just a moment') &&
                  !lower.contains('"first"') &&
                  !lower.contains(r'\"first\"'))) {
            continue;
          }
          _toonkotsuLogger.info('ToonKotsuRead leg', {
            'path': path,
            'leg': 'hidden-webview',
            'outcome': 'ok',
            'hasSession': hasCustomHostSession(identity.headers),
          });
          return Response(
            requestOptions: RequestOptions(path: uri.toString()),
            data: html
                .replaceAll('&quot;', '"')
                .replaceAll('&#34;', '"')
                .replaceAll('&amp;', '&')
                .replaceAll(r'\"', '"')
                .replaceAll(r'\/', '/'),
            statusCode: 200,
          );
        }
        final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
        if (fetcher == null) break;
        final String text = await fetcher(
          pageUrl: '$toonkotsuBaseUrl/',
          url: uri.toString(),
        ).timeout(const Duration(seconds: 15));
        _toonkotsuLogger.info('ToonKotsuRead leg', {
          'path': path,
          'leg': 'hidden-webview',
          'outcome': 'ok',
          'hasSession': hasCustomHostSession(identity.headers),
        });
        return Response(
          requestOptions: RequestOptions(path: uri.toString()),
          data: jsonDecode(text),
          statusCode: 200,
        );
      } on Object {
        continue;
      }
    }
    _toonkotsuLogger.info('ToonKotsuRead leg', {
      'path': path,
      'leg': 'hidden-webview',
      'outcome': 'refused',
      'hasSession': hasCustomHostSession(identity.headers),
      if (retryStatus != null) 'status': retryStatus,
    });
    throw UnsupportedError(
      toonkotsuErrorMessage(
        retryStatus,
        hasSession: hasCustomHostSession(identity.headers),
      ),
    );
  }

  bool _toonkotsuVisible(Post post) =>
      !postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      ) &&
      !(nsfwHiddenSwitch.value && post.rating == Rating.e);

  /// §694 ToonKotsu pool: one manga, chapters in
  /// reading order, scanlation group credited.
  Pool _verComicsPornoPool(Post comic, List<Post> pages) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getVerComicsPornoPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? slug = verComicsPornoSlugForId(id);
    if (slug == null) {
      throw UnsupportedError(
        'That VerComicsPorno pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      final detail = await verComicsPornoDetail(
        dio,
        slug,
        cancelToken: cancelToken,
        // §1036: pool reuses the detail already read.
        preferCache: true,
      );
      return _verComicsPornoPool(detail.post, detail.pages);
    } on VerComicsPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _verMangaPornoPool(Post manga, List<Post> pages) => Pool(
    id: manga.id,
    name: manga.description.split('\n').first,
    createdAt: manga.createdAt,
    updatedAt: manga.createdAt,
    description: manga.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getVerMangaPornoPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? slug = verMangaPornoSlugForId(id);
    if (slug == null) {
      throw UnsupportedError(
        'That VerMangaPorno pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      final detail = await verMangaPornoDetail(
        dio,
        slug,
        cancelToken: cancelToken,
        preferCache: true,
      );
      return _verMangaPornoPool(detail.post, detail.pages);
    } on VerMangaPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageVerMangaPornoPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> mangas = await verMangaPornoSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return [
        for (final Post c in mangas) _verMangaPornoPool(c, [c]),
      ];
    } on VerMangaPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageVerComicsPornoPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await verComicsPornoSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return [
        for (final Post c in comics) _verComicsPornoPool(c, [c]),
      ];
    } on VerComicsPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1188 Nyiff pool: one comic, pages in order.
  Pool _nyiffPool(Post comic, List<Post> pages) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getNyiffPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    try {
      final detail = await nyiffDetail(
        dio,
        id,
        cancelToken: cancelToken,
        preferCache: true,
      );
      return _nyiffPool(detail.post, detail.pages);
    } on NyiffException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageNyiffPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await nyiffSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return [
        for (final Post c in comics) _nyiffPool(c, [c]),
      ];
    } on NyiffException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1280 LionWebsite pool: one comic, pages in order.
  Pool _lionWebsitePool(Post comic, List<Post> pages) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getLionWebsitePool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    try {
      final detail = await lionWebsiteDetail(
        dio,
        id,
        cancelToken: cancelToken,
        preferCache: true,
      );
      return _lionWebsitePool(detail.post, detail.pages);
    } on LionWebsiteException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageLionWebsitePools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await lionWebsiteSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return [
        for (final Post c in comics) _lionWebsitePool(c, [c]),
      ];
    } on LionWebsiteException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §994 nhentai pool: one gallery, pages in order.
  Pool _nhentaiPool(Post gallery, List<Post> pages) => Pool(
    id: gallery.id,
    name: gallery.description.split('\n').first,
    createdAt: gallery.createdAt,
    updatedAt: gallery.createdAt,
    description: gallery.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getNhentaiPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    try {
      // §1034: pool reuses the detail already read;
      // refetching it failed some pools only.
      final detail = await nhentaiDetail(
        dio,
        id,
        cancelToken: cancelToken,
        preferCache: true,
        cookie: nhentaiSessionCookie(identity.headers),
        sessionHeaders: identity.headers,
      );
      // §1060: a detail naming no pages still opens
      // its pool with the gallery itself, never Failed
      // over a cover already on screen.
      return _nhentaiPool(
        detail.post,
        detail.pages.isEmpty ? [detail.post] : detail.pages,
      );
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageNhentaiPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> galleries = await nhentaiSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        cookie: nhentaiSessionCookie(identity.headers),
      );
      return [
        for (final Post g in galleries) _nhentaiPool(g, [g]),
      ];
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _tmoHentaiPool(Post comic, List<Post> pages) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getTmoHentaiPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? slug = tmoHentaiSlugForId(id);
    if (slug == null) {
      throw UnsupportedError(
        'That TMOHentai pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      // §1061: pool reuses the detail just loaded
      // instead of re-fetching detail + reader.
      final detail = await tmoHentaiDetail(
        dio,
        slug,
        cancelToken: cancelToken,
        preferCache: true,
        sessionHeaders: identity.headers,
      );
      return _tmoHentaiPool(detail.post, detail.pages);
    } on TmoHentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageTmoHentaiPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await tmoHentaiSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return [
        for (final Post c in comics) _tmoHentaiPool(c, [c]),
      ];
    } on TmoHentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _myGalleryPool(Post comic, List<Post> pages) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getMyGalleryPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final ref = myGalleryRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That ${myGalleryConfig(identity.host).name} '
        'pool is not loaded yet. Open it from Manga '
        'Home or search first.',
      );
    }
    try {
      final detail = await myGalleryDetail(
        dio,
        identity.host,
        ref.workId,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return _myGalleryPool(detail.post, detail.pages);
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageMyGalleryPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await myGallerySearch(
        dio,
        identity.host,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return [
        for (final Post c in comics) _myGalleryPool(c, [c]),
      ];
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _hentaiDbPool(Post book, List<Post> pages) => Pool(
    id: book.id,
    name: book.description.split('\n').first,
    createdAt: book.createdAt,
    updatedAt: book.createdAt,
    description: book.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getHentaiDbPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? path = hentaiDbPathForId(id);
    if (path == null) {
      throw UnsupportedError(
        'That HentaiDB pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      final detail = await hentaiDbDetail(
        dio,
        path,
        cancelToken: cancelToken,
        preferCache: true,
      );
      return _hentaiDbPool(detail.post, detail.pages);
    } on Object catch (e) {
      // §1032: a book already loaded with children is
      // its pool even if the refetch walls; never Failed
      // over content already on screen.
      final Post? known = hentaiDbKnownPost(id);
      if (known != null && known.relationships.children.isNotEmpty) {
        return _hentaiDbPool(known, [
          for (final int child in known.relationships.children)
            if (hentaiDbKnownPost(child) case final Post p) p,
        ]);
      }
      if (e is HentaiDbException) throw UnsupportedError(e.message);
      rethrow;
    }
  }

  Future<List<Pool>> _pageHentaiDbPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> books = await hentaiDbMangaSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return [
        for (final Post b in books) _hentaiDbPool(b, [b]),
      ];
    } on HentaiDbException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _batCavePool(Post comic, List<Post> chapters) => Pool(
    id: comic.id,
    name: comic.description.split('\n').first,
    createdAt: comic.createdAt,
    updatedAt: comic.createdAt,
    description: comic.sources.firstOrNull ?? '',
    postIds: [for (final Post p in chapters) p.id],
    postCount: chapters.length,
    active: true,
  );

  Future<Pool> _getBatCavePool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? key = batCaveKeyForId(id);
    final RegExpMatch? comic = key == null
        ? null
        : RegExp(r'^comic:(\d+)-(.+)$').firstMatch(key);
    if (comic == null) {
      throw UnsupportedError(
        'That BatCave pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      final detail = await batCaveDetail(
        dio,
        int.parse(comic.group(1)!),
        comic.group(2)!,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return _batCavePool(detail.post, detail.chapters);
    } on BatCaveException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageBatCavePools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> comics = await batCaveSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return [
        for (final Post c in comics) _batCavePool(c, [c]),
      ];
    } on BatCaveException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1097: session cookie only with a real
  /// signed-in identity; guest pools carry none.
  String? get _hanimuCookie {
    final String? cookie = hanimuSessionCookie(identity.headers);
    final String username = identity.username?.trim().toLowerCase() ?? '';
    if (cookie == null || username.isEmpty || username == 'anonymous') {
      return null;
    }
    return cookie;
  }

  Pool _hanimuPool(Post work, List<Post> pages) => Pool(
    id: work.id,
    name: work.description.split('\n').first,
    createdAt: work.createdAt,
    updatedAt: work.createdAt,
    description: work.sources.firstOrNull ?? '',
    postIds: [for (final Post p in pages) p.id],
    postCount: pages.length,
    active: true,
  );

  Future<Pool> _getHanimuPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final String? hash = hanimuHashForId(id);
    if (hash == null) {
      throw UnsupportedError(
        'That Hanimu pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      // Pool reuses the detail just loaded
      // (enrichment/detail cache), never refetching
      // into a transient wall.
      final detail = await hanimuDetail(
        dio,
        hash,
        cancelToken: cancelToken,
        cookie: _hanimuCookie,
        preferCache: true,
      );
      return _hanimuPool(
        detail.post,
        detail.pages.isEmpty ? [detail.post] : detail.pages,
      );
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageHanimuPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> works = await hanimuSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        cookie: _hanimuCookie,
      );
      return [
        for (final Post w in works) _hanimuPool(w, [w]),
      ];
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Pool _comixPool(Post title, List<Post> chapters) => Pool(
    id: title.id,
    name: title.description.split('\n').first,
    createdAt: title.createdAt,
    updatedAt: title.createdAt,
    description: title.sources.firstOrNull ?? '',
    postIds: [for (final Post p in chapters) p.id],
    postCount: chapters.length,
    active: true,
  );

  Future<Pool> _getComixPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final ComixRef? ref = comixRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That Comix pool is not loaded yet. '
        'Open it from Manga Home or search first.',
      );
    }
    try {
      final detail = await comixDetail(
        dio,
        ref,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return _comixPool(detail.post, detail.chapters);
    } on ComixException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Pool>> _pageComixPools({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      final List<Post> titles = await comixSearch(
        dio,
        tags: query?['search[name_matches]'] ?? query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return [
        for (final Post c in titles) _comixPool(c, [c]),
      ];
    } on ComixException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Pool> _getToonkotsuPool({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final ToonkotsuRef? ref = toonkotsuRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That ToonKotsu pool is not loaded yet. Open it '
        'from a Gallery search or the Pools page first.',
      );
    }
    // §720 (Okami: "ToonKotsu no leer pool"): same
    // series-then-manga-page fallback as the post
    // client; the manga page RSC carries the chapters.
    Post? manga;
    List<Map<String, dynamic>> chapterRows = const [];
    try {
      final Response response = await _toonkotsuGet(
        '/cdn/v1/series/${Uri.encodeComponent(ref.code)}',
        cancelToken: cancelToken,
      );
      final parts = toonkotsuSeriesParts(response.data);
      manga = toonkotsuPostFromSeries({
        ...parts.series,
        if (parts.series['code'] == null && parts.series['hid'] == null)
          'code': ref.code,
      });
      chapterRows = parts.chapters;
    } on Object catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      manga = null;
      chapterRows = const [];
    }
    if (manga == null || chapterRows.isEmpty) {
      final Response page = await _toonkotsuGet(
        '/manga/${Uri.encodeComponent(ref.code)}',
        cancelToken: cancelToken,
        rsc: true,
        rscMarker: '"chapters":',
      );
      chapterRows = toonkotsuRscChapterRows('${page.data ?? ''}');
      manga ??= toonkotsuPostFromSeries({
        'code': ref.code,
        'title': ref.title ?? ref.code,
        if (ref.cover != null) 'cover': ref.cover,
        if (ref.author != null) 'authors': [ref.author],
      });
    }
    if (manga == null || !_toonkotsuVisible(manga)) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    registerToonkotsuKnownPost(manga);
    final List<Post> chapters = toonkotsuChapterPosts(
      chapterRows,
      manga: manga,
      code: ref.code,
    ).where(_toonkotsuVisible).toList();
    final DateTime now = DateTime.now();
    // §703: a chapter pool holds the chapter's pages
    // (chapter post = page 1, children = the rest); the
    // manga pool above it is the folder.
    if (ref.kind == 'chapterPool' && ref.chapterId != null) {
      Post? chapter;
      for (final Post candidate in chapters) {
        if (candidate.id == toonkotsuChapterPostId(ref.chapterId!)) {
          chapter = candidate;
          break;
        }
      }
      if (chapter == null) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      final List<int> pageIds = [chapter.id, ...chapter.relationships.children];
      return Pool(
        id: id,
        name: ref.chapterLabel ?? chapter.description.split('\n').first,
        createdAt: chapter.createdAt,
        updatedAt: chapter.updatedAt ?? now,
        description: chapter.description,
        postIds: pageIds,
        postCount: pageIds.length,
        active: true,
      );
    }
    return Pool(
      id: id,
      name: ref.title ?? manga.description.split('\n').first,
      createdAt: manga.createdAt,
      updatedAt: manga.updatedAt ?? now,
      description: [
        'Chapters via ToonKotsu; scanlation groups are credited on each chapter.',
        toonkotsuMangaUrl(ref.code),
      ].join('\n'),
      postIds: [for (final Post chapter in chapters) chapter.id],
      postCount: chapters.length,
      active: true,
    );
  }

  /// Pools page on ToonKotsu: manga as pools, name search.
  Future<List<Pool>> _pageToonkotsuPools({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final PoolParams params = PoolParams.fromQuery(query);
    final String name = (params.name ?? '').trim();
    final Response response = await _toonkotsuGet(
      // §702: empty guest pools browse like Home.
      name.isEmpty ? '/api/browse' : '/api/search',
      queryParameters: name.isEmpty
          ? {'sort': 'follows'}
          : {'q': name, 'limit': (limit ?? 30).clamp(1, 60), 'page': page ?? 1},
      cancelToken: cancelToken,
    );
    return [
      for (final Map<String, dynamic> row in toonkotsuSearchRows(response.data))
        if (toonkotsuPostFromSeries(row) case final Post post)
          if (_toonkotsuVisible(post) && (post.pools?.isNotEmpty ?? false))
            Pool(
              id: post.pools!.first,
              name: post.description.split('\n').first,
              createdAt: post.createdAt,
              updatedAt: post.updatedAt ?? post.createdAt,
              description: post.description,
              postIds: [post.id],
              postCount: 0,
              active: true,
            ),
    ];
  }

  Future<Pool> _getPhilomena({
    required int id,
    CancelToken? cancelToken,
  }) async {
    final Response response = await dio.get(
      '/api/v1/json/search/tags',
      queryParameters: {
        'q': 'id:$id',
        'per_page': 1,
        ..._philomenaAuth,
      }.toQuery(),
      cancelToken: cancelToken,
    );
    final Object? rawTags = (response.data as Map<String, dynamic>)['tags'];
    final List<dynamic> tags = rawTags is List ? rawTags : [];
    if (tags.isEmpty) {
      throw UnsupportedError('Pool #$id not found on this host');
    }
    return PhilomenaPool.fromTag(PhilomenaTag.fromJson(tags.first));
  }

  Future<List<Pool>> _pagePhilomena({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int perPage = limit ?? 75;
    final String? name = query?['search[name_matches]'];
    // Philomena pools default to most recently updated, not biggest:
    // the site has no pool dates, and ordering by image count buries
    // the series that are actually active.
    final String order = query?['search[order]'] ?? 'updated_at';
    String pattern(String namespace) => name == null || name.trim().isEmpty
        ? '$namespace:*'
        : '$namespace:*${name.trim()}*';
    Future<List<Tag>> search(String q) async {
      // The tag searches are the only unprotected network calls in
      // a page load: if either throws, the whole page fails, and on
      // a mobile connection a transient failure is a matter of time
      // (the page then loads fine on "Try again"). Retry a few times
      // instead of making the user tap. A 501 is the site's anti-bot
      // challenge: wait 10 seconds instead of retrying immediately
      // (see [philomenaRetryDelay]).
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final Response response = await dio.get(
            '/api/v1/json/search/tags',
            queryParameters: {
              'q': q,
              'page': page ?? 1,
              'per_page': perPage,
              ..._philomenaAuth,
            }.toQuery(),
            cancelToken: cancelToken,
          );
          final Object? rawTags =
              (response.data as Map<String, dynamic>)['tags'];
          final List<dynamic> tags = rawTags is List ? rawTags : [];
          return tags.map<Tag>(PhilomenaTag.fromJson).toList();
        } on Object catch (error) {
          if (attempt == 2) rethrow;
          await Future<void>.delayed(philomenaRetryDelay(attempt, error));
        }
      }
      throw StateError('unreachable');
    }

    final List<List<Tag>> results = await Future.wait([
      search(pattern('comic')),
      search(pattern('series')),
    ]);
    final List<Tag> tags = [...results[0], ...results[1]];
    // Both searches come back sorted by image count descending;
    // merge them so the page stays in that order.
    tags.sort((a, b) => b.count.compareTo(a.count));
    if (order == 'name') {
      tags.sort((a, b) => a.name.compareTo(b.name));
      return tags.map(PhilomenaPool.fromTag).toList();
    }
    if (order == 'updated_at' || order == 'created_at') {
      // The tag search has no date order and tags carry no dates, so
      // each pool's date comes from its images: the newest image is
      // when the pool was last updated, the oldest is when it
      // started. Two phases, so the page opens fast:
      //
      // Phase 1 — exact dates for the most active pools, from ONE
      // search (see [philomenaTagDatesOr]): `||` mixes the tags in
      // global creation order, so the first image carrying a tag IS
      // that tag's newest (or oldest) image. Pools the search does
      // not cover keep their size order for now and are dated in
      // phase 2. If the OR search itself fails, the page still opens
      // in size order and phase 2 dates everything.
      final bool newest = order == 'updated_at';
      try {
        final Map<String, DateTime> orDates = await philomenaTagDatesOr(
          dio,
          identity.headers,
          tags.map((tag) => tag.name).toList(),
          newest: newest,
          cancelToken: cancelToken,
        );
        philomenaPoolDates.addAll(orDates);
      } on Object catch (_) {
        // The OR search is an optimization, not a requirement.
      }
      // Phase 2 — date the pools the OR search did not cover, in the
      // background: one small search per pool. The searches are
      // paced by the search throttle (see [philomenaSearchSlot]), so
      // the burst can never trip the API's rate limit, and when the
      // fill finishes the page re-sorts from the cache (see
      // [philomenaPoolDatesVersion]).
      final List<String> missing = tags
          .map((tag) => tag.name)
          .where((name) => !philomenaPoolDates.containsKey(name))
          .toList();
      if (missing.isNotEmpty) {
        unawaited(
          _fillPhilomenaPoolDates(
            missing,
            newest: newest,
            cancelToken: cancelToken,
          ),
        );
      }
      final List<(Tag, DateTime?)> paired = [
        for (final Tag tag in tags) (tag, philomenaPoolDates[tag.name]),
      ];
      paired.sort((a, b) {
        final DateTime? dateA = a.$2;
        final DateTime? dateB = b.$2;
        if (dateA == null && dateB == null) return 0;
        if (dateA == null) return 1;
        if (dateB == null) return -1;
        return dateB.compareTo(dateA);
      });
      return paired.map((e) => PhilomenaPool.fromTag(e.$1)).toList();
    }
    return tags.map(PhilomenaPool.fromTag).toList();
  }

  /// Dates the Philomena pools in [names] that the OR search did not
  /// cover, one small search per pool, in batches of 10. Never
  /// throws: a cancelled fill (the page went away) or a failed
  /// lookup leaves those pools undated, and the next page load
  /// retries them. When new dates arrive, the Pools page re-sorts
  /// (see [philomenaPoolDatesVersion]).
  Future<void> _fillPhilomenaPoolDates(
    List<String> names, {
    required bool newest,
    CancelToken? cancelToken,
  }) async {
    bool added = false;
    try {
      const int batchSize = 10;
      for (int i = 0; i < names.length; i += batchSize) {
        final List<String> batch = names.skip(i).take(batchSize).toList();
        final List<DateTime?> dates = await Future.wait(
          batch.map((name) async {
            try {
              return await philomenaTagImageDate(
                dio,
                identity.headers,
                name,
                newest: newest,
                cancelToken: cancelToken,
              );
            } on DioException catch (error) {
              // A cancelled fill stops here; any other failure
              // leaves this pool undated for the next load.
              if (error.type == DioExceptionType.cancel) rethrow;
              return null;
            } on Object catch (_) {
              return null;
            }
          }),
        );
        for (int j = 0; j < batch.length; j++) {
          final DateTime? date = dates[j];
          if (date != null && !philomenaPoolDates.containsKey(batch[j])) {
            philomenaPoolDates[batch[j]] = date;
            added = true;
          }
        }
      }
    } on Object catch (_) {
      return;
    }
    if (added) philomenaPoolDatesVersion.value++;
  }

  /// Philomena galleries: `GET /api/v1/json/search/galleries`. The
  /// search matches inside the title (`title:*<name>*`); the default
  /// order is creation date descending and `sf`/`sd` are ignored.
  /// Searches Philomena galleries, mirroring the website's
  /// "Search Galleries" form. The JSON search takes one `q`
  /// string; the field names come from
  /// `Philomena.Galleries.Query` (verified live): `title:` takes a
  /// `*...*` wildcard, `description:` is a plain phrase, the
  /// creator field is `user:` (the `creator:` name does not exist
  /// in the query language) and is matched lowercase and exact,
  /// and the included image is `image_ids:`. Clauses are joined
  /// with commas (AND). The search hardcodes its server sort to
  /// creation date, newest first, so [order] is applied to the
  /// loaded page instead (see [GalleryOrder]).
  Future<List<PhilomenaGallery>> searchGalleries({
    String? title,
    String? description,
    String? creator,
    int? imageId,
    GalleryOrder? order,
    int? page,
    CancelToken? cancelToken,
  }) async {
    if (!_isPhilomena) {
      throw UnsupportedError(
        'Galleries are only supported on Philomena hosts '
        '(Derpibooru, Furbooru, Tantabus).',
      );
    }
    final List<String> clauses = [];
    if (title != null && title.trim().isNotEmpty) {
      clauses.add('title:*${title.trim()}*');
    }
    if (description != null && description.trim().isNotEmpty) {
      clauses.add('description:${description.trim()}');
    }
    if (creator != null && creator.trim().isNotEmpty) {
      clauses.add('user:${creator.trim().toLowerCase()}');
    }
    if (imageId != null) {
      clauses.add('image_ids:$imageId');
    }
    final String q = clauses.isEmpty ? '*' : clauses.join(',');
    // The gallery search is the only unprotected network call in a
    // galleries page load: retry a few times instead of failing the
    // whole page on a transient failure.
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/galleries',
          queryParameters: {
            'q': q,
            'page': page ?? 1,
            'per_page': 50,
            ..._philomenaAuth,
          }.toQuery(),
          cancelToken: cancelToken,
        );
        final Object? rawGalleries =
            (response.data as Map<String, dynamic>)['galleries'];
        final List<dynamic> galleries = rawGalleries is List
            ? rawGalleries
            : [];
        final List<PhilomenaGallery> result = galleries
            .map<PhilomenaGallery>(
              (e) => PhilomenaGallery.fromJson(e as Map<String, dynamic>),
            )
            .toList();
        switch (order) {
          case GalleryOrder.createdAsc:
            // The server always answers newest first; reverse
            // the page for oldest first.
            return result.reversed.toList();
          case GalleryOrder.nameAsc:
            result.sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
          case GalleryOrder.nameDesc:
            result.sort(
              (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
            );
          case null:
            break;
        }
        return result;
      } on Object catch (error) {
        if (attempt == 2) rethrow;
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
  }
}
