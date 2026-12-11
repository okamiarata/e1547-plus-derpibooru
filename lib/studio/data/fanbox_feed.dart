import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/feed.dart';

/// pixivFANBOX as a feed (Okami 2026-12-10). A creator's
/// public posts are readable without a session from the
/// site's own `post.listCreator` JSON (the same endpoint the
/// creator page reads; verified public in RSSHub's fanbox
/// route notes). Paywalled posts stay paywalled: a restricted
/// post becomes a Card with its public title/excerpt/cover
/// and a supporters-only note, never its body. The followed-
/// creators home needs a FANBOX website session whose
/// contract is not mapped yet, so that surface answers
/// honestly until a HAR maps it — no endpoint is invented
/// and no credentials are borrowed.
const String fanboxHomeFeedUrl = 'fanbox://home';
const String fanboxFeedTitle = 'pixivFANBOX';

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

bool isFanboxFeedUrl(String url) =>
    url == fanboxHomeFeedUrl || fanboxFeedCreatorId(url) != null;

/// Virtual feed URL for a pasted FANBOX link: a creator page
/// (`<creator>.fanbox.cc`, `fanbox.cc/@<creator>`, or a post
/// under one) subscribes that creator's public posts; the
/// bare home subscribes the followed-creators surface.
String? fanboxFeedUrlFromInput(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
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
    final String cover = _string(entry['coverImageUrl']);
    items.add(
      FeedItem(
        title: _string(entry['title']).isEmpty
            ? 'FANBOX post $id'
            : _string(entry['title']),
        link: 'https://www.fanbox.cc/@$creator/posts/$id',
        summary: [
          if (excerpt.isNotEmpty) excerpt,
          if (restricted)
            'Supporters-only post on FANBOX'
                '${fee > 0 ? ' (¥$fee plan)' : ''} — '
                'open it on FANBOX with your own access.',
        ].join('\n'),
        imageUrl: cover.isEmpty ? null : cover,
        published: DateTime.tryParse(_string(entry['publishedDatetime'])),
        nsfw: entry['hasAdultContent'] == true,
        feedTitle: '$fanboxFeedTitle @$creator',
        feedUrl: fanboxCreatorFeedUrl(creator),
      ),
    );
  }
  return items;
}

/// Fetches one FANBOX virtual feed. Creator feeds read the
/// public post list; the followed home needs a mapped
/// website session and says so instead of guessing.
Future<List<FeedItem>> fetchFanboxFeed(String url, {Dio? dio}) async {
  final String? creatorId = fanboxFeedCreatorId(url);
  if (creatorId == null) {
    throw const FormatException(
      'The FANBOX followed-creators feed needs your FANBOX '
      'website session, whose contract is not mapped yet. '
      'Paste a creator link (fanbox.cc/@creator) to follow '
      'their public posts, or send a fanbox-home.har '
      'recorded while reloading fanbox.cc signed in and '
      'scrolling your home feed (no Cookie/Authorization).',
    );
  }
  final Dio client = dio ?? Dio();
  final Response response;
  try {
    response = await client.get(
      'https://api.fanbox.cc/post.listCreator',
      queryParameters: {'creatorId': creatorId, 'limit': 20},
      options: Options(
        responseType: ResponseType.plain,
        headers: const {
          'Origin': 'https://www.fanbox.cc',
          'Referer': 'https://www.fanbox.cc/',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    throw FormatException(
      'Could not reach FANBOX'
      '${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
    );
  }
  if (response.statusCode != 200) {
    throw FormatException(
      'FANBOX served no public posts for @$creatorId '
      '(HTTP ${response.statusCode}). The creator may not '
      'exist or may be supporters-only.',
    );
  }
  Object? payload;
  try {
    payload = jsonDecode(response.data?.toString() ?? '');
  } on FormatException {
    payload = null;
  }
  final List<FeedItem> items = fanboxFeedItemsFromJson(
    payload,
    creatorId: creatorId,
  );
  if (items.isEmpty) {
    throw FormatException(
      'FANBOX served no public posts for @$creatorId. '
      'Their posts may all be supporters-only.',
    );
  }
  return items;
}
