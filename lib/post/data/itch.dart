/// itch.io Gallery parsing (§440): `.game_cell` listing
/// cards and the project detail page (Product JSON-LD,
/// screenshots, description), read as guest HTML. See
/// shared itch.dart for the source contract.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// §529 itch.io answered 429 and Home sat on grey tiles:
/// every surface (browse, detail, collections covers,
/// forum, feed) fired its own request, in parallel, and
/// retries multiplied the burst. All itch HTML/API traffic
/// now goes through one serialized queue with a minimum
/// interval, identical in-flight GETs are deduped, GET
/// answers are cached briefly, and a 429 starts a cooldown
/// (Retry-After when served) during which new requests
/// fail fast with an honest wait-and-retry message instead
/// of hammering the limit. Cached pages still open during
/// the cooldown. POSTs are never cached or deduped, only
/// serialized. Cache keys carry only a hash of the session
/// / API key, never the value.
const Duration _itchMinInterval = Duration(milliseconds: 350);
const Duration _itchCacheTtl = Duration(minutes: 5);
final Map<String, ({DateTime at, Object? value})> _itchCache = {};
final Map<String, Future<Object?>> _itchInFlight = {};
Future<void> _itchQueue = Future<void>.value();
DateTime? _itchLastStart;
DateTime? _itchCooldownUntil;

/// Test hook: forget cache, queue timing and cooldown.
void debugResetItchRequestGate() {
  _itchCache.clear();
  _itchInFlight.clear();
  _itchQueue = Future<void>.value();
  _itchLastStart = null;
  _itchCooldownUntil = null;
}

String _itchRateLimitMessage() {
  final DateTime? until = _itchCooldownUntil;
  final int seconds = until == null
      ? 0
      : (until.difference(DateTime.now()).inMilliseconds / 1000).ceil();
  return 'itch.io is rate-limiting requests (429). '
      '${seconds > 0 ? 'Wait about ${seconds}s, then ' : ''}'
      'tap Retry. Pages already loaded still open from cache.';
}

ItchException _itch429(DioException e) {
  final String? retryAfter = e.response?.headers.value('retry-after');
  final int? seconds = int.tryParse(retryAfter?.trim() ?? '');
  final Duration wait = Duration(seconds: (seconds ?? 30).clamp(5, 600));
  _itchCooldownUntil = DateTime.now().add(wait);
  return ItchException(_itchRateLimitMessage());
}

Future<T> _itchRequest<T>(String? cacheKey, Future<T> Function() run) {
  if (cacheKey != null) {
    final ({DateTime at, Object? value})? hit = _itchCache[cacheKey];
    if (hit != null && DateTime.now().difference(hit.at) < _itchCacheTtl) {
      return Future<T>.value(hit.value as T);
    }
    final Future<Object?>? pending = _itchInFlight[cacheKey];
    if (pending != null) return pending.then((value) => value as T);
  }
  final Future<T> future = _itchQueue.then((_) async {
    if (cacheKey != null) {
      final ({DateTime at, Object? value})? hit = _itchCache[cacheKey];
      if (hit != null && DateTime.now().difference(hit.at) < _itchCacheTtl) {
        return hit.value as T;
      }
    }
    final DateTime? cooldown = _itchCooldownUntil;
    if (cooldown != null && DateTime.now().isBefore(cooldown)) {
      throw ItchException(_itchRateLimitMessage());
    }
    final DateTime? last = _itchLastStart;
    if (last != null) {
      final Duration gap = DateTime.now().difference(last);
      if (gap < _itchMinInterval) {
        await Future<void>.delayed(_itchMinInterval - gap);
      }
    }
    _itchLastStart = DateTime.now();
    return run();
  });
  _itchQueue = future.then<void>((_) {}, onError: (Object _) {});
  if (cacheKey != null) {
    _itchInFlight[cacheKey] = future;
    unawaited(
      future.then<void>(
        (value) {
          _itchCache[cacheKey] = (at: DateTime.now(), value: value);
          _itchInFlight.remove(cacheKey);
        },
        onError: (Object _) {
          _itchInFlight.remove(cacheKey);
        },
      ),
    );
  }
  return future;
}

Future<String> itchHtmlGet(Dio dio, String url, {CancelToken? cancelToken}) {
  final String session =
      '${dio.options.headers['cookie'] ?? dio.options.headers['Cookie'] ?? ''}';
  return _itchRequest<String>('html|$url|${session.hashCode}', () async {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        url,
        options: Options(responseType: ResponseType.plain),
        cancelToken: cancelToken,
      );
      return response.data?.toString() ?? '';
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      if (e.response?.statusCode == 429) throw _itch429(e);
      throw ItchException(
        'itch.io did not answer (${e.response?.statusCode ?? e.type.name}). '
        'Check your connection and try again.',
      );
    }
  });
}

String _tagSlug(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path ?? '';
  final int dot = path.lastIndexOf('.');
  return dot < 0 ? 'jpg' : path.substring(dot + 1).toLowerCase();
}

/// §505: every itch post built anywhere (API collection,
/// browse, detail) is remembered by game id, so byIds /
/// pool export / Favorites resolve games that only ever
/// arrived through PoolClient. A partial browse card never
/// overwrites a richer post already known.
final Map<int, Post> _itchKnownPosts = {};

Post? itchKnownPost(int id) => _itchKnownPosts[id];

void registerItchKnownPost(Post post) {
  if (post.id <= 0) return;
  final Post? known = _itchKnownPosts[post.id];
  if (known != null && !isItchPartialPost(known) && isItchPartialPost(post)) {
    return;
  }
  _itchKnownPosts[post.id] = post;
  final String? url = post.sources.firstOrNull;
  if (url != null) registerItchGameUrl(post.id, url);
}

Post _itchPost({
  required int id,
  required String title,
  required String url,
  required String creator,
  String creatorName = '',
  String? cover,
  String price = '',
  String genre = '',
  String blurb = '',
  String extra = '',
  List<String> itemTags = const [],
  bool adult = false,
  DateTime? createdAt,
  Relationships? relationships,
  String? file,
  bool isFavorited = false,
}) {
  final String description = [
    title,
    if (blurb.isNotEmpty) blurb,
    if (price.isNotEmpty) 'Price: $price',
    if (creatorName.isNotEmpty) 'Creator: $creatorName',
    if (creator.isNotEmpty) 'Creator: ${itchCreatorUrl(creator)}',
    if (genre.isNotEmpty) 'Genre: $genre',
    if (extra.isNotEmpty) extra,
    'Get it on itch.io (manual checkout${adult ? ', adult project' : ''}): $url',
  ].join('\n');
  final Post post = Post(
    id: id,
    file: file ?? cover,
    sample: cover,
    preview: cover,
    width: 1000,
    height: 800,
    ext: _extensionOf(file ?? cover),
    size: 0,
    variants: null,
    tags: {
      'general': [
        if (adult) 'adult',
        'itch_project',
        if (genre.isNotEmpty) _tagSlug(genre),
        ...itemTags.map(_tagSlug).where((tag) => tag.isNotEmpty),
      ],
      if (creator.isNotEmpty) 'artist': [creator],
    },
    uploaderId: 0,
    uploaderName: creator.isEmpty ? null : creator,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: adult ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: isFavorited,
    commentCount: 0,
    description: description,
    sources: [url, if (creator.isNotEmpty) itchCreatorUrl(creator)],
    pools: const [],
    relationships:
        relationships ??
        const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
  );
  registerItchKnownPost(post);
  return post;
}

/// Listing cards from any itch.io browse/search/creator
/// page, in served order, deduped by game id.
List<Post> itchPostsFromHtml(String html, {String? creator}) {
  final Document document = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element card in document.querySelectorAll(
    '.game_cell[data-game_id]',
  )) {
    final int? id = int.tryParse(card.attributes['data-game_id'] ?? '');
    if (id == null || id <= 0 || !seen.add(id)) continue;
    final Element? titleLink = card.querySelector(
      '.title.game_link, a.game_link, .game_title a',
    );
    final String url = titleLink?.attributes['href']?.trim() ?? '';
    if (url.isEmpty) continue;
    final Element? authorLink = card.querySelector('.game_author a');
    final String cardCreator =
        itchCreatorOf(authorLink?.attributes['href'] ?? '') ??
        itchCreatorOf(url) ??
        creator ??
        '';
    final Element? image = card.querySelector('img');
    String? cover =
        image?.attributes['data-lazy_src'] ??
        image?.attributes['src'] ??
        image?.attributes['data-src'];
    if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
    final String price =
        card
            .querySelector('.price_tag .price_value, .price_value')
            ?.text
            .trim() ??
        '';
    final bool adult =
        card.classes.contains('adult') ||
        card.querySelector('.adult_tag, .game_adult') != null;
    posts.add(
      _itchPost(
        id: id,
        title: titleLink?.text.trim().isNotEmpty == true
            ? titleLink!.text.trim()
            : 'itch.io project $id',
        url: url,
        creator: cardCreator,
        creatorName: authorLink?.text.trim() ?? '',
        cover: (cover == null || cover.isEmpty) ? null : cover,
        price: price,
        genre: card.querySelector('.game_genre')?.text.trim() ?? '',
        blurb:
            card.querySelector('.game_text')?.attributes['title']?.trim() ??
            card.querySelector('.game_text')?.text.trim() ??
            '',
        adult: adult,
      ),
    );
  }
  return posts;
}

/// Synthetic post id for screenshot [page] (1-based beyond
/// the cover) of a project, like BOOTH item images: the
/// screenshots are the project's pool children.
int itchScreenshotPostId(int gameId, int page) =>
    page <= 0 ? gameId : -(gameId * 1000 + page);

({int gameId, int page})? itchDecodeScreenshotPostId(int postId) {
  if (postId >= 0) return null;
  final int raw = -postId;
  final int page = raw % 1000;
  if (page <= 0 || page > 100) return null;
  return (gameId: raw ~/ 1000, page: page);
}

/// Project detail page: Product JSON-LD (name, image,
/// offers price, author), screenshots, description, tags
/// and the info table. [url] is the canonical project URL;
/// [listPost] is the card it was opened from, when known.
Post itchPostFromDetailHtml(
  String html, {
  required String url,
  Post? listPost,
  int page = 0,
}) {
  final Document document = parse(html);
  Map<dynamic, dynamic> product = const {};
  for (final Element script in document.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      final Object? decoded = jsonDecode(script.text);
      final List<dynamic> entries = decoded is List ? decoded : [decoded];
      for (final Object? entry in entries) {
        if (entry is Map && entry['@type'] == 'Product') {
          product = entry;
        }
      }
    } on Object {
      continue;
    }
  }
  final int id =
      int.tryParse(
        document.querySelector('[data-game_id]')?.attributes['data-game_id'] ??
            '',
      ) ??
      (listPost != null && listPost.id > 0 ? listPost.id : 0);
  if (id <= 0) {
    throw const ItchException('That itch.io project is unavailable.');
  }
  final String creator = itchCreatorOf(url) ?? listPost?.uploaderName ?? '';
  final Object? author = product['author'];
  final String creatorName = author is Map
      ? (author['name']?.toString() ?? '')
      : '';
  final Object? offers = product['offers'];
  String price = '';
  if (offers is Map && offers['price'] != null) {
    final String currency = offers['priceCurrency']?.toString() ?? '';
    price = '${offers['price']} $currency'.trim();
  }
  if (price.isEmpty) {
    price =
        document
            .querySelector('.buy_row .price, .price_tag .price_value')
            ?.text
            .trim() ??
        '';
  }
  final List<String> screenshots = [];
  for (final Element link in document.querySelectorAll(
    '.screenshot_list a[href], a.screenshot_link[href]',
  )) {
    final String href = link.attributes['href']?.trim() ?? '';
    if (href.isNotEmpty && !screenshots.contains(href)) {
      screenshots.add(href);
    }
  }
  String? cover = product['image']?.toString();
  if (cover == null || cover.isEmpty) {
    cover = document
        .querySelector('meta[property="og:image"]')
        ?.attributes['content'];
  }
  if (cover == null || cover.isEmpty) cover = listPost?.preview;
  final List<String> images = [
    if (cover != null && cover.isNotEmpty) cover,
    ...screenshots.where((shot) => shot != cover),
  ];
  final List<String> itemTags = [
    for (final Element tag in document.querySelectorAll(
      'a[href*="/games/tag-"], .game_info_panel_widget a[href*="tag-"]',
    ))
      tag.text.trim(),
  ].where((tag) => tag.isNotEmpty).toSet().toList();
  final String descriptionText =
      document.querySelector('.formatted_description')?.text.trim() ?? '';
  final bool adult =
      document.querySelector('.adult_content, .content_warning') != null ||
      itemTags.any((tag) => _tagSlug(tag) == 'adult');
  final List<int> children = [
    for (int i = 1; i < images.length; i++) itchScreenshotPostId(id, i),
  ];
  final int shownPage = page.clamp(0, images.isEmpty ? 0 : images.length - 1);
  return _itchPost(
    id: shownPage == 0 ? id : itchScreenshotPostId(id, shownPage),
    title:
        product['name']?.toString() ??
        document.querySelector('h1.game_title')?.text.trim() ??
        'itch.io project $id',
    url: url,
    creator: creator,
    creatorName: creatorName,
    cover: images.isEmpty ? null : images.first,
    file: images.isEmpty ? null : images[shownPage],
    price: price,
    blurb: product['description']?.toString() ?? '',
    extra: descriptionText,
    itemTags: itemTags,
    adult: adult,
    createdAt: listPost?.createdAt,
    relationships: Relationships(
      parentId: shownPage == 0 ? null : id,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// A listing card is partial until the detail page adds
/// screenshots/description (same epoch marker as BOOTH).
bool isItchPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0 &&
    post.relationships.children.isEmpty;

/// Creator profile from the creator page: display name,
/// avatar and bio; null when the page has neither a name
/// nor project cards (unknown creator).
User? itchUserFromCreatorHtml(String html, {required String creator}) {
  final Document document = parse(html);
  final String name =
      document.querySelector('.profile_header .name, h1')?.text.trim() ?? '';
  final bool hasProjects =
      document.querySelector('.game_cell[data-game_id]') != null;
  if (name.isEmpty && !hasProjects) return null;
  String? avatar = document
      .querySelector('.profile_header img, img.avatar, .user_avatar img')
      ?.attributes['src']
      ?.trim();
  if (avatar != null && avatar.startsWith('//')) avatar = 'https:$avatar';
  final String bio =
      document.querySelector('.profile_bio, .user_bio')?.text.trim() ?? '';
  return User(
    id: 0,
    name: creator,
    avatarId: null,
    avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
    about: UserAbout(
      bio: [
        if (name.isNotEmpty && name != creator) name,
        if (bio.isNotEmpty) bio,
        itchCreatorUrl(creator),
      ].join('\n'),
      comission: null,
    ),
    stats: const UserStats(
      createdAt: null,
      levelString: 'itch.io creator',
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// §477 official API (api.itch.io) with the user's own API
/// key: profile + collections. Follows/feed have no API
/// endpoint, so those read the website session HTML.
Future<Object?> itchApi(
  Dio dio,
  String path, {
  required String apiKey,
  Map<String, Object?> query = const {},
  bool post = false,
  CancelToken? cancelToken,
}) {
  final String? cacheKey = post
      ? null
      : 'api|$path|${query.entries.map((e) => '${e.key}=${e.value}').join('&')}'
            '|${apiKey.hashCode}';
  return _itchRequest<Object?>(cacheKey, () async {
    try {
      final Response<Object?> response = await dio.request<Object?>(
        '$itchApiBaseUrl$path',
        queryParameters: query.isEmpty ? null : query,
        options: Options(
          method: post ? 'POST' : 'GET',
          headers: {'Authorization': 'Bearer $apiKey'},
        ),
        cancelToken: cancelToken,
      );
      final Object? data = response.data;
      if (data is Map && data['errors'] is List) {
        final List<dynamic> errors = data['errors'] as List<dynamic>;
        throw ItchException(
          'itch.io API: ${errors.join('; ')}. Check your API '
          'key in Edit account.',
        );
      }
      return data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      if (e.response?.statusCode == 429) throw _itch429(e);
      throw ItchException(
        'itch.io API did not answer '
        '(${e.response?.statusCode ?? e.type.name}). Check '
        'your API key and connection.',
      );
    }
  });
}

class ItchCollection {
  const ItchCollection({
    required this.id,
    required this.title,
    required this.url,
    required this.gamesCount,
    required this.isPrivate,
    this.description = '',
    this.hasGame,
    this.createdAt,
    this.updatedAt,
  });
  final int id;
  final String title;
  final String url;
  final int gamesCount;
  final bool isPrivate;
  final String description;
  final bool? hasGame;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  bool get isFavorites {
    final String t = title.trim().toLowerCase();
    return t == 'favorites' || t == 'favourites';
  }
}

ItchCollection? itchCollectionFromJson(Object? json) {
  if (json is! Map) return null;
  final int? id = (json['id'] as num?)?.toInt();
  if (id == null || id <= 0) return null;
  return ItchCollection(
    id: id,
    title: json['title']?.toString() ?? 'Collection $id',
    url: json['url']?.toString() ?? '$itchBaseUrl/c/$id',
    gamesCount: (json['games_count'] as num?)?.toInt() ?? 0,
    isPrivate: json['private'] == true,
    description: json['description']?.toString() ?? '',
    hasGame: json['has_game'] is bool ? json['has_game'] as bool : null,
    createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
    updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? ''),
  );
}

Future<({String username, String displayName, String? avatarUrl})>
itchApiProfile(
  Dio dio, {
  required String apiKey,
  CancelToken? cancelToken,
}) async {
  final Object? data = await itchApi(
    dio,
    '/profile',
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  final Object? user = data is Map ? data['user'] : null;
  if (user is! Map || (user['username']?.toString() ?? '').isEmpty) {
    throw const ItchException(
      'itch.io API key was not accepted. Generate your own '
      'key in itch.io account settings and paste it in '
      'Edit account.',
    );
  }
  return (
    username: user['username'].toString(),
    displayName: user['display_name']?.toString() ?? '',
    avatarUrl: user['cover_url']?.toString(),
  );
}

Future<List<ItchCollection>> itchApiCollections(
  Dio dio, {
  required String apiKey,
  int? gameId,
  CancelToken? cancelToken,
}) async {
  final Object? data = await itchApi(
    dio,
    '/profile/collections',
    apiKey: apiKey,
    query: {if (gameId != null) 'game_id': gameId},
    cancelToken: cancelToken,
  );
  final Object? list = data is Map ? data['collections'] : null;
  if (list is! List) return const [];
  return list.map(itchCollectionFromJson).whereType<ItchCollection>().toList();
}

/// One API game object → Gallery post (collection games,
/// owned keys). Creator from `user.username`/URL.
Post? itchPostFromApiGame(Object? json, {bool isFavorited = false}) {
  if (json is! Map) return null;
  final int? id = (json['id'] as num?)?.toInt();
  final String url = json['url']?.toString() ?? '';
  if (id == null || id <= 0 || url.isEmpty) return null;
  final Object? user = json['user'];
  final String creator =
      (user is Map ? user['username']?.toString() : null) ??
      itchCreatorOf(url) ??
      '';
  final int minPrice = (json['min_price'] as num?)?.toInt() ?? 0;
  final List<String> traits = [
    if (json['traits'] is List)
      for (final Object? t in json['traits'] as List<dynamic>) t.toString(),
  ];
  return _itchPost(
    id: id,
    title: json['title']?.toString() ?? 'itch.io project $id',
    url: url,
    creator: creator.toLowerCase(),
    creatorName: user is Map ? (user['display_name']?.toString() ?? '') : '',
    cover: json['cover_url']?.toString(),
    price: minPrice > 0 ? '\$${(minPrice / 100).toStringAsFixed(2)}' : '',
    genre: json['classification']?.toString() ?? '',
    blurb: json['short_text']?.toString() ?? '',
    itemTags: traits,
    isFavorited: isFavorited,
    createdAt:
        DateTime.tryParse(json['published_at']?.toString() ?? '') ??
        DateTime.tryParse(json['created_at']?.toString() ?? ''),
  );
}

Future<List<Post>> itchApiCollectionGames(
  Dio dio, {
  required String apiKey,
  required int collectionId,
  int page = 1,
  int perPage = 100,
  bool markFavorited = false,
  CancelToken? cancelToken,
}) async {
  final Object? data = await itchApi(
    dio,
    '/collections/$collectionId/collection-games',
    apiKey: apiKey,
    query: {'page': page, 'per_page': perPage},
    cancelToken: cancelToken,
  );
  final Object? list = data is Map ? data['collection_games'] : null;
  if (list is! List) return const [];
  return [
    for (final Object? entry in list)
      if (entry is Map)
        itchPostFromApiGame(entry['game'], isFavorited: markFavorited),
  ].whereType<Post>().toList();
}

/// Favorites collection, created on first use (§477).
Future<ItchCollection> itchFavoritesCollection(
  Dio dio, {
  required String apiKey,
  bool create = false,
  CancelToken? cancelToken,
}) async {
  final List<ItchCollection> all = await itchApiCollections(
    dio,
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  for (final ItchCollection c in all) {
    if (c.isFavorites) return c;
  }
  if (!create) {
    throw const ItchException(
      'No Favorites collection on itch.io yet. Heart a '
      'project in the app to create it, or make a '
      'collection titled Favorites on itch.io.',
    );
  }
  final Object? data = await itchApi(
    dio,
    '/collections',
    apiKey: apiKey,
    query: {'title': 'Favorites', 'private': 'false'},
    post: true,
    cancelToken: cancelToken,
  );
  final ItchCollection? created = itchCollectionFromJson(
    data is Map ? data['collection'] : null,
  );
  if (created == null) {
    throw const ItchException(
      'itch.io did not create the Favorites collection.',
    );
  }
  return created;
}

Future<void> itchSetFavorite(
  Dio dio, {
  required String apiKey,
  required int gameId,
  required bool favorite,
  CancelToken? cancelToken,
}) async {
  final ItchCollection fav = await itchFavoritesCollection(
    dio,
    apiKey: apiKey,
    create: favorite,
    cancelToken: cancelToken,
  );
  await itchApi(
    dio,
    '/collections/${fav.id}/${favorite ? 'add-game' : 'remove-game'}',
    apiKey: apiKey,
    query: {'game_id': gameId},
    post: true,
    cancelToken: cancelToken,
  );
}

/// §977 HAR pagination: browse/tag/feed page 2+ answers
/// JSON `{num_items, content, page|next_page}` where
/// content is the same card HTML. Feed cursors ride
/// `from_event=<next_page>`; listings ride `page=N`.
({List<Post> posts, int? nextCursor}) itchPostsFromListingJson(
  Object? json, {
  String? creator,
}) {
  if (json is! Map) return (posts: const [], nextCursor: null);
  final String content = json['content']?.toString() ?? '';
  return (
    posts: content.isEmpty
        ? const []
        : itchPostsFromHtml(content, creator: creator),
    nextCursor: (json['next_page'] as num?)?.toInt(),
  );
}

/// §977 feed document next-page cursor (`?from_event=N`).
int? itchFeedCursorFromHtml(String html) {
  final RegExpMatch? match = RegExp(r'from_event=(\d+)').firstMatch(html);
  return match == null ? null : int.tryParse(match.group(1)!);
}

Future<Object?> itchJsonGet(Dio dio, String url, {CancelToken? cancelToken}) {
  final String session =
      '${dio.options.headers['cookie'] ?? dio.options.headers['Cookie'] ?? ''}';
  return _itchRequest<Object?>('json|$url|${session.hashCode}', () async {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        url,
        options: Options(responseType: ResponseType.json),
        cancelToken: cancelToken,
      );
      return response.data;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      if (e.response?.statusCode == 429) throw _itch429(e);
      throw ItchException(
        'itch.io did not answer (${e.response?.statusCode ?? e.type.name}). '
        'Check your connection and try again.',
      );
    }
  });
}

/// §977 HAR add-to-collection form: csrf hidden field plus
/// a collection select whose option text is the title with
/// its count. Returns the Favorites collection id.
({String csrf, int? favoritesId}) itchAddToCollectionForm(String content) {
  final Document document = parse(content);
  final String csrf =
      document.querySelector('input[name="csrf_token"]')?.attributes['value'] ??
      '';
  int? favoritesId;
  for (final Element option in document.querySelectorAll(
    'select[name="collection[id]"] option',
  )) {
    final String title = option.text.trim().toLowerCase();
    if (title.startsWith('favorites') || title.startsWith('favourites')) {
      favoritesId = int.tryParse(option.attributes['value'] ?? '');
    }
  }
  return (csrf: csrf, favoritesId: favoritesId);
}

/// §977 heart with the website session alone (no API key):
/// GET the add-to-collection lightbox, POST add_to=existing
/// with the Favorites collection id, exactly as the HAR.
/// Removal has no captured route, so it stays API-key only.
Future<void> itchWebAddToFavorites(
  Dio dio, {
  required String projectUrl,
  CancelToken? cancelToken,
}) async {
  final String formUrl = '$projectUrl/add-to-collection?lightbox=1&source=game';
  final Object? data = await itchJsonGet(
    dio,
    formUrl,
    cancelToken: cancelToken,
  );
  final String content = data is Map ? data['content']?.toString() ?? '' : '';
  final ({String csrf, int? favoritesId}) form = itchAddToCollectionForm(
    content,
  );
  if (form.csrf.isEmpty || form.favoritesId == null) {
    throw const ItchException(
      'itch.io did not offer your Favorites collection. '
      'Reconnect the website session in Edit account, or '
      'add your API key there.',
    );
  }
  await _itchRequest<Object?>(null, () async {
    try {
      final Response<dynamic> response = await dio.post<dynamic>(
        '$projectUrl/add-to-collection',
        data: {
          'source': 'game',
          'csrf_token': form.csrf,
          'add_to': 'existing',
          'collection[id]': '${form.favoritesId}',
          'collection[title]': '',
          'collection[blurb]': '',
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
        cancelToken: cancelToken,
      );
      final Object? body = response.data;
      if (body is Map && body['success'] == true) return body;
      throw const ItchException(
        'itch.io did not confirm the favorite. Reconnect '
        'the website session in Edit account and try again.',
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      if (e.response?.statusCode == 429) throw _itch429(e);
      throw ItchException(
        'itch.io refused the favorite '
        '(${e.response?.statusCode ?? e.type.name}). '
        'Reconnect the website session and try again.',
      );
    }
  });
}

/// §977 HAR follow/unfollow: POST /-/follow|/-/unfollow on
/// the creator subdomain with game_id, source and the
/// csrf_token meta from the project page. Answers
/// `{following, success}`; never a local-only follow.
Future<bool> itchSetFollowWeb(
  Dio dio, {
  required String projectUrl,
  required int gameId,
  required bool follow,
  CancelToken? cancelToken,
}) async {
  final String html = await itchHtmlGet(
    dio,
    projectUrl,
    cancelToken: cancelToken,
  );
  final String csrf =
      parse(
        html,
      ).querySelector('meta[name="csrf_token"]')?.attributes['content'] ??
      '';
  final String? creator = itchCreatorOf(projectUrl);
  if (csrf.isEmpty || creator == null) {
    throw const ItchException(
      'itch.io follow needs the website session: sign in '
      'on itch.io in Edit account.',
    );
  }
  final String url =
      'https://$creator.itch.io/-/${follow ? 'follow' : 'unfollow'}'
      '?game_id=$gameId&source=game';
  return _itchRequest<bool>(null, () async {
    try {
      final Response<dynamic> response = await dio.post<dynamic>(
        url,
        data: {'csrf_token': csrf},
        options: Options(contentType: Headers.formUrlEncodedContentType),
        cancelToken: cancelToken,
      );
      final Object? body = response.data;
      if (body is Map && body['success'] == true) {
        return body['following'] == true;
      }
      throw const ItchException(
        'itch.io did not confirm the follow. Reconnect '
        'the website session in Edit account and try again.',
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
      if (e.response?.statusCode == 429) throw _itch429(e);
      throw ItchException(
        'itch.io refused the follow '
        '(${e.response?.statusCode ?? e.type.name}). '
        'Reconnect the website session and try again.',
      );
    }
  });
}

/// Followed creators parsed from signed-in feed/profile
/// HTML: `/profile/<name>` links, excluding [self].
/// Route shape is unverified without a HAR, so callers
/// surface an honest empty/error instead of faking.
List<String> itchFollowingFromHtml(String html, {String? self}) {
  final Document document = parse(html);
  final Set<String> names = {};
  for (final Element a in document.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final RegExpMatch? m = RegExp(
      r'itch\.io/profile/([A-Za-z0-9_-]+)',
    ).firstMatch(href);
    final String? name = m?.group(1)?.toLowerCase();
    if (name != null && name != self?.toLowerCase()) names.add(name);
  }
  return names.toList()..sort();
}
