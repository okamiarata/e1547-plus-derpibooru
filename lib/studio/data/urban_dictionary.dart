import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki_article.dart';

/// One Urban Dictionary definition. Votes are deliberately not
/// modeled for ordering: sampled API responses returned zero for
/// both counters, so definitions stay in API order.
class UrbanDictionaryEntry {
  const UrbanDictionaryEntry({
    required this.word,
    required this.definition,
    required this.example,
    required this.author,
    required this.permalink,
    this.writtenOn,
    this.defId,
    this.imageUrls = const [],
    this.soundUrls = const [],
  });

  factory UrbanDictionaryEntry.fromJson(Map<String, dynamic> json) =>
      UrbanDictionaryEntry(
        word: json['word'] as String? ?? '',
        definition: json['definition'] as String? ?? '',
        example: json['example'] as String? ?? '',
        author: json['author'] as String? ?? '',
        permalink: json['permalink'] as String? ?? '',
        writtenOn: DateTime.tryParse(json['written_on'] as String? ?? ''),
        defId: (json['defid'] as num?)?.toInt(),
        imageUrls: _stringList(json['image_urls'] ?? json['imageUrls']),
        soundUrls: _stringList(json['sound_urls'] ?? json['soundUrls']),
      );

  final String word;
  final String definition;
  final String example;
  final String author;
  final String permalink;
  final DateTime? writtenOn;
  final int? defId;
  final List<String> imageUrls;
  final List<String> soundUrls;
}

List<String> _stringList(Object? raw) => raw is List
    ? raw.whereType<String>().where((value) => value.isNotEmpty).toList()
    : const [];

String urbanDictionaryTermUrl(String term) =>
    'https://www.urbandictionary.com/define.php?term=${Uri.encodeQueryComponent(term.trim())}';

String? urbanDictionaryTermFromUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase().replaceFirst(
    RegExp(r'^www\.'),
    '',
  );
  if (host != 'urbandictionary.com') return null;
  if (uri.pathSegments.isEmpty || uri.pathSegments.first != 'define.php') {
    return null;
  }
  final String? term = uri.queryParameters['term']?.trim();
  return term == null || term.isEmpty ? null : term;
}

/// Parses the public define endpoint response.
List<UrbanDictionaryEntry> parseUrbanDictionaryJson(Map<String, dynamic> json) {
  final Object? list = json['list'];
  if (list is! List) return const [];
  return list
      .whereType<Map<String, dynamic>>()
      .map(UrbanDictionaryEntry.fromJson)
      .where((entry) => entry.word.isNotEmpty || entry.definition.isNotEmpty)
      .toList();
}

/// Converts `[word]` cross-links in Urban Dictionary text to
/// linked spans that open the term inside the app.
List<JournalTextSpan> urbanDictionarySpans(String text) {
  final List<JournalTextSpan> spans = [];
  int cursor = 0;
  for (final RegExpMatch match in RegExp(r'\[([^\]]+)\]').allMatches(text)) {
    if (match.start > cursor) {
      spans.add(JournalTextSpan(text: text.substring(cursor, match.start)));
    }
    final String term = match.group(1)!.trim();
    spans.add(JournalTextSpan(text: term, url: urbanDictionaryTermUrl(term)));
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(JournalTextSpan(text: text.substring(cursor)));
  }
  return _normalizeUrbanSpans(spans);
}

String urbanDictionaryPlainText(String text) =>
    urbanDictionarySpans(text).map((span) => span.text).join().trim();

List<JournalTextSpan> _normalizeUrbanSpans(List<JournalTextSpan> raw) {
  final List<JournalTextSpan> result = [];
  for (final JournalTextSpan span in raw) {
    String text = span.text.replaceAll(RegExp(r'[ \t]+'), ' ');
    if (result.isEmpty) text = text.trimLeft();
    if (text.isEmpty) continue;
    if (result.isNotEmpty && result.last.url == span.url) {
      final JournalTextSpan last = result.removeLast();
      result.add(JournalTextSpan(text: last.text + text, url: last.url));
    } else {
      result.add(JournalTextSpan(text: text, url: span.url));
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

List<JournalBlock> urbanDictionaryBlocks(List<UrbanDictionaryEntry> entries) {
  final List<JournalBlock> blocks = [];
  for (int i = 0; i < entries.length; i++) {
    final UrbanDictionaryEntry entry = entries[i];
    if (i > 0) blocks.add(JournalBlock.heading(entry.word, level: 3));
    for (final String paragraph in entry.definition.split(RegExp(r'\n\s*\n'))) {
      final List<JournalTextSpan> spans = urbanDictionarySpans(
        paragraph.replaceAll('\n', ' '),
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
    if (entry.example.trim().isNotEmpty) {
      final List<JournalTextSpan> spans = [
        const JournalTextSpan(text: 'Example: '),
        ...urbanDictionarySpans(entry.example.replaceAll('\n', ' ')),
      ];
      blocks.add(
        JournalBlock.text(spans.map((span) => span.text).join(), spans: spans),
      );
    }
    for (final String image in entry.imageUrls) {
      blocks.add(JournalBlock.image(kind: 'url', value: image));
    }
    for (final String sound in entry.soundUrls) {
      blocks.add(JournalBlock.video(url: sound));
    }
    final List<String> meta = [
      if (entry.author.isNotEmpty) 'by ${entry.author}',
      if (entry.writtenOn != null)
        '${entry.writtenOn!.year}-${entry.writtenOn!.month.toString().padLeft(2, '0')}-${entry.writtenOn!.day.toString().padLeft(2, '0')}',
    ];
    if (meta.isNotEmpty) blocks.add(JournalBlock.text(meta.join(' • ')));
    if (entry.permalink.isNotEmpty) {
      blocks.add(
        JournalBlock.link(url: entry.permalink, title: 'Urban Dictionary'),
      );
    }
  }
  return blocks;
}

class UrbanDictionaryClient {
  UrbanDictionaryClient({Dio? dio}) : _dio = dio ?? _defaultDio();

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  final Dio _dio;

  Future<List<UrbanDictionaryEntry>> define(String term, {int page = 1}) async {
    final String trimmed = term.trim();
    if (trimmed.isEmpty) return const [];
    final Response<Map<String, dynamic>> response = await _dio
        .get<Map<String, dynamic>>(
          'https://api.urbandictionary.com/v0/define',
          queryParameters: {'term': trimmed, if (page > 1) 'page': page},
        );
    final Map<String, dynamic>? data = response.data;
    return data == null ? const [] : parseUrbanDictionaryJson(data);
  }

  Future<WikiArticle?> fetchArticle(String term, {int page = 1}) async {
    final List<UrbanDictionaryEntry> entries = await define(term, page: page);
    if (entries.isEmpty) return null;
    final String title = entries.first.word.isEmpty
        ? term.trim()
        : entries.first.word;
    return WikiArticle(
      title: title,
      wikiName: 'Urban Dictionary',
      articleUrl: urbanDictionaryTermUrl(title),
      blocks: urbanDictionaryBlocks(entries),
      sourceKind: 'urban-dictionary',
      tag: title,
      sourceHost: 'urbandictionary.com',
    );
  }
}
