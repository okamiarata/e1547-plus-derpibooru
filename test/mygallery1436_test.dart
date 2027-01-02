import 'dart:io';

import 'package:e1547/post/data/philomena_web.dart';
import 'package:flutter_test/flutter_test.dart';

// §1436 (Okami 2027-01-02 01:26 CST, Android
// build §1407–§1432 log: MyHentaiGallery Home
// hidden ok posts=23 readiness-probed 863 ms,
// gpage/2 Dio 403, like hidden failed-timeout,
// Favorites hidden failed-timeout, listing
// unusable kind=failed-timeout ms=70004):
// §1410's probe sat behind a full-budget
// onPageFinished wait; account/detail load
// tails never finish, so probe+script never
// ran and the queued listing leg died at its
// caller bound (55+15 s) poisoning the queue.
// Shared mobile executor fix (MyMangaGallery
// sister rides the same leg): probe from
// navigation start on a nav-stamped document,
// script reserve inside the total budget, and
// queue-expired legs skipped at dequeue.
void main() {
  test('§1436 probe requires committed non-loading doc', () {
    expect(
      mobileHiddenReadyProbeJs,
      contains("document.readyState==='loading'"),
    );
    final String stamped = mobileHiddenReadyProbeFor(
      'myhentaigallery.com',
      'tok1',
    );
    expect(stamped, contains("__fluffyNavStamp === 'tok1'"));
    expect(stamped, contains("location.hostname === 'myhentaigallery.com'"));
    expect(stamped, contains('challenge-platform'));
    expect(mobileHiddenStampJs('tok1'), contains("__fluffyNavStamp = 'tok1'"));
  });

  test('§1436 script reserve covers script poll/abort', () {
    expect(
      mobileHiddenScriptReserve(const Duration(seconds: 55)),
      const Duration(seconds: 25),
    );
    expect(
      mobileHiddenScriptReserve(const Duration(seconds: 50)),
      const Duration(seconds: 25),
    );
    expect(
      mobileHiddenScriptReserve(const Duration(seconds: 20)),
      const Duration(seconds: 10),
    );
  });

  test('§1436 queue-expired only past budget plus slack', () {
    expect(
      mobileHiddenQueueExpired(
        const Duration(seconds: 70),
        const Duration(seconds: 55),
      ),
      isFalse,
    );
    expect(
      mobileHiddenQueueExpired(
        const Duration(seconds: 71),
        const Duration(seconds: 55),
      ),
      isTrue,
    );
  });

  test('§1436 no full-budget waitReady before probe', () {
    final String src = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    expect(src, isNot(contains('_waitReady(timeout: remaining())')));
    final int stamp = src.indexOf('mobileHiddenStampJs(navToken)');
    final int load = src.indexOf('loadRequest(Uri.parse(url))', stamp);
    final int probe = src.indexOf('mobileHiddenReadyProbeFor(', load);
    final int script = src.indexOf(
      "runJavaScript('\$hiddenWebSessionSilenceJs",
      probe,
    );
    expect(stamp, greaterThan(0));
    expect(load, greaterThan(stamp));
    expect(probe, greaterThan(load));
    expect(script, greaterThan(probe));
    expect(src, contains("'outcome': 'queue-expired'"));
    expect(src, contains("'ready': probeReady"));
  });
}
