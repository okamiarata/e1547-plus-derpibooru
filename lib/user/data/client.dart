import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:xml/xml.dart';

class UserClient {
  UserClient({
    required this.dio,
    required this.identity,
    this.twitterRetryDelay,
    BlueskySessionStore? blueskySession,
    DeviantArtSessionStore? deviantArtSession,
  }) : blueskySession =
           blueskySession ?? BlueskySessionStore(headers: identity.headers),
       deviantArtSession =
           deviantArtSession ??
           DeviantArtSessionStore(headers: identity.headers);

  final Dio dio;
  final Identity identity;

  /// Test hook for FxTwitter retry pacing.
  final TwitterRetryDelay? twitterRetryDelay;

  /// The Bluesky session shared with the post/account clients.
  final BlueskySessionStore blueskySession;

  /// The DeviantArt OAuth session shared with the post/account
  /// clients (§321 Follow/watch).
  final DeviantArtSessionStore deviantArtSession;

  late final BlueskyApiClient _bluesky = BlueskyApiClient(
    dio: dio,
    store: blueskySession,
  );

  /// Actor-search cursors by query+limit, walked like post pages.
  final Map<String, Map<int, String?>> _blueskyActorCursors = {};

  /// Whether this client talks to a Philomena host (Derpibooru,
  /// Furbooru, Ponybooru, Tantabus) instead of an e621/Danbooru host.
  bool get _isPhilomena => isPhilomenaHost(identity.host);

  /// Whether this client talks to FurAffinity instead of an
  /// e621/Danbooru host. FurAffinity user ids are UUIDs, not
  /// integers, so users are only ever looked up by name.
  bool get _isFurAffinity => isFurAffinityHost(identity.host);

  /// Whether this client talks to Twitter / X instead of an
  /// e621/Danbooru host. Profiles come from FxTwitter v2
  /// (`/2/profile/{handle}`); there is no `/2/user/{id}` endpoint,
  /// so users are only ever looked up by handle.
  bool get _isTwitter => isTwitterHost(identity.host);

  /// Whether this client talks to DeviantArt instead of an
  /// e621/Danbooru host. Profiles come from the public RSS
  /// gallery: the first item carries the author name and avatar.
  /// There is no numeric user id to look up.
  bool get _isDeviantArt => isDeviantArtHost(identity.host);

  /// Whether this client talks to the Yerf Historical Archive
  /// instead of an e621/Danbooru host. Profiles are artist
  /// gallery pages (`/<slug>`); there is no numeric user id.
  bool get _isYerf => isYerfHost(identity.host);

  /// §678 Yerf VCL: artists are artist tags, no user ids.
  bool get _isYerfVcl => isYerfVclHost(identity.host);

  /// §689 Pawchive creators are service/id pairs.
  bool get _isPawchive => isPawchiveHost(identity.host);

  /// Whether this client talks to Bluesky: profiles by handle/DID
  /// and actor search through the AT Protocol AppView.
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

  String get _komgaBase =>
      normalizeKomgaServerUrl(identity.host) ?? identity.host;

  bool get _isEhentai => isEhentaiFamilyHost(identity.host);

  bool get _isFursuitDb => isFursuitDbHost(identity.host);

  bool get _isTailspace => isTailspaceHost(identity.host);

  bool get _isFurPic => isFurPicHost(identity.host);

  CustomHostSource? get _customHostSource =>
      customHostGallerySourceForHost(identity.host);

  bool get _isWildDream => isWildDreamHost(identity.host);

  bool get _isBooth => isBoothHost(identity.host);

  bool get _isItch => isItchHost(identity.host);

  bool get _isSoFurry => isSoFurryHost(identity.host);

  bool get _isFList => isFListHost(identity.host);

  bool get _isNewgrounds => isNewgroundsHost(identity.host);

  bool get _isPicarto => isPicartoHost(identity.host);

  /// §1162 log enmienda: MyHentaiGallery/MyMangaGallery
  /// have no e621-shaped user endpoint.
  bool get _isMyGallery => isMyGalleryHost(identity.host);

  /// §1165 log enmienda: VerComicsPorno/VerMangaPorno
  /// are guest-only (§1042) with no e621-shaped user
  /// endpoint either.
  bool get _isVerGuest =>
      isVerComicsPornoHost(identity.host) ||
      isVerMangaPornoHost(identity.host) ||
      // §1188: Nyiff guest-only, no user endpoint.
      isNyiffHost(identity.host) ||
      // §1280: LionWebsite guest-only, no user endpoint.
      isLionWebsiteHost(identity.host) ||
      // §1280: Yiff Party guest-only, no user endpoint.
      isYiffPartyHost(identity.host);

  /// §1185 log amendment: Tumblr has no e621-shaped
  /// user endpoint either.
  bool get _isTumblr => isTumblrHost(identity.host);

  /// §1384: Comix and every known non-booru sister
  /// without its own branch above has no e621-shaped
  /// /users/<name>.json either (Comix 404 in Okami's
  /// Android log 2027-01-01). Own profile is the
  /// username itself, never an invented-route hit.
  bool get _isKnownNonBooru => isKnownNonBooruHost(identity.host);

  /// §321: whether this source has a verified real Follow
  /// (watch/follow on the source itself, distinct from the
  /// local Subscribe). Pixiv (website session), Bluesky (AT
  /// Protocol), DeviantArt (official OAuth API) and
  /// FurAffinity (watch/unwatch POST with the profile page's
  /// own nonce, §329/§332 HAR 2026-12-14) only; other sources
  /// keep Subscribe local and are reported pending HAR
  /// instead of faking a follow.
  bool get supportsArtistFollow =>
      _isPixiv ||
      _isBluesky ||
      _isDeviantArt ||
      _isFurAffinity ||
      _isWeasyl ||
      _isItaku ||
      _isInkbunny ||
      _isTailspace ||
      _isBooth ||
      _isSoFurry ||
      _isWildDream ||
      // §871 Pawchive favourite-creator write (HAR).
      _isPawchive ||
      // §1201 Newgrounds fan/follow form the artist
      // profile itself serves (never a guessed route).
      _isNewgrounds ||
      // §1204 Picarto channel follow HAR
      // (updatefollowChannel with desired state).
      _isPicarto ||
      // §354: only when the Dev Tools spec declared a
      // follow endpoint (never faked without one).
      (jsonGallerySpecForHost(identity.host)?.hasFollow ?? false);

  /// §423: whether a session that can actually Follow is
  /// stored. This — not a saved username — gates the
  /// Follow button: a SoFurry website session with no
  /// username saved still follows (Okami: Follow missing
  /// in detail while signed in), and a username with no
  /// session must not show a Follow that can only fail.
  /// Mirrors the gates in [artistFollowState].
  bool get hasArtistFollowSession {
    if (_isPixiv) return hasPixivSession(identity.headers);
    if (_isBluesky) return blueskySession.hasSession;
    if (_isDeviantArt) {
      return DeviantArtApiClient(dio: dio, store: deviantArtSession).hasSession;
    }
    if (_isFurAffinity) return hasFurAffinitySession(identity.headers);
    if (_isWeasyl) return hasWeasylSession(identity.headers);
    if (_isItaku) return hasItakuSession(identity.headers);
    if (_isInkbunny) return hasInkbunnySession(identity.headers);
    if (_isTailspace) return hasCustomHostSession(identity.headers);
    if (_isBooth) {
      return hasPixivFamilySession(identity.headers, identity.host);
    }
    if (_isSoFurry) {
      final String? cookie = soFurryWebsiteCookie(identity.headers);
      return cookie != null && cookie.isNotEmpty;
    }
    if (_isWildDream) return hasWildDreamSession(identity.headers);
    if (_isPawchive) return hasPawchiveSession(identity.headers);
    if (_isNewgrounds) return newgroundsHasSessionCookie(identity.headers);
    if (_isPicarto) return hasPicartoSession(identity.headers);
    final JsonGallerySpec? jsonSpec = jsonGallerySpecForHost(identity.host);
    if (jsonSpec != null && jsonSpec.hasFollow) {
      return jsonGallerySignedIn(jsonSpec, identity.headers);
    }
    return false;
  }

  // §1252: canonical www like the post client §1223 — the
  // apex redirect drops Cookie and an apex-seeded hidden
  // leg is guest on www, so follows/profile skeletoned.
  String get _furAffinityBase {
    final Uri uri = Uri.parse(normalizeHostUrl(identity.host));
    final String host = uri.host.toLowerCase();
    if (host.isEmpty || host.startsWith('www.')) return uri.origin;
    return uri.replace(host: 'www.$host').origin;
  }

  /// §329 FurAffinity page read with the same transport as
  /// profile reads: Dio with the stored session first, hidden
  /// WebView fallback on a Cloudflare challenge. Signed action
  /// URLs never go through here (they would be logged).
  Future<String> _furAffinityHtml(String path) async {
    Future<String> viaDio() async {
      try {
        final Response response = await dio.get(
          '$_furAffinityBase$path',
          options: Options(responseType: ResponseType.plain),
        );
        final String html = response.data as String? ?? '';
        if (isCloudflareChallenge(response) ||
            isFurAffinityChallengeHtml(html)) {
          throw FurAffinityChallengeException(
            requestOptions: response.requestOptions,
            response: response,
          );
        }
        return html;
      } on DioException catch (e) {
        if (e is FurAffinityChallengeException) rethrow;
        if (isCloudflareChallenge(e.response) ||
            e.response?.statusCode == 403 ||
            e.response?.statusCode == 400 ||
            e.response?.statusCode == 503) {
          throw FurAffinityChallengeException(
            requestOptions: e.requestOptions,
            response: e.response,
          );
        }
        rethrow;
      }
    }

    try {
      return await viaDio();
    } on FurAffinityChallengeException catch (failure) {
      final String html;
      try {
        html = await FurAffinityWebExecutor.readDocument(
          host: Uri.parse(_furAffinityBase).host,
          url: '$_furAffinityBase$path',
          // §1190: seeded like every other hidden leg.
          seedCookies: hiddenSeedCookies(identity.headers),
          seedWebStorage: customHostWebStorageRawEntries(identity.headers),
        ).timeout(const Duration(seconds: 40));
      } on Object {
        throw failure;
      }
      if (isFurAffinityChallengeHtml(html)) throw failure;
      return html;
    }
  }

  void _requireFurAffinitySession() {
    if (!hasFurAffinitySession(identity.headers)) {
      throw UnsupportedError(
        'FurAffinity session expired or missing: sign in again '
        'in Edit account.',
      );
    }
  }

  Future<String> _weasylHtml(String path) async {
    final Response response = await dio.get(
      '$weasylBaseUrl$path',
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/html'},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if ((response.statusCode ?? 200) >= 400) {
      throw WeasylException(
        'Weasyl could not answer (${response.statusCode}). '
        'Reconnect the website session in Edit account.',
      );
    }
    return response.data as String? ?? '';
  }

  void _requireWeasylSession() {
    if (!hasWeasylSession(identity.headers)) {
      throw const WeasylException(
        'Weasyl Follow needs the website session: sign in on '
        'Weasyl in Edit account (the API key alone cannot follow).',
      );
    }
  }

  /// §330 artists the signed-in user follows on Weasyl
  /// (`/following/<own username>`).
  /// §331 one page of artists followed on Pixiv.
  Future<({List<PixivFollow> users, int total})> pixivFollows({
    int offset = 0,
  }) async {
    if (!hasPixivSession(identity.headers)) {
      throw const PixivException(
        'Pixiv Follows needs sign-in. $pixivSessionHelp',
      );
    }
    final int? selfId =
        pixivUserIdFromSession(identity.headers) ??
        int.tryParse(identity.username ?? '');
    if (selfId == null) {
      throw const PixivException(
        'Pixiv account id unknown; reconnect in Edit account.',
      );
    }
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/user/$selfId/following',
      queryParameters: {
        'offset': offset,
        'limit': 24,
        'rest': 'show',
        'tag': '',
        'acceptingRequests': 0,
        'lang': 'en',
      },
    );
    return pixivFollowingPage(json);
  }

  /// §348 suggested Pixiv artists (`/ajax/discovery/users`,
  /// HAR pixiv-discovery-users); signed-in only.
  Future<List<PixivFollow>> pixivSuggestedArtists() async {
    if (!hasPixivSession(identity.headers)) {
      throw const PixivException(
        'Pixiv Suggested Artists needs sign-in. $pixivSessionHelp',
      );
    }
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/discovery/users',
      queryParameters: {'limit': 20, 'lang': 'en'},
    );
    return pixivSuggestedUsers(json);
  }

  Future<List<WeasylFollow>> weasylFollows() async {
    _requireWeasylSession();
    final String own = identity.username ?? '';
    if (own.isEmpty) {
      throw const WeasylException('Sign in to Weasyl first.');
    }
    final String html = await _weasylHtml(
      '/following/${Uri.encodeComponent(own)}',
    );
    return weasylFollowingHtml(html, exclude: own);
  }

  /// §1261/§1262 enmienda: MyGallery follows from
  /// the account page `/user/following` (both
  /// sisters, own host each).
  Future<List<MyGalleryFollow>> myGalleryFollowsList() {
    if (!_isMyGallery) {
      throw UnsupportedError('MyGallery follows need a MyGallery source.');
    }
    return myGalleryFollows(
      dio,
      identity.host,
      sessionHeaders: identity.headers,
      username: identity.username,
    );
  }

  void _requireItakuSession() {
    if (!hasItakuSession(identity.headers)) {
      throw const ItakuException(
        'Itaku Follow needs the website session: sign in on '
        'Itaku in Edit account.',
      );
    }
  }

  /// §333 artists followed / bookmarked on Itaku itself.
  Future<List<ItakuFollow>> itakuFollowsList() async {
    _requireItakuSession();
    final String own = identity.username ?? '';
    if (own.isEmpty) throw const ItakuException('Sign in to Itaku first.');
    return itakuFollows(dio, own);
  }

  Future<List<ItakuFollow>> itakuBookmarkedArtistsList() async {
    _requireItakuSession();
    final String own = identity.username ?? '';
    if (own.isEmpty) throw const ItakuException('Sign in to Itaku first.');
    return itakuBookmarkedArtists(dio, own);
  }

  /// §1256 Artists index (guest-complete, like
  /// Pawchive's): newest profiles page, no session
  /// required; follow state rides the saved session
  /// when present.
  Future<ItakuArtistsResult> itakuArtistsBrowsePage({int page = 1}) =>
      itakuArtistsBrowse(dio, page: page);

  /// §1256 exact-username artist search.
  Future<ItakuFollow?> itakuArtistSearch(String username) =>
      itakuArtistByUsername(dio, username);

  Future<String> _inkbunnyHtml(String path) async {
    final Response response = await dio.get(
      '$inkbunnyBaseUrl$path',
      options: Options(
        responseType: ResponseType.plain,
        headers: const {'Accept': 'text/html'},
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

  void _requireInkbunnySession() {
    if (!hasInkbunnySession(identity.headers)) {
      throw const InkbunnyException(
        'Inkbunny Follow needs the website session: sign in '
        'on Inkbunny in Edit account (the API session alone '
        'cannot follow).',
      );
    }
  }

  /// §335 artists watched on Inkbunny itself: own id from
  /// the signed profile page, then the watch list
  /// (`watchlist_process.php?mode=watching&user_id=<own>`,
  /// which lands on `usersviewall.php?mode=watching`),
  /// paginated until a page adds nobody new.
  Future<List<InkbunnyFollow>> inkbunnyFollows() async {
    _requireInkbunnySession();
    final String own = identity.username ?? '';
    if (own.isEmpty) {
      throw const InkbunnyException('Sign in to Inkbunny first.');
    }
    final int? ownId = inkbunnyOwnUserId(await _inkbunnyHtml('/profile.php'));
    if (ownId == null) {
      throw const InkbunnyException(
        'Inkbunny session expired or unreadable; reconnect '
        'the website session in Edit account.',
      );
    }
    final List<InkbunnyFollow> follows = [];
    final Set<String> seen = {};
    for (int page = 1; page <= 20; page++) {
      final String html = await _inkbunnyHtml(
        page == 1
            ? '/watchlist_process.php?mode=watching&user_id=$ownId'
            : '/usersviewall.php?mode=watching&user_id=$ownId'
                  '&page=$page&namesonly=',
      );
      int added = 0;
      for (final InkbunnyFollow follow in inkbunnyMembersHtml(
        html,
        exclude: own,
      )) {
        if (seen.add(follow.username.toLowerCase())) {
          follows.add(follow);
          added++;
        }
      }
      if (added == 0) break;
    }
    return follows;
  }

  void _requireTailspaceSession() {
    if (!hasCustomHostSession(identity.headers)) {
      throw const TailspaceException(
        'Tailspace Follow needs the website session: sign '
        'in on Tailspace in Edit account and save with the '
        'checkmark.',
      );
    }
  }

  Future<String> _tailspaceData(String path) async {
    final Response response = await dio.get(
      '$tailspaceBaseUrl$path',
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if ((response.statusCode ?? 200) >= 400) {
      throw TailspaceException(
        'Tailspace could not answer (${response.statusCode}). '
        'Reconnect the website session in Edit account.',
      );
    }
    return response.data as String? ?? '';
  }

  /// §336 artists followed on Tailspace itself
  /// (`/user/<own>/liked/following.data`, HAR 2026-12-14).
  Future<List<TailspaceFollow>> tailspaceFollows() async {
    _requireTailspaceSession();
    final String own = identity.username ?? '';
    if (own.isEmpty) {
      throw const TailspaceException('Sign in to Tailspace first.');
    }
    final String payload = await _tailspaceData(
      '/user/${Uri.encodeComponent(own)}/liked/following.data',
    );
    return tailspaceFollowsFromData(payload, exclude: own);
  }

  void _requireBoothSession() {
    if (!hasPixivFamilySession(identity.headers, identity.host)) {
      throw const BoothException(
        'BOOTH Follow needs sign-in: connect the BOOTH '
        'website session (its own link in Edit account).',
      );
    }
  }

  /// §337 shops followed on BOOTH itself
  /// (`accounts.booth.pm/following`, HAR 2026-12-14).
  Future<List<BoothFollow>> boothFollows() async {
    _requireBoothSession();
    final String html = await boothHtmlGet(
      dio,
      'https://accounts.booth.pm/following',
    );
    return boothFollowsFromHtml(html);
  }

  /// §477 creators followed on itch.io, read from the
  /// signed-in personal feed (no API endpoint). The
  /// following-list route shape is unverified without a
  /// HAR, so an empty parse is an honest error, never a
  /// fake empty list. Follow/unfollow writing stays
  /// unmapped until a sanitized HAR verifies it.
  Future<List<String>> itchFollows() async {
    if (!hasItchSession(identity.headers)) {
      throw const ItchException(
        'itch.io follows need the website session: sign in '
        'on itch.io in Edit account.',
      );
    }
    final String html = await itchHtmlGet(dio, itchFeedUrl);
    final List<String> follows = itchFollowingFromHtml(
      html,
      self: identity.username,
    );
    if (follows.isEmpty) {
      throw const ItchException(
        'No followed creators could be read from your '
        'itch.io feed yet. If you follow creators there, '
        'this needs a sanitized HAR of itch.io/my-feed '
        'to map the following list.',
      );
    }
    return follows;
  }

  String _requireSoFurryWebsiteCookie() {
    final String? cookie = soFurryWebsiteCookie(identity.headers);
    if (cookie == null || cookie.isEmpty) {
      throw const SoFurryException(
        'SoFurry Follow needs the website session: sign in '
        'on SoFurry in Edit account (the PAT/OAuth token '
        'alone cannot follow).',
      );
    }
    return cookie;
  }

  /// §338 artists followed on SoFurry itself
  /// (`/api/followers?handle=<own>&mode=following&page=N`,
  /// 0-based, HAR 2026-12-14), paginated until hasNextPage
  /// ends or a page adds nobody new.
  Future<List<SoFurryFollow>> soFurryFollows() async {
    final String cookie = _requireSoFurryWebsiteCookie();
    final String own =
        identity.username ??
        soFurrySessionFromHeaders(identity.headers)?.username ??
        soFurryWebsiteUsername(identity.headers) ??
        '';
    if (own.isEmpty) {
      throw const SoFurryException('Sign in to SoFurry first.');
    }
    final List<SoFurryFollow> follows = [];
    final Set<String> seen = {};
    for (int page = 0; page < 50; page++) {
      final Object? payload = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/api/followers',
        queryParameters: {'handle': own, 'mode': 'following', 'page': page},
        websiteCookie: cookie,
        preferSession: true,
      );
      final ({List<SoFurryFollow> users, bool hasNextPage}) parsed =
          soFurryFollowsPage(payload);
      int added = 0;
      for (final SoFurryFollow follow in parsed.users) {
        if (follow.handle.toLowerCase() == own.toLowerCase()) continue;
        if (seen.add(follow.handle.toLowerCase())) {
          follows.add(follow);
          added++;
        }
      }
      if (!parsed.hasNextPage || added == 0) break;
    }
    return follows;
  }

  String _requireWildDreamCookie() {
    if (!hasWildDreamSession(identity.headers)) {
      throw const WildDreamException(
        'WildDream Follow needs the website session: sign '
        'in on WildDream in Edit account.',
      );
    }
    return wildDreamCookieHeader(identity.headers)!;
  }

  /// §339 artists watched on WildDream itself
  /// (`/art/userpage/watchlist?userpagename=<own>&page=N`,
  /// HAR 2026-12-14), paginated until no next page or a
  /// page adds nobody new.
  Future<List<WildDreamFollow>> wildDreamFollows() async {
    final String cookie = _requireWildDreamCookie();
    final String own = identity.username ?? '';
    if (own.isEmpty) {
      throw const WildDreamException('Sign in to WildDream first.');
    }
    final List<WildDreamFollow> follows = [];
    final Set<String> seen = {};
    for (int page = 1; page <= 50; page++) {
      final String html = await wildDreamHtmlGet(
        dio,
        '/art/userpage/watchlist',
        queryParameters: {'userpagename': own, 'page': page},
        cookie: cookie,
      );
      final ({List<WildDreamFollow> follows, bool hasNextPage}) parsed =
          wildDreamWatchlistPageFromHtml(html, page: page, exclude: own);
      int added = 0;
      for (final WildDreamFollow follow in parsed.follows) {
        if (seen.add(follow.username.toLowerCase())) {
          follows.add(follow);
          added++;
        }
      }
      if (!parsed.hasNextPage || added == 0) break;
    }
    return follows;
  }

  /// §329 one page of the signed-in user's FurAffinity watch
  /// list (`/controls/buddylist/`, then `/<page>/`; HAR
  /// 2026-12-14). Artists carry avatar + display name and the
  /// page's Remove nonce (memory only).
  Future<({List<FurAffinityWatch> watches, int totalPages})>
  furAffinityFollows({int page = 1}) async {
    _requireFurAffinitySession();
    final String path = page <= 1
        ? '/controls/buddylist/'
        : '/controls/buddylist/$page/';
    final String html = await _furAffinityHtml(path);
    final doc = furAffinityParseHtml(html);
    if (furAffinityLoggedInUser(doc) == null) {
      throw UnsupportedError(
        'FurAffinity session expired or missing: sign in again '
        'in Edit account.',
      );
    }
    return furAffinityWatchlistPage(doc, baseUrl: _furAffinityBase);
  }

  /// §332 FurAffinity watch/unwatch exactly as the site does
  /// it (HAR 2026-12-14): multipart POST to `/user/<name>`
  /// with `action=watch|unwatch`, the page-scraped nonce as
  /// `key`, and `format=json`; the JSON answer
  /// `{success, is_watched, new_nonce}` is the confirmation.
  /// The nonce never reaches logs, URLs or persistence.
  Future<void> _furAffinityWatchPost(
    String username, {
    required String key,
    required bool follow,
  }) async {
    final String profile = '$_furAffinityBase/user/$username/';
    final Response response = await dio.post(
      '$_furAffinityBase/user/$username',
      data: FormData.fromMap({
        'action': follow ? 'watch' : 'unwatch',
        'key': key,
        'format': 'json',
      }),
      options: Options(
        headers: {'Referer': profile, 'Origin': _furAffinityBase},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    final Object? data = response.data;
    final bool ok =
        (response.statusCode ?? 200) < 400 &&
        data is Map &&
        data['success'] == true &&
        data['is_watched'] == follow;
    if (!ok) {
      throw UnsupportedError(
        'FurAffinity did not confirm the watch change '
        '(HTTP ${response.statusCode}). Reconnect the '
        'FurAffinity session in Edit account and try again.',
      );
    }
  }

  /// §329/§332 Remove from the Follows list: unwatch POST
  /// with the nonce that page itself offered for this artist.
  Future<void> furAffinityUnwatch(FurAffinityWatch watch) async {
    _requireFurAffinitySession();
    final String? key = watch.unwatchKey;
    if (key == null || key.isEmpty) {
      throw UnsupportedError(
        'FurAffinity offered no Remove action for '
        '${watch.username}; reload Follows and try again.',
      );
    }
    await _furAffinityWatchPost(watch.username, key: key, follow: false);
  }

  /// §354 followed artists of a Dev Tools JSON source.
  Future<List<JsonGalleryArtist>> jsonGalleryFollows() async {
    final CustomHostSource? source = _customHostSource;
    if (source == null) return const [];
    return fetchJsonGalleryFollows(
      dio,
      source,
      username: identity.username ?? '',
      identityHeaders: identity.headers,
    );
  }

  Future<void> _jsonGallerySetFollow(
    JsonGallerySpec spec,
    User user, {
    required bool follow,
  }) async {
    final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, identity.headers);
    if (identity.username == null || !auth.signedIn) {
      throw UnsupportedError(
        'Follow on ${spec.name} needs your ${auth.missing}: '
        'open Edit account and connect it first.',
      );
    }
    final String template = follow
        ? spec.followUrlTemplate
        : (spec.unfollowUrlTemplate.isNotEmpty
              ? spec.unfollowUrlTemplate
              : spec.followUrlTemplate);
    final String url = auth.applyToUrl(
      template
          .replaceAll('{artist}', Uri.encodeComponent(user.name))
          .replaceAll('{id}', Uri.encodeComponent(user.name)),
    );
    final Map<String, String> headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      ...auth.headers,
    };
    if (spec.csrfUrl.isNotEmpty && spec.authWeb) {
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
        throw UnsupportedError(
          '${spec.name} did not give a CSRF token for Follow; '
          'reconnect the website session and retry.',
        );
      }
      headers['X-CSRF-Token'] = token;
    }
    final Options options = Options(
      responseType: ResponseType.plain,
      headers: headers,
      validateStatus: (s) => s != null && s < 500,
    );
    final Map<String, Object?> body = {
      'artist': user.name,
      'following': follow,
    };
    final Response response = follow || spec.unfollowUrlTemplate.isNotEmpty
        ? await dio.post(url, data: jsonEncode(body), options: options)
        : await dio.delete(url, data: jsonEncode(body), options: options);
    final int status = response.statusCode ?? 200;
    if (status >= 400) {
      throw UnsupportedError(
        '${spec.name} refused the Follow change (HTTP '
        '$status); reconnect your sign-in in Edit account '
        'and try again.',
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode('${response.data ?? ''}');
    } on Object {
      decoded = null;
    }
    if (decoded is Map &&
        decoded['following'] is bool &&
        decoded['following'] != follow) {
      throw UnsupportedError(
        '${spec.name} answered but did not confirm the '
        'Follow state; check it on the website.',
      );
    }
  }

  static final Logger _newgroundsFollowLogger = Logger('NewgroundsFollow');

  String _newgroundsUsername(String name) => name
      .trim()
      .replaceFirst('@', '')
      .replaceAll('.newgrounds.com', '')
      .toLowerCase();

  /// §1201: fetch the artist profile with the saved
  /// website session and discover the follow/fan form
  /// it serves; page-rotated cookies ride to the submit
  /// like the vote (§975), values never logged.
  Future<({String link, NewgroundsFollowForm? form, String? cookie})>
  _newgroundsFollowForm(String name) async {
    final String username = _newgroundsUsername(name);
    final String link = 'https://$username.newgrounds.com/';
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
        validateStatus: (status) => status != null && status < 500,
      ),
    );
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
      form: newgroundsFollowFormFromPageHtml(
        response.data.toString(),
        pageUrl: link,
      ),
      cookie: jar.isEmpty
          ? cookie
          : jar.entries.map((e) => '${e.key}=${e.value}').join('; '),
    );
  }

  /// Current real-follow state, or null when unknown (guest /
  /// session missing). Throws only on a real read failure.
  Future<bool?> artistFollowState(User user) async {
    if (_isPixiv) {
      if (!hasPixivSession(identity.headers)) return null;
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/user/${user.id}',
        queryParameters: {'lang': 'en'},
      );
      final Object? body = json['body'];
      return body is Map && body['isFollowed'] == true;
    }
    if (_isBluesky) {
      if (!blueskySession.hasSession) return null;
      final Map<String, dynamic> json = await _bluesky.get(
        'app.bsky.actor.getProfile',
        queryParameters: {'actor': user.name},
        authenticated: true,
      );
      final Object? viewer = json['viewer'];
      return viewer is Map &&
          (viewer['following']?.toString().isNotEmpty ?? false);
    }
    if (_isDeviantArt) {
      final DeviantArtApiClient api = DeviantArtApiClient(
        dio: dio,
        store: deviantArtSession,
      );
      if (!api.hasSession) return null;
      return api.isWatchingUser(user.name);
    }
    if (_isWeasyl) {
      if (!hasWeasylSession(identity.headers)) return null;
      final String html = await _weasylHtml(
        '/~${Uri.encodeComponent(user.name)}',
      );
      return weasylFollowForm(html)?.following;
    }
    if (_isItaku) {
      if (!hasItakuSession(identity.headers)) return null;
      final Object? data = await itakuApi(
        dio,
        '/api/user_profiles/${Uri.encodeComponent(user.name)}/',
      );
      return data is Map && data['you_follow'] == true;
    }
    if (_isInkbunny) {
      if (!hasInkbunnySession(identity.headers)) return null;
      final String html = await _inkbunnyHtml(
        '/${Uri.encodeComponent(user.name)}',
      );
      return inkbunnyWatchState(html)?.watching;
    }
    if (_isTailspace) {
      if (!hasCustomHostSession(identity.headers)) return null;
      final String payload = await _tailspaceData(
        '/artist/${Uri.encodeComponent(user.name)}.data',
      );
      return tailspaceArtistFollowInfo(payload, username: user.name).following;
    }
    if (_isBooth) {
      if (!hasPixivFamilySession(identity.headers, identity.host)) {
        return null;
      }
      final List<BoothFollow> follows = await boothFollows();
      return follows.any(
        (follow) => follow.shop.toLowerCase() == user.name.toLowerCase(),
      );
    }
    if (_isSoFurry) {
      final String? cookie = soFurryWebsiteCookie(identity.headers);
      if (cookie == null || cookie.isEmpty) return null;
      final Object? payload = await soFurryJsonGet(
        dio,
        '${soFurryUserUrl(user.name)}.data',
        websiteCookie: cookie,
        preferSession: true,
      );
      return soFurryProfileIsFollowing(payload, handle: user.name);
    }
    if (_isWildDream) {
      if (!hasWildDreamSession(identity.headers)) return null;
      // §339: no profile watch button was captured; the own
      // watchlist is the proven state source.
      final List<WildDreamFollow> follows = await wildDreamFollows();
      return follows.any(
        (follow) =>
            follow.username.toLowerCase() == user.name.toLowerCase() ||
            (user.id > 0 && follow.id == user.id),
      );
    }
    final JsonGallerySpec? jsonSpec = jsonGallerySpecForHost(identity.host);
    if (jsonSpec != null && jsonSpec.hasFollow) {
      if (!jsonGallerySignedIn(jsonSpec, identity.headers)) return null;
      if (!jsonSpec.hasFollows) return null;
      final List<JsonGalleryArtist> follows = await jsonGalleryFollows();
      return follows.any((f) => jsonGallerySameArtist(f.name, user.name));
    }
    if (_isFurAffinity) {
      if (!hasFurAffinitySession(identity.headers)) return null;
      final String html = await _furAffinityHtml('/user/${user.name}/');
      return furAffinityWatchAction(
        furAffinityParseHtml(html),
        username: user.name,
        baseUrl: _furAffinityBase,
      )?.watching;
    }
    if (_isNewgrounds) {
      if (!newgroundsHasSessionCookie(identity.headers)) return null;
      final found = await _newgroundsFollowForm(user.name);
      return found.form?.alreadyFollowing;
    }
    // §1204 Picarto: the HAR proves the write with the
    // desired state, no per-channel state read; unknown,
    // never faked (Pawchive §871 shape). The button
    // starts at Follow and the write lands the state.
    if (_isPicarto) return null;
    // §871 Pawchive: favourite state per creator is not
    // in the HARs (only the write); unknown, never faked.
    // The button starts at Follow and the write is the
    // site's own POST/DELETE.
    return null;
  }

  /// Follow/unfollow on the source itself (§321). The state
  /// only changes after the source answers; session errors
  /// say to sign in (Edit account) instead of faking success.
  /// [privateFollow] is SoFurry-only (§338: POST /api/follow
  /// with `private:true`); other sources ignore it.
  Future<void> setArtistFollow(
    User user, {
    required bool follow,
    bool privateFollow = false,
  }) async {
    final JsonGallerySpec? jsonSpec = jsonGallerySpecForHost(identity.host);
    if (jsonSpec != null && jsonSpec.hasFollow) {
      await _jsonGallerySetFollow(jsonSpec, user, follow: follow);
      return;
    }
    if (_isPicarto) {
      if (!hasPicartoSession(identity.headers)) {
        throw UnsupportedError(
          'Picarto Follow needs your signed-in web '
          'session (Edit account). Subscribe stays local.',
        );
      }
      final int? channelId = await picartoChannelIdForName(
        dio,
        user.name,
        headers: identity.headers,
      );
      if (channelId == null) {
        throw UnsupportedError(
          'Picarto did not name that channel. Reconnect '
          'the web session in Edit account, or follow '
          'on Picarto.',
        );
      }
      await picartoSetChannelFollow(
        dio,
        channelId: channelId,
        follow: follow,
        headers: identity.headers,
      );
      return;
    }
    if (_isNewgrounds) {
      if (!newgroundsHasSessionCookie(identity.headers)) {
        throw UnsupportedError(
          'Newgrounds Follow needs your signed-in web '
          'session (Edit account). Subscribe stays local.',
        );
      }
      var found = await _newgroundsFollowForm(user.name);
      if (found.form == null) {
        _newgroundsFollowLogger.info('NewgroundsFollow leg', {
          'leg': 'follow',
          'outcome': 'no-form',
          'follow': follow,
        });
        throw UnsupportedError(
          'Newgrounds did not serve a Follow button for '
          'this artist with your session (bot check or '
          'layout change). Reconnect the web session, or '
          'follow on Newgrounds; a sanitized HAR of '
          'following one artist is what unblocks this.',
        );
      }
      if (found.form!.alreadyFollowing == follow) {
        _newgroundsFollowLogger.info('NewgroundsFollow leg', {
          'leg': 'follow',
          'outcome': 'already',
          'follow': follow,
        });
        return;
      }
      late Response response;
      // §1234: a 404 on the HAR route retries once with
      // only the saved session cookies — the profile
      // subdomain GET can rotate a guest session cookie
      // over the saved signed-in one in the merged jar,
      // and the www write then lands guest. Values
      // never logged.
      bool useSavedCookie = false;
      bool retried404 = false;
      for (int attempt = 0; attempt < 3; attempt++) {
        final NewgroundsFollowForm form = found.form!;
        // §1201 HAR: follow is POST and unfollow DELETE
        // on /favorites/users/<id>/follow, no body; the
        // desired state picks the verb so a misread
        // initial state still lands correctly.
        final bool harRoute = form.action.contains('/favorites/users/');
        final String? submitCookie = useSavedCookie
            ? customHostCookieHeader(identity.headers)
            : found.cookie;
        final Options options = Options(
          responseType: ResponseType.plain,
          // §1234: HAR shape for the route write — JSON
          // Accept, www Origin, no form content-type on
          // an empty body. Generic form keeps its shape.
          contentType: harRoute ? null : Headers.formUrlEncodedContentType,
          headers: {
            'Accept': harRoute
                ? 'application/json, text/javascript, */*; q=0.01'
                : 'text/html,application/xhtml+xml,application/json',
            'Referer': found.link,
            'Origin': harRoute
                ? Uri.parse(form.action).origin
                : Uri.parse(found.link).origin,
            'X-Requested-With': 'XMLHttpRequest',
            if (form.csrfToken != null) 'X-CSRF-TOKEN': form.csrfToken,
            if (submitCookie != null) HttpHeaders.cookieHeader: submitCookie,
          },
          validateStatus: (status) => status != null && status < 500,
        );
        final String verb = harRoute
            ? (follow ? 'POST' : 'DELETE')
            : form.method;
        response = verb == 'GET'
            ? await dio.get(
                form.action,
                queryParameters: form.fields,
                options: options,
              )
            : verb == 'DELETE'
            ? await dio.delete(form.action, options: options)
            : await dio.post(
                form.action,
                data: harRoute ? null : form.fields,
                options: options,
              );
        if (response.statusCode == 404 &&
            harRoute &&
            !retried404 &&
            attempt < 2) {
          retried404 = true;
          useSavedCookie = true;
          _newgroundsFollowLogger.info('NewgroundsFollow leg', {
            'leg': 'follow',
            'outcome': 'http-404-retry-saved',
            'follow': follow,
            'csrf': form.csrfToken == null ? 'none' : 'present',
          });
          continue;
        }
        if (response.statusCode != 419 || attempt == 2) break;
        _newgroundsFollowLogger.info('NewgroundsFollow leg', {
          'leg': 'follow',
          'outcome': 'http-419-retry',
          'follow': follow,
        });
        found = await _newgroundsFollowForm(user.name);
        if (found.form == null || found.form!.alreadyFollowing == follow) {
          return;
        }
      }
      final int status = response.statusCode ?? 0;
      final String body = response.data.toString().toLowerCase();
      final bool challenged =
          body.contains('just a moment') ||
          body.contains('attention required') ||
          (body.contains('sign in') && body.contains('password'));
      _newgroundsFollowLogger.info('NewgroundsFollow leg', {
        'leg': 'follow',
        'outcome': status >= 400
            ? 'http-$status'
            : challenged
            ? 'challenge-page'
            : 'ok',
        'follow': follow,
        'status': status,
        'csrf': found.form?.csrfToken == null ? 'none' : 'present',
        'route': (found.form?.action.contains('/favorites/users/') ?? false)
            ? 'har'
            : 'generic',
      });
      if (status >= 400 || challenged) {
        throw UnsupportedError(
          'Newgrounds refused the Follow change '
          '(HTTP $status). Reconnect the web session '
          'and try again, or follow on Newgrounds.',
        );
      }
      // §1201 HAR: JSON {active, fave_type:"follow"}
      // confirms the landed state; a mismatch is an
      // honest failure, never a faked success.
      Object? decoded;
      try {
        decoded = jsonDecode(response.data.toString());
      } on Object {
        // Non-JSON success page from the generic form
        // shape; status already judged above.
        decoded = null;
      }
      if (decoded is Map &&
          decoded['fave_type'] == 'follow' &&
          decoded['active'] is bool &&
          decoded['active'] != follow) {
        throw UnsupportedError(
          'Newgrounds answered but did not confirm '
          'the Follow state; check it on the website.',
        );
      }
      return;
    }
    if (_isPixiv) {
      if (!hasPixivSession(identity.headers)) {
        throw const PixivException(
          'Pixiv Follow needs sign-in. $pixivSessionHelp',
        );
      }
      final Response page = await dio.get(
        '$pixivBaseUrl/',
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Referer': '$pixivBaseUrl/'},
          // §850: same signed-in CSRF page as bookmarks;
          // never a guest-fallback token.
          extra: const {'pixivNoGuestFallback': true},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final String? token = pixivCsrfToken(page.data as String? ?? '');
      if (token == null) {
        throw const PixivException(
          'Pixiv session expired or challenged. $pixivSessionHelp',
        );
      }
      // §331 HAR 2026-12-14: follow = bookmark_add.php
      // mode=add type=user; unfollow = rpc_group_setting.php
      // mode=del type=bookuser id=<user> (not bookmark del).
      final Response response = await dio.post(
        follow
            ? '$pixivBaseUrl/bookmark_add.php'
            : '$pixivBaseUrl/rpc_group_setting.php',
        data: follow
            ? {
                'mode': 'add',
                'type': 'user',
                'user_id': user.id.toString(),
                'tag': '',
                'restrict': '0',
                'format': 'json',
              }
            : {'mode': 'del', 'type': 'bookuser', 'id': user.id.toString()},
        options: Options(
          headers: {
            'Referer': '$pixivBaseUrl/',
            'Origin': pixivBaseUrl,
            'x-csrf-token': token,
          },
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final Object? data = response.data;
      if ((response.statusCode ?? 200) >= 400 ||
          (data is Map && data['error'] == true)) {
        throw PixivException(
          'Pixiv Follow failed (HTTP ${response.statusCode}). '
          'If it keeps failing, reconnect the Pixiv website '
          'session in Edit account.',
          statusCode: response.statusCode,
        );
      }
      return;
    }
    if (_isBluesky) {
      final BlueskySession? session = blueskySession.session;
      if (session == null) {
        throw const BlueskyException(
          'Sign in to Bluesky (Edit account) to follow artists.',
        );
      }
      final Map<String, dynamic> profile = await _bluesky.get(
        'app.bsky.actor.getProfile',
        queryParameters: {'actor': user.name},
        authenticated: true,
      );
      final String did = profile['did']?.toString() ?? '';
      if (did.isEmpty) {
        throw const BlueskyException(
          'Bluesky did not return the artist DID; cannot follow.',
        );
      }
      if (follow) {
        await _bluesky.post(
          'com.atproto.repo.createRecord',
          data: {
            'repo': session.did,
            'collection': 'app.bsky.graph.follow',
            'record': {
              r'$type': 'app.bsky.graph.follow',
              'subject': did,
              'createdAt': DateTime.now().toUtc().toIso8601String(),
            },
          },
        );
      } else {
        final Object? viewer = profile['viewer'];
        final String uri = viewer is Map
            ? viewer['following']?.toString() ?? ''
            : '';
        final List<String> parts = uri.split('/');
        if (parts.length < 2 || parts.last.isEmpty) return;
        await _bluesky.post(
          'com.atproto.repo.deleteRecord',
          data: {
            'repo': session.did,
            'collection': 'app.bsky.graph.follow',
            'rkey': parts.last,
          },
        );
      }
      return;
    }
    if (_isDeviantArt) {
      final DeviantArtApiClient api = DeviantArtApiClient(
        dio: dio,
        store: deviantArtSession,
      );
      if (!api.hasSession) {
        throw const DeviantArtSessionExpiredException();
      }
      await api.setWatchUser(user.name, watch: follow);
      return;
    }
    if (_isWeasyl) {
      _requireWeasylSession();
      Future<({int userId, bool following})?> form() async {
        final String html = await _weasylHtml(
          '/~${Uri.encodeComponent(user.name)}',
        );
        return weasylFollowForm(html);
      }

      final ({int userId, bool following})? current = await form();
      if (current == null) {
        throw const WeasylException(
          'Weasyl profile offered no Follow button; reconnect '
          'the website session in Edit account.',
        );
      }
      if (current.following == follow) return;
      final Response response = await dio.post(
        '$weasylBaseUrl/followuser',
        data: {
          'userid': current.userId.toString(),
          'action': follow ? 'follow' : 'unfollow',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Referer': '$weasylBaseUrl/~${Uri.encodeComponent(user.name)}',
          },
          validateStatus: (status) => status != null && status < 500,
          followRedirects: false,
        ),
      );
      final int status = response.statusCode ?? 0;
      if (status >= 400) {
        throw WeasylException(
          'Weasyl Follow failed (HTTP $status). Reconnect the '
          'website session in Edit account.',
        );
      }
      final ({int userId, bool following})? confirmed = await form();
      if (confirmed == null || confirmed.following != follow) {
        throw const WeasylException(
          'Weasyl did not confirm the follow change; check the '
          'artist profile on Weasyl.',
        );
      }
      return;
    }
    if (_isItaku) {
      _requireItakuSession();
      final bool? current = await artistFollowState(user);
      if (current == follow) return;
      // §333 HAR: GET toggles and answers {you_follow}.
      final Object? data = await itakuApi(
        dio,
        '/api/user_profiles/${Uri.encodeComponent(user.name)}/follow/',
      );
      if (data is! Map || data['you_follow'] != follow) {
        throw const ItakuException(
          'Itaku did not confirm the follow change; check '
          'the artist profile on Itaku.',
        );
      }
      return;
    }
    if (_isInkbunny) {
      _requireInkbunnySession();
      // §335 HAR: artist page watch widget gives user_id +
      // state, page token authorizes POST watchuser_process
      // mode=add|remove; {"success":"yes"} confirms.
      final String profile = '/${Uri.encodeComponent(user.name)}';
      final String html = await _inkbunnyHtml(profile);
      final ({int userId, bool watching})? current = inkbunnyWatchState(html);
      final String? token = inkbunnyPageToken(html);
      if (current == null || token == null) {
        throw const InkbunnyException(
          'Inkbunny profile offered no Watch button; '
          'reconnect the website session in Edit account.',
        );
      }
      if (current.watching == follow) return;
      final Response response = await dio.post(
        '$inkbunnyBaseUrl/watchuser_process.php',
        data: {
          'token': token,
          'mode': follow ? 'add' : 'remove',
          'user_id': '${current.userId}',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          headers: {'Referer': '$inkbunnyBaseUrl$profile'},
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if ((response.statusCode ?? 200) >= 400 ||
          !inkbunnyWriteConfirmed(response.data as String? ?? '')) {
        throw InkbunnyException(
          'Inkbunny did not confirm the watch change '
          '(HTTP ${response.statusCode}); reconnect in Edit '
          'account and try again.',
        );
      }
      return;
    }
    if (_isTailspace) {
      _requireTailspaceSession();
      // §336 HAR: POST /api/follow-artist.data with
      // creatorUserId + action=follow|unfollow (Tailspace-
      // only /api/ exception); success confirms.
      final String payload = await _tailspaceData(
        '/artist/${Uri.encodeComponent(user.name)}.data',
      );
      final ({int? userId, bool? following}) info = tailspaceArtistFollowInfo(
        payload,
        username: user.name,
      );
      final int? creatorId = info.userId ?? (user.id > 0 ? user.id : null);
      if (creatorId == null) {
        throw const TailspaceException(
          'Tailspace artist page offered no creator id; '
          'reconnect the website session in Edit account.',
        );
      }
      if (info.following == follow) return;
      final Response response = await dio.post(
        '$tailspaceBaseUrl/api/follow-artist.data',
        data: {
          'creatorUserId': '$creatorId',
          'action': follow ? 'follow' : 'unfollow',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          headers: {
            'Referer':
                '$tailspaceBaseUrl/artist/${Uri.encodeComponent(user.name)}',
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      if ((response.statusCode ?? 200) >= 400 ||
          tailspaceLikeResult('${response.data ?? ''}').success != true) {
        throw TailspaceException(
          'Tailspace did not confirm the follow change '
          '(HTTP ${response.statusCode}); reconnect in Edit '
          'account and try again.',
        );
      }
      return;
    }
    if (_isBooth) {
      _requireBoothSession();
      // §337 HAR: POST https://<shop>.booth.pm/follow/<shop>
      // (201) / DELETE same (204), x-csrf-token from a BOOTH
      // page meta. Shop name is the subdomain.
      final String shop = user.name.trim().toLowerCase();
      final bool? current = await artistFollowState(user);
      if (current == follow) return;
      final String page = await boothHtmlGet(dio, boothShopUrl(shop));
      final String? csrf = boothCsrfToken(page);
      if (csrf == null) {
        throw const BoothException(
          'BOOTH session expired; reconnect the BOOTH '
          'website session in Edit account.',
        );
      }
      final String url = 'https://$shop.booth.pm/follow/$shop';
      final Options options = Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'application/json',
          'X-CSRF-Token': csrf,
          'Referer': boothShopUrl(shop),
          'Origin': 'https://$shop.booth.pm',
        },
        validateStatus: (status) => status != null && status < 500,
      );
      final Response response = follow
          ? await dio.post(url, options: options)
          : await dio.delete(url, options: options);
      final int status = response.statusCode ?? 0;
      if (status >= 400) {
        throw BoothException(
          'BOOTH did not confirm the follow change '
          '(HTTP $status); reconnect in Edit account.',
        );
      }
      return;
    }
    if (_isSoFurry) {
      final String cookie = _requireSoFurryWebsiteCookie();
      // §338 HAR: POST /api/follow {handle, private} /
      // DELETE /api/follow {handle}, website cookie +
      // x-csrf-token from the profile page; the JSON
      // {success, isFollowing} confirms. Switching an
      // existing follow to private is unfollow + private
      // refollow, exactly as the site does it.
      final String profileUrl = soFurryUserUrl(user.name);
      final bool? current = await artistFollowState(user);
      if (current == follow && !(follow && privateFollow)) return;
      String? csrf;
      try {
        final Response page = await dio.get(
          profileUrl,
          options: Options(
            responseType: ResponseType.plain,
            headers: {'Cookie': cookie},
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        if (page.data is String) {
          csrf = soFurryCsrfToken(page.data as String);
        }
      } on Object {
        csrf = null;
      }
      if (csrf == null) {
        final Object? payload = await soFurryJsonGet(
          dio,
          '$profileUrl.data',
          websiteCookie: cookie,
          preferSession: true,
        );
        csrf = soFurryCsrfFromData(payload);
      }
      if (csrf == null) {
        throw const SoFurryException(
          'SoFurry session expired or unreadable; reconnect '
          'the website session in Edit account.',
        );
      }
      Future<void> write({required bool follow}) async {
        final Options options = Options(
          contentType: Headers.jsonContentType,
          headers: {
            'Accept': '*/*',
            'Origin': soFurryBaseUrl,
            'Referer': profileUrl,
            'x-csrf-token': csrf,
            'Cookie': cookie,
          },
          validateStatus: (status) => status != null && status < 500,
        );
        final Response response = follow
            ? await dio.post(
                '$soFurryBaseUrl/api/follow',
                data: {'handle': user.name, 'private': privateFollow},
                options: options,
              )
            : await dio.delete(
                '$soFurryBaseUrl/api/follow',
                data: {'handle': user.name},
                options: options,
              );
        if ((response.statusCode ?? 200) >= 400 ||
            soFurryFollowResult(response.data) != follow) {
          throw SoFurryException(
            'SoFurry did not confirm the follow change '
            '(HTTP ${response.statusCode}); reconnect the '
            'website session in Edit account and try again.',
          );
        }
      }

      if (follow && privateFollow && current == true) {
        await write(follow: false);
      }
      await write(follow: follow);
      return;
    }
    if (_isWildDream) {
      final String cookie = _requireWildDreamCookie();
      // §339 HAR: GET addwatch/deletewatch/userid/<id>
      // answering `1`. State/id from the own watchlist; an
      // unwatched artist's id comes from their gallery
      // artwork paths (the profile User id when present).
      final List<WildDreamFollow> follows = await wildDreamFollows();
      WildDreamFollow? matched;
      for (final WildDreamFollow follow in follows) {
        if (follow.username.toLowerCase() == user.name.toLowerCase() ||
            (user.id > 0 && follow.id == user.id)) {
          matched = follow;
          break;
        }
      }
      final bool current = matched != null;
      if (current == follow) return;
      int userId = matched?.id ?? (user.id > 0 ? user.id : 0);
      if (userId <= 0) {
        final String html = await wildDreamHtmlGet(
          dio,
          '/art/userpage/gallery',
          queryParameters: {'userpagename': user.name, 'page': 1},
          cookie: cookie,
        );
        final ({List<Post> posts, bool hasNextPage}) page =
            wildDreamListPageFromHtml(html);
        if (page.posts.isNotEmpty) userId = page.posts.first.uploaderId;
      }
      if (userId <= 0) {
        throw const WildDreamException(
          'WildDream artist id unknown; open the artist '
          'profile and try Follow again.',
        );
      }
      await wildDreamSetWatch(
        dio,
        userId: userId,
        watch: follow,
        cookie: cookie,
        username: user.name,
      );
      return;
    }
    if (_isFurAffinity) {
      _requireFurAffinitySession();
      Future<({bool watching, String key})?> action() async {
        final String html = await _furAffinityHtml('/user/${user.name}/');
        return furAffinityWatchAction(
          furAffinityParseHtml(html),
          username: user.name,
          baseUrl: _furAffinityBase,
        );
      }

      final ({bool watching, String key})? current = await action();
      if (current == null) {
        throw UnsupportedError(
          'FurAffinity profile offered no Watch button; '
          'reconnect the session in Edit account.',
        );
      }
      if (current.watching == follow) return;
      // §332: the POST's JSON is_watched is the confirmation.
      await _furAffinityWatchPost(user.name, key: current.key, follow: follow);
      return;
    }
    if (_isPawchive) {
      // §871 HAR favourite-creator: POST adds, DELETE
      // removes `/api/v1/favorites/creator/{service}/{id}`,
      // 204, website-session cookie only.
      if (!hasPawchiveSession(identity.headers)) {
        throw UnsupportedError(
          'Pawchive creator favourites need sign-in. '
          'Sign in on pawchive.pw inside the app (Edit '
          'account) and save the session with the '
          'checkmark.',
        );
      }
      final String? service = pawchiveCreatorServiceForId(user.id);
      if (service == null || user.id <= 0) {
        throw UnsupportedError(
          'Open this creator from Artists or a post '
          'first, so Pawchive knows its service, then '
          'favourite it.',
        );
      }
      final String? cookie =
          identity.headers?['cookie'] ?? identity.headers?['Cookie'];
      try {
        await dio.request(
          '$pawchiveBaseUrl'
          '${pawchiveFavoriteCreatorPath(service, '${user.id}')}',
          options: Options(
            method: follow ? 'POST' : 'DELETE',
            headers: {
              'User-Agent': pawchiveUserAgent,
              'Accept': '*/*',
              if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
            },
          ),
        );
      } on DioException catch (error) {
        throw UnsupportedError(
          pawchiveErrorMessage(error.response?.statusCode),
        );
      }
      // §888: same invalidation as post likes, so a
      // creator favourited from the detail (not only
      // Artists) appears in Follows on next open.
      pawchiveMarkFavoritesDirty();
      return;
    }
    throw UnsupportedError(
      'Real Follow is not verified for this source yet; '
      'Subscribe (local) still works. A sanitized HAR of '
      'follow/unfollow on the source would enable it.',
    );
  }

  // Technically missing users()
  Future<User> get({required int id, CancelToken? cancelToken}) async {
    if (_isFList) {
      throw UnsupportedError(
        'F-List users cannot be looked up by numeric id. '
        'Use the character name instead.',
      );
    }
    if (_isAnthroArt) {
      throw UnsupportedError(
        'anthro.art users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isNewgrounds) {
      throw UnsupportedError(
        'Newgrounds users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isInkbunny) {
      throw UnsupportedError(
        'Inkbunny users cannot be looked up by numeric id '
        'as guests. Use the username instead.',
      );
    }
    if (_isRule34) {
      throw UnsupportedError(
        'Rule34 users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isWeasyl) {
      throw UnsupportedError(
        'Weasyl users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isItaku) {
      throw UnsupportedError(
        'Itaku users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isMangaDex) {
      // §720: author profile by synthetic id; the ref
      // carries the author UUID (site ?author=<uuid>)
      // and name. Posts load via artist:<name>.
      final MangaDexRef? ref = mangaDexRefForId(id);
      if (ref == null || ref.kind != 'author') {
        throw UnsupportedError(
          'MangaDex authors cannot be looked up by numeric '
          'id. Use the author name instead.',
        );
      }
      return User(
        id: id,
        name: ref.name ?? ref.id,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isKomga) {
      final KomgaRef? ref = komgaRefForId(id);
      if (ref == null || ref.kind != 'author') {
        throw UnsupportedError(
          'Komga authors cannot be looked up by numeric id. '
          'Use the author name instead.',
        );
      }
      return User(
        id: id,
        name: ref.name ?? ref.id,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isFursuitDb) {
      throw UnsupportedError(
        'db.fursuit.me users cannot be looked up by numeric '
        'id. Use the owner nick instead.',
      );
    }
    if (_isTailspace) {
      throw UnsupportedError(
        'Tailspace artists cannot be looked up by numeric id. '
        'Use the artist name instead.',
      );
    }
    if (_isFurPic) {
      throw UnsupportedError(
        'FurPic artists cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isEhentai) {
      throw UnsupportedError(
        '${ehentaiDisplayName(identity.host)} uploaders cannot '
        'be looked up by numeric id. Use the username instead.',
      );
    }
    if (_customHostSource != null) {
      throw UnsupportedError(
        '${_customHostSource!.name} artists cannot be looked '
        'up by numeric id. Use the username instead.',
      );
    }
    if (_isWildDream) {
      throw UnsupportedError(
        'WildDream users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isBooth) {
      throw UnsupportedError(
        'BOOTH shops cannot be looked up by numeric id. '
        'Use the shop name instead.',
      );
    }
    if (_isItch) {
      throw UnsupportedError(
        'itch.io creators cannot be looked up by numeric '
        'id. Use the creator name instead.',
      );
    }
    if (_isSoFurry) {
      throw UnsupportedError(
        'SoFurry users cannot be looked up by numeric id. '
        'Use the handle instead.',
      );
    }
    if (_isReddit) {
      throw UnsupportedError(
        'Reddit users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isPixiv) {
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/user/$id',
        queryParameters: {'full': 1, 'lang': 'en'},
        cancelToken: cancelToken,
      );
      final User? user = pixivUserFromProfile(json);
      if (user == null) {
        throw UnsupportedError(
          'Could not load Pixiv user $id: the account does not '
          'exist.',
        );
      }
      return user;
    }
    if (_isBluesky) {
      throw UnsupportedError(
        'Bluesky users cannot be looked up by numeric id. '
        'Use the handle instead.',
      );
    }
    if (_isDeviantArt) {
      // DeviantArt user ids are not exposed by the RSS backend:
      // there is no integer id to look up. Use [getByName]
      // instead.
      throw UnsupportedError(
        'DeviantArt users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isYerf) {
      // Yerf has no user ids at all: artists are looked up by
      // slug. Use [getByName] instead.
      throw UnsupportedError(
        'Yerf artists cannot be looked up by numeric id. '
        'Use the artist name instead.',
      );
    }
    if (_isYerfVcl) {
      throw UnsupportedError(
        'Yerf VCL artists cannot be looked up by numeric '
        'id. Use the artist name instead.',
      );
    }
    if (_isPawchive) {
      throw UnsupportedError(
        'Pawchive creators cannot be looked up by numeric '
        'id alone. Use creator:<service>:<id> instead.',
      );
    }
    if (_isTwitter) {
      // FxTwitter has no user-by-id endpoint: there is no integer
      // id to look up. Use [getByName] instead.
      throw UnsupportedError(
        'Twitter users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isFurAffinity) {
      // FurAffinity user ids are UUIDs, not integers: there is no
      // integer id to look up. Use [getByName] instead.
      throw UnsupportedError(
        'FurAffinity users cannot be looked up by numeric id. '
        'Use the username instead.',
      );
    }
    if (_isMyGallery) {
      throw UnsupportedError(
        'MyGallery artists cannot be looked up by numeric '
        'id. Use the username instead.',
      );
    }
    if (_isVerGuest) {
      throw UnsupportedError(
        'VerComicsPorno/VerMangaPorno artists cannot be '
        'looked up by numeric id. Use the username instead.',
      );
    }
    if (_isPhilomena) {
      return dio
          .get(
            '/api/v1/json/profiles/$id',
            queryParameters: philomenaAuthQuery(identity.headers),
            cancelToken: cancelToken,
          )
          .then(
            (response) => PhilomenaUser.fromJson(
              (response.data as Map<String, dynamic>)['user'],
            ),
          );
    }
    return _get(id.toString(), cancelToken: cancelToken);
  }

  Future<User> getByName({
    required String name,
    CancelToken? cancelToken,
  }) async {
    if (_isNewgrounds) {
      // §816 (HAR newgrounds-my-profile): profile is
      // <user>.newgrounds.com/ with og:image avatar;
      // the generic /users.json route only failed
      // («Failed to load user», Okami 2026-12-20).
      // Posts load via artist:<name> afterwards.
      final String username = name
          .trim()
          .replaceFirst('@', '')
          .replaceAll('.newgrounds.com', '')
          .toLowerCase();
      if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(username)) {
        throw UnsupportedError(
          'Could not load user $name on Newgrounds: '
          'not a username.',
        );
      }
      try {
        final Response<dynamic> response = await dio.get<dynamic>(
          'https://$username.newgrounds.com/',
          options: Options(
            responseType: ResponseType.plain,
            headers: const {'Accept': 'text/html'},
          ),
          cancelToken: cancelToken,
        );
        final String html = '${response.data ?? ''}';
        final String? avatar = RegExp(
          r'property="og:image"[^>]*content="([^"]+)"',
        ).firstMatch(html)?.group(1);
        return User(
          id: 0,
          name: username,
          avatarId: null,
          avatarUrl: avatar != null && avatar.contains('uimg.ngfiles.com')
              ? avatar
              : null,
          about: null,
          stats: null,
        );
      } on DioException catch (e) {
        throw UnsupportedError(
          'Could not load user $username on Newgrounds'
          '${e.response?.statusCode == null ? '' : ' (HTTP ${e.response!.statusCode})'}'
          ': the account does not exist, or reconnect the '
          'website session in Edit account.',
        );
      }
    }
    if (_isMangaDex) {
      // §720: author by name/UUID; their manga load via
      // artist:<name> (authors[] + artists[] union).
      final String author = name.trim().replaceFirst('@', '');
      return User(
        id: mangaDexAuthorUserId(author),
        name: author,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isFList) {
      // F-List users are characters (/c/<name>); the account
      // username itself may not be a character, so the own
      // profile still loads from the saved identity/session
      // instead of 404ing on a Danbooru-style route.
      final String username = name.trim().replaceFirst('@', '');
      final String? own = identity.username?.trim().toLowerCase();
      final bool isOwn = own != null && username.toLowerCase() == own;
      User buildUser() => User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
        avatarUrl: fListAvatarUrl(username),
      );
      try {
        final String? cookie = customHostCookieHeader(identity.headers);
        final Response<dynamic> response = await dio.get<dynamic>(
          'https://www.f-list.net/c/${Uri.encodeComponent(username)}',
          options: Options(
            responseType: ResponseType.plain,
            headers: {
              'Cookie': cookie == null || cookie.isEmpty
                  ? 'warning=1'
                  : 'warning=1; $cookie',
            },
          ),
          cancelToken: cancelToken,
        );
        final profile = fListUserFromProfileHtml(
          '${response.data ?? ''}',
          name: username,
        );
        if (profile.exists || isOwn) return buildUser();
      } on DioException {
        if (isOwn) return buildUser();
      }
      throw UnsupportedError(
        'Could not load user $username on F-List: the '
        'character does not exist, or the saved website '
        'session was not accepted. Reconnect the F-List '
        'website session in Characters sources and try again.',
      );
    }
    if (_isBooth) {
      // The shop items page proves the shop and carries its
      // items; an unknown shop has neither name nor items.
      final String shop = name
          .trim()
          .replaceFirst('@', '')
          .replaceAll('.booth.pm', '')
          .toLowerCase();
      if (!isBoothShopName(shop)) {
        throw UnsupportedError(
          'Could not load shop $name on BOOTH: not a shop name.',
        );
      }
      final bool own =
          identity.username != null && identity.username!.toLowerCase() == shop;
      final User? user = await boothShopUser(
        dio,
        shop: shop,
        own: own,
        cancelToken: cancelToken,
        seedCookies: boothSeedCookies(identity.headers),
      );
      if (user == null) {
        throw UnsupportedError(
          'Could not load shop $name on BOOTH: the shop does '
          'not exist or has no items. If it is your account, '
          'reconnect the BOOTH website session (its own link '
          'in Edit account) and try again.',
        );
      }
      return user;
    }
    if (_isItch) {
      final String creator = name
          .trim()
          .replaceFirst('@', '')
          .replaceAll('.itch.io', '')
          .toLowerCase();
      final String html = await itchHtmlGet(
        dio,
        itchCreatorUrl(creator),
        cancelToken: cancelToken,
      );
      final User? user = itchUserFromCreatorHtml(html, creator: creator);
      if (user == null) {
        throw UnsupportedError(
          'Could not load creator $name on itch.io: the '
          'creator does not exist or has no projects.',
        );
      }
      return user;
    }
    if (_isYerfVcl) {
      // §678: the artist is an artist tag; one tag lookup
      // proves it and carries the post count. No avatar or
      // profile is invented.
      final String username = name.trim().replaceFirst('@', '');
      final Response response = await dio.get(
        'https://vcl.yerf.org/api/v1/tags',
        queryParameters: {'q': username, 'limit': 10},
        options: Options(
          headers: const {'User-Agent': 'FluffyHoofs/1.0 (by okamiarata)'},
        ),
        cancelToken: cancelToken,
      );
      final Object? items = response.data is Map
          ? (response.data as Map)['items']
          : null;
      final bool exists =
          items is List &&
          items.any(
            (row) =>
                row is Map &&
                '${row['name']}'.toLowerCase() == username.toLowerCase(),
          );
      if (!exists) {
        throw UnsupportedError(
          'Could not load artist $name on Yerf VCL: no '
          'such artist tag.',
        );
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isPawchive) {
      // §689: the creator is a service/id pair
      // (`patreon:71057711`); the profile endpoint
      // carries the real name, nothing is invented.
      final RegExpMatch? match = RegExp(
        r'^(?:creator:|artist:|user:)?([a-z]+):(.+)$',
      ).firstMatch(name.trim().toLowerCase());
      if (match == null) {
        throw UnsupportedError(
          'Could not load creator $name on Pawchive: use '
          'creator:<service>:<id> (for example '
          'creator:patreon:71057711).',
        );
      }
      final String service = match.group(1)!;
      final String creatorId = name.trim().substring(
        name.trim().lastIndexOf(':') + 1,
      );
      final Response response = await dio.get(
        '$pawchiveBaseUrl/api/v1/$service/user/$creatorId/profile',
        options: Options(headers: const {'User-Agent': pawchiveUserAgent}),
        cancelToken: cancelToken,
      );
      final String? creatorName = pawchiveCreatorName(response.data);
      if (creatorName == null) {
        throw UnsupportedError(
          'Could not load creator $name on Pawchive: no '
          'such creator in the archive.',
        );
      }
      pawchiveRegisterCreator(service, creatorId);
      return User(
        id: int.tryParse(creatorId) ?? 0,
        name: creatorName,
        avatarId: null,
        // §871 creator icon (HAR open-creator).
        avatarUrl: pawchiveCreatorIconUrl(service, creatorId),
        about: null,
        stats: null,
      );
    }
    if (_isRule34) {
      final String username = name.trim().replaceFirst('@', '');
      final List<Post> posts;
      try {
        posts = await rule34Search(
          dio: dio,
          userId: identity.username,
          apiKey: identity.headers?[rule34ApiKeyHeader],
          tags: 'user:$username',
          page: 1,
          limit: 1,
          cancelToken: cancelToken,
        );
      } on Rule34Exception catch (e) {
        throw UnsupportedError(e.message);
      }
      if (posts.isEmpty) {
        throw UnsupportedError(
          'Could not load user $name on Rule34: no posts '
          'found for that uploader.',
        );
      }
      final Post post = posts.first;
      return User(
        id: post.uploaderId,
        name: post.uploaderName ?? username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isInkbunny) {
      // No guest profile endpoint: one submission by this
      // username proves the artist and carries id/name.
      final String username = name.trim().replaceFirst('@', '');
      final InkbunnySearchPage result;
      try {
        result = await inkbunnySearchPage(
          InkbunnySession(
            dio,
            username: identity.username,
            sid: inkbunnySidFromHeaders(identity.headers),
            userId: inkbunnyUserIdFromHeaders(identity.headers),
          ),
          inkbunnySearchQuery('user:$username'),
          page: 1,
          limit: 1,
          cancelToken: cancelToken,
        );
      } on InkbunnyException catch (e) {
        throw UnsupportedError(e.message);
      }
      if (result.posts.isEmpty) {
        throw UnsupportedError(
          'Could not load user $name on Inkbunny: no public '
          'submissions are visible to guests.',
        );
      }
      final Post post = result.posts.first;
      String? avatar;
      try {
        final String html = await _inkbunnyHtml(
          '/${Uri.encodeComponent(username)}',
        );
        for (final InkbunnyFollow member in inkbunnyMembersHtml(html)) {
          if (member.username.toLowerCase() == username.toLowerCase()) {
            avatar = member.avatarUrl;
            break;
          }
        }
      } on Object {
        // Avatar is best-effort; the profile still loads.
      }
      return User(
        id: post.uploaderId,
        name: post.uploaderName ?? username,
        avatarId: null,
        avatarUrl: avatar,
        about: null,
        stats: null,
      );
    }
    if (_isWeasyl) {
      final String username = name.trim().replaceFirst('@', '');
      try {
        final Object? data = await weasylApi(
          dio,
          '/api/users/${Uri.encodeComponent(username)}/view',
          apiKey: identity.headers?[weasylApiKeyHeader],
          cancelToken: cancelToken,
        );
        final Map<String, dynamic> json = data is Map
            ? data.cast<String, dynamic>()
            : const {};
        final Object? profile = json['profile'] ?? json['user'] ?? json;
        if (profile is Map) {
          final Map<String, dynamic> map = profile.cast<String, dynamic>();
          final String login =
              (map['login_name'] ?? map['username'] ?? username).toString();
          final Object? userid = map['userid'] ?? map['user_id'];
          String? avatar;
          for (final String key in const [
            'avatar',
            'avatar_url',
            'user_avatar',
            'icon',
            'icon_url',
            'profile_image',
          ]) {
            final String? value = map[key]?.toString().trim();
            if (value != null && value.isNotEmpty) {
              avatar = value.startsWith('http')
                  ? value
                  : '$weasylBaseUrl$value';
              break;
            }
          }
          if (avatar == null) {
            try {
              final String html = await _weasylHtml(
                '/~${Uri.encodeComponent(login)}',
              );
              for (final WeasylFollow row in weasylFollowingHtml(html)) {
                if (row.username.toLowerCase() == login.toLowerCase()) {
                  avatar = row.avatarUrl;
                  break;
                }
              }
            } on Object {
              // Avatar is best-effort; the profile still loads.
            }
          }
          return User(
            id: userid is int ? userid : int.tryParse('$userid') ?? 0,
            name: login,
            avatarId: null,
            avatarUrl: avatar,
            about: UserAbout(
              bio: map['profile_text']?.toString(),
              comission: null,
            ),
            stats: null,
          );
        }
      } on WeasylException catch (e) {
        throw UnsupportedError(e.message);
      }
      throw UnsupportedError(
        'Could not load user $name on Weasyl: the account '
        'does not exist.',
      );
    }
    if (_isKomga) {
      // Author profile: one book by this author proves the
      // name and carries the selectable artist identity.
      final String username = name.trim().replaceFirst('@', '');
      final KomgaPage result;
      try {
        result = await komgaSearchPage(
          dio,
          base: _komgaBase,
          apiKey: komgaApiKey(identity.headers),
          query: komgaSearchQuery('artist:${username.replaceAll(' ', '_')}'),
          limit: 1,
          cancelToken: cancelToken,
        );
      } on KomgaException catch (e) {
        throw UnsupportedError(e.message);
      }
      if (result.posts.isEmpty) {
        throw UnsupportedError(
          'Could not load author $name on Komga: no books '
          'by that author are shared with your user.',
        );
      }
      final Post post = result.posts.first;
      return User(
        id: post.uploaderId,
        name: post.uploaderName ?? username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isItaku) {
      final String username = name.trim().replaceFirst('@', '');
      final profile = await itakuUserProfile(
        dio,
        username,
        cancelToken: cancelToken,
      );
      if (profile == null) {
        throw UnsupportedError(
          'Could not load user $name on Itaku: no public '
          'profile with that name.',
        );
      }
      return User(
        id: profile.id,
        name: username,
        avatarId: null,
        avatarUrl: profile.avatarUrl,
        about: null,
        stats: null,
      );
    }
    if (_isAnthroArt) {
      // The gallery page carries the user's postsData blob; an
      // unknown user has no usable blob (or 404s), so the user
      // cannot be confirmed.
      final String username = name.trim().replaceFirst('@', '');
      final String html = await anthroArtHtmlGet(
        dio,
        anthroArtGalleryUrl(username),
        cancelToken: cancelToken,
      );
      final User? user = anthroArtUserFromGalleryHtml(html, username: username);
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on anthro.art: the account '
          'does not exist.',
        );
      }
      return user;
    }
    if (_isFursuitDb) {
      // The user page confirms the nick; its personal fields
      // (birthdate, country/city, last login, gender) are
      // never read.
      final String username = name.trim().replaceFirst('@', '');
      final String html = await fursuitDbHtmlGet(
        dio,
        fursuitDbUserUrl(username),
        cancelToken: cancelToken,
      );
      final User? user = fursuitDbUserFromHtml(html, username: username);
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on db.fursuit.me: the '
          'account does not exist.',
        );
      }
      return user;
    }
    if (_isWildDream) {
      // The gallery page proves the user and carries their
      // works; an unknown (or workless) user has no usable
      // gallery, so the user cannot be confirmed.
      final String username = name.trim().replaceFirst('@', '');
      final String html = await wildDreamHtmlGet(
        dio,
        wildDreamGalleryPath(username),
        cancelToken: cancelToken,
        preferredHost: isWildDreamMirrorHost(identity.host)
            ? wildDreamMirrorBaseUrl
            : null,
      );
      final User? user = wildDreamUserFromGalleryHtml(html, username: username);
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on WildDream: the account '
          'does not exist or has no works.',
        );
      }
      return user;
    }
    if (_isSoFurry) {
      final String handle = name.trim().replaceFirst('@', '');
      if (handle.isEmpty) {
        throw UnsupportedError(
          'That SoFurry author has no handle to load. Open the '
          'author from a submission or search user:<handle>.',
        );
      }
      final Object? payload = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/u/$handle/gallery.data',
        queryParameters: {'_routes': 'profile'},
        session: soFurrySessionFromHeaders(identity.headers),
        websiteCookie: soFurryWebsiteCookie(identity.headers),
        cancelToken: cancelToken,
      );
      final User? user = soFurryUserFromPayload(payload, handle: handle);
      if (user != null) return user;
      // The profile payload shape is defensive: a gallery read
      // still proves the handle exists.
      final Object? gallery = await soFurryJsonGet(
        dio,
        '$soFurryBaseUrl/api/profile',
        queryParameters: {
          'handle': handle,
          'tab': 'gallery',
          'page': 0,
          'per_page': 1,
        },
        session: soFurrySessionFromHeaders(identity.headers),
        websiteCookie: soFurryWebsiteCookie(identity.headers),
        cancelToken: cancelToken,
      );
      final User? fromGallery = soFurryUserFromPayload(gallery, handle: handle);
      if (fromGallery != null) return fromGallery;
      throw UnsupportedError(
        'Could not load user $name on SoFurry: the account '
        'does not exist or has no public works.',
      );
    }
    if (_isEhentai) {
      final String username = name.trim().replaceFirst('@', '');
      final result =
          await ehentaiListingPage(
            dio,
            identity.host,
            ehentaiSearchQuery('uploader:$username'),
            page: 1,
            cancelToken: cancelToken,
            signedIn: hasCustomHostSession(identity.headers),
            seedCookies: hiddenSeedCookies(identity.headers),
          ).catchError((Object e) {
            throw UnsupportedError(e is EhentaiException ? e.message : '$e');
          });
      if (result.galleries.isEmpty) {
        throw UnsupportedError(
          'Could not load uploader $name on '
          '${ehentaiDisplayName(identity.host)}: no galleries '
          'found for that uploader.',
        );
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_customHostSource?.id == CustomHostSourceId.userJson) {
      // §270: a JSON gallery profile is read from the JSON
      // itself, never the homepage: the declared owner line
      // (which artist in a multi-artist JSON is "you") is
      // who Profile belongs to, and only that artist's
      // content counts. Any other artist profile likewise
      // counts only their own items, with their declared
      // profile image when the JSON/spec carries one.
      final CustomHostSource source = _customHostSource!;
      await JsonGallerySpecs.instance.load();
      final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(
        source.host,
      );
      String username = name.trim().replaceFirst('@', '');
      final String owner = spec?.profileArtist ?? '';
      final bool ownRequest =
          identity.username != null &&
          jsonGallerySameArtist(identity.username!, username);
      if (owner.isNotEmpty &&
          (ownRequest || jsonGallerySameArtist(owner, username))) {
        username = owner;
      } else if (spec != null && jsonGallerySameArtist(spec.artist, username)) {
        username = spec.artist;
      }
      final List<Post> all = await fetchJsonGalleryPosts(
        dio,
        source,
        identityHeaders: identity.headers,
        cancelToken: cancelToken,
      );
      final String want = customHostNormalizeTag(username);
      final List<Post> mine = [
        for (final Post post in all)
          if (customHostNormalizeTag(post.uploaderName ?? '') == want ||
              (post.tags['artist'] ?? const <String>[]).any(
                (tag) => customHostNormalizeTag(tag) == want,
              ))
            post,
      ];
      final bool declaredOwner =
          owner.isNotEmpty && jsonGallerySameArtist(owner, username);
      if (mine.isEmpty && !declaredOwner) {
        throw UnsupportedError(
          'Could not load artist $name on ${source.name}: '
          'no items in its JSON carry that artist.',
        );
      }
      return User(
        id: customHostPostId(source, 'user:$username'),
        name: username,
        avatarId: null,
        about: UserAbout(bio: source.name, comission: null),
        stats: UserStats(
          createdAt: null,
          levelString: source.name,
          favoriteCount: null,
          postUpdateCount: null,
          postUploadCount: mine.length,
          forumPostCount: null,
          commentCount: null,
          poolUpdateCount: null,
          artistUpdateCount: null,
          wikiUpdateCount: null,
          noteUpdateCount: null,
          uploadKarma: null,
          uploadSlots: null,
          positiveFeedbackCount: null,
          neutralFeedbackCount: null,
          negativeFeedbackCount: null,
        ),
        // §353: same URL the detail row showed — registry
        // first, then the spec image (resolved against the
        // section JSON when relative) for the declared
        // artist, not only the declared owner.
        avatarUrl:
            authorAvatarFor(host: source.host, username: username) ??
            ((spec != null &&
                    spec.artistAvatar.isNotEmpty &&
                    // §501: the spec image belongs to its
                    // declared artist only; giving it to a
                    // different profile owner painted the
                    // same avatar on both.
                    jsonGallerySameArtist(spec.artist, username))
                ? Uri.parse(
                    spec.sections.first.jsonUrl,
                  ).resolve(spec.artistAvatar).toString()
                : null),
      );
    }
    if (_customHostSource != null) {
      final CustomHostSource source = _customHostSource!;
      final String username = name.trim().replaceFirst('@', '');
      final String url = customHostProfileUrl(source, username);
      final String html = await customHostHtmlGet(
        dio,
        source,
        url,
        identityHeaders: identity.headers,
        cancelToken: cancelToken,
      );
      final int postCount = customHostListPageFromHtml(
        source,
        html,
        pageUrl: url,
        artistHint: username,
      ).length;
      final User? user = customHostUserFromProfileHtml(
        source,
        html,
        username: username,
        url: url,
        postCount: postCount,
      );
      if (user == null) {
        throw UnsupportedError(
          'Could not load artist $name on ${source.name}: the '
          'account does not exist.',
        );
      }
      // §353: profile HTML without an avatar still reuses
      // the detail row's registered image.
      return user.copyWith(
        avatarUrl: resolvedAuthorAvatar(
          host: source.host,
          username: username,
          avatarUrl: user.avatarUrl,
        ),
      );
    }
    if (_isFurPic) {
      final String username = name.trim().replaceFirst('@', '');
      final User? user = await furPicUserByName(
        dio,
        username,
        cancelToken: cancelToken,
      );
      if (user == null) {
        throw UnsupportedError(
          'Could not load artist $name on FurPic: the '
          'account does not exist.',
        );
      }
      return user;
    }
    if (_isTailspace) {
      final String username = name.trim().replaceFirst('@', '');
      // Artists live at /artist/<name>; a signed-in
      // non-artist account only has /user/<name> (HAR
      // tailspace-my-profile 2026-12-10, phone 404 for the
      // own user). Own identity reads the user profile
      // first; anyone else tries artist, then user.
      Future<User?> userProfile() async {
        try {
          final String data = await tailspaceHtmlGet(
            dio,
            '${tailspaceUserUrl(username)}.data',
            cancelToken: cancelToken,
          );
          final User? user = tailspaceUserFromProfileData(
            data,
            username: username,
          );
          if (user != null) return user;
        } on TailspaceException {
          // Fall through to the HTML profile below.
        }
        try {
          final String html = await tailspaceHtmlGet(
            dio,
            tailspaceUserUrl(username),
            cancelToken: cancelToken,
          );
          return tailspaceUserFromArtistHtml(html, username: username);
        } on TailspaceException {
          return null;
        }
      }

      Future<User?> artistProfile() async {
        try {
          final String html = await tailspaceHtmlGet(
            dio,
            tailspaceArtistUrl(username),
            cancelToken: cancelToken,
          );
          return tailspaceUserFromArtistHtml(html, username: username);
        } on TailspaceException {
          return null;
        }
      }

      final bool own =
          identity.username?.toLowerCase() == username.toLowerCase();
      final User? user = own
          ? await userProfile() ?? await artistProfile()
          : await artistProfile() ?? await userProfile();
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on Tailspace: the '
          'account does not exist.',
        );
      }
      return user;
    }
    if (_isReddit) {
      final String username = name.trim().replaceFirst('@', '');
      final Object? json = await redditJsonGet(
        dio,
        '/user/$username/about.json',
        cancelToken: cancelToken,
      );
      final User? user = redditUserFromProfile(json);
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on Reddit: the account '
          'does not exist.',
        );
      }
      return user;
    }
    if (_isPixiv) {
      final String trimmed = name.trim();
      final int? id = int.tryParse(trimmed);
      if (id != null) {
        return get(id: id, cancelToken: cancelToken);
      }
      // Own profile (Okami 2026-12-11): the identity username
      // is a display name, not an id — resolve the numeric id
      // from the saved session (`PHPSESSID` carries
      // `<userId>_<token>`), never hardcoded.
      final String? ownName = identity.username?.trim();
      if (ownName != null &&
          ownName.isNotEmpty &&
          ownName.toLowerCase() == trimmed.toLowerCase()) {
        final int? selfId =
            pixivUserIdFromSession(identity.headers) ?? int.tryParse(ownName);
        if (selfId == null) {
          throw UnsupportedError(
            'Could not open your Pixiv profile: the app cannot '
            'find your numeric user id without a sign-in. Sign '
            'in to Pixiv (Edit account → Website session), or '
            'open your profile by its link '
            '(pixiv.net/users/<id>).',
          );
        }
        return get(id: selfId, cancelToken: cancelToken);
      }
      // Any other display name: resolve it through Pixiv user
      // search first, then open the numeric id it returns.
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/search/users/${Uri.encodeComponent(trimmed)}',
        queryParameters: {
          'word': trimmed,
          'p': 1,
          's_mode': 's_usr',
          'lang': 'en',
        },
        cancelToken: cancelToken,
      );
      final int? foundId = pixivUserIdFromSearchResults(json, trimmed);
      if (foundId == null) {
        throw UnsupportedError(
          'Could not find a Pixiv user named $trimmed. Open the '
          'profile by its numeric id (pixiv.net/users/<id>) or '
          'paste its profile link instead.',
        );
      }
      return get(id: foundId, cancelToken: cancelToken);
    }
    if (_isBluesky) {
      final String actor = normalizeBlueskyIdentifier(name);
      final Map<String, dynamic> json = await _bluesky.get(
        'app.bsky.actor.getProfile',
        queryParameters: {'actor': actor},
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final User? user = blueskyUserFromProfile(json);
      if (user == null) {
        throw UnsupportedError(
          'Could not load user $name on Bluesky: the account '
          'does not exist.',
        );
      }
      return user;
    }
    if (_isDeviantArt) {
      // The RSS gallery's first item carries the author name and
      // avatar; the gallery is empty (or the backend is down) when
      // there is no first item, so the user cannot be confirmed.
      try {
        final Response response = await dio.get(
          '$deviantArtRssBase/rss.xml',
          queryParameters: {
            'q': 'gallery:$name',
            'type': 'deviation',
            'offset': 0,
          },
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        final String xml = response.data as String? ?? '';
        final XmlElement? first = deviantArtFirstRssItem(xml);
        if (first == null) {
          throw UnsupportedError(
            'Could not load user $name on DeviantArt: the gallery '
            'is empty or the user does not exist.',
          );
        }
        final Post? post = deviantArtPostFromRssItem(first);
        return User(
          id: 0,
          name: post?.uploaderName ?? name,
          avatarId: null,
          avatarUrl: deviantArtAvatarFromRssItem(first),
          about: const UserAbout(bio: null, comission: null),
          stats: const UserStats(
            createdAt: null,
            levelString: null,
            favoriteCount: null,
            postUpdateCount: null,
            postUploadCount: null,
            forumPostCount: null,
            commentCount: null,
            poolUpdateCount: null,
            artistUpdateCount: null,
            wikiUpdateCount: null,
            noteUpdateCount: null,
            uploadKarma: null,
            uploadSlots: null,
            positiveFeedbackCount: null,
            neutralFeedbackCount: null,
            negativeFeedbackCount: null,
          ),
        );
      } on DioException catch (e) {
        throw UnsupportedError(
          'Could not load user $name on DeviantArt: '
          '${e.message ?? e.type.name}. $deviantArtRssHelp',
        );
      }
    }
    if (_isYerf) {
      // The artist's gallery page names the artist in its
      // `<title>`; an unknown slug is a 404 (or an empty page),
      // so the artist cannot be confirmed.
      try {
        final Response response = await dio.get(
          '/$name',
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        final String html = response.data as String? ?? '';
        final String? artistName = yerfArtistNameFromHtml(html);
        if (artistName == null) {
          throw UnsupportedError(
            'Could not load artist $name on Yerf: the artist does '
            'not exist.',
          );
        }
        return User(
          id: 0,
          name: artistName,
          avatarId: null,
          about: const UserAbout(bio: null, comission: null),
          stats: const UserStats(
            createdAt: null,
            levelString: null,
            favoriteCount: null,
            postUpdateCount: null,
            postUploadCount: null,
            forumPostCount: null,
            commentCount: null,
            poolUpdateCount: null,
            artistUpdateCount: null,
            wikiUpdateCount: null,
            noteUpdateCount: null,
            uploadKarma: null,
            uploadSlots: null,
            positiveFeedbackCount: null,
            neutralFeedbackCount: null,
            negativeFeedbackCount: null,
          ),
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 404) {
          throw UnsupportedError(
            'Could not load artist $name on Yerf: the artist does '
            'not exist.',
          );
        }
        throw UnsupportedError(
          'Could not load artist $name on Yerf: '
          '${e.message ?? e.type.name}. $yerfUnavailableHelp',
        );
      }
    }
    if (_isTwitter) {
      // The profile endpoint carries the avatar, bio, follower
      // count and join date. It is flaky (verified live: the same
      // request 404s, then 200s), so a 404 — or a response without
      // a user — falls back to the timeline endpoint: every status
      // carries the author's full profile, so the newest status is
      // the profile.
      try {
        final Response response = await fxTwitterGet(
          dio,
          '$fxTwitterApiBase/2/profile/$name',
          cancelToken: cancelToken,
          delay: twitterRetryDelay ?? Future.delayed,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final Map<String, dynamic>? user =
            data['user'] as Map<String, dynamic>?;
        if (user != null) return twitterUserFromProfile(data);
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
      }
      try {
        final Response response = await fxTwitterGet(
          dio,
          '$fxTwitterApiBase/2/profile/$name/statuses',
          queryParameters: {'count': 1},
          cancelToken: cancelToken,
          delay: twitterRetryDelay ?? Future.delayed,
        );
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        final List<dynamic> results = data['results'] as List? ?? [];
        final Object? first = results.isNotEmpty ? results.first : null;
        final Map<String, dynamic>? author = first is Map<String, dynamic>
            ? first['author'] as Map<String, dynamic>?
            : null;
        if (author != null) return twitterUserFromProfile(author);
      } on DioException catch (_) {
        // The fallback failed too: the account really does not
        // exist, or the proxy is down — report the profile error.
      }
      throw UnsupportedError(
        'Could not load user $name on Twitter: the account does '
        'not exist or is protected.',
      );
    }
    if (_isFurAffinity) {
      // The user's own page carries the avatar, description, stats
      // and watch state. The page is the login form without a
      // session, so a missing username header means "not signed in".
      //
      // Dio throws on a 403 instead of returning the response, so
      // a challenge has to be converted from the thrown error too.
      // Same clearance bridge as post reads: when Dio is
      // challenged (stale cf_clearance), retry once inside the
      // hidden WebView, whose session/clearance are live.
      // Profile reads used raw Dio only, so profiles failed
      // with a browser check while Gallery worked (phone
      // evidence 2026-12-08, user tokkot).
      Future<String> viaDio() async {
        try {
          final Response response = await dio.get(
            '/user/$name/',
            options: Options(responseType: ResponseType.plain),
            cancelToken: cancelToken,
          );
          final String html = response.data as String? ?? '';
          if (isCloudflareChallenge(response) ||
              isFurAffinityChallengeHtml(html)) {
            throw FurAffinityChallengeException(
              requestOptions: response.requestOptions,
              response: response,
            );
          }
          return html;
        } on DioException catch (e) {
          if (e is FurAffinityChallengeException) rethrow;
          if (isCloudflareChallenge(e.response) ||
              e.response?.statusCode == 403 ||
              e.response?.statusCode == 400 ||
              e.response?.statusCode == 503) {
            throw FurAffinityChallengeException(
              requestOptions: e.requestOptions,
              response: e.response,
            );
          }
          rethrow;
        }
      }

      String html;
      try {
        html = await viaDio();
      } on FurAffinityChallengeException catch (failure) {
        try {
          html = await FurAffinityWebExecutor.readDocument(
            host: identity.host,
            // §1253: canonical www seed/read, never apex.
            url: '$_furAffinityBase/user/$name/',
            // §1190: seeded like every other hidden leg.
            seedCookies: hiddenSeedCookies(identity.headers),
          );
        } on Object {
          throw failure;
        }
        if (isFurAffinityChallengeHtml(html)) throw failure;
      }
      // A disabled, deleted or pending-deletion user answers with
      // a System Error/Message page, not a user page (Ceylo checks
      // these on every parse — see [furAffinitySystemMessage]):
      // parsing it as a user would return an empty user instead of
      // the site's message.
      final doc = furAffinityParseHtml(html);
      if (doc.querySelector('userpage-nav-header') == null &&
          !html.contains('userpage')) {
        // Without a session /user/<name>/ is the login form:
        // parsing it would yield an empty user. Say so exactly.
        throw UnsupportedError(
          'FurAffinity session expired or missing: sign in again '
          'to load profiles.',
        );
      }
      final String? systemMessage = furAffinitySystemMessage(doc);
      if (systemMessage != null) {
        throw UnsupportedError('FurAffinity: $systemMessage');
      }
      return furAffinityUserPage(doc, name: name);
    }
    if (_isPhilomena) {
      // Philomena profiles are looked up by numeric id, and the JSON
      // API has no user search, so the name is resolved through the
      // image search (first upload by that user carries its id).
      int? id = await philomenaUserIdByName(dio, identity.headers, name);
      if (id == null) {
        // A user with no uploads (Okami on Tantabus) is invisible
        // to the image search, but the website profile page links
        // carry the numeric id (comments?cq=user_id%3A7590).
        try {
          final Response page = await dio.get(
            '/profiles/${Uri.encodeComponent(name)}',
            options: Options(responseType: ResponseType.plain),
            cancelToken: cancelToken,
          );
          final String html = page.data as String? ?? '';
          final RegExpMatch? match = RegExp(
            r'user_id(?:%3A|:)(\d+)',
          ).firstMatch(html);
          id = int.tryParse(match?.group(1) ?? '');
        } on DioException {
          // Fall through to the exact error below.
        }
      }
      if (id == null) {
        throw UnsupportedError(
          'Could not load user $name on this host: no upload and '
          'no profile page carries their id.',
        );
      }
      return get(id: id, cancelToken: cancelToken);
    }
    if (_isVerGuest) {
      // §1165 log 2026-12-29 19:13 CST: own-profile
      // lookup fell through to /users/<name>.json —
      // 404 on VerComicsPorno, and the log carried no
      // VerComicsPorno leg line at all. Guest-only
      // (§1042): profile is the username itself, no
      // fake avatar or stats, and no network hit.
      final String username = name.trim().replaceFirst('@', '');
      if (username.isEmpty) {
        throw UnsupportedError(
          'Could not load user on Ver guest source: no name.',
        );
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isMyGallery) {
      // §1162 log 2026-12-29 18:45 CST: own-profile
      // lookup fell through to /users/<name>.json —
      // 403 wall on MyHentaiGallery, 404 on
      // MyMangaGallery. No such endpoint exists;
      // profile is the username itself, no fake
      // avatar or stats, and no wall hit.
      final String username = name.trim().replaceFirst('@', '');
      if (username.isEmpty) {
        throw UnsupportedError('Could not load user on MyGallery: no name.');
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isTumblr) {
      // §1185 log 2026-12-30 10:40 CST: own-profile
      // lookup fell through to /users/<name>.json —
      // 404 on Tumblr, twice. Profile is the blog
      // name itself, no fake avatar or stats, and
      // no invented-route network hit (§1162/§1165).
      final String username = name.trim().replaceFirst('@', '');
      if (username.isEmpty) {
        throw UnsupportedError('Could not load user on Tumblr: no name.');
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    if (_isKnownNonBooru) {
      final String username = name.trim().replaceFirst('@', '');
      if (username.isEmpty) {
        throw UnsupportedError('Could not load user: no name.');
      }
      return User(
        id: 0,
        name: username,
        avatarId: null,
        about: null,
        stats: null,
      );
    }
    return _get(name, cancelToken: cancelToken);
  }

  Future<List<PartialUser>> page({
    int? page,
    int? limit,
    QueryMap? query,
    CancelToken? cancelToken,
  }) async {
    if (_isReddit) {
      final String q =
          (query?['search[name_matches]']?.toString() ??
                  query?['q']?.toString() ??
                  '')
              .replaceAll('*', '')
              .trim();
      if (q.isEmpty || (page ?? 1) > 1) return [];
      final Object? json = await redditJsonGet(
        dio,
        '/users/search.json',
        queryParameters: {'q': q, 'limit': (limit ?? 25).clamp(1, 100)},
        cancelToken: cancelToken,
      );
      final Object? data = json is Map ? json['data'] : null;
      final Object? children = data is Map ? data['children'] : null;
      return [
        if (children is List)
          for (final Object? child in children)
            if (redditPartialUserFromSearch(child) case final user?) user,
      ];
    }
    if (_isPixiv) {
      final String? idList = query?['search[id]'];
      if (idList != null && idList.isNotEmpty) {
        final List<PartialUser> result = [];
        for (final String part in idList.split(',')) {
          final int? id = int.tryParse(part.trim());
          if (id == null) continue;
          try {
            final User user = await get(id: id, cancelToken: cancelToken);
            result.add(
              PartialUser(
                id: user.id,
                name: user.name,
                avatarId: null,
                avatarUrl: user.avatarUrl,
              ),
            );
          } on Object catch (_) {
            continue;
          }
        }
        return result;
      }
      final String q = (query?['search[name_matches]'] ?? query?['q'] ?? '')
          .replaceAll('*', '')
          .trim();
      if (q.isEmpty) return [];
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/search/users/${Uri.encodeComponent(q)}',
        queryParameters: {
          'word': q,
          'p': page ?? 1,
          's_mode': 's_usr',
          'lang': 'en',
        },
        cancelToken: cancelToken,
      );
      final Object? body = json['body'];
      final Object? users = body is Map ? body['users'] : null;
      return [
        if (users is List)
          for (final Object? user in users)
            if (pixivPartialUserFromSearch(user) case final partial?) partial,
      ];
    }
    if (_isBluesky) {
      final String q = (query?['search[name_matches]'] ?? query?['q'] ?? '')
          .replaceAll('*', '')
          .trim();
      if (q.isEmpty) return [];
      final int pageNumber = page ?? 1;
      final int pageLimit = (limit ?? 25).clamp(1, 100);
      final String key = '$q|$pageLimit';
      final Map<int, String?> pages = _blueskyActorCursors.putIfAbsent(
        key,
        () => {1: null},
      );
      int start = 1;
      for (final int p in pages.keys) {
        if (p <= pageNumber && p > start) start = p;
      }
      List<PartialUser> result = const [];
      for (int p = start; p <= pageNumber; p++) {
        if (!pages.containsKey(p)) return [];
        final Map<String, dynamic> json = await _bluesky.get(
          'app.bsky.actor.searchActors',
          queryParameters: {
            'q': q,
            'limit': pageLimit,
            if (pages[p] != null) 'cursor': pages[p],
          },
          publicFallback: true,
          cancelToken: cancelToken,
        );
        final Object? cursor = json['cursor'];
        if (cursor is String && cursor.isNotEmpty) {
          pages[p + 1] = cursor;
        }
        if (p == pageNumber) {
          final Object? actors = json['actors'];
          result = [
            if (actors is List)
              for (final Object? actor in actors)
                if (blueskyPartialUserFromActor(actor) case final user?) user,
          ];
        }
      }
      return result;
    }
    if (_isAnthroArt) {
      throw UnsupportedError(
        'User lists are not available on anthro.art: the site '
        'has no user search endpoint.',
      );
    }
    if (_isInkbunny) {
      // §335 HAR members: usersviewall.php username search /
      // orderby=watches listing, website session reads it.
      _requireInkbunnySession();
      final String q = (query?['search[name_matches]'] ?? query?['q'] ?? '')
          .replaceAll('*', '')
          .trim();
      final String html = await _inkbunnyHtml(
        '/usersviewall.php?mode=&username=${Uri.encodeQueryComponent(q)}'
        '&orderby=${q.isEmpty ? 'watches' : 'username'}'
        '&page=${page ?? 1}',
      );
      final List<PartialUser> result = [
        for (final InkbunnyFollow member in inkbunnyMembersHtml(html))
          PartialUser(
            id: 0,
            name: member.username,
            avatarId: null,
            avatarUrl: member.avatarUrl,
          ),
      ];
      final int max = (limit ?? result.length).clamp(0, result.length);
      return result.take(max).toList();
    }
    if (_isRule34) {
      throw UnsupportedError(
        'User lists are not available on Rule34: search '
        'posts by user: instead.',
      );
    }
    if (_isWeasyl) {
      throw UnsupportedError(
        'User lists are not available on Weasyl: search '
        'posts by user: instead.',
      );
    }
    if (_isFursuitDb) {
      throw UnsupportedError(
        'User lists are not available on db.fursuit.me: '
        'search suits by owner: instead.',
      );
    }
    if (_isTailspace) {
      throw UnsupportedError(
        'User lists are not available on Tailspace: search '
        'comics by artist instead.',
      );
    }
    if (_isFurPic) {
      throw UnsupportedError(
        'User lists are not available on FurPic: search '
        'pictures by user: instead.',
      );
    }
    if (_customHostSource != null) {
      throw UnsupportedError(
        'User lists are not available on '
        '${_customHostSource!.name}: open an artist with '
        'user:<handle> instead.',
      );
    }
    if (_isWildDream) {
      throw UnsupportedError(
        'User lists are not available on WildDream: search '
        'works by user: instead.',
      );
    }
    if (_isBooth) {
      throw UnsupportedError(
        'User lists are not available on BOOTH: search '
        'items by user:<shop> instead.',
      );
    }
    if (_isItch) {
      throw UnsupportedError(
        'User lists are not available on itch.io: search '
        'projects by user:<creator> instead.',
      );
    }
    if (_isSoFurry) {
      throw UnsupportedError(
        'User lists are not available on SoFurry: open an '
        'author with user:<handle> instead.',
      );
    }
    if (_isPhilomena) {
      // The JSON API has no user list or user search endpoint
      // (only `GET /profiles/:id`), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on Philomena hosts: the API has '
        'no user search endpoint.',
      );
    }
    if (_isDeviantArt) {
      // Website artist/group search (HAR 2026-12-10, dragon):
      // Deviants and Groups are profile search, so they serve
      // the existing user search/autocomplete surface. Both
      // categories are merged and de-duplicated by username;
      // only username/avatar/id are read. No OAuth token or
      // cookie is sent.
      final String q =
          (query?['search[name_matches]']?.toString() ??
                  query?['q']?.toString() ??
                  '')
              .replaceAll('*', '')
              .trim();
      if (q.isEmpty) return [];
      final int offset = ((page ?? 1) - 1) * deviantArtWebSearchPageSize;
      final List<PartialUser> result = [];
      final Set<String> seen = {};
      for (final String category in const ['artists', 'groups']) {
        final DeviantArtWebSearchCategory config =
            deviantArtWebSearchCategories[category]!;
        try {
          final Response response = await dio.get(
            'https://www.deviantart.com/_puppy/dabrowse/search/'
            '${config.endpoint}',
            queryParameters: {
              'q': q,
              'cursor': deviantArtWebSearchCursor(offset, config.contentGroup),
            },
            options: Options(
              headers: {
                'Accept': 'application/json',
                'Referer':
                    'https://www.deviantart.com${config.refererPath}'
                    '?q=${Uri.encodeQueryComponent(q)}',
              },
            ),
            cancelToken: cancelToken,
          );
          final Object? data = response.data;
          final Object? users = data is Map
              ? (data['users'] ?? data['groups'])
              : null;
          if (users is! List) continue;
          for (final Object? item in users) {
            final DeviantArtWebUser? user = deviantArtWebUserFromSearch(item);
            if (user == null || !seen.add(user.username.toLowerCase())) {
              continue;
            }
            result.add(
              PartialUser(
                id: user.id,
                name: user.username,
                avatarId: null,
                avatarUrl: user.avatarUrl,
              ),
            );
          }
        } on DioException {
          // Autocomplete must not break typing when the
          // website search walls the app off.
          continue;
        }
      }
      final int max = (limit ?? result.length).clamp(0, result.length);
      return result.take(max).toList();
    }
    if (_isYerf) {
      // Yerf has no user list endpoint in the app's sense: the
      // artist index exists, but it is a plain page, not a user
      // search — see [PostClient.yerfArtists].
      throw UnsupportedError(
        'User lists are not available on Yerf: the archive has '
        'no user search endpoint.',
      );
    }
    if (_isFurAffinity) {
      // FurAffinity has no user list or user search endpoint either
      // (only `GET /user/:name/`), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on FurAffinity: the site has '
        'no user search endpoint.',
      );
    }
    if (_isTwitter) {
      // FxTwitter has no user list or user search endpoint
      // (`/2/search/users` exists in the spec but is not wired in
      // v1), so user lists cannot be loaded.
      throw UnsupportedError(
        'User lists are not available on Twitter / X: there is no '
        'user search endpoint in v1.',
      );
    }
    if (_isMyGallery) {
      throw UnsupportedError(
        'User lists are not available on MyGallery: '
        'there is no user search endpoint.',
      );
    }
    if (_isVerGuest) {
      throw UnsupportedError(
        'User lists are not available on Ver guest sources: '
        'there is no user search endpoint.',
      );
    }
    if (_isTumblr) {
      throw UnsupportedError(
        'User lists are not available on Tumblr: '
        'there is no user search endpoint.',
      );
    }
    return dio
        .get(
          '/users.json',
          queryParameters: {'page': page, 'limit': limit, ...?query},
          cancelToken: cancelToken,
        )
        .then(unwrapRailsArray)
        .then(
          (response) => (response.data as List)
              .map<PartialUser>(E621User.partialFromJson)
              .toList(),
        );
  }

  Future<List<PartialUser>> byIds({
    required List<int> ids,
    CancelToken? cancelToken,
  }) => page(
    limit: ids.length,
    query: {'search[id]': ids.join(',')},
    cancelToken: cancelToken,
  );

  Future<List<PartialUser>> search({
    required String name,
    int? limit,
    CancelToken? cancelToken,
  }) => page(
    limit: limit,
    query: {
      'search[name_matches]': '$name*',
      'search[order]': 'post_upload_count',
    },
    cancelToken: cancelToken,
  );

  Future<User> _get(String lookup, {CancelToken? cancelToken}) => dio
      .get('/users/$lookup.json', cancelToken: cancelToken)
      .then((response) => E621User.fromJson(response.data));
}
