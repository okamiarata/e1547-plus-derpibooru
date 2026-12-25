import 'package:e1547/post/data/hentaidb.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1009 HAR routes classify faces without mixing', () {
    expect(hentaiDbFaceFor('/comics/H8om659H', 'Book'), HentaiDbFace.manga);
    expect(hentaiDbFaceFor('/watch/ISwotMI4', 'Ep 1'), HentaiDbFace.video);
    expect(hentaiDbFaceFor('/s/OlO1sTgM', 'Series'), HentaiDbFace.video);
    expect(hentaiDbFaceFor('/3d/MwSWnO2X', 'Clip'), HentaiDbFace.video);
    expect(hentaiDbSectionForPath('/watch/x'), 'Anime H');
    expect(hentaiDbSectionForPath('/r34/x'), 'R34');
    expect(hentaiDbSectionForPath('/3d/x'), '3D');
  });

  test('§1009 API rows: comics books, r34 videos only', () {
    const String comics =
        '{"total":2,"o":0,"rows":['
        '{"k":"n1","t":"Safe Book","a":"Artist","n":19,'
        '"c":"/cm/n1/001.webp","h":"/comics/aaa"},'
        '{"k":"n2","t":"Loli Book","a":"X","n":9,'
        '"c":"/cm/n2/001.webp","h":"/comics/bbb"}]}';
    final List<HentaiDbCard> books = parseHentaiDbApiCards(
      comics,
      section: 'Comics',
    );
    expect(books.map((c) => c.title), ['Safe Book']);
    expect(books.single.face, HentaiDbFace.manga);

    const String r34 =
        '{"total":2,"o":0,"rows":['
        '{"k":"x1","t":"Gallery","a":"A","n":20,'
        '"c":"/cm/x1/cover.webp","h":"/r34/aaa","v":0},'
        '{"k":"x2","t":"Animation","a":"B","n":1,'
        '"c":"/cm/x2/cover.webp","h":"/r34/bbb","v":1}]}';
    final List<HentaiDbCard> videos = parseHentaiDbApiCards(
      r34,
      section: 'R34',
    );
    expect(videos.map((c) => c.title), ['Animation']);
    expect(videos.single.face, HentaiDbFace.video);
    expect(videos.single.section, 'R34');
  });

  test('§1009 detail tags ?tag= and reader pages own cm key', () {
    final detail = parseHentaiDbDetail('''
<html><body><h1>Book</h1>
<a href="/comics/aaa/read">Read</a>
<a href="/comics?tag=Furry">Furry</a>
<a href="/comics?parody=Pokemon">Pokemon</a>
<img src="/cm/n638033/001.webp">
<img src="/cm/n638033/002.webp">
<img src="/i/320/cm/n372393/001.jpg">
</body></html>''', '/comics/aaa');
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, containsAll(<String>['furry', 'pokemon']));
    expect(
      parseHentaiDbReaderPath(
        '<a href="/comics/aaa/read">Read</a>',
        '/comics/aaa',
      ),
      '/comics/aaa/read',
    );
  });

  test('§1009 video stream direct mp4 from watch page', () {
    expect(
      parseHentaiDbVideoStream(
        '<video src="/v/1/furachi-1/2160-fs.mp4"></video>',
      ),
      'https://hentaidb.xyz/v/1/furachi-1/2160-fs.mp4',
    );
  });
}
