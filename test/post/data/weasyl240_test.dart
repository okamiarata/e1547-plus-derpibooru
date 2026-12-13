import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§240 Weasyl', () {
    test('parses submission and user links', () {
      expect(
        parseWeasylLink(
          'https://www.weasyl.com/submission/12345/some-title',
        )?.postId,
        12345,
      );
      expect(
        parseWeasylLink('https://weasyl.com/~artist/submissions/77')?.postId,
        77,
      );
      expect(
        parseWeasylLink('https://www.weasyl.com/~artist')?.username,
        'artist',
      );
      expect(parseWeasylLink('https://example.com/submission/1'), isNull);
      expect(isWeasylHost('https://www.weasyl.com'), isTrue);
    });

    test('maps ratings for the local NSFW switch', () {
      expect(weasylRating('general'), Rating.s);
      expect(weasylRating('moderate'), Rating.q);
      expect(weasylRating('mature'), Rating.q);
      expect(weasylRating('explicit'), Rating.e);
    });

    test('maps an API submission to a post', () {
      final Post? post = weasylPostFromSubmission({
        'submitid': 42,
        'title': 'Demo',
        'owner_login': 'artist',
        'rating': 'mature',
        'subtype': 'visual',
        'tags': ['Wolf', 'two words'],
        'media': {
          'submission': [
            {'url': 'https://cdn.example/art.png'},
          ],
          'thumbnail': [
            {'url': '/thumb.jpg'},
          ],
        },
        'posted_at': '2026-12-13T00:00:00Z',
      });
      expect(post, isNotNull);
      expect(post!.id, 42);
      expect(post.uploaderName, 'artist');
      expect(post.rating, Rating.q);
      expect(post.file, 'https://cdn.example/art.png');
      expect(post.preview, 'https://www.weasyl.com/thumb.jpg');
      expect(post.allTags, contains('two_words'));
      expect(post.sources.single, 'https://www.weasyl.com/submission/42');
    });

    test('prohibited rule covers Weasyl sexual-minor content', () {
      final Post post = weasylPostFromSubmission({
        'submitid': 9,
        'rating': 'explicit',
        'tags': ['cub'],
        'media': {
          'submission': [
            {'url': 'https://cdn.example/x.jpg'},
          ],
        },
      })!;
      expect(
        postIsProhibited(host: 'https://www.weasyl.com', post: post),
        isTrue,
      );
    });
  });
}
