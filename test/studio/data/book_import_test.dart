import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List makeEpub() {
  final Archive archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'META-INF/container.xml',
        '<?xml version="1.0"?><container><rootfiles>'
            '<rootfile full-path="OEBPS/content.opf"/></rootfiles></container>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'OEBPS/content.opf',
        '<?xml version="1.0"?><package><metadata>'
            '<dc:title>Test Book</dc:title><dc:creator>Some Author</dc:creator>'
            '<dc:description>A synopsis.</dc:description>'
            '<dc:subject>Slice of Life</dc:subject></metadata>'
            '<manifest>'
            '<item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="cover" href="cover.jpg" media-type="image/jpeg" properties="cover-image"/>'
            '</manifest><spine><itemref idref="c1"/></spine></package>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'OEBPS/c1.xhtml',
        '<html><body><h1>Chapter One</h1><p>Hello world.</p></body></html>',
      ),
    )
    ..addFile(ArchiveFile.bytes('OEBPS/cover.jpg', [1, 2, 3]));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test('parseEpub imports metadata, tags, cover and chapter text', () {
    final EpubBook book = parseEpub(makeEpub());
    expect(book.title, 'Test Book');
    expect(book.author, 'Some Author');
    expect(book.synopsis, 'A synopsis.');
    expect(book.tags, ['slice_of_life']);
    expect(book.coverBytes, [1, 2, 3]);
    expect(book.chapters, hasLength(1));
    expect(book.chapters.single.title, 'Chapter One');
    expect(book.chapters.single.hasText, isTrue);
    final FanficStory story = epubFanficStory(book, storedName: 'x.epub');
    expect(story.source, epubSource);
    expect(story.wordCount, greaterThan(0));
  });

  test('parseEpub rejects non-epub bytes readably', () {
    expect(
      () => parseEpub(Uint8List.fromList(utf8.encode('not a zip'))),
      throwsA(isA<BookImportException>()),
    );
  });

  test('pdf story is attachment metadata only', () {
    final FanficStory story = pdfFanficStory(title: 'Doc', storedName: 'x.pdf');
    expect(story.source, pdfSource);
    expect(story.chapters.single.blocks.single.text, contains('external'));
  });
}
