import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester, HexagonState state) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: LoadMoreFooter(state: state)),
          ),
        ),
      );

  Finder mark() => find.descendant(
    of: find.byType(LoadMoreFooter),
    matching: find.byType(CustomPaint),
  );

  testWidgets('a failed load draws the hexagon broken with a crack', (
    tester,
  ) async {
    await show(tester, HexagonState.failed);
    const double s = 36 / 48;
    final Color error = ThemeData().colorScheme.error.withValues(alpha: 0.9);

    expect(
      mark(),
      paints
        ..path(color: error, strokeWidth: 3 * s)
        ..path(color: error, strokeWidth: 3 * s)
        ..path(
          color: error,
          strokeWidth: 2.5 * s,
          includes: const [Offset(16.2 * s, 33.4 * s)],
          excludes: const [Offset(24 * s, 24 * s)],
        ),
    );
  });

  Future<void> showList(
    WidgetTester tester,
    PagingState<int, String> state, {
    VoidCallback? onRetry,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PagedListView<int, String>(
          state: state,
          fetchNextPage: () {},
          builderDelegate: defaultPagedChildBuilderDelegate<String>(
            itemBuilder: (context, item, index) => Text(item),
            onRetry: onRetry,
            onError: const Text('Failed to load lines'),
            onEnd: const Text('No more lines'),
          ),
        ),
      ),
    ),
  );

  testWidgets('a list whose next page failed shows a retry under its items', (
    tester,
  ) async {
    int retries = 0;
    await showList(
      tester,
      PagingState<int, String>(
        pages: const [
          ['first'],
        ],
        keys: const [1],
        error: Exception('offline'),
      ),
      onRetry: () => retries++,
    );

    expect(find.text('first'), findsOneWidget);
    expect(find.text('Failed to load lines'), findsOneWidget);

    await tester.tap(find.text('Retry'));

    expect(retries, 1);
  });

  testWidgets('a list with no further pages shows its end under its items', (
    tester,
  ) async {
    await showList(
      tester,
      PagingState<int, String>(
        pages: const [
          ['first'],
        ],
        keys: const [1],
        hasNextPage: false,
      ),
    );

    expect(find.text('first'), findsOneWidget);
    expect(find.text('No more lines'), findsOneWidget);
  });

  group('§451 AutoLoadMoreFooter', () {
    testWidgets('short page loads automatically, no button', (tester) async {
      int loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                const ListTile(title: Text('one')),
                AutoLoadMoreFooter(onLoadMore: () => loads++),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(loads, 1);
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('far footer waits for scroll, then loads', (tester) async {
      int loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView.builder(
              itemCount: 101,
              itemBuilder: (context, index) => index == 100
                  ? AutoLoadMoreFooter(onLoadMore: () => loads++)
                  : SizedBox(height: 80, child: Text('item $index')),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(loads, 0);
      await tester.fling(find.byType(ListView), const Offset(0, -4000), 4000);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byType(AutoLoadMoreFooter), 400);
      await tester.pump();
      expect(loads, 1);
    });

    testWidgets('error stops auto-load and offers Retry', (tester) async {
      int loads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                AutoLoadMoreFooter(onLoadMore: () => loads++, error: 'boom'),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(loads, 0);
      await tester.tap(find.text('Retry'));
      expect(loads, 1);
    });
  });
}
