import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final WikiSite site = builtInWikiSites.firstWhere(
    (site) => site.id == 'getfursuit',
  );

  test('getfursu.it is a Wikis source, not a Gallery pool source', () {
    expect(site.kind, WikiSiteKind.getFursuit);
    expect(site.articleLink('SNOUTCR'), 'https://getfursu.it/c/SNOUTCR');
    expect(
      getFursuitCreatorIdFromUrl('https://getfursu.it/c/SNOUTCR'),
      'SNOUTCR',
    );
    expect(isWikiArticleUrl('https://getfursu.it/c/SNOUTCR'), isTrue);
  });

  test('dataset search ranks name and keeps creator summary', () {
    final List<WikiSearchResult> results = parseGetFursuitDatasetSearch(
      [
        {
          'id': 863,
          'creator_id': 'SNOUTCR',
          'name': 'Snoutcaster',
          'city': 'Lund',
          'country': 'SE',
          'since': '2023-10',
          'intro': 'Dutch fursuit maker living in Sweden.',
          'species_does': 'Canines\nFluffy dragons',
        },
        {
          'id': 2,
          'creator_id': '',
          'name': 'Other Maker',
          'city': 'Berlin',
          'country': 'DE',
        },
      ],
      [
        {'owner_creator_id': 2, 'creator_id': 'OTHER'},
      ],
      'snoutcaster sweden',
      site,
    );
    expect(results, hasLength(1));
    expect(results.single.title, 'Snoutcaster');
    expect(results.single.tag, 'SNOUTCR');
    expect(results.single.url, 'https://getfursu.it/c/SNOUTCR');
    expect(results.single.summary, contains('Lund'));
    expect(results.single.imageUrl, isNull);
  });

  test('creator fiche keeps text/links, drops photos, attributes CC BY-SA', () {
    const String html = '''
      <html><head><title>getfursu.it - Snoutcaster</title></head><body>
      <header>Site chrome</header>
      <main>
        <h2>Snoutcaster</h2>
        <img src="https://storage.scritch.es/example.jpeg">
        <p>Hi! I am a Dutch fursuit maker living in Sweden.</p>
        <h3>Offers</h3>
        <ul><li>Standard commissions</li><li>Premades</li></ul>
        <p><a href="https://example.com">Official website</a></p>
        <button>Data outdated/inaccurate?</button>
      </main><footer>Footer chrome</footer></body></html>''';
    final WikiArticle article = parseGetFursuitCreatorHtml(html, 'SNOUTCR');
    expect(article.title, 'Snoutcaster');
    expect(article.sourceKind, 'getfursuit');
    expect(
      article.blocks.where(
        (block) =>
            block.type == JournalBlockType.image ||
            block.type == JournalBlockType.video ||
            block.type == JournalBlockType.grid,
      ),
      isEmpty,
    );
    final String text = article.blocks.map((block) => block.text).join(' ');
    expect(text, contains('Dutch fursuit maker'));
    expect(text, contains('Standard commissions'));
    expect(text, contains('CC BY-SA 4.0'));
    expect(text, isNot(contains('Site chrome')));
    expect(
      article.blocks.expand((block) => block.textSpans).map((span) => span.url),
      contains(getFursuitLicenseUrl),
    );
  });
}
