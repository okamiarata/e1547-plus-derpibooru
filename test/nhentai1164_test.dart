import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1164 seed cookies keep first duplicate pair', () {
    expect(
      hiddenSeedCookies({
        'cookie': 'sessionid=new; csrftoken=a; sessionid=old; csrftoken=b',
      }),
      {'sessionid': 'new', 'csrftoken': 'a'},
    );
  });

  test('§1164 cookie names log presence, never values', () {
    expect(
      nhentaiCookieNames('sessionid=x; csrftoken=y; sessionid=z'),
      'sessionid,csrftoken',
    );
    expect(nhentaiCookieNames(null), '');
  });

  test('§1164 hidden script scans JWT under any key', () {
    final String script = nhentaiFavoriteHiddenScript(
      galleryId: 710405,
      favorite: true,
    );
    expect(script, contains('const tokenKey'));
    expect(script, isNot(contains('continue;\n              const value')));
    expect(script, contains('/api/v2/galleries/710405/favorite'));
  });
}
