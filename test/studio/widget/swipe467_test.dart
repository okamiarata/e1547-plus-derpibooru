import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  group('§467 creator swipe siblings', () {
    test('NSFW hidden keeps only the tapped NSFW element', () {
      final StudioRepository repository = StudioRepository(
        database: AppDatabase(NativeDatabase.memory()),
      );
      CreatorDetailSibling manual(int id, {bool nsfw = false}) =>
          CreatorDetailSibling.manual(
            entry: ManualPublishedWork(id: id, title: 'w$id', nsfw: nsfw),
            repository: repository,
          );
      final List<CreatorDetailSibling> siblings = [
        manual(1),
        manual(2, nsfw: true),
        manual(3, nsfw: true),
        manual(4),
      ];
      nsfwHiddenSwitch.value = true;
      addTearDown(() => nsfwHiddenSwitch.value = false);
      final swipe = creatorSwipeSiblings(siblings, 2);
      expect(swipe.siblings.map((s) => s.swipeKey), [
        'manual:1',
        'manual:3',
        'manual:4',
      ]);
      expect(swipe.index, 1);
      nsfwHiddenSwitch.value = false;
      expect(creatorSwipeSiblings(siblings, 2).siblings.length, 4);
    });
  });

  group('§467 Creator gallery swipe', () {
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

    displayTest('swipe moves to the next Creator element', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final List<ManualPublishedWork> entries = [];
      for (final String title in ['First work', 'Second work']) {
        final int id = await repository.insertManualPublished(
          ManualPublishedWork(
            title: title,
            kind: PublishedWorkKind.musicVideo,
            contentType: 'music',
            localFile: '$title.mp3',
          ),
        );
        entries.add((await repository.getManualPublished(id))!);
      }
      await tester.pumpWidget(
        env.app(
          CreatorDetailGallery(
            siblings: [
              for (final ManualPublishedWork entry in entries)
                CreatorDetailSibling.manual(
                  entry: entry,
                  repository: repository,
                ),
            ],
            initialIndex: 0,
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.textContaining('First work'), findsWidgets);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 800);
      await env.settle(tester, animating: true);
      expect(find.textContaining('Second work'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    displayTest('list gallery swipes between posts', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Post post(int id, String description) => Post(
        id: id,
        file: 'https://example.com/$id.jpg',
        sample: null,
        preview: null,
        width: 400,
        height: 400,
        ext: 'jpg',
        size: 10,
        variants: null,
        tags: const {
          'artist': ['someone'],
        },
        uploaderId: 1,
        uploaderName: 'someone',
        createdAt: DateTime(2026, 12, 15),
        updatedAt: null,
        score: 1,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: description,
        sources: const [],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: false,
          children: [],
        ),
      );
      await tester.pumpWidget(
        env.app(
          PostListDetailGallery(
            posts: [post(1, 'First post'), post(2, 'Second post')],
            initialIndex: 0,
          ),
          providers: [Provider<AppStorage>.value(value: storage)],
        ),
      );
      await env.settle(tester, animating: true);
      expect(find.textContaining('First post'), findsWidgets);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 800);
      await env.settle(tester, animating: true);
      expect(find.textContaining('Second post'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
