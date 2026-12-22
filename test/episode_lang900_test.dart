import 'dart:io';

import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:e1547/shared/data/hosts.dart';
import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §900 (Okami 2026-12-21 21:42 CST, AniPM playing on
/// §899): «Ya carga anipm, ahora solo falta agregar a
/// anikoto y anipm botones para elegir si se
/// reproducira la version subtitulada o doblada, y el
/// lenguaje de los subtitulos». Plus 21:43 CST: «Y el
/// sign in de anipm sigue en negro».
void main() {
  const String aniPm = 'https://anipm.pk/anime/beastars-123?ep=1';
  const String anikoto =
      'https://anikoto.cz/watch/i-m-dating-a-dark-summoner-3cccf/ep-2';

  test('§900 sub/dub is a URL rewrite with one identity', () {
    expect(episodeLangChoiceSupported(aniPm), isTrue);
    expect(episodeLangChoiceSupported(anikoto), isTrue);
    expect(episodeLangChoiceSupported('https://anipm.pk/anime/x'), isFalse);
    expect(episodeLangOf(aniPm), 'sub');
    expect(episodeLangOf('$aniPm&lang=dub'), 'dub');
    expect(episodeLangOf(anikoto), 'sub');
    expect(episodeLangOf('$anikoto?type=dub'), 'dub');
    // Same episode, same choice key, either version.
    expect(
      episodeLangChoiceKey(aniPm),
      episodeLangChoiceKey('$aniPm&lang=dub'),
    );
    expect(
      episodeLangChoiceKey(anikoto),
      episodeLangChoiceKey('$anikoto?type=dub'),
    );
    expect(episodeUrlWithLang(aniPm, 'dub'), contains('lang=dub'));
    expect(episodeUrlWithLang(aniPm, 'dub'), contains('ep=1'));
    expect(episodeUrlWithLang(anikoto, 'dub'), contains('type=dub'));
    expect(
      episodeUrlWithLang('$anikoto?type=dub', 'sub'),
      contains('type=sub'),
    );
    // Off-source links pass through untouched.
    expect(
      episodeUrlWithLang('https://example.com/watch/1', 'dub'),
      'https://example.com/watch/1',
    );
  });

  test('§900 availability comes from the site answers', () {
    // AniPM bootstrap (HAR anipm-open-episode shape).
    final availability = aniPmAvailabilityFromBootstrap({
      'availability': {'sub': true, 'dub': false},
      'effectiveLanguage': 'sub',
    })!;
    expect(availability.sub, isTrue);
    expect(availability.dub, isFalse);
    expect(availability.effective, 'sub');
    expect(aniPmAvailabilityFromBootstrap({'x': 1}), isNull);
    // Anikoto server list: only SUB servers listed
    // (verified live guest 2026-12-21) means no dub,
    // whatever the episode anchor flags claim.
    expect(
      anikotoServerTypesFromListData({
        'status': 200,
        'result':
            '<div class="type" data-type="sub"><ul>'
            '<li data-link-id="a">Vidstream-1</li></ul></div>',
      }),
      {'sub'},
    );
    expect(
      anikotoServerTypesFromListData({
        'status': 200,
        'result': '<div data-type="sub"></div><div data-type="dub"></div>',
      }),
      {'sub', 'dub'},
    );
    expect(anikotoServerTypesFromListData({'status': 404}), isEmpty);
  });

  test('§900 subtitle tracks parse from both players', () {
    // Settlar embed session (HAR shape): dub carries
    // English CC, subhard answers an empty list.
    final aniPmTracks = aniPmSubtitleTracksFromEmbedSession({
      'subtitles': [
        {
          'url': 'https://media.settlar.io/cc.vtt',
          'label': 'English CC (Dub)',
          'srclang': 'en',
          'default': true,
        },
        {'url': 'https://media.settlar.io/es.vtt', 'srclang': 'es'},
        {'url': 'not-a-url', 'label': 'Broken'},
      ],
    });
    expect(aniPmTracks, hasLength(2));
    expect(aniPmTracks.first.label, 'English CC (Dub)');
    expect(aniPmTracks.first.isDefault, isTrue);
    expect(aniPmTracks.last.label, 'es');
    expect(aniPmSubtitleTracksFromEmbedSession({'subtitles': []}), isEmpty);
    // Megaplay getSources (verified live guest shape).
    final anikotoTracks = anikotoSubtitleTracksFromSources({
      'tracks': [
        {
          'file': 'https://megaplay.buzz/cc/en.vtt',
          'label': 'English (HIDIVE English)',
          'kind': 'captions',
          'default': true,
        },
        {
          'file': 'https://megaplay.buzz/thumbs.vtt',
          'label': 'thumbnails',
          'kind': 'thumbnails',
        },
      ],
      'enc': 'encrypted-sources',
    });
    expect(anikotoTracks, hasLength(1));
    expect(anikotoTracks.single.label, 'English (HIDIVE English)');
    expect(
      anikotoEmbedDataIdFromHtml(
        '<div id="megaplay-player" data-id="180559" '
        'data-realid="522581"></div>',
      ),
      '180559',
    );
    expect(
      anikotoSourcesApiUrl(
        'https://megaplay.buzz/videojs/stream/s-2/1/sub',
        '180559',
      ),
      contains('/videojs/stream/getSourcesNew?id=180559'),
    );
    // The in-page choice script names the wanted
    // label, and null turns every track off.
    expect(subtitleTrackSelectionJs('English'), contains("'English'"));
    expect(subtitleTrackSelectionJs(null), contains('var wanted = null'));
    expect(subtitleTrackSelectionJs("a'b"), contains(r"a\'b"));
  });

  test('§900 AniPM sign-in bridge family is allowed', () {
    // Verified live guest 2026-12-21: AniPM redirects
    // on load to /api/auth/bridge/start, which 302s
    // to ani.pm — refusing that hop was the black
    // sign-in. Sister origins ani.nz/ani.vg ride too;
    // ad hosts stay refused.
    for (final String url in [
      'https://anipm.pk/api/auth/bridge/start?return=%2F',
      'https://ani.pm/api/auth/bridge/issue?state=x',
      'https://ani.nz/',
      'https://ani.vg/',
      'https://accounts.google.com/o/oauth2/v2/auth',
      'https://discord.com/oauth2/authorize',
    ]) {
      expect(
        captureHostNavigationAllowed('https://anipm.pk', Uri.parse(url)),
        isTrue,
        reason: url,
      );
    }
    expect(
      captureHostNavigationAllowed(
        'https://anipm.pk',
        Uri.parse('https://ads.example.com/pop'),
      ),
      isFalse,
    );
  });

  test('§900 blank is visible, not SSR probe text', () {
    // AniPM's SSR shell: long hidden text, nothing
    // visible — the §896 text measure said not blank
    // over a black page and never bannered.
    expect(streamingCapturePageBlank('x' * 500), isFalse);
    expect(streamingCaptureVisibleBlank((chars: 0, elements: 0)), isTrue);
    expect(streamingCaptureVisibleBlank((chars: 12, elements: 1)), isTrue);
    expect(streamingCaptureVisibleBlank((chars: 400, elements: 30)), isFalse);
    expect(parseStreamingCaptureVisibleProbe('{"chars":0,"elements":0}'), (
      chars: 0,
      elements: 0,
    ));
    expect(
      parseStreamingCaptureVisibleProbe('"{\\"chars\\":9,\\"elements\\":2}"'),
      (chars: 9, elements: 2),
    );
    expect(parseStreamingCaptureVisibleProbe('nope'), isNull);
  });

  test('§900 buttons wired in the shared player', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_episodeChoiceControls'));
    expect(video, contains("context.tr('Subtitled')"));
    expect(video, contains("context.tr('Dubbed')"));
    expect(video, contains("context.tr('Subtitle language')"));
    expect(video, contains('_probeEpisodeChoices'));
    // Detail row and fullscreen overlay both offer it.
    expect(video.split('_episodeChoiceControls(context)').length, 3);
    final String capture = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    // Mobile and desktop captures both measure visible
    // blank, not just probe text.
    expect(
      capture.split('streamingCaptureVisibleProbeScript').length,
      greaterThanOrEqualTo(3),
    );
  });
}
