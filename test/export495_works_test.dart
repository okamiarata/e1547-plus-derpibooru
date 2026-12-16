import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §495: Works/Projects/Requests and manual Creator elements
/// share/export their complete document through
/// Share.chooseDocument — title, description, status, tags,
/// images/local file and published links, secrets stripped.
void main() {
  StudioWork work({int? id = 7}) => StudioWork(
    id: id,
    title: 'Luna para Okami',
    requester: 'Okami',
    description: 'Un lobo bajo la luna llena.',
    tags: const ['wolf', 'moon', 'wolf'],
    urgency: StudioWorkUrgency.high,
    technique: 'Digital painting',
    medium: StudioMedium.digital,
    dueDate: DateTime(2026, 12, 20),
    status: StudioWorkStatus.published,
    publishedUrls: const [
      'https://example.com/post/1?token=<redacted>',
      'https://example.com/post/2',
    ],
    price: 500,
    requestType: 'Full illustration',
    materials: const [
      WorkMaterial(label: 'Canvas', price: 120),
    ],
    externalUrl: 'https://example.com/order/9?api_key=<redacted>',
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 15),
  );

  test('§495 work document carries the complete work', () {
    final WorkDocument document = workDocument(
      work(),
      references: [
        StudioReference(
          id: 1,
          title: 'Pose ref',
          kind: StudioReferenceKind.file,
          path: 'pose.png',
          note: 'Use this pose',
        ),
        StudioReference(
          id: 2,
          title: 'Palette',
          kind: StudioReferenceKind.url,
          path: 'https://example.com/palette.png?token=<redacted>',
        ),
      ],
      links: [
        StudioWorkLink(
          workId: 7,
          host: 'example.com',
          postId: 1,
          url: 'https://example.com/post/1?token=<redacted>',
          title: 'Published post',
          kind: PublishedWorkKind.commission,
        ),
      ],
      notes: [
        StudioNote(
          title: 'Client note',
          body: 'Keep the scarf red.',
          tags: const ['client'],
        ),
      ],
      referenceFiles: const {1: '/tmp/pose.png'},
      characterName: 'Okami Arata',
    );
    expect(document.title, 'Luna para Okami');
    expect(document.subtitle, contains('Published'));
    expect(document.body, contains('Un lobo bajo la luna llena.'));
    expect(document.body, contains('- Status: Published'));
    expect(document.body, contains('- Requested by: Okami'));
    expect(document.body, contains('- Character: Okami Arata'));
    expect(document.body, contains('Canvas'));
    expect(document.body, contains('Pose ref'));
    expect(document.body, contains('Use this pose'));
    expect(document.body, contains('Published post'));
    expect(document.body, contains('https://example.com/post/2'));
    expect(document.body, contains('Keep the scarf red.'));
    expect(document.body, isNot(contains('secret')));
    expect(document.tags, ['wolf', 'moon']);
    expect(document.imageUrls, contains('/tmp/pose.png'));
    expect(document.imageUrls, contains('https://example.com/palette.png'));
    expect(document.url, 'https://example.com/post/1');
    // Exactly one local reference file: offered as-is.
    expect(document.filePath, '/tmp/pose.png');
  });

  test('§495 several local files: no single file-as-is, all listed', () {
    final WorkDocument document = workDocument(
      work(),
      references: [
        StudioReference(id: 1, title: 'A', kind: StudioReferenceKind.file),
        StudioReference(id: 2, title: 'B', kind: StudioReferenceKind.file),
      ],
      referenceFiles: const {1: '/tmp/a.png', 2: '/tmp/b.png'},
    );
    expect(document.filePath, isNull);
    expect(document.imageUrls, containsAll(['/tmp/a.png', '/tmp/b.png']));
    expect(document.body, contains('/tmp/a.png'));
    expect(document.body, contains('/tmp/b.png'));
  });

  test('§495 manual Creator document is complete + formats keep it', () {
    final WorkDocument document = manualWorkDocument(
      ManualPublishedWork(
        id: 3,
        host: 'example.com',
        postId: 42,
        kind: PublishedWorkKind.commission,
        medium: StudioMedium.digital,
        title: 'Luna manual',
        url: 'https://example.com/post/42?token=<redacted>',
        thumbnailUrl: 'https://example.com/thumb.png',
        localFile: 'luna.png',
        tags: const ['wolf'],
        description: 'Descripción manual completa.',
        uploadDate: DateTime(2026, 12, 10),
        publicationLinks: const ['https://example.com/post/43'],
      ),
      characters: [
        DepictedCharacter(
          name: 'Okami Arata',
          franchise: 'Original',
          image: CharacterImage.url('https://example.com/okami.png'),
        ),
      ],
      requesterName: 'Okami',
      localFilePath: '/tmp/luna.png',
    );
    expect(document.title, 'Luna manual');
    expect(document.subtitle, contains('Commission'));
    expect(document.body, contains('Descripción manual completa.'));
    expect(document.body, contains('- Status: Published'));
    expect(document.body, contains('- Requested by: Okami'));
    expect(document.body, contains('Okami Arata (Original)'));
    expect(document.body, contains('https://example.com/post/43'));
    expect(document.body, isNot(contains('secret')));
    expect(document.filePath, '/tmp/luna.png');
    expect(document.imageUrls, contains('/tmp/luna.png'));
    expect(document.url, 'https://example.com/post/42');

    final String md = Share.markdown(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: document.url,
    );
    expect(md, contains('# Luna manual'));
    expect(md, contains('Descripción manual completa.'));
    expect(md, contains('#wolf'));
    expect(md, isNot(contains('secret')));

    final List<int> epub = Share.epubBytes(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: document.url,
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String chapter = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'OEBPS/chapter.xhtml').content
          as List<int>,
    );
    expect(chapter, contains('Luna manual'));
    expect(chapter, contains('Descripción manual completa.'));
    expect(chapter, isNot(contains('secret')));
  });

  testWidgets('§495 work tile menu opens the Share/Export chooser', (
    tester,
  ) async {
    final StudioRepository repository = StudioRepository(
      database: AppDatabase(NativeDatabase.memory()),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkShareMenuButton(
            // No id: nothing linked to load, the document is
            // the work itself.
            work: work(id: null),
            repository: repository,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Export original link'), findsOneWidget);
    expect(find.text('Export as Markdown'), findsOneWidget);
    expect(find.text('Export as PDF'), findsOneWidget);
    expect(find.text('Export as ebook (EPUB)'), findsOneWidget);
  });
}
