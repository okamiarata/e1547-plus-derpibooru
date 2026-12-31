import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1289 (Okami 2026-12-31 11:47 CST, PC build
/// §1276–§1285): «Itaku ya no me carga bien», Home
/// skeleton. §1276 hidden NSFW retry ran every
/// zero-e Dio page, six fill attempts, 25 s each.
void main() {
  test('hidden NSFW retry once, first page only', () {
    bool allowed({
      bool nsfw = true,
      bool session = true,
      bool first = true,
      bool tried = false,
    }) => itakuNsfwHiddenRetryAllowed(
      nsfwAsked: nsfw,
      sessionSaved: session,
      firstPage: first,
      alreadyTried: tried,
    );
    expect(allowed(), isTrue);
    expect(allowed(tried: true), isFalse);
    expect(allowed(first: false), isFalse);
    expect(allowed(nsfw: false), isFalse);
    expect(allowed(session: false), isFalse);
    expect(itakuNsfwHiddenTimeout, const Duration(seconds: 12));
    final DateTime now = DateTime(2026, 12, 31, 11, 48);
    expect(itakuNsfwHiddenCoolingDown(null, now), isFalse);
    expect(
      itakuNsfwHiddenCoolingDown(
        now.subtract(const Duration(minutes: 9)),
        now,
      ),
      isTrue,
    );
    expect(
      itakuNsfwHiddenCoolingDown(
        now.subtract(const Duration(minutes: 11)),
        now,
      ),
      isFalse,
    );
  });

  test('client marks tried and bounds Dio leg', () {
    final String client = File(
      'lib/post/data/client.dart',
    ).readAsStringSync();
    expect(client, contains('_itakuNsfwHiddenTried = true;'));
    expect(client, contains('timeout(itakuNsfwHiddenTimeout)'));
    expect(client, contains('_itakuNsfwHiddenFailedAt = DateTime.now();'));
    final String shared = File(
      'lib/shared/data/itaku.dart',
    ).readAsStringSync();
    expect(shared, contains('receiveTimeout: const Duration(seconds: 15)'));
  });
}
