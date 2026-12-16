import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §559 (Okami 2026-12-16): Pixiv feed R-18 posts opened
/// "Post is unavailable" while safe posts opened fine.
/// Guest/challenged-signed detail serves R-18 metadata with
/// no original tier; the real regular image must open, and
/// a signed work-detail read must never fall back to guest.
void main() {
  Map<String, dynamic> detail({
    required int xRestrict,
    required String? original,
  }) => {
    'error': false,
    'body': {
      'illustId': 150176341,
      'title': 'R-18 work',
      'description': '',
      'illustType': 0,
      'pageCount': 2,
      'width': 1200,
      'height': 1600,
      'userId': 4242,
      'userName': 'Wepwawet',
      'xRestrict': xRestrict,
      'createDate': '2026-12-16T00:00:00+09:00',
      'likeCount': 6390,
      'bookmarkCount': 3482,
      'commentCount': 0,
      'urls': {
        'original': original,
        'regular':
            'https://i.pximg.net/c/600x1200_90/img-master/img/'
            '2026/12/16/150176341_p0_master1200.jpg',
        'small':
            'https://i.pximg.net/c/250x250_80_a2/img-master/img/'
            '2026/12/16/150176341_p0_square1200.jpg',
      },
      'tags': {
        'tags': [
          {'tag': 'R-18'},
        ],
      },
    },
  };

  test('R-18 detail without original opens on real regular image', () {
    final Post post = pixivPostFromDetail(
      detail(xRestrict: 1, original: null),
    )!;
    expect(post.rating, Rating.e);
    expect(post.file, contains('_p0_master1200.jpg'));
    expect(post.sample, post.file);
    expect(post.preview, contains('_p0_square1200.jpg'));
    expect(post.relationships.children, hasLength(1));
  });

  test('safe detail keeps original exactly', () {
    final Post post = pixivPostFromDetail(
      detail(
        xRestrict: 0,
        original:
            'https://i.pximg.net/img-original/img/2026/12/16/'
            '150176341_p0.png',
      ),
    )!;
    expect(post.rating, Rating.s);
    expect(post.file, contains('_p0.png'));
    expect(post.sample, contains('_p0_master1200.jpg'));
  });

  test('placeholder tiers never become the file', () {
    final Map<String, dynamic> json = detail(xRestrict: 1, original: null);
    final Map<String, dynamic> urls =
        (json['body'] as Map<String, dynamic>)['urls'] as Map<String, dynamic>;
    urls['regular'] = 'https://s.pximg.net/common/images/limit_sanity.png';
    final Post post = pixivPostFromDetail(json)!;
    expect(post.file, contains('_p0_square1200.jpg'));
    expect(post.sample, post.file);
  });

  test('work detail ajax forbids guest fallback, list does not', () async {
    final List<RequestOptions> requests = [];
    final Dio dio = Dio()
      ..httpClientAdapter = _Adapter((options) {
        requests.add(options);
        return ResponseBody.fromString(
          jsonEncode(detail(xRestrict: 1, original: null)),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
    await pixivAjaxGet(dio, '/ajax/illust/150176341');
    await pixivAjaxGet(dio, '/ajax/illust/150176341/pages');
    await pixivAjaxGet(dio, '/ajax/novel/123');
    await pixivAjaxGet(dio, '/ajax/discovery/artworks');
    expect(requests[0].extra['pixivNoGuestFallback'], isTrue);
    expect(requests[1].extra['pixivNoGuestFallback'], isTrue);
    expect(requests[2].extra['pixivNoGuestFallback'], isTrue);
    expect(requests[3].extra['pixivNoGuestFallback'], isNull);
  });
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}
