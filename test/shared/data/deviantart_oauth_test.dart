import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

/// DeviantArt OAuth (public client + PKCE) tests.
///
/// The network half runs against a local stand-in server: the
/// real DeviantArt can only be proven on Okami's phone/account
/// (see DEVIANTART.md). What is pinned here: PKCE vectors, the
/// authorize URL, callback state handling, that no
/// `client_secret` is ever sent, token refresh (expiry + 401),
/// 429 backoff, session persistence shape, API deviation
/// mapping (mature unblur + rating), upload guards and the
/// Sta.sh submit/publish calls.
void main() {
  group('PKCE', () {
    test('S256 challenge matches the RFC 7636 test vector', () {
      expect(
        deviantArtCodeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('verifier is 64 unreserved characters', () {
      final String verifier = deviantArtCodeVerifier();
      expect(verifier.length, 64);
      expect(verifier, matches(RegExp(r'^[A-Za-z0-9\-._~]+$')));
    });

    test('authorize URL carries PKCE and no secret', () {
      final Uri uri = deviantArtAuthorizeUri(
        scopes: deviantArtReadScopes,
        state: 'state-1',
        codeChallenge: 'challenge-1',
      );
      expect(uri.host, 'www.deviantart.com');
      expect(uri.path, '/oauth2/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['client_id'], deviantArtClientId);
      expect(uri.queryParameters['redirect_uri'], deviantArtRedirectUri);
      expect(
        uri.queryParameters['scope'],
        'basic browse gallery collection feed user user.manage',
      );
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters.containsKey('client_secret'), isFalse);
    });
  });

  group('callback flow', () {
    test('matching state completes with the code', () async {
      final flow = DeviantArtOAuthFlow.instance.start(
        scopes: deviantArtReadScopes,
      );
      final String state = flow.authorizeUri.queryParameters['state']!;
      final bool consumed = DeviantArtOAuthFlow.instance.handleCallback(
        Uri.parse('$deviantArtRedirectUri?code=abc&state=$state'),
      );
      expect(consumed, isTrue);
      final callback = await flow.callback;
      expect(callback.code, 'abc');
      expect(callback.scopes, deviantArtReadScopes);
    });

    test('state mismatch fails and never yields a code', () async {
      final flow = DeviantArtOAuthFlow.instance.start(
        scopes: deviantArtReadScopes,
      );
      DeviantArtOAuthFlow.instance.handleCallback(
        Uri.parse('$deviantArtRedirectUri?code=abc&state=wrong'),
      );
      await expectLater(flow.callback, throwsA(isA<DeviantArtException>()));
    });

    test('access_denied reads as cancelled', () async {
      final flow = DeviantArtOAuthFlow.instance.start(
        scopes: deviantArtReadScopes,
      );
      final String state = flow.authorizeUri.queryParameters['state']!;
      DeviantArtOAuthFlow.instance.handleCallback(
        Uri.parse('$deviantArtRedirectUri?error=access_denied&state=$state'),
      );
      await expectLater(
        flow.callback,
        throwsA(predicate((Object e) => e.toString().contains('cancelled'))),
      );
    });

    test('other links are not consumed', () {
      expect(
        DeviantArtOAuthFlow.instance.handleCallback(
          Uri.parse('https://www.deviantart.com/someone/art/x-1'),
        ),
        isFalse,
      );
    });
  });

  group('session headers', () {
    test('round-trips through the identity headers map', () {
      final DeviantArtSession session = DeviantArtSession(
        username: 'okamiarata',
        userId: 'uuid-1',
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.utc(2026, 12, 7, 13),
        scopes: [...deviantArtReadScopes, deviantArtStashScope],
      );
      final DeviantArtSession? restored = deviantArtSessionFromHeaders(
        session.toHeaders(),
      );
      expect(restored?.username, 'okamiarata');
      expect(restored?.canUpload, isTrue);
      expect(hasDeviantArtSession(session.toHeaders()), isTrue);
      expect(
        hasDeviantArtSession(
          clearDeviantArtSessionHeaders(session.toHeaders()),
        ),
        isFalse,
      );
    });

    test('read-only session cannot upload', () {
      final DeviantArtSession session = DeviantArtSession(
        username: 'okamiarata',
        userId: '',
        accessToken: 'access',
        refreshToken: 'refresh',
        expiresAt: DateTime.utc(2026, 12, 7, 13),
        scopes: deviantArtReadScopes,
      );
      expect(session.canUpload, isFalse);
    });
  });

  group('API deviation mapping', () {
    Map<String, dynamic> deviation({bool mature = false}) => {
      'deviationid': 'uuid-123',
      'url': 'https://www.deviantart.com/okamiarata/art/Wolf-987654',
      'title': 'Wolf',
      'is_mature': mature,
      'is_favourited': true,
      'published_time': '1765000000',
      'author': {'username': 'okamiarata'},
      'stats': {'favourites': 12, 'comments': 3},
      'preview': {
        'src': 'https://images-wixmp.example/preview.jpg',
        'width': 400,
        'height': 300,
      },
      'content': {
        'src': 'https://images-wixmp.example/full.jpg',
        'width': 2000,
        'height': 1500,
        'filesize': 123456,
      },
    };

    test('numeric id, full image, counts, uuid registered', () {
      final Post? post = deviantArtPostFromApiDeviation(deviation());
      expect(post?.id, 987654);
      expect(post?.file, 'https://images-wixmp.example/full.jpg');
      expect(post?.preview, 'https://images-wixmp.example/preview.jpg');
      expect(post?.rating, Rating.s);
      expect(post?.isFavorited, isTrue);
      expect(post?.favCount, 12);
      expect(deviantArtDeviationUuid(987654), 'uuid-123');
    });

    test('mature maps to questionable, never safe', () {
      final Post? post = deviantArtPostFromApiDeviation(
        deviation(mature: true),
      );
      expect(post?.rating, Rating.q);
      // The unblurred full image is what the grid/detail show.
      expect(post?.file, contains('full.jpg'));
    });

    test('metadata fills tags and description', () {
      final Post post = deviantArtPostFromApiDeviation(deviation())!;
      final Post merged = deviantArtPostWithMetadata(post, {
        'tags': [
          {'tag_name': 'wolf'},
          {'tag_name': 'furry'},
        ],
        'description': '<p>A wolf.</p>',
        'stats': {'favourites': 13, 'comments': 4},
      });
      expect(merged.tags['general'], ['wolf', 'furry']);
      expect(merged.description, 'A wolf.');
      expect(merged.favCount, 13);
    });
  });

  group('upload guards and mapping', () {
    test('file validation and mature flags', () {
      expect(
        validateDeviantArtUploadFile(fileName: 'art.png', fileSize: 10),
        isNull,
      );
      expect(
        validateDeviantArtUploadFile(fileName: 'art.mp4', fileSize: 10),
        contains('JPG, PNG or GIF'),
      );
      expect(deviantArtMatureFlags('safe').isMature, isFalse);
      expect(deviantArtMatureFlags('questionable').matureLevel, 'moderate');
      expect(deviantArtMatureFlags('explicit').matureLevel, 'strict');
      expect(deviantArtMatureFlags('explicit').matureClassification, [
        'sexual',
      ]);
    });
  });

  group('against a stand-in server', () {
    late HttpServer server;
    late String base;
    final List<({String method, String path, String query, String body})>
    requests = [];
    int tokenCalls = 0;
    int galleryCalls = 0;
    String tokenScope = 'basic browse gallery collection feed user user.manage';
    bool galleryAlwaysFails = false;
    bool watchDeviationsGone = false;
    bool browsePopularGone = false;

    DeviantArtSessionStore storeWith({
      required DateTime expiresAt,
      List<String> scopes = deviantArtReadScopes,
    }) => DeviantArtSessionStore(
      headers: DeviantArtSession(
        username: 'okamiarata',
        userId: 'uuid-1',
        accessToken: 'old-access',
        refreshToken: 'old-refresh',
        expiresAt: expiresAt,
        scopes: scopes,
      ).toHeaders(),
    );

    setUp(() async {
      requests.clear();
      tokenCalls = 0;
      galleryCalls = 0;
      tokenScope = 'basic browse gallery collection feed user user.manage';
      galleryAlwaysFails = false;
      watchDeviationsGone = false;
      browsePopularGone = false;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((HttpRequest request) async {
        final String body = await utf8.decoder.bind(request).join();
        requests.add((
          method: request.method,
          path: request.uri.path,
          query: request.uri.query,
          body: body,
        ));
        final HttpResponse response = request.response;
        void json(Object value, [int status = 200]) {
          response.statusCode = status;
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode(value));
          response.close();
        }

        switch (request.uri.path) {
          case '/oauth2/token':
            tokenCalls++;
            json({
              'access_token': 'new-access-$tokenCalls',
              'refresh_token': 'new-refresh-$tokenCalls',
              'expires_in': 3600,
              'scope': tokenScope,
            });
          case '/api/user/whoami':
            json({'userid': 'uuid-1', 'username': 'okamiarata'});
          case '/api/gallery/all':
            galleryCalls++;
            if (galleryAlwaysFails) {
              json({'error': 'server_error'}, 500);
            } else if (galleryCalls == 1) {
              // First call 401s (dead access token), then 429s
              // once, then answers: refresh + backoff both run.
              json({'error': 'invalid_token'}, 401);
            } else if (galleryCalls == 2) {
              json({'error': 'rate_limit'}, 429);
            } else {
              expect(request.uri.queryParameters['mature_content'], 'true');
              expect(request.uri.queryParameters['with_session'], 'true');
              json({
                'has_more': false,
                'results': [
                  {
                    'deviationid': 'uuid-9',
                    'url': 'https://www.deviantart.com/okamiarata/art/X-42',
                    'title': 'X',
                    'is_mature': true,
                    'author': {'username': 'okamiarata'},
                    'content': {'src': 'https://img.example/full.jpg'},
                  },
                ],
              });
            }
          case '/api/browse/newest':
            // Okami's phone (2026-12-11): Home answered
            // "Api endpoint not found."
            json({'error_description': 'Api endpoint not found.'}, 404);
          case '/api/browse/popular':
            if (browsePopularGone) {
              // Phone 2026-12-11 (All chip): popular is
              // retired too; the Gallery Home caller then
              // falls back to guest RSS.
              json({'error_description': 'Api endpoint not found.'}, 404);
              break;
            }
            json({
              'has_more': true,
              'next_offset': 24,
              'results': [
                {
                  'deviationid': 'uuid-popular',
                  'url': 'https://www.deviantart.com/someone/art/Y-44',
                  'title': 'Y',
                  'author': {'username': 'someone'},
                  'content': {'src': 'https://img.example/y.jpg'},
                },
              ],
            });
          case '/api/browse/deviantsyouwatch':
            if (watchDeviationsGone) {
              json({'error_description': 'Api endpoint not found.'}, 404);
            } else {
              json({
                'has_more': false,
                'results': [
                  {
                    'deviationid': 'uuid-watch',
                    'url': 'https://www.deviantart.com/someone/art/W-1',
                    'title': 'W',
                    'author': {'username': 'someone'},
                  },
                ],
              });
            }
          case '/api/browse/posts/deviantsyouwatch':
            if (watchDeviationsGone) {
              json({
                'has_more': false,
                'results': [
                  {
                    'journal': {
                      'deviationid': 'uuid-entry',
                      'url': 'https://www.deviantart.com/someone/journal/E-1',
                      'title': 'E',
                      'author': {'username': 'someone'},
                    },
                  },
                ],
              });
            } else {
              // Watch on the phone (2026-12-11): one followed
              // route answers "Api endpoint not found."
              json({'error_description': 'Api endpoint not found.'}, 404);
            }
          case '/api/browse/userjournals':
            expect(request.uri.queryParameters['username'], isNotEmpty);
            json({
              'has_more': false,
              'results': [
                {
                  'deviationid': 'uuid-journal',
                  'url':
                      'https://www.deviantart.com/okamiarata/journal/'
                      'Entry-43',
                  'title': 'Entry',
                  'author': {'username': 'okamiarata'},
                },
              ],
            });
          case '/deviation-page':
            const String uuid = '123e4567-e89b-12d3-a456-426614174000';
            final String state = jsonEncode({
              '@@entities': {
                'deviationExtended': {
                  '1405462866': {'deviationUuid': uuid},
                },
              },
            });
            response.headers.contentType = ContentType.html;
            response.write(
              '<script>window.__INITIAL_STATE__ = '
              'JSON.parse(${jsonEncode(state)});</script>',
            );
            response.close();
          case '/status-update':
            const String uuid = '123e4567-e89b-12d3-a456-426614174001';
            final String state = jsonEncode({
              'deviation': {
                'deviationId': 1417796900,
                'type': 'status',
                'extended': {'deviationUuid': uuid},
              },
            });
            response.headers.contentType = ContentType.html;
            response.write(
              '<script>window.__INITIAL_STATE__ = '
              'JSON.parse(${jsonEncode(state)});</script>',
            );
            response.close();
          case '/api/collections/fave':
          case '/api/collections/unfave':
            if (body.contains('uuid-fail')) {
              json({'success': false, 'error': 'not_faved'});
            } else {
              json({'success': true});
            }
          case '/api/stash/submit':
            json({'itemid': 777, 'status': 'success'});
          case '/api/stash/publish':
            json({
              'deviationid': 'uuid-10',
              'url': 'https://www.deviantart.com/okamiarata/art/New-43',
              'status': 'success',
            });
          default:
            json({'error': 'not_found'}, 404);
        }
      });
    });

    tearDown(() => server.close(force: true));

    DeviantArtApiClient client(DeviantArtSessionStore store) =>
        DeviantArtApiClient(
          dio: Dio(),
          store: store,
          apiBase: '$base/api',
          tokenUrl: '$base/oauth2/token',
          revokeUrl: '$base/oauth2/revoke',
          delay: (_) async {},
        );

    test('code exchange sends no secret and stores whoami', () async {
      final DeviantArtSessionStore store = DeviantArtSessionStore();
      final DeviantArtSession session = await client(store).exchangeCode(
        code: 'the-code',
        verifier: 'the-verifier',
        scopes: deviantArtReadScopes,
      );
      expect(session.username, 'okamiarata');
      expect(store.hasSession, isTrue);
      final String tokenBody = requests
          .firstWhere((r) => r.path == '/oauth2/token')
          .body;
      expect(tokenBody, contains('grant_type=authorization_code'));
      expect(tokenBody, contains('code_verifier=the-verifier'));
      expect(tokenBody, contains('client_id=$deviantArtClientId'));
      expect(tokenBody, isNot(contains('client_secret')));
    });

    test('expired token refreshes before the call', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      await client(store).whoami();
      expect(tokenCalls, 1);
      expect(store.session?.accessToken, 'new-access-1');
      expect(store.session?.refreshToken, 'new-refresh-1');
    });

    test('401 refreshes once and 429 backs off', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final page = await client(store).galleryAll(
        username: 'okamiarata',
        offset: 0,
        limit: 24,
        mode: 'newest',
      );
      expect(galleryCalls, 3);
      expect(requests.last.query, contains('mode=newest'));
      expect(tokenCalls, 1);
      expect(page.results.single['deviationid'], 'uuid-9');
    });

    test('Home falls back to browse/popular when newest is gone', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final page = await client(store).browseNewest(offset: 0, limit: 24);
      expect(page.results.single['deviationid'], 'uuid-popular');
      expect(page.hasMore, isTrue);
      expect(requests.map((r) => r.path), [
        '/api/browse/newest',
        '/api/browse/popular',
      ]);
      // Both browse routes carry the (empty) search term.
      expect(requests.first.query, contains('q='));
      expect(requests.last.query, contains('q='));
    });

    test('Home surfaces endpoint-gone when both browse routes are', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      browsePopularGone = true;
      await expectLater(
        client(store).browseNewest(offset: 0, limit: 24),
        throwsA(
          isA<DeviantArtException>().having(
            deviantArtEndpointGone,
            'endpointGone',
            isTrue,
          ),
        ),
      );
      expect(requests.map((r) => r.path), [
        '/api/browse/newest',
        '/api/browse/popular',
      ]);
    });

    test('Watch falls back when a followed route is gone', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      // Entries route gone: entries read deviations.
      final entries = await client(
        store,
      ).postsDeviantsYouWatch(offset: 0, limit: 24);
      expect(entries.results.single['deviationid'], 'uuid-watch');
      // Deviations route gone: deviations read entries.
      watchDeviationsGone = true;
      final deviations = await client(
        store,
      ).deviantsYouWatch(offset: 0, limit: 24);
      expect(deviations.results.single['deviationid'], 'uuid-entry');
    });

    test('fave posts the deviation id', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      await client(store).setFavourited('uuid-9', favourited: true);
      final request = requests.single;
      expect(request.path, '/api/collections/fave');
      expect(request.query, isEmpty);
      expect(request.body, contains('deviationid=uuid-9'));
    });

    test('unfave posts the deviation id', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      await client(store).setFavourited('uuid-9', favourited: false);
      final request = requests.single;
      expect(request.path, '/api/collections/unfave');
      expect(request.query, isEmpty);
      expect(request.body, contains('deviationid=uuid-9'));
    });

    test('refresh scope echo does not erase collection', () async {
      tokenScope = 'basic browse';
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().subtract(const Duration(hours: 1)),
        scopes: [...deviantArtReadScopes, deviantArtStashScope],
      );
      await client(store).whoami();
      expect(store.session?.scopes, contains('collection'));
      expect(store.session?.scopes, contains(deviantArtStashScope));
    });

    test('resolveDeviationUuid walks author gallery', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      // Gallery fake 401s, then 429s, then answers X-42.
      final String? uuid = await client(
        store,
      ).resolveDeviationUuid(username: 'okamiarata', numericId: 42);
      expect(uuid, 'uuid-9');
      expect(deviantArtDeviationUuid(42), 'uuid-9');
      expect(
        deviantArtCanonicalUrl(42),
        'https://www.deviantart.com/okamiarata/art/X-42',
      );
    });

    test('resolveDeviationUuid walks journals for journal links', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final String? uuid = await client(store).resolveDeviationUuid(
        username: 'okamiarata',
        numericId: 43,
        canonicalUrl: 'https://www.deviantart.com/okamiarata/journal/Entry-43',
      );
      expect(uuid, 'uuid-journal');
      expect(requests.map((r) => r.path), ['/api/browse/userjournals']);
      expect(
        deviantArtCanonicalUrl(43),
        'https://www.deviantart.com/okamiarata/journal/Entry-43',
      );
    });

    test('gallery failure still falls back to page-state UUID', () async {
      galleryAlwaysFails = true;
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final String? uuid = await client(store).resolveDeviationUuid(
        username: 'ZarielAi',
        numericId: 1405462866,
        canonicalUrl: '$base/deviation-page',
      );
      expect(uuid, '123e4567-e89b-12d3-a456-426614174000');
      expect(requests.map((r) => r.path), [
        '/api/gallery/all',
        '/api/browse/userjournals',
        '/deviation-page',
      ]);
    });

    test('status UUID comes from its page extended state first', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      final String? uuid = await client(store).resolveDeviationUuid(
        username: 'Dragon-FangX',
        numericId: 1417796900,
        canonicalUrl: '$base/status-update',
      );
      expect(uuid, '123e4567-e89b-12d3-a456-426614174001');
      // Status updates ride neither the gallery nor the
      // journals walk (HAR 2026-12-10): page state only.
      expect(requests.map((r) => r.path), ['/status-update']);
    });

    test('page state carries the deviation UUID', () {
      const String uuid = '123e4567-e89b-12d3-a456-426614174000';
      final String state = jsonEncode({
        '@@entities': {
          'deviationExtended': {
            '1410480987': {'deviationUuid': uuid},
          },
        },
      });
      final String html =
          '<script>JSON.parse("{\\"i18n\\":1}");</script>'
          '<script>window.__INITIAL_STATE__ = '
          'JSON.parse(${jsonEncode(state)});</script>';
      expect(deviantArtDeviationUuidFromPageHtml(html, 1410480987), uuid);
      expect(deviantArtDeviationUuidFromPageHtml(html, 999), isNull);
    });

    test('fave success false is an error, not a silent like', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      await expectLater(
        client(store).setFavourited('uuid-fail', favourited: true),
        throwsA(
          isA<DeviantArtException>().having(
            (error) => error.error,
            'error',
            'not_faved',
          ),
        ),
      );
    });

    test('stash submit then publish', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        scopes: [...deviantArtReadScopes, deviantArtStashScope],
      );
      final DeviantArtUploadResult result = await uploadDeviantArtDeviation(
        api: client(store),
        file: MultipartFile.fromBytes([1, 2, 3], filename: 'art.png'),
        fileName: 'art.png',
        title: 'New art',
        description: 'desc',
        tags: const ['wolf'],
        sources: const [],
        ratingWord: 'explicit',
      );
      expect(result.url, contains('/art/New-43'));
      final String submitBody = requests
          .firstWhere((r) => r.path == '/api/stash/submit')
          .body;
      expect(submitBody, contains('is_mature'));
      expect(submitBody, contains('strict'));
      expect(
        requests.map((r) => r.path),
        containsAllInOrder(['/api/stash/submit', '/api/stash/publish']),
      );
    });

    test('upload without stash scope is refused before network', () async {
      final DeviantArtSessionStore store = storeWith(
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
      );
      await expectLater(
        uploadDeviantArtDeviation(
          api: client(store),
          file: MultipartFile.fromBytes([1], filename: 'art.png'),
          fileName: 'art.png',
          title: 'x',
          description: '',
          tags: const [],
          sources: const [],
          ratingWord: 'safe',
        ),
        throwsA(isA<DeviantArtUploadException>()),
      );
      expect(requests, isEmpty);
    });
  });
}
