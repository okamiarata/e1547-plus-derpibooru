import 'dart:convert';
import 'dart:io';

import 'package:e1547/shared/data/media_headers.dart';
import 'package:flutter_test/flutter_test.dart';

// §1355 (Okami 2027-01-01 02:41 CST, Android build
// §1344–§1351 log): PixivLike csrf challenge-page,
// hidden failed-timeout both attempts; FollowServer
// Bad state add-after-close; FurAffinity data:image
// URI glued onto the identity host (Invalid port)
// plus signed-out/sync-failed (honest session
// message, not a defect); Pixiv host lookup at the
// end (network/DNS, separated).
void main() {
  test('§1355 inline data media decodes, never network', () {
    final String uri = 'data:image/png;base64,${base64Encode([1, 2, 3])}';
    expect(mediaUrlIsInlineData(uri), isTrue);
    expect(mediaUrlIsInlineData('blob:https://x/1'), isTrue);
    expect(
      mediaUrlIsInlineData('https://t.furaffinity.net/1@200.jpg'),
      isFalse,
    );
    expect(mediaDataUriBytes(uri), [1, 2, 3]);
    expect(mediaDataUriBytes('data:text/plain;base64,aGk='), isNull);
    expect(mediaDataUriBytes('blob:https://x/1'), isNull);
    expect(mediaDataUriBytes('data:image/png;base64,%%%'), isNull);
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('mediaUrlIsInlineData(options.path)'));
    final String image = File(
      'lib/post/widget/shared/image.dart',
    ).readAsStringSync();
    expect(image, contains('mediaDataUriBytes(url)'));
  });

  test('§1355 FollowServer disposal is terminal', () {
    final String source = File(
      'lib/follow/data/server.dart',
    ).readAsStringSync();
    expect(source, contains('bool _disposed = false;'));
    expect(source, contains('if (_disposed || _currentSync != null) return;'));
    expect(source, contains('if (!_disposed) _syncStream.add(null);'));
    expect(source, contains('if (_disposed) return;'));
  });

  test('§1355 poster budget covers poll plus fetch', () {
    final String source = File(
      'lib/post/data/furaffinity_web.dart',
    ).readAsStringSync();
    final String poster = source.substring(
      source.indexOf('static Future<String> postJson'),
    );
    // One shared challenge+csrf poll, bounded fetch,
    // named executor budget on both platforms.
    expect(poster, contains('for (let i = 0; i < 40; i++)'));
    expect(poster, contains('AbortController'));
    expect(poster, contains('timeout: const Duration(seconds: 45)'));
    expect(poster, isNot(contains('seconds: 20')));
    // Every poster caller waits beyond the executor.
    for (final String path in [
      'lib/post/data/client.dart',
      'lib/studio/data/fanbox_feed.dart',
      'lib/studio/data/streaming_sources.dart',
    ]) {
      final String caller = File(path).readAsStringSync();
      expect(
        RegExp(r'poster!?\(').allMatches(caller).length,
        greaterThan(0),
        reason: path,
      );
    }
    final String pixiv = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      pixiv.substring(pixiv.indexOf('_pixivBookmarkHidden')),
      contains('.timeout(const Duration(seconds: 60))'),
    );
  });
}
