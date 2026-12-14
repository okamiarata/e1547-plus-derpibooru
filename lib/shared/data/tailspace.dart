import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:e1547/shared/data/nsfw_switch.dart';

/// Tailspace Custom Host compatibility.
///
/// Tailspace is deliberately **not** a source preset and is not
/// recommended anywhere in the app. This adapter only activates
/// when a user manually adds `tailspace.com` as a Custom Host;
/// whether to do so is that user's decision and responsibility.
/// Reads are HTML/JSON-LD pages, sequential and read-only:
/// guest for public comics/posts, or the manually saved
/// website session for the personal feed and saved comics.
/// The site's `/api/` paths are not used for reads (its
/// robots.txt disallows them); the Tailspace-only exception,
/// authorised by the user 2026-12-10, covers the like/bookmark
/// toggle and the personal feed's own pagination endpoint.
/// Cookies only go to
/// tailspace.com, and there is no commenting or uploading.
///
/// Comics are parent posts with one child post per page. The
/// parent id is the site's numeric comic id (from the cover
/// thumbnail URL); page children use synthetic ids. Comic URLs
/// carry only the title, so a small in-memory registry maps ids
/// seen this run back to their canonical URL for detail fetches.
const String tailspaceBaseUrl = 'https://tailspace.com';

const String tailspaceUnavailableHelp =
    'Tailspace did not answer. Check your connection and try again.';

class TailspaceException implements Exception {
  const TailspaceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

bool isTailspaceHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'tailspace.com';
}

/// Plain text of a Tailspace description.
///
/// Post descriptions are served as tiptap/ProseMirror JSON
/// (`{"type":"doc","content":[{"type":"paragraph",...}]}`),
/// as a JSON string in the feed and sometimes as a decoded
/// map; showing that raw JSON on feed cards was phone
/// evidence 2026-12-10 (capture 1000115323). Comic
/// descriptions are plain text and pass through unchanged:
/// only a value that parses as a tiptap doc is flattened.
/// Paragraphs/headings keep a blank line, list items and
/// hard breaks keep a line, mentions keep their label.
String tailspaceDescriptionText(Object? value) {
  Object? doc = value;
  if (value is String) {
    final String text = value.trim();
    if (!text.startsWith('{')) return text;
    try {
      doc = jsonDecode(text);
    } on Object {
      return text;
    }
  }
  if (doc is! Map) return value?.toString().trim() ?? '';
  final Map<dynamic, dynamic> root = doc;
  if (root['type'] != 'doc' && root['content'] is! List) {
    return value is String ? value.trim() : '';
  }
  final StringBuffer out = StringBuffer();
  void blockBreak() {
    final String current = out.toString();
    if (current.isEmpty || current.endsWith('\n\n')) return;
    out.write(current.endsWith('\n') ? '\n' : '\n\n');
  }

  void walk(Object? node) {
    if (node is List) {
      for (final Object? child in node) {
        walk(child);
      }
      return;
    }
    if (node is! Map) return;
    final String type = '${node['type'] ?? ''}';
    if (type == 'text') {
      out.write('${node['text'] ?? ''}');
      return;
    }
    if (type == 'hardBreak' || type == 'hard_break') {
      out.write('\n');
      return;
    }
    if (type == 'mention') {
      final Object? attrs = node['attrs'];
      if (attrs is Map) {
        final Object? label = attrs['label'] ?? attrs['id'] ?? attrs['name'];
        if (label != null && '$label'.isNotEmpty) out.write('@$label');
      }
      return;
    }
    const Set<String> blocks = {
      'paragraph',
      'heading',
      'blockquote',
      'listItem',
      'list_item',
      'codeBlock',
      'code_block',
    };
    if (blocks.contains(type)) blockBreak();
    walk(node['content']);
    if (blocks.contains(type)) blockBreak();
  }

  walk(root['content']);
  return out
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

String tailspaceComicUrl(String title) =>
    '$tailspaceBaseUrl/c/${Uri.encodeComponent(title)}';

String tailspaceArtistUrl(String name) =>
    '$tailspaceBaseUrl/artist/${Uri.encodeComponent(name)}';

/// Public user profile (HAR 2026-12-10: `/user/<name>`,
/// data from `/user/<name>.data`).
String tailspaceArtistCollectionUrl(String artist, int collectionId) =>
    '${tailspaceArtistUrl(artist)}?tab=gallery&collection=$collectionId';

String tailspaceUserUrl(String username) =>
    '$tailspaceBaseUrl/user/${Uri.encodeComponent(username)}';

String tailspaceSavedComicsUrl(String username, {int page = 1}) =>
    '$tailspaceBaseUrl/user/${Uri.encodeComponent(username)}'
    '/liked/comics?page=$page';

/// Liked-content landing page. It links the saved-comics,
/// liked-pages and liked-posts sections the account actually
/// has, so Favorites follows the served posts link instead of
/// guessing that section's route.
String tailspaceLikedUrl(String username) =>
    '$tailspaceBaseUrl/user/${Uri.encodeComponent(username)}/liked';

String tailspacePostUrl(String artist, int postId) =>
    '${tailspaceArtistUrl(artist)}/post/$postId';

/// Page identity carried by a Tailspace comic-update feed link
/// (`/c/<title>#page-<hash>`): the hash of the updated page
/// image shown on the feed card. Opening that link must land
/// on that page post, not on the comic parent (whose image is
/// a different page/cover).
String? tailspaceComicPageHash(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isTailspaceHost(uri.host)) return null;
  if (parseTailspaceLink(link)?.kind != 'comic') return null;
  final String fragment = Uri.decodeComponent(uri.fragment);
  if (!fragment.startsWith('page-')) return null;
  final String hash = fragment.substring(5).trim();
  return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(hash) ? hash : null;
}

/// The comic (pool) link behind a comic-update feed link.
String tailspaceComicLinkWithoutPage(String link) =>
    Uri.parse(link.trim()).removeFragment().toString();

/// Synthetic id offset for Tailspace posts (their numeric ids
/// collide with comic ids).
const int tailspacePostIdOffset = 200000000;
int tailspacePostSyntheticId(int postId) => tailspacePostIdOffset + postId;
bool isTailspacePostId(int id) => id > tailspacePostIdOffset;
final Map<int, String> _tailspacePostUrls = {};
void registerTailspacePostUrl(int syntheticId, String url) {
  if (syntheticId > tailspacePostIdOffset && url.isNotEmpty) {
    _tailspacePostUrls[syntheticId] = url;
  }
}

String? tailspacePostUrlForId(int syntheticId) =>
    _tailspacePostUrls[syntheticId];

/// Offset for synthetic page-child ids. Comic ids were under
/// 8k in 2026; the multiplier leaves room for 999 pages.
const int tailspaceChildIdOffset = 100000000;

int tailspaceChildPostId(int comicId, int pageIndex) =>
    tailspaceChildIdOffset + comicId * 1000 + pageIndex + 1;

({int comicId, int pageIndex})? tailspaceDecodeChildPostId(int postId) {
  if (postId <= tailspaceChildIdOffset) return null;
  final int rest = postId - tailspaceChildIdOffset;
  final int suffix = rest % 1000;
  if (suffix <= 0) return null;
  final int comicId = rest ~/ 1000;
  if (comicId <= 0) return null;
  return (comicId: comicId, pageIndex: suffix - 1);
}

final Map<int, String> _tailspaceComicUrls = {};

/// Remembers the canonical URL of a comic id seen this run.
void registerTailspaceComicUrl(int comicId, String url) {
  if (comicId > 0 && url.isNotEmpty) _tailspaceComicUrls[comicId] = url;
}

String? tailspaceComicUrlForId(int comicId) => _tailspaceComicUrls[comicId];

/// Like-sync target for one app post id: a browse post toggles
/// `/api/post-toggle-like` (`postId`), a comic parent/page
/// toggles `/api/toggle-bookmark` (`comicId`) — the exact
/// fetcher calls the site's own PostBody/ComicCard make.
/// Null when no numeric site id is known yet.
({String path, String field, int id})? tailspaceLikeTarget(
  int postId, {
  int? comicId,
}) {
  if (postId > tailspacePostIdOffset) {
    return (
      path: '/api/post-toggle-like.data',
      field: 'postId',
      id: postId - tailspacePostIdOffset,
    );
  }
  final int? childComic = tailspaceDecodeChildPostId(postId)?.comicId;
  final int? id =
      childComic ??
      comicId ??
      (postId > 0 && postId < 50000000 ? postId : null);
  if (id == null || id <= 0) return null;
  return (path: '/api/toggle-bookmark.data', field: 'comicId', id: id);
}

/// Decodes the turbo-stream slot table Tailspace serves for
/// `.data` routes: objects are `{"_<keySlot>": <valueSlot>}`,
/// lists hold slot indexes, dates are `["D", <epochMs>]`, and
/// negative slots are undefined/null.
Object? decodeTailspaceSlots(List<dynamic> slots) {
  final Map<int, Object?> memo = {};
  Object? decodeSlot(int index) {
    if (index < 0 || index >= slots.length) return null;
    if (memo.containsKey(index)) return memo[index];
    final Object? raw = slots[index];
    Object? value;
    if (raw is Map) {
      final Map<String, Object?> map = {};
      memo[index] = map;
      for (final MapEntry<dynamic, dynamic> entry in raw.entries) {
        final String keyRef = '${entry.key}';
        final int? keySlot = keyRef.startsWith('_')
            ? int.tryParse(keyRef.substring(1))
            : null;
        final Object? key = keySlot == null ? keyRef : decodeSlot(keySlot);
        final Object? valueRef = entry.value;
        map['$key'] = valueRef is int ? decodeSlot(valueRef) : valueRef;
      }
      value = map;
    } else if (raw is List) {
      if (raw.length == 2 && raw.first == 'D' && raw.last is num) {
        value = DateTime.fromMillisecondsSinceEpoch(
          (raw.last as num).toInt(),
          isUtc: true,
        );
      } else {
        final List<Object?> list = [];
        memo[index] = list;
        for (final Object? element in raw) {
          list.add(element is int ? decodeSlot(element) : element);
        }
        value = list;
      }
    } else {
      value = raw;
    }
    memo[index] = value;
    return value;
  }

  return decodeSlot(0);
}

/// Parsed like/bookmark toggle answer fields, when served.
/// The `.data` answers are turbo-stream slot tables (HARs
/// 2026-12-10): post like answers
/// `data: {success, error, data: {liked, likeCount}}` — note
/// `success` stays true on unlike while `liked` goes false, so
/// the two must not be conflated — and comic bookmark answers
/// only `{success, error, data: null}`, with no bookmarked
/// state or count to read back.
({bool? liked, int? likeCount, bool? success}) tailspaceLikeResult(
  Object? payload,
) {
  Object? decoded = payload;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return (liked: null, likeCount: null, success: null);
    }
  }
  if (decoded is List) decoded = decodeTailspaceSlots(decoded);

  bool? success;
  Map<dynamic, dynamic>? toggle;
  void visit(Object? value) {
    if (value is Map) {
      if (success == null && value['success'] is bool) {
        success = value['success'] as bool;
      }
      if (toggle == null &&
          (value.containsKey('liked') ||
              value.containsKey('bookmarked') ||
              value.containsKey('isBookmarked'))) {
        toggle = value;
      }
      for (final Object? child in value.values) {
        visit(child);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        visit(child);
      }
    }
  }

  visit(decoded);
  final Map<dynamic, dynamic>? map =
      toggle ?? (decoded is Map ? decoded : null);
  if (map == null) return (liked: null, likeCount: null, success: success);
  final Object? liked =
      map['liked'] ?? map['bookmarked'] ?? map['isBookmarked'];
  final Object? count = map['likeCount'] ?? map['likes'];
  return (
    liked: liked is bool ? liked : null,
    likeCount: count is num ? count.toInt() : null,
    success: success,
  );
}

int _tailspaceTitleHash(String title) {
  int hash = 0x811c9dc5;
  for (final int unit in title.toLowerCase().codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  // Keep provisional link ids away from numeric comic ids and
  // from the child-id range.
  return 50000000 + (hash % 40000000);
}

/// Registers a comic link whose numeric id is not in the URL and
/// returns a provisional id the post client can resolve this run.
int registerTailspaceComicLink(String url) {
  final TailspaceLink? parsed = parseTailspaceLink(url);
  if (parsed == null || parsed.kind != 'comic' || parsed.title == null) {
    return 0;
  }
  final int id = _tailspaceTitleHash(parsed.title!);
  _tailspaceComicUrls[id] = parsed.url;
  return id;
}

bool isTailspaceProvisionalComicId(int id) =>
    id >= 50000000 && id < tailspaceChildIdOffset;

class TailspaceLink {
  const TailspaceLink({
    required this.kind,
    this.title,
    this.username,
    this.postId,
  });

  /// `comic`, `artist`, `user` or `post`.
  final String kind;
  final String? title;
  final String? username;
  final int? postId;

  String get url => switch (kind) {
    'artist' => tailspaceArtistUrl(username!),
    'user' => tailspaceUserUrl(username!),
    'post' => tailspacePostUrl(username!, postId!),
    _ => tailspaceComicUrl(title!),
  };
}

TailspaceLink? parseTailspaceLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isTailspaceHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length == 2 && segments[0] == 'c') {
    return TailspaceLink(kind: 'comic', title: segments[1]);
  }
  if (segments.length == 2 && segments[0] == 'artist') {
    return TailspaceLink(kind: 'artist', username: segments[1]);
  }
  if (segments.length == 2 && segments[0] == 'user') {
    return TailspaceLink(kind: 'user', username: segments[1]);
  }
  if (segments.length == 4 &&
      segments[0] == 'artist' &&
      segments[2] == 'post') {
    final int? postId = int.tryParse(segments[3]);
    if (postId != null && postId > 0) {
      return TailspaceLink(kind: 'post', username: segments[1], postId: postId);
    }
  }
  return null;
}

/// Gallery search query for a Tailspace browse/home/favorites
/// link (HARs 2026-12-10), or null when the link is not a
/// Gallery surface. The personal feed (`/browse-feed`) is a
/// Feeds surface, not Gallery, and account settings such as
/// the tag blacklist never resolve in-app. Page parameters
/// are dropped: Gallery pagination starts at page 1.
String? tailspaceGalleryQueryFromLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isTailspaceHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isNotEmpty && segments.last.endsWith('.data')) {
    segments[segments.length - 1] = segments.last.substring(
      0,
      segments.last.length - '.data'.length,
    );
    if (segments.last.isEmpty) segments.removeLast();
  }
  if (segments.isEmpty) return 'tailspace:home';
  if (segments.length == 2 &&
      segments[0] == 'artist' &&
      uri.queryParameters['collection'] != null) {
    final int? collection = int.tryParse(uri.queryParameters['collection']!);
    if (collection != null && collection > 0) {
      return 'user:${segments[1]} collection:$collection';
    }
    return null;
  }
  if (segments.length >= 3 &&
      segments[0] == 'user' &&
      segments[2] == 'liked' &&
      (segments.length == 3 ||
          segments[3] == 'comics' ||
          segments[3] == 'posts')) {
    return 'fav:${segments[1]}';
  }
  if (segments.length != 1 ||
      (segments[0] != 'browse' && segments[0] != 'browse-posts')) {
    return null;
  }
  final bool posts = segments[0] == 'browse-posts';
  final List<String> tokens = [];
  final Map<String, List<String>> params = uri.queryParametersAll;
  for (final String search in params['search'] ?? const <String>[]) {
    final String word = search.trim().replaceAll(RegExp(r'\s+'), '_');
    if (word.isNotEmpty) tokens.add(word);
  }
  for (final String tag in params['tag'] ?? const <String>[]) {
    if (tag.trim().isNotEmpty) tokens.add('tag:${tag.trim()}');
  }
  for (final String tag in params['excludeTag'] ?? const <String>[]) {
    if (tag.trim().isNotEmpty) tokens.add('-tag:${tag.trim()}');
  }
  for (final String category in params['c'] ?? const <String>[]) {
    if (category.trim().isNotEmpty) {
      tokens.add('category:${category.trim().toLowerCase()}');
    }
  }
  final String? rating = params['rating']?.firstOrNull;
  if (rating == 'safe' || params['sfwOnly']?.firstOrNull == 'true') {
    tokens.add('rating:q');
  } else if (rating == 'explicit') {
    tokens.add('rating:e');
  }
  if (params['finishedOnly']?.firstOrNull == 'true') {
    tokens.add('finished:true');
  }
  final String? order = switch (params['sort']?.firstOrNull) {
    'trending' => 'order:trending',
    'score-(popularity)' => 'order:popularity',
    'average-score (quality)' => 'order:quality',
    'your-score' => 'order:your_score',
    'most-pages' => 'order:most_pages',
    'fewest-pages' => 'order:fewest_pages',
    'random' => 'order:random',
    'most-liked' => 'order:most_liked',
    _ => null,
  };
  tokens.add(order ?? (posts ? 'order:recent' : 'order:updated'));
  return tokens.join(' ');
}

String tailspaceNormalizeTag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

enum TailspaceQueryKind {
  browse,
  home,
  artist,
  comic,
  children,
  favorites,
  feed,
}

/// Tag name -> numeric id learned from links Tailspace itself
/// serves (detail chips, browse links): tag search is
/// `browse?tag=<id>`, never a guessed id.
final Map<String, int> _tailspaceTagIds = {};

void registerTailspaceTagId(String name, int id) {
  final String key = tailspaceNormalizeTag(name);
  if (key.isNotEmpty && id > 0) _tailspaceTagIds[key] = id;
}

int? tailspaceTagIdForName(String name) =>
    _tailspaceTagIds[tailspaceNormalizeTag(name)];

class TailspaceSearchQuery {
  const TailspaceSearchQuery({
    required this.kind,
    this.text = '',
    this.artist,
    this.comicId,
    this.collectionId,
    this.finishedOnly = false,
    this.tagIds = const [],
    this.tagNames = const [],
    this.categories = const [],
    this.rating,
    this.sort,
    this.excludeTagIds = const [],
    this.excludeTagNames = const [],
  });

  final TailspaceQueryKind kind;
  final String text;
  final String? artist;
  final int? comicId;
  final int? collectionId;
  final bool finishedOnly;
  final List<int> tagIds;
  final List<String> tagNames;
  int? get tagId => tagIds.firstOrNull;

  /// Comic categories (`Male`, `Female`, `Intersex`, `Mix`).
  /// Selecting more than one sums them: browse repeats
  /// `c=<Category>` once per selected category (HAR
  /// 2026-12-10, one HAR per category).
  final List<String> categories;

  /// `q` (Safe-ish only) or `e` (Explicit only, filtered
  /// client-side); never `s` — the source has no Safe tier.
  final String? rating;
  final String? sort;

  /// Ephemeral repeated `excludeTag=<id>` for known ids.
  /// Unknown excluded names are sent to posts by name (HAR
  /// 2026-12-10: `browse-posts.data?excludeTag=solo`) and
  /// filtered locally for comics. Never a written account
  /// blacklist.
  final List<int> excludeTagIds;
  int? get excludeTagId => excludeTagIds.firstOrNull;
  final List<String> excludeTagNames;
}

/// Translates the Gallery tag box to Tailspace guest reads.
///
/// Empty is browse (Updated); plain words are site text search;
/// `user:`/`artist:`/`uploader:` open the artist page; numeric
/// `tag:<id>` uses the site tag filter and other `tag:` values
/// fall back to text search (name-to-id lookup would need the
/// disallowed `/api/`); `parent:<id>` lists comic pages;
/// `category:male|female|intersex|mix` filters comics and
/// repeated categories sum (`category:male category:female`
/// or `category:male,female`); `rating:q` is Safe-ish only
/// and `rating:e` Explicit only.
TailspaceSearchQuery tailspaceSearchQuery(String tags) {
  final List<String> words = [];
  String? artist;
  int? comicId;
  int? collectionId;
  bool finishedOnly = false;
  int? parentId;
  final List<int> tagIds = [];
  final List<String> tagNames = [];
  final List<String> categories = [];
  String? rating;
  String? sort;
  bool home = false;
  final List<int> excludeTagIds = [];
  final List<String> excludeTagNames = [];

  String value(String token) =>
      token.substring(token.indexOf(':') + 1).replaceAll('_', ' ').trim();

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.toLowerCase().startsWith('-tag:')) {
      final String name = value(token.substring(1));
      final int? numeric = int.tryParse(name);
      final int? id = numeric ?? tailspaceTagIdForName(name);
      if (id != null) {
        excludeTagIds.add(id);
      } else if (name.isNotEmpty) {
        excludeTagNames.add(tailspaceNormalizeTag(name));
      }
      continue;
    }
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('artist:') ||
        lower.startsWith('uploader:')) {
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) artist = name;
    } else if (lower == 'finished:true' ||
        lower == 'finished:only' ||
        lower == 'status:finished' ||
        lower == 'tailspace:finished') {
      finishedOnly = true;
    } else if (lower.startsWith('collection:') || lower.startsWith('folder:')) {
      collectionId = int.tryParse(token.substring(token.indexOf(':') + 1));
    } else if (lower.startsWith('parent:')) {
      parentId = int.tryParse(token.substring('parent:'.length));
    } else if (lower.startsWith('id:')) {
      comicId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('tag:')) {
      final String name = value(token);
      final int? numeric = int.tryParse(name);
      if (numeric != null && numeric > 0) {
        tagIds.add(numeric);
      } else if (name.isNotEmpty) {
        final int? resolved = tailspaceTagIdForName(name);
        if (resolved != null) {
          tagIds.add(resolved);
        } else {
          // HAR 2026-12-10: opening a post tag reads
          // `browse-posts.data?tag=suit` — posts filter by
          // tag name, comics by numeric id.
          tagNames.add(name);
        }
      }
    } else if (lower.startsWith('category:')) {
      for (final String name
          in lower.substring('category:'.length).split(',')) {
        final String? category = switch (name.trim()) {
          'male' => 'Male',
          'female' => 'Female',
          'intersex' => 'Intersex',
          'mix' => 'Mix',
          // All is the unfiltered default: no `c` parameter.
          'all' || '' => null,
          _ => throw TailspaceException(
            'Tailspace comic category "$name" is not one of '
            'male, female, intersex or mix.',
          ),
        };
        if (category != null && !categories.contains(category)) {
          categories.add(category);
        }
      }
    } else if (lower.startsWith('rating:')) {
      final String name = lower.substring('rating:'.length);
      if (name == 's' || name == 'safe') {
        throw const TailspaceException(
          'Tailspace has no Safe tier: comics are Safe-ish '
          '(rating:q) or Explicit (rating:e).',
        );
      }
      if (name == 'q' ||
          name == 'questionable' ||
          name == 'safe-ish' ||
          name == 'safe_ish') {
        rating = 'q';
      }
      if (name == 'e' || name == 'explicit') rating = 'e';
    } else if (lower.startsWith('fav:')) {
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) {
        return TailspaceSearchQuery(
          kind: TailspaceQueryKind.favorites,
          artist: name,
        );
      }
    } else if (lower == 'tailspace:home') {
      home = true;
    } else if (lower == 'tailspace:feed' || lower == 'following:me') {
      return const TailspaceSearchQuery(kind: TailspaceQueryKind.feed);
    } else if (lower.startsWith('order:')) {
      final String name = lower.substring('order:'.length);
      sort = switch (name) {
        // Hot is surface-specific: comics use Popularity and
        // posts use Most liked (both HAR-verified). Keeping a
        // single comics slug here left merged Hot posts in
        // Recent order, so its first screen matched Home.
        'rank' || 'hot' => 'hot',
        'score' ||
        'popularity' ||
        'score_desc' ||
        'popular' => 'score-(popularity)',
        'quality' => 'average-score (quality)',
        // HAR 2026-12-10: comics Your score is
        // `browse.data?sort=your-score` (comics only).
        'your_score' || 'your-score' || 'yourscore' => 'your-score',
        // HAR 2026-12-10: Trending is a sort on both the
        // comics browse and the posts browse
        // (`browse-posts.data?sort=trending`).
        'trending' => 'trending',
        // HAR 2026-12-10: posts Most liked is
        // `browse-posts.data?sort=most-liked` (posts only).
        'most_liked' || 'most-liked' || 'likes' || 'liked' => 'most-liked',
        // HAR 2026-12-10: Updated is the comics browse
        // default and Recent is the posts browse default;
        // both send no `sort` parameter at all.
        'updated' || 'recent' || 'new' || 'newest' => null,
        // HAR 2026-12-10: comics Most pages is
        // `browse.data?sort=most-pages` (comics only).
        'pages' || 'most_pages' || 'most-pages' => 'most-pages',
        // HAR 2026-12-10: comics Fewest pages is
        // `browse.data?sort=fewest-pages` (comics only).
        'fewest_pages' || 'fewest-pages' => 'fewest-pages',
        // HAR 2026-12-10: comics Random is
        // `browse.data?sort=random` (comics only).
        'random' => 'random',
        _ => null,
      };
    } else if (!lower.contains(':')) {
      words.add(token.replaceAll('_', ' '));
    }
  }

  if (parentId != null && parentId > 0) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.children,
      comicId: parentId,
    );
  }
  if (comicId != null && comicId > 0) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.comic,
      comicId: comicId,
    );
  }
  if (home) {
    return const TailspaceSearchQuery(kind: TailspaceQueryKind.home);
  }
  if (artist != null) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.artist,
      artist: artist,
      collectionId: collectionId,
      categories: categories,
      rating: rating,
    );
  }
  return TailspaceSearchQuery(
    kind: TailspaceQueryKind.browse,
    text: words.join(' '),
    tagIds: tagIds,
    tagNames: tagNames,
    finishedOnly: finishedOnly,
    categories: categories,
    rating: rating,
    sort: sort,
    excludeTagIds: excludeTagIds,
    excludeTagNames: excludeTagNames,
  );
}

/// Sort slugs verified on only one Tailspace surface. A
/// merged Gallery search reads posts and comics together,
/// so a comics-only sort must not be sent to
/// `browse-posts` (and vice versa); that surface keeps its
/// default order instead. Trending and the defaults are
/// shared by both surfaces.
const Set<String> _tailspaceComicsOnlySorts = {
  'score-(popularity)',
  'average-score (quality)',
  'your-score',
  'most-pages',
  'fewest-pages',
  'random',
};
const Set<String> _tailspacePostsOnlySorts = {'most-liked'};

String? _tailspaceSortForSurface(String? sort, {required bool posts}) {
  if (sort == null) return null;
  if (sort == 'hot') return posts ? 'most-liked' : 'score-(popularity)';
  if (posts && _tailspaceComicsOnlySorts.contains(sort)) return null;
  if (!posts && _tailspacePostsOnlySorts.contains(sort)) return null;
  return sort;
}

/// Posts rating filter (HAR 2026-12-10): Safe-ish is
/// `rating=safe` and Explicit is `rating=explicit` on
/// `browse-posts`, unlike comics' `sfwOnly=true`. NSFW off
/// forces Safe-ish ephemerally, never an account setting.
String? _tailspacePostsRating(TailspaceSearchQuery query) {
  if (query.rating == 'q' || nsfwHiddenSwitch.value) return 'safe';
  if (query.rating == 'e') return 'explicit';
  return null;
}

Map<String, dynamic> tailspacePostsQueryParameters({
  required TailspaceSearchQuery query,
  required int page,
}) => {
  if (page > 1) 'page': page,
  if (query.text.isNotEmpty) 'search': query.text,
  if (query.tagIds.isNotEmpty || query.tagNames.isNotEmpty)
    'tag': [...query.tagIds, ...query.tagNames],
  // Categories belong to the comics search only.
  if (_tailspacePostsRating(query) != null)
    'rating': _tailspacePostsRating(query),
  if (_tailspaceSortForSurface(query.sort, posts: true) != null)
    'sort': _tailspaceSortForSurface(query.sort, posts: true),
  if (query.excludeTagIds.isNotEmpty || query.excludeTagNames.isNotEmpty)
    'excludeTag': [...query.excludeTagIds, ...query.excludeTagNames],
};

Map<String, dynamic> tailspaceBrowseQueryParameters({
  required TailspaceSearchQuery query,
  required int page,
}) => {
  // HAR 2026-12-10: first browse page omits `page`; page 2+
  // sends it explicitly.
  if (page > 1) 'page': page,
  if (query.text.isNotEmpty) 'search': query.text,
  if (query.tagIds.isNotEmpty) 'tag': query.tagIds,
  if (query.categories.isNotEmpty) 'c': query.categories,
  if (query.finishedOnly) 'finishedOnly': 'true',
  // NSFW off: ephemeral sfwOnly=true query (never an account
  // setting); local explicit filter stays as backup.
  if (query.rating == 'q' || nsfwHiddenSwitch.value) 'sfwOnly': 'true',
  if (_tailspaceSortForSurface(query.sort, posts: false) != null)
    'sort': _tailspaceSortForSurface(query.sort, posts: false),
  if (query.excludeTagIds.isNotEmpty) 'excludeTag': query.excludeTagIds,
};

/// Browse/posts URL with repeated `tag=`/`excludeTag=`/`c=`
/// parameters (Okami: `browse?tag=5&tag=62`; categories sum
/// as `browse?c=Mix&c=Male`), never collapsed to one value
/// or a list form.
String tailspaceBrowseUrl(
  String base, {
  required TailspaceSearchQuery query,
  required int page,
}) {
  final bool posts = Uri.parse(base).pathSegments.contains('browse-posts');
  final List<String> parts = [if (page > 1) 'page=$page'];
  if (query.text.isNotEmpty) {
    parts.add('search=${Uri.encodeQueryComponent(query.text)}');
  }
  for (final int id in query.tagIds) {
    parts.add('tag=$id');
  }
  if (posts) {
    for (final String name in query.tagNames) {
      parts.add('tag=${Uri.encodeQueryComponent(name)}');
    }
  }
  if (!posts && query.finishedOnly) parts.add('finishedOnly=true');
  if (!posts) {
    for (final String category in query.categories) {
      parts.add('c=${Uri.encodeQueryComponent(category)}');
    }
  }
  if (posts) {
    final String? rating = _tailspacePostsRating(query);
    if (rating != null) parts.add('rating=$rating');
  } else if (query.rating == 'q' || nsfwHiddenSwitch.value) {
    parts.add('sfwOnly=true');
  }
  final String? sort = _tailspaceSortForSurface(query.sort, posts: posts);
  if (sort != null) {
    parts.add('sort=${Uri.encodeQueryComponent(sort)}');
  }
  for (final int id in query.excludeTagIds) {
    parts.add('excludeTag=$id');
  }
  if (posts) {
    // HAR 2026-12-10: posts exclude by tag name too
    // (`browse-posts.data?excludeTag=solo`); comics keep
    // numeric ids only and filter unknown names locally.
    for (final String name in query.excludeTagNames) {
      parts.add('excludeTag=${Uri.encodeQueryComponent(name)}');
    }
  }
  return parts.isEmpty ? base : '$base?${parts.join('&')}';
}

/// §336 one followed Tailspace artist (HAR 2026-12-14
/// `/user/<own>/liked/following.data`).
class TailspaceFollow {
  const TailspaceFollow({
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.userId,
  });

  final String username;
  final String? displayName;
  final String? avatarUrl;
  final int? userId;
}

Object? _tailspaceDecodePayload(Object? payload) {
  Object? decoded = payload;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return null;
    }
  }
  if (decoded is List) decoded = decodeTailspaceSlots(decoded);
  return decoded;
}

String? _tailspaceAvatarUrl(Object? token) {
  final String text = '${token ?? ''}'.trim();
  if (text.isEmpty || text == 'null') return null;
  if (text.startsWith('http')) return text;
  return 'https://pics.tailspace.com/profile-photos/'
      '$text${text.contains('.') ? '' : '.jpg'}';
}

/// Followed artists from the following `.data` payload:
/// every user map with username + profile picture/display
/// name, deduped, self excluded. Generic walk because the
/// HAR body was not captured; only served fields are read.
List<TailspaceFollow> tailspaceFollowsFromData(
  Object? payload, {
  String? exclude,
}) {
  final Object? decoded = _tailspaceDecodePayload(payload);
  final List<TailspaceFollow> follows = [];
  final Set<String> seen = {};
  void visit(Object? value) {
    if (value is Map) {
      final String username = '${value['username'] ?? ''}'.trim();
      final bool userShaped =
          username.isNotEmpty &&
          (value.containsKey('profilePictureToken') ||
              value.containsKey('displayName') ||
              value.containsKey('userId'));
      if (userShaped &&
          username.toLowerCase() != (exclude ?? '').toLowerCase() &&
          seen.add(username.toLowerCase())) {
        final String display = '${value['displayName'] ?? ''}'.trim();
        final Object? id = value['userId'] ?? value['id'];
        follows.add(
          TailspaceFollow(
            username: username,
            displayName: display.isEmpty ? null : display,
            avatarUrl: _tailspaceAvatarUrl(value['profilePictureToken']),
            userId: id is num ? id.toInt() : int.tryParse('$id'),
          ),
        );
      }
      for (final Object? child in value.values) {
        visit(child);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        visit(child);
      }
    }
  }

  visit(decoded);
  return follows;
}

/// Artist follow info from `/artist/<name>.data` (§336):
/// creator user id + following flag when served.
({int? userId, bool? following}) tailspaceArtistFollowInfo(
  Object? payload, {
  required String username,
}) {
  final Object? decoded = _tailspaceDecodePayload(payload);
  int? userId;
  bool? following;
  void visit(Object? value) {
    if (value is Map) {
      final String name = '${value['username'] ?? ''}'.trim();
      if (name.toLowerCase() == username.toLowerCase()) {
        final Object? id = value['userId'] ?? value['creatorUserId'];
        userId ??= id is num ? id.toInt() : int.tryParse('$id');
      }
      for (final String key in const [
        'isFollowing',
        'following',
        'youFollow',
        'isFollowed',
      ]) {
        if (following == null && value[key] is bool) {
          following = value[key] as bool;
        }
      }
      for (final Object? child in value.values) {
        visit(child);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        visit(child);
      }
    }
  }

  visit(decoded);
  return (userId: userId, following: following);
}
