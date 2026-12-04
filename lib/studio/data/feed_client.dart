import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/feed_parser.dart';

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
/// A `@handle` channel URL cannot be converted: YouTube's feed
/// endpoint takes a channel ID, not a handle, and resolving a
/// handle needs the Data API (a key) — the add-feed form tells
/// the user to find the channel ID instead (see FEEDS.md).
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
