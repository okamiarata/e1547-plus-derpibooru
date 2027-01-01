/// MangaDex (§661, Okami): General Gallery preset over the
/// public guest API. Manga are pools, chapters are pool
/// posts and chapter pages are children in the shared
/// reader. Pool language is selectable; the preferred
/// language follows the app locale (English app -> `en`,
/// Spanish app -> `es`, with MangaDex's Latin-American
/// Spanish `es-la` accepted as Spanish). Scanlation groups
/// are credited on every chapter. Reads are guest-only:
/// no account, password or API key, and nothing is
/// monetized. Requests are paced under MangaDex's public
/// rate limits and a 429 is surfaced honestly.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String mangaDexHost = 'https://mangadex.org';
const String mangaDexApiBase = 'https://api.mangadex.org';

bool isMangaDexHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'mangadex.org' || name.endsWith('.mangadex.org');
}

/// Preferred chapter language for an app locale. Only the
/// app's two interface languages are promised; anything
/// else reads as English, like the interface itself.
String mangaDexPreferredLanguage(String? appLanguage) =>
    appLanguage == 'es' ? 'es' : 'en';

/// App interface language mirrored for clients without
/// widget-tree access to Settings (same pattern as the
/// NSFW switch mirror). Settings keeps it in sync.
final ValueNotifier<String> mangaDexAppLanguage = ValueNotifier<String>('en');

String get mangaDexPreferred =>
    mangaDexPreferredLanguage(mangaDexAppLanguage.value);

/// MangaDex language codes that satisfy a preferred
/// language, best first. Spanish includes `es-la`.
List<String> mangaDexLanguageVariants(String language) =>
    language == 'es' ? const ['es', 'es-la'] : [language];

/// Display name for a MangaDex language code (the pool
/// language chooser). Unknown codes show as-is.
String mangaDexLanguageName(String code) =>
    const {
      'en': 'English',
      'es': 'Español',
      'es-la': 'Español (Latinoamérica)',
      'ja': '日本語',
      'ja-ro': 'Japanese (romanized)',
      'ko': '한국어',
      'ko-ro': 'Korean (romanized)',
      'zh': '中文',
      'zh-hk': '中文 (香港)',
      'pt-br': 'Português (Brasil)',
      'pt': 'Português',
      'fr': 'Français',
      'de': 'Deutsch',
      'it': 'Italiano',
      'ru': 'Русский',
      'id': 'Bahasa Indonesia',
      'vi': 'Tiếng Việt',
      'th': 'ไทย',
      'ar': 'العربية',
      'tr': 'Türkçe',
      'pl': 'Polski',
      'nl': 'Nederlands',
      'uk': 'Українська',
    }[code] ??
    code;

class MangaDexException implements Exception {
  const MangaDexException(this.message);

  final String message;

  @override
  String toString() => message;
}

int _fnv1a31(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final int id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}

/// Synthetic in-app ids (MangaDex ids are UUIDs).
int mangaDexMangaPostId(String mangaId) => _fnv1a31('mangadex/manga/$mangaId');

int mangaDexPoolId(String mangaId, String language) =>
    _fnv1a31('mangadex/pool/$mangaId/$language');

/// §703: one chapter as its own pool (its pages are the
/// pool posts), inside the manga folder's volume folders
/// — the Creator/Fiction Comics nesting (title folder,
/// volume subfolders, chapter pools), not one flat pool
/// of chapter covers.
int mangaDexChapterPoolId(String chapterId) =>
    _fnv1a31('mangadex/chapter-pool/$chapterId');

int mangaDexChapterPostId(String chapterId) =>
    _fnv1a31('mangadex/chapter/$chapterId');

int mangaDexPagePostId(String chapterId, int page) =>
    _fnv1a31('mangadex/chapter/$chapterId/page/$page');

int mangaDexAuthorUserId(String name) =>
    _fnv1a31('mangadex/author/${name.toLowerCase()}');

/// What a synthetic MangaDex id points at, remembered from
/// list/detail reads so detail/pool opens resolve without
/// guessing UUIDs.
class MangaDexRef {
  const MangaDexRef({
    required this.kind,
    required this.id,
    this.mangaId,
    this.chapterId,
    this.language,
    this.page,
    this.name,
    this.languages = const [],
  });

  /// `manga`, `pool`, `chapter`, `page`, `author`.
  final String kind;

  /// MangaDex UUID (author name for `author`).
  final String id;
  final String? mangaId;
  final String? chapterId;

  /// Pool/chapter language code.
  final String? language;
  final int? page;
  final String? name;

  /// Languages the manga is available in (pool chooser).
  final List<String> languages;
}

final Map<int, MangaDexRef> _mangaDexRefs = {};

/// §1386: a followed MangaDex pool persists as
/// `pool:<syntheticId>` in FollowSync, but the ref it
/// points at (manga UUID + language) lived only in
/// memory — after a restart the sync died with "pool
/// is not loaded yet" and the follow never updated.
/// Refs with a mangaId are persisted (capped) and
/// rehydrated before sync/search/pool reads. No
/// session data: only public manga/chapter UUIDs.
const String _mangaDexRefsPrefsKey = 'mangadex_refs_v1';
bool _mangaDexRefsHydrated = false;
Future<void>? _mangaDexRefsPersisting;

void registerMangaDexRef(int syntheticId, MangaDexRef ref) {
  _mangaDexRefs[syntheticId] = ref;
  if (ref.mangaId != null) {
    _mangaDexRefsPersisting ??= Future<void>.delayed(
      const Duration(milliseconds: 500),
      () async {
        _mangaDexRefsPersisting = null;
        try {
          final entries = _mangaDexRefs.entries
              .where((e) => e.value.mangaId != null)
              .toList();
          final capped = entries.length > 500
              ? entries.sublist(entries.length - 500)
              : entries;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            _mangaDexRefsPrefsKey,
            jsonEncode({
              for (final e in capped)
                '${e.key}': {
                  'kind': e.value.kind,
                  'id': e.value.id,
                  'mangaId': e.value.mangaId,
                  'chapterId': e.value.chapterId,
                  'language': e.value.language,
                  'name': e.value.name,
                },
            }),
          );
        } on Object {
          // Persistence is best-effort; in-memory refs
          // still serve this session.
        }
      },
    );
  }
}

MangaDexRef? mangaDexRefForId(int syntheticId) => _mangaDexRefs[syntheticId];

@visibleForTesting
void debugResetMangaDexRefs() {
  _mangaDexRefs.clear();
  _mangaDexRefsHydrated = false;
}

/// §1386: load persisted refs once; in-memory (fresher)
/// entries win. Safe to call before every read.
Future<void> hydrateMangaDexRefs() async {
  if (_mangaDexRefsHydrated) return;
  _mangaDexRefsHydrated = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_mangaDexRefsPrefsKey);
    if (raw == null || raw.isEmpty) return;
    final Object? decoded = jsonDecode(raw);
    if (decoded is! Map) return;
    for (final entry in decoded.entries) {
      final int? id = int.tryParse('${entry.key}');
      final Object? value = entry.value;
      if (id == null || value is! Map) continue;
      _mangaDexRefs.putIfAbsent(
        id,
        () => MangaDexRef(
          kind: '${value['kind'] ?? 'pool'}',
          id: '${value['id'] ?? ''}',
          mangaId: value['mangaId'] as String?,
          chapterId: value['chapterId'] as String?,
          language: value['language'] as String?,
          name: value['name'] as String?,
        ),
      );
    }
  } on Object {
    // Corrupt cache never blocks a read.
  }
}

String mangaDexMangaUrl(String mangaId) => '$mangaDexHost/title/$mangaId';

String mangaDexChapterUrl(String chapterId) =>
    '$mangaDexHost/chapter/$chapterId';

/// Serializes MangaDex API calls with a minimum gap, so a
/// page of pools/chapters never bursts past the public
/// ~5 req/s limit (at-home is tighter; the same pacing
/// covers it). One queue for the whole app: the limit is
/// per IP, not per source identity.
class MangaDexRateLimiter {
  MangaDexRateLimiter({this.minGap = const Duration(milliseconds: 260)});

  final Duration minGap;
  DateTime _lastStart = DateTime.fromMillisecondsSinceEpoch(0);
  bool _running = false;
  final List<Future<void> Function()> _priorityQueue = [];
  final List<Future<void> Function()> _queue = [];

  /// §734: user-opened reads (genre/search/account)
  /// jump ahead of background category-cover loads —
  /// opening genre:Action queued behind dozens of
  /// cover requests and sat on skeletons. Priority
  /// tasks still respect the same minimum gap.
  Future<T> run<T>(Future<T> Function() task, {bool priority = false}) {
    final Completer<T> completer = Completer<T>();
    Future<void> job() async {
      final Duration wait = minGap - DateTime.now().difference(_lastStart);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _lastStart = DateTime.now();
      try {
        completer.complete(await task());
      } on Object catch (e, st) {
        completer.completeError(e, st);
      }
    }

    (priority ? _priorityQueue : _queue).add(job);
    unawaited(_pump());
    return completer.future;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    while (_priorityQueue.isNotEmpty || _queue.isNotEmpty) {
      final Future<void> Function() job = _priorityQueue.isNotEmpty
          ? _priorityQueue.removeAt(0)
          : _queue.removeAt(0);
      await job();
    }
    _running = false;
  }
}

final MangaDexRateLimiter mangaDexRateLimiter = MangaDexRateLimiter();

/// §733: MangaDex web access tokens live ~15 minutes;
/// the confirmed website session also carries the
/// refresh token, and account reads must renew with
/// it instead of dying as "session expired" right
/// after confirming. [mangaDexBearerToken] registers
/// the pair it read from the identity headers;
/// [mangaDexApi] refreshes once on 401 and retries,
/// and [mangaDexOnTokensRefreshed] persists the
/// rotated pair back to that identity.
final Map<String, String> _mangaDexRefreshByBearer = {};
final Map<String, String> _mangaDexBearerByRefresh = {};

void mangaDexRegisterSession(String? bearer, String? refresh) {
  if (bearer == null || bearer.isEmpty || refresh == null || refresh.isEmpty) {
    return;
  }
  _mangaDexRefreshByBearer[bearer] = refresh;
  _mangaDexBearerByRefresh[refresh] = bearer;
}

void Function(String oldRefresh, Map<String, String> entries)?
mangaDexOnTokensRefreshed;

/// §789: renew from the saved refresh token alone,
/// when no usable access token survived storage
/// (expired JWT filtered out). Null when MangaDex
/// rejects the refresh; the caller stays guest/honest.
Future<String?> mangaDexRenewSession(
  Dio dio,
  String refresh, {
  CancelToken? cancelToken,
}) => _mangaDexRefreshSession(dio, refresh, cancelToken: cancelToken);

Future<String?> _mangaDexRefreshSession(
  Dio dio,
  String refresh, {
  CancelToken? cancelToken,
}) async {
  final Response<Object?> response = await dio.request<Object?>(
    '$mangaDexApiBase/auth/refresh',
    // §810 (Okami 2026-12-20 14:10 CST: Updates and
    // Status «session expired»): the documented body
    // is {"token": <refresh>}; sending refresh_token
    // was rejected, so renewal never worked on device.
    data: {'token': refresh},
    options: Options(
      method: 'POST',
      headers: {'Accept': 'application/json'},
      validateStatus: (_) => true,
      responseType: ResponseType.json,
    ),
    cancelToken: cancelToken,
  );
  final Object? data = response.data;
  if (response.statusCode == null ||
      response.statusCode! < 200 ||
      response.statusCode! >= 300 ||
      data is! Map) {
    return null;
  }
  final Object? token = data['token'];
  if (token is! Map) return null;
  final String session = '${token['session'] ?? ''}'.trim();
  final String rotated = '${token['refresh'] ?? ''}'.trim();
  if (session.isEmpty) return null;
  final String newRefresh = rotated.isEmpty ? refresh : rotated;
  mangaDexRegisterSession(session, newRefresh);
  mangaDexOnTokensRefreshed?.call(refresh, {
    'auth._token.local': session,
    'auth._refresh_token.local': newRefresh,
  });
  return session;
}

/// One public MangaDex API GET. No auth headers ever ride
/// along: guest reads need none, and identity headers for
/// other sources must not leak to MangaDex.
Future<Object?> mangaDexApi(
  Dio dio, {
  required String path,
  Map<String, Object?> query = const {},
  CancelToken? cancelToken,
  MangaDexRateLimiter? limiter,
  String? cookie,
  String? bearerToken,
  String method = 'GET',
  Object? data,
  bool priority = false,
}) {
  return (limiter ?? mangaDexRateLimiter).run(priority: priority, () async {
    String? effectiveBearer = bearerToken?.trim();
    final String? knownRefresh = effectiveBearer == null
        ? null
        : _mangaDexRefreshByBearer[effectiveBearer];
    if (knownRefresh != null) {
      effectiveBearer =
          _mangaDexBearerByRefresh[knownRefresh] ?? effectiveBearer;
    }
    Future<Response<Object?>> send(String? bearer) => dio.request<Object?>(
      '$mangaDexApiBase$path',
      queryParameters: query.isEmpty ? null : query,
      data: data,
      options: Options(
        method: method,
        headers: {
          'Accept': 'application/json',
          if (cookie != null && cookie.trim().isNotEmpty)
            'Cookie': cookie.trim(),
          // §703: MangaDex account reads are Bearer-token
          // API calls (the web login token), not cookies.
          if (bearer != null && bearer.isNotEmpty)
            'Authorization': 'Bearer $bearer',
        },
        validateStatus: (_) => true,
        responseType: ResponseType.json,
        // §735: a hung MangaDex answer must surface as
        // an honest error with Retry, never skeletons
        // forever in the reader.
        sendTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
      ),
      cancelToken: cancelToken,
    );
    Response<Object?> response;
    try {
      response = await send(effectiveBearer);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      throw const MangaDexException(
        'MangaDex did not answer in time. Check the '
        'connection and try again.',
      );
    }
    if ((response.statusCode == 401 || response.statusCode == 403) &&
        knownRefresh != null &&
        path != '/auth/refresh') {
      String? renewed;
      try {
        renewed = await _mangaDexRefreshSession(
          dio,
          knownRefresh,
          cancelToken: cancelToken,
        );
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
        renewed = null;
      }
      if (renewed != null) {
        try {
          response = await send(renewed);
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) rethrow;
          throw const MangaDexException(
            'MangaDex did not answer in time. Check the '
            'connection and try again.',
          );
        }
      }
    }
    final int status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return response.data;
    if (status == 429) {
      throw const MangaDexException(
        'MangaDex is rate-limiting requests. Wait a moment '
        'and try again.',
      );
    }
    if (status == 401 || status == 403) {
      throw const MangaDexException(
        'MangaDex session expired: reconnect the website session in Edit account and try again.',
      );
    }
    if (status == 404) {
      throw const MangaDexException(
        'That manga or chapter was not found on MangaDex '
        '(removed, or not available to guests).',
      );
    }
    throw MangaDexException(
      'MangaDex could not answer ($status). Try again in a '
      'moment.',
    );
  });
}

/// A parsed MangaDex web link: `/title/<uuid>` manga or
/// `/chapter/<uuid>` chapter (slug suffix ignored).
class MangaDexLink {
  const MangaDexLink({required this.kind, required this.id});

  final String kind;
  final String id;
}

MangaDexLink? parseMangaDexLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isMangaDexHost(uri.host)) return null;
  final List<String> parts = uri.pathSegments;
  if (parts.length < 2) return null;
  final String kind = switch (parts.first.toLowerCase()) {
    'title' => 'manga',
    'chapter' => 'chapter',
    _ => '',
  };
  if (kind.isEmpty || parts[1].isEmpty) return null;
  return MangaDexLink(kind: kind, id: parts[1]);
}

/// §722: defined MangaDex section links (Okami
/// 2026-12-19) resolve to the app section instead of
/// dying as unknown links.
String? mangaDexDefinedLinkPath(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isMangaDexHost(uri.host)) return null;
  final String path = uri.path;
  if (path == '/my/history') return '/manga/history';
  if (path == '/search') {
    final String q = uri.queryParameters['q'] ?? '';
    return q.isEmpty
        ? '/manga/search'
        : '/manga/search?q=${Uri.encodeQueryComponent(q)}';
  }
  if (path == '/titles/follows') {
    const Map<String, String> tabs = {
      'plan-to-read': 'Plan to read',
      'completed': 'Completed',
      'on-hold': 'On Hold',
      're-reading': 'Re-Reading',
      'dropped': 'Dropped',
    };
    final String? status = tabs[uri.queryParameters['tab']];
    return status == null
        ? '/manga/status'
        : '/manga/status?status=${Uri.encodeQueryComponent(status)}';
  }
  return null;
}

/// §722: defined ToonKotsu section links.
String? toonkotsuDefinedLinkPath(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'toonkotsu.com' && host != 'www.toonkotsu.com') {
    return null;
  }
  return switch (uri.path) {
    '/random' => '/manga/random',
    '/collections' => '/manga/collections',
    '/history' => '/manga/history',
    '/browse' =>
      (uri.queryParameters['q'] ?? '').isEmpty
          ? '/manga/search'
          : '/manga/search?q='
                '${Uri.encodeQueryComponent(uri.queryParameters['q']!)}',
    _ => null,
  };
}
