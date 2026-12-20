import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §732 (Okami 2026-12-19 20:16–20:18 CST): Streaming
/// sources edit on Gallery's Edit account page design
/// with Gallery's Sign in / Reconnect / Disconnect
/// buttons and the same sign-in process, adapted to
/// each source's real auth.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('§732 one shared account-page shell, no dialog', () {
    final String streaming = read('lib/studio/widget/streaming_sources.dart');
    final String gallery = read('lib/identity/widget/identity.dart');
    // Same component, not a lookalike copy.
    expect(streaming, contains('AccountPageShell('));
    expect(gallery, contains('AccountPageShell('));
    expect(streaming, contains("title: 'Edit account'"));
    expect(streaming, contains("title: 'Add account'"));
    expect(streaming, contains("title: 'Sign in'"));
    expect(streaming, isNot(contains('Edit multimedia account')));
    expect(streaming, isNot(contains('showEditStreamingSourceDialog')));
    expect(streaming, isNot(contains('showStreamingSignInDialog')));
  });

  test('§732 Sign in state: no session, real account', () {
    const StreamingSource kick = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
      authKind: 'none',
    );
    expect(streamingSessionActions(kick), [StreamingSessionAction.signIn]);
    const StreamingSource jellyfin = StreamingSource(
      name: 'Jellyfin',
      kind: StreamingSourceKind.jellyfin,
      baseUrl: 'https://jellyfin.example.net',
      authKind: 'pat',
    );
    expect(streamingSessionActions(jellyfin), [StreamingSessionAction.signIn]);
  });

  test('§732 Reconnect + Disconnect state: saved session', () {
    const StreamingSource kick = StreamingSource(
      name: 'Kick',
      kind: StreamingSourceKind.kick,
      baseUrl: 'https://kick.com',
      username: 'okamiarata',
      secret: 'session=abc',
      authKind: 'web',
    );
    expect(streamingSessionActions(kick), [
      StreamingSessionAction.reconnect,
      StreamingSessionAction.disconnect,
    ]);
    // Disconnect clears only the credential/session:
    // source and username stay, back to Sign in state.
    final StreamingSource disconnected = disconnectedStreamingSource(kick);
    expect(disconnected.secret, isEmpty);
    expect(disconnected.name, 'Kick');
    expect(disconnected.username, 'okamiarata');
    expect(disconnected.baseUrl, 'https://kick.com');
    expect(streamingSessionActions(disconnected), [
      StreamingSessionAction.signIn,
    ]);
  });

  test('§732 guest-only source honestly has no buttons', () {
    // A preset with no account at all: no invented
    // Sign in/Reconnect/Disconnect.
    final StreamingPreset guestOnly = streamingPresets.firstWhere(
      (preset) =>
          preset.authOptions.every((o) => o == 'none') &&
          streamingPresets
              .where((other) => other.kind == preset.kind)
              .every(
                (other) => other.authOptions.every((o) => o == 'none'),
              ),
    );
    final StreamingSource source = StreamingSource(
      name: guestOnly.name,
      kind: guestOnly.kind,
      baseUrl: guestOnly.defaultUrl,
      authKind: 'none',
    );
    expect(streamingSessionActions(source), isEmpty);
  });
}
