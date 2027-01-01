/// Weasyl submission parsing (§240): official API JSON to
/// [Post]. Ratings general/moderate/mature/explicit map to
/// s/q/q/e for the local NSFW switch; tags/title/description
/// ride along so the hard prohibited-content rule sees them
/// before anything paints.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

final _logger = Logger('Weasyl');

int _int(Object? value) =>
    value is num ? value.round() : int.tryParse('${value ?? ''}') ?? 0;

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (item is Map) _map(item),
];

String _tag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

/// First media URL under [keys] of a tidy `media` map
/// (`submission`, `thumbnail`, `cover`, … each a list of
/// `{url}`), defensive about shape.
String? _mediaUrl(Map<String, dynamic> media, List<String> keys) {
  for (final String key in keys) {
    for (final Map<String, dynamic> item in _maps(media[key])) {
      final String? url = _string(item['url']);
      if (url != null) {
        return url.startsWith('http') ? url : '$weasylBaseUrl$url';
      }
    }
    final String? direct = _string(media[key]);
    if (direct != null) {
      return direct.startsWith('http') ? direct : '$weasylBaseUrl$direct';
    }
  }
  return null;
}

Rating weasylRating(Object? raw) => switch ('$raw'.toLowerCase()) {
  'explicit' => Rating.e,
  'mature' || 'moderate' => Rating.q,
  _ => Rating.s,
};

String _extOf(String? url, String subtype) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot >= 0) {
    final String ext = path.substring(dot + 1);
    if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return ext;
  }
  return switch (subtype.toLowerCase()) {
    'literary' => 'txt',
    'multimedia' => 'mp4',
    _ => 'jpg',
  };
}

/// One API submission as a [Post], or null when unusable.
Post? weasylPostFromSubmission(Map<String, dynamic> submission) {
  final int id = _int(submission['submitid']);
  if (id <= 0) return null;
  final Map<String, dynamic> media = _map(submission['media']);
  final String? file = _mediaUrl(media, ['submission']);
  final String? cover = _mediaUrl(media, ['cover', 'thumbnail']);
  final String? thumbnail = _mediaUrl(media, ['thumbnail', 'cover']);
  final String subtype = _string(submission['subtype']) ?? '';
  final String title = _string(submission['title']) ?? '';
  final String description =
      _string(submission['description']) ??
      _string(submission['content']) ??
      '';
  final List<String> tags = [
    for (final Object? tag in (submission['tags'] as List? ?? const []))
      if (_tag('$tag').isNotEmpty) _tag('$tag'),
    if (subtype.isNotEmpty) _tag(subtype),
    if (_string(submission['rating']) != null)
      _tag(submission['rating'] as String),
  ].toSet().toList();
  final DateTime posted =
      DateTime.tryParse(_string(submission['posted_at']) ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);
  return Post(
    id: id,
    file: file ?? cover ?? thumbnail,
    sample: cover ?? file ?? thumbnail,
    preview: thumbnail ?? cover ?? file,
    width: 400,
    height: 400,
    ext: _extOf(file, subtype),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: 0,
    uploaderName:
        _string(submission['owner_login']) ?? _string(submission['owner']),
    createdAt: posted,
    updatedAt: posted,
    score: _int(submission['views']),
    vote: null,
    isDeleted: false,
    rating: weasylRating(submission['rating']),
    favCount: _int(submission['favorites']),
    isFavorited: false,
    commentCount: _int(submission['comments']),
    description: [
      if (title.isNotEmpty) title,
      if (description.isNotEmpty) description,
    ].join('\n\n'),
    sources: [_string(submission['link']) ?? weasylPostUrl(id)],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

List<Post> _posts(Object? data) => [
  for (final Map<String, dynamic> submission in _maps(data))
    if (weasylPostFromSubmission(submission) != null)
      weasylPostFromSubmission(submission)!,
];

/// Frontpage (newest public submissions). The API has no
/// older-page cursor here, so this is one page of up to 100.
Future<List<Post>> weasylFrontpage(
  Dio dio, {
  String? apiKey,
  int count = 100,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/submissions/frontpage',
    query: {'count': count.clamp(1, 100)},
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  return _posts(data);
}

typedef WeasylGalleryPage = ({List<Post> posts, int? nextId});

/// One page of [username]'s gallery; [nextId] pages older.
Future<WeasylGalleryPage> weasylGallery(
  Dio dio,
  String username, {
  String? apiKey,
  int? nextId,
  int count = 100,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/users/${Uri.encodeComponent(username)}/gallery',
    query: {'count': count.clamp(1, 100), if (nextId != null) 'nextid': nextId},
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> map = _map(data);
  return (
    posts: _posts(map['submissions']),
    nextId: _int(map['nextid']) > 0 ? _int(map['nextid']) : null,
  );
}

/// Detail of one submission.
Future<Post> weasylSubmission(
  Dio dio,
  int id, {
  String? apiKey,
  CancelToken? cancelToken,
  int rateLimitRetries = 2,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/submissions/$id/view',
    apiKey: apiKey,
    cancelToken: cancelToken,
    rateLimitRetries: rateLimitRetries,
  );
  final Post? post = weasylPostFromSubmission(_map(data));
  if (post == null) {
    throw const WeasylException(
      'That Weasyl submission is unavailable (deleted, '
      'hidden or not public).',
    );
  }
  return post;
}

/// Favorite/unfavorite with the user's own API key.
Future<void> weasylSetFavorite(
  Dio dio,
  int id, {
  required bool favorite,
  required String? apiKey,
  CancelToken? cancelToken,
}) async {
  if (apiKey == null || apiKey.trim().isEmpty) {
    throw const WeasylException(
      'Weasyl favorites need your own API key: add it in '
      'Edit account (weasyl.com/control/apikeys).',
    );
  }
  await weasylApi(
    dio,
    '/api/submissions/$id/${favorite ? 'favorite' : 'unfavorite'}',
    apiKey: apiKey,
    post: true,
    cancelToken: cancelToken,
  );
}

/// Post a Weasyl link points at, for shared link paths.
/// Null when not a Weasyl post link or hard-prohibited.
Future<Post?> fetchWeasylPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final WeasylLink? parsed = parseWeasylLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final Post post = await weasylSubmission(
    dio,
    parsed.postId!,
    cancelToken: cancelToken,
  );
  if (postIsProhibited(host: weasylBaseUrl, post: post)) return null;
  return post;
}

/// §257: Weasyl web search (`/search?q=&find=submit`,
/// weasyl.com/help/searching). The official API has no
/// search endpoint, but the site search does: read its
/// public HTML as guest (no cookies; the API key does not
/// authenticate HTML, so guest rating limits of the site
/// apply), parse submission ids + the `nextid` cursor, and
/// enrich every id through the official API so tags/rating
/// are known before anything paints.
({List<int> ids, int? nextId}) weasylSearchHtml(String html) {
  final List<int> ids = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(
    r'/(?:submission|view)/(\d+)|/~[^/"]+/submissions?/(\d+)',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? match.group(2) ?? '');
    if (id != null && seen.add(id)) ids.add(id);
  }
  // §1229: the cursor is the pagination «Next (…)» anchor
  // itself, never any nextid href on the page — the SFW
  // toggle link at the top also carries &nextid= on every
  // page (gallery-dl #6113), so taking the last href read
  // a stale/wrong cursor and scroll repeated or stopped.
  // No Next anchor is the honest end of the walk.
  int? nextId;
  for (final RegExpMatch match in RegExp(
    r'<a[^>]+href="([^"]+)"[^>]*>\s*Next\b',
    caseSensitive: false,
  ).allMatches(html)) {
    final String href = match.group(1)!.replaceAll('&amp;', '&');
    final RegExpMatch? cursor = RegExp(r'[?&]nextid=(\d+)').firstMatch(href);
    if (cursor != null) nextId = int.tryParse(cursor.group(1)!);
  }
  return (ids: ids, nextId: nextId);
}

typedef WeasylSearchPage = ({List<Post> posts, int? nextId});

/// §1229 enrich page ids through the official API with
/// bounded concurrency, order preserved; a deleted or
/// unavailable submission never breaks the page. Sequential
/// enrichment made every scroll page wait on ~60 round
/// trips one by one.
Future<List<Post>> weasylEnrichIds(
  Dio dio,
  List<int> ids, {
  String? apiKey,
  CancelToken? cancelToken,
  bool favorited = false,
}) async {
  final List<Post?> slots = List<Post?>.filled(ids.length, null);
  // §1295 + log 2026-12-31 12:25 CST amendment: web
  // search itself answered (ids=63, posts=63 three
  // pages); the 429 burst was enrichment — 51 API 429s
  // in under a second, page collapsing to posts=12.
  // Batches of 3, no per-call 429 retry, and the first
  // rate-limited batch stops launching further batches:
  // partial posts already enriched paint instead of
  // hammering the remaining ids while limited.
  for (int start = 0; start < ids.length; start += 3) {
    final int end = start + 3 > ids.length ? ids.length : start + 3;
    bool rateLimited = false;
    await Future.wait([
      for (int i = start; i < end; i++)
        () async {
          try {
            final Post post = await weasylSubmission(
              dio,
              ids[i],
              apiKey: apiKey,
              cancelToken: cancelToken,
              rateLimitRetries: 0,
            );
            slots[i] = favorited ? post.copyWith(isFavorited: true) : post;
          } on WeasylException catch (error) {
            if (error.status == 429) rateLimited = true;
            slots[i] = null;
          }
        }(),
    ]);
    if (rateLimited) {
      _logger.info(
        'Weasyl leg=enrich outcome=rate-limited '
        'ids=${ids.length} '
        'posts=${slots.where((post) => post != null).length} '
        'remaining=${ids.length - end}',
      );
      break;
    }
  }
  return [
    for (final Post? post in slots)
      if (post != null) post,
  ];
}

Future<WeasylSearchPage> weasylWebSearch(
  Dio dio,
  String terms, {
  int? nextId,
  String? apiKey,
  CancelToken? cancelToken,
  Future<void> Function(Duration)? rateLimitWait,
  DateTime Function()? rateLimitNow,
}) async {
  // §1295: same shared cooldown/retry as the API leg.
  // Log amendment: this leg answered ids=63; enrichment
  // tripped the limit, so the next search page must
  // respect the shared cooldown instead of adding to it.
  await weasylRateLimitGate(wait: rateLimitWait, now: rateLimitNow);
  Future<Response<Object?>> call() => dio.request<Object?>(
    '$weasylBaseUrl/search',
    queryParameters: {
      'q': terms,
      'find': 'submit',
      if (nextId != null) 'nextid': nextId,
    },
    options: Options(
      method: 'GET',
      headers: const {'Accept': 'text/html'},
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
    ),
    cancelToken: cancelToken,
  );
  Response<Object?> response = await call();
  for (int attempt = 0; response.statusCode == 429 && attempt < 2; attempt++) {
    final int seconds = weasylNoteRateLimited(
      response.headers.map,
      attempt,
      now: rateLimitNow,
    );
    if (seconds > 10) break;
    _logger.info(
      'Weasyl leg=search outcome=rate-limited status=429 '
      'wait=$seconds attempt=$attempt',
    );
    await (rateLimitWait ?? Future<void>.delayed)(Duration(seconds: seconds));
    if (cancelToken?.isCancelled ?? false) break;
    response = await call();
  }
  // Shared cooldown expires on its own (§1295 log).
  final int status = response.statusCode ?? 0;
  if (status == 429) {
    throw const WeasylException(
      'Weasyl is rate-limiting search (429). Wait a few '
      'seconds and try again.',
      status: 429,
    );
  }
  if (status != 200) {
    throw WeasylException(
      'Weasyl search could not answer ($status). Browse the '
      'frontpage or an artist with user:<name> instead.',
      status: status,
    );
  }
  final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(
    '${response.data ?? ''}',
  );
  final List<Post> posts = await weasylEnrichIds(
    dio,
    parsed.ids,
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  _logger.info(
    'Weasyl leg=scroll outcome=ok search=true '
    'ids=${parsed.ids.length} posts=${posts.length} '
    'hasNext=${parsed.nextId != null}',
  );
  return (posts: posts, nextId: parsed.nextId);
}

/// §330 the Follow form a Weasyl profile page itself offers
/// (HAR 2026-12-14): `POST /followuser` with `userid` +
/// `action` = `follow` (button "Follow") or `unfollow`
/// (button "Following"). Scraped, never constructed.
({int userId, bool following})? weasylFollowForm(String html) {
  final RegExpMatch? form = RegExp(
    r'<form[^>]+action="/followuser"[^>]*>(.*?)</form>',
    dotAll: true,
  ).firstMatch(html);
  if (form == null) return null;
  final String body = form.group(1)!;
  String? input(String name) => RegExp(
    '<input[^>]+name="$name"[^>]*value="([^"]*)"',
  ).firstMatch(body)?.group(1);
  final int? userId = int.tryParse(input('userid') ?? '');
  final String? action = input('action');
  if (userId == null || (action != 'follow' && action != 'unfollow')) {
    return null;
  }
  return (userId: userId, following: action == 'unfollow');
}

/// §330 one artist on a Weasyl following list
/// (`/following/<user>`, linked from the profile in HAR
/// 2026-12-14; page structure parsed generically from user
/// links + avatars, honest empty/error if it differs).
class WeasylFollow {
  const WeasylFollow({required this.username, this.avatarUrl});
  final String username;
  final String? avatarUrl;
}

List<WeasylFollow> weasylFollowingHtml(String html, {String? exclude}) {
  final List<WeasylFollow> follows = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'<a[^>]+href="/~([^/"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final String username = Uri.decodeComponent(match.group(1)!);
    if (username.isEmpty ||
        username == exclude ||
        !seen.add(username.toLowerCase())) {
      continue;
    }
    final String inner = match.group(2)!;
    final String? avatar = RegExp(
      r'<img[^>]+src="([^"]+)"',
    ).firstMatch(inner)?.group(1);
    follows.add(
      WeasylFollow(
        username: username,
        avatarUrl: avatar == null
            ? null
            : avatar.startsWith('http')
            ? avatar
            : '$weasylBaseUrl$avatar',
      ),
    );
  }
  return follows;
}

/// §330 favorites page ids (`/favorites/<user>`, HAR
/// 2026-12-14): submission ids from the thumbnail grid,
/// enriched through the API by the caller like web search.
List<int> weasylFavoritesHtml(String html) => weasylSearchHtml(html).ids;

/// §1228 (Okami 2026-12-30 15:49 CST, PC build
/// §1190–§1221): «weasyl no muestra favoritos» — Favorites
/// painted No posts. The stored identity username is the
/// display name «Okami Arata» (with a space, §1142), so
/// `fav:$username` tokenised to fav:Okami + word Arata and
/// read another (empty) user's favorites page. The real
/// login is the one the signed-in navigation itself links
/// (`/favorites/<login>` / `/following/<login>`), never a
/// guess from the display name.
String? weasylOwnLoginFromHtml(String html) {
  for (final RegExpMatch match in RegExp(
    r'href="(?:https?://(?:www\.)?weasyl\.com)?/(?:favorites|following)/([^/"?#]+)',
  ).allMatches(html)) {
    final String login = Uri.decodeComponent(match.group(1)!).trim();
    if (login.isNotEmpty && !login.contains(RegExp(r'\s'))) {
      return login;
    }
  }
  return null;
}

/// §1195 (Okami 2026-12-30 12:15 CST, PC build
/// §1162–§1189): «No cargan los favoritos de weasyl» —
/// Favorites showed Failed to load posts. The favorites
/// HTML leg existed (§330, only reachable as
/// `user:fav:<name>`), but `favorites()` had no Weasyl
/// branch, so the Favorites screen fell through to the
/// generic e621 `/favorites.json` route on weasyl.com,
/// and a plain `fav:<name>` search threw «no favorites
/// list in its official API». A favorites page is usable
/// only as itself: submission ids, or an honest empty
/// favorites page — never a login form or bot wall.
bool weasylFavoritesHtmlUsable(String html) {
  final String lower = html.toLowerCase();
  if (html.trim().isEmpty ||
      lower.contains('just a moment') ||
      lower.contains('verify you are human') ||
      lower.contains('type="password"') ||
      lower.contains("type='password'")) {
    return false;
  }
  if (weasylFavoritesHtml(html).isNotEmpty) return true;
  // Honest empty: the favorites page itself, no login nav.
  // §1228: Weasyl's guest nav says «Sign in», not «Log in» —
  // a guest-filtered empty page passed as honest empty and
  // Favorites painted No posts without the hidden leg.
  return lower.contains('favorite') &&
      !lower.contains('/signin') &&
      !lower.contains('sign in') &&
      !lower.contains('log in') &&
      !lower.contains('register');
}

/// §1290 (Okami 2026-12-31 11:50 CST, PC build
/// §1276–§1285): «Sigue sin cargar los favoritos en
/// weasyl» — skeleton. The hidden leg seeded the full
/// saved jar incl. cf_clearance minted at sign-in,
/// which §1285 proved answers a fresh bot check in
/// the hidden window (Sheezy/Tumblr twin, never swept
/// here); seed without transport, session + storage
/// intact, navigation mints its own clearance.
/// §1319 (Okami 2026-12-31 18:07 CST, PC build
/// §1300–§1309 log: Dio home 403, hidden unusable
/// 403 seeded=1 storage=0, runner failed-timeout
/// 30 s twice, while SessionDetect ready
/// pageProof=true with WZL+cf_clearance): stripped-
/// only seeding never retried — the §1286 Tumblr
/// twin §1305 Sheezy/§1311 MyGallery swept, Weasyl
/// left behind. If the headless window cannot mint
/// a fresh clearance, stripped-only dies on the
/// interstitial. Session/storage-only first (§1290
/// intact), one full-jar retry only when transport
/// cookies were stripped. Sheezy leg of the same
/// log (hidden failed-timeout 30 s) is the old
/// build without §1316 caps/HAR _data leg, already
/// local; nothing new to sweep there.
List<Map<String, String>> weasylHiddenSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  return [stripped, if (full.length != stripped.length) full];
}

/// §1319: caller cap covers desktop readiness
/// (~30 s) + challenge poll, per attempt, so an
/// attempt is never abandoned in the serial hidden
/// queue before it can answer (§1306/§1316 class).
const Duration weasylHiddenTimeout = Duration(seconds: 50);

/// §1195 read a Weasyl page in the hidden web session
/// seeded with the saved cookies + Web Storage, own host
/// only. Null when no reader or the page is a wall/login.
Future<String?> weasylHiddenDocument(
  String url, {
  Map<String, String>? identityHeaders,
  bool Function(String html)? usable,
  Duration timeout = weasylHiddenTimeout,
}) async {
  if (!isWeasylHost(Uri.tryParse(url)?.host ?? '')) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final Map<String, String> seedStorage = customHostWebStorageRawEntries(
    identityHeaders,
  );
  final List<Map<String, String>> attempts = weasylHiddenSeedAttempts(
    identityHeaders,
  );
  for (int attempt = 0; attempt < attempts.length; attempt++) {
    final Map<String, String> seedCookies = attempts[attempt];
    try {
      // §1258 (Okami 2026-12-30 19:29 CST, PC build
      // §1222–§1250): «Mis favoritos de weasyl no cargan» —
      // skeleton forever. The hidden leg §1228 added behind
      // an empty Dio page had no total bound (serial queue +
      // navigation + challenge poll), so Favorites never
      // reached results, honest empty or error. Bound it
      // like FurAffinity §1251; timeout is unusable, never
      // a deleted session.
      final String document = await reader(
        host: weasylBaseUrl,
        url: url,
        seedCookies: seedCookies,
        seedWebStorage: seedStorage,
      ).timeout(timeout);
      final String lower = document.toLowerCase();
      final bool wall =
          document.trim().isEmpty ||
          lower.contains('just a moment') ||
          lower.contains('verify you are human') ||
          lower.contains('type="password"') ||
          lower.contains("type='password'");
      if (!wall && (usable == null || usable(document))) {
        _logger.info(
          'Weasyl leg=hidden outcome=ok attempt=$attempt '
          'seeded=${seedCookies.length} '
          'storage=${seedStorage.length}',
        );
        return document;
      }
      _logger.info(
        'Weasyl leg=hidden outcome=unusable attempt=$attempt '
        'seeded=${seedCookies.length} '
        'storage=${seedStorage.length}',
      );
    } on Object {
      _logger.info(
        'Weasyl leg=hidden outcome=error attempt=$attempt '
        'seeded=${seedCookies.length} '
        'storage=${seedStorage.length}',
      );
    }
  }
  return null;
}

/// §1273 enmienda (Okami 2026-12-31 09:04 CST):
/// «Recuerda que asi son los favoritos de weasyl» —
/// `https://www.weasyl.com/favorites/<login>`, con el
/// login real resuelto de la nav firmada (§1228), nunca
/// el nombre visible ni la cuenta hardcodeada.
String weasylFavoritesUrl(String username, {int? nextId}) =>
    '$weasylBaseUrl/favorites/${Uri.encodeComponent(username)}'
    '${nextId != null ? '?nextid=$nextId' : ''}';

/// §1195 one page of [username]'s favorites: Dio HTML
/// first (the saved website cookie rides only to
/// weasyl.com, §330), and when Dio answers a wall/login
/// page or an error status, the same page in the hidden
/// web session seeded with the saved cookies + Web
/// Storage (§1181 shape — a cookie-only seeded leg can
/// still run guest on PC). Ids enrich through the
/// official API like web search; a deleted/unavailable
/// favorite never breaks the page. The saved session is
/// never deleted on failure.
Future<WeasylSearchPage> weasylFavorites(
  Dio dio,
  String username, {
  int? nextId,
  String? apiKey,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  final String url = weasylFavoritesUrl(username, nextId: nextId);
  String? html;
  int status = 0;
  try {
    final Response<Object?> response = await dio.request<Object?>(
      url,
      options: Options(
        method: 'GET',
        headers: const {'Accept': 'text/html'},
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
        // §1290: bounded Dio leg, skeleton never runs forever.
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
      cancelToken: cancelToken,
    );
    status = response.statusCode ?? 0;
    final String body = '${response.data ?? ''}';
    if (status == 200 && weasylFavoritesHtmlUsable(body)) {
      html = body;
    }
    _logger.info(
      'Weasyl leg=dio outcome=${html != null ? 'ok' : 'unusable'} '
      'status=$status fav=true ids=${weasylFavoritesHtml(body).length}',
    );
  } on DioException catch (error) {
    if (CancelToken.isCancel(error)) rethrow;
    status = error.response?.statusCode ?? 0;
    _logger.info('Weasyl leg=dio outcome=error status=$status fav=true');
  }
  // §1228: an empty Dio page with a saved session is not
  // honest empty yet — guest rating filtering can empty it
  // while the seeded page carries the favorites.
  // §1273 (Okami 2026-12-31 09:01 CST, PC build
  // §1251–§1265): «weasyl sigue sin tener favoritos» —
  // No posts. The §1258 signed-in-empty shortcut skipped
  // the seeded leg whenever the Dio page carried own
  // nav/sign-out, but a signed-in page can still be
  // rating-filtered empty (SFW toggle state rides the
  // seeded cookies, not the Dio leg), so it painted
  // false No posts. Empty + session always tries the
  // hidden leg, bounded 40 s by §1258; only its empty
  // answer is honest empty.
  final bool dioEmptyWithSession =
      html != null &&
      weasylFavoritesHtml(html).isEmpty &&
      hasWeasylSession(identityHeaders);
  if (html == null || dioEmptyWithSession) {
    final WebsiteDocumentReader? reader = websiteDocumentReader;
    final Map<String, String> seed = hiddenSeedCookiesWithoutTransport(
      identityHeaders,
    );
    final Map<String, String> storage = customHostWebStorageRawEntries(
      identityHeaders,
    );
    final String? hidden = await weasylHiddenDocument(
      url,
      identityHeaders: identityHeaders,
      usable: weasylFavoritesHtmlUsable,
    );
    _logger.info(
      'Weasyl leg=hidden '
      'outcome=${hidden != null
          ? 'ok'
          : reader == null
          ? 'no-reader'
          : 'unusable'} '
      'status=$status fav=true seeded=${seed.length} '
      'storage=${storage.length} '
      'ids=${hidden == null ? 0 : weasylFavoritesHtml(hidden).length}',
    );
    if (hidden != null &&
        (html == null || weasylFavoritesHtml(hidden).isNotEmpty)) {
      html = hidden;
    }
  }
  if (html == null) {
    final bool signedIn = hasWeasylSession(identityHeaders);
    throw WeasylException(
      'Weasyl favorites could not answer'
      '${status == 0 ? '' : ' ($status)'}. '
      '${signedIn ? 'Your saved website session was not '
                'deleted; reconnect' : 'Reconnect'} '
      'the website session in Edit account and try again.',
    );
  }
  final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(html);
  final List<Post> posts = await weasylEnrichIds(
    dio,
    parsed.ids,
    apiKey: apiKey,
    cancelToken: cancelToken,
    favorited: true,
  );
  _logger.info(
    'Weasyl leg=enrich outcome=${posts.isEmpty && parsed.ids.isNotEmpty ? 'all-failed' : 'ok'} '
    'fav=true ids=${parsed.ids.length} posts=${posts.length}',
  );
  if (posts.isEmpty && parsed.ids.isNotEmpty) {
    // §1228: ids on the page but none enriched is a failure,
    // never No posts.
    throw const WeasylException(
      'Weasyl favorites were listed but none could load. '
      'Your saved website session was not deleted; reconnect '
      'it in Edit account and try again.',
    );
  }
  return (posts: posts, nextId: parsed.nextId);
}

/// §1196 (Okami 2026-12-30 12:19 CST, PC build
/// §1162–§1189): «Home y Hot dan lo mismo» — the query
/// parser accepted `order:` and dropped it, so Hot fell
/// through to the same frontpage as Home. Weasyl's own
/// popular page is `/popular` (site route); Hot reads it
/// like Favorites reads its page: Dio HTML first, hidden
/// seeded session behind a wall, ids enriched through
/// the official API, paged by the page's own nextid.
bool weasylOrderIsHot(String token) => switch (token.toLowerCase()) {
  'order:score' || 'order:hot' || 'order:favcount' || 'order:rank' => true,
  _ => false,
};

bool weasylPopularHtmlUsable(String html) {
  final String lower = html.toLowerCase();
  if (html.trim().isEmpty ||
      lower.contains('just a moment') ||
      lower.contains('verify you are human') ||
      lower.contains('type="password"') ||
      lower.contains("type='password'")) {
    return false;
  }
  return weasylSearchHtml(html).ids.isNotEmpty;
}

Future<WeasylSearchPage> weasylPopular(
  Dio dio, {
  int? nextId,
  String? apiKey,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  final String url =
      '$weasylBaseUrl/popular${nextId != null ? '?nextid=$nextId' : ''}';
  String? html;
  int status = 0;
  try {
    final Response<Object?> response = await dio.request<Object?>(
      url,
      options: Options(
        method: 'GET',
        headers: const {'Accept': 'text/html'},
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
        // §1319: bounded Dio leg like Favorites §1290.
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
      cancelToken: cancelToken,
    );
    status = response.statusCode ?? 0;
    final String body = '${response.data ?? ''}';
    if (status == 200 && weasylPopularHtmlUsable(body)) html = body;
    _logger.info(
      'Weasyl leg=dio outcome=${html != null ? 'ok' : 'unusable'} '
      'status=$status hot=true ids=${weasylSearchHtml(body).ids.length}',
    );
  } on DioException catch (error) {
    if (CancelToken.isCancel(error)) rethrow;
    status = error.response?.statusCode ?? 0;
    _logger.info('Weasyl leg=dio outcome=error status=$status hot=true');
  }
  if (html == null) {
    final Map<String, String> seed = hiddenSeedCookiesWithoutTransport(
      identityHeaders,
    );
    final Map<String, String> storage = customHostWebStorageRawEntries(
      identityHeaders,
    );
    final String? hidden = await weasylHiddenDocument(
      url,
      identityHeaders: identityHeaders,
      usable: weasylPopularHtmlUsable,
    );
    _logger.info(
      'Weasyl leg=hidden outcome=${hidden != null ? 'ok' : 'unusable'} '
      'status=$status hot=true seeded=${seed.length} '
      'storage=${storage.length} '
      'ids=${hidden == null ? 0 : weasylSearchHtml(hidden).ids.length}',
    );
    html = hidden;
  }
  if (html == null) {
    throw WeasylException(
      'Weasyl popular could not answer'
      '${status == 0 ? '' : ' ($status)'}. Your saved website '
      'session was not deleted; reconnect it in Edit account '
      'and try again.',
    );
  }
  final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(html);
  final List<Post> posts = await weasylEnrichIds(
    dio,
    parsed.ids,
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  _logger.info(
    'Weasyl leg=scroll outcome=ok hot=true '
    'ids=${parsed.ids.length} posts=${posts.length} '
    'hasNext=${parsed.nextId != null}',
  );
  return (posts: posts, nextId: parsed.nextId);
}

/// §1229 (Okami 2026-12-30 15:49 CST, PC build
/// §1190–§1221): «Y tampoco funciona bien su scroll» —
/// Home grid cut off at «No more posts». Home read the
/// frontpage API, which has no older-page cursor, and
/// page 2 returned empty by construction. The site's own
/// browse is `/search` (newest submissions, paged by the
/// page's Next nextid); Home reads it like Hot reads
/// `/popular`: Dio HTML first, hidden seeded session
/// behind a wall or a guest-emptied page, ids enriched
/// through the official API.
bool weasylBrowseHtmlUsable(String html) => weasylPopularHtmlUsable(html);

Future<WeasylSearchPage> weasylBrowse(
  Dio dio, {
  int? nextId,
  String? apiKey,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  final String url =
      '$weasylBaseUrl/search?find=submit'
      '${nextId != null ? '&nextid=$nextId' : ''}';
  String? html;
  int status = 0;
  try {
    final Response<Object?> response = await dio.request<Object?>(
      url,
      options: Options(
        method: 'GET',
        headers: const {'Accept': 'text/html'},
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
        // §1319: bounded Dio leg like Favorites §1290.
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
      cancelToken: cancelToken,
    );
    status = response.statusCode ?? 0;
    final String body = '${response.data ?? ''}';
    if (status == 200 && weasylBrowseHtmlUsable(body)) html = body;
    _logger.info(
      'Weasyl leg=dio outcome=${html != null ? 'ok' : 'unusable'} '
      'status=$status home=true ids=${weasylSearchHtml(body).ids.length}',
    );
  } on DioException catch (error) {
    if (CancelToken.isCancel(error)) rethrow;
    status = error.response?.statusCode ?? 0;
    _logger.info('Weasyl leg=dio outcome=error status=$status home=true');
  }
  if (html == null) {
    final Map<String, String> seed = hiddenSeedCookiesWithoutTransport(
      identityHeaders,
    );
    final Map<String, String> storage = customHostWebStorageRawEntries(
      identityHeaders,
    );
    final String? hidden = await weasylHiddenDocument(
      url,
      identityHeaders: identityHeaders,
      usable: weasylBrowseHtmlUsable,
    );
    _logger.info(
      'Weasyl leg=hidden outcome=${hidden != null ? 'ok' : 'unusable'} '
      'status=$status home=true seeded=${seed.length} '
      'storage=${storage.length} '
      'ids=${hidden == null ? 0 : weasylSearchHtml(hidden).ids.length}',
    );
    html = hidden;
  }
  if (html == null) {
    throw WeasylException(
      'Weasyl browse could not answer'
      '${status == 0 ? '' : ' ($status)'}. Your saved website '
      'session was not deleted; reconnect it in Edit account '
      'and try again.',
    );
  }
  final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(html);
  final List<Post> posts = await weasylEnrichIds(
    dio,
    parsed.ids,
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  _logger.info(
    'Weasyl leg=scroll outcome=ok home=true '
    'ids=${parsed.ids.length} posts=${posts.length} '
    'hasNext=${parsed.nextId != null}',
  );
  return (posts: posts, nextId: parsed.nextId);
}

/// §341 Weasyl has no followed-artists updates feed
/// (Okami 2026-12-14), so Post Updates aggregates the
/// recent gallery of every artist in Follows directly.
/// Bounded concurrency, per-artist nextid cursors cached
/// for the walk, merge deduped by id and sorted newest
/// first; load-more only re-asks artists whose oldest
/// fetched post can still reach the current page, so
/// scrolling neither duplicates nor saturates Weasyl.
/// A failing artist is recorded in failures and skipped
/// (partial results still paint); only when nothing at
/// all could load does page() throw honestly.
typedef WeasylGalleryFetcher =
    Future<WeasylGalleryPage> Function(String username, int? nextId);

class WeasylFollowedAggregator {
  WeasylFollowedAggregator({
    required this.follows,
    required this.fetchGallery,
    required this.visible,
    this.concurrency = 4,
  });

  final List<String> follows;
  final WeasylGalleryFetcher fetchGallery;
  final bool Function(Post post) visible;
  final int concurrency;

  final List<Post> _buffer = [];
  final Set<int> _seen = {};
  final Map<String, int?> _nextId = {};
  final Set<String> _exhausted = {};
  final Map<String, DateTime> _oldestFetched = {};
  final Set<String> failures = {};

  void _sortBuffer() {
    _buffer.sort((a, b) {
      final int byDate = b.createdAt.compareTo(a.createdAt);
      return byDate != 0 ? byDate : b.id.compareTo(a.id);
    });
  }

  Future<void> _fetchRound(List<String> artists) async {
    for (int start = 0; start < artists.length; start += concurrency) {
      final List<String> chunk = artists.skip(start).take(concurrency).toList();
      await Future.wait([
        for (final String artist in chunk)
          () async {
            try {
              final WeasylGalleryPage result = await fetchGallery(
                artist,
                _nextId[artist],
              );
              final int? previousNext = _nextId[artist];
              _nextId[artist] = result.nextId;
              if (result.nextId == null ||
                  result.posts.isEmpty ||
                  (previousNext != null &&
                      result.nextId == previousNext &&
                      result.posts.every((post) => _seen.contains(post.id)))) {
                _exhausted.add(artist);
              }
              for (final Post post in result.posts) {
                final DateTime? oldest = _oldestFetched[artist];
                if (oldest == null || post.createdAt.isBefore(oldest)) {
                  _oldestFetched[artist] = post.createdAt;
                }
                if (visible(post) && _seen.add(post.id)) {
                  _buffer.add(post);
                }
              }
            } on Object {
              failures.add(artist);
              _exhausted.add(artist);
            }
          }(),
      ]);
    }
    _sortBuffer();
  }

  /// One logical page (1-based) of the aggregated updates.
  Future<List<Post>> page(int pageNumber, int limit) async {
    final int needed = pageNumber * limit;
    while (true) {
      // While the page is short every artist may still
      // contribute; once it is full, only artists whose
      // oldest fetched post reaches the page cutoff can
      // still interleave a newer unseen post into it.
      final DateTime? cutoff = _buffer.length >= needed
          ? _buffer[needed - 1].createdAt
          : null;
      final List<String> candidates = [
        for (final String artist in follows)
          if (!_exhausted.contains(artist) &&
              (cutoff == null ||
                  _oldestFetched[artist] == null ||
                  !_oldestFetched[artist]!.isBefore(cutoff)))
            artist,
      ];
      if (candidates.isEmpty) break;
      await _fetchRound(candidates);
    }
    if (_buffer.isEmpty && failures.isNotEmpty) {
      throw WeasylException(
        'Weasyl Post Updates could not load any followed '
        'artist gallery (${failures.length} failed). '
        'Reconnect the website session in Edit account.',
      );
    }
    final int start = (pageNumber - 1) * limit;
    if (start >= _buffer.length) return const [];
    return _buffer.skip(start).take(limit).toList();
  }
}
