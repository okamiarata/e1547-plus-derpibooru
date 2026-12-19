import 'dart:convert';
import 'dart:typed_data';

import 'package:e1547/post/post.dart';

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
String toonkotsuErrorMessage(int? status) {
  if (status == 403 || status == 401) {
    return 'ToonKotsu refused the request (bot check). '
        'Sign in on toonkotsu.com inside the app (Edit '
        'account) and try again, or browse as guest '
        'later.';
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
  // Series codes (`w…`) serve a cover by code alone.
  if (RegExp(r'^w[a-z0-9]+$').hasMatch(code)) {
    return toonkotsuCoverUrl(code);
  }
  return null;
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
    } else if (lower.startsWith('tag:') || lower.startsWith('genre:')) {
      tagNames.add(value());
    } else if (lower.startsWith('rating:')) {
      rating = lower.substring(7);
    } else if (lower.startsWith('order:')) {
      orderScore = const {
        'score',
        'popular',
        'rating',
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
      !(post.uploaderName ?? '').toLowerCase().contains(
        query.author!.toLowerCase(),
      ) &&
      !post.allTags.contains(toonkotsuTag(query.author!))) {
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
