import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:e1547/studio/widget/streaming_sources.dart'
    show streamingSessionLabel, streamingWebSessionTarget;
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1045 (Okami 2026-12-25 21:28 CST): HentaiDB in
  // Streaming asked for an API key. §1038/§1009 guest
  // only: no account, website session or API key.
  StreamingSource stale() => const StreamingSource(
    name: 'okamiarata',
    kind: StreamingSourceKind.hentaiDb,
    baseUrl: 'https://hentaidb.xyz',
    username: 'okamiarata',
    secret: 'stale',
    authKind: 'api-key',
    nsfw: true,
  );

  test('stale saved credential never resurrects sign-in', () {
    final source = stale();
    expect(streamingSourceGuestOnly(source), isTrue);
    expect(streamingSourceCanSignIn(source), isFalse);
    expect(streamingSessionActions(source), isEmpty);
    expect(streamingSessionLabel(source), 'Guest');
    expect(streamingWebSessionTarget(source), isNull);
    final cleared = disconnectedStreamingSource(source);
    expect(cleared.username, isEmpty);
    expect(cleared.secret, isEmpty);
    expect(cleared.authKind, 'none');
  });

  test('sisters with real sign-in stay intact', () {
    const hanime = StreamingSource(
      name: 'Hanime',
      kind: StreamingSourceKind.hanime,
      baseUrl: 'https://hanime.tv',
      nsfw: true,
    );
    expect(streamingSourceGuestOnly(hanime), isFalse);
    expect(streamingSourceCanSignIn(hanime), isTrue);
    expect(streamingSessionActions(hanime), [StreamingSessionAction.signIn]);
  });

  test('every Streaming entry point is gated', () {
    final widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(
      widget,
      contains('if (!streamingSourceCanSignIn(source)) return null;'),
    );
    expect(widget, contains('if (streamingSourceCanSignIn(source))'));
    expect(widget, contains('if (streamingSourceCanSignIn(_source))'));
    expect(widget, contains('streamingSourceGuestOnly(current)'));
    expect(widget, contains("authKind: guestOnly ? 'none' : current.authKind"));
    final client = File('lib/post/data/hentaidb.dart').readAsStringSync();
    expect(client, contains('websiteDocumentReader'));
    expect(client, contains('websiteJsonFetcher'));
    expect(client, contains('leg=hidden'));
    expect(client, contains('leg=api-hidden'));
  });
}
// §1045 manga face: hidden guest leg wiring is asserted
// in the entry-point test via hentaidb.dart below.
