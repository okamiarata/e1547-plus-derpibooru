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

  group('list pages', () {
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

    test('score metatags are dropped', () {
      final Map<String, String> params = furAffinitySearchParams(
        'score:>=20 dragon',
      );
      expect(params['q'], '@keywords dragon');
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
