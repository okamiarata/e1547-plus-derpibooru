import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/hosts.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:e1547/studio/widget/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §749/§750 (Okami 2026-12-19 23:08-23:09 CST):
/// Twitch My Categories showed fake "following" cards
/// and sat in the side menu; Videos showed favicon
/// assets. My Categories is a top button inside
/// Categories with the real followed categories (HAR
/// FollowingGames_CurrentUser); Videos are real Helix
/// VODs. Clips already loaded and stays untouched.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final String Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? s,
    Future<void>? c,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      handler(options),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StreamingSource twitch({bool oauth = true}) => StreamingSource(
  name: 'Twitch',
  kind: StreamingSourceKind.twitch,
  baseUrl: 'https://www.twitch.tv/directory/all',
  username: '12345',
  secret: oauth ? 'oauth-token' : 'session=abc',
  authKind: oauth ? 'oauth' : 'web',
);

void main() {
  picartoSearch751();
  kick752();
  youtube753();
  youtubeSession753();
  test('§749 My Categories leaves every side menu', () {
    for (final StreamingSource source in [
      twitch(),
      const StreamingSource(
        name: 'Kick',
        kind: StreamingSourceKind.kick,
        baseUrl: 'https://kick.com/browse',
      ),
      const StreamingSource(
        name: 'Picarto',
        kind: StreamingSourceKind.picarto,
        baseUrl: 'https://picarto.tv/explore/stream',
      ),
      const StreamingSource(
        name: 'TikTok Live',
        kind: StreamingSourceKind.tiktok,
        baseUrl: 'https://www.tiktok.com/live',
        categoryOverride: MultimediaSourceCategory.streaming,
      ),
    ]) {
      expect(
        streamingMenuFor(source).map((item) => item.label),
        isNot(contains('My Categories')),
        reason: source.name,
      );
      expect(streamingHasMyCategories(source), isTrue, reason: source.name);
    }
    expect(
      streamingHasMyCategories(
        const StreamingSource(
          name: 'TikTok',
          kind: StreamingSourceKind.tiktok,
          baseUrl: 'https://www.tiktok.com/foryou',
          categoryOverride: MultimediaSourceCategory.video,
        ),
      ),
      isFalse,
    );
  });

  test('§749 followed categories are real, with box art', () async {
    final adapter = _Adapter(
      (_) => jsonEncode({
        'data': {
          'currentUser': {
            'followedGames': {
              'nodes': [
                {
                  'id': '509660',
                  'slug': 'art',
                  'name': 'Art',
                  'displayName': 'Arte',
                  'boxArtURL':
                      'https://static-cdn.jtvnw.net/ttv-boxart/509660-285x380.jpg',
                  'viewersCount': 8811,
                },
                {
                  'id': '516173984',
                  'slug': 'cult-of-the-lamb',
                  'name': 'Cult of the Lamb',
                  'displayName': 'Cult of the Lamb',
                  'boxArtURL': 'https://static-cdn.jtvnw.net/box.jpg',
                  'viewersCount': 34,
                },
              ],
            },
          },
        },
      }),
    );
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      twitch(),
      StreamingBrowseMode.myCategories,
      dio: dio,
    );
    expect(adapter.requests.single.uri.toString(), 'https://gql.twitch.tv/gql');
    final Object? sent = adapter.requests.single.data;
    expect(sent, isA<Map>());
    expect((sent! as Map)['operationName'], 'FollowingGames_CurrentUser');
    expect(entries.map((e) => e.title), ['Arte', 'Cult of the Lamb']);
    expect(entries.first.isFolder, isTrue);
    expect(entries.first.thumbnailUrl, contains('509660'));
    expect(entries.first.category, '8811 viewers');
    expect(entries.first.url, contains('directory/category/art'));
    expect(entries.first.url, contains('game_id=509660'));
    expect(entries.any((e) => e.title == 'following'), isFalse);
  });

  test('§749 no OAuth is honest, never fake cards', () async {
    expect(
      () => browseStreamingDefinedSection(
        twitch(oauth: false),
        StreamingBrowseMode.myCategories,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('§750 Videos are Helix VODs, never assets', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path.endsWith('/streams/followed')) {
        return jsonEncode({
          'data': [
            {
              'user_id': '777',
              'user_login': 'furrylive',
              'user_name': 'FurryLive',
              'title': 'Art stream',
              'game_name': 'Art',
              'thumbnail_url': 'https://static-cdn.jtvnw.net/p.jpg',
            },
          ],
        });
      }
      if (options.uri.path.endsWith('/videos')) {
        expect(options.uri.queryParameters['user_id'], '777');
        return jsonEncode({
          'data': [
            {
              'id': '2963216982',
              'title': 'Yesterday art',
              'url': 'https://www.twitch.tv/videos/2963216982',
              'thumbnail_url':
                  'https://static-cdn.jtvnw.net/v-%{width}x%{height}.jpg',
              'user_name': 'FurryLive',
            },
          ],
        });
      }
      return '{"data":[]}';
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final entries = await browseStreamingDefinedSection(
      twitch(),
      StreamingBrowseMode.clips,
      variant: 'videos',
      dio: dio,
    );
    expect(entries, hasLength(1));
    expect(entries.single.title, 'Yesterday art');
    expect(entries.single.author, 'FurryLive');
    expect(entries.single.thumbnailUrl, contains('640'));
    expect(
      entries.any((e) => e.title.toLowerCase().contains('favicon')),
      isFalse,
    );
    expect(
      adapter.requests.every((r) => r.uri.host == 'api.twitch.tv'),
      isTrue,
    );
  });

  test('§750 Videos without OAuth is honest', () async {
    expect(
      () => browseStreamingDefinedSection(
        twitch(oauth: false),
        StreamingBrowseMode.clips,
        variant: 'videos',
      ),
      throwsA(isA<StateError>()),
    );
  });
}

void picartoSearch751() {
  test('§751 Picarto search is live channels, never assets', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path.endsWith('/online')) {
        return jsonEncode([
          {
            'name': 'FurryArtist',
            'title': 'Drawing wolves',
            'category': 'Creative',
            'avatar': 'https://picarto.tv/avatar.png',
            'thumbnails': {'web': 'https://picarto.tv/preview.jpg'},
          },
          {'name': 'OtherChannel', 'title': 'Games', 'category': 'Gaming'},
        ]);
      }
      return '[]';
    });
    final dio = Dio()..httpClientAdapter = adapter;
    const source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );
    final found = await searchStreamingSource(source, 'furry', dio: dio);
    expect(found, hasLength(1));
    expect(found.single.author, 'FurryArtist');
    expect(found.single.isLive, isTrue);
    expect(found.single.thumbnailUrl, contains('preview'));
    expect(
      found.any((e) => e.title.toLowerCase().contains('favicon')),
      isFalse,
    );
    final tagged = await searchStreamingSource(
      source,
      'tag:Creative',
      dio: dio,
    );
    expect(tagged.single.author, 'FurryArtist');
    expect(
      adapter.requests.every((r) => r.uri.host == 'api.picarto.tv'),
      isTrue,
    );
    // §751: Recommended is not faked with assets.
    expect(
      streamingMenuFor(source).map((item) => item.label),
      isNot(contains('Recommended')),
    );
    expect(
      () => browseStreamingDefinedSection(
        source,
        StreamingBrowseMode.recommended,
      ),
      throwsA(isA<StateError>()),
    );
  });
}

void kick752() {
  test('§752 Kick Categories and Search are real, never assets', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path.endsWith('/subcategories')) {
        return jsonEncode({
          'data': [
            {
              'id': 1,
              'name': 'Art',
              'slug': 'art',
              'viewers': 1200,
              'banner': {'url': 'https://files.kick.com/art.webp'},
            },
          ],
        });
      }
      if (options.uri.path.endsWith('/events/browse')) {
        return jsonEncode({
          'data': {
            'events': [
              {
                'title': 'Big Event',
                'slug': 'big-event',
                'phase': 'live',
                'assets': {'thumbnail': 'https://content.kick.com/e.png'},
                'category': {'name': 'Special Events'},
              },
            ],
          },
        });
      }
      if (options.uri.path.endsWith('/info')) {
        return jsonEncode({
          'slug': 'furrykick',
          'livestream': null,
          'user': {'profile_picture': 'https://files.kick.com/me.png'},
        });
      }
      if (options.uri.path.endsWith('/clips')) {
        return jsonEncode({
          'data': {
            'clips': [
              {
                'id': 'clip1',
                'title': 'Funny clip',
                'thumbnail_url': 'https://files.kick.com/clip.jpg',
                'channel': {'slug': 'furrykick', 'username': 'FurryKick'},
              },
            ],
          },
        });
      }
      if (options.uri.path.endsWith('/user/categories/top')) {
        return jsonEncode([
          {
            'name': 'Night in the Woods',
            'slug': 'night-in-the-woods',
            'viewers': 0,
            'banner': {'src': 'https://files.kick.com/nitw.webp'},
          },
        ]);
      }
      if (options.uri.host == 'search.kick.com') {
        return jsonEncode({
          'data': {
            'livestreams': [
              {
                'title': 'Furry art live',
                'channel': {'slug': 'furrykick', 'username': 'FurryKick'},
                'category': {'name': 'Art', 'slug': 'art'},
                'thumbnail': {'src': 'https://files.kick.com/live.jpg'},
              },
            ],
            'channels': [
              {
                'slug': 'furrykick',
                'username': 'FurryKick',
                'is_live': true,
                'profile_picture': 'https://files.kick.com/pic.png',
              },
            ],
            'categories': [
              {'name': 'Art', 'slug': 'art', 'viewer_count': 1200},
            ],
          },
        });
      }
      return '{"data":[]}';
    });
    final dio = Dio()..httpClientAdapter = adapter;
    const source = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com/browse',
      secret: 'session=abc',
      authKind: 'web',
    );
    final categories = await browseStreamingDefinedSection(
      source,
      StreamingBrowseMode.categories,
      dio: dio,
    );
    expect(categories.single.title, 'Art');
    expect(categories.single.isFolder, isTrue);
    expect(categories.single.thumbnailUrl, contains('art.webp'));
    final found = await searchStreamingSource(source, 'furry', dio: dio);
    expect(found.map((e) => e.title), contains('FurryKick'));
    expect(found.any((e) => e.title.toLowerCase().contains('logo')), isFalse);
    expect(adapter.requests.every((r) => !r.uri.path.endsWith('.svg')), isTrue);
  });
}

void youtube753() {
  test('§753 YouTube sign-in opens Google login, not a dead page', () {
    final target = streamingWebSessionTarget(
      const StreamingSource(
        name: 'YouTube',
        kind: StreamingSourceKind.youtube,
        baseUrl: 'https://m.youtube.com/',
      ),
    );
    expect(target, isNotNull);
    final uri = Uri.parse(target!.url);
    expect(uri.host, 'accounts.google.com');
    expect(uri.queryParameters['service'], 'youtube');
    expect(uri.queryParameters['continue'], 'https://m.youtube.com/');
    expect(
      captureHostNavigationAllowed(
        target.url,
        Uri.parse('https://m.youtube.com/'),
      ),
      isTrue,
    );
    expect(
      captureHostNavigationAllowed(
        target.url,
        Uri.parse('https://ads.example.com/'),
      ),
      isFalse,
    );
  });
}

void youtubeSession753() {
  test('§753 YouTube session proof lights, guest does not', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {
          'SAPISID': 'x',
          '__Secure-3PAPISID': 'y',
          'LOGIN_INFO': 'z',
        },
        pageHtml: '<html>Inicio Shorts Suscripciones Tú</html>',
        pageUrl: 'https://m.youtube.com/',
        host: 'accounts.google.com',
        returnedFromExternalAuth: true,
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'VISITOR_INFO1_LIVE': 'x', 'YSC': 'y', 'PREF': 'z'},
        pageHtml: '<html>Sign in</html>',
        pageUrl: 'https://m.youtube.com/',
        host: 'accounts.google.com',
      ),
      isFalse,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'SAPISID': 'x', 'LOGIN_INFO': 'z'},
        pageHtml: '<input type="password">',
        pageUrl: 'https://accounts.google.com/ServiceLogin',
        host: 'accounts.google.com',
      ),
      isFalse,
    );
  });
}
