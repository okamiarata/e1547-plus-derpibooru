import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// FurAffinity adapter tests against real captured pages (fixtures
/// in `test/post/data/fixtures/fa/`, from Ceylo's FurAffinityApp
/// test suite — see FURAFFINITY.md for attribution). No live reads
/// are possible from this machine: Cloudflare blocks every request
/// from a datacenter IP, so these fixtures are the only ground
/// truth the parser is verified against. Real-device testing on a
/// phone is still required (see FURAFFINITY.md).
void main() {
  setUpAll(() async {
    // The user page's join date is parsed with an English
    // DateFormat (`Apr 28, 2015 09:45`).
    await initializeDateFormatting('en_US');
  });

  String loadFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  const String baseUrl = 'https://furaffinity.net';

  group('submission page', () {
    late ({Post post, String favUrl, bool isFavorited}) parsed;

    setUpAll(() {
      parsed = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view.html')),
        id: 49338772,
        baseUrl: baseUrl,
      );
    });

    test('maps the file, preview, size and rating', () {
      final Post post = parsed.post;
      expect(post.id, 49338772);
      expect(
        post.file,
        'https://d.furaffinity.net/art/annetpeas/1665402309/'
        '1665402309.annetpeas_the_hookah_fa.png',
      );
      expect(
        post.preview,
        'https://t.furaffinity.net/49338772@600-1665402309.jpg',
      );
      expect(post.sample, post.preview);
      // Resolution row: `1217 x 1280`.
      expect(post.width, 1217);
      expect(post.height, 1280);
      expect(post.ext, 'png');
      // File Size row: `1.22 MB`.
      expect(post.size, greaterThan(1000000));
      expect(post.size, lessThan(1300000));
      expect(post.rating, Rating.s);
    });

    test('maps the author, date, counts and fav state', () {
      final Post post = parsed.post;
      expect(post.uploaderName, 'annetpeas');
      expect(post.uploaderId, 0);
      expect(
        post.createdAt,
        DateTime.fromMillisecondsSinceEpoch(1665402309 * 1000, isUtc: true),
      );
      expect(post.favCount, 65);
      expect(post.commentCount, 0);
      // No score on FurAffinity: the favorites count stands in.
      expect(post.score, 65);
      expect(post.isFavorited, isFalse);
      expect(parsed.isFavorited, isFalse);
      expect(post.description, startsWith('YCH'));
    });

    test('scrapes the fav-toggle link with its key', () {
      expect(
        parsed.favUrl,
        'https://furaffinity.net/fav/49338772/?key='
        '8456f8bf60d0d0624adaf06213a48486398a2a964d909dc0d08d3301ffc5d1d7',
      );
    });

    test('maps the keywords flat to general', () {
      final List<String> tags = parsed.post.tags['general']!;
      expect(tags, contains('lil-maj'));
      expect(tags, contains('cody'));
      expect(tags, contains('hookah'));
      // One tag per wrapper span (15): the 5 `.tag-invalid` spans
      // are the same tags in legacy display, not extra tags.
      expect(tags.length, 15);
    });
  });

  group('folders as pools', () {
    test('submission folder link parses title, artist and pool key', () {
      final List<FurAffinityFolder> folders = furAffinityFoldersFromDocument(
        furAffinityParseHtml(
          '<div><h2>Folders</h2> '
          '<a href="/gallery/trejaan/folder/104358/'
          'The-Season-of-Two-Fleets/">'
          '<strong>Writing</strong> - The Season of Two Fleets</a></div>',
        ),
        baseUrl: baseUrl,
      );
      expect(folders, hasLength(1));
      expect(folders.single.id, 104358);
      expect(folders.single.username, 'trejaan');
      expect(folders.single.title, 'The Season of Two Fleets');
      expect(folders.single.poolKey, 'fa-folder:trejaan:104358');
    });

    test('gallery folder list carries submission counts', () {
      final List<FurAffinityFolder> folders = furAffinityFoldersFromDocument(
        furAffinityParseHtml(loadFixture('gallery.html')),
        baseUrl: baseUrl,
      );
      expect(folders.length, greaterThan(10));
      expect(folders.first.title, 'Chuvareu');
      expect(folders.first.count, 26);
      expect(folders.first.username, 'tiaamaito');
    });
  });

  group('list pages', () {
    test('a t-text figure reads as txt with canonical source', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml('''
<figure id="sid-123" class="r-general t-text">
  <b><u><a href="/view/123/"><img src="//t.furaffinity.net/123@400-1.jpg" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/123/">A Story</a></p>
    <p><a href="/user/someauthor/">SomeAuthor</a></p>
  </figcaption>
</figure>'''),
        baseUrl: baseUrl,
      );
      expect(page.posts, hasLength(1));
      expect(page.posts.single.ext, 'txt');
      expect(page.posts.single.sources, [
        'https://www.furaffinity.net/view/123/',
      ]);
      expect(
        authorAvatarFor(host: 'furaffinity.net', username: 'someauthor'),
        isNotNull,
      );
    });

    test('every figure type keeps its own classification', () {
      String figure(int id, String type) =>
          '''
<figure id="sid-$id" class="r-general $type">
  <b><u><a href="/view/$id/"><img src="//t.furaffinity.net/$id@400-1.jpg" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/$id/">Title $id</a></p>
    <p><a href="/user/someauthor/">SomeAuthor</a></p>
  </figcaption>
</figure>''';
      final page = furAffinityListPage(
        furAffinityParseHtml(
          figure(1, 't-image') +
              figure(2, 't-text') +
              figure(3, 't-audio') +
              figure(4, 't-flash') +
              figure(5, 't-video') +
              figure(6, 't-photo') +
              figure(7, 't-music') +
              figure(8, 't-story') +
              figure(9, 't-poetry') +
              figure(10, 't-writing'),
        ),
        baseUrl: baseUrl,
      );
      expect(page.posts.map((post) => post.ext), [
        'jpg',
        'txt',
        'mp3',
        'swf',
        'mp4',
        'jpg',
        'mp3',
        'txt',
        'txt',
        'txt',
      ]);
    });

    test('image figure class wins over username and keeps GIF thumb', () {
      final page = furAffinityListPage(
        furAffinityParseHtml('''
<figure id="sid-6" class="r-adult t-image u-art-video faplus-0">
  <b><u><a href="/view/6/"><img src="//t.furaffinity.net/6@400-1.jpg" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/6/">Still image</a></p>
    <p><a href="/user/art-video/">Art Video</a></p>
  </figcaption>
</figure>
<figure id="sid-7" class="r-general t-image u-someauthor">
  <b><u><a href="/view/7/"><img src="//t.furaffinity.net/7@400-1.gif" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/7/">Animated GIF</a></p>
    <p><a href="/user/someauthor/">SomeAuthor</a></p>
  </figcaption>
</figure>
<figure id="sid-8" class="r-general t-image u-art-music">
  <b><u><a href="/view/8/"><img src="//t.furaffinity.net/8@400-1.png" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/8/">Still image</a></p>
    <p><a href="/user/art-music/">Art Music</a></p>
  </figcaption>
</figure>
<figure id="sid-9" class="r-general t-image t-audio t-video t-text t-flash">
  <b><u><a href="/view/9/"><img src="//t.furaffinity.net/9@400-1.webp" data-width="400" data-height="200"></a></u></b>
  <figcaption>
    <p><a href="/view/9/">Explicit image</a></p>
    <p><a href="/user/someauthor/">SomeAuthor</a></p>
  </figcaption>
</figure>'''),
        baseUrl: baseUrl,
      );
      expect(page.posts.map((post) => post.ext), ['jpg', 'gif', 'png', 'webp']);
    });

    test('search page parses 72 figures with thumb dimensions', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('search.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
      final Post first = page.posts.first;
      expect(first.id, 65413735);
      expect(first.description, 'CM: Escaping');
      expect(first.uploaderName, 'razor-z');
      expect(first.rating, Rating.s);
      expect(first.file, isNull);
      expect(
        first.preview,
        'https://t.furaffinity.net/65413735@400-1781992882.jpg',
      );
      // The thumb's own dimensions keep the aspect ratio real.
      expect(first.width, 328);
      expect(first.height, 200);
      expect(first.score, 0);
      // Search pages paginate by `page` parameter, not by URL.
      expect(page.nextUrl, isNull);
    });

    test('feed page links the next sid window', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('feed.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
      expect(
        page.nextUrl,
        'https://furaffinity.net/msg/submissions/new~58873864@72/',
      );
    });

    test('favorites page links the next fav-id URL', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('favorites.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
      expect(
        page.nextUrl,
        'https://furaffinity.net/favorites/tiaamaito/1614183951/next',
      );
    });

    test('duplicate figures dedupe and relative thumbs absolutize', () {
      String figure(String src) =>
          '''
<figure id="sid-123" class="r-general t-image">
  <b><u><a href="/view/123/"><img src="$src"></a></u></b>
  <figcaption>
    <p><a href="/view/123/">Title</a></p>
    <p><a href="/user/someauthor/">SomeAuthor</a></p>
  </figcaption>
</figure>''';
      final page = furAffinityListPage(
        furAffinityParseHtml(
          '${figure('/thumbs/123.jpg')}${figure('//t.furaffinity.net/123.jpg')}',
        ),
        baseUrl: baseUrl,
      );
      expect(page.posts, hasLength(1));
      expect(
        page.posts.single.preview,
        'https://www.furaffinity.net/thumbs/123.jpg',
      );
    });

    test('gallery page parses its figures', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('gallery.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
    });
  });

  group('user page', () {
    late User user;

    setUpAll(() {
      user = furAffinityUserPage(
        furAffinityParseHtml(loadFixture('user.html')),
        name: 'terriniss',
      );
    });

    test('maps the name, avatar and title', () {
      expect(user.name, 'terriniss');
      expect(user.id, 0);
      expect(
        user.avatarUrl,
        'https://a.furaffinity.net/1616615925/terriniss.gif',
      );
      expect(user.stats?.levelString, 'Digital Artist');
      expect(user.about?.bio, isNotNull);
    });

    test('maps the join date and stats', () {
      final DateTime? joined = user.stats?.createdAt;
      expect(joined, isNotNull);
      expect(joined!.year, 2015);
      expect(joined.month, 4);
      expect(joined.day, 28);
      expect(joined.hour, 9);
      expect(joined.minute, 45);
      expect(user.stats?.postUploadCount, 1175);
      expect(user.stats?.favoriteCount, 25695);
      expect(user.stats?.commentCount, 4868);
    });
  });

  group('login state and challenge', () {
    test('logged-in page names the signed-in user', () {
      final ({String username, String displayUsername})? user =
          furAffinityLoggedInUser(
            furAffinityParseHtml(loadFixture('loggedin.html')),
          );
      expect(user?.username, 'furrycount');
      expect(user?.displayUsername, 'Furrycount');
    });

    test('logged-out page names nobody', () {
      expect(
        furAffinityLoggedInUser(
          furAffinityParseHtml(loadFixture('loggedout.html')),
        ),
        isNull,
      );
    });

    test('the avatar fallback names the user without the mobile nav', () {
      // The logged-in avatar (the selector FAAPI and FAFeed both
      // use for login state): its enclosing link is /user/<name>/
      // and its alt text is the display name.
      const String html = '''
<html><body>
<div class="menubar"><a href="/user/furrycount"><img class="loggedin_user_avatar avatar" alt="Furrycount" src="//a.furaffinity.net/20260514/furrycount.gif"/></a></div>
</body></html>''';
      final ({String username, String displayUsername})? user =
          furAffinityLoggedInUser(furAffinityParseHtml(html));
      expect(user?.username, 'furrycount');
      expect(user?.displayUsername, 'Furrycount');
    });

    test('the looser mobile-nav shape names the user', () {
      const String html = '''
<html><body>
<div class="mobile-navigation"><div class="aligncenter"><h2><a href="/user/furrycount/">Furrycount</a></h2></div></div>
</body></html>''';
      final ({String username, String displayUsername})? user =
          furAffinityLoggedInUser(furAffinityParseHtml(html));
      expect(user?.username, 'furrycount');
      expect(user?.displayUsername, 'Furrycount');
    });

    test('an avatar without a user link names nobody', () {
      // The alt text alone is only a display name: without the
      // enclosing /user/ link there is no username to trust.
      const String html = '''
<html><body>
<img class="loggedin_user_avatar avatar" alt="Furrycount" src="//a.furaffinity.net/20260514/furrycount.gif"/>
</body></html>''';
      expect(furAffinityLoggedInUser(furAffinityParseHtml(html)), isNull);
    });

    test('challenge page is detected by its markers, not its title', () {
      expect(isFurAffinityChallengeHtml(loadFixture('challenge.html')), isTrue);
      // The challenge title is localized, so it is never matched on.
      expect(
        furAffinitySystemMessage(
          furAffinityParseHtml(loadFixture('challenge.html')),
        ),
        isNull,
      );
    });
  });

  group('search translation', () {
    test('§384 fav:<user> is favourites, never recent search', () {
      expect(furAffinityFavouritesUser('fav:creepygamertip'), 'creepygamertip');
      expect(furAffinityFavouritesUser('fav:me type:music'), 'me');
      expect(furAffinityFavouritesUser('dragon'), isNull);
      expect(furAffinityFavouritesUser('fav:'), isNull);
    });

    test('plain tags become @keywords with all ratings on', () {
      final Map<String, String> params = furAffinitySearchParams('dragon');
      expect(params['q'], '@keywords dragon');
      expect(params['order-by'], 'date');
      expect(params['order-direction'], 'desc');
      expect(params['range'], 'all');
      expect(params['mode'], 'extended');
      expect(params['rating-general'], '1');
      expect(params['rating-mature'], '1');
      expect(params['rating-adult'], '1');
      // The site's form always sends all seven type checkboxes on
      // (round 24 FA diff vs Ceylo).
      expect(params['type-art'], '1');
      expect(params['type-music'], '1');
      expect(params['type-flash'], '1');
      expect(params['type-story'], '1');
      expect(params['type-photo'], '1');
      expect(params['type-poetry'], '1');
      expect(params['type-video'], '1');
    });

    test('rating tokens restrict the checkboxes', () {
      final Map<String, String> params = furAffinitySearchParams(
        'rating:e dragon',
      );
      expect(params['q'], '@keywords dragon');
      expect(params, isNot(containsPair('rating-general', '1')));
      expect(params, isNot(containsPair('rating-mature', '1')));
      expect(params['rating-adult'], '1');
    });

    test('author, exclusion and order tokens are translated', () {
      final Map<String, String> params = furAffinitySearchParams(
        'uploader:annetpeas dragon -cat order:score',
      );
      expect(params['q'], '@lower annetpeas @keywords dragon !cat');
      expect(params['order-by'], 'popularity');
      expect(params['order-direction'], 'desc');
    });

    test('Hot and relevancy orders map to the site sort', () {
      // HotPage sends order:rank alone; HAR 2026-12-10 confirms
      // the site sort is order-by=popularity, descending.
      final hot = furAffinitySearchParams('order:rank');
      expect(hot['q'], '*');
      expect(hot['order-by'], 'popularity');
      expect(hot['order-direction'], 'desc');
      expect(hot['range'], 'all');

      final relevancy = furAffinitySearchParams('dragon order:relevancy');
      expect(relevancy['q'], '@keywords dragon');
      expect(relevancy['order-by'], 'relevancy');
      expect(relevancy['order-direction'], 'desc');

      final newest = furAffinitySearchParams('dragon order:new');
      expect(newest['order-by'], 'date');
      expect(newest['order-direction'], 'desc');
    });

    test('type tokens restrict the type checkboxes', () {
      final reading = furAffinitySearchParams('type:reading dragon');
      expect(reading['q'], '@keywords dragon');
      // Type-only Reading feed: q=* wildcard (not literal 'all'), story+poetry, and with
      // NSFW off the Adult rating checkbox is omitted
      // ephemerally (account settings untouched).
      final feed = furAffinitySearchParams('type:reading', nsfwHidden: true);
      expect(feed['q'], '*');
      expect(feed['type-story'], '1');
      expect(feed['type-poetry'], '1');
      expect(feed['rating-general'], '1');
      expect(feed['rating-mature'], '1');
      expect(feed, isNot(contains('rating-adult')));
      expect(feed['range'], 'all');
      expect(feed['mode'], 'extended');
      expect(reading['type-story'], '1');
      expect(reading['type-poetry'], '1');
      expect(reading, isNot(contains('type-art')));
      expect(reading, isNot(contains('type-music')));
      expect(reading, isNot(contains('type-flash')));
      expect(reading, isNot(contains('type-photo')));
      expect(reading, isNot(contains('type-video')));

      // Image = illustration (type-art) + photography
      // (type-photo) feeds combined, q=* wildcard (not literal 'all') and range=all.
      final image = furAffinitySearchParams('type:image');
      expect(image['q'], '*');
      expect(image['range'], 'all');
      expect(image.keys.where((k) => k.startsWith('type-')).toSet(), {
        'type-art',
        'type-photo',
      });
      final music = furAffinitySearchParams('type:music');
      expect(music.keys.where((k) => k.startsWith('type-')).toSet(), {
        'type-music',
      });
      // Photo feed (Okami's URL): q=* wildcard (not literal 'all'), range=all, photo only.
      final photo = furAffinitySearchParams('type:photo');
      expect(photo['q'], '*');
      expect(photo['range'], 'all');
      expect(photo.keys.where((k) => k.startsWith('type-')).toSet(), {
        'type-photo',
      });
      final web = furAffinitySearchParams('type:web');
      expect(web.keys.where((k) => k.startsWith('type-')).toSet(), {
        'type-flash',
      });
      // Video feed (Okami's URL): q=* wildcard (not literal 'all'), range=all, video only;
      // NSFW off omits rating-adult ephemerally.
      final video = furAffinitySearchParams('type:video', nsfwHidden: true);
      expect(video['q'], '*');
      expect(video['range'], 'all');
      expect(video['order-by'], 'date');
      expect(video['order-direction'], 'desc');
      expect(video['rating-general'], '1');
      expect(video['rating-mature'], '1');
      expect(video, isNot(contains('rating-adult')));
      expect(video.keys.where((k) => k.startsWith('type-')).toSet(), {
        'type-video',
      });
    });

    test('keyword search pagination submits the target page directly', () {
      expect(furAffinitySearchPageParams(1, typeFeed: false), {'page': 1});
      expect(furAffinitySearchPageParams(2, typeFeed: false), {'page': 2});
      expect(furAffinitySearchPageParams(3, typeFeed: false), {'page': 3});
    });

    test('home/type pagination advances with next_page=Next', () {
      expect(furAffinitySearchPageParams(1, typeFeed: true), {'page': 1});
      expect(furAffinitySearchPageParams(2, typeFeed: true), {
        'page': 1,
        'next_page': 'Next',
      });
      expect(furAffinitySearchPageParams(3, typeFeed: true), {
        'page': 2,
        'next_page': 'Next',
      });
    });

    test('score metatags are dropped', () {
      final Map<String, String> params = furAffinitySearchParams(
        'score:>=20 dragon',
      );
      expect(params['q'], '@keywords dragon');
    });
  });

  group('feed pagination (Prev/Next)', () {
    test('middle page follows Next, not Prev', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('feed-middlepage.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
      // The middle page links both windows; the "Prev. 72" link
      // points at new~60097041 (the first page) and "Next 72" at
      // new~57208617. Taking the first href used to send the pager
      // backwards, so page 3 re-fetched page 1.
      expect(
        page.nextUrl,
        'https://furaffinity.net/msg/submissions/new~57208617@72/',
      );
    });

    test('last page has 10 posts and no next window', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('feed-lastpage.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 10);
      // Only a "Prev. 72" link is left; it used to be taken as the
      // next page, so the pager never ended.
      expect(page.nextUrl, isNull);
    });

    test('scraps page links the next numbered page', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('scraps.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts.length, 72);
      expect(page.nextUrl, 'https://furaffinity.net/scraps/tiaamaito/2/');
    });

    test('empty gallery parses with no posts and no next page', () {
      final ({List<Post> posts, String? nextUrl}) page = furAffinityListPage(
        furAffinityParseHtml(loadFixture('gallery-empty.html')),
        baseUrl: baseUrl,
      );
      expect(page.posts, isEmpty);
      expect(page.nextUrl, isNull);
    });
  });

  group('submission pages (new fixtures)', () {
    test('audio submission uses the download file and cover preview', () {
      final ({Post post, String favUrl, bool isFavorited}) parsed =
          furAffinitySubmissionPage(
            furAffinityParseHtml(loadFixture('view-audio.html')),
            id: 57658790,
            baseUrl: baseUrl,
          );
      expect(
        parsed.post.file,
        'https://d.furaffinity.net/download/art/baumarius/music/'
        '1722994974/1722994974.baumarius_fading_light.mp3',
      );
      expect(parsed.post.ext, 'mp3');
      expect(
        parsed.post.preview,
        'https://t.furaffinity.net/57658790@600-1722994974.jpg',
      );
      expect(parsed.post.favCount, 6);
      expect(parsed.post.commentCount, 2);
      expect(parsed.post.tags['general']!.length, 12);
    });

    test('story submissions use the document download as the file', () {
      final text = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view-story-text.html')),
        id: 65390484,
        baseUrl: baseUrl,
      ).post;
      expect(
        text.file,
        'https://d.furaffinity.net/download/art/botsu1x/stories/'
        '1781809267/1781809267.botsu1x_prepared_with_the_fall_out___1_.docx',
      );
      // Writing reads as txt (book/Read) whatever document
      // format FA serves; the file URL keeps the real format.
      expect(text.ext, 'txt');
      expect(text.favCount, 2);
      expect(text.tags['general']!.length, 12);

      final pdf = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view-story-pdf.html')),
        id: 65394772,
        baseUrl: baseUrl,
      ).post;
      expect(
        pdf.file,
        'https://d.furaffinity.net/download/art/vixyyfox/stories/'
        '1781832277/1781832277.vixyyfox_3000_-redfurythings.pdf',
      );
      expect(pdf.ext, 'txt');
      expect(pdf.favCount, 5);
      expect(pdf.commentCount, 8);
      expect(pdf.tags['general']!.length, 7);
    });

    test('video submission uses download file and poster cover', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml('''
<div class="submission-area submission-video">
  <video poster="//t.furaffinity.net/999@600-1.jpg">
    <source src="//d.furaffinity.net/art/someauthor/999/movie.webm">
  </video>
</div>
<a href="//d.furaffinity.net/download/art/someauthor/999/movie.mp4">Download</a>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/999/?key=test">+Fav</a>
<div class="submission-description-text">A video</div>
'''),
        id: 999,
        baseUrl: baseUrl,
      );
      expect(
        parsed.post.file,
        'https://d.furaffinity.net/download/art/someauthor/999/movie.mp4',
      );
      expect(parsed.post.ext, 'mp4');
      expect(parsed.post.preview, 'https://t.furaffinity.net/999@600-1.jpg');
      expect(parsed.post.sample, parsed.post.preview);
      expect(parsed.post.uploaderName, 'someauthor');
    });

    test('embedded video without download reads as web cover', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml('''
<meta property="og:image" content="//t.furaffinity.net/1000@600-1.jpg">
<div class="submission-area submission-video">
  <iframe src="https://www.youtube-nocookie.com/embed/abc123"></iframe>
</div>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/1000/?key=test">+Fav</a>
<div class="submission-description-text">An embed</div>
'''),
        id: 1000,
        baseUrl: baseUrl,
      );
      // Open launches the file externally: the watch page,
      // never the embed URL (YouTube Error 153).
      expect(parsed.post.file, 'https://www.youtube.com/watch?v=abc123');
      expect(parsed.post.ext, 'html');
      expect(parsed.post.preview, 'https://t.furaffinity.net/1000@600-1.jpg');
    });

    test('image submission with an unrelated iframe stays image', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml('''
<div class="submission-area submission-image">
  <img id="submissionImg" data-fullview-src="//d.furaffinity.net/art/someauthor/1002/still.png">
  <iframe src="https://example.com/widget"></iframe>
</div>
<a href="//d.furaffinity.net/download/art/someauthor/1002/still.png">Download</a>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/1002/?key=test">+Fav</a>
<div class="submission-description-text">A still</div>
'''),
        id: 1002,
        baseUrl: baseUrl,
      );
      expect(parsed.post.ext, 'png');
      expect(parsed.post.file, endsWith('/still.png'));
    });

    test('GIF submission keeps gif extension', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml('''
<div class="submission-area submission-image">
  <img id="submissionImg" data-fullview-src="//d.furaffinity.net/art/someauthor/1003/animated.gif">
</div>
<a href="//d.furaffinity.net/download/art/someauthor/1003/animated.gif">Download</a>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/1003/?key=test">+Fav</a>
<div class="submission-description-text">A GIF</div>
'''),
        id: 1003,
        baseUrl: baseUrl,
      );
      expect(parsed.post.ext, 'gif');
      expect(parsed.post.file, endsWith('/animated.gif'));
    });

    test('page content type wins over unrelated detail evidence', () {
      String page({
        required int id,
        required String type,
        required String area,
        required String download,
      }) =>
          '''
<div id="submission_page" class="page-content-type-$type">
  <div class="submission-area $area">
    <img id="submissionImg" data-fullview-src="//d.furaffinity.net/art/someauthor/$id/cover.png">
    <iframe src="https://www.youtube.com/embed/abc123"></iframe>
  </div>
</div>
<a href="//d.furaffinity.net/download/art/someauthor/$id/$download">Download</a>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/$id/?key=test">+Fav</a>
<div class="submission-description-text">Typed</div>
''';
      final image = furAffinitySubmissionPage(
        furAffinityParseHtml(
          page(
            id: 1004,
            type: 'image',
            area: 'submission-image',
            download: 'song.mp3',
          ),
        ),
        id: 1004,
        baseUrl: baseUrl,
      ).post;
      expect(image.ext, 'png');
      expect(image.file, endsWith('/cover.png'));

      final music = furAffinitySubmissionPage(
        furAffinityParseHtml(
          page(
            id: 1005,
            type: 'music',
            area: 'submission-music',
            download: 'song.flac',
          ),
        ),
        id: 1005,
        baseUrl: baseUrl,
      ).post;
      expect(music.ext, 'flac');
      expect(music.file, endsWith('/song.flac'));
      expect(music.preview, endsWith('/cover.png'));

      final flash = furAffinitySubmissionPage(
        furAffinityParseHtml(
          page(
            id: 1006,
            type: 'flash',
            area: 'submission-flash',
            download: 'game.swf',
          ),
        ),
        id: 1006,
        baseUrl: baseUrl,
      ).post;
      expect(flash.ext, 'swf');
      expect(flash.file, endsWith('/game.swf'));
    });

    test('video download found by d-host href without label', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml('''
<div class="submission-area submission-video"></div>
<a href="//d.furaffinity.net/download/art/someauthor/1001/movie.mp4">
  <i></i>
</a>
<div class="submission-description-artist">
  <a href="/user/someauthor/">SomeAuthor</a>
</div>
<a href="/fav/1001/?key=test">+Fav</a>
<div class="submission-description-text">A video</div>
'''),
        id: 1001,
        baseUrl: baseUrl,
      );
      expect(parsed.post.ext, 'mp4');
      expect(parsed.post.file, contains('movie.mp4'));
    });

    test('embed page without download opens as web video (HAR)', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml(
          '<div id="submission_page" class="page-content-type-embed">'
          '<div class="submission-area">'
          '<iframe src="https://drive.google.com/file/d/abc/preview"></iframe>'
          '</div></div>'
          '<div class="submission-description-artist">'
          '<a href="/user/someauthor/">SomeAuthor</a></div>'
          '<a href="/fav/1007/?key=test">+Fav</a>'
          '<div class="submission-description-text">Embedded</div>',
        ),
        id: 1007,
        baseUrl: baseUrl,
      );
      expect(parsed.post.ext, 'html');
      expect(parsed.post.file, contains('drive.google.com'));
    });

    test('parsed nav links: self PREV/FIRST still a sequence (HAR)', () {
      final parsed = furAffinitySubmissionPage(
        furAffinityParseHtml(
          '<div class="submission-area submission-image">'
          '<img id="submissionImg" '
          'data-fullview-src="//d.furaffinity.net/art/anhes/1/cover.jpg">'
          '</div>'
          '<a href="//d.furaffinity.net/art/anhes/1/cover.jpg">Download</a>'
          '<div class="submission-description-artist">'
          '<a href="/user/anhes/">Anhes</a></div>'
          '<a href="/fav/23519545/?key=test">+Fav</a>'
          '<div class="submission-description-text">'
          '<span class="parsed_nav_links">'
          '<a href="/view/23519545">&lt;&lt;&lt; PREV</a> | '
          '<a href="/view/23519545">FIRST</a> | '
          '<a href="/view/23584270">NEXT &gt;&gt;&gt;</a></span>'
          'Chapter cover.</div>'
          '<a href="/gallery/anhes/folder/286861/2017/">'
          '<strong>Art for years</strong> - <span>2017</span></a>',
        ),
        id: 23519545,
        baseUrl: baseUrl,
      );
      expect(parsed.post.pools, [23519545]);
      expect(parsed.post.relationships.parentId, isNull);
      expect(parsed.post.relationships.children, [23584270]);
      expect(
        furAffinityFoldersForPost(23519545).single.title,
        contains('2017'),
      );
    });

    test('my-folders link title drops the (Folder) suffix (HAR)', () {
      final folders = furAffinityFoldersFromDocument(
        furAffinityParseHtml(
          '<a href="/gallery/creepygamertip/folder/934697/Animalidad/">'
          '<h3>Animalidad (Folder)</h3></a>',
        ),
        baseUrl: baseUrl,
      );
      expect(folders.single.title, 'Animalidad');
    });

    test('commented submissions map fav and comment counts', () {
      final comments = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view-comments.html')),
        id: 48519387,
        baseUrl: baseUrl,
      ).post;
      expect(
        comments.file,
        startsWith('https://d.furaffinity.net/art/terriniss/1660265303/'),
      );
      expect(comments.file, endsWith('.jpg'));
      expect(comments.width, 1280);
      expect(comments.height, 603);
      expect(comments.favCount, 27);
      expect(comments.commentCount, 10);

      final hidden = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view-hidden-comment.html')),
        id: 49917619,
        baseUrl: baseUrl,
      ).post;
      expect(hidden.favCount, 24);
      expect(hidden.commentCount, 12);

      final disabled = furAffinitySubmissionPage(
        furAffinityParseHtml(loadFixture('view-disabled-comments.html')),
        id: 52209828,
        baseUrl: baseUrl,
      ).post;
      expect(disabled.favCount, 10);
      expect(disabled.commentCount, 2);
    });
  });

  group('system error/message pages', () {
    test('disabled user reports the site message', () {
      expect(
        furAffinitySystemMessage(
          furAffinityParseHtml(loadFixture('user-disabled.html')),
        ),
        contains('Access has been disabled'),
      );
    });

    test('pending-deletion user reports the site message', () {
      expect(
        furAffinitySystemMessage(
          furAffinityParseHtml(loadFixture('user-pending-deletion.html')),
        ),
        contains('pending deletion'),
      );
    });

    test('unknown user reports the full error body, not the header', () {
      expect(
        furAffinitySystemMessage(
          furAffinityParseHtml(loadFixture('user-system-error.html')),
        ),
        contains('This user cannot be found'),
      );
    });
  });

  group('search page info', () {
    test('empty-query search falls back to recent uploads', () {
      final (
        :displayingRecentUploads,
        :allowedRatings,
      ) = furAffinitySearchPageInfo(
        furAffinityParseHtml(loadFixture('search.html')),
      );
      expect(displayingRecentUploads, isTrue);
      // The fixture was captured on a General-only account: FA
      // renders the Mature/Adult rating checkboxes `disabled`.
      expect(allowedRatings, {Rating.s});
    });
  });

  group('session helpers', () {
    test('a + b cookies mean a session', () {
      expect(
        hasFurAffinitySession({'Cookie': 'a=1; b=2; cf_clearance=3'}),
        isTrue,
      );
      expect(hasFurAffinitySession({'Cookie': 'a=1'}), isFalse);
      expect(hasFurAffinitySession(null), isFalse);
      expect(furAffinitySessionCookies({'cookie': 'a=1; b=2; other=3'}), {
        'a': '1',
        'b': '2',
      });
    });
  });
}
