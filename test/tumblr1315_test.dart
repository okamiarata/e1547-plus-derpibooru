import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1315 OAuth Bearer only on api.tumblr.com', () {
    expect(tumblrOAuthBearerAllowed('api.tumblr.com'), isTrue);
    expect(tumblrOAuthBearerAllowed('API.TUMBLR.COM'), isTrue);
    expect(tumblrOAuthBearerAllowed('www.tumblr.com'), isFalse);
    expect(tumblrOAuthBearerAllowed('tumblr.com'), isFalse);
    expect(tumblrOAuthBearerAllowed('someblog.tumblr.com'), isFalse);
    expect(tumblrOAuthBearerAllowed('64.media.tumblr.com'), isFalse);
    expect(tumblrOAuthBearerAllowed('example.com'), isFalse);
  });

  test('§1315 website cookie stays home on the official API', () {
    expect(tumblrSessionCookieAllowed('api.tumblr.com'), isFalse);
    expect(tumblrSessionCookieAllowed('www.tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('someblog.tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('64.media.tumblr.com'), isFalse);
  });

  test('§1315 interceptor keeps Bearer on the API host alone', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    final int start = dio.indexOf('§1315: the explicit');
    expect(start, greaterThanOrEqualTo(0));
    final String block = dio.substring(start, start + 1200);
    expect(block, contains('tumblrOAuthBearerAllowed(options.uri.host)'));
    expect(block, contains('tumblrSessionCookieAllowed(options.uri.host)'));
    // The unconditional strip that 401'd §1304 is gone.
    expect(
      block.indexOf('tumblrOAuthBearerAllowed'),
      lessThan(block.indexOf('remove(HttpHeaders.authorizationHeader)')),
    );
  });
}
