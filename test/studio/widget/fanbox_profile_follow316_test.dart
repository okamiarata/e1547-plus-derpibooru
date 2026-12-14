import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §316 (Okami 2026-12-13): follow from the FANBOX creator
/// profile (the person-add icon on top) uses the same §312
/// live-session write as like/Recommended/search. Following
/// flips only after a real answer and survives rebuilds; a
/// real session failure offers Sign in, never the generic
/// "connect the session in Edit account" dead end. Unfollow
/// has no verified endpoint: already-following opens FANBOX.
void main() {
  const FanboxCreator creator = FanboxCreator(
    creatorId: 'complextree',
    userId: '42',
    name: 'ComplexTree',
  );

  testWidgets('profile follow flips to Following after success', (
    tester,
  ) async {
    FanboxCreator? followed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              FanboxProfileFollowButton(
                creator: creator,
                onFollow: (c) async => followed = c,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.person_add), findsOneWidget);
    await tester.tap(find.byIcon(Icons.person_add));
    await tester.pumpAndSettle();
    expect(followed?.creatorId, 'complextree');
    expect(find.byIcon(Icons.how_to_reg), findsOneWidget);
    final IconButton button = tester.widget(
      find.ancestor(
        of: find.byIcon(Icons.how_to_reg),
        matching: find.byType(IconButton),
      ),
    );
    expect(button.tooltip, 'Following on FANBOX — open FANBOX to unfollow');
    // State survives a rebuild with the same (stale) creator.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              FanboxProfileFollowButton(
                creator: creator,
                onFollow: (c) async {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.how_to_reg), findsOneWidget);
  });

  testWidgets('profile follow session failure offers Sign in', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              FanboxProfileFollowButton(
                creator: creator,
                onFollow: (c) async => throw const FanboxSessionException(
                  'FANBOX could not follow creators with the '
                  'connected website session.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.person_add));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('could not follow creators'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    // Still not following: no fake state.
    expect(find.byIcon(Icons.person_add), findsOneWidget);
  });
}
