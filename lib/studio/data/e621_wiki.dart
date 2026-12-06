import 'package:collection/collection.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:e1547/wiki/wiki.dart' as e621;

/// The e621 wiki article URL for a title (the feed-mark key
/// when the article is downloaded).
String e621WikiArticleUrl(String title) =>
    'https://e621.net/wiki_pages/${Uri.encodeComponent(title)}';

/// Example post ids named by DText `thumb #123` lines, in page
/// order and deduplicated. The reader renders these as the
/// page's example-post grid.
List<int> dtextExamplePostIds(String dtext) {
  final List<int> ids = [];
  for (final RegExpMatch match in RegExp(
    r'\bthumb\s+#(\d+)\b',
    multiLine: true,
    caseSensitive: false,
  ).allMatches(dtext)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id != null && !ids.contains(id)) ids.add(id);
  }
  return ids;
}

/// The e621 wiki page for a tag, resolved by exact tag name.
/// [sourceHost] records which Danbooru-family Gallery source the
/// reader should use for example/recent posts and View all; the
/// wiki itself is always e621's.
Future<WikiArticle?> fetchE621WikiArticle({
  required e621.WikiClient client,
  required String tag,
  String sourceHost = 'e621.net',
}) async {
  final String trimmed = tag.trim();
  if (trimmed.isEmpty) return null;
  final List<e621.Wiki> pages;
  try {
    pages = await client.page(query: {'search[title]': trimmed, 'limit': '10'});
  } on Object catch (_) {
    return null;
  }
  String normalized(String value) =>
      value.trim().toLowerCase().replaceAll('_', ' ');
  final e621.Wiki? page = pages
      .where((page) => normalized(page.title) == normalized(trimmed))
      .firstOrNull;
  if (page == null) return null;
  return WikiArticle(
    title: page.title,
    wikiName: 'e621 Wiki',
    articleUrl: e621WikiArticleUrl(page.title),
    blocks: dtextToBlocks(page.body, sourceHost: sourceHost),
    sourceKind: 'e621',
    tag: page.title,
    sourceHost: sourceHost,
    examplePostIds: dtextExamplePostIds(page.body),
  );
}

/// Converts e621 DText to journal blocks, preserving every
/// hyperlink as a linked span:
///
/// - `[[tag]]` / `[[tag|label]]` → e621 wiki link;
/// - `"text":url` and bare URLs → that URL;
/// - `>>123` / `>>123s` → the post link on [sourceHost];
/// - headings, bullets and table cells keep their links too.
/// - `thumb #123` lines are not text blocks; their ids are
///   exposed separately by [dtextExamplePostIds] for the
///   reader's example-post grid.
List<JournalBlock> dtextToBlocks(
  String dtext, {
  String sourceHost = 'e621.net',
}) {
  final List<JournalBlock> blocks = [];
  final List<String> lines = dtext.split('\n');
  int index = 0;
  final List<String> paragraph = [];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final List<JournalTextSpan> spans = dtextInlineSpans(
      paragraph.join(' '),
      sourceHost: sourceHost,
    );
    if (spans.isNotEmpty) {
      blocks.add(
        JournalBlock.text(spans.map((span) => span.text).join(), spans: spans),
      );
    }
    paragraph.clear();
  }

  while (index < lines.length) {
    final String line = lines[index].trim();
    index++;
    if (line.isEmpty) {
      flushParagraph();
      continue;
    }
    if (line.startsWith('[section') ||
        line.startsWith('[/section') ||
        line == '+++' ||
        RegExp(r'^thumb\s+#\d+', caseSensitive: false).hasMatch(line)) {
      flushParagraph();
      continue;
    }
    final RegExpMatch? header = RegExp(r'^h([1-6])\.\s*(.*)$').firstMatch(line);
    if (header != null) {
      flushParagraph();
      final List<JournalTextSpan> spans = dtextInlineSpans(
        header.group(2) ?? '',
        sourceHost: sourceHost,
      );
      if (spans.isNotEmpty) {
        blocks.add(
          JournalBlock.heading(
            spans.map((span) => span.text).join(),
            level: int.parse(header.group(1)!),
            spans: spans,
          ),
        );
      }
      continue;
    }
    if (line.startsWith('[table]') || line.startsWith('[ltable]')) {
      flushParagraph();
      final bool ltable = line.startsWith('[ltable]');
      final List<String> tableLines = [];
      final String close = ltable ? '[/ltable]' : '[/table]';
      final String rest = line
          .substring(ltable ? '[ltable]'.length : '[table]'.length)
          .trim();
      if (rest.isNotEmpty) tableLines.add(rest);
      while (index < lines.length) {
        final String tableLine = lines[index].trim();
        index++;
        if (tableLine.contains(close)) {
          final String before = tableLine
              .substring(0, tableLine.indexOf(close))
              .trim();
          if (before.isNotEmpty) tableLines.add(before);
          break;
        }
        tableLines.add(tableLine);
      }
      final JournalBlock? table = ltable
          ? _ltableToBlock(tableLines, sourceHost: sourceHost)
          : _dtextTableToBlock(tableLines, sourceHost: sourceHost);
      if (table != null) blocks.add(table);
      continue;
    }
    final RegExpMatch? bullet = RegExp(r'^(\*+)\s+(.*)$').firstMatch(line);
    if (bullet != null) {
      flushParagraph();
      final int depth = bullet.group(1)!.length - 1;
      final List<JournalTextSpan> spans = dtextInlineSpans(
        bullet.group(2) ?? '',
        sourceHost: sourceHost,
      );
      if (spans.isNotEmpty) {
        final List<JournalTextSpan> prefixed = [
          JournalTextSpan(text: '${'  ' * depth}• '),
          ...spans,
        ];
        blocks.add(
          JournalBlock.text(
            prefixed.map((span) => span.text).join(),
            spans: prefixed,
          ),
        );
      }
      continue;
    }
    if (line.startsWith('- ')) {
      flushParagraph();
      final String rest = line.substring(2).trim();
      final String? linkUrl = _dtextStandaloneLink(rest);
      if (linkUrl != null) {
        blocks.add(
          JournalBlock.link(
            url: linkUrl,
            title: dtextInlineText(rest, sourceHost: sourceHost),
          ),
        );
      } else {
        final List<JournalTextSpan> spans = dtextInlineSpans(
          rest,
          sourceHost: sourceHost,
        );
        if (spans.isNotEmpty) {
          final List<JournalTextSpan> prefixed = [
            const JournalTextSpan(text: '• '),
            ...spans,
          ];
          blocks.add(
            JournalBlock.text(
              prefixed.map((span) => span.text).join(),
              spans: prefixed,
            ),
          );
        }
      }
      continue;
    }
    final String? linkUrl = _dtextStandaloneLink(line);
    if (linkUrl != null) {
      flushParagraph();
      blocks.add(
        JournalBlock.link(
          url: linkUrl,
          title: dtextInlineText(line, sourceHost: sourceHost),
        ),
      );
      continue;
    }
    paragraph.add(line);
  }
  flushParagraph();
  return blocks;
}

JournalBlock? _dtextTableToBlock(
  List<String> lines, {
  required String sourceHost,
}) {
  final String joined = lines
      .join(' ')
      .replaceAll(RegExp(r'\[(/?)(thead|tbody)\]', caseSensitive: false), '');
  final List<List<String>> rows = [];
  final List<List<List<JournalTextSpan>>> cellSpans = [];
  bool hasHeader = false;
  for (final RegExpMatch row in RegExp(
    r'\[tr\](.*?)\[/tr\]',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(joined)) {
    final String rowText = row.group(1) ?? '';
    final List<String> cells = [];
    final List<List<JournalTextSpan>> spansRow = [];
    bool rowIsHeader = false;
    for (final RegExpMatch cell in RegExp(
      r'\[(th|td)\](.*?)\[/\1\]',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(rowText)) {
      if (cell.group(1)?.toLowerCase() == 'th') rowIsHeader = true;
      final List<JournalTextSpan> spans = dtextInlineSpans(
        cell.group(2) ?? '',
        sourceHost: sourceHost,
      );
      cells.add(spans.map((span) => span.text).join());
      spansRow.add(spans);
    }
    if (cells.isEmpty) continue;
    if (rows.isEmpty && rowIsHeader) hasHeader = true;
    rows.add(cells);
    cellSpans.add(spansRow);
  }
  if (rows.isEmpty) return null;
  return JournalBlock.table(rows, hasHeader: hasHeader, cellSpans: cellSpans);
}

JournalBlock? _ltableToBlock(List<String> lines, {required String sourceHost}) {
  final List<List<String>> rows = [];
  final List<List<List<JournalTextSpan>>> cellSpans = [];
  for (final String line in lines) {
    if (line.trim().isEmpty) continue;
    final List<List<JournalTextSpan>> spansRow = line
        .split(RegExp(r'(?<!\\)\|'))
        .map(
          (cell) => dtextInlineSpans(
            cell.replaceAll(r'\|', '|').trim(),
            sourceHost: sourceHost,
          ),
        )
        .toList();
    rows.add(
      spansRow.map((cell) => cell.map((span) => span.text).join()).toList(),
    );
    cellSpans.add(spansRow);
  }
  if (rows.isEmpty) return null;
  return JournalBlock.table(rows, cellSpans: cellSpans);
}

String? _dtextStandaloneLink(String line) {
  final String trimmed = line.trim();
  final RegExpMatch? quoted = RegExp(
    r'^"[^"]+":(\S+?)(?:[.,;:!?])?$',
  ).firstMatch(trimmed);
  if (quoted != null) return quoted.group(1);
  final RegExpMatch? bare = RegExp(
    r'^(https?://\S+?)(?:[.,;:!?])?$',
  ).firstMatch(trimmed);
  if (bare != null) return bare.group(1);
  return null;
}

/// Plain-text form of DText inline markup, derived from the
/// linked spans so text and links can never disagree.
String dtextInlineText(String text, {String sourceHost = 'e621.net'}) =>
    dtextInlineSpans(
      text,
      sourceHost: sourceHost,
    ).map((span) => span.text).join().trim();

/// Parses DText inline markup into linked spans. Formatting
/// tags are removed; wiki links, textile links, bare URLs and
/// post references become hyperlinks.
List<JournalTextSpan> dtextInlineSpans(
  String text, {
  String sourceHost = 'e621.net',
}) {
  final List<JournalTextSpan> spans = [];
  int cursor = 0;

  void addPlain(String value) {
    final String cleaned = _stripDtextFormatting(value);
    if (cleaned.isNotEmpty) spans.add(JournalTextSpan(text: cleaned));
  }

  final RegExp pattern = RegExp(
    r'\[\[([^\]|]+)(?:\|([^\]]+))?\]\]|"([^"]+)":(\S+?)(?=\s|$|[.,;:!?](?:\s|$))|>>(\d+)s?\b|(https?://\S+?)(?=\s|$|[.,;:!?](?:\s|$))',
  );
  for (final RegExpMatch match in pattern.allMatches(text)) {
    if (match.start > cursor) addPlain(text.substring(cursor, match.start));
    if (match.group(1) != null) {
      final String target = match.group(1)!.trim();
      final String label = (match.group(2) ?? target.replaceAll('_', ' '))
          .trim();
      spans.add(
        JournalTextSpan(
          text: _stripDtextFormatting(label),
          url:
              'https://e621.net/wiki_pages/${Uri.encodeComponent(target.replaceAll(' ', '_'))}',
        ),
      );
    } else if (match.group(3) != null) {
      spans.add(
        JournalTextSpan(
          text: _stripDtextFormatting(match.group(3)!),
          url: match.group(4),
        ),
      );
    } else if (match.group(5) != null) {
      final String id = match.group(5)!;
      spans.add(
        JournalTextSpan(text: '>>$id', url: 'https://$sourceHost/posts/$id'),
      );
    } else if (match.group(6) != null) {
      final String url = match.group(6)!;
      spans.add(JournalTextSpan(text: url, url: url));
    }
    cursor = match.end;
  }
  if (cursor < text.length) addPlain(text.substring(cursor));
  return _normalizeDtextSpans(spans);
}

String _stripDtextFormatting(String text) {
  String result = text.replaceAll(
    RegExp(
      r'\[(/?)(b|i|u|s|sup|sub|spoiler|quote|code|section|color[^\]]*|size[^\]]*)\]',
      caseSensitive: false,
    ),
    '',
  );
  return result.replaceAll(
    RegExp(r'\[[a-z/][^\]]*\]', caseSensitive: false),
    '',
  );
}

List<JournalTextSpan> _normalizeDtextSpans(List<JournalTextSpan> raw) {
  final List<JournalTextSpan> result = [];
  for (final JournalTextSpan span in raw) {
    String text = span.text.replaceAll(RegExp(r'\s+'), ' ');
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
