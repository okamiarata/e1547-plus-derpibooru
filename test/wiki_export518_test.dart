import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §518 (Okami, 2026-12-16): a WikiFur article exported to
/// PDF carried no image and every link read as a literal
/// '$1'. Body images travel as images in place, link words
/// survive, and the EPUB gets real <img>/<a>.
void main() {
  const String body =
      '![](https://en.wikifur.com/images/windy.jpg)\n\n'
      '*My Little Pony unicorn, Windy, from 1983.*\n\n'
      'My Little Pony is a commercial brand by '
      '[Hasbro](https://en.wikifur.com/wiki/Hasbro).\n\n'
      '- [CherryFiller](https://en.wikifur.com/wiki/CherryFiller)';

  test('§518 lore export body/images carry the wiki image', () {
    final LoreEntry entry = LoreEntry(
      title: 'My Little Pony',
      source: LoreSource.imported,
      sourceUrl: 'https://en.wikifur.com/wiki/My_Little_Pony',
      blocks: [
        JournalBlock.image(
          kind: 'url',
          value: 'https://en.wikifur.com/images/windy.jpg',
          caption: 'My Little Pony unicorn, Windy, from 1983.',
        ),
        JournalBlock.text('My Little Pony is a commercial brand by Hasbro.'),
      ],
    );
    expect(
      journalBlocksExportImages(entry.blocks, extra: [entry.coverImageUrl]),
      ['https://en.wikifur.com/images/windy.jpg'],
    );
    expect(journalBlocksExportBody(entry.blocks), contains('windy.jpg'));
  });

  test('§518 PDF: body image in place, no literal \$1 links', () async {
    final List<int> pdf = await PdfDocument.build(
      title: 'My Little Pony',
      subtitle: 'Imported · en.wikifur.com',
      body: body,
      imageUrls: const ['https://en.wikifur.com/images/windy.jpg'],
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    // The cover/body image is attempted (unreachable in the
    // test VM it keeps its reference) above the caption,
    // and link words survive instead of '$1'.
    expect(text, contains('Hasbro'));
    expect(text, contains('CherryFiller'));
    expect(text, isNot(contains(r'$1')));
    expect(
      text.indexOf('windy.jpg'),
      lessThan(text.indexOf('commercial brand')),
    );
  });

  test('§518 EPUB: inline image/link become img/a, cover on top', () {
    final List<int> epub = Share.epubBytes(
      title: 'My Little Pony',
      body: body,
      imageUrls: const ['https://en.wikifur.com/images/windy.jpg'],
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String html = utf8.decode(
      archive.files.firstWhere((f) => f.name.endsWith('chapter.xhtml')).content
          as List<int>,
    );
    expect(
      html,
      contains('<img src="https://en.wikifur.com/images/windy.jpg"'),
    );
    expect(html.indexOf('windy.jpg'), lessThan(html.indexOf('<h1>')));
    expect(
      html,
      contains('<a href="https://en.wikifur.com/wiki/Hasbro">Hasbro</a>'),
    );
    expect(html, isNot(contains('[Hasbro]')));
    expect(html, isNot(contains(r'$1')));
  });

  test('§518 Markdown keeps the wiki image embedded', () {
    final String md = Share.markdown(
      title: 'My Little Pony',
      body: body,
      imageUrls: const ['https://en.wikifur.com/images/windy.jpg'],
    );
    expect(md, contains('windy.jpg'));
    expect(md.indexOf('windy.jpg'), lessThan(md.indexOf('# My Little Pony')));
  });
}
