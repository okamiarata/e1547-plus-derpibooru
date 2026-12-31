/// Tailspace comic parsing for the Custom Host adapter.
///
/// Browse/artist pages carry comic cards; a comic page carries
/// JSON-LD metadata plus one `-mini` image per page. A comic is
/// a parent Post (cover) with one child Post per page, so the
/// existing Children strip and `parent:<id>` gallery are the
/// reader. List parents are partials (epoch date, children not
/// yet known) and the detail fetch enriches them.
///
/// Rating is never Safe: Safe-ish maps to [Rating.q], Explicit
/// and rating-less RSS items map to [Rating.e].
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:xml/xml.dart';

final _logger = Logger('Tailspace');

final Map<String, String> _tailspaceAvatars = {};
String? tailspaceAvatarForArtist(String? artist) =>
    artist == null ? null : _tailspaceAvatars[artist.toLowerCase()];

/// Parsed Tailspace posts shared across client instances.
///
/// A feed/link resolution parses the comic detail (parent +
/// every page child) with a throwaway Dio, then the detail page
/// opens under the saved Tailspace identity's own client. Without
/// a shared cache that second client knows the child ids from
/// the parent but none of their thumbnails, so every Children
/// preview refetches the whole comic in parallel (and can fail
/// as a warning tile). Detail parses are authoritative and
/// overwrite; list partials never downgrade a detail post.
final Map<int, Post> tailspacePostCache = {};

void registerTailspaceCachedPost(Post post, {bool force = false}) {
  final Post? existing = tailspacePostCache[post.id];
  if (force || existing == null || isTailspacePartialPost(existing)) {
    tailspacePostCache[post.id] = post;
  }
}

/// A Tailspace artist collection (folder), treated as a
/// synthetic pool like a comic (Okami, 2026-12-11: the
/// `collection=13` gallery of JedaySkayVoker, "My Little
/// Pony · 3 of 568" on the post page). Identity is artist +
/// collection id; the reader query is the already-verified
/// `user:<artist> collection:<id>` artist-gallery read.
class TailspaceCollectionPool {
  const TailspaceCollectionPool({
    required this.artist,
    required this.collectionId,
    required this.title,
    this.count,
    this.cover,
  });

  final String artist;
  final int collectionId;
  final String title;
  final int? count;
  final String? cover;

  String get url => tailspaceArtistCollectionUrl(artist, collectionId);
  String get poolKey => 'tailspace-collection:$artist:$collectionId';
  bool get _genericTitle => title == 'Collection $collectionId';

  TailspaceCollectionPool copyWith({
    String? title,
    int? count,
    String? cover,
  }) => TailspaceCollectionPool(
    artist: artist,
    collectionId: collectionId,
    title: title ?? this.title,
    count: count ?? this.count,
    cover: cover ?? this.cover,
  );

  TailspaceCollectionPool mergedWith(TailspaceCollectionPool other) => copyWith(
    title: _genericTitle && !other._genericTitle ? other.title : title,
    count: other.count ?? count,
    cover: other.cover ?? cover,
  );
}

final Map<int, List<TailspaceCollectionPool>> _tailspaceCollectionsByPost = {};
final Map<String, TailspaceCollectionPool> _tailspaceCollectionsDetected = {};

/// Collections a fetched post belongs to (detail parse).
List<TailspaceCollectionPool> tailspaceCollectionsForPost(int postId) =>
    _tailspaceCollectionsByPost[postId] ?? const [];

/// Every collection pool detected this run, deduped. The
/// Pools page lists these next to the comics: a collection
/// the detail detected must not be missing there.
List<TailspaceCollectionPool> tailspaceDetectedCollectionPools() {
  final List<TailspaceCollectionPool> pools =
      _tailspaceCollectionsDetected.values.toList()..sort((a, b) {
        final int byArtist = a.artist.toLowerCase().compareTo(
          b.artist.toLowerCase(),
        );
        return byArtist != 0
            ? byArtist
            : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
  return pools;
}

/// Records [pool] as detected, and for [postId] when the post
/// is known to belong to it. Merges instead of replacing: a
/// list row may know the cover while the detail knows the
/// title/count.
void registerTailspaceCollectionPool(
  TailspaceCollectionPool pool, {
  int? postId,
}) {
  final TailspaceCollectionPool? known =
      _tailspaceCollectionsDetected[pool.poolKey];
  final TailspaceCollectionPool merged = known == null
      ? pool
      : known.mergedWith(pool);
  _tailspaceCollectionsDetected[pool.poolKey] = merged;
  if (postId == null) return;
  final Map<String, TailspaceCollectionPool> byKey = {
    for (final TailspaceCollectionPool known
        in _tailspaceCollectionsByPost[postId] ??
            const <TailspaceCollectionPool>[])
      known.poolKey: known,
  };
  final TailspaceCollectionPool? existing = byKey[pool.poolKey];
  byKey[pool.poolKey] = existing == null ? merged : existing.mergedWith(merged);
  _tailspaceCollectionsByPost[postId] = byKey.values.toList();
}

void _registerTailspaceAvatar(String? artist, String? avatar) {
  if (artist != null &&
      artist.isNotEmpty &&
      avatar != null &&
      avatar.isNotEmpty) {
    _tailspaceAvatars[artist.toLowerCase()] = avatar;
  }
}

/// Learns tag name->id from served `/browse?tag=<id>` links.
void registerTailspaceTagLinks(Document doc) {
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final Uri? uri = Uri.tryParse(href);
    final int? id = int.tryParse(uri?.queryParameters['tag'] ?? '');
    if (id == null || id <= 0) continue;
    final String name = _clean(anchor.text);
    if (name.isNotEmpty) registerTailspaceTagId(name, id);
  }
}

/// §508: tag chips Tailspace itself links from a card or
/// detail (`/browse?tag=<id>` comics, `/browse-posts?tag=<name>`
/// posts). The parsers used to register the id and then throw
/// the name away, so detail/cards showed only the placeholder
/// or category tag. Names register their id for tag search.
List<String> tailspaceTagNamesFromElement(Element root) {
  final List<String> names = [];
  final Set<String> seen = {};
  for (final Element anchor in root.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(anchor.attributes['href'] ?? '');
    if (uri == null) continue;
    final String path = uri.path;
    if (!path.endsWith('/browse') && !path.endsWith('/browse-posts')) {
      continue;
    }
    final String raw = uri.queryParameters['tag'] ?? '';
    if (raw.isEmpty) continue;
    String name = _clean(anchor.text);
    final int? id = int.tryParse(raw);
    if (name.isEmpty && id == null) name = raw;
    // A chip label can carry a count; the tag is its first line.
    name = name.split(RegExp(r'\s+\d[\d,]*$')).first.trim();
    final String normalized = tailspaceNormalizeTag(name);
    if (normalized.isEmpty || !seen.add(normalized)) continue;
    if (id != null) registerTailspaceTagId(name, id);
    names.add(name);
  }
  return names;
}

/// §508: grouped tags from a Tailspace `.data` (Remix
/// turbo-stream) payload — the request the site itself makes
/// opening a comic/post. Detail HTML JSON-LD `keywords` is
/// often absent, but the route data always carries the real
/// `tags: [{id, name, category}]` (HAR 2026-12-11 comic/post
/// detail). [id] selects the exact comic/post object among
/// related items; without it the first tagged object wins.
/// Tag ids register for `tag:<id>` search.
Map<String, List<String>> tailspaceTagsFromData(String? dataText, {int? id}) {
  if (dataText == null || dataText.trim().isEmpty) return const {};
  try {
    final Object? decoded = jsonDecode(dataText.split('\n').first);
    if (decoded is! List) return const {};
    final List<Object?> values = decoded;
    Object? resolve(Object? value, [Set<int> seen = const {}]) {
      if (value is int) {
        if (value < 0 || value >= values.length || seen.contains(value)) {
          return null;
        }
        final Object? target = values[value];
        // A referenced primitive is the value itself; only
        // containers decode further (their entries are refs).
        if (target is List || target is Map) {
          return resolve(target, {...seen, value});
        }
        return target;
      }
      if (value is List) {
        return [for (final Object? entry in value) resolve(entry, seen)];
      }
      if (value is Map) {
        final Map<String, Object?> out = {};
        for (final MapEntry<Object?, Object?> entry in value.entries) {
          final String key = '${entry.key}';
          final Object? name = key.startsWith('_')
              ? resolve(int.tryParse(key.substring(1)))
              : key;
          if (name is String) out[name] = resolve(entry.value, seen);
        }
        return out;
      }
      return value;
    }

    Map<String, Object?>? best;
    void walk(Object? value) {
      if (value is Map<String, Object?>) {
        final Object? tags = value['tags'];
        if (tags is List &&
            tags.isNotEmpty &&
            tags.first is Map &&
            (id == null || value['id'] == id)) {
          best ??= value;
          if (id != null && value['id'] == id) return;
        }
        for (final Object? child in value.values) {
          walk(child);
          if (best != null && id != null) return;
        }
      } else if (value is List) {
        for (final Object? child in value) {
          walk(child);
          if (best != null && id != null) return;
        }
      }
    }

    walk(resolve(values));
    final Object? rawTags = best?['tags'];
    if (rawTags is! List) return const {};
    final Map<String, List<String>> grouped = {};
    for (final Object? raw in rawTags) {
      if (raw is! Map) continue;
      final String name = _clean('${raw['name'] ?? ''}');
      final String normalized = tailspaceNormalizeTag(name);
      if (normalized.isEmpty) continue;
      final int? tagId = raw['id'] is num ? (raw['id'] as num).toInt() : null;
      if (tagId != null && tagId > 0) registerTailspaceTagId(name, tagId);
      String category = tailspaceNormalizeTag('${raw['category'] ?? ''}');
      if (category.isEmpty || category == 'general') category = 'general';
      final List<String> group = grouped.putIfAbsent(category, () => []);
      if (!group.contains(normalized)) group.add(normalized);
    }
    return grouped;
  } on Object catch (e) {
    _logger.debug('Unparseable Tailspace tags .data', {'error': e});
    return const {};
  }
}

/// Merges grouped tag maps, deduped and normalized.
Map<String, List<String>> _mergeTagGroups(
  Iterable<Map<String, List<String>>> groups,
) {
  final Map<String, List<String>> out = {};
  for (final Map<String, List<String>> group in groups) {
    for (final MapEntry<String, List<String>> entry in group.entries) {
      final List<String> target = out.putIfAbsent(entry.key, () => []);
      for (final String tag in entry.value) {
        final String normalized = tailspaceNormalizeTag(tag);
        if (normalized.isNotEmpty && !target.contains(normalized)) {
          target.add(normalized);
        }
      }
    }
  }
  out.removeWhere((_, tags) => tags.isEmpty);
  if (!out.containsKey('general')) out['general'] = [];
  return out;
}

/// Whether [post] is only a list/RSS card whose detail still
/// has to be read. A comic parent is partial until its page
/// children are known — a saved-comics card can carry a real
/// date and a page count, and treating that date as proof of a
/// detail read left its pool reader with `children: []` and a
/// false "No posts". A detail parent proven to have no pages
/// (`hasActiveChildren == false`) is complete.
bool isTailspacePartialPost(Post post) {
  // Post ids sit above the child offset, so test them first:
  // a synthetic post id also decodes as a comic child.
  if (isTailspacePostId(post.id)) {
    // A list post carries the `-mini` thumb as its sample
    // (grid thumbnail) and often a real date; treating the
    // date as proof of a detail read left the detail viewer
    // showing that mini at low resolution (Okami 2026-12-12
    // §120). Only a detail read, whose sample is the full
    // file, completes an image post.
    final bool imagePost =
        post.file != null &&
        const {
          'jpg',
          'jpeg',
          'png',
          'webp',
          'avif',
          'gif',
        }.contains(post.ext.toLowerCase());
    return post.createdAt.millisecondsSinceEpoch == 0 ||
        (imagePost && post.sample != post.file);
  }
  if (tailspaceDecodeChildPostId(post.id) != null) return false;
  if (post.relationships.children.isNotEmpty) return false;
  return post.createdAt.millisecondsSinceEpoch == 0 ||
      post.relationships.hasChildren ||
      post.relationships.hasActiveChildren != false;
}

/// Image URLs an element serves, across `src`, lazy-load and
/// `srcset` attributes (liked-post cards may carry only the
/// latter two).
Iterable<String> _imageUrls(Element root) sync* {
  final Iterable<Element> images = root.localName == 'img'
      ? [root]
      : root.querySelectorAll('img');
  for (final Element img in images) {
    for (final String attr in const ['src', 'data-src', 'data-original']) {
      final String value = (img.attributes[attr] ?? '').trim();
      if (value.isNotEmpty) yield value;
    }
    final String srcset = (img.attributes['srcset'] ?? '').trim();
    for (final String candidate in srcset.split(',')) {
      final String value = candidate.trim().split(RegExp(r'\s+')).first;
      if (value.isNotEmpty) yield value;
    }
  }
}

/// The liked-posts section URL linked from a user's
/// liked-content landing page, or null when the account has no
/// such section served. The route is read from the page's own
/// links, never guessed.
String? tailspaceLikedPostsUrlFromHtml(
  String html, {
  required String username,
}) {
  final Document doc = parse(html);
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    final Uri? uri = Uri.tryParse(
      href.startsWith('http') ? href : '$tailspaceBaseUrl$href',
    );
    if (uri == null || !isTailspaceHost(uri.host)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length == 4 &&
        segments[0] == 'user' &&
        segments[1].toLowerCase() == username.toLowerCase() &&
        segments[2] == 'liked' &&
        segments[3].toLowerCase().contains('post')) {
      return '$tailspaceBaseUrl${uri.path}';
    }
  }
  return null;
}

String _clean(String? text) =>
    (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Collection pools linked from a served page
/// (`/artist/<name>?tab=gallery&collection=<id>`), with the
/// served title/count when the link text carries them
/// ("My Little Pony 3 of 568" on a post page). Only links
/// for [artist] count when given: a detail page also links
/// other artists' galleries, and those are not this post's
/// pools.
List<TailspaceCollectionPool> _tailspaceCollectionsFromDocument(
  Document doc, {
  String? artist,
  String? cover,
}) {
  final Map<String, TailspaceCollectionPool> byKey = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    if (!href.contains('collection=')) continue;
    final Uri? uri = Uri.tryParse(
      href.startsWith('http') ? href : '$tailspaceBaseUrl$href',
    );
    if (uri == null || !isTailspaceHost(uri.host)) continue;
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length != 2 || segments[0] != 'artist') continue;
    final int? collectionId = int.tryParse(
      uri.queryParameters['collection'] ?? '',
    );
    if (collectionId == null || collectionId <= 0) continue;
    final String owner = segments[1];
    if (artist != null && owner.toLowerCase() != artist.toLowerCase()) {
      continue;
    }
    String text = _clean(anchor.text);
    if (text.isEmpty) text = _clean(anchor.parent?.text);
    int? count;
    final RegExpMatch? ofMatch = RegExp(
      r'(\d+)\s+of\s+([\d,]+)',
    ).firstMatch(text);
    if (ofMatch != null) {
      count = int.tryParse(ofMatch.group(2)!.replaceAll(',', ''));
      text = text.replaceFirst(ofMatch.group(0)!, '').trim();
    } else {
      final RegExpMatch? countMatch = RegExp(
        r'([\d,]+)\s+(?:posts|pages|items|works)\b',
        caseSensitive: false,
      ).firstMatch(text);
      if (countMatch != null) {
        count = int.tryParse(countMatch.group(1)!.replaceAll(',', ''));
        text = text.replaceFirst(countMatch.group(0)!, '').trim();
      }
    }
    // Link text can carry the artist name or a bare label;
    // neither is a collection title.
    if (text.toLowerCase() == owner.toLowerCase() ||
        text.length > 80 ||
        RegExp(
          r'^(collection|folder|gallery)$',
          caseSensitive: false,
        ).hasMatch(text)) {
      text = '';
    }
    final TailspaceCollectionPool pool = TailspaceCollectionPool(
      artist: owner,
      collectionId: collectionId,
      title: text.isEmpty ? 'Collection $collectionId' : text,
      count: count,
      cover: cover,
    );
    final TailspaceCollectionPool? known = byKey[pool.poolKey];
    byKey[pool.poolKey] = known == null ? pool : known.mergedWith(pool);
  }
  return byKey.values.toList();
}

int? _intFrom(String? text) {
  final String digits = (text ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  return digits.isEmpty ? null : int.tryParse(digits);
}

String _extensionOf(String? url) {
  final String path = Uri.tryParse(url ?? '')?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return 'jpg';
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : 'jpg';
}

/// Full-size URL for a served Tailspace `-mini` image.
///
/// Comic detail pages serve every page thumb as
/// `<token>-mini.webp`, but the page objects in the route
/// data carry `fileType: jpg` or no file type (the site's
/// jpg default), and the feed card loads `<token>.jpg`.
/// Deriving `<token>.webp` therefore 404s every pool page
/// (phone evidence 2026-12-10, “A Tale of Tails - Chapter
/// 8” from feed Open pool). WebP/AVIF minis are transcoded
/// thumbs of a jpg full file; other mini extensions keep
/// their own full extension.
String? tailspaceFullMediaUrl(String? miniUrl) {
  if (miniUrl == null) return null;
  return miniUrl
      .replaceFirstMapped(
        RegExp(r'-mini\.(webp|avif)(?=$|[?#])', caseSensitive: false),
        (_) => '.jpg',
      )
      .replaceFirst('-mini.', '.');
}

/// Thumbnail (`-mini.jpg`) URL for a full Tailspace image,
/// the form list cards and creator pagination serve.
String? tailspaceMiniMediaUrl(String? fullUrl) {
  if (fullUrl == null || fullUrl.contains('-mini.')) return fullUrl;
  return fullUrl.replaceFirstMapped(
    RegExp(r'\.(?:jpg|jpeg|png|webp|avif|gif)(?=$|[?#])', caseSensitive: false),
    (_) => '-mini.jpg',
  );
}

Map<String, List<String>> _tags({
  required List<String> general,
  String? artist,
}) {
  List<String> normalized(List<String> values) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String value in values) {
      final String tag = tailspaceNormalizeTag(value);
      if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
    }
    return tags;
  }

  return {
    'general': normalized(general),
    if (artist != null && artist.isNotEmpty) 'artist': normalized([artist]),
  };
}

Post _post({
  required int id,
  required String? file,
  required String? sample,
  required String? preview,
  required Map<String, List<String>> tags,
  required String? uploaderName,
  required DateTime createdAt,
  DateTime? updatedAt,
  int score = 0,
  int favCount = 0,
  bool isFavorited = false,
  int commentCount = 0,
  required Rating rating,
  required String description,
  required List<String> sources,
  required Relationships relationships,
  int width = 0,
  List<int> pools = const [],
  int height = 0,
}) => Post(
  id: id,
  file: file,
  sample: sample,
  preview: preview,
  width: width,
  height: height,
  ext: _extensionOf(file),
  size: 0,
  variants: null,
  tags: tags,
  uploaderId: 0,
  uploaderName: uploaderName,
  createdAt: createdAt,
  updatedAt: updatedAt,
  score: score,
  vote: null,
  isDeleted: false,
  rating: rating,
  favCount: favCount,
  isFavorited: isFavorited,
  commentCount: commentCount,
  description: description,
  sources: sources,
  pools: pools,
  relationships: relationships,
);

Element? _cardRoot(Element anchor) {
  Element? current = anchor.parent;
  Element? best;
  for (int depth = 0; depth < 8 && current != null; depth++) {
    final bool hasCover = _imageUrls(
      current,
    ).any((url) => url.contains('pics.tailspace.com/comics/'));
    if (hasCover) {
      // The card root also carries the artist/stats text; keep
      // climbing a little, but never into a whole list section
      // with several comic links.
      final int comicLinks = current
          .querySelectorAll('a[href]')
          .where((a) => (a.attributes['href'] ?? '').startsWith('/c/'))
          .map((a) => a.attributes['href'])
          .toSet()
          .length;
      if (comicLinks > 1) break;
      best = current;
    }
    current = current.parent;
  }
  return best;
}

/// A parsed browse/search/artist page. Ad cards (which do not
/// link to `/c/…`) and malformed cards are skipped.
({List<Post> posts, bool hasNextPage}) tailspaceListPageFromHtml(
  String html, {
  String baseUrl = tailspaceBaseUrl,
}) {
  final Document doc = parse(html);
  registerTailspaceTagLinks(doc);
  final List<Post> posts = [];
  final Set<int> seen = {};
  final Set<String> seenHrefs = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    if (!href.startsWith('/c/') || !seenHrefs.add(href)) continue;
    final Element? root = _cardRoot(anchor);
    if (root == null) continue;
    final Post? post = tailspacePostFromCard(root, anchor, baseUrl: baseUrl);
    if (post != null && seen.add(post.id)) posts.add(post);
  }

  bool hasNextPage = doc
      .querySelectorAll('[aria-label]')
      .any(
        (e) =>
            (e.attributes['aria-label'] ?? '').trim().toLowerCase() ==
            'next page',
      );
  final RegExpMatch? showing = RegExp(
    r'Showing\s+([\d,]+)\s*[–-]\s*([\d,]+)\s+of\s+([\d,]+)',
  ).firstMatch(_clean(doc.body?.text));
  if (showing != null) {
    final int end = _intFrom(showing.group(2)) ?? 0;
    final int total = _intFrom(showing.group(3)) ?? 0;
    hasNextPage = end < total;
  }
  return (posts: posts, hasNextPage: hasNextPage);
}

/// Tailspace index (`/`): Featured, Recent posts, Popular
/// this week, Recently updated and Picked for you in served
/// section order. The index itself is finite, so Home keeps
/// scrolling into the paginated browse surfaces after it
/// (phone evidence 2026-12-11: index-only Home stopped with
/// "No more posts", where browse Home scrolled before).
({List<Post> posts, bool hasNextPage}) tailspaceHomePageFromHtml(
  String html, {
  String baseUrl = tailspaceBaseUrl,
}) {
  final List<Post> comics = tailspaceListPageFromHtml(
    html,
    baseUrl: baseUrl,
  ).posts;
  final List<Post> posts = tailspacePostsPageFromHtml(
    html,
    baseUrl: baseUrl,
  ).posts;
  int position(Post post) {
    final String? source = post.sources.firstOrNull;
    if (source == null) return html.length;
    final String path = Uri.tryParse(source)?.path ?? source;
    final int at = html.indexOf('href="$path"');
    return at < 0 ? html.length : at;
  }

  final List<Post> merged = [...comics, ...posts]
    ..sort((a, b) => position(a).compareTo(position(b)));
  final Set<int> seen = {};
  merged.retainWhere((post) => seen.add(post.id));
  return (posts: merged, hasNextPage: true);
}

Post? tailspacePostFromCard(
  Element root,
  Element anchor, {
  String baseUrl = tailspaceBaseUrl,
}) {
  try {
    final String href = (anchor.attributes['href'] ?? '').trim();
    final TailspaceLink? link = parseTailspaceLink('$baseUrl$href');
    if (link == null || link.kind != 'comic' || link.title == null) {
      return null;
    }
    String? cover;
    int? comicId;
    for (final String src in _imageUrls(root)) {
      final RegExpMatch? match = RegExp(
        r'pics\.tailspace\.com/comics/(\d+)/thumbnail-',
      ).firstMatch(src);
      if (match != null) {
        cover = src;
        comicId = int.tryParse(match.group(1)!);
        break;
      }
    }
    if (cover == null || comicId == null || comicId <= 0) return null;

    String title = _clean(anchor.text);
    if (title.isEmpty) title = _clean(anchor.attributes['aria-label']);
    if (title.isEmpty) title = link.title!;

    String? artist;
    for (final Element a in root.querySelectorAll('a[href]')) {
      final String artistHref = (a.attributes['href'] ?? '').trim();
      final Uri? uri = Uri.tryParse(artistHref);
      final List<String> segments =
          uri?.pathSegments.where((s) => s.isNotEmpty).toList() ?? const [];
      if (segments.length >= 2 && segments[0] == 'artist') {
        artist = segments[1];
        break;
      }
    }

    final String text = _clean(root.text);
    final bool safeIsh = text.contains('Safe-ish');
    const List<String> categories = ['Male', 'Female', 'Intersex', 'Mix'];
    final String? category =
        categories
            .where(
              (value) => root
                  .querySelectorAll('span')
                  .any((span) => _clean(span.text) == value),
            )
            .firstOrNull ??
        categories.where(text.contains).firstOrNull;
    final RegExpMatch? stats = RegExp(
      r'([\d,]+)\s+pages?,\s*([\d,]+)\s+stars in total.*?([\d,]+)\s+comments?',
    ).firstMatch(text);
    final int pages =
        _intFrom(stats?.group(1)) ??
        _intFrom(RegExp(r'([\d,]+)\s+pages?').firstMatch(text)?.group(1)) ??
        0;
    final int stars = _intFrom(stats?.group(2)) ?? 0;
    final int comments = _intFrom(stats?.group(3)) ?? 0;

    final String file = cover
        .replaceFirst('thumbnail-2x.webp', 'thumbnail-3x.jpg')
        .replaceFirst('thumbnail-2x.jpg', 'thumbnail-3x.jpg');
    registerTailspaceComicUrl(comicId, link.url);
    return _post(
      id: comicId,
      file: file,
      sample: cover,
      preview: cover,
      tags: _tags(
        general: [
          if (category != null) category,
          ...tailspaceTagNamesFromElement(root),
        ],
        artist: artist,
      ),
      uploaderName: artist,
      createdAt:
          parseServedDate(
            root.querySelector('time[datetime]')?.attributes['datetime'] ??
                root.querySelector('[datetime]')?.attributes['datetime'],
          ) ??
          parseServedDate(text) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      score: stars,
      commentCount: comments,
      rating: safeIsh ? Rating.q : Rating.e,
      description: [title, if (pages > 0) '$pages pages'].join('\n\n'),
      sources: [link.url, if (artist != null) tailspaceArtistUrl(artist)],
      pools: [comicId],
      relationships: Relationships(
        parentId: null,
        hasChildren: pages > 0,
        hasActiveChildren: pages > 0 ? true : null,
        children: const [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable Tailspace card', {'error': e});
    return null;
  }
}

Map<String, dynamic>? _comicJsonLd(Document doc) {
  for (final Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      final Object? decoded = jsonDecode(script.text);
      final List<Object?> candidates = decoded is List
          ? decoded
          : decoded is Map && decoded['@graph'] is List
          ? (decoded['@graph'] as List).cast<Object?>()
          : [decoded];
      for (final Object? candidate in candidates) {
        if (candidate is Map) {
          final Map<String, dynamic> map = candidate.cast<String, dynamic>();
          if ('${map['@type']}'.contains('Comic') ||
              map.containsKey('keywords')) {
            return map;
          }
        }
      }
    } on Object catch (e) {
      _logger.debug('Unparseable Tailspace JSON-LD', {'error': e});
    }
  }
  return null;
}

DateTime? _parseDate(Object? value) =>
    value == null ? null : DateTime.tryParse('$value');

/// Every Post of a comic detail page: parent first, then one
/// child per page in page order.
/// Page tokens from a comic `.data` (Remix turbo-stream)
/// payload: `pages` objects carry token/pageNumber/widthPx/
/// heightPx/fileType. Some detail HTML serves no `-mini`
/// page images at all (phone evidence 2026-12-11: a 4-page
/// comic from Home), while its `.data` — the request the
/// site itself makes opening the comic — carries every page.
List<({String token, int pageNumber, int width, int height, String? fileType})>
tailspaceComicPagesFromData(String dataText) {
  try {
    final Object? decoded = jsonDecode(dataText.split('\n').first);
    if (decoded is! List) return const [];
    final List<Object?> values = decoded;
    Object? resolve(Object? value) =>
        value is int && value >= 0 && value < values.length
        ? values[value]
        : value;
    final int pagesKey = values.indexOf('pages');
    if (pagesKey < 0) return const [];
    for (final Object? candidate in values) {
      if (candidate is! Map) continue;
      final Object? pagesRef = candidate['_$pagesKey'];
      final Object? pages = resolve(pagesRef);
      if (pages is! List || pages.isEmpty) continue;
      final List<
        ({
          String token,
          int pageNumber,
          int width,
          int height,
          String? fileType,
        })
      >
      result = [];
      for (final Object? pageRef in pages) {
        final Object? page = resolve(pageRef);
        if (page is! Map) continue;
        final Map<String, Object?> fields = {};
        for (final MapEntry<Object?, Object?> entry in page.entries) {
          final String key = '${entry.key}';
          if (!key.startsWith('_')) continue;
          final Object? name = resolve(int.tryParse(key.substring(1)));
          if (name is String) fields[name] = resolve(entry.value);
        }
        final String token = '${fields['token'] ?? ''}';
        if (token.isEmpty) continue;
        result.add((
          token: token,
          pageNumber: fields['pageNumber'] is int
              ? fields['pageNumber']! as int
              : result.length + 1,
          width: fields['widthPx'] is int ? fields['widthPx']! as int : 0,
          height: fields['heightPx'] is int ? fields['heightPx']! as int : 0,
          fileType: fields['fileType'] is String
              ? fields['fileType']! as String
              : null,
        ));
      }
      if (result.isNotEmpty) {
        result.sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
        return result;
      }
    }
  } on Object catch (e) {
    _logger.debug('Unparseable Tailspace comic .data', {'error': e});
  }
  return const [];
}

List<Post> tailspaceComicPostsFromDetailHtml(
  String html, {
  Post? listPost,
  String baseUrl = tailspaceBaseUrl,
  String? dataText,
}) {
  final Document doc = parse(html);
  registerTailspaceTagLinks(doc);
  final Map<String, dynamic>? json = _comicJsonLd(doc);
  final String text = _clean(doc.body?.text);
  final String? canonical =
      doc.querySelector('link[rel="canonical"]')?.attributes['href'] ??
      json?['url'] as String? ??
      listPost?.sources.firstOrNull;
  final String image = '${json?['image'] ?? listPost?.file ?? ''}';
  final int? comicId =
      int.tryParse(
        RegExp(r'/comics/(\d+)/').firstMatch(image)?.group(1) ?? '',
      ) ??
      listPost?.id;
  if (json == null || comicId == null || comicId <= 0 || canonical == null) {
    throw const TailspaceException(
      'That Tailspace comic is unavailable (deleted, or the '
      'page could not be read).',
    );
  }

  final String title = _clean('${json['name'] ?? ''}').isNotEmpty
      ? _clean('${json['name']}')
      : parseTailspaceLink(canonical)?.title ?? 'Tailspace comic';
  final Object? author = json['author'];
  final String? artist = author is Map
      ? _clean('${author['name'] ?? ''}')
      : listPost?.uploaderName;
  final String? artistName = artist == null || artist.isEmpty ? null : artist;
  final bool safeIsh =
      RegExp(r'Rating:?\s*Safe-ish').hasMatch(text) ||
      (listPost?.rating == Rating.q &&
          !RegExp(r'Rating:?\s*Explicit').hasMatch(text));
  final String? category = RegExp(
    r'Category:?\s*(Male|Female|Intersex|Mix)',
  ).firstMatch(text)?.group(1);
  final int stars =
      _intFrom(
        RegExp(r'\(?([\d,]+)\s+stars in total\)?').firstMatch(text)?.group(1),
      ) ??
      listPost?.score ??
      0;
  final int comments =
      _intFrom(RegExp(r'([\d,]+)\s+comments?').firstMatch(text)?.group(1)) ??
      listPost?.commentCount ??
      0;
  final List<String> keywords = '${json['keywords'] ?? ''}'
      .split(',')
      .map(_clean)
      .where((value) => value.isNotEmpty)
      .toList();
  final Map<String, List<String>> tags = _mergeTagGroups([
    _tags(
      general: [
        if (category != null) category,
        ...keywords,
        if (doc.body != null) ...tailspaceTagNamesFromElement(doc.body!),
        ...(listPost?.tags['general'] ?? const <String>[]),
      ],
      artist: artistName,
    ),
    if (listPost != null) listPost.tags,
    // §508: real grouped tags from the route data.
    tailspaceTagsFromData(dataText, id: comicId),
  ]);
  final DateTime createdAt =
      _parseDate(json['datePublished']) ??
      DateTime.fromMillisecondsSinceEpoch(1);
  final DateTime? updatedAt = _parseDate(json['dateModified']);
  // Chapter navigation (HAR 2026-12-10): previous/next
  // chapter are sibling comics (`previousComic`/`nextComic`
  // in the `.data` payload), linked as `/c/<title>` anchors.
  String? previousChapter;
  String? nextChapter;
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    final TailspaceLink? link = parseTailspaceLink(
      href.startsWith('http') ? href : '$baseUrl$href',
    );
    if (link == null || link.kind != 'comic') continue;
    final String label =
        '${anchor.attributes['aria-label'] ?? ''} ${anchor.text}'.toLowerCase();
    if (label.contains('previous') || label.contains('prev')) {
      previousChapter ??= link.url;
    } else if (label.contains('next')) {
      nextChapter ??= link.url;
    }
  }
  final String description = [
    title,
    tailspaceDescriptionText(json['description']),
    if (category != null) 'Category: $category',
    'Rating: ${safeIsh ? 'Safe-ish' : 'Explicit'}',
    if (previousChapter != null) 'Previous chapter: $previousChapter',
    if (nextChapter != null) 'Next chapter: $nextChapter',
  ].where((part) => part.isNotEmpty).join('\n\n');
  final List<String> sources = [
    canonical,
    if (artistName != null) tailspaceArtistUrl(artistName),
  ];
  registerTailspaceComicUrl(comicId, canonical);
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    if (src.contains('pics.tailspace.com/profile-photos/')) {
      _registerTailspaceAvatar(artistName, src);
      break;
    }
  }
  final bool comicFavorited =
      RegExp(
        r'\b(saved|bookmarked|favorited|favourited)\b',
        caseSensitive: false,
      ).hasMatch(
        doc
            .querySelectorAll('[aria-pressed="true"], [aria-label]')
            .map((e) => '${e.attributes['aria-label'] ?? ''} ${e.text}')
            .join(' '),
      );

  final List<String> pageHashes = [];
  final Map<String, String> pageMiniUrls = {};
  final Set<String> seenHashes = {};
  // Real page dimensions when the page markup carries them:
  // the reader must not fall back to a square 400x400 box.
  final Map<String, ({int width, int height})> pageSizes = {};
  for (final img in doc.querySelectorAll('img')) {
    final RegExpMatch? match = RegExp(
      'pics\\.tailspace\\.com/comics/$comicId/'
      '([A-Za-z0-9_-]+)-mini\\.(?:jpg|jpeg|png|webp|gif|avif)',
    ).firstMatch(_imageUrls(img).join(' '));
    final int? w = int.tryParse(img.attributes['width'] ?? '');
    final int? h = int.tryParse(img.attributes['height'] ?? '');
    if (match != null && w != null && h != null && w > 0 && h > 0) {
      pageSizes[match.group(1)!] = (width: w, height: h);
    }
  }
  final RegExp pagePattern = RegExp(
    '(?:https?:)?//pics[.]tailspace[.]com/comics/$comicId/'
    r'([A-Za-z0-9_-]+)-mini\.(?:jpg|jpeg|png|webp|gif|avif)'
    r'(?:\?[^"\s<>]+)?',
  );
  for (final RegExpMatch match in pagePattern.allMatches(html)) {
    final String hash = match.group(1)!;
    if (seenHashes.add(hash)) {
      pageHashes.add(hash);
      // Keep the exact served mini URL: reconstructing
      // `-mini.jpg` 404s for pages served as `-mini.webp`,
      // which showed as warning thumbnails in Children.
      final String served = match.group(0)!;
      pageMiniUrls[hash] = served.startsWith('//') ? 'https:$served' : served;
    }
  }
  if (pageHashes.isEmpty && dataText != null) {
    for (final page in tailspaceComicPagesFromData(dataText)) {
      if (!seenHashes.add(page.token)) continue;
      pageHashes.add(page.token);
      pageMiniUrls[page.token] =
          'https://pics.tailspace.com/comics/$comicId/'
          '${page.token}-mini.webp';
      if (page.width > 0 && page.height > 0) {
        pageSizes[page.token] = (width: page.width, height: page.height);
      }
    }
  }
  if (pageHashes.isEmpty) {
    // A detail page that states a page count but serves no
    // readable page images is a session/rating gate or a
    // markup change, never an empty pool: surface it instead
    // of the false "No posts" a childless parent produced.
    final int statedPages =
        _intFrom(RegExp(r'([\d,]+)\s+pages?\b').firstMatch(text)?.group(1)) ??
        0;
    if (statedPages > 0) {
      throw TailspaceException(
        'Tailspace served this comic without its $statedPages '
        'pages. Reconnect the Tailspace website session and '
        'try again.',
      );
    }
  }

  final String cover = image.isNotEmpty
      ? image
      : 'https://pics.tailspace.com/comics/$comicId/thumbnail-3x.jpg';
  final String preview = cover
      .replaceFirst('thumbnail-3x.jpg', 'thumbnail-2x.webp')
      .replaceFirst('thumbnail-3x.webp', 'thumbnail-2x.webp');
  final List<int> childIds = [
    for (int i = 0; i < pageHashes.length; i++)
      tailspaceChildPostId(comicId, i),
  ];

  final Post parent = _post(
    id: comicId,
    file: cover,
    sample: preview,
    preview: preview,
    tags: tags,
    uploaderName: artistName,
    createdAt: createdAt,
    updatedAt: updatedAt,
    score: stars,
    favCount: stars,
    isFavorited: comicFavorited || (listPost?.isFavorited ?? false),
    commentCount: comments,
    rating: safeIsh ? Rating.q : Rating.e,
    pools: [comicId],
    description: childIds.isEmpty
        ? description
        : '$description\n\n${childIds.length} pages',
    sources: sources,
    relationships: Relationships(
      parentId: null,
      hasChildren: childIds.isNotEmpty,
      hasActiveChildren: childIds.isNotEmpty,
      children: childIds,
    ),
  );

  final List<Post> posts = [
    parent,
    for (int i = 0; i < pageHashes.length; i++)
      _post(
        id: childIds[i],
        file: tailspaceFullMediaUrl(pageMiniUrls[pageHashes[i]]),
        sample: tailspaceFullMediaUrl(pageMiniUrls[pageHashes[i]]),
        preview: pageMiniUrls[pageHashes[i]],
        tags: tags,
        uploaderName: artistName,
        createdAt: createdAt,
        updatedAt: updatedAt,
        score: stars,
        commentCount: comments,
        rating: safeIsh ? Rating.q : Rating.e,
        pools: [comicId],
        description: '$description\n\nPage ${i + 1} of ${pageHashes.length}.',
        // Exact page URL for Browse/Copy URL, not just the
        // comic pool the parent carries.
        sources: [
          '$canonical#page-${pageHashes[i]}',
          if (artistName != null) tailspaceArtistUrl(artistName),
        ],
        relationships: Relationships(
          parentId: comicId,
          hasChildren: false,
          hasActiveChildren: null,
          children: const [],
        ),
        width: (pageSizes[pageHashes[i]]?.width ?? 0) > 0
            ? pageSizes[pageHashes[i]]!.width
            : 800,
        height: (pageSizes[pageHashes[i]]?.height ?? 0) > 0
            ? pageSizes[pageHashes[i]]!.height
            : 1000,
      ),
  ];
  for (final Post post in posts) {
    registerTailspaceCachedPost(post, force: true);
  }
  return posts;
}

Post tailspacePostFromDetailHtml(
  String html, {
  Post? listPost,
  int? pageIndex,
  String baseUrl = tailspaceBaseUrl,
}) {
  final List<Post> posts = tailspaceComicPostsFromDetailHtml(
    html,
    listPost: listPost,
    baseUrl: baseUrl,
  );
  if (pageIndex == null) return posts.first;
  final int childId = tailspaceChildPostId(posts.first.id, pageIndex);
  for (final Post post in posts) {
    if (post.id == childId) return post;
  }
  throw const TailspaceException(
    'That Tailspace page is unavailable (the comic has fewer '
    'pages now).',
  );
}

/// Tailspace posts list (`/browse-posts`, artist pages): cards
/// link `/artist/<name>/post/<id>`, media under post-media,
/// text-only posts carry no media (grid shows text icon).
({List<Post> posts, bool hasNextPage}) tailspacePostsPageFromHtml(
  String html, {
  String baseUrl = tailspaceBaseUrl,
}) {
  final Document doc = parse(html);
  registerTailspaceTagLinks(doc);
  for (final TailspaceCollectionPool pool in _tailspaceCollectionsFromDocument(
    doc,
  )) {
    registerTailspaceCollectionPool(pool);
  }
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    final TailspaceLink? link = parseTailspaceLink(
      href.startsWith('http') ? href : '$baseUrl$href',
    );
    if (link == null || link.kind != 'post') continue;
    final int synthetic = tailspacePostSyntheticId(link.postId!);
    if (!seen.add(synthetic)) continue;
    // Card root: climb while only this post link inside.
    Element root = anchor;
    Element? cur = anchor.parent;
    for (int d = 0; d < 6 && cur != null; d++) {
      final int links = cur
          .querySelectorAll('a[href]')
          .where((a) => (a.attributes['href'] ?? '').contains('/post/'))
          .map((a) => a.attributes['href'])
          .toSet()
          .length;
      if (links > 1) break;
      root = cur;
      cur = cur.parent;
    }
    String title = _clean(anchor.text);
    if (title.isEmpty) title = 'Tailspace post ${link.postId}';
    String? media;
    for (final String src in _imageUrls(root)) {
      if (src.contains('pics.tailspace.com/post-media/')) {
        media = src.startsWith('//') ? 'https:$src' : src;
        break;
      }
    }
    String body = _clean(
      root.text,
    ).replaceFirst(title, '').replaceFirst(link.username!, '').trim();
    if (body.length > 500) body = body.substring(0, 500);
    final String text = _clean(root.text);
    final bool explicit = RegExp(
      r'Explicit|NSFW',
      caseSensitive: false,
    ).hasMatch(text);
    registerTailspacePostUrl(synthetic, link.url);
    posts.add(
      _post(
        id: synthetic,
        file: tailspaceFullMediaUrl(media),
        sample: media,
        preview: media,
        tags: _tags(
          general: [
            media == null ? 'text_post' : 'tailspace_post',
            ...tailspaceTagNamesFromElement(root),
          ],
          artist: link.username,
        ),
        uploaderName: link.username,
        createdAt:
            parseServedDate(
              root.querySelector('time[datetime]')?.attributes['datetime'] ??
                  root.querySelector('[datetime]')?.attributes['datetime'],
            ) ??
            parseServedDate(text) ??
            DateTime.fromMillisecondsSinceEpoch(0),
        rating: explicit ? Rating.e : Rating.q,
        description: [title, if (body.isNotEmpty) body].join('\n\n'),
        sources: [link.url, tailspaceArtistUrl(link.username!)],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  final bool hasNext = doc
      .querySelectorAll('[aria-label]')
      .any(
        (e) =>
            (e.attributes['aria-label'] ?? '').trim().toLowerCase() ==
            'next page',
      );
  return (posts: posts, hasNextPage: hasNext);
}

/// Creator gallery pages 2+ (`/api/get-creator-posts-paginated
/// ?slug=<artist>&page=N&section=gallery[&collectionId=<id>]`,
/// HAR tailspace-open-folder 2026-12-11: 45 posts a page,
/// `{success,error,data:{posts,hasNextPage}}`). This is the
/// site's own infinite-scroll pagination, same class as the
/// feed pagination already under the Tailspace-only `/api/`
/// exception; without it a 568-post collection pool stopped
/// at the first HTML page. Returns null on a non-JSON/login
/// answer so the caller can end the list honestly.
({List<Post> posts, bool hasNextPage})? tailspaceCreatorPostsFromPaginatedJson(
  String payload, {
  required String artist,
  int? collectionId,
}) {
  Object? decoded;
  try {
    decoded = jsonDecode(payload);
  } on Object {
    return null;
  }
  if (decoded is! Map) return null;
  final Object? data = decoded['data'];
  if (data is! Map || data['posts'] is! List) return null;
  final List<Post> posts = [];
  for (final Object? raw in data['posts'] as List) {
    if (raw is! Map) continue;
    final int? postId = raw['id'] is num
        ? (raw['id'] as num).toInt()
        : int.tryParse('${raw['id'] ?? ''}');
    if (postId == null || postId <= 0) continue;
    final Object? creator = raw['creator'];
    final String username =
        (creator is Map ? '${creator['username'] ?? ''}' : '').trim().isEmpty
        ? artist
        : '${(creator as Map)['username']}'.trim();
    String? preview;
    String? file;
    int width = 0;
    int height = 0;
    final Object? media = raw['media'];
    if (media is List && media.isNotEmpty && media.first is Map) {
      final Map first = media.first as Map;
      final String token = '${first['token'] ?? ''}'.trim();
      if (token.isNotEmpty) {
        final String fileType = '${first['fileType'] ?? 'jpg'}'.trim();
        preview = 'https://pics.tailspace.com/post-media/$token-mini.jpg';
        file =
            'https://pics.tailspace.com/post-media/$token.'
            '${fileType.isEmpty ? 'jpg' : fileType}';
        width = first['widthPx'] is num ? (first['widthPx'] as num).toInt() : 0;
        height = first['heightPx'] is num
            ? (first['heightPx'] as num).toInt()
            : 0;
      }
    }
    final String title = _clean('${raw['title'] ?? ''}');
    final String body = tailspaceDescriptionText(raw['description']);
    final List<String> tagNames = [
      for (final Object? tag
          in (raw['tags'] is List ? raw['tags'] as List : const []))
        if (tag is String)
          tag
        else if (tag is Map && '${tag['name'] ?? ''}'.trim().isNotEmpty)
          '${tag['name']}',
    ];
    final int synthetic = tailspacePostSyntheticId(postId);
    final String url = tailspacePostUrl(username, postId);
    registerTailspacePostUrl(synthetic, url);
    if (collectionId != null) {
      registerTailspaceCollectionPool(
        TailspaceCollectionPool(
          artist: artist,
          collectionId: collectionId,
          title: 'Collection $collectionId',
          cover: preview,
        ),
        postId: synthetic,
      );
    }
    posts.add(
      _post(
        id: synthetic,
        file: file,
        sample: preview,
        preview: preview,
        tags: _tags(
          general: [file == null ? 'text_post' : 'tailspace_post', ...tagNames],
          artist: username,
        ),
        uploaderName: username,
        createdAt:
            parseServedDate('${raw['releasedAt'] ?? ''}') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        score: raw['likeCount'] is num ? (raw['likeCount'] as num).toInt() : 0,
        favCount: raw['likeCount'] is num
            ? (raw['likeCount'] as num).toInt()
            : 0,
        isFavorited: raw['yourLike'] == true,
        commentCount: raw['commentCount'] is num
            ? (raw['commentCount'] as num).toInt()
            : 0,
        rating: '${raw['rating'] ?? ''}' == 'explicit' ? Rating.e : Rating.q,
        description: [
          if (title.isNotEmpty) title,
          if (body.isNotEmpty && body != title) body,
        ].join('\n\n'),
        sources: [url, tailspaceArtistUrl(username)],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
        width: width,
        height: height,
      ),
    );
  }
  return (posts: posts, hasNextPage: data['hasNextPage'] == true);
}

/// Reads one creator-gallery page 2+ through the site's own
/// pagination endpoint (see
/// [tailspaceCreatorPostsFromPaginatedJson]). Sequential,
/// Tailspace host only; a failed page ends the list.
Future<({List<Post> posts, bool hasNextPage})?> fetchTailspaceCreatorPostsPage(
  Dio dio, {
  required String artist,
  required int page,
  int? collectionId,
  CancelToken? cancelToken,
}) async {
  try {
    final Response response = await dio.get(
      '$tailspaceBaseUrl/api/get-creator-posts-paginated',
      queryParameters: {
        'slug': artist,
        'page': page,
        'section': 'gallery',
        if (collectionId != null) 'collectionId': collectionId,
      },
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if ((response.statusCode ?? 200) >= 400) return null;
    return tailspaceCreatorPostsFromPaginatedJson(
      '${response.data ?? ''}',
      artist: artist,
      collectionId: collectionId,
    );
  } on Object {
    return null;
  }
}

/// One Tailspace post detail (`/artist/<name>/post/<id>`):
/// JSON-LD when present, else og/title/body/media fallback.
Post tailspacePostDetailFromHtml(
  String html, {
  required String artist,
  required int postId,
  Post? listPost,
  String? dataText,
}) {
  final Document doc = parse(html);
  registerTailspaceTagLinks(doc);
  final Map<String, dynamic>? json = _comicJsonLd(doc);
  String meta(String key) =>
      doc
          .querySelector('meta[property="$key"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  String title = _clean('${json?['name'] ?? json?['headline'] ?? ''}');
  if (title.isEmpty) title = _clean(meta('og:title')).split('|').first.trim();
  if (title.isEmpty) title = _clean(doc.querySelector('h1')?.text);
  if (title.isEmpty) {
    title = listPost?.description.split('\n').first ?? 'Tailspace post';
  }
  String body = tailspaceDescriptionText(
    json?['description'] ?? json?['articleBody'],
  );
  if (body.isEmpty) body = tailspaceDescriptionText(meta('og:description'));
  if (body.isEmpty) {
    body = _clean(doc.querySelector('article')?.text ?? doc.body?.text);
  }
  // The detail page serves the full file for the post
  // itself and `-mini` thumbs for related posts (HAR
  // tailspace-open-post: one `<token>.jpg` beside related
  // `<token>-mini.jpg`s), so prefer a non-mini candidate
  // over document order; a lone mini still derives its
  // full file below.
  final List<String> mediaCandidates = [
    if (json?['image'] is String &&
        (json!['image'] as String).contains('post-media'))
      json['image'] as String,
    if (meta('og:image').contains('post-media')) meta('og:image'),
    for (final String src in _imageUrls(doc.body!))
      if (src.contains('pics.tailspace.com/post-media/'))
        src.startsWith('//') ? 'https:$src' : src,
  ];
  String? media = mediaCandidates
      .where((url) => !url.contains('-mini.'))
      .firstOrNull;
  media ??= mediaCandidates.firstOrNull;
  media ??= listPost?.preview;
  final String? fullMedia = tailspaceFullMediaUrl(media);
  final bool imageMedia =
      fullMedia != null &&
      const {
        'jpg',
        'jpeg',
        'png',
        'webp',
        'avif',
        'gif',
      }.contains(_extensionOf(fullMedia));
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    if (src.contains('pics.tailspace.com/profile-photos/')) {
      _registerTailspaceAvatar(artist, src);
      break;
    }
  }
  final String text = _clean(doc.body?.text);
  int statOf(List<String> names) {
    for (final String name in names) {
      final RegExpMatch? m = RegExp(
        '([\\d,]+)\\s+$name\\b',
        caseSensitive: false,
      ).firstMatch(text);
      final int? v = m == null
          ? null
          : int.tryParse(m.group(1)!.replaceAll(',', ''));
      if (v != null) return v;
    }
    return 0;
  }

  // JSON-LD interactionStatistic carries real like/comment
  // counts when the page serves them.
  int jsonStat(String kind) {
    final Object? raw = json?['interactionStatistic'];
    final List<Object?> items = raw is List ? raw : [raw];
    for (final Object? item in items) {
      if (item is Map &&
          '${item['interactionType']}'.toLowerCase().contains(kind)) {
        return int.tryParse('${item['userInteractionCount'] ?? ''}') ?? 0;
      }
    }
    return 0;
  }

  final int likes = jsonStat('like') != 0
      ? jsonStat('like')
      : statOf(const ['likes', 'like', 'favorites', 'stars']);
  final int comments = jsonStat('comment') != 0
      ? jsonStat('comment')
      : statOf(const ['comments', 'comment']);
  final int views = statOf(const ['views', 'view']);
  final bool favorited =
      RegExp(
        r'\b(saved|bookmarked|favorited|favourited|liked)\b',
        caseSensitive: false,
      ).hasMatch(
        doc
            .querySelectorAll('[aria-pressed="true"], [aria-label]')
            .map((e) => '${e.attributes['aria-label'] ?? ''} ${e.text}')
            .join(' '),
      );
  int? mediaWidth;
  int? mediaHeight;
  for (final Element img in doc.querySelectorAll('img[src]')) {
    if ((img.attributes['src'] ?? '').contains('post-media')) {
      mediaWidth = int.tryParse(img.attributes['width'] ?? '');
      mediaHeight = int.tryParse(img.attributes['height'] ?? '');
      break;
    }
  }
  final List<String> keywords = '${json?['keywords'] ?? ''}'
      .split(',')
      .map(_clean)
      .where((v) => v.isNotEmpty)
      .toList();
  final DateTime? htmlDate =
      _parseDate(json?['datePublished']) ??
      _parseDate(doc.querySelector('time[datetime]')?.attributes['datetime']) ??
      _parseDate(meta('article:published_time')) ??
      _parseRssDate(_clean(doc.body?.text));
  final bool explicit =
      RegExp(
        r'Rating:?\s*Explicit|NSFW',
        caseSensitive: false,
      ).hasMatch(text) ||
      listPost?.rating == Rating.e;
  final int synthetic = tailspacePostSyntheticId(postId);
  final String url = tailspacePostUrl(artist, postId);
  registerTailspacePostUrl(synthetic, url);
  // Collections are pools too (Okami, 2026-12-11): the post
  // page links its folder ("My Little Pony · 3 of 568" ->
  // collection=13), and the detail Pools section reads this
  // registry. Without it the Gallery detail showed only
  // "tailspace post" and the artist, no Pools.
  for (final TailspaceCollectionPool pool in _tailspaceCollectionsFromDocument(
    doc,
    artist: artist,
    cover: tailspaceMiniMediaUrl(media),
  )) {
    registerTailspaceCollectionPool(pool, postId: synthetic);
  }
  return _post(
    id: synthetic,
    file: fullMedia,
    // Detail sample is the full file (the viewer shows the
    // sample); preview keeps the mini thumbnail (§120).
    sample: imageMedia ? fullMedia : media,
    preview: imageMedia ? tailspaceMiniMediaUrl(media) : media,
    tags: _mergeTagGroups([
      _tags(
        general: [
          media == null ? 'text_post' : 'tailspace_post',
          ...keywords,
          if (doc.body != null) ...tailspaceTagNamesFromElement(doc.body!),
          ...(listPost?.tags['general'] ?? const <String>[]),
        ],
        artist: artist,
      ),
      if (listPost != null) listPost.tags,
      // §508: real grouped tags from the route data.
      tailspaceTagsFromData(dataText, id: postId),
    ]),
    uploaderName: artist,
    createdAt:
        htmlDate ??
        (listPost != null && listPost.createdAt.millisecondsSinceEpoch != 0
            ? listPost.createdAt
            : DateTime.fromMillisecondsSinceEpoch(1)),
    updatedAt: _parseDate(json?['dateModified']),
    score: views != 0 ? views : (listPost?.score ?? 0),
    favCount: likes != 0 ? likes : (listPost?.favCount ?? 0),
    isFavorited: favorited || (listPost?.isFavorited ?? false),
    commentCount: comments != 0 ? comments : (listPost?.commentCount ?? 0),
    width: (mediaWidth ?? listPost?.width ?? 0) > 0
        ? (mediaWidth ?? listPost!.width)
        : 800,
    height: (mediaHeight ?? listPost?.height ?? 0) > 0
        ? (mediaHeight ?? listPost!.height)
        : 1000,
    rating: explicit ? Rating.e : Rating.q,
    description: [
      title,
      if (body.isNotEmpty && body != title && body != artist)
        body.endsWith(artist) && body.length > artist.length
            ? body.substring(0, body.length - artist.length).trim()
            : body.startsWith(artist) && body.length > artist.length
            ? body.substring(artist.length).trim()
            : body,
    ].where((part) => part.isNotEmpty).join('\n\n'),
    sources: [url, tailspaceArtistUrl(artist)],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

DateTime? _parseRssDate(String text) {
  final RegExpMatch? match = RegExp(
    r'(\d{1,2})\s+(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\s+(\d{4})',
  ).firstMatch(text);
  if (match == null) return null;
  const Map<String, int> months = {
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };
  return DateTime.utc(
    int.parse(match.group(3)!),
    months[match.group(2)!]!,
    int.parse(match.group(1)!),
  );
}

/// RSS items as partial parent posts. RSS carries no rating, so
/// every item is [Rating.e]. This is only for a feed the user
/// adds manually; Tailspace is not a recommended feed.
List<Post> tailspaceRssPosts(String xml) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on Object catch (e) {
    _logger.debug('Unparseable Tailspace RSS', {'error': e});
    return const [];
  }
  String childText(XmlElement item, String name) =>
      _clean(item.findElements(name).firstOrNull?.innerText);
  final List<Post> posts = [];
  for (final XmlElement item in doc.findAllElements('item')) {
    try {
      final String guid = childText(item, 'guid');
      final int? comicId = int.tryParse(
        RegExp(r'tailspace-comic-(\d+)-').firstMatch(guid)?.group(1) ?? '',
      );
      final String link = childText(item, 'link');
      if (comicId == null || link.isEmpty) continue;
      final String title = childText(
        item,
        'title',
      ).replaceFirst(RegExp(r': updated, now \d+ pages$'), '');
      final String artist = _clean(
        item.findElements('dc:creator').firstOrNull?.innerText ??
            childText(item, 'creator'),
      );
      final List<String> categories = item
          .findElements('category')
          .map((e) => _clean(e.innerText))
          .where((value) => value.isNotEmpty)
          .toList();
      final String descriptionHtml = childText(item, 'description');
      final String? cover = RegExp(
        r'https://pics\.tailspace\.com/comics/\d+/thumbnail-[^"\s]+',
      ).firstMatch(descriptionHtml)?.group(0);
      registerTailspaceComicUrl(comicId, link);
      posts.add(
        _post(
          id: comicId,
          file: cover?.replaceFirst('thumbnail-2x.jpg', 'thumbnail-3x.jpg'),
          sample: cover,
          preview: cover,
          tags: _tags(
            general: categories,
            artist: artist.isEmpty ? null : artist,
          ),
          uploaderName: artist.isEmpty ? null : artist,
          createdAt:
              _parseRssDate(childText(item, 'pubDate')) ??
              DateTime.fromMillisecondsSinceEpoch(0),
          rating: Rating.e,
          pools: [comicId],
          description: title,
          sources: [link, if (artist.isNotEmpty) tailspaceArtistUrl(artist)],
          relationships: const Relationships(
            parentId: null,
            hasChildren: true,
            hasActiveChildren: true,
            children: [],
          ),
        ),
      );
    } on Object catch (e) {
      _logger.debug('Skipping unparseable Tailspace RSS item', {'error': e});
    }
  }
  return posts;
}

User? tailspaceUserFromArtistHtml(String html, {required String username}) {
  final Document doc = parse(html);
  final String text = _clean(doc.body?.text);
  final bool named =
      text.toLowerCase().contains(username.toLowerCase()) ||
      doc.querySelectorAll('a[href]').any((a) {
        final TailspaceLink? parsed = parseTailspaceLink(
          '$tailspaceBaseUrl${a.attributes['href'] ?? ''}',
        );
        return parsed?.kind == 'artist' &&
            parsed?.username?.toLowerCase() == username.toLowerCase();
      });
  if (!named) return null;
  String? avatarUrl;
  for (final Element img in doc.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    if (src.contains('pics.tailspace.com/profile-photos/')) {
      avatarUrl = src;
      break;
    }
  }
  return User(
    id: 0,
    name: username,
    avatarId: null,
    avatarUrl: avatarUrl,
    about: const UserAbout(bio: null, comission: null),
    stats: const UserStats(
      createdAt: null,
      levelString: null,
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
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
  );
}

/// Public/own user profile from `/user/<name>.data`
/// (HAR tailspace-my-profile 2026-12-10). A signed-in
/// non-artist account has no `/artist/<name>` page (404),
/// but `/user/<name>` carries username, bio, avatar token,
/// post/comic counts and saved/liked count. Only those
/// public fields are read; account-only fields in the same
/// payload are ignored.
User? tailspaceUserFromProfileData(
  Object? payload, {
  required String username,
}) {
  Object? decoded = payload;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return null;
    }
  }
  if (decoded is List) decoded = decodeTailspaceSlots(decoded);

  Map<dynamic, dynamic>? profile;
  void visit(Object? value) {
    if (profile != null) return;
    if (value is Map) {
      if (value['user'] is Map &&
          (value.containsKey('userParam') ||
              value.containsKey('notFound') ||
              value.containsKey('savedLikedCount'))) {
        profile = value;
        return;
      }
      for (final Object? child in value.values) {
        visit(child);
        if (profile != null) return;
      }
    } else if (value is List) {
      for (final Object? child in value) {
        visit(child);
        if (profile != null) return;
      }
    }
  }

  visit(decoded);
  if (profile == null || profile!['notFound'] == true) return null;
  final Map<dynamic, dynamic> user = profile!['user'] as Map;
  final String servedName = _clean(user['username']?.toString());
  final String name = servedName.isEmpty ? username : servedName;
  if (name.toLowerCase() != username.toLowerCase()) return null;
  final String bio = _clean(user['bio']?.toString());
  final String avatarToken = _clean(user['profilePictureToken']?.toString());
  final String? avatarUrl = avatarToken.isEmpty
      ? null
      : avatarToken.startsWith('http')
      ? avatarToken
      : 'https://pics.tailspace.com/profile-photos/'
            '$avatarToken${avatarToken.contains('.') ? '' : '.jpg'}';
  int? count(Object? value) => value is num ? value.toInt() : null;
  final int? postCount = count(user['postCount']);
  final int? comicCount = count(user['comicCount']);
  final Object? created = user['createdTime'];
  return User(
    id: count(user['userId']) ?? 0,
    name: name,
    avatarId: null,
    avatarUrl: avatarUrl,
    about: UserAbout(bio: bio.isEmpty ? null : bio, comission: null),
    stats: UserStats(
      createdAt: created is DateTime ? created : null,
      levelString: null,
      favoriteCount: count(profile!['savedLikedCount']),
      postUpdateCount: null,
      postUploadCount: postCount == null && comicCount == null
          ? null
          : (postCount ?? 0) + (comicCount ?? 0),
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: comicCount,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// §1152: a hidden-session answer is usable only as a real
/// Tailspace page, never a login wall or bot check.
bool tailspaceHtmlUsable(String html) {
  final String lower = html.toLowerCase();
  return html.trim().isNotEmpty &&
      !lower.contains('just a moment') &&
      !lower.contains('verify you are human') &&
      // §1227: a login shell carries 'tailspace' too and
      // passed as usable, parsing to an empty Home; a
      // password form with no comic/browse links is the
      // wall, never content.
      !(lower.contains('type="password"') &&
          !lower.contains('/c/') &&
          !lower.contains('/browse')) &&
      (lower.contains('/c/') ||
          lower.contains('/browse') ||
          lower.contains('tailspace'));
}

/// §1152: read [url] inside the embedded web session (live
/// cookies, real browser agent), like e-hentai §1149.
/// Tailspace host only; null when no reader/unusable.
Future<String?> tailspaceHiddenDocument(
  String url, {
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  if (!isTailspaceHost(Uri.tryParse(url)?.host ?? '')) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  // §1171: seed the saved session like every other hidden
  // reading leg (§1161/§1170); unseeded it was born guest
  // on PC and could not prove the signed-in page.
  final String html = await reader(
    host: tailspaceBaseUrl,
    url: url,
    seedCookies: hiddenSeedCookies({'cookie': ?cookie}),
    // §1194: Tailspace still 404'd on PC after §1171
    // cookie seeding — its session can live in Web
    // Storage (Sheezy §1181 shape), so a cookie-only
    // seeded hidden leg still ran guest.
    seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
  );
  return tailspaceHtmlUsable(html) ? html : null;
}

/// §1171: listing routes whose 404 with a saved session is
/// the wall/session family, never a missing comic/artist:
/// Home, browse, artist gallery and liked landings. Comic
/// (`/c/…`) and post (`/artist/…/post/…`) detail 404s stay
/// honest missing-work errors.
bool tailspaceListingPath(String path) {
  final List<String> segments = Uri.tryParse(path)?.pathSegments ?? const [];
  if (segments.isEmpty) return true;
  if (segments.length == 1 &&
      (segments[0] == 'browse' || segments[0] == 'browse-posts')) {
    return true;
  }
  if (segments.length == 2 && segments[0] == 'artist') return true;
  if (segments.length >= 3 && segments[0] == 'user' && segments[2] == 'liked') {
    return true;
  }
  return false;
}

/// §1152: walled error readable enough to survive
/// friendlySourceError and fire PC auto-opener §1132,
/// instead of generic refused sign-in + only Retry
/// (Okami 2026-12-29 12:44 CST, PC after sign-in).
String tailspaceWalledError(int status, {required bool signedIn}) =>
    'Tailspace answered HTTP $status. '
    '${signedIn ? 'Your saved website session was not deleted; reconnect' : 'Reconnect'} '
    'the website session in Edit account and try again.';

String? _tailspaceCookie(
  Dio dio,
  String? cookie, {
  Map<String, String>? sessionHeaders,
}) {
  if (cookie?.isNotEmpty ?? false) return cookie;
  final String fromDio =
      '${dio.options.headers['Cookie'] ?? dio.options.headers['cookie'] ?? ''}';
  if (fromDio.isNotEmpty) return fromDio;
  // §1227 (Okami 2026-12-30 14:56 CST, PC Gallery build
  // §1190-§1221: «Tailspace sigue dando error» HTTP 404):
  // Home/browse pass the saved session as sessionHeaders
  // (identity.headers) and no explicit cookie; when the
  // Dio base headers do not carry it under either case,
  // the hidden leg seeded zero cookies and ran guest
  // despite §1194 storage seeding. The saved jar in
  // sessionHeaders is the same session — seed from it.
  for (final MapEntry<String, String> e
      in (sessionHeaders ?? const {}).entries) {
    if (e.key.toLowerCase() == 'cookie' && e.value.isNotEmpty) {
      return e.value;
    }
  }
  return null;
}

bool _tailspaceSignedIn(Dio dio, String? cookie) =>
    _tailspaceCookie(dio, cookie) != null;

Future<String?> _tailspaceHiddenLeg(
  String url,
  int status, {
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  try {
    final String? hidden = await tailspaceHiddenDocument(
      url,
      cookie: cookie,
      sessionHeaders: sessionHeaders,
    );
    _logger.info(
      'Tailspace leg=hidden '
      'outcome=${hidden != null
          ? 'ok'
          : websiteDocumentReader == null
          ? 'no-reader'
          : 'unusable'} '
      'status=$status seeded=${hiddenSeedCookies({'cookie': ?cookie}).length} '
      'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
    );
    return hidden;
  } on Object catch (error) {
    _logger.info(
      'Tailspace leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} status=$status '
      'seeded=${hiddenSeedCookies({'cookie': ?cookie}).length} '
      'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
    );
    return null;
  }
}

/// One guest HTML GET. Sequential reads only; `/api/` is
/// reserved for the user-authorised like toggle.
Future<String> tailspaceHtmlGet(
  Dio dio,
  String url, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  if (Uri.tryParse(url)?.path.startsWith('/api/') ?? false) {
    throw const TailspaceException(
      'Tailspace API paths are not used by this adapter.',
    );
  }
  // §1171 log enmienda (2026-12-29 23:39 CST): la sesión
  // guardada viaja por el scoping de Dio, no por el
  // parámetro cookie (Home/browse no lo pasan), así que la
  // siembra de la pierna oculta quedaba en cero. La cookie
  // efectiva sale de Dio cuando el parámetro no viene.
  final String? effectiveCookie = _tailspaceCookie(
    dio,
    cookie,
    sessionHeaders: sessionHeaders,
  );
  final Response response;
  try {
    response = await dio.get(
      url,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (status) => status != null && status < 500,
        // Session cookie rides only on this Tailspace request,
        // never on the shared client (other hosts resolve too).
        headers: cookie == null ? null : {'Cookie': cookie},
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status == 401 || status == 403) {
      final String? hidden = await _tailspaceHiddenLeg(
        url,
        status!,
        cookie: effectiveCookie,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null) return hidden;
      throw TailspaceException(
        tailspaceWalledError(status, signedIn: _tailspaceSignedIn(dio, effectiveCookie)),
        statusCode: status,
      );
    }
    if (status == 404 && tailspaceListingPath(Uri.tryParse(url)?.path ?? '')) {
      // §1171: signed-in Home answered 404 (Okami PC
      // 2026-12-29) and died as missing comic/artist
      // without trying the live session.
      final String? hidden = await _tailspaceHiddenLeg(
        url,
        status!,
        cookie: effectiveCookie,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null) return hidden;
      throw TailspaceException(
        tailspaceWalledError(status, signedIn: _tailspaceSignedIn(dio, effectiveCookie)),
        statusCode: status,
      );
    }
    if (status != null) throw _tailspaceStatusError(status);
    throw TailspaceException(
      'Could not reach Tailspace: ${e.message ?? e.type.name}. '
      '$tailspaceUnavailableHelp',
    );
  }
  final int status = response.statusCode ?? 200;
  if (status == 401 || status == 403) {
    // §1152: Dio jar replay walled after PC sign-in; the
    // embedded profile may still hold the live session.
    final String? hidden = await _tailspaceHiddenLeg(
      url,
      status,
      cookie: effectiveCookie,
      sessionHeaders: sessionHeaders,
    );
    if (hidden != null) return hidden;
    throw TailspaceException(
      tailspaceWalledError(status, signedIn: _tailspaceSignedIn(dio, effectiveCookie)),
      statusCode: status,
    );
  }
  if (status == 404 && tailspaceListingPath(Uri.tryParse(url)?.path ?? '')) {
    final String? hidden = await _tailspaceHiddenLeg(
      url,
      status,
      cookie: effectiveCookie,
      sessionHeaders: sessionHeaders,
    );
    if (hidden != null) return hidden;
    throw TailspaceException(
      tailspaceWalledError(status, signedIn: _tailspaceSignedIn(dio, effectiveCookie)),
      statusCode: status,
    );
  }
  if (status >= 400) throw _tailspaceStatusError(status);
  final Object? data = response.data;
  if (data is String) return data;
  throw const TailspaceException(
    'Tailspace answered with a page the app could not read. '
    'Try again later.',
  );
}

TailspaceException _tailspaceStatusError(int status) => switch (status) {
  404 => const TailspaceException(
    'Tailspace could not find that comic or artist (404).',
    statusCode: 404,
  ),
  403 => const TailspaceException(
    'Tailspace blocked this guest request (HTTP 403). Try '
    'again later or on another connection.',
    statusCode: 403,
  ),
  429 => const TailspaceException(
    'Tailspace rate-limited the guest request (HTTP 429). '
    'Wait a bit and try again.',
    statusCode: 429,
  ),
  _ => TailspaceException(
    'Tailspace answered with HTTP $status. $tailspaceUnavailableHelp',
    statusCode: status,
  ),
};

/// §508: the detail route data (`.data`), best effort: it
/// carries the real grouped tags (and comic page tokens)
/// the HTML/JSON-LD often omits. A failure never blocks the
/// HTML detail that already loaded.
Future<String?> fetchTailspaceDetailDataText(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  try {
    final Uri uri = Uri.parse(url);
    final String dataUrl = uri
        .replace(path: '${uri.path}.data', query: null, fragment: null)
        .toString();
    return await tailspaceHtmlGet(
      dio,
      dataUrl,
      cancelToken: cancelToken,
      cookie: cookie,
      sessionHeaders: sessionHeaders,
    );
  } on Object {
    return null;
  }
}

/// The one comic-detail read shared by Gallery (post client)
/// and Feeds/link resolution: detail HTML plus the comic's
/// own `.data` (the request the site itself makes opening
/// the comic) for its real tags and, when HTML serves no
/// page images, its page tokens. Gallery and Feeds must
/// never diverge here — pools loaded from Feeds but not
/// Gallery (2026-12-11).
Future<List<Post>> fetchTailspaceComicPosts(
  Dio dio,
  String url, {
  Post? listPost,
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  final String html = await tailspaceHtmlGet(
    dio,
    url,
    cancelToken: cancelToken,
    cookie: cookie,
    sessionHeaders: sessionHeaders,
  );
  final String? dataText = await fetchTailspaceDetailDataText(
    dio,
    url,
    cancelToken: cancelToken,
    cookie: cookie,
    sessionHeaders: sessionHeaders,
  );
  return tailspaceComicPostsFromDetailHtml(
    html,
    listPost: listPost,
    dataText: dataText,
  );
}

Future<Post?> fetchTailspacePostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  final TailspaceLink? parsed = parseTailspaceLink(link);
  if (parsed == null) return null;
  if (parsed.kind == 'post') {
    final String html = await tailspaceHtmlGet(
      dio,
      parsed.url,
      cancelToken: cancelToken,
      cookie: cookie,
      sessionHeaders: sessionHeaders,
    );
    final String? dataText = await fetchTailspaceDetailDataText(
      dio,
      parsed.url,
      cancelToken: cancelToken,
      cookie: cookie,
      sessionHeaders: sessionHeaders,
    );
    return tailspacePostDetailFromHtml(
      html,
      artist: parsed.username!,
      postId: parsed.postId!,
      dataText: dataText,
    );
  }
  if (parsed.kind != 'comic') return null;
  final List<Post> posts = await fetchTailspaceComicPosts(
    dio,
    parsed.url,
    cancelToken: cancelToken,
    cookie: cookie,
    sessionHeaders: sessionHeaders,
  );
  final String? pageHash = tailspaceComicPageHash(link);
  if (pageHash == null) return posts.first;
  for (final Post post in posts.skip(1)) {
    final bool matches = [post.file, post.sample, post.preview]
        .whereType<String>()
        .any((url) {
          final String name = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
          final String stem = name.contains('.')
              ? name.substring(0, name.lastIndexOf('.'))
              : name;
          return stem == pageHash || stem == '$pageHash-mini';
        });
    if (matches) return post;
  }
  throw const TailspaceException(
    'That Tailspace update page is unavailable (the comic no '
    'longer serves that page).',
  );
}

/// §336 Post Updates grid posts from the personal feed
/// payload (`browse-feed.data` page 1, `/api/get-feed-
/// paginated?page=N` after — Tailspace-only `/api/`
/// exception, HAR 2026-12-14). Comic updates paint as the
/// comic parent with the updated page as preview.
List<Post> tailspaceFeedPostsFromData(Object? payload) {
  Object? decoded = payload;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return const [];
    }
  }
  if (decoded is List) decoded = decodeTailspaceSlots(decoded);
  Map<dynamic, dynamic>? feed;
  void find(Object? value) {
    if (feed != null) return;
    if (value is Map) {
      if (value['posts'] is List &&
          (value.containsKey('hasMorePosts') ||
              value.containsKey('hasNextPage'))) {
        feed = value;
        return;
      }
      for (final Object? child in value.values) {
        find(child);
      }
    } else if (value is List) {
      for (final Object? child in value) {
        find(child);
      }
    }
  }

  find(decoded);
  if (feed == null || feed!['isLoggedIn'] == false) return const [];
  final List<Post> posts = [];
  for (final Object? raw in feed!['posts'] as List) {
    if (raw is! Map) continue;
    final Map<dynamic, dynamic> post = raw;
    final Map<dynamic, dynamic> creator = post['creator'] is Map
        ? post['creator'] as Map
        : const {};
    final String username = '${creator['username'] ?? ''}'.trim();
    final bool explicit = post['rating'] == 'explicit';
    final DateTime created =
        DateTime.tryParse('${post['releasedAt'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final List<String> tags = [
      if (post['tags'] is List)
        for (final Object? tag in post['tags'] as List)
          if (tag is Map && '${tag['name'] ?? ''}'.trim().isNotEmpty)
            tailspaceNormalizeTag('${tag['name']}'),
    ];
    final String title = '${post['title'] ?? ''}'.trim();
    final String description = tailspaceDescriptionText(post['description']);
    final Map<dynamic, dynamic>? update = post['comicUpdate'] is Map
        ? post['comicUpdate'] as Map
        : null;
    if (post['postType'] == 'comic-update' && update != null) {
      final int? comicId = update['comicId'] is num
          ? (update['comicId'] as num).toInt()
          : int.tryParse('${update['comicId'] ?? ''}');
      final String slug = '${update['comicSlug'] ?? update['comicName'] ?? ''}'
          .trim();
      final List<dynamic> pages = update['pages'] is List
          ? update['pages'] as List
          : const [];
      if (comicId == null || slug.isEmpty || pages.isEmpty) continue;
      final Map<dynamic, dynamic> page = pages.first is Map
          ? pages.first as Map
          : const {};
      final String token = '${page['token'] ?? ''}'.trim();
      if (token.isEmpty) continue;
      final bool animated = page['isAnimated'] == true;
      final String ext = animated
          ? 'jpg'
          : ('${page['fileType'] ?? 'jpg'}'.trim().isEmpty
                ? 'jpg'
                : '${page['fileType']}');
      final String image =
          'https://pics.tailspace.com/comics/$comicId/'
          '$token${animated ? '-mini' : ''}.$ext';
      final String link = '${tailspaceComicUrl(slug)}#page-$token';
      registerTailspaceComicUrl(comicId, tailspaceComicUrl(slug));
      posts.add(
        Post(
          id: comicId,
          file: image,
          sample: image,
          preview: image,
          width: 800,
          height: 1000,
          ext: ext,
          size: 0,
          variants: null,
          tags: {'general': tags},
          uploaderId: creator['userId'] is num
              ? (creator['userId'] as num).toInt()
              : 0,
          uploaderName: username.isEmpty ? null : username,
          createdAt: created,
          updatedAt: created,
          score: post['viewCount'] is num
              ? (post['viewCount'] as num).toInt()
              : 0,
          vote: null,
          isDeleted: false,
          rating: explicit ? Rating.e : Rating.q,
          favCount: post['likeCount'] is num
              ? (post['likeCount'] as num).toInt()
              : 0,
          isFavorited: post['yourLike'] == true,
          commentCount: post['commentCount'] is num
              ? (post['commentCount'] as num).toInt()
              : 0,
          description: [
            if (title.isNotEmpty) title,
            if (description.isNotEmpty) description,
          ].join('\n\n'),
          sources: [link],
          pools: [comicId],
          relationships: const Relationships(
            parentId: null,
            hasChildren: true,
            hasActiveChildren: true,
            children: [],
          ),
        ),
      );
      continue;
    }
    final int? postId = post['id'] is num
        ? (post['id'] as num).toInt()
        : int.tryParse('${post['id'] ?? ''}');
    if (postId == null || username.isEmpty) continue;
    String? image;
    int width = 800;
    int height = 1000;
    String ext = 'jpg';
    if (post['media'] is List) {
      for (final Object? media in post['media'] as List) {
        if (media is! Map) continue;
        final String token = '${media['token'] ?? ''}'.trim();
        if (token.isEmpty) continue;
        final bool animated = media['isAnimated'] == true;
        ext = animated
            ? 'jpg'
            : ('${media['fileType'] ?? 'jpg'}'.trim().isEmpty
                  ? 'jpg'
                  : '${media['fileType']}');
        image =
            'https://pics.tailspace.com/post-media/'
            '$token${animated ? '-mini' : ''}.$ext';
        if (media['widthPx'] is num) {
          width = (media['widthPx'] as num).toInt();
        }
        if (media['heightPx'] is num) {
          height = (media['heightPx'] as num).toInt();
        }
        break;
      }
    }
    final int synthetic = tailspacePostSyntheticId(postId);
    registerTailspacePostUrl(synthetic, tailspacePostUrl(username, postId));
    posts.add(
      Post(
        id: synthetic,
        file: image,
        sample: image,
        preview: image,
        width: width > 0 ? width : 800,
        height: height > 0 ? height : 1000,
        ext: ext,
        size: 0,
        variants: null,
        tags: {'general': tags},
        uploaderId: creator['userId'] is num
            ? (creator['userId'] as num).toInt()
            : 0,
        uploaderName: username,
        createdAt: created,
        updatedAt: created,
        score: post['viewCount'] is num
            ? (post['viewCount'] as num).toInt()
            : 0,
        vote: null,
        isDeleted: false,
        rating: explicit ? Rating.e : Rating.q,
        favCount: post['likeCount'] is num
            ? (post['likeCount'] as num).toInt()
            : 0,
        isFavorited: post['yourLike'] == true,
        commentCount: post['commentCount'] is num
            ? (post['commentCount'] as num).toInt()
            : 0,
        description: [
          if (title.isNotEmpty) title,
          if (description.isNotEmpty) description,
        ].join('\n\n'),
        sources: [tailspacePostUrl(username, postId)],
        pools: const [],
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: false,
          children: [],
        ),
      ),
    );
  }
  return posts;
}
