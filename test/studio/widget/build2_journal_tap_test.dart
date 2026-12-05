import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Build 2, item 4: a journal whose hero/cover is a post link
/// must open the journal when tapped — the cover image must not
/// intercept the tap and open the gallery instead.
///
/// The resolver fails fast (a Dio that rejects every request),
/// so the cover renders as the unresolved icon + host tile —
/// the exact case that used to swallow the tap.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  late StudioNote journal;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = StudioRepository(database: env.sqlite);
    final int id = await repository.insertNote(
      StudioNote(
        title: 'Post cover journal',
        type: StudioNoteType.journal,
        blocks: [JournalBlock.text('Journal body text')],
        heroImage: 'https://derpibooru.org/images/3942850',
        heroMode: NoteHeroMode.single,
      ),
    );
    journal = (await repository.allNotes()).singleWhere((n) => n.id == id);
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  /// A Dio that rejects every request: the post-link
  /// resolution fails at once, no network involved.
  Dio failingDio() {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.reject(
          DioException(requestOptions: options, error: 'test: no network'),
        ),
      ),
    );
    return dio;
  }

  PublicationLinkResolver failingResolver() =>
      PublicationLinkResolver(createDio: failingDio);

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  testWidgets('tapping a post-link cover opens the journal', (tester) async {
    // The card's own tap is the stand-in for opening the
    // journal: with the bug, the cover's inner InkWell won
    // and the card's tap never fired. (Navigating to the real
    // detail page would resolve the same post link a second
    // time with the detail page's own resolver — a live
    // request the test must not make.)
    bool tapped = false;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: JournalEntryCard(
            note: journal,
            linkResolver: failingResolver(),
            onTap: () => tapped = true,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // The cover renders (unresolved post tile)…
    expect(find.byType(CoverImage), findsOneWidget);
    // …without its own tap handler: the card owns the tap.
    expect(
      find.descendant(
        of: find.byType(CoverImage),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tester.tap(find.byType(CoverImage));
    await tester.pump(const Duration(milliseconds: 300));
    // …and the tap reaches the card, not the post.
    expect(tapped, isTrue);
  });

  testWidgets('an interactive cover keeps its own tap handler', (tester) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: CoverImage(
            image: NoteImage.post('https://derpibooru.org/images/3942850'),
            linkResolver: failingResolver(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    // Interactive (the editor's image grid): the unresolved
    // tile still opens the link in the browser.
    expect(find.byType(InkWell), findsOneWidget);
  });
}
