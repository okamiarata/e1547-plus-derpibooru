import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §367/§368: Play/Shuffle under Audio/Video use the
/// visible section/folder/filter queue; Radio is its own
/// section and stations play directly, never in a queue.
void main() {
  PlaylistItem item(
    int id,
    String title, {
    int? folderId,
    PlaylistMediaKind kind = PlaylistMediaKind.audio,
    PlaylistSourceKind source = PlaylistSourceKind.link,
    String url = 'https://example.com/song.mp3',
    bool nsfw = false,
    DateTime? createdAt,
  }) => PlaylistItem(
    id: id,
    folderId: folderId,
    title: title,
    mediaKind: kind,
    sourceKind: source,
    url: url,
    nsfw: nsfw,
    createdAt: createdAt,
  );

  test('§367 visible queue expands folders, filters and excludes radio', () {
    final List<PlaylistItem> queue = playlistVisibleQueue(
      visibleItems: [
        item(1, 'Root song', createdAt: DateTime(2026, 1, 2)),
        item(
          2,
          'Station',
          source: PlaylistSourceKind.radio,
          url: 'https://radio.example/stream',
        ),
        item(3, 'Embed', url: 'https://youtube.com/watch?v=x'),
      ],
      visibleFolders: const [PlaylistFolder(id: 10, name: 'Folder')],
      everyItem: [
        item(1, 'Root song', createdAt: DateTime(2026, 1, 2)),
        item(4, 'Folder song', folderId: 11, createdAt: DateTime(2026, 1, 1)),
        item(
          5,
          'Folder station',
          folderId: 11,
          source: PlaylistSourceKind.radio,
          url: 'https://radio.example/live',
        ),
        item(6, 'Hidden', folderId: 11, nsfw: true),
        item(
          7,
          'Clip',
          folderId: 11,
          kind: PlaylistMediaKind.video,
          url: 'https://example.com/clip.mp4',
        ),
      ],
      everyFolder: const [
        PlaylistFolder(id: 10, name: 'Folder'),
        PlaylistFolder(id: 11, name: 'Sub', parentId: 10),
      ],
      expandFolders: true,
      hideNsfw: true,
      sort: PlaylistSort.date,
      ascending: true,
      mediaKind: PlaylistMediaKind.audio,
    );
    expect(queue.map((e) => e.title), ['Folder song', 'Root song']);

    final List<PlaylistItem> filtered = playlistVisibleQueue(
      visibleItems: [item(1, 'Root song')],
      visibleFolders: const [PlaylistFolder(id: 10, name: 'Folder')],
      everyItem: [item(4, 'Folder song', folderId: 10)],
      everyFolder: const [PlaylistFolder(id: 10, name: 'Folder')],
      expandFolders: false,
      hideNsfw: false,
      sort: PlaylistSort.date,
      ascending: true,
      mediaKind: PlaylistMediaKind.audio,
    );
    expect(filtered.map((e) => e.title), ['Root song']);
    expect(playlistRadioStreamUrlValid('https://radio.example/stream'), isTrue);
    expect(playlistRadioStreamUrlValid('radio.example/stream'), isFalse);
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
    final PlaylistRepository playlists = PlaylistRepository(
      database: env.sqlite,
    );
    final int audioFolder = await playlists.createFolder(
      'Audio folder',
      kind: 'audio',
    );
    final int radioFolder = await playlists.createFolder(
      'Radio folder',
      kind: 'radio',
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Root song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/root.mp3',
      ),
    );
    await playlists.addItem(
      PlaylistItem(
        folderId: audioFolder,
        title: 'Folder song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/folder.mp3',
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
    await playlists.addItem(
      PlaylistItem(
        folderId: radioFolder,
        title: 'Folder station',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://radio.example/folder-stream',
        thumbnailUrl: 'https://radio.example/logo.png',
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Loose station',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.radio,
        url: 'https://radio.example/stream',
      ),
    );
  });

  tearDownAll(() async {
    PlaylistPlayback.instance.clear();
    await env.dispose();
  });

  testWidgets('§367/§368 sections, Play/Shuffle and direct radio', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PlaylistPlayback.instance.clear();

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
    expect(find.byKey(const ValueKey('playlist-play-visible')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('playlist-shuffle-visible')),
      findsOneWidget,
    );
    expect(find.text('Root song'), findsOneWidget);
    expect(find.text('Loose station'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('playlist-play-visible')));
    await tester.pump();
    expect(
      PlaylistPlayback.instance.queue.map((e) => e.title),
      containsAll(['Root song', 'Folder song']),
    );
    expect(PlaylistPlayback.instance.queue.length, 2);
    expect(PlaylistPlayback.instance.queue.any((e) => e.isRadio), isFalse);

    await tester.tap(find.byKey(const ValueKey('playlist-shuffle-visible')));
    await tester.pump();
    expect(PlaylistPlayback.instance.queue.length, 2);

    // Search narrows the queue to the filtered item.
    await tester.enterText(find.byType(TextField).first, 'Root song');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('playlist-play-visible')));
    await tester.pump();
    expect(PlaylistPlayback.instance.queue.map((e) => e.title), ['Root song']);
    await tester.enterText(find.byType(TextField).first, '');
    await tester.pump(const Duration(milliseconds: 350));

    // Radio: own grid, no Play/Shuffle, station plays direct.
    PlaylistPlayback.instance.clear();
    await tester.pump();
    await tester.pumpWidget(
      env.app(
        PlaylistPage(
          key: UniqueKey(),
          title: 'Radio',
          initialSection: PlaylistSection.radio,
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Loose station'), findsOneWidget);
    expect(find.text('Radio folder'), findsOneWidget);
    expect(find.text('Root song'), findsNothing);
    expect(find.byKey(const ValueKey('playlist-play-visible')), findsNothing);
    expect(
      find.byKey(const ValueKey('playlist-shuffle-visible')),
      findsNothing,
    );

    await tester.tap(find.text('Loose station'));
    await tester.pump();
    expect(PlaylistPlayback.instance.item?.title, 'Loose station');
    expect(PlaylistPlayback.instance.queue, isEmpty);
  });
}
