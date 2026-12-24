import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §938 (Okami 2026-12-23 20:13–20:14 CST): Newgrounds
/// has no heart-like, it has the 0–5 star vote; the
/// heart equals voting 5 stars on the account. The
/// served HARs are listings only (vote-input CSS:
/// star-bar inputs 1–10, star-blam apart), so the vote
/// form the work page serves is discovered, never a
/// guessed endpoint.
void main() {
  setUpAll(initializeTestApp);

  const String pageUrl = 'https://www.newgrounds.com/portal/view/1069442';
  String votePage({int? checked}) =>
      '''
<html><body>
<form method="post" action="/portal/vote/1069442">
  <input type="hidden" name="token" value="abc">
  <div class="vote-input">
    <div class="star-blam">
      <input type="radio" name="vote" value="0" ${checked == 0 ? 'checked' : ''}>
    </div>
    <div class="star-bar">
      ${[for (int v = 1; v <= 10; v++) '<input type="radio" name="vote" value="$v" ${checked == v ? 'checked' : ''}>'].join()}
    </div>
  </div>
</form>
</body></html>''';

  group('vote form parser', () {
    test('half-star scale 1-10 maps to 0.5-5, blam is 0', () {
      final NewgroundsVoteForm? form = newgroundsVoteFormFromPageHtml(
        votePage(checked: 7),
        pageUrl: pageUrl,
      );
      expect(form, isNotNull);
      expect(form!.action, 'https://www.newgrounds.com/portal/vote/1069442');
      expect(form.currentStars, 3.5);
      expect(form.fieldsFor(5), {'token': 'abc', 'vote': '10'});
      expect(form.fieldsFor(0), {'token': 'abc', 'vote': '0'});
      expect(form.fieldsFor(2.5), {'token': 'abc', 'vote': '5'});
    });

    test('no vote form on the page is null, never guessed', () {
      expect(
        newgroundsVoteFormFromPageHtml(
          '<html><body>Just a moment</body></html>',
          pageUrl: pageUrl,
        ),
        isNull,
      );
    });
  });

  group('client vote', () {
    Post post() => Post(
      id: 42,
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

    PostClient clientFor(_FakeAdapter adapter, {bool signedIn = true}) {
      final Identity identity = Identity(
        id: 1,
        host: 'https://www.newgrounds.com',
        username: signedIn ? 'okamiarata' : null,
        headers: signedIn ? const {'Cookie': 'session=abc'} : null,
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

    test('heart vote submits the served form at 5 stars', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        ((options) => options.method == 'GET', (options) => _html(votePage())),
        ((options) => options.method == 'POST', (options) => _html('ok')),
      ]);
      final PostClient client = clientFor(adapter);
      await client.newgroundsVote(post(), 5);
      final RequestOptions submit = adapter.requests.last;
      expect(submit.uri.path, '/portal/vote/1069442');
      // §975: urlencoded like the site form, not multipart.
      expect(submit.data, containsPair('vote', '10'));
      expect(submit.contentType, Headers.formUrlEncodedContentType);
      expect(
        PostFavoriteState.instance.liked(
          host: 'https://www.newgrounds.com',
          username: 'okamiarata',
          postId: 42,
        ),
        isTrue,
      );
    });

    test('guest vote asks for sign-in, no request', () async {
      final _FakeAdapter adapter = _FakeAdapter([]);
      final PostClient client = clientFor(adapter, signedIn: false);
      await expectLater(
        client.newgroundsVote(post(), 5),
        throwsUnsupportedError,
      );
      expect(adapter.requests, isEmpty);
    });

    test('no form served errors honestly naming the HAR', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.method == 'GET',
          (options) => _html('<html><body>no form</body></html>'),
        ),
      ]);
      final PostClient client = clientFor(adapter);
      await expectLater(
        client.newgroundsVote(post(), 5),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => '${e.message}',
            'message',
            contains('HAR'),
          ),
        ),
      );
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
