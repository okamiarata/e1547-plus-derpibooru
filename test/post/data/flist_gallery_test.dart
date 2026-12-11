import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('F-List Gallery', () {
    test('query translation matches the image search', () {
      expect(fListGallerySearchQuery('stolas'), '(name: (stolas))');
      expect(
        fListGallerySearchQuery('artist:stolas_prince'),
        '(name: (stolas prince))',
      );
      expect(fListGallerySearchQuery('(species: (owl))'), '(species: (owl))');
      // HAR flist-gallery-kink 2026-12-10: same syntax.
      expect(
        fListGallerySearchQuery('(custom_fetish: (Anthro Characters))'),
        '(custom_fetish: (Anthro Characters))',
      );
      expect(
        fListGallerySearchQuery('kink:anthro_characters'),
        '(custom_fetish: (anthro characters))',
      );
      expect(fListGallerySearchQuery('gender:female'), '(gender: (female))');
      expect(
        fListGallerySearchQuery('sexuality:straight'),
        '(orientation: (straight))',
      );
      expect(
        fListGallerySearchQuery('custom_fetish:(Anal Sex (Receiving))'),
        r'(custom_fetish: (Anal Sex \(Receiving\)))',
      );
      expect(fListGallerySearchQuery('type:image stolas'), '(name: (stolas))');
      expect(fListGallerySearchQuery('type:video stolas'), isNull);
      expect(fListGallerySearchQuery(''), '');
    });

    test('favorites query and bookmark ids parse', () {
      expect(fListFavoritesUser('fav:okamiarata'), 'okamiarata');
      expect(fListFavoritesUser('fav:me order:rank'), 'me');
      expect(fListFavoritesUser('stolas'), isNull);
      expect(
        fListBookmarkCharacterIds({
          'characters': [
            {'character_id': '111', 'name': 'One'},
            {'character_id': '222', 'name': 'Two'},
            {'character_id': '111', 'name': 'One again'},
          ],
          'error': '',
        }),
        ['111', '222'],
      );
      expect(
        () => fListBookmarkCharacterIds({'error': 'login required'}),
        throwsA(isA<UnsupportedError>()),
      );
    });

    test('JSON XHR headers match bookmarks HARs', () {
      expect(fListJsonXhrHeaders, {
        'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'application/json, text/javascript, */*; q=0.01',
      });
    });

    test('bookmarks paging uses the site amount=50 contract', () {
      // HARs flist-bookmarks1/2: amount is only ever 20/50.
      expect(fListBookmarksPage(1), (offset: 0, amount: 50, skip: 0, take: 10));
      expect(fListBookmarksPage(2), (
        offset: 0,
        amount: 50,
        skip: 10,
        take: 10,
      ));
      expect(fListBookmarksPage(6), (
        offset: 50,
        amount: 50,
        skip: 0,
        take: 10,
      ));
      expect(
        fListCharacterImagesUrl(['111', '222']),
        'https://www.f-list.net/json/getCharacterImages.json'
        '?ids%5B%5D=111&ids%5B%5D=222',
      );
    });

    test('text JSON and malformed shapes fail honestly, not cast', () {
      expect(
        fListBookmarkCharacterIds(
          '{"characters":[{"character_id":"111"}],"error":""}',
        ),
        ['111'],
      );
      expect(
        () => fListBookmarkCharacterIds('<html>warning/login</html>'),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        fListBookmarkCharacterIds({
          'characters': {'111': {}},
          'error': '',
        }),
        isEmpty,
      );
      expect(
        () => fListGalleryPostsFromImages('<html>login</html>'),
        throwsA(isA<UnsupportedError>()),
      );
      expect(
        fListGalleryPostsFromImages({
          'images': {'x': 1},
          'error': '',
        }),
        isEmpty,
      );
    });

    test('character ids and image posts parse from HAR shapes', () {
      expect(
        fListGalleryCharacterIds({
          'listing': [
            {'id': '3612899', 'name': 'Stolas'},
            {'id': '2443247', 'name': 'Stolas Prince'},
          ],
          'total': 169,
          'error': '',
        }),
        ['3612899', '2443247'],
      );
      final List<Post> posts = fListGalleryPostsFromImages({
        'count': 1,
        'images': [
          {
            'image_id': '12345678',
            'extension': 'jpg',
            'width': '800',
            'height': '600',
            'name': 'Stolas Prince',
            'description': 'A prince',
          },
        ],
        'error': '',
      });
      expect(posts.single.id, 12345678);
      expect(
        posts.single.file,
        'https://static.f-list.net/images/charimage/12345678.jpg',
      );
      expect(
        posts.single.preview,
        'https://static.f-list.net/images/charthumb/12345678.jpg',
      );
      expect(posts.single.rating, Rating.e);
      expect(posts.single.uploaderName, 'Stolas Prince');
      expect(
        posts.single.sources.single,
        'https://www.f-list.net/c/Stolas%20Prince/',
      );
    });

    test('general browser thumbs parse to posts', () {
      final List<Post> posts = fListGalleryPostsFromBrowseHtml(
        '<div class="thumb-l1"><a href="https://www.f-list.net/c/'
        'Stolas Prince/"><img class="ThumbnailImage" src="https://'
        'static.f-list.net/images/charthumb/12345678.png"/></a></div>',
      );
      expect(posts.single.id, 12345678);
      expect(posts.single.ext, 'png');
      expect(posts.single.uploaderName, 'Stolas Prince');
      expect(
        posts.single.file,
        'https://static.f-list.net/images/charimage/12345678.png',
      );
    });
    test('bookmark action and user profile parse', () {
      final action = fListBookmarkActionFromProfileHtml(
        '<meta name="csrf-token" content="tok">'
        '<a id="Character_PageAdd" class="bookmarkdel" '
        "onclick=\"FList.Character_track('123')\">x</a>",
      );
      expect(action.characterId, '123');
      expect(action.isBookmarked, isTrue);
      expect(action.csrf, 'tok');
      expect(
        fListUserFromProfileHtml(
          '<title>okamiarata - F-list</title>',
          name: 'okamiarata',
        ).exists,
        isTrue,
      );
      expect(
        fListUserFromProfileHtml(
          '<title>F-list - Warning</title>',
          name: 'okamiarata',
        ).exists,
        isFalse,
      );
    });
  });
}
