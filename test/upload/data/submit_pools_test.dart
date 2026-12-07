import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity _identity(String host, [Map<String, String>? headers]) =>
    Identity(id: 1, host: host, username: 'okamiarata', headers: headers);

const Map<String, String> _blueskySession = {
  blueskyDidHeader: 'did:plc:testdid',
  blueskyHandleHeader: 'okamiarata.bsky.social',
  blueskyAccessTokenHeader: 'access-jwt',
  blueskyRefreshTokenHeader: 'refresh-jwt',
};

void main() {
  group('upload target guards sweep every account source', () {
    test('Furbooru with an API key uploads; without one it shows why', () {
      expect(
        uploadTargetGuard(
          _identity('https://furbooru.org', {
            philomenaApiKeyHeader: 'test-key',
          }),
        ).eligible,
        isTrue,
      );
      final UploadTargetGuard guard = uploadTargetGuard(
        _identity('https://furbooru.org'),
      );
      expect(guard.eligible, isFalse);
      expect(guard.reason, contains('API key'));
    });

    test('blep.art with credentials uploads; without, blocked', () {
      expect(
        uploadTargetGuard(
          _identity('https://blep.art', {
            'authorization': encodeBasicAuth('okamiarata', 'test-key'),
          }),
        ).eligible,
        isTrue,
      );
      expect(
        uploadTargetGuard(_identity('https://blep.art')).eligible,
        isFalse,
      );
    });

    test('Bluesky signed in uploads; guest is told to sign in', () {
      expect(
        uploadTargetGuard(
          _identity('https://bsky.app', _blueskySession),
        ).eligible,
        isTrue,
      );
      final UploadTargetGuard guard = uploadTargetGuard(
        _identity('https://bsky.app'),
      );
      expect(guard.eligible, isFalse);
      expect(guard.reason, contains('app password'));
    });

    test('Pixiv never uploads and says why, session or not', () {
      for (final Map<String, String>? headers in [
        null,
        {'cookie': 'PHPSESSID=test'},
      ]) {
        final UploadTargetGuard guard = uploadTargetGuard(
          _identity('https://www.pixiv.net', headers),
        );
        expect(guard.eligible, isFalse);
        expect(guard.reason, contains('no official upload API'));
        expect(guard.reason, contains('borrowed credentials'));
      }
    });

    test('DeviantArt needs OAuth sign-in, then the stash scope', () {
      // Guest: blocked, pointing at OAuth sign-in.
      final UploadTargetGuard guest = uploadTargetGuard(
        _identity('https://deviantart.com'),
      );
      expect(guest.eligible, isFalse);
      expect(guest.reason, contains('OAuth'));
      // Signed in read-only: blocked, pointing at the reconnect
      // with upload permission.
      Map<String, String> sessionHeaders(List<String> scopes) =>
          DeviantArtSession(
            username: 'okamiarata',
            userId: '',
            accessToken: 'access',
            refreshToken: 'refresh',
            expiresAt: DateTime.utc(2026, 12, 7),
            scopes: scopes,
          ).toHeaders();
      final UploadTargetGuard readOnly = uploadTargetGuard(
        _identity(
          'https://deviantart.com',
          sessionHeaders(deviantArtReadScopes),
        ),
      );
      expect(readOnly.eligible, isFalse);
      expect(readOnly.reason, contains('upload permission'));
      // With the stash scope: eligible.
      final UploadTargetGuard eligible = uploadTargetGuard(
        _identity(
          'https://deviantart.com',
          sessionHeaders([...deviantArtReadScopes, deviantArtStashScope]),
        ),
      );
      expect(eligible.eligible, isTrue);
    });

    test('read-only sources and unknown hosts are blocked honestly', () {
      for (final String host in [
        'https://www.reddit.com',
        'https://yerf.metafur.org',
        'https://anthro.art',
        'https://db.fursuit.me',
        'https://www.wilddream.net',
        'https://example.com',
      ]) {
        final UploadTargetGuard guard = uploadTargetGuard(_identity(host));
        expect(guard.eligible, isFalse, reason: host);
        expect(guard.reason, isNotNull, reason: host);
      }
    });

    test('FurAffinity needs its website session', () {
      expect(
        uploadTargetGuard(_identity('https://furaffinity.net')).eligible,
        isFalse,
      );
      expect(
        uploadTargetGuard(
          _identity('https://furaffinity.net', {
            'cookie': 'a=test-a; b=test-b',
          }),
        ).eligible,
        isTrue,
      );
    });
  });

  group('Bluesky upload', () {
    test('validates file type and the 1 MB blob cap', () {
      expect(
        validateBlueskyUploadFile(fileName: 'art.png', fileSize: 500000),
        isNull,
      );
      expect(
        validateBlueskyUploadFile(fileName: 'art.gif', fileSize: 10),
        contains('JPG, PNG or WebP'),
      );
      expect(
        validateBlueskyUploadFile(fileName: 'art.png', fileSize: 2000000),
        contains('1 MB'),
      );
    });

    test('maps the rating picker to a self-label', () {
      expect(blueskyUploadSelfLabel('safe'), isNull);
      expect(blueskyUploadSelfLabel('suggestive'), 'suggestive');
      expect(blueskyUploadSelfLabel('questionable'), 'nudity');
      expect(blueskyUploadSelfLabel('explicit'), 'sexual');
    });

    test('builds text with sources and hashtags, capped at 300', () {
      final String text = blueskyUploadText(
        description: 'New art!',
        tags: ['furry_art', 'oc'],
        sources: ['https://okamiarata.xyz/art'],
      );
      expect(text, 'New art!\n\nhttps://okamiarata.xyz/art\n\n#furry_art #oc');
      expect(validateBlueskyUploadText(text), isNull);
      expect(validateBlueskyUploadText('x' * 301), contains('300'));
    });

    test('facets carry UTF-8 byte offsets for tags and links', () {
      const String text = '¡Hola! #furry_art https://example.com/a.';
      final List<Map<String, dynamic>> facets = blueskyUploadFacets(text);
      expect(facets, hasLength(2));
      final Map tag = facets.first;
      final List<int> bytes = utf8.encode(text);
      expect(
        utf8.decode(
          bytes.sublist(
            (tag['index'] as Map)['byteStart'] as int,
            (tag['index'] as Map)['byteEnd'] as int,
          ),
        ),
        '#furry_art',
      );
      expect((tag['features'] as List).single['tag'], 'furry_art');
      final Map link = facets.last;
      expect((link['features'] as List).single['uri'], 'https://example.com/a');
    });

    test('uploads the blob then creates the post record', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'com.atproto.repo.uploadBlob': (options) => _json({
          'blob': {
            r'$type': 'blob',
            'ref': {r'$link': 'bafytest'},
            'mimeType': 'image/png',
            'size': 3,
          },
        }),
        'com.atproto.repo.createRecord': (options) => _json({
          'uri': 'at://did:plc:testdid/app.bsky.feed.post/abc123',
          'cid': 'bafycid',
        }),
      });
      final UploadClient client = UploadClient(
        dio: _dio(adapter),
        identity: _identity('https://bsky.app', _blueskySession),
      );
      final BlueskyUploadResult result = await client.uploadBluesky(
        bytes: [1, 2, 3],
        fileName: 'art.png',
        text: 'New art! #furry_art',
        tags: ['furry_art'],
        ratingWord: 'questionable',
        altText: 'A wolf',
      );
      expect(
        result.url.toString(),
        'https://bsky.app/profile/okamiarata.bsky.social/post/abc123',
      );
      expect(adapter.requests, hasLength(2));
      final RequestOptions blobRequest = adapter.requests.first;
      expect(blobRequest.headers['Authorization'], 'Bearer access-jwt');
      expect(blobRequest.contentType, 'image/png');
      final Map record = (adapter.requests.last.data as Map)['record'] as Map;
      expect(record['text'], 'New art! #furry_art');
      expect(record['tags'], ['furry_art']);
      expect(
        ((record['labels'] as Map)['values'] as List).single['val'],
        'nudity',
      );
      final Map embed = record['embed'] as Map;
      expect(embed[r'$type'], 'app.bsky.embed.images');
      expect((embed['images'] as List).single['alt'], 'A wolf');
    });

    test('guest identity is refused before any request', () async {
      final _FakeAdapter adapter = _FakeAdapter({});
      final UploadClient client = UploadClient(
        dio: _dio(adapter),
        identity: _identity('https://bsky.app'),
      );
      await expectLater(
        client.uploadBluesky(
          bytes: [1],
          fileName: 'art.png',
          text: 'hi',
          tags: const [],
          ratingWord: 'safe',
        ),
        throwsA(isA<BlueskyUploadException>()),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('Bluesky Pools feeds', () {
    test('parses savedFeedsPrefV2, feeds only, pinned kept', () {
      final List<(String, bool)> saved = blueskySavedFeedUris({
        'preferences': [
          {
            r'$type': 'app.bsky.actor.defs#savedFeedsPrefV2',
            'items': [
              {'type': 'timeline', 'value': 'following', 'pinned': true},
              {
                'type': 'feed',
                'value': 'at://did:plc:a/app.bsky.feed.generator/furry',
                'pinned': true,
              },
              {
                'type': 'list',
                'value': 'at://did:plc:a/app.bsky.graph.list/x',
                'pinned': false,
              },
              {
                'type': 'feed',
                'value': 'at://did:plc:b/app.bsky.feed.generator/art',
                'pinned': false,
              },
            ],
          },
        ],
      });
      expect(saved, [
        ('at://did:plc:a/app.bsky.feed.generator/furry', true),
        ('at://did:plc:b/app.bsky.feed.generator/art', false),
      ]);
    });

    test('parses the legacy savedFeedsPref shape', () {
      final List<(String, bool)> saved = blueskySavedFeedUris({
        'preferences': [
          {
            r'$type': 'app.bsky.actor.defs#savedFeedsPref',
            'saved': ['at://did:plc:a/app.bsky.feed.generator/furry'],
            'pinned': ['at://did:plc:a/app.bsky.feed.generator/furry'],
          },
        ],
      });
      expect(saved, [('at://did:plc:a/app.bsky.feed.generator/furry', true)]);
    });

    test('saved feeds resolve generators in preference order', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.actor.getPreferences': (options) => _json({
          'preferences': [
            {
              r'$type': 'app.bsky.actor.defs#savedFeedsPrefV2',
              'items': [
                {
                  'type': 'feed',
                  'value': 'at://did:plc:a/app.bsky.feed.generator/furry',
                  'pinned': true,
                },
                {
                  'type': 'feed',
                  'value': 'at://did:plc:b/app.bsky.feed.generator/gone',
                  'pinned': false,
                },
              ],
            },
          ],
        }),
        'app.bsky.feed.getFeedGenerators': (options) => _json({
          'feeds': [
            {
              'uri': 'at://did:plc:a/app.bsky.feed.generator/furry',
              'displayName': 'Furry Art',
              'description': 'Art!',
              'creator': {'handle': 'maker.bsky.social'},
              'likeCount': 42,
            },
          ],
        }),
      });
      final BlueskyApiClient api = BlueskyApiClient(
        dio: _dio(adapter),
        store: BlueskySessionStore(headers: _blueskySession),
      );
      final List<BlueskyFeedGenerator> feeds = await api.savedFeedGenerators();
      expect(feeds.map((f) => f.displayName), ['Furry Art', 'gone']);
      expect(feeds.first.pinned, isTrue);
      expect(feeds.first.creatorHandle, 'maker.bsky.social');
      expect(feeds.last.pinned, isFalse);
    });

    test('popular feeds work as guest', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.unspecced.getPopularFeedGenerators': (options) {
          expect(options.uri.host, 'public.api.bsky.app');
          return _json({
            'cursor': 'next',
            'feeds': [
              {
                'uri': 'at://did:plc:a/app.bsky.feed.generator/furry',
                'displayName': 'Furry Art',
                'creator': {'handle': 'maker.bsky.social'},
              },
            ],
          });
        },
      });
      final BlueskyApiClient api = BlueskyApiClient(dio: _dio(adapter));
      final ({List<BlueskyFeedGenerator> feeds, String? cursor}) result =
          await api.popularFeedGenerators(query: 'furry');
      expect(result.feeds.single.displayName, 'Furry Art');
      expect(result.cursor, 'next');
    });
  });
}

Dio _dio(_FakeAdapter adapter) {
  final Dio dio = Dio(BaseOptions(baseUrl: 'https://bsky.app'));
  dio.httpClientAdapter = adapter;
  return dio;
}

ResponseBody _json(Map<String, dynamic> body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final Map<String, ResponseBody Function(RequestOptions options)> handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    // Drain the body so Dio can finish the request.
    if (requestStream != null) await requestStream.drain<void>();
    for (final MapEntry<String, ResponseBody Function(RequestOptions)> entry
        in handlers.entries) {
      if (options.uri.path.endsWith(entry.key)) {
        return entry.value(options);
      }
    }
    return _json({'error': 'NotFound', 'message': 'no fake'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
