import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §821 Newgrounds thumbs still warning; §822 MangaDex
/// Status session expired; §823 ToonKotsu Home tiles
/// empty (Okami 2026-12-20 15:27-15:29 CST).
void main() {
  setUpAll(initializeTestApp);

  test('§821 social card splits medium preview / full file', () {
    const String html = r'''
<div><img src="https://art.ngfiles.com/medium_views/8226000/8226622_1_a_x.abc.webp?f2" data-smart-scale="3200,5333">
<script>ngImageViewer({"src":"https:\\/\\/art.ngfiles.com\\/images\\/8226000\\/8226622_1_a_x.abc.webp?f1"})</script>
<a href="https://www.newgrounds.com/art/view/viejillox/unexpected-stream">Unexpected stream</a></div>''';
    final List<Post> posts = newgroundsPostsFromSocialHtml(html);
    expect(posts, hasLength(1));
    expect(posts.single.preview, contains('/medium_views/'));
    expect(posts.single.sample, contains('/medium_views/'));
    expect(posts.single.file, contains('/images/'));
  });

  test('§822 expired bearer renews up front from refresh', () async {
    String jwt(int exp) {
      String seg(Object? v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      return '${seg({'alg': 'none'})}.${seg({'exp': exp})}.sig';
    }

    final String expired = jwt(1000000000);
    final String fresh = jwt(4102444800);
    expect(mangaDexJwtExpired(expired), isTrue);
    expect(mangaDexJwtExpired(fresh), isFalse);
    final Map<String, String> headers = {
      customHostWebStorageSessionHeader: jsonEncode({
        'auth._token.local': expired,
        // JSON-wrapped refresh entry must still register.
        'auth._refresh_token.local': jsonEncode({'token': 'refresh-token-1234567890'}),
      }),
    };
    expect(mangaDexRefreshToken(headers), 'refresh-token-1234567890');
    final Dio dio = Dio()..httpClientAdapter = _RefreshAdapter(fresh);
    final String? bearer = await mangaDexResolveBearerToken(dio, headers);
    expect(bearer, fresh);
  });

  test('§823 toonkotsu cover fallback + media referer', () {
    final Post? post = toonkotsuPostFromSeries({
      'code': 'abc123',
      'title': 'Some Series',
    });
    expect(post, isNotNull);
    expect(post!.preview, contains('img.toonkotsu.com/api/cover/abc123/'));
    expect(
      mediaHttpHeaders(post.preview!)?['Referer'],
      'https://toonkotsu.com/',
    );
    expect(mediaHttpHeaders(post.preview!), isNot(contains('User-Agent')));
  });
}

class _RefreshAdapter implements HttpClientAdapter {
  _RefreshAdapter(this.fresh);
  final String fresh;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.uri.path, '/auth/refresh');
    return ResponseBody.fromString(
      jsonEncode({
        'token': {'session': fresh, 'refresh': 'rotated-refresh-1234567890'},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
