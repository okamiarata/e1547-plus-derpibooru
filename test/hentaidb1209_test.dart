import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1209 grid preview is the site /i/320/ thumbnail', () {
    expect(
      hentaiDbThumbUrl('https://hentaidb.xyz/cm/n1/001.webp'),
      'https://hentaidb.xyz/i/320/cm/n1/001.webp',
    );
    // Already a thumbnail, or off the /cm/ shape: untouched.
    expect(
      hentaiDbThumbUrl('https://hentaidb.xyz/i/320/cm/n1/001.webp'),
      'https://hentaidb.xyz/i/320/cm/n1/001.webp',
    );
    expect(
      hentaiDbThumbUrl('https://hentaidb.xyz/v/1/x/cover.webp'),
      'https://hentaidb.xyz/v/1/x/cover.webp',
    );
    expect(
      hentaiDbThumbUrl('https://example.com/cm/n1/001.webp'),
      'https://example.com/cm/n1/001.webp',
    );
    expect(hentaiDbThumbUrl(null), isNull);
    expect(hentaiDbThumbUrl(''), '');
  });

  test('§1209 API book card: thumb preview, full cover file', () {
    final List<HentaiDbCard> cards = parseHentaiDbApiCards(
      '{"rows":[{"k":"n1","t":"Book One","a":"artist",'
      '"c":"/cm/n1/001.webp","h":"/comics/aaa"}]}',
      section: 'Comics',
    );
    expect(cards.single.cover, 'https://hentaidb.xyz/cm/n1/001.webp');
    final posts = parseHentaiDbMangaList(
      '<a href="/comics/aaa"><img src="/cm/n1/001.webp" alt="Book One">'
      '<span class="cm">artist · 12 pages</span></a>',
    );
    expect(posts.single.preview, 'https://hentaidb.xyz/i/320/cm/n1/001.webp');
    expect(posts.single.file, 'https://hentaidb.xyz/cm/n1/001.webp');
    expect(posts.single.sample, 'https://hentaidb.xyz/cm/n1/001.webp');
  });
}
