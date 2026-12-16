import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §540: a repeated body image is content — only the
/// first cover duplicate is removed, repeats stay.
void main() {
  const String img = 'https://example.com/repeat.jpg';
  const String body =
      'First\n\n![a]($img)\n\nMiddle\n\n![b]($img)\n\nEnd\n\n![c]($img)';

  test('§540 markdown keeps repeated body images', () {
    final String md = Share.markdown(
      title: 'Journal',
      body: body,
      imageUrls: const [img],
    );
    // Cover on top + two body repeats (first duplicate gone).
    expect(img.allMatches(md).length, 3);
  });

  test('§540 epub keeps repeated body images', () {
    final List<int> epub = Share.epubBytes(
      title: 'Journal',
      body: body,
      imageUrls: const [img],
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String text = utf8.decode(
      archive.files
          .firstWhere((f) => f.name == 'OEBPS/chapter.xhtml')
          .content as List<int>,
    );
    expect(img.allMatches(text).length, greaterThanOrEqualTo(3));
  });

  test('§540 pdf embeds repeated body images', () async {
    final List<int> pdf = await PdfDocument.build(
      title: 'Journal',
      body: body,
      imageUrls: const [img],
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    // Remote image cannot download in test: each occurrence
    // keeps its reference line instead of vanishing.
    expect('Image: repeat.jpg'.allMatches(text).length, 3);
  });
}
