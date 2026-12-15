import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

class _FakeResolver extends PublicationLinkResolver {
  _FakeResolver(this.post);

  final Post post;

  @override
  Future<PublicationLinkResolution> resolve(
    String link, {
    String? furAffinityCookie,
    String? tailspaceCookie,
  }) async => PublicationLinkResolved(
    post: post,
    host: 'derpibooru.org',
    kind: 'philomena',
  );
}

Post _post({int score = 42, int favCount = 7}) => Post(
  id: 123,
  file: 'https://example.com/song.mp3',
  sample: null,
  preview: null,
  width: 400,
  height: 400,
  ext: 'mp3',
  size: 10,
  variants: null,
  tags: const {
    'artist': ['duncan_eddie'],
    'general': ['wolf'],
  },
  uploaderId: 1,
  uploaderName: 'someone',
  createdAt: DateTime(2026, 12, 15),
  updatedAt: null,
  score: score,
  vote: null,
  isDeleted: false,
  rating: Rating.s,
  favCount: favCount,
  isFavorited: false,
  commentCount: 3,
  description: 'Published song',
  sources: const ['https://derpibooru.org/images/123'],
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: false,
    children: [],
  ),
);

void main() {
  group('§409 helpers', () {
    test('published link only for post links, not direct media/local', () {
      expect(
        creatorManualHasPublishedLink(
          ManualPublishedWork(title: 'local', localFile: 'a.mp3'),
        ),
        isFalse,
      );
      expect(
        creatorManualHasPublishedLink(
          ManualPublishedWork(title: 'direct', url: 'https://x.test/a.mp3'),
        ),
        isFalse,
      );
      expect(
        creatorManualHasPublishedLink(
          ManualPublishedWork(
            title: 'post',
            url: 'https://derpibooru.org/images/123',
          ),
        ),
        isTrue,
      );
      expect(
        creatorManualHasPublishedLink(
          ManualPublishedWork(title: 'host', host: 'e621.net', postId: 9),
        ),
        isTrue,
      );
    });

    test('manual tags keep Gallery categories for the colour strip', () {
      final Map<String, List<String>> tags = creatorMergedTags(
        ManualPublishedWork(
          tags: const ['character:okami', 'wolf', 'Wolf', 'artist:me'],
        ),
        const {
          'general': ['wolf'],
        },
      );
      expect(tags['character'], ['okami']);
      expect(tags['artist'], ['me']);
      expect(tags['general'], ['wolf']);
    });

    test('artist from post, notes linked by manual/creator key', () {
      expect(creatorArtistName(_post()), 'duncan_eddie');
      final List<StudioNote> notes = [
        StudioNote(
          title: 'a',
          links: const [NoteLink(targetType: 'manual', targetId: 5)],
        ),
        StudioNote(
          title: 'b',
          links: const [
            NoteLink(targetType: 'creator', targetLink: 'post:e621.net:9'),
          ],
        ),
        StudioNote(title: 'c'),
      ];
      expect(creatorNotesFor(notes, 'manual:5', manualId: 5).single.title, 'a');
      expect(creatorNotesFor(notes, 'post:e621.net:9').single.title, 'b');
    });
  });

  group('§409 Creator detail widget', () {
    late TestEnvironment env;
    late AppStorage storage;
    late StudioRepository repository;

    setUpAll(() async {
      await initializeTestApp();
      env = await TestEnvironment.start();
      storage = AppStorage(
        preferences: await SharedPreferences.getInstance(),
        temporaryFiles: '.',
        queryCache: env.client.storage.queryCache,
        sqlite: env.sqlite,
      );
      repository = StudioRepository(database: env.sqlite);
    });

    tearDownAll(() async {
      await env.dispose();
    });

    Future<void> pumpDetail(WidgetTester tester, Widget page) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        env.app(page, providers: [Provider<AppStorage>.value(value: storage)]),
      );
      await env.settle(tester, animating: true);
    }


    Future<void> scrollTo(WidgetTester tester, Finder finder) async {
      for (int i = 0; i < 16 && finder.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 300));
      }
      await env.settle(tester, animating: true);
    }

    displayTest('manual music: Me, Edit, Notes, references, no likes/Play', (
      tester,
    ) async {
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          title: 'My song',
          kind: PublishedWorkKind.musicVideo,
          contentType: 'music',
          localFile: 'song.mp3',
          tags: const ['character:okami', 'wolf'],
          description: 'A song I made',
        ),
      );
      final ManualPublishedWork entry = (await repository.getManualPublished(
        id,
      ))!;
      await pumpDetail(
        tester,
        CreatorManualDetailPage(entry: entry, repository: repository),
      );
      await scrollTo(tester, find.text('Me'));
      await env.settle(tester, animating: true);
      expect(find.text('Me'), findsWidgets);
      expect(find.text('Edit'), findsWidgets);
      expect(find.text('Save to Multimedia'), findsNothing);
      expect(find.text('Play'), findsNothing);
      await scrollTo(tester, find.text('Notes'));
      await env.settle(tester, animating: true);
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('New note'), findsOneWidget);
      expect(find.textContaining('Comments'), findsNothing);
      await scrollTo(tester, find.text('From the artist'));
      await env.settle(tester, animating: true);
      expect(find.text('Add references'), findsOneWidget);
      expect(find.text('Create new'), findsOneWidget);
      await scrollTo(tester, find.byType(TagCard));
      await env.settle(tester, animating: true);
      expect(find.byType(TagCard), findsWidgets);
      expect(find.text('Pool'), findsNothing);
      expect(find.text('Parent'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    displayTest('published link: artist + likes; folder: Pool/Parent', (
      tester,
    ) async {
      final int id = await repository.insertManualPublished(
        ManualPublishedWork(
          title: 'Published song',
          kind: PublishedWorkKind.musicVideo,
          contentType: 'music',
          host: 'derpibooru.org',
          postId: 123,
          url: 'https://derpibooru.org/images/123',
          tags: const ['wolf'],
        ),
      );
      final int siblingId = await repository.insertManualPublished(
        ManualPublishedWork(
          title: 'Sibling song',
          kind: PublishedWorkKind.musicVideo,
          contentType: 'music',
          thumbnailUrl: 'https://example.com/sibling.jpg',
        ),
      );
      await SectionFoldersStore.add(
        SectionFolder(
          id: 'folder-409',
          section: publishedFolderSection(PublishedWorkKind.musicVideo),
          title: 'My album',
          itemIds: ['$id', '$siblingId', '999'],
        ),
      );
      final ManualPublishedWork entry = (await repository.getManualPublished(
        id,
      ))!;
      await pumpDetail(
        tester,
        CreatorManualDetailPage(
          entry: entry,
          repository: repository,
          linkResolver: _FakeResolver(_post()),
        ),
      );
      expect(find.text('duncan_eddie'), findsWidgets);
      expect(find.text('42'), findsWidgets);
      expect(find.text('7'), findsWidgets);
      expect(find.text('Edit'), findsWidgets);
      expect(find.text('Save to Multimedia'), findsNothing);
      await scrollTo(tester, find.text('Parent'));
      await env.settle(tester, animating: true);
      expect(find.text('Parent'), findsOneWidget);
      expect(find.text('Children'), findsOneWidget);
      // §419: real sibling title/thumbnail, never the
      // folder/post id; deleted ids paint nothing.
      expect(find.text('Sibling song'), findsOneWidget);
      expect(find.text('$siblingId'), findsNothing);
      expect(find.text('999'), findsNothing);
      expect(find.byType(Image), findsWidgets);
      await scrollTo(tester, find.text('Pool'));
      await env.settle(tester, animating: true);
      expect(find.text('Pool'), findsOneWidget);
      expect(find.text('My album'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
