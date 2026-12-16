import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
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

/// §531 (Okami, 2026-12-16): exported posts already worked,
/// but the notes added in the Creator detail did not travel.
/// Every added note/journal now exports complete (title,
/// subtitle, cover, blocks/body, details, links) in
/// PDF/MD/EPUB — from the manual element, the Creator source
/// post and the same post exported from Gallery.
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
    supportDir = await Directory.systemTemp.createTemp('notes531');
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

  testWidgets('§531 manual post export carries added notes complete', (
    tester,
  ) async {
    final BuildContext context = await pumpContext(tester);
    final result = await tester.runAsync(() async {
      final int manualId = await repository.insertManualPublished(
        ManualPublishedWork(
          kind: PublishedWorkKind.artwork,
          title: 'OwO',
          description: 'owo uwu',
          tags: const ['pony', 'furry'],
        ),
      );
      final String stored = await repository.storeLocalNotesFileBytes(
        testPngBytes,
        'note-cover.png',
      );
      await repository.insertNote(
        StudioNote(
          title: 'owo',
          subtitle: 'nota agregada',
          body: 'hdhdjskksk cuerpo completo de la nota',
          tags: const ['nota'],
          images: [NoteImage.file(stored)],
          links: [NoteLink(targetType: 'manual', targetId: manualId)],
        ),
      );
      // A note for another element must not leak in.
      await repository.insertNote(
        StudioNote(
          title: 'otra nota',
          body: 'no debe salir',
          links: const [NoteLink(targetType: 'manual', targetId: 999999)],
        ),
      );
      final ManualPublishedWork entry = (await repository.getManualPublished(
        manualId,
      ))!;
      final String? section = await creatorNotesExportSection(
        context,
        repository: repository,
        itemKey: creatorManualItemKey(entry),
        manualId: entry.id,
      );
      return manualWorkDocument(entry, notesSection: section);
    });
    final WorkDocument document = result!;
    expect(document.body, contains('## Notes'));
    expect(document.body, contains('### owo'));
    expect(document.body, contains('> nota agregada'));
    expect(document.body, contains('hdhdjskksk cuerpo completo de la nota'));
    expect(document.body, contains('Tags: nota'));
    // Note cover resolved to its real file, inline.
    expect(document.body, contains('${supportDir.path}/studio_notes/'));
    expect(document.body, isNot(contains('no debe salir')));

    final String md = Share.markdown(
      title: document.title,
      body: document.body,
      imageUrls: document.imageUrls,
    );
    expect(md, contains('hdhdjskksk'));
    final List<int> epub = Share.epubBytes(
      title: document.title,
      body: document.body,
      imageUrls: document.imageUrls,
    );
    final String html = utf8.decode(
      ZipDecoder()
              .decodeBytes(epub)
              .files
              .firstWhere((f) => f.name.endsWith('chapter.xhtml'))
              .content
          as List<int>,
    );
    expect(html, contains('hdhdjskksk'));
    expect(html, contains('<img'));
    final List<int>? pdf = await tester.runAsync(
      () => PdfDocument.build(
        title: document.title,
        body: document.body,
        imageUrls: document.imageUrls,
      ),
    );
    final String pdfText = latin1.decode(pdf!, allowInvalid: true);
    expect(pdfText, contains('hdhdjskksk'));
    expect(pdfText, contains('nota agregada'));
  });

  testWidgets('§531 source post notes resolve by exact identity', (
    tester,
  ) async {
    final BuildContext context = await pumpContext(tester);
    final String? section = await tester.runAsync<String?>(() async {
      await repository.insertNote(
        StudioNote(
          title: 'nota source',
          body: 'cuerpo source completo',
          links: [
            NoteLink(
              targetType: 'creator',
              targetLink: creatorSourceItemKey('e621.net', 42),
            ),
          ],
        ),
      );
      return creatorNotesExportSection(
        context,
        repository: repository,
        itemKey: creatorSourceItemKey('e621.net', 42),
      );
    });
    expect(section, contains('### nota source'));
    expect(section, contains('cuerpo source completo'));

    // The post document appends the section after Sources.
    final PostDocument document = postDocument(
      Post(
        id: 42,
        file: 'https://example.com/post.png',
        sample: 'https://example.com/post.png',
        preview: 'https://example.com/post.png',
        variants: const {},
        uploaderId: 1,
        updatedAt: null,
        vote: null,
        isDeleted: false,
        isFavorited: false,
        pools: const [],
        width: 10,
        height: 10,
        ext: 'png',
        size: 100,
        tags: const {},
        uploaderName: 'artist',
        createdAt: DateTime(2026, 12, 16),
        score: 1,
        rating: Rating.s,
        favCount: 0,
        commentCount: 0,
        description: 'Post title',
        sources: const ['https://e621.net/posts/42'],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
      host: 'e621.net',
      notesSection: section,
    );
    expect(document.body, contains('## Notes'));
    expect(document.body, contains('cuerpo source completo'));
    expect(
      document.body.indexOf('## Sources'),
      lessThan(document.body.indexOf('## Notes')),
    );
  });

  test('§531 work document uses resolved notes section', () {
    final WorkDocument document = workDocument(
      StudioWork(id: 7, title: 'Work'),
      notes: [
        StudioNote(
          title: 'n',
          body: 'plain',
          images: [NoteImage.file('bare.png')],
        ),
      ],
      notesSection: '## Notes\n\n### n\n\nresolved ![n](/tmp/real.png)',
    );
    expect(document.body, contains('resolved'));
    // Raw local filename never rides in imageUrls.
    expect(document.imageUrls, isNot(contains('bare.png')));
  });
}

final Uint8List testPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
  'z9DwHwAGAAJ/IQJzOwAAAABJRU5ErkJggg==',
);
