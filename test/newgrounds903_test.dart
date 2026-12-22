import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/files/files.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §903 (Okami 2026-12-22 00:17 CST, probando §901):
/// «Newgrounds sigue igual». Scoping the session cookie
/// off ngfiles (§901) did not move the device verdict:
/// art/movie/music tiles still warn, games still paint.
/// The CDN serves every thumb guest in every header shape
/// (verified live from the VM: bare, Referer, browser /
/// app / Dart UA, fake Cookie — all 200 image/webp), so
/// the remaining difference is the transport path: games
/// paint direct (Image.network, dart:io, media headers
/// only), the rest through the image cache on the
/// identity Dio. Newgrounds media now rides the direct
/// dart:io path behind the same cache, and a failed
/// tile's cache eviction is awaited before retrying so a
/// poisoned file cannot burn every attempt.
void main() {
  setUpAll(initializeTestApp);

  test('§903 ngfiles/ungrounded media takes the direct path', () {
    for (final String url in [
      'https://art.ngfiles.com/thumbnails/5750000/'
          '5750553_full.webp?f1797893676',
      'https://picon.ngfiles.com/1069000/'
          'flash_1069442_card.webp?f1797884339',
      'https://aicon.ngfiles.com/1660/1660639_medium.webp',
      'https://uimg.ngfiles.com/icons/1/1_large.webp',
      'https://www.ungrounded.net/1/file.jpg',
    ]) {
      expect(DioFileService.isNewgroundsMediaUrl(url), isTrue, reason: url);
    }
    for (final String url in [
      'https://www.newgrounds.com/art/view/a/b',
      'https://static1.e621.net/data/ab/cd.jpg',
      'https://example.com/ngfiles.com/x.webp',
    ]) {
      expect(DioFileService.isNewgroundsMediaUrl(url), isFalse, reason: url);
    }
  });

  test('§903 direct headers are the HAR/games shape, no session', () {
    final Map<String, String> headers = DioFileService.newgroundsMediaHeaders(
      'https://art.ngfiles.com/thumbnails/5750000/'
      '5750553_full.webp?f1797893676',
      headers: const {
        'Cookie': 'session=secret',
        'Authorization': 'Bearer secret',
        'Referer': 'https://www.newgrounds.com/',
      },
    );
    expect(headers['Referer'], 'https://www.newgrounds.com/');
    expect(headers['User-Agent'], contains('Mozilla/5.0'));
    expect(headers[HttpHeaders.acceptHeader], contains('image/webp'));
    expect(
      headers.keys.map((name) => name.toLowerCase()),
      isNot(contains(HttpHeaders.cookieHeader)),
    );
    expect(
      headers.keys.map((name) => name.toLowerCase()),
      isNot(contains(HttpHeaders.authorizationHeader)),
    );
  });

  test('§903 direct download serves a real thumb guest', () async {
    // Live guest check against the HAR art thumb: the
    // direct transport must answer the webp itself, not
    // a challenge page. Skipped only if the VM network
    // cannot reach ngfiles at all.
    final DioFileService service = DioFileService(Dio());
    try {
      final response = await service.get(
        'https://art.ngfiles.com/thumbnails/5750000/'
        '5750553_full.webp?f1797893676',
      );
      expect(response.statusCode, 200);
      expect(response.fileExtension, '.webp');
      final List<int> bytes = await response.content.fold<List<int>>(
        <int>[],
        (all, chunk) => all..addAll(chunk),
      );
      expect(bytes.length, greaterThan(1000));
      // RIFF....WEBP magic: a real image, not HTML.
      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP');
    } on SocketException {
      markTestSkipped('ngfiles unreachable from the VM');
    }
  });
}
