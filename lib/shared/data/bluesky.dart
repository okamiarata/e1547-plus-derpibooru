import 'dart:convert';

import 'package:dio/dio.dart';

/// Bluesky / AT Protocol source helpers.
///
/// Bluesky is the first source with both a real guest mode and a
/// real sign-in in the same preset:
///
/// - Guest reads use the public AppView (`public.api.bsky.app`):
///   profiles, author feeds, custom feeds, single posts and
///   threads work without an account. `searchPosts` is not part of
///   the unauthenticated public set and answers 403, so hashtag /
///   text search is degraded for guests with a clear message.
/// - Sign-in uses an app password against
///   `com.atproto.server.createSession` on `bsky.social`. The app
///   password itself is never stored or logged; only the DID,
///   handle and the access/refresh JWTs returned by the session
///   are kept, in the identity headers map under the
///   `X-Bluesky-*` keys below (stripped from ordinary HTTP headers
///   in `createDefaultDio`, like the Philomena API key). The app
///   refreshes the access token itself with the refresh token.
/// - There is no NSFW field on a post. The rating is derived from
///   content labels (`porn`, `sexual`, `nudity`, `graphic-media`,
///   `suggestive`, …) and is therefore approximate: labels are
///   voluntary, so an unlabeled explicit post reads as safe. The
///   add-source card and BLUESKY.md say so.
/// - Posts have no numeric id: the e1547 id is a stable hash of
///   the AT URI (see [blueskyPostId]), and the URI itself is kept
///   in a small registry so detail/like calls can find it again.
const String blueskyPublicApiBase = 'https://public.api.bsky.app/xrpc';

/// §1147 (Okami 2026-12-28 12:26 CST, PC Bluesky Anonymous
/// «Failed to load posts»): the uncached AppView. The public
/// host's CDN answers some guest reads (searchPosts measured
/// 403 as a CDN page, getFeed Discover on Okami's PC) where
/// this host serves the same unauthenticated read, so a guest
/// 401/403 retries here once before failing honest.
const String blueskyAppViewApiBase = 'https://api.bsky.app/xrpc';
const String blueskyServiceApiBase = 'https://bsky.social/xrpc';

/// Bluesky's official Discover / What's Hot feed generator, used
/// as the guest home (there is no guest timeline). The URI is the
/// one from the AT Protocol feed documentation.
const String blueskyWhatsHotFeedUri =
    'at://did:plc:z72i7hdynmk6r22z27h6tvur/app.bsky.feed.generator/whats-hot';

/// §1147: Bluesky's official non-personalized Hot Classic
/// feed, the guest Home/Hot fallback when Discover
/// (whats-hot, personalized for signed-in accounts) refuses
/// a guest read on both AppView hosts.
const String blueskyHotClassicFeedUri =
    'at://did:plc:z72i7hdynmk6r22z27h6tvur/app.bsky.feed.generator/hot-classic';

/// Identity-headers keys holding the Bluesky session. They are
/// per-identity config, never sent as HTTP headers of their own:
/// `createDefaultDio` strips them, and only explicit Bluesky API
/// calls send `Authorization: Bearer <accessJwt>`.
const String blueskyDidHeader = 'X-Bluesky-Did';
const String blueskyHandleHeader = 'X-Bluesky-Handle';
const String blueskyAccessTokenHeader = 'X-Bluesky-Access-Token';
const String blueskyRefreshTokenHeader = 'X-Bluesky-Refresh-Token';

const List<String> blueskySessionHeaders = [
  blueskyDidHeader,
  blueskyHandleHeader,
  blueskyAccessTokenHeader,
  blueskyRefreshTokenHeader,
];

/// Message shown when Bluesky does not answer.
const String blueskyUnavailableHelp =
    'Bluesky did not answer. Check your connection and try again.';

/// Message shown when a guest tries hashtag/text search.
const String blueskyGuestSearchHelp =
    'Bluesky search needs sign-in: the public API does not allow '
    'hashtag or text search for guests. Sign in with an app '
    'password to search, or open a profile / author feed instead.';

/// Whether [host] (a full URL such as `https://bsky.app`, or a
/// bare hostname) is the Bluesky host.
bool isBlueskyHost(String host) => _normalizedHostName(host) == 'bsky.app';

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

/// Normalizes a typed Bluesky identifier (handle, email or DID):
/// trims, drops a leading `@`, lowercases. Handles and DIDs are
/// case-insensitive; emails are sent lowercased too, which the
/// server accepts.
String normalizeBlueskyIdentifier(String value) {
  String identifier = value.trim();
  if (identifier.startsWith('@')) {
    identifier = identifier.substring(1);
  }
  return identifier.toLowerCase();
}

/// A readable Bluesky failure. [statusCode] is the HTTP status
/// when the server answered; [error] is the AT Protocol error
/// name (`ExpiredToken`, `InvalidToken`, …) when present.
class BlueskyException implements Exception {
  const BlueskyException(this.message, {this.statusCode, this.error});

  final String message;
  final int? statusCode;
  final String? error;

  @override
  String toString() => message;
}

/// Guest hashtag/text search: `searchPosts` answered 403 (or was
/// never attempted because there is no session). The post list
/// shows a banner explaining the sign-in unlock instead of the
/// bare "Failed to load posts".
class BlueskyGuestSearchException extends BlueskyException {
  const BlueskyGuestSearchException()
    : super(blueskyGuestSearchHelp, statusCode: 403);
}

/// The stored session can no longer be refreshed (refresh token
/// expired/revoked, or no session where one is required). Guest
/// reads keep working; sign-in features need a fresh app-password
/// login. The identity itself is kept so re-login is one edit.
class BlueskySessionExpiredException extends BlueskyException {
  const BlueskySessionExpiredException([
    super.message =
        'Your Bluesky session expired. Sign in again with an app '
        'password to search and like posts; guest browsing still '
        'works.',
  ]);
}

/// One Bluesky session: who it belongs to and its two JWTs. The
/// app password that created it is never part of this object.
class BlueskySession {
  const BlueskySession({
    required this.did,
    required this.handle,
    required this.accessJwt,
    required this.refreshJwt,
  });

  factory BlueskySession.fromJson(Map<String, dynamic> json) {
    final String? did = _string(json['did']);
    final String? handle = _string(json['handle']);
    final String? accessJwt = _string(json['accessJwt']);
    final String? refreshJwt = _string(json['refreshJwt']);
    if (did == null ||
        handle == null ||
        accessJwt == null ||
        refreshJwt == null) {
      throw const BlueskyException(
        'Bluesky answered the sign-in without a complete session. '
        'Try again.',
      );
    }
    return BlueskySession(
      did: did,
      handle: handle,
      accessJwt: accessJwt,
      refreshJwt: refreshJwt,
    );
  }

  final String did;
  final String handle;
  final String accessJwt;
  final String refreshJwt;

  Map<String, String> toHeaders() => {
    blueskyDidHeader: did,
    blueskyHandleHeader: handle,
    blueskyAccessTokenHeader: accessJwt,
    blueskyRefreshTokenHeader: refreshJwt,
  };
}

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// The stored session in [headers], or `null` when any piece is
/// missing (guest, logged out, or an expired session whose tokens
/// were cleared).
BlueskySession? blueskySessionFromHeaders(Map<String, String>? headers) {
  if (headers == null) return null;
  final String? did = _string(headers[blueskyDidHeader]);
  final String? handle = _string(headers[blueskyHandleHeader]);
  final String? accessJwt = _string(headers[blueskyAccessTokenHeader]);
  final String? refreshJwt = _string(headers[blueskyRefreshTokenHeader]);
  if (did == null ||
      handle == null ||
      accessJwt == null ||
      refreshJwt == null) {
    return null;
  }
  return BlueskySession(
    did: did,
    handle: handle,
    accessJwt: accessJwt,
    refreshJwt: refreshJwt,
  );
}

/// Whether [headers] hold a complete Bluesky session.
bool hasBlueskySession(Map<String, String>? headers) =>
    blueskySessionFromHeaders(headers) != null;

/// A copy of [headers] with every Bluesky session key removed
/// (logout). Other keys are preserved.
Map<String, String> clearBlueskySessionHeaders(Map<String, String>? headers) {
  final Map<String, String> result = Map.of(headers ?? const {});
  for (final String key in blueskySessionHeaders) {
    result.remove(key);
  }
  return result;
}

/// The stable e1547 id of a Bluesky post: the FNV-1a 32-bit hash
/// of its AT URI, masked to a positive 31-bit int (the Yerf
/// pattern). The same post always gets the same id; the id
/// carries no URI, so [registerBlueskyPostRef] keeps the mapping.
int blueskyPostId(String uri) => _fnv1a31(uri);

/// The provisional id of a post known only by handle + rkey (a
/// pasted bsky.app link, before the handle is resolved to a DID).
/// It differs from [blueskyPostId] of the AT URI; the registry
/// maps it to the ref so the detail fetch can resolve it, and the
/// fetched post then carries its real id.
int blueskyProvisionalPostId(String handle, String rkey) =>
    _fnv1a31('bsky.app/profile/$handle/post/$rkey');

/// The stable e1547 id of a Bluesky user: hash of the DID.
int blueskyUserId(String did) => _fnv1a31(did);

int _fnv1a31(String key) {
  int hash = 0x811c9dc5;
  for (int i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// What the app knows about one Bluesky post beyond its numeric
/// id: the AT URI and CID (needed for detail and likes), or the
/// handle + rkey of a pasted link not yet resolved to a DID.
class BlueskyPostRef {
  const BlueskyPostRef({this.uri, this.cid, this.handle, this.rkey});

  final String? uri;
  final String? cid;
  final String? handle;
  final String? rkey;

  /// The canonical bsky.app URL, when handle + rkey are known.
  String? get webUrl =>
      handle == null || rkey == null ? null : blueskyPostUrl(handle!, rkey!);
}

final Map<int, BlueskyPostRef> _blueskyPostRefs = {};

/// Records [ref] under its numeric id and returns that id. A ref
/// with a URI registers under [blueskyPostId]; a handle+rkey ref
/// also registers under the provisional id, so a pasted link and
/// the fetched post both resolve.
int registerBlueskyPostRef(BlueskyPostRef ref) {
  int? id;
  if (ref.uri != null) {
    id = blueskyPostId(ref.uri!);
    _blueskyPostRefs[id] = ref;
  }
  if (ref.handle != null && ref.rkey != null) {
    final int provisional = blueskyProvisionalPostId(ref.handle!, ref.rkey!);
    _blueskyPostRefs[provisional] = ref;
    id ??= provisional;
  }
  if (id == null) {
    throw ArgumentError('A Bluesky post ref needs a URI or handle+rkey.');
  }
  return id;
}

/// The ref recorded for [id], or `null` when this run has not
/// seen the post (or its link) yet.
BlueskyPostRef? blueskyPostRefForId(int id) => _blueskyPostRefs[id];

/// Test seam: forget every registered ref.
void clearBlueskyPostRefs() => _blueskyPostRefs.clear();

/// A parsed bsky.app link: a post or a profile.
typedef BlueskyLink = ({String kind, String? handle, String? rkey});

/// Parses a Bluesky link into a post (`/profile/<handle>/post/
/// <rkey>`) or a profile (`/profile/<handle>`), or `null` when
/// the link is not one of those. The profile segment may be a
/// handle or a DID. Query strings and fragments are ignored.
BlueskyLink? parseBlueskyLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isBlueskyHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments[0] != 'profile') return null;
  final String handle = Uri.decodeComponent(segments[1]);
  if (handle.isEmpty) return null;
  if (segments.length == 2) {
    return (kind: 'profile', handle: handle, rkey: null);
  }
  if (segments.length >= 4 && segments[2] == 'post') {
    final String rkey = Uri.decodeComponent(segments[3]);
    if (rkey.isEmpty) return null;
    return (kind: 'post', handle: handle, rkey: rkey);
  }
  return null;
}

/// The canonical bsky.app URL of a post.
String blueskyPostUrl(String handle, String rkey) =>
    'https://bsky.app/profile/$handle/post/$rkey';

/// The canonical bsky.app URL of a profile.
String blueskyProfileUrl(String handle) => 'https://bsky.app/profile/$handle';

/// The approximate rating (`'s'`/`'q'`/`'e'`) from a post's
/// content [labels] (the `labels` array of a post view, plus any
/// self-labels the caller merged in). `porn`/`sexual` read as
/// explicit; `nudity`/`graphic-media`/`suggestive` as
/// questionable; no label as safe. Negated labels are ignored.
/// Approximate by design: labeling is voluntary.
String blueskyRatingFromLabels(Iterable<Object?> labels) {
  bool questionable = false;
  for (final Object? label in labels) {
    if (label is! Map) continue;
    if (label['neg'] == true) continue;
    final Object? value = label['val'];
    if (value is! String) continue;
    switch (value.toLowerCase()) {
      case 'porn':
      case 'sexual':
        return 'e';
      case 'nudity':
      case 'graphic-media':
      case 'suggestive':
        questionable = true;
    }
  }
  return questionable ? 'q' : 's';
}

/// What a translated Bluesky query asks for.
enum BlueskyQueryKind {
  /// Empty query: signed-in timeline, guest What's Hot feed.
  home,

  /// `order:rank` alone: the What's Hot feed for everyone.
  hot,

  /// `user:<handle>` alone: the author feed.
  author,

  /// `fav:<handle>` alone: that actor's likes.
  likes,

  /// `feed:<at-uri>` or a bare AT URI: a custom feed.
  feed,

  /// Hashtag/text search (`searchPosts`, sign-in only).
  search,

  /// `id:<n>` alone: one already-seen post by numeric id.
  postId,
}

/// A translated Bluesky search.
class BlueskySearchQuery {
  const BlueskySearchQuery({
    required this.kind,
    this.q = '',
    this.actor,
    this.feedUri,
    this.sort = 'latest',
    this.postId,
  });

  final BlueskyQueryKind kind;

  /// The `searchPosts` query text (kind [BlueskyQueryKind.search]).
  final String q;

  /// The handle/DID for author/likes kinds.
  final String? actor;

  /// The feed generator AT URI (kind [BlueskyQueryKind.feed]).
  final String? feedUri;

  /// `latest` or `top` for search.
  final String sort;

  /// The numeric id (kind [BlueskyQueryKind.postId]).
  final int? postId;

  /// Stable cache key for cursor pagination.
  String get cacheKey => '${kind.name}|$actor|$feedUri|$sort|$q|$postId';
}

final RegExp _blueskyHandlePattern = RegExp(
  r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
);

/// Translates an e621-style tag query into a Bluesky query.
///
/// - Empty -> home (timeline signed in, What's Hot as guest).
/// - `order:rank`/`order:score`/`order:favcount` alone -> What's
///   Hot; with terms -> search sorted `top`. Other `order:` ->
///   `latest`.
/// - `user:`/`uploader:`/`from:<handle>` alone -> author feed;
///   with terms -> search scoped `from:<handle>`.
/// - `fav:<handle>` alone -> actor likes. With terms it throws:
///   likes cannot be text-filtered server-side.
/// - `feed:<at-uri>` or a bare `at://…` token alone -> custom
///   feed.
/// - `id:<n>` alone -> that post (must have been seen this run).
/// - `@<handle>` or a bare handle (`name.bsky.social`) alone ->
///   author feed: the guest-degraded path to a person.
/// - `~a ~b` -> `(a OR b)`; `-term` stays an exclusion.
/// - Any other `name:value` metatag is dropped: it matches
///   nothing on Bluesky and would empty the search.
/// - Anything else is free text; underscores become spaces
///   (`furry_art` searches `furry art`), `#hashtags` pass through.
BlueskySearchQuery blueskySearchQuery(String tags) {
  final List<String> tokens = RegExp(
    r'"[^"]+"|\S+',
  ).allMatches(tags).map((match) => match.group(0)!).toList();

  String? actor;
  String? likesActor;
  String? feedUri;
  int? postId;
  bool top = false;
  final List<String> terms = [];
  final List<String> orTerms = [];

  for (final String token in tokens) {
    String body = token;
    bool negated = false;
    bool orred = false;
    if (body.startsWith('-') && body.length > 1) {
      negated = true;
      body = body.substring(1);
    } else if (body.startsWith('~') && body.length > 1) {
      orred = true;
      body = body.substring(1);
    }
    if (body.isEmpty) continue;

    if (!negated && !orred && body.startsWith('at://')) {
      feedUri = body;
      continue;
    }
    final int colon = body.indexOf(':');
    if (colon > 0 && !body.startsWith('"')) {
      final String name = body.substring(0, colon).toLowerCase();
      final String value = body.substring(colon + 1);
      switch (name) {
        case 'user':
        case 'uploader':
        case 'from':
          final String handle = normalizeBlueskyIdentifier(value);
          if (handle.isNotEmpty) actor = handle;
          continue;
        case 'fav':
          final String handle = normalizeBlueskyIdentifier(value);
          if (handle.isNotEmpty) likesActor = handle;
          continue;
        case 'feed':
          if (value.isNotEmpty) feedUri = value;
          continue;
        case 'id':
          postId = int.tryParse(value);
          continue;
        case 'order':
          if (value == 'rank' || value == 'score' || value == 'favcount') {
            top = true;
          }
          continue;
        default:
          // Unsupported metatag: dropped, never sent literally.
          continue;
      }
    }

    if (!negated && !orred && body.startsWith('@')) {
      final String handle = normalizeBlueskyIdentifier(body);
      if (handle.isNotEmpty) actor = handle;
      continue;
    }

    final String term = body.startsWith('#') || body.startsWith('"')
        ? body
        : body.replaceAll('_', ' ');
    final String rendered = negated ? '-$term' : term;
    if (orred) {
      orTerms.add(rendered);
    } else {
      terms.add(rendered);
    }
  }

  if (orTerms.isNotEmpty) {
    terms.add('(${orTerms.join(' OR ')})');
  }
  final bool hasTerms = terms.isNotEmpty;

  if (likesActor != null) {
    if (hasTerms || actor != null || feedUri != null) {
      throw const BlueskyException(
        'Bluesky likes cannot be combined with search terms. '
        'Open the likes list on its own (fav:<handle>).',
      );
    }
    return BlueskySearchQuery(kind: BlueskyQueryKind.likes, actor: likesActor);
  }
  if (feedUri != null && !hasTerms && actor == null) {
    return BlueskySearchQuery(kind: BlueskyQueryKind.feed, feedUri: feedUri);
  }
  if (postId != null && !hasTerms && actor == null && feedUri == null) {
    return BlueskySearchQuery(kind: BlueskyQueryKind.postId, postId: postId);
  }
  if (actor != null && !hasTerms) {
    return BlueskySearchQuery(kind: BlueskyQueryKind.author, actor: actor);
  }
  if (!hasTerms && actor == null) {
    return BlueskySearchQuery(
      kind: top ? BlueskyQueryKind.hot : BlueskyQueryKind.home,
    );
  }
  // A lone bare handle is a person, not a text search: the guest
  // path to an author feed.
  if (actor == null && terms.length == 1) {
    final String candidate = normalizeBlueskyIdentifier(terms.single);
    if (_blueskyHandlePattern.hasMatch(candidate)) {
      return BlueskySearchQuery(
        kind: BlueskyQueryKind.author,
        actor: candidate,
      );
    }
  }
  final List<String> q = [if (actor != null) 'from:$actor', ...terms];
  return BlueskySearchQuery(
    kind: BlueskyQueryKind.search,
    q: q.join(' '),
    sort: top ? 'top' : 'latest',
  );
}

/// The mutable session state shared by every client of one
/// identity (posts, users, account), so a token refresh in one
/// place is the refresh everywhere and concurrent refreshes
/// dedupe. Persists through [onHeadersChanged] with the identity's
/// full new headers map — silently, without rebuilding the client
/// (the same contract as Philomena cookie rotation).
class BlueskySessionStore {
  BlueskySessionStore({Map<String, String>? headers, this.onHeadersChanged})
    : _headers = Map.of(headers ?? const {}),
      _session = blueskySessionFromHeaders(headers);

  final void Function(Map<String, String> headers)? onHeadersChanged;

  Map<String, String> _headers;
  BlueskySession? _session;
  bool _expired = false;
  Future<BlueskySession>? _refreshing;

  BlueskySession? get session => _session;
  bool get hasSession => _session != null;

  /// True after a refresh failed for good: the identity keeps its
  /// username/DID/handle for re-login, but the tokens are gone.
  bool get expired => _expired;

  /// The DID/handle kept for re-login after expiry, when known.
  String? get knownDid => _headers[blueskyDidHeader];
  String? get knownHandle => _headers[blueskyHandleHeader];

  void update(BlueskySession session) {
    _session = session;
    _expired = false;
    _headers = {..._headers, ...session.toHeaders()};
    onHeadersChanged?.call(Map.of(_headers));
  }

  /// Drops the tokens after a dead refresh, keeping DID/handle so
  /// the edit form can prefill the identifier. Guest reads are
  /// unaffected.
  void markExpired() {
    _session = null;
    _expired = true;
    _headers = Map.of(_headers)
      ..remove(blueskyAccessTokenHeader)
      ..remove(blueskyRefreshTokenHeader);
    onHeadersChanged?.call(Map.of(_headers));
  }

  /// Full logout: every session key goes.
  void clear() {
    _session = null;
    _expired = false;
    _headers = clearBlueskySessionHeaders(_headers);
    onHeadersChanged?.call(Map.of(_headers));
  }
}

/// One custom feed generator, as shown on the Pools page (the
/// Bluesky counterpart of a Twitter list): the saved/pinned feeds
/// of a signed-in account, or popular feeds for guests.
class BlueskyFeedGenerator {
  const BlueskyFeedGenerator({
    required this.uri,
    required this.displayName,
    this.description,
    this.avatarUrl,
    this.creatorHandle,
    this.likeCount,
    this.pinned = false,
  });

  /// The feed generator AT URI (`at://…/app.bsky.feed.generator/…`),
  /// opened with a `feed:<uri>` search.
  final String uri;

  final String displayName;
  final String? description;
  final String? avatarUrl;
  final String? creatorHandle;
  final int? likeCount;

  /// Whether the account pinned this feed (saved feeds only).
  final bool pinned;

  BlueskyFeedGenerator copyWith({bool? pinned}) => BlueskyFeedGenerator(
    uri: uri,
    displayName: displayName,
    description: description,
    avatarUrl: avatarUrl,
    creatorHandle: creatorHandle,
    likeCount: likeCount,
    pinned: pinned ?? this.pinned,
  );
}

/// Parses one `generatorView` object, or `null` when it carries no
/// usable URI.
BlueskyFeedGenerator? blueskyFeedGeneratorFromJson(Object? json) {
  if (json is! Map) return null;
  final String? uri = _string(json['uri']);
  if (uri == null) return null;
  final Object? creator = json['creator'];
  final Object? likeCount = json['likeCount'];
  return BlueskyFeedGenerator(
    uri: uri,
    displayName: _string(json['displayName']) ?? uri.split('/').last,
    description: _string(json['description']),
    avatarUrl: _string(json['avatar']),
    creatorHandle: creator is Map ? _string(creator['handle']) : null,
    likeCount: likeCount is num ? likeCount.toInt() : null,
  );
}

/// The saved custom-feed URIs of an account, in preference order,
/// from an `app.bsky.actor.getPreferences` answer.
///
/// Reads both preference shapes: `savedFeedsPrefV2` (items with a
/// `type`/`value`/`pinned`; only `feed` items are custom feeds —
/// saved lists and the timeline are not) and the legacy
/// `savedFeedsPref` (`saved`/`pinned` URI lists). V2 wins when
/// present, matching the official client. Returns `(uri, pinned)`
/// pairs, de-duplicated.
List<(String, bool)> blueskySavedFeedUris(Map<String, dynamic> preferences) {
  final Object? list = preferences['preferences'];
  if (list is! List) return const [];
  List<(String, bool)>? legacy;
  for (final Object? pref in list) {
    if (pref is! Map) continue;
    switch (pref[r'$type']) {
      case 'app.bsky.actor.defs#savedFeedsPrefV2':
        final Object? items = pref['items'];
        if (items is! List) return const [];
        final List<(String, bool)> result = [];
        final Set<String> seen = {};
        for (final Object? item in items) {
          if (item is! Map || item['type'] != 'feed') continue;
          final String? uri = _string(item['value']);
          if (uri == null || !seen.add(uri)) continue;
          result.add((uri, item['pinned'] == true));
        }
        return result;
      case 'app.bsky.actor.defs#savedFeedsPref':
        final Set<String> pinned = {
          if (pref['pinned'] is List)
            for (final Object? uri in pref['pinned'] as List)
              if (_string(uri) != null) _string(uri)!,
        };
        final List<(String, bool)> result = [];
        final Set<String> seen = {};
        if (pref['saved'] is List) {
          for (final Object? value in pref['saved'] as List) {
            final String? uri = _string(value);
            if (uri == null || !seen.add(uri)) continue;
            result.add((uri, pinned.contains(uri)));
          }
        }
        legacy = result;
    }
  }
  return legacy ?? const [];
}

/// Hand-written Dio client for the AT Protocol XRPC endpoints the
/// source uses. No SDK: requests are plain JSON GET/POST, the
/// session refresh is explicit, and the app password only ever
/// travels in the `createSession` body — never stored, never
/// logged (the logging interceptor does not log bodies, and the
/// Authorization header is redacted by key).
class BlueskyApiClient {
  BlueskyApiClient({required this.dio, BlueskySessionStore? store})
    : store = store ?? BlueskySessionStore();

  final Dio dio;
  final BlueskySessionStore store;

  bool get hasSession => store.hasSession;

  /// Signs in with [identifier] (handle, email or DID) and an
  /// [appPassword]. Returns the session; storing it is the
  /// caller's choice (the login flow stores it on the identity).
  Future<BlueskySession> createSession({
    required String identifier,
    required String appPassword,
    CancelToken? cancelToken,
  }) async {
    final Response<dynamic> response = await _send(
      'POST',
      '$blueskyServiceApiBase/com.atproto.server.createSession',
      data: {
        'identifier': normalizeBlueskyIdentifier(identifier),
        'password': appPassword,
      },
      cancelToken: cancelToken,
      login: true,
    );
    return BlueskySession.fromJson(_jsonMap(response.data));
  }

  /// Best-effort server-side logout of [session] (or the stored
  /// one). Failures are swallowed: local logout must always work.
  Future<void> deleteSession({
    BlueskySession? session,
    CancelToken? cancelToken,
  }) async {
    final BlueskySession? target = session ?? store.session;
    if (target == null) return;
    try {
      await _send(
        'POST',
        '$blueskyServiceApiBase/com.atproto.server.deleteSession',
        accessJwt: target.accessJwt,
        cancelToken: cancelToken,
      );
    } on Object {
      // The local session is cleared regardless.
    }
  }

  /// Refreshes the stored session once, deduping concurrent
  /// callers. A dead refresh token clears the tokens, marks the
  /// store expired and throws [BlueskySessionExpiredException]; a
  /// network failure keeps the session and throws a plain
  /// [BlueskyException].
  Future<BlueskySession> refreshSession({CancelToken? cancelToken}) {
    final Future<BlueskySession>? running = store._refreshing;
    if (running != null) return running;
    final Future<BlueskySession> future = _refresh(cancelToken: cancelToken);
    store._refreshing = future;
    return future.whenComplete(() {
      if (identical(store._refreshing, future)) {
        store._refreshing = null;
      }
    });
  }

  Future<BlueskySession> _refresh({CancelToken? cancelToken}) async {
    final BlueskySession? current = store.session;
    if (current == null) {
      throw const BlueskySessionExpiredException();
    }
    try {
      final Response<dynamic> response = await _send(
        'POST',
        '$blueskyServiceApiBase/com.atproto.server.refreshSession',
        accessJwt: current.refreshJwt,
        cancelToken: cancelToken,
      );
      final Map<String, dynamic> json = _jsonMap(response.data);
      // refreshSession answers with the same shape as
      // createSession; tolerate a missing handle/did by keeping
      // the known ones.
      final BlueskySession refreshed = BlueskySession(
        did: _string(json['did']) ?? current.did,
        handle: _string(json['handle']) ?? current.handle,
        accessJwt: _string(json['accessJwt']) ?? '',
        refreshJwt: _string(json['refreshJwt']) ?? '',
      );
      if (refreshed.accessJwt.isEmpty || refreshed.refreshJwt.isEmpty) {
        throw const BlueskyException(
          'Bluesky answered the session refresh without new '
          'tokens. Try again.',
        );
      }
      store.update(refreshed);
      return refreshed;
    } on BlueskyException catch (e) {
      if (_isAuthError(e)) {
        store.markExpired();
        throw const BlueskySessionExpiredException();
      }
      rethrow;
    }
  }

  /// GET one XRPC [endpoint] (e.g. `app.bsky.feed.getTimeline`).
  ///
  /// With [authenticated] the call needs a session: no session
  /// throws [BlueskySessionExpiredException] without a request,
  /// and an expired access token is refreshed and retried once.
  /// Without it, the call goes to the public API as guest — or,
  /// when a session exists, authenticated against the service so
  /// viewer state (likes) comes back; if that session turns out
  /// dead and [publicFallback] is set, the read retries as guest
  /// instead of failing (expiry must not lose guest mode).
  Future<Map<String, dynamic>> get(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = false,
    bool publicFallback = false,
    CancelToken? cancelToken,
  }) async {
    if (authenticated && !store.hasSession) {
      throw const BlueskySessionExpiredException();
    }
    if (store.hasSession) {
      try {
        return await _getAuthenticated(
          endpoint,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
        );
      } on BlueskySessionExpiredException {
        if (!publicFallback || authenticated) rethrow;
        // Fall through to the guest read below.
      }
    }
    try {
      final Response<dynamic> response = await _send(
        'GET',
        '$blueskyPublicApiBase/$endpoint',
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    } on BlueskyException catch (e) {
      // §1147: guest 401/403 from the public CDN is not yet
      // proof the read needs sign-in — the uncached AppView
      // serves some of these unauthenticated. Retry once
      // there; a second refusal stays the honest error
      // (guest search still becomes its sign-in banner).
      if (e.statusCode != 401 && e.statusCode != 403) rethrow;
      final Response<dynamic> response = await _send(
        'GET',
        '$blueskyAppViewApiBase/$endpoint',
        queryParameters: queryParameters,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    }
  }

  /// POST one authenticated XRPC [endpoint] (likes). Needs a
  /// session; refresh-and-retry applies like [get].
  Future<Map<String, dynamic>> post(
    String endpoint, {
    Map<String, dynamic>? data,
    CancelToken? cancelToken,
  }) async {
    if (!store.hasSession) {
      throw const BlueskySessionExpiredException();
    }
    await _refreshIfExpiring(cancelToken: cancelToken);
    try {
      final Response<dynamic> response = await _send(
        'POST',
        '$blueskyServiceApiBase/$endpoint',
        data: data,
        accessJwt: store.session!.accessJwt,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    } on BlueskyException catch (e) {
      if (!_isExpiredTokenError(e)) rethrow;
      await refreshSession(cancelToken: cancelToken);
      final Response<dynamic> response = await _send(
        'POST',
        '$blueskyServiceApiBase/$endpoint',
        data: data,
        accessJwt: store.session!.accessJwt,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    }
  }

  /// POST raw bytes to one authenticated XRPC endpoint
  /// (`com.atproto.repo.uploadBlob`): the body is the file itself,
  /// typed by [contentType]. Needs a session; refresh-and-retry
  /// applies like [post]. Send progress reports through
  /// [onSendProgress].
  Future<Map<String, dynamic>> postRaw(
    String endpoint, {
    required List<int> bytes,
    required String contentType,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
  }) async {
    if (!store.hasSession) {
      throw const BlueskySessionExpiredException();
    }
    await _refreshIfExpiring(cancelToken: cancelToken);
    Future<Response<dynamic>> send() => _send(
      'POST',
      '$blueskyServiceApiBase/$endpoint',
      data: bytes,
      accessJwt: store.session!.accessJwt,
      contentType: contentType,
      onSendProgress: onSendProgress,
      cancelToken: cancelToken,
    );
    try {
      return _jsonMap((await send()).data);
    } on BlueskyException catch (e) {
      if (!_isExpiredTokenError(e)) rethrow;
      await refreshSession(cancelToken: cancelToken);
      return _jsonMap((await send()).data);
    }
  }

  /// The signed-in account's saved custom feeds, in preference
  /// order (pinned flags kept), for the Pools page. Needs a
  /// session: guests have no saved feeds, and the page says so
  /// instead of calling this. A saved feed whose generator no
  /// longer answers still appears (named by its rkey) so tapping
  /// it can try the feed itself.
  Future<List<BlueskyFeedGenerator>> savedFeedGenerators({
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> preferences = await get(
      'app.bsky.actor.getPreferences',
      authenticated: true,
      cancelToken: cancelToken,
    );
    final List<(String, bool)> saved = blueskySavedFeedUris(preferences);
    if (saved.isEmpty) return const [];
    // getFeedGenerators takes at most 25 URIs per call.
    final Map<String, BlueskyFeedGenerator> byUri = {};
    for (int start = 0; start < saved.length; start += 25) {
      final List<(String, bool)> chunk = saved.sublist(
        start,
        start + 25 > saved.length ? saved.length : start + 25,
      );
      final Map<String, dynamic> json = await get(
        'app.bsky.feed.getFeedGenerators',
        queryParameters: {
          'feeds': [for (final (String uri, _) in chunk) uri],
        },
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final Object? feeds = json['feeds'];
      if (feeds is List) {
        for (final Object? feed in feeds) {
          final BlueskyFeedGenerator? generator = blueskyFeedGeneratorFromJson(
            feed,
          );
          if (generator != null) byUri[generator.uri] = generator;
        }
      }
    }
    return [
      for (final (String uri, bool pinned) in saved)
        (byUri[uri] ??
                BlueskyFeedGenerator(
                  uri: uri,
                  displayName: uri.split('/').last,
                ))
            .copyWith(pinned: pinned),
    ];
  }

  /// Popular custom feeds (`app.bsky.unspecced.getPopularFeedGenerators`),
  /// optionally filtered by [query]. Works as guest — this is what
  /// the Pools page shows when there is no session (and what its
  /// search box searches either way).
  Future<({List<BlueskyFeedGenerator> feeds, String? cursor})>
  popularFeedGenerators({
    String? query,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await get(
      'app.bsky.unspecced.getPopularFeedGenerators',
      queryParameters: {
        'limit': 30,
        if (query != null && query.isNotEmpty) 'query': query,
        if (cursor != null) 'cursor': cursor,
      },
      publicFallback: true,
      cancelToken: cancelToken,
    );
    final Object? feeds = json['feeds'];
    return (
      feeds: [
        if (feeds is List)
          for (final Object? feed in feeds)
            if (blueskyFeedGeneratorFromJson(feed) case final generator?)
              generator,
      ],
      cursor: _string(json['cursor']),
    );
  }

  Future<Map<String, dynamic>> _getAuthenticated(
    String endpoint, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    await _refreshIfExpiring(cancelToken: cancelToken);
    try {
      final Response<dynamic> response = await _send(
        'GET',
        '$blueskyServiceApiBase/$endpoint',
        queryParameters: queryParameters,
        accessJwt: store.session!.accessJwt,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    } on BlueskyException catch (e) {
      if (!_isExpiredTokenError(e)) rethrow;
      await refreshSession(cancelToken: cancelToken);
      final Response<dynamic> response = await _send(
        'GET',
        '$blueskyServiceApiBase/$endpoint',
        queryParameters: queryParameters,
        accessJwt: store.session!.accessJwt,
        cancelToken: cancelToken,
      );
      return _jsonMap(response.data);
    }
  }

  /// Proactive refresh when the access JWT expires within a
  /// minute. A non-JWT token (tests) skips this and relies on the
  /// 401-refresh path.
  Future<void> _refreshIfExpiring({CancelToken? cancelToken}) async {
    final BlueskySession? session = store.session;
    if (session == null) return;
    final DateTime? expiry = _jwtExpiry(session.accessJwt);
    if (expiry == null) return;
    if (expiry.isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
      await refreshSession(cancelToken: cancelToken);
    }
  }

  Future<Response<dynamic>> _send(
    String method,
    String url, {
    Map<String, dynamic>? queryParameters,
    Object? data,
    String? accessJwt,
    String? contentType,
    void Function(int sent, int total)? onSendProgress,
    CancelToken? cancelToken,
    bool login = false,
  }) async {
    try {
      return await dio.request<dynamic>(
        url,
        queryParameters: queryParameters,
        data: data,
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        options: Options(
          method: method,
          contentType: contentType,
          // A blob upload on a slow connection needs longer than
          // the default send timeout to leave the device.
          sendTimeout: contentType == null ? null : const Duration(minutes: 5),
          headers: {
            if (accessJwt != null) 'Authorization': 'Bearer $accessJwt',
          },
        ),
      );
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      throw _exceptionFrom(e, login: login);
    }
  }

  BlueskyException _exceptionFrom(DioException e, {bool login = false}) {
    final int? status = e.response?.statusCode;
    String? error;
    String? message;
    final Object? data = e.response?.data;
    if (data is Map) {
      error = _string(data['error']);
      message = _string(data['message']);
    }
    if (login && (status == 400 || status == 401)) {
      return BlueskyException(
        'Bluesky sign-in failed. Check the identifier and use an '
        'app password (Settings → App passwords), not your main '
        'password.',
        statusCode: status,
        error: error,
      );
    }
    if (status == 429) {
      return BlueskyException(
        'Bluesky rate-limited the request (HTTP 429). '
        'Wait a moment and try again.',
        statusCode: status,
        error: error,
      );
    }
    if (status != null) {
      return BlueskyException(
        message == null
            ? 'Bluesky answered with HTTP $status. Try again later.'
            : 'Bluesky: $message',
        statusCode: status,
        error: error,
      );
    }
    return BlueskyException(
      'Could not reach Bluesky: ${e.message ?? e.type.name}. '
      'Check your connection and try again.',
      error: error,
    );
  }

  bool _isExpiredTokenError(BlueskyException e) =>
      e.error == 'ExpiredToken' ||
      (e.statusCode == 401 && e.error != 'AuthFactorTokenRequired');

  bool _isAuthError(BlueskyException e) =>
      e.statusCode == 400 ||
      e.statusCode == 401 ||
      e.statusCode == 403 ||
      e.error == 'ExpiredToken' ||
      e.error == 'InvalidToken';
}

Map<String, dynamic> _jsonMap(Object? data) {
  if (data is Map<String, dynamic>) return data;
  if (data is Map) {
    return data.map((key, value) => MapEntry(key.toString(), value));
  }
  throw const BlueskyException(
    'Bluesky answered with an unexpected response. Try again.',
  );
}

DateTime? _jwtExpiry(String token) {
  final List<String> parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final String payload = utf8.decode(
      base64Url.decode(base64Url.normalize(parts[1])),
    );
    final Object? json = jsonDecode(payload);
    if (json is! Map) return null;
    final Object? exp = json['exp'];
    if (exp is! num) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      (exp * 1000).round(),
      isUtc: true,
    );
  } on Object {
    return null;
  }
}
