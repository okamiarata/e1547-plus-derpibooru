/// Weasyl submission parsing (§240): official API JSON to
/// [Post]. Ratings general/moderate/mature/explicit map to
/// s/q/q/e for the local NSFW switch; tags/title/description
/// ride along so the hard prohibited-content rule sees them
/// before anything paints.
library;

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

/// First media URL under [keys] of a tidy `media` map
/// (`submission`, `thumbnail`, `cover`, … each a list of
/// `{url}`), defensive about shape.
String? _mediaUrl(Map<String, dynamic> media, List<String> keys) {
  for (final String key in keys) {
    for (final Map<String, dynamic> item in _maps(media[key])) {
      final String? url = _string(item['url']);
      if (url != null) {
        return url.startsWith('http') ? url : '$weasylBaseUrl$url';
      }
    }
    final String? direct = _string(media[key]);
    if (direct != null) {
      return direct.startsWith('http') ? direct : '$weasylBaseUrl$direct';
    }
  }
  return null;
}

Rating weasylRating(Object? raw) => switch ('$raw'.toLowerCase()) {
  'explicit' => Rating.e,
  'mature' || 'moderate' => Rating.q,
  _ => Rating.s,
};

String _extOf(String? url, String subtype) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot >= 0) {
    final String ext = path.substring(dot + 1);
    if (RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) return ext;
  }
  return switch (subtype.toLowerCase()) {
    'literary' => 'txt',
    'multimedia' => 'mp4',
    _ => 'jpg',
  };
}

/// One API submission as a [Post], or null when unusable.
Post? weasylPostFromSubmission(Map<String, dynamic> submission) {
  final int id = _int(submission['submitid']);
  if (id <= 0) return null;
  final Map<String, dynamic> media = _map(submission['media']);
  final String? file = _mediaUrl(media, ['submission']);
  final String? cover = _mediaUrl(media, ['cover', 'thumbnail']);
  final String? thumbnail = _mediaUrl(media, ['thumbnail', 'cover']);
  final String subtype = _string(submission['subtype']) ?? '';
  final String title = _string(submission['title']) ?? '';
  final String description =
      _string(submission['description']) ??
      _string(submission['content']) ??
      '';
  final List<String> tags = [
    for (final Object? tag in (submission['tags'] as List? ?? const []))
      if (_tag('$tag').isNotEmpty) _tag('$tag'),
    if (subtype.isNotEmpty) _tag(subtype),
    if (_string(submission['rating']) != null)
      _tag(submission['rating'] as String),
  ].toSet().toList();
  final DateTime posted =
      DateTime.tryParse(_string(submission['posted_at']) ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0);
  return Post(
    id: id,
    file: file ?? cover ?? thumbnail,
    sample: cover ?? file ?? thumbnail,
    preview: thumbnail ?? cover ?? file,
    width: 400,
    height: 400,
    ext: _extOf(file, subtype),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: 0,
    uploaderName:
        _string(submission['owner_login']) ?? _string(submission['owner']),
    createdAt: posted,
    updatedAt: posted,
    score: _int(submission['views']),
    vote: null,
    isDeleted: false,
    rating: weasylRating(submission['rating']),
    favCount: _int(submission['favorites']),
    isFavorited: false,
    commentCount: _int(submission['comments']),
    description: [
      if (title.isNotEmpty) title,
      if (description.isNotEmpty) description,
    ].join('\n\n'),
    sources: [_string(submission['link']) ?? weasylPostUrl(id)],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

List<Post> _posts(Object? data) => [
  for (final Map<String, dynamic> submission in _maps(data))
    if (weasylPostFromSubmission(submission) != null)
      weasylPostFromSubmission(submission)!,
];

/// Frontpage (newest public submissions). The API has no
/// older-page cursor here, so this is one page of up to 100.
Future<List<Post>> weasylFrontpage(
  Dio dio, {
  String? apiKey,
  int count = 100,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/submissions/frontpage',
    query: {'count': count.clamp(1, 100)},
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  return _posts(data);
}

typedef WeasylGalleryPage = ({List<Post> posts, int? nextId});

/// One page of [username]'s gallery; [nextId] pages older.
Future<WeasylGalleryPage> weasylGallery(
  Dio dio,
  String username, {
  String? apiKey,
  int? nextId,
  int count = 100,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/users/${Uri.encodeComponent(username)}/gallery',
    query: {'count': count.clamp(1, 100), if (nextId != null) 'nextid': nextId},
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> map = _map(data);
  return (
    posts: _posts(map['submissions']),
    nextId: _int(map['nextid']) > 0 ? _int(map['nextid']) : null,
  );
}

/// Detail of one submission.
Future<Post> weasylSubmission(
  Dio dio,
  int id, {
  String? apiKey,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/submissions/$id/view',
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  final Post? post = weasylPostFromSubmission(_map(data));
  if (post == null) {
    throw const WeasylException(
      'That Weasyl submission is unavailable (deleted, '
      'hidden or not public).',
    );
  }
  return post;
}

/// Favorite/unfavorite with the user's own API key.
Future<void> weasylSetFavorite(
  Dio dio,
  int id, {
  required bool favorite,
  required String? apiKey,
  CancelToken? cancelToken,
}) async {
  if (apiKey == null || apiKey.trim().isEmpty) {
    throw const WeasylException(
      'Weasyl favorites need your own API key: add it in '
      'Edit account (weasyl.com/control/apikeys).',
    );
  }
  await weasylApi(
    dio,
    '/api/submissions/$id/${favorite ? 'favorite' : 'unfavorite'}',
    apiKey: apiKey,
    post: true,
    cancelToken: cancelToken,
  );
}

/// Post a Weasyl link points at, for shared link paths.
/// Null when not a Weasyl post link or hard-prohibited.
Future<Post?> fetchWeasylPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final WeasylLink? parsed = parseWeasylLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final Post post = await weasylSubmission(
    dio,
    parsed.postId!,
    cancelToken: cancelToken,
  );
  if (postIsProhibited(host: weasylBaseUrl, post: post)) return null;
  return post;
}

/// §257: Weasyl web search (`/search?q=&find=submit`,
/// weasyl.com/help/searching). The official API has no
/// search endpoint, but the site search does: read its
/// public HTML as guest (no cookies; the API key does not
/// authenticate HTML, so guest rating limits of the site
/// apply), parse submission ids + the `nextid` cursor, and
/// enrich every id through the official API so tags/rating
/// are known before anything paints.
({List<int> ids, int? nextId}) weasylSearchHtml(String html) {
  final List<int> ids = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(
    r'/(?:submission|view)/(\d+)|/~[^/"]+/submissions?/(\d+)',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? match.group(2) ?? '');
    if (id != null && seen.add(id)) ids.add(id);
  }
  int? nextId;
  for (final RegExpMatch match in RegExp(
    r'href="[^"]*[?&]nextid=(\d+)[^"]*"',
  ).allMatches(html)) {
    nextId = int.tryParse(match.group(1)!);
  }
  return (ids: ids, nextId: nextId);
}

typedef WeasylSearchPage = ({List<Post> posts, int? nextId});

Future<WeasylSearchPage> weasylWebSearch(
  Dio dio,
  String terms, {
  int? nextId,
  String? apiKey,
  CancelToken? cancelToken,
}) async {
  final Response<Object?> response = await dio.request<Object?>(
    '$weasylBaseUrl/search',
    queryParameters: {
      'q': terms,
      'find': 'submit',
      if (nextId != null) 'nextid': nextId,
    },
    options: Options(
      method: 'GET',
      headers: const {'Accept': 'text/html'},
      validateStatus: (_) => true,
      responseType: ResponseType.plain,
    ),
    cancelToken: cancelToken,
  );
  final int status = response.statusCode ?? 0;
  if (status != 200) {
    throw WeasylException(
      'Weasyl search could not answer ($status). Browse the '
      'frontpage or an artist with user:<name> instead.',
    );
  }
  final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(
    '${response.data ?? ''}',
  );
  final List<Post> posts = [];
  for (final int id in parsed.ids) {
    try {
      posts.add(
        await weasylSubmission(
          dio,
          id,
          apiKey: apiKey,
          cancelToken: cancelToken,
        ),
      );
    } on WeasylException {
      continue;
    }
  }
  return (posts: posts, nextId: parsed.nextId);
}
