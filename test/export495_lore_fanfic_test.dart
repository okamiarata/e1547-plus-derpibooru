import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §495 Lore/Wiki + Fanfics Share/Export: the complete
/// document content behind the "+" menus (blocks, images,
/// tags, sanitized original link), never the card stub and
/// never an internal scheme.
void main() {
  test('§495 shareableOriginalUrl: http(s) sanitized, internal dropped', () {
    expect(
      shareableOriginalUrl(
        'https://user:pass@wiki.example.com/wiki/Wolf?token=abc&page=2',
      ),
      'https://wiki.example.com/wiki/Wolf?page=2',
    );
    expect(shareableOriginalUrl('lore:42'), isNull);
    expect(shareableOriginalUrl('pdf:/data/books/wolf.pdf'), isNull);
    expect(shareableOriginalUrl(''), isNull);
    expect(shareableOriginalUrl(null), isNull);
  });

  test('§495 journalBlocksExportBody/Images: every block kind travels', () {
    final List<JournalBlock> blocks = [
      JournalBlock.heading('Origins', level: 3),
      JournalBlock.text(
        'See the pack and the den.',
        spans: const [
          JournalTextSpan(text: 'See the '),
          JournalTextSpan(
            text: 'pack',
            url: 'https://wiki.example.com/wiki/Pack?api_key=secret',
          ),
          JournalTextSpan(text: ' and the '),
          JournalTextSpan(text: 'den', url: 'lore:7'),
          JournalTextSpan(text: '.'),
        ],
      ),
      JournalBlock.image(
        kind: 'url',
        value: 'https://cdn.example.com/wolf.png?sig=secret',
        caption: 'The wolf',
      ),
      JournalBlock.grid([
        JournalBlock.image(
          kind: 'url',
          value: 'https://cdn.example.com/pup.png',
        ),
        JournalBlock.post('https://e621.net/posts/123?key=secret'),
      ]),
      JournalBlock.table(const [
        ['Name', 'Role'],
        ['Okami', 'Alpha | founder'],
      ]),
      JournalBlock.link(
        url: 'https://example.com/ref?token=secret',
        title: 'Reference',
        description: 'Why it matters',
      ),
      JournalBlock.video(
        url: 'https://example.com/clip.mp4',
        poster: 'https://cdn.example.com/poster.png',
        caption: 'Clip',
      ),
      JournalBlock.character(99, caption: 'The alpha'),
      JournalBlock.file(title: 'Field notes', storedName: 'internal-9.pdf'),
    ];

    final String body = journalBlocksExportBody(blocks);
    expect(body, contains('### Origins'));
    expect(body, contains('[pack](https://wiki.example.com/wiki/Pack)'));
    expect(body, contains('and the den.'));
    expect(body, isNot(contains('lore:7')));
    expect(body, contains('![The wolf](https://cdn.example.com/wolf.png)'));
    expect(body, contains('*The wolf*'));
    expect(body, contains('![](https://cdn.example.com/pup.png)'));
    expect(body, contains('[Post](https://e621.net/posts/123)'));
    expect(body, contains('Name | Role'));
    expect(body, contains(r'Okami | Alpha \| founder'));
    expect(body, contains('[Reference](https://example.com/ref)'));
    expect(body, contains('Why it matters'));
    expect(body, contains('[Clip](https://example.com/clip.mp4)'));
    expect(body, contains('**The alpha**'));
    expect(body, contains('Field notes'));
    expect(body, isNot(contains('internal-9.pdf')));
    expect(body, isNot(contains('secret')));

    expect(
      journalBlocksExportImages(
        blocks,
        extra: ['https://cdn.example.com/cover.png'],
      ),
      [
        'https://cdn.example.com/cover.png',
        'https://cdn.example.com/wolf.png',
        'https://cdn.example.com/pup.png',
        'https://cdn.example.com/poster.png',
      ],
    );
  });

  test('§495 loreEntryExportBody: About names + blocks', () async {
    final LoreEntry entry = LoreEntry(
      title: 'The Pack',
      blocks: [JournalBlock.text('Full lore text.')],
      linkedEntities: const [
        LoreLinkedEntity(type: 'character', id: 3),
        LoreLinkedEntity(type: 'place', id: 4),
      ],
      source: LoreSource.imported,
      sourceUrl: 'https://wiki.example.com/wiki/Pack?token=secret',
    );
    final String body = await loreEntryExportBody(
      entry,
      characterName: (id) async => id == 3 ? 'Okami' : null,
    );
    expect(body, 'About: Okami\n\nFull lore text.');
    expect(
      shareableOriginalUrl(entry.sourceUrl),
      'https://wiki.example.com/wiki/Pack',
    );
  });

  test('§495 fanfic preview/story bodies: chapters complete or linked', () {
    const FanficStory fanfic = FanficStory(
      externalId: '1',
      title: 'Moon Tale',
      author: 'Writer',
      sourceUrl: 'https://www.fimfiction.net/story/1/moon?token=secret',
      rating: 'Teen',
      status: 'Complete',
      synopsis: 'A synopsis.',
      coverUrl: 'https://cdn.example.com/cover.png',
      tags: ['wolf', 'moon'],
      chapters: [
        FanficChapterMeta(
          externalId: 'c1',
          title: 'One',
          link: 'https://www.fimfiction.net/story/1/1',
        ),
      ],
    );
    final FanficStory withText = fanfic.copyWith(
      chapters: [
        FanficChapterMeta(
          externalId: 'c1',
          title: 'One',
          link: 'https://www.fimfiction.net/story/1/1',
          blocks: [JournalBlock.text('Chapter text.')],
        ),
        const FanficChapterMeta(
          externalId: 'c2',
          title: 'Two',
          link: 'https://www.fimfiction.net/story/1/2',
        ),
      ],
    );

    final String body = fanficStoryExportBody(withText);
    expect(body, contains('by Writer'));
    expect(body, contains('A synopsis.'));
    expect(body, contains('## One\n\nChapter text.'));
    expect(
      body,
      contains(
        '## Two\n\n[Read this chapter](https://www.fimfiction.net/story/1/2)',
      ),
    );
    expect(fanficStoryExportImages(withText), [
      'https://cdn.example.com/cover.png',
    ]);

    final CharacterStory story = CharacterStory(
      title: 'Moon Tale',
      synopsis: 'A synopsis.',
      author: 'Writer',
      tags: const ['wolf'],
      sourceUrl: 'https://www.fimfiction.net/story/1/moon',
      cover: NoteImage.url('https://cdn.example.com/cover.png'),
    );
    final List<CharacterChapter> chapters = [
      CharacterChapter(
        storyId: 1,
        title: 'One',
        blocks: [JournalBlock.text('Chapter text.')],
      ),
      CharacterChapter(
        storyId: 1,
        title: 'Two',
        sourceUrl: 'https://www.fimfiction.net/story/1/2',
      ),
    ];
    final String storyBody = characterStoryExportBody(story, chapters);
    expect(storyBody, contains('## One\n\nChapter text.'));
    expect(storyBody, contains('[Read this chapter]'));
    expect(characterStoryExportImages(story, chapters), [
      'https://cdn.example.com/cover.png',
    ]);
  });

  testWidgets('§495 fanfic preview "+" offers Share and Export', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FanficPreviewCard(
              fanfic: FanficStory(
                externalId: '1',
                title: 'Moon Tale',
                author: 'Writer',
                sourceUrl: 'https://www.fimfiction.net/story/1/moon',
                synopsis: 'A synopsis.',
                tags: ['wolf'],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsNothing);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
  });

  test('§495 markdown document from lore blocks carries all of it', () {
    final List<JournalBlock> blocks = [
      JournalBlock.text('Body text.'),
      JournalBlock.image(
        kind: 'url',
        value: 'https://cdn.example.com/a.png',
        caption: 'A',
      ),
    ];
    final String md = Share.markdown(
      title: 'The Pack',
      subtitle: 'Imported',
      body: journalBlocksExportBody(blocks),
      imageUrls: journalBlocksExportImages(blocks),
      url: shareableOriginalUrl(
        'https://wiki.example.com/wiki/Pack?token=secret',
      ),
    );
    expect(md, contains('# The Pack'));
    expect(md, contains('Body text.'));
    expect(md, contains('![A](https://cdn.example.com/a.png)'));
    expect(md, contains('[Original](https://wiki.example.com/wiki/Pack)'));
    expect(md, isNot(contains('secret')));
  });
}
