import 'package:e1547/shared/data/l10n.dart';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// getfursu.it is a maker/studio directory, not a photo gallery:
/// its textual data is CC BY-SA 4.0, while the suit photos it
/// shows are served by Scritch/FurTrack under agreements with
/// that site. FluffyHoofs therefore reads it as a Wikis source
/// (searchable creator fiches with attribution) and deliberately
/// does not turn creators into Gallery pools or copy their
/// photos. The same directory can feed Services providers in
/// task 5 later; this adapter does not start that work.
const String getFursuitHomeUrl = 'https://getfursu.it/';
const String getFursuitCreatorsDataUrl =
    'https://raw.githubusercontent.com/veelkoov/fuzzrake-data/master/creators.json';
const String getFursuitCreatorIdsDataUrl =
    'https://raw.githubusercontent.com/veelkoov/fuzzrake-data/master/creator_ids.json';
const String getFursuitCreatorBaseUrl = 'https://getfursu.it/c/';
const String getFursuitLicenseUrl =
    'https://creativecommons.org/licenses/by-sa/4.0/';

String getFursuitCreatorUrl(String creatorId) =>
    '$getFursuitCreatorBaseUrl${Uri.encodeComponent(creatorId.trim())}';

String? getFursuitCreatorIdFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase().replaceFirst(
    RegExp(r'^www\.'),
    '',
  );
  if (host != 'getfursu.it') return null;
  if (uri.pathSegments.length < 2 || uri.pathSegments.first != 'c') {
    return null;
  }
  final String id = Uri.decodeComponent(uri.pathSegments[1]).trim();
  return id.isEmpty ? null : id;
}

String _clean(String value) => value.replaceAll(RegExp(r'\s+'), ' ').trim();

String _fold(String value) {
  const Map<String, String> replacements = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };
  String result = value.toLowerCase();
  replacements.forEach((from, to) => result = result.replaceAll(from, to));
  return result;
}

/// Searches the public CC BY-SA data snapshot. The website
/// list itself is HTMX-paginated (25 expanded fiches per page),
/// so filtering the snapshot locally is lighter and complete;
/// opening a result still reads the current creator fiche.
List<WikiSearchResult> parseGetFursuitDatasetSearch(
  Object? creatorsData,
  Object? creatorIdsData,
  String query,
  WikiSite site,
) {
  final String trimmed = query.trim();
  if (trimmed.isEmpty || creatorsData is! List) return const [];
  final Map<int, List<String>> aliases = {};
  if (creatorIdsData is List) {
    for (final Object? item in creatorIdsData) {
      if (item is! Map) continue;
      final int? owner = (item['owner_creator_id'] as num?)?.toInt();
      final String alias = _clean(item['creator_id']?.toString() ?? '');
      if (owner != null && alias.isNotEmpty) {
        aliases.putIfAbsent(owner, () => []).add(alias);
      }
    }
  }
  final List<String> terms = _fold(
    trimmed,
  ).split(RegExp(r'\s+')).where((term) => term.isNotEmpty).toList();
  final List<({int score, WikiSearchResult result})> scored = [];

  String field(Map<dynamic, dynamic> creator, String key) =>
      _clean(creator[key]?.toString() ?? '');

  for (final Object? item in creatorsData) {
    if (item is! Map) continue;
    final int? numericId = (item['id'] as num?)?.toInt();
    final String name = field(item, 'name');
    if (numericId == null || name.isEmpty) continue;
    String creatorId = field(item, 'creator_id');
    final List<String> creatorAliases = aliases[numericId] ?? const [];
    if (creatorId.isEmpty && creatorAliases.isNotEmpty) {
      creatorId = creatorAliases.firstWhere(
        (alias) => !RegExp(r'^M\d+$').hasMatch(alias),
        orElse: () => creatorAliases.first,
      );
    }
    if (creatorId.isEmpty) continue;

    final String location = [
      field(item, 'city'),
      field(item, 'state'),
      field(item, 'country'),
    ].where((value) => value.isNotEmpty).join(', ');
    final String summary = [
      if (location.isNotEmpty) location,
      if (field(item, 'since').isNotEmpty)
        'Crafting since ${field(item, 'since')}',
      if (field(item, 'inactive_reason').isNotEmpty)
        'Inactive: ${field(item, 'inactive_reason')}',
      if (field(item, 'intro').isNotEmpty) field(item, 'intro'),
      if (field(item, 'species_does').isNotEmpty)
        'Species: ${field(item, 'species_does')}',
    ].join(' • ');
    final String haystack = _fold(
      '$name ${field(item, 'formerly')} $creatorId '
      '${creatorAliases.join(' ')} $summary',
    );
    if (!terms.every(haystack.contains)) continue;
    final String foldedName = _fold(name);
    final String foldedQuery = _fold(trimmed);
    final int score =
        foldedName == foldedQuery || _fold(creatorId) == foldedQuery
        ? 0
        : foldedName.startsWith(foldedQuery)
        ? 1
        : foldedName.contains(foldedQuery)
        ? 2
        : 3;
    scored.add((
      score: score,
      result: WikiSearchResult(
        title: name,
        summary: summary.length > 300
            ? '${summary.substring(0, 297)}…'
            : summary,
        url: getFursuitCreatorUrl(creatorId),
        wiki: site,
        tag: creatorId,
        sourceHost: 'getfursu.it',
      ),
    ));
  }
  scored.sort((a, b) {
    final int byScore = a.score.compareTo(b.score);
    return byScore != 0
        ? byScore
        : a.result.title.toLowerCase().compareTo(b.result.title.toLowerCase());
  });
  return scored.take(10).map((entry) => entry.result).toList();
}

/// Converts one creator fiche to wiki blocks. Photos/videos are
/// removed on purpose (see the library comment); text, tables
/// and outbound links stay, followed by CC BY-SA attribution.
WikiArticle parseGetFursuitCreatorHtml(String html, String creatorId) {
  final dom.Document document = html_parser.parse(html);
  for (final dom.Element element in document.querySelectorAll(
    'header, footer, nav, form, button, select, input, textarea, '
    'script, style, noscript, svg, img, picture, video, iframe',
  )) {
    element.remove();
  }
  final dom.Element root =
      document.querySelector('main') ??
      document.body ??
      document.documentElement!;
  final List<JournalBlock> converted = wikiArticleBlocksFromHtml(
    root.outerHtml,
    baseUrl: getFursuitCreatorUrl(creatorId),
  );
  final List<JournalBlock> blocks = [];
  final Set<String> seen = {};
  for (final JournalBlock block in converted) {
    if (block.type == JournalBlockType.image ||
        block.type == JournalBlockType.video ||
        block.type == JournalBlockType.grid) {
      continue;
    }
    final String text = _clean(block.text);
    if (text.isEmpty && block.type == JournalBlockType.text) continue;
    if (text == 'Data outdated/inaccurate?' ||
        text.toLowerCase().startsWith('i am under 18') ||
        text.toLowerCase().startsWith('i am at least 18')) {
      continue;
    }
    final String key = '${block.type.name}:$text';
    if (text.isNotEmpty && !seen.add(key)) continue;
    blocks.add(block);
  }
  if (blocks.isEmpty) {
    throw WikiSearchException(
      'getfursu.it has no readable creator fiche for "$creatorId".',
    );
  }

  String title = '';
  for (final dom.Element heading in root.querySelectorAll('h1, h2, h3')) {
    final String text = _clean(heading.text);
    if (text.isNotEmpty && !text.toLowerCase().contains('getfursu')) {
      title = text;
      break;
    }
  }
  if (title.isEmpty) {
    final String documentTitle = _clean(
      document.querySelector('title')?.text ?? '',
    );
    title = documentTitle.contains(' - ')
        ? documentTitle.split(' - ').last.trim()
        : documentTitle;
  }
  if (title.isEmpty) title = creatorId;

  blocks.addAll([
    JournalBlock.heading('Attribution', level: 3),
    JournalBlock.text(
      'Creator data from getfursu.it, licensed under '
      'CC BY-SA 4.0. Adaptations must keep the same license.',
      spans: const [
        JournalTextSpan(text: 'Creator data from '),
        JournalTextSpan(text: 'getfursu.it', url: getFursuitHomeUrl),
        JournalTextSpan(text: ', licensed under '),
        JournalTextSpan(text: 'CC BY-SA 4.0', url: getFursuitLicenseUrl),
        JournalTextSpan(text: '. Adaptations must keep the same license.'),
      ],
    ),
    JournalBlock.link(
      url: getFursuitCreatorUrl(creatorId),
      title: 'Original creator fiche on getfursu.it',
    ),
  ]);

  return WikiArticle(
    title: title,
    wikiName: 'getfursu.it',
    articleUrl: getFursuitCreatorUrl(creatorId),
    blocks: blocks,
    sourceKind: 'getfursuit',
    tag: creatorId,
    sourceHost: 'getfursu.it',
  );
}

class GetFursuitClient {
  GetFursuitClient({Dio? dio})
    : _dio = dio ?? _defaultDio(),
      _injected = dio != null;

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  static Future<({Object? creators, Object? ids})>? _datasetCache;

  final Dio _dio;
  final bool _injected;

  Future<String> _fetch(String url) async {
    try {
      final Response<String> response = await _dio.get<String>(
        url,
        options: Options(responseType: ResponseType.plain),
      );
      final String? data = response.data;
      if (data == null || data.isEmpty) {
        throw const WikiSearchException('getfursu.it answered with no page.');
      }
      return data;
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      throw WikiSearchException(
        status == null
            ? 'Could not reach getfursu.it — check the connection.'
            : 'getfursu.it answered with HTTP $status.',
      );
    }
  }

  Future<Object?> _fetchJson(String url) async {
    try {
      final Response<dynamic> response = await _dio.get<dynamic>(url);
      return response.data;
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      throw WikiSearchException(
        status == null
            ? 'Could not reach getfursu.it data — check the connection.'
            : 'getfursu.it data answered with HTTP $status.',
      );
    }
  }

  Future<({Object? creators, Object? ids})> _dataset() async {
    final List<Object?> values = await Future.wait([
      _fetchJson(getFursuitCreatorsDataUrl),
      _fetchJson(getFursuitCreatorIdsDataUrl),
    ]);
    return (creators: values[0], ids: values[1]);
  }

  Future<List<WikiSearchResult>> search(WikiSite site, String query) async {
    final ({Object? creators, Object? ids}) dataset;
    if (_injected) {
      dataset = await _dataset();
    } else {
      _datasetCache ??= _dataset();
      try {
        dataset = await _datasetCache!;
      } on Object {
        _datasetCache = null;
        rethrow;
      }
    }
    return parseGetFursuitDatasetSearch(
      dataset.creators,
      dataset.ids,
      query,
      site,
    );
  }

  Future<WikiArticle> fetchArticle(String creatorId) async {
    final String trimmed = creatorId.trim();
    if (trimmed.isEmpty) {
      throw const WikiSearchException('No getfursu.it creator id to open.');
    }
    final String html = await _fetch(getFursuitCreatorUrl(trimmed));
    return parseGetFursuitCreatorHtml(html, trimmed);
  }
}
