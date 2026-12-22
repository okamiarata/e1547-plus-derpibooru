import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §886 Pawchive Hot = site Popular (Okami 2026-12-21:
/// «Hot y home son igules en pawchive»; live probe:
/// `/posts/popular?o=` 50 cards, distinct from Home,
/// no API popular endpoint) and §887 Pawchive Pools =
/// multi-image posts («No muestra pools aunque hay
/// post con varias imagenes»). Fixtures are synthetic.
void main() {
  group('§886 Hot is Popular, not Home again', () {
    test('order:rank parses as hot with no home text', () {
      final PawchiveQuery query = pawchiveParseQuery('order:rank');
      expect(query.hot, isTrue);
      expect(query.text, isEmpty);
      expect(query.random, isFalse);
    });

    test('score/favcount/popular spellings are hot too', () {
      for (final String token in [
        'order:score',
        'order:favcount',
        'order:popular',
        'sort:rank',
      ]) {
        expect(pawchiveParseQuery(token).hot, isTrue, reason: token);
      }
    });

    test('home and plain search stay not hot', () {
      expect(pawchiveParseQuery('').hot, isFalse);
      expect(pawchiveParseQuery('legoshi').hot, isFalse);
      expect(pawchiveParseQuery('order:random').hot, isFalse);
      expect(pawchiveParseQuery('order:random').random, isTrue);
    });

    test('popular page cards parse with the shared card parser', () {
      const String html = '''
<section>
<article class="post-card post-card--preview" data-id="111"
  data-service="patreon" data-user="222">
  <header class="post-card__header">Popular one</header>
  <img class="post-card__image" src="https://img.pawchive.pw/thumbnail/data/a/b/ab.jpeg">
  <time datetime="2026-12-20 10:00:00"></time>
</article>
<article class="post-card post-card--preview" data-id="333"
  data-service="fanbox" data-user="444">
  <header class="post-card__header">Popular two</header>
  <img class="post-card__image" src="https://img.pawchive.pw/thumbnail/data/c/d/cd.gif">
  <time datetime="2026-12-19 10:00:00"></time>
</article>
</section>''';
      final List<PawchiveCard> cards = pawchiveCardsFromHtml(html);
      expect(cards, hasLength(2));
      expect(cards.first.ref.key, 'patreon/222/111');
      expect(cards.first.title, 'Popular one');
      expect(cards.last.ref.key, 'fanbox/444/333');
    });
  });

  group('§887 multi-image posts are pools', () {
    Map<String, dynamic> row(
      String id,
      List<String> images, {
      String title = 'Synthetic set',
    }) => {
      'id': id,
      'user': '222',
      'service': 'patreon',
      'title': title,
      'substring': 'excerpt',
      'published': '2026-12-21T10:00:00',
      'file': {
        'name': images.first,
        'path': '/aa/${images.first}',
        'server': 'https://n1.pawchive.pw',
      },
      'attachments': [
        for (final String image in images.skip(1))
          {
            'name': image,
            'path': '/aa/$image',
            'server': 'https://n1.pawchive.pw',
          },
      ],
    };

    PoolClient clientWith(_FakeAdapter adapter) {
      final Dio dio = Dio()..httpClientAdapter = adapter;
      return PoolClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'pawchive.pw',
          username: null,
          headers: null,
        ),
      );
    }

    test('page lists only multi-image posts as pools', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        row('111', ['one.png']),
        row('222', ['a.png', 'b.png', 'c.png'], title: 'Three pages'),
        row('333', ['x.png', 'y.png'], title: 'Two pages'),
      ]);
      final List<Pool> pools = await clientWith(adapter).page(limit: 30);
      expect(pools.map((pool) => pool.name), ['Three pages', 'Two pages']);
      expect(pools.first.postCount, 3);
      expect(pools.first.postIds, hasLength(3));
      expect(pools.last.postCount, 2);
      // The generic e621 pool route is never asked.
      expect(
        adapter.requests.map((r) => r.uri.path),
        everyElement('/api/v1/posts'),
      );
    });

    test('get resolves every image of the pool in order', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        row('222', ['a.png', 'b.png', 'c.png'], title: 'Three pages'),
      ]);
      final PoolClient client = clientWith(adapter);
      final Pool listed = (await client.page(limit: 30)).single;
      final Pool opened = await client.get(id: listed.id);
      expect(opened.postIds, listed.postIds);
      expect(opened.postCount, 3);
      expect(
        adapter.requests.last.uri.path,
        '/api/v1/patreon/user/222/post/222',
      );
    });

    test('pool:/parent: queries parse instead of dropping', () {
      expect(pawchiveParseQuery('pool:123 order:pool').poolId, 123);
      expect(pawchiveParseQuery('parent:123 order:id').parentId, 123);
      expect(pawchiveParseQuery('legoshi').poolId, isNull);
      expect(pawchiveParseQuery('legoshi').parentId, isNull);
    });

    test('detail post links its pool only when multi-image', () {
      final multi = pawchivePostFromJson(row('222', ['a.png', 'b.png']));
      expect(multi.post.pools, [multi.post.id]);
      expect(multi.children.single.pools, [multi.post.id]);
      final single = pawchivePostFromJson(row('111', ['one.png']));
      expect(single.post.pools, isNull);
    });
  });
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    final Object body = path.contains('/post/')
        ? rows.firstWhere(
            (row) => path.endsWith('/post/${row['id']}'),
            orElse: () => rows.first,
          )
        : ((options.uri.queryParameters['o'] ?? '0') == '0'
              ? rows
              : const <Map<String, dynamic>>[]);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
