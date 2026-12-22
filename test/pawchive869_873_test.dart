import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §869–§873 Pawchive from Okami's HARs 2026-12-21
/// (home/search-post/search-creator/creators/open-post/
/// open-creator/tags/random/random-post/favourite-post/
/// favourite-creator) + live guest probes. Fixtures are
/// synthetic; no HAR values are copied here.
void main() {
  group('§869 file server, tags string, deferred video', () {
    test('file URL uses the attachment server host', () {
      final built = pawchivePostFromJson({
        'id': '111',
        'user': '222',
        'service': 'patreon',
        'title': 'Synthetic',
        'substring': 'excerpt text',
        'published': '2026-12-21T10:00:00',
        'file': {
          'name': 'cover.png',
          'path': '/1aa/bb/aabbcc.png',
          'server': 'https://n1.pawchive.pw',
        },
        'attachments': <dynamic>[],
      });
      expect(
        built.post.file,
        'https://n1.pawchive.pw/data/1aa/bb/aabbcc.png?f=cover.png',
      );
      expect(built.post.description, contains('excerpt text'));
    });

    test('detail tags Postgres-array string parses', () {
      expect(pawchiveTagsFromJson('{"Dark Urge",Legoshi,"muscle growth"}'), [
        'Dark Urge',
        'Legoshi',
        'muscle growth',
      ]);
      expect(pawchiveTagsFromJson(null), isEmpty);
      expect(
        pawchiveTagsFromJson([
          'a',
          {'name': 'b'},
        ]),
        ['a', 'b'],
      );
      final built = pawchivePostFromJson({
        'id': '111',
        'user': '222',
        'service': 'fanbox',
        'title': 'T',
        'content': '<p>body</p>',
        'tags': '{"Thick Muzzle"}',
        'file': {'name': '', 'path': ''},
        'attachments': <dynamic>[],
      });
      expect(built.post.tags['general'], contains('Thick Muzzle'));
    });

    test('deferred video rides as child with preview tile', () {
      final built = pawchivePostFromJson({
        'id': '111',
        'user': '222',
        'service': 'patreon',
        'title': 'Clip',
        'file': {
          'name': 'thumbnail.jpeg',
          'path': '/33/0d/330d.jpeg',
          'preview_only': true,
        },
        'attachments': [
          {
            'name': 'clip.mp4',
            'deferred': true,
            'temp_download_url': 'https://t.example.invalid/clip.mp4',
          },
        ],
      });
      expect(built.post.ext, 'jpeg');
      expect(built.children, hasLength(1));
      expect(built.children.single.ext, 'mp4');
      expect(built.children.single.file, 'https://t.example.invalid/clip.mp4');
      expect(built.children.single.preview, contains('img.pawchive.pw'));
    });
  });

  group('§870 favourite post write', () {
    test('path shape from HAR, heart shown, session gate', () {
      const ref = PawchiveRef(
        service: 'patreon',
        creatorId: '222',
        postId: '111',
      );
      expect(
        pawchiveFavoritePostPath(ref),
        '/api/v1/favorites/post/patreon/222/111',
      );
      expect(supportsPostFavorite('https://pawchive.pw'), isTrue);
      expect(hasPawchiveSession(null), isFalse);
      expect(hasPawchiveSession({'cookie': 'cookie_consent=yes'}), isFalse);
      expect(hasPawchiveSession({'cookie': 'session_id=guest'}), isFalse);
      expect(hasPawchiveSession({'cookie': 'session_id=abc'}), isTrue);
    });

    test('client wires POST/DELETE, no throwIfPawchive favourite', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains('_pawchiveSetFavorite(postId, favorite: true)'));
      expect(client, contains('_pawchiveSetFavorite(postId, favorite: false)'));
      expect(client, isNot(contains("_throwIfPawchive('Adding")));
      expect(client, isNot(contains("_throwIfPawchive('Removing")));
    });
  });

  group('§871 Artists section, creator search and like', () {
    test('creators parse, filter and site sorts', () {
      final creators = pawchiveCreatorsFromJson([
        {
          'id': '1',
          'name': 'Alpha',
          'service': 'patreon',
          'favorited': 10,
          'updated': '2026-12-20T00:00:00',
          'indexed': '2020-01-01T00:00:00',
        },
        {
          'id': '2',
          'name': 'beta',
          'service': 'fanbox',
          'favorited': 99,
          'updated': '2026-12-21T00:00:00',
          'indexed': '2021-01-01T00:00:00',
        },
        {'id': '', 'name': 'Broken', 'service': 'patreon'},
      ]);
      expect(creators, hasLength(2));
      expect(
        pawchiveFilterCreators(creators).first.name,
        'beta',
        reason: 'Popularity default',
      );
      expect(
        pawchiveFilterCreators(
          creators,
          sort: PawchiveCreatorSort.name,
        ).first.name,
        'Alpha',
      );
      expect(
        pawchiveFilterCreators(creators, service: 'patreon').single.name,
        'Alpha',
      );
      expect(
        pawchiveFilterCreators(creators, query: 'BET').single.name,
        'beta',
      );
      expect(creators.first.iconUrl, 'https://pawchive.pw/icons/patreon/1');
      expect(creators.first.queryToken, 'creator:patreon:1');
    });

    test('creator favourite path + registry + drawer entry', () {
      expect(
        pawchiveFavoriteCreatorPath('fanbox', '42'),
        '/api/v1/favorites/creator/fanbox/42',
      );
      pawchiveRegisterCreator('fanbox', '424242');
      expect(pawchiveCreatorServiceForId(424242), 'fanbox');
      final String nav = File(
        'lib/app/data/navigation.dart',
      ).readAsStringSync();
      expect(nav, contains("path: '/pawchive/artists'"));
      expect(nav, contains('PawchiveArtistsPage'));
      expect(nav, contains("'/pawchive/artists' => 7"));
      final String page = File(
        'lib/post/widget/search/pawchive_artists.dart',
      ).readAsStringSync();
      expect(page, contains('Search creators'));
      expect(page, contains('pawchiveRandomCreatorToken'));
      expect(page, contains('setArtistFollow'));
      final String users = File('lib/user/data/client.dart').readAsStringSync();
      expect(users, contains('pawchiveFavoriteCreatorPath'));
    });
  });

  group('§872 native search syntax and tags', () {
    test('site syntax rides verbatim in q', () {
      final query = pawchiveParseQuery(
        'legoshi "exact phrase" -sketch intitle:wolf '
        'after:2026-01-01 before:2026-06 service:fanbox has:video',
      );
      expect(
        query.text,
        'legoshi "exact phrase" -sketch intitle:wolf '
        'after:2026-01-01 before:2026-06 service:fanbox has:video',
      );
      expect(pawchiveParseQuery('order:score rating:e wolf').text, 'wolf');
    });

    test('tag token and tags page / card parsers', () {
      expect(pawchiveParseQuery('tag:fanarts').tag, 'fanarts');
      expect(pawchiveParseQuery('tag:muscle_growth').tag, 'muscle growth');
      final tags = pawchiveTagsFromHtml(
        '<article><a href="/posts?tag=nsfw">'
        '<span>nsfw</span> <span>566587</span></a></article>'
        '<article><a href="/posts?tag=muscle%20growth">'
        '<span>muscle growth</span> <span>123</span></a></article>',
      );
      expect(tags, hasLength(2));
      expect(tags.first.name, 'nsfw');
      expect(tags.first.count, 566587);
      final cards = pawchiveCardsFromHtml(
        '<article class="post-card post-card--preview" '
        'data-id="111" data-service="patreon" data-user="222">'
        '<a href="/patreon/user/222/post/111">'
        '<header class="post-card__header"> Hello </header>'
        '<img class="post-card__image" '
        'src="https://img.pawchive.pw/thumbnail/data/aa/bb/x.png">'
        '<time datetime="2026-12-21 10:00:00"></time>'
        '</a></article>',
      );
      expect(cards, hasLength(1));
      expect(cards.single.title, 'Hello');
      final post = pawchivePostFromCard(cards.single);
      expect(post.preview, contains('img.pawchive.pw'));
      expect(
        post.sources.single,
        'https://pawchive.pw/patreon/user/222/post/111',
      );
    });
  });

  group('§873 random', () {
    test('order:random parses; client uses site redirects', () {
      expect(pawchiveParseQuery('order:random').random, isTrue);
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains("'\$pawchiveBaseUrl/posts/random'"));
      expect(client, contains("'\$pawchiveBaseUrl/artists/random'"));
      // §886: tag page and Popular share the cards reader.
      expect(client, contains("'/posts'"));
      expect(client, contains("'/posts/popular'"));
      expect(client, contains("'tag': parsed.tag"));
    });
  });
}
