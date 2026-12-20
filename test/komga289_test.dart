import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKomga implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  Map<String, dynamic> book(String id, {int pages = 3}) => {
    'id': id,
    'seriesId': 'series-1',
    'seriesTitle': 'Snow Angels',
    'libraryId': 'lib-1',
    'name': 'Issue $id',
    'created': '2026-12-01T10:00:00',
    'lastModified': '2026-12-02T10:00:00',
    'sizeBytes': 1234,
    'media': {
      'status': 'READY',
      'mediaType': 'application/zip',
      'pagesCount': pages,
    },
    'metadata': {
      'title': 'Issue $id',
      'summary': 'A winter tale.',
      'authors': [
        {'name': 'Okami Arata', 'role': 'writer'},
      ],
      'tags': ['winter'],
    },
    'readProgress': {'page': 2, 'completed': false},
    'deleted': false,
  };

  Map<String, dynamic> series() => {
    'id': 'series-1',
    'libraryId': 'lib-1',
    'name': 'Snow Angels',
    'booksCount': 2,
    'metadata': {
      'title': 'Snow Angels',
      'summary': 'Series summary.',
      'publisher': 'Indie',
      'ageRating': 18,
      'genres': ['fantasy'],
      'sharingLabels': <String>[],
    },
    'booksMetadata': {
      'authors': [
        {'name': 'Okami Arata', 'role': 'writer'},
      ],
      'tags': ['snow'],
    },
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final String path = options.uri.path;
    Object? body;
    int status = 200;
    if (options.headers['X-API-Key'] != 'test-key') {
      status = 401;
      body = {'error': 'unauthorized'};
    } else if (path.endsWith('/api/v2/users/me')) {
      body = {'email': 'okami@example.com', 'name': 'Okami'};
    } else if (path.endsWith('/api/v1/books/list')) {
      body = {
        'content': [book('book-1'), book('book-2')],
        'last': true,
        'totalPages': 1,
      };
    } else if (path.endsWith('/api/v1/series/series-1/books')) {
      body = {
        'content': [book('book-1'), book('book-2')],
        'last': true,
      };
    } else if (path.endsWith('/api/v1/series/series-1')) {
      body = series();
    } else if (path.endsWith('/api/v1/books/book-1/pages')) {
      body = [
        {'number': 1, 'width': 800, 'height': 1200, 'sizeBytes': 10},
        {'number': 2, 'width': 800, 'height': 1200, 'sizeBytes': 11},
        {'number': 3, 'width': 800, 'height': 1200, 'sizeBytes': 12},
      ];
    } else if (path.endsWith('/api/v1/books/book-1')) {
      body = book('book-1');
    } else if (path.endsWith('/read-progress')) {
      body = <String, dynamic>{};
    } else {
      status = 404;
      body = {'error': 'not found'};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  const String base = 'http://192.168.1.10:25600/komga';

  Dio dioWith(_FakeKomga fake) => Dio()..httpClientAdapter = fake;

  test('§289 server URL validation', () {
    expect(
      normalizeKomgaServerUrl('komga.example.com'),
      'https://komga.example.com',
    );
    expect(normalizeKomgaServerUrl('$base/'), base);
    expect(normalizeKomgaServerUrl('http://example.com:25600'), isNull);
    expect(normalizeKomgaServerUrl('https://user:pass@example.com'), isNull);
    expect(normalizeKomgaServerUrl('https://example.com/?x=1'), isNull);
    expect(komgaServerUrlError('http://example.com'), contains('HTTPS'));
  });

  test('§289 identity marker and no like', () {
    const Map<String, String> headers = {
      komgaSourceHeader: 'komga',
      komgaApiKeyHeader: 'test-key',
    };
    expect(isKomgaIdentity(headers), isTrue);
    expect(komgaApiKey(headers), 'test-key');
    expect(supportsPostFavorite(base, headers: headers), isFalse);
  });

  test('§289 search maps books, series pool, author, rating', () async {
    final _FakeKomga fake = _FakeKomga();
    final KomgaPage page = await komgaSearchPage(
      dioWith(fake),
      base: base,
      apiKey: 'test-key',
      query: komgaSearchQuery('winter artist:Okami_Arata'),
    );
    expect(page.posts, hasLength(2));
    final Post post = page.posts.first;
    expect(post.uploaderName, 'Okami Arata');
    expect(post.rating, Rating.e);
    // §738: book pool (pages) first, series pool second.
    expect(post.pools, [
      komgaBookPoolId(base, 'book-1'),
      komgaSeriesPoolId(base, 'series-1'),
    ]);
    expect(post.relationships.children, hasLength(2));
    expect(post.file, contains('/books/book-1/pages/1'));
    expect(post.preview, contains('/books/book-1/thumbnail'));
    expect(post.description, contains('page 2 of 3'));
    // The key rode only as X-API-Key to the exact server.
    expect(
      fake.requests.every(
        (request) =>
            request.headers['X-API-Key'] == 'test-key' &&
            request.uri.host == '192.168.1.10',
      ),
      isTrue,
    );
    // Media headers carry the key only under the base path.
    expect(
      mediaHttpHeaders('$base/api/v1/books/book-1/thumbnail'),
      containsPair('X-API-Key', 'test-key'),
    );
    expect(mediaHttpHeaders('http://192.168.1.10:25600/other/x.jpg'), isNull);
    expect(mediaHttpHeaders('https://example.com/x.jpg'), isNull);
  });

  test('§289 detail page child and read progress write', () async {
    final _FakeKomga fake = _FakeKomga();
    final Dio dio = dioWith(fake);
    await komgaSearchPage(
      dio,
      base: base,
      apiKey: 'test-key',
      query: komgaSearchQuery(''),
    );
    final Post page = await komgaSubmission(
      dio,
      base: base,
      apiKey: 'test-key',
      syntheticId: komgaPagePostId(base, 'book-1', 2),
    );
    expect(page.file, contains('/books/book-1/pages/2'));
    expect(page.relationships.parentId, komgaBookPostId(base, 'book-1'));
    expect(page.width, 800);
    await komgaMarkReadProgress(
      dio,
      base: base,
      apiKey: 'test-key',
      bookId: 'book-1',
      completed: true,
    );
    final RequestOptions write = fake.requests.last;
    expect(write.method, 'PATCH');
    expect(write.uri.path, endsWith('/books/book-1/read-progress'));
    expect((write.data as Map)['completed'], isTrue);
  });

  test('§289 pool books and me + refused key', () async {
    final _FakeKomga fake = _FakeKomga();
    final Dio dio = dioWith(fake);
    expect(await komgaMe(dio, base: base, apiKey: 'test-key'), 'Okami');
    final List<Map<String, dynamic>> books = await komgaPoolBooks(
      dio,
      base: base,
      apiKey: 'test-key',
      kind: 'series',
      id: 'series-1',
    );
    expect(books, hasLength(2));
    await expectLater(
      komgaMe(dio, base: base, apiKey: 'wrong'),
      throwsA(isA<KomgaException>()),
    );
  });

  test('§289 query translation and fav honest error', () async {
    final KomgaSearchQuery query = komgaSearchQuery(
      'snow tag:winter genre:fantasy read:progress order:title',
    );
    expect(query.text, 'snow');
    expect(query.tag, 'winter');
    expect(query.genre, 'fantasy');
    expect(query.readStatus, 'IN_PROGRESS');
    expect(query.order, 'metadata.titleSort,asc');
    await expectLater(
      komgaSearchPage(
        dioWith(_FakeKomga()),
        base: base,
        apiKey: 'test-key',
        query: komgaSearchQuery('fav:me'),
      ),
      throwsA(isA<KomgaException>()),
    );
  });

  test('§289 web UI links resolve on registered base only', () {
    registerKomgaBase(base);
    final Link? book = const KomgaLinkParser().parse('$base/book/book-1');
    expect(book?.type, LinkType.post);
    expect(book?.id, komgaBookPostId(base, 'book-1'));
    expect(book?.host, base);
    final Link? series = const KomgaLinkParser().parse('$base/series/series-1');
    expect(series?.type, LinkType.pool);
    expect(
      const KomgaLinkParser().parse('https://example.com/book/book-1'),
      isNull,
    );
  });
}
