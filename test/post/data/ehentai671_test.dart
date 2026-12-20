import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §671 EH/EX pools: first page blurry thumb and later
/// pages broken sprite icons (Canidkaib... EH).
void main() {
  test('§671 page links parse lazy/srcset/sprite variants in order', () {
    const String html = '''
<div><a href="/s/aaa111/4319496-2"><img data-original="//ehgt.org/p2.jpg"></a></div>
<div style="width:100px;height:140px;background-image:url(https://ehgt.org/sheet.jpg);background-position:-100px -140px"><a href="/s/bbb222/4319496-3"><img src="https://e-hentai.org/g/blank.gif"></a></div>
<div><a href="/s/ccc333/4319496-1"><img srcset="/thumb1.jpg 1x, /thumb1@2x.jpg 2x"></a></div>
''';
    final links = ehentaiGalleryPageLinks(
      'https://e-hentai.org',
      4319496,
      html,
    );
    expect(links.keys.toList()..sort(), [1, 2, 3]);
    // §709: srcset contributes its largest candidate.
    expect(links[1]!.thumb, 'https://e-hentai.org/thumb1@2x.jpg');
    expect(links[2]!.thumb, 'https://ehgt.org/p2.jpg');
    expect(
      links[3]!.thumb,
      'https://ehgt.org/sheet.jpg#ehcrop=100-140-100-140',
    );
    expect(links[3]!.pageUrl, contains('/s/bbb222/4319496-3'));
  });

  test('§671 thumb post is partial, full post is not', () {
    final EhentaiGallery gallery = EhentaiGallery(
      host: 'https://exhentai.org',
      gid: 4319496,
      token: '0123456789',
      title: 'Pool',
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
      parentGid: 4319000,
      currentGid: 4319496,
      fileSize: 1048576,
      torrentCount: 1,
    );
    final Post thumb = gallery.toPost(
      page: 2,
      thumbUrl: 'https://ehgt.org/s.jpg#ehcrop=0-0-100-140',
    );
    expect(isEhentaiPartialPost(thumb), isTrue);
    expect(thumb.file, isNull);
    expect(thumb.description, contains('Parent gallery: 4319000'));
    final Post full = gallery.toPost(
      page: 2,
      thumbUrl: 'https://ehgt.org/s.jpg#ehcrop=0-0-100-140',
      fullUrl: 'https://hath.network/full2.jpg',
    );
    expect(isEhentaiPartialPost(full), isFalse);
    expect(full.file, 'https://hath.network/full2.jpg');
    expect(gallery.pagePostIds.length, 3);
  });
}
