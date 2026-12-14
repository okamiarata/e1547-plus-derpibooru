/// SoFurry (sofurry.com) Gallery support.
///
/// SoFurry is an official preset: its AUP contemplates API
/// applications, the official API at `api.sofurry.com` accepts a
/// per-user Personal Access Token (PAT), and OAuth discovery at
/// `developer.sofurry.com` publishes an authorization-code flow
/// with PKCE (`plain`/`S256`). Discovery lists only
/// `client_secret_basic`/`client_secret_post` token-endpoint
/// auth — no public-client `none` — so OAuth is one of three
/// exclusive sign-in modes (PAT, OAuth or Guest): the user may
/// enter their own application's client secret in a masked
/// local field, stored only on this device with the session
/// and never embedded in the app or repo. PAT remains the
/// fallback when no secret is entered.
///
/// Reads use the site's JSON: author gallery / likes / folder
/// through `/api/profile?handle=…&tab=…`, the submission detail
/// through `/s/<id>.data`, and global browse/search through
/// the site's browse/search JSON routes (see
/// `soFurryBrowsePage` in `post/data/sofurry.dart`; the empty
/// query is the global home and plain words are text search,
/// with the PAT/OAuth Bearer sent first when signed in).
/// Adult content is hidden from guests by the site; a PAT/OAuth
/// token is retried as Bearer on a refused read, but whether
/// that unlocks Adult is unverified and never promised.
const String soFurryBaseUrl = 'https://sofurry.com';

/// Ephemeral read-only rating cap (Okami, 2026-12-09):
/// NSFW on `max_rating=20`, NSFW off/clean `max_rating=0`.
/// A query parameter only — never an account setting or
/// blacklist change; the local filter stays as backup.
int soFurryMaxRating({required bool nsfwHidden}) => nsfwHidden ? 0 : 20;

/// The official API base (PAT/OAuth Bearer).
const String soFurryApiBase = 'https://api.sofurry.com';

/// Where a user creates a Personal Access Token.
const String soFurryPatCreateUrl =
    'https://www.sofurry.com/settings/pat-create';

/// Message shown when SoFurry does not answer.
const String soFurryUnavailableHelp =
    'SoFurry did not answer. Check your connection and try again.';

/// Shown when every SoFurry browse/search route fails to
/// answer with a submission list.
const String soFurryBrowseFailedHelp =
    'SoFurry browse/search did not answer. Check your '
    'connection and try again, or open an author with '
    'user:<handle>, their likes with fav:<handle>, a folder '
    'with folder:<handle>/<folder-id>, or one submission '
    'with id:<submission-id>.';

class SoFurryException implements Exception {
  const SoFurryException(this.message, {this.statusCode, this.error});

  final String message;
  final int? statusCode;
  final String? error;

  @override
  String toString() => message;
}

/// Whether [host] (a full URL or a bare hostname) is a SoFurry
/// host. The site also answers on `www.sofurry.com`.
bool isSoFurryHost(String host) => _normalizedHostName(host) == 'sofurry.com';

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

/// The canonical SoFurry URL of a submission.
String soFurryPostUrl(String submissionId) =>
    '$soFurryBaseUrl/s/${Uri.encodeComponent(submissionId)}';

/// The website like toggle the submission page itself calls
/// (HAR evidence 2026-12-10): POST `{}` with the website
/// session cookie and the page's `x-csrf-token`, answering
/// `{"liked":bool,"likes":n}`. Official preset only.
String soFurryLikeUrl(String submissionId) =>
    '$soFurryBaseUrl/api/submission-like/${Uri.encodeComponent(submissionId)}';

/// CSRF token from a SoFurry page's csrf-token meta, or null.
String? soFurryCsrfToken(String html) {
  final RegExpMatch? match = RegExp(
    r'<meta[^>]+name="csrf-token"[^>]+content="([^"]+)"',
  ).firstMatch(html);
  final String? token = match?.group(1)?.trim();
  return token == null || token.isEmpty ? null : token;
}

/// One artist followed on SoFurry itself (§338 HAR
/// 2026-12-14: `/api/followers?handle=<own>&mode=following`
/// answers `{users: [{handle, username, avatarUrl, headline,
/// followerCount, isPrivate}], page, hasNextPage}`; isPrivate
/// is the account's own privacy, not the follow's).
class SoFurryFollow {
  const SoFurryFollow({
    required this.handle,
    this.username,
    this.avatarUrl,
    this.headline,
    this.followerCount,
    this.isPrivateAccount = false,
  });

  final String handle;
  final String? username;
  final String? avatarUrl;
  final String? headline;
  final int? followerCount;
  final bool isPrivateAccount;

  String get displayName =>
      (username == null || username!.isEmpty) ? handle : username!;
}

/// One page of the §338 following list.
({List<SoFurryFollow> users, bool hasNextPage}) soFurryFollowsPage(
  Object? payload,
) {
  if (payload is! Map) return (users: const [], hasNextPage: false);
  final List<SoFurryFollow> users = [];
  final Object? raw = payload['users'];
  if (raw is List) {
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final String? handle = _string(item['handle']);
      if (handle == null) continue;
      final Object? count = item['followerCount'];
      users.add(
        SoFurryFollow(
          handle: handle,
          username: _string(item['username']),
          avatarUrl: _string(item['avatarUrl']),
          headline: _string(item['headline']),
          followerCount: count is num ? count.round() : null,
          isPrivateAccount: item['isPrivate'] == true,
        ),
      );
    }
  }
  return (users: users, hasNextPage: payload['hasNextPage'] == true);
}

/// Parsed follow/unfollow answer (§338 HAR: POST/DELETE
/// `/api/follow` answers `{"success":true,"isFollowing":bool}`),
/// or null when unrecognised / not confirmed.
bool? soFurryFollowResult(Object? payload) {
  if (payload is! Map || payload['success'] != true) return null;
  final Object? following = payload['isFollowing'];
  return following is bool ? following : null;
}

/// Parsed like-toggle answer, or null when unrecognised.
({bool liked, int? likes})? soFurryLikeResult(Object? payload) {
  if (payload is! Map) return null;
  final Object? liked = payload['liked'];
  if (liked is! bool) return null;
  final Object? likes = payload['likes'];
  return (liked: liked, likes: likes is num ? likes.toInt() : null);
}

/// The canonical SoFurry URL of a user's profile.
String soFurryUserUrl(String handle) =>
    '$soFurryBaseUrl/u/${Uri.encodeComponent(handle)}';

/// The canonical SoFurry URL of a user's likes section
/// (`/u/<handle>/likes`, the Favorites surface).
String soFurryLikesUrl(String handle) => '${soFurryUserUrl(handle)}/likes';

/// The canonical SoFurry URL of one author folder, treated in
/// the app as a synthetic pool (Okami, 2026-12-09).
String soFurryFolderUrl(String handle, String folderId) =>
    '${soFurryUserUrl(handle)}/gallery?folder=${Uri.encodeQueryComponent(folderId)}';

/// A parsed SoFurry link: a submission (`/s/<id>`) or a user
/// (`/u/<handle>`).
class SoFurryLink {
  const SoFurryLink({
    required this.kind,
    this.submissionId,
    this.handle,
    this.folderId,
  });

  /// `post`, `user` or `folder`.
  final String kind;
  final String? submissionId;
  final String? handle;
  final String? folderId;

  String get url => switch (kind) {
    'user' => soFurryUserUrl(handle!),
    'folder' => soFurryFolderUrl(handle!, folderId!),
    _ => soFurryPostUrl(submissionId!),
  };
}

bool _isSoFurryHandle(String value) =>
    RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(value);

bool _isSoFurrySubmissionId(String value) =>
    RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value);

/// Parses a SoFurry link into a submission or a user, or `null`
/// when it is not one. Query strings and fragments are ignored.
SoFurryLink? parseSoFurryLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isSoFurryHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.length >= 2 && segments[0] == 's') {
    if (!_isSoFurrySubmissionId(segments[1])) return null;
    return SoFurryLink(kind: 'post', submissionId: segments[1]);
  }
  // `/users/<handle>` is the generic shape other sources
  // use; SoFurry profiles live at `/u/<handle>`. Accept the
  // wrong shape on input so old links resolve, and always
  // canonicalize back to `/u/` (SoFurryLink.url).
  if (segments.length >= 2 && (segments[0] == 'u' || segments[0] == 'users')) {
    if (!_isSoFurryHandle(segments[1])) return null;
    final String? folderId = uri.queryParameters['folder']?.trim();
    if (segments.length >= 3 &&
        segments[2] == 'gallery' &&
        folderId != null &&
        folderId.isNotEmpty &&
        _isSoFurrySubmissionId(folderId)) {
      return SoFurryLink(
        kind: 'folder',
        handle: segments[1],
        folderId: folderId,
      );
    }
    return SoFurryLink(kind: 'user', handle: segments[1]);
  }
  return null;
}

/// The stable e1547 id of a SoFurry submission: FNV-1a hash of
/// the string submission id, masked to a positive 31-bit int
/// (the Bluesky/Yerf pattern). The registry below keeps the
/// mapping back to the submission id.
int soFurryPostId(String submissionId) => _fnv1a31('sofurry/s/$submissionId');

/// The e1547 id of one extra content file of a multi-file
/// submission (index 1..n; index 0 is the parent itself).
int soFurryChildPostId(String submissionId, int index) =>
    _fnv1a31('sofurry/s/$submissionId#$index');

/// The e1547 id of a SoFurry user (hash of the handle).
int soFurryUserId(String handle) =>
    _fnv1a31('sofurry/u/${handle.toLowerCase()}');

int _fnv1a31(String key) {
  int hash = 0x811c9dc5;
  for (int i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

/// What the app knows about one SoFurry post beyond its numeric
/// id: the submission id and which content file it is.
class SoFurryPostRef {
  const SoFurryPostRef({required this.submissionId, this.contentIndex = 0});

  final String submissionId;
  final int contentIndex;
}

final Map<int, SoFurryPostRef> _soFurryPostRefs = {};

/// Records [ref] under its numeric id and returns that id.
int registerSoFurryPostRef(SoFurryPostRef ref) {
  final int id = ref.contentIndex == 0
      ? soFurryPostId(ref.submissionId)
      : soFurryChildPostId(ref.submissionId, ref.contentIndex);
  _soFurryPostRefs[id] = ref;
  return id;
}

/// The ref recorded for [id], or `null` when this run has not
/// seen the submission (or its link) yet.
SoFurryPostRef? soFurryPostRefForId(int id) => _soFurryPostRefs[id];

/// Test seam: forget every registered ref.
void clearSoFurryPostRefs() => _soFurryPostRefs.clear();

/// SoFurry rating value to e1547 rating name: Clean `0` -> `s`,
/// Mature `10` -> `q`, Adult `20` -> `e` (the official upload
/// values; string forms accepted too). Unknown values read as
/// `e` — hidden under the default denylist rather than shown.
String soFurryRatingName(Object? value) {
  if (value is num) {
    return switch (value.round()) {
      0 => 's',
      10 => 'q',
      _ => 'e',
    };
  }
  return switch (value?.toString().trim().toLowerCase()) {
    '0' || 'clean' || 'general' || 'safe' => 's',
    '10' || 'mature' => 'q',
    _ => 'e',
  };
}

/// Whether a submission type/category value is Writing
/// (category `20`, Short Story `21`, Book `22`, and the
/// further story subtype `29` served with category `20`
/// and a word count in browse HAR 2026-12-10).
String _soFurryTypeText(Object? value) {
  if (value is Map) {
    return [
      value['name'],
      value['slug'],
      value['label'],
      value['type'],
      value['category'],
      value['id'],
    ].where((item) => item != null).join(' ').toLowerCase();
  }
  return value?.toString().trim().toLowerCase() ?? '';
}

Set<String> _soFurryTypeTokens(Object? value) =>
    _soFurryTypeText(value).split(RegExp(r'[^a-z0-9]+')).toSet();

bool soFurryIsWriting(Object? type, [Object? category]) {
  bool matches(Object? value) {
    if (value is num) {
      return value == 20 || value == 21 || value == 22 || value == 29;
    }
    final Set<String> tokens = _soFurryTypeTokens(value);
    return tokens.intersection(const {
      '20',
      '21',
      '22',
      '29',
      'writing',
      'story',
      'stories',
      'book',
      'books',
      'poetry',
      'novel',
      'chapter',
      'journal',
      'text',
    }).isNotEmpty;
  }

  return matches(type) || matches(category);
}

/// Whether a submission type/category value is Music
/// (category `40`, Track `41`, Album `42`/`49` in the
/// browse HAR 2026-12-10).
bool soFurryIsMusic(Object? type, [Object? category]) {
  bool matches(Object? value) {
    if (value is num) {
      return value == 40 || value == 41 || value == 42 || value == 49;
    }
    final Set<String> tokens = _soFurryTypeTokens(value);
    return tokens.intersection(const {
      '40',
      '41',
      '42',
      '49',
      'music',
      'audio',
      'track',
      'album',
    }).isNotEmpty;
  }

  return matches(type) || matches(category);
}

/// Whether a submission type/category value is Video
/// (category `50`, type `59` in the browse HAR 2026-12-10).
bool soFurryIsVideo(Object? type, [Object? category]) {
  bool matches(Object? value) {
    if (value is num) return value == 50 || value == 59;
    final Set<String> tokens = _soFurryTypeTokens(value);
    return tokens.intersection(const {
      '50',
      '59',
      'video',
      'animation',
    }).isNotEmpty;
  }

  return matches(type) || matches(category);
}

/// Whether a submission type/category value is Web content
/// (the site's `threedee` and `games` browse categories,
/// Flash/3D viewers): thumbnail + planet sign, browser-only.
bool soFurryIsWeb(Object? type, [Object? category]) {
  bool matches(Object? value) {
    if (value is num) return value == 60 || value == 61;
    final Set<String> tokens = _soFurryTypeTokens(value);
    return tokens.intersection(const {
      '60',
      '61',
      'threedee',
      '3d',
      'game',
      'games',
      'flash',
      'web',
    }).isNotEmpty;
  }

  return matches(type) || matches(category);
}

enum SoFurryQueryKind { home, search, user, likes, folder, post, feed }

class SoFurrySearchQuery {
  const SoFurrySearchQuery({
    required this.kind,
    this.handle,
    this.folderId,
    this.submissionId,
    this.rating,
    this.writingOnly = false,
    this.sortBy = 'latest',
    this.categories = const [],
    this.text = '',
  });

  final SoFurryQueryKind kind;
  final String? handle;
  final String? folderId;
  final String? submissionId;

  /// `s`, `q` or `e`, filtered from each item's rating.
  final String? rating;

  /// `type:writing` — keep only Writing submissions.
  final bool writingOnly;

  /// Browse sort served by the site (HAR 2026-12-10):
  /// `latest`, `popularity`, `relevance`, `views` or
  /// `likes`. Hot (`order:rank`) is `popularity`, never the
  /// follows feed.
  final String sortBy;

  bool get popular => sortBy == 'popularity';

  /// Server-side browse categories (`category:video`,
  /// `category:artwork,photography`): `/browse?sort_by=latest`
  /// filtered by the site, not by loaded pages.
  final List<String> categories;

  /// Plain-word text for [SoFurryQueryKind.search].
  final String text;
}

/// Translates the Gallery tag box to SoFurry reads.
///
/// - empty: global home (browse, newest first)
/// - plain words: global text search
/// - `user:<handle>` / `uploader:` / `artist:`: author gallery
/// - `fav:<handle>` / `likes:<handle>`: that user's likes
///   (`fav:me` is resolved by the client to the signed-in user)
/// - `folder:<handle>/<folder-id>` (or `folder:<folder-id>`
///   together with `user:<handle>`): one folder
/// - `sofurry:feed` / `following:me`: Post Updates, the
///   signed-in feed of followed artists (`/feed.data?
///   tab=submissions`, §338 HAR 2026-12-14)
/// - `id:<submission-id>`: one submission detail
/// - `rating:s|q|e`, `type:writing`: client-side filters
/// - `order:rank`: Hot = browse `sort_by=popularity`
/// - `order:latest|relevance|views|likes`: browse sorts
SoFurrySearchQuery soFurrySearchQuery(String tags) {
  String? handle;
  String? likesHandle;
  String? folderId;
  String? submissionId;
  String? rating;
  bool writingOnly = false;
  String sortBy = 'latest';
  bool feed = false;
  List<String> categories = const [];
  final List<String> words = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    String value() => token.substring(token.indexOf(':') + 1).trim();
    if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      final String name = value().replaceFirst('@', '');
      if (_isSoFurryHandle(name)) handle = name;
    } else if (lower.startsWith('fav:') || lower.startsWith('likes:')) {
      final String name = value().replaceFirst('@', '');
      if (_isSoFurryHandle(name)) likesHandle = name;
    } else if (lower.startsWith('folder:')) {
      final String rest = value();
      final int slash = rest.indexOf('/');
      if (slash > 0) {
        final String owner = rest.substring(0, slash).replaceFirst('@', '');
        if (_isSoFurryHandle(owner)) handle = owner;
        folderId = rest.substring(slash + 1);
      } else {
        folderId = rest;
      }
      if (folderId.isEmpty) folderId = null;
    } else if (lower == 'sofurry:feed' ||
        lower == 'sofurry:following' ||
        lower == 'following:me') {
      feed = true;
    } else if (lower.startsWith('id:')) {
      final String id = value();
      if (_isSoFurrySubmissionId(id)) submissionId = id;
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:q') {
      rating = 'q';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (lower.startsWith('category:')) {
      categories = lower
          .substring('category:'.length)
          .split(',')
          .where((c) => c.isNotEmpty)
          .toList();
    } else if (lower == 'type:writing' ||
        lower == 'type:story' ||
        lower == 'type:reading') {
      writingOnly = true;
      categories = const ['writing'];
    } else if (lower == 'type:image') {
      categories = const ['artwork', 'photography'];
    } else if (lower == 'type:video') {
      categories = const ['video'];
    } else if (lower == 'type:music' || lower == 'type:audio') {
      categories = const ['music'];
    } else if (lower == 'type:web') {
      categories = const ['threedee', 'games'];
    } else if (lower == 'order:rank' ||
        lower == 'order:popular' ||
        lower == 'order:popularity' ||
        lower == 'order:score') {
      sortBy = 'popularity';
    } else if (lower == 'order:latest' || lower == 'order:new') {
      sortBy = 'latest';
    } else if (lower == 'order:relevance' ||
        lower == 'order:relevancy' ||
        lower == 'order:relevant') {
      sortBy = 'relevance';
    } else if (lower == 'order:views' || lower == 'order:view') {
      sortBy = 'views';
    } else if (lower == 'order:likes' || lower == 'order:like') {
      sortBy = 'likes';
    } else if (lower.startsWith('order:')) {
      // Other orderings are not offered; lists are newest-first.
    } else if (!lower.contains(':')) {
      words.add(token);
    }
  }

  if (feed) {
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.feed,
      rating: rating,
      writingOnly: writingOnly,
      categories: categories,
    );
  }
  if (submissionId != null) {
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.post,
      submissionId: submissionId,
      rating: rating,
      writingOnly: writingOnly,
      categories: categories,
    );
  }
  if (folderId != null) {
    if (handle == null) {
      throw const SoFurryException(
        'A SoFurry folder needs its owner: search '
        'folder:<handle>/<folder-id>.',
      );
    }
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.folder,
      handle: handle,
      folderId: folderId,
      rating: rating,
      writingOnly: writingOnly,
      categories: categories,
    );
  }
  if (likesHandle != null) {
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.likes,
      handle: likesHandle,
      rating: rating,
      writingOnly: writingOnly,
      categories: categories,
    );
  }
  if (handle != null) {
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.user,
      handle: handle,
      rating: rating,
      writingOnly: writingOnly,
      categories: categories,
    );
  }
  if (words.isNotEmpty) {
    return SoFurrySearchQuery(
      kind: SoFurryQueryKind.search,
      rating: rating,
      writingOnly: writingOnly,
      sortBy: sortBy,
      categories: categories,
      text: words.join(' '),
    );
  }
  return SoFurrySearchQuery(
    kind: SoFurryQueryKind.home,
    rating: rating,
    writingOnly: writingOnly,
    sortBy: sortBy,
    categories: categories,
  );
}

/// Identity-headers keys holding the SoFurry sign-in (PAT or
/// OAuth). Per-identity config, never sent as HTTP headers of
/// their own: `createDefaultDio` strips them; only explicit
/// SoFurry calls send the token as a Bearer header they set.
const String soFurryUsernameHeader = 'X-SoFurry-Username';
const String soFurryPatHeader = 'X-SoFurry-PAT';
const String soFurryAccessTokenHeader = 'X-SoFurry-Access-Token';
const String soFurryRefreshTokenHeader = 'X-SoFurry-Refresh-Token';
const String soFurryExpiresAtHeader = 'X-SoFurry-Expires-At';
const String soFurryScopeHeader = 'X-SoFurry-Scope';
const String soFurryAuthMethodHeader = 'X-SoFurry-Auth-Method';
const String soFurryClientSecretHeader = 'X-SoFurry-Client-Secret';
const String soFurryWebsiteCookieHeader = 'X-SoFurry-Website-Cookie';
const String soFurryWebsiteUsernameHeader = 'X-SoFurry-Website-Username';

const List<String> soFurrySessionHeaders = [
  soFurryUsernameHeader,
  soFurryPatHeader,
  soFurryAccessTokenHeader,
  soFurryRefreshTokenHeader,
  soFurryExpiresAtHeader,
  soFurryScopeHeader,
  soFurryAuthMethodHeader,
  soFurryClientSecretHeader,
];

/// One SoFurry sign-in: exactly one mode — a PAT the user
/// created in their own account settings, or OAuth tokens
/// from the PKCE flow plus the user's own locally entered
/// client secret. Modes never mix credentials.
class SoFurrySession {
  const SoFurrySession({
    required this.username,
    required this.method,
    this.pat,
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.scopes = const [],
    this.clientSecret,
  });

  final String username;

  /// `pat` or `oauth`.
  final String method;
  final String? pat;
  final String? accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;
  final List<String> scopes;

  /// The user's own OAuth client secret, entered locally and
  /// stored only on this device. OAuth mode only; never sent
  /// as an ordinary HTTP header and never logged.
  final String? clientSecret;

  /// The Bearer credential for explicit SoFurry API calls.
  String? get bearerToken => pat ?? accessToken;

  bool get accessTokenExpired =>
      expiresAt != null &&
      DateTime.now().isAfter(expiresAt!.subtract(const Duration(seconds: 60)));

  SoFurrySession copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    List<String>? scopes,
    String? clientSecret,
  }) => SoFurrySession(
    username: username,
    method: method,
    pat: pat,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    scopes: scopes ?? this.scopes,
    clientSecret: clientSecret ?? this.clientSecret,
  );

  Map<String, String> toHeaders() => {
    soFurryUsernameHeader: username,
    soFurryAuthMethodHeader: method,
    if (pat != null) soFurryPatHeader: pat!,
    if (accessToken != null) soFurryAccessTokenHeader: accessToken!,
    if (refreshToken != null) soFurryRefreshTokenHeader: refreshToken!,
    if (expiresAt != null)
      soFurryExpiresAtHeader: expiresAt!.toUtc().toIso8601String(),
    if (scopes.isNotEmpty) soFurryScopeHeader: scopes.join(' '),
    if (method == 'oauth' && clientSecret != null)
      soFurryClientSecretHeader: clientSecret!,
  };
}

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// The stored sign-in in [headers], or `null` for guest.
SoFurrySession? soFurrySessionFromHeaders(Map<String, String>? headers) {
  if (headers == null) return null;
  final String? username = _string(headers[soFurryUsernameHeader]);
  final String? pat = _string(headers[soFurryPatHeader]);
  final String? accessToken = _string(headers[soFurryAccessTokenHeader]);
  if (username == null || (pat == null && accessToken == null)) return null;
  return SoFurrySession(
    username: username,
    method:
        _string(headers[soFurryAuthMethodHeader]) ??
        (pat != null ? 'pat' : 'oauth'),
    pat: pat,
    accessToken: accessToken,
    refreshToken: _string(headers[soFurryRefreshTokenHeader]),
    expiresAt: DateTime.tryParse(headers[soFurryExpiresAtHeader] ?? ''),
    scopes: (headers[soFurryScopeHeader] ?? '')
        .split(RegExp(r'\s+'))
        .where((scope) => scope.isNotEmpty)
        .toList(),
    clientSecret: _string(headers[soFurryClientSecretHeader]),
  );
}

/// Whether [headers] hold a SoFurry sign-in (PAT or OAuth).
bool hasSoFurrySession(Map<String, String>? headers) =>
    soFurrySessionFromHeaders(headers) != null;

/// A copy of [headers] with every SoFurry session key removed.
Map<String, String> clearSoFurrySessionHeaders(Map<String, String>? headers) {
  final Map<String, String> result = Map.of(headers ?? const {});
  for (final String key in soFurrySessionHeaders) {
    result.remove(key);
  }
  return result;
}

/// The mutable sign-in state shared by every client of one
/// identity, persisting through [onHeadersChanged] silently
/// (the Bluesky/DeviantArt contract).
class SoFurrySessionStore {
  SoFurrySessionStore({Map<String, String>? headers, this.onHeadersChanged})
    : _headers = Map.of(headers ?? const {}),
      _session = soFurrySessionFromHeaders(headers),
      _clientSecret = _string(headers?[soFurryClientSecretHeader]);

  final void Function(Map<String, String> headers)? onHeadersChanged;

  Map<String, String> _headers;
  SoFurrySession? _session;
  String? _clientSecret;

  SoFurrySession? get session => _session;
  bool get hasSession => _session != null;
  Map<String, String> get headers => Map.of(_headers);

  Future<SoFurrySession>? refreshing;

  /// The locally entered OAuth client secret, if any. Kept
  /// apart from the session so an OAuth exchange can use it
  /// before a session exists; cleared with the session.
  String? get clientSecret => _session?.clientSecret ?? _clientSecret;

  void setClientSecret(String? secret) {
    _clientSecret = _string(secret);
  }

  void update(SoFurrySession session) {
    // Modes never mix: a PAT session carries no client secret,
    // an OAuth session carries only its own entered secret.
    final SoFurrySession stored = session.method == 'oauth'
        ? session.copyWith(clientSecret: session.clientSecret ?? _clientSecret)
        : SoFurrySession(
            username: session.username,
            method: session.method,
            pat: session.pat,
          );
    _session = stored;
    _clientSecret = stored.clientSecret;
    _headers = {...clearSoFurrySessionHeaders(_headers), ...stored.toHeaders()};
    onHeadersChanged?.call(Map.of(_headers));
  }

  void clear() {
    _session = null;
    _clientSecret = null;
    _headers = clearSoFurrySessionHeaders(_headers);
    onHeadersChanged?.call(Map.of(_headers));
  }
}

/// Optional website-session complement (cookie captured
/// manually in the WebView). It never replaces PAT/OAuth:
/// Bearer goes only to api.sofurry.com, this cookie only to
/// sofurry.com/www, and never both in one request.
String? soFurryWebsiteCookie(Map<String, String>? headers) {
  if (headers == null) return null;
  final String? stored = _string(headers[soFurryWebsiteCookieHeader]);
  if (stored != null) return stored;
  // CookieCapturePage stores into the Cookie header.
  return _string(headers['cookie'] ?? headers['Cookie']);
}

bool hasSoFurryWebsiteSession(Map<String, String>? headers) {
  final String? cookie = soFurryWebsiteCookie(headers);
  if (cookie == null) return false;
  return cookie.split(';').any((pair) {
    final int split = pair.indexOf('=');
    if (split <= 0) return false;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    return value.isNotEmpty &&
        !name.startsWith('cf_') &&
        !name.startsWith('_ga') &&
        RegExp(r'session|auth|token|remember|login|sid|user').hasMatch(name);
  });
}

/// Account the website session was captured for, when known.
String? soFurryWebsiteUsername(Map<String, String>? headers) =>
    _string(headers?[soFurryWebsiteUsernameHeader]);

bool soFurryWebsiteAccountMatches(
  Map<String, String>? headers,
  String? expected,
) {
  final String? captured = soFurryWebsiteUsername(headers);
  if (captured == null || expected == null || expected.isEmpty) return true;
  return captured.toLowerCase() == expected.toLowerCase();
}

/// Auth matrix: which credential may go to [uri].
({bool bearer, bool cookie}) soFurryAuthForUri(Uri uri) {
  final String host = uri.host.toLowerCase();
  return (
    bearer: host == 'api.sofurry.com',
    cookie: host == 'sofurry.com' || host == 'www.sofurry.com',
  );
}
