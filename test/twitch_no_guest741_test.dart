import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §741: Twitch forces sign-in (Okami, on device) — no
/// guest mode in Add/Manage/Edit or the sources menu,
/// like FurAffinity. Saved guest Twitch sources migrate
/// to Sign in required without being deleted. Sisters
/// whose public side really loads keep guest.
void main() {
  StreamingSource source(
    StreamingSourceKind kind, {
    String secret = '',
    String authKind = 'none',
  }) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: 'https://example.com',
    secret: secret,
    authKind: authKind,
  );

  test('§741 Twitch preset offers no guest', () {
    final preset = streamingPresets.firstWhere(
      (p) => p.kind == StreamingSourceKind.twitch,
    );
    expect(preset.authOptions, isNot(contains('none')));
    expect(preset.authOptions, containsAll(<String>['web', 'oauth']));
    expect(preset.allowsCreator, isFalse);
  });

  test('§741 saved guest Twitch asks sign-in, not deleted', () {
    final guest = source(StreamingSourceKind.twitch);
    expect(streamingGuestAllowed(guest), isFalse);
    expect(
      streamingSignInKind(guest),
      StreamingSignInKind.accountRequired,
    );
    expect(streamingSessionLabel(guest), 'Sign in required');
    expect(streamingSessionActions(guest), [
      StreamingSessionAction.signIn,
    ]);
    // Disconnect never lands back on guest.
    final signed = source(
      StreamingSourceKind.twitch,
      secret: 'token',
      authKind: 'oauth',
    );
    final disconnected = disconnectedStreamingSource(signed);
    expect(disconnected.isSignedIn, isFalse);
    expect(disconnected.authKind, isNot('none'));
    expect(streamingSessionLabel(disconnected), 'Sign in required');
  });

  test('§741 sisters with real public side keep guest', () {
    for (final kind in [
      StreamingSourceKind.picarto,
      StreamingSourceKind.kick,
      StreamingSourceKind.youtube,
      StreamingSourceKind.tiktok,
      StreamingSourceKind.bilibili,
      StreamingSourceKind.anikoto,
      StreamingSourceKind.hentaila,
    ]) {
      expect(streamingGuestAllowed(source(kind)), isTrue, reason: '$kind');
      expect(streamingSessionLabel(source(kind)), 'Guest', reason: '$kind');
    }
  });
}
