import 'dart:io';
import 'dart:math';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §676: Streaming sign-in stays in the embedded app
/// WebView (Okami tablet 2026-12-17: external browser
/// chooser), callback intercepted, checkmark confirms.
void main() {
  test('§676 authorize/callback matrix, no external flow', () {
    final pkce = streamingOAuthPkce(Random(7));
    expect(pkce.verifier.length, 64);
    expect(pkce.challenge, isNot('fluffyhoofs'));
    expect(pkce.state, isNotEmpty);

    final Uri? twitch = streamingOAuthAuthorizeUri(
      StreamingSourceKind.twitch,
      codeChallenge: pkce.challenge,
      state: pkce.state,
    );
    expect(twitch!.host, 'id.twitch.tv');
    expect(twitch.queryParameters['redirect_uri'], twitchOAuthRedirect);
    expect(
      streamingOAuthIsCallback(
        StreamingSourceKind.twitch,
        Uri.parse(
          'https://localhost:3000/oauth/twitch'
          '#access_token=tok&scope=user%3Aread%3Afollows',
        ),
      ),
      isTrue,
    );

    final Uri? picarto = streamingOAuthAuthorizeUri(
      StreamingSourceKind.picarto,
      codeChallenge: pkce.challenge,
      state: pkce.state,
    );
    expect(picarto!.host, 'oauth.picarto.tv');
    expect(picarto.queryParameters['code_challenge'], pkce.challenge);
    expect(
      streamingOAuthIsCallback(
        StreamingSourceKind.picarto,
        Uri.parse('https://api.picarto.tv/api/oauth2-callback?code=abc'),
      ),
      isTrue,
    );

    // Honest nulls: Kick callback pending, YouTube no
    // registered OAuth client — never external authorize.
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.kick,
      StreamingSourceKind.youtube,
    ]) {
      expect(
        streamingOAuthAuthorizeUri(
          kind,
          codeChallenge: pkce.challenge,
          state: pkce.state,
        ),
        isNull,
      );
    }
  });

  test('§676 credential extraction from intercepted callback', () {
    final twitch = streamingOAuthCredentialFromCallback(
      Uri.parse('https://localhost:3000/oauth/twitch#access_token=tok123'),
    );
    expect(twitch.token, 'tok123');
    final picarto = streamingOAuthCredentialFromCallback(
      Uri.parse('https://api.picarto.tv/api/oauth2-callback?code=xyz'),
    );
    expect(picarto.code, 'xyz');
    expect(picarto.token, isNull);
  });

  test('§676 sign-in surfaces never launch externally', () {
    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('showOAuthWebView'));
    expect(streaming, contains('Sign in inside FluffyHoofs'));
    expect(streaming, isNot(contains('launch(authorize')));
    expect(streaming, isNot(contains('Open sign-in page')));

    final String form = File(
      'lib/identity/widget/form.dart',
    ).readAsStringSync();
    expect(form, isNot(contains('launch(apiKeysUrl)')));
    expect(form, isNot(contains('launch(registrationUrl)')));

    final String webview = File(
      'lib/identity/widget/oauth_webview.dart',
    ).readAsStringSync();
    // Mobile/tablet capture waits for the checkmark too.
    expect(webview, contains('_captureCallback(uri)'));
    expect(webview, contains("context.tr('Confirm session')"));
  });

  test('§676 Twitch token/user ID and honest 401', () {
    final user = parseTwitchUser({
      'data': [
        {'id': '12345', 'login': 'okamiarata'},
      ],
    });
    expect(user!.id, '12345');
    expect(user.login, 'okamiarata');
    expect(parseTwitchUser({'data': []}), isNull);

    final String friendly = friendlySourceError(
      'DioException [bad response]: The status code of '
      '401 has the following meaning: ... '
      'validateStatus was configured to throw',
    );
    expect(friendly, contains('sign in again'));
    expect(friendly, isNot(contains('DioException')));
    expect(sessionErrorNeedsSignIn(friendly), isTrue);

    final String streaming = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(streaming, contains('does not use your password'));
    expect(streaming, contains('twitchValidateToken'));
    expect(streaming, contains('onSignIn:'));
    // Active source marks the sources button.
    expect(streaming, contains('networkFallback: true'));
    expect(streaming, contains('currentSource!.name'));
  });
}
