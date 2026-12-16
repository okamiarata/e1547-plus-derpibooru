import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §508 Tailspace tags + §510 export cover image on top.
void main() {
  test('§508 tags from .data grouped, exact id, ids registered', () {
    // Turbo-stream shape: values array, object keys/values
    // are references into it.
    final List<Object?> values = [
      {'_1': 2}, // 0 root
      'post', // 1
      {'_3': 4, '_5': 6, '_7': 8}, // 2 post object
      'id', // 3
      2112, // 4
      'title', // 5
      'Balls deep', // 6
      'tags', // 7
      [9, 15], // 8
      {'_3': 10, '_11': 12, '_13': 14}, // 9 tag
      6017, // 10
      'name', // 11
      'anal', // 12
      'category', // 13
      'general', // 14
      {'_3': 16, '_11': 17, '_13': 18}, // 15 tag
      42, // 16
      'braixen', // 17
      'species', // 18
    ];
    final Map<String, List<String>> tags = tailspaceTagsFromData(
      jsonEncode(values),
      id: 2112,
    );
    expect(tags['general'], ['anal']);
    expect(tags['species'], ['braixen']);
    expect(tailspaceTagIdForName('anal'), 6017);
    expect(tailspaceTagIdForName('braixen'), 42);
    // Wrong id: no tags borrowed from another post.
    expect(tailspaceTagsFromData(jsonEncode(values), id: 999), isEmpty);
  });

  test('§508 post card tag chips are kept, not just placeholder', () {
    final result = tailspacePostsPageFromHtml('''
<html><body><div>
<a href="/artist/someone/post/7"><img src="https://pics.tailspace.com/post-media/abc-mini.jpg">Title</a>
<a href="/browse-posts?tag=anal">anal</a>
<a href="/browse?tag=42">braixen</a>
</div></body></html>''');
    expect(result.posts, hasLength(1));
    expect(
      result.posts.first.tags['general'],
      containsAll(['tailspace_post', 'anal', 'braixen']),
    );
    expect(tailspaceTagIdForName('braixen'), 42);
  });

  test('§510 EPUB cover image above title, rest after body', () {
    final List<int> epub = Share.epubBytes(
      title: 'My Title',
      body: 'Hello body.',
      imageUrls: const [
        'https://example.com/cover.jpg',
        'https://example.com/second.jpg',
      ],
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final ArchiveFile chapter = archive.files.firstWhere(
      (f) => f.name.endsWith('chapter.xhtml'),
    );
    final String html = utf8.decode(chapter.content as List<int>);
    expect(html.indexOf('cover.jpg'), lessThan(html.indexOf('<h1>')));
    expect(html.indexOf('second.jpg'), greaterThan(html.indexOf('Hello')));
    expect('cover.jpg'.allMatches(html), hasLength(1));
  });

  test('§510 PDF cover image drawn before title text', () async {
    final List<int> pdf = await PdfDocument.build(
      title: 'My Title',
      body: 'Hello body.',
      imageUrls: const ['https://invalid.example/cover.jpg'],
    );
    final String text = latin1.decode(pdf, allowInvalid: true);
    expect(
      text.indexOf('Image: https://invalid.example/cover.jpg'),
      lessThan(text.indexOf('My Title')),
    );
  });

  test('§512 note export: body beside blocks, links, hero first', () {
    final StudioNote note = StudioNote(
      title: 'Nota',
      body: 'Cuerpo plano.',
      heroImage: 'https://example.com/hero.jpg',
      blocks: [JournalBlock.text('Bloque.')],
      links: const [
        NoteLink(targetType: 'character', targetId: 7),
        NoteLink(targetType: 'feed', targetLink: 'https://example.com/feed'),
      ],
      images: [NoteImage.url('https://example.com/attached.jpg')],
    );
    expect(note.exportBody, contains('Cuerpo plano.'));
    expect(note.exportBody, contains('Bloque.'));
    expect(note.exportBody, contains('character #7'));
    expect(note.exportBody, contains('https://example.com/feed'));
    // Cover/hero first, so export puts the image on top.
    expect(note.exportImages.first, 'https://example.com/hero.jpg');
    final String md = Share.markdown(
      title: note.title,
      body: note.exportBody,
      imageUrls: note.exportImages,
    );
    expect(md.indexOf('hero.jpg'), lessThan(md.indexOf('# Nota')));
  });

  test('§513 reference export: thumbnail cover first, all info', () {
    final ReferenceDocument doc = referenceDocument(
      StudioReference(
        title: 'Ref',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/ref.jpg',
        note: 'Nota ref.',
        categoryType: StudioReferenceCategory.creator,
        categoryValue: 'item:1',
        thumbnailPath: 'https://example.com/thumb.jpg',
        workId: 9,
      ),
      workTitle: 'Obra',
    );
    expect(doc.imageUrls.first, 'https://example.com/thumb.jpg');
    expect(doc.body, contains('Nota ref.'));
    expect(doc.body, contains('Creator: item:1'));
    expect(doc.body, contains('Work: Obra'));
    final ReferenceDocument collection = referencesCollectionDocument([doc]);
    expect(
      collection.body.indexOf('thumb.jpg'),
      lessThan(collection.body.indexOf('Nota ref.')),
    );
  });

  test('§514 writings export: all chapters numbered, cover first', () {
    final CharacterStory story = CharacterStory(
      title: 'Historia',
      synopsis: 'Sinopsis.',
      author: 'Autora',
      tags: const ['tag1'],
      cover: NoteImage.url('https://example.com/cover.jpg'),
    );
    final List<CharacterChapter> chapters = [
      CharacterChapter(
        storyId: 1,
        title: 'Dos',
        body: 'Texto dos.',
        position: 2,
        sourceUrl: 'https://example.com/2',
      ),
      CharacterChapter(
        storyId: 1,
        title: 'Uno',
        body: 'Texto uno.',
        position: 1,
        cover: NoteImage.url('https://example.com/ch1.jpg'),
      ),
    ];
    final String body = characterStoryExportBody(story, chapters);
    expect(body, contains('## 1. Uno'));
    expect(body, contains('## 2. Dos'));
    expect(body.indexOf('Texto uno.'), lessThan(body.indexOf('Texto dos.')));
    expect(body, contains('https://example.com/2'));
    expect(body, contains('Tags: tag1'));
    expect(
      characterStoryExportImages(story, chapters).first,
      'https://example.com/cover.jpg',
    );
  });
}
