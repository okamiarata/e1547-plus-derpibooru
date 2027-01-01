import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1352 opaque access_token rides cookie-only, no Bearer', () {
    const cookie = 'access_token=opaquevalue; refresh_token=r; age_verified=1';
    expect(nhentaiTokenState(cookie), 'unknown-1-len11');
    expect(nhentaiBearerToken(cookie), isNull);
    final favorites = nhentaiFavoritesOptions(cookie);
    expect(favorites?.headers?.containsKey('Authorization'), isFalse);
    expect(favorites?.headers?['Cookie'], contains('access_token='));
    final like = nhentaiFavoriteOptions(cookie, galleryId: 1);
    expect(like?.headers?.containsKey('Authorization'), isFalse);
    expect(like?.headers?['Cookie'], contains('access_token='));
  });

  test('§1352 JWT-shaped access_token still rides as Bearer', () {
    const cookie = 'access_token=aaa.bbb.ccc; age_verified=1';
    expect(nhentaiBearerToken(cookie), 'aaa.bbb.ccc');
    expect(
      nhentaiFavoritesOptions(cookie)?.headers?['Authorization'],
      'Bearer aaa.bbb.ccc',
    );
    expect(
      nhentaiFavoriteOptions(cookie, galleryId: 1)?.headers?['Authorization'],
      'Bearer aaa.bbb.ccc',
    );
  });

  test('§1352 hidden scripts Bearer-candidate only JWT cookie twin', () {
    final favorites = nhentaiFavoritesHiddenScript(page: 1);
    final like = nhentaiFavoriteHiddenScript(galleryId: 1, favorite: true);
    for (final script in [favorites, like]) {
      expect(script, contains("cookieValue.split('.').length === 3"));
      expect(script, contains('credentials'));
      expect(script, isNot(contains('token: token')));
    }
  });
}
