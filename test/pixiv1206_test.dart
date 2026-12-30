import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1206 Pixiv like bot check PC', () {
    test('poster seeds web storage like other hidden runners', () {
      final String doc = File(
        'lib/shared/data/website_document.dart',
      ).readAsStringSync();
      final int start = doc.indexOf('typedef WebsiteJsonPoster');
      final String poster = doc.substring(start, doc.indexOf('WebsiteJsonPoster?', start));
      expect(poster, contains('seedWebStorage'));

      final String exec = File(
        'lib/post/data/furaffinity_web.dart',
      ).readAsStringSync();
      final int post = exec.indexOf('static Future<String> postJson');
      final String body = exec.substring(post);
      // Both desktop and mobile legs seed storage.
      expect('seedWebStorage: seedWebStorage'.allMatches(body).length, 2);
      // Write twin polls past the challenge like fetchJson,
      // and waits bounded for the CSRF token.
      expect(body, contains('challenged()'));
      expect(body, contains('csrfOf()'));
    });

    test('pixiv hidden like seeds storage and logs counts', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      final int start = client.indexOf('_pixivBookmarkHidden(');
      final String like = client.substring(
        start,
        client.indexOf('_pixivSetBookmarkDio(', start),
      );
      expect(like, contains('seedWebStorage: storage'));
      expect(like, contains("'seeded': seed.length"));
      expect(like, contains("'storage': storage.length"));
      expect(like, contains('hiddenSessionFailureOutcome(e)'));
    });

    test('fanbox sibling poster seeds storage too', () {
      final String fanbox = File(
        'lib/studio/data/fanbox_feed.dart',
      ).readAsStringSync();
      expect(
        fanbox,
        contains('seedWebStorage: customHostWebStorageRawEntries(headers)'),
      );
    });
  });
}
