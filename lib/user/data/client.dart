import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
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

  bool get _isSoFurry => isSoFurryHost(identity.host);

  bool get _isFList => isFListHost(identity.host);

  /// §321: whether this source has a verified real Follow
  /// (watch/follow on the source itself, distinct from the
  /// local Subscribe). Pixiv (website session), Bluesky (AT
  /// Protocol) and DeviantArt (official OAuth API) only;
  /// other sources keep Subscribe local and are reported
  /// pending HAR instead of faking a follow.
  bool get supportsArtistFollow => _isPixiv || _isBluesky || _isDeviantArt;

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
    return null;
  }

  /// Follow/unfollow on the source itself (§321). The state
  /// only changes after the source answers; session errors
  /// say to sign in (Edit account) instead of faking success.
  Future<void> setArtistFollow(User user, {required bool follow}) async {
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
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final String? token = pixivCsrfToken(page.data as String? ?? '');
      if (token == null) {
        throw const PixivException(
          'Pixiv session expired or challenged. $pixivSessionHelp',
        );
      }
      final Response response = await dio.post(
        '$pixivBaseUrl/bookmark_add.php',
        data: {
          'mode': follow ? 'add' : 'del',
          'type': 'user',
          'user_id': user.id.toString(),
          'tag': '',
          'restrict': '0',
          'format': 'json',
        },
        options: Options(
          headers: {'Referer': '$pixivBaseUrl/', 'x-csrf-token': token},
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
            apiKey: identity.headers?[inkbunnyApiKeyHeader],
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
      return User(
        id: post.uploaderId,
        name: post.uploaderName ?? username,
        avatarId: null,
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
          return User(
            id: userid is int ? userid : int.tryParse('$userid') ?? 0,
            name: login,
            avatarId: null,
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
      final int? ownerId;
      try {
        ownerId = await itakuUserId(dio, username, cancelToken: cancelToken);
      } on ItakuException catch (e) {
        throw UnsupportedError(e.message);
      }
      if (ownerId == null) {
        throw UnsupportedError(
          'Could not load user $name on Itaku: no public '
          'profile with that name.',
        );
      }
      return User(
        id: ownerId,
        name: username,
        avatarId: null,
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
        avatarUrl:
            authorAvatarFor(host: source.host, username: username) ??
            (declaredOwner && (spec?.artistAvatar.isNotEmpty ?? false)
                ? spec!.artistAvatar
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
      return user;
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
              e.response?.statusCode == 403) {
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
            url: Uri.parse(
              normalizeHostUrl(identity.host),
            ).resolve('/user/$name/').toString(),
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
      throw UnsupportedError(
        'User lists are not available on Inkbunny as guests: '
        'search submissions by user: instead.',
      );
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
