import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/environment.dart';
import '_support/harness.dart';
import '_support/posts.dart';

/// §926 (Okami 2026-12-22 22:34–22:35 CST, §925 on the
/// phone): every Newgrounds Video tile painted the
/// hide-image icon over its cover, and an Adult-rated
/// movie fell to no-media with the web session active
/// while a Safe one resolved with poster + play.
void main() {
  setUpAll(initializeTestApp);

  group('cover-only partial tiles', () {
    late TestEnvironment env;

    setUp(() async {
      env = await TestEnvironment.start(host: 'https://www.newgrounds.com');
    });

    tearDown(() => env.dispose());

    Future<void> show(WidgetTester tester, Post post) => tester.pumpWidget(
      env.app(
        Scaffold(
          body: PostTileOverlay(post: post, child: const Text('cover')),
        ),
      ),
    );

    Future<void> page(WidgetTester tester, Post post) => tester.pumpWidget(
      env.app(
        Scaffold(
          body: PostImageOverlay(
            post: post,
            builder: (context) => const Text('cover'),
          ),
        ),
      ),
    );

    displayTest('a Newgrounds movie partial paints its cover, '
        'not the unavailable icon', (tester) async {
      const String cover =
          'https://picon.ngfiles.com/1/flash_1069520_card.webp';
      final Post movie = samplePost(
        file: null,
        sample: cover,
        preview: cover,
        ext: 'mp4',
      );

      await show(tester, movie);
      expect(find.text('cover'), findsOneWidget);
      expect(find.byIcon(Icons.hide_image_outlined), findsNothing);
      expect(find.byIcon(Icons.lock), findsNothing);

      await page(tester, movie);
      expect(find.text('cover'), findsOneWidget);
      expect(find.text('Post is unavailable'), findsNothing);

      // No cover at all stays honestly unavailable, and
      // deleted still wins over the cover.
      await show(tester, movie.copyWith(sample: null, preview: null));
      expect(find.text('cover'), findsNothing);
      await show(tester, movie.copyWith(isDeleted: true));
      expect(find.byIcon(Icons.delete), findsOneWidget);
      expect(find.text('cover'), findsNothing);
    });
  });

  group('adult detail legs', () {
    String portalCard(int id, {bool adult = false}) =>
        '<div class="portalsubmission-cell"><a '
        'href="https://www.newgrounds.com/portal/view/$id" '
        'title="portal-$id"><img src="https://picon.ngfiles.com/'
        '1/flash_${id}_card.webp"><h4>portal-$id</h4>'
        '<span>By anim</span>'
        '${adult ? '<div class="rating"><div class="nohue-ngicon-small-rated-a"></div></div>' : ''}'
        '</a></div>';

    PostClient clientFor(_FakeAdapter adapter, {String? cookie}) {
      final Identity identity = Identity(
        id: 1,
        host: 'https://www.newgrounds.com',
        username: null,
        headers: cookie == null ? null : {'cookie': cookie},
      );
      return PostClient(
        dio: Dio()..httpClientAdapter = adapter,
        pools: PoolClient(
          dio: Dio()..httpClientAdapter = adapter,
          identity: identity,
        ),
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

    test('§926 adult movie legs carry the saved session '
        'in the site XHR shape', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        if (path.startsWith('/movies/')) {
          return _body(portalCard(555, adult: true));
        }
        if (path == '/portal/video/555') {
          // Guest shape (no session cookie) is refused
          // like the site's 401; the saved session names
          // the sources.
          final String cookie =
              '${options.headers['cookie'] ?? options.headers['Cookie'] ?? ''}';
          if (!cookie.contains('ng_session=')) {
            return _body('{"error":"unauthorized"}', status: 401);
          }
          return _body(
            '{"sources":{"720":"https://uploads.ungrounded.net/'
            'alternate/1/555.720p.mp4"}}',
          );
        }
        return _body('not found', status: 404);
      });
      final PostClient client = clientFor(
        adapter,
        cookie: 'ng_session=saved-value',
      );

      final Post card = (await client.page(
        query: {'tags': 'type:video'},
      )).single;
      expect(card.rating, Rating.e);
      expect(card.preview, contains('flash_555_card.webp'));

      final Post movie = await client.get(id: card.id);
      expect(movie.file, contains('.720p.mp4'));

      final RequestOptions leg = adapter.requests.firstWhere(
        (r) => r.uri.path == '/portal/video/555',
      );
      expect(leg.headers['X-Requested-With'], 'XMLHttpRequest');
      expect(
        leg.headers['Referer'],
        'https://www.newgrounds.com/portal/view/555',
      );
      expect(
        '${leg.headers['cookie'] ?? leg.headers['Cookie']}',
        contains('ng_session='),
      );
    });

    test('§926 page-minted cookie retries portal/video once', () async {
      int videoCalls = 0;
      final _FakeAdapter adapter = _FakeAdapter((options) {
        final String path = options.uri.path;
        if (path.startsWith('/movies/')) {
          return _body(portalCard(777, adult: true));
        }
        if (path == '/portal/video/777') {
          videoCalls++;
          final String cookie =
              '${options.headers['cookie'] ?? options.headers['Cookie'] ?? ''}';
          if (!cookie.contains('age_confirmed=')) {
            return _body('{"error":"unauthorized"}', status: 401);
          }
          return _body(
            '{"sources":{"720":"https://uploads.ungrounded.net/'
            'alternate/1/777.720p.mp4"}}',
          );
        }
        if (path == '/portal/view/777') {
          // Age-gate page: names no media, mints the
          // confirmation cookie.
          return ResponseBody.fromString(
            '<title>Adult content</title>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html; charset=utf-8'],
              'set-cookie': ['age_confirmed=1; Path=/; HttpOnly'],
            },
          );
        }
        return _body('not found', status: 404);
      });
      final PostClient client = clientFor(
        adapter,
        cookie: 'ng_session=saved-value',
      );

      final Post card = (await client.page(
        query: {'tags': 'type:video'},
      )).single;
      final Post movie = await client.get(id: card.id);
      expect(movie.file, contains('.720p.mp4'));
      expect(videoCalls, 2);
    });

    test('§926 adult no-media without session names the '
        'sign-in it needs', () async {
      final _FakeAdapter adapter = _FakeAdapter((options) {
        if (options.uri.path.startsWith('/movies/')) {
          return _body(portalCard(999, adult: true));
        }
        return _body('unauthorized', status: 401);
      });
      final PostClient client = clientFor(adapter);

      final Post card = (await client.page(
        query: {'tags': 'type:video'},
      )).single;
      await expectLater(
        client.get(id: card.id),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('signed-in web session'),
          ),
        ),
      );
    });
  });

  group('ToonKotsu placeholders', () {
    test('§926 refused Home ends in the honest error, '
        'session cookie rides whatever its key case, and '
        'the WebView refusal is not re-run per route', () async {
      int webViewCalls = 0;
      final WebsiteJsonFetcher? previousFetcher = websiteJsonFetcher;
      final WebsiteDocumentReader? previousReader = websiteDocumentReader;
      websiteJsonFetcher =
          ({required pageUrl, required url, headers = const {}}) async {
            webViewCalls++;
            throw StateError('challenge');
          };
      websiteDocumentReader = ({required host, required url}) async {
        webViewCalls++;
        return '<title>Just a moment</title>';
      };
      addTearDown(() {
        websiteJsonFetcher = previousFetcher;
        websiteDocumentReader = previousReader;
      });

      final _FakeAdapter adapter = _FakeAdapter(
        (options) => _body('blocked', status: 403),
      );
      const Identity identity = Identity(
        id: 1,
        host: 'https://toonkotsu.com',
        username: null,
        // Saved with a capital key: §926 reads it anyway.
        headers: {'Cookie': 'tk-session=saved-value'},
      );
      final PostClient client = PostClient(
        dio: Dio()..httpClientAdapter = adapter,
        pools: PoolClient(
          dio: Dio()..httpClientAdapter = adapter,
          identity: identity,
        ),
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

      await expectLater(
        client.page(query: {'tags': ''}),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('bot check'),
          ),
        ),
      );
      // The saved session rode the first plain attempt.
      expect(
        '${adapter.requests.first.headers['cookie'] ?? adapter.requests.first.headers['Cookie']}',
        contains('tk-session='),
      );
      // Two passes on the first refused route only; the
      // /latest and /api/browse fallbacks skip the
      // remembered refusal instead of stacking minutes
      // of skeleton.
      expect(webViewCalls, 2);
    });
  });
}

ResponseBody _body(String body, {int status = 200}) => ResponseBody.fromString(
  body,
  status,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}
