import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §764 EH/EX pool grid still broken on device (Okami
/// 2026-12-20 00:25 CST, build §763): broken-image icon
/// on almost every grid card, reader modes load. The
/// icon is the null-URL branch: those page posts carried
/// preview/sample/file all null. A thumb-less first
/// anchor for a page shadowed the real thumb anchor, and
/// sprite dimensions split across wrapper/inner nodes
/// parsed no crop at all.
void main() {
  test('thumb-less first anchor never shadows the thumb anchor', () {
    const String html =
        '<a href="/s/aaa111/4319496-2">2</a>'
        '<a href="/s/bbb222/4319496-2">'
        '<div style="width:200px;height:277px;'
        'background:transparent url(https://x.hath.network/s.webp) '
        '-200px 0 no-repeat"></div></a>'
        '<a href="/s/ccc333/4319496-3">'
        '<img src="https://ehgt.org/t/p3.jpg"></a>'
        '<a href="/s/ddd444/4319496-3">3</a>';
    final links = ehentaiGalleryPageLinks(
      'https://e-hentai.org',
      4319496,
      html,
    );
    expect(
      links[2]?.thumb,
      'https://x.hath.network/s.webp#ehcrop=200-0-200-277',
    );
    expect(links[3]?.thumb, 'https://ehgt.org/t/p3.jpg');
  });

  test('sprite dimensions split across wrapper and inner div parse', () {
    const String html =
        '<div style="width:200px;height:277px">'
        '<a href="/s/bbb222/4319496-2">'
        '<div style="background:transparent '
        'url(https://x.hath.network/s.webp) -200px 0 no-repeat">'
        '</div></a></div>';
    final links = ehentaiGalleryPageLinks(
      'https://exhentai.org',
      4319496,
      html,
    );
    expect(
      links[2]?.thumb,
      'https://x.hath.network/s.webp#ehcrop=200-0-200-277',
    );
  });

  test('thumb-less page post is the broken-icon shape grid resolves', () {
    final gallery = EhentaiGallery(
      host: 'https://e-hentai.org',
      gid: 4319496,
      token: 'token',
      title: 'Gallery',
      category: 'doujinshi',
      thumb: 'https://ehgt.org/cover.jpg',
      uploader: 'artist',
      posted: DateTime.utc(2026),
      fileCount: 3,
      ratingValue: 4,
      tags: const {
        'artist': ['artist'],
      },
      expunged: false,
    );
    final Post page = gallery.toPost(page: 2);
    expect(page.preview, isNull);
    expect(page.sample, isNull);
    expect(page.file, isNull);
    expect(isEhentaiPartialPost(page), isTrue);
    final Post withThumb = gallery.toPost(
      page: 2,
      thumbUrl: 'https://x.hath.network/s.webp#ehcrop=200-0-200-277',
    );
    expect(withThumb.preview, isNotNull);
    expect(withThumb.file, isNull);
  });
}
