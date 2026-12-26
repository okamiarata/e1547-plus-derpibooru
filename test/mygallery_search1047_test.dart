import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  final List<Uri> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _body(String text) => ResponseBody.fromString(
  text,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

const String _card = '''
<div><a href="/z/793"><img src="https://img.myhentaicomics.com/mmg/images/Wolf Tales/thumbnail/001.jpg"></a>
<a href="/z/793">Wolf Tales</a><span>20 pages Furry | Vanilla</span></div>
''';

void main() {
  const String mmg = 'https://mymangagallery.com';
  const String mhg = 'https://myhentaigallery.com';

  test('§1047 exact filter parse, prohibited never resolves', () {
    expect(
      parseMyGalleryExactFilterId(
        '[{"id":41,"text":"Furry","type":"category"}]',
        'furry',
      ),
      41,
    );
    expect(
      parseMyGalleryExactFilterId(
        '[{"id":67,"text":"Monster Girl","type":"category"}]',
        'monster_girl',
      ),
      67,
    );
    // Partial or wrong-type matches do not count.
    expect(
      parseMyGalleryExactFilterId(
        '[{"id":41,"text":"Furry Tales","type":"category"}]',
        'furry',
      ),
      isNull,
    );
    expect(
      parseMyGalleryExactFilterId(
        '[{"id":9,"text":"Loli","type":"category"}]',
        'loli',
      ),
      isNull,
    );
    expect(parseMyGalleryExactFilterId('not json', 'furry'), isNull);
  });

  test('§1048 plain furry stays title search, no filter retry', () async {
    // §1048 supersedes the §1047 plain-word retry:
    // Okami 2026-12-25 21:39 CST, without `tag:` the
    // word searches the title.
    final adapter = _FakeAdapter(
      (options) => _body('<html><title>Search Results</title></html>'),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await myGallerySearch(dio, mmg, tags: 'furry');
    expect(posts, isEmpty);
    expect(adapter.requests.length, 1);
    expect(adapter.requests.single.queryParameters['query'], 'furry');
    expect(
      adapter.requests.single.queryParameters.containsKey('tags[0]'),
      isFalse,
    );
  });

  test('§1047 title hits stay, no filter retry (MHG contrast)', () async {
    // Okami 2026-12-25 21:36 CST: «En myhentaigallery
    // si funciona» — a working title search must not
    // be replaced by the filter leg.
    final adapter = _FakeAdapter(
      (options) => _body(_card.replaceAll('/z/', '/a/')),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await myGallerySearch(dio, mhg, tags: 'furry');
    expect(posts.length, 1);
    expect(adapter.requests.length, 1);
    expect(adapter.requests.single.queryParameters['query'], 'furry');
  });

  test('§1047 wiring: suggest endpoint + filter parse', () {
    final String src = File('lib/post/data/mygallery.dart').readAsStringSync();
    expect(src, contains("'suggest': '1'"));
    expect(src, contains('parseMyGalleryExactFilterId'));
  });
}
