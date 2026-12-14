import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FANBOX home §315: New first/default, then Recommended, '
      'Subscribed, Follows; Manage follows inside Follows', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: FanboxHomeBody())),
    );
    await tester.pump();
    // Search bar on top; exact tab order New →
    // Recommended users → Subscribed → Follows.
    expect(find.text('Search Creators and tags'), findsOneWidget);
    Finder tabText(String text) =>
        find.descendant(of: find.byType(TabBar), matching: find.text(text));
    final double newX = tester.getTopLeft(tabText('New')).dx;
    final double recommendedX = tester
        .getTopLeft(tabText('Recommended users'))
        .dx;
    final double subscribedX = tester.getTopLeft(tabText('Subscribed')).dx;
    final double followsX = tester.getTopLeft(tabText('Follows')).dx;
    expect(newX, lessThan(recommendedX));
    expect(recommendedX, lessThan(subscribedX));
    expect(subscribedX, lessThan(followsX));
    // New is the initial tab: its column is the visible
    // one, not Loading follows.
    expect(find.text('Manage follows').hitTestable(), findsNothing);
    expect(
      find.text('Loading your FANBOX follows…').hitTestable(),
      findsNothing,
    );
    expect(find.text('Users'), findsOneWidget);
    await tester.tap(find.text('Posts'));
    await tester.pump();
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);
    expect(find.text('Search posts'), findsOneWidget);
    await tester.tap(find.text('Users'));
    await tester.pump();
    // Manage follows lives inside the Follows tab.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(tabText('Follows'));
    await tester.pumpAndSettle();
    expect(find.text('Manage follows').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Manage follows').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Manage follows'), findsWidgets);
    await tester.pump(const Duration(seconds: 60));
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
      'never drops back to the tabs (§156)', (tester) async {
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
    expect(find.text('Manage follows').hitTestable(), findsNothing);
    await tester.pump(const Duration(seconds: 60));
  });
}
