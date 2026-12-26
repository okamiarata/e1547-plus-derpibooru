import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

String _detail(String title, List<String> tags) =>
    '''
<main>
  <h1>$title</h1>
  <section>
    <h2>INFORMACIÓN</h2>
    <div><span>SINOPSIS</span><p>Una historia adulta entre adultos.</p></div>
    <div><span>TYPE</span><span>Doujinshi</span></div>
    <div><span>TAGS</span>${tags.map((t) => '<span>$t</span>').join()}</div>
    <div><span>AUTOR</span><span>Gudl</span></div>
    <div><span>LANGUAGE</span><span>Español</span></div>
  </section>
  <a href="/view_uploads/777">Leer</a>
  <img src="https://tmohentai.app/uploads/inline-1.jpg">
  <img src="https://tmohentai.app/uploads/inline-2.jpg">
</main>
''';

const String _reader = '''
<main>
  <img src="https://tmohentai.app/uploads/page-1.jpg">
  <img src="https://tmohentai.app/uploads/page-2.jpg">
  <img src="https://tmohentai.app/uploads/page-3.jpg">
</main>
''';

void main() {
  test('§1061 pool reuses loaded detail, no refetch', () async {
    int requests = 0;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests++;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: options.uri.path.startsWith('/view_uploads/')
                  ? _reader
                  : _detail('Obra pool', ['Vanilla', 'Furry']),
            ),
          );
        },
      ),
    );
    const String slug = 'library/doujinshi/6101/obra-pool';
    final detail = await tmoHentaiDetail(dio, slug);
    expect(detail.pages, hasLength(3));
    expect(requests, 2);
    // Opening the pool right after: cache, zero
    // new requests (was detail + reader in series).
    final pool = await tmoHentaiDetail(dio, slug, preferCache: true);
    expect(pool.pages, hasLength(3));
    expect(requests, 2);
  });

  test('§1061 reader timeout falls back to inline pages', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.path.startsWith('/view_uploads/')) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.receiveTimeout,
              ),
            );
            return;
          }
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: _detail('Obra inline', ['Vanilla']),
            ),
          );
        },
      ),
    );
    // Was «Failed to load pool» (Okami 2026-12-25
    // 22:57 CST); inline pages must survive.
    final detail = await tmoHentaiDetail(
      dio,
      'library/doujinshi/6102/obra-inline',
    );
    expect(detail.pages, hasLength(2));
  });

  test('§1061 prohibited work never cached or served', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: options.uri.path.startsWith('/view_uploads/')
                  ? _reader
                  : _detail('Obra prohibida', ['Shota']),
            ),
          );
        },
      ),
    );
    const String slug = 'library/doujinshi/6103/obra-prohibida';
    await expectLater(
      tmoHentaiDetail(dio, slug),
      throwsA(isA<UnsupportedError>()),
    );
    await expectLater(
      tmoHentaiDetail(dio, slug, preferCache: true),
      throwsA(isA<UnsupportedError>()),
    );
  });
}
