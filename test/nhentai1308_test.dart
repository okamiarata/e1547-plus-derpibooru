import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1308 access_token cookie parsed, first pair wins', () {
    expect(
      nhentaiAccessToken(
        'age_verified=1; access_token=aaa.bbb.ccc; '
        'refresh_token=r; access_token=jwt-old',
      ),
      'aaa.bbb.ccc',
    );
    expect(nhentaiAccessToken('sessionid=abc'), isNull);
    expect(nhentaiAccessToken(null), isNull);
  });

  test('§1308 Dio account options carry Bearer + cookie', () {
    final options = nhentaiFavoritesOptions(
      'access_token=aaa.bbb.ccc; cf_clearance=x',
    );
    expect(options?.headers?['Authorization'], 'Bearer aaa.bbb.ccc');
    expect(options?.headers?['Cookie'], contains('access_token=aaa.bbb.ccc'));
    final legacy = nhentaiFavoritesOptions('sessionid=abc; csrftoken=t');
    expect(legacy?.headers?.containsKey('Authorization'), isFalse);
    expect(legacy?.headers?['x-csrftoken'], 't');
  });

  test('§1308 hidden script cookie candidate + like seed attempts', () {
    final script = nhentaiFavoriteHiddenScript(galleryId: 1, favorite: true);
    expect(script, contains("startsWith('access_token=')"));
    expect(script, isNot(contains('token: token')));
    final source = File('lib/post/data/nhentai.dart').readAsStringSync();
    expect(
      'nhentaiFavoritesSeedAttempts('.allMatches(source).length,
      greaterThanOrEqualTo(2),
    );
    expect(source, contains('attempts=\${attempts.length} seeded='));
  });
}
