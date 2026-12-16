import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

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
    final String bodyText = cover.isEmpty
        ? (body ?? '')
        : (body ?? '').replaceAll(
            RegExp(r'!\[[^\]]*\]\(' + RegExp.escape(cover) + r'\)'),
            '',
          );
    final List<_Element> elements = [
      if (cover.isNotEmpty) _Element.image(cover),
      _Element.text(title.trim(), size: 22, bold: true, spaceAfter: 6),
      if (subtitle != null && subtitle.trim().isNotEmpty)
        _Element.text(subtitle.trim(), size: 12, italic: true, spaceAfter: 12),
      ..._bodyElements(bodyText),
      for (final String image in images.skip(1)) _Element.image(image),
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
    // reference as text instead of vanishing.
    for (final _Element element in elements) {
      if (element.imageSource != null) {
        element.decoded = await _decode(element.imageSource!);
      }
    }
    return _render(elements);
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
      } else if (RegExp(r'^!\[([^\]]*)\]\(([^)]+)\)$').hasMatch(line)) {
        // §518: a wiki/journal image embedded in the body
        // travels as an image in its place, never as the
        // literal '$1' the old _strip produced.
        final RegExpMatch match = RegExp(
          r'^!\[([^\]]*)\]\(([^)]+)\)$',
        ).firstMatch(line)!;
        out.add(_Element.image(match.group(2)!.trim()));
        final String alt = match.group(1)!.trim();
        if (alt.isNotEmpty) {
          out.add(_Element.text(alt, size: 10, italic: true, spaceAfter: 6));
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

  static Future<_DecodedImage?> _decode(String source) async {
    try {
      final Uint8List bytes;
      if (source.startsWith('http')) {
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
          element
            ..imageSource = null
            ..text = 'Image: ${element.sourceLabel}'
            ..size = 10;
        } else {
          final double scale = contentWidth / image.width;
          double drawWidth = contentWidth;
          double drawHeight = image.height * scale;
          const double maxHeight = 420;
          if (drawHeight > maxHeight) {
            drawHeight = maxHeight;
            drawWidth = image.width * (maxHeight / image.height);
          }
          if (y - drawHeight < margin) newPage();
          images.add(image);
          final int index = images.length - 1;
          final double x = margin + (contentWidth - drawWidth) / 2;
          pages.last.add(
            'q ${drawWidth.toStringAsFixed(1)} 0 0 '
            '${drawHeight.toStringAsFixed(1)} ${x.toStringAsFixed(1)} '
            '${(y - drawHeight).toStringAsFixed(1)} cm /Im$index Do Q',
          );
          y -= drawHeight + 12;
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
       sourceLabel = '';

  _Element.image(String source)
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
  _DecodedImage? decoded;
}

class _DecodedImage {
  const _DecodedImage(this.width, this.height, this.compressed);
  final int width;
  final int height;
  final List<int> compressed;
}
