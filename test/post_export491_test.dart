import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post({String ext = 'png', String? file}) => Post(
  id: 1530794141,
  file: file ?? 'https://example.com/full.png?token=secret',
  sample: 'https://example.com/sample.png',
  preview: 'https://example.com/preview.png',
  width: 1200,
  height: 900,
  ext: ext,
  size: 204800,
  variants: const {'page2': 'https://example.com/page2.png'},
  tags: const {
    'artist': ['okami'],
    'general': ['wolf', 'moon'],
  },
  uploaderId: 7,
  uploaderName: 'okamiarata',
  createdAt: DateTime(2026, 12, 15),
  updatedAt: null,
  score: 42,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: 9,
  isFavorited: false,
  commentCount: 3,
  description: 'Luna llena\nUna descripción completa del post.',
  sources: const ['https://example.com/original?api_key=secret'],
  pools: const [12],
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: null,
    children: [],
  ),
);

void main() {
  test('§491 post document carries the complete post', () {
    final PostDocument document = postDocument(_post(), host: 'example.com');
    expect(document.title, 'Luna llena');
    expect(document.subtitle, contains('okamiarata'));
    expect(document.body, contains('descripción completa'));
    expect(document.body, contains('## Details'));
    expect(document.body, contains('Score: 42'));
    expect(document.body, contains('artist: okami'));
    expect(document.body, contains('https://example.com/original'));
    expect(document.body, isNot(contains('secret')));
    expect(document.tags, containsAll(['okami', 'wolf', 'moon']));
    expect(document.imageUrls.first, contains('full.png'));
    expect(document.imageUrls, contains('https://example.com/page2.png'));
  });

  test('§491 video post exports cover + file link, not mp4 image', () {
    final PostDocument document = postDocument(
      _post(ext: 'mp4', file: 'https://example.com/movie.mp4?token=x'),
    );
    expect(document.imageUrls, ['https://example.com/preview.png']);
    expect(document.body, contains('File: https://example.com/movie.mp4'));
    expect(document.body, isNot(contains('token')));
  });

  test('§491 markdown + epub keep image, tags, no secrets', () {
    final PostDocument document = postDocument(_post());
    final String md = Share.markdown(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: 'https://example.com/post/1?token=x',
    );
    expect(md, contains('# Luna llena'));
    expect(md, contains('![Luna llena]'));
    expect(md, contains('#wolf'));
    expect(md, isNot(contains('secret')));
    final List<int> epub = Share.epubBytes(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: 'https://example.com/post/1',
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String chapter = utf8.decode(
      archive.files.firstWhere((f) => f.name == 'OEBPS/chapter.xhtml').content
          as List<int>,
    );
    expect(chapter, contains('Luna llena'));
    expect(chapter, contains('descripción completa'));
    expect(chapter, contains('<img'));
    expect(chapter, isNot(contains('secret')));
  });

  testWidgets('§491 export opens the format chooser in Spanish', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('en'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => shareOrExportPost(
                context,
                _post(),
                export: true,
                shareUrl: 'https://example.com/post/1',
                host: 'example.com',
              ),
              child: const Text('Export'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar el enlace original'), findsOneWidget);
    expect(find.text('Exportar como Markdown'), findsOneWidget);
    expect(find.text('Exportar como PDF'), findsOneWidget);
    expect(find.text('Exportar como ebook (EPUB)'), findsOneWidget);
  });
}
