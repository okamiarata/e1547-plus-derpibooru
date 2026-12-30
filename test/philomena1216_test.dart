import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1216 seed drops stale anonymous session beside remember-me', () {
    final seed = philomenaWriteSeedCookies({
      '_philomena_key': 'anon',
      'user_remember_me': 'remember',
      'cf_clearance': 'clear',
    });
    expect(seed.containsKey('_philomena_key'), isFalse);
    expect(seed['user_remember_me'], 'remember');
    expect(seed['cf_clearance'], 'clear');
  });

  test('§1216 seed keeps session cookie without remember-me', () {
    final seed = philomenaWriteSeedCookies({'_philomena_key': 'signed'});
    expect(seed['_philomena_key'], 'signed');
  });

  test('§1216 write script waits signed-in, guest honest, retry fresh csrf',
      () {
    final script = philomenaWriteScript(
      path: '/images/1/fave',
      method: 'POST',
      channelName: 'PhilomenaWebResult',
    );
    expect(script, contains('/profiles/'));
    expect(script, contains("post('guest')"));
    expect(script, contains('[401, 403, 419]'));
    expect(script, contains('DOMParser'));
    expect(script, contains('x-csrf-token'));
  });
}
