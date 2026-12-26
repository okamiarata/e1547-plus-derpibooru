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

  test('§1048 tag terms: quoted, underscore, numeric category kept', () {
    expect(myGalleryTagTerms('tag:yuri'), ['yuri']);
    expect(myGalleryTagTerms('tag:"monster girl" princess'), ['monster girl']);
    expect(myGalleryTagTerms('tag:monster_girl tag:furry'), [
      'monster girl',
      'furry',
    ]);
    expect(myGalleryTagTerms('category:61'), isEmpty);
    expect(myGalleryTagTerms('yuri'), isEmpty);
    expect(myGalleryQueryProhibited('tag:"loli"'), isTrue);
    expect(myGalleryQueryProhibited('tag:shota'), isTrue);
  });

  test('§1048 tag:yuri resolves alias segment, never title', () async {
    // Live §1048: Yuri is the category
    // `Lesbian | Yuri | Girls Only` (id 61); exact
    // whole-name matching never found it and the old
    // code fell back to title matches (Okami
    // 2026-12-25 21:40 CST).
    final adapter = _FakeAdapter((options) {
      final Uri uri = options.uri;
      if (uri.path == '/tags') {
        return _body(
          '[{"id":249,"text":"Yuri On Ice","type":"parody"},'
          '{"id":61,"text":"Lesbian | Yuri | Girls Only",'
          '"type":"category"}]',
        );
      }
      return _body(_card);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await myGallerySearch(dio, mmg, tags: 'tag:yuri');
    expect(posts.length, 1);
    final Uri search = adapter.requests.last;
    expect(search.queryParameters['tags[0]'], '61');
    expect(search.queryParameters.containsKey('query'), isFalse);
  });

  test('§1048 multiple tags intersect, title words combine', () async {
    final adapter = _FakeAdapter((options) {
      final Uri uri = options.uri;
      if (uri.path == '/tags') {
        final String term = uri.queryParameters['term'] ?? '';
        return _body(
          term == 'furry'
              ? '[{"id":41,"text":"Furry","type":"category"}]'
              : '[{"id":61,"text":"Lesbian | Yuri | Girls Only",'
                    '"type":"category"}]',
        );
      }
      return _body(_card.replaceAll('/z/', '/a/'));
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await myGallerySearch(dio, mhg, tags: 'tag:furry tag:yuri princess');
    final Uri search = adapter.requests.last;
    expect(search.queryParameters['tags[0]'], '41');
    expect(search.queryParameters['tags[1]'], '61');
    expect(search.queryParameters['query'], 'princess');
  });

  test('§1048 unresolved tag is honest empty, no title fallback', () async {
    final adapter = _FakeAdapter((options) {
      if (options.uri.path == '/tags') return _body('[]');
      if (options.uri.path == '/tag/category') {
        return _body('<html></html>');
      }
      return _body(_card);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<Post> posts = await myGallerySearch(
      dio,
      mmg,
      tags: 'tag:nosuchtag',
    );
    expect(posts, isEmpty);
    expect(
      adapter.requests.any((u) => u.queryParameters.containsKey('query')),
      isFalse,
    );
  });

  test('§1048 typing suggests the matching tag in tag: form', () {
    // Live shape: `yur` matches the alias category.
    expect(
      parseMyGalleryTagSuggestions(
        '[{"id":249,"text":"Yuri On Ice","type":"parody"},'
            '{"id":61,"text":"Lesbian | Yuri | Girls Only",'
            '"type":"category"}]',
        'yur',
      ),
      ['tag:yuri_on_ice', 'tag:yuri'],
    );
    expect(
      parseMyGalleryTagSuggestions(
        '[{"id":41,"text":"Furry","type":"category"}]',
        'fur',
      ),
      ['tag:furry'],
    );
    expect(
      parseMyGalleryTagSuggestions(
        '[{"id":9,"text":"Loli","type":"category"}]',
        'lol',
      ),
      isEmpty,
    );
    expect(parseMyGalleryTagSuggestions('not json', 'yur'), isEmpty);
    final String suggestions = File(
      'lib/tag/widget/suggestions.dart',
    ).readAsStringSync();
    expect(suggestions, contains('myGalleryTagSuggestions'));
    expect(suggestions, contains('isMyGalleryHost(client.identity.host)'));
  });

  test('§1048 tag click sends tag:, plain stays title', () {
    final String prompt = File('lib/tag/widget/prompt.dart').readAsStringSync();
    expect(prompt, contains('isMyGalleryHost(client.identity.host)'));
    expect(prompt, contains("'tag:\${tag.replaceAll(' ', '_')}'"));
    final String actions = File(
      'lib/post/widget/search/widget/actions.dart',
    ).readAsStringSync();
    expect(actions, contains('isMyGalleryHost(client.identity.host)'));
    expect(actions, contains('if (!myGallery) SubtractTagAction'));
    final String src = File('lib/post/data/mygallery.dart').readAsStringSync();
    expect(src, contains('outcome=tag-unresolved'));
    expect(src, isNot(contains('outcome=search-filter')));
  });
}
