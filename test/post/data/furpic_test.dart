import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart' as app_link;
import 'package:e1547/comment/comment.dart';
import 'package:e1547/flag/flag.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/post_link.dart';
import 'package:e1547/studio/data/tag_sync.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/ticket/ticket.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/user/user.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// FurPic Custom Host compatibility tests.
///
/// Fixtures in `test/post/data/fixtures/furpic/` follow the
/// verified live guest JSON shapes captured during research.
/// FurPic deliberately has no preset: it only works as a
/// manually added Custom Host, so the no-preset assertion is
/// part of the contract.
void main() {
  setUpAll(initializeTestApp);

  String load(String name) =>
      File('test/post/data/fixtures/furpic/$name').readAsStringSync();

  group('list and detail parsing', () {
    test('pictures map rating/artist/character/counts', () {
      final result = furPicListPageFromJson(
        jsonDecode(load('pictures-list.json')),
      );
      expect(result.count, 2003);
      expect(result.posts, hasLength(2));

      final Post post = result.posts.first;
      expect(post.id, furPicPostId('383682685672888320'));
      expect(post.rating, Rating.s);
      expect(post.uploaderName, 'Leafia_seirei');
      expect(post.score, 1);
      expect(post.favCount, 1);
      expect(post.commentCount, 0);
      expect(post.file, contains('/md/383682685672888320/'));
      expect(post.preview, contains('/asm/383682685672888320/'));
      expect(post.ext, 'webp');
      expect(post.tags['general'], ['drawing']);
      expect(post.tags['artist'], ['leafia_seirei']);
      expect(post.tags['character'], ['leafia']);
      expect(
        post.sources.first,
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(furPicSnowflakeForId(post.id), '383682685672888320');
    });

    test('fursuiter and photographer credits both kept', () {
      final Post? post = furPicPostFromJson({
        'id': '123456789',
        'mdImage': 'https://example.com/a.webp',
        'authors': [
          {'username': 'photog'},
        ],
        'fursuits': [
          {'nameEn': 'SHINO'},
        ],
        'title': 'Photo',
      });
      expect(post?.description, contains('Fursuiter: SHINO'));
      expect(post?.description, contains('Photographer: photog'));
      expect(post?.tags['fursuiter'], ['shino']);
    });

    test('detail shape parses the same, malformed items skip', () {
      final Post? post = furPicPostFromJson(
        (jsonDecode(load('picture-detail.json')) as Map)
            .cast<String, dynamic>(),
      );
      expect(post?.rating, Rating.s);
      expect(furPicPostFromJson({'id': 'x'}), isNull);
      final result = furPicListPageFromJson({
        'count': 3,
        'results': [
          {'id': 'bad'},
          jsonDecode(load('picture-detail.json')),
          jsonDecode(load('picture-detail.json')),
        ],
      });
      expect(result.posts, hasLength(1));
    });
  });

  group('search translation', () {
    test('home, type, user, character, fursuit, order, id', () {
      expect(furPicSearchQuery('').kind, FurPicQueryKind.list);
      expect(furPicSearchQuery('').type, isNull);
      expect(furPicSearchQuery('type:drawing').type, 'drawing');
      expect(furPicSearchQuery('type:photo').type, 'photo');
      expect(furPicSearchQuery('user:Leafia_seirei').author, 'Leafia_seirei');
      expect(furPicSearchQuery('artist:Leafia').author, 'Leafia');
      expect(furPicSearchQuery('character:Leafia').character, 'Leafia');
      expect(furPicSearchQuery('fursuit:Some_Suit').fursuit, 'Some Suit');
      expect(furPicSearchQuery('order:likes').order, '-likeCount');
      expect(furPicSearchQuery('order:views').order, '-viewCount');
      expect(furPicSearchQuery('rating:s').kind, FurPicQueryKind.list);
      final FurPicSearchQuery byId = furPicSearchQuery('id:383682685672888320');
      expect(byId.kind, FurPicQueryKind.picture);
      expect(byId.snowflake, '383682685672888320');
    });

    test('plain words, tag:, rating:q/e and fav: are honest errors', () {
      for (final String query in [
        'cute_cat',
        'tag:anthro',
        'rating:q',
        'rating:e',
        'fav:leafia',
      ]) {
        expect(
          () => furPicSearchQuery(query),
          throwsA(isA<FurPicException>()),
          reason: query,
        );
      }
    });

    test('host, links, no preset and guest status', () {
      expect(isFurPicHost('https://furpic.net'), isTrue);
      expect(isFurPicHost('furpic.net'), isTrue);
      expect(isFurPicHost('https://www.furpic.net'), isTrue);
      expect(isFurPicHost('https://api.furpic.net'), isFalse);
      expect(isFurPicHost('https://example.com'), isFalse);

      // The contract: compatibility only, never a preset.
      expect(
        sourcePresets.any(
          (preset) =>
              isFurPicHost(preset.host) ||
              preset.name.toLowerCase().contains('furpic'),
        ),
        isFalse,
      );

      const Identity identity = Identity(
        id: 1,
        host: 'https://furpic.net',
        username: null,
        headers: null,
      );
      expect(identityStatus(identity), IdentityStatus.ok);

      final FurPicLink? link = parseFurPicLink(
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(link?.snowflake, '383682685672888320');
      // Lists/profiles/Drive are not post links.
      expect(parseFurPicLink('https://furpic.net/drawings'), isNull);
      expect(parseFurPicLink('https://furpic.net/photos'), isNull);
      expect(parseFurPicLink('https://furpic.net/pictures/notanumber'), isNull);

      final app_link.Link? appLink = const app_link.FurPicLinkParser().parse(
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(appLink?.type, app_link.LinkType.post);
      expect(appLink?.host, 'https://furpic.net');
      expect(appLink?.id, furPicPostId('383682685672888320'));

      expect(
        uploaderSearchTag('https://furpic.net', 'Leafia_seirei'),
        'user:Leafia_seirei',
      );
      final parsed = parsePublishedPostUrl(
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(parsed?.host, 'furpic.net');
      expect(parsed?.postId, furPicPostId('383682685672888320'));
    });
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://furpic.net',
      username: null,
      headers: null,
    );

    PostClient postClient(_FakeAdapter adapter) => PostClient(
      dio: _dio(adapter),
      pools: PoolClient(dio: _dio(adapter), identity: identity),
      traits: ValueNotifier<Traits>(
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

    _FakeAdapter listAdapter({int count = 2003}) => _FakeAdapter([
      (
        (options) => options.uri.path == '/pictures',
        (options) {
          final Map<String, dynamic> data =
              (jsonDecode(load('pictures-list.json')) as Map)
                  .cast<String, dynamic>();
          data['count'] = count;
          return _json(jsonEncode(data));
        },
      ),
      (
        (options) => options.uri.path.startsWith('/pictures/'),
        (_) => _json(load('picture-detail.json')),
      ),
      (
        (options) => options.uri.path == '/users',
        (_) => _json(load('users.json')),
      ),
      (
        (options) => options.uri.path == '/characters',
        (_) => _json(load('characters.json')),
      ),
    ]);

    test('home paginates by offset, deduped, guest JSON only', () async {
      final _FakeAdapter adapter = listAdapter();
      final PostClient client = postClient(adapter);
      final List<Post> first = await client.page();
      expect(first, hasLength(2));
      expect(first.every((post) => post.rating == Rating.s), isTrue);
      // Same ids again on page 2 are deduped across the walk.
      expect(await client.page(page: 2), isEmpty);
      expect(
        adapter.requests.map((options) => options.uri.queryParameters),
        containsAll([
          containsPair('offset', '0'),
          containsPair('offset', '36'),
        ]),
      );
      expect(
        adapter.requests.every(
          (options) =>
              options.uri.host == 'api.furpic.net' && options.method == 'GET',
        ),
        isTrue,
      );
    });

    test('last page is capped by the known total', () async {
      final _FakeAdapter adapter = listAdapter(count: 40);
      final PostClient client = postClient(adapter);
      await client.page();
      await client.page(page: 2);
      final RequestOptions last = adapter.requests.last;
      expect(last.uri.queryParameters['offset'], '36');
      expect(last.uri.queryParameters['limit'], '4');
      // Past the end: no request at all.
      final int before = adapter.requests.length;
      expect(await client.page(page: 3), isEmpty);
      expect(adapter.requests, hasLength(before));
    });

    test('detail, id search, artist and character filters', () async {
      final _FakeAdapter adapter = listAdapter();
      final PostClient client = postClient(adapter);
      await client.page();
      final Post detail = await client.get(
        id: furPicPostId('383682685672888320'),
      );
      expect(detail.sources.first, contains('/pictures/383682685672888320'));
      final List<Post> byId = await client.page(
        query: {'tags': 'id:383682685672888320'},
      );
      expect(byId.single.id, detail.id);
      final List<Post> found = await client.byIds(ids: [detail.id]);
      expect(found.map((post) => post.id), [detail.id]);

      final List<Post> artist = await client.page(
        query: {'tags': 'user:Leafia_seirei'},
      );
      expect(artist, hasLength(2));
      expect(
        adapter.requests.any(
          (options) =>
              options.uri.path == '/pictures' &&
              options.uri.queryParameters['authorId'] ==
                  'a94caad1-fd57-4912-946e-5db85b4fa361',
        ),
        isTrue,
      );

      final List<Post> character = await client.page(
        query: {'tags': 'character:Leafia'},
      );
      expect(character, hasLength(2));
      expect(
        adapter.requests.any(
          (options) =>
              options.uri.queryParameters['characterId'] ==
              '0f308915-494c-40e1-a4d5-21e5a1eabbe6',
        ),
        isTrue,
      );

      // Unknown names resolve to nothing, never a guess.
      expect(await client.page(query: {'tags': 'user:NobodyHere'}), isEmpty);
      // A plain subscribed tag cannot be searched on this
      // source (§224): honest error, never a fake empty list;
      // artist subscriptions (`user:`) work through byTags.
      await expectLater(
        () => client.byTags(tags: ['leafia']),
        throwsA(isA<FurPicException>()),
      );
    });

    test('HTTP errors and write-path refusal', () async {
      for (final (int status, String needle) in [
        (404, 'could not find'),
        (403, 'blocked'),
        (429, 'rate-limited'),
        (503, 'HTTP 503'),
      ]) {
        final _FakeAdapter errorAdapter = _FakeAdapter([
          ((_) => true, (_) => _json('{}', status: status)),
        ]);
        await expectLater(
          () async => postClient(errorAdapter).page(),
          throwsA(
            isA<FurPicException>().having(
              (error) => error.message,
              'message',
              contains(needle),
            ),
          ),
          reason: 'HTTP $status',
        );
      }

      final _FakeAdapter adapter = listAdapter();
      await expectLater(
        () async => furPicJsonGet(
          _dio(adapter),
          'https://api.furpic.net/pictures/1/like',
        ),
        throwsA(isA<FurPicException>()),
      );
      await expectLater(
        () async =>
            furPicJsonGet(_dio(adapter), 'https://api.furpic.net/users/me'),
        throwsA(isA<FurPicException>()),
      );
      await expectLater(
        () async => furPicJsonGet(_dio(adapter), 'https://furpic.net/pictures'),
        throwsA(isA<FurPicException>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('guest writes guard before network', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = postClient(adapter);
      expect(() => client.addFavorite(1), throwsUnsupportedError);
      expect(() => client.removeFavorite(1), throwsUnsupportedError);
      await expectLater(() async => client.favorites(), throwsUnsupportedError);
      expect(
        () => client.vote(id: 1, upvote: true, replace: true),
        throwsUnsupportedError,
      );
      expect(
        () => client.update(id: 1, data: const {}),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => client.artistRecommendations(id: 1),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });

    test('fetch by link, user profile and availability', () async {
      final _FakeAdapter adapter = listAdapter();
      final Dio dio = _dio(adapter);
      final Post? post = await fetchFurPicPostByLink(
        dio,
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(post?.id, furPicPostId('383682685672888320'));
      expect(
        await fetchFurPicPostByLink(dio, 'https://furpic.net/drawings'),
        isNull,
      );

      final UserClient users = UserClient(dio: dio, identity: identity);
      final User user = await users.getByName(name: 'Leafia_seirei');
      expect(user.name, 'Leafia_seirei');
      expect(user.avatarUrl, contains('media.furpic.net/sm/'));
      await expectLater(() async => users.get(id: 1), throwsUnsupportedError);
      await expectLater(() async => users.page(), throwsUnsupportedError);

      final PostClient posts = postClient(adapter);
      final AccountClient accounts = AccountClient(
        dio: dio,
        identity: identity,
        traits: posts.traits,
        postsService: posts,
      );
      await accounts.available();
      expect(await accounts.get(), isNull);
    });

    test('publication link resolves and tags sync parse', () async {
      final _FakeAdapter adapter = listAdapter();
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        'https://furpic.net/pictures/383682685672888320',
        dio: _dio(adapter),
      );
      expect(resolution, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          resolution as PublicationLinkResolved;
      expect(resolved.host, 'furpic.net');
      expect(resolved.kind, 'furpic');

      final parsedSync = parseCharacterPublicationLink(
        'https://furpic.net/pictures/383682685672888320',
      );
      expect(parsedSync?.host, 'furpic.net');
      expect(parsedSync?.kind, 'furpic');
    });
  });

  group('guards', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://furpic.net',
      username: null,
      headers: null,
    );

    test('comments/pools/forum/wiki/tags/flags/tickets/upload', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final Dio dio = _dio(adapter);
      await expectLater(
        () async => CommentClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => PoolClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => PoolClient(dio: dio, identity: identity).get(id: 1),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TopicClient(dio: dio, identity: identity).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => ReplyClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => WikiClient(dio: dio).get(id: 1),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).preview(tags: 'leafia'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).aliases(),
        throwsUnsupportedError,
      );
      expect(await TagClient(dio: dio).autocomplete(search: 'le'), isEmpty);
      await expectLater(
        () async => FlagClient(dio: dio).page(),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => FlagClient(dio: dio).create(1, 'other'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TicketClient(
          dio: dio,
        ).create(type: TicketType.user, item: 1, reason: 'test'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => UploadClient(dio: dio, identity: identity).uploadPhilomena(
          file: MultipartFile.fromString('x', filename: 'x.png'),
          tags: const ['safe'],
        ),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });
  });
}

Dio _dio(_FakeAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://furpic.net'))
      ..httpClientAdapter = adapter;

ResponseBody _json(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final (bool Function(RequestOptions) test, handler) in handlers) {
      if (test(options)) return handler(options);
    }
    return _json('{}', status: 404);
  }

  @override
  void close({bool force = false}) {}
}
