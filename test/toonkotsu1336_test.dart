import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final String client = File('lib/post/data/client.dart').readAsStringSync();
  final String pool = File('lib/pool/data/client.dart').readAsStringSync();

  test('§1336 Dio wall remembered statically per route', () {
    for (final String source in [client, pool]) {
      expect(source, contains('static final Map<String, DateTime> '
          '_toonkotsuDioWalledAt'));
      expect(source, contains("if (dioWalled) throw const "
          '_ToonkotsuDioWalled();'));
      expect(source, contains("_toonkotsuDioWalledAt['\$rsc:\$path'] = "
          'DateTime.now();'));
      // A Dio success forgets the wall.
      expect(source, contains("_toonkotsuDioWalledAt.remove('\$rsc:\$path')"));
    }
  });

  test('§1336 hidden ok log names dioStatus, not status', () {
    expect(client, contains("'dioStatus': retryStatus"));
  });
}
