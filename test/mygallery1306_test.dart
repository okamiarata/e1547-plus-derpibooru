import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1306 bounds cover readiness plus script deadline', () {
    // Desktop readiness polls ~30 s past the wall
    // before the script starts; read script deadline
    // 22 s, favourites 12 s. Caller bounds shorter
    // than that abandon attempt 0 in the serial
    // hidden queue and attempt 1 dies queued.
    expect(myGalleryRunnerTimeout.inSeconds, greaterThanOrEqualTo(52));
    expect(
      myGalleryFavoritesRunnerTimeout.inSeconds,
      greaterThanOrEqualTo(42),
    );
  });

  test('§1306 favourites script names wall, never false empty', () {
    final script = myGalleryFavoritesScript('a');
    expect(script, contains("wall ? 'wall' : 'empty'"));
    expect(script, contains('attention required'));
  });

  test('§1306 sisters share engine and bounds', () {
    expect(myGalleryConfig('myhentaigallery.com').prefix, 'a');
    expect(myGalleryConfig('mymangagallery.com').prefix, 'z');
    expect(
      myGalleryFavoritesSeedAttempts(const {
        'cookie': 'session=abc; cf_clearance=xyz',
      }),
      hasLength(2),
    );
  });
}
