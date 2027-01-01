import 'dart:io';

import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

// §1354 (Okami 2027-01-01 02:36 CST, Android build
// §1344–§1351 log): Home ok posts=23 both sisters,
// MyHentaiGallery Dio /gpage/1 + profile 403,
// hidden favorites failed-timeout seeded=3
// storage=0, listing hidden unusable attempts=1,
// FollowSync repeated total=0. No MyGallery leg
// passed its bound to the executor (§1339 class:
// hardcoded 40 s killed Favorites), the mobile
// executor applied its timeout per phase (queue
// occupied up to 2x), seeded=3 meant one attempt
// with no warm retry, and Favorites navigated
// straight to the profile whose load tail burned
// the bound before the script ran.
void main() {
  test('§1354 named bounds reach the executor, caller has slack', () {
    final String source = File(
      'lib/post/data/mygallery.dart',
    ).readAsStringSync();
    expect(source, contains('timeout: runnerTimeout,'));
    expect(source, contains('timeout: myGalleryFavoritesRunnerTimeout,'));
    expect(source, contains('timeout: myGalleryRunnerTimeout,'));
    expect(source, contains('myGalleryQueueSlack'));
    expect(myGalleryQueueSlack.inSeconds, greaterThan(0));
  });

  test('§1354 mobile executor timeout is a total budget', () {
    final String source = File(
      'lib/post/data/philomena_web.dart',
    ).readAsStringSync();
    expect(source, contains('final DateTime deadline'));
    expect(source, contains('_waitReady(timeout: remaining())'));
    expect(source, contains('pending.future.timeout(remaining())'));
    expect(source, isNot(contains('_waitReady(timeout: timeout)')));
  });

  test('§1354 favorites stands home, fetches HAR profile, warm retry', () {
    final String source = File(
      'lib/post/data/mygallery.dart',
    ).readAsStringSync();
    expect(source, contains("pageUrl: '\${config.base}/',"));
    expect(source, contains('profileUrl: favUrl'));
    expect(source, contains('warmRetried'));
    expect(source, contains("lastOutcome == 'failed-timeout'"));
    final String script = myGalleryFavoritesScript(
      'a',
      profileUrl: 'https://myhentaigallery.com/user/cuenta1/profile#favorites',
    );
    expect(script, contains('fetchHref(profileUrl)'));
    expect(script, contains('most favorited'));
    // Sister prefix z shares the shape.
    expect(
      myGalleryFavoritesScript('z', profileUrl: null),
      contains('var profileUrl = null;'),
    );
  });

  test('§1354 Hot ranking link never passes as account favourites', () {
    const String home =
        '<a href="/favorites/1">Most Favorited</a>'
        '<a href="/user/cuenta1/profile#favorites">Favorites</a>';
    expect(
      myGalleryFavoritesLink(home, 'https://myhentaigallery.com'),
      'https://myhentaigallery.com/user/cuenta1/profile#favorites',
    );
    expect(
      myGalleryFavoritesLink(
        '<a href="/favorites/1">Most Favorited</a>',
        'https://mymangagallery.com',
      ),
      isNull,
    );
  });
}
