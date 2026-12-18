import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §436 PonyvilleFM: the ICY StreamTitle (Artist - Song)
/// shows live in the playback bar and the synthetic radio
/// detail, and the four PVFM stations are ready-made radio
/// presets with their official stream URLs.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() => PlaylistPlayback.instance.clear());

  const item = PlaylistItem(
    id: 436,
    title: 'dj.bronyradio.com',
    mediaKind: PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.radio,
    artist: 'dj.bronyradio.com',
    sourceHost: 'dj.bronyradio.com',
    url: 'https://dj.bronyradio.com/streamhq.mp3',
  );

  test('§436 PonyvilleFM stations are radio presets', () {
    final Map<String, String> presets = {
      for (final StreamingPreset preset in streamingPresets)
        if (preset.category == MultimediaSourceCategory.radio &&
            preset.defaultUrl.isNotEmpty)
          preset.name: preset.defaultUrl,
    };
    expect(presets, {
      'PonyvilleFM One': 'https://dj.bronyradio.com/streamhq.mp3',
      'PonyvilleFM Two': 'https://luna.ponyvillefm.com/listen/pvfm2/radio.mp3',
      'PonyvilleFM Free': 'https://dj.bronyradio.com/pvfmfree.ogg',
      'Luna Radio': 'https://luna.ponyvillefm.com/listen/lunaradio/radio.mp3',
      'Furry Refuge Radio':
          'https://radio.furryrefuge.com/listen/furry_refuge/radio.mp3',
      'KEXP 90.3': 'https://kexp.streamguys1.com/kexp160.aac',
      'Nightride FM': 'https://stream.nightride.fm/nightride.mp3',
      // §693 LISTEN.moe J-Pop/K-Pop (MP3 fallback).
      'LISTEN.moe J-Pop': 'https://listen.moe/fallback',
      'LISTEN.moe K-Pop': 'https://listen.moe/kpop/fallback',
    });
    for (final StreamingPreset preset in streamingPresets.where(
      (preset) =>
          preset.category == MultimediaSourceCategory.radio &&
          preset.defaultUrl.isNotEmpty,
    )) {
      expect(preset.kind, StreamingSourceKind.radio);
      expect(preset.category, MultimediaSourceCategory.radio);
    }
  });

  testWidgets('§436 bar and detail show the live song', (tester) async {
    final VideoService service = fakeVideoService();
    PlaylistPlayback.instance.start(item, item.playableUrl);
    final VideoPlayer player = service.getVideo(item.playableUrl);
    PlaylistPlayback.instance.watchErrors(player, item);
    final Post post = playlistItemPost(item);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MultimediaDetailScope(
                synthetic: true,
                child: DescriptionDisplay(post: post),
              ),
              const Spacer(),
              ChangeNotifierProvider<VideoService>.value(
                value: service,
                child: const PlaylistPlaybackBar(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('dj.bronyradio.com'), findsWidgets);

    // The station's first ICY block arrives.
    player.debugSetStreamTitle('Archie - 20% Cooler (Club Mix)');
    await tester.pump();
    await tester.pump();
    // Bar title + detail card both carry the song; the
    // station name stays as subtitle.
    expect(find.text('Archie - 20% Cooler (Club Mix)'), findsNWidgets(2));
    expect(find.textContaining('Now playing'), findsOneWidget);

    // Track changes update live; clearing removes it.
    player.debugSetStreamTitle('PhonyBrony - Beyond The Stars');
    await tester.pump();
    await tester.pump();
    expect(find.text('PhonyBrony - Beyond The Stars'), findsNWidgets(2));
    player.debugSetStreamTitle(null);
    await tester.pump();
    await tester.pump();
    expect(find.text('PhonyBrony - Beyond The Stars'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  test('§654 detail adopt keeps radio item and ICY info', () async {
    final VideoService service = fakeVideoService();
    // Section entry: no queue (radio never queues).
    PlaylistPlayback.instance.start(item, item.playableUrl);
    final VideoPlayer player = service.getVideo(item.playableUrl);
    PlaylistPlayback.instance.watchErrors(player, item);
    player.debugSetStreamTitle('Archie - 20% Cooler');
    await Future<void>.delayed(Duration.zero);
    expect(PlaylistPlayback.instance.nowPlaying, 'Archie - 20% Cooler');
    // Synthetic detail starts playing and adopts itself.
    registerGalleryMediaPlayback(
      playlistItemPost(item),
      playerKey: item.playableUrl,
      host: item.sourceHost,
    );
    expect(PlaylistPlayback.instance.item?.isRadio, isTrue);
    expect(PlaylistPlayback.instance.item?.id, item.id);
    expect(PlaylistPlayback.instance.nowPlaying, 'Archie - 20% Cooler');
    // Next song still updates the same session.
    player.debugSetStreamTitle('PhonyBrony - Beyond The Stars');
    await Future<void>.delayed(Duration.zero);
    expect(
      PlaylistPlayback.instance.nowPlaying,
      'PhonyBrony - Beyond The Stars',
    );
  });
}
