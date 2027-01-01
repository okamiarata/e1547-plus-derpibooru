/// HTML/embedded-JSON parsing for the nine Custom Host
/// gallery sources (see `shared/data/custom_hosts.dart`).
///
/// These sites publish no documented reader API/RSS for this
/// use, so the adapter reads the same public pages a guest
/// (or the user's own website session) can open, one page at
/// a time at human pace. It never posts, bids, messages,
/// orders or pays. Cookies are sent only to the source's own
/// host; artist/credit attribution stays visible and
/// selectable through tags and description credit lines.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

const Duration customHostRequestPace = Duration(milliseconds: 350);

Future<void> _customHostQueue = Future<void>.value();
DateTime? _customHostLastRequestAt;

/// List cards carry no reliable date; detail fetches enrich
/// them instead of serving the card as a finished detail.
bool isCustomHostPartialPost(Post post) =>
    post.createdAt.millisecondsSinceEpoch == 0;

String _clean(Object? text) =>
    (text?.toString() ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Element text with word boundaries preserved: minified
/// cards concatenate sibling spans ("YCHExplicit"), which
/// defeats the rating word regexes.
String _spacedText(Element root) {
  final List<String> parts = [];
  void walk(Node node) {
    if (node is Text) {
      final String text = _clean(node.text);
      if (text.isNotEmpty) parts.add(text);
    }
    for (final Node child in node.nodes) {
      walk(child);
    }
  }

  walk(root);
  return parts.join(' ');
}

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return 'jpg';
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : 'jpg';
}

bool _isMediaUrl(String url) {
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  // Extensionless image endpoints (YCH.Commishes
  // /image/thumb/<id>/, commishes.io/image/<id>) are media
  // too; without this every card was skipped as imageless.
  if (path.contains('/image/')) return true;
  return RegExp(
    r'\.(jpe?g|png|gif|webp|avif|bmp|mp4|webm|mov)$',
  ).hasMatch(path);
}

bool _isChromeImage(String url, {String alt = ''}) {
  final String text = '${url.toLowerCase()} ${alt.toLowerCase()}';
  return text.contains('logo') ||
      text.contains('icon') ||
      text.contains('avatar') ||
      text.contains('banner') ||
      text.contains('badge') ||
      text.contains('verified') ||
      text.contains('verification') ||
      text.contains('profile-pic') ||
      text.contains('profile_pic') ||
      text.contains('button') ||
      text.contains('sprite') ||
      text.contains('loading') ||
      text.contains('placeholder') ||
      text.contains('favicon') ||
      text.endsWith('.svg');
}

bool _isChromeElement(Element element) {
  Element? current = element;
  for (int depth = 0; depth < 4 && current != null; depth++) {
    final String text = [
      current.attributes['class'] ?? '',
      current.attributes['id'] ?? '',
      current.attributes['alt'] ?? '',
      current.attributes['aria-label'] ?? '',
      current.attributes['title'] ?? '',
    ].join(' ').toLowerCase();
    if (RegExp(
      r'verified|badge|avatar|profile[-_ ]?(pic|photo|image)|site[-_ ]?logo|favicon',
    ).hasMatch(text)) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

String? _absolutize(String? value, String pageUrl) {
  final String text = _clean(value);
  if (text.isEmpty || text.startsWith('data:')) return null;
  final Uri? uri = Uri.tryParse(text);
  if (uri == null) return null;
  if (uri.hasScheme) return uri.toString();
  return Uri.parse(pageUrl).resolveUri(uri).toString();
}

String? _srcsetBest(String? srcset, String pageUrl) {
  if (srcset == null || srcset.trim().isEmpty) return null;
  String? best;
  int bestWidth = -1;
  for (final String part in srcset.split(',')) {
    final List<String> pieces = part.trim().split(RegExp(r'\s+'));
    if (pieces.isEmpty) continue;
    int width = 0;
    if (pieces.length > 1) {
      width = int.tryParse(pieces[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    }
    if (width >= bestWidth) {
      bestWidth = width;
      best = pieces.first;
    }
  }
  return _absolutize(best, pageUrl);
}

String? _elementMedia(Element element, String pageUrl) {
  if (_isChromeElement(element)) return null;
  // srcset carries the largest rendition; plain src is often
  // the small grid thumb.
  for (final String attr in const ['srcset', 'data-srcset']) {
    final String? url = _srcsetBest(element.attributes[attr], pageUrl);
    if (url != null && _isMediaUrl(url) && !_isChromeImage(url)) {
      return url;
    }
  }
  for (final String attr in const [
    'src',
    'data-src',
    'data-original',
    'data-lazy-src',
    'poster',
  ]) {
    final String? url = _absolutize(element.attributes[attr], pageUrl);
    if (url != null &&
        _isMediaUrl(url) &&
        !_isChromeImage(url, alt: element.attributes['alt'] ?? '')) {
      return url;
    }
  }
  return null;
}

List<String> _mediaIn(Element root, String pageUrl) {
  final List<String> media = [];
  final Set<String> seen = {};
  // Cards that paint their cover as a CSS background (no
  // <img>) still carry readable media in the style.
  for (final Element element in root.querySelectorAll('[style]')) {
    if (_isChromeElement(element)) continue;
    final String style = element.attributes['style'] ?? '';
    for (final RegExpMatch match in RegExp(
      r'''background(?:-image)?\s*:[^;]*url\(\s*["']?([^"')]+)''',
    ).allMatches(style)) {
      final String? url = _absolutize(match.group(1), pageUrl);
      if (url != null &&
          _isMediaUrl(url) &&
          !_isChromeImage(url) &&
          seen.add(url)) {
        media.add(url);
      }
    }
  }
  for (final Element element in root.querySelectorAll('img, video, source')) {
    final String? url = _elementMedia(element, pageUrl);
    if (url == null) continue;
    // Renditions of one image (size query / derived suffix)
    // are one cover, not several; keep the decodable one by
    // preferring non-AVIF when both appear.
    final String key = url
        .split('?')
        .first
        .replaceAll(
          RegExp(r'[-_](thumb|thumbnail|small|medium|large|\d+w)(?=\.)'),
          '',
        );
    final int existing = media.indexWhere(
      (value) =>
          value
              .split('?')
              .first
              .replaceAll(
                RegExp(r'[-_](thumb|thumbnail|small|medium|large|\d+w)(?=\.)'),
                '',
              ) ==
          key,
    );
    if (existing >= 0) {
      if (media[existing].toLowerCase().contains('.avif') &&
          !url.toLowerCase().contains('.avif')) {
        media[existing] = url;
      }
      continue;
    }
    if (seen.add(url)) media.add(url);
  }
  // Flutter cannot decode AVIF (Commissions.gg derived
  // thumbnails broke as warning tiles, 2026-12-08): any
  // decodable rendition of the same card wins.
  int rank(String url) {
    final String lower = url.toLowerCase();
    if (lower.contains('.avif')) return 2;
    if (RegExp(r'\.(mp4|webm|mov)(\?|$)').hasMatch(lower)) return 1;
    return 0;
  }

  final List<MapEntry<int, String>> indexed = media.asMap().entries.toList()
    ..sort((a, b) {
      final int byRank = rank(a.value).compareTo(rank(b.value));
      return byRank != 0 ? byRank : a.key.compareTo(b.key);
    });
  return [for (final MapEntry<int, String> e in indexed) e.value];
}

Rating _ratingFor(CustomHostSource source, String text) {
  final String lower = text.toLowerCase();
  if (lower.contains('no nsfw') ||
      lower.contains('sfw only') ||
      lower.contains('safe for work')) {
    return Rating.s;
  }
  if (RegExp(
    r'\b(explicit|shock|adult 18\+|18\+|nsfw|sexual nudity|porn)\b',
  ).hasMatch(lower)) {
    return Rating.e;
  }
  if (RegExp(
    r'\b(suggestive|questionable|mature|sensitive|revealing|artistic nudity|sexually suggestive)\b',
  ).hasMatch(lower)) {
    return Rating.q;
  }
  if (RegExp(r'\b(safe|general audience|all ages)\b').hasMatch(lower)) {
    return Rating.s;
  }
  return source.defaultRating == 's' ? Rating.s : Rating.q;
}

Rating _maxRating(Rating a, Rating b) => a.index >= b.index ? a : b;

Map<String, List<String>> _tagMap(Map<String, Iterable<String>> values) {
  final Map<String, List<String>> result = {};
  for (final MapEntry<String, Iterable<String>> entry in values.entries) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String value in entry.value) {
      final String tag = customHostNormalizeTag(value);
      if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
    }
    if (tags.isNotEmpty) result[entry.key] = tags;
  }
  if (!result.containsKey('general')) result['general'] = const [];
  return result;
}

/// YCH.Commishes serves Explicit/Questionable placeholder
/// thumbnails unless the media URL carries its adult
/// acknowledgement (`?adult=plz`, as its own cards serve)
/// or the request carries the website session. The list
/// HTML read signed in may omit the parameter because the
/// browser cookie unlocks it; the app's image loader has
/// no cookie by default, so normalize every Commishes
/// /image/ URL here (list, detail, embedded, category
/// JSON) and register the session for image requests in
/// [customHostHtmlGet]. NSFW-off hiding stays local via
/// the explicit/shock tags below; nothing is written to
/// the account.
String? _commishesMediaUrl(CustomHostSource source, String? url) {
  if (url == null || source.id != CustomHostSourceId.ychCommishes) {
    return url;
  }
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return url;
  final String host = uri.host.toLowerCase();
  // Detail og:image may live on a sibling subdomain
  // (portfolio/loot); the adult acknowledgement is not a
  // credential, so it is safe there too. The session cookie
  // itself still never leaves ych.commishes.com.
  if ((host != 'commishes.com' && !host.endsWith('.commishes.com')) ||
      !uri.path.startsWith('/image/') ||
      uri.queryParameters.containsKey('adult')) {
    return url;
  }
  return uri
      .replace(queryParameters: {...uri.queryParameters, 'adult': 'plz'})
      .toString();
}

/// True for the Commishes full-size form `/image/<id>/`
/// (not `/image/thumb/<id>/`). Phone evidence 2026-12-10:
/// list thumbs (`/image/thumb/<id>/?adult=plz`) render the
/// real image, but the detail full form answers with the
/// Explicit placeholder, and because the detail post
/// replaces the list post in the shared cache, returning
/// to the grid then showed Explicit on that tile too.
bool _isCommishesFullImageUrl(String? url) {
  final Uri? uri = Uri.tryParse(url ?? '');
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  if (host != 'commishes.com' && !host.endsWith('.commishes.com')) {
    return false;
  }
  return RegExp(r'^/image/\d+/?$').hasMatch(uri.path);
}

/// The proven-real thumb rendition of a Commishes full
/// image URL, or null when [url] is not that form.
String? _commishesThumbUrl(String? url) {
  if (!_isCommishesFullImageUrl(url)) return null;
  final Uri uri = Uri.parse(url!);
  final String id = uri.pathSegments[1];
  return uri
      .replace(
        path: '/image/thumb/$id/',
        queryParameters: {...uri.queryParameters, 'adult': 'plz'},
      )
      .toString();
}

Post _post({
  required CustomHostSource source,
  required String url,
  required String? file,
  required String? preview,
  String? sample,
  required Map<String, List<String>> tags,
  required String? uploaderName,
  required DateTime createdAt,
  required Rating rating,
  required String description,
  int width = 640,
  int height = 640,
  int score = 0,
  int commentCount = 0,
  bool isFavorited = false,
  int favCount = 0,
  int? idOverride,
  Relationships? relationships,
  List<int> pools = const [],
}) {
  // NSFW-off filtering keys on tags: YCH.art on `nsfw`,
  // YCH.Commishes on `explicit`/`shock`. An explicit-rated
  // post from either must always carry its mark, even when
  // the card text that proved the rating is not kept as a
  // tag (Commishes cards read "Explicit" in the root text
  // only). Local hiding only; the account is untouched.
  final String? nsfwMark = rating != Rating.e
      ? null
      : switch (source.id) {
          CustomHostSourceId.ychArt => 'nsfw',
          CustomHostSourceId.ychCommishes => 'explicit',
          _ => null,
        };
  final Map<String, List<String>> effectiveTags = nsfwMark == null
      ? tags
      : {
          ...tags,
          'general': [
            ...?tags['general'],
            if (!(tags['general'] ?? const []).contains(nsfwMark)) nsfwMark,
          ],
        };
  final String? effectiveFile = _commishesMediaUrl(source, file);
  String? effectivePreview = _commishesMediaUrl(source, preview ?? file);
  String? effectiveSample = _commishesMediaUrl(source, sample) ?? effectiveFile;
  if (source.id == CustomHostSourceId.ychCommishes) {
    // Never let the placeholder-prone full form become the
    // preview/sample: the detail post replaces the list
    // post in the shared cache, so a full-form preview
    // turned the grid tile Explicit after opening and
    // leaving the post (phone evidence 2026-12-10). The
    // thumb rendition is the one the list proved real;
    // `file` keeps the full form for zoom/download. A
    // distinct real preview (already a thumb) is kept.
    final String? thumb =
        _commishesThumbUrl(effectivePreview) ??
        _commishesThumbUrl(effectiveFile);
    if (thumb != null) {
      if (_isCommishesFullImageUrl(effectivePreview)) {
        effectivePreview = thumb;
      }
      if (_isCommishesFullImageUrl(effectiveSample)) {
        effectiveSample = thumb;
      }
    }
  }
  return Post(
    id: idOverride ?? registerCustomHostPostUrl(source, url),
    file: effectiveFile,
    sample: effectiveSample,
    preview: effectivePreview,
    width: width > 0 ? width : 640,
    height: height > 0 ? height : 640,
    ext: _extensionOf(effectiveFile),
    size: 0,
    variants: null,
    tags: effectiveTags,
    uploaderId: 0,
    uploaderName: uploaderName,
    createdAt: createdAt,
    updatedAt: null,
    score: score,
    vote: null,
    isDeleted: false,
    rating: rating,
    favCount: favCount,
    isFavorited: isFavorited,
    commentCount: commentCount,
    description: description,
    sources: [url],
    pools: pools,
    relationships:
        relationships ??
        const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: false,
          children: [],
        ),
  );
}

DateTime _dateOf(Object? value) =>
    DateTime.tryParse(_clean(value)) ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

String _priceStatusText(String text) {
  final List<String> parts = [];
  final RegExpMatch? price = RegExp(
    r'(NT\$|US\$|\$|€|£)\s?[\d,]+(?:\.\d{2})?\+?',
  ).firstMatch(text);
  if (price != null) parts.add(price.group(0)!);
  for (final String pattern in const [
    r'\d+\s+slots?\s+(?:left|available|open)',
    r'unlimited\s+slots?',
    r'\b(open|closed|waitlist|coming soon|sold out)\b',
    r'\d+\s*(?:h|hours?|days?|weeks?)\s+(?:left|remaining)',
    r'\d+\s+bids?',
  ]) {
    final RegExpMatch? match = RegExp(
      pattern,
      caseSensitive: false,
    ).firstMatch(text);
    if (match != null && !parts.contains(match.group(0))) {
      parts.add(_clean(match.group(0)));
    }
  }
  return parts.join(' · ');
}

List<String> _hashtags(String text) => [
  for (final RegExpMatch match in RegExp(r'#([A-Za-z0-9_]+)').allMatches(text))
    match.group(1)!,
];

Map<String, List<String>> _creditsFromText(String text) {
  final Map<String, List<String>> credits = {};
  for (final String label in const [
    'Character',
    'Maker',
    'Photographer',
    'Fursuiter',
    'Event',
    'Species',
    'Artist',
  ]) {
    final RegExpMatch? match = RegExp(
      '$label\s*:\s*([^\\n·|]+)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match != null) {
      final String value = _clean(match.group(1));
      if (value.isNotEmpty && value.length <= 80) {
        credits[label.toLowerCase()] = [value];
      }
    }
  }
  return credits;
}

String _description({
  required String title,
  String? priceStatus,
  String? body,
  Map<String, List<String>> credits = const {},
}) {
  final List<String> lines = [
    if (title.isNotEmpty) title,
    if (priceStatus != null && priceStatus.isNotEmpty) priceStatus,
    for (final MapEntry<String, List<String>> entry in credits.entries)
      for (final String value in entry.value)
        '${entry.key[0].toUpperCase()}${entry.key.substring(1)}: $value',
    if (body != null && body.isNotEmpty && body != title) body,
  ];
  return lines.join('\n');
}

Map<String, dynamic>? _mapOf(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : null;

List<Map<String, dynamic>> _embeddedJsonMaps(Document doc) {
  final List<Map<String, dynamic>> maps = [];
  void collect(Object? value, int depth) {
    if (depth > 12 || maps.length > 5000) return;
    if (value is Map) {
      final Map<String, dynamic> map = value.cast<String, dynamic>();
      maps.add(map);
      for (final Object? child in map.values) {
        collect(child, depth + 1);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        collect(child, depth + 1);
      }
    }
  }

  for (final Element script in doc.querySelectorAll('script')) {
    final String type = (script.attributes['type'] ?? '').toLowerCase();
    final String id = script.attributes['id'] ?? '';
    if (type.contains('json') || id == '__NEXT_DATA__') {
      try {
        collect(jsonDecode(script.text), 0);
      } on Object catch (_) {
        // A malformed embedded blob never breaks the HTML cards.
      }
      continue;
    }
    // Next.js RSC flight payloads (Commissions.gg listings,
    // phone evidence 2026-12-09: the served page answered
    // with no readable listings because the cards live only
    // in self.__next_f.push chunks, not JSON scripts or
    // HTML anchors). Decode each pushed string and collect
    // the listing-shaped objects inside it.
    if (script.text.contains('__next_f')) {
      for (final String flight in _rscFlightStrings(script.text)) {
        for (final Map<String, dynamic> map in _flightListingMaps(flight)) {
          collect(map, 0);
        }
      }
    }
  }
  return maps;
}

/// The string chunks of `self.__next_f.push([1,"..."])`
/// RSC flight scripts, JSON-decoded back to flight text.
List<String> _rscFlightStrings(String script) {
  final List<String> out = [];
  int index = 0;
  while (true) {
    final int push = script.indexOf('__next_f.push', index);
    if (push < 0) break;
    final int quote = script.indexOf('"', push);
    if (quote < 0) break;
    int end = quote + 1;
    while (end < script.length) {
      final String ch = script[end];
      if (ch == r'\') {
        end += 2;
        continue;
      }
      if (ch == '"') break;
      end++;
    }
    if (end >= script.length) break;
    try {
      final Object? decoded = jsonDecode(script.substring(quote, end + 1));
      if (decoded is String && decoded.isNotEmpty) out.add(decoded);
    } on Object catch (_) {
      // A malformed chunk never breaks the rest.
    }
    index = end + 1;
  }
  return out;
}

/// Listing-shaped objects inside one RSC flight chunk: the
/// enclosing JSON object of each `detailId`/`_id` key that
/// also carries a title or media field. Flight rows are not
/// plain JSON documents, so objects are recovered by
/// balanced-brace expansion around the key.
List<Map<String, dynamic>> _flightListingMaps(String flight) {
  final List<Map<String, dynamic>> out = [];
  final Set<String> seen = {};
  int searchFrom = 0;
  int found = 0;
  while (found < 200) {
    final int keyAt = flight.indexOf('"detailId"', searchFrom);
    final int idAt = flight.indexOf('"_id"', searchFrom);
    final int at = keyAt < 0
        ? idAt
        : idAt < 0
        ? keyAt
        : (keyAt < idAt ? keyAt : idAt);
    if (at < 0) break;
    searchFrom = at + 4;
    // Candidate enclosing objects, nearest brace first.
    final List<int> starts = [];
    for (int i = at - 1; i >= 0 && i > at - 6000 && starts.length < 12; i--) {
      if (flight[i] == '{') starts.add(i);
    }
    for (final int start in starts) {
      final String? objectText = _balancedObject(flight, start);
      if (objectText == null || objectText.length > 20000) continue;
      if (!seen.add(objectText)) continue;
      try {
        final Object? decoded = jsonDecode(objectText);
        if (decoded is Map) {
          final Map<String, dynamic> map = decoded.cast<String, dynamic>();
          final bool listingShaped =
              map.containsKey('detailId') ||
              (map.containsKey('_id') &&
                  (map.containsKey('title') ||
                      map.containsKey('image') ||
                      map.containsKey('images') ||
                      map.containsKey('thumbnail')));
          if (listingShaped) {
            out.add(map);
            found++;
            break;
          }
        }
      } on Object catch (_) {
        // Not a standalone object; try the next brace out.
      }
    }
  }
  return out;
}

/// The balanced `{...}` starting at [start], string-aware,
/// or null when it never closes.
String? _balancedObject(String text, int start) {
  int depth = 0;
  bool inString = false;
  for (int i = start; i < text.length; i++) {
    final String ch = text[i];
    if (inString) {
      if (ch == r'\') {
        i++;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return text.substring(start, i + 1);
    }
  }
  return null;
}

String? _stringField(Map<String, dynamic> map, List<String> keys) {
  for (final String key in keys) {
    final Object? value = map[key];
    if (value is String && _clean(value).isNotEmpty) return _clean(value);
    if (value is num) return value.toString();
    final Map<String, dynamic>? nested = _mapOf(value);
    if (nested != null) {
      final String? nestedValue = _stringField(nested, const [
        'url',
        'src',
        'name',
        'username',
        'handle',
        'title',
      ]);
      if (nestedValue != null) return nestedValue;
    }
    if (value is List) {
      for (final Object? item in value) {
        if (item is String && _clean(item).isNotEmpty) return _clean(item);
        final Map<String, dynamic>? itemMap = _mapOf(item);
        if (itemMap != null) {
          final String? nestedValue = _stringField(itemMap, const [
            'url',
            'src',
            'name',
            'username',
            'handle',
            'title',
          ]);
          if (nestedValue != null) return nestedValue;
        }
      }
    }
  }
  return null;
}

List<String> _stringListField(Map<String, dynamic> map, List<String> keys) {
  final List<String> values = [];
  for (final String key in keys) {
    final Object? value = map[key];
    if (value is String) values.addAll(value.split(','));
    if (value is List) {
      for (final Object? item in value) {
        if (item is String) values.add(item);
        final Map<String, dynamic>? itemMap = _mapOf(item);
        if (itemMap != null) {
          final String? name = _stringField(itemMap, const [
            'name',
            'title',
            'slug',
          ]);
          if (name != null) values.add(name);
        }
      }
    }
  }
  return values.map(_clean).where((value) => value.isNotEmpty).toList();
}

Post? _postFromEmbeddedMap(
  CustomHostSource source,
  Map<String, dynamic> map,
  String pageUrl, {
  String? artistHint,
}) {
  String? detail = _stringField(map, const [
    'url',
    'link',
    'href',
    'permalink',
    'canonicalUrl',
    'canonical_url',
  ]);
  detail = _absolutize(detail, pageUrl);
  if (detail == null && source.id == CustomHostSourceId.commissionsGg) {
    final String? detailId = _stringField(map, const [
      'detailId',
      'id',
      '_id',
      'listingId',
      'serviceId',
    ]);
    final String? username = _stringField(map, const [
      'username',
      'handle',
      'creatorUsername',
    ]);
    if (detailId != null && RegExp(r'^[a-f0-9]{16,}$').hasMatch(detailId)) {
      detail = username == null
          ? '${source.baseUrl}/?detailId=$detailId'
          : '${source.baseUrl}/$username?detailId=$detailId';
    }
  }
  if (detail == null) return null;
  final CustomHostLink? link = parseCustomHostLink(detail);
  if (link == null || link.kind != 'post' || link.source.id != source.id) {
    return null;
  }
  String? image;
  for (final String key in const [
    'image',
    'thumbnail',
    'thumbnailUrl',
    'thumbnail_url',
    'cover',
    'coverImage',
    'preview',
    'previewImage',
    'media',
    'images',
    'thumbnails',
    'file',
    'src',
  ]) {
    final String? candidate = _absolutize(_stringField(map, [key]), pageUrl);
    if (candidate == null) continue;
    image ??= candidate;
    if (!candidate.toLowerCase().contains('.avif')) {
      image = candidate;
      break;
    }
  }
  if (image == null || !_isMediaUrl(image) || _isChromeImage(image)) {
    return null;
  }
  // AVIF-only covers decode as warning tiles in Flutter;
  // a listing with no decodable rendition is skipped
  // rather than shown broken (Commissions.gg evidence).
  if (image.toLowerCase().contains('.avif')) return null;
  final String title =
      _stringField(map, const ['title', 'name', 'headline']) ?? '';
  final String? artist =
      _stringField(map, const [
        'artist',
        'creator',
        'seller',
        'author',
        'username',
        'handle',
      ]) ??
      link.username ??
      artistHint;
  final String body =
      _stringField(map, const ['description', 'summary', 'about']) ?? '';
  final String price =
      _stringField(map, const ['price', 'amount', 'startingPrice']) ?? '';
  final String status =
      _stringField(map, const ['status', 'state', 'availability']) ?? '';
  final List<String> tags = _stringListField(map, const [
    'tags',
    'categories',
    'category',
    'keywords',
    'categorySlugs',
    'kind',
  ]);
  final String ratingText = [
    title,
    body,
    status,
    _stringField(map, const ['rating', 'maturity', 'contentRating']) ?? '',
    if (map['isNsfw'] == true || map['nsfw'] == true || map['adult'] == true)
      'nsfw',
    if (map['explicit'] == true) 'explicit',
    if (map['shock'] == true) 'shock',
    ...tags,
  ].join(' ');
  return _post(
    source: source,
    url: link.url,
    file: image,
    preview: image,
    tags: _tagMap({
      'general': tags,
      if (artist != null) 'artist': [artist],
    }),
    uploaderName: artist,
    createdAt: _dateOf(
      _stringField(map, const [
        'datePublished',
        'createdAt',
        'created_at',
        'publishedAt',
      ]),
    ),
    rating: _ratingFor(source, ratingText),
    description: _description(
      title: title,
      priceStatus: [price, status].where((v) => v.isNotEmpty).join(' · '),
      body: body,
    ),
  );
}

Element? _cardRoot(Element anchor, CustomHostSource source, String pageUrl) {
  Element? current = anchor.parent;
  Element? best;
  for (int depth = 0; depth < 8 && current != null; depth++) {
    final Set<String> detailUrls = {};
    for (final Element a in current.querySelectorAll('a[href]')) {
      final String? href = _absolutize(a.attributes['href'], pageUrl);
      if (href == null) continue;
      final CustomHostLink? link = parseCustomHostLink(href);
      if (link != null && link.kind == 'post' && link.source.id == source.id) {
        detailUrls.add(link.url);
      }
    }
    if (detailUrls.length > 1) break;
    if (detailUrls.length == 1) best = current;
    current = current.parent;
  }
  return best;
}

/// One browse/search/profile page as grid posts. Cards with
/// no usable media are skipped instead of becoming black
/// tiles; embedded JSON cards and HTML cards are merged and
/// deduped by canonical detail URL.
/// Continuation URL the page itself serves (rel=next, a
/// Load more/Next link or form, or an embedded nextUrl /
/// cursor field whose parameter name the page also uses).
/// Null when the served page carries no continuation —
/// callers must not invent page=N (Artist Alley and
/// Commissions.gg ignore it, phone evidence 2026-12-09).
String? customHostNextPageUrl(
  CustomHostSource source,
  String html, {
  required String pageUrl,
}) {
  final Document doc = parse(html);
  final Uri base = Uri.parse(pageUrl);
  String? accept(String? raw) {
    final String? abs = _absolutize(raw, pageUrl);
    if (abs == null) return null;
    final Uri? uri = Uri.tryParse(abs);
    if (uri == null || !customHostCookieAllowed(source, uri)) return null;
    if (abs == pageUrl) return null;
    return abs;
  }

  for (final Element link in doc.querySelectorAll('link[rel="next"]')) {
    final String? url = accept(link.attributes['href']);
    if (url != null) return url;
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String label =
        '${a.text} ${a.attributes['aria-label'] ?? ''} '
                '${a.attributes['rel'] ?? ''} ${a.attributes['class'] ?? ''}'
            .toLowerCase();
    if (!RegExp(
      r'load more|next page|rel=.?next|pagination-next',
    ).hasMatch(label)) {
      continue;
    }
    final String? url = accept(a.attributes['href']);
    if (url != null) return url;
  }
  // Served continuation in data attributes / form actions
  // (Artist Alley browse is a JS app; its load-more control
  // may carry the next URL or cursor instead of an anchor).
  for (final Element el in doc.querySelectorAll('*')) {
    for (final String attr in const [
      'data-next-url',
      'data-next-page-url',
      'data-load-more-url',
      'data-more-url',
    ]) {
      final String? url = accept(el.attributes[attr]);
      if (url != null) return url;
    }
    final String? cursor =
        el.attributes['data-next-cursor'] ?? el.attributes['data-cursor'];
    final String? param = el.attributes['data-cursor-param'];
    if (cursor != null && cursor.isNotEmpty && param != null) {
      final Uri uri = base.replace(
        queryParameters: {...base.queryParameters, param: cursor},
      );
      final String? url = accept(uri.toString());
      if (url != null) return url;
    }
  }
  for (final Element form in doc.querySelectorAll('form[action]')) {
    final String label = '${form.text} ${form.attributes['class'] ?? ''}'
        .toLowerCase();
    if (!RegExp(r'load more|next').hasMatch(label)) continue;
    final String? url = accept(form.attributes['action']);
    if (url != null) return url;
  }
  for (final Map<String, dynamic> map in _embeddedJsonMaps(doc)) {
    for (final String key in const [
      'nextUrl',
      'nextPageUrl',
      'next_page_url',
      'loadMoreUrl',
      'moreUrl',
      'next',
    ]) {
      final Object? value = map[key];
      if (value is String && value.contains('/')) {
        final String? url = accept(value);
        if (url != null) return url;
      }
    }
    // Cursor field + the parameter name the page's own
    // URLs use for it (never a guessed name alone).
    for (final String key in const [
      'nextCursor',
      'next_cursor',
      'endCursor',
      'nextEndCursor',
      'cursor',
      'after',
      'offset',
    ]) {
      final Object? value = map[key];
      if (value == null || '$value'.isEmpty) continue;
      final String param =
          const {
            'nextCursor',
            'next_cursor',
            'endCursor',
            'nextEndCursor',
          }.contains(key)
          ? 'cursor'
          : key;
      if (!html.contains('$param=')) continue;
      final Uri uri = base.replace(
        queryParameters: {...base.queryParameters, param: '$value'},
      );
      final String? url = accept(uri.toString());
      if (url != null) return url;
    }
  }
  // Next.js RSC flight payloads are not JSON scripts, so the
  // embedded-map walk misses them; scan the served text for
  // the same continuation fields, still never inventing a
  // parameter the page does not itself use.
  final RegExp urlField = RegExp(
    r'\\?"(?:nextUrl|nextPageUrl|loadMoreUrl|moreUrl)\\?"\s*:\s*\\?"([^"\\]+)\\?"',
  );
  for (final RegExpMatch match in urlField.allMatches(html)) {
    final String? url = accept(match.group(1)?.replaceAll(r'\/', '/'));
    if (url != null) return url;
  }
  if (html.contains('cursor=')) {
    final RegExp cursorField = RegExp(
      r'\\?"(?:nextCursor|endCursor|nextEndCursor)\\?"\s*:\s*\\?"([^"\\]+)\\?"',
    );
    final RegExpMatch? match = cursorField.firstMatch(html);
    if (match != null) {
      final Uri uri = base.replace(
        queryParameters: {...base.queryParameters, 'cursor': match.group(1)!},
      );
      final String? url = accept(uri.toString());
      if (url != null) return url;
    }
  }
  return null;
}

/// Artist Alley browse continuation served in the page's RSC
/// payload (`next:{page,asOf}` + `source:{from,query}`) and
/// replayed to the browse server action on scroll (HAR
/// evidence 2026-12-10; `?page=N` is ignored by the site).
class ArtistAlleyContinuation {
  const ArtistAlleyContinuation({
    required this.page,
    required this.asOf,
    required this.source,
  });

  final int page;
  final String asOf;
  final Map<String, dynamic> source;
}

Object? _cleanRscValue(Object? value) {
  if (value == r'$undefined') return null;
  if (value is Map) {
    return <String, dynamic>{
      for (final MapEntry<dynamic, dynamic> e in value.entries)
        if (_cleanRscValue(e.value) != null)
          e.key.toString(): _cleanRscValue(e.value),
    };
  }
  if (value is List) {
    return [
      for (final Object? item in value)
        if (_cleanRscValue(item) != null) _cleanRscValue(item),
    ];
  }
  return value;
}

ArtistAlleyContinuation? artistAlleyContinuationFromText(
  String text, {
  ArtistAlleyContinuation? previous,
}) {
  // §1197 (Okami 2026-12-30 12:23 CST, PC: «Inicie
  // sesion en artistalley y ahora ya no carga el
  // scroll», build §1162–§1189): page 1 loaded signed-in
  // and scroll died silently. The signed-in RSC payload
  // is bigger (personalized rails, §1174) and does not
  // guarantee the guest shape this parser assumed:
  // `source` within 4000 chars after `next`, page before
  // asOf. A missed continuation meant hasNext=false and
  // page 2 returning [] with no log. Accept both key
  // orders and pair each `next` with the nearest browse
  // `source` anywhere in the payload, before or after;
  // a non-browse rail continuation never wins.
  final String normalized = text.replaceAll(r'\"', '"');
  final List<({int at, Map<String, dynamic> source})> browseSources = [];
  for (final RegExpMatch match in RegExp(
    r'"source"\s*:',
  ).allMatches(normalized)) {
    final int brace = normalized.indexOf('{', match.end);
    if (brace < 0) continue;
    final String? objectText = _balancedObject(normalized, brace);
    if (objectText == null) continue;
    try {
      final Object? decoded = jsonDecode(objectText);
      if (decoded is Map) {
        final Map<String, dynamic> source = (_cleanRscValue(decoded) as Map)
            .cast<String, dynamic>();
        if (source['from'] == 'browse') {
          browseSources.add((at: match.start, source: source));
        }
      }
    } on Object {
      // Not a decodable source object; keep scanning.
    }
  }
  final Iterable<({int page, String asOf, int at})> nexts = [
    for (final RegExpMatch match in RegExp(
      r'"next"\s*:\s*\{\s*"page"\s*:\s*(\d+)\s*,\s*"asOf"\s*:\s*"([^"]+)"',
    ).allMatches(normalized))
      (
        page: int.parse(match.group(1)!),
        asOf: match.group(2)!,
        at: match.start,
      ),
    for (final RegExpMatch match in RegExp(
      r'"next"\s*:\s*\{\s*"asOf"\s*:\s*"([^"]+)"\s*,\s*"page"\s*:\s*(\d+)',
    ).allMatches(normalized))
      (
        page: int.parse(match.group(2)!),
        asOf: match.group(1)!,
        at: match.start,
      ),
  ].toList()..sort((a, b) => a.at.compareTo(b.at));
  for (final ({int page, String asOf, int at}) next in nexts) {
    Map<String, dynamic>? source = previous?.source;
    if (browseSources.isNotEmpty) {
      browseSources.sort(
        (a, b) => (a.at - next.at).abs().compareTo((b.at - next.at).abs()),
      );
      source = browseSources.first.source;
    }
    if (source == null || source['from'] != 'browse') continue;
    return ArtistAlleyContinuation(
      page: next.page,
      asOf: next.asOf,
      source: source,
    );
  }
  return null;
}

/// §1197: signing in/reconnecting builds a fresh client
/// (the §1169 Itaku twin), so cursor/seen are empty while
/// the grid still asks for page N>1; the browse branch
/// returned [] and scroll stopped with no error. Rebuild
/// the continuation by replaying page 1 and the scroll
/// pages before N (ids marked seen by the caller through
/// [onReplayedIds], rows discarded) before serving N.
/// Returns null when the replay honestly ends first.
Future<ArtistAlleyContinuation?> artistAlleyRebuildContinuation({
  required int pageNumber,
  required Future<({List<int> ids, ArtistAlleyContinuation? next})> Function()
  fetchFirstPage,
  required Future<({List<int> ids, ArtistAlleyContinuation? next})> Function(
    ArtistAlleyContinuation continuation,
  )
  fetchNextPage,
  required void Function(List<int> ids) onReplayedIds,
}) async {
  if (pageNumber <= 1) return null;
  final ({List<int> ids, ArtistAlleyContinuation? next}) first =
      await fetchFirstPage();
  onReplayedIds(first.ids);
  ArtistAlleyContinuation? continuation = first.next;
  while (continuation != null && continuation.page < pageNumber) {
    final ({List<int> ids, ArtistAlleyContinuation? next}) page =
        await fetchNextPage(continuation);
    onReplayedIds(page.ids);
    if (page.next == null || page.next!.page <= continuation.page) {
      return null;
    }
    continuation = page.next;
  }
  return continuation != null && continuation.page == pageNumber
      ? continuation
      : null;
}

/// §1232: only Artist Alley browse (no artist profile)
/// may fall through a missing page cursor into the
/// §1197 continuation rebuild; every other custom host
/// keeps the honest empty page for page N>1.
bool artistAlleyMissingCursorRebuilds({
  required bool isArtistAlley,
  required String planUrl,
  required String? artist,
}) =>
    isArtistAlley &&
    artist == null &&
    (Uri.tryParse(planUrl)?.path.startsWith('/browse') ?? false);

List<Object?> artistAlleyBrowseBody(ArtistAlleyContinuation continuation) => [
  continuation.source,
  {'page': continuation.page, 'asOf': continuation.asOf},
];

({List<Post> posts, ArtistAlleyContinuation? next}) artistAlleyPageFromRsc(
  CustomHostSource source,
  String body, {
  required String pageUrl,
  ArtistAlleyContinuation? previous,
}) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  for (final String line in body.split('\n')) {
    final int colon = line.indexOf(':');
    if (colon <= 0) continue;
    Object? decoded;
    try {
      decoded = jsonDecode(line.substring(colon + 1));
    } on Object {
      continue;
    }
    if (decoded is! Map) continue;
    final Object? items = decoded['items'];
    if (items is! List) continue;
    for (final Object? item in items) {
      if (item is! Map) continue;
      final Post? post = _postFromEmbeddedMap(
        source,
        item.cast<String, dynamic>(),
        pageUrl,
      );
      if (post != null && seen.add(post.sources.first)) posts.add(post);
    }
  }
  return (
    posts: posts,
    next: artistAlleyContinuationFromText(body, previous: previous),
  );
}

/// The browse infinite-scroll server action (Next-Action id
/// from the site's own scroll request, HAR 2026-12-10). Read
/// only: it returns the next listing page; cookies ride only
/// to Artist Alley's own host.
Future<String> artistAlleyBrowsePost(
  Dio dio,
  CustomHostSource source,
  String url, {
  required ArtistAlleyContinuation continuation,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) {
  final Uri uri = Uri.parse(url);
  if (!customHostCookieAllowed(source, uri)) {
    throw CustomHostException(
      '${source.name} reads stay on ${source.host}; that link '
      'points elsewhere and was not fetched.',
    );
  }
  final Future<String> run = _customHostQueue.then((_) async {
    final DateTime now = DateTime.now();
    final DateTime? last = _customHostLastRequestAt;
    if (last != null) {
      final Duration wait = customHostRequestPace - now.difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    _customHostLastRequestAt = DateTime.now();
    String? cookie;
    String? userAgent;
    if (identityHeaders != null) {
      for (final MapEntry<String, String> entry in identityHeaders.entries) {
        if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
      }
      userAgent = philomenaBrowserUserAgent(identityHeaders);
    }
    final bool sendCookie = cookie != null && cookie.isNotEmpty;
    try {
      final Response response = await dio.post(
        url,
        data: jsonEncode(artistAlleyBrowseBody(continuation)),
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (status) => status != null && status < 500,
          headers: {
            'Accept': 'text/x-component',
            'Content-Type': 'text/plain;charset=UTF-8',
            'Next-Action': '6013a083d223461639d782f9b948ce9138261b1fdd',
            'Origin': source.baseUrl,
            'Referer': url,
            // §660: guest HTML reads present a browser UA
            // matching this platform; the app agent walls
            // public pages (Sheezy guest, Okami 2026-12-17)
            // that answer fine in a desktop browser.
            HttpHeaders.userAgentHeader:
                (userAgent != null && userAgent.isNotEmpty)
                ? userAgent
                : browserUserAgentForPlatform,
            HttpHeaders.cookieHeader: sendCookie ? cookie : '',
            HttpHeaders.authorizationHeader: '',
          },
        ),
      );
      final int status = response.statusCode ?? 200;
      if (status >= 400) throw _customHostStatusError(source, status);
      final Object? data = response.data;
      if (data is String && data.isNotEmpty) return data;
      throw CustomHostException(
        '${source.name} answered with a page the app could not '
        'read. Try again later.',
      );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status != null) throw _customHostStatusError(source, status);
      throw CustomHostException(
        'Could not reach ${source.name}. Check your connection '
        'and try again.',
      );
    }
  });
  _customHostQueue = run.then<void>((_) {}, onError: (Object _) {});
  return run;
}

/// §1154 (Okami 2026-12-29 12:55 CST, PC Gallery
/// artistalley.org Anonymous «No posts»): the public
/// browse loads guest in a browser (verified live
/// 2026-12-29, listings + prices, no sign-in wall), so
/// guest stays and is never removed; the Dio leg on PC
/// answered a shell/wall with no readable cards and the
/// grid showed bare No posts. Last leg: read the same
/// browse page in the hidden guest browser (real agent,
/// session optional on this source), own host only.
bool artistAlleyGuestHtmlUsable(String html) {
  final String lower = html.toLowerCase();
  if (html.isEmpty ||
      lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser')) {
    return false;
  }
  return lower.contains('cdn.artistalley.org') ||
      lower.contains('/browse') && lower.contains('all art');
}

Future<String?> artistAlleyHiddenDocument(
  String url, {
  Map<String, String>? identityHeaders,
}) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host.toLowerCase() != 'artistalley.org') {
    return null;
  }
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final String html = await reader(
    host: 'https://artistalley.org',
    url: url,
    // §1181 sibling audit: signed-in browse seeds the
    // saved session like every other hidden read leg.
    // §1197: cookies + Web Storage, the Sheezy §1181 /
    // Tumblr §1185 shape; §1174's own proof accepts a
    // storage token, so cookie-only seeding could run
    // this leg guest after sign-in.
    seedCookies: hiddenSeedCookies(identityHeaders),
    seedWebStorage: customHostWebStorageRawEntries(identityHeaders),
  );
  return artistAlleyGuestHtmlUsable(html) ? html : null;
}

/// §1181 (Okami 2026-12-30 09:20 CST, PC Gallery
/// Sheezy.Art account «no readable listings… Guest
/// reading may be walled» after sign-in): Sheezy is
/// web-session-only (§681) but its feed fell into the
/// generic one-page Custom Host branch with no hidden
/// read leg, so a Dio shell/wall the replayed jar no
/// longer passes was final even though the embedded
/// sign-in page loads signed-in. Last leg: read the
/// same page in the hidden browser seeded with the
/// saved session (§1161 pattern), own host only; a
/// wall/login page never counts as listings.
bool sheezyHtmlUsable(String html) {
  final String lower = html.toLowerCase();
  if (html.trim().isEmpty ||
      lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser')) {
    return false;
  }
  if ((lower.contains('sign in to sheezy') ||
          lower.contains('/login?return=')) &&
      !lower.contains('/gallery/')) {
    return false;
  }
  // §1207 (Okami 2026-12-30 13:11 CST, PC build
  // §1162–§1189: «sheezy art no carga con sesion»):
  // the bare host string let the unrendered SPA shell
  // pass as usable — desktop readDocument answers as
  // soon as the page is not a Cloudflare challenge,
  // before the app paints any card — so the parser
  // saw zero cards and the signed-in read died with
  // the honest error. A shell is not listings: only
  // real gallery links count.
  return lower.contains('/gallery/');
}

/// §1207: hidden read script that waits (bounded) for
/// the SPA to paint gallery cards — or to land on the
/// login wall — before posting the document. Reading
/// outerHTML at readiness raced the render on PC.
const String sheezyHiddenReadScript = r'''
for (let i = 0; i < 30; i++) {
  if (document.querySelector('a[href*="/gallery/"]')) break;
  const text = (document.body ? document.body.innerText : '')
    .toLowerCase();
  if (text.indexOf('sign in to sheezy') !== -1 && i > 4) break;
  // §1285: a Cloudflare interstitial never paints
  // cards; break early so the reader leg (transport
  // cookies stripped) runs instead of burning 15 s.
  if (i > 4 && (text.indexOf('just a moment') !== -1 ||
      text.indexOf('checking your browser') !== -1)) break;
  await new Promise((resolve) => setTimeout(resolve, 500));
}
post('html:' + document.documentElement.outerHTML);
''';

/// §1305 (Okami 2026-12-31 13:29 CST, PC build
/// §1286–§1299: «Y sheezy art aun no carga»): §1285
/// stripped transport cookies from every Sheezy
/// hidden leg and never retried — the exact twin
/// Tumblr §1286 fixed and nhentai §1298/TMOHentai
/// §1299/Pixiv §1300 swept, named unswept in the
/// 12:11 repaso. If the headless window cannot mint
/// a fresh clearance, stripped-only seeding dies on
/// the interstitial. Session/storage-only first
/// (§1285 intact), one full-jar retry only when
/// transport cookies were stripped.
List<Map<String, String>> sheezyHiddenSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  return [stripped, if (full.length != stripped.length) full];
}

/// §1316 (Okami 2026-12-31 15:30 CST, PC build
/// §1300–§1309 log: Dio empty cards=0, hidden
/// unusable attempt=0 seeded=1 storage=1 exactly
/// 45 s later): the caller caps (runner 25 s +
/// reader 20 s) were shorter than the desktop legs
/// themselves — readiness polls up to ~30 s, then
/// the read script waits up to 15 s for cards, and
/// the reader polls the challenge up to 12 s. Both
/// attempts were abandoned in the serial hidden
/// queue before either could answer, the §1306
/// class unswept in Sheezy. Caps now cover
/// readiness + script; only attempt=0 ran because
/// the jar held no transport cookie to retry with
/// (§1305 intact). Unusable now names its reason
/// (wall/login/shell/empty/error class) so the
/// next log says which page actually answered.
const Duration sheezyHiddenRunnerTimeout = Duration(seconds: 55);
const Duration sheezyHiddenReaderTimeout = Duration(seconds: 50);

String sheezyHtmlUnusableReason(String html) {
  final String lower = html.toLowerCase();
  if (html.trim().isEmpty) return 'empty';
  if (lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser')) {
    return 'wall';
  }
  if ((lower.contains('sign in to sheezy') ||
          lower.contains('/login?return=')) &&
      !lower.contains('/gallery/')) {
    return 'login';
  }
  return lower.contains('/gallery/') ? 'usable' : 'shell';
}

Future<String?> sheezyHiddenDocument(
  String url, {
  Map<String, String>? identityHeaders,
}) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host.toLowerCase() != 'sheezy.art') {
    return null;
  }
  // §1207: prefer the script runner so the read waits
  // for painted cards; the plain document reader is
  // the fallback when no runner is registered.
  // §1236: runner failure/unusable falls through to
  // the reader leg, same host, same seeding; with no
  // reader the runner error still propagates.
  // §1305: both legs run per seed attempt (stripped
  // first, full jar once on failure).
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  final Map<String, String> seedStorage = customHostWebStorageRawEntries(
    identityHeaders,
  );
  Object? runnerError;
  StackTrace? runnerStack;
  final List<Map<String, String>> attempts = sheezyHiddenSeedAttempts(
    identityHeaders,
  );
  for (int attempt = 0; attempt < attempts.length; attempt++) {
    final Map<String, String> seedCookies = attempts[attempt];
    String runnerReason = 'no-runner';
    String readerReason = 'no-reader';
    if (runner != null) {
      try {
        final String envelope = await runner(
          pageUrl: url,
          script: sheezyHiddenReadScript,
          waitForLoad: true,
          seedCookies: seedCookies,
          // §1181 log: capture ready with only
          // cf_clearance in the jar — Sheezy's session
          // lives in Web Storage, so cookie seeding
          // alone ran guest.
          seedWebStorage: seedStorage,
        ).timeout(sheezyHiddenRunnerTimeout);
        if (envelope.startsWith('html:')) {
          final String html = envelope.substring('html:'.length);
          if (sheezyHtmlUsable(html)) {
            Logger('Sheezy').info(
              'Sheezy leg=hidden outcome=ok attempt=$attempt '
              'seeded=${seedCookies.length} '
              'storage=${seedStorage.length}',
            );
            return html;
          }
          runnerReason = sheezyHtmlUnusableReason(html);
        } else {
          runnerReason = 'bad-envelope';
        }
      } on Object catch (e, stack) {
        runnerError = e;
        runnerStack = stack;
        runnerReason = hiddenSessionFailureOutcome(e);
      }
    }
    if (reader != null) {
      try {
        final String html = await reader(
          host: 'https://sheezy.art',
          url: url,
          seedCookies: seedCookies,
          seedWebStorage: seedStorage,
        ).timeout(sheezyHiddenReaderTimeout);
        if (sheezyHtmlUsable(html)) {
          Logger('Sheezy').info(
            'Sheezy leg=reader outcome=ok attempt=$attempt '
            'seeded=${seedCookies.length} '
            'storage=${seedStorage.length}',
          );
          return html;
        }
        readerReason = sheezyHtmlUnusableReason(html);
      } on Object catch (e, stack) {
        runnerError ??= e;
        runnerStack ??= stack;
        readerReason = hiddenSessionFailureOutcome(e);
      }
    }
    Logger('Sheezy').info(
      'Sheezy leg=hidden outcome=unusable attempt=$attempt '
      'seeded=${seedCookies.length} storage=${seedStorage.length} '
      'runner=$runnerReason reader=$readerReason',
    );
  }
  if (reader == null && runnerError != null) {
    Error.throwWithStackTrace(runnerError, runnerStack!);
  }
  return null;
}

/// §1181 honest Sheezy error: signed-in names the saved
/// session as kept, never deleted, and never calls the
/// signed-in read guest-walled.
String sheezyBrowseError(int? status) =>
    'Sheezy.Art no cargó con tu sesión'
    '${status == null ? '' : ' (respondió $status)'}'
    '. Tu sesión guardada no se borró; toca Try again '
    'o reconecta la website session en Edit account.';

/// §1316 HAR amendment (Okami 2026-12-31 15:37 CST,
/// Drive sheezy.zip: sheezy-home.har + sheezy-hot.har,
/// sanitized — Cookie/Authorization stripped, names not
/// inspectable, values never repeated): browse is Remix.
/// The document GET /browse (home) and
/// /browse?q=>trending (hot) answers 200 SSR signed-in
/// (logout, 32 /gallery/ links, cdn.sheezy.art covers),
/// then the app itself reads pages as
/// GET /browse?page=N&q=<_data route> with accept */*:
/// {artworks[30], infinite, limit, page, query}, rows
/// {_id{$oid}, status, thumbnail{$oid},
/// thumbnail_nsfw{$oid}, title, type, slug, rating,
/// userData{username,...}, personaData?, content_warnings}.
/// Covers are https://cdn.sheezy.art/<thumbnail oid>
/// (root _data env S3_DEFAULT_URI). The HTML Dio leg
/// answered empty cards=0 in the app while the browser
/// SSR carries cards, so the proven _data JSON leg now
/// runs first, paginating for real (page 2 in both
/// HARs); HTML + hidden legs stay as fallback. The
/// handshake leg (/api/auth/handshake?token=) is not
/// replayed: its token source is not in the export.
const String sheezyBrowseDataRoute =
    'routes/_frontend/_public/browse/_index/_index';

String sheezyBrowseDataUrl(String planUrl, int page) {
  final Uri uri = Uri.parse(planUrl);
  return uri
      .replace(
        queryParameters: {
          ...uri.queryParameters,
          'page': '$page',
          '_data': sheezyBrowseDataRoute,
        },
      )
      .toString();
}

String? _sheezyOid(Object? value) {
  if (value is Map) {
    final Object? oid = value[r'$oid'];
    if (oid is String && oid.isNotEmpty) return oid;
  }
  if (value is String && value.isNotEmpty) return value;
  return null;
}

/// One Remix browse page as grid posts. Rating is the
/// site's numeric maturity (HAR: 1024 general rows,
/// 1048576 mature rows with content warnings); anything
/// above general maps questionable, never safe. Rows
/// carry no tag list in this payload — content warnings
/// and type ride as general tags, detail resolves the
/// rest like the HTML cards did.
List<Post> sheezyArtworksFromRemixData(CustomHostSource source, String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body.trim());
  } on Object {
    return const [];
  }
  if (decoded is! Map) return const [];
  final Object? artworks = decoded['artworks'];
  if (artworks is! List) return const [];
  final List<Post> posts = [];
  final Set<String> seen = {};
  for (final Object? raw in artworks) {
    if (raw is! Map) continue;
    final Map<String, dynamic> row = raw.cast<String, dynamic>();
    final Map<String, dynamic> user = _mapOf(row['userData']) ?? const {};
    final Map<String, dynamic>? persona = _mapOf(row['personaData']);
    final String? username = _stringField(user, const ['username']);
    final String? slug = _stringField(row, const ['slug']);
    final String? thumbOid = _sheezyOid(row['thumbnail']);
    if (username == null || slug == null || thumbOid == null) continue;
    final String? personaName = persona == null
        ? null
        : _stringField(persona, const ['username']);
    final String url = personaName == null
        ? '${source.baseUrl}/$username/gallery/$slug'
        : '${source.baseUrl}/$username/persona/$personaName/gallery/$slug';
    if (!seen.add(url)) continue;
    final String cover = 'https://cdn.sheezy.art/$thumbOid';
    final String title = _stringField(row, const ['title']) ?? '';
    final String type = _stringField(row, const ['type']) ?? '';
    final List<String> warnings = [
      for (final Object? warning
          in (row['content_warnings'] as List? ?? const []))
        if (warning is String && warning.isNotEmpty) warning,
    ];
    final Object? ratingValue = row['rating'];
    final int ratingCode = ratingValue is num ? ratingValue.toInt() : 0;
    posts.add(
      _post(
        source: source,
        url: url,
        file: cover,
        preview: cover,
        tags: _tagMap({
          'general': [if (type.isNotEmpty) type, ...warnings],
          'artist': [username],
        }),
        uploaderName: username,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        rating: ratingCode > 1024 ? Rating.q : Rating.s,
        description: _description(title: title),
      ),
    );
  }
  return posts;
}

/// §1154 honest browse error, guest and signed-in alike
/// (Okami 2026-12-29 13:00 CST: «Tampoco carga al
/// iniciar sesión»): public browse exists, so never bare
/// No posts and never forced Sign in; signed-in names
/// the saved session as kept, never deleted, and asks
/// to reconnect the website session in Edit account.
String artistAlleyBrowseError(int? status, {required bool signedIn}) => signedIn
    ? 'Artist Alley no cargó con tu sesión'
          '${status == null ? '' : ' (respondió $status)'}'
          '. Tu sesión guardada no se borró; toca Try '
          'again o reconecta la website session en '
          'Edit account.'
    : 'Artist Alley no cargó como guest'
          '${status == null ? '' : ' (respondió $status)'}'
          '. Su browse es público sin iniciar sesión; '
          'toca Try again o conecta la website session '
          'opcional en Edit account.';

String artistAlleyGuestError(int? status) =>
    artistAlleyBrowseError(status, signedIn: false);

/// Commissions.gg homepage mixed list (HAR 2026-12-10):
/// POST api.commissions.gg/api/v1/service/homepage-mixed-list
/// `{search,tag,homepageLite,skipTotal,page,limit,browseSeed}`,
/// answering base64 JSON `{data:{docs,hasNextPage,browseSeed}}`
/// with service/portfolio docs. Read-only Custom Host use.
({List<Post> posts, bool hasNextPage, int? browseSeed})
commissionsGgPageFromPayload(CustomHostSource source, String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body.trim());
  } on Object {
    try {
      decoded = jsonDecode(utf8.decode(base64Decode(body.trim())));
    } on Object {
      decoded = null;
    }
  }
  if (decoded is! Map) {
    return (posts: const [], hasNextPage: false, browseSeed: null);
  }
  final Object? data = decoded['data'];
  if (data is! Map) {
    return (posts: const [], hasNextPage: false, browseSeed: null);
  }
  final List<Post> posts = [];
  final Set<String> seen = {};
  final Object? docs = data['docs'];
  if (docs is List) {
    for (final Object? doc in docs) {
      if (doc is! Map) continue;
      final Object? rawItem = doc['item'];
      if (rawItem is! Map) continue;
      final Map<String, dynamic> item = rawItem.cast<String, dynamic>();
      final Map<String, dynamic> creator =
          _mapOf(item['creator']) ?? _mapOf(item['user_details']) ?? const {};
      final String? username = _stringField(creator, const [
        'userName',
        'username',
        'handle',
      ]);
      final String? id = _stringField(item, const ['_id', 'id']);
      if (username == null || id == null) continue;
      String? image;
      for (final String key in const ['media', 'publicMedia', 'images']) {
        final Object? media = item[key];
        if (media is List && media.isNotEmpty && media.first is Map) {
          final Map<String, dynamic> first = (media.first as Map)
              .cast<String, dynamic>();
          image = _stringField(first, const [
            'posterUrl',
            'file',
            'url',
            'src',
          ]);
          if (image != null) break;
        }
      }
      image ??= _stringField(item, const ['thumbnail', 'image', 'cover']);
      if (image == null) continue;
      final List<String> tags = [
        for (final String tag in _stringListField(item, const ['tags']))
          tag.replaceFirst('#', ''),
        ..._stringListField(item, const ['suitableAudience']),
        if (_stringField(item, const ['category']) != null)
          _stringField(item, const ['category'])!,
      ];
      final Object? price =
          item['listingPrice'] ?? item['basePrice'] ?? item['price'];
      final Post? post = _postFromEmbeddedMap(source, {
        'href': '${source.baseUrl}/$username?detailId=$id',
        'image': image,
        'username': username,
        'title': item['title'],
        'description': item['description'],
        'price': price == null
            ? null
            : '${item['currency'] ?? ''} $price'.trim(),
        'tags': tags,
        'rating': _stringListField(item, const ['suitableAudience']).join(' '),
        'createdAt': item['createdAt'],
      }, source.baseUrl);
      if (post != null && seen.add(post.sources.first)) posts.add(post);
    }
  }
  final Object? seed = data['browseSeed'];
  return (
    posts: posts,
    hasNextPage: data['hasNextPage'] == true && posts.isNotEmpty,
    browseSeed: seed is num ? seed.toInt() : null,
  );
}

Future<String> commissionsGgHomepagePost(
  Dio dio,
  CustomHostSource source, {
  required int page,
  required String search,
  required int browseSeed,
  CancelToken? cancelToken,
}) {
  final Future<String> run = _customHostQueue.then((_) async {
    final DateTime now = DateTime.now();
    final DateTime? last = _customHostLastRequestAt;
    if (last != null) {
      final Duration wait = customHostRequestPace - now.difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    _customHostLastRequestAt = DateTime.now();
    try {
      final Response response = await dio.post(
        'https://api.commissions.gg/api/v1/service/homepage-mixed-list',
        data: {
          'search': search,
          'tag': '',
          'homepageLite': true,
          'skipTotal': true,
          'page': page,
          'limit': 12,
          'browseSeed': browseSeed,
        },
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (status) => status != null && status < 500,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            'Origin': source.baseUrl,
            'Referer': '${source.baseUrl}/',
            // Guest API read; the website cookie stays on
            // www.commissions.gg and never rides to api.*.
            HttpHeaders.cookieHeader: '',
            HttpHeaders.authorizationHeader: '',
          },
        ),
      );
      final int status = response.statusCode ?? 200;
      if (status >= 400) throw _customHostStatusError(source, status);
      return response.data?.toString() ?? '';
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status != null) throw _customHostStatusError(source, status);
      throw CustomHostException(
        'Could not reach ${source.name}. Check your connection '
        'and try again.',
      );
    }
  });
  _customHostQueue = run.then<void>((_) {}, onError: (Object _) {});
  return run;
}

List<Post> customHostListPageFromHtml(
  CustomHostSource source,
  String html, {
  required String pageUrl,
  String? artistHint,
}) {
  final Document doc = parse(html);
  final Map<String, Post> byUrl = {};
  // Media repeated across many cards is site chrome (verified
  // badges, avatars, placeholders), never a listing cover.
  final Map<String, int> mediaCounts = {};
  for (final Element img in doc.querySelectorAll('img')) {
    final String? url = _elementMedia(img, pageUrl);
    if (url != null) mediaCounts[url] = (mediaCounts[url] ?? 0) + 1;
  }

  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String? href = _absolutize(anchor.attributes['href'], pageUrl);
    if (href == null) continue;
    final CustomHostLink? link = parseCustomHostLink(href);
    if (link == null || link.kind != 'post' || link.source.id != source.id) {
      continue;
    }
    if (byUrl.containsKey(link.url)) continue;
    final Element root = _cardRoot(anchor, source, pageUrl) ?? anchor;
    final List<String> media = _mediaIn(
      root,
      pageUrl,
    ).where((url) => (mediaCounts[url] ?? 0) < 4).toList();
    if (media.isEmpty) continue;

    String title = _clean(anchor.attributes['aria-label']);
    if (title.isEmpty) title = _clean(anchor.attributes['title']);
    if (title.isEmpty) {
      title = _clean(anchor.querySelector('img')?.attributes['alt']);
    }
    if (title.isEmpty) {
      title = _clean(root.querySelector('h1, h2, h3, h4')?.text);
    }
    if (title.isEmpty) title = _clean(anchor.text);
    if (title.length > 160) title = title.substring(0, 160).trim();

    String? artist = link.username ?? artistHint;
    final List<String> general = [..._hashtags(_clean(root.text))];
    for (final Element a in root.querySelectorAll('a[href]')) {
      final String? other = _absolutize(a.attributes['href'], pageUrl);
      if (other == null) continue;
      final CustomHostLink? otherLink = parseCustomHostLink(other);
      if (otherLink != null &&
          otherLink.kind == 'user' &&
          otherLink.source.id == source.id &&
          otherLink.username != null) {
        artist ??= otherLink.username;
      }
      final String path = Uri.tryParse(other)?.path.toLowerCase() ?? '';
      if (path.contains('/tag') || path.contains('/category')) {
        final String text = _clean(a.text);
        if (text.isNotEmpty && text.length <= 60) general.add(text);
      }
    }
    final String rootText = _spacedText(root);
    final Element? img = root.querySelector('img');
    final int width = int.tryParse(img?.attributes['width'] ?? '') ?? 640;
    final int height = int.tryParse(img?.attributes['height'] ?? '') ?? 640;
    byUrl[link.url] = _post(
      source: source,
      url: link.url,
      file: media.first,
      preview: media.first,
      tags: _tagMap({
        'general': general,
        if (artist != null) 'artist': [artist],
      }),
      uploaderName: artist,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      rating: _ratingFor(source, '$title $rootText'),
      description: _description(
        title: title,
        priceStatus: _priceStatusText(rootText),
      ),
      width: width,
      height: height,
    );
  }
  for (final Map<String, dynamic> map in _embeddedJsonMaps(doc)) {
    final Post? post = _postFromEmbeddedMap(
      source,
      map,
      pageUrl,
      artistHint: artistHint,
    );
    if (post == null) continue;
    final Post? existing = byUrl[post.sources.first];
    if (existing == null) {
      byUrl[post.sources.first] = post;
    } else if ((existing.file ?? '').toLowerCase().contains('.avif') &&
        !(post.file ?? '').toLowerCase().contains('.avif')) {
      // Keep the HTML card copy (distinct per listing); only
      // swap an undecodable cover for a decodable rendition.
      byUrl[post.sources.first] = existing.copyWith(
        file: post.file,
        sample: post.file,
        preview: post.preview,
      );
    }
  }
  return byUrl.values.toList();
}

String? _metaContent(Document doc, List<String> names) {
  for (final Element meta in doc.querySelectorAll('meta')) {
    final String key =
        (meta.attributes['property'] ?? meta.attributes['name'] ?? '')
            .toLowerCase();
    if (names.contains(key)) {
      final String value = _clean(meta.attributes['content']);
      if (value.isNotEmpty) return value;
    }
  }
  return null;
}

/// One detail page merged onto its list card when there is
/// one. Returns null when the page carries no usable media
/// and the list card cannot supply it either.
Post? customHostPostFromDetailHtml(
  CustomHostSource source,
  String html, {
  required String url,
  Post? listPost,
}) {
  final Document doc = parse(html);
  final CustomHostLink? link = parseCustomHostLink(url);
  final String canonical = link?.url ?? url;

  String title =
      _metaContent(doc, const ['og:title', 'twitter:title']) ??
      _clean(doc.querySelector('h1')?.text);
  if (title.isEmpty) title = _clean(doc.querySelector('title')?.text);
  for (final String suffix in [
    ' | ${source.name}',
    ' - ${source.name}',
    ' · ${source.name}',
  ]) {
    if (title.endsWith(suffix)) {
      title = title.substring(0, title.length - suffix.length).trim();
    }
  }

  final Element scope =
      doc.querySelector('main') ?? doc.querySelector('article') ?? doc.body!;
  final List<String> media = [];
  final Set<String> seenMedia = {};
  for (final String? candidate in [
    _absolutize(
      _metaContent(doc, const ['og:image', 'twitter:image']),
      canonical,
    ),
    ..._mediaIn(scope, canonical),
  ]) {
    if (candidate != null &&
        _isMediaUrl(candidate) &&
        !_isChromeImage(candidate) &&
        seenMedia.add(candidate)) {
      media.add(candidate);
    }
  }
  // Embedded JSON may carry the full-size media the rendered
  // detail hides behind a carousel.
  for (final Map<String, dynamic> map in _embeddedJsonMaps(doc)) {
    final Post? embedded = _postFromEmbeddedMap(source, map, canonical);
    if (embedded != null &&
        embedded.sources.first == canonical &&
        embedded.file != null &&
        seenMedia.add(embedded.file!)) {
      media.insert(0, embedded.file!);
    }
  }

  final String? file = media.firstOrNull ?? listPost?.file;
  if (file == null) return null;
  // YCH.Commishes: keep the list card's proven-real thumb
  // as preview instead of the detail full form, which the
  // server answers with the Explicit placeholder; the
  // detail post replaces the list post in the shared
  // cache, so overwriting it poisoned the grid tile on
  // return (phone evidence 2026-12-10). `_post` also
  // derives the thumb when there is no list card.
  final String? listThumb =
      source.id == CustomHostSourceId.ychCommishes &&
          (listPost?.preview ?? '').contains('/image/thumb/')
      ? listPost!.preview
      : null;
  final String preview =
      listThumb ?? media.firstOrNull ?? listPost?.preview ?? file;

  String? artist = link?.username ?? listPost?.uploaderName;
  final Map<String, List<String>> credits = {};
  final List<String> general = [..._hashtags(_clean(scope.text))];
  for (final Element a in scope.querySelectorAll('a[href]')) {
    final String? href = _absolutize(a.attributes['href'], canonical);
    if (href == null) continue;
    final CustomHostLink? other = parseCustomHostLink(href);
    if (other != null && other.source.id == source.id) {
      if (other.kind == 'user' && other.username != null) {
        artist ??= other.username;
      }
      if (other.kind == 'search' && other.searchTags != null) {
        for (final String tag in other.searchTags!.split(' ')) {
          final int colon = tag.indexOf(':');
          if (colon > 0) {
            final String category = tag.substring(0, colon);
            final String value = _clean(a.text).isNotEmpty
                ? _clean(a.text)
                : tag.substring(colon + 1).replaceAll('_', ' ');
            credits.putIfAbsent(category, () => []).add(value);
          } else if (tag.isNotEmpty) {
            general.add(tag);
          }
        }
      }
    }
    final String path = Uri.tryParse(href)?.path.toLowerCase() ?? '';
    if (path.contains('/tag') || path.contains('/category')) {
      final String text = _clean(a.text);
      if (text.isNotEmpty && text.length <= 60) general.add(text);
    }
  }
  final String scopeText = _spacedText(scope);
  if (source.id == CustomHostSourceId.vgen) {
    // Sensitive Content categories drive the NSFW-off rule:
    // keep the exact category text as tags.
    for (final String category in const [
      'Sexually suggestive (18+)',
      'Sexual nudity (18+)',
      'Gore / heavy violence (18+)',
      'Revealing clothes',
      'Artistic nudity',
      'Blood',
    ]) {
      if (scopeText.toLowerCase().contains(category.toLowerCase())) {
        general.add(category);
      }
    }
  }
  for (final MapEntry<String, List<String>> entry in _creditsFromText(
    scopeText,
  ).entries) {
    credits.putIfAbsent(entry.key, () => []).addAll(entry.value);
  }
  if (artist != null) {
    credits.putIfAbsent('artist', () => []).add(artist);
  }

  String body =
      _metaContent(doc, const ['og:description', 'description']) ?? '';
  if (body.length < 40) {
    final String text = _clean(
      scope.querySelector('article')?.text ?? scope.text,
    );
    if (text.length > body.length) {
      body = text.length > 4000 ? text.substring(0, 4000).trim() : text;
    }
  }

  DateTime createdAt = _dateOf(
    _metaContent(doc, const ['article:published_time']) ??
        scope.querySelector('time[datetime]')?.attributes['datetime'],
  );
  if (createdAt.millisecondsSinceEpoch == 0 &&
      listPost != null &&
      listPost.createdAt.millisecondsSinceEpoch != 0) {
    createdAt = listPost.createdAt;
  }
  if (createdAt.millisecondsSinceEpoch == 0) {
    // Epoch marks a list partial; a detail page that simply
    // publishes no date (YCH.art auctions) must still finish
    // loading instead of holding the skeleton forever
    // (phone evidence 2026-12-08). 1ms = completed, unknown.
    createdAt = DateTime.fromMillisecondsSinceEpoch(1, isUtc: true);
  }

  final Map<String, List<String>> tags = _tagMap({
    'general': [...general, ...?listPost?.tags['general']],
    for (final MapEntry<String, List<String>> entry in credits.entries)
      entry.key: entry.value,
    for (final MapEntry<String, List<String>> entry
        in (listPost?.tags ?? const <String, List<String>>{}).entries)
      if (!credits.containsKey(entry.key)) entry.key: entry.value,
  });

  return _post(
    source: source,
    url: canonical,
    file: file,
    preview: preview,
    tags: tags,
    uploaderName: artist,
    createdAt: createdAt,
    rating: _maxRating(
      _ratingFor(source, '$title $body $scopeText'),
      listPost?.rating ?? Rating.s,
    ),
    description: _description(
      title: title,
      priceStatus: _priceStatusText(scopeText),
      body: body,
      credits: {
        for (final MapEntry<String, List<String>> entry in credits.entries)
          if (entry.key != 'artist') entry.key: entry.value,
      },
    ),
    width: listPost?.width ?? 640,
    height: listPost?.height ?? 640,
    score: listPost?.score ?? 0,
    commentCount: listPost?.commentCount ?? 0,
  );
}

/// A creator profile page as a [User]. The uploads themselves
/// are read through the post search (`user:<handle>`), which
/// is where the selectable artist name leads.
User? customHostUserFromProfileHtml(
  CustomHostSource source,
  String html, {
  required String username,
  required String url,
  int? postCount,
}) {
  final Document doc = parse(html);
  final String lower = html.toLowerCase();
  if (lower.contains('page not found') ||
      lower.contains('user not found') ||
      lower.contains('profile not found')) {
    return null;
  }
  String name = _clean(doc.querySelector('h1')?.text);
  if (name.isEmpty) {
    name = _metaContent(doc, const ['og:title']) ?? username;
  }
  for (final String suffix in [
    ' | ${source.name}',
    ' - ${source.name}',
    ' · ${source.name}',
    ' (@$username)',
  ]) {
    if (name.endsWith(suffix)) {
      name = name.substring(0, name.length - suffix.length).trim();
    }
  }
  if (name.isEmpty) name = username;
  String? avatar = _absolutize(
    _metaContent(doc, const ['og:image', 'twitter:image']),
    url,
  );
  if (avatar != null &&
      _isChromeImage(avatar.replaceAll('avatar', 'profile'))) {
    avatar = null;
  }
  final String bio =
      _metaContent(doc, const ['og:description', 'description']) ?? '';
  return User(
    id: customHostPostId(source, 'user:$username'),
    name: username,
    avatarId: null,
    about: UserAbout(bio: bio.isEmpty ? name : bio, comission: null),
    stats: UserStats(
      createdAt: null,
      levelString: source.name,
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: postCount,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
    avatarUrl: avatar,
  );
}

CustomHostException _customHostStatusError(
  CustomHostSource source,
  int status,
) => switch (status) {
  404 => CustomHostException(
    '${source.name} could not find that post or artist (404).',
    statusCode: 404,
  ),
  401 || 403 => CustomHostException(
    '${source.name} blocked this request (HTTP $status). '
    'Guest reading may be walled here; reconnect the website '
    'session from Edit account or try again later.',
    statusCode: status,
  ),
  429 => CustomHostException(
    '${source.name} rate-limited the request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => CustomHostException(
    '${source.name} answered with HTTP $status. Try again later.',
    statusCode: status,
  ),
};

/// One YCH.art front-page JSON page (`/?page=N&action=list`,
/// the site's own Show-more/scroll loader): auctions with
/// artist username, rating (2+ is NSFW) and CDN image name.
List<Post> ychArtListPageFromJson(CustomHostSource source, String body) {
  final Object? decoded = jsonDecode(body);
  if (decoded is! Map) return const [];
  final Object? auctions = decoded['auctions'];
  if (auctions is! List) return const [];
  final List<Post> posts = [];
  for (final Object? item in auctions) {
    if (item is! Map) continue;
    final String path = _clean(item['path']);
    final String username = _clean(item['username']);
    final String image = _clean(item['image']);
    if (path.isEmpty || username.isEmpty || image.isEmpty) continue;
    final bool customThumb = item['custom_thumbnail'] == 1;
    final String file =
        'https://cdn.ych.art/${customThumb ? 'thumbnails' : 'auctions'}'
        '/$username/$image';
    final int ratingValue = item['rating'] is num
        ? (item['rating'] as num).round()
        : 1;
    posts.add(
      _post(
        source: source,
        url: '${source.baseUrl}/auction/$path',
        file: file,
        preview: '$file?class=thumbnail',
        tags: _tagMap({
          'general': [
            if (item['categories'] is List)
              for (final Object? c in item['categories'] as List) _clean(c),
            if (ratingValue > 1) 'nsfw',
          ],
          'artist': [username],
        }),
        uploaderName: username,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        rating: ratingValue > 1 ? Rating.e : Rating.q,
        description: _description(
          title: _clean(item['title']),
          body: _clean(item['blurb']),
        ),
      ),
    );
  }
  return posts;
}

/// One FurYCH listings API page (`/api/listings?page=N`, the
/// site's own infinite-scroll loader).
List<Post> furYchListPageFromJson(CustomHostSource source, String body) {
  final Object? decoded = jsonDecode(body);
  if (decoded is! Map) return const [];
  final Object? data = decoded['data'];
  if (data is! List) return const [];
  final List<Post> posts = [];
  for (final Object? item in data) {
    if (item is! Map) continue;
    final String id = _clean(item['id']);
    if (id.isEmpty) continue;
    final Object? profiles = item['profiles'];
    final String? username = profiles is Map
        ? _clean(profiles['username'])
        : null;
    String? image;
    final Object? images = item['ych_images'];
    if (images is List) {
      for (final Object? img in images) {
        if (img is Map && img['is_primary'] == true) {
          image = _clean(img['thumbnail_url']);
          break;
        }
      }
      if ((image == null || image.isEmpty) && images.isNotEmpty) {
        final Object? first = images.first;
        if (first is Map) image = _clean(first['thumbnail_url']);
      }
    }
    if (image == null || image.isEmpty) continue;
    final bool nsfw = item['is_nsfw'] == true;
    posts.add(
      _post(
        source: source,
        url: '${source.baseUrl}/en/listings/$id',
        file: image,
        preview: image,
        tags: _tagMap({
          'general': [
            _clean(item['category']),
            if (item['tags'] is List)
              for (final Object? t in item['tags'] as List) _clean(t),
            if (nsfw) 'nsfw',
          ],
          if (username != null && username.isNotEmpty) 'artist': [username],
        }),
        uploaderName: username,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        rating: nsfw ? Rating.e : Rating.q,
        description: _description(title: _clean(item['title'])),
      ),
    );
  }
  return posts;
}

/// VGen service objects (`initialServices` in __NEXT_DATA__
/// and the guest search API): serviceID, galleryItems and
/// contentWarnings drive identity, cover and rating tags.
({List<Post> posts, String? nextCursor, List<Object?> categoryIds})
vgenServicesFromPayload(CustomHostSource source, Object? payload) {
  final List<Map<String, dynamic>> services = [];
  String? nextCursor;
  final List<Object?> categoryIds = [];
  void collect(Object? value, int depth) {
    if (depth > 14) return;
    if (value is Map) {
      final Map<String, dynamic> map = value.cast<String, dynamic>();
      if (map.containsKey('serviceID') || map.containsKey('serviceId')) {
        services.add(map);
      }
      final Object? cursor = map['nextCursor'] ?? map['next_cursor'];
      if (cursor is String && cursor.isNotEmpty) nextCursor ??= cursor;
      if (cursor is num) nextCursor ??= cursor.toString();
      // Catalogue categories: id + slug/name pairs.
      final Object? slug = map['slug'] ?? map['categorySlug'];
      final Object? id = map['categoryID'] ?? map['categoryId'] ?? map['id'];
      if (slug is String && id != null && map.containsKey('name')) {
        categoryIds.add((slug: slug, id: id));
      }
      for (final Object? child in map.values) {
        collect(child, depth + 1);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        collect(child, depth + 1);
      }
    }
  }

  collect(payload, 0);
  final Map<String, Post> byUrl = {};
  for (final Map<String, dynamic> map in services) {
    final String serviceId = _clean(map['serviceID'] ?? map['serviceId']);
    if (serviceId.isEmpty) continue;
    String? username = _stringField(map, const [
      'username',
      'handle',
      'creatorUsername',
      'user',
      'creator',
    ]);
    if (username != null && username.contains('/')) {
      username = username.split('/').where((e) => e.isNotEmpty).lastOrNull;
    }
    final String title =
        _stringField(map, const ['title', 'name', 'serviceName']) ?? '';
    String? image;
    final Object? gallery = map['galleryItems'] ?? map['gallery'];
    final List<Object?> items = gallery is List ? gallery : const [];
    for (final Object? item in items) {
      String? candidate;
      if (item is String) candidate = item;
      if (item is Map) {
        candidate = _stringField(item.cast<String, dynamic>(), const [
          'url',
          'imageUrl',
          'image',
          'src',
          'thumbnailUrl',
        ]);
      }
      candidate = _absolutize(candidate, source.baseUrl);
      if (candidate == null ||
          !_isMediaUrl(candidate) ||
          _isChromeImage(candidate)) {
        continue;
      }
      image ??= candidate;
      if (!candidate.toLowerCase().contains('.avif')) {
        image = candidate;
        break;
      }
    }
    image ??= _absolutize(
      _stringField(map, const ['image', 'thumbnail', 'cover', 'preview']),
      source.baseUrl,
    );
    if (image == null || _isChromeImage(image)) continue;
    final List<String> warnings = _stringListField(map, const [
      'contentWarnings',
      'contentWarning',
      'warnings',
    ]);
    final List<String> tags = [
      ..._stringListField(map, const ['tags', 'categories', 'category']),
      ...warnings,
    ];
    final String slug = customHostNormalizeTag(title).replaceAll('_', '-');
    final String url = username != null && username.isNotEmpty
        ? '${source.baseUrl}/$username/service/${slug.isEmpty ? 'service' : slug}/$serviceId'
        : '${source.baseUrl}/service/$serviceId';
    byUrl[url] = _post(
      source: source,
      url: url,
      file: image,
      preview: image,
      tags: _tagMap({
        'general': tags,
        if (username != null && username.isNotEmpty) 'artist': [username],
      }),
      uploaderName: username,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      rating: _ratingFor(source, '$title ${warnings.join(' ')}'),
      description: _description(
        title: title,
        body: _stringField(map, const ['description', 'summary']) ?? '',
      ),
    );
  }
  return (
    posts: byUrl.values.toList(),
    nextCursor: nextCursor,
    categoryIds: categoryIds,
  );
}

({List<Post> posts, String? nextCursor, List<Object?> categoryIds})
vgenServicesFromHtml(CustomHostSource source, String html) {
  final Document doc = parse(html);
  for (final Element script in doc.querySelectorAll('script')) {
    if ((script.attributes['id'] ?? '') != '__NEXT_DATA__') continue;
    try {
      return vgenServicesFromPayload(source, jsonDecode(script.text));
    } on Object {
      break;
    }
  }
  return (posts: const [], nextCursor: null, categoryIds: const []);
}

/// Guest VGen search POST. No cookie, no Authorization and
/// no sortType is ever sent; sequential human pace via the
/// shared Custom Host queue.
Future<String> vgenGuestSearchPost(
  Dio dio, {
  required Map<String, Object?> body,
  CancelToken? cancelToken,
}) {
  final Future<String> run = _customHostQueue.then((_) async {
    final DateTime now = DateTime.now();
    final DateTime? last = _customHostLastRequestAt;
    if (last != null) {
      final Duration wait = customHostRequestPace - now.difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    _customHostLastRequestAt = DateTime.now();
    try {
      final Response response = await dio.post(
        'https://api.vgen.co/commission/services/search',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (status) => status != null && status < 500,
          headers: {
            'Accept': 'application/json',
            'Content-Type': 'application/json',
            HttpHeaders.cookieHeader: '',
            HttpHeaders.authorizationHeader: '',
          },
        ),
      );
      final int status = response.statusCode ?? 200;
      if (status >= 400) {
        throw CustomHostException(
          'VGen search answered HTTP $status. Try again later.',
          statusCode: status,
        );
      }
      return response.data?.toString() ?? '';
    } on DioException catch (e) {
      throw CustomHostException(
        'Could not reach VGen search (HTTP ${e.response?.statusCode}).',
        statusCode: e.response?.statusCode,
      );
    }
  });
  _customHostQueue = run.then<void>((_) {}, onError: (Object _) {});
  return run;
}

/// YCH.Commishes numeric rating from its JSON payloads
/// (HAR 2026-12-10): 0 safe, 1 questionable, 2 explicit,
/// 3 shock; `adult` corroborates 1+. The mark tag drives
/// the local NSFW-off hiding (explicit/shock) and is never
/// written to the account.
({Rating rating, String? mark}) _commishesRating(Map<String, dynamic> map) {
  final Object? raw = map['rating'];
  final int? value = raw is num ? raw.toInt() : int.tryParse(_clean(raw));
  return switch (value) {
    0 => (rating: Rating.s, mark: null),
    1 => (rating: Rating.q, mark: 'questionable'),
    2 => (rating: Rating.e, mark: 'explicit'),
    3 => (rating: Rating.e, mark: 'shock'),
    _ when map['adult'] == true => (rating: Rating.e, mark: 'explicit'),
    // Textual rating fallback for older payload shapes.
    _ when _clean(raw).toLowerCase().contains('explicit') => (
      rating: Rating.e,
      mark: 'explicit',
    ),
    _ when _clean(raw).toLowerCase().contains('shock') => (
      rating: Rating.e,
      mark: 'shock',
    ),
    _ when _clean(raw).toLowerCase().contains('questionable') => (
      rating: Rating.q,
      mark: 'questionable',
    ),
    _ => (rating: Rating.q, mark: null),
  };
}

/// YCH.Commishes detail JSON (`/auction/show/<code>/.json`,
/// HAR 2026-12-10): username, rating/adult and media
/// preview/thumb/original in one payload, where the HTML
/// detail only proved a numeric artist and placeholder-
/// prone full image. Returns null on any other shape so
/// the HTML detail stays the fallback.
Post? ychCommishesDetailFromPayload(
  CustomHostSource source,
  String body, {
  required String url,
  Post? listPost,
}) {
  Object? decoded;
  try {
    decoded = jsonDecode(body.trim());
  } on Object {
    return null;
  }
  if (decoded is! Map) return null;
  final Map<String, dynamic> root = decoded.cast<String, dynamic>();
  final Object? payloadRaw = root['payload'];
  if (payloadRaw is! Map) return null;
  final Map<String, dynamic> map = payloadRaw.cast<String, dynamic>();
  final Object? mediaRaw = map['media'];
  final Map<String, dynamic> media = mediaRaw is Map
      ? mediaRaw.cast<String, dynamic>()
      : const {};
  final String? file = _absolutize(
    _stringField(media, const ['preview', 'original', 'thumb']),
    url,
  );
  if (file == null || _isChromeImage(file)) return null;
  final String? listThumb = (listPost?.preview ?? '').contains('/image/thumb/')
      ? listPost!.preview
      : null;
  final String preview =
      listThumb ??
      _absolutize(_stringField(media, const ['thumb']), url) ??
      file;
  String? artist = _stringField(map, const ['username', 'userName']);
  if (artist != null && RegExp(r'^\d+$').hasMatch(artist)) artist = null;
  artist ??= listPost?.uploaderName;
  final ({Rating rating, String? mark}) commishesRating = _commishesRating(map);
  final String title = _stringField(map, const ['title']) ?? '';
  final String subtitle = _stringField(map, const ['subtitle']) ?? '';
  final String description = _stringField(map, const ['description']) ?? '';
  return _post(
    source: source,
    url: url,
    file: file,
    preview: preview,
    tags: _tagMap({
      'general': [
        ...?listPost?.tags['general'],
        if (commishesRating.mark != null) commishesRating.mark!,
      ],
      if (artist != null) 'artist': [artist],
    }),
    uploaderName: artist,
    // 1ms = completed detail, unknown date (not a partial).
    createdAt: DateTime.fromMillisecondsSinceEpoch(1, isUtc: true),
    rating: _maxRating(commishesRating.rating, listPost?.rating ?? Rating.s),
    description: _description(
      title: title,
      body: [subtitle, description].where((s) => s.isNotEmpty).join('\n'),
    ),
    width: listPost?.width ?? 640,
    height: listPost?.height ?? 640,
  );
}

/// YCH.Commishes category cursor payload. Empty payload is
/// the end. Accepts JSON lists/objects and HTML fragments.
({List<Post> posts, int? lastNumericId}) ychCommishesCategoryFromPayload(
  CustomHostSource source,
  String body, {
  required String pageUrl,
}) {
  final String text = body.trim();
  if (text.isEmpty || text == '[]' || text == '{}' || text == 'null') {
    return (posts: const [], lastNumericId: null);
  }
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on Object {
    decoded = null;
  }
  if (decoded == null) {
    final List<Post> posts = customHostListPageFromHtml(
      source,
      text,
      pageUrl: pageUrl,
    );
    return (posts: posts, lastNumericId: commishesLastNumericId(posts));
  }
  if (decoded is String) {
    if (decoded.trim().isEmpty) return (posts: const [], lastNumericId: null);
    final List<Post> posts = customHostListPageFromHtml(
      source,
      decoded,
      pageUrl: pageUrl,
    );
    return (posts: posts, lastNumericId: commishesLastNumericId(posts));
  }
  final List<Map<String, dynamic>> maps = [];
  void collect(Object? value, int depth) {
    if (depth > 10) return;
    if (value is Map) {
      final Map<String, dynamic> map = value.cast<String, dynamic>();
      maps.add(map);
      for (final Object? child in map.values) {
        collect(child, depth + 1);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        collect(child, depth + 1);
      }
    }
  }

  collect(decoded, 0);
  final Map<String, Post> byUrl = {};
  int? lastId;
  for (final Map<String, dynamic> map in maps) {
    final String idText = _clean(map['id'] ?? map['auctionId'] ?? map['ID']);
    final int? numericId = int.tryParse(idText);
    String? detail = _absolutize(
      _stringField(map, const ['url', 'link', 'href', 'permalink']),
      pageUrl,
    );
    final String? slug = _stringField(map, const ['slug', 'code', 'hash']);
    if (detail == null && slug != null) {
      detail = '${source.baseUrl}/auction/show/$slug/';
    }
    if (detail == null && numericId != null) {
      detail = '${source.baseUrl}/auction/show/$numericId/';
    }
    if (detail == null) continue;
    final CustomHostLink? link = parseCustomHostLink(detail);
    if (link == null || link.kind != 'post') continue;
    String? image = _absolutize(
      _stringField(map, const [
        'altThumb',
        'image',
        'thumbnail',
        'thumbnailUrl',
        'thumb',
        'preview',
        'cover',
      ]),
      pageUrl,
    );
    if (image == null && numericId != null) {
      image = '${source.baseUrl}/image/thumb/$numericId/';
    }
    if (image == null || _isChromeImage(image)) continue;
    // HAR 2026-12-10: category items carry the numeric user
    // id in `user`/`userId` and the handle in `userName`;
    // reading `user` first made the artist a bare number.
    String? artist = _stringField(map, const [
      'userName',
      'username',
      'artist',
      'author',
    ]);
    if (artist != null && RegExp(r'^\d+$').hasMatch(artist)) artist = null;
    final String title = _stringField(map, const ['title', 'name']) ?? '';
    final ({Rating rating, String? mark}) commishesRating = _commishesRating(
      map,
    );
    final String? categorySlug = RegExp(
      r'/category/([^/.]+)',
    ).firstMatch(Uri.tryParse(pageUrl)?.path ?? '')?.group(1);
    byUrl[link.url] = _post(
      source: source,
      url: link.url,
      file: image,
      preview: image,
      tags: _tagMap({
        'general': [
          ..._stringListField(map, const ['tags', 'categories']),
          if (categorySlug != null) categorySlug,
          if (commishesRating.mark != null) commishesRating.mark!,
        ],
        if (artist != null) 'artist': [artist],
      }),
      uploaderName: artist,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      rating: commishesRating.rating,
      description: _description(
        title: title,
        body: _stringField(map, const ['subtitle']) ?? '',
      ),
    );
    if (numericId != null) lastId = numericId;
  }
  final List<Post> posts = byUrl.values.toList();
  return (posts: posts, lastNumericId: lastId ?? commishesLastNumericId(posts));
}

int? commishesLastNumericId(List<Post> posts) {
  int? last;
  for (final Post post in posts) {
    for (final String value in [post.sources.first, post.file ?? '']) {
      for (final RegExpMatch match in RegExp(
        r'/(\d{3,})(?:/|$)',
      ).allMatches(value)) {
        last = int.tryParse(match.group(1)!);
      }
    }
  }
  return last;
}

/// One sequential, human-paced page read. Only the source's
/// own host (plus YCH.Commishes' portfolio subdomain, without
/// cookies) may be read; stored cookies are sent only to the
/// source's own host and never appear in errors or logs.
Future<String> customHostHtmlGet(
  Dio dio,
  CustomHostSource source,
  String url, {
  Map<String, String>? identityHeaders,
  Map<String, String>? authHeaders,
  CancelToken? cancelToken,
  Future<void> Function(Duration)? delay,
}) {
  final Uri? uri = Uri.tryParse(url);
  final String host = uri?.host.toLowerCase() ?? '';
  final bool allowed =
      uri != null &&
      (customHostCookieAllowed(source, uri) ||
          (source.id == CustomHostSourceId.ychCommishes &&
              host == 'portfolio.commishes.com'));
  if (!allowed) {
    throw CustomHostException(
      '${source.name} reads stay on ${source.host}; that link '
      'points elsewhere and was not fetched.',
    );
  }
  final Future<String> run = _customHostQueue.then((_) async {
    final DateTime now = DateTime.now();
    final DateTime? last = _customHostLastRequestAt;
    if (last != null) {
      final Duration wait = customHostRequestPace - now.difference(last);
      if (wait > Duration.zero) {
        await (delay ?? Future<void>.delayed)(wait);
      }
    }
    _customHostLastRequestAt = DateTime.now();

    String? cookie;
    String? userAgent;
    if (identityHeaders != null) {
      for (final MapEntry<String, String> entry in identityHeaders.entries) {
        if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
      }
      userAgent = philomenaBrowserUserAgent(identityHeaders);
    }
    final bool sendCookie =
        cookie != null &&
        cookie.isNotEmpty &&
        customHostCookieAllowed(source, uri);
    // Image requests for this source's own host carry the
    // same session (YCH.Commishes placeholders otherwise);
    // registered per exact host, never sent elsewhere.
    if (sendCookie) {
      registerMediaSessionHeaders(
        source.host,
        cookie: cookie,
        userAgent: userAgent,
      );
    }
    final Response response;
    try {
      response = await dio.get(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (status) => status != null && status < 500,
          headers: {
            'Accept': 'text/html,application/xhtml+xml',
            // §660: guest HTML reads present a browser UA
            // matching this platform; the app agent walls
            // public pages (Sheezy guest, Okami 2026-12-17)
            // that answer fine in a desktop browser.
            HttpHeaders.userAgentHeader:
                (userAgent != null && userAgent.isNotEmpty)
                ? userAgent
                : browserUserAgentForPlatform,
            // Explicitly override any inherited base header:
            // the session only ever goes to its own host.
            HttpHeaders.cookieHeader: sendCookie ? cookie : '',
            HttpHeaders.authorizationHeader: '',
            // §354 spec auth (api-key/PAT/OAuth/web cookie),
            // already scoped to this exact host by caller.
            ...?authHeaders,
          },
        ),
      );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status != null) throw _customHostStatusError(source, status);
      throw CustomHostException(
        'Could not reach ${source.name}. Check your connection '
        'and try again.',
      );
    }
    final int status = response.statusCode ?? 200;
    if (status >= 400) throw _customHostStatusError(source, status);
    final Object? data = response.data;
    if (data is String && data.isNotEmpty) {
      // §660: a login wall served as 200 HTML is not an
      // empty gallery. Sheezy public artworks are indexed
      // guest-readable, so this only fires when the site
      // actually gates this page behind sign-in.
      final String lower = data.toLowerCase();
      if ((lower.contains('sign in to ${source.name.toLowerCase()}') ||
              lower.contains('/login?return=')) &&
          !lower.contains('/gallery/')) {
        throw CustomHostException(
          '${source.name} asked for sign-in for this page. '
          'Connect the website session from Edit account, '
          'or browse its public pages as guest.',
        );
      }
      return data;
    }
    throw CustomHostException(
      '${source.name} answered with a page the app could not '
      'read. Try again later.',
    );
  });
  _customHostQueue = run.then<void>((_) {}, onError: (Object _) {});
  return run;
}

/// §195: read one Custom Host post from its link as a guest
/// (no identity attached — the link's source may differ from
/// the active one), through the same detail parsers Gallery
/// uses. Null when the link is not a Custom Host post or the
/// page carries no readable media; a website session is never
/// borrowed here, so session-only posts fail honestly and the
/// caller keeps the link itself.
Future<Post?> fetchCustomHostPostByLink(Dio dio, String link) async {
  final CustomHostLink? parsed = parseCustomHostLink(link);
  if (parsed == null || parsed.kind != 'post') return null;
  final CustomHostSource source = parsed.source;
  final String url = parsed.url;
  Post? post;
  if (source.id == CustomHostSourceId.userJson) {
    final List<Post> all = await fetchJsonGalleryPosts(dio, source);
    for (final Post candidate in all) {
      if (candidate.sources.first == url) return candidate;
    }
    return null;
  }
  if (source.id == CustomHostSourceId.ychCommishes) {
    final RegExpMatch? code = RegExp(
      r'/auction/show/([^/]+)/',
    ).firstMatch(Uri.tryParse(url)?.path ?? '');
    if (code != null) {
      try {
        final String body = await customHostHtmlGet(
          dio,
          source,
          '${source.baseUrl}/auction/show/${code.group(1)}/.json'
          '?time=${DateTime.now().millisecondsSinceEpoch}',
        );
        post = ychCommishesDetailFromPayload(source, body, url: url);
      } on Object {
        post = null;
      }
    }
  }
  if (post == null) {
    final String html = await customHostHtmlGet(dio, source, url);
    post = customHostPostFromDetailHtml(source, html, url: url);
  }
  return post;
}

/// §277: child posts synthesized from a JSON item's
/// `images` list. They are not listing posts (the grid
/// shows the root once), so they live in this registry for
/// detail, Children and the pool reader.
final Map<int, Post> _jsonGalleryChildPosts = {};
final Map<int, List<Post>> _jsonGalleryChildrenByRoot = {};

Post? jsonGalleryChildPost(int id) => _jsonGalleryChildPosts[id];

/// §278: stable JSON item id per synthesized post id, so
/// a like write can address the site's own id.
final Map<int, String> _jsonGalleryItemIds = {};

String? jsonGalleryItemIdForPost(int postId) => _jsonGalleryItemIds[postId];

List<Post> jsonGalleryChildrenOf(int rootId) =>
    _jsonGalleryChildrenByRoot[rootId] ?? const [];

/// §261: posts of one user-declared JSON gallery section.
/// The JSON is the listing and the detail at once (title,
/// media, description, tags), so no detail page is fetched.
List<Post> jsonGalleryPosts(
  CustomHostSource source,
  JsonGallerySpec spec,
  JsonGallerySection section,
  String body,
) {
  // §270: profile images ride the author-avatar registry
  // (the Post model carries none): per-item artist objects,
  // the spec's declared gallery-artist image, and the JSON
  // root owner line/avatar when the file declares them.
  registerAuthorAvatar(
    host: source.host,
    username: spec.profileArtist,
    // §353: a relative spec image resolves against the
    // section JSON, like item/root avatars already do.
    avatarUrl: spec.artistAvatar.isEmpty
        ? null
        : Uri.parse(section.jsonUrl).resolve(spec.artistAvatar).toString(),
  );
  try {
    final meta = jsonGalleryRootMeta(
      jsonDecode(body),
      base: Uri.parse(section.jsonUrl),
    );
    registerAuthorAvatar(
      host: source.host,
      username: meta.ownerArtist.isNotEmpty
          ? meta.ownerArtist
          : spec.profileArtist,
      avatarUrl: meta.artistAvatar,
    );
  } on Object {
    // readJsonGallerySection reports a broken body itself.
  }
  final List<Post> posts = [];
  for (final JsonGalleryItem item in readJsonGallerySection(
    spec,
    section,
    body,
  )) {
    final String? file = item.image ?? item.thumbnail;
    if (file == null) continue;
    // §275: the JSON category is its own Category group
    // (tappable as category:3d_render, the site's
    // ?filter=3D+Render), never buried in General; the
    // techniques list gets its own Technique group too.
    final List<String> categories = [
      for (final String c in item.categories) customHostNormalizeTag(c),
    ].where((tag) => tag.isNotEmpty).toSet().toList();
    final List<String> techniques = [
      for (final String t in item.techniques) customHostNormalizeTag(t),
    ].where((tag) => tag.isNotEmpty).toSet().toList();
    final List<String> general =
        [
              for (final String tag in item.tags) customHostNormalizeTag(tag),
              if (section.label.isNotEmpty)
                customHostNormalizeTag(section.label),
              if (item.year.isNotEmpty) item.year,
            ]
            .where(
              (tag) =>
                  tag.isNotEmpty &&
                  !categories.contains(tag) &&
                  !techniques.contains(tag),
            )
            .toSet()
            .toList();
    final int year = int.tryParse(item.year) ?? 0;
    // §269: the item's own artist(s) win; a personal page
    // omits them and the spec-wide artist applies instead.
    final List<String> artists = item.artists.isNotEmpty
        ? item.artists
        : [if (spec.artist.isNotEmpty) spec.artist];
    for (final JsonGalleryArtist profile in item.artistProfiles) {
      registerAuthorAvatar(
        host: source.host,
        username: profile.name,
        avatarUrl: profile.avatar,
      );
    }
    // §277: additional JSON images are child posts and
    // the item's pool (Sketch Practices 2023: five
    // sketches, four in `images`), like a multi-image
    // Pixiv/BOOTH work — never only "N more image(s)".
    final int rootId = registerCustomHostPostUrl(source, item.detailUrl);
    _jsonGalleryItemIds[rootId] = item.id;
    final List<int> childIds = [
      for (int i = 0; i < item.extraImages.length; i++)
        registerCustomHostPostUrl(
          source,
          '${item.detailUrl}#fluffyhoof-image-${i + 2}',
        ),
    ];
    final Rating rating = switch (item.rating) {
      's' => Rating.s,
      'e' => Rating.e,
      _ => Rating.q,
    };
    final DateTime createdAt = year > 0
        ? DateTime.utc(year)
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final Map<String, List<String>> postTags = {
      'general': general,
      if (categories.isNotEmpty) 'category': categories,
      if (techniques.isNotEmpty) 'technique': techniques,
      if (artists.isNotEmpty)
        'artist': [
          for (final String artist in artists) customHostNormalizeTag(artist),
        ],
    };
    final List<Post> children = [
      for (int i = 0; i < item.extraImages.length; i++)
        _post(
          source: source,
          url: item.detailUrl,
          idOverride: childIds[i],
          file: item.extraImages[i].src,
          sample: item.extraImages[i].thumbnail ?? item.extraImages[i].src,
          preview: item.extraImages[i].thumbnail ?? item.extraImages[i].src,
          tags: postTags,
          uploaderName: artists.isEmpty ? null : artists.first,
          createdAt: createdAt,
          rating: rating,
          pools: [rootId],
          relationships: Relationships(
            parentId: rootId,
            hasChildren: i + 1 < childIds.length,
            hasActiveChildren: i + 1 < childIds.length ? true : null,
            // Chain to the next page so the shared pool
            // reader walks every image in order.
            children: i + 1 < childIds.length ? [childIds[i + 1]] : const [],
          ),
          description: [
            '${item.title} (${i + 2}/${childIds.length + 1})',
            if (item.extraImages[i].alt.isNotEmpty) item.extraImages[i].alt,
            if (item.description.isNotEmpty) item.description,
          ].join('\n\n'),
        ),
    ];
    for (final Post child in children) {
      _jsonGalleryChildPosts[child.id] = child;
    }
    if (children.isNotEmpty) {
      _jsonGalleryChildrenByRoot[rootId] = children;
    }
    posts.add(
      _post(
        source: source,
        url: item.detailUrl,
        idOverride: rootId,
        file: file,
        // §268: the grid loads sample, so sample is the
        // JSON thumbnail — never the full image. Detail
        // upgrades to file (postDetailImageSize), with
        // this thumbnail bridging while it loads.
        sample: item.thumbnail ?? file,
        preview: item.thumbnail ?? file,
        tags: postTags,
        uploaderName: artists.isEmpty ? null : artists.first,
        createdAt: createdAt,
        rating: rating,
        score: item.likes,
        favCount: item.likes,
        isFavorited: item.liked,
        pools: children.isEmpty ? const [] : [rootId],
        relationships: Relationships(
          parentId: null,
          hasChildren: children.isNotEmpty,
          hasActiveChildren: children.isNotEmpty ? true : null,
          children: childIds,
        ),
        description: [
          item.title,
          if (item.alt.isNotEmpty && item.alt != item.description) item.alt,
          if (item.description.isNotEmpty) item.description,
        ].join('\n\n'),
      ),
    );
  }
  return posts;
}

/// §261: every section of a user JSON gallery, read
/// sequentially through the paced Custom Host getter.
/// §354: the spec's configured auth (web cookie / API
/// key / PAT / OAuth) rides along only to the declared
/// host, so personalized JSON (liked/following) works;
/// guest specs send nothing.
Future<List<Post>> fetchJsonGalleryPosts(
  Dio dio,
  CustomHostSource source, {
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  await JsonGallerySpecs.instance.load();
  await loadAuthorAvatarOverrides();
  final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(source.host);
  if (spec == null) {
    throw CustomHostException(
      'No JSON gallery spec is saved for ${source.host}. '
      'Build one in Settings > Dev Tools first.',
    );
  }
  final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, identityHeaders);
  final List<Post> posts = [];
  final Set<String> seen = {};
  for (final JsonGallerySection section in spec.sections) {
    final String body = await customHostHtmlGet(
      dio,
      source,
      auth.applyToUrl(section.jsonUrl),
      identityHeaders: identityHeaders,
      authHeaders: auth.headers,
      cancelToken: cancelToken,
    );
    for (final Post post in jsonGalleryPosts(source, spec, section, body)) {
      if (seen.add(post.sources.first)) posts.add(post);
    }
  }
  return posts;
}

/// §354: one configured account endpoint that returns
/// gallery items (favourites / post updates), same JSON
/// shape as the sections. Requires the configured
/// credential; without it the error says exactly what to
/// connect in Edit account — never fake data.
Future<List<Post>> fetchJsonGalleryEndpointPosts(
  Dio dio,
  CustomHostSource source, {
  required String template,
  required String username,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  await JsonGallerySpecs.instance.load();
  await loadAuthorAvatarOverrides();
  final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(source.host);
  if (spec == null || template.trim().isEmpty) {
    throw CustomHostException(
      '${source.name} declares no such endpoint in its '
      'Dev Tools spec.',
    );
  }
  final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, identityHeaders);
  if (!auth.signedIn) {
    throw CustomHostException(
      '${source.name} needs your ${auth.missing} first: '
      'open Edit account and connect it, then retry.',
    );
  }
  final String url = auth.applyToUrl(
    template
        .replaceAll('{username}', Uri.encodeComponent(username))
        .replaceAll('{page}', '1'),
  );
  final String body = await customHostHtmlGet(
    dio,
    source,
    url,
    identityHeaders: identityHeaders,
    authHeaders: auth.headers,
    cancelToken: cancelToken,
  );
  final JsonGallerySection section = JsonGallerySection(
    label: '',
    jsonUrl: url,
    detailTemplate: spec.sections.first.detailTemplate,
  );
  return jsonGalleryPosts(source, spec, section, body);
}

/// §354: followed artists from the configured follows
/// endpoint (avatar + name), signed-in only.
Future<List<JsonGalleryArtist>> fetchJsonGalleryFollows(
  Dio dio,
  CustomHostSource source, {
  required String username,
  Map<String, String>? identityHeaders,
  CancelToken? cancelToken,
}) async {
  await JsonGallerySpecs.instance.load();
  final JsonGallerySpec? spec = JsonGallerySpecs.instance.forHost(source.host);
  if (spec == null || !spec.hasFollows) {
    throw CustomHostException(
      '${source.name} declares no follows endpoint in its '
      'Dev Tools spec.',
    );
  }
  final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, identityHeaders);
  if (!auth.signedIn) {
    throw CustomHostException(
      '${source.name} needs your ${auth.missing} first: '
      'open Edit account and connect it, then retry.',
    );
  }
  final String url = auth.applyToUrl(
    spec.followsUrlTemplate
        .replaceAll('{username}', Uri.encodeComponent(username))
        .replaceAll('{page}', '1'),
  );
  final String body = await customHostHtmlGet(
    dio,
    source,
    url,
    identityHeaders: identityHeaders,
    authHeaders: auth.headers,
    cancelToken: cancelToken,
  );
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object {
    throw CustomHostException(
      '${source.name} follows endpoint did not answer JSON.',
    );
  }
  return jsonGalleryFollowsOf(decoded, base: Uri.parse(url));
}
