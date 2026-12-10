import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// One wiki article as the reader shows it: title, source wiki,
/// canonical article link, body blocks, and the small amount of
/// source metadata the reader needs for source-specific sections
/// (e621 example/recent posts, Urban Dictionary pagination).
///
/// The same shape is used for MediaWiki articles, e621 DText
/// pages, Philomena tag descriptions and Urban Dictionary terms.
/// Downloaded articles store this metadata with their blocks so
/// the offline reader keeps the same behavior.
class WikiArticle {
  const WikiArticle({
    required this.title,
    required this.wikiName,
    required this.articleUrl,
    required this.blocks,
    this.sourceKind = 'mediawiki',
    this.tag,
    this.sourceHost,
    this.examplePostIds = const [],
    this.coverImageUrl,
  });

  final String title;
  final String wikiName;
  final String articleUrl;
  final List<JournalBlock> blocks;

  /// `mediawiki`, `e621`, `philomena`, `urban-dictionary`, or
  /// `getfursuit`.
  final String sourceKind;

  /// Gallery tag for e621/Philomena articles, or the term for
  /// Urban Dictionary.
  final String? tag;

  /// Bare source host (`e621.net`, `derpibooru.org`, …), when the
  /// article belongs to a Gallery source.
  final String? sourceHost;

  /// Post ids named by DText `thumb #123` lines, in page order.
  final List<int> examplePostIds;

  /// Resolved example/recent-post cover, used when the article
  /// itself carries no suitable content image. Stored with a
  /// download so Saved keeps its hover/cover offline.
  final String? coverImageUrl;

  WikiArticle copyWith({
    String? title,
    String? wikiName,
    String? articleUrl,
    List<JournalBlock>? blocks,
    String? sourceKind,
    String? tag,
    String? sourceHost,
    List<int>? examplePostIds,
    String? coverImageUrl,
  }) => WikiArticle(
    title: title ?? this.title,
    wikiName: wikiName ?? this.wikiName,
    articleUrl: articleUrl ?? this.articleUrl,
    blocks: blocks ?? this.blocks,
    sourceKind: sourceKind ?? this.sourceKind,
    tag: tag ?? this.tag,
    sourceHost: sourceHost ?? this.sourceHost,
    examplePostIds: examplePostIds ?? this.examplePostIds,
    coverImageUrl: coverImageUrl ?? this.coverImageUrl,
  );

  /// First content image block suitable for the reader header.
  /// Infobox images count; skin chrome, logos and tiny banners
  /// do not.
  JournalBlock? get headerImageBlock {
    for (final JournalBlock block in blocks) {
      if (block.type != JournalBlockType.image) continue;
      final String url = block.imageValue;
      if (url.isEmpty || isChromeImageUrl(url) || _isSkinChromeUrl(url)) {
        continue;
      }
      final int? width = block.imageWidth;
      final int? height = block.imageHeight;
      if ((width != null && width <= 64) || (height != null && height <= 48)) {
        continue;
      }
      return block;
    }
    return null;
  }

  String? get headerImageUrl => headerImageBlock?.imageValue ?? coverImageUrl;

  /// Clean card excerpt: article text without DText/Philomena
  /// post references (`thumb #123`, `post #123`, `>>123`).
  String get excerpt {
    final String text = blocks
        .where((block) => block.type == JournalBlockType.text)
        .map((block) => cleanWikiExcerpt(block.text))
        .where((value) => value.isNotEmpty)
        .join(' ');
    return text.length > 300 ? '${text.substring(0, 297)}…' : text;
  }
}

/// Removes post-reference markup from a wiki excerpt. Example
/// posts render as grids/covers, never as raw reference text.
String cleanWikiExcerpt(String value) => value
    .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ')
    .replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\([^)]*\)'),
      (match) => match.group(1) ?? ' ',
    )
    .replaceAll(RegExp(r'\b(?:thumb|post)\s+#\d+\b', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'>>\d+s?\b'), ' ')
    .replaceAll(RegExp(r'\[/?section(?:=[^\]]*)?\]', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'\bh[1-6]\.\s*', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'https?://\S+'), ' ')
    .replaceAll(RegExp(r'(^|\s)[*•-]\s+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Serializes a downloaded article with its reader metadata.
/// Older downloads stored only the block list; the reader below
/// still accepts that shape.
String wikiArticleToStoredJson(WikiArticle article) => jsonEncode({
  'title': article.title,
  'wikiName': article.wikiName,
  'articleUrl': article.articleUrl,
  'sourceKind': article.sourceKind,
  'tag': article.tag,
  'sourceHost': article.sourceHost,
  'examplePostIds': article.examplePostIds,
  'coverImageUrl': article.coverImageUrl,
  'blocks': article.blocks.map((block) => block.toJson()).toList(),
});

/// Reads a downloaded article from either the current wrapper
/// JSON or the older bare block-list JSON.
WikiArticle? wikiArticleFromStoredContent(
  String? content, {
  required String fallbackTitle,
  required String fallbackWikiName,
  required String fallbackArticleUrl,
}) {
  if (content == null || content.trim().isEmpty) return null;
  try {
    final Object? decoded = jsonDecode(content);
    if (decoded is List) {
      final List<JournalBlock> blocks = journalBlocksFromJson(content);
      if (blocks.isEmpty) return null;
      return WikiArticle(
        title: fallbackTitle,
        wikiName: fallbackWikiName,
        articleUrl: fallbackArticleUrl,
        blocks: blocks,
      );
    }
    if (decoded is Map<String, dynamic>) {
      final Object? rawBlocks = decoded['blocks'];
      final List<JournalBlock> blocks = rawBlocks is List
          ? rawBlocks
                .whereType<Map<String, dynamic>>()
                .map(JournalBlock.fromJson)
                .toList()
          : const [];
      if (blocks.isEmpty) return null;
      return WikiArticle(
        title: decoded['title'] as String? ?? fallbackTitle,
        wikiName: decoded['wikiName'] as String? ?? fallbackWikiName,
        articleUrl: decoded['articleUrl'] as String? ?? fallbackArticleUrl,
        blocks: blocks,
        sourceKind: decoded['sourceKind'] as String? ?? 'mediawiki',
        tag: decoded['tag'] as String?,
        sourceHost: decoded['sourceHost'] as String?,
        examplePostIds: decoded['examplePostIds'] is List
            ? (decoded['examplePostIds'] as List)
                  .whereType<num>()
                  .map((id) => id.toInt())
                  .toList()
            : const [],
        coverImageUrl: decoded['coverImageUrl'] as String?,
      );
    }
  } on Object catch (_) {
    return null;
  }
  return null;
}

/// Whether a feed-mark key is a wiki/dictionary article link.
bool isWikiArticleUrl(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return false;
  final String host = uri.host.toLowerCase().replaceFirst(
    RegExp(r'^www\.'),
    '',
  );
  if (host == 'urbandictionary.com' &&
      uri.pathSegments.isNotEmpty &&
      uri.pathSegments.first == 'define.php') {
    return true;
  }
  if (host == 'getfursu.it' &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'c' &&
      uri.pathSegments[1].isNotEmpty) {
    return true;
  }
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

/// Parses a MediaWiki `action=parse` response. [baseUrl] is the
/// canonical article URL; it resolves root-relative image/link
/// URLs and is stored as the image Referer where needed.
List<JournalBlock> wikiArticleBlocksFromParseJson(
  Map<String, dynamic> json, {
  String? baseUrl,
}) {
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
  return wikiArticleBlocksFromHtml(html, baseUrl: baseUrl);
}

/// Converts MediaWiki article HTML to journal blocks while
/// preserving inline hyperlinks as linked text spans.
///
/// Infoboxes are content, not chrome: their images become image
/// blocks and their label/value rows become a table. Navboxes,
/// metadata/ambox/TOC furniture, edit links, footnote markers,
/// skin icons and lazy-load placeholder images are dropped.
List<JournalBlock> wikiArticleBlocksFromHtml(String html, {String? baseUrl}) {
  final dom.Document document = html_parser.parse(html);
  final dom.Element? body = document.body;
  if (body == null) return const [];
  final List<JournalBlock> blocks = [];
  _convertChildren(body, blocks, baseUrl: baseUrl);
  return blocks;
}

const Set<String> _inlineTags = {
  'a',
  'abbr',
  'b',
  'bdi',
  'bdo',
  'br',
  'cite',
  'code',
  'data',
  'dfn',
  'em',
  'i',
  'kbd',
  'mark',
  'q',
  's',
  'samp',
  'small',
  'span',
  'strong',
  'sub',
  'sup',
  'time',
  'u',
  'var',
  'wbr',
};

void _convertChildren(
  dom.Element parent,
  List<JournalBlock> blocks, {
  String? baseUrl,
}) {
  final List<dom.Node> inline = [];

  void flushInline() {
    if (inline.isEmpty) return;
    final List<JournalTextSpan> spans = _spansForNodes(
      inline,
      baseUrl: baseUrl,
    );
    inline.clear();
    if (spans.isNotEmpty) {
      blocks.add(
        JournalBlock.text(spans.map((span) => span.text).join(), spans: spans),
      );
    }
  }

  for (final dom.Node node in parent.nodes) {
    if (node is dom.Text) {
      if (node.text.trim().isNotEmpty || inline.isNotEmpty) inline.add(node);
      continue;
    }
    if (node is! dom.Element) continue;
    if (_inlineTags.contains(node.localName) && !_containsBlockMedia(node)) {
      inline.add(node);
      continue;
    }
    flushInline();
    _convertElement(node, blocks, baseUrl: baseUrl);
  }
  flushInline();
}

bool _containsBlockMedia(dom.Element element) =>
    element.querySelector('img, video, iframe') != null;

void _convertElement(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
  int listDepth = 0,
  String? listMarker,
}) {
  if (_isSkippedContainer(element)) return;
  final String tag = element.localName ?? '';

  if (_isPortableInfobox(element)) {
    blocks.addAll(_convertPortableInfobox(element, baseUrl: baseUrl));
    return;
  }

  switch (tag) {
    case 'h1':
    case 'h2':
    case 'h3':
    case 'h4':
    case 'h5':
    case 'h6':
      final List<JournalTextSpan> spans = _spansForElement(
        element,
        baseUrl: baseUrl,
      );
      if (spans.isNotEmpty) {
        blocks.add(
          JournalBlock.heading(
            spans.map((span) => span.text).join(),
            level: int.parse(tag.substring(1)),
            spans: spans,
          ),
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
        _convertListItem(
          child,
          blocks,
          baseUrl: baseUrl,
          depth: listDepth,
          marker: tag == 'ol' ? '$index.' : '•',
        );
      }
    case 'li':
      if (element.classes.contains('gallerybox')) {
        _convertFigureLike(element, blocks, baseUrl: baseUrl);
      } else {
        _convertListItem(
          element,
          blocks,
          baseUrl: baseUrl,
          depth: listDepth,
          marker: listMarker ?? '•',
        );
      }
    case 'table':
      blocks.addAll(_convertTable(element, baseUrl: baseUrl));
    case 'figure':
      _convertFigureLike(element, blocks, baseUrl: baseUrl);
    case 'div':
    case 'section':
    case 'article':
    case 'aside':
    case 'main':
      if (_isThumbContainer(element)) {
        _convertFigureLike(element, blocks, baseUrl: baseUrl);
      } else {
        _convertChildren(element, blocks, baseUrl: baseUrl);
      }
    case 'img':
      final JournalBlock? block = _imageBlock(element, baseUrl: baseUrl);
      if (block != null) blocks.add(block);
    case 'video':
    case 'iframe':
      final JournalBlock? block = _videoBlock(element, baseUrl: baseUrl);
      if (block != null) blocks.add(block);
    case 'blockquote':
      final List<dom.Element> paragraphs = element
          .querySelectorAll('p')
          .toList();
      if (paragraphs.isEmpty) {
        final List<JournalTextSpan> spans = _spansForElement(
          element,
          baseUrl: baseUrl,
        );
        if (spans.isNotEmpty) {
          blocks.add(
            JournalBlock.text(
              spans.map((span) => span.text).join(),
              spans: spans,
            ),
          );
        }
        blocks.addAll(_mediaBlocks(element, baseUrl: baseUrl));
      } else {
        _convertChildren(element, blocks, baseUrl: baseUrl);
      }
    case 'pre':
      final String text = element.text.trim();
      if (text.isNotEmpty) blocks.add(JournalBlock.text(text));
    case 'dl':
      for (final dom.Node child in element.nodes) {
        if (child is dom.Element &&
            (child.localName == 'dt' || child.localName == 'dd')) {
          final List<JournalTextSpan> spans = _spansForElement(
            child,
            baseUrl: baseUrl,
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
    case 'hr':
      break;
    default:
      _convertChildren(element, blocks, baseUrl: baseUrl);
  }
}

bool _isSkippedContainer(dom.Element element) {
  final String tag = element.localName ?? '';
  if (tag == 'script' || tag == 'style' || tag == 'noscript') return true;
  final String classes = element.classes.join(' ').toLowerCase();
  if (classes.contains('mw-editsection') ||
      classes.contains('magnify') ||
      classes.contains('navbox') ||
      classes.contains('metadata') ||
      classes.contains('ambox') ||
      classes.contains('toc') ||
      classes.contains('vertical-navbox') ||
      classes.contains('reflist') ||
      classes.contains('mw-references') ||
      classes.contains('printfooter') ||
      classes.contains('catlinks')) {
    return true;
  }
  final String style = (element.attributes['style'] ?? '').toLowerCase();
  return style.contains('display:none') || style.contains('display: none');
}

bool _isThumbContainer(dom.Element element) {
  final String classes = element.classes.join(' ').toLowerCase();
  return (classes.contains('thumb') ||
          classes.contains('thumbinner') ||
          classes.contains('gallery')) &&
      element.querySelector('img, video, iframe') != null;
}

void _convertParagraph(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
}) {
  final List<JournalBlock> media = _mediaBlocks(element, baseUrl: baseUrl);
  final List<JournalTextSpan> spans = _spansForElement(
    element,
    baseUrl: baseUrl,
  );
  final String text = spans.map((span) => span.text).join().trim();
  final List<JournalTextSpan> linked = spans
      .where((span) => span.url != null && span.url!.isNotEmpty)
      .toList();
  if (text.isNotEmpty &&
      media.isEmpty &&
      linked.length == 1 &&
      linked.single.text.trim() == text) {
    blocks.add(JournalBlock.link(url: linked.single.url!, title: text));
  } else if (spans.isNotEmpty) {
    blocks.add(JournalBlock.text(text, spans: spans));
  }
  blocks.addAll(media);
}

void _convertListItem(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
  int depth = 0,
  String marker = '•',
}) {
  final List<dom.Node> ownNodes = element.nodes
      .where(
        (node) =>
            !(node is dom.Element &&
                (node.localName == 'ul' || node.localName == 'ol')),
      )
      .toList();
  // A list item that is mostly a paragraph/table keeps those
  // blocks; ordinary items become one linked text block.
  final bool hasBlockChild = ownNodes.any(
    (node) =>
        node is dom.Element &&
        const {'p', 'table', 'figure', 'blockquote'}.contains(node.localName),
  );
  if (hasBlockChild) {
    for (final dom.Node node in ownNodes) {
      if (node is dom.Element) {
        _convertElement(node, blocks, baseUrl: baseUrl);
      }
    }
  } else {
    final List<JournalTextSpan> spans = _spansForNodes(
      ownNodes,
      baseUrl: baseUrl,
    );
    if (spans.isNotEmpty) {
      final List<JournalTextSpan> prefixed = [
        JournalTextSpan(text: '${'  ' * depth}$marker '),
        ...spans,
      ];
      blocks.add(
        JournalBlock.text(
          prefixed.map((span) => span.text).join(),
          spans: prefixed,
        ),
      );
    }
    blocks.addAll(_mediaBlocks(element, baseUrl: baseUrl));
  }
  for (final dom.Node node in element.nodes) {
    if (node is dom.Element &&
        (node.localName == 'ul' || node.localName == 'ol')) {
      _convertElement(node, blocks, baseUrl: baseUrl, listDepth: depth + 1);
    }
  }
}

void _convertFigureLike(
  dom.Element element,
  List<JournalBlock> blocks, {
  String? baseUrl,
}) {
  final dom.Element? captionElement =
      element.querySelector('figcaption') ??
      element.querySelector('.thumbcaption') ??
      element.querySelector('.gallerytext') ??
      element.querySelector('.caption');
  final List<JournalTextSpan> captionSpans = captionElement == null
      ? const []
      : _spansForElement(captionElement, baseUrl: baseUrl);
  final String? caption = captionSpans.isEmpty
      ? null
      : captionSpans.map((span) => span.text).join().trim();
  final List<JournalBlock> media = _mediaBlocks(
    element,
    baseUrl: baseUrl,
    caption: caption,
    captionSpans: captionSpans,
  );
  if (media.isEmpty) {
    _convertChildren(element, blocks, baseUrl: baseUrl);
    return;
  }
  blocks.addAll(media);
  // Gallery containers can hold several independently captioned
  // boxes; the generic media pass above would flatten them, so
  // prefer per-box conversion when present.
  // (Handled by _mediaBlocks returning all media; captions for
  // later boxes are preserved as text below if distinct.)
  final List<dom.Element> boxes = element
      .querySelectorAll('.gallerybox')
      .toList();
  if (boxes.length > 1) {
    // Replace the flattened result with per-box media/captions.
    blocks.removeRange(blocks.length - media.length, blocks.length);
    for (final dom.Element box in boxes) {
      _convertFigureLike(box, blocks, baseUrl: baseUrl);
    }
  }
}

List<JournalBlock> _mediaBlocks(
  dom.Element element, {
  String? baseUrl,
  String? caption,
  List<JournalTextSpan> captionSpans = const [],
}) {
  final List<JournalBlock> result = [];
  final Set<String> seen = {};
  for (final dom.Element media in element.querySelectorAll(
    'img, video, iframe',
  )) {
    if (_isSkippedContainer(media)) continue;
    dom.Element? ancestor = media.parent;
    bool inMagnify = false;
    while (ancestor != null && ancestor != element) {
      if (ancestor.classes.contains('magnify')) inMagnify = true;
      ancestor = ancestor.parent;
    }
    if (inMagnify) continue;
    final JournalBlock? block = media.localName == 'img'
        ? _imageBlock(
            media,
            baseUrl: baseUrl,
            caption: result.isEmpty ? caption : null,
            captionSpans: result.isEmpty ? captionSpans : const [],
          )
        : _videoBlock(
            media,
            baseUrl: baseUrl,
            caption: result.isEmpty ? caption : null,
            captionSpans: result.isEmpty ? captionSpans : const [],
          );
    if (block == null) continue;
    final String key = block.type == JournalBlockType.image
        ? block.imageValue
        : block.videoUrl ?? '';
    if (key.isEmpty || !seen.add(key)) continue;
    result.add(block);
  }
  return result;
}

/// Converts a table (including an infobox) to media blocks plus
/// one table block with linked cell spans.
List<JournalBlock> _convertTable(dom.Element element, {String? baseUrl}) {
  final String classes = element.classes.join(' ').toLowerCase();
  if (classes.contains('navbox') ||
      classes.contains('metadata') ||
      classes.contains('ambox') ||
      classes.contains('toc') ||
      classes.contains('vertical-navbox')) {
    return const [];
  }
  final List<List<String>> rows = [];
  final List<List<List<JournalTextSpan>>> cellSpans = [];
  bool hasHeader = false;
  for (final dom.Element row in element.querySelectorAll('tr')) {
    dom.Element? table = row.parent;
    while (table != null && table.localName != 'table') {
      table = table.parent;
    }
    if (table != element) continue;
    final List<String> cells = [];
    final List<List<JournalTextSpan>> spansRow = [];
    bool rowIsHeader = false;
    for (final dom.Node cell in row.nodes) {
      if (cell is! dom.Element) continue;
      if (cell.localName != 'th' && cell.localName != 'td') continue;
      if (cell.localName == 'th') rowIsHeader = true;
      final List<JournalTextSpan> spans = _spansForElement(
        cell,
        baseUrl: baseUrl,
      );
      cells.add(spans.map((span) => span.text).join().trim());
      spansRow.add(spans);
    }
    if (cells.isEmpty || cells.every((cell) => cell.isEmpty)) continue;
    if (rows.isEmpty && rowIsHeader) hasHeader = true;
    rows.add(cells);
    cellSpans.add(spansRow);
  }

  final List<JournalBlock> media = [];
  final Set<String> seen = {};
  for (final dom.Element item in element.querySelectorAll(
    'img, video, iframe',
  )) {
    dom.Element? table = item.parent;
    while (table != null && table.localName != 'table') {
      table = table.parent;
    }
    if (table != element) continue;
    final JournalBlock? block = item.localName == 'img'
        ? _imageBlock(item, baseUrl: baseUrl)
        : _videoBlock(item, baseUrl: baseUrl);
    if (block == null) continue;
    final String key = block.type == JournalBlockType.image
        ? block.imageValue
        : block.videoUrl ?? '';
    if (key.isNotEmpty && seen.add(key)) media.add(block);
  }

  return [
    ...media,
    if (rows.isNotEmpty)
      JournalBlock.table(rows, hasHeader: hasHeader, cellSpans: cellSpans),
  ];
}

bool _isPortableInfobox(dom.Element element) {
  final String classes = element.classes.join(' ').toLowerCase();
  return classes.contains('portable-infobox') ||
      (element.localName == 'aside' && classes.contains('infobox'));
}

List<JournalBlock> _convertPortableInfobox(
  dom.Element element, {
  String? baseUrl,
}) {
  final List<JournalBlock> media = _mediaBlocks(element, baseUrl: baseUrl);
  final List<List<String>> rows = [];
  final List<List<List<JournalTextSpan>>> cellSpans = [];

  void addRow(List<List<JournalTextSpan>> cells) {
    final List<String> texts = cells
        .map((cell) => cell.map((span) => span.text).join().trim())
        .toList();
    if (texts.every((text) => text.isEmpty)) return;
    rows.add(texts);
    cellSpans.add(cells);
  }

  final dom.Element? title =
      element.querySelector('.pi-title') ?? element.querySelector('h2');
  if (title != null) {
    addRow([_spansForElement(title, baseUrl: baseUrl)]);
  }
  for (final dom.Element item in element.querySelectorAll(
    '.pi-data, .pi-group, .pi-header',
  )) {
    if (item.classes.contains('pi-header')) {
      addRow([_spansForElement(item, baseUrl: baseUrl)]);
      continue;
    }
    final dom.Element? label = item.querySelector('.pi-data-label');
    final dom.Element? value = item.querySelector('.pi-data-value');
    if (label != null || value != null) {
      addRow([
        if (label != null) _spansForElement(label, baseUrl: baseUrl),
        if (value != null) _spansForElement(value, baseUrl: baseUrl),
      ]);
    }
  }
  if (rows.isEmpty) {
    // Unknown infobox dialect: keep its text/media rather than
    // dropping the whole box.
    final List<JournalBlock> fallback = [];
    _convertChildren(element, fallback, baseUrl: baseUrl);
    return fallback;
  }
  return [
    ...media,
    JournalBlock.table(rows, hasHeader: title != null, cellSpans: cellSpans),
  ];
}

JournalBlock? _imageBlock(
  dom.Element element, {
  String? baseUrl,
  String? caption,
  List<JournalTextSpan> captionSpans = const [],
}) {
  final String? raw = _imageSource(element);
  if (raw == null || raw.isEmpty) return null;
  final String url = _resolveUrl(raw, baseUrl: baseUrl);
  if (url.isEmpty ||
      url.startsWith('data:') ||
      isChromeImageUrl(url) ||
      _isSkinChromeUrl(url)) {
    return null;
  }
  final int? width = _dimension(element.attributes['width']);
  final int? height = _dimension(element.attributes['height']);
  if ((width != null && width <= 2) || (height != null && height <= 2)) {
    return null;
  }
  return JournalBlock.image(
    kind: 'url',
    value: url,
    caption: caption,
    captionSpans: captionSpans,
    width: width,
    height: height,
    referer: baseUrl,
  );
}

String? _imageSource(dom.Element element) {
  String? usable(String? value) {
    final String trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty || trimmed.toLowerCase().startsWith('data:')) {
      return null;
    }
    return trimmed;
  }

  return usable(element.attributes['src']) ??
      usable(element.attributes['data-src']) ??
      usable(element.attributes['data-lazy-src']) ??
      usable(element.attributes['data-original']) ??
      _srcsetSource(element.attributes['srcset']) ??
      _srcsetSource(element.attributes['data-srcset']);
}

String? _srcsetSource(String? srcset) {
  if (srcset == null || srcset.trim().isEmpty) return null;
  String? best;
  double bestScore = -1;
  for (final String candidate in srcset.split(',')) {
    final List<String> parts = candidate.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) continue;
    final String url = parts.first;
    if (url.toLowerCase().startsWith('data:')) continue;
    double score = 0;
    if (parts.length > 1) {
      final String descriptor = parts[1].toLowerCase();
      score =
          double.tryParse(descriptor.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
      if (descriptor.endsWith('x')) score *= 1000;
    }
    if (score >= bestScore) {
      bestScore = score;
      best = url;
    }
  }
  return best;
}

JournalBlock? _videoBlock(
  dom.Element element, {
  String? baseUrl,
  String? caption,
  List<JournalTextSpan> captionSpans = const [],
}) {
  String? raw = element.attributes['src'] ?? element.attributes['data-src'];
  if ((raw == null || raw.isEmpty) && element.localName == 'video') {
    raw = element.querySelector('source')?.attributes['src'];
  }
  if (raw == null || raw.trim().isEmpty || raw.startsWith('data:')) {
    return null;
  }
  final String url = _resolveUrl(raw, baseUrl: baseUrl);
  final String? posterRaw =
      element.attributes['poster'] ?? element.attributes['data-poster'];
  return JournalBlock.video(
    url: url,
    poster: posterRaw == null || posterRaw.startsWith('data:')
        ? null
        : _resolveUrl(posterRaw, baseUrl: baseUrl),
    caption: caption,
    captionSpans: captionSpans,
    referer: baseUrl,
  );
}

int? _dimension(String? value) {
  if (value == null) return null;
  return int.tryParse(value.replaceAll(RegExp(r'[^0-9]'), ''));
}

bool _isSkinChromeUrl(String url) {
  final String lower = url.toLowerCase();
  return lower.contains('/w/skins/') ||
      lower.contains('/skins/') ||
      lower.contains('magnify-clip') ||
      lower.contains('/magnify.');
}

String _resolveUrl(String raw, {String? baseUrl}) {
  final String url = raw.trim();
  if (url.isEmpty || url.startsWith('data:')) return url;
  final Uri? base = baseUrl == null ? null : Uri.tryParse(baseUrl);
  if (base != null && base.hasAuthority) {
    return base.resolve(url).toString();
  }
  if (url.startsWith('//')) return 'https:$url';
  return url;
}

List<JournalTextSpan> _spansForElement(
  dom.Element element, {
  String? baseUrl,
}) => _spansForNodes(element.nodes, baseUrl: baseUrl);

List<JournalTextSpan> _spansForNodes(
  Iterable<dom.Node> nodes, {
  String? baseUrl,
}) {
  final List<JournalTextSpan> raw = [];
  for (final dom.Node node in nodes) {
    _collectSpans(node, raw, baseUrl: baseUrl);
  }
  return _normalizeSpans(raw);
}

void _collectSpans(
  dom.Node node,
  List<JournalTextSpan> spans, {
  String? baseUrl,
  String? linkUrl,
}) {
  if (node is dom.Text) {
    if (node.text.isNotEmpty) {
      spans.add(JournalTextSpan(text: node.text, url: linkUrl));
    }
    return;
  }
  if (node is! dom.Element) return;
  final String tag = node.localName ?? '';
  if (tag == 'script' || tag == 'style' || tag == 'noscript') return;
  if (tag == 'sup' && node.classes.contains('reference')) return;
  if (node.classes.contains('mw-editsection') ||
      node.classes.contains('mw-cite-backlink') ||
      node.classes.contains('magnify')) {
    return;
  }
  if (tag == 'br') {
    spans.add(JournalTextSpan(text: ' ', url: linkUrl));
    return;
  }
  if (tag == 'img' || tag == 'video' || tag == 'iframe') return;
  String? nextLink = linkUrl;
  if (tag == 'a') {
    final String? href = node.attributes['href']?.trim();
    if (href != null && href.isNotEmpty && !href.startsWith('javascript:')) {
      nextLink = _resolveUrl(href, baseUrl: baseUrl);
    }
  }
  // Block-ish descendants inside a cell/paragraph still read as
  // separated text rather than being glued together.
  final bool blockish = const {
    'p',
    'div',
    'li',
    'tr',
    'dt',
    'dd',
  }.contains(tag);
  if (blockish && spans.isNotEmpty) {
    spans.add(const JournalTextSpan(text: ' '));
  }
  for (final dom.Node child in node.nodes) {
    _collectSpans(child, spans, baseUrl: baseUrl, linkUrl: nextLink);
  }
  if (blockish) spans.add(const JournalTextSpan(text: ' '));
}

List<JournalTextSpan> _normalizeSpans(List<JournalTextSpan> raw) {
  final List<JournalTextSpan> result = [];
  for (final JournalTextSpan span in raw) {
    String text = span.text.replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) continue;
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
