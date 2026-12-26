import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

String _panel({
  required String title,
  required List<String> tags,
  String synopsis = 'Una historia adulta entre adultos.',
}) =>
    '''
<main>
  <h1>$title</h1>
  <section>
    <h2>INFORMACIÓN</h2>
    <div><span>SINOPSIS</span><p>$synopsis</p></div>
    <div><span>TYPE</span><span>Doujinshi</span></div>
    <div><span>TAGS</span>
      ${tags.map((t) => '<span>$t</span>').join()}
    </div>
    <div><span>AUTOR</span><span>Karma Tatsurou</span></div>
    <div><span>UPLOADED BY</span><span>DokutaScan</span></div>
    <div><span>LANGUAGE</span><span>Español</span></div>
    <div><span>CREADO</span><span>hace 6 días</span></div>
  </section>
  <img src="https://tmohentai.app/uploads/p1.jpg">
</main>
''';

Dio _dio(Map<String, String> pages) {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final String? body = pages[options.uri.path];
        if (body == null) {
          handler.reject(
            DioException(requestOptions: options, error: 'no page'),
          );
          return;
        }
        handler.resolve(
          Response<dynamic>(
            requestOptions: options,
            statusCode: 200,
            data: body,
          ),
        );
      },
    ),
  );
  return dio;
}

void main() {
  test('§1033 detail: panel chips are tags, shota/loli blocked', () {
    for (final String blocked in ['Shota', 'Loli']) {
      final detail = parseTmoHentaiDetail(
        _panel(
          title: 'Obra $blocked',
          tags: ['Milf', 'Incest', blocked, 'Big Breast'],
          synopsis: '$blocked y su madre viven juntos.',
        ),
        'library/doujinshi/23768/obra-${blocked.toLowerCase()}',
      );
      expect(detail.post.allTags, contains(blocked.toLowerCase()));
      expect(detail.post.allTags, contains('big_breast'));
      expect(detail.post.allTags, contains('doujinshi'));
      expect(detail.post.allTags, contains('espanol'));
      // §1053: AUTOR marks artist; UPLOADED BY is uploader.
      expect(detail.post.tags['artist'], ['karma_tatsurou']);
      expect(detail.post.uploaderName, 'DokutaScan');
      expect(detail.post.description, contains('viven juntos'));
      expect(
        postIsProhibited(host: tmoHentaiBaseUrl, post: detail.post),
        isTrue,
        reason: blocked,
      );
      expect(detail.pages.single.allTags, contains(blocked.toLowerCase()));
    }
    final safe = parseTmoHentaiDetail(
      _panel(title: 'Obra Segura', tags: ['Vanilla', 'Furry']),
      'library/doujinshi/23769/obra-segura',
    );
    expect(safe.post.allTags, containsAll(['vanilla', 'furry', 'doujinshi']));
    expect(postIsProhibited(host: tmoHentaiBaseUrl, post: safe.post), isFalse);
  });

  test('§1033 list: chip/data tags drop shota/loli cards', () {
    final List<Post> posts = parseTmoHentaiList('''
      <div class="card">
        <a href="/library/doujinshi/1/uno" title="Uno">
          <img src="https://tmohentai.app/uploads/uno.jpg" alt="Uno">
        </a>
        <span class="tag-chip">Shota</span>
        <span class="tag-chip">Milf</span>
      </div>
      <div class="card" data-tags="loli,vanilla">
        <a href="/library/doujinshi/2/dos" title="Dos">
          <img src="https://tmohentai.app/uploads/dos.jpg" alt="Dos">
        </a>
      </div>
      <div class="card">
        <a href="/library/doujinshi/3/segura" title="Segura">
          <img src="https://tmohentai.app/uploads/segura.jpg" alt="Segura">
        </a>
        <div><span>TAGS</span><span>Vanilla</span><span>Furry</span></div>
      </div>
    ''');
    expect(posts, hasLength(1));
    expect(posts.single.allTags, containsAll(['vanilla', 'furry']));
  });

  test('§1033 search: tagless card enriched, blocked never paints', () async {
    const String list = '''
      <div class="card">
        <a href="/library/doujinshi/41/bloqueada" title="Bloqueada">
          <img src="https://tmohentai.app/uploads/b.jpg" alt="Bloqueada">
        </a>
      </div>
      <div class="card">
        <a href="/library/doujinshi/42/segura" title="Segura">
          <img src="https://tmohentai.app/uploads/s.jpg" alt="Segura">
        </a>
      </div>
    ''';
    final Dio dio = _dio({
      '/': list,
      '/library/doujinshi/41/bloqueada': _panel(
        title: 'Bloqueada',
        tags: ['Milf', 'Shota'],
      ),
      '/library/doujinshi/42/segura': _panel(
        title: 'Segura',
        tags: ['Vanilla', 'Furry'],
      ),
    });
    final List<Post> posts = await tmoHentaiSearch(dio);
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('Segura'));
    expect(posts.single.allTags, containsAll(['vanilla', 'furry']));
    // Detail/pool leg: the same panel blocks on open.
    await expectLater(
      tmoHentaiDetail(dio, 'library/doujinshi/41/bloqueada'),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
