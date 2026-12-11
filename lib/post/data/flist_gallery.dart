/// F-List Gallery (experimental image search) support.
///
/// HAR 2026-12-10 (flist-gallery-stolas_5_nzxk.har):
/// experimental/search.php sets searchmode="images"; its JS
/// POSTs the character search to json/searchCharacters2.json
/// (10 characters per page, offset paging) and then GETs
/// json/getCharacterImages.json?ids[]=<character id>... for
/// every image of those characters. Each image carries
/// image_id, extension, width, height, the character `name`
/// and a description; thumbs are
/// static.f-list.net/images/charthumb/<id>.<ext> and full
/// images static.f-list.net/images/charimage/<id>.<ext>.
/// F-List is an adult directory, so every post is Rating.e
/// and hides with the global NSFW switch off.
library;

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// Translates the Gallery tag box to an F-List character
/// search query, or null when the query asks for a non-image
/// type (F-List Gallery is images only).
///
/// - `artist:<name>` / `user:<name>` / `character:<name>`
///   (underscores become spaces) searches that character name.
/// - `kink:<words>` / `custom_fetish:<words>` builds the
///   site's kink field `(custom_fetish: (<words>))` (HAR
///   flist-gallery-kink 2026-12-10).
/// - `gender:<words>` and `sexuality:<words>` /
///   `orientation:<words>` build the profile infotag fields
///   `(gender: (<words>))` / `(orientation: (<words>))`, the
///   same field shape as name/custom_fetish.
/// - Advanced syntax (field colon / grouping) passes through
///   unchanged, like Characters search.
/// - Plain words search the Name field, exactly like
///   search.php builds `(name: (<words>))`.
/// - An empty query (Gallery Home) returns '' — the client
///   reads the general image browser
///   (experimental/gallery.php, 50 per page by offset).
String? fListGallerySearchQuery(String tags) {
  final List<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  final List<String> kept = [];
  for (final String token in tokens) {
    final String lower = token.toLowerCase();
    if (lower.startsWith('type:')) {
      final String type = lower.substring(5);
      if (type != 'image' && type != 'all') return null;
      continue;
    }
    if (lower.startsWith('rating:') || lower.startsWith('order:')) continue;
    kept.add(token);
  }
  if (kept.isEmpty) return '';
  final String joined = kept.join(' ');
  final RegExpMatch? artist = RegExp(
    r'^(?:artist|user|character):(.+)$',
    caseSensitive: false,
  ).firstMatch(joined);
  if (artist != null) {
    final String name = artist.group(1)!.replaceAll('_', ' ').trim();
    return '(name: (${_escapeFListName(name)}))';
  }
  final RegExpMatch? profileField = RegExp(
    r'^(gender|sexuality|orientation):\s*\(?(.+?)\)?$',
    caseSensitive: false,
  ).firstMatch(joined);
  if (profileField != null) {
    final String field = profileField.group(1)!.toLowerCase() == 'gender'
        ? 'gender'
        : 'orientation';
    final String words = profileField.group(2)!.replaceAll('_', ' ').trim();
    return '($field: (${_escapeFListName(words)}))';
  }
  final RegExpMatch? kink = RegExp(
    r'^(?:kink|custom_fetish):\s*\(?(.+?)\)?$',
    caseSensitive: false,
  ).firstMatch(joined);
  if (kink != null) {
    final String words = kink.group(1)!.replaceAll('_', ' ').trim();
    return '(custom_fetish: (${_escapeFListName(words)}))';
  }
  if (joined.contains(':') || joined.contains('(')) return joined;
  return '(name: (${_escapeFListName(joined)}))';
}

String _escapeFListName(String name) =>
    name.replaceAllMapped(RegExp(r'[:()]'), (match) => '\\${match.group(0)}');

/// The user named by a Gallery Favorites query (`fav:<user>`),
/// or null for any other query. F-List favorites are bookmarked
/// characters, read from getBookmarks.json with the saved
/// session — never a character-name search for `fav:...`.
String? fListFavoritesUser(String tags) {
  final List<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  for (final String token in tokens) {
    final RegExpMatch? match = RegExp(
      r'^fav:(.+)$',
      caseSensitive: false,
    ).firstMatch(token);
    if (match != null) {
      return match.group(1)!.replaceAll('_', ' ').trim();
    }
  }
  return null;
}

/// Bookmarked character ids from one getBookmarks.json
/// response (same endpoint Characters sources uses; entries
/// carry `character_id`, display `name`, `friendlyname`).
List<String> fListBookmarkCharacterIds(Object? data) {
  if (data is! Map) {
    throw UnsupportedError(
      'F-List bookmarks answered with an unreadable response. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty) {
    throw UnsupportedError(
      'F-List bookmarks need the saved website session. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final List<dynamic> characters =
      data['characters'] as List<dynamic>? ?? const [];
  final List<String> ids = [];
  final Set<String> seen = {};
  for (final dynamic entry in characters) {
    if (entry is! Map) continue;
    final String id = '${entry['character_id'] ?? entry['id'] ?? ''}'.trim();
    if (id.isNotEmpty && seen.add(id)) ids.add(id);
  }
  return ids;
}

/// Character ids from one searchCharacters2.json response.
List<String> fListGalleryCharacterIds(Object? data) {
  if (data is! Map) return const [];
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty) {
    throw UnsupportedError('F-List search failed: $error');
  }
  final List<dynamic> listing = data['listing'] as List<dynamic>? ?? const [];
  return [
    for (final dynamic entry in listing)
      if (entry is Map && '${entry['id'] ?? ''}'.trim().isNotEmpty)
        '${entry['id']}'.trim(),
  ];
}

/// Posts from one getCharacterImages.json response.
List<Post> fListGalleryPostsFromImages(Object? data) {
  if (data is! Map) return const [];
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty) {
    throw UnsupportedError('F-List gallery failed: $error');
  }
  final List<dynamic> images = data['images'] as List<dynamic>? ?? const [];
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final dynamic entry in images) {
    if (entry is! Map) continue;
    final int? id = int.tryParse('${entry['image_id'] ?? ''}');
    final String ext = '${entry['extension'] ?? ''}'.trim().toLowerCase();
    final String name = '${entry['name'] ?? ''}'.trim();
    if (id == null || id <= 0 || ext.isEmpty || !seen.add(id)) continue;
    final String file = 'https://static.f-list.net/images/charimage/$id.$ext';
    posts.add(
      Post(
        id: id,
        file: file,
        sample: file,
        preview: 'https://static.f-list.net/images/charthumb/$id.$ext',
        width: int.tryParse('${entry['width'] ?? ''}') ?? 0,
        height: int.tryParse('${entry['height'] ?? ''}') ?? 0,
        ext: ext,
        size: 0,
        variants: null,
        tags: {
          'artist': [customHostNormalizeTag(name)],
          'character': [customHostNormalizeTag(name)],
        },
        uploaderId: 0,
        uploaderName: name.isEmpty ? null : name,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        // F-List characters are NSFW by definition.
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '${entry['description'] ?? ''}'.trim(),
        sources: ['https://www.f-list.net/c/${Uri.encodeComponent(name)}/'],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  return posts;
}

/// Posts from the general image browser
/// (experimental/gallery.php?offset=N, HAR 2026-12-10):
/// 50 charthumb images per page, each linking to its
/// character profile. Dimensions are not served here.
List<Post> fListGalleryPostsFromBrowseHtml(String html) {
  final Document doc = parse(html);
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element img in doc.querySelectorAll('img.ThumbnailImage')) {
    final String src = img.attributes['src'] ?? '';
    final RegExpMatch? match = RegExp(
      r'charthumb/(\d+)\.([a-z0-9]+)',
      caseSensitive: false,
    ).firstMatch(src);
    if (match == null) continue;
    final int id = int.parse(match.group(1)!);
    if (!seen.add(id)) continue;
    final String ext = match.group(2)!.toLowerCase();
    Element? anchor = img.parent;
    while (anchor != null && anchor.localName != 'a') {
      anchor = anchor.parent;
    }
    final String href = anchor?.attributes['href'] ?? '';
    final RegExpMatch? profile = RegExp(
      r'/c/([^/]+)/?$',
    ).firstMatch(Uri.tryParse(href)?.path ?? '');
    final String name = profile == null
        ? ''
        : Uri.decodeComponent(profile.group(1)!);
    final String file = 'https://static.f-list.net/images/charimage/$id.$ext';
    posts.add(
      Post(
        id: id,
        file: file,
        sample: file,
        preview: 'https://static.f-list.net/images/charthumb/$id.$ext',
        width: 0,
        height: 0,
        ext: ext,
        size: 0,
        variants: null,
        tags: {
          'artist': [customHostNormalizeTag(name)],
          'character': [customHostNormalizeTag(name)],
        },
        uploaderId: 0,
        uploaderName: name.isEmpty ? null : name,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '',
        sources: ['https://www.f-list.net/c/${Uri.encodeComponent(name)}/'],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  return posts;
}
