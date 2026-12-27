import 'dart:io';

import 'package:e1547/post/data/hentaidb.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:flutter_test/flutter_test.dart';

// HAR §1009 detail shape (comics-random / open-comic):
// dl Artist/From/Parody/Pages/Language, ?tag= chips,
// cover /cm/<key>/001.webp, related /i/320/cm/<other>/.
const String detailHtml = '''
<html><head>
<meta property="og:title" content="CHOP STICK 2">
<meta property="og:description" content="CHOP STICK 2: 57 pages, in English. Tags: Transformation, Big Breasts.">
</head><body>
<h1>CHOP STICK 2</h1>
<dl class="reg">
<div><dt>Artist</dt><dd><a href="/comics?artist=Kakutou%20Oukoku">Kakutou Oukoku</a></dd></div>
<div><dt>From</dt><dd><a href="/comics?group=Oukokusan">Oukokusan</a></dd></div>
<div><dt>Parody</dt><dd><a href="/comics?parody=One%20Piece">One Piece</a></dd></div>
</dl>
<dl class="fr-c">
<div class="fc"><dt class="fl">Pages</dt><dd class="fv"><span class="fig">57</span></dd></div>
<div class="fc"><dt class="fl">Language</dt><dd class="fv">English</dd></div>
<div class="fc"><dt class="fl">Tags</dt><dd class="fv"><span class="fig">3</span></dd></div>
</dl>
<a class="btn play" href="/comics/doEsa95T/read">Read</a>
<ul class="tg-flat">
<li><a class="chip" href="/comics?tag=Transformation">Transformation</a></li>
<li><a class="chip" href="/comics?tag=Big%20Breasts">Big Breasts</a></li>
<li><a class="chip" href="/comics?tag=Full%20Color">Full Color</a></li>
</ul>
<img src="/cm/n111/001.webp">
<ol class="shelf">
<li><a href="/s/series1"><img src="/i/320/cm/n999/001.webp"></a></li>
<li><a href="/comics/other"><img src="/i/320/cm/n888/001.jpg"></a></li>
</ol>
</body></html>''';

void main() {
  test('§1072 detail meta: artist/group/parody/tags/description', () {
    final detail = parseHentaiDbDetail(detailHtml, '/comics/doEsa95T');
    expect(detail.post.uploaderName, 'Kakutou Oukoku');
    expect(detail.post.tags['artist'], ['kakutou_oukoku']);
    expect(detail.post.tags['contributor'], ['oukokusan']);
    expect(detail.post.tags['copyright'], ['one_piece']);
    expect(detail.post.tags['meta'], ['english']);
    expect(
      detail.post.tags['general'],
      containsAll(<String>['transformation', 'big_breasts', 'full_color']),
    );
    expect(detail.post.description.split('\n').first, 'CHOP STICK 2');
    expect(detail.post.description, contains('Kakutou Oukoku'));
    expect(detail.post.description, contains('57 páginas'));
    // Cover alone from detail: reader route fills pages,
    // related/Streaming covers are never pages.
    expect(detail.pages, hasLength(1));
    expect(detail.pages.single.file, contains('/cm/n111/001.webp'));
    expect(detail.pages.single.uploaderName, 'Kakutou Oukoku');
    expect(detail.pages.single.allTags, contains('transformation'));
    expect(isHentaiDbPartialPost(detail.post), isFalse);
    expect(isHentaiDbPartialPost(detail.pages.single), isFalse);
  });

  test('§1072 thumb cover: related anime covers never pages', () {
    // Okami 2026-12-26 11:01 CST: «esta poniendo
    // portadas de los animes de streaming en vez de
    // poner las paginas correspondientes».
    const String html = '''
<html><body><h1>Book</h1>
<img src="/i/320/cm/n111/001.webp">
<a href="/s/aaa"><img src="/i/320/cm/n999/001.webp"></a>
<a href="/s/bbb"><img src="/i/480/cm/n998/001.webp"></a>
<a href="/comics/other"><img src="/i/320/cm/n888/001.jpg"></a>
</body></html>''';
    final List<String> pages = hentaiDbOwnPageImages(html);
    expect(pages, hasLength(1));
    expect(pages.single, contains('/cm/n111/'));
    final detail = parseHentaiDbDetail(html, '/comics/book1');
    expect(detail.pages, hasLength(1));
  });

  test('§1072 reader pages own key only, sorted', () {
    const String html = '''
<html><body><h1>Book</h1>
<img src="/cm/n111/003.webp"><img src="/cm/n111/001.webp">
<img src="/cm/n111/002.webp"><img src="/i/320/cm/n999/001.webp">
</body></html>''';
    expect(hentaiDbOwnPageImages(html).map((u) => u.split('/').last), [
      '001.webp',
      '002.webp',
      '003.webp',
    ]);
  });

  test('§1072 listing card partial + artist from card/API', () {
    const String html = '''
<html><body><ol class="grid">
<li class="card cx"><a class="ca" href="/comics/rsFYHvKU" title="Book A">
<span class="cv"><img src="/i/320/cm/n708913/001.webp" alt=""></span>
<span class="ct">Book A</span>
<span class="cm">Laterrenamed · <span class="fig">29</span> pages</span>
</a></li></ol></body></html>''';
    final post = parseHentaiDbMangaList(html).single;
    expect(post.uploaderName, 'Laterrenamed');
    expect(isHentaiDbPartialPost(post), isTrue);

    final cards = parseHentaiDbApiCards(
      '{"rows":[{"t":"Book B","a":"Gsus","h":"/comics/bbb",'
      '"c":"/cm/n2/001.webp"}]}',
      section: 'Comics',
    );
    expect(cards.single.studio, 'Gsus');
  });

  test('§1072 loli/shota detail blocked, not-found never a book', () {
    final detail = parseHentaiDbDetail(
      detailHtml.replaceAll('Transformation', 'Loli'),
      '/comics/doEsa95T',
    );
    expect(detail.post.allTags, contains('loli'));
    expect(postIsProhibited(host: hentaiDbBaseUrl, post: detail.post), isTrue);
    expect(hentaiDbTitleIsNotFound('Page not found'), isTrue);
    expect(hentaiDbTitleIsNotFound('CHOP STICK 2'), isFalse);
  });

  test('§1072 partial gate wired in gallery/loading/query', () {
    String read(String path) => File(path).readAsStringSync();
    expect(
      read('lib/post/widget/detail/gallery.dart'),
      contains('isHentaiDbPartialPost(post)'),
    );
    expect(
      'isHentaiDbPartialPost(data)'
          .allMatches(read('lib/post/widget/detail/loading.dart'))
          .length,
      2,
    );
    final String query = read('lib/post/data/query.dart');
    expect(query, contains('isHentaiDbPartialPost(incoming)'));
    expect(query, contains('isHentaiDbHost(identity.host)'));
    final String client = read('lib/post/data/hentaidb.dart');
    expect(client, contains('outcome=book-enrich'));
    expect(client, contains('outcome=detail-not-found'));
  });
}
