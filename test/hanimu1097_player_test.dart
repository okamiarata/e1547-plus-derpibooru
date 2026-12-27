import 'dart:convert';
import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1097: Hanimu plays only through its official embed
/// (controls=0) driven by the official postMessage
/// protocol — no stream extraction, no integrated kind,
/// nothing drawn over the image.
void main() {
  group('§1097 hanimuOfficialEmbedUrl', () {
    test('title page becomes the controls=0 embed', () {
      expect(
        hanimuOfficialEmbedUrl('https://hanimu.tv/hentai/some-title-1'),
        'https://hanimu.tv/embed/some-title-1?controls=0',
      );
    });

    test('embed entry is normalized to controls=0', () {
      expect(
        hanimuOfficialEmbedUrl(
          'https://hanimu.tv/embed/some-title-1?controls=1',
        ),
        'https://hanimu.tv/embed/some-title-1?controls=0',
      );
    });

    test('start offset and muted ride along', () {
      final String? url = hanimuOfficialEmbedUrl(
        'https://hanimu.tv/hentai/some-title-1?t=90&muted=1',
      );
      expect(url, contains('controls=0'));
      expect(url, contains('t=90'));
      expect(url, contains('muted=1'));
      expect(
        hanimuOfficialEmbedUrl('https://hanimu.tv/embed/some-title-1?start=30'),
        contains('t=30'),
      );
    });

    test('non-playable and foreign URLs are refused', () {
      expect(hanimuOfficialEmbedUrl('https://hanimu.tv/'), isNull);
      expect(hanimuOfficialEmbedUrl('https://hanimu.tv/hentai'), isNull);
      expect(hanimuOfficialEmbedUrl('https://example.com/hentai/x'), isNull);
      expect(hanimuOfficialEmbedUrl('not a url'), isNull);
    });

    test('shared embed routing recognizes Hanimu, never episode', () {
      const String page = 'https://hanimu.tv/hentai/some-title-1';
      expect(
        embeddedPlayerUrlFor(page),
        'https://hanimu.tv/embed/some-title-1?controls=0',
      );
      expect(isEmbedPlayerUrl(page), isTrue);
      expect(embeddedPlayerNeedsIframeWrapper(page), isTrue);
      // No isolation/extraction leg may ever claim it.
      expect(isEpisodePageUrl(page), isFalse);
      expect(desktopIntegratedKind(page), isNull);
      expect(
        canonicalExternalVideoUrl(
          'https://hanimu.tv/embed/some-title-1?controls=0',
        ),
        page,
      );
    });
  });

  group('§1097 bridge wrapper HTML', () {
    final String html = hanimuEmbeddedIframePlayerHtml(
      'https://hanimu.tv/embed/some-title-1?controls=0',
    );

    test('origin and protocol are validated inbound', () {
      expect(html, contains('e.origin!=="https://hanimu.tv"'));
      expect(html, contains('data.protocol!=="hanimu-embed"'));
    });

    test('events forward to the channel and the drain queue', () {
      expect(html, contains('window.FluffyHanimuPlayer.postMessage'));
      expect(html, contains('window.__fluffyHanimuDrain'));
    });

    test('commands post to the exact hanimu.tv origin, hello on load', () {
      expect(html, contains('window.__fluffyHanimuPost'));
      expect(html, contains('postMessage(obj,"https://hanimu.tv")'));
      expect(html, contains('method:"hello"'));
    });

    test('iframe grants no fullscreen (one app fullscreen)', () {
      expect(html, isNot(contains('allowfullscreen')));
      expect(html, isNot(contains('fullscreen;')));
    });
  });

  group('§1097 navigation', () {
    test('mobile wrapper may reach hanimu.tv, not ad/foreign hosts', () {
      expect(
        embeddedNavigationAllowed(
          pageUrl: embedPlayerBaseUrl,
          requestUrl: 'https://hanimu.tv/embed/some-title-1?controls=0',
          isMainFrame: true,
        ),
        isTrue,
      );
      expect(
        embeddedNavigationAllowed(
          pageUrl: embedPlayerBaseUrl,
          requestUrl: 'https://example.com/landing',
          isMainFrame: true,
        ),
        isFalse,
      );
    });

    test('desktop loopback wrapper frames hanimu.tv only', () {
      expect(
        desktopEmbedNavigationAllowed(
          pageUrl: 'https://hanimu.tv/hentai/some-title-1',
          launchUrl: 'http://127.0.0.1:4242/',
          requestUrl: 'https://hanimu.tv/embed/some-title-1?controls=0',
        ),
        isTrue,
      );
      expect(
        desktopEmbedNavigationAllowed(
          pageUrl: 'https://hanimu.tv/hentai/some-title-1',
          launchUrl: 'http://127.0.0.1:4242/',
          requestUrl: 'https://example.com/landing',
        ),
        isFalse,
      );
    });

    test('top-level embed stays on its /embed path', () {
      expect(
        desktopEmbedNavigationAllowed(
          pageUrl: 'https://hanimu.tv/hentai/some-title-1',
          launchUrl: 'https://hanimu.tv/embed/some-title-1?controls=0',
          requestUrl: 'https://hanimu.tv/hentai/some-title-1',
        ),
        isFalse,
      );
    });
  });

  group('§1097 protocol parse', () {
    test('command JSON carries protocol, version, method, args', () {
      final Object? decoded = jsonDecode(
        hanimuEmbedCommandJson('seek', args: [42.5]),
      );
      expect(decoded, isA<Map>());
      final Map map = decoded! as Map;
      expect(map['protocol'], 'hanimu-embed');
      expect(map['version'], 1);
      expect(map['type'], 'command');
      expect(map['method'], 'seek');
      expect(map['args'], [42.5]);
    });

    test('ready event parses state and quality heights', () {
      final HanimuEmbedMessage? message = parseHanimuEmbedMessage(
        jsonEncode({
          'protocol': 'hanimu-embed',
          'version': 1,
          'type': 'event',
          'event': 'ready',
          'state': {
            'loaded': true,
            'playing': false,
            'paused': true,
            'currentTime': 12,
            'duration': 600,
            'volume': 0.8,
            'muted': false,
            'quality': 720,
            'autoQuality': false,
            'qualities': [
              1080,
              {'height': 720},
              480,
            ],
          },
        }),
      );
      expect(message, isNotNull);
      expect(message!.event, 'ready');
      expect(message.state!.ready, isTrue);
      expect(message.state!.currentTime, 12);
      expect(message.state!.duration, 600);
      expect(message.state!.volume, 0.8);
      expect(message.state!.quality, 720);
      expect(message.state!.qualityHeights, [1080, 720, 480]);
    });

    test('error event carries its protocol code', () {
      final HanimuEmbedMessage? message = parseHanimuEmbedMessage({
        'protocol': 'hanimu-embed',
        'version': 1,
        'type': 'event',
        'event': 'error',
        'detail': {'code': 'not_found', 'message': 'gone'},
        'state': {'loaded': false},
      });
      expect(message!.errorCode, 'not_found');
      expect(message.state!.errorCode, 'not_found');
    });

    test('foreign protocol and garbage are refused', () {
      expect(
        parseHanimuEmbedMessage({'protocol': 'other', 'type': 'event'}),
        isNull,
      );
      expect(parseHanimuEmbedMessage('not json'), isNull);
      expect(parseHanimuEmbedMessage(null), isNull);
    });

    test('state publishes through the registry notifier', () {
      EmbedPlayerControls.clearForTest();
      const String url = 'https://hanimu.tv/embed/some-title-1?controls=0';
      expect(EmbedPlayerControls.stateFor(url: url).value, isNull);
      EmbedPlayerControls.publishState(
        url: url,
        state: const EmbedPlayerState(
          ready: true,
          playing: true,
          currentTime: 5,
          duration: 60,
        ),
      );
      final EmbedPlayerState? state = EmbedPlayerControls.stateFor(
        url: url,
      ).value;
      expect(state!.playing, isTrue);
      expect(state.duration, 60);
      EmbedPlayerControls.clearForTest();
    });
  });

  test('§1097 wiring: bridge, channel, below-stage controls, silence', () {
    final String source = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(
      source,
      contains("addJavaScriptChannel(\n        'FluffyHanimuPlayer'"),
    );
    expect(source, contains('hanimuEmbeddedIframePlayerHtml(embed)'));
    expect(source, contains('InlineDesktopWebView('));
    expect(source, contains('_hanimuControls(context)'));
    // setVolume unmutes explicitly when raising from muted.
    expect(source, contains("_hanimuCommand('unmute')"));
    expect(source, contains("_hanimuCommand('setVolume'"));
    // Leaving silences through the bridge.
    expect(source, contains('_silenceHanimu()'));
    expect(source, contains("Logger('HanimuPlayer')"));
    expect(source, contains("'HanimuPlayer leg'"));
  });
}
