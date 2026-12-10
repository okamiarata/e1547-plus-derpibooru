import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async => env = await TestEnvironment.start());

  tearDown(() => env.dispose());

  Future<void> show(WidgetTester tester, Post post) => tester.pumpWidget(
    env.app(
      Scaffold(
        body: PostTileOverlay(post: post, child: const Text('image')),
      ),
    ),
  );

  Future<void> page(WidgetTester tester, Post post) => tester.pumpWidget(
    env.app(
      Scaffold(
        body: PostImageOverlay(
          post: post,
          builder: (context) => const Text('image'),
        ),
      ),
    ),
  );

  displayTest(
    'a tile marks a post it cannot show with an icon for the reason',
    (tester) async {
      final Post shown = samplePost(file: 'https://e621.example/full.jpg');

      await show(tester, shown);
      expect(find.text('image'), findsOneWidget);

      await show(tester, shown.copyWith(isDeleted: true));
      expect(find.byIcon(Icons.delete), findsOneWidget);
      expect(find.text('image'), findsNothing);

      await show(tester, shown.copyWith(file: null));
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.text('image'), findsNothing);

      // Reading posts have no image file by design: the tile
      // shows their cover/profile/source visual, never the
      // unavailable placeholder.
      await show(
        tester,
        shown.copyWith(file: null, sample: null, preview: null, ext: 'txt'),
      );
      expect(find.text('image'), findsOneWidget);
      expect(find.byIcon(Icons.lock), findsNothing);
      expect(find.byIcon(Icons.hide_image_outlined), findsNothing);

      // A censored post on another source can still carry sample
      // and preview URLs; thumbnail presence alone must not expose it.
      await show(
        tester,
        shown.copyWith(
          file: null,
          sample: 'https://e621.example/sample.jpg',
          preview: 'https://e621.example/preview.jpg',
        ),
      );
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.text('image'), findsNothing);

      // Web-only (Flash/3D/PDF): the thumbnail stays, with a
      // planet sign in its corner (PostImageTag), not an icon
      // replacing it.
      await show(tester, shown.copyWith(ext: 'swf'));
      expect(find.byIcon(Icons.open_in_new), findsNothing);
      expect(find.text('image'), findsOneWidget);
    },
  );

  displayTest('the post page marks a post it cannot show with the icon its '
      'tile has', (tester) async {
    final Post shown = samplePost(file: 'https://e621.example/full.jpg');

    await page(tester, shown.copyWith(file: null, isDeleted: true));
    expect(find.byIcon(Icons.delete), findsOneWidget);
    expect(find.text('Post was deleted'), findsOneWidget);

    await page(tester, shown.copyWith(file: null));
    expect(find.byIcon(Icons.lock), findsOneWidget);
    expect(find.text('Post is unavailable'), findsOneWidget);

    await page(
      tester,
      shown.copyWith(
        file: null,
        sample: 'https://e621.example/sample.jpg',
        preview: 'https://e621.example/preview.jpg',
      ),
    );
    expect(find.byIcon(Icons.lock), findsOneWidget);
    expect(find.text('Post is unavailable'), findsOneWidget);
    expect(find.text('image'), findsNothing);

    await page(tester, shown.copyWith(ext: 'swf'));
    expect(find.byIcon(Icons.open_in_new), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
  });

  group('FurAffinity', () {
    setUp(() async {
      await env.dispose();
      env = await TestEnvironment.start(host: 'https://furaffinity.net');
    });

    displayTest(
      'a FurAffinity list post shows its thumbnail without a full file',
      (tester) async {
        const String thumb = 'https://t.facdn.net/thumb.jpg';
        final Post listPost = samplePost().copyWith(
          file: null,
          sample: thumb,
          preview: thumb,
          width: 400,
          height: 200,
          size: 0,
        );

        await show(tester, listPost);
        expect(find.text('image'), findsOneWidget);
        expect(find.byIcon(Icons.hide_image_outlined), findsNothing);
        expect(find.byIcon(Icons.lock), findsNothing);

        await page(tester, listPost);
        expect(find.text('image'), findsOneWidget);
        expect(find.text('Post is unavailable'), findsNothing);

        await show(tester, listPost.copyWith(sample: null, preview: null));
        expect(find.byIcon(Icons.lock), findsOneWidget);
        expect(find.text('image'), findsNothing);

        await page(tester, listPost.copyWith(sample: null, preview: null));
        expect(find.text('Post is unavailable'), findsOneWidget);
        expect(find.text('image'), findsNothing);

        await show(tester, listPost.copyWith(isDeleted: true));
        expect(find.byIcon(Icons.delete), findsOneWidget);
        expect(find.text('image'), findsNothing);

        await page(tester, listPost.copyWith(isDeleted: true));
        expect(find.text('Post was deleted'), findsOneWidget);
        expect(find.text('image'), findsNothing);
      },
    );
  });
}
