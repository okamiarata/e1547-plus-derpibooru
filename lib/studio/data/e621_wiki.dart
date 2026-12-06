import 'package:collection/collection.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:e1547/wiki/wiki.dart' as e621;

/// The e621 wiki, as the Gallery's tag wiki (Part C):
///
/// - Fetch: the app's existing e621 wiki client
///   (`client.wikis`, `lib/wiki/`) through
///   `GET /wiki_pages.json?search[title]=<tag>` — see
///   [fetchE621WikiArticle]. The page is resolved BY TAG NAME,
///   never by numeric id: `/wiki_pages/1148` is the "mammal"
///   page, and an id says nothing about which tag it belongs
///   to (verified live 2026-12-06 — the search for `mammal`
///   returns the page titled `mammal`, id 1148).
/// - Body: DText, converted to journal blocks by
///   [dtextToBlocks] so the article renders in the block
///   reader (and downloads offline like any wiki article).
/// - Tables: the live `mammal` page carries no table, so the
///   `[table]` / `[ltable]` paths below are tested on a
///   synthetic fixture only, against the DText grammar in
///   `lib/markup/` (`[table][tr][th]/[td]`, `[ltable]` pipe
///   rows) — not on a live page.

/// The e621 wiki article URL for a title (the feed-mark key
/// when the article is downloaded).
String e621WikiArticleUrl(String title) =>
    'https://e621.net/wiki_pages/${Uri.encodeComponent(title)}';

/// The e621 wiki page for a tag, resolved by tag name through
/// `GET /wiki_pages.json?search[title]=<tag>` (the existing
/// e621 wiki client — the same client the Gallery tag prompt
/// uses, so the base URL is the current source's, e621 or
/// blep.art, with the app's user agent).
///
/// The search is a substring match, so the result is the first
/// page whose title matches the tag exactly (case-insensitive,
/// `_` and ` ` normalized). Anything else is no page at all:
/// a search that returns one page with a different title (the
/// search matched a substring) is NOT the tag's page — the
/// resolver never guesses. Null when no page matches, or when
/// the fetch fails: a tag with no wiki page is a normal result,
/// never an error.
Future<WikiArticle?> fetchE621WikiArticle({
  required e621.WikiClient client,
  required String tag,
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
    blocks: dtextToBlocks(page.body),
  );
}

/// Converts e621 DText to journal blocks (the subset wiki
/// pages use):
///
/// - `h1.`–`h6.` lines → heading blocks;
/// - blank-line-separated paragraphs → text blocks (inline
///   DText is flattened by [_dtextInlineText]: `[b]` / `[i]` /
///   `[u]` / `[sup]` / `[s]` tags drop, `[[tag]]` and
///   `[[tag|label]]` keep the label, `"text":url` keeps the
///   text — a paragraph that is ONLY one `"text":url` link
///   becomes a link block);
/// - `*` lines (`**` nested) and `- ` lines → text blocks with
///   indentation and a bullet;
/// - `[table]`…`[/table]` (`[tr]` rows, `[th]` / `[td]` cells)
///   and `[ltable]` pipe rows → table blocks (first row is the
///   header when it uses `[th]` / is the pipe header row);
/// - `thumb #123` thumbnail lines, `[section]` markers and
///   `+++` rules are skipped — they are post embeds and
///   layout, not article text.
///
/// Unknown markup is flattened to its text, never thrown on.
List<JournalBlock> dtextToBlocks(String dtext) {
  final List<JournalBlock> blocks = [];
  final List<String> lines = dtext.split('\n');
  int index = 0;
  final List<String> paragraph = [];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    final String text = _dtextInlineText(paragraph.join(' '));
    if (text.isNotEmpty) blocks.add(JournalBlock.text(text));
    paragraph.clear();
  }

  while (index < lines.length) {
    final String raw = lines[index];
    final String line = raw.trim();
    index++;
    if (line.isEmpty) {
      flushParagraph();
      continue;
    }
    // Section markers, horizontal rules and post-thumbnail
    // lines are layout / embeds, not article text.
    if (line.startsWith('[section') ||
        line.startsWith('[/section') ||
        line == '+++' ||
        line.startsWith('thumb #')) {
      flushParagraph();
      continue;
    }
    final RegExpMatch? header = RegExp(r'^h([1-6])\.\s*(.*)$').firstMatch(line);
    if (header != null) {
      flushParagraph();
      final String text = _dtextInlineText(header.group(2) ?? '');
      if (text.isNotEmpty) {
        blocks.add(
          JournalBlock.heading(text, level: int.parse(header.group(1)!)),
        );
      }
      continue;
    }
    if (line.startsWith('[table]') || line.startsWith('[ltable]')) {
      flushParagraph();
      final bool ltable = line.startsWith('[ltable]');
      final List<String> tableLines = [];
      final String close = ltable ? '[/ltable]' : '[/table]';
      // The opening tag may share its line with the first row.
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
          ? _ltableToBlock(tableLines)
          : _dtextTableToBlock(tableLines);
      if (table != null) blocks.add(table);
      continue;
    }
    final RegExpMatch? bullet = RegExp(r'^(\*+)\s+(.*)$').firstMatch(line);
    if (bullet != null) {
      flushParagraph();
      final int depth = bullet.group(1)!.length - 1;
      final String text = _dtextInlineText(bullet.group(2) ?? '');
      if (text.isNotEmpty) {
        blocks.add(JournalBlock.text('${'  ' * depth}• $text'));
      }
      continue;
    }
    if (line.startsWith('- ')) {
      flushParagraph();
      final String rest = line.substring(2).trim();
      final String? linkUrl = _dtextStandaloneLink(rest);
      if (linkUrl != null) {
        blocks.add(
          JournalBlock.link(url: linkUrl, title: _dtextInlineText(rest)),
        );
      } else {
        final String text = _dtextInlineText(rest);
        if (text.isNotEmpty) blocks.add(JournalBlock.text('• $text'));
      }
      continue;
    }
    // A paragraph that is only one link becomes a link block.
    final String? linkUrl = _dtextStandaloneLink(line);
    if (linkUrl != null) {
      flushParagraph();
      blocks.add(
        JournalBlock.link(url: linkUrl, title: _dtextInlineText(line)),
      );
      continue;
    }
    paragraph.add(line);
  }
  flushParagraph();
  return blocks;
}

/// A `[table]` block as a table block: `[tr]` rows, `[th]` /
/// `[td]` cells. The first row is the header when it uses
/// `[th]`. `[thead]` / `[tbody]` wrappers are stripped first.
JournalBlock? _dtextTableToBlock(List<String> lines) {
  final String joined = lines
      .join(' ')
      .replaceAll(RegExp(r'\[(/?)(thead|tbody)\]', caseSensitive: false), '');
  final List<List<String>> rows = [];
  bool hasHeader = false;
  for (final RegExpMatch row in RegExp(
    r'\[tr\](.*?)\[/tr\]',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(joined)) {
    final String rowText = row.group(1) ?? '';
    final List<String> cells = [];
    bool rowIsHeader = false;
    for (final RegExpMatch cell in RegExp(
      r'\[(th|td)\](.*?)\[/\1\]',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(rowText)) {
      if (cell.group(1)?.toLowerCase() == 'th') rowIsHeader = true;
      cells.add(_dtextInlineText(cell.group(2) ?? ''));
    }
    if (cells.isEmpty) continue;
    if (rows.isEmpty && rowIsHeader) hasHeader = true;
    rows.add(cells);
  }
  if (rows.isEmpty) return null;
  return JournalBlock.table(rows, hasHeader: hasHeader);
}

/// An `[ltable]` block as a table block: one row per line,
/// cells split on unescaped `|` — the first line is the header
/// row (the DText grammar synthesises it as `[th]` cells).
JournalBlock? _ltableToBlock(List<String> lines) {
  final List<List<String>> rows = [];
  for (final String line in lines) {
    if (line.trim().isEmpty) continue;
    final List<String> cells = line
        .split(RegExp(r'(?<!\\)\|'))
        .map((cell) => _dtextInlineText(cell.replaceAll(r'\|', '|').trim()))
        .toList();
    if (cells.isEmpty) continue;
    rows.add(cells);
  }
  if (rows.isEmpty) return null;
  return JournalBlock.table(rows);
}

/// The link URL when [line] is exactly one DText link
/// (`"text":url` or a bare URL), else null. A trailing
/// sentence punctuation (`.`, `,`, `;` …) is not part of the
/// URL — the link in prose ends at the punctuation.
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

/// Flattens DText inline markup to plain text: formatting tags
/// drop, `[[tag]]` / `[[tag|label]]` keep the label (or the tag
/// name, underscores as spaces), `"text":url` keeps the text,
/// `>>123` post links drop.
String _dtextInlineText(String text) {
  String result = text;
  // Wiki links first (they contain brackets the tag stripper
  // would eat): [[target|label]] → label, [[target]] → target.
  result = result.replaceAllMapped(
    RegExp(r'\[\[([^\]|]+)(?:\|([^\]]+))?\]\]'),
    (match) {
      final String? label = match.group(2);
      if (label != null && label.isNotEmpty) return label;
      return (match.group(1) ?? '').replaceAll('_', ' ');
    },
  );
  // Textile links: "text":url → text. A trailing sentence
  // punctuation is not part of the URL (see
  // [_dtextStandaloneLink]).
  result = result.replaceAllMapped(
    RegExp(r'"([^"]+)":\S+?(?=\s|$|[.,;:!?](?:\s|$))'),
    (match) => match.group(1) ?? '',
  );
  // Formatting and structural tags drop, keeping their text.
  result = result.replaceAll(
    RegExp(
      r'\[(/?)(b|i|u|s|sup|sub|spoiler|quote|code|section|color[^\]]*|size[^\]]*)\]',
      caseSensitive: false,
    ),
    '',
  );
  // Any other bracket tag drops too (unknown DText tags are
  // markup, not article text).
  result = result.replaceAll(
    RegExp(r'\[[a-z/][^\]]*\]', caseSensitive: false),
    '',
  );
  // Post links (>>1234) drop.
  result = result.replaceAll(RegExp(r'>>\d+s?'), '');
  return result.replaceAll(RegExp(r'\s+'), ' ').trim();
}
