import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

void main() {
  setUpAll(initializeTestApp);

  test('furAffinityThumbnailDate reads the Posted time from the thumb', () {
    final int ts =
        DateTime.now()
            .subtract(const Duration(hours: 2))
            .millisecondsSinceEpoch ~/
        1000;
    expect(
      furAffinityThumbnailDate('https://t.furaffinity.net/123@200-$ts.jpg'),
      DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true),
    );
    expect(furAffinityThumbnailDate('https://example.com/x.jpg'), isNull);
    expect(furAffinityThumbnailDate(null), isNull);
  });

  displayTest(
    'a FurAffinity list post paints in Timeline format with its real date',
    (tester) async {
      final TestEnvironment env = await TestEnvironment.start(
        host: 'https://www.furaffinity.net',
      );
      final int ts =
          DateTime.now()
              .subtract(const Duration(hours: 2, minutes: 30))
              .millisecondsSinceEpoch ~/
          1000;
      final String thumb = 'https://t.furaffinity.net/123@200-$ts.jpg';
      final Post post = Post(
        id: 123,
        file: null,
        sample: thumb,
        preview: thumb,
        width: 400,
        height: 300,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: 0,
        uploaderName: 'someartist',
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: 'A watched submission',
        sources: const ['https://www.furaffinity.net/view/123/'],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      );
      await tester.pumpWidget(
        env.app(
          Scaffold(
            body: SingleChildScrollView(
              child: ImageCacheSizeProvider.none(
                child: PostFeedTile(post: post),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Timeline format: author, relative date, title, image, actions.
      expect(find.textContaining('someartist'), findsWidgets);
      expect(find.textContaining('A watched submission'), findsOneWidget);
      expect(find.textContaining('2 hours ago'), findsWidgets);
      expect(find.textContaining('years ago'), findsNothing);
      expect(find.byIcon(Icons.comment), findsOneWidget);
      expect(find.byIcon(Icons.share), findsOneWidget);
      // Full-width image asks for the @600 detail thumb stand-in.
      expect(
        tester.widget<PostImageTile>(find.byType(PostImageTile)).size,
        PostImageSize.file,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () =>
            env.dispose().timeout(const Duration(seconds: 5), onTimeout: () {}),
      );
    },
  );

  displayTest('TimedText hides the unknown epoch date', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimedText(
            created: DateTime.fromMillisecondsSinceEpoch(0),
            child: const Text('author'),
          ),
        ),
      ),
    );
    expect(find.text('author'), findsOneWidget);
    expect(find.textContaining('ago'), findsNothing);
  });
}
