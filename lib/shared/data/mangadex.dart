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

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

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

void registerMangaDexRef(int syntheticId, MangaDexRef ref) {
  _mangaDexRefs[syntheticId] = ref;
}

MangaDexRef? mangaDexRefForId(int syntheticId) => _mangaDexRefs[syntheticId];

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
  Future<void> _tail = Future<void>.value();
  DateTime _lastStart = DateTime.fromMillisecondsSinceEpoch(0);

  Future<T> run<T>(Future<T> Function() task) {
    final Completer<T> completer = Completer<T>();
    _tail = _tail.then((_) async {
      final Duration wait = minGap - DateTime.now().difference(_lastStart);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _lastStart = DateTime.now();
      try {
        completer.complete(await task());
      } on Object catch (e, s) {
        completer.completeError(e, s);
      }
    });
    return completer.future;
  }
}

final MangaDexRateLimiter mangaDexRateLimiter = MangaDexRateLimiter();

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
}) {
  return (limiter ?? mangaDexRateLimiter).run(() async {
    final Response<Object?> response = await dio.request<Object?>(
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
          if (bearerToken != null && bearerToken.trim().isNotEmpty)
            'Authorization': 'Bearer ${bearerToken.trim()}',
        },
        validateStatus: (_) => true,
        responseType: ResponseType.json,
      ),
      cancelToken: cancelToken,
    );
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
