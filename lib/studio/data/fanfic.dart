import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/data/character_story.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/repository.dart';

/// Fanfics, phase 1: Fimfiction only, import by URL/ID.
///
/// What phase 1 deliberately does NOT do (see the fanfics
/// evaluation in the goal's hidden files):
///
/// - No search: Fimfiction has no proven search endpoint (the
///   web search is HTML behind Cloudflare).
/// - No chapter text: the chapter/story HTML downloads answer
///   403 "Just a moment..." (Cloudflare) to plain HTTP, verified
///   live from the VM on 2026-12-07. Imported chapters therefore
///   carry honest metadata blocks plus the link to read the
///   chapter on Fimfiction — never a fake body, and no
///   Cloudflare bypass is attempted.
/// - No Furry Writers' Guild (a guild blog, not a fiction
///   host) and no Wattpad (its terms forbid scraping; that
///   needs an explicit decision first).
///
/// The metadata comes from the unauthenticated API v1
/// (`GET /api/story.php?story=<id>`), which passes Cloudflare
/// cleanly and returns title, author, rating, status, word
/// count, cover and the full chapter list (id, title, words,
/// link, date). It returns no tags/characters and no chapter
/// text. An invalid id answers HTTP 200 with
/// `{"error":"Invalid story id"}` — the body is checked, not
/// just the status.
const String fimfictionSource = 'fimfiction';

const String fimfictionSourceLabel = 'Fimfiction';

const String deviantArtSource = 'deviantart';

class FanficException implements Exception {
  const FanficException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One chapter of a remote fanfic, as the source lists it
/// (metadata only — phase 1 has no chapter text, see above).
class FanficChapterMeta {
  const FanficChapterMeta({
    required this.externalId,
    required this.title,
    this.words = 0,
    this.link = '',
    this.dateModified,
  });

  final String externalId;

  final String title;

  final int words;

  /// The chapter's reading URL on the source site.
  final String link;

  final DateTime? dateModified;
}

/// A remote fanfic's metadata, ready to import as a
/// [CharacterStory] (kind fanfic) plus one [CharacterChapter]
/// per entry in [chapters].
class FanficStory {
  const FanficStory({
    required this.externalId,
    required this.title,
    this.author = '',
    this.authorUrl,
    this.source = fimfictionSource,
    this.sourceUrl = '',
    this.rating = '',
    this.ratingValue = 0,
    this.status = '',
    this.synopsis = '',
    this.description = '',
    this.coverUrl,
    this.wordCount = 0,
    this.chapters = const [],
  });

  final String externalId;

  final String title;

  final String author;

  final String? authorUrl;

  /// The source key stored on the imported story
  /// ([fimfictionSource] in phase 1).
  final String source;

  /// The story's canonical URL on the source site.
  final String sourceUrl;

  /// The source's content rating text ("Everyone", "Teen",
  /// "Mature" on Fimfiction).
  final String rating;

  final int ratingValue;

  /// The source's status text ("Complete" / "Incomplete").
  final String status;

  final String synopsis;

  /// The long description with BBCode stripped to plain text.
  final String description;

  final String? coverUrl;

  final int wordCount;

  final List<FanficChapterMeta> chapters;

  bool get finished => status.toLowerCase() == 'complete';

  /// Mature (rating value 2 on Fimfiction) imports as NSFW, so
  /// the existing hide-NSFW switch guards it like any other
  /// NSFW story. The API serves mature metadata without a
  /// login, so this flag is what keeps it from showing
  /// unannounced.
  bool get nsfw => ratingValue >= 2 || rating.toLowerCase() == 'mature';
}

/// Parses a Fimfiction story id from what the user pasted: a
/// bare id (`289663`) or a story/chapter/download URL
/// (`https://www.fimfiction.net/story/289663/summer-island`,
/// `.../story/289663/1/summer-island/summer-island`,
/// `.../story/download/289663/html`). Anything else — another
/// host, a search URL, free text — returns null: phase 1
/// imports by URL/ID only, it does not search.
int? parseFimfictionStoryId(String input) {
  final String trimmed = input.trim();
  if (trimmed.isEmpty) return null;
  if (RegExp(r'^\d+$').hasMatch(trimmed)) {
    final int? id = int.tryParse(trimmed);
    return id != null && id > 0 ? id : null;
  }
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'fimfiction.net' && host != 'www.fimfiction.net') return null;
  final List<String> segments = uri.pathSegments;
  // /story/<id>/... and /story/download/<id>/...
  if (segments.length >= 2 && segments[0] == 'story') {
    final int idIndex = segments[1] == 'download' ? 2 : 1;
    if (segments.length > idIndex) {
      final int? id = int.tryParse(segments[idIndex]);
      return id != null && id > 0 ? id : null;
    }
  }
  return null;
}

/// True when [url] is a Fimfiction story URL (the fanfic
/// analogue of `isWikiArticleUrl`).
bool isFanficUrl(String url) => parseFimfictionStoryId(url) != null;

/// Strips BBCode (`[i]…[/i]`, `[url=…]text[/url]`, …) to plain
/// text: Fimfiction's long description is BBCode, not HTML.
/// Link targets are dropped, their text kept.
String stripBbCode(String input) {
  String text = input.replaceAll('\r\n', '\n');
  text = text.replaceAllMapped(
    RegExp(r'\[url=[^\]]*\](.*?)\[/url\]', dotAll: true),
    (match) => match.group(1) ?? '',
  );
  text = text.replaceAll(
    RegExp(r'\[/?(?:i|b|u|s|quote|code|center|size=[^\]]*|color=[^\]]*)\]'),
    '',
  );
  text = text.replaceAll(RegExp(r'\[[a-zA-Z][^\]]*\]'), '');
  return text.trim();
}

/// Parses one API v1 story payload. Throws [FanficException]
/// on the `{"error": …}` body (HTTP 200!) and on payloads
/// without a story object.
FanficStory parseFimfictionStoryJson(Map<String, dynamic> json) {
  final Object? error = json['error'];
  if (error != null) {
    throw FanficException('Fimfiction answered: $error');
  }
  final Object? rawStory = json['story'];
  if (rawStory is! Map<String, dynamic>) {
    throw const FanficException(
      'Fimfiction did not return a story for that ID.',
    );
  }
  final Map<String, dynamic> story = rawStory;

  int asInt(Object? value) =>
      value is int ? value : int.tryParse('${value ?? ''}') ?? 0;
  String asString(Object? value) => value is String ? value : '';

  final Map<String, dynamic> author = story['author'] is Map<String, dynamic>
      ? story['author'] as Map<String, dynamic>
      : const {};
  final int authorId = asInt(author['id']);
  final String authorName = asString(author['name']);

  final List<FanficChapterMeta> chapters = [];
  final Object? rawChapters = story['chapters'];
  if (rawChapters is List) {
    for (final Object? raw in rawChapters) {
      if (raw is! Map<String, dynamic>) continue;
      final int chapterId = asInt(raw['id']);
      if (chapterId <= 0) continue;
      final int modified = asInt(raw['date_modified']);
      chapters.add(
        FanficChapterMeta(
          externalId: '$chapterId',
          title: asString(raw['title']).isEmpty
              ? 'Chapter ${chapters.length + 1}'
              : asString(raw['title']),
          words: asInt(raw['words']),
          link: asString(raw['link']),
          dateModified: modified > 0
              ? DateTime.fromMillisecondsSinceEpoch(modified * 1000)
              : null,
        ),
      );
    }
  }

  final String cover = asString(story['full_image']).isNotEmpty
      ? asString(story['full_image'])
      : asString(story['image']);
  final String description = stripBbCode(asString(story['description']));
  final String shortDescription = asString(story['short_description']);

  return FanficStory(
    externalId: '${asInt(story['id'])}',
    title: asString(story['title']),
    author: authorName,
    authorUrl: authorId > 0
        ? 'https://www.fimfiction.net/user/$authorId'
        : null,
    sourceUrl: asString(story['url']),
    rating: asString(story['content_rating_text']),
    ratingValue: asInt(story['content_rating']),
    status: asString(story['status']),
    synopsis: shortDescription.isNotEmpty ? shortDescription : description,
    description: description,
    coverUrl: cover.isEmpty ? null : cover,
    wordCount: asInt(story['words']),
    chapters: chapters,
  );
}

/// The Fimfiction API v1 client. One endpoint, no auth.
class FanficClient {
  FanficClient({Dio? dio}) : _dio = dio ?? _defaultDio();

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  final Dio _dio;

  /// Fetches the story [input] names (a URL or a bare ID).
  Future<FanficStory> fetchStory(String input) async {
    final String? deviantArtUrl = parseDeviantArtDeviationUrl(input);
    if (deviantArtUrl != null) return _fetchDeviantArt(deviantArtUrl);
    final int? id = parseFimfictionStoryId(input);
    if (id == null) {
      throw const FanficException(
        'Paste a Fimfiction story URL or ID, or a DeviantArt '
        'deviation URL — search is not available for fanfics yet.',
      );
    }
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        'https://www.fimfiction.net/api/story.php',
        queryParameters: {'story': id},
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (error) {
      throw FanficException(
        'Could not reach Fimfiction (${error.response?.statusCode ?? error.type.name}) — check the connection and try again.',
      );
    }
    final String body = response.data ?? '';
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const FanficException(
        'Fimfiction did not return story data for that ID.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FanficException(
        'Fimfiction did not return story data for that ID.',
      );
    }
    return parseFimfictionStoryJson(decoded);
  }

  /// A DeviantArt text deviation as a fanfic: oEmbed metadata
  /// (title, author, thumbnail) plus one chapter linking the
  /// deviation — the text itself stays on DeviantArt, like
  /// Fimfiction chapters in phase 1.
  Future<FanficStory> _fetchDeviantArt(String url) async {
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        'https://backend.deviantart.com/oembed',
        queryParameters: {'url': url},
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (error) {
      throw FanficException(
        'Could not reach DeviantArt (${error.response?.statusCode ?? error.type.name}) — check the connection and try again.',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.data ?? '');
    } on FormatException {
      throw const FanficException(
        'DeviantArt did not return data for that deviation.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FanficException(
        'DeviantArt did not return data for that deviation.',
      );
    }
    return deviantArtFanficFromOEmbed(decoded, url: url);
  }
}

/// The canonical deviation URL in [input], or null when it is
/// not a DeviantArt deviation link.
String? parseDeviantArtDeviationUrl(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'deviantart.com' && host != 'www.deviantart.com') return null;
  final List<String> segments = uri.pathSegments;
  if (segments.length >= 3 && segments[1] == 'art') {
    return 'https://www.deviantart.com/${segments[0]}/art/${segments[2]}';
  }
  return null;
}

FanficStory deviantArtFanficFromOEmbed(
  Map<String, dynamic> json, {
  required String url,
}) {
  final String title = json['title']?.toString() ?? 'Untitled';
  final String author = json['author_name']?.toString() ?? '';
  final String? thumbnail = json['thumbnail_url']?.toString();
  final String id = url.split('-').last;
  return FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: json['author_url']?.toString(),
    source: deviantArtSource,
    sourceUrl: url,
    rating: json['safety']?.toString() ?? '',
    coverUrl: (thumbnail == null || thumbnail.isEmpty) ? null : thumbnail,
    chapters: [FanficChapterMeta(externalId: id, title: title, link: url)],
  );
}

/// The local story an imported [fanfic] becomes: kind fanfic,
/// with the author/source/external/rating fields filled (schema
/// v26). [existing] keeps its id, dates, tags and category when
/// an already-imported fanfic is refreshed — only the remote
/// metadata is overwritten.
CharacterStory storyFromFanfic(FanficStory fanfic, {CharacterStory? existing}) {
  return CharacterStory(
    id: existing?.id,
    title: fanfic.title,
    synopsis: fanfic.synopsis,
    finished: fanfic.finished,
    nsfw: fanfic.nsfw,
    kind: CharacterStoryKind.fanfic,
    cover: fanfic.coverUrl == null
        ? existing?.cover
        : NoteImage.url(fanfic.coverUrl!),
    tags: existing?.tags ?? const [fimfictionSource],
    category: existing?.category ?? FeedCategory.general,
    author: fanfic.author.isEmpty ? null : fanfic.author,
    authorUrl: fanfic.authorUrl,
    source: fanfic.source,
    sourceUrl: fanfic.sourceUrl.isEmpty ? null : fanfic.sourceUrl,
    externalId: fanfic.externalId,
    rating: fanfic.rating.isEmpty ? null : fanfic.rating,
    wordCount: fanfic.wordCount > 0 ? fanfic.wordCount : null,
    createdAt: existing?.createdAt,
    updatedAt: existing?.updatedAt,
  );
}

/// The honest chapter blocks for an imported chapter: its
/// metadata and the link to read it on the source site. Phase 1
/// has no chapter text (Cloudflare — see the file doc), so the
/// chapter says exactly that instead of pretending to hold the
/// text.
List<JournalBlock> fanficChapterBlocks(FanficChapterMeta chapter) {
  final List<String> facts = [
    if (chapter.words > 0) '${chapter.words} words',
    'Imported from $fimfictionSourceLabel (metadata only)',
  ];
  return [
    JournalBlock.text(
      'This chapter was imported as metadata only: '
      '$fimfictionSourceLabel does not serve chapter text to the '
      'app, so the text itself stays on $fimfictionSourceLabel. '
      'Open the chapter link to read it there.',
    ),
    JournalBlock.text(facts.join(' • ')),
    if (chapter.link.isNotEmpty)
      JournalBlock.link(
        url: chapter.link,
        title: 'Read "${chapter.title}" on $fimfictionSourceLabel',
      ),
  ];
}

/// The local chapters for [fanfic]'s remote chapters that are
/// not imported yet. A remote chapter is already imported when
/// a local chapter carries its external id; local chapters
/// without one (written by hand, or imported before schema
/// v26) match by title, so an update never duplicates them.
List<FanficChapterMeta> newFanficChapters(
  FanficStory fanfic,
  List<CharacterChapter> existing,
) {
  final Set<String> importedIds = {
    for (final CharacterChapter chapter in existing)
      if (chapter.externalId != null) chapter.externalId!,
  };
  final Set<String> localTitles = {
    for (final CharacterChapter chapter in existing)
      if (chapter.externalId == null) chapter.title,
  };
  return [
    for (final FanficChapterMeta chapter in fanfic.chapters)
      if (!importedIds.contains(chapter.externalId) &&
          !localTitles.contains(chapter.title))
        chapter,
  ];
}

/// The outcome of importing (or updating) one fanfic.
class FanficImportResult {
  const FanficImportResult({
    required this.storyId,
    required this.addedChapters,
    required this.alreadyImported,
  });

  final int storyId;

  /// Chapters inserted by this import/update (0 when everything
  /// was already there).
  final int addedChapters;

  /// True when the fanfic was already in the library and this
  /// was a refresh instead of a first import.
  final bool alreadyImported;
}

/// Imports [fanfic] as a Story + chapters, or refreshes the
/// already-imported copy (matched by source + external id):
/// metadata is updated and only the chapters that are not
/// imported yet are inserted — importing the same URL twice
/// never duplicates the story or its chapters.
Future<FanficImportResult> importFanfic(
  CharacterRepository repository,
  FanficStory fanfic,
) async {
  final CharacterStory? existing = await repository.findStoryByExternal(
    fanfic.source,
    fanfic.externalId,
  );
  final int storyId;
  if (existing == null) {
    storyId = await repository.insertStory(storyFromFanfic(fanfic));
  } else {
    storyId = existing.id!;
    await repository.updateStory(storyFromFanfic(fanfic, existing: existing));
  }
  final List<CharacterChapter> local = await repository.chaptersForStory(
    storyId,
  );
  final List<FanficChapterMeta> fresh = newFanficChapters(fanfic, local);
  for (final FanficChapterMeta chapter in fresh) {
    await repository.insertChapter(
      CharacterChapter(
        storyId: storyId,
        title: chapter.title,
        blocks: fanficChapterBlocks(chapter),
        externalId: chapter.externalId,
        sourceUrl: chapter.link.isEmpty ? null : chapter.link,
      ),
    );
  }
  return FanficImportResult(
    storyId: storyId,
    addedChapters: fresh.length,
    alreadyImported: existing != null,
  );
}

/// The "update fanfic" action for an already-imported story:
/// re-fetch it from its source and insert only the new
/// chapters (see [importFanfic]).
Future<FanficImportResult> updateImportedFanfic(
  CharacterRepository repository,
  CharacterStory story, {
  FanficClient? client,
}) async {
  if (!story.isImportedFanfic) {
    throw const FanficException('This story was not imported from a source.');
  }
  final FanficStory fanfic = await (client ?? FanficClient()).fetchStory(
    story.externalId!,
  );
  return importFanfic(repository, fanfic);
}
