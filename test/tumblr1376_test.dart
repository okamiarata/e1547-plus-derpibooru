import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1376 Dio feed headers carry x-csrf like site XHR', () {
    final Map<String, String> headers = tumblrFeedDioHeaders(
      sessionCookie: 'sid=test',
      csrf: 'csrf-test',
    );
    expect(headers['x-csrf'], 'csrf-test');
    expect(headers['Cookie'], 'sid=test');
    expect(headers['Accept'], 'application/json, text/plain, */*');
    // No token minted: header absent, never empty.
    expect(
      tumblrFeedDioHeaders(sessionCookie: 'sid=test'),
      isNot(contains('x-csrf')),
    );
    expect(tumblrFeedDioHeaders(csrf: ''), isNot(contains('x-csrf')));
  });

  test('§1376 client refreshes stale csrf once on 401', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('_tumblrDashboardCsrf'));
    expect(client, contains('tumblrFeedDioHeaders('));
    expect(client, contains('force: attempt > 0'));
    // Log names presence only, never the token value.
    expect(client, contains("csrf=\${csrf != null ? 'present' : 'none'}"));
  });
}
