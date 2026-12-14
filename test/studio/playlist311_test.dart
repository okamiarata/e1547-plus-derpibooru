import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §311 (Okami 2026-12-13): Playlist Audio/Video are
/// buttons like Character/Timeline §280, not two columns
/// side by side. Only the chosen section shows.
void main() {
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
    final PlaylistRepository playlists = PlaylistRepository(
      database: env.sqlite,
    );
    await playlists.createFolder('Audio folder', kind: 'audio');
    await playlists.createFolder('Video folder', kind: 'video');
    await playlists.createFolder('Legacy mixed folder');
    await playlists.addItem(
      const PlaylistItem(
        title: 'Audio song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/song.mp3',
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Video clip',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/clip.mp4',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§311 Audio/Video buttons show one section at a time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      env.app(
        PlaylistPage(
          key: UniqueKey(),
          title: 'Music',
          initialSection: PlaylistSection.audio,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.byType(SegmentedButton<PlaylistSection>), findsNothing);
    expect(find.byType(VerticalDivider), findsNothing);

    // Audio opens first: its folder/item and the legacy
    // mixed folder show; Video content does not.
    expect(find.text('Audio folder'), findsOneWidget);
    expect(find.text('Audio song'), findsOneWidget);
    expect(find.text('Legacy mixed folder'), findsOneWidget);
    expect(find.text('Video folder'), findsNothing);
    expect(find.text('Video clip'), findsNothing);

    await tester.pumpWidget(
      env.app(
        PlaylistPage(
          key: UniqueKey(),
          title: 'Video',
          initialSection: PlaylistSection.video,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);

    expect(find.text('Video folder'), findsOneWidget);
    expect(find.text('Video clip'), findsOneWidget);
    expect(find.text('Legacy mixed folder'), findsOneWidget);
    expect(find.text('Audio folder'), findsNothing);
    expect(find.text('Audio song'), findsNothing);

    // Search still applies under the chosen button, and the
    // counts follow it.
    await tester.enterText(find.byType(TextField), 'Audio son');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('No Video matches this search.'), findsOneWidget);
    expect(find.text('Audio song'), findsNothing);

    await tester.pumpWidget(
      env.app(
        PlaylistPage(
          key: UniqueKey(),
          title: 'Music',
          initialSection: PlaylistSection.audio,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    await tester.enterText(find.byType(TextField), 'Audio son');
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Audio song'), findsOneWidget);
    expect(find.text('Video clip'), findsNothing);
  });
}
