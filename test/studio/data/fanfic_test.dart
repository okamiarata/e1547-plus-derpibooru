import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fanfics phase 1: Fimfiction import by URL/ID via API v1.
/// Pure parsing + repository tests on an in-memory database —
/// the payload below mirrors the live API v1 shape verified
/// 2026-12-07 (story 289663); no network here.
Map<String, dynamic> _payload({int chapters = 1, String rating = 'Everyone'}) {
  return {
    'story': {
      'id': 289663,
      'title': 'Summer Island',
      'url': 'https://www.fimfiction.net/story/289663/summer-island',
      'short_description': 'Sweetie Belle does not believe in seaponies.',
      'description':
          'She [i]not[/i] believe. [url=https://example.com]Link[/url]',
      'date_modified': 1442458201,
      'image': 'https://cdn-img.fimfiction.net/story/x-medium',
      'full_image': 'https://cdn-img.fimfiction.net/story/x-full',
      'words': 10825,
      'chapter_count': chapters,
      'author': {'id': 132930, 'name': 'Bachiavellian'},
      'status': 'Complete',
      'content_rating_text': rating,
      'content_rating': rating == 'Mature' ? 2 : 0,
      'chapters': [
        for (int i = 1; i <= chapters; i++)
          {
            'id': 837076 + i,
            'title': 'Chapter $i',
            'words': 1000 * i,
            'link':
                'https://www.fimfiction.net/story/289663/$i/summer-island/chapter-$i',
            'date_modified': 1442851002,
          },
      ],
    },
  };
}

void main() {
  group('parseFimfictionStoryId', () {
    test('bare id and story/chapter/download URLs', () {
      expect(parseFimfictionStoryId('289663'), 289663);
      expect(
        parseFimfictionStoryId(
          'https://www.fimfiction.net/story/289663/summer-island',
        ),
        289663,
      );
      expect(
        parseFimfictionStoryId(
          'https://www.fimfiction.net/story/289663/1/summer-island/summer-island',
        ),
        289663,
      );
      expect(
        parseFimfictionStoryId(
          'https://www.fimfiction.net/story/download/289663/html',
        ),
        289663,
      );
    });

    test('rejects other hosts, search and free text', () {
      expect(parseFimfictionStoryId(''), isNull);
      expect(parseFimfictionStoryId('summer island'), isNull);
      expect(
        parseFimfictionStoryId('https://www.wattpad.com/story/289663'),
        isNull,
      );
      expect(
        parseFimfictionStoryId(
          'https://www.fimfiction.net/search/?search=twilight',
        ),
        isNull,
      );
      expect(isFanficUrl('https://www.fimfiction.net/story/289663/x'), isTrue);
      expect(isFanficUrl('https://example.com/story/289663'), isFalse);
    });
  });

  group('parseFimfictionStoryJson', () {
    test('maps metadata, author, rating and chapters', () {
      final FanficStory fanfic = parseFimfictionStoryJson(
        _payload(chapters: 2),
      );
      expect(fanfic.externalId, '289663');
      expect(fanfic.title, 'Summer Island');
      expect(fanfic.author, 'Bachiavellian');
      expect(fanfic.authorUrl, 'https://www.fimfiction.net/user/132930');
      expect(fanfic.source, fimfictionSource);
      expect(
        fanfic.sourceUrl,
        'https://www.fimfiction.net/story/289663/summer-island',
      );
      expect(fanfic.rating, 'Everyone');
      expect(fanfic.finished, isTrue);
      expect(fanfic.nsfw, isFalse);
      expect(fanfic.wordCount, 10825);
      expect(fanfic.coverUrl, endsWith('-full'));
      expect(fanfic.description, 'She not believe. Link');
      expect(fanfic.chapters, hasLength(2));
      expect(fanfic.chapters.first.externalId, '837077');
      expect(fanfic.chapters.first.words, 1000);
    });

    test('mature imports as nsfw', () {
      final FanficStory fanfic = parseFimfictionStoryJson(
        _payload(rating: 'Mature'),
      );
      expect(fanfic.rating, 'Mature');
      expect(fanfic.nsfw, isTrue);
      expect(storyFromFanfic(fanfic).nsfw, isTrue);
    });

    test('error body (HTTP 200) throws', () {
      expect(
        () => parseFimfictionStoryJson({'error': 'Invalid story id'}),
        throwsA(isA<FanficException>()),
      );
      expect(
        () => parseFimfictionStoryJson({}),
        throwsA(isA<FanficException>()),
      );
    });
  });

  test('stripBbCode keeps link text, drops tags', () {
    expect(
      stripBbCode('[b]Bold[/b] [url=https://x.example]there[/url]'),
      'Bold there',
    );
  });

  test('chapter blocks are honest metadata plus the read link', () {
    final FanficStory fanfic = parseFimfictionStoryJson(_payload());
    final List<JournalBlock> blocks = fanficChapterBlocks(
      fanfic.chapters.single,
    );
    final String text = blocks.map((block) => block.text).join('\n');
    expect(text, contains('metadata only'));
    expect(text, contains('1000 words'));
    expect(
      blocks.any(
        (block) =>
            block.type == JournalBlockType.link &&
            block.data['url'] == fanfic.chapters.single.link,
      ),
      isTrue,
    );
  });

  group('import/update in the repository (schema v26)', () {
    late AppDatabase sqlite;
    late CharacterRepository repository;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = CharacterRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('schemaVersion is 27 and import stores every field', () async {
      expect(sqlite.schemaVersion, 27);
      final FanficStory fanfic = parseFimfictionStoryJson(
        _payload(chapters: 2),
      );
      final FanficImportResult result = await importFanfic(repository, fanfic);
      expect(result.alreadyImported, isFalse);
      expect(result.addedChapters, 2);

      final CharacterStory? story = await repository.getStory(result.storyId);
      expect(story, isNotNull);
      expect(story!.kind, CharacterStoryKind.fanfic);
      expect(story.author, 'Bachiavellian');
      expect(story.authorUrl, 'https://www.fimfiction.net/user/132930');
      expect(story.source, fimfictionSource);
      expect(
        story.sourceUrl,
        'https://www.fimfiction.net/story/289663/summer-island',
      );
      expect(story.externalId, '289663');
      expect(story.rating, 'Everyone');
      expect(story.wordCount, 10825);
      expect(story.isImportedFanfic, isTrue);
      expect(story.cover?.value, endsWith('-full'));

      final List<CharacterChapter> chapters = await repository.chaptersForStory(
        result.storyId,
      );
      expect(chapters.map((c) => c.title), ['Chapter 1', 'Chapter 2']);
      expect(chapters.map((c) => c.externalId), ['837077', '837078']);
      expect(
        chapters.first.sourceUrl,
        'https://www.fimfiction.net/story/289663/1/summer-island/chapter-1',
      );
    });

    test('re-import dedupes; update inserts only new chapters', () async {
      final FanficImportResult first = await importFanfic(
        repository,
        parseFimfictionStoryJson(_payload(chapters: 2)),
      );
      final FanficImportResult again = await importFanfic(
        repository,
        parseFimfictionStoryJson(_payload(chapters: 2)),
      );
      expect(again.storyId, first.storyId);
      expect(again.alreadyImported, isTrue);
      expect(again.addedChapters, 0);
      expect(await repository.allStories(), hasLength(1));

      final FanficImportResult updated = await importFanfic(
        repository,
        parseFimfictionStoryJson(_payload(chapters: 3)),
      );
      expect(updated.storyId, first.storyId);
      expect(updated.addedChapters, 1);
      final List<CharacterChapter> chapters = await repository.chaptersForStory(
        first.storyId,
      );
      expect(chapters.map((c) => c.title), [
        'Chapter 1',
        'Chapter 2',
        'Chapter 3',
      ]);
    });

    test('findStoryByExternal misses cleanly', () async {
      expect(
        await repository.findStoryByExternal(fimfictionSource, '999'),
        isNull,
      );
    });
  });
}
