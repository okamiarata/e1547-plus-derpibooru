import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/shared/shared.dart' show tailspacePostSyntheticId;
import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/manual_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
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

  test('§410 pool source parser: full URL, legacy bare, chapter', () {
    // Identity.host is a full URL, so current imports persist
    // pool:https://<host>:<poolKey> — the old regex captured
    // "https" as the host ("no saved source for https").
    expect(parseComicPoolSource('pool:https://derpibooru.org:123'), (
      host: 'https://derpibooru.org',
      poolKey: '123',
    ));
    expect(parseComicPoolSource('pool:https://derpibooru.org:comic:foo_bar'), (
      host: 'https://derpibooru.org',
      poolKey: 'comic:foo_bar',
    ));
    expect(
      parseComicPoolSource(
        'chapter:pool:https://derpibooru.org:comic:duncan_eddie',
      ),
      (host: 'https://derpibooru.org', poolKey: 'comic:duncan_eddie'),
    );
    // Legacy bare hostname keys keep parsing as before.
    expect(parseComicPoolSource('pool:e621.net:123'), (
      host: 'e621.net',
      poolKey: '123',
    ));
    expect(parseComicPoolSource('chapter:pool:derpibooru.org:comic:foo'), (
      host: 'derpibooru.org',
      poolKey: 'comic:foo',
    ));
    // Folder/parent/tailspace keys survive intact on both shapes.
    expect(
      parseComicPoolSource('pool:https://furaffinity.net:fa-folder:artist:7'),
      (host: 'https://furaffinity.net', poolKey: 'fa-folder:artist:7'),
    );
    expect(parseComicPoolSource('pool:sofurry.com:sf-folder:artist:abc'), (
      host: 'sofurry.com',
      poolKey: 'sf-folder:artist:abc',
    ));
    expect(parseComicPoolSource('pool:https://tailspace.com:tailspace:42'), (
      host: 'https://tailspace.com',
      poolKey: 'tailspace:42',
    ));
    expect(parseComicPoolSource('pool:https://e621.net:parent:99'), (
      host: 'https://e621.net',
      poolKey: 'parent:99',
    ));
    // A port in the host URL is not the pool key.
    expect(parseComicPoolSource('pool:https://example.com:8080:123'), (
      host: 'https://example.com:8080',
      poolKey: '123',
    ));
    expect(parseComicPoolSource('pool:example.com:8080:comic:foo'), (
      host: 'example.com:8080',
      poolKey: 'comic:foo',
    ));
    // Malformed keys have no usable host/pool-key split.
    expect(parseComicPoolSource('pool:https:123'), isNull);
    expect(parseComicPoolSource('pool:https://derpibooru.org'), isNull);
    expect(parseComicPoolSource('pool:'), isNull);
    expect(parseComicPoolSource('not-a-pool'), isNull);
    expect(parseComicPoolSource(null), isNull);
    // Bare-host derivation never yields a scheme for real hosts.
    expect(comicBareHost('https://derpibooru.org'), 'derpibooru.org');
    expect(comicBareHost('https://www.furaffinity.net'), 'furaffinity.net');
    expect(comicBareHost('e621.net'), 'e621.net');
    expect(comicBareHost('example.com:8080'), 'example.com');
  });

  test('§410 backfill repairs full-URL pool and https-stamped pages', () {
    const CreatorComic comic = CreatorComic(
      id: 'pool:https://derpibooru.org:123',
      title: 'Duncan Eddie',
      sourceKey: 'pool:https://derpibooru.org:123',
      pages: [CreatorComicPage(title: 'Post 3942850')],
      chapters: [
        CreatorComicChapter(
          id: 'chapter:pool:https://derpibooru.org:comic:foo',
          title: 'Chapter',
          pages: [
            CreatorComicPage(
              title: 'Post 3942851',
              host: 'https',
              postUrl: 'https://https/',
            ),
          ],
        ),
      ],
    );
    final CreatorComic fixed = backfillCreatorComic(comic);
    expect(fixed.pages.single.host, 'https://derpibooru.org');
    expect(fixed.pages.single.sourcePostId, 3942850);
    expect(fixed.pages.single.postUrl, 'https://derpibooru.org/images/3942850');
    final CreatorComicPage chapterPage = fixed.chapters.single.pages.single;
    expect(chapterPage.host, 'https://derpibooru.org');
    expect(chapterPage.postUrl, 'https://derpibooru.org/images/3942851');
  });

  test('§410 update sources fall back to page/cover post', () {
    // Missing sourceKey: derive host + post:<id> from the page.
    const CreatorComic missing = CreatorComic(
      id: 'manual-1',
      title: 'Imported without key',
      pages: [
        CreatorComicPage(
          title: 'Page 1',
          host: 'https://derpibooru.org',
          sourcePostId: 3942850,
          postUrl: 'https://derpibooru.org/images/3942850',
        ),
      ],
    );
    List<ComicUpdateSource> sources = comicUpdateSources(missing);
    expect(sources.single.host, 'derpibooru.org');
    expect(sources.single.poolKey, 'post:3942850');
    expect(sources.single.chapterId, isNull);

    // Host + sourcePostId alone (postUrl is just the image CDN).
    const CreatorComic hostOnly = CreatorComic(
      id: 'manual-2',
      title: 'Host only',
      pages: [
        CreatorComicPage(
          title: 'Page 1',
          imageUrl: 'https://derpicdn.net/img/3942850.jpg',
          host: 'https://derpibooru.org',
          sourcePostId: 3942850,
        ),
      ],
    );
    sources = comicUpdateSources(hostOnly);
    expect(sources.single.host, 'https://derpibooru.org');
    expect(sources.single.poolKey, 'post:3942850');

    // Malformed sourceKey, valid id: the id origin wins.
    const CreatorComic malformedKey = CreatorComic(
      id: 'pool:https://derpibooru.org:comic:foo',
      title: 'Malformed key',
      sourceKey: 'pool:https:123',
      pages: [CreatorComicPage(title: 'Post 1')],
    );
    sources = comicUpdateSources(malformedKey);
    expect(sources.single.host, 'https://derpibooru.org');
    expect(sources.single.poolKey, 'comic:foo');

    // Malformed key and id: fall back to the cover post URL.
    const CreatorComic malformedBoth = CreatorComic(
      id: 'pool:https:123',
      title: 'Malformed both',
      sourceKey: 'pool:https:123',
      coverPostUrl: 'https://e621.net/posts/6861371',
      pages: [CreatorComicPage(title: 'Local', fileName: 'a.png')],
    );
    sources = comicUpdateSources(malformedBoth);
    expect(sources.single.host, 'e621.net');
    expect(sources.single.poolKey, 'post:6861371');

    // Malformed chapter import id falls back from its pages;
    // a manual chapter is not an origin of its own.
    const CreatorComic chapters = CreatorComic(
      id: 'pool:e621.net:42',
      title: 'Root pool',
      sourceKey: 'pool:e621.net:42',
      chapters: [
        CreatorComicChapter(
          id: 'chapter:pool:https:9',
          title: 'Broken chapter',
          pages: [
            CreatorComicPage(
              title: 'Page',
              postUrl: 'https://derpibooru.org/images/3942850',
            ),
          ],
        ),
        CreatorComicChapter(
          id: 'manual-chapter',
          title: 'Manual chapter',
          pages: [
            CreatorComicPage(
              title: 'Page',
              postUrl: 'https://e621.net/posts/1',
            ),
          ],
        ),
      ],
    );
    sources = comicUpdateSources(chapters);
    expect(sources, hasLength(2));
    expect(sources.first.poolKey, '42');
    expect(sources.last.chapterId, 'chapter:pool:https:9');
    expect(sources.last.host, 'derpibooru.org');
    expect(sources.last.poolKey, 'post:3942850');

    // No pool key and no source post anywhere: nothing to check.
    expect(
      comicUpdateSources(
        const CreatorComic(
          id: 'local',
          title: 'Local only',
          pages: [CreatorComicPage(title: 'P', fileName: 'p.png')],
        ),
      ),
      isEmpty,
    );
    // A bogus https host never becomes a fallback origin.
    expect(
      comicFallbackUpdateSource(
        const CreatorComic(
          id: 'bogus',
          title: 'Bogus',
          pages: [
            CreatorComicPage(
              title: 'Post 3942850',
              host: 'https',
              sourcePostId: 3942850,
            ),
          ],
        ),
      ),
      isNull,
    );
  });

  test('§410 pool key derivation from a fetched post', () {
    Post make({
      int id = 410001,
      List<int>? pools,
      Map<String, List<String>> tags = const {},
      Relationships rel = const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    }) => Post(
      id: id,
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
    expect(
      comicPoolKeyForPost(make(pools: [9]), host: 'https://e621.net'),
      '9',
    );
    expect(
      comicPoolKeyForPost(
        make(
          tags: const {
            'general': ['comic:duncan_eddie'],
          },
        ),
        host: 'https://derpibooru.org',
      ),
      'comic:duncan_eddie',
    );
    expect(
      comicPoolKeyForPost(
        make(
          rel: const Relationships(
            parentId: 77,
            hasChildren: false,
            hasActiveChildren: null,
            children: [],
          ),
        ),
        host: 'https://e621.net',
      ),
      'parent:77',
    );
    expect(
      comicPoolKeyForPost(
        make(
          rel: const Relationships(
            parentId: null,
            hasChildren: true,
            hasActiveChildren: true,
            children: [410002],
          ),
        ),
        host: 'https://e621.net',
      ),
      'parent:410001',
    );
    expect(comicPoolKeyForPost(make(), host: 'https://e621.net'), isNull);

    // FurAffinity / SoFurry folders registered by the detail fetch.
    registerFurAffinityFoldersForPost(410101, const [
      FurAffinityFolder(
        id: 7,
        username: 'artist',
        title: 'Comic',
        url: 'https://www.furaffinity.net/gallery/artist/folder/7/',
      ),
    ]);
    expect(
      comicPoolKeyForPost(make(id: 410101), host: 'https://furaffinity.net'),
      'fa-folder:artist:7',
    );
    registerSoFurryFoldersForPost(410102, const [
      SoFurryFolderPool(
        id: 'abc',
        username: 'artist',
        title: 'Comic',
        url: 'https://sofurry.com/u/artist/gallery?folder=abc',
      ),
    ]);
    expect(
      comicPoolKeyForPost(make(id: 410102), host: 'https://sofurry.com'),
      'sf-folder:artist:abc',
    );

    // Tailspace: a comic page resolves to its comic; a regular
    // post (synthetic id, no parent/pool) is not a comic.
    expect(
      comicPoolKeyForPost(
        make(
          id: 410103,
          rel: const Relationships(
            parentId: 6096,
            hasChildren: false,
            hasActiveChildren: null,
            children: [],
          ),
        ),
        host: 'https://tailspace.com',
      ),
      'tailspace:6096',
    );
    expect(
      comicPoolKeyForPost(
        make(id: tailspacePostSyntheticId(123)),
        host: 'https://tailspace.com',
      ),
      isNull,
    );
  });

  test('§410 guest temp client only for safe known sources', () {
    expect(
      comicGuestIdentityForHost('https://derpibooru.org')?.host,
      'https://derpibooru.org',
    );
    expect(comicGuestIdentityForHost('derpibooru.org')?.username, isNull);
    expect(
      comicGuestIdentityForHost('tailspace.com')?.host,
      'https://tailspace.com',
    );
    // Known Philomena booru without a preset still reads as guest.
    expect(
      comicGuestIdentityForHost('ponybooru.org')?.host,
      'https://ponybooru.org',
    );
    // Login-only / own-key / unknown custom hosts: no guest,
    // the caller reports the correct host instead.
    expect(comicGuestIdentityForHost('https://furaffinity.net'), isNull);
    expect(comicGuestIdentityForHost('https://rule34.xxx'), isNull);
    expect(comicGuestIdentityForHost('https://unknown.example'), isNull);
    expect(comicGuestIdentityForHost('https'), isNull);
    expect(comicGuestClientSafe('https://e621.net'), isTrue);
    expect(comicGuestClientSafe('https://furaffinity.net'), isFalse);
  });

  group('§637 per-page download', () {
    test('only non-local pages can download, full tier first', () {
      const CreatorComicPage remote = CreatorComicPage(
        title: 'P1',
        postUrl: 'https://e621.net/posts/7',
        previewUrl: 'https://x/preview.jpg',
        sampleUrl: 'https://x/sample.jpg',
        fullUrl: 'https://x/full.png',
      );
      expect(creatorComicPageHasLocalFile(remote), isFalse);
      expect(creatorComicPageCanDownload(remote), isTrue);
      expect(creatorComicPageDownloadUrls(remote).first, 'https://x/full.png');
      expect(
        creatorComicPageDownloadUrls(remote),
        isNot(contains('https://e621.net/posts/7')),
      );
      const CreatorComicPage local = CreatorComicPage(
        title: 'P2',
        fileName: 'page2.png',
      );
      expect(creatorComicPageHasLocalFile(local), isTrue);
      expect(creatorComicPageCanDownload(local), isFalse);
      const CreatorComicPage unresolved = CreatorComicPage(
        title: 'P3',
        postUrl: 'https://e621.net/posts/9',
      );
      expect(creatorComicPageCanDownload(unresolved), isTrue);
      // §637: pages imported by direct image URL or post link
      // also get the corner download button.
      const CreatorComicPage byUrl = CreatorComicPage(
        title: 'P4',
        imageUrl: 'https://x/page4.jpg',
      );
      expect(creatorComicPageHasLocalFile(byUrl), isFalse);
      expect(creatorComicPageCanDownload(byUrl), isTrue);
      expect(creatorComicPageDownloadUrls(byUrl), ['https://x/page4.jpg']);
    });

    testWidgets('button shows download/progress/check/retry states', (
      tester,
    ) async {
      int taps = 0;
      Future<void> pump(ComicPageDownloadStatus status) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ComicPageDownloadButton(
                status: status,
                progress: status == ComicPageDownloadStatus.downloading
                    ? 0.5
                    : null,
                onPressed: () => taps++,
              ),
            ),
          ),
        );
      }

      await pump(ComicPageDownloadStatus.idle);
      expect(find.byIcon(Icons.download), findsOneWidget);
      await tester.tap(find.byIcon(Icons.download));
      expect(taps, 1);
      await pump(ComicPageDownloadStatus.downloading);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await pump(ComicPageDownloadStatus.done);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await pump(ComicPageDownloadStatus.error);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      expect(taps, 2);
    });

    testWidgets('download stores the complete page locally', (tester) async {
      await tester.runAsync(() async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final Directory supportDir = await Directory.systemTemp.createTemp(
          'comic637',
        );
        addTearDown(() async {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('plugins.flutter.io/path_provider'),
                null,
              );
          await supportDir.delete(recursive: true);
        });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (MethodCall call) async =>
                  call.method == 'getApplicationSupportDirectory'
                  ? supportDir.path
                  : null,
            );
        SharedPreferences.setMockInitialValues({});
        final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
        addTearDown(sqlite.close);
        final AppStorage storage = AppStorage(
          preferences: await SharedPreferences.getInstance(),
          temporaryFiles: '.',
          queryCache: CachedQuery.asNewInstance(),
          sqlite: sqlite,
        );
        late BuildContext captured;
        await tester.pumpWidget(
          Provider<AppStorage>.value(
            value: storage,
            child: MaterialApp(
              home: Builder(
                builder: (context) {
                  captured = context;
                  return const Scaffold(body: SizedBox());
                },
              ),
            ),
          ),
        );
        const CreatorComicPage page = CreatorComicPage(
          title: 'Alpha page 1',
          fullUrl: 'https://x/full.png',
          sampleUrl: 'https://x/sample.jpg',
        );
        final List<String> fetched = [];
        final CreatorComicPage updated = await downloadCreatorComicPage(
          captured,
          page,
          fetchBytes: (url, onProgress) async {
            fetched.add(url);
            onProgress?.call(1);
            return (bytes: const [137, 80, 78, 71], contentType: 'image/png');
          },
        );
        // Full tier first, stored as a local file for offline.
        expect(fetched, ['https://x/full.png']);
        expect(updated.fileName, isNotNull);
        expect(updated.fileName, endsWith('_full.png'));
        final File? stored = await StudioRepository(
          database: sqlite,
        ).localNotesFile(updated.fileName!);
        expect(stored, isNotNull);
        expect(await stored!.readAsBytes(), [137, 80, 78, 71]);
        // HTML error pages are never saved as a page image.
        await expectLater(
          downloadCreatorComicPage(
            captured,
            page,
            fetchBytes: (url, onProgress) async => (
              bytes: '<html>gone</html>'.codeUnits,
              contentType: 'text/html',
            ),
          ),
          throwsA(anything),
        );
      });
    });
  });
}
