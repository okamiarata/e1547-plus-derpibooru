import 'dart:convert';
import 'dart:io' hide ZLibEncoder;
import 'dart:io' as io show ZLibEncoder;

import 'package:archive/archive.dart';
import 'package:e1547/shared/data/html_markdown.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §563: Furry Refuge exported well (§543) but its social
/// icons/badges/logo came out enormous — every export
/// image was stretched to the page width, losing the
/// declared 32px icon size and the chrome identity.
void main() {
  const String facebook =
      'https://news.furryrefuge.com/wp-content/plugins/mailpoet/'
      'assets/img/newsletter_editor/social-icons/'
      '06-full-symbol-color/Facebook.png';
  const String telegram =
      'https://pngimg.com/uploads/telegram/telegram_PNG36.png';
  const String badge =
      'https://upload.wikimedia.org/wikipedia/commons/thumb/7/78/'
      'Google_Play_Store_badge_EN.svg/250px-Google_Play_Store_badge_EN.svg.png';
  const String logo =
      'https://news.furryrefuge.com/wp-content/uploads/2023/05/'
      'FURRY_REFUGE-01_2048x2048.png';
  const String story = 'https://example.com/story.jpg';

  const String content =
      '''
<table><tbody>
<tr><td><img src="$logo" alt="Furry Refuge Furry Hangout"></td></tr>
<tr><td><p>Join our Chats</p>
<a href="https://facebook.example"><img src="$facebook" width="32" height="32" alt="Facebook"></a>
<a href="https://telegram.example"><img src="$telegram" alt="Telegram"></a>
<a href="https://play.example"><img src="$badge" alt="Get it on Google Play"></a>
</td></tr>
<tr><td><img src="$story" alt="Story"></td></tr>
</tbody></table>
''';

  const FeedItem item = FeedItem(
    title: 'Yesterday in the Furry Fandom',
    link: 'https://news.furryrefuge.com/yesterday',
    content: content,
    imageUrl: story,
    feedTitle: 'Furry Refuge',
    feedUrl: 'https://kill-the-newsletter.com/feeds/x.xml',
  );

  test('§563 markdown keeps icon/badge/logo display widths', () {
    final String body = item.exportBody;
    expect(body, contains('width="32"')); // declared social icon
    expect(body, contains('width="48"')); // telegram chrome icon
    expect(body, contains('width="180"')); // badge + logo
    // The story image stays plain full-width Markdown.
    expect(body, contains('![Story]($story)'));
    final String md = Share.markdown(
      title: item.title,
      body: body,
      imageUrls: item.exportImages,
      url: item.link,
    );
    expect(md, contains('width="32"'));
    expect(md, contains('![${item.title}]($story)'));
  });

  test('§563 htmlToMarkdown caps a declared-small content image', () {
    final String md = htmlToMarkdown(
      '<p><img src="https://example.com/heart.png" width="24" alt="heart"></p>'
      '<p><img src="https://example.com/big.jpg" width="600" alt="big"></p>',
    );
    expect(md, contains('width="24"'));
    expect(md, contains('![big](https://example.com/big.jpg)'));
  });

  test('§563 epub keeps icon/badge display widths', () {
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
    expect(text, contains('width:32px'));
    expect(text, contains('width:48px'));
    expect(text, contains('width:180px'));
    // Story image has no width cap.
    expect(text, contains(story));
    expect(
      RegExp('<img src="${RegExp.escape(story)}"[^>]*style=').hasMatch(text),
      isFalse,
    );
  });

  test('§563 pdf draws icons small, story full width', () async {
    // Local copies: a chrome-path icon and a story image,
    // both real PNGs the PDF decoder can read offline.
    final Directory dir = await Directory.systemTemp.createTemp('icons563');
    addTearDown(() => dir.delete(recursive: true));
    Future<String> png(String name, int w, int h) async {
      final File file = File('${dir.path}/$name');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(_pngBytes(w, h));
      return file.path;
    }

    final String icon = await png('social-icons/Facebook.png', 512, 512);
    final String heart = await png('heart.png', 32, 32);
    final String big = await png('story.jpg', 800, 400);
    final List<int> pdf = await PdfDocument.build(
      title: 'Yesterday',
      body:
          '<img src="$icon" alt="Facebook" width="32">\n\n'
          '![]($heart)\n\n'
          '![Story]($big)',
      imageUrls: [big],
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    final List<double> widths = [
      for (final RegExpMatch m in RegExp(
        r'q ([\d.]+) 0 0 ([\d.]+) ',
      ).allMatches(text))
        double.parse(m.group(1)!),
    ];
    // Cover/story full column (516), icon at its declared
    // 32, tiny heart near natural size — none enormous.
    expect(widths, contains(516));
    expect(widths, contains(32));
    expect(widths.where((w) => w > 180 && w < 516), isEmpty);
    expect(widths.any((w) => w >= 24 && w <= 96), isTrue);
  });
}

/// Minimal valid RGB PNG of [w]x[h] (solid red), built by
/// hand so the test needs no image fixture.
List<int> _pngBytes(int w, int h) {
  final List<int> raw = [];
  for (int y = 0; y < h; y++) {
    raw.add(0);
    for (int x = 0; x < w; x++) {
      raw.addAll([255, 0, 0]);
    }
  }
  List<int> chunk(String type, List<int> data) {
    final List<int> body = [...type.codeUnits, ...data];
    final int crc = _crc32(body);
    return [
      (data.length >> 24) & 0xFF,
      (data.length >> 16) & 0xFF,
      (data.length >> 8) & 0xFF,
      data.length & 0xFF,
      ...body,
      (crc >> 24) & 0xFF,
      (crc >> 16) & 0xFF,
      (crc >> 8) & 0xFF,
      crc & 0xFF,
    ];
  }

  List<int> u32(int v) => [
    (v >> 24) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 8) & 0xFF,
    v & 0xFF,
  ];
  return [
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    ...chunk('IHDR', [...u32(w), ...u32(h), 8, 2, 0, 0, 0]),
    ...chunk('IDAT', io.ZLibEncoder().convert(raw)),
    ...chunk('IEND', []),
  ];
}

int _crc32(List<int> data) {
  int crc = 0xFFFFFFFF;
  for (final int byte in data) {
    crc ^= byte;
    for (int i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}
