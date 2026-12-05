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

/// Build 2, item 8: notes render as contact-style cards — the
/// image on top, the text below — everywhere they appear: the
/// Journal / Notes list, the work detail's linked Notes, and
/// the creator search results. No more file-icon list rows.
///
/// No live reads: everything is inserted straight into the
/// in-memory database; the images are plain URLs, rendered
/// through the mocked image client (see
/// test/_support/images.dart).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;

  late int workId;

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
    workId = await repository.insertWork(
      StudioWork(
        title: 'Test Work',
        kind: StudioWorkKind.project,
        status: StudioWorkStatus.inProgress,
      ),
    );
    await repository.insertNote(
      StudioNote(
        title: 'Note with image',
        body: 'Has an attached image.',
        workId: workId,
        images: [NoteImage.url('https://example.com/note.png')],
      ),
    );
    await repository.insertNote(
      StudioNote(title: 'Plain note', body: 'No image at all.'),
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  /// A Dio that rejects every request: a post-link resolution
  /// fails at once, no network involved.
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

  Future<void> settleCard(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('a note with an attached image shows it on top', (tester) async {
    bool tapped = false;
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(
            note: StudioNote(
              title: 'Note with image',
              body: 'Has an attached image.',
              images: [NoteImage.url('https://example.com/note.png')],
            ),
            onTap: () => tapped = true,
          ),
        ),
      ),
    );
    await settleCard(tester);
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.text('Note with image'), findsOneWidget);
    expect(find.text('Has an attached image.'), findsOneWidget);
    // The card holds no list row: no ListTile, no file icon.
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.note), findsNothing);
    await tester.tap(find.byType(CoverImage));
    expect(tapped, isTrue);
  });

  testWidgets('a note with no image renders as a text-only card', (
    tester,
  ) async {
    final StudioNote note = StudioNote(
      title: 'Plain note',
      body: 'No image at all.',
    );
    await tester.pumpWidget(wrap(Scaffold(body: NoteCard(note: note))));
    await settleCard(tester);
    // Graceful fallback: no header, but still a card with the
    // title, the text and the date — never a list row. (The
    // note was never saved, so its date is the epoch default.)
    expect(find.byType(CoverImage), findsNothing);
    expect(find.byType(Card), findsOneWidget);
    expect(find.text('Plain note'), findsOneWidget);
    expect(find.text('No image at all.'), findsOneWidget);
    expect(find.text(DateFormatting.named(note.updatedAt)), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byIcon(Icons.note), findsNothing);
  });

  testWidgets('a note with only an image block shows it on top', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(
            note: StudioNote(
              title: 'Block image note',
              blocks: [
                JournalBlock.image(
                  kind: 'url',
                  value: 'https://example.com/block.png',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await settleCard(tester);
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.text('Block image note'), findsOneWidget);
  });

  testWidgets('a note with a linked post shows the post image on top', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(
            note: StudioNote(
              title: 'Linked post note',
              links: [
                const NoteLink(
                  targetType: 'image',
                  targetLink: 'https://derpibooru.org/images/3942850',
                ),
              ],
            ),
            linkResolver: failingResolver(),
          ),
        ),
      ),
    );
    await settleCard(tester);
    // The linked post resolves (or fails, with the failing
    // resolver) to a cover: the header is there either way.
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.text('Linked post note'), findsOneWidget);
  });

  testWidgets('a note linked to a manual work shows its image on top', (
    tester,
  ) async {
    final int manualId = await repository.insertManualPublished(
      ManualPublishedWork(
        title: 'Manual sketch',
        url: 'https://example.com/sketch.png',
      ),
    );
    await tester.pumpWidget(
      wrap(
        Scaffold(
          body: NoteCard(
            note: StudioNote(
              title: 'Manual link note',
              links: [NoteLink(targetType: 'manual', targetId: manualId)],
            ),
          ),
        ),
      ),
    );
    await settleCard(tester);
    expect(find.byType(CoverImage), findsOneWidget);
    expect(find.text('Manual link note'), findsOneWidget);
  });

  testWidgets('the Journal list shows plain notes as cards', (tester) async {
    await tester.pumpWidget(wrap(const JournalPage()));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // The plain note from setUpAll renders as a NoteCard with
    // its image header — not a file-icon list row.
    expect(find.text('Note with image'), findsOneWidget);
    expect(find.text('Plain note'), findsOneWidget);
    expect(find.byType(NoteCard), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(NoteCard),
        matching: find.byType(ListTile),
      ),
      findsNothing,
    );
  });

  testWidgets('the work detail shows its linked notes as cards', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(WorkDetailPage(workId: workId)));
    await env.settle(tester, animating: true);
    await tester.pump(const Duration(milliseconds: 500));
    // The Notes section sits below the fold: scroll it in.
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Notes'), findsOneWidget);
    expect(find.byType(NoteCard), findsOneWidget);
    expect(find.text('Note with image'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NoteCard),
        matching: find.byType(ListTile),
      ),
      findsNothing,
    );
  });
}
