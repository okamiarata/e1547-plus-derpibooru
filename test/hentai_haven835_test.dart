// §835 (Okami 2026-12-20 22:26-22:31 CST): Hentai
// Haven Home cut off without scroll pagination,
// selecting a series errored, Categories opened as
// one «Season 1» folder, search showed the latest
// listing, R34 Tags stuck loading.
import 'dart:io';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const StreamingSource haven = StreamingSource(
    name: 'Hentai Haven',
    kind: StreamingSourceKind.hentaiHaven,
    baseUrl: 'https://hentaihaven.xxx',
    nsfw: true,
  );

  test('series folder carries its real series page', () {
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.hentaiHaven,
        'https://hentaihaven.xxx/watch/some-series/',
      ),
      'https://hentaihaven.xxx/watch/some-series/',
    );
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.hentaiHaven,
        'https://hentaihaven.xxx/watch/some-series/episode-2/',
      ),
      'https://hentaihaven.xxx/watch/some-series/',
    );
    // R34 videos are not series pages.
    expect(
      streamingSeriesUrlForEpisode(
        StreamingSourceKind.hentaiHaven,
        'https://hentaihaven.xxx/rule34/video/some-video/',
      ),
      isNull,
    );
  });

  test('series episodes parse ordered from the series page', () {
    const String html = '''
<meta property="og:title" content="Some Series">
<meta property="og:image" content="https://img.example/cover.jpg">
<a href="/watch/some-series/episode-2/">2</a>
<a href="https://hentaihaven.xxx/watch/some-series/episode-1/">1</a>
<a href="/watch/some-series/episode-10/">10</a>
<a href="/watch/other-series/episode-1/">other</a>
''';
    final List<StreamingEntry> episodes = parseHentaiHavenSeriesEpisodes(
      html,
      haven,
      'https://hentaihaven.xxx/watch/some-series/',
    );
    expect(episodes.map((e) => e.title), [
      'Some Series — Episode 1',
      'Some Series — Episode 2',
      'Some Series — Episode 10',
    ]);
    expect(
      episodes.first.url,
      'https://hentaihaven.xxx/watch/some-series/episode-1/',
    );
    expect(episodes.first.thumbnailUrl, 'https://img.example/cover.jpg');
  });

  test('genre and R34 term folders are category listings', () {
    expect(
      streamingIsCategoryFolderUrl('https://hentaihaven.xxx/series/bbw/'),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl(
        'https://hentaihaven.xxx/rule34/categories/',
      ),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl('https://hentaihaven.xxx/rule34/tags/'),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl('https://hentaihaven.xxx/rule34/tag/furry/'),
      isTrue,
    );
    expect(
      streamingIsCategoryFolderUrl(
        'https://hentaihaven.xxx/watch/some-series/',
      ),
      isFalse,
    );
  });

  test('listing pagination uses the /page/<n>/ form', () {
    expect(
      hentaiHavenListingPageUrl(
        'https://hentaihaven.xxx/watch/?sort=latest',
        2,
      ),
      'https://hentaihaven.xxx/watch/page/2/', // §847 HAR: sort dropped
    );
    expect(
      hentaiHavenListingPageUrl('https://hentaihaven.xxx/browse/trending/', 3),
      'https://hentaihaven.xxx/browse/trending/page/3/',
    );
    expect(
      hentaiHavenListingPageUrl('https://hentaihaven.xxx/series/bbw/', 2),
      'https://hentaihaven.xxx/series/bbw/page/2/',
    );
    expect(
      hentaiHavenListingPageUrl('https://hentaihaven.xxx/rule34/tag/furry/', 2),
      'https://hentaihaven.xxx/rule34/tag/furry/page/2/',
    );
    expect(
      hentaiHavenListingPageUrl('https://hentaihaven.xxx/search/?q=futa', 2),
      'https://hentaihaven.xxx/search/page/2/?q=futa',
    );
  });

  test('listing resolver paginates only real listings', () {
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.newStreams,
      ),
      'https://hentaihaven.xxx/watch/?sort=latest',
    );
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.popular,
      ),
      'https://hentaihaven.xxx/browse/trending/',
    );
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.newStreams,
        path: 'https://hentaihaven.xxx/series/bbw/',
      ),
      'https://hentaihaven.xxx/series/bbw/',
    );
    expect(
      hentaiHavenListingUrlFor(source: haven, mode: StreamingBrowseMode.random),
      isNull,
    );
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.categories,
      ),
      isNull,
    );
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.newStreams,
        searchQuery: 'futa',
      ),
      'https://hentaihaven.xxx/search/?q=futa',
    );
  });

  test('search never passes the latest rail as results', () {
    const List<StreamingEntry> rail = [
      StreamingEntry(
        title: 'Unrelated Latest',
        url: 'https://hentaihaven.xxx/watch/unrelated-latest/',
      ),
    ];
    expect(hentaiHavenSearchMatches(rail, 'futa'), isFalse);
    const List<StreamingEntry> found = [
      StreamingEntry(
        title: 'Futanari Story',
        url: 'https://hentaihaven.xxx/watch/futanari-story/',
      ),
    ];
    expect(hentaiHavenSearchMatches(found, 'futa'), isTrue);
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(data, contains('searchHentaiHaven(source, q, dio: dio)'));
    expect(data, contains('_adultHtmlViaWebView(url)'));
  });

  test('R34 is its defined section, never a text search', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, isNot(contains("searchStreamingSource(_source, 'r34')")));
    expect(widget, contains('StreamingBrowseMode.r34,\n        nsfwAllowed'));
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(data, contains("'https://hentaihaven.xxx/rule34/'"));
    expect(
      hentaiHavenListingUrlFor(source: haven, mode: StreamingBrowseMode.r34),
      'https://hentaihaven.xxx/rule34/',
    );
  });

  test('account/R34 APIs ask like the section page XHR', () {
    final Map<String, String> headers = hentaiHavenApiHeaders(
      haven,
      referer: 'https://hentaihaven.xxx/rule34/tags/',
    );
    expect(headers['Accept'], 'application/json');
    expect(headers['Origin'], 'https://hentaihaven.xxx');
    expect(headers['Referer'], 'https://hentaihaven.xxx/rule34/tags/');
    expect(headers['Sec-Fetch-Mode'], 'cors');
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    expect(
      'hentaiHavenApiHeaders('.allMatches(data).length,
      greaterThanOrEqualTo(5),
    );
  });

  test('widget scroll pagination serves Hentai Haven too', () {
    final String widget = File(
      'lib/studio/widget/streaming_sources.dart',
    ).readAsStringSync();
    expect(widget, contains('_hentaiHavenListingUrl'));
    expect(widget, contains('browseHentaiHavenListingPage('));
    expect(widget, contains('_catalogueExhausted = raw.isEmpty'));
  });
}
