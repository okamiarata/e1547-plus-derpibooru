import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

/// §689 Pawchive (Okami 2026-12-18): pawchive.pw
/// Kemono-based creator archive, guest API reads plus
/// optional website session for favorites, NSFW gate,
/// read-only, out of Submit.
void main() {
  group('§689 preset and auth matrix', () {
    test('preset prefilled, guest + web session, no API key', () {
      final preset = sourcePresets.where((p) => p.name == 'Pawchive');
      expect(preset, hasLength(1));
      expect(preset.single.host, 'https://pawchive.pw');
      expect(preset.single.isPawchive, isTrue);
      expect(sourceGuestAllowed('https://pawchive.pw'), isTrue);
      expect(sourceWebsiteSessionOnly('https://pawchive.pw'), isTrue);
      expect(sourceOffersApiKeyField('https://pawchive.pw'), isFalse);
      expect(isPawchiveHost('pawchive.pw'), isTrue);
      expect(isPawchiveHost('https://www.pawpalz.us'), isFalse);
    });

    test('NSFW-classified: hidden while NSFW is off', () {
      expect(isNsfwClassifiedSourceHost('https://pawchive.pw'), isTrue);
      expect(sourceHiddenWhenNsfwOff('https://pawchive.pw'), isTrue);
      expect(
        sourceCategoryForHost('https://pawchive.pw'),
        SourceCategory.general,
      );
    });

    test('out of Submit; heart wired since §870', () {
      const identity = Identity(
        id: 1,
        host: 'https://pawchive.pw',
        username: null,
        headers: null,
      );
      expect(isUploadTargetListed(identity), isFalse);
      expect(supportsPostFavorite('https://pawchive.pw'), isTrue);
    });
  });

  group('§689 query translation', () {
    test('words are text search, metatags dropped', () {
      final query = pawchiveParseQuery('christmas_drawing order:score');
      expect(query.text, 'christmas drawing');
      expect(query.isCreator, isFalse);
    });

    test('creator/artist/user service:id opens creator posts', () {
      for (final token in [
        'creator:patreon:71057711',
        'artist:patreon:71057711',
        'user:fanbox:123',
      ]) {
        final query = pawchiveParseQuery(token);
        expect(query.isCreator, isTrue, reason: token);
      }
      final query = pawchiveParseQuery('creator:patreon:71057711 sketch');
      expect(query.service, 'patreon');
      expect(query.creatorId, '71057711');
      expect(query.text, 'sketch');
    });

    test('service filter and exclusions are native since §872', () {
      final query = pawchiveParseQuery('service:fanbox -sketch');
      expect(query.text, 'service:fanbox -sketch');
    });
  });

  group('§689 post parsing', () {
    final json = <String, dynamic>{
      'id': '178610128',
      'user': '71057711',
      'service': 'patreon',
      'title': 'Christmas drawing',
      'content': '<p>hi <b>people</b></p>',
      'published': '2026-12-18T05:37:32',
      'added': '2026-12-18T06:00:00',
      'file': {'name': 'cover.png', 'path': '/aa/bb/cover.png'},
      'attachments': [
        {'name': 'cover.png', 'path': '/aa/bb/cover.png'},
        {'name': 'page2.jpg', 'path': '/cc/dd/page2.jpg'},
        {'name': 'notes.zip', 'path': '/ee/ff/notes.zip'},
      ],
    };

    test('first media is the post, rest are children', () {
      final built = pawchivePostFromJson(json, creatorName: 'Bugzilla Kun');
      expect(built.post.file, contains('/data/aa/bb/cover.png'));
      expect(built.post.preview, contains('img.pawchive.pw/thumbnail'));
      expect(built.post.ext, 'png');
      expect(built.post.rating, Rating.e);
      expect(built.post.uploaderName, 'Bugzilla Kun');
      expect(built.post.description, contains('Christmas drawing'));
      expect(built.post.description, contains('hi people'));
      expect(
        built.post.sources.single,
        'https://pawchive.pw/patreon/user/71057711/post/178610128',
      );
      expect(built.post.tags['artist'], ['patreon:71057711']);
      expect(built.children, hasLength(1));
      expect(built.children.single.ext, 'jpg');
      expect(built.post.relationships.children, [built.children.single.id]);
      expect(built.children.single.relationships.parentId, built.post.id);
    });

    test('text-only post keeps title/content, no file', () {
      final built = pawchivePostFromJson({
        ...json,
        'file': {'name': '', 'path': ''},
        'attachments': <dynamic>[],
      });
      expect(built.post.file, isNull);
      expect(built.children, isEmpty);
      expect(built.post.description, contains('Christmas drawing'));
    });

    test('rows from bare list and wrapped map', () {
      expect(pawchivePostRows([json]), hasLength(1));
      expect(
        pawchivePostRows({
          'posts': [json],
        }),
        hasLength(1),
      );
      expect(pawchivePostRows(null), isEmpty);
      expect(pawchiveCreatorName({'name': 'Bugzilla Kun'}), 'Bugzilla Kun');
      expect(pawchiveCreatorName({}), isNull);
    });

    test('legacy local filter still matches when built by hand', () {
      final built = pawchivePostFromJson(json);
      expect(
        pawchivePostMatches(
          const PawchiveQuery(serviceFilter: 'patreon'),
          built.post,
        ),
        isTrue,
      );
      expect(
        pawchivePostMatches(
          const PawchiveQuery(serviceFilter: 'fanbox'),
          built.post,
        ),
        isFalse,
      );
      expect(
        pawchivePostMatches(
          const PawchiveQuery(exclusions: ['christmas']),
          built.post,
        ),
        isFalse,
      );
    });
  });

  group('§689 links and prohibited block', () {
    test('post link resolves and registers its ref', () {
      final link = const PawchiveLinkParser().parse(
        'https://pawchive.pw/patreon/user/71057711/post/178610128',
      );
      expect(link, isNotNull);
      expect(link!.host, 'https://pawchive.pw');
      final entry = pawchiveRefForAppId(link.id! as int);
      expect(entry?.ref.service, 'patreon');
      expect(entry?.ref.creatorId, '71057711');
    });

    test('creator link becomes creator search', () {
      final link = const PawchiveLinkParser().parse(
        'https://pawchive.pw/fanbox/user/123',
      );
      expect(link?.query?['tags'], 'creator:fanbox:123');
    });

    test('sexual-minor signals hard-blocked, safe stays', () {
      expect(
        prohibitedSignals(
          host: 'https://pawchive.pw',
          tags: const ['loli'],
          rating: Rating.e,
        ),
        isTrue,
      );
      expect(
        prohibitedSignals(
          host: 'https://pawchive.pw',
          tags: const ['christmas'],
          rating: Rating.e,
        ),
        isFalse,
      );
    });
  });
}
