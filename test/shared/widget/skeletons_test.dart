import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

void main() {
  Future<void> show(WidgetTester tester, PagingState<int, String> state) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverSkeletonPaging<String>(
                  state: state,
                  fetchNextPage: () {},
                  ghost: (index) => 'ghost $index',
                  builder: (context, state, fetchNextPage) => SliverList.list(
                    children: [
                      for (final String item in state.items ?? const [])
                        Text(item),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  testWidgets('a list loading its first page is built from ghost items', (
    tester,
  ) async {
    await show(tester, PagingState<int, String>(isLoading: true));

    expect(skeletons(find.text('ghost 0')), findsOneWidget);
    expect(skeletons(find.text('ghost 11')), findsOneWidget);
  });

  testWidgets('a loaded list is built from its own items', (tester) async {
    await show(
      tester,
      PagingState<int, String>(
        pages: const [
          ['real'],
        ],
        keys: const [1],
      ),
    );

    expect(find.text('real'), findsOneWidget);
    expect(skeletons(find.text('real')), findsNothing);
    expect(find.text('ghost 0'), findsNothing);
  });

  testWidgets('a list loading a later page keeps its own items', (
    tester,
  ) async {
    await show(
      tester,
      PagingState<int, String>(
        pages: const [
          ['real'],
        ],
        keys: const [1],
        isLoading: true,
      ),
    );

    expect(find.text('real'), findsOneWidget);
    expect(skeletons(find.text('real')), findsNothing);
  });

  testWidgets('drawer paints inside a page skeleton (§132)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NavigationProvider(
          destinations: [
            NamedRouterDrawerDestination(
              name: 'Home section',
              path: '/',
              builder: (context) => const SizedBox(),
            ),
          ],
          drawerHeader: (context) => const Text('Local user'),
          child: const SkeletonPage(
            child: Scaffold(drawer: RouterDrawer(), body: Text('ghost page')),
          ),
        ),
      ),
    );
    final ScaffoldState scaffold = tester.state(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Local user'), findsOneWidget);
    expect(find.text('Home section'), findsOneWidget);
    // Kept out of the skeleton: Skeleton.keep wraps the
    // drawer, so its local chrome paints as-is.
    expect(find.byWidgetPredicate((w) => w is Skeleton), findsWidgets);
    expect(skeletons(find.text('ghost page')), findsOneWidget);
  });
}
