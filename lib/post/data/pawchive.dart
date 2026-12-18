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
/// is the optional manual website session, used only to
/// read the account favorites; there is no API key to
/// ask for. The archive is read-only in the app (import
/// happens on the site), so it stays out of Submit and
/// shows no like/vote buttons. Posts carry no rating:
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

/// Full file URL for an API attachment path
/// (`/xx/yy/hash.ext`): the site serves it under
/// `/data` with the original name in `f`.
String pawchiveFileUrl(String path, String name) =>
    '$pawchiveBaseUrl/data$path'
    '${name.isEmpty ? '' : '?f=${Uri.encodeQueryComponent(name)}'}';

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
  const _Attachment(this.name, this.path);
  final String name;
  final String path;
}

List<_Attachment> _attachments(Map<String, dynamic> json) {
  final List<_Attachment> out = [];
  final Set<String> seen = {};
  void add(Object? raw) {
    if (raw is! Map) return;
    final String path = '${raw['path'] ?? ''}';
    final String name = '${raw['name'] ?? ''}';
    if (path.isEmpty || !seen.add(path)) return;
    out.add(_Attachment(name, path));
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
  final String content = _stripHtml('${json['content'] ?? ''}');
  final String description = [
    if (title.isNotEmpty) title,
    if (content.isNotEmpty) content,
  ].join('\n\n');
  final List<String> postTags = [
    for (final Object? tag in (json['tags'] as List? ?? const []))
      if (tag is Map) '${tag['name'] ?? ''}' else '$tag',
  ].where((tag) => tag.trim().isNotEmpty).toList();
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
  final List<_Attachment> media = _attachments(
    json,
  ).where((a) => _isMedia(a.name.isEmpty ? a.path : a.name)).toList();

  Post build(_Attachment? attachment, int index, List<int> children) {
    final String ext = attachment == null
        ? ''
        : _extOf(attachment.name.isEmpty ? attachment.path : attachment.name);
    final String? file = attachment == null
        ? null
        : pawchiveFileUrl(attachment.path, attachment.name);
    final String? thumb = attachment == null
        ? null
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
      pools: null,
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

/// What an app tag query means on Pawchive: plain words
/// are the API text search `q`; `creator:<service>:<id>`
/// (also `artist:`/`user:` with that value, which is how
/// the artist tag reads) opens that creator's posts;
/// `service:<name>` filters the page locally;
/// `-word` excludes locally; app metatags with no
/// Pawchive equivalent (order:/rating:/score:/fav:)
/// are dropped, never faked.
class PawchiveQuery {
  const PawchiveQuery({
    this.text = '',
    this.service,
    this.creatorId,
    this.serviceFilter,
    this.exclusions = const [],
  });

  final String text;
  final String? service;
  final String? creatorId;
  final String? serviceFilter;
  final List<String> exclusions;

  bool get isCreator => service != null && creatorId != null;
}

PawchiveQuery pawchiveParseQuery(String tags) {
  final List<String> words = [];
  final List<String> exclusions = [];
  String? service;
  String? creatorId;
  String? serviceFilter;
  for (final String token in tags.trim().split(RegExp(r'\s+'))) {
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
    if (lower.startsWith('service:')) {
      serviceFilter = lower.substring('service:'.length);
      continue;
    }
    if (token.startsWith('-') && token.length > 1) {
      exclusions.add(token.substring(1).toLowerCase());
      continue;
    }
    if (lower.contains(':')) continue;
    words.add(token.replaceAll('_', ' '));
  }
  return PawchiveQuery(
    text: words.join(' '),
    service: service,
    creatorId: creatorId,
    serviceFilter: serviceFilter,
    exclusions: exclusions,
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
