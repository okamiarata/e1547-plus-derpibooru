import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §706 (Okami 2026-12-18 22:14 CST): universal
/// anime/hentai sections — favourites, watch status,
/// playlists, genre/tag, popular/recent — only on
/// verified routes, local where no sync exists.
void main() {
  StreamingSource src(StreamingSourceKind kind) => StreamingSource(
    name: kind.name,
    kind: kind,
    baseUrl: streamingPreset(kind).defaultUrl,
  );

  test('§706 series kinds get universal sections', () {
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.anipm,
      StreamingSourceKind.hanime,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hentaiHaven,
    ]) {
      final List<StreamingBrowseMode> modes = streamingModesFor(src(kind));
      expect(modes.first, StreamingBrowseMode.newStreams, reason: '$kind');
      expect(modes, contains(StreamingBrowseMode.favourites), reason: '$kind');
      expect(modes, contains(StreamingBrowseMode.status), reason: '$kind');
      expect(modes, contains(StreamingBrowseMode.playlists), reason: '$kind');
      expect(modes, contains(StreamingBrowseMode.bookmarks), reason: '$kind');
    }
    // Non-series sources keep their old modes.
    final List<StreamingBrowseMode> yt = streamingModesFor(
      src(StreamingSourceKind.youtube),
    );
    expect(yt, isNot(contains(StreamingBrowseMode.status)));
    expect(yt, isNot(contains(StreamingBrowseMode.popular)));
  });

  test('§706 popular/genre only on verified routes', () {
    expect(
      streamingModesFor(src(StreamingSourceKind.anipm)),
      contains(StreamingBrowseMode.popular),
    );
    expect(
      streamingModesFor(src(StreamingSourceKind.hanime)),
      contains(StreamingBrowseMode.popular),
    );
    for (final StreamingSourceKind kind in [
      StreamingSourceKind.anikoto,
      StreamingSourceKind.animeonsen,
      StreamingSourceKind.hentaila,
      StreamingSourceKind.hentaiHaven,
    ]) {
      expect(
        streamingModesFor(src(kind)),
        isNot(contains(StreamingBrowseMode.popular)),
        reason: '$kind',
      );
    }
    expect(streamingGenreSearchPrefix(StreamingSourceKind.hentaila), 'genre:');
    expect(streamingGenreSearchPrefix(StreamingSourceKind.hanime), 'tag:');
    expect(streamingGenreSearchPrefix(StreamingSourceKind.anikoto), isNull);
    expect(
      streamingModesFor(src(StreamingSourceKind.hentaila)),
      contains(StreamingBrowseMode.genres),
    );
    expect(
      streamingModesFor(src(StreamingSourceKind.anikoto)),
      isNot(contains(StreamingBrowseMode.genres)),
    );
  });

  test('§706 hanime tag/playlist/trending search routes', () {
    expect(hanimeSearchUrl('trending'), 'https://hanime.tv/browse/trending');
    expect(
      hanimeSearchUrl('tag:furry'),
      'https://hanime.tv/browse/tags/furry',
    );
    expect(
      hanimeSearchUrl('playlist:123'),
      'https://hanime.tv/playlists/123',
    );
  });

  test('§706 watch status rows round-trip, sanitized', () {
    List<String> rows = streamingStatusRowsWith(
      const [],
      StreamingWatchStatus.watching,
      host: 'anikototv.bz',
      url: 'https://anikototv.bz/watch/beastars?token=secret',
    );
    expect(rows.single, isNot(contains('secret')));
    expect(
      streamingStatusFor(
        rows,
        host: 'anikototv.bz',
        url: 'https://anikototv.bz/watch/beastars',
      ),
      StreamingWatchStatus.watching,
    );
    rows = streamingStatusRowsWith(
      rows,
      StreamingWatchStatus.dropped,
      host: 'anikototv.bz',
      url: 'https://anikototv.bz/watch/beastars',
    );
    expect(rows, hasLength(1));
    expect(
      streamingStatusFor(
        rows,
        host: 'anikototv.bz',
        url: 'https://anikototv.bz/watch/beastars',
      ),
      StreamingWatchStatus.dropped,
    );
    expect(StreamingWatchStatus.planToWatch.label, 'Plan to watch');
    expect(StreamingWatchStatus.rewatching.tag, 'status:rewatching');
  });
}
