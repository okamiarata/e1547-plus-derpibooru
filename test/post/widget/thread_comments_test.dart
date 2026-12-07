import 'package:e1547/post/post.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';
import '../../_support/posts.dart';

/// Phone batch B: the Bluesky thread (and Twitter/Reddit by
/// the same pattern) is a comments list, not a post grid.
/// Text-only replies render text only — no empty image
/// placeholder tile — and media opens the Gallery viewer.
void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async => env = await TestEnvironment.start());
  tearDown(() => env.dispose());

  ThreadCommentEntry entry({
    required String author,
    required String body,
    Post? media,
    bool isOriginal = false,
  }) => ThreadCommentEntry(
    authorName: author,
    body: body,
    createdAt: DateTime.utc(2026, 12),
    mediaPost: media,
    isOriginal: isOriginal,
  );

  displayTest('text-only replies show text, no grid, no placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        ThreadCommentsPage(
          post: samplePost(),
          loader: () async => [
            entry(author: 'Artist', body: 'root post', isOriginal: true),
            entry(author: 'Fan', body: 'just words, no image'),
            entry(author: 'Fan Two', body: 'more words'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Comments'), findsOneWidget);
    expect(find.text('root post'), findsOneWidget);
    expect(find.text('just words, no image'), findsOneWidget);
    expect(find.text('more words'), findsOneWidget);
    expect(find.byType(GridView), findsNothing);
    expect(find.byType(PostImageTile), findsNothing);
    expect(find.byType(PostTile), findsNothing);
  });

  displayTest('media entry shows media and tap opens Gallery viewer', (
    tester,
  ) async {
    final Post media = samplePost(
      id: 7,
      file: 'https://cdn.example/full.jpg',
      preview: 'https://cdn.example/thumb.jpg',
      width: 800,
      height: 600,
    );
    await tester.pumpWidget(
      env.app(
        ThreadCommentsPage(
          post: samplePost(),
          loader: () async => [
            entry(author: 'Artist', body: 'with art', media: media),
          ],
        ),
        // PostFullscreenFrame reads the app bar overlay style
        // the real app theme always sets.
        theme: ThemeData(
          appBarTheme: const AppBarTheme(
            systemOverlayStyle: SystemUiOverlayStyle.light,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('with art'), findsOneWidget);
    expect(find.byType(PostImageTile), findsOneWidget);
    expect(find.byType(GridView), findsNothing);

    await tester.tap(find.byType(PostImageTile));
    // The fullscreen image load indicator animates forever
    // with the no-image cache: pump fixed frames instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PostFullscreen), findsOneWidget);
  });
}
