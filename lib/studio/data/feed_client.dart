import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/data/reddit.dart';
import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:e1547/studio/data/feed_recommendations.dart';
import 'package:e1547/studio/data/newgrounds_feed.dart';
import 'package:e1547/studio/data/offline_feed.dart';
import 'package:e1547/studio/data/picarto_feed.dart';
import 'package:e1547/studio/data/ponyvillefm_feed.dart';
import 'package:e1547/studio/data/telegram_feed.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §560: Share/Export must resolve an excerpt feed item to
/// the full article first, exactly like reader open and
/// Download. Global Furry Television's WordPress feed ships
/// only a short excerpt; exporting the card as-is produced
/// an incomplete document even though the reader showed
/// the whole article. [forceResolve] covers surfaces whose
/// card is a stub by construction (F-List thread). A failed
/// or no-longer resolution keeps the original item, whose
/// exportBody honestly notes the excerpt.
Future<FeedItem> resolveFeedItemForExport(
  FeedItem item, {
  required Future<FeedItem> Function(FeedItem item) resolver,
  bool forceResolve = false,
}) async {
  final bool needsFull =
      forceResolve ||
      item.isExcerpt ||
      feedContentIsExcerpt(item.content, item.link) ||
      offlineSnapshotIsIncomplete(item.content, title: item.title);
  if (!needsFull) return item;
  try {
    final FeedItem full = await resolver(item);
    if (!full.hasContent ||
        full.content!.length <= (item.content?.length ?? 0)) {
      return item;
    }
    return full.copyWith(
      feedTitle: item.feedTitle,
      feedUrl: item.feedUrl,
      imageUrl: full.imageUrl ?? item.imageUrl,
      tags: full.tags.isNotEmpty ? full.tags : item.tags,
      nsfw: item.nsfw || full.nsfw,
      isExcerpt: false,
    );
  } on Object {
    return item;
  }
}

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
  FeedClient({Dio? dio, Future<void> Function(Duration)? telegramDelay})
    : _dio = dio ?? _defaultDio(),
      _telegramDelay = telegramDelay ?? Future.delayed;

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      responseType: ResponseType.plain,
    ),
  );

  final Dio _dio;

  /// Browser-shaped headers for the one 403 retry (see
  /// [fetchFeed]): a public feed a host walls off from app
  /// agents is still a public feed.
  static const Map<String, String> _browserFeedHeaders = {
    HttpHeaders.userAgentHeader:
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    HttpHeaders.acceptHeader:
        'application/rss+xml, application/atom+xml, '
        'application/xml;q=0.9, text/xml;q=0.8, */*;q=0.5',
    HttpHeaders.acceptLanguageHeader: 'en-US,en;q=0.9',
  };

  /// §542: browser-shaped headers for the one article retry.
  /// A linked Flayrah article (tapped inside its own feed)
  /// came back unextractable with the app agent and the
  /// reader fell to the embedded browser showing the whole
  /// site, while the same article adapts fine as a feed
  /// item: retry once as a browser before giving up.
  static const Map<String, String> _browserArticleHeaders = {
    HttpHeaders.userAgentHeader:
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
    HttpHeaders.acceptHeader:
        'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    HttpHeaders.acceptLanguageHeader: 'en-US,en;q=0.9',
  };

  /// Pacing wait between Telegram preview requests (test seam).
  final Future<void> Function(Duration) _telegramDelay;

  /// Telegram preview requests are human-paced: one at a time,
  /// starts at least a second apart, however many channels are
  /// subscribed — the Feeds page loads feeds in parallel, so
  /// the gate lives here, in the one client it shares.
  Future<void> _telegramGate = Future.value();
  DateTime? _telegramLastStart;

  /// §261 Dev Tools: one guest https text read (page HTML or
  /// gallery JSON), no cookies, for the page analyzer and the
  /// JSON gallery builder.
  Future<String> fetchText(String url) async {
    final Uri? uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FeedParseException('Only https URLs can be tested.');
    }
    final Response<String> response = await _dio.get<String>(uri.toString());
    return response.data ?? '';
  }

  Future<FeedParseResult> fetchFeed(String url, {bool nsfw = false}) async {
    // Stored OpenRSS Archive.org subscriptions read the native
    // IA RSS instead (the OpenRSS route errors on device).
    url = nativeInternetArchiveFeedUrl(url);
    // §669: Picarto live channels, guest here; the Feeds
    // page lends a signed-in account token when one exists.
    if (isPicartoFeedUrl(url) ||
        isPicartoShopFeedUrl(url) ||
        isPicartoCommissionsFeedUrl(url)) {
      if (!isPicartoFeedUrl(url))
        return fetchPicartoCatalogFeed(url, dio: _dio, nsfw: nsfw);
      return fetchPicartoFeed(dio: _dio, nsfw: nsfw);
    }
    // §695: the Newgrounds social feed is session-personalized;
    // the Feeds page reads it with the saved website session.
    // A bare fetch here has no session to lend — say so.
    if (isNewgroundsUserFeedUrl(url)) {
      throw const FeedParseException(
        'Sign in on Newgrounds first: the social feed reads '
        'with your saved Newgrounds website session.',
      );
    }
    final String? telegramChannel = telegramChannelFromFeedUrl(url);
    if (telegramChannel != null) {
      return _fetchTelegram(url, telegramChannel, nsfw: nsfw);
    }
    Response<String> response;
    try {
      // Reddit's native Atom feeds wall off app/bot agents and
      // rate-limit per address: present a browser agent, like
      // the Gallery JSON reads.
      final bool reddit = isRedditHost(Uri.tryParse(url)?.host ?? '');
      response = await _dio.get<String>(
        url,
        options: reddit
            ? Options(
                headers: {HttpHeaders.userAgentHeader: redditBrowserUserAgent},
              )
            : null,
      );
      if (!reddit && response.statusCode == 403) {
        // Some WordPress hosts (Dogpatch Press, phone evidence
        // 2026-12-11) 403 the app agent while serving the same
        // public RSS to a browser: retry once as one, with the
        // Accept a feed reader sends.
        response = await _dio.get<String>(
          url,
          options: Options(headers: _browserFeedHeaders),
        );
      }
    } on DioException catch (error) {
      if (!isRedditHost(Uri.tryParse(url)?.host ?? '') &&
          error.response?.statusCode == 403) {
        try {
          response = await _dio.get<String>(
            url,
            options: Options(headers: _browserFeedHeaders),
          );
        } on DioException catch (retryError) {
          throw FeedParseException(_readableError(url, retryError));
        }
      } else {
        if (isRedditHost(Uri.tryParse(url)?.host ?? '')) {
          final int? code = error.response?.statusCode;
          if (code == 404 || code == 403) {
            throw const FeedParseException(redditRssEndedHelp);
          }
          if (code == 429) {
            throw const FeedParseException(
              'Reddit rate-limited the feed fetch (HTTP 429). '
              'Its RSS/Atom feeds ended on 13 Nov 2026, so waiting '
              'will not restore this subreddit feed.',
            );
          }
        }
        throw FeedParseException(_readableError(url, error));
      }
    }
    // A stubbed or misbehaving client can resolve a non-2xx
    // response instead of throwing for it — check the status
    // here too, so a 404 never reads as an empty feed.
    final int? status = response.statusCode;
    if (status != null && (status < 200 || status >= 300)) {
      if (isRedditHost(Uri.tryParse(url)?.host ?? '') &&
          (status == 404 || status == 403)) {
        throw const FeedParseException(redditRssEndedHelp);
      }
      throw FeedParseException('The feed at $url answered with HTTP $status.');
    }
    final String body = response.data ?? '';
    if (body.trim().isEmpty) {
      throw FeedParseException('The feed at $url came back empty.');
    }
    // §437: PonyvilleFM News has no RSS — the news list page
    // is the feed, paginating with ?page=2, ?page=3, …
    if (isPonyvilleFmNewsUrl(url)) {
      return _fetchPonyvilleFmNews(url, body);
    }
    FeedParseResult result;
    try {
      result = parseFeed(body, feedUrl: url);
    } on FeedParseException {
      // §263: a journal page is its own feed: resolve the
      // same-host journal JSON it fetches and read that.
      final String? journalJson = journalJsonUrlFromPage(body, url);
      if (journalJson == null) rethrow;
      final Response<String> json = await _dio.get<String>(journalJson);
      result = parseFeed(json.data ?? '', feedUrl: journalJson);
    }
    // Reddit's ended feeds can answer an empty Atom document
    // titled Not Found: never subscribe to that.
    if (isRedditHost(Uri.tryParse(url)?.host ?? '') &&
        result.items.isEmpty &&
        (result.title ?? '').trim().toLowerCase() == 'not found') {
      throw const FeedParseException(redditRssEndedHelp);
    }
    return _enrichMissingCovers(_filterJournalFeed(result, url));
  }

  /// §437: walks the PonyvilleFM news list from [firstBody]
  /// through `?page=2`, `?page=3`, … until a full first
  /// screen of posts (12) or four pages, whichever comes
  /// first — the newest page can hold a single post. A later
  /// page failing or repeating posts just ends the walk with
  /// what already loaded; the first page failing to parse
  /// throws honestly.
  Future<FeedParseResult> _fetchPonyvilleFmNews(
    String url,
    String firstBody,
  ) async {
    final FeedParseResult first = parsePonyvilleFmNews(firstBody, feedUrl: url);
    final List<FeedItem> items = List.of(first.items);
    final Set<String> seen = items.map((item) => item.link).toSet();
    String pageUrl = url;
    String pageBody = firstBody;
    for (int page = 0; page < 3 && items.length < 12; page++) {
      pageUrl = ponyvilleFmNextPageUrl(pageBody, pageUrl);
      try {
        final Response<String> response = await _dio.get<String>(pageUrl);
        final int? status = response.statusCode;
        if (status != null && (status < 200 || status >= 300)) break;
        pageBody = response.data ?? '';
        if (pageBody.trim().isEmpty) break;
        final FeedParseResult next = parsePonyvilleFmNews(
          pageBody,
          feedUrl: url,
        );
        int added = 0;
        for (final FeedItem item in next.items) {
          if (seen.add(item.link)) {
            items.add(item);
            added++;
          }
        }
        if (added == 0) break;
      } on Object {
        break;
      }
    }
    return FeedParseResult(title: first.title, items: items);
  }

  /// Items whose feed carries no cover image (Canterlot Comics'
  /// text-only RSS: the comic page only exists on the article
  /// page) get one from their article: og:image, else the first
  /// content image that is not chrome/a flag. Bounded to the
  /// first 12 coverless items, four at a time; a page that
  /// cannot be read leaves the item coverless, never an error.
  Future<FeedParseResult> _enrichMissingCovers(FeedParseResult result) async {
    final List<int> missing = [
      for (int i = 0; i < result.items.length && i < 24; i++)
        if (result.items[i].imageUrl == null) i,
    ].take(12).toList();
    if (missing.isEmpty) return result;
    final List<FeedItem> items = List.of(result.items);
    for (int start = 0; start < missing.length; start += 4) {
      await Future.wait([
        for (final int index in missing.skip(start).take(4))
          () async {
            try {
              final Response<String> page = await _dio.get<String>(
                items[index].link,
              );
              final int? status = page.statusCode;
              if (status != null && (status < 200 || status >= 300)) return;
              final String? cover =
                  extractArticleImageUrl(page.data ?? '', items[index].link) ??
                  extractFirstArticleImageUrl(
                    page.data ?? '',
                    items[index].link,
                  );
              if (cover != null) {
                items[index] = items[index].copyWith(imageUrl: cover);
              }
            } on Object catch (_) {
              // Coverless stays coverless.
            }
          }(),
      ]);
    }
    return FeedParseResult(title: result.title, items: items);
  }

  Future<FeedParseResult> _fetchTelegram(
    String url,
    String channel, {
    required bool nsfw,
  }) {
    final Completer<FeedParseResult> completer = Completer();
    _telegramGate = _telegramGate.then((_) async {
      try {
        final DateTime? last = _telegramLastStart;
        if (last != null) {
          final Duration wait =
              const Duration(seconds: 1) - DateTime.now().difference(last);
          if (wait > Duration.zero) await _telegramDelay(wait);
        }
        _telegramLastStart = DateTime.now();
        completer.complete(await _fetchTelegramNow(url, channel, nsfw: nsfw));
      } on Object catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  Future<FeedParseResult> _fetchTelegramNow(
    String url,
    String channel, {
    required bool nsfw,
  }) async {
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        url,
        options: Options(
          // A channel with no public preview redirects away
          // from /s/ to the t.me landing page: never follow it
          // and read the landing page as a feed.
          followRedirects: false,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == 429) {
        throw FeedParseException(
          'Telegram rate-limited the preview for @$channel (HTTP 429) '
          '— wait a bit and refresh again.',
        );
      }
      if (status != null) {
        throw FeedParseException(
          'Telegram preview for @$channel answered with HTTP $status.',
        );
      }
      throw FeedParseException(_readableError(url, error));
    }
    final int? status = response.statusCode;
    if (status != null && status >= 300 && status < 400) {
      throw FeedParseException(
        'Telegram channel @$channel has no public preview — it may '
        'be private, restricted or nonexistent. Guest reading '
        'needs a public channel with a t.me/s/$channel preview.',
      );
    }
    if (status == 429) {
      throw FeedParseException(
        'Telegram rate-limited the preview for @$channel (HTTP 429) '
        '— wait a bit and refresh again.',
      );
    }
    if (status != null && (status < 200 || status >= 300)) {
      throw FeedParseException(
        'Telegram preview for @$channel answered with HTTP $status.',
      );
    }
    final String body = response.data ?? '';
    if (body.trim().isEmpty) {
      throw FeedParseException(
        'Telegram preview for @$channel came back empty.',
      );
    }
    return parseTelegramPreview(
      body,
      channel: channel,
      feedUrl: url,
      nsfw: nsfw,
    );
  }

  /// Fetches and extracts the full article body for an excerpt
  /// item (Flayrah). Returns the original item unchanged when it
  /// is not an excerpt, the page cannot be read, or extraction
  /// does not produce a body longer than the excerpt. This runs
  /// only on reader open/download, never during feed refresh.
  Future<FeedItem> fetchFullArticle(FeedItem item) async {
    // §264: journal_entry.html?id= is rendered from journal.json;
    // read the entry there instead of scraping the JS page.
    final Uri? entryUri = Uri.tryParse(item.link);
    if (entryUri != null &&
        entryUri.pathSegments.lastOrNull == 'journal_entry.html' &&
        (entryUri.queryParameters['id'] ?? '').isNotEmpty) {
      try {
        final String jsonUrl = entryUri.resolve('journal.json').toString();
        final Response<String> json = await _dio.get<String>(jsonUrl);
        final FeedParseResult feed = parseFeed(
          json.data ?? '',
          feedUrl: jsonUrl,
        );
        for (final FeedItem entry in feed.items) {
          if (entry.link == item.link ||
              Uri.tryParse(entry.link)?.queryParameters['id'] ==
                  entryUri.queryParameters['id']) {
            return entry;
          }
        }
      } on Object {
        // Fall through to the article reader below.
      }
    }
    if (!item.isExcerpt && !feedContentIsExcerpt(item.content, item.link)) {
      return item;
    }
    // §542: one retry as a browser when the app-agent read
    // fails or extracts nothing (linked Flayrah article,
    // phone 2026-12-16: embedded browser with the whole
    // site instead of the adapted article). A 404 is final.
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final Response<String> response = await _dio.get<String>(
          item.link,
          options: attempt == 0
              ? null
              : Options(headers: _browserArticleHeaders),
        );
        final int? status = response.statusCode;
        if (status != null && (status < 200 || status >= 300)) {
          if (status == 404) return item;
          continue;
        }
        final String pageHtml = response.data ?? '';
        final String? body =
            extractPixivisionArticleHtml(pageHtml, item.link) ??
            extractArticleBodyHtml(pageHtml);
        if (body == null) continue;
        final int excerptLength = _plainLength(item.content);
        final int bodyLength = _plainLength(body);
        // A pixivision collection article is mostly work images:
        // its text may barely beat the excerpt while carrying
        // every image the RSS omitted, so more images also
        // counts as the full body.
        final bool moreImages =
            _imageCount(body) > _imageCount(item.content) && bodyLength >= 100;
        if (bodyLength < 200 && !moreImages) continue;
        if (bodyLength <= excerptLength && !moreImages) continue;
        final String host = Uri.tryParse(item.link)?.host ?? '';
        final bool placeholderTitle =
            item.title.trim().isEmpty || item.title.trim() == host;
        return item.copyWith(
          title: placeholderTitle
              ? (_cleanArticleTitle(extractArticleTitle(pageHtml), host) ??
                    item.title)
              : item.title,
          imageUrl:
              item.imageUrl ??
              extractArticleImageUrl(pageHtml, item.link) ??
              extractFirstArticleImageUrl(pageHtml, item.link),
          content: body,
          isExcerpt: false,
        );
      } on Object catch (error) {
        if (error is DioException && error.response?.statusCode == 404) {
          return item;
        }
        // Fall through to the browser retry, then the excerpt.
      }
    }
    return item;
  }

  /// Drops a trailing " | <site>" from an extracted title
  /// when it just repeats the host (Flayrah's og:title ends
  /// " | flayrah"); the reader bar shows the article title.
  static String? _cleanArticleTitle(String? title, String host) {
    if (title == null) return null;
    final String root = host
        .toLowerCase()
        .replaceFirst(RegExp(r'^www\.'), '')
        .split('.')
        .first;
    final RegExp suffix = RegExp(
      r'\s*[|–—-]\s*' + RegExp.escape(root) + r'\s*$',
      caseSensitive: false,
    );
    final String cleaned = title.replaceFirst(suffix, '').trim();
    return cleaned.isEmpty ? title : cleaned;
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
    '[property="schema:text"]',
    '.field--name-body',
    // §542: Drupal 7 shape (Flayrah): the body field and the
    // node content wrapper use single hyphens, and the page
    // carries featured/header chrome the generic containers
    // below would drag in — or miss entirely.
    '.field-name-body',
    '.node__content',
    '.node-content',
    '.entry-content',
    '.post-content',
    'article .content',
    '.node .content',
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
      _normalizeArticleImages(clone);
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
  if (bestLength < 200) {
    // §542 fallback: no known container carried the body —
    // take the smallest block holding most of the page's
    // paragraph text (chrome stripped), instead of giving
    // up and loading the whole site in the embedded browser.
    final dom.Element? block = _largestParagraphBlock(document);
    if (block != null) {
      best = block;
      bestLength = block.text.replaceAll(RegExp(r'\s+'), ' ').trim().length;
    }
  }
  if (best == null || bestLength < 200) return null;
  final String html = best.innerHtml.trim();
  return html.isEmpty ? null : html;
}

/// The smallest block (div/section/article/main) holding at
/// least 80% of the page's paragraph text, chrome stripped
/// and images normalized; null when the page has no real
/// paragraph body. §542 fallback for article pages whose
/// container classes extraction does not know yet.
dom.Element? _largestParagraphBlock(dom.Document document) {
  final dom.Element? body = document.body;
  if (body == null) return null;
  int paragraphLength(dom.Element element) {
    int total = 0;
    for (final dom.Element p in element.querySelectorAll('p')) {
      total += p.text.replaceAll(RegExp(r'\s+'), ' ').trim().length;
    }
    return total;
  }

  final int pageParagraphs = paragraphLength(body);
  if (pageParagraphs < 200) return null;
  dom.Element? best;
  int bestParagraphs = 0;
  int bestText = 1 << 62;
  for (final dom.Element candidate in body.querySelectorAll(
    'div, section, article, main',
  )) {
    final int paragraphs = paragraphLength(candidate);
    if (paragraphs < pageParagraphs * 0.8) continue;
    final int text = candidate.text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .length;
    // Among blocks holding the article, the one with the
    // least extra text is the article itself, not an
    // ancestor dragging in featured/sidebar chrome.
    if (text < bestText) {
      best = candidate;
      bestParagraphs = paragraphs;
      bestText = text;
    }
  }
  if (best == null || bestParagraphs < 200) return null;
  final dom.Element clone = best.clone(true);
  _stripArticleChrome(clone);
  _normalizeArticleImages(clone);
  return clone;
}

int _imageCount(String? html) => html == null
    ? 0
    : RegExp(r'<img\b', caseSensitive: false).allMatches(html).length;

/// Full pixivision article body (Okami 2026-12-11): the RSS
/// carries only the intro and a "View more" link, while the
/// article page carries every featured work image with its
/// title/artist links. Extracts the article container,
/// normalizes lazy images, and cuts the related/share/tag
/// furniture that follows the article proper. Null for any
/// other host, so generic extraction stays in charge there.
String? extractPixivisionArticleHtml(String pageHtml, String itemLink) {
  final String host = Uri.tryParse(itemLink)?.host.toLowerCase() ?? '';
  if (host != 'pixivision.net' && host != 'www.pixivision.net') return null;
  if (pageHtml.trim().isEmpty) return null;
  final dom.Document document = html_parser.parse(pageHtml);
  final dom.Element? container =
      document.querySelector('article') ??
      document.querySelector('main') ??
      document.body;
  if (container == null) return null;
  final dom.Element clone = container.clone(true);
  _stripArticleChrome(clone);
  for (final String selector in const [
    '[class*="share"]',
    '[class*="related"]',
    '[class*="recommend"]',
    '[class*="sns"]',
  ]) {
    for (final dom.Element element
        in clone.querySelectorAll(selector).toList()) {
      element.remove();
    }
  }
  _truncateAtArticleEndMarkers(clone);
  _normalizeArticleImages(clone);
  final String html = clone.innerHtml.trim();
  if (html.isEmpty) return null;
  final int textLength = clone.text
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .length;
  if (textLength < 100 && _imageCount(html) == 0) return null;
  return html;
}

/// Removes a trailing section (related articles, share, tags,
/// follow prompts) and everything after it, at every ancestor
/// level up to [root]. Markers are the section headings the
/// site serves after the article proper.
void _truncateAtArticleEndMarkers(dom.Element root) {
  const List<String> markers = [
    'Newest articles tagged',
    'If you liked',
    'Share this article',
    'Follow pixivision',
    'Stay updated with pixivision',
    'Tags:',
  ];
  for (final dom.Element element
      in root.querySelectorAll('h1, h2, h3, h4, section, div, p').toList()) {
    final String text = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.length > 120) continue;
    if (!markers.any(text.startsWith)) continue;
    dom.Element? node = element;
    bool first = true;
    while (node != null && node != root) {
      final dom.Element? parent = node.parent;
      if (parent != null) {
        final int index = parent.nodes.indexOf(node);
        if (index >= 0) {
          for (final dom.Node sibling
              in parent.nodes.sublist(index + 1).toList()) {
            sibling.remove();
          }
        }
      }
      // Only the marker section itself goes; ancestors hold
      // the article content before it and stay.
      if (first) node.remove();
      first = false;
      node = parent;
    }
    return;
  }
}

/// Lazy article images carry the real URL in data-src /
/// data-original / srcset, and some work tiles only as a CSS
/// background; the reader WebView has no site JS to swap them
/// in, so resolve every one to a plain `<img src>`.
void _normalizeArticleImages(dom.Element root) {
  for (final dom.Element img in root.querySelectorAll('img').toList()) {
    String? src = img.attributes['src']?.trim();
    if (src == null ||
        src.isEmpty ||
        src.startsWith('data:') ||
        src.contains('placeholder')) {
      src =
          img.attributes['data-src']?.trim() ??
          img.attributes['data-original']?.trim() ??
          img.attributes['data-lazy-src']?.trim();
    }
    // srcset: the largest candidate, not the first (the first
    // is usually the small thumbnail — a comic page rendered
    // tiny and blurry, Canterlot Comics).
    final String? srcsetLargest = _largestSrcsetUrl(img.attributes['srcset']);
    if (srcsetLargest != null) src = srcsetLargest;
    // A thumbnail wrapped in a link to the full image file:
    // show the full image, not the thumbnail.
    final String? href = img.parent?.localName == 'a'
        ? img.parent?.attributes['href']?.trim()
        : null;
    if (href != null && _isImageFileUrl(href)) src = href;
    if (src != null && src.isNotEmpty && !src.startsWith('data:')) {
      img.attributes['src'] = src;
    }
    img.attributes.remove('srcset');
    img.attributes.remove('data-src');
    img.attributes.remove('data-original');
    img.attributes.remove('data-lazy-src');
    img.attributes.remove('loading');
  }
  for (final dom.Element element in root.querySelectorAll('[style]').toList()) {
    final String style = element.attributes['style'] ?? '';
    final RegExpMatch? match = RegExp(
      r'''background(?:-image)?\s*:[^;]*url\(\s*["']?([^"')]+)["']?\s*\)''',
      caseSensitive: false,
    ).firstMatch(style);
    final String? url = match?.group(1)?.trim();
    if (url == null || url.isEmpty || url.startsWith('data:')) continue;
    if (element.querySelector('img') != null) continue;
    final dom.Element img = dom.Element.tag('img')
      ..attributes['src'] = url
      ..attributes['alt'] = element.attributes['aria-label'] ?? '';
    element.nodes.insert(0, img);
    element.attributes.remove('style');
  }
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
    // §542: Drupal page furniture around a Flayrah article
    // (site header, featured block, sidebars) is never body.
    '#header',
    '#featured',
    '.featured',
    '#sidebar-first',
    '#sidebar-second',
    '.sidebar',
    '#footer',
    '.region-header',
    '.region-sidebar-first',
    '.region-sidebar-second',
    '.region-footer',
  ];
  for (final String selector in selectors) {
    for (final dom.Element element
        in root.querySelectorAll(selector).toList()) {
      element.remove();
    }
  }
}

/// The reader item for a hyperlink tapped inside a feed (or
/// journal/wiki) article: no body yet, marked excerpt so the
/// reader fetches and reinterprets the linked page in-app
/// ([FeedClient.fetchFullArticle]); only when extraction
/// fails does the reader load the page in its embedded
/// WebView — the external browser is never the first resort.
FeedItem linkedArticleItem(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  final String host = uri?.host ?? url.trim();
  return FeedItem(
    title: host,
    link: url.trim(),
    isExcerpt: true,
    feedTitle: host,
    feedUrl: url.trim(),
  );
}

/// The article's own title from a full page: og:title, then
/// the first h1, then the document title.
String? extractArticleTitle(String pageHtml) {
  if (pageHtml.trim().isEmpty) return null;
  final dom.Document document = html_parser.parse(pageHtml);
  final String? og = document
      .querySelector('meta[property="og:title"]')
      ?.attributes['content']
      ?.trim();
  if (og != null && og.isNotEmpty) return og;
  final String h1 =
      document
          .querySelector('h1')
          ?.text
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim() ??
      '';
  if (h1.isNotEmpty) return h1;
  final String title = document.querySelector('title')?.text.trim() ?? '';
  return title.isEmpty ? null : title;
}

/// The article's featured image (og:image), resolved against
/// the article URL.
String? extractArticleImageUrl(String pageHtml, String itemLink) {
  if (pageHtml.trim().isEmpty) return null;
  final dom.Document document = html_parser.parse(pageHtml);
  final String? og = document
      .querySelector('meta[property="og:image"]')
      ?.attributes['content']
      ?.trim();
  if (og == null || og.isEmpty) return null;
  return Uri.tryParse(itemLink)?.resolve(og).toString() ?? og;
}

bool _isImageFileUrl(String url) => RegExp(
  r'\.(?:jpe?g|png|gif|webp|avif|bmp)(?:[?#]|$)',
  caseSensitive: false,
).hasMatch(url);

/// The largest URL of a srcset (`url 320w, url 1024w` or
/// `url 1x, url 2x`), or null when it carries none.
String? _largestSrcsetUrl(String? srcset) {
  if (srcset == null || srcset.trim().isEmpty) return null;
  String? best;
  double bestSize = -1;
  for (final String candidate in srcset.split(',')) {
    final List<String> parts = candidate.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) continue;
    double size = 0;
    if (parts.length > 1) {
      size = double.tryParse(parts[1].replaceAll(RegExp(r'[wx]$'), '')) ?? 0;
    }
    if (size >= bestSize) {
      bestSize = size;
      best = parts.first;
    }
  }
  return best;
}

/// The first content image of an article page — not chrome, not
/// a language flag/icon, not a tiny inline image — resolved
/// against the article URL, preferring the full image a
/// thumbnail links to and the largest srcset candidate. This is
/// the comic page on a Canterlot Comics news article, whose RSS
/// carries no image at all.
String? extractFirstArticleImageUrl(String pageHtml, String itemLink) {
  if (pageHtml.trim().isEmpty) return null;
  final dom.Document document = html_parser.parse(pageHtml);
  final dom.Element? scope =
      document.querySelector('article') ??
      document.querySelector('main') ??
      document.body;
  if (scope == null) return null;
  for (final dom.Element img in scope.querySelectorAll('img')) {
    final int? width = int.tryParse(img.attributes['width'] ?? '');
    final int? height = int.tryParse(img.attributes['height'] ?? '');
    if ((width != null && width <= 64) || (height != null && height <= 64)) {
      continue;
    }
    String? src =
        _largestSrcsetUrl(img.attributes['srcset']) ??
        img.attributes['src']?.trim() ??
        img.attributes['data-src']?.trim() ??
        img.attributes['data-original']?.trim();
    final String? href = img.parent?.localName == 'a'
        ? img.parent?.attributes['href']?.trim()
        : null;
    if (href != null && _isImageFileUrl(href)) src = href;
    if (src == null || src.isEmpty || src.startsWith('data:')) continue;
    final String resolved =
        Uri.tryParse(itemLink)?.resolve(src).toString() ?? src;
    if (isChromeImageUrl(resolved)) continue;
    return resolved;
  }
  return null;
}

/// §263: the journal JSON a journal page fetches, same host
/// only; null for any other page.
String? journalJsonUrlFromPage(String html, String pageUrl) {
  final Uri base = Uri.parse(pageUrl);
  if (!html.toLowerCase().contains('journal')) return null;
  for (final RegExpMatch match in RegExp(
    r"""fetch\(["']([^"']*journal[^"']*\.json[^"']*)["']""",
  ).allMatches(html)) {
    final Uri resolved = base.resolve(match.group(1)!);
    if (resolved.host == base.host && resolved.scheme == 'https') {
      return resolved.toString();
    }
  }
  return null;
}

/// §264: journal search/tag links (`journal2.html?q=` /
/// `?tag=`) filter the journal feed like the page does.
FeedParseResult _filterJournalFeed(FeedParseResult result, String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return result;
  final String q = (uri.queryParameters['q'] ?? '').trim().toLowerCase();
  final String tag =
      (uri.queryParameters['tag'] ?? uri.queryParameters['filter'] ?? '')
          .trim()
          .toLowerCase();
  if (q.isEmpty && tag.isEmpty) return result;
  if (!result.title.toString().toLowerCase().contains('journal') &&
      !uri.path.contains('journal')) {
    return result;
  }
  final List<FeedItem> items = result.items.where((item) {
    final bool tagOk =
        tag.isEmpty ||
        tag == 'all' ||
        item.tags.any((t) => t.toLowerCase() == tag);
    final String haystack =
        '${item.title} ${item.summary ?? ''} ${item.tags.join(' ')}'
            .toLowerCase();
    return tagOk && (q.isEmpty || haystack.contains(q));
  }).toList();
  return FeedParseResult(title: result.title, items: items);
}
