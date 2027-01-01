import 'package:e1547/post/post.dart';

/// §689 Pawchive (Okami 2026-12-18): https://pawchive.pw
/// is a public Kemono-based archiver for Patreon, Pixiv
/// Fanbox and SubscribeStar creators. Its documented API
/// (https://pawchive.pw/api/schema) reads guest with no
/// auth: `GET /api/v1/posts?q=&o=` recent/search,
/// `GET /api/v1/{service}/user/{creator_id}/posts`,
/// `GET /api/v1/{service}/user/{creator_id}/post/{post_id}`
/// and the creator profile. Verified live 2026-12-18:
/// the home, posts page and a post page all load guest.
/// Accounts exist (login/favorites on the site): sign-in
/// is the optional manual website session, used for the
/// account favorites and the favourite writes (§870 post,
/// §871 creator, HAR 2026-12-21); there is no API key to
/// ask for. Import/upload stays on the site, so it stays
/// out of Submit and shows no vote buttons. Posts carry
/// no rating:
/// the archive is adult by default, every post rates
/// explicit and the source is NSFW-classified (hidden
/// while NSFW is off), with the shared prohibited
/// filter hard-blocking sexual-minor signals.
const String pawchiveBaseUrl = 'https://pawchive.pw';

const String pawchiveUserAgent = 'FluffyHoofs/1.0 (by okamiarata)';

class PawchiveException implements Exception {
  const PawchiveException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One archived post reference: the service, creator id
/// and post id from its canonical URL
/// (`/{service}/user/{creator_id}/post/{post_id}`).
class PawchiveRef {
  const PawchiveRef({
    required this.service,
    required this.creatorId,
    required this.postId,
  });

  final String service;
  final String creatorId;
  final String postId;

  String get url => '$pawchiveBaseUrl/$service/user/$creatorId/post/$postId';

  String get creatorUrl => '$pawchiveBaseUrl/$service/user/$creatorId';

  /// Stable favourite-state key (§877).
  String get key => '$service/$creatorId/$postId';

  /// Stable positive app id for this post (the API ids
  /// are only unique per service+creator, so the app id
  /// hashes the whole reference; [attachment] separates
  /// the extra attachment children of one post).
  int appId({int attachment = 0}) {
    final String key = '$service/$creatorId/$postId#$attachment';
    int hash = 0x811c9dc5;
    for (final int unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x3fffffff;
    }
    return hash == 0 ? 1 : hash;
  }
}

/// Parses a Pawchive post URL, or null for anything else.
PawchiveRef? pawchiveRefFromUrl(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'pawchive.pw' && host != 'www.pawchive.pw') return null;
  final List<String> seg = uri.pathSegments;
  if (seg.length >= 5 && seg[1] == 'user' && seg[3] == 'post') {
    return PawchiveRef(service: seg[0], creatorId: seg[2], postId: seg[4]);
  }
  return null;
}

/// Honest message for a failed Pawchive read.
/// §944 creator-profile enrichment gate (log Okami
/// 2026-12-24: 473 profile 429s in one session). Names
/// are decoration: fetch at most a few at a time, cache
/// failures for a cooldown instead of refetching the
/// same creator on every page, and stop entirely for a
/// backoff window after a 429 — never retry in a loop
/// against a rate limit.
class PawchiveProfileGate {
  PawchiveProfileGate({
    this.failureCooldown = const Duration(minutes: 10),
    this.rateLimitBackoff = const Duration(minutes: 5),
  });

  final Duration failureCooldown;
  final Duration rateLimitBackoff;
  final Map<String, DateTime> _failedAt = {};
  final Set<String> _inFlight = {};
  DateTime? _rateLimitedUntil;

  bool get rateLimited =>
      _rateLimitedUntil != null && DateTime.now().isBefore(_rateLimitedUntil!);

  /// Whether [key] may be fetched now; marks it in
  /// flight so parallel pages never duplicate it.
  bool tryAcquire(String key, {DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    if (_rateLimitedUntil != null && at.isBefore(_rateLimitedUntil!)) {
      return false;
    }
    if (_inFlight.contains(key)) return false;
    final DateTime? failed = _failedAt[key];
    if (failed != null && at.difference(failed) < failureCooldown) {
      return false;
    }
    _inFlight.add(key);
    return true;
  }

  void markDone(String key) {
    _inFlight.remove(key);
    _failedAt.remove(key);
  }

  void markFailed(String key, {bool rateLimited = false, DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    _inFlight.remove(key);
    _failedAt[key] = at;
    if (rateLimited) {
      _rateLimitedUntil = at.add(rateLimitBackoff);
    }
  }

  /// §1370: any Pawchive leg that meets a 429 arms the
  /// same backoff (Retry-After honored, clamped), so
  /// decoration, feed and pool legs stop together
  /// instead of each prolonging the limit. Returns true
  /// when this call newly armed it.
  bool noteRateLimited({Duration? retryAfter, DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    final bool was =
        _rateLimitedUntil != null && at.isBefore(_rateLimitedUntil!);
    Duration wait = retryAfter ?? rateLimitBackoff;
    if (wait < const Duration(seconds: 30)) {
      wait = const Duration(seconds: 30);
    }
    if (wait > const Duration(minutes: 10)) {
      wait = const Duration(minutes: 10);
    }
    final DateTime until = at.add(wait);
    if (_rateLimitedUntil == null || until.isAfter(_rateLimitedUntil!)) {
      _rateLimitedUntil = until;
    }
    return !was;
  }
}

/// §1370 one gate for every Pawchive client (post,
/// pool, feed): a 429 anywhere pauses profile
/// decoration and feed fan-out everywhere.
final PawchiveProfileGate pawchiveProfileGate = PawchiveProfileGate();

/// §1370 `Retry-After` delta-seconds, or null.
Duration? pawchiveRetryAfter(String? value) {
  final int? seconds = int.tryParse((value ?? '').trim());
  return seconds == null || seconds < 0 ? null : Duration(seconds: seconds);
}

String pawchiveErrorMessage(int? status) {
  if (status == 429 || status == 503) {
    return 'Pawchive is rate-limiting or busy right now. '
        'Wait a moment and try again.';
  }
  if (status == 401 || status == 403) {
    return 'Pawchive refused the request. If you signed '
        'in, reconnect the website session in Edit '
        'account, or browse as guest.';
  }
  if (status == 404) {
    return 'That Pawchive post or creator was not found. '
        'It may have been removed from the archive.';
  }
  return 'Pawchive did not answer'
      '${status == null ? '' : ' (HTTP $status)'}. '
      'Check your connection and try again.';
}

const Set<String> _imageExts = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'avif',
};
const Set<String> _videoExts = {'mp4', 'webm', 'mov', 'mkv', 'm4v'};
const Set<String> _audioExts = {'mp3', 'ogg', 'wav', 'flac', 'm4a', 'opus'};

String _extOf(String name) {
  final int dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

bool _isMedia(String name) {
  final String ext = _extOf(name);
  return _imageExts.contains(ext) ||
      _videoExts.contains(ext) ||
      _audioExts.contains(ext);
}

/// Full file URL for an API attachment: the file lives
/// on its own `server` host (`https://n1.pawchive.pw`
/// …, HAR open-post + live probe §869: the same path on
/// pawchive.pw itself answers 404) under `/data` with
/// the original name in `f`. Without a server (older
/// rows) the main host is the honest fallback.
String pawchiveFileUrl(String path, String name, {String? server}) =>
    '${(server == null || server.isEmpty) ? pawchiveBaseUrl : server}'
    '/data$path'
    '${name.isEmpty ? '' : '?f=${Uri.encodeQueryComponent(name)}'}';

/// Creator icon/banner (HAR open-post/open-creator:
/// `/icons/{service}/{id}` and `/banners/{service}/{id}`
/// on the main host).
String pawchiveCreatorIconUrl(String service, String creatorId) =>
    '$pawchiveBaseUrl/icons/$service/$creatorId';

String pawchiveCreatorBannerUrl(String service, String creatorId) =>
    '$pawchiveBaseUrl/banners/$service/$creatorId';

/// §870/§871 favourite writes (HAR favourite-post /
/// favourite-creator 2026-12-21): POST adds, DELETE
/// removes, both answer 204 with the website session
/// cookie; no body, no CSRF header in the capture.
String pawchiveFavoritePostPath(PawchiveRef ref) =>
    '/api/v1/favorites/post/${ref.service}'
    '/${ref.creatorId}/${ref.postId}';

String pawchiveFavoriteCreatorPath(String service, String creatorId) =>
    '/api/v1/favorites/creator/$service/$creatorId';

/// §888 favourite-write invalidation: the `/favorites`
/// lists are cached for the run (§877), so a like made
/// in the app never appeared in Favourites (the write
/// only noted the heart key, never the card). Every
/// successful post/creator favourite write marks the
/// cache dirty; the next favourites read reloads
/// `/favorites` instead of serving the stale list.
bool _pawchiveFavoritesDirty = false;

bool get pawchiveFavoritesDirty => _pawchiveFavoritesDirty;

void pawchiveMarkFavoritesDirty() => _pawchiveFavoritesDirty = true;

void pawchiveClearFavoritesDirty() => _pawchiveFavoritesDirty = false;

/// Thumbnail URL for an API attachment path.
String pawchiveThumbUrl(String path) =>
    'https://img.pawchive.pw/thumbnail/data$path';

String _stripHtml(String html) {
  return html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

class _Attachment {
  const _Attachment(
    this.name,
    this.path, {
    this.server,
    this.tempDownloadUrl,
    this.previewOnly = false,
  });
  final String name;
  final String path;
  final String? server;

  /// §869 deferred video (detail only): the API serves a
  /// signed, expiring download URL instead of a path.
  /// It rides as the file URL for this read only; it is
  /// never persisted by the parser.
  final String? tempDownloadUrl;
  final bool previewOnly;
}

List<_Attachment> _attachments(Map<String, dynamic> json) {
  final List<_Attachment> out = [];
  final Set<String> seen = {};
  void add(Object? raw) {
    if (raw is! Map) return;
    final String path = '${raw['path'] ?? ''}';
    final String name = '${raw['name'] ?? ''}';
    final String temp = '${raw['temp_download_url'] ?? ''}';
    if (path.isEmpty && temp.isEmpty) return;
    if (!seen.add(path.isEmpty ? temp : path)) return;
    out.add(
      _Attachment(
        name,
        path,
        server: '${raw['server'] ?? ''}',
        tempDownloadUrl: temp.isEmpty ? null : temp,
        previewOnly: raw['preview_only'] == true,
      ),
    );
  }

  add(json['file']);
  final Object? attachments = json['attachments'];
  if (attachments is List) {
    for (final Object? item in attachments) {
      add(item);
    }
  }
  return out;
}

/// One API post as app posts: the first media attachment
/// is the Gallery post and the rest ride as its children
/// (same title/creator, opened from the detail), so a
/// multi-image archive post paints one grid tile and
/// every file stays reachable in the viewer. A post
/// with no media file keeps its title/content as a
/// text post with no file. [creatorName] comes from the
/// profile endpoint when known; without it the creator
/// is named by service/id, never invented.
({Post post, List<Post> children}) pawchivePostFromJson(
  Map<String, dynamic> json, {
  String? creatorName,
}) {
  final PawchiveRef ref = PawchiveRef(
    service: '${json['service'] ?? ''}',
    creatorId: '${json['user'] ?? ''}',
    postId: '${json['id'] ?? ''}',
  );
  final String title = '${json['title'] ?? ''}'.trim();
  // List rows carry `substring` (plain excerpt), the
  // detail carries full HTML `content` (§869 live).
  final String content = _stripHtml(
    '${json['content'] ?? json['substring'] ?? ''}',
  );
  final String description = [
    if (title.isNotEmpty) title,
    if (content.isNotEmpty) content,
  ].join('\n\n');
  final List<String> postTags = pawchiveTagsFromJson(json['tags']);
  final String creatorTag = '${ref.service}:${ref.creatorId}';
  final Map<String, List<String>> tags = {
    'artist': [creatorTag],
    'general': [
      'pawchive',
      if (ref.service.isNotEmpty) ref.service,
      ...postTags,
    ],
  };
  final DateTime created =
      DateTime.tryParse('${json['published'] ?? ''}') ??
      DateTime.tryParse('${json['added'] ?? ''}') ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  final List<_Attachment> all = _attachments(json);
  final List<_Attachment> media = all
      .where((a) => _isMedia(a.name.isEmpty ? a.path : a.name))
      .toList();
  // §869: a deferred video's preview image is the tile;
  // the video itself (temp URL, detail only) rides as a
  // child instead of replacing the preview.
  final List<_Attachment> previews = media.where((a) => a.previewOnly).toList();
  final _Attachment? preview = previews.isEmpty ? null : previews.first;
  if (preview != null) {
    media
      ..remove(preview)
      ..insert(0, preview);
  }

  Post build(_Attachment? attachment, int index, List<int> children) {
    final String ext = attachment == null
        ? ''
        : _extOf(attachment.name.isEmpty ? attachment.path : attachment.name);
    // §944 preview_only (live 2026-12-24, patreon post
    // 173313852 gif): the row carries no `server` and
    // the full file is not archived — pawchive.pw/data
    // answers 404, only the img.pawchive.pw thumbnail
    // (animated for gif) serves. Pointing file/sample
    // at the dead data URL left the fullscreen viewer
    // black with ⚠ while the detail preview painted.
    // The thumbnail is the honest file here.
    final String? file = attachment == null
        ? null
        : attachment.tempDownloadUrl ??
              (attachment.previewOnly && attachment.path.isNotEmpty
                  ? pawchiveThumbUrl(attachment.path)
                  : pawchiveFileUrl(
                      attachment.path,
                      attachment.name,
                      server: attachment.server,
                    ));
    final String? thumb = attachment == null || attachment.path.isEmpty
        ? (preview == null ? null : pawchiveThumbUrl(preview.path))
        : pawchiveThumbUrl(attachment.path);
    return Post(
      id: ref.appId(attachment: index),
      file: file,
      sample: file,
      preview: thumb ?? file,
      width: 0,
      height: 0,
      ext: ext,
      size: 0,
      variants: null,
      tags: tags,
      uploaderId: int.tryParse(ref.creatorId) ?? 0,
      uploaderName:
          creatorName ?? (ref.service.isEmpty ? ref.creatorId : creatorTag),
      createdAt: created,
      updatedAt: DateTime.tryParse('${json['edited'] ?? ''}'),
      score: 0,
      vote: null,
      isDeleted: false,
      // No rating in the archive: never assumed safe.
      rating: Rating.e,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: description,
      sources: [ref.url],
      // §887: a multi-image post is its own pool, so
      // the detail links it like other pool sources.
      pools: media.length > 1 ? [ref.appId()] : null,
      relationships: Relationships(
        parentId: index == 0 ? null : ref.appId(),
        hasChildren: children.isNotEmpty,
        hasActiveChildren: children.isNotEmpty ? true : null,
        children: children,
      ),
    );
  }

  if (media.isEmpty) {
    return (post: build(null, 0, const []), children: const []);
  }
  final List<int> childIds = [
    for (int i = 1; i < media.length; i++) ref.appId(attachment: i),
  ];
  return (
    post: build(media.first, 0, childIds),
    children: [
      for (int i = 1; i < media.length; i++) build(media[i], i, const []),
    ],
  );
}

/// Posts from a `/posts` or creator-posts answer: a bare
/// JSON list, or a map wrapping one (`posts`/`results`).
List<Map<String, dynamic>> pawchivePostRows(Object? data) {
  final Object? rows = switch (data) {
    List() => data,
    Map() => data['posts'] ?? data['results'] ?? data['items'],
    _ => null,
  };
  if (rows is! List) return const [];
  return [
    for (final Object? row in rows)
      if (row is Map) row.cast<String, dynamic>(),
  ];
}

/// Creator name from a profile answer
/// (`{"name": …, "service": …, "id": …}`), or null.
String? pawchiveCreatorName(Object? data) {
  if (data is Map) {
    final String name = '${data['name'] ?? ''}'.trim();
    if (name.isNotEmpty) return name;
  }
  return null;
}

/// What an app tag query means on Pawchive (§872, HAR
/// home/search/tags 2026-12-21 + live API probes): the
/// site search syntax rides verbatim in `q` — plain
/// words, `"exact phrase"`, `-word`/`-"a phrase"`
/// exclusions, `intitle:word`, `after:`/`before:` dates,
/// `service:patreon|fanbox|subscribestar` and
/// `has:image|video|audio|archive` all filter server
/// side (verified live: `service:fanbox` returns only
/// fanbox). `creator:<service>:<id>` (also `artist:`/
/// `user:` with that value, how the artist tag reads)
/// opens that creator's posts. `tag:<name>` is the
/// site tag page (`/posts?tag=<name>&o=`, HAR tags):
/// the API ignores a `tag` parameter (live probe: a
/// nonexistent tag returned the home page), so tag
/// search reads the web cards instead of faking it.
/// `order:random` is the site random post (§873).
/// `order:rank` (the app Hot section, also
/// score/favcount/popular) is the site Popular page
/// `/posts/popular?o=` (§886, live probe 2026-12-21:
/// sidebar Popular, 50 cards a page, distinct from
/// Home; there is no `/api/v1/posts/popular`, it 404s,
/// so Hot reads the web cards like the tag page).
/// App metatags with no Pawchive equivalent
/// (rating:/score:/fav:/order:<other>) are dropped,
/// never faked.
class PawchiveQuery {
  const PawchiveQuery({
    this.text = '',
    this.service,
    this.creatorId,
    this.tag,
    this.random = false,
    this.hot = false,
    this.poolId,
    this.parentId,
    this.feed = false,
    this.serviceFilter,
    this.exclusions = const [],
  });

  /// Native `q` text, syntax included.
  final String text;
  final String? service;
  final String? creatorId;

  /// Site tag name for `/posts?tag=`, when asked.
  final String? tag;
  final bool random;

  /// §886 Hot: the site Popular page, not Home again.
  final bool hot;

  /// §887 `pool:<appId>`: the whole multi-image post
  /// in order (the Pool page query). `parent:<appId>`:
  /// its children only (the detail Children gallery).
  /// Both were dropped before, so children were
  /// detected in the detail but never shown.
  final int? poolId;
  final int? parentId;

  /// §877 Post Updates (`pawchive:feed`): newest posts
  /// from favourite creators.
  final bool feed;

  /// Legacy local filters, kept for callers/tests that
  /// still build them by hand; the parser now sends
  /// service/exclusions to the server instead.
  final String? serviceFilter;
  final List<String> exclusions;

  bool get isCreator => service != null && creatorId != null;
}

const Set<String> _pawchiveNativePrefixes = {
  'intitle:',
  '-intitle:',
  'after:',
  'before:',
  'service:',
  'has:',
};

PawchiveQuery pawchiveParseQuery(String tags) {
  final List<String> words = [];
  String? service;
  String? creatorId;
  String? tag;
  bool random = false;
  bool hot = false;
  int? poolId;
  int? parentId;
  bool feed = false;
  // Keep "quoted phrases" (and -"quoted") as one token.
  for (final RegExpMatch match in RegExp(
    r'-?"[^"]*"|\S+',
  ).allMatches(tags.trim())) {
    final String token = match.group(0)!;
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    final RegExpMatch? creator = RegExp(
      r'^(?:creator|artist|user):([a-z]+):(.+)$',
    ).firstMatch(lower);
    if (creator != null) {
      service = creator.group(1);
      creatorId = token.substring(token.lastIndexOf(':') + 1);
      continue;
    }
    if (lower.startsWith('tag:') && token.length > 4) {
      tag = token.substring(4).replaceAll('_', ' ');
      continue;
    }
    if (lower == 'pawchive:feed') {
      feed = true;
      continue;
    }
    if (lower.startsWith('pool:')) {
      poolId = int.tryParse(lower.substring(5));
      continue;
    }
    if (lower.startsWith('parent:')) {
      parentId = int.tryParse(lower.substring(7));
      continue;
    }
    if (lower == 'order:random' || lower == 'sort:random') {
      random = true;
      continue;
    }
    if (const {
      'order:rank',
      'order:score',
      'order:favcount',
      'order:favs',
      'order:popular',
      'sort:rank',
      'sort:score',
      'sort:favcount',
      'sort:popular',
    }.contains(lower)) {
      hot = true;
      continue;
    }
    if (_pawchiveNativePrefixes.any(lower.startsWith)) {
      words.add(lower);
      continue;
    }
    if (token.startsWith('-') && token.length > 1) {
      // Native exclusion; underscores are app tag joins.
      words.add('-${token.substring(1).replaceAll('_', ' ')}');
      continue;
    }
    if (token.startsWith('"')) {
      words.add(token);
      continue;
    }
    if (lower.contains(':')) continue;
    words.add(token.replaceAll('_', ' '));
  }
  return PawchiveQuery(
    text: words.join(' '),
    service: service,
    creatorId: creatorId,
    tag: tag,
    random: random,
    hot: hot,
    poolId: poolId,
    parentId: parentId,
    feed: feed,
  );
}

/// Whether [post] survives the local parts of [query]
/// (service filter and `-word` exclusions over title,
/// content and tags).
bool pawchivePostMatches(PawchiveQuery query, Post post) {
  if (query.serviceFilter != null &&
      !post.allTags.contains(query.serviceFilter)) {
    return false;
  }
  if (query.exclusions.isEmpty) return true;
  final String haystack = '${post.description} ${post.allTags.join(' ')}'
      .toLowerCase();
  return !query.exclusions.any(haystack.contains);
}

/// App-id → reference registry for this run: search and
/// link parsing register every post they surface, so the
/// detail page can refetch it by app id. Only public
/// references live here, never session state.
final Map<int, ({PawchiveRef ref, int attachment})> _pawchiveRefs = {};

void pawchiveRegisterRef(PawchiveRef ref, {int attachment = 0}) {
  _pawchiveRefs[ref.appId(attachment: attachment)] = (
    ref: ref,
    attachment: attachment,
  );
}

({PawchiveRef ref, int attachment})? pawchiveRefForAppId(int id) =>
    _pawchiveRefs[id];

/// §869 post tags from the detail answer: a Postgres
/// array string (`{"Dark Urge",Legoshi}`), a plain list
/// of strings/maps, or null (list rows carry no tags).
List<String> pawchiveTagsFromJson(Object? raw) {
  if (raw is List) {
    return [
      for (final Object? tag in raw)
        if (tag is Map) '${tag['name'] ?? ''}' else '$tag',
    ].map((tag) => tag.trim()).where((tag) => tag.isNotEmpty).toList();
  }
  if (raw is String) {
    String body = raw.trim();
    if (body.startsWith('{') && body.endsWith('}')) {
      body = body.substring(1, body.length - 1);
    }
    if (body.isEmpty) return const [];
    final List<String> out = [];
    for (final RegExpMatch match in RegExp(
      r'"((?:[^"\\]|\\.)*)"|([^,]+)',
    ).allMatches(body)) {
      final String value = (match.group(1) ?? match.group(2) ?? '')
          .replaceAll(r'\"', '"')
          .replaceAll(r'\\', r'\')
          .trim();
      if (value.isNotEmpty && value != 'NULL') out.add(value);
    }
    return out;
  }
  return const [];
}

/// One creator from `/api/v1/creators` (§871, HAR
/// search-creator/creators: the artists page loads the
/// whole index and filters/sorts client side; fields
/// verified live: id/name/public_id/service/indexed/
/// updated/favorited/ever_imported).
class PawchiveCreator {
  const PawchiveCreator({
    required this.service,
    required this.creatorId,
    required this.name,
    this.favorited = 0,
    this.indexed,
    this.updated,
  });

  final String service;
  final String creatorId;
  final String name;

  /// Site popularity (favourite count), sort `favorited`.
  final int favorited;
  final DateTime? indexed;
  final DateTime? updated;

  String get iconUrl => pawchiveCreatorIconUrl(service, creatorId);
  String get bannerUrl => pawchiveCreatorBannerUrl(service, creatorId);
  String get url => '$pawchiveBaseUrl/$service/user/$creatorId';

  /// App search token opening this creator's posts.
  String get queryToken => 'creator:$service:$creatorId';

  /// Stable favourite-state key (§877).
  String get key => '$service:$creatorId';
}

List<PawchiveCreator> pawchiveCreatorsFromJson(Object? data) {
  if (data is! List) return const [];
  return [
    for (final Object? row in data)
      if (row is Map &&
          '${row['service'] ?? ''}'.isNotEmpty &&
          '${row['id'] ?? ''}'.isNotEmpty)
        PawchiveCreator(
          service: '${row['service']}',
          creatorId: '${row['id']}',
          name: '${row['name'] ?? ''}'.trim().isEmpty
              ? '${row['service']}:${row['id']}'
              : '${row['name']}'.trim(),
          favorited: row['favorited'] is num
              ? (row['favorited'] as num).toInt()
              : int.tryParse('${row['favorited'] ?? ''}') ?? 0,
          indexed: DateTime.tryParse('${row['indexed'] ?? ''}'),
          updated: DateTime.tryParse('${row['updated'] ?? ''}'),
        ),
  ];
}

/// Site sort orders for the artists page (HAR
/// search-creator select: favorited=Popularity,
/// indexed, updated, name, service), descending except
/// name/service which read A→Z like the site toggle's
/// default for text.
enum PawchiveCreatorSort { favorited, updated, indexed, name, service }

List<PawchiveCreator> pawchiveFilterCreators(
  List<PawchiveCreator> creators, {
  String query = '',
  String? service,
  PawchiveCreatorSort sort = PawchiveCreatorSort.favorited,
}) {
  final String needle = query.trim().toLowerCase();
  final List<PawchiveCreator> out = [
    for (final PawchiveCreator creator in creators)
      if ((service == null || creator.service == service) &&
          (needle.isEmpty ||
              creator.name.toLowerCase().contains(needle) ||
              creator.creatorId == needle))
        creator,
  ];
  int byDate(DateTime? a, DateTime? b) =>
      (b ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
        a ?? DateTime.fromMillisecondsSinceEpoch(0),
      );
  out.sort(
    (a, b) => switch (sort) {
      PawchiveCreatorSort.favorited => b.favorited.compareTo(a.favorited),
      PawchiveCreatorSort.updated => byDate(a.updated, b.updated),
      PawchiveCreatorSort.indexed => byDate(a.indexed, b.indexed),
      PawchiveCreatorSort.name => a.name.toLowerCase().compareTo(
        b.name.toLowerCase(),
      ),
      PawchiveCreatorSort.service => a.service.compareTo(b.service),
    },
  );
  return out;
}

/// One popular tag from `/posts/tags` (§872, HAR tags:
/// 2000 `<a href="/posts?tag=<name>"><span>name</span>
/// <span>count</span></a>` rows, most used first).
class PawchiveTag {
  const PawchiveTag({required this.name, required this.count});
  final String name;
  final int count;
}

List<PawchiveTag> pawchiveTagsFromHtml(String html) {
  final List<PawchiveTag> out = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'href="/posts\?tag=([^"&]+)"[^>]*>\s*<span>(.*?)</span>\s*<span>(\d+)</span>',
    dotAll: true,
  ).allMatches(html)) {
    final String name = _stripHtml(match.group(2)!).trim();
    if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
    out.add(PawchiveTag(name: name, count: int.tryParse(match.group(3)!) ?? 0));
  }
  return out;
}

/// One post card from a web list page (`/posts?tag=…`,
/// HAR tags): service/user/id, title, thumbnail and
/// date. The detail refetch fills file/attachments.
class PawchiveCard {
  const PawchiveCard({
    required this.ref,
    required this.title,
    this.thumbnail,
    this.published,
  });

  final PawchiveRef ref;
  final String title;
  final String? thumbnail;
  final DateTime? published;
}

List<PawchiveCard> pawchiveCardsFromHtml(String html) {
  final List<PawchiveCard> out = [];
  for (final RegExpMatch card in RegExp(
    r'post-card post-card--preview"\s+data-id="([^"]+)"\s+'
    r'data-service="([^"]+)"\s+data-user="([^"]+)"'
    r'(.*?)(?=post-card post-card--preview"|</section>|$)',
    dotAll: true,
  ).allMatches(html)) {
    final String body = card.group(4)!;
    final String title = _stripHtml(
      RegExp(
            r'post-card__header">(.*?)</header>',
            dotAll: true,
          ).firstMatch(body)?.group(1) ??
          '',
    ).trim();
    final String? thumb = RegExp(
      r'post-card__image"\s+src="([^"]+)"',
    ).firstMatch(body)?.group(1);
    final String? date = RegExp(
      r'datetime="([^"]+)"',
    ).firstMatch(body)?.group(1);
    out.add(
      PawchiveCard(
        ref: PawchiveRef(
          service: card.group(2)!,
          creatorId: card.group(3)!,
          postId: card.group(1)!,
        ),
        title: title,
        thumbnail: thumb,
        published: date == null
            ? null
            : DateTime.tryParse(date.replaceFirst(' ', 'T')),
      ),
    );
  }
  return out;
}

/// A web card as an app post (grid tile; opening it
/// refetches the full detail by ref).
Post pawchivePostFromCard(
  PawchiveCard card, {
  String? creatorName,
  bool isFavorited = false,
}) {
  final PawchiveRef ref = card.ref;
  return Post(
    id: ref.appId(),
    file: null,
    sample: card.thumbnail,
    preview: card.thumbnail,
    width: 0,
    height: 0,
    ext: '',
    size: 0,
    variants: null,
    tags: {
      'artist': ['${ref.service}:${ref.creatorId}'],
      'general': ['pawchive', ref.service],
    },
    uploaderId: int.tryParse(ref.creatorId) ?? 0,
    uploaderName: creatorName ?? '${ref.service}:${ref.creatorId}',
    createdAt:
        card.published ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: isFavorited,
    commentCount: 0,
    description: card.title,
    sources: [ref.url],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// §877 favourite creators from `/favorites` (HAR
/// favourite-posts-and-creators 2026-12-21: default
/// `type=artist`, sort updated/faved_seq/last_imported,
/// order desc/asc; cards are `a.user-card` with
/// data-id/data-service, name/service/updated inside).
/// Favourite posts reuse [pawchiveCardsFromHtml] on
/// `/favorites?type=post&sort=…&order=…`.
List<PawchiveCreator> pawchiveFavoriteCreatorsFromHtml(String html) {
  final List<PawchiveCreator> out = [];
  final Set<String> seen = {};
  for (final RegExpMatch card in RegExp(
    r'<a\b[^>]*class="user-card[^"]*"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final String open = card.group(0)!;
    final String body = card.group(1)!;
    String? attr(String name) =>
        RegExp('$name="([^"]+)"').firstMatch(open)?.group(1);
    final String? href = attr('href');
    final RegExpMatch? path = href == null
        ? null
        : RegExp(r'/([a-z]+)/user/([^/?#]+)').firstMatch(href);
    final String service = attr('data-service') ?? path?.group(1) ?? '';
    final String creatorId = attr('data-id') ?? path?.group(2) ?? '';
    if (service.isEmpty || creatorId.isEmpty) continue;
    if (!seen.add('$service:$creatorId')) continue;
    String textOf(String cls) => _stripHtml(
      RegExp(
            'class="$cls"[^>]*>(.*?)</',
            dotAll: true,
          ).firstMatch(body)?.group(1) ??
          '',
    ).trim();
    final String name = textOf('user-card__name');
    final String? date = RegExp(
      r'datetime="([^"]+)"',
    ).firstMatch(body)?.group(1);
    out.add(
      PawchiveCreator(
        service: service,
        creatorId: creatorId,
        name: name.isEmpty ? '$service:$creatorId' : name,
        updated: date == null
            ? null
            : DateTime.tryParse(date.replaceFirst(' ', 'T')),
      ),
    );
  }
  return out;
}

/// Creator service registry for this run (§871): the
/// app User carries only numeric id + name, so the
/// service of the last opened creator per id is kept
/// here for the favourite-creator write. Public
/// references only, never session state.
final Map<int, String> _pawchiveCreatorServices = {};

void pawchiveRegisterCreator(String service, String creatorId) {
  final int? id = int.tryParse(creatorId);
  if (id != null && service.isNotEmpty) {
    _pawchiveCreatorServices[id] = service;
  }
}

String? pawchiveCreatorServiceForId(int id) => _pawchiveCreatorServices[id];
