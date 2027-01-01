import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1361 reconnected PC: opaque len named, cookie-only', () {
    const cookie =
        'age_verified=1; refresh_token=r; access_token=opaque123; '
        'cf_clearance=c';
    expect(nhentaiTokenState(cookie), 'unknown-1-len9');
    expect(nhentaiBearerToken(cookie), isNull);
    expect(
      nhentaiFavoritesOptions(cookie)?.headers?.containsKey('Authorization'),
      isFalse,
    );
  });
}
