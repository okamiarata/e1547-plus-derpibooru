import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/data/json_source.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:flutter/foundation.dart';

/// Which backend a Wikis-tab source uses. Most are MediaWiki;
/// Gallery sources and Urban Dictionary have their own adapters
/// dispatched in `wiki_source.dart`.
enum WikiSiteKind {
  mediaWiki,
  e621,
  philomena,
  rule34,
  urbanDictionary,
  getFursuit,

  /// §267: user-declared wiki JSON (Dev Tools builder).
  jsonSource,
}

/// A wiki/dictionary searchable from the Feeds Wikis tab.
///
/// For MediaWiki, [apiUrl] is the `api.php` endpoint and
/// [articleUrl] the base article URL. [supportsExtracts] says
/// whether search can request a plain-text summary: WikiFur and
/// Wikipedia do; Fandom does not. Equestripedia could not be
/// live-verified from the VM because its WAF returned 403, so it
/// keeps the MediaWiki default and still needs a phone check.
@immutable
class WikiSite {
  const WikiSite({
    required this.id,
    required this.name,
    required this.apiUrl,
    required this.articleUrl,
    this.supportsExtracts = true,
    this.kind = WikiSiteKind.mediaWiki,
    this.sourceHost,
    this.jsonSpec,
  });

  final String id;

  final String name;

  final String apiUrl;

  final String articleUrl;

  final bool supportsExtracts;

  final WikiSiteKind kind;

  /// Bare Gallery host for e621/Philomena sources.
  final String? sourceHost;

  /// §267: declared spec when [kind] is jsonSource.
  final JsonSourceSpec? jsonSpec;

  /// §267: saved Wiki JSON specs as searchable sites.
  static List<WikiSite> jsonSourceSites() => [
    for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
      JsonSourceKind.wiki,
    ))
      WikiSite(
        id: 'json:${spec.id}',
        name: spec.name,
        apiUrl: spec.jsonUrl,
        articleUrl: spec.detailTemplate,
        supportsExtracts: false,
        kind: WikiSiteKind.jsonSource,
        sourceHost: spec.host,
        jsonSpec: spec,
      ),
  ];

  String articleLink(String title) {
    if (kind == WikiSiteKind.jsonSource) {
      return jsonSpec?.detailUrlFor(title) ?? articleUrl;
    }
    if (kind == WikiSiteKind.urbanDictionary) {
      return '$articleUrl${Uri.encodeQueryComponent(title)}';
    }
    if (kind == WikiSiteKind.rule34) {
      return '$articleUrl${Uri.encodeQueryComponent(title.replaceAll(' ', '_'))}';
    }
    if (kind == WikiSiteKind.getFursuit) {
      return '$articleUrl${Uri.encodeComponent(title.trim())}';
    }
    return '$articleUrl${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
  }

  @override
  bool operator ==(Object other) => other is WikiSite && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A user-added wiki (Part C): a MediaWiki wiki like the
/// built-ins, stored in the `custom_wikis` table (schema v24)
/// instead of the [wikiSites] constant. [id] is the table row id;
/// the search treats a custom wiki as a [WikiSite] with id
/// `'custom:<id>'` (see [CustomWiki.asSite]).
class CustomWiki {
  const CustomWiki({
    required this.id,
    required this.name,
    required this.apiUrl,
    required this.articleUrl,
    this.supportsExtracts = true,
    required this.createdAt,
  });

  factory CustomWiki.fromRow(Map<String, Object?> row) => CustomWiki(
    id: row['id'] as int? ?? 0,
    name: row['name'] as String? ?? '',
    apiUrl: row['api_url'] as String? ?? '',
    articleUrl: row['article_url'] as String? ?? '',
    supportsExtracts: (row['supports_extracts'] as int? ?? 1) != 0,
    createdAt:
        DateTime.tryParse(row['created_at'] as String? ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );

  final int id;

  final String name;

  /// The wiki's `api.php` endpoint.
  final String apiUrl;

  /// The base article URL a title is appended to.
  final String articleUrl;

  final bool supportsExtracts;

  final DateTime createdAt;

  /// This custom wiki as a searchable site.
  WikiSite get asSite => WikiSite(
    id: 'custom:$id',
    name: name,
    apiUrl: apiUrl,
    articleUrl: articleUrl,
    supportsExtracts: supportsExtracts,
  );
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
  WikiSite(
    id: 'wikipedia-en',
    name: 'Wikipedia (English)',
    apiUrl: 'https://en.wikipedia.org/w/api.php',
    articleUrl: 'https://en.wikipedia.org/wiki/',
  ),
  WikiSite(
    id: 'wikipedia-es',
    name: 'Wikipedia (Español)',
    apiUrl: 'https://es.wikipedia.org/w/api.php',
    articleUrl: 'https://es.wikipedia.org/wiki/',
  ),
  WikiSite(
    id: 'equestripedia',
    name: 'Equestripedia',
    apiUrl: 'https://equestripedia.org/w/api.php',
    articleUrl: 'https://equestripedia.org/wiki/',
  ),
  WikiSite(
    id: 'therian-fandom',
    name: 'Therian Wiki (Fandom)',
    apiUrl: 'https://therian.fandom.com/api.php',
    articleUrl: 'https://therian.fandom.com/wiki/',
    supportsExtracts: false,
  ),
  WikiSite(
    id: 'bronies-fandom',
    name: 'Bronies Wiki (Fandom)',
    apiUrl: 'https://bronies.fandom.com/api.php',
    articleUrl: 'https://bronies.fandom.com/wiki/',
    supportsExtracts: false,
  ),
  // Fanlore (Okami, 2026-12-13 §214): MediaWiki 1.43,
  // api.php under /w (Special:Version entry points), article
  // path /wiki/$1. Its installed extensions carry neither
  // TextExtracts nor PageImages, so search asks for neither
  // summary nor thumbnail and results are title + link; the
  // article itself reads in-app through the shared MediaWiki
  // reader like every other wiki here.
  WikiSite(
    id: 'fanlore',
    name: 'Fanlore',
    apiUrl: 'https://fanlore.org/w/api.php',
    articleUrl: 'https://fanlore.org/wiki/',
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
    this.imageUrl,
    this.tag,
    this.sourceHost,
    this.examplePostIds = const [],
  });

  final String title;
  final String summary;
  final String url;
  final WikiSite wiki;
  final String? imageUrl;
  final String? tag;
  final String? sourceHost;

  /// Example post ids named by the article body, when the
  /// search response carries it (e621 DText / Philomena refs).
  final List<int> examplePostIds;

  WikiSearchResult copyWith({String? imageUrl, String? summary}) =>
      WikiSearchResult(
        title: title,
        summary: summary ?? this.summary,
        url: url,
        wiki: wiki,
        imageUrl: imageUrl ?? this.imageUrl,
        tag: tag,
        sourceHost: sourceHost,
        examplePostIds: examplePostIds,
      );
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

  // With redirects=1 MediaWiki returns destination pages and a
  // redirects map. Keep destinations only and dedupe them, so a
  // redirect title never becomes a stub result/article.
  final Map<String, String> redirectTargets = {};
  final Object? redirects = query['redirects'];
  if (redirects is List) {
    for (final Object? item in redirects) {
      if (item is Map<String, dynamic>) {
        final String? from = item['from'] as String?;
        final String? to = item['to'] as String?;
        if (from != null && to != null) redirectTargets[from] = to;
      }
    }
  }

  final List<Map<String, dynamic>> entries = pages.values
      .whereType<Map<String, dynamic>>()
      .where((page) => page['missing'] == null)
      .toList();
  entries.sort((a, b) {
    final int ia = (a['index'] as num?)?.toInt() ?? 0;
    final int ib = (b['index'] as num?)?.toInt() ?? 0;
    return ia.compareTo(ib);
  });
  final List<WikiSearchResult> results = [];
  final Set<String> seen = {};
  for (final Map<String, dynamic> page in entries) {
    String title = page['title'] as String? ?? '';
    title = redirectTargets[title] ?? title;
    if (title.isEmpty) continue;
    final String summary = cleanWikiExcerpt(page['extract'] as String? ?? '');
    final String url =
        (page['fullurl'] as String?) ??
        (page['canonicalurl'] as String?) ??
        wiki.articleLink(title);
    if (!seen.add(url)) continue;
    String? imageUrl;
    final Object? thumbnail = page['thumbnail'];
    if (thumbnail is Map<String, dynamic>) {
      imageUrl = thumbnail['source'] as String?;
    }
    results.add(
      WikiSearchResult(
        title: title,
        summary: summary,
        url: url,
        wiki: wiki,
        imageUrl: imageUrl,
      ),
    );
  }
  return results;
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
          'redirects': 1,
          'prop': wiki.supportsExtracts
              ? 'extracts|info|pageimages'
              : 'info|pageimages',
          if (wiki.supportsExtracts) 'exintro': 1,
          if (wiki.supportsExtracts) 'explaintext': 1,
          if (wiki.supportsExtracts) 'exchars': 300,
          'piprop': 'thumbnail',
          'pithumbsize': 640,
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

  /// Fetches one article as blocks for the in-app reader (no
  /// browser, no WebView):
  ///
  /// `GET {apiUrl}?action=parse&page={title}&prop=text
  /// &format=json`
  ///
  /// The returned HTML converts to journal blocks (see
  /// [wikiArticleBlocksFromHtml] — paragraphs, headings, lists,
  /// images, tables); the article URL is the site's article
  /// link for the title. Throws [WikiSearchException] when the
  /// page is missing or the wiki answers with an error.
  Future<WikiArticle> fetchArticle(WikiSite wiki, String title) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) {
      throw const WikiSearchException('No article title to open.');
    }
    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.get<Map<String, dynamic>>(
        wiki.apiUrl,
        queryParameters: {
          'action': 'parse',
          'page': trimmed,
          'prop': 'text',
          'redirects': 1,
          'format': 'json',
        },
      );
    } on DioException catch (error) {
      throw WikiSearchException(_readableError(wiki, error));
    }
    final Map<String, dynamic>? data = response.data;
    if (data == null) {
      throw WikiSearchException('${wiki.name} answered with no article.');
    }
    if (data['error'] is Map<String, dynamic>) {
      final Map<String, dynamic> error = data['error'] as Map<String, dynamic>;
      throw WikiSearchException(
        '${wiki.name} has no article "$trimmed"'
        '${error['info'] != null ? ': ${error['info']}' : '.'}',
      );
    }
    final Object? parse = data['parse'];
    final String parsedTitle =
        parse is Map<String, dynamic> && parse['title'] is String
        ? parse['title'] as String
        : trimmed;
    final String articleUrl = wiki.articleLink(parsedTitle);
    final List<JournalBlock> blocks = wikiArticleBlocksFromParseJson(
      data,
      baseUrl: articleUrl,
    );
    return WikiArticle(
      title: parsedTitle,
      wikiName: wiki.name,
      articleUrl: articleUrl,
      blocks: blocks,
    );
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
