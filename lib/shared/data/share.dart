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
  static PopupMenuItem<String> exportPopupMenuItem({String value = 'export'}) =>
      PopupMenuItem<String>(
        value: value,
        child: const Row(
          children: [
            Icon(Icons.file_download_outlined),
            SizedBox(width: 16),
            Flexible(child: Text('Export')),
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
  static PopupMenuItem<String> popupMenuItem({String value = 'share'}) =>
      PopupMenuItem<String>(
        value: value,
        child: const Row(
          children: [
            Icon(Icons.share_outlined),
            SizedBox(width: 16),
            Flexible(child: Text('Share')),
          ],
        ),
      );

  /// §387: Markdown export of complex local content
  /// (Journals/Notes): title, subtitle, body, tags and
  /// sanitized image/original links. No secrets.
  static String markdown({
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
  }) {
    final StringBuffer out = StringBuffer('# ${title.trim()}\n');
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      out.writeln('\n*${subtitle.trim()}*');
    }
    if (body != null && body.trim().isNotEmpty) {
      out.writeln('\n${body.trim()}');
    }
    for (final String image in imageUrls) {
      // §388: every image stays in the export; remote images
      // embed by link, local images keep their file reference.
      out.writeln(
        image.startsWith('http')
            ? '\n![](${sanitizeUrl(image)})'
            : '\n![local image]($image)',
      );
    }
    if (tags.isNotEmpty) {
      out.writeln('\n${tags.map((t) => '#$t').join(' ')}');
    }
    if (url != null && url.trim().isNotEmpty) {
      out.writeln('\n${sanitizeUrl(url)}');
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
    final StringBuffer chapter = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="utf-8"?>')
      ..writeln(
        '<html xmlns="http://www.w3.org/1999/xhtml">'
        '<head><title>${esc(safeTitle)}</title></head><body>',
      )
      ..writeln('<h1>${esc(safeTitle)}</h1>');
    if (subtitle != null && subtitle.trim().isNotEmpty) {
      chapter.writeln('<p><em>${esc(subtitle.trim())}</em></p>');
    }
    if (body != null && body.trim().isNotEmpty) {
      for (final String paragraph in body.trim().split(RegExp(r'\n\s*\n'))) {
        chapter.writeln(
          '<p>${esc(paragraph.trim()).replaceAll('\n', '<br/>')}</p>',
        );
      }
    }
    for (final String image in imageUrls) {
      // §388: no image is excluded; local images keep their
      // file reference when they cannot embed by link.
      chapter.writeln(
        image.startsWith('http')
            ? '<p><img src="${esc(sanitizeUrl(image))}" alt=""/></p>'
            : '<p>Image: ${esc(image)}</p>',
      );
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
      ..addFile(ArchiveFile.string('OEBPS/chapter.xhtml', chapter.toString()));
    return ZipEncoder().encodeBytes(archive);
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

  /// §387: complex content (Journals/Notes, Characters,
  /// Stories, Lore) shares by origin: the original link
  /// when it has one, or an exported Markdown/PDF document
  /// for local/complex content. The user chooses.
  static Future<void> chooseDocument(
    BuildContext context, {
    required String title,
    String? subtitle,
    String? body,
    List<String> tags = const [],
    List<String> imageUrls = const [],
    String? url,
    bool export = false,
  }) async {
    final String verb = export ? 'Export' : 'Share';
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(
                url != null && url.isNotEmpty
                    ? '$verb original link'
                    : '$verb as text',
              ),
              onTap: () => Navigator.of(context).pop('link'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text('$verb as Markdown'),
              onTap: () => Navigator.of(context).pop('markdown'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: Text('$verb as PDF'),
              onTap: () => Navigator.of(context).pop('pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: Text('$verb as ebook (EPUB)'),
              onTap: () => Navigator.of(context).pop('epub'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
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
        await bytes(
          context,
          pdfBytes(
            title: title,
            body: [
              if (subtitle != null && subtitle.isNotEmpty) subtitle,
              if (body != null && body.isNotEmpty) body,
              if (tags.isNotEmpty) tags.map((t) => '#$t').join(' '),
              // §388: PDF keeps every image reference too.
              for (final String image in imageUrls)
                'Image: ${image.startsWith('http') ? sanitizeUrl(image) : image}',
              if (url != null && url.isNotEmpty) sanitizeUrl(url),
            ].join('\n\n'),
          ),
          '$base.pdf',
          export: export,
        );
      case 'epub':
        await bytes(
          context,
          epubBytes(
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
        await content(
          context,
          title: title,
          url: url,
          body: body,
          export: export,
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
      await SharePlus.instance.share(ShareParams(text: clean));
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
      const SnackBar(
        duration: Duration(seconds: 1),
        content: Text('Copied to clipboard'),
      ),
    );
  }
}
