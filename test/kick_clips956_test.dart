import 'package:e1547/shared/data/video_embed.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§956 Kick clip is a clip, never channel clips', () {
    const url = 'https://kick.com/judyconsz/clips/clip_1';
    expect(kickPlaybackParts(url), (kind: 'clip', id: 'clip_1'));
    expect(kickPlaybackParts('https://kick.com/clips/clip_1'), (
      kind: 'clip',
      id: 'clip_1',
    ));
    expect(kickApiUrl(url), 'https://kick.com/api/v2/clips/clip_1');
    expect(
      kickStreamFromData(url, {
        'clip': {'clip_url': 'https://clips.kick.com/x/playlist.m3u8'},
      }),
      'https://clips.kick.com/x/playlist.m3u8',
    );
    expect(embeddedPlayerUrlFor(url), isNot(contains('player.kick.com/clips')));
    expect(desktopIntegratedIsLive(url), isFalse);
    expect(mobileNativeIntegratedUrl(url), isTrue);
    expect(kickChannelFromUrl('https://kick.com/clips/clip_1'), isNull);
    expect(kickPlaybackParts('https://kick.com/judyconsz'), (
      kind: 'live',
      id: 'judyconsz',
    ));
  });

  test('§956 parseKickClips canonical channel clip URL', () {
    const source = StreamingSource(
      kind: StreamingSourceKind.kick,
      name: 'Kick',
      baseUrl: 'https://kick.com',
    );
    final clips = parseKickClips({
      'data': {
        'clips': [
          {
            'id': 'clip_1',
            'title': 'wasd',
            'thumbnail_url': 'https://x/t.jpg',
            'channel': {'username': 'Judyconsz', 'slug': 'judyconsz'},
          },
        ],
      },
    }, source);
    expect(clips.single.url, 'https://kick.com/judyconsz/clips/clip_1');
    expect(clips.single.author, 'Judyconsz');
    expect(clips.single.category, 'Clip');
  });
}
