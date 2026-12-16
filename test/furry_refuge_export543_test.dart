import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §543: Furry Refuge (MailPoet newsletter) feed export
/// carried only the cover image; every other story image
/// was missing from the exported document.
void main() {
  // Shaped on the kill-the-newsletter Furry Refuge item:
  // nested layout tables, each story image wrapped in a
  // tracking link inside a table cell.
  const String content = '''
<table class="mailpoet_template"><tbody><tr><td>
<table class="mailpoet_content-wrapper"><tbody>
<tr><td class="mailpoet_image"><a href="https://news.furryrefuge.com?mailpoet_router&amp;endpoint=track&amp;action=click&amp;data=AAA"><img src="https://news.furryrefuge.com/wp-content/uploads/2023/05/FURRY_REFUGE-01_2048x2048.png" alt="Furry Refuge"></a></td></tr>
<tr><td><h1>Good Morning, member!</h1><p>Here is what you missed:</p></td></tr>
<tr><td><table><tbody><tr>
<td class="mailpoet_image"><a href="https://example.com/story-one"><img src="https://example.com/story-one.jpg" alt="Story one"></a></td>
<td><h2>Story one</h2><p>First story text.</p></td>
</tr></tbody></table></td></tr>
<tr><td><table><tbody><tr>
<td class="mailpoet_image"><a href="https://example.com/story-two"><img src="https://example.com/story-two.jpg" alt="Story two"></a></td>
<td><h2>Story two</h2><p>Second story text.</p></td>
</tr></tbody></table></td></tr>
<tr><td><table><tbody><tr>
<td class="mailpoet_image"><a href="https://example.com/story-three"><img src="https://example.com/story-three.jpg" alt="Story three"></a></td>
<td><h2>Story three</h2><p>Third story text.</p></td>
</tr></tbody></table></td></tr>
</tbody></table>
</td></tr></tbody></table>
''';

  const FeedItem item = FeedItem(
    title: 'Yesterday in the Furry Fandom',
    link: 'https://news.furryrefuge.com/',
    content: content,
    imageUrl: 'https://example.com/story-one.jpg',
    feedTitle: 'Furry Refuge',
    feedUrl: 'https://kill-the-newsletter.com/feeds/3j2ds69kgk1j5q55omb4.xml',
  );

  test('§543 export images carry every story image', () {
    expect(item.exportImages, contains('https://example.com/story-one.jpg'));
    expect(item.exportImages, contains('https://example.com/story-two.jpg'));
    expect(item.exportImages, contains('https://example.com/story-three.jpg'));
  });

  test('§543 markdown export embeds every story image', () {
    final String md = Share.markdown(
      title: item.title,
      body: item.exportBody,
      imageUrls: item.exportImages,
      url: item.link,
    );
    // Story one is the cover: it opens the document.
    expect(
      md,
      contains(
        '![Yesterday in the Furry Fandom]'
        '(https://example.com/story-one.jpg)',
      ),
    );
    expect(md, contains('![Story two](https://example.com/story-two.jpg)'));
    expect(md, contains('![Story three](https://example.com/story-three.jpg)'));
    expect(md, contains('First story text.'));
    expect(md, contains('Third story text.'));
  });

  test('§543 pdf export embeds every story image', () async {
    final List<int> pdf = await PdfDocument.build(
      title: item.title,
      body: item.exportBody,
      imageUrls: item.exportImages,
      url: item.link,
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    // Remote images cannot download in test: each one keeps
    // its reference line instead of vanishing.
    expect(text, contains('Image: story-one.jpg'));
    expect(text, contains('Image: story-two.jpg'));
    expect(text, contains('Image: story-three.jpg'));
  });

  test('§543 epub export embeds every story image', () {
    final List<int> epub = Share.epubBytes(
      title: item.title,
      body: item.exportBody,
      imageUrls: item.exportImages,
      url: item.link,
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String text = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'OEBPS/chapter.xhtml').content
          as List<int>,
    );
    expect(text, contains('https://example.com/story-one.jpg'));
    expect(text, contains('https://example.com/story-two.jpg'));
    expect(text, contains('https://example.com/story-three.jpg'));
  });
}
