import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-app OAuth WebView navigation rules (SoFurry phone
/// evidence 2026-12-07: the authorize page bounced out to the
/// Android browser selector). The provider callback is
/// intercepted by the page; everything else either loads as a
/// web page inside the WebView or is refused visibly — never
/// handed to an external app.
void main() {
  test('web pages load inside the OAuth WebView', () {
    expect(
      oauthWebViewMayLoad(
        Uri.parse('https://developer.sofurry.com/oauth/authorize'),
      ),
      isTrue,
    );
    expect(
      oauthWebViewMayLoad(
        Uri.parse('https://www.deviantart.com/oauth2/authorize'),
      ),
      isTrue,
    );
    expect(oauthWebViewMayLoad(Uri.parse('about:blank')), isTrue);
  });

  test('app schemes never leave the OAuth WebView', () {
    expect(
      oauthWebViewMayLoad(Uri.parse('fluffyhoof://oauth/sofurry?code=x')),
      isFalse,
    );
    expect(
      oauthWebViewMayLoad(Uri.parse('fluffyhoof://oauth/deviantart?code=x')),
      isFalse,
    );
    expect(oauthWebViewMayLoad(Uri.parse('intent://scan')), isFalse);
    expect(
      oauthWebViewMayLoad(Uri.parse('mailto:someone@example.com')),
      isFalse,
    );
  });

  test('desktop navigation captures callback before it can be lost', () {
    expect(
      oauthDesktopNavigationDecision(
        Uri.parse('fluffyhoof://oauth/sofurry?code=x&state=y'),
        isCallback: isSoFurryOAuthCallback,
      ),
      OAuthDesktopNavigation.captureCallback,
    );
    expect(
      oauthDesktopNavigationDecision(
        Uri.parse('fluffyhoof://oauth/deviantart?code=x&state=y'),
        isCallback: isDeviantArtOAuthCallback,
      ),
      OAuthDesktopNavigation.captureCallback,
    );
    expect(
      oauthDesktopNavigationDecision(
        Uri.parse('https://sofurry.com/explore'),
        isCallback: isSoFurryOAuthCallback,
      ),
      OAuthDesktopNavigation.load,
    );
    expect(
      oauthDesktopNavigationDecision(
        Uri.parse('intent://scan'),
        isCallback: isSoFurryOAuthCallback,
      ),
      OAuthDesktopNavigation.refuse,
    );
  });

  test('OS scheme callback routes to the desktop Confirm page', () {
    oauthDesktopCallback.value = null;
    final Uri callback = Uri.parse('fluffyhoof://oauth/sofurry?code=x');
    expect(notifyDesktopOAuthCallback(callback), isTrue);
    expect(oauthDesktopCallback.value, callback);
    expect(
      notifyDesktopOAuthCallback(Uri.parse('https://sofurry.com/explore')),
      isFalse,
    );
    oauthDesktopCallback.value = null;
  });

  test('callbacks are recognized for interception', () {
    expect(
      isSoFurryOAuthCallback(Uri.parse('fluffyhoof://oauth/sofurry?code=x')),
      isTrue,
    );
    expect(
      isDeviantArtOAuthCallback(
        Uri.parse('fluffyhoof://oauth/deviantart?code=x'),
      ),
      isTrue,
    );
  });
}
