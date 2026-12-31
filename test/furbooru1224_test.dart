import 'dart:io';

import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1224 retry full seed only guest/expired with both cookies', () {
    const full = {
      '_philomena_key': 'signed',
      'user_remember_me': 'remember',
    };
    expect(philomenaWriteRetryFullSeed('guest', full), isTrue);
    expect(philomenaWriteRetryFullSeed('status:403', full), isTrue);
    expect(philomenaWriteRetryFullSeed('status:200', full), isFalse);
    expect(
      philomenaWriteRetryFullSeed('guest', {'_philomena_key': 'signed'}),
      isFalse,
    );
  });

  test('§1224 script broad signed markers, retry same csrf', () {
    final script = philomenaWriteScript(
      path: '/images/1/fave',
      method: 'POST',
      channelName: 'PhilomenaWebResult',
    );
    expect(script, contains('/notifications'));
    expect(script, contains('/conversations'));
    expect(script, contains('if (fresh) res = await attempt(fresh);'));
  });

  test('§1224 toast surfaces Philomena detail', () {
    final src = File(
      'lib/post/widget/detail/widget/likes.dart',
    ).readAsStringSync();
    expect(src, contains('isPhilomenaHost(client.identity.host))'));
  });
}
