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

/// §1373 (Okami 2027-01-01 10:45 CST, Android): a page
/// of character profiles verified 6-at-a-time, and every
/// queued profile behind them, met /c/<name>/ 429s in a
/// burst — failures were not cached, so the next surface
/// re-asked the whole queue and prolonged the limit.
/// One shared gate: any 429 arms a backoff (Retry-After
/// honored, clamped 30 s–10 min, default 5 min) during
/// which no profile read starts; cached profiles keep
/// serving and the session is never touched.
class FListProfileGate {
  FListProfileGate({this.rateLimitBackoff = const Duration(minutes: 5)});

  final Duration rateLimitBackoff;
  DateTime? _rateLimitedUntil;

  bool get rateLimited => isRateLimited();

  bool isRateLimited({DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    return _rateLimitedUntil != null && at.isBefore(_rateLimitedUntil!);
  }

  /// Arms the backoff; returns true when newly armed.
  bool noteRateLimited({Duration? retryAfter, DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    final bool was = isRateLimited(now: at);
    Duration wait = retryAfter ?? rateLimitBackoff;
    if (wait < const Duration(seconds: 30)) {
      wait = const Duration(seconds: 30);
    }
    if (wait > const Duration(minutes: 10)) {
      wait = const Duration(minutes: 10);
    }
    final DateTime until = at.add(wait);
    if (_rateLimitedUntil == null || until.isAfter(_rateLimitedUntil!)) {
      _rateLimitedUntil = until;
    }
    return !was;
  }
}

/// §1373 one gate for every F-List surface/client.
final FListProfileGate fListProfileGate = FListProfileGate();

/// §1373 `Retry-After` delta-seconds, or null.
Duration? fListRetryAfter(String? value) {
  final int? seconds = int.tryParse((value ?? '').trim());
  return seconds == null || seconds < 0 ? null : Duration(seconds: seconds);
}

/// Translates the Gallery tag box to an F-List character
/// search query, or null when the query asks for a non-image
/// type (F-List Gallery is images only).
///
/// - `artist:<name>` / `user:<name>` / `uploader:<name>` /
///   `character:<name>`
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
    r'^(?:artist|user|uploader|character):(.+)$',
    caseSensitive: false,
  ).firstMatch(joined);
  if (artist != null) {
    final String name = fListNormalizeSearchWords(artist.group(1)!);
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
    final String words = fListNormalizeSearchWords(profileField.group(2)!);
    return '($field: (${_escapeFListName(words)}))';
  }
  final RegExpMatch? kink = RegExp(
    r'^(?:kink|custom[ _]fetish):\s*\"?\(?(.+?)\)?\"?$',
    caseSensitive: false,
  ).firstMatch(joined);
  if (kink != null) {
    final String words = fListNormalizeSearchWords(kink.group(1)!);
    return '(custom_fetish: (${_escapeFListName(words)}))';
  }
  if (joined.contains(':') || joined.contains('(')) return joined;
  return '(name: (${_escapeFListName(joined)}))';
}

String _escapeFListName(String name) =>
    name.replaceAllMapped(RegExp(r'[:()]'), (match) => '\\${match.group(0)}');

/// Kink/name words as the site stores them (§133): a kink
/// chip from a character profile can arrive quoted with a
/// sentence period — `custom fetish:"(Canon characters.)"`
/// — and searching that verbatim answered the site's
/// "No results found. Roll again." Strip surrounding
/// quotes/parens and the trailing period, collapse spaces.
String fListNormalizeSearchWords(String words) {
  String out = words.replaceAll('_', ' ').trim();
  while (out.startsWith('"') || out.startsWith("'")) {
    out = out.substring(1).trim();
  }
  while (out.endsWith('"') || out.endsWith("'")) {
    out = out.substring(0, out.length - 1).trim();
  }
  if (out.startsWith('(') && out.endsWith(')')) {
    out = out.substring(1, out.length - 1).trim();
  }
  out = out.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (out.endsWith('.')) out = out.substring(0, out.length - 1).trim();
  return out;
}

/// The site's empty-search answer rides in the `error`
/// field ("No results found. Roll again.", phone
/// 2026-12-12): that is an honest empty, not a failure.
bool fListIsNoResultsError(String error) =>
    error.toLowerCase().contains('no results');

/// Canonical local Block tag for an F-List kink search tag,
/// or null for anything else: `custom_fetish:(Underage,
/// Characters)` / `kink:underage_characters` both become
/// the normalized `underage_characters` the detail chips
/// and enriched list posts carry. The raw search form has
/// a space and comma inside parentheses, which a denylist
/// line used to split into two half-tags that never
/// matched, so Block did nothing (Okami 2026-12-12). The
/// block stays in the app's local denylist, never on the
/// F-List account.
String? fListCanonicalBlockTag(String tag) {
  final RegExpMatch? match = RegExp(
    r'^(?:kink|custom[ _]fetish):\s*\"?\(?(.+?)\)?\"?$',
    caseSensitive: false,
  ).firstMatch(tag.trim());
  if (match == null) return null;
  final String normalized = customHostNormalizeTag(match.group(1)!);
  return normalized.isEmpty ? null : normalized;
}

/// One parse of a character profile page (§104): every
/// kink, the accepted (Fave/Yes/Maybe) kinks, apparent
/// age, gender, sexuality and the overview description.
/// List enrichment used to parse the same large profile
/// HTML three times per character (signals + detail +
/// kink list), which on a 50-bookmark Favorites page was
/// 150 parses before the first tile could paint.
({
  List<String> kinkTags,
  List<String> acceptedKinkTags,
  String apparentAge,
  String gender,
  String sexuality,
  String description,
})
fListProfileEnrichmentFromHtml(String html) {
  final Document doc = parse(html);
  final List<String> kinkTags = [];
  final List<String> acceptedKinkTags = [];
  for (final String key in const ['Fave', 'Yes', 'Maybe', 'No']) {
    final Element? cell = doc.querySelector('#Character_Fetishlist$key');
    if (cell == null) continue;
    for (final Element item in cell.querySelectorAll('a.Character_Fetish')) {
      final String text = item.text.trim().replaceFirst(RegExp(r'^\*'), '');
      final String tag = customHostNormalizeTag(text);
      if (tag.isEmpty) continue;
      if (!kinkTags.contains(tag)) kinkTags.add(tag);
      // A kink under "No" is a refusal and never counts
      // as sexual content (Okami, 2026-12-12).
      if (key != 'No' && !acceptedKinkTags.contains(tag)) {
        acceptedKinkTags.add(tag);
      }
    }
  }
  // §131: one pass over the info labels. The old
  // per-field scan walked every span.taglabel (and its
  // parent's full text) up to four times per profile.
  final Map<String, String> infoTags = {};
  for (final Element label in doc.querySelectorAll('span.taglabel')) {
    final String name = label.text
        .trim()
        .replaceAll(RegExp(r':\s*$'), '')
        .toLowerCase();
    if (name.isEmpty || infoTags.containsKey(name)) continue;
    final String parentText = label.parent?.text.trim() ?? '';
    final String value = parentText
        .replaceFirst(RegExp(r'^[^:]*:\s*'), '')
        .trim();
    if (value.isNotEmpty) infoTags[name] = value;
  }
  String infoTag(List<String> keys) {
    for (final String key in keys) {
      final String? value = infoTags[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return '';
  }

  final Element? block =
      doc.querySelector('#tabs-1 .FormattedBlock') ??
      doc.querySelector('.FormattedBlock');
  return (
    kinkTags: kinkTags,
    acceptedKinkTags: acceptedKinkTags,
    apparentAge: () {
      final String apparent = infoTag(const ['apparent age']);
      return apparent.isNotEmpty ? apparent : infoTag(const ['age']);
    }(),
    gender: infoTag(const ['gender']),
    sexuality: infoTag(const ['orientation']),
    description: (block?.text ?? '').trim(),
  );
}

/// Normalized kink tags from a character profile page
/// (`#Character_FetishlistFave/Yes/Maybe/No` cells of
/// `a.Character_Fetish`, HAR character-open): the same
/// normalization the detail chips use, so a blocked kink
/// matches the character's list posts once enriched.
List<String> fListKinkTagsFromProfileHtml(String html) =>
    fListProfileEnrichmentFromHtml(html).kinkTags;

/// Detail fields from a character profile page (Okami
/// 2026-12-12, §101): every kink as a normalized general
/// tag, gender and sexuality infotags, and the overview
/// description. List enrichment attaches these to the post
/// itself, so the detail shows description, kinks and the
/// colored gender/sexuality tags even when the deferred
/// profile read in the detail fails — the partial list post
/// must never be served as the complete detail. The kinks
/// are also what Block/Subscribe act on, so they ride on
/// the post, not only on a deferred chip.
({List<String> kinkTags, String gender, String sexuality, String description})
fListProfileDetailFromHtml(String html) {
  final enrichment = fListProfileEnrichmentFromHtml(html);
  return (
    kinkTags: enrichment.kinkTags,
    gender: enrichment.gender,
    sexuality: enrichment.sexuality,
    description: enrichment.description,
  );
}

/// Kink tags the character accepts (Fave/Yes/Maybe cells
/// only) plus the stated apparent age, for the hard
/// prohibited category: a kink under "No" is a refusal and
/// never counts as sexual content (Okami, 2026-12-12).
({List<String> kinkTags, String apparentAge}) fListProfileProhibitedSignals(
  String html,
) {
  final enrichment = fListProfileEnrichmentFromHtml(html);
  return (
    kinkTags: enrichment.acceptedKinkTags,
    apparentAge: enrichment.apparentAge,
  );
}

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
/// widget) or amount=50 (bookmarks.php). Gallery Favorites
/// mirrors bookmarks.php itself: one page is 50 bookmarked
/// characters, one representative image each — not every
/// image of the first 10 characters, which buried the 11th
/// bookmark (Stolas) behind pages of Nick Wilde images and
/// read as "not my bookmarks" (phone 2026-12-11).
({int offset, int amount, int skip, int take}) fListBookmarksPage(int page) {
  final int index = page < 1 ? 0 : page - 1;
  return (offset: index * 50, amount: 50, skip: 0, take: 50);
}

/// getCharacterImages.json URL exactly as the site builds
/// it (HAR: ids%5B%5D=<id> repeated).
String fListCharacterImagesUrl(List<String> ids) =>
    'https://www.f-list.net/json/getCharacterImages.json?'
    '${ids.map((id) => 'ids%5B%5D=${Uri.encodeQueryComponent(id)}').join('&')}';

/// Bookmarked characters (id + display name, site order)
/// from one getBookmarks.json response.
List<({String id, String name})> fListBookmarkCharacters(Object? rawData) {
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
  final List<({String id, String name})> result = [];
  final Set<String> seen = {};
  for (final dynamic entry in characters) {
    if (entry is! Map) continue;
    final String id = '${entry['character_id'] ?? entry['id'] ?? ''}'.trim();
    if (id.isEmpty || !seen.add(id)) continue;
    result.add((id: id, name: '${entry['name'] ?? ''}'.trim()));
  }
  return result;
}

/// Bookmarked character ids from one getBookmarks.json
/// response (same endpoint Characters sources uses; entries
/// carry `character_id`, display `name`, `friendlyname`).
List<String> fListBookmarkCharacterIds(Object? rawData) =>
    fListBookmarkCharacters(rawData).map((c) => c.id).toList();

/// The character's profile image as a post (Okami,
/// 2026-12-11): every character pool has the profile image
/// as its cover and as its first image, and a bookmarked
/// character appears in Favorites as that pool cover.
/// Negative id (the character id) never collides with a
/// real image id; without a known id, a stable negative
/// hash of the name stands in.
Post fListCharacterProfilePost({
  required String name,
  String? characterId,
  bool bookmarked = false,
}) {
  final String trimmed = name.trim();
  final String avatar = fListAvatarUrl(trimmed);
  final int? id = int.tryParse(characterId ?? '');
  return Post(
    id: id != null && id > 0
        ? -id
        : -(trimmed.toLowerCase().hashCode.abs() + 1),
    file: avatar,
    sample: avatar,
    preview: avatar,
    width: 1000,
    height: 1000,
    ext: 'png',
    size: 0,
    variants: null,
    tags: {
      'artist': [customHostNormalizeTag(trimmed)],
      'character': [customHostNormalizeTag(trimmed)],
    },
    uploaderId: 0,
    uploaderName: trimmed.isEmpty ? null : trimmed,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: bookmarked,
    commentCount: 0,
    description: '$trimmed profile image',
    sources: ['https://www.f-list.net/c/${Uri.encodeComponent(trimmed)}/'],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// One pool-cover post per bookmarked character, in
/// bookmark order: the profile image itself, so Favorites
/// shows the bookmarked characters' pools with their
/// profile covers (Okami, 2026-12-11), not a gallery image
/// that reads as an unrelated post. Opening it shows the
/// profile image first; its Pools section opens the
/// character pool. No linked-images fetch is needed, so a
/// character with no images still appears.
List<Post> fListBookmarkRepresentativePosts(
  List<({String id, String name})> characters,
) => [
  for (final ({String id, String name}) character in characters)
    if (character.name.trim().isNotEmpty)
      fListCharacterProfilePost(
        name: character.name,
        characterId: character.id,
        bookmarked: true,
      ),
];

/// Character ids from one searchCharacters2.json response.
List<String> fListGalleryCharacterIds(Object? rawData) {
  final Object? data = fListDecodeJson(rawData);
  if (data is! Map) return const [];
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty && !fListIsNoResultsError(error)) {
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
        width: 1000,
        height: 1000,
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

/// One F-List character as a synthetic pool (Okami,
/// 2026-12-11): F-List has no pools, so the images linked
/// to a character are that character's pool — e.g. Nick's
/// pool is every image on Nick's profile, not the images
/// of every Nick-like character a name search returns.
/// [characterId] is exact when known (bookmarks, profile);
/// a pool opened from a post knows only the name and
/// resolves the id from the profile page itself.
class FListCharacterPool {
  const FListCharacterPool({
    required this.name,
    this.characterId,
    this.count,
    this.bookmarked = false,
  });

  final String name;
  final String? characterId;
  final int? count;
  final bool bookmarked;

  String get poolKey => 'flist-character:${Uri.encodeComponent(name.trim())}';
  String get url =>
      'https://www.f-list.net/c/${Uri.encodeComponent(name.trim())}/';
  String get avatar => fListAvatarUrl(name);

  /// The pool cover is always the character's profile
  /// image (Okami, 2026-12-11) — never a linked gallery
  /// image, on any surface (Pools grid, detail Pools tile,
  /// About, New Comics, bookmarks).
  String get cover => avatar;

  FListCharacterPool copyWith({
    String? characterId,
    int? count,
    bool? bookmarked,
  }) => FListCharacterPool(
    name: name,
    characterId: characterId ?? this.characterId,
    count: count ?? this.count,
    bookmarked: bookmarked ?? this.bookmarked,
  );
}

/// Parses a `flist-character:<encoded name>` pool key.
FListCharacterPool? fListCharacterPoolFromKey(String poolKey, {String? title}) {
  if (!poolKey.startsWith('flist-character:')) return null;
  final String encoded = poolKey.substring('flist-character:'.length).trim();
  if (encoded.isEmpty) return null;
  String name;
  try {
    name = Uri.decodeComponent(encoded).trim();
  } on Object {
    return null;
  }
  if (name.isEmpty) return null;
  return FListCharacterPool(
    name: (title == null || title.isEmpty || title == poolKey) ? name : title,
  );
}

/// Character pools from posts that each name their character
/// (general browser page): one pool per character, profile
/// image as cover, served order kept.
List<FListCharacterPool> fListCharacterPoolsFromPosts(List<Post> posts) {
  final Map<String, FListCharacterPool> pools = {};
  for (final Post post in posts) {
    final String name = (post.uploaderName ?? '').trim();
    if (name.isEmpty) continue;
    pools.putIfAbsent(name.toLowerCase(), () => FListCharacterPool(name: name));
  }
  return pools.values.toList();
}

/// Character pools from one searchCharacters2.json
/// response (Pools search, Okami 2026-12-12: searching
/// "legoshi" only filtered already-loaded pools and found
/// nothing). Each listing entry is a character with its
/// exact id; the pool cover is the profile image, and
/// total is the site's match count for offset paging.
/// Names in [bookmarkedNames] (lowercase) are marked, not
/// duplicated.
({List<FListCharacterPool> pools, int total}) fListCharacterPoolsFromSearch(
  Object? rawData, {
  Set<String> bookmarkedNames = const {},
}) {
  final Object? data = fListDecodeJson(rawData);
  if (data is! Map) {
    throw UnsupportedError(
      'F-List character search answered unreadably. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final String error = '${data['error'] ?? ''}'.trim();
  if (error.isNotEmpty && !fListIsNoResultsError(error)) {
    throw UnsupportedError('F-List search failed: $error');
  }
  final Object? rawListing = data['listing'];
  final List<dynamic> listing = rawListing is List
      ? rawListing
      : rawListing is Map
      ? rawListing.values.toList()
      : const [];
  final Map<String, FListCharacterPool> pools = {};
  for (final dynamic entry in listing) {
    if (entry is! Map) continue;
    final String name = '${entry['name'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    final String id = '${entry['id'] ?? ''}'.trim();
    pools.putIfAbsent(
      name.toLowerCase(),
      () => FListCharacterPool(
        name: name,
        characterId: id.isEmpty ? null : id,
        bookmarked: bookmarkedNames.contains(name.toLowerCase()),
      ),
    );
  }
  final int total =
      int.tryParse('${data['total'] ?? ''}'.trim()) ?? pools.length;
  return (pools: pools.values.toList(), total: total);
}

/// The searchCharacters2 query for a Pools name search: a
/// plain name goes to the site's Name field exactly like
/// search.php builds it; advanced syntax (a field colon or
/// grouping parentheses) passes through unchanged, so kink
/// searches keep working from Pools too.
String fListPoolsSearchQuery(String query) {
  final String trimmed = query.trim();
  if (trimmed.contains(':') || trimmed.contains('(')) return trimmed;
  return fListGallerySearchQuery(
        'user:${trimmed.replaceAll(RegExp(r'\s+'), '_')}',
      ) ??
      trimmed;
}

/// Only [name]'s own linked images from a
/// getCharacterImages answer. The endpoint is asked for
/// one character id, but a name mismatch must never mix
/// another character's images into the pool (Nick vs
/// Another Nick Wilde); if no image carries the name
/// (served shape changed), the answer stands as served.
List<Post> fListCharacterPoolPosts(List<Post> posts, String name) {
  final String wanted = name.trim().toLowerCase();
  final List<Post> own = [
    for (final Post post in posts)
      if ((post.uploaderName ?? '').trim().toLowerCase() == wanted) post,
  ];
  return own.isEmpty ? posts : own;
}

/// A character pool's posts whole: the profile image
/// first (Okami, 2026-12-11 — cover and first image are
/// the profile image), then every linked image. A linked
/// image that is the avatar itself is not duplicated, and
/// a character with no linked images still has its
/// profile image as the pool's only page.
List<Post> fListCharacterPoolPostsWithProfile(
  List<Post> posts,
  FListCharacterPool pool,
) {
  final Post profile = fListCharacterProfilePost(
    name: pool.name,
    characterId: pool.characterId,
    bookmarked: pool.bookmarked,
  );
  return [
    profile,
    for (final Post post in posts)
      if (post.id != profile.id &&
          post.file != profile.file &&
          post.preview != profile.preview)
        post,
  ];
}

/// F-List avatar for a character name (bookmarks.php serves
/// images/avatar/<name lowercased>.png).
String fListAvatarUrl(String name) =>
    'https://static.f-list.net/images/avatar/'
    '${Uri.encodeComponent(name.trim().toLowerCase())}.png';
