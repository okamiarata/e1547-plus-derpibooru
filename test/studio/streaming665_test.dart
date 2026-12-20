import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §665 Manage multimedia account: Streaming accounts
/// work like Gallery accounts inside Multimedia —
/// guest/sign-in per source, streaming-only results by
/// default, personal folder only on explicit send.
void main() {
  StreamingSource source(
    StreamingSourceKind kind, {
    String secret = '',
    String username = '',
    String baseUrl = 'https://example.com',
  }) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: baseUrl,
    secret: secret,
    username: username,
  );

  test('§665 guest where public, own-server where server', () {
    expect(streamingGuestAllowed(source(StreamingSourceKind.picarto)), isTrue);
    // §741 supersedes: Twitch forces sign-in, no guest.
    expect(streamingGuestAllowed(source(StreamingSourceKind.twitch)), isFalse);
    expect(streamingGuestAllowed(source(StreamingSourceKind.kick)), isTrue);
    expect(streamingGuestAllowed(source(StreamingSourceKind.youtube)), isTrue);
    expect(
      streamingSignInKind(source(StreamingSourceKind.jellyfin)),
      StreamingSignInKind.ownServer,
    );
    expect(
      streamingSignInKind(source(StreamingSourceKind.navidrome)),
      StreamingSignInKind.ownServer,
    );
    expect(
      streamingSignInKind(source(StreamingSourceKind.anivexa)),
      StreamingSignInKind.ownServer,
    );
    expect(streamingSessionLabel(source(StreamingSourceKind.picarto)), 'Guest');
    expect(
      streamingSessionLabel(
        source(StreamingSourceKind.twitch, secret: 'token'),
      ),
      'Signed in',
    );
  });

  test('§665 OAuth authorize URLs use public clients', () {
    expect(twitchOAuthAuthorizeUrl(), contains(twitchOAuthClientId));
    expect(twitchOAuthAuthorizeUrl(), contains('localhost'));
    expect(twitchOAuthAuthorizeUrl(), isNot(contains('okamiarata.xyz')));
    expect(
      picartoOAuthAuthorizeUrl(codeChallenge: 'abc'),
      contains(picartoOAuthClientId),
    );
    expect(
      kickOAuthAuthorizeUrl(redirectUri: null, codeChallenge: 'abc'),
      isNull,
    );
  });

  test('§665 streaming shows only video/live by default', () {
    const StreamingEntry video = StreamingEntry(
      title: 'Live',
      url: 'https://example.com/live',
    );
    const StreamingEntry audio = StreamingEntry(
      title: 'Song',
      url: 'https://example.com/song.mp3',
      mediaKind: PlaylistMediaKind.audio,
    );
    const StreamingEntry folder = StreamingEntry(
      title: 'Shows',
      url: 'https://example.com/shows',
      isFolder: true,
    );
    const StreamingEntry nsfw = StreamingEntry(
      title: 'Adult live',
      url: 'https://example.com/adult',
      nsfw: true,
    );
    expect(streamingEntryVisible(video, hideNsfw: true), isTrue);
    expect(streamingEntryVisible(audio, hideNsfw: false), isFalse);
    expect(streamingEntryVisible(folder, hideNsfw: true), isTrue);
    expect(streamingEntryVisible(nsfw, hideNsfw: true), isFalse);
    expect(streamingEntryVisible(nsfw, hideNsfw: false), isTrue);
  });

  test('§665 modes honest: follows only Twitch signed in', () {
    expect(
      streamingModesFor(source(StreamingSourceKind.picarto)),
      isNot(contains(StreamingBrowseMode.follows)),
    );
    expect(
      streamingModesFor(source(StreamingSourceKind.twitch)),
      isNot(contains(StreamingBrowseMode.follows)),
    );
    expect(
      streamingModesFor(
        source(StreamingSourceKind.twitch, secret: 'token', username: '12345'),
      ),
      contains(StreamingBrowseMode.follows),
    );
  });

  test('§665 personal copy only explicit, sanitized origin', () {
    final StreamingSource picarto = source(
      StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv/explore/stream',
    );
    const StreamingEntry entry = StreamingEntry(
      title: 'Channel — Live',
      url: 'https://picarto.tv/channel?token=secret123',
      thumbnailUrl: 'https://example.com/thumb.jpg',
    );
    final PlaylistItem? item = streamingPersonalItem(entry, source: picarto);
    expect(item, isNotNull);
    expect(item!.sourceHost, 'picarto.tv');
    expect(item.thumbnailUrl, 'https://example.com/thumb.jpg');
    expect(item.url, isNot(contains('secret123')));
    expect(item.isStreaming, isTrue);
    expect(
      streamingPersonalItem(
        const StreamingEntry(
          title: 'Secret',
          url: 'https://example.com/x?api_key=abc',
          secretUrl: true,
        ),
        source: picarto,
      ),
      isNull,
    );
  });
}
