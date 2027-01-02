import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1407 hidden seed last twins win like Dio', () {
    final attempts = nhentaiFavoritesSeedAttempts({
      'cookie':
          'age_verified=old; access_token=stale-opaque; '
          'refresh_token=stale-refresh; age_verified=new; '
          'access_token=fresh-opaque; refresh_token=fresh-refresh',
    });
    expect(attempts.first['access_token'], 'fresh-opaque');
    expect(attempts.first['refresh_token'], 'fresh-refresh');
    expect(attempts.first['age_verified'], 'new');
  });

  test('§1407 JWT access twin still preferred in seed', () {
    final attempts = nhentaiFavoritesSeedAttempts({
      'cookie': 'access_token=aaa.bbb.ccc; access_token=later-opaque',
    });
    expect(attempts.first['access_token'], 'aaa.bbb.ccc');
  });
}
