import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/studio/widget/playlist.dart' show playbackEmbedIsLive;
import 'package:flutter_test/flutter_test.dart';

/// §833 (Okami 2026-12-20 21:21 CST, probando §832):
/// «Fue al reproducir un clip buscado con su search» —
/// Twitch answered «especificad conjunto de argumentos
/// válido». Clips were sent to
/// player.twitch.tv/?clip=…, which is not a valid
/// argument set: clips embed on clips.twitch.tv/embed,
/// VOD ids carry the v prefix on the player, and the
/// official embed loads in an iframe whose origin
/// matches the declared parent.
void main() {
  const String parent = 'parent=net.e1547';

  test('§833 searched clip forms embed on clips.twitch.tv', () {
    for (final String url in [
      'https://clips.twitch.tv/SluggyClip',
      'https://www.twitch.tv/uglycenter/clip/SluggyClip',
      'https://clips.twitch.tv/embed?clip=SluggyClip',
      // Legacy wrong form already saved/bookmarked.
      'https://player.twitch.tv/?clip=SluggyClip&$parent',
    ]) {
      expect(
        twitchOfficialEmbedUrl(url),
        'https://clips.twitch.tv/embed?clip=SluggyClip'
        '&$parent&muted=false',
        reason: url,
      );
      expect(embeddedPlayerUrlFor(url), contains('clips.twitch.tv/embed'));
      expect(isEmbedPlayerUrl(url), isTrue, reason: url);
      expect(
        twitchVodClipEmbedUrl(url),
        contains('clips.twitch.tv/embed?clip=SluggyClip'),
        reason: url,
      );
    }
  });

  test('§833 VOD id carries the v prefix, live stays channel', () {
    expect(
      twitchOfficialEmbedUrl('https://www.twitch.tv/videos/123456'),
      contains('player.twitch.tv/?video=v123456&$parent'),
    );
    expect(
      twitchOfficialEmbedUrl('https://player.twitch.tv/?video=123456'),
      contains('?video=v123456'),
    );
    expect(
      twitchOfficialEmbedUrl('https://player.twitch.tv/?video=v123456'),
      contains('?video=v123456'),
    );
    expect(
      twitchEmbedUrl('uglycenter'),
      contains('player.twitch.tv/?channel=uglycenter&$parent'),
    );
    expect(twitchVodClipEmbedUrl('https://www.twitch.tv/uglycenter'), isNull);
    // A channel subpage that is not a clip/VOD is not live.
    expect(
      twitchOfficialEmbedUrl('https://www.twitch.tv/uglycenter/videos'),
      isNull,
    );
    expect(
      twitchOfficialEmbedUrl('https://www.twitch.tv/directory/all'),
      isNull,
    );
  });

  test('§833 official embeds load in an iframe under the app origin', () {
    expect(
      embeddedPlayerNeedsIframeWrapper('https://clips.twitch.tv/SluggyClip'),
      isTrue,
    );
    expect(
      embeddedPlayerNeedsIframeWrapper('https://www.twitch.tv/uglycenter'),
      isTrue,
    );
    expect(
      embeddedPlayerNeedsIframeWrapper(
        'https://www.youtube.com/watch?v=abc123',
      ),
      isTrue,
    );
    // Episode pages keep their own top-level player/session.
    expect(
      embeddedPlayerNeedsIframeWrapper(
        'https://hanime.tv/videos/hentai/some-slug',
      ),
      isFalse,
    );
    final String html = embeddedIframePlayerHtml(
      twitchOfficialEmbedUrl('https://clips.twitch.tv/SluggyClip')!,
    );
    expect(html, contains('<iframe src="https://clips.twitch.tv/embed?'));
    expect(html, contains('&amp;$parent'));
    expect(embedPlayerBaseUrl, 'https://net.e1547/');

    final String shared = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(shared, contains('embeddedPlayerNeedsIframeWrapper(url)'));
    expect(shared, contains('baseUrl: embedPlayerBaseUrl'));
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains('twitchOfficialEmbedUrl(url)'));
    expect(viewer, isNot(contains("'https://player.twitch.tv/?clip='")));
    final String streaming = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, isNot(contains("'https://player.twitch.tv/?clip='")));
  });

  test('§833 open externally goes to the clip/VOD/channel page', () {
    expect(
      canonicalExternalVideoUrl(
        'https://clips.twitch.tv/embed?clip=SluggyClip&$parent',
      ),
      'https://clips.twitch.tv/SluggyClip',
    );
    expect(
      canonicalExternalVideoUrl(
        'https://player.twitch.tv/?video=v123456&$parent',
      ),
      'https://www.twitch.tv/videos/123456',
    );
    expect(
      canonicalExternalVideoUrl(
        'https://player.twitch.tv/?channel=uglycenter&$parent',
      ),
      'https://www.twitch.tv/uglycenter',
    );
  });

  test('§833 a clip/VOD embed is never labelled live', () {
    const PlaylistItem item = PlaylistItem(
      title: 'LOL',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      artist: 'UglyCenter',
      sourceHost: 'twitch.tv',
      url: 'https://clips.twitch.tv/SluggyClip',
      tags: ['streaming', 'live', 'video'],
    );
    expect(
      playbackEmbedIsLive(
        item,
        'https://clips.twitch.tv/embed?clip=SluggyClip&$parent',
      ),
      isFalse,
    );
    expect(
      playbackEmbedIsLive(
        item,
        'https://player.twitch.tv/?video=v123456&$parent',
      ),
      isFalse,
    );
    expect(
      playbackEmbedIsLive(
        item,
        'https://player.twitch.tv/?channel=uglycenter&$parent',
      ),
      isTrue,
    );
  });
}
