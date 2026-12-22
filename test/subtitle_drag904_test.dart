import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/shared/widget/video.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

/// §904 (Okami 2026-12-22 00:23 CST probando §901,
/// captura Anikoto Beastars ep. 1 Doblado, menú
/// Captions del player abierto): «No me deja
/// arrastrar la opcion de subtitulos para elegir el
/// idioma». En la captura el chip de la app decía
/// «No subtitle tracks» deshabilitado mientras el
/// player listaba Dutch/English/Finnish/French…
/// 00:25 CST: «En pantalla completa los controles se
/// enciman al video y tapan los suptitulo».
/// 00:26 CST: «Es posible que en esos botones que
/// agregamos venga un bogon desplegable con los
/// idiomas de los subtitulos?».
void main() {
  test('§904 sources routes: player route first, plain fallback', () {
    final List<String> urls = anikotoSourcesApiUrls(
      'https://megaplay.buzz/stream/s-2/141885/sub',
      '141885',
    );
    expect(urls, hasLength(2));
    expect(urls.first, contains('/videojs/stream/getSourcesNew?id=141885'));
    expect(urls.last, contains('/videojs/stream/getSources?id=141885'));
    // Singular helper keeps the player route (§900).
    expect(
      anikotoSourcesApiUrl('https://megaplay.buzz/x', '141885'),
      urls.first,
    );
    // Host comes from the embed, never hardcoded wrong.
    expect(
      anikotoSourcesApiUrls('https://example.net/e', '7').first,
      startsWith('https://example.net/'),
    );
    expect(
      anikotoSourcesApiUrls('', '7').first,
      startsWith('https://megaplay.buzz/'),
    );
  });

  test('§904 the captions list the player showed parses whole', () {
    // Shape verified live guest 2026-12-22, Beastars
    // ep. 1 dub: getSourcesNew 403 without the
    // X-Requested-With header, 200 with it; plain
    // getSources 200 either way. Both answer tracks[]
    // with the languages in Okami's capture and more.
    final tracks = anikotoSubtitleTracksFromSources({
      'tracks': [
        {
          'file': 'https://cdn.example/nl.vtt',
          'label': 'Dutch',
          'kind': 'captions',
        },
        {
          'file': 'https://cdn.example/en.vtt',
          'label': 'English',
          'kind': 'captions',
          'default': true,
        },
        {
          'file': 'https://cdn.example/fi.vtt',
          'label': 'Finnish',
          'kind': 'captions',
        },
        {
          'file': 'https://cdn.example/fr.vtt',
          'label': 'French',
          'kind': 'captions',
        },
        {
          'file': 'https://cdn.example/thumbs.vtt',
          'label': 'thumbnails',
          'kind': 'thumbnails',
        },
      ],
    });
    expect(tracks.map((track) => track.label), [
      'Dutch',
      'English',
      'Finnish',
      'French',
    ]);
    expect(tracks[1].isDefault, isTrue);
    // A failed probe (null) is not an empty answer:
    // the parser alone cannot tell them apart, so the
    // probe must not cache on null (wiring below).
    expect(anikotoSubtitleTracksFromSources(null), isEmpty);
  });

  test('§904 player WebView claims its drags', () {
    final recognizers = embeddedPlayerGestureRecognizers();
    final List<Type> types = [
      for (final factory in recognizers) factory.constructor().runtimeType,
    ];
    expect(types, contains(VerticalDragGestureRecognizer));
    expect(types, contains(HorizontalDragGestureRecognizer));
    final String source = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(
      source,
      contains('gestureRecognizers: embeddedPlayerGestureRecognizers()'),
    );
  });

  test('§904 probe sends the player header and never caches failure', () {
    final String source = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // The header getSourcesNew demands (403 without).
    expect(source, contains("'X-Requested-With': 'XMLHttpRequest'"));
    expect(source, contains('anikotoSourcesApiUrls(embed, dataId)'));
    // Cache only on a real answer, both sources: a
    // failed probe leaves the subtitle chip enabled
    // instead of «No subtitle tracks» forever.
    expect(source, contains('if (sources != null)'));
    expect(source, contains('if (session != null)'));
    expect(
      source,
      isNot(contains('anikotoSubtitleTracksFromSources(\n              await')),
    );
  });

  test('§904 fullscreen choices sit below the stage, never on it', () {
    final String source = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    // The §900 bottom overlay over the video is gone.
    expect(
      source,
      isNot(contains('Positioned(\n                    left: 0,')),
    );
    // Stage in Expanded, choices in their own row below.
    expect(
      source,
      contains('Expanded(\n                  child: LayoutBuilder('),
    );
    expect(source, contains('padding: const EdgeInsets.fromLTRB(8, 4, 8, 8)'));
  });

  test('§904 subtitle chip is a visible language dropdown', () {
    final String source = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(source, contains('PopupMenuButton<String>('));
    expect(source, contains('Icons.arrow_drop_down'));
    // Opening it re-probes unknown tracks instead of
    // an empty menu forever.
    expect(source, contains('onOpened: () {'));
    expect(
      source,
      contains('if (tracks == null) unawaited(_probeEpisodeChoices());'),
    );
    // Menu still lists Default + off + every language.
    expect(source, contains("value: '__default__'"));
    expect(source, contains("value: '__off__'"));
    expect(source, contains('for (final EpisodeSubtitleTrack track in tracks'));
  });
}
