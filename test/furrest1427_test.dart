import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

// §1427: The Furrest (furrest.net) goes to Feeds. The site
// publishes no RSS, so the preset is its official Bluesky
// account's public profile RSS, with furrest.net's own icon.
void main() {
  test('preset is Feeds Furry/Music with RSS URL and site icon', () {
    final presets = recommendedFeeds
        .where((r) => r.name == 'The Furrest')
        .toList();
    expect(presets, hasLength(1));
    final preset = presets.single;
    expect(preset.topic, FeedTopic.furry);
    expect(preset.category, FeedCategory.music);
    expect(preset.url, 'https://bsky.app/profile/furrest.net/rss');
    expect(preset.iconUrl, 'https://furrest.net/favicon.ico');
    expect(Uri.parse(preset.iconUrl!).host, 'furrest.net');
    expect(preset.nsfw, isFalse);
    expect(preset.note, contains('no RSS'));
    // No duplicate loose/grouped copy, siblings stay.
    expect(recommendedFeeds.where((r) => r.url == preset.url), hasLength(1));
    expect(recommendedFeeds.any((r) => r.name == 'Flayrah'), isTrue);
    expect(recommendedFeeds.any((r) => r.name == 'Furry Times'), isTrue);
  });

  test('knownFeedIconUrl keeps site icon after subscribing', () {
    expect(
      knownFeedIconUrl('https://bsky.app/profile/furrest.net/rss'),
      'https://furrest.net/favicon.ico',
    );
    expect(knownFeedIconUrl('https://www.flayrah.com/rss.xml'), isNull);
    expect(knownFeedIconUrl('https://example.com/feed'), isNull);
  });
}
