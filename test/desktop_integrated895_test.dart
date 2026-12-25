import 'dart:io';

import 'package:e1547/shared/data/video_embed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §895 (Okami 2026-12-21 20:20-20:21 CST, desktop
/// Bilibili: «si reproduce el video pero en una
/// ventana a parte y no embeded» / «integrado en la
/// app» / «No solo bilibili»): desktop embeds resolve
/// their direct stream and play inside the app stage
/// with the native player; the §852 separate window
/// is only the fallback.
void main() {
  test('§895 integrated kind per source, window only where honest', () {
    expect(
      desktopIntegratedKind('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      DesktopIntegratedKind.bilibili,
    );
    expect(
      desktopIntegratedKind('https://kick.com/somechannel'),
      DesktopIntegratedKind.kick,
    );
    expect(
      desktopIntegratedKind('https://picarto.tv/somechannel'),
      DesktopIntegratedKind.picarto,
    );
    expect(
      desktopIntegratedKind('https://anipm.pk/anime/one-piece-1642?ep=1'),
      DesktopIntegratedKind.anipm,
    );
    expect(
      desktopIntegratedKind('https://www.twitch.tv/somechannel'),
      DesktopIntegratedKind.twitch,
    );
    expect(
      desktopIntegratedKind('https://vimeo.com/123456'),
      DesktopIntegratedKind.vimeo,
    );
    expect(
      desktopIntegratedKind('https://www.dailymotion.com/video/x8abc'),
      DesktopIntegratedKind.dailymotion,
    );
    expect(
      desktopIntegratedKind('https://hentaihaven.xxx/watch/example/'),
      DesktopIntegratedKind.hentaiHaven,
    );
    // §988: YouTube joined the integrated stage.
    expect(
      desktopIntegratedKind('https://www.youtube.com/watch?v=abcdefghijk'),
      DesktopIntegratedKind.youtube,
    );
    expect(desktopIntegratedKind('https://www.tiktok.com/@a/video/1'), isNull);
    expect(desktopIntegratedIsLive('https://kick.com/somechannel'), isTrue);
    expect(
      desktopIntegratedIsLive('https://www.bilibili.com/video/BV1DjmmzXEaG/'),
      isFalse,
    );
  });

  test('§895 Bilibili playurl durl is the integrated stream', () {
    final ids = bilibiliIdsFromViewData(
      'https://www.bilibili.com/video/BV1DjmmzXEaG/?p=2',
      {
        'code': 0,
        'data': {
          'aid': 11,
          'bvid': 'BV1DjmmzXEaG',
          'cid': 22,
          'pages': [
            {'page': 1, 'cid': 22},
            {'page': 2, 'cid': 33},
          ],
        },
      },
    );
    expect(ids?.aid, '11');
    expect(ids?.cid, '33');
    expect(bilibiliPlayUrlApiUrl(aid: '11', cid: '33'), contains('fnval=1'));
    expect(
      bilibiliStreamFromPlayData({
        'code': 0,
        'data': {
          'durl': [
            {'url': 'https://upos.example.bilivideo.com/v.mp4'},
          ],
        },
      }),
      'https://upos.example.bilivideo.com/v.mp4',
    );
    expect(bilibiliStreamFromPlayData({'code': -404}), isNull);
  });

  test('§895 Kick/Picarto live HLS, offline is null', () {
    expect(
      kickStreamFromData('https://kick.com/chan', {
        'livestream': {'id': 1},
        'playback_url': 'https://example.com/live.m3u8',
      }),
      'https://example.com/live.m3u8',
    );
    expect(
      kickStreamFromData('https://kick.com/chan', {
        'livestream': null,
        'playback_url': 'https://example.com/live.m3u8',
      }),
      isNull,
    );
    expect(
      picartoStreamFromDetailData({
        'channel': {'id': 7, 'private': false},
        'getMultiStreams': {
          'streams': [
            {'channelId': 7, 'stream_name': 'chan'},
          ],
        },
        'getLoadBalancerUrl': {'url': 'https://edge.example.com/'},
      }),
      'https://edge.example.com/stream/hls/chan/index.m3u8',
    );
  });

  test('§895 AniPM settlar session source + subtitle', () {
    expect(
      aniPmEmbedSessionApiUrl('https://embed.settlar.io/embed/v1?t=abc'),
      'https://embed.settlar.io/api/embed/session?t=abc',
    );
    final resolved = aniPmStreamFromEmbedSession({
      'source': 'https://media.settlar.io/v1/object/x',
      'subtitles': [
        {'url': 'https://media.settlar.io/sub.vtt', 'default': true},
      ],
    });
    expect(resolved?.stream, 'https://media.settlar.io/v1/object/x');
    expect(resolved?.subtitle, 'https://media.settlar.io/sub.vtt');
  });

  test('§895 Twitch token to usher HLS, clip to mp4', () {
    expect(
      twitchGqlBody('https://www.twitch.tv/chan')?['query'],
      contains('channelName: "chan"'),
    );
    expect(
      twitchStreamFromGql('https://www.twitch.tv/chan', {
        'data': {
          'playbackAccessToken': {'value': 'tok', 'signature': 'sig'},
        },
      }),
      contains('usher.ttvnw.net/api/channel/hls/chan.m3u8'),
    );
    expect(
      twitchStreamFromGql('https://clips.twitch.tv/ClipSlug', {
        'data': {
          'clip': {
            'videoQualities': [
              {'quality': '1080', 'sourceURL': 'https://example.com/c.mp4'},
            ],
          },
        },
      }),
      'https://example.com/c.mp4',
    );
  });

  test('§895 Vimeo/Dailymotion/episode HTML streams', () {
    expect(
      vimeoStreamFromConfig({
        'request': {
          'files': {
            'hls': {
              'cdns': {
                'akfire': {'url': 'https://example.com/v.m3u8'},
              },
            },
          },
        },
      }),
      'https://example.com/v.m3u8',
    );
    expect(
      dailymotionStreamFromMetadata({
        'qualities': {
          'auto': [
            {'url': 'https://example.com/d.m3u8'},
          ],
        },
      }),
      'https://example.com/d.m3u8',
    );
    expect(
      embeddedStreamFromHtml(
        '<video><source src="https://cdn.example.com/ep.mp4"></video>',
      ),
      'https://cdn.example.com/ep.mp4',
    );
    // A bare ad mp4 outside a player pattern never wins.
    expect(
      embeddedStreamFromHtml('<img src="https://ads.example.com/a.mp4">'),
      isNull,
    );
  });

  test('§895 desktop stage integrated first, window fallback', () {
    final String video = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(video, contains('_acquireDesktopIntegrated'));
    expect(video, contains('_resolveIntegratedStream'));
    expect(video, contains('_desktopIntegratedPlayers'));
    expect(video, contains('LeasedVideo('));
    // Fallback retained, never a black stage.
    expect(video, contains('_acquireDesktopWindow'));
    expect(video, contains('The video is playing in a separate window'));
    final String headers = File(
      'lib/shared/data/media_headers.dart',
    ).readAsStringSync();
    expect(headers, contains('bilivideo.com'));
    expect(headers, contains('media.settlar.io'));
  });
}
