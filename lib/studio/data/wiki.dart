import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';

/// A wiki searchable from the Feeds mode. Every entry is a
/// MediaWiki wiki with a public `api.php` — the search is one
/// anonymous GET, no key and no account (see `WikiClient`).
///
/// [apiUrl] is the `api.php` endpoint, [articleUrl] the base
/// article URL a title is appended to (only used as a fallback
/// when the API does not return a full URL — it always does for
/// the wikis below, via `prop=info&inprop=url`).
/// [supportsExtracts] says whether the wiki returns a plain-text
/// summary with the search: WikiFur does (TextExtracts enabled),
/// Fandom wikis do not (their API answers `prop=extracts` with
/// "Unrecognized value"), so Fandom results show title + link
/// only. Verified live 2026-12-04 (see FEEDS.md).
class WikiSite {
  const WikiSite({
    required this.id,
    required this.name,
    required this.apiUrl,
    required this.articleUrl,
    this.supportsExtracts = true,
  });

  final String id;

  final String name;

  final String apiUrl;

  final String articleUrl;

  final bool supportsExtracts;

  String articleLink(String title) =>
      '$articleUrl${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
}

/// The wikis the Feeds search knows. No FurryRefuge and no
/// FurryDatos: FurryRefuge is a Minecraft server / retro-ROM
/// community, not a wiki (no MediaWiki API), and no wiki called
/// FurryDatos could be found at all (see FEEDS.md).
const List<WikiSite> wikiSites = [
  WikiSite(
    id: 'wikifur-en',
    name: 'WikiFur (English)',
    apiUrl: 'https://en.wikifur.com/w/api.php',
    articleUrl: 'https://en.wikifur.com/wiki/',
  ),
  WikiSite(
    id: 'wikifur-es',
    name: 'WikiFur (Español)',
    apiUrl: 'https://es.wikifur.com/w/api.php',
    articleUrl: 'https://es.wikifur.com/wiki/',
  ),
  WikiSite(
    id: 'mlp-fandom',
    name: 'MLP Wiki (Fandom)',
    apiUrl: 'https://mlp.fandom.com/api.php',
    articleUrl: 'https://mlp.fandom.com/wiki/',
    supportsExtracts: false,
  ),
];

/// One wiki search result: title, plain-text summary when the
/// wiki provides one (empty on Fandom — see [WikiSite]), and the
/// article link, opened in the browser on tap.
class WikiSearchResult {
  const WikiSearchResult({
    required this.title,
    required this.summary,
    required this.url,
    required this.wiki,
  });

  final String title;

  final String summary;

  final String url;

  final WikiSite wiki;
}

/// Parses a MediaWiki `action=query&generator=search` response
/// (`prop=extracts|info`, see [WikiClient.search]). The `pages`
/// map is keyed by page id and carries an `index` field with the
/// search order; redirects come back with an empty extract and
/// are kept (they still link to the article). A response without
/// a `query.pages` map — no matches, or an API error — yields an
/// empty list instead of throwing: an empty search is a normal
/// result, not an error.
List<WikiSearchResult> parseWikiSearchJson(
  Map<String, dynamic> json,
  WikiSite wiki,
) {
  final Object? query = json['query'];
  if (query is! Map<String, dynamic>) return const [];
  final Object? pages = query['pages'];
  if (pages is! Map<String, dynamic>) return const [];
  final List<Map<String, dynamic>> entries = pages.values
      .whereType<Map<String, dynamic>>()
      .toList();
  entries.sort((a, b) {
    final int ia = (a['index'] as num?)?.toInt() ?? 0;
    final int ib = (b['index'] as num?)?.toInt() ?? 0;
    return ia.compareTo(ib);
  });
  return entries.map((page) {
    final String title = page['title'] as String? ?? '';
    final String summary = (page['extract'] as String? ?? '').trim();
    final String url =
        (page['fullurl'] as String?) ??
        (page['canonicalurl'] as String?) ??
        wiki.articleLink(title);
    return WikiSearchResult(
      title: title,
      summary: summary,
      url: url,
      wiki: wiki,
    );
  }).toList();
}

/// Searches one wiki through its public MediaWiki API, no key:
///
/// `GET {apiUrl}?action=query&generator=search&gsrsearch={query}
/// &gsrlimit=10&prop=extracts|info&exintro&explaintext&exchars=300
/// &inprop=url&format=json`
///
/// The generator form returns the extract (summary) and the
/// canonical URL in the same call. Wikis without TextExtracts
/// (Fandom) warn about the unknown `extracts` prop and return
/// the pages without extracts — the parser tolerates that, the
/// results just have no summary.
class WikiClient {
  WikiClient({Dio? dio}) : _dio = dio ?? _defaultDio();

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  final Dio _dio;

  Future<List<WikiSearchResult>> search(WikiSite wiki, String query) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.get<Map<String, dynamic>>(
        wiki.apiUrl,
        queryParameters: {
          'action': 'query',
          'generator': 'search',
          'gsrsearch': trimmed,
          'gsrlimit': 10,
          'prop': 'extracts|info',
          'exintro': 1,
          'explaintext': 1,
          'exchars': 300,
          'inprop': 'url',
          'format': 'json',
        },
      );
    } on DioException catch (error) {
      throw WikiSearchException(_readableError(wiki, error));
    }
    final Map<String, dynamic>? data = response.data;
    if (data == null) return const [];
    if (data['error'] is Map<String, dynamic>) {
      final Map<String, dynamic> error = data['error'] as Map<String, dynamic>;
      throw WikiSearchException(
        '${wiki.name} answered with an API error: '
        '${error['info'] ?? error['code'] ?? 'unknown error'}.',
      );
    }
    return parseWikiSearchJson(data, wiki);
  }

  String _readableError(WikiSite wiki, DioException error) {
    final int? status = error.response?.statusCode;
    if (status != null) {
      return '${wiki.name} answered with HTTP $status.';
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => 'Timed out reaching ${wiki.name}.',
      DioExceptionType.connectionError =>
        'Could not reach ${wiki.name} — '
            'check the connection.',
      _ => 'Could not search ${wiki.name}.',
    };
  }
}

class WikiSearchException implements Exception {
  const WikiSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}
