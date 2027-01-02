import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1433 Tumblr heart renders (account like wired)', () {
    expect(supportsPostFavorite('https://www.tumblr.com'), isTrue);
    expect(supportsPostFavorite('https://skunkes.tumblr.com'), isTrue);
    // Read-only sisters stay heartless.
    expect(supportsPostFavorite('https://hanime.tv'), isFalse);
    expect(supportsPostFavorite('https://mangadex.org'), isFalse);
  });

  test('§1433 tile bubble session = OAuth or website', () {
    final String likes = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    expect(likes, contains('hasTumblrOAuth(headers)'));
    expect(likes, contains('hasCustomHostSession(headers)'));
    expect(likes, contains('§1433'));
  });
}
