import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Fetches RSS/Atom feeds over plain HTTP. No account, no key,
/// no background refresh: the Feeds page calls [fetchFeed] when
/// the user opens it or taps refresh, one request per subscribed
/// feed, and only the items are kept in memory (nothing is
/// written to the database — the subscription itself is the only
/// stored row).
///
/// An optional Dio can be injected so tests can answer with
/// fixtures instead of the network. Failures surface as
/// [FeedParseException] with a message the UI shows as-is (see
/// [parseFeedXml]).
class FeedClient {
  FeedClient({Dio? dio}) : _dio = dio ?? _defaultDio();

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      responseType: ResponseType.plain,
    ),
  );

  final Dio _dio;

  Future<FeedParseResult> fetchFeed(String url) async {
    final Response<String> response;
    try {
      response = await _dio.get<String>(url);
    } on DioException catch (error) {
      throw FeedParseException(_readableError(url, error));
    }
    // A stubbed or misbehaving client can resolve a non-2xx
    // response instead of throwing for it — check the status
    // here too, so a 404 never reads as an empty feed.
    final int? status = response.statusCode;
    if (status != null && (status < 200 || status >= 300)) {
      throw FeedParseException('The feed at $url answered with HTTP $status.');
    }
    final String body = response.data ?? '';
    if (body.trim().isEmpty) {
      throw FeedParseException('The feed at $url came back empty.');
    }
    return parseFeed(body, feedUrl: url);
  }

  /// Fetches and extracts the full article body for an excerpt
  /// item (Flayrah). Returns the original item unchanged when it
  /// is not an excerpt, the page cannot be read, or extraction
  /// does not produce a body longer than the excerpt. This runs
  /// only on reader open/download, never during feed refresh.
  Future<FeedItem> fetchFullArticle(FeedItem item) async {
    if (!item.isExcerpt && !feedContentIsExcerpt(item.content, item.link)) {
      return item;
    }
    try {
      final Response<String> response = await _dio.get<String>(item.link);
      final int? status = response.statusCode;
      if (status != null && (status < 200 || status >= 300)) return item;
      final String? body = extractArticleBodyHtml(response.data ?? '');
      if (body == null) return item;
      final int excerptLength = _plainLength(item.content);
      final int bodyLength = _plainLength(body);
      if (bodyLength < 200 || bodyLength <= excerptLength) return item;
      return item.copyWith(content: body, isExcerpt: false);
    } on Object catch (_) {
      return item;
    }
  }

  String _readableError(String url, DioException error) {
    final int? status = error.response?.statusCode;
    if (status != null) {
      return 'The feed at $url answered with HTTP $status.';
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => 'Timed out reaching $url.',
      DioExceptionType.connectionError =>
        'Could not reach $url — '
            'check the connection and the URL.',
      _ => 'Could not load the feed at $url.',
    };
  }

  /// The feed URL for a pasted YouTube URL, resolving `@handle`,
  /// `/user/` and `/c/` channel pages by reading the page itself
  /// (see [resolveYouTubeChannelFeed]). Shapes that need no
  /// network go through [youTubeFeedUrlFrom] and never touch the
  /// network; anything that does not convert returns null and
  /// the caller uses the pasted URL as-is.
  Future<String?> youTubeFeedUrl(String input) async {
    final String? direct = youTubeFeedUrlFrom(input);
    if (direct != null) return direct;
    final Uri? uri = Uri.tryParse(input.trim());
    if (uri == null) return null;
    if (uri.host != 'www.youtube.com' &&
        uri.host != 'youtube.com' &&
        uri.host != 'm.youtube.com') {
      return null;
    }
    final List<String> segments = uri.pathSegments;
    final bool isChannelPage =
        segments.isNotEmpty &&
        (segments[0].startsWith('@') ||
            segments[0] == 'user' ||
            segments[0] == 'c');
    if (!isChannelPage) return null;
    return resolveYouTubeChannelFeed(input.trim());
  }

  /// Resolves a SoundCloud username (or profile URL) to the
  /// creator's native RSS feed, by reading the profile page
  /// itself: the feed needs the NUMERIC user ID, not the
  /// username (`feeds.soundcloud.com/users/soundcloud:users:<id>
  /// /sounds.rss` — verified live 2026-12-05). Returns null
  /// when the page cannot be read or carries no user ID; it
  /// never throws into the add flow. Every item in that feed
  /// carries a playable mp3 enclosure (the parser reads it as
  /// the item's media URL), so SoundCloud feeds play in the
  /// reader — unlike the Spotify OpenRSS feed, which lists
  /// episodes only.
  Future<String?> resolveSoundCloudFeed(String input) async {
    final String username = _soundCloudUsername(input);
    if (username.isEmpty) return null;
    final Response<String> response;
    try {
      response = await _dio.get<String>('https://soundcloud.com/$username');
    } on DioException {
      return null;
    }
    final int? status = response.statusCode;
    if (status != null && (status < 200 || status >= 300)) return null;
    final String? userId = soundCloudUserIdFromPage(response.data ?? '');
    if (userId == null) return null;
    return 'https://feeds.soundcloud.com/users/soundcloud:users:$userId/sounds.rss';
  }

  /// Resolves a YouTube channel page URL (`/@handle`, `/user/...`,
  /// `/c/...`) to its channel feed URL by reading the page
  /// itself: the page carries its own canonical channel link
  /// (and the feed link). No API key, no third party — the same
  /// plain GET the app already does for feeds. Returns null
  /// when the page cannot be read or carries no channel ID;
  /// it never throws into the add flow.
  Future<String?> resolveYouTubeChannelFeed(String pageUrl) async {
    final Response<String> response;
    try {
      response = await _dio.get<String>(pageUrl);
    } on DioException {
      return null;
    }
    final int? status = response.statusCode;
    if (status != null && (status < 200 || status >= 300)) return null;
    final String? channelId = youTubeChannelIdFromPage(response.data ?? '');
    if (channelId == null) return null;
    return 'https://www.youtube.com/feeds/videos.xml?channel_id=$channelId';
  }
}

/// A SoundCloud username from a bare name or a profile URL
/// (`soundcloud.com/<user>`), or the empty string when the
/// input carries nothing usable.
String _soundCloudUsername(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return '';
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    if (uri.host != 'soundcloud.com' && uri.host != 'www.soundcloud.com') {
      return '';
    }
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.isEmpty) return '';
    return segments.first;
  }
  return trimmed.split('/').first.trim();
}

/// The numeric SoundCloud user ID a profile page carries, or
/// null when the page text has none. Tries, in order: the
/// `soundcloud:users:<id>` URN the page embeds (the feed URL
/// itself uses it), then the numeric ID in an api URL
/// (`api.soundcloud.com/users/<id>`).
String? soundCloudUserIdFromPage(String html) {
  final RegExp byUrn = RegExp(r'soundcloud:users:(\d+)');
  final String? fromUrn = byUrn.firstMatch(html)?.group(1);
  if (fromUrn != null) return fromUrn;
  final RegExp byApi = RegExp(r'api\.soundcloud\.com/users/(\d+)');
  return byApi.firstMatch(html)?.group(1);
}

/// Turns a YouTube page URL the user pasted into the channel or
/// playlist feed URL the app can subscribe to, or returns null
/// when the URL is not a convertible YouTube URL (in which case
/// the caller uses the pasted URL as-is).
///
/// - `youtube.com/channel/UC...` → `feeds/videos.xml?channel_id=UC...`
/// - `youtube.com/playlist?list=PL...` or a watch URL with
///   `list=PL...` → `feeds/videos.xml?playlist_id=PL...`
/// - A plain `feeds/videos.xml?...` URL passes through unchanged.
///
/// A `@handle` (or `/user/`, `/c/`) channel page needs a network
/// read to resolve and is not converted here — see
/// [FeedClient.youTubeFeedUrl], which reads the channel page
/// itself (no API key) and converts those too.
String? youTubeFeedUrlFrom(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null) return null;
  if (uri.host != 'www.youtube.com' &&
      uri.host != 'youtube.com' &&
      uri.host != 'm.youtube.com') {
    return null;
  }
  if (uri.path == '/feeds/videos.xml' &&
      (uri.queryParameters.containsKey('channel_id') ||
          uri.queryParameters.containsKey('playlist_id'))) {
    return input.trim();
  }
  final List<String> segments = uri.pathSegments;
  if (segments.length >= 2 && segments[0] == 'channel') {
    final String channelId = segments[1];
    if (channelId.startsWith('UC')) {
      return 'https://www.youtube.com/feeds/videos.xml?channel_id=$channelId';
    }
  }
  final String? playlistId = uri.queryParameters['list'];
  if (playlistId != null &&
      (playlistId.startsWith('PL') || playlistId.startsWith('UU'))) {
    return 'https://www.youtube.com/feeds/videos.xml?playlist_id=$playlistId';
  }
  return null;
}

/// The channel ID a YouTube channel page carries for itself, or
/// null when the page text has none. Tries, in order: the feed
/// link the page embeds, then the canonical channel link —
/// both name the page's own channel. The bare `"channelId"`
/// field is deliberately NOT read: a channel page is full of
/// other channels (sidebar, recommendations) and the first
/// match is usually one of those, not the page owner.
/// Verified live 2026-12-05 on `youtube.com/@okamiarata`
/// (canonical `youtube.com/channel/UCxrglwg9yaI4EZxbpgJbFDg`,
/// feed `feeds/videos.xml?channel_id=UCxrglwg9yaI4EZxbpgJbFDg`).
String? youTubeChannelIdFromPage(String html) {
  final RegExp feedLink = RegExp(
    r'feeds/videos\.xml\?channel_id=(UC[a-zA-Z0-9_-]{22})',
  );
  final String? fromFeed = feedLink.firstMatch(html)?.group(1);
  if (fromFeed != null) return fromFeed;
  final RegExp canonical = RegExp(
    r'youtube\.com/channel/(UC[a-zA-Z0-9_-]{22})',
  );
  return canonical.firstMatch(html)?.group(1);
}

int _plainLength(String? html) {
  if (html == null) return 0;
  return html
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .length;
}

/// Extracts the article body node from a full article page.
/// Drupal/WordPress/generic article containers are tried in
/// specificity order; navigation, sharing, comments and other
/// page furniture are removed from the extracted clone.
String? extractArticleBodyHtml(String pageHtml) {
  if (pageHtml.trim().isEmpty) return null;
  final dom.Document document = html_parser.parse(pageHtml);
  const List<String> selectors = [
    '[itemprop="articleBody"]',
    '.field--name-body',
    '.node__content',
    '.entry-content',
    '.post-content',
    'article .content',
    'article',
    'main',
    '#content',
    '.content',
  ];
  dom.Element? best;
  int bestLength = 0;
  for (final String selector in selectors) {
    for (final dom.Element candidate in document.querySelectorAll(selector)) {
      final dom.Element clone = candidate.clone(true);
      _stripArticleChrome(clone);
      final int length = clone.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .length;
      // Prefer the first specific selector with substantial text;
      // only fall through to broader containers when needed.
      if (length >= 200) {
        best = clone;
        bestLength = length;
        break;
      }
      if (length > bestLength) {
        best = clone;
        bestLength = length;
      }
    }
    if (bestLength >= 200) break;
  }
  if (best == null || bestLength < 200) return null;
  final String html = best.innerHtml.trim();
  return html.isEmpty ? null : html;
}

void _stripArticleChrome(dom.Element root) {
  const List<String> selectors = [
    'script',
    'style',
    'noscript',
    'nav',
    'aside',
    'form',
    'header',
    'footer',
    '.share',
    '.sharing',
    '.social',
    '.comments',
    '#comments',
    '.comment',
    '.related',
    '.newsletter',
    '.advertisement',
    '.ads',
    '.breadcrumb',
    '.pager',
    '.pagination',
  ];
  for (final String selector in selectors) {
    for (final dom.Element element
        in root.querySelectorAll(selector).toList()) {
      element.remove();
    }
  }
}
