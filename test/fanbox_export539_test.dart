import 'dart:convert';
import 'package:e1547/shared/data/pdf_document.dart';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §539: FANBOX feed export complete — post images in,
/// author avatar out, Japanese text not '??' in PDF.
void main() {
  test('§539 export images: cover + body, never avatar', () {
    const FeedItem item = FeedItem(
      title: '投稿タイトル',
      link: 'https://www.fanbox.cc/@creator/posts/123',
      content:
          '<p>本文です</p>'
          '<p><img src="https://downloads.fanbox.cc/images/post/1/a.jpg"></p>'
          '<p><img data-src="https://downloads.fanbox.cc/images/post/1/b.jpg"></p>'
          '<p><img srcset="https://downloads.fanbox.cc/images/post/1/c.jpg 1x"></p>',
      imageUrl: 'https://downloads.fanbox.cc/images/post/1/cover.jpg',
      authorName: 'Creator',
      authorAvatarUrl: 'https://pixiv.pximg.net/avatar.jpg',
      feedTitle: 'pixivFANBOX @creator',
      feedUrl: 'fanbox://creator/creator',
    );
    expect(item.exportImages, [
      'https://downloads.fanbox.cc/images/post/1/cover.jpg',
      'https://downloads.fanbox.cc/images/post/1/a.jpg',
      'https://downloads.fanbox.cc/images/post/1/b.jpg',
      'https://downloads.fanbox.cc/images/post/1/c.jpg',
    ]);
    expect(item.exportBody, contains('本文です'));
  });

  test('§539 fanbox body blocks carry every image', () {
    final String html = fanboxPostBodyHtml({
      'body': {
        'blocks': [
          {'type': 'p', 'text': '日本語の本文'},
          {'type': 'image', 'imageId': 'i1'},
          {'type': 'image', 'imageId': 'i2'},
        ],
        'imageMap': {
          'i1': {'originalUrl': 'https://downloads.fanbox.cc/1.jpg'},
          'i2': {'thumbnailUrl': 'https://downloads.fanbox.cc/2.jpg'},
        },
      },
    });
    expect(html, contains('日本語の本文'));
    expect(html, contains('https://downloads.fanbox.cc/1.jpg'));
    expect(html, contains('https://downloads.fanbox.cc/2.jpg'));
  });

  test('§539 PDF Japanese renders, never ??', () async {
    final List<int> pdf = await PdfDocument.build(
      title: '投稿タイトル',
      body: '日本語の本文です。画像も含まれます。',
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    expect(text, startsWith('%PDF'));
    expect(text, isNot(contains('??')));
    expect(text, contains('/Subtype /Image'));
  });

  test('§539 fanbox media headers referer', () {
    final Map<String, String>? headers = mediaHttpHeaders(
      'https://downloads.fanbox.cc/images/post/1/a.jpg',
    );
    expect(headers?['Referer'], 'https://www.fanbox.cc/');
    expect(headers?['User-Agent'], isNotNull);
  });
}
