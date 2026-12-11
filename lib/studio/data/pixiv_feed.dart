import 'dart:convert';

import 'package:dio/dio.dart';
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
/// the same `/rss` suffix on `/ja/`. No session needed;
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

/// Feed items from a stacc activity JSON payload (HAR
/// 2026-12-10): timeline order, status type/poster, illust
/// title/thumbnail. One item per artwork, deduped.
List<FeedItem> pixivFeedItemsFromJson(
  Map<String, dynamic> json, {
  PixivFeedVariant variant = _allVariant,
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
    if (illustId <= 0 || !seen.add(illustId)) return;
    final Map<String, dynamic> illust = _map(illusts['$illustId']);
    final String title = (illust['title'] as String?)?.trim() ?? '';
    final Map<String, dynamic> urls = _map(illust['url']);
    final String? image =
        (urls['240'] as String?) ??
        (urls['m'] as String?) ??
        (urls['s'] as String?);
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
Future<List<FeedItem>> fetchPixivFeed({
  required Map<String, String>? headers,
  Dio? dio,
  PixivFeedVariant variant = _allVariant,
}) async {
  if (!hasPixivSession(headers)) {
    throw const PixivException(
      'Sign in to Pixiv first: the Pixiv feed (stacc) is '
      'personal and needs your saved website session.',
    );
  }
  final Dio client = dio ?? Dio();
  final String? cookie = headers?['Cookie'] ?? headers?['cookie'];
  Future<Response> get(String url) async {
    try {
      return await client.get(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'Referer': '$pixivBaseUrl/',
            if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status == 403) {
        throw const PixivChallengeException(
          pixivChallengeHelp,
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

  final Response page = await get('$pixivBaseUrl${variant.path}?mode=unify');
  final String html = page.data?.toString() ?? '';
  if (isPixivChallengeHtml(html) || page.statusCode == 403) {
    throw PixivChallengeException(
      pixivChallengeHelp,
      isPixivChallengeHtml(html) ? 'challenge-page' : 'http-403',
      page.statusCode,
    );
  }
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
  if (token == null || tt == null || sid == null) {
    final List<FeedItem> items = pixivFeedItemsFromHtml(html);
    if (items.isNotEmpty) return items;
    throw const PixivException(
      'Pixiv feed (stacc) served no activity with the saved '
      'session. Refresh the Pixiv website session and try again.',
    );
  }
  final String activityPath = variant.path == '/stacc'
      ? '/stacc/my/home/all/activity'
      : variant.path;
  final Response response = await get(
    '$pixivBaseUrl$activityPath/$sid/.json'
    '?mode=unify&unify_token=${Uri.encodeQueryComponent(token)}'
    '&tt=${Uri.encodeQueryComponent(tt)}',
  );
  final Object? data = response.data;
  final Map<String, dynamic> json = data is Map
      ? _map(data)
      : data is String
      ? _map(jsonDecode(data))
      : const {};
  final List<FeedItem> items = pixivFeedItemsFromJson(json, variant: variant);
  if (items.isEmpty) {
    // Combine old and new: keep the HTML parse as fallback.
    final List<FeedItem> htmlItems = pixivFeedItemsFromHtml(html);
    if (htmlItems.isNotEmpty) return htmlItems;
    throw const PixivException(
      'Pixiv feed (stacc) served no activity with the saved '
      'session. Refresh the Pixiv website session and try again.',
    );
  }
  return items;
}
