import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1414: Pony.fm is a Spotify-like brony music
// catalogue (tracks/albums/playlists on demand), so
// Multimedia Music — never Streaming mode nor Radio.
void main() {
  test('preset is Music with official URL and icon host', () {
    final matches = streamingPresets
        .where((preset) => preset.kind == StreamingSourceKind.ponyFm)
        .toList();
    expect(matches, hasLength(1));
    final preset = matches.single;
    expect(preset.name, 'Pony.fm');
    expect(preset.category, MultimediaSourceCategory.music);
    expect(preset.defaultUrl, 'https://pony.fm');
    expect(preset.faviconUrl, 'https://pony.fm');
    expect(preset.authOptions, ['none', 'web']);
    expect(preset.nsfw, isFalse);
    expect(preset.videoCompatibleStreaming, isFalse);
    expect(
      streamingPresets.where(
        (p) =>
            p.kind == StreamingSourceKind.ponyFm &&
            p.category == MultimediaSourceCategory.streaming,
      ),
      isEmpty,
    );
    expect(
      streamingPresets.where(
        (p) =>
            p.kind == StreamingSourceKind.ponyFm &&
            p.category == MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(multimediaModeCategories, contains(preset.category));
    expect(streamingModeCategories, isNot(contains(preset.category)));
  });

  test('guest source menu carries Hot/Favourites/Bookmarks (§1422)', () async {
    const source = StreamingSource(
      name: 'Pony.fm',
      kind: StreamingSourceKind.ponyFm,
      baseUrl: 'https://pony.fm',
    );
    expect(source.category, MultimediaSourceCategory.music);
    expect(streamingGuestAllowed(source), isTrue);
    expect(streamingSourceCanSignIn(source), isTrue);
    // §1422: guest browse is the real /tracks
    // catalogue (HAR), no longer one page card;
    // covered with a fake Dio in ponyfm1422_test.
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, containsAll(['Home', 'Hot', 'Favourites', 'Bookmarks']));
    expect(streamingLikeSyncsWithAccount(source), isFalse);
  });
}
