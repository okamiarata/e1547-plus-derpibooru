import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1006 list: loli/shota-tagged cards never paint, safe stays', () {
    final List<Post> posts = parseTmoHentaiList('''
      <div class="card">
        <a href="/library/comic/1/obra-uno" title="Obra Uno">
          <img src="https://tmohentai.app/uploads/uno.jpg" alt="Obra Uno">
        </a>
        <a href="/filter/loli">Loli</a>
        <a href="/filter/vanilla">Vanilla</a>
      </div>
      <div class="card">
        <a href="/library/comic/2/obra-dos" title="Obra Dos">
          <img src="https://tmohentai.app/uploads/dos.jpg" alt="Obra Dos">
        </a>
        <a href="/filter/shota">Shota</a>
      </div>
      <div class="card">
        <a href="/library/comic/3/obra-segura" title="Obra Segura">
          <img src="https://tmohentai.app/uploads/segura.jpg" alt="Obra Segura">
        </a>
        <a href="/filter/vanilla">Vanilla</a>
        <a href="/filter/furry">Furry</a>
      </div>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('Obra Segura'));
    expect(posts.single.allTags, contains('vanilla'));
  });

  test('§1006 search: loli/shota never navigable, no request made', () async {
    expect(tmoHentaiQueryProhibited('loli'), isTrue);
    expect(tmoHentaiQueryProhibited('shota'), isTrue);
    expect(tmoHentaiQueryProhibited('tag:loli'), isTrue);
    expect(tmoHentaiQueryProhibited('tag:shota'), isTrue);
    expect(tmoHentaiQueryProhibited('etiqueta:lolicon'), isTrue);
    expect(tmoHentaiQueryProhibited('vanilla'), isFalse);
    expect(tmoHentaiQueryProhibited(''), isFalse);
    expect(isProhibitedTag('loli'), isTrue);
    expect(isProhibitedTag('shota'), isTrue);

    int requests = 0;
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests++;
            handler.reject(
              DioException(requestOptions: options, error: 'must not fetch'),
            );
          },
        ),
      );
    expect(await tmoHentaiSearch(dio, tags: 'tag:loli'), isEmpty);
    expect(await tmoHentaiSearch(dio, tags: 'shota'), isEmpty);
    expect(requests, 0);

    // Pagination never leads into the blocked route.
    expect(
      parseTmoHentaiNextPageUrl(
        '<a rel="next" href="/filter/loli/?page=2">Siguiente</a>',
        'https://tmohentai.app/filter/vanilla/',
      ),
      isNull,
    );
    expect(
      parseTmoHentaiNextPageUrl(
        '<a rel="next" href="/filter/shota/?page=2">Siguiente</a>',
        'https://tmohentai.app/',
      ),
      isNull,
    );
  });

  test('§1006 detail: loli/shota-tagged work is prohibited, safe opens', () {
    for (final String blocked in ['loli', 'shota']) {
      final detail = parseTmoHentaiDetail('''
        <main><h1>Obra</h1>
        <a href="/filter/$blocked">${blocked[0].toUpperCase()}${blocked.substring(1)}</a>
        <a href="/filter/vanilla">Vanilla</a>
        </main>
      ''', 'library/comic/9/obra');
      expect(
        postIsProhibited(host: tmoHentaiBaseUrl, post: detail.post),
        isTrue,
        reason: blocked,
      );
    }
    final safe = parseTmoHentaiDetail('''
      <main><h1>Obra Segura</h1>
      <a href="/filter/vanilla">Vanilla</a>
      </main>
    ''', 'library/comic/10/obra-segura');
    expect(postIsProhibited(host: tmoHentaiBaseUrl, post: safe.post), isFalse);
  });
}
