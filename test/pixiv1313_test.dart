import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1313 Pixiv like SyntaxError regex PC', () {
    test('hidden csrf script escaped-quote regex is valid JS', () {
      final String web = File(
        'lib/post/data/furaffinity_web.dart',
      ).readAsStringSync();
      final int start = web.indexOf('const csrfOf');
      final String csrf = web.substring(
        start,
        web.indexOf('const challenged', start),
      );
      // §1313 (Okami 2026-12-31 15:13 CST log): the
      // §1288 escaped-quote capture carried two
      // backslashes in Dart source; Dart ate a pair
      // and WebKit got [^"\] — SyntaxError
      // unterminated regex, both seed attempts died
      // in ~120 ms and the like never posted. The
      // source must carry the four-backslash shape
      // (rendered JS verified in node: plain,
      // escaped, csrfToken and meta all match).
      final String bs = String.fromCharCode(92);
      expect(csrf, contains('${bs * 4}"api${bs * 4}"'));
      expect(csrf, contains('([^$bs"${bs * 4}]+)'));
      expect(csrf, isNot(contains('([^$bs"${bs * 2}]+)')));
      // Plain embedding and fallbacks stay.
      expect(csrf, contains('"api"'));
      expect(csrf, contains('csrfToken'));
      expect(csrf, contains('csrf-token'));
    });

    test('tumblr sister escaped csrf regex same shape', () {
      final String tumblr = File(
        'lib/post/data/tumblr.dart',
      ).readAsStringSync();
      // Both hidden legs (like + feed) swept.
      final String bs = String.fromCharCode(92);
      expect(
        '${bs * 4}"csrfToken${bs * 4}"'.allMatches(tumblr).length,
        greaterThanOrEqualTo(2),
      );
    });
  });
}
