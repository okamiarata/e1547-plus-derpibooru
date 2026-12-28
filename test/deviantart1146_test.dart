import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1146 (Okami 2026-12-28 12:24 CST, DeviantArt PC): the
/// embedded engine painted its white "Redirection to URL with
/// a scheme that is not HTTP(S)" error page for the captured
/// fluffyhoof:// callback, Confirm lit over it, and
/// confirming reported the sign-in cancelled.
void main() {
  test('DeviantArt callback is captured, never loaded', () {
    final Uri callback = Uri.parse(
      'fluffyhoof://oauth/deviantart?code=x&state=y',
    );
    expect(
      oauthDesktopNavigationDecision(
        callback,
        isCallback: isDeviantArtOAuthCallback,
      ),
      OAuthDesktopNavigation.captureCallback,
    );
    expect(oauthWebViewMayLoad(callback), isFalse);
  });

  test('refused app scheme never triggers hijack relaunch', () {
    expect(
      refusedNavigationNeedsVerify(
        Uri.parse('fluffyhoof://oauth/deviantart?code=x'),
      ),
      isFalse,
    );
    expect(refusedNavigationNeedsVerify(Uri.parse('intent://scan')), isFalse);
    expect(
      refusedNavigationNeedsVerify(Uri.parse('https://best.aliexpress.com/')),
      isTrue,
    );
  });

  testWidgets('captured panel replaces the engine error page', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: OAuthCallbackCapturedPanel())),
    );
    expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    expect(find.textContaining('Confirm session'), findsOneWidget);
    expect(find.textContaining('Redirection'), findsNothing);
  });
}
