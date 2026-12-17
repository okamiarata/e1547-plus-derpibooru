import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §621 (Okami, FurAffinity Music 2026-12-16): browser
/// check error showed only Retry with instructions to go
/// sign in elsewhere. §622: inside the opened Multimedia
/// source there was no button to change source.
void main() {
  test('§621 FurAffinity browser-check error needs Sign in', () {
    expect(
      sessionErrorNeedsSignIn(
        'FurAffinity asked for a browser check. Sign in on the '
        'website again to refresh it: open this account, tap '
        'Edit, then "Website session", and sign in (tick '
        '"Remember me").',
      ),
      isTrue,
    );
    expect(sessionErrorNeedsSignIn('Connection timed out.'), isFalse);
  });

  testWidgets('§621 grey alert: Retry beside Sign in', (tester) async {
    bool retried = false;
    bool signedIn = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SessionErrorCard(
            title: 'Could not load furaffinity.net',
            message: 'FurAffinity asked for a browser check.',
            onRetry: () => retried = true,
            onSignIn: () => signedIn = true,
          ),
        ),
      ),
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    // Same row, side by side.
    expect(
      tester.getCenter(find.text('Retry')).dy,
      closeTo(tester.getCenter(find.text('Sign in')).dy, 1),
    );
    expect(
      tester.getCenter(find.text('Retry')).dx,
      lessThan(tester.getCenter(find.text('Sign in')).dx),
    );
    await tester.tap(find.text('Retry'));
    await tester.tap(find.text('Sign in'));
    expect(retried, isTrue);
    expect(signedIn, isTrue);
  });

  testWidgets('§622 sources button for the opened source', (tester) async {
    const Identity identity = Identity(
      id: 621,
      host: 'https://www.furaffinity.net',
      username: 'okami',
      headers: null,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          appBar: null,
          body: Align(
            alignment: Alignment.topRight,
            child: MultimediaSourcesButton(
              category: MultimediaSourceCategory.music,
              identity: identity,
              replaceCurrent: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Sources'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
  });
}
