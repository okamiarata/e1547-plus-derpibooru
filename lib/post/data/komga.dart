/// Komga book/series parsing (§289): REST JSON to [Post].
///
/// A book is the post root (cover = thumbnail, file = first
/// page), its pages are children in the shared reader
/// (Grid / Read down / Sideways), and its series is the
/// pool. EPUB books without page images stay reading posts
/// (cover + summary, Browse opens the server reader).
/// Age rating/tags/labels drive the local rating; unknown
/// age rating is never invented as Safe when the metadata
/// carries adult signals. Read progress is shown in the
/// description and can be marked on the server — Komga
/// has no like, so none is faked.
library;

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

int _int(Object? value) =>
    value is num ? value.round() : int.tryParse('${value ?? ''}') ?? 0;

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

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

List<String> _strings(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (_string(item) != null) _string(item)!,
];

String _tag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

DateTime _date(Object? value) =>
    DateTime.tryParse(_string(value) ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0);

/// Authors of a book/series metadata map, writer/artist
/// first so the selectable artist is the main creator.
List<({String name, String role})> komgaAuthors(Map<String, dynamic> meta) {
  final List<({String name, String role})> authors = [
    for (final Map<String, dynamic> author in _maps(meta['authors']))
      if (_string(author['name']) != null)
        (
          name: _string(author['name'])!,
          role: (_string(author['role']) ?? '').toLowerCase(),
        ),
  ];
  int rank(String role) => switch (role) {
    'writer' => 0,
    'artist' || 'penciller' || 'illustrator' => 1,
    'colorist' || 'inker' => 2,
    _ => 3,
  };
  authors.sort((a, b) => rank(a.role).compareTo(rank(b.role)));
  return authors;
}

/// Local rating from Komga age rating + adult signals.
/// Age rating 18+ (or an `adult`/`nsfw` tag/label) is
/// explicit, 16/17 questionable, known lower ages safe;
/// unknown stays safe only with no adult signal — the
/// server's own library/label restrictions already ran.
Rating komgaRating({
  int? ageRating,
  Iterable<String> tags = const [],
  Iterable<String> labels = const [],
}) {
  final Set<String> signals = {
    for (final String value in [...tags, ...labels]) _tag(value),
  };
  if ((ageRating ?? 0) >= 18 ||
      signals.contains('adult') ||
      signals.contains('nsfw') ||
      signals.contains('explicit') ||
      signals.contains('pornographic')) {
    return Rating.e;
  }
  if ((ageRating ?? 0) >= 16 ||
      signals.contains('mature') ||
      signals.contains('questionable')) {
    return Rating.q;
  }
  return Rating.s;
}

String komgaBookThumbnailUrl(String base, String bookId) =>
    '$base/api/v1/books/${Uri.encodeComponent(bookId)}/thumbnail';

String komgaSeriesThumbnailUrl(String base, String seriesId) =>
    '$base/api/v1/series/${Uri.encodeComponent(seriesId)}/thumbnail';

String komgaPageUrl(String base, String bookId, int page) =>
    '$base/api/v1/books/${Uri.encodeComponent(bookId)}/pages/$page';

String komgaPageThumbnailUrl(String base, String bookId, int page) =>
    '${komgaPageUrl(base, bookId, page)}/thumbnail';

/// One book as a post root. [series] enriches tags/rating
/// when the caller already has it (detail/pool reads).
Post? komgaPostFromBook(
  String base,
  Map<String, dynamic> book, {
  Map<String, dynamic>? series,
}) {
  final String id = _string(book['id']) ?? '';
  if (id.isEmpty || book['deleted'] == true) return null;
  final String seriesId = _string(book['seriesId']) ?? '';
  final Map<String, dynamic> meta = _map(book['metadata']);
  final Map<String, dynamic> media = _map(book['media']);
  final Map<String, dynamic> seriesMeta = _map(series?['metadata']);
  final Map<String, dynamic> booksMeta = _map(series?['booksMetadata']);
  final int pages = _int(media['pagesCount']);
  final String mediaType = (_string(media['mediaType']) ?? '').toLowerCase();
  final bool epub = mediaType.contains('epub');
  final List<({String name, String role})> authors = komgaAuthors(meta);
  final List<({String name, String role})> seriesAuthors = authors.isEmpty
      ? komgaAuthors(booksMeta)
      : const [];
  final List<({String name, String role})> allAuthors = [
    ...authors,
    ...seriesAuthors,
  ];
  final List<String> tags = {
    for (final String tag in _strings(meta['tags'])) _tag(tag),
    for (final String tag in _strings(booksMeta['tags'])) _tag(tag),
    for (final String genre in _strings(seriesMeta['genres'])) _tag(genre),
    if (_string(seriesMeta['publisher']) != null)
      _tag(seriesMeta['publisher'] as String),
    if (_string(seriesMeta['language']) != null)
      _tag(seriesMeta['language'] as String),
    'komga',
    if (epub) 'epub',
  }.where((tag) => tag.isNotEmpty).toList();
  final Map<String, dynamic> progress = _map(book['readProgress']);
  final bool completed = progress['completed'] == true;
  final int progressPage = _int(progress['page']);
  final String seriesTitle =
      _string(book['seriesTitle']) ?? _string(seriesMeta['title']) ?? '';
  // §738: some books carry a hash filename as metadata
  // title (Okami 2026-12-19: "23c89dc5…" card); the real
  // title is the series/books title then, never the hash.
  String title = _string(meta['title']) ?? _string(book['name']) ?? 'Untitled';
  if (RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(title)) {
    title =
        _string(booksMeta['title']) ??
        (seriesTitle.isNotEmpty ? seriesTitle : title);
  }
  final String summary =
      _string(meta['summary']) ??
      _string(booksMeta['summary']) ??
      _string(seriesMeta['summary']) ??
      '';
  final int syntheticId = komgaBookPostId(base, id);
  registerKomgaRef(
    syntheticId,
    KomgaRef(base: base, kind: 'book', id: id, name: title),
  );
  registerKomgaRef(
    komgaBookPoolId(base, id),
    KomgaRef(base: base, kind: 'bookPool', id: id, bookId: id, name: title),
  );
  if (seriesId.isNotEmpty) {
    registerKomgaRef(
      komgaSeriesPoolId(base, seriesId),
      KomgaRef(
        base: base,
        kind: 'series',
        id: seriesId,
        name: seriesTitle.isEmpty ? null : seriesTitle,
      ),
    );
  }
  final List<int> children = [
    if (!epub)
      for (int page = 2; page <= pages; page++) komgaPagePostId(base, id, page),
  ];
  for (int page = 2; page <= pages && !epub; page++) {
    registerKomgaRef(
      komgaPagePostId(base, id, page),
      KomgaRef(base: base, kind: 'page', id: id, bookId: id, page: page),
    );
  }
  final String? firstAuthor = allAuthors.firstOrNull?.name;
  if (firstAuthor != null) {
    registerKomgaRef(
      komgaAuthorUserId(base, firstAuthor),
      KomgaRef(base: base, kind: 'author', id: firstAuthor, name: firstAuthor),
    );
  }
  return Post(
    id: syntheticId,
    file: epub || pages == 0
        ? komgaBookThumbnailUrl(base, id)
        : komgaPageUrl(base, id, 1),
    sample: komgaBookThumbnailUrl(base, id),
    preview: komgaBookThumbnailUrl(base, id),
    width: 600,
    height: 900,
    ext: epub ? 'txt' : 'jpg',
    size: _int(book['sizeBytes']),
    variants: null,
    tags: {
      'general': tags,
      if (allAuthors.isNotEmpty)
        'artist': [for (final author in allAuthors) _tag(author.name)],
      if (seriesTitle.isNotEmpty) 'series': [_tag(seriesTitle)],
    },
    uploaderId: firstAuthor == null ? 0 : komgaAuthorUserId(base, firstAuthor),
    uploaderName: firstAuthor,
    createdAt: _date(book['created']),
    updatedAt: _date(book['lastModified']),
    score: 0,
    vote: null,
    isDeleted: false,
    rating: komgaRating(
      ageRating: seriesMeta['ageRating'] is num
          ? _int(seriesMeta['ageRating'])
          : null,
      tags: tags,
      labels: _strings(seriesMeta['sharingLabels']),
    ),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      if (seriesTitle.isNotEmpty && seriesTitle != title)
        '$seriesTitle — $title'
      else
        title,
      if (pages > 0) '$pages pages',
      if (completed)
        'Read on Komga'
      else if (progressPage > 0)
        'Reading on Komga: page $progressPage of $pages',
      if (summary.isNotEmpty) summary,
    ].join('\n\n'),
    sources: [komgaBookUrl(base, id)],
    pools: [
      komgaBookPoolId(base, id),
      if (seriesId.isNotEmpty) komgaSeriesPoolId(base, seriesId),
    ],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// One page of a book as a child post.
Post komgaPostFromPage(
  String base,
  Map<String, dynamic> book,
  Map<String, dynamic> page, {
  Map<String, dynamic>? series,
}) {
  final String bookId = _string(book['id']) ?? '';
  final int number = _int(page['number']);
  final Post? root = komgaPostFromBook(base, book, series: series);
  final int syntheticId = komgaPagePostId(base, bookId, number);
  registerKomgaRef(
    syntheticId,
    KomgaRef(
      base: base,
      kind: 'page',
      id: bookId,
      bookId: bookId,
      page: number,
    ),
  );
  return Post(
    id: syntheticId,
    file: komgaPageUrl(base, bookId, number),
    // §738: Komga has no per-page thumbnail endpoint;
    // /pages/<n>/thumbnail 404ed every child thumb.
    // The page image itself is the preview (API key
    // rides via registerMediaApiKeyHeaders).
    sample: komgaPageUrl(base, bookId, number),
    preview: komgaPageUrl(base, bookId, number),
    width: _int(page['width']) > 0 ? _int(page['width']) : 600,
    height: _int(page['height']) > 0 ? _int(page['height']) : 900,
    ext: 'jpg',
    size: _int(page['sizeBytes']),
    variants: null,
    tags:
        root?.tags ??
        const {
          'general': ['komga'],
        },
    uploaderId: root?.uploaderId ?? 0,
    uploaderName: root?.uploaderName,
    createdAt: root?.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: root?.updatedAt,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: root?.rating ?? Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: root?.description ?? '',
    sources: [komgaBookUrl(base, bookId)],
    pools: root?.pools ?? const [],
    relationships: Relationships(
      parentId: komgaBookPostId(base, bookId),
      hasChildren: false,
      hasActiveChildren: false,
      children: const [],
    ),
  );
}

class KomgaSearchQuery {
  const KomgaSearchQuery({
    this.text = '',
    this.author,
    this.tag,
    this.genre,
    this.publisher,
    this.language,
    this.library,
    this.poolRef,
    this.bookId,
    this.rating,
    this.readStatus,
    this.order = 'created,desc',
    this.onDeck = false,
  });

  final String text;
  final String? author;
  final String? tag;
  final String? genre;
  final String? publisher;
  final String? language;

  /// Library name or id (`library:`).
  final String? library;

  /// `series:<id>` / `collection:<id>` / `readlist:<id>` or
  /// a synthetic pool id resolved through the registry.
  final String? poolRef;

  /// Komga book id (`id:<uuid>`).
  final String? bookId;
  final String? rating;

  /// `UNREAD` / `IN_PROGRESS` / `READ`.
  final String? readStatus;
  final String order;
  final bool onDeck;
}

/// Translates the Gallery tag box to Komga book search.
/// Plain words are full-text; `user:`/`artist:` author,
/// `tag:`/`genre:`/`publisher:`/`language:`/`library:`
/// conditions, `pool:` a series/collection/read list,
/// `id:` one book, `rating:` local, `read:` progress,
/// `ondeck:` continue reading, `order:` sort.
KomgaSearchQuery komgaSearchQuery(String tags) {
  final List<String> words = [];
  String? author;
  String? tag;
  String? genre;
  String? publisher;
  String? language;
  String? library;
  String? poolRef;
  String? bookId;
  String? rating;
  String? readStatus;
  String order = 'created,desc';
  bool onDeck = false;
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String lower = raw.toLowerCase();
    String value() => raw.substring(raw.indexOf(':') + 1).replaceAll('_', ' ');
    if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      author = value();
    } else if (lower.startsWith('tag:')) {
      tag = value();
    } else if (lower.startsWith('genre:')) {
      genre = value();
    } else if (lower.startsWith('publisher:')) {
      publisher = value();
    } else if (lower.startsWith('language:')) {
      language = value();
    } else if (lower.startsWith('library:')) {
      library = value();
    } else if (lower.startsWith('pool:')) {
      poolRef = raw.substring(5);
    } else if (lower.startsWith('id:')) {
      bookId = raw.substring(3);
    } else if (lower.startsWith('rating:')) {
      rating = lower.substring(7);
    } else if (lower.startsWith('read:')) {
      readStatus = switch (lower.substring(5)) {
        'read' || 'completed' || 'finished' => 'READ',
        'progress' || 'in_progress' || 'reading' => 'IN_PROGRESS',
        'unread' => 'UNREAD',
        _ => null,
      };
    } else if (lower == 'ondeck:' || lower == 'ondeck:true') {
      onDeck = true;
    } else if (lower.startsWith('order:')) {
      order = switch (lower.substring(6)) {
        'date_asc' || 'oldest' => 'created,asc',
        'title' || 'name' => 'metadata.titleSort,asc',
        'updated' => 'lastModified,desc',
        _ => 'created,desc',
      };
    } else if (lower.startsWith('type:') || lower.startsWith('fav:')) {
      // No Komga equivalent: dropped, never faked. `fav:`
      // is handled by the caller as an honest error.
      if (lower.startsWith('fav:')) poolRef = 'fav:${value()}';
      continue;
    } else if (lower.contains(':')) {
      continue;
    } else {
      words.add(raw.replaceAll('_', ' '));
    }
  }
  return KomgaSearchQuery(
    text: words.join(' '),
    author: author,
    tag: tag,
    genre: genre,
    publisher: publisher,
    language: language,
    library: library,
    poolRef: poolRef,
    bookId: bookId,
    rating: rating,
    readStatus: readStatus,
    order: order,
    onDeck: onDeck,
  );
}

typedef KomgaPage = ({List<Post> posts, bool hasNext});

List<Map<String, dynamic>> _content(Object? data) =>
    _maps(_map(data)['content']);

bool _hasNext(Object? data, int page, int count, int limit) {
  final Map<String, dynamic> map = _map(data);
  if (map['last'] is bool) return !(map['last'] as bool);
  final int totalPages = _int(map['totalPages']);
  if (totalPages > 0) return page + 1 < totalPages;
  return count >= limit;
}

Map<String, Object?> _condition(String field, Object? value) => {
  field: {'operator': 'is', 'value': value},
};

Future<String?> _libraryId(
  Dio dio, {
  required String base,
  required String? apiKey,
  required String library,
  CancelToken? cancelToken,
}) async {
  final Object? data = await komgaApi(
    dio,
    base: base,
    apiKey: apiKey,
    path: '/libraries',
    cancelToken: cancelToken,
  );
  for (final Map<String, dynamic> item in _maps(data)) {
    if (_string(item['id']) == library ||
        (_string(item['name']) ?? '').toLowerCase() == library.toLowerCase()) {
      return _string(item['id']);
    }
  }
  return null;
}

/// Books of one series/collection/read list, in order.
Future<List<Map<String, dynamic>>> komgaPoolBooks(
  Dio dio, {
  required String base,
  required String? apiKey,
  required String kind,
  required String id,
  CancelToken? cancelToken,
}) async {
  if (kind == 'readlist') {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/readlists/${Uri.encodeComponent(id)}/books',
      query: const {'unpaged': 'true'},
      cancelToken: cancelToken,
    );
    return _content(data);
  }
  if (kind == 'collection') {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/collections/${Uri.encodeComponent(id)}',
      cancelToken: cancelToken,
    );
    final List<Map<String, dynamic>> books = [];
    for (final String seriesId in _strings(_map(data)['seriesIds'])) {
      books.addAll(
        await komgaPoolBooks(
          dio,
          base: base,
          apiKey: apiKey,
          kind: 'series',
          id: seriesId,
          cancelToken: cancelToken,
        ),
      );
    }
    return books;
  }
  final Object? data = await komgaApi(
    dio,
    base: base,
    apiKey: apiKey,
    path: '/series/${Uri.encodeComponent(id)}/books',
    query: const {'unpaged': 'true', 'sort': 'metadata.numberSort,asc'},
    cancelToken: cancelToken,
  );
  return _content(data);
}

Future<Map<String, dynamic>?> komgaSeries(
  Dio dio, {
  required String base,
  required String? apiKey,
  required String seriesId,
  CancelToken? cancelToken,
}) async {
  try {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/series/${Uri.encodeComponent(seriesId)}',
      cancelToken: cancelToken,
    );
    final Map<String, dynamic> series = _map(data);
    return series.isEmpty ? null : series;
  } on KomgaException {
    return null;
  }
}

/// One search page of books. Series metadata is fetched
/// per distinct series (bounded) so rating/tags are known
/// before anything paints.
Future<KomgaPage> komgaSearchPage(
  Dio dio, {
  required String base,
  required String? apiKey,
  required KomgaSearchQuery query,
  int page = 0,
  int limit = 30,
  CancelToken? cancelToken,
}) async {
  registerMediaApiKeyHeaders(base, apiKey: apiKey);
  if (query.poolRef != null && query.poolRef!.startsWith('fav:')) {
    throw const KomgaException(
      'Komga has no favorites/likes to list. Use read:read '
      'or ondeck: for your reading progress instead.',
    );
  }
  final List<Map<String, dynamic>> rows;
  bool hasNext = false;
  if (query.bookId != null) {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/books/${Uri.encodeComponent(query.bookId!)}',
      cancelToken: cancelToken,
    );
    rows = [_map(data)];
  } else if (query.poolRef != null) {
    final String ref = query.poolRef!;
    String kind = 'series';
    String id = ref;
    final int split = ref.indexOf(':');
    if (split > 0) {
      kind = ref.substring(0, split).toLowerCase();
      id = ref.substring(split + 1);
    } else {
      final KomgaRef? known = komgaRefForId(int.tryParse(ref) ?? -1);
      if (known != null) {
        kind = known.kind;
        id = known.id;
      }
    }
    if (kind == 'bookPool') {
      final Object? data = await komgaApi(
        dio,
        base: base,
        apiKey: apiKey,
        path: '/books/${Uri.encodeComponent(id)}',
        cancelToken: cancelToken,
      );
      rows = [_map(data)];
    } else {
      rows = await komgaPoolBooks(
        dio,
        base: base,
        apiKey: apiKey,
        kind: kind,
        id: id,
        cancelToken: cancelToken,
      );
    }
  } else if (query.onDeck) {
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/books/ondeck',
      query: {'page': page, 'size': limit},
      cancelToken: cancelToken,
    );
    rows = _content(data);
    hasNext = _hasNext(data, page, rows.length, limit);
  } else {
    final List<Map<String, Object?>> conditions = [];
    if (query.library != null) {
      final String? libraryId = await _libraryId(
        dio,
        base: base,
        apiKey: apiKey,
        library: query.library!,
        cancelToken: cancelToken,
      );
      if (libraryId == null) {
        throw KomgaException(
          'No Komga library named ${query.library} is '
          'shared with your user.',
        );
      }
      conditions.add(_condition('libraryId', libraryId));
    }
    if (query.author != null) {
      conditions.add({
        'author': {
          'operator': 'is',
          'value': {'name': query.author},
        },
      });
    }
    if (query.tag != null) conditions.add(_condition('tag', query.tag));
    if (query.genre != null) {
      conditions.add(_condition('genre', query.genre));
    }
    if (query.publisher != null) {
      conditions.add(_condition('publisher', query.publisher));
    }
    if (query.language != null) {
      conditions.add(_condition('language', query.language));
    }
    if (query.readStatus != null) {
      conditions.add(_condition('readStatus', query.readStatus));
    }
    // §702: boolean conditions use isTrue/isFalse;
    // {operator:is,value:false} is a 400 on Komga.
    conditions.add({
      'deleted': {'operator': 'isFalse'},
    });
    final Object? data = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/books/list',
      method: 'POST',
      query: {'page': page, 'size': limit, 'sort': query.order},
      body: {
        if (query.text.isNotEmpty) 'fullTextSearch': query.text,
        'condition': {'allOf': conditions},
      },
      cancelToken: cancelToken,
    );
    rows = _content(data);
    hasNext = _hasNext(data, page, rows.length, limit);
  }
  final Map<String, Map<String, dynamic>?> seriesById = {};
  final List<Post> posts = [];
  for (final Map<String, dynamic> book in rows) {
    final String seriesId = _string(book['seriesId']) ?? '';
    if (seriesId.isNotEmpty && !seriesById.containsKey(seriesId)) {
      seriesById[seriesId] = seriesById.length < 12
          ? await komgaSeries(
              dio,
              base: base,
              apiKey: apiKey,
              seriesId: seriesId,
              cancelToken: cancelToken,
            )
          : null;
    }
    final Post? post = komgaPostFromBook(
      base,
      book,
      series: seriesById[seriesId],
    );
    if (post == null) continue;
    if (query.rating != null && post.rating.name != query.rating) {
      continue;
    }
    if (query.author != null &&
        !(post.uploaderName ?? '').toLowerCase().contains(
          query.author!.toLowerCase(),
        ) &&
        !(post.tags['artist'] ?? const []).contains(_tag(query.author!))) {
      continue;
    }
    posts.add(post);
  }
  return (posts: posts, hasNext: hasNext);
}

/// Detail of one synthetic id (book root or page child).
Future<Post> komgaSubmission(
  Dio dio, {
  required String base,
  required String? apiKey,
  required int syntheticId,
  CancelToken? cancelToken,
}) async {
  registerMediaApiKeyHeaders(base, apiKey: apiKey);
  final KomgaRef? ref = komgaRefForId(syntheticId);
  if (ref == null || (ref.kind != 'book' && ref.kind != 'page')) {
    throw const KomgaException(
      'That Komga book is not loaded yet. Open it from a '
      'Gallery search on your Komga source first.',
    );
  }
  final String bookId = ref.bookId ?? ref.id;
  final Object? data = await komgaApi(
    dio,
    base: base,
    apiKey: apiKey,
    path: '/books/${Uri.encodeComponent(bookId)}',
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> book = _map(data);
  final String seriesId = _string(book['seriesId']) ?? '';
  final Map<String, dynamic>? series = seriesId.isEmpty
      ? null
      : await komgaSeries(
          dio,
          base: base,
          apiKey: apiKey,
          seriesId: seriesId,
          cancelToken: cancelToken,
        );
  if (ref.kind == 'page') {
    final Object? pagesData = await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/books/${Uri.encodeComponent(bookId)}/pages',
      cancelToken: cancelToken,
    );
    for (final Map<String, dynamic> page in _maps(pagesData)) {
      if (_int(page['number']) == ref.page) {
        return komgaPostFromPage(base, book, page, series: series);
      }
    }
    throw const KomgaException('That Komga page was not found.');
  }
  final Post? post = komgaPostFromBook(base, book, series: series);
  if (post == null) {
    throw const KomgaException('That Komga book is unavailable.');
  }
  return post;
}

/// Mark a book read/unread or set its page on the server
/// (the real Komga write; there is no like to fake).
Future<void> komgaMarkReadProgress(
  Dio dio, {
  required String base,
  required String? apiKey,
  required String bookId,
  int? page,
  bool? completed,
  CancelToken? cancelToken,
}) async {
  if (completed == false && page == null) {
    await komgaApi(
      dio,
      base: base,
      apiKey: apiKey,
      path: '/books/${Uri.encodeComponent(bookId)}/read-progress',
      method: 'DELETE',
      cancelToken: cancelToken,
    );
    return;
  }
  await komgaApi(
    dio,
    base: base,
    apiKey: apiKey,
    path: '/books/${Uri.encodeComponent(bookId)}/read-progress',
    method: 'PATCH',
    body: {
      if (page != null) 'page': page,
      if (completed != null) 'completed': completed,
    },
    cancelToken: cancelToken,
  );
}
