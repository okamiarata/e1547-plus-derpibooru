/// Komga self-hosted source (§289, 2026-12-13).
///
/// Komga has no fixed host: the identity host is the user's
/// own server URL (port/subpath included) and the identity
/// headers carry a source marker plus the user's own API
/// key. The key is stored under a FluffyHoofs header name
/// (never a base HTTP header — see `createDefaultDio`) and
/// is sent explicitly as `X-API-Key` only to that exact
/// server origin+base path, for API calls and for the
/// cover/page media of that server. No account password is
/// ever asked for or stored.
///
/// Mapping: series = pool/comic, book = post root, book
/// pages = children in the shared reader, collections and
/// read lists = pools, authors selectable. Komga has no
/// like equivalent, so the heart is hidden (read progress
/// is the real write, see post/data/komga.dart).
library;

import 'package:dio/dio.dart';

/// Per-identity config marker: this identity is a Komga
/// server, whatever its host URL is. Never sent as a header.
const String komgaSourceHeader = 'x-fluffyhoof-source';

/// The user's own Komga API key, stored in the identity
/// headers map under this name; sent only as `X-API-Key`
/// to the exact Komga server (see [komgaApi]).
const String komgaApiKeyHeader = 'x-fluffyhoof-komga-api-key';

bool isKomgaIdentity(Map<String, String>? headers) =>
    headers?[komgaSourceHeader] == 'komga';

String? komgaApiKey(Map<String, String>? headers) {
  final String? key = headers?[komgaApiKeyHeader]?.trim();
  return (key == null || key.isEmpty) ? null : key;
}

class KomgaException implements Exception {
  const KomgaException(this.message);

  final String message;

  @override
  String toString() => message;
}

bool _isPrivateOrLocalHost(String host) {
  final String name = host.toLowerCase();
  if (name == 'localhost' || name.endsWith('.local')) return true;
  final List<int?> parts = name.split('.').map(int.tryParse).toList();
  if (parts.length == 4 && parts.every((part) => part != null)) {
    final int a = parts[0]!;
    final int b = parts[1]!;
    return a == 10 ||
        a == 127 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254);
  }
  return name == '::1' || name.startsWith('fe80:') || name.startsWith('fd');
}

/// Validates/normalizes a user-typed Komga server URL.
/// Returns the base URL without trailing slash, or null
/// when unusable. HTTPS is required outside the LAN: the
/// API key travels on every request, so plain HTTP is only
/// accepted for localhost/private addresses. Userinfo,
/// query and fragment are rejected (the key never rides in
/// a URL).
String? normalizeKomgaServerUrl(String input) {
  String raw = input.trim();
  if (raw.isEmpty) return null;
  if (!raw.contains('://')) raw = 'https://$raw';
  final Uri? uri = Uri.tryParse(raw);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    return null;
  }
  if (uri.scheme == 'http' && !_isPrivateOrLocalHost(uri.host)) {
    return null;
  }
  String path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  // §702: a pasted web-UI/API URL still resolves to the
  // server base instead of doubling /api/v1 (400).
  for (final String suffix in const ['/api/v1', '/api', '/login']) {
    if (path.toLowerCase().endsWith(suffix)) {
      path = path.substring(0, path.length - suffix.length);
      break;
    }
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  ).toString();
}

String komgaServerUrlError(String input) {
  final String raw = input.trim();
  if (raw.isEmpty) return 'Enter your Komga server URL.';
  final Uri? uri = Uri.tryParse(raw.contains('://') ? raw : 'https://$raw');
  if (uri != null &&
      uri.scheme == 'http' &&
      uri.host.isNotEmpty &&
      !_isPrivateOrLocalHost(uri.host)) {
    return 'Use HTTPS for a Komga server outside your local '
        'network: the API key travels on every request. '
        'Plain HTTP is only accepted for localhost/private '
        'addresses.';
  }
  return 'Enter a valid Komga server URL, e.g. '
      'https://komga.example.com or http://192.168.1.10:25600.';
}

/// FNV-1a 31-bit, same shape as the other synthetic ids
/// (Bluesky/SoFurry): stable across runs, always positive.
int _fnv1a31(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final int id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}

/// Synthetic in-app ids, namespaced by server base URL so
/// two Komga servers never collide in one session.
int komgaBookPostId(String base, String bookId) =>
    _fnv1a31('komga/$base/book/$bookId');

int komgaPagePostId(String base, String bookId, int page) =>
    _fnv1a31('komga/$base/book/$bookId/page/$page');

/// §738: a book's own pool holds its pages (root +
/// children), like a MangaDex chapter pool; the series
/// pool holds its books.
int komgaBookPoolId(String base, String bookId) =>
    _fnv1a31('komga/$base/book-pool/$bookId');

int komgaSeriesPoolId(String base, String seriesId) =>
    _fnv1a31('komga/$base/series/$seriesId');

int komgaCollectionPoolId(String base, String collectionId) =>
    _fnv1a31('komga/$base/collection/$collectionId');

int komgaReadListPoolId(String base, String readListId) =>
    _fnv1a31('komga/$base/readlist/$readListId');

int komgaAuthorUserId(String base, String name) =>
    _fnv1a31('komga/$base/author/${name.toLowerCase()}');

/// What a synthetic Komga id points at, remembered from
/// list/detail reads so detail/pool opens resolve without
/// guessing (Komga ids are opaque strings).
class KomgaRef {
  const KomgaRef({
    required this.base,
    required this.kind,
    required this.id,
    this.bookId,
    this.page,
    this.name,
  });

  final String base;

  /// `book`, `bookPool`, `page`, `series`, `collection`,
  /// `readlist`,
  /// `author`.
  final String kind;

  /// Komga id (author name for `author`).
  final String id;
  final String? bookId;
  final int? page;
  final String? name;
}

final Map<int, KomgaRef> _komgaRefs = {};

void registerKomgaRef(int syntheticId, KomgaRef ref) {
  _komgaRefs[syntheticId] = ref;
}

KomgaRef? komgaRefForId(int syntheticId) => _komgaRefs[syntheticId];

/// Web UI links on the user's own server (Browse/Copy).
String komgaBookUrl(String base, String bookId) =>
    '$base/book/${Uri.encodeComponent(bookId)}';

String komgaSeriesUrl(String base, String seriesId) =>
    '$base/series/${Uri.encodeComponent(seriesId)}';

/// One Komga REST call. [path] is under `/api/v1` (or a
/// full `/api/...` path). The API key rides only here, as
/// `X-API-Key`, to the exact server base.
Future<Object?> komgaApi(
  Dio dio, {
  required String base,
  required String? apiKey,
  required String path,
  String method = 'GET',
  Map<String, Object?> query = const {},
  Object? body,
  CancelToken? cancelToken,
}) async {
  final String normalized = normalizeKomgaServerUrl(base) ?? base;
  final String url = path.startsWith('/api/')
      ? '$normalized$path'
      : '$normalized/api/v1$path';
  final Response<Object?> response = await dio.request<Object?>(
    url,
    data: body,
    queryParameters: query.isEmpty ? null : query,
    options: Options(
      method: method,
      headers: {
        'Accept': 'application/json',
        if (apiKey != null && apiKey.isNotEmpty) 'X-API-Key': apiKey,
      },
      validateStatus: (_) => true,
      responseType: ResponseType.json,
    ),
    cancelToken: cancelToken,
  );
  final int status = response.statusCode ?? 0;
  if (status >= 200 && status < 300) return response.data;
  if (status == 401 || status == 403) {
    throw const KomgaException(
      'Komga refused the API key. Check the key in Edit '
      'account (Komga → Account → API keys) and that your '
      'user can see this library.',
    );
  }
  if (status == 404) {
    throw const KomgaException(
      'That Komga content was not found on your server '
      '(deleted, or not shared with your user).',
    );
  }
  if (status == 429) {
    throw const KomgaException(
      'Your Komga server is rate-limiting requests. Wait a '
      'moment and try again.',
    );
  }
  // §702: surface Komga's own 400 detail (sanitized,
  // truncated) instead of a generic guess.
  String detail = '';
  final Object? data = response.data;
  if (data is Map) {
    for (final String field in const ['message', 'error', 'title']) {
      final Object? value = data[field];
      if (value is String && value.trim().isNotEmpty) {
        detail = value.trim();
        break;
      }
    }
  } else if (data is String && data.trim().isNotEmpty) {
    detail = data.trim();
  }
  if (detail.length > 180) detail = '${detail.substring(0, 180)}…';
  throw KomgaException(
    'Your Komga server could not answer ($status)'
    '${detail.isEmpty ? '' : ': $detail'}. Check the '
    'server URL and that Komga is running.',
  );
}

/// Who the API key belongs to (`/api/v2/users/me`, falling
/// back to `/api/v1/libraries` on older servers). Returns
/// the display name/email, or null when the server does
/// not name the user. Throws [KomgaException] when the key
/// is refused, so adding a source proves the key first.
Future<String?> komgaMe(
  Dio dio, {
  required String base,
  required String? apiKey,
  CancelToken? cancelToken,
}) async {
  try {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/api/v2/users/me',
      cancelToken: cancelToken,
    );
    if (data is Map) {
      for (final String field in const ['name', 'email']) {
        final Object? value = data[field];
        if (value is String && value.trim().isNotEmpty) {
          return value.trim();
        }
      }
    }
    return null;
  } on KomgaException catch (e) {
    if (!e.message.contains('not found')) rethrow;
    // Older Komga without /api/v2/users/me: listing the
    // libraries still proves the key.
    await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/libraries',
      cancelToken: cancelToken,
    );
    return null;
  }
}

/// Server bases of Komga identities seen this session, so
/// web UI links on those exact servers resolve in-app.
final Set<String> _komgaBases = {};

void registerKomgaBase(String base) {
  final String? normalized = normalizeKomgaServerUrl(base);
  if (normalized != null) _komgaBases.add(normalized);
}

/// Parses a Komga web UI link (`/book/<id>`, `/series/<id>`,
/// `/collections/<id>`, `/readlists/<id>`) on a registered
/// server base. Unknown servers never match.
KomgaRef? parseKomgaLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  for (final String base in _komgaBases) {
    final Uri baseUri = Uri.parse(base);
    if (baseUri.scheme != uri.scheme ||
        baseUri.host != uri.host.toLowerCase() ||
        (baseUri.hasPort ? baseUri.port : null) !=
            (uri.hasPort ? uri.port : null)) {
      continue;
    }
    String path = uri.path;
    if (baseUri.path.isNotEmpty) {
      if (!path.startsWith('${baseUri.path}/')) continue;
      path = path.substring(baseUri.path.length);
    }
    final List<String> segments = path
        .split('/')
        .where((segment) => segment.isNotEmpty)
        .map(Uri.decodeComponent)
        .toList();
    if (segments.length != 2) continue;
    final String kind = switch (segments[0]) {
      'book' => 'book',
      'series' => 'series',
      'collections' => 'collection',
      'readlists' => 'readlist',
      _ => '',
    };
    if (kind.isEmpty || segments[1].isEmpty) continue;
    final KomgaRef ref = KomgaRef(base: base, kind: kind, id: segments[1]);
    final int syntheticId = switch (kind) {
      'book' => komgaBookPostId(base, ref.id),
      'series' => komgaSeriesPoolId(base, ref.id),
      'collection' => komgaCollectionPoolId(base, ref.id),
      _ => komgaReadListPoolId(base, ref.id),
    };
    registerKomgaRef(syntheticId, ref);
    return ref;
  }
  return null;
}
