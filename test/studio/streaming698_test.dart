import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';
import '../_support/video.dart';

/// §698 (Okami 2026-12-18 16:22-16:28 CST, §697 phone):
/// Twitch live embed played in the detail but no
/// playback bar appeared below; the artist opened a
/// Gallery tag page (Mic Feedback, No posts) instead of
/// the channel profile with stream/clips; Gallery search
/// was the bottom bubble, not on top like Streaming;
/// Kick sign-in only offered an API token although Kick
/// has a real website session.
void main() {
  setUpAll(initializeTestApp);
  tearDown(() {
    PlaylistPlayback.instance.clear();
    EmbedPlayerControls.clearForTest();
  });

  PlaylistItem twitchLive() => const PlaylistItem(
    title: 'Tumblurr — live',
    mediaKind: PlaylistMediaKind.video,
    sourceKind: PlaylistSourceKind.streaming,
    artist: 'Tumblurr',
    sourceHost: 'www.twitch.tv',
    url: 'https://player.twitch.tv/?channel=tumblurr&parent=net.e1547',
    tags: ['streaming', 'live'],
  );

  test('§698 embed session starts without native media', () {
    final PlaylistItem item = twitchLive();
    expect(playlistItemDirectlyPlayable(item), isFalse);
    PlaylistPlayback.instance.start(item, item.playableUrl);
    expect(PlaylistPlayback.instance.isEmbed, isTrue);
    expect(PlaylistPlayback.instance.item?.artist, 'Tumblurr');
    expect(playbackEmbedIsLive(item, item.playableUrl), isTrue);
    // Native media is untouched.
    const PlaylistItem hls = PlaylistItem(
      title: 'HLS',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      url: 'https://example.com/live/index.m3u8',
    );
    expect(playlistItemDirectlyPlayable(hls), isTrue);
    expect(playbackEmbedIsLive(hls, hls.playableUrl), isFalse);
    const PlaylistItem vod = PlaylistItem(
      title: 'VOD',
      mediaKind: PlaylistMediaKind.video,
      sourceKind: PlaylistSourceKind.streaming,
      url: 'https://www.youtube.com/embed/abc123',
    );
    expect(playbackEmbedIsLive(vod, vod.playableUrl), isFalse);
  });

  test('§698 bar controls drive the registered WebView surface', () async {
    final PlaylistItem item = twitchLive();
    final List<({bool? play, bool? muted})> calls = [];
    Future<void> control({bool? play, bool? muted}) async =>
        calls.add((play: play, muted: muted));
    EmbedPlayerControls.register(
      scope: PlaylistPlayback.instance,
      url: item.playableUrl,
      control: control,
    );
    PlaylistPlayback.instance.start(item, item.playableUrl);
    expect(PlaylistPlayback.instance.hasEmbedControl, isTrue);
    PlaylistPlayback.instance.toggleEmbed();
    expect(PlaylistPlayback.instance.embedPaused, isTrue);
    PlaylistPlayback.instance.toggleEmbedMuted();
    expect(PlaylistPlayback.instance.embedMuted, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(calls, contains((play: false, muted: null)));
    expect(calls, contains((play: null, muted: true)));
    // Stop pauses the surface before clearing.
    PlaylistPlayback.instance.toggleEmbed();
    PlaylistPlayback.instance.clear();
    await Future<void>.delayed(Duration.zero);
    expect(calls.last.play, isFalse);
    expect(PlaylistPlayback.instance.item, isNull);
  });

  test('§698 second surface pauses first, closing resumes it', () async {
    const String url = 'https://player.twitch.tv/?channel=x&parent=net.e1547';
    final List<String> calls = [];
    Future<void> first({bool? play, bool? muted}) async =>
        calls.add('first:$play');
    Future<void> second({bool? play, bool? muted}) async =>
        calls.add('second:$play');
    EmbedPlayerControls.register(
      scope: PlaylistPlayback.instance,
      url: url,
      control: first,
    );
    EmbedPlayerControls.register(
      scope: PlaylistPlayback.instance,
      url: url,
      control: second,
    );
    await Future<void>.delayed(Duration.zero);
    expect(calls, contains('first:false'));
    final EmbedPlayerControl? resumed = EmbedPlayerControls.unregister(
      scope: PlaylistPlayback.instance,
      url: url,
      control: second,
    );
    expect(resumed, first);
    expect(
      EmbedPlayerControls.hasControl(
        scope: PlaylistPlayback.instance,
        url: url,
      ),
      isTrue,
    );
  });

  testWidgets('§698 Twitch live bar: LIVE, pause, mute, origin like', (
    tester,
  ) async {
    final PlaylistItem item = twitchLive();
    final List<({bool? play, bool? muted})> calls = [];
    EmbedPlayerControls.register(
      scope: PlaylistPlayback.instance,
      url: item.playableUrl,
      control: ({bool? play, bool? muted}) async =>
          calls.add((play: play, muted: muted)),
    );
    bool? liked;
    PlaylistPlayback.instance.start(
      item,
      item.playableUrl,
      onToggleLike: (_, value) async => liked = value,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: ChangeNotifierProvider<VideoService>.value(
              value: fakeVideoService(),
              child: const PlaylistPlaybackBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Tumblurr — live'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.byIcon(Icons.volume_up), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pause));
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(calls, contains((play: false, muted: null)));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pump();
    expect(liked, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 26));
  });

  test('§698 channel profile parsers: Twitch VOD/clips, Kick clips', () {
    const StreamingSource twitch = StreamingSource(
      name: 'Twitch',
      kind: StreamingSourceKind.twitch,
      baseUrl: 'https://www.twitch.tv',
    );
    final List<StreamingEntry> videos = parseTwitchVideos(
      {
        'data': [
          {
            'id': '123',
            'title': 'Past stream',
            'url': 'https://www.twitch.tv/videos/123',
            'thumbnail_url': 'https://img/%{width}x%{height}.jpg',
            'user_name': 'Tumblurr',
          },
        ],
      },
      twitch,
      'tumblurr',
    );
    expect(videos.single.category, 'VOD');
    expect(videos.single.thumbnailUrl, 'https://img/640x360.jpg');
    expect(
      twitchVodClipEmbedUrl(videos.single.url),
      contains('player.twitch.tv/?video=v123'),
    );
    final List<StreamingEntry> clips = parseTwitchClips(
      {
        'data': [
          {
            'id': 'Sluggy',
            'title': 'Clip',
            'url': 'https://clips.twitch.tv/Sluggy',
            'broadcaster_name': 'Tumblurr',
          },
        ],
      },
      twitch,
      'tumblurr',
    );
    expect(clips.single.category, 'Clip');
    expect(
      twitchVodClipEmbedUrl(clips.single.url),
      contains('clips.twitch.tv/embed?clip=Sluggy'),
    );
    expect(twitchVodClipEmbedUrl('https://www.twitch.tv/tumblurr'), isNull);

    const StreamingSource kick = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
    );
    final List<StreamingEntry> kickClips = parseKickClips({
      'data': {
        'clips': [
          {
            'id': 'clip_1',
            'title': 'Kick clip',
            'thumbnail_url': 'https://img/clip.jpg',
            'channel': {'slug': 'someone', 'username': 'Someone'},
          },
        ],
      },
    }, kick);
    expect(kickClips.single.creatorId, 'someone');
    expect(kickClips.single.url, 'https://kick.com/someone/clips/clip_1');
    // HAR livestreams shape: nested channel/thumbnail/category.
    final List<StreamingEntry> live = parseKickLivestreams({
      'data': {
        'livestreams': [
          {
            'title': 'Live now',
            'thumbnail': {'src': 'https://img/live.jpg'},
            'channel': {
              'slug': 'someone',
              'username': 'Someone',
              'profile_pic': 'https://img/avatar.jpg',
            },
            'category': {'name': 'Just Chatting', 'slug': 'just-chatting'},
          },
        ],
      },
    }, kick);
    expect(live.single.author, 'Someone');
    expect(live.single.creatorId, 'someone');
    expect(live.single.thumbnailUrl, 'https://img/live.jpg');
    expect(live.single.avatarUrl, 'https://img/avatar.jpg');
    expect(live.single.category, 'Just Chatting');
  });

  test('§698 Kick web session vs token headers', () {
    const StreamingSource web = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
      secret: 'session_token=abc; other=1',
      authKind: 'web',
    );
    expect(kickHasWebSession(web), isTrue);
    expect(kickAuthHeaders(web), {'Cookie': 'session_token=abc; other=1'});
    const StreamingSource token = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
      secret: 'token123',
      authKind: 'oauth',
    );
    expect(kickHasWebSession(token), isFalse);
    expect(kickAuthHeaders(token), {'Authorization': 'Bearer token123'});
    expect(kickSessionCookieName('session_token'), isTrue);
    expect(kickSessionCookieName('cf_clearance'), isFalse);
  });

  test('§698 artist/Kick; search bubble corrected by §709', () {
    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('browseStreamingChannel'));
    expect(streaming, contains('onOpenArtist'));
    expect(streaming, contains('KickWebSessionPage'));
    expect(streaming, contains('kickValidateWebSession'));
    // §709 corrected §698: yellow bubble at the
    // bottom everywhere, no magnifier on top.
    expect(streaming, contains('floatingActionButton: MultimediaSearchFab'));
    final String appbar = File(
      'lib/post/widget/search/appbar.dart',
    ).readAsStringSync();
    expect(appbar, isNot(contains('PostsPageSearchButton')));
    for (final String path in [
      'lib/post/widget/search/page.dart',
      'lib/post/widget/search/favs.dart',
      'lib/post/widget/search/home.dart',
    ]) {
      expect(
        File(path).readAsStringSync(),
        contains('floatingActionButton: const PostsPageFab()'),
        reason: path,
      );
    }
    final String tags = File(
      'lib/post/widget/detail/widget/tags.dart',
    ).readAsStringSync();
    expect(tags, contains('onTapOverride'));
    expect(tags, contains('onOpenArtist'));
  });
}
