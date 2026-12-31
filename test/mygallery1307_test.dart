import 'package:e1547/post/data/mygallery.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1307 favourites tab never navigates the hidden window', () {
    final script = myGalleryFavoritesScript('z');
    // A tab anchor with a different pathname is fetched
    // same-origin (§1244 shape), never clicked: clicking
    // destroys the script context before post() answers.
    expect(script, contains('tab.pathname !== location.pathname'));
    expect(script, contains('fetchHref(tab.href)'));
    expect(script, contains('fetchHref(link.href)'));
    // Pure-hash / data-target tab still clicks to activate.
    expect(script, contains('if (tab) tab.click();'));
  });

  test('§1307 caller bound covers readiness+script+slack', () {
    expect(
      myGalleryFavoritesRunnerTimeout.inSeconds,
      greaterThanOrEqualTo(47),
    );
  });

  test('§1307 sisters share script and seed attempts', () {
    expect(myGalleryFavoritesScript('a'), contains('/a/[0-9]+'));
    expect(myGalleryFavoritesScript('z'), contains('/z/[0-9]+'));
    expect(
      myGalleryFavoritesSeedAttempts(const {
        'cookie': 'session=abc; cf_clearance=xyz',
      }),
      hasLength(2),
    );
  });
}
