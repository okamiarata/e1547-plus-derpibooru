import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _player({
  String? hls,
  List<Object?> adaptive = const [],
  List<Object?> formats = const [],
  String status = 'OK',
}) => {
  'playabilityStatus': {'status': status},
  'streamingData': {
    if (hls != null) 'hlsManifestUrl': hls,
    'adaptiveFormats': adaptive,
    'formats': formats,
  },
  'captions': {
    'playerCaptionsTracklistRenderer': {
      'captionTracks': [
        {
          'languageCode': 'en',
          'baseUrl': 'https://www.youtube.com/api/timedtext?lang=en',
        },
        {
          'languageCode': 'es-419',
          'baseUrl': 'https://www.youtube.com/api/timedtext?lang=es',
        },
      ],
    },
  },
};

Map<String, Object?> _fmt(
  String mime,
  int height,
  String url, {
  int bitrate = 1000,
}) => {'mimeType': mime, 'height': height, 'bitrate': bitrate, 'url': url};

void main() {
  test(
    '§988 YouTube watch/shorts/live/embed take integrated stage, folders do not',
    () {
      for (final String url in const [
        'https://www.youtube.com/watch?v=abcdefghijk',
        'https://www.youtube.com/shorts/abcdefghijk',
        'https://www.youtube.com/live/abcdefghijk',
        'https://youtu.be/abcdefghijk',
        'https://music.youtube.com/watch?v=abcdefghijk',
        'https://www.youtube-nocookie.com/embed/abcdefghijk',
      ]) {
        expect(
          desktopIntegratedKind(url),
          DesktopIntegratedKind.youtube,
          reason: url,
        );
        // Android keeps its in-app WebView embed; §988 is PC.
        expect(mobileNativeIntegratedUrl(url), isFalse, reason: url);
      }
      expect(desktopIntegratedKind('https://www.youtube.com/@channel'), isNull);
      expect(
        desktopIntegratedKind('https://www.youtube.com/playlist?list=PLx'),
        isNull,
      );
      expect(
        desktopIntegratedIsLive('https://www.youtube.com/live/abcdefghijk'),
        isTrue,
      );
      expect(
        desktopIntegratedIsLive('https://www.youtube.com/watch?v=abcdefghijk'),
        isFalse,
      );
      // References untouched.
      expect(
        desktopIntegratedKind('https://picarto.tv/somechannel'),
        DesktopIntegratedKind.picarto,
      );
      expect(
        desktopIntegratedKind('https://www.twitch.tv/somechannel'),
        DesktopIntegratedKind.twitch,
      );
      expect(
        desktopIntegratedKind('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
        DesktopIntegratedKind.bilibili,
      );
    },
  );

  test('§988 player answer: HLS first, else avc1<=1080 + mp4a, else muxed', () {
    final hls = youTubeStreamFromPlayerData(
      _player(hls: 'https://manifest.googlevideo.com/api/manifest/hls/x'),
    );
    expect(hls?.outcome, 'hls');
    expect(hls?.audio, isNull);
    expect(hls?.subtitle, contains('lang=es'));
    expect(hls?.subtitle, contains('fmt=vtt'));

    final adaptive = youTubeStreamFromPlayerData(
      _player(
        adaptive: [
          _fmt(
            'video/mp4; codecs="avc1.64002A"',
            1080,
            'https://rr.googlevideo.com/v1080',
          ),
          _fmt(
            'video/mp4; codecs="avc1.640033"',
            2160,
            'https://rr.googlevideo.com/v2160',
          ),
          _fmt(
            'video/webm; codecs="vp09"',
            1080,
            'https://rr.googlevideo.com/vwebm',
          ),
          _fmt(
            'audio/mp4; codecs="mp4a.40.2"',
            0,
            'https://rr.googlevideo.com/a128',
            bitrate: 128000,
          ),
          _fmt(
            'audio/webm; codecs="opus"',
            0,
            'https://rr.googlevideo.com/aopus',
            bitrate: 160000,
          ),
        ],
      ),
    );
    expect(adaptive?.outcome, 'adaptive');
    expect(adaptive?.stream, 'https://rr.googlevideo.com/v1080');
    expect(adaptive?.audio, 'https://rr.googlevideo.com/a128');

    final muxed = youTubeStreamFromPlayerData(
      _player(
        formats: [
          _fmt(
            'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
            360,
            'https://rr.googlevideo.com/muxed',
          ),
        ],
      ),
    );
    expect(muxed?.outcome, 'muxed');

    expect(youTubeStreamFromPlayerData(_player(status: 'UNPLAYABLE')), isNull);
    expect(
      youTubeStreamFromPlayerData(
        _player(
          adaptive: [
            {
              'mimeType': 'video/mp4; codecs="avc1"',
              'height': 720,
              'signatureCipher': 's=x',
            },
          ],
        ),
      ),
      isNull,
    );
  });

  test('§988 wiring: Innertube leg + external audio, window only fallback', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('case DesktopIntegratedKind.youtube:'));
    expect(video, contains('YouTubeIntegrated leg'));
    expect(video, contains('AudioTrack.uri(resolved.audio!'));
    expect(youTubePlayerRequestBody('abcdefghijk')['videoId'], 'abcdefghijk');
  });
}
