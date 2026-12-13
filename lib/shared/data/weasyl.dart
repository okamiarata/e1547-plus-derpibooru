/// Weasyl Gallery support (§240, 2026-12-13).
///
/// Weasyl has an official JSON API: frontpage, a user's
/// gallery (nextid/backid pagination), submission view and
/// favorite/unfavorite. Guest reads see public general
/// content; the user's own API key (weasyl.com/control/apikeys,
/// sent as `X-Weasyl-API-Key` only to weasyl.com) unlocks
/// their rating settings and favorites. Search (§257)
/// reads the public web search (`/search?q=&find=submit`)
/// as guest and enriches ids through the API; the app
/// never asks for the account password.
library;

import 'package:dio/dio.dart';

const String weasylBaseUrl = 'https://www.weasyl.com';

/// Identity-headers key holding the user's own Weasyl API
/// key. Never sent as a literal header: the dio layer turns
/// it into `X-Weasyl-API-Key` for weasyl.com only.
const String weasylApiKeyHeader = 'x-fluffyhoof-weasyl-api-key';

class WeasylException implements Exception {
  const WeasylException(this.message);

  final String message;

  @override
  String toString() => message;
}

bool isWeasylHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'weasyl.com';
}

String weasylPostUrl(int id) => '$weasylBaseUrl/submission/$id';

String weasylUserUrl(String username) =>
    '$weasylBaseUrl/~${Uri.encodeComponent(username)}';

class WeasylLink {
  const WeasylLink({required this.kind, this.postId, this.username});

  /// `post`, `user` or `search`.
  final String kind;
  final int? postId;
  final String? username;

  String get url =>
      kind == 'user' ? weasylUserUrl(username!) : weasylPostUrl(postId ?? 0);
}

/// Parses Weasyl submission (`/submission/<id>`,
/// `/~<user>/submissions/<id>`, `/view/<id>`) and user
/// (`/~<user>`, `/submissions/<user>`) links.
WeasylLink? parseWeasylLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isWeasylHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  int? idAt(int index) =>
      index < segments.length ? int.tryParse(segments[index]) : null;
  if ((segments[0] == 'submission' || segments[0] == 'view') &&
      idAt(1) != null) {
    return WeasylLink(kind: 'post', postId: idAt(1));
  }
  if (segments[0].startsWith('~')) {
    final String username = segments[0].substring(1);
    if (username.isEmpty) return null;
    if (segments.length >= 3 &&
        (segments[1] == 'submissions' || segments[1] == 'submission') &&
        idAt(2) != null) {
      return WeasylLink(kind: 'post', postId: idAt(2), username: username);
    }
    if (segments.length == 1) {
      return WeasylLink(kind: 'user', username: username);
    }
    return null;
  }
  if (segments[0] == 'submissions' && segments.length == 2) {
    return WeasylLink(kind: 'user', username: segments[1]);
  }
  if (segments[0] == 'search') {
    final String? q = uri.queryParameters['q'];
    if (q != null && q.trim().isNotEmpty) {
      return WeasylLink(kind: 'search', username: q.trim());
    }
  }
  return null;
}

/// One official-API call. [apiKey] is the user's own key or
/// null for guest; it travels only to weasyl.com.
Future<Object?> weasylApi(
  Dio dio,
  String path, {
  Map<String, Object?> query = const {},
  String? apiKey,
  bool post = false,
  CancelToken? cancelToken,
}) async {
  final Response<Object?> response = await dio.request<Object?>(
    '$weasylBaseUrl$path',
    queryParameters: query.isEmpty ? null : query,
    options: Options(
      method: post ? 'POST' : 'GET',
      headers: {
        if (apiKey != null && apiKey.trim().isNotEmpty)
          'X-Weasyl-API-Key': apiKey.trim(),
      },
      validateStatus: (_) => true,
      responseType: ResponseType.json,
    ),
    cancelToken: cancelToken,
  );
  final int status = response.statusCode ?? 0;
  if (status == 401 || status == 403) {
    throw const WeasylException(
      'Weasyl refused that request: sign in with your own '
      'API key in Edit account (weasyl.com/control/apikeys), '
      'or the content is not public.',
    );
  }
  if (status == 404) {
    throw const WeasylException('That Weasyl content was not found.');
  }
  if (status != 200) {
    throw WeasylException(
      'Weasyl could not answer ($status). Check your '
      'connection and try again.',
    );
  }
  return response.data;
}
