import 'package:e1547/shared/data/l10n.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/imported_description.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:xml/xml.dart';

/// EPUB/PDF file import for Stories and Characters
/// (Okami, 2026-12-07): EPUB imports its content (metadata +
/// chapters as Journal blocks); PDF is only attached and
/// opens in the external viewer, never rendered in-app.
///
/// Files are copied into the app support folder
/// (`studio_books/`) so the attachment survives the picker
/// cache. Zip safety: entry count, per-entry and total
/// uncompressed size caps, path-traversal and encrypted
/// entries rejected with a readable error.
const String epubSource = 'epub';
const String pdfSource = 'pdf';

class BookImportException implements Exception {
  const BookImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Parsed EPUB: metadata plus one chapter per spine document.
class EpubBook {
  const EpubBook({
    required this.title,
    this.author = '',
    this.synopsis = '',
    this.tags = const [],
    this.chapters = const [],
    this.coverBytes,
    this.coverName,
  });

  final String title;
  final String author;
  final String synopsis;
  final List<String> tags;
  final List<FanficChapterMeta> chapters;
  final Uint8List? coverBytes;
  final String? coverName;

  int get wordCount => chapters.fold(0, (sum, chapter) => sum + chapter.words);
}

String _localName(XmlElement element) => element.name.local.toLowerCase();

Iterable<XmlElement> _descendants(XmlElement root, String local) => root
    .descendants
    .whereType<XmlElement>()
    .where((element) => _localName(element) == local);

String? _attr(XmlElement element, String name) {
  for (final XmlAttribute attribute in element.attributes) {
    if (attribute.name.local.toLowerCase() == name.toLowerCase()) {
      return attribute.value;
    }
  }
  return null;
}

String _normalizeZipPath(String path) {
  final String clean = path.replaceAll('\\', '/');
  final List<String> parts = [];
  for (final String part in clean.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isEmpty) {
        throw const BookImportException(
          'That EPUB contains an unsafe file path and was not imported.',
        );
      }
      parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return parts.join('/');
}

/// Parses EPUB [bytes]. Throws [BookImportException] with a
/// readable reason for malformed/DRM/oversized books.
EpubBook parseEpub(Uint8List bytes, {String fallbackTitle = 'Untitled'}) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Object {
    throw const BookImportException(
      'That file is not a readable EPUB (zip) book.',
    );
  }
  if (archive.files.length > 2000) {
    throw const BookImportException(
      'That EPUB has too many files and was not imported.',
    );
  }
  int total = 0;
  final Map<String, ArchiveFile> files = {};
  for (final ArchiveFile file in archive.files) {
    if (!file.isFile) continue;
    if (file.size > 20 * 1024 * 1024) {
      throw const BookImportException(
        'That EPUB contains a file over 20 MB and was not imported.',
      );
    }
    total += file.size;
    if (total > 100 * 1024 * 1024) {
      throw const BookImportException(
        'That EPUB is over 100 MB uncompressed and was not imported.',
      );
    }
    files[_normalizeZipPath(file.name)] = file;
  }

  if (files.containsKey('META-INF/encryption.xml')) {
    throw const BookImportException(
      'That EPUB is encrypted/DRM-protected and cannot be imported.',
    );
  }
  String textOf(String path) {
    final ArchiveFile? file = files[path];
    if (file == null) return '';
    return utf8.decode(file.content as List<int>, allowMalformed: true);
  }

  final String container = textOf('META-INF/container.xml');
  String opfPath = '';
  if (container.isNotEmpty) {
    try {
      final XmlDocument document = XmlDocument.parse(container);
      for (final XmlElement rootfile in _descendants(
        document.rootElement,
        'rootfile',
      )) {
        opfPath = _normalizeZipPath(_attr(rootfile, 'full-path') ?? '');
        if (opfPath.isNotEmpty) break;
      }
    } on Object {
      // Fall through to the .opf scan below.
    }
  }
  if (opfPath.isEmpty) {
    opfPath = files.keys.firstWhere(
      (path) => path.toLowerCase().endsWith('.opf'),
      orElse: () => '',
    );
  }
  if (opfPath.isEmpty || !files.containsKey(opfPath)) {
    throw const BookImportException(
      'That EPUB has no package document (OPF) and cannot be imported.',
    );
  }
  final XmlDocument opf;
  try {
    opf = XmlDocument.parse(textOf(opfPath));
  } on Object {
    throw const BookImportException(
      'That EPUB package document is malformed and cannot be imported.',
    );
  }
  final String opfDir = p.posix.dirname(opfPath) == '.'
      ? ''
      : p.posix.dirname(opfPath);

  String metadataText(String local) {
    for (final XmlElement element in _descendants(opf.rootElement, local)) {
      final String value = element.innerText.trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  final String title = metadataText('title').isEmpty
      ? fallbackTitle
      : metadataText('title');
  final String author = metadataText('creator');
  final String synopsis = cleanImportedDescription(metadataText('description'));
  final List<String> tags = normalizeFanficTags([
    for (final XmlElement element in _descendants(opf.rootElement, 'subject'))
      element.innerText,
  ]);

  // Manifest id -> href/media-type/properties.
  final Map<String, ({String href, String mediaType, String properties})>
  manifest = {};
  for (final XmlElement item in _descendants(opf.rootElement, 'item')) {
    final String? id = _attr(item, 'id');
    final String? href = _attr(item, 'href');
    if (id == null || href == null) continue;
    manifest[id] = (
      href: _normalizeZipPath(
        opfDir.isEmpty
            ? Uri.decodeComponent(href)
            : '$opfDir/${Uri.decodeComponent(href)}',
      ),
      mediaType: _attr(item, 'media-type') ?? '',
      properties: _attr(item, 'properties') ?? '',
    );
  }

  // Cover: properties="cover-image", else meta name="cover".
  Uint8List? coverBytes;
  String? coverName;
  String? coverId;
  for (final MapEntry<
        String,
        ({String href, String mediaType, String properties})
      >
      entry
      in manifest.entries) {
    if (entry.value.properties.contains('cover-image')) {
      coverId = entry.key;
      break;
    }
  }
  if (coverId == null) {
    for (final XmlElement meta in _descendants(opf.rootElement, 'meta')) {
      if (_attr(meta, 'name') == 'cover') {
        coverId = _attr(meta, 'content');
        break;
      }
    }
  }
  final String? coverHref = coverId == null ? null : manifest[coverId]?.href;
  if (coverHref != null && files.containsKey(coverHref)) {
    coverBytes = Uint8List.fromList(files[coverHref]!.content as List<int>);
    coverName = p.posix.basename(coverHref);
  }

  final List<FanficChapterMeta> chapters = [];
  for (final XmlElement itemref in _descendants(opf.rootElement, 'itemref')) {
    final String? idref = _attr(itemref, 'idref');
    final item = idref == null ? null : manifest[idref];
    if (item == null) continue;
    if (!item.mediaType.contains('html') &&
        !item.href.toLowerCase().endsWith('.xhtml') &&
        !item.href.toLowerCase().endsWith('.html')) {
      continue;
    }
    final String html = textOf(item.href);
    if (html.trim().isEmpty) continue;
    final List<JournalBlock> blocks = fanficBlocksFromHtml(html);
    if (blocks.isEmpty) continue;
    String chapterTitle = '';
    for (final JournalBlock block in blocks) {
      if (block.type == JournalBlockType.heading &&
          block.text.trim().isNotEmpty) {
        chapterTitle = block.text.trim();
        break;
      }
    }
    final int words = blocks.fold(
      0,
      (sum, block) =>
          sum +
          (block.text.trim().isEmpty
              ? 0
              : block.text.trim().split(RegExp(r'\s+')).length),
    );
    chapters.add(
      FanficChapterMeta(
        externalId: item.href,
        title: chapterTitle.isEmpty
            ? 'Chapter ${chapters.length + 1}'
            : chapterTitle,
        words: words,
        blocks: blocks,
      ),
    );
  }
  if (chapters.isEmpty) {
    throw const BookImportException(
      'That EPUB has no readable chapters (it may be DRM-protected).',
    );
  }
  return EpubBook(
    title: title,
    author: author,
    synopsis: synopsis,
    tags: tags,
    chapters: chapters,
    coverBytes: coverBytes,
    coverName: coverName,
  );
}

/// Stable short id for a stored book file (content hash).
String bookFileId(Uint8List bytes) {
  int hash = 0x811c9dc5;
  for (final int byte in bytes) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return '${bytes.length.toRadixString(16)}-${hash.toRadixString(16)}';
}

/// Copies [bytes] into `studio_books/` and returns the stored
/// file name. Same content dedupes to the same name.
Future<String> storeBookFile(Uint8List bytes, String originalName) async {
  final Directory support = await getApplicationSupportDirectory();
  final Directory dir = Directory(p.join(support.path, 'studio_books'));
  await dir.create(recursive: true);
  final String ext = p.extension(originalName).toLowerCase();
  final String name = '${bookFileId(bytes)}$ext';
  final File file = File(p.join(dir.path, name));
  if (!await file.exists()) {
    await file.writeAsBytes(bytes, flush: true);
  }
  return name;
}

/// Absolute path of a stored book file name.
Future<File> storedBookFile(String name) async {
  final Directory support = await getApplicationSupportDirectory();
  return File(p.join(support.path, 'studio_books', p.basename(name)));
}

/// The [FanficStory] an EPUB becomes in Stories.
FanficStory epubFanficStory(EpubBook book, {required String storedName}) {
  return FanficStory(
    externalId: storedName,
    title: book.title,
    author: book.author,
    source: epubSource,
    sourceUrl: storedName,
    synopsis: cleanImportedDescription(book.synopsis),
    description: cleanImportedDescription(book.synopsis),
    wordCount: book.wordCount,
    tags: book.tags,
    chapters: book.chapters,
  );
}

/// The [FanficStory] a PDF becomes in Stories: metadata only,
/// one attached chapter; the file opens externally.
FanficStory pdfFanficStory({
  required String title,
  required String storedName,
}) {
  return FanficStory(
    externalId: storedName,
    title: title,
    source: pdfSource,
    sourceUrl: storedName,
    synopsis: 'PDF attached — opens in the external viewer.',
    tags: const [pdfSource],
    chapters: [
      FanficChapterMeta(
        externalId: storedName,
        title: title,
        blocks: [
          JournalBlock.text(
            'This PDF is attached to the story and opens in '
            'the external viewer (Open PDF button above). '
            'PDFs are not rendered inside the app.',
          ),
        ],
      ),
    ],
  );
}
