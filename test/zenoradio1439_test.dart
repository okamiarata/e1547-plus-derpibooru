import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1439: Okami Android 2027-01-02 01:47 CST log —
// RadioNowPlaying ok icecast/azuracast/shoutcast,
// ZenoRadio no-mount. Parser knew one literal shape.
void main() {
  test('mount parser reads every public page shape', () {
    expect(
      zenoRadioStreamUrl(r'{"s":"https:\/\/stream.zeno.fm\/abc123"}'),
      'https://stream.zeno.fm/abc123',
    );
    expect(
      zenoRadioStreamUrl(r'{"s":"https:\u002f\u002fstream-57.zeno.fm\u002fxyz-789_a?zs=q"}'),
      'https://stream-57.zeno.fm/xyz-789_a',
    );
    expect(
      zenoRadioStreamUrl('src="http://link.zeno.fm/mount42"'),
      'https://stream.zeno.fm/mount42',
    );
    expect(
      zenoRadioStreamUrl(
        'new EventSource("https://api.zeno.fm/mounts/metadata/subscribe/mnt99")',
      ),
      'https://stream.zeno.fm/mnt99',
    );
    expect(zenoRadioStreamUrl('<html>no mount</html>'), isNull);
  });

  test('zeno mount gets metadata leg, page does not', () {
    final eps = radioMetadataEndpoints('https://stream.zeno.fm/abc123');
    expect(eps.single.kind, 'zeno');
    expect(
      eps.single.url,
      'https://api.zeno.fm/mounts/metadata/subscribe/abc123',
    );
    expect(radioMetadataEndpoints('https://zeno.fm/radio/equestria/'), isEmpty);
  });

  test('zeno SSE parser names song, never fakes', () {
    final info = parseZenoNowPlaying(
      'data: {"streamTitle":"Archie - 20% Cooler"}\n\n',
    );
    expect(info?.display, 'Archie - 20% Cooler');
    expect(info?.source, 'zeno');
    expect(parseZenoNowPlaying('data: {}'), isNull);
  });
}
