/// MangaDex manga/chapter parsing (§661): public API JSON
/// to [Post]. A manga is a Gallery post whose pool holds
/// its chapters in the chosen language; a chapter is a
/// pool post whose pages are children in the shared
/// reader (Grid / Read down / Sideways). Every chapter
/// credits its scanlation group, and descriptions credit
/// MangaDex — the API's acceptable-use rules, honored in
/// the UI. Content ratings map safe->s, suggestive->q,
/// erotica/pornographic->e, so the NSFW switch and the
/// hard prohibited rule apply like everywhere else.
library;

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

/// §672: chapters/manga already parsed this run, by
/// synthetic id. Pool pages resolve their postIds through
/// byIds; without a known-post registry (and no MangaDex
/// byIds branch) a 270-post pool opened as "No posts"
/// (Mimi English, Okami 2026-12-17) although the pool
/// itself had just listed every chapter.
final Map<int, Post> _mangaDexKnownPosts = {};

Post? mangaDexKnownPost(int syntheticId) => _mangaDexKnownPosts[syntheticId];

void registerMangaDexKnownPost(Post post) {
  if (_mangaDexKnownPosts.length > 4000 &&
      !_mangaDexKnownPosts.containsKey(post.id)) {
    _mangaDexKnownPosts.remove(_mangaDexKnownPosts.keys.first);
  }
  _mangaDexKnownPosts[post.id] = post;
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

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> _strings(Object? value) => [
  if (value is List)
    for (final Object? item in value)
      if (_string(item) != null) _string(item)!,
];

String mangaDexTag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_()\-]'), '');

DateTime _date(Object? value) =>
    DateTime.tryParse(_string(value) ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0);

/// Localized text: preferred language first (Spanish also
/// accepts `es-la`), then English, then any value.
String mangaDexLocalized(Object? value, String preferred) {
  final Map<String, dynamic> map = _map(value);
  for (final String code in [
    ...mangaDexLanguageVariants(preferred),
    'en',
    'ja-ro',
  ]) {
    final String? text = _string(map[code]);
    if (text != null) return text;
  }
  for (final Object? item in map.values) {
    final String? text = _string(item);
    if (text != null) return text;
  }
  return '';
}

Rating mangaDexRating(Object? contentRating) =>
    switch ((_string(contentRating) ?? '').toLowerCase()) {
      'suggestive' => Rating.q,
      'erotica' || 'pornographic' => Rating.e,
      _ => Rating.s,
    };

List<Map<String, dynamic>> _relationships(
  Map<String, dynamic> entity,
  String type,
) => [
  for (final Map<String, dynamic> rel in _maps(entity['relationships']))
    if (rel['type'] == type) rel,
];

List<String> _relationshipNames(Map<String, dynamic> entity, String type) => [
  for (final Map<String, dynamic> rel in _relationships(entity, type))
    if (_string(_map(rel['attributes'])['name']) != null)
      _string(_map(rel['attributes'])['name'])!,
];

String? _coverUrl(String mangaId, Map<String, dynamic> manga) {
  for (final Map<String, dynamic> rel in _relationships(manga, 'cover_art')) {
    final String? fileName = _string(_map(rel['attributes'])['fileName']);
    if (fileName != null) {
      return 'https://uploads.mangadex.org/covers/$mangaId/$fileName';
    }
  }
  return null;
}

/// Languages a manga lists as available, preferred first.
List<String> mangaDexAvailableLanguages(
  Map<String, dynamic> manga,
  String preferred,
) {
  final List<String> languages = _strings(
    _map(manga['attributes'])['availableTranslatedLanguages'],
  ).toSet().toList()..sort();
  final List<String> head = [
    for (final String code in mangaDexLanguageVariants(preferred))
      if (languages.contains(code)) code,
  ];
  return [...head, ...languages.where((code) => !head.contains(code))];
}

/// The pool language for [manga]: the preferred language
/// when available (Spanish accepts `es-la`), else the
/// first available language, else the preferred code.
String mangaDexPoolLanguage(Map<String, dynamic> manga, String preferred) {
  final List<String> languages = mangaDexAvailableLanguages(manga, preferred);
  return languages.isEmpty ? preferred : languages.first;
}

Map<String, List<String>> _mangaTags(
  Map<String, dynamic> manga,
  String preferred,
) {
  final Map<String, List<String>> tags = {};
  void add(String category, String raw) {
    final String tag = mangaDexTag(raw);
    if (tag.isEmpty) return;
    final List<String> list = tags.putIfAbsent(category, () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  final Map<String, dynamic> attrs = _map(manga['attributes']);
  for (final Map<String, dynamic> tag in _maps(attrs['tags'])) {
    final Map<String, dynamic> tagAttrs = _map(tag['attributes']);
    final String name = mangaDexLocalized(tagAttrs['name'], preferred);
    final String group = (_string(tagAttrs['group']) ?? 'general')
        .toLowerCase();
    add(group == 'content' ? 'general' : group, name);
  }
  for (final String name in [
    ..._relationshipNames(manga, 'author'),
    ..._relationshipNames(manga, 'artist'),
  ]) {
    add('artist', name);
  }
  add('general', 'mangadex');
  final String? status = _string(attrs['status']);
  if (status != null) add('general', status);
  final String? demographic = _string(attrs['publicationDemographic']);
  if (demographic != null) add('general', demographic);
  return tags;
}

/// One manga as a Gallery post (cover + description); its
/// chapters live in the language pool.
Post? mangaDexPostFromManga(
  Map<String, dynamic> manga, {
  required String preferredLanguage,
  String? poolLanguage,
}) {
  final String id = _string(manga['id']) ?? '';
  if (id.isEmpty) return null;
  final Map<String, dynamic> attrs = _map(manga['attributes']);
  final String title = mangaDexLocalized(attrs['title'], preferredLanguage);
  final String description = mangaDexLocalized(
    attrs['description'],
    preferredLanguage,
  );
  final String? cover = _coverUrl(id, manga);
  final List<String> languages = mangaDexAvailableLanguages(
    manga,
    preferredLanguage,
  );
  final String language =
      poolLanguage ?? mangaDexPoolLanguage(manga, preferredLanguage);
  final List<String> authors = [
    ..._relationshipNames(manga, 'author'),
    ..._relationshipNames(manga, 'artist'),
  ];
  registerMangaDexRef(
    mangaDexMangaPostId(id),
    MangaDexRef(
      kind: 'manga',
      id: id,
      mangaId: id,
      language: language,
      name: title.isEmpty ? null : title,
      languages: languages,
    ),
  );
  registerMangaDexRef(
    mangaDexPoolId(id, language),
    MangaDexRef(
      kind: 'pool',
      id: id,
      mangaId: id,
      language: language,
      name: title.isEmpty ? null : title,
      languages: languages,
    ),
  );
  final String? firstAuthor = authors.firstOrNull;
  if (firstAuthor != null) {
    registerMangaDexRef(
      mangaDexAuthorUserId(firstAuthor),
      MangaDexRef(kind: 'author', id: firstAuthor, name: firstAuthor),
    );
  }
  return Post(
    id: mangaDexMangaPostId(id),
    file: cover,
    sample: cover == null ? null : '$cover.512.jpg',
    preview: cover == null ? null : '$cover.256.jpg',
    width: 600,
    height: 900,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: _mangaTags(manga, preferredLanguage),
    uploaderId: firstAuthor == null ? 0 : mangaDexAuthorUserId(firstAuthor),
    uploaderName: firstAuthor,
    createdAt: _date(attrs['createdAt']),
    updatedAt: _date(attrs['updatedAt']),
    score: 0,
    vote: null,
    isDeleted: false,
    rating: mangaDexRating(attrs['contentRating']),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      if (title.isNotEmpty) title,
      if (authors.isNotEmpty) 'By ${authors.join(', ')}',
      if (languages.isNotEmpty)
        'Chapters: ${languages.map(mangaDexLanguageName).join(', ')}',
      if (description.isNotEmpty) description,
      'Source: MangaDex',
    ].join('\n\n'),
    sources: [mangaDexMangaUrl(id)],
    pools: [mangaDexPoolId(id, language)],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// Scanlation group names credited on a chapter.
List<String> mangaDexScanlationGroups(Map<String, dynamic> chapter) =>
    _relationshipNames(chapter, 'scanlation_group');

String mangaDexChapterLabel(Map<String, dynamic> chapter) {
  final Map<String, dynamic> attrs = _map(chapter['attributes']);
  final String? volume = _string(attrs['volume']);
  final String? number = _string(attrs['chapter']);
  final String? title = _string(attrs['title']);
  return [
    if (volume != null) 'Vol. $volume',
    if (number != null) 'Chapter $number' else 'Oneshot',
    if (title != null) title,
  ].join(' — ');
}

/// §682 short tile badge: `Vol. 2 · Ch. 12.5` / `Ch. 12`
/// / `Oneshot`, so pool chapters sharing the manga cover
/// are tellable apart at a glance (Okami 2026-12-18:
/// 1282 identical covers, no number anywhere).
String mangaDexChapterBadge(Map<String, dynamic> chapter) {
  final Map<String, dynamic> attrs = _map(chapter['attributes']);
  final String? volume = _string(attrs['volume']);
  final String? number = _string(attrs['chapter']);
  return [
    if (volume != null) 'Vol. $volume',
    if (number != null) 'Ch. $number' else 'Oneshot',
  ].join(' · ');
}

/// §682 chapter UUID from a chapter post's source link.
String? mangaDexChapterUuid(Post post) {
  for (final String source in post.sources) {
    final MangaDexLink? link = parseMangaDexLink(source);
    if (link != null && link.kind == 'chapter') return link.id;
  }
  return null;
}

bool isMangaDexChapterPost(Post post) => mangaDexChapterUuid(post) != null;

/// §682 badge parsed back from a chapter post (its first
/// description line is the chapter label since §682).
String? mangaDexChapterBadgeFromPost(Post post) {
  if (!isMangaDexChapterPost(post)) return null;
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

/// §682 tile subtitle for a chapter: scanlator + publish
/// date, instead of repeating the manga author on every
/// chapter tile.
String? mangaDexChapterTileSubtitle(Post post) {
  if (!isMangaDexChapterPost(post)) return null;
  final List<String> groups = (post.tags['scanlator'] ?? const <String>[])
      .map((tag) => tag.replaceAll('_', ' '))
      .toList();
  final DateTime date = post.createdAt;
  final String? day = date.millisecondsSinceEpoch == 0
      ? null
      : '${date.year}-${date.month.toString().padLeft(2, '0')}-'
            '${date.day.toString().padLeft(2, '0')}';
  final String subtitle = [
    if (groups.isNotEmpty) groups.join(', '),
    ?day,
  ].join(' · ');
  return subtitle.isEmpty ? null : subtitle;
}

/// One chapter as a pool post. [pageUrls] (from the
/// at-home server) fills the reader children; without it
/// the manga cover stands in until the detail resolves
/// the temporary page URLs.
Post? mangaDexPostFromChapter(
  Map<String, dynamic> chapter, {
  required Map<String, dynamic> manga,
  required String preferredLanguage,
  List<String> pageUrls = const [],
}) {
  final String id = _string(chapter['id']) ?? '';
  final String mangaId = _string(manga['id']) ?? '';
  if (id.isEmpty || mangaId.isEmpty) return null;
  final Map<String, dynamic> attrs = _map(chapter['attributes']);
  final String language = _string(attrs['translatedLanguage']) ?? 'en';
  final int pages = attrs['pages'] is num
      ? (attrs['pages'] as num).round()
      : pageUrls.length;
  final String? externalUrl = _string(attrs['externalUrl']);
  final List<String> groups = mangaDexScanlationGroups(chapter);
  final String? cover = _coverUrl(mangaId, manga);
  final String mangaTitle = mangaDexLocalized(
    _map(manga['attributes'])['title'],
    preferredLanguage,
  );
  final String label = mangaDexChapterLabel(chapter);
  registerMangaDexRef(
    mangaDexChapterPostId(id),
    MangaDexRef(
      kind: 'chapter',
      id: id,
      mangaId: mangaId,
      chapterId: id,
      language: language,
      name: label,
      languages: mangaDexAvailableLanguages(manga, preferredLanguage),
    ),
  );
  // §703 chapter pool ref: resolves to the chapter's
  // pages, never the whole manga folder.
  registerMangaDexRef(
    mangaDexChapterPoolId(id),
    MangaDexRef(
      kind: 'chapterPool',
      id: id,
      mangaId: mangaId,
      chapterId: id,
      language: language,
      name: label,
      languages: mangaDexAvailableLanguages(manga, preferredLanguage),
    ),
  );
  final List<int> children = [
    for (int page = 2; page <= pages; page++) mangaDexPagePostId(id, page),
  ];
  for (int page = 2; page <= pages; page++) {
    registerMangaDexRef(
      mangaDexPagePostId(id, page),
      MangaDexRef(
        kind: 'page',
        id: id,
        mangaId: mangaId,
        chapterId: id,
        language: language,
        page: page,
        name: label,
      ),
    );
  }
  final Map<String, List<String>> tags = _mangaTags(manga, preferredLanguage);
  void addTag(String category, String raw) {
    final String tag = mangaDexTag(raw);
    if (tag.isEmpty) return;
    final List<String> list = tags.putIfAbsent(category, () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  for (final String group in groups) {
    addTag('scanlator', group);
  }
  // Metatags keep their colon/dot (mangaDexTag would
  // strip both: `languageen`, `chapter125`).
  void addMetaTag(String tag) {
    final List<String> list = tags.putIfAbsent('general', () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  addMetaTag('language:$language');
  // §682 volume/chapter as tags: detail metadata and
  // in-pool filtering can tell chapters apart too.
  final String? volume = _string(attrs['volume']);
  final String? number = _string(attrs['chapter']);
  if (volume != null) addMetaTag('volume:$volume');
  if (number != null) addMetaTag('chapter:$number');
  final List<String> authors = [
    ..._relationshipNames(manga, 'author'),
    ..._relationshipNames(manga, 'artist'),
  ];
  return Post(
    id: mangaDexChapterPostId(id),
    file: pageUrls.isNotEmpty ? pageUrls.first : cover,
    // §702: vision/reader showed the manga cover
    // repeated as page 1 (sample/preview won over file).
    sample: pageUrls.isNotEmpty
        ? pageUrls.first
        : cover == null
        ? null
        : '$cover.512.jpg',
    preview: pageUrls.isNotEmpty
        ? pageUrls.first
        : cover == null
        ? null
        : '$cover.256.jpg',
    width: 800,
    height: 1200,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: authors.isEmpty ? 0 : mangaDexAuthorUserId(authors.first),
    uploaderName: authors.firstOrNull,
    createdAt: _date(attrs['publishAt'] ?? attrs['readableAt']),
    updatedAt: _date(attrs['updatedAt']),
    score: 0,
    vote: null,
    isDeleted: false,
    rating: mangaDexRating(_map(manga['attributes'])['contentRating']),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      // §682 label first: the tile strip titles a post by
      // its first description line, and every chapter used
      // to title itself with the manga name, so a pool of
      // 1282 chapters showed 1282 identical tiles.
      label,
      if (mangaTitle.isNotEmpty) mangaTitle,
      'Language: ${mangaDexLanguageName(language)}',
      if (groups.isNotEmpty)
        'Scanlation by ${groups.join(', ')} (via MangaDex)'
      else
        'Via MangaDex',
      if (pages > 0) '$pages pages',
      if (externalUrl != null)
        'This chapter is hosted externally: $externalUrl',
    ].join('\n\n'),
    sources: [mangaDexChapterUrl(id), ?externalUrl],
    // §703: the chapter's own pool (pages) first, then
    // the manga folder pool it lives in.
    pools: [mangaDexChapterPoolId(id), mangaDexPoolId(mangaId, language)],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
}

/// One chapter page as a child post.
Post mangaDexPostFromPage({
  required Map<String, dynamic> chapter,
  required Map<String, dynamic> manga,
  required String preferredLanguage,
  required int page,
  required String url,
}) {
  final Post root = mangaDexPostFromChapter(
    chapter,
    manga: manga,
    preferredLanguage: preferredLanguage,
  )!;
  final String chapterId = _string(chapter['id']) ?? '';
  return root.copyWith(
    id: mangaDexPagePostId(chapterId, page),
    file: url,
    sample: url,
    preview: url,
    description: '${root.description}\n\nPage $page',
    relationships: Relationships(
      parentId: mangaDexChapterPostId(chapterId),
      hasChildren: false,
      hasActiveChildren: false,
      children: const [],
    ),
  );
}

class MangaDexSearchQuery {
  const MangaDexSearchQuery({
    this.title = '',
    this.author,
    this.tagNames = const [],
    this.excludedTagNames = const [],
    this.language,
    this.poolRef,
    this.postId,
    this.rating,
    this.order = 'latestUploadedChapter',
    this.follows = false,
  });

  final String title;
  final String? author;
  final List<String> tagNames;
  final List<String> excludedTagNames;

  /// `lang:<code>` chapter/pool language override.
  final String? language;

  /// Synthetic pool id from `pool:<id>`.
  final String? poolRef;
  final int? postId;
  final String? rating;
  final String order;
  final bool follows;
}

/// Translates the Gallery tag box to MangaDex search.
/// Plain words are the title; `user:`/`artist:` author,
/// `tag:` matches a MangaDex tag name, `-tag`
/// excludes, `lang:` picks the pool language, `pool:` /
/// `id:` resolve synthetic ids, `rating:` maps to
/// content ratings.
MangaDexSearchQuery mangaDexSearchQuery(String tags) {
  final List<String> words = [];
  final List<String> tagNames = [];
  final List<String> excluded = [];
  String? author;
  String? language;
  String? poolRef;
  int? postId;
  String? rating;
  String order = 'latestUploadedChapter';
  bool follows = false;
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String lower = raw.toLowerCase();
    String value() => raw.substring(raw.indexOf(':') + 1).replaceAll('_', ' ');
    if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      author = value();
    } else if (lower.startsWith('tag:') || lower.startsWith('genre:')) {
      tagNames.add(value());
    } else if (lower.startsWith('lang:') || lower.startsWith('language:')) {
      language = value().trim().toLowerCase();
    } else if (lower.startsWith('pool:')) {
      poolRef = raw.substring(5);
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(raw.substring(3));
    } else if (lower.startsWith('fav:') ||
        lower.startsWith('follows:') ||
        lower == 'follows') {
      follows = true;
    } else if (lower.startsWith('rating:')) {
      rating = lower.substring(7);
    } else if (lower.startsWith('order:')) {
      order = switch (lower.substring(6)) {
        'score' || 'popular' => 'followedCount',
        'date_asc' || 'oldest' => 'createdAtAsc',
        'title' || 'name' => 'title',
        _ => 'latestUploadedChapter',
      };
    } else if (raw.startsWith('-') && raw.length > 1) {
      excluded.add(raw.substring(1).replaceAll('_', ' '));
    } else if (lower.contains(':')) {
      continue;
    } else {
      words.add(raw);
    }
  }
  return MangaDexSearchQuery(
    title: words.join(' '),
    author: author,
    tagNames: tagNames,
    excludedTagNames: excluded,
    language: language,
    poolRef: poolRef,
    postId: postId,
    rating: rating,
    order: order,
    follows: follows,
  );
}

const List<String> _includes = ['cover_art', 'author', 'artist'];

List<String> _contentRatings(String? rating) => switch (rating) {
  's' || 'safe' => const ['safe'],
  'q' || 'questionable' || 'suggestive' => const ['suggestive'],
  'e' || 'explicit' => const ['erotica', 'pornographic'],
  _ => const ['safe', 'suggestive', 'erotica', 'pornographic'],
};

Future<List<String>> _tagIds(
  Dio dio,
  List<String> names, {
  CancelToken? cancelToken,
}) async {
  if (names.isEmpty) return const [];
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga/tag',
    cancelToken: cancelToken,
  );
  final Map<String, String> byName = {};
  for (final Map<String, dynamic> tag in _maps(_map(data)['data'])) {
    final String? id = _string(tag['id']);
    if (id == null) continue;
    final Map<String, dynamic> namesMap = _map(_map(tag['attributes'])['name']);
    for (final Object? value in namesMap.values) {
      final String? name = _string(value);
      if (name != null) byName[name.toLowerCase()] = id;
    }
  }
  return [
    for (final String name in names)
      if (byName[name.toLowerCase()] != null) byName[name.toLowerCase()]!,
  ];
}

Future<List<String>> _authorIds(
  Dio dio,
  String name, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/author',
    query: {'name': name, 'limit': 20},
    cancelToken: cancelToken,
  );
  return [
    for (final Map<String, dynamic> author in _maps(_map(data)['data']))
      if (_string(author['id']) != null) _string(author['id'])!,
  ];
}

/// One page of manga search results as Gallery posts.
Future<List<Post>> mangaDexSearchPage(
  Dio dio, {
  required MangaDexSearchQuery query,
  required String preferredLanguage,
  int page = 1,
  int limit = 30,
  CancelToken? cancelToken,
}) async {
  final List<String> includedTags = await _tagIds(
    dio,
    query.tagNames,
    cancelToken: cancelToken,
  );
  final List<String> excludedTags = await _tagIds(
    dio,
    query.excludedTagNames,
    cancelToken: cancelToken,
  );
  final List<String> authors = query.author == null
      ? const []
      : await _authorIds(dio, query.author!, cancelToken: cancelToken);
  if (query.author != null && authors.isEmpty) return const [];
  final Map<String, Object?> params = {
    'limit': limit.clamp(1, 100),
    'offset': (page - 1) * limit.clamp(1, 100),
    'includes[]': _includes,
    'contentRating[]': _contentRatings(query.rating),
    'hasAvailableChapters': 'true',
    if (query.title.isNotEmpty) 'title': query.title,
    if (includedTags.isNotEmpty) 'includedTags[]': includedTags,
    if (excludedTags.isNotEmpty) 'excludedTags[]': excludedTags,
    if (authors.isNotEmpty) 'authors[]': authors,
    if (query.language != null)
      'availableTranslatedLanguage[]': mangaDexLanguageVariants(
        query.language!,
      ),
  };
  params[switch (query.order) {
    'followedCount' => 'order[followedCount]',
    'createdAtAsc' => 'order[createdAt]',
    'title' => 'order[title]',
    _ => 'order[latestUploadedChapter]',
  }] = query.order == 'createdAtAsc' || query.order == 'title'
      ? 'asc'
      : 'desc';
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga',
    query: params,
    cancelToken: cancelToken,
  );
  return [
    for (final Map<String, dynamic> manga in _maps(_map(data)['data']))
      if (mangaDexPostFromManga(
            manga,
            preferredLanguage: preferredLanguage,
            poolLanguage: query.language,
          )
          case final Post post)
        post,
  ];
}

/// One manga by UUID, with cover/author/artist expanded.
Future<Map<String, dynamic>> mangaDexManga(
  Dio dio,
  String mangaId, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga/${Uri.encodeComponent(mangaId)}',
    query: const {'includes[]': _includes},
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> manga = _map(_map(data)['data']);
  if (manga.isEmpty) {
    throw const MangaDexException('That manga was not found on MangaDex.');
  }
  return manga;
}

/// Chapters of one manga in [language], reading order,
/// one entry per volume+chapter (first scanlation group
/// wins; its credit stays on the chapter). External-only
/// chapters keep their external link in the description.
Future<List<Post>> mangaDexChapters(
  Dio dio, {
  required Map<String, dynamic> manga,
  required String language,
  required String preferredLanguage,
  CancelToken? cancelToken,
}) async {
  final String mangaId = _string(manga['id']) ?? '';
  final List<Post> chapters = [];
  final Set<String> seen = {};
  for (int offset = 0; ; offset += 500) {
    final Object? data = await mangaDexApi(
      dio,
      path: '/manga/${Uri.encodeComponent(mangaId)}/feed',
      query: {
        'limit': 500,
        'offset': offset,
        'translatedLanguage[]': mangaDexLanguageVariants(language),
        'includes[]': const ['scanlation_group'],
        'order[volume]': 'asc',
        'order[chapter]': 'asc',
        'order[publishAt]': 'asc',
        'contentRating[]': _contentRatings(null),
      },
      cancelToken: cancelToken,
    );
    final List<Map<String, dynamic>> rows = _maps(_map(data)['data']);
    for (final Map<String, dynamic> chapter in rows) {
      final Map<String, dynamic> attrs = _map(chapter['attributes']);
      final String key =
          '${attrs['volume'] ?? ''}/${attrs['chapter'] ?? chapter['id']}';
      if (!seen.add(key)) continue;
      final Post? post = mangaDexPostFromChapter(
        chapter,
        manga: manga,
        preferredLanguage: preferredLanguage,
      );
      if (post != null) {
        registerMangaDexKnownPost(post);
        chapters.add(post);
      }
    }
    final int total = _map(data)['total'] is num
        ? (_map(data)['total'] as num).round()
        : offset + rows.length;
    if (rows.isEmpty || offset + rows.length >= total) break;
  }
  return chapters;
}

typedef _AtHome = ({
  String baseUrl,
  String hash,
  List<String> data,
  List<String> dataSaver,
});

Future<_AtHome?> _mangaDexAtHome(
  Dio dio,
  String chapterId, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/at-home/server/${Uri.encodeComponent(chapterId)}',
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> root = _map(data);
  final String? baseUrl = _string(root['baseUrl']);
  final Map<String, dynamic> chapter = _map(root['chapter']);
  final String? hash = _string(chapter['hash']);
  if (baseUrl == null || hash == null) return null;
  return (
    baseUrl: baseUrl,
    hash: hash,
    data: _strings(chapter['data']),
    dataSaver: _strings(chapter['dataSaver']),
  );
}

/// Temporary page URLs for one chapter from the at-home
/// server. Never cached beyond the detail read: the
/// base URL expires.
Future<List<String>> mangaDexChapterPageUrls(
  Dio dio,
  String chapterId, {
  CancelToken? cancelToken,
}) async {
  final _AtHome? atHome = await _mangaDexAtHome(
    dio,
    chapterId,
    cancelToken: cancelToken,
  );
  if (atHome == null) return const [];
  return [
    for (final String file in atHome.data)
      '${atHome.baseUrl}/data/${atHome.hash}/$file',
  ];
}

/// §682 first-page tile preview (data-saver tier), cached
/// in memory under the at-home URL's short life and
/// de-duplicated in flight, so a visible pool grid asks
/// once per chapter instead of painting the manga cover
/// 1282 times. External-only chapters have no pages here
/// and keep the cover. Failures return null (cover stays,
/// badge still tells chapters apart) and are not cached.
final Map<String, ({String url, DateTime expires})> _firstPageCache = {};
final Map<String, Future<String?>> _firstPageInFlight = {};

Future<String?> mangaDexFirstPagePreview(
  Dio dio,
  Post post, {
  CancelToken? cancelToken,
}) {
  final String? chapterId = mangaDexChapterUuid(post);
  if (chapterId == null || post.description.contains('hosted externally')) {
    return Future<String?>.value(null);
  }
  final ({String url, DateTime expires})? cached = _firstPageCache[chapterId];
  if (cached != null && cached.expires.isAfter(DateTime.now())) {
    return Future<String?>.value(cached.url);
  }
  return _firstPageInFlight.putIfAbsent(chapterId, () async {
    try {
      final _AtHome? atHome = await _mangaDexAtHome(
        dio,
        chapterId,
        cancelToken: cancelToken,
      );
      final String? file =
          atHome?.dataSaver.firstOrNull ?? atHome?.data.firstOrNull;
      if (atHome == null || file == null) return null;
      final String tier = atHome.dataSaver.isNotEmpty ? 'data-saver' : 'data';
      final String url = '${atHome.baseUrl}/$tier/${atHome.hash}/$file';
      if (_firstPageCache.length > 2000) _firstPageCache.clear();
      _firstPageCache[chapterId] = (
        url: url,
        expires: DateTime.now().add(const Duration(minutes: 10)),
      );
      return url;
    } on Object {
      return null;
    } finally {
      _firstPageInFlight.remove(chapterId);
    }
  });
}

/// One chapter by UUID with its manga and scanlator.
Future<({Map<String, dynamic> chapter, Map<String, dynamic> manga})>
mangaDexChapter(Dio dio, String chapterId, {CancelToken? cancelToken}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/chapter/${Uri.encodeComponent(chapterId)}',
    query: const {
      'includes[]': ['scanlation_group', 'manga'],
    },
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> chapter = _map(_map(data)['data']);
  if (chapter.isEmpty) {
    throw const MangaDexException('That chapter was not found on MangaDex.');
  }
  String mangaId = '';
  Map<String, dynamic> manga = const {};
  for (final Map<String, dynamic> rel in _relationships(chapter, 'manga')) {
    mangaId = _string(rel['id']) ?? '';
    if (_map(rel['attributes']).isNotEmpty) manga = rel;
  }
  if (mangaId.isEmpty) {
    throw const MangaDexException('That chapter has no manga on MangaDex.');
  }
  // The expanded manga relationship carries no cover or
  // authors; read the manga itself for the full post.
  manga = await mangaDexManga(dio, mangaId, cancelToken: cancelToken);
  return (chapter: chapter, manga: manga);
}

/// Detail for a synthetic MangaDex post id (manga,
/// chapter or page), resolving page URLs fresh.
Future<Post> mangaDexSubmission(
  Dio dio,
  int syntheticId, {
  required String preferredLanguage,
  CancelToken? cancelToken,
}) async {
  final MangaDexRef? ref = mangaDexRefForId(syntheticId);
  if (ref == null) {
    throw const MangaDexException(
      'That MangaDex item is not loaded yet. Open it from '
      'a Gallery search or a pool first.',
    );
  }
  switch (ref.kind) {
    case 'manga':
      final Map<String, dynamic> manga = await mangaDexManga(
        dio,
        ref.id,
        cancelToken: cancelToken,
      );
      return mangaDexPostFromManga(
        manga,
        preferredLanguage: preferredLanguage,
        poolLanguage: ref.language,
      )!;
    case 'chapter':
    case 'page':
      final (:chapter, :manga) = await mangaDexChapter(
        dio,
        ref.chapterId ?? ref.id,
        cancelToken: cancelToken,
      );
      final List<String> urls = await mangaDexChapterPageUrls(
        dio,
        ref.chapterId ?? ref.id,
        cancelToken: cancelToken,
      );
      if (ref.kind == 'page') {
        final int page = ref.page ?? 1;
        if (page < 1 || page > urls.length) {
          throw const MangaDexException(
            'That chapter page is no longer available on '
            'MangaDex.',
          );
        }
        return mangaDexPostFromPage(
          chapter: chapter,
          manga: manga,
          preferredLanguage: preferredLanguage,
          page: page,
          url: urls[page - 1],
        );
      }
      return mangaDexPostFromChapter(
        chapter,
        manga: manga,
        preferredLanguage: preferredLanguage,
        pageUrls: urls,
      )!;
    default:
      throw const MangaDexException(
        'That MangaDex item cannot be opened as a post.',
      );
  }
}

/// §703: the MangaDex web login token saved by the
/// manual website-session confirmer (local storage
/// auth._token.local), for Bearer account reads. The
/// refresh token never rides as the access token.
String? mangaDexBearerToken(Map<String, String>? headers) {
  final Map<String, String> entries = customHostWebStorageSessionFromHeaders(
    headers,
  );
  for (final String key in const [
    'auth._token.local',
    'auth._token',
    'access_token',
    'accessToken',
  ]) {
    final String? value = entries[key];
    if (value != null && value.trim().isNotEmpty) return value.trim();
  }
  for (final MapEntry<String, String> entry in entries.entries) {
    final String key = entry.key.toLowerCase();
    if (key.contains('token') &&
        !key.contains('refresh') &&
        entry.value.trim().isNotEmpty) {
      return entry.value.trim();
    }
  }
  return null;
}

/// §697 HAR: signed-in follows feed/list. Bearer token
/// only to api.mangadex.org; guest gets honest error.
Future<List<Post>> mangaDexFollowsPage(
  Dio dio, {
  required String? bearerToken,
  required String preferredLanguage,
  int page = 1,
  int limit = 30,
  CancelToken? cancelToken,
}) async {
  if (bearerToken == null || bearerToken.trim().isEmpty) {
    throw const MangaDexException(
      'MangaDex follows need sign-in: connect the website session in Edit account (save manually with the checkmark). Guest browsing keeps working.',
    );
  }
  final Object? data = await mangaDexApi(
    dio,
    path: '/user/follows/manga',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
    query: {
      'limit': limit.clamp(1, 100),
      'offset': (page - 1) * limit.clamp(1, 100),
      'includes[]': _includes,
      'contentRating[]': _contentRatings(null),
    },
  );
  return [
    for (final Map<String, dynamic> manga in _maps(_map(data)['data']))
      if (mangaDexPostFromManga(manga, preferredLanguage: preferredLanguage)
          case final Post post)
        post.copyWith(isFavorited: true),
  ];
}

Future<void> mangaDexSetFollow(
  Dio dio, {
  required String mangaId,
  required bool follow,
  required String? bearerToken,
  CancelToken? cancelToken,
}) async {
  if (bearerToken == null || bearerToken.trim().isEmpty) {
    throw const MangaDexException(
      'MangaDex follow needs sign-in: connect the website session in Edit account.',
    );
  }
  await mangaDexApi(
    dio,
    path: '/manga/$mangaId/follow',
    method: follow ? 'POST' : 'DELETE',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
  );
}
