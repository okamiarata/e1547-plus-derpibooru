import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §693 (Okami 2026-12-18 10:07 CST): LISTEN.moe radio.
// Streams + now-playing gateway are public (guest, no
// API key — the account API token is only for account
// features). J-Pop and K-Pop presets, MP3 fallback
// stream, gateway WebSocket metadata.
void main() {
  test('§693 LISTEN.moe presets Radio guest, no API key', () {
    final List<StreamingPreset> presets = streamingPresets
        .where((p) => p.name.startsWith('LISTEN.moe'))
        .toList();
    expect(presets.map((p) => p.name), [
      'LISTEN.moe J-Pop',
      'LISTEN.moe K-Pop',
    ]);
    for (final StreamingPreset preset in presets) {
      expect(preset.kind, StreamingSourceKind.radio);
      expect(preset.category, MultimediaSourceCategory.radio);
      expect(preset.nsfw, isFalse);
      expect(preset.authOptions, ['none']);
      expect(Uri.parse(preset.faviconUrl).host, 'listen.moe');
    }
    expect(presets.first.defaultUrl, listenMoeJpop.fallbackUrl);
    expect(presets.last.defaultUrl, listenMoeKpop.fallbackUrl);
    // Siblings stay.
    expect(streamingPresets.any((p) => p.name == 'PonyvilleFM One'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Nightride FM'), isTrue);
  });

  test('§693 channel mapping stream + fallback, others null', () {
    expect(listenMoeChannelForUrl('https://listen.moe/stream'), listenMoeJpop);
    expect(
      listenMoeChannelForUrl('https://listen.moe/fallback'),
      listenMoeJpop,
    );
    expect(
      listenMoeChannelForUrl('https://listen.moe/kpop/stream'),
      listenMoeKpop,
    );
    expect(
      listenMoeChannelForUrl('https://listen.moe/kpop/fallback'),
      listenMoeKpop,
    );
    expect(listenMoeChannelForUrl('https://listen.moe/'), isNull);
    expect(
      listenMoeChannelForUrl('https://dj.bronyradio.com/streamhq.mp3'),
      isNull,
    );
    expect(listenMoeJpop.gatewayUrl, 'wss://listen.moe/gateway_v2');
    expect(listenMoeKpop.gatewayUrl, 'wss://listen.moe/kpop/gateway_v2');
  });

  test('§693 gateway message parse: heartbeat + song + cover', () {
    final heartbeat = parseListenMoeMessage(
      jsonEncode({
        'op': 0,
        'd': {'heartbeat': 45000},
      }),
    );
    expect(heartbeat.heartbeatMs, 45000);
    expect(heartbeat.song, isNull);

    final parsed = parseListenMoeMessage(
      jsonEncode({
        'op': 1,
        't': 'TRACK_UPDATE',
        'd': {
          'song': {
            'id': 1,
            'title': 'Example Song',
            'artists': [
              {'id': 2, 'name': '例', 'nameRomaji': 'Example Artist'},
              {'id': 3, 'name': 'Second'},
            ],
            'albums': [
              {'id': 4, 'name': 'Example Album', 'image': 'example-cover.jpg'},
            ],
          },
          'startTime': '2026-12-18T16:00:00.000Z',
        },
      }),
    );
    expect(parsed.song?.title, 'Example Song');
    expect(parsed.song?.artists, ['Example Artist', 'Second']);
    expect(parsed.song?.album, 'Example Album');
    expect(
      parsed.song?.coverUrl,
      'https://cdn.listen.moe/covers/example-cover.jpg',
    );
    expect(parsed.song?.display, 'Example Artist, Second - Example Song');

    // Events / malformed frames never fake a song.
    expect(parseListenMoeMessage('not json').song, isNull);
    expect(
      parseListenMoeMessage(
        jsonEncode({
          'op': 1,
          'd': {'event': {}},
        }),
      ).song,
      isNull,
    );
    expect(
      parseListenMoeMessage(
        jsonEncode({
          'op': 1,
          'd': {
            'song': {'title': ''},
          },
        }),
      ).song,
      isNull,
    );
  });

  test('§693 gateway stream: song arrives, ping op 9 sent', () async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    final Completer<void> pinged = Completer<void>();
    unawaited(() async {
      await for (final HttpRequest request in server) {
        final WebSocket socket = await WebSocketTransformer.upgrade(request);
        socket.add(
          jsonEncode({
            'op': 0,
            'd': {'heartbeat': 1000},
          }),
        );
        socket.add(
          jsonEncode({
            'op': 1,
            'd': {
              'song': {
                'title': 'Live Song',
                'artists': [
                  {'name': 'Live Artist'},
                ],
                'albums': <Object?>[],
              },
            },
          }),
        );
        socket.listen((Object? message) {
          final Object? decoded = jsonDecode('$message');
          if (decoded is Map && decoded['op'] == 9 && !pinged.isCompleted) {
            pinged.complete();
            unawaited(socket.close());
          }
        });
      }
    }());
    try {
      final Stream<ListenMoeNowPlaying> stream = listenMoeNowPlayingStream(
        'https://listen.moe/fallback',
        connect: (uri) {
          expect(uri.toString(), 'wss://listen.moe/gateway_v2');
          return WebSocket.connect('ws://127.0.0.1:${server.port}/');
        },
      );
      final Completer<ListenMoeNowPlaying> firstSong =
          Completer<ListenMoeNowPlaying>();
      final StreamSubscription<ListenMoeNowPlaying> sub = stream.listen((song) {
        if (!firstSong.isCompleted) firstSong.complete(song);
      });
      final ListenMoeNowPlaying song = await firstSong.future.timeout(
        const Duration(seconds: 5),
      );
      expect(song.display, 'Live Artist - Live Song');
      await pinged.future.timeout(const Duration(seconds: 5));
      await sub.cancel();
    } finally {
      await server.close(force: true);
    }
    // Non-LISTEN.moe stations get no gateway at all.
    expect(
      await listenMoeNowPlayingStream(
        'https://dj.bronyradio.com/streamhq.mp3',
      ).isEmpty,
      isTrue,
    );
  });

  test('§693 browse entry is the playable radio station', () async {
    const StreamingSource source = StreamingSource(
      name: 'LISTEN.moe J-Pop',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://listen.moe/fallback',
      categoryOverride: MultimediaSourceCategory.radio,
    );
    final List<StreamingEntry> entries = await browseStreamingSource(source);
    expect(entries, hasLength(1));
    expect(entries.single.title, 'LISTEN.moe J-Pop');
    expect(entries.single.url, 'https://listen.moe/fallback');
    expect(entries.single.mediaKind, PlaylistMediaKind.audio);
    expect(entries.single.playlistSourceKind, PlaylistSourceKind.radio);
    expect(entries.single.nsfw, isFalse);
  });
}
