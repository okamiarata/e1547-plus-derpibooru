import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §899 (Okami 2026-12-21 21:22-21:23 CST, desktop
/// §895): «El menu no esta marcando en que seccion
/// estoy, y me aparece eso en recommended de picarto
/// en escritorio» + «Los streams de picarto se
/// reproducen en escritorio, pero los videos no».
void main() {
  const StreamingSource signed = StreamingSource(
    name: 'okamiarata',
    kind: StreamingSourceKind.picarto,
    baseUrl: 'https://picarto.tv',
    secret: 'session=abc; __fluffy_bearer=tok123',
    authKind: 'web',
  );

  test('§899 Picarto headers lift the Web Storage Bearer', () {
    final Map<String, String> headers = picartoApiHeaders(signed);
    expect(headers['Authorization'], 'Bearer tok123');
    // The pseudo-cookie never rides as a cookie.
    expect(headers['Cookie'], 'session=abc');
    expect(picartoSessionHasBearer(signed), isTrue);
    const StreamingSource cookieOnly = StreamingSource(
      name: 'okamiarata',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
      secret: 'session=abc',
      authKind: 'web',
    );
    expect(picartoSessionHasBearer(cookieOnly), isFalse);
    expect(picartoApiHeaders(cookieOnly), isNot(contains('Authorization')));
  });

  test('§899 user id falls back to the public channel detail', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final bool isMe = options.path.contains('ptvapi');
          handler.resolve(
            Response<Object?>(
              requestOptions: options,
              statusCode: 200,
              data: isMe
                  ? {
                      'errors': [
                        {'message': 'Unauthenticated.'},
                      ],
                      'data': {'me': null},
                    }
                  : {
                      'channel': {'id': 4242, 'name': 'OkamiArata'},
                    },
            ),
          );
        },
      ),
    );
    expect(await fetchPicartoUserId(signed, dio: dio), '4242');
  });

  test('§899 recordings resolve their own HLS, never the live', () {
    const String video = 'https://picarto.tv/canal/videos/1062920';
    expect(picartoVideoParts(video)!.channel, 'canal');
    expect(picartoVideoParts(video)!.id, '1062920');
    expect(
      picartoVideoParts('https://picarto.tv/videopopout/1062920')!.channel,
      '',
    );
    expect(picartoVideoParts('https://picarto.tv/canal'), isNull);
    // The fallback window is the recording player.
    expect(
      embeddedPlayerUrlFor(video),
      'https://picarto.tv/videopopout/1062920',
    );
    expect(
      embeddedPlayerUrlFor('https://picarto.tv/canal'),
      'https://picarto.tv/streampopout/canal/public',
    );
    // Integrated route: channel-videos HLS by exact id.
    expect(
      picartoChannelVideosApiUrl(video),
      'https://api.picarto.tv/api/v1/channel/name/canal/videos',
    );
    expect(picartoChannelDetailApiUrl(video), isNull);
    expect(desktopIntegratedKind(video), DesktopIntegratedKind.picarto);
    expect(desktopIntegratedIsLive(video), isFalse);
    expect(desktopIntegratedIsLive('https://picarto.tv/canal'), isTrue);
    final Object? rows = jsonDecode(
      '[{"id":1,"file":"https://recording.example/other/index.m3u8"},'
      '{"id":1062920,"file":"https://recording.example/v/index.m3u8"}]',
    );
    expect(
      picartoVideoStreamFromData(video, rows),
      'https://recording.example/v/index.m3u8',
    );
    expect(picartoVideoStreamFromData(video, const []), isNull);
  });

  test('§899 extra tabs observe their own menu selection', () {
    // Wiring guard: the extra-tab Navigator carries a
    // DrawerSelectionObserver (primary-only before
    // §899) and tab switches sync the shared selection.
    final String tabs = File(
      'lib/app/widget/workspace_tabs.dart',
    ).readAsStringSync();
    expect(tabs, contains('_selectionObserverFor(id)'));
    expect(tabs, contains('DrawerSelectionObserver('));
    expect(tabs, contains('_primarySelection'));
    // Split secondary keeps §393: no observer there.
    final String split = File(
      'lib/app/widget/split_view.dart',
    ).readAsStringSync();
    expect(split, isNot(contains('DrawerSelectionObserver')));
  });
}
