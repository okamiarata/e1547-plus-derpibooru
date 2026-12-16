import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  tearDown(() => playbackBarHeight.value = 0);

  testWidgets('§496 bar reports its real height as the inset', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: PlaybackBarHeightReporter(
              child: SizedBox(height: 135, width: double.infinity),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(playbackBarHeight.value, 135);
    expect(playbackBottomInset, 135 + playbackBarGap);
  });

  testWidgets('§496 body ends and FAB rests just above the playback bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    playbackBarHeight.value = 135;
    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveScaffold(
          body: ListView(
            // Explicit padding, like the post detail:
            // the end must still clear the bar.
            padding: const EdgeInsets.only(bottom: 80),
            children: const [
              SizedBox(height: 900),
              Text('Sources', key: Key('sources')),
            ],
          ),
          floatingActionButton: FloatingActionButton(
            key: const Key('fab'),
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
        ),
      ),
    );
    await tester.pump();
    // Scroll to the very end: Sources rests above the
    // bar (bar top = 800 - 135 = 665), never under it.
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final Rect sources = tester.getRect(find.byKey(const Key('sources')));
    expect(sources.bottom, lessThanOrEqualTo(665 - playbackBarGap + 80));
    expect(sources.bottom, lessThan(665));
    // FAB bottom edge just above the bar top, with the
    // standard Scaffold margin as the only gap.
    final Rect fab = tester.getRect(find.byKey(const Key('fab')));
    expect(fab.bottom, closeTo(665 - 16, 1));
  });

  testWidgets('§496 comic last page clears the bar, only while player open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget reader() => MaterialApp(
      home: Scaffold(
        body: PlaybackBodyPadding(
          child: ListView(
            children: const [
              SizedBox(height: 900),
              Text('Last page', key: Key('last-page')),
            ],
          ),
        ),
      ),
    );
    // Player closed: no extra padding, full height.
    playbackBarHeight.value = 0;
    await tester.pumpWidget(reader());
    await tester.pump();
    expect(tester.getRect(find.byType(ListView)).bottom, 800);
    // Player open (bar 135): reader ends above the bar
    // and the last page scrolls fully clear of it.
    playbackBarHeight.value = 135;
    await tester.pumpWidget(reader());
    await tester.pump();
    expect(
      tester.getRect(find.byType(ListView)).bottom,
      800 - 135 - playbackBarGap,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    final Rect last = tester.getRect(find.byKey(const Key('last-page')));
    expect(last.bottom, lessThan(800 - 135));
  });

  testWidgets('§496 Multimedia is unmuted by default', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    expect(settings.muteVideos.value, isFalse);
    // A stored choice still wins over the default.
    SharedPreferences.setMockInitialValues({'muteVideos': true});
    final Settings muted = Settings(await SharedPreferences.getInstance());
    expect(muted.muteVideos.value, isTrue);
  });
}
