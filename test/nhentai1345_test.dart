import 'package:flutter_test/flutter_test.dart';
import 'package:e1547/post/data/nhentai.dart';
import 'package:e1547/shared/shared.dart';

void main() {
  test('§1345 seed merges cookie-cased jars, later wins, unquotes', () {
    final jar = hiddenSeedCookies({
      'Cookie': 'access_token="stale"; age_verified=1',
      'cookie': 'access_token=fresh; refresh_token=r',
    });
    expect(jar['access_token'], 'fresh');
    expect(jar['age_verified'], '1');
    expect(jar['refresh_token'], 'r');
  });
  test('§1345 access token prefers JWT twin, normalized', () {
    const jwt = 'aaa.bbb.ccc';
    expect(
      nhentaiAccessToken('access_token=opaque; access_token="$jwt"'),
      jwt,
    );
    expect(nhentaiAccessToken('access_token=aaa%2Ebbb%2Eccc'), jwt);
    expect(
      nhentaiDedupeCookie('access_token=opaque; access_token=$jwt'),
      'access_token=$jwt',
    );
  });
  test('§1345 token state names unknown shape', () {
    expect(nhentaiTokenState('access_token=opaque'), 'unknown-1');
    expect(nhentaiTokenState(null), 'absent');
  });
}
