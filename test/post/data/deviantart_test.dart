import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// DeviantArt source tests (guest RSS + oEmbed here; OAuth in
/// `test/shared/data/deviantart_oauth_test.dart`).
///
/// Fixtures in `test/post/data/fixtures/deviantart/`, captured
/// live 2026-12-03 (tokens redacted):
/// - `rss-gallery.xml`: the `okamiarata` gallery RSS, trimmed to
///   its first two deviations (the full feed has 60 items).
/// - `rss-search.xml`: a text search (`sort:time wolf meta:all`),
///   trimmed to its first two results — note the first is from
///   2013, so search results are *not* chronological.
/// - `oembed.json`: the oEmbed response for the first gallery
///   deviation (tags, statistics, 894 px image URL).
///
/// The RSS/oEmbed bases are fixed constants
/// (`backend.deviantart.com`), so — like the Nitter search path —
/// no local-server client test can stand in for them: the client
/// tests below only cover the paths that need no network (empty
/// query, uncached detail, unsupported actions). The search and
/// detail fetches are verified through the pure parsers against
/// these fixtures, and still need a real-device live check (see
/// NEW_SOURCES.md).
void main() {
  setUpAll(() async {
    initializeTestApp();
  });

  String loadXml(String name) =>
      File('test/post/data/fixtures/deviantart/$name').readAsStringSync();

  Map<String, dynamic> loadJson(String name) =>
      jsonDecode(
            File('test/post/data/fixtures/deviantart/$name').readAsStringSync(),
          )
          as Map<String, dynamic>;

  PostClient deviantArtClient() {
    const Identity identity = Identity(
      id: 1,
      host: 'https://deviantart.com',
      username: null,
      headers: null,
    );
    final Dio dio = Dio();
    return PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      ),
      identity: identity,
    );
  }

  group('RSS gallery mapping', () {
    test('maps a gallery feed', () {
      final List<Post> posts = deviantArtRssFeed(loadXml('rss-gallery.xml'));
      expect(posts, hasLength(2));
      final Post post = posts.first;
      expect(post.id, 1320447918);
      expect(post.uploaderName, 'OkamiArata');
      // The RSS description is empty, so the title stands in.
      expect(post.description, 'Our Little Light In A World Of Darkness');
      expect(post.file, contains('dlu5s4u-pre.jpg'));
      expect(post.sample, post.file);
      expect(post.preview, contains('dlu5s4u-300w.jpg'));
      expect(post.width, 894);
      expect(post.height, 894);
      expect(post.ext, 'jpg');
      expect(post.rating, Rating.s);
      // pubDate `Sat, 11 Apr 2026 07:44:48 PDT` -> 14:44:48 UTC.
      expect(post.createdAt, DateTime.utc(2026, 4, 11, 14, 44, 48));
      // No tags, score or counts in the RSS: the detail fills them.
      expect(post.tags, {'general': <String>[]});
      expect(post.score, 0);
      expect(post.favCount, 0);
      expect(post.commentCount, 0);
      expect(post.sources, [
        'https://www.deviantart.com/okamiarata/art/Our-Little-Light-In-A-World-Of-Darkness-1320447918',
      ]);
    });

    test('maps the second gallery item and its dimensions', () {
      final List<Post> posts = deviantArtRssFeed(loadXml('rss-gallery.xml'));
      final Post post = posts[1];
      expect(post.id, 1294497626);
      expect(post.description, 'Okami Arata Badge 2026');
      expect(post.width, 708);
      expect(post.height, 1129);
      // pubDate `Mon, 02 Feb 2026 20:33:33 PST` -> 04:33:33 UTC
      // the next day.
      expect(post.createdAt, DateTime.utc(2026, 2, 3, 4, 33, 33));
    });

    test('maps a search feed (not chronological)', () {
      final List<Post> posts = deviantArtRssFeed(loadXml('rss-search.xml'));
      expect(posts, hasLength(2));
      expect(posts.first.id, 400297325);
      expect(posts.first.uploaderName, 'Featherhaze');
      // Search items carry a real description (unlike the gallery
      // items, whose description is empty and fall back to the
      // title).
      expect(
        posts.first.description,
        startsWith('This is some fan art from my absolute favorite anime'),
      );
      expect(posts.first.createdAt.year, 2013);
      expect(posts[1].id, 635103237);
      expect(posts[1].uploaderName, 'Manzanedo');
    });

    test('throws a readable error on malformed RSS', () {
      expect(
        () => deviantArtRssFeed('<rss><channel><item>'),
        throwsA(isA<FormatException>()),
      );
      expect(() => deviantArtRssFeed(''), throwsA(isA<FormatException>()));
      // Well-formed XML without items is an empty feed, not an
      // error.
      expect(deviantArtRssFeed('<rss><channel></channel></rss>'), isEmpty);
    });

    test('reads the avatar from the first gallery item', () {
      final xml = loadXml('rss-gallery.xml');
      final item = deviantArtFirstRssItem(xml);
      expect(item, isNotNull);
      expect(
        deviantArtAvatarFromRssItem(item!),
        'https://a.deviantart.net/avatars/o/k/okamiarata.png?6',
      );
      expect(deviantArtFirstRssItem(''), isNull);
    });
  });

  group('literature mapping', () {
    test('RSS literature category reads as txt with avatar fallback', () {
      final List<Post> posts = deviantArtRssFeed('''
<rss><channel><item>
<title>Chapter One</title>
<link>https://www.deviantart.com/someauthor/art/Chapter-One-123456789</link>
<pubDate>Sat, 11 Apr 2026 07:44:48 PDT</pubDate>
<media:credit>SomeAuthor</media:credit>
<media:credit>https://a.deviantart.net/avatars/s/o/someauthor.png</media:credit>
<media:rating>nonadult</media:rating>
<media:category label="Literature">literature/fanfiction</media:category>
<media:content url="https://images.example/cover.jpg" width="400" height="600" medium="image"/>
<media:thumbnail url="https://images.example/thumb.jpg" width="300"/>
</item></channel></rss>''');
      expect(posts, hasLength(1));
      final Post post = posts.single;
      expect(post.ext, 'txt');
      expect(post.file, isNull);
      expect(post.preview, 'https://images.example/thumb.jpg');
      expect(post.sample, 'https://images.example/cover.jpg');
      expect(
        authorAvatarFor(host: 'deviantart.com', username: 'SomeAuthor'),
        'https://a.deviantart.net/avatars/s/o/someauthor.png',
      );
    });

    test('API literature category reads as txt with avatar fallback', () {
      final Post? post = deviantArtPostFromApiDeviation({
        'url':
            'https://www.deviantart.com/someauthor/art/Chapter-Two-987654321',
        'title': 'Chapter Two',
        'category': 'Literature',
        'category_path': 'literature/fanfiction',
        'author': {
          'username': 'SomeAuthor',
          'usericon': 'https://a.deviantart.net/avatars/s/o/someauthor.png',
        },
        'content': {'src': 'https://images.example/cover.jpg'},
        'preview': {'src': 'https://images.example/thumb.jpg'},
        'excerpt': 'Once upon a time',
      });
      expect(post, isNotNull);
      expect(post!.ext, 'txt');
      expect(post.file, isNull);
      expect(post.preview, 'https://images.example/thumb.jpg');
      expect(post.sample, 'https://images.example/cover.jpg');
    });

    test('journal URL reads as txt even with a cover', () {
      final List<Post> posts = deviantArtRssFeed('''
<rss><channel><item>
<title>Journal Entry</title>
<link>https://www.deviantart.com/someauthor/journal/Journal-Entry-555000111</link>
<pubDate>Sat, 11 Apr 2026 07:44:48 PDT</pubDate>
<media:credit>SomeAuthor</media:credit>
<media:credit>https://a.deviantart.net/avatars/s/o/someauthor.png</media:credit>
<media:rating>nonadult</media:rating>
<media:content url="https://images.example/cover.jpg" width="400" height="600" medium="image"/>
<media:thumbnail url="https://images.example/thumb.jpg" width="300"/>
</item></channel></rss>''');
      final Post post = posts.single;
      expect(post.ext, 'txt');
      expect(post.file, isNull);
      expect(post.uploaderName, 'SomeAuthor');
      expect(
        post.sources,
        contains(
          'https://www.deviantart.com/someauthor/journal/'
          'Journal-Entry-555000111',
        ),
      );
      final Post? apiPost = deviantArtPostFromApiDeviation({
        'url':
            'https://www.deviantart.com/someauthor/journal/'
            'Journal-Entry-555000111',
        'title': 'Journal Entry',
        'author': {'username': 'SomeAuthor'},
        'content': {'src': 'https://images.example/cover.jpg'},
        'preview': {'src': 'https://images.example/thumb.jpg'},
      });
      expect(apiPost!.ext, 'txt');
      expect(apiPost.file, isNull);
      expect(apiPost.uploaderName, 'SomeAuthor');
    });
  });

  group('video mapping', () {
    test('RSS video content reads as mp4 with poster preview', () {
      final List<Post> posts = deviantArtRssFeed('''
<rss><channel><item>
<title>Risking it with Chrysalis</title>
<link>https://www.deviantart.com/rattlepaw/art/Risking-it-with-Chrysalis-1419064565</link>
<pubDate>Mon, 07 Dec 2026 20:59:17 PST</pubDate>
<media:credit>Rattlepaw</media:credit>
<media:credit>https://a.deviantart.net/avatars/r/a/rattlepaw.jpg</media:credit>
<media:rating>adult</media:rating>
<media:category label="Film &amp; Animation">film</media:category>
<media:content url="https://images.example/poster.jpg" width="1080" height="1080" medium="image"/>
<media:content url="https://cdn.example/movie.mp4?token=x" width="1080" height="1080" medium="video" type="video/mp4"/>
<media:thumbnail url="https://images.example/thumb.jpg" width="300"/>
</item></channel></rss>''');
      final Post post = posts.single;
      expect(post.ext, 'mp4');
      expect(post.file, 'https://cdn.example/movie.mp4?token=x');
      expect(post.preview, 'https://images.example/thumb.jpg');
      expect(post.sample, 'https://images.example/thumb.jpg');
      expect(post.rating, Rating.e);
    });

    test('oEmbed video stays video, not reading', () {
      final Post post = deviantArtPostFromOEmbed(
        {
          'type': 'video',
          'title': 'Risking it with Chrysalis',
          'url': 'https://cdn.example/movie.mp4',
          'thumbnail_url': 'https://images.example/poster.jpg',
          'width': 1080,
          'height': 1080,
          'safety': 'adult',
          'tags': 'chrysalis, video',
        },
        listPost: null,
        canonicalUrl:
            'https://www.deviantart.com/rattlepaw/art/Risking-it-with-Chrysalis-1419064565',
      );
      expect(post.ext, 'mp4');
      expect(post.file, 'https://cdn.example/movie.mp4');
      expect(post.preview, 'https://images.example/poster.jpg');
      expect(post.sample, 'https://images.example/poster.jpg');
    });

    test('API videos array picks best quality with poster', () {
      final Post? post = deviantArtPostFromApiDeviation({
        'url':
            'https://www.deviantart.com/rattlepaw/art/Risking-it-with-Chrysalis-1419064565',
        'title': 'Risking it with Chrysalis',
        'category': 'Film & Animation',
        'category_path': 'film',
        'author': {
          'username': 'Rattlepaw',
          'usericon': 'https://a.deviantart.net/avatars/r/a/rattlepaw.jpg',
        },
        'content': {
          'src': 'https://images.example/poster.jpg',
          'width': 1080,
          'height': 1080,
        },
        'preview': {'src': 'https://images.example/thumb.jpg'},
        'videos': [
          {
            'src': 'https://cdn.example/movie-360.mp4',
            'quality': '360p',
            'filesize': 100,
          },
          {
            'src': 'https://cdn.example/movie-1080.mp4',
            'quality': '1080p',
            'filesize': 200,
          },
        ],
        'is_mature': true,
      });
      expect(post, isNotNull);
      expect(post!.ext, 'mp4');
      expect(post.file, 'https://cdn.example/movie-1080.mp4');
      expect(post.preview, 'https://images.example/thumb.jpg');
      expect(post.sample, 'https://images.example/thumb.jpg');
      expect(post.size, 200);
    });
  });

  group('oEmbed detail mapping', () {
    test('merges tags, stats and dimensions onto the list post', () {
      final Post listPost = deviantArtRssFeed(loadXml('rss-gallery.xml')).first;
      final Post post = deviantArtPostFromOEmbed(
        loadJson('oembed.json'),
        listPost: listPost,
        canonicalUrl: listPost.sources.first,
      );
      expect(post.id, 1320447918);
      expect(post.uploaderName, 'OkamiArata');
      expect(post.description, 'Our Little Light In A World Of Darkness');
      expect(post.tags, {
        'general': [
          'fanart',
          'digitalpainting',
          'bunny',
          'furry',
          'furryart',
          'haru',
          'wolf',
          'beastars',
          'legoshi',
        ],
      });
      expect(post.score, 20);
      expect(post.favCount, 20);
      expect(post.commentCount, 1);
      expect(post.width, 894);
      expect(post.height, 894);
      expect(post.file, contains('dlu5s4u-pre.jpg'));
      expect(post.preview, contains('dlu5s4u-300w.jpg'));
      expect(post.rating, Rating.s);
      // oEmbed pubdate `2026-04-11T07:44:48-07:00` -> 14:44:48 UTC.
      expect(post.createdAt, DateTime.utc(2026, 4, 11, 14, 44, 48));
      expect(post.sources, [listPost.sources.first]);
    });

    test('keeps the RSS file when oEmbed has none', () {
      final Post listPost = deviantArtRssFeed(loadXml('rss-gallery.xml')).first;
      final Post post = deviantArtPostFromOEmbed(
        {'title': 'T', 'tags': '', 'safety': 'mature'},
        listPost: listPost,
        canonicalUrl: listPost.sources.first,
      );
      expect(post.file, listPost.file);
      expect(post.preview, listPost.preview);
      expect(post.tags, {'general': <String>[]});
      expect(post.rating, Rating.q);
    });
    test('tags in list/map shapes and RSS keywords populate', () {
      final Post listPost = deviantArtRssFeed(loadXml('rss-gallery.xml')).first;
      final Post fromList = deviantArtPostFromOEmbed(
        {
          'title': 'T',
          'tags': ['nude', 'anthro'],
          'safety': 'adult',
        },
        listPost: listPost,
        canonicalUrl: listPost.sources.first,
      );
      expect(fromList.tags['general'], ['nude', 'anthro']);
      expect(isDeviantArtPartialPost(listPost), isTrue);
      expect(isDeviantArtPartialPost(fromList), isFalse);
      final Post withMeta = deviantArtPostWithMetadata(listPost, {
        'tags': [
          {'tag_name': 'nude'},
          {'tag_name': 'anthro'},
        ],
      });
      expect(withMeta.tags['general'], ['nude', 'anthro']);
    });
  });

  group('dates, ratings and links', () {
    test('parses RSS pubDates with named and numeric zones', () {
      expect(
        deviantArtParseDate('Sat, 11 Apr 2026 07:44:48 PDT'),
        DateTime.utc(2026, 4, 11, 14, 44, 48),
      );
      expect(
        deviantArtParseDate('Mon, 02 Feb 2026 20:33:33 PST'),
        DateTime.utc(2026, 2, 3, 4, 33, 33),
      );
      expect(
        deviantArtParseDate('Sat, 11 Apr 2026 07:44:48 +0000'),
        DateTime.utc(2026, 4, 11, 7, 44, 48),
      );
      expect(
        deviantArtParseDate('Sat, 11 Apr 2026 07:44:48 -0700'),
        DateTime.utc(2026, 4, 11, 14, 44, 48),
      );
      expect(deviantArtParseDate(null), isNull);
      expect(deviantArtParseDate('not a date'), isNull);
      expect(deviantArtParseDate(''), isNull);
    });

    test('maps ratings, unknown values to explicit', () {
      expect(deviantArtRating('nonadult'), 's');
      expect(deviantArtRating('mature'), 'q');
      expect(deviantArtRating('adult'), 'e');
      expect(deviantArtRating(null), 'e');
      expect(deviantArtRating('something-new'), 'e');
    });

    test('detects DeviantArt hosts', () {
      expect(isDeviantArtHost('https://deviantart.com'), isTrue);
      expect(isDeviantArtHost('https://www.deviantart.com'), isTrue);
      expect(isDeviantArtHost('https://backend.deviantart.com'), isFalse);
      expect(isDeviantArtHost('https://e621.net'), isFalse);
    });

    test('parses deviation and gallery links', () {
      expect(
        parseDeviantArtLink(
          'https://www.deviantart.com/okamiarata/art/'
          'Our-Little-Light-In-A-World-Of-Darkness-1320447918',
        ),
        (
          kind: 'deviation',
          deviationId: 1320447918,
          username: 'okamiarata',
          query: null,
        ),
      );
      expect(parseDeviantArtLink('https://deviantart.com/okamiarata'), (
        kind: 'gallery',
        deviationId: null,
        username: 'okamiarata',
        query: null,
      ));
      // Journal deviations use /journal/, not /art/ (HAR
      // 2026-12-10): same numeric id, canonical URL preserved.
      const String journal =
          'https://www.deviantart.com/jussonic/journal/'
          'MLP-fanmake-cast-lists-part-7-426390434';
      expect(parseDeviantArtLink(journal), (
        kind: 'deviation',
        deviationId: 426390434,
        username: 'jussonic',
        query: null,
      ));
      registerDeviantArtCanonicalUrl(426390434, '$journal?from=search');
      expect(deviantArtCanonicalUrl(426390434), journal);
      expect(
        parseDeviantArtLink('https://www.deviantart.com/search?q=photography'),
        (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'photography',
        ),
      );
      expect(
        parseDeviantArtLink('https://www.deviantart.com/search?q=body+art'),
        (kind: 'search', deviationId: null, username: null, query: 'body art'),
      );
      expect(
        parseDeviantArtLink(
          'https://www.deviantart.com/search?q=artisan+designers',
        ),
        (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'artisan designers',
        ),
      );
      expect(
        parseDeviantArtLink('https://www.deviantart.com/search?q=literature'),
        (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'literature',
        ),
      );
      // fav.me short links carry no recoverable id.
      expect(parseDeviantArtLink('https://fav.me/dlu5s4u'), isNull);
      expect(parseDeviantArtLink('https://e621.net/posts/1'), isNull);
      expect(parseDeviantArtLink('not a link'), isNull);
    });

    test('builds canonical deviation URLs', () {
      expect(
        deviantArtDeviationUrl('okamiarata', 1320447918),
        'https://www.deviantart.com/okamiarata/art/1320447918',
      );
    });
  });

  group('search translation', () {
    test('translates queries to RSS q and gallery lookups', () {
      expect(deviantArtSearchQuery('wolf furry'), (
        q: 'wolf furry',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('user:okamiarata'), (
        q: '',
        galleryUser: 'okamiarata',
      ));
      expect(deviantArtSearchQuery('user:okamiarata wolf'), (
        q: 'by:okamiarata wolf',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('furry order:score rating:s'), (
        q: 'furry',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('furry -cat'), (
        q: 'furry -cat',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('cat ~dog'), (
        q: 'cat dog',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('furry score:>=20 id:123'), (
        q: 'furry',
        galleryUser: null,
      ));
      expect(deviantArtSearchQuery('order:score'), (q: '', galleryUser: null));
    });

    test('expands Image to Okami image category searches', () {
      expect(deviantArtHasImageType('type:image'), isTrue);
      expect(deviantArtHasImageType('wolf'), isFalse);
      expect(deviantArtImageSearchQueries('type:image'), [
        'photography',
        'body art',
        'artisan designers',
      ]);
      expect(deviantArtImageSearchQueries('wolf type:image'), [
        'wolf photography',
        'wolf body art',
        'wolf artisan designers',
      ]);
      expect(deviantArtImageSearchQueries('user:okamiarata type:image'), [
        'by:okamiarata photography',
        'by:okamiarata body art',
        'by:okamiarata artisan designers',
      ]);
    });

    test('expands Video to the video search', () {
      expect(deviantArtHasVideoType('type:video'), isTrue);
      expect(deviantArtHasVideoType('wolf'), isFalse);
      expect(deviantArtVideoSearchQueries('type:video'), ['video', 'gif']);
      expect(deviantArtVideoSearchQueries('wolf type:video'), [
        'wolf video',
        'wolf gif',
      ]);
      expect(deviantArtVideoSearchQueries('user:rattlepaw type:video'), [
        'by:rattlepaw video',
        'by:rattlepaw gif',
      ]);
    });

    test('expands Reading to literature and journal searches', () {
      expect(deviantArtHasReadingType('type:reading'), isTrue);
      expect(deviantArtHasReadingType('wolf'), isFalse);
      expect(deviantArtReadingSearchQueries('type:reading'), [
        'literature',
        'journal',
      ]);
      expect(deviantArtReadingSearchQueries('wolf type:reading'), [
        'wolf literature',
        'wolf journal',
      ]);
      expect(deviantArtReadingSearchQueries('user:okamiarata type:reading'), [
        'by:okamiarata literature',
        'by:okamiarata journal',
      ]);
      expect(
        parseDeviantArtLink(
          'https://www.deviantart.com/search/journals?q=Something-Marshmallow',
        ),
        (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'Something-Marshmallow type:reading',
        ),
      );
    });
  });

  group('preset and status', () {
    test('has a preset and a green guest status', () {
      final SourcePreset? preset = sourcePresetForHost(
        'https://deviantart.com',
      );
      expect(preset, isNotNull);
      expect(preset!.name, 'DeviantArt');
      expect(preset.isDeviantArt, isTrue);
      expect(preset.isPhilomena, isFalse);
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://deviantart.com',
            username: null,
            headers: null,
          ),
        ),
        IdentityStatus.ok,
      );
    });
  });

  group('PostClient without network', () {
    test('returns no posts for an empty query with no username', () async {
      final PostClient client = deviantArtClient();
      expect(await client.page(query: {'tags': ''}), isEmpty);
      expect(await client.page(query: {'tags': 'order:score'}), isEmpty);
    });

    test('throws a readable error for an uncached detail', () async {
      final PostClient client = deviantArtClient();
      // An id no fixture/parser test registers: ids from the RSS
      // fixtures land in the canonical-URL registry, and get()
      // would then resolve them live via oEmbed instead of
      // hitting the not-loaded-yet path.
      expect(
        () => client.get(id: 999999999),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('not loaded yet'),
          ),
        ),
      );
    });

    test('throws for unsupported actions', () async {
      final PostClient client = deviantArtClient();
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      // Favourites/fave exist signed in; as guest they fail
      // honestly with the sign-in message, not UnsupportedError.
      expect(
        () => client.favorites(),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      expect(
        () => client.addFavorite(1),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      expect(
        () => client.removeFavorite(1),
        throwsA(isA<DeviantArtSessionExpiredException>()),
      );
      expect(() => client.update(id: 1, data: {}), throwsUnsupportedError);
      // From-the-artist with no artist query is an honest empty
      // list (the section simply does not render), not an error.
      expect(await client.artistRecommendations(id: 1), isEmpty);
    });
  });
}
