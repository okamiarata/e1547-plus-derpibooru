import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/app/data/link.dart';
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

/// anthro.art guest Gallery tests.
///
/// Fixtures in `test/post/data/fixtures/anthroart/` are trimmed
/// from live captures (2026-12-06): the `/posts/` list page
/// (pagenumbers + `postsData`/`tagsData` blobs, 2 of 20 items)
/// and the `/p/2570/` detail page (`createPostViewer` JSON +
/// `.p-info` HTML).
void main() {
  setUpAll(initializeTestApp);

  String loadHtml(String name) =>
      File('test/post/data/fixtures/anthroart/$name').readAsStringSync();

  String listHtml(List<Map<String, dynamic>> items, {int active = 1}) {
    final String blob = jsonEncode({
      'token': '',
      'viewerUserId': 0,
      'postsData': items,
    }).replaceAll('/', r'\/');
    return '''
<html><body>
<div class="pagenumbers"><div class="item active">$active</div>
<a href="/posts/?tags=&pageno=$active"><div class="item inactive">${active + 1}</div></a></div>
<script>let postsData = '$blob';</script>
</body></html>''';
  }

  Map<String, dynamic> item(int id, {int isNsfw = 0, int favorites = 0}) => {
    'postId': id,
    'thumbnailUrl':
        'https://anthro-images.nyc3.digitaloceanspaces.com/thumbnails/${4000 + id}-10-hash${id}_325.png',
    'title': 'Post $id',
    'totalComments': 2,
    'totalReblogs': 0,
    'totalFavorites': favorites,
    'showBlur': false,
    'blurCss': '',
    'isFavorite': false,
    'isReblog': false,
    'isNsfw': isNsfw,
  };

  String detailHtml({
    int id = 2570,
    int viewType = 1,
    bool isNsfw = false,
    int favorites = 3,
    int comments = 4,
  }) =>
      '''
<html><body>
<div class="p-info">
  <div class="p-right-box-text">Sep 24th, 2026 @ 3:45AM</div>
  <div class="p-title">free shoes</div>
  <div class="p-by">by <a href="https://www.anthro.art/saucypaws"><span>saucypaws</span></a>
  posted on <a href="https://www.anthro.art/a/sandwichclub">Sandwich Club</a></div>
  <div class="p-description">angel on da wire.....<br /><br />here&#039;s one</div>
</div>
<script>createPostViewer({"postId":$id,"mainImageUrl":"https://anthro-images.nyc3.digitaloceanspaces.com/images/4600-329-Lz5HQ.png","isVideo":false,"videoUrl":"","totalComments":$comments,"totalFavorites":$favorites,"isNsfw":$isNsfw,"viewType":$viewType,"communityDir":"sandwichclub"});</script>
</body></html>''';

  group('list parsing', () {
    test('maps the captured list page with derived full URLs', () {
      final result = anthroArtListPageFromHtml(loadHtml('posts-list.html'));
      expect(result.posts, hasLength(2));
      expect(result.hasNextPage, isTrue);
      final Post post = result.posts.first;
      expect(post.id, 2588);
      expect(
        post.preview,
        'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/thumbnails/4620-10-4g9OG_325.png',
      );
      expect(
        post.file,
        'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/images/4620-10-4g9OG.png',
      );
      expect(post.sample, post.file);
      expect(post.ext, 'png');
      expect(post.rating, Rating.s);
      expect(post.description, 'Chapter 4, Page 39');
      expect(post.uploaderName, isNull);
      expect(post.tags, {'general': <String>[]});
      expect(post.sources, ['https://anthro.art/p/2588/']);
      expect(result.posts[1].favCount, 1);
      expect(result.tags.first, (tag: 'female', total: 471));
      expect(result.tags.map((tag) => tag.tag), contains('wolf'));
    });

    test('isNsfw list items are explicit, others safe', () {
      final result = anthroArtListPageFromHtml(
        listHtml([item(1), item(2, isNsfw: 1)]),
      );
      expect(result.posts[0].rating, Rating.s);
      expect(result.posts[1].rating, Rating.e);
      expect(anthroArtRatingFromIsNsfw(true), Rating.e);
      expect(anthroArtRatingFromIsNsfw(0), Rating.s);
    });

    test('malformed items are skipped, a missing blob throws', () {
      final result = anthroArtListPageFromHtml(
        listHtml([
          item(1),
          {'postId': 'nope'},
          {'thumbnailUrl': 'https://example.com/x_325.png'},
          item(2),
        ]),
      );
      expect(result.posts.map((post) => post.id), [1, 2]);
      expect(
        () => anthroArtListPageFromHtml('<html><body>blocked</body></html>'),
        throwsA(isA<AnthroArtException>()),
      );
    });

    test('last page has no next page', () {
      const String html = '''
<html><body><div class="pagenumbers">
<a href="/posts/?tags=&pageno=114"><div class="item inactive">115</div></a>
<div class="item active">116</div>
<div class="continue next inactive">Next</div></div>
<script>let postsData = '{"postsData":[]}';</script></body></html>''';
      final result = anthroArtListPageFromHtml(html);
      expect(result.posts, isEmpty);
      expect(result.hasNextPage, isFalse);
    });

    test('full URL derivation strips _325 and swaps the folder', () {
      expect(
        anthroArtFullImageUrl(
          'https://anthro-images.nyc3.digitaloceanspaces.com/thumbnails/4600-329-Lz5HQ_325.png',
        ),
        'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/images/4600-329-Lz5HQ.png',
      );
      expect(
        anthroArtFullImageUrl(
          'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/thumbnails/1-2-a_325.jpg',
        ),
        'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/images/1-2-a.jpg',
      );
    });
  });

  group('detail parsing', () {
    test('maps the captured detail page', () {
      final Post post = anthroArtPostFromDetailHtml(
        loadHtml('post-detail.html'),
      );
      expect(post.id, 2570);
      expect(
        post.file,
        'https://anthro-images.nyc3.cdn.digitaloceanspaces.com/images/4600-329-Lz5HQ.png',
      );
      expect(post.rating, Rating.s);
      expect(post.uploaderName, 'saucypaws');
      expect(post.createdAt, DateTime(2026, 9, 24, 3, 45));
      expect(post.description, contains('free shoes'));
      expect(post.description, contains('angel on da wire.....'));
      expect(post.description, contains("here's a little one off"));
      expect(post.description, isNot(contains('Adult (nsfw)')));
      expect(post.tags, {'general': <String>[]});
      expect(post.sources.first, 'https://anthro.art/p/2570/');
    });

    test('viewType tiers map 1=s, 2=q, 3/4/5=e', () {
      expect(anthroArtRatingFromViewType(1), Rating.s);
      expect(anthroArtRatingFromViewType(2), Rating.q);
      expect(anthroArtRatingFromViewType(3), Rating.e);
      expect(anthroArtRatingFromViewType(4), Rating.e);
      expect(anthroArtRatingFromViewType(5), Rating.e);
      for (final (int viewType, Rating rating) in [
        (2, Rating.q),
        (3, Rating.e),
        (4, Rating.e),
        (5, Rating.e),
      ]) {
        final Post post = anthroArtPostFromDetailHtml(
          detailHtml(viewType: viewType, isNsfw: viewType >= 3),
        );
        expect(post.rating, rating, reason: 'viewType $viewType');
      }
    });

    test('detail merges onto the cached list post', () {
      final Post listPost = anthroArtPostFromItem(item(2570, favorites: 1))!;
      final Post post = anthroArtPostFromDetailHtml(
        detailHtml(viewType: 2, favorites: 5, comments: 6),
        listPost: listPost,
      );
      // Rating upgraded from the list's lossy safe to Teen.
      expect(post.rating, Rating.q);
      expect(post.preview, listPost.preview);
      expect(post.favCount, 5);
      expect(post.commentCount, 6);
      expect(post.uploaderName, 'saucypaws');
      expect(post.createdAt, DateTime(2026, 9, 24, 3, 45));
    });

    test('a page without detail JSON is a readable error', () {
      expect(
        () => anthroArtPostFromDetailHtml('<html><body>gone</body></html>'),
        throwsA(isA<AnthroArtException>()),
      );
    });

    test('ordinal dates parse, garbage does not', () {
      expect(
        anthroArtParseDate('Sep 24th, 2026 @ 3:45AM'),
        DateTime(2026, 9, 24, 3, 45),
      );
      expect(
        anthroArtParseDate('Jan 1st, 2027 @ 12:05PM'),
        DateTime(2027, 1, 1, 12, 5),
      );
      expect(anthroArtParseDate('not a date'), isNull);
    });
  });

  group('shared helpers', () {
    test('host, links and URLs normalize', () {
      expect(isAnthroArtHost('https://anthro.art'), isTrue);
      expect(isAnthroArtHost('https://www.anthro.art'), isTrue);
      expect(isAnthroArtHost('anthro.art'), isTrue);
      expect(isAnthroArtHost('https://example.com'), isFalse);
      expect(
        parseAnthroArtLink('https://www.anthro.art/p/2570/')?.postId,
        2570,
      );
      expect(
        parseAnthroArtLink('https://anthro.art/saucypaws/gallery/')?.username,
        'saucypaws',
      );
      expect(parseAnthroArtLink('https://anthro.art/posts/'), isNull);
      expect(parseAnthroArtLink('https://anthro.art/a/sandwichclub'), isNull);
      expect(parseAnthroArtLink('https://e621.net/posts/1'), isNull);
      expect(anthroArtPostUrl(2570), 'https://anthro.art/p/2570/');
      expect(
        anthroArtGalleryUrl('saucypaws'),
        'https://anthro.art/saucypaws/gallery/',
      );
      expect(
        const AnthroArtLinkParser()
            .parse('https://www.anthro.art/p/2570/')
            ?.host,
        'https://anthro.art',
      );
    });

    test('query translation covers home/tags/user/id/rating/fav', () {
      expect(anthroArtSearchQuery('').kind, AnthroArtQueryKind.list);
      expect(anthroArtSearchQuery('wolf').tags, 'wolf');
      expect(anthroArtSearchQuery('user:saucypaws').username, 'saucypaws');
      expect(
        anthroArtSearchQuery('uploader:saucypaws').kind,
        AnthroArtQueryKind.user,
      );
      expect(anthroArtSearchQuery('artist:@saucypaws').username, 'saucypaws');
      expect(anthroArtSearchQuery('id:2570').postId, 2570);
      expect(anthroArtSearchQuery('wolf rating:e').rating, 'e');
      expect(
        () => anthroArtSearchQuery('fav:saucypaws'),
        throwsA(isA<AnthroArtException>()),
      );
      expect(
        () => anthroArtSearchQuery('rating:q'),
        throwsA(isA<AnthroArtException>()),
      );
    });

    test('published/manual/tag links round-trip anthro.art', () {
      final parsed = parsePublishedPostUrl('https://www.anthro.art/p/2570/')!;
      expect(parsed.host, 'anthro.art');
      expect(parsed.postId, 2570);
      expect(parsed.url, 'https://anthro.art/p/2570/');
      expect(
        manualPublishedUrl(host: 'https://www.anthro.art', postId: 2570),
        'https://anthro.art/p/2570/',
      );
      expect(
        parseCharacterPublicationLink('https://anthro.art/p/2570/')?.kind,
        'anthroart',
      );
      expect(
        uploaderSearchTag('https://anthro.art', 'saucypaws'),
        'user:saucypaws',
      );
    });

    test('preset and guest status are complete', () {
      final SourcePreset? preset = sourcePresetForHost('https://anthro.art');
      expect(preset?.name, 'anthro.art');
      expect(preset?.isAnthroArt, isTrue);
      expect(
        identityStatus(
          const Identity(
            id: 1,
            host: 'https://anthro.art',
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
      host: 'https://anthro.art',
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

    test('home is /posts/, page 2 is pageno=1, deduped', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/posts/',
          (options) => _html(
            options.uri.queryParameters['pageno'] == '1'
                ? listHtml([item(2), item(1)])
                : listHtml([item(3), item(2)]),
          ),
        ),
      ]);
      final PostClient client = postClient(adapter);
      expect((await client.page()).map((post) => post.id), [3, 2]);
      expect(adapter.requests.first.uri.queryParameters, isEmpty);
      expect((await client.page(page: 2)).map((post) => post.id), [1]);
      expect(adapter.requests.last.uri.queryParameters['pageno'], '1');
    });

    test('tag search and user gallery hit their endpoints', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/posts/',
          (_) => _html(listHtml([item(1)])),
        ),
        (
          (options) => options.uri.path == '/saucypaws/gallery/',
          (_) => _html(listHtml([item(2)])),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page(query: {'tags': 'wolf'});
      expect(adapter.requests.last.uri.queryParameters['tags'], 'wolf');
      for (final String query in [
        'user:saucypaws',
        'uploader:saucypaws',
        'artist:saucypaws',
      ]) {
        final List<Post> posts = await client.page(query: {'tags': query});
        expect(posts.single.id, 2, reason: query);
        expect(adapter.requests.last.uri.path, '/saucypaws/gallery/');
      }
    });

    test('detail merges rating/counts; byIds skips failures', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/posts/',
          (_) => _html(listHtml([item(2570, favorites: 1)])),
        ),
        (
          (options) => options.uri.path == '/p/2570/',
          (_) => _html(detailHtml(viewType: 2)),
        ),
        (
          (options) => options.uri.path == '/p/9999/',
          (_) => _html('gone', status: 404),
        ),
      ]);
      final PostClient client = postClient(adapter);
      await client.page();
      final Post post = await client.get(id: 2570);
      expect(post.rating, Rating.q);
      expect(post.uploaderName, 'saucypaws');
      expect(post.preview, contains('_325.png'));
      final List<Post> found = await client.byIds(ids: [2570, 9999]);
      expect(found.map((post) => post.id), [2570]);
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
            isA<AnthroArtException>().having(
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
          (options) => options.uri.path == '/p/2570/',
          (_) => _html(detailHtml()),
        ),
        (
          (options) => options.uri.path == '/saucypaws/gallery/',
          (_) => _html(
            '${listHtml([item(1)])}'
            '<img alt="saucypaws" src="https://anthro-images.nyc3.digitaloceanspaces.com/avatars/467-329-Nd281.png">',
          ),
        ),
        (
          (options) => options.uri.path == '/posts/',
          (_) => _html(listHtml([item(1)])),
        ),
      ]);
      final Dio dio = _dio(adapter);
      final Post? post = await fetchAnthroArtPostByLink(
        dio,
        'https://www.anthro.art/p/2570/',
      );
      expect(post?.uploaderName, 'saucypaws');
      expect(post?.file, contains('/images/4600-329-Lz5HQ.png'));

      final UserClient users = UserClient(dio: dio, identity: identity);
      final User user = await users.getByName(name: 'saucypaws');
      expect(user.name, 'saucypaws');
      expect(user.avatarUrl, contains('.cdn.'));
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

    test('publication link resolves; tag sync is honestly empty', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/p/2570/',
          (_) => _html(detailHtml()),
        ),
      ]);
      final PublicationLinkResolution resolution = await resolvePublicationLink(
        'https://www.anthro.art/p/2570/',
        dio: _dio(adapter),
      );
      expect(resolution, isA<PublicationLinkResolved>());
      final PublicationLinkResolved resolved =
          resolution as PublicationLinkResolved;
      expect(resolved.host, 'anthro.art');
      expect(resolved.kind, 'anthroart');
      expect(publicationPostCoverUrl(resolved.post), contains('/images/'));
    });
  });

  group('guards', () {
    const Identity identity = Identity(
      id: 1,
      host: 'https://anthro.art',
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
    Dio(BaseOptions(baseUrl: 'https://anthro.art'))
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
