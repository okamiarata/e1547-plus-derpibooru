import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CustomHostSource source(CustomHostSourceId id) =>
      customHostGallerySources.firstWhere((s) => s.id == id);

  test('cleanImportedDescription strips HTML BBCode entities', () {
    expect(
      cleanImportedDescription('<p>Hola &amp; [b]mundo[/b]</p><br>línea'),
      'Hola & mundo\n\nlínea',
    );
  });

  test('canonical commissions and furtrack links', () {
    expect(
      parseCustomHostLink(
        'https://www.commissions.gg/artist?detailId=42&tab=portfolio',
      )?.url,
      'https://www.commissions.gg/artist?detailId=42',
    );
    expect(
      parseCustomHostLink('https://www.furtrack.com/p/123?x=1#y')?.url,
      'https://www.furtrack.com/p/123',
    );
    expect(customHostNormalizeTag('José (el zorro)'), 'jose_el_zorro');
  });

  test('ych commishes empty payload ends, ids cursor', () {
    final empty = ychCommishesCategoryFromPayload(
      source(CustomHostSourceId.ychCommishes),
      '[]',
      pageUrl: 'https://ych.commishes.com/category/x',
    );
    expect(empty.posts, isEmpty);
    expect(empty.lastNumericId, isNull);
    final page = ychCommishesCategoryFromPayload(
      source(CustomHostSourceId.ychCommishes),
      '[{"id":99,"title":"A","artist":"bob"}]',
      pageUrl: 'https://ych.commishes.com/category/x',
    );
    expect(page.posts, hasLength(1));
    expect(page.lastNumericId, 99);
  });

  test('vgen parser serviceID galleryItems contentWarnings cursor', () {
    final result = vgenServicesFromPayload(source(CustomHostSourceId.vgen), {
      'initialServices': [
        {
          'serviceID': 'abc',
          'title': 'Comms',
          'username': 'artist',
          'galleryItems': [
            {'url': 'https://img.example/a.jpg'},
          ],
          'contentWarnings': ['NSFW'],
        },
      ],
      'nextCursor': 'next-1',
    });
    expect(result.posts, hasLength(1));
    expect(result.nextCursor, 'next-1');
    expect(result.posts.single.sources.single, contains('/artist/service/'));
  });

  test('sofurry auth matrix and author handle', () {
    expect(soFurryAuthForUri(Uri.parse('https://api.sofurry.com/x')), (
      bearer: true,
      cookie: false,
    ));
    expect(soFurryAuthForUri(Uri.parse('https://www.sofurry.com/x')), (
      bearer: false,
      cookie: true,
    ));
    expect(
      soFurryAuthorHandle({
        'author': {'profileUrl': 'https://sofurry.com/u/handle'},
      }),
      'handle',
    );
  });

  test('nsfw suggested and section mode filter', () {
    expect(nsfwSuggested(tags: ['nsfw']), isTrue);
    expect(nsfwSuggested(rating: 'Adult'), isTrue);
    expect(nsfwSuggested(tags: ['cute']), isFalse);
    expect(nsfwElementBelongsToMode('feed:https://x', 'Feeds'), isTrue);
    expect(nsfwElementBelongsToMode('lore:1', 'Feeds'), isFalse);
    expect(nsfwElementBelongsToMode('lore:1', 'Fiction'), isTrue);
    expect(nsfwElementBelongsToMode('request:1', 'Creator'), isTrue);
    expect(nsfwElementBelongsToMode('journal:1', 'Creator'), isTrue);
  });

  test('f-list descriptor and search allowlist', () {
    expect(fListSourceDescriptor.characters, isTrue);
    expect(fListSourceDescriptor.websiteSession, isTrue);
    expect(fListSourceDescriptor.gallery, isFalse);
    expect(fListSearchUrlAllowed('https://www.f-list.net/search/'), isTrue);
    expect(fListSearchUrlAllowed('https://evil.example/search'), isFalse);
  });

  test('fanfic search parsers wilddream deviantart fimfiction', () {
    expect(
      wildDreamArticleResultsFromHtml(
        '<a href="/Journal/view/7"><img alt="Dragon Tale"></a>',
      ).single.title,
      'Dragon Tale',
    );
    expect(
      fimfictionSearchResultsFromHtml(
        '<a href="/story/42/dragon">Dragon Tale</a>',
      ).single.externalId,
      '42',
    );
    final da = deviantArtSearchResultsFromRss(
      '<rss><channel><item><title>Dragon</title>'
      '<link>https://www.deviantart.com/artist/art/Dragon-123</link>'
      '<description>text</description>'
      '<media:content url="https://x/y.jpg" medium="image"/>'
      '</item></channel></rss>',
    );
    expect(da, isEmpty);
  });

  testWidgets('nsfw import checkbox visible editable', (tester) async {
    bool value = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => NsfwImportCheckbox(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );
    expect(find.text('NSFW'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(value, isFalse);
  });

  test('creator comic json roundtrip nsfw ai pages order', () {
    final comic = CreatorComic(
      id: '1',
      title: 'T',
      nsfw: true,
      ai: true,
      sourceKey: 'pool:x:1',
      pages: const [
        CreatorComicPage(title: 'Page 1', imageUrl: 'https://x/1.jpg'),
        CreatorComicPage(title: 'Page 2', imageUrl: 'https://x/2.jpg'),
      ],
    );
    final back = CreatorComic.fromJson(comic.toJson());
    expect(back.nsfw, isTrue);
    expect(back.ai, isTrue);
    expect(back.pages.map((e) => e.title), ['Page 1', 'Page 2']);
    expect(back.sourceKey, 'pool:x:1');
  });

  test('creator comic parent children cycle guard', () {
    const a = CreatorComic(id: 'a', title: 'A', parentId: 'b');
    const b = CreatorComic(id: 'b', title: 'B');
    expect(CreatorComicsStore.wouldCycle([a, b], 'b', 'a'), isTrue);
    expect(CreatorComicsStore.wouldCycle([a, b], 'a', 'a'), isTrue);
    expect(CreatorComicsStore.wouldCycle([a, b], 'a', 'b'), isFalse);
    final back = CreatorComic.fromJson(
      const CreatorComic(
        id: 'x',
        title: 'X',
        parentId: 'b',
        childIds: ['a'],
      ).toJson(),
    );
    expect(back.parentId, 'b');
    expect(back.childIds, ['a']);
  });

  test('new comics key pools tags parent dedupe basis', () {
    Post make({
      List<int>? pools,
      Map<String, List<String>> tags = const {},
      Relationships rel = const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    }) => Post(
      id: 5,
      file: null,
      sample: null,
      preview: null,
      width: 1,
      height: 1,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: tags,
      uploaderId: 0,
      uploaderName: null,
      createdAt: DateTime.utc(2026),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: const [],
      pools: pools,
      relationships: rel,
    );
    expect(comicKeyForPost(make(pools: [9])), 'pool:9');
    expect(
      comicKeyForPost(
        make(
          tags: {
            'general': ['comic:foo'],
          },
        ),
      ),
      'comic:foo',
    );
    expect(comicKeyForPost(make()), isNull);
  });

  test('tailspace feed items comic post dedupe', () {
    final items = tailspaceFeedItemsFromHtml(
      '<div><a href="/artist/A/post/1">Hello</a><span>A</span></div>'
      '<div><a href="/artist/A/post/1">Hello</a><span>A</span></div>',
    );
    expect(items.length, 1);
    expect(items.first.feedUrl, tailspaceFeedUrl);
    expect(items.first.link, contains('/artist/A/post/1'));
  });

  test('tailspace feed comic update uses page image, not mini cover', () {
    String card(String hash, String age) =>
        '<div><img src="https://pics.tailspace.com/comics/6056/thumbnail-2x.webp">'
        '<span>Comic update</span><span>$age</span>'
        '<a href="/c/A%20Tale%20of%20Tails">A Tale of Tails: 1 page</a>'
        '<img src="https://pics.tailspace.com/comics/6056/$hash.jpg"></div>';
    final items = tailspaceFeedItemsFromHtml(
      card('pageNew', '1d') + card('pageOld', '5d'),
    );
    // Two updates of one comic stay two items, each with its
    // own updated page as the feed image.
    expect(items, hasLength(2));
    expect(items.first.title, 'A Tale of Tails');
    expect(items.first.imageUrl, contains('/6056/pageNew.jpg'));
    expect(items.first.imageUrl, isNot(contains('thumbnail')));
    expect(items.first.link, contains('/c/A%20Tale%20of%20Tails#page-pageNew'));
    expect(items.last.imageUrl, contains('/6056/pageOld.jpg'));
    expect(items.first.published, isNotNull);
  });
}
