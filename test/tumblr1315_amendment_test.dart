import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1315 enmienda log 15:26: mismo 401 repetido, Bearer api solo', () {
    // Okami 2026-12-31 15:26 CST PC log repeats the 15:25
    // pattern exactly: OAuth dashboard 401 attempt=0 and
    // attempt=1 (after refresh), website timeline 401.
    // The refresh leg itself posts to the official API
    // host, so Bearer <redacted> be allowed there and
    // nowhere else; the website cookie stays off it.
    expect(tumblrOAuthBearerAllowed('api.tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('api.tumblr.com'), isFalse);
    expect(tumblrOAuthBearerAllowed('www.tumblr.com'), isFalse);
    expect(tumblrSessionCookieAllowed('www.tumblr.com'), isTrue);
  });

  test('§1315 enmienda: token/user-info/like usan el host oficial', () {
    final String oauth = File(
      'lib/shared/data/tumblr_oauth.dart',
    ).readAsStringSync();
    expect(oauth, contains('https://api.tumblr.com/v2/oauth2/token'));
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    // §1326: offset route or `_links.next` cursor, both
    // on the official host.
    expect(client, contains('https://api.tumblr.com/v2/\${api!.path}'));
    expect(client, contains('https://api.tumblr.com/v2/user/'));
  });
}
