import 'dart:io';

import 'package:e1547/post/data/philomena_web.dart';
import 'package:flutter_test/flutter_test.dart';

// §1410 (Okami 2027-01-01 16:45 CST, Android
// build §1395–§1406): MyHentaiGallery skeleton,
// PC loads. Mobile hidden executor waited only
// onPageFinished (fires on the interstitial);
// desktop polls a not-challenge probe first.
void main() {
  test('§1410 probe strips JSD, requires https doc', () {
    expect(
      mobileHiddenReadyProbeJs,
      contains('challenge-platform/scripts/jsd'),
    );
    expect(mobileHiddenReadyProbeJs, contains("location.protocol!=='https:'"));
    expect(mobileHiddenReadyProbeJs, contains("'NO':'YES'"));
  });

  test('§1410 mobile executor probes before script', () {
    final String src = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    final int probe = src.indexOf('mobileHiddenReadyProbeFor(');
    final int script = src.indexOf(
      "runJavaScript('\$hiddenWebSessionSilenceJs",
      probe,
    );
    expect(probe, greaterThan(0));
    expect(script, greaterThan(probe));
    expect(src, contains('readiness-probed'));
  });
}
