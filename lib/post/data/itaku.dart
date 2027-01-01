/// Itaku submission parsing (§255): public JSON to [Post].
///
/// List rows carry no tags, so every row is enriched through
/// its detail endpoint before it can paint — the hard
/// prohibited-content rule must see tags/title/description
/// first (same shape as Inkbunny §209). Ratings SFW /
/// Questionable / NSFW map to s/q/e for the local NSFW
/// switch; nothing is written to any account.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

int _int(Object? value) =>
    value is num ? value.round() : int.tryParse('${value ?? ''}') ?? 0;

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (item is Map) _map(item),
];

String _tag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

String? _url(Object? value) {
  final String? url = _string(value);
  if (url == null) return null;
  return url.startsWith('http') ? url : '$itakuBaseUrl$url';
}

Rating itakuRating(Object? raw) => switch ('$raw'.toLowerCase()) {
  'nsfw' => Rating.e,
  'questionable' => Rating.q,
  _ => Rating.s,
};

List<String> _tagNames(Object? value) => [
  for (final Object? tag in (value as List? ?? const []))
    if (tag is Map && _string(tag['name']) != null)
      _tag(tag['name'] as String)
    else if (tag is String && _tag(tag).isNotEmpty)
      _tag(tag),
];

String _extOf(String? url, String fallback) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot >= 0) {
    final String ext = path.substring(dot + 1);
    if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return ext;
  }
  return fallback;
}

/// Section (gallery folder) ids of one detail image: they
/// are Itaku's pools in the app (`pool:<section id>`).
List<int> itakuSectionIds(Map<String, dynamic> image) => [
  for (final Map<String, dynamic> section in _maps(image['sections']))
    if (_int(section['id']) > 0) _int(section['id']),
];

/// One detail image as a [Post], or null when unusable.
Post? itakuPostFromImage(Map<String, dynamic> image) {
  final int id = _int(image['id']);
  if (id <= 0) return null;
  if (image['too_mature'] == true || image['blacklisted'] == true) {
    // The guest payload itself flags these as not for this
    // viewer; never paint a placeholder for them.
    return null;
  }
  final Map<String, dynamic> video = _map(image['video']);
  final String? videoUrl = _url(video['video'] ?? image['video_file']);
  final bool isVideo =
      videoUrl != null || image['is_thumbnail_for_video'] == true;
  final String? full = _url(image['image_xl'] ?? image['image']);
  final String? large = _url(image['image_lg'] ?? image['image']);
  final String? small = _url(image['image_sm'] ?? image['image']);
  final String title = _string(image['title']) ?? '';
  final String description =
      _string(image['description']) ?? _string(image['content']) ?? '';
  final String warning = _string(image['content_warning']) ?? '';
  final Map<String, dynamic> categorized = _map(image['categorized_tags']);
  final List<String> tags = {
    ..._tagNames(image['tags']),
    for (final Object? group in categorized.values) ..._tagNames(group),
    if (_string(image['maturity_rating']) != null)
      _tag(image['maturity_rating'] as String),
    if (isVideo) 'video',
  }.where((tag) => tag.isNotEmpty).toList();
  final DateTime posted =
      DateTime.tryParse(_string(image['date_added']) ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);
  return Post(
    id: id,
    file: isVideo ? (videoUrl ?? full) : full,
    sample: large ?? full ?? small,
    preview: small ?? large ?? full,
    width: _int(image['width']) > 0 ? _int(image['width']) : 400,
    height: _int(image['height']) > 0 ? _int(image['height']) : 400,
    ext: isVideo ? _extOf(videoUrl, 'mp4') : _extOf(full, 'jpg'),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: _int(image['owner']),
    uploaderName:
        _string(image['owner_username']) ?? _string(image['owner_displayname']),
    createdAt: posted,
    updatedAt: posted,
    score: _int(image['num_likes']),
    vote: null,
    isDeleted: false,
    rating: itakuRating(image['maturity_rating']),
    favCount: _int(image['num_likes']),
    isFavorited: image['liked_by_you'] == true,
    commentCount: _int(image['num_comments']),
    description: [
      if (title.isNotEmpty) title,
      if (warning.isNotEmpty) 'Content warning: $warning',
      if (description.isNotEmpty) description,
    ].join('\n\n'),
    sources: [itakuImageUrl(id)],
    pools: itakuSectionIds(image),
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// One text post (`/posts/<id>`) as a reading [Post]. The id
/// is negated so it can never collide with an image id;
/// [itakuSubmission] decodes it back to the post endpoint.
/// A post with gallery images keeps the first as cover and
/// the rest as children (image posts, positive ids).
Post? itakuPostFromPost(Map<String, dynamic> post) {
  final int id = _int(post['id']);
  if (id <= 0) return null;
  final List<Map<String, dynamic>> images = _maps(post['gallery_images']);
  final Post? cover = images.isEmpty ? null : itakuPostFromImage(images.first);
  final String title = _string(post['title']) ?? '';
  final String content = _string(post['content']) ?? '';
  final List<String> tags = {
    ..._tagNames(post['tags']),
    if (_string(post['maturity_rating']) != null)
      _tag(post['maturity_rating'] as String),
  }.where((tag) => tag.isNotEmpty).toList();
  final DateTime posted =
      DateTime.tryParse(_string(post['date_added']) ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);
  final List<int> children = [
    for (final Map<String, dynamic> image in images)
      if (_int(image['id']) > 0) _int(image['id']),
  ];
  return Post(
    id: -id,
    file: cover?.file,
    sample: cover?.sample,
    preview: cover?.preview,
    width: cover?.width ?? 400,
    height: cover?.height ?? 400,
    ext: 'txt',
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: _int(post['owner']),
    uploaderName:
        _string(post['owner_username']) ?? _string(post['owner_displayname']),
    createdAt: posted,
    updatedAt: posted,
    score: _int(post['num_likes']),
    vote: null,
    isDeleted: false,
    rating: itakuRating(post['maturity_rating']),
    favCount: _int(post['num_likes']),
    isFavorited: post['liked_by_you'] == true,
    commentCount: _int(post['num_comments']),
    description: [
      if (title.isNotEmpty) title,
      if (content.isNotEmpty) content,
    ].join('\n\n'),
    sources: [itakuPostUrl(id)],
    pools: const [],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// Detail of one image (positive id) or text post
/// (negative id, see [itakuPostFromPost]).
Future<Post> itakuSubmission(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
  Map<String, String> headers = const {},
}) async {
  if (id < 0) {
    final Object? data = await itakuApi(
      dio,
      '/api/posts/${-id}/',
      cancelToken: cancelToken,
      headers: headers,
    );
    final Post? post = itakuPostFromPost(_map(data));
    if (post == null) {
      throw const ItakuException(
        'That Itaku post is unavailable (deleted or not public).',
      );
    }
    return post;
  }
  final Object? data = await itakuApi(
    dio,
    '/api/galleries/images/$id/',
    cancelToken: cancelToken,
    headers: headers,
  );
  final Post? post = itakuPostFromImage(_map(data));
  if (post == null) {
    throw const ItakuException(
      'That Itaku image is unavailable (deleted or not public).',
    );
  }
  return post;
}

/// Owner id of [username] (`id:<n>` passes through), or
/// null when the profile does not exist publicly.
Future<int?> itakuUserId(
  Dio dio,
  String username, {
  CancelToken? cancelToken,
}) async {
  final String name = username.trim().replaceFirst('@', '');
  if (name.toLowerCase().startsWith('id:')) {
    return int.tryParse(name.substring(3));
  }
  if (name.isEmpty) return null;
  try {
    final Object? data = await itakuApi(
      dio,
      '/api/user_profiles/${Uri.encodeComponent(name)}/',
      cancelToken: cancelToken,
    );
    final int owner = _int(_map(data)['owner']);
    return owner > 0 ? owner : null;
  } on ItakuException {
    return null;
  }
}

/// §361 own/artist profile row (`/api/user_profiles/<name>/`,
/// same fields as the follows rows): id + avatar.
Future<({int id, String? avatarUrl, String displayName})?> itakuUserProfile(
  Dio dio,
  String username, {
  CancelToken? cancelToken,
}) async {
  final String name = username.trim().replaceFirst('@', '');
  if (name.isEmpty) return null;
  try {
    final Object? data = await itakuApi(
      dio,
      '/api/user_profiles/${Uri.encodeComponent(name)}/',
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> row = _map(data);
    final int owner = _int(row['owner']);
    if (owner <= 0) return null;
    return (
      id: owner,
      avatarUrl: _url(
        row['avatar_md'] ?? row['avatar_sm'] ?? row['owner_avatar'],
      ),
      displayName: _string(row['displayname']) ?? name,
    );
  } on ItakuException {
    return null;
  }
}

class ItakuSearchQuery {
  const ItakuSearchQuery({
    this.requiredTags = const [],
    this.negativeTags = const [],
    this.optionalTags = const [],
    this.username,
    this.postId,
    this.poolId,
    this.favUsername,
    this.rating,
    this.contentType,
    this.ordering = '-date_added',
    this.dateRange = '',
    this.textPosts = false,
    this.byFollowing = false,
    this.maturityRatings = const ['SFW', 'Questionable', 'NSFW'],
  });

  final List<String> requiredTags;
  final List<String> negativeTags;
  final List<String> optionalTags;
  final String? username;
  final int? postId;

  /// Gallery section id (`pool:<id>`).
  final int? poolId;

  /// Starred images of this user (`fav:<username>`).
  final String? favUsername;

  /// `s`, `q` or `e`, filtered locally from the detail rating.
  final String? rating;

  /// Gallery chip: image/video/reading/music/web.
  final String? contentType;
  final String ordering;

  /// §1323: site Trending window (`3_days`); '' = all
  /// time (Newest/Home HAR shape §1276).
  final String dateRange;

  /// `type:reading` reads text posts instead of images.
  final bool textPosts;

  /// §333 Post Updates: only artists followed on Itaku
  /// (`by_following=true`, HAR 2026-12-14).
  final bool byFollowing;

  /// §1192: maturity sent server-side. With the app NSFW
  /// switch off the client narrows this to SFW+Questionable
  /// (the site's own Newest shape) instead of fetching the
  /// newest NSFW page and dropping it locally, which left
  /// older SFW rows posing as the newest.
  final List<String> maturityRatings;

  /// §1257: same query with another starred user
  /// (fav:me resolved to the signed-in account),
  /// preserving chip/ordering/maturity.
  ItakuSearchQuery withFavUsername(String? name) => ItakuSearchQuery(
    requiredTags: requiredTags,
    negativeTags: negativeTags,
    optionalTags: optionalTags,
    username: username,
    postId: postId,
    poolId: poolId,
    favUsername: name,
    rating: rating,
    contentType: contentType,
    ordering: ordering,
    dateRange: dateRange,
    textPosts: textPosts,
    byFollowing: byFollowing,
    maturityRatings: maturityRatings,
  );

  ItakuSearchQuery withMaturityRatings(List<String> ratings) =>
      ItakuSearchQuery(
        requiredTags: requiredTags,
        negativeTags: negativeTags,
        optionalTags: optionalTags,
        username: username,
        postId: postId,
        poolId: poolId,
        favUsername: favUsername,
        rating: rating,
        contentType: contentType,
        ordering: ordering,
        dateRange: dateRange,
        textPosts: textPosts,
        byFollowing: byFollowing,
        maturityRatings: ratings,
      );

  /// §1255 (Okami 2026-12-30 19:20 CST, PC build
  /// §1222–§1250: «En itaku ahora aparecen posts de
  /// solo texto en home, osea que se esta usando la
  /// feed principal»; enmienda 19:23 CST capturas
  /// Feed/Images: «Deberia aparecer la sección de
  /// imagenes con newest y el rating con nsfw, no
  /// el contenido de la feed»): Gallery Home/All is
  /// the site Images section — images+videos,
  /// ordering `-date_added` (Newest), maturity
  /// SFW+Questionable+NSFW server-side (narrowed to
  /// SFW+Questionable only when the app NSFW switch
  /// is off, §1192) — never the main Feed. Text
  /// posts live only under Reading (`type:reading`);
  /// the §1192 All merge of the text leg is retired.
  /// Enmienda 19:24 CST: «Lo mismo para hot, solo
  /// que en hot es usando trending» — Hot is the
  /// same Images section with Trending ordering
  /// (`-hotness_score`, reached via the app Hot query
  /// `order:rank`) and the same maturity incl.
  /// NSFW, never the Feed either.
  bool get allTypes => false;

  ItakuSearchQuery asTextPosts() => ItakuSearchQuery(
    requiredTags: requiredTags,
    negativeTags: negativeTags,
    optionalTags: optionalTags,
    username: username,
    postId: postId,
    poolId: poolId,
    favUsername: favUsername,
    rating: rating,
    contentType: 'reading',
    ordering: ordering,
    dateRange: dateRange,
    textPosts: true,
    byFollowing: byFollowing,
    maturityRatings: maturityRatings,
  );
}

/// §1192 (Okami 2026-12-30 11:55 CST, PC build
/// §1162–§1189: «la home de itaku realmente no esta
/// mostrando lo nuevo», app Video grid vs site Images
/// Newest): ordering `-date_added` and maturity sent
/// server-side (never fetch-newest-then-drop locally).
/// §1225 (Okami 2026-12-30 14:49 CST, PC build
/// §1190–§1221: «itaku ya no carga con sesión», Home
/// All Failed 400): §1192 also sent the UI label
/// `date_range: All time` plus empty `is_video`/`text`
/// and explicit `by_following=false`; signed-in the
/// API answers 400 to that shape. The proven API
/// shape (gallery-dl extractor, pre-§1192 Home) is
/// `date_range: ''` (= all time) with empty/absent
/// filters omitted entirely — never send a filter
/// with an empty value.
/// §1276 enmienda HAR (Okami 2026-12-31 09:53 CST,
/// `itaku-ratings.har`: «Te mando un har activando
/// los ratings de itaku»): the site Images request
/// itself, toggling ratings on Home, is
/// `by_following=false&ordering=-date_added&
/// date_range=&maturity_rating=SFW[&…Questionable]
/// [&…NSFW]&liked_status=&text=&use_blacklist=true&
/// page=1&page_size=30&visibility=PUBLIC` — 200 with
/// 30 SFW, then 27+3 Questionable, then 19 SFW +
/// 2 Questionable + 9 NSFW. So the §1225 400 was
/// the UI-label date_range, not these empties: the
/// app omitted by_following/liked_status/text, sent
/// use_blacklist only for Following and added
/// PROFILE_ONLY the site Home never sends. Public
/// feed (Home/Hot/search) now sends the HAR shape
/// verbatim; scoped artist/Favorites/pool legs keep
/// PROFILE_ONLY so profile-only works stay visible
/// there. HAR is sanitized (no Cookie/Authorization
/// headers to inspect), so auth mode stays as
/// §1272/§1276 seeded it.
/// §1289 (Okami 2026-12-31 11:47 CST, PC build
/// §1276–§1285: «Itaku ya no me carga bien», Home
/// skeleton): the §1276 hidden NSFW retry ran on
/// every Dio page carrying zero e-rated rows — up to
/// six fill attempts per grid page, 25 s each, behind
/// the serial hidden queue — so Home sat skeleton
/// instead of painting the Dio page it already had.
/// The retry now runs once per client, first page
/// only, bounded 12 s; later pages paint Dio at once.
bool itakuNsfwHiddenRetryAllowed({
  required bool nsfwAsked,
  required bool sessionSaved,
  required bool firstPage,
  required bool alreadyTried,
}) => nsfwAsked && sessionSaved && firstPage && !alreadyTried;

/// §1301 (Okami 2026-12-31 13:01 CST, PC build
/// §1286–§1299: «Itaku sigue sin cargar, algo paso
/// en estas ultimas 2 builds que ya ni carga
/// itaku»): §1276 HAR shape sends use_blacklist=true
/// always; with an expired saved token (§1272
/// seeding) Dio can 401/403 before the hidden leg
/// ever runs, and §1289's 12 s hidden cap still
/// retained a received Dio page behind skeleton.
/// Guest fallback paints public Home/Hot; hidden
/// NSFW retry is capped short, never skeleton-long.
/// Enmienda §1301 (Okami 2026-12-31 13:02 CST:
/// «Perdona, si cargo, solo tardo mucho»): it did
/// load — slowness, not an eternal skeleton, and
/// no 401/403 is proven; the guest retry stays a
/// refusal guard, not the named cause. The stack
/// retaining the first paint is the slow list leg
/// (§1270 log: pages 3.6–7.9 s apart), detail
/// enrichment behind batch barriers, the hidden
/// NSFW retry, and fill attempts fetching another
/// slow page to top 27 rows up to 30. Enrichment
/// now runs as a continuous pool (same concurrency
/// §1270 chose, no batch straggler) and a page
/// two-thirds full paints instead of filling.
/// §1302 (Okami 2026-12-31 13:03 CST, PC build
/// §1286–§1299: «Tambien tarda en recargar con
/// scroll, y si te das cuenta aun no muestra
/// nsfw»): the §1301 4 s cap starved the hidden
/// leg (page load + in-page fetch never fits),
/// its timeout then armed the 10 min cooldown,
/// so NSFW could never land. The hidden leg now
/// runs in parallel with Dio (client.dart) with
/// a realistic cap; Dio NSFW wins without waiting.
/// §1320 (Okami 2026-12-31 18:09 CST, PC build
/// §1300–§1309: «itaku sigue son mostrar nsfw»):
/// the §1302 parallel leg was unreachable — starting
/// it set _itakuNsfwHiddenTried, and the post-Dio gate
/// re-ran itakuNsfwHiddenRetryAllowed with that same
/// flag, so it always returned the Dio page without
/// awaiting hiddenRun. The await decision is now its
/// own helper: a started leg is awaited whenever Dio
/// served zero e-rated rows. The 12 s cap was also
/// shorter than desktop readiness (~30 s, class
/// §1306/§1316) plus the script's own 12 s fetch
/// abort, abandoning the leg in the serial hidden
/// queue and arming the cooldown; 45 s covers both,
/// and Dio NSFW still wins without waiting.
const Duration itakuNsfwHiddenTimeout = Duration(seconds: 45);

bool itakuAwaitHiddenNsfw({
  required bool hiddenStarted,
  required bool dioHasNsfw,
}) => hiddenStarted && !dioHasNsfw;

bool itakuGuestRetryAllowed({
  required int? status,
  required bool sessionSaved,
  required bool fav,
}) => sessionSaved && !fav && (status == 401 || status == 403);

/// §1301 enmienda: detail-enrichment concurrency,
/// the §1270 rate-limit-safe width, run as a pool.
/// §1302: scroll pages enrich ~30 tagless list
/// rows through detail; pool 4 made every scroll
/// page wait ~8 serial detail rounds. 8 halves
/// that, still under the §1270 burst of 15 that
/// tripped the rate limit, and the shared 429
/// cooldown in itakuApi still guards the leg.
const int itakuEnrichConcurrency = 8;

/// §1301 enmienda: a grid page at least two-thirds
/// full paints; topping it up costs another slow
/// list leg (plus its enrichment) behind skeleton.
/// Cursor state is kept either way, so scroll
/// continues from the next real page. Heavily
/// filtered searches (rating/tag) stay under the
/// threshold and keep filling as before.
bool itakuFillSatisfied({required int collected, required int perPage}) =>
    perPage > 0 && collected * 3 >= perPage * 2;

/// §1289 enmienda (log 2026-12-31 11:48 CST): three
/// `nsfw-failed-timeout seeded=2 storage=1` legs ~27 s
/// apart — a fresh client per refresh re-ran the
/// blocking retry. A failed hidden leg cools down
/// across clients; Dio paints meanwhile.
const Duration itakuNsfwHiddenCooldown = Duration(minutes: 2);

bool itakuNsfwHiddenCoolingDown(DateTime? failedAt, DateTime now) =>
    failedAt != null && now.difference(failedAt) < itakuNsfwHiddenCooldown;

Map<String, Object?> itakuImagesQueryParams(
  ItakuSearchQuery query, {
  required int pageSize,
  String? cursor,
  int? ownerId,
  int? starsOf,
}) => {
  'by_following': query.byFollowing ? 'true' : 'false',
  'ordering': starsOf != null ? '-like_date' : query.ordering,
  'date_range': starsOf != null ? '' : query.dateRange,
  'maturity_rating': query.maturityRatings,
  'liked_status': '',
  'text': '',
  'use_blacklist': 'true',
  if (query.contentType == 'video') 'is_video': 'true',
  if (query.contentType == 'image') 'is_video': 'false',
  'visibility':
      ownerId != null ||
          starsOf != null ||
          query.username != null ||
          query.favUsername != null ||
          query.poolId != null
      ? const ['PUBLIC', 'PROFILE_ONLY']
      : const ['PUBLIC'],
  'page': '1',
  'page_size': '$pageSize',
  if (cursor != null) 'cursor': cursor,
  if (query.requiredTags.isNotEmpty) 'required_tags': query.requiredTags,
  if (query.negativeTags.isNotEmpty) 'negative_tags': query.negativeTags,
  if (query.optionalTags.isNotEmpty) 'optional_tags': query.optionalTags,
  if (ownerId != null) 'owner': ownerId,
  if (starsOf != null) 'stars_of': starsOf,
  if (query.poolId != null) 'sections': query.poolId,
};

/// §1225: text-post leg, same proven shape as images
/// (no `by_following=false`, no UI-label date_range);
/// `owner` only when resolved — a null owner encoded
/// as an empty filter is another 400 shape.
Map<String, Object?> itakuPostsQueryParams(
  ItakuSearchQuery query, {
  required int pageSize,
  String? cursor,
  int? ownerId,
}) => {
  'date_range': query.dateRange,
  'maturity_rating': query.maturityRatings,
  'ordering': query.ordering,
  'page': '1',
  'page_size': '$pageSize',
  if (query.byFollowing) 'by_following': 'true',
  if (query.byFollowing) 'use_blacklist': 'true',
  if (cursor != null) 'cursor': cursor,
  if (query.requiredTags.isNotEmpty) 'required_tags': query.requiredTags,
  if (query.negativeTags.isNotEmpty) 'negative_tags': query.negativeTags,
  if (query.optionalTags.isNotEmpty) 'optional_tags': query.optionalTags,
  if (ownerId != null) 'owner': ownerId,
};

/// Translates the Gallery tag box to Itaku's public search.
///
/// - empty: newest public images
/// - plain words: required tags; `~tag` optional, `-tag`
///   negative (all three are real API parameters)
/// - `user:`/`uploader:`/`artist:`: that artist's gallery
/// - `id:` one image; `pool:<section id>` one section;
///   `fav:<username>` that user's starred images
/// - `rating:s|q|e`, `type:image|video|reading` local/API
/// - `order:date|score|hot|rank|trending`:
///   `-date_added` / `-hotness_score` (§1255: the app
///   Hot section sends `order:rank`, which must land
///   on the site Images Trending ordering, not fall
///   back to Newest. §1322 Okami 2026-12-31 18:51 CST
///   PC build §1310–§1321: «home y hot en itaku son
///   iguales, en vez de ser newest en home y trending
///   en hot» — §1255 guessed `-num_likes`, which the
///   galleries/images endpoint does not honor, so it
///   silently served its `-date_added` default and Hot
///   repeated Home. The site's own trending ordering
///   is `-hotness_score` (its feed links carry
///   `ordering=-hotness_score`); `order:score|likes|
///   favs` keep `-num_likes` as the most-liked sort)
ItakuSearchQuery itakuSearchQuery(String tags) {
  final List<String> required = [];
  final List<String> negative = [];
  final List<String> optional = [];
  String? username;
  int? postId;
  int? poolId;
  String? favUsername;
  String? rating;
  String? contentType;
  String ordering = '-date_added';
  String dateRange = '';
  bool textPosts = false;
  bool byFollowing = false;
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String lower = raw.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      username = raw.substring(raw.indexOf(':') + 1);
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(raw.substring(3));
    } else if (lower.startsWith('pool:')) {
      poolId = int.tryParse(raw.substring(5));
    } else if (lower.startsWith('fav:') || lower.startsWith('favoritedby:')) {
      favUsername = raw.substring(raw.indexOf(':') + 1);
    } else if (lower == 'rating:s' || lower == 'rating:safe') {
      rating = 's';
    } else if (lower == 'rating:q') {
      rating = 'q';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (lower.startsWith('type:')) {
      contentType = lower.substring(5);
      textPosts = contentType == 'reading';
    } else if (lower == 'itaku:by-following') {
      byFollowing = true;
    } else if (lower.startsWith('order:')) {
      // §1323 (Okami 2026-12-31 18:54 CST, PC build
      // §1310–§1321: «En itaku si carga home pero hot
      // no»): shipped Hot ordered `-num_likes` over
      // all time — the expensive leg that 429'd/timed
      // out (§1270 log) while Home Newest loaded. The
      // site's own Trending shape pairs
      // `-hotness_score` with `date_range=3_days`
      // (its feed links); Hot sends both, never the
      // all-time likes sort.
      dateRange = switch (lower.substring(6)) {
        'hot' || 'rank' || 'trending' => '3_days',
        _ => '',
      };
      ordering = switch (lower.substring(6)) {
        'hot' || 'rank' || 'trending' => '-hotness_score',
        'score' || 'likes' || 'favs' => '-num_likes',
        'date_asc' || 'oldest' => 'date_added',
        _ => '-date_added',
      };
    } else if (raw.startsWith('-') && raw.length > 1 && !lower.contains(':')) {
      negative.add(raw.substring(1).replaceAll('_', ' '));
    } else if (raw.startsWith('~') && raw.length > 1) {
      optional.add(raw.substring(1).replaceAll('_', ' '));
    } else if (lower.contains(':')) {
      // Unknown metatag: dropped rather than sent as a tag
      // that would silently empty the search.
      continue;
    } else {
      required.add(raw.replaceAll('_', ' '));
    }
  }
  return ItakuSearchQuery(
    requiredTags: required,
    negativeTags: negative,
    optionalTags: optional,
    username: username,
    postId: postId,
    poolId: poolId,
    favUsername: favUsername,
    rating: rating,
    contentType: contentType,
    ordering: ordering,
    dateRange: dateRange,
    textPosts: textPosts,
    byFollowing: byFollowing,
  );
}

typedef ItakuSearchPage = ({List<Post> posts, String? nextCursor});

String? _nextCursor(Object? data) {
  final Map<String, dynamic> links = _map(_map(data)['links']);
  final String? next = _string(links['next']);
  if (next == null) return null;
  return Uri.tryParse(next)?.queryParameters['cursor'];
}

/// §1192 enmienda: composite All cursor (images leg +
/// text leg), opaque to callers; null leg = exhausted.
/// §1192 orden (Okami 2026-12-30 11:58 CST: «Esa imagen
/// que aparece primero si esta en newest pero no es la
/// mas nueva»): each leg fetches a full page and the
/// merged overflow rides in the cursor as pending, so
/// splitting the page between legs can never push the
/// newest rows out of page 1 or lose them on page 2.
String? itakuAllCursor(
  String? images,
  String? text, {
  List<Post> pending = const [],
}) => images == null && text == null && pending.isEmpty
    ? null
    : 'all:${base64Url.encode(utf8.encode(jsonEncode([
        images,
        text,
        [for (final Post post in pending) post.toJson()],
      ])))}';

({String? images, String? text, bool composite, List<Post> pending})
itakuDecodeAllCursor(String? cursor) {
  if (cursor == null || !cursor.startsWith('all:')) {
    return (images: cursor, text: null, composite: false, pending: const []);
  }
  try {
    final Object? decoded = jsonDecode(
      utf8.decode(base64Url.decode(cursor.substring(4))),
    );
    if (decoded is List && decoded.length >= 2) {
      final List<Post> pending = [];
      if (decoded.length >= 3 && decoded[2] is List) {
        for (final Object? row in decoded[2] as List) {
          try {
            pending.add(Post.fromJson(row));
          } on Object {
            // A stale pending row never breaks the feed.
          }
        }
      }
      return (
        images: decoded[0]?.toString(),
        text: decoded[1]?.toString(),
        composite: true,
        pending: pending,
      );
    }
  } on Object {
    // Fall through to a fresh first page.
  }
  return (images: null, text: null, composite: false, pending: const []);
}

/// §1192 enmienda: merge All legs newest-first, deduped;
/// a text post whose cover image is already an image row
/// does not paint twice.
List<Post> itakuMergeAllPosts(List<Post> images, List<Post> text) {
  final Set<int> imageIds = {for (final Post post in images) post.id};
  final Set<int> seen = {};
  final List<Post> merged = [
    for (final Post post in [...images, ...text])
      if (seen.add(post.id) &&
          !(post.id < 0 && post.relationships.children.any(imageIds.contains)))
        post,
  ];
  merged.sort((a, b) {
    final int byDate = b.createdAt.compareTo(a.createdAt);
    if (byDate != 0) return byDate;
    final int byUpdated = (b.updatedAt ?? b.createdAt).compareTo(
      a.updatedAt ?? a.createdAt,
    );
    if (byUpdated != 0) return byUpdated;
    return b.id.abs().compareTo(a.id.abs());
  });
  return merged;
}

/// One search page. [cursor] pages an existing result set
/// (the API's own `links.next` cursor, never a guessed
/// page number). Image rows are enriched through detail
/// before returning; a row whose detail fails is skipped,
/// never painted half-known.
Future<ItakuSearchPage> itakuSearchPage(
  Dio dio,
  ItakuSearchQuery query, {
  String? cursor,
  int limit = 30,
  CancelToken? cancelToken,
  bool guest = false,
}) {
  // §1255: a stale §1192 composite cursor keeps only
  // its images leg; text pending never re-enters Home.
  final legs = itakuDecodeAllCursor(cursor);
  return _itakuSearchPage(
    dio,
    query,
    cursor: legs.composite && !query.textPosts ? legs.images : cursor,
    limit: limit,
    cancelToken: cancelToken,
    guest: guest,
    allowMerge: true,
  );
}

Future<ItakuSearchPage> _itakuSearchPage(
  Dio dio,
  ItakuSearchQuery query, {
  String? cursor,
  int limit = 30,
  CancelToken? cancelToken,
  bool guest = false,
  required bool allowMerge,
}) async {
  if (allowMerge && query.allTypes) {
    final legs = itakuDecodeAllCursor(cursor);
    final int pageSize = limit.clamp(1, 30);
    final bool imagesDone = legs.composite && legs.images == null;
    final bool textDone = legs.composite && legs.text == null;
    // §1192 orden: pending overflow alone can fill the
    // page; serve it newest-first without fetching, so
    // page 2 continues exactly where page 1 stopped.
    if (legs.pending.length >= pageSize) {
      final List<Post> sorted = itakuMergeAllPosts(legs.pending, const []);
      return (
        posts: sorted.take(pageSize).toList(),
        nextCursor: itakuAllCursor(
          legs.images,
          legs.text,
          pending: sorted.skip(pageSize).toList(),
        ),
      );
    }
    // Full page per leg, never half: half-pages pushed
    // newest images/text out of page 1 (first row was in
    // Newest, just not the newest).
    // §1225: one leg answering 400 must never kill the
    // whole Home — serve the surviving leg and mark
    // the failed one exhausted; both failing rethrows.
    ItakuException? legError;
    Future<ItakuSearchPage?> leg(Future<ItakuSearchPage> run) async {
      try {
        return await run;
      } on ItakuException catch (e) {
        legError ??= e;
        return null;
      }
    }

    final List<ItakuSearchPage?> pages = await Future.wait([
      if (imagesDone)
        Future<ItakuSearchPage?>.value()
      else
        leg(
          _itakuSearchPage(
            dio,
            query,
            cursor: legs.images,
            limit: pageSize,
            cancelToken: cancelToken,
            allowMerge: false,
            guest: guest,
          ),
        ),
      if (textDone)
        Future<ItakuSearchPage?>.value()
      else
        leg(
          _itakuSearchPage(
            dio,
            query.asTextPosts(),
            cursor: legs.text,
            limit: pageSize,
            cancelToken: cancelToken,
            allowMerge: false,
            guest: guest,
          ),
        ),
    ]);
    if (pages[0] == null &&
        pages[1] == null &&
        legs.pending.isEmpty &&
        legError != null) {
      throw legError!;
    }
    final List<Post> merged = itakuMergeAllPosts([
      ...legs.pending,
      ...?pages[0]?.posts,
    ], pages[1]?.posts ?? const []);
    return (
      posts: merged.take(pageSize).toList(),
      nextCursor: itakuAllCursor(
        imagesDone ? null : pages[0]?.nextCursor,
        textDone ? null : pages[1]?.nextCursor,
        pending: merged.skip(pageSize).toList(),
      ),
    );
  }
  final int pageSize = limit.clamp(1, 30);
  if (query.textPosts) {
    final Object? data = await itakuApi(
      dio,
      '/api/posts/',
      query: itakuPostsQueryParams(
        query,
        pageSize: pageSize,
        cursor: cursor,
        ownerId: query.username == null
            ? null
            : await itakuUserId(dio, query.username!, cancelToken: cancelToken),
      ),
      headers: guest ? const {itakuGuestHeader: '1'} : const {},
      cancelToken: cancelToken,
    );
    return (
      posts: [
        for (final Map<String, dynamic> post in _maps(_map(data)['results']))
          if (itakuPostFromPost(post) != null) itakuPostFromPost(post)!,
      ],
      nextCursor: _nextCursor(data),
    );
  }
  int? ownerId;
  if (query.username != null) {
    ownerId = await itakuUserId(dio, query.username!, cancelToken: cancelToken);
    if (ownerId == null) {
      throw ItakuException('No public Itaku artist named ${query.username}.');
    }
  }
  int? starsOf;
  if (query.favUsername != null) {
    starsOf = await itakuUserId(
      dio,
      query.favUsername!,
      cancelToken: cancelToken,
    );
    if (starsOf == null) {
      throw ItakuException(
        'No public Itaku artist named ${query.favUsername}.',
      );
    }
  }
  final Object? data = await itakuApi(
    dio,
    starsOf != null
        ? '/api/galleries/images/user_starred_imgs/'
        : '/api/galleries/images/',
    query: itakuImagesQueryParams(
      query,
      pageSize: pageSize,
      cursor: cursor,
      ownerId: ownerId,
      starsOf: starsOf,
    ),
    headers: guest ? const {itakuGuestHeader: '1'} : const {},
    cancelToken: cancelToken,
  );
  // §1159 (Okami 2026-12-29 13:51 CST, PC: «Y tarda
  // mucho en cargar nuevas imagenes»): every page
  // enriched all 30 rows through detail (31 requests,
  // chunks of 8) although list rows already carry
  // tags/artist/preview/liked_by_you. Paint complete
  // rows directly; detail only incomplete rows, in
  // wider parallel chunks with a per-row timeout and
  // the row itself as fallback, never blocking grid.
  final List<Map<String, dynamic>> rows = _maps(_map(data)['results']);
  bool complete(Post? post) =>
      post != null &&
      (post.tags['general']?.length ?? 0) > 1 &&
      (post.uploaderName?.isNotEmpty ?? false) &&
      (post.preview?.isNotEmpty ?? false);
  final List<Post?> painted = [
    for (final Map<String, dynamic> row in rows) itakuPostFromImage(row),
  ];
  final List<int> missing = [
    for (int i = 0; i < rows.length; i++)
      if (painted[i] != null && !complete(painted[i])) i,
  ];
  // §1270: chunks of 15 detail calls in parallel were
  // the burst tripping Itaku's rate limit (Hot 429,
  // Home slow behind retries); 4 at a time keeps the
  // page moving without hammering the API.
  // §1301 enmienda: same width as a continuous pool —
  // batch barriers made every group of 4 wait its
  // slowest detail call before the next group started,
  // stacking stragglers behind the Home skeleton.
  int enrichNext = 0;
  Future<void> enrichWorker() async {
    while (enrichNext < missing.length) {
      final int i = missing[enrichNext++];
      try {
        painted[i] = await itakuSubmission(
          dio,
          painted[i]!.id,
          cancelToken: cancelToken,
        ).timeout(const Duration(seconds: 4));
      } on Object {
        // Row fallback stays painted.
      }
    }
  }

  await Future.wait([
    for (
      int worker = 0;
      worker < itakuEnrichConcurrency && worker < missing.length;
      worker++
    )
      enrichWorker(),
  ]);
  final List<Post> posts = painted.whereType<Post>().toList();
  return (posts: posts, nextCursor: _nextCursor(data));
}

/// Post an Itaku link points at, for shared link paths.
/// Null when not an Itaku post/image link or prohibited.
Future<Post?> fetchItakuPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final ItakuLink? parsed = parseItakuLink(link);
  if (parsed == null || parsed.postId == null) return null;
  final int id = parsed.kind == 'post' ? -parsed.postId! : parsed.postId!;
  if (parsed.kind != 'post' && parsed.kind != 'image') return null;
  final Post post = await itakuSubmission(dio, id, cancelToken: cancelToken);
  if (postIsProhibited(host: itakuBaseUrl, post: post)) return null;
  return post;
}

/// §333 one artist followed/bookmarked on Itaku itself
/// (`/api/user_profiles/?followed_by=<own id>` or
/// `bookmark_folder=<folder id>`, HAR 2026-12-14).
class ItakuFollow {
  const ItakuFollow({
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.youFollow = false,
  });

  final String username;
  final String displayName;
  final String? avatarUrl;
  final bool youFollow;
}

List<ItakuFollow> itakuFollowsFromProfiles(Object? data) => [
  for (final Map<String, dynamic> row in _maps(_map(data)['results']))
    if (_string(row['owner_username']) != null)
      ItakuFollow(
        username: row['owner_username'] as String,
        displayName:
            _string(row['displayname']) ?? row['owner_username'] as String,
        avatarUrl: _url(
          row['avatar_md'] ?? row['avatar_sm'] ?? row['owner_avatar'],
        ),
        youFollow: row['you_follow'] == true,
      ),
];

Future<List<ItakuFollow>> _itakuProfiles(
  Dio dio,
  Map<String, Object?> query,
) async {
  final List<ItakuFollow> all = [];
  final Set<String> seen = {};
  for (int page = 1; page <= 20; page++) {
    final Object? data = await itakuApi(
      dio,
      '/api/user_profiles/',
      query: {
        'ordering': '-date_added',
        'page': '$page',
        'page_size': '30',
        ...query,
      },
    );
    final List<ItakuFollow> rows = itakuFollowsFromProfiles(data);
    all.addAll(rows.where((f) => seen.add(f.username.toLowerCase())));
    if (_string(_map(_map(data)['links'])['next']) == null || rows.isEmpty) {
      break;
    }
  }
  return all;
}

/// Artists [ownUsername] follows on Itaku.
Future<List<ItakuFollow>> itakuFollows(Dio dio, String ownUsername) async {
  final int? owner = await itakuUserId(dio, ownUsername);
  if (owner == null) {
    throw const ItakuException('Sign in to Itaku first (Edit account).');
  }
  return _itakuProfiles(dio, {'followed_by': owner});
}

/// Artists in [ownUsername]'s Itaku user-bookmark folders
/// (distinct from local FluffyHoofs Bookmarks).
Future<List<ItakuFollow>> itakuBookmarkedArtists(
  Dio dio,
  String ownUsername,
) async {
  final int? owner = await itakuUserId(dio, ownUsername);
  if (owner == null) {
    throw const ItakuException('Sign in to Itaku first (Edit account).');
  }
  final Object? folders = await itakuApi(
    dio,
    '/api/user_bookmark_folders/',
    query: {'owner': owner},
  );
  final List<ItakuFollow> all = [];
  final Set<String> seen = {};
  for (final Map<String, dynamic> folder in _maps(folders)) {
    final int id = _int(folder['id']);
    if (id <= 0) continue;
    final List<ItakuFollow> rows = await _itakuProfiles(dio, {
      'bookmark_folder': id,
    });
    all.addAll(rows.where((f) => seen.add(f.username.toLowerCase())));
  }
  return all;
}

/// §1256 (Okami 2026-12-30 19:26 CST:
/// https://itaku.ee/home/users «Y recuerda que
/// itaku tambien tiene buscador de artistas, como
/// pawchive»): Artists index like Pawchive's —
/// contacts rows, own search field, tap opens the
/// artist. The proven route is the profiles list
/// itself (`/api/user_profiles/`, HAR §333 shape:
/// ordering/page/page_size, links.next), newest
/// first, paginated by scroll. A partial-name
/// server search parameter is NOT proven by any
/// HAR, so none is invented: typing filters the
/// loaded rows locally and submitting resolves the
/// exact username through the proven profile route
/// (`/api/user_profiles/<name>/`). Partial-name
/// search stays HAR-conditional (capture typing in
/// /home/users on the site).
typedef ItakuArtistsResult = ({List<ItakuFollow> artists, bool hasNext});

Future<ItakuArtistsResult> itakuArtistsBrowse(
  Dio dio, {
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final Object? data = await itakuApi(
    dio,
    '/api/user_profiles/',
    query: {
      'ordering': '-date_added',
      'page': '$page',
      'page_size': '30',
    },
    cancelToken: cancelToken,
  );
  return (
    artists: itakuFollowsFromProfiles(data),
    hasNext: _string(_map(_map(data)['links'])['next']) != null,
  );
}

/// Exact-username artist lookup (§1256), or null
/// when no public profile has that username.
Future<ItakuFollow?> itakuArtistByUsername(
  Dio dio,
  String username, {
  CancelToken? cancelToken,
}) async {
  final String name = username.trim().replaceFirst('@', '');
  if (name.isEmpty) return null;
  try {
    final Object? data = await itakuApi(
      dio,
      '/api/user_profiles/${Uri.encodeComponent(name)}/',
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> row = _map(data);
    final String owner = _string(row['owner_username']) ?? name;
    return ItakuFollow(
      username: owner,
      displayName: _string(row['displayname']) ?? owner,
      avatarUrl: _url(
        row['avatar_md'] ?? row['avatar_sm'] ?? row['owner_avatar'],
      ),
      youFollow: row['you_follow'] == true,
    );
  } on ItakuException {
    return null;
  }
}

/// §1256 local filter over loaded artist rows
/// (username + display name, case-insensitive).
List<ItakuFollow> itakuFilterArtists(
  List<ItakuFollow> artists,
  String query,
) {
  final String needle = query.trim().toLowerCase().replaceFirst('@', '');
  if (needle.isEmpty) return artists;
  return [
    for (final ItakuFollow artist in artists)
      if (artist.username.toLowerCase().contains(needle) ||
          artist.displayName.toLowerCase().contains(needle))
        artist,
  ];
}
