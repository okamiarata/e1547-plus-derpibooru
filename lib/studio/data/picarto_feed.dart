import 'package:dio/dio.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';

/// §669: Picarto in Feeds — live channels as feed cards,
/// from the official public API (`/api/v1/online`, same
/// route Streaming explore/stream uses). Guest works; a
/// signed-in Picarto account from Manage multimedia
/// accounts lends its OAuth token (public client
/// `d24193f7-d091-45ad-b80d-ee4a35d49ed4`, redirect
/// `https://api.picarto.tv/api/oauth2-callback`, PKCE) so
/// the list answers as that account. Feeds state stays
/// separate from Multimedia state — only the credential
/// is shared, never the selected source/section.
///
/// Honest limit: a following-only list needs Picarto's
/// authenticated following route, which is not verified
/// yet (no HAR), so this feed is the live explore list,
/// not a faked following feed. Playback opens the
/// official channel page; like/bookmark are the local
/// Feeds marks, no origin like is invented.
const String picartoFeedUrl = 'picarto://feed';

bool isPicartoFeedUrl(String url) => url.trim() == picartoFeedUrl;

const String picartoFeedTitle = 'Picarto';

String _pick(Map<dynamic, dynamic> row, List<String> keys) {
  for (final String key in keys) {
    final Object? value = row[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is Map) {
      final String nested = _pick(value, const [
        'web',
        'large',
        'medium',
        'small',
        'name',
        'title',
      ]);
      if (nested.isNotEmpty) return nested;
    }
  }
  return '';
}

bool _truthy(Object? value) =>
    value == true || value == 1 || '$value'.toLowerCase() == 'true';

List<Map<dynamic, dynamic>> _rows(Object? data) {
  if (data is List) {
    return [
      for (final Object? row in data)
        if (row is Map) row,
    ];
  }
  if (data is Map) {
    for (final String key in const ['data', 'channels', 'online', 'results']) {
      final Object? value = data[key];
      if (value is List) return _rows(value);
    }
    if (_pick(data, const ['name', 'channel', 'username']).isNotEmpty) {
      return [data];
    }
  }
  return const [];
}

/// Live Picarto channels as Feeds cards (video kind,
/// channel page link, thumbnail, author row).
FeedParseResult parsePicartoFeed(Object? data, {bool nsfw = false}) {
  final DateTime now = DateTime.now();
  return FeedParseResult(
    title: picartoFeedTitle,
    items: [
      for (final Map<dynamic, dynamic> row in _rows(data))
        if (_pick(row, const ['name', 'channel', 'username']).isNotEmpty)
          () {
            final String name = _pick(row, const [
              'name',
              'channel',
              'username',
            ]);
            final String streamTitle = _pick(row, const [
              'title',
              'stream_title',
            ]);
            final String thumbnail = _pick(row, const [
              'thumbnail',
              'thumbnails',
              'preview',
            ]);
            final String avatar = _pick(row, const ['avatar']);
            final bool adult =
                _truthy(row['adult']) ||
                _truthy(row['nsfw']) ||
                _truthy(row['is_adult']);
            return FeedItem(
              title: streamTitle.isEmpty ? name : '$name — $streamTitle',
              link: 'https://picarto.tv/${Uri.encodeComponent(name)}',
              summary: 'Live on Picarto',
              imageUrl: thumbnail.isNotEmpty
                  ? thumbnail
                  : (avatar.isEmpty ? null : avatar),
              discoveredAt: now,
              kind: FeedItemKind.video,
              tags: const ['picarto', 'live'],
              nsfw: nsfw || adult,
              feedTitle: picartoFeedTitle,
              feedUrl: picartoFeedUrl,
              authorName: name,
              authorAvatarUrl: avatar.isEmpty ? null : avatar,
              authorUrl: 'https://picarto.tv/${Uri.encodeComponent(name)}',
            );
          }(),
    ],
  );
}

/// Fetches the live list. [token] is the signed-in Picarto
/// OAuth token from Manage multimedia accounts, or null
/// for guest. The token travels only as the Authorization
/// header to api.picarto.tv and is never stored in the
/// subscription or the items.
Future<FeedParseResult> fetchPicartoFeed({
  Dio? dio,
  String? token,
  bool nsfw = false,
}) async {
  final Dio client = dio ?? Dio();
  final Response<Object?> response = await client.get<Object?>(
    'https://api.picarto.tv/api/v1/online',
    queryParameters: {'adult': nsfw, 'gaming': false},
    options: Options(
      headers: {
        'Accept': 'application/json',
        if (token != null && token.trim().isNotEmpty)
          'Authorization': 'Bearer ${token.trim()}',
      },
    ),
  );
  final int? status = response.statusCode;
  if (status != null && (status < 200 || status >= 300)) {
    throw FeedParseException('Picarto answered with HTTP $status.');
  }
  return parsePicartoFeed(response.data, nsfw: nsfw);
}
