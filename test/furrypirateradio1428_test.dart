import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1428: Furry Pirate Radio is a continuous automated
// furry web-radio station; Okami pasted the Icecast
// mount + station page, mount preloaded. Multimedia
// Radio — never Music/Streaming.
void main() {
  test('preset is Radio guest with Icecast URL and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Furry Pirate Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(
      preset.defaultUrl,
      'https://icecast.bungles.net/furry_pirate_radio',
    );
    expect(Uri.parse(preset.faviconUrl).host, 'icecast.bungles.net');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Furry Pirate Radio' &&
            preset.category != MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(streamingPresets.any((p) => p.name == 'Fluff Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Furry Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Furry Pirate Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://icecast.bungles.net/furry_pirate_radio',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
