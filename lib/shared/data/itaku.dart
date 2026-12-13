/// Itaku Gallery support (§255, 2026-12-13).
///
/// Itaku's public JSON endpoints answer guests without an
/// account: `/api/galleries/images/` (tag/text search with
/// `maturity_rating`), `/api/posts/` and `/api/feed/`.
/// The app uses them read-only and guest-only — no account
/// password, API key, cookies, likes or follows are ever
/// sent; NSFW filtering and the hard prohibited-content
/// rule stay local.
library;

import 'package:dio/dio.dart';

const String itakuBaseUrl = 'https://itaku.ee';

class ItakuException implements Exception {
  const ItakuException(this.message);

  final String message;

  @override
  String toString() => message;
}

bool isItakuHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'itaku.ee';
}

String itakuImageUrl(int id) => '$itakuBaseUrl/images/$id';

String itakuPostUrl(int id) => '$itakuBaseUrl/posts/$id';

String itakuUserUrl(String username) =>
    '$itakuBaseUrl/profile/${Uri.encodeComponent(username)}';

class ItakuLink {
  const ItakuLink({required this.kind, this.postId, this.username});

  /// `image`, `post`, `user` or `search`.
  final String kind;
  final int? postId;
  final String? username;

  String get url => switch (kind) {
    'user' => itakuUserUrl(username ?? ''),
    'post' => itakuPostUrl(postId ?? 0),
    _ => itakuImageUrl(postId ?? 0),
  };
}

/// Parses Itaku image (`/images/<id>`), post (`/posts/<id>`,
/// `/profile/<user>/posts/<id>`), profile (`/profile/<user>`)
/// and gallery search (`/home/images?tags=…`) links.
ItakuLink? parseItakuLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isItakuHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  int? idAt(int index) =>
      index < segments.length ? int.tryParse(segments[index]) : null;
  if (segments[0] == 'images' && idAt(1) != null) {
    return ItakuLink(kind: 'image', postId: idAt(1));
  }
  if (segments[0] == 'posts' && idAt(1) != null) {
    return ItakuLink(kind: 'post', postId: idAt(1));
  }
  if (segments[0] == 'profile' && segments.length >= 2) {
    final String username = segments[1];
    if (username.isEmpty) return null;
    if (segments.length >= 4 && segments[2] == 'posts' && idAt(3) != null) {
      return ItakuLink(kind: 'post', postId: idAt(3), username: username);
    }
    if (segments.length == 2 ||
        (segments.length == 3 && segments[2] == 'gallery')) {
      return ItakuLink(kind: 'user', username: username);
    }
    return null;
  }
  if (segments[0] == 'home' && segments.length >= 2) {
    final String? tags = uri.queryParameters['tags'];
    if (tags != null && tags.trim().isNotEmpty) {
      return ItakuLink(kind: 'search', username: tags.trim());
    }
  }
  return null;
}

/// One public-JSON call. Guest only: no cookie, token or
/// account header is attached here, and the dio layer
/// strips any identity cookie for this host.
Future<Object?> itakuApi(
  Dio dio,
  String path, {
  Map<String, Object?> query = const {},
  CancelToken? cancelToken,
}) async {
  final Response<Object?> response = await dio.request<Object?>(
    '$itakuBaseUrl$path',
    queryParameters: query.isEmpty ? null : query,
    options: Options(
      method: 'GET',
      headers: const {'Accept': 'application/json'},
      validateStatus: (_) => true,
      responseType: ResponseType.json,
    ),
    cancelToken: cancelToken,
  );
  final int status = response.statusCode ?? 0;
  if (status == 404) {
    throw const ItakuException('That Itaku content was not found.');
  }
  if (status == 401 || status == 403) {
    throw const ItakuException(
      'Itaku refused that guest request: the content may '
      'not be public. Open it on itaku.ee (Browse).',
    );
  }
  if (status == 429) {
    throw const ItakuException(
      'Itaku is rate-limiting requests. Wait a moment and '
      'try again.',
    );
  }
  if (status != 200) {
    throw ItakuException(
      'Itaku could not answer ($status). Check your '
      'connection and try again.',
    );
  }
  return response.data;
}
