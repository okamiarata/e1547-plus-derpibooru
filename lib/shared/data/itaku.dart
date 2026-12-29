/// Itaku Gallery support (§255, 2026-12-13).
///
/// Itaku's public JSON endpoints answer guests without an
/// account: `/api/galleries/images/` (tag/text search with
/// `maturity_rating`), `/api/posts/` and `/api/feed/`.
/// Guest is complete for public content; the optional
/// sign-in (§287) is a website session captured on
/// itaku.ee itself (manual checkmark save, no password or
/// API key in the app) whose cookie only ever travels to
/// itaku.ee, unlocking account/mature content the site
/// gates behind login. Reads stay read-only; NSFW
/// filtering and the hard prohibited-content rule stay
/// local.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

const String itakuBaseUrl = 'https://itaku.ee';

class ItakuException implements Exception {
  const ItakuException(this.message, {this.status});

  final String message;
  final int? status;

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

const String itakuLoginUrl = 'https://itaku.ee/';

/// Whether stored headers carry an Itaku website session
/// (Django `sessionid` or an auth/token cookie; CSRF and
/// preference cookies alone never count).
bool hasItakuSession(Map<String, String>? headers) {
  if (headers == null) return false;
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty || name.contains('csrf') || name.contains('xsrf')) {
      continue;
    }
    if (name == 'sessionid' ||
        name.contains('session') ||
        name.contains('auth') ||
        name.contains('token')) {
      return true;
    }
  }
  return false;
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

/// One JSON call. As guest no cookie rides; with a saved
/// website session the dio layer sends it only to
/// itaku.ee (never image/other hosts).
Future<Object?> itakuApi(
  Dio dio,
  String path, {
  Map<String, Object?> query = const {},
  Map<String, String> headers = const {},
  CancelToken? cancelToken,
}) async {
  final Response<Object?> response = await dio.request<Object?>(
    '$itakuBaseUrl$path',
    queryParameters: query.isEmpty ? null : query,
    options: Options(
      method: 'GET',
      headers: {'Accept': 'application/json', ...headers},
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
    throw ItakuException(
      'Itaku refused that request: the content may need '
      'sign-in. Connect the website session in Edit '
      'account, or open it on itaku.ee (Browse).',
      status: status,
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

/// §1159 (Okami 2026-12-29 13:51 CST, PC build
/// §1150-§1156: «No deja dar like itaku en pc»,
/// snackbar refused/sign-in): the Dio like leg sent
/// the saved cookie bare — no Referer/Origin/XHR
/// shape, no CSRF header — and the §1143 hidden leg
/// stands in a jar the stored session was never
/// seeded into (§1158 seeded only the capture page),
/// so both legs read guest. Send the site's own XHR
/// shape on the Dio leg; CSRF value rides only to
/// itaku.ee, never logs.
Map<String, String> itakuLikeHeaders(
  Map<String, String>? headers, {
  required int postId,
}) {
  String? csrf;
  for (final MapEntry<String, String> e
      in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() != 'cookie') continue;
    for (final String pair in e.value.split(';')) {
      final int i = pair.indexOf('=');
      if (i <= 0) continue;
      if (pair.substring(0, i).trim().toLowerCase() ==
          'csrftoken') {
        csrf = pair.substring(i + 1).trim();
      }
    }
  }
  String? cookie;
  for (final MapEntry<String, String> e
      in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() == 'cookie') cookie = e.value;
  }
  return {
    if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    'Referer': itakuImageUrl(postId),
    'Origin': itakuBaseUrl,
    'X-Requested-With': 'XMLHttpRequest',
    if (csrf != null && csrf.isNotEmpty) 'x-csrftoken': csrf,
  };
}

/// §1143 (Okami 2026-12-28 12:17 CST, PC: «Tambien en
/// itaku da error al dar like», «Failed to add Post
/// #1421730 to favorites»): the like write only replayed
/// the saved cookie through Dio (§333), so a stale or
/// walled jar failed while the embedded browser session
/// could still be live — the Inkbunny §1141 / Pixiv
/// §1139 shape. Hidden leg: same §333 HAR route run as
/// a page script standing on the image page. The route
/// toggles, so the script first reads `liked_by_you`
/// from the detail API inside the page and only toggles
/// when it differs — the retry cannot double-flip.
/// Cookies and CSRF never leave the page; only the
/// outcome rides the envelope.
String itakuLikeHiddenScript({
  required int postId,
  required bool like,
}) =>
    '''
    let outcome = 'error';
    let status = 0;
    try {
      // §1159: SPA token in web storage, if the site
      // keeps one there, rides as Authorization inside
      // the page only; never leaves it.
      let auth = '';
      try {
        for (const store of [localStorage, sessionStorage]) {
          for (let i = 0; i < store.length && !auth; i++) {
            const k = store.key(i) || '';
            if (/token|auth/i.test(k)) {
              const v = store.getItem(k) || '';
              const m = v.match(/[A-Za-z0-9._-]{20,}/);
              if (m) auth = 'Bearer ' + m[0];
            }
          }
        }
      } catch (e) {}
      const detail = await fetch(
        '/api/galleries/images/$postId/',
        { credentials: 'include',
          headers: { 'Accept': 'application/json',
            ...(auth ? { 'Authorization': auth } : {}) } });
      status = detail.status;
      const current = detail.ok ? await detail.json() : null;
      if (!current || typeof current.liked_by_you !== 'boolean') {
        outcome = 'no-state';
      } else if (current.liked_by_you === ${like ? 'true' : 'false'}) {
        outcome = 'already';
      } else {
        const csrf = (document.cookie.split(';')
          .map((pair) => pair.trim())
          .find((pair) => pair.startsWith('csrftoken=')) || '')
          .slice('csrftoken='.length);
        const res = await fetch(
          '/api/galleries/images/$postId/like/',
          { credentials: 'include',
            headers: { 'Accept': 'application/json',
              'x-requested-with': 'XMLHttpRequest',
              ...(csrf ? { 'x-csrftoken': csrf } : {}),
              ...(auth ? { 'Authorization': auth } : {}) } });
        status = res.status;
        const data = res.ok ? await res.json().catch(() => null) : null;
        outcome = (data && data.liked_by_you === ${like ? 'true' : 'false'})
          ? 'ok' : 'unconfirmed';
      }
    } catch (e) {
      outcome = 'error';
      status = 0;
    }
    post(JSON.stringify({ outcome: outcome, status: status }));
    ''';

/// §1143: parse the hidden-leg envelope tolerantly;
/// anything unreadable is 'error', never a synced
/// heart dressed up from a transport answer.
String itakuLikeHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      final String outcome = decoded['outcome']?.toString() ?? '';
      if (const {
        'ok',
        'already',
        'no-state',
        'unconfirmed',
      }.contains(outcome)) {
        return outcome;
      }
    }
  } on Object {
    // fall through
  }
  return 'error';
}
