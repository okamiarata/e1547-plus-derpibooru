import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _dio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
  List<RequestOptions> seen,
) {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptor) async {
        seen.add(options);
        interceptor.resolve(await handler(options));
      },
    ),
  );
  return dio;
}

Response<dynamic> _json(RequestOptions options, Object? data) =>
    Response<dynamic>(requestOptions: options, data: data, statusCode: 200);

Map<String, dynamic> _row(int id, {List<int> tagIds = const []}) => {
  'id': id,
  'english_title': 'Gallery $id',
  'thumbnail': 'galleries/$id/thumb.webp',
  'thumbnail_width': 350,
  'thumbnail_height': 500,
  'num_favorites': 10,
  'tag_ids': tagIds,
};

void main() {
  test('§1014 favourites list session-only, prohibited out', () async {
    final List<RequestOptions> seen = [];
    final Dio dio = _dio(
      (options) async => _json(options, {
        'result': [
          _row(1),
          _row(2, tagIds: [19440]),
        ],
        'num_pages': 1,
        'per_page': 25,
        'total': 2,
      }),
      seen,
    );
    await expectLater(
      nhentaiFavorites(dio, hasSession: false),
      throwsA(isA<NhentaiException>()),
    );
    expect(seen, isEmpty);
    final List<Post> posts = await nhentaiFavorites(
      dio,
      page: 2,
      hasSession: true,
    );
    expect(seen.single.path, contains('/api/v2/favorites'));
    expect(seen.single.queryParameters['page'], 2);
    expect(posts.map((p) => p.id), [1]);
    expect(posts.single.isFavorited, isTrue);
    expect(sourceHasFavouritesSection('https://nhentai.net'), isTrue);
  });

  test('§1014 heart POST/DELETE confirmed, guest never local', () async {
    final List<RequestOptions> seen = [];
    final Dio dio = _dio(
      (options) async => _json(options, {
        'favorited': options.method == 'POST',
        'num_favorites': 784,
      }),
      seen,
    );
    await expectLater(
      nhentaiSetFavorite(dio, 708937, favorite: true, hasSession: false),
      throwsA(isA<NhentaiException>()),
    );
    expect(seen, isEmpty);
    await nhentaiSetFavorite(dio, 708937, favorite: true, hasSession: true);
    await nhentaiSetFavorite(dio, 708937, favorite: false, hasSession: true);
    expect(seen.map((o) => o.method), ['POST', 'DELETE']);
    expect(
      seen.first.path,
      'https://nhentai.net/api/v2/galleries/708937/favorite',
    );
  });

  test('§1014 detail is_favorited and tag search autocomplete', () async {
    final detail = parseNhentaiDetail({
      'id': 708937,
      'title': {'english': 'Work'},
      'cover': {'path': 'galleries/1/cover.webp', 'width': 350, 'height': 500},
      'thumbnail': {'path': 'galleries/1/thumb.webp'},
      'tags': const [],
      'pages': const [],
      'num_favorites': 782,
      'is_favorited': true,
      'upload_date': 0,
    });
    expect(detail.post.isFavorited, isTrue);

    final List<RequestOptions> seen = [];
    final Dio dio = _dio(
      (options) async => _json(options, [
        {'id': 158486, 'type': 'tag', 'name': 'furry', 'count': 5},
        {'id': 19440, 'type': 'tag', 'name': 'lolicon', 'count': 9},
        {'id': 3, 'type': 'tag', 'name': 'loli', 'count': 9},
      ]),
      seen,
    );
    final rows = await nhentaiTagSearch(dio, type: 'tag', query: 'fur');
    expect(rows.map((r) => r.name), ['furry']);
    expect(seen.single.method, 'POST');
    expect(seen.single.path, contains('/api/v2/tags/search'));
    expect(seen.single.data, {'limit': 10, 'type': 'tag', 'query': 'fur'});
    expect(await nhentaiTagSearch(dio, type: 'pages', query: 'fur'), isEmpty);
  });
}
