import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §755 Jellyfin sign-in (Okami 2026-12-19 23:28 CST:
/// server token + plain username → «Could not reach»)
/// and §756 TikTok Video preset / Live sections
/// (23:29–23:31 CST: only TikTok Live in Add, worker
/// .js assets and Friends/Hot on Live, fake
/// «category» cards).
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final ({int status, String body}) Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    final result = handler(options);
    return ResponseBody.fromString(
      result.body,
      result.status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

StreamingSource jellyfin({String authKind = 'pat'}) => StreamingSource(
  name: 'Jellyfin',
  kind: StreamingSourceKind.jellyfin,
  baseUrl: 'https://jelly.example.com',
  username: 'okami',
  secret: 'typed-secret',
  authKind: authKind,
);

void main() {
  test('§755 password login uses AuthenticateByName + headers', () async {
    final adapter = _Adapter(
      (_) => (
        status: 200,
        body: jsonEncode({
          'AccessToken': 'session-token',
          'User': {'Id': 'user-id-1', 'Name': 'okami'},
        }),
      ),
    );
    final validated = await validateOwnServerSignIn(
      jellyfin(authKind: 'password'),
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(validated.username, 'user-id-1');
    expect(validated.secret, 'session-token');
    final request = adapter.requests.single;
    expect(request.uri.path, '/Users/AuthenticateByName');
    expect(request.headers['X-Emby-Authorization'], contains('MediaBrowser'));
    expect(request.headers['Authorization'], contains('FluffyHoofs'));
  });

  test('§755 API key resolves user by name, never as password', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path == '/Users/Me') {
        return (status: 401, body: '');
      }
      if (options.uri.path == '/Users') {
        return (
          status: 200,
          body: jsonEncode([
            {'Id': 'user-id-2', 'Name': 'Okami'},
          ]),
        );
      }
      return (status: 404, body: '');
    });
    final validated = await validateOwnServerSignIn(
      jellyfin(authKind: 'api-key'),
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(validated.username, 'user-id-2');
    expect(validated.secret, 'typed-secret');
    expect(
      adapter.requests.map((r) => r.uri.path),
      isNot(contains('/Users/AuthenticateByName')),
    );
    expect(
      adapter.requests.first.headers['X-Emby-Token'],
      'typed-secret',
    );
  });

  test('§755 legacy pat token-or-password falls back to password', () async {
    final adapter = _Adapter((options) {
      if (options.uri.path == '/Users/AuthenticateByName') {
        return (
          status: 200,
          body: jsonEncode({
            'AccessToken': 'session-token',
            'User': {'Id': 'user-id-3'},
          }),
        );
      }
      return (status: 401, body: '');
    });
    final validated = await validateOwnServerSignIn(
      jellyfin(),
      dio: Dio()..httpClientAdapter = adapter,
    );
    expect(validated.username, 'user-id-3');
    expect(validated.secret, 'session-token');
  });

  test('§755 errors distinguish credentials, base path, transport', () {
    final source = jellyfin();
    DioException withStatus(int status) => DioException(
      requestOptions: RequestOptions(path: '/'),
      response: Response(
        requestOptions: RequestOptions(path: '/'),
        statusCode: status,
      ),
      type: DioExceptionType.badResponse,
    );
    expect(ownServerErrorMessage(source, withStatus(401)), contains('rejected'));
    expect(ownServerErrorMessage(source, withStatus(404)), contains('base'));
    expect(ownServerErrorMessage(source, withStatus(502)), contains('proxy'));
    final timeout = DioException(
      requestOptions: RequestOptions(path: '/'),
      type: DioExceptionType.connectionTimeout,
    );
    expect(ownServerErrorMessage(source, timeout), contains('in time'));
    final closed = DioException(
      requestOptions: RequestOptions(path: '/'),
      type: DioExceptionType.connectionError,
      error: const SocketException('Connection closed before full header'),
    );
    expect(ownServerErrorMessage(source, closed), contains('closed'));
    // Bare LAN host:port is http, bare host stays https.
    expect(
      normalizeOwnServerUrl(
        StreamingSourceKind.jellyfin,
        '192.168.1.10:8096',
      ),
      'http://192.168.1.10:8096',
    );
    expect(
      normalizeOwnServerUrl(StreamingSourceKind.jellyfin, 'jelly.example.com'),
      'https://jelly.example.com',
    );
    // Preset offers the two real sign-ins, no app password.
    final preset = streamingPresets.firstWhere(
      (p) => p.kind == StreamingSourceKind.jellyfin,
    );
    expect(preset.authOptions, ['password', 'api-key']);
  });

  test('§756 TikTok Video preset in Streaming beside Live', () {
    final streaming = streamingPresets.where(
      (p) =>
          p.category == MultimediaSourceCategory.streaming &&
          p.kind == StreamingSourceKind.tiktok,
    );
    expect(
      streaming.map((p) => p.name),
      containsAll(['TikTok Video', 'TikTok Live']),
    );
    final video = streaming.firstWhere((p) => p.name == 'TikTok Video');
    expect(video.defaultUrl, 'https://www.tiktok.com/foryou');
    expect(video.faviconUrl, isNotEmpty);

    const live = StreamingSource(
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    const normal = StreamingSource(
      name: 'TikTok Video',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/foryou',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    expect(tiktokIsLive(live), isTrue);
    expect(tiktokIsLive(normal), isFalse);
    final liveMenu = streamingMenuFor(live).map((i) => i.label);
    expect(liveMenu, isNot(contains('Hot')));
    expect(liveMenu, containsAll(['Home', 'Categories', 'Events', 'Profile']));
    final videoMenu = streamingMenuFor(normal).map((i) => i.label);
    expect(videoMenu, containsAll(['Home', 'Hot', 'Favourites', 'Playlists']));
    expect(streamingHasMyCategories(live), isTrue);
    expect(streamingHasMyCategories(normal), isFalse);
    // Variant rides the remembered row; menus never mix.
    final parsed = streamingActiveSourceParse(streamingActiveSourceRow(normal));
    expect(parsed.variant, 'video');
    expect(
      streamingActiveMenu(
        StreamingSourceKind.tiktok,
        MultimediaSourceCategory.streaming,
        variant: parsed.variant,
      ).map((i) => i.label),
      contains('Hot'),
    );
    expect(
      streamingActiveMenu(
        StreamingSourceKind.tiktok,
        MultimediaSourceCategory.streaming,
        variant: 'live',
      ).map((i) => i.label),
      isNot(contains('Hot')),
    );
  });

  test('§756 Live cards: no worker assets, real lives only', () {
    const live = StreamingSource(
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    const html = '''
      <a href="https://lf16-tiktok-web.tiktokcdn-us.com/obj/static/js/veworker.123.js">x</a>
      <a href="/live/alpha-video-load-worker.456.js">y</a>
      <a href="/@someone/live" title="Someone live">live</a>
      <a href="/@other/video/123456" title="A video">video</a>
    ''';
    final entries = parseStreamingDefinedCards(
      html,
      live,
      'https://www.tiktok.com/live',
    );
    expect(entries.map((e) => e.title), ['Someone live', 'A video']);
    expect(entries.first.isLive, isTrue);
  });

  test('§756 Live Categories tree folders, no fake category', () {
    const html = '''
      <a href="/live/category">All</a>
      <a href="/live/category/gaming">Gaming</a>
      <a href="/live/category/lifestyle">Lifestyle</a>
      <a href="/live/category/gaming/Grand_Theft_Auto_VI">GTA</a>
      <a href="/live/category/lifestyle/chatting">Chatting</a>
    ''';
    final folders = parseTikTokLiveCategoryFolders(
      html,
      'https://www.tiktok.com/live/category',
    );
    expect(
      folders.map((f) => f.title),
      containsAll(['Gaming', 'Lifestyle', 'Grand Theft Auto VI', 'Chatting']),
    );
    expect(folders.every((f) => f.isFolder), isTrue);
    expect(folders.map((f) => f.title), isNot(contains('Category')));
  });

  test('§756 Hot on Live is honest, Friends is Video-only in UI', () async {
    const live = StreamingSource(
      name: 'TikTok Live',
      kind: StreamingSourceKind.tiktok,
      baseUrl: 'https://www.tiktok.com/live',
      categoryOverride: MultimediaSourceCategory.streaming,
    );
    await expectLater(
      browseStreamingDefinedSection(live, StreamingBrowseMode.popular),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('TikTok Video'),
        ),
      ),
    );
    // Following guest + Favourites on Live: honest, no fake cards.
    await expectLater(
      browseStreamingDefinedSection(live, StreamingBrowseMode.follows),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('website session'),
        ),
      ),
    );
    await expectLater(
      browseStreamingDefinedSection(live, StreamingBrowseMode.favourites),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('TikTok Video'),
        ),
      ),
    );
    final widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('!tiktokIsLive(_source)'));
    expect(widget, contains("'Username and password'"));
  });
}
