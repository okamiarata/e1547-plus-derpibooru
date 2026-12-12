import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FANBOX home: search on top, Follows/Subscribed/New/Recommended, '
      'Manage follows', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FanboxHomeBody())),
    );
    await tester.pump();
    // Search bar on top, Follows is the default section.
    expect(find.text('Search Creators and tags'), findsOneWidget);
    expect(find.text('Follows'), findsWidgets);
    expect(find.text('Subscribed'), findsOneWidget);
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

  testWidgets('subscribed creators get their own section, not Follows', (
    tester,
  ) async {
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
    // Follows is only real account follows: the local
    // subscription does not stand in for it there
    // (phone 2026-12-12).
    expect(find.text('Kaboozy').hitTestable(), findsNothing);
    // The local subscription lives in its own Subscribed
    // section, even with no FANBOX-account session.
    await tester.tap(find.text('Subscribed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Kaboozy').hitTestable(), findsOneWidget);
    // Tab, column title and the creator's own chip.
    expect(find.text('Subscribed'), findsNWidgets(3));
    // Flush the guest Recommended read's timers (§156 it
    // starts immediately, not behind Follows/New).
    await tester.pump(const Duration(seconds: 60));
  });

  testWidgets('switching to Posts with a query searches posts, '
      'never drops back to Follows (§156)', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FanboxHomeBody())),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'furry');
    await tester.tap(find.text('Posts'));
    await tester.pump();
    // Feed scope filters the followed feed locally, so the
    // result area is deterministic without a session.
    await tester.tap(find.text('Feed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('No posts in your feed match'), findsOneWidget);
    expect(find.text('Manage follows'), findsNothing);
    await tester.pump(const Duration(seconds: 60));
  });
}
