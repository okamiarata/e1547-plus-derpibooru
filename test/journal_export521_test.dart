import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '_support/environment.dart';
import '_support/harness.dart';

/// §521 (Okami, 2026-12-16): the journal PDF was better but
/// elements still missing — local images as bare filenames,
/// comic/folder/character/wiki/grid blocks incomplete.
/// Every element exports in block order with its real image,
/// title and info, in PDF/MD/EPUB. Plain notes (already
/// exporting well) must not regress.
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late StudioRepository repository;
  late Directory supportDir;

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
    supportDir = await Directory.systemTemp.createTemp('journal521');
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
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
    await env.dispose();
    await supportDir.delete(recursive: true);
  });

  Future<BuildContext> pumpContext(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      env.app(
        Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    return captured;
  }

  testWidgets('§521 journal elements export complete, in order', (
    tester,
  ) async {
    final BuildContext context = await pumpContext(tester);
    final document = await tester.runAsync(() async {
      final String stored = await repository.storeLocalNotesFileBytes(
        testPngBytes,
        'grid.png',
      );
      final Directory charactersDir = Directory(
        '${supportDir.path}/characters',
      );
      await charactersDir.create(recursive: true);
      await File('${charactersDir.path}/avatar.png').writeAsBytes(testPngBytes);
      final int characterId = await CharacterRepository(database: env.sqlite)
          .insert(
            StudioCharacter(
              name: 'Legoshi-',
              species: 'Gray wolf',
              description: 'OC description',
              images: [CharacterImage.local('avatar.png')],
            ),
          );
      final int loreId = await repository.insertLoreEntry(
        LoreEntry(
          title: 'My Little Pony',
          source: LoreSource.imported,
          sourceUrl: 'https://en.wikifur.com/wiki/My_Little_Pony',
          blocks: [
            JournalBlock.image(
              kind: 'url',
              value: 'https://en.wikifur.com/images/windy.jpg',
            ),
            JournalBlock.text('Wiki body text.'),
          ],
        ),
      );
      await CreatorComicsStore.add(
        CreatorComic(
          id: 'comic521',
          title: 'Duncan & Eddie - Puppy Love',
          coverFileName: stored,
          pages: const [],
          chapters: const [],
        ),
      );
      await SectionFoldersStore.add(
        SectionFolder(
          id: 'folder521',
          section: 'artworks',
          title: 'Furry',
          cover: NoteImage.file(stored),
          itemIds: const ['a', 'b'],
        ),
      );
      final StudioNote journal = StudioNote(
        title: 'journal test',
        type: StudioNoteType.journal,
        blocks: [
          JournalBlock.grid([
            JournalBlock.image(kind: 'file', value: stored, caption: 'OwO'),
            JournalBlock.image(
              kind: 'url',
              value: 'https://example.com/grid2.jpg',
            ),
          ]),
          JournalBlock.comic('comic521', 'creator'),
          JournalBlock.folder('folder521', 'artworks'),
          JournalBlock.character(characterId),
          JournalBlock.context(loreId),
          JournalBlock.text('Closing text.'),
        ],
      );
      return noteExportDocument(context, journal, reload: false);
    });
    final String body = document!.body;
    // Local grid image resolved to its real file, never a
    // bare filename reference.
    expect(body, contains('${supportDir.path}/studio_notes/'));
    expect(body, isNot(contains(RegExp(r'\]\([^/)]+\.png\)'))));
    // Every element with title + info.
    expect(body, contains('**Duncan & Eddie - Puppy Love**'));
    expect(body, contains('Comic · Creator · 0 pages'));
    expect(body, contains('**Furry**'));
    expect(body, contains('Folder · artworks · 2 items'));
    expect(body, contains('**Legoshi-**'));
    expect(body, contains('Gray wolf'));
    expect(body, contains('OC description'));
    expect(body, contains('${supportDir.path}/characters/avatar.png'));
    expect(body, contains('**My Little Pony**'));
    expect(body, contains('Wiki body text.'));
    expect(body, contains('https://en.wikifur.com/images/windy.jpg'));
    // Block order preserved.
    final List<int> order = [
      body.indexOf('grid2.jpg'),
      body.indexOf('Duncan & Eddie'),
      body.indexOf('**Furry**'),
      body.indexOf('Legoshi-'),
      body.indexOf('My Little Pony'),
      body.indexOf('Closing text.'),
    ];
    expect(order, orderedEquals([...order]..sort()));
    expect(document.cover, contains('/studio_notes/'));

    // MD / EPUB / PDF carry the same complete body.
    final String md = Share.markdown(
      title: 'journal test',
      body: body,
      imageUrls: [document.cover!],
    );
    expect(md, contains('Duncan & Eddie'));
    expect(md, contains('Legoshi-'));
    final List<int> epub = Share.epubBytes(
      title: 'journal test',
      body: body,
      imageUrls: [document.cover!],
    );
    final String html = utf8.decode(
      ZipDecoder()
              .decodeBytes(epub)
              .files
              .firstWhere((f) => f.name.endsWith('chapter.xhtml'))
              .content
          as List<int>,
    );
    expect(html, contains('Duncan &amp; Eddie'));
    expect(html, contains('My Little Pony'));
    expect(html, contains('<img'));
    final List<int>? pdf = await tester.runAsync(
      () => PdfDocument.build(
        title: 'journal test',
        body: body,
        imageUrls: [document.cover!],
      ),
    );
    final String pdfText = latin1.decode(pdf!, allowInvalid: true);
    expect(pdfText, contains('Duncan & Eddie'));
    expect(pdfText, contains('Legoshi-'));
    expect(pdfText, contains('My Little Pony'));
    expect(pdfText, isNot(contains(RegExp(r'Image: [^ ]+\.png'))));
  });

  testWidgets('§521 plain note export does not regress', (tester) async {
    final BuildContext context = await pumpContext(tester);
    final document = await tester.runAsync(() async {
      final String stored = await repository.storeLocalNotesFileBytes(
        testPngBytes,
        'note.png',
      );
      return noteExportDocument(
        context,
        StudioNote(
          title: 'plain note',
          body: 'Note body text.',
          images: [NoteImage.file(stored)],
        ),
        reload: false,
      );
    });
    expect(document!.body, contains('Note body text.'));
    expect(document.body, contains('${supportDir.path}/studio_notes/'));
    expect(document.cover, contains('/studio_notes/'));
  });
}

final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);
