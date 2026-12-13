import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fanfic import: Fimfiction/DeviantArt/SoFurry parsing,
/// tags, chapter text and repository refresh. Pure tests on
/// an in-memory database; no network here.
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

  group('source correctness (Okami 2026-12-07)', () {
    test('DeviantArt oEmbed keeps source, tags and adult NSFW', () {
      final FanficStory fanfic = deviantArtFanficFromOEmbed({
        'title': 'A Tale',
        'author_name': 'someone',
        'author_url': 'https://www.deviantart.com/someone',
        'safety': 'adult',
        'tags': 'wolf, slice of life',
      }, url: 'https://www.deviantart.com/someone/art/A-Tale-123456');
      expect(fanfic.source, deviantArtSource);
      expect(fanfic.externalId, '123456');
      expect(fanfic.nsfw, isTrue);
      expect(fanfic.tags, ['wolf', 'slice_of_life']);
      expect(storyFromFanfic(fanfic).tags, ['wolf', 'slice_of_life']);
      final String text = fanficChapterBlocks(
        fanfic.chapters.single,
        source: fanfic.source,
      ).map((block) => block.text).join('\n');
      expect(text, contains('DeviantArt'));
      expect(text, isNot(contains('Fimfiction')));
    });

    test('DeviantArt page HTML body extracts, metadata does not', () {
      final String body = List.filled(
        12,
        'The chapter body sentence keeps going here.',
      ).join(' ');
      final blocks = deviantArtLiteratureBlocksFromHtml(
        '<html><body><div class="legacy-journal"><p>$body</p>'
        '<p>Second paragraph of the chapter.</p></div></body></html>',
      );
      expect(blocks.map((b) => b.text).join('\n'), contains(body));
      expect(
        deviantArtLiteratureBlocksFromHtml(
          '<html><head><meta name="description" content="Short">'
          '</head><body>Join DeviantArt to Continue</body></html>',
        ),
        isEmpty,
      );
    });

    test('DeviantArt text_content tiptap body extracts', () {
      final String sentence = List.filled(
        12,
        'The guard at the gate had asked the same question.',
      ).join(' ');
      final String markup = jsonEncode({
        'type': 'doc',
        'content': [
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': sentence},
            ],
          },
          {
            'type': 'paragraph',
            'content': [
              {'type': 'text', 'text': 'Second paragraph here.'},
            ],
          },
        ],
      });
      final blocks = deviantArtLiteratureBlocksFromPayload({
        'text_content': {
          'excerpt': 'Short excerpt only.',
          'body': {'type': 'tiptap', 'features': markup},
        },
      });
      final String text = blocks.map((b) => b.text).join('\n');
      expect(text, contains(sentence));
      expect(text, contains('Second paragraph here.'));
      expect(text, isNot(contains('Short excerpt')));
      // Same body inside page INITIAL_STATE markup.
      final String state = jsonEncode({
        'deviation': {
          'textContent': {
            'html': {'markup': markup, 'type': 'tiptap'},
          },
        },
      });
      final htmlBlocks = deviantArtLiteratureBlocksFromHtml(
        '<html><body><script>window.__INITIAL_STATE__ = '
        'JSON.parse(${jsonEncode(state)});</script></body></html>',
      );
      expect(
        htmlBlocks.map((b) => b.text).join('\n'),
        contains('Second paragraph here.'),
      );
      // Already-decoded editor document (Map, not a JSON
      // string) under textContent.body.features.
      final decodedBlocks = deviantArtLiteratureBlocksFromPayload({
        'textContent': {
          'excerpt': 'Short excerpt only.',
          'body': {'type': 'tiptap', 'features': jsonDecode(markup)},
        },
      });
      expect(
        decodedBlocks.map((b) => b.text).join('\n'),
        contains('Second paragraph here.'),
      );
      // Current tiptap markup wraps the doc in
      // {"version":1,"document":{...}} (Something-Marshmallow
      // stayed metadata-only with only the bare-doc shape).
      final String wrappedMarkup = jsonEncode({
        'version': 1,
        'document': jsonDecode(markup),
      });
      final wrappedBlocks = deviantArtLiteratureBlocksFromPayload({
        'text_content': {
          'excerpt': 'Short excerpt only.',
          'body': {'type': 'tiptap', 'features': wrappedMarkup},
        },
      });
      expect(
        wrappedBlocks.map((b) => b.text).join('\n'),
        contains('Second paragraph here.'),
      );
      // Bare text_content string body.
      final bareBlocks = deviantArtLiteratureBlocksFromPayload({
        'text_content': '<p>$sentence</p><p>Second paragraph here.</p>',
      });
      expect(
        bareBlocks.map((b) => b.text).join('\n'),
        contains('Second paragraph here.'),
      );
      // Direct-assignment initial state ending in `};`.
      final directBlocks = deviantArtLiteratureBlocksFromHtml(
        '<html><body><script>window.__INITIAL_STATE__ = '
        '$state;</script></body></html>',
      );
      expect(
        directBlocks.map((b) => b.text).join('\n'),
        contains('Second paragraph here.'),
      );
      // Real page shape (HAR 2026-12-10): an i18n JSON.parse
      // comes first, the useful state is a JS string with
      // invalid-JSON escapes, and the body lives under
      // entities.deviation.<id>.textContent.html.markup while
      // comments/description carry decoy text.
      final String pageState = jsonEncode({
        '@@entities': {
          'deviation': {
            '1410480987': {
              'descriptionText': {'html': '<p>Decoy description.</p>'},
              'note': "Second's note",
              'textContent': {
                'html': {'markup': markup, 'type': 'tiptap'},
              },
            },
          },
          'comment': {
            '1': {'body': '<p>Decoy comment body that is long enough.</p>'},
          },
        },
      });
      final pageBlocks = deviantArtLiteratureBlocksFromHtml(
        '<html><body>'
        '<script>window.__I18N__ = JSON.parse("{\"a\":1}");</script>'
        '<script>window.__INITIAL_STATE__ = '
        'JSON.parse(${jsonEncode(pageState).replaceAll("Second's note", r"Second\'s note")});</script>'
        '</body></html>',
      );
      final String pageText = pageBlocks.map((b) => b.text).join('\n');
      expect(pageText, contains(sentence));
      expect(pageText, contains('Second paragraph here.'));
      expect(pageText, isNot(contains('Decoy')));
    });

    test('SoFurry Writing payload imports text, tags, Adult', () {
      final FanficStory fanfic = soFurryFanficFromSubmission({
        'id': 'm8DxgbYm',
        'title': 'Night Tale',
        'description': '<p>A synopsis.</p>',
        'rating': 20,
        'author': {'handle': 'someone', 'username': 'Some One'},
        'tags': ['wolf', 'slice of life'],
        'content': [
          {
            'title': 'Chapter One',
            'text': 'First paragraph.\n\nSecond paragraph.',
            'meta': {'wordCount': 4},
          },
        ],
      }, submissionId: 'm8DxgbYm');
      expect(fanfic.source, soFurrySource);
      expect(fanfic.rating, 'Adult');
      expect(fanfic.nsfw, isTrue);
      expect(fanfic.tags, ['wolf', 'slice_of_life']);
      expect(fanfic.hasChapterText, isTrue);
      expect(
        fanfic.chapters.single.blocks.map((b) => b.text).join('\n'),
        contains('First paragraph.'),
      );
      expect(
        parseSoFurrySubmissionId('https://sofurry.com/s/m8DxgbYm'),
        'm8DxgbYm',
      );
      expect(isFanficImportInput('https://sofurry.com/s/m8DxgbYm'), isTrue);
    });

    test('Gallery writing identity is the exact import identity', () {
      final GalleryWritingImportIdentity? deviantArt =
          galleryWritingImportIdentityForUrl(
            'https://www.deviantart.com/ZarielAi/art/'
            'Nymoras-Club-Prologue-1405462866?foo=bar',
          );
      expect(deviantArt?.source, deviantArtSource);
      expect(deviantArt?.externalId, '1405462866');
      expect(
        deviantArt?.sourceUrl,
        'https://www.deviantart.com/ZarielAi/art/'
        'Nymoras-Club-Prologue-1405462866',
      );
      final GalleryWritingImportIdentity? journal =
          galleryWritingImportIdentityForUrl(
            'https://www.deviantart.com/someone/journal/Entry-43',
          );
      expect(journal?.source, deviantArtSource);
      expect(journal?.externalId, '43');
      final GalleryWritingImportIdentity? soFurry =
          galleryWritingImportIdentityForUrl('https://sofurry.com/s/m8DxgbYm');
      expect(soFurry?.source, soFurrySource);
      expect(soFurry?.externalId, 'm8DxgbYm');
      final GalleryWritingImportIdentity? furAffinity =
          galleryWritingImportIdentityForUrl(
            'https://www.furaffinity.net/view/49338772/',
          );
      expect(furAffinity?.source, furAffinitySource);
      expect(furAffinity?.externalId, '49338772');
      final GalleryWritingImportIdentity? pixiv =
          galleryWritingImportIdentityForUrl(
            'https://www.pixiv.net/novel/show.php?id=26849016',
          );
      expect(pixiv?.source, pixivSource);
      expect(pixiv?.externalId, '26849016');
      expect(
        pixiv?.sourceUrl,
        'https://www.pixiv.net/novel/show.php?id=26849016',
      );
      expect(
        isFanficImportInput('https://www.pixiv.net/novel/show.php?id=26849016'),
        isTrue,
      );
      expect(
        galleryWritingImportIdentityForUrl('https://example.com/art/x-1'),
        isNull,
      );
    });

    test('Fimfiction HTML yields tags and chapter text', () {
      const String storyHtml =
          '<div class="story-tags"><ul> '
          '<li><a href="/tag/slice-of-life">Slice of Life</a></li> '
          '<li><a href="/tag/spike">Spike</a></li>'
          ' </ul></div>';
      expect(fimfictionTagsFromHtml(storyHtml), ['slice_of_life', 'spike']);
      const String chapterHtml =
          '<html><body><nav>menu</nav> '
          '<div class="chapter-body"><p>It was a quiet night in '
          'Ponyville, and everypony was asleep except one.</p>'
          ' <p>Second paragraph here.</p></div></body></html>';
      final List<JournalBlock> blocks = fimfictionChapterBlocksFromHtml(
        chapterHtml,
      );
      expect(blocks.map((b) => b.text).join('\n'), contains('quiet night'));
      expect(
        fimfictionChapterBlocksFromHtml('<title>Just a moment...</title>'),
        isEmpty,
      );
    });

    test('search parsers keep source and text-only DA items', () {
      final List<FanficSearchResult> fim = fimfictionSearchResultsFromHtml(
        '<a href="/story/42/dragon-pal">Dragon Pal</a>',
      );
      expect(fim.single.source, fimfictionSource);
      expect(fim.single.title, 'Dragon Pal');
      const String rss =
          '<rss><channel> '
          '<item><title>Text Tale</title>'
          '<link>https://www.deviantart.com/someone/art/Text-Tale-99</link>'
          '<description>Hi</description>'
          '<media:category>literature/fan-fiction</media:category>'
          '<media:rating>nonadult</media:rating></item> '
          '<item><title>Journal Tale</title>'
          '<link>https://www.deviantart.com/someone/journal/Journal-Tale-101</link>'
          '<description>Dear diary</description>'
          '<media:rating>nonadult</media:rating></item> '
          '<item><title>Picture</title>'
          '<link>https://www.deviantart.com/someone/art/Pic-100</link> '
          '<media:content url="https://example.com/x.jpg"/></item> '
          '</channel></rss>';
      final List<FanficSearchResult> da = deviantArtSearchResultsFromRss(rss);
      expect(da, hasLength(2));
      expect(da.first.source, deviantArtSource);
      expect(da.map((r) => r.externalId), ['99', '101']);
      expect(da.last.url, contains('/journal/'));
      expect(deviantArtLiteratureQuery('journal marshmallow'), 'marshmallow');
      final List<FanficSearchResult> api = deviantArtSearchResultsFromApi([
        {
          'url': 'https://www.deviantart.com/someone/journal/Journal-Tale-101',
          'title': 'Journal Tale',
          'category_path': 'journals/personal',
          'author': {'username': 'someone'},
        },
        {
          'url': 'https://www.deviantart.com/someone/art/Pic-100',
          'title': 'Picture',
          'category_path': 'digitalart/paintings',
          'author': {'username': 'someone'},
        },
      ]);
      expect(api.single.externalId, '101');
      expect(api.single.url, contains('/journal/'));
    });
  });

  group('import/update in the repository (schema v26)', () {
    late AppDatabase sqlite;
    late CharacterRepository repository;

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = CharacterRepository(database: sqlite);
    });

    tearDown(() => sqlite.close());

    test('schemaVersion is current and import stores every field', () async {
      expect(sqlite.schemaVersion, 51);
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

    test('update refreshes placeholders, keeps edited chapters', () async {
      const FanficStory placeholder = FanficStory(
        externalId: '99',
        title: 'Text Tale',
        source: deviantArtSource,
        sourceUrl: 'https://www.deviantart.com/someone/art/Text-Tale-99',
        rating: 'adult',
        tags: ['wolf'],
        chapters: [
          FanficChapterMeta(
            externalId: '99',
            title: 'Text Tale',
            link: 'https://www.deviantart.com/someone/art/Text-Tale-99',
          ),
        ],
      );
      final FanficImportResult first = await importFanfic(
        repository,
        placeholder,
      );
      final FanficStory withText = placeholder.copyWith(
        chapters: [
          placeholder.chapters.single.copyWith(
            blocks: [JournalBlock.text('The real chapter text.')],
          ),
        ],
      );
      final FanficImportResult second = await importFanfic(
        repository,
        withText,
      );
      expect(second.refreshedChapters, 1);
      List<CharacterChapter> chapters = await repository.chaptersForStory(
        first.storyId,
      );
      expect(chapters.single.blocksPlainText, 'The real chapter text.');
      final CharacterStory? story = await repository.getStory(first.storyId);
      expect(story!.source, deviantArtSource);
      expect(story.tags, contains('wolf'));
      expect(story.tags, isNot(contains(fimfictionSource)));
      expect(story.nsfw, isTrue);

      await repository.updateChapter(
        chapters.single.copyWith(
          body: '',
          blocks: [JournalBlock.text('My own edit.')],
        ),
      );
      final FanficImportResult third = await importFanfic(repository, withText);
      expect(third.refreshedChapters, 0);
      chapters = await repository.chaptersForStory(first.storyId);
      expect(chapters.single.blocksPlainText, 'My own edit.');
    });

    test('MLP Fictions index search filters title and author', () {
      const String html = '''
<a href="/story/123/symbiose"><img src="/img/stories/covers/150-story-Symbiose.png"/> Symbiose Par QuietOne 5 567 mots Ro Sl NS No On Symbiose</a>
<a href="/story/124/burn">Burn Par Illheart 1 115 mots On Tr Ro Burn</a>''';
      final List<FanficSearchResult> byTitle = mlpFictionsSearchResultsFromHtml(
        html,
        'symbiose',
      );
      expect(byTitle.single.title, 'Symbiose');
      expect(byTitle.single.author, 'QuietOne');
      expect(byTitle.single.nsfw, isTrue);
      expect(byTitle.single.coverUrl, contains('150-story-Symbiose.png'));
      expect(
        mlpFictionsSearchResultsFromHtml(html, 'illheart').single.title,
        'Burn',
      );
    });

    test('MLP Fictions and FSE links parse and import metadata', () {
      expect(
        parseMlpFictionsStoryUrl(
          'https://mlpfictions.com/story/1734/le-diademe-noir.html',
        ),
        'https://mlpfictions.com/story/1734/le-diademe-noir.html',
      );
      expect(
        parseFurrySearchEngineStoryId(
          'https://fse.anthro.fr/stories/1422708-nigel',
        ),
        '1422708',
      );
      final FanficStory mlp = mlpFictionsStoryFromHtml(
        '<html><head><title>Le Diadème Noir - MLPFictions</title></head>'
        '<body><h1>Le Diadème Noir</h1>'
        '<p>Une fiction écrite par <a href="/user/1/edward.html">EdwardHyde</a></p>'
        '<p>Shadow est enfin libre de sa prison de mille ans et voyage.</p>'
        '<p>NSFW One-shot. La fiction possède 2 412 mots. '
        "L'histoire est toujours en cours d'écriture.</p>"
        '<a href="/chapter/4395.html">2 412 mots · 10 lectures — Chapitre 1 · 06 septembre 2016</a>'
        '<a href="/story/epub/le-diademe-noir.epub">epub</a>'
        '</body></html>',
        url: 'https://mlpfictions.com/story/1734/le-diademe-noir.html',
      );
      expect(mlp.source, mlpFictionsSource);
      expect(mlp.author, 'EdwardHyde');
      expect(mlp.nsfw, isTrue);
      expect(mlp.wordCount, 2412);
      expect(mlp.chapters.single.title, 'Chapitre 1');
      expect(mlp.contentNote, contains('Download EPUB'));
      final List<FanficSearchResult> fse = furrySearchEngineResultsFromHtml(
        '<a href="/stories/1422708-nigel">Nigel</a>',
      );
      expect(fse.single.externalId, '1422708');
      expect(fse.single.source, furrySearchEngineSource);
    });

    test('FurAffinity story link, page, search and docx text parse', () {
      expect(
        parseFurAffinitySubmissionId(
          'https://www.furaffinity.net/view/65390484/',
        ),
        '65390484',
      );
      final parsed = furAffinityStoryFromHtml(
        '<html><head><title>Tail Tale by Fox -- Fur Affinity</title></head>'
        '<body><div class="submission-description-artist">'
        '<a href="/user/fox/">Fox</a></div>'
        '<div class="submission-title"><h2>Tail Tale</h2></div>'
        '<div class="submission-description-text">A short tale.</div>'
        '<div class="submission-page-stats">'
        '<div class="c-contentRating">Adult</div></div>'
        '<a href="//d.furaffinity.net/download/art/fox/stories/1/tale.docx">Download</a>'
        '</body></html>',
        id: '65390484',
      );
      expect(parsed.story.source, furAffinitySource);
      expect(parsed.story.author, 'fox');
      expect(parsed.story.nsfw, isTrue);
      expect(parsed.downloadUrl, endsWith('tale.docx'));
      final List<FanficSearchResult> results = furAffinitySearchResultsFromHtml(
        '<figure id="sid-42" class="r-adult"><figcaption>'
        '<p><a href="/view/42/">Tail Tale</a></p>'
        '<p><a href="/user/fox/">Fox</a></p></figcaption></figure>',
      );
      expect(results.single.source, furAffinitySource);
      expect(results.single.nsfw, isTrue);
      final Archive archive = Archive()
        ..addFile(
          ArchiveFile.string(
            'word/document.xml',
            '<w:document><w:p><w:r><w:t>Once &amp; again.</w:t></w:r></w:p>'
                '<w:p><w:r><w:t>The end.</w:t></w:r></w:p></w:document>',
          ),
        );
      final List<int> docx = ZipEncoder().encode(archive);
      final blocks = furAffinityDownloadBlocks(
        docx,
        'https://d.furaffinity.net/download/tale.docx',
      );
      expect(blocks.map((block) => block.text), ['Once & again.', 'The end.']);
      expect(utf8.decode(docx.sublist(0, 2)), 'PK');
    });

    test('WildDream article link, page and results parse', () {
      expect(
        parseWildDreamArticleId('https://www.wilddream.net/journal/view/123'),
        '123',
      );
      final FanficStory story = wildDreamArticleFromHtml(
        '<html><head><title>Tail Tale - WildDream</title></head><body>'
        '<h1>Tail Tale</h1><a href="/user/fox">fox</a>'
        '<p>Once upon a time there was a very long tail indeed.</p>'
        '<p>And everyone lived happily ever after that day.</p>'
        '</body></html>',
        id: '123',
      );
      expect(story.source, wildDreamSource);
      expect(story.author, 'fox');
      expect(story.chapters.single.blocks, hasLength(2));
      final List<FanficSearchResult> results = wildDreamArticleResultsFromHtml(
        '<a href="/journal/view/123">Tail Tale</a>',
      );
      expect(results.single.source, wildDreamSource);
    });

    test('Wattpad story link and JSON parse (link only)', () {
      expect(
        parseWattpadStoryId(
          'https://www.wattpad.com/story/238173571-became-a-furry',
        ),
        '238173571',
      );
      expect(
        parseWattpadStoryId('https://www.wattpad.com/942191589-chapter'),
        'part:942191589',
      );
      final FanficStory story = wattpadStoryFromJson({
        'id': 238173571,
        'title': 'Became a Furry',
        'description': 'A tale.',
        'user': {'name': 'sanariasepher17'},
        'cover': 'https://example.com/cover.jpg',
        'tags': ['furry', 'anthro'],
        'completed': true,
        'mature': false,
        'length': 434710,
        'url': 'https://www.wattpad.com/story/238173571-became-a-furry',
        'parts': [
          {
            'id': 942191589,
            'title': 'Word from author',
            'url': 'https://www.wattpad.com/942191589-x',
            'length': 100,
          },
        ],
      });
      expect(story.source, wattpadSource);
      expect(story.finished, isTrue);
      expect(story.chapters.single.externalId, '942191589');
    });

    test('FanFiction.net mobile link and page parse (§215)', () {
      expect(
        parseFanFictionNetStoryId(
          'https://m.fanfiction.net/s/1234567/2/Some-Story',
        ),
        '1234567',
      );
      expect(
        parseFanFictionNetStoryId('https://www.fanfiction.net/s/1234567/'),
        '1234567',
      );
      expect(
        parseFanFictionNetStoryId('https://fanfiction.net.evil.example/s/1/'),
        isNull,
      );
      expect(
        isFanficImportInput('https://m.fanfiction.net/s/1234567/1/'),
        isTrue,
      );
      const String html =
          '<html><head><title>Some Story, a Harry Potter fanfic '
          '| FanFiction</title>'
          '<meta property="og:description" '
          'content="A summary here. Rated: Fiction M"></head><body>'
          '<div id="pre_story_links"><a href="/book/">Books</a> '
          '<a href="/book/Harry-Potter/">Harry Potter</a></div>'
          '<div id="profile_top"><img src="//ff77.b-cdn.net/image/1/75/">'
          '<b class="xcontrast_txt">Some Story</b> '
          'By: <a href="/u/4242/SomeAuthor">SomeAuthor</a>'
          '<div class="xcontrast_txt">A summary here.</div>'
          '<span class="xcontrast_txt">Rated: Fiction M - English - '
          'Romance/Drama - [Harry P., Hermione G.] - Chapters: 2 - '
          'Words: 3,456 - Reviews: 7 - Published: 1/2/2020 - '
          'Status: Complete - id: 1234567</span></div>'
          '<select id="chap_select"><option value="1">1. Beginning</option>'
          '<option value="2">2. The End</option></select>'
          '<div id="storytext"><p>Chapter one text.</p>'
          '<p>Second paragraph.</p></div>'
          '</body></html>';
      final FanficStory story = fanFictionNetStoryFromHtml(html, id: '1234567');
      expect(story.source, fanFictionNetSource);
      expect(fanficSourceLabel(story.source), 'FanFiction.net');
      expect(story.title, 'Some Story');
      expect(story.author, 'SomeAuthor');
      expect(story.authorUrl, 'https://www.fanfiction.net/u/4242/SomeAuthor');
      expect(story.rating, 'Mature');
      expect(story.nsfw, isTrue);
      expect(story.finished, isTrue);
      expect(story.wordCount, 3456);
      expect(story.synopsis, contains('A summary here.'));
      expect(story.tags, containsAll(['harry_potter', 'romance', 'drama']));
      expect(story.chapters.map((chapter) => chapter.title), [
        'Beginning',
        'The End',
      ]);
      expect(story.chapters.first.hasText, isTrue);
      expect(
        story.chapters.first.blocks.map((b) => b.text).join('\n'),
        contains('Chapter one text.'),
      );
      expect(story.chapters.last.hasText, isFalse);
      expect(fanFictionNetChapterBlocksFromHtml('Just a moment...'), isEmpty);
    });

    test('AO3 work link, page and search parse (§216)', () {
      expect(
        parseAo3WorkId('https://archiveofourown.org/works/12345678'),
        '12345678',
      );
      expect(
        parseAo3WorkId(
          'https://archiveofourown.org/works/12345678/chapters/87654321',
        ),
        '12345678',
      );
      expect(
        parseAo3WorkId('https://archiveofourown.org.evil.example/works/1'),
        isNull,
      );
      expect(
        isFanficImportInput('https://archiveofourown.org/works/12345678'),
        isTrue,
      );
      const String html =
          '<html><body>'
          '<h2 class="title heading">Some Work</h2>'
          '<h3 class="byline heading">'
          '<a rel="author" href="/users/SomeAuthor/pseuds/SomeAuthor">'
          'SomeAuthor</a></h3>'
          '<dl class="work meta group">'
          '<dd class="rating tags"><ul class="commas">'
          '<li><a class="tag" href="/tags/Mature">Mature</a></li></ul></dd>'
          '<dd class="warning tags"><ul class="commas">'
          '<li><a class="tag">No Archive Warnings Apply</a></li></ul></dd>'
          '<dd class="fandom tags"><ul class="commas">'
          '<li><a class="tag">Harry Potter - J. K. Rowling</a></li></ul></dd>'
          '<dd class="character tags"><ul class="commas">'
          '<li><a class="tag">Harry Potter</a></li></ul></dd>'
          '<dd class="freeform tags"><ul class="commas">'
          '<li><a class="tag">Fluff</a></li></ul></dd>'
          '<dd class="language">English</dd>'
          '<dd class="stats"><dl class="stats">'
          '<dt class="words">Words:</dt><dd class="words">3,456</dd>'
          '<dt class="chapters">Chapters:</dt>'
          '<dd class="chapters">2/2</dd></dl></dd></dl>'
          '<div class="summary module"><h3>Summary:</h3>'
          '<blockquote class="userstuff"><p>A summary here.</p>'
          '</blockquote></div>'
          '<div id="chapters">'
          '<div class="chapter" id="chapter-1">'
          '<h3 class="title"><a href="/works/12345678/chapters/111">'
          'Chapter 1: Beginning</a></h3>'
          '<div class="userstuff module" role="article">'
          '<p>Chapter one text.</p></div></div>'
          '<div class="chapter" id="chapter-2">'
          '<h3 class="title"><a href="/works/12345678/chapters/222">'
          'Chapter 2</a></h3>'
          '<div class="userstuff module" role="article">'
          '<p>Chapter two text.</p></div></div>'
          '</div></body></html>';
      final FanficStory story = ao3StoryFromHtml(html, id: '12345678');
      expect(story.source, ao3Source);
      expect(fanficSourceLabel(story.source), 'Archive of Our Own');
      expect(story.title, 'Some Work');
      expect(story.author, 'SomeAuthor');
      expect(
        story.authorUrl,
        'https://archiveofourown.org/users/SomeAuthor/pseuds/SomeAuthor',
      );
      expect(story.rating, 'Mature');
      expect(story.nsfw, isTrue);
      expect(story.finished, isTrue);
      expect(story.wordCount, 3456);
      expect(story.synopsis, contains('A summary here.'));
      expect(story.tags, containsAll(['fluff', 'harry_potter', 'english']));
      expect(story.chapters.map((chapter) => chapter.title), [
        'Beginning',
        'Chapter 2',
      ]);
      expect(story.chapters.map((chapter) => chapter.externalId), [
        '12345678#111',
        '12345678#222',
      ]);
      expect(story.chapters.first.hasText, isTrue);
      expect(
        story.chapters.last.blocks.map((b) => b.text).join('\n'),
        contains('Chapter two text.'),
      );

      const String searchHtml =
          '<html><body><h3 class="heading">1 - 2 of 2 Works in '
          'Harry Potter</h3><ol class="work index group">'
          '<li id="work_12345678" class="work blurb group">'
          '<div class="header module"><h4 class="heading">'
          '<a href="/works/12345678">Some Work</a> by '
          '<a rel="author" href="/users/SomeAuthor">SomeAuthor</a></h4>'
          '<span class="rating-mature rating" title="Mature"></span></div>'
          '<ul class="tags commas">'
          '<li class="warnings"><a class="tag">Underage</a></li>'
          '<li class="freeforms"><a class="tag">Fluff</a></li></ul>'
          '<blockquote class="userstuff summary"><p>Summary.</p>'
          '</blockquote>'
          '<dl class="stats"><dd class="words">3,456</dd>'
          '<dd class="chapters"><a href="/works/12345678/chapters/111">2</a>'
          '/2</dd></dl></li>'
          '<li id="work_999" class="work blurb group">'
          '<h4 class="heading"><a href="/works/999">Safe Work</a> by '
          '<a rel="author" href="/users/Other">Other</a></h4>'
          '<span class="rating-general-audience rating" '
          'title="General Audiences"></span>'
          '<ul class="tags commas">'
          '<li class="freeforms"><a class="tag">Fluff</a></li></ul>'
          '<dl class="stats"><dd class="words">100</dd>'
          '<dd class="chapters">1/1</dd></dl></li>'
          '</ol></body></html>';
      expect(ao3SearchPageLooksValid(searchHtml), isTrue);
      expect(ao3SearchPageLooksValid('Just a moment...'), isFalse);
      expect(ao3SearchHasNextPage(searchHtml), isFalse);
      final List<FanficSearchResult> results = ao3SearchResultsFromHtml(
        searchHtml,
      );
      expect(results, hasLength(2));
      expect(results.first.source, ao3Source);
      expect(results.first.url, 'https://archiveofourown.org/works/12345678');
      expect(results.first.nsfw, isTrue);
      expect(results.first.status, 'Complete');
      // The Underage archive warning never surfaces (§85);
      // the safe work stays.
      expect(fanficResultIsProhibited(results.first), isTrue);
      expect(fanficResultIsProhibited(results.last), isFalse);
      expect(results.last.rating, 'Everyone');
    });

    test('AO3 one-shot text, interstitial and download (§295)', () {
      // Real one-shot shape: one chapter wrapper, landmark
      // heading inside the prose, summary userstuff outside
      // #chapters that must not become the chapter.
      const String oneShot =
          '<html><body>'
          '<h2 class="title heading">Nick and Judy\'s Movie Night</h2>'
          '<h3 class="byline heading"><a rel="author" '
          'href="/users/SomeAuthor">SomeAuthor</a></h3>'
          '<dl class="work meta group">'
          '<dd class="rating tags"><ul><li><a class="tag">Mature</a>'
          '</li></ul></dd>'
          '<dd class="stats"><dl class="stats">'
          '<dt>Words:</dt><dd>1,234</dd>'
          '<dt>Chapters:</dt><dd>1/1</dd></dl></dd></dl>'
          '<div class="summary module"><blockquote class="userstuff">'
          '<p>Summary only.</p></blockquote></div>'
          '<ul><li><a href="/downloads/777/Nick.html?updated_at=1">'
          'HTML</a></li></ul>'
          '<div id="chapters" role="article">'
          '<div class="chapter" id="chapter-1">'
          '<div class="userstuff module" role="article">'
          '<h3 class="landmark heading" id="work">Chapter Text</h3>'
          '<p>The movie started.</p></div></div></div>'
          '</body></html>';
      final FanficStory story = ao3StoryFromHtml(oneShot, id: '777');
      expect(story.hasChapterText, isTrue);
      expect(story.chapters.single.title, "Nick and Judy's Movie Night");
      final String text = story.chapters.single.blocks
          .map((b) => b.text)
          .join('\n');
      expect(text, contains('The movie started.'));
      expect(text, isNot(contains('Chapter Text')));
      expect(text, isNot(contains('Summary only.')));
      expect(ao3HtmlHasChapterText(oneShot, id: '777'), isTrue);
      expect(
        ao3DownloadHtmlUrl(oneShot),
        'https://archiveofourown.org/downloads/777/Nick.html?updated_at=1',
      );
      // Adult interstitial: metadata, no prose — detected so
      // the fetch retries instead of importing metadata only.
      const String interstitial =
          '<html><body><h2 class="title heading">Nick</h2>'
          '<p>This work could have adult content.</p></body></html>';
      expect(ao3HtmlHasChapterText(interstitial, id: '777'), isFalse);
      expect(ao3DownloadHtmlUrl(interstitial), isNull);
      expect(
        ao3DownloadHtmlUrl(
          '<a href="https://evil.example/downloads/1/x.html">x</a>',
        ),
        isNull,
      );
      // Guest reads carry AO3's own view_adult cookie.
      expect(ao3GuestHeaders['Cookie'], 'view_adult=true');
    });

    test('Pixiv novel JSON imports series chapter text by page', () {
      final FanficStory story = pixivNovelFanficStory({
        'error': false,
        'body': {
          'id': '26849016',
          'title': 'Gold I Bring to Crown You Anew',
          'description': 'And thus arrived the first king.',
          'content':
              '[chapter:Arrival]\n"Wake up, lazybones."\n\n'
              'Mao opened her eyes.[newpage]Second page.',
          'coverUrl': 'https://i.pximg.net/novel-cover/cover.jpg',
          'userId': '777',
          'userName': 'Nara Moore',
          'xRestrict': 0,
          'wordCount': 968,
          'tags': {
            'tags': [
              {'tag': 'The Apothecary Diaries'},
            ],
          },
          'seriesNavData': {
            'seriesId': 12345,
            'title': 'Three Kings and a Princess',
            'order': 2,
          },
        },
      });
      expect(story.source, pixivSource);
      expect(story.externalId, '26849016');
      expect(story.author, 'Nara Moore');
      expect(story.authorUrl, 'https://www.pixiv.net/users/777');
      expect(story.wordCount, 968);
      expect(story.nsfw, isFalse);
      expect(story.chapters, hasLength(2));
      expect(story.chapters.first.title, 'Page 1');
      expect(
        story.chapters.first.blocks.map((b) => b.text).join('\n'),
        contains('Wake up, lazybones.'),
      );
      expect(
        story.chapters.last.blocks.map((b) => b.text).join('\n'),
        contains('Second page.'),
      );
      expect(parsePixivNovelId('https://www.pixiv.net/artworks/123'), isNull);
    });

    test('findStoryByExternal misses cleanly', () async {
      expect(
        await repository.findStoryByExternal(fimfictionSource, '999'),
        isNull,
      );
    });
  });
}
