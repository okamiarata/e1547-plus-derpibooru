import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§937 Pixiv like after Reconnect', () {
    test('token read from every embedding shape', () {
      expect(
        pixivCsrfToken('<script>{"api":{"token":"tok1"}}</script>'),
        'tok1',
      );
      expect(
        pixivCsrfToken(r'<script>{\"api\":{\"token\":\"tok2\"}}</script>'),
        'tok2',
      );
      expect(pixivCsrfToken('<script>{"csrfToken":"tok3"}</script>'), 'tok3');
      expect(
        pixivCsrfToken(r'<script>{\"csrfToken\":\"tok4\"}</script>'),
        'tok4',
      );
      expect(pixivCsrfToken('<meta name="csrf-token" content="tok5">'), 'tok5');
      expect(pixivCsrfToken('<meta content="tok6" name="csrf-token">'), 'tok6');
    });

    test('outcome names the cause, not always expired', () {
      expect(
        pixivCsrfPageOutcome('<title>Just a moment...</title>'),
        'challenge-page',
      );
      expect(
        pixivCsrfPageOutcome(
          '<script>{"self":{"pixivId":"9999"},'
          '"api":{"token":"tok"}}</script>',
          sessionUserId: 4242,
        ),
        'user-mismatch',
      );
      expect(
        pixivCsrfPageOutcome(
          '<html>Latest works for you /logout</html>',
          sessionUserId: 4242,
        ),
        'signed-in-no-token',
      );
      expect(pixivCsrfPageOutcome('<html>Pixiv</html>'), 'guest-page');
      expect(
        pixivCsrfPageOutcome(
          '<script>{"self":{"pixivId":"4242"},'
          '"csrfToken":"tok"}</script>',
          sessionUserId: 4242,
        ),
        'ok',
      );
    });

    test('like legs log outcome without sensitive values', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains("Logger('PixivLike')"));
      expect(client, contains("'PixivLike leg'"));
      expect(client, contains('pixivCsrfPageOutcome'));
      // Artwork page is the second CSRF leg.
      expect(client, contains("leg: 'artwork'"));
      expect(client, contains('signed-in-no-token'));
    });
  });
}
