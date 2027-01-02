import 'dart:async' show Completer, TimeoutException, Timer, unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:path_provider/path_provider.dart';

/// Test hook for the hidden-WebView FurAffinity document read:
/// returns the page HTML for [url] on [host].
typedef FurAffinityWebReadDocument =
    Future<String> Function({
      required String host,
      required String url,
      Map<String, String> seedCookies,
      Map<String, String> seedWebStorage,
    });

/// Test hook for the hidden-WebView FurAffinity fav toggle:
/// navigates the website helper to [favUrl] on [host].
typedef FurAffinityWebToggleFavorite =
    Future<void> Function({
      required String host,
      required String favUrl,
      Map<String, String> seedCookies,
    });

/// §1304 control-flow marker: OAuth leg answered.
/// §1336: marker to skip plain Dio on a known-walled ToonKotsu route.
class _ToonkotsuDioWalled implements Exception {
  const _ToonkotsuDioWalled();
}

class _TumblrOAuthAnswered implements Exception {
  const _TumblrOAuthAnswered();
}

class PostClient {
  PostClient({
    required this.dio,
    required this.pools,
    required this.traits,
    required this.identity,
    this.twitterRetryDelay,
    this.redditDelay,
    this.twitterNitterInstances,
    this.furAffinityWebReadDocument,
    this.furAffinityWebToggleFavorite,
    BlueskySessionStore? blueskySession,
    DeviantArtSessionStore? deviantArtSession,
    SoFurrySessionStore? soFurrySession,
    TumblrOAuthSessionStore? tumblrOAuthSession,
  }) : blueskySession =
           blueskySession ?? BlueskySessionStore(headers: identity.headers),
       deviantArtSession =
           deviantArtSession ??
           DeviantArtSessionStore(headers: identity.headers),
       soFurrySession =
           soFurrySession ?? SoFurrySessionStore(headers: identity.headers),
       tumblrOAuthSession =
           tumblrOAuthSession ??
           TumblrOAuthSessionStore(headers: identity.headers);

  final Dio dio;
  final PoolClient pools;
  final ValueNotifier<Traits> traits;
  final Identity identity;

  /// Test hooks for Twitter failover/retry pacing and instance
  /// order. Production leaves both null.
  final TwitterRetryDelay? twitterRetryDelay;

  /// Test hook for Reddit pacing/429 waits.
  final RedditDelay? redditDelay;
  final List<String>? twitterNitterInstances;

  /// Test hooks for the hidden-WebView FurAffinity fallbacks.
  /// Production leaves both null and uses [FurAffinityWebExecutor].
  final FurAffinityWebReadDocument? furAffinityWebReadDocument;
  final FurAffinityWebToggleFavorite? furAffinityWebToggleFavorite;

  /// The Bluesky session for this identity, shared with the
  /// user/account clients when built through the app client.
  final BlueskySessionStore blueskySession;

  late final BlueskyApiClient _bluesky = BlueskyApiClient(
    dio: dio,
    store: blueskySession,
  );

  /// The DeviantArt OAuth session for this identity, shared with
  /// the pool/upload clients when built through the app client.
  final DeviantArtSessionStore deviantArtSession;

  late final DeviantArtApiClient _deviantArt = DeviantArtApiClient(
    dio: dio,
    store: deviantArtSession,
  );

  /// The SoFurry sign-in (PAT/OAuth) for this identity.
  final SoFurrySessionStore soFurrySession;

  /// §1347: the Tumblr OAuth session for this identity,
  /// shared/persisted like DeviantArt's.
  final TumblrOAuthSessionStore tumblrOAuthSession;

  /// Viewer like-record URIs by post id, from the last fetch of
  /// each post. Unlike the global post-ref registry these are
  /// per-identity: another account's like is not this one's.
  final Map<int, String> _blueskyLikeUris = {};

  /// Next-page cursors for Bluesky cursor walks: query cache key
  /// -> page number -> cursor. Page 1 has no cursor.
  final Map<String, Map<int, String?>> _blueskyCursors = {};

  /// DeviantArt Todo gallery totals by username, discovered
  /// once per client for the Más antiguos reverse window.
  final Map<String, int> _deviantArtGalleryTotals = {};

  /// Post ids already returned per Bluesky walk, deduped across
  /// pages like the Twitter/FA walks. Cleared on page 1.
  final Map<String, Set<int>> _blueskySeenIds = {};

  /// §454: `user:<name>` queries that answered empty and fell
  /// back to the artist tag, so later pages go straight there.
  final Set<String> _artistFallbackQueries = {};

  /// §846: ToonKotsu `/api/latest` pages (100 titles
  /// each, HAR toonkotsu-home) cached briefly so the
  /// app's smaller pages slice one answer instead of
  /// refetching it per scroll step. Raw posts; the
  /// visible/match filters run per request.
  final Map<int, ({DateTime at, List<Post> posts})> _toonkotsuLatestApiCache =
      {};

  /// §926 (Okami 2026-12-22 22:38 CST, Gallery All
  /// placeholders grey with no error): Home chains
  /// /api/latest -> /latest -> /api/browse, and each
  /// refused route re-ran the two hidden-WebView
  /// passes, so the skeleton sat for minutes instead
  /// of ending in the honest error. A WebView refusal
  /// is remembered briefly per client: sibling routes
  /// in the same chain skip straight to their plain
  /// attempts and the error surfaces.
  // §983 (Okami 2026-12-24 16:25 CST, PC Manga:
  // «Sigue dano error toonkotsu», guest bot-check
  // error): the refusal was remembered for BOTH
  // hidden legs, so the JSON leg's refusal also
  // skipped the document leg — the top-level
  // navigation that actually completes the
  // challenge and rides the saved session. The
  // cooldown is per leg kind now (rsc document vs
  // JSON fetch): a refused JSON fetch never blocks
  // the document read, and vice versa.
  final Map<bool, DateTime> _toonkotsuWebViewRefusedAt = {};

  /// §1336 (Okami 2026-12-31 19:36 CST log PC):
  /// every Home load re-burned the whole refused
  /// chain — Dio /api/latest 403 twice, hidden
  /// refused, Dio /latest 403 twice — before the
  /// hidden document read answered ok. The plain
  /// Dio wall is remembered statically (clients are
  /// recreated per page) per route for 3 minutes:
  /// a walled route goes straight to the hidden
  /// leg, and a Dio success forgets the wall.
  static final Map<String, DateTime> _toonkotsuDioWalledAt = {};

  /// §991: resolved chapter page bundles per chapter
  /// id, registered as known posts (MangaDex §735
  /// pattern). Opening a chapter pool asked byIds for
  /// every page and each page re-ran series+chapter
  /// on its own, so the grid sat on placeholders
  /// behind the cover (Okami 2026-12-24 19:21 CST).
  final Map<String, List<Post>> _toonkotsuChapterPagesCache = {};

  /// Whether this client talks to a Philomena host (Derpibooru, Furbooru,
  /// Ponybooru, Tantabus) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Whether this client talks to FurAffinity instead of an
  /// e621/Danbooru host. FurAffinity has no API: reads are HTML
  /// pages parsed back into posts (see `furaffinity.dart`).
  bool get _isFurAffinity => isFurAffinityHost(identity.host);

  /// Whether this client talks to Twitter / X instead of an
  /// e621/Danbooru host. Twitter has no free API: search goes
  /// through a Nitter instance (HTML), profiles, tweets, threads
  /// and trends through FxTwitter v2 (see `twitter.dart`).
  bool get _isTwitter => isTwitterHost(identity.host);

  /// Whether this client talks to DeviantArt instead of an
  /// e621/Danbooru host. Guest: galleries and text search go
  /// through the public RSS backend and the detail page through
  /// oEmbed. Signed in (OAuth): galleries, collections, the
  /// watched feed and detail go through the official API; text
  /// search stays on RSS (see `deviantart.dart`).
  bool get _isDeviantArt => isDeviantArtHost(identity.host);

  /// Whether this client talks to the Yerf Historical Archive
  /// instead of an e621/Danbooru host. Yerf is frozen static
  /// HTML: artist galleries and the front page, parsed back into
  /// posts (see `yerf.dart`).
  bool get _isYerf => isYerfHost(identity.host);

  /// Whether this client talks to Bluesky (AT Protocol: guest
  /// public reads, app-password sign-in for search/likes).
  bool get _isBluesky => isBlueskyHost(identity.host);

  /// Whether this client talks to Pixiv (website ajax JSON:
  /// guest public works, WebView session for R18/bookmarks).
  bool get _isPixiv => isPixivHost(identity.host);

  bool get _isReddit => isRedditHost(identity.host);

  /// Whether this client talks to anthro.art instead of an
  /// e621/Danbooru host. anthro.art has no API: list/detail
  /// data is embedded JSON in the HTML, read as guest (see
  /// `anthroart.dart`).
  bool get _isAnthroArt => isAnthroArtHost(identity.host);

  /// Inkbunny official API, guest-only/read-only (§209): a
  /// real session would need the account password, which the
  /// app never asks for.
  bool get _isInkbunny => isInkbunnyHost(identity.host);

  /// Rule34 (Kurosearch, §210): official API with the user's
  /// own api_key/user_id, read-only.
  bool get _isRule34 => isRule34Host(identity.host);

  /// Weasyl (§240): official API, guest frontpage/artist
  /// galleries, own API key for ratings/favorites.
  bool get _isWeasyl => isWeasylHost(identity.host);

  /// Itaku (§255, §287): JSON reads; guest or website
  /// session, read-only.
  bool get _isItaku => isItakuHost(identity.host);

  /// Komga self-hosted (§289): arbitrary server URL, the
  /// identity marker + own API key in headers.
  bool get _isKomga => isKomgaIdentity(identity.headers);

  String get _komgaBase =>
      normalizeKomgaServerUrl(identity.host) ?? identity.host;

  String? get _komgaApiKey => komgaApiKey(identity.headers);

  String? get _weasylApiKey =>
      weasylApiKeyForIdentity(identity.username, identity.headers);

  /// E-Hentai/ExHentai Custom Host compatibility (§213):
  /// manually added only, lazy page images; the heart
  /// writes Favorites with the website session (§286).
  bool get _isEhentai => isEhentaiFamilyHost(identity.host);

  /// Whether this client talks to db.fursuit.me instead of an
  /// e621/Danbooru host. The Fursuit Database has no API:
  /// browse/search/detail are HTML pages, read as guest (see
  /// `fursuitdb.dart`).
  bool get _isFursuitDb => isFursuitDbHost(identity.host);

  /// Tailspace compatibility only activates for a manually
  /// added Custom Host; it is not a preset. Guest HTML reads.
  bool get _isTailspace => isTailspaceHost(identity.host);

  /// FurPic compatibility only activates for a manually
  /// added Custom Host; it is not a preset. Guest JSON reads.
  bool get _isFurPic => isFurPicHost(identity.host);

  /// The nine newer Custom Host galleries (Artist Alley,
  /// FurYCH, YCH.art, Commissions.gg, YCH.Commishes,
  /// Commiss.io, VGen, FurForge, FurTrack). Manually added
  /// only; never presets.
  CustomHostSource? get _customHostSource =>
      customHostGallerySourceForHost(identity.host);

  bool get _isCustomHostGallery => _customHostSource != null;

  /// Whether this client talks to WildDream Art instead of an
  /// e621/Danbooru host. WildDream has no API: HTML
  /// index/search/gallery/favorites/detail reads, www first
  /// with the static mirror as guest fallback; the optional
  /// website session only ever travels to www (see
  /// `wilddream.dart`).
  bool get _isWildDream => isWildDreamHost(identity.host);

  /// Whether this client talks to SoFurry instead of an
  /// e621/Danbooru host. Author/likes/folder/detail JSON plus
  /// global browse/search; optional PAT/OAuth sign-in sent
  /// first on detail/browse (see `sofurry.dart`).
  bool get _isSoFurry => isSoFurryHost(identity.host);

  /// F-List Gallery: experimental image search over character
  /// profiles (see `flist_gallery.dart`); the same identity
  /// serves Characters search/feeds/import.
  bool get _isFList => isFListHost(identity.host);

  /// BOOTH Gallery: guest shop listing/search/detail HTML
  /// (see `booth.dart`); read-only, buying stays manual.
  bool get _isBooth => isBoothHost(identity.host);

  /// itch.io Gallery (§440): guest shop listing/search/
  /// creator/detail HTML (see `itch.dart`); read-only,
  /// buying stays manual.
  bool get _isItch => isItchHost(identity.host);

  /// §660 Tumblr/Newgrounds guest Gallery over their
  /// public RSS (see `tumblr.dart`/`newgrounds.dart`); the
  /// presets had no Gallery client and the generic
  /// Danbooru route answered 404/403.
  bool get _isTumblr => isTumblrHost(identity.host);
  bool get _isNewgrounds => isNewgroundsHost(identity.host);
  bool get _isPawpalz => isPawpalzHost(identity.host);

  /// §661 MangaDex: General preset, public guest API.
  bool get _isMangaDex => isMangaDexHost(identity.host);

  /// §669 Hanime Gallery images (browse/images page).
  bool get _isHanime => isHanimeHost(identity.host);

  /// §682 Picarto Gallery: public channel videos/search;
  /// artwork has no public API route (HAR/session).
  bool get _isPicarto => isPicartoHost(identity.host);

  /// §678 Yerf VCL img-booru: documented read-only API,
  /// guest + optional own API key (see `yerfvcl.dart`).
  bool get _isYerfVcl => isYerfVclHost(identity.host);

  /// §679 IWIFTP file archive: guest image/video files
  /// via its ~search API and folder listings.
  bool get _isIwiftp => isIwiftpHost(identity.host);

  /// §689 Pawchive creator archive: guest API reads,
  /// optional website session for account favorites.
  bool get _isPawchive => isPawchiveHost(identity.host);

  /// §694 ToonKotsu manga reader: guest JSON API,
  /// optional website session, pools/chapters/pages.
  bool get _isToonkotsu => isToonkotsuHost(identity.host);

  /// §993 VerComicsPorno manga adult Spanish.
  bool get _isVerComicsPorno => isVerComicsPornoHost(identity.host);

  /// §1007 VerMangaPorno manga adult Spanish.
  bool get _isVerMangaPorno => isVerMangaPornoHost(identity.host);

  /// §994 nhentai adult doujinshi/manga archive.
  bool get _isNhentai => isNhentaiHost(identity.host);

  /// §1188 Nyiff furry comic reader (guest only).
  bool get _isNyiff => isNyiffHost(identity.host);

  /// §1280 LionWebsite furry comics (guest only).
  bool get _isLionWebsite => isLionWebsiteHost(identity.host);

  /// §1280 Yiff Party furry image board (guest only).
  bool get _isYiffParty => isYiffPartyHost(identity.host);

  /// §997 TMOHentai manga adult Spanish.
  bool get _isTmoHentai => isTmoHentaiHost(identity.host);

  /// §995 Comix manga/manhwa/manhua reader.
  bool get _isComix => isComixHost(identity.host);

  /// §1011 BatCave western comics (HAR guest).
  bool get _isBatCave => isBatCaveHost(identity.host);

  /// §1008 MyHentaiGallery/MyMangaGallery manga.
  bool get _isMyGallery => isMyGalleryHost(identity.host);

  /// §996 HentaiDB manga face (guest only).
  bool get _isHentaiDb => isHentaiDbHost(identity.host);

  /// §1097 Hanimu manga face (guest + optional
  /// website session, no manga favourite).
  bool get _isHanimu => isHanimuHost(identity.host);

  static final Map<String, String> _pawchiveCreatorNames = {};

  /// §944 profile enrichment gate: low concurrency,
  /// failure cooldown, 429 backoff (log 2026-12-24:
  /// 473 profile 429s from 20-parallel refetches).
  // §1370 shared gate lives in pawchive.dart.
  static final Logger _pawchiveLogger = Logger('PawchiveProfile');
  static final Logger _fListLogger = Logger('FListProfile');

  /// §877 favourite state from `/favorites` (HAR
  /// favourite-posts-and-creators): cached for the run
  /// so hearts start filled where the account already
  /// favourited, never guessed for guest.
  static Set<String>? _pawchiveFavPostKeys;
  static Set<String>? _pawchiveFavCreatorKeys;
  static List<PawchiveCreator>? _pawchiveFavCreators;
  static List<PawchiveCard>? _pawchiveFavCards;

  static final Map<int, Post> _iwiftpPosts = {};

  /// §925: Newgrounds list cards by synthetic id, so
  /// the detail fetch can resolve a movie/audio
  /// partial from its canonical source link. Static
  /// like IWIFTP: Home, search, feed and Pools are
  /// different clients over the same cards.
  static final Map<int, Post> _newgroundsPosts = {};
  // §1204 Picarto artwork rows by app id, so the heart
  // knows the confirmed liked state before toggling.
  static final Map<int, Post> _picartoPosts = {};
  static final Logger _newgroundsLogger = Logger('NewgroundsMedia');
  static final Logger _newgroundsVoteLogger = Logger('NewgroundsVote');

  /// §938: the account's known Newgrounds vote per
  /// canonical link, from the page's checked star or a
  /// vote this session cast. Heart = 5 stars (Okami
  /// 2026-12-23 20:14 CST); anything else is not a like.
  static final Map<String, double> _newgroundsVotes = {};
  static final Logger _toonkotsuLogger = Logger('ToonKotsuRead');

  final Map<int, Post> _boothPosts = {};
  final Map<String, Set<int>> _boothSeenIds = {};
  final Map<int, Post> _itchPosts = {};
  final Map<String, Set<int>> _itchSeenIds = {};
  // §977 feed pagination cursor (next_page/from_event).
  final Map<String, int> _itchFeedCursors = {};

  final Map<int, Post> _fListPosts = {};
  final Map<String, Set<int>> _fListSeenIds = {};

  /// Kink tags + prohibited verdict per F-List character
  /// profile URL (see [_fListEnrichKinks]). Static (§104):
  /// Home, Favorites, Pools and search are different
  /// clients/surfaces over the same characters, and a
  /// per-client cache made every surface re-read every
  /// profile before painting. The cached fields are the
  /// profile's public kinks/description, never session
  /// state, so sharing them across surfaces is safe.
  static final Map<
    String,
    ({
      List<String> kinkTags,
      List<String> prohibitedTags,
      String gender,
      String sexuality,
      String description,
    })
  >
  _fListKinkTagsCache = {};

  /// Profile reads already in flight, shared so two
  /// surfaces asking for the same character at once issue
  /// one request, not two (§104).
  static final Map<String, Future<void>> _fListKinkProfileLoads = {};

  /// §131 (Okami 2026-12-12: F-List Gallery still slow):
  /// the profile cache was memory-only, so every app
  /// start re-read a full profile HTML page per character
  /// before the first Gallery tile could paint. Public
  /// profile fields now persist locally for [_fListCacheTtl]
  /// (never session state); a stale entry re-reads, so a
  /// character that gains a prohibited kink is caught on
  /// the next refresh after the TTL.
  static const Duration _fListCacheTtl = Duration(hours: 12);
  static final Map<String, int> _fListKinkCacheStamps = {};
  static Future<void>? _fListPersistedCacheLoad;
  static Timer? _fListPersistTimer;

  static Future<void> _fListLoadPersistedCache() {
    return _fListPersistedCacheLoad ??= () async {
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        final String? raw = prefs.getString('flist.profileCache.v1');
        if (raw == null) return;
        final Object? decoded = jsonDecode(raw);
        if (decoded is! Map) return;
        final int now = DateTime.now().millisecondsSinceEpoch;
        decoded.forEach((Object? url, Object? entry) {
          if (url is! String || entry is! Map) return;
          final int stamp = (entry['t'] as num?)?.toInt() ?? 0;
          if (now - stamp > _fListCacheTtl.inMilliseconds) return;
          if (_fListKinkTagsCache.containsKey(url)) return;
          List<String> strings(Object? value) => [
            for (final Object? item in (value as List? ?? const []))
              if (item is String) item,
          ];
          _fListKinkTagsCache[url] = (
            kinkTags: strings(entry['k']),
            prohibitedTags: strings(entry['p']),
            gender: '${entry['g'] ?? ''}',
            sexuality: '${entry['s'] ?? ''}',
            description: '${entry['d'] ?? ''}',
          );
          _fListKinkCacheStamps[url] = stamp;
        });
      } on Object {
        // A broken local cache never blocks Gallery.
      }
    }();
  }

  static void _fListSchedulePersistCache() {
    _fListPersistTimer?.cancel();
    _fListPersistTimer = Timer(const Duration(seconds: 10), () async {
      try {
        // Bound the stored cache: newest 400 profiles.
        final List<String> urls = _fListKinkTagsCache.keys.toList()
          ..sort(
            (a, b) => (_fListKinkCacheStamps[b] ?? 0).compareTo(
              _fListKinkCacheStamps[a] ?? 0,
            ),
          );
        // §1373: snapshot before the await — a profile
        // read failing meanwhile removes its cache entry,
        // and re-indexing with `!` after the await was a
        // null-check crash of the same class as the load
        // race below.
        final snapshot = [
          for (final String url in urls.take(400))
            if (_fListKinkTagsCache[url] case final entry?)
              (url: url, entry: entry, stamp: _fListKinkCacheStamps[url] ?? 0),
        ];
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'flist.profileCache.v1',
          jsonEncode({
            for (final item in snapshot)
              item.url: {
                't': item.stamp,
                'k': item.entry.kinkTags,
                'p': item.entry.prohibitedTags,
                'g': item.entry.gender,
                's': item.entry.sexuality,
                'd': item.entry.description.length > 2000
                    ? item.entry.description.substring(0, 2000)
                    : item.entry.description,
              },
          }),
        );
      } on Object {
        // In-memory cache still applies this run.
      }
    });
  }

  /// Bounded concurrency for profile reads across all
  /// surfaces (§104): at most one chunk wave in flight,
  /// however many pages ask at once.
  static int _fListProfileReadsInFlight = 0;
  static final List<({Completer<void> waiter, bool priority})>
  _fListProfileReadWaiters = [];

  /// Verified-but-not-yet-returned list posts per search
  /// (§104): a raw page (50 bookmarks, 50 browser thumbs)
  /// is verified in chunks so the first chunk paints
  /// after ~12 profile reads instead of all 50; the rest
  /// verify in the background and the next page call
  /// drains them before fetching another raw page.
  final Map<String, List<Post>> _fListPendingPosts = {};

  /// Next raw site page to fetch per search, once the
  /// pending chunk queue is empty (§104).
  final Map<String, int> _fListRawPage = {};

  /// Same chunk queue for the Pools page (§104).
  List<FListCharacterPool> _fListPendingPools = [];
  int _fListPoolsRawPage = 1;
  bool _fListPoolsRawHasMore = false;

  /// db.fursuit.me posts by id (suits and child photos),
  /// cached when a list or detail page is fetched: the detail
  /// fetch merges onto the list card (its main photo and
  /// preview identify the parent).
  final Map<int, Post> _fursuitDbPosts = {};

  /// Suit ids already returned per db.fursuit.me walk (key ->
  /// ids): offset pages shift as new suits land, so items are
  /// deduped by id across the pages of one query. Cleared when
  /// the query restarts (page 1).
  final Map<String, Set<int>> _fursuitDbSeenIds = {};

  /// anthro.art list posts by id, cached when a list page is
  /// fetched: the detail fetch merges onto the list post (its
  /// thumbnail preview and title survive the rating upgrade).
  final Map<int, Post> _anthroArtPosts = {};

  /// Post ids already returned per anthro.art walk (key -> ids):
  /// numbered `pageno=` pages shift as new posts land, so items
  /// are deduped by id across the pages of one query. Cleared
  /// when the query restarts (page 1).
  final Map<String, Set<int>> _anthroArtSeenIds = {};

  late final InkbunnySession _inkbunny = InkbunnySession(
    dio,
    username: identity.username,
    sid: inkbunnySidFromHeaders(identity.headers),
    userId: inkbunnyUserIdFromHeaders(identity.headers),
  );
  final Map<int, Post> _inkbunnyPosts = {};
  final Map<String, Set<int>> _inkbunnySeenIds = {};
  final Map<String, ({String? rid, int nextRawPage, int pagesCount})>
  _inkbunnyWalks = {};

  final Map<String, int?> _weasylGalleryNext = {};

  /// §1229 filtered Weasyl posts fetched beyond one page's
  /// limit, kept for the next scroll page instead of being
  /// discarded while the nextid cursor advanced past them.
  final Map<String, List<Post>> _weasylPending = {};

  /// §341 Weasyl Post Updates aggregator walk (follows'
  /// galleries merged); recreated on page 1 / filter change.
  WeasylFollowedAggregator? _weasylFollowed;
  String? _weasylFollowedKey;
  String? _weasylOwnLoginCache;
  final Map<String, String?> _itakuCursors = {};
  final Map<String, Set<int>> _itakuSeenIds = {};
  bool _itakuNsfwHiddenTried = false;
  static DateTime? _itakuNsfwHiddenFailedAt;

  final Map<int, EhentaiGallery> _ehentaiGalleries = {};
  final Map<int, Post> _ehentaiPosts = {};
  final Map<String, Set<int>> _ehentaiSeenIds = {};
  final Map<String, int?> _ehentaiNextCursor = {};

  /// §286: gallery ids known favorited this run (heart
  /// writes + Favorites listing), so detail/grid paint the
  /// heart filled without a per-gallery probe.
  final Set<int> _ehentaiFavoriteGids = {};

  final Map<int, Post> _tailspacePosts = tailspacePostCache;

  /// Pixiv newest-by-users cursors (`body.lastId`) by
  /// section key + page, so page N+1 can continue the
  /// /ajax/illust/new chain (HAR 2026-12-10).
  final Map<String, String> _pixivNewestCursors = {};

  /// Post ids already returned per Pixiv Discovery walk
  /// (key -> ids): Discovery has no page parameter — the
  /// site re-requests the same contract on scroll and each
  /// batch is mostly new works with a few repeats (HAR
  /// pixiv-discovery.har: three 60-item batches overlapping
  /// by 2-3) — so pages dedupe by id across the walk, the
  /// same pattern as the FurAffinity walks. Cleared when a
  /// walk restarts (page 1).
  final Map<String, Set<int>> _pixivDiscoverySeenIds = {};

  /// First logical page where a Discovery walk ran dry
  /// (a batch repeated whole, as Discovery novels does —
  /// HAR pixiv-discovery-novels.har served the identical
  /// 50 twice): from there the walk continues on the
  /// newest-by-users stream instead of ending.
  final Map<String, int> _pixivDiscoveryFallbackStart = {};
  // §346: author work ids from profile/all, cached per
  // user+section so paging does not refetch the full list.
  final Map<String, List<int>> _pixivAuthorIdsCache = {};
  static final Map<String, Future<List<Post>>> _tailspaceComicFetches = {};
  final Map<String, Set<int>> _tailspaceSeenIds = {};

  /// Liked-posts section URL per username, learned from the
  /// served liked-content landing page (see
  /// [tailspaceLikedPostsUrlFromHtml]).
  final Map<String, String> _tailspaceLikedPostsUrls = {};

  final Map<int, Post> _furPicPosts = {};
  final Map<String, Set<int>> _furPicSeenIds = {};

  final Map<int, Post> _customHostPosts = {};
  final Map<String, Set<int>> _customHostSeenIds = {};
  final Map<String, Map<int, Object?>> _customHostCursors = {};
  final Map<String, int> _furPicCounts = {};
  final Map<String, String?> _furPicResolvedIds = {};

  /// WildDream list posts by id, cached when a list page is
  /// fetched: the detail fetch merges onto the list card
  /// (its thumbnail preview survives).
  final Map<int, Post> _wildDreamPosts = {};

  final Map<int, Post> _soFurryPosts = {};
  final Map<String, Set<int>> _soFurrySeenIds = {};

  final Map<String, Map<int, String?>> _redditCursors = {};
  final Map<String, Set<int>> _redditSeenIds = {};

  /// The Nitter instance this identity searches Twitter through.
  String get _twitterNitterInstance => twitterNitterInstance(identity.headers);

  /// Next-page cursors for Twitter searches: search text -> page
  /// number -> cursor plus the instance that issued it. Page 1 has
  /// no cursor; each fetched page stores the next page's cursor
  /// and responding instance when the "Load more" link has one.
  /// Failover starts from that instance for the next page, so the
  /// cursor is first presented to the instance that produced it.
  /// The infinite scroll fetches pages in order, so a walk is
  /// normally a single hop — the same pattern as [_faNextPages].
  final Map<String, Map<int, ({String? cursor, String? instance})>>
  _twitterSearchCursors = {};

  /// Tweet ids already returned per Twitter search. If failover
  /// moves a cursor page to another instance and that instance
  /// repeats an earlier window, duplicates are dropped instead of
  /// appearing twice in the grid. Cleared when a walk restarts.
  final Map<String, Set<int>> _twitterSearchSeenIds = {};

  /// The site's canonical base URL, used to absolutize relative
  /// links scraped from its pages (fav links, next-page forms)
  /// and to read pages directly.
  ///
  /// §1223 (Okami 2026-12-30 14:45 CST, PC build §1190–§1221:
  /// «No carga furaffinity con sesión todavia»): the preset host
  /// is the apex, but FurAffinity serves on www and redirects
  /// apex -> www. Dio drops the Cookie header on that cross-host
  /// redirect and a host-only cookie seeded for the apex is
  /// invisible on www, so both the Dio read and the §1190
  /// seeded hidden read landed signed out despite a live saved
  /// session (capture/Reconnect kept a persistent jar, hiding
  /// it). Read the canonical www host directly.
  String get _faBaseUrl {
    final Uri uri = Uri.parse(normalizeHostUrl(identity.host));
    final String host = uri.host.toLowerCase();
    if (host.isEmpty || host.startsWith('www.')) return uri.toString();
    return uri.replace(host: 'www.$host').toString();
  }

  /// Scraped fav-toggle links by post id, and the last known fav
  /// state: the toggle link (`/fav/:id/?key=...`) only exists on
  /// the submission page, so it is cached when a submission is
  /// fetched and reused by the heart button.
  final Map<int, String> _faFavUrls = {};
  final Map<int, bool> _faFavStates = {};

  /// Next-page URLs for FurAffinity list endpoints that paginate by
  /// URL rather than by page number (favorites, gallery, scraps,
  /// the watched feed): key -> page number -> URL that fetches that
  /// page. Filled as pages are fetched; the infinite scroll fetches
  /// pages in order, so a walk is normally a single hop.
  final Map<String, Map<int, String>> _faNextPages = {};

  /// Submission ids already seen on each FurAffinity list walk
  /// (key -> ids): the forward-walking pager re-fetches windows as
  /// new submissions shift them, so pages can overlap — items are
  /// deduped by id across the walk (the FAFeed `FeedMerge.merge`
  /// idea: dedupe by submission id, newest first). The set IS the
  /// per-feed cursor: its max is the highest seen submission id
  /// (FAFeed's `lastId`). Cleared when a walk restarts (page 1),
  /// together with the cached next-page URLs.
  final Map<String, Set<int>> _faSeenIds = {};

  /// Submission ids already returned per FurAffinity search query
  /// (query tags -> ids): search pages are numbered, not linked,
  /// so new submissions landing mid-scroll shift results between
  /// pages — items are deduped by id across the pages of one query
  /// (audit §2.4), reusing the [_faPagedList] helper. Cleared when
  /// the query restarts (page 1).
  final Map<String, Set<int>> _faSearchSeenIds = {};

  /// §1367: Dio answered 503/challenge/signed-out while
  /// the seeded hidden browser read fine (Android log
  /// 2027-01-01 10:22 CST, every search Dio 503 then
  /// hidden ok). Until this instant reads go straight
  /// to the hidden leg instead of re-hammering the
  /// walled Dio leg first; a rebuilt client (Reconnect)
  /// starts clean, and hidden failure still surfaces.
  DateTime? _faDioWalledUntil;

  /// Search queries whose operator-free feed had to fall back
  /// from `q=*` to empty `q` (see [_searchFurAffinity]). The
  /// fallback is part of the walk: page 2+ must stay on the
  /// empty-q result set instead of switching back to the
  /// wildcard set mid-scroll.
  final Set<String> _faSearchEmptyQueryFallback = {};

  /// Next raw FurAffinity search page to read per query. A
  /// logical page can consume more than one raw page when a
  /// whole raw page dedupes/filters away; the next logical page
  /// resumes after the last raw page actually read.
  final Map<String, int> _faSearchNextRawPage = {};

  /// Next raw FurAffinity Browse page per browse feed
  /// (walk state key -> category -> page; category 0 is the
  /// unfiltered global recent feed). Browse cats advance in
  /// lockstep per logical page; a duplicated raw page scans
  /// the next one instead of ending the feed.
  final Map<String, Map<int, int>> _faBrowseNextRawPage = {};

  /// Drops posts whose submission id is already in [seen],
  /// recording the survivors — the shared dedup for FurAffinity
  /// list walks ([_faPagedList]), search pages
  /// ([_searchFurAffinity]) and the FurAffinity feed source
  /// (which derives its per-author cursors from the home feed):
  /// one dedup concept, not a second one. Public so the feed
  /// source can reuse it.
  static List<Post> dedupeFaPosts(Set<int> seen, List<Post> posts) =>
      posts.where((post) => seen.add(post.id)).toList();

  /// DeviantArt list posts by deviation id, cached when a gallery
  /// or search page is fetched: the detail fetch needs the
  /// deviation's canonical URL for the oEmbed call, and the id
  /// alone cannot be turned back into a URL. The oEmbed response
  /// is merged onto the cached list post.
  final Map<int, Post> _deviantArtListPosts = {};

  /// Yerf works by (hashed) id, cached when a front page or
  /// artist gallery is fetched: the id is a hash of
  /// `<slug>/<file>` and cannot be turned back into a URL, so the
  /// detail page only works for a work already listed in this
  /// run.
  final Map<int, Post> _yerfPosts = {};

  /// Front-page work ids already shown in the current home
  /// scroll: the featured works rotate on every load, so
  /// infinite scroll re-fetches the front page and appends
  /// only works not seen yet (Okami 2026-12-07).
  final Set<int> _yerfFrontSeen = {};

  /// The stored Philomena API key for this identity, or `null` when
  /// browsing anonymously. Sent as the `key` query parameter Philomena
  /// reads — never as a header (see [philomenaApiKeyHeader]).
  String? get _philomenaKey => philomenaApiKey(identity.headers);

  /// Query parameters authenticating a Philomena request, or empty
  /// when anonymous.
  Map<String, String> get _philomenaAuth =>
      philomenaAuthQuery(identity.headers);

  /// This host's "Everything" filter id, or `null` when it has no
  /// verified one (searches then use the site default filter).
  int? get _philomenaFilterId => philomenaFilterIdForHost(identity.host);

  void _throwIfPhilomena(String action) {
    if (_isPhilomena) {
      throw UnsupportedError(
        '$action is not supported on Philomena hosts '
        '(Derpibooru, Furbooru, Tantabus).',
      );
    }
  }

  void _throwIfFurAffinity(String action) {
    if (_isFurAffinity) {
      throw UnsupportedError('$action is not supported on FurAffinity.');
    }
  }

  void _throwIfTwitter(String action) {
    if (_isTwitter) {
      throw UnsupportedError(
        '$action is not supported on Twitter / X: the source is '
        'read-only and has no account.',
      );
    }
  }

  void _throwIfDeviantArt(String action) {
    if (_isDeviantArt) {
      throw UnsupportedError(
        '$action is not supported on DeviantArt in the app.',
      );
    }
  }

  void _throwIfYerf(String action) {
    if (_isYerf) {
      throw UnsupportedError(
        '$action is not supported on Yerf: the archive is '
        'read-only and has no account.',
      );
    }
  }

  void _throwIfYerfVcl(String action) {
    if (_isYerfVcl) {
      throw UnsupportedError(
        '$action is not supported on Yerf VCL: its API '
        'only reads. Use local bookmarks or Subscribe, or '
        'do it on the site.',
      );
    }
  }

  void _throwIfHanime(String action) {
    if (_isHanime) {
      throw UnsupportedError(
        '$action is not supported on Hanime images: the '
        'site has no like/vote for community images. Use '
        'local bookmarks instead.',
      );
    }
  }

  void _throwIfPicarto(String action) {
    if (_isPicarto) {
      throw UnsupportedError(
        '$action is not supported on Picarto artwork. '
        'Use local bookmarks, or do it on Picarto.',
      );
    }
  }

  /// §1204 HAR: heart = likeArtwork toggle on the
  /// account, confirmed by {likes, liked}; never a
  /// local like. The mutation toggles, so an already-
  /// confirmed state is success without firing it.
  Future<void> _picartoSetLike(int postId, {required bool like}) async {
    final PicartoArtworkRef? ref = picartoArtworkRefForPostId(postId);
    if (ref == null) {
      throw UnsupportedError(
        'That Picarto artwork is not loaded yet. Open '
        'it from a Gallery search first.',
      );
    }
    if (_picartoPosts[postId]?.isFavorited == like) return;
    final result = await picartoSetArtworkLike(
      dio,
      ref: ref,
      like: like,
      headers: identity.headers,
    );
    final Post? cached = _picartoPosts[postId];
    if (cached != null) {
      _picartoPosts[postId] = cached.copyWith(
        isFavorited: result.active,
        favCount: result.count ?? cached.favCount,
      );
    }
  }

  /// §1204 HAR: repost = shareArtwork toggle on the
  /// account, confirmed by {shares, post}. Returns the
  /// landed state for the menu snack.
  Future<bool> picartoToggleRepost(Post post) async {
    final PicartoArtworkRef? ref = picartoArtworkRefForPostId(post.id);
    if (ref == null) {
      throw UnsupportedError(
        'That Picarto artwork is not loaded yet. Open '
        'it from a Gallery search first.',
      );
    }
    final result = await picartoToggleArtworkRepost(
      dio,
      ref: ref,
      headers: identity.headers,
    );
    return result.active;
  }

  void _throwIfNewgrounds(String action) {
    if (_isNewgrounds) {
      throw UnsupportedError(
        '$action is not supported on Newgrounds in the '
        'app: no verified like/vote route. Use local '
        'bookmarks, or favourite it on Newgrounds.',
      );
    }
  }

  void _throwIfPawchive(String action) {
    if (_isPawchive) {
      throw UnsupportedError(
        '$action is not supported on Pawchive: the '
        'archive only reads in the app. Use local '
        'bookmarks or Subscribe, or do it on the site.',
      );
    }
  }

  void _throwIfToonkotsu(String action) {
    if (_isToonkotsu) {
      throw UnsupportedError(
        '$action is not supported on ToonKotsu: reads '
        'only in the app. Use local bookmarks or '
        'Subscribe, or do it on the site.',
      );
    }
  }

  void _throwIfVerComicsPorno(String action) {
    if (_isVerComicsPorno) {
      throw UnsupportedError(
        '$action is not supported on VerComicsPorno: '
        'reads only in the app. Use local bookmarks, '
        'or do it on the site.',
      );
    }
  }

  void _throwIfVerMangaPorno(String action) {
    if (_isVerMangaPorno) {
      throw UnsupportedError(
        '$action is not supported on VerMangaPorno: '
        'reads only in the app. Use local bookmarks, '
        'or do it on the site.',
      );
    }
  }

  void _throwIfNyiff(String action) {
    if (_isNyiff) {
      throw UnsupportedError(
        '$action is not supported on Nyiff: guest '
        'reads only in the app. Use local bookmarks.',
      );
    }
  }

  void _throwIfLionWebsite(String action) {
    if (_isLionWebsite) {
      throw UnsupportedError(
        '$action is not supported on LionWebsite: '
        'guest reads only in the app. Use local '
        'bookmarks.',
      );
    }
  }

  void _throwIfYiffParty(String action) {
    if (_isYiffParty) {
      throw UnsupportedError(
        '$action is not supported on Yiff Party: '
        'guest reads only in the app. Use local '
        'bookmarks.',
      );
    }
  }

  void _throwIfNhentai(String action) {
    if (_isNhentai) {
      throw UnsupportedError(
        '$action is not supported on nhentai: reads '
        'only in the app. Use local bookmarks, or do '
        'it on the site.',
      );
    }
  }

  void _throwIfTmoHentai(String action) {
    if (_isTmoHentai) {
      throw UnsupportedError(
        '$action is not supported on TMOHentai: '
        'reads only in the app. Use local bookmarks, '
        'or do it on the site.',
      );
    }
  }

  void _throwIfHentaiDb(String action) {
    if (_isHentaiDb) {
      throw UnsupportedError(
        '$action is not supported on HentaiDB: '
        'guest reads only in the app. Use local '
        'bookmarks; never create an account there.',
      );
    }
  }

  void _throwIfMyGallery(String action) {
    if (_isMyGallery) {
      throw UnsupportedError(
        '$action is not supported on '
        '${myGalleryConfig(identity.host).name}: reads '
        'plus the account favourite heart only.',
      );
    }
  }

  void _throwIfHanimu(String action) {
    if (_isHanimu) {
      throw UnsupportedError(
        '$action is not supported on Hanimu manga: '
        'the site has no manga favourite/like or '
        'account history. Use local Bookmarks instead; '
        'no local like is invented.',
      );
    }
  }

  void _throwIfBatCave(String action) {
    if (_isBatCave) {
      throw UnsupportedError(
        '$action is not supported on BatCave: '
        'reads only in the app. Use local bookmarks, '
        'or do it on the site.',
      );
    }
  }

  void _throwIfComix(String action) {
    if (_isComix) {
      throw UnsupportedError(
        '$action is not supported on Comix: '
        'reads only in the app. Use local bookmarks, '
        'or do it on the site.',
      );
    }
  }

  void _throwIfIwiftp(String action) {
    if (_isIwiftp) {
      throw UnsupportedError(
        '$action is not supported on IWIFTP: the file '
        'archive only reads. Use local bookmarks or '
        'Subscribe instead.',
      );
    }
  }

  void _throwIfBluesky(String action) {
    if (_isBluesky) {
      throw UnsupportedError('$action is not supported on Bluesky.');
    }
  }

  void _throwIfPixiv(String action) {
    if (_isPixiv) {
      throw UnsupportedError('$action is not supported on Pixiv.');
    }
  }

  void _throwIfReddit(String action) {
    if (_isReddit) {
      throw UnsupportedError(
        '$action is not supported on Reddit: the source is '
        'read-only, session or not.',
      );
    }
  }

  void _throwIfAnthroArt(String action) {
    if (_isAnthroArt) {
      throw UnsupportedError(
        '$action is not supported on anthro.art: the source is '
        'guest-only and read-only.',
      );
    }
  }

  void _throwIfInkbunny(String action) {
    if (_isInkbunny) {
      throw UnsupportedError(
        '$action is not supported on Inkbunny: the source is '
        'guest-only and read-only in the app.',
      );
    }
  }

  void _throwIfRule34(String action) {
    if (_isRule34) {
      throw UnsupportedError(
        '$action is not supported on Rule34 (Kurosearch): '
        'Kurosearch has no votes; the heart keeps local '
        'Kurosearch favourites in the app.',
      );
    }
  }

  void _throwIfFursuitDb(String action) {
    if (_isFursuitDb) {
      throw UnsupportedError(
        '$action is not supported on db.fursuit.me: the source '
        'is guest-only and read-only.',
      );
    }
  }

  void _throwIfTailspace(String action) {
    if (_isTailspace) {
      throw UnsupportedError(
        '$action is not supported on Tailspace: this Custom '
        'Host source is read-only in the app (guest, or website '
        'session for feed/saved comics).',
      );
    }
  }

  void _throwIfFurPic(String action) {
    if (_isFurPic) {
      throw UnsupportedError(
        '$action is not supported on FurPic: this Custom '
        'Host source is guest-only and read-only.',
      );
    }
  }

  void _throwIfCustomHostGallery(String action) {
    final CustomHostSource? source = _customHostSource;
    if (source != null) {
      throw UnsupportedError(
        '$action is not supported on ${source.name}: this '
        'Custom Host source is read-only in the app.',
      );
    }
  }

  void _throwIfBooth(String action) {
    if (_isBooth) {
      throw UnsupportedError(
        '$action is not supported on BOOTH: the source is '
        'guest-only and read-only; buying stays manual on '
        'BOOTH.',
      );
    }
  }

  void _throwIfItch(String action) {
    if (_isItch) {
      throw UnsupportedError(
        '$action is not supported on itch.io in the app; '
        'buying stays manual on itch.io.',
      );
    }
  }

  Future<void> _itchSetFavorite(int postId, {required bool favorite}) {
    final String? apiKey = itchApiKey(identity.headers);
    if (apiKey == null) {
      // §977 HAR: the website session alone can heart into
      // the Favorites collection; removal stays API-key.
      if (favorite && hasItchSession(identity.headers)) {
        final String? url =
            itchGameRefUrl(postId) ?? _itchPosts[postId]?.sources.firstOrNull;
        if (url != null) {
          return itchWebAddToFavorites(dio, projectUrl: url);
        }
      }
      throw const ItchException(
        'itch.io favorites need sign-in: connect the '
        'website session or add your username and your '
        'own API key in Edit account. Favorites sync as '
        'your itch.io collection titled Favorites.',
      );
    }
    final int gameId = itchDecodeScreenshotPostId(postId)?.gameId ?? postId;
    return itchSetFavorite(
      dio,
      apiKey: apiKey,
      gameId: gameId,
      favorite: favorite,
    );
  }

  void _throwIfWildDream(String action) {
    if (_isWildDream) {
      throw UnsupportedError(
        '$action is not supported on WildDream in the app.',
      );
    }
  }

  /// The WildDream website session cookie, when the identity
  /// is signed in and a session is stored. Guest identities
  /// never send one, even if a stale cookie lingers.
  String? get _wildDreamCookie {
    if (!_isWildDream) return null;
    final String? username = identity.username;
    if (username == null || username.isEmpty) return null;
    if (!hasWildDreamSession(identity.headers)) return null;
    return wildDreamCookieHeader(identity.headers);
  }

  /// Favorites writes need the website session; guest
  /// browsing stays complete without it.
  String _wildDreamSessionOrThrow(String action) {
    final String? cookie = _wildDreamCookie;
    if (cookie == null) {
      throw const WildDreamException(
        'WildDream favorites need the website session: open '
        'your WildDream account, choose Sign in, and save the '
        'session manually with the checkmark. Guest browsing '
        'keeps working without it.',
      );
    }
    return cookie;
  }

  void _throwIfSoFurry(String action) {
    if (_isSoFurry) {
      throw UnsupportedError(
        '$action is not supported on SoFurry in the app: the '
        'source is read-only here (guest reads, PAT/OAuth '
        'sign-in for your own folders/likes).',
      );
    }
  }

  /// Bookmark ids by illust id, from the last fetch of each
  /// work: un-bookmarking needs the bookmark id, not the
  /// illust id.
  final Map<int, int> _pixivBookmarkIds = {};

  /// Throws when a FurAffinity action needs a signed-in identity.
  /// FurAffinity has no guest browsing at all: without a session
  /// every page is the login form.
  void _throwIfFurAffinityGuest(String action) {
    if (_isFurAffinity && identity.username == null) {
      throw UnsupportedError(
        '$action requires signing in. FurAffinity has no guest '
        'browsing: add the account and sign in on the website.',
      );
    }
  }

  static const String _furAffinityWebSessionHelp =
      'Connect the website session: open this account, tap Edit, then '
      '"Website session", and sign in on the website (tick "Remember me").';

  /// Throws when a FurAffinity action needs a website session (the
  /// `a` + `b` cookies from the website sign-in).
  void _throwIfFurAffinityNoSession(String action) {
    if (_isFurAffinity && !hasFurAffinitySession(identity.headers)) {
      throw UnsupportedError(
        '$action needs a website session. $_furAffinityWebSessionHelp',
      );
    }
  }

  /// Fetches a FurAffinity HTML page and parses it, throwing a
  /// readable error when the site answers with a Cloudflare
  /// challenge or a system error page instead of content.
  ///
  /// A 400 with a body is parsed like a 200: Ceylo's transports
  /// accept `(200...299) || (400 && !body.isEmpty)` on both
  /// platforms — the site answers some pages with a 400 that
  /// still carries the page — while Dio throws on any non-2xx.
  ///
  /// When Dio is challenged (a stale clearance), the read is
  /// retried once inside the hidden WebView, whose cookies and
  /// clearance are live (see [FurAffinityWebExecutor.readDocument]).
  /// Reads only: writes keep their own paths. When the helper
  /// cannot run, the original challenge stands and the UI offers
  /// Resolve as before.
  Future<Document> _faGetDocument(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    Document parse(String html, Response response) {
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        throw FurAffinityChallengeException(
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      final Document doc = furAffinityParseHtml(html);
      final String? systemMessage = furAffinitySystemMessage(doc);
      if (systemMessage != null) {
        throw UnsupportedError('FurAffinity: $systemMessage');
      }
      // FurAffinity has no guest browsing: without a session every
      // page is the login form. Say so plainly instead of returning
      // an empty feed that looks like "no results".
      if (furAffinityLoggedInUser(doc) == null) {
        // Dio may be signed out while the hidden WebView still
        // holds the live session: this is a fallback trigger like
        // a challenge, and only surfaces as the session error when
        // the WebView is signed out too.
        throw FurAffinitySignedOutException(
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      return doc;
    }

    Future<Document> viaDio() async {
      try {
        // §1223: absolute canonical www URL, never the apex
        // path against Dio's apex base (redirect drops Cookie).
        final Response response = await dio.get(
          _faAbsoluteUrl(path, queryParameters),
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        return parse(response.data as String? ?? '', response);
      } on DioException catch (e) {
        final Response? bad = e.response;
        if (bad != null &&
            bad.statusCode == 400 &&
            bad.data is String &&
            (bad.data as String).isNotEmpty) {
          return parse(bad.data as String, bad);
        }
        if (isCloudflareChallenge(e.response)) {
          throw FurAffinityChallengeException(
            requestOptions: e.requestOptions,
            response: e.response,
          );
        }
        // A plain 403 on a FurAffinity read is a refused clearance
        // (or session) even without challenge markers: the stored
        // session cannot fix itself, only a fresh browser sign-in
        // can — so it is a challenge, not a fetch failure.
        if (bad?.statusCode == HttpStatus.forbidden) {
          throw FurAffinityChallengeException(
            requestOptions: e.requestOptions,
            response: e.response,
          );
        }
        // The Dio was closed under this load (a client rebuild
        // disposed the old client mid-request): that is a dead
        // client, not a dead site or session — say so distinctly so
        // the retry resolves the current client instead of failing
        // the same way on the same one.
        if (isClosedClientError(e)) {
          throw FurAffinityClientClosedException(
            requestOptions: e.requestOptions,
            response: e.response,
            error: e,
          );
        }
        rethrow;
      }
    }

    Future<Document> viaHidden(DioException? failure) async {
      // §1190 log amendment: Dio also died 503 on
      // /browse/ and 400 on /user/ while SessionDetect
      // was ready — those never reached the hidden leg.
      // A 400/503 read falls to the seeded hidden
      // browser like a challenge/signed-out read.
      final int? failureStatus = failure?.response?.statusCode;
      if (failure != null &&
          failure is! FurAffinityChallengeException &&
          failure is! FurAffinitySignedOutException &&
          failureStatus != 400 &&
          failureStatus != 503) {
        throw failure;
      }
      Logger('FurAffinity').info('FurAffinity leg', {
        'leg': 'dio',
        'outcome': failure == null
            ? 'cooldown'
            : failure is FurAffinityChallengeException
            ? 'challenge'
            : failure is FurAffinitySignedOutException
            ? 'signed-out'
            : 'http-$failureStatus',
        'status': failureStatus,
        'stored': hasFurAffinitySession(identity.headers)
            ? 'present'
            : 'absent',
      });
      // §1252: an abandoned section load must not enter
      // the serialized hidden queue and block the section
      // the user actually opened next.
      if (cancelToken?.isCancelled ?? false) {
        throw failure ??
            DioException(
              requestOptions: RequestOptions(path: path),
              type: DioExceptionType.cancel,
            );
      }
      final String html;
      try {
        final readDocument =
            furAffinityWebReadDocument ?? FurAffinityWebExecutor.readDocument;
        html =
            await readDocument(
              // §1223: seed on the canonical www host the page
              // actually serves on, not the apex identity host.
              host: Uri.parse(_faBaseUrl).host,
              url: _faAbsoluteUrl(path, queryParameters),
              // §1190: the hidden leg never received the §1161
              // seeding — it was born guest on PC, so a Dio
              // challenge/signed-out read died again in the
              // hidden browser even right after Reconnect.
              seedCookies: hiddenSeedCookies(identity.headers),
              seedWebStorage: customHostWebStorageRawEntries(identity.headers),
            ).timeout(
              // §1251: queue wait + navigate + challenge poll
              // must end in the original honest failure, never
              // an eternal scroll spinner.
              const Duration(seconds: 40),
            );
      } on Object {
        // The helper could not run (not mounted, busy, no desktop
        // WebView runtime): the original failure stands. In
        // cooldown there is no Dio failure this read, so the
        // wall is re-probed once instead of failing blind.
        if (failure != null) throw failure;
        return viaDio();
      }
      // The WebView fetch has no Dio response to parse against:
      // synthesize a 200 so the shared parse checks the body the
      // same way (challenge markers, system message, signed-in
      // user). A parse failure here surfaces as-is — a challenge
      // page from the WebView is still a challenge, and a login
      // form is still "not signed in".
      final Response synthetic = Response(
        requestOptions: RequestOptions(path: path),
        statusCode: 200,
        data: html,
      );
      // §1190 log amendment: 'read' logged before parse
      // hid that the hidden page itself parsed
      // signed-out. Log the parse outcome, seeded count
      // only, never values.
      try {
        final Document doc = parse(html, synthetic);
        if (failure != null) {
          _faDioWalledUntil = DateTime.now().add(const Duration(minutes: 10));
        }
        Logger('FurAffinity').info('FurAffinity leg', {
          'leg': 'hidden',
          'outcome': 'ok',
          'status': 200,
          'seeded': hiddenSeedCookies(identity.headers).length,
          'storage': customHostWebStorageRawEntries(identity.headers).length,
        });
        return doc;
      } on DioException catch (hiddenFailure) {
        Logger('FurAffinity').info('FurAffinity leg', {
          'leg': 'hidden',
          'outcome': hiddenFailure is FurAffinityChallengeException
              ? 'challenge'
              : hiddenFailure is FurAffinitySignedOutException
              ? 'signed-out'
              : 'failed',
          'status': hiddenFailure.response?.statusCode,
          'seeded': hiddenSeedCookies(identity.headers).length,
          'storage': customHostWebStorageRawEntries(identity.headers).length,
        });
        rethrow;
      }
    }

    final DateTime? walledUntil = _faDioWalledUntil;
    if (walledUntil != null && DateTime.now().isBefore(walledUntil)) {
      return viaHidden(null);
    }
    try {
      return await viaDio();
    } on DioException catch (failure) {
      return await viaHidden(failure);
    }
  }

  /// The absolute URL a FurAffinity [path] (relative or absolute)
  /// with [queryParameters] resolves to, for reads that run outside
  /// Dio (the hidden-WebView fallback in [_faGetDocument]).
  String _faAbsoluteUrl(String path, Map<String, dynamic>? queryParameters) {
    final Uri resolved = Uri.parse(_faBaseUrl).resolve(path);
    if (queryParameters == null || queryParameters.isEmpty) {
      return resolved.toString();
    }
    return resolved
        .replace(
          queryParameters: queryParameters.map(
            (key, value) => MapEntry(key, value.toString()),
          ),
        )
        .toString();
  }

  /// Fetches one page of a FurAffinity list that paginates by URL
  /// (favorites, gallery, scraps, watched feed), walking forward
  /// from the highest cached page when the requested page has no
  /// cached URL yet.
  ///
  /// Pages can overlap when new submissions shift the sid windows
  /// mid-scroll, so the returned page is deduped by submission id
  /// against every page walked before it in this walk
  /// ([_faSeenIds]); a refresh (page 1) starts a new walk and
  /// drops the cached next-page URLs, which can point at old
  /// windows, together with the previous walk's seen ids.
  Future<List<Post>> _faPagedList({
    required String key,
    required String firstUrl,
    required int page,
    CancelToken? cancelToken,
  }) async {
    final Map<int, String> pages = _faNextPages.putIfAbsent(
      key,
      () => {1: firstUrl},
    );
    final Set<int> seen = _faSeenIds.putIfAbsent(key, () => {});
    if (page == 1) {
      pages.removeWhere((p, _) => p > 1);
      pages[1] = firstUrl;
      seen.clear();
    }
    int start = 1;
    for (final int p in pages.keys) {
      if (p <= page && p > start) start = p;
    }
    List<Post> result = const [];
    for (int p = start; p <= page; p++) {
      final String? url = pages[p];
      // Past the end of the list: a previous page had no next URL.
      if (url == null) return [];
      final Document doc = await _faGetDocument(url, cancelToken: cancelToken);
      final ({List<Post> posts, String? nextUrl}) parsed = furAffinityListPage(
        doc,
        baseUrl: _faBaseUrl,
      );
      final String? nextUrl = parsed.nextUrl;
      if (nextUrl != null) pages[p + 1] = nextUrl;
      if (p == page) {
        result = dedupeFaPosts(seen, parsed.posts);
      } else {
        seen.addAll(parsed.posts.map((post) => post.id));
      }
    }
    return result;
  }

  /// The FurAffinity watched-submissions feed
  /// (`/msg/submissions/new@72`), one page at a time — the input
  /// of the FurAffinity feed source, which derives its per-author
  /// cursors from this stream, and of the viewer Timeline on
  /// FurAffinity. It is NOT the Gallery home: the empty Gallery
  /// search is the all-types search route, like every other
  /// source's home. Signed-in guards included: FurAffinity has no guest
  /// browsing, so a guest or session-less call throws
  /// [UnsupportedError] instead of returning an empty feed that
  /// looks like "no results".
  Future<List<Post>> furAffinityHomeFeed({
    int page = 1,
    CancelToken? cancelToken,
  }) {
    if (!_isFurAffinity) {
      throw UnsupportedError(
        'The FurAffinity feed is only available on FurAffinity.',
      );
    }
    _throwIfFurAffinityGuest('FurAffinity feed');
    _throwIfFurAffinityNoSession('FurAffinity feed');
    return _faPagedList(
      key: 'feed',
      firstUrl: '/msg/submissions/new@72',
      page: page,
      cancelToken: cancelToken,
    );
  }

  /// §329 recent journals from watched artists, from the
  /// message center (`/msg/others/`, HAR 2026-12-14). No
  /// pagination: the page is the recent list itself.
  Future<List<FurAffinityJournal>> furAffinityRecentJournals({
    CancelToken? cancelToken,
  }) async {
    if (!_isFurAffinity) {
      throw UnsupportedError(
        'FurAffinity journals are only available on FurAffinity.',
      );
    }
    _throwIfFurAffinityGuest('FurAffinity journals');
    _throwIfFurAffinityNoSession('FurAffinity journals');
    final Document doc = await _faGetDocument(
      '/msg/others/',
      cancelToken: cancelToken,
    );
    return furAffinityRecentJournalsPage(doc);
  }

  /// One FurAffinity folder as a synthetic pool: every page of
  /// the folder (following its Next form, paced like every FA
  /// read, cookies only in the app), reversed from the site's
  /// newest-first listing into chapter order.
  Future<({FurAffinityFolder folder, List<Post> posts})> furAffinityFolderPool({
    required FurAffinityFolder folder,
    CancelToken? cancelToken,
  }) async {
    if (!_isFurAffinity) {
      throw UnsupportedError(
        'FurAffinity folders are only available on FurAffinity.',
      );
    }
    _throwIfFurAffinityGuest('FurAffinity folder');
    _throwIfFurAffinityNoSession('FurAffinity folder');
    final List<Post> posts = [];
    final Set<int> seen = {};
    String? nextUrl = folder.url;
    String description = folder.description;
    // A folder can hold a whole novel; 100 pages is far past
    // any real one and bounds a markup loop.
    for (int page = 0; page < 100 && nextUrl != null; page++) {
      final Document doc = await _faGetDocument(
        nextUrl,
        cancelToken: cancelToken,
      );
      if (page == 0) {
        description =
            doc
                .querySelector(
                  'meta[property="og:description"], '
                  'meta[name="description"]',
                )
                ?.attributes['content']
                ?.trim() ??
            description;
      }
      final ({List<Post> posts, String? nextUrl}) parsed = furAffinityListPage(
        doc,
        baseUrl: _faBaseUrl,
      );
      posts.addAll(dedupeFaPosts(seen, parsed.posts));
      nextUrl = parsed.nextUrl;
    }
    final List<Post> ordered = posts.reversed.toList();
    return (
      folder: folder.copyWith(count: ordered.length, description: description),
      posts: ordered,
    );
  }

  /// One SoFurry folder as a synthetic pool: every page of
  /// `folder:<handle>/<id>` through the existing profile read,
  /// reversed from the gallery's newest-first listing into
  /// chapter order. Cover is the first page's preview.
  Future<({SoFurryFolderPool folder, List<Post> posts})> soFurryFolderPool({
    required SoFurryFolderPool folder,
    CancelToken? cancelToken,
  }) async {
    if (!_isSoFurry) {
      throw UnsupportedError('SoFurry folders are only available on SoFurry.');
    }
    final List<Post> posts = [];
    final Set<int> seen = {};
    for (int page = 1; page <= 100; page++) {
      final List<Post> pagePosts = await _searchSoFurry(
        page: page,
        query: {'tags': 'folder:${folder.username}/${folder.id}'},
        cancelToken: cancelToken,
      );
      final List<Post> fresh = [
        for (final Post post in pagePosts)
          if (seen.add(post.id)) post,
      ];
      if (fresh.isEmpty) break;
      posts.addAll(fresh);
    }
    final List<Post> ordered = posts.reversed.toList();
    return (
      folder: folder.copyWith(
        count: ordered.length,
        cover:
            folder.cover ??
            ordered.firstOrNull?.preview ??
            ordered.firstOrNull?.sample,
      ),
      posts: ordered,
    );
  }

  /// FurAffinity search: `GET /search/` with the translated query.
  ///
  /// An empty query is the Gallery home: the same search route
  /// with every type checkbox on (art, music, flash, story,
  /// photo, poetry, video), newest first. `/browse/` cannot serve as
  /// the all-types home: its single `cat` select is one category
  /// (visual art by default), so writing/music/video/flash never
  /// appeared and the Reading/Music/Web chips filtered a visual
  /// page down to "No posts". A `type:` token from the content
  /// type bar narrows the checkboxes server-side. Watched
  /// submissions stay in the Timeline and the Feeds FurAffinity
  /// feed ([furAffinityHomeFeed]).
  Future<List<Post>> _searchFurAffinity({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // §384: `fav:<user>` is that user's favourites page,
    // never a search — the params translation drops the
    // metatag and the query degraded to recent uploads.
    final String? favUser = furAffinityFavouritesUser(tags);
    if (favUser != null) {
      _throwIfFurAffinityGuest('Server-side favorites');
      _throwIfFurAffinityNoSession('Server-side favorites');
      // §1252: identity username first — resolving it fetched
      // the home page through the same gated/hidden leg before
      // favorites even started, doubling the skeleton wait.
      final String username = favUser == 'me'
          ? identity.username ??
                await _furAffinitySessionUsername(cancelToken: cancelToken) ??
                ''
          : favUser;
      final List<Post> posts = await _faPagedList(
        key: 'favorites:$username',
        firstUrl: '/favorites/$username/',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return _filterFurAffinity(posts);
    }
    // Search pages are numbered, not linked: new submissions
    // landing mid-scroll shift results between pages, so the
    // page is deduped by submission id against the earlier pages
    // of this query (audit §2.4), like [_faPagedList]. The NSFW
    // switch changes the server-side rating checkboxes, so it
    // is part of the walk state key, matching the query cache.
    final int searchPage = page ?? 1;
    final bool nsfwHidden = nsfwHiddenSwitch.value;
    final String stateKey =
        '${nsfwHidden ? 'nsfw-off' : 'nsfw-on'}|${tags.trim()}';
    final Set<int> seen = _faSearchSeenIds.putIfAbsent(stateKey, () => {});
    if (searchPage == 1) {
      seen.clear();
      _faSearchEmptyQueryFallback.remove(stateKey);
      _faSearchNextRawPage.remove(stateKey);
      _faBrowseNextRawPage.remove(stateKey);
    }
    final Map<String, String> searchParams = furAffinitySearchParams(
      tags,
      nsfwHidden: nsfwHidden,
    );
    // Operator-free Home/type/Hot feeds are the q=* contract;
    // keyword/author searches carry operators in q and paginate
    // by target page directly (see furAffinitySearchPageParams).
    final bool typeFeed = searchParams['q'] == '*';
    // The chips the search query asks for. The search route's
    // type checkboxes only filter when a keyword is present
    // (dragon HAR): without one, `q=*` comes back empty and
    // the empty-q fallback is the site's recent-uploads page,
    // which ignores the checkboxes — every chip showed the
    // same grid (phone 2026-12-11). Operator-free feeds
    // therefore read Browse, which filters server-side by
    // category; the HAR contract stays for keyword searches.
    final Set<GalleryContentType> requestedTypes = galleryContentTypesFromTags(
      tags,
    );
    // Hot All sorts by popularity on the search route (its
    // empty-q fallback owns the walk). Hot by category cannot:
    // q=* is empty and a typed chip never falls back, so only
    // All loaded on phone (2026-12-11). Typed Hot therefore
    // reads the same Browse categories as the Home chips —
    // Browse has no popularity sort, so it is recent within
    // the category, honestly, instead of "No posts".
    final bool isHot = searchParams['order-by'] == 'popularity';
    final List<int>? browseCats =
        typeFeed && (!isHot || requestedTypes.isNotEmpty)
        ? _furAffinityBrowseCats(requestedTypes)
        : null;
    if (browseCats != null) {
      return _searchFurAffinityBrowse(
        cats: browseCats,
        imageOnly:
            requestedTypes.length == 1 &&
            requestedTypes.single == GalleryContentType.image,
        searchParams: searchParams,
        searchPage: searchPage,
        limit: limit,
        seen: seen,
        stateKey: stateKey,
        cancelToken: cancelToken,
      );
    }
    Future<Document> fetchSearch(Map<String, String> params, int rawPage) =>
        _faGetDocument(
          '/search/',
          queryParameters: {
            ...params,
            ...furAffinitySearchPageParams(rawPage, typeFeed: typeFeed),
            // The search form's page size is 72.
            'perpage': min(limit ?? 72, 72),
          },
          cancelToken: cancelToken,
        );

    // One logical page may need several raw FA pages: a raw page
    // whose figures all dedupe against earlier pages is not the
    // end of the feed.
    // Returning it empty would make the infinite query declare
    // "No more posts" while FA still has new figures on the
    // next raw page, so keep scanning (bounded) until fresh
    // posts appear or FA truly serves an empty page.
    int rawPage = max(searchPage, _faSearchNextRawPage[stateKey] ?? searchPage);
    int duplicateScans = 0;
    for (int scanned = 0; scanned < 10; scanned++, rawPage++) {
      // The empty-q fallback is the recent-uploads page, which
      // ignores the type checkboxes: it may only own an untyped
      // feed (All/Home/Hot), never a typed chip — otherwise
      // every chip serves the same grid.
      // §1252: Hot All skips the known-empty q=* wildcard —
      // it cost a full gated fetch (hidden leg included)
      // before the empty-q popularity page even started.
      final bool useFallback =
          typeFeed &&
          requestedTypes.isEmpty &&
          (isHot || _faSearchEmptyQueryFallback.contains(stateKey));
      Document doc = await fetchSearch(
        useFallback ? {...searchParams, 'q': ''} : searchParams,
        rawPage,
      );
      List<Post> parsedPosts = furAffinityListPage(
        doc,
        baseUrl: _faBaseUrl,
      ).posts;
      // Phone regression 2026-12-10: the type-only/home wildcard
      // (`q=*`) can come back with no readable results at all, so
      // Gallery showed a false "No posts" for every chip. An empty
      // q is the site's proven recent-uploads fallback. Once the
      // fallback serves a page it owns the rest of the walk:
      // later pages stay on empty q (with the same Next-form
      // pagination) instead of switching result sets mid-scroll.
      // It only applies to untyped feeds: a typed chip whose
      // wildcard comes back empty is honestly empty, not the
      // recent-uploads grid under a wrong chip.
      if (parsedPosts.isEmpty &&
          typeFeed &&
          requestedTypes.isEmpty &&
          !useFallback) {
        doc = await fetchSearch({...searchParams, 'q': ''}, rawPage);
        parsedPosts = furAffinityListPage(doc, baseUrl: _faBaseUrl).posts;
        if (parsedPosts.isNotEmpty) {
          _faSearchEmptyQueryFallback.add(stateKey);
        }
      }
      if (parsedPosts.isEmpty) {
        final int figures = furAffinityListFigureCount(doc);
        if (figures > 0) {
          throw UnsupportedError(
            'FurAffinity returned $figures submissions that FluffyHoofs '
            'could not read. Try again; if it persists, the page '
            'layout may have changed.',
          );
        }
        // A keyword search may genuinely have no matches, and so
        // may a typed chip whose wildcard comes back empty. The
        // untyped home feed may not: page 1 empty there means
        // the session, ratings or search route failed, and
        // presenting it as "No posts" hides the real problem.
        if (searchPage == 1 && typeFeed && requestedTypes.isEmpty) {
          final bool ratingsBlocked = furAffinitySearchPageInfo(
            doc,
          ).allowedRatings.isEmpty;
          throw UnsupportedError(
            ratingsBlocked
                ? 'FurAffinity blocked every rating for this account. '
                      'Check the account content settings, then try again.'
                : 'FurAffinity returned no readable submissions. '
                      'Reconnect the website session and try again.',
          );
        }
        _faSearchNextRawPage[stateKey] = rawPage + 1;
        return const [];
      }
      _faSearchNextRawPage[stateKey] = rawPage + 1;
      // Regression guard (phone 2026-12-10): the server type
      // checkboxes are the filter. The previous build kept
      // every figure FA returned and merely relabelled it to
      // the chip (wrong badges, but content present); dropping
      // figures whose class disagreed with the chip emptied
      // Video, because FA serves embedded-video submissions
      // as t-image figures. Keep every returned figure, with
      // its real parsed type/ext — never relabel, never drop.
      final List<Post> fresh = dedupeFaPosts(seen, parsedPosts);
      Logger('FurAffinity').info('FurAffinity leg', {
        'leg': 'search-page',
        'outcome': fresh.isEmpty ? 'duplicate' : 'ok',
        'page': searchPage,
        'rawPage': rawPage,
        'posts': parsedPosts.length,
        'fresh': fresh.length,
      });
      if (fresh.isNotEmpty) return fresh;
      // §1251: two fully-duplicate raw pages in a row mean
      // the walk is not advancing (page ignored / window
      // stuck); scanning ten slow gated pages was the
      // eternal scroll spinner. End honestly instead.
      if (++duplicateScans >= 2) return const [];
    }
    return const [];
  }

  /// Browse (`/browse/`) categories for an operator-free
  /// (no-keyword) FurAffinity feed, by Gallery chip.
  ///
  /// Returns the categories to read, an empty list for the
  /// unfiltered global recent feed, or null when the feed has
  /// no Browse equivalent and must stay on `/search/`.
  /// Values are FurAffinity's own browse select, HAR-verified
  /// 2026-12-11 (`furaffinity-browse.har`): cat=1 is "All",
  /// not Visual Art — the request itself spells All as cat=0
  /// (with atype=0, species=0, per_page). Story=13,
  /// Poetry=14, Prose=15, Music=16, Podcasts=17, Flash=7,
  /// Interactive Media=40. There is no single Image category
  /// (Artwork Digital=2, Traditional=3, Photography=11,
  /// Pixel Art=36, ...), so Image reads the All feed and
  /// keeps its image figures. Video reads the animation
  /// categories (2D/3D/Pixel Animation=37/38/39): the
  /// type-video search only filters with a keyword (dragon
  /// HAR, 10 t-video figures), and the operator-free q=*
  /// wildcard comes back empty, so the Video chip showed
  /// "No posts" on phone (2026-12-11) while every Browse
  /// chip loaded. Animation is where video submissions
  /// file on the site; keyword Video searches keep the
  /// exact type-video search contract.
  static List<int>? _furAffinityBrowseCats(Set<GalleryContentType> types) {
    if (types.isEmpty) return <int>[];
    if (types.length != 1) return null;
    return switch (types.single) {
      GalleryContentType.image => const <int>[],
      GalleryContentType.music => const [16, 17],
      GalleryContentType.reading => const [13, 14, 15],
      GalleryContentType.web => const [7, 40],
      GalleryContentType.video => const [37, 38, 39],
      GalleryContentType.all => <int>[],
    };
  }

  /// An operator-free FurAffinity feed read from Browse
  /// (`/browse/`), which filters server-side by category.
  ///
  /// One category per fetch (Browse's `cat` is a single
  /// select); several cats advance in lockstep, one raw
  /// page each per scan, and their figures merge in cat
  /// order. A logical page is a single direct fetch per
  /// cat — no Next-form walk and no empty-q fallback — so
  /// the grid appears after one gated fetch instead of a
  /// sequential scan of up to ten raw search pages.
  Future<List<Post>> _searchFurAffinityBrowse({
    required List<int> cats,
    bool imageOnly = false,
    required Map<String, String> searchParams,
    required int searchPage,
    required int? limit,
    required Set<int> seen,
    required String stateKey,
    required CancelToken? cancelToken,
  }) async {
    final int pageSize = min(limit ?? 72, 72);
    Future<Document> fetchBrowse(int? cat, int rawPage) => _faGetDocument(
      '/browse/',
      queryParameters: {
        // HAR 2026-12-11: the site's own Browse request is
        // cat=0&atype=0&species=0&per_page=72&page=N.
        'cat': cat ?? 0,
        'atype': 0,
        'species': 0,
        'page': rawPage,
        'per_page': pageSize,
        // Browse spells rating checkboxes with underscores;
        // carry over exactly the ratings the search params
        // selected (NSFW off already dropped Adult there).
        for (final String rating in const ['general', 'mature', 'adult'])
          if (searchParams['rating-$rating'] == '1') 'rating_$rating': '1',
      },
      cancelToken: cancelToken,
    );
    // No cat at all (All) reads the global recent feed.
    // Category 0 is the walk-state key for that feed: no
    // real browse category uses it.
    final List<int?> catSlots = cats.isEmpty ? <int?>[null] : cats;
    final Map<int, int> nextByCat = _faBrowseNextRawPage.putIfAbsent(
      stateKey,
      () => {},
    );
    final List<int> rawPages = [
      for (final int? cat in catSlots)
        max(searchPage, nextByCat[cat ?? 0] ?? searchPage),
    ];
    Document? lastDoc;
    int duplicateScans = 0;
    for (int scanned = 0; scanned < 10; scanned++) {
      final List<Post> merged = [];
      for (int i = 0; i < catSlots.length; i++) {
        final Document doc = await fetchBrowse(catSlots[i], rawPages[i]);
        lastDoc = doc;
        merged.addAll(furAffinityListPage(doc, baseUrl: _faBaseUrl).posts);
        rawPages[i]++;
      }
      for (int i = 0; i < catSlots.length; i++) {
        nextByCat[catSlots[i] ?? 0] = rawPages[i];
      }
      if (merged.isEmpty) {
        final int figures = lastDoc == null
            ? 0
            : furAffinityListFigureCount(lastDoc);
        if (figures > 0) {
          throw UnsupportedError(
            'FurAffinity returned $figures submissions that FluffyHoofs '
            'could not read. Try again; if it persists, the page '
            'layout may have changed.',
          );
        }
        if (searchPage == 1) {
          final bool ratingsBlocked = lastDoc == null
              ? false
              : furAffinitySearchPageInfo(lastDoc).allowedRatings.isEmpty;
          throw UnsupportedError(
            ratingsBlocked
                ? 'FurAffinity blocked every rating for this account. '
                      'Check the account content settings, then try again.'
                : 'FurAffinity returned no readable submissions. '
                      'Reconnect the website session and try again.',
          );
        }
        return const [];
      }
      // Regression guard (phone 2026-12-10): keep every figure
      // Browse returned, with its real parsed type/ext — never
      // relabel. The one filter is Image: Browse has no Image
      // category (cat=1 is All), so its All feed keeps only
      // image figures and the scan walks on if a page is all
      // writing/music.
      final bool anyUnseen = merged.any((post) => !seen.contains(post.id));
      final List<Post> fresh = dedupeFaPosts(
        seen,
        imageOnly
            ? merged
                  .where(
                    (post) => const {
                      'jpg',
                      'jpeg',
                      'png',
                      'gif',
                      'webp',
                      'bmp',
                      'avif',
                    }.contains(post.ext),
                  )
                  .toList()
            : merged,
      ).take(pageSize).toList();
      Logger('FurAffinity').info('FurAffinity leg', {
        'leg': 'browse-page',
        'outcome': fresh.isNotEmpty
            ? 'ok'
            : anyUnseen
            ? 'filtered'
            : 'duplicate',
        'page': searchPage,
        'posts': merged.length,
        'fresh': fresh.length,
      });
      if (fresh.isNotEmpty) return fresh;
      // §1251: as the search walk — two fully-duplicate
      // raw pages end the feed instead of ten slow gated
      // fetches behind one scroll spinner.
      if (!anyUnseen && ++duplicateScans >= 2) return const [];
    }
    return const [];
  }

  /// Toggles the favorite state of a FurAffinity submission.
  ///
  /// The toggle is a plain `GET` to the `/fav/:id/?key=...` (or
  /// `/unfav/:id/?key=...`) link scraped from the submission page —
  /// that is what the site's own button does, and what the
  /// community clients do. The submission is always re-read first:
  /// a grid partial carries no fav state at all, and a cached link
  /// can be stale. Dio goes first; on a challenge, a signed-out
  /// answer, a 403, an unparseable answer or any other recoverable
  /// failure the current state is confirmed before falling back to
  /// the hidden WebView (whose cookies and clearance are live), so
  /// a Dio toggle that actually landed is never undone by a second
  /// toggle. The final state is confirmed with a fresh submission
  /// fetch either way.
  Future<void> _faToggleFavorite({
    required int id,
    required bool favorite,
    CancelToken? cancelToken,
  }) async {
    _throwIfFurAffinityGuest('Favorites');
    _throwIfFurAffinityNoSession('Favorites');
    final Post currentPost = await get(id: id, cancelToken: cancelToken);
    if (currentPost.isFavorited == favorite) return;
    final String? favUrl = _faFavUrls[id];
    if (favUrl == null || favUrl.contains('/fav/') != favorite) {
      throw const FormatException(
        'FurAffinity: could not load the fav button for this '
        'submission (the submission page markup may have changed).',
      );
    }

    Future<bool> confirmed() async =>
        (await get(id: id, cancelToken: cancelToken)).isFavorited == favorite;

    Future<void> viaWebView() async {
      await (furAffinityWebToggleFavorite ??
          FurAffinityWebExecutor.toggleFavorite)(
        // §1223: canonical www seed host, as the read leg.
        host: Uri.parse(_faBaseUrl).host,
        favUrl: favUrl,
        seedCookies: hiddenSeedCookies(identity.headers),
      );
      if (!await confirmed()) {
        throw UnsupportedError(
          'The favorite did not change on FurAffinity. Try again.',
        );
      }
    }

    // The response of a fav-toggle GET: a challenge or signed-out
    // page means the WebView executor runs it instead; anything
    // else is the submission page re-parsed for the new state. A
    // 400 with a body is accepted like a 200 (see [_faGetDocument]).
    Future<bool> acceptResponse(Response response) async {
      if (response.realUri.path.startsWith('/login')) return false;
      final String html = response.data as String? ?? '';
      if (isCloudflareChallenge(response) || isFurAffinityChallengeHtml(html)) {
        return false;
      }
      final Document doc = furAffinityParseHtml(html);
      if (furAffinityLoggedInUser(doc) == null) return false;
      final parsed = furAffinitySubmissionPage(
        doc,
        id: id,
        baseUrl: _faBaseUrl,
      );
      _faFavUrls[id] = parsed.favUrl;
      _faFavStates[id] = parsed.isFavorited;
      return parsed.isFavorited == favorite;
    }

    try {
      final Response response = await dio.get(
        favUrl,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      if (await acceptResponse(response)) return;
    } on DioException catch (e) {
      final Response? bad = e.response;
      if (bad != null &&
          bad.statusCode == 400 &&
          bad.data is String &&
          (bad.data as String).isNotEmpty) {
        try {
          if (await acceptResponse(bad)) return;
        } on Object {
          // Fall through to confirm + WebView fallback below.
        }
      }
      if (isClosedClientError(e)) rethrow;
    } on Object {
      // Unparseable answer: fall through to confirm + fallback.
    }
    // Dio did not prove the new state. It may still have landed
    // (an answer we could not parse): confirm before toggling
    // again in the WebView, or the fallback would undo it.
    try {
      if (await confirmed()) return;
    } on Object {
      // The confirmation read failed too (challenge/session):
      // the WebView toggle + its own confirmation decides, and
      // surfaces the specific error if it cannot.
    }
    await viaWebView();
  }

  /// Throws when a Philomena action needs a signed-in identity (an API
  /// key), because the server has no such thing for anonymous users.
  void _throwIfPhilomenaAnonymous(String action) {
    if (_isPhilomena && _philomenaKey == null) {
      throw UnsupportedError(
        '$action requires signing in with an API key. '
        'Add the account (username + API key) instead of browsing as Guest.',
      );
    }
  }

  static const String _philomenaWebSessionHelp =
      'Connect the website session: open this account, tap Edit, then '
      '"Website session", and sign in on the website (tick "Remember me").';

  /// Throws when a Philomena write needs a website session, because
  /// the JSON API has no fave/vote endpoints and the website's HTML
  /// endpoints only accept a signed-in session cookie. Every
  /// platform has a way to connect one now: the embedded WebView on
  /// mobile, a native browser window on desktop (see
  /// [philomenaDesktopWebView]).
  void _throwIfPhilomenaNoWebSession(String action) {
    if (_isPhilomena && !hasPhilomenaWebSession(identity.headers)) {
      throw UnsupportedError(
        '$action needs a website session, not just an API '
        'key. $_philomenaWebSessionHelp',
      );
    }
  }

  /// Performs one Philomena website write (`fave` or `vote` on the
  /// HTML endpoint) inside a real browser — the hidden embedded
  /// WebView on mobile ([PhilomenaWebExecutor]), the hidden native
  /// browser window on desktop ([PhilomenaDesktopWebExecutor]) —
  /// which passes Anubis, unlike Dio. The CSRF token is read fresh
  /// from the browser page's own meta tag on every write, so there
  /// is no cached token to go stale.
  Future<void> _philomenaWrite({
    required int id,
    required String action,
    required String method,
    Map<String, dynamic>? data,
  }) async {
    // §1177: Furbooru like failed generic; log leg.
    // §1224: full seed; executor drops stale anon
    // first (§1216) and retries full on guest.
    final seed = hiddenSeedCookies(identity.headers);
    final storage = customHostWebStorageRawEntries(identity.headers);
    try {
      if (philomenaDesktopWebView) {
        await PhilomenaDesktopWebExecutor.write(
          host: identity.host,
          path: '/images/$id/$action',
          method: method,
          body: data,
          seedCookies: seed,
          seedWebStorage: storage,
        );
        Logger('PhilomenaLike').info(
          'PhilomenaLike leg=hidden outcome=ok action=$action '
          'method=$method seeded=${seed.length} '
          'storage=${storage.length}',
        );
        return;
      }
    } on Object catch (e) {
      Logger('PhilomenaLike').info(
        'PhilomenaLike leg=hidden outcome=failed action=$action '
        'method=$method seeded=${seed.length} '
        'error=${e.runtimeType} '
        'detail=${hiddenSessionJsErrorDetail(e)}',
      );
      rethrow;
    }
    // §1266: mobile seeded like desktop (host + saved
    // session); unseeded it died guest/expired on Android.
    try {
      await PhilomenaWebExecutor.write(
        host: identity.host,
        path: '/images/$id/$action',
        method: method,
        body: data,
        seedCookies: seed,
        seedWebStorage: storage,
      );
      Logger('PhilomenaLike').info(
        'PhilomenaLike leg=hidden outcome=ok action=$action '
        'method=$method seeded=${seed.length} '
        'storage=${storage.length}',
      );
    } on Object catch (e) {
      Logger('PhilomenaLike').info(
        'PhilomenaLike leg=hidden outcome=failed action=$action '
        'method=$method seeded=${seed.length} '
        'error=${e.runtimeType} '
        'detail=${hiddenSessionJsErrorDetail(e)}',
      );
      rethrow;
    }
  }

  Future<Post> get({required int id, CancelToken? cancelToken}) async {
    if (_isIwiftp) {
      final Post? cached = _iwiftpPosts[id];
      if (cached == null) {
        throw UnsupportedError(
          'This IWIFTP file is not in the current listing. '
          'Search or open its folder again to load it.',
        );
      }
      if (postIsProhibited(host: identity.host, post: cached)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return cached;
    }
    if (_isYerfVcl) {
      return _getYerfVcl(id, cancelToken: cancelToken);
    }
    if (_isNewgrounds) {
      return _getNewgrounds(id, cancelToken: cancelToken);
    }
    if (_isPawchive) {
      return _getPawchive(id, cancelToken: cancelToken);
    }
    if (_isVerMangaPorno) {
      final Post post = await _getVerMangaPorno(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isVerComicsPorno) {
      final Post post = await _getVerComicsPorno(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isNhentai) {
      final Post post = await _getNhentai(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isNyiff) {
      final Post post = await _getNyiff(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isLionWebsite) {
      final Post post = await _getLionWebsite(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isYiffParty) {
      final Post post = await _getYiffParty(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isHentaiDb) {
      final Post post = await _getHentaiDb(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isTmoHentai) {
      final Post post = await _getTmoHentai(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isMyGallery) {
      final Post post = await _getMyGallery(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isBatCave) {
      final Post post = await _getBatCave(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isHanimu) {
      final Post post = await _getHanimu(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isComix) {
      final Post post = await _getComix(id, cancelToken: cancelToken);
      if (postIsProhibited(host: identity.host, post: post)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isToonkotsu) {
      final Post post = await _getToonkotsu(id, cancelToken: cancelToken);
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isMangaDex) {
      try {
        final Post post = await mangaDexSubmission(
          dio,
          id,
          preferredLanguage: mangaDexPreferred,
          cancelToken: cancelToken,
        );
        if (postIsProhibited(
          host: identity.host,
          post: post,
          headers: identity.headers,
        )) {
          throw UnsupportedError(prohibitedContentMessage);
        }
        return post;
      } on MangaDexException catch (e) {
        throw UnsupportedError(e.message);
      }
    }
    if (_isFList) {
      final Post? cached = _fListPosts[id];
      if (cached != null &&
          postIsProhibited(host: identity.host, post: cached)) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      if (cached != null) {
        // The list post cannot know the bookmark state (a
        // search result reads unfavorited even when the
        // character is bookmarked, so the heart lied and a
        // "like" on an already-bookmarked character looked
        // lost). Read it fresh from the profile, best
        // effort: failure keeps the cached post.
        if (cached.sources.isNotEmpty) {
          try {
            final String? cookie = customHostCookieHeader(identity.headers);
            final Response<dynamic> profile = await dio.get<dynamic>(
              cached.sources.first,
              options: Options(
                responseType: ResponseType.plain,
                headers: {
                  HttpHeaders.cookieHeader: cookie == null || cookie.isEmpty
                      ? 'warning=1'
                      : 'warning=1; $cookie',
                  'Referer': cached.sources.first,
                  // Profile HTML is a navigation read; the
                  // JSON XHR shape (§42) is only for the
                  // json/ endpoints and can serve a stripped
                  // page without kinks (§101).
                  'Accept':
                      'text/html,application/xhtml+xml,'
                      'application/xml;q=0.9,*/*;q=0.8',
                },
              ),
              cancelToken: cancelToken,
            );
            // §138: one parse, off the UI isolate — this
            // detail read used to parse the same large
            // profile three times on the main thread
            // (signals + bookmark + enrichment).
            final enrichment = await compute(
              fListProfileEnrichmentFromHtml,
              '${profile.data ?? ''}',
            );
            if (fListProfileIsProhibited(
              kinkTags: enrichment.acceptedKinkTags,
              apparentAge: enrichment.apparentAge,
            )) {
              throw UnsupportedError(prohibitedContentMessage);
            }
            final bool? bookmarked = fListBookmarkActionFromProfileHtml(
              '${profile.data ?? ''}',
            ).isBookmarked;
            // §125: the profile read must also enrich the
            // detail — description, every kink as a tag and
            // gender/sexuality. It used to update only the
            // bookmark and discard the rest, so a post that
            // reached the detail unenriched (pool posts,
            // background chunk, failed list read) showed
            // only Artist/Character forever.
            final String gender = customHostNormalizeTag(enrichment.gender);
            final String sexuality = customHostNormalizeTag(
              enrichment.sexuality,
            );
            List<String> merged(String category, List<String> add) => [
              ...?cached.tags[category],
              for (final String tag in add)
                if (!(cached.tags[category] ?? const []).contains(tag)) tag,
            ];
            final Post updated = cached.copyWith(
              isFavorited: bookmarked ?? cached.isFavorited,
              description:
                  (cached.description.trim().isEmpty ||
                          cached.description.trim().endsWith(
                            'profile image',
                          )) &&
                      enrichment.description.isNotEmpty
                  ? enrichment.description
                  : cached.description,
              tags: {
                ...cached.tags,
                if (enrichment.kinkTags.isNotEmpty)
                  'general': merged('general', enrichment.kinkTags),
                if (gender.isNotEmpty) 'gender': merged('gender', [gender]),
                if (sexuality.isNotEmpty)
                  'sexuality': merged('sexuality', [sexuality]),
              },
            );
            _fListPosts[id] = updated;
            return updated;
          } on UnsupportedError {
            rethrow;
          } on Object {
            // Keep the cached post; the toggle re-reads anyway.
          }
        }
        return cached;
      }
      throw UnsupportedError(
        'That F-List image is not loaded yet. Open it from a '
        'Gallery search first.',
      );
    }
    if (_isSoFurry) {
      return _getSoFurry(id, cancelToken: cancelToken);
    }
    if (_isBooth) {
      return _getBooth(id, cancelToken: cancelToken);
    }
    if (_isItch) {
      return _getItch(id, cancelToken: cancelToken);
    }
    if (_isAnthroArt) {
      return _getAnthroArt(id, cancelToken: cancelToken);
    }
    if (_isInkbunny) {
      final Post post = await _getInkbunny(id, cancelToken: cancelToken);
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isWeasyl) {
      final Post post = await weasylSubmission(
        dio,
        id,
        apiKey: _weasylApiKey,
        cancelToken: cancelToken,
      );
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isItaku) {
      final Post post;
      try {
        post = await itakuSubmission(dio, id, cancelToken: cancelToken);
      } on ItakuException catch (e) {
        throw UnsupportedError(e.message);
      }
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isKomga) {
      final Post post;
      try {
        post = await komgaSubmission(
          dio,
          base: _komgaBase,
          apiKey: _komgaApiKey,
          syntheticId: id,
          cancelToken: cancelToken,
        );
      } on KomgaException catch (e) {
        throw UnsupportedError(e.message);
      }
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isRule34) {
      final Post post = await _getRule34(id, cancelToken: cancelToken);
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isFursuitDb) {
      return _getFursuitDb(id, cancelToken: cancelToken);
    }
    if (_isTailspace) {
      return _getTailspace(id, cancelToken: cancelToken);
    }
    if (_isFurPic) {
      return _getFurPic(id, cancelToken: cancelToken);
    }
    if (_isEhentai) {
      final Post post = await _getEhentai(id, cancelToken: cancelToken);
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isCustomHostGallery) {
      return _getCustomHost(id, cancelToken: cancelToken);
    }
    if (_isWildDream) {
      return _getWildDream(id, cancelToken: cancelToken);
    }
    if (_isReddit) {
      return _getReddit(id, cancelToken: cancelToken);
    }
    if (_isPixiv) {
      final Post post = await _getPixiv(id, cancelToken: cancelToken);
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        throw UnsupportedError(prohibitedContentMessage);
      }
      return post;
    }
    if (_isBluesky) {
      return _getBluesky(id, cancelToken: cancelToken);
    }
    if (_isDeviantArt) {
      // Signed in and the deviation's API id is known (it was
      // listed through the API in this run): the official
      // deviation + metadata, with mature content unblurred.
      String? uuid = deviantArtDeviationUuid(id);
      if (uuid == null && _deviantArt.hasSession) {
        // RSS text search carries no API UUID, so signed-in
        // details used to fall through to guest oEmbed and its
        // blurred mature image. Resolve the UUID from the
        // author's OAuth gallery (bounded, newest first).
        final Post? rssPost = _deviantArtListPosts[id];
        final String? canonical =
            rssPost?.sources.firstOrNull ?? deviantArtCanonicalUrl(id);
        final String? author =
            rssPost?.uploaderName ??
            (canonical == null
                ? null
                : parseDeviantArtLink(canonical)?.username);
        if (author != null && author.isNotEmpty) {
          try {
            uuid = await _deviantArt.resolveDeviationUuid(
              username: author,
              numericId: id,
              maxPages: 4,
              canonicalUrl: canonical,
              cancelToken: cancelToken,
            );
          } on DeviantArtException {
            uuid = null;
          }
        }
      }
      if (uuid != null && _deviantArt.hasSession) {
        try {
          final Map<String, dynamic> deviation = await _deviantArt.deviation(
            uuid,
            cancelToken: cancelToken,
          );
          Post? post = deviantArtPostFromApiDeviation(deviation);
          final Post? listPost = _deviantArtListPosts[id];
          post ??= listPost;
          if (post == null) {
            throw const DeviantArtException(
              'That deviation could not be read on DeviantArt.',
            );
          }
          // The detail endpoint can return a blurred mature
          // variant even with mature_content=true; never let it
          // degrade media already listed through OAuth.
          if (listPost != null &&
              listPost.file != null &&
              listPost.ext == post.ext) {
            post = post.copyWith(
              file: listPost.file,
              sample: listPost.sample,
              preview: listPost.preview,
            );
          }
          final List<Map<String, dynamic>> metadata = await _deviantArt
              .deviationMetadata([uuid], cancelToken: cancelToken);
          if (metadata.isNotEmpty) {
            post = deviantArtPostWithMetadata(post, metadata.first);
          }
          _deviantArtListPosts[post.id] = post;
          return post;
        } on DeviantArtException catch (e) {
          throw UnsupportedError(e.message);
        }
      }
      // Guest detail, via oEmbed: the canonical URL comes from
      // the cached list post (the id alone cannot be turned back
      // into a URL), and the oEmbed response fills in the tags and
      // counts the RSS does not carry.
      final Post? listPost = _deviantArtListPosts[id];
      final String? canonicalUrl =
          listPost?.sources.firstOrNull ?? deviantArtCanonicalUrl(id);
      if (canonicalUrl == null) {
        throw UnsupportedError(
          'That deviation is not loaded yet. Open it from a '
          'gallery or a search first — DeviantArt has no lookup '
          'by id, so the app needs the deviation link.',
        );
      }
      try {
        final Response response = await dio.get(
          '$deviantArtOEmbedBase/oembed',
          queryParameters: {'url': canonicalUrl},
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        return deviantArtPostFromOEmbed(
          data,
          listPost: listPost,
          canonicalUrl: canonicalUrl,
        );
      } on DioException catch (e) {
        throw UnsupportedError(_deviantArtOEmbedError(e));
      }
    }
    if (_isYerf) {
      // The id is a hash of `<slug>/<file>` and cannot be turned
      // back into a URL, so the detail starts from the cached
      // listed post. A front-page card is partial (no
      // description, epoch date): enrich it from the artist
      // gallery, whose items carry description, filename and
      // the real date, paging until the work is found.
      final Post? cached = _yerfPosts[id];
      if (cached == null) {
        // Cold deep link: the parser registered slug+file.
        final ref = yerfWorkRef(id);
        if (ref == null) {
          throw UnsupportedError(
            'That yerf work is not loaded yet. Open it from an '
            'artist gallery or the front page first.',
          );
        }
        for (int page = 1; page <= 30; page++) {
          final result = await _fetchYerfPageResult(
            '/${ref.slug}',
            page: page,
            cancelToken: cancelToken,
          );
          for (final Post post in result.posts) {
            if (post.id == id) return post;
          }
          if (!result.hasNextPage || result.posts.isEmpty) break;
        }
        throw UnsupportedError(
          'That yerf work was not found in the artist gallery.',
        );
      }
      final bool partial =
          cached.description.trim().isEmpty ||
          cached.createdAt.millisecondsSinceEpoch == 0;
      if (!partial) return cached;
      final String? slug = cached.sources.isEmpty
          ? null
          : parseYerfLink(cached.sources.first)?.slug;
      if (slug == null || slug.isEmpty) return cached;
      for (int page = 1; page <= 30; page++) {
        final result = await _fetchYerfPageResult(
          '/$slug',
          page: page,
          cancelToken: cancelToken,
        );
        for (final Post post in result.posts) {
          if (post.id == id) return post;
        }
        if (!result.hasNextPage || result.posts.isEmpty) break;
      }
      return _yerfPosts[id] ?? cached;
    }
    if (_isTwitter) {
      // A single tweet, via FxTwitter v2, with one retry for the
      // proxy's transient/404 flap.
      try {
        final Post? post = await fetchTwitterStatusPost(
          dio,
          id,
          cancelToken: cancelToken,
          delay: twitterRetryDelay,
        );
        if (post == null) {
          throw UnsupportedError(
            'That tweet is unavailable (deleted, protected, or the '
            'FxTwitter proxy could not read it).',
          );
        }
        return post;
      } on DioException catch (e) {
        throw UnsupportedError(_twitterFxError(e, 'tweet'));
      }
    }
    if (_isFurAffinity) {
      final Document doc = await _faGetDocument(
        '/view/$id',
        cancelToken: cancelToken,
      );
      final (:post, :favUrl, :isFavorited) = furAffinitySubmissionPage(
        doc,
        id: id,
        baseUrl: _faBaseUrl,
      );
      _faFavUrls[id] = favUrl;
      _faFavStates[id] = isFavorited;
      return post;
    }
    if (_isPhilomena) {
      final Response response = await dio.get(
        '/api/v1/json/images/$id',
        queryParameters: {
          ..._philomenaAuth,
          if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
        }.toQuery(),
        cancelToken: cancelToken,
      );
      final Map<String, dynamic> data = response.data as Map<String, dynamic>;
      final Post post = PhilomenaPost.fromJson(data['image']);
      return PhilomenaPost.applyInteractions([
        post,
      ], parsePhilomenaInteractions(data['interactions'])).first;
    }
    try {
      final Response response = await dio.get(
        '/posts/$id.json',
        queryParameters: {'v2': true, 'mode': 'extended'},
        cancelToken: cancelToken,
      );
      return E621Post.fromJson(response.data);
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      // §549: same honest message as search, no raw Dio dump.
      throw UnsupportedError(
        danbooruHonestErrorMessage(identity.host, error.response?.statusCode),
      );
    }
  }

  Future<List<Post>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) {
    if (_isTwitter ||
        _isDeviantArt ||
        _isYerf ||
        _isBluesky ||
        _isPixiv ||
        _isReddit ||
        _isAnthroArt ||
        _isInkbunny ||
        _isRule34 ||
        _isWeasyl ||
        _isItaku ||
        _isKomga ||
        _isFursuitDb ||
        _isTailspace ||
        _isFurPic ||
        _isCustomHostGallery ||
        _isWildDream ||
        _isBooth ||
        _isItch ||
        _isTumblr ||
        _isMangaDex ||
        _isToonkotsu ||
        _isVerComicsPorno ||
        _isVerMangaPorno ||
        _isNhentai ||
        _isNyiff ||
        _isLionWebsite ||
        _isYiffParty ||
        _isTmoHentai ||
        _isComix ||
        _isBatCave ||
        _isMyGallery ||
        _isHentaiDb ||
        _isHanimu ||
        _isHanime ||
        _isPicarto ||
        _isYerfVcl ||
        _isIwiftp ||
        _isSoFurry) {
      // Text-only tweets/posts have no file (the tile shows the
      // unavailable icon and the detail page shows the text), so
      // the file-null filter would drop them: only Flash posts
      // are filtered out here. The same holds for DeviantArt
      // text deviations and yerf works (whose file is always
      // present, but the shared branch keeps the rule uniform).
      return _search(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      ).then(_filterTwitter);
    }
    if (_isFurAffinity || _isNewgrounds) {
      // FurAffinity list items have no file URL (the thumb stands
      // in for it), so the file-null filter would drop the whole
      // page. Flash stays too: it shows as web content
      // (thumbnail + planet, opens externally). §874:
      // Newgrounds games are the same web content — the
      // swf filter was dropping every Games card from
      // combined Home/Hot.
      return _search(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      ).then(_filterFurAffinity);
    }
    return _search(
      page: page,
      limit: limit,
      query: query,
      cancelToken: cancelToken,
    ).then(_filter);
  }

  Future<List<Post>> _search({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    if (_isMangaDex) {
      return _searchMangaDex(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isToonkotsu) {
      return _searchToonkotsu(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isVerMangaPorno) {
      return _searchVerMangaPorno(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isVerComicsPorno) {
      return _searchVerComicsPorno(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isNhentai) {
      return _searchNhentai(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isNyiff) {
      return _searchNyiff(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isLionWebsite) {
      return _searchLionWebsite(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isYiffParty) {
      return _searchYiffParty(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isHentaiDb) {
      return _searchHentaiDb(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTmoHentai) {
      return _searchTmoHentai(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isMyGallery) {
      return _searchMyGallery(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isBatCave) {
      return _searchBatCave(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isHanimu) {
      return _searchHanimu(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isComix) {
      return _searchComix(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isHanime) {
      return _searchHanime(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isPicarto) {
      return _searchPicarto(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isIwiftp) {
      return _searchIwiftp(page: page, limit: limit, query: query);
    }
    if (_isPawchive) {
      return _searchPawchive(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isYerfVcl) {
      return _searchYerfVcl(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTumblr) {
      return _searchTumblr(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isNewgrounds) {
      return _searchNewgrounds(
        page: page,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isPawpalz) {
      return _searchPawpalz(page: page, query: query, cancelToken: cancelToken);
    }
    if (_isFList) {
      return _searchFList(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isSoFurry) {
      return _searchSoFurry(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isBooth) {
      return _searchBooth(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isItch) {
      return _searchItch(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isAnthroArt) {
      return _searchAnthroArt(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isInkbunny) {
      return _searchInkbunny(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isWeasyl) {
      return _searchWeasyl(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isItaku) {
      return _searchItaku(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isKomga) {
      return _searchKomga(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isRule34) {
      return _searchRule34(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isFursuitDb) {
      return _searchFursuitDb(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTailspace) {
      return _searchTailspace(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isFurPic) {
      return _searchFurPic(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isEhentai) {
      return _searchEhentai(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isCustomHostGallery) {
      return _searchCustomHost(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isWildDream) {
      return _searchWildDream(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isReddit) {
      return _searchReddit(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isPixiv) {
      return _searchPixiv(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isBluesky) {
      return _searchBluesky(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isDeviantArt) {
      return _searchDeviantArt(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isYerf) {
      return _searchYerf(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isTwitter) {
      return _searchTwitter(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isPhilomena) {
      return _searchPhilomena(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    if (_isFurAffinity) {
      return _searchFurAffinity(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    // Danbooru-family search: retry transient failures (timeout,
    // connection, 429, 5xx) with a short backoff instead of
    // holding the skeleton until the 20s receive timeout and
    // then failing the whole page (e621 first open: ~43s to
    // "Failed to load posts", fixed only by Try again).
    // §454: artist uploads — `artist:<name>` is the plain
    // artist tag here, and a `user:<name>` with no uploads
    // (the artist is not a user on the host, e.g.
    // junoandmaxx) falls back to that tag instead of
    // answering No posts for every such artist.
    String danbooruTags = danbooruArtistQuery(query?['tags'] ?? '');
    final String? artistFallback = danbooruUserArtistFallback(danbooruTags);
    if (artistFallback != null &&
        _artistFallbackQueries.contains(danbooruTags)) {
      danbooruTags = artistFallback;
    }
    Future<List<Post>> fetchDanbooru(String tags, {bool guest = false}) async {
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final Response response = await dio.get(
            '/posts.json',
            queryParameters: {
              'page': page,
              'limit': limit,
              'v2': true,
              'mode': 'extended',
              ...?query,
              'tags': nsfwHiddenSwitch.value
                  ? danbooruSafeOnlyTags(tags)
                  : tags,
            }.toQuery(),
            options: guest
                ? Options(extra: {danbooruGuestRetryExtra: true})
                : null,
            cancelToken: cancelToken,
          );
          final List<Post> posts = E621Post.listFromJson(response.data);
          final int hidden = posts.where((post) => post.file == null).length;
          Logger('E621').info('E621 leg', {
            'host': Uri.tryParse(identity.host)?.host ?? identity.host,
            'outcome': posts.isEmpty
                ? 'empty'
                : hidden == posts.length
                ? 'all-hidden'
                : 'ok',
            'guest': guest,
            'page': page ?? 1,
            'posts': posts.length,
            'hidden': hidden,
          });
          // §1016 (Okami, 2026-12-25 16:52 CST): e621
          // Image «No posts» with the site up — every
          // file hidden drops the whole page in the
          // list filter. One guest retry of the public
          // listing; a visible guest page wins, an
          // equally hidden one keeps the signed-in
          // result (never worse, session untouched).
          // §1066: an empty signed page gets the same
          // one guest retry (Philomena §1017 twin) — a
          // stale saved session/blacklist can answer []
          // where the public listing loads.
          if (!guest && posts.isEmpty) {
            final List<Post> guestPosts = await fetchDanbooru(
              tags,
              guest: true,
            );
            if (guestPosts.isNotEmpty) return guestPosts;
          }
          if (!guest &&
              danbooruAllFilesHidden(posts.map((post) => post.file))) {
            final List<Post> guestPosts = await fetchDanbooru(
              tags,
              guest: true,
            );
            if (guestPosts.any((post) => post.file != null)) {
              return guestPosts;
            }
          }
          return posts;
        } on DioException catch (error) {
          final int? status = error.response?.statusCode;
          // §554: 503 is site maintenance, not a blip —
          // retrying only hammers a down server and delays
          // the honest message.
          final bool transient =
              status == null ||
              status == 429 ||
              (status >= 500 && status != 503);
          if (CancelToken.isCancel(error)) rethrow;
          if (!transient || attempt == 2) {
            // §549: never surface the raw DioException dump
            // (e621 503 on the phone); honest message + retry.
            throw UnsupportedError(
              danbooruHonestErrorMessage(identity.host, status),
            );
          }
          await Future<void>.delayed(
            Duration(milliseconds: 1000 * (1 << attempt)),
          );
        }
      }
      throw StateError('unreachable');
    }

    final List<Post> posts = await fetchDanbooru(danbooruTags);
    if (posts.isEmpty &&
        artistFallback != null &&
        danbooruTags != artistFallback) {
      _artistFallbackQueries.add(danbooruTags);
      return fetchDanbooru(artistFallback);
    }
    return posts;
  }

  /// Philomena search: `GET /api/v1/json/search/images`.
  ///
  /// The response is an object (`{"total": ..., "images": [...]}`), not a
  /// bare list like e621's. The e621 tag query is translated to a Philomena
  /// `q` value; when [rawQuery] is true the tags are sent as-is instead
  /// (used by [byIds], which builds a Philomena-native `id:a || id:b`
  /// query — the e621 `id:a,b` form matches nothing on Philomena).
  Future<List<Post>> _searchPhilomena({
    int? page,
    int? limit,
    QueryMap? query,
    bool rawQuery = false,
    bool guest = false,
    bool keepCookie = false,
    bool omitFilter = false,
    int animatedFallbackStage = -1,
    String? animatedFallbackBaseTags,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // Philomena returns 0 results for an empty `q` (verified live:
    // `q=` -> total 0), while e621 returns everything. The home page
    // uses an empty query for Philomena identities (no default
    // homeTags), so an empty query must become `*` ("everything",
    // total 3,514,659) or the home screen stays blank.
    final String effectiveTags = !rawQuery && nsfwHiddenSwitch.value
        ? philomenaNsfwOffTags(tags)
        : tags;
    final String translated = rawQuery
        ? effectiveTags
        : translateE621QueryToPhilomena(effectiveTags);
    final String q = translated.trim().isEmpty ? '*' : translated;
    // A search is a single request, so on a mobile connection a
    // transient failure fails the whole page ("Failed to load
    // posts" on the first tap into a pool, fixed only by "Try
    // again"). Retry with a growing backoff instead of making the
    // user tap: the failure can outlast a short retry (a burst of
    // requests, or a bad stretch of connection, can fail requests
    // for half a minute — one pool tap needed six manual retries),
    // so the waits grow 1s, 2s, 4s, 8s and one tap rides it out.
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'page': page,
            // e621 defaults to 75 posts per page; Philomena's own default
            // is smaller, so pass the same default explicitly.
            'per_page': limit ?? 75,
            'q': q,
            // e621 `order:` metatags in the query become `sf`/`sd`
            // parameters (see [philomenaSortFromQuery]); the translator
            // already dropped them from `q`.
            ...philomenaSortFromQuery(tags),
            if (!guest) ..._philomenaAuth,
            if (!omitFilter && _philomenaFilterId != null)
              'filter_id': _philomenaFilterId,
          }.toQuery(),
          options: guest && !keepCookie
              ? Options(extra: {danbooruGuestRetryExtra: true})
              : null,
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<Post> posts = (data['images'] as List)
            .map<Post>(PhilomenaPost.fromJson)
            .toList();
        Logger('Philomena').info('Philomena leg', {
          'host': Uri.tryParse(identity.host)?.host ?? identity.host,
          'outcome': posts.isEmpty ? 'empty' : 'ok',
          'guest': guest,
          'page': page ?? 1,
          'posts': posts.length,
          'total': data['total'],
          'animated': q.contains('animated:'),
          'filter': !omitFilter && _philomenaFilterId != null,
          'fallback': animatedFallbackStage,
        });
        // §1176 (Okami, 2026-12-30 00:02 CST): Furbooru
        // Video «No posts» con cuenta. El reintento guest
        // solo corría con API key; una sesión web guardada
        // sin key (cookie) también puede vaciar la página
        // firmada donde el listado público carga.
        final bool signedPhilomena =
            _philomenaAuth.isNotEmpty ||
            hasPhilomenaWebSession(identity.headers);
        // §1017 (Okami, 2026-12-25 16:56 CST): Tantabus
        // did not load while e621 did. A stale saved key
        // or website-session cookie can answer an empty
        // page where the public listing loads; one guest
        // retry without key/cookie, a non-empty guest
        // page wins, session untouched, never worse.
        if (posts.isEmpty && !guest && signedPhilomena) {
          final List<Post> guestPosts = await _searchPhilomena(
            page: page,
            limit: limit,
            query: query,
            rawQuery: rawQuery,
            guest: true,
            cancelToken: cancelToken,
          );
          if (guestPosts.isNotEmpty) return guestPosts;
        }
        // §1176 log amendment: the exported log shows
        // Furbooru empty signed AND guest (total 0 both),
        // stored web session absent — so a stale session
        // was not it. Two shared fallbacks, guest only,
        // session untouched, non-empty page wins, never
        // worse: first the same query without the fixed
        // Everything filter_id (site default filter), then
        // for the Video chip the other real field forms
        // (mime_type/original_format) in case the
        // `animated` boolean is not indexed on that host.
        // §1254 (Okami, 2026-12-30 19:18 CST): Furbooru
        // Video still No posts. The §1176 fallback only
        // ever tried its first form: each recursion
        // replaced animated:true with the form, so the
        // next stage found no animated:true to replace
        // and stopped; and it ran only without the
        // Everything filter, whose absence hides the
        // explicit videos the chip should show. Now the
        // original animated query is carried as the
        // base through every stage, forms are tried
        // with the filter first, and only after they
        // are exhausted does the no-filter leg run
        // (resetting the stages for its own pass).
        if (posts.isEmpty && guest && !rawQuery) {
          final String baseTags = animatedFallbackBaseTags ?? tags;
          final int nextStage = animatedFallbackStage + 1;
          final String? fallbackTags = philomenaAnimatedFallbackTags(
            baseTags,
            nextStage,
          );
          if (fallbackTags != null) {
            final List<Post> fallbackPosts = await _searchPhilomena(
              page: page,
              limit: limit,
              query: {...?query, 'tags': fallbackTags},
              guest: true,
              omitFilter: omitFilter,
              animatedFallbackStage: nextStage,
              animatedFallbackBaseTags: baseTags,
              cancelToken: cancelToken,
            );
            if (fallbackPosts.isNotEmpty) return fallbackPosts;
          }
        }
        if (posts.isEmpty &&
            guest &&
            !omitFilter &&
            _philomenaFilterId != null) {
          final List<Post> unfiltered = await _searchPhilomena(
            page: page,
            limit: limit,
            // §1254: restart from the original animated
            // query, not the exhausted fallback form.
            query: {...?query, 'tags': animatedFallbackBaseTags ?? tags},
            rawQuery: rawQuery,
            guest: true,
            omitFilter: true,
            cancelToken: cancelToken,
          );
          if (unfiltered.isNotEmpty) return unfiltered;
        }
        // §454: artist uploads — `uploader:<name>` empty
        // (artist never uploaded here) falls back to the
        // `artist:<name>` tag instead of No posts.
        final String? artistFallback = rawQuery
            ? null
            : philomenaUploaderArtistFallback(tags);
        if (posts.isEmpty && artistFallback != null) {
          _artistFallbackQueries.add(tags);
          return await _searchPhilomena(
            page: page,
            limit: limit,
            query: {...?query, 'tags': artistFallback},
            cancelToken: cancelToken,
          );
        }
        return PhilomenaPost.applyInteractions(
          posts,
          parsePhilomenaInteractions(data['interactions']),
        );
      } on Object catch (error) {
        // Only transient failures retry. A cancel, a 4xx, or the
        // 501 anti-bot challenge ends now in the visible
        // error/Try again instead of holding the skeleton through
        // repeated 10s backoffs (and 501 pressure can block the IP).
        final int? status = error is DioException
            ? error.response?.statusCode
            : null;
        // §1366: a 429/501 cools the shared search
        // queue, not only this call's retry.
        notePhilomenaRateLimit(error);
        // §1018: same refusal shape on the signed-in
        // search itself (Tantabus 501 anti-bot in the
        // log, «Host unavailable», no load while blep
        // and Derpibooru/Furbooru loaded normally): one
        // retry without the key, cookie kept (it may
        // carry the clearance the challenge minted);
        // a non-empty page wins, session untouched,
        // never worse.
        if (!guest &&
            (_philomenaAuth.isNotEmpty ||
                hasPhilomenaWebSession(identity.headers)) &&
            error is DioException &&
            !CancelToken.isCancel(error) &&
            philomenaGuestRetryOnError(status)) {
          try {
            final List<Post> guestPosts = await _searchPhilomena(
              page: page,
              limit: limit,
              query: query,
              rawQuery: rawQuery,
              guest: true,
              keepCookie: true,
              cancelToken: cancelToken,
            );
            if (guestPosts.isNotEmpty) return guestPosts;
          } on Object {
            // Guest failed too: surface the signed-in
            // error below, the honest first failure.
          }
        }
        final bool transient =
            error is DioException &&
            !CancelToken.isCancel(error) &&
            (status == null || status == 429 || status >= 500) &&
            status != 501;
        if (!transient || attempt == 4) rethrow;
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
  }

  /// Philomena-only: the Pools section for a comic/series tag — the
  /// total image count and the first image in oldest-first (reading)
  /// order. The app's search never surfaces the `total`, so this reads
  /// it straight from the search response (`per_page: 1`, sorted by
  /// creation date ascending). The tag is sent with underscores:
  /// Philomena reads a space-separated `q` as one tag name, so the
  /// raw name (`comic:friendship is dragons`) would work here, but
  /// the search page that opens the pool goes through the translator,
  /// which splits on whitespace — underscores keep both paths equal.
  Future<({int total, Post? first})> philomenaPool({
    required String tag,
    CancelToken? cancelToken,
  }) async {
    if (!_isPhilomena) {
      throw UnsupportedError(
        'Pools for comics and series are only supported on Philomena '
        'hosts (Derpibooru, Furbooru, Tantabus).',
      );
    }
    // A pool cover is one search per visible tile, so on a mobile
    // connection a transient failure leaves the tile black for good
    // (the query errors and nothing re-runs it). Retry with a
    // growing backoff instead: the failure can outlast a short
    // retry, so the waits grow 1s, 2s, 4s, 8s.
    for (int attempt = 0; attempt < 5; attempt++) {
      try {
        final Response response = await dio.get(
          '/api/v1/json/search/images',
          queryParameters: {
            'page': 1,
            'per_page': 1,
            'q': tag.replaceAll(' ', '_'),
            'sf': 'created_at',
            'sd': 'asc',
            ..._philomenaAuth,
            if (_philomenaFilterId != null) 'filter_id': _philomenaFilterId,
          }.toQuery(),
          cancelToken: cancelToken,
          // Pool covers are background lookups: never queue them
          // ahead of the search the user opened.
          options: Options(extra: const {'philomenaBackground': true}),
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<dynamic> images = data['images'] as List? ?? const [];
        final Post? first = images.isEmpty
            ? null
            : PhilomenaPost.applyInteractions([
                PhilomenaPost.fromJson(images.first),
              ], parsePhilomenaInteractions(data['interactions'])).first;
        return (total: data['total'] as int? ?? 0, first: first);
      } on Object catch (error) {
        if (attempt == 4) rethrow;
        // A 501 is the site's anti-bot challenge: wait 10 seconds
        // instead of retrying immediately (see
        // [philomenaRetryDelay]).
        await Future<void>.delayed(philomenaRetryDelay(attempt, error));
      }
    }
    throw StateError('unreachable');
  }

  /// Filters out "broken" posts.
  /// Flash posts are considered to be broken by default, since we will not be able to display them.
  /// Censored posts, which have contentious tags and are unavailable to anonymous users, are also considered broken.
  /// Posts which are not deleted but have no file are censored.
  List<Post> _filter(List<Post> posts) => posts
      .whereNot((post) => !post.isDeleted && post.file == null)
      .whereNot((post) => post.ext == 'swf')
      .toList();

  /// FurAffinity list filter: list items have no file URL by design
  /// (the thumb stands in for it), and every served type stays —
  /// image/photography, writing, music and flash alike.
  List<Post> _filterFurAffinity(List<Post> posts) => posts;

  /// Twitter pages keep text-only tweets (no file): only Flash
  /// posts are filtered out, like [_filterFurAffinity].
  List<Post> _filterTwitter(List<Post> posts) =>
      posts.whereNot((post) => post.ext == 'swf').toList();

  Future<List<Post>> byIds({
    required List<int> ids,
    bool hidden = false,
    CancelToken? cancelToken,
  }) async {
    if (ids.isEmpty) return [];
    if (_isItch) {
      // §505: games seen through the API/pool list resolve
      // from the known-post registry first; only unknown
      // ids fetch their project page.
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = _itchPosts[id] ?? itchKnownPost(id);
        if (known != null) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isMangaDex) {
      // §672: pool postIds are synthetic chapter ids; serve
      // the chapters the pool just listed from the known
      // registry, fetch only unknown ids (detail resolves
      // fresh page URLs there).
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = mangaDexKnownPost(id);
        if (known != null) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      found.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return found;
    }
    if (_isVerMangaPorno) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = verMangaPornoKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      // Page children resolve through the detail fetch.
      final List<Post> resolved = [
        for (final int id in ids)
          if (verMangaPornoKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isVerComicsPorno) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = verComicsPornoKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      // Page children resolve through the detail fetch.
      final List<Post> resolved = [
        for (final int id in ids)
          if (verComicsPornoKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isNhentai) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = nhentaiKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (nhentaiKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isNyiff) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = nyiffKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (nyiffKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isLionWebsite) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = lionWebsiteKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (lionWebsiteKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isYiffParty) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = yiffPartyKnownPost(id);
        if (known != null && !isYiffPartyPartialPost(known)) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (yiffPartyKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isMyGallery) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = myGalleryKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (myGalleryKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isTmoHentai) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = tmoHentaiKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (tmoHentaiKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isHentaiDb) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = hentaiDbKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (hentaiDbKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isBatCave) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = batCaveKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (batCaveKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isHanimu) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = hanimuKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (hanimuKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isComix) {
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = comixKnownPost(id);
        if (known != null && known.relationships.children.isNotEmpty) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      final List<Post> resolved = [
        for (final int id in ids)
          if (comixKnownPost(id) case final Post post) post,
      ];
      resolved.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return resolved.isEmpty ? found : resolved;
    }
    if (_isToonkotsu) {
      // §694: pool postIds are synthetic chapter ids;
      // serve listed chapters from the known registry,
      // fetch only unknown ids (detail resolves pages).
      final List<Post> found = [];
      for (final int id in ids) {
        final Post? known = toonkotsuKnownPost(id);
        if (known != null) {
          found.add(known);
          continue;
        }
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      found.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return found;
    }
    if (_isReddit) {
      final List<Post> found = [];
      for (final int id in ids) {
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          // A network/DNS failure is not an unavailable post:
          // surface it instead of returning an empty batch that
          // the loader would cache as a permanent miss.
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isPixiv) {
      final List<Post> found = [];
      for (final int id in ids) {
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          // A network/DNS failure is not an unavailable post:
          // surface it instead of returning an empty batch that
          // the loader would cache as a permanent miss.
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isBluesky) {
      return _blueskyByIds(ids, cancelToken: cancelToken);
    }
    if (_isEhentai) {
      // Pool/grid reads resolve page thumbs from gallery
      // HTML only; the full image (quota) loads on open.
      final List<Post> found = [];
      final Map<int, List<int>> pagesByGallery = {};
      for (final int id in ids) {
        final Post? cached = _ehentaiPosts[id];
        if (cached != null && !isEhentaiPartialPost(cached)) {
          found.add(cached);
          continue;
        }
        final ({int gid, int page})? child = ehentaiDecodePagePostId(id);
        pagesByGallery
            .putIfAbsent(child?.gid ?? id, () => [])
            .add(child?.page ?? 1);
      }
      for (final MapEntry<int, List<int>> entry in pagesByGallery.entries) {
        try {
          final EhentaiGallery gallery = await _ehentaiGallery(
            entry.key,
            cancelToken: cancelToken,
          );
          final List<int> pages = entry.value..sort();
          final List<Post> thumbs = await ehentaiPageThumbPosts(
            dio,
            gallery,
            startPage: pages.first,
            count: pages.last - pages.first + 1,
            cancelToken: cancelToken,
          );
          for (final Post post in thumbs) {
            _ehentaiPosts[post.id] = post;
            if (ids.contains(post.id)) found.add(post);
          }
        } on Object catch (e) {
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      found.sort((a, b) => ids.indexOf(a.id).compareTo(ids.indexOf(b.id)));
      return found;
    }
    if (_isDeviantArt ||
        _isYerf ||
        _isYerfVcl ||
        _isAnthroArt ||
        _isFursuitDb ||
        _isTailspace ||
        _isFurPic ||
        _isCustomHostGallery ||
        _isWildDream ||
        _isBooth ||
        _isItch ||
        // §887: Pawchive had no byIds branch, so child
        // previews fell through to a generic id search
        // the parser drops — children detected, never
        // shown. Detail fetch per id, like its siblings.
        _isPawchive ||
        _isSoFurry) {
      // Neither source has a bulk lookup: one detail fetch per
      // id, skipping unavailable ones instead of failing the whole
      // batch. `hidden` has no equivalent and is ignored.
      final List<Post> found = [];
      for (final int id in ids) {
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          // A network/DNS failure is not an unavailable post:
          // surface it instead of returning an empty batch that
          // the loader would cache as a permanent miss.
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isTwitter) {
      // FxTwitter has no bulk lookup: one status fetch per id,
      // skipping unavailable ones instead of failing the whole
      // batch. `hidden` has no Twitter equivalent and is ignored.
      final List<Post> found = [];
      for (final int id in ids) {
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          // A network/DNS failure is not an unavailable post:
          // surface it instead of returning an empty batch that
          // the loader would cache as a permanent miss.
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isFurAffinity) {
      // FurAffinity has no bulk lookup: one submission fetch per
      // id, skipping deleted ones instead of failing the whole
      // batch. `hidden` has no FurAffinity equivalent and is
      // ignored. (Slow by design — one request per second — but the
      // usual caller fetches a single id for the detail page.)
      final List<Post> found = [];
      for (final int id in ids) {
        try {
          found.add(await get(id: id, cancelToken: cancelToken));
        } on Object catch (e) {
          // A network/DNS failure is not an unavailable post:
          // surface it instead of returning an empty batch that
          // the loader would cache as a permanent miss.
          if (isNetworkError(e)) rethrow;
          continue;
        }
      }
      return found;
    }
    if (_isPhilomena) {
      // Philomena has no `id:a,b` list syntax (it matches nothing); ids
      // are combined with `||` instead. Verified against the live API.
      // `hidden` has no Philomena equivalent and is ignored.
      List<Post> found = await _searchPhilomena(
        query: {'tags': ids.map((id) => 'id:$id').join(' || ')},
        limit: min(ids.length, maxPageLimit),
        rawQuery: true,
        cancelToken: cancelToken,
      );
      Map<int, Post> table = {for (Post e in found) e.id: e};
      return ids.map((e) => table[e]).nonNulls.toList();
    }
    String filter = 'id:${ids.join(',')}';
    if (hidden) filter = '$filter status:any';
    List<Post> found = await _search(
      query: {'tags': filter},
      limit: min(ids.length, maxPageLimit),
      cancelToken: cancelToken,
    );
    if (!hidden) found = _filter(found);
    Map<int, Post> table = {for (Post e in found) e.id: e};
    return ids.map((e) => table[e]).nonNulls.toList();
  }

  /// "From the artist" row: e621-family uses its similar/artist
  /// endpoint; every other Gallery source searches the artist's
  /// uploads through its normal search route ([artistQueries] are
  /// source-shaped, e.g. `artist:name`, `user:handle`,
  /// `uploader:name`), so the section exists wherever artist
  /// uploads are selectable. The current post is excluded.
  Future<List<PartialPost>> artistRecommendations({
    required int id,
    List<String> artistQueries = const [],
    int? limit,
    CancelToken? cancelToken,
  }) async {
    // §940: the exclusion list missed Newgrounds,
    // Pawchive, Tumblr, MangaDex, ToonKotsu and sisters,
    // so "From the artist" asked them for the e621
    // similar/artist route and 404ed. One shared known
    // non-booru predicate; unknown/custom hosts keep
    // the booru route.
    final bool danbooruFamily =
        !_isCustomHostGallery &&
        !_isKomga &&
        !isKnownNonBooruHost(identity.host);
    if (danbooruFamily) {
      final Response response = await dio.get(
        '/posts/$id/similar/artist.json',
        queryParameters: {'limit': limit}.toQuery(),
        cancelToken: cancelToken,
      );
      final Map<int, PartialPost> posts = {
        for (final PartialPost post in (response.data['post_data'] as List).map(
          E621Post.partialFromJson,
        ))
          post.id: post,
      };
      return [
        for (final Map<String, dynamic> result
            in (response.data['results'] as List).cast<Map<String, dynamic>>())
          if (posts[result['post_id']] case final PartialPost post)
            if (post.id != id) post,
      ];
    }
    if (artistQueries.isEmpty) return const [];
    final int wanted = limit ?? 12;
    final Map<int, PartialPost> found = {};
    final Set<String> seenImages = {};
    for (final String query in artistQueries) {
      if (found.length >= wanted) break;
      final List<Post> posts = await page(
        page: 1,
        limit: wanted + 1,
        query: {'tags': query},
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        if (post.id == id || found.containsKey(post.id)) continue;
        // FA artist search can return the same submission image
        // under duplicate/reposted ids; the row must not show the
        // identical tile twice (phone evidence 2026-12-10).
        final String? image = post.preview ?? post.sample ?? post.file;
        if (image != null && image.isNotEmpty && !seenImages.add(image)) {
          continue;
        }
        found[post.id] = _partialFromPost(post);
        if (found.length >= wanted) break;
      }
    }
    return found.values.toList();
  }

  PartialPost _partialFromPost(Post post) => PartialPost(
    id: post.id,
    file: post.file,
    sample: post.sample,
    preview: post.preview,
    width: post.width,
    height: post.height,
    ext: post.ext,
    size: post.size,
    tags: post.allTags.toList(),
    uploaderId: post.uploaderId,
    uploaderName: post.uploaderName,
    createdAt: post.createdAt,
    score: post.score,
    vote: post.vote,
    isDeleted: post.isDeleted,
    rating: post.rating,
    favCount: post.favCount,
    isFavorited: post.isFavorited,
    commentCount: post.commentCount,
    pools: post.pools ?? const [],
  );

  /// One Timeline page for this source: followed/recent content
  /// in the feed-tile pattern, text posts included (they belong
  /// here, never in Gallery, and show no placeholder image).
  /// Bluesky: signed-in home timeline, guest What's Hot.
  /// Twitter: recent furry search (guest, no follows exist).
  /// Reddit: configured subreddit, newest first.
  /// Other sources keep the followed-tags Timeline in the UI.
  Future<List<Post>> timelinePage({
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) {
    if (_isBluesky) {
      return _searchBluesky(
        page: page,
        limit: limit,
        query: const {'tags': ''},
        cancelToken: cancelToken,
        includeText: true,
      );
    }
    if (_isTwitter) {
      return _searchTwitter(
        page: page,
        limit: limit,
        query: const {'tags': 'furry'},
        cancelToken: cancelToken,
        includeText: true,
      );
    }
    if (_isReddit) {
      return _searchReddit(
        page: page,
        limit: limit,
        query: const {'tags': 'order:new'},
        cancelToken: cancelToken,
        includeText: true,
      );
    }
    return this.page(page: page, limit: limit, cancelToken: cancelToken);
  }

  /// The subscribed-tags stream behind the viewer Timeline and
  /// New Submissions: posts matching ANY subscribed tag/artist,
  /// newest first.
  ///
  /// Okami 2026-12-13 §224: Timeline only worked on
  /// e621/e926/blep and Bluesky. The cause: subscriptions are
  /// stored as the source's own search query (`user:<artist>`,
  /// `uploader:<artist>`, `artist:<artist>` or a plain tag),
  /// but every branch here dropped colon queries and the
  /// generic fallback joined plain tags with the Danbooru-only
  /// `~tag` OR syntax — so Philomena, DeviantArt, Pixiv,
  /// SoFurry, Tailspace, BOOTH, F-List, Yerf, anthro.art,
  /// WildDream, Inkbunny, Rule34, E-Hentai and the Custom
  /// Hosts searched nothing (or a syntax their search does not
  /// speak). Now each subscription is searched as its own
  /// query through the source's normal search translation and
  /// the pages are merged, deduped and sorted newest first;
  /// one failing subscription never kills the whole Timeline
  /// (its error only surfaces when every subscription failed).
  /// Danbooru-family hosts keep their native `~tag` OR search
  /// for plain tags, Bluesky keeps its hashtag OR search, and
  /// Reddit keeps reading plain tags as subreddits.
  Future<List<Post>> byTags({
    required List<String> tags,
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    page ??= 1;
    // Filter metatags are not subscriptions: searching
    // `rating:e` alone as a word is wrong on sources whose
    // search translation treats it as a filter.
    const Set<String> metaPrefixes = {
      'rating:',
      'order:',
      'sort:',
      'type:',
      'id:',
      'parent:',
      'pool:',
      'fav:',
      'score:',
      'date:',
      'width:',
      'height:',
      'filesize:',
      'duration:',
    };
    // §452: a spaced subscription is one combined search
    // (`artist:okami animated`, or a spaced tag name) and is
    // fetched as that single query, never dropped.
    final List<String> subscribed = tags
        .map((tag) => tag.trim())
        .where(
          (tag) =>
              tag.isNotEmpty &&
              !tag.contains('(') &&
              !tag.contains(',') &&
              !metaPrefixes.any(tag.toLowerCase().startsWith),
        )
        .take(40)
        .toList();
    if (subscribed.isEmpty) return [];

    Future<List<Post>> searchOne(String query, {int? atPage}) => this.page(
      page: atPage ?? page,
      query: {'tags': query},
      limit: limit,
      cancelToken: cancelToken,
    );

    // Merge one search per subscription, sequentially (several
    // sources pace their reads and a fan-out would trip their
    // rate limits), deduped, newest first. Epoch-dated list
    // partials sort by id among themselves.
    Future<List<Post>> merged(List<String> queries) async {
      final Set<int> seen = {};
      final List<Post> posts = [];
      Object? firstError;
      StackTrace? firstStack;
      int failures = 0;
      for (final String query in queries) {
        try {
          for (final Post post in await searchOne(query)) {
            // §1367: tagless list partials (FurAffinity
            // figures) keep their searched plain tag as
            // provenance, or FollowSync can never assign
            // them to the follow that fetched them.
            final Post stamped = stampPlainSearchTag(
              post,
              query,
              // §1380: Pixiv search is partial/tag-translated,
              // returned posts carry the original tag, not
              // the followed name (leftover 5) — same
              // provenance stamp as Philomena §1377.
              // §1386: MangaDex title search returns
              // genre-tagged manga, not the followed
              // word (leftover 3) — same stamp.
              allowTagged: _isPhilomena || _isPixiv || _isMangaDex,
            );
            if (seen.add(stamped.id)) posts.add(stamped);
          }
        } on Object catch (error, stack) {
          failures++;
          if (firstError == null) {
            firstError = error;
            firstStack = stack;
          }
        }
      }
      if (posts.isEmpty && failures == queries.length && firstError != null) {
        Error.throwWithStackTrace(firstError, firstStack ?? StackTrace.current);
      }
      posts.sort((a, b) {
        final int byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
      return posts;
    }

    if (_isBluesky) {
      // Plain subscribed tags are hashtags (one OR search);
      // an artist subscription (`user:<handle>`) is searched
      // as that author's feed and merged in.
      final List<String> hashtags = subscribed
          .where((tag) => !tag.contains(':'))
          .map((tag) => tag.replaceAll(RegExp(r'[^A-Za-z0-9_]'), ''))
          .where((tag) => tag.isNotEmpty)
          .map((tag) => '~#$tag')
          .toList();
      final List<String> authors = subscribed
          .where((tag) => tag.contains(':'))
          .toList();
      if (authors.isEmpty) {
        if (hashtags.isEmpty) return [];
        return searchOne(hashtags.join(' '));
      }
      return merged([if (hashtags.isNotEmpty) hashtags.join(' '), ...authors]);
    }
    if (_isReddit) {
      // Plain subscribed tags name subreddits (with or without
      // r/); `user:<name>` reads that user's submissions.
      final List<String> queries = [
        for (final String tag in subscribed)
          if (tag.contains(':'))
            tag
          else if (normalizeRedditSubreddit(
                tag.toLowerCase().startsWith('r_') ? tag.substring(2) : tag,
              )
              case final String subreddit)
            'r/$subreddit order:new',
      ];
      if (queries.isEmpty) return [];
      return merged(queries);
    }
    if (isDanbooruUploadHost(identity.host)) {
      // Native OR search for plain tags (the chunking keeps a
      // huge subscription list inside the tag limit); colon
      // queries (`user:<name>`) are searched one at a time and
      // merged in, since `~user:<name>` is not Danbooru syntax.
      final List<String> plain = subscribed
          .where((tag) => !tag.contains(':'))
          .map((tag) => tag.replaceAll(' ', '_'))
          .toList();
      final List<String> colon = subscribed
          .where((tag) => tag.contains(':'))
          .toList();
      if (colon.isEmpty) {
        int max = 40;
        int pages = (plain.length / max).ceil();
        int chunkSize = (plain.length / pages).ceil();
        int tagPage = page % pages != 0 ? page % pages : pages;
        int sitePage = (page / pages).ceil();
        List<String> chunk = plain
            .sublist((tagPage - 1) * chunkSize)
            .take(chunkSize)
            .toList();
        return searchOne(chunk.map((e) => '~$e').join(' '), atPage: sitePage);
      }
      return merged([
        if (plain.isNotEmpty) plain.map((e) => '~$e').join(' '),
        ...colon,
      ]);
    }
    if (_isFursuitDb) {
      // Plain subscribed tags are species (the only searchable
      // general tag of a suit); colon queries pass through.
      return merged([
        for (final String tag in subscribed)
          tag.contains(':') ? tag : 'species:$tag',
      ]);
    }
    // Every other source: Philomena, DeviantArt, Pixiv, Yerf,
    // anthro.art, Inkbunny, Rule34, E-Hentai/ExHentai,
    // Tailspace, FurPic, the Custom Hosts, WildDream, SoFurry,
    // F-List and BOOTH all speak their own search translation
    // for a plain tag and for `user:`/`uploader:`/`artist:`
    // queries, so one search per subscription is the shared
    // route. FurPic plain tags honestly error there (no tag
    // search) and are skipped by the merge; its artist
    // subscriptions work.
    return merged(subscribed);
  }

  Future<void> update({required int id, required Map<String, String?> data}) {
    _throwIfPhilomena('Editing posts');
    _throwIfFurAffinity('Editing posts');
    _throwIfTwitter('Editing posts');
    _throwIfDeviantArt('Editing posts');
    _throwIfYerf('Editing posts');
    _throwIfYerfVcl('Editing posts');
    _throwIfIwiftp('Editing posts');
    _throwIfPawchive('Editing posts');
    _throwIfToonkotsu('Editing posts');
    _throwIfVerComicsPorno('Editing posts');
    _throwIfVerMangaPorno('Editing posts');
    _throwIfNhentai('Editing posts');
    _throwIfNyiff('Editing posts');
    _throwIfLionWebsite('Editing posts');
    _throwIfYiffParty('Editing posts');
    _throwIfTmoHentai('Editing posts');
    _throwIfHentaiDb('Editing posts');
    _throwIfMyGallery('Editing posts');
    _throwIfBatCave('Editing posts');
    _throwIfComix('Editing posts');
    _throwIfBluesky('Editing posts');
    _throwIfPixiv('Editing posts');
    _throwIfReddit('Editing posts');
    _throwIfAnthroArt('Editing posts');
    _throwIfInkbunny('Editing posts');
    _throwIfRule34('Editing posts');
    _throwIfFursuitDb('Editing posts');
    _throwIfTailspace('Editing posts');
    _throwIfFurPic('Editing posts');
    _throwIfCustomHostGallery('Editing posts');
    _throwIfWildDream('Editing posts');
    _throwIfBooth('Editing posts');
    _throwIfItch('Editing posts');
    _throwIfSoFurry('Editing posts');
    return dio.put('/posts/$id.json', data: FormData.fromMap(data));
  }

  Future<void> vote({
    required int id,
    required bool upvote,
    required bool replace,
  }) {
    // FurAffinity has no votes at all (no up/down on submissions).
    _throwIfFurAffinity('Voting');
    _throwIfTwitter('Voting');
    _throwIfDeviantArt('Voting');
    _throwIfYerf('Voting');
    _throwIfYerfVcl('Voting');
    _throwIfIwiftp('Voting');
    _throwIfPawchive('Voting');
    _throwIfHanime('Voting');
    _throwIfNewgrounds('Voting');
    _throwIfToonkotsu('Voting');
    _throwIfVerComicsPorno('Voting');
    _throwIfVerMangaPorno('Voting');
    _throwIfNhentai('Voting');
    _throwIfNyiff('Voting');
    // §1280: Yiff Party guest upvote (HAR react
    // LIKE); downvote was not captured, never
    // invented.
    if (_isYiffParty) {
      if (!upvote) {
        throw UnsupportedError(
          'Downvoting is not supported on Yiff Party '
          'in the app yet.',
        );
      }
      return yiffPartyUpvote(dio, id).then((_) {});
    }
    _throwIfLionWebsite('Voting');
    _throwIfTmoHentai('Voting');
    _throwIfHentaiDb('Voting');
    _throwIfMyGallery('Voting');
    _throwIfBatCave('Voting');
    _throwIfComix('Voting');
    // Bluesky has likes (the heart), not up/down votes.
    _throwIfBluesky('Voting');
    _throwIfPixiv('Voting');
    _throwIfReddit('Voting');
    _throwIfAnthroArt('Voting');
    _throwIfInkbunny('Voting');
    // §687 Kurosearch has no votes; heart = local favourite.
    _throwIfRule34('Voting');
    _throwIfFursuitDb('Voting');
    _throwIfTailspace('Voting');
    _throwIfFurPic('Voting');
    _throwIfCustomHostGallery('Voting');
    _throwIfWildDream('Voting');
    _throwIfBooth('Voting');
    _throwIfItch('Voting');
    _throwIfSoFurry('Voting');
    if (_isPhilomena) {
      // Philomena votes live on the website, not in the JSON API
      // (there is no vote route under /api/v1/json — verified live:
      // POST /api/v1/json/images/:id/vote is a 404). They are
      // idempotent server-side: POST (re)places the vote in either
      // direction, DELETE removes it
      // (`lib/philomena/image_votes.ex`: the existing direction is
      // removed before the requested one is inserted). e1547 calls
      // vote with `replace: false` to remove the current vote and
      // `replace: true` to set it, so those map to DELETE and POST.
      _throwIfPhilomenaAnonymous('Voting');
      _throwIfPhilomenaNoWebSession('Voting');
      if (!replace) {
        return _philomenaWrite(id: id, action: 'vote', method: 'DELETE');
      }
      return _philomenaWrite(
        id: id,
        action: 'vote',
        method: 'POST',
        data: {'up': upvote},
      );
    }
    return dio.post(
      '/posts/$id/votes.json',
      queryParameters: {'score': upvote ? 1 : -1, 'no_unvote': replace},
    );
  }

  String? _faSessionUsername;

  /// §1284: Kurosearch site favourites (IndexedDB in
  /// the web-session profile) sync into the app list
  /// once per client; later pages reuse the merge.
  bool _kurosearchFavouritesSynced = false;

  /// The username the saved FurAffinity session actually
  /// belongs to, read from the signed-in navigation of the
  /// home page and cached per client. Null when the page
  /// names no user (session not readable).
  Future<String?> _furAffinitySessionUsername({
    CancelToken? cancelToken,
  }) async {
    final String? cached = _faSessionUsername;
    if (cached != null) return cached;
    try {
      final Document doc = await _faGetDocument('/', cancelToken: cancelToken);
      final String? username = furAffinityLoggedInUser(doc)?.username;
      if (username != null && username.isNotEmpty) {
        _faSessionUsername = username;
      }
      return username;
    } on Object {
      return null;
    }
  }

  Future<List<Post>> favorites({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    // Twitter is guest-only and read-only: there is no account,
    // so there are no server-side favorites.
    _throwIfTwitter('Server-side favorites');
    _throwIfHanime('Server-side favorites');
    // §1097: Hanimu manga has no account favourites;
    // never the generic /favorites.json route.
    _throwIfHanimu('Server-side favorites');
    if (_isNewgrounds) {
      // §816: Favorites fell through to /favorites.json
      // («Failed to load posts»). Route to the signed-in
      // favourites search below.
      return _searchNewgrounds(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isTumblr) {
      // §1447 (Okami 2027-01-02 09:50 CST, Android
      // build §1433–§1445: «Y favoritos no aparece»,
      // Failed to load posts): no Tumblr branch here
      // meant Favorites fell through to the generic
      // e621 `/favorites.json` on tumblr.com (the
      // Newgrounds §816 / Weasyl §1195 twin), even
      // though `fav:me` search already routes to
      // `user/likes` (§978 website, §1304 OAuth
      // offset). Favorites are the account's likes;
      // guest has none — Bookmarks, no local like.
      if (!hasTumblrOAuth(identity.headers) &&
          !hasCustomHostSession(identity.headers)) {
        throw UnsupportedError(
          'Los favoritos de Tumblr necesitan tu sesión '
          'OAuth o web en Editar cuenta. Sin sesión '
          'usa Bookmarks.',
        );
      }
      return _searchTumblr(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isFList) {
      // Favorites = bookmarked characters' images.
      return _searchFList(
        page: page,
        limit: limit,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isDeviantArt) {
      // Favourites are the signed-in account's collections.
      final DeviantArtSession? session = deviantArtSession.session;
      if (session == null) {
        throw const DeviantArtSessionExpiredException(
          'DeviantArt favourites need sign-in. '
          '$deviantArtSignInHelp',
        );
      }
      return _searchDeviantArt(
        page: page,
        limit: limit,
        query: {'tags': 'fav:${session.username}'},
        cancelToken: cancelToken,
      ).then(_filterTwitter);
    }
    if (_isSoFurry) {
      // Favourites are the signed-in user's SoFurry likes.
      final String? username =
          soFurrySession.session?.username ?? identity.username;
      if (username == null) {
        throw UnsupportedError(
          'SoFurry favourites need sign-in. Sign in with a '
          'Personal Access Token in Edit account, or open '
          'fav:<handle> for any user\'s likes as guest.',
        );
      }
      return _searchSoFurry(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$username'},
        cancelToken: cancelToken,
      ).then(_filterTwitter);
    }
    if (_isKomga) {
      throw UnsupportedError(
        'Komga has no favorites/likes. Your reading '
        'progress is under read:read / ondeck: instead.',
      );
    }
    if (_isMangaDex) {
      return _searchMangaDex(
        page: page,
        limit: limit,
        query: {'tags': 'follows:'},
        cancelToken: cancelToken,
      );
    }
    if (_isToonkotsu) {
      throw UnsupportedError(
        'ToonKotsu favorites are not wired in the app. '
        'Use local bookmarks or Subscribe instead.',
      );
    }
    if (_isPawchive) {
      return _pawchiveFavorites(
        page: page,
        limit: limit,
        cancelToken: cancelToken,
      );
    }
    _throwIfYerf('Server-side favorites');
    _throwIfYerfVcl('Server-side favorites');
    _throwIfIwiftp('Server-side favorites');
    _throwIfReddit('Server-side favorites');
    _throwIfAnthroArt('Server-side favorites');
    // §505: itch Favorites is its Favorites collection via
    // API key (branch below); never throw it unsupported.
    if (_isInkbunny) {
      final String? username = identity.username;
      if (username == null || username.isEmpty) {
        throw UnsupportedError(
          'Inkbunny favourites need sign-in. Sign in with '
          'your username and password in Edit account, or '
          'open fav:<username> for any user.',
        );
      }
      return _searchInkbunny(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$username'},
        cancelToken: cancelToken,
      );
    }
    if (_isRule34) {
      // §687 Kurosearch favourites are local in the app
      // (kurosearch.com/favourites, no dedicated account):
      // newest first, posts refetched by id with the pair.
      // §1284: the site's own favourites live in its
      // IndexedDB store in the web-session profile (Drive
      // backup manual), never on the rule34 account list
      // §1260 read — sync those ids in once per client
      // through the seeded hidden session on /favourites.
      // A failed/empty sync never clears the app list and
      // the §1260 account fill below stays as fallback.
      List<int> ids = await KurosearchFavourites.instance.ids(
        identity.username,
      );
      if (!_kurosearchFavouritesSynced) {
        _kurosearchFavouritesSynced = true;
        final WebsitePageScriptRunner? runner = websitePageScriptRunner;
        String outcome = 'no-runner';
        int siteCount = 0;
        if (runner != null) {
          try {
            final String text = await runner(
              pageUrl: rule34KurosearchFavouritesUrl,
              script: kurosearchFavouritesSyncScript,
              seedCookies: hiddenSeedCookies(identity.headers),
              seedWebStorage: customHostWebStorageRawEntries(identity.headers),
            ).timeout(const Duration(seconds: 25));
            final parsed = kurosearchFavouritesSyncParse(jsonDecode(text));
            outcome = parsed.outcome;
            siteCount = parsed.ids.length;
            if (parsed.ids.isNotEmpty) {
              ids = await KurosearchFavourites.instance.mergeSiteIds(
                identity.username,
                parsed.ids,
              );
            }
          } on Object catch (error) {
            outcome = hiddenSessionFailureOutcome(error);
          }
        }
        Logger('Kurosearch').info(
          'Kurosearch leg=favorites-sync outcome=$outcome '
          'site=$siteCount local=${ids.length} '
          'seeded=${hiddenSeedCookies(identity.headers).length} '
          'storage=${customHostWebStorageRawEntries(identity.headers).length}',
        );
      }
      final int pageNumber = page ?? 1;
      final int perPage = (limit ?? 30).clamp(1, 100);
      // §1260: local list alone only holds new app likes;
      // old likes live on the account list fav:<id> via
      // the API. Merge local first, then account, deduped.
      final plan = kurosearchFavouritePagePlan(
        ids,
        page: pageNumber,
        perPage: perPage,
      );
      final List<Post> posts = [];
      final Set<int> seen = {};
      for (final int id in plan.localSlice) {
        try {
          final Post post = (await _getRule34(
            id,
            cancelToken: cancelToken,
          )).copyWith(isFavorited: true);
          if (!postIsProhibited(
                host: identity.host,
                post: post,
                headers: identity.headers,
              ) &&
              seen.add(post.id)) {
            posts.add(post);
          }
        } on Object {
          // A deleted/unavailable favourite never breaks
          // the whole Favourites page.
        }
      }
      final String? username = identity.username;
      if (plan.fill > 0 && username != null && username.isNotEmpty) {
        int apiStart = plan.apiStart;
        for (
          int attempt = 0;
          attempt < 3 && posts.length < perPage;
          attempt++
        ) {
          final List<Post> account;
          try {
            account = await _rule34Posts(
              'fav:$username',
              page: apiStart ~/ perPage + 1,
              limit: perPage,
              cancelToken: cancelToken,
            );
          } on Object {
            if (posts.isEmpty) rethrow;
            break;
          }
          if (account.isEmpty) break;
          for (final Post post in account.skip(apiStart % perPage)) {
            if (posts.length >= perPage) break;
            if (ids.contains(post.id) ||
                postIsProhibited(
                  host: identity.host,
                  post: post,
                  headers: identity.headers,
                )) {
              continue;
            }
            if (seen.add(post.id)) {
              posts.add(post.copyWith(isFavorited: true));
            }
          }
          apiStart += perPage - (apiStart % perPage);
          if (account.length < perPage) break;
        }
      }
      Logger('Kurosearch').info(
        'Kurosearch leg=favorites page=$pageNumber '
        'local=${ids.length} posts=${posts.length}',
      );
      return posts;
    }
    _throwIfFursuitDb('Server-side favorites');
    if (_isTailspace) {
      final String? username = identity.username;
      if (!hasCustomHostSession(identity.headers)) {
        throw const TailspaceException(
          'Tailspace favorites need the website session: '
          'open your Tailspace account, choose Sign in, and '
          'save the session manually with the checkmark.',
        );
      }
      if (username == null || username.isEmpty) {
        throw const TailspaceException(
          'Tailspace favorites need your username on the '
          'signed-in Tailspace account.',
        );
      }
      return _searchTailspace(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$username'},
        cancelToken: cancelToken,
      );
    }
    _throwIfFurPic('Server-side favorites');
    if (_isEhentai) {
      // §286: Favorites listing of the signed-in account.
      if (!hasCustomHostSession(identity.headers)) {
        throw EhentaiException(
          'Favorites on ${ehentaiDisplayName(identity.host)} '
          'need your website session: open the account, sign '
          'in on the website and save manually with the '
          'checkmark.',
        );
      }
      return _searchEhentai(
        page: page,
        limit: limit,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isItch) {
      return _searchItch(
        page: page,
        limit: limit,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    _throwIfCustomHostGallery('Server-side favorites');
    if (_isWildDream) {
      final String? username = identity.username;
      if (username == null || username.isEmpty) {
        throw const WildDreamException(
          'WildDream favorites need sign-in: add your '
          'username and connect the website session in Edit '
          'account. Guest browsing keeps working without it.',
        );
      }
      return _searchWildDream(
        page: page,
        limit: limit,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isBooth) {
      // Favorites = wish list (HAR booth-my-likes), read
      // with the shared Pixiv session.
      return _searchBooth(
        page: page,
        limit: limit,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isPixiv) {
      // Gallery Favourites capture: R-18 source with NSFW off stays silent here too.
      if (isPixivR18Host(identity.host) && nsfwHiddenSwitch.value) {
        return const [];
      }
      final int? selfId = _pixivSelfId();
      if (selfId == null || !hasPixivSession(identity.headers)) {
        throw const PixivException(
          'Pixiv bookmarks need sign-in. $pixivSessionHelp',
        );
      }
      return _searchPixiv(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$selfId'},
        cancelToken: cancelToken,
      ).then(_filterTwitter);
    }
    if (_isBluesky) {
      // Favorites are the signed-in actor's likes.
      final String? username = identity.username;
      if (username == null) {
        throw const BlueskySessionExpiredException(
          'Bluesky favorites need sign-in. Sign in with an app '
          'password to see your likes; guest browsing still works.',
        );
      }
      return _searchBluesky(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$username'},
        cancelToken: cancelToken,
      ).then(_filterTwitter);
    }
    if (_isNhentai) {
      // §1210 (Okami 2026-12-30 13:23 CST PC build
      // §1162–§1189: «nhentai no deja dar like ni carga
      // favoritos», Favorites 403 refused sign-in):
      // no nhentai branch here meant Favorites fell
      // through to generic e621 `/favorites.json` on
      // nhentai.net (Weasyl §1195 twin). Account
      // favourites are the HAR fav:me route (§1014).
      return _searchNhentai(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isTmoHentai) {
      // §1212 enmienda (Okami 2026-12-30 13:33 CST
      // PC Favorites signed in Failed/Try again:
      // «Y con sesion no carga favoritos»): no
      // TMOHentai branch meant generic e621
      // `/favorites.json`. Account favourites are
      // `/favoritos`, seeded hidden leg behind Dio.
      if (!hasCustomHostSession(identity.headers)) {
        throw const TmoHentaiException(
          'Los favoritos de TMOHentai necesitan '
          'iniciar sesión web en Editar cuenta y '
          'confirmar con la palomita. Sin sesión '
          'usa Bookmarks.',
        );
      }
      return _searchTmoHentai(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isComix) {
      // §1213 (Okami 2026-12-30 13:36 CST PC Manga
      // Favorites Failed, Home no hearts: «En comix
      // tampoco sirve el like y favoritos»): no Comix
      // branch meant generic e621 `/favorites.json`
      // (Weasyl §1195 twin) and the heart was excluded
      // as read-only. Favorites are the account
      // library, read in the seeded hidden page.
      if (!hasCustomHostSession(identity.headers)) {
        throw const ComixException(
          'Los favoritos de Comix necesitan iniciar '
          'sesión web en Editar cuenta y confirmar '
          'con la palomita. Sin sesión usa Bookmarks.',
        );
      }
      return _searchComix(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isBatCave) {
      // §1214 enmienda (Okami 2026-12-30 13:39 CST
      // PC Manga signed in, no hearts: «Con sesion
      // si carga pero no tiene likes y no sirven
      // los favoritos»): no BatCave branch meant
      // generic e621 `/favorites.json` (Weasyl
      // §1195 twin). Favorites follow the site's
      // own favourites nav link in the seeded
      // hidden page.
      if (!hasCustomHostSession(identity.headers)) {
        throw const BatCaveException(
          'Los favoritos de BatCave necesitan '
          'iniciar sesión web en Editar cuenta y '
          'confirmar con la palomita. Sin sesión '
          'usa Bookmarks.',
        );
      }
      return _searchBatCave(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isMyGallery) {
      // §1215 (Okami 2026-12-30 13:40 CST PC Manga:
      // «myhentaigallery no funciona el like»): no
      // MyGallery branch here meant Favorites fell
      // through to the generic route (Weasyl §1195
      // twin) and `fav:me` searched Home. Favorites
      // follow the site's own favourites nav link
      // in the seeded hidden page.
      if (!hasCustomHostSession(identity.headers)) {
        throw MyGalleryException(
          'Los favoritos de '
          '${myGalleryConfig(identity.host).name} '
          'necesitan iniciar sesión web en Editar '
          'cuenta y confirmar con la palomita. Sin '
          'sesión usa Bookmarks.',
        );
      }
      return _searchMyGallery(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isPicarto) {
      // §1249 (Okami 2026-12-30 16:52 CST PC Gallery
      // Favorites Failed: «Los favoritos de la
      // gallery de picarto no aparecen»): no Picarto
      // branch meant generic e621 `/favorites.json`
      // on picarto.tv (Weasyl §1195 twin). The §1204
      // HARs prove the like toggle, never a list
      // route: fav:me follows the liked/favourites
      // link the site's own nav serves in the seeded
      // hidden page. Session untouched.
      if (!hasPicartoSession(identity.headers)) {
        throw UnsupportedError(
          'Los favoritos de Picarto necesitan iniciar '
          'sesión web en Editar cuenta y confirmar '
          'con la palomita. Sin sesión usa Bookmarks.',
        );
      }
      return _searchPicarto(
        page: page,
        query: {'tags': 'fav:me'},
        cancelToken: cancelToken,
      );
    }
    if (_isItaku) {
      // §1257 (Okami 2026-12-30 19:27 CST PC Gallery
      // Favorites Failed: «Ademas, sigue sin mostrar
      // favoritos»): no Itaku branch here meant
      // Favorites fell through to generic e621
      // `/favorites.json` on itaku.ee (Weasyl §1195
      // twin), although §1191 wired the starred leg
      // behind fav:<username> search. Favorites are
      // the signed-in account's starred images.
      final String? username = identity.username;
      if (username == null || username.isEmpty) {
        throw UnsupportedError(
          'Los favoritos de Itaku necesitan iniciar '
          'sesión web en Editar cuenta y confirmar '
          'con la palomita. Sin sesión usa Bookmarks.',
        );
      }
      return _searchItaku(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$username'},
        cancelToken: cancelToken,
      );
    }
    if (_isWeasyl) {
      // §1195: no Weasyl branch here meant Favorites fell
      // through to the generic e621 `/favorites.json` on
      // weasyl.com (Okami PC 2026-12-30: «No cargan los
      // favoritos de weasyl»). Favorites are the account's
      // `/favorites/<user>` page (§330), read Dio-first
      // with the hidden seeded leg behind it.
      final String? username = identity.username;
      if (username == null || username.isEmpty) {
        throw const WeasylException(
          'Weasyl favorites need sign-in: connect the '
          'website session in Edit account, or open '
          'fav:<username> for any user.',
        );
      }
      // §1228: the stored username can be the display name
      // with a space («Okami Arata»); the fav token
      // tokenised to another user's empty page (No posts).
      // Resolve the real login first — whoami with the API
      // key, else the signed-in navigation's own link.
      final String? login = await _weasylOwnLogin(cancelToken: cancelToken);
      if (login == null) {
        throw const WeasylException(
          'Weasyl favorites need your login username (no '
          'spaces): set it in Edit account, or reconnect the '
          'website session so it can be read from your '
          'account page.',
        );
      }
      return _searchWeasyl(
        page: page,
        limit: limit,
        query: {'tags': 'fav:$login'},
        cancelToken: cancelToken,
      );
    }
    if (_isPhilomena) {
      // Philomena's server-side favorites are the `my:faves` search,
      // which only works with an API key (anonymous it is a 400).
      _throwIfPhilomenaAnonymous('Server-side favorites');
      return _searchPhilomena(
        page: page,
        limit: limit,
        query: {'tags': 'my:faves'},
        cancelToken: cancelToken,
      ).then(_filter);
    }
    if (_isFurAffinity) {
      // The user's favorites page (`/favorites/:user/`), paged by
      // the server-side fav-id token in the "Next" form's action —
      // not by page number (see [_faPagedList]). Guest identities
      // have no favorites page at all.
      _throwIfFurAffinityGuest('Server-side favorites');
      _throwIfFurAffinityNoSession('Server-side favorites');
      // The stored identity username can be wrong for this
      // source (phone 2026-12-10: pools asked FA for another
      // source's username and got "User ... was not found").
      // The session itself names the real account in every
      // page's navigation, so resolve from the session and
      // only fall back to the stored username when the page
      // does not name a user.
      final String username =
          await _furAffinitySessionUsername(cancelToken: cancelToken) ??
          identity.username ??
          '';
      final List<Post> posts = await _faPagedList(
        key: 'favorites:$username',
        firstUrl: '/favorites/$username/',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
      return _filterFurAffinity(posts);
    }
    final Response response = await dio.get(
      '/favorites.json',
      queryParameters: {
        'page': page,
        'limit': limit,
        'v2': true,
        'mode': 'extended',
        // may not contain tags, or we get redirected to a html page
        ...?(query?..remove('tags')),
      },
      cancelToken: cancelToken,
    );
    return (response.data as List<dynamic>)
        .map<Post>(E621Post.fromJson)
        .where((post) => !post.isDeleted && post.file != null)
        .toList();
  }

  /// §278: optional likes for a user JSON gallery that
  /// declared a like endpoint in Dev Tools. Contract:
  /// POST likeUrlTemplate / DELETE (or POST
  /// unlikeUrlTemplate), `{id}` = stable JSON item id,
  /// JSON body `{"id": ..., "liked": bool}`, website
  /// session cookie only to that host, optional CSRF
  /// token from csrfUrl (`{"csrfToken": ...}`) sent as
  /// X-CSRF-Token. Idempotent server-side; a JSON reply
  /// carrying `liked` must agree or the write fails
  /// honestly. No endpoint declared = read-only, as
  /// before (a personal page without accounts).
  Future<void> _jsonGallerySetLike(int postId, {required bool like}) async {
    final CustomHostSource source = _customHostSource!;
    await JsonGallerySpecs.instance.load();
    final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(
      source.host,
    );
    if (spec == null || !spec.hasLikes) {
      throw CustomHostException(
        '${source.name} is read-only in the app: its JSON '
        'gallery spec declares no like endpoint.',
      );
    }
    // §354: any configured auth mode can like (web
    // cookie / API key / PAT / OAuth), not only web.
    final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, identity.headers);
    if (identity.username == null || !auth.signedIn) {
      throw CustomHostException(
        'Likes on ${source.name} need your ${auth.missing}: '
        'open Edit account, connect it, then like again. '
        'Guest browsing keeps working without it.',
      );
    }
    String? itemId = jsonGalleryItemIdForPost(postId);
    if (itemId == null) {
      await fetchJsonGalleryPosts(
        dio,
        source,
        identityHeaders: identity.headers,
      );
      itemId = jsonGalleryItemIdForPost(postId);
    }
    if (itemId == null) {
      throw CustomHostException(
        'That ${source.name} post is not in its JSON gallery.',
      );
    }
    final Map<String, String> headers = {
      HttpHeaders.cookieHeader: '',
      HttpHeaders.authorizationHeader: '',
      ...auth.headers,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (spec.csrfUrl.isNotEmpty) {
      final Response csrf = await dio.get(
        auth.applyToUrl(spec.csrfUrl),
        options: Options(
          responseType: ResponseType.plain,
          headers: headers,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      Object? decoded;
      try {
        decoded = jsonDecode('${csrf.data ?? ''}');
      } on Object {
        decoded = null;
      }
      final String token = decoded is Map
          ? '${decoded['csrfToken'] ?? decoded['csrf_token'] ?? ''}'.trim()
          : '';
      if ((csrf.statusCode ?? 200) >= 400 || token.isEmpty) {
        throw CustomHostException(
          '${source.name} did not give a CSRF token for '
          'likes; reconnect the website session and retry.',
        );
      }
      headers['X-CSRF-Token'] = token;
    }
    final String template = like
        ? spec.likeUrlTemplate
        : (spec.unlikeUrlTemplate.isNotEmpty
              ? spec.unlikeUrlTemplate
              : spec.likeUrlTemplate);
    final String url = auth.applyToUrl(
      template.replaceAll('{id}', Uri.encodeComponent(itemId)),
    );
    final Options options = Options(
      responseType: ResponseType.plain,
      headers: headers,
      validateStatus: (s) => s != null && s < 500,
    );
    final Map<String, Object?> body = {'id': itemId, 'liked': like};
    final Response response = like || spec.unlikeUrlTemplate.isNotEmpty
        ? await dio.post(url, data: jsonEncode(body), options: options)
        : await dio.delete(url, data: jsonEncode(body), options: options);
    final int status = response.statusCode ?? 200;
    if (status == 401 || status == 403) {
      throw CustomHostException(
        '${source.name} refused the like (session expired '
        'or CSRF): reconnect your sign-in in Edit '
        'account and try again.',
      );
    }
    if (status >= 400) {
      throw CustomHostException(
        '${source.name} answered $status for the like; '
        'nothing was changed.',
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode('${response.data ?? ''}');
    } on Object {
      decoded = null;
    }
    if (decoded is Map &&
        decoded['liked'] is bool &&
        decoded['liked'] != like) {
      throw CustomHostException(
        '${source.name} answered but did not confirm the '
        'like state; check it on the website.',
      );
    }
  }

  /// §333 Itaku like toggle (HAR 2026-12-14): GET
  /// `/api/galleries/images/<id>/like/` toggles and answers
  /// `{liked_by_you}`. Only toggled when detail state differs.
  Future<void> _itakuSetLike(int postId, {required bool like}) async {
    if (postId <= 0) {
      throw UnsupportedError(
        'Itaku text-post like is not mapped yet; open it on Itaku.',
      );
    }
    if (!hasItakuSession(identity.headers)) {
      throw UnsupportedError(
        'Itaku like needs the website session: sign in on '
        'Itaku in Edit account.',
      );
    }
    final Logger logger = Logger('ItakuLike');
    // §1324 (Okami 2026-12-31 18:55 CST, PC build
    // §1310–§1321, snackbar refused/sign-in): the saved
    // Bearer can be stale/wrong — the feed survives via
    // the §1301 guest retry (nsfw=0, §1320 log) but the
    // like detail/toggle 401'd with it and the hidden
    // leg was abandoned at 25 s. A 401/403 never
    // toggled, so retry once cookie-only per leg;
    // saved session is never deleted.
    Future<T> cookieOnlyRetry<T>(
      Future<T> Function(Map<String, String> extra) run,
    ) async {
      try {
        return await run(const {});
      } on ItakuException catch (e) {
        if (e.status != 401 && e.status != 403) rethrow;
        logger.info(
          'ItakuLike leg=dio outcome=cookie-only-retry '
          'status=${e.status} like=$like',
        );
        return run(const {itakuCookieOnlyHeader: '1'});
      }
    }

    try {
      final Post current = await cookieOnlyRetry(
        (extra) => itakuSubmission(dio, postId, headers: extra),
      );
      if (current.isFavorited == like) {
        logger.info('ItakuLike leg outcome=already like=$like');
        return;
      }
      final Object? data = await cookieOnlyRetry(
        (extra) => itakuApi(
          dio,
          '/api/galleries/images/$postId/like/',
          headers: {
            ...itakuLikeHeaders(identity.headers, postId: postId),
            ...extra,
          },
        ),
      );
      if (data is! Map || data['liked_by_you'] != like) {
        logger.info('ItakuLike leg outcome=unconfirmed like=$like');
        throw const ItakuException(
          'Itaku did not confirm the like change with your '
          'saved website session (it was not deleted); '
          'refresh it in Edit account and try again.',
        );
      }
      logger.info('ItakuLike leg outcome=ok like=$like');
    } on Object catch (e) {
      if (e is! ItakuException && e is! DioException) rethrow;
      logger.info(
        'ItakuLike leg=dio outcome=failed '
        'status=${e is ItakuException ? e.status : (e as DioException).response?.statusCode} '
        'like=$like',
      );
      // §1143: saved-cookie leg failed; retry once in
      // the live hidden website session before giving
      // up. Saved session is never deleted.
      final bool ok = await _itakuLikeHidden(postId, like: like);
      if (!ok) rethrow;
    }
  }

  Future<bool> _itakuLikeHidden(int postId, {required bool like}) async {
    final Logger logger = Logger('ItakuLike');
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    if (runner == null) {
      logger.info('ItakuLike leg=hidden outcome=no-runner like=$like');
      return false;
    }
    // §1191: seed Web Storage too — cookie-only seeding
    // (§1161) still ran guest when the SPA token lives
    // in storage, so the like kept refusing on PC.
    final Map<String, String> seed = hiddenSeedCookies(identity.headers);
    final Map<String, String> storage = customHostWebStorageRawEntries(
      identity.headers,
    );
    try {
      final String envelope = await runner(
        // §1191 log amendment: stand on the origin
        // root like Favorites, not the heavy image
        // SPA page whose navigation killed the
        // hidden script context (40 s timeouts).
        pageUrl: itakuBaseUrl,
        script: itakuLikeHiddenScript(postId: postId, like: like),
        waitForLoad: true,
        seedCookies: seed,
        seedWebStorage: storage,
        // §1324: 25 s < desktop readiness + two fetches.
      ).timeout(itakuLikeHiddenTimeout);
      final String outcome = itakuLikeHiddenOutcome(envelope);
      logger.info(
        'ItakuLike leg=hidden outcome=$outcome '
        'status=${itakuLikeHiddenStatus(envelope)} like=$like '
        'seeded=${seed.length} storage=${storage.length}',
      );
      return outcome == 'ok' || outcome == 'already';
    } on Object catch (e) {
      logger.info(
        'ItakuLike leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(e)} like=$like '
        'seeded=${seed.length} storage=${storage.length}',
      );
      return false;
    }
  }

  Future<void> addFavorite(int postId) {
    if (_customHostSource?.id == CustomHostSourceId.userJson) {
      return _jsonGallerySetLike(postId, like: true);
    }
    if (_isEhentai) return _ehentaiSetFavorite(postId, favorite: true);
    if (_isFList) return _fListSetBookmark(postId, bookmark: true);
    if (_isSoFurry) return _soFurrySetLike(postId, like: true);
    if (_isTailspace) return _tailspaceSetFavorite(postId, favorite: true);
    if (_isPixiv) return _pixivSetBookmark(postId, bookmark: true);
    if (_isBluesky) return _blueskySetLike(postId, like: true);
    if (_isDeviantArt) return _deviantArtSetFavourited(postId, true);
    if (_isBooth) return _boothSetWish(postId);
    if (_isItch) return _itchSetFavorite(postId, favorite: true);
    if (_isWildDream) return _wildDreamSetFavorite(postId, favorite: true);
    if (_isItaku) return _itakuSetLike(postId, like: true);
    if (_isInkbunny) return _inkbunnySetFavorite(postId, favorite: true);
    if (_isWeasyl) {
      return weasylSetFavorite(
        dio,
        postId,
        favorite: true,
        apiKey: _weasylApiKey,
      );
    }
    if (_isKomga) {
      throw UnsupportedError(
        'Komga has no like/favorite to set. Marking read '
        'progress is the real Komga write.',
      );
    }
    if (_isMangaDex) {
      return _mangaDexSetFollow(postId, follow: true);
    }
    _throwIfTwitter('Adding server-side favorites');
    _throwIfHanime('Adding server-side favorites');
    if (_isPicarto) return _picartoSetLike(postId, like: true);
    // §938: the Newgrounds heart is a 5-star vote on
    // the account (Okami 2026-12-23 20:14 CST), never
    // a local like and not the separate site fave.
    if (_isNewgrounds) {
      final Post? post = _newgroundsPosts[postId];
      if (post == null) {
        throw UnsupportedError(
          'That Newgrounds post is not loaded yet. Open '
          'it from a Gallery search first.',
        );
      }
      return newgroundsVote(post, 5);
    }
    _throwIfYerf('Adding server-side favorites');
    _throwIfYerfVcl('Adding server-side favorites');
    _throwIfIwiftp('Adding server-side favorites');
    if (_isPawchive) return _pawchiveSetFavorite(postId, favorite: true);
    // §965: PawPalz heart = account like (HAR like/unlike).
    if (_isPawpalz) return _pawpalzSetLike(postId, like: true);
    // §978: Tumblr heart = account like (HAR like/unlike).
    if (_isTumblr) return _tumblrSetLike(postId, like: true);
    _throwIfToonkotsu('Adding server-side favorites');
    _throwIfVerComicsPorno('Adding server-side favorites');
    _throwIfVerMangaPorno('Adding server-side favorites');
    _throwIfNyiff('Adding server-side favorites');
    _throwIfLionWebsite('Adding server-side favorites');
    _throwIfYiffParty('Adding server-side favorites');
    if (_isNhentai) return _nhentaiSetFavorite(postId, favorite: true);
    if (_isTmoHentai) return _tmoHentaiSetFavorite(postId, favorite: true);
    _throwIfHentaiDb('Adding server-side favorites');
    if (_isMyGallery) return _myGallerySetFavorite(postId, favorite: true);
    if (_isBatCave) return _batCaveSetFavorite(postId, favorite: true);
    _throwIfHanimu('Adding server-side favorites');
    if (_isComix) return _comixSetFavorite(postId, favorite: true);
    _throwIfReddit('Adding server-side favorites');
    _throwIfAnthroArt('Adding server-side favorites');
    if (_isRule34) {
      // §687 heart = local Kurosearch favourite.
      return KurosearchFavourites.instance.setFavourite(
        identity.username,
        postId,
        favourite: true,
      );
    }
    _throwIfFursuitDb('Adding server-side favorites');
    _throwIfTailspace('Adding server-side favorites');
    _throwIfFurPic('Adding server-side favorites');
    _throwIfCustomHostGallery('Adding server-side favorites');
    _throwIfBooth('Adding server-side favorites');
    _throwIfItch('Adding server-side favorites');
    _throwIfSoFurry('Adding server-side favorites');
    if (_isPhilomena) {
      // `POST /images/:id/fave` on the website — the JSON API has no
      // fave route (verified live: POST /api/v1/json/images/:id/fave
      // is a 404). Idempotent server-side (any existing fave is
      // removed before inserting).
      _throwIfPhilomenaAnonymous('Adding server-side favorites');
      _throwIfPhilomenaNoWebSession('Adding server-side favorites');
      return _philomenaWrite(id: postId, action: 'fave', method: 'POST');
    }
    if (_isFurAffinity) {
      // `GET /fav/:id/?key=...`, the site's own button — see
      // [_faToggleFavorite].
      return _faToggleFavorite(id: postId, favorite: true);
    }
    // §650: idempotent — favouriting an already-liked
    // post is success, never "Failed" (Danbooru answers
    // 422 "already favorited" on the retry).
    return dio
        .post('/favorites.json', queryParameters: {'post_id': postId})
        .then((_) {})
        .onError<DioException>((error, _) {
          final int? status = error.response?.statusCode;
          final String body = '${error.response?.data}'.toLowerCase();
          if (status == 409 || (status == 422 && body.contains('already'))) {
            return;
          }
          throw error;
        });
  }

  Future<void> removeFavorite(int postId) {
    if (_customHostSource?.id == CustomHostSourceId.userJson) {
      return _jsonGallerySetLike(postId, like: false);
    }
    if (_isEhentai) return _ehentaiSetFavorite(postId, favorite: false);
    if (_isFList) return _fListSetBookmark(postId, bookmark: false);
    if (_isSoFurry) return _soFurrySetLike(postId, like: false);
    if (_isTailspace) return _tailspaceSetFavorite(postId, favorite: false);
    if (_isPixiv) return _pixivSetBookmark(postId, bookmark: false);
    if (_isBluesky) return _blueskySetLike(postId, like: false);
    if (_isDeviantArt) return _deviantArtSetFavourited(postId, false);
    if (_isItch) return _itchSetFavorite(postId, favorite: false);
    if (_isWildDream) return _wildDreamSetFavorite(postId, favorite: false);
    if (_isItaku) return _itakuSetLike(postId, like: false);
    if (_isInkbunny) return _inkbunnySetFavorite(postId, favorite: false);
    if (_isWeasyl) {
      return weasylSetFavorite(
        dio,
        postId,
        favorite: false,
        apiKey: _weasylApiKey,
      );
    }
    if (_isKomga) {
      throw UnsupportedError('Komga has no like/favorite to remove.');
    }
    if (_isMangaDex) {
      return _mangaDexSetFollow(postId, follow: false);
    }
    _throwIfTwitter('Removing server-side favorites');
    _throwIfHanime('Removing server-side favorites');
    if (_isPicarto) return _picartoSetLike(postId, like: false);
    if (_isNewgrounds) {
      // §1203 HAR: unlike is DELETE on the favourite
      // route; the star vote itself is only changed
      // with the stars, never un-voted.
      final Post? post = _newgroundsPosts[postId];
      if (post == null) {
        throw UnsupportedError(
          'That Newgrounds post is not loaded yet. Open '
          'it from a Gallery search first.',
        );
      }
      return newgroundsSetFavorite(post, favorite: false);
    }
    _throwIfYerf('Removing server-side favorites');
    _throwIfYerfVcl('Removing server-side favorites');
    _throwIfIwiftp('Removing server-side favorites');
    if (_isPawchive) return _pawchiveSetFavorite(postId, favorite: false);
    if (_isPawpalz) return _pawpalzSetLike(postId, like: false);
    if (_isTumblr) return _tumblrSetLike(postId, like: false);
    _throwIfToonkotsu('Removing server-side favorites');
    _throwIfVerComicsPorno('Removing server-side favorites');
    _throwIfVerMangaPorno('Removing server-side favorites');
    _throwIfNyiff('Removing server-side favorites');
    _throwIfLionWebsite('Removing server-side favorites');
    _throwIfYiffParty('Removing server-side favorites');
    if (_isNhentai) return _nhentaiSetFavorite(postId, favorite: false);
    if (_isTmoHentai) return _tmoHentaiSetFavorite(postId, favorite: false);
    _throwIfHentaiDb('Removing server-side favorites');
    if (_isMyGallery) {
      return _myGallerySetFavorite(postId, favorite: false);
    }
    if (_isBatCave) return _batCaveSetFavorite(postId, favorite: false);
    _throwIfHanimu('Removing server-side favorites');
    if (_isComix) return _comixSetFavorite(postId, favorite: false);
    _throwIfReddit('Removing server-side favorites');
    _throwIfAnthroArt('Removing server-side favorites');
    _throwIfItch('Removing server-side favorites');
    if (_isRule34) {
      return KurosearchFavourites.instance.setFavourite(
        identity.username,
        postId,
        favourite: false,
      );
    }
    _throwIfFursuitDb('Removing server-side favorites');
    _throwIfTailspace('Removing server-side favorites');
    _throwIfFurPic('Removing server-side favorites');
    _throwIfCustomHostGallery('Removing server-side favorites');
    if (_isBooth) {
      // Only the wish-list add is captured (HAR open-post);
      // removal is not guessed. Manage it on BOOTH.
      throw const BoothException(
        'Removing from the BOOTH wish list is not mapped '
        'yet; remove it on BOOTH (Browse opens the item).',
      );
    }
    _throwIfSoFurry('Removing server-side favorites');
    if (_isPhilomena) {
      _throwIfPhilomenaAnonymous('Removing server-side favorites');
      _throwIfPhilomenaNoWebSession('Removing server-side favorites');
      return _philomenaWrite(id: postId, action: 'fave', method: 'DELETE');
    }
    if (_isFurAffinity) {
      return _faToggleFavorite(id: postId, favorite: false);
    }
    // §650: idempotent removal, same rule as adding.
    return dio
        .delete('/favorites/$postId.json')
        .then((_) {})
        .onError<DioException>((error, _) {
          final int? status = error.response?.statusCode;
          final String body = '${error.response?.data}'.toLowerCase();
          if (status == 404 ||
              status == 409 ||
              (status == 422 &&
                  (body.contains('not favorited') ||
                      body.contains('already')))) {
            return;
          }
          throw error;
        });
  }

  // ----------------------------------------------------------------
  // Twitter / X
  // ----------------------------------------------------------------

  /// Twitter search: `GET {instance}/search?f=tweets&q=...`, the
  /// Nitter instance's HTML parsed back into posts (see
  /// `twitter.dart`). Pages are keyed by the translated query and
  /// walked forward with the instance's `cursor` (the "Load more"
  /// link), like [_faNextPages].
  Future<List<Post>> _searchTwitter({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
    bool includeText = false,
  }) async {
    final String tags = query?['tags'] ?? '';
    final TwitterSearchQuery translated = twitterSearchQuery(tags);
    // An empty query matches nothing on Twitter (there is no
    // "everything" search), and the Search page opens empty — so
    // it returns no posts instead of erroring. The Trends home is
    // the discovery surface for this source.
    if (translated.q.trim().isEmpty) return [];
    final int pageNumber = page ?? 1;
    final String key = '${translated.f}|${translated.q}';
    final Map<int, ({String? cursor, String? instance})> pages =
        _twitterSearchCursors.putIfAbsent(
          key,
          () => {1: (cursor: null, instance: null)},
        );
    int start = 1;
    for (final int p in pages.keys) {
      if (p <= pageNumber && p > start) start = p;
    }
    final Set<int> seen = _twitterSearchSeenIds.putIfAbsent(key, () => {});
    if (start == 1) seen.clear();
    List<Post> result = const [];
    for (int p = start; p <= pageNumber; p++) {
      if (!pages.containsKey(p)) return [];
      final ({String? cursor, String? instance}) pageState = pages[p]!;
      final ({List<Post> posts, String? nextCursor, String instance}) parsed =
          await _fetchTwitterSearchPage(
            q: translated.q,
            f: translated.f,
            cursor: pageState.cursor,
            preferredInstance: pageState.instance,
            cancelToken: cancelToken,
          );
      if (parsed.nextCursor != null) {
        pages[p + 1] = (cursor: parsed.nextCursor, instance: parsed.instance);
      }
      final List<Post> deduped = parsed.posts
          // Gallery is media-only: text-only tweets belong to
          // the Timeline, never the grid. The cursor above
          // already advanced, so pagination cannot break.
          .where((post) => includeText || post.file != null)
          .where((post) => seen.add(post.id))
          .toList();
      if (p == pageNumber) result = deduped;
    }
    return result;
  }

  /// Fetches one Nitter search page with failover across the
  /// configured instance and Okami's verified suggestions, then
  /// parses it. The responding instance is returned with the page
  /// so its cursor is first presented back to that instance.
  Future<({List<Post> posts, String? nextCursor, String instance})>
  _fetchTwitterSearchPage({
    required String q,
    required String f,
    String? cursor,
    String? preferredInstance,
    CancelToken? cancelToken,
  }) async {
    try {
      final ({({List<Post> posts, String? nextCursor}) value, String instance})
      fetched = await fetchTwitterNitter(
        dio: dio,
        configuredInstance: preferredInstance ?? _twitterNitterInstance,
        path: '/search',
        queryParameters: {'f': f, 'q': q, if (cursor != null) 'cursor': cursor},
        cancelToken: cancelToken,
        instances: twitterNitterInstances,
        delay: twitterRetryDelay ?? Future.delayed,
        parse: twitterSearchPageFromHtml,
      );
      return (
        posts: fetched.value.posts,
        nextCursor: fetched.value.nextCursor,
        instance: fetched.instance,
      );
    } on TwitterNitterFailoverException {
      // Typed, so the list can offer the WebView challenge
      // resolver for the challenged instance.
      rethrow;
    } on DioException catch (e) {
      throw UnsupportedError(
        _twitterSearchError(e, preferredInstance ?? _twitterNitterInstance),
      );
    }
  }

  /// A readable error for a Nitter search that did not answer:
  /// the instance is down, rate-limited, or challenging, and the
  /// user can switch instances in the source's settings.
  String _twitterSearchError(DioException e, String instance) {
    final int? status = e.response?.statusCode;
    if (status == 403 || status == 429) {
      return 'The Nitter instance refused the search (HTTP $status, '
          'bot check). $twitterNitterInstanceHelp';
    }
    if (status != null) {
      return 'The Nitter instance answered with HTTP $status. '
          '$twitterNitterInstanceHelp';
    }
    return 'Could not reach the Nitter instance $instance: '
        '${e.message ?? e.type.name}. $twitterNitterInstanceHelp';
  }

  /// A readable error for an FxTwitter read that did not answer.
  String _twitterFxError(DioException e, String what) {
    final int? status = e.response?.statusCode;
    if (status == 404) {
      return 'That $what is unavailable on Twitter (deleted or '
          'protected).';
    }
    if (status == 503) {
      return 'FxTwitter cannot read Twitter right now (HTTP 503). '
          'Try again later.';
    }
    if (status != null) {
      return 'FxTwitter answered with HTTP $status while loading '
          'that $what. Try again later.';
    }
    return 'Could not reach FxTwitter: ${e.message ?? e.type.name}. '
        'Check your connection and try again.';
  }

  /// Twitter trends, via FxTwitter v2 (`/2/trends`). The home page
  /// of a Twitter identity shows these; tapping one runs a Nitter
  /// search for it.
  Future<List<TwitterTrend>> trends({CancelToken? cancelToken}) async {
    if (!_isTwitter) {
      throw UnsupportedError('Trends are only available on Twitter / X.');
    }
    try {
      for (int attempt = 0; attempt < 2; attempt++) {
        final Response response = await fxTwitterGet(
          dio,
          '$fxTwitterApiBase/2/trends',
          cancelToken: cancelToken,
          delay: twitterRetryDelay ?? Future.delayed,
        );
        final List<TwitterTrend> trends = twitterTrendsFromJson(
          response.data as Map<String, dynamic>,
        );
        if (trends.isNotEmpty || attempt == 1) return trends;
        await (twitterRetryDelay ?? Future.delayed)(twitterFxRetryDelay);
      }
      return const [];
    } on DioException catch (e) {
      throw UnsupportedError(_twitterFxError(e, 'trends list'));
    }
  }

  /// A tweet's thread, via FxTwitter v2 (`/2/thread/{id}`) — the
  /// list includes the tweet itself.
  Future<List<Post>> twitterThread({
    required int id,
    CancelToken? cancelToken,
  }) async {
    if (!_isTwitter) {
      throw UnsupportedError('Threads are only available on Twitter / X.');
    }
    try {
      final Response response = await fxTwitterGet(
        dio,
        '$fxTwitterApiBase/2/thread/$id',
        cancelToken: cancelToken,
        delay: twitterRetryDelay ?? Future.delayed,
      );
      return twitterThreadFromJson(response.data as Map<String, dynamic>);
    } on DioException catch (e) {
      throw UnsupportedError(_twitterFxError(e, 'thread'));
    }
  }

  /// A tweet's thread as comment entries, for the detail
  /// page's COMMENTS button (the Bluesky pattern).
  Future<List<ThreadCommentEntry>> twitterThreadComments({
    required int id,
    CancelToken? cancelToken,
  }) async {
    if (!_isTwitter) {
      throw UnsupportedError('Threads are only available on Twitter / X.');
    }
    try {
      final Response response = await fxTwitterGet(
        dio,
        '$fxTwitterApiBase/2/thread/$id',
        cancelToken: cancelToken,
        delay: twitterRetryDelay ?? Future.delayed,
      );
      return twitterThreadCommentsFromJson(
        response.data as Map<String, dynamic>,
        originalId: id,
      );
    } on DioException catch (e) {
      throw UnsupportedError(_twitterFxError(e, 'thread'));
    }
  }

  // ----------------------------------------------------------------
  // DeviantArt (guest RSS + oEmbed, signed-in OAuth API)
  // ----------------------------------------------------------------

  /// DeviantArt search.
  ///
  /// Signed in, the structured queries go through the official
  /// API (with `mature_content=true`): a lone `user:<name>` is
  /// that gallery, `fav:<name>` is their favourites
  /// (collections), `collection:<folderid>` (with optional
  /// `user:<name>`, default own) is one collection folder,
  /// `galleryfolder:<folderid>` one gallery folder. Home
  /// (empty query) is new/general (`browse/newest`); Hot
  /// (lone `order:rank`) has no equivalent and uses the
  /// watched-deviants feed. Text search stays on the RSS
  /// backend either way (the API has no general text
  /// search): `sort:time <terms> meta:all`, results not
  /// chronological despite the prefix.
  ///
  /// As guest everything is RSS: `user:<name>` gallery, text
  /// search, and an empty query is new/general. Hot as guest
  /// fails honestly — the followed feed needs the API.
  /// `fav:`/folder queries as guest fail honestly too.
  Future<List<Post>> _searchDeviantArt({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final int pageNumber = page ?? 1;
    final DeviantArtSession? session = deviantArtSession.session;

    // Structured API queries: fav:, collection:,
    // galleryfolder:, the Todo gallery and profile tabs.
    String? favUser;
    String? collectionFolder;
    String? galleryFolder;
    String? namedUser;
    bool galleryAll = false;
    bool profileEntries = false;
    bool profileShop = false;
    bool profileSubscriptions = false;
    String galleryOrder = 'relevance';
    for (final String token in tags.split(RegExp(r'\s+'))) {
      if (token.startsWith('fav:') && token.length > 4) {
        favUser = token.substring(4);
      } else if (token.startsWith('collection:') && token.length > 11) {
        collectionFolder = token.substring(11);
      } else if (token.startsWith('galleryfolder:') && token.length > 14) {
        galleryFolder = token.substring(14);
      } else if (token.startsWith('user:') && token.length > 5) {
        namedUser = token.substring(5);
      } else if (token == 'deviantart:gallery-all') {
        galleryAll = true;
      } else if (token == 'deviantart:profile-entries') {
        profileEntries = true;
      } else if (token == 'deviantart:profile-shop') {
        profileShop = true;
      } else if (token == 'deviantart:profile-subscriptions') {
        profileSubscriptions = true;
      } else if (token.startsWith('order:')) {
        galleryOrder = token.substring('order:'.length);
      }
    }
    if (favUser != null ||
        collectionFolder != null ||
        galleryFolder != null ||
        galleryAll ||
        profileEntries ||
        profileShop ||
        profileSubscriptions) {
      if (session == null) {
        throw const DeviantArtSessionExpiredException(
          'DeviantArt collections, favourites and profile '
          'tabs need sign-in. $deviantArtSignInHelp',
        );
      }
      final int apiLimit = _deviantArtApiLimit(limit);
      final int offset = (pageNumber - 1) * apiLimit;
      final String profileUser = namedUser ?? session.username;
      try {
        if (galleryAll) {
          // Todo sort (HAR 2026-12-10): Relevancia/default
          // is personalized on the website and popular in
          // the official API; Novedades is newest. Más
          // antiguos has no official mode, so it reverses
          // the matching tail window of the newest order.
          if (galleryOrder == 'oldest') {
            final int total = await _deviantArtGalleryTotal(
              profileUser,
              cancelToken: cancelToken,
            );
            final window = deviantArtOldestGalleryWindow(
              total: total,
              page: pageNumber,
              limit: apiLimit,
            );
            if (window == null) return const [];
            final pageResult = await _deviantArt.galleryAll(
              username: profileUser,
              offset: window.offset,
              limit: window.limit,
              mode: 'newest',
              cancelToken: cancelToken,
            );
            return _cacheDeviantArtApiPosts(
              pageResult.results.reversed.toList(),
            );
          }
          final pageResult = await _deviantArt.galleryAll(
            username: profileUser,
            offset: offset,
            limit: apiLimit,
            mode: galleryOrder == 'newest' ? 'newest' : 'popular',
            cancelToken: cancelToken,
          );
          return _cacheDeviantArtApiPosts(pageResult.results);
        }
        if (profileEntries || profileShop || profileSubscriptions) {
          // Profile tabs (HAR 2026-12-10) have no official
          // per-user endpoint of their own: filter a bounded
          // official-API scan locally, never the website's
          // profile-init session/CSRF route. Entries merge
          // the user's journals with journal/status marks
          // from their Todo gallery; Shop filters sale marks
          // from Todo; Subscriptions filters that deviant's
          // tiers from the followed-entries feed, so it can
          // honestly come back sparse when not followed.
          final int wanted = pageNumber * apiLimit;
          final List<Map<String, dynamic>> filtered = [];
          final Set<Object> seen = {};
          void keep(Map<String, dynamic> item) {
            final Object key =
                item['deviationid'] ?? item['url'] ?? filtered.length;
            if (seen.add(key)) filtered.add(item);
          }

          if (profileSubscriptions) {
            int scanOffset = 0;
            while (filtered.length < wanted && scanOffset < 1000) {
              final pageResult = await _deviantArt.postsDeviantsYouWatch(
                offset: scanOffset,
                limit: 50,
                cancelToken: cancelToken,
              );
              for (final Map<String, dynamic> item in pageResult.results) {
                if (deviantArtDeviationIsTier(item) &&
                    _deviantArtAuthorIs(item, profileUser)) {
                  keep(item);
                }
              }
              if (!pageResult.hasMore || pageResult.results.isEmpty) break;
              scanOffset =
                  pageResult.nextOffset ??
                  scanOffset + pageResult.results.length;
            }
          } else {
            int scanOffset = 0;
            while (filtered.length < wanted && scanOffset < 1000) {
              final pageResult = await _deviantArt.galleryAll(
                username: profileUser,
                offset: scanOffset,
                limit: 50,
                mode: 'newest',
                cancelToken: cancelToken,
              );
              for (final Map<String, dynamic> item in pageResult.results) {
                if (profileShop
                    ? deviantArtDeviationIsShop(item)
                    : deviantArtDeviationIsJournal(item) ||
                          deviantArtDeviationIsStatus(item)) {
                  keep(item);
                }
              }
              if (!pageResult.hasMore || pageResult.results.isEmpty) break;
              scanOffset =
                  pageResult.nextOffset ??
                  scanOffset + pageResult.results.length;
            }
            if (profileEntries) {
              int journalOffset = 0;
              while (journalOffset < 1000) {
                final pageResult = await _deviantArt.userJournals(
                  username: profileUser,
                  offset: journalOffset,
                  limit: 50,
                  cancelToken: cancelToken,
                );
                for (final Map<String, dynamic> item in pageResult.results) {
                  keep(item);
                }
                if (!pageResult.hasMore ||
                    pageResult.results.isEmpty ||
                    filtered.length >= wanted) {
                  break;
                }
                journalOffset =
                    pageResult.nextOffset ??
                    journalOffset + pageResult.results.length;
              }
              filtered.sort((a, b) {
                final int at = a['published_time'] is num
                    ? (a['published_time'] as num).toInt()
                    : 0;
                final int bt = b['published_time'] is num
                    ? (b['published_time'] as num).toInt()
                    : 0;
                return bt.compareTo(at);
              });
            }
          }
          return _cacheDeviantArtApiPosts(
            offset >= filtered.length
                ? const []
                : filtered.sublist(
                    offset,
                    offset + apiLimit > filtered.length
                        ? filtered.length
                        : offset + apiLimit,
                  ),
          );
        }
        final pageResult = favUser != null
            ? await _deviantArt.collectionsAll(
                username: favUser,
                offset: offset,
                limit: apiLimit,
                cancelToken: cancelToken,
              )
            : collectionFolder != null
            ? await _deviantArt.collectionFolder(
                folderId: collectionFolder,
                username: profileUser,
                offset: offset,
                limit: apiLimit,
                cancelToken: cancelToken,
              )
            : await _deviantArt.galleryFolder(
                folderId: galleryFolder!,
                username: profileUser,
                offset: offset,
                limit: apiLimit,
                cancelToken: cancelToken,
              );
        return _cacheDeviantArtApiPosts(pageResult.results);
      } on DeviantArtException catch (e) {
        throw UnsupportedError(e.message);
      }
    }

    // Hot (lone `order:rank`) has no DeviantArt equivalent:
    // it uses the followed-deviants feed (Okami 2026-12-10).
    // Home (empty query, below) is new/general instead.
    final List<String> tagTokens = tags
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (tagTokens.contains('order:rank') &&
        tagTokens.every(
          (token) =>
              token == 'order:rank' ||
              token.startsWith('type:') ||
              token == 'deviantart:group-deviations' ||
              token == 'deviantart:watch-all' ||
              token == 'deviantart:shop' ||
              token == 'deviantart:watch-grouped' ||
              token == 'deviantart:watch-journals' ||
              token == 'deviantart:watch-status' ||
              token == 'deviantart:watch-exclusives' ||
              token == 'deviantart:watch-originals' ||
              token == 'deviantart:watch-crafts' ||
              token == 'deviantart:watch-merch' ||
              token == 'deviantart:watch-premium',
        )) {
      if (session == null) {
        throw const DeviantArtSessionExpiredException(
          'DeviantArt Hot uses your followed-deviants feed '
          'and needs sign-in. $deviantArtSignInHelp',
        );
      }
      // Reading is the followed-entries feed (journals/status
      // updates, HAR 2026-12-10), not a text filter over the
      // deviations feed — that feed is image/film only.
      final bool reading = deviantArtHasReadingType(tags);
      // Group deviations (Watch category, HAR 2026-12-10)
      // have no official endpoint of their own: filter group
      // authors out of the followed feed, scanning a bounded
      // window so a sparse category still fills a page. The
      // website's session/CSRF message-centre route is never
      // used; if the official feed carries no group authors,
      // this honestly returns what it found (possibly empty).
      // Watch Shop defaults to subscription tiers (HAR
      // 2026-12-10, `messagetype=tiers`): like group
      // deviations it has no official endpoint of its own,
      // so tiers are filtered from the followed-entries API
      // they already ride, bounded the same way.
      // Watch grouped by artist (HAR 2026-12-10): the
      // website stacks deviations and saves that as an
      // account setting; here the official followed feed
      // is grouped locally over a bounded scan, newest
      // deviation per artist, without writing the setting.
      if (tagTokens.contains('deviantart:watch-grouped')) {
        final int apiLimit = _deviantArtApiLimit(limit);
        final int wanted = pageNumber * apiLimit;
        final List<Map<String, dynamic>> scanned = [];
        int offset = 0;
        try {
          while (offset < 1000 &&
              deviantArtGroupDeviationsByArtist(scanned).length < wanted) {
            final pageResult = await _deviantArt.deviantsYouWatch(
              offset: offset,
              limit: 50,
              cancelToken: cancelToken,
            );
            scanned.addAll(pageResult.results);
            if (!pageResult.hasMore || pageResult.results.isEmpty) break;
            offset =
                pageResult.nextOffset ?? offset + pageResult.results.length;
          }
        } on DeviantArtException catch (e) {
          throw UnsupportedError(e.message);
        }
        final List<Map<String, dynamic>> grouped = [
          for (final DeviantArtArtistStack stack
              in deviantArtGroupDeviationsByArtist(scanned))
            stack.deviation,
        ];
        final int start = (pageNumber - 1) * apiLimit;
        return _cacheDeviantArtApiPosts(
          start >= grouped.length
              ? const []
              : grouped.sublist(
                  start,
                  start + apiLimit > grouped.length
                      ? grouped.length
                      : start + apiLimit,
                ),
        );
      }
      final bool shop = tagTokens.contains('deviantart:shop');
      // Watch Journals/Status (Entries submenu, HAR
      // 2026-12-10) filter the followed-entries API the
      // same bounded way Shop filters tiers from it.
      final bool watchJournals = tagTokens.contains(
        'deviantart:watch-journals',
      );
      final bool watchStatus = tagTokens.contains('deviantart:watch-status');
      // Watch Shop Exclusives (HAR 2026-12-10) are
      // deviations offered for sale: like group deviations
      // they filter the followed-deviations feed, bounded
      // the same way, by their sale marks.
      final bool watchExclusives = tagTokens.contains(
        'deviantart:watch-exclusives',
      );
      // Watch Shop Originals (HAR 2026-12-10) filter the
      // same followed-deviations feed by their `originals`
      // sale block.
      final bool watchOriginals = tagTokens.contains(
        'deviantart:watch-originals',
      );
      // Watch Shop Crafts/Merch (HAR 2026-12-10) filter
      // the same followed-deviations feed by their sale
      // marks.
      final bool watchCrafts = tagTokens.contains('deviantart:watch-crafts');
      final bool watchMerch = tagTokens.contains('deviantart:watch-merch');
      // Watch Shop Premium Downloads (HAR 2026-12-10)
      // filter the same followed-deviations feed by their
      // `pcp` sale block.
      final bool watchPremium = tagTokens.contains('deviantart:watch-premium');
      if (tagTokens.contains('deviantart:group-deviations') ||
          shop ||
          watchJournals ||
          watchStatus ||
          watchExclusives ||
          watchOriginals ||
          watchCrafts ||
          watchMerch ||
          watchPremium) {
        final int apiLimit = _deviantArtApiLimit(limit);
        final int wanted = pageNumber * apiLimit;
        final List<Map<String, dynamic>> filtered = [];
        int offset = 0;
        try {
          while (filtered.length < wanted && offset < 1000) {
            final pageResult = shop || watchJournals || watchStatus
                ? await _deviantArt.postsDeviantsYouWatch(
                    offset: offset,
                    limit: 50,
                    cancelToken: cancelToken,
                  )
                : await _deviantArt.deviantsYouWatch(
                    offset: offset,
                    limit: 50,
                    cancelToken: cancelToken,
                  );
            filtered.addAll(
              pageResult.results.where(
                shop
                    ? deviantArtDeviationIsTier
                    : watchJournals
                    ? deviantArtDeviationIsJournal
                    : watchStatus
                    ? deviantArtDeviationIsStatus
                    : watchExclusives
                    ? deviantArtDeviationIsExclusive
                    : watchOriginals
                    ? deviantArtDeviationIsOriginal
                    : watchCrafts
                    ? deviantArtDeviationIsCraft
                    : watchMerch
                    ? deviantArtDeviationIsMerch
                    : watchPremium
                    ? deviantArtDeviationIsPremiumDownload
                    : deviantArtDeviationIsGroup,
              ),
            );
            if (!pageResult.hasMore || pageResult.results.isEmpty) break;
            offset =
                pageResult.nextOffset ?? offset + pageResult.results.length;
          }
        } on DeviantArtException catch (e) {
          throw UnsupportedError(e.message);
        }
        final int start = (pageNumber - 1) * apiLimit;
        return _cacheDeviantArtApiPosts(
          start >= filtered.length
              ? const []
              : filtered.sublist(
                  start,
                  start + apiLimit > filtered.length
                      ? filtered.length
                      : start + apiLimit,
                ),
        );
      }
      final List<Post> followed;
      if (tagTokens.contains('deviantart:watch-all') && !reading) {
        // Watch All merges the two official followed feeds
        // (deviations + entries), newest first. Each side is
        // fetched to the same depth so paging stays stable.
        final int apiLimit = _deviantArtApiLimit(limit);
        final int depth = pageNumber * apiLimit;
        try {
          final deviations = await _deviantArt.deviantsYouWatch(
            offset: 0,
            limit: depth > 50 ? 50 : depth,
            cancelToken: cancelToken,
          );
          final entries = await _deviantArt.postsDeviantsYouWatch(
            offset: 0,
            limit: depth > 50 ? 50 : depth,
            cancelToken: cancelToken,
          );
          final List<Post> merged = _cacheDeviantArtApiPosts([
            ...deviations.results,
            ...entries.results,
          ])..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          final int start = (pageNumber - 1) * apiLimit;
          followed = start >= merged.length
              ? const []
              : merged.sublist(
                  start,
                  start + apiLimit > merged.length
                      ? merged.length
                      : start + apiLimit,
                );
        } on DeviantArtException catch (e) {
          throw UnsupportedError(e.message);
        }
      } else {
        followed = await _deviantArtApiPage(
          pageNumber: pageNumber,
          limit: limit,
          cancelToken: cancelToken,
          fetch: (offset, apiLimit) => reading
              ? _deviantArt.postsDeviantsYouWatch(
                  offset: offset,
                  limit: apiLimit,
                  cancelToken: cancelToken,
                )
              : _deviantArt.deviantsYouWatch(
                  offset: offset,
                  limit: apiLimit,
                  cancelToken: cancelToken,
                ),
        );
      }
      if (deviantArtHasReadingType(tags)) {
        return followed.where((post) => post.ext == 'txt').toList();
      }
      if (deviantArtHasVideoType(tags)) {
        return followed
            .where(
              (post) => const {
                'mp4',
                'webm',
                'mov',
                'mkv',
                'avi',
                'm3u8',
                'gif',
              }.contains(post.ext),
            )
            .toList();
      }
      if (deviantArtHasImageType(tags)) {
        return followed
            .where(
              (post) => const {
                'jpg',
                'jpeg',
                'png',
                'gif',
                'webp',
              }.contains(post.ext),
            )
            .toList();
      }
      return followed;
    }

    // Website search categories with no RSS equivalent (HAR
    // 2026-12-10): subscriptions/status are text deviations
    // in the existing Reading surface; artists/groups are
    // profile search, served by the user search/autocomplete
    // surface instead of pretending profiles are posts.
    String? webCategory;
    for (final String token in tags.split(RegExp(r'\s+'))) {
      if (token.startsWith('deviantart:')) {
        webCategory = token.substring('deviantart:'.length);
      }
    }
    if (webCategory == 'forums' ||
        webCategory == 'misc' ||
        webCategory == 'watch-saved' ||
        webCategory == 'watch-deleted') {
      throw UnsupportedError(switch (webCategory) {
        'forums' =>
          'DeviantArt Watch Forums has no official-API '
              'equivalent, so FluffyHoofs cannot read forum '
              'threads from your followed feed yet.',
        'misc' =>
          'DeviantArt Watch Miscellaneous (profile edits '
              'and username changes) has no official-API '
              'equivalent, so FluffyHoofs cannot read it yet.',
        'watch-saved' =>
          'DeviantArt Watch Saved is a message-centre '
              'folder with no official-API equivalent, so '
              'FluffyHoofs cannot read your saved Watch '
              'items yet.',
        _ =>
          'DeviantArt Watch Deleted is a message-centre '
              'folder with no official-API equivalent, so '
              'FluffyHoofs cannot read your deleted Watch '
              'items yet.',
      });
    }
    if (webCategory == 'artists' || webCategory == 'groups') {
      throw UnsupportedError(
        'DeviantArt ${webCategory == 'groups' ? 'group' : 'artist'} '
        'search is profile search in the app: type '
        'user:<name> and pick a suggestion, or open the exact '
        'profile link.',
      );
    }
    if (webCategory == 'subscriptions' || webCategory == 'status') {
      return _fetchDeviantArtWebSearch(
        category: webCategory!,
        query: deviantArtSearchQuery(tags).q,
        pageNumber: pageNumber,
        cancelToken: cancelToken,
      );
    }

    // Followed entries filtered by one deviant
    // (`/watch/<user>/posts`, HAR 2026-12-10): with a session
    // that deviant's journals come from their official
    // userjournals route, not a text search. Guest keeps the
    // RSS Reading routes below.
    final DeviantArtSearchQuery earlyTranslated = deviantArtSearchQuery(tags);
    if (session != null &&
        deviantArtHasReadingType(tags) &&
        !deviantArtHasImageType(tags) &&
        !deviantArtHasVideoType(tags) &&
        earlyTranslated.galleryUser != null) {
      final String galleryUser = earlyTranslated.galleryUser!;
      bool journalsEndpointGone = false;
      final List<Post> journals = await _deviantArtApiPage(
        pageNumber: pageNumber,
        limit: limit,
        cancelToken: cancelToken,
        fetch: (offset, apiLimit) => _deviantArt.userJournals(
          username: galleryUser,
          offset: offset,
          limit: apiLimit,
          cancelToken: cancelToken,
        ),
        onEndpointGone: () async {
          journalsEndpointGone = true;
          return const [];
        },
      );
      // Retired journals route: fall through to the RSS
      // Reading routes below instead of failing outright.
      if (!journalsEndpointGone) return journals;
    }

    final bool deviantArtImage = deviantArtHasImageType(tags);
    final bool deviantArtReading = deviantArtHasReadingType(tags);
    final bool deviantArtVideo = deviantArtHasVideoType(tags);
    if (deviantArtImage || deviantArtReading || deviantArtVideo) {
      // Existing Gallery Image/Reading/Video on DeviantArt use
      // Okami's predefined searches merged (2026-12-09), not
      // one AND query: run each route's RSS page and
      // interleave them, dropping duplicates. Text search
      // stays on RSS signed in or guest, exactly like a typed
      // search.
      final int offset = (pageNumber - 1) * deviantArtRssPageSize;
      final List<List<Post>> pages = [];
      final List<String> queries = [
        if (deviantArtImage) ...deviantArtImageSearchQueries(tags),
        if (deviantArtReading) ...deviantArtReadingSearchQueries(tags),
        if (deviantArtVideo) ...deviantArtVideoSearchQueries(tags),
      ];
      for (final String q in queries) {
        pages.add(
          await _fetchDeviantArtRss({
            'type': 'deviation',
            'q': 'sort:time $q meta:all',
            'offset': offset,
          }, cancelToken: cancelToken),
        );
      }
      final List<Post> merged = [];
      final Set<int> seen = {};
      final int longest = pages.fold(
        0,
        (value, page) => page.length > value ? page.length : value,
      );
      for (int i = 0; i < longest; i++) {
        for (final List<Post> page in pages) {
          if (i < page.length && seen.add(page[i].id)) {
            merged.add(page[i]);
          }
        }
      }
      if (deviantArtReading && !deviantArtImage && !deviantArtVideo) {
        return merged.where((post) => post.ext == 'txt').toList();
      }
      if (deviantArtVideo && !deviantArtImage && !deviantArtReading) {
        return merged
            .where(
              (post) => const {
                'mp4',
                'webm',
                'mov',
                'mkv',
                'avi',
                'm3u8',
                'gif',
              }.contains(post.ext),
            )
            .toList();
      }
      return merged;
    }

    final DeviantArtSearchQuery translated = deviantArtSearchQuery(tags);
    if (session != null && translated.galleryUser != null) {
      // A profile's uploads on DeviantArt are its Featured
      // folder (Okami 2026-12-07): resolve it and read that
      // folder; no Featured folder falls back to gallery/all.
      final String galleryUser = translated.galleryUser!;
      String? featuredId;
      try {
        final folders = await _deviantArt.galleryFolders(
          username: galleryUser,
          cancelToken: cancelToken,
        );
        for (final folder in folders) {
          if (folder.isFeatured) {
            featuredId = folder.folderId;
            break;
          }
        }
      } on Object catch (_) {
        featuredId = null;
      }
      return _deviantArtApiPage(
        pageNumber: pageNumber,
        limit: limit,
        cancelToken: cancelToken,
        fetch: (offset, apiLimit) async {
          final gallery = featuredId != null
              ? await _deviantArt.galleryFolder(
                  folderId: featuredId,
                  username: galleryUser,
                  offset: offset,
                  limit: apiLimit,
                  cancelToken: cancelToken,
                )
              : await _deviantArt.galleryAll(
                  username: galleryUser,
                  offset: offset,
                  limit: apiLimit,
                  cancelToken: cancelToken,
                );
          // Journals are the artist's uploads too, but they
          // ride their own route instead of the gallery.
          // Merge de-duplicated by deviation id, newest first.
          try {
            final journals = await _deviantArt.userJournals(
              username: galleryUser,
              offset: offset,
              limit: apiLimit,
              cancelToken: cancelToken,
            );
            final Set<Object> seen = {};
            final List<Map<String, dynamic>> merged = [];
            for (final Map<String, dynamic> item in [
              ...gallery.results,
              ...journals.results,
            ]) {
              final Object key =
                  parseDeviantArtLink(
                    item['url']?.toString() ?? '',
                  )?.deviationId ??
                  item['deviationid'] ??
                  item['url'] ??
                  merged.length;
              if (seen.add(key)) merged.add(item);
            }
            merged.sort((a, b) {
              final int at = a['published_time'] is num
                  ? (a['published_time'] as num).toInt()
                  : 0;
              final int bt = b['published_time'] is num
                  ? (b['published_time'] as num).toInt()
                  : 0;
              return bt.compareTo(at);
            });
            return (
              results: merged,
              hasMore: gallery.hasMore || journals.hasMore,
              nextOffset: offset + apiLimit,
            );
          } on Object {
            return gallery;
          }
        },
        // Same retired-route sweep as Home: a user gallery
        // has a guest-RSS equivalent (`gallery:<user>`).
        onEndpointGone: () => _fetchDeviantArtRss({
          'q': 'gallery:$galleryUser',
          'type': 'deviation',
          'offset': (pageNumber - 1) * deviantArtRssPageSize,
        }, cancelToken: cancelToken),
      );
    }
    if (session != null &&
        translated.q.trim().isEmpty &&
        translated.galleryUser == null) {
      // Home is new/general (Okami 2026-12-10), not the
      // followed feed — that is Hot, above. Both official
      // browse routes answer "Api endpoint not found." on
      // the phone (2026-12-11, All chip; Image loads
      // because it already rides RSS), so a retired route
      // falls back to the same new/general RSS the guest
      // Home below serves.
      return _deviantArtApiPage(
        pageNumber: pageNumber,
        limit: limit,
        cancelToken: cancelToken,
        fetch: (offset, apiLimit) => _deviantArt.browseNewest(
          offset: offset,
          limit: apiLimit,
          cancelToken: cancelToken,
        ),
        onEndpointGone: () => _fetchDeviantArtRss(
          deviantArtGuestHomeRssParams(pageNumber),
          cancelToken: cancelToken,
        ),
      );
    }

    final int offset = (pageNumber - 1) * deviantArtRssPageSize;
    final Map<String, dynamic> params;
    if (translated.galleryUser != null) {
      params = {
        'q': 'gallery:${translated.galleryUser}',
        'type': 'deviation',
        'offset': offset,
      };
    } else if (translated.q.trim().isEmpty) {
      // Guest Home is new/general too, not the identity's own
      // gallery.
      params = deviantArtGuestHomeRssParams(pageNumber);
    } else {
      params = {
        'type': 'deviation',
        'q': 'sort:time ${translated.q} meta:all',
        'offset': offset,
      };
    }
    return _fetchDeviantArtRss(params, cancelToken: cancelToken);
  }

  int _deviantArtApiLimit(int? limit) {
    // §1369: official cap is 24; page offsets must use the
    // same cap or pages would skip deviations.
    final int value = limit ?? 24;
    return value < 1 ? 24 : (value > 24 ? 24 : value);
  }

  bool _deviantArtAuthorIs(Map<String, dynamic> deviation, String username) {
    for (final String key in const ['author', 'originator', 'user']) {
      final Object? nested = deviation[key];
      if (nested is Map &&
          nested['username']?.toString().toLowerCase() ==
              username.toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  /// Total Todo deviations for [username], discovered by
  /// probing the newest order (the API serves no total)
  /// and cached per client for Más antiguos paging.
  Future<int> _deviantArtGalleryTotal(
    String username, {
    CancelToken? cancelToken,
  }) async {
    final int? cached = _deviantArtGalleryTotals[username.toLowerCase()];
    if (cached != null) return cached;
    Future<bool> hasAt(int offset) async {
      final page = await _deviantArt.galleryAll(
        username: username,
        offset: offset,
        limit: 1,
        mode: 'newest',
        cancelToken: cancelToken,
      );
      return page.results.isNotEmpty;
    }

    int total = 0;
    if (await hasAt(0)) {
      int lo = 0;
      int hi = 1;
      while (await hasAt(hi)) {
        lo = hi;
        hi *= 2;
      }
      while (lo + 1 < hi) {
        final int mid = (lo + hi) ~/ 2;
        if (await hasAt(mid)) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      total = hi;
    }
    _deviantArtGalleryTotals[username.toLowerCase()] = total;
    return total;
  }

  Future<List<Post>> _deviantArtApiPage({
    required int pageNumber,
    required int? limit,
    required CancelToken? cancelToken,
    required Future<
      ({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})
    >
    Function(int offset, int limit)
    fetch,
    Future<List<Post>> Function()? onEndpointGone,
  }) async {
    final int apiLimit = _deviantArtApiLimit(limit);
    try {
      final pageResult = await fetch((pageNumber - 1) * apiLimit, apiLimit);
      return _cacheDeviantArtApiPosts(pageResult.results);
    } on DeviantArtException catch (e) {
      // Retired official route with a guest-RSS equivalent
      // (Home All, a user gallery): serve that instead of
      // "Api endpoint not found." (Okami's phone,
      // 2026-12-11: All failed while Image, which already
      // rides RSS, loaded). Session/rate/network failures
      // still surface honestly.
      if (onEndpointGone != null && deviantArtEndpointGone(e)) {
        return onEndpointGone();
      }
      throw UnsupportedError(e.message);
    }
  }

  List<Post> _cacheDeviantArtApiPosts(List<Map<String, dynamic>> results) {
    final List<Post> posts = deviantArtPostsFromApiPage(results);
    for (final Post post in posts) {
      _deviantArtListPosts[post.id] = post;
    }
    return posts;
  }

  /// Fave/unfave through the API (`collection` scope). An
  /// RSS-only deviation carries no API UUID, so resolve it
  /// from the author's gallery first (bounded, like fanfic
  /// import) instead of failing the like outright — old
  /// deviations such as #24441394 are not in the first pages.
  Future<void> _deviantArtSetFavourited(int postId, bool favourited) async {
    if (!_deviantArt.hasSession) {
      throw const DeviantArtSessionExpiredException(
        'Faving on DeviantArt needs sign-in. $deviantArtSignInHelp',
      );
    }
    // Do not pre-block on the stored scope list: a refresh
    // response can echo only part of the granted scopes, so
    // the list can lack `collection` while the token itself
    // still carries it. Let the official API decide; a real
    // authorization rejection is mapped below.
    String? uuid = deviantArtDeviationUuid(postId);
    if (uuid == null) {
      final Post? listPost = _deviantArtListPosts[postId];
      final String? canonical =
          listPost?.sources.firstOrNull ?? deviantArtCanonicalUrl(postId);
      final String? author =
          listPost?.uploaderName ??
          (canonical == null ? null : parseDeviantArtLink(canonical)?.username);
      if (author != null && author.isNotEmpty) {
        try {
          uuid = await _deviantArt.resolveDeviationUuid(
            username: author,
            numericId: postId,
            canonicalUrl: canonical,
          );
        } on DeviantArtException catch (e) {
          throw UnsupportedError(e.message);
        }
      }
    }
    if (uuid == null) {
      throw UnsupportedError(
        'DeviantArt could not locate this deviation in the '
        'author gallery/journals/page, so its favourite id is unknown. '
        'Open it from a signed-in gallery, collection or '
        'feed first, then try again.',
      );
    }
    try {
      await _deviantArt.setFavourited(uuid, favourited: favourited);
    } on DeviantArtException catch (e) {
      final String error = (e.error ?? '').toLowerCase();
      if (error.contains('unauthorized') ||
          error.contains('insufficient') ||
          error.contains('scope') ||
          e.statusCode == 403) {
        throw UnsupportedError(
          'DeviantArt rejected the favourite for this session '
          '(${e.message}) Reconnect DeviantArt in Edit account '
          'so the collection permission is granted, then try again.',
        );
      }
      throw UnsupportedError(e.message);
    }
  }

  /// One website-search page for subscriptions/status (HAR
  /// 2026-12-10): 24 text deviations, cursor by offset. No
  /// OAuth token or cookie is sent — the identity Dio already
  /// strips both for DeviantArt — so a login wall answers as
  /// an honest error instead of a false empty page.
  Future<List<Post>> _fetchDeviantArtWebSearch({
    required String category,
    required String query,
    required int pageNumber,
    CancelToken? cancelToken,
  }) async {
    final DeviantArtWebSearchCategory config =
        deviantArtWebSearchCategories[category]!;
    final int offset = (pageNumber - 1) * deviantArtWebSearchPageSize;
    try {
      final Response response = await dio.get(
        'https://www.deviantart.com/_puppy/dabrowse/search/'
        '${config.endpoint}',
        queryParameters: {
          'q': query,
          'cursor': deviantArtWebSearchCursor(offset, config.contentGroup),
        },
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Referer':
                'https://www.deviantart.com${config.refererPath}'
                '?q=${Uri.encodeQueryComponent(query)}',
          },
        ),
        cancelToken: cancelToken,
      );
      final Object? data = response.data;
      final Object? deviations = data is Map ? data['deviations'] : null;
      if (deviations is! List) {
        throw UnsupportedError(
          'DeviantArt did not serve $category search results '
          'to the app. Try again later.',
        );
      }
      final List<Post> posts = [
        for (final Object? item in deviations)
          if (item is Map)
            ?deviantArtPostFromWebSearchDeviation(item.cast<String, dynamic>()),
      ];
      for (final Post post in posts) {
        _deviantArtListPosts[post.id] = post;
      }
      return posts;
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      throw UnsupportedError(
        status == null
            ? 'Could not reach DeviantArt $category search: '
                  '${e.message ?? e.type.name}.'
            : 'DeviantArt answered HTTP $status for $category '
                  'search. Try again later.',
      );
    }
  }

  /// Fetches one DeviantArt RSS page and parses it, caching every
  /// list post by id for the oEmbed detail fetch. A backend that
  /// does not answer (or answers with something that is not RSS)
  /// becomes a readable error telling the user the backend is
  /// occasionally unavailable.
  Future<List<Post>> _fetchDeviantArtRss(
    Map<String, dynamic> params, {
    CancelToken? cancelToken,
  }) async {
    try {
      final Response response = await dio.get(
        '$deviantArtRssBase/rss.xml',
        queryParameters: params,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      final String xml = response.data as String? ?? '';
      final List<Post> posts = deviantArtRssFeed(xml);
      for (final Post post in posts) {
        _deviantArtListPosts[post.id] = post;
      }
      return posts;
    } on DioException catch (e) {
      throw UnsupportedError(_deviantArtRssError(e));
    } on FormatException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// A readable error for a DeviantArt RSS fetch that did not
  /// answer.
  String _deviantArtRssError(DioException e) {
    final int? status = e.response?.statusCode;
    if (status != null) {
      return 'DeviantArt answered with HTTP $status. $deviantArtRssHelp';
    }
    return 'Could not reach DeviantArt: ${e.message ?? e.type.name}. '
        '$deviantArtRssHelp';
  }

  /// A readable error for an oEmbed fetch that did not answer.
  String _deviantArtOEmbedError(DioException e) {
    final int? status = e.response?.statusCode;
    if (status == 404) {
      return 'That deviation is unavailable on DeviantArt (deleted '
          'or private).';
    }
    if (status != null) {
      return 'DeviantArt answered with HTTP $status while loading '
          'that deviation. Try again later.';
    }
    return 'Could not reach DeviantArt: ${e.message ?? e.type.name}. '
        'Check your connection and try again.';
  }

  // ----------------------------------------------------------------
  // yerf
  // ----------------------------------------------------------------

  /// yerf "search": there is no search on the site, so a query is
  /// an artist lookup.
  ///
  /// - Empty query: the front page (24 featured works), page 1
  ///   only — there is no page 2 of the front page.
  /// - `user:<slug>` or a single free token: that artist's
  ///   gallery, `?page=<N>` (30 works per page).
  /// - Anything else (several free terms, a phrase): an error
  ///   saying yerf has no search — it would match nothing, and
  ///   silently returning the front page would be a lie.
  Future<List<Post>> _searchYerf({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final int pageNumber = page ?? 1;
    String? slug;
    for (final String token in tags.split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      String body = token;
      if (body.startsWith('-') || body.startsWith('~')) {
        body = body.substring(1);
      }
      if (body.isEmpty) continue;
      if (body.startsWith('user:')) {
        slug = body.substring('user:'.length);
        continue;
      }
      if (body.contains(':')) continue;
      if (slug != null) {
        throw UnsupportedError(
          'Yerf has no search: open an artist instead — search '
          'with a single artist name, e.g. "user:mincmary".',
        );
      }
      slug = body;
    }
    if (slug == null || slug.isEmpty) {
      if (pageNumber <= 1) {
        final List<Post> posts = await _fetchYerfPage(
          '/',
          cancelToken: cancelToken,
        );
        _yerfFrontSeen
          ..clear()
          ..addAll(posts.map((post) => post.id));
        return posts;
      }
      // Infinite scroll: the front page rotates its featured
      // works per load, so fetch it again and append only the
      // works not already shown above. A few attempts ride
      // out a rotation that repeats the same set; when nothing
      // new turns up the scroll ends instead of looping.
      for (int attempt = 0; attempt < 3; attempt++) {
        final List<Post> posts = await _fetchYerfPage(
          '/',
          cancelToken: cancelToken,
        );
        final List<Post> fresh = [
          for (final Post post in posts)
            if (_yerfFrontSeen.add(post.id)) post,
        ];
        if (fresh.isNotEmpty) return fresh;
      }
      return [];
    }
    return _fetchYerfPage('/$slug', page: pageNumber, cancelToken: cancelToken);
  }

  /// Fetches one yerf page (the front page or an artist gallery)
  /// and parses it, caching every work by id for the detail page.
  /// A gallery past its last page parses to an empty list; a site
  /// that does not answer becomes a readable error.
  Future<List<Post>> _fetchYerfPage(
    String path, {
    int page = 1,
    CancelToken? cancelToken,
  }) async => (await _fetchYerfPageResult(
    path,
    page: page,
    cancelToken: cancelToken,
  )).posts;

  Future<({List<Post> posts, bool hasNextPage, int? totalPages})>
  _fetchYerfPageResult(
    String path, {
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    try {
      final Response response = await dio.get(
        path,
        queryParameters: page > 1 ? {'page': page} : null,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      final String html = response.data as String? ?? '';
      final result = yerfListPageFromHtml(html, baseUrl: yerfBaseUrl);
      for (final Post post in result.posts) {
        // Never let a partial front-page card overwrite the
        // richer artist-gallery version of the same work.
        final Post? existing = _yerfPosts[post.id];
        final bool existingRicher =
            existing != null &&
            existing.description.trim().isNotEmpty &&
            post.description.trim().isEmpty;
        if (!existingRicher) _yerfPosts[post.id] = post;
      }
      return result;
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status == 404) {
        return (posts: <Post>[], hasNextPage: false, totalPages: null);
      }
      if (status != null) {
        throw UnsupportedError(
          'Yerf answered with HTTP $status. $yerfUnavailableHelp',
        );
      }
      throw UnsupportedError(
        'Could not reach Yerf: ${e.message ?? e.type.name}. '
        '$yerfUnavailableHelp',
      );
    }
  }

  /// The yerf artist index (`GET /yerfartists`): every artist's
  /// slug and display name, in page order. Implemented for tests
  /// and callers; no UI lists it in v1 (the search box takes an
  /// artist slug directly).
  Future<List<YerfArtist>> yerfArtists({CancelToken? cancelToken}) async {
    if (!_isYerf) {
      throw UnsupportedError('The artist index is only available on Yerf.');
    }
    try {
      final Response response = await dio.get(
        '/yerfartists',
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      return yerfArtistsFromHtml(response.data as String? ?? '');
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status != null) {
        throw UnsupportedError(
          'Yerf answered with HTTP $status. $yerfUnavailableHelp',
        );
      }
      throw UnsupportedError(
        'Could not reach Yerf: ${e.message ?? e.type.name}. '
        '$yerfUnavailableHelp',
      );
    }
  }

  /// Preview of one Yerf artist pool: page 1 only, for the
  /// Pools grid cover and count label. Exact count only for a
  /// single-page gallery; otherwise [YerfArtistPool.totalPages]
  /// is served by the gallery header.
  Future<YerfArtistPool> yerfArtistPoolPreview({
    required YerfArtistPool pool,
    CancelToken? cancelToken,
  }) async {
    final result = await _fetchYerfPageResult(
      '/${pool.slug}',
      cancelToken: cancelToken,
    );
    return pool.copyWith(
      cover:
          result.posts.firstOrNull?.preview ?? result.posts.firstOrNull?.sample,
      count: result.hasNextPage ? null : result.posts.length,
      totalPages: result.totalPages ?? (result.hasNextPage ? null : 1),
    );
  }

  /// Loads one Yerf artist pool whole: every gallery page in
  /// served order, deduped, exact count and first-post cover.
  Future<({YerfArtistPool pool, List<Post> posts})> yerfArtistPool({
    required YerfArtistPool pool,
    CancelToken? cancelToken,
  }) async {
    final List<Post> posts = [];
    final Set<int> seen = {};
    int? totalPages = pool.totalPages;
    for (int page = 1; page <= 200; page++) {
      final result = await _fetchYerfPageResult(
        '/${pool.slug}',
        page: page,
        cancelToken: cancelToken,
      );
      totalPages ??= result.totalPages;
      for (final Post post in result.posts) {
        if (seen.add(post.id)) posts.add(post);
      }
      if (!result.hasNextPage || result.posts.isEmpty) break;
      if (totalPages != null && page >= totalPages) break;
    }
    return (
      pool: pool.copyWith(
        cover: posts.firstOrNull?.preview ?? posts.firstOrNull?.sample,
        count: posts.length,
        totalPages: totalPages,
      ),
      posts: posts,
    );
  }

  // ----------------------------------------------------------------
  // Bluesky / AT Protocol
  // ----------------------------------------------------------------

  void _rememberBlueskyViews(List<BlueskyPostView> views) {
    for (final BlueskyPostView view in views) {
      if (view.likeUri != null) {
        _blueskyLikeUris[view.post.id] = view.likeUri!;
      } else {
        _blueskyLikeUris.remove(view.post.id);
      }
    }
  }

  /// Resolves a post ref to its AT URI, resolving a pasted link's
  /// handle to a DID through the public profile endpoint.
  Future<({String uri, String? cid})> _blueskyUriForRef(
    BlueskyPostRef ref, {
    CancelToken? cancelToken,
  }) async {
    if (ref.uri != null) return (uri: ref.uri!, cid: ref.cid);
    final String handle = ref.handle!;
    final String rkey = ref.rkey!;
    final String did;
    if (handle.startsWith('did:')) {
      did = handle;
    } else {
      final Map<String, dynamic> profile = await _bluesky.get(
        'app.bsky.actor.getProfile',
        queryParameters: {'actor': handle},
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final Object? resolved = profile['did'];
      if (resolved is! String || resolved.isEmpty) {
        throw UnsupportedError(
          'Could not resolve @$handle on Bluesky. '
          'Check the link and try again.',
        );
      }
      did = resolved;
    }
    final String uri = 'at://$did/app.bsky.feed.post/$rkey';
    registerBlueskyPostRef(
      BlueskyPostRef(uri: uri, cid: ref.cid, handle: handle, rkey: rkey),
    );
    return (uri: uri, cid: ref.cid);
  }

  Future<BlueskyPostView> _fetchBlueskyView(
    int id, {
    CancelToken? cancelToken,
  }) async {
    final BlueskyPostRef? ref = blueskyPostRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That Bluesky post is not loaded yet. Open it from a feed, '
        'a search or a bsky.app link first — Bluesky posts have no '
        'numeric id to look up.',
      );
    }
    final ({String uri, String? cid}) resolved = await _blueskyUriForRef(
      ref,
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> json = await _bluesky.get(
      'app.bsky.feed.getPosts',
      queryParameters: {
        'uris': [resolved.uri],
      },
      publicFallback: true,
      cancelToken: cancelToken,
    );
    final List<BlueskyPostView> views = blueskyPostsFromSearch(json);
    if (views.isEmpty) {
      throw UnsupportedError(
        'That Bluesky post is unavailable (deleted or blocked).',
      );
    }
    _rememberBlueskyViews(views);
    return views.first;
  }

  Future<Post> _getBluesky(int id, {CancelToken? cancelToken}) async {
    final BlueskyPostView view = await _fetchBlueskyView(
      id,
      cancelToken: cancelToken,
    );
    return view.post;
  }

  Future<List<Post>> _blueskyByIds(
    List<int> ids, {
    CancelToken? cancelToken,
  }) async {
    // Batch the refs already known by AT URI through getPosts
    // (25 per request, the endpoint's cap); handle+rkey refs
    // resolve one by one. Order is preserved, unavailable posts
    // are skipped like the other bulk lookups.
    final Map<int, Post> found = {};
    final List<({int id, String uri})> batch = [];
    for (final int id in ids) {
      final BlueskyPostRef? ref = blueskyPostRefForId(id);
      if (ref == null) continue;
      if (ref.uri != null) {
        batch.add((id: id, uri: ref.uri!));
      } else {
        try {
          final BlueskyPostView view = await _fetchBlueskyView(
            id,
            cancelToken: cancelToken,
          );
          found[id] = view.post;
        } on Object {
          continue;
        }
      }
    }
    for (int start = 0; start < batch.length; start += 25) {
      final List<({int id, String uri})> chunk = batch
          .skip(start)
          .take(25)
          .toList();
      try {
        final Map<String, dynamic> json = await _bluesky.get(
          'app.bsky.feed.getPosts',
          queryParameters: {'uris': chunk.map((e) => e.uri).toList()},
          publicFallback: true,
          cancelToken: cancelToken,
        );
        final List<BlueskyPostView> views = blueskyPostsFromSearch(json);
        _rememberBlueskyViews(views);
        final Map<String, Post> byUri = {
          for (final BlueskyPostView view in views) view.uri: view.post,
        };
        for (final ({int id, String uri}) entry in chunk) {
          final Post? post = byUri[entry.uri];
          if (post != null) found[entry.id] = post;
        }
      } on Object {
        continue;
      }
    }
    return ids.map((id) => found[id]).nonNulls.toList();
  }

  /// Bluesky search/feed walk. Cursor pagination is keyed by the
  /// translated query and walked forward like Twitter/FA; ids are
  /// deduped across pages (reposts repeat the original post).
  Future<List<Post>> _searchBluesky({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
    bool includeText = false,
  }) async {
    final String tags = query?['tags'] ?? '';
    final BlueskySearchQuery translated = blueskySearchQuery(tags);
    if (translated.kind == BlueskyQueryKind.postId) {
      try {
        return [
          await _getBluesky(translated.postId!, cancelToken: cancelToken),
        ];
        // ignore: avoid_catching_errors
      } on UnsupportedError {
        return [];
      }
    }
    final int pageNumber = page ?? 1;
    final int pageLimit = min(max(limit ?? 50, 1), 100);
    final String key = '${translated.cacheKey}|$pageLimit';
    final Map<int, String?> pages = _blueskyCursors.putIfAbsent(
      key,
      () => {1: null},
    );
    int start = 1;
    for (final int p in pages.keys) {
      if (p <= pageNumber && p > start) start = p;
    }
    final Set<int> seen = _blueskySeenIds.putIfAbsent(key, () => {});
    if (start == 1) seen.clear();
    List<Post> result = const [];
    for (int p = start; p <= pageNumber; p++) {
      if (!pages.containsKey(p)) return [];
      final ({List<BlueskyPostView> views, String? cursor}) fetched =
          await _fetchBlueskyPage(
            translated,
            limit: pageLimit,
            cursor: pages[p],
            cancelToken: cancelToken,
          );
      if (fetched.cursor != null && fetched.cursor!.isNotEmpty) {
        pages[p + 1] = fetched.cursor;
      }
      _rememberBlueskyViews(fetched.views);
      final List<Post> deduped = fetched.views
          .map((view) => view.post)
          // Gallery is media-only (home/search/author/custom
          // feeds/likes): text-only posts belong to the
          // Timeline. The cursor above already advanced, so
          // filtering cannot break pagination; direct id/link
          // access still returns the text post.
          .where((post) => includeText || post.file != null)
          .where((post) => seen.add(post.id))
          .toList();
      if (p == pageNumber) result = deduped;
    }
    return result;
  }

  Future<({List<BlueskyPostView> views, String? cursor})> _fetchBlueskyPage(
    BlueskySearchQuery translated, {
    required int limit,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> params = {
      'limit': limit,
      if (cursor != null) 'cursor': cursor,
    };
    switch (translated.kind) {
      case BlueskyQueryKind.home:
        if (_bluesky.hasSession) {
          final Map<String, dynamic> json = await _bluesky.get(
            'app.bsky.feed.getTimeline',
            queryParameters: params,
            authenticated: true,
            cancelToken: cancelToken,
          );
          return (
            views: blueskyPostsFromFeed(json),
            cursor: json['cursor'] as String?,
          );
        }
        return _fetchBlueskyFeed(
          blueskyWhatsHotFeedUri,
          params,
          cancelToken: cancelToken,
        );
      case BlueskyQueryKind.hot:
        return _fetchBlueskyFeed(
          blueskyWhatsHotFeedUri,
          params,
          cancelToken: cancelToken,
        );
      case BlueskyQueryKind.feed:
        return _fetchBlueskyFeed(
          translated.feedUri!,
          params,
          cancelToken: cancelToken,
        );
      case BlueskyQueryKind.author:
        final Map<String, dynamic> json = await _bluesky.get(
          'app.bsky.feed.getAuthorFeed',
          queryParameters: {
            ...params,
            'actor': translated.actor,
            'filter': 'posts_no_replies',
          },
          publicFallback: true,
          cancelToken: cancelToken,
        );
        return (
          views: blueskyPostsFromFeed(json),
          cursor: json['cursor'] as String?,
        );
      case BlueskyQueryKind.likes:
        // Actor likes are public for most accounts; signed in the
        // call carries viewer state. A 403 as guest is the
        // sign-in wall, reported as such.
        try {
          final Map<String, dynamic> json = await _bluesky.get(
            'app.bsky.feed.getActorLikes',
            queryParameters: {...params, 'actor': translated.actor},
            publicFallback: true,
            cancelToken: cancelToken,
          );
          return (
            views: blueskyPostsFromFeed(json),
            cursor: json['cursor'] as String?,
          );
        } on BlueskyException catch (e) {
          if (e.statusCode == 403 && !_bluesky.hasSession) {
            throw const BlueskyGuestSearchException();
          }
          rethrow;
        }
      case BlueskyQueryKind.search:
        if (!_bluesky.hasSession) {
          // Prove the guest wall against the real endpoint (it
          // answers 403 unauthenticated today); if Bluesky ever
          // opens it, guests get results instead of the banner.
          try {
            final Map<String, dynamic> json = await _bluesky.get(
              'app.bsky.feed.searchPosts',
              queryParameters: {
                ...params,
                'q': translated.q,
                'sort': translated.sort,
              },
              cancelToken: cancelToken,
            );
            return (
              views: blueskyPostsFromSearch(json),
              cursor: json['cursor'] as String?,
            );
          } on BlueskyException catch (e) {
            if (e.statusCode == 403 || e.statusCode == 401) {
              throw const BlueskyGuestSearchException();
            }
            rethrow;
          }
        }
        final Map<String, dynamic> json = await _bluesky.get(
          'app.bsky.feed.searchPosts',
          queryParameters: {
            ...params,
            'q': translated.q,
            'sort': translated.sort,
          },
          authenticated: true,
          cancelToken: cancelToken,
        );
        return (
          views: blueskyPostsFromSearch(json),
          cursor: json['cursor'] as String?,
        );
      case BlueskyQueryKind.postId:
        throw StateError('postId is handled before the walk');
    }
  }

  Future<({List<BlueskyPostView> views, String? cursor})> _fetchBlueskyFeed(
    String feedUri,
    Map<String, dynamic> params, {
    CancelToken? cancelToken,
  }) async {
    final Logger logger = Logger('BlueskyFeed');
    try {
      final Map<String, dynamic> json = await _bluesky.get(
        'app.bsky.feed.getFeed',
        queryParameters: {...params, 'feed': feedUri},
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final List<BlueskyPostView> views = blueskyPostsFromFeed(json);
      logger.info(
        'BlueskyFeed leg outcome=ok guest=${!_bluesky.hasSession} '
        'feed=${feedUri.split('/').last} posts=${views.length}',
      );
      return (views: views, cursor: json['cursor'] as String?);
    } on BlueskyException catch (e) {
      logger.info(
        'BlueskyFeed leg outcome=error guest=${!_bluesky.hasSession} '
        'feed=${feedUri.split('/').last} status=${e.statusCode} '
        'error=${e.error}',
      );
      // §1147 (Okami 2026-12-28 12:26 CST, PC Bluesky
      // Anonymous Home «Failed to load posts»): Discover is
      // personalized and can refuse guests even on the
      // uncached AppView (§1147 guest retry in the API
      // client). Guest Home/Hot then falls back once to the
      // official non-personalized Hot Classic feed; a feed
      // the user picked never silently swaps, and signed-in
      // failures stay honest.
      if (_bluesky.hasSession ||
          feedUri != blueskyWhatsHotFeedUri ||
          (e.statusCode != 401 && e.statusCode != 403)) {
        rethrow;
      }
      final Map<String, dynamic> json = await _bluesky.get(
        'app.bsky.feed.getFeed',
        queryParameters: {...params, 'feed': blueskyHotClassicFeedUri},
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final List<BlueskyPostView> views = blueskyPostsFromFeed(json);
      logger.info(
        'BlueskyFeed leg outcome=hot-classic-fallback '
        'guest=true posts=${views.length}',
      );
      return (views: views, cursor: json['cursor'] as String?);
    }
  }

  /// A Bluesky post's thread (parents, the post, replies).
  Future<List<Post>> blueskyThread({
    required int id,
    CancelToken? cancelToken,
  }) async {
    if (!_isBluesky) {
      throw UnsupportedError('Threads are only available on Bluesky.');
    }
    final BlueskyPostRef? ref = blueskyPostRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That Bluesky post is not loaded yet. Open it from a feed '
        'or a search first.',
      );
    }
    final ({String uri, String? cid}) resolved = await _blueskyUriForRef(
      ref,
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> json = await _bluesky.get(
      'app.bsky.feed.getPostThread',
      queryParameters: {'uri': resolved.uri, 'depth': 10, 'parentHeight': 10},
      publicFallback: true,
      cancelToken: cancelToken,
    );
    final List<BlueskyPostView> views = blueskyThreadFromJson(json);
    _rememberBlueskyViews(views);
    return views.map((view) => view.post).toList();
  }

  /// A Bluesky post's thread as comment entries, for the
  /// detail page's COMMENTS button. Text-only replies carry
  /// no media, so they render as text only — never as the
  /// empty grid tiles of the old THREAD page.
  Future<List<ThreadCommentEntry>> blueskyThreadComments({
    required int id,
    CancelToken? cancelToken,
  }) async {
    if (!_isBluesky) {
      throw UnsupportedError('Threads are only available on Bluesky.');
    }
    final BlueskyPostRef? ref = blueskyPostRefForId(id);
    if (ref == null) {
      throw UnsupportedError(
        'That Bluesky post is not loaded yet. Open it from a feed '
        'or a search first.',
      );
    }
    final ({String uri, String? cid}) resolved = await _blueskyUriForRef(
      ref,
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> json = await _bluesky.get(
      'app.bsky.feed.getPostThread',
      queryParameters: {'uri': resolved.uri, 'depth': 10, 'parentHeight': 10},
      publicFallback: true,
      cancelToken: cancelToken,
    );
    _rememberBlueskyViews(blueskyThreadFromJson(json));
    return blueskyThreadCommentsFromJson(json);
  }

  /// Like/unlike through `com.atproto.repo.createRecord` /
  /// `deleteRecord` on the `app.bsky.feed.like` collection. The
  /// heart is the like; there is no separate favorite.
  Future<void> _blueskySetLike(int postId, {required bool like}) async {
    if (!_bluesky.hasSession) {
      throw const BlueskySessionExpiredException(
        'Bluesky likes need sign-in. Sign in with an app password '
        'to like posts; guest browsing still works.',
      );
    }
    final String did = blueskySession.session!.did;
    if (like) {
      final BlueskyPostView view = await _fetchBlueskyView(postId);
      if (view.likeUri != null) {
        _blueskyLikeUris[postId] = view.likeUri!;
        return;
      }
      final Map<String, dynamic> json = await _bluesky.post(
        'com.atproto.repo.createRecord',
        data: {
          'repo': did,
          'collection': 'app.bsky.feed.like',
          'record': {
            r'$type': 'app.bsky.feed.like',
            'subject': {'uri': view.uri, 'cid': view.cid},
            'createdAt': DateTime.now().toUtc().toIso8601String(),
          },
        },
      );
      final Object? uri = json['uri'];
      if (uri is String && uri.isNotEmpty) {
        _blueskyLikeUris[postId] = uri;
      }
      return;
    }
    String? likeUri = _blueskyLikeUris[postId];
    if (likeUri == null) {
      final BlueskyPostView view = await _fetchBlueskyView(postId);
      likeUri = view.likeUri;
    }
    if (likeUri == null) return;
    final String rkey = likeUri.split('/').last;
    await _bluesky.post(
      'com.atproto.repo.deleteRecord',
      data: {'repo': did, 'collection': 'app.bsky.feed.like', 'rkey': rkey},
    );
    _blueskyLikeUris.remove(postId);
  }

  // ----------------------------------------------------------------
  // SoFurry
  // ----------------------------------------------------------------

  /// One SoFurry submission detail (`GET /s/<id>.data`), merged
  /// onto the cached list post. A child id returns that extra
  /// content file of the same submission.
  Future<Post> _getSoFurry(int id, {CancelToken? cancelToken}) async {
    SoFurryPostRef? ref = soFurryPostRefForId(id);
    if (ref == null) {
      // Recover the submission id from a cached list post's
      // canonical source URL (the hash alone cannot invert).
      final Post? cached = _soFurryPosts[id];
      for (final String source in cached?.sources ?? const <String>[]) {
        final SoFurryLink? parsed = parseSoFurryLink(source);
        if (parsed?.submissionId != null) {
          ref = SoFurryPostRef(submissionId: parsed!.submissionId!);
          break;
        }
      }
    }
    if (ref == null) {
      throw UnsupportedError(
        'That SoFurry submission is not loaded yet. Open it '
        'from an author gallery, likes or a folder, or paste '
        'its sofurry.com link.',
      );
    }
    // Detail must see what the account sees: the PAT/OAuth
    // Bearer goes first (phone evidence 2026-12-07: a post
    // from a PAT-loaded author grid opened as guest and was
    // reported unavailable). A 200 payload without the
    // submission (Adult/private placeholder) retries as guest
    // before giving up, and the error then names the account
    // instead of asking for a PAT that is already there.
    Object? payload = await soFurryJsonGet(
      dio,
      '$soFurryBaseUrl/s/${ref.submissionId}.data',
      session: soFurrySession.session,
      websiteCookie: soFurryWebsiteCookie(identity.headers),
      cancelToken: cancelToken,
      preferSession: true,
      timeout: const Duration(seconds: 12),
    );
    if (soFurrySession.session != null &&
        soFurrySubmissionFromPayload(payload, submissionId: ref.submissionId) ==
            null) {
      final Object? guestPayload = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/s/${ref.submissionId}.data',
        cancelToken: cancelToken,
        timeout: const Duration(seconds: 12),
      );
      if (soFurrySubmissionFromPayload(
            guestPayload,
            submissionId: ref.submissionId,
          ) !=
          null) {
        payload = guestPayload;
      }
    }
    final Post? listPost = _soFurryPosts[soFurryPostId(ref.submissionId)];
    List<Post> posts;
    if (soFurrySubmissionFromPayload(payload, submissionId: ref.submissionId) !=
        null) {
      posts = soFurryPostsFromDetail(
        payload,
        submissionId: ref.submissionId,
        listPost: listPost,
        signedIn: soFurrySession.session != null,
      );
    } else {
      // The .data payload carried no submission even though
      // the grid showed it (phone evidence 2026-12-08): read
      // the submission page itself with the same PAT/OAuth
      // Bearer <redacted> (never mixed, never exposed) and parse its
      // embedded payload / OpenGraph merge. Its error
      // distinguishes Adult-gated from deleted/private.
      final Object? html = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/s/${ref.submissionId}',
        session: soFurrySession.session,
        websiteCookie: soFurryWebsiteCookie(identity.headers),
        cancelToken: cancelToken,
        preferSession: true,
        timeout: const Duration(seconds: 12),
      );
      posts = soFurryPostsFromDetailHtml(
        html?.toString() ?? '',
        submissionId: ref.submissionId,
        listPost: listPost,
        signedIn: soFurrySession.session != null,
      );
    }
    for (final Post post in posts) {
      _soFurryPosts[post.id] = post;
    }
    for (final Post post in posts) {
      if (post.id == id) return post;
    }
    throw const SoFurryException(
      'That SoFurry file is unavailable (the submission has '
      'fewer files now).',
    );
  }

  /// SoFurry search: empty query is the global home and plain
  /// words are global text search (browse/search JSON, PAT
  /// Bearer first when signed in); author gallery and folder
  /// go through `/api/profile`, likes through the real
  /// `/u/<handle>/likes` section (its `.data`/HTML surface,
  /// with `/api/profile?tab=likes` only as a web fallback),
  /// one submission through `id:`. Pagination is the site's
  /// 0-based `page=`, deduped across the walk.
  Future<List<Post>> _searchSoFurry({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final SoFurrySearchQuery translated = soFurrySearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == SoFurryQueryKind.post) {
      if (pageNumber > 1) return [];
      final int id = registerSoFurryPostRef(
        SoFurryPostRef(submissionId: translated.submissionId!),
      );
      return [await _getSoFurry(id, cancelToken: cancelToken)];
    }
    String? handle = translated.handle;
    if (handle == 'me') {
      handle = soFurrySession.session?.username ?? identity.username;
      if (handle == null) {
        throw const SoFurryException(
          'fav:me needs SoFurry sign-in. Sign in with a '
          'Personal Access Token in Edit account, or use '
          'fav:<handle>.',
        );
      }
    }
    if (translated.kind == SoFurryQueryKind.home ||
        translated.kind == SoFurryQueryKind.search) {
      final String key =
          'browse|${translated.text}|${translated.rating}|'
          '${translated.writingOnly}|${translated.sortBy}|'
          '${translated.categories.join(',')}';
      final Set<int> seen = _soFurrySeenIds.putIfAbsent(key, () => {});
      if (pageNumber <= 1) seen.clear();
      // Image covers artwork+photography and Web covers
      // threedee+games: read each site category server-side
      // and merge, deduped below by post id.
      final List<String?> categoryReads = translated.categories.isEmpty
          ? const [null]
          : translated.categories;
      final List<Post> merged = [];
      Object? categoryError;
      for (final String? category in categoryReads) {
        try {
          final parsed = await soFurryBrowsePage(
            dio,
            text: translated.text,
            page: pageNumber,
            sortBy: translated.sortBy,
            category: category,
            session: soFurrySession.session,
            websiteCookie: soFurryWebsiteCookie(identity.headers),
            cancelToken: cancelToken,
          );
          merged.addAll(parsed.posts);
        } on Object catch (error) {
          // One category route failing must not discard the
          // categories that answered (few tiles + Retry).
          categoryError = error;
        }
      }
      for (final Post post in merged) {
        _soFurryPosts[post.id] = post;
      }
      final List<Post> pagePosts = merged
          .where(
            (post) =>
                translated.rating == null ||
                post.rating.name == translated.rating,
          )
          .where((post) => !translated.writingOnly || post.ext == 'txt')
          .where((post) => seen.add(post.id))
          .toList();
      if (pagePosts.isEmpty && categoryError != null) {
        // A continuation page that fails (or only repeats
        // what is already shown) must not banner over the
        // results already on screen (Hot Web, 2026-12-09:
        // one tile + browse/search error). The first page
        // still reports the honest error.
        if (pageNumber > 1 && seen.isNotEmpty) return const [];
        throw categoryError;
      }
      return pagePosts;
    }
    if (translated.kind == SoFurryQueryKind.feed) {
      // §338 Post Updates: the signed-in feed of followed
      // artists. Website cookie only (never Bearer here);
      // without it the feed is personal and cannot load.
      final String? cookie = soFurryWebsiteCookie(identity.headers);
      if (cookie == null || cookie.isEmpty) {
        throw const SoFurryException(
          'SoFurry Post Updates needs the website session: '
          'sign in on SoFurry in Edit account (the PAT/OAuth '
          'token alone cannot read your feed).',
        );
      }
      final String key =
          'feed|${translated.rating}|'
          '${translated.writingOnly}|${translated.categories.join(',')}';
      final Set<int> seen = _soFurrySeenIds.putIfAbsent(key, () => {});
      if (pageNumber <= 1) seen.clear();
      final Object? payload = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/feed.data',
        queryParameters: {
          'tab': 'submissions',
          '_routes': 'features/feed/routes/feed',
          // Same 1-based page= the browse .data scroll uses
          // (HAR 2026-12-10/14); dedupe below keeps a repeat
          // page from painting twice if the route ignores it.
          if (pageNumber > 1) 'page': pageNumber,
        },
        session: soFurrySession.session,
        websiteCookie: cookie,
        cancelToken: cancelToken,
        preferSession: true,
      );
      final parsed = soFurryFeedPageFromJson(payload);
      if (!parsed.foundList) {
        throw const SoFurryException(
          'SoFurry feed did not answer with submissions; '
          'reconnect the website session in Edit account.',
        );
      }
      for (final Post post in parsed.posts) {
        _soFurryPosts[post.id] = post;
      }
      return parsed.posts
          .where(
            (post) =>
                translated.rating == null ||
                post.rating.name == translated.rating,
          )
          .where((post) => !translated.writingOnly || post.ext == 'txt')
          .where((post) => seen.add(post.id))
          .toList();
    }
    final String tab = switch (translated.kind) {
      SoFurryQueryKind.likes => 'likes',
      SoFurryQueryKind.folder => 'folder',
      _ => 'gallery',
    };
    final String key =
        '$tab|$handle|${translated.folderId}|${translated.rating}|'
        '${translated.writingOnly}|${translated.categories.join(',')}';
    final Set<int> seen = _soFurrySeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) seen.clear();
    // /api/profile is a sofurry.com web route (gallery-dl
    // pattern), not api.sofurry.com: the API subdomain 404s
    // it (Favorites evidence 2026-12-09). Website cookie
    // only here; PAT Bearer <redacted> on api.sofurry.com.
    Future<({List<Post> posts, bool hasNextPage, bool foundList})>
    profileTabPage() async {
      final Object? payload = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/api/profile',
        queryParameters: {
          'handle': handle,
          'tab': tab,
          if (translated.folderId != null) 'folder_id': translated.folderId,
          'page': pageNumber - 1,
          'per_page': 24,
        },
        session: soFurrySession.session,
        websiteCookie: soFurryWebsiteCookie(identity.headers),
        cancelToken: cancelToken,
      );
      return soFurryListPageFromJson(payload);
    }

    ({List<Post> posts, bool hasNextPage, bool foundList})? parsed;
    if (translated.kind == SoFurryQueryKind.likes && handle != null) {
      // Favorites is the user's likes section,
      // /u/<handle>/likes (Okami, 2026-12-09): read its
      // Remix `.data` surface first, then the section page
      // itself, and only then the /api/profile web fallback.
      // Cookie only on sofurry.com; never Bearer here.
      final String likesUrl = soFurryLikesUrl(handle);
      for (final String url in ['$likesUrl.data', likesUrl]) {
        try {
          final Object? payload = await soFurryJsonGet(
            dio,
            url,
            queryParameters: {
              'page': pageNumber,
              'per_page': 24,
              'max_rating': soFurryMaxRating(
                nsfwHidden: nsfwHiddenSwitch.value,
              ),
            },
            session: soFurrySession.session,
            websiteCookie: soFurryWebsiteCookie(identity.headers),
            cancelToken: cancelToken,
          );
          final candidate = payload is String
              ? soFurryListPageFromHtml(payload)
              : soFurryListPageFromJson(payload);
          if (candidate.foundList) {
            parsed = candidate;
            break;
          }
        } on SoFurryException {
          continue;
        }
      }
    }
    parsed ??= await profileTabPage();
    // The type chip on an author/likes/folder grid carries
    // its category locally (the profile route has no
    // category parameter): keep only posts the parser
    // classified as that kind, so a JPG cover never reads
    // as music/reading/web just because the chip is on.
    List<Post> profilePosts = parsed.posts;
    if (translated.categories.isNotEmpty) {
      final Set<GalleryContentType> wanted = {
        for (final String category in translated.categories)
          switch (category) {
            'video' => GalleryContentType.video,
            'music' => GalleryContentType.music,
            'writing' => GalleryContentType.reading,
            'threedee' || 'games' => GalleryContentType.web,
            _ => GalleryContentType.image,
          },
      };
      profilePosts = profilePosts
          .where((post) => wanted.contains(post.contentType))
          .toList();
    }
    for (final Post post in profilePosts) {
      _soFurryPosts[post.id] = post;
    }
    return profilePosts
        .where(
          (post) =>
              translated.rating == null ||
              post.rating.name == translated.rating,
        )
        .where((post) => !translated.writingOnly || post.ext == 'txt')
        .where((post) => seen.add(post.id))
        .toList();
  }

  // ----------------------------------------------------------------
  // F-List Gallery
  // ----------------------------------------------------------------

  /// Reads each distinct character profile once (cached
  /// per client, batches of 8) and attaches to list posts
  /// the kink tags that must hide them: user-blocked kinks
  /// (Okami 2026-12-12: blocking a kink tag did nothing)
  /// and prohibited sexual-minor kinks/apparent age (hard
  /// category, always on). List posts only carry the
  /// character name; kinks live on the profile. Only those
  /// tags are attached — detail chips keep their
  /// Fave/Yes/Maybe/No labels for the rest. A profile that
  /// fails leaves its posts unchanged (honest limit: the
  /// check runs again on the next client/refresh).
  Future<List<Post>> _fListEnrichKinks(
    List<Post> posts, {
    CancelToken? cancelToken,
  }) async {
    if (posts.isEmpty) return posts;
    final Set<String> profiles = {
      for (final Post post in posts)
        if (post.sources.isNotEmpty) post.sources.first,
    };
    await _fListLoadKinkProfiles(
      profiles,
      cancelToken: cancelToken,
      priority: true,
    );
    return [
      for (final Post post in posts)
        if (post.sources.isNotEmpty &&
            _fListKinkTagsCache[post.sources.first] != null)
          () {
            final entry = _fListKinkTagsCache[post.sources.first]!;
            // §101 (Okami 2026-12-12): attach the whole
            // profile detail — every kink, gender, sexuality
            // and the description — not only blocked/
            // prohibited kinks. The detail chips are how
            // Okami blocks or subscribes to a kink, so they
            // must ride on the post itself; the deferred
            // profile read only adds the Fave/Yes/Maybe/No
            // labels. A partial list post served as the
            // complete detail showed only Artist/Character.
            final List<String> attach = [
              ...entry.kinkTags,
              ...entry.prohibitedTags,
            ];
            final String gender = customHostNormalizeTag(entry.gender);
            final String sexuality = customHostNormalizeTag(entry.sexuality);
            if (attach.isEmpty &&
                gender.isEmpty &&
                sexuality.isEmpty &&
                entry.description.isEmpty) {
              return post;
            }
            List<String> merged(String category, List<String> add) {
              final Set<String> seen = {...?post.tags[category]};
              return [
                ...seen,
                for (final String tag in add)
                  if (seen.add(tag)) tag,
              ];
            }

            return post.copyWith(
              description:
                  (post.description.trim().isEmpty ||
                          post.description.trim().endsWith('profile image')) &&
                      entry.description.isNotEmpty
                  ? entry.description
                  : post.description,
              tags: {
                ...post.tags,
                if (attach.isNotEmpty) 'general': merged('general', attach),
                if (gender.isNotEmpty) 'gender': merged('gender', [gender]),
                if (sexuality.isNotEmpty)
                  'sexuality': merged('sexuality', [sexuality]),
              },
            );
          }()
        else
          post,
    ];
  }

  /// Distinct character profiles verified before one
  /// list page returns (§104). A Favorites page is 50
  /// bookmarked characters and Home is 50 browser thumbs;
  /// awaiting every profile made the skeleton sit for
  /// seven sequential batches of 8. One chunk is one
  /// bounded-concurrency wave; the rest of the raw page
  /// verifies in the background while Okami looks at the
  /// first chunk, and no thumbnail paints unverified —
  /// the §85 check still runs before a post is returned.
  // §138: 12 concurrent full-profile downloads + parses
  // saturated the phone; one wave was 6. §1373: even 6
  // full /c/ pages at once (plus the queue behind them)
  // met 429s in a burst; one wave is 3, and a 429 arms
  // fListProfileGate so the queue stops instead of
  // prolonging the limit.
  static const int _fListVerifyChunkProfiles = 3;

  /// §131: profiles verified before the first paint. A
  /// phone grid shows ~6 tiles, so awaiting 12 full
  /// profile pages doubled the first-paint wait for tiles
  /// below the fold; the rest verify in the background.
  static const int _fListFirstChunkProfiles = 6;

  /// Splits [posts] into the first chunk (posts of the
  /// first [_fListVerifyChunkProfiles] distinct character
  /// profiles, in order) and the pending rest.
  ({List<Post> chunk, List<Post> rest}) _fListChunkPosts(List<Post> posts) {
    final Set<String> profiles = {};
    final List<Post> chunk = [];
    final List<Post> rest = [];
    for (final Post post in posts) {
      final String? profile = post.sources.firstOrNull;
      if (profile == null || profiles.contains(profile)) {
        (rest.isEmpty ? chunk : rest).add(post);
      } else if (profiles.length < _fListFirstChunkProfiles) {
        profiles.add(profile);
        chunk.add(post);
      } else {
        rest.add(post);
      }
    }
    return (chunk: chunk, rest: rest);
  }

  /// Enriches [chunk] now and starts verifying [rest]'s
  /// profiles in the background (§104), so the next page
  /// call usually finds them already cached. Background
  /// reads are cache fills: no cancel token, bounded by
  /// the raw page, and a failure just leaves that
  /// character to retry on its page/detail (§101).
  Future<List<Post>> _fListEnrichChunk(
    List<Post> chunk,
    List<Post> rest, {
    CancelToken? cancelToken,
  }) async {
    // Chunk first: its profiles take the bounded read
    // slots before the background rest queues behind
    // them, or the first paint waits on the background.
    final Future<List<Post>> enriched = _fListEnrichKinks(
      chunk,
      cancelToken: cancelToken,
    );
    if (rest.isNotEmpty) {
      unawaited(
        _fListLoadKinkProfiles({
          for (final Post post in rest)
            if (post.sources.isNotEmpty) post.sources.first,
        }),
      );
    }
    return enriched;
  }

  /// Fills [_fListKinkTagsCache] for [profiles] not yet
  /// read, with a bounded worker pool instead of
  /// sequential batches (§104: a batch barrier made the
  /// slowest profile of each 8 delay the next 8).
  /// Prohibited tags are the accepted (Fave/Yes/Maybe)
  /// minor-signal kinks, or the `underage` marker when
  /// only the apparent age is under 18. Reads are shared
  /// cache fills, so [cancelToken] is not forwarded: one
  /// surface closing must not cancel another surface's
  /// verification of the same character.
  Future<void> _fListLoadKinkProfiles(
    Set<String> profiles, {
    CancelToken? cancelToken,
    bool priority = false,
  }) async {
    await _fListLoadPersistedCache();
    // §1373: during the 429 backoff no new profile read
    // starts (loads already in flight are still awaited
    // below); cached profiles keep serving.
    final List<String> queue = fListProfileGate.rateLimited
        ? const []
        : [
            for (final String profile in profiles)
              if (!_fListKinkTagsCache.containsKey(profile) &&
                  !_fListKinkProfileLoads.containsKey(profile))
                profile,
          ];
    Future<void> loadOne(String profile) async {
      if (_fListProfileReadsInFlight >= _fListVerifyChunkProfiles) {
        final Completer<void> waiter = Completer<void>();
        // §131: a first-paint chunk jumps ahead of
        // background verification queued by an earlier
        // page/surface, or it waits on ~38 profiles it
        // does not show.
        if (priority) {
          final int at = _fListProfileReadWaiters.indexWhere(
            (entry) => !entry.priority,
          );
          _fListProfileReadWaiters.insert(
            at < 0 ? _fListProfileReadWaiters.length : at,
            (waiter: waiter, priority: true),
          );
        } else {
          _fListProfileReadWaiters.add((waiter: waiter, priority: false));
        }
        await waiter.future;
      } else {
        _fListProfileReadsInFlight++;
      }
      try {
        // §1373: checked after acquiring the slot too —
        // a profile queued before the 429 must not start
        // once a slot frees during the backoff.
        if (fListProfileGate.rateLimited) return;
        final Response<dynamic> response = await dio.get<dynamic>(
          profile,
          options: Options(
            responseType: ResponseType.plain,
            headers: _fListHeaders(profile),
          ),
        );
        // §138: profile HTML parse off the UI isolate —
        // a wave of large profiles parsing on the main
        // thread froze taps/scroll in Gallery.
        final enrichment = await compute(
          fListProfileEnrichmentFromHtml,
          '${response.data ?? ''}',
        );
        final bool prohibited = fListProfileIsProhibited(
          kinkTags: enrichment.acceptedKinkTags,
          apparentAge: enrichment.apparentAge,
        );
        final List<String> prohibitedTags = [
          for (final String tag in enrichment.acceptedKinkTags)
            if (hasMinorSignal(tag)) tag,
        ];
        _fListKinkCacheStamps[profile] = DateTime.now().millisecondsSinceEpoch;
        _fListSchedulePersistCache();
        _fListKinkTagsCache[profile] = (
          kinkTags: enrichment.kinkTags,
          prohibitedTags: prohibited
              ? (prohibitedTags.isEmpty ? const ['underage'] : prohibitedTags)
              : const [],
          gender: enrichment.gender,
          sexuality: enrichment.sexuality,
          description: enrichment.description,
        );
      } on Object catch (error) {
        // §1373: a 429 arms the shared backoff; queued
        // and later profile reads stop instead of each
        // re-asking /c/ and prolonging the limit. Cached
        // profiles keep serving; session untouched.
        if (error is DioException && error.response?.statusCode == 429) {
          final bool armed = fListProfileGate.noteRateLimited(
            retryAfter: fListRetryAfter(
              error.response?.headers.value('retry-after'),
            ),
          );
          if (armed) {
            _fListLogger.info('FListProfile leg', {
              'outcome': 'rate-limited-backoff',
            });
          }
        }
        // A failed profile read must not poison the
        // cache for the whole client generation: the
        // post stays unenriched this page, but the
        // next page/detail retries (§101) — after the
        // §1373 backoff when rate-limited.
        _fListKinkTagsCache.remove(profile);
      } finally {
        if (_fListProfileReadWaiters.isNotEmpty) {
          _fListProfileReadWaiters.removeAt(0).waiter.complete();
        } else {
          _fListProfileReadsInFlight--;
        }
      }
    }

    for (final String profile in queue) {
      _fListKinkProfileLoads[profile] = loadOne(profile).whenComplete(() {
        _fListKinkProfileLoads.remove(profile);
      });
    }
    // One wave of the chunk at a time per caller; loads
    // started by other surfaces are awaited, not repeated.
    // §1373 (Okami log: Null check operator in
    // _fListLoadKinkProfiles): capture the futures
    // themselves, never re-index the map after an await
    // — a fast 429 completes and its whenComplete
    // removes the entry before a later batch re-indexes
    // the map with a null-check.
    final List<Future<void>> wanted = [
      for (final String profile in profiles)
        if (_fListKinkProfileLoads[profile] case final Future<void> load) load,
    ];
    for (int i = 0; i < wanted.length; i += _fListVerifyChunkProfiles) {
      await Future.wait(wanted.skip(i).take(_fListVerifyChunkProfiles));
    }
  }

  /// Whether an F-List character profile is prohibited
  /// sexual-minor content (cached profile read).
  Future<bool> _fListProfileProhibited(
    String profileUrl, {
    CancelToken? cancelToken,
  }) async {
    await _fListLoadKinkProfiles({profileUrl}, cancelToken: cancelToken);
    return (_fListKinkTagsCache[profileUrl]?.prohibitedTags ?? const [])
        .isNotEmpty;
  }

  /// §661 MangaDex guest: manga search, pool chapters
  /// (`pool:<id>` in the chosen language) and single
  /// synthetic ids. Preferred language follows the app
  /// locale; `lang:<code>` overrides per search.
  Future<void> _mangaDexSetFollow(int postId, {required bool follow}) async {
    final MangaDexRef? ref = mangaDexRefForId(postId);
    final String? mangaId =
        ref?.mangaId ?? (ref?.kind == 'manga' ? ref?.id : null);
    if (mangaId == null)
      throw UnsupportedError(
        'Open that manga from MangaDex search first to follow it.',
      );
    try {
      await mangaDexSetFollow(
        dio,
        mangaId: mangaId,
        follow: follow,
        bearerToken: mangaDexBearerToken(identity.headers),
      );
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchMangaDex({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    // §1386: followed pool refs survive restarts.
    await hydrateMangaDexRefs();
    final int pageNumber = page ?? 1;
    final MangaDexSearchQuery translated = mangaDexSearchQuery(
      query?['tags'] ?? '',
    );
    try {
      final List<Post> posts;
      if (translated.follows) {
        posts = await mangaDexFollowsPage(
          dio,
          bearerToken: mangaDexBearerToken(identity.headers),
          preferredLanguage: mangaDexPreferred,
          page: pageNumber,
          limit: (limit ?? 30).clamp(1, 60),
          cancelToken: cancelToken,
        );
      } else if (translated.postId != null) {
        posts = pageNumber > 1
            ? const []
            : [
                await mangaDexSubmission(
                  dio,
                  translated.postId!,
                  preferredLanguage: mangaDexPreferred,
                  cancelToken: cancelToken,
                ),
              ];
      } else if (translated.poolRef != null) {
        final int? poolId = int.tryParse(translated.poolRef!);
        final MangaDexRef? ref = poolId == null
            ? null
            : mangaDexRefForId(poolId);
        if (ref == null || ref.mangaId == null) {
          throw const MangaDexException(
            'That MangaDex pool is not loaded yet. Open it '
            'from a Gallery search or the Pools page first.',
          );
        }
        if (pageNumber > 1) return const [];
        // §703: pool:<chapterPool> reads the chapter's
        // pages; pool:<mangaPool> lists every chapter of
        // every volume (the folder page groups them).
        // §735: the chapter pool resolves its pages as
        // one bundle, never by loading every chapter of
        // the manga and then each page on its own.
        if (ref.kind == 'chapterPool' && ref.chapterId != null) {
          posts = await mangaDexChapterPages(
            dio,
            ref.chapterId!,
            preferredLanguage: mangaDexPreferred,
            cancelToken: cancelToken,
          );
        } else {
          final Map<String, dynamic> manga = await mangaDexManga(
            dio,
            ref.mangaId!,
            cancelToken: cancelToken,
          );
          posts = await mangaDexChapters(
            dio,
            manga: manga,
            language: translated.language ?? ref.language ?? mangaDexPreferred,
            preferredLanguage: mangaDexPreferred,
            cancelToken: cancelToken,
          );
        }
      } else {
        posts = await mangaDexSearchPage(
          dio,
          query: translated,
          preferredLanguage: mangaDexPreferred,
          page: pageNumber,
          limit: (limit ?? 30).clamp(1, 60),
          cancelToken: cancelToken,
        );
      }
      return [
        for (final Post post in posts)
          if (!postIsProhibited(
            host: identity.host,
            post: post,
            headers: identity.headers,
          ))
            post,
      ];
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §694 ToonKotsu read headers: non-browser agent
  /// (a browser-like agent over a non-browser TLS stack
  /// trips Cloudflare, public plugin documentation);
  /// the optional website session cookie rides only to
  /// toonkotsu.com, never elsewhere.
  Map<String, String> get _toonkotsuHeaders {
    // §926: whatever case the session header key was
    // saved with — reading only 'cookie' sent guest
    // reads (403 bot check) with a session saved.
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
    Map<String, String>? extraHeaders,
  }) async {
    // §838 (Okami 2026-12-21 08:45 CST: «Latest
    // answered without titles» on §837): a 200 whose
    // body lacks the RSC payload is a challenge/shell
    // page, not an empty listing — it must fall
    // through to the document retry and the WebView
    // instead of painting the empty error. A rendered
    // document whose cards are in the DOM (§838 DOM
    // parser) is usable even without the flight data.
    bool usable(Response response) {
      if (!rsc || rscMarker == null) return true;
      final String body = '${response.data ?? ''}';
      return toonkotsuRscPayloadPresent(body, rscMarker) ||
          body.contains('/manga/');
    }

    // §885 (Okami 2026-12-21 18:16 CST: «Toonkotsu
    // aun no carga», Home skeleton forever): no
    // attempt here was time-bounded, so one hung
    // request (or WebView pass below) left Latest
    // loading indefinitely instead of falling
    // through to the next route / honest error.
    // Every attempt now times out.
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
              ...?extraHeaders,
              // §715 Latest server component payload.
              if (rsc && !documentShape) 'Accept': 'text/x-component',
              if (rsc && !documentShape) 'RSC': '1',
            },
            responseType: rsc ? ResponseType.plain : null,
          ),
          cancelToken: cancelToken,
        )
        .timeout(const Duration(seconds: 12));
    int? refusalStatus;
    // §1336: route already known Dio-walled — skip
    // both plain attempts, hidden leg only.
    final DateTime? walledAt = _toonkotsuDioWalledAt['$rsc:$path'];
    final bool dioWalled =
        walledAt != null &&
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
      // §885: bounded attempt; honest error below.
      refusalStatus = null;
    } on _ToonkotsuDioWalled {
      refusalStatus = 403;
    }
    {
      final int? status = refusalStatus;
      // §737 guest bot check (Okami 2026-12-19 20:34
      // CST): one honest retry before failing. A stale
      // stored cookie can trip the check, so retry
      // without it; a bare guest retry carries the
      // site Referer the HAR browser requests had.
      // With a saved session (§736) the cookie rides
      // first and only drops on refusal.
      if (status == 401 || status == 403) {
        final Map<String, String> headers = Map.of(_toonkotsuHeaders)
          ..remove(HttpHeaders.cookieHeader);
        // §837 (Okami 2026-12-20 22:36 CST: «Toonkotsu
        // aun no funciona», log /latest 403 twice): with
        // a saved session the retry dropped the cookie
        // but added no Referer and kept the RSC shape
        // the bot check refuses. The retry is always
        // the browser document shape — Referer plus
        // text/html for RSC pages (the flight payload
        // rides in the document, §823 unescapes it),
        // */* for JSON endpoints.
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
        } on DioException catch (retryError) {
          if (CancelToken.isCancel(retryError)) rethrow;
          retryStatus = retryError.response?.statusCode;
        } on TimeoutException {
          retryStatus = null;
        } on _ToonkotsuDioWalled {
          retryStatus = 403;
        }
        // §1336: both plain shapes refused — remember
        // the wall so the next load skips Dio here.
        if (retryStatus == 401 || retryStatus == 403) {
          _toonkotsuDioWalledAt['$rsc:$path'] = DateTime.now();
        }
        {
          // §811 (Okami 2026-12-20 14:11 CST: Home bot
          // check guest again): plain HTTP is walled
          // even after the §737 retry — read through
          // the hidden WebView, a real browser with
          // the live session (FurAffinity pattern).
          // RSC pages via the document reader, JSON
          // endpoints via the in-page XHR fetcher.
          final Response? viaWebView = await _toonkotsuViaWebView(
            path,
            queryParameters: queryParameters,
            rsc: rsc,
            rscMarker: rscMarker,
          );
          // §925: name the leg in the exported log
          // (info, §924) — path/status/session only,
          // never cookie values.
          _toonkotsuLogger.info('ToonKotsuRead leg', {
            'path': path,
            'leg': 'hidden-webview',
            'outcome': viaWebView != null ? 'ok' : 'refused',
            'hasSession': hasCustomHostSession(identity.headers),
            if (retryStatus != null) 'dioStatus': retryStatus,
          });
          if (viaWebView != null) return viaWebView;
          throw UnsupportedError(
            toonkotsuErrorMessage(
              retryStatus,
              hasSession: hasCustomHostSession(identity.headers),
            ),
          );
        }
      }
      throw UnsupportedError(
        toonkotsuErrorMessage(
          status,
          hasSession: hasCustomHostSession(identity.headers),
        ),
      );
    }
  }

  /// §811: ToonKotsu read through the hidden WebView
  /// when Cloudflare walls plain HTTP. Null when no
  /// reader is mounted or the page is still the
  /// challenge interstitial.
  Future<Response?> _toonkotsuViaWebView(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool rsc = false,
    String? rscMarker,
  }) async {
    final DateTime? refusedAt = _toonkotsuWebViewRefusedAt[rsc];
    if (refusedAt != null &&
        DateTime.now().difference(refusedAt) < const Duration(minutes: 3)) {
      _toonkotsuLogger.info('ToonKotsuRead leg', {
        'path': path,
        'leg': 'hidden-webview',
        'outcome': 'skipped-recent-refusal',
        'hasSession': hasCustomHostSession(identity.headers),
      });
      return null;
    }
    final Uri uri = Uri.parse('$toonkotsuBaseUrl$path').replace(
      queryParameters: queryParameters?.map(
        (key, value) => MapEntry(key, '$value'),
      ),
    );
    // §837: two passes. The read script starts on the
    // Cloudflare challenge page and dies when the
    // solved challenge reloads the page under it, so
    // the first pass can return the interstitial (or
    // time out); the second rides the now-live
    // clearance in the hidden browser.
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
          // §838: a pass without the payload (and
          // without rendered cards) is the shell/
          // challenge, never the listing — take the
          // second pass on the live clearance.
          if (html.trim().isEmpty ||
              (rscMarker != null &&
                  !toonkotsuRscPayloadPresent(html, rscMarker) &&
                  !html.contains('/manga/')) ||
              (lower.contains('just a moment') &&
                  !lower.contains('"first"') &&
                  !lower.contains(r'\"first\"'))) {
            continue;
          }
          // §983: a solved leg means clearance is
          // live — forget both cooldowns.
          _toonkotsuWebViewRefusedAt.clear();
          return Response(
            requestOptions: RequestOptions(path: uri.toString()),
            // §823: the flight payload inside the document
            // script is JSON-escaped (\"first\":[...]);
            // unescape it or the RSC parser finds no rows
            // and Home paints empty tiles.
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
        final Object? data = jsonDecode(text);
        _toonkotsuWebViewRefusedAt.clear();
        return Response(
          requestOptions: RequestOptions(path: uri.toString()),
          data: data,
          statusCode: 200,
        );
      } on Object {
        continue;
      }
    }
    _toonkotsuWebViewRefusedAt[rsc] = DateTime.now();
    return null;
  }

  /// §846 (HAR toonkotsu-home, Okami 2026-12-21
  /// 12:31 CST): one `/api/latest?page=N` answer —
  /// the route the Latest page itself calls (100
  /// titles a page, `Accept: */*`, Referer
  /// `/latest`), instead of scraping the RSC payload
  /// of a document that answered 503 in the capture.
  /// Cached for a minute per client so app pages
  /// slice one answer; a failed page is never cached.
  Future<List<Post>> _toonkotsuLatestApiPage(
    int apiPage, {
    CancelToken? cancelToken,
  }) async {
    final ({DateTime at, List<Post> posts})? cached =
        _toonkotsuLatestApiCache[apiPage];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 1)) {
      return cached.posts;
    }
    final Response response = await _toonkotsuGet(
      '/api/latest',
      queryParameters: {'page': apiPage},
      cancelToken: cancelToken,
      extraHeaders: const {
        'Accept': '*/*',
        'Referer': '$toonkotsuBaseUrl/latest',
      },
    );
    final List<Post> posts = toonkotsuLatestApiPosts(response.data);
    if (posts.isNotEmpty) {
      _toonkotsuLatestApiCache[apiPage] = (at: DateTime.now(), posts: posts);
    }
    return posts;
  }

  /// §846: the app page [start]..[start]+[size] of
  /// Latest, walking `/api/latest` pages until enough
  /// visible/matching titles are collected (the API
  /// page is 100 titles, the app page at most 60, so
  /// no title is skipped or repeated between app
  /// pages). An empty API page ends the walk.
  Future<({List<Post> posts, int collected})> _toonkotsuLatestApiSlice({
    required int start,
    required int size,
    required ToonkotsuQuery parsed,
    CancelToken? cancelToken,
  }) async {
    final List<Post> collected = [];
    final Set<int> seen = {};
    // §885: bounded walk — duplicate/filtered pages
    // must not page forever behind the skeleton.
    for (
      int apiPage = 1;
      collected.length < start + size && apiPage <= 20;
      apiPage++
    ) {
      final List<Post> raw;
      try {
        raw = await _toonkotsuLatestApiPage(apiPage, cancelToken: cancelToken);
      } on Object catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) {
          rethrow;
        }
        if (collected.length <= start) rethrow;
        break;
      }
      if (raw.isEmpty) break;
      for (final Post post in raw) {
        if (seen.add(post.id) &&
            _toonkotsuVisible(post) &&
            toonkotsuPostMatches(parsed, post)) {
          collected.add(post);
        }
      }
    }
    if (start >= collected.length) {
      return (posts: const <Post>[], collected: collected.length);
    }
    return (
      posts: collected.sublist(
        start,
        (start + size).clamp(0, collected.length),
      ),
      collected: collected.length,
    );
  }

  /// §716 Categories columns from the site taxonomy
  /// (`GET /api/tags`, genre + theme groups).
  Future<List<ToonkotsuCategory>> toonkotsuCategories() async {
    final Response response = await _toonkotsuGet('/api/tags');
    final List<ToonkotsuCategory> categories = parseToonkotsuCategories(
      response.data,
    );
    if (categories.isEmpty) {
      throw UnsupportedError(
        'ToonKotsu answered without its genre and theme '
        'list. Try again in a moment.',
      );
    }
    return categories;
  }

  /// §717 category covers seeded from one Latest
  /// answer: the most recent manga of each category
  /// present there lends its cover. A Latest failure
  /// seeds nothing; rows then resolve one by one.
  Future<Map<String, ToonkotsuCategoryCover>> toonkotsuLatestCategoryCovers(
    List<ToonkotsuCategory> categories,
  ) async {
    try {
      // §846: seed from the same `/api/latest` answer
      // Home reads (HAR toonkotsu-home), not the RSC
      // document; the RSC payload is the fallback.
      List<Post> raw = const [];
      try {
        raw = await _toonkotsuLatestApiPage(1);
      } on Object {
        raw = const [];
      }
      if (raw.isEmpty) {
        final Response response = await _toonkotsuGet(
          '/latest',
          rsc: true,
          rscMarker: '"first":[',
        );
        raw = toonkotsuLatestPosts('${response.data ?? ''}');
      }
      final List<Post> posts = [
        for (final Post post in raw)
          if (_toonkotsuVisible(post)) post,
      ];
      for (final Post post in posts) {
        registerToonkotsuKnownPost(post);
      }
      return toonkotsuCategoryCoversFromPosts(posts, categories);
    } on Object catch (_) {
      return const {};
    }
  }

  /// §717 one category's cover, from the most recent
  /// manga of that category in its browse answer
  /// (`/browse?tags=<Name>`; the browse order itself
  /// is follows, so recency is read from `updatedAt`).
  Future<ToonkotsuCategoryCover?> toonkotsuCategoryCover(
    ToonkotsuCategory category,
  ) async {
    final Response response = await _toonkotsuGet(
      '/browse',
      queryParameters: {'tags': category.name},
      rsc: true,
      rscMarker: '"items":[',
    );
    final ToonkotsuQuery parsed = toonkotsuParseQuery(category.query);
    final List<Post> posts = [
      for (final Post post in toonkotsuBrowsePosts('${response.data ?? ''}'))
        if (_toonkotsuVisible(post) && toonkotsuPostMatches(parsed, post)) post,
    ];
    for (final Post post in posts) {
      registerToonkotsuKnownPost(post);
    }
    return toonkotsuCoverOf(toonkotsuMostRecentCoverPost(posts));
  }

  /// §718 MangaDex Categories: Genres, Themes,
  /// Formats and the extra Content column, from the
  /// public taxonomy. Guest, no session needed.
  Future<List<MangaDexCategory>> mangaDexCategoryList() async {
    try {
      return await mangaDexCategories(dio);
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §718 one MangaDex category's cover, from the
  /// most recent manga of that category (§717 rule).
  Future<MangaDexCategoryCover?> mangaDexCategoryCover(
    MangaDexCategory category,
  ) async {
    try {
      final List<Post> posts = await mangaDexCategoryRecentPosts(
        dio,
        category: category,
        preferredLanguage: mangaDexPreferred,
      );
      return mangaDexCategoryCoverFromPosts([
        for (final Post post in posts)
          if (!postIsProhibited(
                host: identity.host,
                post: post,
                headers: identity.headers,
              ) &&
              !(nsfwHiddenSwitch.value && post.rating == Rating.e))
            post,
      ]);
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §719 Random: one manga at random like
  /// mangadex.org/title/random. A prohibited or
  /// (NSFW hidden) explicit draw is re-rolled, never
  /// painted; bounded so it ends in an honest error.
  Future<Post> mangaDexRandom() async {
    try {
      for (int attempt = 0; attempt < 5; attempt++) {
        final Post post = await mangaDexRandomPost(
          dio,
          preferredLanguage: mangaDexPreferred,
          nsfwHidden: nsfwHiddenSwitch.value,
        );
        if (postIsProhibited(
              host: identity.host,
              post: post,
              headers: identity.headers,
            ) ||
            (nsfwHiddenSwitch.value && post.rating == Rating.e)) {
          continue;
        }
        return post;
      }
      throw UnsupportedError(
        'Random kept drawing manga hidden by your '
        'filters. Try again.',
      );
    } on MangaDexException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §722: ToonKotsu Random is its own /random route
  /// (Okami 2026-12-19): one manga at random, like
  /// MangaDex, never a shuffled grid.
  Future<Post> toonkotsuRandom() async {
    final Response response = await _toonkotsuGet('/random');
    final String body = '${response.data ?? ''}';
    final String landed = response.realUri.path;
    final String? code =
        RegExp(r'/manga/([A-Za-z0-9_-]+)').firstMatch(landed)?.group(1) ??
        RegExp(r'/manga/([A-Za-z0-9_-]+)').firstMatch(body)?.group(1);
    if (code == null) {
      throw UnsupportedError(
        'ToonKotsu /random answered without a manga. '
        'Try again, or sign in with a website session.',
      );
    }
    registerToonkotsuRef(
      toonkotsuMangaPostId(code),
      ToonkotsuRef(kind: 'manga', code: code),
    );
    final Post post = await _getToonkotsu(toonkotsuMangaPostId(code));
    if (!_toonkotsuVisible(post)) {
      throw UnsupportedError(
        'Random drew a manga hidden by your filters. '
        'Draw another.',
      );
    }
    return post;
  }

  /// §722/§858/§863: source History. ToonKotsu and
  /// MangaDex both keep website history in that
  /// browser (HARs), so both read what was read in
  /// this app. MangaDex
  /// History is local chapter UUIDs resolved through
  /// the API (HAR mangadex-history: the website keeps
  /// them in that browser; no account request carries
  /// the history), so guest and Signed in both read
  /// the chapters read in this app, newest first, and
  /// browser history is never claimed to sync.
  Future<List<Post>> mangaHistory() async {
    final bool dex = isMangaDexHost(identity.host);
    if (!dex && !_isToonkotsu) {
      throw UnsupportedError('This source has no History section of its own.');
    }
    if (dex) {
      final List<String> chapterIds = await mangaDexHistoryChapterIds();
      if (chapterIds.isEmpty) {
        throw UnsupportedError(
          'No MangaDex history yet in FluffyHoofs. '
          'Open a chapter and it will appear here, '
          'newest first. MangaDex keeps website '
          'history in that browser, so history from '
          'your desktop browser does not sync to the '
          'account or to this app.',
        );
      }
      try {
        final List<Post> posts = await mangaDexHistoryPosts(
          dio,
          chapterIds: chapterIds,
          preferredLanguage: mangaDexPreferred,
          bearerToken: await mangaDexResolveBearerToken(dio, identity.headers),
        );
        final List<Post> visible = [
          for (final Post post in posts)
            if (_toonkotsuVisible(post)) post,
        ];
        if (visible.isEmpty) {
          throw UnsupportedError(
            'Your MangaDex history chapters could not '
            'be shown (removed on MangaDex, or hidden '
            'by your filters). Reading another chapter '
            'adds it here.',
          );
        }
        return visible;
      } on MangaDexException catch (e) {
        throw UnsupportedError(e.message);
      }
    }
    // §863 (HAR toonkotsu-history): /history is a
    // client shell; history codes live in that
    // browser and resolve via /manga/<code> +
    // /api/facts. Mirror it with the codes read in
    // this app, newest first; never claim the
    // desktop browser history syncs.
    final List<String> codes = await toonkotsuHistoryCodes();
    if (codes.isEmpty) {
      throw UnsupportedError(
        'No ToonKotsu history yet in FluffyHoofs. '
        'Open a chapter and its manga will appear '
        'here, newest first. ToonKotsu keeps website '
        'history in that browser, so history from '
        'your desktop browser does not sync to the '
        'account or to this app.',
      );
    }
    final List<Post> posts = [];
    for (final String code in codes) {
      registerToonkotsuRef(
        toonkotsuMangaPostId(code),
        ToonkotsuRef(kind: 'manga', code: code),
      );
      try {
        final Post post = await _getToonkotsu(toonkotsuMangaPostId(code));
        if (_toonkotsuVisible(post)) posts.add(post);
      } on Object {
        continue;
      }
      if (posts.length >= 30) break;
    }
    if (posts.isEmpty) {
      throw UnsupportedError(
        'Your ToonKotsu history manga could not be '
        'shown (removed on ToonKotsu, or hidden by '
        'your filters). Reading another chapter adds '
        'it here.',
      );
    }
    return posts;
  }

  bool _toonkotsuVisible(Post post) =>
      !postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      ) &&
      !(nsfwHiddenSwitch.value && post.rating == Rating.e);

  /// §694 one series with its chapters in reading order.
  Future<({Post manga, List<Post> chapters})> _toonkotsuSeries(
    String code, {
    CancelToken? cancelToken,
  }) async {
    // §720 (Okami: "ToonKotsu no leer pool"): the pool
    // is the manga page's own chapter list. The
    // plugin-docs series route is tried first; when it
    // errors or answers without chapters, the manga
    // page RSC (HAR toonkotsu-open-manga) is the pool.
    Object? seriesError;
    try {
      final Response response = await _toonkotsuGet(
        '/cdn/v1/series/${Uri.encodeComponent(code)}',
        cancelToken: cancelToken,
      );
      final parts = toonkotsuSeriesParts(response.data);
      final Map<String, dynamic> row = {
        ...parts.series,
        if (parts.series['code'] == null && parts.series['hid'] == null)
          'code': code,
      };
      final Post? manga = toonkotsuPostFromSeries(row);
      if (manga != null && parts.chapters.isNotEmpty) {
        registerToonkotsuKnownPost(manga);
        return (
          manga: manga,
          chapters: toonkotsuChapterPosts(
            parts.chapters,
            manga: manga,
            code: code,
          ),
        );
      }
    } on Object catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      seriesError = error;
    }
    final Response page = await _toonkotsuGet(
      '/manga/${Uri.encodeComponent(code)}',
      cancelToken: cancelToken,
      rsc: true,
      rscMarker: '"chapters":',
    );
    final List<Map<String, dynamic>> rows = toonkotsuRscChapterRows(
      '${page.data ?? ''}',
    );
    final ToonkotsuRef? ref = toonkotsuRefForId(toonkotsuPoolId(code));
    final Post? manga = toonkotsuPostFromSeries({
      'code': code,
      'title': ref?.title ?? code,
      if (ref?.cover != null) 'cover': ref!.cover,
      if (ref?.author != null) 'authors': [ref!.author],
    });
    if (manga == null || rows.isEmpty) {
      throw UnsupportedError(
        seriesError?.toString() ??
            'ToonKotsu answered the manga without its '
                'chapters. Try again in a moment.',
      );
    }
    registerToonkotsuKnownPost(manga);
    return (
      manga: manga,
      chapters: toonkotsuChapterPosts(rows, manga: manga, code: code),
    );
  }

  /// §694 ToonKotsu search: title search over the JSON
  /// API, pool chapters (`pool:<id>`), single synthetic
  /// ids; local author/tag/rating/exclusion filters and
  /// NSFW-off explicit drop, prohibited filter on top.
  /// §994 nhentai search: Home recent, Hot popular,
  /// site search syntax; pool:<id> lists its pages.
  Future<List<Post>> _searchNhentai({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // §1014: Favourites = account favourites (HAR
    // `GET /api/v2/favorites`), session only.
    if (tags.trim() == 'fav:me' || tags.trim() == 'favorites') {
      try {
        return await nhentaiFavorites(
          dio,
          page: page ?? 1,
          hasSession: _nhentaiHasSession,
          cancelToken: cancelToken,
          cookie: nhentaiSessionCookie(identity.headers),
          sessionHeaders: identity.headers,
        );
      } on NhentaiException catch (e) {
        throw UnsupportedError(e.message);
      }
    }
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post gallery = await _getNhentai(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        gallery,
        for (final int child in gallery.relationships.children)
          if (nhentaiKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await nhentaiSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        cookie: nhentaiSessionCookie(identity.headers),
      );
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getNhentai(int id, {CancelToken? cancelToken}) async {
    final Post? known = nhentaiKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    // §1086: a partial card with children is still a
    // partial — detail info must load on open.
    if (known != null &&
        known.relationships.children.isNotEmpty &&
        !isNhentaiPartialPost(known)) {
      return known;
    }
    final int galleryId = nhentaiGalleryIdForPage(id) ?? id;
    try {
      final detail = await nhentaiDetail(
        dio,
        galleryId,
        cancelToken: cancelToken,
        cookie: nhentaiSessionCookie(identity.headers),
        sessionHeaders: identity.headers,
      );
      return id == detail.post.id
          ? detail.post
          : (nhentaiKnownPost(id) ?? detail.post);
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §994 nhentai Random: site random draw, one
  /// gallery, prohibited draws redrawn in the adapter.
  Future<Post> nhentaiRandomClient() async {
    try {
      return await nhentaiRandom(
        dio,
        cookie: nhentaiSessionCookie(identity.headers),
      );
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  bool get _nhentaiHasSession {
    final String cookie = nhentaiSessionCookie(identity.headers) ?? '';
    final String username = identity.username?.trim().toLowerCase() ?? '';
    return cookie.trim().isNotEmpty &&
        username.isNotEmpty &&
        username != 'anonymous';
  }

  /// §1014 heart = account favourite (HAR POST/DELETE
  /// `/api/v2/galleries/<id>/favorite`).
  Future<void> _nhentaiSetFavorite(int postId, {required bool favorite}) async {
    final int galleryId = nhentaiGalleryIdForPage(postId) ?? postId;
    try {
      await nhentaiSetFavorite(
        dio,
        galleryId,
        favorite: favorite,
        hasSession: _nhentaiHasSession,
        cookie: nhentaiSessionCookie(identity.headers),
        sessionHeaders: identity.headers,
      );
    } on NhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchNyiff({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // pool:<id> lists that comic's pages.
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getNyiff(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (nyiffKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await nyiffSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on NyiffException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getNyiff(int id, {CancelToken? cancelToken}) async {
    final Post? known = nyiffKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    // The comic id is the site id (/y/<id>), so a
    // page id and a cold comic id both resolve.
    final int comicId = nyiffComicIdForPage(id) ?? id;
    try {
      final detail = await nyiffDetail(dio, comicId, cancelToken: cancelToken);
      return id == detail.post.id
          ? detail.post
          : (nyiffKnownPost(id) ?? detail.post);
    } on NyiffException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchLionWebsite({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getLionWebsite(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (lionWebsiteKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await lionWebsiteSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on LionWebsiteException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getLionWebsite(int id, {CancelToken? cancelToken}) async {
    final Post? known = lionWebsiteKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final int comicId = lionWebsiteComicIdForPage(id) ?? id;
    try {
      final detail = await lionWebsiteDetail(
        dio,
        comicId,
        cancelToken: cancelToken,
      );
      return id == detail.post.id
          ? detail.post
          : (lionWebsiteKnownPost(id) ?? detail.post);
    } on LionWebsiteException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchYiffParty({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    try {
      return await yiffPartySearch(
        dio,
        tags: query?['tags'] ?? '',
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on YiffPartyException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getYiffParty(int id, {CancelToken? cancelToken}) async {
    final Post? known = yiffPartyKnownPost(id);
    if (known != null && !isYiffPartyPartialPost(known)) {
      return known;
    }
    final String? slug = yiffPartySlugForId(id);
    if (slug == null) {
      throw UnsupportedError(
        'Abre este post desde el listado de Yiff '
        'Party primero.',
      );
    }
    try {
      return await yiffPartyDetail(dio, slug, cancelToken: cancelToken);
    } on YiffPartyException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchVerComicsPorno({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // pool:<id> lists that comic's pages.
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getVerComicsPorno(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (verComicsPornoKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await verComicsPornoSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on VerComicsPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getVerComicsPorno(int id, {CancelToken? cancelToken}) async {
    final Post? known = verComicsPornoKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final String? slug = verComicsPornoSlugForId(id);
    if (slug == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That VerComicsPorno comic is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await verComicsPornoDetail(
        dio,
        slug,
        cancelToken: cancelToken,
      );
      return id == detail.post.id
          ? detail.post
          : (verComicsPornoKnownPost(id) ?? detail.post);
    } on VerComicsPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchVerMangaPorno({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // pool:<id> lists that manga's pages.
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post manga = await _getVerMangaPorno(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        manga,
        for (final int child in manga.relationships.children)
          if (verMangaPornoKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await verMangaPornoSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on VerMangaPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getVerMangaPorno(int id, {CancelToken? cancelToken}) async {
    final Post? known = verMangaPornoKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final String? slug = verMangaPornoSlugForId(id);
    if (slug == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That VerMangaPorno manga is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await verMangaPornoDetail(
        dio,
        slug,
        cancelToken: cancelToken,
      );
      return id == detail.post.id
          ? detail.post
          : (verMangaPornoKnownPost(id) ?? detail.post);
    } on VerMangaPornoException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchHentaiDb({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post book = await _getHentaiDb(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        book,
        for (final int child in book.relationships.children)
          if (hentaiDbKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await hentaiDbMangaSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
      );
    } on HentaiDbException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getHentaiDb(int id, {CancelToken? cancelToken}) async {
    final Post? known = hentaiDbKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final String? path = hentaiDbPathForId(id);
    if (path == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That HentaiDB book is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await hentaiDbDetail(dio, path, cancelToken: cancelToken);
      return id == detail.post.id
          ? detail.post
          : (hentaiDbKnownPost(id) ?? detail.post);
    } on HentaiDbException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchTmoHentai({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getTmoHentai(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (tmoHentaiKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await tmoHentaiSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        // §1212: saved session seeds the hidden read
        // leg; guest runs it as-is.
        sessionHeaders: identity.headers,
      );
    } on TmoHentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getTmoHentai(int id, {CancelToken? cancelToken}) async {
    final Post? known = tmoHentaiKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final String? slug = tmoHentaiSlugForId(id);
    if (slug == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That TMOHentai work is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await tmoHentaiDetail(
        dio,
        slug,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return id == detail.post.id
          ? detail.post
          : (tmoHentaiKnownPost(id) ?? detail.post);
    } on TmoHentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchMyGallery({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getMyGallery(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (myGalleryKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await myGallerySearch(
        dio,
        identity.host,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
        username: identity.username,
      );
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getMyGallery(int id, {CancelToken? cancelToken}) async {
    final Post? known = myGalleryKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final ref = myGalleryRefForId(id);
    if (ref == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That ${myGalleryConfig(identity.host).name} '
        'work is not loaded yet. Open it from Manga '
        'search or Home first.',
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
      return id == detail.post.id
          ? detail.post
          : (myGalleryKnownPost(id) ?? detail.post);
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1062 heart = account Favorito status toggle.
  Future<void> _tmoHentaiSetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    final String? slug = tmoHentaiSlugForId(postId);
    if (slug == null) {
      throw UnsupportedError(
        'That TMOHentai work is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    final String cookie = identity.headers?[HttpHeaders.cookieHeader] ?? '';
    try {
      await tmoHentaiSetFavorite(
        dio,
        slug,
        favorite: favorite,
        hasSession: cookie.trim().isNotEmpty,
        cookie: cookie,
      );
    } on TmoHentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<void> _myGallerySetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    final ref = myGalleryRefForId(postId);
    if (ref == null) {
      throw UnsupportedError(
        'That ${myGalleryConfig(identity.host).name} '
        'work is not loaded yet. Open it first.',
      );
    }
    final String cookie = identity.headers?[HttpHeaders.cookieHeader] ?? '';
    try {
      await myGallerySetFavorite(
        dio,
        identity.host,
        ref.workId,
        favorite: favorite,
        hasSession:
            cookie.trim().isNotEmpty &&
            (identity.username?.trim().isNotEmpty ?? false) &&
            identity.username?.trim().toLowerCase() != 'anonymous',
        cookie: cookie,
        sessionHeaders: identity.headers,
      );
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1008 categories for the Manga Categories page.
  Future<List<({int id, String name})>> myGalleryCategoryList() =>
      myGalleryCategories(dio, identity.host, sessionHeaders: identity.headers);

  /// §1008 random work (`/gallery/random`, HAR).
  Future<Post> myGalleryRandomClient() async {
    try {
      return await myGalleryRandom(
        dio,
        identity.host,
        sessionHeaders: identity.headers,
      );
    } on MyGalleryException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1240 HentaiDB own ?tag=/?parody= chips.
  Future<List<HentaiDbCategory>> hentaiDbCategoryList() async {
    try {
      return await hentaiDbCategories(dio);
    } on HentaiDbException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1035 TMOHentai types + live `/tags` index.
  Future<List<TmoHentaiCategory>> tmoHentaiCategoryList() =>
      tmoHentaiCategories(dio, sessionHeaders: identity.headers);

  Future<List<({String name, String query})>> batCaveCategoryList() async {
    try {
      return await batCaveCharacters(dio, sessionHeaders: identity.headers);
    } on BatCaveException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1214 enmienda: BatCave heart = the favourite
  /// toggle the comic page itself serves, clicked
  /// in the seeded hidden page.
  Future<void> _batCaveSetFavorite(int postId, {required bool favorite}) async {
    if (!hasCustomHostSession(identity.headers)) {
      throw const BatCaveException(
        'BatCave likes need sign-in: connect the '
        'website session in Edit account and confirm '
        'with the checkmark. Guest browsing keeps '
        'Bookmarks.',
      );
    }
    final String? key = batCaveKeyForId(postId);
    final RegExpMatch? comic = key == null
        ? null
        : RegExp(r'^comic:(\d+)-(.+)$').firstMatch(key);
    if (comic == null) {
      throw const BatCaveException(
        'That BatCave comic is not loaded yet. Open '
        'it from Manga search or Home first.',
      );
    }
    await batCaveSetFavorite(
      int.parse(comic.group(1)!),
      comic.group(2)!,
      favorite: favorite,
      sessionHeaders: identity.headers,
    );
  }

  Future<List<Post>> _searchBatCave({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post comic = await _getBatCave(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        comic,
        for (final int child in comic.relationships.children)
          if (batCaveKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await batCaveSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
    } on BatCaveException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getBatCave(int id, {CancelToken? cancelToken}) async {
    final Post? known = batCaveKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      // Chapter post: resolve reader pages as children.
      final String? key = batCaveKeyForId(id);
      final RegExpMatch? chapter = key == null
          ? null
          : RegExp(r'^chapter:(\d+)/(\d+)$').firstMatch(key);
      if (chapter == null || known.relationships.children.isNotEmpty) {
        return known;
      }
      try {
        final resolved = await batCaveChapter(
          dio,
          int.parse(chapter.group(1)!),
          int.parse(chapter.group(2)!),
          cancelToken: cancelToken,
          sessionHeaders: identity.headers,
        );
        return resolved.post;
      } on BatCaveException catch (e) {
        throw UnsupportedError(e.message);
      }
    }
    final String? key = batCaveKeyForId(id);
    final RegExpMatch? comic = key == null
        ? null
        : RegExp(r'^comic:(\d+)-(.+)$').firstMatch(key);
    if (comic == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That BatCave comic is not loaded yet. '
        'Open it from Manga search or Home first.',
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
      return detail.post;
    } on BatCaveException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1097: the saved session cookie travels only
  /// with a real signed-in identity; guest reads
  /// carry no cookie (adapter strips the base one).
  String? get _hanimuCookie {
    final String? cookie = hanimuSessionCookie(identity.headers);
    final String username = identity.username?.trim().toLowerCase() ?? '';
    if (cookie == null || username.isEmpty || username == 'anonymous') {
      return null;
    }
    return cookie;
  }

  Future<List<({String name, String query})>> hanimuCategoryList() async {
    try {
      return await hanimuCategories(dio, cookie: _hanimuCookie);
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1097 Hanimu search: Home new, Hot popular,
  /// `tag:`/text over the JSON API, cards enriched
  /// before painting; pool:<id> lists parent+pages.
  /// No `fav:me`: manga has no account favourite.
  Future<List<Post>> _searchHanimu({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    if (tags.trim() == 'fav:me' || tags.trim() == 'favorites') {
      _throwIfHanimu('Server-side favorites');
    }
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final Post work = await _getHanimu(
        int.parse(pool.group(1)!),
        cancelToken: cancelToken,
      );
      return [
        work,
        for (final int child in work.relationships.children)
          if (hanimuKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await hanimuSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        cookie: _hanimuCookie,
      );
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getHanimu(int id, {CancelToken? cancelToken}) async {
    final Post? known = hanimuKnownPost(id);
    if (known != null && postIsProhibited(host: identity.host, post: known)) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    final String? hash = hanimuHashForId(id);
    if (hash != null && hanimuHashProhibited(hash)) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    if (known != null &&
        known.relationships.children.isNotEmpty &&
        !isHanimuPartialPost(known)) {
      return known;
    }
    if (hash == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That Hanimu manga is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await hanimuDetail(
        dio,
        hash,
        cancelToken: cancelToken,
        cookie: _hanimuCookie,
      );
      return id == detail.post.id
          ? detail.post
          : (hanimuKnownPost(id) ?? detail.post);
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1097 Hanimu Random: random offset over the
  /// catalogue total, prohibited draws redrawn in
  /// the adapter.
  Future<Post> hanimuRandomClient() async {
    try {
      return await hanimuRandom(dio, cookie: _hanimuCookie);
    } on HanimuException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  /// §1213: Comix heart = the site's library toggle
  /// in the seeded hidden detail page.
  Future<void> _comixSetFavorite(int postId, {required bool favorite}) async {
    if (!hasCustomHostSession(identity.headers)) {
      throw const ComixException(
        'Comix likes need sign-in: connect the website '
        'session in Edit account and confirm with the '
        'checkmark. Guest browsing keeps Bookmarks.',
      );
    }
    final ComixRef? ref = comixRefForId(postId);
    if (ref == null) {
      throw const ComixException(
        'That Comix title is not loaded yet. Open it '
        'from Manga search or Home first.',
      );
    }
    await comixSetFavorite(
      ref,
      favorite: favorite,
      sessionHeaders: identity.headers,
    );
  }

  Future<List<Post>> _searchComix({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final RegExpMatch? pool = RegExp(r'pool:(\d+)').firstMatch(tags);
    if (pool != null) {
      if ((page ?? 1) > 1) return const [];
      final int poolId = int.parse(pool.group(1)!);
      // Chapter pool: reader pages. Title pool: chapters.
      final String? chapter = comixChapterPathForId(poolId);
      final ComixRef? ref = comixRefForId(poolId);
      if (chapter != null && ref != null) {
        try {
          return await comixReaderPages(
            dio,
            ref: ref,
            chapter: chapter,
            rating: comixKnownPost(poolId)?.rating ?? Rating.q,
            cancelToken: cancelToken,
            sessionHeaders: identity.headers,
          );
        } on ComixException catch (e) {
          throw UnsupportedError(e.message);
        }
      }
      final Post title = await _getComix(poolId, cancelToken: cancelToken);
      // §1030: chapters only; including the title
      // repeated its cover as a pool post.
      return [
        for (final int child in title.relationships.children)
          if (comixKnownPost(child) case final Post p) p,
      ];
    }
    try {
      return await comixSearch(
        dio,
        tags: tags,
        page: page ?? 1,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
    } on ComixException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getComix(int id, {CancelToken? cancelToken}) async {
    final Post? known = comixKnownPost(id);
    if (known != null && known.relationships.parentId != null) {
      return known;
    }
    final ComixRef? ref = comixRefForId(id);
    if (ref == null) {
      if (known != null) return known;
      throw UnsupportedError(
        'That Comix title is not loaded yet. '
        'Open it from Manga search or Home first.',
      );
    }
    try {
      final detail = await comixDetail(
        dio,
        ref,
        cancelToken: cancelToken,
        sessionHeaders: identity.headers,
      );
      return id == detail.post.id
          ? detail.post
          : (comixKnownPost(id) ?? detail.post);
    } on ComixException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<List<Post>> _searchToonkotsu({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int pageNumber = page ?? 1;
    final ToonkotsuQuery parsed = toonkotsuParseQuery(query?['tags'] ?? '');
    if (parsed.postId != null) {
      if (pageNumber > 1) return const [];
      final Post post = await _getToonkotsu(
        parsed.postId!,
        cancelToken: cancelToken,
      );
      return _toonkotsuVisible(post) ? [post] : const [];
    }
    if (parsed.poolRef != null) {
      final int? poolId = int.tryParse(parsed.poolRef!);
      final ToonkotsuRef? ref = poolId == null
          ? null
          : toonkotsuRefForId(poolId);
      if (ref == null) {
        throw UnsupportedError(
          'That ToonKotsu pool is not loaded yet. Open it '
          'from a Gallery search or the Pools page first.',
        );
      }
      if (pageNumber > 1) return const [];
      final series = await _toonkotsuSeries(ref.code, cancelToken: cancelToken);
      if (!_toonkotsuVisible(series.manga)) return const [];
      // §703: pool:<chapterPool> reads the chapter's
      // pages; pool:<mangaPool> lists every chapter.
      if (ref.kind == 'chapterPool' && ref.chapterId != null) {
        Post? chapter;
        for (final Post candidate in series.chapters) {
          if (candidate.id == toonkotsuChapterPostId(ref.chapterId!)) {
            chapter = candidate;
            break;
          }
        }
        if (chapter == null || !_toonkotsuVisible(chapter)) {
          return const [];
        }
        // §991: one bundle resolves every page post;
        // byIds per page re-ran series+chapter each.
        final Post resolved = await _getToonkotsu(
          chapter.id,
          cancelToken: cancelToken,
        );
        final List<Post> pages = [
          resolved,
          for (final int child in resolved.relationships.children)
            if (toonkotsuKnownPost(child) case final Post page) page,
        ];
        return pages.where(_toonkotsuVisible).toList();
      }
      return series.chapters.where(_toonkotsuVisible).toList();
    }
    // §720 (Okami 2026-12-19): an author search is the
    // site's author page (/author/itagaki-paru), never a
    // title search for the author's name. Tags stay on
    // browse ?tags= (Okami 2026-12-19: "?tags= mejor
    // que tag/"), the §716 route below.
    if (parsed.text.isEmpty && parsed.author != null) {
      for (final String slug in toonkotsuAuthorSlugs(parsed.author!)) {
        try {
          final Response response = await _toonkotsuGet(
            '/author/$slug',
            cancelToken: cancelToken,
            rsc: true,
            rscMarker: '"items":[',
          );
          final List<Post> posts = [
            for (final Post post in toonkotsuBrowsePosts(
              '${response.data ?? ''}',
            ))
              if (_toonkotsuVisible(post)) post,
          ];
          if (posts.isEmpty) continue;
          for (final Post post in posts) {
            registerToonkotsuKnownPost(post);
          }
          final int size = (limit ?? 30).clamp(1, 60);
          final int start = (pageNumber - 1) * size;
          if (start >= posts.length) return const [];
          return posts.sublist(start, (start + size).clamp(0, posts.length));
        } on Object catch (error) {
          if (error is DioException && CancelToken.isCancel(error)) {
            rethrow;
          }
          continue;
        }
      }
      if (pageNumber == 1) {
        throw UnsupportedError(
          'ToonKotsu answered that author without titles. '
          'Try again in a moment.',
        );
      }
      return const [];
    }
    // §716: a lone genre:/theme:/tag: filter is the
    // site browse (toonkotsu.com/browse?tags=Action),
    // never a title search for the category name.
    if (parsed.text.isEmpty &&
        parsed.author == null &&
        parsed.tagNames.isNotEmpty) {
      final Response response = await _toonkotsuGet(
        '/browse',
        queryParameters: {'tags': parsed.tagNames.join(',')},
        cancelToken: cancelToken,
        rsc: true,
        rscMarker: '"items":[',
      );
      final List<Post> posts = [
        for (final Post post in toonkotsuBrowsePosts('${response.data ?? ''}'))
          if (_toonkotsuVisible(post) && toonkotsuPostMatches(parsed, post))
            post,
      ];
      if (posts.isEmpty && pageNumber == 1) {
        throw UnsupportedError(
          'ToonKotsu answered that category without '
          'titles. Try again in a moment.',
        );
      }
      for (final Post post in posts) {
        registerToonkotsuKnownPost(post);
      }
      final int size = (limit ?? 30).clamp(1, 60);
      final int start = (pageNumber - 1) * size;
      if (start >= posts.length) return const [];
      return posts.sublist(start, (start + size).clamp(0, posts.length));
    }
    // §715: Home (empty q) is Latest
    // (toonkotsu.com/latest, newest chapter first),
    // replacing §702 browse sort=follows.
    // §846 (HAR toonkotsu-home, Okami 2026-12-21
    // 12:31 CST): the Latest page itself loads
    // `GET /api/latest?page=N`; that JSON is Home's
    // primary route now. The RSC `"first":[...]`
    // payload (§715/§838) and the §737 guest browse
    // stay as fallbacks, never a silent popular list
    // under the Latest name when Latest answered.
    final bool browse = parsed.searchText.trim().isEmpty;
    if (browse) {
      // Hot (order:rank/score, no text) stays the
      // popular browse; plain Home is Latest.
      final bool hot = parsed.orderScore;
      final int size = (limit ?? 30).clamp(1, 60);
      final int start = (pageNumber - 1) * size;
      List<Post> sliceOf(List<Post> posts) {
        final List<Post> filtered = [
          for (final Post post in posts)
            if (_toonkotsuVisible(post) && toonkotsuPostMatches(parsed, post))
              post,
        ];
        if (start >= filtered.length) return const [];
        return filtered.sublist(
          start,
          (start + size).clamp(0, filtered.length),
        );
      }

      List<Post> browseRows(Object? data) => [
        for (final Map<String, dynamic> row in toonkotsuSearchRows(data))
          if (toonkotsuPostFromSeries(row) case final Post post) post,
      ];

      if (hot) {
        final Response response = await _toonkotsuGet(
          '/api/browse',
          queryParameters: {'sort': 'follows'},
          cancelToken: cancelToken,
        );
        final List<Post> posts = sliceOf(browseRows(response.data));
        if (posts.isEmpty && pageNumber == 1) {
          throw UnsupportedError(
            'ToonKotsu Hot answered without titles. '
            'Try again in a moment, or search by title.',
          );
        }
        for (final Post post in posts) {
          registerToonkotsuKnownPost(post);
        }
        return posts;
      }

      Object? latestError;
      // §926: one budget for the whole Home chain —
      // placeholders must end in titles or the honest
      // error, never stack three refused routes.
      final Stopwatch homeBudget = Stopwatch()..start();
      bool homeBudgetSpent() =>
          homeBudget.elapsed > const Duration(seconds: 50);
      try {
        final ({List<Post> posts, int collected}) latest =
            await _toonkotsuLatestApiSlice(
              start: start,
              size: size,
              parsed: parsed,
              cancelToken: cancelToken,
            );
        if (latest.posts.isNotEmpty) {
          for (final Post post in latest.posts) {
            registerToonkotsuKnownPost(post);
          }
          return latest.posts;
        }
        // Titles came back but this app page is past
        // them: the honest end of Latest, not a
        // fallback that would repeat other titles.
        if (latest.collected > 0) return const [];
      } on Object catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) {
          rethrow;
        }
        latestError = error;
      }
      // §715/§838 fallback: the RSC payload of the
      // Latest document (plain, escaped flight data
      // or rendered DOM cards).
      // §983: always tried, budget or not — the
      // refused /api/latest chain alone (two Dio
      // attempts + two hidden passes) burns the
      // whole 50 s budget, so gating this leg on it
      // meant the document navigation that completes
      // the bot check with the saved session never
      // ran and Home ended in the guest error.
      try {
        final Response response = await _toonkotsuGet(
          '/latest',
          cancelToken: cancelToken,
          rsc: true,
          rscMarker: '"first":[',
        );
        final List<Post> raw = toonkotsuLatestPosts('${response.data ?? ''}');
        final List<Post> posts = sliceOf(raw);
        if (posts.isNotEmpty) {
          for (final Post post in posts) {
            registerToonkotsuKnownPost(post);
          }
          return posts;
        }
        if (raw.isNotEmpty && pageNumber > 1) return const [];
      } on Object catch (error) {
        if (error is DioException && CancelToken.isCancel(error)) {
          rethrow;
        }
        latestError ??= error;
      }
      // §737 last fallback: the guest browse route.
      if (!homeBudgetSpent())
        try {
          final Response fallback = await _toonkotsuGet(
            '/api/browse',
            queryParameters: {'sort': 'follows'},
            cancelToken: cancelToken,
          );
          final List<Post> posts = sliceOf(browseRows(fallback.data));
          if (posts.isNotEmpty) {
            for (final Post post in posts) {
              registerToonkotsuKnownPost(post);
            }
            return posts;
          }
        } on Object catch (error) {
          if (error is DioException && CancelToken.isCancel(error)) {
            rethrow;
          }
          latestError ??= error;
        }
      if (pageNumber > 1) return const [];
      final Object? failure = latestError;
      throw UnsupportedError(
        failure is UnsupportedError && failure.message != null
            ? failure.message!
            : 'ToonKotsu Latest answered without titles. '
                  'Try again in a moment, or search by title.',
      );
    }
    final Response response = await _toonkotsuGet(
      '/api/search',
      queryParameters: {
        'q': parsed.searchText,
        'limit': (limit ?? 30).clamp(1, 60),
        'page': pageNumber,
      },
      cancelToken: cancelToken,
    );
    final List<Post> posts = [
      for (final Map<String, dynamic> row in toonkotsuSearchRows(response.data))
        if (toonkotsuPostFromSeries(row) case final Post post)
          if (_toonkotsuVisible(post) && toonkotsuPostMatches(parsed, post))
            post,
    ];
    for (final Post post in posts) {
      registerToonkotsuKnownPost(post);
    }
    if (parsed.orderScore) {
      posts.sort((a, b) => b.score.compareTo(a.score));
    }
    return posts;
  }

  /// §694 one reader page as a displayable file: plain
  /// pages keep their URL; encrypted blobs download,
  /// AES-CTR decrypt and land in the temp cache (one
  /// page at a time, never the whole chapter upfront).
  Future<String> _toonkotsuPageFile(
    ToonkotsuPage page, {
    required String chapterKey,
    required int pageNumber,
    CancelToken? cancelToken,
  }) async {
    if (!page.encrypted) return page.url;
    final Directory temp = await getTemporaryDirectory();
    final Directory dir = Directory('${temp.path}/toonkotsu');
    await dir.create(recursive: true);
    final String stem =
        '${chapterKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}-$pageNumber';
    for (final String ext in const ['jpg', 'png', 'webp', 'avif', 'gif']) {
      final File cached = File('${dir.path}/$stem.$ext');
      if (await cached.exists() && await cached.length() > 0) {
        return cached.path;
      }
    }
    final Response<List<int>> response;
    try {
      response = await dio.get<List<int>>(
        page.url,
        options: Options(
          headers: _toonkotsuHeaders,
          responseType: ResponseType.bytes,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(
        toonkotsuErrorMessage(
          error.response?.statusCode,
          hasSession: hasCustomHostSession(identity.headers),
        ),
      );
    }
    final List<int> bytes = toonkotsuDecryptPage(
      response.data ?? const [],
      keyBase64Url: page.key!,
      nonceBase64Url: page.nonce!,
    );
    final File file = File('${dir.path}/$stem.${toonkotsuImageExt(bytes)}');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// §694 ToonKotsu detail: manga refetch, chapter with
  /// reader children (first page resolved, the rest on
  /// demand), single page.
  Future<Post> _getToonkotsu(int id, {CancelToken? cancelToken}) async {
    // §735: a page already resolved this run serves
    // from the registry; re-running series+chapter per
    // page left the reader on skeletons like MangaDex.
    final Post? knownPage = toonkotsuKnownPost(id);
    if (knownPage != null && toonkotsuRefForId(id)?.kind == 'page') {
      return knownPage;
    }
    final ToonkotsuRef? ref = toonkotsuRefForId(id);
    if (ref == null) {
      final Post? known = toonkotsuKnownPost(id);
      if (known != null) return known;
      throw UnsupportedError(
        'That ToonKotsu item is not loaded yet. Open it '
        'from a Gallery search or a pool first.',
      );
    }
    if (ref.kind == 'manga' || ref.kind == 'pool') {
      final series = await _toonkotsuSeries(ref.code, cancelToken: cancelToken);
      return series.manga;
    }
    // Chapter/page: resolve the chapter row from the
    // series (a pasted read link carries no API id, so
    // match by chapter number there).
    final series = await _toonkotsuSeries(ref.code, cancelToken: cancelToken);
    Post? chapterPost;
    for (final Post candidate in series.chapters) {
      final ToonkotsuRef? candidateRef = toonkotsuRefForId(candidate.id);
      if (candidateRef?.chapterId == ref.chapterId ||
          candidate.id == toonkotsuChapterPostId(ref.chapterKey)) {
        chapterPost = candidate;
        break;
      }
    }
    if (chapterPost == null && ref.chapterLabel != null) {
      for (final Post candidate in series.chapters) {
        if (candidate.description.split('\n').first == ref.chapterLabel) {
          chapterPost = candidate;
          break;
        }
      }
    }
    chapterPost ??= series.chapters.firstOrNull;
    if (chapterPost == null) {
      throw UnsupportedError(
        'That ToonKotsu chapter was not found in the '
        'series chapter list.',
      );
    }
    // §863: reading a chapter records its manga in
    // the local History, newest first (HAR: the site
    // keeps history in the browser, not the account).
    await toonkotsuRecordHistoryCode(ref.code);
    final String chapterId =
        toonkotsuRefForId(chapterPost.id)?.chapterId ?? ref.chapterKey;
    List<ToonkotsuPage> pages = const [];
    try {
      final Response response = await _toonkotsuGet(
        '/api/manga/chapter/${Uri.encodeComponent(chapterId)}',
        cancelToken: cancelToken,
      );
      pages = toonkotsuPagesFromJson(response.data);
    } on Object catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) rethrow;
      pages = const [];
    }
    if (pages.isEmpty && chapterId.contains('~x~')) {
      // §720: the site reader's own page images
      // (img.toonkotsu.com/api/page/<slug>/data/<n>,
      // HAR toonkotsu-read-manga) for the chapter's
      // known page count.
      final int count = chapterPost.relationships.children.length + 1;
      if (count > 1) {
        pages = [
          for (int page = 1; page <= count; page++)
            ToonkotsuPage(url: toonkotsuPageImageUrl(chapterId, page)),
        ];
      }
    }
    if (pages.isEmpty) {
      throw UnsupportedError(
        'ToonKotsu answered the chapter without pages. '
        'The reader format may have changed; a HAR of '
        'the chapter page would wire it.',
      );
    }
    // §991: register the whole page bundle as known
    // posts in this one resolution (plain page URLs
    // directly; encrypted blobs decrypt on open, their
    // grid preview stays the chapter cover until then).
    // Page image URLs carry no extension
    // (img…/api/page/<slug>/data/<n>), so ext is jpg,
    // never the URL tail.
    String pageExt(String file) {
      final String tail = file.split('?').first.split('.').last.toLowerCase();
      return const {'jpg', 'jpeg', 'png', 'webp', 'avif', 'gif'}.contains(tail)
          ? tail
          : 'jpg';
    }

    final List<int> children = [
      for (int page = 2; page <= pages.length; page++)
        toonkotsuPagePostId(chapterId, page),
    ];
    final String firstFile = await _toonkotsuPageFile(
      pages.first,
      chapterKey: chapterId,
      pageNumber: 1,
      cancelToken: cancelToken,
    );
    final Post resolved = chapterPost.copyWith(
      file: firstFile,
      sample: firstFile,
      preview: firstFile,
      ext: pageExt(firstFile),
      relationships: Relationships(
        parentId: null,
        hasChildren: children.isNotEmpty,
        hasActiveChildren: children.isNotEmpty,
        children: children,
      ),
    );
    registerToonkotsuKnownPost(resolved);
    final List<Post> bundle = [resolved];
    for (int page = 2; page <= pages.length; page++) {
      registerToonkotsuRef(
        toonkotsuPagePostId(chapterId, page),
        ToonkotsuRef(
          kind: 'page',
          code: ref.code,
          chapterId: chapterId,
          page: page,
          title: series.manga.description.split('\n').first,
          cover: series.manga.preview,
          author: series.manga.uploaderName,
          rating: series.manga.rating,
          chapterLabel: chapterPost.description.split('\n').first,
        ),
      );
      final ToonkotsuPage entry = pages[page - 1];
      if (entry.encrypted) continue;
      final Post pagePost = chapterPost.copyWith(
        id: toonkotsuPagePostId(chapterId, page),
        file: entry.url,
        sample: entry.url,
        preview: entry.url,
        ext: pageExt(entry.url),
        description: '${chapterPost.description}\n\nPage $page',
        relationships: Relationships(
          parentId: chapterPost.id,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      );
      registerToonkotsuKnownPost(pagePost);
      bundle.add(pagePost);
    }
    _toonkotsuChapterPagesCache[chapterId] = bundle;
    _toonkotsuLogger.info('ToonKotsuRead leg', {
      'path': '/chapter-pages',
      'leg': 'bundle',
      'outcome': 'ok',
      'pages': pages.length,
      'hasSession': hasCustomHostSession(identity.headers),
    });
    if (ref.kind == 'page') {
      final int pageNumber = ref.page ?? 1;
      if (pageNumber < 1 || pageNumber > pages.length) {
        throw UnsupportedError(
          'That ToonKotsu chapter page is no longer '
          'available.',
        );
      }
      final Post? known = toonkotsuKnownPost(
        toonkotsuPagePostId(chapterId, pageNumber),
      );
      if (known != null && pageNumber > 1) return known;
      if (pageNumber == 1) return resolved;
      final String file = await _toonkotsuPageFile(
        pages[pageNumber - 1],
        chapterKey: chapterId,
        pageNumber: pageNumber,
        cancelToken: cancelToken,
      );
      final Post pagePost = chapterPost.copyWith(
        id: toonkotsuPagePostId(chapterId, pageNumber),
        file: file,
        sample: file,
        preview: file,
        ext: pageExt(file),
        description: '${chapterPost.description}\n\nPage $pageNumber',
        relationships: Relationships(
          parentId: chapterPost.id,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      );
      registerToonkotsuKnownPost(pagePost);
      return pagePost;
    }
    return resolved;
  }

  /// §678 Yerf VCL read headers: the API requires a
  /// User-Agent naming the tool; the user's own optional
  /// API key rides only to vcl.yerf.org as Bearer.
  Map<String, String> get _yerfVclHeaders {
    final String? key = identity.headers?[yerfVclApiKeyHeader]?.trim();
    return {
      'User-Agent': yerfVclUserAgent,
      'Accept': 'application/json',
      if (key != null && key.isNotEmpty)
        HttpHeaders.authorizationHeader: 'Bearer $key',
    };
  }

  Future<Response> _yerfVclGet(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    try {
      return await dio.get(
        '$yerfVclBaseUrl$path',
        queryParameters: queryParameters,
        options: Options(headers: _yerfVclHeaders),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(
        yerfVclErrorMessage(error.response?.data, error.response?.statusCode),
      );
    }
  }

  /// §678 Yerf VCL search: `/api/v1/posts` with the site's
  /// search language, page pagination (verified live;
  /// cursors also exist for the default order), NSFW off
  /// as server-side `rating:s` so pages stay full, and
  /// the shared prohibited filter on every result.
  Future<List<Post>> _searchYerfVcl({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String translated;
    try {
      translated = yerfVclSearchQuery(query?['tags'] ?? '');
    } on YerfVclException catch (e) {
      throw UnsupportedError(e.message);
    }
    final String q = nsfwHiddenSwitch.value
        ? danbooruSafeOnlyTags(translated)
        : translated;
    final Response response = await _yerfVclGet(
      '/api/v1/posts',
      queryParameters: {
        if (q.isNotEmpty) 'q': q,
        'limit': (limit ?? 50).clamp(1, 200),
        // §701: page 0 answers an empty page on the API;
        // never send it.
        'page': (page ?? 1).clamp(1, 1 << 30),
      },
      cancelToken: cancelToken,
    );
    // §701: a non-JSON answer (Cloudflare challenge HTML
    // with HTTP 200 on the phone) is an honest error with
    // Retry, never a silent empty page painting
    // "No posts" for a guest browse that works.
    final Object? data = response.data;
    if (data is! Map || data['items'] is! List) {
      throw UnsupportedError(yerfVclErrorMessage(data, response.statusCode));
    }
    return yerfVclPostsFromJson(data)
        .where(
          (post) => !postIsProhibited(
            host: identity.host,
            post: post,
            headers: identity.headers,
          ),
        )
        .toList();
  }

  /// §678 Yerf VCL detail: `/api/v1/posts/{id}` — full
  /// file, tags by category, description, parent/children.
  Future<Post> _getYerfVcl(int id, {CancelToken? cancelToken}) async {
    final Response response = await _yerfVclGet(
      '/api/v1/posts/$id',
      cancelToken: cancelToken,
    );
    final Object? data = response.data;
    if (data is! Map) {
      throw UnsupportedError(
        'Yerf VCL answered the post without its data. '
        'Try again in a moment.',
      );
    }
    final Post post = yerfVclPostFromJson(data.cast<String, dynamic>());
    if (postIsProhibited(
      host: identity.host,
      post: post,
      headers: identity.headers,
    )) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    return post;
  }

  /// §689 Pawchive read headers: guest by default; the
  /// optional website session cookie rides only to
  /// pawchive.pw (account favorites), never elsewhere.
  Map<String, String> get _pawchiveHeaders {
    // §1161: cookie header any capitalization.
    final Map<String, String> jar = hiddenSeedCookies(identity.headers);
    final String? cookie = jar.isEmpty
        ? null
        : jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
    return {
      'User-Agent': pawchiveUserAgent,
      'Accept': 'application/json',
      if (cookie != null && cookie.isNotEmpty) HttpHeaders.cookieHeader: cookie,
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
      // §1370: a 429 on any leg arms the shared gate.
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

  /// Creator names for one page, from the profile
  /// endpoint, cached per service/id. Bounded and
  /// best-effort: a failed profile leaves the
  /// service/id name, never blocks the grid.
  Future<void> _pawchiveEnrichCreators(
    List<Map<String, dynamic>> rows, {
    CancelToken? cancelToken,
  }) async {
    final List<String> wanted = {
      for (final Map<String, dynamic> row in rows)
        '${row['service']}/${row['user']}',
    }.where((key) => !_pawchiveCreatorNames.containsKey(key)).toList();
    // §944/§1370: one profile at a time, each gated
    // (in-flight dedupe, failure cooldown, 429 backoff
    // for the whole enrichment). Names are decoration;
    // a rate limit must never avalanche or block media.
    for (int i = 0; i < wanted.length; i += 1) {
      if (pawchiveProfileGate.rateLimited) break;
      await Future.wait([
        for (final String key in wanted.skip(i).take(1))
          () async {
            final List<String> parts = key.split('/');
            if (parts.length != 2 || parts.any((part) => part.isEmpty)) {
              return;
            }
            if (!pawchiveProfileGate.tryAcquire(key)) return;
            try {
              final Response response = await _pawchiveGet(
                '/api/v1/${parts[0]}/user/${parts[1]}/profile',
                cancelToken: cancelToken,
              );
              final String? name = pawchiveCreatorName(response.data);
              if (name != null) _pawchiveCreatorNames[key] = name;
              pawchiveProfileGate.markDone(key);
            } on Object catch (error) {
              final bool limited = '$error'.contains('rate-limiting');
              final bool wasLimited = pawchiveProfileGate.rateLimited;
              pawchiveProfileGate.markFailed(key, rateLimited: limited);
              if (limited && !wasLimited) {
                _pawchiveLogger.info('PawchiveProfile leg', {
                  'outcome': 'rate-limited-backoff',
                });
              }
              // Unnamed creator paints as service/id.
            }
          }(),
      ]);
    }
  }

  List<Post> _pawchivePosts(
    List<Map<String, dynamic>> rows,
    PawchiveQuery query,
  ) {
    final List<Post> out = [];
    for (final Map<String, dynamic> row in rows) {
      final String key = '${row['service']}/${row['user']}';
      final built = pawchivePostFromJson(
        row,
        creatorName: _pawchiveCreatorNames[key],
      );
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
      if (!pawchivePostMatches(query, built.post)) continue;
      if (postIsProhibited(
        host: identity.host,
        post: built.post,
        headers: identity.headers,
      )) {
        continue;
      }
      out.add(
        (_pawchiveFavPostKeys?.contains(ref.key) ?? false)
            ? built.post.copyWith(isFavorited: true)
            : built.post,
      );
    }
    return out;
  }

  bool get _pawchiveSignedIn =>
      (identity.headers?[HttpHeaders.cookieHeader]?.trim().isNotEmpty ?? false);

  /// §877 load `/favorites` creators + posts (web
  /// routes from the HAR, not the guessed account API):
  /// `type=artist` default sorted by new-post date and
  /// `type=post&sort=faved_seq`, both desc. Signed in
  /// only; guest throws the honest sign-in answer.
  Future<void> _pawchiveLoadFavorites({
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    // §888: a favourite write since the last load
    // dirties the cache, so Favourites/Follows reload
    // instead of hiding the like just made.
    if (!refresh && !pawchiveFavoritesDirty && _pawchiveFavPostKeys != null) {
      return;
    }
    if (!_pawchiveSignedIn) {
      throw UnsupportedError(
        'Pawchive favorites need sign-in. Sign in on '
        'pawchive.pw inside the app (Edit account) and '
        'save the session with the checkmark, or browse '
        'as guest.',
      );
    }
    Future<String> page(Map<String, dynamic> query) async {
      try {
        final Response response = await dio.get(
          '$pawchiveBaseUrl/favorites',
          queryParameters: query,
          options: Options(
            headers: {..._pawchiveHeaders, 'Accept': 'text/html'},
            responseType: ResponseType.plain,
          ),
          cancelToken: cancelToken,
        );
        return response.data as String? ?? '';
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
        throw UnsupportedError(
          pawchiveErrorMessage(error.response?.statusCode),
        );
      }
    }

    final List<String> pages;
    try {
      pages = await Future.wait([
        page({'type': 'artist', 'sort': 'updated', 'order': 'desc'}),
        page({'type': 'post', 'sort': 'faved_seq', 'order': 'desc'}),
      ]);
    } on Object {
      // A failed refresh keeps the loaded lists rather
      // than blanking Favourites behind an error; the
      // first load (no cache) still errors honestly.
      if (_pawchiveFavPostKeys == null) rethrow;
      pawchiveClearFavoritesDirty();
      return;
    }
    pawchiveClearFavoritesDirty();
    _pawchiveFavCreators = pawchiveFavoriteCreatorsFromHtml(pages[0]);
    _pawchiveFavCards = pawchiveCardsFromHtml(pages[1]);
    _pawchiveFavCreatorKeys = {
      for (final PawchiveCreator creator in _pawchiveFavCreators!) creator.key,
    };
    _pawchiveFavPostKeys = {
      for (final PawchiveCard card in _pawchiveFavCards!) card.ref.key,
    };
    for (final PawchiveCreator creator in _pawchiveFavCreators!) {
      pawchiveRegisterCreator(creator.service, creator.creatorId);
      _pawchiveCreatorNames['${creator.service}/${creator.creatorId}'] =
          creator.name;
    }
    for (final PawchiveCard card in _pawchiveFavCards!) {
      pawchiveRegisterRef(card.ref);
      pawchiveRegisterCreator(card.ref.service, card.ref.creatorId);
    }
  }

  /// Best-effort favourite state for grids/detail: an
  /// expired session never blocks guest-readable posts.
  Future<void> _pawchiveWarmFavorites({CancelToken? cancelToken}) async {
    if (!_pawchiveSignedIn ||
        (_pawchiveFavPostKeys != null && !pawchiveFavoritesDirty)) {
      return;
    }
    try {
      await _pawchiveLoadFavorites(cancelToken: cancelToken);
    } on Object {
      // Hearts start outline; Favourites itself errors
      // honestly when opened.
    }
  }

  /// §877 favourite creators (Follows list + Artists
  /// heart state), signed in only.
  Future<List<PawchiveCreator>> pawchiveFavoriteCreators({
    CancelToken? cancelToken,
    bool refresh = false,
  }) async {
    if (!_isPawchive) {
      throw UnsupportedError('Favourite creators are only on Pawchive.');
    }
    await _pawchiveLoadFavorites(refresh: refresh, cancelToken: cancelToken);
    return _pawchiveFavCreators ?? const [];
  }

  Future<Set<String>> pawchiveFavoriteCreatorKeys({
    CancelToken? cancelToken,
  }) async {
    await pawchiveFavoriteCreators(cancelToken: cancelToken);
    return _pawchiveFavCreatorKeys ?? const {};
  }

  /// Keep the cached heart state in step with a write
  /// the user just made in Artists/Follows.
  void pawchiveNoteCreatorFavorite(String key, {required bool favorite}) {
    // §888: Follows reloads on next open, so a creator
    // just favourited is listed, not only hearted.
    pawchiveMarkFavoritesDirty();
    if (favorite) {
      _pawchiveFavCreatorKeys?.add(key);
    } else {
      _pawchiveFavCreatorKeys?.remove(key);
      _pawchiveFavCreators?.removeWhere((creator) => creator.key == key);
    }
  }

  /// §877 Post Updates: newest posts from favourite
  /// creators (bounded: first 20 creators, 10 newest
  /// each, merged by date; the site has no combined
  /// feed page in the HAR, so this aggregates the
  /// verified creator-posts API instead of inventing
  /// a route).
  Future<List<Post>> _pawchiveFeed({
    required int page,
    required int perPage,
    CancelToken? cancelToken,
  }) async {
    await _pawchiveLoadFavorites(cancelToken: cancelToken);
    final List<PawchiveCreator> creators = (_pawchiveFavCreators ?? const [])
        .take(20)
        .toList();
    // §1370: feed fan-out in batches of 4 (was all 20
    // at once, which itself tripped the 429), stopping
    // when the shared gate is armed.
    final List<List<Map<String, dynamic>>> pages = [];
    for (int i = 0; i < creators.length; i += 4) {
      if (pawchiveProfileGate.rateLimited) break;
      pages.addAll(
        await Future.wait([
          for (final PawchiveCreator creator in creators.skip(i).take(4))
            _pawchiveGet(
              '/api/v1/${creator.service}/user/${creator.creatorId}/posts',
              queryParameters: {'o': 0},
              cancelToken: cancelToken,
            ).then(
              (response) => pawchivePostRows(response.data).take(10).toList(),
              onError: (Object _) => <Map<String, dynamic>>[],
            ),
        ]),
      );
    }
    final List<Map<String, dynamic>> rows = [for (final page in pages) ...page];
    await _pawchiveEnrichCreators(rows, cancelToken: cancelToken);
    final List<Post> posts = _pawchivePosts(rows, const PawchiveQuery())
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return posts.skip((page - 1) * perPage).take(perPage).toList();
  }

  /// §689 Pawchive search: recent posts / text search
  /// (`/api/v1/posts?q=&o=`, offset steps of 50), or one
  /// creator's posts (`creator:<service>:<id>`). Local
  /// service/exclusion filters fetch extra offsets to
  /// fill the page instead of painting it half empty.
  Future<List<Post>> _searchPawchive({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final PawchiveQuery parsed = pawchiveParseQuery(query?['tags'] ?? '');
    final int perPage = (limit ?? 50).clamp(1, 50);
    if (parsed.feed) {
      return _pawchiveFeed(
        page: page ?? 1,
        perPage: perPage,
        cancelToken: cancelToken,
      );
    }
    await _pawchiveWarmFavorites(cancelToken: cancelToken);
    if (parsed.poolId != null || parsed.parentId != null) {
      // §887: Pool page (`pool:<id> order:pool`) and
      // detail Children (`parent:<id> order:id`) resolve
      // the multi-image post itself, in order.
      return _searchPawchivePool(
        parsed,
        page: page ?? 1,
        perPage: perPage,
        cancelToken: cancelToken,
      );
    }
    if (parsed.random) {
      // §873: one random post per page request; page 2+
      // is another random draw, never a repeated grid.
      return [await _pawchiveRandomPost(cancelToken: cancelToken)];
    }
    if (parsed.tag != null && !parsed.isCreator) {
      return _searchPawchiveTag(
        parsed,
        page: page ?? 1,
        perPage: perPage,
        cancelToken: cancelToken,
      );
    }
    if (parsed.hot && !parsed.isCreator) {
      // §886 Hot is the site Popular page; before this
      // `order:rank` was dropped and Hot repeated Home.
      return _searchPawchiveCards(
        '/posts/popular',
        parsed,
        page: page ?? 1,
        perPage: perPage,
        cancelToken: cancelToken,
      );
    }
    int offset = ((page ?? 1) - 1) * 50;
    final List<Post> out = [];
    for (int fetch = 0; fetch < 4 && out.length < perPage; fetch++) {
      final Response response = parsed.isCreator
          ? await _pawchiveGet(
              '/api/v1/${parsed.service}/user/${parsed.creatorId}/posts',
              queryParameters: {
                if (parsed.text.isNotEmpty) 'q': parsed.text,
                'o': offset,
              },
              cancelToken: cancelToken,
            )
          : await _pawchiveGet(
              '/api/v1/posts',
              queryParameters: {
                if (parsed.text.isNotEmpty) 'q': parsed.text,
                'o': offset,
              },
              cancelToken: cancelToken,
            );
      final List<Map<String, dynamic>> rows = pawchivePostRows(response.data);
      if (rows.isEmpty) break;
      await _pawchiveEnrichCreators(rows, cancelToken: cancelToken);
      out.addAll(_pawchivePosts(rows, parsed));
      offset += 50;
      if (rows.length < 50) break;
    }
    return out.take(perPage).toList();
  }

  /// §887 Pawchive pool/children search: refetch the
  /// multi-image post detail and return its images in
  /// order — whole post for `pool:`, children only for
  /// `parent:`. An unloaded ref answers honestly
  /// instead of the Home listing the dropped token
  /// used to produce.
  Future<List<Post>> _searchPawchivePool(
    PawchiveQuery parsed, {
    required int page,
    required int perPage,
    CancelToken? cancelToken,
  }) async {
    final int want = parsed.poolId ?? parsed.parentId!;
    final entry = pawchiveRefForAppId(want);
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
    if (row == null) {
      throw UnsupportedError(
        'Pawchive answered the post without its data. '
        'Try again in a moment.',
      );
    }
    await _pawchiveEnrichCreators([row], cancelToken: cancelToken);
    final built = pawchivePostFromJson(
      row,
      creatorName: _pawchiveCreatorNames['${ref.service}/${ref.creatorId}'],
    );
    pawchiveRegisterRef(ref);
    pawchiveRegisterCreator(ref.service, ref.creatorId);
    for (int i = 0; i < built.children.length; i++) {
      pawchiveRegisterRef(ref, attachment: i + 1);
    }
    if (postIsProhibited(
      host: identity.host,
      post: built.post,
      headers: identity.headers,
    )) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    final bool favourited = _pawchiveFavPostKeys?.contains(ref.key) ?? false;
    Post mark(Post post) =>
        favourited ? post.copyWith(isFavorited: true) : post;
    final List<Post> all = parsed.parentId != null
        ? [for (final Post child in built.children) mark(child)]
        : [
            mark(built.post),
            for (final Post child in built.children) mark(child),
          ];
    return all.skip((page - 1) * perPage).take(perPage).toList();
  }

  /// §689 Pawchive detail: refetch the archived post so
  /// every attachment child is registered and reachable.
  Future<Post> _getPawchive(int id, {CancelToken? cancelToken}) async {
    final entry = pawchiveRefForAppId(id);
    if (entry == null) {
      throw UnsupportedError(
        'This Pawchive post is not loaded yet. Open it '
        'from search, a creator page or its link.',
      );
    }
    final PawchiveRef ref = entry.ref;
    await _pawchiveWarmFavorites(cancelToken: cancelToken);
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
    if (row == null) {
      throw UnsupportedError(
        'Pawchive answered the post without its data. '
        'Try again in a moment.',
      );
    }
    await _pawchiveEnrichCreators([row], cancelToken: cancelToken);
    final built = pawchivePostFromJson(
      row,
      creatorName: _pawchiveCreatorNames['${ref.service}/${ref.creatorId}'],
    );
    pawchiveRegisterRef(ref);
    for (int i = 0; i < built.children.length; i++) {
      pawchiveRegisterRef(ref, attachment: i + 1);
    }
    final Post post = entry.attachment == 0
        ? built.post
        : (entry.attachment - 1 < built.children.length
              ? built.children[entry.attachment - 1]
              : built.post);
    if (postIsProhibited(
      host: identity.host,
      post: post,
      headers: identity.headers,
    )) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    return (_pawchiveFavPostKeys?.contains(ref.key) ?? false)
        ? post.copyWith(isFavorited: true)
        : post;
  }

  /// §877 Pawchive account favorites: the web
  /// `/favorites?type=post` cards from the HAR (the
  /// guessed `/api/v1/account/favorites` route is
  /// gone), marked favourited; opening one refetches
  /// its detail. Guest gets the honest sign-in answer.
  Future<List<Post>> _pawchiveFavorites({
    int? page,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    // §888: opening Favourites (page 1) re-reads
    // `/favorites`, so likes made in the app or on the
    // site show; later pages slice the same load.
    await _pawchiveLoadFavorites(
      refresh: (page ?? 1) == 1,
      cancelToken: cancelToken,
    );
    final int perPage = (limit ?? 50).clamp(1, 50);
    final List<Post> posts =
        [
              for (final PawchiveCard card in _pawchiveFavCards ?? const [])
                pawchivePostFromCard(
                  card,
                  creatorName:
                      _pawchiveCreatorNames['${card.ref.service}/${card.ref.creatorId}'],
                  isFavorited: true,
                ),
            ]
            .where(
              (post) => !postIsProhibited(
                host: identity.host,
                post: post,
                headers: identity.headers,
              ),
            )
            .toList();
    return posts.skip(((page ?? 1) - 1) * perPage).take(perPage).toList();
  }

  /// §870 Pawchive favourite write (HAR favourite-post
  /// 2026-12-21): POST adds, DELETE removes on
  /// `/api/v1/favorites/post/{service}/{creator}/{post}`,
  /// 204, website-session cookie only. Guest gets the
  /// honest sign-in answer; the heart never fakes local.
  Future<void> _pawchiveSetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    final entry = pawchiveRefForAppId(postId);
    if (entry == null) {
      throw UnsupportedError(
        'This Pawchive post is not loaded yet. Open it '
        'from search, a creator page or its link, then '
        'favourite it.',
      );
    }
    final String? cookie = _pawchiveHeaders[HttpHeaders.cookieHeader];
    if (cookie == null || cookie.isEmpty) {
      throw UnsupportedError(
        'Pawchive favourites need sign-in. Sign in on '
        'pawchive.pw inside the app (Edit account) and '
        'save the session with the checkmark.',
      );
    }
    try {
      await dio.request(
        '$pawchiveBaseUrl${pawchiveFavoritePostPath(entry.ref)}',
        options: Options(
          method: favorite ? 'POST' : 'DELETE',
          headers: _pawchiveHeaders,
        ),
      );
      // §888: the cached card list does not gain the
      // new like by itself; dirty it so Favourites
      // reloads `/favorites` and lists it.
      pawchiveMarkFavoritesDirty();
      if (favorite) {
        _pawchiveFavPostKeys?.add(entry.ref.key);
      } else {
        _pawchiveFavPostKeys?.remove(entry.ref.key);
        _pawchiveFavCards?.removeWhere((card) => card.ref.key == entry.ref.key);
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(pawchiveErrorMessage(error.response?.statusCode));
    }
  }

  /// §872 Pawchive tag page: the API ignores `tag`
  /// (live probe), so the site page `/posts?tag=&o=`
  /// (HAR tags) is parsed into cards; opening a card
  /// refetches the full detail. Native `q` text beside
  /// the tag filters the cards locally by title.
  Future<List<Post>> _searchPawchiveTag(
    PawchiveQuery parsed, {
    required int page,
    required int perPage,
    CancelToken? cancelToken,
  }) => _searchPawchiveCards(
    '/posts',
    parsed,
    page: page,
    perPage: perPage,
    cancelToken: cancelToken,
    queryParameters: {'tag': parsed.tag},
  );

  /// §872/§886 Pawchive web card pages (tag page and
  /// Popular): same cards, same offset paging; opening
  /// a card refetches the full detail. Native `q` text
  /// beside the page filters the cards locally by title.
  Future<List<Post>> _searchPawchiveCards(
    String path,
    PawchiveQuery parsed, {
    required int page,
    required int perPage,
    CancelToken? cancelToken,
    Map<String, dynamic> queryParameters = const {},
  }) async {
    final int offset = (page - 1) * 50;
    final Response response;
    try {
      response = await dio.get(
        '$pawchiveBaseUrl$path',
        queryParameters: {...queryParameters, 'o': offset},
        options: Options(
          headers: {..._pawchiveHeaders, 'Accept': 'text/html'},
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(pawchiveErrorMessage(error.response?.statusCode));
    }
    final List<PawchiveCard> cards = pawchiveCardsFromHtml(
      response.data as String? ?? '',
    );
    final List<Post> out = [];
    for (final PawchiveCard card in cards) {
      pawchiveRegisterRef(card.ref);
      pawchiveRegisterCreator(card.ref.service, card.ref.creatorId);
      final Post post = pawchivePostFromCard(
        card,
        isFavorited: _pawchiveFavPostKeys?.contains(card.ref.key) ?? false,
      );
      if (parsed.text.isNotEmpty &&
          !card.title.toLowerCase().contains(parsed.text.toLowerCase())) {
        continue;
      }
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      )) {
        continue;
      }
      out.add(post);
    }
    return out.take(perPage).toList();
  }

  /// §873 Pawchive random post (HAR random-post:
  /// `GET /posts/random` 302 to a post page). The
  /// redirect target is the ref; the detail API fills
  /// the post. A random creator is `/artists/random`
  /// in the Artists page instead.
  Future<Post> _pawchiveRandomPost({CancelToken? cancelToken}) async {
    final Response response;
    try {
      response = await dio.get(
        '$pawchiveBaseUrl/posts/random',
        options: Options(
          headers: {..._pawchiveHeaders, 'Accept': 'text/html'},
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(pawchiveErrorMessage(error.response?.statusCode));
    }
    final String? location = response.headers.value('location');
    final PawchiveRef? ref = location == null
        ? null
        : pawchiveRefFromUrl(
            location.startsWith('http')
                ? location
                : '$pawchiveBaseUrl$location',
          );
    if (ref == null) {
      throw UnsupportedError(
        'Pawchive random did not land on a post. '
        'Try again in a moment.',
      );
    }
    pawchiveRegisterRef(ref);
    pawchiveRegisterCreator(ref.service, ref.creatorId);
    return _getPawchive(ref.appId(), cancelToken: cancelToken);
  }

  /// §871 Pawchive creators index for the Artists page
  /// (HAR search-creator/creators): one
  /// `GET /api/v1/creators` (~16 MB, ~100k creators)
  /// cached for the run, filtered/sorted client side
  /// exactly like the site. Bounded by a generous
  /// timeout; failure is honest with retry in the page.
  static List<PawchiveCreator>? _pawchiveCreatorsCache;

  Future<List<PawchiveCreator>> pawchiveCreators({
    CancelToken? cancelToken,
    bool refresh = false,
  }) async {
    if (!_isPawchive) {
      throw UnsupportedError('The Artists index is only on Pawchive.');
    }
    if (!refresh && _pawchiveCreatorsCache != null) {
      return _pawchiveCreatorsCache!;
    }
    final Response response = await _pawchiveGet(
      '/api/v1/creators',
      cancelToken: cancelToken,
    );
    final List<PawchiveCreator> creators = pawchiveCreatorsFromJson(
      response.data,
    );
    if (creators.isEmpty) {
      throw UnsupportedError(
        'Pawchive answered the creators index without '
        'creators. Try again in a moment.',
      );
    }
    for (final PawchiveCreator creator in creators) {
      pawchiveRegisterCreator(creator.service, creator.creatorId);
    }
    _pawchiveCreatorsCache = creators;
    return creators;
  }

  /// §871 random creator (HAR random: `GET
  /// /artists/random` 302 to a creator page), as the
  /// app search token for that creator.
  Future<String> pawchiveRandomCreatorToken({CancelToken? cancelToken}) async {
    if (!_isPawchive) {
      throw UnsupportedError('Random creator is only on Pawchive.');
    }
    final Response response;
    try {
      response = await dio.get(
        '$pawchiveBaseUrl/artists/random',
        options: Options(
          headers: {..._pawchiveHeaders, 'Accept': 'text/html'},
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw UnsupportedError(pawchiveErrorMessage(error.response?.statusCode));
    }
    final String? location = response.headers.value('location');
    final RegExpMatch? match = location == null
        ? null
        : RegExp(r'/([a-z]+)/user/([^/?#]+)').firstMatch(location);
    if (match == null) {
      throw UnsupportedError(
        'Pawchive random did not land on a creator. '
        'Try again in a moment.',
      );
    }
    pawchiveRegisterCreator(match.group(1)!, match.group(2)!);
    return 'creator:${match.group(1)}:${match.group(2)}';
  }

  /// §679 IWIFTP Gallery: plain words search the whole
  /// archive through its ~search API (image/video files
  /// only); `folder:<path>` lists one folder; an empty
  /// query browses recent images (`jpg` name search,
  /// newest first) so Home paints a real grid instead of
  /// root folders. Rating e on every post; the shared
  /// prohibited filter runs on name/path signals.
  Future<List<Post>> _searchIwiftp({
    int? page,
    int? limit,
    QueryMap? query,
  }) async {
    final String tags = (query?['tags'] ?? '').trim();
    final int perPage = (limit ?? 50).clamp(1, 200);
    final int pageNumber = page ?? 1;
    try {
      final List<FileListingEntry> entries;
      final RegExpMatch? folder = RegExp(
        r'(?:^|\s)folder:(\S+)',
      ).firstMatch(tags);
      if (folder != null) {
        final String path = folder.group(1)!.replaceAll('_', ' ');
        // §701 search scope: words beside folder:<path>
        // search only inside that folder; without the
        // folder token (All folders in the tree) the
        // same words search the whole archive.
        final String words = tags
            .split(RegExp(r'\s+'))
            .where(
              (token) =>
                  token.isNotEmpty &&
                  !token.contains(':') &&
                  !token.startsWith('-'),
            )
            .join(' ');
        if (words.isNotEmpty) {
          final List<FileListingEntry> scoped = [];
          for (
            int scan = 0;
            scan < 5 && scoped.length < pageNumber * perPage;
            scan++
          ) {
            final result = await searchIwiftpFiles(
              dio,
              words,
              offset: scan * 200,
              limit: 200,
              filesOnly: true,
            );
            if (result.entries.isEmpty) break;
            scoped.addAll(
              result.entries.where(
                (entry) =>
                    entry.parentPath == path ||
                    entry.parentPath.startsWith('$path/'),
              ),
            );
          }
          entries = scoped
              .skip((pageNumber - 1) * perPage)
              .take(perPage)
              .toList();
        } else {
          // §701: root folders like Furry/Pony hold only
          // subfolders, so a direct listing painted
          // "No posts". Walk breadth-first (bounded
          // listings) collecting gallery files until this
          // page is filled; direct files come first.
          final List<FileListingEntry> collected = [];
          final List<String> queue = [
            '$iwiftpBaseUrl${path.split('/').map(Uri.encodeComponent).join('/')}/',
          ];
          int listings = 0;
          while (queue.isNotEmpty &&
              collected.length < pageNumber * perPage &&
              listings < 16) {
            final String url = queue.removeAt(0);
            listings++;
            final List<FileListingEntry> listing;
            try {
              listing = await fetchFileListing(dio, url);
            } on Object {
              if (listings == 1) rethrow;
              continue;
            }
            for (final FileListingEntry entry in listing) {
              if (entry.isFolder) {
                queue.add(entry.url);
              } else if (fileEntryFitsGallery(entry)) {
                collected.add(entry);
              }
            }
          }
          entries = collected
              .skip((pageNumber - 1) * perPage)
              .take(perPage)
              .toList();
        }
      } else {
        final String q = tags
            .split(RegExp(r'\s+'))
            .where(
              (token) =>
                  token.isNotEmpty &&
                  !token.contains(':') &&
                  !token.startsWith('-'),
            )
            .join(' ');
        final result = await searchIwiftpFiles(
          dio,
          q.isEmpty ? 'jpg' : q,
          offset: (pageNumber - 1) * perPage,
          limit: perPage,
          filesOnly: true,
        );
        entries = result.entries;
      }
      final List<Post> posts = iwiftpPostsFromEntries(entries)
          .where(
            (post) => !postIsProhibited(
              host: identity.host,
              post: post,
              headers: identity.headers,
            ),
          )
          .toList();
      for (final Post post in posts) {
        _iwiftpPosts[post.id] = post;
      }
      return posts;
    } on FileListingException catch (e) {
      throw UnsupportedError(e.message);
    } on DioException catch (e) {
      throw UnsupportedError(
        'IWIFTP did not answer'
        '${e.response?.statusCode == null ? '' : ' (HTTP ${e.response!.statusCode})'}'
        '. Check your connection and try again.',
      );
    }
  }

  /// §682 Picarto Gallery guest: public API channel
  /// videos (`user:<channel>`) and video search (plain
  /// words). Artwork/recent has no public API route, so
  /// the empty home is the honest sign-in/HAR prompt,
  /// never the generic Failed load (Okami 2026-12-18).
  Future<List<Post>> _searchPicarto({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final String? channel = picartoChannelFromTags(tags);
    final String words = picartoSearchWords(tags);
    final int pageNumber = page ?? 1;
    // §1249: account favourites via the nav link
    // the seeded hidden page serves; never a
    // guessed list route, never generic e621.
    if (tags.trim() == 'fav:me') {
      final Logger logger = Logger('PicartoGallery');
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      if (runner == null || !hasPicartoSession(identity.headers)) {
        throw UnsupportedError(
          'Los favoritos de Picarto necesitan la '
          'sesión web en la app. Reconéctala en '
          'Editar cuenta y confirma con la palomita. '
          'Sin sesión usa Bookmarks.',
        );
      }
      final int seeded = hiddenSeedCookies(identity.headers).length;
      final int storage = customHostWebStorageRawEntries(
        identity.headers,
      ).length;
      final String text;
      try {
        text = await runner(
          pageUrl: 'https://picarto.tv/',
          script: picartoFavoritesScript(pageNumber),
          seedCookies: hiddenSeedCookies(identity.headers),
          seedWebStorage: customHostWebStorageRawEntries(identity.headers),
        ).timeout(const Duration(seconds: 40));
      } on Object catch (error) {
        logger.info(
          'Picarto leg=favorites outcome='
          '${hiddenSessionFailureOutcome(error)} '
          'seeded=$seeded storage=$storage',
        );
        throw UnsupportedError(
          'Los favoritos de Picarto no cargaron con '
          'tu sesión guardada; no se borró. Toca '
          'Try again o reconecta la sesión web en '
          'Editar cuenta y confirma con la palomita.',
        );
      }
      final Object? decoded = jsonDecode(text);
      final String outcome = decoded is Map
          ? '${decoded['outcome'] ?? 'error'}'
          : 'error';
      final List<Post> all = picartoPostsFromLikedRows(
        decoded is Map ? decoded['rows'] : null,
      );
      final List<Post> posts = all
          .skip((pageNumber - 1) * 38)
          .take(38)
          .toList();
      for (final Post post in posts) {
        _picartoPosts[post.id] = post;
      }
      logger.info(
        'Picarto leg=favorites outcome=$outcome '
        'posts=${posts.length} seeded=$seeded '
        'storage=$storage',
      );
      if (outcome == 'ok' || outcome == 'empty') return posts;
      throw UnsupportedError(
        outcome == 'no-link'
            ? 'Picarto no sirvió un enlace de '
                  'favoritos en su navegación; un HAR '
                  'sanitizado de abrir tus favoritos '
                  'de la gallery los desbloquearía. '
                  'Tu sesión guardada no se borró.'
            : 'Los favoritos de Picarto necesitan '
                  'una sesión web viva; reconéctala '
                  'en Editar cuenta y confirma con '
                  'la palomita. Tu sesión guardada '
                  'no se borró.',
      );
    }
    try {
      // §696 artwork routes from Okami HARs 2026-12-18.
      final String path;
      final Map<String, dynamic> params;
      if (channel != null) {
        path = '/api/channel-gallery';
        params = {
          'first': 38,
          'page': pageNumber,
          'filter_params[channel_name]': channel,
          'order_by[field]': 'created_at',
          'order_by[order]': 'DESC',
        };
      } else if (words.isNotEmpty) {
        path = '/api/search';
        params = {
          'first': 50,
          'page': pageNumber,
          'q': words,
          'type': 'searchArtworks',
          'tag_search': false,
        };
      } else {
        path = '/api/explore-gallery';
        params = {
          'first': 38,
          'page': pageNumber,
          'order_by[field]': 'published_at',
          'order_by[order]': 'DESC',
        };
      }
      final Response response = await dio.get(
        'https://ptvintern.picarto.tv$path',
        queryParameters: params,
        options: Options(
          responseType: ResponseType.json,
          // §1204: with a saved session the artwork read
          // rides it (Bearer/cookie to ptvintern only)
          // so liked state can come back; guest stays
          // exactly the public read it was.
          headers: hasPicartoSession(identity.headers)
              ? picartoGalleryApiHeaders(identity.headers)
              : {'Accept': 'application/json'},
        ),
        cancelToken: cancelToken,
      );
      final List<Post> posts = picartoPostsFromArtwork(response.data);
      for (final Post post in posts) {
        _picartoPosts[post.id] = post;
      }
      if (posts.isNotEmpty || pageNumber > 1) return posts;
      // Honest fallback: channel videos when artwork is empty.
      if (channel != null) {
        final Response videos = await dio.get(
          'https://api.picarto.tv/api/v1/channel/name/'
          '${Uri.encodeComponent(channel)}/videos',
          options: Options(
            responseType: ResponseType.json,
            headers: {'Accept': 'application/json'},
          ),
          cancelToken: cancelToken,
        );
        return picartoPostsFromChannelVideos(videos.data, channel);
      }
      return posts;
    } on DioException catch (e) {
      throw UnsupportedError(
        'Picarto did not answer'
        '${e.response?.statusCode == null ? '' : ' (HTTP ${e.response!.statusCode})'}'
        '. $picartoGalleryHelp',
      );
    }
  }

  /// §669 Hanime Gallery: public browse/images page,
  /// channels from the search tags. No image cards in the
  /// answer (JS/sign-in wall or layout change) is an
  /// honest error, never invented results; a HAR wires
  /// the real route then. The website session, when the
  /// account has one, rides only to hanime.tv.
  Future<List<Post>> _searchHanime({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // §1364: never Home dressed as favourites.
    if (hanimeTagsAskFavourites(tags)) {
      throw UnsupportedError(
        'Hanime community images have no account '
        'favourites: the site has no like/favourite '
        'for them. Use local Bookmarks instead; your '
        'signed-in session still rides Home/search.',
      );
    }
    final Response response = await dio.get(
      hanimeImagesUrl(tags: tags, page: page ?? 1),
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept': 'text/html'},
      ),
      cancelToken: cancelToken,
    );
    final List<Post> posts = hanimePostsFromImagesPage(
      response.data.toString(),
      tags: tags,
      host: identity.host,
    );
    if (posts.isEmpty) {
      throw UnsupportedError(
        'Hanime answered browse/images without image cards '
        '(sign-in/JS wall or layout change). Sign in with '
        'the website session or capture a HAR so the real '
        'route can be wired; nothing was invented.',
      );
    }
    return posts;
  }

  // §1446: shared across client instances (keyed by
  // identity host+username below) — a per-client map
  // lost the cursor chain on every rebuild/restart
  // while the stored first page survived, so scroll
  // page 2 returned [] and «No more posts».
  static final Map<String, List<String?>> _tumblrNextHrefs = {};
  String? _tumblrCsrf;
  // §1400: signed marker of the dashboard the csrf
  // came from; guest csrf also reads present.
  bool _tumblrCsrfSigned = false;

  /// §1376: dashboard csrf for the Dio feed leg,
  /// cached per client; a 401 forces one refresh
  /// (stale token) before the hidden leg. Never
  /// logged, never persisted.
  Future<String?> _tumblrDashboardCsrf(
    String? sessionCookie, {
    bool force = false,
    CancelToken? cancelToken,
  }) async {
    if (sessionCookie == null) return null;
    if (!force && _tumblrCsrf != null) return _tumblrCsrf;
    try {
      final Response dash = await dio.get(
        'https://www.tumblr.com/dashboard',
        options: Options(
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          responseType: ResponseType.plain,
          headers: {
            'Accept': 'text/html,application/xhtml+xml',
            'Cookie': sessionCookie,
          },
        ),
        cancelToken: cancelToken,
      );
      _tumblrCsrf = tumblrCsrfTokenFromHtml(dash.data.toString());
      _tumblrCsrfSigned = tumblrDashboardSigned(
        sessionCookie: sessionCookie,
        html: dash.data.toString(),
      );
    } on Object {
      if (force) _tumblrCsrf = null;
    }
    return _tumblrCsrf;
  }

  /// §1304/§1347: connected OAuth session from the
  /// shared store — refreshed tokens persist, a failed
  /// refresh cools down, and a known-expired access
  /// token is never sent (Okami's 20:55 log burned two
  /// refresh attempts plus a guaranteed 401 per load).
  /// Values never logged; status/error code only.
  Future<TumblrOAuthSession?> _tumblrOAuth({
    bool forceRefresh = false,
  }) => tumblrOAuthSession.usable(
    dio,
    forceRefresh: forceRefresh,
    onRefreshFailed: (Object e) {
      final TumblrOAuthException? failure = e is TumblrOAuthException
          ? e
          : null;
      Logger('TumblrFeed').info(
        'TumblrFeed leg=oauth outcome=refresh-failed '
        'status=${failure?.status} '
        'error=${failure?.errorCode ?? 'unknown'} '
        'refresh=${(tumblrOAuthSession.session?.refreshToken?.isNotEmpty ?? false) ? 'present' : 'absent'}',
      );
    },
  );

  /// §1304 official API leg: Bearer only, no cookies,
  /// bounded; null = fall through to website legs.
  Future<({List<Post> posts, String? nextHref})?> _tumblrOAuthFeed(
    ({String path, Map<String, String> query}) route, {
    required int pageNumber,
    String? nextHref,
    CancelToken? cancelToken,
  }) async {
    final ({String path, Map<String, String> query})? api = tumblrOAuthApiRoute(
      route,
      page: pageNumber,
    );
    // §1326: tagged page 2+ follows the official
    // `_links.next` cursor with Bearer; offset routes
    // recompute from the page number.
    final String? cursorUrl =
        nextHref != null &&
            (nextHref.startsWith('https://api.tumblr.com/v2/') ||
                nextHref.startsWith('/v2/'))
        ? nextHref.startsWith('/v2/')
              ? 'https://api.tumblr.com$nextHref'
              : nextHref
        : null;
    if (api == null && cursorUrl == null) return null;
    for (int attempt = 0; attempt < 2; attempt++) {
      final TumblrOAuthSession? session = await _tumblrOAuth(
        forceRefresh: attempt > 0,
      );
      if (session == null) {
        // §1400: this return was silent, so Okami's
        // Android log could not tell a dead grant
        // from no OAuth on that identity at all.
        Logger('TumblrFeed').info(
          'TumblrFeed leg=oauth outcome=no-session '
          'route=${api?.path ?? route.path} page=$pageNumber '
          'oauth=${hasTumblrOAuth(identity.headers) ? 'present' : 'absent'} '
          'refreshDead=${tumblrOAuthSession.refreshDead}',
        );
        return null;
      }
      try {
        final Response response = await dio.get(
          cursorUrl ?? 'https://api.tumblr.com/v2/${api!.path}',
          queryParameters: cursorUrl == null ? api!.query : null,
          options: Options(
            sendTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 15),
            responseType: ResponseType.json,
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer ${session.accessToken}',
            },
          ),
          cancelToken: cancelToken,
        );
        final parsed = tumblrPostsFromApiJson(response.data);
        Logger('TumblrFeed').info(
          'TumblrFeed leg=oauth outcome='
          '${parsed.posts.isEmpty ? 'empty' : 'ok'} '
          'route=${api?.path ?? route.path} page=$pageNumber '
          'posts=${parsed.posts.length} attempt=$attempt',
        );
        // §1327 enmienda: tagged answers a bare list
        // with no _links cursor; its official paging
        // is `before=<oldest timestamp>`. Mint that
        // cursor here so page 2+ stays on the Bearer
        // leg instead of falling to website search
        // (401 in Okami's 19:04 log).
        if (parsed.nextHref == null &&
            parsed.posts.isNotEmpty &&
            (api?.path == 'tagged' ||
                (cursorUrl?.contains('/v2/tagged') ?? false))) {
          final String tag = api?.query['tag'] ?? route.query['query'] ?? '';
          final int before = parsed.posts
              .map((post) => post.createdAt.millisecondsSinceEpoch ~/ 1000)
              .where((ts) => ts > 0)
              .fold<int>(0, (a, b) => a == 0 || b < a ? b : a);
          if (tag.isNotEmpty && before > 0) {
            return (
              posts: parsed.posts,
              nextHref:
                  '/v2/tagged?tag=${Uri.encodeQueryComponent(tag)}'
                  '&limit=20&npf=true&before=$before',
            );
          }
        }
        return parsed;
      } on DioException catch (e) {
        Logger('TumblrFeed').info(
          'TumblrFeed leg=oauth outcome=error '
          'status=${e.response?.statusCode} '
          'route=${api?.path ?? route.path} page=$pageNumber attempt=$attempt',
        );
        if (e.response?.statusCode != 401 || attempt > 0) return null;
      }
    }
    return null;
  }

  /// §978 account like (HAR like/unlike): POST with
  /// the dashboard page csrfToken as `x-csrf`.
  Future<void> _tumblrSetLike(int postId, {required bool like}) async {
    // §1304: official API like first when OAuth is
    // connected (id + reblog_key, Bearer, confirmed
    // meta 200 only); website legs stay as fallback.
    final target = tumblrLikeTargetForPost(postId);
    // §1408: feed loads on the consumer-key/OAuth leg
    // but like did not — single JSON-map POST, string
    // id, no 401 force-refresh retry (feed §1304 has
    // one). Official write is form parameters with a
    // numeric id; retry once after a forced refresh.
    bool oauthAttempted = false;
    if (target == null) {
      Logger(
        'TumblrLike',
      ).info('TumblrLike leg=oauth outcome=no-target like=$like');
    } else {
      for (int attempt = 0; attempt < 2; attempt++) {
        final TumblrOAuthSession? oauth = await _tumblrOAuth(
          forceRefresh: attempt > 0,
        );
        if (oauth == null) {
          Logger('TumblrLike').info(
            'TumblrLike leg=oauth outcome=no-session like=$like '
            'attempt=$attempt '
            'oauth=${hasTumblrOAuth(identity.headers) ? 'present' : 'absent'} '
            'refreshDead=${tumblrOAuthSession.refreshDead}',
          );
          break;
        }
        oauthAttempted = true;
        try {
          final Response response = await dio.post(
            'https://api.tumblr.com/v2/user/${like ? 'like' : 'unlike'}',
            data: tumblrOAuthLikeForm(target),
            options: Options(
              sendTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 15),
              contentType: Headers.formUrlEncodedContentType,
              headers: {
                'Accept': 'application/json',
                'Authorization': 'Bearer ${oauth.accessToken}',
              },
              validateStatus: (status) => status != null && status < 500,
            ),
          );
          final bool ok = tumblrOAuthLikeConfirmed(
            response.statusCode,
            response.data,
          );
          Logger('TumblrLike').info(
            'TumblrLike leg=oauth outcome=${ok ? 'ok' : 'unconfirmed'} '
            'status=${response.statusCode} like=$like attempt=$attempt '
            'write=${oauth.scopes.contains('write')}',
          );
          if (ok) return;
          if (response.statusCode != 401 || attempt > 0) break;
        } on Object catch (e) {
          Logger(
            'TumblrLike',
          ).info('TumblrLike leg=oauth outcome=error like=$like');
          if (e is! DioException) rethrow;
          break;
        }
      }
    }
    // §1408: with no website session the website legs
    // below can only burn the hidden queue and end in
    // a misleading sign-in error; name the OAuth leg.
    if (oauthAttempted && !hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'Tumblr no confirmó el like con tu conexión '
        'OAuth (consumer key); reconecta OAuth en '
        'Editar cuenta y reintenta. Tu sesión guardada '
        'no se borró.',
      );
    }
    try {
      await _tumblrSetLikeDio(postId, like: like);
    } on Object catch (e) {
      if (e is! DioException && e is! UnsupportedError) rethrow;
      final bool ok = await _tumblrLikeHidden(postId, like: like);
      if (!ok) rethrow;
    }
  }

  Future<bool> _tumblrLikeHidden(int postId, {required bool like}) async {
    final Logger logger = Logger('TumblrLike');
    final target = tumblrLikeTargetForPost(postId);
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    if (target == null || runner == null) {
      logger.info('TumblrLike leg=hidden outcome=no-runner like=$like');
      return false;
    }
    try {
      final String envelope = await runner(
        pageUrl: 'https://www.tumblr.com/dashboard',
        script: tumblrLikeHiddenScript(
          id: target.id,
          placementId: target.placementId,
          reblogKey: target.reblogKey,
          blog: target.blog,
          like: like,
        ),
        waitForLoad: true,
        // §1286 sweep: like seeds session-only
        // like the feed's first attempt (§1285
        // missed this leg).
        seedCookies: hiddenSeedCookiesWithoutTransport(identity.headers),
        seedWebStorage: customHostWebStorageRawEntries(identity.headers),
      ).timeout(const Duration(seconds: 25));
      Object? decoded;
      try {
        decoded = jsonDecode(envelope);
      } on Object {
        decoded = null;
      }
      final String outcome = decoded is Map ? '${decoded['outcome']}' : 'error';
      final Object? status = decoded is Map ? decoded['status'] : 0;
      logger.info(
        'TumblrLike leg=hidden outcome=$outcome status=$status like=$like',
      );
      return outcome == 'ok';
    } on Object catch (e) {
      logger.info(
        'TumblrLike leg=hidden outcome=${hiddenSessionFailureOutcome(e)} like=$like',
      );
      return false;
    }
  }

  Future<void> _tumblrSetLikeDio(int postId, {required bool like}) async {
    final target = tumblrLikeTargetForPost(postId);
    if (target == null) {
      throw UnsupportedError(
        'That Tumblr post is not loaded yet. Open it '
        'from the feed first.',
      );
    }
    if (!hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'Tumblr like needs the website session: sign '
        'in on Tumblr in Edit account.',
      );
    }
    final Logger logger = Logger('TumblrLike');
    final String? sessionCookie = tumblrSessionCookie(identity.headers);
    try {
      final Response dash = await dio.get(
        'https://www.tumblr.com/dashboard',
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'Accept': 'text/html,application/xhtml+xml',
            if (sessionCookie != null) 'Cookie': sessionCookie,
          },
        ),
      );
      final String? csrf = tumblrCsrfTokenFromHtml(dash.data.toString());
      if (csrf == null) {
        logger.info('TumblrLike leg outcome=no-csrf like=$like');
        throw UnsupportedError(
          'Tumblr no entregó su token de sesión; '
          'reconecta la sesión web y reintenta.',
        );
      }
      final Response response = await dio.post(
        '$tumblrApiBase/user/${like ? 'like' : 'unlike'}',
        data: {
          'id': target.id,
          'placement_id': target.placementId,
          'reblog_key': target.reblogKey,
          'tumblelog_name': target.blog,
          'context': 'dashboard',
          'display_mode': 'regular',
          'tab': 'following',
        },
        options: Options(
          responseType: ResponseType.json,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': 'https://www.tumblr.com',
            'Referer': 'https://www.tumblr.com/dashboard',
            if (sessionCookie != null) 'Cookie': sessionCookie,
            'x-csrf': csrf,
          },
        ),
      );
      final Object? data = response.data;
      final bool ok =
          data is Map &&
          data['meta'] is Map &&
          (data['meta'] as Map)['status'] == 200;
      logger.info(
        'TumblrLike leg outcome=${ok ? 'ok' : 'unconfirmed'} '
        'like=$like csrf=present',
      );
      if (!ok) {
        throw UnsupportedError(
          'Tumblr did not confirm the like change; '
          'check it on Tumblr.',
        );
      }
    } on DioException catch (e) {
      logger.info(
        'TumblrLike leg outcome=error '
        'status=${e.response?.statusCode} like=$like',
      );
      rethrow;
    }
  }

  /// §660 Tumblr guest: public blog RSS. No blog chosen is
  /// an honest prompt, never the generic route's HTTP 404.
  Future<List<Post>> _searchTumblr({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // §978 (Okami 2026-12-24, 15 HAR): signed-in reads
    // the site JSON API exactly — dashboard Home,
    // trending Hot, for_you, hubs, per-type explore,
    // likes and blog posts, cursor-paginated. Guest
    // keeps the public blog RSS below.
    if (hasCustomHostSession(identity.headers) ||
        hasTumblrOAuth(identity.headers)) {
      final ({String path, Map<String, String> query})? route =
          tumblrApiRouteForTags(tags, username: identity.username);
      if (route != null) {
        final int pageNumber = page ?? 1;
        final String cacheKey =
            '${identity.host}|${identity.username}|'
            '${route.path}?${route.query}';
        String? url;
        // §1326: OAuth offset routes (dashboard/likes/
        // blog) paginate from the page number; waiting
        // for a website cursor ended the grid after
        // page 1 («No more posts», captura 19:01 CST).
        final bool oauthOffset =
            hasTumblrOAuth(identity.headers) &&
            !tumblrOAuthSession.refreshDead &&
            tumblrOAuthOffsetPaginated(route);
        if (pageNumber > 1 && !oauthOffset) {
          List<String?> chain = _tumblrNextHrefs[cacheKey] ?? const [];
          if (tumblrCursorChainMissing(chain, pageNumber)) {
            // §1446: cold chain (stored page 1, fresh
            // client) — rebuild the missing link from
            // the previous page instead of silently
            // ending the grid. Recursion is bounded by
            // the page number; a previous page with no
            // cursor is the honest end, logged.
            await _searchTumblr(
              page: pageNumber - 1,
              query: query,
              cancelToken: cancelToken,
            );
            chain = _tumblrNextHrefs[cacheKey] ?? const [];
            Logger('TumblrFeed').info(
              'TumblrFeed leg=cursor outcome='
              '${tumblrCursorChainMissing(chain, pageNumber) ? 'no-cursor' : 'chain-rebuilt'} '
              'route=${route.path} page=$pageNumber',
            );
            if (tumblrCursorChainMissing(chain, pageNumber)) {
              return const [];
            }
          }
          url = chain[pageNumber - 2];
        }
        // §985 (Okami 2026-12-24 16:28 CST: «tumblr
        // tampoco»): Dio alone answered without posts
        // on device. Like AnimeOnsen §982, the site's
        // own XHR from the hidden session standing on
        // the dashboard is the second leg — live
        // cookies, Origin/Referer and sec-fetch shape
        // the saved-header replay cannot mint. Dio
        // also sends the dashboard Referer now.
        final String fullUrl =
            url ??
            Uri.parse(
              '$tumblrApiBase/${route.path}',
            ).replace(queryParameters: route.query).toString();
        ({List<Post> posts, String? nextHref})? parsed;
        String leg = 'dio';
        // §1391: last hidden signed= marker, so the
        // final error names both reconnects when the
        // OAuth grant and the web session are both dead
        // instead of only OAuth (§1358 wording).
        bool? tumblrHiddenSigned;
        // §1304: OAuth official API first; only an
        // empty/failed answer falls to the website
        // Dio + hidden legs below.
        if (url == null ||
            url.startsWith('/v2/') ||
            url.contains('api.tumblr.com/v2/')) {
          parsed = await _tumblrOAuthFeed(
            route,
            pageNumber: pageNumber,
            nextHref: url,
            cancelToken: cancelToken,
          );
          if (parsed != null && parsed.posts.isNotEmpty) leg = 'oauth';
          // §1326: page 2+ by offset/cursor has no
          // website cursor to fall back to — replaying
          // the route would duplicate page 1. An empty
          // or failed OAuth answer ends this page
          // honestly instead.
          if (pageNumber > 1 && (oauthOffset || url != null)) {
            if (parsed == null || parsed.posts.isEmpty) {
              Logger('TumblrFeed').info(
                'TumblrFeed leg=oauth outcome='
                '${parsed == null ? 'error' : 'empty'} '
                'route=${route.path} page=$pageNumber posts=0',
              );
              return const [];
            }
            leg = 'oauth';
          }
        }
        // §1029: explicit session cookie, any
        // capitalization (PawPalz §984 belt).
        final String? sessionCookie = tumblrSessionCookie(identity.headers);
        // §1376: cookie-only Dio replay 401'd with
        // the session present; the site XHR carries
        // x-csrf too. One stale-token refresh retry,
        // then the hidden leg as before.
        for (int attempt = 0; attempt < 2; attempt++) {
          String? csrf;
          try {
            if (leg == 'oauth') throw const _TumblrOAuthAnswered();
            csrf = await _tumblrDashboardCsrf(
              sessionCookie,
              force: attempt > 0,
              cancelToken: cancelToken,
            );
            final Response response = await dio.get(
              fullUrl,
              options: Options(
                sendTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 15),
                responseType: ResponseType.json,
                headers: tumblrFeedDioHeaders(
                  sessionCookie: sessionCookie,
                  csrf: csrf,
                ),
              ),
              cancelToken: cancelToken,
            );
            parsed = tumblrPostsFromApiJson(response.data);
            if (parsed.posts.isEmpty) {
              Logger('TumblrFeed').info(
                'TumblrFeed leg=dio outcome=empty '
                'status=${response.statusCode} '
                'shape=${tumblrApiShape(response.data)} '
                'route=${route.path} page=$pageNumber '
                'csrf=${csrf != null ? 'present' : 'none'}',
              );
            }
            break;
          } on _TumblrOAuthAnswered {
            break;
          } on DioException catch (e) {
            Logger('TumblrFeed').info(
              'TumblrFeed leg=dio outcome=error '
              'status=${e.response?.statusCode} '
              'route=${route.path} page=$pageNumber '
              'attempt=$attempt '
              'csrf=${csrf != null ? 'present' : 'none'} '
              'signed=$_tumblrCsrfSigned '
              'cookie=${sessionCookie != null ? 'present' : 'none'}',
            );
            // §1400: a guest dashboard re-mints the
            // same guest csrf on force-refresh; only
            // a signed pair earns the stale-token
            // retry, the hidden leg is next either way.
            if (e.response?.statusCode != 401 ||
                csrf == null ||
                !_tumblrCsrfSigned) {
              break;
            }
          }
        }
        if (parsed == null || parsed.posts.isEmpty) {
          final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
          if (fetcher != null) {
            leg = 'hidden';
            // §1286: session-only seed first
            // (§1285), full stored jar retry only
            // if that leg fails — a headless
            // window that cannot solve a fresh
            // challenge otherwise burns readiness
            // + fetcher in skeleton.
            final List<Map<String, String>> attempts = tumblrHiddenSeedAttempts(
              identity.headers,
            );
            Map<String, String> seed = attempts.first;
            final Map<String, String> storage = customHostWebStorageRawEntries(
              identity.headers,
            );
            try {
              final WebsitePageScriptRunner? runner = websitePageScriptRunner;
              String? text;
              bool runnerAnswered = false;
              if (runner != null) {
                for (int attempt = 0; attempt < attempts.length; attempt++) {
                  seed = attempts[attempt];
                  try {
                    final String envelope = await runner(
                      pageUrl: 'https://www.tumblr.com/dashboard',
                      script: tumblrFeedHiddenScript(
                        fullUrl.startsWith('http')
                            ? fullUrl
                            : 'https://www.tumblr.com$fullUrl',
                      ),
                      waitForLoad: true,
                      // §1400: named budget reaches the
                      // executor (class §1339/§1381);
                      // caller waits beyond it.
                      timeout: tumblrHiddenRunnerTimeout,
                      seedCookies: seed,
                      seedWebStorage: storage,
                    ).timeout(tumblrHiddenCallerTimeout);
                    final Object? decoded = jsonDecode(envelope);
                    if (decoded is Map) {
                      Logger('TumblrFeed').info(
                        'TumblrFeed leg=hidden '
                        'outcome=${decoded['outcome']} '
                        'status=${decoded['status']} '
                        'csrf=${decoded['csrf']} '
                        'signed=${decoded['signed']} '
                        'retried=${decoded['retried']} '
                        'attempt=$attempt '
                        'seeded=${seed.length} '
                        'storage=${storage.length}',
                      );
                      tumblrHiddenSigned = decoded['signed'] == true;
                      if (decoded['outcome'] == 'ok') {
                        text = '${decoded['body']}';
                        runnerAnswered = true;
                        break;
                      }
                      // Answered non-ok: only the
                      // full-jar retry can beat it;
                      // on the last attempt it is
                      // the site's own answer (§1237).
                      runnerAnswered = attempt == attempts.length - 1;
                    }
                  } on Object catch (e) {
                    Logger('TumblrFeed').info(
                      'TumblrFeed leg=hidden '
                      'outcome=${hiddenSessionFailureOutcome(e)} '
                      'stage=runner route=${route.path} '
                      'attempt=$attempt '
                      'page=$pageNumber seeded=${seed.length} '
                      'storage=${storage.length}',
                    );
                  }
                }
              }
              // §1400: the generic JSON fetcher sends
              // no x-csrf (§1208) — after a runner
              // timeout it only burned 35 s more
              // skeleton. It stays for runner-less
              // surfaces only.
              if (text == null && !runnerAnswered && runner == null) {
                text = await fetcher(
                  pageUrl: 'https://www.tumblr.com/dashboard',
                  url: fullUrl.startsWith('http')
                      ? fullUrl
                      : 'https://www.tumblr.com$fullUrl',
                  seedCookies: attempts.last,
                  seedWebStorage: storage,
                  // §1237: desktop executor budget is
                  // 30 s; abandoning at 25 left the
                  // leg holding the per-host queue.
                ).timeout(const Duration(seconds: 35));
              }
              final ({List<Post> posts, String? nextHref}) hidden = text == null
                  ? (posts: const <Post>[], nextHref: null)
                  : tumblrPostsFromApiJson(jsonDecode(text));
              if (hidden.posts.isNotEmpty || parsed == null) {
                parsed = hidden;
              }
            } on Object catch (e) {
              Logger('TumblrFeed').info(
                'TumblrFeed leg=hidden '
                'outcome=${hiddenSessionFailureOutcome(e)} '
                'route=${route.path} page=$pageNumber '
                'seeded=${seed.length} storage=${storage.length}',
              );
            }
          }
        }
        if (parsed != null) {
          final List<String?> chain = List.of(
            _tumblrNextHrefs[cacheKey] ?? const [],
          );
          while (chain.length < pageNumber) {
            chain.add(null);
          }
          chain[pageNumber - 1] = parsed.nextHref;
          _tumblrNextHrefs[cacheKey] = chain;
          Logger('TumblrFeed').info(
            'TumblrFeed leg=$leg outcome='
            '${parsed.posts.isEmpty ? 'empty' : 'ok'} '
            'route=${route.path} page=$pageNumber '
            'posts=${parsed.posts.length} '
            'cookie=${sessionCookie != null ? 'present' : 'none'} '
            'seeded=${hiddenSeedCookies(identity.headers).length}',
          );
          if (parsed.posts.isNotEmpty || pageNumber > 1) {
            return parsed.posts;
          }
        }
        // §1358: invalid_grant is a dead OAuth grant,
        // not a web-session problem — name the actual
        // reconnect instead of sending Okami to the
        // website session that just saved fine.
        throw UnsupportedError(
          tumblrOAuthSession.refreshDead && tumblrHiddenSigned == false
              ? 'Tumblr OAuth ya no acepta la conexión '
                    'guardada (invalid_grant) y la sesión web '
                    'tampoco aterrizó firmada; no se borró '
                    'nada. Reconecta OAuth y la sesión web '
                    'una vez en Editar cuenta y reintenta. '
                    'Buscar user:<blog> sigue leyendo ese blog.'
              : tumblrOAuthSession.refreshDead
              ? 'Tumblr OAuth ya no acepta la conexión '
                    'guardada (invalid_grant); no se borró '
                    'nada. Reconecta OAuth una vez en '
                    'Editar cuenta y reintenta. Buscar '
                    'user:<blog> sigue leyendo ese blog.'
              : 'Tumblr no devolvió publicaciones legibles con '
                    'tu sesión guardada; no se borró. Reconecta la '
                    'sesión web en Editar cuenta y reintenta. '
                    'Buscar user:<blog> sigue leyendo ese blog.',
        );
      }
    }
    final String? blog = tumblrBlogName(
      username: identity.username,
      host: identity.host,
      tags: tags,
    );
    if (blog == null) {
      throw UnsupportedError(
        'Tumblr guest reads one public blog by its RSS: '
        'enter the blog username in Edit account (Guest '
        'only asks for that username), or search '
        'user:<blog> here for another blog. There is no '
        'anonymous global Tumblr home.',
      );
    }
    final Response response = await dio.get(
      tumblrRssUrl(blog, page ?? 1),
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept': 'application/rss+xml, text/xml'},
      ),
      cancelToken: cancelToken,
    );
    return tumblrPostsFromRss(response.data.toString(), blog: blog);
  }

  /// §660 Newgrounds guest: public latest-submissions RSS;
  /// the feed has no page 2, so it ends honestly.
  /// §762 (Okami 2026-12-19): PawPalz signed in with
  /// the saved website session showed Failed to load
  /// posts — the preset had no Gallery route, so the
  /// generic client asked pawpalz.us for a booru API.
  /// §965 (Okami 2026-12-24 HARs feed/like/categories/
  /// profiles): the signed-in JSON API is wired exactly —
  /// feed with real pagination, per-user categories
  /// (`photo user_id:<id>`, `video me`, …), profiles
  /// (`me`, `user_id:<id>` → their photos) and the
  /// account like. Free-text search keeps the §762 page
  /// fallback (no search route in the captures).
  Future<Object?> _pawpalzApiGet(
    String path, {
    Map<String, String>? query,
    CancelToken? cancelToken,
  }) async {
    Object? data;
    int? dioStatus;
    try {
      final Response response = await dio.get(
        '$pawpalzApiBase/$path',
        queryParameters: query,
        options: Options(
          responseType: ResponseType.json,
          headers: pawpalzApiHeaders(identity.headers),
        ),
        cancelToken: cancelToken,
      );
      final Object? body = response.data;
      data = body is Map ? body['data'] : null;
    } on DioException catch (e) {
      dioStatus = e.response?.statusCode;
      if (cancelToken?.isCancelled ?? false) rethrow;
    }
    final bool empty =
        data == null || (data is List && data.isEmpty) || data == '';
    if (!empty) return data;
    // §1021 (Okami 2026-12-25 19:53 CST: «Pawpalz no
    // funciona»): Dio with the saved token answered
    // no readable posts again (§965/§974/§984). The
    // HAR auth is the long x-xsrf-token alone, no
    // Cookie, so a stale/uncaptured token kills every
    // read while the site loads signed in. Second
    // leg: the site's own page script in the hidden
    // session (AnimeOnsen §982) reads the live token
    // from its Web Storage and fetches inside the
    // page; only status + token presence + body come
    // back. Covers feed, categories and profiles —
    // every _pawpalzApiGet read, not only Search.
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    if (runner == null) {
      if (dioStatus != null) {
        throw DioException(
          requestOptions: RequestOptions(path: '$pawpalzApiBase/$path'),
          response: Response(
            requestOptions: RequestOptions(path: '$pawpalzApiBase/$path'),
            statusCode: dioStatus,
          ),
          type: DioExceptionType.badResponse,
        );
      }
      return data;
    }
    Map<String, String> seed = const {};
    Map<String, String> storage = const {};
    try {
      final String url = Uri.parse(
        '$pawpalzApiBase/$path',
      ).replace(queryParameters: query).toString();
      // §1170 (Okami 2026-12-29 23:34 CST: «pawpalz
      // sigue sin funcionar» PC): §1161 seeded the
      // hidden LIKE leg, but this hidden READ leg was
      // never seeded — on PC it was born guest, its
      // storage/cookie scan found no live token, and
      // the feed died «no devolvió publicaciones
      // legibles» although the saved session exists.
      // Seed it like every other leg, and wait for
      // the page load so the SPA has written its
      // storage token before the scan.
      seed = hiddenSeedCookies(identity.headers);
      // §1193 (Okami 2026-12-30 12:06 CST: «Pawpalz aun
      // no carga» PC, build §1162–§1189): §1170 seeded
      // cookies only, but the PawPalz token lives in
      // Web Storage (HAR x-xsrf-token, no Cookie), so
      // the hidden leg still ran guest on PC — the
      // Sheezy §1181 / Tumblr §1185 / Itaku §1191 shape.
      // Seed storage too, feed and like.
      storage = customHostWebStorageRawEntries(identity.headers);
      final String envelope = await runner(
        pageUrl: 'https://www.pawpalz.us/',
        waitForLoad: true,
        // §1381: name the bound to the executor too —
        // caller-only left the 40 s default killing
        // the §1357 rescan/include legs on Android.
        timeout: pawpalzHiddenRunnerTimeout,
        seedCookies: seed,
        seedWebStorage: storage,
        script: pawpalzHiddenScript(
          url: url,
          savedToken: pawpalzXsrfTokenFromHeaders(identity.headers) ?? '',
        ),
      ).timeout(pawpalzHiddenRunnerTimeout + pawpalzQueueSlack);
      final Object? decoded = jsonDecode(envelope);
      int hiddenStatus = 0;
      bool hasToken = false;
      int hiddenTries = 0;
      int hiddenDataCount = 0;
      String hiddenLens = '';
      bool hiddenRotated = false;
      bool hiddenSigned = false;
      int hiddenMe = 0;
      String hiddenCred = '';
      Object? hiddenData;
      if (decoded is Map) {
        hiddenStatus = decoded['status'] is num
            ? (decoded['status'] as num).round()
            : 0;
        hasToken = decoded['hasToken'] == true;
        // §1349: name tries/dataCount so a 200-empty
        // leg tells wrong-token from truly empty.
        hiddenTries = decoded['tries'] is num
            ? (decoded['tries'] as num).round()
            : 0;
        hiddenDataCount = decoded['dataCount'] is num
            ? (decoded['dataCount'] as num).round()
            : 0;
        hiddenLens = decoded['lens']?.toString() ?? '';
        // §1389: rotation/signed tell stale-token from
        // seed-not-landing, never values.
        hiddenRotated = decoded['rotated'] == true;
        hiddenSigned = decoded['signed'] == true;
        hiddenMe = decoded['me'] is num ? (decoded['me'] as num).round() : 0;
        hiddenCred = decoded['cred']?.toString() ?? '';
        final Object? body = decoded['body'];
        if (body is String && body.isNotEmpty) {
          // §1170: a wall/login HTML body must read as
          // empty with its status logged, not throw
          // the leg into outcome=error with no status.
          try {
            final Object? parsed = jsonDecode(body);
            hiddenData = parsed is Map ? parsed['data'] : null;
          } on Object {
            hiddenData = null;
          }
        }
      }
      final bool hiddenEmpty =
          hiddenData == null ||
          (hiddenData is List && hiddenData.isEmpty) ||
          hiddenData == '';
      Logger('PawPalzFeed').info(
        'PawPalzFeed leg=hidden outcome='
        '${hiddenEmpty ? 'empty' : 'ok'} path=$path '
        'status=$hiddenStatus dioStatus=$dioStatus '
        'token=${hasToken ? 'present' : 'none'} '
        'tries=$hiddenTries data=$hiddenDataCount lens=$hiddenLens '
        'rotated=$hiddenRotated signed=$hiddenSigned me=$hiddenMe '
        'cred=$hiddenCred '
        'seeded=${seed.length} storage=${storage.length}',
      );
      if (!hiddenEmpty) return hiddenData;
    } on Object catch (e) {
      // §1226: name the hidden failure class/detail —
      // outcome=error alone could not tell the async
      // bridge death (§1216/§1223) from a timeout.
      Logger('PawPalzFeed').info(
        'PawPalzFeed leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(e)} path=$path '
        'dioStatus=$dioStatus seeded=${seed.length} '
        'storage=${storage.length} '
        'detail=${hiddenSessionJsErrorDetail(e)}',
      );
      if (cancelToken?.isCancelled ?? false) rethrow;
    }
    return data;
  }

  Future<int?> _pawpalzMyId(CancelToken? cancelToken) async {
    final Object? me = await _pawpalzApiGet('me', cancelToken: cancelToken);
    return me is Map ? int.tryParse('${me['id'] ?? ''}') : null;
  }

  Future<List<Post>> _searchPawpalz({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    if (!hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'PawPalz needs sign-in: its feed only answers '
        'signed-in accounts. Sign in on PawPalz itself '
        'and tap the check to save the session.',
      );
    }
    final int pageNumber = page ?? 1;
    final String tags = (query?['tags'] ?? '').trim().toLowerCase();
    final List<String> words = tags
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList();
    int? userId;
    bool mine = false;
    String? category;
    final List<String> rest = [];
    for (final String word in words) {
      if (word == 'me' || word == 'my_profile' || word == 'profile:me') {
        mine = true;
      } else if (word.startsWith('user_id:')) {
        userId = int.tryParse(word.substring('user_id:'.length));
      } else if (pawpalzProfileCategories.containsKey(word)) {
        category = word;
      } else if (word != 'profile') {
        rest.add(word);
      }
    }
    try {
      if (mine && userId == null) {
        userId = await _pawpalzMyId(cancelToken);
      }
      if (category != null || userId != null) {
        final String kind = category ?? 'photo';
        final ({String path, Map<String, String> query}) spec =
            pawpalzProfileCategories[kind]!;
        final Object? data = await _pawpalzApiGet(
          spec.path,
          query: {
            ...spec.query,
            if (userId != null) 'user_id': '$userId',
            'page': '$pageNumber',
          },
          cancelToken: cancelToken,
        );
        return pawpalzPostsFromCategoryJson(data, spec.path);
      }
      if (rest.isEmpty) {
        final Object? data = await _pawpalzApiGet(
          'feed',
          query: {'sort': 'recent', 'page': '$pageNumber'},
          cancelToken: cancelToken,
        );
        final List<Post> posts = pawpalzPostsFromFeedJson(data);
        // §974: name the feed leg, never tokens.
        Logger('PawPalzFeed').info(
          'PawPalzFeed leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
          'page=$pageNumber posts=${posts.length} '
          'xsrf=${pawpalzXsrfTokenFromHeaders(identity.headers) != null} '
          'cookie=${pawpalzSessionHasCookie(identity.headers)}',
        );
        if (posts.isNotEmpty || pageNumber > 1) return posts;
      }
    } on DioException catch (e) {
      // §974: a refused feed leg is named, then the
      // §762 page read below still gets its chance.
      Logger('PawPalzFeed').info(
        'PawPalzFeed leg outcome=error '
        'status=${e.response?.statusCode} page=$pageNumber '
        'xsrf=${pawpalzXsrfTokenFromHeaders(identity.headers) != null} '
        'cookie=${pawpalzSessionHasCookie(identity.headers)}',
      );
    }
    if (pageNumber > 1) return const [];
    final List<String> urls = [
      if (tags.isNotEmpty)
        'https://www.pawpalz.us/search?q=${Uri.encodeQueryComponent(tags)}',
      'https://www.pawpalz.us/feed',
      'https://www.pawpalz.us/',
    ];
    Object? lastError;
    for (final String url in urls) {
      try {
        final Response response = await dio.get(
          url,
          options: Options(
            responseType: ResponseType.plain,
            headers: {
              'Accept': 'text/html,application/xhtml+xml',
              // §1170: explicit deduped session cookie
              // (§984 belt) — the page fallback relied
              // on the Dio base header alone.
              if (pawpalzDedupedCookie(identity.headers) != null)
                'Cookie': pawpalzDedupedCookie(identity.headers)!,
            },
          ),
          cancelToken: cancelToken,
        );
        final List<Post> posts = pawpalzPostsFromHtml(response.data.toString());
        if (posts.isNotEmpty) return posts;
      } on DioException catch (e) {
        lastError = e;
      }
    }
    final int? status = lastError is DioException
        ? lastError.response?.statusCode
        : null;
    throw UnsupportedError(
      'PawPalz no devolvió publicaciones legibles con tu '
      'sesión guardada${status == null ? '' : ' (HTTP $status)'}; '
      'no se borró. Reconecta la sesión web en Editar '
      'cuenta y reintenta.',
    );
  }

  /// §965 account like (HAR like/unlike): POST reaction
  /// 1, DELETE with query; the response confirms
  /// `is_liked`. Log line names outcome, never tokens.
  Future<void> _pawpalzSetLike(int postId, {required bool like}) async {
    try {
      await _pawpalzSetLikeDio(postId, like: like);
    } on Object catch (e) {
      if (e is! DioException && e is! UnsupportedError) rethrow;
      final bool ok = await _pawpalzLikeHidden(postId, like: like);
      if (!ok) rethrow;
    }
  }

  Future<bool> _pawpalzLikeHidden(int postId, {required bool like}) async {
    final Logger logger = Logger('PawPalzLike');
    final target = pawpalzLikeTargetForPost(postId);
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    if (target == null || runner == null) {
      logger.info('PawPalzLike leg=hidden outcome=no-runner like=$like');
      return false;
    }
    try {
      final String envelope = await runner(
        pageUrl: 'https://www.pawpalz.us/',
        script: pawpalzLikeHiddenScript(
          type: target.type,
          itemId: target.itemId,
          like: like,
          savedToken: pawpalzXsrfTokenFromHeaders(identity.headers) ?? '',
        ),
        waitForLoad: true,
        // §1381: like twin of the feed bound above.
        timeout: pawpalzLikeHiddenRunnerTimeout,
        seedCookies: hiddenSeedCookies(identity.headers),
        seedWebStorage: customHostWebStorageRawEntries(identity.headers),
      ).timeout(pawpalzLikeHiddenRunnerTimeout + pawpalzQueueSlack);
      Object? decoded;
      try {
        decoded = jsonDecode(envelope);
      } on Object {
        decoded = null;
      }
      final String outcome = decoded is Map ? '${decoded['outcome']}' : 'error';
      final Object? status = decoded is Map ? decoded['status'] : 0;
      logger.info(
        'PawPalzLike leg=hidden outcome=$outcome status=$status like=$like',
      );
      return outcome == 'ok';
    } on Object catch (e) {
      logger.info(
        'PawPalzLike leg=hidden outcome=${hiddenSessionFailureOutcome(e)} like=$like',
      );
      return false;
    }
  }

  Future<void> _pawpalzSetLikeDio(int postId, {required bool like}) async {
    final ({String type, int itemId})? target = pawpalzLikeTargetForPost(
      postId,
    );
    if (target == null) {
      throw UnsupportedError(
        'That PawPalz post is not loaded yet. Open it '
        'from the feed first.',
      );
    }
    if (!hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'PawPalz like needs the website session: sign in '
        'on PawPalz in Edit account.',
      );
    }
    final Logger logger = Logger('PawPalzLike');
    try {
      final Response response = like
          ? await dio.post(
              '$pawpalzApiBase/like',
              data: {
                'item_id': target.itemId,
                'item_type': target.type,
                'reaction_id': 1,
              },
              options: Options(
                responseType: ResponseType.json,
                headers: pawpalzApiHeaders(identity.headers),
              ),
            )
          : await dio.delete(
              '$pawpalzApiBase/like',
              queryParameters: {
                'item_id': target.itemId,
                'item_type': target.type,
              },
              options: Options(
                responseType: ResponseType.json,
                headers: pawpalzApiHeaders(identity.headers),
              ),
            );
      final Object? data = response.data;
      final Object? inner = data is Map ? data['data'] : null;
      final bool confirmed = inner is Map && inner['is_liked'] == like;
      logger.info(
        'PawPalzLike leg outcome=${confirmed ? 'ok' : 'unconfirmed'} '
        'like=$like type=${target.type}',
      );
      if (!confirmed) {
        throw UnsupportedError(
          'PawPalz did not confirm the like change; '
          'check it on PawPalz.',
        );
      }
    } on DioException catch (e) {
      logger.info(
        'PawPalzLike leg outcome=error status=${e.response?.statusCode} '
        'like=$like type=${target.type}',
      );
      rethrow;
    }
  }

  Future<List<Post>> _searchNewgrounds({
    int? page,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    // §765 (Okami 2026-12-20 00:31 CST): query was
    // ignored and page 2+ returned empty, so every
    // section and Search repeated Home and the list
    // cut off. Each section now reads its own route
    // (HARs newgrounds-search-tag / art-popular /
    // home-categories) with real pagination.
    // §874 (Okami 2026-12-21 17:09 CST): there is no
    // Home/Hot of everything on the site, so Home
    // (newest) and Hot (views) combine every section's
    // browse/popular listing from his HARs, fitted
    // into the existing Gallery categories — Art→Image,
    // Movies→Video, Games→Web, Music+Voice+Podcasts→
    // Music — and Comics go to Pools, never Gallery.
    // Signed-in Home is no longer the /social feed:
    // that is Post Updates (`newgrounds:feed`, HAR
    // newgrounds-following-feed; its movies variant is
    // favorite-artists-movies).
    final int pageNumber = page ?? 1;
    final List<String> tokens = (query?['tags'] ?? '')
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    bool hot = false;
    bool favourites = false;
    bool following = false;
    String? artist;
    String? type;
    final List<String> terms = [];
    for (final String token in tokens) {
      final String lower = token.toLowerCase();
      if (lower.startsWith('order:')) {
        hot = lower != 'order:id' && lower != 'order:created_at';
      } else if (lower.startsWith('fav:') || lower == 'my:faves') {
        favourites = true;
      } else if (lower == 'newgrounds:feed' ||
          lower == 'following:me' ||
          lower == 'newgrounds:following') {
        following = true;
      } else if (lower.startsWith('artist:')) {
        artist = token.substring(7);
      } else if (lower.startsWith('type:')) {
        type = lower.substring(5);
      } else if (!lower.contains(':')) {
        terms.add(token);
      }
    }
    final bool signedIn = newgroundsHasSessionCookie(identity.headers);

    Future<String> fetchHtml(String url) async {
      final Response response = await dio.get(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Accept': 'text/html,application/xhtml+xml'},
        ),
        cancelToken: cancelToken,
      );
      return response.data.toString();
    }

    // §874: offset pages answer JSON {title,total,
    // content} with the cards HTML inside `content`
    // (every HAR inner=1 response); page 1 is the
    // document. Unwrap so one parser reads both.
    String unwrapListing(String body) {
      final String trimmed = body.trimLeft();
      if (!trimmed.startsWith('{')) return body;
      try {
        final Object? decoded = jsonDecode(body);
        if (decoded is Map && decoded['content'] is String) {
          return decoded['content'] as String;
        }
      } catch (_) {
        // Not JSON after all: parse as HTML.
      }
      return body;
    }

    List<Post> typed(List<Post> posts) {
      // §925: remember every card so its detail can
      // resolve a movie/audio partial by synthetic id.
      for (final Post post in posts) {
        _newgroundsPosts[post.id] = post;
      }
      if (type == null) return posts;
      return posts.where((post) {
        final String link = post.sources.firstOrNull ?? '';
        final List<String> general = post.tags['general'] ?? const [];
        return switch (type) {
          'image' || 'art' => link.contains('/art/view/'),
          'reading' || 'comics' || 'comic' =>
            link.contains('/art/view/') &&
                (general.contains('newgrounds:comics') || general.isEmpty),
          'video' || 'movies' || 'movie' =>
            link.contains('/portal/view/') &&
                !general.contains('newgrounds:games'),
          'web' ||
          'games' ||
          'game' => general.contains('newgrounds:games') || post.ext == 'swf',
          'music' ||
          'audio' ||
          'voice' ||
          'podcasts' ||
          'podcast' => link.contains('/audio/listen/'),
          _ => true,
        };
      }).toList();
    }

    // Signed-in feed pages chain through the embedded
    // continuation URL (social/feeds/lflw/.../last/<id>).
    Future<List<Post>> feedChain(String firstUrl, {String? section}) async {
      String html = await fetchHtml(firstUrl);
      for (int i = 1; i < pageNumber; i++) {
        final String? next = RegExp(
          r'https://www\.newgrounds\.com/social/feeds/[^"\s]*?/last/\d+',
        ).firstMatch(html)?.group(0);
        if (next == null) return const [];
        html = await fetchHtml('$next?___ng_design=2015&isAjaxRequest=1');
      }
      return typed(newgroundsPostsFromSocialHtml(html, section: section));
    }

    // §874: one section listing page, or the combined
    // Home/Hot/category page interleaving every section
    // behind it. A section that fails (bot wall on one
    // listing) does not empty the combined page while
    // others answer; all failing rethrows the first.
    Future<List<Post>> sectionListing(String? category) async {
      final List<NewgroundsSection> sections = newgroundsSectionsForCategory(
        category,
      );
      if (sections.isEmpty) {
        // §925 (Okami 2026-12-22 11:43 CST, Reading
        // chip): «No debe salir error en reading, por
        // que no tiene, deberia salir No Posts nada
        // mas». Comics live in Pools (§874), so the
        // Gallery Reading category is honestly empty
        // — an empty page (No posts, no Retry), never
        // a Failed-to-load error card. Real network
        // failures on sections that exist still throw
        // below.
        return const [];
      }
      final List<Object> errors = [];
      final List<List<Post>> listings = await Future.wait([
        for (final NewgroundsSection section in sections)
          () async {
            try {
              final String body = await fetchHtml(
                section.url(
                  hot: hot,
                  page: pageNumber,
                  nsfwHidden: nsfwHiddenSwitch.value,
                ),
              );
              return newgroundsPostsFromSocialHtml(
                unwrapListing(body),
                section: section.key,
              );
            } catch (e) {
              errors.add(e);
              return const <Post>[];
            }
          }(),
      ]);
      final List<Post> combined = newgroundsInterleave(listings);
      for (final Post post in combined) {
        _newgroundsPosts[post.id] = post;
      }
      if (combined.isEmpty && errors.isNotEmpty) throw errors.first;
      return combined;
    }

    try {
      if (terms.isNotEmpty) {
        // §925 (Okami 2026-12-22 11:46 CST, search
        // «furry» All: ~9 results then «No more
        // posts»): search read /search/summary, the
        // site's per-category highlights page — a
        // handful of cards, no real pagination. The
        // site's own search is per conduct
        // (/search/conduct/<art|movies|games|audio>
        // ?terms=&sort=&page=&inner=1, JSON content
        // like the §874 listings). All combines the
        // conducts interleaved like Home; a chip
        // reads only its conduct; Reading has no
        // conduct in Gallery (comics are Pools), so
        // it is honestly empty. No results is an
        // empty page (No Posts), never an error; a
        // conduct that fails does not empty All while
        // others answer, all failing rethrows.
        if (type == 'reading' || type == 'comics' || type == 'comic') {
          return const [];
        }
        final String q = Uri.encodeQueryComponent(terms.join(' '));
        final String sort = hot ? 'views-desc' : 'relevance';
        final List<({String conduct, String? section})> conducts =
            switch (type) {
              'image' || 'art' => [(conduct: 'art', section: 'art')],
              'video' ||
              'movies' ||
              'movie' => [(conduct: 'movies', section: 'movies')],
              'web' ||
              'games' ||
              'game' => [(conduct: 'games', section: 'games')],
              'music' ||
              'audio' ||
              'voice' ||
              'podcasts' ||
              'podcast' => [(conduct: 'audio', section: null)],
              _ => [
                (conduct: 'art', section: 'art'),
                (conduct: 'movies', section: 'movies'),
                (conduct: 'games', section: 'games'),
                (conduct: 'audio', section: null),
              ],
            };
        final List<Object> errors = [];
        final List<List<Post>> listings = await Future.wait([
          for (final ({String conduct, String? section}) entry in conducts)
            () async {
              try {
                final String body = await fetchHtml(
                  'https://www.newgrounds.com/search/conduct/'
                  '${entry.conduct}?terms=$q&sort=$sort'
                  // §1202: same E/T/M/A filter as the
                  // listings, or search hid Adult too.
                  '&suitabilities=${newgroundsSuitabilities(nsfwHidden: nsfwHiddenSwitch.value)}'
                  '&page=$pageNumber&inner=1',
                );
                return newgroundsPostsFromSocialHtml(
                  unwrapListing(body),
                  section: entry.section,
                );
              } catch (e) {
                errors.add(e);
                return const <Post>[];
              }
            }(),
        ]);
        final List<Post> combined = newgroundsInterleave(listings);
        if (combined.isEmpty && errors.isNotEmpty) throw errors.first;
        return typed(combined);
      }
      if (artist != null && artist.isNotEmpty) {
        if (pageNumber > 1) return const [];
        return typed(
          newgroundsPostsFromSocialHtml(
            await fetchHtml('https://$artist.newgrounds.com/art'),
            section: 'art',
          ),
        );
      }
      if (following) {
        if (!signedIn) {
          throw UnsupportedError(
            'Newgrounds Post Updates need your website '
            'session. Sign in and try again.',
          );
        }
        // §874 HARs: /social is the following feed;
        // favorite-artists-movies is its movies variant.
        final bool moviesFeed =
            type == 'video' || type == 'movies' || type == 'movie';
        return feedChain(
          moviesFeed
              ? 'https://www.newgrounds.com/social/feeds/show/'
                    'favorite-artists-movies'
              : 'https://www.newgrounds.com/social',
          section: moviesFeed ? 'movies' : null,
        );
      }
      if (favourites) {
        if (!signedIn) {
          throw UnsupportedError(
            'Newgrounds favourites need your website '
            'session. Sign in and try again.',
          );
        }
        // §1179 (Okami 2026-12-30 09:11 CST: «En
        // newgrounds no se actualizan los favoritos al
        // dar like»): the heart is the 5-star vote
        // (§938) while this list reads the site's
        // separate fave list (art only), so a liked
        // movie/audio/game — or any work the site fave
        // form did not cover — never appeared here.
        // Merge the account's known 5-star votes this
        // session (voted first, deduped by link) over
        // the site favourites; the type chip still
        // filters via typed(). No local like: every
        // merged post is a real account vote, and the
        // heart write also submits the page's own
        // favourite form when it serves one.
        List<Post> mergeVotedFive(
          List<Post> rawSite, {
          bool siteAreFavourites = false,
        }) {
          // §1235 (Okami 2026-12-30 16:18 CST: «en
          // favourites no se marcan con corazon rojo
          // las que ya tenian favoritos, solo las
          // nuevas»): the site's own favourites list
          // parsed through the generic card parser,
          // which stamps isFavorited: false, so only
          // this session's merged 5-star votes showed
          // red. Everything the account favourites
          // page itself serves IS favourited: mark it,
          // seed the shared heart state (site truth
          // wins over a stale local toggle), and cache
          // it so detail/unlike from Favorites resolve
          // the post instead of "not loaded yet". The
          // no-username fallback is the favorite-artists
          // Following feed, never marked.
          final List<Post> site = siteAreFavourites
              ? [
                  for (final Post post in rawSite)
                    post.copyWith(isFavorited: true),
                ]
              : rawSite;
          if (siteAreFavourites) {
            for (final Post post in site) {
              _newgroundsPosts[post.id] = post;
              PostFavoriteState.instance.set(
                host: identity.host,
                username: identity.username,
                postId: post.id,
                liked: true,
              );
            }
          }
          if (pageNumber > 1) return site;
          final Set<String> seen = {
            for (final Post post in site)
              if (post.sources.isNotEmpty) post.sources.first,
          };
          final List<Post> voted = [];
          for (final MapEntry<String, double> entry
              in _newgroundsVotes.entries) {
            if (entry.value != 5 || seen.contains(entry.key)) continue;
            for (final Post post in _newgroundsPosts.values) {
              if (post.sources.isNotEmpty && post.sources.first == entry.key) {
                voted.add(post.copyWith(isFavorited: true));
                break;
              }
            }
          }
          _newgroundsVoteLogger.info('NewgroundsVote leg', {
            'leg': 'favourites',
            'outcome': 'merged',
            'site': site.length,
            'voted5': voted.length,
          });
          return [...voted, ...site];
        }

        // §816 (HAR newgrounds-my-favourite-art): the
        // account's own favourites live at
        // <user>.newgrounds.com/favorites/art; the
        // favorite-artists feed is Following, not
        // Favorites. No username saved: feed fallback.
        final String? username = identity.username?.trim();
        if (username != null && username.isNotEmpty) {
          if (pageNumber > 1) return const [];
          try {
            return typed(
              mergeVotedFive(
                newgroundsPostsFromSocialHtml(
                  await fetchHtml(
                    'https://${username.toLowerCase()}.newgrounds.com'
                    '/favorites/art',
                  ),
                  section: 'art',
                ),
                siteAreFavourites: true,
              ),
            );
          } on Object {
            final List<Post> votedOnly = mergeVotedFive(const []);
            if (votedOnly.isEmpty) rethrow;
            return typed(votedOnly);
          }
        }
        return typed(
          mergeVotedFive(
            await feedChain(
              'https://www.newgrounds.com/social/feeds/show/favorite-artists',
            ),
          ),
        );
      }
      // §874 Home/Hot, combined or one existing
      // category. Comics (`type:reading`) point at
      // Pools instead of faking a Gallery listing.
      final String? category = switch (type) {
        null || 'all' => null,
        'image' || 'art' => 'image',
        'video' || 'movies' || 'movie' => 'video',
        'web' || 'games' || 'game' => 'web',
        'music' || 'audio' || 'voice' || 'podcasts' || 'podcast' => 'music',
        'reading' || 'comics' || 'comic' => 'reading',
        _ => null,
      };
      try {
        return await sectionListing(category);
      } on UnsupportedError {
        rethrow;
      } catch (_) {
        // Guest fallback: the public latest RSS still
        // answers where the listings are bot-walled
        // (§660); it is Home page 1 only, never Hot or
        // a category dressed up as the RSS.
        if (signedIn || hot || category != null || pageNumber > 1) {
          rethrow;
        }
        final Response response = await dio.get(
          newgroundsLatestRss,
          options: Options(
            responseType: ResponseType.plain,
            headers: {'Accept': 'application/rss+xml, text/xml'},
          ),
          cancelToken: cancelToken,
        );
        final String body = response.data.toString();
        if (!body.contains('<item>')) rethrow;
        return typed(newgroundsPostsFromRss(body));
      }
    } on UnsupportedError {
      rethrow;
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      throw UnsupportedError(
        status == 401 || status == 403 || status == 404
            ? (signedIn
                  ? 'Newgrounds answered HTTP $status with '
                        'your saved session. Reconnect the '
                        'website session or try again.'
                  : 'Newgrounds blocked the guest feed '
                        '(HTTP $status). Sign in with a '
                        'website session or try again.')
            : 'Newgrounds did not answer'
                  '${status == null ? '' : ' (HTTP $status)'}. '
                  'Check your connection and try again.',
      );
    }
  }

  /// §925 (Okami 2026-12-22 11:41/11:43 CST, §923–
  /// §924 on the phone: movie «Taillou and Coris 2»
  /// and podcast «The Oceanview Podcast #347» opened
  /// as their cover webp, no player): a portal/audio
  /// card is a cover-only partial; opening it
  /// resolves the media file deterministically, the
  /// reference pattern (Bilibili/HentaiLa name their
  /// stream in Dart) — first the portal's own video
  /// JSON for a movie, then the media file the
  /// portal/audio page's embed_controller names.
  /// Art/comics/games cards are already complete and
  /// return as listed. A page naming no media (bot
  /// wall, removed submission, Flash-era shape the
  /// parser misses) errors honestly with Retry and
  /// an info log naming the leg, never the cover
  /// dressed as the work.
  Future<Post> _getNewgrounds(int id, {CancelToken? cancelToken}) async {
    final Post? cached = _newgroundsPosts[id];
    if (cached == null) {
      throw UnsupportedError(
        'That Newgrounds post is not loaded yet. Open '
        'it from a Gallery search first.',
      );
    }
    // §1026: an art card that kept the cropped card
    // thumbnail (or the 1000x1000 default dimensions)
    // resolves its full image from the work page, with
    // the saved session for adult-rated art. A page
    // that names nothing keeps the card as listed —
    // never worse than the crop Okami reported.
    if (newgroundsArtNeedsDetail(cached)) {
      final String artLink = cached.sources.first;
      int? artStatus;
      try {
        final String? cookie = customHostCookieHeader(identity.headers);
        final Response response = await dio.get(
          artLink,
          options: Options(
            responseType: ResponseType.plain,
            headers: {
              'Accept': 'text/html,application/xhtml+xml',
              'Referer': artLink,
              if (cookie != null) HttpHeaders.cookieHeader: cookie,
            },
          ),
          cancelToken: cancelToken,
        );
        final art = newgroundsArtFromPageHtml(response.data.toString());
        _newgroundsLogger.info('NewgroundsMedia detail leg', {
          'kind': 'art',
          'leg': art != null ? 'page-art' : 'none',
          'outcome': art != null ? 'media' : 'no-media',
          'has_session': newgroundsHasSessionCookie(identity.headers),
          'rating': cached.rating.name,
        });
        if (art == null) return cached;
        final Post resolved = cached.copyWith(
          file: art.file,
          sample: art.preview ?? art.file,
          preview: art.preview ?? art.file,
          width: art.width ?? cached.width,
          height: art.height ?? cached.height,
          ext: Uri.tryParse(art.file)?.path.split('.').last ?? cached.ext,
        );
        _newgroundsPosts[id] = resolved;
        return resolved;
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        artStatus = e.response?.statusCode;
        _newgroundsLogger.info('NewgroundsMedia detail leg', {
          'kind': 'art',
          'leg': 'none',
          'outcome': 'no-media',
          'has_session': newgroundsHasSessionCookie(identity.headers),
          'rating': cached.rating.name,
          if (artStatus != null) 'status': artStatus,
        });
        return cached;
      }
    }
    if (!isNewgroundsPartialPost(cached)) return cached;
    final String link = cached.sources.first;
    final bool audio = link.contains('/audio/listen/');
    final String kind = audio ? 'audio' : 'portal';
    ({String url, String ext, Map<String, String?>? variants})? media;
    String leg = 'none';
    int? status;

    // §926 (Okami 2026-12-22 22:35 CST): an Adult-rated
    // movie fell to no-media with the web session active
    // while a Safe one resolved. A-rated media is
    // account/age-gated on the site (portal/video answers
    // 401 guest), so both legs now carry the saved
    // website session explicitly — whatever case its
    // header key was saved with, scoped to
    // newgrounds.com by the §901 interceptor and never
    // logged — in the site's own XHR shape (Referer the
    // portal page, X-Requested-With), not a bare Accept.
    final String? sessionCookie = customHostCookieHeader(identity.headers);
    final bool hasSession = newgroundsHasSessionCookie(identity.headers);
    Map<String, String> legHeaders(
      String accept, {
      bool xhr = false,
      String? cookie,
    }) => {
      'Accept': accept,
      'Referer': link,
      if (xhr) 'X-Requested-With': 'XMLHttpRequest',
      if ((cookie ?? sessionCookie) != null)
        HttpHeaders.cookieHeader: (cookie ?? sessionCookie)!,
    };

    final String? portalId = audio
        ? null
        : RegExp(r'/portal/view/(\d+)').firstMatch(link)?.group(1);

    Future<void> portalVideoLeg(String legName, {String? cookie}) async {
      if (portalId == null || media != null) return;
      try {
        final Response response = await dio.get(
          'https://www.newgrounds.com/portal/video/$portalId',
          options: Options(
            responseType: ResponseType.plain,
            headers: legHeaders('application/json', xhr: true, cookie: cookie),
          ),
          cancelToken: cancelToken,
        );
        Object? decoded;
        try {
          decoded = jsonDecode(response.data.toString());
        } catch (_) {
          decoded = null;
        }
        media = newgroundsMediaFromVideoJson(decoded);
        if (media != null) leg = legName;
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        status = e.response?.statusCode ?? status;
      }
    }

    await portalVideoLeg('portal-video-json');
    String? pageCookie;
    if (media == null) {
      try {
        final Response response = await dio.get(
          link,
          options: Options(
            responseType: ResponseType.plain,
            headers: legHeaders('text/html,application/xhtml+xml'),
          ),
          cancelToken: cancelToken,
        );
        // The portal page can mint the age-confirmation
        // cookie the saved session was captured without;
        // keep its Set-Cookie pairs (values never logged)
        // for one portal/video retry below.
        final List<String>? setCookies =
            response.headers[HttpHeaders.setCookieHeader];
        if (setCookies != null && setCookies.isNotEmpty) {
          final Map<String, String> jar = {
            for (final String pair in (sessionCookie ?? '').split(';'))
              if (pair.contains('='))
                pair.split('=').first.trim(): pair
                    .substring(pair.indexOf('=') + 1)
                    .trim(),
          };
          for (final String setCookie in setCookies) {
            final String pair = setCookie.split(';').first.trim();
            final int split = pair.indexOf('=');
            if (split > 0) {
              jar[pair.substring(0, split).trim()] = pair
                  .substring(split + 1)
                  .trim();
            }
          }
          pageCookie = jar.entries
              .where((entry) => entry.key.isNotEmpty && entry.value.isNotEmpty)
              .map((entry) => '${entry.key}=${entry.value}')
              .join('; ');
          if (pageCookie == sessionCookie) pageCookie = null;
        }
        final ({String url, String ext})? fromPage =
            newgroundsMediaFromPageHtml(response.data.toString(), audio: audio);
        if (fromPage != null) {
          media = (url: fromPage.url, ext: fromPage.ext, variants: null);
          leg = 'page-embed';
        }
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        status = e.response?.statusCode ?? status;
      }
    }
    if (media == null && pageCookie != null) {
      await portalVideoLeg('portal-video-json-retry', cookie: pageCookie);
    }
    _newgroundsLogger.info('NewgroundsMedia detail leg', {
      'kind': kind,
      'leg': leg,
      'outcome': media != null ? 'media' : 'no-media',
      'has_session': hasSession,
      'rating': cached.rating.name,
      if (status != null) 'status': status,
    });
    if (media == null) {
      final bool adult = cached.rating == Rating.e;
      throw UnsupportedError(
        'Newgrounds did not name a playable file for '
        'this ${audio ? 'audio' : 'movie'}'
        '${status == null ? '' : ' (HTTP $status)'}. '
        '${adult && !hasSession
            ? 'Adult-rated Newgrounds media needs your signed-in web session (Edit account). '
            : adult
            ? 'Adult-rated media also needs the age confirmation on your Newgrounds account; Reconnect the web session if it keeps failing. '
            : ''}'
        'Try again, or open it on Newgrounds.',
      );
    }
    final ({String url, String ext, Map<String, String?>? variants})
    resolvedMedia = media!;
    final bool game = resolvedMedia.ext == 'swf' || resolvedMedia.ext == 'zip';
    final List<String> general = [
      ...?cached.tags['general'],
      if (game &&
          !(cached.tags['general'] ?? const []).contains('newgrounds:games'))
        'newgrounds:games',
      if (!audio &&
          !game &&
          !(cached.tags['general'] ?? const []).contains('video'))
        'video',
      if (audio && !(cached.tags['general'] ?? const []).contains('audio'))
        'audio',
    ];
    final Post resolved = cached.copyWith(
      // A game opens its portal page (web content);
      // movie/audio play the resolved file in-app.
      file: game ? link : resolvedMedia.url,
      ext: resolvedMedia.ext,
      variants: resolvedMedia.variants,
      tags: {...cached.tags, 'general': general},
    );
    _newgroundsPosts[id] = resolved;
    return resolved;
  }

  /// §938: fetch a work page with the saved website
  /// session and discover the vote form it serves.
  /// Null form = guest/bot wall/layout change; the
  /// caller names that honestly instead of guessing a
  /// vote route the served listing HARs never showed.
  Future<
    ({
      String link,
      NewgroundsVoteForm? form,
      NewgroundsFavoriteForm? favoriteForm,
      NewgroundsPlaylistTarget? playlistTarget,
      String? cookie,
      String faveDiag,
    })
  >
  _newgroundsVoteForm(Post post, {CancelToken? cancelToken}) async {
    final String link = post.sources.isEmpty ? '' : post.sources.first;
    if (link.isEmpty) {
      throw UnsupportedError(
        'That Newgrounds post has no source link to vote on.',
      );
    }
    final String? cookie = customHostCookieHeader(identity.headers);
    final Response response = await dio.get(
      link,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'text/html,application/xhtml+xml',
          'Referer': link,
          if (cookie != null) HttpHeaders.cookieHeader: cookie,
        },
      ),
      cancelToken: cancelToken,
    );
    // §975 (419): the page GET may rotate the session /
    // XSRF cookies the form token is tied to; submitting
    // with only the stale saved cookies mismatches the
    // fresh token. Merge Set-Cookie names over the saved
    // header (values never logged) for the submit.
    final Map<String, String> jar = {};
    void addPair(String pair) {
      final int split = pair.indexOf('=');
      if (split <= 0) return;
      jar[pair.substring(0, split).trim()] = pair.substring(split + 1).trim();
    }

    for (final String pair in (cookie ?? '').split(';')) {
      addPair(pair);
    }
    for (final String setCookie
        in response.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
      addPair(setCookie.split(';').first);
    }
    return (
      link: link,
      form: newgroundsVoteFormFromPageHtml(
        response.data.toString(),
        pageUrl: link,
      ),
      // §1179: the same page fetch discovers the
      // favourite form the page serves, if any.
      favoriteForm: newgroundsFavoriteFormFromPageHtml(
        response.data.toString(),
        pageUrl: link,
      ),
      playlistTarget: newgroundsPlaylistTargetFromPageHtml(
        response.data.toString(),
      ),
      // §1374: shape counts for the no-form log.
      faveDiag: newgroundsFavoriteDiagnostics(response.data.toString()),
      cookie: jar.isEmpty
          ? cookie
          : jar.entries.map((e) => '${e.key}=${e.value}').join('; '),
    );
  }

  /// §938: the account's current star vote on [post]
  /// when the page marks it; null unvoted, guest, or
  /// unmarked. Never a local guess.
  Future<double?> newgroundsCurrentVote(
    Post post, {
    CancelToken? cancelToken,
  }) async {
    final String link = post.sources.isEmpty ? '' : post.sources.first;
    final double? known = _newgroundsVotes[link];
    if (known != null) return known;
    if (!newgroundsHasSessionCookie(identity.headers)) return null;
    try {
      final found = await _newgroundsVoteForm(post, cancelToken: cancelToken);
      final double? current = found.form?.currentStars;
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'state',
        'outcome': found.form == null
            ? 'no-form'
            : current == null
            ? 'unvoted'
            : 'voted',
        if (current != null) 'stars': current,
      });
      if (current != null) {
        _newgroundsVotes[link] = current;
        PostFavoriteState.instance.set(
          host: identity.host,
          username: identity.username,
          postId: post.id,
          liked: current == 5,
        );
      }
      return current;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'state',
        'outcome': 'network',
        if (e.response?.statusCode != null) 'status': e.response!.statusCode,
      });
      return null;
    }
  }

  /// §938: cast/change the account's star vote by
  /// submitting the form the work page itself served.
  /// The heart is this with 5 stars; there is no
  /// invented un-vote — changing the rating in the
  /// detail is what the site allows.
  Future<void> newgroundsVote(
    Post post,
    double stars, {
    CancelToken? cancelToken,
  }) async {
    if (!newgroundsHasSessionCookie(identity.headers)) {
      throw UnsupportedError(
        'Newgrounds voting needs your signed-in web '
        'session (Edit account). Guest browsing keeps '
        'working; bookmarks stay local.',
      );
    }
    final found = await _newgroundsVoteForm(post, cancelToken: cancelToken);
    final NewgroundsVoteForm? form = found.form;
    if (form == null) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'vote',
        'outcome': 'no-form',
        'stars': stars,
      });
      throw UnsupportedError(
        'Newgrounds did not serve a vote form for this '
        'work with your session (bot check or layout '
        'change). Reconnect the web session, or vote on '
        'Newgrounds; a sanitized HAR of voting one work '
        'is what unblocks this route.',
      );
    }
    final Map<String, String>? fields = form.fieldsFor(stars);
    if (fields == null) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'vote',
        'outcome': 'no-value',
        'stars': stars,
      });
      throw UnsupportedError(
        'Newgrounds does not offer a $stars-star vote '
        'for this work.',
      );
    }
    // §975: submit like the site form (urlencoded, not
    // multipart), token also as X-CSRF-TOKEN header, with
    // the page-rotated cookies; on 419 refetch the page
    // once for a fresh token/cookies and retry bounded.
    NewgroundsVoteForm activeForm = form;
    Map<String, String> activeFields = fields;
    String? activeCookie = found.cookie;
    late Response response;
    for (int attempt = 0; attempt < 2; attempt++) {
      final Options options = Options(
        responseType: ResponseType.plain,
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'Accept': 'text/html,application/xhtml+xml,application/json',
          'Referer': found.link,
          'Origin': Uri.parse(found.link).origin,
          'X-Requested-With': 'XMLHttpRequest',
          if (activeForm.csrfToken != null)
            'X-CSRF-TOKEN': activeForm.csrfToken,
          if (activeCookie != null) HttpHeaders.cookieHeader: activeCookie,
        },
        validateStatus: (status) => status != null && status < 500,
      );
      response = activeForm.method == 'GET'
          ? await dio.get(
              activeForm.action,
              queryParameters: activeFields,
              options: options,
              cancelToken: cancelToken,
            )
          : await dio.post(
              activeForm.action,
              data: activeFields,
              options: options,
              cancelToken: cancelToken,
            );
      if (response.statusCode != 419 || attempt == 1) break;
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'vote',
        'outcome': 'http-419-retry',
        'stars': stars,
        'csrf': activeForm.csrfToken == null ? 'none' : 'present',
      });
      final fresh = await _newgroundsVoteForm(post, cancelToken: cancelToken);
      final Map<String, String>? freshFields = fresh.form?.fieldsFor(stars);
      if (fresh.form == null || freshFields == null) break;
      activeForm = fresh.form!;
      activeFields = freshFields;
      activeCookie = fresh.cookie;
    }
    final int status = response.statusCode ?? 0;
    final String body = response.data.toString().toLowerCase();
    final bool challenged =
        body.contains('just a moment') ||
        body.contains('attention required') ||
        body.contains('sign in') && body.contains('password');
    _newgroundsVoteLogger.info('NewgroundsVote leg', {
      'leg': 'vote',
      'outcome': status >= 400
          ? 'http-$status'
          : challenged
          ? 'challenge-page'
          : 'ok',
      'stars': stars,
      'status': status,
    });
    if (status >= 400 || challenged) {
      throw UnsupportedError(
        'Newgrounds refused the $stars-star vote '
        '(HTTP $status). Reconnect the web session and '
        'try again, or vote on Newgrounds.',
      );
    }
    _newgroundsVotes[found.link] = stars;
    // §1179: remember the voted card so Favorites can
    // merge it even when it was opened from detail.
    _newgroundsPosts[post.id] = post.copyWith(isFavorited: stars == 5);
    PostFavoriteState.instance.set(
      host: identity.host,
      username: identity.username,
      postId: post.id,
      liked: stars == 5,
    );
    // §1179: a 5-star heart also favourites on the
    // account when the work page served a favourite
    // form, so Favorites (the site fave list) really
    // updates; best-effort after the vote landed —
    // a missing/refused fave form is logged, never
    // reported as a failed vote, and the Favorites
    // merge of known 5-star votes covers the list.
    if (stars == 5) {
      await _newgroundsSubmitFavoriteForm(
        found.favoriteForm,
        favorite: true,
        link: found.link,
        cookie: activeCookie,
        faveDiag: found.faveDiag,
        cancelToken: cancelToken,
      );
    }
    _invalidateFavoritesQueries();
  }

  /// §1179: submit the favourite form the work page
  /// served (never a guessed route), with the same
  /// page-rotated cookies/CSRF shape as the vote.
  Future<bool> _newgroundsSubmitFavoriteForm(
    NewgroundsFavoriteForm? form, {
    required bool favorite,
    required String link,
    required String? cookie,
    String? faveDiag,
    CancelToken? cancelToken,
  }) async {
    if (form == null) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'fave',
        'outcome': 'no-form',
        if (faveDiag != null) 'diag': faveDiag,
      });
      return false;
    }
    if (form.alreadyFavorited == favorite) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'fave',
        'outcome': 'already',
      });
      return true;
    }
    try {
      final Options options = Options(
        responseType: ResponseType.plain,
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'Accept': 'text/html,application/xhtml+xml,application/json',
          'Referer': link,
          'Origin': Uri.parse(link).origin,
          'X-Requested-With': 'XMLHttpRequest',
          if (form.csrfToken != null) 'X-CSRF-TOKEN': form.csrfToken,
          if (cookie != null) HttpHeaders.cookieHeader: cookie,
        },
        validateStatus: (status) => status != null && status < 500,
      );
      // §1203 HAR: favourite route verb follows the
      // desired state (POST favourite / DELETE
      // unfavourite, no body), confirmed by active.
      final bool harRoute = form.action.endsWith('/favorite');
      final String method = harRoute
          ? (favorite ? 'POST' : 'DELETE')
          : form.method;
      final Response response = method == 'GET'
          ? await dio.get(
              form.action,
              queryParameters: form.fields,
              options: options,
              cancelToken: cancelToken,
            )
          : method == 'DELETE'
          ? await dio.delete(
              form.action,
              options: options,
              cancelToken: cancelToken,
            )
          : await dio.post(
              form.action,
              data: harRoute ? null : form.fields,
              options: options,
              cancelToken: cancelToken,
            );
      final int status = response.statusCode ?? 0;
      bool? active;
      final Object? decoded = response.data;
      if (decoded is Map && decoded['active'] is bool) {
        active = decoded['active'] as bool;
      } else {
        final RegExpMatch? m = RegExp(
          r'"active"\s*:\s*(true|false)',
        ).firstMatch(decoded.toString());
        if (m != null) active = m.group(1) == 'true';
      }
      final bool ok = status < 400 && (active == null || active == favorite);
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'fave',
        'outcome': status >= 400
            ? 'http-$status'
            : ok
            ? 'ok'
            : 'unconfirmed',
        'status': status,
        'favorite': favorite,
      });
      return ok;
    } on Object catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) rethrow;
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'fave',
        'outcome': 'network',
        if (e is DioException && e.response?.statusCode != null)
          'status': e.response!.statusCode,
      });
      return false;
    }
  }

  /// §1203 HAR: set/unset the account favourite
  /// (heart unlike = DELETE favourite; vote stars
  /// are untouched). Honest error when the page
  /// serves no favourite route.
  Future<void> newgroundsSetFavorite(
    Post post, {
    required bool favorite,
    CancelToken? cancelToken,
  }) async {
    if (!newgroundsHasSessionCookie(identity.headers)) {
      throw UnsupportedError(
        'Newgrounds favourites need your signed-in web '
        'session (Edit account).',
      );
    }
    final found = await _newgroundsVoteForm(post, cancelToken: cancelToken);
    final bool ok = await _newgroundsSubmitFavoriteForm(
      found.favoriteForm,
      favorite: favorite,
      link: found.link,
      cookie: found.cookie,
      faveDiag: found.faveDiag,
      cancelToken: cancelToken,
    );
    if (!ok) {
      throw UnsupportedError(
        'Newgrounds did not confirm '
        '${favorite ? 'favouriting' : 'unfavouriting'} '
        'that work. Reconnect the web session and try '
        'again.',
      );
    }
    PostFavoriteState.instance.set(
      host: identity.host,
      username: identity.username,
      postId: post.id,
      liked: favorite,
    );
    _invalidateFavoritesQueries();
  }

  Future<
    ({
      NewgroundsPlaylistTarget target,
      String link,
      String? cookie,
      String? csrf,
    })
  >
  _newgroundsPlaylistContext(Post post, {CancelToken? cancelToken}) async {
    if (!newgroundsHasSessionCookie(identity.headers)) {
      throw UnsupportedError(
        'Newgrounds playlists need your signed-in web '
        'session (Edit account).',
      );
    }
    final found = await _newgroundsVoteForm(post, cancelToken: cancelToken);
    final NewgroundsPlaylistTarget? target = found.playlistTarget;
    if (target == null) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'playlist',
        'outcome': 'no-target',
      });
      throw UnsupportedError(
        'Newgrounds did not serve an Add to Playlist '
        'target for this work with your session.',
      );
    }
    return (
      target: target,
      link: found.link,
      cookie: found.cookie,
      csrf: found.favoriteForm?.csrfToken ?? found.form?.csrfToken,
    );
  }

  Options _newgroundsPlaylistOptions({
    required String link,
    required String? cookie,
    required String? csrf,
  }) => Options(
    responseType: ResponseType.plain,
    contentType: Headers.formUrlEncodedContentType,
    headers: {
      'Accept': 'application/json, text/html',
      'Referer': link,
      'Origin': 'https://www.newgrounds.com',
      'X-Requested-With': 'XMLHttpRequest',
      if (csrf != null) 'X-CSRF-TOKEN': csrf,
      if (cookie != null) HttpHeaders.cookieHeader: cookie,
    },
    validateStatus: (status) => status != null && status < 500,
  );

  /// §1203 HAR: suggest existing playlists. Fetches
  /// entries/create for the opaque q token first.
  Future<List<NewgroundsPlaylistOption>> newgroundsPlaylistSuggest(
    Post post,
    String terms, {
    CancelToken? cancelToken,
  }) async {
    final ctx = await _newgroundsPlaylistContext(
      post,
      cancelToken: cancelToken,
    );
    final Response page = await dio.get(
      'https://www.newgrounds.com/playlists/entries/create',
      queryParameters: {
        'type': ctx.target.type,
        'id': ctx.target.id,
        'isAjaxRequest': 1,
      },
      options: _newgroundsPlaylistOptions(
        link: ctx.link,
        cookie: ctx.cookie,
        csrf: ctx.csrf,
      ),
      cancelToken: cancelToken,
    );
    final String? q = newgroundsPlaylistSuggestToken(page.data.toString());
    if (q == null) {
      _newgroundsVoteLogger.info('NewgroundsVote leg', {
        'leg': 'playlist',
        'outcome': 'no-suggest-token',
        'status': page.statusCode ?? 0,
      });
      return const [];
    }
    final Response response = await dio.post(
      'https://www.newgrounds.com/playlists/suggest',
      data: {'terms': terms, 'q': q},
      options: _newgroundsPlaylistOptions(
        link: ctx.link,
        cookie: ctx.cookie,
        csrf: ctx.csrf,
      ),
      cancelToken: cancelToken,
    );
    Object? decoded = response.data;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } on Object {
        decoded = null;
      }
    }
    final List<NewgroundsPlaylistOption> options =
        newgroundsPlaylistOptionsFromSuggest(decoded);
    _newgroundsVoteLogger.info('NewgroundsVote leg', {
      'leg': 'playlist',
      'outcome': 'suggest',
      'status': response.statusCode ?? 0,
      'options': options.length,
    });
    return options;
  }

  /// §1203 HAR: create a playlist with this work
  /// (POST /playlists type,id,title -> 201) or add
  /// to an existing one (POST /playlists/<id>/entries
  /// type,id, per entries/create script).
  Future<void> newgroundsAddToPlaylist(
    Post post, {
    String? newTitle,
    int? playlistId,
    CancelToken? cancelToken,
  }) async {
    final ctx = await _newgroundsPlaylistContext(
      post,
      cancelToken: cancelToken,
    );
    final bool creating = playlistId == null;
    final String title = (newTitle ?? '').trim();
    if (creating && title.isEmpty) {
      throw UnsupportedError('Name the new Newgrounds playlist first.');
    }
    final Response response = await dio.post(
      creating
          ? 'https://www.newgrounds.com/playlists'
          : 'https://www.newgrounds.com/playlists/$playlistId/entries',
      data: {
        'type': ctx.target.type,
        'id': ctx.target.id,
        if (creating) 'title': title,
      },
      options: _newgroundsPlaylistOptions(
        link: ctx.link,
        cookie: ctx.cookie,
        csrf: ctx.csrf,
      ),
      cancelToken: cancelToken,
    );
    final int status = response.statusCode ?? 0;
    _newgroundsVoteLogger.info('NewgroundsVote leg', {
      'leg': 'playlist',
      'outcome': status >= 400 ? 'http-$status' : 'ok',
      'status': status,
      'creating': creating,
    });
    if (status >= 400) {
      throw UnsupportedError(
        'Newgrounds refused adding that work to a '
        'playlist (HTTP $status). Reconnect the web '
        'session and try again.',
      );
    }
  }

  /// §1179: a favourite/vote write must refresh the
  /// Favorites list instead of serving the stored
  /// page (query storage is a day): invalidate the
  /// favorites query and any fav: search page for
  /// this exact account. Guarded for test Dios with
  /// no query identity/cache.
  void _invalidateFavoritesQueries() {
    final cache = dio.queryCache;
    if (cache == null || dio.queryIdentity == null) return;
    final List<Object> key = dio.identityQueryKey('posts');
    unawaited(cache.invalidateKey([...key, 'favorites']));
    for (final String nsfw in const ['nsfw-on', 'nsfw-off']) {
      unawaited(
        cache.invalidateKey([
          ...key,
          nsfw,
        ], where: (params) => (params['tags'] ?? '').contains('fav:')),
      );
    }
  }

  /// §874: Newgrounds Comics for the Pools page
  /// (Okami 2026-12-21: «comics se va a pools») — the
  /// art browse/popular listing filtered type=comics,
  /// newest or hottest, offset-paged like the site.
  Future<List<Post>> newgroundsComics({
    bool hot = false,
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    final NewgroundsSection comics = newgroundsSections.firstWhere(
      (section) => section.key == 'comics',
    );
    final Response response = await dio.get(
      comics.url(hot: hot, page: page, nsfwHidden: nsfwHiddenSwitch.value),
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept': 'text/html,application/xhtml+xml'},
      ),
      cancelToken: cancelToken,
    );
    String body = response.data.toString();
    if (body.trimLeft().startsWith('{')) {
      try {
        final Object? decoded = jsonDecode(body);
        if (decoded is Map && decoded['content'] is String) {
          body = decoded['content'] as String;
        }
      } catch (_) {
        // Parse as HTML below.
      }
    }
    final List<Post> posts = newgroundsPostsFromSocialHtml(
      body,
      section: 'comics',
    );
    for (final Post post in posts) {
      _newgroundsPosts[post.id] = post;
    }
    return posts;
  }

  /// F-List image search (HAR 2026-12-10): one Gallery page is
  /// one character-search page (10 characters, offset paging)
  /// plus every image of those characters. The saved website
  /// session rides only to f-list.net; guest reads send just
  /// the age-warning acknowledgement.
  Future<List<Post>> _searchFList({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    // §680: Anonymous browse/search only ever gets the
    // warning/login page back, which painted as a bare
    // "No posts" + Retry. F-List Gallery needs the
    // website session; say so and offer Sign in.
    if (!hasFListSession(identity.headers)) {
      throw UnsupportedError(
        'F-List needs sign-in: character search and the '
        'gallery only answer signed-in accounts. Sign in '
        'on F-List itself and tap the check to save the '
        'session.',
      );
    }
    final String? favoritesUser = fListFavoritesUser(tags);
    final String? searchQuery = favoritesUser != null
        ? 'fav:${favoritesUser.toLowerCase()}'
        : fListGallerySearchQuery(tags);
    if (searchQuery == null) return [];
    final int pageNumber = page ?? 1;
    final Set<int> seen = _fListSeenIds.putIfAbsent(searchQuery, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _fListPendingPosts.remove(searchQuery);
      _fListRawPage[searchQuery] = 1;
    }
    // §104: drain the pending chunk queue of the raw
    // page already fetched before asking the site for
    // another one. Their profiles verify in the
    // background from the first chunk, so this usually
    // paints from cache.
    final List<Post> pending = _fListPendingPosts[searchQuery] ?? const [];
    if (pending.isNotEmpty) {
      final ({List<Post> chunk, List<Post> rest}) split = _fListChunkPosts(
        pending,
      );
      _fListPendingPosts[searchQuery] = split.rest;
      final List<Post> posts = await _fListEnrichChunk(
        split.chunk,
        split.rest,
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        _fListPosts[post.id] = post;
      }
      return posts.where((post) => seen.add(post.id)).toList();
    }
    final int rawPageNumber = _fListRawPage[searchQuery] ?? pageNumber;
    final String? cookie = customHostCookieHeader(identity.headers);
    final Map<String, String> headers = {
      HttpHeaders.cookieHeader: cookie == null || cookie.isEmpty
          ? 'warning=1'
          : 'warning=1; $cookie',
      'Referer': favoritesUser != null
          ? 'https://www.f-list.net/bookmarks.php'
          : 'https://www.f-list.net/experimental/search.php',
      // Every F-List JSON call in the HARs is an XHR; without
      // this header getBookmarks.json does not answer as the
      // bookmarks page expects (phone 2026-12-11: Favorites
      // only showed the generic "Failed to load posts").
      ...fListJsonXhrHeaders,
    };
    try {
      final List<Post> rawPosts;
      if (favoritesUser != null) {
        // Gallery Favorites = bookmarked characters' images.
        // Bookmarks belong to the signed-in account only; a
        // fav: query for someone else cannot read theirs.
        final String? own = identity.username?.trim().toLowerCase().replaceAll(
          '_',
          ' ',
        );
        if (favoritesUser.toLowerCase() != 'me' &&
            own != null &&
            favoritesUser.toLowerCase() != own) {
          throw UnsupportedError(
            'F-List bookmarks are private to the signed-in '
            'account; only your own Favorites can be shown.',
          );
        }
        if (!hasFListSession(identity.headers)) {
          // Bookmarks belong to the signed-in account; guest
          // reads only ever get the warning/login page back.
          throw UnsupportedError(
            'F-List Favorites need the saved website session. '
            'Reconnect the F-List website session in '
            'Characters sources and try again.',
          );
        }
        final ({int offset, int amount, int skip, int take}) paging =
            fListBookmarksPage(rawPageNumber);
        final Response<dynamic> bookmarks = await dio.get<dynamic>(
          'https://www.f-list.net/json/getBookmarks.json',
          queryParameters: {'offset': paging.offset, 'amount': paging.amount},
          options: Options(headers: headers),
          cancelToken: cancelToken,
        );
        final List<({String id, String name})> characters =
            fListBookmarkCharacters(
              bookmarks.data,
            ).skip(paging.skip).take(paging.take).toList();
        if (characters.isEmpty) return [];
        // Favorites is the real bookmarks list, as pools:
        // one profile-cover post per bookmarked character,
        // in bookmark order (phone 2026-12-11: every image
        // of the first 10 characters buried the 11th
        // bookmark, so a fresh like never showed; Okami
        // then asked for the pools in bookmarks with the
        // profile image as cover). The heart shows filled;
        // un-liking removes the bookmark. No linked-images
        // fetch: the cover is the profile image itself.
        rawPosts = fListBookmarkRepresentativePosts(characters);
      } else if (searchQuery.isEmpty) {
        // General image browser: 50 per page by offset.
        final Response<dynamic> browse = await dio.get<dynamic>(
          'https://www.f-list.net/experimental/gallery.php',
          queryParameters: {'offset': (rawPageNumber - 1) * 50},
          options: Options(responseType: ResponseType.plain, headers: headers),
          cancelToken: cancelToken,
        );
        rawPosts = fListGalleryPostsFromBrowseHtml('${browse.data ?? ''}');
      } else {
        final Response<dynamic> search = await dio.post<dynamic>(
          'https://www.f-list.net/json/searchCharacters2.json',
          data: {
            'offset': '${(rawPageNumber - 1) * 10}',
            'query': searchQuery,
            'online_days': 'NaN',
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: headers,
          ),
          cancelToken: cancelToken,
        );
        final List<String> ids = fListGalleryCharacterIds(search.data);
        if (ids.isEmpty) return [];
        final Response<dynamic> images = await dio.get<dynamic>(
          fListCharacterImagesUrl(ids),
          options: Options(headers: headers),
          cancelToken: cancelToken,
        );
        rawPosts = fListGalleryPostsFromImages(images.data);
      }
      _fListRawPage[searchQuery] = rawPageNumber + 1;
      final ({List<Post> chunk, List<Post> rest}) split = _fListChunkPosts(
        rawPosts,
      );
      _fListPendingPosts[searchQuery] = split.rest;
      final List<Post> posts = await _fListEnrichChunk(
        split.chunk,
        split.rest,
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        _fListPosts[post.id] = post;
      }
      return posts.where((post) => seen.add(post.id)).toList();
    } on DioException catch (e) {
      throw UnsupportedError(
        'F-List gallery did not answer (${e.type.name}'
        '${e.response?.statusCode == null ? '' : ' ${e.response!.statusCode}'}). '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    } on UnsupportedError {
      rethrow;
    } on Object catch (e) {
      // Never the bare "Failed to load posts": name the
      // failure so the next phone report is diagnosable.
      throw UnsupportedError(
        'F-List gallery answered unreadably (${e.runtimeType}). '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
  }

  /// The existing like (heart) is the F-List bookmark:
  /// liking an image bookmarks its character, un-liking
  /// removes the bookmark (Okami, 2026-12-11 — no separate
  /// Bookmark button). Idempotent: the profile is read fresh
  /// with the original session and userTrack.json is only
  /// POSTed when the served state differs; the CSRF token
  /// is transient, never stored or logged.
  Future<void> _fListSetBookmark(int postId, {required bool bookmark}) async {
    final Post? post = _fListPosts[postId];
    if (post == null || post.sources.isEmpty) {
      throw UnsupportedError(
        'Open this F-List image first so its character is '
        'known, then use the like to bookmark it.',
      );
    }
    if (!hasFListSession(identity.headers)) {
      throw UnsupportedError(
        'F-List bookmarks need the saved website session. '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
    final String profileUrl = post.sources.first;
    final String? cookie = customHostCookieHeader(identity.headers);
    final Map<String, String> headers = {
      HttpHeaders.cookieHeader: cookie == null || cookie.isEmpty
          ? 'warning=1'
          : 'warning=1; $cookie',
      'Referer': profileUrl,
      ...fListJsonXhrHeaders,
    };
    try {
      final Response<dynamic> profile = await dio.get<dynamic>(
        profileUrl,
        options: Options(responseType: ResponseType.plain, headers: headers),
      );
      final action = fListBookmarkActionFromProfileHtml(
        '${profile.data ?? ''}',
      );
      if (action.isBookmarked == bookmark) {
        _fListPosts[postId] = post.copyWith(isFavorited: bookmark);
        return;
      }
      if (action.characterId == null || action.csrf == null) {
        throw UnsupportedError(
          'F-List did not serve a bookmark action for this '
          'character. Reconnect the F-List website session '
          'in Characters sources and try again.',
        );
      }
      final Response<dynamic> response = await dio.post<dynamic>(
        'https://www.f-list.net/json/userTrack.json',
        data: {
          'dest_character_id': action.characterId,
          'csrf_token': action.csrf,
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: headers,
        ),
      );
      final Object? data = fListDecodeJson(response.data);
      final String error = data is Map ? '${data['error'] ?? ''}'.trim() : '';
      final String state = data is Map
          ? '${data['state'] ?? ''}'.trim().toLowerCase()
          : '';
      if (error.isNotEmpty || (state != 'yes' && state != 'no')) {
        throw UnsupportedError(
          'F-List bookmark failed. Reconnect the F-List '
          'website session in Characters sources and try '
          'again.',
        );
      }
      // The bookmark is the character's, so every cached
      // image of that character shares the heart state.
      for (final MapEntry<int, Post> entry in _fListPosts.entries.toList()) {
        if (entry.value.sources.isNotEmpty &&
            entry.value.sources.first == profileUrl) {
          _fListPosts[entry.key] = entry.value.copyWith(
            isFavorited: state == 'yes',
          );
        }
      }
      _fListPosts[postId] = post.copyWith(isFavorited: state == 'yes');
    } on DioException catch (e) {
      // §1373: a 429 is a rate limit, not a dead session
      // — arm the shared profile backoff and say wait,
      // never send Okami to reconnect over it.
      if (e.response?.statusCode == 429) {
        fListProfileGate.noteRateLimited(
          retryAfter: fListRetryAfter(e.response?.headers.value('retry-after')),
        );
        throw UnsupportedError(
          'F-List is rate-limiting right now. Wait a '
          'moment and try the bookmark again.',
        );
      }
      throw UnsupportedError(
        'F-List bookmark did not answer (${e.type.name}). '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
  }

  Map<String, String> _fListHeaders(String referer) {
    final String? cookie = customHostCookieHeader(identity.headers);
    return {
      HttpHeaders.cookieHeader: cookie == null || cookie.isEmpty
          ? 'warning=1'
          : 'warning=1; $cookie',
      'Referer': referer,
      // Profile/forum HTML is a navigation read. The JSON
      // XHR shape (§42) belongs to the json/ endpoints;
      // asking a profile page as XHR can serve a stripped
      // page without the kink cells (§101).
      'Accept':
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    };
  }

  /// Drops prohibited sexual-minor character pools (hard
  /// category, Okami 2026-12-12): their avatar cover must
  /// not paint in Pools or search results either.
  Future<List<FListCharacterPool>> _fListDropProhibitedPools(
    List<FListCharacterPool> pools, {
    CancelToken? cancelToken,
  }) async {
    if (pools.isEmpty) return pools;
    await _fListLoadKinkProfiles(
      {for (final FListCharacterPool pool in pools) pool.url},
      cancelToken: cancelToken,
      priority: true,
    );
    return [
      for (final FListCharacterPool pool in pools)
        if ((_fListKinkTagsCache[pool.url]?.prohibitedTags ?? const []).isEmpty)
          pool,
    ];
  }

  /// Pools page discovery for F-List (Okami, 2026-12-11):
  /// each character's linked images are that character's
  /// pool. Page 1 is bookmarked characters first (exact
  /// ids, session only — Nick is there), then characters
  /// on the general image browser, deduped by name; later
  /// pages keep walking the browser (50 thumbs per page
  /// by offset, the same paging Gallery uses), because one
  /// browser page dedupes to only a handful of characters
  /// (phone 2026-12-11: 8 pools and nothing more loaded).
  /// One side failing never hides the other, but the
  /// failure is surfaced as a warning instead of silently
  /// dropping the bookmarks; both failing is honest.
  Future<({List<FListCharacterPool> pools, bool hasMore, String? warning})>
  fListPools({
    int page = 1,
    String query = '',
    CancelToken? cancelToken,
  }) async {
    if (!_isFList) {
      throw UnsupportedError('Character pools are only on F-List.');
    }
    final int pageNumber = page < 1 ? 1 : page;
    if (query.trim().isNotEmpty) {
      return _fListPoolsSearch(
        page: pageNumber,
        query: query.trim(),
        cancelToken: cancelToken,
      );
    }
    // §104: page 1 used to await the profile of every
    // bookmarked character (50) plus the browser page
    // before painting one pool. Verify a chunk, paint,
    // verify the rest in the background; later pages
    // drain the queue before fetching more raw pages.
    // No pool cover paints unverified (§85).
    if (pageNumber <= 1) {
      _fListPendingPools = [];
      _fListPoolsRawPage = 1;
      _fListPoolsRawHasMore = false;
    }
    if (_fListPendingPools.isNotEmpty) {
      final List<FListCharacterPool> chunk = _fListPendingPools
          .take(_fListFirstChunkProfiles)
          .toList();
      _fListPendingPools = _fListPendingPools
          .skip(_fListFirstChunkProfiles)
          .toList();
      if (_fListPendingPools.isNotEmpty) {
        unawaited(
          _fListLoadKinkProfiles({
            for (final FListCharacterPool pool in _fListPendingPools) pool.url,
          }),
        );
      }
      return (
        pools: await _fListDropProhibitedPools(chunk, cancelToken: cancelToken),
        hasMore: _fListPendingPools.isNotEmpty || _fListPoolsRawHasMore,
        warning: null,
      );
    }
    final int rawPageNumber = _fListPoolsRawPage;
    final Map<String, FListCharacterPool> pools = {};
    String? warning;
    Object? firstError;
    if (rawPageNumber == 1 && hasFListSession(identity.headers)) {
      try {
        final Response<dynamic> bookmarks = await dio.get<dynamic>(
          'https://www.f-list.net/json/getBookmarks.json',
          queryParameters: {'offset': 0, 'amount': 50},
          options: Options(
            headers: _fListHeaders('https://www.f-list.net/bookmarks.php'),
          ),
          cancelToken: cancelToken,
        );
        for (final ({String id, String name}) character
            in fListBookmarkCharacters(bookmarks.data)) {
          if (character.name.isEmpty) continue;
          pools[character.name.toLowerCase()] = FListCharacterPool(
            name: character.name,
            characterId: character.id,
            bookmarked: true,
          );
        }
      } on Object catch (error) {
        firstError ??= error;
        warning = 'Bookmarked character pools could not load: $error';
      }
    }
    bool hasMore = false;
    try {
      final Response<dynamic> browse = await dio.get<dynamic>(
        'https://www.f-list.net/experimental/gallery.php',
        queryParameters: {'offset': (rawPageNumber - 1) * 50},
        options: Options(
          responseType: ResponseType.plain,
          headers: _fListHeaders(
            'https://www.f-list.net/experimental/gallery.php',
          ),
        ),
        cancelToken: cancelToken,
      );
      final List<Post> posts = fListGalleryPostsFromBrowseHtml(
        '${browse.data ?? ''}',
      );
      // A full browser page means another offset follows,
      // even when its thumbs dedupe to few characters.
      hasMore = posts.length >= 50;
      for (final FListCharacterPool pool in fListCharacterPoolsFromPosts(
        posts,
      )) {
        pools.putIfAbsent(pool.name.toLowerCase(), () => pool);
      }
    } on Object catch (error) {
      if (rawPageNumber > 1) rethrow;
      firstError ??= error;
      warning ??= 'More character pools could not load: $error';
    }
    if (pools.isEmpty && firstError != null) throw firstError;
    _fListPoolsRawPage = rawPageNumber + 1;
    _fListPoolsRawHasMore = hasMore;
    final List<FListCharacterPool> all = pools.values.toList();
    final List<FListCharacterPool> chunk = all
        .take(_fListFirstChunkProfiles)
        .toList();
    _fListPendingPools = all.skip(_fListFirstChunkProfiles).toList();
    if (_fListPendingPools.isNotEmpty) {
      unawaited(
        _fListLoadKinkProfiles({
          for (final FListCharacterPool pool in _fListPendingPools) pool.url,
        }),
      );
    }
    return (
      pools: await _fListDropProhibitedPools(chunk, cancelToken: cancelToken),
      hasMore: _fListPendingPools.isNotEmpty || hasMore,
      warning: warning,
    );
  }

  /// Pools search (Okami, 2026-12-12: searching "legoshi"
  /// found nothing because the field only filtered pools
  /// already loaded). A real character search through the
  /// site's searchCharacters2.json — the same endpoint Add
  /// character uses — offset-paged 10 at a time against the
  /// site's total; bookmarked matches are marked, never
  /// duplicated, and an empty answer is the site's own.
  Future<({List<FListCharacterPool> pools, bool hasMore, String? warning})>
  _fListPoolsSearch({
    required int page,
    required String query,
    CancelToken? cancelToken,
  }) async {
    final Set<String> bookmarkedNames = {};
    String? warning;
    if (page == 1 && hasFListSession(identity.headers)) {
      try {
        final Response<dynamic> bookmarks = await dio.get<dynamic>(
          'https://www.f-list.net/json/getBookmarks.json',
          queryParameters: {'offset': 0, 'amount': 50},
          options: Options(
            headers: _fListHeaders('https://www.f-list.net/bookmarks.php'),
          ),
          cancelToken: cancelToken,
        );
        for (final ({String id, String name}) character
            in fListBookmarkCharacters(bookmarks.data)) {
          if (character.name.isNotEmpty) {
            bookmarkedNames.add(character.name.toLowerCase());
          }
        }
      } on Object {
        // Search still answers without the bookmark marks.
        warning = 'Bookmarked marks could not load.';
      }
    }
    try {
      final int offset = (page - 1) * 10;
      final Response<dynamic> search = await dio.post<dynamic>(
        'https://www.f-list.net/json/searchCharacters2.json',
        data: {
          'offset': '$offset',
          'query': fListPoolsSearchQuery(query),
          'online_days': 'NaN',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: _fListHeaders('https://www.f-list.net/search.php'),
        ),
        cancelToken: cancelToken,
      );
      final ({List<FListCharacterPool> pools, int total}) result =
          fListCharacterPoolsFromSearch(
            search.data,
            bookmarkedNames: bookmarkedNames,
          );
      return (
        pools: await _fListDropProhibitedPools(
          result.pools,
          cancelToken: cancelToken,
        ),
        hasMore: result.pools.isNotEmpty && offset + 10 < result.total,
        warning: warning,
      );
    } on DioException catch (e) {
      throw UnsupportedError(
        'F-List character search did not answer (${e.type.name}'
        '${e.response?.statusCode == null ? '' : ' ${e.response!.statusCode}'}). '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
  }

  /// Loads one character pool whole: every image linked to
  /// that character (getCharacterImages for its exact id).
  /// A pool known only by name resolves the id from the
  /// profile page's own bookmark action — never from a
  /// name search, which would mix Nick with Another Nick
  /// Wilde.
  Future<({FListCharacterPool pool, List<Post> posts})> fListCharacterPool({
    required FListCharacterPool pool,
    CancelToken? cancelToken,
  }) async {
    if (!_isFList) {
      throw UnsupportedError('Character pools are only on F-List.');
    }
    String? characterId = pool.characterId;
    if (await _fListProfileProhibited(pool.url, cancelToken: cancelToken)) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    try {
      if (characterId == null || characterId.isEmpty) {
        final Response<dynamic> profile = await dio.get<dynamic>(
          pool.url,
          options: Options(
            responseType: ResponseType.plain,
            headers: _fListHeaders(pool.url),
          ),
          cancelToken: cancelToken,
        );
        characterId = fListBookmarkActionFromProfileHtml(
          '${profile.data ?? ''}',
        ).characterId;
        if (characterId == null || characterId.isEmpty) {
          throw UnsupportedError(
            'F-List did not serve ${pool.name}\'s character id. '
            'Reconnect the F-List website session in Characters '
            'sources and try again.',
          );
        }
      }
      final Response<dynamic> images = await dio.get<dynamic>(
        fListCharacterImagesUrl([characterId]),
        options: Options(headers: _fListHeaders(pool.url)),
        cancelToken: cancelToken,
      );
      final FListCharacterPool resolved = pool.copyWith(
        characterId: characterId,
      );
      // Cover and first image are the profile image
      // (Okami, 2026-12-11), then the linked images.
      // §125: pool posts carry the profile enrichment too
      // (the prohibited check above already cached it);
      // unenriched they overwrote the enriched cache and
      // their detail showed no tags/description.
      final List<Post> posts = await _fListEnrichKinks(
        fListCharacterPoolPostsWithProfile(
          fListCharacterPoolPosts(
            fListGalleryPostsFromImages(images.data),
            pool.name,
          ),
          resolved,
        ),
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        _fListPosts[post.id] = post;
      }
      return (pool: resolved.copyWith(count: posts.length), posts: posts);
    } on DioException catch (e) {
      throw UnsupportedError(
        'F-List character pool did not answer (${e.type.name}'
        '${e.response?.statusCode == null ? '' : ' ${e.response!.statusCode}'}). '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
  }

  // ----------------------------------------------------------------
  // BOOTH
  // ----------------------------------------------------------------

  Future<Post> _getBooth(int id, {CancelToken? cancelToken}) async {
    // A multi-image item's image pages carry synthetic
    // negative ids; the detail JSON serves every image.
    final ({int itemId, int page})? imagePage = boothDecodeItemImagePostId(id);
    final int itemId = imagePage?.itemId ?? id;
    Post post;
    try {
      // Detail JSON (HAR open-post/music-post): shop, tags,
      // wish state and music sound/tracks.
      final Object? json = await boothJsonGet(
        dio,
        '$boothBaseUrl/en/items/$itemId.json',
        cancelToken: cancelToken,
      );
      post = boothPostFromDetailJson(
        json,
        id: itemId,
        listPost: _boothPosts[itemId],
        page: imagePage?.page ?? 0,
      );
    } on Object {
      if (imagePage != null) rethrow;
      final String html = await boothHtmlGet(
        dio,
        boothItemUrl(itemId),
        cancelToken: cancelToken,
      );
      post = boothPostFromDetailHtml(
        html,
        id: itemId,
        listPost: _boothPosts[itemId],
      );
    }
    _boothPosts[post.id] = post;
    return post;
  }

  Future<void> _boothSetWish(int postId) async {
    // An image page wishes its item.
    final int itemId = boothDecodeItemImagePostId(postId)?.itemId ?? postId;
    ({int count, bool wished}) result;
    try {
      result = await boothAddToWishList(dio, itemId);
    } on Object {
      // §1198: Dio wish died (walled/session in
      // storage); retry in the hidden website session
      // seeded cookies + Web Storage, BOOTH only.
      final Logger logger = Logger('BoothLike');
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      if (runner == null) rethrow;
      final Map<String, String> seed = boothSeedCookies(identity.headers);
      final Map<String, String> storage = customHostWebStorageRawEntries(
        identity.headers,
      );
      final String envelope = await runner(
        pageUrl: boothItemUrl(itemId),
        script: boothWishHiddenScript(itemId),
        waitForLoad: true,
        seedCookies: seed,
        seedWebStorage: storage,
        // §1329: caller bound covers desktop readiness
        // (~30 s) + script fetch, class §1316.
      ).timeout(const Duration(seconds: 55));
      final hidden = boothWishHiddenOutcome(envelope);
      logger.info(
        'BoothLike leg=hidden outcome=${hidden.outcome} '
        'status=${hidden.status} signed=${hidden.signed} '
        'seeded=${seed.length} storage=${storage.length}',
      );
      if (hidden.outcome != 'ok' || !hidden.wished) {
        // §1268: name the real fix instead of the generic
        // Failed toast — a guest plaza jar (§1259) can
        // never wish; reconnecting BOOTH's own link with
        // the §1268 capture proof saves the signed jar.
        // §1329: a 401 on a page with no sign-in proof is
        // that same guest jar, named as such.
        throw UnsupportedError(
          'BOOTH did not confirm the wish'
          '${hidden.status == null ? '' : ' (HTTP ${hidden.status})'}'
          '${hidden.outcome == 'guest' || (hidden.status == 401 && !hidden.signed) ? ': the saved BOOTH session is not signed in' : ''}. '
          'Reconnect the BOOTH website session (its own '
          'link in Edit account), then try again. Your '
          'saved session was not deleted.',
        );
      }
      result = (count: hidden.count, wished: hidden.wished);
    }
    if (!result.wished) {
      throw UnsupportedError(
        'BOOTH did not confirm the wish; reconnect '
        'the BOOTH website session and try again.',
      );
    }
    final Post? cached = _boothPosts[postId];
    if (cached != null) {
      _boothPosts[postId] = cached.copyWith(
        favCount: result.count,
        isFavorited: result.wished,
      );
    }
  }

  /// BOOTH search: empty is the newest item listing,
  /// `order:rank` popularity (Hot), words a keyword search,
  /// `user:<shop>` that creator's shop. Pagination is the
  /// site's `page=N`, deduped across the walk.
  Future<List<Post>> _searchBooth({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    final BoothSearchQuery translated = boothSearchQuery(
      nsfwHiddenSwitch.value ? danbooruSafeOnlyTags(tags) : tags,
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == BoothQueryKind.item) {
      if (pageNumber > 1) return [];
      return [await _getBooth(translated.itemId!, cancelToken: cancelToken)];
    }
    final String url = boothListingUrl(translated, page: pageNumber);
    final String key = boothListingUrl(translated, page: 1);
    final Set<int> seen = _boothSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) seen.clear();
    bool boothAgeGate = false;
    List<Post> posts;
    try {
      posts = switch (translated.kind) {
        BoothQueryKind.favorites => await boothWishListPosts(
          dio,
          page: pageNumber,
          cancelToken: cancelToken,
          seedCookies: boothSeedCookies(identity.headers),
          seedWebStorage: customHostWebStorageRawEntries(identity.headers),
        ),
        BoothQueryKind.history =>
          pageNumber > 1
              ? const <Post>[]
              : boothPostsFromItemListJson(
                  await boothJsonGet(dio, url, cancelToken: cancelToken),
                ),
        BoothQueryKind.following => boothPostsFromHtml(
          await boothHtmlGet(dio, url, cancelToken: cancelToken),
        ),
        BoothQueryKind.library =>
          pageNumber > 1
              ? const <Post>[]
              : boothPostsFromLibraryHtml(
                  await boothHtmlGet(dio, url, cancelToken: cancelToken),
                ),
        _ => await () async {
          final String html = await boothHtmlGet(
            dio,
            url,
            cancelToken: cancelToken,
          );
          boothAgeGate = isBoothAgeGateHtml(html);
          // The gate's recommended safe cards are not the
          // listing (phone 2026-12-11 night: a dozen cards,
          // then "No more posts").
          return boothAgeGate
              ? const <Post>[]
              : boothPostsFromHtml(html, shop: translated.shop);
        }(),
      };
    } on BoothException catch (e) {
      // §1145 (Okami, 2026-12-28 12:22 CST, PC): Home
      // answered HTTP 403 with the saved BOOTH session
      // and died there — the guest retry below only ran
      // on an empty listing, never on the throw, and
      // only Favorites/profile tried the live embedded
      // session. Retry once inside that session (its
      // own booth.pm cookies, §1138), then as guest for
      // public listings; the saved session is never
      // deleted and the honest error still names the
      // reconnect when both legs wall.
      if ((e.statusCode != 401 && e.statusCode != 403) ||
          translated.kind == BoothQueryKind.favorites ||
          (cancelToken?.isCancelled ?? false)) {
        rethrow;
      }
      posts = const [];
      final String? document = await boothHiddenDocument(
        url,
        status: e.statusCode,
        seedCookies: boothSeedCookies(identity.headers),
        seedWebStorage: customHostWebStorageRawEntries(identity.headers),
      );
      if (document != null) {
        boothAgeGate = isBoothAgeGateHtml(document);
        posts = switch (translated.kind) {
          BoothQueryKind.history => boothPostsFromItemListJson(
            boothJsonFromDocument(document),
          ),
          BoothQueryKind.library => boothPostsFromLibraryHtml(document),
          _ =>
            boothAgeGate
                ? const <Post>[]
                : boothPostsFromHtml(document, shop: translated.shop),
        };
      }
      if (posts.isEmpty &&
          translated.kind != BoothQueryKind.following &&
          translated.kind != BoothQueryKind.library &&
          translated.kind != BoothQueryKind.history &&
          translated.rating != 'e') {
        // Public listing: the saved cookie itself may be
        // what BOOTH walls. Real guest, session untouched.
        try {
          final String html = await boothHtmlGet(
            dio,
            url,
            cancelToken: cancelToken,
            guest: true,
          );
          boothAgeGate = isBoothAgeGateHtml(html);
          posts = boothAgeGate
              ? const []
              : boothPostsFromHtml(html, shop: translated.shop);
        } on BoothException {
          // Both legs walled: honest error below.
        }
      }
      if (posts.isEmpty) throw e;
    }
    final bool boothListingKind =
        translated.kind != BoothQueryKind.favorites &&
        translated.kind != BoothQueryKind.following &&
        translated.kind != BoothQueryKind.library &&
        translated.kind != BoothQueryKind.history;
    if ((posts.isEmpty || boothAgeGate) && boothListingKind) {
      // The adult=include listing answers the age gate when
      // the confirmation cookie is missing — without a
      // session (phone 2026-12-11) and still with one after
      // signing in on BOOTH itself. The request now carries
      // adult=t (boothAdultCookieName), so this is the
      // fallback if BOOTH still gates: the safe listing is
      // public, serve its same page instead of an empty
      // error or a one-page home, session or not. An
      // explicit rating:e search is not silently downgraded
      // to safe items the rating filter would drop anyway.
      final String safeUrl = url
          .replaceAll('&adult=include', '')
          .replaceAll('&adult=only', '')
          .replaceAll('?adult=include&', '?')
          .replaceAll('?adult=only&', '?');
      if (safeUrl != url && translated.rating != 'e') {
        final String html = await boothHtmlGet(
          dio,
          safeUrl,
          cancelToken: cancelToken,
        );
        boothAgeGate = isBoothAgeGateHtml(html);
        posts = boothAgeGate
            ? const []
            : boothPostsFromHtml(html, shop: translated.shop);
      }
      if (posts.isEmpty &&
          translated.rating != 'e' &&
          hasPixivFamilySession(identity.headers, 'booth.pm')) {
        // Still empty with the saved session: the session
        // cookie itself may be what BOOTH walls. The public
        // listing needs no cookie — retry as a real guest,
        // stored session untouched, instead of reporting an
        // empty shop.
        final String html = await boothHtmlGet(
          dio,
          safeUrl,
          cancelToken: cancelToken,
          guest: true,
        );
        boothAgeGate = isBoothAgeGateHtml(html);
        posts = boothAgeGate
            ? const []
            : boothPostsFromHtml(html, shop: translated.shop);
      }
    }
    if (posts.isEmpty && pageNumber <= 1) {
      throw BoothException(switch (translated.kind) {
        BoothQueryKind.favorites =>
          'Your BOOTH wish list is empty. If it should not '
              'be, connect the BOOTH website session (its '
              'own link in Edit account).',
        BoothQueryKind.following =>
          'No followed BOOTH shops with items. If there '
              'should be, connect the BOOTH website session '
              '(its own link in Edit account).',
        BoothQueryKind.library =>
          'Your BOOTH library has no downloadable items '
              'yet (bought/gift/free downloads live there).',
        BoothQueryKind.history =>
          'No recently viewed BOOTH items. If there should '
              'be, connect the BOOTH website session (its '
              'own link in Edit account).',
        _ =>
          hasPixivFamilySession(identity.headers, 'booth.pm')
              ? 'BOOTH served no items for this listing, even '
                    'signed in and as guest. The shop may be '
                    'empty, the search may have no results, or '
                    'BOOTH may be holding its adult age '
                    'confirmation — connect the BOOTH website '
                    'session (its own link in Edit account) '
                    'and confirm it there.'
              : 'BOOTH served no items and no BOOTH session '
                    'is saved for it. Connect the BOOTH '
                    'website session (its own link in Edit '
                    'account), then try again.',
      });
    }
    for (final Post post in posts) {
      final Post? cached = _boothPosts[post.id];
      if (cached == null || isBoothPartialPost(cached)) {
        _boothPosts[post.id] = post;
      }
    }
    return posts
        .where(
          (post) =>
              translated.rating == null ||
              post.rating.name == translated.rating,
        )
        .where((post) => seen.add(post.id))
        .toList();
  }

  // ----------------------------------------------------------------
  // anthro.art
  // ----------------------------------------------------------------

  /// One anthro.art post detail (`GET /p/<id>/`), merged onto
  /// the cached list post when there is one (rating upgrade,
  /// counts, description, author, date).
  Future<Post> _getAnthroArt(int id, {CancelToken? cancelToken}) async {
    final String html = await anthroArtHtmlGet(
      dio,
      anthroArtPostUrl(id),
      cancelToken: cancelToken,
    );
    final Post post = anthroArtPostFromDetailHtml(
      html,
      id: id,
      listPost: _anthroArtPosts[id],
    );
    _anthroArtPosts[id] = post;
    return post;
  }

  /// anthro.art search: empty query is the plain `/posts/` list
  /// (newest first), plain words are the site's `tags=` search,
  /// `user:`/`uploader:`/`artist:` is that user's gallery, and
  /// `id:` is one detail. Pagination is the site's 0-based
  /// `pageno=` (app page 1 sends no `pageno`), deduped by post
  /// id across the walk because new posts shift the windows.
  Future<Post> _getItch(int id, {CancelToken? cancelToken}) async {
    final ({int gameId, int page})? shot = itchDecodeScreenshotPostId(id);
    final int gameId = shot?.gameId ?? id;
    final Post? cached =
        _itchPosts[gameId] ??
        _itchPosts[id] ??
        itchKnownPost(gameId) ??
        itchKnownPost(id);
    final String? url =
        itchGameRefUrl(id) ??
        cached?.sources.firstOrNull ??
        itchGameRefUrl(gameId);
    if (url == null) {
      throw const ItchException(
        'That itch.io project is not loaded yet. Open it '
        'from a Gallery search first.',
      );
    }
    final String html = await itchHtmlGet(dio, url, cancelToken: cancelToken);
    final Post post = itchPostFromDetailHtml(
      html,
      url: url,
      listPost: cached,
      page: shot?.page ?? 0,
    );
    _itchPosts[gameId > 0 ? gameId : post.id] = post;
    _itchPosts[post.id] = post;
    return post;
  }

  Future<List<Post>> _searchItch({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final ItchSearchQuery translated = itchSearchQuery(query?['tags'] ?? '');
    final int pageNumber = page ?? 1;
    if (translated.kind == ItchQueryKind.collection ||
        translated.kind == ItchQueryKind.favorites) {
      final String? apiKey = itchApiKey(identity.headers);
      if (apiKey == null) {
        throw const ItchException(
          'itch.io collections need sign-in: add your '
          'username and your own API key in Edit account. '
          'Guest browsing keeps working without it.',
        );
      }
      final int collectionId =
          translated.collectionId ??
          (await itchFavoritesCollection(
            dio,
            apiKey: apiKey,
            cancelToken: cancelToken,
          )).id;
      // §505: Pool order off = order:new, sorted for real
      // across the whole collection, never faked.
      final bool newestFirst = (query?['tags'] ?? '').contains('order:new');
      final List<Post> posts;
      if (newestFirst) {
        final List<Post> all = [];
        for (int apiPage = 1; ; apiPage++) {
          final List<Post> batch = await itchApiCollectionGames(
            dio,
            apiKey: apiKey,
            collectionId: collectionId,
            page: apiPage,
            perPage: 500,
            markFavorited: translated.kind == ItchQueryKind.favorites,
            cancelToken: cancelToken,
          );
          all.addAll(batch);
          if (batch.length < 500) break;
        }
        all.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final int start = (pageNumber - 1) * 100;
        posts = start >= all.length
            ? const []
            : all.sublist(start).take(100).toList();
      } else {
        posts = await itchApiCollectionGames(
          dio,
          apiKey: apiKey,
          collectionId: collectionId,
          page: pageNumber,
          markFavorited: translated.kind == ItchQueryKind.favorites,
          cancelToken: cancelToken,
        );
      }
      for (final Post post in posts) {
        _itchPosts[post.id] = post;
      }
      return posts;
    }
    if (translated.kind == ItchQueryKind.feed &&
        translated.feedPath == '/my-feed' &&
        !hasItchSession(identity.headers) &&
        !hasItchSession(
          dio.options.headers.map((key, value) => MapEntry(key, '$value')),
        )) {
      throw const ItchException(
        'itch.io follows need the website session: sign in '
        'on itch.io in Edit account. Guest browsing keeps '
        'working without it.',
      );
    }
    final String key = itchListingUrl(translated, page: 1);
    final Set<int> seen = _itchSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _itchFeedCursors.remove(key);
    }
    // §977 HAR: page 2+ is JSON content (listings page=N,
    // feed from_event=cursor), not a repeated document.
    // §1024: Reading merges comics + books listings.
    final List<ItchSearchQuery> listings = [
      translated,
      for (final String extra in translated.alsoPaths)
        ItchSearchQuery(kind: translated.kind, path: extra),
    ];
    final List<Post> posts = [];
    for (final ItchSearchQuery listing in listings) {
      posts.addAll(
        await _itchListingPage(listing, pageNumber, key, cancelToken),
      );
    }
    for (final Post post in posts) {
      _itchPosts[post.id] = post;
    }
    return posts.where((post) => seen.add(post.id)).toList();
  }

  Future<List<Post>> _itchListingPage(
    ItchSearchQuery translated,
    int pageNumber,
    String key,
    CancelToken? cancelToken,
  ) async {
    final List<Post> posts;
    // §986: search paginates as HTML (?q=…&page=N); the
    // JSON listing form answers empty there, truncating
    // search at page 1 (12 cards, then No more posts).
    if (pageNumber > 1 &&
        translated.kind != ItchQueryKind.creator &&
        translated.kind != ItchQueryKind.search) {
      final String base = itchListingUrl(translated, page: 1);
      final String sep = base.contains('?') ? '&' : '?';
      final String url = translated.kind == ItchQueryKind.feed
          ? '$base${sep}format=json&from_event=${_itchFeedCursors[key] ?? 0}'
          : '$base${sep}format=json&page=$pageNumber';
      final Object? data = await itchJsonGet(
        dio,
        url,
        cancelToken: cancelToken,
      );
      final ({List<Post> posts, int? nextCursor}) parsed =
          itchPostsFromListingJson(data, creator: translated.creator);
      if (parsed.nextCursor != null) {
        _itchFeedCursors[key] = parsed.nextCursor!;
      }
      posts = parsed.posts;
    } else {
      final String url = itchListingUrl(translated, page: pageNumber);
      final String html = await itchHtmlGet(dio, url, cancelToken: cancelToken);
      posts = itchPostsFromHtml(html, creator: translated.creator);
      final int? cursor = itchFeedCursorFromHtml(html);
      if (cursor != null) _itchFeedCursors[key] = cursor;
    }
    return posts;
  }

  Future<List<Post>> _searchAnthroArt({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final AnthroArtSearchQuery translated = anthroArtSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == AnthroArtQueryKind.post) {
      if (pageNumber > 1) return [];
      return [
        await _getAnthroArt(translated.postId!, cancelToken: cancelToken),
      ];
    }
    final String url = switch (translated.kind) {
      AnthroArtQueryKind.user => anthroArtGalleryUrl(translated.username!),
      _ => '$anthroArtBaseUrl/posts/',
    };
    final String key = '$url|${translated.tags}|${translated.rating}';
    final Set<int> seen = _anthroArtSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) seen.clear();
    final String html = await anthroArtHtmlGet(
      dio,
      url,
      queryParameters: {
        if (translated.kind == AnthroArtQueryKind.list &&
            translated.tags.isNotEmpty)
          'tags': translated.tags,
        if (pageNumber > 1) 'pageno': pageNumber - 1,
      },
      cancelToken: cancelToken,
    );
    final ({List<Post> posts, bool hasNextPage, List<AnthroArtTag> tags})
    parsed = anthroArtListPageFromHtml(html);
    for (final Post post in parsed.posts) {
      _anthroArtPosts[post.id] = post;
    }
    return parsed.posts
        .where(
          (post) =>
              translated.rating == null ||
              post.rating.name == translated.rating,
        )
        .where((post) => seen.add(post.id))
        .toList();
  }

  // ----------------------------------------------------------------
  // Rule34 (Kurosearch only, §210/§687 favourites/select)
  // ----------------------------------------------------------------

  Future<List<Post>> _rule34Posts(
    String tags, {
    required int page,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    try {
      return await rule34Search(
        dio: dio,
        userId: identity.username,
        apiKey: identity.headers?[rule34ApiKeyHeader],
        tags: tags,
        page: page,
        limit: limit,
        cancelToken: cancelToken,
      );
    } on Rule34Exception catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  Future<Post> _getRule34(int id, {CancelToken? cancelToken}) async {
    final List<Post> posts = await _rule34Posts(
      'id:$id',
      page: 1,
      limit: 1,
      cancelToken: cancelToken,
    );
    if (posts.isEmpty) {
      throw UnsupportedError('That Rule34 post is unavailable.');
    }
    return posts.first;
  }

  /// Tag search like Kurosearch (§687 select/filters):
  /// sort select Date/Score/Updated/Random, score filter,
  /// rating select, date select and +/−/~ tag modifiers
  /// translate in [rule34SearchSelect]; type/rating/date
  /// also filter locally as backstop. `fav:<id>` still
  /// reads that user's favourites through the API.
  /// Prohibited content is filtered before paint.
  Future<List<Post>> _searchRule34({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    // §688 supertags expand before anything else;
    // unknown ones fail honestly, never search as tags.
    final ({String tags, List<String> unknown}) expanded =
        expandRule34Supertags(
          query?['tags'] ?? '',
          await KurosearchSupertags.instance.all(),
        );
    if (expanded.unknown.isNotEmpty) {
      throw UnsupportedError(
        'Unknown Kurosearch supertag: '
        '${expanded.unknown.map((name) => 'super:$name').join(', ')}. '
        'Create it in Edit account for Rule34 (Kurosearch).',
      );
    }
    final String tags = expanded.tags;
    // §687 Favourites page (fav:<own user_id>) is the local
    // Kurosearch favourites list; fav:<other id> still reads
    // that user's list through the API.
    final List<String> tokens = tags
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    if (identity.username != null &&
        tokens.contains('fav:${identity.username}') &&
        tokens.every(
          (token) =>
              token == 'fav:${identity.username}' ||
              token.startsWith('order:') ||
              token.startsWith('type:'),
        )) {
      return favorites(
        page: page,
        limit: limit,
        query: query,
        cancelToken: cancelToken,
      );
    }
    final Rule34SearchSelect select = rule34SearchSelect(tags);
    final String? contentType = select.contentType;
    final String? rating = select.rating;
    final List<String> apiTags = select.apiTags;
    final DateTime? dateFrom = switch (select.date) {
      'day' => DateTime.now().subtract(const Duration(days: 1)),
      'week' => DateTime.now().subtract(const Duration(days: 7)),
      'month' => DateTime.now().subtract(const Duration(days: 30)),
      'year' => DateTime.now().subtract(const Duration(days: 365)),
      _ => null,
    };
    bool visible(Post post) {
      if (postIsProhibited(
        host: identity.host,
        post: post,
        headers: identity.headers,
      ))
        return false;
      if (dateFrom != null && post.createdAt.isBefore(dateFrom)) {
        return false;
      }
      if (rating != null &&
          post.rating.name != rating &&
          !(rating == 'explicit' && post.rating == Rating.e) &&
          !(rating == 'questionable' && post.rating == Rating.q) &&
          !(rating == 'safe' && post.rating == Rating.s)) {
        return false;
      }
      return switch (contentType) {
        'video' => const {'mp4', 'webm', 'mov', 'gif'}.contains(post.ext),
        'image' => const {
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
        }.contains(post.ext),
        'music' => const {'mp3', 'ogg', 'wav'}.contains(post.ext),
        'reading' => post.ext == 'txt',
        'web' => post.ext == 'swf',
        _ => true,
      };
    }

    final int pageNumber = page ?? 1;
    final int perPage = (limit ?? 30).clamp(1, 100);
    final List<Post> collected = [];
    final Set<int> seen = {};
    int rawPage = pageNumber;
    for (int attempt = 0; attempt < 5; attempt++) {
      final List<Post> posts = await _rule34Posts(
        apiTags.join(' '),
        page: rawPage,
        limit: perPage,
        cancelToken: cancelToken,
      );
      if (posts.isEmpty) break;
      final Set<int> favouriteIds = (await KurosearchFavourites.instance.ids(
        identity.username,
      )).toSet();
      collected.addAll(
        posts
            .where((post) => visible(post) && seen.add(post.id))
            .map(
              (post) => favouriteIds.contains(post.id)
                  ? post.copyWith(isFavorited: true)
                  : post,
            ),
      );
      if (collected.length >= perPage) break;
      rawPage++;
    }
    return collected.take(perPage).toList();
  }

  // ----------------------------------------------------------------
  // Itaku (§255)
  // ----------------------------------------------------------------

  /// §1191: one Itaku search page; a refused Favorites
  /// (fav:) read retries in the hidden website session
  /// seeded with saved cookies + Web Storage, since Dio
  /// strips the storage token the signed starred
  /// endpoint wants. Other queries keep the Dio leg
  /// only; the saved session is never deleted.
  Future<ItakuSearchPage> _itakuSearchPageLeg(
    ItakuSearchQuery translated, {
    String? cursor,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    // §1302: hidden NSFW leg starts in parallel with
    // Dio; serial Dio-then-hidden stacked both slow
    // legs behind the first paint, and the §1301
    // 4 s cap then killed the hidden leg outright.
    final bool nsfwAskedEarly = translated.maturityRatings.contains('NSFW');
    final bool sessionSavedEarly =
        customHostBearerToken(identity.headers) != null ||
        hasItakuSession(identity.headers);
    final bool hiddenEligible =
        itakuNsfwHiddenRetryAllowed(
          nsfwAsked: nsfwAskedEarly,
          sessionSaved: sessionSavedEarly,
          firstPage: cursor == null,
          alreadyTried:
              _itakuNsfwHiddenTried ||
              itakuNsfwHiddenCoolingDown(
                _itakuNsfwHiddenFailedAt,
                DateTime.now(),
              ),
        ) &&
        translated.favUsername == null &&
        !translated.textPosts &&
        translated.username == null;
    final WebsitePageScriptRunner? earlyRunner = websitePageScriptRunner;
    final Map<String, String> earlySeed = hiddenSeedCookies(identity.headers);
    final Map<String, String> earlyStorage = customHostWebStorageRawEntries(
      identity.headers,
    );
    Future<String>? hiddenRun;
    if (hiddenEligible && earlyRunner != null) {
      _itakuNsfwHiddenTried = true;
      hiddenRun = earlyRunner(
        pageUrl: itakuBaseUrl,
        script: itakuStarredHiddenScript(
          itakuImagesUrl(
            itakuImagesQueryParams(
              translated,
              pageSize: limit.clamp(1, 30),
              cursor: cursor,
            ),
          ),
        ),
        waitForLoad: true,
        seedCookies: earlySeed,
        seedWebStorage: earlyStorage,
      ).timeout(itakuNsfwHiddenTimeout);
      // Dio NSFW wins without awaiting; swallow a
      // late hidden failure so it never surfaces.
      hiddenRun = hiddenRun.catchError((Object err) {
        _itakuNsfwHiddenFailedAt = DateTime.now();
        Logger('ItakuFeed').info(
          'ItakuFeed leg=hidden '
          'outcome=nsfw-${hiddenSessionFailureOutcome(err)} '
          'seeded=${earlySeed.length} storage=${earlyStorage.length}',
        );
        return '';
      });
    }
    try {
      final ItakuSearchPage page = await itakuSearchPage(
        dio,
        translated,
        cursor: cursor,
        limit: limit,
        cancelToken: cancelToken,
      );
      // §1276 (Okami 2026-12-31 09:51 CST, PC build
      // §1266–§1275: «itaku si muestra newest en home
      // pero no nsfw»): newest (§1271) landed and the
      // token seeding (§1272) is in, yet no NSFW — a
      // saved token can be expired or the wrong stored
      // entry, so Dio still reads guest and the site
      // caps maturity. When NSFW was asked, a session
      // is saved and Dio served zero e-rated rows,
      // retry once in the hidden website session
      // seeded cookies + Web Storage (Favorites §1191
      // leg, token scanned in-page); its page wins
      // only if it actually carries NSFW.
      // §1320: do not re-run the eligibility gate here —
      // starting the parallel leg set _itakuNsfwHiddenTried,
      // so the re-check always failed and hiddenRun was
      // never awaited (§1302 regression, NSFW never landed).
      if (!itakuAwaitHiddenNsfw(
        hiddenStarted: hiddenRun != null,
        dioHasNsfw: page.posts.any((post) => post.rating == Rating.e),
      )) {
        return page;
      }
      final Future<String> startedHiddenRun = hiddenRun!;
      final Map<String, String> seed = earlySeed;
      final Map<String, String> storage = earlyStorage;
      try {
        final String envelope = await startedHiddenRun;
        if (envelope.isEmpty) return page;
        final ({String outcome, int status, Object? data, String auth}) hidden =
            itakuStarredHiddenOutcome(envelope);
        final List<Post> posts = [
          if (hidden.data is Map)
            for (final Object? row
                in (hidden.data as Map)['results'] as List? ?? const [])
              if (row is Map &&
                  itakuPostFromImage(
                        row.map((k, v) => MapEntry(k.toString(), v)),
                      ) !=
                      null)
                itakuPostFromImage(
                  row.map((k, v) => MapEntry(k.toString(), v)),
                )!,
        ];
        final int nsfw = posts.where((post) => post.rating == Rating.e).length;
        Logger('ItakuFeed').info(
          'ItakuFeed leg=hidden outcome=nsfw-${hidden.outcome} '
          'status=${hidden.status} nsfw=$nsfw auth=${hidden.auth} '
          'seeded=${seed.length} storage=${storage.length}',
        );
        if (nsfw == 0) return page;
        final Object? links = hidden.data is Map
            ? (hidden.data as Map)['links']
            : null;
        final String? next = links is Map ? links['next']?.toString() : null;
        return (
          posts: posts,
          nextCursor: next == null
              ? null
              : Uri.tryParse(next)?.queryParameters['cursor'],
        );
      } on Object catch (err) {
        _itakuNsfwHiddenFailedAt = DateTime.now();
        Logger('ItakuFeed').info(
          'ItakuFeed leg=hidden '
          'outcome=nsfw-${hiddenSessionFailureOutcome(err)} '
          'seeded=${seed.length} storage=${storage.length}',
        );
        return page;
      }
    } on ItakuException catch (e) {
      // §1301: expired-token Dio refusal paints guest
      // public page instead of skeleton/Failed.
      if (itakuGuestRetryAllowed(
        status: e.status,
        sessionSaved:
            customHostBearerToken(identity.headers) != null ||
            hasItakuSession(identity.headers),
        fav: translated.favUsername != null,
      )) {
        Logger(
          'ItakuFeed',
        ).info('ItakuFeed leg=guest-retry status=${e.status}');
        return itakuSearchPage(
          dio,
          translated,
          cursor: cursor,
          limit: limit,
          cancelToken: cancelToken,
          guest: true,
        );
      }
      if (translated.favUsername == null ||
          (e.status != 401 && e.status != 403)) {
        rethrow;
      }
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      final int? starsOf = await itakuUserId(
        dio,
        translated.favUsername!,
        cancelToken: cancelToken,
      );
      if (runner == null || starsOf == null) rethrow;
      final Map<String, String> seed = hiddenSeedCookies(identity.headers);
      final Map<String, String> storage = customHostWebStorageRawEntries(
        identity.headers,
      );
      try {
        final String envelope = await runner(
          pageUrl: itakuBaseUrl,
          script: itakuStarredHiddenScript(
            itakuStarredUrl(
              starsOf: starsOf,
              pageSize: limit.clamp(1, 30),
              cursor: cursor,
              contentType: translated.contentType,
            ),
          ),
          waitForLoad: true,
          seedCookies: seed,
          seedWebStorage: storage,
        ).timeout(const Duration(seconds: 25));
        final ({String outcome, int status, Object? data, String auth}) hidden =
            itakuStarredHiddenOutcome(envelope);
        Logger('ItakuFeed').info(
          'ItakuFeed leg=hidden outcome=${hidden.outcome} '
          'status=${hidden.status} fav=true auth=${hidden.auth} '
          'seeded=${seed.length} storage=${storage.length}',
        );
        if (hidden.data is! Map) rethrow;
        final Map<dynamic, dynamic> payload =
            hidden.data as Map<dynamic, dynamic>;
        final Object? results = payload['results'];
        final Object? links = payload['links'];
        final String? next = links is Map ? links['next']?.toString() : null;
        return (
          posts: [
            for (final Object? row in results as List? ?? const [])
              if (row is Map &&
                  itakuPostFromImage(
                        row.map((k, v) => MapEntry(k.toString(), v)),
                      ) !=
                      null)
                itakuPostFromImage(
                  row.map((k, v) => MapEntry(k.toString(), v)),
                )!,
          ],
          nextCursor: next == null
              ? null
              : Uri.tryParse(next)?.queryParameters['cursor'],
        );
      } on ItakuException {
        rethrow;
      } on Object catch (err) {
        Logger('ItakuFeed').info(
          'ItakuFeed leg=hidden '
          'outcome=${hiddenSessionFailureOutcome(err)} '
          'fav=true seeded=${seed.length} '
          'storage=${storage.length}',
        );
        rethrow;
      }
    }
  }

  Future<List<Post>> _searchItaku({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int pageNumber = page ?? 1;
    final int perPage = (limit ?? 30).clamp(1, 30);
    // §1192: NSFW switch off narrows maturity server-side
    // (site Newest shape), never fetch-newest-then-drop.
    final ItakuSearchQuery translated = nsfwHiddenSwitch.value
        ? itakuSearchQuery(
            query?['tags'] ?? '',
          ).withMaturityRatings(const ['SFW', 'Questionable'])
        : itakuSearchQuery(query?['tags'] ?? '');
    // §1257: fav:me is the signed-in account, never a
    // public artist literally named "me".
    final ItakuSearchQuery effective =
        translated.favUsername?.toLowerCase() == 'me'
        ? translated.withFavUsername(identity.username)
        : translated;
    if (effective.postId != null) {
      if (pageNumber > 1) return const [];
      try {
        final Post post = await itakuSubmission(
          dio,
          effective.postId!,
          cancelToken: cancelToken,
        );
        return postIsProhibited(
              host: identity.host,
              post: post,
              headers: identity.headers,
            )
            ? const []
            : [post];
      } on ItakuException catch (e) {
        throw UnsupportedError(e.message);
      }
    }
    final String key = '${query?['tags'] ?? ''}|$perPage';
    final Set<int> seen = _itakuSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _itakuCursors.remove(key);
    }
    String? cursor = _itakuCursors[key];
    if (pageNumber > 1 && cursor == null && seen.isNotEmpty) {
      return const [];
    }
    // §1169 (Okami 2026-12-29 23:32 CST, PC: «Despues
    // de reconectar sesion en itaku ya no cargan
    // imagenes al hacer scroll»): reconnect builds a
    // fresh client, so cursor/seen are empty while the
    // grid still asks for page N>1. That returned page
    // 1 again; duplicates never grow the grid and
    // scroll stops triggering. Rebuild the cursor by
    // replaying the earlier pages (ids marked seen,
    // rows discarded) before serving page N.
    if (pageNumber > 1 && cursor == null && seen.isEmpty) {
      for (int replay = 1; replay < pageNumber; replay++) {
        final ItakuSearchPage earlier;
        try {
          earlier = await _itakuSearchPageLeg(
            effective,
            cursor: cursor,
            limit: perPage,
            cancelToken: cancelToken,
          );
        } on ItakuException catch (e) {
          // §1225 enmienda (log 2026-12-30 14:50 CST):
          // session ready but no ItakuFeed line at all —
          // the failure path rethrew silently. Log the
          // leg outcome/status, never values.
          Logger('ItakuFeed').info('ItakuFeed leg', {
            'outcome': 'failed',
            'status': e.status,
            'page': pageNumber,
            'ordering': effective.ordering,
            'all': effective.allTypes,
          });
          throw UnsupportedError(e.message);
        }
        seen.addAll(earlier.posts.map((post) => post.id));
        cursor = earlier.nextCursor;
        if (cursor == null) break;
      }
      Logger('ItakuFeed').info('ItakuFeed leg', {
        'outcome': 'cursor-rebuilt',
        'page': pageNumber,
        'seen': seen.length,
        'hasCursor': cursor != null,
      });
      if (cursor == null && seen.isNotEmpty) {
        _itakuCursors[key] = null;
        return const [];
      }
    }
    final List<Post> collected = [];
    int filtered = 0;
    int attemptsUsed = 0;
    // §1301 enmienda: name the slow leg on device —
    // total ms and fill attempts in the ok log line.
    final Stopwatch itakuWatch = Stopwatch()..start();
    for (
      int attempt = 0;
      attempt < 6 && collected.length < perPage;
      attempt++
    ) {
      attemptsUsed = attempt + 1;
      final ItakuSearchPage result;
      try {
        result = await _itakuSearchPageLeg(
          effective,
          cursor: cursor,
          limit: perPage,
          cancelToken: cancelToken,
        );
      } on ItakuException catch (e) {
        // §1225 enmienda: same silent-failure log as the
        // cursor-rebuild leg above.
        Logger('ItakuFeed').info('ItakuFeed leg', {
          'outcome': 'failed',
          'status': e.status,
          'page': pageNumber,
          'ordering': effective.ordering,
          'all': effective.allTypes,
        });
        throw UnsupportedError(e.message);
      }
      cursor = result.nextCursor;
      for (final Post post in result.posts) {
        if (postIsProhibited(
          host: identity.host,
          post: post,
          headers: identity.headers,
        )) {
          filtered++;
          continue;
        }
        if (effective.rating != null && post.rating.name != effective.rating) {
          filtered++;
          continue;
        }
        if (effective.contentType == 'music' ||
            effective.contentType == 'web') {
          filtered++;
          continue;
        }
        // §1192 enmienda: never mark seen past the page
        // size — take(perPage) discarded those rows while
        // seen kept them, so they never appeared at all.
        if (collected.length >= perPage) break;
        if (seen.add(post.id)) {
          collected.add(
            effective.favUsername != null && !post.isFavorited
                ? post.copyWith(isFavorited: true)
                : post,
          );
        }
      }
      if (cursor == null) break;
      // §1301 enmienda (Okami 2026-12-31 13:02 CST:
      // «si cargo, solo tardo mucho»): a two-thirds
      // full page paints now; topping up to perPage
      // fetched another slow list leg behind skeleton.
      if (itakuFillSatisfied(collected: collected.length, perPage: perPage)) {
        break;
      }
    }
    // §1192 orden: multiple fill attempts / merged legs
    // must still paint strictly newest-first; the first
    // row being merely in Newest is not enough.
    if (effective.ordering == '-date_added') {
      collected.sort((a, b) {
        final int byDate = b.createdAt.compareTo(a.createdAt);
        return byDate != 0 ? byDate : b.id.abs().compareTo(a.id.abs());
      });
    }
    _itakuCursors[key] = cursor;
    Logger('ItakuFeed').info('ItakuFeed leg', {
      'outcome': 'ok',
      'page': pageNumber,
      'posts': collected.length,
      // §1301 enmienda: slowness evidence, counts only.
      'ms': itakuWatch.elapsedMilliseconds,
      'attempts': attemptsUsed,
      'hasCursor': cursor != null,
      // §1192: prove Newest on device — ordering sent and
      // first/last timestamps, no titles/ids needed.
      'ordering': effective.ordering,
      'all': effective.allTypes,
      // §1272: prove NSFW on device — maturity asked
      // and e-rated rows served, counts only.
      'maturity': effective.maturityRatings.join('+'),
      // §1276: session seeded or guest, counts only —
      // separates encoding from auth on device.
      'seeded':
          customHostBearerToken(identity.headers) != null ||
              hasItakuSession(identity.headers)
          ? 1
          : 0,
      'nsfw': collected.where((post) => post.rating == Rating.e).length,
      'filtered': filtered,
      'newest': collected.isEmpty
          ? 'none'
          : collected.first.createdAt.toIso8601String(),
      'oldest': collected.isEmpty
          ? 'none'
          : collected.last.createdAt.toIso8601String(),
    });
    return collected.take(perPage).toList();
  }

  // ----------------------------------------------------------------
  // Komga (§289)
  // ----------------------------------------------------------------

  Future<List<Post>> _searchKomga({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int pageNumber = page ?? 1;
    final int perPage = (limit ?? 30).clamp(1, 60);
    final KomgaSearchQuery translated = komgaSearchQuery(query?['tags'] ?? '');
    try {
      final KomgaPage result = await komgaSearchPage(
        dio,
        base: _komgaBase,
        apiKey: _komgaApiKey,
        query: translated,
        page: pageNumber - 1,
        limit: perPage,
        cancelToken: cancelToken,
      );
      return [
        for (final Post post in result.posts)
          if (!postIsProhibited(
            host: identity.host,
            post: post,
            headers: identity.headers,
          ))
            post,
      ];
    } on KomgaException catch (e) {
      throw UnsupportedError(e.message);
    }
  }

  // ----------------------------------------------------------------
  // Weasyl (§240)
  // ----------------------------------------------------------------

  /// Weasyl browsing: empty is the frontpage, `user:` /
  /// `uploader:` / `artist:` is that artist's gallery
  /// (nextid walk), `id:` resolves one submission, and
  /// plain words are the site web search (§257, guest HTML
  /// enriched through the API; guest rating limits apply).
  /// `fav:<user>` is that user's favorites page (§330/§1195).
  /// Rating/exclusion/prohibited filters apply locally.
  /// §341 Weasyl Post Updates: Weasyl has no updates
  /// feed, so aggregate the recent gallery of every
  /// artist in Follows (website session list), merged
  /// newest first with bounded concurrency. Partial
  /// artist failures still paint the rest; the failures
  /// stay recorded on the aggregator, and a total
  /// failure throws honestly instead of an empty grid.
  /// §1228 real Weasyl login for the stored identity: the
  /// username itself when it has no space, else whoami
  /// (API key) or the signed-in navigation link read Dio
  /// first, hidden seeded behind a wall. Cached per client.
  Future<String?> _weasylOwnLogin({CancelToken? cancelToken}) async {
    final String username = (identity.username ?? '').trim();
    if (username.isEmpty) return null;
    if (!username.contains(RegExp(r'\s'))) return username;
    if (_weasylOwnLoginCache != null) return _weasylOwnLoginCache;
    String? login;
    final String? apiKey = _weasylApiKey;
    if (apiKey != null) {
      try {
        login = await weasylWhoami(
          dio,
          apiKey: apiKey,
          cancelToken: cancelToken,
        );
      } on Object {
        login = null;
      }
    }
    if (login == null || login.contains(RegExp(r'\s'))) {
      try {
        final Response<Object?> response = await dio.request<Object?>(
          '$weasylBaseUrl/',
          options: Options(
            method: 'GET',
            headers: const {'Accept': 'text/html'},
            validateStatus: (_) => true,
            responseType: ResponseType.plain,
          ),
          cancelToken: cancelToken,
        );
        if ((response.statusCode ?? 0) == 200) {
          login = weasylOwnLoginFromHtml('${response.data ?? ''}');
        }
      } on Object {
        login = null;
      }
    }
    if (login == null) {
      final String? hidden = await weasylHiddenDocument(
        '$weasylBaseUrl/',
        identityHeaders: identity.headers,
        usable: (html) => weasylOwnLoginFromHtml(html) != null,
      );
      if (hidden != null) login = weasylOwnLoginFromHtml(hidden);
    }
    if (login != null && !login.contains(RegExp(r'\s'))) {
      _weasylOwnLoginCache = login;
      return login;
    }
    return null;
  }

  Future<List<Post>> _weasylFollowedPosts({
    required int pageNumber,
    required int limit,
    required String? rating,
    required Set<String> excluded,
    CancelToken? cancelToken,
  }) async {
    if (!hasWeasylSession(identity.headers)) {
      throw const WeasylException(
        'Weasyl Post Updates needs the website session: '
        'sign in on Weasyl in Edit account.',
      );
    }
    // §1228 sister: display name with a space read the
    // wrong /following/<user> page too.
    final String own = await _weasylOwnLogin(cancelToken: cancelToken) ?? '';
    if (own.isEmpty) {
      throw const WeasylException(
        'Weasyl Post Updates needs your login username (no '
        'spaces): set it in Edit account or reconnect.',
      );
    }
    final String key =
        '${rating ?? ''}|${(excluded.toList()..sort()).join(',')}';
    if (pageNumber <= 1 ||
        _weasylFollowed == null ||
        _weasylFollowedKey != key) {
      final Response<Object?> response = await dio.request<Object?>(
        '$weasylBaseUrl/following/${Uri.encodeComponent(own)}',
        options: Options(
          method: 'GET',
          headers: const {'Accept': 'text/html'},
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );
      String followingHtml = '${response.data ?? ''}';
      if ((response.statusCode ?? 0) != 200 ||
          followingHtml.toLowerCase().contains('type="password"')) {
        // §1195 sibling: same Dio-only HTML leg as
        // Favorites — a wall/login answer retries in the
        // hidden seeded session before failing honestly.
        followingHtml =
            await weasylHiddenDocument(
              '$weasylBaseUrl/following/${Uri.encodeComponent(own)}',
              identityHeaders: identity.headers,
            ) ??
            '';
      }
      if (followingHtml.isEmpty) {
        throw WeasylException(
          'Weasyl Follows could not answer '
          '(${response.statusCode}). Your saved website '
          'session was not deleted; reconnect it in Edit '
          'account.',
        );
      }
      final List<String> follows = [
        for (final WeasylFollow follow in weasylFollowingHtml(
          followingHtml,
          exclude: own,
        ))
          follow.username,
      ];
      _weasylFollowedKey = key;
      _weasylFollowed = WeasylFollowedAggregator(
        follows: follows,
        fetchGallery: (username, nextId) => weasylGallery(
          dio,
          username,
          apiKey: _weasylApiKey,
          nextId: nextId,
          count: 24,
          cancelToken: cancelToken,
        ),
        visible: (post) =>
            !postIsProhibited(
              host: identity.host,
              post: post,
              headers: identity.headers,
            ) &&
            (rating == null || post.rating.name == rating) &&
            !post.allTags.any(excluded.contains),
      );
    }
    return _weasylFollowed!.page(pageNumber, limit);
  }

  Future<List<Post>> _searchWeasyl({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final int pageNumber = page ?? 1;
    final String tags = (query?['tags'] ?? '').trim();
    String? username;
    String? favUser;
    int? postId;
    String? rating;
    bool followed = false;
    bool hot = false;
    final List<String> words = [];
    final Set<String> excluded = {};
    for (final String token in tags.split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      final String lower = token.toLowerCase();
      if (lower.startsWith('user:') ||
          lower.startsWith('uploader:') ||
          lower.startsWith('artist:')) {
        username = token.substring(token.indexOf(':') + 1);
      } else if (lower.startsWith('id:')) {
        postId = int.tryParse(token.substring(3));
      } else if (lower.startsWith('fav:') || lower.startsWith('favoritedby:')) {
        // §1195: favorites are the `/favorites/<user>` page
        // (§330), not an official-API list — route there
        // instead of throwing (Favorites screen included).
        favUser = token.substring(token.indexOf(':') + 1);
      } else if (lower == 'weasyl:followed') {
        followed = true;
      } else if (lower.startsWith('rating:')) {
        rating = lower.substring(7);
      } else if (token.startsWith('-') && token.length > 1) {
        excluded.add(token.substring(1).toLowerCase());
      } else if (lower.startsWith('order:') ||
          lower.startsWith('type:') ||
          lower == 'rating:safe') {
        // §1196: Hot is the site's /popular page, never the
        // frontpage Home reads — order: used to be dropped.
        if (weasylOrderIsHot(lower)) hot = true;
        if (lower == 'rating:safe') rating = 's';
      } else {
        words.add(token.replaceAll('_', ' '));
      }
    }
    // §1229 scroll walk state: one leg key per surface,
    // filtered excess buffered between pages, and a short
    // filtered page keeps fetching while the nextid cursor
    // advances instead of painting «No more posts».
    final String? legKey = followed || postId != null
        ? null
        : words.isNotEmpty && username == null && favUser == null
        ? 'search:${words.join(' ').toLowerCase()}'
        : favUser != null
        ? 'fav:${favUser.toLowerCase()}'
        : username != null && username.startsWith('fav:')
        ? 'fav:${username.substring(4).toLowerCase()}'
        : username != null && username.isNotEmpty
        ? username.toLowerCase()
        : hot
        ? 'popular'
        : 'home';
    final String? pendingKey = legKey == null
        ? null
        : '$legKey|${rating ?? ''}|'
              '${(excluded.toList()..sort()).join(',')}';
    final int wanted = limit ?? 40;
    if (pageNumber <= 1 && pendingKey != null) {
      _weasylPending.remove(pendingKey);
    }
    final List<Post> pending = pendingKey == null
        ? const []
        : _weasylPending[pendingKey] ?? const [];
    if (pageNumber > 1 && pending.length >= wanted) {
      _weasylPending[pendingKey!] = pending.skip(wanted).toList();
      return pending.take(wanted).toList();
    }
    List<Post> posts;
    if (followed) {
      posts = await _weasylFollowedPosts(
        pageNumber: pageNumber,
        limit: limit ?? 40,
        rating: rating,
        excluded: excluded,
        cancelToken: cancelToken,
      );
      // Already filtered/deduped/sorted by the aggregator.
      return posts;
    }
    Future<List<Post>> fetchOnce(int effectivePage) async {
      List<Post> posts;
      if (words.isNotEmpty &&
          postId == null &&
          username == null &&
          favUser == null) {
        final String key = 'search:${words.join(' ').toLowerCase()}';
        if (effectivePage <= 1) _weasylGalleryNext.remove(key);
        final int? nextId = effectivePage <= 1 ? null : _weasylGalleryNext[key];
        if (effectivePage > 1 && nextId == null) return const [];
        final WeasylSearchPage result;
        try {
          result = await weasylWebSearch(
            dio,
            words.join(' '),
            nextId: nextId,
            apiKey: _weasylApiKey,
            cancelToken: cancelToken,
          );
        } on WeasylException catch (e) {
          throw UnsupportedError(e.message);
        }
        _weasylGalleryNext[key] = result.nextId;
        posts = result.posts;
      } else if (postId != null) {
        posts = effectivePage <= 1
            ? [
                await weasylSubmission(
                  dio,
                  postId,
                  apiKey: _weasylApiKey,
                  cancelToken: cancelToken,
                ),
              ]
            : const [];
      } else if (favUser != null ||
          (username != null && username.startsWith('fav:'))) {
        // §1195 shared favorites leg (Dio HTML, hidden seeded
        // behind a wall), paged by the page's own nextid.
        String user = favUser ?? username!.substring(4);
        if (user.toLowerCase() == 'me') {
          user = await _weasylOwnLogin(cancelToken: cancelToken) ?? '';
        }
        if (user.isEmpty) {
          throw const WeasylException(
            'Weasyl favorites need a username: fav:<username>.',
          );
        }
        final String key = 'fav:${user.toLowerCase()}';
        if (effectivePage <= 1) _weasylGalleryNext.remove(key);
        final int? nextId = effectivePage <= 1 ? null : _weasylGalleryNext[key];
        if (effectivePage > 1 && nextId == null) return const [];
        final WeasylSearchPage result = await weasylFavorites(
          dio,
          user,
          nextId: nextId,
          apiKey: _weasylApiKey,
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
        _weasylGalleryNext[key] = result.nextId;
        posts = result.posts;
      } else if (username != null && username.isNotEmpty) {
        final String key = username.toLowerCase();
        if (effectivePage <= 1) _weasylGalleryNext.remove(key);
        final int? nextId = effectivePage <= 1 ? null : _weasylGalleryNext[key];
        if (effectivePage > 1 && nextId == null) return const [];
        final WeasylGalleryPage result = await weasylGallery(
          dio,
          username,
          apiKey: _weasylApiKey,
          nextId: nextId,
          cancelToken: cancelToken,
        );
        _weasylGalleryNext[key] = result.nextId;
        posts = result.posts;
      } else if (hot) {
        const String key = 'popular';
        if (effectivePage <= 1) _weasylGalleryNext.remove(key);
        final int? nextId = effectivePage <= 1 ? null : _weasylGalleryNext[key];
        if (effectivePage > 1 && nextId == null) return const [];
        final WeasylSearchPage result = await weasylPopular(
          dio,
          nextId: nextId,
          apiKey: _weasylApiKey,
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
        _weasylGalleryNext[key] = result.nextId;
        posts = result.posts;
      } else {
        // §1229 Home is the site browse (newest, nextid
        // paged), never the cursor-less frontpage API whose
        // page 2 was empty by construction.
        const String key = 'home';
        if (effectivePage <= 1) _weasylGalleryNext.remove(key);
        final int? nextId = effectivePage <= 1 ? null : _weasylGalleryNext[key];
        if (effectivePage > 1 && nextId == null) return const [];
        final WeasylSearchPage result = await weasylBrowse(
          dio,
          nextId: nextId,
          apiKey: _weasylApiKey,
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
        _weasylGalleryNext[key] = result.nextId;
        posts = result.posts;
      }
      return posts;
    }

    final List<Post> collected = [...pending];
    final Set<int> seenIds = {for (final Post post in collected) post.id};
    int effectivePage = pageNumber;
    int attempts = 0;
    while (collected.length < wanted && attempts < 3) {
      final List<Post> fetched = await fetchOnce(effectivePage);
      attempts++;
      effectivePage = 2;
      int added = 0;
      for (final Post post in fetched) {
        if (postIsProhibited(
              host: identity.host,
              post: post,
              headers: identity.headers,
            ) ||
            (rating != null && post.rating.name != rating) ||
            post.allTags.any(excluded.contains)) {
          continue;
        }
        if (seenIds.add(post.id)) {
          collected.add(post);
          added++;
        }
      }
      if (fetched.isEmpty || added == 0 || legKey == null) break;
      if (_weasylGalleryNext[legKey] == null) break;
    }
    if (pendingKey != null) {
      _weasylPending[pendingKey] = collected.skip(wanted).toList();
    }
    Logger('Weasyl').info(
      'Weasyl leg=scroll page=$pageNumber posts='
      '${collected.take(wanted).length} pending='
      '${collected.skip(wanted).length} attempts=$attempts '
      'hasNext=${legKey != null && _weasylGalleryNext[legKey] != null}',
    );
    return collected.take(wanted).toList();
  }

  // ----------------------------------------------------------------
  // Inkbunny (§209)
  // ----------------------------------------------------------------

  Future<Post> _getInkbunny(int id, {CancelToken? cancelToken}) async {
    // §1019: opening the parent already registered every
    // child here; the Children thumbnail resolves from that
    // bundle instead of refetching (and, before the decode
    // threshold fix, failing on the synthetic child id).
    final Post? known = _inkbunnyPosts[id];
    if (known != null && inkbunnyDecodePagePostId(id) != null) {
      return known;
    }
    final ({int submissionId, int page})? child = inkbunnyDecodePagePostId(id);
    List<Post> posts;
    try {
      posts = await inkbunnySubmissionPosts(
        _inkbunny,
        child?.submissionId ?? id,
        cancelToken: cancelToken,
      );
    } on InkbunnyException {
      // A real submission id past the synthetic threshold:
      // the candidate parent does not exist, fetch the id.
      if (child == null) rethrow;
      posts = await inkbunnySubmissionPosts(
        _inkbunny,
        id,
        cancelToken: cancelToken,
      );
    }
    for (final Post post in posts) {
      _inkbunnyPosts[post.id] = post;
    }
    for (final Post post in posts) {
      if (post.id == id) return post;
    }
    if (child != null) {
      // Candidate parent exists but has no such page: the id
      // itself may be a real submission past the threshold.
      final List<Post> own = await inkbunnySubmissionPosts(
        _inkbunny,
        id,
        cancelToken: cancelToken,
      );
      for (final Post post in own) {
        _inkbunnyPosts[post.id] = post;
        if (post.id == id) return post;
      }
    }
    throw const InkbunnyException(
      'That Inkbunny file/page is unavailable (the submission '
      'has fewer files now).',
    );
  }

  bool _inkbunnyPostVisible(Post post, InkbunnySearchQuery translated) {
    if (postIsProhibited(
      host: identity.host,
      post: post,
      headers: identity.headers,
    ))
      return false;
    if (translated.rating != null && post.rating.name != translated.rating) {
      return false;
    }
    final Set<String> tags = post.allTags
        .map((tag) => tag.replaceAll('_', ' ').toLowerCase())
        .toSet();
    if (translated.excludedTags.any(tags.contains)) return false;
    if (translated.contentTypes.isNotEmpty &&
        !translated.contentTypes.contains(post.contentType.name)) {
      // A GIF is an image submission as well as a Video-chip
      // animation, matching the shared content-type rule.
      if (!(post.ext == 'gif' && translated.contentTypes.contains('image'))) {
        return false;
      }
    }
    return true;
  }

  /// §335 signed website page (artist/submission/profile)
  /// for watch/fav state + page token. Cookie scoped by dio.
  Future<String> _inkbunnyHtml(String path) async {
    // §1020: explicit session cookie (PawPalz §984 belt) —
    // base headers alone lost it and the page read guest.
    final String? cookie = inkbunnyCookieHeader(identity.headers);
    final Response response = await dio.get(
      '$inkbunnyBaseUrl$path',
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'text/html',
          'Referer': inkbunnyBaseUrl,
          if (cookie != null) HttpHeaders.cookieHeader: cookie,
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if ((response.statusCode ?? 200) >= 400) {
      throw InkbunnyException(
        'Inkbunny could not answer (${response.statusCode}). '
        'Reconnect the website session in Edit account.',
      );
    }
    return response.data as String? ?? '';
  }

  void _requireInkbunnyWebSession(String action) {
    if (!hasInkbunnySession(identity.headers)) {
      throw InkbunnyException(
        '$action needs the Inkbunny website session: sign in '
        'on Inkbunny in Edit account and save with the '
        'checkmark. The API session alone cannot write.',
      );
    }
  }

  /// §335 fav/unfav exactly as the site does it (HAR
  /// 2026-12-14): POST `submissionfav_process.php` with the
  /// submission page's token; `{"success":"yes"}` confirms.
  Future<void> _inkbunnySetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    _requireInkbunnyWebSession('Inkbunny favorites');
    try {
      await _inkbunnySetFavoriteDio(postId, favorite: favorite);
    } on Object catch (e) {
      if (e is! InkbunnyException && e is! DioException) rethrow;
      // §1141: saved-cookie leg failed; retry once in
      // the live hidden website session before giving
      // up. Saved session is never deleted.
      final bool ok = await _inkbunnyFavoriteHidden(postId, favorite: favorite);
      if (!ok) rethrow;
    }
  }

  Future<bool> _inkbunnyFavoriteHidden(
    int postId, {
    required bool favorite,
  }) async {
    final Logger logger = Logger('InkbunnyLike');
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    final int submissionId =
        inkbunnyDecodePagePostId(postId)?.submissionId ?? postId;
    if (runner == null) {
      logger.info(
        'InkbunnyLike leg=hidden outcome=no-runner favorite=$favorite',
      );
      return false;
    }
    try {
      final String envelope = await runner(
        pageUrl: '$inkbunnyBaseUrl/s/$submissionId',
        script: inkbunnyFavoriteHiddenScript(
          submissionId: submissionId,
          favorite: favorite,
        ),
        waitForLoad: true,
        seedCookies: hiddenSeedCookies(identity.headers),
        seedWebStorage: customHostWebStorageRawEntries(identity.headers),
      ).timeout(const Duration(seconds: 25));
      final String outcome = inkbunnyFavoriteHiddenOutcome(envelope);
      logger.info(
        'InkbunnyLike leg=hidden outcome=$outcome favorite=$favorite',
      );
      if (outcome != 'ok' && outcome != 'already') return false;
      _inkbunnyMarkFavorite(submissionId, favorite: favorite);
      return true;
    } on Object catch (e) {
      logger.info(
        'InkbunnyLike leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(e)} favorite=$favorite',
      );
      return false;
    }
  }

  void _inkbunnyMarkFavorite(int submissionId, {required bool favorite}) {
    for (final int id in _inkbunnyPosts.keys.toList()) {
      if ((inkbunnyDecodePagePostId(id)?.submissionId ?? id) == submissionId) {
        _inkbunnyPosts[id] = _inkbunnyPosts[id]!.copyWith(
          isFavorited: favorite,
        );
      }
    }
  }

  Future<void> _inkbunnySetFavoriteDio(
    int postId, {
    required bool favorite,
  }) async {
    final Logger logger = Logger('InkbunnyLike');
    final int submissionId =
        inkbunnyDecodePagePostId(postId)?.submissionId ?? postId;
    final String html = await _inkbunnyHtml('/s/$submissionId');
    final String? token = inkbunnyPageToken(html);
    if (token == null || inkbunnyFavState(html) == null) {
      // §1020: name the leg — token, fav widget, cookie
      // presence — never values.
      logger.info(
        'InkbunnyLike leg outcome=no-widget favorite=$favorite '
        'token=${token != null} favState=${inkbunnyFavState(html)} '
        'cookie=${inkbunnyCookieHeader(identity.headers) != null}',
      );
      throw const InkbunnyException(
        'Inkbunny did not offer a favorite button with '
        'your saved website session (it was not deleted); '
        'refresh it in Edit account and try again.',
      );
    }
    if (inkbunnyFavState(html) == favorite) {
      logger.info('InkbunnyLike leg outcome=already favorite=$favorite');
      return;
    }
    final Response response = await dio.post(
      '$inkbunnyBaseUrl/submissionfav_process.php',
      data: {
        'token': token,
        'stars': favorite ? '3' : '',
        'add': favorite ? 'true' : '',
        'remove': favorite ? '' : 'true',
        'submission_id': '$submissionId',
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
        headers: {
          'Referer': '$inkbunnyBaseUrl/s/$submissionId',
          // §1161: site XHR shape.
          'Origin': inkbunnyBaseUrl,
          'X-Requested-With': 'XMLHttpRequest',
          // §1020: explicit session cookie on the write too.
          if (inkbunnyCookieHeader(identity.headers) != null)
            HttpHeaders.cookieHeader: inkbunnyCookieHeader(identity.headers)!,
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    final bool confirmed =
        (response.statusCode ?? 200) < 400 &&
        inkbunnyWriteConfirmed(response.data as String? ?? '');
    logger.info(
      'InkbunnyLike leg outcome=${confirmed ? 'ok' : 'unconfirmed'} '
      'favorite=$favorite status=${response.statusCode}',
    );
    if (!confirmed) {
      throw InkbunnyException(
        'Inkbunny did not confirm the favorite change '
        '(HTTP ${response.statusCode}); reconnect in Edit '
        'account and try again.',
      );
    }
    _inkbunnyMarkFavorite(submissionId, favorite: favorite);
  }

  /// §335 resolve `fav:<username>` to the numeric id from
  /// the artist page watch widget; own favourites prefer the
  /// API login id, then the signed profile page.
  Future<int> _inkbunnyResolveUserId(String username) async {
    if (username.toLowerCase() == (identity.username ?? '').toLowerCase()) {
      final int? own = await _inkbunny.ownUserId();
      if (own != null) return own;
      if (hasInkbunnySession(identity.headers)) {
        final int? fromProfile = inkbunnyOwnUserId(
          await _inkbunnyHtml('/profile.php'),
        );
        if (fromProfile != null) return fromProfile;
      }
    }
    _requireInkbunnyWebSession('Inkbunny favorites by username');
    final ({int userId, bool watching})? state = inkbunnyWatchState(
      await _inkbunnyHtml('/${Uri.encodeComponent(username)}'),
    );
    if (state == null) {
      throw InkbunnyException(
        'Could not resolve Inkbunny user $username; check '
        'the name or use fav:<numeric user id>.',
      );
    }
    return state.userId;
  }

  /// Inkbunny search: empty is newest, words are keywords,
  /// `user:` is the artist gallery, `id:`/`parent:` resolve
  /// files, `pool:`/`fav:<id>` use the API filters. Pages use
  /// the API result-set id (`rid`) so windows do not shift;
  /// prohibited/rating/exclusion filtering is local and can
  /// consume extra raw pages (bounded) to fill one app page.
  Future<List<Post>> _searchInkbunny({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final String tags = query?['tags'] ?? '';
    InkbunnySearchQuery translated;
    try {
      translated = inkbunnySearchQuery(tags);
    } on InkbunnyException catch (e) {
      throw UnsupportedError(e.message);
    }
    if (translated.unread && !_inkbunny.signedIn) {
      throw UnsupportedError(
        'Inkbunny Post Updates needs sign-in with your '
        'username and API key in Edit account.',
      );
    }
    if (translated.favsUsername != null) {
      final int favsId = await _inkbunnyResolveUserId(translated.favsUsername!);
      translated = InkbunnySearchQuery(
        kind: translated.kind,
        text: translated.text,
        username: translated.username,
        postId: translated.postId,
        poolId: translated.poolId,
        favsUserId: favsId,
        unread: translated.unread,
        exactPhrase: translated.exactPhrase,
        rating: translated.rating,
        orderBy: translated.orderBy,
        types: translated.types,
        contentTypes: translated.contentTypes,
        excludedTags: translated.excludedTags,
        scraps: translated.scraps,
      );
    }
    final int pageNumber = page ?? 1;
    final int perPage = (limit ?? 30).clamp(1, 100);
    if (translated.kind == InkbunnyQueryKind.post) {
      if (pageNumber > 1) return [];
      final Post post = await _getInkbunny(
        translated.postId!,
        cancelToken: cancelToken,
      );
      return _inkbunnyPostVisible(post, translated) ? [post] : [];
    }
    if (translated.kind == InkbunnyQueryKind.children) {
      final List<Post> posts = await inkbunnySubmissionPosts(
        _inkbunny,
        translated.postId!,
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        _inkbunnyPosts[post.id] = post;
      }
      final List<Post> children = posts
          .skip(1)
          .where((post) => _inkbunnyPostVisible(post, translated))
          .toList();
      final int start = (pageNumber - 1) * perPage;
      if (start >= children.length) return [];
      return children.sublist(start).take(perPage).toList();
    }
    final String key = '$tags|$perPage';
    final Set<int> seen = _inkbunnySeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _inkbunnyWalks.remove(key);
    }
    ({String? rid, int nextRawPage, int pagesCount}) walk =
        _inkbunnyWalks[key] ?? (rid: null, nextRawPage: 1, pagesCount: 0);
    final List<Post> collected = [];
    for (
      int attempt = 0;
      attempt < 5 && collected.length < perPage;
      attempt++
    ) {
      if (walk.pagesCount > 0 && walk.nextRawPage > walk.pagesCount) break;
      final InkbunnySearchPage result;
      try {
        result = await inkbunnySearchPage(
          _inkbunny,
          translated,
          page: walk.nextRawPage,
          limit: perPage,
          rid: walk.rid,
          cancelToken: cancelToken,
        );
      } on InkbunnyException catch (e) {
        // An expired result set restarts the walk once instead
        // of erroring mid-scroll.
        if ((e.errorCode == 3 || e.errorCode == 4) && walk.rid != null) {
          walk = (rid: null, nextRawPage: 1, pagesCount: 0);
          continue;
        }
        throw UnsupportedError(e.message);
      }
      walk = (
        rid: result.rid,
        nextRawPage: walk.nextRawPage + 1,
        pagesCount: result.pagesCount,
      );
      if (result.posts.isEmpty) break;
      for (final Post post in result.posts) {
        _inkbunnyPosts[post.id] = post;
        if (_inkbunnyPostVisible(post, translated) && seen.add(post.id)) {
          collected.add(post);
        }
      }
    }
    _inkbunnyWalks[key] = walk;
    return collected.take(perPage).toList();
  }

  // ----------------------------------------------------------------
  // E-Hentai / ExHentai (§213, Custom Host only)
  // ----------------------------------------------------------------

  Future<EhentaiGallery> _ehentaiGallery(
    int gid, {
    CancelToken? cancelToken,
  }) async {
    final EhentaiGallery? cached = _ehentaiGalleries[gid];
    if (cached != null) return cached;
    final EhentaiGallery? gallery;
    try {
      gallery = await ehentaiGalleryById(
        dio,
        identity.host,
        gid,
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
    _ehentaiGalleries[gid] = gallery;
    return gallery;
  }

  /// §286: heart write for one gallery (any page post of
  /// it favorites the whole gallery, like the site).
  Future<void> _ehentaiSetFavorite(int postId, {required bool favorite}) async {
    if (!hasCustomHostSession(identity.headers)) {
      throw EhentaiException(
        'Favorites on ${ehentaiDisplayName(identity.host)} '
        'need your website session: open the account, sign '
        'in on the website and save manually with the '
        'checkmark, then like again. Guest browsing keeps '
        'working without it.',
      );
    }
    final int gid = ehentaiDecodePagePostId(postId)?.gid ?? postId;
    final EhentaiGallery gallery = await _ehentaiGallery(gid);
    try {
      await ehentaiSetFavorite(dio, gallery, favorite: favorite);
    } on EhentaiException catch (e) {
      throw UnsupportedError(e.message);
    }
    if (favorite) {
      _ehentaiFavoriteGids.add(gid);
    } else {
      _ehentaiFavoriteGids.remove(gid);
    }
    for (final int id in _ehentaiPosts.keys.toList()) {
      if ((ehentaiDecodePagePostId(id)?.gid ?? id) == gid) {
        _ehentaiPosts[id] = _ehentaiPosts[id]!.copyWith(isFavorited: favorite);
      }
    }
  }

  /// One gallery page, full image fetched lazily for this
  /// page only (image quota). Grid/pool reads use thumbs.
  Future<Post> _getEhentai(int id, {CancelToken? cancelToken}) async {
    final ({int gid, int page})? child = ehentaiDecodePagePostId(id);
    // §672: bounded detail load — metadata/tags/author/pool
    // plus the §671 full page, or an honest Retry error;
    // never an eternal metadata skeleton.
    final EhentaiGallery gallery;
    try {
      gallery = await _ehentaiGallery(
        child?.gid ?? id,
        cancelToken: cancelToken,
      ).timeout(const Duration(seconds: 25));
    } on EhentaiException catch (e) {
      throw UnsupportedError(e.message);
    } on TimeoutException {
      throw UnsupportedError(
        'That ${ehentaiDisplayName(identity.host)} page took '
        'too long to load. Try again.',
      );
    }
    final int page = child?.page ?? 1;
    Post post;
    try {
      post = await ehentaiPageFullPost(
        dio,
        gallery,
        page,
        cancelToken: cancelToken,
      ).timeout(const Duration(seconds: 25));
    } on EhentaiException catch (e) {
      // §704: quota/challenge/session answers stay honest
      // errors. Any other full-page failure on page 1
      // still shows the gallery detail (metadata, tags,
      // author, pool, cover) instead of holding the whole
      // detail behind the quota read; reopening retries
      // the full page (stale-zero detail fetch).
      final bool hard =
          e.statusCode == 509 ||
          e.message.contains('bot check') ||
          e.message.contains('sad panda') ||
          e.message.contains('approved account') ||
          e.message.contains('website session');
      if (hard || page > 1) throw UnsupportedError(e.message);
      post = _ehentaiMetadataPost(gallery);
    } on TimeoutException {
      if (page > 1) {
        throw UnsupportedError(
          'That ${ehentaiDisplayName(identity.host)} page took '
          'too long to load. Try again.',
        );
      }
      post = _ehentaiMetadataPost(gallery);
    }
    final Post shown = post.copyWith(
      isFavorited: _ehentaiFavoriteGids.contains(gallery.gid),
    );
    _ehentaiPosts[shown.id] = shown;
    return shown;
  }

  /// §704: page-1 detail from gallery metadata alone when
  /// the full-page read fails or times out. Preview is
  /// cleared so the post is not read as a list partial
  /// (file == preview); sample/file carry the cover and
  /// the description says the full page did not load.
  Post _ehentaiMetadataPost(EhentaiGallery gallery) {
    final Post base = gallery.toPost();
    return base.copyWith(
      preview: null,
      description:
          '${base.description}\n'
          'Full page image could not load; reopen to retry.',
    );
  }

  bool _ehentaiVisible(EhentaiGallery gallery, EhentaiSearchQuery query) {
    if (gallery.prohibited) return false;
    final Post post = gallery.toPost();
    if (query.rating != null && post.rating.name != query.rating) {
      return false;
    }
    if (query.mediaType != null &&
        query.mediaType != 'image' &&
        query.mediaType != 'all') {
      return false;
    }
    final Set<String> tags = post.allTags
        .map((tag) => tag.replaceAll('_', ' ').toLowerCase())
        .toSet();
    return !query.excludedTags.any(tags.contains);
  }

  Future<List<Post>> _searchEhentai({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final EhentaiSearchQuery translated = ehentaiSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    final int perPage = (limit ?? 30).clamp(1, 100);
    if (translated.kind == EhentaiQueryKind.gallery) {
      if (pageNumber > 1) return [];
      final EhentaiGallery gallery = await _ehentaiGallery(
        translated.gid!,
        cancelToken: cancelToken,
      );
      if (!_ehentaiVisible(gallery, translated)) return [];
      final Post post = gallery.toPost(
        isFavorited: _ehentaiFavoriteGids.contains(gallery.gid),
      );
      _ehentaiPosts[post.id] = post;
      return [post];
    }
    if (translated.kind == EhentaiQueryKind.children) {
      final EhentaiGallery gallery = await _ehentaiGallery(
        translated.gid!,
        cancelToken: cancelToken,
      );
      if (!_ehentaiVisible(gallery, translated)) return [];
      final int start = (pageNumber - 1) * perPage;
      if (start + 2 > gallery.fileCount) return [];
      final List<Post> posts;
      try {
        posts = await ehentaiPageThumbPosts(
          dio,
          gallery,
          startPage: start + 2,
          count: perPage,
          cancelToken: cancelToken,
        );
      } on EhentaiException catch (e) {
        throw UnsupportedError(e.message);
      }
      final List<Post> shown = [
        for (final Post post in posts)
          post.copyWith(
            isFavorited: _ehentaiFavoriteGids.contains(gallery.gid),
          ),
      ];
      for (final Post post in shown) {
        _ehentaiPosts[post.id] = post;
      }
      return shown;
    }
    final String key = '${query?['tags'] ?? ''}|$perPage';
    final Set<int> seen = _ehentaiSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _ehentaiNextCursor.remove(key);
    }
    int? cursor = _ehentaiNextCursor[key];
    bool exhausted = pageNumber > 1 && cursor == null && seen.isNotEmpty;
    bool rawHadGalleries = false;
    // Cursor walk (§259): keep pulling raw listing pages
    // until the Gallery page fills or the site cursor ends;
    // filtered/prohibited/blocked rows never shrink a page
    // into "No more posts" while more raw pages exist.
    Future<List<Post>> walk({required bool guest}) async {
      final List<Post> collected = [];
      for (
        int attempt = 0;
        attempt < 10 && collected.length < perPage && !exhausted;
        attempt++
      ) {
        final ({List<EhentaiGallery> galleries, bool rawEmpty, int? nextCursor})
        result = await ehentaiListingPage(
          dio,
          identity.host,
          translated,
          page: attempt + 1,
          cursor: cursor,
          cancelToken: cancelToken,
          guest: guest,
          signedIn: hasCustomHostSession(identity.headers),
          // §1163: seed the hidden listing leg with the
          // stored session, like the §1161 like legs.
          seedCookies: guest ? const {} : hiddenSeedCookies(identity.headers),
        );
        if (result.rawEmpty ||
            result.nextCursor == null ||
            result.nextCursor == cursor) {
          exhausted = true;
        }
        cursor = result.nextCursor;
        if (result.rawEmpty) break;
        rawHadGalleries = true;
        List<EhentaiGallery> galleries = result.galleries
            .where((gallery) => _ehentaiVisible(gallery, translated))
            .toList();
        if (translated.order == 'score' || translated.order == 'rating') {
          galleries.sort((a, b) => b.ratingValue.compareTo(a.ratingValue));
        } else if (translated.order == 'date' || translated.order == 'newest') {
          galleries.sort((a, b) => b.posted.compareTo(a.posted));
        }
        for (final EhentaiGallery gallery in galleries) {
          _ehentaiGalleries[gallery.gid] = gallery;
          if (translated.path == '/favorites.php') {
            _ehentaiFavoriteGids.add(gallery.gid);
          }
          final Post post = gallery.toPost(
            isFavorited: _ehentaiFavoriteGids.contains(gallery.gid),
          );
          _ehentaiPosts[post.id] = post;
          if (seen.add(post.id)) collected.add(post);
        }
      }
      return collected;
    }

    // §812: Home said "No posts" Signed in (Okami
    // 2026-12-20) while the public guest listing carries
    // galleries — the saved session's front-page filters
    // can answer an empty listing. A public listing that
    // fails or comes back empty retries once as guest
    // (session kept, never blamed or cleared);
    // Favorites/Watched need the session and ExHentai
    // has no guest, so neither retries.
    // §818: Home still "No posts" on §817 while Hot
    // loaded — the retry was gated on hasEhentaiSession,
    // which demands ipb_pass_hash in the saved Cookie;
    // a capture that saved the member cookie without
    // that pair (forum-scoped) never retried, and the
    // filtered front page answered a legit-looking
    // empty. The public listing is guest-readable, so
    // the retry no longer depends on recognising the
    // saved session's exact cookie names.
    final bool guestRetryable =
        pageNumber <= 1 &&
        !isExhentaiHost(identity.host) &&
        translated.path != '/favorites.php' &&
        translated.path != '/watched';
    List<Post> collected;
    try {
      collected = await walk(guest: false);
    } on EhentaiException catch (e) {
      if (!guestRetryable) throw UnsupportedError(e.message);
      seen.clear();
      cursor = null;
      exhausted = false;
      rawHadGalleries = false;
      try {
        collected = await walk(guest: true);
      } on EhentaiException {
        throw UnsupportedError(e.message);
      }
    }
    if (collected.isEmpty && guestRetryable) {
      seen.clear();
      cursor = null;
      exhausted = false;
      rawHadGalleries = false;
      try {
        collected = await walk(guest: true);
      } on EhentaiException {
        // Keep the honest empty below.
      }
    }
    _ehentaiNextCursor[key] = exhausted ? null : cursor;
    if (collected.isEmpty && rawHadGalleries && pageNumber <= 1) {
      // Raw galleries existed but every one was filtered
      // (hard rule / local filters): that is never a
      // silent "No posts".
      throw UnsupportedError(
        '${ehentaiDisplayName(identity.host)} answered '
        'galleries, but every one was filtered locally. '
        'Check the NSFW switch and blacklist, then retry.',
      );
    }
    return collected.take(perPage).toList();
  }

  // ----------------------------------------------------------------
  // db.fursuit.me
  // ----------------------------------------------------------------

  /// Every Post of one suit detail (`GET /?c=viewsuit&id=`):
  /// the parent (main photo) plus one child per extra photo,
  /// cached by id. The cached list card merges in (its photo
  /// identifies the main photo).
  Future<List<Post>> _fetchFursuitDbSuit(
    int suitId, {
    CancelToken? cancelToken,
  }) async {
    final String html = await fursuitDbHtmlGet(
      dio,
      fursuitDbSuitUrl(suitId),
      cancelToken: cancelToken,
    );
    final List<Post> posts = fursuitDbSuitPostsFromDetailHtml(
      html,
      id: suitId,
      listPost: _fursuitDbPosts[suitId],
    );
    for (final Post post in posts) {
      _fursuitDbPosts[post.id] = post;
    }
    return posts;
  }

  /// One db.fursuit.me post: a plain suit id is the parent, a
  /// synthetic child id resolves the suit detail and returns
  /// that extra photo.
  Future<Post> _getFursuitDb(int id, {CancelToken? cancelToken}) async {
    final ({int suitId, int photoIndex})? child = fursuitDbDecodeChildPostId(
      id,
    );
    final List<Post> posts = await _fetchFursuitDbSuit(
      child?.suitId ?? id,
      cancelToken: cancelToken,
    );
    for (final Post post in posts) {
      if (post.id == id) return post;
    }
    throw const FursuitDbException(
      'That fursuit photo is unavailable (the suit has fewer '
      'photos now).',
    );
  }

  /// db.fursuit.me search: empty query is the browse list
  /// (latest added first), plain words are `fursuit_name`
  /// contains, `species:`/`maker:`/`builder:`/`owner:`/`user:`
  /// are the site filters, `id:` is one suit and `parent:` is
  /// a suit's extra photos. Pagination is offset arithmetic
  /// (`suitlist_start`), deduped by suit id across the walk
  /// because new suits shift the windows.
  Future<List<Post>> _searchFursuitDb({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final FursuitDbSearchQuery translated = fursuitDbSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == FursuitDbQueryKind.suit) {
      if (pageNumber > 1) return [];
      return [
        await _getFursuitDb(translated.suitId!, cancelToken: cancelToken),
      ];
    }
    if (translated.kind == FursuitDbQueryKind.children) {
      final List<Post> posts = await _fetchFursuitDbSuit(
        translated.suitId!,
        cancelToken: cancelToken,
      );
      final List<Post> children = posts.skip(1).toList();
      final int perPage = limit ?? 32;
      final int start = (pageNumber - 1) * perPage;
      if (start >= children.length) return [];
      return children.sublist(start).take(perPage).toList();
    }
    final int perPage = (limit ?? 32).clamp(1, 100);
    final String key =
        '${translated.name}|${translated.species}|'
        '${translated.builders}|${translated.owners}|$perPage';
    final Set<int> seen = _fursuitDbSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) seen.clear();
    final String html = await fursuitDbHtmlGet(
      dio,
      '$fursuitDbBaseUrl/',
      queryParameters: fursuitDbBrowseQueryParameters(
        query: translated,
        page: pageNumber,
        limit: perPage,
      ),
      cancelToken: cancelToken,
    );
    final ({List<Post> posts, bool hasNextPage}) parsed =
        fursuitDbListPageFromHtml(html);
    for (final Post post in parsed.posts) {
      // A list card must not overwrite a fetched detail.
      final Post? cached = _fursuitDbPosts[post.id];
      if (cached == null || isFursuitDbPartialPost(cached)) {
        _fursuitDbPosts[post.id] = post;
      }
    }
    return parsed.posts.where((post) => seen.add(post.id)).toList();
  }

  /// Website-session like/favorite through a form the site
  /// itself served on the detail page. No guessed endpoints,
  /// cookies only to the site's own hosts, and success is
  /// only reported when the re-read detail page confirms the
  /// new state (opposite toggle or state marker). Same-site
  /// `/api/` form actions are accepted only for official
  /// presets ([allowApiForms], SoFurry), never Custom Hosts.
  Future<void> _webFormSetFavorite({
    required String detailUrl,
    required bool want,
    required String siteName,
    String? cookie,
    bool allowApiForms = false,
    Future<bool?> Function()? verifyState,
    List<String> keywords = const [
      'like',
      'favorite',
      'favourite',
      'bookmark',
      'save',
      'heart',
      'upvote',
    ],
  }) async {
    Future<String> fetchDetail() async {
      final Response response = await dio.get(
        detailUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if ((response.statusCode ?? 200) >= 400) {
        throw UnsupportedError(
          '$siteName answered HTTP ${response.statusCode} for '
          'the detail page; the favorite was not changed.',
        );
      }
      return '${response.data ?? ''}';
    }

    final String html = await fetchDetail();
    final List<WebSessionForm> forms = webSessionForms(
      html,
      baseUrl: detailUrl,
      keywords: keywords,
      allowApiForms: allowApiForms,
    );
    final WebSessionForm? form = pickWebSessionToggleForm(forms, want: want);
    if (form == null) {
      throw UnsupportedError(
        'Your $siteName website session is connected, but the '
        'detail page served no server-rendered '
        '${want ? 'like/favorite' : 'unlike/unfavorite'} form '
        'or toggle link the app can submit safely (no guessed '
        'routes). Use the button on $siteName instead; '
        'reading with your session still works. '
        '${webSessionFavoriteDiagnostic(html, keywords: keywords)}',
      );
    }
    final Response response = form.isPost
        ? await dio.post(
            form.url,
            data: form.fields,
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.plain,
              headers: {
                if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
                'Referer': detailUrl,
              },
              validateStatus: (status) => status != null && status < 500,
              followRedirects: false,
            ),
          )
        : await dio.get(
            form.url,
            queryParameters: form.fields,
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
                'Referer': detailUrl,
              },
              validateStatus: (status) => status != null && status < 500,
              followRedirects: false,
            ),
          );
    final int status = response.statusCode ?? 0;
    if (status >= 400) {
      throw UnsupportedError(
        '$siteName refused the ${want ? 'like' : 'unlike'} '
        '(HTTP $status); nothing was changed. Refresh the '
        'website session manually if it expired.',
      );
    }
    // Verify on the re-read detail page; never promise a
    // success the site did not confirm.
    final String after = await fetchDetail();
    final List<WebSessionForm> afterForms = webSessionForms(
      after,
      baseUrl: detailUrl,
      keywords: keywords,
      allowApiForms: allowApiForms,
    );
    final WebSessionForm? opposite = pickWebSessionToggleForm(
      afterForms,
      want: !want,
    );
    final String lower = after.toLowerCase();
    final bool marker = want
        ? lower.contains('aria-pressed="true"') ||
              RegExp(
                r'\b(liked|favorited|favourited|saved|bookmarked)\b',
              ).hasMatch(lower)
        : opposite != null;
    bool? verified;
    if (verifyState != null) {
      try {
        verified = await verifyState();
      } on Object {
        verified = null;
      }
    }
    if (verified == want) return;
    if (verified != null && verified != want) {
      throw UnsupportedError(
        '$siteName did not confirm the '
        '${want ? 'like' : 'unlike'} when re-read, so the '
        'app is not claiming success. Check it on $siteName; '
        'your website session is connected.',
      );
    }
    if (!marker && opposite == null) {
      throw UnsupportedError(
        '$siteName did not confirm the '
        '${want ? 'like' : 'unlike'} on the detail page, so '
        'the app is not claiming success. Check it on '
        '$siteName; your website session is connected.',
      );
    }
  }

  Future<void> _soFurrySetLike(int postId, {required bool like}) async {
    final String? cookie = soFurryWebsiteCookie(identity.headers);
    if (cookie == null || cookie.isEmpty) {
      throw UnsupportedError(
        'SoFurry likes need the website session (the PAT/OAuth '
        'Bearer token is never mixed with cookies). Open Edit '
        'account and use "Sign in on the website", saving '
        'manually with the checkmark.',
      );
    }
    SoFurryPostRef? ref = soFurryPostRefForId(postId);
    if (ref == null) {
      final Post? cached = _soFurryPosts[postId];
      for (final String source in cached?.sources ?? const <String>[]) {
        final SoFurryLink? parsed = parseSoFurryLink(source);
        if (parsed?.submissionId != null) {
          ref = SoFurryPostRef(submissionId: parsed!.submissionId!);
          break;
        }
      }
    }
    if (ref == null) {
      throw UnsupportedError(
        'That SoFurry submission is not loaded yet; open it '
        'from a gallery first, then like it.',
      );
    }
    final String detailUrl = soFurryPostUrl(ref.submissionId);
    final String? userAgent = philomenaBrowserUserAgent(identity.headers);
    Future<bool?> readLiked() async {
      try {
        final Response response = await dio.get(
          '$detailUrl.data',
          options: Options(
            responseType: ResponseType.plain,
            headers: {
              'Cookie': cookie,
              if (userAgent != null && userAgent.isNotEmpty)
                HttpHeaders.userAgentHeader: userAgent,
              HttpHeaders.authorizationHeader: '',
            },
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        if ((response.statusCode ?? 200) >= 400) return null;
        return soFurryLikedState(
          response.data,
          submissionId: ref!.submissionId,
        );
      } on Object {
        return null;
      }
    }

    int? likeCount;
    bool done = false;
    // The toggle the submission page itself calls (HAR
    // 2026-12-10): POST {} to /api/submission-like/<id> with
    // the website cookie + the page's x-csrf-token.
    if (await readLiked() == like) {
      done = true;
    } else {
      try {
        final Response page = await dio.get(
          detailUrl,
          options: Options(
            responseType: ResponseType.plain,
            headers: {
              'Cookie': cookie,
              if (userAgent != null && userAgent.isNotEmpty)
                HttpHeaders.userAgentHeader: userAgent,
              HttpHeaders.authorizationHeader: '',
            },
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        final String? csrf = page.data is String
            ? soFurryCsrfToken(page.data as String)
            : null;
        if (csrf != null && (page.statusCode ?? 200) < 400) {
          final Response response = await dio.post(
            soFurryLikeUrl(ref.submissionId),
            data: '{}',
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                'Accept': '*/*',
                'Content-Type': 'application/json',
                'Origin': soFurryBaseUrl,
                'Referer': detailUrl,
                'x-csrf-token': csrf,
                'Cookie': cookie,
                if (userAgent != null && userAgent.isNotEmpty)
                  HttpHeaders.userAgentHeader: userAgent,
                HttpHeaders.authorizationHeader: '',
              },
              validateStatus: (status) => status != null && status < 500,
            ),
          );
          final int status = response.statusCode ?? 200;
          Object? payload = response.data;
          if (payload is String) {
            try {
              payload = jsonDecode(payload);
            } on Object {
              payload = null;
            }
          }
          final result = soFurryLikeResult(payload);
          if (status < 400 && result != null) {
            if (result.liked != like) {
              throw UnsupportedError(
                'SoFurry answered the like toggle with the '
                'opposite state, so the app is not claiming '
                'success. Check it on SoFurry; your website '
                'session is connected.',
              );
            }
            likeCount = result.likes;
            done = true;
          } else if (status != 404 && status != 405) {
            throw UnsupportedError(
              'SoFurry like answered HTTP $status. Check it '
              'on SoFurry; your website session is connected.',
            );
          }
        }
      } on UnsupportedError {
        rethrow;
      } on Object {
        // Fall through to the served-form path below.
      }
    }
    if (!done) {
      await _webFormSetFavorite(
        detailUrl: detailUrl,
        want: like,
        siteName: 'SoFurry',
        allowApiForms: true,
        cookie: cookie,
        verifyState: readLiked,
      );
    }
    final Post? cached = _soFurryPosts[postId];
    if (cached != null) {
      _soFurryPosts[postId] = cached.copyWith(
        isFavorited: like,
        favCount:
            likeCount ?? (cached.favCount + (like ? 1 : -1)).clamp(0, 1 << 31),
      );
    }
  }

  Future<void> _tailspaceSetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    if (!hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'Tailspace favorites need the website session: open '
        'your Tailspace account, choose Sign in, and save the '
        'session manually with the checkmark.',
      );
    }
    final Post? cached = _tailspacePosts[postId];
    String? url = cached?.sources.firstOrNull;
    url ??= isTailspacePostId(postId)
        ? tailspacePostUrlForId(postId)
        : tailspaceComicUrlForId(postId);
    if (url == null) {
      throw UnsupportedError(
        'That Tailspace work is not loaded yet; open it from '
        'a gallery first, then favorite it.',
      );
    }
    String? cookie;
    for (final MapEntry<String, String> entry
        in (identity.headers ?? const <String, String>{}).entries) {
      if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
    }
    final int? poolComic = cached?.pools
        ?.where((id) => id > 0 && id < 50000000)
        .firstOrNull;
    final target = tailspaceLikeTarget(postId, comicId: poolComic);
    int? likeCount;
    bool done = false;
    if (target != null && cookie != null && cookie.isNotEmpty) {
      // User-authorised /api/ exception for like sync only
      // (2026-12-10), still Custom Host, never a preset and
      // never extended to other Custom Hosts: the exact
      // fetcher toggle the site's own pages call.
      final String? userAgent = philomenaBrowserUserAgent(identity.headers);
      try {
        final Response response = await dio.post(
          '$tailspaceBaseUrl${target.path}',
          data: {target.field: '${target.id}'},
          options: Options(
            responseType: ResponseType.plain,
            contentType: Headers.formUrlEncodedContentType,
            headers: {
              'Accept': 'application/json, text/plain, */*',
              'Origin': tailspaceBaseUrl,
              'Referer': url,
              'Cookie': cookie,
              if (userAgent != null && userAgent.isNotEmpty)
                HttpHeaders.userAgentHeader: userAgent,
              HttpHeaders.authorizationHeader: '',
            },
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        final int status = response.statusCode ?? 200;
        Object? payload = response.data;
        if (payload is String && payload.trim().isNotEmpty) {
          try {
            payload = jsonDecode(payload);
          } on Object {
            payload = null;
          }
        }
        final result = tailspaceLikeResult(payload);
        if (status < 400) {
          if (result.success == false) {
            throw UnsupportedError(
              'Tailspace answered the like toggle without '
              'success, so the app is not claiming it worked. '
              'Check it on Tailspace; your website session is '
              'connected.',
            );
          }
          if (result.liked != null && result.liked != favorite) {
            throw UnsupportedError(
              'Tailspace answered the like toggle with the '
              'opposite state, so the app is not claiming '
              'success. Check it on Tailspace; your website '
              'session is connected.',
            );
          }
          likeCount = result.likeCount;
          done = true;
        } else if (status != 404 && status != 405) {
          throw UnsupportedError(
            'Tailspace like answered HTTP $status. Check it '
            'on Tailspace; your website session is connected.',
          );
        }
      } on UnsupportedError {
        rethrow;
      } on Object {
        // Fall through to the served-form path below.
      }
    }
    if (!done) {
      await _webFormSetFavorite(
        detailUrl: url,
        want: favorite,
        siteName: 'Tailspace',
        cookie: cookie ?? '',
      );
    }
    if (cached != null) {
      // Only a post like moves the like count. A comic
      // bookmark answer carries no count, and the parent's
      // favCount is its stars total, which saving/unsaving
      // must not nudge.
      final bool postLike = target?.path == '/api/post-toggle-like.data';
      _tailspacePosts[postId] = cached.copyWith(
        isFavorited: favorite,
        favCount:
            likeCount ??
            (postLike
                ? (cached.favCount + (favorite ? 1 : -1)).clamp(0, 1 << 31)
                : cached.favCount),
      );
    }
  }

  // ----------------------------------------------------------------
  // Tailspace (Custom Host only; not a preset)
  // ----------------------------------------------------------------

  Future<List<Post>> _fetchTailspaceComic(
    String url, {
    Post? listPost,
    CancelToken? cancelToken,
  }) {
    // Children previews resolve in parallel; join one in-flight
    // comic fetch instead of hammering Tailspace per page.
    final String key = '${identity.id}|$url';
    final Future<List<Post>>? inFlight = _tailspaceComicFetches[key];
    if (inFlight != null) return inFlight;
    final Future<List<Post>> future = () async {
      // Same comic read as Feeds/link resolution
      // ([fetchTailspaceComicPosts]: HTML, `.data` fallback);
      // this client's dio already carries the session.
      final List<Post> posts = await fetchTailspaceComicPosts(
        dio,
        sessionHeaders: identity.headers,
        url,
        listPost: listPost,
        cancelToken: cancelToken,
      );
      for (final Post post in posts) {
        _tailspacePosts[post.id] = post;
      }
      return posts;
    }();
    _tailspaceComicFetches[key] = future;
    future.then(
      (_) {
        _tailspaceComicFetches.remove(key);
      },
      onError: (_) {
        _tailspaceComicFetches.remove(key);
      },
    );
    return future;
  }

  Future<Post> _getTailspace(int id, {CancelToken? cancelToken}) async {
    if (isTailspacePostId(id)) {
      final Post? cachedPost = _tailspacePosts[id];
      if (cachedPost != null && !isTailspacePartialPost(cachedPost)) {
        return cachedPost;
      }
      final String? postUrl =
          cachedPost?.sources.firstOrNull ?? tailspacePostUrlForId(id);
      final TailspaceLink? link = postUrl == null
          ? null
          : parseTailspaceLink(postUrl);
      if (link == null || link.kind != 'post') {
        throw const TailspaceException(
          'That Tailspace post is not loaded yet. Open it from '
          'a gallery, a search or its link first.',
        );
      }
      final String html = await tailspaceHtmlGet(
        dio,
        sessionHeaders: identity.headers,
        link.url,
        cancelToken: cancelToken,
      );
      final String? dataText = await fetchTailspaceDetailDataText(
        dio,
        sessionHeaders: identity.headers,
        link.url,
        cancelToken: cancelToken,
      );
      final Post post = tailspacePostDetailFromHtml(
        html,
        artist: link.username!,
        postId: link.postId!,
        listPost: cachedPost,
        dataText: dataText,
      );
      _tailspacePosts[post.id] = post;
      return post;
    }
    final ({int comicId, int pageIndex})? child = tailspaceDecodeChildPostId(
      id,
    );
    final int comicId = child?.comicId ?? id;
    final Post? cached = _tailspacePosts[id];
    if (cached != null && !isTailspacePartialPost(cached)) return cached;
    final Post? cachedParent = _tailspacePosts[comicId];
    await ContentMarks.instance.load();
    final PoolSubscriptionRecord? saved = ContentMarks.instance
        .poolSubscription(host: 'tailspace.com', poolKey: 'tailspace:$comicId');
    final String? url =
        cachedParent?.sources.firstOrNull ??
        cached?.sources.firstOrNull ??
        tailspaceComicUrlForId(comicId) ??
        tailspaceComicUrlForId(id) ??
        saved?.url ??
        (saved != null && saved.title.isNotEmpty
            ? tailspaceComicUrl(saved.title)
            : null);
    if (url == null) {
      throw const TailspaceException(
        'That Tailspace comic is not loaded yet. Open it from '
        'a gallery, a search or its link first — comic URLs '
        'carry the title, not the numeric id.',
      );
    }
    final List<Post> posts = await _fetchTailspaceComic(
      url,
      listPost: cachedParent != null && !isTailspaceProvisionalComicId(comicId)
          ? cachedParent
          : null,
      cancelToken: cancelToken,
    );
    for (final Post post in posts) {
      if (post.id == id) return post;
    }
    // A provisional link id resolves to the numeric parent.
    if (child == null) return posts.first;
    throw const TailspaceException(
      'That Tailspace page is unavailable (the comic has '
      'fewer pages now).',
    );
  }

  Future<List<Post>> _searchTailspace({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final TailspaceSearchQuery translated = tailspaceSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == TailspaceQueryKind.comic) {
      if (pageNumber > 1) return [];
      return [
        await _getTailspace(translated.comicId!, cancelToken: cancelToken),
      ];
    }
    if (translated.kind == TailspaceQueryKind.children) {
      final Post parent = await _getTailspace(
        translated.comicId!,
        cancelToken: cancelToken,
      );
      List<Post> children = [
        for (final int childId in parent.relationships.children)
          if (_tailspacePosts[childId] != null) _tailspacePosts[childId]!,
      ];
      if (children.isEmpty && parent.relationships.children.isNotEmpty) {
        // Cross-source detail: parent resolved elsewhere, this
        // client's child cache is empty. Fetch the comic once.
        final String? url =
            parent.sources.firstOrNull ??
            tailspaceComicUrlForId(translated.comicId!);
        if (url != null) {
          final List<Post> posts = await _fetchTailspaceComic(
            url,
            cancelToken: cancelToken,
          );
          children = posts.skip(1).toList();
        }
      }
      final int perPage = limit ?? 32;
      final int start = (pageNumber - 1) * perPage;
      if (start >= children.length) return [];
      return children.sublist(start).take(perPage).toList();
    }

    if (translated.kind == TailspaceQueryKind.feed) {
      // §336 Post Updates grid: browse-feed.data page 1,
      // /api/get-feed-paginated after (Tailspace-only /api/
      // exception). Session cookie rides via dio scoping.
      if (!hasCustomHostSession(identity.headers)) {
        throw const TailspaceException(
          'Tailspace Post Updates needs the website session: '
          'sign in on Tailspace in Edit account and save '
          'with the checkmark.',
        );
      }
      final String url = pageNumber <= 1
          ? '$tailspaceBaseUrl/browse-feed.data'
          : '$tailspaceBaseUrl/api/get-feed-paginated?page=$pageNumber';
      final Response response = await dio.get(
        url,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (status) => status != null && status < 500,
        ),
        cancelToken: cancelToken,
      );
      if ((response.statusCode ?? 200) >= 400) {
        throw TailspaceException(
          'Tailspace feed answered HTTP ${response.statusCode}; '
          'reconnect the website session in Edit account.',
        );
      }
      final List<Post> posts =
          tailspaceFeedPostsFromData('${response.data ?? ''}')
              .where(
                (post) => !postIsProhibited(
                  host: identity.host,
                  post: post,
                  headers: identity.headers,
                ),
              )
              .toList();
      for (final Post post in posts) {
        final Post? cached = _tailspacePosts[post.id];
        if (cached == null || isTailspacePartialPost(cached)) {
          _tailspacePosts[post.id] = post;
        }
      }
      return posts;
    }
    if (translated.kind == TailspaceQueryKind.home) {
      // Page 1 is the index sections; Home then keeps
      // scrolling into paginated browse (posts + comics),
      // deduped against everything already served. Index-only
      // Home stopped with "No more posts" (2026-12-11).
      final Set<int> seen = _tailspaceSeenIds.putIfAbsent(
        'tailspace:home',
        () => {},
      );
      List<Post> posts;
      if (pageNumber <= 1) {
        seen.clear();
        final String html = await tailspaceHtmlGet(
          dio,
          sessionHeaders: identity.headers,
          '$tailspaceBaseUrl/',
          cancelToken: cancelToken,
        );
        posts = tailspaceHomePageFromHtml(html).posts;
        if (posts.isEmpty) {
          // §672: index parse came back empty (layout/session
          // variant) and Home was black with no error while
          // Pools loaded (Okami 2026-12-17). Fall back to
          // browse posts+comics page 1, same merge as later
          // Home pages; Pools untouched.
          const TailspaceSearchQuery browse = TailspaceSearchQuery(
            kind: TailspaceQueryKind.browse,
          );
          final String postsHtml = await tailspaceHtmlGet(
            dio,
            sessionHeaders: identity.headers,
            tailspaceBrowseUrl(
              '$tailspaceBaseUrl/browse-posts',
              query: browse,
              page: 1,
            ),
            cancelToken: cancelToken,
          );
          final String comicsHtml = await tailspaceHtmlGet(
            dio,
            sessionHeaders: identity.headers,
            tailspaceBrowseUrl(
              '$tailspaceBaseUrl/browse',
              query: browse,
              page: 1,
            ),
            cancelToken: cancelToken,
          );
          posts = [
            ...tailspacePostsPageFromHtml(postsHtml).posts,
            ...tailspaceListPageFromHtml(comicsHtml).posts,
          ];
        }
      } else {
        posts = const [];
        // Scan forward a bounded number of browse pages when
        // a whole page duplicates the index/earlier pages.
        for (int scan = 0; scan < 5 && posts.isEmpty; scan++) {
          final int browsePage = pageNumber + scan;
          final TailspaceSearchQuery browse = TailspaceSearchQuery(
            kind: TailspaceQueryKind.browse,
          );
          final String postsHtml = await tailspaceHtmlGet(
            dio,
            sessionHeaders: identity.headers,
            tailspaceBrowseUrl(
              '$tailspaceBaseUrl/browse-posts',
              query: browse,
              page: browsePage,
            ),
            cancelToken: cancelToken,
          );
          final String comicsHtml = await tailspaceHtmlGet(
            dio,
            sessionHeaders: identity.headers,
            tailspaceBrowseUrl(
              '$tailspaceBaseUrl/browse',
              query: browse,
              page: browsePage,
            ),
            cancelToken: cancelToken,
          );
          final List<Post> merged = [
            ...tailspacePostsPageFromHtml(postsHtml).posts,
            ...tailspaceListPageFromHtml(comicsHtml).posts,
          ];
          if (merged.isEmpty) break;
          posts = merged.where((post) => !seen.contains(post.id)).toList();
        }
      }
      posts = posts.where((post) => seen.add(post.id)).toList();
      for (final Post post in posts) {
        final Post? cached = _tailspacePosts[post.id];
        if (cached == null || isTailspacePartialPost(cached)) {
          _tailspacePosts[post.id] = post;
        }
      }
      return posts;
    }
    if (translated.kind == TailspaceQueryKind.favorites) {
      // Favorites are both halves of Tailspace's liked content:
      // liked posts and saved comics (pools). Reading only
      // `/liked/comics` showed the pools and hid every liked
      // post. The posts section route is learned from the
      // landing page's own links, never guessed, and reads
      // stay HTML — the `/api/` exception is like/bookmark
      // toggles only.
      final String username = translated.artist!;
      final String comicsHtml = await tailspaceHtmlGet(
        dio,
        sessionHeaders: identity.headers,
        tailspaceSavedComicsUrl(username, page: pageNumber),
        cancelToken: cancelToken,
      );
      final List<Post> comics = tailspaceListPageFromHtml(comicsHtml).posts;
      String? postsUrl = _tailspaceLikedPostsUrls[username.toLowerCase()];
      List<Post> likedPosts = const [];
      if (postsUrl == null) {
        final String landingHtml = await tailspaceHtmlGet(
          dio,
          sessionHeaders: identity.headers,
          tailspaceLikedUrl(username),
          cancelToken: cancelToken,
        );
        postsUrl = tailspaceLikedPostsUrlFromHtml(
          landingHtml,
          username: username,
        );
        if (postsUrl != null) {
          _tailspaceLikedPostsUrls[username.toLowerCase()] = postsUrl;
        } else if (pageNumber <= 1) {
          // No posts section served: any preview cards on the
          // landing page itself are the liked posts there are.
          likedPosts = tailspacePostsPageFromHtml(landingHtml).posts;
        }
      }
      if (postsUrl != null) {
        final String postsHtml = await tailspaceHtmlGet(
          dio,
          sessionHeaders: identity.headers,
          '$postsUrl?page=$pageNumber',
          cancelToken: cancelToken,
        );
        likedPosts = tailspacePostsPageFromHtml(postsHtml).posts;
      }
      final List<Post> posts = [
        for (final Post post in [...likedPosts, ...comics])
          post.copyWith(isFavorited: true),
      ];
      final Set<int> seenIds = {};
      posts.retainWhere((post) => seenIds.add(post.id));
      for (final Post post in posts) {
        final Post? cached = _tailspacePosts[post.id];
        if (cached == null || isTailspacePartialPost(cached)) {
          _tailspacePosts[post.id] = post;
        } else if (!cached.isFavorited) {
          // Keep the detail (children included); only the
          // favorite mark is new information.
          _tailspacePosts[post.id] = cached.copyWith(isFavorited: true);
        }
      }
      return posts;
    }
    final bool artistPage = translated.kind == TailspaceQueryKind.artist;
    final String key =
        '${translated.kind}|${translated.text}|${translated.artist}|'
        '${translated.tagIds.join(',')}|${translated.categories.join(',')}|${translated.collectionId}|'
        '${translated.rating}|${translated.sort}';
    final Set<int> seen = _tailspaceSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) seen.clear();
    final List<Post> merged = [];
    if (artistPage && pageNumber > 1) {
      // Artist/collection gallery pages 2+ go through the
      // site's own pagination (HAR tailspace-open-folder
      // 2026-12-11); page 1 stays the HTML artist page.
      final page = await fetchTailspaceCreatorPostsPage(
        dio,
        artist: translated.artist!,
        page: pageNumber,
        collectionId: translated.collectionId,
        cancelToken: cancelToken,
      );
      if (page != null) merged.addAll(page.posts);
    } else if (artistPage) {
      final String html = await tailspaceHtmlGet(
        dio,
        sessionHeaders: identity.headers,
        translated.collectionId == null
            ? tailspaceArtistUrl(translated.artist!)
            : tailspaceArtistCollectionUrl(
                translated.artist!,
                translated.collectionId!,
              ),
        cancelToken: cancelToken,
      );
      merged.addAll(tailspacePostsPageFromHtml(html).posts);
      merged.addAll(tailspaceListPageFromHtml(html).posts);
      if (translated.collectionId != null) {
        // Opening a collection registers it as a pool for
        // every post in it, so their details and the Pools
        // page show it (Okami, 2026-12-11).
        final TailspaceCollectionPool pool = TailspaceCollectionPool(
          artist: translated.artist!,
          collectionId: translated.collectionId!,
          title: 'Collection ${translated.collectionId}',
          count: merged.isEmpty ? null : merged.length,
          cover: merged.firstOrNull?.preview,
        );
        registerTailspaceCollectionPool(pool);
        for (final Post post in merged) {
          registerTailspaceCollectionPool(pool, postId: post.id);
        }
      }
    } else {
      // Posts first, then comics: sequential guest reads.
      // Categories belong to the comics search only, so a
      // categorized search never asks browse-posts for `c=`.
      if (translated.categories.isEmpty) {
        final String postsHtml = await tailspaceHtmlGet(
          dio,
          sessionHeaders: identity.headers,
          tailspaceBrowseUrl(
            '$tailspaceBaseUrl/browse-posts',
            query: translated,
            page: pageNumber,
          ),
          cancelToken: cancelToken,
        );
        merged.addAll(tailspacePostsPageFromHtml(postsHtml).posts);
      }
      if (translated.tagNames.isEmpty) {
        final String comicsHtml = await tailspaceHtmlGet(
          dio,
          sessionHeaders: identity.headers,
          tailspaceBrowseUrl(
            '$tailspaceBaseUrl/browse',
            query: translated,
            page: pageNumber,
          ),
          cancelToken: cancelToken,
        );
        merged.addAll(tailspaceListPageFromHtml(comicsHtml).posts);
      }
    }
    final ({List<Post> posts, bool hasNextPage}) parsed = (
      posts: merged,
      hasNextPage: merged.isNotEmpty,
    );
    for (final Post post in parsed.posts) {
      final Post? cached = _tailspacePosts[post.id];
      if (cached == null || isTailspacePartialPost(cached)) {
        _tailspacePosts[post.id] = post;
      }
    }
    return parsed.posts
        .where(
          (post) =>
              translated.rating == null ||
              post.rating.name == translated.rating,
        )
        .where(
          (post) => !post.tags.values
              .expand((tags) => tags)
              .map(tailspaceNormalizeTag)
              .any(translated.excludeTagNames.contains),
        )
        // Browse filters categories server-side (`c=`); an
        // artist page has no such parameter, so its comics
        // are filtered by the category tag their cards carry
        // and its posts drop out.
        .where(
          (post) =>
              translated.categories.isEmpty ||
              !artistPage ||
              post.tags.values
                  .expand((tags) => tags)
                  .any(translated.categories.contains),
        )
        .where((post) => seen.add(post.id))
        .toList();
  }

  // ----------------------------------------------------------------
  // FurPic (Custom Host only; not a preset)
  // ----------------------------------------------------------------

  Future<Post> _getFurPic(int id, {CancelToken? cancelToken}) async {
    final String? snowflake =
        furPicSnowflakeForId(id) ??
        _furPicPosts[id]?.sources.firstOrNull?.split('/').lastOrNull;
    if (snowflake == null || !RegExp(r'^\d+$').hasMatch(snowflake)) {
      throw const FurPicException(
        'That FurPic picture is not loaded yet. Open it from '
        'a gallery, a search or its link first.',
      );
    }
    final Object? data = await furPicJsonGet(
      dio,
      '$furPicApiBaseUrl/pictures/$snowflake',
      cancelToken: cancelToken,
    );
    final Map<String, dynamic>? map = data is Map
        ? data.cast<String, dynamic>()
        : null;
    final Post? post = map == null ? null : furPicPostFromJson(map);
    if (post == null) {
      throw const FurPicException('That FurPic picture is unavailable.');
    }
    _furPicPosts[post.id] = post;
    return post;
  }

  Future<String?> _resolveFurPicFilterId(
    String path,
    String name,
    List<String> fields, {
    CancelToken? cancelToken,
  }) async {
    final String key = '$path|${name.toLowerCase()}';
    if (_furPicResolvedIds.containsKey(key)) {
      return _furPicResolvedIds[key];
    }
    final String? id = await furPicResolveId(
      dio,
      path: path,
      name: name,
      nameFields: fields,
      cancelToken: cancelToken,
    );
    _furPicResolvedIds[key] = id;
    return id;
  }

  /// FurPic search: empty is the home list (drawings + photos,
  /// newest first); `type:` narrows it; `user:`/`character:`/
  /// `fursuit:` resolve sequentially to the API id filters.
  /// Pages are offset-based at the web app's 36 per page, and
  /// the known total caps the last page so the API's
  /// offset+limit overflow 400 is never requested.
  Future<List<Post>> _searchFurPic({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final FurPicSearchQuery translated = furPicSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == FurPicQueryKind.picture) {
      if (pageNumber > 1) return [];
      registerFurPicPicture(translated.snowflake!);
      return [
        await _getFurPic(
          furPicPostId(translated.snowflake!),
          cancelToken: cancelToken,
        ),
      ];
    }

    String? authorId;
    String? characterId;
    String? fursuitId;
    if (translated.author != null) {
      authorId = await _resolveFurPicFilterId(
        '/users',
        translated.author!,
        const ['username', 'name'],
        cancelToken: cancelToken,
      );
      if (authorId == null) return [];
    }
    if (translated.character != null) {
      characterId = await _resolveFurPicFilterId(
        '/characters',
        translated.character!,
        const ['nameEn', 'nameKo', 'nameJa', 'nameZh', 'username'],
        cancelToken: cancelToken,
      );
      if (characterId == null) return [];
    }
    if (translated.fursuit != null) {
      fursuitId = await _resolveFurPicFilterId(
        '/fursuits',
        translated.fursuit!,
        const ['nameEn', 'nameKo', 'nameJa', 'nameZh', 'name'],
        cancelToken: cancelToken,
      );
      if (fursuitId == null) return [];
    }

    final int perPage = (limit ?? 36).clamp(1, 36);
    final int offset = (pageNumber - 1) * perPage;
    final String key =
        '${translated.type}|$authorId|$characterId|$fursuitId|'
        '${translated.order}|$perPage';
    final Set<int> seen = _furPicSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      _furPicCounts.remove(key);
    }
    int requestLimit = perPage;
    final int? knownCount = _furPicCounts[key];
    if (knownCount != null) {
      if (offset >= knownCount) return [];
      if (offset + requestLimit > knownCount) {
        requestLimit = knownCount - offset;
      }
    }

    final Object? data;
    try {
      data = await furPicJsonGet(
        dio,
        '$furPicApiBaseUrl/pictures',
        queryParameters: {
          if (translated.type != null) 'type': translated.type,
          if (authorId != null) 'authorId': authorId,
          if (characterId != null) 'characterId': characterId,
          if (fursuitId != null) 'fursuitId': fursuitId,
          'order': translated.order,
          'limit': requestLimit,
          'offset': offset,
        },
        cancelToken: cancelToken,
      );
    } on FurPicException catch (e) {
      // A page past the end (total not known yet) is an empty
      // page, not a load failure.
      if (e.statusCode == 400 && pageNumber > 1) return [];
      rethrow;
    }
    final ({List<Post> posts, int count}) parsed = furPicListPageFromJson(data);
    _furPicCounts[key] = parsed.count;
    for (final Post post in parsed.posts) {
      _furPicPosts[post.id] = post;
    }
    return parsed.posts.where((post) => seen.add(post.id)).toList();
  }

  // ----------------------------------------------------------------
  // Custom Host galleries (Artist Alley, FurYCH, YCH.art,
  // Commissions.gg, YCH.Commishes, Commiss.io, VGen, FurForge,
  // FurTrack; manually added only, never presets)
  // ----------------------------------------------------------------

  Future<Post> _getCustomHost(int id, {CancelToken? cancelToken}) async {
    final CustomHostSource source = _customHostSource!;
    final String? url =
        customHostPostUrlForId(id) ?? _customHostPosts[id]?.sources.firstOrNull;
    if (url == null) {
      throw CustomHostException(
        'That ${source.name} post is not loaded yet. Open it '
        'from a gallery, a search or its link first.',
      );
    }
    Post? post;
    if (source.id == CustomHostSourceId.userJson) {
      // §277: a child page synthesized from `images`.
      final Post? child = jsonGalleryChildPost(id);
      if (child != null) return child;
      // §261: the JSON item is the detail; find it by URL.
      final List<Post> all = await fetchJsonGalleryPosts(
        dio,
        source,
        identityHeaders: identity.headers,
        cancelToken: cancelToken,
      );
      for (final Post candidate in all) {
        _customHostPosts[candidate.id] = candidate;
        if (candidate.id == id) post = candidate;
      }
      post ??= jsonGalleryChildPost(id);
      if (post == null) {
        throw CustomHostException(
          'That ${source.name} post is not in its JSON gallery.',
        );
      }
      return post;
    }
    if (source.id == CustomHostSourceId.ychCommishes) {
      // HAR 2026-12-10: the detail JSON carries username,
      // numeric rating and media preview/thumb; the HTML
      // detail proved a numeric artist and placeholder-
      // prone full image. HTML stays the fallback.
      final RegExpMatch? code = RegExp(
        r'/auction/show/([^/]+)/',
      ).firstMatch(Uri.tryParse(url)?.path ?? '');
      if (code != null) {
        try {
          final String body = await customHostHtmlGet(
            dio,
            source,
            '${source.baseUrl}/auction/show/${code.group(1)}/.json'
            '?time=${DateTime.now().millisecondsSinceEpoch}',
            identityHeaders: identity.headers,
            cancelToken: cancelToken,
          );
          post = ychCommishesDetailFromPayload(
            source,
            body,
            url: url,
            listPost: _customHostPosts[id],
          );
        } on Object {
          post = null;
        }
      }
    }
    if (post == null) {
      String? html;
      try {
        html = await customHostHtmlGet(
          dio,
          source,
          url,
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
      } on Object {
        // §1181: Sheezy detail gets the same seeded
        // hidden leg as its feed; other hosts keep
        // their honest Dio error.
        if (source.id != CustomHostSourceId.sheezy) rethrow;
        html = await sheezyHiddenDocument(
          url,
          identityHeaders: identity.headers,
        );
        if (html == null) rethrow;
      }
      post = customHostPostFromDetailHtml(
        source,
        html,
        url: url,
        listPost: _customHostPosts[id],
      );
      if (post == null && source.id == CustomHostSourceId.sheezy) {
        final String? hidden = await sheezyHiddenDocument(
          url,
          identityHeaders: identity.headers,
        );
        if (hidden != null) {
          post = customHostPostFromDetailHtml(
            source,
            hidden,
            url: url,
            listPost: _customHostPosts[id],
          );
        }
      }
    }
    if (post == null) {
      throw CustomHostException(
        '${source.name} answered, but that post carried no '
        'readable media. It may need the website session '
        '(Edit account) or have been removed.',
      );
    }
    _customHostPosts[post.id] = post;
    return post;
  }

  /// Custom Host search. Pagination is per-source and real:
  /// YCH.art/FurYCH JSON pages, YCH.Commishes category cursor,
  /// VGen cursor + guest search POST, FurForge page/limit/sort.
  /// Hosts with no verified pagination (Commissions.gg,
  /// Commiss.io, FurTrack, featured/browse
  /// pages) are one honest page: page 2+ is empty, never a
  /// generic ?page=N duplicate. Dedupe is by canonical post
  /// id across the walk; a page with no new ids ends it.
  Future<List<Post>> _searchCustomHost({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final CustomHostSource source = _customHostSource!;
    final int pageNumber = page ?? 1;
    // §681: Sheezy guest browse did not load on Okami's
    // tablet; an old Anonymous identity gets the honest
    // Sign in route instead of a failed/empty gallery.
    if (source.id == CustomHostSourceId.sheezy &&
        !hasCustomHostSession(identity.headers)) {
      throw UnsupportedError(
        'Sheezy.Art needs sign-in: guest browsing does not '
        'load in the app. Sign in on Sheezy.Art itself and '
        'tap the check to save the session.',
      );
    }
    if (source.id == CustomHostSourceId.userJson) {
      // §261: one JSON read, filtered locally by the tag box
      // (plain words, tag:, category:, rating:, user:/artist:
      // is the item artist or the declared spec artist).
      // One honest page.
      if (pageNumber > 1) return [];
      // §354 configured account endpoints: Favourites
      // (fav:<username>) and Post Updates
      // (json:post-updates) read their own JSON instead
      // of filtering the sections.
      final String rawTags = (query?['tags'] ?? '').trim();
      final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(
        source.host,
      );
      if (spec != null && rawTags == 'json:post-updates') {
        if (!spec.hasPostUpdates) return const [];
        final List<Post> updates = await fetchJsonGalleryEndpointPosts(
          dio,
          source,
          template: spec.postUpdatesUrlTemplate,
          username: identity.username ?? '',
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
        for (final Post post in updates) {
          _customHostPosts[post.id] = post;
        }
        return updates;
      }
      if (spec != null && rawTags.startsWith('fav:') && spec.hasFavourites) {
        final List<Post> favourites = await fetchJsonGalleryEndpointPosts(
          dio,
          source,
          template: spec.favouritesUrlTemplate,
          username: rawTags.substring(4),
          identityHeaders: identity.headers,
          cancelToken: cancelToken,
        );
        for (final Post post in favourites) {
          _customHostPosts[post.id] = post;
        }
        return favourites;
      }
      final List<Post> all = await fetchJsonGalleryPosts(
        dio,
        source,
        identityHeaders: identity.headers,
        cancelToken: cancelToken,
      );
      for (final Post post in all) {
        _customHostPosts[post.id] = post;
      }
      final List<String> terms = (query?['tags'] ?? '')
          .trim()
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();
      // §277: Children opens parent:<root>; pool:<root>
      // is the whole multi-image item in order.
      for (final String raw in terms) {
        final String token = raw.toLowerCase();
        for (final String prefix in const ['parent:', 'pool:', 'id:']) {
          if (!token.startsWith(prefix)) continue;
          final int? want = int.tryParse(token.substring(prefix.length));
          if (want == null) return const [];
          final List<Post> children = jsonGalleryChildrenOf(want);
          for (final Post child in children) {
            _customHostPosts[child.id] = child;
          }
          if (prefix == 'parent:') return children;
          final Post? root = all.where((post) => post.id == want).firstOrNull;
          if (prefix == 'pool:') {
            return [if (root != null) root, ...children];
          }
          final Post? child = jsonGalleryChildPost(want);
          return [if (root != null) root else if (child != null) child];
        }
      }
      return all.where((post) {
        for (final String raw in terms) {
          final String token = raw.toLowerCase();
          if (token.startsWith('fav:')) {
            // §354: no favourites endpoint declared, but a
            // like endpoint + personalized JSON means the
            // liked flag is real; filter on it.
            if (!post.isFavorited) return false;
          } else if (token.startsWith('rating:')) {
            if (post.rating.name != token.substring(7)) return false;
          } else if (token.startsWith('user:') ||
              token.startsWith('artist:') ||
              token.startsWith('uploader:')) {
            final String want = customHostNormalizeTag(
              token.split(':').skip(1).join(':'),
            );
            // §269: any per-item artist matches, not only
            // the uploader name (first artist).
            final bool hit =
                customHostNormalizeTag(post.uploaderName ?? '') == want ||
                (post.tags['artist'] ?? const <String>[]).any(
                  (tag) => customHostNormalizeTag(tag) == want,
                );
            if (!hit) return false;
          } else if (token.startsWith('category:') ||
              token.startsWith('technique:')) {
            // §275: exact match in that tag group, so
            // ?filter=3D+Render (category:3d_render) finds
            // exactly the items of that category.
            final String group = token.split(':').first;
            final String want = customHostNormalizeTag(
              token.split(':').skip(1).join(':'),
            );
            final bool hit = (post.tags[group] ?? const <String>[]).any(
              (tag) => customHostNormalizeTag(tag) == want,
            );
            if (!hit) return false;
          } else {
            final String want = customHostNormalizeTag(
              token.startsWith('tag:')
                  ? token.split(':').skip(1).join(':')
                  : token,
            );
            final bool hit =
                post.allTags.any(
                  (tag) => customHostNormalizeTag(tag).contains(want),
                ) ||
                post.description.toLowerCase().contains(
                  want.replaceAll('_', ' '),
                );
            if (!hit) return false;
          }
        }
        return true;
      }).toList();
    }
    final CustomHostSearchPlan plan = customHostSearchPlan(
      source,
      query?['tags'] ?? '',
      fallbackUsername: identity.username,
      nsfwHidden: nsfwHiddenSwitch.value,
    );
    if (plan.detailUrl != null) {
      if (pageNumber > 1) return [];
      final int id = registerCustomHostPostUrl(source, plan.detailUrl!);
      return [await _getCustomHost(id, cancelToken: cancelToken)];
    }
    final String key =
        '${source.host}|${plan.url}|${plan.localTerms.join(' ')}|'
        '${plan.rating}|${plan.sort}|${plan.category}|${plan.queryText}';
    final Map<int, Object?> cursors = _customHostCursors.putIfAbsent(
      key,
      () => {1: null},
    );
    final Set<int> seen = _customHostSeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1) {
      seen.clear();
      cursors
        ..clear()
        ..[1] = null;
    } else if (!cursors.containsKey(pageNumber) &&
        !artistAlleyMissingCursorRebuilds(
          isArtistAlley: source.id == CustomHostSourceId.artistAlley,
          planUrl: plan.url,
          artist: plan.artist,
        )) {
      return [];
    }
    // §1232 (Okami 2026-12-30 15:57 CST, PC build
    // §1190–§1221: «Artistalley ya me dejo confirmar
    // sesión pero ahora ya no carga posts», Home «No
    // posts»): confirming the session builds a fresh
    // client while the grid still asks for page N>1;
    // the missing-cursor return above answered [] before
    // the §1197 rebuild branch could run, so Home showed
    // bare No posts instead of posts or an honest error.
    // Artist Alley browse falls through to that rebuild;
    // guest public / session optional unchanged.

    Future<String> get(String url) => customHostHtmlGet(
      dio,
      source,
      url,
      identityHeaders: identity.headers,
      cancelToken: cancelToken,
    );

    List<Post> parsed = const [];
    Object? nextCursor;
    bool hasNext = false;

    final bool ychBrowse =
        source.id == CustomHostSourceId.ychArt &&
        plan.artist == null &&
        plan.url == '${source.baseUrl}/';
    final bool furYchBrowse =
        source.id == CustomHostSourceId.furYch &&
        plan.artist == null &&
        plan.url == '${source.baseUrl}/en/listings';
    final bool commishesCategory =
        source.id == CustomHostSourceId.ychCommishes && plan.artist == null;
    final bool vgenBrowse =
        source.id == CustomHostSourceId.vgen && plan.artist == null;
    final bool furForgePaged = source.id == CustomHostSourceId.furForge;

    if (ychBrowse) {
      final String html = await get(
        pageNumber <= 1
            ? plan.url
            : '${source.baseUrl}/?page=$pageNumber&action=list',
      );
      parsed = pageNumber <= 1
          ? customHostListPageFromHtml(source, html, pageUrl: plan.url)
          : ychArtListPageFromJson(source, html);
      hasNext = parsed.isNotEmpty;
      nextCursor = pageNumber + 1;
    } else if (furYchBrowse) {
      final String html = await get(
        pageNumber <= 1
            ? plan.url
            : '${source.baseUrl}/api/listings?page=$pageNumber',
      );
      parsed = pageNumber <= 1
          ? customHostListPageFromHtml(source, html, pageUrl: plan.url)
          : furYchListPageFromJson(source, html);
      hasNext = parsed.isNotEmpty;
      nextCursor = pageNumber + 1;
    } else if (commishesCategory) {
      if (pageNumber <= 1) {
        final String html = await get(plan.url);
        parsed = customHostListPageFromHtml(
          source,
          html,
          pageUrl: plan.url,
          artistHint: plan.artist,
        );
        if (parsed.isEmpty) {
          // Guest category pages filter explicit content to
          // an empty shell; the category JSON the infinite
          // scroll itself loads may still answer with the
          // saved website session.
          final String slug = (plan.category ?? 'furry').replaceAll('_', '-');
          try {
            final String body = await get(
              '${source.baseUrl}/category/$slug.json?order=heat',
            );
            parsed = ychCommishesCategoryFromPayload(
              source,
              body,
              pageUrl: plan.url,
            ).posts;
          } on Object {
            // Keep the HTML result; the empty-page error
            // below names the session/explicit filter.
          }
        }
        nextCursor = commishesLastNumericId(parsed);
        hasNext = nextCursor != null && parsed.isNotEmpty;
      } else {
        final Object? cursor = cursors[pageNumber];
        if (cursor == null) return [];
        final String slug = (plan.category ?? 'furry').replaceAll('_', '-');
        final String body = await get(
          '${source.baseUrl}/category/$slug.json?limit=$cursor&order=heat',
        );
        final result = ychCommishesCategoryFromPayload(
          source,
          body,
          pageUrl: plan.url,
        );
        parsed = result.posts;
        nextCursor = result.lastNumericId;
        hasNext =
            parsed.isNotEmpty && nextCursor != null && nextCursor != cursor;
      }
    } else if (vgenBrowse) {
      if (pageNumber <= 1) {
        final String html = await get(plan.url);
        final result = vgenServicesFromHtml(source, html);
        parsed = result.posts.isNotEmpty
            ? result.posts
            : customHostListPageFromHtml(source, html, pageUrl: plan.url);
        // Resolve catalogue category id from __NEXT_DATA__.
        Object? categoryId;
        for (final Object? entry in result.categoryIds) {
          if (entry is ({String slug, Object? id}) &&
              plan.category != null &&
              entry.slug.replaceAll('_', '-') ==
                  plan.category!.replaceAll('_', '-')) {
            categoryId = entry.id;
          }
        }
        cursors[0] = categoryId;
        nextCursor = result.nextCursor;
        hasNext = nextCursor != null;
        // Text/category search with no initial services goes
        // straight to the guest search POST below.
        if (parsed.isEmpty &&
            (plan.queryText.isNotEmpty || plan.category != null)) {
          final String body = await vgenGuestSearchPost(
            dio,
            body: {
              'filters': {
                if (categoryId != null) 'searchCategoryIDs': [categoryId],
                if (plan.queryText.isNotEmpty) 'textQuery': plan.queryText,
              },
            },
            cancelToken: cancelToken,
          );
          Object? payload;
          try {
            payload = jsonDecode(body);
          } on Object {
            payload = null;
          }
          final searched = vgenServicesFromPayload(source, payload);
          parsed = searched.posts;
          nextCursor = searched.nextCursor;
          hasNext = nextCursor != null;
        }
      } else {
        final Object? cursor = cursors[pageNumber];
        if (cursor == null) return [];
        final Object? categoryId = cursors[0];
        final String body = await vgenGuestSearchPost(
          dio,
          body: {
            'cursor': cursor,
            'filters': {
              if (categoryId != null) 'searchCategoryIDs': [categoryId],
              if (plan.queryText.isNotEmpty) 'textQuery': plan.queryText,
            },
          },
          cancelToken: cancelToken,
        );
        Object? payload;
        try {
          payload = jsonDecode(body);
        } on Object {
          payload = null;
        }
        final result = vgenServicesFromPayload(source, payload);
        parsed = result.posts;
        nextCursor = result.nextCursor;
        hasNext = nextCursor != null && nextCursor != cursor;
      }
    } else if (furForgePaged) {
      final Uri base = Uri.parse(plan.url);
      final Map<String, String> params = {
        ...base.queryParameters,
        'page': '$pageNumber',
        'limit': '${(limit ?? 48).clamp(1, 96)}',
        if (plan.sort != null && plan.sort!.isNotEmpty) 'sort': plan.sort!,
      };
      final String url = base.replace(queryParameters: params).toString();
      final String html = await get(url);
      parsed = customHostListPageFromHtml(
        source,
        html,
        pageUrl: plan.url,
        artistHint: plan.artist,
      );
      hasNext = parsed.isNotEmpty;
      nextCursor = pageNumber + 1;
    } else if (source.id == CustomHostSourceId.artistAlley &&
        plan.artist == null &&
        Uri.parse(plan.url).path.startsWith('/browse')) {
      // Artist Alley scroll is a server action replaying the
      // continuation the browse page itself serves
      // (next:{page,asOf} + source query; HAR 2026-12-10).
      // ?page=N is ignored, never invented.
      if (pageNumber <= 1) {
        // §1154: public browse is guest-readable and the
        // same browse must load signed-in (Okami
        // 2026-12-29 13:00 CST); a Dio shell/wall with
        // zero cards (PC No posts) falls back to the
        // hidden live-session browser on the own host,
        // guest or signed-in, never to a forced Sign in,
        // a deleted session or a bare empty grid.
        final bool artistAlleySignedIn =
            (identity.username?.trim().isNotEmpty ?? false) ||
            (identity.headers?.entries.any(
                  (e) =>
                      e.key.toLowerCase() == 'cookie' &&
                      e.value.trim().isNotEmpty,
                ) ??
                false);
        String html = '';
        int? dioStatus;
        try {
          html = await get(plan.url);
          parsed = customHostListPageFromHtml(
            source,
            html,
            pageUrl: plan.url,
            artistHint: plan.artist,
          );
        } on CustomHostException catch (e) {
          dioStatus = e.statusCode;
          parsed = const [];
        }
        Logger('ArtistAlley').info(
          'ArtistAlley leg=dio outcome=${parsed.isEmpty ? 'empty' : 'ok'} '
          'status=$dioStatus cards=${parsed.length} '
          'session=${artistAlleySignedIn ? 'signed-in' : 'guest'}',
        );
        if (parsed.isEmpty) {
          String? hidden;
          try {
            hidden = await artistAlleyHiddenDocument(
              plan.url,
              identityHeaders: identity.headers,
            );
          } on Object catch (e) {
            Logger('ArtistAlley').info(
              'ArtistAlley leg=hidden '
              'outcome=${hiddenSessionFailureOutcome(e)} '
              'status=$dioStatus cards=0',
            );
          }
          if (hidden != null) {
            html = hidden;
            parsed = customHostListPageFromHtml(
              source,
              html,
              pageUrl: plan.url,
              artistHint: plan.artist,
            );
          }
          Logger('ArtistAlley').info(
            'ArtistAlley leg=hidden '
            'outcome=${hidden == null ? (websiteDocumentReader == null ? 'no-reader' : 'unusable') : 'ok'} '
            'status=$dioStatus cards=${parsed.length}',
          );
          if (parsed.isEmpty) {
            throw CustomHostException(
              artistAlleyBrowseError(dioStatus, signedIn: artistAlleySignedIn),
              statusCode: dioStatus,
            );
          }
        }
        final ArtistAlleyContinuation? next = artistAlleyContinuationFromText(
          html,
        );
        hasNext = parsed.isNotEmpty && next != null && next.page == 2;
        nextCursor = next;
        // §1197: name the continuation in the log; a
        // signed-in page 1 without one is exactly the
        // silent scroll death Okami reported.
        Logger('ArtistAlley').info(
          'ArtistAlley leg=scroll outcome=page1 cards=${parsed.length} '
          'continuation=${next?.page} hasNext=$hasNext '
          'session=${artistAlleySignedIn ? 'signed-in' : 'guest'}',
        );
      } else {
        ArtistAlleyContinuation? continuation =
            cursors[pageNumber] as ArtistAlleyContinuation?;
        final Uri planUri = Uri.parse(plan.url);
        final String browseUrl = planUri
            .replace(query: '')
            .toString()
            .replaceFirst(RegExp(r'\?$'), '');
        Future<({List<Post> posts, ArtistAlleyContinuation? next})>
        fetchScrollPage(ArtistAlleyContinuation cursor) async {
          final String body = await artistAlleyBrowsePost(
            dio,
            source,
            browseUrl,
            continuation: cursor,
            identityHeaders: identity.headers,
            cancelToken: cancelToken,
          );
          return artistAlleyPageFromRsc(
            source,
            body,
            pageUrl: plan.url,
            previous: cursor,
          );
        }

        if (continuation == null || continuation.page < pageNumber) {
          // §1197 (Okami 2026-12-30 12:23 CST, PC:
          // «Inicie sesion en artistalley y ahora ya no
          // carga el scroll»): signing in builds a fresh
          // client (the §1169 Itaku twin), so the cursor
          // is gone while the grid asks for page N>1;
          // returning [] here stopped scroll silently.
          // Rebuild by replaying the earlier pages, ids
          // marked seen, rows discarded.
          continuation = await artistAlleyRebuildContinuation(
            pageNumber: pageNumber,
            fetchFirstPage: () async {
              String html = '';
              List<Post> first = const [];
              try {
                html = await get(plan.url);
                first = customHostListPageFromHtml(
                  source,
                  html,
                  pageUrl: plan.url,
                  artistHint: plan.artist,
                );
              } on CustomHostException {
                first = const [];
              }
              if (first.isEmpty) {
                final String? hidden = await artistAlleyHiddenDocument(
                  plan.url,
                  identityHeaders: identity.headers,
                );
                if (hidden != null) {
                  html = hidden;
                  first = customHostListPageFromHtml(
                    source,
                    html,
                    pageUrl: plan.url,
                    artistHint: plan.artist,
                  );
                }
              }
              return (
                ids: [for (final Post post in first) post.id],
                next: artistAlleyContinuationFromText(html),
              );
            },
            fetchNextPage: (cursor) async {
              final result = await fetchScrollPage(cursor);
              return (
                ids: [for (final Post post in result.posts) post.id],
                next: result.next,
              );
            },
            onReplayedIds: seen.addAll,
          );
          Logger('ArtistAlley').info(
            'ArtistAlley leg=scroll outcome=cursor-rebuilt '
            'page=$pageNumber seen=${seen.length} '
            'hasCursor=${continuation != null}',
          );
          if (continuation == null) return [];
        }
        ArtistAlleyContinuation served = continuation;
        var result = await fetchScrollPage(served);
        parsed = result.posts;
        // §1197: a signed-in personalized page can overlap
        // the rows already shown; an all-duplicate page
        // would end scroll in the shared tail below.
        // Advance through overlaps (bounded) instead.
        int advances = 0;
        while (parsed.isNotEmpty &&
            parsed.every((post) => seen.contains(post.id)) &&
            result.next != null &&
            result.next!.page > served.page &&
            advances < 3) {
          advances++;
          served = result.next!;
          result = await fetchScrollPage(served);
          parsed = result.posts;
        }
        hasNext =
            parsed.isNotEmpty &&
            result.next != null &&
            result.next!.page == served.page + 1;
        nextCursor = result.next;
        Logger('ArtistAlley').info(
          'ArtistAlley leg=scroll outcome=${parsed.isEmpty ? 'empty' : 'ok'} '
          'page=$pageNumber servedPage=${served.page} '
          'cards=${parsed.length} advances=$advances hasNext=$hasNext',
        );
      }
    } else if (source.id == CustomHostSourceId.commissionsGg &&
        plan.artist == null &&
        plan.category != 'shop') {
      // Homepage mixed list API the site itself scrolls with
      // (HAR 2026-12-10); HTML browse stays the page-1
      // fallback when the API does not answer.
      final int seed =
          (cursors[0] as int?) ?? (100000 + (key.hashCode.abs() % 900000));
      cursors[0] = seed;
      try {
        final String body = await commissionsGgHomepagePost(
          dio,
          source,
          page: pageNumber,
          search: plan.queryText,
          browseSeed: seed,
          cancelToken: cancelToken,
        );
        final result = commissionsGgPageFromPayload(source, body);
        parsed = result.posts;
        if (result.browseSeed != null) cursors[0] = result.browseSeed;
        hasNext = result.hasNextPage;
        nextCursor = pageNumber + 1;
      } on Object {
        if (pageNumber > 1) rethrow;
        parsed = const [];
      }
      if (parsed.isEmpty && pageNumber <= 1) {
        final String html = await get(plan.url);
        parsed = customHostListPageFromHtml(
          source,
          html,
          pageUrl: plan.url,
          artistHint: plan.artist,
        );
        hasNext = false;
      }
    } else if (source.id == CustomHostSourceId.artistAlley ||
        source.id == CustomHostSourceId.commissionsGg) {
      // page=N is ignored by both sites (phone evidence
      // 2026-12-09): follow only the continuation the
      // served page itself carries (rel=next / Load more /
      // embedded nextUrl/cursor). No continuation served
      // means an honest end, never a duplicate page.
      final String url = pageNumber <= 1
          ? plan.url
          : (cursors[pageNumber] as String? ?? plan.url);
      final String html = await get(url);
      parsed = customHostListPageFromHtml(
        source,
        html,
        pageUrl: url,
        artistHint: plan.artist,
      );
      final String? next = customHostNextPageUrl(source, html, pageUrl: url);
      hasNext = parsed.isNotEmpty && next != null && next != url;
      nextCursor = next;
    } else if (source.id == CustomHostSourceId.sheezy) {
      // §1316 HAR amendment: Remix _data JSON leg first
      // (the site's own page read, HAR home+hot page
      // 1-2, 30 artworks/page); HTML Dio + hidden legs
      // below stay fallback on page 1. Pagination is
      // real now, never a duplicate page.
      int? dioStatus;
      bool dataAnswered = false;
      try {
        final String body = await get(
          sheezyBrowseDataUrl(plan.url, pageNumber),
        );
        parsed = sheezyArtworksFromRemixData(source, body);
        dataAnswered = body.contains('"artworks"');
      } on CustomHostException catch (e) {
        dioStatus = e.statusCode;
        parsed = const [];
      }
      Logger('Sheezy').info(
        'Sheezy leg=data outcome=${parsed.isEmpty ? 'empty' : 'ok'} '
        'status=$dioStatus page=$pageNumber cards=${parsed.length}',
      );
      if (parsed.isNotEmpty || (dataAnswered && pageNumber > 1)) {
        hasNext = parsed.isNotEmpty;
        nextCursor = pageNumber + 1;
      } else if (pageNumber > 1) {
        return [];
      } else {
        // §1181: a Dio shell/wall or zero cards signed-in
        // falls back to the hidden browser seeded with
        // the saved session, own host only; never
        // guest-walled copy for a signed-in read and
        // never a bare empty grid.
        try {
          final String html = await get(plan.url);
          parsed = customHostListPageFromHtml(
            source,
            html,
            pageUrl: plan.url,
            artistHint: plan.artist,
          );
        } on CustomHostException catch (e) {
          dioStatus ??= e.statusCode;
          parsed = const [];
        }
        Logger('Sheezy').info(
          'Sheezy leg=dio outcome=${parsed.isEmpty ? 'empty' : 'ok'} '
          'status=$dioStatus cards=${parsed.length}',
        );
        if (parsed.isEmpty) {
          String? hidden;
          // §1236: one honest hidden outcome — the old
          // second line overwrote a runner throw with
          // unusable/no-reader (keyed on the reader even
          // when the runner leg ran), so the exported
          // log could not name which leg died.
          String hiddenOutcome;
          try {
            hidden = await sheezyHiddenDocument(
              plan.url,
              identityHeaders: identity.headers,
            );
            hiddenOutcome = hidden == null
                ? (websitePageScriptRunner == null &&
                          websiteDocumentReader == null
                      ? 'no-reader'
                      : 'unusable')
                : 'ok';
          } on Object catch (e) {
            hiddenOutcome = hiddenSessionFailureOutcome(e);
          }
          if (hidden != null) {
            parsed = customHostListPageFromHtml(
              source,
              hidden,
              pageUrl: plan.url,
              artistHint: plan.artist,
            );
          }
          Logger('Sheezy').info(
            'Sheezy leg=hidden '
            'outcome=$hiddenOutcome '
            'status=$dioStatus cards=${parsed.length} '
            'seeded=${hiddenSeedCookies(identity.headers).length} '
            'storage=${customHostWebStorageRawEntries(identity.headers).length}',
          );
          if (parsed.isEmpty &&
              plan.localTerms.isEmpty &&
              plan.artist == null &&
              plan.rating == null) {
            throw CustomHostException(
              sheezyBrowseError(dioStatus),
              statusCode: dioStatus,
            );
          }
        }
        hasNext = false;
      }
    } else {
      // One honest page (Commiss.io/FurTrack have no
      // verified cursor).
      if (pageNumber > 1) return [];
      final String html = await get(plan.url);
      parsed = customHostListPageFromHtml(
        source,
        html,
        pageUrl: plan.url,
        artistHint: plan.artist,
      );
      hasNext = false;
    }

    for (final Post post in parsed) {
      _customHostPosts[post.id] = post;
    }
    if (pageNumber <= 1 &&
        parsed.isEmpty &&
        plan.localTerms.isEmpty &&
        plan.artist == null &&
        plan.rating == null) {
      throw CustomHostException(
        source.id == CustomHostSourceId.furTrack
            ? 'FurTrack needs approval/API access for automated '
                  'reading (its FAQ does not permit scraping '
                  'without approval), and its web app shell '
                  'carries no readable listings here. Open '
                  'FurTrack in the browser, add its optional '
                  'website session, or ask FurTrack for API '
                  'access from its FAQ.'
            : source.id == CustomHostSourceId.ychCommishes
            ? 'YCH.Commishes filtered this category (explicit '
                  'content needs an account session). Reconnect '
                  'the website session from Edit account, saving '
                  'manually with the checkmark, then try again; '
                  'category:brony/human/adopt/crafts are also '
                  'available.'
            : '${source.name} answered, but no readable listings '
                  'were found on that page. Guest reading may be '
                  'walled here; reconnect the website session '
                  'from Edit account or try again later.',
      );
    }
    bool matches(Post post) {
      if (plan.rating != null && post.rating.name != plan.rating) {
        return false;
      }
      final String haystack = [
        post.description,
        post.uploaderName ?? '',
        ...post.allTags,
      ].join(' ').toLowerCase().replaceAll('_', ' ');
      // VGen/FurForge search already ran server-side; local
      // terms there are the category/plain words, not a filter.
      final List<String> terms =
          (vgenBrowse ||
                  furForgePaged ||
                  (source.id == CustomHostSourceId.commissionsGg &&
                      plan.category == null)) &&
              plan.artist == null
          ? const []
          : plan.localTerms;
      for (final String term in terms) {
        final String needle = term.toLowerCase().replaceAll('_', ' ').trim();
        if (needle.isNotEmpty && !haystack.contains(needle)) return false;
      }
      return true;
    }

    final List<Post> filtered = parsed.where(matches).toList();
    if (plan.sort == 'old' || plan.sort == 'created_asc') {
      filtered.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    } else if (plan.sort == 'score' || plan.sort == 'likes') {
      filtered.sort((a, b) => b.score.compareTo(a.score));
    }
    final List<Post> fresh = filtered
        .where((post) => seen.add(post.id))
        .toList();
    if (hasNext && fresh.isNotEmpty) {
      cursors[pageNumber + 1] = nextCursor;
    } else {
      cursors.remove(pageNumber + 1);
    }
    if (source.id == CustomHostSourceId.artistAlley) {
      // §1232: a bare No posts must name its leg — parsed
      // vs filtered vs fresh — never silent.
      Logger('ArtistAlley').info(
        'ArtistAlley leg=tail page=$pageNumber '
        'parsed=${parsed.length} filtered=${filtered.length} '
        'fresh=${fresh.length} hasNext=$hasNext',
      );
    }
    // No take(limit): dropping parsed items here would lose
    // them forever (cursor already advanced). The grid pages
    // by page number, not by a fixed count.
    return fresh;
  }

  // ----------------------------------------------------------------
  // WildDream Art
  // ----------------------------------------------------------------

  String? get _wildDreamPreferredHost =>
      isWildDreamMirrorHost(identity.host) ? wildDreamMirrorBaseUrl : null;

  /// One WildDream artwork detail (`GET /Art/view/<id>`),
  /// merged onto the cached list card when there is one. With
  /// a website session the detail's favorite button proves
  /// `isFavorited`; as guest it reads unfavorited.
  Future<Post> _getWildDream(int id, {CancelToken? cancelToken}) async {
    if (id >= wildDreamVideoIdOffset) {
      final Post post = await wildDreamVideoPost(
        dio,
        id - wildDreamVideoIdOffset,
        cancelToken: cancelToken,
        preferredHost: _wildDreamPreferredHost,
        cookie: _wildDreamCookie,
        listPost: _wildDreamPosts[id],
      );
      _wildDreamPosts[id] = post;
      return post;
    }
    final String html = await wildDreamHtmlGet(
      dio,
      '/Art/view/$id',
      cancelToken: cancelToken,
      preferredHost: _wildDreamPreferredHost,
      cookie: _wildDreamCookie,
    );
    final Post post = wildDreamPostFromDetailHtml(
      html,
      id: id,
      listPost: _wildDreamPosts[id],
    );
    _wildDreamPosts[id] = post;
    return post;
  }

  /// WildDream favorite toggle through the site's own
  /// addfav/deletefav endpoints (answering `1`), www only
  /// with the website session. The cached card follows, so
  /// returning to the grid keeps the heart state.
  Future<void> _wildDreamSetFavorite(
    int postId, {
    required bool favorite,
  }) async {
    final String cookie = _wildDreamSessionOrThrow(
      favorite ? 'Adding favorites' : 'Removing favorites',
    );
    await wildDreamSetFavorite(
      dio,
      id: postId,
      favorite: favorite,
      cookie: cookie,
    );
    final Post? cached = _wildDreamPosts[postId];
    if (cached != null && cached.isFavorited != favorite) {
      _wildDreamPosts[postId] = cached.copyWith(
        isFavorited: favorite,
        favCount: max(0, cached.favCount + (favorite ? 1 : -1)),
        score: max(0, cached.score + (favorite ? 1 : -1)),
      );
    }
  }

  /// WildDream search: empty query is the art index
  /// (`sort=newest`, or a popular window for `order:rank`),
  /// plain words are the site's verbatim `keyword=` search
  /// (a tag click is the same search), `user:`/`uploader:`/
  /// `artist:` is that user's gallery, `fav:<name>`/`fav:me`
  /// is a favorites page, and `id:` is one detail. All list
  /// reads page with the site's own `page=N` (HAR
  /// 2026-12-11); a page past the end answers empty.
  Future<List<Post>> _searchWildDream({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    final WildDreamSearchQuery translated = wildDreamSearchQuery(
      query?['tags'] ?? '',
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == WildDreamQueryKind.post) {
      if (pageNumber > 1) return [];
      return [
        await _getWildDream(translated.postId!, cancelToken: cancelToken),
      ];
    }
    final String? cookie = _wildDreamCookie;
    final String path;
    final Map<String, dynamic> queryParameters;
    bool ownFavorites = false;
    switch (translated.kind) {
      case WildDreamQueryKind.activity:
        // §339 Post Updates: activity of watched artists,
        // signed-in only (HAR /art/index/activity/page/N).
        if (cookie == null) {
          throw const WildDreamException(
            'WildDream Post Updates need sign-in: connect the '
            'website session in Edit account.',
          );
        }
        path = pageNumber <= 1
            ? '/art/index/activity'
            : '/art/index/activity/page/$pageNumber';
        queryParameters = const {};
      case WildDreamQueryKind.favorites:
        final String? username = translated.favoriteMe
            ? identity.username
            : translated.username;
        if (username == null || username.isEmpty) {
          throw const WildDreamException(
            'WildDream favorites need sign-in: add your '
            'username and connect the website session in Edit '
            'account, or open fav:<name> for a public list.',
          );
        }
        ownFavorites =
            identity.username != null &&
            identity.username!.toLowerCase() == username.toLowerCase();
        path = '/art/userpage/fav';
        queryParameters = {'userpagename': username, 'page': pageNumber};
      case WildDreamQueryKind.user:
        path = '/art/userpage/gallery';
        queryParameters = {
          'userpagename': translated.username!,
          // Collection (Comic) folder = pool (HAR 2026-12-11:
          // gallery/userpagename/<name>/folderid/<id>).
          if (translated.folderId != null) 'folderid': translated.folderId,
          // The gallery's own sorts (HAR 2026-12-11):
          // dateline newest, favcount most favorited. Folder
          // pages keep reading order (dateline ascending is
          // not served; newest first is the gallery order).
          'sort': translated.sort == 'newest' ? 'dateline' : 'favcount',
          'page': pageNumber,
        };
      case WildDreamQueryKind.list:
      case WildDreamQueryKind.post:
        path = '/Art/index/index';
        queryParameters = {
          'sort': translated.sort,
          if (translated.typeId != null) 'typeid': translated.typeId,
          if (translated.keyword.isNotEmpty) 'keyword': translated.keyword,
          'page': pageNumber,
        };
    }
    final String html;
    try {
      html = await wildDreamHtmlGet(
        dio,
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        preferredHost: _wildDreamPreferredHost,
        cookie: cookie,
      );
    } on WildDreamException catch (e) {
      // A favorites read without a session may be refused by
      // the site: say what fixes it instead of only naming
      // the transport failure.
      if (translated.kind == WildDreamQueryKind.favorites && cookie == null) {
        throw WildDreamException(
          'Could not read those WildDream favorites without a '
          'website session (${e.message}). Connect the '
          'session in Edit account and try again.',
          statusCode: e.statusCode,
        );
      }
      rethrow;
    }
    final ({List<Post> posts, bool hasNextPage}) parsed =
        translated.kind == WildDreamQueryKind.activity
        ? wildDreamActivityPageFromHtml(html, page: pageNumber)
        : wildDreamListPageFromHtml(
            html,
            page: pageNumber,
            favorites: ownFavorites,
          );
    for (final Post post in parsed.posts) {
      final Post? cached = _wildDreamPosts[post.id];
      if (cached == null || isWildDreamPartialPost(cached)) {
        _wildDreamPosts[post.id] = post;
      }
    }
    return parsed.posts
        .where(
          (post) =>
              translated.rating == null ||
              post.rating.name == translated.rating,
        )
        .toList();
  }

  /// Comic folders (pools) linked from [username]'s gallery.
  Future<List<WildDreamComicFolder>> wildDreamComicFolders({
    required String username,
    CancelToken? cancelToken,
  }) async {
    final String html = await wildDreamHtmlGet(
      dio,
      '/art/userpage/gallery',
      queryParameters: {'userpagename': username, 'page': 1},
      cancelToken: cancelToken,
      preferredHost: _wildDreamPreferredHost,
      cookie: _wildDreamCookie,
    );
    return wildDreamComicFoldersFromHtml(html, username: username);
  }

  /// Pools page discovery: own comic folders first, then
  /// folders of artists on the Comic index (`typeid=8`, HAR
  /// nav) — bounded, deduped by folder id, one artist failing
  /// never hides the rest.
  Future<List<WildDreamComicFolder>> wildDreamPools({
    CancelToken? cancelToken,
  }) async {
    final Map<int, WildDreamComicFolder> folders = {};
    final Set<String> artists = {};
    final String? own = identity.username;
    if (own != null && own.isNotEmpty) artists.add(own);
    try {
      final List<Post> comics = await _searchWildDream(
        page: 1,
        query: {'tags': 'type:comic'},
        cancelToken: cancelToken,
      );
      for (final Post post in comics) {
        final String? name = post.uploaderName;
        if (name != null && name.isNotEmpty) artists.add(name);
        if (artists.length >= 13) break;
      }
    } on Object {
      if (artists.isEmpty) rethrow;
    }
    Object? firstError;
    for (final String artist in artists) {
      try {
        for (final WildDreamComicFolder folder in await wildDreamComicFolders(
          username: artist,
          cancelToken: cancelToken,
        )) {
          folders.putIfAbsent(folder.id, () => folder);
        }
      } on Object catch (error) {
        firstError ??= error;
      }
    }
    if (folders.isEmpty && firstError != null) throw firstError;
    return folders.values.toList();
  }

  // ----------------------------------------------------------------
  // Reddit
  // ----------------------------------------------------------------

  /// A Reddit submission's comments as comment entries, for
  /// the detail page's COMMENTS button (the Bluesky pattern):
  /// the second listing of `/comments/<id>.json`, flattened
  /// depth-first. Text-only comments carry no media.
  Future<List<ThreadCommentEntry>> redditComments({
    required int id,
    CancelToken? cancelToken,
  }) async {
    if (!_isReddit) {
      throw UnsupportedError('Comments are only available on Reddit.');
    }
    final decoded = redditDecodeGalleryPagePostId(id);
    final int parentId = decoded?.parentId ?? id;
    final Object? json = await redditJsonGet(
      dio,
      '/comments/${redditBase36Id(parentId)}.json',
      queryParameters: const {'limit': 500, 'depth': 10},
      cancelToken: cancelToken,
      delay: redditDelay,
    );
    return redditCommentsFromJson(json);
  }

  Future<Post> _getReddit(int id, {CancelToken? cancelToken}) async {
    final decoded = redditDecodeGalleryPagePostId(id);
    final int parentId = decoded?.parentId ?? id;
    final int page = decoded?.page ?? 0;
    final Object? json = await redditJsonGet(
      dio,
      '/comments/${redditBase36Id(parentId)}.json',
      queryParameters: const {'limit': 1},
      cancelToken: cancelToken,
      delay: redditDelay,
    );
    final Map<String, dynamic>? submission = redditSubmissionFromComments(json);
    final Post? post = submission == null
        ? null
        : redditPostFromJson(submission, page: page);
    if (post == null) {
      throw const RedditException(
        'That Reddit post is unavailable (deleted or private).',
      );
    }
    return post;
  }

  Future<List<Post>> _searchReddit({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
    bool includeText = false,
  }) async {
    final RedditSearchQuery translated = redditSearchQuery(
      query?['tags'] ?? '',
      configuredSubreddit: redditConfiguredSubreddit(identity.headers),
    );
    final int pageNumber = page ?? 1;
    if (translated.kind == RedditQueryKind.post) {
      return [await _getReddit(translated.postId!, cancelToken: cancelToken)];
    }
    if (translated.kind == RedditQueryKind.galleryChildren) {
      final Object? json = await redditJsonGet(
        dio,
        '/comments/${redditBase36Id(translated.postId!)}.json',
        queryParameters: const {'limit': 1},
        cancelToken: cancelToken,
        delay: redditDelay,
      );
      final Map<String, dynamic>? submission = redditSubmissionFromComments(
        json,
      );
      if (submission == null) return [];
      final int count = redditGalleryPageCount(submission);
      final List<Post> children = [
        for (int i = 1; i < count; i++)
          if (redditPostFromJson(submission, page: i) case final Post post)
            post,
      ];
      final int perPage = limit ?? 75;
      final int start = (pageNumber - 1) * perPage;
      if (start >= children.length) return [];
      return children.sublist(start).take(perPage).toList();
    }

    final String path = switch (translated.kind) {
      RedditQueryKind.listing =>
        '/r/${translated.subreddit}/${translated.sort}.json',
      RedditQueryKind.search => '/r/${translated.subreddit}/search.json',
      RedditQueryKind.author => '/user/${translated.username}/submitted.json',
      _ => throw StateError('handled above'),
    };
    final String key =
        '$path|${translated.sort}|${translated.time}|${translated.query}|${translated.rating}|${limit ?? 75}';
    final Map<int, String?> pages = _redditCursors.putIfAbsent(
      key,
      () => {1: null},
    );
    int start = 1;
    for (final int p in pages.keys) {
      if (p <= pageNumber && p > start) start = p;
    }
    final Set<int> seen = _redditSeenIds.putIfAbsent(key, () => {});
    if (start == 1) seen.clear();
    List<Post> result = const [];
    for (int p = start; p <= pageNumber; p++) {
      if (!pages.containsKey(p)) return [];
      final Object? json = await redditJsonGet(
        dio,
        path,
        queryParameters: {
          'limit': (limit ?? 75).clamp(1, 100),
          if (pages[p] != null) 'after': pages[p],
          if (translated.kind == RedditQueryKind.search) ...{
            'q': translated.query,
            'restrict_sr': 1,
            'sort': translated.sort == 'hot' ? 'relevance' : translated.sort,
            't': translated.time,
            'include_over_18': 'on',
          },
          if (translated.kind == RedditQueryKind.listing &&
              (translated.sort == 'top' || translated.sort == 'controversial'))
            't': translated.time,
          if (translated.kind == RedditQueryKind.author) ...{
            'sort': translated.sort,
            't': translated.time,
          },
        },
        cancelToken: cancelToken,
        delay: redditDelay,
      );
      final ({List<Post> posts, String? after}) listing =
          redditPostsFromListing(json);
      if (listing.after != null) pages[p + 1] = listing.after;
      // A subreddit the user marked NSFW when saving it reads
      // as explicit even when a post's own over_18 flag is
      // false — the mark only ever raises the rating, and the
      // rating filter below then applies to the raised value.
      final bool markedNsfw =
          translated.kind != RedditQueryKind.author &&
          redditSubredditIsNsfw(identity.headers, translated.subreddit);
      final List<Post> filtered = listing.posts
          .map(
            (post) => markedNsfw && post.rating != Rating.e
                ? post.copyWith(rating: Rating.e)
                : post,
          )
          // Gallery is media-only: text/link posts belong to the
          // Timeline, never the grid (no placeholder image). The
          // cursor above already advanced, so filtering here
          // cannot break pagination. Direct id/link access still
          // returns the text post.
          .where((post) => includeText || post.file != null)
          .where(
            (post) =>
                translated.rating == null ||
                post.rating.name == translated.rating,
          )
          .where((post) => seen.add(post.id))
          .toList();
      if (p == pageNumber) result = filtered;
    }
    return result;
  }

  // ----------------------------------------------------------------
  // Pixiv
  // ----------------------------------------------------------------

  /// Log for the combined Pixiv Hot fallback (see the ranking
  /// case): when the daily_r18 leg cannot be read, Hot serves
  /// daily only and the reason lands here instead of failing
  /// the page silently.
  static final Logger _pixivHotLogger = Logger('PixivHot');
  static final Logger _pixivLikeLogger = Logger('PixivLike');

  /// One page of one Pixiv daily ranking (`daily` all-ages or
  /// `daily_r18`, the latter read as mobile — the exclusive
  /// NSFW popular section exists only in the phone browser).
  Future<List<Post>> _pixivRankingPage({
    required bool r18,
    required String content,
    required int pageNumber,
    required bool ugoira,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ranking.php',
      queryParameters: {
        'mode': r18 ? 'daily_r18' : 'daily',
        'content': content,
        'format': 'json',
        'p': pageNumber,
      },
      cancelToken: cancelToken,
      mobile: r18,
    );
    return pixivPostsFromRanking(json, ugoira: ugoira, r18: r18);
  }

  /// One page of the novels ranking: `/ajax/ranking/novel`
  /// (`mode=daily|daily_r18&content=novel`, HAR
  /// pixiv-rankings-novel.har 2026-12-10) — a different
  /// endpoint from the illust/manga/ugoira ranking, serving
  /// `body.display_a.rank_a` with no cover and no tags. Hot
  /// uses the ranking of the chip's format (Okami 2026-12-11):
  /// image, video (ugoira) and writing (novels) each have
  /// their own ranking. The safe `mode=daily` variant is by
  /// analogy (only the daily_r18 call was captured).
  Future<List<Post>> _pixivNovelRankingPage({
    required bool r18,
    required int pageNumber,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/ranking/novel',
      queryParameters: {
        'mode': r18 ? 'daily_r18' : 'daily',
        'content': 'novel',
        'p': pageNumber,
        'lang': 'en',
      },
      cancelToken: cancelToken,
    );
    return pixivNovelsFromRanking(json);
  }

  /// One page of newest ugoira for an empty Video query
  /// (Home chip / Newest by users). Discovery and the
  /// newest-illust stream only carry 1-2 ugoira per 60/20
  /// works (HAR pixiv-discovery.har), so filtering them
  /// left the Video chip with 2 posts and "No more posts"
  /// (Okami 2026-12-11, captura 913). Pixiv's advanced
  /// search is the ugoira surface (Okami 2026-12-10): all
  /// posts with the ugoira tag (Okami 2026-12-11) plus
  /// `type=ugoira`, newest first,
  /// paginated by `p` like every word search. The local
  /// ext filter keeps the chip honest if a non-ugoira ever
  /// slips into the page.
  Future<List<Post>> _pixivUgoiraPage({
    required String mode,
    required int pageNumber,
    CancelToken? cancelToken,
  }) async {
    const String word = 'ugoira';
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/search/artworks/${Uri.encodeComponent(word)}',
      queryParameters: {
        'word': word,
        'order': 'date_d',
        'mode': mode,
        'p': pageNumber,
        's_mode': 's_tag',
        'type': 'ugoira',
        'lang': 'en',
      },
      cancelToken: cancelToken,
    );
    return _pixivModePosts(
      pixivPostsFromSearch(json),
      mode,
    ).where((post) => post.ext == 'ugoira').toList();
  }

  /// Drops Discovery posts already returned on this walk,
  /// recording the survivors. Page 1 restarts the walk.
  List<Post> _pixivDiscoveryFresh(
    String key,
    List<Post> posts,
    int pageNumber, {
    bool restart = true,
  }) {
    final Set<int> seen = _pixivDiscoverySeenIds.putIfAbsent(key, () => {});
    if (pageNumber <= 1 && restart) {
      seen.clear();
      _pixivDiscoveryFallbackStart.remove(key);
    }
    return posts.where((post) => seen.add(post.id)).toList();
  }

  /// Keeps a Pixiv page inside its translated mode. The
  /// R-18 source's Discovery batch is small and can mix
  /// safe works in (Okami 2026-12-11, capturas 922/919:
  /// All/Reading showed safe-looking novels and then
  /// "No more posts"), and author/bookmark lists already
  /// filtered explicit-only — Home, Reading, Video and
  /// word search now do the same. `mode=all` (general
  /// source, NSFW+safe) passes through untouched.
  List<Post> _pixivModePosts(List<Post> posts, String mode) => mode == 'r18'
      ? posts.where((post) => post.rating == Rating.e).toList()
      : posts;

  /// Logical page on the newest-by-users stream for a
  /// Discovery walk that ran dry at [pageNumber]: the first
  /// dry page reads newest page 1, the next newest page 2…
  int _pixivDiscoveryFallbackPage(String key, int pageNumber) {
    final int start = _pixivDiscoveryFallbackStart.putIfAbsent(
      key,
      () => pageNumber,
    );
    return pageNumber - start + 1;
  }

  /// One newest-by-users illust page (`/ajax/illust/new`,
  /// HAR pixiv-newest-by-users*.har), cursor-chained by
  /// `body.lastId`; a cold jump walks the chain (bounded).
  /// Shared by the Newest by users section and by a
  /// Discovery walk that ran dry.
  Future<List<Post>> _pixivNewestIllustPage({
    required String type,
    required String mode,
    required int pageNumber,
    String cursorKeyPrefix = 'illust',
    CancelToken? cancelToken,
  }) async {
    final String key = '$cursorKeyPrefix:$type:$mode';
    String lastId = pageNumber <= 1
        ? '0'
        : (_pixivNewestCursors['$key:$pageNumber'] ?? '');
    if (pageNumber > 1 && lastId.isEmpty) {
      String cursor = '0';
      for (int p = 1; p < pageNumber && p <= 50; p++) {
        final Map<String, dynamic> walk = await pixivAjaxGet(
          dio,
          '/ajax/illust/new',
          queryParameters: {
            'lastId': cursor,
            'limit': 20,
            'type': type,
            'r18': mode == 'r18',
            'lang': 'en',
          },
          cancelToken: cancelToken,
        );
        final String? next = pixivNewestLastId(walk);
        if (next == null) return [];
        _pixivNewestCursors['$key:${p + 1}'] = next;
        cursor = next;
      }
      lastId = cursor;
    }
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/illust/new',
      queryParameters: {
        'lastId': lastId,
        'limit': 20,
        'type': type,
        'r18': mode == 'r18',
        'lang': 'en',
      },
      cancelToken: cancelToken,
    );
    final String? nextCursor = pixivNewestLastId(json);
    if (nextCursor != null) {
      _pixivNewestCursors['$key:${pageNumber + 1}'] = nextCursor;
    }
    return pixivPostsFromNewest(json);
  }

  /// One newest-by-users novel page (`/ajax/novel/new`,
  /// HAR pixiv-newest-by-users-novel*.har), cursor-chained
  /// like illust. Shared by the Newest by users section
  /// and by a Discovery novels walk that ran dry.
  Future<List<Post>> _pixivNewestNovelPage({
    required String mode,
    required int pageNumber,
    String cursorKeyPrefix = 'novel',
    CancelToken? cancelToken,
  }) async {
    final String key = '$cursorKeyPrefix:$mode';
    String lastId = pageNumber <= 1
        ? '0'
        : (_pixivNewestCursors['$key:$pageNumber'] ?? '');
    if (pageNumber > 1 && lastId.isEmpty) {
      String cursor = '0';
      for (int p = 1; p < pageNumber && p <= 50; p++) {
        final Map<String, dynamic> walk = await pixivAjaxGet(
          dio,
          '/ajax/novel/new',
          queryParameters: {
            'lastId': cursor,
            'limit': 20,
            'r18': mode == 'r18',
            'lang': 'en',
          },
          cancelToken: cancelToken,
        );
        final String? next = pixivNewestLastId(walk);
        if (next == null) return [];
        _pixivNewestCursors['$key:${p + 1}'] = next;
        cursor = next;
      }
      lastId = cursor;
    }
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/novel/new',
      queryParameters: {
        'lastId': lastId,
        'limit': 20,
        'r18': mode == 'r18',
        'lang': 'en',
      },
      cancelToken: cancelToken,
    );
    final String? nextCursor = pixivNewestLastId(json);
    if (nextCursor != null) {
      _pixivNewestCursors['$key:${pageNumber + 1}'] = nextCursor;
    }
    return pixivNovelsFromNewest(json);
  }

  /// Interleaves two post pages 1:1 (first list first), deduped
  /// by post id: the combined Pixiv Hot merge (daily +
  /// daily_r18) and the Home merge (Discovery artworks +
  /// Discovery novels).
  static List<Post> _interleavePixivPosts(List<Post> first, List<Post> second) {
    final List<Post> merged = [];
    final Set<int> seen = {};
    final int longest = max(first.length, second.length);
    for (int i = 0; i < longest; i++) {
      if (i < first.length && seen.add(first[i].id)) merged.add(first[i]);
      if (i < second.length && seen.add(second[i].id)) merged.add(second[i]);
    }
    return merged;
  }

  int? _pixivSelfId() =>
      pixivUserIdFromSession(identity.headers) ??
      int.tryParse(identity.username ?? '');

  void _pixivRememberBookmark(int illustId, Map<String, dynamic> json) {
    final ({bool bookmarked, int? bookmarkId}) state = pixivBookmarkState(json);
    if (state.bookmarkId != null) {
      _pixivBookmarkIds[illustId] = state.bookmarkId!;
    } else if (!state.bookmarked) {
      _pixivBookmarkIds.remove(illustId);
    }
  }

  Future<Post> _getPixiv(int id, {CancelToken? cancelToken}) async {
    final int? novelId = pixivDecodeNovelPostId(id);
    if (novelId != null) {
      final Map<String, dynamic> novelJson = await pixivAjaxGet(
        dio,
        '/ajax/novel/$novelId',
        queryParameters: {'lang': 'en'},
        cancelToken: cancelToken,
      );
      final Post? novel = pixivNovelFromDetail(novelJson);
      if (novel == null) {
        throw const PixivException(
          'That Pixiv novel is unavailable (deleted, private, or '
          'R18 without sign-in).',
        );
      }
      return novel;
    }
    final ({int illustId, int page})? decoded = pixivDecodePagePostId(id);
    final int illustId = decoded?.illustId ?? id;
    final int page = decoded?.page ?? 0;
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/illust/$illustId',
      queryParameters: {'lang': 'en'},
      cancelToken: cancelToken,
    );
    final Object? body = json['body'];
    if (body is Map) {
      _pixivRememberBookmark(
        illustId,
        body.map((k, v) => MapEntry(k.toString(), v)),
      );
    }
    List<Object?>? pages;
    if (page > 0) {
      final Map<String, dynamic> pagesJson = await pixivAjaxGet(
        dio,
        '/ajax/illust/$illustId/pages',
        queryParameters: {'lang': 'en'},
        cancelToken: cancelToken,
      );
      final Object? pagesBody = pagesJson['body'];
      if (pagesBody is List) pages = pagesBody.cast<Object?>();
    }
    final Post? post = pixivPostFromDetail(json, page: page, pages: pages);
    if (post == null) {
      throw const PixivException(
        'That Pixiv artwork is unavailable (deleted, private, or '
        'R18 without sign-in).',
      );
    }
    return post;
  }

  Future<List<Post>> _searchPixiv({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    String tags = query?['tags'] ?? '';
    // §395/Gallery Favourites capture: NSFW off hides Pixiv R-18 silently, before
    // any fav/session resolution can throw its error card
    // into Gallery Favourites (Okami capture, 2026-12-14).
    if (isPixivR18Host(identity.host) && nsfwHiddenSwitch.value) {
      return const [];
    }
    // Favorites opens fav:<username>; Pixiv bookmarks are
    // keyed by numeric user id (/users/<id>/bookmarks/
    // artworks), resolved from the saved session — never
    // hardcoded, and never a silent ranking fallback.
    final RegExpMatch? favName = RegExp(
      r'(?:^|\s)fav:([^\s]+)',
    ).firstMatch(tags);
    if (favName != null && int.tryParse(favName.group(1)!) == null) {
      final String name = favName.group(1)!;
      final int? selfId = _pixivSelfId();
      if (selfId == null ||
          (name != 'me' &&
              name.toLowerCase() != (identity.username ?? '').toLowerCase())) {
        throw const PixivException(
          'Pixiv bookmarks are read by numeric user id '
          '(fav:<id>). Sign in to Pixiv so Favorites can '
          'resolve your own id from the session.',
        );
      }
      if (!hasPixivSession(identity.headers)) {
        throw const PixivException(
          'Pixiv bookmarks need sign-in. $pixivSessionHelp',
        );
      }
      tags = tags.replaceFirst('fav:$name', 'fav:$selfId');
    }
    final bool r18Only = isPixivR18Host(identity.host);
    // §395: NSFW off hides Pixiv R-18 silently (empty
    // result, no error notice); the source itself is
    // already hidden in the switcher/accounts.
    if (r18Only && nsfwHiddenSwitch.value) return const [];
    final PixivSearchQuery translated = pixivSearchQuery(
      nsfwHiddenSwitch.value ? danbooruSafeOnlyTags(tags) : tags,
      r18Only: r18Only,
    );
    final int pageNumber = page ?? 1;
    switch (translated.kind) {
      case PixivQueryKind.home:
        // Home is Discovery (Okami 2026-12-10, HAR
        // pixiv-discovery.har): /ajax/discovery/artworks,
        // signed-in and guest alike. Not the followed-users
        // feed (that is the separate Newest followed
        // section), not ranking, and not the index-base
        // street mix (POST /ajax/street/v2/main, which
        // does not show NSFW). In the R-18 source Discovery
        // reads mode=r18. Discovery has no page parameter:
        // the site re-requests the same 60-item contract on
        // scroll and each batch is mostly new works (HAR
        // pixiv-discovery.har: three batches overlapping by
        // 2-3), so every logical page re-reads Discovery and
        // dedupes against the walk — returning empty after
        // page 1 left All/Image/Reading at "No more posts"
        // (Okami 2026-12-11, capturas 916/915/914). A batch
        // that repeats whole continues on the newest-by-users
        // stream instead of ending the grid.
        // Discovery serves illustration, manga and ugoira
        // (HAR pixiv-discovery.har: three 60-item pages,
        // illustType 0/1/2 — ugoira only 1-2 per page), so
        // filtering it for the Video chip left Home with
        // 2 videos and "No more posts" (Okami 2026-12-11,
        // captura 913). The Video chip reads the paginated
        // ugoira search instead ([_pixivUgoiraPage]); All /
        // Image keep Discovery. Novels on Home read the
        // separate discovery contract
        // (/ajax/discovery/novels, HAR
        // pixiv-discovery-novels.har) in [_pixivNovels].
        if (translated.ugoira) {
          return _pixivUgoiraPage(
            mode: translated.mode,
            pageNumber: pageNumber,
            cancelToken: cancelToken,
          );
        }
        final String artworksKey =
            'artworks:${translated.mode}:${translated.workType}';
        // §660: public guest Home must not die on a
        // Discovery bot check (desktop Anonymous, Okami
        // 2026-12-17). Discovery/ranking/search are public
        // all-ages surfaces, not login-forced; when the
        // guest Discovery read is challenged, serve the
        // public daily ranking for this chip instead of
        // "Failed to load posts". Signed-in Home keeps
        // Discovery (personalized) and its honest error.
        if (!hasPixivSession(identity.headers) && translated.mode != 'r18') {
          try {
            final Map<String, dynamic> guestJson = await pixivAjaxGet(
              dio,
              '/ajax/discovery/artworks',
              queryParameters: {
                'mode': translated.mode,
                'limit': 60,
                'lang': 'en',
              },
              cancelToken: cancelToken,
            );
            final List<Post> guestArtworks = _pixivDiscoveryFresh(
              artworksKey,
              _pixivModePosts(
                pixivPostsFromThumbnails(
                  guestJson,
                  workType: translated.workType,
                  orderIds: pixivDiscoveryIds(guestJson),
                ),
                translated.mode,
              ),
              pageNumber,
            );
            if (guestArtworks.isNotEmpty && translated.workType != 'all') {
              return guestArtworks;
            }
            if (guestArtworks.isNotEmpty) {
              // All also mixes novels below via the shared
              // path only when Discovery answered; a guest
              // batch that answered keeps that mix by
              // falling through with the batch recorded.
              // (Dedupe state already recorded it, so the
              // shared re-read would return it empty; serve
              // artworks + novels directly here.)
              try {
                final Map<String, dynamic> novelsJson = await pixivAjaxGet(
                  dio,
                  '/ajax/discovery/novels',
                  queryParameters: {
                    'mode': translated.mode,
                    'limit': 100,
                    'lang': 'en',
                  },
                  cancelToken: cancelToken,
                );
                final List<Post> novels = _pixivDiscoveryFresh(
                  'novels-all:${translated.mode}',
                  _pixivModePosts(
                    pixivNovelsFromDiscovery(novelsJson),
                    translated.mode,
                  ),
                  pageNumber,
                );
                return _interleavePixivPosts(guestArtworks, novels);
              } catch (e) {
                _pixivHotLogger.warn(
                  'Pixiv guest Home is artworks-only: the '
                  'Discovery novels leg failed ($e).',
                );
                return guestArtworks;
              }
            }
          } on PixivException catch (e) {
            _pixivHotLogger.warn(
              'Pixiv guest Discovery failed ($e); serving '
              'the public daily ranking instead.',
            );
            return _pixivRankingPage(
              r18: false,
              content: translated.workType == 'manga' ? 'manga' : 'illust',
              pageNumber: pageNumber,
              ugoira: false,
              cancelToken: cancelToken,
            );
          }
        }
        final Map<String, dynamic> json = await pixivAjaxGet(
          dio,
          '/ajax/discovery/artworks',
          queryParameters: {'mode': translated.mode, 'limit': 60, 'lang': 'en'},
          cancelToken: cancelToken,
        );
        List<Post> artworks = _pixivDiscoveryFresh(
          artworksKey,
          _pixivModePosts(
            pixivPostsFromThumbnails(
              json,
              workType: translated.workType,
              orderIds: pixivDiscoveryIds(json),
            ),
            translated.mode,
          ),
          pageNumber,
        );
        // A dry batch continues on newest-by-users — also
        // on page 1, where an empty page would end the
        // grid before page 2 is ever requested (R-18
        // Discovery repeats/mixes its small batch, Okami
        // 2026-12-11, capturas 922/920). Bounded: a newest
        // page that dedupes whole (already in the walk)
        // tries the next one instead of ending the grid.
        for (int attempt = 0; artworks.isEmpty && attempt < 3; attempt++) {
          final List<Post> newest = _pixivModePosts(
            await _pixivNewestIllustPage(
              type: translated.workType == 'manga' ? 'manga' : 'illust',
              mode: translated.mode,
              pageNumber:
                  _pixivDiscoveryFallbackPage(artworksKey, pageNumber) +
                  attempt,
              cursorKeyPrefix: 'discovery-fallback-illust',
              cancelToken: cancelToken,
            ),
            translated.mode,
          );
          if (newest.isEmpty) break;
          artworks = _pixivDiscoveryFresh(
            artworksKey,
            newest,
            pageNumber,
            restart: false,
          );
        }
        // Home on All (Okami 2026-12-11) combines Discovery
        // artworks and Discovery novels (`/ajax/discovery/novels`,
        // HAR pixiv-discovery-novels.har), interleaved 1:1 like
        // the combined Hot — not artworks alone. A chip other
        // than All keeps its own format only. If the novels leg
        // fails, Home still serves the artworks and logs the
        // fallback instead of failing the page.
        if (translated.workType != 'all') return artworks;
        List<Post> novels;
        try {
          final Map<String, dynamic> novelsJson = await pixivAjaxGet(
            dio,
            '/ajax/discovery/novels',
            queryParameters: {
              'mode': translated.mode,
              'limit': 100,
              'lang': 'en',
            },
            cancelToken: cancelToken,
          );
          // Discovery novels repeats its batch whole (HAR
          // pixiv-discovery-novels.har), so later All pages
          // dedupe to artworks-only until that leg runs dry
          // too; Reading alone continues on newest novels.
          novels = _pixivDiscoveryFresh(
            'novels-all:${translated.mode}',
            _pixivModePosts(
              pixivNovelsFromDiscovery(novelsJson),
              translated.mode,
            ),
            pageNumber,
          );
        } catch (e) {
          _pixivHotLogger.warn(
            'Pixiv Home is artworks-only: the Discovery novels '
            'leg failed ($e).',
          );
          return artworks;
        }
        return _interleavePixivPosts(artworks, novels);
      case PixivQueryKind.newestFollowed:
        // "Newest followed" (/following, Okami 2026-12-10):
        // newest works from followed users only, via
        // /ajax/follow_latest/illust (HAR
        // pixiv-newest-followed.har). A separate section
        // from Home — never mixed into it. Needs sign-in.
        // Followed has the site's three modes (Okami
        // 2026-12-11): /following combined (`mode=all`),
        // ?mode=safe and ?mode=r18 — `translated.mode`
        // already carries the right one (NSFW off appends
        // `rating:s`, NSFW on leaves `all`, the R-18 source
        // forces `r18`). Only `mode=all` is HAR-verified
        // on this ajax; `safe`/`r18` are by analogy with
        // the page params.
        if (!hasPixivSession(identity.headers)) {
          throw const PixivException(
            'Followed needs sign-in. $pixivSessionHelp',
          );
        }
        final Map<String, dynamic> followedJson = await pixivAjaxGet(
          dio,
          '/ajax/follow_latest/illust',
          queryParameters: {
            'p': pageNumber,
            'mode': translated.mode,
            'lang': 'en',
          },
          cancelToken: cancelToken,
        );
        return _pixivModePosts(
          pixivPostsFromThumbnails(
            followedJson,
            workType: translated.workType,
            orderIds: pixivPageIds(followedJson),
          ),
          translated.mode,
        );
      case PixivQueryKind.newestByUsers:
        // "Newest by users" (/new_illust.php): everyone's
        // newest works, NOT followed users (Home) and not
        // new accounts. HAR pixiv-newest-by-users*.har:
        // /ajax/illust/new?lastId=&limit=20&type=illust|manga
        // &r18=false|true, cursor-chained by body.lastId.
        // No ugoira variant was captured and filtering the
        // illust stream left the Video chip with a couple
        // of posts, so Video reads the paginated ugoira
        // search ([_pixivUgoiraPage]), same as Home.
        if (translated.mode == 'r18' && !hasPixivSession(identity.headers)) {
          throw const PixivException(
            'Pixiv R-18 newest needs sign-in. $pixivSessionHelp',
          );
        }
        if (translated.ugoira) {
          return _pixivUgoiraPage(
            mode: translated.mode,
            pageNumber: pageNumber,
            cancelToken: cancelToken,
          );
        }
        return _pixivModePosts(
          await _pixivNewestIllustPage(
            type: translated.workType == 'manga' ? 'manga' : 'illust',
            mode: translated.mode,
            pageNumber: pageNumber,
            cancelToken: cancelToken,
          ),
          translated.mode,
        );
      case PixivQueryKind.legacyR18:
        // Mobile R-18 tabs (HAR 2026-12-10): New and
        // Following are legacy phone pages, read as mobile.
        if (!hasPixivSession(identity.headers)) {
          throw const PixivException(
            'Pixiv R-18 needs sign-in. $pixivSessionHelp',
          );
        }
        final bool isNew = translated.r18Section == 'new';
        final String html = await fetchPixivLegacyHtml(
          dio,
          isNew ? '/new_illust_r18.php' : '/bookmark_new_illust.php',
          queryParameters: {
            if (!isNew) 'mode': 'r18',
            if (isNew && translated.workType != 'all')
              'type': translated.workType,
            if (pageNumber > 1) 'p': pageNumber,
          },
          cancelToken: cancelToken,
        );
        final List<Post> posts = pixivPostsFromLegacyHtml(
          html,
          workType: translated.workType,
        );
        if (posts.isEmpty && pageNumber == 1) {
          throw const PixivException(
            'Pixiv R-18 served no works with the saved '
            'session. Refresh the Pixiv website session '
            'and try again.',
          );
        }
        return posts;
      case PixivQueryKind.artwork:
        return [
          await _getPixiv(translated.illustId!, cancelToken: cancelToken),
        ];
      case PixivQueryKind.pages:
        final int illustId = translated.illustId!;
        final Map<String, dynamic> json = await pixivAjaxGet(
          dio,
          '/ajax/illust/$illustId',
          queryParameters: {'lang': 'en'},
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> pagesJson = await pixivAjaxGet(
          dio,
          '/ajax/illust/$illustId/pages',
          queryParameters: {'lang': 'en'},
          cancelToken: cancelToken,
        );
        final Object? pagesBody = pagesJson['body'];
        final List<Object?> pages = pagesBody is List
            ? pagesBody.cast<Object?>()
            : const [];
        final List<Post> children = [
          for (int i = 1; i < pages.length; i++)
            if (pixivPostFromDetail(json, page: i, pages: pages)
                case final Post post)
              post,
        ];
        final int perPage = limit ?? 75;
        final int start = (pageNumber - 1) * perPage;
        if (start >= children.length) return [];
        return children.sublist(start).take(perPage).toList();
      case PixivQueryKind.ranking:
        if (translated.r18Ranking) {
          // Exclusive NSFW section (popular.php?mode=r18,
          // the Pixiv R-18 source's Hot): that page exists
          // only in the phone browser, not on desktop
          // (Okami 2026-12-10), so the ranking read below
          // presents as mobile. Never served while NSFW is
          // off, and R-18 ranking needs the signed-in
          // session. The general drawer has no separate
          // Hot R-18 entry — the general Hot below combines
          // both rankings instead.
          // §395: hidden silently while NSFW is off.
          if (nsfwHiddenSwitch.value) return const [];
          if (!hasPixivSession(identity.headers)) {
            throw const PixivException(
              'Pixiv Hot R-18 needs sign-in. $pixivSessionHelp',
            );
          }
          return _pixivRankingPage(
            r18: true,
            content: translated.workType == 'all'
                ? 'illust'
                : translated.workType,
            pageNumber: pageNumber,
            ugoira: translated.ugoira,
            cancelToken: cancelToken,
          );
        }
        // General Hot (Okami 2026-12-11, combined): Pixiv
        // keeps one ranking per mode, so a single ranking
        // can never mix safe and NSFW. With NSFW on, Hot
        // reads both `daily` and `daily_r18` for the same
        // page and interleaves them 1:1 (daily first),
        // deduped by artwork id — the order is no longer
        // either ranking pure, by design. With NSFW off it
        // is daily only. The R-18 leg needs the signed-in
        // session; when it is missing or fails (challenge,
        // expired clearance), Hot still serves daily and
        // logs the fallback instead of failing the page.
        final List<Post> safe = await _pixivRankingPage(
          r18: false,
          content: translated.workType == 'all'
              ? 'illust'
              : translated.workType,
          pageNumber: pageNumber,
          ugoira: translated.ugoira,
          cancelToken: cancelToken,
        );
        if (nsfwHiddenSwitch.value) return safe;
        if (!hasPixivSession(identity.headers)) {
          _pixivHotLogger.warn(
            'Combined Pixiv Hot is daily-only: no Pixiv '
            'sign-in, so the daily_r18 ranking was skipped.',
          );
          return safe;
        }
        List<Post> spicy;
        try {
          spicy = await _pixivRankingPage(
            r18: true,
            content: translated.workType == 'all'
                ? 'illust'
                : translated.workType,
            pageNumber: pageNumber,
            ugoira: translated.ugoira,
            cancelToken: cancelToken,
          );
        } catch (e) {
          _pixivHotLogger.warn(
            'Combined Pixiv Hot is daily-only: the daily_r18 '
            'ranking failed ($e). Refresh the Pixiv website '
            'session and try again for the combined Hot.',
          );
          return safe;
        }
        return _interleavePixivPosts(safe, spicy);
      case PixivQueryKind.author:
        return _pixivAuthorWorks(
          translated.userId!,
          page: pageNumber,
          workType: translated.workType,
          r18Only: r18Only,
          cancelToken: cancelToken,
        );
      case PixivQueryKind.bookmarks:
        // Favourite tag (Okami 2026-12-11, captura 917):
        // 未分類 (721) showed the same grid as All
        // favourites. Two causes: the tagged request had
        // dropped the site's own `order=desc&mode=all`
        // (HAR pixiv-user-bookmarks.har) on the theory that
        // `mode=all` won over `tag`, and "All" only ever
        // read the public list (`rest=show`), so All and
        // the one public tag were the same list. The tagged
        // request keeps the site shape with `tag` set, and
        // All for the signed-in owner merges public +
        // private bookmarks (interleaved, deduped); another
        // user's All stays public-only, and a failed private
        // leg still serves the public list.
        Future<List<Post>> bookmarksLeg(String rest) async {
          final Map<String, dynamic> json = await pixivAjaxGet(
            dio,
            '/ajax/user/${translated.userId}/illusts/bookmarks',
            queryParameters: {
              'tag': translated.bookmarkTag ?? '',
              'offset': (pageNumber - 1) * 48,
              'limit': 48,
              'rest': rest,
              'order': 'desc',
              'mode': 'all',
              'lang': 'en',
            },
            cancelToken: cancelToken,
          );
          return pixivPostsFromBookmarks(
            json,
            workType: translated.workType,
          ).where((post) => !r18Only || post.rating == Rating.e).toList();
        }

        if (translated.bookmarkTag != null) {
          return bookmarksLeg(translated.bookmarkPrivate ? 'hide' : 'show');
        }
        final List<Post> public = await bookmarksLeg('show');
        final bool ownBookmarks =
            translated.userId != null &&
            translated.userId == _pixivSelfId() &&
            hasPixivSession(identity.headers);
        if (!ownBookmarks) return public;
        List<Post> private;
        try {
          private = await bookmarksLeg('hide');
        } catch (e) {
          _pixivHotLogger.warn(
            'Pixiv All favourites is public-only: the private '
            'bookmarks leg failed ($e).',
          );
          return public;
        }
        return _interleavePixivPosts(public, private);
      case PixivQueryKind.novels:
        return _pixivNovels(
          translated,
          page: pageNumber,
          cancelToken: cancelToken,
        );
      case PixivQueryKind.search:
        final String word = translated.word;
        final Map<String, dynamic> json = await pixivAjaxGet(
          dio,
          '/ajax/search/artworks/${Uri.encodeComponent(word)}',
          queryParameters: {
            'word': word,
            'order': translated.order,
            'mode': translated.mode,
            'p': pageNumber,
            's_mode': 's_tag',
            'type': translated.workType,
            'lang': 'en',
          },
          cancelToken: cancelToken,
        );
        return _pixivModePosts(pixivPostsFromSearch(json), translated.mode);
    }
  }

  /// Author/bookmarked novels carry no server rating mode:
  /// the R-18 source keeps only explicit novels there.
  List<Post> _pixivNovelRatingFilter(
    List<Post> posts,
    PixivSearchQuery translated,
  ) => translated.mode == 'r18'
      ? posts.where((post) => post.rating == Rating.e).toList()
      : posts;

  /// Novels (Reading chip): word search, author novels,
  /// bookmarked novels, or discovery when empty. Guest reads
  /// cover all-ages; R18 follows the saved session like
  /// artworks, and safe mode is forced by the NSFW switch
  /// through the translated mode.
  Future<List<Post>> _pixivNovels(
    PixivSearchQuery translated, {
    required int page,
    CancelToken? cancelToken,
  }) async {
    if (translated.newestFollowed) {
      // Newest followed novels (/ajax/follow_latest/novel,
      // HAR pixiv-newest-followed-novels.har): newest novels
      // from followed users only — the Reading side of the
      // separate Newest followed section, not Home. Same
      // three site modes as artworks (combined/safe/r18 via
      // `translated.mode`; only `mode=all` HAR-verified).
      if (!hasPixivSession(identity.headers)) {
        throw const PixivException('Followed needs sign-in. $pixivSessionHelp');
      }
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/follow_latest/novel',
        queryParameters: {'p': page, 'mode': translated.mode, 'lang': 'en'},
        cancelToken: cancelToken,
      );
      return _pixivNovelRatingFilter(
        pixivNovelsFromThumbnails(json, orderIds: pixivPageIds(json)),
        translated,
      );
    }
    if (translated.newestByUsers) {
      // Newest novels by everyone (/ajax/novel/new, HAR
      // pixiv-newest-by-users-novel*.har), cursor-chained
      // like illust; distinct from followed novels.
      if (translated.mode == 'r18' && !hasPixivSession(identity.headers)) {
        throw const PixivException(
          'Pixiv R-18 newest needs sign-in. $pixivSessionHelp',
        );
      }
      return _pixivNewestNovelPage(
        mode: translated.mode,
        pageNumber: page,
        cancelToken: cancelToken,
      );
    }
    if (translated.novelBookmarks && translated.userId != null) {
      // Same All-favourites merge as artworks: the owner's
      // private novel bookmarks belong in All too.
      Future<List<Post>> novelsLeg(String rest) async {
        final Map<String, dynamic> json = await pixivAjaxGet(
          dio,
          '/ajax/user/${translated.userId}/novels/bookmarks',
          queryParameters: {
            'tag': '',
            'offset': (page - 1) * 48,
            'limit': 48,
            'rest': rest,
            'lang': 'en',
          },
          cancelToken: cancelToken,
        );
        return _pixivNovelRatingFilter(
          pixivNovelsFromBookmarks(json),
          translated,
        );
      }

      final List<Post> public = await novelsLeg('show');
      final bool ownBookmarks =
          translated.userId == _pixivSelfId() &&
          hasPixivSession(identity.headers);
      if (!ownBookmarks) return public;
      try {
        return _interleavePixivPosts(public, await novelsLeg('hide'));
      } catch (e) {
        _pixivHotLogger.warn(
          'Pixiv All favourite novels is public-only: the '
          'private leg failed ($e).',
        );
        return public;
      }
    }
    if (translated.userId != null && translated.word.isEmpty) {
      // §346: profile/all (every novel id), not profile/top
      // (recent few only, which cut uploads at "No more
      // posts"); scan batches until the page fills after
      // the rating filter or ids exhaust.
      final List<int> sorted = await _pixivAuthorIds(translated.userId!, const [
        'novels',
      ], cancelToken: cancelToken);
      const int perPage = 48;
      final int skip = (page - 1) * perPage;
      final List<Post> collected = [];
      for (int start = 0; start < sorted.length; start += perPage) {
        final List<int> slice = sorted.sublist(start).take(perPage).toList();
        final Map<String, dynamic> json = await pixivAjaxGet(
          dio,
          '/ajax/user/${translated.userId}/novels',
          queryParameters: {'ids[]': slice, 'lang': 'en'},
          cancelToken: cancelToken,
        );
        collected.addAll(
          _pixivNovelRatingFilter(pixivNovelsFromWorks(json), translated),
        );
        if (collected.length >= skip + perPage) break;
      }
      if (skip >= collected.length) return [];
      return collected.sublist(skip).take(perPage).toList();
    }
    if (translated.r18Section == 'new' ||
        translated.r18Section == 'following') {
      final bool isNew = translated.r18Section == 'new';
      final String html = await fetchPixivLegacyHtml(
        dio,
        isNew ? '/novel/new_r18.php' : '/novel/bookmark_new.php',
        queryParameters: {if (!isNew) 'mode': 'r18', if (page > 1) 'p': page},
        cancelToken: cancelToken,
      );
      return pixivNovelsFromLegacyHtml(html);
    }
    if (translated.ranking && translated.word.isEmpty) {
      // Hot on the Reading chip (Okami 2026-12-11): the
      // novels ranking, not Discovery novels — Hot uses the
      // ranking of the chip's format. Combined like the
      // artwork Hot: daily + daily_r18 interleaved with NSFW
      // on, daily only with NSFW off; the R-18 leg needs the
      // session, and when it is missing or fails Hot still
      // serves daily and logs the fallback. The R-18 source
      // (mode r18) reads the daily_r18 leg alone.
      if (translated.mode == 'r18') {
        if (!hasPixivSession(identity.headers)) {
          throw const PixivException(
            'Pixiv R-18 novels ranking needs sign-in. '
            '$pixivSessionHelp',
          );
        }
        return _pixivNovelRankingPage(
          r18: true,
          pageNumber: page,
          cancelToken: cancelToken,
        );
      }
      final List<Post> safe = await _pixivNovelRankingPage(
        r18: false,
        pageNumber: page,
        cancelToken: cancelToken,
      );
      if (nsfwHiddenSwitch.value) return safe;
      if (!hasPixivSession(identity.headers)) {
        _pixivHotLogger.warn(
          'Combined Pixiv novels Hot is daily-only: no Pixiv '
          'sign-in, so the daily_r18 ranking was skipped.',
        );
        return safe;
      }
      List<Post> spicy;
      try {
        spicy = await _pixivNovelRankingPage(
          r18: true,
          pageNumber: page,
          cancelToken: cancelToken,
        );
      } catch (e) {
        _pixivHotLogger.warn(
          'Combined Pixiv novels Hot is daily-only: the '
          'daily_r18 ranking failed ($e). Refresh the Pixiv '
          'website session and try again for the combined Hot.',
        );
        return safe;
      }
      return _interleavePixivPosts(safe, spicy);
    }
    if (translated.word.isEmpty) {
      // Reading on Home is Discovery novels, paginated like
      // Discovery artworks: re-read per page and dedupe
      // against the walk instead of ending at page 1
      // ("No more posts", Okami 2026-12-11, captura 914).
      // This batch repeats whole (HAR
      // pixiv-discovery-novels.har served the identical 50
      // twice), so a dry page continues on the newest
      // novels stream (general, mode as translated).
      final String key = 'novels-reading:${translated.mode}';
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/discovery/novels',
        queryParameters: {'mode': translated.mode, 'limit': 100, 'lang': 'en'},
        cancelToken: cancelToken,
      );
      List<Post> fresh = _pixivDiscoveryFresh(
        key,
        _pixivModePosts(pixivNovelsFromDiscovery(json), translated.mode),
        page,
      );
      // Dry batch (repeated whole, or safe-only in the
      // R-18 source) continues on newest novels — page 1
      // included, bounded like the artworks walk above.
      for (int attempt = 0; fresh.isEmpty && attempt < 3; attempt++) {
        final List<Post> newest = _pixivModePosts(
          await _pixivNewestNovelPage(
            mode: translated.mode,
            pageNumber: _pixivDiscoveryFallbackPage(key, page) + attempt,
            cursorKeyPrefix: 'discovery-fallback-novel',
            cancelToken: cancelToken,
          ),
          translated.mode,
        );
        if (newest.isEmpty) break;
        fresh = _pixivDiscoveryFresh(key, newest, page, restart: false);
      }
      return fresh;
    }
    final String word = translated.word;
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/search/novels/${Uri.encodeComponent(word)}',
      queryParameters: {
        'word': word,
        'order': translated.order,
        'mode': translated.mode,
        'p': page,
        's_mode': 's_tag',
        'lang': 'en',
      },
      cancelToken: cancelToken,
    );
    return _pixivModePosts(pixivNovelsFromSearch(json), translated.mode);
  }

  /// Every work id of an author (§346): `/profile/all`
  /// lists all illust/manga/novel ids; `/profile/top` only
  /// the recent few, which cut artist uploads at 6 with
  /// "No more posts" (Okami 2026-12-14, user 31981350).
  /// Cached per user+sections for the paging walk.
  Future<List<int>> _pixivAuthorIds(
    int userId,
    List<String> sections, {
    CancelToken? cancelToken,
  }) async {
    final String key = '$userId:${sections.join(',')}';
    final List<int>? cached = _pixivAuthorIdsCache[key];
    if (cached != null) return cached;
    final Map<String, dynamic> all = await pixivAjaxGet(
      dio,
      '/ajax/user/$userId/profile/all',
      queryParameters: {'lang': 'en'},
      cancelToken: cancelToken,
    );
    final Object? body = all['body'];
    final Set<int> ids = {};
    if (body is Map) {
      for (final String section in sections) {
        final Object? works = body[section];
        if (works is Map) {
          for (final Object? k in works.keys) {
            final int? id = int.tryParse(k.toString());
            if (id != null) ids.add(id);
          }
        } else if (works is List) {
          for (final Object? k in works) {
            final int? id = int.tryParse(k.toString());
            if (id != null) ids.add(id);
          }
        }
      }
    }
    final List<int> sorted = ids.toList()..sort((a, b) => b.compareTo(a));
    _pixivAuthorIdsCache[key] = sorted;
    return sorted;
  }

  /// An author's works: profile/all lists every work id,
  /// then profile/illusts hydrates batches of 48 newest
  /// first. Work-type/R-18 filters scan further batches
  /// until the page fills or ids exhaust, so a filtered
  /// chip never ends early (§346).
  Future<List<Post>> _pixivAuthorWorks(
    int userId, {
    required int page,
    String workType = 'all',
    bool r18Only = false,
    CancelToken? cancelToken,
  }) async {
    final List<int> sorted = await _pixivAuthorIds(userId, const [
      'illusts',
      'manga',
    ], cancelToken: cancelToken);
    const int perPage = 48;
    final int skip = (page - 1) * perPage;
    final List<Post> collected = [];
    final Set<int> seen = {};
    for (int start = 0; start < sorted.length; start += perPage) {
      final List<int> slice = sorted.sublist(start).take(perPage).toList();
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/user/$userId/profile/illusts',
        queryParameters: {
          'ids[]': slice,
          'work_category': 'illustManga',
          'is_first_page': start == 0 ? 1 : 0,
          'lang': 'en',
        },
        cancelToken: cancelToken,
      );
      for (final Post post in pixivPostsFromWorks(json, workType: workType)) {
        if (r18Only && post.rating != Rating.e) continue;
        if (seen.add(post.id)) collected.add(post);
      }
      if (collected.length >= skip + perPage) break;
    }
    collected.sort((a, b) => b.id.compareTo(a.id));
    if (skip >= collected.length) return [];
    return collected.sublist(skip).take(perPage).toList();
  }

  /// Bookmark/un-bookmark (the heart). Writes need the website
  /// session plus the CSRF token from a Pixiv page.
  Future<void> _pixivSetBookmark(int postId, {required bool bookmark}) async {
    try {
      await _pixivSetBookmarkDio(postId, bookmark: bookmark);
    } on PixivException {
      // §1161: any Dio failure retries hidden seeded.
      // §1139 (Okami 2026-12-28 11:37 CST, PC: «Ya inicie
      // sesión en pixiv pero da error al dar like», bot
      // check notice): Dio replaying the saved jar is
      // challenged while the embedded browser session is
      // live. Retry once inside that hidden session
      // (live cookies + page CSRF, neither exposed);
      // the saved session is never deleted.
      final bool ok = await _pixivBookmarkHidden(postId, bookmark: bookmark);
      if (!ok) rethrow;
    }
  }

  Future<bool> _pixivBookmarkHidden(
    int postId, {
    required bool bookmark,
  }) async {
    final WebsiteJsonPoster? poster = websiteJsonPoster;
    final int illustId = pixivDecodePagePostId(postId)?.illustId ?? postId;
    final int? bookmarkId = _pixivBookmarkIds[illustId];
    if (poster == null || (!bookmark && bookmarkId == null)) {
      _pixivLikeLogger.info('PixivLike leg', {
        'action': bookmark ? 'add' : 'delete',
        'leg': 'hidden',
        'outcome': poster == null ? 'no-poster' : 'no-bookmark-id',
      });
      return false;
    }
    // §1206: seed cookies + Web Storage (poster gained
    // storage seeding; cookie-only could run guest,
    // §1181 shape) and log counts only.
    // §1278: session-only seed first — the full family
    // jar carried an accounts-minted clearance www
    // challenges (see pixivHiddenSeedCookies).
    // §1300: session-only alone still stood on the
    // interstitial when the headless window could not
    // mint a fresh clearance (§1286 lesson); retry
    // once with session + stored transport, family
    // cookies still out. An answered-but-unconfirmed
    // toggle never re-posts.
    final List<Map<String, String>> attempts = pixivHiddenSeedAttempts(
      identity.headers,
    );
    final Map<String, String> storage = customHostWebStorageRawEntries(
      identity.headers,
    );
    // §1380 (Okami 2027-01-01 11:30 CST, Android R18
    // build §1352–§1375): csrf challenge-page, hidden
    // failed-timeout attempt=0 seeded=1 — with no
    // transport seed differing, that was the ONLY
    // attempt, so a cold navigation that timed out
    // never got the warm retry §1300 intended. One
    // warm retry of the last seed after a timeout
    // (page may now stand cleared); an answered
    // toggle still never re-posts.
    bool warmRetried = false;
    for (int attempt = 0; attempt < attempts.length; attempt++) {
      final Map<String, String> seed = attempts[attempt];
      final Stopwatch watch = Stopwatch()..start();
      try {
        final String raw = await poster(
          pageUrl: '$pixivBaseUrl/artworks/$illustId',
          url: bookmark
              ? '$pixivBaseUrl/ajax/illusts/bookmarks/add'
              : '$pixivBaseUrl/ajax/illusts/bookmarks/delete',
          body: jsonEncode(
            bookmark
                ? {
                    'illust_id': illustId.toString(),
                    'restrict': 0,
                    'comment': '',
                    'tags': <String>[],
                  }
                : {'bookmark_id': bookmarkId.toString()},
          ),
          csrfTokenFromPage: true,
          // §1278: site XHR shape, like other write legs.
          headers: const {'x-requested-with': 'XMLHttpRequest'},
          seedCookies: seed,
          seedWebStorage: storage,
        ).timeout(const Duration(seconds: 60));
        final int? newId = pixivBookmarkIdFromAjax(raw);
        final bool ok = pixivBookmarkAjaxOk(raw);
        _pixivLikeLogger.info('PixivLike leg', {
          'action': bookmark ? 'add' : 'delete',
          'leg': 'hidden',
          'outcome': ok ? 'ok' : 'unconfirmed',
          'attempt': attempt,
          'seeded': seed.length,
          'storage': storage.length,
          'ms': watch.elapsedMilliseconds,
        });
        if (ok && bookmark && newId != null) {
          _pixivBookmarkIds[illustId] = newId;
        }
        if (ok && !bookmark) _pixivBookmarkIds.remove(illustId);
        return ok;
      } on Object catch (e) {
        final String outcome = hiddenSessionFailureOutcome(e);
        _pixivLikeLogger.info('PixivLike leg', {
          'action': bookmark ? 'add' : 'delete',
          'leg': 'hidden',
          // §1206: name failure class, not bare error.
          'outcome': outcome,
          'attempt': attempt,
          'seeded': seed.length,
          'storage': storage.length,
          'ms': watch.elapsedMilliseconds,
        });
        if (outcome == 'failed-timeout' &&
            attempt == attempts.length - 1 &&
            !warmRetried) {
          warmRetried = true;
          attempt--;
        }
      }
    }
    return false;
  }

  Future<void> _pixivSetBookmarkDio(
    int postId, {
    required bool bookmark,
  }) async {
    if (!hasPixivSession(identity.headers)) {
      throw const PixivException(
        'Pixiv bookmarks need sign-in. $pixivSessionHelp',
      );
    }
    if (pixivDecodeNovelPostId(postId) != null) {
      throw const PixivException(
        'Bookmarking Pixiv novels is not supported yet; '
        'use Read to import the novel instead.',
      );
    }
    final int illustId = pixivDecodePagePostId(postId)?.illustId ?? postId;
    final String token = await _pixivCsrfToken(illustId: illustId);
    try {
      if (bookmark) {
        final Response response = await dio.post(
          '$pixivBaseUrl/ajax/illusts/bookmarks/add',
          data: {
            'illust_id': illustId.toString(),
            'restrict': 0,
            'comment': '',
            'tags': <String>[],
          },
          options: Options(
            // §850: the site's own XHR shape — artwork
            // page referer + Origin, JSON body.
            contentType: Headers.jsonContentType,
            headers: {
              'Referer': '$pixivBaseUrl/artworks/$illustId',
              'Origin': pixivBaseUrl,
              'x-csrf-token': token,

              'x-requested-with': 'XMLHttpRequest',
            },
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        _pixivThrowOnAjaxError(response);
        // §1288: only a confirmed envelope with the
        // new bookmark id counts; an unconfirmed 200
        // throws so the hidden seeded leg retries
        // instead of filling the heart unregistered.
        if (!pixivBookmarkWriteConfirmed(response.data, bookmark: true)) {
          _pixivLikeLogger.info('PixivLike leg', {
            'action': 'add',
            'leg': 'dio',
            'outcome': 'unconfirmed',
            'status': response.statusCode,
          });
          throw const PixivException(
            'Pixiv did not confirm the like. Try again later.',
          );
        }
        final int? newId = pixivBookmarkIdFromAjax(
          jsonEncode(pixivAjaxEnvelope(response.data)),
        );
        if (newId != null) _pixivBookmarkIds[illustId] = newId;
        _pixivLikeLogger.info('PixivLike leg', {
          'action': 'add',
          'leg': 'dio',
          'outcome': 'ok',
          'status': response.statusCode,
          'r18Identity': isPixivR18Host(identity.host),
        });
        return;
      }
      int? bookmarkId = _pixivBookmarkIds[illustId];
      if (bookmarkId == null) {
        // Cold toggle: fetch the detail to learn the bookmark id.
        await _getPixiv(illustId);
        bookmarkId = _pixivBookmarkIds[illustId];
      }
      if (bookmarkId == null) return;
      final Response response = await dio.post(
        '$pixivBaseUrl/ajax/illusts/bookmarks/delete',
        data: {'bookmark_id': bookmarkId.toString()},
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'Referer': '$pixivBaseUrl/artworks/$illustId',
            'Origin': pixivBaseUrl,
            'x-csrf-token': token,

            'x-requested-with': 'XMLHttpRequest',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      _pixivThrowOnAjaxError(response);
      if (!pixivBookmarkWriteConfirmed(response.data, bookmark: false)) {
        _pixivLikeLogger.info('PixivLike leg', {
          'action': 'delete',
          'leg': 'dio',
          'outcome': 'unconfirmed',
          'status': response.statusCode,
        });
        throw const PixivException(
          'Pixiv did not confirm removing the like. Try again later.',
        );
      }
      _pixivBookmarkIds.remove(illustId);
      _pixivLikeLogger.info('PixivLike leg', {
        'action': 'delete',
        'outcome': 'ok',
        'status': response.statusCode,
        'r18Identity': isPixivR18Host(identity.host),
      });
    } on DioException catch (e) {
      _pixivLikeLogger.info('PixivLike leg', {
        'action': bookmark ? 'add' : 'delete',
        'outcome': e.response?.statusCode == 403 ? 'http-403' : 'network',
        'status': e.response?.statusCode,
        'r18Identity': isPixivR18Host(identity.host),
      });
      if (e.response?.statusCode == 403) {
        throw const PixivChallengeException(
          pixivChallengeWithSessionHelp,
          'http-403',
          403,
        );
      }
      throw PixivException(
        'Pixiv bookmark failed (HTTP ${e.response?.statusCode}). '
        'Try again later.',
        statusCode: e.response?.statusCode,
      );
    }
  }

  void _pixivThrowOnAjaxError(Response response) {
    final Object? data = response.data;
    // §1288: a JSON-string envelope counts too —
    // error:true inside a string used to pass as
    // success and the like never registered.
    final Map<dynamic, dynamic>? envelope = pixivAjaxEnvelope(data);
    final bool failed =
        (data is String && isPixivChallengeHtml(data)) ||
        (envelope != null && envelope['error'] == true) ||
        (response.statusCode ?? 200) >= 400;
    if (failed) {
      _pixivLikeLogger.info('PixivLike leg', {
        'action': 'bookmark',
        'outcome': data is String && isPixivChallengeHtml(data)
            ? 'challenge-page'
            : response.statusCode == 403
            ? 'http-403'
            : envelope != null && envelope['error'] == true
            ? 'ajax-error'
            : 'http-error',
        'status': response.statusCode,
        'r18Identity': isPixivR18Host(identity.host),
      });
    }
    if (data is String && isPixivChallengeHtml(data)) {
      throw PixivChallengeException(
        pixivChallengeWithSessionHelp,
        'challenge-page',
        response.statusCode,
      );
    }
    if (envelope != null && envelope['error'] == true) {
      throw PixivException(
        'Pixiv: ${envelope['message'] ?? 'bookmark failed'}',
        statusCode: response.statusCode,
      );
    }
    if ((response.statusCode ?? 200) >= 400) {
      if (response.statusCode == 403) {
        throw const PixivChallengeException(
          pixivChallengeWithSessionHelp,
          'http-403',
          403,
        );
      }
      throw PixivException(
        'Pixiv answered HTTP ${response.statusCode}. Try again later.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<String> _pixivCsrfToken({int? illustId}) async {
    // §937: home first, then the artwork page itself. A
    // signed-in home that carries no readable token shape
    // no longer reads as "session expired" after a
    // Reconnect; each leg logs its outcome (no token or
    // cookie values) and the error names the cause.
    final List<({String leg, String url})> legs = [
      (leg: 'home', url: '$pixivBaseUrl/'),
      if (illustId != null)
        (leg: 'artwork', url: '$pixivBaseUrl/artworks/$illustId'),
    ];
    String lastOutcome = 'guest-page';
    int? lastStatus;
    for (final ({String leg, String url}) leg in legs) {
      final Response response;
      try {
        response = await dio.get(
          leg.url,
          options: Options(
            responseType: ResponseType.plain,
            headers: {'Referer': leg.url},
            // §850: the CSRF page must be the signed-in
            // page, never a guest-fallback token.
            extra: const {'pixivNoGuestFallback': true},
            validateStatus: (status) => status != null && status < 500,
          ),
        );
      } on DioException catch (e) {
        _pixivLikeLogger.info('PixivLike leg', {
          'action': 'csrf',
          'leg': leg.leg,
          'outcome': e.response?.statusCode == 403 ? 'http-403' : 'network',
          'status': e.response?.statusCode,
          'r18Identity': isPixivR18Host(identity.host),
        });
        // §1380: a challenged home leg no longer ends
        // the csrf walk — the artwork leg may answer.
        if (leg.leg != legs.last.leg) {
          lastOutcome = 'challenge-page';
          lastStatus = e.response?.statusCode;
          continue;
        }
        if (e.response?.statusCode == 403) {
          throw const PixivChallengeException(
            pixivChallengeWithSessionHelp,
            'http-403',
            403,
          );
        }
        throw const PixivException(
          'Could not reach Pixiv to bookmark. Try again later.',
        );
      }
      final Object? data = response.data;
      final String html = data is String ? data : '';
      final int? selfId = _pixivSelfId();
      final String outcome = pixivCsrfPageOutcome(html, sessionUserId: selfId);
      lastOutcome = outcome;
      lastStatus = response.statusCode;
      _pixivLikeLogger.info('PixivLike leg', {
        'action': 'csrf',
        'leg': leg.leg,
        'outcome': outcome,
        'status': response.statusCode,
        'hasSession': hasPixivSession(identity.headers),
        'r18Identity': isPixivR18Host(identity.host),
      });
      if (outcome == 'ok') return pixivCsrfToken(html)!;
      // §1380: challenge on home, try artwork before
      // giving up to the hidden leg.
      if (outcome == 'challenge-page' && leg.leg == legs.last.leg) {
        throw PixivChallengeException(
          pixivChallengeWithSessionHelp,
          'challenge-page',
          response.statusCode,
        );
      }
    }
    throw PixivException(switch (lastOutcome) {
      'user-mismatch' =>
        'Pixiv answered with a different account than the '
            'saved session. Reconnect the Pixiv website '
            'session (Edit account) and try again.',
      'signed-in-no-token' =>
        'Pixiv shows you signed in, but no CSRF token was '
            'found on the page, so the like cannot be sent. '
            'Export the log after trying again so the '
            'PixivLike leg can be read.',
      _ => 'Pixiv session expired or challenged. $pixivSessionHelp',
    }, statusCode: lastStatus);
  }
}
