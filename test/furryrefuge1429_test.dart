import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1429: Okami pasted stream.furryrefuge.com/index.html,
// the Furry Refuge Radio station page naming
// radio.furryrefuge.com as its feed. Same station
// already preset since §442 — exactly one preset,
// Multimedia Radio, never Music/Streaming, no duplicate.
void main() {
  test('single preset is Radio guest with MP3 mount and icon host', () {
    final presets = streamingPresets
        .where((preset) => preset.name == 'Furry Refuge Radio')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.kind, StreamingSourceKind.radio);
    expect(preset.category, MultimediaSourceCategory.radio);
    expect(preset.authOptions, ['none']);
    expect(preset.nsfw, isFalse);
    expect(
      preset.defaultUrl,
      'https://radio.furryrefuge.com/listen/furry_refuge/radio.mp3',
    );
    expect(Uri.parse(preset.faviconUrl).host, 'radio.furryrefuge.com');
    expect(
      streamingPresets.where(
        (preset) =>
            preset.name == 'Furry Refuge Radio' &&
            preset.category != MultimediaSourceCategory.radio,
      ),
      isEmpty,
    );
    expect(streamingPresets.any((p) => p.name == 'Furry Pirate Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Fluff Radio'), isTrue);
    expect(streamingPresets.any((p) => p.name == 'Pony.fm'), isTrue);
  });

  test('guest source menu has Bookmarks, no fake Hot', () {
    const source = StreamingSource(
      name: 'Furry Refuge Radio',
      kind: StreamingSourceKind.radio,
      baseUrl: 'https://radio.furryrefuge.com/listen/furry_refuge/radio.mp3',
    );
    expect(source.category, MultimediaSourceCategory.radio);
    expect(streamingGuestAllowed(source), isTrue);
    final menu = streamingMenuFor(source).map((item) => item.label).toList();
    expect(menu, contains('Bookmarks'));
    expect(menu, isNot(contains('Hot')));
  });
}
