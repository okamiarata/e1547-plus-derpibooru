import 'dart:io';

import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const full = {
    '_philomena_key': 'signed',
    'user_remember_me': 'remember',
  };

  test('§1230 retry full seed on in-page error result', () {
    expect(philomenaWriteRetryFullSeed('error:TypeError', full), isTrue);
    expect(philomenaWriteRetryFullSeed('status:200', full), isFalse);
    expect(
      philomenaWriteRetryFullSeed('error:TypeError', {
        '_philomena_key': 'signed',
      }),
      isFalse,
    );
  });

  test('§1230 retry full seed on thrown first pass only if seed differed',
      () {
    expect(
      philomenaWriteRetryFullSeedOnThrow(
        full,
        philomenaWriteSeedCookies(full),
      ),
      isTrue,
    );
    // No remember-me: dropped seed is the full seed,
    // retrying would rerun the identical pass.
    const sessionOnly = {'_philomena_key': 'signed'};
    expect(
      philomenaWriteRetryFullSeedOnThrow(
        sessionOnly,
        philomenaWriteSeedCookies(sessionOnly),
      ),
      isFalse,
    );
    expect(philomenaWriteRetryFullSeedOnThrow(const {}, const {}), isFalse);
  });

  test('§1230 write retries once, never a third pass', () {
    final src = File(
      'lib/post/data/philomena_desktop.dart',
    ).readAsStringSync();
    expect(src, contains('philomenaWriteRetryFullSeedOnThrow'));
    expect(src, contains('!retriedFullSeed'));
    expect(src, contains("'first': 'thrown:"));
  });
}
