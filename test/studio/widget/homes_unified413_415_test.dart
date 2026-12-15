import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: env.client.storage.queryCache,
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  testWidgets('§414 ElementTile corners + translucent strip', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 240,
              child: ElementTile(
                cover: ColoredBox(color: Colors.blue),
                title: 'Song',
                subtitle: 'Artist',
                sectionIcon: Icons.music_note,
                liked: true,
                onLike: _noop,
                playable: true,
              ),
            ),
          ),
        ),
      ),
    );
    final Rect tile = tester.getRect(find.byType(ElementTile));
    final Rect like = tester.getRect(find.byIcon(Icons.favorite));
    final Rect section = tester.getRect(find.byIcon(Icons.music_note));
    final Rect play = tester.getRect(find.byIcon(Icons.play_arrow));
    expect(like.left, lessThan(tile.center.dx));
    expect(like.top, lessThan(tile.center.dy));
    expect(section.right, greaterThan(tile.center.dx));
    expect(section.top, lessThan(tile.center.dy));
    // Play in a corner, never dead-center.
    expect(play.center.dx, greaterThan(tile.center.dx));
    expect(play.center.dy, greaterThan(tile.center.dy));
    expect((play.center - tile.center).distance, greaterThan(40));
    // Translucent strip behind the title.
    final Container strip = tester.widget<Container>(
      find
          .ancestor(of: find.text('Song'), matching: find.byType(Container))
          .first,
    );
    expect(strip.color, Colors.black54);
  });

  testWidgets('§415 HomeSectionHeader icon beside title', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HomeSectionHeader(icon: Icons.menu_book, title: 'Stories'),
        ),
      ),
    );
    final Rect icon = tester.getRect(find.byIcon(Icons.menu_book));
    final Rect title = tester.getRect(find.text('Stories'));
    expect(icon.right, lessThanOrEqualTo(title.left));
    expect(icon.center.dy, closeTo(title.center.dy, 2));
  });

  testWidgets('§413 unified Home add menu design', (tester) async {
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  choice = await showHomeAddMenu(
                    context,
                    title: 'Add to Fiction',
                    entries: const [
                      HomeAddEntry(
                        value: 'story',
                        icon: Icons.menu_book,
                        title: 'Story / Fanfic',
                        subtitle: 'Write or import a story or fanfic',
                      ),
                    ],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Fiction'), findsOneWidget);
    expect(find.text('Story / Fanfic'), findsOneWidget);
    expect(find.text('Write or import a story or fanfic'), findsOneWidget);
    await tester.tap(find.text('Story / Fanfic'));
    await tester.pumpAndSettle();
    expect(choice, 'story');
  });

  displayTest('§413 Multimedia Home + opens section add menu', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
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
    expect(find.byTooltip('Add to Multimedia'), findsOneWidget);
    await tester.tap(find.byTooltip('Add to Multimedia'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Multimedia'), findsWidgets);
    expect(find.text('Music'), findsWidgets);
    expect(find.text('Streaming'), findsWidgets);
    await tester.tap(find.text('Music').last);
    await env.settle(tester, animating: true);
    // Section opened with its add menu already open (§408/§413).
    expect(find.text('Add manually'), findsOneWidget);
    expect(find.text('Post'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}

void _noop() {}
