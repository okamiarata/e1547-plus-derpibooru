import 'package:e1547/upload/data/client.dart';

/// §642 (Okami, 2026-12-16): the Derpibooru/Philomena upload
/// form's own fields in Submit — file OR Fetch link, up to 15
/// source URLs, 3+ tags including rating and artist, plain /
/// save / load / clear tag preset, tappable tag groups
/// (spoiler / rating / species / oc:name), markdown
/// description preview and anonymous posting (already wired
/// as `image[anonymous]`).

/// One tappable tag group of the Philomena form. Tapping a
/// chip toggles that tag in the tag text; rating chips
/// replace each other, exactly like picking one rating.
class PhilomenaTagGroup {
  const PhilomenaTagGroup(this.label, this.tags);

  final String label;
  final List<String> tags;
}

const List<PhilomenaTagGroup> philomenaUploadTagGroups = [
  PhilomenaTagGroup('Rating', [
    'safe',
    'suggestive',
    'questionable',
    'explicit',
    'semi-grimdark',
    'grimdark',
    'grotesque',
  ]),
  PhilomenaTagGroup('Species', [
    'pony',
    'earth pony',
    'pegasus',
    'unicorn',
    'alicorn',
    'bat pony',
    'crystal pony',
    'changeling',
    'griffon',
    'zebra',
    'dragon',
    'anthro',
    'human',
    'original species',
  ]),
  PhilomenaTagGroup('Spoiler', [
    'spoiler:comic',
    'spoiler:eqg series',
    'spoiler:eqg specials',
    'spoilers for another series',
  ]),
  PhilomenaTagGroup('OC', ['oc', 'oc:name']),
];

/// Tag text token for [tag]: spaces as underscores, the form
/// the tag input (and Gallery search) uses.
String philomenaTagToken(String tag) =>
    tag.trim().toLowerCase().replaceAll(' ', '_');

/// Whether [text] already carries [tag].
bool philomenaTagTextHas(String text, String tag) {
  final String token = philomenaTagToken(tag);
  return text
      .split(RegExp(r'\s+'))
      .map((raw) => raw.trim().toLowerCase())
      .contains(token);
}

/// Toggles [tag] in the tag [text]. A rating tag replaces any
/// other rating tag instead of stacking two ratings.
String togglePhilomenaTagText(String text, String tag) {
  final String token = philomenaTagToken(tag);
  final List<String> tokens = [
    for (final String raw in text.split(RegExp(r'\s+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];
  final bool present = tokens.map((raw) => raw.toLowerCase()).contains(token);
  if (present) {
    tokens.removeWhere((raw) => raw.toLowerCase() == token);
  } else {
    if (philomenaRatingTags.contains(tag.trim().toLowerCase())) {
      tokens.removeWhere(
        (raw) => philomenaRatingTags.contains(
          raw.toLowerCase().replaceAll('_', ' '),
        ),
      );
    }
    tokens.add(token);
  }
  return tokens.join(' ');
}

/// Whether [tags] credit an artist the Philomena way:
/// `artist:name` (or `creator:name` on Tantabus), or the
/// explicit `artist needed` when the artist is unknown.
bool philomenaTagsHaveArtist(List<String> tags) => tags.any((tag) {
  final String normalized = tag.trim().toLowerCase();
  return normalized == 'artist needed' ||
      (normalized.startsWith('artist:') &&
          normalized.length > 'artist:'.length) ||
      (normalized.startsWith('creator:') &&
          normalized.length > 'creator:'.length);
});

/// Validates the raw source-URL text: at most
/// [philomenaUploadMaxSources] distinct URLs, each a real
/// http(s) link. `null` when acceptable.
String? validatePhilomenaUploadSourcesText(String text) {
  final List<String> all = [];
  for (final String raw in text.split(RegExp(r'[\s,]+'))) {
    final String source = raw.trim();
    if (source.isEmpty || all.contains(source)) continue;
    all.add(source);
  }
  if (all.length > philomenaUploadMaxSources) {
    return 'At most $philomenaUploadMaxSources source URLs '
        '(${all.length} written) — remove '
        '${all.length - philomenaUploadMaxSources}.';
  }
  for (final String source in all) {
    final Uri? uri = Uri.tryParse(source);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Source is not a valid URL: $source';
    }
  }
  return null;
}

/// Validates a Fetch link: the Philomena API `url` parameter
/// must be the direct link to the image file (its docs say
/// so), in a format Philomena accepts. A post/page link is
/// not fetched by the API — the website scraper that resolves
/// those is not a wired route, so it is refused with the
/// reason instead of guessed.
String? validatePhilomenaFetchLink(String link) {
  final String trimmed = link.trim();
  if (trimmed.isEmpty) return 'Paste a direct image link to fetch.';
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return 'Fetch link is not a valid URL.';
  }
  final String extension = uri.path.split('.').last.toLowerCase();
  if (!philomenaUploadAllowedExtensions.contains(extension)) {
    return 'Fetch needs the direct link to the image file '
        '(JPG, PNG, GIF, SVG, WebP or WebM), not a post or '
        'page link — or pick the file instead.';
  }
  return null;
}

/// The saved Derpibooru tag preset (plain/save/load/clear):
/// tags, description, sources, rating, anonymous and the
/// fetch link, kept locally between Submit visits.
class PhilomenaUploadPreset {
  const PhilomenaUploadPreset({
    this.tags = '',
    this.description = '',
    this.sources = '',
    this.rating = 'safe',
    this.anonymous = false,
    this.fetchLink = '',
  });

  final String tags;
  final String description;
  final String sources;
  final String rating;
  final bool anonymous;
  final String fetchLink;

  Map<String, dynamic> toJson() => {
    'tags': tags,
    'description': description,
    'sources': sources,
    'rating': rating,
    'anonymous': anonymous,
    'fetchLink': fetchLink,
  };

  static PhilomenaUploadPreset fromJson(Map<String, dynamic> json) =>
      PhilomenaUploadPreset(
        tags: json['tags'] as String? ?? '',
        description: json['description'] as String? ?? '',
        sources: json['sources'] as String? ?? '',
        rating: json['rating'] as String? ?? 'safe',
        anonymous: json['anonymous'] as bool? ?? false,
        fetchLink: json['fetchLink'] as String? ?? '',
      );
}

/// SharedPreferences key of the saved preset.
const String philomenaUploadPresetKey = 'upload_philomena_preset_642';

/// Converts the Philomena markdown description to the DText
/// the app renders, for the preview only — the upload sends
/// the markdown exactly as written. Covers bold, italic,
/// strikethrough, links, headings and quotes; anything else
/// previews as plain text.
String philomenaDescriptionPreviewText(String markdown) {
  String text = markdown;
  text = text.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\((https?://[^)\s]+)\)'),
    (match) => '"${match.group(1)}":${match.group(2)}',
  );
  text = text.replaceAllMapped(
    RegExp(r'\*\*([^*]+)\*\*'),
    (match) => '[b]${match.group(1)}[/b]',
  );
  text = text.replaceAllMapped(
    RegExp(r'(?<!\*)\*([^*\n]+)\*(?!\*)'),
    (match) => '[i]${match.group(1)}[/i]',
  );
  text = text.replaceAllMapped(
    RegExp(r'~~([^~]+)~~'),
    (match) => '[s]${match.group(1)}[/s]',
  );
  text = text.replaceAllMapped(
    RegExp(r'^#{1,6}\s+(.+)$', multiLine: true),
    (match) => '[b]${match.group(1)}[/b]',
  );
  return text;
}
