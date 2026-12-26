import 'dart:io';

import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1029 session cookie read with any capitalization', () {
    expect(tumblrSessionCookie({'Cookie': 'a=1'}), 'a=1');
    expect(tumblrSessionCookie({'cookie': 'a=1'}), 'a=1');
    expect(tumblrSessionCookie({'COOKIE': 'a=1'}), 'a=1');
    expect(tumblrSessionCookie({'Cookie': '  '}), isNull);
    expect(tumblrSessionCookie(null), isNull);
  });

  test('§1029 cookie scoped to tumblr, never media CDN', () {
    expect(tumblrSessionCookieAllowed('www.tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('someblog.tumblr.com'), isTrue);
    expect(tumblrSessionCookieAllowed('64.media.tumblr.com'), isFalse);
    expect(tumblrSessionCookieAllowed('media.tumblr.com'), isFalse);
    expect(tumblrSessionCookieAllowed('example.com'), isFalse);
  });

  test('§1029 tumblr rides dart:io, cookie explicit in feed/like', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('isTumblrHost(identity.host)) {'));
    expect(dio, contains('tumblrSessionCookieAllowed(options.uri.host)'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      'tumblrSessionCookie(identity.headers)'.allMatches(client).length,
      greaterThanOrEqualTo(2),
    );
    expect(client, contains('TumblrFeed leg='));
  });
}
