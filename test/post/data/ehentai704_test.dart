import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §704 EH detail skeleton infinito (Okami 2026-12-18
/// 21:14 CST): cover sharp, metadata skeleton never
/// ended. A full page whose thumb did not parse fell
/// back to preview == fullUrl, and isEhentaiPartialPost
/// (file == preview) read the completed detail as a
/// list partial forever.
void main() {
  EhentaiGallery gallery() => EhentaiGallery(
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

  test('full page without parsed thumb is not partial', () {
    final Post full = gallery().toPost(
      page: 2,
      fullUrl: 'https://hath.network/full2.jpg',
    );
    expect(full.file, 'https://hath.network/full2.jpg');
    expect(full.sample, 'https://hath.network/full2.jpg');
    expect(full.preview, isNull);
    expect(isEhentaiPartialPost(full), isFalse);
  });

  test('full page 1 without thumb previews the cover', () {
    final Post full = gallery().toPost(
      page: 1,
      fullUrl: 'https://hath.network/full1.jpg',
    );
    expect(full.preview, 'https://ehgt.org/cover.jpg');
    expect(isEhentaiPartialPost(full), isFalse);
  });

  test('thumb equal to full url never reads partial', () {
    final Post full = gallery().toPost(
      page: 2,
      thumbUrl: 'https://hath.network/full2.jpg',
      fullUrl: 'https://hath.network/full2.jpg',
    );
    expect(full.preview, isNull);
    expect(isEhentaiPartialPost(full), isFalse);
  });

  test('list and pool thumbs stay partial', () {
    expect(isEhentaiPartialPost(gallery().toPost()), isTrue);
    expect(
      isEhentaiPartialPost(
        gallery().toPost(page: 2, thumbUrl: 'https://ehgt.org/s2.jpg'),
      ),
      isTrue,
    );
  });

  test('live sprite shape parses crop inside anchor', () {
    // Verbatim shape from live EH gallery HTML
    // 2026-12-18: style div inside the anchor, second
    // offset without px.
    const String html =
        '<a href="https://e-hentai.org/s/b4880ab076/4319496-2">'
        '<div title="Page 2" style="width:200px;height:277px;'
        'background:transparent url(https://x.hath.network/'
        'c2/abc/4319496-0.webp) -200px 0 no-repeat"></div></a>'
        '<a href="https://e-hentai.org/s/ddd973f1ab/4319496-1">'
        '<div style="width:200px;height:158px;'
        'background:transparent url(https://x.hath.network/'
        'c2/abc/4319496-0.webp) -0px 0 no-repeat"></div></a>';
    final links = ehentaiGalleryPageLinks(
      'https://e-hentai.org',
      4319496,
      html,
    );
    expect(
      links[2]?.thumb,
      'https://x.hath.network/c2/abc/4319496-0.webp'
      '#ehcrop=200-0-200-277',
    );
    expect(
      links[1]?.thumb,
      'https://x.hath.network/c2/abc/4319496-0.webp'
      '#ehcrop=0-0-200-158',
    );
  });

  test('empty listing answer detection', () {
    expect(ehentaiListingIsEmptyAnswer('<p>No hits found</p>'), isTrue);
    expect(ehentaiListingIsEmptyAnswer('<html>wall</html>'), isFalse);
    expect(
      ehentaiListingRefs(
        '<a href="https://e-hentai.org/g/4415672/2024e97639/">x</a>',
      ).single.gid,
      4415672,
    );
  });

  test('metadata fallback post is not partial', () {
    // Mirrors _ehentaiMetadataPost: cover as file/sample,
    // preview cleared, metadata intact.
    final Post fallback = gallery().toPost().copyWith(preview: null);
    expect(isEhentaiPartialPost(fallback), isFalse);
    expect(fallback.tags['artist'], ['artist']);
    expect(fallback.uploaderName, 'artist');
  });
}
