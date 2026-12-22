import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// §694 ToonKotsu (Okami 2026-12-18): https://toonkotsu.com
/// manga/manhwa/manhua reader, Gallery alternative to
/// MangaDex. Verified guest 2026-12-18: home, a manga
/// page (`/manga/<code>`, chapter list, content rating)
/// and a chapter page (`/read/<code>~x~<token>~ch<n>`)
/// all load without an account; registering only unlocks
/// extras, so sign-in is the optional manual website
/// session and there is no API key to ask for. The site
/// is a SvelteKit frontend over a JSON API (public plugin
/// documentation, 2026-12): `GET /cdn/v1/search?q=&limit=
/// &page=`, `GET /cdn/v1/series/<hid|code>` (every
/// chapter in one response), `GET /api/manga/chapter/
/// <chapterId>` for pages, covers under
/// `img.toonkotsu.com/api/cover/<code>/…`. Page blobs may
/// be AES-256-CTR encrypted (`/cdn/e/<token>.bin`, each
/// page entry carries base64url key `k` + nonce `n`, the
/// counter is nonce + eight zero bytes — the site
/// reader's own construction); pages without `k`/`n` are
/// served as-is. The API answered 403 (Cloudflare) from
/// the build VM with a non-browser agent, so field
/// parsing below is defensive (several known aliases per
/// field) and the real shapes are proven on the tablet;
/// a wall answers honestly and waits for a HAR. Manga
/// are pools, chapters pool posts, pages reader
/// children, scanlation group credited. Read-only, out
/// of Submit, no heart/votes. Ratings map Safe->s,
/// Suggestive->q, Erotica/adult->e, unknown->q (never
/// assumed safe); NSFW off drops explicit, and the
/// shared prohibited filter hard-blocks sexual-minor
/// signals like MangaDex.
const String toonkotsuBaseUrl = 'https://toonkotsu.com';

const String toonkotsuUserAgent = 'FluffyHoofs/1.0 (by okamiarata)';

class ToonkotsuException implements Exception {
  const ToonkotsuException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Honest message for a failed ToonKotsu read.
/// §925 (Okami 2026-12-22 11:49 CST, §923–§924
/// phone, Gallery All: «Toonkotsu no me carga» +
/// log 403 /api/latest, /latest, /api/browse): only
/// ask for sign-in when there is really no saved
/// session; with one saved the refusal is the bot
/// check/session, and the fix is Reconnect, not a
/// first sign-in.
String toonkotsuErrorMessage(int? status, {bool hasSession = false}) {
  if (status == 403 || status == 401) {
    // §737: guest can hit the bot check for real
    // (Okami 2026-12-19 20:34 CST); never promise guest
    // browsing that then fails — push to the website
    // session, which the reads then carry (§736).
    if (hasSession) {
      return 'ToonKotsu refused the request (bot check) '
          'even with your saved session. Reconnect the '
          'website session (Edit account) and try again.';
    }
    return 'ToonKotsu refused the request (bot check). '
        'Guest browsing is being challenged right now: '
        'sign in on toonkotsu.com inside the app (Edit '
        'account) and try again.';
  }
  if (status == 429 || status == 503) {
    return 'ToonKotsu is rate-limiting or busy right '
        'now. Wait a moment and try again.';
  }
  if (status == 404) {
    return 'That ToonKotsu manga or chapter was not '
        'found. It may have been removed.';
  }
  return 'ToonKotsu did not answer'
      '${status == null ? '' : ' (HTTP $status)'}. '
      'Check your connection and try again.';
}

int _fnv(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x3fffffff;
  }
  return hash == 0 ? 1 : hash;
}

int toonkotsuMangaPostId(String code) => _fnv('toonkotsu/manga/$code');
int toonkotsuPoolId(String code) => _fnv('toonkotsu/pool/$code');

/// §703: one chapter as its own pool (pages are the pool
/// posts), inside the manga folder's volume folders —
/// same Creator/Fiction Comics nesting as MangaDex.
int toonkotsuChapterPoolId(String chapterKey) =>
    _fnv('toonkotsu/chapter-pool/$chapterKey');
int toonkotsuChapterPostId(String chapterKey) =>
    _fnv('toonkotsu/chapter/$chapterKey');
int toonkotsuPagePostId(String chapterKey, int page) =>
    _fnv('toonkotsu/chapter/$chapterKey/page/$page');
int toonkotsuAuthorUserId(String name) =>
    _fnv('toonkotsu/author/${name.toLowerCase()}');

/// What a synthetic ToonKotsu id points at, remembered
/// from search/pool/link parsing this run. Only public
/// references live here, never session state.
class ToonkotsuRef {
  const ToonkotsuRef({
    required this.kind,
    required this.code,
    this.chapterId,
    this.readSlug,
    this.page,
    this.title,
    this.cover,
    this.author,
    this.rating = Rating.q,
    this.chapterLabel,
    this.group,
  });

  /// manga | pool | chapter | page
  final String kind;

  /// Series code from `/manga/<code>` (or hid).
  final String code;
  final String? chapterId;

  /// Full `/read/<slug>` segment from a pasted link.
  final String? readSlug;
  final int? page;
  final String? title;
  final String? cover;
  final String? author;
  final Rating rating;
  final String? chapterLabel;
  final String? group;

  String get chapterKey => chapterId ?? readSlug ?? code;

  ToonkotsuRef copyWith({String? chapterId, String? chapterLabel}) =>
      ToonkotsuRef(
        kind: kind,
        code: code,
        chapterId: chapterId ?? this.chapterId,
        readSlug: readSlug,
        page: page,
        title: title,
        cover: cover,
        author: author,
        rating: rating,
        chapterLabel: chapterLabel ?? this.chapterLabel,
        group: group,
      );
}

final Map<int, ToonkotsuRef> _toonkotsuRefs = {};
final Map<int, Post> _toonkotsuKnownPosts = {};

void registerToonkotsuRef(int appId, ToonkotsuRef ref) {
  if (_toonkotsuRefs.length > 8000 && !_toonkotsuRefs.containsKey(appId)) {
    _toonkotsuRefs.remove(_toonkotsuRefs.keys.first);
  }
  _toonkotsuRefs[appId] = ref;
}

ToonkotsuRef? toonkotsuRefForId(int appId) => _toonkotsuRefs[appId];

void registerToonkotsuKnownPost(Post post) {
  if (_toonkotsuKnownPosts.length > 4000 &&
      !_toonkotsuKnownPosts.containsKey(post.id)) {
    _toonkotsuKnownPosts.remove(_toonkotsuKnownPosts.keys.first);
  }
  _toonkotsuKnownPosts[post.id] = post;
}

Post? toonkotsuKnownPost(int appId) => _toonkotsuKnownPosts[appId];

String toonkotsuMangaUrl(String code) => '$toonkotsuBaseUrl/manga/$code';

/// Cover served by the image host for a series code
/// (verified guest 2026-12-18: any filename segment
/// answers the cover, `s` picks the size).
String toonkotsuCoverUrl(String code, {int size = 512}) =>
    'https://img.toonkotsu.com/api/cover/$code/cover.jpg?s=$size';

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Map<String, dynamic>> _maps(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (item is Map) _map(item),
];

String? _string(Object? value) {
  if (value == null) return null;
  final String text = '$value'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

/// First present string among [keys] (API field aliases).
String? _pick(Map<String, dynamic> row, List<String> keys) {
  for (final String key in keys) {
    final String? value = _string(row[key]);
    if (value != null) return value;
  }
  return null;
}

List<String> _names(Object? value) {
  final List<String> out = [];
  void add(String? name) {
    if (name != null && !out.contains(name)) out.add(name);
  }

  if (value is String) {
    for (final String part in value.split(',')) {
      add(_string(part));
    }
  } else if (value is List) {
    for (final Object? item in value) {
      if (item is Map) {
        add(_pick(_map(item), const ['name', 'title', 'label']));
      } else {
        add(_string(item));
      }
    }
  } else if (value is Map) {
    add(_pick(_map(value), const ['name', 'title', 'label']));
  }
  return out;
}

String toonkotsuTag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

DateTime _date(Object? value) {
  if (value is num) {
    final int ms = value > 100000000000
        ? value.round()
        : (value * 1000).round();
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }
  return DateTime.tryParse(_string(value) ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

Rating toonkotsuRating(Object? raw) =>
    switch ((_string(raw) ?? '').toLowerCase()) {
      'safe' || 's' || 'everyone' || 'all ages' => Rating.s,
      'suggestive' || 'q' || 'questionable' || 'teen' => Rating.q,
      'erotica' ||
      'pornographic' ||
      'explicit' ||
      'adult' ||
      'mature' ||
      'nsfw' ||
      'e' => Rating.e,
      _ => Rating.q,
    };

String? _coverOf(Map<String, dynamic> row, String code) {
  for (final String key in const [
    'cover',
    'coverUrl',
    'cover_url',
    'image',
    'thumbnail',
    'thumb',
    'poster',
  ]) {
    final Object? value = row[key];
    final String? url = value is Map
        ? _pick(_map(value), const ['url', 'src', 'path'])
        : _string(value);
    if (url != null) {
      if (url.startsWith('http')) return url;
      if (url.startsWith('/')) return '$toonkotsuBaseUrl$url';
      // §702 HAR: cover is a bare filename under
      // /api/cover/<code>/<file>.
      return 'https://img.toonkotsu.com/api/cover/$code/$url?s=512';
    }
  }
  // §823 (Okami 2026-12-20 15:29 CST: Home tiles
  // empty): rows without a cover field painted blank
  // tiles. The image host serves a cover by series
  // code alone (verified for `w…` codes); ask for it
  // for every code instead of leaving the tile empty.
  return toonkotsuCoverUrl(code);
}

String _codeOf(Map<String, dynamic> row) =>
    _pick(row, const ['code', 'hid', 'slug', 'id', 'seriesId']) ?? '';

/// Rows of a search answer: a bare list, or a map
/// wrapping one (`results`/`items`/`data`/`series`).
List<Map<String, dynamic>> toonkotsuSearchRows(Object? data) {
  final Object? rows = switch (data) {
    List() => data,
    Map() =>
      data['results'] ??
          data['items'] ??
          data['data'] ??
          data['series'] ??
          data['manga'],
    _ => null,
  };
  return _maps(rows);
}

/// One manga as a Gallery post (cover + description);
/// its chapters live in its pool.
Post? toonkotsuPostFromSeries(Map<String, dynamic> row) {
  final String code = _codeOf(row);
  if (code.isEmpty) return null;
  final String title =
      _pick(row, const ['title', 'name', 'englishTitle']) ?? code;
  final String? cover = _coverOf(row, code);
  final List<String> authors = [
    ..._names(row['authors'] ?? row['author']),
    ..._names(row['artists'] ?? row['artist']),
  ];
  // §702 HAR browse rows: adult/porn flags, suggestive
  // flag; numeric `rating` is the score, never content.
  final Rating rating = (row['adult'] == true || row['porn'] == true)
      ? Rating.e
      : toonkotsuRating(
          row['contentRating'] ??
              row['content_rating'] ??
              (row['suggestive'] == true ? 'suggestive' : null),
        );
  final Map<String, List<String>> tags = {
    'general': ['toonkotsu'],
  };
  void add(String category, String raw) {
    final String tag = toonkotsuTag(raw);
    if (tag.isEmpty) return;
    final List<String> list = tags.putIfAbsent(category, () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  for (final String genre in [
    ..._names(row['genres'] ?? row['genre']),
    ..._names(row['tags']),
    ..._names(row['tagNames']),
    ..._names(row['themes']),
  ]) {
    add('general', genre);
  }
  for (final String author in authors) {
    add('artist', author);
  }
  final String? type = _pick(row, const ['type', 'format', 'origin']);
  if (type != null) add('general', type);
  final String? status = _pick(row, const ['status']);
  if (status != null) add('general', status);
  final String description =
      _pick(row, const ['description', 'synopsis', 'summary']) ?? '';
  final num? score = row['score'] is num
      ? row['score'] as num
      : row['rating'] is num
      ? (row['rating'] as num) * 10
      : num.tryParse('${row['score'] ?? ''}');
  registerToonkotsuRef(
    toonkotsuMangaPostId(code),
    ToonkotsuRef(
      kind: 'manga',
      code: code,
      title: title,
      cover: cover,
      author: authors.firstOrNull,
      rating: rating,
    ),
  );
  registerToonkotsuRef(
    toonkotsuPoolId(code),
    ToonkotsuRef(
      kind: 'pool',
      code: code,
      title: title,
      cover: cover,
      author: authors.firstOrNull,
      rating: rating,
    ),
  );
  return Post(
    id: toonkotsuMangaPostId(code),
    file: cover,
    sample: cover,
    preview: cover,
    width: 600,
    height: 900,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: authors.isEmpty ? 0 : toonkotsuAuthorUserId(authors.first),
    uploaderName: authors.firstOrNull,
    createdAt: _date(row['createdAt'] ?? row['added'] ?? row['addedAt']),
    updatedAt: _date(
      row['updatedAt'] ?? row['lastChapterAt'] ?? row['updated'],
    ),
    score: score?.round() ?? 0,
    vote: null,
    isDeleted: false,
    rating: rating,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      title,
      if (authors.isNotEmpty) 'By ${authors.join(', ')}',
      if (description.isNotEmpty) description,
      'Source: ToonKotsu',
    ].join('\n\n'),
    sources: [toonkotsuMangaUrl(code)],
    pools: [toonkotsuPoolId(code)],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// Series detail answer split into the series row and
/// its chapter rows (flat, or wrapped under
/// `series`/`data` with `chapters`/`uploads`).
({Map<String, dynamic> series, List<Map<String, dynamic>> chapters})
toonkotsuSeriesParts(Object? data) {
  final Map<String, dynamic> root = _map(data);
  Map<String, dynamic> series = root;
  for (final String key in const ['series', 'data', 'manga']) {
    final Map<String, dynamic> inner = _map(root[key]);
    if (inner.isNotEmpty && _codeOf(inner).isNotEmpty) {
      series = {...inner, ...root}..remove(key);
      break;
    }
  }
  List<Map<String, dynamic>> chapters = _maps(
    root['chapters'] ?? root['uploads'] ?? series['chapters'],
  );
  if (chapters.isEmpty) {
    chapters = _maps(_map(root['series'])['chapters']);
  }
  return (series: series, chapters: chapters);
}

double? _chapterNumber(Map<String, dynamic> row) {
  final Object? raw =
      row['number'] ?? row['chapter'] ?? row['chapterNumber'] ?? row['num'];
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}');
}

String _numberText(double? number) {
  if (number == null) return '';
  return number == number.roundToDouble() ? '${number.round()}' : '$number';
}

String toonkotsuChapterLabel(Map<String, dynamic> row) {
  final String? volume = _pick(row, const ['volume', 'vol']);
  final double? number = _chapterNumber(row);
  final String? title = _pick(row, const ['title', 'name']);
  return [
    if (volume != null) 'Vol. $volume',
    if (number != null) 'Chapter ${_numberText(number)}' else 'Oneshot',
    if (title != null && !title.toLowerCase().startsWith('ch')) title,
  ].join(' — ');
}

/// Chapters of one series in reading order, one entry
/// per volume+chapter (first upload wins, its group
/// credited — the site's primary upload).
List<Post> toonkotsuChapterPosts(
  List<Map<String, dynamic>> rows, {
  required Post manga,
  required String code,
}) {
  final List<Map<String, dynamic>> sorted = [...rows]
    ..sort((a, b) {
      // Volume only orders when both uploads carry one;
      // a missing volume must not jump ahead of chapter
      // numbers.
      final double? va = double.tryParse('${a['volume'] ?? a['vol'] ?? ''}');
      final double? vb = double.tryParse('${b['volume'] ?? b['vol'] ?? ''}');
      if (va != null && vb != null && va != vb) return va.compareTo(vb);
      final double na = _chapterNumber(a) ?? 0;
      final double nb = _chapterNumber(b) ?? 0;
      if (na != nb) return na.compareTo(nb);
      return _date(
        a['publishedAt'] ?? a['createdAt'] ?? a['date'],
      ).compareTo(_date(b['publishedAt'] ?? b['createdAt'] ?? b['date']));
    });
  final Set<String> seen = {};
  final List<Post> out = [];
  for (final Map<String, dynamic> row in sorted) {
    final String chapterId =
        _pick(row, const ['id', 'chapterId', 'hid', 'code']) ?? '';
    if (chapterId.isEmpty) continue;
    final String key =
        '${row['volume'] ?? row['vol'] ?? ''}/${_chapterNumber(row) ?? chapterId}';
    if (!seen.add(key)) continue;
    final Post? post = toonkotsuPostFromChapter(row, manga: manga, code: code);
    if (post != null) {
      registerToonkotsuKnownPost(post);
      out.add(post);
    }
  }
  return out;
}

/// One chapter as a pool post. [pageCount] (from the
/// chapter-pages answer) fills the reader children;
/// without it the manga cover stands in until the
/// detail resolves the pages.
Post? toonkotsuPostFromChapter(
  Map<String, dynamic> row, {
  required Post manga,
  required String code,
  int pageCount = 0,
  String? firstPageFile,
}) {
  final String chapterId =
      _pick(row, const ['id', 'chapterId', 'hid', 'code']) ?? '';
  if (chapterId.isEmpty) return null;
  final String label = toonkotsuChapterLabel(row);
  final List<String> groups = [
    ..._names(row['group'] ?? row['groups']),
    ..._names(row['scanlator'] ?? row['scanlationGroup']),
  ];
  final int pages = pageCount > 0
      ? pageCount
      : (row['pages'] is num
            ? (row['pages'] as num).round()
            : int.tryParse('${row['pageCount'] ?? ''}') ?? 0);
  final String mangaTitle = manga.description.split('\n').first;
  registerToonkotsuRef(
    toonkotsuChapterPostId(chapterId),
    ToonkotsuRef(
      kind: 'chapter',
      code: code,
      chapterId: chapterId,
      title: mangaTitle,
      cover: manga.preview,
      author: manga.uploaderName,
      rating: manga.rating,
      chapterLabel: label,
      group: groups.firstOrNull,
    ),
  );
  // §703 chapter pool ref: resolves to the chapter's
  // pages, never the whole manga folder.
  registerToonkotsuRef(
    toonkotsuChapterPoolId(chapterId),
    ToonkotsuRef(
      kind: 'chapterPool',
      code: code,
      chapterId: chapterId,
      title: mangaTitle,
      cover: manga.preview,
      author: manga.uploaderName,
      rating: manga.rating,
      chapterLabel: label,
      group: groups.firstOrNull,
    ),
  );
  final List<int> children = [
    for (int page = 2; page <= pages; page++)
      toonkotsuPagePostId(chapterId, page),
  ];
  for (int page = 2; page <= pages; page++) {
    registerToonkotsuRef(
      toonkotsuPagePostId(chapterId, page),
      ToonkotsuRef(
        kind: 'page',
        code: code,
        chapterId: chapterId,
        page: page,
        title: mangaTitle,
        cover: manga.preview,
        author: manga.uploaderName,
        rating: manga.rating,
        chapterLabel: label,
        group: groups.firstOrNull,
      ),
    );
  }
  final Map<String, List<String>> tags = {
    for (final MapEntry<String, List<String>> entry in manga.tags.entries)
      entry.key: [...entry.value],
  };
  void addMeta(String tag) {
    final List<String> list = tags.putIfAbsent('general', () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  final String? volume = _pick(row, const ['volume', 'vol']);
  final double? number = _chapterNumber(row);
  if (volume != null) addMeta('volume:$volume');
  if (number != null) addMeta('chapter:${_numberText(number)}');
  for (final String group in groups) {
    final String tag = toonkotsuTag(group);
    if (tag.isEmpty) continue;
    final List<String> list = tags.putIfAbsent('scanlator', () => []);
    if (!list.contains(tag)) list.add(tag);
  }
  return Post(
    id: toonkotsuChapterPostId(chapterId),
    file: firstPageFile ?? manga.file,
    // §702: reader/vision must not repeat the manga
    // cover as page 1 when the first page is known.
    sample: firstPageFile ?? manga.sample,
    preview: firstPageFile ?? manga.preview,
    width: 800,
    height: 1200,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: manga.uploaderId,
    uploaderName: manga.uploaderName,
    createdAt: _date(
      row['publishedAt'] ?? row['createdAt'] ?? row['date'] ?? row['added'],
    ),
    updatedAt: _date(row['updatedAt']),
    score: 0,
    vote: null,
    isDeleted: false,
    rating: manga.rating,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      // Label first: the tile strip titles a post by its
      // first description line (§682), so pool chapters
      // do not all title themselves with the manga name.
      label,
      mangaTitle,
      if (groups.isNotEmpty)
        'Scanlation by ${groups.join(', ')} (via ToonKotsu)'
      else
        'Via ToonKotsu',
      if (pages > 0) '$pages pages',
    ].join('\n\n'),
    sources: [toonkotsuMangaUrl(code)],
    // §703: the chapter's own pool (pages) first, then
    // the manga folder pool it lives in.
    pools: [toonkotsuChapterPoolId(chapterId), toonkotsuPoolId(code)],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// §694 chapter tile badge parsed back from a chapter
/// post (first description line is the label), like
/// MangaDex §682.
String? toonkotsuChapterBadgeFromPost(Post post) {
  final bool chapter = post.sources.any(
    (source) => source.contains('toonkotsu.com'),
  );
  if (!chapter) return null;
  final String first = post.description.split('\n').first.trim();
  final RegExpMatch? match = RegExp(
    r'^(?:Vol\. (\S+) — )?(?:Chapter (\S+)|Oneshot)',
  ).firstMatch(first);
  if (match == null) return null;
  return [
    if (match.group(1) != null) 'Vol. ${match.group(1)}',
    if (match.group(2) != null) 'Ch. ${match.group(2)}' else 'Oneshot',
  ].join(' · ');
}

/// One reader page entry from the chapter-pages answer.
class ToonkotsuPage {
  const ToonkotsuPage({required this.url, this.key, this.nonce});

  /// Absolute page blob/image URL.
  final String url;

  /// Base64url AES-256 key + 8-byte nonce when the page
  /// blob is encrypted; null when served as-is.
  final String? key;
  final String? nonce;

  bool get encrypted => key != null && nonce != null;
}

/// Pages of a chapter-pages answer
/// (`{chapter: {pages: [...]}}`, `{pages: [...]}` or a
/// bare list; entries are URLs or maps with
/// url/src/token + optional `k`/`n`).
List<ToonkotsuPage> toonkotsuPagesFromJson(Object? data) {
  final Map<String, dynamic> root = _map(data);
  final Object? raw = _map(root['chapter'])['pages'] ?? root['pages'] ?? data;
  if (raw is! List) return const [];
  final List<ToonkotsuPage> out = [];
  for (final Object? item in raw) {
    String? url;
    String? key;
    String? nonce;
    if (item is String) {
      url = item;
    } else if (item is Map) {
      final Map<String, dynamic> row = _map(item);
      url = _pick(row, const ['url', 'src', 'image', 'file', 'path']);
      final String? token = _pick(row, const ['token', 't']);
      url ??= token == null ? null : '/cdn/e/$token.bin';
      key = _pick(row, const ['k', 'key']);
      nonce = _pick(row, const ['n', 'nonce', 'iv']);
    }
    if (url == null || url.isEmpty) continue;
    if (url.startsWith('/')) url = '$toonkotsuBaseUrl$url';
    out.add(ToonkotsuPage(url: url, key: key, nonce: nonce));
  }
  return out;
}

/// What an app tag query means on ToonKotsu: plain
/// words are the title search `q`; `artist:`/`user:`/
/// `author:` and `tag:`/`genre:` join `q` and filter
/// locally; `-word` excludes locally; `rating:` filters
/// locally; `order:score` sorts the page locally;
/// `pool:`/`id:` resolve synthetic ids; other metatags
/// are dropped, never faked.
class ToonkotsuQuery {
  const ToonkotsuQuery({
    this.text = '',
    this.author,
    this.tagNames = const [],
    this.exclusions = const [],
    this.rating,
    this.orderScore = false,
    this.poolRef,
    this.postId,
  });

  final String text;
  final String? author;
  final List<String> tagNames;
  final List<String> exclusions;
  final String? rating;
  final bool orderScore;
  final String? poolRef;
  final int? postId;

  String get searchText =>
      [if (text.isNotEmpty) text, ?author, ...tagNames].join(' ');
}

ToonkotsuQuery toonkotsuParseQuery(String tags) {
  final List<String> words = [];
  final List<String> tagNames = [];
  final List<String> exclusions = [];
  String? author;
  String? rating;
  bool orderScore = false;
  String? poolRef;
  int? postId;
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String lower = raw.toLowerCase();
    String value() => raw.substring(raw.indexOf(':') + 1).replaceAll('_', ' ');
    if (lower.startsWith('artist:') ||
        lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('author:')) {
      author = value();
    } else if (lower.startsWith('tag:') ||
        lower.startsWith('genre:') ||
        lower.startsWith('theme:') ||
        lower.startsWith('format:') ||
        lower.startsWith('content:') ||
        lower.startsWith('category:')) {
      tagNames.add(value());
    } else if (lower.startsWith('rating:')) {
      rating = lower.substring(7);
    } else if (lower.startsWith('order:')) {
      orderScore = const {
        'score',
        'popular',
        'rating',
        // §715 Hot page sends order:rank; with no text
        // that is browse sort=follows, not Latest.
        'rank',
      }.contains(lower.substring(6));
    } else if (lower.startsWith('pool:')) {
      poolRef = raw.substring(5);
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(raw.substring(3));
    } else if (raw.startsWith('-') && raw.length > 1) {
      exclusions.add(raw.substring(1).replaceAll('_', ' ').toLowerCase());
    } else if (lower.contains(':')) {
      continue;
    } else {
      words.add(raw.replaceAll('_', ' '));
    }
  }
  return ToonkotsuQuery(
    text: words.join(' '),
    author: author,
    tagNames: tagNames,
    exclusions: exclusions,
    rating: rating,
    orderScore: orderScore,
    poolRef: poolRef,
    postId: postId,
  );
}

/// Whether [post] survives the local parts of [query].
bool toonkotsuPostMatches(ToonkotsuQuery query, Post post) {
  if (query.rating != null) {
    final Rating want = toonkotsuRating(query.rating);
    if (post.rating != want) return false;
  }
  if (query.author != null &&
      !toonkotsuAuthorMatches(query.author!, post.uploaderName) &&
      !post.allTags.contains(toonkotsuTag(query.author!)) &&
      !(post.tags['artist'] ?? const []).any(
        (tag) =>
            toonkotsuAuthorMatches(query.author!, tag.replaceAll('_', ' ')),
      )) {
    return false;
  }
  for (final String tag in query.tagNames) {
    if (!post.allTags.contains(toonkotsuTag(tag))) return false;
  }
  if (query.exclusions.isEmpty) return true;
  final String haystack = '${post.description} ${post.allTags.join(' ')}'
      .toLowerCase();
  return !query.exclusions.any(haystack.contains);
}

/// A parsed ToonKotsu web link: `/manga/<code>` manga,
/// `/read/<code>~x~<token>~ch<n>` chapter.
class ToonkotsuLink {
  const ToonkotsuLink({
    required this.kind,
    required this.code,
    this.readSlug,
    this.chapterNumber,
  });

  final String kind;
  final String code;
  final String? readSlug;
  final double? chapterNumber;
}

ToonkotsuLink? parseToonkotsuLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'toonkotsu.com' && host != 'www.toonkotsu.com') return null;
  final List<String> seg = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (seg.length >= 2 && seg[0] == 'manga') {
    return ToonkotsuLink(kind: 'manga', code: seg[1]);
  }
  if (seg.length >= 2 && seg[0] == 'read') {
    final List<String> parts = seg[1].split('~');
    final String code = parts.first;
    double? number;
    for (final String part in parts) {
      final RegExpMatch? match = RegExp(r'^ch0*([0-9.]+)$').firstMatch(part);
      if (match != null) number = double.tryParse(match.group(1)!);
    }
    return ToonkotsuLink(
      kind: 'chapter',
      code: code,
      readSlug: seg[1],
      chapterNumber: number,
    );
  }
  return null;
}

/// Image extension from magic bytes (decrypted page).
String toonkotsuImageExt(List<int> bytes) {
  bool starts(List<int> magic) =>
      bytes.length >= magic.length &&
      List.generate(magic.length, (i) => bytes[i] == magic[i]).every((e) => e);
  if (starts(const [0xff, 0xd8, 0xff])) return 'jpg';
  if (starts(const [0x89, 0x50, 0x4e, 0x47])) return 'png';
  if (starts(const [0x47, 0x49, 0x46])) return 'gif';
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') {
    return 'avif';
  }
  return 'jpg';
}

/// AES-256-CTR decrypt of one ToonKotsu page blob:
/// base64url key (32 bytes) + nonce (8 bytes), counter
/// is nonce followed by eight zero bytes, incremented
/// big-endian per block (the site reader's construction,
/// public plugin documentation 2026-12).
Uint8List toonkotsuDecryptPage(
  List<int> cipher, {
  required String keyBase64Url,
  required String nonceBase64Url,
}) {
  List<int> decode(String value) =>
      base64Url.decode(base64Url.normalize(value.trim()));
  final List<int> key = decode(keyBase64Url);
  final List<int> nonce = decode(nonceBase64Url);
  if (key.length != 32) {
    throw const ToonkotsuException(
      'ToonKotsu page key was not 32 bytes; the reader '
      'format may have changed.',
    );
  }
  final Uint8List counter = Uint8List(16);
  counter.setRange(0, nonce.length.clamp(0, 16), nonce);
  return aes256CtrCrypt(cipher, key: key, counter: counter);
}

/// AES-256 in CTR mode (encrypt = decrypt). Pure Dart:
/// no crypto dependency rides for one source.
Uint8List aes256CtrCrypt(
  List<int> input, {
  required List<int> key,
  required List<int> counter,
}) {
  final List<Uint8List> roundKeys = _aes256RoundKeys(key);
  final Uint8List out = Uint8List(input.length);
  final Uint8List block = Uint8List.fromList(counter.sublist(0, 16));
  for (int offset = 0; offset < input.length; offset += 16) {
    final Uint8List keystream = _aesEncryptBlock(block, roundKeys);
    final int take = (input.length - offset).clamp(0, 16);
    for (int i = 0; i < take; i++) {
      out[offset + i] = input[offset + i] ^ keystream[i];
    }
    // Big-endian 128-bit counter increment.
    for (int i = 15; i >= 0; i--) {
      block[i] = (block[i] + 1) & 0xff;
      if (block[i] != 0) break;
    }
  }
  return out;
}

int _gfMul(int a, int b) {
  int result = 0;
  int x = a;
  int y = b;
  while (y != 0) {
    if (y & 1 != 0) result ^= x;
    x = (x << 1) ^ (x & 0x80 != 0 ? 0x11b : 0);
    x &= 0xff;
    y >>= 1;
  }
  return result;
}

int _gfPow(int a, int exponent) {
  int result = 1;
  int base = a;
  int e = exponent;
  while (e != 0) {
    if (e & 1 != 0) result = _gfMul(result, base);
    base = _gfMul(base, base);
    e >>= 1;
  }
  return result;
}

final Uint8List _sBox = () {
  final Uint8List box = Uint8List(256);
  for (int i = 0; i < 256; i++) {
    final int inverse = i == 0 ? 0 : _gfPow(i, 254);
    int s = inverse;
    for (int shift = 1; shift <= 4; shift++) {
      s ^= ((inverse << shift) | (inverse >> (8 - shift))) & 0xff;
    }
    box[i] = (s ^ 0x63) & 0xff;
  }
  return box;
}();

List<Uint8List> _aes256RoundKeys(List<int> key) {
  // Nk = 8, Nr = 14: 60 words.
  final List<Uint8List> words = [
    for (int i = 0; i < 8; i++)
      Uint8List.fromList(key.sublist(i * 4, i * 4 + 4)),
  ];
  const List<int> rcon = [1, 2, 4, 8, 16, 32, 64];
  for (int i = 8; i < 60; i++) {
    final Uint8List temp = Uint8List.fromList(words[i - 1]);
    if (i % 8 == 0) {
      final int first = temp[0];
      temp[0] = _sBox[temp[1]] ^ rcon[i ~/ 8 - 1];
      temp[1] = _sBox[temp[2]];
      temp[2] = _sBox[temp[3]];
      temp[3] = _sBox[first];
    } else if (i % 8 == 4) {
      for (int j = 0; j < 4; j++) {
        temp[j] = _sBox[temp[j]];
      }
    }
    words.add(
      Uint8List.fromList([
        for (int j = 0; j < 4; j++) words[i - 8][j] ^ temp[j],
      ]),
    );
  }
  return [
    for (int round = 0; round <= 14; round++)
      Uint8List.fromList([
        for (int word = 0; word < 4; word++) ...words[round * 4 + word],
      ]),
  ];
}

Uint8List _aesEncryptBlock(Uint8List input, List<Uint8List> roundKeys) {
  // State is column-major: state[row + 4*col].
  final Uint8List state = Uint8List.fromList(input);
  void addRoundKey(int round) {
    for (int i = 0; i < 16; i++) {
      state[i] ^= roundKeys[round][i];
    }
  }

  addRoundKey(0);
  for (int round = 1; round <= 14; round++) {
    for (int i = 0; i < 16; i++) {
      state[i] = _sBox[state[i]];
    }
    // ShiftRows.
    final Uint8List shifted = Uint8List.fromList(state);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 4; col++) {
        shifted[row + 4 * col] = state[row + 4 * ((col + row) % 4)];
      }
    }
    state.setAll(0, shifted);
    if (round < 14) {
      // MixColumns.
      for (int col = 0; col < 4; col++) {
        final int a0 = state[4 * col];
        final int a1 = state[4 * col + 1];
        final int a2 = state[4 * col + 2];
        final int a3 = state[4 * col + 3];
        state[4 * col] = _gfMul(a0, 2) ^ _gfMul(a1, 3) ^ a2 ^ a3;
        state[4 * col + 1] = a0 ^ _gfMul(a1, 2) ^ _gfMul(a2, 3) ^ a3;
        state[4 * col + 2] = a0 ^ a1 ^ _gfMul(a2, 2) ^ _gfMul(a3, 3);
        state[4 * col + 3] = _gfMul(a0, 3) ^ a1 ^ a2 ^ _gfMul(a3, 2);
      }
    }
    addRoundKey(round);
  }
  return state;
}

/// §714 (Okami 2026-12-19): ToonKotsu Status
/// categories. §864 (HAR toonkotsu-status, Okami
/// 2026-12-21 16:09 CST): the Library tabs/statuses
/// are all/reading/planned/completed/paused/
/// dropped/liked — Paused was missing here. The
/// account Library syncs as the `tk:library` doc
/// through POST /api/account/sync {user, revs,
/// push:{doc:{base,value}}}; each entry is
/// {id,title,cover,at,status,...}. Rows stay local
/// for guest and merge the account doc on sign-in.
enum ToonkotsuLibraryStatus {
  all,
  reading,
  planToRead,
  completed,
  paused,
  dropped,
  liked,
}

/// §864: site status string for a stored status
/// (planned, not planToRead; all/liked are views).
String? toonkotsuSiteStatus(ToonkotsuLibraryStatus status) => switch (status) {
  ToonkotsuLibraryStatus.reading => 'reading',
  ToonkotsuLibraryStatus.planToRead => 'planned',
  ToonkotsuLibraryStatus.completed => 'completed',
  ToonkotsuLibraryStatus.paused => 'paused',
  ToonkotsuLibraryStatus.dropped => 'dropped',
  _ => null,
};

ToonkotsuLibraryStatus? toonkotsuStatusFromSite(String? value) => switch (value
    ?.trim()
    .toLowerCase()) {
  'reading' => ToonkotsuLibraryStatus.reading,
  'planned' || 'plan' || 'plan-to-read' => ToonkotsuLibraryStatus.planToRead,
  'completed' => ToonkotsuLibraryStatus.completed,
  'paused' || 'on-hold' || 'on_hold' => ToonkotsuLibraryStatus.paused,
  'dropped' => ToonkotsuLibraryStatus.dropped,
  _ => null,
};

extension ToonkotsuLibraryStatusLabel on ToonkotsuLibraryStatus {
  String get label => switch (this) {
    ToonkotsuLibraryStatus.all => 'All',
    ToonkotsuLibraryStatus.reading => 'Reading',
    ToonkotsuLibraryStatus.planToRead => 'Plan to read',
    ToonkotsuLibraryStatus.completed => 'Completed',
    ToonkotsuLibraryStatus.paused => 'Paused',
    ToonkotsuLibraryStatus.dropped => 'Dropped',
    ToonkotsuLibraryStatus.liked => 'Liked',
  };
}

/// Local row: `statusName|code|liked|title|cover`.
/// All/Liked are views, never stored as status;
/// a liked-only row stores status `all`.
typedef ToonkotsuLibraryRow = ({
  ToonkotsuLibraryStatus status,
  String code,
  bool liked,
  String title,
  String? cover,
});

List<ToonkotsuLibraryRow> toonkotsuLibraryRows(List<String> rows) {
  final Map<String, ToonkotsuLibraryRow> byCode = {};
  for (final String raw in rows) {
    final List<String> parts = raw.split('|');
    if (parts.length < 3 || parts[1].trim().isEmpty) continue;
    ToonkotsuLibraryStatus? status;
    for (final ToonkotsuLibraryStatus candidate
        in ToonkotsuLibraryStatus.values) {
      if (candidate.name == parts[0]) status = candidate;
    }
    if (status == null || status == ToonkotsuLibraryStatus.liked) continue;
    byCode[parts[1].trim()] = (
      status: status,
      code: parts[1].trim(),
      liked: parts[2] == '1',
      title: parts.length > 3 && parts[3].trim().isNotEmpty
          ? parts[3].trim()
          : parts[1].trim(),
      cover: parts.length > 4 && parts[4].trim().isNotEmpty
          ? parts.sublist(4).join('|').trim()
          : null,
    );
  }
  return byCode.values.toList();
}

String _toonkotsuRowText(ToonkotsuLibraryRow row) =>
    '${row.status.name}|${row.code}|${row.liked ? 1 : 0}|'
    '${row.title.replaceAll('|', ' ')}|${row.cover ?? ''}';

List<String> toonkotsuLibraryRowsWith(
  List<String> rows, {
  required String code,
  required String title,
  String? cover,
  ToonkotsuLibraryStatus? status,
  bool? liked,
}) {
  final List<ToonkotsuLibraryRow> current = toonkotsuLibraryRows(rows);
  final ToonkotsuLibraryRow? existing = current
      .where((row) => row.code == code)
      .firstOrNull;
  final ToonkotsuLibraryRow next = (
    status: status ?? existing?.status ?? ToonkotsuLibraryStatus.all,
    code: code,
    liked: liked ?? existing?.liked ?? false,
    title: title,
    cover: cover ?? existing?.cover,
  );
  return [
    for (final ToonkotsuLibraryRow row in current)
      if (row.code != code) _toonkotsuRowText(row),
    _toonkotsuRowText(next),
  ];
}

List<ToonkotsuLibraryRow> toonkotsuLibraryRowsFor(
  ToonkotsuLibraryStatus status,
  List<String> rows,
) => [
  for (final ToonkotsuLibraryRow row in toonkotsuLibraryRows(rows))
    if (status == ToonkotsuLibraryStatus.all ||
        (status == ToonkotsuLibraryStatus.liked
            ? row.liked
            : row.status == status))
      row,
];

Post? toonkotsuPostFromLibraryRow(ToonkotsuLibraryRow row) =>
    toonkotsuPostFromSeries({
      'code': row.code,
      'title': row.title,
      if (row.cover != null) 'cover': row.cover,
    });

/// §715 (Okami 2026-12-19): Home is the site's Latest
/// section (https://toonkotsu.com/latest) — titles by
/// newest chapter, not browse sort=follows.
/// §846 (HAR toonkotsu-home, Okami 2026-12-21 12:31
/// CST): the page itself now loads Latest from
/// `GET /api/latest?page=N` (100 titles a page,
/// `{items:[{manga:{...},chapters:[...],more:n}],
/// total:null,page:N,pages:null,updates:[...]}`; the
/// document request answered 503 and the RSC body was
/// not in the capture). That JSON is the primary Home
/// route; the older RSC `"first":[...]` payload stays
/// parsed as a fallback. Each title keeps its newest
/// chapter + group in the description and updatedAt,
/// cover/author/tags/rating as browse.
/// §838: whether an RSC/document body actually carries
/// the payload [marker] (plain RSC or escaped flight
/// data). A 200 without it is a challenge/shell page,
/// not an empty listing.
bool toonkotsuRscPayloadPresent(String body, String marker) =>
    body.contains(marker) || body.contains(marker.replaceAll('"', r'\"'));

String _htmlText(String raw) => raw
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// §838 (Okami 2026-12-21 08:45 CST: «Latest answered
/// without titles» on §837): the hidden-WebView read
/// returns the rendered document, whose flight scripts
/// may already be consumed while the cards themselves
/// are in the DOM. Parse those cards — an anchor to
/// `/manga/<code>` wrapping a cover image — so a
/// rendered Latest/browse page still yields its titles
/// instead of an honest-but-useless empty error.
List<Post> toonkotsuDomPosts(String body) {
  final List<Post> out = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'''<a\b[^>]*href=["'](?:https://(?:www\.)?toonkotsu\.com)?/manga/([A-Za-z0-9_-]+)["'][^>]*>(.*?)</a>''',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(body)) {
    final String code = match.group(1)!;
    final String inner = match.group(2) ?? '';
    if (!seen.add(code)) continue;
    final RegExpMatch? img = RegExp(
      r'<img\b[^>]*>',
      caseSensitive: false,
    ).firstMatch(inner);
    if (img == null) continue;
    String? attr(String name) => RegExp(
      '$name=["\']([^"\']*)["\']',
      caseSensitive: false,
    ).firstMatch(img.group(0)!)?.group(1);
    final String? heading = RegExp(
      r'<h[1-4]\b[^>]*>(.*?)</h[1-4]>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(inner)?.group(1);
    final String title = _htmlText(
      (heading != null && _htmlText(heading).isNotEmpty)
          ? heading
          : (attr('alt') ?? ''),
    );
    final String? src = attr('src');
    final Post? post = toonkotsuPostFromSeries({
      'id': code,
      if (title.isNotEmpty) 'title': title,
      if (src != null && src.startsWith('http')) 'cover': src,
    });
    if (post != null) out.add(post);
  }
  return out;
}

/// §846: Latest entries from the `/api/latest?page=N`
/// JSON answer (HAR toonkotsu-home 2026-12-21). The
/// `updates` twin of `items` is the same list and is
/// never double-counted.
List<Post> toonkotsuLatestApiPosts(Object? data) {
  Object? decoded = data;
  if (data is String) {
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return const [];
    }
  }
  final List<Map<String, dynamic>> entries = _maps(
    decoded is Map ? decoded['items'] : decoded,
  );
  return _toonkotsuLatestEntryPosts(entries);
}

List<Post> toonkotsuLatestPosts(String body) {
  final List<Map<String, dynamic>> entries = _rscMaps(body, '"first":[');
  if (entries.isEmpty) return toonkotsuDomPosts(body);
  return _toonkotsuLatestEntryPosts(entries);
}

List<Post> _toonkotsuLatestEntryPosts(List<Map<String, dynamic>> entries) {
  final List<Post> out = [];
  final Set<int> seen = {};
  for (final Map<String, dynamic> entry in entries) {
    final Map<String, dynamic> manga = _map(entry['manga']);
    if (manga.isEmpty) continue;
    final Post? post = toonkotsuPostFromSeries(manga);
    if (post == null || !seen.add(post.id)) continue;
    final List<Map<String, dynamic>> chapters = _maps(entry['chapters']);
    if (chapters.isEmpty) {
      out.add(post);
      continue;
    }
    final Map<String, dynamic> newest = chapters.first;
    final String label = toonkotsuChapterLabel(newest);
    final List<String> groups = _names(newest['groups'] ?? newest['group']);
    final DateTime date = _date(newest['date'] ?? manga['updatedAt']);
    out.add(
      post.copyWith(
        updatedAt: date,
        description: [
          post.description,
          'Latest: $label${groups.isEmpty ? '' : ' · ${groups.join(', ')}'}',
        ].join('\n\n'),
      ),
    );
  }
  return out;
}

/// §716 (Okami 2026-12-19): Categories is the site's
/// own taxonomy — Genres and Themes columns (HAR
/// toonkotsu-search-and-collection: `GET /api/tags`
/// answers `{tags:[{id,name,group}]}` with groups
/// genre/theme/content/format; genre, theme and
/// format are the Categories columns Okami named). Selecting one
/// filters through the site's browse
/// (`/browse?tags=<Name>`, HAR toonkotsu-genres), whose
/// RSC payload carries `"result":{"items":[...]}`.
enum ToonkotsuCategoryGroup { genre, theme, format }

extension ToonkotsuCategoryGroupLabel on ToonkotsuCategoryGroup {
  String get label => switch (this) {
    ToonkotsuCategoryGroup.genre => 'Genres',
    ToonkotsuCategoryGroup.theme => 'Themes',
    ToonkotsuCategoryGroup.format => 'Formats',
  };
}

class ToonkotsuCategory {
  const ToonkotsuCategory({
    required this.id,
    required this.name,
    required this.group,
  });

  final String id;
  final String name;
  final ToonkotsuCategoryGroup group;

  /// App query that filters to this category alone.
  String get query => '${group.name}:${name.replaceAll(' ', '_')}';
}

List<ToonkotsuCategory> parseToonkotsuCategories(Object? data) {
  Object? decoded = data;
  if (data is String) {
    try {
      decoded = jsonDecode(data);
    } on FormatException {
      return const [];
    }
  }
  final List<ToonkotsuCategory> out = [];
  final Set<String> seen = {};
  for (final Map<String, dynamic> row in _maps(
    decoded is Map ? decoded['tags'] : decoded,
  )) {
    final ToonkotsuCategoryGroup? group = switch (_string(row['group'])) {
      'genre' => ToonkotsuCategoryGroup.genre,
      'theme' => ToonkotsuCategoryGroup.theme,
      'format' => ToonkotsuCategoryGroup.format,
      _ => null,
    };
    final String? name = _string(row['name']);
    if (group == null || name == null) continue;
    if (!seen.add('${group.name}/$name')) continue;
    out.add(
      ToonkotsuCategory(
        id: _string(row['id']) ?? toonkotsuTag(name),
        name: name,
        group: group,
      ),
    );
  }
  return out;
}

/// Maps of the JSON array after [marker] in an RSC
/// payload (plain or escaped HTML flight data).
List<Map<String, dynamic>> _rscMaps(String body, String marker) {
  String text = body;
  int start = text.indexOf(marker);
  if (start < 0) {
    text = text.replaceAll(r'\"', '"');
    start = text.indexOf(marker);
  }
  if (start < 0) return const [];
  final int arrayStart = text.indexOf('[', start);
  if (arrayStart < 0) return const [];
  int depth = 0;
  bool inString = false;
  bool escaped = false;
  for (int i = arrayStart; i < text.length; i++) {
    final String char = text[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    if (char == '"') {
      inString = true;
    } else if (char == '[' || char == '{') {
      depth++;
    } else if (char == ']' || char == '}') {
      depth--;
      if (depth == 0) {
        try {
          return _maps(jsonDecode(text.substring(arrayStart, i + 1)));
        } on FormatException {
          return const [];
        }
      }
    }
  }
  return const [];
}

/// Manga of one `/browse?tags=<Name>` answer.
List<Post> toonkotsuBrowsePosts(String body) {
  final List<Post> out = [];
  final Set<int> seen = {};
  for (final Map<String, dynamic> row in _rscMaps(body, '"items":[')) {
    final Post? post = toonkotsuPostFromSeries(row);
    if (post != null && seen.add(post.id)) out.add(post);
  }
  // §838: rendered document without its flight payload
  // still carries the cards in the DOM.
  return out.isEmpty ? toonkotsuDomPosts(body) : out;
}

/// §720 (Okami 2026-12-19): the manga page itself
/// (`/manga/<code>`, HAR toonkotsu-open-manga) carries
/// the chapter list the pool reads:
/// `"chapters":{"heads":["<code>~x~<group>~",...],
/// "names":[<group>,...],"chapters":[{"id":"0|ch0001",
/// "number":"1","title":...,"pages":75,"groups":[0]}]}`.
/// A chapter's read slug is heads[groups.first] + the
/// `chXXXX` part, and its pages are plain images at
/// img.toonkotsu.com/api/page/<slug>/data/<n>. This is
/// the pool fallback when the plugin-docs series route
/// answers without chapters (Okami: "ToonKotsu no leer
/// pool").
List<Map<String, dynamic>> toonkotsuRscChapterRows(String body) {
  final List<String> heads = _rscStrings(body, '"heads":[');
  final List<String> names = _rscStrings(body, '"names":[');
  final List<Map<String, dynamic>> out = [];
  for (final Map<String, dynamic> row in _rscMaps(body, '"chapters":[{')) {
    final String rawId = _string(row['id']) ?? '';
    final List<String> parts = rawId.split('|');
    if (parts.length != 2) continue;
    final int? headIndex = int.tryParse(parts.first);
    final List<dynamic> groups = row['groups'] is List
        ? row['groups'] as List<dynamic>
        : const [];
    final int groupIndex = groups.isNotEmpty && groups.first is num
        ? (groups.first as num).round()
        : headIndex ?? 0;
    if (groupIndex < 0 || groupIndex >= heads.length) continue;
    out.add({
      'id': '${heads[groupIndex]}${parts.last}',
      if (row['number'] != null) 'number': row['number'],
      if (row['title'] != null) 'title': row['title'],
      if (row['volume'] != null) 'volume': row['volume'],
      if (row['pages'] != null) 'pages': row['pages'],
      if (groupIndex < names.length) 'group': names[groupIndex],
      if (row['added'] is String && (row['added'] as String).isNotEmpty)
        'date': row['added'],
    });
  }
  return out;
}

List<String> _rscStrings(String body, String marker) {
  String text = body;
  int start = text.indexOf(marker);
  if (start < 0) {
    text = text.replaceAll(r'\"', '"');
    start = text.indexOf(marker);
  }
  if (start < 0) return const [];
  final int arrayStart = text.indexOf('[', start);
  if (arrayStart < 0) return const [];
  int depth = 0;
  bool inString = false;
  bool escaped = false;
  for (int i = arrayStart; i < text.length; i++) {
    final String char = text[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        inString = false;
      }
      continue;
    }
    if (char == '"') {
      inString = true;
    } else if (char == '[' || char == '{') {
      depth++;
    } else if (char == ']' || char == '}') {
      depth--;
      if (depth == 0) {
        try {
          final Object? decoded = jsonDecode(text.substring(arrayStart, i + 1));
          return decoded is List
              ? [
                  for (final Object? item in decoded)
                    if (item is String) item,
                ]
              : const [];
        } on FormatException {
          return const [];
        }
      }
    }
  }
  return const [];
}

/// §720: author pages are `/author/<slug>` (Okami's
/// example https://toonkotsu.com/author/itagaki-paru):
/// surname-first slug even when cards print the name
/// given-first ("Paru Itagaki"), so both orders are
/// candidates, surname-first first.
List<String> toonkotsuAuthorSlugs(String name) {
  final List<String> tokens = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return const [];
  final String forward = tokens.join('-');
  final String reversed = tokens.reversed.join('-');
  return [reversed, if (forward != reversed) forward];
}

/// §720: tag slug form (https://toonkotsu.com/tag/
/// animals exists, but Okami chose browse `?tags=` for
/// search; kept for link parsing).
String toonkotsuTagSlug(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// §720: one reader page image of a chapter slug
/// (HAR toonkotsu-read-manga preloads exactly these).
String toonkotsuPageImageUrl(String chapterSlug, int page) =>
    'https://img.toonkotsu.com/api/page/$chapterSlug/data/${page - 1}';

/// §720: author match is token-set based, so
/// "Itagaki Paru" (MangaDex order) matches the
/// "Paru Itagaki" ToonKotsu prints.
bool toonkotsuAuthorMatches(String want, String? have) {
  if (have == null || have.isEmpty) return false;
  Set<String> tokens(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toSet();
  final Set<String> wantTokens = tokens(want);
  final Set<String> haveTokens = tokens(have);
  return wantTokens.isNotEmpty && wantTokens.every(haveTokens.contains);
}

/// §717 (Okami 2026-12-19): a category's cover is
/// obtained from the most recent manga of that
/// category — newest `updatedAt` (newest chapter),
/// never the browse default order (follows, so the
/// first browse row is the most followed, not the
/// most recent). A manga without a cover cannot lend
/// one; ties keep the site order.
typedef ToonkotsuCategoryCover = ({String cover, String title});

Post? toonkotsuMostRecentCoverPost(List<Post> posts) {
  Post? best;
  for (final Post post in posts) {
    if (post.preview == null || post.preview!.isEmpty) continue;
    if (best == null ||
        (post.updatedAt ?? post.createdAt).isAfter(
          best.updatedAt ?? best.createdAt,
        )) {
      best = post;
    }
  }
  return best;
}

ToonkotsuCategoryCover? toonkotsuCoverOf(Post? post) {
  if (post == null || post.preview == null || post.preview!.isEmpty) {
    return null;
  }
  return (
    cover: post.preview!,
    title: post.description.split('\n').first.trim(),
  );
}

/// Category covers seeded from one Latest answer
/// (§715: titles by newest chapter, each carrying
/// its `tagNames`): the first — most recent — manga
/// of each category lends its cover, keyed by the
/// category query. Categories absent from Latest
/// are resolved per row from their browse answer.
Map<String, ToonkotsuCategoryCover> toonkotsuCategoryCoversFromPosts(
  List<Post> posts,
  List<ToonkotsuCategory> categories,
) {
  final List<Post> recentFirst = [...posts]
    ..sort(
      (a, b) =>
          (b.updatedAt ?? b.createdAt).compareTo(a.updatedAt ?? a.createdAt),
    );
  final Map<String, ToonkotsuCategoryCover> out = {};
  for (final ToonkotsuCategory category in categories) {
    final String tag = toonkotsuTag(category.name);
    for (final Post post in recentFirst) {
      if (!post.allTags.contains(tag)) continue;
      final ToonkotsuCategoryCover? cover = toonkotsuCoverOf(post);
      if (cover != null) {
        out[category.query] = cover;
        break;
      }
    }
  }
  return out;
}

/// §863 (HAR toonkotsu-history, Okami 2026-12-21
/// 16:07 CST): ToonKotsu History is NOT an account
/// feed either. /history is a client shell (the
/// document even answered 503 once); no request
/// carries the history — the browser keeps manga
/// codes locally and the page resolves them with
/// /manga/<code> plus /api/facts?ids=<codes> for the
/// latest chapter. The app mirrors the site, like
/// MangaDex §858: chapters read here record their
/// manga code, newest first, and History resolves
/// those codes. Desktop-browser history does not
/// sync to the account or to this app.
const String toonkotsuHistoryPrefsKey = 'toonkotsu.historyCodes';
const int toonkotsuHistoryCap = 100;

bool toonkotsuIsMangaCode(String value) =>
    RegExp(r'^[A-Za-z0-9_-]{4,32}$').hasMatch(value.trim());

List<String> toonkotsuHistoryCodesWith(
  List<String> rows, {
  required String code,
}) {
  final String trimmed = code.trim();
  if (!toonkotsuIsMangaCode(trimmed)) return List.of(rows);
  return [
    trimmed,
    for (final String row in rows)
      if (row.trim() != trimmed && toonkotsuIsMangaCode(row.trim())) row.trim(),
  ].take(toonkotsuHistoryCap).toList();
}

List<String> _toonkotsuHistoryCodes = const [];
bool _toonkotsuHistoryLoaded = false;

Future<List<String>> toonkotsuHistoryCodes() async {
  if (!_toonkotsuHistoryLoaded) {
    _toonkotsuHistoryLoaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _toonkotsuHistoryCodes = [
        for (final String row
            in prefs.getStringList(toonkotsuHistoryPrefsKey) ??
                const <String>[])
          if (toonkotsuIsMangaCode(row.trim())) row.trim(),
      ].take(toonkotsuHistoryCap).toList();
    } on Object {
      // Local history is a convenience; never block reading.
    }
  }
  return List.of(_toonkotsuHistoryCodes);
}

Future<void> toonkotsuRecordHistoryCode(String code) async {
  if (!toonkotsuIsMangaCode(code)) return;
  final List<String> current = await toonkotsuHistoryCodes();
  _toonkotsuHistoryCodes = toonkotsuHistoryCodesWith(current, code: code);
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(toonkotsuHistoryPrefsKey, _toonkotsuHistoryCodes);
  } on Object {
    // In-memory history still applies this run.
  }
}

/// Test seam: forget the in-memory copy so a mocked
/// SharedPreferences value is read fresh.
void toonkotsuHistoryResetForTest() {
  _toonkotsuHistoryCodes = const [];
  _toonkotsuHistoryLoaded = false;
}

/// §864: merge the account `tk:library` doc value
/// ({code:{id,title,cover,status,...}}) into local
/// rows. The account status/title/cover win; a local
/// Liked flag survives (likes sync as their own
/// `tk:likes` doc, whose shape this HAR does not
/// carry, so it is never guessed).
List<String> toonkotsuLibraryRowsMergedWithAccount(
  List<String> localRows,
  Object? libraryDoc,
) {
  if (libraryDoc is! Map) return List.of(localRows);
  final Map<String, ToonkotsuLibraryRow> byCode = {
    for (final ToonkotsuLibraryRow row in toonkotsuLibraryRows(localRows))
      row.code: row,
  };
  for (final MapEntry<dynamic, dynamic> entry in libraryDoc.entries) {
    final Object? value = entry.value;
    if (value is! Map) continue;
    final String code = '${value['id'] ?? entry.key}'.trim();
    if (!toonkotsuIsMangaCode(code)) continue;
    final ToonkotsuLibraryRow? existing = byCode[code];
    final String title = '${value['title'] ?? ''}'.trim();
    final String cover = '${value['cover'] ?? ''}'.trim();
    byCode[code] = (
      status:
          toonkotsuStatusFromSite('${value['status'] ?? ''}') ??
          existing?.status ??
          ToonkotsuLibraryStatus.all,
      code: code,
      liked: existing?.liked ?? false,
      title: title.isEmpty ? (existing?.title ?? code) : title,
      cover: cover.isEmpty ? existing?.cover : cover,
    );
  }
  return [
    for (final ToonkotsuLibraryRow row in byCode.values) _toonkotsuRowText(row),
  ];
}

/// §864: pull the account Library through the sync
/// route the HAR proves. Sending rev 0 for
/// `tk:library` asks for the current doc; the answer
/// carries newer docs under `docs`. Any failure
/// returns null and the local rows stand — guest and
/// offline keep working, nothing is faked. Pushing
/// local changes back needs the doc rev a pull
/// answer carries, which this HAR (push-only, docs
/// empty) does not prove, so no push is attempted.
Future<List<String>?> toonkotsuPullLibraryRows(
  Dio dio, {
  required String user,
  required List<String> localRows,
}) async {
  if (user.trim().isEmpty) return null;
  try {
    final Response<Object?> response = await dio.post<Object?>(
      'https://toonkotsu.com/api/account/sync',
      data: {
        'user': user.trim(),
        'revs': {'tk:library': 0},
        'push': <String, Object?>{},
      },
      options: Options(
        headers: {
          'User-Agent': toonkotsuUserAgent,
          'Content-Type': 'application/json',
          'Origin': 'https://toonkotsu.com',
          'Referer': 'https://toonkotsu.com/library',
        },
      ),
    );
    Object? data = response.data;
    if (data is String) data = jsonDecode(data);
    if (data is! Map) return null;
    final Object? docs = data['docs'];
    if (docs is! Map) return null;
    Object? doc = docs['tk:library'];
    if (doc is Map && doc['value'] is Map) doc = doc['value'];
    if (doc is! Map) return null;
    return toonkotsuLibraryRowsMergedWithAccount(localRows, doc);
  } on Object {
    return null;
  }
}
