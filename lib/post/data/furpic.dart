/// FurPic picture parsing for the Custom Host adapter.
///
/// Guest JSON only (`api.furpic.net`): picture lists, one
/// picture detail, and name lookups for users/characters/
/// fursuits that resolve to the list filters the API actually
/// supports (`authorId`/`characterId`/`fursuitId`). Requests
/// are queued one at a time at human pace; nothing is ever
/// posted, liked, commented or uploaded.
///
/// Every post is [Rating.s]: the site's terms forbid adult
/// (R18) uploads and the JSON has no rating flag to read.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';

final _logger = Logger('FurPic');

/// Minimum gap between FurPic guest requests. The web app
/// pages 36 at a time; this adapter never parallelises.
const Duration furPicRequestPace = Duration(milliseconds: 350);

Future<void> _furPicQueue = Future<void>.value();
DateTime? _furPicLastRequestAt;

String _clean(Object? text) =>
    (text?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

int _intOf(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? 0;

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return 'webp';
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : 'webp';
}

Map<String, dynamic>? _mapOf(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : null;

List<Map<String, dynamic>> _mapsOf(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (_mapOf(item) case final Map<String, dynamic> map) map,
];

/// One picture JSON object to a [Post], or `null` when the
/// item is malformed (a bad item never breaks the grid).
Post? furPicPostFromJson(Map<String, dynamic> json) {
  try {
    final String snowflake = _clean(json['id']);
    final String? file = _clean(json['mdImage']).isEmpty
        ? null
        : _clean(json['mdImage']);
    final String? preview = _clean(json['asmImage']).isEmpty
        ? file
        : _clean(json['asmImage']);
    if (!RegExp(r'^\d+$').hasMatch(snowflake) || file == null) {
      return null;
    }
    registerFurPicPicture(snowflake);

    final List<Map<String, dynamic>> authors = _mapsOf(json['authors']);
    final Map<String, dynamic>? uploader = _mapOf(json['uploader']);
    final Map<String, dynamic>? author = authors.firstOrNull ?? uploader;
    final String? uploaderName = _clean(author?['username']).isNotEmpty
        ? _clean(author?['username'])
        : _clean(author?['name']).isNotEmpty
        ? _clean(author?['name'])
        : null;

    List<String> normalized(Iterable<String> values) {
      final List<String> tags = [];
      final Set<String> seen = {};
      for (final String value in values) {
        final String tag = furPicNormalizeTag(value);
        if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
      }
      return tags;
    }

    final List<String> characterTags = normalized([
      for (final Map<String, dynamic> character in _mapsOf(json['characters']))
        if (_clean(character['nameEn']).isNotEmpty)
          _clean(character['nameEn'])
        else
          _clean(character['nameKo']),
    ]);
    final List<String> artistTags = normalized([
      for (final Map<String, dynamic> a in authors)
        if (_clean(a['username']).isNotEmpty)
          _clean(a['username'])
        else
          _clean(a['name']),
      if (authors.isEmpty && uploaderName != null) uploaderName,
    ]);
    final List<String> fursuiterNames = [
      for (final Map<String, dynamic> f in _mapsOf(json['fursuits']))
        if (_clean(f['nameEn']).isNotEmpty)
          _clean(f['nameEn'])
        else if (_clean(f['name']).isNotEmpty)
          _clean(f['name'])
        else if (_clean(f['nameKo']).isNotEmpty)
          _clean(f['nameKo']),
    ];
    final String type = _clean(json['type']);
    final Map<String, dynamic>? thumb = _mapOf(json['thumb']);
    final int width = _intOf(thumb?['width']);
    final int height = _intOf(thumb?['height']);
    final int likeCount = _intOf(json['likeCount']);

    return Post(
      id: furPicPostId(snowflake),
      file: file,
      sample: file,
      preview: preview,
      width: width > 0 ? width : 512,
      height: height > 0 ? height : 512,
      ext: _extensionOf(file),
      size: 0,
      variants: null,
      tags: {
        'general': normalized([if (type.isNotEmpty) type]),
        if (artistTags.isNotEmpty) 'artist': artistTags,
        if (characterTags.isNotEmpty) 'character': characterTags,
        if (fursuiterNames.isNotEmpty) 'fursuiter': normalized(fursuiterNames),
      },
      uploaderId: 0,
      uploaderName: uploaderName,
      createdAt:
          DateTime.tryParse(_clean(json['createdAt'])) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: DateTime.tryParse(_clean(json['updatedAt'])),
      score: likeCount,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: likeCount,
      isFavorited: false,
      commentCount: _intOf(json['commentCount']),
      description: [
        _clean(json['title']),
        for (final String name in fursuiterNames) 'Fursuiter: $name',
        if (uploaderName != null) 'Photographer: $uploaderName',
      ].where((line) => line.isNotEmpty).join('\n'),
      sources: [furPicPictureUrl(snowflake)],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.warn('Skipping malformed FurPic picture: $e');
    return null;
  }
}

/// A parsed picture list page (`{count, results}`).
({List<Post> posts, int count}) furPicListPageFromJson(Object? data) {
  final Map<String, dynamic>? map = _mapOf(data);
  if (map == null) {
    throw const FurPicException(
      'FurPic answered with data the app could not read. '
      'Try again later.',
    );
  }
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Map<String, dynamic> item in _mapsOf(map['results'])) {
    final Post? post = furPicPostFromJson(item);
    if (post != null && seen.add(post.id)) posts.add(post);
  }
  return (posts: posts, count: _intOf(map['count']));
}

FurPicException _furPicStatusError(int status) => switch (status) {
  404 => const FurPicException(
    'FurPic could not find that picture or name (404).',
    statusCode: 404,
  ),
  403 => const FurPicException(
    'FurPic blocked this guest request (HTTP 403). Try '
    'again later or on another connection.',
    statusCode: 403,
  ),
  429 => const FurPicException(
    'FurPic rate-limited the guest request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => FurPicException(
    'FurPic answered with HTTP $status. $furPicUnavailableHelp',
    statusCode: status,
  ),
};

/// One guest JSON GET, queued sequentially at human pace.
/// Only `api.furpic.net` read paths are allowed; write paths
/// (like/viewed/comments POST, Drive, accounts) never leave
/// the app through here. A Cloudflare 525 is retried once,
/// like the site's own web client.
Future<Object?> furPicJsonGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  Future<void> Function(Duration)? delay,
}) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host != 'api.furpic.net') {
    throw const FurPicException(
      'FurPic reads only use its guest JSON API host.',
    );
  }
  const List<String> allowedPrefixes = [
    '/pictures',
    '/users',
    '/characters',
    '/fursuits',
  ];
  if (!allowedPrefixes.any(
    (prefix) => uri.path == prefix || uri.path.startsWith('$prefix/'),
  )) {
    throw const FurPicException(
      'That FurPic path is not a guest read this adapter uses.',
    );
  }
  if (uri.path.contains('/like') ||
      uri.path.contains('/viewed') ||
      uri.path.contains('/comments') ||
      uri.path == '/users/me') {
    throw const FurPicException(
      'FurPic likes, views, comments and accounts are not '
      'used: this Custom Host source is guest read-only.',
    );
  }

  Future<Object?> run() async {
    final Future<void> Function(Duration) wait = delay ?? Future.delayed;
    for (int attempt = 0; attempt < 2; attempt++) {
      final DateTime? last = _furPicLastRequestAt;
      if (last != null) {
        final Duration gap = DateTime.now().difference(last);
        if (gap < furPicRequestPace) await wait(furPicRequestPace - gap);
      }
      _furPicLastRequestAt = DateTime.now();
      try {
        final Response response = await dio.get(
          url,
          queryParameters: queryParameters,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.json,
            validateStatus: (status) => status != null && status < 600,
          ),
        );
        final int status = response.statusCode ?? 200;
        if (status == 525 && attempt == 0) continue;
        if (status >= 400) throw _furPicStatusError(status);
        Object? data = response.data;
        if (data is String && data.trim().isNotEmpty) {
          data = jsonDecode(data);
        }
        return data;
      } on DioException catch (e) {
        final int? status = e.response?.statusCode;
        if (status == 525 && attempt == 0) continue;
        if (status != null) throw _furPicStatusError(status);
        throw FurPicException(
          'Could not reach FurPic: ${e.message ?? e.type.name}. '
          '$furPicUnavailableHelp',
        );
      }
    }
    throw _furPicStatusError(525);
  }

  final Future<Object?> result = _furPicQueue.then((_) => run());
  _furPicQueue = result.then<void>((_) {}, onError: (_) {});
  return result;
}

String _matchKey(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[\s_]+'), '');

/// Resolves a name to an id through a guest lookup list
/// (`/users`, `/characters`, `/fursuits` with `query=`),
/// preferring an exact username/name match. Returns `null`
/// when nothing matches exactly — never guesses a stranger.
Future<String?> furPicResolveId(
  Dio dio, {
  required String path,
  required String name,
  required List<String> nameFields,
  CancelToken? cancelToken,
}) async {
  if (furPicIsUuid(name)) return name;
  final Object? data = await furPicJsonGet(
    dio,
    '$furPicApiBaseUrl$path',
    queryParameters: {'query': name, 'limit': 8, 'offset': 0},
    cancelToken: cancelToken,
  );
  final Map<String, dynamic>? map = _mapOf(data);
  final List<Map<String, dynamic>> results = _mapsOf(map?['results']);
  final String wanted = _matchKey(name);
  for (final Map<String, dynamic> item in results) {
    for (final String field in nameFields) {
      if (_matchKey(_clean(item[field])) == wanted &&
          _clean(item['id']).isNotEmpty) {
        return _clean(item['id']);
      }
    }
  }
  return null;
}

/// The artist profile for a username/display name, from the
/// guest user lookup. `null` when no exact match exists.
Future<User?> furPicUserByName(
  Dio dio,
  String name, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await furPicJsonGet(
    dio,
    '$furPicApiBaseUrl/users',
    queryParameters: {'query': name, 'limit': 8, 'offset': 0},
    cancelToken: cancelToken,
  );
  final Map<String, dynamic>? map = _mapOf(data);
  final String wanted = _matchKey(name);
  for (final Map<String, dynamic> item in _mapsOf(map?['results'])) {
    final String username = _clean(item['username']);
    final String display = _clean(item['name']);
    if (_matchKey(username) != wanted && _matchKey(display) != wanted) {
      continue;
    }
    final String? avatar = _clean(item['smImage']).isNotEmpty
        ? _clean(item['smImage'])
        : _clean(item['xsImage']).isNotEmpty
        ? _clean(item['xsImage'])
        : null;
    return User(
      id: 0,
      name: username.isNotEmpty ? username : display,
      avatarId: null,
      avatarUrl: avatar,
      about: UserAbout(
        bio: _clean(item['bio']).isEmpty ? null : _clean(item['bio']),
        comission: null,
      ),
      stats: UserStats(
        createdAt: DateTime.tryParse(_clean(item['createdAt'])),
        levelString: null,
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
  return null;
}

Future<Post?> fetchFurPicPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final FurPicLink? parsed = parseFurPicLink(link);
  if (parsed == null) return null;
  final Object? data = await furPicJsonGet(
    dio,
    '$furPicApiBaseUrl/pictures/${parsed.snowflake}',
    cancelToken: cancelToken,
  );
  final Map<String, dynamic>? map = _mapOf(data);
  return map == null ? null : furPicPostFromJson(map);
}
