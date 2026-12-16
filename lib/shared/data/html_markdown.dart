import 'package:e1547/shared/data/chrome_images.dart';
import 'package:e1547/shared/data/share.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parseFragment;

/// §495: HTML body (a feed item's full `content`, an article
/// snapshot) as Markdown for the shared document export, so
/// Share/Export carry the complete body — headings, lists,
/// quotes, links and images in place — instead of only the
/// summary. Relative URLs resolve against [baseUrl]; secret
/// query parameters never travel ([Share.sanitizeUrl]).
/// `data:` images stay inline (an offline snapshot's inlined
/// images) but are excluded from [htmlImageUrls], where a
/// data URI would become a giant text reference.
String htmlToMarkdown(String html, {String? baseUrl}) {
  final DocumentFragment fragment = parseFragment(html);
  final _HtmlMarkdown writer = _HtmlMarkdown(baseUrl);
  writer.writeChildren(fragment);
  return writer.finish();
}

/// §495: every image URL in [html], resolved against
/// [baseUrl], sanitized and deduplicated, in document order.
/// `data:` URIs are skipped (they already travel inline in
/// the Markdown body).
List<String> htmlImageUrls(String html, {String? baseUrl}) {
  final DocumentFragment fragment = parseFragment(html);
  final List<String> out = [];
  for (final Element img in fragment.querySelectorAll('img')) {
    // §539: lazy/srcset shapes (FANBOX and friends) carry
    // the real image outside plain src.
    final List<String> srcsetParts = [
      for (final String part in (img.attributes['srcset'] ?? '').split(','))
        if (part.trim().isNotEmpty) part.trim().split(RegExp(r'\s+')).first,
    ];
    final String? srcsetFirst = srcsetParts.isEmpty ? null : srcsetParts.last;
    final String? resolved = _resolve(
      img.attributes['src'] ??
          img.attributes['data-src'] ??
          img.attributes['data-original'] ??
          img.attributes['data-lazy-src'] ??
          srcsetFirst,
      baseUrl,
    );
    if (resolved == null || resolved.startsWith('data:')) continue;
    if (!out.contains(resolved)) out.add(resolved);
  }
  return out;
}

/// Resolves [raw] against [baseUrl] and sanitizes it; null
/// for empty, fragment-only or non-web references that cannot
/// travel in an exported document.
String? _resolve(String? raw, String? baseUrl) {
  final String value = (raw ?? '').trim();
  if (value.isEmpty || value.startsWith('#')) return null;
  if (value.startsWith('data:')) return value;
  Uri? uri = Uri.tryParse(value);
  if (uri == null) return null;
  if (!uri.hasScheme) {
    final Uri? base = baseUrl == null ? null : Uri.tryParse(baseUrl);
    if (base == null || !base.hasScheme) return null;
    uri = base.resolveUri(uri);
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return Share.sanitizeUrl(uri.toString());
}

class _HtmlMarkdown {
  _HtmlMarkdown(this.baseUrl);

  final String? baseUrl;
  final StringBuffer _out = StringBuffer();

  String finish() => _out
      .toString()
      .split('\n')
      .map((line) => line.trimRight())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();

  void _paragraph(String text) {
    final String trimmed = text.trim();
    if (trimmed.isEmpty) return;
    if (_out.isNotEmpty) _out.write('\n\n');
    _out.write(trimmed);
  }

  void writeChildren(Node node) {
    for (final Node child in node.nodes) {
      writeNode(child);
    }
  }

  void writeNode(Node node) {
    if (node is Text) {
      final String text = node.text.replaceAll(RegExp(r'\s+'), ' ');
      if (text.trim().isNotEmpty) _paragraph(text.trim());
      return;
    }
    if (node is! Element) return;
    final String tag = node.localName?.toLowerCase() ?? '';
    switch (tag) {
      case 'script' ||
          'style' ||
          'noscript' ||
          'svg' ||
          'form' ||
          'button' ||
          'input' ||
          'select' ||
          'textarea' ||
          'head':
        return;
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        final int level = int.parse(tag.substring(1));
        final String text = _inline(node);
        if (text.isNotEmpty) _paragraph('${'#' * level} $text');
      case 'p' || 'figcaption' || 'summary' || 'dt' || 'dd':
        _paragraph(_inline(node));
      case 'blockquote':
        final String inner = _blocks(node);
        if (inner.isNotEmpty) {
          _paragraph(inner.split('\n').map((line) => '> $line').join('\n'));
        }
      case 'ul' || 'ol':
        final List<String> items = [
          for (final Element li in node.children)
            if (li.localName == 'li' && _inline(li).isNotEmpty) _inline(li),
        ];
        if (items.isNotEmpty) {
          _paragraph(
            [
              for (int i = 0; i < items.length; i++)
                tag == 'ol' ? '${i + 1}. ${items[i]}' : '- ${items[i]}',
            ].join('\n'),
          );
        }
      case 'pre':
        final String text = node.text.trimRight();
        if (text.trim().isNotEmpty) _paragraph('```\n$text\n```');
      case 'hr':
        _paragraph('---');
      case 'table':
        // §543: a layout table (newsletter HTML: nested
        // tables, story images/headings inside cells) is
        // not a data table. Joining its rows into one
        // paragraph buried every image inline in a giant
        // line, so the PDF export kept only the cover
        // (Furry Refuge). Recurse so each image/heading/
        // paragraph travels in its place; plain data
        // tables keep the Markdown row shape below.
        if (node.querySelector(
              'table, img, h1, h2, h3, h4, h5, h6, p, ul, ol, '
              'blockquote, figure',
            ) !=
            null) {
          writeChildren(node);
          return;
        }
        final List<List<String>> rows = [
          for (final Element tr in node.querySelectorAll('tr'))
            [
              for (final Element cell in tr.children)
                if (cell.localName == 'td' || cell.localName == 'th')
                  _inline(cell),
            ],
        ]..removeWhere((row) => row.isEmpty);
        if (rows.isNotEmpty) {
          _paragraph(
            [
              rows.first.join(' | '),
              rows.first.map((_) => '---').join(' | '),
              for (final List<String> row in rows.skip(1)) row.join(' | '),
            ].join('\n'),
          );
        }
      case 'img':
        final String image = _image(node);
        if (image.isNotEmpty) _paragraph(image);
      case 'video' || 'audio' || 'iframe' || 'embed' || 'source':
        final String? src = _resolve(
          node.attributes['src'] ??
              node.querySelector('source')?.attributes['src'],
          baseUrl,
        );
        if (src != null) {
          final String label = switch (tag) {
            'video' => 'Video',
            'audio' => 'Audio',
            _ => 'Embedded media',
          };
          _paragraph('[$label]($src)');
        }
      case 'figure':
        writeChildren(node);
      default:
        // Containers (div/section/article/…) and anything
        // unknown: a block with block children recurses, a
        // leaf block renders as one paragraph.
        if (node.children.any(_isBlock)) {
          writeChildren(node);
        } else {
          _paragraph(_inline(node));
        }
    }
  }

  bool _isBlock(Element element) => const {
    'p',
    'div',
    'section',
    'article',
    'header',
    'footer',
    'main',
    'figure',
    'figcaption',
    'blockquote',
    'ul',
    'ol',
    'table',
    // §543: layout-table structure recurses cell by cell
    // instead of collapsing a row into one paragraph.
    'thead',
    'tbody',
    'tfoot',
    'tr',
    'td',
    'th',
    'pre',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  }.contains(element.localName?.toLowerCase());

  /// The block content of [node] rendered on its own (for
  /// blockquotes, whose lines get the `>` prefix).
  String _blocks(Element node) {
    final _HtmlMarkdown inner = _HtmlMarkdown(baseUrl);
    inner.writeChildren(node);
    final String rendered = inner.finish();
    return rendered.isNotEmpty ? rendered : _inline(node);
  }

  String _image(Element img) {
    final String? src = _resolve(
      img.attributes['src'] ?? img.attributes['data-src'],
      baseUrl,
    );
    if (src == null) return '';
    final String alt = (img.attributes['alt'] ?? '')
        .replaceAll(RegExp(r'[\[\]\n]'), ' ')
        .trim();
    // §563: an icon/badge/logo (chrome URL) or an image
    // the HTML declares small keeps that display width in
    // the export as an HTML img; plain Markdown lost the
    // declared size and every exporter stretched the
    // 32px social icons to the full page width (Furry
    // Refuge). Content images keep plain Markdown.
    final double? declared =
        double.tryParse(
          RegExp(
                r'(\d+(?:\.\d+)?)',
              ).firstMatch(img.attributes['width'] ?? '')?.group(1) ??
              '',
        ) ??
        double.tryParse(
          RegExp(
                r'width\s*:\s*(\d+(?:\.\d+)?)px',
              ).firstMatch(img.attributes['style'] ?? '')?.group(1) ??
              '',
        );
    final double? chromeWidth = chromeImageExportWidth(src);
    double? width;
    if (chromeWidth != null) {
      width = declared != null && declared > 0 && declared < chromeWidth
          ? declared
          : chromeWidth;
    } else if (declared != null && declared > 0 && declared <= 180) {
      width = declared;
    }
    if (width == null) return '![$alt]($src)';
    String esc(String value) =>
        value.replaceAll('&', '&amp;').replaceAll('"', '&quot;');
    return '<img src="${esc(src)}" alt="${esc(alt)}" '
        'width="${width.round()}">';
  }

  /// Inline rendering: text, emphasis, links and images in
  /// place, whitespace collapsed.
  String _inline(Node node) {
    final StringBuffer out = StringBuffer();
    void walk(Node current) {
      if (current is Text) {
        out.write(current.text.replaceAll(RegExp(r'\s+'), ' '));
        return;
      }
      if (current is! Element) return;
      final String tag = current.localName?.toLowerCase() ?? '';
      switch (tag) {
        case 'script' || 'style' || 'noscript' || 'svg':
          return;
        case 'br':
          out.write('\n');
        case 'img':
          out.write(_image(current));
        case 'a':
          // §543: a link wrapping only an image (every
          // newsletter story image) exports as the image
          // itself, never the nested [![alt](src)](href)
          // shape no exporter recognized as an image.
          final List<Element> linkedImages = current.querySelectorAll('img');
          if (linkedImages.isNotEmpty && current.text.trim().isEmpty) {
            for (final Element img in linkedImages) {
              out.write(_image(img));
            }
            return;
          }
          final String text = _inlineChildren(current).trim();
          final String? href = _resolve(current.attributes['href'], baseUrl);
          if (href != null && text.isNotEmpty && text != href) {
            out.write('[$text]($href)');
          } else if (text.isNotEmpty) {
            out.write(text);
          } else if (href != null) {
            out.write(href);
          }
        case 'strong' || 'b':
          final String text = _inlineChildren(current).trim();
          if (text.isNotEmpty) out.write('**$text**');
        case 'em' || 'i':
          final String text = _inlineChildren(current).trim();
          if (text.isNotEmpty) out.write('*$text*');
        case 's' || 'del' || 'strike':
          final String text = _inlineChildren(current).trim();
          if (text.isNotEmpty) out.write('~~$text~~');
        case 'code':
          final String text = current.text.trim();
          if (text.isNotEmpty) out.write('`$text`');
        case 'video' || 'audio' || 'iframe':
          final String? src = _resolve(
            current.attributes['src'] ??
                current.querySelector('source')?.attributes['src'],
            baseUrl,
          );
          if (src != null) out.write('[$tag]($src)');
        default:
          for (final Node child in current.nodes) {
            walk(child);
          }
          if (_isBlock(current)) out.write(' ');
      }
    }

    for (final Node child in node.nodes) {
      walk(child);
    }
    return out
        .toString()
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .join('\n')
        .trim();
  }

  String _inlineChildren(Element element) => _inline(element);
}
