import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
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

  Future<void> show(WidgetTester tester, PagingState<int, Post> state) =>
      tester.pumpWidget(
        env.app(
          Scaffold(
            body: TileLayout(
              child: CustomScrollView(
                slivers: [PostGridSliver(state: state, fetchNextPage: () {})],
              ),
            ),
          ),
        ),
      );

  displayTest('a grid loading its first page shows ghost tiles', (
    tester,
  ) async {
    await show(tester, PagingState<int, Post>(isLoading: true));

    expect(skeletons(find.byType(PostImageTile)), findsWidgets);
  });

  displayTest('a loaded grid shows its posts and no ghosts', (tester) async {
    await show(
      tester,
      PagingState<int, Post>(
        pages: [
          [samplePost(id: 7)],
        ],
        keys: const [1],
        hasNextPage: false,
      ),
    );

    expect(find.byType(PostImageTile), findsOneWidget);
    expect(skeletons(find.byType(PostImageTile)), findsNothing);
  });

  displayTest('§639 toggle switches grid to Pinterest masonry, persistent', (
    tester,
  ) async {
    await tester.pumpWidget(
      env.app(
        const Scaffold(
          appBar: PreferredSize(
            preferredSize: Size.fromHeight(kToolbarHeight),
            child: Row(children: [GalleryQuiltToggleButton()]),
          ),
          body: SizedBox(),
        ),
      ),
    );
    expect(env.settings.quilt.value, GridQuilt.square);
    expect(find.byIcon(Icons.dashboard), findsOneWidget);
    await tester.tap(find.byIcon(Icons.dashboard));
    await tester.pump();
    expect(env.settings.quilt.value, GridQuilt.vertical);
    expect(find.byIcon(Icons.grid_view), findsOneWidget);
    await tester.tap(find.byIcon(Icons.grid_view));
    await tester.pump();
    expect(env.settings.quilt.value, GridQuilt.square);
  });

  displayTest('§639 masonry tile keeps full aspect at column width', (
    tester,
  ) async {
    env.settings.quilt.value = GridQuilt.vertical;
    await show(
      tester,
      PagingState<int, Post>(
        pages: [
          [samplePost(id: 7, width: 100, height: 300)],
        ],
        keys: const [1],
        hasNextPage: false,
      ),
    );
    await tester.pump();
    final Size size = tester.getSize(find.byType(PostTile));
    // Full 1:3 proportion at the column width, strip and
    // bubbles still on the tile.
    expect(size.height, greaterThan(size.width * 2.5));
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
  });
}
