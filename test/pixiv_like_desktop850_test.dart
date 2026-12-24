import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§850 Pixiv like: signed-in CSRF page, XHR shape, real error', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final String user = File('lib/user/data/client.dart').readAsStringSync();
    final String likes = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    // CSRF page never guest-fallback (bookmark + follow).
    expect(client, contains("'pixivNoGuestFallback': true"));
    expect(user, contains("'pixivNoGuestFallback': true"));
    // Token page must name this session's user.
    expect(client, contains('pixivCsrfPageOutcome')); // §937
    // Site XHR shape on bookmark writes.
    expect(client, contains("'\$pixivBaseUrl/artworks/\$illustId'"));
    expect(client, contains("'Origin': pixivBaseUrl"));
    // The real Pixiv error reaches the snackbar, not the
    // generic «Failed to add Post #… to favorites».
    expect(likes, contains('isPixivHost(client.identity.host)'));
    expect(likes, contains('PixivException(:final message)'));
  });
}
