import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _artworksJson = '''
[
  {"id":"coffee_bar","title":"Coffee Bar","category":"Sketch",
   "year":"2026","thumbnail":"../imagenes/Thumbnails/coffee_bar.jpg",
   "image":"../imagenes/artworks/coffee_bar.jpg",
   "description":"A cafe sketch.","tags":["Furry","Dog"],
   "techniques":["Traditional Drawing"]},
  {"id":"secret","title":"Secret","category":"Digital Illustration",
   "year":"2025","thumbnail":"../imagenes/Thumbnails/secret.jpg",
   "image":"../imagenes/artworks/secret.jpg",
   "description":"Adult piece.","tags":["Furry","NSFW"]}
]
''';

JsonGallerySpec _spec() => const JsonGallerySpec(
  name: 'Okami Arata',
  host: 'okamiarata.xyz',
  artist: 'Okami Arata',
  sections: [
    JsonGallerySection(
      label: 'Artwork',
      jsonUrl: 'https://okamiarata.xyz/artwork/artworks.json',
      detailTemplate:
          'https://okamiarata.xyz/artwork/artwork_detail.html?id={id}',
    ),
    JsonGallerySection(
      label: 'Commissions',
      jsonUrl: 'https://okamiarata.xyz/commissions/commissions.json',
      detailTemplate:
          'https://okamiarata.xyz/commissions/commission_detail.html?id={id}',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  test('§261 page analyzer finds the JSON the page loads', () {
    final JsonGalleryPageReport report = analyzeJsonGalleryPage(
      "<script>fetch('artworks.json')</script>"
          '<h2>Contenido para adultos</h2>',
      'https://okamiarata.xyz/artwork/artwork.html',
    );
    expect(report.jsonUrls, ['https://okamiarata.xyz/artwork/artworks.json']);
    expect(report.hasOgImage, isFalse);
    expect(report.nsfwGate, isTrue);
    final List<String> lines = devToolsPageReport(
      report,
      'https://okamiarata.xyz/artwork/artwork.html',
      es: true,
    );
    expect(lines.join('\n'), contains('artworks.json'));
    expect(lines.join('\n'), contains('og:image'));
  });

  test('§261 JSON report detects fields and NSFW tags', () {
    final List<String> lines = devToolsJsonReport(_artworksJson, es: false);
    expect(lines.first, contains('2 items'));
    expect(lines.join('\n'), contains('thumbnail: thumbnail'));
    expect(lines.join('\n'), contains('Rating signal present: 1'));
  });

  test('§261 spec validates, encodes and reads items', () {
    final JsonGallerySpec spec = _spec();
    expect(spec.validate(), isEmpty);
    final JsonGallerySpec? back = JsonGallerySpec.decode(spec.encode());
    expect(back?.host, 'okamiarata.xyz');
    expect(back?.sections.length, 2);

    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.first,
      _artworksJson,
    );
    expect(items.length, 2);
    expect(
      items.first.thumbnail,
      'https://okamiarata.xyz/imagenes/Thumbnails/coffee_bar.jpg',
    );
    expect(
      items.first.detailUrl,
      'https://okamiarata.xyz/artwork/artwork_detail.html?id=coffee_bar',
    );
    expect(items.first.rating, 'q');
    expect(items.last.rating, 'e');
  });

  test('§261 spec rejects off-host JSON and missing {id}', () {
    const JsonGallerySpec bad = JsonGallerySpec(
      name: 'X',
      host: 'example.com',
      artist: 'X',
      sections: [
        JsonGallerySection(
          label: 'A',
          jsonUrl: 'https://other.example/a.json',
          detailTemplate: 'https://example.com/detail',
        ),
      ],
    );
    expect(bad.validate().length, 2);
  });

  test('§261 saved spec registers host and detail link only', () async {
    // No spec ships with the app: unknown before saving.
    expect(customHostGallerySourceForHost('okamiarata.xyz'), isNull);
    await JsonGallerySpecs.instance.save(_spec());
    addTearDown(() => JsonGallerySpecs.instance.remove('okamiarata.xyz'));
    final CustomHostSource? source = customHostGallerySourceForHost(
      'okamiarata.xyz',
    );
    expect(source?.id, CustomHostSourceId.userJson);
    expect(source?.websiteSession, isFalse);
    final CustomHostLink? link = parseCustomHostLink(
      'https://okamiarata.xyz/artwork/artwork_detail.html?id=coffee_bar',
    );
    expect(link?.kind, 'post');
    expect(
      parseCustomHostLink('https://okamiarata.xyz/artwork/artwork.html'),
      isNull,
    );

    final List<Post> posts = jsonGalleryPosts(
      source!,
      _spec(),
      _spec().sections.first,
      _artworksJson,
    );
    expect(posts.length, 2);
    expect(posts.first.uploaderName, 'Okami Arata');
    expect(posts.first.rating, Rating.q);
    expect(posts.last.rating, Rating.e);
    expect(posts.first.allTags, contains('dog'));
    expect(jsonDecode(_artworksJson), isList);
  });

  test('§262 SFW/NSFW switch is the rating mechanism', () {
    final JsonGalleryPageReport report = analyzeJsonGalleryPage(
      '<script>fetch("artworks.json");'
          'const showNsfw = toggle.checked;'
          'items.filter(i => showNsfw || !i.tags.includes("NSFW"));'
          'label.textContent = showNsfw ? "NSFW" : "SFW";</script>'
          '<input type="checkbox" id="nsfw-toggle">',
      'https://okamiarata.xyz/artwork/artwork.html',
    );
    expect(report.nsfwSwitch, isTrue);
    final String page = devToolsPageReport(
      report,
      'https://okamiarata.xyz/artwork/artwork.html',
      es: true,
    ).join('\n');
    expect(page, contains('Switch SFW/NSFW encontrado'));
    expect(page, contains('no falta nada'));
    expect(page, isNot(contains('declara el rating')));

    final String json = devToolsJsonReport(_artworksJson, es: true).join('\n');
    expect(json, contains('Señal de rating presente: 1'));
    expect(json, contains('los sin marca son safe'));
    expect(json, isNot(contains('etiqueta cada item adulto')));

    // With the switch mechanism the spec default is safe:
    // untagged items are s, NSFW-tagged items are e.
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'Okami Arata',
      host: 'okamiarata.xyz',
      artist: 'Okami Arata',
      defaultRating: 's',
      sections: [
        JsonGallerySection(
          label: 'Artwork',
          jsonUrl: 'https://okamiarata.xyz/artwork/artworks.json',
          detailTemplate:
              'https://okamiarata.xyz/artwork/artwork_detail.html?id={id}',
        ),
      ],
    );
    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.first,
      _artworksJson,
    );
    expect(items.first.rating, 's');
    expect(items.last.rating, 'e');
    expect(JsonGallerySpec.decode(spec.encode())?.defaultRating, 's');
  });

  test('§262 explicit rating field beats tags and default', () {
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'X',
      host: 'example.com',
      artist: 'X',
      defaultRating: 's',
      sections: [
        JsonGallerySection(
          label: 'A',
          jsonUrl: 'https://example.com/a.json',
          detailTemplate: 'https://example.com/detail?id={id}',
        ),
      ],
    );
    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.first,
      '[{"id":"a","title":"A","nsfw":true},'
      '{"id":"b","title":"B","rating":"sfw","tags":["NSFW"]},'
      '{"id":"c","title":"C"}]',
    );
    expect(items.map((i) => i.rating), ['e', 's', 's']);
  });

  test('§263 q/filter links and journal feed', () async {
    final JsonGalleryPageReport report = analyzeJsonGalleryPage(
      '<script>const p=new URLSearchParams(location.search);'
          'const q=p.get("q"); const f=p.get("filter");'
          'fetch("artworks.json")</script>',
      'https://okamiarata.xyz/commissions/commissions.html',
    );
    expect(report.searchParam, 'q');
    expect(report.filterParam, 'filter');
    expect(
      devToolsPageReport(
        report,
        'https://okamiarata.xyz/commissions/commissions.html',
        es: true,
      ).join('\n'),
      contains('?q='),
    );

    await JsonGallerySpecs.instance.save(_spec());
    addTearDown(() => JsonGallerySpecs.instance.remove('okamiarata.xyz'));
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/commissions/commissions.html?q=Hitoshy',
      )?.searchTags,
      'Hitoshy',
    );
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/artwork/artwork.html?filter=3D+Render',
      )?.searchTags,
      'category:3d_render',
    );

    final JsonGalleryPageReport journal = analyzeJsonGalleryPage(
      "<title>Journal</title><script>fetch('journal.json')</script>",
      'https://okamiarata.xyz/journal2.html',
    );
    expect(journal.journalFeedUrl, 'https://okamiarata.xyz/journal.json');
    expect(
      journal.journalEntryTemplate,
      'https://okamiarata.xyz/journal_entry.html?id={id}',
    );
    expect(
      journalJsonUrlFromPage(
        "<title>Journal</title><script>fetch('journal.json')</script>",
        'https://okamiarata.xyz/journal2.html',
      ),
      'https://okamiarata.xyz/journal.json',
    );
    final FeedParseResult feed = parseFeed(
      '[{"id":"a","title":"A","date":"2026-11-25","tags":["NSFW"],'
      '"excerpt":"Hi","cover":"img/a.jpg",'
      '"blocks":[{"type":"text","text":"Body"}]},'
      '{"id":"b","title":"Draft","draft":true}]',
      feedUrl: 'https://okamiarata.xyz/journal.json',
    );
    expect(feed.items.length, 1);
    expect(
      feed.items.single.link,
      'https://okamiarata.xyz/journal_entry.html?id=a',
    );
    expect(feed.items.single.imageUrl, 'https://okamiarata.xyz/img/a.jpg');
    expect(feed.items.single.nsfw, isTrue);
    expect(feed.items.single.content, contains('Body'));
  });

  test('§264 journal entry, q and tag links', () async {
    const String journalJson =
        '[{"id":"a","title":"Alpha","date":"2026-11-25",'
        '"tags":["owo"],"excerpt":"First","cover":"img/a.jpg",'
        '"blocks":[{"type":"text","text":"Body A"}]},'
        '{"id":"b","title":"Beta","date":"2026-11-26",'
        '"tags":["process"],"excerpt":"Second",'
        '"blocks":[{"type":"text","text":"Body B"}]}]';
    Dio stub(String body) {
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response<String>(
              requestOptions: options,
              data: options.uri.path.endsWith('journal.json')
                  ? journalJson
                  : body,
              statusCode: 200,
            ),
          ),
        ),
      );
      return dio;
    }

    final FeedClient client = FeedClient(
      dio: stub("<title>Journal</title><script>fetch('journal.json')</script>"),
    );
    expect(
      (await client.fetchFeed(
        'https://okamiarata.xyz/journal2.html?q=alpha',
      )).items.single.title,
      'Alpha',
    );
    expect(
      (await client.fetchFeed(
        'https://okamiarata.xyz/journal2.html?tag=process',
      )).items.single.title,
      'Beta',
    );
    final FeedItem entry = await client.fetchFullArticle(
      const FeedItem(
        title: 'okamiarata.xyz',
        link: 'https://okamiarata.xyz/journal_entry.html?id=a',
        isExcerpt: true,
        feedTitle: 'okamiarata.xyz',
        feedUrl: 'https://okamiarata.xyz/journal_entry.html?id=a',
      ),
    );
    expect(entry.title, 'Alpha');
    expect(entry.content, contains('Body A'));
  });
}
