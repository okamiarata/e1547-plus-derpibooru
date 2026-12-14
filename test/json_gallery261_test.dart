import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_repository.dart';
import 'package:e1547/studio/data/feed_client.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:e1547/user/user.dart';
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
    // §268: grid sample/preview are the JSON thumbnail,
    // file keeps the full image; detail upgrades to file.
    expect(
      posts.first.sample,
      'https://okamiarata.xyz/imagenes/Thumbnails/coffee_bar.jpg',
    );
    expect(posts.first.preview, posts.first.sample);
    expect(
      posts.first.file,
      'https://okamiarata.xyz/imagenes/artworks/coffee_bar.jpg',
    );
    expect(postDetailImageSize(posts.first), PostImageSize.file);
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
  test('§269 per-item artist optional, wins over spec artist', () {
    const String body =
        '[{"id":"a","title":"A","image":"a.jpg",'
        '"artist":"Guest Artist"},'
        '{"id":"b","title":"B","image":"b.jpg",'
        '"artists":["One Artist","Two Artist"]},'
        '{"id":"c","title":"C","image":"c.jpg"},'
        '{"id":"d","title":"D","image":"d.jpg",'
        '"author":"Alias Author"}]';
    final List<JsonGalleryItem> items = readJsonGallerySection(
      _spec(),
      _spec().sections.first,
      body,
    );
    expect(items[0].artists, ['Guest Artist']);
    expect(items[1].artists, ['One Artist', 'Two Artist']);
    expect(items[2].artists, isEmpty);
    expect(items[3].artists, ['Alias Author']);
    expect(detectJsonGalleryFields({'author': 'X'}).artist, 'author');
    expect(JsonGallerySpec.decode(_spec().encode())?.fields.artist, 'artist');

    const CustomHostSource source = CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: 'Okami Arata',
      host: 'okamiarata.xyz',
      baseUrl: 'https://okamiarata.xyz',
      signInMethod: 'Guest',
      websiteSession: false,
      defaultRating: 'q',
    );
    final List<Post> posts = jsonGalleryPosts(
      source,
      _spec(),
      _spec().sections.first,
      body,
    );
    // Item artist wins; omitted item falls back to the
    // personal-page spec artist.
    expect(posts[0].uploaderName, 'Guest Artist');
    expect(posts[0].tags['artist'], ['guest_artist']);
    expect(posts[1].tags['artist'], ['one_artist', 'two_artist']);
    expect(posts[2].uploaderName, 'Okami Arata');
    expect(posts[3].uploaderName, 'Alias Author');

    final String report = devToolsJsonReport(body, es: true).join('\n');
    expect(report, contains('artist: artist (opcional)'));
    expect(report, contains('Artista por item: 3 de 4'));
    final String personal = devToolsJsonReport(
      _artworksJson,
      es: true,
    ).join('\n');
    expect(personal, contains('página personal'));
  });

  test('§270 artist avatar + owner line scopes Profile', () async {
    const String body =
        '{"ownerArtist":"Owner Artist",'
        '"artistAvatar":"avatars/owner-root.jpg","items":['
        '{"id":"a","title":"A","image":"a.jpg",'
        '"artist":{"name":"Owner Artist",'
        '"avatar":"avatars/owner.jpg"}},'
        '{"id":"b","title":"B","image":"b.jpg",'
        '"artist":"Owner Artist"},'
        '{"id":"c","title":"C","image":"c.jpg",'
        '"artist":"Guest Artist",'
        '"artistAvatar":"avatars/guest.jpg"}]}';
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'Multi Artist Site',
      host: 'example.com',
      artist: '',
      ownerArtist: 'owner_artist',
      artistAvatar: 'https://example.com/avatars/owner-spec.jpg',
      sections: [
        JsonGallerySection(
          label: 'Artwork',
          jsonUrl: 'https://example.com/artworks.json',
          detailTemplate: 'https://example.com/artwork_detail.html?id={id}',
        ),
      ],
    );
    expect(spec.validate(), isEmpty);
    expect(spec.profileArtist, 'owner_artist');
    final JsonGallerySpec? back = JsonGallerySpec.decode(spec.encode());
    expect(back?.ownerArtist, 'owner_artist');
    expect(back?.artistAvatar, spec.artistAvatar);

    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.first,
      body,
    );
    expect(items.length, 3);
    expect(
      items.first.artistProfiles.single.avatar,
      'https://example.com/avatars/owner.jpg',
    );
    expect(
      items.last.artistProfiles.single.avatar,
      'https://example.com/avatars/guest.jpg',
    );
    final meta = jsonGalleryRootMeta(
      jsonDecode(body),
      base: Uri.parse('https://example.com/artworks.json'),
    );
    expect(meta.ownerArtist, 'Owner Artist');
    expect(meta.artistAvatar, 'https://example.com/avatars/owner-root.jpg');

    const CustomHostSource source = CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: 'Multi Artist Site',
      host: 'example.com',
      baseUrl: 'https://example.com',
      signInMethod: 'Guest',
      websiteSession: false,
      defaultRating: 'q',
    );
    jsonGalleryPosts(source, spec, spec.sections.first, body);
    expect(
      authorAvatarFor(host: 'example.com', username: 'Owner Artist'),
      'https://example.com/avatars/owner.jpg',
    );
    expect(
      authorAvatarFor(host: 'example.com', username: 'Guest Artist'),
      'https://example.com/avatars/guest.jpg',
    );

    final String report = devToolsJsonReport(body, es: true).join('\n');
    expect(report, contains('Imagen de perfil de artista: 2'));
    expect(report, contains('Línea de dueño encontrada'));

    await JsonGallerySpecs.instance.save(spec);
    addTearDown(() => JsonGallerySpecs.instance.remove('example.com'));
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(
            requestOptions: options,
            data: body,
            statusCode: 200,
          ),
        ),
      ),
    );
    final UserClient users = UserClient(
      dio: dio,
      identity: const Identity(
        id: 1,
        host: 'https://example.com',
        username: null,
        headers: null,
      ),
    );
    final User owner = await users.getByName(name: 'owner_artist');
    expect(owner.name, 'owner_artist');
    expect(owner.stats?.postUploadCount, 2);
    expect(owner.avatarUrl, 'https://example.com/avatars/owner.jpg');
    final User guest = await users.getByName(name: 'Guest Artist');
    expect(guest.stats?.postUploadCount, 1);
    expect(guest.avatarUrl, 'https://example.com/avatars/guest.jpg');
    await expectLater(
      users.getByName(name: 'Nobody Here'),
      throwsUnsupportedError,
    );
  });

  test('§274 HTML description converts br/a/p/b, plain passes', () {
    final String out = jsonDescriptionText(
      'First line<br>Second <a href="/about.html">about me</a> and '
      '<a href="https://example.org/x">site</a><p>New <b>bold</b> '
      '&amp; <i>italic</i></p>',
      base: 'https://example.com/artworks.json',
    );
    expect(out, contains('First line\nSecond'));
    expect(out, contains('"about me":https://example.com/about.html'));
    expect(out, contains('"site":https://example.org/x'));
    expect(out, contains('[b]bold[/b] & [i]italic[/i]'));
    expect(out, isNot(contains('<br>')));
    expect(out, isNot(contains('<a ')));
    expect(jsonDescriptionText('plain [b]dtext[/b]'), 'plain [b]dtext[/b]');
    const JsonGallerySpec spec270 = JsonGallerySpec(
      name: 'Example',
      host: 'example.com',
      artist: '',
      sections: [
        JsonGallerySection(
          label: 'Artwork',
          jsonUrl: 'https://example.com/artworks.json',
          detailTemplate: 'https://example.com/artwork_detail.html?id={id}',
        ),
      ],
    );
    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec270,
      spec270.sections.single,
      jsonEncode([
        {
          'id': '1',
          'title': 'One',
          'thumbnail': 't.jpg',
          'image': 'i.jpg',
          'description': 'Hola<br><a href="journal.html">journal</a>',
        },
      ]),
    );
    expect(items.single.description, contains('Hola\n'));
    expect(
      items.single.description,
      contains('"journal":https://example.com/journal.html'),
    );
  });

  test('§275 category/technique groups, filter=3D+Render', () {
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'Example',
      host: 'example.com',
      artist: '',
      sections: [
        JsonGallerySection(
          label: 'Artwork',
          jsonUrl: 'https://example.com/artworks.json',
          detailTemplate: 'https://example.com/artwork_detail.html?id={id}',
          listingUrl: 'https://example.com/artwork.html',
        ),
      ],
    );
    const String body =
        '[{"id":"1","title":"Render","category":"3D Render",'
        '"thumbnail":"t.jpg","image":"i.jpg","tags":["Furry"],'
        '"techniques":["3D Modeling"],"made_with":["Blender"]},'
        '{"id":"2","title":"Sketch","category":["Sketch","Study"],'
        '"thumbnail":"t2.jpg","image":"i2.jpg","tags":[]}]';
    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.single,
      body,
    );
    expect(items[0].categories, ['3D Render']);
    expect(items[0].techniques, ['3D Modeling']);
    expect(items[1].categories, ['Sketch', 'Study']);
    const CustomHostSource source = CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: 'Example',
      host: 'example.com',
      baseUrl: 'https://example.com',
      signInMethod: 'Guest',
      websiteSession: false,
      defaultRating: 'q',
    );
    final List<Post> posts = jsonGalleryPosts(
      source,
      spec,
      spec.sections.single,
      body,
    );
    expect(posts[0].tags['category'], ['3d_render']);
    expect(posts[0].tags['technique'], ['3d_modeling']);
    expect(posts[0].tags['general'], isNot(contains('3d_render')));
    expect(
      customHostTagSearchTag('category', '3d_render'),
      'category:3d_render',
    );
    expect(
      customHostTagSearchTag('technique', '3d_modeling'),
      'technique:3d_modeling',
    );
  });

  test('§272 favicon detected and kept in spec', () {
    const String html =
        '<link rel="icon" type="image/svg+xml" href="/icon.svg">'
        '<link rel="shortcut icon" href="/favicon.ico">'
        '<link rel="apple-touch-icon" sizes="180x180" '
        'href="imagenes/icon-180.png">'
        "<script>fetch('artworks.json')</script>";
    final JsonGalleryPageReport report = analyzeJsonGalleryPage(
      html,
      'https://example.com/artwork.html',
    );
    expect(report.faviconUrl, 'https://example.com/imagenes/icon-180.png');
    expect(
      devToolsPageReport(
        report,
        'https://example.com/artwork.html',
        es: true,
      ).join('\n'),
      contains('Favicon detectado'),
    );
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'X',
      host: 'example.com',
      artist: 'X',
      faviconUrl: 'https://example.com/imagenes/icon-180.png',
      sections: [
        JsonGallerySection(
          label: 'A',
          jsonUrl: 'https://example.com/a.json',
          detailTemplate: 'https://example.com/detail?id={id}',
        ),
      ],
    );
    expect(spec.validate(), isEmpty);
    expect(JsonGallerySpec.decode(spec.encode())?.faviconUrl, spec.faviconUrl);
  });
  test('§276 q/filter/tag/artist/id parameters', () async {
    final JsonGalleryPageReport report = analyzeJsonGalleryPage(
      '<script>const p=new URLSearchParams(location.search);'
          'p.get("q");p.get("filter");p.get("tag");p.get("artist");'
          'fetch("artworks.json")</script>',
      'https://okamiarata.xyz/artwork/artwork.html',
    );
    expect(report.searchParam, 'q');
    expect(report.filterParam, 'filter');
    expect(report.tagParam, 'tag');
    expect(report.artistParam, 'artist');
    final String text = devToolsPageReport(
      report,
      'https://okamiarata.xyz/artwork/artwork.html',
      es: true,
    ).join('\n');
    expect(text, contains('?artist='));
    expect(text, contains('?id='));

    await JsonGallerySpecs.instance.save(_spec());
    addTearDown(() => JsonGallerySpecs.instance.remove('okamiarata.xyz'));
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/artwork/artwork.html?artist=Okami+Arata',
      )?.searchTags,
      'artist:okami_arata',
    );
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/artwork/artwork.html?tag=owo',
      )?.searchTags,
      'owo',
    );
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/commissions/commissions.html'
        '?q=Hitoshy&filter=3D+Render&artist=Okami+Arata',
      )?.searchTags,
      'Hitoshy category:3d_render artist:okami_arata',
    );
    expect(
      parseCustomHostLink(
        'https://okamiarata.xyz/commissions/commission_detail.html?id=Hitoshy',
      )?.kind,
      'post',
    );
    final JsonGallerySpec? back = JsonGallerySpec.decode(_spec().encode());
    expect(back?.sections.first.tagParam, 'tag');
    expect(back?.sections.first.artistParam, 'artist');
  });

  test('§277 images become children and pool', () {
    final JsonGallerySpec spec = _spec();
    const String body =
        '[{"id":"sketch_practices_2023","title":"Sketch Practices 2023",'
        '"category":"Sketch","year":"2023",'
        '"thumbnail":"../imagenes/Thumbnails/sketch.jpg",'
        '"image":"../imagenes/artworks/sketch1.jpg",'
        '"alt":"First sketch.","description":"Five sketches.",'
        '"tags":["Sketch"],'
        '"images":['
        '{"src":"../imagenes/artworks/sketch1.jpg","alt":"Main again"},'
        '{"src":"../imagenes/artworks/sketch2.jpg","alt":"Second sketch",'
        '"thumbnail":"../imagenes/Thumbnails/sketch2.jpg"},'
        '"../imagenes/artworks/sketch3.jpg"]}]';
    final List<JsonGalleryItem> items = readJsonGallerySection(
      spec,
      spec.sections.first,
      body,
    );
    expect(items.single.extraImages.length, 2);
    expect(items.single.extraImages.first.alt, 'Second sketch');
    const CustomHostSource source = CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: 'Okami Arata',
      host: 'okamiarata.xyz',
      baseUrl: 'https://okamiarata.xyz',
      signInMethod: 'Guest',
      websiteSession: false,
      defaultRating: 'q',
    );
    final List<Post> posts = jsonGalleryPosts(
      source,
      spec,
      spec.sections.first,
      body,
    );
    expect(posts.length, 1);
    final Post root = posts.single;
    expect(root.relationships.hasChildren, isTrue);
    expect(root.relationships.children.length, 2);
    expect(root.pools, [root.id]);
    expect(root.description, contains('First sketch.'));
    expect(root.description, isNot(contains('more image')));
    final List<Post> children = jsonGalleryChildrenOf(root.id);
    expect(children.length, 2);
    expect(children.first.relationships.parentId, root.id);
    expect(children.first.file, endsWith('/sketch2.jpg'));
    expect(children.first.sample, endsWith('/Thumbnails/sketch2.jpg'));
    expect(children.first.description, contains('Second sketch'));
    expect(children.first.relationships.children, [children.last.id]);
    expect(
      jsonGalleryChildPost(children.last.id)?.file,
      endsWith('/sketch3.jpg'),
    );
  });

  test('§353 profile reuses detail avatar, relative spec resolves', () {
    const JsonGallerySpec spec = JsonGallerySpec(
      name: 'Relative Avatar Site',
      host: 'relative.example',
      artist: 'Relative Artist',
      artistAvatar: 'avatars/me.jpg',
      sections: [
        JsonGallerySection(
          label: 'Artwork',
          jsonUrl: 'https://relative.example/data/artworks.json',
          detailTemplate: 'https://relative.example/detail.html?id={id}',
        ),
      ],
    );
    expect(spec.validate(), isEmpty);
    const CustomHostSource source = CustomHostSource(
      id: CustomHostSourceId.userJson,
      name: 'Relative Avatar Site',
      host: 'relative.example',
      baseUrl: 'https://relative.example',
      signInMethod: 'Guest',
      websiteSession: false,
      defaultRating: 'q',
    );
    jsonGalleryPosts(
      source,
      spec,
      spec.sections.first,
      '[{"id":"a","title":"A","image":"a.jpg"}]',
    );
    const String expected = 'https://relative.example/data/avatars/me.jpg';
    expect(
      authorAvatarFor(host: 'relative.example', username: 'Relative Artist'),
      expected,
    );
    // Profile with no own avatarUrl gets the detail URL.
    expect(
      resolvedAuthorAvatar(
        host: 'https://relative.example',
        username: 'Relative Artist',
        avatarUrl: null,
      ),
      expected,
    );
    // A profile's own URL still wins.
    expect(
      resolvedAuthorAvatar(
        host: 'relative.example',
        username: 'Relative Artist',
        avatarUrl: 'https://relative.example/own.jpg',
      ),
      'https://relative.example/own.jpg',
    );
  });

  test('§278 optional likes spec and state', () {
    final JsonGallerySpec base = _spec();
    expect(base.hasLikes, isFalse);
    final JsonGallerySpec spec = JsonGallerySpec(
      name: base.name,
      host: base.host,
      artist: base.artist,
      sections: base.sections,
      loginUrl: 'https://okamiarata.xyz/login.html',
      likeUrlTemplate: 'https://okamiarata.xyz/like?id={id}',
      csrfUrl: 'https://okamiarata.xyz/csrf.json',
    );
    expect(spec.hasLikes, isTrue);
    expect(spec.validate(), isEmpty);
    final JsonGallerySpec? back = JsonGallerySpec.decode(spec.encode());
    expect(back?.likeUrlTemplate, spec.likeUrlTemplate);
    expect(back?.loginUrl, spec.loginUrl);
    expect(
      JsonGallerySpec(
        name: base.name,
        host: base.host,
        artist: base.artist,
        sections: base.sections,
        likeUrlTemplate: 'https://evil.example/like?id={id}',
      ).validate(),
      isNotEmpty,
    );
    const String body =
        '[{"id":"a","title":"A","image":"https://okamiarata.xyz/a.jpg",'
        '"liked":true,"likes":7}]';
    final JsonGalleryItem item = readJsonGallerySection(
      spec,
      spec.sections.first,
      body,
    ).single;
    expect(item.liked, isTrue);
    expect(item.likes, 7);
  });
  test('§354 auth modes, endpoints, no secrets exported', () {
    final JsonGallerySpec base = _spec();
    final JsonGallerySpec spec = JsonGallerySpec(
      name: base.name,
      host: base.host,
      artist: base.artist,
      sections: base.sections,
      authMode: 'web+oauth',
      loginUrl: 'https://okamiarata.xyz/login.html',
      oauthAuthorizeUrl: 'https://okamiarata.xyz/oauth/authorize',
      oauthTokenUrl: 'https://okamiarata.xyz/oauth/token',
      oauthClientId: 'public-client',
      oauthScopes: 'read follows',
      favouritesUrlTemplate:
          'https://okamiarata.xyz/api/favourites?user={username}',
      followsUrlTemplate: 'https://okamiarata.xyz/api/follows',
      followUrlTemplate: 'https://okamiarata.xyz/api/follow/{artist}',
      postUpdatesUrlTemplate: 'https://okamiarata.xyz/api/updates',
    );
    expect(spec.validate(), isEmpty);
    expect(spec.authWeb && spec.authOAuth, isTrue);
    expect(spec.oauthRedirectUri, 'fluffyhoof://oauth/custom/okamiarata.xyz');
    final String encoded = spec.encode();
    expect(encoded.contains('clientSecret'), isFalse);
    expect(encoded.contains('access_token'), isFalse);
    final JsonGallerySpec? back = JsonGallerySpec.decode(
      encoded.replaceFirst(
        '"authMode"',
        '"apiKey":"SECRET","pat":"SECRET",'
            '"clientSecret":"SECRET","authMode"',
      ),
    );
    expect(back?.authMode, 'web+oauth');
    expect(back?.encode().contains('SECRET'), isFalse);
    // Endpoints without auth would be fake.
    expect(
      JsonGallerySpec(
        name: base.name,
        host: base.host,
        artist: base.artist,
        sections: base.sections,
        authMode: 'none',
        followsUrlTemplate: 'https://okamiarata.xyz/api/follows',
      ).validate(),
      isNotEmpty,
    );
    // API key / PAT placement.
    final JsonGallerySpec apiSpec = JsonGallerySpec(
      name: base.name,
      host: base.host,
      artist: base.artist,
      sections: base.sections,
      authMode: 'api-key',
      apiKeyQuery: 'api_key',
    );
    final JsonGalleryAuth auth = jsonGalleryAuthFor(apiSpec, {
      jsonGalleryApiKeyHeader: 'k123',
    });
    expect(auth.signedIn, isTrue);
    expect(auth.applyToUrl('https://okamiarata.xyz/x'), contains('api_key='));
    final JsonGallerySpec patSpec = JsonGallerySpec(
      name: base.name,
      host: base.host,
      artist: base.artist,
      sections: base.sections,
      authMode: 'pat',
    );
    expect(
      jsonGalleryAuthFor(patSpec, {
        jsonGalleryPatHeader: 'tok',
      }).headers['Authorization'],
      'Bearer tok',
    );
    // PKCE + authorize URI.
    final pkce = jsonGalleryOAuthPkce();
    final Uri uri = jsonGalleryOAuthAuthorizeUri(
      spec,
      state: pkce.state,
      challenge: pkce.challenge,
    );
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['client_secret'], isNull);
    expect(
      isJsonGalleryOAuthCallback(
        spec,
        Uri.parse('fluffyhoof://oauth/custom/okamiarata.xyz?code=x'),
      ),
      isTrue,
    );
    // Follows payload shapes.
    expect(
      jsonGalleryFollowsOf(
        {
          'follows': [
            {'name': 'A', 'avatar': '/a.png'},
            'B',
          ],
        },
        base: Uri.parse('https://okamiarata.xyz/api/follows'),
      ).map((a) => a.name),
      ['A', 'B'],
    );
  });

  test('§355 read-only sources hide account sections', () async {
    // Custom Host read-only: no profile/favourites/follows.
    expect(sourceHasProfileSection('artistalley.org'), isFalse);
    expect(sourceHasFavouritesSection('artistalley.org'), isFalse);
    expect(sourceHasFollowsSection('artistalley.org'), isFalse);
    expect(sourceHasPostUpdatesSection('artistalley.org'), isFalse);
    expect(galleryFavouritesIncludesHost('artistalley.org'), isFalse);
    // Real account sources keep theirs.
    expect(sourceHasFavouritesSection('pixiv.net'), isTrue);
    expect(sourceHasFollowsSection('pixiv.net'), isTrue);
    // Dev Tools: only explicitly assigned sections.
    final JsonGallerySpec base = _spec();
    await JsonGallerySpecs.instance.save(base);
    addTearDown(() => JsonGallerySpecs.instance.remove(base.host));
    expect(sourceHasProfileSection(base.host), isTrue); // artist assigned
    expect(sourceHasFavouritesSection(base.host), isFalse);
    expect(sourceHasFollowsSection(base.host), isFalse);
    expect(sourceHasPostUpdatesSection(base.host), isFalse);
    await JsonGallerySpecs.instance.save(
      JsonGallerySpec(
        name: base.name,
        host: base.host,
        artist: '',
        sections: base.sections,
        authMode: 'pat',
        favouritesUrlTemplate: 'https://okamiarata.xyz/api/favourites',
        followsUrlTemplate: 'https://okamiarata.xyz/api/follows',
      ),
    );
    expect(sourceHasProfileSection(base.host), isFalse);
    expect(sourceHasFavouritesSection(base.host), isTrue);
    expect(sourceHasFollowsSection(base.host), isTrue);
    expect(sourceHasPostUpdatesSection(base.host), isFalse);
    expect(galleryFavouritesIncludesHost(base.host), isTrue);
  });
}
