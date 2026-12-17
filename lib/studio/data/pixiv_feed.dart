import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';

/// Pixiv personal feed (`/stacc/`, Okami 2026-12-10).
/// Contract from HAR 2026-12-10 (pixiv-feed*.har): the stacc
/// page is a shell carrying unify_token/tt/max_sid; activity
/// loads as JSON from `<path>/activity/<sid>/.json?mode=unify`
/// with stacc.timeline/status/illust/user maps. The HTML
/// alone carries no artwork links, so parsing it (the old
/// approach) could never work.
const String pixivFeedUrl = 'pixiv://stacc';
const String pixivFeedTitle = 'Pixiv feed';

/// One stacc variant: virtual URL, title and page path.
class PixivFeedVariant {
  const PixivFeedVariant(this.id, this.title, this.path, this.description);
  final String id;
  final String title;
  final String path;
  final String description;
  String get url => id == 'all' ? pixivFeedUrl : 'pixiv://stacc/$id';
}

const List<PixivFeedVariant> pixivFeedVariants = [
  PixivFeedVariant(
    'all',
    pixivFeedTitle,
    '/stacc',
    'Your Pixiv feed (stacc): activity from users you follow. '
        'Items open the work in Gallery.',
  ),
  PixivFeedVariant(
    'following',
    'Pixiv feed (Following)',
    '/stacc/my/home/favorite/activity',
    'Pixiv feed filtered to favorite/followed users.',
  ),
  PixivFeedVariant(
    'everyone',
    'Pixiv feed (Everyone)',
    '/stacc/p/activity',
    'Pixiv feed activity from everyone.',
  ),
  PixivFeedVariant(
    'mine',
    'Pixiv feed (Mine)',
    '/stacc/my/home/self/activity',
    'Your own Pixiv feed activity.',
  ),
];

PixivFeedVariant? pixivFeedVariantForUrl(String url) {
  for (final PixivFeedVariant variant in pixivFeedVariants) {
    if (variant.url == url) return variant;
  }
  return null;
}

/// pixivision (Okami 2026-12-10): Pixiv's public editorial
/// magazine. It serves a public RSS 2.0 feed per section
/// (verified shape: `/en/t/<tag>/rss` channels with article
/// items linking `/en/a/<id>`); the Japanese home feed is
/// the same `/rss` suffix on `/ja/`. pixivision signs in
/// with the Pixiv account like FANBOX/BOOTH (Okami
/// 2026-12-11), but its RSS/articles are public, so no
/// cookie is sent and no separate login is ever asked;
/// items are article Cards, and Pixiv artwork links inside
/// an article resolve in the app like any Pixiv link.
const String pixivisionFeedUrl = 'https://www.pixivision.net/ja/rss';
const String pixivisionFeedTitle = 'pixivision (Japanese)';
const String pixivisionEnFeedUrl = 'https://www.pixivision.net/en/rss';
const String pixivisionEnFeedTitle = 'pixivision (English)';
const String pixivisionInterviewFeedUrl =
    'https://www.pixivision.net/en/c/interview/rss';
const String pixivisionInterviewFeedTitle = 'pixivision Interview (English)';
const String pixivisionIllustrationFeedUrl =
    'https://www.pixivision.net/en/c/illustration/rss';
const String pixivisionIllustrationFeedTitle =
    'pixivision Illustration (English)';
const String pixivisionMangaFeedUrl =
    'https://www.pixivision.net/en/c/manga/rss';
const String pixivisionMangaFeedTitle = 'pixivision Manga (English)';
const String pixivisionNovelsFeedUrl =
    'https://www.pixivision.net/en/c/novels/rss';
const String pixivisionNovelsFeedTitle = 'pixivision Novels (English)';
const String pixivisionHowToDrawFeedUrl =
    'https://www.pixivision.net/en/c/how-to-draw/rss';
const String pixivisionHowToDrawFeedTitle = 'pixivision How to Draw (English)';
const String pixivisionDrawStepByStepFeedUrl =
    'https://www.pixivision.net/en/c/draw-step-by-step/rss';
const String pixivisionDrawStepByStepFeedTitle =
    'pixivision Draw Step by Step (English)';
const String pixivisionTexturesFeedUrl =
    'https://www.pixivision.net/en/c/textures/rss';
const String pixivisionTexturesFeedTitle = 'pixivision Textures (English)';
const String pixivisionColumnFeedUrl =
    'https://www.pixivision.net/en/c/column/rss';
const String pixivisionColumnFeedTitle = 'pixivision Column (English)';
const String pixivisionNewsFeedUrl = 'https://www.pixivision.net/en/c/news/rss';
const String pixivisionNewsFeedTitle = 'pixivision News (English)';

/// RSS URL for a pasted pixivision link (home, tag or category page),
/// or null for anything else.
String? pixivisionFeedUrlFromInput(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null) return null;
  String host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  if (host != 'pixivision.net') return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return pixivisionFeedUrl;
  if (segments.length == 1 &&
      RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first)) {
    return 'https://www.pixivision.net/${segments.first}/rss';
  }
  if (segments.last == 'rss') {
    return 'https://www.pixivision.net/${segments.join('/')}';
  }
  // Tag/category pages serve their own RSS at `<page>/rss`
  // (e.g. `/en/c/interview/rss`, verified public 2026-12-10).
  if (segments.length >= 3 && (segments[1] == 't' || segments[1] == 'c')) {
    return 'https://www.pixivision.net/${segments.join('/')}/rss';
  }
  return null;
}

/// Virtual feed URL for a pasted Pixiv stacc link, or null.
String? pixivFeedUrlFromInput(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !isPixivHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 &&
      RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first)) {
    segments.removeAt(0);
  }
  if (segments.isEmpty || segments.first != 'stacc') return null;
  final String path = '/${segments.join('/')}';
  for (final PixivFeedVariant variant in pixivFeedVariants) {
    if (variant.path == path) return variant.url;
  }
  return pixivFeedUrl;
}

/// §546: Pixiv serves an "unavailable" placeholder image
/// (s.pximg.net limit_*/no_image) as the thumbnail of a
/// restricted work (e.g. R-18 artwork 133288022 in the
/// feed). That placeholder is not the work's image: it
/// must never paint as the card cover. The real thumbnail
/// comes from the signed illust detail instead
/// ([enrichPixivFeedThumbnails]); without a session the
/// card honestly carries no image.
bool isPixivPlaceholderImageUrl(String? url) {
  final String value = (url ?? '').trim().toLowerCase();
  if (value.isEmpty) return true;
  final Uri? uri = Uri.tryParse(value);
  if (uri == null) return true;
  if (uri.host == 's.pximg.net') return true;
  return uri.path.contains('limit_') ||
      uri.path.contains('no_image') ||
      uri.path.contains('unavailable');
}

String? _realPixivImage(Object? value) {
  final String? url = value is String ? value.trim() : null;
  return isPixivPlaceholderImageUrl(url) ? null : url;
}

String _text(String html) => html
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Parses stacc page HTML into feed items: one per artwork
/// entry in served order (deduped), thumbnail from the
/// served pximg URL, title from the entry text/alt.
List<FeedItem> pixivFeedItemsFromHtml(String html) {
  final Map<int, String> thumbs = {};
  for (final RegExpMatch match in RegExp(
    r'https://i\.pximg\.net/[^"\\\s<>]+?/(\d+)_p\d+[^"\\\s<>]*',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id != null) thumbs.putIfAbsent(id, () => match.group(0)!);
  }
  final List<FeedItem> items = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(
    r'href="(?:https://www\.pixiv\.net)?(?:/[a-z]{2})?/artworks/(\d+)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id == null || !seen.add(id)) continue;
    final String inner = match.group(2) ?? '';
    String title = _text(inner);
    if (title.isEmpty) {
      title =
          RegExp(r'alt="([^"]*)"').firstMatch(inner)?.group(1)?.trim() ?? '';
    }
    items.add(
      FeedItem(
        title: title.isEmpty ? 'Pixiv artwork $id' : title,
        link: pixivArtworkUrl(id),
        imageUrl: thumbs[id],
        feedTitle: pixivFeedTitle,
        feedUrl: pixivFeedUrl,
      ),
    );
  }
  return items;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

const PixivFeedVariant _allVariant = PixivFeedVariant(
  'all',
  pixivFeedTitle,
  '/stacc',
  '',
);

/// Pixiv user ids blocked in a local denylist: the
/// canonical `user:!<id>` Block form and the legacy
/// `user:<id>` it used to write.
Set<int> pixivBlockedUserIds(Iterable<String> denylist) => {
  for (final String entry in denylist)
    if (RegExp(r'^user:!?\d+$').hasMatch(entry.trim().toLowerCase()))
      int.parse(
        entry
            .trim()
            .toLowerCase()
            .replaceFirst('user:', '')
            .replaceFirst('!', ''),
      ),
};

/// Feed items from a stacc activity JSON payload (HAR
/// 2026-12-10): timeline order, status type/poster, illust
/// title/thumbnail. One item per artwork, deduped.
/// Activity by a locally blocked user ([blockedUserIds],
/// the shared Pixiv general/R-18 denylist) is dropped, so
/// Block hides the user in the feed as in Gallery.
List<FeedItem> pixivFeedItemsFromJson(
  Map<String, dynamic> json, {
  PixivFeedVariant variant = _allVariant,
  Set<int> blockedUserIds = const {},
}) {
  final Map<String, dynamic> stacc = _map(json['stacc']);
  final Map<String, dynamic> illusts = _map(stacc['illust']);
  final Map<String, dynamic> users = _map(stacc['user']);
  final Map<String, dynamic> statuses = _map(stacc['status']);
  final Map<String, dynamic> timeline = _map(stacc['timeline']);
  final List<MapEntry<String, dynamic>> ordered = timeline.entries.toList()
    ..sort(
      (a, b) => (int.tryParse(b.key) ?? 0).compareTo(int.tryParse(a.key) ?? 0),
    );
  final List<FeedItem> items = [];
  final Set<int> seen = {};
  void addStatus(Map<String, dynamic> status) {
    final int illustId = int.tryParse('${status['ref_illust'] ?? ''}') ?? 0;
    if (illustId <= 0 || seen.contains(illustId)) return;
    final Map<String, dynamic> illust = _map(illusts['$illustId']);
    // Blocked author: the poster of an add_illust status is
    // the author; an illust author id, when served, covers
    // bookmark activity by someone else too.
    final int posterUserId = int.tryParse('${status['post_user'] ?? ''}') ?? 0;
    final int illustUserId =
        int.tryParse(
          '${illust['user_id'] ?? illust['userId'] ?? illust['author_id'] ?? ''}',
        ) ??
        0;
    if (blockedUserIds.contains(posterUserId) ||
        blockedUserIds.contains(illustUserId)) {
      seen.add(illustId);
      return;
    }
    final String title = (illust['title'] as String?)?.trim() ?? '';
    // Hard prohibited category (Okami, 2026-12-12): a
    // minor signal in the title/tags with an R-18
    // restriction or sexual signal never paints in feeds.
    final String tagText = switch (illust['tags']) {
      final List<dynamic> list => list.join(' '),
      final Map<dynamic, dynamic> map => map.keys.join(' '),
      final String text => text,
      _ => '',
    };
    final int restrict =
        int.tryParse('${illust['x_restrict'] ?? illust['restrict'] ?? ''}') ??
        0;
    if ((hasMinorSignal(title, prose: true) || hasMinorSignal(tagText)) &&
        (restrict > 0 || hasSexualSignal(title) || hasSexualSignal(tagText))) {
      seen.add(illustId);
      return;
    }
    seen.add(illustId);
    final Map<String, dynamic> urls = _map(illust['url']);
    // §546: first REAL thumbnail among the served sizes;
    // an unavailable placeholder never becomes the cover.
    final String? image =
        _realPixivImage(urls['240']) ??
        _realPixivImage(urls['m']) ??
        _realPixivImage(urls['s']) ??
        _realPixivImage(urls['128']) ??
        _realPixivImage(illust['url']);
    final String posterId = '${status['post_user'] ?? ''}';
    final String poster =
        (_map(users[posterId])['name'] as String?)?.trim() ?? '';
    final String type = '${status['type'] ?? ''}';
    final String action = switch (type) {
      'add_illust' => 'posted',
      'add_bookmark' => 'bookmarked',
      _ => type.replaceAll('_', ' '),
    };
    items.add(
      FeedItem(
        title: title.isEmpty ? 'Pixiv artwork $illustId' : title,
        link: pixivArtworkUrl(illustId),
        summary: [
          if (poster.isNotEmpty) poster,
          if (action.isNotEmpty) action,
        ].join(' · '),
        imageUrl: image,
        published: DateTime.tryParse('${status['post_date'] ?? ''}'),
        // §546: x_restrict is the work's rating — an R-18
        // feed item is marked NSFW like everywhere else.
        nsfw: restrict > 0,
        feedTitle: variant.title,
        feedUrl: variant.url,
      ),
    );
  }

  for (final MapEntry<String, dynamic> entry in ordered) {
    final Map<String, dynamic> ref = _map(entry.value);
    final Map<String, dynamic> status = _map(statuses['${ref['id']}']);
    if (status.isNotEmpty) addStatus(status);
  }
  if (items.isEmpty) {
    for (final Object? raw in statuses.values) {
      addStatus(_map(raw));
    }
  }
  return items;
}

/// Fetches one stacc variant with the saved session: page
/// shell for unify_token/tt/max_sid, then the activity JSON.
/// Tokens are transient and never stored or reported.
///
/// Transport matches Gallery (Okami 2026-12-11: every variant
/// card said "bot check, sign in" although a session was
/// saved): the caller passes the identity's own Dio
/// (`createDefaultDio` — captured browser agent, dart:io
/// adapter, transport-strip retry), and this fetch adds the
/// same browser-shaped headers the Gallery interceptor adds.
/// A challenged signed read retries once without the
/// Cloudflare transport cookies (a clearance minted on
/// accounts.pixiv.net replayed to www answers with a fresh
/// check); the public Everyone variant may then fall back to
/// a real guest, while the personal variants never do —
/// guest has no Following/Mine activity to serve. With a
/// session saved the error says to refresh it, never to sign
/// in as if there were none.
Future<List<FeedItem>> fetchPixivFeed({
  required Map<String, String>? headers,
  Dio? dio,
  PixivFeedVariant variant = _allVariant,
  Set<int> blockedUserIds = const {},
}) => pixivFamilyGate(() async {
  try {
    final List<FeedItem> items = await _fetchPixivFeed(
      headers: headers,
      dio: dio,
      variant: variant,
      blockedUserIds: blockedUserIds,
    );
    return await enrichPixivFeedThumbnails(items, headers: headers, dio: dio);
  } on PixivChallengeException {
    // Dio stayed walled even signed (phone 2026-12-12,
    // after the §64/§65 ladder) while Gallery Pixiv works
    // with the same session: read stacc in the hidden
    // WebView instead, whose cookie store holds the
    // captured session and whose clearance is live — the
    // same fallback FurAffinity/Fimfiction reads use.
    // Nothing is auto-saved; a WebView challenge rethrows
    // the honest bot-check error.
    final List<FeedItem>? items = await _fetchPixivFeedWebView(
      variant: variant,
      blockedUserIds: blockedUserIds,
    );
    if (items != null && items.isNotEmpty) {
      return enrichPixivFeedThumbnails(items, headers: headers, dio: dio);
    }
    rethrow;
  }
});

/// §546: items whose stacc thumbnail was Pixiv's
/// unavailable placeholder (restricted works) get their
/// real thumbnail from the signed illust detail — the
/// same ajax Gallery reads. Guest/no session: the item
/// keeps no image instead of the placeholder. One failed
/// detail never drops the item; bounded and parallel.
Future<List<FeedItem>> enrichPixivFeedThumbnails(
  List<FeedItem> items, {
  required Map<String, String>? headers,
  Dio? dio,
}) async {
  if (!hasPixivSession(headers)) return items;
  final List<int> missing = [
    for (int i = 0; i < items.length; i++)
      if (isPixivPlaceholderImageUrl(items[i].imageUrl)) i,
  ];
  if (missing.isEmpty) return items;
  final Dio client = dio ?? Dio();
  final String? cookie = pixivFamilyCookieHeader(headers, 'www.pixiv.net');
  final List<FeedItem> out = [...items];
  await Future.wait([
    for (final int index in missing.take(24))
      () async {
        final List<String> segments =
            Uri.tryParse(items[index].link)?.pathSegments ?? const [];
        final int? id = segments.isEmpty ? null : int.tryParse(segments.last);
        if (id == null) return;
        try {
          final Response response = await client.get(
            '$pixivBaseUrl/ajax/illust/$id',
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                'Referer': pixivArtworkUrl(id),
                'Accept': 'application/json',
                'X-Requested-With': 'XMLHttpRequest',
                'User-Agent':
                    philomenaBrowserUserAgent(headers) ??
                    browserUserAgentForPlatform,
                if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
              },
              validateStatus: (status) => status != null && status < 500,
              // §559: same signed-detail rule as Gallery —
              // guest R-18 detail has no original image.
              extra: const {'pixivNoGuestFallback': true},
            ),
          );
          final Object? data = response.data;
          final Map<String, dynamic> json = data is Map
              ? _map(data)
              : data is String
              ? _map(jsonDecode(data))
              : const {};
          final Map<String, dynamic> body = _map(json['body']);
          final Map<String, dynamic> urls = _map(body['urls']);
          final String? image =
              _realPixivImage(urls['small']) ??
              _realPixivImage(urls['thumb']) ??
              _realPixivImage(urls['regular']) ??
              _realPixivImage(urls['mini']);
          if (image == null) return;
          final int restrict = int.tryParse('${body['xRestrict'] ?? ''}') ?? 0;
          out[index] = items[index].copyWith(
            imageUrl: image,
            nsfw: items[index].nsfw || restrict > 0,
          );
        } on Object {
          // Keep the honest no-image card.
        }
      }(),
  ]);
  return out;
}

/// stacc through the hidden WebView: page shell for
/// unify_token/tt/max_sid, then the activity JSON document
/// (rendered as text), parsed with the same parser.
Future<List<FeedItem>?> _fetchPixivFeedWebView({
  required PixivFeedVariant variant,
  Set<int> blockedUserIds = const {},
}) async {
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  try {
    final String html = await reader(
      host: 'www.pixiv.net',
      url: '$pixivBaseUrl${variant.path}?mode=unify',
    );
    if (html.isEmpty || isPixivChallengeHtml(html)) return null;
    final ({String token, String tt, String sid})? shell =
        pixivStaccShellTokens(html);
    if (shell == null) {
      final List<FeedItem> items = pixivFeedItemsFromHtml(html);
      return items.isEmpty ? null : items;
    }
    final String activityPath = variant.path == '/stacc'
        ? '/stacc/my/home/all/activity'
        : variant.path;
    final String document = await reader(
      host: 'www.pixiv.net',
      url:
          '$pixivBaseUrl$activityPath/${shell.sid}/.json'
          '?mode=unify&unify_token=${Uri.encodeQueryComponent(shell.token)}'
          '&tt=${Uri.encodeQueryComponent(shell.tt)}',
    );
    final Map<String, dynamic>? json = pixivJsonFromDocument(document);
    if (json == null) return null;
    final List<FeedItem> items = pixivFeedItemsFromJson(
      json,
      variant: variant,
      blockedUserIds: blockedUserIds,
    );
    return items.isEmpty ? null : items;
  } on Object {
    return null;
  }
}

/// unify_token/tt/max_sid from a stacc shell page, or null.
({String token, String tt, String sid})? pixivStaccShellTokens(String html) {
  final String? token = RegExp(
    r'unify_token["'
    "'"
    r']?\s*[:=]\s*["'
    "'"
    r']([^"'
    "'"
    r']+)',
  ).firstMatch(html)?.group(1);
  final String? tt = RegExp(
    r'name="tt"[^>]*value="([^"]*)"',
  ).firstMatch(html)?.group(1);
  final String? sid = RegExp(
    r'max_sid["'
    "'"
    r']?\s*[:=]\s*["'
    "'"
    r']?(\d+)',
  ).firstMatch(html)?.group(1);
  if (token == null || tt == null || sid == null) return null;
  return (token: token, tt: tt, sid: sid);
}

/// JSON object rendered as a browser document (activity
/// `.json` opened top-level shows in a `<pre>`), or null.
Map<String, dynamic>? pixivJsonFromDocument(String document) {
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
    final Object? decoded = jsonDecode(text);
    return decoded is Map ? _map(decoded) : null;
  } on FormatException {
    return null;
  }
}

Future<List<FeedItem>> _fetchPixivFeed({
  required Map<String, String>? headers,
  Dio? dio,
  PixivFeedVariant variant = _allVariant,
  Set<int> blockedUserIds = const {},
}) async {
  final bool signed = hasPixivSession(headers);
  final bool guestOk = variant.id == 'everyone';
  if (!signed && !guestOk) {
    throw const PixivException(
      'Sign in to Pixiv first: the Pixiv feed (stacc) is '
      'personal and needs your saved website session.',
    );
  }
  final Dio client = dio ?? Dio();
  // Host-scoped family cookie: FANBOX/BOOTH session cookies
  // in the jar never travel to pixiv.net (the raw jar did).
  final String? cookie = pixivFamilyCookieHeader(headers, 'www.pixiv.net');
  final String? browserAgent = philomenaBrowserUserAgent(headers);
  bool challenged(Response response) =>
      response.statusCode == 403 ||
      isPixivChallengeHtml(response.data?.toString() ?? '');

  Future<Response> get(String url, {String? cookieOverride}) async {
    final bool ajax = url.contains('.json');
    try {
      return await client.get(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            // Header shape from pixiv-feeds.har (2026-12-11,
            // Mine + two pagination pages, all 200): the
            // activity JSON is an XHR from the stacc page
            // itself, not a bare fetch from the site root —
            // the root Referer, no X-Requested-With and a
            // plain `application/json` Accept were the shape
            // the phone's bot check answered.
            'Referer': ajax
                ? '$pixivBaseUrl${variant.path}?mode=unify'
                : '$pixivBaseUrl/stacc',
            'Accept-Language':
                'es-MX,es-US;q=0.9,es;q=0.8,en-US;q=0.7,en;q=0.6',
            'Accept': ajax
                ? 'application/json, text/javascript, */*; q=0.01'
                : 'text/html,application/xhtml+xml,application/xml;'
                      'q=0.9,image/avif,image/webp,*/*;q=0.8',
            if (ajax) 'X-Requested-With': 'XMLHttpRequest',
            'sec-fetch-dest': ajax ? 'empty' : 'document',
            'sec-fetch-mode': ajax ? 'cors' : 'navigate',
            'sec-fetch-site': 'same-origin',
            if (!ajax) 'sec-fetch-user': '?1',
            if (!ajax) 'Upgrade-Insecure-Requests': '1',
            'User-Agent': browserAgent ?? browserUserAgentForPlatform,
            if ((cookieOverride ?? cookie)?.isNotEmpty ?? false)
              'Cookie': cookieOverride ?? cookie,
          },
          extra: {
            // Personal stacc has no guest equivalent; only
            // Everyone may use the interceptor's guest retry.
            if (!guestOk) 'pixivNoGuestFallback': true,
            // Explicit cookie (stripped/guest retry) must not be
            // re-scoped from the stored jar by the family
            // interceptor — that restored the transport
            // clearance and every variant stayed bot-checked
            // (phone 2026-12-11, Everyone included).
            if (cookieOverride != null) 'pixivTransportRetry': true,
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status == 403) {
        throw PixivChallengeException(
          signed ? pixivChallengeWithSessionHelp : pixivChallengeHelp,
          'http-403',
          403,
        );
      }
      throw PixivException(
        'Could not reach Pixiv${status != null ? ' (HTTP $status)' : ''}. '
        'Check your connection and try again.',
        statusCode: status,
      );
    }
  }

  Future<Response> getWithFallback(String url) async {
    Response response;
    try {
      response = await get(url);
    } on PixivException {
      // Everyone is public: a network-level failure of the
      // signed transport (phone 2026-12-11: "Could not reach
      // Pixiv" while the personal variants got the bot check)
      // still gets the real-guest retry below.
      if (!guestOk || !signed) rethrow;
      response = await get(url, cookieOverride: '');
      if (!challenged(response)) return response;
      throw PixivChallengeException(
        pixivChallengeHelp,
        'http-403',
        response.statusCode,
      );
    }
    if (!challenged(response)) return response;
    // Strip-and-retry, like Gallery: only the transport
    // cookies go, the session cookie stays.
    final String? stripped = cookieHeaderWithoutPixivTransport(cookie);
    if (stripped != null && stripped.isNotEmpty) {
      response = await get(url, cookieOverride: stripped);
      if (!challenged(response)) return response;
    }
    // Session-only retry: drop every harvested non-session
    // cookie, keep the signed PHPSESSID (personal variants
    // included — this is still the signed read, not guest).
    final String? sessionOnly = pixivSessionOnlyCookieHeader(cookie);
    if (sessionOnly != null && sessionOnly != cookie) {
      response = await get(url, cookieOverride: sessionOnly);
      if (!challenged(response)) return response;
    }
    if (guestOk && signed) {
      // Everyone is public: a real guest (no captured
      // cookies at all) passes where the signed transport
      // is challenged. The stored session is untouched.
      response = await get(url, cookieOverride: '');
      if (!challenged(response)) return response;
    }
    throw PixivChallengeException(
      signed ? pixivChallengeWithSessionHelp : pixivChallengeHelp,
      isPixivChallengeHtml(response.data?.toString() ?? '')
          ? 'challenge-page'
          : 'http-403',
      response.statusCode,
    );
  }

  final Response page = await getWithFallback(
    '$pixivBaseUrl${variant.path}?mode=unify',
  );
  final String html = page.data?.toString() ?? '';
  final ({String token, String tt, String sid})? shell = pixivStaccShellTokens(
    html,
  );
  if (shell == null) {
    final List<FeedItem> items = pixivFeedItemsFromHtml(html);
    if (items.isNotEmpty) return items;
    throw PixivException(
      signed
          ? 'Pixiv feed (stacc) served no activity with the '
                'saved session. Refresh the Pixiv website '
                'session and try again.'
          : 'Pixiv feed (stacc) served no public activity. '
                'Sign in to Pixiv for the personal feed.',
    );
  }
  final String activityPath = variant.path == '/stacc'
      ? '/stacc/my/home/all/activity'
      : variant.path;
  final Response response = await getWithFallback(
    '$pixivBaseUrl$activityPath/${shell.sid}/.json'
    '?mode=unify&unify_token=${Uri.encodeQueryComponent(shell.token)}'
    '&tt=${Uri.encodeQueryComponent(shell.tt)}',
  );
  final Object? data = response.data;
  final Map<String, dynamic> json = data is Map
      ? _map(data)
      : data is String
      ? _map(jsonDecode(data))
      : const {};
  final List<FeedItem> unfiltered = pixivFeedItemsFromJson(
    json,
    variant: variant,
  );
  final List<FeedItem> items = blockedUserIds.isEmpty
      ? unfiltered
      : pixivFeedItemsFromJson(
          json,
          variant: variant,
          blockedUserIds: blockedUserIds,
        );
  if (items.isEmpty) {
    // Everything served was by blocked users: an honest
    // empty feed. The HTML fallback carries no author, so
    // it would resurrect exactly those works.
    if (unfiltered.isNotEmpty) return items;
    // Combine old and new: keep the HTML parse as fallback.
    final List<FeedItem> htmlItems = pixivFeedItemsFromHtml(html);
    if (htmlItems.isNotEmpty) return htmlItems;
    throw PixivException(
      signed
          ? 'Pixiv feed (stacc) served no activity with the '
                'saved session. Refresh the Pixiv website '
                'session and try again.'
          : 'Pixiv feed (stacc) served no public activity. '
                'Sign in to Pixiv for the personal feed.',
    );
  }
  return items;
}
