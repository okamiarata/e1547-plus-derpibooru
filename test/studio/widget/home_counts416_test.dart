import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §416: Home quantities share the Creator "At a glance"
/// design — accent icon, count, selectable card. Fiction
/// drops the character-type tag chips for 8 buttons
/// (Characters, Stories, Comics, Lore, Missions,
/// Favourites, Watch Later, Readed), 2 rows of 4 on
/// mobile; Multimedia shows Music/Video/Radio/Podcasts/Streaming.
void main() {
  testWidgets('§416 HomeCountCard accent icon and selectable', (tester) async {
    int taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: const ColorScheme.dark(primary: Colors.amber),
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 90,
              child: HomeCountCard(
                icon: Icons.pets,
                label: 'Characters',
                count: 3,
                onTap: () => taps++,
              ),
            ),
          ),
        ),
      ),
    );
    final Icon icon = tester.widget<Icon>(find.byIcon(Icons.pets));
    expect(icon.color, Colors.amber);
    expect(find.text('3'), findsOneWidget);
    await tester.tap(find.text('Characters'));
    expect(taps, 1);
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
    final CharacterRepository characters = CharacterRepository(
      database: env.sqlite,
    );
    final StudioRepository studio = StudioRepository(database: env.sqlite);
    await characters.insert(StudioCharacter(name: 'My OC', species: 'Wolf'));
    final int storyId = await characters.insertStory(
      CharacterStory(title: 'Marked tale'),
    );
    await studio.setFeedMarkFields(
      'story:$storyId',
      favorite: true,
      watchLater: true,
      read: true,
    );
    await studio.insertLoreEntry(LoreEntry(title: 'Cherryton lore'));
    final PlaylistRepository playlists = PlaylistRepository(
      database: env.sqlite,
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Home song',
        mediaKind: PlaylistMediaKind.audio,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/song.mp3',
      ),
    );
    await playlists.addItem(
      const PlaylistItem(
        title: 'Home clip',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://example.com/clip.mp4',
      ),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§416 Fiction 8 At a glance buttons, 2 rows of 4', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      env.app(
        const CharactersHomePage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(tester.takeException(), isNull);
    // Character-type tag chips are gone.
    expect(find.text('Your characters'), findsNothing);
    expect(find.byType(Chip), findsNothing);
    expect(find.textContaining('Media Character •'), findsNothing);
    expect(find.text('At a glance'), findsOneWidget);

    const List<String> labels = [
      'Characters',
      'Stories',
      'Comics',
      'Lore',
      'Missions',
      'Favourites',
      'Watch Later',
      'Readed',
    ];
    final List<Rect> rects = [
      for (final String label in labels)
        tester.getRect(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(HomeCountCard),
          ),
        ),
    ];
    // Row 1: first four share a top; row 2 below them.
    for (int i = 1; i < 4; i++) {
      expect(rects[i].top, closeTo(rects[0].top, 0.5), reason: labels[i]);
      expect(rects[i].left, greaterThanOrEqualTo(rects[i - 1].right));
    }
    for (int i = 5; i < 8; i++) {
      expect(rects[i].top, closeTo(rects[4].top, 0.5), reason: labels[i]);
    }
    expect(rects[4].top, greaterThan(rects[0].bottom));
    for (int i = 0; i < 8; i++) {
      expect(rects[i].left, greaterThanOrEqualTo(0), reason: labels[i]);
      expect(rects[i].right, lessThanOrEqualTo(360), reason: labels[i]);
    }
    // Mark counts: the one marked story counts in each.
    for (final String label in ['Favourites', 'Watch Later', 'Readed']) {
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text(label),
            matching: find.byType(HomeCountCard),
          ),
          matching: find.text('1'),
        ),
        findsOneWidget,
        reason: label,
      );
    }

    // Selectable: Characters opens the Characters gallery.
    // (Widen first: the gallery's own filter row overflows
    // at 360, unrelated to the count cards.)
    tester.view.physicalSize = const Size(800, 1200);
    await tester.tap(find.text('Characters'));
    await env.settle(tester, animating: true);
    expect(find.text('My OC'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    '§416 Multimedia At a glance Music/Video/Radio/Podcasts/Streaming',
    (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        env.app(
          const MultimediaHomePage(),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await env.settle(tester, animating: true);
      expect(tester.takeException(), isNull);
      expect(find.text('At a glance'), findsOneWidget);
      const List<String> labels = [
        'Music',
        'Video',
        'Radio',
        'Podcasts',
        'Streaming',
      ];
      final List<Rect> rects = [
        for (final String label in labels)
          tester.getRect(
            find
                .ancestor(
                  of: find.text(label).first,
                  matching: find.byType(HomeCountCard),
                )
                .first,
          ),
      ];
      for (int i = 1; i < labels.length; i++) {
        expect(rects[i].top, closeTo(rects[0].top, 0.5), reason: labels[i]);
      }
      // Selectable: Music opens its section.
      await tester.tap(
        find
            .ancestor(
              of: find.text('Music').first,
              matching: find.byType(HomeCountCard),
            )
            .first,
      );
      await env.settle(tester, animating: true);
      expect(find.text('Home song'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
