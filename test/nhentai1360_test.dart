import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1360 PC log shape: opaque token cookie-only both legs', () {
    const cookie =
        'age_verified=1; refresh_token=opaque; '
        'access_token=opaque; cf_clearance=opaque';
    expect(nhentaiTokenState(cookie), 'unknown-1-len6');
    expect(nhentaiBearerToken(cookie), isNull);
    expect(
      nhentaiFavoritesOptions(cookie)?.headers?.containsKey('Authorization'),
      isFalse,
    );
    expect(
      nhentaiFavoriteOptions(cookie, galleryId: 711274)?.headers
          ?.containsKey('Authorization'),
      isFalse,
    );
  });

  test('§1360 hidden scripts: JWT-only candidates, signed, retry', () {
    final favorites = nhentaiFavoritesHiddenScript(page: 1);
    final like = nhentaiFavoriteHiddenScript(galleryId: 711274, favorite: true);
    for (final script in [favorites, like]) {
      // Plain storage values no longer ride as Bearer.
      expect(script, isNot(contains('? [value] : null')));
      expect(script, contains('signed: signed'));
      expect(script, contains('candidates: candidateCount'));
      expect(script, contains('accessCookie() !== before'));
      expect(script, contains("cookieValue.split('.').length === 3"));
    }
  });
}
