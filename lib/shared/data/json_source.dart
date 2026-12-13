/// §267: user-built JSON sources for every section that has
/// its own sources (Dev Tools), generalizing the §261 JSON
/// gallery builder.
///
/// A site that renders a section from a public JSON file —
/// gallery artworks, a journal feed, fanfic stories, character
/// profiles, wiki articles, shop products — needs no bespoke
/// adapter: the owner declares the kind, the JSON URL and the
/// detail-link template in Dev Tools, saves the spec on this
/// device, and that section reads it guest-only. Nothing here
/// is a preset: no spec ships with the app, reads are
/// https-only and stay on the declared host. How to use?
/// carries a downloadable placeholder JSON per kind so site
/// owners know the shape to publish.
library;

import 'dart:convert';

import 'package:e1547/shared/data/json_gallery.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The section a JSON source feeds.
enum JsonSourceKind {
  gallery('Gallery', 'artworks.json'),
  feed('Feed / journal', 'journal.json'),
  fanfic('Fanfics / stories', 'stories.json'),
  character('Characters', 'characters.json'),
  wiki('Wiki / lore', 'wiki.json'),
  shop('Shop / materials', 'products.json');

  const JsonSourceKind(this.label, this.templateFile);

  final String label;

  /// File name of the downloadable placeholder template.
  final String templateFile;

  static JsonSourceKind? fromName(String? name) {
    for (final JsonSourceKind kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// One user-declared JSON source for one section.
class JsonSourceSpec {
  const JsonSourceSpec({
    required this.kind,
    required this.name,
    required this.host,
    required this.jsonUrl,
    this.detailTemplate = '',
    this.listingUrl = '',
  });

  final JsonSourceKind kind;
  final String name;
  final String host;

  /// Public https JSON on [host] carrying the item list.
  final String jsonUrl;

  /// Detail link with `{id}` where the item id goes, e.g.
  /// `https://example.com/story.html?id={id}`.
  final String detailTemplate;

  /// Listing page whose `?q=` / `?filter=` / `?tag=` / `?artist=` links
  /// resolve into the section search.
  final String listingUrl;

  String get id => '${kind.name}:$host';

  String detailUrlFor(String itemId) =>
      detailTemplate.replaceAll('{id}', Uri.encodeComponent(itemId));

  List<String> validate() {
    final List<String> errors = [];
    if (name.trim().isEmpty) errors.add('Name is empty.');
    if (!RegExp(r'^[a-z0-9.-]+\.[a-z]{2,}$').hasMatch(host)) {
      errors.add('Host must be a bare host like example.com.');
    }
    final Uri? json = Uri.tryParse(jsonUrl);
    if (json == null || json.scheme != 'https' || json.host.isEmpty) {
      errors.add('JSON URL must be https.');
    } else if (_bare(json.host) != host) {
      errors.add(
        'JSON must stay on $host (reads never leave the '
        'declared host).',
      );
    }
    if (detailTemplate.isNotEmpty && !detailTemplate.contains('{id}')) {
      errors.add('Detail template needs {id}.');
    }
    if (listingUrl.isNotEmpty) {
      final Uri? listing = Uri.tryParse(listingUrl);
      if (listing == null ||
          listing.scheme != 'https' ||
          _bare(listing.host) != host) {
        errors.add('Listing URL must be https on $host.');
      }
    }
    return errors;
  }

  Map<String, Object?> toJson() => {
    'kind': 'fluffyhoof-json-source',
    'version': 1,
    'sourceKind': kind.name,
    'name': name,
    'host': host,
    'jsonUrl': jsonUrl,
    if (detailTemplate.isNotEmpty) 'detailTemplate': detailTemplate,
    if (listingUrl.isNotEmpty) 'listingUrl': listingUrl,
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  static JsonSourceSpec? decode(String text) {
    final Object? value = jsonDecode(text);
    if (value is! Map) return null;
    final JsonSourceKind? kind = JsonSourceKind.fromName(
      '${value['sourceKind'] ?? ''}',
    );
    final String host = _bare('${value['host'] ?? ''}');
    final String jsonUrl = '${value['jsonUrl'] ?? ''}'.trim();
    if (kind == null || host.isEmpty || jsonUrl.isEmpty) return null;
    return JsonSourceSpec(
      kind: kind,
      name: '${value['name'] ?? host}'.trim(),
      host: host,
      jsonUrl: jsonUrl,
      detailTemplate: '${value['detailTemplate'] ?? ''}'.trim(),
      listingUrl: '${value['listingUrl'] ?? ''}'.trim(),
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

/// Saved specs, on this device only, keyed by kind + host.
class JsonSourceSpecs {
  JsonSourceSpecs._();
  static final JsonSourceSpecs instance = JsonSourceSpecs._();

  static const String _key = 'devTools.jsonSourceSpecs.v1';
  final Map<String, JsonSourceSpec> _byId = {};
  bool _loaded = false;

  List<JsonSourceSpec> get all => _byId.values.toList();

  List<JsonSourceSpec> ofKind(JsonSourceKind kind) =>
      all.where((spec) => spec.kind == kind).toList();

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String text in prefs.getStringList(_key) ?? const []) {
        final JsonSourceSpec? spec = JsonSourceSpec.decode(text);
        if (spec != null) _byId[spec.id] = spec;
      }
    } on Object {
      // A broken stored spec never blocks the app.
    }
  }

  Future<void> save(JsonSourceSpec spec) async {
    await load();
    _byId[spec.id] = spec;
    await _persist();
  }

  Future<void> remove(String id) async {
    await load();
    _byId.remove(id);
    await _persist();
  }

  Future<void> _persist() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [
      for (final JsonSourceSpec spec in _byId.values) spec.encode(),
    ]);
  }
}

/// First non-empty text among [keys] in one raw JSON item.
String jsonSourceText(Map<String, Object?> item, List<String> keys) {
  for (final String key in keys) {
    final String text = '${item[key] ?? ''}'.trim();
    if (text.isNotEmpty && text != 'null') return text;
  }
  return '';
}

/// §274: description/summary text of one raw item, with any
/// inserted HTML converted for display (never for html/body
/// fields, which stay HTML for the reader).
String jsonSourceDescriptionText(
  Map<String, Object?> item,
  List<String> keys, {
  String base = '',
}) => jsonDescriptionText(jsonSourceText(item, keys), base: base);

/// Tag list of one raw item (`tags`/`keywords`/`categories`),
/// from a list or a comma string.
List<String> jsonSourceTags(Map<String, Object?> item) {
  for (final String key in const ['tags', 'keywords', 'categories']) {
    final Object? value = item[key];
    final List<String> tags = switch (value) {
      final List list => [for (final Object? t in list) '$t'.trim()],
      final String text =>
        text.split(RegExp(r'[,;]')).map((t) => t.trim()).toList(),
      _ => const <String>[],
    }.where((t) => t.isNotEmpty).toList();
    if (tags.isNotEmpty) return tags;
  }
  return const [];
}

/// Whether one raw item matches a section search: every word
/// must appear in title/name/author/tags/body, with `tag:` and
/// `author:` scopes like the fanfic search box.
bool jsonSourceItemMatches(Map<String, Object?> item, String query) {
  final String text = query.trim().toLowerCase();
  if (text.isEmpty) return true;
  final String title = jsonSourceText(item, const [
    'title',
    'name',
  ]).toLowerCase();
  final String author = jsonSourceText(item, const [
    'author',
    'artist',
    'creator',
    'owner',
  ]).toLowerCase();
  final List<String> tags = [
    for (final String tag in jsonSourceTags(item)) tag.toLowerCase(),
  ];
  final String haystack = [
    title,
    author,
    ...tags,
    jsonSourceText(item, const ['description', 'synopsis', 'summary']),
    jsonSourceText(item, const ['category', 'species', 'franchise']),
  ].join(' ').toLowerCase();
  for (final String token in text.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    if (token.startsWith('tag:') || token.startsWith('#')) {
      final String tag = token.replaceFirst(RegExp(r'^(tag:|#)'), '');
      if (!tags.any((t) => t.replaceAll(' ', '_') == tag)) return false;
    } else if (RegExp(r'^(author|user|artist|by):').hasMatch(token)) {
      final String who = token.split(':').skip(1).join(':');
      if (!author.replaceAll(' ', '_').contains(who)) return false;
    } else if (!haystack.contains(token.replaceAll('_', ' ')) &&
        !haystack.contains(token)) {
      return false;
    }
  }
  return true;
}

/// Items of a fetched JSON body for [spec], search-filtered.
List<Map<String, Object?>> jsonSourceItems(String body, {String query = ''}) {
  final List<Map<String, Object?>> items = jsonGalleryItemsOf(jsonDecode(body));
  return [
    for (final Map<String, Object?> item in items)
      if (jsonSourceItemMatches(item, query)) item,
  ];
}

/// §267: the same placeholder templates live in the repo
/// under `docs/json-templates/`; How to use? links the raw
/// GitHub download. A test keeps files and templates equal.
const String jsonSourceTemplatesFolderUrl =
    'https://github.com/okamiarata/e1547-plus-derpibooru/'
    'tree/master/docs/json-templates';

String jsonSourceTemplateDownloadUrl(JsonSourceKind kind) =>
    'https://raw.githubusercontent.com/okamiarata/'
    'e1547-plus-derpibooru/master/docs/json-templates/'
    '${kind.templateFile}';

/// Downloadable placeholder JSON per kind (§267): generic
/// example.com shapes with placeholder text, so a site owner
/// publishes the same fields the app reads. Gallery/feed
/// match the §261/§263 builders; the rest match the section
/// readers wired to saved specs.
String jsonSourceTemplate(JsonSourceKind kind) {
  final Object template = switch (kind) {
    JsonSourceKind.gallery => [
      {
        'id': 'placeholder-artwork',
        'title': 'Placeholder artwork title',
        // §269/§270: optional per item; omit it on a
        // personal page and declare one artist (and their
        // profile image) for the whole spec in Dev Tools.
        // A multi-artist JSON can use an object with a
        // profile image, and declare which artist is the
        // owner in Dev Tools (or a root "ownerArtist" line
        // when the JSON root is an object holding items).
        'artist': {
          'name': 'Placeholder Artist',
          'avatar': 'https://example.com/images/placeholder-avatar.jpg',
        },
        'category': 'Placeholder category',
        'year': '2026',
        'thumbnail': 'https://example.com/images/placeholder-thumb.jpg',
        'image': 'https://example.com/images/placeholder.jpg',
        'description': 'Placeholder description of the artwork.',
        'tags': ['placeholder_tag', 'another_tag'],
        'techniques': ['Digital'],
        // §278: optional like state/count, only when the
        // site has accounts + a like endpoint declared in
        // Dev Tools; guest/personal JSON omits 'liked'.
        'likes': 0,
        'liked': false,
        // §277: extra images become child posts / the
        // item pool; plain URLs or {src, alt, thumbnail}.
        'images': [
          {
            'src': 'https://example.com/images/placeholder-2.jpg',
            'alt': 'Placeholder second image of the artwork.',
            'thumbnail': 'https://example.com/images/placeholder-2-thumb.jpg',
          },
        ],
      },
      {
        'id': 'placeholder-adult-artwork',
        'title': 'Placeholder adult artwork (note the nsfw tag)',
        'category': 'Placeholder category',
        'year': '2026',
        'thumbnail': 'https://example.com/images/placeholder-thumb.jpg',
        'image': 'https://example.com/images/placeholder.jpg',
        'description': 'Adult items carry the nsfw tag; the rest are safe.',
        'tags': ['placeholder_tag', 'nsfw'],
        'techniques': ['Digital'],
      },
    ],
    JsonSourceKind.feed => [
      {
        'id': 'placeholder-entry',
        'title': 'Placeholder journal entry',
        'date': '2026-01-01',
        'description': 'Placeholder summary shown on the feed card.',
        'cover': 'https://example.com/images/placeholder-cover.jpg',
        'tags': ['placeholder_tag'],
        'blocks': [
          {'type': 'text', 'text': 'Placeholder paragraph of the entry.'},
          {
            'type': 'image',
            'url': 'https://example.com/images/placeholder.jpg',
            'caption': 'Placeholder caption',
          },
        ],
        'draft': false,
        'nsfw': false,
      },
    ],
    JsonSourceKind.fanfic => [
      {
        'id': 'placeholder-story',
        'title': 'Placeholder story title',
        'author': 'Placeholder Author',
        'authorUrl': 'https://example.com/author.html?id=placeholder',
        'rating': 'Teen',
        'status': 'Complete',
        'synopsis': 'Placeholder synopsis of the story.',
        'cover': 'https://example.com/images/placeholder-cover.jpg',
        'tags': ['placeholder_tag', 'fandom_name'],
        'chapters': [
          {
            'id': 'chapter-1',
            'title': 'Placeholder chapter one',
            'words': 1200,
            'text': 'Placeholder chapter text. Plain text or HTML.',
          },
          {
            'id': 'chapter-2',
            'title': 'Placeholder chapter two',
            'words': 900,
            'html': '<p>Placeholder chapter HTML.</p>',
          },
        ],
      },
    ],
    JsonSourceKind.character => [
      {
        'id': 'placeholder-character',
        'name': 'Placeholder Character',
        'species': 'Placeholder species',
        'description': 'Placeholder character description / bio.',
        'avatar': 'https://example.com/images/placeholder-avatar.jpg',
        'images': ['https://example.com/images/placeholder.jpg'],
        'tags': ['placeholder_tag'],
        'franchise': 'Placeholder franchise (optional)',
        'creator': 'Placeholder Creator',
        'creatorUrl': 'https://example.com/author.html?id=placeholder',
        'nsfw': false,
      },
    ],
    JsonSourceKind.wiki => [
      {
        'id': 'placeholder-article',
        'title': 'Placeholder article',
        'summary': 'Placeholder one-line summary for search results.',
        'cover': 'https://example.com/images/placeholder-cover.jpg',
        'tags': ['placeholder_tag'],
        'html':
            '<p>Placeholder article body as HTML. Links and '
            'images are read in the app reader.</p>',
        'text': 'Or placeholder plain text instead of html.',
      },
    ],
    JsonSourceKind.shop => [
      {
        'id': 'placeholder-product',
        'title': 'Placeholder product / material',
        'provider': 'Placeholder Shop or Artist',
        'price': 25.0,
        'currency': 'USD',
        'image': 'https://example.com/images/placeholder-product.jpg',
        'description': 'Placeholder product description.',
        'tags': ['placeholder_tag'],
        'nsfw': false,
      },
    ],
  };
  return const JsonEncoder.withIndent('  ').convert(template);
}
