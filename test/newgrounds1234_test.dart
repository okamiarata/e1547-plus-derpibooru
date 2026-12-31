import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1234 (Okami 2026-12-30 16:18 CST): Newgrounds
/// follow refused HTTP 404 on PC, build §1190–§1221.
/// The first /favorites/users/<id>/follow match in a
/// profile page can be a template/other user; POSTing
/// that id is a 404. HAR §1201 already served, not
/// re-asked.
void main() {
  setUpAll(initializeTestApp);

  const String pageUrl = 'https://quest101.newgrounds.com/';

  test('artist button wins over earlier template/other ids', () {
    final form = newgroundsFollowFormFromPageHtml('''
<html><head><meta name="csrf-token" content="tok1234"></head><body>
<script>var tpl = "/favorites/users/0/follow";
var other = "/favorites/users/111/follow";</script>
<button class="fave-btn" data-url="/favorites/users/4242/follow">Follow</button>
</body></html>''', pageUrl: pageUrl);
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/users/4242/follow',
    );
    expect(form?.alreadyFollowing, isFalse);
  });

  test('several unshaped ids yield no form, never a guess', () {
    expect(
      newgroundsFollowFormFromPageHtml('''
<script>var a="/favorites/users/111/follow";
var b="/favorites/users/222/follow";</script>''', pageUrl: pageUrl),
      isNull,
    );
  });

  test('lone distinct id still resolves', () {
    final form = newgroundsFollowFormFromPageHtml(
      '<script>var a="/favorites/users/4242/follow";</script>',
      pageUrl: pageUrl,
    );
    expect(
      form?.action,
      'https://www.newgrounds.com/favorites/users/4242/follow',
    );
  });

  test('write uses HAR headers and 404 saved-cookie retry', () {
    final String client = File(
      'lib/user/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('http-404-retry-saved'));
    expect(client, contains('application/json, text/javascript'));
    expect(client, contains('Uri.parse(form.action).origin'));
  });
}
