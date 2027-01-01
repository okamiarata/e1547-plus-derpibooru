import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/post/data/philomena_desktop.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1311 enmienda log: readiness exige documento https del host', () {
    // Okami 2026-12-31 14:48 CST, PC build §1300–§1309:
    // hidden myhentaigallery.com failed-timeout run-script
    // 40 s, ms=40161 — readiness answered YES on the blank
    // pre-navigation document, the script ran there and the
    // real navigation destroyed its context before post(),
    // burning the runner internal 40 s. The §1310 shared
    // probe now requires a committed https document on the
    // host (or www/sub twin) before the caller's probe.
    for (final host in ['myhentaigallery.com', 'mymangagallery.com']) {
      final probe = hiddenHeadlessReadyProbe(host, null);
      expect(probe, contains("location.protocol !== 'https:'"));
      expect(probe, contains("location.hostname === '$host'"));
      expect(probe, contains("location.hostname === 'www.$host'"));
      expect(probe, contains("location.hostname.endsWith('.$host')"));
    }
  });

  test('§1311 enmienda log: cotas llamador cubren la pierna oculta', () {
    // Caller bounds §1306/§1307 stay above the runner
    // internal 40 s so attempt 0 is never abandoned in
    // the per-host queue for the retry to die behind.
    expect(myGalleryRunnerTimeout.inSeconds, greaterThan(40));
    expect(myGalleryFavoritesRunnerTimeout.inSeconds, greaterThan(40));
  });
}
