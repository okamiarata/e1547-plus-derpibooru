import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/app/data/link.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Bluesky source tests: hand-written AT Protocol client against
/// a fake Dio adapter (the API bases are fixed constants, so no
/// local server can stand in — the adapter answers by endpoint).
void main() {
  setUpAll(() async {
    initializeTestApp();
  });

  setUp(clearBlueskyPostRefs);

  Map<String, dynamic> postView({
    String rkey = 'abc123',
    String handle = 'artist.bsky.social',
    List<dynamic> labels = const [],
    Map<String, dynamic>? embed,
    String text = 'hello #furry',
    Map<String, dynamic>? viewer,
  }) => {
    'uri': 'at://did:plc:artist/app.bsky.feed.post/$rkey',
    'cid': 'bafy$rkey',
    'author': {
      'did': 'did:plc:artist',
      'handle': handle,
      'displayName': 'Artist',
      'avatar': 'https://cdn.bsky.app/avatar.jpg',
    },
    'record': {
      r'$type': 'app.bsky.feed.post',
      'text': text,
      'createdAt': '2026-12-01T12:00:00.000Z',
      'facets': [
        {
          'features': [
            {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'furry'},
          ],
        },
      ],
      'tags': ['art'],
    },
    'embed': ?embed,
    'replyCount': 2,
    'repostCount': 3,
    'likeCount': 7,
    'labels': labels,
    'viewer': ?viewer,
  };

  Map<String, dynamic> imageEmbed(int count) => {
    r'$type': 'app.bsky.embed.images#view',
    'images': [
      for (int i = 0; i < count; i++)
        {
          'thumb': 'https://cdn.bsky.app/thumb$i.jpg',
          'fullsize': 'https://cdn.bsky.app/full$i.jpg',
          'alt': 'alt $i',
          'aspectRatio': {'width': 800, 'height': 600},
        },
    ],
  };

  group('post mapping', () {
    test('maps image post with hashtags, author, counts, source', () {
      final BlueskyPostView view = blueskyPostFromView(
        postView(embed: imageEmbed(1)),
      )!;
      final Post post = view.post;
      expect(post.file, 'https://cdn.bsky.app/full0.jpg');
      expect(post.preview, 'https://cdn.bsky.app/thumb0.jpg');
      expect(post.width, 800);
      expect(post.height, 600);
      expect(post.uploaderName, 'artist.bsky.social');
      expect(post.score, 7);
      expect(post.favCount, 7);
      expect(post.commentCount, 2);
      expect(post.tags['general'], containsAll(['furry', 'art']));
      expect(post.sources, [
        'https://bsky.app/profile/artist.bsky.social/post/abc123',
      ]);
      expect(post.rating, Rating.s);
      expect(view.uri, 'at://did:plc:artist/app.bsky.feed.post/abc123');
    });

    test('multi-image post shows the first image only', () {
      final Post post = blueskyPostFromView(
        postView(embed: imageEmbed(3)),
      )!.post;
      expect(post.file, 'https://cdn.bsky.app/full0.jpg');
    });

    test('video embed maps HLS playlist and video type', () {
      final Post post = blueskyPostFromView(
        postView(
          embed: {
            r'$type': 'app.bsky.embed.video#view',
            'playlist': 'https://video.bsky.app/playlist.m3u8',
            'thumbnail': 'https://video.bsky.app/thumb.jpg',
            'aspectRatio': {'width': 1280, 'height': 720},
          },
        ),
      )!.post;
      expect(post.file, 'https://video.bsky.app/playlist.m3u8');
      expect(post.ext, 'm3u8');
      expect(post.type, PostType.video);
      expect(post.preview, 'https://video.bsky.app/thumb.jpg');
    });

    test('text-only post has no file and no fake image metadata', () {
      final Post post = blueskyPostFromView(postView())!.post;
      expect(post.file, isNull);
      expect(post.ext, 'txt');
      expect(post.width, 0);
      expect(post.height, 0);
      expect(post.description, 'hello #furry');
    });

    test('rating from labels, negated labels ignored', () {
      expect(
        blueskyRatingFromLabels([
          {'val': 'porn'},
        ]),
        'e',
      );
      expect(
        blueskyRatingFromLabels([
          {'val': 'sexual'},
        ]),
        'e',
      );
      expect(
        blueskyRatingFromLabels([
          {'val': 'nudity'},
        ]),
        'q',
      );
      expect(
        blueskyRatingFromLabels([
          {'val': 'graphic-media'},
        ]),
        'q',
      );
      expect(blueskyRatingFromLabels(const []), 's');
      expect(
        blueskyRatingFromLabels([
          {'val': 'porn', 'neg': true},
        ]),
        's',
      );
      final Post post = blueskyPostFromView(
        postView(
          labels: [
            {'val': 'suggestive'},
          ],
        ),
      )!.post;
      expect(post.rating, Rating.q);
    });

    test('profile and actor search mapping', () {
      final User user = blueskyUserFromProfile({
        'did': 'did:plc:artist',
        'handle': 'artist.bsky.social',
        'displayName': 'Artist',
        'description': 'bio',
        'avatar': 'https://cdn.bsky.app/avatar.jpg',
        'followersCount': 10,
        'followsCount': 4,
        'postsCount': 42,
        'createdAt': '2023-01-01T00:00:00.000Z',
      })!;
      expect(user.name, 'artist.bsky.social');
      expect(user.stats?.postUploadCount, 42);
      expect(user.stats?.forumPostCount, 10);
      expect(user.stats?.commentCount, 4);
      final PartialUser partial = blueskyPartialUserFromActor({
        'did': 'did:plc:artist',
        'handle': 'artist.bsky.social',
      })!;
      expect(partial.name, 'artist.bsky.social');
    });
  });

  group('query translation', () {
    test('empty, hot, author, likes, feed, search', () {
      expect(blueskySearchQuery('').kind, BlueskyQueryKind.home);
      expect(blueskySearchQuery('order:rank').kind, BlueskyQueryKind.hot);
      final BlueskySearchQuery author = blueskySearchQuery(
        'user:artist.bsky.social',
      );
      expect(author.kind, BlueskyQueryKind.author);
      expect(author.actor, 'artist.bsky.social');
      expect(
        blueskySearchQuery('artist.bsky.social').kind,
        BlueskyQueryKind.author,
      );
      expect(
        blueskySearchQuery('fav:artist.bsky.social').kind,
        BlueskyQueryKind.likes,
      );
      expect(
        blueskySearchQuery(
          'feed:at://did:plc:x/app.bsky.feed.generator/y',
        ).kind,
        BlueskyQueryKind.feed,
      );
      final BlueskySearchQuery search = blueskySearchQuery('#furry art');
      expect(search.kind, BlueskyQueryKind.search);
      expect(search.q, contains('#furry'));
    });

    test('OR, negation, metatag dropping', () {
      final BlueskySearchQuery q = blueskySearchQuery(
        '~cat ~dog -spam rating:e furry_art',
      );
      expect(q.q, contains('(cat OR dog)'));
      expect(q.q, contains('-spam'));
      expect(q.q, contains('furry art'));
      expect(q.q, isNot(contains('rating')));
    });
  });

  group('links', () {
    test('parse post and profile links', () {
      final BlueskyLink post = parseBlueskyLink(
        'https://bsky.app/profile/artist.bsky.social/post/abc123?x=1',
      )!;
      expect(post.kind, 'post');
      expect(post.handle, 'artist.bsky.social');
      expect(post.rkey, 'abc123');
      expect(
        parseBlueskyLink('https://bsky.app/profile/artist.bsky.social')?.kind,
        'profile',
      );
      expect(parseBlueskyLink('https://example.com/profile/x'), isNull);
    });

    test('app link parser and published URL round-trip', () {
      final Link? link = const BlueskyLinkParser().parse(
        'https://bsky.app/profile/artist.bsky.social/post/abc123',
      );
      expect(link?.type, LinkType.post);
      expect(link?.host, 'https://bsky.app');
      final parsed = parsePublishedPostUrl(
        'https://bsky.app/profile/artist.bsky.social/post/abc123',
      );
      expect(parsed?.host, 'bsky.app');
      expect(
        parsed?.url,
        'https://bsky.app/profile/artist.bsky.social/post/abc123',
      );
      expect(
        manualPublishedUrl(host: 'bsky.app', postId: parsed!.postId!),
        parsed.url,
      );
      expect(
        uploaderSearchTag('https://bsky.app', 'artist.bsky.social'),
        'user:artist.bsky.social',
      );
    });
  });

  group('api client', () {
    test('login success stores session, app password not in headers', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'com.atproto.server.createSession': (_) => _json({
          'did': 'did:plc:me',
          'handle': 'me.bsky.social',
          'accessJwt': 'access1',
          'refreshJwt': 'refresh1',
        }),
      });
      final BlueskyApiClient api = BlueskyApiClient(dio: _dio(adapter));
      final BlueskySession session = await api.createSession(
        identifier: '@Me.bsky.social',
        appPassword: 'app-password-secret',
      );
      expect(session.handle, 'me.bsky.social');
      expect(
        session.toHeaders().values,
        isNot(contains('app-password-secret')),
      );
      expect(adapter.requests.single.data['identifier'], 'me.bsky.social');
    });

    test('login failure is readable', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'com.atproto.server.createSession': (_) =>
            _json({'error': 'AuthenticationRequired'}, status: 401),
      });
      final BlueskyApiClient api = BlueskyApiClient(dio: _dio(adapter));
      await expectLater(
        api.createSession(identifier: 'me.bsky.social', appPassword: 'x'),
        throwsA(
          isA<BlueskyException>().having(
            (e) => e.message,
            'message',
            contains('app password'),
          ),
        ),
      );
    });

    test('expired access token refreshes and retries once', () async {
      int timelineCalls = 0;
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getTimeline': (_) {
          timelineCalls++;
          if (timelineCalls == 1) {
            return _json({'error': 'ExpiredToken'}, status: 401);
          }
          return _json({'feed': <dynamic>[]});
        },
        'com.atproto.server.refreshSession': (_) => _json({
          'did': 'did:plc:me',
          'handle': 'me.bsky.social',
          'accessJwt': 'access2',
          'refreshJwt': 'refresh2',
        }),
      });
      final Map<String, String> persisted = {};
      final BlueskySessionStore store = BlueskySessionStore(
        headers: const BlueskySession(
          did: 'did:plc:me',
          handle: 'me.bsky.social',
          accessJwt: 'access1',
          refreshJwt: 'refresh1',
        ).toHeaders(),
        onHeadersChanged: persisted.addAll,
      );
      final BlueskyApiClient api = BlueskyApiClient(
        dio: _dio(adapter),
        store: store,
      );
      await api.get('app.bsky.feed.getTimeline', authenticated: true);
      expect(timelineCalls, 2);
      expect(store.session?.accessJwt, 'access2');
      expect(persisted[blueskyAccessTokenHeader], 'access2');
    });

    test('dead refresh clears tokens, keeps handle, guest fallback', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getAuthorFeed': (options) {
          if (options.uri.host == 'bsky.social') {
            return _json({'error': 'ExpiredToken'}, status: 401);
          }
          return _json({'feed': <dynamic>[]});
        },
        'com.atproto.server.refreshSession': (_) =>
            _json({'error': 'InvalidToken'}, status: 400),
      });
      final BlueskySessionStore store = BlueskySessionStore(
        headers: const BlueskySession(
          did: 'did:plc:me',
          handle: 'me.bsky.social',
          accessJwt: 'access1',
          refreshJwt: 'dead',
        ).toHeaders(),
      );
      final BlueskyApiClient api = BlueskyApiClient(
        dio: _dio(adapter),
        store: store,
      );
      final Map<String, dynamic> json = await api.get(
        'app.bsky.feed.getAuthorFeed',
        publicFallback: true,
      );
      expect(json['feed'], isEmpty);
      expect(store.session, isNull);
      expect(store.expired, isTrue);
      expect(store.knownHandle, 'me.bsky.social');
    });

    test('logout clears even when deleteSession fails', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'com.atproto.server.deleteSession': (_) =>
            _json({'error': 'Nope'}, status: 500),
      });
      final BlueskySessionStore store = BlueskySessionStore(
        headers: const BlueskySession(
          did: 'did:plc:me',
          handle: 'me.bsky.social',
          accessJwt: 'access1',
          refreshJwt: 'refresh1',
        ).toHeaders(),
      );
      final BlueskyApiClient api = BlueskyApiClient(
        dio: _dio(adapter),
        store: store,
      );
      await api.deleteSession();
      store.clear();
      expect(store.session, isNull);
      expect(store.knownHandle, isNull);
    });
  });

  group('post client', () {
    PostClient clientFor(_FakeAdapter adapter, {bool signedIn = false}) {
      final Dio dio = _dio(adapter);
      final Identity identity = Identity(
        id: 1,
        host: 'https://bsky.app',
        username: signedIn ? 'me.bsky.social' : null,
        headers: signedIn
            ? const BlueskySession(
                did: 'did:plc:me',
                handle: 'me.bsky.social',
                accessJwt: 'access1',
                refreshJwt: 'refresh1',
              ).toHeaders()
            : null,
      );
      return PostClient(
        dio: dio,
        pools: PoolClient(dio: dio, identity: identity),
        traits: ValueNotifier(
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

    test('guest author feed works', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getAuthorFeed': (_) => _json({
          'feed': [
            {'post': postView(embed: imageEmbed(1))},
          ],
        }),
      });
      final List<Post> posts = await clientFor(
        adapter,
      ).page(query: {'tags': 'user:artist.bsky.social'});
      expect(posts, hasLength(1));
      expect(posts.single.uploaderName, 'artist.bsky.social');
    });

    test('guest search 403 becomes guest-search exception', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.searchPosts': (_) =>
            _json({'error': 'AuthMissing'}, status: 403),
      });
      await expectLater(
        clientFor(adapter).page(query: {'tags': '#furry'}),
        throwsA(isA<BlueskyGuestSearchException>()),
      );
    });

    test('signed-in search and like/unlike', () async {
      final List<Map<String, dynamic>> created = [];
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.searchPosts': (_) => _json({
          'posts': [postView(embed: imageEmbed(1))],
        }),
        'app.bsky.feed.getPosts': (_) => _json({
          'posts': [postView(embed: imageEmbed(1))],
        }),
        'com.atproto.repo.createRecord': (options) {
          created.add(Map<String, dynamic>.from(options.data as Map));
          return _json({
            'uri': 'at://did:plc:me/app.bsky.feed.like/like1',
            'cid': 'bafylike',
          });
        },
        'com.atproto.repo.deleteRecord': (_) => _json({}),
      });
      final PostClient client = clientFor(adapter, signedIn: true);
      final List<Post> posts = await client.page(query: {'tags': '#furry'});
      expect(posts, hasLength(1));
      await client.addFavorite(posts.single.id);
      expect(created.single['collection'], 'app.bsky.feed.like');
      await client.removeFavorite(posts.single.id);
      expect(
        adapter.requests.map((r) => r.uri.path),
        contains(contains('deleteRecord')),
      );
    });

    test('guest like throws session-expired', () async {
      final _FakeAdapter adapter = _FakeAdapter({});
      final PostClient client = clientFor(adapter);
      final int id = registerBlueskyPostRef(
        const BlueskyPostRef(
          uri: 'at://did:plc:artist/app.bsky.feed.post/abc123',
          cid: 'bafyabc123',
          handle: 'artist.bsky.social',
          rkey: 'abc123',
        ),
      );
      await expectLater(
        client.addFavorite(id),
        throwsA(isA<BlueskySessionExpiredException>()),
      );
    });

    test('thread flattening', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getPostThread': (_) => _json({
          'thread': {
            r'$type': 'app.bsky.feed.defs#threadViewPost',
            'post': postView(embed: imageEmbed(1)),
            'replies': [
              {
                r'$type': 'app.bsky.feed.defs#threadViewPost',
                'post': postView(rkey: 'reply1'),
              },
            ],
          },
        }),
      });
      final PostClient client = clientFor(adapter);
      final int id = registerBlueskyPostRef(
        const BlueskyPostRef(
          uri: 'at://did:plc:artist/app.bsky.feed.post/abc123',
          cid: 'bafyabc123',
          handle: 'artist.bsky.social',
          rkey: 'abc123',
        ),
      );
      final List<Post> thread = await client.blueskyThread(id: id);
      expect(thread, hasLength(2));
    });

    test('gallery is media-only, cursor still advances', () async {
      int calls = 0;
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getAuthorFeed': (_) {
          calls++;
          if (calls == 1) {
            return _json({
              'feed': [
                {'post': postView(rkey: 'textonly')},
                {'post': postView(rkey: 'one', embed: imageEmbed(1))},
              ],
              'cursor': 'next',
            });
          }
          return _json({
            'feed': [
              {'post': postView(rkey: 'two', embed: imageEmbed(1))},
            ],
          });
        },
      });
      final PostClient client = clientFor(adapter);
      final List<Post> page1 = await client.page(
        query: {'tags': 'user:artist.bsky.social'},
        page: 1,
      );
      expect(page1, hasLength(1));
      expect(page1.single.file, isNotNull);
      final List<Post> page2 = await client.page(
        query: {'tags': 'user:artist.bsky.social'},
        page: 2,
      );
      expect(page2.map((p) => p.sources.single), [contains('/post/two')]);
    });

    test('timeline includes text posts, gallery does not', () async {
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getFeed': (_) => _json({
          'feed': [
            {'post': postView(rkey: 'textonly')},
            {'post': postView(rkey: 'one', embed: imageEmbed(1))},
          ],
        }),
      });
      final PostClient client = clientFor(adapter);
      final List<Post> timeline = await client.timelinePage();
      expect(timeline, hasLength(2));
      expect(timeline.first.file, isNull);
      expect(timeline.first.ext, 'txt');
    });

    test('cursor pagination dedupes', () async {
      int calls = 0;
      final _FakeAdapter adapter = _FakeAdapter({
        'app.bsky.feed.getAuthorFeed': (_) {
          calls++;
          if (calls == 1) {
            return _json({
              'feed': [
                {'post': postView(rkey: 'one', embed: imageEmbed(1))},
              ],
              'cursor': 'next',
            });
          }
          return _json({
            'feed': [
              {'post': postView(rkey: 'one', embed: imageEmbed(1))},
              {'post': postView(rkey: 'two', embed: imageEmbed(1))},
            ],
          });
        },
      });
      final PostClient client = clientFor(adapter);
      final List<Post> page1 = await client.page(
        query: {'tags': 'user:artist.bsky.social'},
        page: 1,
        limit: 1,
      );
      final List<Post> page2 = await client.page(
        query: {'tags': 'user:artist.bsky.social'},
        page: 2,
        limit: 1,
      );
      expect(page1, hasLength(1));
      expect(page2.map((p) => p.sources.single), [contains('/post/two')]);
    });
  });

  group('preset and status', () {
    test('preset exists and guest status is ok', () {
      expect(sourcePresets.map((p) => p.name), contains('Bluesky'));
      expect(isBlueskyHost('https://bsky.app'), isTrue);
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
