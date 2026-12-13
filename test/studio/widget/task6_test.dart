import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// §175 widget surface: Resources grid + search, Useful Pages
/// search/tags, and the shared Attach File section (empty
/// state + missing-file relink/remove actions).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late Task6Repository repo;
  late UsefulPagesRepository pages;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repo = Task6Repository(database: env.sqlite);
    pages = UsefulPagesRepository(database: env.sqlite);
  });

  tearDownAll(() => env.dispose());

  Widget wrap(Widget page) =>
      env.app(page, providers: [Provider<AppStorage>.value(value: storage)]);

  testWidgets('§175 resources grid, kind filter and search', (tester) async {
    await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.app,
        title: 'Krita',
        category: 'Drawing',
        tags: ['painting'],
        platform: 'Android',
      ),
    );
    await repo.saveResource(
      const StudioResource(kind: ResourceKind.game, title: 'Some Game'),
    );
    await tester.pumpWidget(wrap(const ResourcesPage()));
    await tester.pumpAndSettle();
    expect(find.text('Krita'), findsOneWidget);
    expect(find.text('Some Game'), findsOneWidget);
    expect(find.textContaining('#painting'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Search resources'),
      'painting',
    );
    await tester.pumpAndSettle();
    expect(find.text('Krita'), findsOneWidget);
    expect(find.text('Some Game'), findsNothing);
  });

  testWidgets('§175 useful pages search by tag/category', (tester) async {
    await pages.insert(
      UsefulPage(
        title: 'WikiFur',
        url: 'https://en.wikifur.com',
        tags: const ['reference'],
        customCategory: 'Research',
      ),
    );
    await pages.insert(
      UsefulPage(title: 'Other Site', url: 'https://example.com'),
    );
    await tester.pumpWidget(wrap(const UsefulPagesPage()));
    await tester.pumpAndSettle();
    expect(find.text('Research'), findsWidgets);
    await tester.enterText(
      find.widgetWithText(TextField, 'Search useful sites'),
      'reference',
    );
    await tester.pumpAndSettle();
    expect(find.text('WikiFur'), findsOneWidget);
    expect(find.text('Other Site'), findsNothing);
  });

  testWidgets('§175 attachment section: missing file offers relink', (
    tester,
  ) async {
    await repo.addAttachment(
      const StudioAttachment(
        ownerKind: AttachmentOwner.journal,
        ownerId: '99',
        name: 'gone.pdf',
        path: '/nonexistent/gone.pdf',
        originalPath: '/nonexistent/gone.pdf',
      ),
    );
    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: AttachmentSection(
            ownerKind: AttachmentOwner.journal,
            ownerId: '99',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Attached files'), findsOneWidget);
    expect(find.text('Attach file'), findsOneWidget);
    expect(find.text('gone.pdf'), findsOneWidget);
    expect(find.textContaining('Missing file'), findsOneWidget);
    await tester.tap(find.byTooltip('Attachment actions'));
    await tester.pumpAndSettle();
    expect(find.text('Relink…'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('§282 attachments grid previews image and text', (tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('fh282');
    addTearDown(() => dir.deleteSync(recursive: true));
    final File note = File('${dir.path}/note.txt')
      ..writeAsStringSync('Preview this attachment content');
    await repo.addAttachment(
      const StudioAttachment(
        ownerKind: AttachmentOwner.task,
        ownerId: '282',
        name: 'icon.png',
        path: 'assets/icon/app/icon.png',
      ),
    );
    await repo.addAttachment(
      StudioAttachment(
        ownerKind: AttachmentOwner.task,
        ownerId: '282',
        name: 'note.txt',
        path: note.path,
      ),
    );
    await tester.pumpWidget(
      wrap(
        const Scaffold(
          body: SingleChildScrollView(
            child: AttachmentSection(
              ownerKind: AttachmentOwner.task,
              ownerId: '282',
            ),
          ),
        ),
      ),
    );
    // Image.file decode keeps frames scheduled in tests;
    // pump fixed frames instead of settling.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('Preview this attachment'), findsOneWidget);
    expect(find.text('icon.png'), findsOneWidget);
    expect(find.text('note.txt'), findsOneWidget);
  });
}
