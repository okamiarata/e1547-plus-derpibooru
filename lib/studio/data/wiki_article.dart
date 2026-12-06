import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// One wiki article as the reader shows it: the title, the
/// wiki it came from, the article link (the feed-mark key when
/// the article is downloaded), and the article body as journal
/// blocks — the same block engine the journals use, so a
/// downloaded article renders offline from its stored blocks.
///
/// Built by `WikiClient.fetchArticle` (MediaWiki `action=parse`
/// HTML), by the e621 wiki fetch (DText — see `e621_wiki.dart`)
/// and by the Philomena tag-info fallback (a tag description as
/// text blocks).
class WikiArticle {
  const WikiArticle({
    required this.title,
    required this.wikiName,
    required this.articleUrl,
    required this.blocks,
  });

  /// The article title.
  final String title;

  /// The wiki's display name (`WikiFur (English)`, `e621 Wiki`,
  /// `Derpibooru` for a Philomena tag description).
  final String wikiName;

  /// The article link — also the feed-mark key when the article
  /// is downloaded (see `FeedMark`).
  final String articleUrl;

  /// The body as blocks.
  final List<JournalBlock> blocks;

  /// The first CONTENT image of the article (the reader's 16:9
  /// header): the first image block whose URL is not site
  /// chrome ([isChromeImageUrl]) — a wiki logo, a social icon
  /// or a button badge never becomes the header. Null when the
  /// article carries no usable image.
  String? get headerImageUrl {
    for (final JournalBlock block in blocks) {
      if (block.type != JournalBlockType.image) continue;
      final String url = block.imageValue;
      if (url.isEmpty || isChromeImageUrl(url)) continue;
      return url;
    }
    return null;
  }
}

/// Whether a feed-mark key is a wiki article link (a saved
/// wiki download, not a feed item): a MediaWiki article URL
/// (`.../wiki/<Title>` on WikiFur, Wikipedia or Fandom), an
/// e621 wiki page (`e621.net/wiki_pages/<title>`), or a
/// Philomena tag page (`derpibooru.org/tags/<slug>` — the
/// Philomena "wiki" for a tag is its tag description). Used by
/// the wiki search's Saved section and the Gallery Wiki/Tags
/// page to pick the saved wiki marks out of all saved marks.
bool isWikiArticleUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.path.contains('/wiki/')) return true;
  if (uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'wiki_pages') {
    return true;
  }
  if (uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'tags' &&
      isPhilomenaHost(uri.host)) {
    return true;
  }
  return false;
}

/// Parses a MediaWiki `action=parse` response
/// (`prop=text&format=json`): the `parse.text['*']` HTML holds
/// the article body. Returns the article's blocks, or an empty
/// list when the response carries no HTML (a missing page
/// answers with an `error` instead — the caller throws for
/// that, see `WikiClient.fetchArticle`).
List<JournalBlock> wikiArticleBlocksFromParseJson(Map<String, dynamic> json) {
  final Object? parse = json['parse'];
  if (parse is! Map<String, dynamic>) return const [];
  final Object? text = parse['text'];
  final String? html;
  if (text is Map<String, dynamic>) {
    html = text['*'] as String?;
  } else if (text is String) {
    html = text;
  } else {
    html = null;
  }
  if (html == null || html.isEmpty) return const [];
  return wikiArticleBlocksFromHtml(html);
}

/// Converts MediaWiki article HTML to journal blocks:
///
/// - `h1`–`h6` → heading blocks (level from the tag);
/// - `p` → text blocks (inline links keep their text; a
///   paragraph that is ONLY one external link becomes a link
///   block, anything else stays plain text);
/// - `ul` / `ol` → one text block per item, nested with
///   indentation and a bullet / number;
/// - `img` → image blocks (URL kind; the `src` resolved
///   against [baseUrl] when relative — MediaWiki serves
///   protocol-relative `//upload.wikimedia.org/...` URLs, which
///   are completed to `https:`);
/// - `table` → table blocks (first row is the header when it
///   has `<th>` cells);
/// - infoboxes, navboxes, edit sections, references and other
///   chrome are dropped: tables whose class contains `infobox`,
///   `navbox`, `metadata`, `ambox` or `toc` are skipped, as are
///   `sup.reference` footnotes, `.mw-editsection` spans and
///   the `div.reflist` / `div.references` sections.
///
/// Unknown elements are ignored, never thrown on: an article
/// the converter cannot read renders as its paragraphs.
List<JournalBlock> wikiArticleBlocksFromHtml(String html, {String? baseUrl}) {
  final dom.Document document = html_parser.parse(html);
  final dom.Element? body = document.body;
  if (body == null) return const [];
  final List<JournalBlock> blocks = [];
  _convertChildren(body, blocks, baseUrl: baseUrl);
  return blocks;
}

void _convertChildren(
  dom.Element parent,
  List<JournalBlock> blocks, {
  String? baseUrl,
}) {
  for (final dom.Node node in parent.nodes) {
    if (node is! dom.Element) continue;
    _convertElement(node, blocks, baseUrl: baseUrl);
  }
}

void _convertElement(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
  int listDepth = 0,
  String? listMarker,
}) {
  final String tag = element.localName ?? '';
  switch (tag) {
    case 'h1':
    case 'h2':
    case 'h3':
    case 'h4':
    case 'h5':
    case 'h6':
      final String text = _cleanText(element);
      if (text.isNotEmpty) {
        blocks.add(
          JournalBlock.heading(text, level: int.parse(tag.substring(1))),
        );
      }
    case 'p':
      _convertParagraph(element, blocks, baseUrl: baseUrl);
    case 'ul':
    case 'ol':
      int index = 0;
      for (final dom.Node child in element.nodes) {
        if (child is! dom.Element || child.localName != 'li') continue;
        index++;
        final String marker = tag == 'ol' ? '$index.' : '•';
        _convertListItem(
          child,
          blocks,
          baseUrl: baseUrl,
          depth: listDepth,
          marker: marker,
        );
      }
    case 'li':
      _convertListItem(
        element,
        blocks,
        baseUrl: baseUrl,
        depth: listDepth,
        marker: listMarker ?? '•',
      );
    case 'table':
      final JournalBlock? table = _convertTable(element, baseUrl: baseUrl);
      if (table != null) blocks.add(table);
    case 'figure':
    case 'div':
      // An image on its own (a thumbnail `div.thumb` or a
      // `figure`): the image block, with its caption when the
      // figure carries one. Other divs are containers — their
      // children convert in place.
      final List<dom.Element> images = element.querySelectorAll('img').toList();
      final bool isThumb =
          (element.classes.contains('thumb') ||
              element.classes.contains('thumbinner') ||
              tag == 'figure') &&
          images.isNotEmpty;
      if (isThumb) {
        for (final dom.Element image in images) {
          final JournalBlock? block = _imageBlock(image, baseUrl: baseUrl);
          if (block != null) blocks.add(block);
        }
        // The figure's caption text is decorative — the image
        // block carries no caption here, and the caption is not
        // converted as a paragraph of its own.
      } else {
        _convertChildren(element, blocks, baseUrl: baseUrl);
      }
    case 'img':
      final JournalBlock? block = _imageBlock(element, baseUrl: baseUrl);
      if (block != null) blocks.add(block);
    case 'blockquote':
      final String text = _cleanText(element);
      if (text.isNotEmpty) blocks.add(JournalBlock.text(text));
    case 'pre':
      final String text = element.text.trim();
      if (text.isNotEmpty) blocks.add(JournalBlock.text(text));
    case 'hr':
      // A horizontal rule carries no content.
      break;
    default:
      // Sections, spans, asides and anything else: convert the
      // children in place (a `div.mw-parser-output` wrapper is
      // the common case — the article body itself).
      _convertChildren(element, blocks, baseUrl: baseUrl);
  }
}

/// One paragraph: plain text with its inline links' text kept,
/// or a link block when the paragraph is ONLY one link (a
/// "read more" / external link line). Images inside a paragraph
/// (an inline thumbnail) become image blocks after the text.
void _convertParagraph(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
}) {
  final List<dom.Element> images = element.querySelectorAll('img').toList();
  final String text = _cleanText(element);
  final List<dom.Element> links = element.querySelectorAll('a').toList();
  if (text.isEmpty && images.isEmpty) return;
  if (links.length == 1 &&
      text == _cleanText(links.single) &&
      _linkHref(links.single, baseUrl: baseUrl) != null) {
    blocks.add(
      JournalBlock.link(
        url: _linkHref(links.single, baseUrl: baseUrl)!,
        title: text,
      ),
    );
  } else if (text.isNotEmpty) {
    blocks.add(JournalBlock.text(text));
  }
  for (final dom.Element image in images) {
    final JournalBlock? block = _imageBlock(image, baseUrl: baseUrl);
    if (block != null) blocks.add(block);
  }
}

/// One list item as a text block, nested with indentation and
/// its bullet / number: `  • Sub-item`. A nested list inside
/// the item converts after it, one level deeper.
void _convertListItem(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
  int depth = 0,
  String marker = '•',
}) {
  final StringBuffer text = StringBuffer();
  for (final dom.Node node in element.nodes) {
    if (node is dom.Element &&
        (node.localName == 'ul' || node.localName == 'ol')) {
      continue;
    }
    text.write(_nodeText(node));
  }
  final String cleaned = _collapseWhitespace(text.toString());
  if (cleaned.isNotEmpty) {
    final String indent = '  ' * depth;
    blocks.add(JournalBlock.text('$indent$marker $cleaned'));
  }
  for (final dom.Node node in element.nodes) {
    if (node is! dom.Element) continue;
    if (node.localName == 'ul' || node.localName == 'ol') {
      _convertElement(node, blocks, baseUrl: baseUrl, listDepth: depth + 1);
    }
  }
}

/// One table as a table block: every row's cells as text, the
/// first row the header when it has `<th>` cells. Infoboxes,
/// navboxes and other chrome tables are skipped (they are
/// layout, not content — see the file doc).
JournalBlock? _convertTable(dom.Element element, {String? baseUrl}) {
  final String classes = element.classes.join(' ').toLowerCase();
  if (classes.contains('infobox') ||
      classes.contains('navbox') ||
      classes.contains('metadata') ||
      classes.contains('ambox') ||
      classes.contains('toc') ||
      classes.contains('vertical-navbox')) {
    return null;
  }
  final List<List<String>> rows = [];
  bool hasHeader = false;
  final List<dom.Element> rowElements = element.querySelectorAll('tr').toList();
  for (final dom.Element row in rowElements) {
    // A nested table's rows belong to the nested table, not
    // this one — only direct rows (a `tbody` / `thead` wrapper
    // is fine, its parent is still this table).
    dom.Element? table = row.parent;
    while (table != null && table.localName != 'table') {
      table = table.parent;
    }
    if (table != element) continue;
    final List<String> cells = [];
    bool rowIsHeader = false;
    for (final dom.Node cell in row.nodes) {
      if (cell is! dom.Element) continue;
      if (cell.localName == 'th') {
        rowIsHeader = true;
        cells.add(_cleanText(cell));
      } else if (cell.localName == 'td') {
        cells.add(_cleanText(cell));
      }
    }
    if (cells.isEmpty) continue;
    if (rows.isEmpty && rowIsHeader) hasHeader = true;
    rows.add(cells);
  }
  if (rows.isEmpty) return null;
  return JournalBlock.table(rows, hasHeader: hasHeader);
}

/// One `<img>` as an image block: the `src` (or `data-src`
/// for lazy images) resolved against [baseUrl], completed to
/// `https:` when protocol-relative. Chrome URLs are dropped
/// here, not in the header picker — a logo never becomes a
/// block at all.
JournalBlock? _imageBlock(dom.Element element, {String? baseUrl}) {
  final String? raw =
      element.attributes['src'] ?? element.attributes['data-src'];
  if (raw == null || raw.isEmpty) return null;
  final String url = _resolveUrl(raw, baseUrl: baseUrl);
  if (url.isEmpty || isChromeImageUrl(url)) return null;
  return JournalBlock.image(kind: 'url', value: url);
}

String _resolveUrl(String raw, {String? baseUrl}) {
  String url = raw.trim();
  if (url.startsWith('//')) url = 'https:$url';
  if (url.startsWith('/')) {
    final String? base = baseUrl;
    if (base != null && base.isNotEmpty) {
      final Uri? baseUri = Uri.tryParse(base);
      if (baseUri != null && baseUri.hasAuthority) {
        return '${baseUri.scheme}://${baseUri.authority}$url';
      }
    }
  }
  return url;
}

String? _linkHref(dom.Element link, {String? baseUrl}) {
  final String? raw = link.attributes['href'];
  if (raw == null || raw.isEmpty) return null;
  return _resolveUrl(raw, baseUrl: baseUrl);
}

/// The visible text of an element, without footnote markers,
/// edit-section links or hidden spans.
String _cleanText(dom.Element element) {
  final StringBuffer buffer = StringBuffer();
  for (final dom.Node node in element.nodes) {
    buffer.write(_nodeText(node));
  }
  return _collapseWhitespace(buffer.toString());
}

String _nodeText(dom.Node node) {
  if (node is dom.Text) return node.text;
  if (node is! dom.Element) return '';
  final String tag = node.localName ?? '';
  if (tag == 'sup' && node.classes.contains('reference')) return '';
  if (tag == 'span' &&
      (node.classes.contains('mw-editsection') ||
          node.classes.contains('mw-cite-backlink'))) {
    return '';
  }
  if (tag == 'style' || tag == 'script') return '';
  final StringBuffer buffer = StringBuffer();
  for (final dom.Node child in node.nodes) {
    buffer.write(_nodeText(child));
  }
  return buffer.toString();
}

String _collapseWhitespace(String text) =>
    text.replaceAll(RegExp(r'\s+'), ' ').trim();
