import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1364 (Okami 2027-01-01 10:00 CST PC Gallery):
/// Hanime signed in (SessionDetect ready, SessionSave
/// saved) yet Favourites painted the anonymous dead
/// page under the named identity. Community images
/// have no account favourite (§669, Bookmarks), so
/// the section hides like Hanimu/Nyiff; a stale guest
/// client never overrides the named active identity;
/// `fav:` never answers Home dressed as favourites.
void main() {
  test('Hanime Gallery has no Favourites section', () {
    expect(sourceHasFavouritesSection('https://hanime.tv'), isFalse);
    expect(sourceHasFavouritesSection('https://hanimu.tv'), isFalse);
    expect(sourceHasFavouritesSection('https://e621.net'), isTrue);
  });

  test('named active identity wins over a guest client', () {
    expect(
      effectiveFavouritesUsername(
        clientUsername: null,
        clientHost: 'https://hanime.tv',
        identityUsername: 'okamiarata',
        identityHost: 'https://hanime.tv',
      ),
      'okamiarata',
    );
    expect(
      effectiveFavouritesUsername(
        clientUsername: '  ',
        clientHost: 'https://e621.net',
        identityUsername: 'okamiarata',
        identityHost: 'https://e621.net',
      ),
      'okamiarata',
    );
  });

  test('named client wins; other host never lends', () {
    expect(
      effectiveFavouritesUsername(
        clientUsername: 'clientuser',
        clientHost: 'https://e621.net',
        identityUsername: 'okamiarata',
        identityHost: 'https://e621.net',
      ),
      'clientuser',
    );
    expect(
      effectiveFavouritesUsername(
        clientUsername: null,
        clientHost: 'https://e621.net',
        identityUsername: 'okamiarata',
        identityHost: 'https://hanime.tv',
      ),
      isNull,
    );
    expect(
      effectiveFavouritesUsername(
        clientUsername: null,
        clientHost: 'https://e621.net',
        identityUsername: null,
        identityHost: 'https://e621.net',
      ),
      isNull,
    );
  });

  test('fav: is favourites, channels are not', () {
    expect(hanimeTagsAskFavourites('fav:okamiarata'), isTrue);
    expect(hanimeTagsAskFavourites('furry fav:me'), isTrue);
    expect(hanimeTagsAskFavourites('furry'), isFalse);
    expect(hanimeTagsAskFavourites(''), isFalse);
  });
}
