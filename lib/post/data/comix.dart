/// Comix (§995, §1001 guest fix, §1004 genres, Okami 2026-12-24 19:28 CST: «Y tambien
/// hay que meter nhentai y comix»). Manga/manhwa/manhua
/// reader, Manga/Series only. Guest reads, optional
/// website session for the account library, no API key
/// invented, no local like (Bookmarks/Status local;
/// library sync only with the saved session, HAR first).
///
/// The site's `/api/v1` is signed (`1k4.*` token) and
/// chapters/pages answer encrypted (`x-enc`); the
/// signer lives in the site's obfuscated bundle and
/// rotates. Reimplementing it here would break on
/// every redeploy, so reads let the site's own page do
/// the work: the hidden web session stands on the
/// browse/detail/reader page, its client signs and
/// decrypts, and a script reads the rendered cards,
/// chapters and page images back. Dio HTML is the
/// fallback leg (detail carries an `initial-data`
/// JSON guest). A wall answers honestly asking for a
/// sanitized HAR, never fake cards. Ratings map from
/// the site's content_rating (safe/suggestive/erotica/
/// pornographic); unknown stays questionable so NSFW
/// off never leaks mature. Hard prohibited block in
/// every surface, no unlock.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('Comix');

const String comixBaseUrl = 'https://comix.ws';

class ComixException implements Exception {
  const ComixException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Stable positive id from a key (FNV-1a), registry
/// resolves it back within the run.
int comixId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

/// A title ref: hid + slug, `/title/<hid>-<slug>`.
class ComixRef {
  const ComixRef({required this.hid, required this.slug, this.title});
  final String hid;
  final String slug;
  final String? title;
  String get path => '$hid-$slug';
  String get url => '$comixBaseUrl/title/$path';
}

final Map<int, ComixRef> _refById = {};
final Map<int, Post> _knownPosts = {};
final Map<int, String> _chapterPathById = {};

void registerComixPost(Post post, ComixRef ref) {
  _refById[post.id] = ref;
  _knownPosts[post.id] = post;
}

ComixRef? comixRefForId(int id) => _refById[id];
Post? comixKnownPost(int id) => _knownPosts[id];
String? comixChapterPathForId(int id) => _chapterPathById[id];

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// Site content_rating → app rating. Unknown stays
/// questionable: NSFW off must not leak mature.
Rating comixRating(Object? value) {
  return switch (value?.toString().trim().toLowerCase()) {
    'safe' => Rating.s,
    'suggestive' => Rating.q,
    'erotica' || 'pornographic' => Rating.e,
    _ => Rating.q,
  };
}

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(comixBaseUrl).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(comixBaseUrl).resolve(first).toString();
    }
  }
  return null;
}

bool _isContentImage(String url) {
  final String lower = url.toLowerCase();
  if (lower.contains('logo') ||
      lower.contains('avatar') ||
      lower.contains('banner') ||
      lower.contains('/ads/') ||
      lower.contains('gravatar')) {
    return false;
  }
  if (RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower)) {
    return true;
  }
  // §1001: cover CDN URLs can be extensionless.
  return lower.contains('/covers/') ||
      lower.contains('/poster') ||
      lower.contains('cover');
}

/// `/title/<hid>-<slug>` and chapter
/// `/title/<hid>-<slug>/<chapterId>-chapter-<n>`.
({ComixRef ref, String? chapter})? comixParseTitlePath(String href) {
  final Uri? uri = Uri.tryParse(
    Uri.parse(comixBaseUrl).resolve(href).toString(),
  );
  if (uri == null || !isComixHost(uri.host)) return null;
  final List<String> seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.length < 2 || seg.first != 'title') return null;
  final RegExpMatch? match = RegExp(r'^([a-z0-9]+)-(.+)$').firstMatch(seg[1]);
  if (match == null) return null;
  final ComixRef ref = ComixRef(hid: match.group(1)!, slug: match.group(2)!);
  return (ref: ref, chapter: seg.length >= 3 ? seg[2] : null);
}

Post _titlePost({
  required ComixRef ref,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? author,
  String description = '',
  Rating rating = Rating.q,
  List<int> children = const [],
}) {
  final int id = comixId('title:${ref.hid}');
  final Post post = Post(
    id: id,
    file: cover,
    sample: cover,
    preview: cover,
    width: 0,
    height: 0,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: {
      'general': [for (final String t in tags) _tag(t)],
      if (author != null && author.isNotEmpty) 'artist': [_tag(author)],
    },
    uploaderId: 0,
    uploaderName: author,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: rating,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description.isEmpty ? title : '$title\n$description',
    sources: [ref.url],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerComixPost(post, ComixRef(hid: ref.hid, slug: ref.slug, title: title));
  return post;
}

/// §1004 (Okami 2026-12-25 11:19 CST capture:
/// «Esos son los generos de comix»): the site's own
/// browse genre checkboxes, verbatim. No minor
/// category exists in the list; cards still pass
/// the hard prohibited block.
const List<String> comixGenres = [
  'Action',
  'Adult',
  'Adventure',
  'Boys Love',
  'Comedy',
  'Crime',
  'Drama',
  'Ecchi',
  'Fantasy',
  'Girls Love',
  'Harem',
  'Hentai',
  'Historical',
  'Horror',
  'Isekai',
  'Magical Girls',
  'Mature',
  'Mecha',
  'Medical',
  'Mystery',
  'Philosophical',
  'Psychological',
  'Romance',
  'Sci-Fi',
  'Slice of Life',
  'Smut',
  'Sports',
  'Superhero',
  'Thriller',
  'Tragedy',
  'Wuxia',
];

String comixGenreQuery(String genre) => 'genre:${_tag(genre)}';

String? comixGenreFromQuery(String tags) {
  for (final String word in tags.trim().split(RegExp(r'\s+'))) {
    if (!word.toLowerCase().startsWith('genre:')) continue;
    final String slug = word.substring(6).toLowerCase();
    for (final String genre in comixGenres) {
      if (_tag(genre) == slug) return genre;
    }
  }
  return null;
}

/// §1005 (Okami 2026-12-25 11:21 CST:
/// https://comix.ws/browse?genres_in=98953 «Asi es la
/// url de un tag o genero»): the real genre route is
/// browse?genres_in=<id>. Which genre 98953 is was not
/// named, so no id is assigned by guess: ids are
/// discovered from the site itself (browse links,
/// checkbox values, initial-data genre objects) and
/// cached for the session; until discovered, §1004's
/// checkbox tick stays the first-open path.
final Map<String, int> _comixGenreIds = {};

/// §1010 (Okami 2026-12-25 14:00 CST HARs de comix,
/// search-categories + detail genres): every genre id
/// verified from the site's own responses, so the
/// first open navigates browse?genres_in=<id>
/// directly, no checkbox tick. 98953 is the tag
/// Anthropomorphism, not a genre; genres_in also
/// accepts tag ids, explicit query stays as given.
const Map<String, int> comixGenreIdsHar = {
  'action': 6,
  'adult': 87264,
  'adventure': 7,
  'boys_love': 8,
  'comedy': 9,
  'crime': 10,
  'drama': 11,
  'ecchi': 87265,
  'fantasy': 12,
  'girls_love': 13,
  'harem': 40,
  'hentai': 87266,
  'historical': 14,
  'horror': 15,
  'isekai': 16,
  'magical_girls': 17,
  'mature': 87267,
  'mecha': 18,
  'medical': 19,
  'mystery': 20,
  'philosophical': 21,
  'psychological': 22,
  'romance': 23,
  'sci_fi': 24,
  'slice_of_life': 25,
  'smut': 87268,
  'sports': 26,
  'superhero': 27,
  'thriller': 28,
  'tragedy': 29,
  'wuxia': 30,
};

int? comixGenreId(String genre) =>
    _comixGenreIds[_tag(genre)] ?? comixGenreIdsHar[_tag(genre)];

void registerComixGenreIds(Map<String, int> ids) {
  ids.forEach((String label, int id) {
    for (final String genre in comixGenres) {
      if (_tag(genre) == _tag(label)) _comixGenreIds[_tag(genre)] = id;
    }
  });
}

/// Explicit id in a query: `genres_in:98953` /
/// `genre_id:98953` (the form Okami pasted).
int? comixGenreIdFromQuery(String tags) {
  final RegExpMatch? m = RegExp(
    r'(?:genres_in|genre_id):([0-9]+)',
  ).firstMatch(tags.toLowerCase());
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Discover label -> id from a browse/detail document:
/// anchors to browse?genres_in=<id> with the genre as
/// text, checkbox inputs whose value is the id beside
/// its label, and initial-data genre objects.
Map<String, int> parseComixGenreIds(String html) {
  final Document doc = parse(html);
  final Map<String, int> found = {};
  void add(String label, int? id) {
    if (id == null) return;
    for (final String genre in comixGenres) {
      if (_tag(genre) == _tag(label.trim())) found[genre] = id;
    }
  }

  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final RegExpMatch? m = RegExp(r'genres_in=([0-9]+)').firstMatch(href);
    if (m != null) add(a.text, int.tryParse(m.group(1)!));
  }
  for (final Element input in doc.querySelectorAll(
    'input[type=checkbox][value]',
  )) {
    final int? id = int.tryParse(input.attributes['value'] ?? '');
    if (id == null) continue;
    Element? node = input.parent;
    for (int i = 0; i < 3 && node != null; i++) {
      add(node.text, id);
      node = node.parent;
    }
    final String? inputId = input.attributes['id'];
    if (inputId != null) {
      final Element? label = doc.querySelector('label[for="$inputId"]');
      if (label != null) add(label.text, id);
    }
  }
  final String? initial = doc.querySelector('script#initial-data')?.text.trim();
  if (initial != null && initial.isNotEmpty) {
    try {
      void walk(Object? node, bool inGenres) {
        if (node is List) {
          for (final Object? v in node) {
            walk(v, inGenres);
          }
        } else if (node is Map) {
          if (inGenres) {
            final Object? rawId = node['id'] ?? node['genre_id'];
            final int? id = rawId is num
                ? rawId.toInt()
                : int.tryParse('${rawId ?? ''}');
            add('${node['title'] ?? node['name'] ?? ''}', id);
          }
          node.forEach((Object? k, Object? v) {
            walk(v, '$k'.toLowerCase().contains('genre'));
          });
        }
      }

      walk(jsonDecode(initial), false);
    } on Object {
      // Links/checkboxes above already read.
    }
  }
  registerComixGenreIds(found);
  return found;
}

bool _prohibited(Post post) => postIsProhibited(host: comixBaseUrl, post: post);

/// Title cards from a listing page (home/browse): anchors
/// to `/title/<hid>-<slug>` carrying a cover image.
List<Post> parseComixList(String html) {
  parseComixGenreIds(html);
  final Document doc = parse(html);
  final Map<String, Post> byHid = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final parsed = comixParseTitlePath(href);
    if (parsed == null || parsed.chapter != null) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isContentImage(cover)) continue;
    String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    if (title.isEmpty) title = parsed.ref.slug.replaceAll('-', ' ');
    final Post post = _titlePost(ref: parsed.ref, title: title, cover: cover);
    if (_prohibited(post)) continue;
    byHid.putIfAbsent(parsed.ref.hid, () => post);
  }
  // §1001 (Okami 2026-12-24 21:46 CST Android Search
  // Failed to load posts: «Comix no carga»): the guest
  // listing is an SPA shell whose cards live in the
  // initial-data JSON, not anchors, so Dio read zero.
  final String? initial = doc.querySelector('script#initial-data')?.text.trim();
  if (initial != null && initial.isNotEmpty) {
    try {
      _collectComixInitialTitles(jsonDecode(initial), byHid);
    } on Object {
      // Anchors above already read; shell JSON optional.
    }
  }
  return byHid.values.toList();
}

void _collectComixInitialTitles(Object? node, Map<String, Post> byHid) {
  if (node is List) {
    for (final Object? v in node) {
      _collectComixInitialTitles(v, byHid);
    }
    return;
  }
  if (node is! Map) return;
  final String hid = (node['hid'] ?? '').toString().trim();
  // §1010 HAR: real items carry no slug field; the
  // slug lives in url /title/<hid>-<slug>, rating is
  // contentRating and poster is {medium, large}.
  String slug = (node['slug'] ?? '').toString().trim();
  if (slug.isEmpty) {
    final parsed = comixParseTitlePath((node['url'] ?? '').toString());
    if (parsed != null) slug = parsed.ref.slug;
  }
  final String title = (node['title'] ?? '').toString().trim();
  Object? poster = node['poster'] ?? node['cover'] ?? node['thumbnail'];
  String? cover;
  if (poster is Map) {
    cover =
        (poster['large'] ??
                poster['medium'] ??
                poster['small'] ??
                poster['url'])
            ?.toString();
  } else if (poster != null) {
    cover = poster.toString();
  }
  if (hid.isNotEmpty &&
      slug.isNotEmpty &&
      title.isNotEmpty &&
      cover != null &&
      cover.isNotEmpty) {
    final String resolved = Uri.parse(comixBaseUrl).resolve(cover).toString();
    if (_isContentImage(resolved)) {
      final Post post = _titlePost(
        ref: ComixRef(hid: hid, slug: slug),
        title: title,
        cover: resolved,
        rating: comixRating(node['contentRating'] ?? node['content_rating']),
        description: (node['synopsis'] ?? '').toString(),
      );
      if (!_prohibited(post)) byHid.putIfAbsent(hid, () => post);
    }
  }
  for (final Object? v in node.values) {
    _collectComixInitialTitles(v, byHid);
  }
}

/// Cards the hidden page script read from the rendered
/// DOM (the site's own client signed/decrypted).
List<Post> parseComixDomCards(Object? decoded) {
  // §1005: the genre script posts {cards, genreIds}.
  if (decoded is Map) {
    final Object? ids = decoded['genreIds'];
    if (ids is Map) {
      registerComixGenreIds(
        {
          for (final MapEntry<dynamic, dynamic> e in ids.entries)
            '${e.key}': int.tryParse('${e.value}') ?? 0,
        }..removeWhere((String k, int v) => v <= 0),
      );
    }
    decoded = decoded['cards'];
  }
  if (decoded is! List) return const [];
  final Map<String, Post> byHid = {};
  for (final Object? row in decoded) {
    if (row is! Map) continue;
    final String href = row['href']?.toString() ?? '';
    final parsed = comixParseTitlePath(href);
    if (parsed == null || parsed.chapter != null) continue;
    final String cover = row['cover']?.toString() ?? '';
    if (cover.isEmpty || !_isContentImage(cover)) continue;
    final String title = row['title']?.toString().trim() ?? '';
    final Post post = _titlePost(
      ref: parsed.ref,
      title: title.isEmpty ? parsed.ref.slug.replaceAll('-', ' ') : title,
      cover: Uri.parse(comixBaseUrl).resolve(cover).toString(),
      rating: comixRating(row['rating']),
    );
    if (_prohibited(post)) continue;
    byHid.putIfAbsent(parsed.ref.hid, () => post);
  }
  return byHid.values.toList();
}

/// Detail: `initial-data` JSON (title, poster, genres,
/// authors, rating) plus chapter anchors in the render.
({Post post, List<Post> chapters}) parseComixDetail(String html, ComixRef ref) {
  final Document doc = parse(html);
  String title = ref.title ?? ref.slug.replaceAll('-', ' ');
  String? cover;
  String description = '';
  String? author;
  final List<String> tags = [];
  Rating rating = Rating.q;
  final Map<String, String> _detailChapterUrls = {};

  final String? initial = doc.querySelector('script#initial-data')?.text.trim();
  if (initial != null && initial.isNotEmpty) {
    try {
      final Object? decoded = jsonDecode(initial);
      // §1010 HAR: queries["manga","detail",<hid>] is
      // the real detail (genres/tags/authors objects);
      // recommended items also match title+poster.
      Map? detail;
      if (decoded is Map && decoded['queries'] is Map) {
        for (final MapEntry<dynamic, dynamic> e
            in (decoded['queries'] as Map).entries) {
          if ('${e.key}'.contains('"detail"') && e.value is Map) {
            detail = e.value as Map;
          }
        }
      }
      detail ??= _findDetailMap(decoded);
      if (detail != null) {
        title = detail['title']?.toString().trim().isNotEmpty == true
            ? detail['title'].toString().trim()
            : title;
        description = detail['synopsis']?.toString() ?? '';
        for (final String key in ['firstChapterUrl', 'latestChapterUrl']) {
          final String? value = detail[key]?.toString();
          if (value != null && value.isNotEmpty) {
            _detailChapterUrls[key] = value;
          }
        }
        final Object? genreList = detail['genres'];
        if (genreList is List) {
          registerComixGenreIds({
            for (final Object? g in genreList)
              if (g is Map && g['id'] is num)
                '${g['title'] ?? g['label'] ?? ''}': (g['id'] as num).toInt(),
          });
        }
        rating = comixRating(
          detail['content_rating'] ?? detail['contentRating'],
        );
        final Object? poster = detail['poster'];
        if (poster is Map) {
          cover =
              poster['large']?.toString() ??
              poster['medium']?.toString() ??
              poster['small']?.toString();
        } else if (poster is String) {
          cover = poster;
        }
        if (cover != null && cover.isNotEmpty) {
          cover = Uri.parse(comixBaseUrl).resolve(cover).toString();
        }
        for (final String key in [
          'genres',
          'formats',
          'demographics',
          'themes',
          'tags',
        ]) {
          final Object? list = detail[key];
          if (list is List) {
            for (final Object? item in list) {
              final String label = item is Map
                  ? (item['title'] ?? item['name'] ?? item['label'] ?? '')
                        .toString()
                  : item.toString();
              if (label.trim().isNotEmpty && !tags.contains(label)) {
                tags.add(label);
              }
            }
          }
        }
        for (final String key in ['authors', 'artists']) {
          final Object? list = detail[key];
          if (list is List && list.isNotEmpty) {
            final Object? first = list.first;
            author ??= first is Map
                ? (first['name'] ?? first['title'])?.toString()
                : first.toString();
          }
        }
      }
    } on Object {
      // Fall through to the rendered anchors below.
    }
  }

  final Map<String, Post> byChapter = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final parsed = comixParseTitlePath(href);
    if (parsed == null || parsed.chapter == null || parsed.ref.hid != ref.hid) {
      continue;
    }
    final String chapter = parsed.chapter!;
    final RegExpMatch? num = RegExp(
      r'chapter-([0-9]+(?:\.[0-9]+)?)',
    ).firstMatch(chapter);
    final String label = num == null
        ? a.text.trim()
        : 'Chapter ${num.group(1)}';
    final int id = comixId('chapter:${ref.hid}:$chapter');
    _chapterPathById[id] = chapter;
    final Post post = Post(
      id: id,
      file: cover,
      sample: cover,
      preview: cover,
      width: 0,
      height: 0,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: {
        'general': [for (final String t in tags) _tag(t)],
        if (author != null) 'artist': [_tag(author)],
      },
      uploaderId: 0,
      uploaderName: author,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: rating,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '$title — $label',
      sources: ['${ref.url}/$chapter'],
      pools: [comixId('title:${ref.hid}')],
      relationships: Relationships(
        parentId: comixId('title:${ref.hid}'),
        hasChildren: false,
        hasActiveChildren: false,
        children: const [],
      ),
    );
    registerComixPost(post, ref);
    byChapter.putIfAbsent(chapter, () => post);
  }
  // §1010 HAR: detail carries firstChapterUrl /
  // latestChapterUrl even when chapter anchors are
  // not rendered yet (chapters API is x-enc).
  for (final String key in ['firstChapterUrl', 'latestChapterUrl']) {
    final String? href = _detailChapterUrls[key];
    if (href == null) continue;
    final parsed = comixParseTitlePath(href);
    if (parsed == null || parsed.chapter == null) continue;
    if (byChapter.containsKey(parsed.chapter)) continue;
    final String chapter = parsed.chapter!;
    final RegExpMatch? num = RegExp(
      r'chapter-([0-9]+(?:\.[0-9]+)?)',
    ).firstMatch(chapter);
    final int id = comixId('chapter:${ref.hid}:$chapter');
    _chapterPathById[id] = chapter;
    byChapter[chapter] = Post(
      id: id,
      file: cover,
      sample: cover,
      preview: cover,
      width: 0,
      height: 0,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: {
        'general': [for (final String t in tags) _tag(t)],
        if (author != null) 'artist': [_tag(author)],
      },
      uploaderId: 0,
      uploaderName: author,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: rating,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description:
          '$title — ${num == null ? chapter : 'Chapter ${num.group(1)}'}',
      sources: ['${ref.url}/$chapter'],
      pools: [comixId('title:${ref.hid}')],
      relationships: Relationships(
        parentId: comixId('title:${ref.hid}'),
        hasChildren: false,
        hasActiveChildren: false,
        children: const [],
      ),
    );
    registerComixPost(byChapter[chapter]!, ref);
  }
  final List<Post> chapters = byChapter.values.toList();
  final Post post = _titlePost(
    ref: ref,
    title: title,
    cover: cover,
    tags: tags,
    author: author,
    description: description,
    rating: rating,
    children: [for (final Post c in chapters) c.id],
  );
  return (post: post, chapters: chapters);
}

Map? _findDetailMap(Object? node) {
  if (node is Map) {
    if (node.containsKey('title') &&
        (node.containsKey('poster') || node.containsKey('synopsis'))) {
      return node;
    }
    for (final Object? value in node.values) {
      final Map? found = _findDetailMap(value);
      if (found != null) return found;
    }
  } else if (node is List) {
    for (final Object? value in node) {
      final Map? found = _findDetailMap(value);
      if (found != null) return found;
    }
  }
  return null;
}

/// Reader pages from rendered HTML (hidden page after
/// the site's client decrypted the chapter payload).
List<Post> parseComixReader(
  String html, {
  required ComixRef ref,
  required String chapter,
  Rating rating = Rating.q,
}) {
  final Document doc = parse(html);
  final List<String> images = [];
  for (final Element img in doc.querySelectorAll('img')) {
    final String? url = _imgUrl(img);
    if (url == null || !_isContentImage(url) || images.contains(url)) {
      continue;
    }
    // Covers/thumbnails are small variants; reader pages
    // are the large images the chapter rendered.
    if (url.contains('/covers/') ||
        url.contains('/avatars/') ||
        url.contains('@280')) {
      continue;
    }
    images.add(url);
  }
  return [
    for (int i = 0; i < images.length; i++)
      Post(
        id: comixId('page:${ref.hid}:$chapter:${i + 1}'),
        file: images[i],
        sample: images[i],
        preview: images[i],
        width: 0,
        height: 0,
        ext: 'webp',
        size: 0,
        variants: null,
        tags: const {},
        uploaderId: 0,
        uploaderName: null,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: rating,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: 'Página ${i + 1}',
        sources: ['${ref.url}/$chapter'],
        pools: [comixId('title:${ref.hid}')],
        relationships: Relationships(
          parentId: comixId('chapter:${ref.hid}:$chapter'),
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required') ||
      lower.contains('missing token');
}

const String _wallMessage =
    'Comix respondió con comprobación de Cloudflare o '
    'token. Reconecta la sesión web en Editar cuenta y '
    'confirma con la palomita, luego reintenta. Si '
    'sigue, hace falta un HAR sanitizado de Home, '
    'browse página 2, detalle y lector.';

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      _logger.info('Comix leg outcome=wall');
      throw const ComixException(_wallMessage);
    }
    return html;
  } on DioException catch (e) {
    _logger.info('Comix leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const ComixException(_wallMessage);
    }
    rethrow;
  }
}

/// Listing route: empty = Home, plain words = browse
/// keyword, `order:score` = browse (popular order is
/// the site's own; no sort invented). §1005: a genre
/// with a discovered/explicit id uses the real
/// browse?genres_in=<id> route Okami pasted; an
/// undiscovered genre keeps the §1004 keyword fallback
/// for Dio while the hidden page ticks its checkbox
/// and harvests the id.
/// §1005 update (Okami 2026-12-25 11:22 CST:
/// browse?genres_in=98953&content_rating=safe,
/// suggestive,erotica,pornographic «Y asi se ve con
/// el contenido nsfw activado»): NSFW on carries all
/// four ratings, NSFW off only safe,suggestive.
String comixContentRating({bool? nsfwHidden}) =>
    (nsfwHidden ?? nsfwHiddenSwitch.value)
    ? 'safe,suggestive'
    : 'safe,suggestive,erotica,pornographic';

String comixListUrl(String tags, int page, {bool? nsfwHidden}) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  bool hot = false;
  int? genreId = comixGenreIdFromQuery(tags);
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('genre:')) {
      // §1004: keyword fallback on the real browse
      // route; the hidden page ticks the site's own
      // genre checkbox first (comixGenreScript).
      final String? genre = comixGenreFromQuery(word);
      if (genre != null) {
        genreId ??= comixGenreId(genre);
        if (genreId == null) text.add(genre);
      }
    } else if (lower == 'order:score' || lower == 'order:popular') {
      hot = true;
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  if (text.isEmpty && !hot && genreId == null && page <= 1) {
    return '$comixBaseUrl/';
  }
  final Map<String, String> query = {
    if (genreId != null) 'genres_in': '$genreId',
    if (genreId != null)
      'content_rating': comixContentRating(nsfwHidden: nsfwHidden),
    if (text.isNotEmpty) 'keyword': text.join(' '),
    if (page > 1) 'page': '$page',
  };
  final String qs = query.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}='
            '${Uri.encodeQueryComponent(e.value).replaceAll('%2C', ',')}',
      )
      .join('&');
  return qs.isEmpty ? '$comixBaseUrl/browse' : '$comixBaseUrl/browse?$qs';
}

/// Script for the hidden page: wait for the site's own
/// client to render cards, then read them back. The
/// site signs/decrypts; nothing is forged here.
String comixDomCardsScript() => r'''
(function(){
  var deadline = Date.now() + 18000;
  var read = function(){
    var seen = {}, cards = [];
    document.querySelectorAll('a[href*="/title/"]').forEach(function(a){
      var href = a.href || a.getAttribute('href') || '';
      // §1001: rendered anchors carry absolute URLs;
      // the old ^/title test discarded every card.
      if (!/\/title\/[a-z0-9]+-[^\/?#]+\/?(\?[^#]*)?$/.test(href)) return;
      if (seen[href]) return;
      var img = a.querySelector('img');
      var cover = img ? (img.currentSrc || img.src || img.getAttribute('data-src') || img.getAttribute('data-lazy-src') || '') : '';
      if (!cover) return;
      seen[href] = true;
      cards.push({
        href: href,
        cover: cover,
        title: (a.getAttribute('title') || (img && img.alt) ||
          a.textContent || '').trim()
      });
    });
    return cards;
  };
  var poll = function(){
    var cards = read();
    if (cards.length || Date.now() > deadline) {
      post(JSON.stringify(cards));
      return;
    }
    setTimeout(poll, 600);
  };
  poll();
})();
''';

/// Script for the hidden reader page: wait for page
/// images the site's client decrypted, read them back.
String comixDomReaderScript() => r'''
(function(){
  var deadline = Date.now() + 20000;
  var read = function(){
    var seen = {}, pages = [];
    document.querySelectorAll('img').forEach(function(img){
      var url = img.currentSrc || img.src || '';
      if (!url || url.indexOf('data:') === 0) return;
      if (url.indexOf('/covers/') >= 0) return;
      if (url.indexOf('/avatars/') >= 0) return;
      if (!/\.(jpe?g|png|webp|gif|avif)(\?|$)/i.test(url)) return;
      if (seen[url]) return;
      seen[url] = true;
      pages.push(url);
    });
    return pages;
  };
  var poll = function(){
    var pages = read();
    if (pages.length >= 3 || Date.now() > deadline) {
      post(JSON.stringify(pages));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
''';

/// §1004: tick the site's own genre checkbox on
/// /browse (label text verbatim from Okami's
/// capture), let its client sign/filter, then read
/// the rendered cards. No genre route invented.
String comixGenreScript(String genre) => comixDomCardsScript()
    .replaceFirst(
      'post(JSON.stringify(cards));',
      'var genreIds = {};'
          'document.querySelectorAll("a[href*=genres_in]")'
          '.forEach(function(a){'
          'var m = /genres_in=([0-9]+)/.exec(a.href || "");'
          'if (m) genreIds[(a.textContent || "").trim()] = m[1]; });'
          'document.querySelectorAll("input[type=checkbox][value]")'
          '.forEach(function(box){'
          'if (!/^[0-9]+\$/.test(box.value)) return;'
          'var node = box.parentElement;'
          'for (var i = 0; i < 3 && node; i++) {'
          'genreIds[(node.textContent || "").trim()] = box.value;'
          'node = node.parentElement; } });'
          'post(JSON.stringify({cards: cards, genreIds: genreIds}));',
    )
    .replaceFirst(
      'var deadline',
      'var genre = ${jsonEncode(genre)};'
          'var ticked = false;'
          'document.querySelectorAll("label,button,span,div")'
          '.forEach(function(el){'
          'if (ticked) return;'
          'if ((el.textContent || "").trim() === genre) {'
          'var box = el.querySelector("input[type=checkbox]") ||'
          ' (el.htmlFor && document.getElementById(el.htmlFor));'
          '(box || el).click(); ticked = true; }});'
          'var deadline',
    );

Future<List<Post>> comixSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final String url = comixListUrl(tags, page);
  final String? genre = page <= 1 ? comixGenreFromQuery(tags) : null;
  // §1005: discovered/explicit id navigates the real
  // browse?genres_in=<id> route directly, any page.
  final int? genreId =
      comixGenreIdFromQuery(tags) ??
      (genre == null ? null : comixGenreId(genre));
  // Hidden page first: its client signs the API itself.
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner != null) {
    try {
      final String text = await runner(
        pageUrl: genre == null || genreId != null
            ? url
            : '$comixBaseUrl/browse',
        script: genre == null || genreId != null
            ? comixDomCardsScript()
            : comixGenreScript(genre),
      ).timeout(const Duration(seconds: 25));
      final List<Post> posts = parseComixDomCards(jsonDecode(text));
      _logger.info(
        'Comix leg leg=hidden outcome=${posts.isEmpty ? 'empty' : 'ok'} '
        'page=$page posts=${posts.length} genre=${genre ?? 'none'} '
        'genreId=${genreId == null ? 'none' : 'present'}',
      );
      if (posts.isNotEmpty) return posts;
    } on Object {
      _logger.info('Comix leg leg=hidden outcome=error page=$page');
    }
  }
  final String html = await _fetchHtml(dio, url, cancelToken: cancelToken);
  final List<Post> posts = parseComixList(html);
  _logger.info(
    'Comix leg leg=dio outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  if (posts.isEmpty && page <= 1) {
    throw const ComixException(_wallMessage);
  }
  return posts;
}

Future<({Post post, List<Post> chapters})> comixDetail(
  Dio dio,
  ComixRef ref, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(dio, ref.url, cancelToken: cancelToken);
  final detail = parseComixDetail(html, ref);
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('Comix leg outcome=detail chapters=${detail.chapters.length}');
  return detail;
}

Future<List<Post>> comixReaderPages(
  Dio dio, {
  required ComixRef ref,
  required String chapter,
  Rating rating = Rating.q,
  CancelToken? cancelToken,
}) async {
  final String url = '${ref.url}/$chapter';
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner != null) {
    try {
      final String text = await runner(
        pageUrl: url,
        script: comixDomReaderScript(),
      ).timeout(const Duration(seconds: 28));
      final Object? decoded = jsonDecode(text);
      if (decoded is List && decoded.isNotEmpty) {
        final List<Post> pages = parseComixReader(
          [for (final Object? u in decoded) '<img src="$u">'].join(),
          ref: ref,
          chapter: chapter,
          rating: rating,
        );
        _logger.info(
          'Comix leg leg=hidden outcome=reader pages=${pages.length}',
        );
        if (pages.isNotEmpty) return pages;
      }
    } on Object {
      _logger.info('Comix leg leg=hidden outcome=reader-error');
    }
  }
  final String html = await _fetchHtml(dio, url, cancelToken: cancelToken);
  final List<Post> pages = parseComixReader(
    html,
    ref: ref,
    chapter: chapter,
    rating: rating,
  );
  _logger.info('Comix leg leg=dio outcome=reader pages=${pages.length}');
  if (pages.isEmpty) {
    throw const ComixException(_wallMessage);
  }
  return pages;
}
