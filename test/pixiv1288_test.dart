import 'dart:io';

import 'package:e1547/shared/data/pixiv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1288 Pixiv likes no registra PC', () {
    test('string envelope error:true is read, not success', () {
      expect(
        pixivAjaxEnvelope('{"error":true,"message":"nope"}')?['error'],
        true,
      );
      expect(
        pixivBookmarkWriteConfirmed(
          '{"error":true,"message":"nope"}',
          bookmark: true,
        ),
        isFalse,
      );
    });

    test('add counts only confirmed envelope with bookmark id', () {
      expect(
        pixivBookmarkWriteConfirmed(
          '{"error":false,"body":{"last_bookmark_id":"42"}}',
          bookmark: true,
        ),
        isTrue,
      );
      expect(
        pixivBookmarkWriteConfirmed({
          'error': false,
          'body': {'last_bookmark_id': 42},
        }, bookmark: true),
        isTrue,
      );
      // Unconfirmed 200 shapes: no envelope, login HTML,
      // error:false without the new id.
      expect(pixivBookmarkWriteConfirmed(null, bookmark: true), isFalse);
      expect(
        pixivBookmarkWriteConfirmed('<html>login</html>', bookmark: true),
        isFalse,
      );
      expect(
        pixivBookmarkWriteConfirmed('{"error":false}', bookmark: true),
        isFalse,
      );
    });

    test('delete counts confirmed error:false only', () {
      expect(
        pixivBookmarkWriteConfirmed('{"error":false}', bookmark: false),
        isTrue,
      );
      expect(
        pixivBookmarkWriteConfirmed('{"error":true}', bookmark: false),
        isFalse,
      );
    });

    test('hidden poster reads api.token embedding, Dio confirms', () {
      final String web = File(
        'lib/post/data/furaffinity_web.dart',
      ).readAsStringSync();
      final int start = web.indexOf('const csrfOf');
      final String csrf = web.substring(
        start,
        web.indexOf('const challenged', start),
      );
      expect(csrf, contains(r'"api"'));
      expect(csrf, contains('csrfToken'));
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains('pixivBookmarkWriteConfirmed('));
      expect(client, contains('pixivAjaxEnvelope(data)'));
      // §1278 session-only seed stays.
      expect(client, contains('pixivHiddenSeedAttempts('));
    });
  });
}
