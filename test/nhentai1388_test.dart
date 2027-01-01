import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1388 last opaque twin wins, cookie-only, len named', () {
    final String stale = 'a' * 43;
    final String fresh = 'b' * 43;
    final String cookie =
        'age_verified=1; access_token=$stale; refresh_token=old; '
        'access_token=$fresh; refresh_token=new';
    expect(nhentaiAccessToken(cookie), fresh);
    expect(nhentaiTokenState(cookie), 'unknown-1-len43');
    expect(nhentaiBearerToken(cookie), isNull);
    final String deduped = nhentaiDedupeCookie(cookie);
    expect(deduped, contains('access_token=$fresh'));
    expect(deduped, isNot(contains(stale)));
    expect(deduped, contains('refresh_token=new'));
    expect(deduped, isNot(contains('refresh_token=old')));
    final favorites = nhentaiFavoritesOptions(cookie);
    expect(favorites?.headers?.containsKey('Authorization'), isFalse);
    expect(favorites?.headers?['Cookie'], contains('access_token=$fresh'));
  });

  test('§1388 JWT twin still preferred over later opaque', () {
    const String cookie = 'access_token=aaa.bbb.ccc; access_token=opaque';
    expect(nhentaiBearerToken(cookie), 'aaa.bbb.ccc');
  });

  test('§1388 hidden scripts poll token rotation, refreshed flag', () {
    final String favorites = nhentaiFavoritesHiddenScript(page: 1);
    final String like = nhentaiFavoriteHiddenScript(
      galleryId: 1,
      favorite: true,
    );
    for (final String script in [favorites, like]) {
      expect(script, contains('accessCookie() !== before'));
      expect(script, contains('refreshed = true'));
      expect(script, contains('refreshed: refreshed'));
      expect(script, isNot(contains('setTimeout(r, 2500)')));
      // No invented refresh route.
      expect(script, isNot(contains('/auth/')));
      expect(script, isNot(contains('refresh_token=')));
    }
  });
}
