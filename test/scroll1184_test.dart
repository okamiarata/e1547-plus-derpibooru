import 'dart:io';

import 'package:e1547/shared/data/hosts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1184 sign-in scroll unlock', () {
    test('script unlocks clipped containers, spares scrolling pages', () {
      expect(captureScrollUnlockScript, contains("'page-scrolls'"));
      expect(captureScrollUnlockScript, contains('overflow-y'));
      expect(captureScrollUnlockScript, contains('clientHeight < 200'));
      expect(captureScrollUnlockScript, contains('scrollHeight'));
    });

    test('wired into every capture poll beside the adblock', () {
      for (final String path in [
        'lib/identity/widget/desktop_session.dart',
        'lib/account/widget/cookie.dart',
        'lib/studio/widget/streaming_sources.dart',
      ]) {
        final String source = File(path).readAsStringSync();
        expect(source, contains('captureScrollUnlockScript'), reason: path);
        expect(source, contains('captureAdblockScript'), reason: path);
      }
      // Streaming desktop + mobile are two polls.
      final String streaming = File(
        'lib/studio/widget/streaming_sources.dart',
      ).readAsStringSync();
      expect('captureScrollUnlockScript'.allMatches(streaming), hasLength(2));
    });
  });
}
