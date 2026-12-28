import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1139 Pixiv like bot check PC', () {
    test('hidden ajax only confirms on error:false', () {
      expect(
        pixivBookmarkAjaxOk(
          '{"error":false,"body":{"last_bookmark_id":"42"}}',
        ),
        isTrue,
      );
      expect(pixivBookmarkAjaxOk('{"error":true,"message":"x"}'), isFalse);
      expect(pixivBookmarkAjaxOk('<html>challenge</html>'), isFalse);
      expect(
        pixivBookmarkIdFromAjax(
          '{"error":false,"body":{"last_bookmark_id":"42"}}',
        ),
        42,
      );
      expect(pixivBookmarkIdFromAjax('nope'), isNull);
    });

    test('like retries hidden and names saved session', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      final int start = client.indexOf('_pixivSetBookmark(');
      final String like = client.substring(start);
      expect(like, contains('_pixivBookmarkHidden'));
      expect(like, contains('csrfTokenFromPage: true'));
      expect(like, contains('pixivChallengeWithSessionHelp'));
      expect(like, isNot(contains('pixivChallengeHelp,')));
    });
  });
}
