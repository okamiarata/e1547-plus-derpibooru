import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §674: Streaming source menu is the Gallery menu
/// (same GallerySourcesSheet widget): Personal first and
/// default, only Streaming accounts, exact Manage/Add
/// streaming sources labels; Add list only Streaming
/// presets; Add account Sign in / Guest / Add a creator;
/// Rule34 only as r34-react, never the rejected variant.
void main() {
  test('§674 labels, presets and creator paths per section', () {
    expect(
      MultimediaSourceCategory.streaming.manageLabel,
      'Manage streaming sources',
    );
    expect(
      MultimediaSourceCategory.streaming.addLabel,
      'Add streaming sources',
    );
    expect(MultimediaSourceCategory.music.manageLabel, 'Manage music sources');
    expect(MultimediaSourceCategory.video.addLabel, 'Add video sources');
    expect(MultimediaSourceCategory.radio.addLabel, 'Add radio sources');
    expect(
      MultimediaSourceCategory.podcast.manageLabel,
      'Manage podcast sources',
    );
    final List<String> streaming = [
      for (final StreamingPreset preset in streamingPresets)
        if (preset.category == MultimediaSourceCategory.streaming) preset.name,
    ];
    for (final String name in [
      'Picarto',
      'Twitch',
      'Kick',
      'YouTube',
      'Komga',
      'Jellyfin',
      'Anikoto',
      'AnimeOnsen',
      'Hanime',
    ]) {
      expect(streaming, contains(name), reason: name);
    }
    for (final String name in ['SoundCloud', 'Vimeo', 'Podcast RSS']) {
      expect(streaming, isNot(contains(name)), reason: name);
    }
    // NSFW anime presets stay gated by their nsfw flag.
    expect(
      streamingPresets
          .where(
            (preset) =>
                preset.category == MultimediaSourceCategory.streaming &&
                preset.name == 'Hanime',
          )
          .single
          .nsfw,
      isTrue,
    );
    // Add a creator only on Streaming channel presets.
    for (final StreamingPreset preset in streamingPresets) {
      if (preset.allowsCreator) {
        expect(preset.category, MultimediaSourceCategory.streaming);
        expect(preset.name, isIn(['Picarto', 'Twitch', 'Kick', 'YouTube']));
      }
    }
    expect(streamingPresets.where((preset) => preset.allowsCreator).length, 4);
  });

  test('§674 Rule34 display and dedupe keep Kurosearch only', () {
    expect(linkToDisplay('https://rule34.xxx'), 'kurosearch.com');
    expect(linkToDisplay('https://e621.net'), 'e621.net');
    Identity identity(String host) => Identity(
      id: host.hashCode,
      host: host,
      username: 'okami',
      headers: null,
    );
    final List<Identity> deduped = dedupeRule34Identities([
      identity('https://rule34.xxx'),
      identity('https://kurozenzen.github.io/r34-react'),
      identity('https://e621.net'),
    ]);
    expect(deduped.length, 2);
    expect(
      deduped.map((identity) => linkToDisplay(identity.host)),
      containsAll(['kurosearch.com', 'e621.net']),
    );
    // A lone frontend identity is kept (only Rule34 entry).
    expect(
      dedupeRule34Identities([
        identity('https://kurozenzen.github.io/r34-react'),
      ]).length,
      1,
    );
  });

  test('§674 Send to Videos/Music keeps origin, sanitized', () {
    const StreamingSource source = StreamingSource(
      name: 'YouTube',
      kind: StreamingSourceKind.youtube,
      baseUrl: 'https://www.youtube.com/@okami',
    );
    const StreamingEntry video = StreamingEntry(
      title: 'Video',
      url: 'https://www.youtube.com/watch?v=abc&token=secret',
      thumbnailUrl: 'https://i.ytimg.com/vi/abc/hq.jpg',
    );
    final PlaylistItem? item = streamingSectionItem(
      video,
      source: source,
      target: PlaylistMediaKind.video,
    );
    expect(item, isNotNull);
    expect(item!.isVideo, isTrue);
    expect(item.isStreaming, isFalse);
    expect(item.url, isNot(contains('token')));
    expect(item.thumbnailUrl, contains('ytimg'));
    expect(item.tags, containsAll(['videos', 'streaming', 'YouTube']));
    // Wrong target / secret URL never copies.
    expect(
      streamingSectionItem(
        video,
        source: source,
        target: PlaylistMediaKind.audio,
      ),
      isNull,
    );
    // Live never copies to Videos/Personal; VOD does.
    const StreamingEntry live = StreamingEntry(
      title: 'Live now',
      url: 'https://www.twitch.tv/okami',
      isLive: true,
    );
    expect(
      streamingSectionItem(
        live,
        source: source,
        target: PlaylistMediaKind.video,
      ),
      isNull,
    );
    expect(streamingPersonalItem(live, source: source), isNull);
    expect(
      streamingSectionItem(
        const StreamingEntry(
          title: 'Secret',
          url: 'https://example.com/v?key=x',
          secretUrl: true,
        ),
        source: source,
        target: PlaylistMediaKind.video,
      ),
      isNull,
    );
  });

  test('§674 directional Video/Streaming matrix', () {
    final Map<String, bool> byName = {
      for (final StreamingPreset preset in streamingPresets)
        if (preset.category == MultimediaSourceCategory.streaming)
          preset.name: preset.videoCompatibleStreaming,
    };
    expect(byName['YouTube'], isTrue);
    expect(byName['Jellyfin'], isTrue);
    expect(byName['Hanime'], isTrue);
    expect(byName['Anikoto'], isTrue);
    expect(byName['AnimeOnsen'], isTrue);
    expect(byName.containsKey('AnimeAV1'), isFalse);
    expect(byName['Picarto'], isFalse);
    expect(byName['Twitch'], isFalse);
    expect(byName['Kick'], isFalse);
    expect(byName['Ampache'], isFalse);
  });

  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    final StreamingSourcesRepository sources = StreamingSourcesRepository(
      database: env.sqlite,
    );
    await sources.add(
      const StreamingSource(
        name: 'Stream Jellyfin',
        kind: StreamingSourceKind.jellyfin,
        baseUrl: 'https://jelly674.example.com',
      ),
    );
    await sources.add(
      const StreamingSource(
        name: 'Music SoundCloud',
        kind: StreamingSourceKind.soundcloud,
        baseUrl: 'https://soundcloud.com/okami',
        categoryOverride: MultimediaSourceCategory.music,
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§674 Streaming sheet: Personal default, only Streaming', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const Scaffold(
          body: MultimediaSourcesButton(
            category: MultimediaSourceCategory.streaming,
            personal: true,
          ),
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.tap(find.byTooltip('Sources'));
    await env.settle(tester, animating: true);
    // Same Gallery sheet widget, toggles included.
    expect(find.byType(GallerySourcesSheet), findsOneWidget);
    expect(find.text('NSFW'), findsOneWidget);
    expect(find.text('Personal'), findsWidgets);
    expect(find.text('Stream Jellyfin'), findsOneWidget);
    expect(find.text('Music SoundCloud'), findsNothing);
    expect(find.text('Add streaming sources'), findsOneWidget);
    expect(find.text('Manage streaming sources'), findsOneWidget);
    expect(find.text('Manage multimedia accounts'), findsNothing);
    expect(find.text('Manage Gallery Accounts'), findsNothing);
    // Personal sits above the Streaming accounts.
    expect(
      tester.getTopLeft(find.text('Personal').last).dy,
      lessThan(tester.getTopLeft(find.text('Stream Jellyfin')).dy),
    );
    // Add list: only Streaming presets, Gallery design.
    await tester.tap(find.text('Add streaming sources'));
    await env.settle(tester, animating: true);
    expect(find.text('Picarto'), findsOneWidget);
    expect(find.text('Twitch'), findsOneWidget);
    expect(find.text('Kick'), findsOneWidget);
    expect(find.text('SoundCloud'), findsNothing);
    expect(find.text('Podcast RSS'), findsNothing);
    // Picking Picarto opens Add account: Sign in, Guest,
    // Add a creator — the Gallery sign-in design.
    await tester.tap(find.text('Picarto'));
    await env.settle(tester, animating: true);
    expect(find.text('Add account'), findsOneWidget);
    expect(find.byType(AuthModeSelector), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Guest'), findsOneWidget);
    expect(find.text('Add a creator'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
