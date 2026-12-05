import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/images.dart';

/// Build 2, item 10 (corrected): the journal cover in the Feeds
/// stream must not flash black when the card's "+" menu is
/// opened or closed. The video shows the cover going near-black
/// for exactly one frame per "+" press (4 flashes at 2.72 s,
/// 3.66 s, 4.70 s, 6.42 s) — a rebuild swapping the loaded
/// image out for its placeholder.
///
/// The cover is [CoverImage]: the file branch builds its
/// `localNotesFile` future INSIDE `build`, so every card
/// rebuild restarts the lookup and shows the loading spinner
/// for a frame; the URL/post branches keep a cached future
/// and an equal provider, so they survive rebuilds. This test
/// pins both branches through the real "+" interactions —
/// open, close, and selecting "Mark as read" (which writes a
/// mark and rebuilds the card) — and asserts the placeholder
/// never appears after any single-frame pump.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository studio;
  late ServedImageCacheManager images;
  late Directory supportDir;

  setUpAll(() async {
    await initializeTestApp();
    // The file-cover branch reads the notes folder through
    // path_provider: point it at a temp dir.
    supportDir = await Directory.systemTemp.createTemp('build2-flicker');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async {
            if (call.method == 'getApplicationSupportDirectory') {
              return supportDir.path;
            }
            return null;
          },
        );
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    studio = StudioRepository(database: env.sqlite);
  });

  tearDownAll(() async {
    await env.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await supportDir.delete(recursive: true);
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      Provider<BaseCacheManager>.value(value: images),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  /// A 4x4 red PNG. Call only inside `runAsync`: the encode
  /// is real async I/O, which never completes in FakeAsync.
  Future<Uint8List> pngOf() async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      const Rect.fromLTWH(0, 0, 4, 4),
      Paint()..color = const Color(0xFFFF0000),
    );
    final ui.Image image = await recorder.endRecording().toImage(4, 4);
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    return data!.buffer.asUint8List();
  }

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const FeedsPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // Image decoding finishes a few frames after the stream
    // loads: give the covers bounded time to leave their
    // placeholder before the test starts asserting on it.
    for (int i = 0; i < 5; i++) {
      if (find.byType(HexagonalLoadingIndicator).evaluate().isEmpty) break;
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  /// The cover is loaded (not its placeholder): no loading
  /// indicator anywhere on the page.
  void expectCoverLoaded(String step) {
    expect(
      find.byType(HexagonalLoadingIndicator),
      findsNothing,
      reason: 'cover dropped to its placeholder after $step',
    );
  }

  testWidgets('the journal cover never blanks on "+" open/close/select', (
    tester,
  ) async {
    // A taller viewport: the "+" menu opens below the card's
    // bottom row, and on the default 800x600 surface its items
    // sit half-clipped at the bottom edge, so the tap on
    // "Mark as read" misses. (This harness runs at
    // devicePixelRatio 3.0, so set it to 1.0 first.)
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1000);
    addTearDown(tester.view.reset);
    // Real file I/O (the stored cover file) runs in runAsync:
    // the test zone is FakeAsync and plain awaits on dart:io
    // never complete there.
    late String fileName;
    late int fileJournalId;
    await tester.runAsync(() async {
      final Uint8List png = await pngOf();
      images = ServedImageCacheManager(png);
      fileName = await studio.storeLocalNotesFileBytes(png, 'cover.png');
      await studio.insertNote(
        StudioNote(
          title: 'Url Cover Journal',
          type: StudioNoteType.journal,
          images: [NoteImage.url('https://example.com/cover.png')],
        ),
      );
      fileJournalId = await studio.insertNote(
        StudioNote(
          title: 'File Cover Journal',
          type: StudioNoteType.journal,
          images: [NoteImage.file(fileName)],
        ),
      );
    });
    await pumpPage(tester);

    expect(find.text('Url Cover Journal'), findsOneWidget);
    expect(find.text('File Cover Journal'), findsOneWidget);
    // Both covers are network/file images, loaded by now.
    expect(find.byType(CachedNetworkImage), findsWidgets);
    expectCoverLoaded('the initial load');

    // "+" open, close, select — three rounds. A single pump
    // after each interaction is the frame the video catches:
    // a rebuild that swaps the image out shows the placeholder
    // on exactly that frame.
    //
    // The read item is a toggle (item 10 secondary): round 0
    // reads "Mark as read" and sets read=true; round 1 reads
    // "Mark as unread" and sets read=false; round 2 reads
    // "Mark as read" again. The label and the mark flip
    // together.
    for (int round = 0; round < 3; round++) {
      final String readLabel = round.isEven ? 'Mark as read' : 'Mark as unread';
      await tester.tap(find.byTooltip('More options').first);
      await tester.pump();
      expectCoverLoaded('opening the "+" menu (round $round)');
      expect(find.text(readLabel), findsOneWidget);

      // The menu fades/scales in: a single frame leaves its
      // items mid-animation, and a tap at their laid-out
      // position lands on the menu barrier instead of the item.
      // Let the entrance finish before tapping.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expectCoverLoaded('the "+" menu settling open (round $round)');

      // Tapping the text warns (the text's own render object
      // is not a hit target) but the tap still dispatches to
      // the menu item's InkWell underneath — the mark assertion
      // below proves the selection landed.
      await tester.tap(find.text(readLabel));
      await tester.pump();
      expectCoverLoaded('selecting "$readLabel" (round $round)');
      // The tap must have selected the item, not just dismissed
      // the menu onto its barrier: the tapped "+" belongs to the
      // first card (the file-cover journal, newest first), so
      // its mark flips every round.
      final FeedMark? mark = await tester.runAsync<FeedMark?>(
        () => studio.getFeedMark(journalMarkKey(fileJournalId)),
      );
      // A mark with nothing left is deleted, not kept empty —
      // so "unread" reads back as no mark at all.
      expect(mark?.read ?? false, round.isEven);

      await tester.tap(find.byTooltip('More options').first);
      await tester.pump();
      expectCoverLoaded('reopening the "+" menu (round $round)');
      // Close by tapping the app bar: a tap outside the menu
      // panel hits its barrier and dismisses it. (Escape does
      // not dismiss a popup menu, so the previous menu stayed
      // open and the next round saw two of them.)
      await tester.tapAt(const Offset(400, 50));
      // The menu exits with an animation: one frame leaves its
      // items mounted, so let it finish before asserting it is
      // gone.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(readLabel), findsNothing);
      expectCoverLoaded('closing the "+" menu (round $round)');
    }
  });
}
