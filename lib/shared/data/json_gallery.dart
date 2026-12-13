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

import 'package:shared_preferences/shared_preferences.dart';

class JsonGallerySection {
  const JsonGallerySection({
    required this.label,
    required this.jsonUrl,
    required this.detailTemplate,
    this.listingUrl = '',
    this.searchParam = 'q',
    this.filterParam = 'filter',
  });

  final String label;
  final String jsonUrl;

  /// §263: listing page whose search/category links resolve
  /// in Gallery (`?q=` / `?filter=`, artwork + commissions).
  final String listingUrl;
  final String searchParam;
  final String filterParam;

  /// Detail link with `{id}` where the item id goes, e.g.
  /// `https://example.com/artwork/artwork_detail.html?id={id}`.
  final String detailTemplate;

  Map<String, Object?> toJson() => {
    'label': label,
    'jsonUrl': jsonUrl,
    'detailTemplate': detailTemplate,
    if (listingUrl.isNotEmpty) 'listingUrl': listingUrl,
    'searchParam': searchParam,
    'filterParam': filterParam,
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
  final List<String> nsfwTags;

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
    this.journalFeedUrl,
    this.journalEntryTemplate,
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

  /// §263: `?q=` search and `?filter=`/`?tag=` category
  /// parameters the listing page itself reads.
  final String? searchParam;
  final String? filterParam;

  /// §263: journal page rendered from a same-host JSON: that
  /// JSON is the site's own feed, entries link by template.
  final String? journalFeedUrl;
  final String? journalEntryTemplate;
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
    filterParam: param(const ['filter', 'tag', 'category']),
    journalFeedUrl: journal ? (journalJson ?? pageUrl) : null,
    journalEntryTemplate: journal
        ? base
              .resolve('journal_entry.html?id={id}')
              .toString()
              .replaceAll('%7Bid%7D', '{id}')
        : null,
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
    this.tags = const [],
    this.category = '',
    this.year = '',
    this.extraImages = const [],
    this.rating = 'q',
  });

  final String id;
  final String title;
  final String detailUrl;
  final String sectionLabel;
  final String? thumbnail;
  final String? image;
  final String description;
  final List<String> tags;
  final String category;
  final String year;
  final List<String> extraImages;
  final String rating;
}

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
    final List<String> extra = switch (raw[f.images]) {
      final List list => [
        for (final Object? e in list)
          ?_abs(e is Map ? '${e['src'] ?? e['image'] ?? ''}' : '$e', base),
      ],
      _ => const <String>[],
    };
    items.add(
      JsonGalleryItem(
        id: id,
        title: '${raw[f.title] ?? id}'.trim(),
        detailUrl: section.detailTemplate.replaceAll(
          '{id}',
          Uri.encodeComponent(id),
        ),
        sectionLabel: section.label,
        thumbnail: _abs('${raw[f.thumbnail] ?? ''}', base),
        image: _abs('${raw[f.image] ?? ''}', base),
        description: '${raw[f.description] ?? ''}'.trim(),
        tags: tags,
        category: '${raw[f.category] ?? ''}'.trim(),
        year: '${raw[f.year] ?? ''}'.trim(),
        extraImages: extra,
        rating: signal ?? spec.defaultRating,
      ),
    );
  }
  return items;
}
