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
/// §700: Picarto live thumbnail URLs are stable per
/// channel (thumb-<edge>.picarto.tv/thumbnail/<name>
/// _720.jpg) while the image behind them updates —
/// early in a stream it is the site's own
/// "NO THUMBNAIL YET" placeholder, and the image cache
/// kept serving that placeholder after the real preview
/// existed (Okami 2026-12-18 19:54 CST). A 5-minute
/// cache-bucket query makes the card refetch the real
/// preview without hammering the CDN.
String picartoLiveThumbnailUrl(String url, {DateTime? now}) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null ||
      !uri.host.startsWith('thumb-') ||
      !uri.host.endsWith('.picarto.tv') ||
      !uri.path.startsWith('/thumbnail/')) {
    return url;
  }
  final int bucket = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 300000;
  return uri
      .replace(queryParameters: {...uri.queryParameters, 't': '$bucket'})
      .toString();
}

const String picartoFeedUrl = 'picarto://feed';

bool isPicartoFeedUrl(String url) => url.trim() == picartoFeedUrl;

const String picartoFeedTitle = 'Picarto';

String _pick(Map<dynamic, dynamic> row, List<String> keys) {
  for (final String key in keys) {
    final Object? value = row[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num) return '$value';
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
                  ? picartoLiveThumbnailUrl(thumbnail)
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

/// §697 HARs: shop/commissions explore + following list.
const String picartoShopFeedUrl = 'picarto://shop';
const String picartoCommissionsFeedUrl = 'picarto://commissions';
bool isPicartoShopFeedUrl(String url) => url.trim() == picartoShopFeedUrl;
bool isPicartoCommissionsFeedUrl(String url) =>
    url.trim() == picartoCommissionsFeedUrl;

FeedParseResult parsePicartoShopFeed(Object? data, {bool nsfw = false}) {
  final DateTime now = DateTime.now();
  return FeedParseResult(
    title: 'Picarto Shop',
    items: [
      for (final row in _rows(data))
        if (_pick(row, const ['name', 'title']).isNotEmpty)
          () {
            final channel = row['channel'] is Map
                ? row['channel'] as Map
                : const {};
            final String seller = _pick(channel, const ['name']);
            final String slug = _pick(row, const ['slug']);
            final bool adult =
                _pick(row, const ['content_rating']).toUpperCase() == 'NSFW';
            if (adult && !nsfw) return null;
            final Object? price = row['price'];
            return FeedItem(
              title: _pick(row, const ['name', 'title']),
              link: seller.isEmpty || slug.isEmpty
                  ? 'https://picarto.tv/explore/shop'
                  : 'https://picarto.tv/explore/shop/${Uri.encodeComponent(seller)}/${Uri.encodeComponent(slug)}',
              summary: [
                if (seller.isNotEmpty) 'by $seller',
                if (price is num) '\$${(price / 100).toStringAsFixed(2)}',
              ].join(' · '),
              imageUrl:
                  _pick(row, const ['thumbnail_image', 'thumbnail']).isEmpty
                  ? null
                  : _pick(row, const ['thumbnail_image', 'thumbnail']),
              discoveredAt: now,
              kind: FeedItemKind.article,
              tags: const ['picarto', 'shop'],
              nsfw: nsfw || adult,
              feedTitle: 'Picarto Shop',
              feedUrl: picartoShopFeedUrl,
              authorName: seller.isEmpty ? null : seller,
              authorAvatarUrl: _pick(channel, const ['avatar']).isEmpty
                  ? null
                  : _pick(channel, const ['avatar']),
              authorUrl: seller.isEmpty
                  ? null
                  : 'https://picarto.tv/${Uri.encodeComponent(seller)}',
            );
          }(),
    ].whereType<FeedItem>().toList(),
  );
}

FeedParseResult parsePicartoCommissionsFeed(Object? data, {bool nsfw = false}) {
  final DateTime now = DateTime.now();
  return FeedParseResult(
    title: 'Picarto Commissions',
    items: [
      for (final row in _rows(data))
        if (_pick(row, const ['title', 'name']).isNotEmpty)
          () {
            final bool adult = _truthy(row['nsfw']) || _truthy(row['ecchi']);
            if (adult && !nsfw) return null;
            String image = '';
            final Object? images =
                row['commission_images'] ?? row['commissionImages'];
            if (images is List && images.isNotEmpty && images.first is Map) {
              image = _pick(images.first as Map, const [
                'image',
                'url',
                'thumbnail',
                'path',
              ]);
            }
            final String id = _pick(row, const ['id']);
            return FeedItem(
              title: _pick(row, const ['title', 'name']),
              link: id.isEmpty
                  ? 'https://picarto.tv/explore/commissions'
                  : 'https://picarto.tv/explore/commissions/$id',
              summary: _pick(row, const ['description']).isEmpty
                  ? 'Picarto commission listing'
                  : _pick(row, const ['description']),
              imageUrl: image.isEmpty ? null : image,
              discoveredAt: now,
              kind: FeedItemKind.article,
              tags: const ['picarto', 'commissions'],
              nsfw: nsfw || adult,
              feedTitle: 'Picarto Commissions',
              feedUrl: picartoCommissionsFeedUrl,
            );
          }(),
    ].whereType<FeedItem>().toList(),
  );
}

FeedParseResult parsePicartoFollowingFeed(Object? data, {bool nsfw = false}) {
  final Object? rawRows = data is Map ? data['following'] : data;
  final Object? rows = rawRows is List
      ? [
          for (final row in rawRows)
            if (row is Map)
              {
                ...row,
                'channel_name': row['channel_name'] ?? row['name'],
                'thumbnail': row['thumbnail'] ?? row['image_thumbnail'],
              },
        ]
      : rawRows;
  final FeedParseResult parsed = parsePicartoFeed(rows, nsfw: nsfw);
  return FeedParseResult(
    title: 'Picarto Following',
    items: [
      for (final item in parsed.items)
        FeedItem(
          title: item.title,
          link: item.link,
          summary: item.summary,
          content: item.content,
          imageUrl: item.imageUrl,
          published: item.published,
          discoveredAt: item.discoveredAt,
          kind: item.kind,
          tags: const ['picarto', 'following'],
          nsfw: item.nsfw,
          feedTitle: 'Picarto Following',
          feedUrl: picartoFeedUrl,
          authorName: item.authorName,
          authorAvatarUrl: item.authorAvatarUrl,
          authorUrl: item.authorUrl,
        ),
    ],
  );
}

Future<FeedParseResult> fetchPicartoCatalogFeed(
  String url, {
  Dio? dio,
  String? token,
  bool nsfw = false,
}) async {
  final bool shop = isPicartoShopFeedUrl(url);
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    shop
        ? 'https://ptvintern.picarto.tv/api/explore/shop/products'
        : 'https://ptvintern.picarto.tv/api/explore/commissions',
    queryParameters: shop
        ? {
            'first': 20,
            'page': 1,
            'orderBy[order]': 'DESC',
            'orderBy[field]': 'created_at',
          }
        : {
            'first': 20,
            'page': 1,
            'order_by[field]': 'newest',
            'order_by[order]': 'DESC',
          },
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
  return shop
      ? parsePicartoShopFeed(response.data, nsfw: nsfw)
      : parsePicartoCommissionsFeed(response.data, nsfw: nsfw);
}

Future<FeedParseResult> fetchPicartoFollowingFeed({
  required int userId,
  Dio? dio,
  String? token,
  bool nsfw = false,
}) async {
  final Response<Object?> response = await (dio ?? Dio()).get<Object?>(
    'https://ptvintern.picarto.tv/api/following/$userId',
    options: Options(
      headers: {
        'Accept': 'application/json',
        if (token != null && token.trim().isNotEmpty)
          'Authorization': 'Bearer ${token.trim()}',
      },
    ),
  );
  if ((response.statusCode ?? 200) >= 400) {
    throw FeedParseException(
      'Picarto following answered with HTTP ${response.statusCode}. Sign in on Picarto and try again.',
    );
  }
  return parsePicartoFollowingFeed(response.data, nsfw: nsfw);
}
