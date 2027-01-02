import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1426: Fluff Radio is a continuous furry web-radio
// station; Okami pasted MP3 + HLS mounts, direct MP3
// preloaded. Multimedia Radio — never Music/Streaming.
void main() {
  test('preset is Radio guest with MP3 URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Fluff Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(preset.defaultUrl, 'https://diffusion.fluffradio.com/live.mp3');
    expect(Uri.parse(preset.faviconUrl).host, 'diffusion.fluffradio.com');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Fluff Radio' &&
            preset.category != MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(streamingPresets.any((p) => p.name == 'Furry Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Mew Wave Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Fluff Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://diffusion.fluffradio.com/live.mp3',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
