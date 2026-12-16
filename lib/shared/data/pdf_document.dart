import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:e1547/shared/data/chrome_images.dart';
import 'package:e1547/shared/data/media_headers.dart';

/// §486: styled PDF for Journals/Notes (and every complex
/// document export): title, subtitle, headings, paragraphs,
/// bullets, tags and the images embedded in the page flow —
/// not plain text with image links. No extra package: the
/// PDF is written by hand, images decode through dart:ui to
/// raw RGB and travel FlateDecode-compressed. Spanish accents
/// survive through WinAnsiEncoding (latin1) instead of '?'.
abstract final class PdfDocument {
  static Future<List<int>> build({
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
  }) async {
    // §510: the cover image opens the export, at the very
    // top above the title (like Markdown §487); the rest of
    // the images keep their place after the body. A cover
    // also embedded in the body is not repeated.
    final List<String> images = [
      for (final String image in imageUrls)
        if (image.trim().isNotEmpty) image.trim(),
    ];
    final String cover = images.firstOrNull ?? '';
    // §540: only first cover occurrence removed; repeats
    // in the body are content and stay in place.
    final String bodyText = cover.isEmpty
        ? (body ?? '')
        : (body ?? '').replaceFirst(
            RegExp(r'!\[[^\]]*\]\(' + RegExp.escape(cover) + r'\)'),
            '',
          );
    final String bodyWithoutCoverHtml = cover.isEmpty
        ? bodyText
        : bodyText.replaceFirst(
            RegExp(
              r'<img[^>]*src="' + RegExp.escape(cover) + r'"[^>]*>',
              caseSensitive: false,
            ),
            '',
          );
    final List<_Element> elements = [
      if (cover.isNotEmpty) _imageElement(cover),
      _Element.text(title.trim(), size: 22, bold: true, spaceAfter: 6),
      if (subtitle != null && subtitle.trim().isNotEmpty)
        _Element.text(subtitle.trim(), size: 12, italic: true, spaceAfter: 12),
      ..._bodyElements(bodyWithoutCoverHtml),
      // §521: images already inline in the body keep their
      // place; only the rest travel after it, never repeated.
      for (final String image in images.skip(1))
        if (!bodyText.contains(image)) _imageElement(image),
      if (tags.isNotEmpty)
        _Element.text(
          tags.map((t) => '#$t').join('  '),
          size: 10,
          italic: true,
          spaceAfter: 6,
        ),
      if (url != null && url.trim().isNotEmpty)
        _Element.text(url.trim(), size: 10, spaceAfter: 6),
    ];
    // Decode every image first; one that fails keeps its
    // reference as text instead of vanishing. §543: in
    // parallel, once per source — a newsletter export
    // carries dozens of story images and decoding them
    // one by one made the export crawl/time out.
    final Map<String, Future<_DecodedImage?>> decoding = {};
    await Future.wait([
      for (final _Element element in elements)
        if (element.imageSource != null)
          decoding
              .putIfAbsent(
                element.imageSource!,
                () => _decode(element.imageSource!),
              )
              .then((decoded) => element.decoded = decoded),
    ]);
    // §539: Helvetica/WinAnsi cannot carry Japanese (or
    // any non-latin1 script) — it exported as '??'. Those
    // text elements render through the system font (CJK
    // fallback on the phone) into an embedded image, so
    // the PDF shows the real text. Latin text stays real
    // selectable PDF text.
    final List<_Element> rendered = [];
    for (final _Element element in elements) {
      if (element.imageSource == null &&
          element.text.runes.any(
            (rune) =>
                rune > 0xFF &&
                !const {
                  0x2022,
                  0x2013,
                  0x2014,
                  0x2018,
                  0x2019,
                  0x201C,
                  0x201D,
                  0x2026,
                }.contains(rune),
          )) {
        for (final String chunk in _chunks(element.text)) {
          final _DecodedImage? image = await _renderTextImage(
            chunk,
            size: element.size,
            bold: element.bold,
            italic: element.italic,
            indent: element.indent,
          );
          if (image != null) {
            rendered.add(_Element.textImage(image, indent: element.indent));
            continue;
          }
          rendered.add(element);
          break;
        }
      } else {
        rendered.add(element);
      }
    }
    return _render(rendered);
  }

  /// §563: chrome icons/badges/logos keep a small display
  /// width instead of stretching to the page column.
  static _Element _imageElement(String source, {double? width}) {
    final double? chrome = chromeImageExportWidth(source);
    final double? cap = width == null
        ? chrome
        : (chrome == null || width < chrome ? width : chrome);
    return _Element.image(source, maxWidth: cap);
  }

  // Markdown image or the HTML img §563 emits for a
  // declared-small/chrome image (width attribute kept).
  static final RegExp _imageToken = RegExp(
    r'!\[([^\]]*)\]\(([^)]+)\)'
    r'|<img[^>]*src="([^"]+)"[^>]*>',
    caseSensitive: false,
  );

  static (String, String, double?) _tokenImage(RegExpMatch match) {
    if (match.group(2) != null) {
      return (match.group(2)!.trim(), match.group(1)!.trim(), null);
    }
    final String tag = match.group(0)!;
    final String alt =
        RegExp(
          r'alt="([^"]*)"',
          caseSensitive: false,
        ).firstMatch(tag)?.group(1) ??
        '';
    final double? width = double.tryParse(
      RegExp(
            r'width="(\d+(?:\.\d+)?)"',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '',
    );
    return (
      (match.group(3) ?? '').replaceAll('&amp;', '&').trim(),
      alt.replaceAll('&amp;', '&').trim(),
      width,
    );
  }

  static List<_Element> _bodyElements(String body) {
    final List<_Element> out = [];
    for (final String raw in body.split('\n')) {
      final String line = raw.trim();
      if (line.isEmpty) {
        out.add(_Element.text('', size: 6, spaceAfter: 4));
      } else if (line.startsWith('### ')) {
        out.add(
          _Element.text(
            _strip(line.substring(4)),
            size: 13,
            bold: true,
            spaceAfter: 4,
          ),
        );
      } else if (line.startsWith('## ')) {
        out.add(
          _Element.text(
            _strip(line.substring(3)),
            size: 15,
            bold: true,
            spaceAfter: 5,
          ),
        );
      } else if (line.startsWith('# ')) {
        out.add(
          _Element.text(
            _strip(line.substring(2)),
            size: 17,
            bold: true,
            spaceAfter: 6,
          ),
        );
      } else if (_imageToken.hasMatch(line)) {
        // §518/§543/§563: an image embedded in the body —
        // standalone, inline in a text line, linked, or an
        // HTML img carrying its declared icon width —
        // travels as an image in its place, never as the
        // literal '$1' the old _strip produced. Text
        // segments around it keep their order.
        final String unwrapped = line.replaceAllMapped(
          RegExp(r'\[(!\[[^\]]*\]\([^)]+\))\]\([^)]*\)'),
          (match) => match.group(1) ?? '',
        );
        int at = 0;
        for (final RegExpMatch match in _imageToken.allMatches(unwrapped)) {
          final String before = _strip(
            unwrapped.substring(at, match.start),
          ).trim();
          if (before.isNotEmpty) {
            out.add(_Element.text(before, size: 11, spaceAfter: 4));
          }
          final (String src, String alt, double? width) = _tokenImage(match);
          if (src.isNotEmpty) out.add(_imageElement(src, width: width));
          // A standalone image keeps its caption; an inline
          // icon's alt is not a caption paragraph.
          if (alt.isNotEmpty &&
              before.isEmpty &&
              _strip(unwrapped.substring(match.end)).trim().isEmpty) {
            out.add(_Element.text(alt, size: 10, italic: true, spaceAfter: 6));
          }
          at = match.end;
        }
        final String after = _strip(unwrapped.substring(at)).trim();
        if (after.isNotEmpty) {
          out.add(_Element.text(after, size: 11, spaceAfter: 4));
        }
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        out.add(
          _Element.text(
            '•  ${_strip(line.substring(2))}',
            size: 11,
            spaceAfter: 3,
          ),
        );
      } else if (line.startsWith('> ')) {
        out.add(
          _Element.text(
            _strip(line.substring(2)),
            size: 11,
            italic: true,
            indent: 18,
            spaceAfter: 4,
          ),
        );
      } else {
        out.add(_Element.text(_strip(line), size: 11, spaceAfter: 4));
      }
    }
    return out;
  }

  // §518: Dart's replaceAll does not expand '$1' — wiki
  // exports showed a literal $1 for every link/image.
  // replaceAllMapped keeps the link words / image alt.
  static String _strip(String value) => value
      .replaceAllMapped(
        RegExp(r'<img[^>]*alt="([^"]*)"[^>]*>', caseSensitive: false),
        (match) => match.group(1) ?? '',
      )
      .replaceAll(RegExp(r'<img[^>]*>', caseSensitive: false), '')
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('`', '')
      .replaceAllMapped(
        RegExp(r'!\[([^\]]*)\]\([^)]*\)'),
        (match) => match.group(1) ?? '',
      )
      .replaceAllMapped(
        RegExp(r'\[([^\]]*)\]\([^)]*\)'),
        (match) => match.group(1) ?? '',
      );

  static List<String> _chunks(String text) {
    if (text.length <= 500) return [text];
    final List<String> out = [];
    String current = '';
    for (final String word in text.split(RegExp(r'\s+'))) {
      if (current.isNotEmpty && current.length + 1 + word.length > 500) {
        out.add(current);
        current = word;
      } else {
        current = current.isEmpty ? word : '$current $word';
      }
      while (current.length > 500) {
        out.add(current.substring(0, 500));
        current = current.substring(500);
      }
    }
    if (current.isNotEmpty) out.add(current);
    return out;
  }

  static Future<_DecodedImage?> _renderTextImage(
    String text, {
    required double size,
    required bool bold,
    required bool italic,
    required double indent,
  }) async {
    try {
      const double scale = 2;
      const double contentWidth = 612 - 96;
      final double width = (contentWidth - indent) * scale;
      final ui.ParagraphBuilder builder =
          ui.ParagraphBuilder(
              ui.ParagraphStyle(
                fontSize: size * scale,
                fontWeight: bold ? ui.FontWeight.bold : ui.FontWeight.normal,
                fontStyle: italic ? ui.FontStyle.italic : ui.FontStyle.normal,
                height: 1.35,
              ),
            )
            ..pushStyle(
              ui.TextStyle(
                color: const ui.Color(0xFF000000),
                fontSize: size * scale,
                fontWeight: bold ? ui.FontWeight.bold : ui.FontWeight.normal,
                fontStyle: italic ? ui.FontStyle.italic : ui.FontStyle.normal,
              ),
            )
            ..addText(text);
      final ui.Paragraph paragraph = builder.build()
        ..layout(ui.ParagraphConstraints(width: width));
      final double height = paragraph.height;
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final ui.Canvas canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width, height),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      canvas.drawParagraph(paragraph, ui.Offset.zero);
      final ui.Image image = await recorder.endRecording().toImage(
        width.ceil(),
        height.ceil(),
      );
      final ByteData? rgba = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rgba == null) return null;
      final Uint8List source = rgba.buffer.asUint8List();
      final Uint8List rgb = Uint8List(image.width * image.height * 3);
      int o = 0;
      for (int i = 0; i < source.length; i += 4) {
        rgb[o++] = source[i];
        rgb[o++] = source[i + 1];
        rgb[o++] = source[i + 2];
      }
      return _DecodedImage(
        image.width,
        image.height,
        ZLibEncoder().convert(rgb),
      );
    } on Object {
      return null;
    }
  }

  static Future<_DecodedImage?> _decode(String source) async {
    try {
      final Uint8List bytes;
      if (source.startsWith('data:')) {
        // §561: an offline FANBOX snapshot inlines its
        // images as data URIs. Decoding must read the
        // base64 payload itself; treating it as a file path
        // failed and the fallback printed the base64 tail
        // as "Image: <base64>" text in the PDF.
        final int comma = source.indexOf(',');
        if (comma < 0) return null;
        final String header = source.substring(0, comma).toLowerCase();
        final String payload = source.substring(comma + 1);
        bytes = header.contains(';base64')
            ? base64Decode(payload.replaceAll(RegExp(r'\s+'), ''))
            : Uint8List.fromList(utf8.encode(Uri.decodeComponent(payload)));
      } else if (source.startsWith('http')) {
        final HttpClient client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final HttpClientRequest request = await client.getUrl(
            Uri.parse(resolveMediaUrl(source)),
          );
          // §518: wiki/CDN images that display in the app
          // (Referer/session headers + a browser UA) must
          // also download for the export; a bare Dart
          // request was answered 403 and the image vanished.
          request.headers.set(
            HttpHeaders.userAgentHeader,
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
          );
          request.headers.set(HttpHeaders.acceptHeader, 'image/*,*/*');
          mediaHttpHeaders(source)?.forEach(request.headers.set);
          final HttpClientResponse response = await request.close();
          if (response.statusCode != 200) return null;
          bytes = await response
              .fold<BytesBuilder>(
                BytesBuilder(),
                (builder, chunk) => builder..add(chunk),
              )
              .then((builder) => builder.takeBytes());
        } finally {
          client.close(force: true);
        }
      } else {
        final File file = File(source);
        if (!await file.exists()) return null;
        bytes = await file.readAsBytes();
      }
      final ui.Codec codec = await ui.instantiateImageCodec(bytes);
      final ui.FrameInfo frame = await codec.getNextFrame();
      final ByteData? rgba = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rgba == null) return null;
      final int width = frame.image.width;
      final int height = frame.image.height;
      // Cap the embedded size: downscale by sampling when huge.
      final int step = (width * height > 1600 * 1600) ? 2 : 1;
      final int outWidth = width ~/ step;
      final int outHeight = height ~/ step;
      final Uint8List rgb = Uint8List(outWidth * outHeight * 3);
      final Uint8List sourceBytes = rgba.buffer.asUint8List();
      int o = 0;
      for (int y = 0; y < outHeight; y++) {
        for (int x = 0; x < outWidth; x++) {
          final int i = ((y * step) * width + x * step) * 4;
          rgb[o++] = sourceBytes[i];
          rgb[o++] = sourceBytes[i + 1];
          rgb[o++] = sourceBytes[i + 2];
        }
      }
      return _DecodedImage(outWidth, outHeight, ZLibEncoder().convert(rgb));
    } catch (_) {
      return null;
    }
  }

  static List<int> _render(List<_Element> elements) {
    const double pageWidth = 612;
    const double pageHeight = 842;
    const double margin = 48;
    const double contentWidth = pageWidth - margin * 2;
    // Paginate into pages of draw operations.
    final List<List<String>> pages = [[]];
    final List<_DecodedImage> images = [];
    double y = pageHeight - margin;
    void newPage() {
      pages.add([]);
      y = pageHeight - margin;
    }

    String escape(String value) {
      final StringBuffer out = StringBuffer();
      for (final int rune in value.runes) {
        if (rune == 0x5C) {
          out.write(r'\\');
        } else if (rune == 0x28) {
          out.write(r'\(');
        } else if (rune == 0x29) {
          out.write(r'\)');
        } else if (rune >= 0x20 && rune <= 0xFF) {
          out.writeCharCode(rune);
        } else if (rune == 0x2022) {
          out.writeCharCode(0x95); // WinAnsi bullet
        } else if (rune == 0x2014 || rune == 0x2013) {
          out.write('-');
        } else if (rune == 0x201C || rune == 0x201D) {
          out.write('"');
        } else if (rune == 0x2018 || rune == 0x2019) {
          out.write("'");
        } else if (rune == 0x2026) {
          out.write('...');
        } else {
          out.write('?');
        }
      }
      return out.toString();
    }

    for (final _Element element in elements) {
      if (element.imageSource != null) {
        final _DecodedImage? image = element.decoded;
        if (image == null) {
          final String label = element.sourceLabel;
          element
            ..imageSource = null
            // §561: never dump a data URI/base64 payload
            // (or any huge source) as fallback text.
            ..text = label.startsWith('data:') || label.length > 160
                ? 'Image'
                : 'Image: ${label.split('/').last}'
            ..size = 10;
        } else {
          final double available = contentWidth - element.indent;
          // §563: never stretch an icon/badge/logo (or any
          // naturally tiny image) to the full column; a
          // declared/chrome cap wins, else a small source
          // draws near its natural size. Content images
          // keep the full width as before.
          double drawWidth = available;
          if (element.maxWidth != null && element.maxWidth! < drawWidth) {
            drawWidth = element.maxWidth!;
          } else if (!element.isTextImage && image.width <= 96) {
            final double natural = (image.width * 1.5).clamp(24, 96);
            if (natural < drawWidth) drawWidth = natural;
          }
          double drawHeight = image.height * (drawWidth / image.width);
          const double maxHeight = 420;
          if (!element.isTextImage && drawHeight > maxHeight) {
            drawHeight = maxHeight;
            drawWidth = image.width * (maxHeight / image.height);
          }
          if (y - drawHeight < margin) newPage();
          images.add(image);
          final int index = images.length - 1;
          final double x = element.isTextImage
              ? margin + element.indent
              : margin + (contentWidth - drawWidth) / 2;
          pages.last.add(
            'q ${drawWidth.toStringAsFixed(1)} 0 0 '
            '${drawHeight.toStringAsFixed(1)} ${x.toStringAsFixed(1)} '
            '${(y - drawHeight).toStringAsFixed(1)} cm /Im$index Do Q',
          );
          y -= drawHeight + (element.isTextImage ? 4 : 12);
          continue;
        }
      }
      final double size = element.size;
      final double lineHeight = size * 1.35;
      final int maxChars = ((contentWidth - element.indent) / (size * 0.52))
          .floor();
      for (final String line in _wrap(element.text, maxChars)) {
        if (y - lineHeight < margin) newPage();
        y -= lineHeight;
        if (line.isNotEmpty) {
          final String font = element.bold
              ? '/F2'
              : element.italic
              ? '/F3'
              : '/F1';
          pages.last.add(
            'BT $font ${size.toStringAsFixed(0)} Tf '
            '${(margin + element.indent).toStringAsFixed(0)} '
            '${y.toStringAsFixed(1)} Td (${escape(line)}) Tj ET',
          );
        }
      }
      y -= element.spaceAfter;
    }
    // Page numbers.
    for (int i = 0; i < pages.length; i++) {
      pages[i].add('BT /F1 9 Tf 300 28 Td (${i + 1} / ${pages.length}) Tj ET');
    }

    final BytesBuilder pdf = BytesBuilder()..add(latin1.encode('%PDF-1.4\n'));
    final List<int> offsets = [];
    void obj(String content) {
      offsets.add(pdf.length);
      pdf.add(latin1.encode('${offsets.length} 0 obj\n$content\nendobj\n'));
    }

    void streamObj(String dict, List<int> data) {
      offsets.add(pdf.length);
      pdf
        ..add(latin1.encode('${offsets.length} 0 obj\n$dict\nstream\n'))
        ..add(data)
        ..add(latin1.encode('\nendstream\nendobj\n'));
    }

    final int pageCount = pages.length;
    final int fontRegular = 3 + pageCount * 2;
    final int fontBold = fontRegular + 1;
    final int fontItalic = fontRegular + 2;
    final int firstImage = fontItalic + 1;
    obj('<< /Type /Catalog /Pages 2 0 R >>');
    obj(
      '<< /Type /Pages /Kids ['
      '${[for (int i = 0; i < pageCount; i++) '${3 + i * 2} 0 R'].join(' ')}'
      '] /Count $pageCount >>',
    );
    final String xobjects = images.isEmpty
        ? ''
        : '/XObject << ${[for (int i = 0; i < images.length; i++) '/Im$i ${firstImage + i} 0 R'].join(' ')} >>';
    for (int i = 0; i < pageCount; i++) {
      obj(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] '
        '/Contents ${4 + i * 2} 0 R /Resources << /Font << '
        '/F1 $fontRegular 0 R /F2 $fontBold 0 R /F3 $fontItalic 0 R >> '
        '$xobjects >> >>',
      );
      final List<int> content = latin1.encode(pages[i].join('\n'));
      streamObj('<< /Length ${content.length} >>', content);
    }
    obj(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica '
      '/Encoding /WinAnsiEncoding >>',
    );
    obj(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold '
      '/Encoding /WinAnsiEncoding >>',
    );
    obj(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Oblique '
      '/Encoding /WinAnsiEncoding >>',
    );
    for (final _DecodedImage image in images) {
      streamObj(
        '<< /Type /XObject /Subtype /Image /Width ${image.width} '
        '/Height ${image.height} /ColorSpace /DeviceRGB '
        '/BitsPerComponent 8 /Filter /FlateDecode '
        '/Length ${image.compressed.length} >>',
        image.compressed,
      );
    }
    final int xref = pdf.length;
    final StringBuffer tail = StringBuffer()
      ..write('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
    for (final int offset in offsets) {
      tail.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    tail.write(
      'trailer << /Size ${offsets.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF',
    );
    pdf.add(latin1.encode(tail.toString()));
    return pdf.takeBytes();
  }

  static List<String> _wrap(String text, int maxChars) {
    if (text.isEmpty) return const [''];
    final List<String> lines = [];
    String current = '';
    for (final String word in text.split(RegExp(r'\s+'))) {
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= maxChars) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
      while (current.length > maxChars) {
        lines.add(current.substring(0, maxChars));
        current = current.substring(maxChars);
      }
    }
    if (current.isNotEmpty) lines.add(current);
    return lines;
  }
}

class _Element {
  _Element.text(
    this.text, {
    required this.size,
    this.bold = false,
    this.italic = false,
    this.indent = 0,
    this.spaceAfter = 4,
  }) : imageSource = null,
       sourceLabel = '',
       maxWidth = null;

  _Element.textImage(_DecodedImage image, {this.indent = 0})
    : text = '',
      size = 11,
      bold = false,
      italic = false,
      spaceAfter = 4,
      imageSource = 'text-image',
      sourceLabel = '',
      maxWidth = null,
      decoded = image,
      isTextImage = true;

  _Element.image(String source, {this.maxWidth})
    : text = '',
      size = 11,
      bold = false,
      italic = false,
      indent = 0,
      spaceAfter = 12,
      imageSource = source,
      sourceLabel = source;

  String text;
  double size;
  final bool bold;
  final bool italic;
  final double indent;
  final double spaceAfter;
  String? imageSource;
  final String sourceLabel;
  final double? maxWidth;
  _DecodedImage? decoded;
  bool isTextImage = false;
}

class _DecodedImage {
  const _DecodedImage(this.width, this.height, this.compressed);
  final int width;
  final int height;
  final List<int> compressed;
}
