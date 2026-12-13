/// §261: user-built JSON gallery Custom Hosts (Dev Tools).
///
/// A site whose gallery page is rendered by JavaScript from a
/// public JSON file (the shape okamiarata.xyz uses:
/// artwork.html fetches artworks.json, commissions.html fetches
/// commissions.json) cannot be read by the HTML card parser,
/// but it needs no bespoke adapter either: the owner declares
/// the JSON URL(s), the detail-link template and the field
/// names in Dev Tools, saves the spec on this device, and then
/// adds the host like any other Custom Host. Nothing here is a
/// preset: no spec ships with the app, reads are guest-only,
/// https-only and stay on the declared host.
library;

import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:shared_preferences/shared_preferences.dart';

/// §274: a JSON description may carry inserted HTML (`<br>`,
/// `<a href=…>`, `<p>`, `<b>`… — Okami's own descriptions do).
/// Convert it to the DText the description card renders: breaks
/// become newlines, links become `"label":url` (relative hrefs
/// resolved against [base], the JSON URL), emphasis becomes
/// `[b]`/`[i]`/`[u]`/`[s]`, entities decode, script/style drop.
/// Plain text (including DText the owner wrote) passes through.
String jsonDescriptionText(String raw, {String base = ''}) {
  final String text = raw.trim();
  if (text.isEmpty ||
      !RegExp(
        r'<\s*/?\s*(br|p|div|a|b|strong|i|em|u|s|strike|del|span|ul|ol|li|blockquote|code|pre|h[1-6]|img|hr|table|tr|td|th)\b',
        caseSensitive: false,
      ).hasMatch(text)) {
    return text;
  }
  final dom.Document doc = html_parser.parse(text);
  final StringBuffer out = StringBuffer();
  void newline() {
    if (out.isNotEmpty && !out.toString().endsWith('\n')) out.write('\n');
  }

  void walk(dom.Node node) {
    if (node is dom.Text) {
      out.write(node.text.replaceAll(RegExp(r'[ \t]+'), ' '));
      return;
    }
    if (node is! dom.Element) return;
    final String tag = node.localName ?? '';
    switch (tag) {
      case 'script' || 'style' || 'noscript':
        return;
      case 'br':
        out.write('\n');
        return;
      case 'hr':
        newline();
        out.write('---\n');
        return;
      case 'img':
        final String alt = (node.attributes['alt'] ?? '').trim();
        if (alt.isNotEmpty) out.write(alt);
        return;
      case 'a':
        final String label = node.text.trim().replaceAll('"', "'");
        final String href = (node.attributes['href'] ?? '').trim();
        final Uri? resolved = href.isEmpty
            ? null
            : Uri.tryParse(base)?.resolve(href) ?? Uri.tryParse(href);
        if (label.isEmpty) return;
        if (resolved != null &&
            (resolved.scheme == 'http' || resolved.scheme == 'https')) {
          out.write('"$label":$resolved');
        } else {
          out.write(label);
          if (href.isNotEmpty && href != label) out.write(' ($href)');
        }
        return;
      case 'b' || 'strong':
        out.write('[b]');
        node.nodes.forEach(walk);
        out.write('[/b]');
        return;
      case 'i' || 'em':
        out.write('[i]');
        node.nodes.forEach(walk);
        out.write('[/i]');
        return;
      case 'u':
        out.write('[u]');
        node.nodes.forEach(walk);
        out.write('[/u]');
        return;
      case 's' || 'strike' || 'del':
        out.write('[s]');
        node.nodes.forEach(walk);
        out.write('[/s]');
        return;
      case 'code':
        out.write('`');
        node.nodes.forEach(walk);
        out.write('`');
        return;
      case 'blockquote':
        newline();
        out.write('[quote]');
        node.nodes.forEach(walk);
        out.write('[/quote]');
        newline();
        return;
      case 'li':
        newline();
        out.write('* ');
        node.nodes.forEach(walk);
        newline();
        return;
      case 'p' ||
          'div' ||
          'section' ||
          'article' ||
          'ul' ||
          'ol' ||
          'table' ||
          'tr' ||
          'h1' ||
          'h2' ||
          'h3' ||
          'h4' ||
          'h5' ||
          'h6' ||
          'pre':
        newline();
        node.nodes.forEach(walk);
        newline();
        if (tag == 'p') out.write('\n');
        return;
      default:
        node.nodes.forEach(walk);
    }
  }

  doc.body?.nodes.forEach(walk);
  return out
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

class JsonGallerySection {
  const JsonGallerySection({
    required this.label,
    required this.jsonUrl,
    required this.detailTemplate,
    this.listingUrl = '',
    this.searchParam = 'q',
    this.filterParam = 'filter',
    this.tagParam = 'tag',
    this.artistParam = 'artist',
  });

  final String label;
  final String jsonUrl;

  /// §263: listing page whose search/category links resolve
  /// in Gallery (`?q=` / `?filter=`, artwork + commissions).
  final String listingUrl;
  final String searchParam;
  final String filterParam;
  final String tagParam;
  final String artistParam;

  /// Detail link with `{id}` where the item id goes, e.g.
  /// `https://example.com/artwork_detail.html?id={id}`.
  final String detailTemplate;

  Map<String, Object?> toJson() => {
    'label': label,
    'jsonUrl': jsonUrl,
    'detailTemplate': detailTemplate,
    if (listingUrl.isNotEmpty) 'listingUrl': listingUrl,
    'searchParam': searchParam,
    'filterParam': filterParam,
    'tagParam': tagParam,
    'artistParam': artistParam,
  };

  static JsonGallerySection? fromJson(Object? value) {
    if (value is! Map) return null;
    final String jsonUrl = '${value['jsonUrl'] ?? ''}'.trim();
    if (jsonUrl.isEmpty) return null;
    return JsonGallerySection(
      label: '${value['label'] ?? ''}'.trim(),
      jsonUrl: jsonUrl,
      detailTemplate: '${value['detailTemplate'] ?? ''}'.trim(),
      listingUrl: '${value['listingUrl'] ?? ''}'.trim(),
      searchParam: '${value['searchParam'] ?? 'q'}'.trim(),
      filterParam: '${value['filterParam'] ?? 'filter'}'.trim(),
      tagParam: '${value['tagParam'] ?? 'tag'}'.trim(),
      artistParam: '${value['artistParam'] ?? 'artist'}'.trim(),
    );
  }
}

/// Field names inside one JSON item. Defaults match the common
/// portfolio shape; Dev Tools auto-detects and lets the owner
/// correct every name before saving.
class JsonGalleryFields {
  const JsonGalleryFields({
    this.id = 'id',
    this.title = 'title',
    this.thumbnail = 'thumbnail',
    this.image = 'image',
    this.description = 'description',
    this.tags = 'tags',
    this.category = 'category',
    this.year = 'year',
    this.images = 'images',
    this.rating = 'rating',
    this.artist = 'artist',
    this.artistAvatar = 'artistAvatar',
    this.liked = 'liked',
    this.likes = 'likes',
  });

  final String id;
  final String title;
  final String thumbnail;
  final String image;
  final String description;

  final String tags;
  final String category;
  final String year;
  final String images;

  /// Explicit rating/NSFW field when the JSON carries one
  /// (`rating`, `nsfw`, `is_nsfw`, `adult`, ...). Sites with
  /// an SFW/NSFW switch usually signal adult items only by
  /// tag; then this field simply never appears.
  final String rating;

  /// §269: optional per-item artist (`artist`, also read
  /// from `author`/`creator`/`uploader`/`artists`). A
  /// personal page can omit it and declare one artist for
  /// the whole spec instead; when an item carries its own,
  /// that artist wins for that post.
  final String artist;

  /// §270: optional profile image for the item artist,
  /// either beside it (`artistAvatar`, also read from
  /// `avatar`/`profileImage`) or inside an artist object
  /// (`{"name": ..., "avatar": ...}`).
  final String artistAvatar;

  /// §278: optional per-user like state/count. Only
  /// meaningful when the JSON is personalized for the
  /// signed-in session (the app sends its cookie on the
  /// JSON read); guest JSON omits [liked].
  final String liked;
  final String likes;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'thumbnail': thumbnail,
    'image': image,
    'description': description,
    'tags': tags,
    'category': category,
    'year': year,
    'images': images,
    'rating': rating,
    'artist': artist,
    'artistAvatar': artistAvatar,
    'liked': liked,
    'likes': likes,
  };

  static JsonGalleryFields fromJson(Object? value) {
    if (value is! Map) return const JsonGalleryFields();
    String pick(String key, String fallback) {
      final String text = '${value[key] ?? ''}'.trim();
      return text.isEmpty ? fallback : text;
    }

    const JsonGalleryFields d = JsonGalleryFields();
    return JsonGalleryFields(
      id: pick('id', d.id),
      title: pick('title', d.title),
      thumbnail: pick('thumbnail', d.thumbnail),
      image: pick('image', d.image),
      description: pick('description', d.description),
      tags: pick('tags', d.tags),
      category: pick('category', d.category),
      year: pick('year', d.year),
      images: pick('images', d.images),
      rating: pick('rating', d.rating),
      artist: pick('artist', d.artist),
      artistAvatar: pick('artistAvatar', d.artistAvatar),
      liked: pick('liked', d.liked),
      likes: pick('likes', d.likes),
    );
  }
}

class JsonGallerySpec {
  const JsonGallerySpec({
    required this.name,
    required this.host,
    required this.artist,
    required this.sections,
    this.fields = const JsonGalleryFields(),
    this.defaultRating = 'q',
    this.feedUrl = '',
    this.feedEntryTemplate = '',
    this.artistAvatar = '',
    this.ownerArtist = '',
    this.faviconUrl = '',
    this.loginUrl = '',
    this.likeUrlTemplate = '',
    this.unlikeUrlTemplate = '',
    this.csrfUrl = '',
    this.nsfwTags = const ['nsfw', 'adult', 'explicit', 'r18', '18+'],
  });

  final String name;
  final String host;
  final String artist;
  final List<JsonGallerySection> sections;
  final JsonGalleryFields fields;

  /// Rating for items with no NSFW tag signal: `s` only when
  /// the owner declares the gallery safe, otherwise `q`.
  final String defaultRating;

  /// §263: the site's own journal/feed (page or JSON) and its
  /// entry link template, declared by the owner in Dev Tools.
  final String feedUrl;
  final String feedEntryTemplate;

  /// §270: profile image for the declared gallery artist
  /// (personal page), shown on their Profile.
  final String artistAvatar;

  /// §270: optional line naming which artist in a
  /// multi-artist JSON is the site owner ("you"), so
  /// Profile detects only that artist's content. Empty on
  /// a personal page: the spec-wide [artist] is the owner.
  final String ownerArtist;

  /// §272: the site's own favicon, detected from its page
  /// (`<link rel="icon">`) or declared in Dev Tools; used
  /// as the source icon instead of the generic globe.
  final String faviconUrl;

  /// §278: optional sign-in + likes. Empty (the default,
  /// e.g. a personal page with no accounts) keeps the
  /// source guest read-only. Declaring [likeUrlTemplate]
  /// opts into website-session likes: [loginUrl] is where
  /// the session capture opens, POST likes and DELETE (or
  /// [unlikeUrlTemplate]) unlikes, both https on [host]
  /// with `{id}` = the stable JSON item id.
  final String loginUrl;
  final String likeUrlTemplate;
  final String unlikeUrlTemplate;

  /// Optional same-host endpoint returning JSON
  /// `{"csrfToken": "..."}` for the signed-in session;
  /// sent back as `X-CSRF-Token` on the like write.
  final String csrfUrl;
  final List<String> nsfwTags;

  bool get hasLikes => likeUrlTemplate.trim().isNotEmpty;

  /// The artist Profile belongs to: the declared owner in
  /// a multi-artist JSON, else the whole-gallery artist.
  String get profileArtist =>
      ownerArtist.trim().isNotEmpty ? ownerArtist.trim() : artist.trim();

  String get baseUrl => 'https://$host';

  /// Honest validation errors; empty means the spec can save.
  List<String> validate() {
    final List<String> errors = [];
    if (name.trim().isEmpty) errors.add('Name is empty.');
    if (!RegExp(r'^[a-z0-9.-]+\.[a-z]{2,}$').hasMatch(host)) {
      errors.add('Host must be a bare host like example.com.');
    }
    if (sections.isEmpty) errors.add('Add at least one section.');
    for (final JsonGallerySection section in sections) {
      final Uri? json = Uri.tryParse(section.jsonUrl);
      if (json == null || json.scheme != 'https' || json.host.isEmpty) {
        errors.add('Section "${section.label}": JSON URL must be https.');
      } else if (_bare(json.host) != host) {
        errors.add(
          'Section "${section.label}": JSON must stay on $host '
          '(reads never leave the declared host).',
        );
      }
      if (!section.detailTemplate.contains('{id}')) {
        errors.add('Section "${section.label}": detail template needs {id}.');
      }
      if (section.listingUrl.isNotEmpty) {
        final Uri? listing = Uri.tryParse(section.listingUrl);
        if (listing == null ||
            listing.scheme != 'https' ||
            _bare(listing.host) != host) {
          errors.add(
            'Section "${section.label}": listing URL must be '
            'https on $host.',
          );
        }
      }
    }
    if (feedUrl.isNotEmpty) {
      final Uri? feed = Uri.tryParse(feedUrl);
      if (feed == null || feed.scheme != 'https' || _bare(feed.host) != host) {
        errors.add('Feed URL must be https on $host.');
      }
    }
    if (feedEntryTemplate.isNotEmpty && !feedEntryTemplate.contains('{id}')) {
      errors.add('Feed entry template needs {id}.');
    }
    if (artistAvatar.isNotEmpty) {
      final Uri? avatar = Uri.tryParse(artistAvatar);
      if (avatar == null || avatar.scheme != 'https' || avatar.host.isEmpty) {
        errors.add('Artist profile image must be an https URL.');
      }
    }
    if (faviconUrl.isNotEmpty) {
      final Uri? icon = Uri.tryParse(faviconUrl);
      if (icon == null || icon.scheme != 'https' || icon.host.isEmpty) {
        errors.add('Favicon must be an https URL.');
      }
    }
    for (final (String label, String value) in [
      ('Login URL', loginUrl),
      ('CSRF URL', csrfUrl),
    ]) {
      if (value.isEmpty) continue;
      final Uri? uri = Uri.tryParse(value);
      if (uri == null || uri.scheme != 'https' || _bare(uri.host) != host) {
        errors.add('$label must be https on $host.');
      }
    }
    for (final (String label, String value) in [
      ('Like URL template', likeUrlTemplate),
      ('Unlike URL template', unlikeUrlTemplate),
    ]) {
      if (value.isEmpty) continue;
      final Uri? uri = Uri.tryParse(value.replaceAll('{id}', 'x'));
      if (!value.contains('{id}') ||
          uri == null ||
          uri.scheme != 'https' ||
          _bare(uri.host) != host) {
        errors.add('$label must be https on $host with {id}.');
      }
    }
    if (unlikeUrlTemplate.isNotEmpty && !hasLikes) {
      errors.add('Unlike URL needs a like URL template.');
    }
    if (!const {'s', 'q', 'e'}.contains(defaultRating)) {
      errors.add('Default rating must be s, q or e.');
    }
    return errors;
  }

  Map<String, Object?> toJson() => {
    'kind': 'fluffyhoof-json-gallery',
    'version': 1,
    'name': name,
    'host': host,
    'artist': artist,
    'defaultRating': defaultRating,
    if (feedUrl.isNotEmpty) 'feedUrl': feedUrl,
    if (feedEntryTemplate.isNotEmpty) 'feedEntryTemplate': feedEntryTemplate,
    if (artistAvatar.isNotEmpty) 'artistAvatar': artistAvatar,
    if (ownerArtist.isNotEmpty) 'ownerArtist': ownerArtist,
    if (faviconUrl.isNotEmpty) 'faviconUrl': faviconUrl,
    if (loginUrl.isNotEmpty) 'loginUrl': loginUrl,
    if (likeUrlTemplate.isNotEmpty) 'likeUrlTemplate': likeUrlTemplate,
    if (unlikeUrlTemplate.isNotEmpty) 'unlikeUrlTemplate': unlikeUrlTemplate,
    if (csrfUrl.isNotEmpty) 'csrfUrl': csrfUrl,
    'nsfwTags': nsfwTags,
    'fields': fields.toJson(),
    'sections': [for (final s in sections) s.toJson()],
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  static JsonGallerySpec? decode(String text) {
    final Object? value = jsonDecode(text);
    if (value is! Map) return null;
    final List<JsonGallerySection> sections = [
      for (final Object? s in (value['sections'] as List? ?? const []))
        ?JsonGallerySection.fromJson(s),
    ];
    final String host = _bare('${value['host'] ?? ''}');
    if (host.isEmpty || sections.isEmpty) return null;
    return JsonGallerySpec(
      name: '${value['name'] ?? host}'.trim(),
      host: host,
      artist: '${value['artist'] ?? ''}'.trim(),
      sections: sections,
      fields: JsonGalleryFields.fromJson(value['fields']),
      defaultRating: '${value['defaultRating'] ?? 'q'}'.trim(),
      feedUrl: '${value['feedUrl'] ?? ''}'.trim(),
      feedEntryTemplate: '${value['feedEntryTemplate'] ?? ''}'.trim(),
      artistAvatar: '${value['artistAvatar'] ?? ''}'.trim(),
      ownerArtist:
          '${value['ownerArtist'] ?? value['you'] ?? value['me'] ?? ''}'.trim(),
      faviconUrl: '${value['faviconUrl'] ?? value['favicon'] ?? ''}'.trim(),
      loginUrl: '${value['loginUrl'] ?? ''}'.trim(),
      likeUrlTemplate: '${value['likeUrlTemplate'] ?? ''}'.trim(),
      unlikeUrlTemplate: '${value['unlikeUrlTemplate'] ?? ''}'.trim(),
      csrfUrl: '${value['csrfUrl'] ?? ''}'.trim(),
      nsfwTags: [
        for (final Object? t in (value['nsfwTags'] as List? ?? const []))
          '$t'.trim().toLowerCase(),
      ].where((t) => t.isNotEmpty).toList(),
    );
  }
}

String _bare(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  if (name.startsWith('www.')) name = name.substring(4);
  return name.split('/').first;
}

/// Saved specs, on this device only. Loaded lazily; the
/// registry lookup is synchronous over the in-memory copy.
class JsonGallerySpecs {
  JsonGallerySpecs._();
  static final JsonGallerySpecs instance = JsonGallerySpecs._();

  static const String _key = 'devTools.jsonGallerySpecs.v1';
  final Map<String, JsonGallerySpec> _byHost = {};
  bool _loaded = false;

  List<JsonGallerySpec> get all => _byHost.values.toList();

  JsonGallerySpec? forHost(String host) => _byHost[_bare(host)];

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String text in prefs.getStringList(_key) ?? const []) {
        final JsonGallerySpec? spec = JsonGallerySpec.decode(text);
        if (spec != null) _byHost[spec.host] = spec;
      }
    } on Object {
      // A broken stored spec never blocks the app.
    }
  }

  Future<void> save(JsonGallerySpec spec) async {
    await load();
    _byHost[spec.host] = spec;
    await _persist();
  }

  Future<void> remove(String host) async {
    await load();
    _byHost.remove(_bare(host));
    await _persist();
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [
      for (final JsonGallerySpec spec in _byHost.values) spec.encode(),
    ]);
  }
}

/// What the page analyzer found in one listing page's HTML.
class JsonGalleryPageReport {
  const JsonGalleryPageReport({
    required this.jsonUrls,
    required this.hasOgImage,
    required this.hasCanonical,
    required this.feedUrls,
    required this.detailIdLinks,
    required this.imageCount,
    required this.nsfwGate,
    this.nsfwSwitch = false,
    this.searchParam,
    this.filterParam,
    this.tagParam,
    this.artistParam,
    this.journalFeedUrl,
    this.journalEntryTemplate,
    this.faviconUrl,
  });

  /// Same-host `.json` URLs the page fetches or links.
  final List<String> jsonUrls;
  final bool hasOgImage;
  final bool hasCanonical;
  final List<String> feedUrls;

  /// Detail links carrying `?id=` (the portfolio pattern).
  final int detailIdLinks;
  final int imageCount;
  final bool nsfwGate;

  /// §262: the page itself carries an SFW/NSFW switch (the
  /// okamiarata.xyz pattern). That switch is the site's rating
  /// mechanism: adult items are the ones its JSON tags NSFW,
  /// everything else is safe. It is not a missing tag.
  final bool nsfwSwitch;

  /// §263/§276: `?q=` search, `?filter=` category,
  /// `?tag=` journal/tag and `?artist=` artist
  /// parameters the listing page itself reads.
  final String? searchParam;
  final String? filterParam;
  final String? tagParam;
  final String? artistParam;

  /// §263: journal page rendered from a same-host JSON: that
  /// JSON is the site's own feed, entries link by template.
  final String? journalFeedUrl;
  final String? journalEntryTemplate;

  /// §272: favicon the page declares (`<link rel="icon">`
  /// / apple-touch-icon), absolute; null when it declares
  /// none (the source icon then tries /favicon.ico).
  final String? faviconUrl;
}

/// §272: the favicon a page declares, preferring a raster
/// icon Flutter can decode (png/jpg/webp/ico) over svg.
String? jsonGalleryFaviconFromHtml(String html, String pageUrl) {
  final Uri base = Uri.parse(pageUrl);
  final List<({int score, String url})> found = [];
  for (final RegExpMatch m in RegExp(
    r'<link[^>]+>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String tag = m.group(0)!;
    final String? rel = RegExp(
      r'''rel=["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(tag)?.group(1)?.toLowerCase();
    if (rel == null || !(rel.contains('icon') || rel.contains('apple-touch'))) {
      continue;
    }
    final String? href = RegExp(
      r'''href=["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(tag)?.group(1);
    if (href == null || href.trim().isEmpty) continue;
    final Uri resolved = base.resolve(href.trim());
    if (resolved.scheme != 'https' && resolved.scheme != 'http') continue;
    final String path = resolved.path.toLowerCase();
    int score = rel.contains('apple-touch') ? 3 : 2;
    if (path.endsWith('.png')) score += 4;
    if (path.endsWith('.ico')) score += 3;
    if (path.endsWith('.jpg') || path.endsWith('.webp')) score += 2;
    if (path.endsWith('.svg')) score -= 4;
    final int size =
        int.tryParse(RegExp(r'(\d+)x\d+').firstMatch(tag)?.group(1) ?? '') ?? 0;
    found.add((score: score * 1000 + size, url: resolved.toString()));
  }
  if (found.isEmpty) return null;
  found.sort((a, b) => b.score.compareTo(a.score));
  return found.first.url;
}

JsonGalleryPageReport analyzeJsonGalleryPage(String html, String pageUrl) {
  final Uri base = Uri.parse(pageUrl);
  final Set<String> jsonUrls = {};
  for (final RegExpMatch m in RegExp(
    r'''(?:fetch\(|src=|href=)["']([^"']+\.json[^"']*)["']''',
  ).allMatches(html)) {
    final Uri resolved = base.resolve(m.group(1)!);
    if (_bare(resolved.host) == _bare(base.host)) {
      jsonUrls.add(resolved.toString());
    }
  }
  final Set<String> feeds = {};
  for (final RegExpMatch m in RegExp(
    r'''<link[^>]+rel=["']alternate["'][^>]*>''',
    caseSensitive: false,
  ).allMatches(html)) {
    final String? href = RegExp(
      r'''href=["']([^"']+)["']''',
    ).firstMatch(m.group(0)!)?.group(1);
    if (href != null) feeds.add(base.resolve(href).toString());
  }
  final String lower = html.toLowerCase();
  String? param(List<String> names) {
    for (final String name in names) {
      if (lower.contains('.get("$name")') ||
          lower.contains(".get('$name')") ||
          lower.contains('data-$name') ||
          lower.contains('?$name=') ||
          lower.contains('&$name=')) {
        return name;
      }
    }
    return null;
  }

  final String? journalJson = jsonUrls
      .where((url) => Uri.parse(url).pathSegments.last.contains('journal'))
      .firstOrNull;
  final bool journal =
      journalJson != null ||
      lower.contains('journal_entry') ||
      RegExp(r'<title>[^<]*journal').hasMatch(lower);
  return JsonGalleryPageReport(
    jsonUrls: jsonUrls.toList(),
    hasOgImage: html.contains('og:image'),
    hasCanonical: RegExp(
      r'''rel=["']canonical["']''',
      caseSensitive: false,
    ).hasMatch(html),
    feedUrls: feeds.toList(),
    detailIdLinks: RegExp(r'\?id=').allMatches(html).length,
    imageCount: RegExp(r'<img\b', caseSensitive: false).allMatches(html).length,
    nsfwGate: RegExp(
      r'contenido para adultos|adult content|nsfw',
      caseSensitive: false,
    ).hasMatch(html),
    nsfwSwitch: _hasSfwNsfwSwitch(html),
    searchParam: param(const ['q', 'search', 'query']),
    filterParam: param(const ['filter', 'category']),
    tagParam: param(const ['tag']),
    artistParam: param(const ['artist']),
    journalFeedUrl: journal ? (journalJson ?? pageUrl) : null,
    journalEntryTemplate: journal
        ? base
              .resolve('journal_entry.html?id={id}')
              .toString()
              .replaceAll('%7Bid%7D', '{id}')
        : null,
    faviconUrl: jsonGalleryFaviconFromHtml(html, pageUrl),
  );
}

/// §262: an SFW/NSFW switch on the listing page: a checkbox/
/// switch control labelled or wired for sfw/nsfw, or script
/// state toggling between the two labels.
bool _hasSfwNsfwSwitch(String html) {
  final String lower = html.toLowerCase();
  final bool control = RegExp(r"""<input[^>]+type=["']checkbox["'][^>]*>""")
      .allMatches(lower)
      .any((m) => RegExp(r'sfw|nsfw|adult').hasMatch(m.group(0)!));
  if (control) return true;
  if (RegExp(r"""role=["']switch["'][^>]{0,200}(sfw|nsfw)""").hasMatch(lower)) {
    return true;
  }
  if (RegExp(
    r"""(id|class)=["'][^"']*(sfw|nsfw)[^"']*(toggle|switch)""",
  ).hasMatch(lower)) {
    return true;
  }
  // Script-driven switch: both labels plus a toggle/filter
  // over the NSFW tag (how okamiarata.xyz filters its JSON).
  return lower.contains('sfw') &&
      lower.contains('nsfw') &&
      RegExp(r"""toggle|switch|filter|includes\(\s*["']nsfw""").hasMatch(lower);
}

/// Rating signal of one raw JSON item, or null when it carries
/// none: an explicit rating/NSFW field wins, then NSFW tags.
String? jsonGalleryItemRating(
  Map<String, Object?> raw,
  JsonGalleryFields fields,
  List<String> nsfwTags,
) {
  for (final String key in <String>{
    fields.rating,
    'rating',
    'nsfw',
    'is_nsfw',
    'isNsfw',
    'adult',
    'is_adult',
    'mature',
    'sfw',
    'is_sfw',
  }) {
    if (!raw.containsKey(key)) continue;
    final Object? value = raw[key];
    if (value is bool) {
      final bool safeField = key.contains('sfw') && !key.contains('nsfw');
      return (safeField ? !value : value) ? 'e' : 's';
    }
    final String text = '$value'.trim().toLowerCase();
    if (const {'s', 'safe', 'sfw', 'general', 'false', '0'}.contains(text)) {
      return 's';
    }
    if (const {'q', 'questionable', 'suggestive'}.contains(text)) return 'q';
    if (const {
      'e',
      'explicit',
      'nsfw',
      'adult',
      'mature',
      'r18',
      '18+',
      'true',
      '1',
    }.contains(text)) {
      return 'e';
    }
  }
  final Object? tags = raw[fields.tags];
  final List<String> tagList = switch (tags) {
    final List list => [for (final Object? t in list) '$t'.trim()],
    final String text => text.split(RegExp(r'[,;]')),
    _ => const <String>[],
  };
  if (tagList.any((t) => nsfwTags.contains(t.trim().toLowerCase()))) {
    return 'e';
  }
  return null;
}

/// One gallery item read through a spec, URLs already absolute.
class JsonGalleryItem {
  const JsonGalleryItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    required this.sectionLabel,
    this.thumbnail,
    this.image,
    this.description = '',
    this.alt = '',
    this.tags = const [],
    this.category = '',
    this.categories = const [],
    this.techniques = const [],
    this.year = '',
    this.extraImages = const [],
    this.rating = 'q',
    this.artists = const [],
    this.artistProfiles = const [],
    this.liked = false,
    this.likes = 0,
  });

  final String id;
  final String title;
  final String detailUrl;
  final String sectionLabel;
  final String? thumbnail;
  final String? image;
  final String description;

  /// Alt text of the main image (the pool cover).
  final String alt;
  final List<String> tags;
  final String category;

  /// §275: every category the item declares (the field may
  /// be one string, a list, or {name} objects) — shown as
  /// its own Category tag group, searchable as
  /// `category:3d_render` (the site's `?filter=3D+Render`).
  final List<String> categories;

  /// §275: techniques / made-with lists, shown as their own
  /// Technique tag group instead of vanishing.
  final List<String> techniques;
  final String year;

  /// §277: additional images declared by the item
  /// (`images: [{src, alt, thumbnail}]` or plain URLs),
  /// excluding the main image. They become child posts
  /// and the item's pool, never just a count in text.
  final List<JsonGalleryImage> extraImages;
  final String rating;

  /// §269: artists declared by this item itself; empty on
  /// a personal page that declares one spec-wide artist.
  final List<String> artists;

  /// §270: the same artists with their optional profile
  /// images (absolute URLs), in declaration order.
  final List<JsonGalleryArtist> artistProfiles;
  final bool liked;
  final int likes;
}

/// §277: one additional image of a multi-image item.
class JsonGalleryImage {
  const JsonGalleryImage({required this.src, this.alt = '', this.thumbnail});

  final String src;
  final String alt;
  final String? thumbnail;
}

/// §270: one artist credit with an optional profile image.
class JsonGalleryArtist {
  const JsonGalleryArtist({required this.name, this.avatar});

  final String name;
  final String? avatar;
}

/// §270: artist-name comparison that ignores case and
/// space/underscore/hyphen separators, so the owner line
/// matches the JSON spelling of the same artist.
String jsonGalleryArtistKey(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

bool jsonGallerySameArtist(String a, String b) =>
    a.trim().isNotEmpty && jsonGalleryArtistKey(a) == jsonGalleryArtistKey(b);

/// The item list inside a decoded JSON payload: a root list,
/// or the first list-of-objects value of a root map.
List<Map<String, Object?>> jsonGalleryItemsOf(Object? decoded) {
  List<Object?>? list;
  if (decoded is List) {
    list = decoded;
  } else if (decoded is Map) {
    for (final Object? value in decoded.values) {
      if (value is List && value.any((e) => e is Map)) {
        list = value;
        break;
      }
    }
  }
  if (list == null) return const [];
  return [
    for (final Object? entry in list)
      if (entry is Map) entry.map((k, v) => MapEntry('$k', v)),
  ];
}

/// Auto-detected field names from a sample item, by the usual
/// portfolio aliases. Missing roles stay at the defaults so
/// the owner sees and fixes them in the builder.
JsonGalleryFields detectJsonGalleryFields(Map<String, Object?> sample) {
  String pick(List<String> aliases, String fallback) {
    for (final String alias in aliases) {
      if (sample.containsKey(alias)) return alias;
    }
    return fallback;
  }

  const JsonGalleryFields d = JsonGalleryFields();
  return JsonGalleryFields(
    id: pick(['id', 'slug', 'key'], d.id),
    title: pick(['title', 'name'], d.title),
    thumbnail: pick(['thumbnail', 'thumb', 'preview', 'cover'], d.thumbnail),
    image: pick(['image', 'file', 'full', 'src', 'url'], d.image),
    description: pick(['description', 'desc', 'caption', 'alt'], d.description),
    tags: pick(['tags', 'keywords'], d.tags),
    category: pick(['category', 'type', 'section'], d.category),
    year: pick(['year', 'date', 'created_at', 'createdAt'], d.year),
    images: pick(['images', 'gallery', 'pages'], d.images),
    artist: pick([
      'artist',
      'artists',
      'author',
      'creator',
      'uploader',
    ], d.artist),
    artistAvatar: pick([
      'artistAvatar',
      'avatar',
      'profileImage',
      'profile_image',
      'avatarUrl',
    ], d.artistAvatar),
    rating: pick([
      'rating',
      'nsfw',
      'is_nsfw',
      'isNsfw',
      'adult',
      'mature',
      'sfw',
    ], d.rating),
  );
}

/// §269/§270: per-item artists with optional profile
/// images, from the declared field or the usual aliases; a
/// string, a comma list, or a JSON list of names /
/// {name, avatar} objects. A sibling avatar field
/// (`artistAvatar`/`avatar`/`profileImage`) belongs to the
/// first artist. Empty when the item omits the artist
/// (personal page: the spec-wide artist applies).
List<JsonGalleryArtist> jsonGalleryItemArtistProfiles(
  Map<String, Object?> raw,
  JsonGalleryFields fields, {
  Uri? base,
}) {
  String? avatarOf(Map map) {
    for (final String key in const [
      'avatar',
      'artistAvatar',
      'profileImage',
      'profile_image',
      'avatarUrl',
      'image',
    ]) {
      final String text = '${map[key] ?? ''}'.trim();
      if (text.isNotEmpty) {
        return base == null ? text : base.resolve(text).toString();
      }
    }
    return null;
  }

  for (final String key in <String>{
    fields.artist,
    'artist',
    'artists',
    'author',
    'creator',
    'uploader',
  }) {
    if (!raw.containsKey(key)) continue;
    final List<JsonGalleryArtist> profiles = switch (raw[key]) {
      final List list => [
        for (final Object? e in list)
          if (e is Map)
            JsonGalleryArtist(
              name: '${e['name'] ?? e['artist'] ?? ''}'.trim(),
              avatar: avatarOf(e),
            )
          else
            JsonGalleryArtist(name: '$e'.trim()),
      ],
      final Map map => [
        JsonGalleryArtist(
          name: '${map['name'] ?? map['artist'] ?? ''}'.trim(),
          avatar: avatarOf(map),
        ),
      ],
      final String text => [
        for (final String name in text.split(RegExp(r'[,;]')))
          JsonGalleryArtist(name: name.trim()),
      ],
      _ => const <JsonGalleryArtist>[],
    }.where((artist) => artist.name.isNotEmpty).toList();
    if (profiles.isEmpty) continue;
    // Sibling avatar field: the first artist's profile image.
    if (profiles.first.avatar == null) {
      for (final String avatarKey in <String>{
        fields.artistAvatar,
        'artistAvatar',
        'avatar',
        'profileImage',
        'profile_image',
        'avatarUrl',
      }) {
        final String text = '${raw[avatarKey] ?? ''}'.trim();
        if (text.isEmpty) continue;
        profiles[0] = JsonGalleryArtist(
          name: profiles.first.name,
          avatar: base == null ? text : base.resolve(text).toString(),
        );
        break;
      }
    }
    return profiles;
  }
  return const [];
}

List<String> jsonGalleryItemArtists(
  Map<String, Object?> raw,
  JsonGalleryFields fields,
) => [
  for (final JsonGalleryArtist artist in jsonGalleryItemArtistProfiles(
    raw,
    fields,
  ))
    artist.name,
];

/// §270: optional root metadata of a gallery JSON object:
/// one line naming which artist is the site owner
/// (`"ownerArtist": "Placeholder Artist"`, also `you`/`me`)
/// and that artist's profile image (`artistAvatar`). The
/// spec's own owner line wins when both are declared.
({String ownerArtist, String? artistAvatar}) jsonGalleryRootMeta(
  Object? decoded, {
  Uri? base,
}) {
  if (decoded is! Map) return (ownerArtist: '', artistAvatar: null);
  final String owner =
      '${decoded['ownerArtist'] ?? decoded['you'] ?? decoded['me'] ?? ''}'
          .trim();
  String? avatar;
  for (final String key in const [
    'artistAvatar',
    'ownerAvatar',
    'avatar',
    'profileImage',
  ]) {
    final String text = '${decoded[key] ?? ''}'.trim();
    if (text.isNotEmpty) {
      avatar = base == null ? text : base.resolve(text).toString();
      break;
    }
  }
  return (ownerArtist: owner, artistAvatar: avatar);
}

/// §275: string-list field (list, comma string, or {name}
/// objects) from any of [keys].
List<String> _stringListField(Map<String, Object?> raw, List<String> keys) {
  for (final String key in keys) {
    final List<String> values = switch (raw[key]) {
      final List list => [
        for (final Object? e in list)
          (e is Map ? '${e['name'] ?? e['label'] ?? ''}' : '$e').trim(),
      ],
      final String text =>
        text.split(RegExp(r'[,;]')).map((t) => t.trim()).toList(),
      final Map map => ['${map['name'] ?? map['label'] ?? ''}'.trim()],
      _ => const <String>[],
    }.where((t) => t.isNotEmpty && t != 'null').toList();
    if (values.isNotEmpty) return values;
  }
  return const [];
}

String? _abs(String? value, Uri base) {
  final String text = (value ?? '').trim();
  if (text.isEmpty) return null;
  return base.resolve(text).toString();
}

List<JsonGalleryItem> readJsonGallerySection(
  JsonGallerySpec spec,
  JsonGallerySection section,
  String body,
) {
  final Uri base = Uri.parse(section.jsonUrl);
  final JsonGalleryFields f = spec.fields;
  final List<JsonGalleryItem> items = [];
  for (final Map<String, Object?> raw in jsonGalleryItemsOf(jsonDecode(body))) {
    final String id = '${raw[f.id] ?? ''}'.trim();
    if (id.isEmpty) continue;
    final List<String> tags = switch (raw[f.tags]) {
      final List list => [for (final Object? t in list) '$t'.trim()],
      final String text =>
        text.split(RegExp(r'[,;]')).map((t) => t.trim()).toList(),
      _ => const <String>[],
    }.where((t) => t.isNotEmpty).toList();
    final String? signal = jsonGalleryItemRating(raw, f, spec.nsfwTags);
    final String? mainImage = _abs('${raw[f.image] ?? ''}', base);
    final String? mainThumbnail = _abs('${raw[f.thumbnail] ?? ''}', base);
    // §277: `images` may be plain URLs or {src, alt,
    // thumbnail} objects (Okami's artworks.json). The main
    // image repeated inside the list is not a child.
    final List<JsonGalleryImage> extra = [];
    final Set<String> seenImages = {if (mainImage != null) mainImage};
    Object? rawImages = raw[f.images];
    if (rawImages == null) {
      for (final String alias in const ['images', 'gallery', 'pages']) {
        if (raw[alias] != null) {
          rawImages = raw[alias];
          break;
        }
      }
    }
    if (rawImages is List) {
      for (final Object? e in rawImages) {
        final String? src = _abs(
          e is Map
              ? '${e['src'] ?? e['image'] ?? e['file'] ?? e['url'] ?? ''}'
              : '$e',
          base,
        );
        if (src == null || !seenImages.add(src)) continue;
        extra.add(
          JsonGalleryImage(
            src: src,
            alt: e is Map
                ? '${e['alt'] ?? e['caption'] ?? e['title'] ?? ''}'.trim()
                : '',
            thumbnail: e is Map
                ? _abs(
                    '${e['thumbnail'] ?? e['thumb'] ?? e['preview'] ?? ''}',
                    base,
                  )
                : null,
          ),
        );
      }
    }
    final List<JsonGalleryArtist> profiles = jsonGalleryItemArtistProfiles(
      raw,
      f,
      base: base,
    );
    items.add(
      JsonGalleryItem(
        id: id,
        title: '${raw[f.title] ?? id}'.trim(),
        detailUrl: section.detailTemplate.replaceAll(
          '{id}',
          Uri.encodeComponent(id),
        ),
        sectionLabel: section.label,
        thumbnail: mainThumbnail,
        image: mainImage,
        description: jsonDescriptionText(
          '${raw[f.description] ?? ''}',
          base: section.jsonUrl,
        ),
        alt: '${raw['alt'] ?? raw['caption'] ?? ''}'.trim(),
        tags: tags,
        category: _stringListField(raw, [f.category]).firstOrNull ?? '',
        categories: _stringListField(raw, [f.category]),
        techniques: _stringListField(raw, const [
          'techniques',
          'technique',
          'made_with',
          'madeWith',
          'medium',
          'media',
        ]),
        year: '${raw[f.year] ?? ''}'.trim(),
        extraImages: extra,
        rating: signal ?? spec.defaultRating,
        artists: [for (final a in profiles) a.name],
        artistProfiles: profiles,
        liked:
            raw[f.liked] == true ||
            raw['isLiked'] == true ||
            raw['favorited'] == true ||
            raw['isFavorited'] == true,
        likes: switch (raw[f.likes] ?? raw['likeCount'] ?? raw['favCount']) {
          final num n => n.toInt(),
          final String s => int.tryParse(s) ?? 0,
          _ => 0,
        },
      ),
    );
  }
  return items;
}
