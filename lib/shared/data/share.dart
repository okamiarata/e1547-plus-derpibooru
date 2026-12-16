import 'package:e1547/shared/data/chrome_images.dart';
import 'package:e1547/shared/data/l10n.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

abstract final class Share {
  /// §387: query keys that must never travel in a shared
  /// link (sessions, tokens, signed URLs).
  static const Set<String> _secretKeys = {
    'key',
    'token',
    'access_token',
    'api_key',
    'apikey',
    'auth',
    'authorization',
    'cookie',
    'session',
    'sessionid',
    'phpseessid',
    'phpsessid',
    'csrf',
    'x-csrf-token',
    'password',
    'secret',
    'signature',
    'sig',
    'expires',
  };

  /// §387: strips credentials/secrets from a URL before
  /// sharing: userinfo and secret query parameters go,
  /// everything else (the original link) stays.
  static String sanitizeUrl(String raw) {
    final Uri? uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return raw.trim();
    final Map<String, String> query = {
      for (final MapEntry<String, String> e in uri.queryParameters.entries)
        if (!_secretKeys.contains(e.key.toLowerCase())) e.key: e.value,
    };
    final Uri clean = uri.replace(
      userInfo: '',
      queryParameters: query.isEmpty ? null : query,
    );
    // Uri.replace keeps the old query when given null/empty,
    // so rebuild without it when every parameter was secret.
    return query.isEmpty && uri.hasQuery
        ? clean.replace(query: '').toString().replaceAll(RegExp(r'\?$'), '')
        : clean.toString();
  }

  /// §387: the share text for one piece of app content:
  /// title, optional body, and the sanitized original link.
  static String contentText({
    required String title,
    String? url,
    String? body,
  }) {
    final List<String> parts = [
      if (title.trim().isNotEmpty) title.trim(),
      if (body != null && body.trim().isNotEmpty) body.trim(),
      if (url != null && url.trim().isNotEmpty) sanitizeUrl(url),
    ];
    return parts.join('\n\n');
  }

  /// §387: share any app content natively. A local file
  /// that exists travels as a file; otherwise the title +
  /// original link (or exportable local text) travels as
  /// text. Never shares secrets/sessions.
  static Future<void> content(
    BuildContext context, {
    required String title,
    String? url,
    String? body,
    String? filePath,
    bool export = false,
  }) async {
    if (export) {
      await exportContent(
        context,
        title: title,
        url: url,
        body: body,
        filePath: filePath,
      );
      return;
    }
    if (filePath != null &&
        filePath.isNotEmpty &&
        await File(filePath).exists()) {
      if (!context.mounted) return;
      await file(context, filePath);
      return;
    }
    if (!context.mounted) return;
    await text(context, contentText(title: title, url: url, body: body));
  }

  /// §390: the shared Export row beside Share.
  static PopupMenuItem<String> exportPopupMenuItem({
    String value = 'export',
    BuildContext? context,
  }) => PopupMenuItem<String>(
    value: value,
    child: Row(
      children: [
        const Icon(Icons.file_download_outlined),
        const SizedBox(width: 16),
        Flexible(child: Text(context?.tr('Export') ?? 'Export')),
      ],
    ),
  );

  static String _safeBase(String title) {
    final String safe = title
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '-')
        .toLowerCase();
    return safe.isEmpty ? 'fluffyhoofs' : safe;
  }

  /// §495: drop consecutive duplicate images (a comic
  /// cover that is also its first page) so exports gain
  /// no extra image page.
  static List<String> dedupeConsecutiveImages(List<String> images) {
    final List<String> out = [];
    for (final String image in images) {
      if (out.isEmpty || out.last != image) out.add(image);
    }
    return out;
  }

  /// §390: export bytes to a user-chosen local path.
  /// Android/iOS use the system save sheet (SAF on
  /// Android, bytes required); desktop uses its save
  /// dialog. Complete content, no secrets added.
  static Future<void> exportBytes(
    BuildContext context,
    List<int> data,
    String name,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final String ext = extension(name).replaceFirst('.', '');
    try {
      final String? output = await FilePicker.platform.saveFile(
        dialogTitle: 'Export',
        fileName: name,
        type: ext.isEmpty ? FileType.any : FileType.custom,
        allowedExtensions: ext.isEmpty ? null : [ext],
        bytes: Uint8List.fromList(data),
      );
      if (output == null) return;
      // Desktop dialogs only return the chosen path;
      // mobile save sheets already wrote the bytes.
      if (!Platform.isAndroid && !Platform.isIOS) {
        await File(output).writeAsBytes(data);
      }
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Exported ${basename(output)}'),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not export: $e')));
    }
  }

  static Future<void> exportText(
    BuildContext context,
    String text,
    String name,
  ) => exportBytes(context, utf8.encode(text), name);

  /// §390: export any app content locally: an existing
  /// local file copies as-is; otherwise title + body +
  /// sanitized original link save as a text file.
  static Future<void> exportContent(
    BuildContext context, {
    required String title,
    String? url,
    String? body,
    String? filePath,
  }) async {
    if (filePath != null &&
        filePath.isNotEmpty &&
        await File(filePath).exists()) {
      if (!context.mounted) return;
      await exportBytes(
        context,
        await File(filePath).readAsBytes(),
        basename(filePath),
      );
      return;
    }
    if (!context.mounted) return;
    await exportBytes(
      context,
      utf8.encode(contentText(title: title, url: url, body: body)),
      '${_safeBase(title)}.txt',
    );
  }

  /// §387: the shared Share row for popup menus.
  static PopupMenuItem<String> popupMenuItem({
    String value = 'share',
    BuildContext? context,
  }) => PopupMenuItem<String>(
    value: value,
    child: Row(
      children: [
        const Icon(Icons.share_outlined),
        const SizedBox(width: 16),
        Flexible(child: Text(context?.tr('Share') ?? 'Share')),
      ],
    ),
  );

  /// §387/§487: styled Markdown export of complex local
  /// content (Journals/Notes): cover image, title, subtitle
  /// as a quote, the body as written, then every remaining
  /// image as an embedded gallery with captions, tags and
  /// the sanitized original link. Images already embedded
  /// in the body are not repeated. No secrets.
  static String markdown({
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
  }) {
    String embed(String image, String alt) {
      // §563: a chrome icon/badge/logo in the cover/gallery
      // keeps its small display width, never full column.
      final double? chrome = chromeImageExportWidth(image);
      if (chrome != null) {
        final String src = image.startsWith('http')
            ? sanitizeUrl(image)
            : image;
        return '<img src="${src.replaceAll('&', '&amp;')}" '
            'alt="${alt.replaceAll('"', '&quot;')}" '
            'width="${chrome.round()}">';
      }
      return image.startsWith('http')
          ? '![$alt](${sanitizeUrl(image)})'
          : '![$alt]($image)';
    }

    // §518: the cover opens the document even when the
    // body embeds it too (a wiki article's first image) —
    // that body occurrence is removed, not repeated, and
    // the image never ends up below the title or missing.
    final List<String> allImages = dedupeConsecutiveImages([
      for (final String image in imageUrls)
        if (image.trim().isNotEmpty) image.trim(),
    ]);
    final String cover = allImages.firstOrNull ?? '';
    String bodyText = body?.trim() ?? '';
    if (cover.isNotEmpty) {
      // §540: only the first body occurrence is the cover
      // duplicate; a repeated image later in the body is
      // content and stays in place.
      bodyText = bodyText
          .replaceFirst(
            RegExp(r'!\[[^\]]*\]\(' + RegExp.escape(cover) + r'\)'),
            '',
          )
          .trim();
    }
    final List<String> images = [
      for (final String image in allImages)
        if (image == cover || !bodyText.contains(image)) image,
    ];
    final StringBuffer out = StringBuffer();
    // Cover: the first image opens the document, like the
    // journal card.
    if (images.isNotEmpty) {
      out.writeln('${embed(images.first, title.trim())}\n');
    }
    out.writeln('# ${title.trim()}');
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      out.writeln('\n> ${subtitle.trim()}');
    }
    if (bodyText.isNotEmpty) {
      out.writeln('\n$bodyText');
    }
    final List<String> gallery = images.skip(1).toList();
    if (gallery.isNotEmpty) {
      out.writeln('\n---');
      for (int i = 0; i < gallery.length; i++) {
        out.writeln('\n${embed(gallery[i], 'Image ${i + 2}')}');
      }
    }
    if (tags.isNotEmpty || (url != null && url.trim().isNotEmpty)) {
      out.writeln('\n---');
    }
    if (tags.isNotEmpty) {
      out.writeln('\n${tags.map((t) => '#$t').join(' ')}');
    }
    if (url != null && url.trim().isNotEmpty) {
      final String clean = sanitizeUrl(url);
      out.writeln('\n[Original]($clean)');
    }
    return out.toString();
  }

  /// §387: minimal multi-page text PDF (no extra package)
  /// for sharing complex Journals/Notes as a document.
  static List<int> pdfBytes({required String title, required String body}) {
    String clean(String value) => value
        .replaceAll('\\', '/')
        .replaceAll('(', '[')
        .replaceAll(')', ']')
        .replaceAll(RegExp(r'[^\x20-\x7E\n]'), '?');
    final List<String> lines = [];
    for (final String raw in clean('$title\n\n$body').split('\n')) {
      String line = raw;
      while (line.length > 92) {
        lines.add(line.substring(0, 92));
        line = line.substring(92);
      }
      lines.add(line);
    }
    final List<List<String>> pages = [
      for (int i = 0; i < lines.length; i += 44)
        lines.sublist(i, i + 44 > lines.length ? lines.length : i + 44),
    ];
    if (pages.isEmpty) pages.add(const ['']);
    final StringBuffer pdf = StringBuffer('%PDF-1.4\n');
    final List<int> offsets = [];
    void obj(String content) {
      offsets.add(pdf.length);
      pdf.write('${offsets.length} 0 obj\n$content\nendobj\n');
    }

    final int fontObj = 3 + pages.length * 2;
    obj('<< /Type /Catalog /Pages 2 0 R >>');
    obj(
      '<< /Type /Pages /Kids ['
      '${[for (int i = 0; i < pages.length; i++) '${3 + i * 2} 0 R'].join(' ')}'
      '] /Count ${pages.length} >>',
    );
    for (int i = 0; i < pages.length; i++) {
      final StringBuffer stream = StringBuffer(
        'BT /F1 11 Tf 48 792 Td 14 TL\n',
      );
      for (final String line in pages[i]) {
        stream.writeln('($line) Tj T*');
      }
      stream.write('ET');
      obj(
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] '
        '/Contents ${4 + i * 2} 0 R '
        '/Resources << /Font << /F1 $fontObj 0 R >> >> >>',
      );
      obj('<< /Length ${stream.length} >>\nstream\n$stream\nendstream');
    }
    obj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
    final int xref = pdf.length;
    pdf.write('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
    for (final int offset in offsets) {
      pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
    }
    pdf.write(
      'trailer << /Size ${offsets.length + 1} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF',
    );
    return latin1.encode(pdf.toString());
  }

  /// §388: valid EPUB ebook export for complex content
  /// (Comics, Creator sections, Journals/Notes, Characters,
  /// Stories, Lore): mimetype stored first/uncompressed,
  /// container, OPF manifest/spine, nav and one XHTML
  /// chapter with title, subtitle, body paragraphs, tags,
  /// sanitized image/original links. No secrets.
  static List<int> epubBytes({
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
    Map<String, List<int>> embeddedImages = const {},
  }) {
    String esc(String value) => value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
    final String safeTitle = title.trim().isEmpty
        ? 'FluffyHoofs'
        : title.trim();
    final String identifier =
        'urn:fluffyhoofs:${Object.hash(safeTitle, subtitle, body).abs()}';
    // §510: cover image at the very top of the chapter,
    // above the title (like Markdown §487/PDF); remaining
    // images stay after the body, cover not repeated.
    final List<String> images = [
      for (final String image in imageUrls)
        if (image.trim().isNotEmpty) image.trim(),
    ];
    final String cover = images.firstOrNull ?? '';
    String figure(String image, String alt, {double? width}) {
      // §563: chrome/declared-small images keep their
      // display width in the EPUB instead of filling the
      // page (social icons, badges, newsletter logo).
      final double? chrome = chromeImageExportWidth(image);
      final double? cap = width == null
          ? chrome
          : (chrome == null || width < chrome ? width : chrome);
      final String style = cap == null
          ? ''
          : ' style="width:${cap.round()}px;max-width:100%"';
      final int embeddedIndex = embeddedImages.keys.toList().indexOf(image);
      return embeddedIndex >= 0
          ? '<figure><img src="images/img$embeddedIndex'
                '${_imageExtension(image)}" alt="${esc(alt)}"$style/></figure>'
          : image.startsWith('http')
          ? '<figure><img src="${esc(sanitizeUrl(image))}" '
                'alt="${esc(alt)}"$style/></figure>'
          : '<p>${esc(alt.isEmpty ? 'Image' : alt)}</p>';
    }

    final StringBuffer chapter = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="utf-8"?>')
      ..writeln(
        '<html xmlns="http://www.w3.org/1999/xhtml">'
        '<head><title>${esc(safeTitle)}</title>'
        '<link rel="stylesheet" type="text/css" href="style.css"/></head>'
        '<body>',
      );
    if (cover.isNotEmpty) chapter.writeln(figure(cover, safeTitle));
    chapter.writeln('<h1>${esc(safeTitle)}</h1>');
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      chapter.writeln('<p><em>${esc(subtitle.trim())}</em></p>');
    }
    if (body != null && body.trim().isNotEmpty) {
      bool coverSkipped = false;
      for (final String paragraph in body.trim().split(RegExp(r'\n\s*\n'))) {
        final String text = paragraph.trim();
        final RegExpMatch? imageMatch = RegExp(
          r'^!\[([^\]]*)\]\(([^)]+)\)$',
        ).firstMatch(text);
        final RegExpMatch? htmlImageMatch = RegExp(
          r'^<img[^>]*src="([^"]+)"[^>]*>$',
          caseSensitive: false,
        ).firstMatch(text);
        if (((imageMatch != null && imageMatch.group(2) == cover) ||
                (htmlImageMatch != null &&
                    htmlImageMatch.group(1)!.replaceAll('&amp;', '&') ==
                        cover)) &&
            !coverSkipped) {
          // §540: repeated cover image later stays.
          coverSkipped = true;
          continue;
        } else if (imageMatch != null || htmlImageMatch != null) {
          final String src = imageMatch != null
              ? imageMatch.group(2)!
              : htmlImageMatch!.group(1)!.replaceAll('&amp;', '&');
          final String alt = imageMatch != null
              ? imageMatch.group(1)!
              : (RegExp(
                      r'alt="([^"]*)"',
                      caseSensitive: false,
                    ).firstMatch(text)?.group(1) ??
                    '');
          final double? width = double.tryParse(
            RegExp(
                  r'width="(\d+(?:\.\d+)?)"',
                  caseSensitive: false,
                ).firstMatch(text)?.group(1) ??
                '',
          );
          chapter.writeln(figure(src, alt, width: width));
        } else if (text.startsWith('### ')) {
          chapter.writeln('<h3>${esc(text.substring(4))}</h3>');
        } else if (text.startsWith('## ')) {
          chapter.writeln('<h2>${esc(text.substring(3))}</h2>');
        } else if (text.startsWith('# ')) {
          chapter.writeln('<h2>${esc(text.substring(2))}</h2>');
        } else if (text.startsWith('> ')) {
          chapter.writeln('<blockquote>${esc(text.substring(2))}</blockquote>');
        } else {
          // §518: inline wiki links/images become real
          // <a>/<img> instead of raw [words](url) text.
          chapter.writeln('<p>${_epubInline(text, embeddedImages)}</p>');
        }
      }
    }
    for (final String image in images.skip(1)) {
      // §388/§488: no image is excluded; fetched images embed
      // inside the EPUB, the rest keep their link/reference.
      if (body != null && body.contains(image)) continue;
      chapter.writeln(figure(image, ''));
    }
    if (tags.isNotEmpty) {
      chapter.writeln('<p>${esc(tags.map((t) => '#$t').join(' '))}</p>');
    }
    if (url != null && url.trim().isNotEmpty) {
      final String clean = sanitizeUrl(url);
      chapter.writeln('<p><a href="${esc(clean)}">${esc(clean)}</a></p>');
    }
    chapter.writeln('</body></html>');
    final String nav =
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<html xmlns="http://www.w3.org/1999/xhtml" '
        'xmlns:epub="http://www.idpf.org/2007/ops">'
        '<head><title>${esc(safeTitle)}</title></head><body>'
        '<nav epub:type="toc"><ol>'
        '<li><a href="chapter.xhtml">${esc(safeTitle)}</a></li>'
        '</ol></nav></body></html>';
    final String opf =
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<package xmlns="http://www.idpf.org/2007/opf" '
        'unique-identifier="bookid" version="3.0">'
        '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
        '<dc:identifier id="bookid">${esc(identifier)}</dc:identifier>'
        '<dc:title>${esc(safeTitle)}</dc:title>'
        '<dc:language>en</dc:language>'
        '<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>'
        '</metadata>'
        '<manifest>'
        '<item id="nav" href="nav.xhtml" '
        'media-type="application/xhtml+xml" properties="nav"/>'
        '<item id="chapter" href="chapter.xhtml" '
        'media-type="application/xhtml+xml"/>'
        '<item id="css" href="style.css" media-type="text/css"/>'
        '${[for (int i = 0; i < embeddedImages.length; i++) '<item id="img$i" href="images/img$i'
              '${_imageExtension(embeddedImages.keys.elementAt(i))}" '
              'media-type="${_imageMediaType(embeddedImages.keys.elementAt(i))}"'
              '${i == 0 ? ' properties="cover-image"' : ''}/>'].join()}'
        '</manifest>'
        '<spine><itemref idref="chapter"/></spine>'
        '</package>';
    const String container =
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles>'
        '</container>';
    final ArchiveFile mimetype = ArchiveFile.string(
      'mimetype',
      'application/epub+zip',
    )..compression = CompressionType.none;
    final Archive archive = Archive()
      ..addFile(mimetype)
      ..addFile(ArchiveFile.string('META-INF/container.xml', container))
      ..addFile(ArchiveFile.string('OEBPS/content.opf', opf))
      ..addFile(ArchiveFile.string('OEBPS/nav.xhtml', nav))
      ..addFile(ArchiveFile.string('OEBPS/style.css', _epubCss))
      ..addFile(ArchiveFile.string('OEBPS/chapter.xhtml', chapter.toString()));
    int imageIndex = 0;
    for (final MapEntry<String, List<int>> entry in embeddedImages.entries) {
      archive.addFile(
        ArchiveFile.bytes(
          'OEBPS/images/img$imageIndex${_imageExtension(entry.key)}',
          entry.value,
        ),
      );
      imageIndex++;
    }
    return ZipEncoder().encodeBytes(archive);
  }

  /// §518: one EPUB paragraph with Markdown links/images
  /// inline converted to HTML; everything else escaped.
  static String _epubInline(
    String text,
    Map<String, List<int>> embeddedImages,
  ) {
    String esc(String value) => value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
    final StringBuffer out = StringBuffer();
    int at = 0;
    for (final RegExpMatch match in RegExp(
      r'(!?)\[([^\]]*)\]\(([^)\s]+)\)'
      r'|<img[^>]*src="([^"]+)"[^>]*>',
      caseSensitive: false,
    ).allMatches(text)) {
      out.write(esc(text.substring(at, match.start)).replaceAll('\n', '<br/>'));
      final bool htmlImage = match.group(4) != null;
      final String label = htmlImage
          ? (RegExp(
                  r'alt="([^"]*)"',
                  caseSensitive: false,
                ).firstMatch(match.group(0)!)?.group(1) ??
                '')
          : match.group(2) ?? '';
      final String target = htmlImage
          ? match.group(4)!.replaceAll('&amp;', '&')
          : match.group(3) ?? '';
      if (htmlImage || match.group(1) == '!') {
        final double? declared = double.tryParse(
          RegExp(
                r'width="(\d+(?:\.\d+)?)"',
                caseSensitive: false,
              ).firstMatch(match.group(0)!)?.group(1) ??
              '',
        );
        final double? chrome = chromeImageExportWidth(target);
        final double? cap = declared == null
            ? chrome
            : (chrome == null || declared < chrome ? declared : chrome);
        final String style = cap == null
            ? ''
            : ' style="width:${cap.round()}px;max-width:100%"';
        final int embeddedIndex = embeddedImages.keys.toList().indexOf(target);
        out.write(
          embeddedIndex >= 0
              ? '<img src="images/img$embeddedIndex'
                    '${_imageExtension(target)}" alt="${esc(label)}"$style/>'
              : target.startsWith('http')
              ? '<img src="${esc(sanitizeUrl(target))}" '
                    'alt="${esc(label)}"$style/>'
              : esc(label),
        );
      } else if (target.startsWith('http')) {
        out.write('<a href="${esc(sanitizeUrl(target))}">${esc(label)}</a>');
      } else {
        out.write(esc(label));
      }
      at = match.end;
    }
    out.write(esc(text.substring(at)).replaceAll('\n', '<br/>'));
    return out.toString();
  }

  static const String _epubCss =
      'body{font-family:serif;line-height:1.55;margin:5%;}'
      'h1{font-size:1.7em;line-height:1.2;}'
      'h2{font-size:1.35em;margin-top:1.2em;}'
      'h3{font-size:1.15em;margin-top:1em;}'
      'figure{margin:1em 0;text-align:center;}'
      'img{max-width:100%;height:auto;}'
      'blockquote{margin-left:1em;padding-left:1em;'
      'border-left:3px solid #999;font-style:italic;}'
      '.tags{color:#555;}';

  static String _imageExtension(String source) {
    // §561: data URI mime decides the embedded extension.
    if (source.startsWith('data:')) {
      final String header = source.split(',').first.toLowerCase();
      if (header.contains('image/png')) return '.png';
      if (header.contains('image/gif')) return '.gif';
      if (header.contains('image/webp')) return '.webp';
      if (header.contains('image/svg')) return '.svg';
      return '.jpg';
    }
    final String path = Uri.tryParse(source)?.path ?? source;
    final String ext = extension(path).toLowerCase();
    return const {
          '.jpg',
          '.jpeg',
          '.png',
          '.gif',
          '.webp',
          '.svg',
        }.contains(ext)
        ? ext
        : '.jpg';
  }

  static String _imageMediaType(String source) =>
      switch (_imageExtension(source)) {
        '.png' => 'image/png',
        '.gif' => 'image/gif',
        '.webp' => 'image/webp',
        '.svg' => 'image/svg+xml',
        _ => 'image/jpeg',
      };

  /// §488: EPUB with the journal images embedded inside the
  /// file (fetched/local), styled with CSS and a cover.
  /// An image that cannot be fetched keeps its link.
  static Future<List<int>> epubBytesStyled({
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
  }) async {
    final Map<String, List<int>> embedded = {};
    final Set<String> sources = {
      ...imageUrls,
      if (body != null)
        for (final RegExpMatch match in RegExp(
          r'!\[[^\]]*\]\(([^)]+)\)',
        ).allMatches(body))
          match.group(1)!,
      if (body != null)
        for (final RegExpMatch match in RegExp(
          r'<img[^>]*src="([^"]+)"',
          caseSensitive: false,
        ).allMatches(body))
          match.group(1)!.replaceAll('&amp;', '&'),
    };
    for (final String source in sources) {
      try {
        if (source.startsWith('data:')) {
          // §561: offline snapshot images travel embedded,
          // never as base64 text in the chapter.
          final int comma = source.indexOf(',');
          if (comma >= 0) {
            final String header = source.substring(0, comma).toLowerCase();
            final String payload = source.substring(comma + 1);
            embedded[source] = header.contains(';base64')
                ? base64Decode(payload.replaceAll(RegExp(r'\s+'), ''))
                : utf8.encode(Uri.decodeComponent(payload));
          }
        } else if (source.startsWith('http')) {
          final HttpClient client = HttpClient()
            ..connectionTimeout = const Duration(seconds: 10);
          try {
            final HttpClientRequest request = await client.getUrl(
              Uri.parse(resolveMediaUrl(sanitizeUrl(source))),
            );
            // §518: same headers the app displays wiki/CDN
            // images with, so the EPUB embed does not 403.
            request.headers.set(
              HttpHeaders.userAgentHeader,
              'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
            );
            request.headers.set(HttpHeaders.acceptHeader, 'image/*,*/*');
            mediaHttpHeaders(source)?.forEach(request.headers.set);
            final HttpClientResponse response = await request.close();
            if (response.statusCode == 200) {
              embedded[source] = await response.fold<List<int>>(
                <int>[],
                (all, chunk) => all..addAll(chunk),
              );
            }
          } finally {
            client.close(force: true);
          }
        } else if (await File(source).exists()) {
          embedded[source] = await File(source).readAsBytes();
        }
      } catch (_) {
        // Link/reference stays in the chapter.
      }
    }
    return epubBytes(
      title: title,
      subtitle: subtitle,
      body: body,
      tags: tags,
      imageUrls: imageUrls,
      url: url,
      embeddedImages: embedded,
    );
  }

  /// §387: share generated bytes (PDF/Markdown) natively,
  /// or save them on desktop.
  static Future<void> bytes(
    BuildContext context,
    List<int> data,
    String name, {
    bool export = false,
  }) async {
    if (export) {
      await exportBytes(context, data, name);
      return;
    }
    if (Platform.isAndroid || Platform.isIOS) {
      final File file = File(
        join(await getTemporaryDirectory().then((e) => e.path), name),
      );
      await file.writeAsBytes(data);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } else {
      final messenger = ScaffoldMessenger.of(context);
      final String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Save file',
        fileName: name,
      );
      if (outputFile == null) return;
      await File(outputFile).writeAsBytes(data);
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text('File saved as ${basename(outputFile)}'),
        ),
      );
    }
  }

  /// §387/§491: complex content (posts, Journals/Notes,
  /// Characters, Stories, Lore) shares by origin: the
  /// original link when it has one, the local file as-is,
  /// or a complete styled Markdown/PDF/EPUB document.
  /// Export never drops straight to a .txt: the user
  /// chooses the format here first.
  static Future<void> chooseDocument(
    BuildContext context, {
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
    String? filePath,
    bool export = false,
  }) async {
    final String verb = export ? 'Export' : 'Share';
    // §495: Multimedia audio/video (and any post file) may
    // live at a direct media URL instead of a local path;
    // that still exports as the real file, downloaded
    // as-is. The URL itself is never shared, only the file.
    final bool remoteFile =
        filePath != null &&
        (filePath.startsWith('http://') || filePath.startsWith('https://'));
    final bool hasFile =
        filePath != null &&
        filePath.isNotEmpty &&
        (remoteFile || await File(filePath).exists());
    if (!context.mounted) return;
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          // §495: hovering (desktop) a document format
          // previews its first page: cover, title and the
          // opening text, before exporting anything.
          String? hovered;
          return StatefulBuilder(
            builder: (context, setHover) {
              Widget tile(
                String value,
                IconData icon,
                String label, {
                bool preview = false,
              }) {
                final Widget row = ListTile(
                  leading: Icon(icon),
                  title: Text(context.tr(label)),
                  onTap: () => Navigator.of(context).pop(value),
                );
                if (!preview) return row;
                return MouseRegion(
                  onEnter: (_) => setHover(() => hovered = value),
                  onExit: (_) => setHover(() => hovered = null),
                  child: row,
                );
              }

              final String excerpt = (body ?? subtitle ?? '')
                  .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), '')
                  .trim();
              return SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hovered != null)
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (imageUrls.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: imageUrls.first.startsWith('http')
                                    ? Image.network(
                                        sanitizeUrl(imageUrls.first),
                                        width: 72,
                                        height: 96,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const SizedBox(
                                              width: 72,
                                              height: 96,
                                              child: Icon(
                                                Icons.picture_as_pdf_outlined,
                                              ),
                                            ),
                                      )
                                    : Image.file(
                                        File(imageUrls.first),
                                        width: 72,
                                        height: 96,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const SizedBox(
                                              width: 72,
                                              height: 96,
                                              child: Icon(
                                                Icons.picture_as_pdf_outlined,
                                              ),
                                            ),
                                      ),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                  if (excerpt.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        excerpt,
                                        maxLines: 5,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    tile(
                      'link',
                      Icons.link,
                      url != null && url.isNotEmpty
                          ? '$verb original link'
                          : '$verb as text',
                    ),
                    if (hasFile)
                      tile('file', Icons.attach_file, '$verb file as-is'),
                    tile(
                      'markdown',
                      Icons.description_outlined,
                      '$verb as Markdown',
                      preview: true,
                    ),
                    tile(
                      'pdf',
                      Icons.picture_as_pdf_outlined,
                      '$verb as PDF',
                      preview: true,
                    ),
                    tile(
                      'epub',
                      Icons.menu_book_outlined,
                      '$verb as ebook (EPUB)',
                      preview: true,
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'file' && hasFile) {
      if (remoteFile) {
        await _exportRemoteFile(context, filePath, title, export: export);
        return;
      }
      await content(
        context,
        title: title,
        url: url,
        body: body,
        filePath: filePath,
        export: export,
      );
      return;
    }
    final String base = _safeBase(title);
    switch (choice) {
      case 'markdown':
        if (export) {
          await exportBytes(
            context,
            utf8.encode(
              markdown(
                title: title,
                subtitle: subtitle,
                body: body,
                tags: tags,
                imageUrls: imageUrls,
                url: url,
              ),
            ),
            '$base.md',
          );
          return;
        }
        await asFile(
          context,
          markdown(
            title: title,
            subtitle: subtitle,
            body: body,
            tags: tags,
            imageUrls: imageUrls,
            url: url,
          ),
          '$base.md',
        );
      case 'pdf':
        // §486: styled PDF with the images embedded.
        await bytes(
          context,
          await PdfDocument.build(
            title: title,
            subtitle: subtitle,
            body: body,
            tags: tags,
            imageUrls: [
              for (final String image in imageUrls)
                image.startsWith('http') ? sanitizeUrl(image) : image,
            ],
            url: url == null ? null : sanitizeUrl(url),
          ),
          '$base.pdf',
          export: export,
        );
      case 'epub':
        await bytes(
          context,
          await epubBytesStyled(
            title: title,
            subtitle: subtitle,
            body: body,
            tags: tags,
            imageUrls: imageUrls,
            url: url,
          ),
          '$base.epub',
          export: export,
        );
      default:
        // §562: "Share/Export original link" travels as
        // title + sanitized link ONLY. It used to carry
        // the whole body too, and a complete FANBOX/feed
        // article body (images included) blows past
        // Android's intent size limit, so tapping it did
        // nothing at all. The full body still travels in
        // the Markdown/PDF/EPUB choices; without a link,
        // "Share as text" keeps title + body.
        final bool hasUrl = url != null && url.trim().isNotEmpty;
        await content(
          context,
          title: title,
          url: hasUrl ? url : null,
          body: hasUrl ? null : body,
          export: export,
        );
    }
  }

  /// §495: does this URL point at a downloadable media
  /// file (audio/video/image/document), not a web page or
  /// a live stream playlist?
  static bool isDirectMediaFileUrl(String raw) {
    final String path = (Uri.tryParse(raw)?.path ?? raw).toLowerCase();
    return const {
      '.mp3',
      '.m4a',
      '.aac',
      '.ogg',
      '.opus',
      '.flac',
      '.wav',
      '.mp4',
      '.webm',
      '.mkv',
      '.mov',
      '.avi',
      '.jpg',
      '.jpeg',
      '.png',
      '.gif',
      '.webp',
      '.pdf',
      '.epub',
      '.zip',
    }.any(path.endsWith);
  }

  /// §495: download a remote media file and share/export
  /// it as-is under a readable name. Honest error when the
  /// source refuses (session/referer walls stay visible).
  static Future<void> _exportRemoteFile(
    BuildContext context,
    String fileUrl,
    String title, {
    required bool export,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final HttpClient client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 20);
      final List<int> data;
      try {
        final HttpClientResponse response = await (await client.getUrl(
          Uri.parse(fileUrl),
        )).close();
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        data = await response.fold<List<int>>(
          <int>[],
          (all, chunk) => all..addAll(chunk),
        );
      } finally {
        client.close(force: true);
      }
      final String ext = extension(Uri.parse(fileUrl).path);
      final String name =
          '${_safeBase(title)}${ext.isEmpty ? '' : ext.toLowerCase()}';
      if (!context.mounted) return;
      await bytes(context, data, name, export: export);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not download the file: $e')),
      );
    }
  }

  static Future<void> text(BuildContext context, String text) async {
    // §387: an external original link travels as-is,
    // minus any secret query parameters.
    final String clean = text.trim().startsWith('http')
        ? sanitizeUrl(text)
        : text;
    if (Platform.isAndroid || Platform.isIOS) {
      // §562: anchor the sheet (iPad needs an origin) and
      // never fail silently: if the system share sheet
      // refuses, the text lands on the clipboard with a
      // visible notice instead of "nothing happens".
      Rect? origin;
      final RenderObject? box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        origin = box.localToGlobal(Offset.zero) & box.size;
      }
      try {
        await SharePlus.instance.share(
          ShareParams(text: clean, sharePositionOrigin: origin),
        );
      } on Object catch (_) {
        if (!context.mounted) return;
        await clipboard(context, clean);
      }
    } else {
      await clipboard(context, clean);
    }
  }

  static Future<void> asFile(
    BuildContext context,
    String text,
    String name,
  ) async {
    if (Platform.isAndroid || Platform.isIOS) {
      File file = File(
        join(await getTemporaryDirectory().then((e) => e.path), name),
      );
      await file.writeAsString(text);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } else {
      final messenger = ScaffoldMessenger.of(context);
      String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Save file',
        fileName: name,
      );
      if (outputFile == null) return;

      await File(outputFile).writeAsString(text);
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text('File saved as ${basename(outputFile)}'),
        ),
      );
    }
  }

  static Future<void> file(BuildContext context, String path) async {
    XFile file = XFile(path);
    if (Platform.isAndroid || Platform.isIOS) {
      await SharePlus.instance.share(ShareParams(files: [file]));
    } else {
      final messenger = ScaffoldMessenger.of(context);
      if (!context.mounted) return;

      String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Save file',
        fileName: basename(path),
      );
      if (outputFile == null) return;

      await File(path).copy(outputFile);
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 1),
          content: Text('File saved as ${basename(outputFile)}'),
        ),
      );
    }
  }

  static Future<void> clipboard(BuildContext context, String text) async {
    ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(
        duration: Duration(seconds: 1),
        content: Text('Copied to clipboard'),
      ),
    );
  }
}
