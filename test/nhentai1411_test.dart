import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1411 HAR account legs send no x-csrftoken', () {
    const cookie =
        'age_verified=1; access_token=opaque-token-value; '
        'refresh_token=refresh-value; csrftoken=stale';
    expect(
      nhentaiFavoritesOptions(cookie)?.headers,
      isNot(contains('x-csrftoken')),
    );
    expect(
      nhentaiFavoriteOptions(cookie, galleryId: 1)?.headers,
      isNot(contains('x-csrftoken')),
    );
    final script = nhentaiFavoriteHiddenScript(galleryId: 1, favorite: true);
    expect(script, isNot(contains("headers['x-csrftoken']")));
    expect(script, contains('/user/favorites'));
  });

  test('§1411 login SPA on /login lights only with token+signed', () {
    const signed =
        'Popular Favorites https://nhentai.net/user/favorites '
        'https://nhentai.net/logout/';
    expect(
      customHostCaptureSessionReady(
        cookies: const {'access_token': 'opaque-token-value-123456'},
        pageHtml: signed,
        pageUrl: 'https://nhentai.net/login',
        host: 'nhentai.net',
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'access_token': 'opaque-token-value-123456'},
        pageHtml: 'Sign in Register <input type="password"> $signed',
        pageUrl: 'https://nhentai.net/login',
        host: 'nhentai.net',
      ),
      isFalse,
    );
  });

  test('§1411 detail include favorite and desktop parent seed', () {
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(
      source,
      contains("'include': 'related,suggestions,comments,favorite'"),
    );
    final desktop = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(desktop, contains("host == 'nhentai.net'"));
    expect(desktop, contains("'.nhentai.net'"));
  });
}
