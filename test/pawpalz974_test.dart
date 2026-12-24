import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §974 (Okami 2026-12-24 14:51 CST): PawPalz feed
/// served no readable posts with the saved session.
/// HAR shape: long x-xsrf-token + JS x-date.
void main() {
  test('§974 x-date is JS Date shape, headers browser-like', () {
    final Map<String, String> headers = pawpalzApiHeaders({
      'Cookie': 'XSRF-TOKEN=tok123',
    }, now: DateTime(2026, 12, 24, 14, 51));
    expect(headers['x-xsrf-token'], 'tok123');
    expect(headers['x-date'], startsWith('Thu Dec 24 2026 14:51:00 GMT'));
    expect(headers['Accept'], 'application/json, text/plain, */*');
  });

  test('§974 xsrf token read from saved Web Storage session', () {
    final String stored = jsonEncode({
      'xsrf-token': 'a' * 340,
      'theme': 'dark',
    });
    expect(
      pawpalzXsrfTokenFromHeaders({'x-fluffyhoof-web-storage-session': stored}),
      'a' * 340,
    );
    // Capture keeps an xsrf session token on manual save.
    final Map<String, String> entries = customHostWebStorageSessionEntries({
      'xsrf-token': 'b' * 340,
    });
    expect(entries['xsrf-token'], 'b' * 340);
    expect(customHostCaptureProbeScript, contains('xsrf'));
    expect(
      customHostCaptureProbeScript,
      isNot(contains('blocked = /(csrf|xsrf')),
    );
  });

  test('§974 feed json still parses to cards', () {
    final List<Post> posts = pawpalzPostsFromFeedJson([
      {
        'id': 1,
        'like_type_id': 'photo',
        'like_item_id': 9,
        'status': 'hola',
        'user': {'id': 2, 'user_name': 'someone'},
        'embed_object': {
          'image': {'origin': 'https://www.pawpalz.us/storage/a.jpg'},
        },
      },
    ]);
    expect(posts.single.preview, contains('a.jpg'));
    expect(posts.single.uploaderName, 'someone');
  });
}
