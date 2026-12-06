import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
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

/// db.fursuit.me guest Gallery tests.
///
/// Fixtures in `test/post/data/fixtures/fursuitdb/` are trimmed
/// from live captures (2026-12-06): a `full` browse card (plus
/// the same suit as a `photo` thumb) and the suit 4465 detail
/// (directional + other photos, stats bar, Identity).
void main() {
  setUpAll(initializeTestApp);

  String loadHtml(String name) =>
      File('test/post/data/fixtures/fursuitdb/$name').readAsStringSync();

  String cardHtml(
    int id, {
    String name = 'Suit',
    String owner = 'owner1',
    String species = 'wolf',
    String builder = 'maker1',
    bool photo = true,
  }) => '''
<div class="card-item card-mode-full"><div class="card-thumb"><a href="?c=viewsuit&amp;id=$id">${photo ? '<img src="thumbs/suits/$id/c_${name}123_120.jpg?v=1" alt="$name">' : '<img src="img/site/front.jpg" alt="$name">'}</a></div><div class="card-body"><div class="card-title"><a href="?c=viewsuit&amp;id=$id">$name</a></div><div class="card-meta"><span class="label">Owner</span><span class="value"><a href="?c=viewuser&amp;nick=$owner">$owner</a></span></div><div class="card-meta"><span class="label">Builders</span><span class="value"><a href="?c=browse&amp;fursuit_builders[]=$builder">$builder</a></span></div><div class="card-meta"><span class="label">Species</span><span class="value"><a href="?c=browse&amp;fursuit_species[]=$species">$species</a></span></div></div></div>''';

  String listHtml(List<String> cards, {bool next = false}) =>
      '''
<html><body><div class="card-list browse-list">${cards.join()}</div>
${next ? '<table class="pager"><tr><td><a href="?c=browse&amp;suitlist_start=32" title="next page">next</a></td></tr></table>' : ''}
</body></html>''';

  group('list parsing', () {
    test('maps the captured full card, deduped with its photo thumb', () {
      final result = fursuitDbListPageFromHtml(loadHtml('list-row.html'));
      expect(result.posts, hasLength(1));
      final Post post = result.posts.single;
      expect(post.id, 4465);
      expect(
        post.preview,
        'https://db.fursuit.me/thumbs/suits/4465/c_00124265_120.jpg',
      );
      expect(post.file, 'https://db.fursuit.me/img/suits/4465/00124265.jpg');
      expect(post.sample, post.file);
      expect(post.ext, 'jpg');
      expect(post.rating, Rating.s);
      expect(post.description, '001');
      expect(post.uploaderName, 'arzhurenn');
      expect(post.tags['species'], ['wolf']);
      expect(post.tags['artist'], ['arzhurenn']);
      expect(post.tags['general'], ['wolf']);
      expect(post.sources.first, 'https://db.fursuit.me/?c=viewsuit&id=4465');
      expect(isFursuitDbPartialPost(post), isTrue);
      expect(result.hasNextPage, isFalse);
    });

    test('photo-less suits are skipped, pager next is read', () {
      final result = fursuitDbListPageFromHtml(
        listHtml([cardHtml(1), cardHtml(2, photo: false)], next: true),
      );
      expect(result.posts.map((post) => post.id), [1]);
      expect(result.hasNextPage, isTrue);
    });

    test('names with spaces are URL-encoded in image URLs', () {
      final result = fursuitDbListPageFromHtml(
        listHtml([cardHtml(7, name: '121 Doc')]),
      );
      expect(
        result.posts.single.preview,
        'https://db.fursuit.me/thumbs/suits/7/c_121%20Doc123_120.jpg',
      );
      expect(
        result.posts.single.file,
        'https://db.fursuit.me/img/suits/7/121%20Doc123.jpg',
      );
      expect(
        fursuitDbFullImageUrl('thumbs/suits/9/t_Tofu Civet 129425_70.jpg?v=5'),
        'https://db.fursuit.me/img/suits/9/Tofu%20Civet%20129425.jpg',
      );
      expect(
        fursuitDbFullImageUrl('thumbs/suits/9/c_x_50.jpg'),
        'https://db.fursuit.me/img/suits/9/x.jpg',
      );
    });

    test('tag normalization', () {
      expect(fursuitDbNormalizeTag('red panda'), 'red_panda');
      expect(fursuitDbNormalizeTag('DHC - DontHugCacti'), 'dhc_donthugcacti');
      expect(fursuitDbNormalizeTag('FursuitUP!'), 'fursuitup');
      expect(fursuitDbNormalizeTag('3D eyes'), '3d_eyes');
    });
  });

  group('detail parsing', () {
    test('suit 4465: parent main photo plus child photos', () {
      final List<Post> posts = fursuitDbSuitPostsFromDetailHtml(
        loadHtml('detail-4465.html'),
        id: 4465,
      );
      expect(posts, hasLength(4));
      final Post parent = posts.first;
      // No header in the trimmed fixture: the head (H) slot is
      // the main photo, as on the live page.
      expect(parent.id, 4465);
      expect(parent.file, 'https://db.fursuit.me/img/suits/4465/00124265.jpg');
      expect(parent.createdAt, DateTime(2014, 9, 27));
      expect(parent.updatedAt, DateTime(2014, 9, 27));
      expect(parent.score, 3780);
      expect(parent.rating, Rating.s);
      // The trimmed fixture has no Ownership section; the
      // owner parse is covered by the synthetic test below
      // and by the list-card merge in the client test.
      expect(parent.uploaderName, isNull);
      expect(parent.tags['species'], ['wolf']);
      expect(parent.tags['artist'], ['arzhurenn']);
      expect(parent.description, contains('001'));
      expect(parent.description, contains('black wolf'));
      expect(parent.description, contains('Gender: Male'));
      expect(
        parent.tags.values.expand((tags) => tags),
        isNot(contains('male')),
      );
      expect(isFursuitDbPartialPost(parent), isFalse);
      // Children: F (index 0), R (index 2), Other (index 3).
      expect(parent.relationships.hasChildren, isTrue);
      expect(parent.relationships.children, [
        fursuitDbChildPostId(4465, 0),
        fursuitDbChildPostId(4465, 2),
        fursuitDbChildPostId(4465, 3),
      ]);
      final List<Post> children = posts.skip(1).toList();
      expect(children.map((post) => post.file), [
        'https://db.fursuit.me/img/suits/4465/00124264.jpg',
        'https://db.fursuit.me/img/suits/4465/00124266.jpg',
        'https://db.fursuit.me/img/suits/4465/00124267.jpg',
      ]);
      for (final Post child in children) {
        expect(child.relationships.parentId, 4465);
        expect(child.relationships.children, isEmpty);
        expect(child.createdAt, DateTime(2014, 9, 27));
        expect(fursuitDbDecodeChildPostId(child.id)?.suitId, 4465);
      }
      expect(children.first.description, contains('Photo 1 of 4'));
      // A child id resolves back to that photo.
      final Post resolved = fursuitDbPostFromDetailHtml(
        loadHtml('detail-4465.html'),
        id: 4465,
        photoIndex: 2,
      );
      expect(resolved.id, fursuitDbChildPostId(4465, 2));
      expect(resolved.file, contains('00124266'));
    });

    test('ownership row gives the owner nick', () {
      final String html =
          '${loadHtml('detail-4465.html')}'
          '<div class="view-field-row"><span class="view-label">Owner</span> '
          '<span class="view-value"><a href="?c=viewuser&amp;nick=arzhurenn"> '
          'arzhurenn</a></span></div>';
      final Post parent = fursuitDbPostFromDetailHtml(html, id: 4465);
      expect(parent.uploaderName, 'arzhurenn');
      expect(parent.sources.last, contains('viewuser&nick=arzhurenn'));
    });

    test('child ids never collide with suit ids', () {
      expect(fursuitDbDecodeChildPostId(4465), isNull);
      expect(fursuitDbDecodeChildPostId(5291), isNull);
      expect(fursuitDbDecodeChildPostId(fursuitDbChildPostId(4465, 0)), (
        suitId: 4465,
        photoIndex: 0,
      ));
    });

    test('unavailable detail throws readably', () {
      expect(
        () => fursuitDbPostFromDetailHtml('<html><body>gone</body></html>'),
        throwsA(isA<FursuitDbException>()),
      );
    });

    test('user page reads only the nick, never personal fields', () {
      final User? user = fursuitDbUserFromHtml('''
<html><body><div class="view-fields">
<div class="view-field-row"><span class="view-label">Nick</span><span class="view-value">arzhurenn</span></div>
<div class="view-field-row"><span class="view-label">Birthdate</span><span class="view-value">1990-06-08</span></div>
<div class="view-field-row"><span class="view-label">Country</span><span class="view-value">Nowhere</span></div>
</div></body></html>''', username: 'arzhurenn');
      expect(user?.name, 'arzhurenn');
      expect(user?.about?.bio, isNull);
      expect(
        fursuitDbUserFromHtml('<html></html>', username: 'nobody'),
        isNull,
      );
    });
  });

  group('search translation', () {
    test('empty is browse, words are name, prefixes are filters', () {
      expect(fursuitDbSearchQuery('').kind, FursuitDbQueryKind.browse);
      expect(fursuitDbSearchQuery('bristles').name, 'bristles');
      final query = fursuitDbSearchQuery(
        'species:red_panda maker:dhc_-_donthugcacti owner:some_one wolf',
      );
      expect(query.species, ['red panda']);
      expect(query.builders, ['dhc - donthugcacti']);
      expect(query.owners, ['some one']);
      expect(query.name, 'wolf');
      expect(fursuitDbSearchQuery('builder:x').builders, ['x']);
      expect(fursuitDbSearchQuery('user:x').owners, ['x']);
      expect(fursuitDbSearchQuery('id:4465').suitId, 4465);
      final parent = fursuitDbSearchQuery('parent:4465 order:id');
      expect(parent.kind, FursuitDbQueryKind.children);
      expect(parent.suitId, 4465);
      expect(
        () => fursuitDbSearchQuery('fav:x'),
        throwsA(isA<FursuitDbException>()),
      );
      expect(
        () => fursuitDbSearchQuery('rating:e'),
        throwsA(isA<FursuitDbException>()),
      );
    });

    test('browse parameters: offset arithmetic and filters', () {
      final params = fursuitDbBrowseQueryParameters(
        query: fursuitDbSearchQuery('species:wolf bristles'),
        page: 3,
        limit: 32,
      );
      expect(params['c'], 'browse');
      expect(params['browsemode'], 'full');
      expect(params['suitlist_sort'], 6);
      expect(params['suitlist_sortdesc'], 1);
      expect(params['suitlist_limit'], 32);
      expect(params['suitlist_start'], 64);
      expect(params['filternophoto'], 'y');
      expect(params['fursuit_name'], 'bristles');
      expect(params['fursuit_species[]'], ['wolf']);
    });

    test('links, preset and guest status', () {
      final FursuitDbLink? suit = parseFursuitDbLink(
        'https://db.fursuit.me/index.php?c=viewsuit&id=4465',
      );
      expect(suit?.kind, 'suit');
      expect(suit?.suitId, 4465);
      expect(suit?.url, 'https://db.fursuit.me/?c=viewsuit&id=4465');
      expect(
        parseFursuitDbLink(
          'https://db.fursuit.me/?c=viewuser&nick=arz',
        )?.username,
        'arz',
      );
      expect(parseFursuitDbLink('https://fursuit.me/?c=viewsuit&id=1'), isNull);
      expect(
        parsePublishedPostUrl(
          'https://db.fursuit.me/?c=viewsuit&id=4465',
        )?.host,
        'db.fursuit.me',
      );
      expect(
        manualPublishedUrl(
          host: 'https://db.fursuit.me',
          postId: fursuitDbChildPostId(4465, 2),
        ),
        'https://db.fursuit.me/?c=viewsuit&id=4465',
      );
      expect(
        parseCharacterPublicationLink(
          'https://db.fursuit.me/?c=viewsuit&id=4465',
        )?.kind,
        'fursuitdb',
      );
      expect(uploaderSearchTag('https://db.fursuit.me', 'arz'), 'user:arz');
      final SourcePreset? preset = sourcePresetForHost('https://db.fursuit.me');
      expect(preset?.name, 'Fursuit Database');
      expect(preset?.isFursuitDb, isTrue);
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://db.fursuit.me',
            username: null,
            headers: null,
          ),
        ),
        IdentityStatus.ok,
      );
    });
  });

  group('client', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://db.fursuit.me',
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

    test('home is latest-added browse, offset paged and deduped', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.queryParameters['c'] == 'browse',
          (options) => _html(
            options.uri.queryParameters['suitlist_start'] == '32'
                ? listHtml([cardHtml(2), cardHtml(1)])
                : listHtml([cardHtml(3), cardHtml(2)], next: true),
          ),
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).map((post) => post.id), [3, 2]);
      expect(adapter.requests.first.uri.queryParameters['suitlist_sort'], '6');
      expect(adapter.requests.first.uri.queryParameters['filternophoto'], 'y');
      expect((await client.page(page: 2)).map((post) => post.id), [1]);
      expect(adapter.requests.last.uri.queryParameters['suitlist_start'], '32');
      expect(adapter.requests.last.uri.queryParameters['suitlist_limit'], '32');
    });

    test('search text and prefixes hit the site filters', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.queryParameters['c'] == 'browse',
          (_) => _html(listHtml([cardHtml(1)])),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page(query: {'tags': 'bristles'});
      expect(
        adapter.requests.last.uri.queryParameters['fursuit_name'],
        'bristles',
      );
      await client.page(
        query: {'tags': 'species:red_panda maker:maker1 owner:owner1'},
      );
      final Map<String, List<String>> all =
          adapter.requests.last.uri.queryParametersAll;
      expect(all['fursuit_species[]'], ['red panda']);
      expect(all['fursuit_builders[]'], ['maker1']);
      expect(all['fursuit_owners[]'], ['owner1']);
    });

    test('detail, child get, parent children and byIds', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.queryParameters['c'] == 'browse',
          (_) => _html(loadHtml('list-row.html')),
        ),
        (
          (options) =>
              options.uri.queryParameters['c'] == 'viewsuit' &&
              options.uri.queryParameters['id'] == '4465',
          (_) => _html(loadHtml('detail-4465.html')),
        ),
        (
          (options) => options.uri.queryParameters['id'] == '9999',
          (_) => _html('gone', status: 404),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page();
      final Post parent = await client.get(id: 4465);
      expect(parent.relationships.children, hasLength(3));
      expect(parent.preview, contains('c_00124265_120'));
      final int childId = parent.relationships.children.first;
      final Post child = await client.get(id: childId);
      expect(child.id, childId);
      expect(child.file, contains('00124264'));
      expect(child.relationships.parentId, 4465);
      final List<Post> children = await client.page(
        query: {'tags': 'parent:4465 order:id'},
      );
      expect(children.map((post) => post.id), parent.relationships.children);
      final List<Post> found = await client.byIds(ids: [4465, 9999]);
      expect(found.map((post) => post.id), [4465]);
    });

    test('HTTP errors are readable', () async {
      for (final (int status, String needle) in [
        (404, 'could not find'),
        (403, 'blocked'),
        (429, 'rate-limited'),
        (503, 'HTTP 503'),
      ]) {
        final _FakeAdapter adapter = _FakeAdapter([
          ((_) => true, (_) => _html('error', status: status)),
        ]);
        await expectLater(
          () async => postClient(adapter).page(),
          throwsA(
            isA<FursuitDbException>().having(
              (error) => error.message,
              'message',
              contains(needle),
            ),
          ),
          reason: 'HTTP $status',
        );
      }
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
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.queryParameters['c'] == 'viewsuit',
          (_) => _html(loadHtml('detail-4465.html')),
        ),
        (
          (options) => options.uri.queryParameters['c'] == 'viewuser',
          (_) => _html(
            '<div class="view-field-row"><span class="view-label">Nick</span> '
            '<span class="view-value">arzhurenn</span></div>',
          ),
        ),
        (
          (options) => options.uri.queryParameters['c'] == 'browse',
          (_) => _html(listHtml([cardHtml(1)])),
        ),
      ]);
      final Dio dio = _dio(adapter);
      final Post? post = await fetchFursuitDbPostByLink(
        dio,
        'https://db.fursuit.me/?c=viewsuit&id=4465',
      );
      expect(post?.uploaderName, isNull); // trimmed fixture
      expect(post?.relationships.children, hasLength(3));

      final UserClient users = UserClient(dio: dio, identity: identity);
      final User user = await users.getByName(name: 'arzhurenn');
      expect(user.name, 'arzhurenn');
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
      expect(accounts.fursuitDbAvailable.value, isTrue);
      expect(await accounts.get(), isNull);
      // Guest reads carry browser-navigation headers: the old
      // PHP stack never answered the app's bare phone request.
      final Map<String, dynamic> headers = adapter.requests.last.headers;
      expect(headers['Accept'], contains('text/html'));
      expect(headers['User-Agent'], contains('Mozilla/5.0'));
    });

    test('a failed availability probe marks the dot state false', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((_) => true, (_) => _html('blocked', status: 403)),
      ]);
      final PostClient posts = postClient(adapter);
      final AccountClient accounts = AccountClient(
        dio: _dio(adapter),
        identity: identity,
        traits: posts.traits,
        postsService: posts,
      );
      await expectLater(
        accounts.available(),
        throwsA(isA<FursuitDbException>()),
      );
      expect(accounts.fursuitDbAvailable.value, isFalse);
    });

    test('publication link resolves and tags sync', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.queryParameters['c'] == 'viewsuit',
          (_) => _html(loadHtml('detail-4465.html')),
        ),
      ]);
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        'https://db.fursuit.me/?c=viewsuit&id=4465',
        dio: _dio(adapter),
      );
      expect(resolution, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          resolution as PublicationLinkResolved;
      expect(resolved.host, 'db.fursuit.me');
      expect(resolved.kind, 'fursuitdb');
      expect(publicationPostCoverUrl(resolved.post), contains('/img/suits/'));
    });
  });

  group('guards', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://db.fursuit.me',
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
        () async => TagClient(dio: dio).preview(tags: 'wolf'),
        throwsUnsupportedError,
      );
      await expectLater(
        () async => TagClient(dio: dio).aliases(),
        throwsUnsupportedError,
      );
      expect(await TagClient(dio: dio).autocomplete(search: 'wo'), isEmpty);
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
    Dio(BaseOptions(baseUrl: 'https://db.fursuit.me'))
      ..httpClientAdapter = adapter;

ResponseBody _html(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html'],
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
    return _html('not found', status: 404);
  }

  @override
  void close({bool force = false}) {}
}
