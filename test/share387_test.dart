import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§387 sanitizeUrl strips secrets, keeps original link', () {
    expect(
      Share.sanitizeUrl(
        'https://user:pass@example.com/post/1?key=abc&token=x&page=2',
      ),
      'https://example.com/post/1?page=2',
    );
    expect(
      Share.sanitizeUrl('https://furaffinity.net/view/67239025'),
      'https://furaffinity.net/view/67239025',
    );
  });

  test('§387 contentText title + body + sanitized link', () {
    expect(
      Share.contentText(
        title: 'Lethargy',
        body: 'kennyoung',
        url: 'https://example.com/song?api_key=secret',
      ),
      'Lethargy\n\nkennyoung\n\nhttps://example.com/song',
    );
    expect(
      Share.contentText(title: 'Local note', body: 'text'),
      'Local note\n\ntext',
    );
  });

  test('§387 markdown + pdf export, no secrets', () {
    final String md = Share.markdown(
      title: 'Journal',
      body: 'Body',
      tags: const ['furry'],
      url: 'https://example.com/j?token=x',
    );
    expect(md, contains('# Journal'));
    expect(md, contains('#furry'));
    expect(md, isNot(contains('token')));
    final List<int> pdf = Share.pdfBytes(title: 'Journal', body: 'Body');
    expect(String.fromCharCodes(pdf.take(8)), '%PDF-1.4');
    expect(String.fromCharCodes(pdf), contains('%%EOF'));
  });

  test('§388 epub export is a valid ebook package, no secrets', () {
    final List<int> epub = Share.epubBytes(
      title: 'Comic & Journal',
      subtitle: 'Creator',
      body: 'First paragraph.\n\nSecond <paragraph>.',
      tags: const ['furry'],
      url: 'https://example.com/work?token=x',
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    expect(archive.files.first.name, 'mimetype');
    expect(
      utf8.decode(archive.files.first.content as List<int>),
      'application/epub+zip',
    );
    final Map<String, String> files = {
      for (final ArchiveFile file in archive.files)
        file.name: utf8.decode(file.content as List<int>),
    };
    expect(files.keys, contains('META-INF/container.xml'));
    expect(
      files['OEBPS/content.opf'],
      contains('<dc:title>Comic &amp; Journal</dc:title>'),
    );
    expect(files['OEBPS/nav.xhtml'], contains('chapter.xhtml'));
    expect(files['OEBPS/chapter.xhtml'], contains('Second &lt;paragraph&gt;.'));
    expect(files['OEBPS/chapter.xhtml'], contains('https://example.com/work'));
    expect(files['OEBPS/chapter.xhtml'], isNot(contains('token')));
  });

  testWidgets('§387/§390 shared Share + Export popup rows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PopupMenuButton<String>(
            itemBuilder: (context) => [
              Share.popupMenuItem(),
              Share.exportPopupMenuItem(),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(find.byIcon(Icons.share_outlined), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
  });
}
