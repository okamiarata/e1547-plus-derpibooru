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

import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// Exact XHR shape served in HARs flist-bookmarks-list /
/// flist-bookmark-character (2026-12-11): every F-List JSON
/// call (getBookmarks, userTrack) is a jQuery XHR.
const Map<String, String> fListJsonXhrHeaders = {
  'X-Requested-With': 'XMLHttpRequest',
  'Accept': 'application/json, text/javascript, */*; q=0.01',
};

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

/// Decodes an F-List JSON answer that Dio handed over as
/// text (the endpoints sometimes answer JSON under a
/// text/html content type, which Dio does not decode).
/// The warning/login page and any other non-JSON text
/// decode to null so callers can fail honestly instead of
/// crashing on a cast (phone 2026-12-11: Favorites showed
/// only the generic "Failed to load posts").
Object? fListDecodeJson(Object? data) {
  if (data is! String) return data;
  try {
    return jsonDecode(data);
  } on FormatException {
    return null;
  }
}

/// Bookmarks paging (HARs flist-bookmarks1/2): the site
/// only ever asks getBookmarks.json for amount=20 (profile
/// widget) or amount=50 (bookmarks.php); Gallery pages are
/// 10 characters, so one amount=50 answer serves five
/// Gallery pages. Returns the request offset for [page]
/// (1-based) and the 10-id chunk to take from that answer.
({int offset, int amount, int skip, int take}) fListBookmarksPage(int page) {
  final int index = page < 1 ? 0 : page - 1;
  return (
    offset: (index ~/ 5) * 50,
    amount: 50,
    skip: (index % 5) * 10,
    take: 10,
  );
}

/// getCharacterImages.json URL exactly as the site builds
/// it (HAR: ids%5B%5D=<id> repeated).
String fListCharacterImagesUrl(List<String> ids) =>
    'https://www.f-list.net/json/getCharacterImages.json?'
    '${ids.map((id) => 'ids%5B%5D=${Uri.encodeQueryComponent(id)}').join('&')}';

/// Bookmarked character ids from one getBookmarks.json
/// response (same endpoint Characters sources uses; entries
/// carry `character_id`, display `name`, `friendlyname`).
List<String> fListBookmarkCharacterIds(Object? rawData) {
  final Object? data = fListDecodeJson(rawData);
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
  final Object? rawCharacters = data['characters'];
  final List<dynamic> characters = rawCharacters is List
      ? rawCharacters
      : const [];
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
List<String> fListGalleryCharacterIds(Object? rawData) {
  final Object? data = fListDecodeJson(rawData);
  if (data is! Map) return const [];
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty) {
    throw UnsupportedError('F-List search failed: $error');
  }
  final Object? rawListing = data['listing'];
  final List<dynamic> listing = rawListing is List ? rawListing : const [];
  return [
    for (final dynamic entry in listing)
      if (entry is Map && '${entry['id'] ?? ''}'.trim().isNotEmpty)
        '${entry['id']}'.trim(),
  ];
}

/// Posts from one getCharacterImages.json response.
List<Post> fListGalleryPostsFromImages(Object? rawData) {
  final Object? data = fListDecodeJson(rawData);
  if (data is! Map) {
    throw UnsupportedError(
      'F-List gallery answered with an unreadable response. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty) {
    throw UnsupportedError('F-List gallery failed: $error');
  }
  final Object? rawImages = data['images'];
  final List<dynamic> images = rawImages is List ? rawImages : const [];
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

/// Bookmark action served on an F-List profile page: the
/// action menu serves `#Character_PageAdd` as `bookmarkadd`
/// or `bookmarkdel`, with `FList.Character_track('<id>')`
/// as its click handler, plus the page CSRF token (HAR
/// character-open / flist-bookmarks2, 2026-12-10). The
/// existing like (heart) is the bookmark toggle in Gallery
/// (Okami, 2026-12-11: no separate Bookmark button).
({String? characterId, bool? isBookmarked, String? csrf})
fListBookmarkActionFromProfileHtml(String html) {
  final Document doc = parse(html);
  final Element? action = doc.querySelector('#Character_PageAdd');
  final String onclick = action?.attributes['onclick'] ?? '';
  final String? id = RegExp(
    r'Character_track\(.(\d+).\)',
  ).firstMatch(onclick)?.group(1);
  final Set<String> classes = action?.classes ?? const {};
  final String? csrf = doc
      .querySelector('meta[name="csrf-token"]')
      ?.attributes['content']
      ?.trim();
  return (
    characterId: id,
    isBookmarked: classes.contains('bookmarkdel')
        ? true
        : classes.contains('bookmarkadd')
        ? false
        : null,
    csrf: csrf == null || csrf.isEmpty ? null : csrf,
  );
}

/// Whether an F-List profile page proves the character
/// exists (not the warning/login page, not a missing
/// character), with the served display name when present.
/// F-List users are characters: /c/<name> is the profile
/// route (HAR flist-open-user); there is no /users/<id>.json
/// (phone 2026-12-11: own user okamiarata 404'd there).
({bool exists, String name}) fListUserFromProfileHtml(
  String html, {
  required String name,
}) {
  final String lower = html.toLowerCase();
  if (lower.contains('f-list - warning') ||
      lower.contains('type="password"') ||
      lower.contains('character not found') ||
      lower.contains('does not exist')) {
    return (exists: false, name: name);
  }
  final Document doc = parse(html);
  final String title = doc.querySelector('title')?.text.trim() ?? '';
  final bool exists =
      doc.querySelector('#Character_PageAdd') != null ||
      title.toLowerCase().contains(name.toLowerCase());
  return (exists: exists, name: name);
}

/// F-List avatar for a character name (bookmarks.php serves
/// images/avatar/<name lowercased>.png).
String fListAvatarUrl(String name) =>
    'https://static.f-list.net/images/avatar/'
    '${Uri.encodeComponent(name.trim().toLowerCase())}.png';
