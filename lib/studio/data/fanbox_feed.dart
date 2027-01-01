import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';

/// pixivFANBOX as a feed (Okami 2026-12-10). A creator's
/// public posts are readable without a session from the
/// site's own `post.listCreator` JSON (the same endpoint the
/// creator page reads; verified public in RSSHub's fanbox
/// route notes). Paywalled posts stay paywalled: a restricted
/// post becomes a Card with its public title/excerpt/cover
/// and a supporters-only note, never its body.
///
/// FANBOX signs in with the Pixiv account (Okami
/// 2026-12-11), so it reuses the saved Pixiv session: the
/// caller passes the Pixiv identity's headers and only the
/// FANBOX session cookie (`FANBOXSESSID`, harvested in the
/// same capture) travels to api.fanbox.cc — the Pixiv
/// `PHPSESSID` never leaves pixiv.net, and no separate
/// FANBOX login is ever asked for. The 13 HARs Okami sent
/// 2026-12-11 map the rest: followed home
/// (`post.listHome` + `nextUrl`), followed/recommended
/// creators (`creator.listFollowing`,
/// `creator.listRecommended`), follow (`follow.create`),
/// creator/tag search (`creator.search`, `tag.search`,
/// `post.listTagged`),
/// profile (`creator.get`, `plan.listCreator`, BOOTH shop
/// via `api.booth.pm/pixiv/shops/show.json`), post body
/// (`post.info` blocks) and like (`post.likePost` with the
/// `csrfToken` the home page embeds).
/// Readable FANBOX failure (never a raw FormatException in
/// the UI, Okami 2026-12-11).
class FanboxException implements Exception {
  const FanboxException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// FANBOX needs its website session (re)connected. The UI
/// attaches a direct Sign in/Reconnect action to this
/// instead of leaving the message as a dead end (§312).
class FanboxSessionException extends FanboxException {
  const FanboxSessionException(super.message);
}

const String fanboxHomeFeedUrl = 'fanbox://home';

/// How to fix a missing/rejected FANBOX session (Okami
/// 2026-12-11): same Pixiv account, distinct session, its
/// own website-session link — never the Pixiv capture.
const String fanboxSignInHelp =
    'FANBOX uses your Pixiv account, but signing in on '
    'Pixiv alone does not sign you in on FANBOX. Connect '
    'the FANBOX website session (its own link in Edit '
    'account) and sign in on FANBOX itself with the same '
    'account.';
const String fanboxFeedTitle = 'pixivFANBOX';

/// Public creator page (Browse/Copy link target).
String fanboxCreatorUrl(String creatorId) =>
    'https://www.fanbox.cc/@${creatorId.trim()}';

/// Browser agent fallback when the capture stored none: the
/// HAR reads are browser XHRs, never app-agent requests
/// (phone 2026-12-11: guest search/recommended loaded while
/// the signed-in follows/new surfaces failed).
const String fanboxBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

String fanboxCreatorFeedUrl(String creatorId) =>
    'fanbox://creator/${creatorId.trim().toLowerCase()}';

String? fanboxFeedCreatorId(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'fanbox' || uri.host != 'creator') {
    return null;
  }
  final String id = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .join('/');
  return id.isEmpty ? null : id;
}

String fanboxTagFeedUrl(String tag) =>
    'fanbox://tag/${Uri.encodeComponent(tag.trim())}';

String? fanboxFeedTag(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'fanbox' || uri.host != 'tag') return null;
  final String tag = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .join('/');
  return tag.isEmpty ? null : Uri.decodeComponent(tag);
}

bool isFanboxFeedUrl(String url) =>
    url == fanboxHomeFeedUrl ||
    fanboxFeedCreatorId(url) != null ||
    fanboxFeedTag(url) != null;

/// Post id of a FANBOX post link
/// (`fanbox.cc/@creator/posts/<id>`), or null.
String? fanboxPostIdFromLink(String link) {
  final Uri? uri = Uri.tryParse(link);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'fanbox.cc' && !host.endsWith('.fanbox.cc')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  final int i = segments.indexOf('posts');
  if (i < 0 || i + 1 >= segments.length) return null;
  return RegExp(r'^\d+$').hasMatch(segments[i + 1]) ? segments[i + 1] : null;
}

/// Creator id behind a FANBOX feed item (§313): its
/// creator feed URL first, then the @creator segment of
/// the post link / author profile URL, so old items and
/// downloads still resolve their creator.
String? fanboxCreatorIdFromItem(FeedItem item) {
  final String? fromFeed = fanboxFeedCreatorId(item.feedUrl);
  if (fromFeed != null && fromFeed.isNotEmpty) return fromFeed;
  for (final String? link in [item.authorUrl, item.link]) {
    if (link == null) continue;
    final String? creator = fanboxFeedCreatorId(
      fanboxFeedUrlFromInput(link) ?? '',
    );
    if (creator != null && creator.isNotEmpty) return creator;
  }
  return null;
}

/// Virtual feed URL for a pasted FANBOX link or creator
/// name (Okami 2026-12-11: the FANBOX feed is per profile,
/// so URL, username or a creator search must be includable):
/// a creator page (`<creator>.fanbox.cc`,
/// `fanbox.cc/@<creator>`, or a post under one), a bare
/// `@<creator>` or a bare creatorId subscribes that
/// creator's public posts; the bare home subscribes the
/// followed-creators surface (`post.listHome`, HAR
/// 2026-12-11). Creator/tag search is [searchFanbox].
String? fanboxFeedUrlFromInput(String input) {
  String text = input.trim();
  if (text.isEmpty) return null;
  final RegExpMatch? bare = RegExp(
    r'^@([A-Za-z0-9][A-Za-z0-9._-]*)$',
  ).firstMatch(text);
  if (bare != null) {
    return fanboxCreatorFeedUrl(bare.group(1)!);
  }
  if (!text.contains('://')) text = 'https://$text';
  final Uri? uri = Uri.tryParse(text);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'fanbox.cc' && !host.endsWith('.fanbox.cc')) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isNotEmpty && segments.first.startsWith('@')) {
    final String creator = segments.first.substring(1);
    if (creator.isNotEmpty) return fanboxCreatorFeedUrl(creator);
  }
  final String sub = host.substring(0, host.length - '.fanbox.cc'.length);
  if (sub.isNotEmpty && sub != 'www' && sub != 'api') {
    return fanboxCreatorFeedUrl(sub);
  }
  return segments.isEmpty ? fanboxHomeFeedUrl : null;
}

/// The FANBOX card's own field: everything
/// [fanboxFeedUrlFromInput] accepts, plus a bare creatorId
/// with no `@` (unambiguous there, unlike the generic
/// custom-feed field where a bare word could be any host).
String? fanboxCreatorFeedUrlFromInput(String input) {
  final String? url = fanboxFeedUrlFromInput(input);
  if (url != null) return url;
  final RegExpMatch? bare = RegExp(
    r'^([A-Za-z0-9][A-Za-z0-9_-]*)$',
  ).firstMatch(input.trim());
  return bare == null ? null : fanboxCreatorFeedUrl(bare.group(1)!);
}

String _string(Object? value) => value?.toString().trim() ?? '';

/// Parses a `post.listCreator` payload (legacy `body` list
/// or current `body.posts`) into Cards in served order.
List<FeedItem> fanboxFeedItemsFromJson(
  Object? payload, {
  required String creatorId,
}) {
  final Object? body = payload is Map ? payload['body'] : null;
  final Object? raw = body is Map ? (body['posts'] ?? body['items']) : body;
  if (raw is! List) return const [];
  final List<FeedItem> items = [];
  for (final Object? entry in raw) {
    if (entry is! Map) continue;
    final String id = _string(entry['id']);
    if (id.isEmpty) continue;
    final String creator = _string(entry['creatorId']).isEmpty
        ? creatorId
        : _string(entry['creatorId']);
    final int fee = int.tryParse(_string(entry['feeRequired'])) ?? 0;
    final bool restricted = entry['isRestricted'] == true || fee > 0;
    final String excerpt = _string(entry['excerpt']);
    // List items carry cover:{url}; post.info coverImageUrl.
    String cover = _string(entry['coverImageUrl']);
    if (cover.isEmpty && entry['cover'] is Map) {
      cover = _string((entry['cover'] as Map)['url']);
    }
    final Object? user = entry['user'];
    final String author = user is Map ? _string(user['name']) : '';
    final String authorIcon = user is Map ? _string(user['iconUrl']) : '';
    items.add(
      FeedItem(
        title: _string(entry['title']).isEmpty
            ? 'FANBOX post $id'
            : _string(entry['title']),
        link: 'https://www.fanbox.cc/@$creator/posts/$id',
        summary: [
          if (author.isNotEmpty) author,
          if (excerpt.isNotEmpty) excerpt,
          if (restricted)
            'Supporters-only post on FANBOX${fee > 0 ? ' (¥$fee plan)' : ''} — open it on FANBOX with your own access.',
        ].join('\n'),
        imageUrl: cover.isEmpty ? null : cover,
        published: DateTime.tryParse(_string(entry['publishedDatetime'])),
        tags: [
          for (final Object? tag in (entry['tags'] as List? ?? const []))
            if (_string(tag).isNotEmpty) _string(tag),
        ],
        nsfw: entry['hasAdultContent'] == true,
        feedTitle: '$fanboxFeedTitle @$creator',
        feedUrl: fanboxCreatorFeedUrl(creator),
        authorName: author.isEmpty ? null : author,
        authorAvatarUrl: authorIcon.isEmpty ? null : authorIcon,
        authorUrl: creator.isEmpty ? null : fanboxCreatorUrl(creator),
      ),
    );
  }
  return items;
}

/// FANBOX reads through the family gate with an honest
/// timeout error (§151): never an endless spinner, and the
/// queue behind a hung read keeps moving.
Future<T> _fanboxGate<T>(Future<T> Function() run) async {
  try {
    return await pixivFamilyGate(run);
  } on TimeoutException {
    throw const FanboxException(
      'FANBOX took too long to answer. Check your '
      'connection and try again.',
    );
  }
}

Future<Object?> _fanboxGet(
  Dio client,
  String path, {
  Map<String, Object?>? query,
  String? cookie,
  Map<String, String>? headers,
  String host = 'api.fanbox.cc',
}) async {
  final Response response;
  try {
    response = await client.get(
      'https://$host$path',
      queryParameters: query,
      options: Options(
        // §151: bounded reads — a stalled FANBOX request ends
        // in an honest timeout, never an endless spinner.
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
        responseType: ResponseType.plain,
        headers: {
          // HAR shape: browser XHR from www.fanbox.cc, with
          // the agent the capture was solved under.
          'Accept': 'application/json, text/plain, */*',
          'Accept-Language': 'en-US,en;q=0.9,ja;q=0.8',
          'Origin': 'https://www.fanbox.cc',
          'Referer': 'https://www.fanbox.cc/',
          'sec-fetch-dest': 'empty',
          'sec-fetch-mode': 'cors',
          'sec-fetch-site': 'same-site',
          'User-Agent':
              philomenaBrowserUserAgent(headers) ?? fanboxBrowserUserAgent,
          if (cookie != null && host.endsWith('fanbox.cc')) 'Cookie': cookie,
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      throw const FanboxException(
        'FANBOX took too long to answer. Check your '
        'connection and try again.',
      );
    }
    throw FanboxException(
      'Could not reach FANBOX'
      '${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
    );
  }
  if (response.statusCode != 200) {
    throw FanboxException(
      response.statusCode == 401 || response.statusCode == 403
          ? 'FANBOX rejected the saved session (HTTP '
                '${response.statusCode}): connect the FANBOX '
                'website session (its own link in Edit '
                'account) and sign in on FANBOX itself with '
                'the same account.'
          : 'FANBOX answered HTTP ${response.statusCode} for $path.',
    );
  }
  try {
    return jsonDecode(response.data?.toString() ?? '');
  } on FormatException {
    return null;
  }
}

/// Signed FANBOX JSON through the hidden WebView (§123):
/// Dio stayed rejected on the phone even with the saved
/// session (§100 fixed the save check, Follows still asked
/// for a sign-in), while the WebView cookie store holds the
/// captured FANBOX session live — the BOOTH §95 / Pixiv
/// feed §90 pattern. Reads the FANBOX home first (its
/// `isLoggedIn` marker proves the WebView is signed in on
/// FANBOX itself), then the API document, parsed with the
/// same parsers. Nothing auto-saves; a guest WebView
/// returns null and the honest sign-in error stands.
Future<Object?> _fanboxWebViewJson(
  String path, {
  Map<String, String>? headers,
}) async {
  // §1279: seed only FANBOXSESSID + saved storage;
  // unseeded, the PC hidden window ran guest and
  // New/Follows fell to Reconnect (see pixiv.dart).
  final Map<String, String> seed = fanboxHiddenSeedCookies(headers);
  final Map<String, String> storage =
      customHostWebStorageRawEntries(headers);
  Logger('FanboxFeed').info(
    'FanboxFeed leg=hidden path=$path '
    'seeded=${seed.length} storage=${storage.length}',
  );
  // §304 (HAR 2026-12-13 fanbox-followed/recomended):
  // the signed surfaces answer the site's own XHR from
  // www.fanbox.cc (Origin/Referer www, cors mode,
  // credentials) — `creator.listFollowing` with no query
  // served body.creators (5, all isFollowed) and
  // `creator.listRecommended` 20. The old read navigated
  // top-level to api.fanbox.cc (no Origin, navigate
  // mode), which those endpoints rejected on the phone
  // while guest search/recommended/subscriptions loaded.
  // Fetch from the www page first; the document read
  // stays as fallback where no fetcher is registered.
  final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
  if (fetcher != null) {
    try {
      final String text = await fetcher(
        pageUrl: 'https://www.fanbox.cc/',
        url: 'https://api.fanbox.cc$path',
        seedCookies: seed,
        seedWebStorage: storage,
      ).timeout(const Duration(seconds: 20));
      final Object? payload = fanboxJsonFromDocument(text);
      // §1318: name the outcome — seeded=0 alone could not
      // tell a live-jar signed read from a guest error body.
      Logger('FanboxFeed').info(
        'FanboxFeed leg=hidden path=$path '
        'outcome=${payload == null ? 'unusable' : 'ok'} '
        'seeded=${seed.length} storage=${storage.length}',
      );
      if (payload != null) return payload;
    } on Object {
      Logger('FanboxFeed').info(
        'FanboxFeed leg=hidden path=$path outcome=error '
        'seeded=${seed.length} storage=${storage.length}',
      );
      // Fall through to the document read below.
    }
  }
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  try {
    final String home = await reader(
      host: 'www.fanbox.cc',
      url: 'https://www.fanbox.cc/',
      seedCookies: seed,
      seedWebStorage: storage,
    ).timeout(const Duration(seconds: 15));
    if (!RegExp(r'isLoggedIn(?:&quot;|\\"|")?\s*[:=]\s*true').hasMatch(home)) {
      return null;
    }
    final String document = await reader(
      host: 'api.fanbox.cc',
      url: 'https://api.fanbox.cc$path',
      seedCookies: seed,
      seedWebStorage: storage,
    ).timeout(const Duration(seconds: 15));
    return fanboxJsonFromDocument(document);
  } on Object {
    return null;
  }
}

/// JSON rendered as a browser document, or null.
Object? fanboxJsonFromDocument(String document) {
  String text = document
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll('&#39;', "'")
      .trim();
  final int start = text.indexOf('{');
  final int end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  text = text.substring(start, end + 1);
  try {
    return jsonDecode(text);
  } on FormatException {
    return null;
  }
}

/// Fetches one FANBOX virtual feed: a creator's posts, a
/// tag's posts (`post.listTagged`), or the followed home
/// (`post.listHome`, following its `nextUrl` once; HAR
/// 2026-12-11). The home needs the shared Pixiv session's
/// FANBOX cookie; without it the error says how to get it
/// instead of asking for a separate FANBOX login.
Future<List<FeedItem>> fetchFanboxFeed(
  String url, {
  Dio? dio,
  Map<String, String>? headers,
}) =>
    // §156 (phone 2026-12-12): only the signed home queues
    // behind the family gate; creator/tag feeds are guest
    // reads and must not wait behind Follows/New WebView
    // fallbacks (Recommended/search sat blank meanwhile).
    url == fanboxHomeFeedUrl
    ? _fanboxGate(() => _fetchFanboxFeed(url, dio: dio, headers: headers))
    : _fetchFanboxFeed(url, dio: dio, headers: headers);

Future<List<FeedItem>> _fetchFanboxFeed(
  String url, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Dio client = dio ?? Dio();
  final String? creatorId = fanboxFeedCreatorId(url);
  final String? tag = fanboxFeedTag(url);
  if (creatorId != null) {
    final Object? payload = await _fanboxGet(
      client,
      '/post.listCreator',
      query: {'creatorId': creatorId, 'limit': 20},
      cookie: cookie,
      headers: headers,
    );
    final List<FeedItem> items = fanboxFeedItemsFromJson(
      payload,
      creatorId: creatorId,
    );
    if (items.isEmpty) {
      throw FanboxException(
        'FANBOX served no public posts for @$creatorId. '
        'Their posts may all be supporters-only.',
      );
    }
    return items;
  }
  if (tag != null) {
    final Object? payload = await _fanboxGet(
      client,
      '/post.listTagged',
      query: {'tag': tag},
      cookie: cookie,
      headers: headers,
    );
    final List<FeedItem> items = fanboxFeedItemsFromJson(payload, creatorId: '')
        .map(
          (item) => item.copyWith(
            feedTitle: '$fanboxFeedTitle #$tag',
            feedUrl: fanboxTagFeedUrl(tag),
          ),
        )
        .toList();
    if (items.isEmpty) {
      throw FanboxException('FANBOX served no posts tagged #$tag.');
    }
    return items;
  }
  if (url == fanboxHomeFeedUrl) {
    Object? payload;
    if (cookie == null) {
      // §137: same missing-cookie WebView read as Follows.
      payload = await _fanboxWebViewJson('/post.listHome?limit=10', headers: headers);
      if (payload == null) {
        throw const FanboxException(
          'The FANBOX home needs a FANBOX sign-in: '
          '$fanboxSignInHelp Creator and tag feeds keep '
          'working meanwhile.',
        );
      }
    } else {
      try {
        payload = await _fanboxGet(
          client,
          '/post.listHome',
          query: {'limit': 10},
          cookie: cookie,
          headers: headers,
        );
      } on FanboxException {
        payload = await _fanboxWebViewJson('/post.listHome?limit=10', headers: headers);
        if (payload == null) rethrow;
      }
    }
    List<FeedItem> items = fanboxFeedItemsFromJson(payload, creatorId: '');
    if (items.isEmpty) {
      final Object? webPayload = await _fanboxWebViewJson(
        '/post.listHome?limit=10',
        headers: headers,
      );
      if (webPayload != null) {
        payload = webPayload;
        items = fanboxFeedItemsFromJson(payload, creatorId: '');
      }
    }
    // One nextUrl page more, deduped by link.
    final Object? body = payload is Map ? payload['body'] : null;
    final String nextUrl = body is Map ? _string(body['nextUrl']) : '';
    final Uri? next = Uri.tryParse(nextUrl);
    if (cookie != null && next != null && next.host == 'api.fanbox.cc') {
      payload = await _fanboxGet(
        client,
        next.path,
        query: next.queryParameters,
        cookie: cookie,
        headers: headers,
      );
      final Set<String> seen = {for (final item in items) item.link};
      items.addAll(
        fanboxFeedItemsFromJson(
          payload,
          creatorId: '',
        ).where((item) => seen.add(item.link)),
      );
    }
    if (items.isEmpty) {
      throw const FanboxException(
        'FANBOX home served no posts: the saved session may '
        'not be signed in on FANBOX itself. Connect the '
        'FANBOX website session (its own link in Edit '
        'account) and sign in on FANBOX with the same account, '
        'or follow some creators on FANBOX.',
      );
    }
    return items
        .map(
          (item) => item.copyWith(
            feedTitle: '$fanboxFeedTitle home',
            feedUrl: fanboxHomeFeedUrl,
          ),
        )
        .toList();
  }
  throw FanboxException('Not a FANBOX feed: $url');
}

/// One creator from `creator.search` / `creator.get`.
class FanboxCreator {
  const FanboxCreator({
    required this.creatorId,
    required this.userId,
    required this.name,
    this.iconUrl,
    this.coverImageUrl,
    this.description = '',
    this.hasAdultContent = false,
    this.isFollowed = false,
    this.hasBoothShop = false,
    this.profileLinks = const [],
  });

  final String creatorId;
  final String userId;
  final String name;
  final String? iconUrl;
  final String? coverImageUrl;
  final String description;
  final bool hasAdultContent;
  final bool isFollowed;
  final bool hasBoothShop;
  final List<String> profileLinks;

  FanboxCreator copyWith({
    String? userId,
    String? name,
    String? iconUrl,
    String? coverImageUrl,
    String? description,
    bool? hasAdultContent,
    bool? isFollowed,
    bool? hasBoothShop,
    List<String>? profileLinks,
  }) => FanboxCreator(
    creatorId: creatorId,
    userId: userId ?? this.userId,
    name: name ?? this.name,
    iconUrl: iconUrl ?? this.iconUrl,
    coverImageUrl: coverImageUrl ?? this.coverImageUrl,
    description: description ?? this.description,
    hasAdultContent: hasAdultContent ?? this.hasAdultContent,
    isFollowed: isFollowed ?? this.isFollowed,
    hasBoothShop: hasBoothShop ?? this.hasBoothShop,
    profileLinks: profileLinks ?? this.profileLinks,
  );
}

FanboxCreator? fanboxCreatorFromJson(Object? entry) {
  if (entry is! Map) return null;
  final String creatorId = _string(entry['creatorId']);
  if (creatorId.isEmpty) return null;
  final Object? user = entry['user'];
  return FanboxCreator(
    creatorId: creatorId,
    userId: user is Map ? _string(user['userId']) : '',
    name: user is Map && _string(user['name']).isNotEmpty
        ? _string(user['name'])
        : creatorId,
    iconUrl: user is Map && _string(user['iconUrl']).isNotEmpty
        ? _string(user['iconUrl'])
        : null,
    coverImageUrl: _string(entry['coverImageUrl']).isEmpty
        ? null
        : _string(entry['coverImageUrl']),
    description: _string(entry['description']),
    hasAdultContent: entry['hasAdultContent'] == true,
    isFollowed: entry['isFollowed'] == true,
    hasBoothShop: entry['hasBoothShop'] == true,
    profileLinks: [
      for (final Object? link in (entry['profileLinks'] as List? ?? const []))
        if (_string(link).isNotEmpty) _string(link),
    ],
  );
}

class FanboxSearchResults {
  const FanboxSearchResults({this.creators = const [], this.tags = const []});
  final List<FanboxCreator> creators;

  /// (tag, post count) from `tag.search`.
  final List<({String tag, int count})> tags;
}

/// "Search Creators and tags" (HAR 2026-12-11):
/// `creator.search?q=&page=0` + `tag.search?q=`.
Future<FanboxSearchResults> searchFanbox(
  String query, {
  Dio? dio,
  Map<String, String>? headers,
}) =>
    // §156: guest search, no family-gate queue (see above).
    _searchFanbox(query, dio: dio, headers: headers);

Future<FanboxSearchResults> _searchFanbox(
  String query, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Dio client = dio ?? Dio();
  final Object? creatorsPayload = await _fanboxGet(
    client,
    '/creator.search',
    query: {'q': query.trim(), 'page': 0},
    cookie: cookie,
    headers: headers,
  );
  final Object? tagsPayload = await _fanboxGet(
    client,
    '/tag.search',
    query: {'q': query.trim()},
    cookie: cookie,
    headers: headers,
  );
  final Object? cBody = creatorsPayload is Map ? creatorsPayload['body'] : null;
  final Object? tBody = tagsPayload is Map ? tagsPayload['body'] : null;
  return FanboxSearchResults(
    creators: [
      for (final Object? e
          in (cBody is Map ? cBody['creators'] as List? : null) ?? const [])
        if (fanboxCreatorFromJson(e) case final FanboxCreator c) c,
    ],
    tags: [
      for (final Object? e in (tBody as List?) ?? const [])
        if (e is Map && _string(e['value']).isNotEmpty)
          (
            tag: _string(e['value']),
            count: int.tryParse(_string(e['count'])) ?? 0,
          ),
    ],
  );
}

List<FanboxCreator> _fanboxCreatorsFromPayload(Object? payload) {
  final Object? body = payload is Map ? payload['body'] : null;
  final Object? raw = body is Map ? body['creators'] : body;
  return [
    for (final Object? e in (raw as List?) ?? const [])
      if (fanboxCreatorFromJson(e) case final FanboxCreator c) c,
  ];
}

/// Creators the signed-in account already follows on FANBOX
/// (`creator.listFollowing`, HAR fanbox_followed_creators):
/// the FANBOX section recognizes them instead of starting
/// empty (Okami 2026-12-11). Needs the FANBOX cookie from
/// the shared Pixiv capture; without it, a readable error
/// says to reconnect signing in on FANBOX itself with
/// the same Pixiv account (separate sign-in, same account).
Future<List<FanboxCreator>> fetchFanboxFollowing({
  Dio? dio,
  Map<String, String>? headers,
}) => _fanboxGate(() async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  Object? payload;
  if (cookie == null) {
    // §137: no stored FANBOXSESSID is exactly the phone
    // error after reconnecting — the hidden WebView may
    // still hold the live signed session, so it reads
    // before the sign-in error stands (§123 only ran on
    // a Dio rejection, never on a missing cookie).
    payload = await _fanboxWebViewJson('/creator.listFollowing', headers: headers);
    if (payload == null) {
      throw const FanboxException(
        'Your followed FANBOX creators need a FANBOX '
        'sign-in: $fanboxSignInHelp',
      );
    }
  } else {
    try {
      payload = await _fanboxGet(
        dio ?? Dio(),
        '/creator.listFollowing',
        cookie: cookie,
        headers: headers,
      );
    } on FanboxException {
      payload = await _fanboxWebViewJson('/creator.listFollowing', headers: headers);
      if (payload == null) rethrow;
    }
  }
  // HAR shape is body.creators; anything else (error body,
  // guest shell) is a rejected session, never a silent
  // empty follows list (phone 2026-12-11: search and
  // recommended loaded, follows/new did not).
  final Object? body = payload is Map ? payload['body'] : null;
  if (body is! Map || body['creators'] is! List) {
    final Object? webPayload = await _fanboxWebViewJson(
      '/creator.listFollowing',
      headers: headers,
    );
    final Object? webBody = webPayload is Map ? webPayload['body'] : null;
    if (webBody is Map && webBody['creators'] is List) {
      return _fanboxCreatorsFromPayload(webPayload);
    }
    throw const FanboxException(
      'FANBOX did not recognize the saved session for your '
      'follows: $fanboxSignInHelp',
    );
  }
  return _fanboxCreatorsFromPayload(payload);
});

/// Recommended creators (`creator.listRecommended`, HAR
/// fanbox_follow-recommended): discover more to follow from
/// the search dialog even before typing a query.
Future<List<FanboxCreator>> fetchFanboxRecommended({
  Dio? dio,
  Map<String, String>? headers,
}) async {
  // §156: guest read, no family-gate queue (see above).
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Object? payload = await _fanboxGet(
    dio ?? Dio(),
    '/creator.listRecommended',
    cookie: cookie,
    headers: headers,
  );
  return _fanboxCreatorsFromPayload(payload);
}

/// A creator's Plan tab entry (`plan.listCreator`).
class FanboxPlan {
  const FanboxPlan({
    required this.title,
    required this.fee,
    this.description = '',
    this.coverImageUrl,
  });
  final String title;
  final int fee;
  final String description;
  final String? coverImageUrl;
}

/// A BOOTH Shop item (`api.booth.pm/pixiv/shops/show.json`).
class FanboxShopItem {
  const FanboxShopItem({
    required this.name,
    required this.url,
    this.imageUrl,
    this.price = '',
    this.adult = false,
  });
  final String name;
  final String url;
  final String? imageUrl;
  final String price;
  final bool adult;
}

/// Creator profile with its Posts/Plan/Shop sections.
class FanboxCreatorProfile {
  const FanboxCreatorProfile({
    required this.creator,
    this.plans = const [],
    this.shopUrl,
    this.shopItems = const [],
  });
  final FanboxCreator creator;
  final List<FanboxPlan> plans;
  final String? shopUrl;
  final List<FanboxShopItem> shopItems;
}

/// §433 one creator by id (`creator.get`): the user profile
/// image (`user.iconUrl`) for subscription icons, without
/// loading plans/shop like the full profile.
Future<FanboxCreator> fetchFanboxCreator(
  String creatorId, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Dio client = dio ?? Dio();
  final Object? payload = await _fanboxGet(
    client,
    '/creator.get',
    query: {'creatorId': creatorId},
    cookie: cookie,
    headers: headers,
  );
  final FanboxCreator? creator = fanboxCreatorFromJson(
    payload is Map ? payload['body'] : null,
  );
  if (creator == null) {
    throw FanboxException('FANBOX served no creator @$creatorId.');
  }
  return creator;
}

Future<FanboxCreatorProfile> fetchFanboxCreatorProfile(
  String creatorId, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Dio client = dio ?? Dio();
  final FanboxCreator creator = await fetchFanboxCreator(
    creatorId,
    dio: client,
    headers: headers,
  );
  final Object? plansPayload = await _fanboxGet(
    client,
    '/plan.listCreator',
    query: {'creatorId': creatorId},
    cookie: cookie,
    headers: headers,
  );
  final Object? pBody = plansPayload is Map ? plansPayload['body'] : null;
  final List<FanboxPlan> plans = [
    for (final Object? e
        in (pBody is Map ? pBody['plans'] as List? : null) ?? const [])
      if (e is Map)
        FanboxPlan(
          title: _string(e['title']),
          fee: int.tryParse(_string(e['fee'])) ?? 0,
          description: _string(e['description']),
          coverImageUrl: _string(e['coverImageUrl']).isEmpty
              ? null
              : _string(e['coverImageUrl']),
        ),
  ];
  String? shopUrl;
  List<FanboxShopItem> shopItems = const [];
  if (creator.hasBoothShop && creator.userId.isNotEmpty) {
    try {
      final Object? shop = await _fanboxGet(
        client,
        '/pixiv/shops/show.json',
        query: {'pixiv_user_id': creator.userId, 'adult': 'include'},
        host: 'api.booth.pm',
      );
      final Object? sBody = shop is Map ? shop['body'] : null;
      if (sBody is Map) {
        shopUrl = _string(sBody['url']).isEmpty
            ? null
            : boothEnglishUrl(_string(sBody['url']));
        shopItems = [
          for (final Object? e in (sBody['items'] as List?) ?? const [])
            if (e is Map && _string(e['url']).isNotEmpty)
              FanboxShopItem(
                name: _string(e['name']),
                url: boothEnglishUrl(_string(e['url'])),
                imageUrl: _string(e['image']).isEmpty
                    ? null
                    : _string(e['image']),
                price: _string(e['price_str']),
                adult: e['adult'] == true,
              ),
        ];
      }
    } on Object catch (_) {
      // Shop is a section, not the profile: keep Plans/Posts.
    }
  }
  return FanboxCreatorProfile(
    creator: creator,
    plans: plans,
    shopUrl: shopUrl,
    shopItems: shopItems,
  );
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// `post.info` body blocks -> reader HTML. Restricted posts
/// serve `body: null`: only the public excerpt/cover and
/// the supporters-only note, never invented body text.
String fanboxPostBodyHtml(Map post) {
  final Object? body = post['body'];
  if (body is! Map) return '';
  final Map imageMap = body['imageMap'] is Map
      ? body['imageMap'] as Map
      : const {};
  final Map fileMap = body['fileMap'] is Map
      ? body['fileMap'] as Map
      : const {};
  final Map urlEmbedMap = body['urlEmbedMap'] is Map
      ? body['urlEmbedMap'] as Map
      : const {};
  final StringBuffer html = StringBuffer();
  for (final Object? block in (body['blocks'] as List?) ?? const []) {
    if (block is! Map) continue;
    switch (_string(block['type'])) {
      case 'p':
        final String text = _string(block['text']);
        if (text.isNotEmpty) {
          html.write('<p>${_escapeHtml(text).replaceAll('\n', '<br>')}</p>');
        }
      case 'header':
        html.write('<h2>${_escapeHtml(_string(block['text']))}</h2>');
      case 'image':
        final Object? image = imageMap[_string(block['imageId'])];
        if (image is Map) {
          final String url = _string(image['originalUrl']).isNotEmpty
              ? _string(image['originalUrl'])
              : _string(image['thumbnailUrl']);
          if (url.isNotEmpty) {
            html.write('<p><img src="${_escapeHtml(url)}"></p>');
          }
        }
      case 'file':
        final Object? file = fileMap[_string(block['fileId'])];
        if (file is Map && _string(file['url']).isNotEmpty) {
          html.write(
            '<p><a href="${_escapeHtml(_string(file['url']))}">'
            '${_escapeHtml(_string(file['name']).isEmpty ? 'File' : _string(file['name']))}</a></p>',
          );
        }
      case 'url_embed':
        final Object? embed = urlEmbedMap[_string(block['urlEmbedId'])];
        if (embed is Map && _string(embed['url']).isNotEmpty) {
          html.write(
            '<p><a href="${_escapeHtml(_string(embed['url']))}">'
            '${_escapeHtml(_string(embed['url']))}</a></p>',
          );
        }
    }
  }
  return html.toString();
}

/// Opens one FANBOX post with `post.info` (HAR 2026-12-11),
/// as a reader item. BOOTH links inside the body resolve
/// to Gallery through the reader's inline-link handling.
Future<FeedItem> fetchFanboxPost(
  String postId, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Object? payload = await _fanboxGet(
    dio ?? Dio(),
    '/post.info',
    query: {'postId': postId},
    cookie: cookie,
    headers: headers,
  );
  final Object? body = payload is Map ? payload['body'] : null;
  final Object? post = body is Map ? body['post'] : null;
  if (post is! Map) {
    throw FanboxException('FANBOX served no post $postId.');
  }
  final List<FeedItem> items = fanboxFeedItemsFromJson({
    'body': {
      'posts': [post],
    },
  }, creatorId: _string(post['creatorId']));
  if (items.isEmpty) throw FanboxException('FANBOX served no post $postId.');
  final String html = fanboxPostBodyHtml(post);
  if (html.isNotEmpty) return items.first.copyWith(content: html);
  // Restricted / body-less post: still interpreted in the
  // reader (cover + public excerpt + supporters-only note),
  // never handed to the embedded browser (phone 2026-12-11:
  // outside the FANBOX section it opened as a browser page).
  final FeedItem item = items.first;
  final StringBuffer fallback = StringBuffer();
  if (item.imageUrl != null) {
    fallback.write('<p><img src="${_escapeHtml(item.imageUrl!)}"></p>');
  }
  for (final String line in (item.summary ?? '').split('\n')) {
    if (line.trim().isNotEmpty) {
      fallback.write('<p>${_escapeHtml(line.trim())}</p>');
    }
  }
  return item.copyWith(content: fallback.toString());
}

/// Shared FANBOX write (HAR like/follow): POST JSON to
/// api.fanbox.cc with the `csrfToken` the FANBOX home page
/// embeds as `x-csrf-token`; the Pixiv cookie never travels.
///
/// §312 (phone 2026-12-13): New loaded while like claimed
/// no session, after Okami connected FANBOX through Edit
/// Pixiv → FANBOX. The asymmetry was the bug: §304 signed
/// reads fetch inside the hidden WebView, whose live cookie
/// store holds the FANBOX session, while writes only
/// accepted a FANBOXSESSID copied into saved identity
/// headers and failed before any request when that copy
/// was missing. Writes now run in that same WebView first
/// (live cookies + page CSRF, neither exposed to Dart);
/// the saved-cookie Dio path stays as fallback, and only
/// when both are absent/rejected is it a session error.
Future<void> _fanboxPost(
  String path,
  Map<String, Object?> data, {
  Dio? dio,
  Map<String, String>? headers,
  required String action,
}) async {
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final String body = jsonEncode(data);
  final WebsiteJsonPoster? poster = websiteJsonPoster;
  if (poster != null) {
    try {
      await poster(
        pageUrl: 'https://www.fanbox.cc/',
        url: 'https://api.fanbox.cc$path',
        body: body,
        csrfTokenFromPage: true,
        seedCookies: fanboxHiddenSeedCookies(headers),
        // §1206 sibling: same poster, same storage seed.
        seedWebStorage: customHostWebStorageRawEntries(headers),
      ).timeout(const Duration(seconds: 60));
      return;
    } on Object {
      if (cookie == null) {
        throw FanboxSessionException(
          'FANBOX could not $action with the connected '
          'website session. Reconnect FANBOX and sign in '
          'on FANBOX itself with the same Pixiv account.',
        );
      }
      // Fall through to the saved-cookie Dio write below.
    }
  }
  if (cookie == null) {
    throw FanboxSessionException(
      'Connect the FANBOX website session (its own link '
      'in Edit account) and sign in on FANBOX itself '
      'with the same account to $action on FANBOX.',
    );
  }
  final Dio client = dio ?? Dio();
  final Response page = await client.get(
    'https://www.fanbox.cc/',
    options: Options(
      responseType: ResponseType.plain,
      headers: {
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9,ja;q=0.8',
        'User-Agent':
            philomenaBrowserUserAgent(headers) ?? fanboxBrowserUserAgent,
        'Cookie': cookie,
      },
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  final String? csrf = RegExp(
    r'"csrfToken":"([^"]+)"',
  ).firstMatch(page.data?.toString() ?? '')?.group(1);
  if (csrf == null) {
    throw const FanboxSessionException(
      'FANBOX session expired: reconnect the FANBOX website '
      'session (its own link in Edit account) and sign in '
      'on FANBOX itself with the same account.',
    );
  }
  final Response response = await client.post(
    'https://api.fanbox.cc$path',
    data: body,
    options: Options(
      responseType: ResponseType.plain,
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json, text/plain, */*',
        'Accept-Language': 'en-US,en;q=0.9,ja;q=0.8',
        'Origin': 'https://www.fanbox.cc',
        'Referer': 'https://www.fanbox.cc/',
        'sec-fetch-dest': 'empty',
        'sec-fetch-mode': 'cors',
        'sec-fetch-site': 'same-site',
        'User-Agent':
            philomenaBrowserUserAgent(headers) ?? fanboxBrowserUserAgent,
        'Cookie': cookie,
        'x-csrf-token': csrf,
      },
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  if (response.statusCode != 200) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw FanboxSessionException(
        'FANBOX rejected the connected website session '
        '(HTTP ${response.statusCode}). Reconnect FANBOX '
        'and sign in on FANBOX itself with the same '
        'Pixiv account to $action.',
      );
    }
    throw FanboxException(
      'FANBOX $action failed (HTTP ${response.statusCode}).',
    );
  }
}

/// §342 FANBOX likes are one-way (Okami 2026-12-14):
/// FANBOX lets you like a post but not remove the like,
/// so no unlike route exists or is invented.
const String fanboxLikeOneWayMessage =
    "Liked on FANBOX — FANBOX doesn't allow removing likes";

/// Likes one FANBOX post (`post.likePost`, HAR 2026-12-11).
/// One-way (§342): there is no unlike.
Future<void> likeFanboxPost(
  String postId, {
  Dio? dio,
  Map<String, String>? headers,
}) => _fanboxGate(
  () => _fanboxPost(
    '/post.likePost',
    {'postId': postId},
    dio: dio,
    headers: headers,
    action: 'like posts',
  ),
);

/// Follow/unfollow one FANBOX creator for real
/// (`follow.create` / `follow.delete` with
/// `creatorUserId`; follow HAR fanbox_follow-recommended,
/// unfollow §340 HAR 2026-12-14 fanbox-follow-unfollow,
/// both answering 200). Post likes stay one-way (§342).
Future<void> setFanboxCreatorFollow(
  FanboxCreator creator, {
  required bool follow,
  Dio? dio,
  Map<String, String>? headers,
}) {
  if (creator.userId.isEmpty) {
    throw FanboxException(
      'FANBOX served no user id for @${creator.creatorId}, '
      'so they cannot be ${follow ? 'followed' : 'unfollowed'} '
      'from here.',
    );
  }
  return _fanboxGate(
    () => _fanboxPost(
      follow ? '/follow.create' : '/follow.delete',
      {'creatorUserId': creator.userId},
      dio: dio,
      headers: headers,
      action: follow ? 'follow creators' : 'unfollow creators',
    ),
  );
}

Future<void> followFanboxCreator(
  FanboxCreator creator, {
  Dio? dio,
  Map<String, String>? headers,
}) => setFanboxCreatorFollow(creator, follow: true, dio: dio, headers: headers);

Future<void> unfollowFanboxCreator(
  FanboxCreator creator, {
  Dio? dio,
  Map<String, String>? headers,
}) =>
    setFanboxCreatorFollow(creator, follow: false, dio: dio, headers: headers);

/// General FANBOX post search (Okami 2026-12-11: posts can be
/// searched in general, even from creators not followed):
/// `post.listTagged?tag=<query>` (search HAR), expanded with
/// the first matching tags from `tag.search` when the exact
/// tag serves nothing. Public/restricted handling is the same
/// Card mapping as every FANBOX list.
Future<List<FeedItem>> searchFanboxPosts(
  String query, {
  Dio? dio,
  Map<String, String>? headers,
}) async {
  // §156: no family-gate queue. §182 (phone 2026-12-12):
  // user search worked while post search did not, and
  // Follows still failed after reconnecting — the saved
  // cookie is not recognized by Dio on the signed surfaces,
  // so post search falls back to the signed hidden WebView
  // (the §123 Follows/New pattern) when Dio is rejected or
  // serves no items, instead of showing nothing.
  final String? cookie = pixivFamilyCookieHeader(headers, 'api.fanbox.cc');
  final Dio client = dio ?? Dio();
  final String q = query.trim();

  Future<Object?> getWithWebViewFallback(
    String path,
    Map<String, Object?> query,
  ) async {
    final String webPath =
        '$path?${query.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent('${e.value}')}').join('&')}';
    try {
      final Object? payload = await _fanboxGet(
        client,
        path,
        query: query,
        cookie: cookie,
        headers: headers,
      );
      final Object? body = payload is Map ? payload['body'] : null;
      final bool empty =
          body == null ||
          (body is List && body.isEmpty) ||
          (body is Map &&
              ((body['items'] as List?)?.isEmpty ?? true) &&
              ((body['posts'] as List?)?.isEmpty ?? true));
      if (!empty) return payload;
      return await _fanboxWebViewJson(webPath, headers: headers) ?? payload;
    } on FanboxException {
      final Object? webPayload = await _fanboxWebViewJson(webPath, headers: headers);
      if (webPayload == null) rethrow;
      return webPayload;
    }
  }

  Future<List<FeedItem>> tagged(String tag) async {
    final Object? payload = await getWithWebViewFallback('/post.listTagged', {
      'tag': tag,
    });
    return fanboxFeedItemsFromJson(payload, creatorId: '')
        .map(
          (item) => item.copyWith(
            feedTitle: '$fanboxFeedTitle #$tag',
            feedUrl: fanboxTagFeedUrl(tag),
          ),
        )
        .toList();
  }

  List<FeedItem> items = await tagged(q);
  if (items.isEmpty) {
    final Object? payload = await getWithWebViewFallback('/tag.search', {
      'q': q,
    });
    final Object? body = payload is Map ? payload['body'] : null;
    final List<String> tags = [
      for (final Object? e in (body as List?) ?? const [])
        if (e is Map && _string(e['value']).isNotEmpty) _string(e['value']),
    ].take(3).toList();
    final Set<String> seen = {};
    items = [];
    for (final String tag in tags) {
      items.addAll((await tagged(tag)).where((i) => seen.add(i.link)));
    }
  }
  items.sort(
    (a, b) =>
        (b.published ?? DateTime(0)).compareTo(a.published ?? DateTime(0)),
  );
  return items;
}
