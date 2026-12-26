import 'dart:async';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

String _panel({required String title, required List<String> tags}) =>
    '''
<main>
  <h1>$title</h1>
  <section>
    <h2>INFORMACIÓN</h2>
    <div><span>SINOPSIS</span><p>Una historia adulta entre adultos.</p></div>
    <div><span>TYPE</span><span>Doujinshi</span></div>
    <div><span>TAGS</span>${tags.map((t) => '<span>$t</span>').join()}</div>
    <div><span>AUTOR</span><span>Karma Tatsurou</span></div>
    <div><span>LANGUAGE</span><span>Español</span></div>
  </section>
  <img src="https://tmohentai.app/uploads/p1.jpg">
</main>
''';

String _list(int firstId, int count, String prefix) => [
  for (int i = 0; i < count; i++)
    '''
      <div class="card">
        <a href="/library/doujinshi/${firstId + i}/$prefix-$i" title="Obra $i">
          <img src="https://tmohentai.app/uploads/$prefix-$i.jpg" alt="Obra $i">
        </a>
      </div>''',
].join();

void main() {
  test('§1052 enrichment: eight details in flight, block intact', () async {
    int inFlight = 0;
    int maxInFlight = 0;
    final Completer<void> gate = Completer<void>();
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final String path = options.uri.path;
          if (path == '/tag/bisexual') {
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: _list(5200, 10, 'rapida'),
              ),
            );
            return;
          }
          inFlight++;
          if (inFlight > maxInFlight) maxInFlight = inFlight;
          if (inFlight >= 8 && !gate.isCompleted) gate.complete();
          // No detail answers until eight are in
          // flight: batches of four would deadlock.
          await gate.future.timeout(const Duration(seconds: 10));
          inFlight--;
          final bool blocked = path.endsWith('rapida-3');
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: _panel(
                title: 'Obra',
                tags: blocked ? ['Bisexual', 'Shota'] : ['Bisexual', 'Vanilla'],
              ),
            ),
          );
        },
      ),
    );
    final List<Post> posts = await tmoHentaiSearch(
      dio,
      tags: 'tag:bisexual',
    ).timeout(const Duration(seconds: 15));
    expect(maxInFlight, 8);
    // The shota work never paints; the rest enrich.
    expect(posts, hasLength(9));
    expect(posts.every((p) => p.allTags.contains('bisexual')), isTrue);
    expect(posts.any((p) => p.allTags.contains('shota')), isFalse);
  });

  test('§1052 meta-only parse keeps tags/artist/synopsis', () {
    final String html = _panel(title: 'Meta', tags: ['Milf', 'Furry']);
    final full = parseTmoHentaiDetail(html, 'library/doujinshi/5301/meta');
    final meta = parseTmoHentaiDetail(
      html,
      'library/doujinshi/5301/meta',
      metaOnly: true,
    );
    expect(meta.post.allTags, full.post.allTags);
    expect(meta.post.uploaderName, 'Karma Tatsurou');
    expect(meta.post.description, contains('historia adulta'));
    expect(meta.pages, isEmpty);
    expect(meta.uploads, isEmpty);
    expect(full.pages, isNotEmpty);
  });

  test('§1052 second search reuses cached metadata', () async {
    int detailRequests = 0;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String path = options.uri.path;
          if (path != '/') detailRequests++;
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: path == '/'
                  ? _list(5400, 3, 'cacheada')
                  : _panel(title: 'Obra', tags: ['Vanilla']),
            ),
          );
        },
      ),
    );
    expect(await tmoHentaiSearch(dio), hasLength(3));
    expect(detailRequests, 3);
    expect(await tmoHentaiSearch(dio), hasLength(3));
    expect(detailRequests, 3, reason: 'cached, no refetch');
  });
}
