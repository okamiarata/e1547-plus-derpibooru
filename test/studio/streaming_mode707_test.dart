import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/app/data/navigation.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§707 Streaming is a complete Multimedia variant mode', () {
    expect(DrawerMode.streaming.label, 'Streaming');
    expect(DrawerMode.streaming.homeTitle, 'Streaming Home');
    expect(DrawerMode.streaming.isMultimediaVariant, isTrue);
    expect(
      drawerModeSwitcherEntries(DrawerMode.values),
      isNot(contains(DrawerMode.streaming)),
    );
    expect(
      drawerModeSwitcherEntries(DrawerMode.values),
      contains(DrawerMode.multimedia),
    );
    expect(multimediaVariantChoices(DrawerMode.values), [
      DrawerMode.multimedia,
      DrawerMode.streaming,
    ]);
    expect(
      drawerModeSwitcherEntries([DrawerMode.viewer, DrawerMode.streaming]),
      [DrawerMode.viewer, DrawerMode.streaming],
    );
  });

  testWidgets('§707 shared mode button chooser returns Streaming', (
    tester,
  ) async {
    DrawerMode? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                picked = await showMultimediaVariantChooser(
                  context,
                  DrawerMode.values,
                  current: DrawerMode.multimedia,
                );
              },
              child: const Text('choose'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('choose'));
    await tester.pumpAndSettle();
    expect(find.text('Multimedia'), findsOneWidget);
    expect(find.text('Streaming'), findsOneWidget);
    await tester.tap(find.text('Streaming'));
    await tester.pumpAndSettle();
    expect(picked, DrawerMode.streaming);
  });

  test('§707 drawer sections belong to their own mode', () {
    NamedRouterDrawerDestination destination(String path) => rootDestintations
        .whereType<NamedRouterDrawerDestination>()
        .firstWhere((entry) => entry.path == path);
    expect(destination('/multimedia/streaming').group, 'streaming');
    expect(destination('/streaming/favourites').group, 'streaming-marks');
    expect(destination('/streaming/history').group, 'streaming-marks');
    expect(destination('/streaming/watch-later').group, 'streaming-marks');
    expect(destination('/multimedia/music').group, 'multimedia');
    expect(destination('/multimedia/favourites').group, 'multimedia-marks');
  });

  test('§707 source categories are separated by mode', () {
    expect(
      multimediaModeCategories,
      isNot(contains(MultimediaSourceCategory.streaming)),
    );
    expect(streamingModeCategories, [MultimediaSourceCategory.streaming]);
    expect(
      multimediaCategoryAllowed(
        MultimediaSourceCategory.streaming,
        multimediaModeCategories,
      ),
      isFalse,
    );
    expect(
      multimediaCategoryAllowed(
        MultimediaSourceCategory.video,
        streamingModeCategories,
      ),
      isFalse,
    );
  });

  test('§707 Home marks do not mix Multimedia and Streaming', () {
    PlaylistItem item(String title, PlaylistSourceKind kind) => PlaylistItem(
      title: title,
      mediaKind: PlaylistMediaKind.video,
      sourceKind: kind,
      liked: true,
      watchLater: true,
      lastPlayedAt: DateTime(2026),
    );
    final items = [
      item('video', PlaylistSourceKind.file),
      item('stream', PlaylistSourceKind.streaming),
    ];
    final multimedia = multimediaHomeSections(items, hideNsfw: false);
    final streaming = multimediaHomeSections(
      items,
      hideNsfw: false,
      streamingMode: true,
    );
    expect(multimedia[PlaylistSection.favourites]!.map((i) => i.title), [
      'video',
    ]);
    expect(streaming[PlaylistSection.favourites]!.map((i) => i.title), [
      'stream',
    ]);
    expect(streaming[PlaylistSection.history]!.map((i) => i.title), ['stream']);
    expect(multimedia[PlaylistSection.watchLater]!.map((i) => i.title), [
      'video',
    ]);
  });
}
