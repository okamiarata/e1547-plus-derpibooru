import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1311 HAR enmienda (Okami 2026-12-31 14:53 CST):
// home HAR = GET /gpage/3 200 signed, hot HAR =
// GET /favorites/3 200 signed "Most Favorited",
// both 23 comic cards, covers on
// img.myhentaicomics.com, pagination on the same
// route. Export carried no Cookie header, so
// cookie names could not be inspected.
void main() {
  const String mhg = 'https://myhentaigallery.com';

  test('§1311 HAR Home/Hot routes distinct, paginate', () {
    expect(myGalleryListUrl(mhg, '', 1), '$mhg/gpage/1');
    expect(myGalleryListUrl(mhg, '', 3), '$mhg/gpage/3');
    expect(myGalleryListUrl(mhg, 'order:score', 1), '$mhg/favorites/1');
    expect(myGalleryListUrl(mhg, 'order:score', 3), '$mhg/favorites/3');
    expect(
      myGalleryListUrl(mhg, 'order:score', 2),
      isNot(contains('profile')),
    );
    expect(
      myGalleryListUrl(mhg, 'wolf order:score', 2),
      '$mhg/search/2?query=wolf',
    );
  });

  test('§1311 HAR card shape parses, cover host kept', () {
    final posts = parseMyGalleryList('''
      <div class="item"><div class="comic-inner">
      <a class="comic-thumb" href="/a/42">
      <img src="https://img.myhentaicomics.com/mhc/images/Wolf Tales/thumbnail/001.jpg">
      <span class="number-of-pages">20 pages</span></a>
      <div class="comic-info"><a class="comic-name" href="/a/42">Wolf Tales</a>
      <span class="tag-name">Furry</span></div></div></div>
      <a href="/a/category/14">Furry</a>
      <a href="/favorites/2">2</a>
    ''', mhg);
    expect(posts, hasLength(1));
    expect(posts.single.description, 'Wolf Tales');
    expect(posts.single.preview, contains('img.myhentaicomics.com'));
    expect(posts.single.isFavorited, isFalse);
  });

  test('§1311 Dio HTML leg navigation-shaped, no XHR', () async {
    Map<String, dynamic> seen = {};
    String seenPath = '';
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            seen = options.headers;
            seenPath = options.uri.path;
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data:
                    '<a href="/a/9"><img alt="Obra" '
                    'src="https://img.myhentaicomics.com/mhc/images/Obra/thumbnail/1.jpg">'
                    '</a><a href="/a/9">Obra</a>',
              ),
            );
          },
        ),
      );
    final posts = await myGallerySearch(
      dio,
      'myhentaigallery.com',
      tags: 'order:score',
      page: 3,
    );
    expect(posts, hasLength(1));
    expect(seenPath, '/favorites/3');
    expect('${seen['Accept']}', contains('text/html'));
    expect(seen.keys, isNot(contains('X-Requested-With')));
    expect(seen.keys, isNot(contains('Origin')));
  });
}
