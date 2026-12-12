import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/manual_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Send to Comics pair is adjacent with section labels', (
    tester,
  ) async {
    final List<String> sent = [];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SendToComicsButtons(onSend: (scope) async => sent.add(scope)),
        ),
      ),
    );
    expect(find.text('Send to Comics'), findsNWidgets(2));
    expect(find.text('Creator'), findsOneWidget);
    expect(find.text('Fiction'), findsOneWidget);
    final double creatorX = tester.getCenter(find.text('Creator')).dx;
    final double fictionX = tester.getCenter(find.text('Fiction')).dx;
    expect(fictionX - creatorX, lessThan(280));
    await tester.tap(find.text('Fiction'));
    expect(sent, ['fiction']);
  });

  test('v1 comic JSON migrates without losing pages or relations', () {
    final CreatorComic comic = CreatorComic.fromJson({
      'id': 'old',
      'title': 'Old Comic',
      'coverUrl': 'https://x/cover.jpg',
      'pages': [
        {'title': 'Page 1', 'imageUrl': 'https://x/1.jpg'},
        {'title': 'Page 2', 'postUrl': 'https://e621.net/posts/2'},
      ],
      'nsfw': true,
      'ai': false,
      'sourceKey': 'pool:x:1',
      'parentId': 'parent',
      'childIds': ['child'],
    });
    expect(comic.pages, hasLength(2));
    expect(comic.chapters, isEmpty);
    expect(comic.parentId, 'parent');
    expect(comic.childIds, ['child']);
    expect(comic.pageCount, 2);
    expect(comic.cover?.value, 'https://x/cover.jpg');
  });

  test('nested chapters roundtrip with covers pages marks', () {
    const CreatorComic comic = CreatorComic(
      id: 'c',
      title: 'Comic',
      coverFileName: 'cover.png',
      pages: [CreatorComicPage(title: 'Root', fileName: 'root.png')],
      chapters: [
        CreatorComicChapter(
          id: 'ch1',
          title: 'Chapter 1',
          coverPostUrl: 'https://e621.net/posts/9',
          nsfw: true,
          pages: [CreatorComicPage(title: 'P1', imageUrl: 'https://x/1.jpg')],
          children: [
            CreatorComicChapter(
              id: 'ch1a',
              title: 'Chapter 1.5',
              ai: true,
              pages: [CreatorComicPage(title: 'P2', fileName: 'p2.png')],
            ),
          ],
        ),
      ],
    );
    final CreatorComic back = CreatorComic.fromJson(comic.toJson());
    expect(back.coverFileName, 'cover.png');
    expect(back.pageCount, 3);
    final CreatorComicChapter chapter = back.chapters.single;
    expect(chapter.coverPostUrl, 'https://e621.net/posts/9');
    expect(chapter.nsfw, isTrue);
    expect(chapter.children.single.ai, isTrue);
    expect(chapter.children.single.pages.single.fileName, 'p2.png');
    expect(findCreatorChapter(back.chapters, 'ch1a')?.title, 'Chapter 1.5');
    expect(flattenCreatorChapters(back.chapters).map((e) => e.depth), [0, 1]);
  });

  test('chapter move is cycle-safe', () {
    const List<CreatorComicChapter> chapters = [
      CreatorComicChapter(
        id: 'a',
        title: 'A',
        children: [CreatorComicChapter(id: 'b', title: 'B')],
      ),
      CreatorComicChapter(id: 'c', title: 'C'),
    ];
    // Into own descendant: refused.
    expect(moveCreatorChapter(chapters, 'a', 'b'), isNull);
    expect(moveCreatorChapter(chapters, 'a', 'a'), isNull);
    // Under a sibling chapter: nested there.
    final List<CreatorComicChapter>? moved = moveCreatorChapter(
      chapters,
      'c',
      'b',
    );
    expect(findCreatorChapter(moved!, 'b')?.children.single.id, 'c');
    // Back to root.
    final List<CreatorComicChapter>? rooted = moveCreatorChapter(
      moved,
      'c',
      null,
    );
    expect(rooted!.map((c) => c.id), contains('c'));
    expect(removeCreatorChapter(chapters, 'a').map((c) => c.id), ['c']);
  });

  test('manual work link dedupes moves and unlinks', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await CreatorComicsStore.add(
      const CreatorComic(
        id: 'link-comic',
        title: 'Linked',
        chapters: [CreatorComicChapter(id: 'ch', title: 'Chapter')],
      ),
    );
    const CreatorComicPage page = CreatorComicPage(
      title: 'Work',
      imageUrl: 'https://x/work.jpg',
      manualWorkId: 42,
    );
    expect(CreatorComicPage.fromJson(page.toJson()).manualWorkId, 42);
    await CreatorComicsStore.applyLink(
      page,
      const ManualComicLinkOption(comicId: 'link-comic', label: 'Linked'),
    );
    await CreatorComicsStore.applyLink(
      page.copyWith(title: 'Work v2'),
      const ManualComicLinkOption(
        comicId: 'link-comic',
        chapterId: 'ch',
        label: 'Linked / Chapter',
      ),
    );
    CreatorComic comic = (await CreatorComicsStore.all()).single;
    expect(comic.pages, isEmpty);
    expect(comic.chapters.single.pages.single.title, 'Work v2');
    expect(comic.pageCount, 1);
    final options = await CreatorComicsStore.linkOptions(42);
    expect(options.where((o) => o.selected).single.chapterId, 'ch');
    await CreatorComicsStore.applyLink(page, null);
    comic = (await CreatorComicsStore.all()).single;
    expect(comic.pageCount, 0);
  });

  test('pool import page persists media tiers artist host id', () {
    const CreatorComicPage page = CreatorComicPage(
      title: 'Page 1',
      previewUrl: 'https://x/preview.jpg',
      sampleUrl: 'https://x/sample.jpg',
      fullUrl: 'https://x/full.jpg',
      artist: 'potatonebula',
      host: 'e621.net',
      sourcePostId: 6861371,
      postUrl: 'https://e621.net/posts/6861371',
    );
    final CreatorComicPage restored = CreatorComicPage.fromJson(page.toJson());
    expect(restored.previewUrl, 'https://x/preview.jpg');
    expect(restored.sampleUrl, 'https://x/sample.jpg');
    expect(restored.fullUrl, 'https://x/full.jpg');
    expect(restored.artist, 'potatonebula');
    expect(restored.host, 'e621.net');
    expect(restored.sourcePostId, 6861371);
    // Grid thumbnail is the persisted preview, not a folder.
    expect(restored.image?.value, 'https://x/preview.jpg');
  });

  test('backfill gives title-only pool pages host id and post URL', () {
    const CreatorComic comic = CreatorComic(
      id: 'pool:e621.net:123',
      title: "PotatoNebula's Kinktober 2026",
      sourceKey: 'pool:e621.net:123',
      parentId: 'parent',
      childIds: ['child'],
      pages: [
        CreatorComicPage(title: 'Post 6861371'),
        CreatorComicPage(title: 'Post 6863148'),
      ],
    );
    final CreatorComic fixed = backfillCreatorComic(comic);
    expect(fixed.pages.map((p) => p.sourcePostId), [6861371, 6863148]);
    expect(fixed.pages.first.host, 'e621.net');
    expect(fixed.pages.first.postUrl, 'https://e621.net/posts/6861371');
    expect(fixed.pages.first.image?.value, 'https://e621.net/posts/6861371');
    expect(fixed.parentId, 'parent');
    expect(fixed.childIds, ['child']);
  });

  test('re-import merge backfills media without losing order', () {
    const CreatorComic existing = CreatorComic(
      id: 'pool:e621.net:123',
      title: 'Comic',
      sourceKey: 'pool:e621.net:123',
      pages: [
        CreatorComicPage(title: 'Post 1', host: 'e621.net', sourcePostId: 1),
        CreatorComicPage(title: 'Post 2', host: 'e621.net', sourcePostId: 2),
      ],
    );
    const CreatorComic incoming = CreatorComic(
      id: 'pool:e621.net:123',
      title: 'Comic',
      sourceKey: 'pool:e621.net:123',
      coverUrl: 'https://x/preview1.jpg',
      pages: [
        CreatorComicPage(
          title: 'First',
          previewUrl: 'https://x/preview1.jpg',
          sampleUrl: 'https://x/sample1.jpg',
          fullUrl: 'https://x/full1.jpg',
          artist: 'artist',
          host: 'e621.net',
          sourcePostId: 1,
        ),
        CreatorComicPage(
          title: 'Second',
          previewUrl: 'https://x/preview2.jpg',
          fullUrl: 'https://x/full2.jpg',
          host: 'e621.net',
          sourcePostId: 2,
        ),
      ],
    );
    final CreatorComic merged = mergeCreatorComicImport(existing, incoming);
    expect(merged.pages.map((p) => p.sourcePostId), [1, 2]);
    expect(merged.pages.first.fullUrl, 'https://x/full1.jpg');
    expect(merged.pages.last.previewUrl, 'https://x/preview2.jpg');
    expect(merged.coverUrl, 'https://x/preview1.jpg');
  });

  test('read down uses sample, fullscreen full, dimensions persist (§141)', () {
    const CreatorComicPage page = CreatorComicPage(
      title: 'Page',
      previewUrl: 'https://x/preview.jpg',
      sampleUrl: 'https://x/sample.jpg',
      fullUrl: 'https://x/full.jpg',
      imageUrl: 'https://x/full.jpg',
      width: 1200,
      height: 1600,
    );
    expect(creatorComicReadDownUrl(page), 'https://x/sample.jpg');
    expect(creatorComicFullUrl(page), 'https://x/full.jpg');
    expect(page.aspectRatio, 0.75);
    final CreatorComicPage restored = CreatorComicPage.fromJson(page.toJson());
    expect(restored.width, 1200);
    expect(restored.height, 1600);
    // Legacy page without a sample falls back to its image URL.
    const CreatorComicPage legacy = CreatorComicPage(
      title: 'Legacy',
      imageUrl: 'https://x/legacy.jpg',
      previewUrl: 'https://x/preview.jpg',
    );
    expect(creatorComicReadDownUrl(legacy), 'https://x/legacy.jpg');
    expect(legacy.aspectRatio, isNull);
  });

  test('comic view mode preference parses and defaults to grid', () {
    expect(comicViewModeFromName('vertical'), ComicViewMode.vertical);
    expect(comicViewModeFromName('lateral'), ComicViewMode.lateral);
    expect(comicViewModeFromName('grid'), ComicViewMode.grid);
    expect(comicViewModeFromName(null), ComicViewMode.grid);
    expect(comicViewModeFromName('bogus'), ComicViewMode.grid);
  });

  testWidgets('reading modes live in the book button dropdown', (tester) async {
    ComicViewMode? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              ComicViewModeMenuButton(
                mode: ComicViewMode.lateral,
                onChanged: (mode) => picked = mode,
              ),
            ],
          ),
        ),
      ),
    );
    // No segmented bar: labels only appear in the dropdown.
    expect(find.text('Grid'), findsNothing);
    expect(find.text('Read down'), findsNothing);
    expect(find.text('Sideways'), findsNothing);
    await tester.tap(find.byIcon(Icons.auto_stories));
    await tester.pumpAndSettle();
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Read down'), findsOneWidget);
    expect(find.text('Sideways'), findsOneWidget);
    final CheckedPopupMenuItem<ComicViewMode> sideways = tester.widget(
      find.widgetWithText(CheckedPopupMenuItem<ComicViewMode>, 'Sideways'),
    );
    expect(sideways.checked, isTrue);
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<ComicViewMode>, 'Read down'),
    );
    await tester.pumpAndSettle();
    expect(picked, ComicViewMode.vertical);
  });

  test('§160 comics default to Ongoing; Finished/Unknown persist', () {
    const CreatorComic comic = CreatorComic(id: 'c1', title: 'C');
    expect(comic.publicationStatus, ComicPublicationStatus.ongoing);
    expect(
      CreatorComic.fromJson(comic.toJson()).publicationStatus,
      ComicPublicationStatus.ongoing,
    );
    final CreatorComic finished = comic.copyWith(
      publicationStatus: ComicPublicationStatus.finished,
    );
    expect(
      CreatorComic.fromJson(finished.toJson()).publicationStatus,
      ComicPublicationStatus.finished,
    );
    final CreatorComic unknown = comic.copyWith(
      publicationStatus: ComicPublicationStatus.unknown,
    );
    expect(
      CreatorComic.fromJson(unknown.toJson()).publicationStatus,
      ComicPublicationStatus.unknown,
    );
    // Legacy JSON without the field lands in Ongoing.
    final Map<String, dynamic> legacy = comic.toJson()
      ..remove('publicationStatus');
    expect(
      CreatorComic.fromJson(legacy).publicationStatus,
      ComicPublicationStatus.ongoing,
    );
  });

  test('§161 check for updates appends only new pool pages', () {
    CreatorComicPage page(int id) =>
        CreatorComicPage(title: 'Post $id', host: 'e621.net', sourcePostId: id);
    final CreatorComic comic = CreatorComic(
      id: 'pool:e621.net:42',
      title: 'Pool comic',
      sourceKey: 'pool:e621.net:42',
      pages: [page(1), page(2)],
      chapters: [
        const CreatorComicChapter(
          id: 'chapter:pool:derpibooru.org:comic:foo',
          title: 'Chapter pool',
          pages: [
            const CreatorComicPage(
              title: 'Post 9',
              host: 'derpibooru.org',
              sourcePostId: 9,
            ),
          ],
        ),
      ],
    );
    final List<ComicUpdateSource> sources = comicUpdateSources(comic);
    expect(sources.length, 2);
    expect(sources.first.host, 'e621.net');
    expect(sources.first.poolKey, '42');
    expect(sources.first.chapterId, isNull);
    expect(sources.last.poolKey, 'comic:foo');
    expect(sources.last.chapterId, 'chapter:pool:derpibooru.org:comic:foo');
    // Manual comics have nothing to check.
    expect(
      comicUpdateSources(const CreatorComic(id: 'm', title: 'Manual')),
      isEmpty,
    );
    // New pages only: existing (root or chapter) and repeats
    // inside the incoming batch never duplicate.
    final List<CreatorComicPage> fresh = newComicUpdatePages(comic, [
      page(2),
      page(3),
      page(3),
      page(4),
    ]);
    expect(fresh.map((p) => p.sourcePostId), [3, 4]);
    final CreatorComic updated = applyComicUpdate(comic, pages: fresh);
    expect(updated.pages.map((p) => p.sourcePostId), [1, 2, 3, 4]);
    // Chapter update appends into that chapter only.
    final CreatorComic chapterUpdated = applyComicUpdate(
      comic,
      chapterId: sources.last.chapterId,
      pages: const [
        CreatorComicPage(
          title: 'Post 9',
          host: 'derpibooru.org',
          sourcePostId: 9,
        ),
        CreatorComicPage(
          title: 'Post 10',
          host: 'derpibooru.org',
          sourcePostId: 10,
        ),
      ],
    );
    expect(chapterUpdated.pages.length, 2);
    expect(chapterUpdated.chapters.single.pages.map((p) => p.sourcePostId), [
      9,
      10,
    ]);
    // Re-applying the same update is a no-op.
    expect(
      applyComicUpdate(updated, pages: fresh).pageCount,
      updated.pageCount,
    );
  });
}
