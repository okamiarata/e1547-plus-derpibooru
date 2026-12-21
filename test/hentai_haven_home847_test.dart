// §847 (Okami 2026-12-21 12:40 CST + HAR
// hentaihaven-home): «https://hentaihaven.xxx/watch/
// page/6/ Ese es el home de hentai haven, la
// paginacion es page/<number>/».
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

  test('home pagination is /watch/page/<n>/, sort dropped', () {
    // HAR: page 1 /watch/?sort=latest (referer), then
    // /watch/page/2/ … /watch/page/6/ with no query.
    expect(
      hentaiHavenListingUrlFor(
        source: haven,
        mode: StreamingBrowseMode.newStreams,
      ),
      'https://hentaihaven.xxx/watch/?sort=latest',
    );
    for (final int page in [2, 3, 6, 54]) {
      expect(
        hentaiHavenListingPageUrl(
          'https://hentaihaven.xxx/watch/?sort=latest',
          page,
        ),
        'https://hentaihaven.xxx/watch/page/$page/',
      );
    }
    // Already on a paginated home URL: replace number.
    expect(
      hentaiHavenListingPageUrl('https://hentaihaven.xxx/watch/page/6/', 7),
      'https://hentaihaven.xxx/watch/page/7/',
    );
    // Search keeps its query; only sort is dropped.
    expect(
      hentaiHavenListingPageUrl(
        'https://hentaihaven.xxx/search/?q=futa&sort=latest',
        2,
      ),
      'https://hentaihaven.xxx/search/page/2/?q=futa',
    );
  });

  test('flight rows parse plain (RSC) and escaped (document)', () {
    const String row =
        '{"id":1,"slug":"alpha-series","link":'
        '"https://cms.hentaihaven.xxx/watch/alpha-series/",'
        '"title":{"rendered":"Alpha Series"},"meta":'
        '{"vraven_remote_thumbnail":"images/c/z/l/s_alpha.jpg"}}';
    const String row2 =
        '{"id":2,"slug":"beta-series","link":'
        '"https://cms.hentaihaven.xxx/watch/beta-series/",'
        '"title":{"rendered":"Beta Series"},"meta":'
        '{"vraven_remote_thumbnail":"images/hh/v/k/beta cover.jpg"}}';
    for (final String html in [
      '5:["\$","div",null,{"initial":{"data":[$row,$row2]}}]',
      // Document flight: quotes escaped.
      'self.__next_f.push([1,"{\\"data\\":['
          '${row.replaceAll('"', r'\"')},'
          '${row2.replaceAll('"', r'\"')}]}"])',
    ]) {
      final List<StreamingEntry> cards = parseHentaiHavenCards(
        html,
        haven,
        'https://hentaihaven.xxx/watch/page/6/',
      );
      expect(cards.map((e) => e.url), [
        'https://hentaihaven.xxx/watch/alpha-series/',
        'https://hentaihaven.xxx/watch/beta-series/',
      ]);
      expect(cards.first.title, 'Alpha Series');
      expect(
        cards.first.thumbnailUrl,
        'https://img.hentaihaven.xxx/images/c/z/l/s_alpha.jpg',
      );
      expect(
        cards.last.thumbnailUrl,
        'https://img.hentaihaven.xxx/images/hh/v/k/beta%20cover.jpg',
      );
    }
  });

  test('flight rows keep the hard block and dedupe anchors', () {
    const String html = '''
<a href="/watch/alpha-series/"><img src="https://img.hentaihaven.xxx/a.jpg" alt="Alpha Series"></a>
{"slug":"alpha-series","link":"https://cms.hentaihaven.xxx/watch/alpha-series/","title":{"rendered":"Alpha Series"},"meta":{"vraven_remote_thumbnail":"images/a.jpg"}}
{"slug":"young-series","link":"https://cms.hentaihaven.xxx/watch/young-series/","title":{"rendered":"Young Series"},"meta":{"vraven_remote_thumbnail":"images/y.jpg"}}
<a href="/watch/page/7/">7</a>
''';
    final List<StreamingEntry> cards = parseHentaiHavenCards(
      html,
      haven,
      'https://hentaihaven.xxx/watch/page/6/',
    );
    expect(cards.map((e) => e.url), [
      'https://hentaihaven.xxx/watch/alpha-series/',
    ]);
  });

  test('empty listing page re-reads rendered before ending', () {
    final String data = File(
      'lib/studio/data/streaming_sources.dart',
    ).readAsStringSync();
    final int start = data.indexOf('browseHentaiHavenListingPage(');
    final String body = data.substring(start, start + 1400);
    expect(body, contains('_adultHtmlViaWebView(url)'));
    expect(body, contains('parseHentaiHavenCards(rendered, source, url)'));
  });
}
