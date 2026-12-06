import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/e621_wiki.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/urban_dictionary.dart';
import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/wiki/wiki.dart' as e621;

/// Gallery-source wikis shown in Feeds → Wikis. e926 and
/// blep.art share e621's wiki, so they deliberately do not get
/// duplicate entries. Urban Dictionary lives here too, as its
/// own dictionary adapter inside the Wikis tab.
const List<WikiSite> galleryWikiSites = [
  WikiSite(
    id: 'e621-wiki',
    name: 'e621 Wiki',
    apiUrl: 'https://e621.net/wiki_pages.json',
    articleUrl: 'https://e621.net/wiki_pages/',
    supportsExtracts: false,
    kind: WikiSiteKind.e621,
    sourceHost: 'e621.net',
  ),
  WikiSite(
    id: 'derpibooru-tags',
    name: 'Derpibooru Tags',
    apiUrl: 'https://derpibooru.org/api/v1/json/search/tags',
    articleUrl: 'https://derpibooru.org/tags/',
    supportsExtracts: false,
    kind: WikiSiteKind.philomena,
    sourceHost: 'derpibooru.org',
  ),
  WikiSite(
    id: 'tantabus-tags',
    name: 'Tantabus Tags',
    apiUrl: 'https://tantabus.ai/api/v1/json/search/tags',
    articleUrl: 'https://tantabus.ai/tags/',
    supportsExtracts: false,
    kind: WikiSiteKind.philomena,
    sourceHost: 'tantabus.ai',
  ),
  WikiSite(
    id: 'furbooru-tags',
    name: 'Furbooru Tags',
    apiUrl: 'https://furbooru.org/api/v1/json/search/tags',
    articleUrl: 'https://furbooru.org/tags/',
    supportsExtracts: false,
    kind: WikiSiteKind.philomena,
    sourceHost: 'furbooru.org',
  ),
  WikiSite(
    id: 'ponybooru-tags',
    name: 'Ponybooru Tags',
    apiUrl: 'https://ponybooru.org/api/v1/json/search/tags',
    articleUrl: 'https://ponybooru.org/tags/',
    supportsExtracts: false,
    kind: WikiSiteKind.philomena,
    sourceHost: 'ponybooru.org',
  ),
  WikiSite(
    id: 'urban-dictionary',
    name: 'Urban Dictionary',
    apiUrl: 'https://api.urbandictionary.com/v0/define',
    articleUrl: 'https://www.urbandictionary.com/define.php?term=',
    supportsExtracts: false,
    kind: WikiSiteKind.urbanDictionary,
    sourceHost: 'urbandictionary.com',
  ),
];

/// Every built-in Wikis-tab source, without duplicates.
const List<WikiSite> builtInWikiSites = [...wikiSites, ...galleryWikiSites];

Dio _defaultDio() => Dio(
  BaseOptions(
    headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
  ),
);

/// Searches any Wikis-tab source through its adapter.
Future<List<WikiSearchResult>> searchWikiSite(
  WikiSite site,
  String query, {
  WikiClient? wikiClient,
  Dio? dio,
  UrbanDictionaryClient? urbanClient,
}) async {
  final String trimmed = query.trim();
  if (trimmed.isEmpty) return const [];
  switch (site.kind) {
    case WikiSiteKind.mediaWiki:
      return (wikiClient ?? WikiClient()).search(site, trimmed);
    case WikiSiteKind.e621:
      return _searchE621Wiki(site, trimmed, dio: dio);
    case WikiSiteKind.philomena:
      return _searchPhilomenaTags(site, trimmed, dio: dio);
    case WikiSiteKind.urbanDictionary:
      final List<UrbanDictionaryEntry> entries =
          await (urbanClient ?? UrbanDictionaryClient(dio: dio)).define(
            trimmed,
          );
      if (entries.isEmpty) return const [];
      final UrbanDictionaryEntry first = entries.first;
      final String title = first.word.isEmpty ? trimmed : first.word;
      String summary = urbanDictionaryPlainText(first.definition);
      if (summary.length > 300) summary = '${summary.substring(0, 297)}…';
      return [
        WikiSearchResult(
          title: title,
          summary: summary,
          url: urbanDictionaryTermUrl(title),
          wiki: site,
          imageUrl: first.imageUrls.firstOrNull,
          tag: title,
          sourceHost: site.sourceHost,
        ),
      ];
  }
}

/// Fetches the article behind a search result, following the
/// source adapter (and MediaWiki redirects) to the destination.
Future<WikiArticle> fetchWikiSearchResult(
  WikiSearchResult result, {
  WikiClient? wikiClient,
  Dio? dio,
  UrbanDictionaryClient? urbanClient,
}) async {
  final WikiArticle? article = await fetchWikiArticleForSite(
    result.wiki,
    result.tag ?? result.title,
    wikiClient: wikiClient,
    dio: dio,
    urbanClient: urbanClient,
  );
  if (article == null) {
    throw WikiSearchException(
      '${result.wiki.name} has no article "${result.title}".',
    );
  }
  return article;
}

Future<WikiArticle?> fetchWikiArticleForSite(
  WikiSite site,
  String title, {
  WikiClient? wikiClient,
  Dio? dio,
  UrbanDictionaryClient? urbanClient,
}) async {
  final String trimmed = title.trim();
  if (trimmed.isEmpty) return null;
  switch (site.kind) {
    case WikiSiteKind.mediaWiki:
      return (wikiClient ?? WikiClient()).fetchArticle(site, trimmed);
    case WikiSiteKind.e621:
      final Dio clientDio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://e621.net',
              headers: {
                HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
              },
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );
      return fetchE621WikiArticle(
        client: e621.WikiClient(dio: clientDio),
        tag: trimmed,
        sourceHost: site.sourceHost ?? 'e621.net',
      );
    case WikiSiteKind.philomena:
      final String host = site.sourceHost ?? _wikiHostName(site.articleUrl);
      final Dio clientDio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://$host',
              headers: {
                HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
              },
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 30),
            ),
          );
      return _philomenaTagArticle(
        host: host,
        tag: trimmed,
        tagClient: TagClient(dio: clientDio),
      );
    case WikiSiteKind.urbanDictionary:
      return (urbanClient ?? UrbanDictionaryClient(dio: dio)).fetchArticle(
        trimmed,
      );
  }
}

Future<List<WikiSearchResult>> _searchE621Wiki(
  WikiSite site,
  String query, {
  Dio? dio,
}) async {
  try {
    final Response<dynamic> response = await (dio ?? _defaultDio())
        .get<dynamic>(
          site.apiUrl,
          queryParameters: {'search[title]': query, 'limit': 10},
        );
    return parseE621WikiSearchJson(response.data, site);
  } on DioException catch (error) {
    throw WikiSearchException(
      error.response?.statusCode == null
          ? 'Could not search ${site.name}.'
          : '${site.name} answered with HTTP ${error.response!.statusCode}.',
    );
  }
}

List<WikiSearchResult> parseE621WikiSearchJson(Object? data, WikiSite site) {
  final List<dynamic> raw;
  if (data is List) {
    raw = data;
  } else if (data is Map<String, dynamic> && data['wiki_pages'] is List) {
    raw = data['wiki_pages'] as List<dynamic>;
  } else {
    return const [];
  }
  final List<WikiSearchResult> results = [];
  for (final Object? item in raw) {
    if (item is! Map<String, dynamic>) continue;
    final String title = item['title'] as String? ?? '';
    if (title.isEmpty) continue;
    String summary = dtextInlineText(item['body'] as String? ?? '');
    if (summary.length > 300) summary = '${summary.substring(0, 297)}…';
    results.add(
      WikiSearchResult(
        title: title,
        summary: summary,
        url: e621WikiArticleUrl(title),
        wiki: site,
        tag: title,
        sourceHost: site.sourceHost,
      ),
    );
  }
  return results;
}

Future<List<WikiSearchResult>> _searchPhilomenaTags(
  WikiSite site,
  String query, {
  Dio? dio,
}) async {
  try {
    final Response<Map<String, dynamic>> response = await (dio ?? _defaultDio())
        .get<Map<String, dynamic>>(
          site.apiUrl,
          queryParameters: {'q': query, 'per_page': 10},
        );
    final Map<String, dynamic>? data = response.data;
    return data == null ? const [] : parsePhilomenaWikiSearchJson(data, site);
  } on DioException catch (error) {
    throw WikiSearchException(
      error.response?.statusCode == null
          ? 'Could not search ${site.name}.'
          : '${site.name} answered with HTTP ${error.response!.statusCode}.',
    );
  }
}

List<WikiSearchResult> parsePhilomenaWikiSearchJson(
  Map<String, dynamic> json,
  WikiSite site,
) {
  final Object? rawTags = json['tags'];
  if (rawTags is! List) return const [];
  final String host = site.sourceHost ?? _wikiHostName(site.articleUrl);
  final List<WikiSearchResult> results = [];
  for (final Object? item in rawTags) {
    if (item is! Map<String, dynamic>) continue;
    final String name = item['name'] as String? ?? '';
    final String slug = item['slug'] as String? ?? '';
    if (name.isEmpty || slug.isEmpty) continue;
    String summary =
        (item['short_description'] as String? ??
                item['description'] as String? ??
                '')
            .replaceAll(RegExp(r'>>\d+s?'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    if (summary.length > 300) summary = '${summary.substring(0, 297)}…';
    results.add(
      WikiSearchResult(
        title: name,
        summary: summary,
        url: 'https://$host/tags/$slug',
        wiki: site,
        tag: name,
        sourceHost: host,
      ),
    );
  }
  return results;
}

/// Fetches an article from its canonical URL. Used by saved
/// wiki cards and inline links, where only the URL survives.
Future<WikiArticle?> fetchWikiArticleByUrl(
  String url, {
  WikiClient? wikiClient,
  Dio? dio,
  UrbanDictionaryClient? urbanClient,
}) async {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = _wikiHostName(uri.host);

  final String? urbanTerm = urbanDictionaryTermFromUrl(url);
  if (urbanTerm != null) {
    return (urbanClient ?? UrbanDictionaryClient(dio: dio)).fetchArticle(
      urbanTerm,
    );
  }
  if (uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'wiki_pages') {
    final String title = uri.pathSegments.length > 1
        ? Uri.decodeComponent(uri.pathSegments[1])
        : '';
    if (title.isEmpty) return null;
    return fetchWikiArticleForSite(
      WikiSite(
        id: 'e621-wiki',
        name: 'e621 Wiki',
        apiUrl: 'https://e621.net/wiki_pages.json',
        articleUrl: 'https://e621.net/wiki_pages/',
        supportsExtracts: false,
        kind: WikiSiteKind.e621,
        sourceHost: isDanbooruUploadHost(host) ? host : 'e621.net',
      ),
      title,
      wikiClient: wikiClient,
      dio: dio,
      urbanClient: urbanClient,
    );
  }
  if (uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'tags' &&
      isPhilomenaHost(host)) {
    return fetchPhilomenaTagArticleBySlug(
      host: host,
      slug: uri.pathSegments[1],
      dio: dio,
    );
  }
  final int wikiIndex = uri.pathSegments.indexOf('wiki');
  if (wikiIndex >= 0 && wikiIndex + 1 < uri.pathSegments.length) {
    final String title = Uri.decodeComponent(
      uri.pathSegments.sublist(wikiIndex + 1).join('/'),
    ).replaceAll('_', ' ');
    WikiSite? site;
    for (final WikiSite candidate in builtInWikiSites) {
      if (candidate.kind != WikiSiteKind.mediaWiki) continue;
      if (Uri.tryParse(candidate.articleUrl)?.host.toLowerCase() ==
          uri.host.toLowerCase()) {
        site = candidate;
        break;
      }
    }
    site ??= WikiSite(
      id: 'inline-$host',
      name: host,
      apiUrl: '${uri.scheme}://${uri.authority}/w/api.php',
      articleUrl: '${uri.scheme}://${uri.authority}/wiki/',
    );
    try {
      return await (wikiClient ?? WikiClient()).fetchArticle(site, title);
    } on Object catch (_) {
      final WikiSite fallback = WikiSite(
        id: site.id,
        name: site.name,
        apiUrl: '${uri.scheme}://${uri.authority}/api.php',
        articleUrl: site.articleUrl,
        supportsExtracts: site.supportsExtracts,
      );
      return (wikiClient ?? WikiClient()).fetchArticle(fallback, title);
    }
  }
  return null;
}

/// Which wiki a Gallery tag resolves to:
///
/// - e621/e926/blep.art → e621 wiki by exact tag name;
/// - Philomena hosts → tag description/aliases/implications;
/// - other hosts → WikiFur EN, then Wikipedia EN fallback.
Future<WikiArticle?> resolveTagWikiArticle({
  required String host,
  required String tag,
  required TagClient tagClient,
  WikiClient? wikiClient,
  e621.WikiClient? e621Client,
}) async {
  final String trimmed = tag.trim();
  if (trimmed.isEmpty) return null;
  final String bareHost = _wikiHostName(host);

  if (isDanbooruUploadHost(host)) {
    final e621.WikiClient? client = e621Client;
    if (client != null) {
      return fetchE621WikiArticle(
        client: client,
        tag: trimmed,
        sourceHost: bareHost,
      );
    }
    return null;
  }

  if (isPhilomenaHost(host)) {
    final WikiArticle? fromTag = await _philomenaTagArticle(
      host: bareHost,
      tag: trimmed,
      tagClient: tagClient,
    );
    if (fromTag != null) return fromTag;
  }

  return _fallbackWikiArticle(tag: trimmed, wikiClient: wikiClient);
}

/// Fetches a Philomena tag article by URL slug. Used by inline
/// links, where the slug—not necessarily the display name—is
/// what the source page carried.
Future<WikiArticle?> fetchPhilomenaTagArticleBySlug({
  required String host,
  required String slug,
  Dio? dio,
}) async {
  final String bareHost = _wikiHostName(host);
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          baseUrl: 'https://$bareHost',
          headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
  try {
    final Response<Map<String, dynamic>> response = await client
        .get<Map<String, dynamic>>('/api/v1/json/tags/$slug');
    final Object? rawTag = response.data?['tag'];
    if (rawTag is Map<String, dynamic>) {
      final String? name = rawTag['name'] as String?;
      if (name != null && name.isNotEmpty) {
        return await _philomenaTagArticle(
          host: bareHost,
          tag: name,
          tagClient: TagClient(dio: client),
        );
      }
    }
  } on Object catch (_) {
    // Fall through to a name-shaped lookup below.
  }
  final String guessedName = Uri.decodeComponent(
    slug,
  ).replaceAll(RegExp(r'[-_]'), ' ');
  return _philomenaTagArticle(
    host: bareHost,
    tag: guessedName,
    tagClient: TagClient(dio: client),
  );
}

Future<WikiArticle?> _philomenaTagArticle({
  required String host,
  required String tag,
  required TagClient tagClient,
}) async {
  final PhilomenaTagInfo? info;
  try {
    info = await tagClient.philomenaTagInfo(name: tag);
  } on Object catch (_) {
    return null;
  }
  if (info == null || !info.hasInfo) return null;
  final String hostName = _wikiHostName(host);
  final List<JournalBlock> blocks = [];
  if (info.description.trim().isNotEmpty) {
    for (final String paragraph in info.description.split(RegExp(r'\n\s*\n'))) {
      final List<JournalTextSpan> spans = _philomenaDescriptionSpans(
        paragraph,
        host: hostName,
      );
      if (spans.isNotEmpty) {
        blocks.add(
          JournalBlock.text(
            spans.map((span) => span.text).join(),
            spans: spans,
          ),
        );
      }
    }
  }
  if (info.aliasedTag != null) {
    blocks.add(
      _linkedTagLine(hostName, 'Aliased to ', [info.aliasedTag!], '.'),
    );
  }
  if (info.aliases.isNotEmpty) {
    blocks.add(_linkedTagLine(hostName, 'Aliases: ', info.aliases, '.'));
  }
  if (info.impliedTags.isNotEmpty) {
    blocks.add(_linkedTagLine(hostName, 'Implies: ', info.impliedTags, '.'));
  }
  if (info.impliedByTags.isNotEmpty) {
    blocks.add(
      _linkedTagLine(hostName, 'Implied by: ', info.impliedByTags, '.'),
    );
  }
  if (blocks.isEmpty) return null;
  return WikiArticle(
    title: info.name,
    wikiName: hostName,
    articleUrl: 'https://$hostName/tags/${info.slug}',
    blocks: blocks,
    sourceKind: 'philomena',
    tag: info.name,
    sourceHost: hostName,
  );
}

JournalBlock _linkedTagLine(
  String host,
  String prefix,
  List<String> tags,
  String suffix,
) {
  final List<JournalTextSpan> spans = [JournalTextSpan(text: prefix)];
  for (int i = 0; i < tags.length; i++) {
    if (i > 0) spans.add(const JournalTextSpan(text: ', '));
    spans.add(
      JournalTextSpan(
        text: tags[i],
        url: 'https://$host/tags/${Uri.encodeComponent(tags[i])}',
      ),
    );
  }
  spans.add(JournalTextSpan(text: suffix));
  return JournalBlock.text(spans.map((span) => span.text).join(), spans: spans);
}

List<JournalTextSpan> _philomenaDescriptionSpans(
  String text, {
  required String host,
}) {
  final List<JournalTextSpan> spans = [];
  int cursor = 0;
  final RegExp pattern = RegExp(
    r'>>(\d+)s?\b|\[([^\]]+)\]\((https?://[^)\s]+)\)|(https?://\S+?)(?=\s|$|[.,;:!?](?:\s|$))',
  );
  for (final RegExpMatch match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(JournalTextSpan(text: text.substring(cursor, match.start)));
    }
    if (match.group(1) != null) {
      final String id = match.group(1)!;
      spans.add(
        JournalTextSpan(text: '>>$id', url: 'https://$host/images/$id'),
      );
    } else if (match.group(2) != null) {
      spans.add(JournalTextSpan(text: match.group(2)!, url: match.group(3)));
    } else if (match.group(4) != null) {
      spans.add(JournalTextSpan(text: match.group(4)!, url: match.group(4)));
    }
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(JournalTextSpan(text: text.substring(cursor)));
  }
  // Normalize whitespace without losing link boundaries.
  final List<JournalTextSpan> result = [];
  for (final JournalTextSpan span in spans) {
    String value = span.text.replaceAll(RegExp(r'\s+'), ' ');
    if (result.isEmpty) value = value.trimLeft();
    if (value.isEmpty) continue;
    if (result.isNotEmpty && result.last.url == span.url) {
      final JournalTextSpan last = result.removeLast();
      result.add(JournalTextSpan(text: last.text + value, url: last.url));
    } else {
      result.add(JournalTextSpan(text: value, url: span.url));
    }
  }
  while (result.isNotEmpty) {
    final JournalTextSpan last = result.last;
    final String trimmed = last.text.trimRight();
    if (trimmed.isNotEmpty) {
      result[result.length - 1] = JournalTextSpan(text: trimmed, url: last.url);
      break;
    }
    result.removeLast();
  }
  return result;
}

Future<WikiArticle?> _fallbackWikiArticle({
  required String tag,
  WikiClient? wikiClient,
}) async {
  final WikiClient client = wikiClient ?? WikiClient();
  final List<WikiSite> fallbacks = wikiSites
      .where((site) => site.id == 'wikifur-en' || site.id == 'wikipedia-en')
      .toList();
  for (final WikiSite site in fallbacks) {
    final List<WikiSearchResult> results;
    try {
      results = await client.search(site, tag);
    } on Object catch (_) {
      continue;
    }
    if (results.isEmpty) continue;
    try {
      return await client.fetchArticle(site, results.first.title);
    } on Object catch (_) {
      continue;
    }
  }
  return null;
}

String _wikiHostName(String host) {
  final String trimmed = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty) {
    return uri.host.replaceFirst(RegExp(r'^www\.'), '');
  }
  return trimmed.split('/').first.replaceFirst(RegExp(r'^www\.'), '');
}

extension<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
