import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

/// `postPageUrl`: the canonical page URL of a post, per source —
/// the same per-host path shapes the app's link parsers
/// recognise, so a saved URL round-trips through
/// `parsePublishedPostUrl` and the References grid.
void main() {
  group('postPageUrl', () {
    test('Philomena hosts use /images/<id>', () {
      expect(
        postPageUrl(post: samplePost(id: 3942850), host: 'derpibooru.org'),
        'https://derpibooru.org/images/3942850',
      );
      expect(
        postPageUrl(
          post: samplePost(id: 3942850),
          host: 'https://derpibooru.org',
        ),
        'https://derpibooru.org/images/3942850',
      );
      for (final String host in [
        'furbooru.org',
        'ponybooru.org',
        'tantabus.ai',
      ]) {
        expect(
          postPageUrl(post: samplePost(id: 3942850), host: host),
          'https://$host/images/3942850',
        );
      }
    });

    test('e621-family hosts use /posts/<id>', () {
      for (final String host in ['e621.net', 'e926.net', 'blep.art']) {
        expect(
          postPageUrl(post: samplePost(id: 123), host: host),
          'https://$host/posts/123',
        );
      }
      expect(
        postPageUrl(post: samplePost(id: 123), host: 'https://e621.net'),
        'https://e621.net/posts/123',
      );
    });

    test('FurAffinity uses /view/<id>', () {
      expect(
        postPageUrl(post: samplePost(id: 456), host: 'furaffinity.net'),
        'https://www.furaffinity.net/view/456',
      );
    });

    test('manual and stored FurAffinity links use /view/, never /posts/', () {
      expect(
        manualPublishedUrl(host: 'https://furaffinity.net', postId: 67262330),
        'https://www.furaffinity.net/view/67262330',
      );
      expect(
        canonicalHostedPostUrl(
          host: 'https://furaffinity.net',
          path: '/posts/67262330',
        ),
        'https://www.furaffinity.net/view/67262330',
      );
      expect(
        parsePublishedPostUrl(
          'https://www.furaffinity.net/view/67262330/',
        )!.url,
        'https://www.furaffinity.net/view/67262330',
      );
    });

    test('DeviantArt Browse/Copy URL is the exact deviation', () {
      const String exact =
          'https://www.deviantart.com/archemistral/art/'
          'Something-Marshmallow-1410480987';
      final Post post = samplePost(id: 1410480987).copyWith(
        uploaderName: 'archemistral',
        sources: const ['$exact?from=search#comments'],
      );
      expect(postPageUrl(post: post, host: 'https://deviantart.com'), exact);
      expect(
        manualPublishedUrl(host: 'deviantart.com', postId: 1410480987),
        exact,
      );
      final parsed = parsePublishedPostUrl(exact);
      expect(parsed?.host, 'deviantart.com');
      expect(parsed?.postId, 1410480987);
      expect(parsed?.url, exact);
      const String journal =
          'https://www.deviantart.com/jussonic/journal/'
          'MLP-fanmake-cast-lists-part-7-426390434';
      final Post journalPost = samplePost(
        id: 426390434,
      ).copyWith(uploaderName: 'jussonic', sources: const [journal]);
      expect(
        postPageUrl(post: journalPost, host: 'https://deviantart.com'),
        journal,
      );
      expect(parsePublishedPostUrl(journal)?.url, journal);
      final Post noSource = samplePost(
        id: 1410480988,
      ).copyWith(uploaderName: 'archemistral', sources: const []);
      expect(
        postPageUrl(post: noSource, host: 'www.deviantart.com'),
        'https://www.deviantart.com/archemistral/art/1410480988',
      );
    });

    test('Tailspace Browse/Copy URL is the exact post/comic/page', () {
      const String exactPost =
          'https://tailspace.com/artist/JedaySkayVoker/post/4917';
      final Post post = samplePost(id: tailspacePostSyntheticId(4917)).copyWith(
        uploaderName: 'JedaySkayVoker',
        sources: const [
          exactPost,
          'https://tailspace.com/artist/JedaySkayVoker',
        ],
      );
      expect(postPageUrl(post: post, host: 'https://tailspace.com'), exactPost);
      expect(
        manualPublishedUrl(
          host: 'tailspace.com',
          postId: tailspacePostSyntheticId(4917),
        ),
        exactPost,
      );

      const String exactComic =
          'https://tailspace.com/c/A%20Tale%20of%20Tails%20-%20Chapter%208';
      final Post comic = samplePost(
        id: 6056,
      ).copyWith(sources: const [exactComic]);
      expect(postPageUrl(post: comic, host: 'tailspace.com'), exactComic);

      const String exactPage = '$exactComic#page-abc123';
      final Post page = samplePost(
        id: tailspaceChildPostId(6056, 0),
      ).copyWith(sources: const [exactPage]);
      expect(postPageUrl(post: page, host: 'tailspace.com'), exactPage);

      final Post noSource = samplePost(
        id: tailspacePostSyntheticId(4918),
      ).copyWith(uploaderName: 'JedaySkayVoker', sources: const []);
      expect(
        postPageUrl(post: noSource, host: 'tailspace.com'),
        'https://tailspace.com/artist/JedaySkayVoker/post/4918',
      );
    });

    test('Twitter uses the status URL from the post sources', () {
      final Post post = samplePost(
        id: 123456789,
      ).copyWith(sources: const ['https://x.com/someone/status/123456789']);
      expect(
        postPageUrl(post: post, host: 'https://x.com'),
        'https://x.com/someone/status/123456789',
      );
    });

    test('Twitter without a status source falls back to /i/status/<id>', () {
      expect(
        postPageUrl(post: samplePost(id: 123456789), host: 'x.com'),
        'https://x.com/i/status/123456789',
      );
    });

    test('Yerf Copy/Browse go to the artist page', () {
      final Post post = samplePost(id: 2083779749).copyWith(
        file: 'https://yerf.metafur.org/grotabe/work.gif',
        sources: const ['https://yerf.metafur.org/grotabe'],
      );
      expect(
        postPageUrl(post: post, host: 'https://yerf.metafur.org'),
        'https://yerf.metafur.org/grotabe',
      );
      final Post noSource = post.copyWith(sources: const []);
      expect(
        postPageUrl(post: noSource, host: 'yerf.metafur.org'),
        'https://yerf.metafur.org/grotabe',
      );
      final parsed = parsePublishedPostUrl(
        'https://yerf.metafur.org/grotabe/work.gif',
      );
      expect(parsed?.url, 'https://yerf.metafur.org/grotabe');
      expect(
        manualPublishedUrl(host: 'yerf.metafur.org', postId: parsed!.postId!),
        'https://yerf.metafur.org/grotabe',
      );
    });

    test('F-List Browse/Copy URL is the character profile, not root', () {
      final Post post = samplePost(id: 12345).copyWith(
        uploaderName: 'Nick',
        sources: const ['https://www.f-list.net/c/Nick/'],
      );
      expect(
        postPageUrl(post: post, host: 'https://www.f-list.net'),
        'https://www.f-list.net/c/Nick/',
      );
      // Name with spaces, no source: built from the uploader.
      final Post noSource = samplePost(
        id: 12346,
      ).copyWith(uploaderName: 'Greg Knight Dogman', sources: const []);
      expect(
        postPageUrl(post: noSource, host: 'f-list.net'),
        'https://www.f-list.net/c/Greg%20Knight%20Dogman/',
      );
      // Encoded source canonicalises, foreign sources ignored.
      final Post encoded = samplePost(id: 12347).copyWith(
        uploaderName: null,
        sources: const [
          'https://example.com/c/Someone/',
          'https://www.f-list.net/c/Jack%20-/',
        ],
      );
      expect(
        postPageUrl(post: encoded, host: 'www.f-list.net'),
        'https://www.f-list.net/c/Jack%20-/',
      );
      expect(uploaderSearchTag('https://www.f-list.net', 'Nick'), 'user:Nick');
    });

    test('saved URLs round-trip through parsePublishedPostUrl', () {
      for (final (String host, int id) in [
        ('derpibooru.org', 3942850),
        ('e621.net', 123),
        ('blep.art', 123),
        ('furaffinity.net', 456),
      ]) {
        final String url = postPageUrl(
          post: samplePost(id: id),
          host: host,
        );
        final parsed = parsePublishedPostUrl(url);
        expect(parsed, isNotNull);
        expect(parsed!.host, host);
        expect(parsed.postId, id);
        expect(parsed.url, url);
      }
    });
  });
}
