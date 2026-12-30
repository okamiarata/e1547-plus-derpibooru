import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1179 (Okami 2026-12-30 09:11 CST: «En newgrounds
/// no se actualizan los favoritos al dar like»): the
/// heart is the 5-star vote (§938) but Favorites read
/// only the site's separate fave list (art), and the
/// stored paged query was never invalidated after a
/// like. Now a 5-star vote also submits the favourite
/// form the work page serves (never a guessed route),
/// Favorites merges known 5-star votes over the site
/// list, and a successful like invalidates the
/// Favorites/fav: queries.
void main() {
  setUpAll(initializeTestApp);

  const String pageUrl = 'https://www.newgrounds.com/portal/view/1179';
  String workPage({bool withFaveForm = true, bool already = false}) =>
      '''
<html><head><meta name="csrf-token" content="tok1179"></head><body>
<form method="post" action="/portal/vote/1179">
  <input type="hidden" name="token" value="abc">
  <div class="vote-input"><div class="star-bar">
    ${[for (int v = 1; v <= 10; v++) '<input type="radio" name="vote" value="$v">'].join()}
  </div></div>
</form>
${withFaveForm ? '''
<form method="post" action="/favorites/${already ? 'remove' : 'add'}/1179" class="favorite-form">
  <input type="hidden" name="_token" value="favtok">
  <button type="submit" name="fav" value="1">${already ? 'Remove from favorites' : 'Add to favorites'}</button>
</form>''' : ''}
</body></html>''';

  Post post() => Post(
    id: 1179,
    file: null,
    sample: null,
    preview: null,
    width: 1000,
    height: 1000,
    ext: 'mp4',
    size: 0,
    variants: null,
    tags: const {},
    uploaderId: 0,
    uploaderName: 'artist',
    createdAt: DateTime.utc(2026),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: 'title',
    sources: const [pageUrl],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );

  PostClient clientFor(_FakeAdapter adapter) {
    final Identity identity = const Identity(
      id: 1,
      host: 'https://www.newgrounds.com',
      username: 'okamiarata',
      headers: {'Cookie': 'session=abc'},
    );
    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://www.newgrounds.com'))
          ..httpClientAdapter = adapter;
    return PostClient(
      dio: dio(),
      pools: PoolClient(dio: dio(), identity: identity),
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
  }

  group('favourite form parser', () {
    test('served favourite form is discovered, vote form skipped', () {
      final NewgroundsFavoriteForm? form = newgroundsFavoriteFormFromPageHtml(
        workPage(),
        pageUrl: pageUrl,
      );
      expect(form, isNotNull);
      expect(form!.action, 'https://www.newgrounds.com/favorites/add/1179');
      expect(form.alreadyFavorited, isFalse);
      expect(form.fields, containsPair('_token', 'favtok'));
      expect(form.fields, containsPair('fav', '1'));
    });

    test('remove form reads as already favourited', () {
      final NewgroundsFavoriteForm? form = newgroundsFavoriteFormFromPageHtml(
        workPage(already: true),
        pageUrl: pageUrl,
      );
      expect(form?.alreadyFavorited, isTrue);
    });

    test('no favourite form is null, never guessed', () {
      expect(
        newgroundsFavoriteFormFromPageHtml(
          workPage(withFaveForm: false),
          pageUrl: pageUrl,
        ),
        isNull,
      );
    });
  });

  group('heart vote favourites too', () {
    test('5-star vote submits vote form then favourite form', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((o) => o.method == 'GET', (o) => _html(workPage())),
        ((o) => o.method == 'POST', (o) => _html('ok')),
      ]);
      final PostClient client = clientFor(adapter);
      await client.newgroundsVote(post(), 5);
      final List<String> posts = adapter.requests
          .where((o) => o.method == 'POST')
          .map((o) => o.uri.path)
          .toList();
      expect(posts, ['/portal/vote/1179', '/favorites/add/1179']);
    });

    test('already favourited: no second favourite submit', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((o) => o.method == 'GET', (o) => _html(workPage(already: true))),
        ((o) => o.method == 'POST', (o) => _html('ok')),
      ]);
      final PostClient client = clientFor(adapter);
      await client.newgroundsVote(post(), 5);
      final List<String> posts = adapter.requests
          .where((o) => o.method == 'POST')
          .map((o) => o.uri.path)
          .toList();
      expect(posts, ['/portal/vote/1179']);
    });

    test('no favourite form: vote still lands, no guessed route', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((o) => o.method == 'GET', (o) => _html(workPage(withFaveForm: false))),
        ((o) => o.method == 'POST', (o) => _html('ok')),
      ]);
      final PostClient client = clientFor(adapter);
      await client.newgroundsVote(post(), 5);
      final List<String> posts = adapter.requests
          .where((o) => o.method == 'POST')
          .map((o) => o.uri.path)
          .toList();
      expect(posts, ['/portal/vote/1179']);
    });

    test('favourites merge the 5-star voted work over site list', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (o) => o.uri.path.contains('/favorites/art'),
          (o) => _html('<html><body>no cards</body></html>'),
        ),
        ((o) => o.method == 'GET', (o) => _html(workPage())),
        ((o) => o.method == 'POST', (o) => _html('ok')),
      ]);
      final PostClient client = clientFor(adapter);
      await client.newgroundsVote(post(), 5);
      final List<Post> favourites = await client.favorites(page: 1);
      expect(favourites.map((p) => p.sources.firstOrNull), contains(pageUrl));
    });
  });
}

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
