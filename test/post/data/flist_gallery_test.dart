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
      expect(
        fListGallerySearchQuery('user:greg_knight_dogman'),
        '(name: (greg knight dogman))',
      );
      expect(
        fListGallerySearchQuery('uploader:greg_knight_dogman'),
        '(name: (greg knight dogman))',
      );
      expect(fListGallerySearchQuery('type:image stolas'), '(name: (stolas))');
      expect(fListGallerySearchQuery('type:video stolas'), isNull);
      expect(fListGallerySearchQuery(''), '');
      // §133: kink chip quoted with sentence period.
      expect(
        fListGallerySearchQuery('custom_fetish:"(Canon characters.)"'),
        '(custom_fetish: (Canon characters))',
      );
      expect(
        fListGallerySearchQuery('custom fetish:(Canon characters.)'),
        '(custom_fetish: (Canon characters))',
      );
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
      // Favorites mirrors bookmarks.php: 50 bookmarked
      // characters per page, one image each (phone
      // 2026-12-11: 10 characters x every image buried the
      // 11th bookmark, Stolas, on page 2).
      expect(fListBookmarksPage(1), (offset: 0, amount: 50, skip: 0, take: 50));
      expect(fListBookmarksPage(2), (
        offset: 50,
        amount: 50,
        skip: 0,
        take: 50,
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

    test('no-results error is an honest empty (§133)', () {
      expect(
        fListGalleryCharacterIds({
          'listing': [],
          'total': 0,
          'error': 'No results found. Roll again.',
        }),
        isEmpty,
      );
      expect(
        fListCharacterPoolsFromSearch({
          'listing': [],
          'total': 0,
          'error': 'No results found. Roll again.',
        }).pools,
        isEmpty,
      );
      expect(
        () => fListGalleryCharacterIds({'error': 'You must log in'}),
        throwsUnsupportedError,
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

    test('bookmarks show character pools with profile covers', () {
      // Okami, 2026-12-11: in bookmarks the pools could
      // appear with the character profile image as cover;
      // every pool's cover and first image is the profile
      // image. One profile post per bookmark, in order.
      final List<Post> posts = fListBookmarkRepresentativePosts([
        (id: '5003135', name: 'Another Nick Wilde'),
        (id: '999', name: 'No Images'),
        (id: '3612899', name: 'Stolas'),
      ]);
      expect(posts.map((p) => p.uploaderName), [
        'Another Nick Wilde',
        'No Images',
        'Stolas',
      ]);
      expect(posts.map((p) => p.id), [-5003135, -999, -3612899]);
      expect(posts.every((p) => p.isFavorited), isTrue);
      // Cover, sample and file are all the profile image:
      // the bookmark tile is the pool cover, and opening
      // it shows that same first image.
      expect(
        posts[0].preview,
        'https://static.f-list.net/images/avatar/'
        'another%20nick%20wilde.png',
      );
      expect(posts[0].file, posts[0].preview);
      expect(posts[0].sample, posts[0].preview);
      expect(
        posts[2].file,
        'https://static.f-list.net/images/avatar/stolas.png',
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
    test('character pool is that character linked images (Nick)', () {
      // Okami, 2026-12-11: pools could be the images linked
      // to the character, e.g. Nick's images — never every
      // Nick-like character a name search returns.
      const FListCharacterPool nick = FListCharacterPool(
        name: 'Nick',
        bookmarked: true,
      );
      expect(nick.poolKey, 'flist-character:Nick');
      expect(nick.url, 'https://www.f-list.net/c/Nick/');
      expect(nick.avatar, 'https://static.f-list.net/images/avatar/nick.png');
      expect(fListCharacterPoolFromKey(nick.poolKey)?.name, 'Nick');
      expect(
        fListCharacterPoolFromKey('flist-character:Stolas%20Prince')?.name,
        'Stolas Prince',
      );
      expect(fListCharacterPoolFromKey('flist-character:'), isNull);
      final List<Post> images = fListGalleryPostsFromImages({
        'images': [
          {'image_id': '1', 'extension': 'jpg', 'name': 'Nick'},
          {'image_id': '2', 'extension': 'jpg', 'name': 'Another Nick Wilde'},
          {'image_id': '3', 'extension': 'png', 'name': 'Nick'},
        ],
        'error': '',
      });
      expect(fListCharacterPoolPosts(images, 'Nick').map((p) => p.id), [1, 3]);
      final List<FListCharacterPool> pools = fListCharacterPoolsFromPosts(
        images,
      );
      expect(pools.map((pool) => pool.name), ['Nick', 'Another Nick Wilde']);
      // Cover is the profile image, never a linked image.
      expect(
        pools.first.cover,
        'https://static.f-list.net/images/avatar/nick.png',
      );
      expect(nick.cover, nick.avatar);
      // First pool image is the profile image, then the
      // linked images; the avatar is never duplicated.
      final List<Post> poolPosts = fListCharacterPoolPostsWithProfile(
        fListCharacterPoolPosts(images, 'Nick'),
        nick.copyWith(characterId: '123'),
      );
      expect(poolPosts.map((p) => p.id), [-123, 1, 3]);
      expect(poolPosts.first.file, nick.avatar);
      expect(poolPosts.first.preview, nick.avatar);
      expect(
        fListCharacterPoolPostsWithProfile(poolPosts, nick).length,
        poolPosts.length,
      );
      // No linked images: the profile image is the pool.
      expect(
        fListCharacterPoolPostsWithProfile(const [], nick).single.file,
        nick.avatar,
      );
    });

    test('kink block canonical form and profile kinks', () {
      expect(
        fListCanonicalBlockTag('custom_fetish:(Underage, Characters)'),
        'underage_characters',
      );
      expect(
        fListCanonicalBlockTag('custom fetish:(Underage, Characters)'),
        'underage_characters',
      );
      expect(
        fListCanonicalBlockTag('kink:underage_characters'),
        'underage_characters',
      );
      expect(fListCanonicalBlockTag('wolf'), isNull);
      expect(fListCanonicalBlockTag('user:Nick'), isNull);
      final List<String> kinks = fListKinkTagsFromProfileHtml(
        '<table><tr><td id="Character_FetishlistYes">'
        '<a class="Character_Fetish" href="#">'
        'Underage, Characters</a>'
        '<a class="Character_Fetish" href="#">Anal Sex</a></td>'
        '<td id="Character_FetishlistNo">'
        '<a class="Character_Fetish" href="#">Scat</a></td></tr></table>',
      );
      expect(kinks, containsAll(['underage_characters', 'anal_sex', 'scat']));
    });

    test('profile detail carries kinks, gender, sexuality, description', () {
      // §101 (Okami 2026-12-12): detail #48152194 (In
      // Full-Bloom) showed only Artist/Character — no
      // description, kinks or colored gender/sexuality —
      // because the partial list post was served as the
      // complete detail and the deferred profile read
      // failed in silence. Enrichment now attaches this.
      final detail = fListProfileDetailFromHtml(
        '<div><span class="taglabel">Gender</span>: Female</div>'
        '<div><span class="taglabel">Orientation</span>: Bisexual</div>'
        '<div id="tabs-1"><div class="FormattedBlock">'
        'A blooming plant girl.</div></div>'
        '<table><tr><td id="Character_FetishlistFave">'
        '<a class="Character_Fetish" href="#">Anal Sex</a></td>'
        '<td id="Character_FetishlistNo">'
        '<a class="Character_Fetish" href="#">Scat</a></td></tr></table>',
      );
      expect(detail.kinkTags, containsAll(['anal_sex', 'scat']));
      expect(detail.gender, 'Female');
      expect(detail.sexuality, 'Bisexual');
      expect(detail.description, 'A blooming plant girl.');
    });

    test('pools search parses characters and builds name query', () {
      // Okami 2026-12-12: Pools search "legoshi" found
      // nothing because it only filtered loaded pools.
      expect(fListPoolsSearchQuery('legoshi'), '(name: (legoshi))');
      expect(fListPoolsSearchQuery('legoshi wolf'), '(name: (legoshi wolf))');
      expect(
        fListPoolsSearchQuery('(custom_fetish: (Anthro Characters))'),
        '(custom_fetish: (Anthro Characters))',
      );
      final result = fListCharacterPoolsFromSearch(
        {
          'listing': [
            {'id': '11', 'name': 'Legoshi'},
            {'id': '12', 'name': 'Legoshi Wolf'},
            {'id': '11', 'name': 'Legoshi'},
          ],
          'total': '25',
          'error': '',
        },
        bookmarkedNames: {'legoshi'},
      );
      expect(result.total, 25);
      expect(result.pools.map((pool) => pool.name), [
        'Legoshi',
        'Legoshi Wolf',
      ]);
      expect(result.pools.first.characterId, '11');
      expect(result.pools.first.bookmarked, isTrue);
      expect(result.pools.first.cover, result.pools.first.avatar);
      expect(result.pools.last.bookmarked, isFalse);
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
