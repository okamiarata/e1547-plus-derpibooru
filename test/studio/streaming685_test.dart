import 'dart:io';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §685 (Okami 2026-12-18): Hanime episode did not
  // play — the episode page was handed to the native
  // player as a streaming mp4. Episode pages (Hanime,
  // HentaiLa, Hentai Haven, AnimeAV1) are HTML with
  // their own player: embedded in the viewer, never
  // native-bar/detail media, no API key asked.
  test('§685 episode pages are embed pages, not native media', () {
    PlaylistItem streaming(String url) => PlaylistItem(
      title: 'Episode',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      url: url,
    );
    for (final String url in [
      'https://hanime.tv/videos/hentai/some-title-2',
      'https://hentaila.com/ver/some-title-1',
      'https://hentaihaven.xxx/watch/some-title-episode-1',
      'https://hentaihaven.xxx/episode/some-title-1',
      'https://animeav1.com/ver/some-anime-3',
    ]) {
      expect(isEpisodePageUrl(url), isTrue, reason: url);
      expect(isEmbedPlayerUrl(url), isTrue, reason: url);
      expect(
        playlistItemDirectlyPlayable(streaming(url)),
        isFalse,
        reason: url,
      );
      // Episode page loads as itself embedded.
      expect(embeddedPlayerUrlFor(url), url, reason: url);
    }
    // Listing/home pages are not episodes.
    for (final String url in [
      'https://hanime.tv/videos/hentai',
      'https://hanime.tv/browse/images',
      'https://hentaila.com/',
      'https://animeav1.com/media/some-anime',
    ]) {
      expect(isEpisodePageUrl(url), isFalse, reason: url);
    }
    // Direct media stays native, even on episode hosts.
    for (final String url in [
      'https://cdn.hanime.tv/videos/x.mp4',
      'https://example.com/live/index.m3u8',
    ]) {
      expect(isEmbedPlayerUrl(url), isFalse, reason: url);
      expect(playlistItemDirectlyPlayable(streaming(url)), isTrue);
    }
  });

  test('§685 detail/fullscreen/media viewer embed the page', () {
    final String detail = File(
      'lib/post/widget/shared/video.dart',
    ).readAsStringSync();
    // §698: same embed, now with the bar session scope.
    expect(detail, contains('EmbeddedPagePlayer('));
    expect(detail, contains('url: post.file!'));
    expect(detail, contains('controlScope: session'));
    final String actions = File(
      'lib/post/data/actions.dart',
    ).readAsStringSync();
    expect(actions, contains('isEmbedPlayerUrl(file!)'));
    final String viewer = File(
      'lib/studio/widget/media_viewer.dart',
    ).readAsStringSync();
    expect(viewer, contains('isEpisodePageUrl(video)'));
    expect(viewer, contains('EmbeddedPagePlayer(url: video)'));
    final String shared = File(
      'lib/shared/widget/video.dart',
    ).readAsStringSync();
    expect(shared, contains('class EmbeddedPagePlayer'));
    expect(shared, contains('_load(widget.url)')); // §833
    expect(shared, contains('embeddedPlayerUrlFor(url)'));
  });

  test('§685 Hanime asks no API key', () {
    expect(sourceOffersApiKeyField('https://hanime.tv'), isFalse);
    expect(sourceGuestAllowed('https://hanime.tv'), isTrue);
    for (final preset in streamingPresets.where(
      (p) => p.kind == StreamingSourceKind.hanime,
    )) {
      expect(preset.authOptions, isNot(contains('apiKey')));
    }
  });
}
