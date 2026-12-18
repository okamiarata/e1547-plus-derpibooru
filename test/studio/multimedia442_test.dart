import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('§442 Gallery activation is per Music/Video', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final activations = MultimediaGalleryActivations(preferences: prefs);
    expect(
      await activations.isActive(7, MultimediaSourceCategory.music),
      isFalse,
    );
    await activations.setActive(7, MultimediaSourceCategory.music, true);
    expect(
      await activations.isActive(7, MultimediaSourceCategory.music),
      isTrue,
    );
    expect(
      await activations.isActive(7, MultimediaSourceCategory.video),
      isFalse,
    );
  });

  test('§442 external embeds and NSFW hosts', () {
    expect(
      externalMediaResolvedUrl('https://www.tiktok.com/@a/video/123'),
      'https://www.tiktok.com/player/v1/123',
    );
    expect(
      externalMediaResolvedUrl(
        'https://www.pornhub.com/view_video.php?viewkey=ph123',
      ),
      'https://www.pornhub.com/embed/ph123',
    );
    expect(
      externalMediaUrlIsNsfw('https://hanime.tv/videos/hentai/x-1'),
      isTrue,
    );
    expect(
      externalMediaUrlIsNsfw('https://www.youtube.com/watch?v=x'),
      isFalse,
    );
  });

  test('§442 YouTube playlist feed parses entries', () {
    expect(
      youTubePlaylistFeedUrl('https://music.youtube.com/playlist?list=PL123'),
      'https://www.youtube.com/feeds/videos.xml?playlist_id=PL123',
    );
    final playlist = parseYouTubeFeed('''
<feed><title>My Mix</title>
<entry><yt:videoId>abc</yt:videoId><title>Song</title>
<link href="https://www.youtube.com/watch?v=abc"/>
<author><name>Artist</name></author></entry></feed>''');
    expect(playlist.title, 'My Mix');
    expect(playlist.entries.single.title, 'Song');
    expect(playlist.entries.single.artist, 'Artist');
  });

  test('§442 presets by section; §690 AnimeFenix preset removed', () {
    bool has(String name, MultimediaSourceCategory category) =>
        streamingPresets.any((p) => p.name == name && p.category == category);
    expect(has('YouTube Music', MultimediaSourceCategory.music), isTrue);
    expect(has('TikTok', MultimediaSourceCategory.video), isTrue);
    expect(has('Ampache', MultimediaSourceCategory.music), isTrue);
    expect(has('Subsonic', MultimediaSourceCategory.music), isTrue);
    expect(has('Navidrome', MultimediaSourceCategory.music), isTrue);
    expect(
      has('Podcast Index search', MultimediaSourceCategory.podcast),
      isTrue,
    );
    expect(has('AnimeFenix', MultimediaSourceCategory.video), isFalse);
    expect(has('AnimeAV1', MultimediaSourceCategory.video), isFalse);
    expect(has('Anikoto', MultimediaSourceCategory.video), isTrue);
    expect(has('AnimeOnsen', MultimediaSourceCategory.video), isTrue);
  });

  test('§442 podcast search results normalize to RSS shows', () {
    const source = StreamingSource(
      name: 'Apple',
      kind: StreamingSourceKind.podcastSearch,
      baseUrl: 'furry',
    );
    final entries = parsePodcastSearchResults({
      'results': [
        {
          'collectionName': 'Show',
          'feedUrl': 'https://example.com/feed.xml',
          'artworkUrl600': 'https://example.com/a.jpg',
        },
      ],
    }, source);
    expect(entries.single.title, 'Show');
    expect(entries.single.url, 'https://example.com/feed.xml');
    expect(entries.single.isFolder, isTrue);
  });
}
