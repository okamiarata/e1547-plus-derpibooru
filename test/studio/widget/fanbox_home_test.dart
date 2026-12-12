import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FANBOX home: search on top, Follows/New/Recommended, '
      'Manage follows', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FanboxHomeBody())),
    );
    await tester.pump();
    // Search bar on top, Follows is the default section.
    expect(find.text('Search Creators and tags'), findsOneWidget);
    expect(find.text('Follows'), findsWidgets);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Recommended users'), findsOneWidget);
    expect(find.text('Manage follows'), findsOneWidget);
    expect(find.text('Users'), findsOneWidget);
    await tester.tap(find.text('Posts'));
    await tester.pump();
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('Search posts'), findsOneWidget);
    // No session in the test: follows error honestly in-column,
    // and Manage follows still opens explaining it.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Manage follows'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Manage follows'), findsWidgets);
  });

  testWidgets('subscribed creators show in dedicated Follows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FanboxHomeBody(
            loadSubscribedCreators: () async => const [
              FanboxCreator(
                creatorId: 'kaboozy',
                userId: '',
                name: 'Kaboozy',
                isFollowed: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Local subscription is in Follows (not only normal Feeds),
    // even with no FANBOX-account session in the test.
    expect(find.text('Kaboozy'), findsOneWidget);
    expect(find.text('Subscribed'), findsOneWidget);
    expect(find.text('Your FANBOX follows could not load'), findsNothing);
  });
}
