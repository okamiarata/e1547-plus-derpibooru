import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/data/share.dart';
import 'package:flutter_test/flutter_test.dart';

/// §561 (Okami 2026-12-16): FANBOX export showed base64 as
/// "Image: <base64>" text. Offline snapshots inline images
/// as data URIs; PDF/EPUB must embed those bytes as images
/// and never print the payload as fallback text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const String pngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
  const String dataUri = 'data:image/png;base64,$pngBase64';

  test('PDF embeds data URI image, no base64 text', () async {
    final List<int> pdf = await PdfDocument.build(
      title: 'FANBOX post',
      body: 'Before\n\n![work]($dataUri)\n\nAfter',
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    expect(text, contains('/Subtype /Image'));
    expect(text, isNot(contains(pngBase64.substring(0, 40))));
    expect(text, isNot(contains('Image:')));
  });

  test('PDF invalid data URI fallback is plain Image', () async {
    const String bad = 'data:image/png;base64,not-valid-base64!!!';
    final List<int> pdf = await PdfDocument.build(
      title: 'FANBOX post',
      body: '![work]($bad)',
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    expect(text, contains('(Image)'));
    expect(text, isNot(contains('not-valid-base64')));
  });

  test('EPUB embeds data URI bytes, chapter has no base64', () async {
    final List<int> epub = await Share.epubBytesStyled(
      title: 'FANBOX post',
      body: 'Before\n\n![work]($dataUri)\n\nAfter',
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final ArchiveFile chapter = archive.files.firstWhere(
      (file) => file.name == 'OEBPS/chapter.xhtml',
    );
    final String xhtml = utf8.decode(chapter.content as List<int>);
    expect(xhtml, contains('images/img0.png'));
    expect(xhtml, isNot(contains(pngBase64.substring(0, 40))));
    expect(
      archive.files.any((file) => file.name == 'OEBPS/images/img0.png'),
      isTrue,
    );
  });
}
