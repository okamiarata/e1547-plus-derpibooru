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

import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:notified_preferences/notified_preferences.dart';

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

/// §720: author/artist relationships with their UUIDs —
/// the site filters by `?author=<uuid>`, and a manga
/// where the person is only the artist never answered
/// an `authors[]`-only search (No posts).
List<({String id, String name})> _relationshipAuthors(
  Map<String, dynamic> manga,
) {
  final List<({String id, String name})> out = [];
  final Set<String> seen = {};
  for (final String type in const ['author', 'artist']) {
    for (final Map<String, dynamic> rel in _relationships(manga, type)) {
      final String? id = _string(rel['id']);
      final String? name = _string(_map(rel['attributes'])['name']);
      if (id == null || name == null || !seen.add(id)) continue;
      out.add((id: id, name: name));
      registerMangaDexRef(
        mangaDexAuthorUserId(id),
        MangaDexRef(kind: 'author', id: id, name: name),
      );
    }
  }
  return out;
}

bool mangaDexIsUuid(String value) => RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
).hasMatch(value.trim());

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
  final List<({String id, String name})> authorRefs = _relationshipAuthors(
    manga,
  );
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
    uploaderId: authorRefs.isEmpty
        ? 0
        : mangaDexAuthorUserId(authorRefs.first.id),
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
  final List<({String id, String name})> authorRefs = _relationshipAuthors(
    manga,
  );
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
    uploaderId: authorRefs.isEmpty
        ? 0
        : mangaDexAuthorUserId(authorRefs.first.id),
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
        lower.startsWith('artist:') ||
        // §720: author:<name|uuid> like the site filter.
        lower.startsWith('author:')) {
      author = value();
    } else if (lower.startsWith('title:')) {
      words.add(value());
    } else if (lower.startsWith('tag:') ||
        lower.startsWith('genre:') ||
        lower.startsWith('theme:') ||
        lower.startsWith('format:') ||
        lower.startsWith('category:') ||
        lower.startsWith('content:')) {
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
        // §788 (Okami 2026-12-20 01:15 CST: Home and
        // Hot identical): Hot sends order:rank, which
        // fell through to latestUploadedChapter — the
        // Home order. Rank/hot is followedCount, like
        // ToonKotsu's §715 handling.
        'score' ||
        'popular' ||
        'rank' ||
        'hot' ||
        'favcount' => 'followedCount',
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

/// §734: the tag taxonomy is static for the session;
/// genre search used to refetch the whole list (twice
/// with exclusions) before the first card could load.
Future<Object?>? _mangaDexTagDataCache;

Future<Object?> _mangaDexTagData(
  Dio dio, {
  CancelToken? cancelToken,
  bool priority = false,
}) {
  return _mangaDexTagDataCache ??=
      mangaDexApi(
        dio,
        path: '/manga/tag',
        cancelToken: cancelToken,
        priority: priority,
      ).onError((Object e, StackTrace st) {
        _mangaDexTagDataCache = null;
        Error.throwWithStackTrace(e, st);
      });
}

Future<List<String>> _tagIds(
  Dio dio,
  List<String> names, {
  CancelToken? cancelToken,
}) async {
  if (names.isEmpty) return const [];
  final Object? data = await _mangaDexTagData(
    dio,
    cancelToken: cancelToken,
    priority: true,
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
  // §720: `artist:<uuid>` / site `?author=<uuid>` is
  // already the author id; no name lookup needed.
  if (mangaDexIsUuid(name)) return [name.trim()];
  Future<List<String>> lookup(String query) async {
    final Object? data = await mangaDexApi(
      dio,
      path: '/author',
      query: {'name': query, 'limit': 20},
      cancelToken: cancelToken,
    );
    return [
      for (final Map<String, dynamic> author in _maps(_map(data)['data']))
        if (_string(author['id']) != null) _string(author['id'])!,
    ];
  }

  final List<String> ids = await lookup(name);
  if (ids.isNotEmpty) return ids;
  // Names carry the native name in parentheses; retry
  // with the romanized part alone.
  final String bare = name.split('(').first.trim();
  return bare.isEmpty || bare == name ? ids : lookup(bare);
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
  // §720: an author search asks authors[] AND artists[]
  // and unions them — artist-only manga answered
  // No posts before. Fetch from the top so the union
  // can be sliced by page without repeats.
  final bool authorSearch = authors.isNotEmpty;
  final int fetchLimit = authorSearch
      ? (page * limit).clamp(1, 100)
      : limit.clamp(1, 100);
  final Map<String, Object?> params = {
    'limit': fetchLimit,
    'offset': authorSearch ? 0 : (page - 1) * limit.clamp(1, 100),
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
  Future<List<Post>> fetch(Map<String, Object?> queryParams) async {
    final Object? data = await mangaDexApi(
      dio,
      path: '/manga',
      query: queryParams,
      cancelToken: cancelToken,
      priority: true,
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

  if (!authorSearch) return fetch(params);
  final List<Post> byAuthor = await fetch(params);
  final List<Post> byArtist = await fetch(
    {...params, 'artists[]': authors}..remove('authors[]'),
  );
  final Set<int> seen = {};
  final List<Post> union =
      [
        for (final Post post in [...byAuthor, ...byArtist])
          if (seen.add(post.id)) post,
      ]..sort(
        (a, b) =>
            (b.updatedAt ?? b.createdAt).compareTo(a.updatedAt ?? a.createdAt),
      );
  final int start = (page - 1) * limit;
  if (start >= union.length) return const [];
  return union.sublist(start, (start + limit).clamp(0, union.length));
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
    priority: true,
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
      priority: true,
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
    priority: true,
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
    priority: true,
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

/// §735: chapter + manga + at-home page URLs as one
/// bundle, cached under the at-home base URL's short
/// life and de-duplicated in flight. The chapter pool
/// lists one post per page and byIds resolves them one
/// by one; without this each page re-ran chapter,
/// manga and at-home requests through the shared rate
/// limiter (behind the §718 category covers), so a
/// 30-page chapter needed ~90 paced requests and the
/// reader never left the skeletons. Registering every
/// page post also lets byIds serve the whole pool from
/// the known registry after a single bundle read.
final Map<String, ({List<Post> pages, DateTime expires})>
_mangaDexChapterBundles = {};
final Map<String, Future<List<Post>>> _mangaDexChapterInFlight = {};

/// Chapter post (page 1) followed by one post per
/// remaining page, with fresh at-home URLs. External
/// chapters return just the chapter post (its
/// description carries the external link); a chapter
/// whose at-home answer has no pages is an honest
/// error, never an empty reader.
Future<List<Post>> mangaDexChapterPages(
  Dio dio,
  String chapterId, {
  required String preferredLanguage,
  CancelToken? cancelToken,
}) {
  final String key = '$chapterId/$preferredLanguage';
  final ({List<Post> pages, DateTime expires})? cached =
      _mangaDexChapterBundles[key];
  if (cached != null && cached.expires.isAfter(DateTime.now())) {
    // §858: reopening a cached chapter is still reading
    // it — History moves it back to the front.
    return mangaDexRecordHistoryChapter(chapterId).then((_) => cached.pages);
  }
  return _mangaDexChapterInFlight.putIfAbsent(key, () async {
    try {
      final (:chapter, :manga) = await mangaDexChapter(
        dio,
        chapterId,
        cancelToken: cancelToken,
      );
      final List<String> urls = await mangaDexChapterPageUrls(
        dio,
        chapterId,
        cancelToken: cancelToken,
      );
      final Post chapterPost = mangaDexPostFromChapter(
        chapter,
        manga: manga,
        preferredLanguage: preferredLanguage,
        pageUrls: urls,
      )!;
      if (urls.isEmpty) {
        final Object? external = _map(chapter['attributes'])['externalUrl'];
        if (external == null) {
          throw const MangaDexException(
            'MangaDex returned no pages for that chapter. '
            'Try again in a moment.',
          );
        }
        registerMangaDexKnownPost(chapterPost);
        await mangaDexRecordHistoryChapter(chapterId);
        return [chapterPost];
      }
      final List<Post> pages = [
        chapterPost,
        for (int page = 2; page <= urls.length; page++)
          mangaDexPostFromPage(
            chapter: chapter,
            manga: manga,
            preferredLanguage: preferredLanguage,
            page: page,
            url: urls[page - 1],
          ),
      ];
      for (final Post post in pages) {
        registerMangaDexKnownPost(post);
      }
      if (_mangaDexChapterBundles.length > 64) {
        _mangaDexChapterBundles.clear();
      }
      _mangaDexChapterBundles[key] = (
        pages: pages,
        expires: DateTime.now().add(const Duration(minutes: 10)),
      );
      await mangaDexRecordHistoryChapter(chapterId);
      return pages;
    } finally {
      _mangaDexChapterInFlight.remove(key);
    }
  });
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
      // §735: one shared bundle per chapter (see
      // [mangaDexChapterPages]); resolving every page
      // post on its own re-ran chapter+manga+at-home
      // per page through the rate limiter and the
      // reader sat on skeletons (regression vs the
      // §705-§708 reader Okami had working).
      final List<Post> pages = await mangaDexChapterPages(
        dio,
        ref.chapterId ?? ref.id,
        preferredLanguage: preferredLanguage,
        cancelToken: cancelToken,
      );
      if (ref.kind == 'page') {
        final int page = ref.page ?? 1;
        if (page < 2 || page > pages.length) {
          throw const MangaDexException(
            'That chapter page is no longer available on '
            'MangaDex.',
          );
        }
        return pages[page - 1];
      }
      return pages.first;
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
String? _mangaDexRawToken(String? raw) {
  String value = (raw ?? '').trim();
  // §822: a stored entry can be the JSON wrapper the
  // web app keeps ({token/refresh/session: ...}); the
  // whitespace guard below rejected it whole, so the
  // refresh token never registered and Status died as
  // «session expired» although §810 fixed the body.
  if (value.startsWith('{')) {
    try {
      final Object? decoded = jsonDecode(value);
      if (decoded is Map) {
        for (final String key in const [
          'token',
          'refresh',
          'refreshToken',
          'session',
          'accessToken',
          'value',
        ]) {
          final Object? nested = decoded[key];
          if (nested is String && nested.trim().isNotEmpty) {
            value = nested.trim();
            break;
          }
        }
      }
    } on Object {
      // Judge the raw value below.
    }
  }
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  if (value.toLowerCase().startsWith('bearer ')) {
    value = value.substring(7).trim();
  }
  final String lower = value.toLowerCase();
  if (value.length < 20 ||
      value.contains(RegExp(r'\s')) ||
      lower == 'null' ||
      lower.contains('guest') ||
      lower.contains('anonymous')) {
    return null;
  }
  return value;
}

/// §822: whether a JWT's exp claim has passed (with a
/// small skew). Non-JWT values are not called expired.
bool mangaDexJwtExpired(String token) {
  final List<String> parts = token.split('.');
  if (parts.length != 3) return false;
  try {
    String payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    payload = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
    final Object? claims = jsonDecode(utf8.decode(base64Decode(payload)));
    if (claims is Map && claims['exp'] is num) {
      return (claims['exp'] as num) * 1000 <
          DateTime.now().millisecondsSinceEpoch + 30 * 1000;
    }
  } on Object {
    return false;
  }
  return false;
}

String? mangaDexBearerToken(Map<String, String>? headers) {
  // §789: raw entries first — the validated reader
  // drops the access JWT once its ~15 minutes pass,
  // which made Updates/Status read as guest although
  // the session (and refresh token) was confirmed.
  // An expired access token is fine here: mangaDexApi
  // refreshes on 401 and retries (§733).
  final Map<String, String> entries = {
    ...customHostWebStorageRawEntries(headers),
    ...customHostWebStorageSessionFromHeaders(headers),
  };
  for (final String key in const [
    'auth._token.local',
    'auth._token',
    'access_token',
    'accessToken',
  ]) {
    final String? bearer = _mangaDexRawToken(entries[key]);
    if (bearer != null) {
      mangaDexRegisterSession(bearer, mangaDexRefreshToken(headers));
      return bearer;
    }
  }
  for (final MapEntry<String, String> entry in entries.entries) {
    final String key = entry.key.toLowerCase();
    final String? bearer = _mangaDexRawToken(entry.value);
    if (key.contains('token') && !key.contains('refresh') && bearer != null) {
      mangaDexRegisterSession(bearer, mangaDexRefreshToken(headers));
      return bearer;
    }
  }
  return null;
}

/// §733: the refresh token saved with the confirmed
/// website session, used to renew the ~15-minute
/// access token instead of expiring Updates/Status/
/// Follows right after confirming.
String? mangaDexRefreshToken(Map<String, String>? headers) {
  final Map<String, String> entries = {
    ...customHostWebStorageRawEntries(headers),
    ...customHostWebStorageSessionFromHeaders(headers),
  };
  for (final String key in const [
    'auth._refresh_token.local',
    'auth._refresh_token',
    'refresh_token',
    'refreshToken',
  ]) {
    final String? value = _mangaDexRawToken(entries[key]);
    if (value != null) return value;
  }
  for (final MapEntry<String, String> entry in entries.entries) {
    final String? value = _mangaDexRawToken(entry.value);
    if (entry.key.toLowerCase().contains('refresh') && value != null) {
      return value;
    }
  }
  return null;
}

/// §1449: authenticated capture proof (Hanimu §1097
/// shape): GET /user/me with the capture page's own
/// access token; only a named user lights Confirm.
/// Guest/no token/401 prove nothing. The token value
/// never logs; saving stays the manual checkmark tap.
Future<bool> mangaDexSessionAuthenticated(
  Map<String, String> webStorage, {
  Dio? dio,
}) async {
  final String? token = mangaDexCaptureToken(webStorage);
  if (token == null) return false;
  try {
    final Dio client =
        dio ??
        Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
    final Response<Object?> response = await client.get<Object?>(
      '$mangaDexApiBase/user/me',
      options: Options(
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
        },
        validateStatus: (_) => true,
      ),
    );
    if (response.statusCode != 200) return false;
    final Object? data = response.data;
    if (data is! Map) return false;
    final Object? user = data['data'];
    if (user is! Map) return false;
    final Object? attributes = user['attributes'];
    final Object? username = attributes is Map ? attributes['username'] : null;
    return (user['id']?.toString().isNotEmpty ?? false) &&
        (username?.toString().trim().isNotEmpty ?? false);
  } on Object {
    return false;
  }
}

/// §789: account bearer for Updates — saved access
/// token (even expired; §733 refreshes on 401), or a
/// fresh one renewed from the saved refresh token
/// alone when no access token survived storage.
/// Null only for a real guest / rejected refresh.
Future<String?> mangaDexResolveBearerToken(
  Dio dio,
  Map<String, String>? headers,
) async {
  final String? bearer = mangaDexBearerToken(headers);
  final String? refresh = mangaDexRefreshToken(headers);
  // §822: renew up front when the saved access JWT has
  // already aged out instead of sending it and hoping
  // the 401 retry finds the registered pair; a failed
  // renew still falls back to the saved bearer.
  if (refresh != null && (bearer == null || mangaDexJwtExpired(bearer))) {
    try {
      final String? renewed = await mangaDexRenewSession(dio, refresh);
      if (renewed != null) return renewed;
    } on Object {
      // Fall through to the saved bearer / guest.
    }
  }
  return bearer;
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

/// §714 (Okami 2026-12-19): Manga / Series Status is
/// the MangaDex Library, not Bookmarks. Categories in
/// Okami's exact order; None is a followed manga with
/// no reading status assigned.
enum MangaLibraryStatus {
  none,
  reading,
  onHold,
  dropped,
  planToRead,
  completed,
  reReading,
}

extension MangaLibraryStatusLabel on MangaLibraryStatus {
  String get label => switch (this) {
    MangaLibraryStatus.none => 'None',
    MangaLibraryStatus.reading => 'Reading',
    MangaLibraryStatus.onHold => 'On Hold',
    MangaLibraryStatus.dropped => 'Dropped',
    MangaLibraryStatus.planToRead => 'Plan to read',
    MangaLibraryStatus.completed => 'Completed',
    MangaLibraryStatus.reReading => 'Re-Reading',
  };

  /// MangaDex API value; None clears the status.
  String? get apiValue => switch (this) {
    MangaLibraryStatus.none => null,
    MangaLibraryStatus.reading => 'reading',
    MangaLibraryStatus.onHold => 'on_hold',
    MangaLibraryStatus.dropped => 'dropped',
    MangaLibraryStatus.planToRead => 'plan_to_read',
    MangaLibraryStatus.completed => 'completed',
    MangaLibraryStatus.reReading => 're_reading',
  };
}

MangaLibraryStatus? mangaLibraryStatusFromApi(Object? value) =>
    switch (_string(value)) {
      'reading' => MangaLibraryStatus.reading,
      'on_hold' => MangaLibraryStatus.onHold,
      'dropped' => MangaLibraryStatus.dropped,
      'plan_to_read' => MangaLibraryStatus.planToRead,
      'completed' => MangaLibraryStatus.completed,
      're_reading' => MangaLibraryStatus.reReading,
      _ => null,
    };

/// `{statuses: {manga-uuid: status}}` from
/// GET /manga/status. Unknown values are dropped,
/// never guessed into a category.
Map<String, MangaLibraryStatus> mangaDexLibraryStatusesFromJson(Object? data) {
  final Map<String, dynamic> statuses = _map(_map(data)['statuses']);
  return {
    for (final MapEntry<String, dynamic> entry in statuses.entries)
      if (mangaLibraryStatusFromApi(entry.value) case final status?)
        entry.key: status,
  };
}

/// Ids in one Library category. None = followed manga
/// with no status; assigned categories come straight
/// from the status map.
List<String> mangaDexLibraryIdsFor(
  MangaLibraryStatus status, {
  required Map<String, MangaLibraryStatus> statuses,
  required List<String> followedIds,
}) => status == MangaLibraryStatus.none
    ? [
        for (final String id in followedIds)
          if (!statuses.containsKey(id)) id,
      ]
    : [
        for (final MapEntry<String, MangaLibraryStatus> entry
            in statuses.entries)
          if (entry.value == status) entry.key,
      ];

void _requireMangaDexLibrarySession(String? bearerToken) {
  if (bearerToken == null || bearerToken.trim().isEmpty) {
    throw const MangaDexException(
      'MangaDex Library needs sign-in: connect the website session in Edit account (save manually with the checkmark). Guest browsing keeps working.',
    );
  }
}

Future<Map<String, MangaLibraryStatus>> mangaDexLibraryStatuses(
  Dio dio, {
  required String? bearerToken,
  CancelToken? cancelToken,
}) async {
  _requireMangaDexLibrarySession(bearerToken);
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga/status',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
  );
  return mangaDexLibraryStatusesFromJson(data);
}

Future<List<String>> _mangaDexFollowedIds(
  Dio dio, {
  required String? bearerToken,
  CancelToken? cancelToken,
}) async {
  final List<String> ids = [];
  for (int offset = 0; ; offset += 100) {
    final Object? data = await mangaDexApi(
      dio,
      path: '/user/follows/manga',
      bearerToken: bearerToken,
      cancelToken: cancelToken,
      query: {'limit': 100, 'offset': offset},
    );
    final List<Map<String, dynamic>> rows = _maps(_map(data)['data']);
    ids.addAll([
      for (final Map<String, dynamic> row in rows)
        if (_string(row['id']) != null) _string(row['id'])!,
    ]);
    final int total = _map(data)['total'] is num
        ? (_map(data)['total'] as num).round()
        : offset + rows.length;
    if (rows.isEmpty || offset + rows.length >= total) break;
  }
  return ids;
}

/// One Library category as manga posts (covers in
/// grid, opening the manga folder like Home/Search).
Future<List<Post>> mangaDexLibraryPage(
  Dio dio, {
  required MangaLibraryStatus status,
  required String? bearerToken,
  required String preferredLanguage,
  CancelToken? cancelToken,
}) async {
  _requireMangaDexLibrarySession(bearerToken);
  final Map<String, MangaLibraryStatus> statuses =
      await mangaDexLibraryStatuses(
        dio,
        bearerToken: bearerToken,
        cancelToken: cancelToken,
      );
  final List<String> followedIds = status == MangaLibraryStatus.none
      ? await _mangaDexFollowedIds(
          dio,
          bearerToken: bearerToken,
          cancelToken: cancelToken,
        )
      : const [];
  final List<String> ids = mangaDexLibraryIdsFor(
    status,
    statuses: statuses,
    followedIds: followedIds,
  );
  return mangaDexPostsByIds(
    dio,
    ids: ids,
    bearerToken: bearerToken,
    preferredLanguage: preferredLanguage,
    cancelToken: cancelToken,
  );
}

/// Manga posts by UUID, in id order, batches of 100.
/// Public without a token (guest Library).
Future<List<Post>> mangaDexPostsByIds(
  Dio dio, {
  required List<String> ids,
  required String preferredLanguage,
  String? bearerToken,
  CancelToken? cancelToken,
}) async {
  final List<Post> posts = [];
  for (int start = 0; start < ids.length; start += 100) {
    final List<String> batch = ids.sublist(
      start,
      start + 100 > ids.length ? ids.length : start + 100,
    );
    final Object? data = await mangaDexApi(
      dio,
      path: '/manga',
      bearerToken: bearerToken,
      cancelToken: cancelToken,
      query: {
        'limit': 100,
        'ids[]': batch,
        'includes[]': _includes,
        'contentRating[]': _contentRatings(null),
      },
    );
    final Map<String, Post> byId = {};
    for (final Map<String, dynamic> manga in _maps(_map(data)['data'])) {
      final String? id = _string(manga['id']);
      final Post? post = mangaDexPostFromManga(
        manga,
        preferredLanguage: preferredLanguage,
      );
      if (id != null && post != null) {
        byId[id] = post.copyWith(isFavorited: true);
      }
    }
    posts.addAll([
      for (final String id in batch)
        if (byId[id] != null) byId[id]!,
    ]);
  }
  return posts;
}

/// Move one manga between Library categories;
/// None clears its reading status on MangaDex.
Future<void> mangaDexSetLibraryStatus(
  Dio dio, {
  required String mangaId,
  required MangaLibraryStatus status,
  required String? bearerToken,
  CancelToken? cancelToken,
}) async {
  _requireMangaDexLibrarySession(bearerToken);
  await mangaDexApi(
    dio,
    path: '/manga/${Uri.encodeComponent(mangaId)}/status',
    method: 'POST',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
    data: {'status': status.apiValue},
  );
}

/// §714 guest Library rows persist locally as
/// `statusName|mangaId`; on sign-in they upload to
/// the account and clear (local guest choices win).
Map<String, MangaLibraryStatus> mangaLibraryLocalStatuses(List<String> rows) {
  final Map<String, MangaLibraryStatus> result = {};
  for (final String row in rows) {
    final List<String> parts = row.split('|');
    if (parts.length != 2 || parts[1].trim().isEmpty) continue;
    for (final MangaLibraryStatus status in MangaLibraryStatus.values) {
      if (status.name == parts[0]) result[parts[1].trim()] = status;
    }
  }
  return result;
}

List<String> mangaLibraryLocalRowsWith(
  List<String> rows, {
  required String mangaId,
  required MangaLibraryStatus status,
}) => [
  for (final MapEntry<String, MangaLibraryStatus> entry
      in mangaLibraryLocalStatuses(rows).entries)
    if (entry.key != mangaId) '${entry.value.name}|${entry.key}',
  '${status.name}|$mangaId',
];

List<String> mangaLibraryLocalRowsWithout(
  List<String> rows, {
  required String mangaId,
}) => [
  for (final MapEntry<String, MangaLibraryStatus> entry
      in mangaLibraryLocalStatuses(rows).entries)
    if (entry.key != mangaId) '${entry.value.name}|${entry.key}',
];

/// Guest category posts: local ids resolved through
/// the public API, no session needed.
Future<List<Post>> mangaDexLocalLibraryPage(
  Dio dio, {
  required MangaLibraryStatus status,
  required List<String> localRows,
  required String preferredLanguage,
  CancelToken? cancelToken,
}) {
  final List<String> ids = [
    for (final MapEntry<String, MangaLibraryStatus> entry
        in mangaLibraryLocalStatuses(localRows).entries)
      if (entry.value == status) entry.key,
  ];
  return mangaDexPostsByIds(
    dio,
    ids: ids,
    preferredLanguage: preferredLanguage,
    cancelToken: cancelToken,
  );
}

/// Upload every guest-local status to the signed-in
/// account. Returns rows that failed to sync, so the
/// caller keeps only those locally.
Future<List<String>> mangaDexSyncLocalLibrary(
  Dio dio, {
  required List<String> localRows,
  required String? bearerToken,
  CancelToken? cancelToken,
}) async {
  _requireMangaDexLibrarySession(bearerToken);
  final List<String> remaining = [];
  for (final MapEntry<String, MangaLibraryStatus> entry
      in mangaLibraryLocalStatuses(localRows).entries) {
    try {
      await mangaDexSetLibraryStatus(
        dio,
        mangaId: entry.key,
        status: entry.value,
        bearerToken: bearerToken,
        cancelToken: cancelToken,
      );
    } on Object {
      remaining.add('${entry.value.name}|${entry.key}');
    }
  }
  return remaining;
}

/// §858 (HAR mangadex-history, Okami 2026-12-21
/// 15:43 CST): MangaDex History is NOT an account
/// feed. The website keeps chapter UUIDs in that
/// browser and only then asks the API to resolve them
/// (`GET /chapter?ids[]=…`, then `GET /manga?ids[]=…`
/// for covers, then signed-in `GET /manga/read` for
/// read marks). No request in the HAR carries the
/// history itself, so the app mirrors the site: it
/// records chapters read here, newest first, and
/// resolves them with the same API shape. History
/// from a desktop browser therefore does not sync —
/// saying otherwise would be faking it.
const String mangaDexHistoryPrefsKey = 'mangadex.historyChapterIds';
const int mangaDexHistoryCap = 100;

List<String> mangaDexHistoryChapterIdsWith(
  List<String> rows, {
  required String chapterId,
}) {
  final String id = chapterId.trim();
  if (!mangaDexIsUuid(id)) return List.of(rows);
  return [
    id,
    for (final String row in rows)
      if (row.trim() != id && mangaDexIsUuid(row.trim())) row.trim(),
  ].take(mangaDexHistoryCap).toList();
}

List<String> _mangaDexHistoryChapterIds = const [];
bool _mangaDexHistoryLoaded = false;

Future<List<String>> mangaDexHistoryChapterIds() async {
  if (!_mangaDexHistoryLoaded) {
    _mangaDexHistoryLoaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _mangaDexHistoryChapterIds = [
        for (final String row
            in prefs.getStringList(mangaDexHistoryPrefsKey) ?? const <String>[])
          if (mangaDexIsUuid(row.trim())) row.trim(),
      ].take(mangaDexHistoryCap).toList();
    } on Object {
      // Local history is a convenience; never block reading.
    }
  }
  return List.of(_mangaDexHistoryChapterIds);
}

Future<void> mangaDexRecordHistoryChapter(String chapterId) async {
  if (!mangaDexIsUuid(chapterId.trim())) return;
  final List<String> current = await mangaDexHistoryChapterIds();
  _mangaDexHistoryChapterIds = mangaDexHistoryChapterIdsWith(
    current,
    chapterId: chapterId,
  );
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      mangaDexHistoryPrefsKey,
      _mangaDexHistoryChapterIds,
    );
  } on Object {
    // In-memory history still applies this run.
  }
}

/// Test seam: forget the in-memory copy so a mocked
/// SharedPreferences value is read fresh.
void mangaDexHistoryResetForTest() {
  _mangaDexHistoryChapterIds = const [];
  _mangaDexHistoryLoaded = false;
}

/// Resolve locally recorded chapter UUIDs exactly like
/// the website History page in the HAR: chapters by
/// ids, manga by ids for cover/author, and — only
/// signed in — `/manga/read?grouped=true` to mark the
/// chapters the account already has as read. Stored
/// order (newest read first) wins over the API order.
Future<List<Post>> mangaDexHistoryPosts(
  Dio dio, {
  required List<String> chapterIds,
  required String preferredLanguage,
  String? bearerToken,
  CancelToken? cancelToken,
}) async {
  final List<String> ids = [
    for (final String id in chapterIds)
      if (mangaDexIsUuid(id.trim())) id.trim(),
  ].take(mangaDexHistoryCap).toList();
  if (ids.isEmpty) return const [];
  final Object? chapterData = await mangaDexApi(
    dio,
    path: '/chapter',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
    query: {
      'limit': ids.length,
      'offset': 0,
      'includes[]': const ['user', 'scanlation_group'],
      'contentRating[]': _contentRatings(null),
      'order[readableAt]': 'desc',
      'ids[]': ids,
    },
  );
  final Map<String, Map<String, dynamic>> chapterById = {
    for (final Map<String, dynamic> chapter in _maps(_map(chapterData)['data']))
      if (_string(chapter['id']) != null) _string(chapter['id'])!: chapter,
  };
  String? mangaIdOf(Map<String, dynamic> chapter) {
    for (final Map<String, dynamic> rel in _relationships(chapter, 'manga')) {
      final String? id = _string(rel['id']);
      if (id != null) return id;
    }
    return null;
  }

  final List<String> mangaIds = [];
  for (final String id in ids) {
    final Map<String, dynamic>? chapter = chapterById[id];
    final String? mangaId = chapter == null ? null : mangaIdOf(chapter);
    if (mangaId != null && !mangaIds.contains(mangaId)) {
      mangaIds.add(mangaId);
    }
  }
  if (mangaIds.isEmpty) return const [];
  final Map<String, Map<String, dynamic>> mangaById =
      await _mangaDexMangaMapsByIds(
        dio,
        mangaIds,
        bearerToken: bearerToken,
        cancelToken: cancelToken,
      );
  // Signed-in read marks (HAR entry 7). A failed or
  // expired-session read check never hides local
  // history; it just leaves the marks off.
  final Set<String> readChapterIds = {};
  if (bearerToken != null && bearerToken.trim().isNotEmpty) {
    try {
      final Object? readData = await mangaDexApi(
        dio,
        path: '/manga/read',
        bearerToken: bearerToken,
        cancelToken: cancelToken,
        query: {'ids[]': mangaIds, 'grouped': 'true'},
      );
      for (final Object? value in _map(_map(readData)['data']).values) {
        readChapterIds.addAll(_strings(value));
      }
    } on Object {
      // Marks are decoration; history itself is local.
    }
  }
  final List<Post> posts = [];
  for (final String id in ids) {
    final Map<String, dynamic>? chapter = chapterById[id];
    final String? mangaId = chapter == null ? null : mangaIdOf(chapter);
    final Map<String, dynamic>? manga = mangaId == null
        ? null
        : mangaById[mangaId];
    if (chapter == null || manga == null) continue;
    Post? post = mangaDexPostFromChapter(
      chapter,
      manga: manga,
      preferredLanguage: preferredLanguage,
    );
    if (post == null) continue;
    if (readChapterIds.contains(id)) {
      post = post.copyWith(
        description: '${post.description}\n\nRead on MangaDex',
      );
    }
    registerMangaDexKnownPost(post);
    posts.add(post);
  }
  return posts;
}

/// §714 Following novedades: chapter rows + manga
/// maps -> chapter posts, newest first, deduped.
List<Post> mangaDexFeedPostsFromRows(
  List<Map<String, dynamic>> chapters, {
  required Map<String, Map<String, dynamic>> mangaById,
  required String preferredLanguage,
}) {
  final Set<String> seen = {};
  final List<Post> posts = [];
  for (final Map<String, dynamic> chapter in chapters) {
    final String? chapterId = _string(chapter['id']);
    if (chapterId == null || !seen.add(chapterId)) continue;
    String? mangaId;
    for (final Map<String, dynamic> rel in _maps(chapter['relationships'])) {
      if (rel['type'] == 'manga') mangaId = _string(rel['id']);
    }
    final Map<String, dynamic>? manga =
        mangaById[mangaId] ??
        (mangaId == null ? null : {'id': mangaId, 'attributes': const {}});
    if (manga == null) continue;
    final Post? post = mangaDexPostFromChapter(
      chapter,
      manga: manga,
      preferredLanguage: preferredLanguage,
    );
    if (post != null) {
      registerMangaDexKnownPost(post);
      posts.add(post);
    }
  }
  posts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return posts;
}

Future<Map<String, Map<String, dynamic>>> _mangaDexMangaMapsByIds(
  Dio dio,
  List<String> ids, {
  String? bearerToken,
  CancelToken? cancelToken,
}) async {
  final Map<String, Map<String, dynamic>> result = {};
  for (int start = 0; start < ids.length; start += 100) {
    final List<String> batch = ids.sublist(
      start,
      start + 100 > ids.length ? ids.length : start + 100,
    );
    final Object? data = await mangaDexApi(
      dio,
      path: '/manga',
      bearerToken: bearerToken,
      cancelToken: cancelToken,
      query: {
        'limit': 100,
        'ids[]': batch,
        'includes[]': _includes,
        'contentRating[]': _contentRatings(null),
      },
    );
    for (final Map<String, dynamic> manga in _maps(_map(data)['data'])) {
      final String? id = _string(manga['id']);
      if (id != null) result[id] = manga;
    }
  }
  return result;
}

List<String> _mangaDexChapterMangaIds(List<Map<String, dynamic>> chapters) {
  final Set<String> ids = {};
  for (final Map<String, dynamic> chapter in chapters) {
    for (final Map<String, dynamic> rel in _maps(chapter['relationships'])) {
      if (rel['type'] == 'manga' && _string(rel['id']) != null) {
        ids.add(_string(rel['id'])!);
      }
    }
  }
  return ids.toList();
}

/// Signed-in Following: new chapters of followed
/// manga (`GET /user/follows/manga/feed`).
Future<List<Post>> mangaDexFollowingFeed(
  Dio dio, {
  required String? bearerToken,
  required String preferredLanguage,
  int limit = 60,
  CancelToken? cancelToken,
}) async {
  _requireMangaDexLibrarySession(bearerToken);
  final Object? data = await mangaDexApi(
    dio,
    path: '/user/follows/manga/feed',
    bearerToken: bearerToken,
    cancelToken: cancelToken,
    query: {
      'limit': limit.clamp(1, 100),
      'offset': 0,
      'translatedLanguage[]': mangaDexLanguageVariants(preferredLanguage),
      'includes[]': const ['manga', 'scanlation_group'],
      'contentRating[]': _contentRatings(null),
      'order[publishAt]': 'desc',
      'includeFutureUpdates': '0',
    },
  );
  final List<Map<String, dynamic>> chapters = _maps(_map(data)['data']);
  final Map<String, Map<String, dynamic>> mangaById =
      await _mangaDexMangaMapsByIds(
        dio,
        _mangaDexChapterMangaIds(chapters),
        bearerToken: bearerToken,
        cancelToken: cancelToken,
      );
  return mangaDexFeedPostsFromRows(
    chapters,
    mangaById: mangaById,
    preferredLanguage: preferredLanguage,
  );
}

/// Guest Following: newest chapters of the local
/// Library manga, public per-manga feeds merged.
Future<List<Post>> mangaDexLocalFollowingFeed(
  Dio dio, {
  required List<String> localRows,
  required String preferredLanguage,
  CancelToken? cancelToken,
}) async {
  final List<String> ids = mangaLibraryLocalStatuses(localRows).keys.toList();
  if (ids.isEmpty) return const [];
  final Map<String, Map<String, dynamic>> mangaById =
      await _mangaDexMangaMapsByIds(dio, ids, cancelToken: cancelToken);
  final List<Map<String, dynamic>> chapters = [];
  for (final String id in ids.take(30)) {
    final Object? data = await mangaDexApi(
      dio,
      path: '/manga/${Uri.encodeComponent(id)}/feed',
      cancelToken: cancelToken,
      query: {
        'limit': 10,
        'offset': 0,
        'translatedLanguage[]': mangaDexLanguageVariants(preferredLanguage),
        'includes[]': const ['manga', 'scanlation_group'],
        'contentRating[]': _contentRatings(null),
        'order[publishAt]': 'desc',
        'includeFutureUpdates': '0',
      },
    );
    chapters.addAll(_maps(_map(data)['data']));
  }
  return mangaDexFeedPostsFromRows(
    chapters,
    mangaById: mangaById,
    preferredLanguage: preferredLanguage,
  ).take(60).toList();
}

/// §718 (Okami 2026-12-19): MangaDex has the same
/// Categories as ToonKotsu — Genres, Themes and
/// Formats — plus one extra, Content. The taxonomy
/// is the public `GET /manga/tag` list (verified
/// live: genre/theme/format/content groups);
/// selecting one filters through includedTags.
enum MangaDexCategoryGroup { genre, theme, format, content }

extension MangaDexCategoryGroupLabel on MangaDexCategoryGroup {
  String get label => switch (this) {
    MangaDexCategoryGroup.genre => 'Genres',
    MangaDexCategoryGroup.theme => 'Themes',
    MangaDexCategoryGroup.format => 'Formats',
    MangaDexCategoryGroup.content => 'Content',
  };
}

class MangaDexCategory {
  const MangaDexCategory({
    required this.id,
    required this.name,
    required this.group,
  });

  final String id;
  final String name;
  final MangaDexCategoryGroup group;

  /// App query that filters to this category alone.
  String get query => '${group.name}:${name.replaceAll(' ', '_')}';
}

/// Taxonomy rows -> categories, alphabetical inside
/// each group (the API order is by UUID). Unknown
/// groups are dropped, never guessed.
List<MangaDexCategory> parseMangaDexCategories(Object? data) {
  final List<MangaDexCategory> out = [];
  final Set<String> seen = {};
  for (final Map<String, dynamic> row in _maps(_map(data)['data'])) {
    final Map<String, dynamic> attrs = _map(row['attributes']);
    final MangaDexCategoryGroup? group = switch ((_string(attrs['group']) ?? '')
        .toLowerCase()) {
      'genre' => MangaDexCategoryGroup.genre,
      'theme' => MangaDexCategoryGroup.theme,
      'format' => MangaDexCategoryGroup.format,
      'content' => MangaDexCategoryGroup.content,
      _ => null,
    };
    final String? id = _string(row['id']);
    final String name = mangaDexLocalized(attrs['name'], 'en');
    if (group == null || id == null || name.isEmpty) continue;
    if (!seen.add('${group.name}/$name')) continue;
    out.add(MangaDexCategory(id: id, name: name, group: group));
  }
  out.sort((a, b) {
    final int byGroup = a.group.index.compareTo(b.group.index);
    return byGroup != 0
        ? byGroup
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

Future<List<MangaDexCategory>> mangaDexCategories(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  final Object? data = await _mangaDexTagData(dio, cancelToken: cancelToken);
  final List<MangaDexCategory> categories = parseMangaDexCategories(data);
  if (categories.isEmpty) {
    throw const MangaDexException(
      'MangaDex answered without its genre and theme '
      'list. Try again in a moment.',
    );
  }
  return categories;
}

/// §717 rule on MangaDex too: a category's cover is
/// obtained from the most recent manga of that
/// category — newest chapter first
/// (`order[latestUploadedChapter]=desc`), the first
/// visible manga with a cover lends it.
typedef MangaDexCategoryCover = ({String cover, String title});

MangaDexCategoryCover? mangaDexCategoryCoverFromPosts(List<Post> posts) {
  for (final Post post in posts) {
    if (post.preview == null || post.preview!.isEmpty) continue;
    return (
      cover: post.preview!,
      title: post.description.split('\n').first.trim(),
    );
  }
  return null;
}

Future<List<Post>> mangaDexCategoryRecentPosts(
  Dio dio, {
  required MangaDexCategory category,
  required String preferredLanguage,
  int limit = 5,
  CancelToken? cancelToken,
}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga',
    cancelToken: cancelToken,
    query: {
      'limit': limit.clamp(1, 100),
      'offset': 0,
      'includes[]': _includes,
      'contentRating[]': _contentRatings(null),
      'hasAvailableChapters': 'true',
      'includedTags[]': [category.id],
      'order[latestUploadedChapter]': 'desc',
    },
  );
  return [
    for (final Map<String, dynamic> manga in _maps(_map(data)['data']))
      if (mangaDexPostFromManga(manga, preferredLanguage: preferredLanguage)
          case final Post post)
        post,
  ];
}

/// §719 (Okami 2026-12-19): Random works like the
/// site's own button (mangadex.org/title/random) —
/// one manga at random, not a random-ordered grid.
/// `GET /manga/random` verified live; it rejects
/// `hasAvailableChapters`, accepts includes and
/// contentRating. NSFW hidden asks safe+suggestive
/// only (explicit never paints, like everywhere).
List<String> mangaDexRandomContentRatings({required bool nsfwHidden}) =>
    nsfwHidden
    ? const ['safe', 'suggestive']
    : const ['safe', 'suggestive', 'erotica', 'pornographic'];

/// The random answer's single manga as a Gallery post
/// (data is one object here, not a list).
Post? parseMangaDexRandomPost(
  Object? data, {
  required String preferredLanguage,
}) {
  final Map<String, dynamic> manga = _map(_map(data)['data']);
  if (manga.isEmpty) return null;
  return mangaDexPostFromManga(manga, preferredLanguage: preferredLanguage);
}

Future<Post> mangaDexRandomPost(
  Dio dio, {
  required String preferredLanguage,
  required bool nsfwHidden,
  CancelToken? cancelToken,
}) async {
  final Object? data = await mangaDexApi(
    dio,
    path: '/manga/random',
    query: {
      'includes[]': _includes,
      'contentRating[]': mangaDexRandomContentRatings(nsfwHidden: nsfwHidden),
    },
    cancelToken: cancelToken,
  );
  final Post? post = parseMangaDexRandomPost(
    data,
    preferredLanguage: preferredLanguage,
  );
  if (post == null) {
    throw const MangaDexException(
      'MangaDex answered Random without a manga. '
      'Try again in a moment.',
    );
  }
  registerMangaDexKnownPost(post);
  return post;
}
