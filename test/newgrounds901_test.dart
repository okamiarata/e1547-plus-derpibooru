import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §901 (Okami 2026-12-21 23:11 CST, probando §899):
/// «Newgrounds no muestra ni thumbnails ni imagen de sus
/// posts, solo muestra de los games». Signed in, every
/// art/movie/music card warned while games painted.
/// Games are web content: their cover loads direct
/// (PostAudioCover, media headers only). The rest paint
/// through the image cache, whose DioFileService rides
/// the identity Dio — and its base Cookie header carried
/// the newgrounds.com website session to the ngfiles
/// media CDNs, a shape the browser never sends (HAR
/// image requests carry no Cookie) and which the CDN
/// answers with a challenge instead of the webp thumb.
void main() {
  setUpAll(initializeTestApp);

  test('§901 HAR card thumbs parse for every section', () {
    // Card shapes + thumb URLs from Okami's 2026-12-21
    // home HARs (art/movies/games/music).
    final List<Post> art = newgroundsPostsFromSocialHtml(
      '<div class="portalitem-art-cell"><a '
      'href="https://www.newgrounds.com/art/view/kaithedoodledevil/bluecheese" '
      'title="_bluecheese_"><div class="item-icon"><img '
      'src="https://art.ngfiles.com/thumbnails/5750000/'
      '5750553_full.webp?f1797893676"></div>'
      '<h4>_bluecheese_</h4><span>By KaiTheDoodleDevil</span></a></div>',
      section: 'art',
    );
    expect(
      art.single.preview,
      'https://art.ngfiles.com/thumbnails/5750000/'
      '5750553_full.webp?f1797893676',
    );
    expect(art.single.sample, art.single.preview);
    expect(art.single.ext, 'webp');
    expect(art.single.type, PostType.image);

    final List<Post> movie = newgroundsPostsFromSocialHtml(
      '<div class="portalsubmission-cell"><a '
      'href="https://www.newgrounds.com/portal/view/1069442" '
      'title="Juri Han vs Nicole Watterson">'
      '<img class="card-img" src="https://picon.ngfiles.com/'
      '1069000/flash_1069442_card.webp?f1797884339">'
      '<h4>Juri Han vs Nicole Watterson</h4>'
      '<span>By 53xy83457</span></a></div>',
      section: 'movies',
    );
    expect(
      movie.single.preview,
      'https://picon.ngfiles.com/1069000/'
      'flash_1069442_card.webp?f1797884339',
    );
    // §925: movie card is a cover-only partial.
    expect(movie.single.ext, 'mp4');
    expect(movie.single.file, isNull);

    final List<Post> music = newgroundsPostsFromSocialHtml(
      '<li><a href="https://www.newgrounds.com/audio/listen/1660639" '
      'title="song"><div class="item-icon"><img '
      'src="https://aicon.ngfiles.com/1660/1660639_medium.webp'
      '?f1797893592"></div><h4>song</h4>'
      '<span>by <strong>cupsyy</strong></span></a></li>',
      section: 'music',
    );
    expect(
      music.single.preview,
      'https://aicon.ngfiles.com/1660/1660639_medium.webp'
      '?f1797893592',
    );

    // The reference that already painted stays untouched:
    // a game is web content with the same picon thumb.
    final List<Post> game = newgroundsPostsFromSocialHtml(
      '<div class="portalsubmission-cell"><a '
      'href="https://www.newgrounds.com/portal/view/1069296" '
      'title="The Easiest Flash Ever">'
      '<img class="card-img" src="https://picon.ngfiles.com/'
      '1069000/flash_1069296_card.webp?f1797826643">'
      '<h4>The Easiest Flash Ever</h4>'
      '<span>By f-l-a-s-h-64</span></a></div>',
      section: 'games',
    );
    expect(game.single.ext, 'swf');
    expect(game.single.type, PostType.unsupported);
    expect(
      game.single.preview,
      'https://picon.ngfiles.com/1069000/'
      'flash_1069296_card.webp?f1797826643',
    );
  });

  test('§901 session cookie stays on newgrounds.com hosts', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = createDefaultDio(
      const Identity(
        id: 901,
        host: 'https://www.newgrounds.com',
        username: 'okamiarata',
        headers: {HttpHeaders.cookieHeader: 'session=abc; cf_clearance=xyz'},
      ),
    );
    dio.httpClientAdapter = adapter;

    for (final String url in [
      'https://art.ngfiles.com/thumbnails/1/1_full.webp?f1',
      'https://picon.ngfiles.com/1/flash_1_card.webp?f1',
      'https://aicon.ngfiles.com/1/1_medium.webp?f1',
      'https://www.ungrounded.net/1/file.jpg',
    ]) {
      await dio.get(url);
      expect(
        adapter.requests.last.headers[HttpHeaders.cookieHeader],
        isNull,
        reason: url,
      );
      expect(
        adapter.requests.last.headers[HttpHeaders.authorizationHeader],
        isNull,
        reason: url,
      );
    }
    for (final String url in [
      'https://www.newgrounds.com/art/browse',
      'https://okamiarata.newgrounds.com/favorites/art',
    ]) {
      await dio.get(url);
      expect(
        adapter.requests.last.headers[HttpHeaders.cookieHeader],
        contains('session=abc'),
        reason: url,
      );
    }
  });

  test('§901 image cache sends no session to ngfiles', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio(
      BaseOptions(
        headers: {
          HttpHeaders.cookieHeader: 'session=abc; cf_clearance=xyz',
          HttpHeaders.authorizationHeader: 'Basic abc',
        },
      ),
    )..httpClientAdapter = adapter;
    final DioFileService service = DioFileService(dio);

    // §903: ngfiles media no longer rides this Dio at all
    // (direct dart:io path, like the games cover); the
    // headers it carries are the HAR/games shape with no
    // session material, and the adapter never sees it.
    final Map<String, String> sent = DioFileService.newgroundsMediaHeaders(
      'https://picon.ngfiles.com/1069000/flash_1069442_card.webp'
      '?f1797884339',
      headers: {'Referer': 'https://www.newgrounds.com/'},
    );
    expect(
      sent.keys.map((name) => name.toLowerCase()),
      isNot(contains(HttpHeaders.cookieHeader)),
    );
    expect(
      sent.keys.map((name) => name.toLowerCase()),
      isNot(contains(HttpHeaders.authorizationHeader)),
    );
    expect(sent['Referer'], 'https://www.newgrounds.com/');
    expect(adapter.requests, isEmpty);

    // A non-CDN URL through the same service is untouched.
    await service.get('https://www.newgrounds.com/art/browse');
    expect(
      adapter.requests.last.headers[HttpHeaders.cookieHeader],
      contains('session=abc'),
    );
  });
}

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromBytes(
      const [1, 2, 3],
      200,
      headers: {
        Headers.contentTypeHeader: ['image/webp'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
