import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

/// §678 Yerf VCL (Okami 2026-12-18): vcl.yerf.org
/// img-booru, documented read-only API, guest + optional
/// own API key, Gallery preset, out of Submit.
void main() {
  group('§678 preset and auth matrix', () {
    test('preset prefilled, guest allowed, API key offered', () {
      final preset = sourcePresets.where((p) => p.name == 'Yerf VCL');
      expect(preset, hasLength(1));
      expect(preset.single.host, 'https://vcl.yerf.org');
      expect(preset.single.isYerfVcl, isTrue);
      expect(preset.single.isYerf, isFalse);
      expect(sourceGuestAllowed('https://vcl.yerf.org'), isTrue);
      expect(sourceWebsiteSessionOnly('https://vcl.yerf.org'), isFalse);
      expect(sourceOffersApiKeyField('https://vcl.yerf.org'), isTrue);
      expect(isYerfVclHost('vcl.yerf.org'), isTrue);
      expect(isYerfVclHost('https://yerf.metafur.org'), isFalse);
    });

    test('read-only: out of Submit', () {
      final identity = Identity(
        id: 1,
        host: 'https://vcl.yerf.org',
        username: null,
        headers: null,
      );
      expect(isUploadTargetListed(identity), isFalse);
    });
  });

  group('§678 query translation', () {
    test('tags, artist, exclusions and metatags pass', () {
      expect(
        yerfVclSearchQuery('fox -wolf artist:whootytoo rating:safe'),
        'fox -wolf artist:whootytoo rating:s',
      );
      expect(yerfVclSearchQuery('user:whootytoo'), 'artist:whootytoo');
      expect(yerfVclSearchQuery('uploader:whootytoo'), 'artist:whootytoo');
      expect(yerfVclSearchQuery('order:rank'), 'order:score');
      expect(yerfVclSearchQuery('order:id'), 'order:oldest');
      expect(yerfVclSearchQuery('order:favcount'), 'order:favcount');
      expect(yerfVclSearchQuery(''), '');
    });

    test('fav: documented metatag passes (§680)', () {
      expect(yerfVclSearchQuery('fav:someone'), 'fav:someone');
      expect(yerfVclSearchQuery('favoritedby:someone'), 'fav:someone');
    });
  });

  group('§678 post parsing', () {
    final json = <String, dynamic>{
      'id': 71170858,
      'created_at': '2026-04-21T00:37:01Z',
      'updated_at': '2026-12-18T05:55:43Z',
      'rating': 'safe',
      'score': 3,
      'favorites': 2,
      'uploader': 'image-importer',
      'url': 'https://vcl.yerf.org/post/71170858',
      'parent_id': null,
      'children': [71170859],
      'description': 'hello',
      'tags': {
        'artist': ['whootytoo'],
        'species': ['lynx'],
        'general': ['flannel'],
      },
      'file': {
        'available': true,
        'ext': 'png',
        'width': 1700,
        'height': 1300,
        'size': 458466,
        'urls': {
          'file': 'https://vcl.yerf.org/media/72747371',
          'thumbnail': 'https://vcl.yerf.org/thumbnail/72747371?t=x',
        },
      },
    };

    test('file, thumb, tags by category, rating, source', () {
      final post = yerfVclPostFromJson(json);
      expect(post.id, 71170858);
      expect(post.file, 'https://vcl.yerf.org/media/72747371');
      expect(post.preview, contains('/thumbnail/'));
      expect(post.width, 1700);
      expect(post.tags['artist'], ['whootytoo']);
      expect(post.rating, Rating.s);
      expect(post.favCount, 2);
      expect(post.sources, ['https://vcl.yerf.org/post/71170858']);
      expect(post.relationships.children, [71170859]);
    });

    test('unrated never assumed safe; list answer parses', () {
      final unrated = yerfVclPostFromJson({...json, 'rating': 'unrated'});
      expect(unrated.rating, Rating.e);
      final posts = yerfVclPostsFromJson({
        'items': [json],
        'next_cursor': '71170858',
      });
      expect(posts, hasLength(1));
      expect(yerfVclPostsFromJson({'items': []}), isEmpty);
      expect(yerfVclPostsFromJson(null), isEmpty);
    });

    test('NSFW off hides q/e, safe stays', () {
      final safe = yerfVclPostFromJson(json);
      final explicit = yerfVclPostFromJson({...json, 'rating': 'explicit'});
      expect(
        postHiddenWhenNsfwOff(host: 'https://vcl.yerf.org', post: safe),
        isFalse,
      );
      expect(
        postHiddenWhenNsfwOff(host: 'https://vcl.yerf.org', post: explicit),
        isTrue,
      );
    });

    test('sexual-minor signal hard-blocked, safe stays', () {
      final blocked = yerfVclPostFromJson({
        ...json,
        'rating': 'explicit',
        'tags': {
          'general': ['loli'],
        },
      });
      expect(
        postIsProhibited(host: 'https://vcl.yerf.org', post: blocked),
        isTrue,
      );
      final safe = yerfVclPostFromJson({
        ...json,
        'tags': {
          'general': ['cub'],
        },
      });
      expect(
        postIsProhibited(host: 'https://vcl.yerf.org', post: safe),
        isFalse,
      );
    });
  });

  group('§678 links and errors', () {
    test('post link resolves to Gallery post', () {
      final link = const YerfVclLinkParser().parse(
        'https://vcl.yerf.org/post/71170858',
      );
      expect(link?.id, 71170858);
      expect(link?.host, 'https://vcl.yerf.org');
      expect(
        const YerfVclLinkParser().parse('https://yerf.metafur.org/x'),
        isNull,
      );
    });

    test('API error body becomes an honest message', () {
      expect(
        yerfVclErrorMessage({
          'error': {'code': 'invalid_query', 'message': 'Unknown order.'},
        }, 400),
        'Yerf VCL: Unknown order.',
      );
      expect(yerfVclErrorMessage(null, 429), contains('rate-limiting'));
    });
  });
}
