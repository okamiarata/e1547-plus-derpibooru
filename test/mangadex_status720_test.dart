import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/posts.dart';

void main() {
  group('§720 MangaDex sin likes/Favourites, Status + Bookmarks', () {
    test('no heart and no Favourites section on MangaDex', () {
      expect(supportsPostFavorite('https://mangadex.org'), isFalse);
      expect(supportsPostFavorite('mangadex.org'), isFalse);
      expect(sourceHasFavouritesSection('https://mangadex.org'), isFalse);
      expect(
        gallerySectionAvailableForSource(
          '/favorites',
          host: 'https://mangadex.org',
          username: 'okami',
        ),
        isFalse,
      );
    });

    test('sibling sources keep heart and Favourites', () {
      expect(supportsPostFavorite('https://e621.net'), isTrue);
      expect(sourceHasFavouritesSection('https://e621.net'), isTrue);
      // §720: ToonKotsu does have likes — Favourites
      // section stays (its Library Liked), guest local.
      expect(ToonkotsuLibraryStatus.values.last.label, 'Liked');
      expect(sourceHasFavouritesSection('https://toonkotsu.com'), isTrue);
    });

    test('ToonKotsu like toggles Liked, keeps reading status', () {
      var rows = toonkotsuLibraryRowsWith(
        const [],
        code: 'w1',
        title: 'One',
        status: ToonkotsuLibraryStatus.reading,
      );
      expect(toonkotsuPostLiked(rows, 'w1'), isFalse);
      rows = toonkotsuLibraryRowsWith(
        rows,
        code: 'w1',
        title: 'One',
        liked: true,
      );
      expect(toonkotsuPostLiked(rows, 'w1'), isTrue);
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.liked, rows),
        hasLength(1),
      );
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.reading, rows),
        hasLength(1),
      );
      rows = toonkotsuLibraryRowsWith(
        rows,
        code: 'w1',
        title: 'One',
        liked: false,
      );
      expect(toonkotsuPostLiked(rows, 'w1'), isFalse);
      expect(
        toonkotsuLibraryRowsFor(ToonkotsuLibraryStatus.reading, rows),
        hasLength(1),
      );
    });

    test('category/tag subscription lands in Tags class', () {
      // §720: subscribing a category stores its query
      // (genre:Action, theme:School_Life, content:Gore).
      expect(subscriptionClassOf('genre:Action'), SubscriptionClass.tags);
      expect(subscriptionClassOf('theme:School_Life'), SubscriptionClass.tags);
      expect(subscriptionClassOf('content:Gore'), SubscriptionClass.tags);
    });

    test('MangaDex artist search tag and author UUID', () {
      // §720: artist tap/profile/subscribe search
      // artist:<name>, never a title search; site
      // ?author=<uuid> resolves without a name lookup.
      expect(
        uploaderSearchTag('https://mangadex.org', 'Oda Eiichirou'),
        'artist:Oda_Eiichirou',
      );
      expect(
        mangaDexSearchQuery('artist:Oda_Eiichirou').author,
        'Oda Eiichirou',
      );
      expect(mangaDexIsUuid('de3c8aa9-7cd4-4e4c-92ae-bb435e4f6ef3'), isTrue);
      expect(mangaDexIsUuid('Oda Eiichirou'), isFalse);
      // §720 example: Itagaki Paru, author UUID from
      // mangadex.org/titles?author=de3c8aa9-…
      expect(
        mangaDexSearchQuery(
          'author:de3c8aa9-7cd4-4e4c-92ae-bb435e4f6ef3',
        ).author,
        'de3c8aa9-7cd4-4e4c-92ae-bb435e4f6ef3',
      );
      expect(mangaDexSearchQuery('author:Itagaki_Paru').author, 'Itagaki Paru');
      // Category/title/tag search prefixes.
      expect(mangaDexSearchQuery('genre:Action').tagNames, ['Action']);
      expect(mangaDexSearchQuery('category:Action').tagNames, ['Action']);
      expect(mangaDexSearchQuery('theme:School_Life').tagNames, [
        'School Life',
      ]);
      expect(mangaDexSearchQuery('tag:Action').tagNames, ['Action']);
      expect(mangaDexSearchQuery('title:Beastars').title, 'Beastars');
      expect(mangaDexSearchQuery('Beastars').title, 'Beastars');
    });

    test('status button target resolves the manga id', () {
      final int id = mangaDexMangaPostId('manga-720');
      registerMangaDexRef(
        id,
        const MangaDexRef(kind: 'manga', id: 'manga-720'),
      );
      expect(mangaDexMangaIdForPost(samplePost(id: id)), 'manga-720');
      expect(mangaDexMangaIdForPost(samplePost(id: 424242)), isNull);
    });
  });
}
