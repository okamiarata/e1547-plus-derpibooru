import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/actions.dart';
import 'package:e1547/post/data/furaffinity.dart';
import 'package:e1547/post/data/inkbunny.dart';
import 'package:e1547/post/data/local_bookmarks.dart';
import 'package:e1547/post/data/pixiv.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/post/data/sofurry.dart';
import 'package:e1547/post/data/weasyl.dart';
import 'package:e1547/post/data/wilddream.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/character_story.dart';
import 'package:e1547/studio/data/book_import.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/flist_groups.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/repository.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/task5.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Fanfic import/search data for Characters mode.
///
/// Sources:
/// - Fimfiction: metadata from the unauthenticated API v1;
///   tags and chapter text are read from the public story /
///   chapter-download HTML when the phone transport can reach
///   it (plain HTTP first, then the hidden WebView document
///   reader). No Fimfiction account/session is created: the
///   public pages are guest-readable in a browser, and the
///   API key route would need a client secret that must not
///   ship in the APK. When Cloudflare still refuses, chapters
///   import as honest metadata + link, labelled Fimfiction.
/// - DeviantArt: oEmbed metadata/tags guest; full literature /
///   journal HTML through the official `deviation/content`
///   endpoint when the existing Gallery OAuth session is
///   available. The same saved session is reused — fanfics
///   never ask for a second DeviantArt login.
/// - FurAffinity: story/poetry submissions by `/view/<id>/`
///   link and search, reusing the saved Gallery website
///   session (a+b cookies); text from the submission download
///   (txt/html/rtf/docx) when served.
/// - SoFurry: Writing search through
///   `/browse?q=<terms>&category=writing&page=<n>` plus
///   direct import from `/s/<id>.data`, reusing the existing
///   Gallery PAT/OAuth/Guest session. Adult/private Writing
///   follows whatever that session can see; guest stays
///   Clean-only.
///
/// Imported chapter text is stored as the same Journal blocks
/// used by Journals/Stories. Re-import/update refreshes
/// recognisable metadata-only placeholder chapters with real
/// text, without overwriting chapters the user edited.
const String fimfictionSource = 'fimfiction';

const String fimfictionSourceLabel = 'Fimfiction';

const String deviantArtSource = 'deviantart';

const String deviantArtSourceLabel = 'DeviantArt';

const String soFurrySource = 'sofurry';

const String furAffinitySource = 'furaffinity';

const String furAffinitySourceLabel = 'FurAffinity';

const String wildDreamSource = 'wilddream';

const String wildDreamSourceLabel = 'WildDream';

/// Wattpad is link-import only (Okami, 2026-12-08): never
/// in fanfic search.
const String wattpadSource = 'wattpad';

const String wattpadSourceLabel = 'Wattpad';

const String soFurrySourceLabel = 'SoFurry';

const String mlpFictionsSource = 'mlpfictions';

/// F-List group story threads import as fanfics (Okami,
/// 2026-12-10): link-import only, through the saved F-List
/// website session.
const String fListSource = 'f-list';

const String fListSourceLabel = 'F-List';

/// Pixiv Novels import by link (Okami, 2026-12-10): the
/// Gallery Reading chip searches them and Read imports the
/// novel through the saved Pixiv website session.
const String pixivSource = 'pixiv';

const String pixivSourceLabel = 'Pixiv';

/// §679 IWIFTP file archive (iwiftp.yerf.org): guest
/// text/PDF/ebook files through its ~search API and
/// folder listings; adult archive, imports NSFW-marked.
const String iwiftpSource = 'iwiftp';

const String iwiftpSourceLabel = 'IWIFTP (Yerf files)';

/// §1218 Linpx (linpx.ink): guest furry-novel reader,
/// largely Pixiv novels mirrored with full tags and
/// chapter text served guest (verified live 2026-12-30:
/// recent/search/detail cache endpoints). Bookmarks
/// local; no account favourite is claimed without HAR.
const String linpxSource = 'linpx';

const String linpxSourceLabel = 'Linpx';

/// §1282 Inkbunny Writing (submission type 12): search and
/// link import through its API, reusing the saved Gallery
/// sid when present, guest otherwise.
const String inkbunnySource = 'inkbunny';

const String inkbunnySourceLabel = 'Inkbunny';

/// §1283 Weasyl literary submissions (subtype literary,
/// ext txt in the Gallery mapping): search and link import
/// through the public web search + official API, reusing
/// the saved Gallery API key when present, guest otherwise.
const String weasylSource = 'weasyl';

const String weasylSourceLabel = 'Weasyl';

final Logger _linpxLogger = Logger('Linpx');

/// §1281: the one searchable fanfic source list, in menu
/// order. The Fiction/Stories source picker and the All
/// search both read this — §1218 wired Linpx search/import
/// into the client but the picker kept its own copy without
/// it, so Linpx never appeared in Fanfic sources.
const Set<String> fanficSearchSources = {
  fimfictionSource,
  deviantArtSource,
  soFurrySource,
  furAffinitySource,
  wildDreamSource,
  furrySearchEngineSource,
  mlpFictionsSource,
  ao3Source,
  iwiftpSource,
  linpxSource,
  // §1282: Pixiv novels and Inkbunny Writing were importable
  // (Pixiv) / readable in Gallery (Inkbunny) but missing here.
  pixivSource,
  inkbunnySource,
  // §1283: Weasyl literary writings, same omission class.
  weasylSource,
};

const String mlpFictionsSourceLabel = 'MLP Fictions';

/// Furry Search Engine search source key. Imported stories
/// keep [soFurrySource] (FSE indexes SoFurry submissions),
/// so the same story never duplicates in the library.
const String furrySearchEngineSource = 'fse';

/// §267: stored source key for a user-declared fanfic JSON.
String jsonFanficSourceKey(JsonSourceSpec spec) => 'json-fanfic:${spec.host}';

/// Human label for a stored fanfic [source] key.
String fanficSourceLabel(String? source) {
  if (source != null && source.startsWith('json-fanfic:')) {
    final String host = source.substring('json-fanfic:'.length);
    for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
      JsonSourceKind.fanfic,
    )) {
      if (spec.host == host) return spec.name;
    }
    return host;
  }
  return switch (source) {
    fimfictionSource => fimfictionSourceLabel,
    deviantArtSource => deviantArtSourceLabel,
    soFurrySource => soFurrySourceLabel,
    furAffinitySource => furAffinitySourceLabel,
    wildDreamSource => wildDreamSourceLabel,
    wattpadSource => wattpadSourceLabel,
    fanFictionNetSource => fanFictionNetSourceLabel,
    ao3Source => ao3SourceLabel,
    mlpFictionsSource => mlpFictionsSourceLabel,
    fListSource => fListSourceLabel,
    pixivSource => pixivSourceLabel,
    iwiftpSource => iwiftpSourceLabel,
    linpxSource => linpxSourceLabel,
    inkbunnySource => inkbunnySourceLabel,
    weasylSource => weasylSourceLabel,
    furrySearchEngineSource => 'Furry Search Engine',
    'epub' => 'EPUB',
    'pdf' => 'PDF',
    _ => source ?? '',
  };
}

class FanficException implements Exception {
  const FanficException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Saved Gallery sessions reused by fanfic import/search.
/// Stores are shared with the Gallery client when the chosen
/// identity is active, or kept per identity by the resolver;
/// [flush] waits for silent header persistence after a token
/// refresh.
class FanficSessions {
  const FanficSessions({
    this.deviantArt,
    this.soFurry,
    this.deviantArtUsername,
    this.soFurryUsername,
    this.soFurryWebsiteCookie,
    this.furAffinityHeaders,
    this.furAffinityUsername,
    this.fListHeaders,
    this.pixivHeaders,
    this.inkbunnyHeaders,
    this.weasylHeaders,
    this.weasylUsername,
    this.wildDreamHeaders,
    this.flush,
  });

  final DeviantArtSessionStore? deviantArt;
  final SoFurrySessionStore? soFurry;
  final String? deviantArtUsername;
  final String? soFurryUsername;
  final String? soFurryWebsiteCookie;

  /// Saved Gallery FurAffinity identity headers (Cookie +
  /// captured user agent), reused as-is.
  final Map<String, String>? furAffinityHeaders;
  final String? furAffinityUsername;

  /// Saved F-List website-session headers, reused for group
  /// story threads (cookies only to f-list.net).
  final Map<String, String>? fListHeaders;

  /// Saved Gallery Pixiv identity headers, reused for novel
  /// import (cookies only to pixiv.net).
  final Map<String, String>? pixivHeaders;

  /// Saved Gallery Inkbunny identity headers (sid reused
  /// only to inkbunny.net API calls).
  final Map<String, String>? inkbunnyHeaders;

  /// Saved Gallery Weasyl identity headers + username; the
  /// API key inside is reused only to weasyl.com (§680: a
  /// named identity only, never a guest identity's stale key).
  final Map<String, String>? weasylHeaders;
  final String? weasylUsername;

  /// Saved Gallery WildDream identity headers, reused for
  /// article search/import (cookie only to www.wilddream.net,
  /// filtered in the transport; phone 2026-12-11: guest
  /// article search was walled while Gallery, carrying the
  /// session, loaded).
  final Map<String, String>? wildDreamHeaders;
  final Future<void> Function()? flush;

  bool get deviantArtSignedIn => deviantArt?.hasSession ?? false;
  bool get soFurrySignedIn => soFurry?.hasSession ?? false;
  bool get soFurryHasWebsiteSession =>
      soFurryWebsiteCookie != null && soFurryWebsiteCookie!.isNotEmpty;
  bool get furAffinitySignedIn => hasFurAffinitySession(furAffinityHeaders);
  bool get pixivSignedIn => hasPixivSession(pixivHeaders);
  bool get inkbunnySignedIn => inkbunnySidFromHeaders(inkbunnyHeaders) != null;
  bool get weasylSignedIn =>
      weasylApiKeyForIdentity(weasylUsername, weasylHeaders) != null;
  bool get wildDreamSignedIn => hasWildDreamSession(wildDreamHeaders);
}

/// One chapter of a remote fanfic. [blocks] carries the real
/// chapter text when the source served it; empty means the
/// chapter imports as metadata + source link.
class FanficChapterMeta {
  const FanficChapterMeta({
    required this.externalId,
    required this.title,
    this.words = 0,
    this.link = '',
    this.dateModified,
    this.blocks = const [],
  });

  final String externalId;
  final String title;
  final int words;

  /// The chapter's reading URL on the source site.
  final String link;
  final DateTime? dateModified;
  final List<JournalBlock> blocks;

  bool get hasText => blocks.any(
    (block) =>
        block.type == JournalBlockType.text && block.text.trim().isNotEmpty,
  );

  FanficChapterMeta copyWith({
    String? title,
    int? words,
    String? link,
    List<JournalBlock>? blocks,
  }) => FanficChapterMeta(
    externalId: externalId,
    title: title ?? this.title,
    words: words ?? this.words,
    link: link ?? this.link,
    dateModified: dateModified,
    blocks: blocks ?? this.blocks,
  );
}

/// A remote fanfic ready to import as a [CharacterStory]
/// (kind fanfic) plus one [CharacterChapter] per chapter.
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
    this.tags = const [],
    this.chapters = const [],
    this.contentNote,
    this.nsfwOverride,
  });

  final String externalId;
  final String title;
  final String author;
  final String? authorUrl;

  /// Stored source key: [fimfictionSource], [deviantArtSource]
  /// or [soFurrySource].
  final String source;

  /// Canonical URL on the source site.
  final String sourceUrl;

  /// Source rating text (Everyone/Teen/Mature, adult, Adult…).
  final String rating;
  final int ratingValue;

  /// Source status text ("Complete" / "Incomplete").
  final String status;
  final String synopsis;
  final String description;
  final String? coverUrl;
  final int wordCount;

  /// Remote tags/categories/characters, normalised to the
  /// space-free tag shape Stories already uses.
  final List<String> tags;
  final List<FanficChapterMeta> chapters;

  /// Honest preview note when chapter text could not be
  /// fetched (guest limit, Cloudflare, …).
  final String? contentNote;

  bool get finished => status.toLowerCase() == 'complete';

  bool get hasChapterText => chapters.any((chapter) => chapter.hasText);

  /// Mature/Adult imports as NSFW so the hide-NSFW switch
  /// guards it like any other NSFW story.
  final bool? nsfwOverride;

  bool get nsfw {
    if (nsfwOverride != null) return nsfwOverride!;
    if (ratingValue >= 2) return true;
    final String value = rating.toLowerCase();
    return value.contains('mature') ||
        value.contains('adult') ||
        value == 'explicit' ||
        tags.contains('nsfw');
  }

  FanficStory copyWith({
    String? title,
    String? author,
    String? authorUrl,
    String? rating,
    int? ratingValue,
    String? status,
    String? synopsis,
    String? description,
    String? coverUrl,
    int? wordCount,
    List<String>? tags,
    List<FanficChapterMeta>? chapters,
    String? contentNote,
    bool clearContentNote = false,
    bool? nsfw,
  }) => FanficStory(
    externalId: externalId,
    title: title ?? this.title,
    author: author ?? this.author,
    authorUrl: authorUrl ?? this.authorUrl,
    source: source,
    sourceUrl: sourceUrl,
    rating: rating ?? this.rating,
    ratingValue: ratingValue ?? this.ratingValue,
    status: status ?? this.status,
    synopsis: synopsis ?? this.synopsis,
    description: description ?? this.description,
    coverUrl: coverUrl ?? this.coverUrl,
    wordCount: wordCount ?? this.wordCount,
    tags: tags ?? this.tags,
    chapters: chapters ?? this.chapters,
    contentNote: clearContentNote ? null : contentNote ?? this.contentNote,
    nsfwOverride: nsfw ?? nsfwOverride,
  );
}

/// One fanfic search result, before the full story is fetched
/// for preview/import.
class FanficSearchResult {
  const FanficSearchResult({
    required this.source,
    required this.externalId,
    required this.url,
    required this.title,
    this.author = '',
    this.coverUrl,
    this.rating = '',
    this.nsfw = false,
    this.wordCount = 0,
    this.status = '',
    this.synopsis = '',
    this.tags = const [],
  });

  final String source;
  final String externalId;
  final String url;
  final String title;
  final String author;
  final String? coverUrl;
  final String rating;
  final bool nsfw;
  final int wordCount;
  final String status;
  final String synopsis;
  final List<String> tags;
}

/// One page of fanfic search: results plus per-source errors,
/// so one source refusing never hides the others.
class FanficSearchPage {
  const FanficSearchPage({
    this.results = const [],
    this.errors = const {},
    this.hasMore = false,
  });

  final List<FanficSearchResult> results;

  /// Source key → readable error for that source only.
  final Map<String, String> errors;
  final bool hasMore;
}

/// Translates one fanfic search box query into [source]'s own
/// search shape (Okami, 2026-12-12: search must work by tags,
/// not only title). The box accepts plain terms plus
/// `tag:<tag>`, `#<tag>` and `author:<name>` (also `user:` /
/// `uploader:` / `artist:` / `by:`):
///
/// - Fimfiction: its `q` already searches
///   Title / Author / Description / #Tags (HAR placeholder),
///   so a tag term becomes `#<slug>`.
/// - DeviantArt: free-text `q` (tags included); an author
///   becomes the `user:` scope its translator understands.
///   A raw `tag:` token used to be dropped as a metatag.
/// - SoFurry / WildDream: the keyword/`q` term itself (a
///   WildDream tag click is exactly `keyword=<tag>`, HAR
///   wilddream-open-tags `keyword=furry`); prefix stripped,
///   text verbatim (WildDream tags are mostly Chinese).
/// - FurAffinity: a tag/plain term is an `@keywords` keyword
///   (its keyword/tag search); an author is `uploader:`.
/// - Furry Search Engine: native syntax (`tag:`, `author:`)
///   passes through untouched.
/// - MLP Fictions: static archive index, title/author only —
///   a `tag:` term is reported honestly by the search, never
///   silently searched as a title.
String fanficSearchQueryForSource(String source, String query) {
  final String text = query.trim();
  if (source == furrySearchEngineSource) return text;
  final List<String> terms = [];
  for (final String token in text.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final RegExpMatch? scoped = RegExp(
      r'^(tag|tags|author|user|uploader|artist|by):(.+)$',
      caseSensitive: false,
    ).firstMatch(token);
    final bool isTag =
        scoped != null &&
        (scoped.group(1)!.toLowerCase() == 'tag' ||
            scoped.group(1)!.toLowerCase() == 'tags');
    final bool isAuthor = scoped != null && !isTag;
    String body = scoped?.group(2) ?? token;
    if (body.startsWith('#') && body.length > 1) {
      body = body.substring(1);
      terms.add(
        source == fimfictionSource
            ? '#${body.replaceAll('_', '-')}'
            : body.replaceAll('_', ' '),
      );
      continue;
    }
    if (isAuthor) {
      terms.add(switch (source) {
        deviantArtSource => 'user:$body',
        furAffinitySource => 'uploader:$body',
        _ => body.replaceAll('_', ' '),
      });
    } else if (isTag) {
      terms.add(switch (source) {
        fimfictionSource => '#${body.replaceAll('_', '-')}',
        // FA keywords and WildDream keywords keep the tag's
        // own spelling; free-text sources read words.
        furAffinitySource || wildDreamSource => body,
        _ => body.replaceAll('_', ' '),
      });
    } else {
      terms.add(source == wildDreamSource ? body : body.replaceAll('_', ' '));
    }
  }
  return terms.join(' ');
}

/// Whether [result] is prohibited sexual-minor content
/// (§85) in a fanfic search: a minor signal in its tags,
/// title or synopsis plus a sexual context (adult rating,
/// NSFW flag, or a sexual tag/title/synopsis signal). Safe
/// results with a minor character and no sexual context
/// stay, exactly as on Pixiv/F-List.
bool fanficResultIsProhibited(FanficSearchResult result) {
  // AO3's "Underage" archive warning is by definition
  // sexual content involving a minor, whatever the rating.
  if (result.tags.contains('underage')) return true;
  final bool minor =
      result.tags.any(hasMinorSignal) ||
      hasMinorSignal(result.title, prose: true) ||
      hasMinorSignal(result.synopsis, prose: true);
  if (!minor) return false;
  final String rating = result.rating.toLowerCase();
  if (result.nsfw ||
      rating.contains('adult') ||
      rating.contains('explicit') ||
      rating == 'e') {
    return true;
  }
  return result.tags.any(hasSexualSignal) ||
      hasSexualSignal(result.title) ||
      hasSexualSignal(result.synopsis);
}

/// Normalises remote tag labels to Stories' space-free tags,
/// dropping empties and duplicates (order preserved).
List<String> normalizeFanficTags(Iterable<Object?> raw) {
  final List<String> tags = [];
  final Set<String> seen = {};
  for (final Object? item in raw) {
    String? label;
    if (item is String) {
      label = item;
    } else if (item is Map) {
      label =
          (item['name'] ?? item['tag_name'] ?? item['title'] ?? item['label'])
              ?.toString();
    } else if (item != null) {
      label = item.toString();
    }
    if (label == null) continue;
    for (final String part in label.split(',')) {
      final String tag = part
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      if (tag.isNotEmpty && seen.add(tag)) tags.add(tag);
    }
  }
  return tags;
}

List<String> _tagsFromPayload(Object? value) {
  if (value is List) return normalizeFanficTags(value);
  if (value is String) return normalizeFanficTags([value]);
  if (value is Map) return normalizeFanficTags(value.values);
  return const [];
}

List<String> _mergeTags(Iterable<List<String>> groups) =>
    normalizeFanficTags([for (final List<String> group in groups) ...group]);

int _wordCountOfBlocks(List<JournalBlock> blocks) {
  int words = 0;
  for (final JournalBlock block in blocks) {
    final String text = block.text.trim();
    if (text.isNotEmpty) words += text.split(RegExp(r'\s+')).length;
  }
  return words;
}

/// Converts source HTML to Journal blocks, dropping page
/// chrome. Reuses the wiki HTML converter so links/images
/// behave exactly like Journals/Wikis.
List<JournalBlock> fanficBlocksFromHtml(String html, {String? baseUrl}) {
  if (html.trim().isEmpty) return const [];
  return wikiArticleBlocksFromHtml(html, baseUrl: baseUrl)
      .where(
        (block) =>
            block.type != JournalBlockType.text || block.text.trim().isNotEmpty,
      )
      .toList();
}

/// Converts plain text (or HTML, detected by tags) to blocks:
/// blank lines split paragraphs.
List<JournalBlock> fanficBlocksFromText(String text, {String? baseUrl}) {
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return const [];
  if (RegExp(
    r'<(?:p|div|br|h[1-6]|ul|ol|blockquote)[\s>]',
    caseSensitive: false,
  ).hasMatch(trimmed)) {
    final List<JournalBlock> blocks = fanficBlocksFromHtml(
      trimmed,
      baseUrl: baseUrl,
    );
    if (blocks.isNotEmpty) return blocks;
  }
  return [
    for (final String paragraph in trimmed.split(RegExp(r'\n\s*\n')))
      if (paragraph.trim().isNotEmpty) JournalBlock.text(paragraph.trim()),
  ];
}

/// DeviantArt literature body from any payload shape the
/// official API / page state serves: `deviation/content`
/// HTML, or the deviation's `text_content` editor document
/// (tiptap JSON in `markup`/`features`, Draft.js blocks, or
/// plain HTML on old bodies). Excerpt/description metadata
/// is never promoted: only body-bearing fields count, and
/// the result must clear the same length bar as the HTML
/// fallback.
List<JournalBlock> deviantArtLiteratureBlocksFromPayload(Object? payload) {
  String best = '';
  void consider(Object? candidate) {
    // Editor documents arrive both JSON-string-wrapped and
    // already decoded (Map/List). Stringifying a decoded
    // document with toString() is not JSON and flattened to
    // nothing, so re-encode those shapes (2026-12-09).
    final String raw = switch (candidate) {
      String text => text,
      Map() || List() => jsonEncode(candidate),
      _ => '',
    };
    final String text = deviantArtFlattenEditorText(raw);
    if (text.length < 200) return;
    final String lower = text.toLowerCase();
    if (lower.contains('join deviantart to continue') ||
        lower.contains('log in to view')) {
      return;
    }
    if (text.length > best.length) best = text;
  }

  void collect(Object? value, int depth) {
    if (depth > 14) return;
    if (value is Map) {
      for (final MapEntry<dynamic, dynamic> entry in value.entries) {
        final String key = '${entry.key}'.toLowerCase().replaceAll('_', '');
        if (const {
          'html',
          'markup',
          'features',
          'journaltext',
          'literaturetext',
          'deviationtext',
        }.contains(key)) {
          consider(entry.value);
        }
        // text_content.body / .html are editor documents.
        // The whole text_content value is also a candidate:
        // some routes serve it as a bare HTML/editor string,
        // and flattening a map walks only its body-bearing
        // children, never the excerpt.
        if (key == 'textcontent') {
          consider(entry.value);
          if (entry.value is Map) {
            final Map<dynamic, dynamic> tc = entry.value as Map;
            for (final String inner in const [
              'body',
              'html',
              'text',
              'content',
              'markup',
              'features',
            ]) {
              final Object? doc = tc[inner];
              if (doc is Map) {
                consider(doc['markup']);
                consider(doc['features']);
                consider(doc);
              } else {
                consider(doc);
              }
            }
          }
        }
        collect(entry.value, depth + 1);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        collect(item, depth + 1);
      }
    }
  }

  collect(payload, 0);
  if (best.isEmpty) return const [];
  return fanficBlocksFromText(best, baseUrl: 'https://www.deviantart.com');
}

/// Flattens a DeviantArt editor document to plain text:
/// tiptap JSON (`{"type":"doc","content":[...]}`), Draft.js
/// JSON (`{"blocks":[{"text":...}]}`), JSON-string-wrapped
/// variants of either, or plain HTML/text unchanged.
String deviantArtFlattenEditorText(String raw) {
  String text = raw.trim();
  if (text.isEmpty) return '';
  for (int i = 0; i < 3; i++) {
    if (!text.startsWith('{') &&
        !text.startsWith('[') &&
        !text.startsWith('"')) {
      break;
    }
    try {
      final Object? decoded = jsonDecode(text);
      if (decoded is String) {
        text = decoded.trim();
        continue;
      }
      final List<String> paragraphs = [];
      void walk(Object? node) {
        if (node is Map) {
          final Object? type = node['type'];
          if (type == 'text' && node['text'] is String) {
            if (paragraphs.isEmpty) paragraphs.add('');
            paragraphs[paragraphs.length - 1] += node['text'] as String;
            return;
          }
          if (type == 'hardBreak' || type == 'hard_break') {
            if (paragraphs.isNotEmpty) paragraphs.add('');
            return;
          }
          final bool block =
              type == 'paragraph' ||
              type == 'heading' ||
              type == 'blockquote' ||
              type == 'listItem' ||
              type == 'list_item';
          if (block) paragraphs.add('');
          final Object? content = node['content'];
          if (content is List) {
            for (final Object? child in content) {
              walk(child);
            }
          }
          // Current tiptap markup wraps the doc:
          // {"version":1,"document":{"type":"doc",...}}.
          // The bare-doc shape alone flattened to nothing,
          // which kept real literature metadata-only.
          for (final String wrapper in const [
            'document',
            'children',
            'body',
            'html',
          ]) {
            final Object? child = node[wrapper];
            if (child is Map || child is List) walk(child);
          }
          // Draft.js block.
          if (node['text'] is String && node.containsKey('key')) {
            paragraphs.add(node['text'] as String);
          }
          final Object? blocks = node['blocks'];
          if (blocks is List) {
            for (final Object? child in blocks) {
              walk(child);
            }
          }
        } else if (node is List) {
          for (final Object? child in node) {
            walk(child);
          }
        }
      }

      walk(decoded);
      final String joined = paragraphs
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .join('\n\n');
      return joined.isEmpty ? '' : joined;
    } on Object {
      break;
    }
  }
  return wellFormedUtf16(_htmlToPlainText(text));
}

/// Parses a Fimfiction story id from a bare id or story /
/// chapter / download URL. Anything else returns null.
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
  if (segments.length >= 2 && segments[0] == 'story') {
    final int idIndex = segments[1] == 'download' ? 2 : 1;
    if (segments.length > idIndex) {
      final int? id = int.tryParse(segments[idIndex]);
      return id != null && id > 0 ? id : null;
    }
  }
  return null;
}

/// The canonical DeviantArt deviation URL in [input], or null.
String? parseDeviantArtDeviationUrl(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'deviantart.com' && host != 'www.deviantart.com') return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 &&
      (segments[1] == 'art' || segments[1] == 'journal')) {
    return 'https://www.deviantart.com/${segments[0]}/${segments[1]}/${segments[2]}';
  }
  return null;
}

/// The SoFurry submission id in [input], or null.
String? parseSoFurrySubmissionId(String input) {
  final SoFurryLink? parsed = parseSoFurryLink(input.trim());
  if (parsed == null || parsed.kind != 'post') return null;
  final String? id = parsed.submissionId;
  return id == null || id.isEmpty ? null : id;
}

/// The MLP Fictions story URL in [input], or null.
/// Pattern: `/story/<id>/<slug>.html` (static French archive,
/// guest-readable, EPUB per story).
String? parseMlpFictionsStoryUrl(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'mlpfictions.com' && host != 'www.mlpfictions.com') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 &&
      segments[0].toLowerCase() == 'story' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    return 'https://mlpfictions.com/story/${segments[1]}/${segments[2]}';
  }
  return null;
}

/// The Furry Search Engine story id in [input], or null.
/// Hosts: fse.anthro.fr, stories.anthro.fr (SFW),
/// sofurry.anthro.fr (old name). Path `/stories/<id>-<slug>`.
String? parseFurrySearchEngineStoryId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'fse.anthro.fr' &&
      host != 'stories.anthro.fr' &&
      host != 'sofurry.anthro.fr') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments[0] != 'stories') return null;
  String first = segments[1];
  if (first.endsWith('.txt')) first = first.substring(0, first.length - 4);
  final String id = first.split('-').first;
  return RegExp(r'^[A-Za-z0-9_]+$').hasMatch(id) ? id : null;
}

/// The FurAffinity submission id in [input] (`/view/<id>/`),
/// or null.
String? parseFurAffinitySubmissionId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'furaffinity.net' && host != 'www.furaffinity.net') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 &&
      segments[0] == 'view' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    return segments[1];
  }
  return null;
}

/// FurAffinity submission page HTML → fanfic story plus its
/// Download URL. [blocks] carries extracted download text
/// when the caller fetched it. Pure parser.
({FanficStory story, String? downloadUrl}) furAffinityStoryFromHtml(
  String html, {
  required String id,
  List<JournalBlock> blocks = const [],
}) {
  final dom.Document document = html_parser.parse(html);
  final String url = 'https://www.furaffinity.net/view/$id/';
  String title =
      document.querySelector('.submission-title h2')?.text.trim() ?? '';
  if (title.isEmpty) {
    title = document.querySelector('title')?.text.trim() ?? 'FurAffinity story';
    title = title.split(' by ').first.trim();
  }
  final dom.Element? authorLink = document.querySelector(
    '.submission-description-artist a[href^="/user/"]',
  );
  final String author =
      RegExp(
        r'/user/([^/]+)/',
      ).firstMatch(authorLink?.attributes['href'] ?? '')?.group(1) ??
      '';
  final dom.Element? descriptionNode = document.querySelector(
    '.submission-description-text',
  );
  descriptionNode?.querySelector('div.submission-footer')?.remove();
  final String description = cleanImportedDescription(
    descriptionNode?.innerHtml ?? descriptionNode?.text,
  );
  final String ratingText =
      document
          .querySelector('.submission-page-stats div[class*="c-contentRating"]')
          ?.text
          .trim() ??
      '';
  final String rating = switch (furAffinityRating(ratingText)) {
    'e' => 'Adult',
    'q' => 'Mature',
    _ => 'General',
  };
  String? downloadUrl;
  for (final dom.Element link in document.querySelectorAll('a')) {
    if (link.text.trim() == 'Download') {
      final String href = link.attributes['href'] ?? '';
      if (href.isNotEmpty) {
        downloadUrl = href.startsWith('//')
            ? 'https:$href'
            : href.startsWith('/')
            ? 'https://www.furaffinity.net$href'
            : href;
      }
      break;
    }
  }
  final dom.Element? img = document.querySelector('img#submissionImg');
  String? cover = img?.attributes['data-preview-src'] ?? img?.attributes['src'];
  if (cover != null && cover.startsWith('//')) cover = 'https:$cover';
  final List<String> tags = normalizeFanficTags(
    furAffinitySubmissionTagsFromHtml(html),
  );
  final int words = blocks
      .where((block) => block.type == JournalBlockType.text)
      .fold(0, (sum, block) => sum + block.text.split(RegExp(r'\s+')).length);
  final FanficStory story = FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: author.isEmpty
        ? null
        : 'https://www.furaffinity.net/user/$author/',
    source: furAffinitySource,
    sourceUrl: url,
    rating: rating,
    ratingValue: rating == 'Adult'
        ? 2
        : rating == 'Mature'
        ? 1
        : 0,
    synopsis: cleanImportedDescription(description),
    description: description,
    coverUrl: cover,
    wordCount: words,
    tags: tags,
    chapters: [
      FanficChapterMeta(
        externalId: id,
        title: title,
        words: words,
        link: url,
        blocks: blocks,
      ),
    ],
    contentNote: blocks.isEmpty
        ? 'FurAffinity did not serve readable story text for '
              'this submission (PDF or unsupported document); '
              'it imports as metadata + link.'
        : null,
  );
  return (story: story, downloadUrl: downloadUrl);
}

/// FurAffinity search page HTML → story/poetry results.
List<FanficSearchResult> furAffinitySearchResultsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final List<FanficSearchResult> results = [];
  final Set<String> seen = {};
  for (final dom.Element figure in document.querySelectorAll(
    'figure[id^="sid-"]',
  )) {
    final String id = (figure.attributes['id'] ?? '').substring(4);
    if (id.isEmpty || !seen.add(id)) continue;
    final List<dom.Element> caption = figure.querySelectorAll('figcaption p a');
    if (caption.length < 2) continue;
    final String author =
        RegExp(
          r'/user/([^/]+)/',
        ).firstMatch(caption[1].attributes['href'] ?? '')?.group(1) ??
        '';
    final String? thumb = figure.querySelector('img')?.attributes['src'];
    final String rating = switch (furAffinityRating(
      figure.attributes['class'],
    )) {
      'e' => 'Adult',
      'q' => 'Mature',
      _ => 'General',
    };
    results.add(
      FanficSearchResult(
        source: furAffinitySource,
        externalId: id,
        url: 'https://www.furaffinity.net/view/$id/',
        title: caption[0].text.trim(),
        author: author,
        coverUrl: thumb == null
            ? null
            : thumb.startsWith('//')
            ? 'https:$thumb'
            : thumb,
        rating: rating,
        nsfw: rating != 'General',
      ),
    );
  }
  return results;
}

/// Extracts readable blocks from a FurAffinity story
/// download (txt/html/rtf/docx). Other documents return [].
List<JournalBlock> furAffinityDownloadBlocks(
  List<int> bytes,
  String downloadUrl,
) {
  final String ext = downloadUrl.split('?').first.split('.').last.toLowerCase();
  try {
    if (ext == 'docx') {
      final Archive archive = ZipDecoder().decodeBytes(bytes);
      final ArchiveFile? file = archive.findFile('word/document.xml');
      if (file == null) return const [];
      String xml = utf8.decode(file.content as List<int>);
      xml = xml
          .replaceAll(RegExp(r'</w:p>'), '\n\n')
          .replaceAll(RegExp(r'<w:br[^>]*/>'), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '');
      return fanficBlocksFromText(_decodeEntities(xml));
    }
    if (ext == 'txt' || ext == 'html' || ext == 'htm') {
      return fanficBlocksFromText(
        utf8.decode(bytes, allowMalformed: true),
        baseUrl: 'https://www.furaffinity.net',
      );
    }
    if (ext == 'rtf') {
      String text = utf8.decode(bytes, allowMalformed: true);
      text = text
          .replaceAll(RegExp(r'\\par\b'), '\n\n')
          .replaceAll(RegExp(r'\\[a-z]+-?\d* ?'), '')
          .replaceAll(RegExp(r'[{}]'), '');
      return fanficBlocksFromText(text);
    }
  } on Object {
    return const [];
  }
  return const [];
}

String _decodeEntities(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'");

/// The WildDream article/journal id in [input]
/// (`/journal/view/<id>` on wilddream.net or its mirror).
String? parseWildDreamArticleId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'wilddream.net' &&
      host != 'www.wilddream.net' &&
      host != 'static.zjuapa.com') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 &&
      segments[0].toLowerCase() == 'journal' &&
      segments[1].toLowerCase() == 'view' &&
      RegExp(r'^\d+$').hasMatch(segments[2])) {
    return segments[2];
  }
  return null;
}

/// WildDream article page HTML → fanfic story. Defensive:
/// title from heading/title, author from the first /user/
/// link, body from paragraph text. Pure parser.
FanficStory wildDreamArticleFromHtml(String html, {required String id}) {
  final dom.Document document = html_parser.parse(html);
  final String url = 'https://www.wilddream.net/journal/view/$id';
  String title = document.querySelector('h1')?.text.trim() ?? '';
  if (title.isEmpty || title.toLowerCase().contains('wilddream')) {
    title = document.querySelector('title')?.text.trim() ?? '';
    title = title.split(RegExp(r'\s[-|]\s')).first.trim();
  }
  if (title.isEmpty) title = 'WildDream article';
  String author = '';
  for (final dom.Element link in document.querySelectorAll('a[href]')) {
    final RegExpMatch? match = RegExp(
      r'/user/([^/?#]+)',
    ).firstMatch(link.attributes['href'] ?? '');
    if (match != null) {
      author = Uri.decodeComponent(match.group(1)!);
      break;
    }
  }
  final List<String> paragraphs = [
    for (final dom.Element p in document.querySelectorAll('p'))
      if (p.text.trim().length >= 20) p.text.trim(),
  ];
  final List<JournalBlock> blocks = [
    for (final String paragraph in paragraphs) JournalBlock.text(paragraph),
  ];
  final int words = paragraphs.fold(
    0,
    (sum, p) => sum + p.split(RegExp(r'\s+')).length,
  );
  return FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: author.isEmpty
        ? null
        : 'https://www.wilddream.net/user/${Uri.encodeComponent(author)}',
    source: wildDreamSource,
    sourceUrl: url,
    rating: 'General',
    synopsis: cleanImportedDescription(
      paragraphs.isEmpty ? '' : paragraphs.first,
    ),
    wordCount: words,
    chapters: [
      FanficChapterMeta(
        externalId: id,
        title: title,
        words: words,
        link: url,
        blocks: blocks,
      ),
    ],
    contentNote: blocks.isEmpty
        ? 'WildDream did not serve readable article text; '
              'it imports as metadata + link.'
        : null,
  );
}

/// WildDream article list/search HTML → results (anchors to
/// /journal/view/<id>).
List<FanficSearchResult> wildDreamArticleResultsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final Map<String, FanficSearchResult> byId = {};
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final RegExpMatch? match = RegExp(
      r'/journal/view/(\d+)',
      caseSensitive: false,
    ).firstMatch(anchor.attributes['href'] ?? '');
    if (match == null) continue;
    // The footer carries a platform journal link on every
    // page (HAR: /journal/view/4 "Wilddream Platform…") —
    // chrome, never a search result.
    bool inFooter = false;
    for (dom.Element? node = anchor.parent; node != null; node = node.parent) {
      if (node.id == 'footer') {
        inFooter = true;
        break;
      }
    }
    if (inFooter) continue;
    final String id = match.group(1)!;
    String title = anchor.attributes['title']?.trim() ?? '';
    if (title.isEmpty) {
      title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    if (title.isEmpty) {
      title = anchor.querySelector('img')?.attributes['alt']?.trim() ?? '';
    }
    if (title.isEmpty) {
      // Article cards can carry the title beside a bare
      // cover anchor: take the card's heading/first line.
      dom.Element? card = anchor.parent;
      for (int depth = 0; card != null && depth < 3; depth++) {
        title =
            card
                .querySelector('h1, h2, h3, h4')
                ?.text
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim() ??
            '';
        if (title.isNotEmpty) break;
        card = card.parent;
      }
    }
    if (title.isEmpty || byId.containsKey(id)) continue;
    // Best-effort card metadata: author link, cover and tag
    // links (a tag click is keyword=<tag>) near the anchor.
    String author = '';
    String? coverUrl;
    final List<String> tags = [];
    dom.Element? card = anchor.parent;
    for (int depth = 0; card != null && depth < 3; depth++) {
      for (final dom.Element link in card.querySelectorAll('a[href]')) {
        final String href = link.attributes['href'] ?? '';
        final RegExpMatch? user = RegExp(
          r'/(?:user|art/userpage/gallery/userpagename)/([^/?#]+)',
        ).firstMatch(href);
        if (user != null && author.isEmpty) {
          author = Uri.decodeComponent(user.group(1)!);
        }
        final String? keyword = Uri.tryParse(
          href.replaceAll('&amp;', '&'),
        )?.queryParameters['keyword'];
        if (keyword != null && keyword.trim().isNotEmpty) {
          tags.add(keyword.trim());
        }
      }
      coverUrl ??= card.querySelector('img')?.attributes['src']?.trim();
      if (author.isNotEmpty && coverUrl != null) break;
      card = card.parent;
    }
    byId[id] = FanficSearchResult(
      source: wildDreamSource,
      externalId: id,
      url: 'https://www.wilddream.net/journal/view/$id',
      title: title,
      author: author,
      coverUrl: coverUrl == null || coverUrl.isEmpty
          ? null
          : wildDreamMediaUrl(coverUrl),
      rating: 'General',
      tags: normalizeFanficTags(tags),
    );
  }
  return byId.values.toList();
}

/// The Wattpad story id in [input] (`/story/<id>-slug`), or
/// a part id prefixed `part:` (`/<partId>-slug`).
String? parseWattpadStoryId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'wattpad.com' && host != 'www.wattpad.com') return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 && segments[0] == 'story') {
    final String id = segments[1].split('-').first;
    return RegExp(r'^\d+$').hasMatch(id) ? id : null;
  }
  if (segments.length == 1) {
    final String id = segments[0].split('-').first;
    if (RegExp(r'^\d+$').hasMatch(id)) return 'part:$id';
  }
  return null;
}

/// Wattpad story JSON (api/v3) → fanfic story. Chapter
/// blocks are filled by the caller from storytext.
FanficStory wattpadStoryFromJson(Map<String, dynamic> json) {
  final Map<String, dynamic> user = json['user'] is Map<String, dynamic>
      ? json['user'] as Map<String, dynamic>
      : const {};
  final String author = user['name'] as String? ?? '';
  final bool mature = json['mature'] as bool? ?? false;
  final List<dynamic> parts = json['parts'] is List
      ? json['parts'] as List<dynamic>
      : const [];
  return FanficStory(
    externalId: '${json['id']}',
    title: json['title'] as String? ?? 'Wattpad story',
    author: author,
    authorUrl: author.isEmpty
        ? null
        : 'https://www.wattpad.com/user/${Uri.encodeComponent(author)}',
    source: wattpadSource,
    sourceUrl:
        json['url'] as String? ?? 'https://www.wattpad.com/story/${json['id']}',
    rating: mature ? 'Mature' : 'Everyone',
    ratingValue: mature ? 2 : 0,
    status: (json['completed'] as bool? ?? false) ? 'Complete' : 'Incomplete',
    synopsis: cleanImportedDescription(json['description']?.toString()),
    description: cleanImportedDescription(json['description']?.toString()),
    coverUrl: json['cover'] as String?,
    wordCount: (json['length'] as num?)?.toInt() ?? 0,
    tags: normalizeFanficTags(
      (json['tags'] is List ? json['tags'] as List<dynamic> : const []).map(
        (tag) => tag.toString(),
      ),
    ),
    chapters: [
      for (final dynamic part in parts)
        if (part is Map<String, dynamic>)
          FanficChapterMeta(
            externalId: '${part['id']}',
            title: part['title'] as String? ?? 'Chapter',
            words: (part['length'] as num?)?.toInt() ?? 0,
            link: part['url'] as String? ?? '',
          ),
    ],
  );
}

/// FanFiction.net is link-import only (Okami, 2026-12-13
/// §215, m.fanfiction.net): no search integration and no
/// session — public story pages read as guest, plain HTTP
/// first and the hidden WebView reader when the site walls
/// the plain read (it is Cloudflare-fronted).
const String fanFictionNetSource = 'fanfiction-net';

const String fanFictionNetSourceLabel = 'FanFiction.net';

/// The FanFiction.net story id in [input]
/// (`/s/<id>/<chapter>/<slug>` on www, m or bare host), or
/// null.
String? parseFanFictionNetStoryId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'fanfiction.net' &&
      host != 'www.fanfiction.net' &&
      host != 'm.fanfiction.net') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 &&
      segments[0] == 's' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    return segments[1];
  }
  return null;
}

String fanFictionNetStoryUrl(String id, [int chapter = 1]) =>
    'https://www.fanfiction.net/s/$id/$chapter/';

String fanFictionNetChapterUrl(String id, int chapter) =>
    'https://m.fanfiction.net/s/$id/$chapter/';

/// Chapter text blocks from one FanFiction.net chapter page
/// (`#storytext` / `.storytext` / `#storycontent`). Empty
/// for challenge/login pages — never page chrome as text.
List<JournalBlock> fanFictionNetChapterBlocksFromHtml(String html) {
  if (html.trim().isEmpty || htmlIsBotChallenge(html)) return const [];
  final dom.Document document = html_parser.parse(html);
  for (final String selector in const [
    '#storytext',
    '.storytext',
    '#storycontent',
  ]) {
    final dom.Element? element = document.querySelector(selector);
    if (element != null && element.text.trim().isNotEmpty) {
      for (final dom.Element chrome in element.querySelectorAll(
        'script, style, ins, .ad-container',
      )) {
        chrome.remove();
      }
      return fanficBlocksFromHtml(
        element.outerHtml,
        baseUrl: 'https://www.fanfiction.net',
      );
    }
  }
  return const [];
}

/// One FanFiction.net chapter page (mobile or desktop shape)
/// → fanfic story: title/author/summary/rating/genre/
/// characters/language/words/status from the profile header,
/// chapter list from `#chap_select`, and this page's chapter
/// text. The caller fills the other chapters sequentially.
FanficStory fanFictionNetStoryFromHtml(
  String html, {
  required String id,
  int chapter = 1,
}) {
  final dom.Document document = html_parser.parse(html);
  String meta(String property) =>
      document
          .querySelector('meta[property="$property"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  String clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  String title = clean(
    document.querySelector('#profile_top b.xcontrast_txt')?.text ??
        document.querySelector('#content b')?.text ??
        '',
  );
  if (title.isEmpty) {
    title = clean(meta('og:title'));
    // "Title, a Fandom fanfic | FanFiction" / "Title Chapter
    // 1: X, a Fandom fanfic | FanFiction".
    title = title
        .replaceAll(RegExp(r'\s*\|\s*FanFiction.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r',\s*an?\s+.*\s+fanfic$', caseSensitive: false), '')
        .trim();
  }
  if (title.isEmpty) title = 'FanFiction.net story';

  String author = '';
  String? authorUrl;
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    if (RegExp(r'^/u/\d+/').hasMatch(href)) {
      author = clean(anchor.text);
      authorUrl = 'https://www.fanfiction.net$href';
      break;
    }
  }

  final String bodyText = clean(document.body?.text ?? '');
  String infoField(String label) =>
      RegExp(
        '$label:\\s*([^\\-]+?)(?:\\s+-\\s+|\\s*\$)',
        caseSensitive: false,
      ).firstMatch(bodyText)?.group(1)?.trim() ??
      '';
  final String ratingCode =
      RegExp(
        r'(?:Fiction\s+)?Rated:\s*(?:Fiction\s+)?(K\+|K|T|M|MA)\b',
        caseSensitive: false,
      ).firstMatch(bodyText)?.group(1)?.toUpperCase() ??
      '';
  final (String rating, int ratingValue) = switch (ratingCode) {
    'M' || 'MA' => ('Mature', 2),
    'T' => ('Teen', 1),
    'K' || 'K+' => ('Everyone', 0),
    _ => ('', 0),
  };
  final int words =
      int.tryParse(infoField('Words').replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  final bool complete = RegExp(
    r'Status:\s*Complete',
    caseSensitive: false,
  ).hasMatch(bodyText);

  // Summary: the profile header div, else og:description
  // minus its trailing rating line.
  String synopsis = '';
  final dom.Element? profile = document.querySelector('#profile_top');
  if (profile != null) {
    for (final dom.Element div in profile.querySelectorAll('div')) {
      final String text = clean(div.text);
      if (text.length > synopsis.length &&
          !text.toLowerCase().startsWith('rated')) {
        synopsis = text;
      }
    }
  }
  if (synopsis.isEmpty) {
    synopsis = clean(
      meta('og:description'),
    ).replaceAll(RegExp(r'\s*Rated:.*$', caseSensitive: false), '').trim();
  }

  // Tags: fandom (pre-story breadcrumb), genre, characters in
  // [brackets], language — the site's own labels.
  final List<String> labels = [];
  final dom.Element? crumbs = document.querySelector('#pre_story_links');
  if (crumbs != null) {
    final List<dom.Element> anchors = crumbs.querySelectorAll('a');
    if (anchors.isNotEmpty) labels.add(clean(anchors.last.text));
  }
  final String genre =
      RegExp(
        r'Rated:\s*(?:Fiction\s+)?(?:K\+|K|T|M|MA)\s*-\s*([^-]+?)\s*-\s*([^-]+?)\s*-',
        caseSensitive: false,
      ).firstMatch(bodyText)?.group(2)?.trim() ??
      '';
  labels.addAll(genre.split('/'));
  for (final RegExpMatch match in RegExp(
    r'\[([^\]]+)\]',
  ).allMatches(bodyText)) {
    labels.addAll((match.group(1) ?? '').split(','));
  }
  final String language =
      RegExp(
        r'Rated:\s*(?:Fiction\s+)?(?:K\+|K|T|M|MA)\s*-\s*([^-]+?)\s*-',
        caseSensitive: false,
      ).firstMatch(bodyText)?.group(1)?.trim() ??
      '';
  if (language.isNotEmpty && language.length <= 30) labels.add(language);

  final String? coverUrl = profile?.querySelector('img')?.attributes['src'];

  // Chapters from the navigation select; a one-chapter story
  // has none and is just itself.
  final List<FanficChapterMeta> chapters = [];
  final dom.Element? select = document.querySelector(
    '#chap_select, select#jump',
  );
  if (select != null) {
    for (final dom.Element option in select.querySelectorAll('option')) {
      final int? number = int.tryParse(option.attributes['value'] ?? '');
      if (number == null || number <= 0) continue;
      String chapterTitle = clean(
        option.text,
      ).replaceAll(RegExp(r'^\d+\.\s*'), '').trim();
      if (chapterTitle.isEmpty) chapterTitle = 'Chapter $number';
      chapters.add(
        FanficChapterMeta(
          externalId: '$id#$number',
          title: chapterTitle,
          link: fanFictionNetChapterUrl(id, number),
        ),
      );
    }
  }
  if (chapters.isEmpty) {
    chapters.add(
      FanficChapterMeta(
        externalId: '$id#1',
        title: title,
        link: fanFictionNetChapterUrl(id, 1),
      ),
    );
  }
  final List<JournalBlock> blocks = fanFictionNetChapterBlocksFromHtml(html);
  final List<FanficChapterMeta> filled = [
    for (int i = 0; i < chapters.length; i++)
      i + 1 == chapter && blocks.isNotEmpty
          ? chapters[i].copyWith(
              words: _wordCountOfBlocks(blocks),
              blocks: blocks,
            )
          : chapters[i],
  ];

  return FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: authorUrl,
    source: fanFictionNetSource,
    sourceUrl: fanFictionNetStoryUrl(id),
    rating: rating,
    ratingValue: ratingValue,
    status: complete ? 'Complete' : 'Incomplete',
    synopsis: cleanImportedDescription(synopsis),
    description: cleanImportedDescription(synopsis),
    coverUrl: coverUrl == null || coverUrl.isEmpty
        ? null
        : coverUrl.startsWith('//')
        ? 'https:$coverUrl'
        : coverUrl.startsWith('/')
        ? 'https://www.fanfiction.net$coverUrl'
        : coverUrl,
    wordCount: words,
    tags: normalizeFanficTags(labels),
    chapters: filled,
  );
}

/// Archive of Our Own (Okami, 2026-12-13 §216): guest
/// import by link plus fanfic search. AO3 has no public
/// API; public works read as guest HTML (one
/// `view_full_work` page carries every chapter), and the
/// works search is the site's own `work_search[query]`.
/// Locked (registered-users-only) works stay honest
/// errors — no AO3 session is asked for or stored.
const String ao3Source = 'ao3';

const String ao3SourceLabel = 'Archive of Our Own';

/// The AO3 work id in [input] (`/works/<id>` or
/// `/works/<id>/chapters/<chapter id>`), or null.
String? parseAo3WorkId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'archiveofourown.org' && host != 'www.archiveofourown.org') {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 2 &&
      segments[0] == 'works' &&
      RegExp(r'^\d+$').hasMatch(segments[1])) {
    return segments[1];
  }
  return null;
}

String ao3WorkUrl(String id) => 'https://archiveofourown.org/works/$id';

String ao3ChapterUrl(String id, String chapterId) =>
    'https://archiveofourown.org/works/$id/chapters/$chapterId';

/// AO3 rating label → (rating text, rating value). Mature
/// and Explicit are NSFW; Not Rated stays unknown (0) and
/// the import checkbox decides.
(String, int) ao3Rating(String label) => switch (label.trim().toLowerCase()) {
  'explicit' => ('Explicit', 2),
  'mature' => ('Mature', 2),
  'teen and up audiences' => ('Teen', 1),
  'general audiences' => ('Everyone', 0),
  _ => (label.trim(), 0),
};

String _ao3Clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Tag labels from one AO3 meta/blurb tag list (`ul.tags`
/// or a `dd.<kind>.tags`): every tag link's text, in order.
List<String> _ao3TagLabels(dom.Element? scope) => [
  if (scope != null)
    for (final dom.Element anchor in scope.querySelectorAll('a.tag'))
      _ao3Clean(anchor.text),
];

/// One AO3 work page (`view_full_work`) → fanfic story:
/// title/author/rating/warnings/fandom/relationship/
/// character/freeform/language tags, summary, words,
/// Complete/Incomplete from the chapter count, and every
/// chapter's text from `#chapters` in one read. The adult
/// interstitial (no chapter text served) yields chapters
/// as metadata + link, never invented text.
FanficStory ao3StoryFromHtml(String html, {required String id}) {
  final dom.Document document = html_parser.parse(html);
  String title = _ao3Clean(
    document.querySelector('h2.title.heading')?.text ?? '',
  );
  if (title.isEmpty) title = 'Archive of Our Own work';

  String author = '';
  String? authorUrl;
  final dom.Element? byline = document.querySelector('h3.byline.heading');
  final dom.Element? authorAnchor =
      byline?.querySelector('a[rel="author"]') ??
      byline?.querySelector('a[href^="/users/"]');
  if (authorAnchor != null) {
    author = _ao3Clean(authorAnchor.text);
    final String href = authorAnchor.attributes['href'] ?? '';
    if (href.isNotEmpty) {
      authorUrl = href.startsWith('http')
          ? href
          : 'https://archiveofourown.org$href';
    }
  } else if (byline != null) {
    author = _ao3Clean(byline.text);
  }

  final dom.Element? meta = document.querySelector('dl.work.meta.group');
  String metaText(String kind) =>
      _ao3Clean(meta?.querySelector('dd.$kind')?.text ?? '');
  final (String rating, int ratingValue) = ao3Rating(metaText('rating'));
  final List<String> labels = [
    ..._ao3TagLabels(meta?.querySelector('dd.warning')),
    ..._ao3TagLabels(meta?.querySelector('dd.category')),
    ..._ao3TagLabels(meta?.querySelector('dd.fandom')),
    ..._ao3TagLabels(meta?.querySelector('dd.relationship')),
    ..._ao3TagLabels(meta?.querySelector('dd.character')),
    ..._ao3TagLabels(meta?.querySelector('dd.freeform')),
    if (metaText('language').isNotEmpty) metaText('language'),
  ];

  final String synopsis = _ao3Clean(
    document.querySelector('div.summary.module blockquote')?.text ?? '',
  );

  int words = 0;
  String chaptersStat = '';
  final dom.Element? stats = meta?.querySelector('dl.stats');
  if (stats != null) {
    for (final dom.Element dt in stats.querySelectorAll('dt')) {
      final String dd = _ao3Clean(dt.nextElementSibling?.text ?? '');
      switch (_ao3Clean(dt.text).toLowerCase()) {
        case 'words:':
          words = int.tryParse(dd.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        case 'chapters:':
          chaptersStat = dd;
      }
    }
  }
  final RegExpMatch? count = RegExp(
    r'^(\d+)\s*/\s*(\d+|\?)$',
  ).firstMatch(chaptersStat);
  final bool complete =
      count != null &&
      count.group(2) != '?' &&
      count.group(1) == count.group(2);

  // Chapters (§295): AO3 serves the prose in `.userstuff`
  // under `#chapters`; multi-chapter works wrap each chapter
  // in `div.chapter`, one-shots may be a bare body there (or
  // one wrapper without a chapter link). Summary/notes also
  // use `.userstuff`, so never search outside the chapter
  // scope. The visually-hidden "Chapter Text" landmark is
  // chrome, not prose.
  List<JournalBlock> chapterBlocks(dom.Element? body) {
    if (body == null) return const [];
    for (final dom.Element landmark in body.querySelectorAll('.landmark')) {
      landmark.remove();
    }
    if (body.text.trim().isEmpty) return const [];
    return fanficBlocksFromHtml(
      body.outerHtml,
      baseUrl: 'https://archiveofourown.org',
    );
  }

  dom.Element? chapterBody(dom.Element scope) =>
      scope.querySelector('.userstuff.module') ??
      scope.querySelector('.userstuff');

  final List<FanficChapterMeta> chapters = [];
  final dom.Element? chaptersRoot =
      document.querySelector('#chapters') ??
      document.querySelector('#workskin .chapter')?.parent;
  if (chaptersRoot != null) {
    final List<dom.Element> wrappers = chaptersRoot.querySelectorAll(
      'div.chapter',
    );
    if (wrappers.isEmpty) {
      final List<JournalBlock> blocks = chapterBlocks(
        chapterBody(chaptersRoot),
      );
      if (blocks.isNotEmpty) {
        chapters.add(
          FanficChapterMeta(
            externalId: id,
            title: title,
            words: _wordCountOfBlocks(blocks),
            link: ao3WorkUrl(id),
            blocks: blocks,
          ),
        );
      }
    } else {
      for (int i = 0; i < wrappers.length; i++) {
        final dom.Element wrapper = wrappers[i];
        final dom.Element? titleAnchor = wrapper.querySelector(
          'h3.title a[href*="/chapters/"]',
        );
        final String href = titleAnchor?.attributes['href'] ?? '';
        final String chapterId =
            RegExp(r'/chapters/(\d+)').firstMatch(href)?.group(1) ?? '${i + 1}';
        // The subtitle lives outside the anchor:
        // `<a>Chapter 2</a>: The Title`.
        String chapterTitle = _ao3Clean(
          wrapper.querySelector('h3.title')?.text ?? titleAnchor?.text ?? '',
        );
        chapterTitle = chapterTitle
            .replaceAll(RegExp(r'^Chapter\s+\d+\s*:\s*'), '')
            .trim();
        if (chapterTitle.isEmpty ||
            RegExp(r'^Chapter\s+\d+$').hasMatch(chapterTitle)) {
          chapterTitle = wrappers.length == 1 ? title : 'Chapter ${i + 1}';
        }
        final List<JournalBlock> blocks = chapterBlocks(chapterBody(wrapper));
        chapters.add(
          FanficChapterMeta(
            externalId: wrappers.length == 1 && titleAnchor == null
                ? id
                : '$id#$chapterId',
            title: chapterTitle,
            words: _wordCountOfBlocks(blocks),
            link: titleAnchor == null
                ? ao3WorkUrl(id)
                : ao3ChapterUrl(id, chapterId),
            blocks: blocks,
          ),
        );
      }
    }
  }
  if (chapters.isEmpty) {
    chapters.add(
      FanficChapterMeta(externalId: id, title: title, link: ao3WorkUrl(id)),
    );
  }

  return FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: authorUrl,
    source: ao3Source,
    sourceUrl: ao3WorkUrl(id),
    rating: rating,
    ratingValue: ratingValue,
    status: complete ? 'Complete' : 'Incomplete',
    synopsis: cleanImportedDescription(synopsis),
    description: cleanImportedDescription(synopsis),
    wordCount: words,
    tags: normalizeFanficTags(labels),
    chapters: chapters,
    contentNote: chapters.any((chapter) => chapter.hasText)
        ? null
        : 'Archive of Our Own did not serve chapter text '
              '(adult interstitial or locked work); chapters '
              'import as metadata + link. Update retries.',
  );
}

/// §295: AO3's adult interstitial is a metadata page with
/// no chapter prose. `view_adult=true` in the URL alone was
/// not enough on Okami's phone — the work imported as
/// metadata only — so guest reads also send AO3's own
/// `view_adult` cookie (no account/session cookie), and a
/// metadata-only answer retries the download HTML and the
/// WebView reader instead of being accepted as the work.
const Map<String, String> ao3GuestHeaders = {
  'Accept': 'text/html,application/xhtml+xml',
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
  'Cookie': 'view_adult=true',
};

bool ao3HtmlHasChapterText(String html, {required String id}) =>
    ao3StoryFromHtml(html, id: id).hasChapterText;

/// The work's own HTML download link from an AO3 page
/// (`/downloads/<id>/<title>.html?...`), absolute, or null.
/// Only archiveofourown.org links are followed.
String? ao3DownloadHtmlUrl(String html) {
  final dom.Document document = html_parser.parse(html);
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final Uri? uri = Uri.tryParse(
      href.startsWith('http') ? href : 'https://archiveofourown.org$href',
    );
    if (uri == null) continue;
    final String host = uri.host.toLowerCase();
    if (host != 'archiveofourown.org' &&
        host != 'www.archiveofourown.org' &&
        host != 'download.archiveofourown.org') {
      continue;
    }
    if (uri.path.contains('/downloads/') &&
        uri.path.toLowerCase().endsWith('.html')) {
      return uri.toString();
    }
  }
  return null;
}

/// True when [html] is an AO3 works-search page (results or
/// an honest zero), never a challenge/shell page.
bool ao3SearchPageLooksValid(String html) =>
    html.contains('work blurb') ||
    RegExp(r'\d[\d,]*\s+Works?\s+(?:in|found)').hasMatch(html) ||
    html.contains('No works found');

/// AO3 works-search blurbs → fanfic search results.
/// Rating/warnings/fandom/relationship/character/freeform
/// tags ride along, so the hard prohibited filter (§85)
/// sees the Underage warning before anything paints.
List<FanficSearchResult> ao3SearchResultsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final List<FanficSearchResult> results = [];
  for (final dom.Element blurb in document.querySelectorAll('li.work.blurb')) {
    final String blurbId = blurb.id;
    final String? id = RegExp(r'^work_(\d+)$').firstMatch(blurbId)?.group(1);
    if (id == null) continue;
    final dom.Element? heading = blurb.querySelector('h4.heading');
    final dom.Element? titleAnchor = heading?.querySelector(
      'a[href^="/works/"]',
    );
    final String title = _ao3Clean(titleAnchor?.text ?? '');
    if (title.isEmpty) continue;
    final dom.Element? authorAnchor = heading?.querySelector('a[rel="author"]');
    final String ratingLabel =
        blurb.querySelector('span.rating')?.attributes['title'] ?? '';
    final (String rating, int ratingValue) = ao3Rating(ratingLabel);
    final List<String> labels = [
      if (ratingLabel.isNotEmpty) ratingLabel,
      ..._ao3TagLabels(blurb.querySelector('ul.tags')),
    ];
    int words = 0;
    String chaptersStat = '';
    final dom.Element? stats = blurb.querySelector('dl.stats');
    if (stats != null) {
      words =
          int.tryParse(
            _ao3Clean(
              stats.querySelector('dd.words')?.text ?? '',
            ).replaceAll(RegExp(r'[^0-9]'), ''),
          ) ??
          0;
      chaptersStat = _ao3Clean(stats.querySelector('dd.chapters')?.text ?? '');
    }
    final RegExpMatch? count = RegExp(
      r'^(\d+)\s*/\s*(\d+|\?)$',
    ).firstMatch(chaptersStat);
    results.add(
      FanficSearchResult(
        source: ao3Source,
        externalId: id,
        url: ao3WorkUrl(id),
        title: title,
        author: _ao3Clean(authorAnchor?.text ?? ''),
        rating: rating,
        nsfw: ratingValue >= 2,
        wordCount: words,
        status:
            count != null &&
                count.group(2) != '?' &&
                count.group(1) == count.group(2)
            ? 'Complete'
            : 'Incomplete',
        synopsis: _ao3Clean(
          blurb.querySelector('blockquote.summary')?.text ?? '',
        ),
        tags: normalizeFanficTags(labels),
      ),
    );
  }
  return results;
}

/// Whether an AO3 search page links a next page.
bool ao3SearchHasNextPage(String html) =>
    html_parser.parse(html).querySelector('ol.pagination li.next a') != null;

/// The Pixiv novel id in [input] (`/novel/show.php?id=<id>`
/// or `/novel/<id>`), or null.
String? parsePixivNovelId(String input) {
  final PixivLink? link = parsePixivLink(input.trim());
  return link != null && link.kind == 'novel' ? '${link.id}' : null;
}

/// Pixiv novel detail JSON (`/ajax/novel/<id>`) → fanfic
/// story. The body splits on `[newpage]` into chapters (a
/// series novel is one chapter of its series, titled with
/// the series order when served); markup becomes plain
/// Journal blocks, never raw HTML.
FanficStory pixivNovelFanficStory(Map<String, dynamic> json) {
  final Map<String, dynamic> body = json['body'] is Map
      ? (json['body'] as Map).map((k, v) => MapEntry(k.toString(), v))
      : const {};
  final String id = '${body['id'] ?? ''}';
  final String title = body['title']?.toString().trim() ?? '';
  final String author = body['userName']?.toString().trim() ?? '';
  final int userId = int.tryParse('${body['userId'] ?? ''}') ?? 0;
  final int xRestrict = int.tryParse('${body['xRestrict'] ?? ''}') ?? 0;
  final Map<String, dynamic> series = body['seriesNavData'] is Map
      ? (body['seriesNavData'] as Map).map((k, v) => MapEntry(k.toString(), v))
      : const {};
  final String seriesTitle = series['title']?.toString().trim() ?? '';
  final int seriesOrder = int.tryParse('${series['order'] ?? ''}') ?? 0;
  final List<String> pages = pixivNovelPages(body['content']?.toString() ?? '');
  final int words =
      int.tryParse('${body['wordCount'] ?? ''}') ??
      int.tryParse('${body['textCount'] ?? ''}') ??
      0;
  final Object? tagsRaw = body['tags'];
  final List<Object?> tagNames = [
    if (tagsRaw is Map && tagsRaw['tags'] is List)
      for (final Object? entry in tagsRaw['tags'] as List)
        if (entry is Map) entry['tag'],
  ];
  return FanficStory(
    externalId: id,
    title: title.isEmpty ? 'Pixiv novel' : title,
    author: author,
    authorUrl: userId > 0 ? pixivUserUrl(userId) : null,
    source: pixivSource,
    sourceUrl: pixivNovelUrl(int.tryParse(id) ?? 0),
    rating: xRestrict > 0 ? 'Adult' : 'Everyone',
    ratingValue: xRestrict > 0 ? 2 : 0,
    status: seriesTitle.isEmpty ? 'Complete' : 'Incomplete',
    synopsis: cleanImportedDescription(
      pixivNovelPlainText(body['description']?.toString() ?? ''),
    ),
    description: cleanImportedDescription(
      pixivNovelPlainText(body['description']?.toString() ?? ''),
    ),
    coverUrl: body['coverUrl']?.toString(),
    wordCount: words,
    tags: normalizeFanficTags(tagNames),
    chapters: [
      for (int i = 0; i < pages.length; i++)
        FanficChapterMeta(
          externalId: pages.length == 1 ? id : '$id#${i + 1}',
          title: pages.length == 1
              ? (seriesTitle.isEmpty
                    ? (title.isEmpty ? 'Chapter' : title)
                    : seriesOrder > 0
                    ? '$seriesTitle #$seriesOrder'
                    : seriesTitle)
              : 'Page ${i + 1}',
          words: pages.length == 1 ? words : 0,
          link: pixivNovelUrl(int.tryParse(id) ?? 0),
          blocks: fanficBlocksFromText(pages[i]),
        ),
    ],
    contentNote: pages.isEmpty
        ? 'Pixiv did not serve readable novel text; '
              'it imports as metadata + link.'
        : null,
  );
}

/// §1282 Inkbunny submission id in [input] (`/s/<id>`), or null.
String? parseInkbunnyWritingId(String input) {
  final InkbunnyLink? link = parseInkbunnyLink(input.trim());
  return link != null && link.kind == 'post' && link.postId != null
      ? '${link.postId}'
      : null;
}

/// §1282 Pixiv novel search item → Fiction result. Tags ride
/// complete so the hard block sees them before painting.
FanficSearchResult? pixivNovelSearchResult(Object? value) {
  final Post? post = pixivNovelFromListItem(value);
  if (post == null) return null;
  final int? novelId = pixivDecodeNovelPostId(post.id);
  if (novelId == null) return null;
  final List<String> tags = [
    for (final List<String> group in post.tags.values) ...group,
  ];
  return FanficSearchResult(
    source: pixivSource,
    externalId: '$novelId',
    url: pixivNovelUrl(novelId),
    title: post.description.split('\n').first.trim().isEmpty
        ? 'Pixiv novel'
        : post.description.split('\n').first.trim(),
    author: post.uploaderName ?? '',
    coverUrl: post.preview ?? post.sample,
    rating: post.rating == Rating.e ? 'Adult' : 'Everyone',
    nsfw: post.rating == Rating.e,
    synopsis: post.description,
    tags: normalizeFanficTags(tags),
  );
}

/// §1282 Inkbunny Writing post → Fiction result / story.
/// Only type-12 writing (ext txt from the API mapping) enters;
/// other submission kinds never pose as stories.
FanficSearchResult? inkbunnyWritingSearchResult(Post post) {
  if (post.ext != 'txt') return null;
  final List<String> tags = [
    for (final List<String> group in post.tags.values) ...group,
  ];
  final String firstLine = post.description.split('\n').first.trim();
  return FanficSearchResult(
    source: inkbunnySource,
    externalId: '${post.id}',
    url: inkbunnyPostUrl(post.id),
    title: firstLine.isEmpty ? 'Inkbunny writing' : firstLine,
    author: post.uploaderName ?? '',
    coverUrl: post.preview ?? post.sample,
    rating: post.rating == Rating.e ? 'Adult' : 'Everyone',
    nsfw: post.rating == Rating.e,
    synopsis: post.description,
    tags: normalizeFanficTags(tags),
  );
}

FanficStory inkbunnyWritingStory(Post post) {
  final FanficSearchResult result = inkbunnyWritingSearchResult(post)!;
  // Description body is title + description + writing text
  // (§209 mapping); blocks keep the whole readable body.
  final List<JournalBlock> blocks = fanficBlocksFromText(post.description);
  return FanficStory(
    externalId: result.externalId,
    title: result.title,
    author: result.author,
    source: inkbunnySource,
    sourceUrl: result.url,
    rating: result.rating,
    ratingValue: result.nsfw ? 2 : 0,
    synopsis: result.synopsis,
    description: result.synopsis,
    coverUrl: result.coverUrl,
    tags: result.tags,
    chapters: [
      FanficChapterMeta(
        externalId: result.externalId,
        title: result.title,
        link: result.url,
        blocks: blocks,
      ),
    ],
    contentNote: blocks.isEmpty
        ? 'Inkbunny did not serve readable writing text; '
              'it imports as metadata + link.'
        : null,
  );
}

/// §1283 Weasyl submission id in [input], or null.
String? parseWeasylWritingId(String input) {
  final WeasylLink? link = parseWeasylLink(input.trim());
  return link != null && link.kind == 'post' && link.postId != null
      ? '${link.postId}'
      : null;
}

/// §1283 Weasyl literary post → Fiction result / story.
/// Only literary writing (ext txt from the API mapping)
/// enters; visual/multimedia never pose as stories.
FanficSearchResult? weasylWritingSearchResult(Post post) {
  if (post.ext != 'txt') return null;
  final List<String> tags = [
    for (final List<String> group in post.tags.values) ...group,
  ];
  final String firstLine = post.description.split('\n').first.trim();
  return FanficSearchResult(
    source: weasylSource,
    externalId: '${post.id}',
    url: weasylPostUrl(post.id),
    title: firstLine.isEmpty ? 'Weasyl writing' : firstLine,
    author: post.uploaderName ?? '',
    coverUrl: post.preview ?? post.sample,
    rating: post.rating == Rating.e
        ? 'Adult'
        : post.rating == Rating.q
        ? 'Mature'
        : 'Everyone',
    nsfw: post.rating != Rating.s,
    synopsis: post.description,
    tags: normalizeFanficTags(tags),
  );
}

FanficStory weasylWritingStory(Post post, {String? documentText}) {
  final FanficSearchResult result = weasylWritingSearchResult(post)!;
  final String body = (documentText ?? '').trim().isNotEmpty
      ? documentText!.trim()
      : post.description.split('\n').skip(1).join('\n').trim();
  final List<JournalBlock> blocks = fanficBlocksFromText(body);
  return FanficStory(
    externalId: result.externalId,
    title: result.title,
    author: result.author,
    authorUrl: result.author.isEmpty ? null : weasylUserUrl(result.author),
    source: weasylSource,
    sourceUrl: result.url,
    rating: result.rating,
    ratingValue: post.rating == Rating.e
        ? 2
        : post.rating == Rating.q
        ? 1
        : 0,
    synopsis: result.synopsis,
    description: result.synopsis,
    coverUrl: result.coverUrl,
    tags: result.tags,
    chapters: [
      FanficChapterMeta(
        externalId: result.externalId,
        title: result.title,
        link: result.url,
        blocks: blocks,
      ),
    ],
    contentNote: blocks.isEmpty
        ? 'Weasyl did not serve readable writing text; '
              'it imports as metadata + link.'
        : null,
  );
}

/// True when [input] is a fanfic link/ID the importer accepts.
bool isFanficImportInput(String input) =>
    parseFimfictionStoryId(input) != null ||
    parseDeviantArtDeviationUrl(input) != null ||
    parseSoFurrySubmissionId(input) != null ||
    parseFurAffinitySubmissionId(input) != null ||
    parseWildDreamArticleId(input) != null ||
    parseWattpadStoryId(input) != null ||
    parseFanFictionNetStoryId(input) != null ||
    parseAo3WorkId(input) != null ||
    parseMlpFictionsStoryUrl(input) != null ||
    parseFurrySearchEngineStoryId(input) != null ||
    parseFListThreadId(input) != null ||
    parsePixivNovelId(input) != null ||
    parseInkbunnyWritingId(input) != null ||
    parseWeasylWritingId(input) != null;

/// The stored identity of a Gallery writing import: the
/// [source] + [externalId] pair [importFanfic] dedupes by,
/// plus the canonical [sourceUrl] stored with the story.
typedef GalleryWritingImportIdentity = ({
  String source,
  String externalId,
  String sourceUrl,
});

/// The import identity for a Gallery writing [input] URL
/// (DeviantArt literature/journal, SoFurry Writing or
/// FurAffinity story/poetry), or null when the URL is not
/// one of those writings. Pure parsing — no network — so
/// Gallery can tell whether this exact writing is already
/// imported before offering to open it.
GalleryWritingImportIdentity? galleryWritingImportIdentityForUrl(String input) {
  final String? deviantArtUrl = parseDeviantArtDeviationUrl(input);
  if (deviantArtUrl != null) {
    final int? deviationId = parseDeviantArtLink(deviantArtUrl)?.deviationId;
    return (
      source: deviantArtSource,
      externalId: deviationId?.toString() ?? deviantArtUrl,
      sourceUrl: deviantArtUrl,
    );
  }
  final String? soFurryId =
      parseSoFurrySubmissionId(input) ?? parseFurrySearchEngineStoryId(input);
  if (soFurryId != null) {
    return (
      source: soFurrySource,
      externalId: soFurryId,
      sourceUrl: soFurryPostUrl(soFurryId),
    );
  }
  final String? pixivNovelId = parsePixivNovelId(input);
  if (pixivNovelId != null) {
    return (
      source: pixivSource,
      externalId: pixivNovelId,
      sourceUrl: pixivNovelUrl(int.parse(pixivNovelId)),
    );
  }
  final String? inkbunnyId = parseInkbunnyWritingId(input);
  if (inkbunnyId != null) {
    return (
      source: inkbunnySource,
      externalId: inkbunnyId,
      sourceUrl: inkbunnyPostUrl(int.parse(inkbunnyId)),
    );
  }
  final String? weasylId = parseWeasylWritingId(input);
  if (weasylId != null) {
    return (
      source: weasylSource,
      externalId: weasylId,
      sourceUrl: weasylPostUrl(int.parse(weasylId)),
    );
  }
  final String? furAffinityId = parseFurAffinitySubmissionId(input);
  if (furAffinityId != null) {
    return (
      source: furAffinitySource,
      externalId: furAffinityId,
      sourceUrl: 'https://www.furaffinity.net/view/$furAffinityId/',
    );
  }
  final String? wildDreamId = parseWildDreamArticleId(input);
  if (wildDreamId != null) {
    return (
      source: wildDreamSource,
      externalId: wildDreamId,
      sourceUrl: 'https://www.wilddream.net/journal/view/$wildDreamId',
    );
  }
  return null;
}

/// §357: Gallery sources whose writing Stories can import
/// exactly (the same sources the story importer reads by link)
/// and that hold real favourites: DeviantArt literature/
/// journals, SoFurry Writing, FurAffinity story/poetry,
/// Pixiv novels and WildDream articles. Writing sources
/// without an exact Stories importer (Itaku…) are never
/// offered here — no fake import. §1282 Inkbunny Writing
/// and §1283 Weasyl literary joined with exact importers.
bool isWritingGalleryImportHost(String host) =>
    isDeviantArtHost(host) ||
    isSoFurryHost(host) ||
    isFurAffinityHost(host) ||
    isPixivHost(host) ||
    isInkbunnyHost(host) ||
    isWeasylHost(host) ||
    isWildDreamHost(host);

/// §357: one writing post offered for Stories import from
/// Favourites or Bookmarks: the exact source URL imports
/// through the normal preview flow.
class WritingGalleryCandidate {
  const WritingGalleryCandidate({
    required this.host,
    required this.url,
    required this.title,
    required this.author,
    required this.sourceLabel,
    this.coverUrl,
    this.nsfw = false,
  });

  final String host;
  final String url;
  final String title;
  final String author;
  final String sourceLabel;
  final String? coverUrl;
  final bool nsfw;

  String get key => url;
}

/// §357: the exact importable writing URL of a Gallery
/// [post] from [host], or null when the post is not a
/// writing this source imports exactly. A favourited image
/// on a writing source never qualifies: the post itself
/// must be reading content and carry its canonical link.
String? writingGalleryImportUrlForPost(String host, Post post) {
  if (!isWritingGalleryImportHost(host)) return null;
  if (post.contentType != GalleryContentType.reading) return null;
  for (final String source in post.sources) {
    final GalleryWritingImportIdentity? identity =
        galleryWritingImportIdentityForUrl(source);
    if (identity != null) return identity.sourceUrl;
  }
  return null;
}

WritingGalleryCandidate? _writingCandidate({
  required String host,
  required Post post,
  required String? url,
  required bool nsfwHidden,
}) {
  if (url == null) return null;
  if (postIsProhibited(host: host, post: post)) return null;
  final bool nsfw = post.rating != Rating.s;
  if (nsfwHidden && nsfw) return null;
  final String title = post.description
      .split('\n')
      .map((line) => line.trim())
      .firstWhere((line) => line.isNotEmpty, orElse: () => '');
  final List<String>? artists = post.tags['artist'];
  final String author = (artists != null && artists.isNotEmpty)
      ? artists.first
      : (post.uploaderName?.trim() ?? '');
  final GalleryWritingImportIdentity? identity =
      galleryWritingImportIdentityForUrl(url);
  return WritingGalleryCandidate(
    host: host,
    url: url,
    title: title.isEmpty ? 'Writing #${post.id}' : title,
    author: author,
    sourceLabel: fanficSourceLabel(identity?.source),
    coverUrl: post.preview ?? post.sample,
    nsfw: nsfw,
  );
}

/// §357: writing candidates from synced Favourites posts
/// (host + post pairs), deduped by exact URL, prohibited
/// dropped always and NSFW dropped while hidden.
List<WritingGalleryCandidate> writingCandidatesFromFavourites(
  Iterable<({String host, Post post})> items, {
  bool nsfwHidden = false,
}) {
  final Map<String, WritingGalleryCandidate> byUrl = {};
  for (final ({String host, Post post}) item in items) {
    final WritingGalleryCandidate? candidate = _writingCandidate(
      host: item.host,
      post: item.post,
      url: writingGalleryImportUrlForPost(item.host, item.post),
      nsfwHidden: nsfwHidden,
    );
    if (candidate != null) byUrl.putIfAbsent(candidate.key, () => candidate);
  }
  return byUrl.values.toList();
}

/// §357: writing candidates from local Bookmarks (§323).
/// Only bookmarks on writing-import hosts whose saved post
/// is reading content with an exact link; the bookmark URL
/// itself wins when it is the exact writing link.
List<WritingGalleryCandidate> writingCandidatesFromBookmarks(
  Iterable<LocalPostBookmark> records, {
  bool nsfwHidden = false,
}) {
  final Map<String, WritingGalleryCandidate> byUrl = {};
  for (final LocalPostBookmark record in records) {
    if (!isWritingGalleryImportHost(record.host)) continue;
    if (record.post.contentType != GalleryContentType.reading) continue;
    final GalleryWritingImportIdentity? own =
        galleryWritingImportIdentityForUrl(record.url);
    final WritingGalleryCandidate? candidate = _writingCandidate(
      host: record.host,
      post: record.post,
      url:
          own?.sourceUrl ??
          writingGalleryImportUrlForPost(record.host, record.post),
      nsfwHidden: nsfwHidden,
    );
    if (candidate != null) byUrl.putIfAbsent(candidate.key, () => candidate);
  }
  return byUrl.values.toList();
}

const List<String> _mlpCategories = [
  'Romance',
  'Guerre / Violence',
  'Triste',
  'Sombre',
  'Comédie',
  'Inclassable / WTF',
  'Crossover',
  'Aventure',
  'Slice Of Life',
  'Univers Alternatif',
  'Humain',
  'Anthro',
  'NSFW',
  'Traduction',
  'Normal',
  'One-shot',
  'Polar',
  'Poésie / Conte',
  'Challenge',
];

int _frenchNumber(String text) =>
    int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

/// MLP Fictions story page HTML → metadata story. Chapters
/// import as metadata placeholders; the Download EPUB
/// button in the chapter selector imports their text.
FanficStory mlpFictionsStoryFromHtml(String html, {required String url}) {
  final dom.Document document = html_parser.parse(html);
  final String id = Uri.parse(url).pathSegments[1];
  String title = document.querySelector('h1')?.text.trim() ?? '';
  if (title.isEmpty) {
    title = (document.querySelector('title')?.text ?? '')
        .split('-')
        .first
        .trim();
  }
  String author = '';
  String? authorUrl;
  String? coverUrl;
  String? epubUrl;
  final List<FanficChapterMeta> chapters = [];
  final Set<String> chapterIds = {};
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final String absolute = Uri.parse(url).resolve(href).toString();
    if (author.isEmpty && href.contains('/user/')) {
      author = anchor.text.trim();
      authorUrl = absolute;
    }
    if (href.toLowerCase().endsWith('.epub')) epubUrl = absolute;
    final RegExpMatch? chapterMatch = RegExp(
      r'/chapter/(\d+)\.html',
    ).firstMatch(href);
    if (chapterMatch != null && chapterIds.add(chapterMatch.group(1)!)) {
      String chapterTitle = anchor.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      final int words = _frenchNumber(
        RegExp(r'([\d\s]+)\s*mots').firstMatch(chapterTitle)?.group(1) ?? '',
      );
      chapterTitle = chapterTitle
          .replaceAll(
            RegExp(r'^[\d\s]+mots\s*·?\s*[\d\s]*lectures?\s*—?\s*'),
            '',
          )
          .replaceAll(RegExp(r'\s*·\s*\d{1,2}\s+\w+\s+\d{4}.*$'), '')
          .trim();
      chapters.add(
        FanficChapterMeta(
          externalId: chapterMatch.group(1)!,
          title: chapterTitle.isEmpty
              ? 'Chapter ${chapters.length + 1}'
              : chapterTitle,
          words: words,
          link: absolute,
        ),
      );
    }
  }
  for (final dom.Element img in document.querySelectorAll('img[src]')) {
    final String src = img.attributes['src'] ?? '';
    if (src.contains('/img/stories/covers/')) {
      coverUrl = Uri.parse(url).resolve(src).toString();
      break;
    }
  }
  final String bodyText = document.body?.text ?? '';
  final List<String> tags = normalizeFanficTags([
    for (final String category in _mlpCategories)
      if (bodyText.contains(category)) category,
  ]);
  String synopsis =
      document
          .querySelector('meta[name="description"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  if (synopsis.isEmpty) {
    for (final dom.Element paragraph in document.querySelectorAll('p')) {
      final String text = paragraph.text.trim();
      if (text.length > 80) {
        synopsis = text;
        break;
      }
    }
  }
  final int wordCount = _frenchNumber(
    RegExp(r'possède\s+([\d\s]+)\s+mots').firstMatch(bodyText)?.group(1) ??
        RegExp(r'([\d\s]+)\s+mots').firstMatch(bodyText)?.group(1) ??
        '',
  );
  return FanficStory(
    externalId: id,
    title: title.isEmpty ? 'MLP Fictions story $id' : title,
    author: author,
    authorUrl: authorUrl,
    source: mlpFictionsSource,
    sourceUrl: url,
    rating: tags.contains('nsfw') ? 'NSFW' : '',
    status: bodyText.contains('toujours en cours') ? 'Incomplete' : 'Complete',
    synopsis: cleanImportedDescription(synopsis),
    description: cleanImportedDescription(synopsis),
    coverUrl: coverUrl,
    wordCount: wordCount,
    tags: tags,
    chapters: chapters.isEmpty
        ? [
            FanficChapterMeta(
              externalId: id,
              title: title.isEmpty ? 'Chapter 1' : title,
              link: url,
            ),
          ]
        : chapters,
    contentNote:
        'MLP Fictions imports metadata first. Use Download '
        'EPUB in the chapter selector to import the chapter '
        'text${epubUrl == null ? '' : ' from the EPUB the site offers'}.',
  );
}

/// Furry Search Engine story page HTML → archive fallback
/// story (one chapter), for submissions no longer on
/// SoFurry. Keeps [soFurrySource] so it never duplicates a
/// SoFurry import of the same submission.
FanficStory furrySearchEngineStoryFromHtml(
  String html, {
  required String id,
  required String url,
}) {
  final dom.Document document = html_parser.parse(html);
  String title = document.querySelector('h1')?.text.trim() ?? '';
  title = title.replaceAll(RegExp(r'\s+by\s+.+$'), '').trim();
  if (title.isEmpty) {
    title = (document.querySelector('title')?.text ?? '')
        .split(' by ')
        .first
        .trim();
  }
  final String bodyText = document.body?.text ?? '';
  final String author =
      RegExp(
        r'Story by\s+(.+?)\s+(?:on SoFurry|\(no longer)',
      ).firstMatch(bodyText)?.group(1)?.trim() ??
      '';
  final List<JournalBlock> blocks = fanficBlocksFromHtml(
    html,
    baseUrl: 'https://fse.anthro.fr',
  );
  return FanficStory(
    externalId: id,
    title: title.isEmpty ? 'Furry Search Engine story $id' : title,
    author: author,
    source: soFurrySource,
    sourceUrl: url,
    rating: 'Adult',
    ratingValue: 20,
    synopsis:
        document
            .querySelector('meta[name="description"]')
            ?.attributes['content']
            ?.trim() ??
        '',
    wordCount: _wordCountOfBlocks(blocks),
    tags: const ['furry_search_engine'],
    chapters: [
      FanficChapterMeta(
        externalId: id,
        title: title.isEmpty ? 'Chapter 1' : title,
        words: _wordCountOfBlocks(blocks),
        link: url,
        blocks: blocks,
      ),
    ],
    contentNote:
        'Imported from the Furry Search Engine archive '
        '(no longer available on SoFurry with the saved '
        'session). Marked Adult conservatively because FSE '
        'does not expose a reliable per-story rating here.',
  );
}

/// FSE search/list HTML → results (anchors to stories).
List<FanficSearchResult> furrySearchEngineResultsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final Map<String, FanficSearchResult> byId = {};
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final String? id = parseFurrySearchEngineStoryId(
      Uri.parse('https://fse.anthro.fr').resolve(href).toString(),
    );
    if (id == null) continue;
    final String title = anchor.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (title.isEmpty || title.length > 180) continue;
    final FanficSearchResult? existing = byId[id];
    if (existing != null && existing.title.length >= title.length) continue;
    byId[id] = FanficSearchResult(
      source: furrySearchEngineSource,
      externalId: id,
      url: 'https://fse.anthro.fr/stories/$id',
      title: title,
      nsfw: true,
      rating: 'Adult',
    );
  }
  return byId.values.toList();
}

/// True when [url] is a Fimfiction story URL.
bool isFanficUrl(String url) => parseFimfictionStoryId(url) != null;

/// Strips BBCode to plain text (Fimfiction descriptions).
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

String _htmlToPlainText(String? html) => cleanImportedDescription(html);

/// Tags/categories/characters from a Fimfiction story page.
/// The API v1 payload carries none, so the public HTML is the
/// source: tag anchors and the story-tags box.
List<String> fimfictionTagsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final List<String> labels = [];
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final bool tagLink =
        href.contains('/tag/') ||
        href.contains('tags=') ||
        href.contains('/stories?') && href.contains('tag');
    if (!tagLink) continue;
    final String label = anchor.text.trim();
    if (label.isNotEmpty && label.length <= 60) labels.add(label);
  }
  for (final dom.Element box in document.querySelectorAll(
    '.story-tags, .story-card__tags, .tags, .categories, .characters',
  )) {
    for (final dom.Element item in box.querySelectorAll('a, li')) {
      final String label = item.text.trim();
      if (label.isNotEmpty && label.length <= 60) labels.add(label);
    }
  }
  return normalizeFanficTags(labels);
}

/// Chapter blocks from a Fimfiction chapter/download page:
/// the chapter body when present, else the cleaned document
/// body. Returns empty for challenge/login pages.
List<JournalBlock> fimfictionChapterBlocksFromHtml(String html) {
  if (html.trim().isEmpty || htmlIsBotChallenge(html)) return const [];
  final dom.Document document = html_parser.parse(html);
  for (final String selector in const [
    '.chapter-body',
    '#chapter-body',
    '.chapter_content',
    '.chapter-content',
    '.story-chapter-body',
    'article',
  ]) {
    final dom.Element? element = document.querySelector(selector);
    if (element != null && element.text.trim().length >= 40) {
      return fanficBlocksFromHtml(
        element.outerHtml,
        baseUrl: 'https://www.fimfiction.net',
      );
    }
  }
  final dom.Element? body = document.body;
  if (body == null) return const [];
  for (final dom.Element chrome in body.querySelectorAll(
    'script, style, nav, header, footer, form, .navbar, .footer, .sidebar',
  )) {
    chrome.remove();
  }
  if (body.text.trim().length < 40) return const [];
  return fanficBlocksFromHtml(
    body.outerHtml,
    baseUrl: 'https://www.fimfiction.net',
  );
}

/// Parses one Fimfiction API v1 story payload. Throws on the
/// `{"error": …}` body (HTTP 200!) and missing story objects.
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
  final List<String> tags = _mergeTags([
    _tagsFromPayload(story['tags']),
    _tagsFromPayload(story['categories']),
    _tagsFromPayload(story['characters']),
    _tagsFromPayload(story['genres']),
  ]);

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
    synopsis: cleanImportedDescription(
      shortDescription.isNotEmpty ? shortDescription : description,
    ),
    description: description,
    coverUrl: cover.isEmpty ? null : cover,
    wordCount: asInt(story['words']),
    tags: tags,
    chapters: chapters,
  );
}

/// DeviantArt fanfic metadata from oEmbed (guest): title,
/// author, thumbnail, safety and tags. Chapter text is added
/// by [FanficClient] through the official API when the saved
/// Gallery session exists.
FanficStory deviantArtFanficFromOEmbed(
  Map<String, dynamic> json, {
  required String url,
}) {
  final String title = wellFormedUtf16(json['title']?.toString() ?? 'Untitled');
  final String author = wellFormedUtf16(json['author_name']?.toString() ?? '');
  final String? thumbnail = json['thumbnail_url']?.toString();
  final DeviantArtLink? parsed = parseDeviantArtLink(url);
  final String id = parsed?.deviationId?.toString() ?? url.split('-').last;
  final String rating = json['safety']?.toString() ?? '';
  return FanficStory(
    externalId: id,
    title: title,
    author: author,
    authorUrl: json['author_url']?.toString(),
    source: deviantArtSource,
    sourceUrl: url,
    rating: rating,
    synopsis: wellFormedUtf16(
      _htmlToPlainText(json['description']?.toString()),
    ),
    coverUrl: (thumbnail == null || thumbnail.isEmpty) ? null : thumbnail,
    tags: _tagsFromPayload(json['tags']),
    chapters: [FanficChapterMeta(externalId: id, title: title, link: url)],
  );
}

/// Literature/journal body blocks from the DeviantArt page
/// HTML itself (guest or website-session WebView document).
/// The official API is tried first; this is the served-HTML
/// fallback so a chapter does not import metadata-only when
/// the page carries its text (phone evidence 2026-12-09).
/// Only long body candidates count — description/synopsis
/// metadata is never promoted to chapter text.
List<JournalBlock> deviantArtLiteratureBlocksFromHtml(String html) {
  if (html.trim().isEmpty) return const [];
  final dom.Document document = html_parser.parse(html);
  String best = '';
  void consider(Object? candidate) {
    final String text = switch (candidate) {
      String value => value.trim(),
      Map() || List() => jsonEncode(candidate),
      _ => '',
    };
    if (text.length < 200) return;
    final String plain = deviantArtFlattenEditorText(text);
    if (plain.length < 200) return;
    final String lower = plain.toLowerCase();
    if (lower.contains('join deviantart to continue') ||
        lower.contains('log in to view') ||
        lower.contains('mature content') && plain.length < 400) {
      return;
    }
    if (plain.length > deviantArtFlattenEditorText(best).length) {
      best = text;
    }
  }

  for (final String selector in const [
    '[data-testid="deviation-content"]',
    '[data-testid="literature-content"]',
    '.legacy-journal',
    '.journal-content',
    '.literature-content',
    '.text-content',
    'article .body',
    '[class*="Journal"] [class*="body"]',
    '[class*="literature"] [class*="body"]',
  ]) {
    for (final dom.Element element in document.querySelectorAll(selector)) {
      consider(element.innerHtml);
    }
  }

  // Embedded app state: __INITIAL_STATE__ carries the body
  // at @@entities.deviation.<id>.textContent.html.markup
  // (HAR 2026-12-10, Something-Marshmallow). The state is a
  // JS-string JSON.parse payload after the i18n bundle, so
  // every payload is decoded; comment and description text
  // in the same state must never stand in for the body.
  void collect(Object? value, int depth, List<String> path) {
    if (depth > 16) return;
    if (value is Map) {
      for (final MapEntry<dynamic, dynamic> entry in value.entries) {
        final String rawKey = '${entry.key}';
        final String key = rawKey.toLowerCase().replaceAll('_', '');
        final List<String> childPath = [...path, key];
        final bool excluded = childPath.any(
          (segment) =>
              segment.contains('comment') ||
              segment == 'descriptiontext' ||
              segment == 'excerpt' ||
              segment.contains('authsession'),
        );
        if (!excluded &&
            const {
              'html',
              'body',
              'text',
              'content',
              'textcontent',
              'journaltext',
              'literaturetext',
              'deviationtext',
              'markup',
              'features',
            }.contains(key)) {
          consider(entry.value);
        }
        if (!excluded) collect(entry.value, depth + 1, childPath);
      }
    } else if (value is List) {
      for (final Object? item in value) {
        collect(item, depth + 1, path);
      }
    }
  }

  for (final Object? payload in deviantArtPageStatePayloads(html)) {
    collect(payload, 0, const []);
  }
  // Direct-assignment state (`__INITIAL_STATE__ = {...};`)
  // and __NEXT_DATA__-style JSON scripts.
  for (final dom.Element script in document.querySelectorAll('script')) {
    final String text = script.text.trim();
    if (!text.contains('INITIAL_STATE') &&
        !text.contains('__NEXT_DATA__') &&
        !text.contains('textContent')) {
      continue;
    }
    final int firstBrace = text.indexOf('{');
    final int lastBrace = text.lastIndexOf('}');
    if (firstBrace < 0 || lastBrace <= firstBrace) continue;
    try {
      Object? decoded = jsonDecode(text.substring(firstBrace, lastBrace + 1));
      if (decoded is String) decoded = jsonDecode(decoded);
      collect(decoded, 0, const []);
    } on Object {
      // Malformed state never breaks the DOM candidates.
    }
  }

  if (best.isEmpty) return const [];
  return fanficBlocksFromText(
    deviantArtFlattenEditorText(best),
    baseUrl: 'https://www.deviantart.com',
  );
}

/// SoFurry Writing submission payload → fanfic. Pure, so the
/// detail shape is unit-testable without the network.
FanficStory soFurryFanficFromSubmission(
  Map<String, dynamic> submission, {
  required String submissionId,
}) {
  String? stringOf(Object? value) {
    final String text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  int intOf(Object? value) =>
      value is int ? value : int.tryParse('${value ?? ''}') ?? 0;

  final Map<String, dynamic> author = submission['author'] is Map
      ? Map<String, dynamic>.from(submission['author'] as Map)
      : const {};
  final String? rawHandle = soFurryAuthorHandle(submission);
  const Set<String> stopwords = {
    'the',
    'a',
    'an',
    'and',
    'by',
    'on',
    'in',
    'of',
  };
  final String? handle =
      rawHandle != null && stopwords.contains(rawHandle.toLowerCase())
      ? null
      : rawHandle;
  String? authorCandidate =
      stringOf(author['username']) ??
      stringOf(author['displayName']) ??
      stringOf(author['name']) ??
      handle;
  if (authorCandidate != null &&
      stopwords.contains(authorCandidate.toLowerCase())) {
    authorCandidate = handle;
  }
  final String authorName = authorCandidate ?? '';
  final String title = stringOf(submission['title']) ?? 'Untitled';
  final String descriptionHtml = stringOf(submission['description']) ?? '';
  final String description = _htmlToPlainText(descriptionHtml);
  final Object? rawRating = submission['rating'];
  final int ratingValue = intOf(rawRating);
  final String rating = switch (ratingValue) {
    >= 20 => 'Adult',
    >= 10 => 'Mature',
    _ =>
      stringOf(rawRating)?.toLowerCase() == 'adult'
          ? 'Adult'
          : stringOf(rawRating)?.toLowerCase() == 'mature'
          ? 'Mature'
          : 'Clean',
  };
  final String url = soFurryPostUrl(submissionId);
  final List<Object?> content = submission['content'] is List
      ? submission['content'] as List<Object?>
      : const [];
  final List<FanficChapterMeta> chapters = [];
  int wordCount = 0;
  for (int index = 0; index < content.length; index++) {
    final Object? raw = content[index];
    if (raw is! Map) continue;
    final Map<String, dynamic> file = Map<String, dynamic>.from(raw);
    String text = '';
    for (final String key in const ['text', 'body', 'content', 'html']) {
      final String? value = stringOf(file[key]);
      if (value != null) {
        text = value;
        break;
      }
    }
    if (text.isEmpty) continue;
    final List<JournalBlock> blocks = fanficBlocksFromText(
      text,
      baseUrl: soFurryBaseUrl,
    );
    if (blocks.isEmpty) continue;
    final Map<String, dynamic> meta = file['meta'] is Map
        ? Map<String, dynamic>.from(file['meta'] as Map)
        : const {};
    final int words = intOf(meta['wordCount']) > 0
        ? intOf(meta['wordCount'])
        : _wordCountOfBlocks(blocks);
    wordCount += words;
    chapters.add(
      FanficChapterMeta(
        externalId: index == 0 ? submissionId : '$submissionId#$index',
        title: stringOf(file['title']) ?? title,
        words: words,
        link: url,
        blocks: blocks,
      ),
    );
  }
  if (chapters.isEmpty) {
    // Writing whose text rides in the description, or a
    // non-Writing submission imported directly: the
    // description is the content we have; never invent more.
    final List<JournalBlock> blocks = descriptionHtml.isEmpty
        ? const []
        : fanficBlocksFromText(descriptionHtml, baseUrl: soFurryBaseUrl);
    wordCount = _wordCountOfBlocks(blocks);
    chapters.add(
      FanficChapterMeta(
        externalId: submissionId,
        title: title,
        words: wordCount,
        link: url,
        blocks: blocks,
      ),
    );
  }
  return FanficStory(
    externalId: submissionId,
    title: title,
    author: authorName,
    authorUrl: handle == null ? null : soFurryUserUrl(handle),
    source: soFurrySource,
    sourceUrl: url,
    rating: rating,
    ratingValue: ratingValue,
    synopsis: cleanImportedDescription(description),
    description: description,
    coverUrl:
        stringOf(submission['coverUrl']) ?? stringOf(submission['thumbUrl']),
    wordCount: wordCount,
    tags: _tagsFromPayload(submission['tags']),
    chapters: chapters,
    contentNote: chapters.any((chapter) => chapter.hasText)
        ? null
        : 'SoFurry did not serve the Writing text for this '
              'submission to the app; it imports as metadata + link.',
  );
}

/// Fanfic client: import by link/ID and search, reusing the
/// saved Gallery sessions in [sessions].
/// An F-List group thread as an importable fanfic: title from
/// #Thread_Subject, author from the first post, one chapter
/// per post with its real FormattedBlock text.
FanficStory fListThreadFanficStory(
  FListGroupThread thread, {
  List<FListGroupPost>? posts,
}) {
  final List<FListGroupPost> all = posts ?? thread.posts;
  final List<FanficChapterMeta> chapters = [
    for (int i = 0; i < all.length; i++)
      FanficChapterMeta(
        externalId: all[i].id,
        title: all.length == 1
            ? thread.title
            : 'Part ${i + 1} — ${all[i].author}',
        words: all[i].bodyText.split(RegExp(r'\s+')).length,
        link: '${thread.url}#post_${all[i].id}',
        blocks: fanficBlocksFromHtml(
          all[i].bodyHtml,
          baseUrl: 'https://www.f-list.net',
        ),
      ),
  ];
  return FanficStory(
    externalId: thread.id,
    title: thread.title,
    author: all.isEmpty ? '' : all.first.author,
    authorUrl: all.isEmpty || all.first.authorUrl.isEmpty
        ? null
        : all.first.authorUrl,
    source: fListSource,
    sourceUrl: thread.url,
    rating: 'Adult',
    ratingValue: 2,
    synopsis: [
      if (thread.groupName.isNotEmpty) thread.groupName,
      if (thread.forumName.isNotEmpty) thread.forumName,
    ].join(' — '),
    coverUrl: all.isEmpty ? null : all.first.avatarUrl,
    wordCount: chapters.fold(0, (sum, chapter) => sum + chapter.words),
    tags: normalizeFanficTags(['f-list', thread.groupName, thread.forumName]),
    chapters: chapters,
    nsfwOverride: true,
  );
}

/// §1218: Linpx novel id from a linpx.ink /
/// api.linpx.ink / furrynovel link (pn short link too).
String? parseLinpxNovelId(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (!(host == 'linpx.ink' ||
      host.endsWith('.linpx.ink') ||
      host == 'furrynovel.ink' ||
      host.endsWith('.furrynovel.ink'))) {
    return null;
  }
  final List<String> seg = uri.pathSegments;
  for (int i = 0; i < seg.length; i++) {
    if ((seg[i] == 'novel' || seg[i] == 'pn') && i + 1 < seg.length) {
      final String id = seg[i + 1];
      if (RegExp(r'^\d+$').hasMatch(id)) return id;
    }
  }
  return null;
}

bool _linpxNsfw(List<String> tags) => tags.any(
  (t) => const {'r-18', 'r18', 'r-18g', 'r18g'}.contains(t.toLowerCase()),
);

/// §1218 hard block: minor signal + sexual context
/// (R-18 tag counts), same rule as fanfic search.
bool linpxTagsProhibited(List<String> tags, {String title = ''}) {
  final bool minor =
      tags.any(hasMinorSignal) || hasMinorSignal(title, prose: true);
  if (!minor) return false;
  return _linpxNsfw(tags) || tags.any(hasSexualSignal);
}

/// §1406 (Okami 2027-01-01 15:38 CST): imported Linpx
/// story had no cover and its browse link was the bare
/// /pixiv/novel/ index. HAR detail coverUrl is a raw
/// i.pximg.net URL the site itself never hotlinks: every
/// cover in the captures loads through its own
/// pximg.linpx.ink/?url=…&w=… proxy. Cache payloads may
/// also nest/rename the cover. Extract served variants
/// only and route pximg through the site proxy (w=600,
/// the HAR detail size family), never invent a cover.
String? linpxCoverUrl(Map<String, dynamic> json) {
  String? raw;
  for (final String key in const [
    'coverUrl',
    'cover',
    'imageUrl',
    'thumbnailUrl',
    'thumbnail',
  ]) {
    final Object? value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      raw = value.trim();
      break;
    }
    if (value is Map) {
      for (final String inner in const ['url', 'src', 'coverUrl']) {
        final Object? nested = value[inner];
        if (nested is String && nested.trim().isNotEmpty) {
          raw = nested.trim();
          break;
        }
      }
      if (raw != null) break;
    }
  }
  if (raw == null) return null;
  if (raw.startsWith('//')) raw = 'https:$raw';
  final Uri? uri = Uri.tryParse(raw);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  if (uri.host == 'i.pximg.net' || uri.host.endsWith('.pximg.net')) {
    return 'https://pximg.linpx.ink/?url='
        '${Uri.encodeComponent(raw)}&w=600';
  }
  return raw;
}

/// §1452: anti-scrape placeholder row the API serves
/// instead of results when the precondition token is
/// missing/stale (Okami Android: only the official
/// notice card for "nick wilde"). Never a result.
bool linpxIsOfficialNotice(Map<String, dynamic> json) {
  final String title = '${json['title'] ?? ''}';
  final List<String> tags = normalizeFanficTags(
    (json['tags'] as List?) ?? const [],
  );
  return title.contains('请前往官网') || tags.any((t) => t.contains('官方提示'));
}

FanficSearchResult? linpxSearchResultFromJson(Map<String, dynamic> json) {
  final String id = '${json['id'] ?? ''}';
  if (id.isEmpty || linpxIsOfficialNotice(json)) return null;
  final List<String> tags = normalizeFanficTags(
    (json['tags'] as List?) ?? const [],
  );
  final String title = '${json['title'] ?? ''}'.trim();
  if (linpxTagsProhibited(tags, title: title)) return null;
  final bool nsfw = _linpxNsfw(tags);
  return FanficSearchResult(
    source: linpxSource,
    externalId: id,
    url: 'https://linpx.ink/pixiv/novel/$id',
    title: title.isEmpty ? 'Linpx novel $id' : title,
    author: '${json['userName'] ?? ''}',
    coverUrl: linpxCoverUrl(json),
    rating: nsfw ? 'R-18' : '',
    nsfw: nsfw,
    wordCount: (json['length'] as num?)?.toInt() ?? 0,
    synopsis: '${json['desc'] ?? ''}',
    tags: tags,
  );
}

/// §1438: shared Linpx search page parse (Dio + hidden).
({List<FanficSearchResult> results, int total, bool notice})
linpxSearchPageFromJson(Object? decoded) {
  final List<dynamic> novels = decoded is Map
      ? (decoded['novels'] as List? ?? const [])
      : const [];
  final int total = decoded is Map
      ? (decoded['total'] as num?)?.toInt() ?? novels.length
      : novels.length;
  final bool notice = novels.any(
    (item) => item is Map<String, dynamic> && linpxIsOfficialNotice(item),
  );
  return (
    results: [
      for (final Object? item in novels)
        if (item is Map<String, dynamic>)
          if (linpxSearchResultFromJson(item) case final r?) r,
    ],
    total: total,
    notice: notice,
  );
}

/// §1452: HAR responses alternate plain JSON and
/// base64-encoded JSON (eyJub3ZlbHMi… / W3siaWQi…);
/// decode either, never guess content.
Object? linpxDecodeBody(String body) {
  final String trimmed = body.trim();
  try {
    return jsonDecode(trimmed);
  } on FormatException {
    return jsonDecode(utf8.decode(base64Decode(trimmed)));
  }
}

/// §1438 (Okami 2027-01-02 01:41 CST Android): search
/// cache route now answers 428 x3 like detail §1375 —
/// the precondition token is minted by the site itself.
/// Hidden leg stands on linpx.ink and fetches the same
/// search shape in-page with the storage token (never
/// posted to Dart, never embedded from a capture).
String linpxHiddenSearchScript(String query, int page) {
  final String encoded = Uri.encodeComponent(query);
  return '''
(async () => {
  const send = (v) => { try { post(JSON.stringify(v)); } catch(e) {} };
  const sleep = (ms) => new Promise(r => setTimeout(r, ms));
  const tokens = () => {
    const out = [];
    for (const store of [localStorage, sessionStorage]) {
      try {
        for (let i = 0; i < store.length; i++) {
          const k = store.key(i) || '';
          if (!/token|linpx|auth|session/i.test(k)) continue;
          const v = store.getItem(k) || '';
          if (v.length >= 8 && v.length <= 300) out.push(v);
        }
      } catch(e) {}
    }
    return [...new Set(out)].slice(0, 6);
  };
  const url = 'https://api.linpx.ink/pixiv/search/novel/$encoded/cache?page=$page';
  for (let round = 0; round < 14; round++) {
    for (const token of tokens()) {
      try {
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), 8000);
        const res = await fetch(url, {
          credentials: 'include', signal: ctl.signal,
          headers: {'x-linpx-version': '1.0', 'x-linpx-token': token}
        });
        clearTimeout(timer);
        const body = await res.text();
        // §1452: official-notice placeholder is not
        // success; keep trying tokens/rounds. Real
        // pages may arrive base64-encoded.
        if (res.ok && body && !body.includes('请前往官网') &&
            !body.includes('官方提示') &&
            (body.includes('novels') || body.startsWith('eyJ') ||
             body.startsWith('W3si'))) {
          send({kind: 'api', status: res.status, body}); return;
        }
      } catch(e) {}
    }
    await sleep(700);
  }
  send({kind: 'none', status: 0});
})();
''';
}

/// §1218: one Linpx novel detail payload -> story with
/// full guest chapter text. Throws on prohibited tags:
/// the work never enters, no unlock.
FanficStory linpxStoryFromJson(
  Map<String, dynamic> payload, {
  String? fallbackId,
}) {
  // §1375: the public /cache detail may wrap the novel
  // (novel/data/result); §1342 read only the top level,
  // so a wrapped payload imported title/content-empty.
  Map<String, dynamic> json = payload;
  for (final String key in const ['novel', 'data', 'result']) {
    final Object? inner = json[key];
    if (inner is Map<String, dynamic> &&
        (inner['content'] != null || inner['title'] != null)) {
      json = inner;
      break;
    }
  }
  // §1406: cache/hidden payloads may omit id (or name it
  // novelId); the requested id is canonical, so sourceUrl/
  // chapter link never degrade to bare /pixiv/novel/.
  String id = '${json['id'] ?? json['novelId'] ?? ''}'.trim();
  if (id.isEmpty || id == 'null') id = fallbackId ?? '';
  final List<String> tags = normalizeFanficTags(
    (json['tags'] as List?) ?? const [],
  );
  final String title = '${json['title'] ?? ''}'.trim();
  if (linpxTagsProhibited(tags, title: title)) {
    throw const FanficException(prohibitedContentMessage);
  }
  final bool nsfw = _linpxNsfw(tags);
  // §1383: cache payload may name chapter text differently
  // than HAR detail `content`; accept served variants only.
  String content = '';
  for (final String key in const [
    'content',
    'text',
    'body',
    'novelText',
    'chapterContent',
    'contentText',
  ]) {
    final Object? value = json[key];
    if (value is String && value.trim().isNotEmpty) {
      content = value;
      break;
    }
  }
  // §1342: HAR detail content is single-newline paragraphs
  // (253 lines, 2 blank lines in the capture); splitting
  // only on blank lines fused the whole chapter into a
  // couple of giant blocks.
  final List<JournalBlock> blocks = [
    for (final String para in content.split(RegExp(r'\n+')))
      if (para.trim().isNotEmpty) JournalBlock.text(para.trim()),
  ];
  final Object? series = json['series'];
  final String seriesTitle = series is Map ? '${series['title'] ?? ''}' : '';
  return FanficStory(
    externalId: id,
    title: title.isEmpty ? 'Linpx novel $id' : title,
    author: '${json['userName'] ?? ''}',
    authorUrl: json['userId'] == null
        ? null
        : 'https://linpx.ink/pixiv/user/${json['userId']}',
    source: linpxSource,
    sourceUrl: 'https://linpx.ink/pixiv/novel/$id',
    rating: nsfw ? 'R-18' : '',
    ratingValue: nsfw ? 2 : 0,
    synopsis: '${json['desc'] ?? ''}',
    coverUrl: linpxCoverUrl(json),
    wordCount: (json['length'] as num?)?.toInt() ?? content.length,
    tags: tags,
    nsfwOverride: nsfw,
    chapters: [
      FanficChapterMeta(
        externalId: id,
        // §1342: an empty served title left the chapter
        // (and its Read link) titled "" — fall back like
        // the story title does.
        title: seriesTitle.isNotEmpty && seriesTitle != title
            ? '$seriesTitle — ${title.isEmpty ? 'Linpx novel $id' : title}'
            : (title.isEmpty ? 'Linpx novel $id' : title),
        words: (json['length'] as num?)?.toInt() ?? content.length,
        link: 'https://linpx.ink/pixiv/novel/$id',
        blocks: blocks,
      ),
    ],
    contentNote: blocks.isEmpty
        ? 'Linpx served no chapter text for this work; '
              'the source link stays.'
        : null,
  );
}

/// §1383 (Okami 2027-01-01 11:43 CST Android build
/// §1352–§1375): detail 428, cache ok text=absent
/// repeated. §1375 cache fallback accepted metadata-only
/// placeholder, so import never got chapter text. HAR
/// detail needs frontend token minted by site itself;
/// never embed captured token. Hidden leg stands on novel
/// page: script tries storage token in-page (never posts
/// it to Dart) fetching HAR detail shape, else extracts
/// rendered reader text. Envelope kind/status only log.
String linpxHiddenDetailScript(String id) =>
    '''
(async () => {
  const send = (v) => { try { post(JSON.stringify(v)); } catch(e) {} };
  const sleep = (ms) => new Promise(r => setTimeout(r, ms));
  const tokens = () => {
    const out = [];
    for (const store of [localStorage, sessionStorage]) {
      try {
        for (let i = 0; i < store.length; i++) {
          const k = store.key(i) || '';
          if (!/token|linpx|auth|session/i.test(k)) continue;
          const v = store.getItem(k) || '';
          if (v.length >= 8 && v.length <= 300) out.push(v);
        }
      } catch(e) {}
    }
    return [...new Set(out)].slice(0, 6);
  };
  const tryApi = async () => {
    for (const token of tokens()) {
      try {
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), 8000);
        const res = await fetch('https://api.linpx.ink/pixiv/novel/$id', {
          credentials: 'include', signal: ctl.signal,
          headers: {'x-linpx-version': '1.0', 'x-linpx-token': token}
        });
        clearTimeout(timer);
        const body = await res.text();
        if (res.ok && body && body.includes('content')) {
          return {kind: 'api', status: res.status, body};
        }
      } catch(e) {}
    }
    return null;
  };
  const meta = () => {
    const cover = document.querySelector('meta[property="og:image"],meta[name="twitter:image"]')?.content
      || [...document.images].map(i => i.currentSrc || i.src || '')
        .find(u => /pximg/.test(u)) || '';
    const title = (document.querySelector('h1')?.innerText || '').trim();
    const authorEl = document.querySelector('a[href*="/pixiv/user/"]');
    const tags = [...new Set([...document.querySelectorAll(
      'a[href*="tag"],[class*="tag"] a,[class*="Tag"] a')]
      .map(a => (a.innerText || '').trim())
      .filter(t => t && t.length <= 40 && !/\s{2,}/.test(t)))].slice(0, 30);
    return {cover, title, author: (authorEl?.innerText || '').trim(),
      authorUrl: authorEl?.href || '', tags};
  };
  const domText = () => {
    let best = '';
    const sels = 'article, main, [class*="content"], [class*="reader"], [class*="novel"], div, section';
    document.querySelectorAll(sels).forEach((el) => {
      const t = (el.innerText || '').trim();
      if (t.length > best.length && t.split('\\n').filter(x => x.trim()).length >= 5) best = t;
    });
    return best;
  };
  let api = await tryApi();
  if (api) { send(api); return; }
  for (let i = 0; i < 40; i++) {
    const text = domText();
    if (text.length >= 500) { send({kind: 'dom', status: 200, text, meta: meta()}); return; }
    if (i === 10 || i === 24) {
      api = await tryApi();
      if (api) { send(api); return; }
    }
    await sleep(500);
  }
  const text = domText();
  send({kind: text ? 'dom' : 'none', status: 0, text, meta: meta()});
})();
''';

/// §1383: merge hidden DOM reader text into cache story
/// (metadata/tags/hard-block already judged from cache).
FanficStory linpxStoryWithReaderText(FanficStory story, String text) {
  final List<JournalBlock> blocks = [
    for (final String para in text.split(RegExp(r'\n+')))
      if (para.trim().isNotEmpty) JournalBlock.text(para.trim()),
  ];
  if (blocks.isEmpty || story.chapters.isEmpty) return story;
  final FanficChapterMeta chapter = story.chapters.first;
  return story.copyWith(
    wordCount: story.wordCount > 0 ? story.wordCount : text.length,
    clearContentNote: true,
    chapters: [
      chapter.copyWith(blocks: blocks, words: text.length),
      ...story.chapters.skip(1),
    ],
  );
}

/// §1413 (Okami 2027-01-01 17:25 CST PC): site shows
/// cover/tags, import had neither and title was the
/// fallback. §1406 proxied a served coverUrl, but the
/// cache payload behind hidden-dom carries no
/// title/tags/cover and the script extracted reader
/// text only, discarding the metadata rendered on the
/// page. Merge DOM meta into missing/generic fields;
/// hard block re-judged on merged tags/title.
FanficStory linpxStoryWithDomMeta(
  FanficStory story,
  Map<String, dynamic> meta,
) {
  final List<String> tags = _mergeTags([
    story.tags,
    normalizeFanficTags((meta['tags'] as List?) ?? const []),
  ]);
  final String domTitle = '${meta['title'] ?? ''}'.trim();
  final bool genericTitle = story.title == 'Linpx novel ${story.externalId}';
  final String title = genericTitle && domTitle.isNotEmpty
      ? domTitle
      : story.title;
  if (linpxTagsProhibited(tags, title: title)) {
    throw const FanficException(prohibitedContentMessage);
  }
  final String author = '${meta['author'] ?? ''}'.trim();
  final String authorUrl = '${meta['authorUrl'] ?? ''}'.trim();
  return story.copyWith(
    title: title,
    author: story.author.isEmpty && author.isNotEmpty ? author : story.author,
    authorUrl:
        story.authorUrl ??
        (authorUrl.startsWith('https://linpx.ink/') ? authorUrl : null),
    coverUrl: story.coverUrl ?? linpxCoverUrl({'coverUrl': meta['cover']}),
    tags: tags,
    nsfw: story.nsfw || _linpxNsfw(tags),
    chapters: [
      for (final FanficChapterMeta c in story.chapters)
        c.title == 'Linpx novel ${story.externalId}' && title != c.title
            ? c.copyWith(title: title)
            : c,
    ],
  );
}

class FanficClient {
  FanficClient({Dio? dio, this.sessions = const FanficSessions()})
    : _dio = dio ?? _defaultDio();

  static Dio _defaultDio() => Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  final Dio _dio;
  final FanficSessions sessions;

  /// Last WebView read outcome for honest errors:
  /// 'challenge' when the browser also stayed on the bot
  /// check, 'unavailable' when no reader is mounted.
  String? _lastWebViewOutcome;

  String? get _wildDreamCookie =>
      wildDreamCookieHeader(sessions.wildDreamHeaders);

  /// Fetches the story [input] names (Fimfiction URL/ID,
  /// DeviantArt deviation URL, or SoFurry submission URL),
  /// with chapter text and tags when the source serves them.
  Future<FanficStory> fetchStory(String input) async {
    final String? fListThreadId = parseFListThreadId(input);
    if (fListThreadId != null) return _fetchFListThread(fListThreadId);
    final String? mlpUrl = parseMlpFictionsStoryUrl(input);
    if (mlpUrl != null) return _fetchMlpFictions(mlpUrl);
    final String? fseId = parseFurrySearchEngineStoryId(input);
    if (fseId != null) return _fetchFurrySearchEngine(fseId, input.trim());
    final String? deviantArtUrl = parseDeviantArtDeviationUrl(input);
    if (deviantArtUrl != null) return _fetchDeviantArt(deviantArtUrl);
    final String? soFurryId = parseSoFurrySubmissionId(input);
    if (soFurryId != null) return _fetchSoFurry(soFurryId);
    final String? furAffinityId = parseFurAffinitySubmissionId(input);
    if (furAffinityId != null) return _fetchFurAffinity(furAffinityId);
    final String? wildDreamId = parseWildDreamArticleId(input);
    if (wildDreamId != null) return _fetchWildDream(wildDreamId);
    final String? wattpadId = parseWattpadStoryId(input);
    if (wattpadId != null) return _fetchWattpad(wattpadId);
    final String? fanFictionNetId = parseFanFictionNetStoryId(input);
    if (fanFictionNetId != null) {
      return _fetchFanFictionNet(fanFictionNetId);
    }
    final String? ao3Id = parseAo3WorkId(input);
    if (ao3Id != null) return _fetchAo3(ao3Id);
    final String? linpxId = parseLinpxNovelId(input);
    if (linpxId != null) return _fetchLinpx(linpxId);
    final String? pixivNovelId = parsePixivNovelId(input);
    if (pixivNovelId != null) return _fetchPixivNovel(pixivNovelId);
    final String? inkbunnyId = parseInkbunnyWritingId(input);
    if (inkbunnyId != null) return _fetchInkbunnyWriting(inkbunnyId);
    final String? weasylId = parseWeasylWritingId(input);
    if (weasylId != null) return _fetchWeasylWriting(weasylId);
    // §267: a detail link on a user-declared fanfic JSON host.
    await JsonSourceSpecs.instance.load();
    final Uri? inputUri = Uri.tryParse(input.trim());
    if (inputUri != null && inputUri.host.isNotEmpty) {
      for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
        JsonSourceKind.fanfic,
      )) {
        if (inputUri.host.toLowerCase().replaceFirst('www.', '') != spec.host) {
          continue;
        }
        final String id =
            inputUri.queryParameters['id'] ??
            (inputUri.pathSegments.isEmpty
                ? ''
                : Uri.decodeComponent(inputUri.pathSegments.last));
        if (id.isNotEmpty) return _fetchJsonFanfic(spec, id);
      }
    }
    final Uri? iwiftpUri = Uri.tryParse(input.trim());
    if (iwiftpUri != null &&
        isIwiftpHost(iwiftpUri.host) &&
        fileEntryFitsFiction(
          FileListingEntry(name: iwiftpUri.path, url: input.trim()),
        ) &&
        !input.trim().endsWith('/')) {
      return _fetchIwiftpFile(input.trim());
    }
    final int? id = parseFimfictionStoryId(input);
    if (id == null) {
      throw const FanficException(
        'Paste a Fimfiction, DeviantArt, SoFurry, FurAffinity, WildDream, Wattpad, FanFiction.net, Archive of Our Own, Pixiv novel, Inkbunny writing, Weasyl writing, Linpx, MLP '
        'Fictions, Furry Search Engine, F-List group thread or IWIFTP text/PDF/ebook file URL.',
      );
    }
    return _fetchFimfiction(id);
  }

  /// Fetches by stored source + external id/URL (update path:
  /// a DeviantArt/SoFurry id alone is not a Fimfiction id).
  Future<FanficStory> fetchStoryBySource(
    String source,
    String externalId, {
    String? sourceUrl,
  }) async {
    if (source.startsWith('json-fanfic:')) {
      await JsonSourceSpecs.instance.load();
      final String host = source.substring('json-fanfic:'.length);
      for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
        JsonSourceKind.fanfic,
      )) {
        if (spec.host == host) {
          return _fetchJsonFanfic(spec, externalId.split('#').first);
        }
      }
      throw FanficException(
        'The JSON fanfic source $host is no longer saved in '
        'Dev Tools.',
      );
    }
    if (sourceUrl != null && sourceUrl.isNotEmpty) {
      return fetchStory(sourceUrl);
    }
    return switch (source) {
      deviantArtSource => throw const FanficException(
        'This DeviantArt import has no source URL to update from.',
      ),
      soFurrySource => _fetchSoFurry(externalId.split('#').first),
      furAffinitySource => _fetchFurAffinity(externalId.split('#').first),
      wildDreamSource => _fetchWildDream(externalId.split('#').first),
      wattpadSource => _fetchWattpad(externalId.split('#').first),
      fanFictionNetSource => _fetchFanFictionNet(externalId.split('#').first),
      ao3Source => _fetchAo3(externalId.split('#').first),
      fListSource => _fetchFListThread(externalId.split('#').first),
      pixivSource => _fetchPixivNovel(externalId.split('#').first),
      inkbunnySource => _fetchInkbunnyWriting(externalId.split('#').first),
      weasylSource => _fetchWeasylWriting(externalId.split('#').first),
      linpxSource => _fetchLinpx(externalId.split('#').first),
      _ => fetchStory(externalId),
    };
  }

  Map<String, String> get _furAffinityHeaders {
    final Map<String, String>? stored = sessions.furAffinityHeaders;
    return {
      if (stored != null)
        for (final MapEntry<String, String> entry in stored.entries)
          if (entry.key.toLowerCase() == 'cookie') 'Cookie': entry.value,
      'User-Agent':
          stored?[philomenaBrowserUserAgentHeader] ??
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
      'Referer': 'https://www.furaffinity.net/',
    };
  }

  /// FurAffinity page through the reused Gallery session,
  /// paced by the shared FA request gate (one at a time).
  Future<String?> _fetchFurAffinityHtml(String url) async {
    final void Function() release = await furAffinityRequestGate();
    try {
      final Response<String> response = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          // Bounded (§106): a plain read with no timeout
          // plus two WebView attempts plus an order retry
          // stacked into minutes of spinner on the phone.
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: _furAffinityHeaders,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final String body = response.data ?? '';
      if ((response.statusCode ?? 200) < 400 &&
          body.isNotEmpty &&
          !isFurAffinityChallengeHtml(body)) {
        return body;
      }
    } on DioException {
      // Fall through to the WebView reader.
    } finally {
      release();
    }
    return _fetchHtml(url);
  }

  /// F-List group story thread: posts become chapters in
  /// served order (a story thread's parts), following thread
  /// pagination offsets. Adult by definition, so the import
  /// is NSFW-marked like F-List characters.
  Future<FanficStory> _fetchFListThread(String id) async {
    final List<FListGroupPost> posts = [];
    FListGroupThread? first;
    int offset = 0;
    for (int page = 0; page < 20; page++) {
      final FListGroupThread thread;
      try {
        thread = await fetchFListGroupThread(
          _dio,
          id,
          headers: sessions.fListHeaders,
          offset: offset,
        );
      } on FListGroupException catch (error) {
        throw FanficException(error.message);
      }
      first ??= thread;
      posts.addAll(thread.posts);
      final int? next = thread.nextOffset;
      if (next == null || next <= offset) break;
      offset = next;
    }
    final FListGroupThread thread = first!;
    return fListThreadFanficStory(thread, posts: posts);
  }

  Future<FanficStory> _fetchFurAffinity(String id) async {
    final String url = 'https://www.furaffinity.net/view/$id/';
    final String? html = await _fetchFurAffinityHtml(url);
    if (html == null) {
      throw FanficException(
        sessions.furAffinitySignedIn
            ? 'FurAffinity did not answer. $furAffinityChallengeHelp'
            : 'FurAffinity stories need your Gallery session: '
                  'sign in to FurAffinity in Gallery once, then '
                  'import again (no second login is asked here).',
      );
    }
    final parsed = furAffinityStoryFromHtml(html, id: id);
    List<JournalBlock> blocks = const [];
    final String? downloadUrl = parsed.downloadUrl;
    if (downloadUrl != null) {
      try {
        final Response<List<int>> response = await _dio.get<List<int>>(
          downloadUrl,
          options: Options(
            responseType: ResponseType.bytes,
            headers: _furAffinityHeaders,
          ),
        );
        blocks = furAffinityDownloadBlocks(
          response.data ?? const [],
          downloadUrl,
        );
      } on DioException {
        blocks = const [];
      }
    }
    if (blocks.isEmpty) return parsed.story;
    return furAffinityStoryFromHtml(html, id: id, blocks: blocks).story;
  }

  Future<FanficStory> _fetchWildDream(String id) async {
    try {
      final String html = await wildDreamHtmlGet(
        _dio,
        '/journal/view/$id',
        cookie: _wildDreamCookie,
      );
      return wildDreamArticleFromHtml(html, id: id);
    } on WildDreamException catch (error) {
      throw FanficException(error.message);
    }
  }

  /// Wattpad link import/update only — deliberately no
  /// search integration (Okami, 2026-12-08).
  Future<FanficStory> _fetchWattpad(String idOrPart) async {
    String id = idOrPart;
    if (id.startsWith('part:')) {
      final String partId = id.substring(5);
      try {
        final Response<String> partResponse = await _dio.get<String>(
          'https://api.wattpad.com/v4/parts/$partId',
          options: Options(responseType: ResponseType.plain),
        );
        final Object? decoded = jsonDecode(partResponse.data ?? '');
        if (decoded is Map<String, dynamic>) {
          final Object? storyId =
              decoded['storyId'] ?? decoded['groupId'] ?? decoded['story_id'];
          if (storyId != null) id = '$storyId';
        }
      } on Object {
        // Fall through with the part id; detail will fail
        // honestly below if it is not a story id.
      }
      if (id.startsWith('part:')) {
        throw const FanficException(
          'Could not resolve that Wattpad chapter link to its '
          'story. Paste the story link instead.',
        );
      }
    }
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        'https://www.wattpad.com/api/v3/stories/$id',
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (error) {
      throw FanficException(
        'Wattpad did not answer '
        '(${error.response?.statusCode ?? error.type.name}).',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.data ?? '');
    } on FormatException {
      throw const FanficException('Wattpad did not return story data.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FanficException('Wattpad did not return story data.');
    }
    FanficStory story = wattpadStoryFromJson(decoded);
    final List<FanficChapterMeta> chapters = [];
    bool anyText = false;
    for (final FanficChapterMeta chapter in story.chapters) {
      List<JournalBlock> blocks = const [];
      try {
        final Response<String> textResponse = await _dio.get<String>(
          'https://www.wattpad.com/apiv2/storytext',
          queryParameters: {'id': chapter.externalId},
          options: Options(responseType: ResponseType.plain),
        );
        blocks = fanficBlocksFromHtml(
          textResponse.data ?? '',
          baseUrl: 'https://www.wattpad.com',
        );
      } on DioException {
        blocks = const [];
      }
      if (blocks.isNotEmpty) anyText = true;
      chapters.add(chapter.copyWith(blocks: blocks));
    }
    story = story.copyWith(
      chapters: chapters,
      contentNote: anyText
          ? null
          : 'Wattpad did not serve chapter text (paywalled '
                'or refused); chapters import as metadata + link.',
    );
    return story;
  }

  /// FanFiction.net link import/update only (§215): chapter
  /// 1 from the mobile site names the story and its chapter
  /// list; the rest follow sequentially, one page at a time.
  /// A chapter the site refuses (Cloudflare wall on both the
  /// plain read and the WebView reader) stops the walk —
  /// it and the ones after it import as metadata + link,
  /// never as invented text, and Update can retry later.
  Future<FanficStory> _fetchFanFictionNet(String id) async {
    final String? firstHtml = await _fetchHtml(fanFictionNetChapterUrl(id, 1));
    if (firstHtml == null) {
      throw const FanficException(
        'FanFiction.net did not answer (its bot check refused '
        'both the plain read and the in-app browser). Try '
        'again in a while; no FanFiction.net session is needed.',
      );
    }
    FanficStory story = fanFictionNetStoryFromHtml(firstHtml, id: id);
    // Hard rule (§85): a minor signal plus a sexual context
    // (Mature rating or a sexual signal) never imports; safe
    // stories with minor characters stay.
    final bool minor =
        story.tags.any(hasMinorSignal) ||
        hasMinorSignal(story.title, prose: true) ||
        hasMinorSignal(story.synopsis, prose: true);
    final bool sexual =
        story.ratingValue >= 2 ||
        story.tags.any(hasSexualSignal) ||
        hasSexualSignal(story.title) ||
        hasSexualSignal(story.synopsis);
    if (minor && sexual) {
      throw const FanficException(
        'That story is blocked by the hard prohibited-content '
        'rule (sexual content involving minors).',
      );
    }
    final List<FanficChapterMeta> chapters = [...story.chapters];
    int missingFrom = 0;
    for (int i = 0; i < chapters.length; i++) {
      if (chapters[i].hasText) continue;
      final String? html = await _fetchHtml(chapters[i].link);
      final List<JournalBlock> blocks = html == null
          ? const []
          : fanFictionNetChapterBlocksFromHtml(html);
      if (blocks.isEmpty) {
        missingFrom = i + 1;
        break;
      }
      chapters[i] = chapters[i].copyWith(
        words: _wordCountOfBlocks(blocks),
        blocks: blocks,
      );
    }
    return story.copyWith(
      chapters: chapters,
      clearContentNote: missingFrom == 0,
      contentNote: missingFrom == 0
          ? null
          : 'FanFiction.net did not serve chapter $missingFrom'
                '${missingFrom < chapters.length ? ' onward' : ''} '
                '(bot check or removed); those chapters import '
                'as metadata + link. Update retries them.',
    );
  }

  /// AO3 work by id (§216, §295): guest `view_full_work`
  /// read with AO3's own `view_adult` cookie. A metadata-only
  /// answer (adult interstitial: title/tags, no prose) is not
  /// accepted as the work — the download HTML, the plain work
  /// page and the WebView reader retry before metadata-only
  /// is reported. The hard prohibited rule runs on the
  /// metadata before any retry downloads prose; a locked work
  /// is an honest error, never a session prompt.
  Future<FanficStory> _fetchAo3(String id) async {
    bool locked(String html) =>
        html.contains('This work is only available to registered users') ||
        html.contains('Log in to view');
    bool prohibited(FanficStory story) {
      final bool minor =
          story.tags.contains('underage') ||
          story.tags.any(hasMinorSignal) ||
          hasMinorSignal(story.title, prose: true) ||
          hasMinorSignal(story.synopsis, prose: true);
      final bool sexual =
          story.tags.contains('underage') ||
          story.ratingValue >= 2 ||
          story.tags.any(hasSexualSignal) ||
          hasSexualSignal(story.title) ||
          hasSexualSignal(story.synopsis);
      return minor && sexual;
    }

    final List<String> routes = [];
    FanficStory? metadata;
    String? downloadUrl;
    bool sawLocked = false;

    Future<FanficStory?> attempt(
      String label,
      Future<String?> Function() fetch,
    ) async {
      final String? html = await fetch();
      if (html == null) {
        routes.add('$label=unavailable');
        return null;
      }
      if (locked(html)) {
        sawLocked = true;
        routes.add('$label=locked');
        return null;
      }
      downloadUrl ??= ao3DownloadHtmlUrl(html);
      final FanficStory story = ao3StoryFromHtml(html, id: id);
      if (prohibited(story)) {
        throw const FanficException(
          'That work is blocked by the hard prohibited-content '
          'rule (sexual content involving minors).',
        );
      }
      metadata ??= story;
      if (!story.hasChapterText) {
        routes.add('$label=metadata-only');
        return null;
      }
      routes.add('$label=text');
      // Download HTML can carry prose with thinner metadata:
      // keep the work page's title/author/tags/rating.
      final FanficStory base = metadata!;
      if (base.hasChapterText || identical(base, story)) return story;
      return base.copyWith(
        chapters: story.chapters,
        wordCount: base.wordCount > 0 ? base.wordCount : story.wordCount,
        clearContentNote: true,
      );
    }

    final String fullUrl =
        '${ao3WorkUrl(id)}?view_full_work=true&view_adult=true';
    FanficStory? story = await attempt(
      'full-http',
      () => _fetchPlainHtml(fullUrl, headers: ao3GuestHeaders),
    );
    if (story != null) return story;
    if (downloadUrl != null) {
      story = await attempt(
        'download-http',
        () => _fetchPlainHtml(downloadUrl!, headers: ao3GuestHeaders),
      );
      if (story != null) return story;
    }
    story = await attempt(
      'work-http',
      () => _fetchPlainHtml(
        '${ao3WorkUrl(id)}?view_adult=true',
        headers: ao3GuestHeaders,
      ),
    );
    if (story != null) return story;
    story = await attempt('full-webview', () => _fetchWebViewHtml(fullUrl));
    if (story != null) return story;
    if (downloadUrl != null) {
      story = await attempt(
        'download-webview',
        () => _fetchWebViewHtml(downloadUrl!),
      );
      if (story != null) return story;
    }

    if (metadata == null) {
      if (sawLocked) {
        throw const FanficException(
          'That Archive of Our Own work is locked to '
          'registered users. FluffyHoofs reads AO3 as guest '
          'only, so it cannot import it.',
        );
      }
      throw const FanficException(
        'Archive of Our Own did not answer (bot check or '
        'connection). Try again in a while; no AO3 session '
        'is needed for public works.',
      );
    }
    return metadata!.copyWith(
      contentNote:
          'Archive of Our Own did not serve chapter text '
          '(adult interstitial or locked work); chapters '
          'import as metadata + link. Update retries. '
          'Diagnostic: ${routes.join('; ')}.',
    );
  }

  /// Pixiv novel by id through the website ajax detail, with
  /// the saved Gallery session when present (R18 needs it;
  /// guest reads all-ages). Cookies go only to pixiv.net.
  Future<FanficStory> _fetchPixivNovel(String id) async {
    final Map<String, String>? stored = sessions.pixivHeaders;
    final Dio dio = Dio(
      BaseOptions(
        headers: {
          HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
          if (stored != null)
            for (final MapEntry<String, String> entry in stored.entries)
              if (entry.key.toLowerCase() == 'cookie') 'Cookie': entry.value,
        },
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    try {
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/novel/$id',
        queryParameters: {'lang': 'en'},
      );
      final FanficStory story = pixivNovelFanficStory(json);
      if (story.externalId.isEmpty || story.externalId == 'null') {
        throw const FanficException(
          'That Pixiv novel is unavailable (deleted, private, or '
          'R18 without sign-in).',
        );
      }
      return story;
    } on PixivException catch (error) {
      throw FanficException(
        sessions.pixivSignedIn
            ? error.message
            : '${error.message} Pixiv novels reuse your Gallery '
                  'session: sign in to Pixiv in Gallery once for '
                  'R18 (no second login is asked here).',
      );
    }
  }

  Future<FanficStory> _fetchMlpFictions(String url) async {
    final String? html = await _fetchHtml(url);
    if (html == null) {
      throw const FanficException(
        'MLP Fictions did not answer. It is a static guest '
        'archive; check the connection and try again.',
      );
    }
    return mlpFictionsStoryFromHtml(html, url: url);
  }

  /// FSE indexes SoFurry submissions: resolve through
  /// SoFurry first (same session, no duplicate), and only
  /// fall back to the FSE archive text when SoFurry no
  /// longer serves it.
  Future<FanficStory> _fetchFurrySearchEngine(String id, String input) async {
    try {
      return await _fetchSoFurry(id);
    } on FanficException {
      final String url = input.startsWith('http')
          ? input
          : 'https://fse.anthro.fr/stories/$id';
      final String? html = await _fetchHtml(url);
      if (html == null) rethrow;
      return furrySearchEngineStoryFromHtml(html, id: id, url: url);
    }
  }

  Future<FanficStory> _fetchFimfiction(int id) async {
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
    final Object? decoded;
    try {
      decoded = jsonDecode(response.data ?? '');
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
    FanficStory story = parseFimfictionStoryJson(decoded);
    if (story.sourceUrl.isEmpty) {
      story = FanficStory(
        externalId: story.externalId,
        title: story.title,
        author: story.author,
        authorUrl: story.authorUrl,
        sourceUrl: 'https://www.fimfiction.net/story/$id',
        rating: story.rating,
        ratingValue: story.ratingValue,
        status: story.status,
        synopsis: story.synopsis,
        description: story.description,
        coverUrl: story.coverUrl,
        wordCount: story.wordCount,
        tags: story.tags,
        chapters: story.chapters,
      );
    }
    // Tags + chapter text from the public HTML. Sequential on
    // purpose: one story, human-paced, no parallel hammering.
    final String? storyHtml = await _fetchHtml(story.sourceUrl);
    List<String> tags = story.tags;
    if (storyHtml != null) {
      tags = _mergeTags([tags, fimfictionTagsFromHtml(storyHtml)]);
    }
    final List<FanficChapterMeta> chapters = [];
    bool anyText = false;
    for (final FanficChapterMeta chapter in story.chapters) {
      List<JournalBlock> blocks = const [];
      final String download =
          'https://www.fimfiction.net/chapters/download/${chapter.externalId}/html';
      final String? downloadHtml = await _fetchHtml(download);
      if (downloadHtml != null) {
        blocks = fimfictionChapterBlocksFromHtml(downloadHtml);
      }
      if (blocks.isEmpty && chapter.link.isNotEmpty) {
        final String? chapterHtml = await _fetchHtml(chapter.link);
        if (chapterHtml != null) {
          blocks = fimfictionChapterBlocksFromHtml(chapterHtml);
        }
      }
      if (blocks.isNotEmpty) anyText = true;
      chapters.add(chapter.copyWith(blocks: blocks));
    }
    return story.copyWith(
      tags: tags,
      chapters: chapters,
      contentNote: anyText
          ? null
          : 'Fimfiction chapter text could not be fetched '
                '(Cloudflare refused the app transport); chapters '
                'import as metadata + link. Tags and metadata '
                'still import, and Update can retry the text.',
    );
  }

  /// Public HTML through plain HTTP, then the hidden WebView
  /// document reader (the real browser on the phone). Null
  /// when both refuse — never a fake body. A Cloudflare
  /// challenge served with HTTP 200 is a refusal, not a page:
  /// accepting it made Fimfiction search parse zero cards and
  /// report "No fanfics found" on the phone (2026-12-11).
  Future<String?> _fetchHtml(
    String url, {
    Map<String, String>? headers,
    bool retryChallenge = true,
  }) async =>
      await _fetchPlainHtml(url, headers: headers) ??
      await _fetchWebViewHtml(url, retryChallenge: retryChallenge);

  Future<String?> _fetchPlainHtml(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      final Response<String> response = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers:
              headers ??
              const {
                'Accept': 'text/html,application/xhtml+xml',
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
              },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
      final String body = response.data ?? '';
      final int status = response.statusCode ?? 200;
      if (status < 400 && body.isNotEmpty && !htmlIsBotChallenge(body)) {
        return body;
      }
    } on DioException {
      // Fall through to the WebView reader.
    }
    return null;
  }

  Future<String?> _fetchWebViewHtml(
    String url, {
    bool retryChallenge = true,
  }) async {
    final WebsiteDocumentReader? reader = websiteDocumentReader;
    if (reader == null) {
      _lastWebViewOutcome = 'unavailable';
      return null;
    }
    try {
      final Uri uri = Uri.parse(url);
      // Bounded total (§106): the reader already polls
      // past a managed challenge before reading, so a
      // search must resolve to results or an honest
      // error inside this budget, never spin forever.
      final String html = await reader(
        host: '${uri.scheme}://${uri.host}',
        url: url,
      ).timeout(const Duration(seconds: 30));
      if (html.isEmpty || htmlIsBotChallenge(html)) {
        if (!retryChallenge) {
          _lastWebViewOutcome = 'challenge';
          return null;
        }
        // First navigation may only solve the challenge;
        // the second lands on the real page (the clearance
        // the first one minted is live in the WebView).
        final String retry = await reader(
          host: '${uri.scheme}://${uri.host}',
          url: url,
        ).timeout(const Duration(seconds: 30));
        if (retry.isEmpty || htmlIsBotChallenge(retry)) {
          _lastWebViewOutcome = 'challenge';
          return null;
        }
        _lastWebViewOutcome = null;
        return retry;
      }
      _lastWebViewOutcome = null;
      return html;
    } on TimeoutException {
      _lastWebViewOutcome = 'timeout';
      return null;
    } on Object {
      _lastWebViewOutcome = 'error';
      return null;
    }
  }

  /// Safe one-token diagnostic for a failed DeviantArt route:
  /// status/error names and exception types only, never a
  /// token, cookie, URL or response body.
  static String _deviantArtRouteDiagnostic(Object error) {
    String clean(String? value) =>
        (value ?? '').replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    if (error is DeviantArtSessionExpiredException) {
      return 'session-expired';
    }
    if (error is DeviantArtException) {
      final String name = clean(error.error);
      final int? status = error.statusCode;
      if (status != null && name.isNotEmpty) return 'http-$status-$name';
      if (status != null) return 'http-$status';
      return name.isEmpty ? 'api-error' : name;
    }
    if (error is DioException) {
      final int? status = error.response?.statusCode;
      return status == null ? 'network-${error.type.name}' : 'http-$status';
    }
    return clean('${error.runtimeType}');
  }

  /// Served-HTML body fallback for DeviantArt literature:
  /// plain HTTP, then the WebView document reader (which can
  /// carry the website session). A plain-HTTP shell without
  /// a body must not block the WebView route. Returns
  /// [story] with real chapter blocks, or with [note] plus
  /// safe per-route diagnostics when no route serves a body.
  Future<FanficStory> _deviantArtHtmlFallback(
    FanficStory story,
    String url,
    String note, {
    List<String>? tags,
    String? synopsis,
    List<String>? diagnostics,
  }) async {
    final List<String> routes = diagnostics ?? <String>[];
    List<JournalBlock> blocks = const [];
    final String? plainHtml = await _fetchPlainHtml(url);
    if (plainHtml == null) {
      routes.add('page-http=unavailable');
    } else {
      blocks = deviantArtLiteratureBlocksFromHtml(plainHtml);
      routes.add(blocks.isEmpty ? 'page-http=no-body' : 'page-http=body');
    }
    if (blocks.isEmpty) {
      if (websiteDocumentReader == null) {
        routes.add('page-webview=unavailable');
      } else {
        final String? webViewHtml = await _fetchWebViewHtml(url);
        if (webViewHtml == null) {
          routes.add('page-webview=unavailable');
        } else {
          blocks = deviantArtLiteratureBlocksFromHtml(webViewHtml);
          routes.add(
            blocks.isEmpty ? 'page-webview=no-body' : 'page-webview=body',
          );
        }
      }
    }
    if (blocks.isEmpty) {
      return story.copyWith(
        tags: tags ?? story.tags,
        synopsis: synopsis ?? story.synopsis,
        contentNote: '$note Diagnostic: ${routes.join('; ')}.',
      );
    }
    final int words = _wordCountOfBlocks(blocks);
    return story.copyWith(
      tags: tags ?? story.tags,
      synopsis: synopsis ?? story.synopsis,
      wordCount: words,
      chapters: [story.chapters.first.copyWith(blocks: blocks, words: words)],
    );
  }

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
    FanficStory story = deviantArtFanficFromOEmbed(decoded, url: url);
    final DeviantArtSessionStore? store = sessions.deviantArt;
    final List<String> diagnostics = <String>[];
    if (store == null || !store.hasSession) {
      diagnostics.add('session=no');
      return _deviantArtHtmlFallback(
        story,
        url,
        'Chapter text needs the DeviantArt session already '
        'saved in Gallery (official API) or a page that '
        'serves its body. Without either this imports as '
        'metadata + link — no second login is asked here.',
        diagnostics: diagnostics,
      );
    }
    diagnostics.add('session=yes');
    try {
      final DeviantArtApiClient api = DeviantArtApiClient(
        dio: _dio,
        store: store,
      );
      final DeviantArtLink? parsed = parseDeviantArtLink(url);
      final int? numericId = parsed?.deviationId;
      final String username = parsed?.username ?? story.author;
      String? uuid = numericId == null
          ? null
          : deviantArtDeviationUuid(numericId);
      if (uuid == null && numericId != null && username.isNotEmpty) {
        uuid = await _resolveDeviantArtUuid(api, username, numericId, url);
      }
      diagnostics.add(uuid == null ? 'uuid=no' : 'uuid=yes');
      if (uuid == null) {
        return await _deviantArtHtmlFallback(
          story,
          url,
          'The saved DeviantArt session could not locate '
          'this deviation in the author gallery/journals/page and the '
          'page served no body; it imports as metadata + link.',
          diagnostics: diagnostics,
        );
      }
      registerDeviantArtDeviationUuid(numericId!, uuid);
      List<String> tags = story.tags;
      String synopsis = story.synopsis;
      List<JournalBlock> blocks = const [];
      // Each API route is independent: one refusing (e.g.
      // deviation/content on a mature literature piece)
      // must not stop the text_content route from running,
      // which is how a story stayed metadata-only even
      // though its body was served (2026-12-09).
      try {
        final List<Map<String, dynamic>> metadata = await api.deviationMetadata(
          [uuid],
        );
        if (metadata.isNotEmpty) {
          tags = _mergeTags([tags, _tagsFromPayload(metadata.first['tags'])]);
          final String description = _htmlToPlainText(
            metadata.first['description']?.toString(),
          );
          if (description.isNotEmpty) synopsis = description;
          blocks = deviantArtLiteratureBlocksFromPayload(metadata);
        }
        diagnostics.add(blocks.isEmpty ? 'metadata=no-body' : 'metadata=body');
      } on Object catch (error) {
        // Metadata is enrichment only; body routes follow.
        diagnostics.add('metadata=${_deviantArtRouteDiagnostic(error)}');
      }
      if (blocks.isEmpty) {
        try {
          final Map<String, dynamic> content = await api.deviationContent(uuid);
          blocks = deviantArtLiteratureBlocksFromPayload(content);
          diagnostics.add(blocks.isEmpty ? 'content=no-body' : 'content=body');
        } on Object catch (error) {
          // Fall through to the deviation object itself.
          diagnostics.add('content=${_deviantArtRouteDiagnostic(error)}');
        }
      }
      if (blocks.isEmpty) {
        // Literature bodies live in the deviation's
        // text_content editor document; deviation/content
        // can answer without html for them.
        try {
          final Map<String, dynamic> deviation = await api.deviation(uuid);
          blocks = deviantArtLiteratureBlocksFromPayload(deviation);
          diagnostics.add(
            blocks.isEmpty ? 'deviation=no-body' : 'deviation=body',
          );
        } on Object catch (error) {
          // Page HTML fallback below is the last route.
          diagnostics.add('deviation=${_deviantArtRouteDiagnostic(error)}');
        }
      }
      if (blocks.isEmpty) {
        return await _deviantArtHtmlFallback(
          story,
          url,
          'DeviantArt served no literature text for this '
          'deviation through the API or the page; it '
          'imports as metadata + link.',
          tags: tags,
          synopsis: cleanImportedDescription(synopsis),
          diagnostics: diagnostics,
        );
      }
      final int words = _wordCountOfBlocks(blocks);
      return story.copyWith(
        tags: tags,
        synopsis: cleanImportedDescription(synopsis),
        wordCount: words,
        chapters: [story.chapters.first.copyWith(blocks: blocks, words: words)],
      );
    } on Object catch (error) {
      diagnostics.add('api=${_deviantArtRouteDiagnostic(error)}');
      return _deviantArtHtmlFallback(
        story,
        url,
        'DeviantArt text could not be fetched with the '
        'saved Gallery session or the page; it '
        'imports as metadata + link.',
        diagnostics: diagnostics,
      );
    } finally {
      await sessions.flush?.call();
    }
  }

  /// Numeric deviation id → API UUID by walking the author's
  /// gallery (the official API has no direct lookup). Bounded
  /// and sequential; null when not found within the bound.
  Future<String?> _resolveDeviantArtUuid(
    DeviantArtApiClient api,
    String username,
    int numericId,
    String url,
  ) => api.resolveDeviationUuid(
    username: username,
    numericId: numericId,
    canonicalUrl: url,
  );

  Future<FanficStory> _fetchSoFurry(String submissionId) async {
    SoFurrySession? session;
    final SoFurrySessionStore? store = sessions.soFurry;
    if (store != null && store.hasSession) {
      try {
        session = await SoFurryApiClient(
          dio: _dio,
          store: store,
        ).ensureFreshSession();
      } on Object {
        session = store.session;
      }
    }
    // Auth matrix (never mixed): PAT/OAuth Bearer only to
    // api.sofurry.com, website-session cookies only to the
    // sofurry.com web routes. The old code sent the .data web
    // route with preferSession, where the Bearer is (rightly)
    // never attached — a PAT-only identity therefore imported
    // Adult Writing as a guest and failed as "unavailable with
    // the saved Gallery session" (phone evidence 2026-12-08).
    final bool hasCookie = sessions.soFurryHasWebsiteSession;
    Map<String, dynamic>? submission;
    String? htmlFallback;
    Future<void> attempt(
      String url, {
      bool preferSession = false,
      bool withCookie = false,
    }) async {
      if (submission != null) return;
      try {
        final Object? payload = await soFurryJsonGet(
          _dio,
          url,
          session: session,
          preferSession: preferSession,
          websiteCookie: withCookie ? sessions.soFurryWebsiteCookie : null,
        );
        submission = soFurrySubmissionFromPayload(
          payload,
          submissionId: submissionId,
        );
        if (submission == null && payload is Map) {
          final Map<String, dynamic> map = Map<String, dynamic>.from(payload);
          final Map<String, dynamic> data = map['data'] is Map
              ? Map<String, dynamic>.from(map['data'] as Map)
              : map;
          if (data['title'] != null ||
              data['author'] != null ||
              data['rating'] != null) {
            submission = data;
          }
        }
        if (submission == null && payload is String && payload.contains('<')) {
          htmlFallback = payload;
        }
      } on SoFurryException {
        // Sequential fallback chain; the final error below is
        // the readable one.
      }
    }

    try {
      // 1. Website session on the web route: the route that
      //    actually serves Adult Writing to the account.
      if (hasCookie) {
        await attempt(
          '$soFurryBaseUrl/s/$submissionId.data',
          preferSession: true,
          withCookie: true,
        );
      }
      // 2. PAT/OAuth Bearer on API routes only.
      if (session != null) {
        for (final String route in [
          '/api/submissions/$submissionId',
          '/api/submission/$submissionId',
          '/api/s/$submissionId',
          '/s/$submissionId.data',
        ]) {
          await attempt('$soFurryApiBase$route', preferSession: true);
          if (submission != null) break;
        }
      }
      // 3. Web page itself with the website session (embedded
      //    payload / metadata), then guest .data.
      if (submission == null && hasCookie) {
        await attempt(
          '$soFurryBaseUrl/s/$submissionId',
          preferSession: true,
          withCookie: true,
        );
      }
      if (submission == null) {
        await attempt('$soFurryBaseUrl/s/$submissionId.data');
      }
    } finally {
      await sessions.flush?.call();
    }
    if (submission != null) {
      // Writing text may live in content files (displayUrl
      // .txt/.html) instead of inline fields. Fetch those
      // files with the same auth matrix (cookie only to
      // sofurry/www, Bearer only to api.sofurry.com, never
      // mixed) and inline them before building chapters.
      // Download-gated files are not dodged: only the
      // displayUrl the payload itself served is read.
      final Object? rawContent = submission!['content'];
      if (rawContent is List) {
        for (final Object? raw in rawContent) {
          if (raw is! Map) continue;
          final Map<String, dynamic> file = Map<String, dynamic>.from(raw);
          final bool hasInline = const [
            'text',
            'body',
            'content',
            'html',
          ].any((k) => (file[k]?.toString().trim() ?? '').isNotEmpty);
          if (hasInline) continue;
          final String ext = (file['extension']?.toString() ?? '')
              .toLowerCase();
          final String? displayUrl =
              file['displayUrl']?.toString() ?? file['url']?.toString();
          if (displayUrl == null ||
              displayUrl.isEmpty ||
              !(ext == 'txt' || ext == 'html' || ext == 'htm')) {
            continue;
          }
          try {
            final Object? textPayload = await soFurryJsonGet(
              _dio,
              displayUrl.startsWith('http')
                  ? displayUrl
                  : '$soFurryBaseUrl$displayUrl',
              session: session,
              preferSession: true,
              websiteCookie: hasCookie ? sessions.soFurryWebsiteCookie : null,
            );
            if (textPayload is String && textPayload.trim().isNotEmpty) {
              file['text'] = textPayload;
              raw['text'] = textPayload;
            }
          } on Object {
            // Metadata import below still carries title/author.
          }
        }
      }
      return soFurryFanficFromSubmission(
        submission!,
        submissionId: submissionId,
      );
    }
    if (htmlFallback != null) {
      final FanficStory? fromHtml = soFurryFanficFromHtml(
        htmlFallback!,
        submissionId: submissionId,
      );
      if (fromHtml != null) return fromHtml;
    }
    throw FanficException(
      !hasCookie
          ? 'That SoFurry submission could not be read'
                '${session == null ? ' as a guest' : ' with the PAT/OAuth session alone'} '
                '(deleted, private, or Adult). Adult Writing '
                'needs the website session: open the SoFurry '
                'account in Gallery (Edit account) and use '
                '"Sign in on the website", then import again. '
                'The PAT/OAuth Bearer is only sent to the '
                'SoFurry API and cannot read the web '
                'submission page.'
          : 'That SoFurry submission could not be read with '
                'your connected website session (deleted, '
                'private, Adult content this account cannot '
                'see, or a page shape the app could not '
                'parse). Open it on SoFurry to check; if it '
                'loads there, the session itself is fine.',
    );
  }

  /// Searches fanfics by title, author or tag across
  /// [sources]. Each source answers or fails independently;
  /// the query is translated per source
  /// ([fanficSearchQueryForSource]) and prohibited
  /// sexual-minor results (§85) never surface.
  ///
  /// - Fimfiction: public search HTML (guest; no session is
  ///   created). Cloudflare refusal is reported per source.
  /// - DeviantArt: official-API Literature-category search
  ///   when the saved Gallery OAuth session exists; guest RSS
  ///   (no category scope) filtered to text deviations across
  ///   several pages otherwise. Neither matches the website
  ///   4.7k-result relevance search exactly.
  /// - SoFurry: browse/search transport filtered to Writing,
  ///   reusing the saved Gallery session so Adult follows the
  ///   account.
  Future<FanficSearchPage> search(
    String query, {
    Set<String> sources = fanficSearchSources,
    int page = 1,
  }) async {
    final String text = query.trim();
    if (text.isEmpty) return const FanficSearchPage();
    final List<FanficSearchResult> results = [];
    final Map<String, String> errors = {};
    bool hasMore = false;

    Future<void> run(
      String source,
      Future<({List<FanficSearchResult> results, bool hasMore})> Function()
      task,
    ) async {
      if (!sources.contains(source)) return;
      try {
        final result = await task();
        results.addAll(result.results);
        hasMore = hasMore || result.hasMore;
      } on Object catch (error) {
        errors[source] = error is FanficException
            ? error.message
            : error.toString();
      }
    }

    String forSource(String source) => fanficSearchQueryForSource(source, text);
    await run(
      fimfictionSource,
      () => _searchFimfiction(forSource(fimfictionSource), page),
    );
    await run(
      deviantArtSource,
      () => _searchDeviantArt(forSource(deviantArtSource), page),
    );
    await run(
      soFurrySource,
      () => _searchSoFurry(forSource(soFurrySource), page),
    );
    await run(
      furAffinitySource,
      () => _searchFurAffinity(forSource(furAffinitySource), page),
    );
    await run(
      wildDreamSource,
      () => _searchWildDream(forSource(wildDreamSource), page),
    );
    await run(
      furrySearchEngineSource,
      () => _searchFurrySearchEngine(forSource(furrySearchEngineSource), page),
    );
    await run(mlpFictionsSource, () => _searchMlpFictions(text, page));
    await run(ao3Source, () => _searchAo3(forSource(ao3Source), page));
    await run(iwiftpSource, () => _searchIwiftp(text, page));
    await run(linpxSource, () => _searchLinpx(text, page));
    await run(pixivSource, () => _searchPixivNovels(text, page));
    await run(inkbunnySource, () => _searchInkbunnyWriting(text, page));
    await run(weasylSource, () => _searchWeasylWriting(text, page));
    // §267: user-declared fanfic JSON sources join search.
    await JsonSourceSpecs.instance.load();
    for (final JsonSourceSpec spec in JsonSourceSpecs.instance.ofKind(
      JsonSourceKind.fanfic,
    )) {
      await run(jsonFanficSourceKey(spec), () => _searchJsonFanfic(spec, text));
    }
    results.removeWhere(fanficResultIsProhibited);
    // FSE and SoFurry can return the same submission: keep
    // the SoFurry result (cover/rating) and drop the dupe.
    final Set<String> soFurryIds = {
      for (final FanficSearchResult result in results)
        if (result.source == soFurrySource) result.externalId,
    };
    results.removeWhere(
      (result) =>
          result.source == furrySearchEngineSource &&
          soFurryIds.contains(result.externalId),
    );
    return FanficSearchPage(results: results, errors: errors, hasMore: hasMore);
  }

  InkbunnyGuestSession get _inkbunnySession => InkbunnyGuestSession(
    _dio,
    sid: inkbunnySidFromHeaders(sessions.inkbunnyHeaders),
    userId: inkbunnyUserIdFromHeaders(sessions.inkbunnyHeaders),
  );

  /// §1282 Inkbunny Writing import by submission id.
  Future<FanficStory> _fetchInkbunnyWriting(String id) async {
    final int? parsed = int.tryParse(id);
    if (parsed == null) {
      throw const FanficException('That Inkbunny link has no submission id.');
    }
    try {
      final List<Post> posts = await inkbunnySubmissionPosts(
        _inkbunnySession,
        parsed,
      );
      final Post post = posts.first;
      if (post.ext != 'txt') {
        throw const FanficException(
          'That Inkbunny submission is not Writing; '
          'open it in Gallery instead.',
        );
      }
      if (postIsProhibited(host: inkbunnyBaseUrl, post: post)) {
        throw const FanficException(
          'That Inkbunny writing is blocked by the '
          'prohibited-content rule.',
        );
      }
      return inkbunnyWritingStory(post);
    } on FanficException {
      rethrow;
    } on Object catch (error) {
      throw FanficException('Inkbunny writing could not be read: $error');
    }
  }

  /// §1282 Inkbunny Writing search (type 12 only), enriched
  /// keywords before painting; prohibited rows never surface.
  Future<({List<FanficSearchResult> results, bool hasMore})>
  _searchInkbunnyWriting(String query, int page) async {
    try {
      final InkbunnySearchPage result = await inkbunnySearchPage(
        _inkbunnySession,
        InkbunnySearchQuery(
          kind: InkbunnyQueryKind.list,
          text: query,
          types: const [12],
        ),
        page: page,
        limit: 30,
      );
      final List<FanficSearchResult> results = [
        for (final Post post in result.posts)
          if (!postIsProhibited(host: inkbunnyBaseUrl, post: post))
            if (inkbunnyWritingSearchResult(post) case final r?) r,
      ];
      return (results: results, hasMore: page < result.pagesCount);
    } on Object catch (error) {
      throw FanficException('Inkbunny search did not answer: $error');
    }
  }

  String? get _weasylApiKey =>
      weasylApiKeyForIdentity(sessions.weasylUsername, sessions.weasylHeaders);

  /// §1283 Weasyl literary import by submission id. The
  /// document file (txt/md) is read when the API serves it;
  /// otherwise the description body carries the text, and an
  /// empty body imports as honest metadata + link.
  Future<FanficStory> _fetchWeasylWriting(String id) async {
    final int? parsed = int.tryParse(id);
    if (parsed == null) {
      throw const FanficException('That Weasyl link has no submission id.');
    }
    try {
      final Post post = await weasylSubmission(
        _dio,
        parsed,
        apiKey: _weasylApiKey,
      );
      if (post.ext != 'txt') {
        throw const FanficException(
          'That Weasyl submission is not literary writing; '
          'open it in Gallery instead.',
        );
      }
      if (postIsProhibited(host: weasylBaseUrl, post: post)) {
        throw const FanficException(
          'That Weasyl writing is blocked by the '
          'prohibited-content rule.',
        );
      }
      String? documentText;
      final String? file = post.file;
      if (file != null &&
          file.startsWith('http') &&
          RegExp(r'\.(txt|md)(\?|$)').hasMatch(file.toLowerCase())) {
        try {
          final Response<String> response = await _dio.get<String>(
            file,
            options: Options(
              responseType: ResponseType.plain,
              sendTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ),
          );
          if ((response.statusCode ?? 200) < 400) {
            documentText = response.data;
          }
        } on Object {
          documentText = null;
        }
      }
      return weasylWritingStory(post, documentText: documentText);
    } on FanficException {
      rethrow;
    } on Object catch (error) {
      throw FanficException('Weasyl writing could not be read: $error');
    }
  }

  /// §1283 Weasyl literary search: public web search (§257)
  /// enriched through the official API, filtered to literary
  /// before painting; prohibited rows never surface. The
  /// site cursor is walked for [page] (bounded), since the
  /// web search has no page number.
  Future<({List<FanficSearchResult> results, bool hasMore})>
  _searchWeasylWriting(String query, int page) async {
    try {
      int? nextId;
      WeasylSearchPage? current;
      for (int walk = 1; walk <= page.clamp(1, 10); walk++) {
        current = await weasylWebSearch(
          _dio,
          query,
          nextId: nextId,
          apiKey: _weasylApiKey,
        );
        nextId = current.nextId;
        if (nextId == null && walk < page) break;
      }
      final List<FanficSearchResult> results = [
        for (final Post post in current?.posts ?? const <Post>[])
          if (!postIsProhibited(host: weasylBaseUrl, post: post))
            if (weasylWritingSearchResult(post) case final r?) r,
      ];
      return (results: results, hasMore: nextId != null);
    } on Object catch (error) {
      throw FanficException('Weasyl search did not answer: $error');
    }
  }

  /// §1282 Pixiv novel search, same ajax route Gallery
  /// Reading uses; saved session seeded by pixivAjaxGet
  /// headers, guest reads all-ages.
  Future<({List<FanficSearchResult> results, bool hasMore})> _searchPixivNovels(
    String query,
    int page,
  ) async {
    try {
      final Map<String, String>? stored = sessions.pixivHeaders;
      final Dio dio = Dio(
        BaseOptions(
          headers: {
            HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
            if (stored != null)
              for (final MapEntry<String, String> entry in stored.entries)
                if (entry.key.toLowerCase() == 'cookie') 'Cookie': entry.value,
          },
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/search/novels/${Uri.encodeComponent(query)}',
        queryParameters: {
          'word': query,
          'order': 'date_d',
          'mode': 'all',
          'p': page,
          's_mode': 's_tag',
          'lang': 'en',
        },
      );
      final Map<String, dynamic> novel =
          (json['body'] is Map && (json['body'] as Map)['novel'] is Map)
          ? ((json['body'] as Map)['novel'] as Map).map(
              (k, v) => MapEntry(k.toString(), v),
            )
          : const {};
      final List<dynamic> data = novel['data'] is List
          ? novel['data'] as List
          : const [];
      final int total = int.tryParse('${novel['total'] ?? ''}') ?? data.length;
      final List<FanficSearchResult> results = [
        for (final Object? item in data)
          if (pixivNovelSearchResult(item) case final r?) r,
      ];
      return (
        results: results,
        hasMore: data.isNotEmpty && page * data.length < total,
      );
    } on Object catch (error) {
      throw FanficException(
        error is PixivException
            ? error.message
            : 'Pixiv novel search did not answer: $error',
      );
    }
  }

  /// §1218 Linpx guest detail: full tags + chapter text.
  /// §1342: the HAR (linpx-open-writing) detail route is
  /// /pixiv/novel/<id> — the /cache suffix §1218 used is
  /// in no capture and answered a payload without title
  /// or content, so every import landed as the metadata-
  /// only placeholder Okami captured. Log names
  /// leg/outcome/text presence only, never content.
  Future<FanficStory> _fetchLinpx(String id) async {
    // §1375: Okami Android search ok, detail 428. The
    // HAR detail request carries X-Linpx-Version (and a
    // frontend token we never embed from a capture);
    // without the version precondition the API answers
    // 428. Send the HAR shape minus the token, and on
    // 428/403 fall back to the public /cache detail
    // (the same public cache family search already
    // reads ok), accepting it only with chapter text.
    final Map<String, String> headers = {
      'Referer': 'https://linpx.ink/pixiv/novel/$id',
      'Origin': 'https://linpx.ink',
      'X-Linpx-Version': '1.0',
    };
    Object? lastError;
    FanficStory? cacheStory;
    for (final String variant in const ['detail', 'cache']) {
      try {
        final Response<String> response = await _dio.get<String>(
          variant == 'detail'
              ? 'https://api.linpx.ink/pixiv/novel/$id'
              : 'https://api.linpx.ink/pixiv/novel/$id/cache',
          options: Options(
            responseType: ResponseType.plain,
            headers: headers,
            sendTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 15),
          ),
        );
        final Object? decoded = jsonDecode(response.data ?? '');
        if (decoded is! Map<String, dynamic>) {
          throw const FanficException(
            'Linpx did not return that novel as guest.',
          );
        }
        final FanficStory story = linpxStoryFromJson(decoded, fallbackId: id);
        if (!story.hasChapterText) {
          // §1383: cache text=absent is not success; keep
          // metadata for hard-block/merge, then hidden leg.
          cacheStory ??= story;
          lastError = 'empty';
          _linpxLogger.info(
            'Linpx leg=detail outcome=ok variant=$variant '
            'text=absent',
          );
          continue;
        }
        _linpxLogger.info(
          'Linpx leg=detail outcome=ok variant=$variant '
          'text=present',
        );
        return story;
      } on FanficException {
        rethrow;
      } on DioException catch (error) {
        lastError = error;
        _linpxLogger.info(
          'Linpx leg=detail outcome=failed variant=$variant '
          'status=${error.response?.statusCode}',
        );
        final int? status = error.response?.statusCode;
        if (variant == 'detail' && (status == 428 || status == 403)) {
          continue;
        }
        break;
      }
    }
    // §1383 hidden leg on novel page (site mints token).
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    if (runner != null) {
      try {
        final String raw = await runner(
          pageUrl: 'https://linpx.ink/pixiv/novel/$id',
          script: linpxHiddenDetailScript(id),
          waitForLoad: true,
          timeout: const Duration(seconds: 45),
        ).timeout(const Duration(seconds: 60));
        final Object? envelope = jsonDecode(raw);
        if (envelope is Map<String, dynamic>) {
          final String kind = '${envelope['kind'] ?? 'none'}';
          final Object? status = envelope['status'];
          if (kind == 'api' && envelope['body'] is String) {
            final Object? decoded = jsonDecode(envelope['body'] as String);
            if (decoded is Map<String, dynamic>) {
              final FanficStory story = linpxStoryFromJson(
                decoded,
                fallbackId: id,
              );
              _linpxLogger.info(
                'Linpx leg=detail outcome=ok variant=hidden-api '
                'status=$status '
                'text=${story.hasChapterText ? 'present' : 'absent'} '
                'cover=${story.coverUrl == null ? 'absent' : 'present'}',
              );
              if (story.hasChapterText) return story;
              cacheStory ??= story;
            }
          } else if (kind == 'dom' &&
              envelope['text'] is String &&
              cacheStory != null) {
            FanficStory story = linpxStoryWithReaderText(
              cacheStory,
              envelope['text'] as String,
            );
            if (envelope['meta'] is Map<String, dynamic>) {
              story = linpxStoryWithDomMeta(
                story,
                envelope['meta'] as Map<String, dynamic>,
              );
            }
            _linpxLogger.info(
              'Linpx leg=detail outcome=ok variant=hidden-dom '
              'status=$status '
              'text=${story.hasChapterText ? 'present' : 'absent'}',
            );
            if (story.hasChapterText) return story;
          } else {
            _linpxLogger.info(
              'Linpx leg=detail outcome=failed variant=hidden '
              'kind=$kind status=$status',
            );
          }
        }
      } on FanficException {
        rethrow;
      } on Object catch (error) {
        _linpxLogger.info(
          'Linpx leg=detail outcome=${hiddenSessionFailureOutcome(error)} '
          'variant=hidden',
        );
      }
    } else {
      _linpxLogger.info(
        'Linpx leg=detail outcome=failed variant=hidden kind=no-runner',
      );
    }
    if (cacheStory != null) return cacheStory;
    throw FanficException(
      'Linpx did not answer '
      '(${lastError is DioException ? (lastError.response?.statusCode ?? lastError.type.name) : lastError}).',
    );
  }

  /// §1218 Linpx guest search (novel/tag keyword).
  /// Prohibited rows never surface.
  /// §1452: a 200 official-notice placeholder (token
  /// precondition unmet) is failure, not results — it
  /// falls to the hidden leg like 428/403 §1438.
  Future<({List<FanficSearchResult> results, bool hasMore})> _searchLinpx(
    String query,
    int page,
  ) async {
    Future<({List<FanficSearchResult> results, bool hasMore})?> hidden() async {
      final WebsitePageScriptRunner? runner = websitePageScriptRunner;
      if (runner == null) return null;
      try {
        final String raw = await runner(
          pageUrl: 'https://linpx.ink/',
          script: linpxHiddenSearchScript(query, page),
          waitForLoad: true,
          timeout: const Duration(seconds: 45),
        ).timeout(const Duration(seconds: 60));
        final Object? envelope = jsonDecode(raw);
        if (envelope is Map<String, dynamic> &&
            envelope['kind'] == 'api' &&
            envelope['body'] is String) {
          final page0 = linpxSearchPageFromJson(
            linpxDecodeBody(envelope['body'] as String),
          );
          if (!page0.notice) {
            _linpxLogger.info(
              'Linpx leg=search outcome=ok variant=hidden '
              'page=$page results=${page0.results.length}',
            );
            return (results: page0.results, hasMore: page * 30 < page0.total);
          }
        }
        _linpxLogger.info(
          'Linpx leg=search outcome=failed variant=hidden '
          'kind=${envelope is Map ? envelope['kind'] : 'none'}',
        );
      } on Object catch (hiddenError) {
        _linpxLogger.info(
          'Linpx leg=search '
          'outcome=${hiddenSessionFailureOutcome(hiddenError)} '
          'variant=hidden',
        );
      }
      return null;
    }

    try {
      final Response<String> response = await _dio.get<String>(
        'https://api.linpx.ink/pixiv/search/novel/'
        '${Uri.encodeComponent(query)}/cache',
        queryParameters: {'page': page},
        options: Options(
          responseType: ResponseType.plain,
          headers: const {
            'Referer': 'https://linpx.ink/',
            'Origin': 'https://linpx.ink',
            'X-Linpx-Version': '1.0',
          },
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      final page0 = linpxSearchPageFromJson(
        linpxDecodeBody(response.data ?? ''),
      );
      if (page0.notice) {
        _linpxLogger.info('Linpx leg=search outcome=notice page=$page');
        final result = await hidden();
        if (result != null) return result;
        throw const FanficException(
          'Linpx search served only its official notice; '
          'try again in a moment.',
        );
      }
      _linpxLogger.info(
        'Linpx leg=search outcome=ok page=$page '
        'results=${page0.results.length}',
      );
      return (results: page0.results, hasMore: page * 30 < page0.total);
    } on FanficException {
      rethrow;
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      _linpxLogger.info('Linpx leg=search outcome=failed status=$status');
      if (status == 428 || status == 403) {
        final result = await hidden();
        if (result != null) return result;
      }
      throw FanficException(
        'Linpx search did not answer '
        '(${status ?? error.type.name}).',
      );
    }
  }

  /// §679 IWIFTP Fiction search: the archive ~search API,
  /// text/PDF/ebook/comic files only, NSFW-marked (adult
  /// archive). Folder path rides as synopsis/tags.
  Future<({List<FanficSearchResult> results, bool hasMore})> _searchIwiftp(
    String query,
    int page,
  ) async {
    try {
      final result = await searchIwiftpFiles(
        _dio,
        query,
        offset: (page - 1) * 100,
        limit: 100,
        filesOnly: true,
      );
      final List<FanficSearchResult> results = [
        for (final FileListingEntry entry in result.entries)
          if (fileEntryFitsFiction(entry))
            FanficSearchResult(
              source: iwiftpSource,
              externalId: entry.url,
              url: entry.url,
              title: entry.name,
              rating: 'Adult',
              nsfw: true,
              synopsis: entry.parentPath,
              tags: [
                'iwiftp',
                if (entry.extension.isNotEmpty) entry.extension,
                for (final String segment in entry.parentPath.split('/'))
                  if (segment.trim().isNotEmpty)
                    segment.trim().toLowerCase().replaceAll(
                      RegExp(r'\s+'),
                      '_',
                    ),
              ],
            ),
      ];
      return (results: results, hasMore: page * 100 < result.total);
    } on FileListingException catch (e) {
      throw FanficException(e.message);
    } on DioException catch (e) {
      throw FanficException(
        'IWIFTP search did not answer'
        '${e.response?.statusCode == null ? '' : ' (HTTP ${e.response!.statusCode})'}.',
      );
    }
  }

  /// §679 IWIFTP file import: txt/md/html read as chapter
  /// text in the shared reader; EPUB parses through the
  /// book importer; PDF attaches and opens externally
  /// (same as a picked PDF); doc/mobi/comic archives
  /// import as honest metadata + original link.
  Future<FanficStory> _fetchIwiftpFile(String url) async {
    final Uri uri = Uri.parse(url);
    final String name = uri.pathSegments.isEmpty
        ? 'IWIFTP file'
        : Uri.decodeComponent(uri.pathSegments.last);
    final String ext = fileEntryExtension(name);
    final String parent = uri.pathSegments.length > 1
        ? uri.pathSegments.sublist(0, uri.pathSegments.length - 1).join('/')
        : '';
    FanficStory story({
      required List<FanficChapterMeta> chapters,
      String? contentNote,
      int wordCount = 0,
    }) => FanficStory(
      externalId: url,
      title: name,
      source: iwiftpSource,
      sourceUrl: url,
      rating: 'Adult',
      ratingValue: 2,
      synopsis: parent,
      description: parent,
      wordCount: wordCount,
      tags: ['iwiftp', if (ext.isNotEmpty) ext],
      chapters: chapters,
      contentNote: contentNote,
      nsfwOverride: true,
    );
    try {
      if (ext == 'epub') {
        final Response<List<int>> response = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final bytes = response.data;
        if (bytes == null || bytes.isEmpty) {
          throw const FanficException('IWIFTP sent an empty EPUB file.');
        }
        final EpubBook book = parseEpub(
          Uint8List.fromList(bytes),
          fallbackTitle: name,
        );
        final FanficStory imported = epubFanficStory(
          book,
          storedName: await storeBookFile(Uint8List.fromList(bytes), name),
        );
        return story(
          chapters: imported.chapters,
          wordCount: imported.wordCount,
        );
      }
      if (ext == 'pdf') {
        final Response<List<int>> response = await _dio.get<List<int>>(
          url,
          options: Options(responseType: ResponseType.bytes),
        );
        final bytes = response.data;
        if (bytes == null || bytes.isEmpty) {
          throw const FanficException('IWIFTP sent an empty PDF file.');
        }
        final String stored = await storeBookFile(
          Uint8List.fromList(bytes),
          name,
        );
        return pdfFanficStory(
          title: name,
          storedName: stored,
        ).copyWith(synopsis: parent, nsfw: true);
      }
      if (ext == 'txt' || ext == 'md' || ext == 'html' || ext == 'htm') {
        final Response<String> response = await _dio.get<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        );
        String text = response.data ?? '';
        if (ext == 'html' || ext == 'htm') {
          text = html_parser.parse(text).body?.text ?? text;
        }
        final List<String> paragraphs = text
            .split(RegExp(r'\n\s*\n'))
            .map((p) => p.trim())
            .where((p) => p.isNotEmpty)
            .toList();
        if (paragraphs.isEmpty) {
          throw const FanficException('That IWIFTP text file is empty.');
        }
        return story(
          wordCount: text.split(RegExp(r'\s+')).length,
          chapters: [
            FanficChapterMeta(
              externalId: url,
              title: name,
              link: url,
              words: text.split(RegExp(r'\s+')).length,
              blocks: [
                for (final String paragraph in paragraphs)
                  JournalBlock.text(paragraph),
              ],
            ),
          ],
        );
      }
    } on FanficException {
      rethrow;
    } on BookImportException catch (e) {
      throw FanficException(e.message);
    } on DioException catch (e) {
      throw FanficException(
        'IWIFTP did not send that file'
        '${e.response?.statusCode == null ? '' : ' (HTTP ${e.response!.statusCode})'}.',
      );
    }
    return story(
      contentNote:
          'This .$ext file is not rendered inside the app; '
          'open the original IWIFTP file to read it.',
      chapters: [FanficChapterMeta(externalId: url, title: name, link: url)],
    );
  }

  /// §267: stories.json items, local title/author/tag search.
  Future<List<Map<String, Object?>>> _jsonFanficItems(
    JsonSourceSpec spec,
  ) async {
    try {
      final Response<String> response = await _dio.get<String>(
        spec.jsonUrl,
        options: Options(responseType: ResponseType.plain),
      );
      return jsonSourceItems(response.data ?? '');
    } on DioException catch (error) {
      throw FanficException(
        error.response?.statusCode == null
            ? 'Could not reach ${spec.name}.'
            : '${spec.name} answered with HTTP '
                  '${error.response!.statusCode}.',
      );
    } on Object {
      throw FanficException('${spec.name} did not answer with JSON.');
    }
  }

  bool _jsonFanficNsfw(Map<String, Object?> item) {
    final String rating = jsonSourceText(item, const ['rating']).toLowerCase();
    return item['nsfw'] == true ||
        rating.contains('mature') ||
        rating.contains('adult') ||
        rating == 'explicit' ||
        jsonSourceTags(item).contains('nsfw');
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchJsonFanfic(
    JsonSourceSpec spec,
    String query,
  ) async {
    final List<Map<String, Object?>> items = await _jsonFanficItems(spec);
    final Uri base = Uri.parse(spec.jsonUrl);
    return (
      results: [
        for (final Map<String, Object?> item in items)
          if (jsonSourceItemMatches(item, query))
            FanficSearchResult(
              source: jsonFanficSourceKey(spec),
              externalId: jsonSourceText(item, const ['id']),
              url: spec.detailUrlFor(jsonSourceText(item, const ['id'])),
              title: jsonSourceText(item, const ['title', 'name']),
              author: jsonSourceText(item, const ['author', 'creator']),
              coverUrl: () {
                final String cover = jsonSourceText(item, const [
                  'cover',
                  'image',
                  'thumbnail',
                ]);
                return cover.isEmpty ? null : base.resolve(cover).toString();
              }(),
              rating: jsonSourceText(item, const ['rating']),
              nsfw: _jsonFanficNsfw(item),
              status: jsonSourceText(item, const ['status']),
              synopsis: jsonSourceDescriptionText(item, const [
                'synopsis',
                'description',
                'summary',
              ], base: spec.jsonUrl),
              tags: [
                for (final String tag in jsonSourceTags(item))
                  tag.replaceAll(' ', '_').toLowerCase(),
              ],
            ),
      ].where((result) => result.externalId.isNotEmpty).toList(),
      hasMore: false,
    );
  }

  Future<FanficStory> _fetchJsonFanfic(JsonSourceSpec spec, String id) async {
    final List<Map<String, Object?>> items = await _jsonFanficItems(spec);
    for (final Map<String, Object?> item in items) {
      if (jsonSourceText(item, const ['id']) != id) continue;
      final Uri base = Uri.parse(spec.jsonUrl);
      final String cover = jsonSourceText(item, const [
        'cover',
        'image',
        'thumbnail',
      ]);
      final List<FanficChapterMeta> chapters = [];
      final Object? rawChapters = item['chapters'];
      if (rawChapters is List) {
        for (final Object? raw in rawChapters) {
          if (raw is! Map) continue;
          final Map<String, Object?> chapter = raw.map(
            (k, v) => MapEntry('$k', v),
          );
          final String html = jsonSourceText(chapter, const ['html']);
          final String text = jsonSourceText(chapter, const [
            'text',
            'content',
          ]);
          chapters.add(
            FanficChapterMeta(
              externalId: jsonSourceText(chapter, const ['id']),
              title: jsonSourceText(chapter, const ['title', 'name']),
              words: (chapter['words'] as num?)?.toInt() ?? 0,
              link: spec.detailUrlFor(id),
              blocks: html.isNotEmpty
                  ? wikiArticleBlocksFromHtml(
                      html,
                      baseUrl: spec.detailUrlFor(id),
                    )
                  : [
                      for (final String paragraph in text.split(
                        RegExp(r'\n\s*\n'),
                      ))
                        if (paragraph.trim().isNotEmpty)
                          JournalBlock.text(paragraph.trim()),
                    ],
            ),
          );
        }
      }
      return FanficStory(
        externalId: id,
        title: jsonSourceText(item, const ['title', 'name']),
        author: jsonSourceText(item, const ['author', 'creator']),
        authorUrl: jsonSourceText(item, const ['authorUrl']).isEmpty
            ? null
            : jsonSourceText(item, const ['authorUrl']),
        source: jsonFanficSourceKey(spec),
        sourceUrl: spec.detailUrlFor(id),
        rating: jsonSourceText(item, const ['rating']),
        status: jsonSourceText(item, const ['status']),
        synopsis: jsonSourceDescriptionText(item, const [
          'synopsis',
          'description',
          'summary',
        ], base: spec.jsonUrl),
        coverUrl: cover.isEmpty ? null : base.resolve(cover).toString(),
        tags: [
          for (final String tag in jsonSourceTags(item))
            tag.replaceAll(' ', '_').toLowerCase(),
        ],
        chapters: chapters,
        nsfwOverride: _jsonFanficNsfw(item),
      );
    }
    throw FanficException('${spec.name} has no story "$id".');
  }

  /// AO3 works search (§216): the site's own guest
  /// `work_search[query]`, 20 blurbs per page, `page=N`
  /// pagination. An unrecognised page is a legible error,
  /// never an honest-looking empty.
  Future<({List<FanficSearchResult> results, bool hasMore})> _searchAo3(
    String query,
    int page,
  ) async {
    final String url =
        'https://archiveofourown.org/works/search'
        '?work_search%5Bquery%5D=${Uri.encodeQueryComponent(query)}'
        '&page=$page';
    final String? html = await _fetchHtml(url);
    if (html == null || !ao3SearchPageLooksValid(html)) {
      throw const FanficException(
        'Archive of Our Own search did not answer with '
        'results (bot check may refuse the app transport). '
        'Import by work link still works; no AO3 session '
        'is needed for that.',
      );
    }
    return (
      results: ao3SearchResultsFromHtml(html),
      hasMore: ao3SearchHasNextPage(html),
    );
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchFimfiction(
    String query,
    int page,
  ) async {
    // HAR 2026-12-11 (fimfiction-search-twilight-sparkle):
    // the site search form is GET /stories?order=relevance
    // &q=<terms> (browse keeps q with order=latest — the HAR
    // navigation itself is order=latest with a same-origin
    // Referer), 10 story_container cards per page, and
    // pagination is a cursor link
    // (/stories?...&after=<ts>&id=<last id>), never &page=N.
    // Walk the cursor chain to the asked page.
    //
    // Phone 2026-12-11: "twilight sparkle" answered "No
    // fanfics found" with no error — a page that was not a
    // search page at all (challenge/shell) parsed to zero
    // cards and was reported as an honest empty. Reads now
    // use the HAR browser-navigation shape, an unrecognised
    // page retries once as the HAR's own order=latest, and
    // still-unrecognised is a legible error, never empty.
    final String encoded = Uri.encodeQueryComponent(query);
    // HAR order first: the captured navigation is
    // order=latest (phone 2026-12-11: relevance-first
    // answered no results); relevance is the retry.
    String? url = 'https://www.fimfiction.net/stories?order=latest&q=$encoded';
    bool retriedLatest = false;
    for (int current = 1; current <= page; current++) {
      String? html = url == null
          ? null
          : await _fetchHtml(
              url,
              headers: fimfictionNavHeaders(url),
              retryChallenge: false,
            );
      List<FanficSearchResult> results = html == null
          ? const <FanficSearchResult>[]
          : fimfictionSearchResultsFromHtml(html);
      if (results.isEmpty &&
          !retriedLatest &&
          current == 1 &&
          // A challenge/timeout wall answers the same for
          // the other order; retrying it only doubled the
          // spinner (§106). Retry only an answered page
          // that was not a search page, or a plain refusal
          // with no WebView wall behind it.
          (html == null
              ? _lastWebViewOutcome != 'challenge' &&
                    _lastWebViewOutcome != 'timeout'
              : !fimfictionSearchPageLooksValid(html))) {
        retriedLatest = true;
        url = 'https://www.fimfiction.net/stories?order=relevance&q=$encoded';
        html = await _fetchHtml(
          url,
          headers: fimfictionNavHeaders(url),
          retryChallenge: false,
        );
        results = html == null
            ? const <FanficSearchResult>[]
            : fimfictionSearchResultsFromHtml(html);
      }
      if (html == null ||
          (results.isEmpty && !fimfictionSearchPageLooksValid(html))) {
        throw FanficException(
          _lastWebViewOutcome == 'challenge' || _lastWebViewOutcome == 'timeout'
              ? 'Fimfiction search is stuck on the Cloudflare '
                    'bot check, in the app transport and in the '
                    'in-app browser too. Import by story link/ID '
                    'still works; no Fimfiction session is '
                    'needed for that.'
              : 'Fimfiction search did not answer with results '
                    '(Cloudflare may refuse the app transport). '
                    'Import by story link/ID still works; no '
                    'Fimfiction session is needed for that.',
        );
      }
      final String? next = fimfictionSearchNextUrl(html);
      if (current == page) {
        return (results: results, hasMore: next != null);
      }
      if (next == null) {
        return (results: const <FanficSearchResult>[], hasMore: false);
      }
      url = next;
    }
    return (results: const <FanficSearchResult>[], hasMore: false);
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchDeviantArt(
    String query,
    int page,
  ) async {
    // Fanfic search is always Literature-scoped on DeviantArt,
    // so a typed "literature twilight" means category
    // Literature + terms "twilight" (the website semantics),
    // not two free-text terms.
    final String terms = deviantArtLiteratureQuery(query);
    // The two Reading routes Gallery itself searches:
    // "<terms> literature" and "<terms> journal". The old
    // fanfic walk searched bare "<terms>" for normal
    // literature, so image deviations crowded the RSS pages
    // and the text filter starved (Okami, 2026-12-11:
    // signed in, yet "no literature in guest RSS").
    final List<String> readingQueries = deviantArtReadingSearchQueries(
      '$terms type:reading',
    );
    final DeviantArtSessionStore? store = sessions.deviantArt;
    final bool signedIn = store != null && store.hasSession;
    String? officialDiagnostic;
    if (signedIn) {
      try {
        final DeviantArtApiClient api = DeviantArtApiClient(
          dio: _dio,
          store: store,
        );
        // Official literature search, popular first, then
        // newest when popular answers empty (its `q`
        // handling is known-flaky upstream). Either route
        // failing is recorded, never silently re-labelled
        // as a guest search.
        final List<FanficSearchResult> results = [];
        bool hasMore = false;
        for (final bool newest in const [false, true]) {
          if (results.isNotEmpty) break;
          try {
            final result = newest
                ? await api.browseLiteratureNewest(
                    query: terms,
                    offset: (page - 1) * 24,
                    limit: 24,
                  )
                : await api.browseLiterature(
                    query: terms,
                    offset: (page - 1) * 24,
                    limit: 24,
                  );
            results.addAll(deviantArtSearchResultsFromApi(result.results));
            hasMore = result.hasMore;
          } on Object catch (error) {
            officialDiagnostic =
                '${newest ? 'newest' : 'popular'}='
                '${_deviantArtRouteDiagnostic(error)}';
          }
        }
        // Journals are the second DeviantArt literature kind
        // and the category browse cannot see them. Supplement
        // with one journal-scoped RSS page, de-duplicated by
        // deviation id so normal literature never doubles.
        try {
          final Response<String> rssResponse = await _dio.get<String>(
            '$deviantArtRssBase/rss.xml',
            queryParameters: {
              'type': 'deviation',
              'q':
                  'sort:time ${deviantArtSearchQuery(readingQueries[1]).q} '
                  'meta:all',
              'offset': (page - 1) * deviantArtRssPageSize,
            },
            options: Options(responseType: ResponseType.plain),
          );
          final Set<String> seen = results.map((r) => r.externalId).toSet();
          for (final FanficSearchResult journal
              in deviantArtSearchResultsFromRss(rssResponse.data ?? '')) {
            if (journal.url.contains('/journal/') &&
                seen.add(journal.externalId)) {
              results.add(journal);
            }
          }
        } on Object {
          // Literature results still stand on their own.
        }
        if (results.isNotEmpty) {
          return (results: results, hasMore: hasMore);
        }
      } finally {
        await sessions.flush?.call();
      }
    }
    // RSS walk over the same two Reading routes Gallery
    // uses, several 60-item pages sequentially, keeping
    // only text deviations and de-duplicating by id, until
    // a useful page fills or RSS ends. With a saved session
    // this is a supplement to the official search above,
    // never a reason to ask for sign-in again.
    final List<FanficSearchResult> results = [];
    final Set<String> seen = {};
    bool rawFull = false;
    final List<bool> variantFull = [true, true];
    for (int walk = 0; walk < 10 && results.length < 20; walk++) {
      final int variant = walk % 2;
      if (!variantFull[variant]) continue;
      final int offset = ((page - 1) * 5 + walk ~/ 2) * deviantArtRssPageSize;
      final Response<String> response;
      try {
        response = await _dio.get<String>(
          '$deviantArtRssBase/rss.xml',
          queryParameters: {
            'type': 'deviation',
            'q':
                'sort:time '
                '${deviantArtSearchQuery(readingQueries[variant]).q} '
                'meta:all',
            'offset': offset,
          },
          options: Options(responseType: ResponseType.plain),
        );
      } on DioException catch (error) {
        if (results.isNotEmpty) break;
        throw FanficException(
          'DeviantArt search did not answer '
          '(${error.response?.statusCode ?? error.type.name}).',
        );
      }
      final String rss = response.data ?? '';
      variantFull[variant] =
          RegExp(r'<item>').allMatches(rss).length >= deviantArtRssPageSize;
      rawFull = variantFull.any((full) => full);
      for (final FanficSearchResult result in deviantArtSearchResultsFromRss(
        rss,
      )) {
        if (variant == 1 && !result.url.contains('/journal/')) continue;
        if (seen.add(result.externalId)) results.add(result);
      }
    }
    if (results.isEmpty) {
      throw FanficException(
        signedIn
            ? 'DeviantArt found no literature or journal '
                  'deviations for that search with your saved '
                  'Gallery session'
                  '${officialDiagnostic == null ? '' : ' '
                            '(official search: $officialDiagnostic)'}'
                  '. Try other terms, or import by deviation '
                  'link.'
            : 'DeviantArt found no literature or journal '
                  'deviations for that search in the guest RSS '
                  'pages it serves. The website search is '
                  'broader; sign in to DeviantArt in Gallery '
                  'for the official literature search, or '
                  'import by deviation link.',
      );
    }
    return (results: results, hasMore: rawFull);
  }

  Future<({List<FanficSearchResult> results, bool hasMore})>
  _searchFurrySearchEngine(String query, int page) async {
    // FSE full-text search syntax passes through (tag:,
    // author:, rating:, words:>…). The parameter the site
    // actually reads is unverified from the VM, and an ignored
    // parameter answers with the default story list — the
    // identical twilight/hentai results of 2026-12-08. Accept
    // a candidate only when the page echoes the query or its
    // result set differs from the no-query baseline list.
    final String? baselineHtml = await _fetchHtml(
      'https://fse.anthro.fr/stories',
    );
    final Set<String> baselineIds = baselineHtml == null
        ? const {}
        : furrySearchEngineResultsFromHtml(
            baselineHtml,
          ).map((result) => result.externalId).toSet();
    for (final String param in const ['tags', 'search', 'q', 'query']) {
      final String url =
          'https://fse.anthro.fr/stories?$param='
          '${Uri.encodeQueryComponent(query)}'
          '${page > 1 ? '&page=$page' : ''}';
      final String? html = await _fetchHtml(url);
      if (html == null) continue;
      final List<FanficSearchResult> results = furrySearchEngineResultsFromHtml(
        html,
      );
      if (results.isEmpty) continue;
      final Set<String> ids = results
          .map((result) => result.externalId)
          .toSet();
      final bool differsFromBaseline =
          baselineIds.isEmpty ||
          ids.length != baselineIds.length ||
          !ids.containsAll(baselineIds);
      if (fanficSearchPageEchoesQuery(html, query) || differsFromBaseline) {
        return (results: results, hasMore: results.length >= 20);
      }
    }
    throw const FanficException(
      'Furry Search Engine search did not confirm the query '
      '(it answered with its default list). Import by '
      'FSE/SoFurry link still works.',
    );
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchFurAffinity(
    String query,
    int page,
  ) async {
    final Map<String, String> params =
        furAffinitySearchParams(query, nsfwHidden: nsfwHiddenSwitch.value)
          ..removeWhere((key, _) => key.startsWith('type-'))
          ..['type-story'] = '1'
          ..['type-poetry'] = '1'
          ..['page'] = '$page'
          ..['perpage'] = '72';
    final String url = Uri.https(
      'www.furaffinity.net',
      '/search/',
      params,
    ).toString();
    final String? html = await _fetchFurAffinityHtml(url);
    if (html == null) {
      throw FanficException(
        sessions.furAffinitySignedIn
            ? 'FurAffinity search did not answer. '
                  '$furAffinityChallengeHelp'
            : 'FurAffinity search needs your Gallery session: '
                  'sign in to FurAffinity in Gallery once.',
      );
    }
    final List<FanficSearchResult> results = furAffinitySearchResultsFromHtml(
      html,
    );
    return (results: results, hasMore: results.length >= 72);
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchWildDream(
    String query,
    int page,
  ) async {
    // HAR 2026-12-11 (11 WildDream files): the only search
    // form on the site is GET /Art/index/index?keyword=
    // (wilddream-search-water), the index paginates with
    // page=N (wilddream-open-tags page=2), and typeid splits
    // the index/favourites into 1=artwork, 2=article
    // (FavoriteArtwork/FavoriteArticle links). Articles are
    // therefore the same index with typeid=2; the journal
    // module guesses stay only as fallback when that page
    // carries no /journal/view/ anchors at all.
    // Phone 2026-12-11: "twilight sparkle" answered "article
    // search did not answer" — the index had answered, just
    // with no article cards (keyword search is verbatim and
    // tags are mostly Chinese), and an answered empty was
    // reported as a failure. The nav's own Article link is
    // the path form /Art/index/index/typeid/2 (HAR), while
    // pagination links carry typeid= as a query parameter:
    // try the path form first, then the query form. Either
    // answering with a usable index page settles it — empty
    // is then an honest empty, never an error.
    bool indexAnswered = false;
    // HAR exact search form first (wilddream-search-water:
    // keyword+speciesid+categoryid+sort, no typeid — phone
    // 2026-12-11 the typeid forms answered nothing while
    // Gallery search, in this shape, loaded), then the
    // typeid query form; article cards are filtered from
    // either. The path form stays last.
    for (final ({String path, Map<String, Object?> queryParameters}) attempt
        in [
          (
            path: '/Art/index/index',
            queryParameters: <String, Object?>{
              'keyword': query,
              'speciesid': 0,
              'categoryid': 0,
              'sort': 'newest',
              if (page > 1) 'page': page,
            },
          ),
          (
            path: '/Art/index/index',
            queryParameters: <String, Object?>{
              'sort': 'newest',
              'typeid': 2,
              'speciesid': 0,
              'categoryid': 0,
              'keyword': query,
              if (page > 1) 'page': page,
            },
          ),
          (
            path: '/Art/index/index/typeid/2',
            queryParameters: <String, Object?>{
              'sort': 'newest',
              'speciesid': 0,
              'categoryid': 0,
              'keyword': query,
              if (page > 1) 'page': page,
            },
          ),
        ]) {
      try {
        final String html = await wildDreamHtmlGet(
          _dio,
          attempt.path,
          queryParameters: attempt.queryParameters,
          cookie: _wildDreamCookie,
        );
        if (!wildDreamHtmlLooksUsable(html)) continue;
        indexAnswered = true;
        final List<FanficSearchResult> results =
            wildDreamArticleResultsFromHtml(html);
        if (results.isNotEmpty) {
          return (results: results, hasMore: html.contains('page=${page + 1}'));
        }
      } on WildDreamException {
        // Try the other index form, then the fallbacks.
      }
    }
    if (indexAnswered) {
      return (results: const <FanficSearchResult>[], hasMore: false);
    }
    if (page > 1) {
      return (results: const <FanficSearchResult>[], hasMore: false);
    }
    for (final String path in const [
      '/journal/index',
      '/Journal/index',
      '/journal/index/index',
    ]) {
      final String html;
      try {
        html = await wildDreamHtmlGet(
          _dio,
          path,
          queryParameters: {'keyword': query},
          cookie: _wildDreamCookie,
        );
      } on WildDreamException {
        continue;
      }
      final List<FanficSearchResult> results = wildDreamArticleResultsFromHtml(
        html,
      );
      if (results.isNotEmpty &&
          (fanficSearchPageEchoesQuery(html, query) ||
              fanficResultsMentionQuery(results, query))) {
        return (results: results, hasMore: false);
      }
    }
    throw const FanficException(
      'WildDream article search did not answer with results. '
      'Import by article link still works.',
    );
  }

  Future<({List<FanficSearchResult> results, bool hasMore})> _searchSoFurry(
    String query,
    int page,
  ) async {
    SoFurrySession? session;
    final SoFurrySessionStore? store = sessions.soFurry;
    if (store != null && store.hasSession) {
      try {
        session = await SoFurryApiClient(
          dio: _dio,
          store: store,
        ).ensureFreshSession();
      } on Object {
        session = store.session;
      }
    }
    try {
      // Okami's verified Writing search surface (2026-12-09):
      // /browse?q=<terms>&category=writing&page=<n>. The old
      // search browsed every category and filtered txt
      // locally, so Writing results were crowded out. Keep
      // max_rating ephemeral/local: 20 with NSFW on, 0 with
      // NSFW hidden; never change the SoFurry account.
      final Map<String, dynamic> params = {
        'q': query,
        'category': 'writing',
        'page': page,
        'max_rating': soFurryMaxRating(nsfwHidden: nsfwHiddenSwitch.value),
      };
      ({List<Post> posts, bool hasNextPage, bool foundList})? result;
      Object? lastError;
      for (final String route in const ['/browse', '/browse.data']) {
        try {
          final Object? payload = await soFurryJsonGet(
            _dio,
            '$soFurryBaseUrl$route',
            queryParameters: params,
            session: session,
            websiteCookie: sessions.soFurryWebsiteCookie,
            preferSession: true,
          );
          final parsed = payload is String
              ? soFurryListPageFromHtml(payload)
              : soFurryListPageFromJson(payload);
          if (parsed.foundList) {
            result = parsed;
            break;
          }
        } on SoFurryException catch (error) {
          lastError = error;
        }
      }
      if (result == null) {
        throw FanficException(
          lastError is SoFurryException
              ? lastError.message
              : 'SoFurry Writing search did not answer with a '
                    'submission list. Import by story link still '
                    'works.',
        );
      }
      final Set<String> seen = {};
      final List<FanficSearchResult> results = [
        for (final post in result.posts)
          // The server-side Writing category proves the kind:
          // a JPG/PNG/WebP here is the story cover, not an
          // image submission. Known media kinds still stay
          // out if a fallback ever mixes categories.
          if (post.sources.isNotEmpty &&
              const {
                'txt',
                'jpg',
                'jpeg',
                'png',
                'webp',
              }.contains(post.ext.toLowerCase()) &&
              seen.add(
                parseSoFurrySubmissionId(post.sources.first) ?? '${post.id}',
              ))
            FanficSearchResult(
              source: soFurrySource,
              externalId:
                  parseSoFurrySubmissionId(post.sources.first) ?? '${post.id}',
              url: post.sources.first,
              title: post.description.isNotEmpty
                  ? post.description
                  : 'SoFurry story '
                        '${parseSoFurrySubmissionId(post.sources.first) ?? post.id}',
              author: post.uploaderName ?? '',
              coverUrl: post.preview,
              rating: post.rating.name,
              nsfw: post.rating.name != 's',
              tags: normalizeFanficTags(post.tags['general'] ?? const []),
            ),
      ];
      return (results: results, hasMore: result.hasNextPage);
    } on SoFurryException catch (error) {
      throw FanficException(error.message);
    } finally {
      await sessions.flush?.call();
    }
  }

  /// MLP Fictions is a static archive now: its own search
  /// answers that search no longer works, so title/author
  /// search filters the public story index pages locally
  /// (first pages, sequential and human-paced).
  Future<({List<FanficSearchResult> results, bool hasMore})> _searchMlpFictions(
    String query,
    int page,
  ) async {
    // The static archive index carries title/author only, no
    // tags: a tag search is said honestly, never run as a
    // title search that answers a bare empty.
    if (RegExp(r'(^|\s)(tag|tags):|#\S').hasMatch(query.trim())) {
      throw const FanficException(
        'MLP Fictions is a static archive whose index only '
        'searches title and author, not tags. Import by story '
        'link still works.',
      );
    }
    final String terms = fanficSearchQueryForSource(mlpFictionsSource, query);
    final List<FanficSearchResult> results = [];
    for (int indexPage = 1; indexPage <= 10; indexPage++) {
      final String url = indexPage == 1
          ? 'https://mlpfictions.com/Stories.html'
          : 'https://mlpfictions.com/Stories/index/page_$indexPage.html';
      final String? html = await _fetchHtml(url);
      if (html == null) break;
      final Set<String> seen = results.map((r) => r.externalId).toSet();
      results.addAll(
        mlpFictionsSearchResultsFromHtml(
          html,
          terms,
        ).where((result) => seen.add(result.externalId)),
      );
      if (results.length >= 20) break;
    }
    if (results.isEmpty) {
      throw const FanficException(
        'MLP Fictions search found nothing by title or author '
        'in its static archive index (it has no tag search). '
        'Import by story link still works.',
      );
    }
    return (results: results, hasMore: false);
  }
}

/// MLP Fictions index cards matching [query] in title or
/// author. Pure parser; the site search is dead (static
/// archive), so this filters index pages locally.
List<FanficSearchResult> mlpFictionsSearchResultsFromHtml(
  String html,
  String query,
) {
  final dom.Document document = html_parser.parse(html);
  final String needle = query.trim().toLowerCase();
  final Map<String, FanficSearchResult> byId = {};
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final RegExpMatch? match = RegExp(
      r'/story/(\d+)/([^/?#]+)',
    ).firstMatch(href);
    if (match == null) continue;
    final String text = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final RegExpMatch? card = RegExp(
      r'^(.+?) Par (\S+) [\d\s]+mots',
    ).firstMatch(text);
    if (card == null) continue;
    final String title = card.group(1)!.trim();
    final String author = card.group(2)!.trim();
    // Every word must match title or author, with
    // space/underscore/hyphen folded so `author:quiet_one`
    // and a two-word title both work.
    String fold(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    final String haystack = fold('$title $author');
    if (needle.isNotEmpty &&
        !needle
            .split(RegExp(r'\s+'))
            .every((word) => haystack.contains(fold(word)))) {
      continue;
    }
    String? coverUrl;
    for (final dom.Element img in anchor.querySelectorAll('img[src]')) {
      final String src = img.attributes['src'] ?? '';
      if (src.contains('/img/stories/covers/')) {
        coverUrl = Uri.parse(
          'https://mlpfictions.com/',
        ).resolve(src).toString();
        break;
      }
    }
    byId[match.group(1)!] = FanficSearchResult(
      source: mlpFictionsSource,
      externalId: match.group(1)!,
      url: 'https://mlpfictions.com/story/${match.group(1)}/${match.group(2)}',
      title: title,
      author: author,
      coverUrl: coverUrl,
      nsfw: text.contains(' NS '),
    );
  }
  return byId.values.toList();
}

/// Whether [html] is a bot-challenge/interstitial page rather
/// than the page asked for. Cloudflare serves these with
/// HTTP 200 too, so status alone never proves a real page.
/// The Turnstile script alone is NOT a marker: normal
/// Fimfiction pages embed it (HAR 2026-12-11).
bool htmlIsBotChallenge(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('verify you are human') ||
      lower.contains('attention required') ||
      lower.contains('checking your browser') ||
      lower.contains('cf-challenge') ||
      lower.contains('challenge-platform') ||
      lower.contains('_cf_chl') ||
      lower.contains('enable javascript and cookies to continue');
}

/// Browser-navigation headers in the Fimfiction HAR shape
/// (2026-12-11): full Accept, Accept-Language, same-origin
/// Referer and sec-fetch-* — a bare Dio read scores as a bot
/// (the WildDream/BOOTH lesson). No sec-ch-ua hints: they
/// must agree with the agent or read as a contradiction.
Map<String, String> fimfictionNavHeaders(String url) => {
  'Accept':
      'text/html,application/xhtml+xml,application/xml;q=0.9,'
      'image/avif,image/webp,image/apng,*/*;q=0.8,'
      'application/signed-exchange;v=b3;q=0.7',
  'Accept-Language': 'es-MX,es-US;q=0.9,es;q=0.8,en-US;q=0.7,en;q=0.6',
  'Referer': 'https://www.fimfiction.net/stories',
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36',
  'sec-fetch-dest': 'document',
  'sec-fetch-mode': 'navigate',
  'sec-fetch-site': 'same-origin',
  'sec-fetch-user': '?1',
  'Upgrade-Insecure-Requests': '1',
};

/// Whether [html] is recognisably a Fimfiction stories/search
/// page (HAR: #browse_form + #site-search, story_container
/// cards), so an empty parse is an honest empty — not a
/// challenge or shell misreported as "No fanfics found".
bool fimfictionSearchPageLooksValid(String html) =>
    !htmlIsBotChallenge(html) &&
    (html.contains('browse_form') ||
        html.contains('site-search') ||
        html.contains('story_container'));

/// The cursor next-page URL of a Fimfiction search page
/// (`/stories?...&after=<ts>&id=<last id>`, HAR 2026-12-11),
/// absolutized, or null on the last page.
String? fimfictionSearchNextUrl(String html) {
  final dom.Document document = html_parser.parse(html);
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').replaceAll(
      '&amp;',
      '&',
    );
    final Uri? uri = Uri.tryParse(href);
    if (uri == null) continue;
    if (uri.path == '/stories' &&
        uri.queryParameters.containsKey('after') &&
        uri.queryParameters.containsKey('id')) {
      return uri.hasScheme ? href : 'https://www.fimfiction.net$href';
    }
  }
  return null;
}

/// Fimfiction search-page story cards → results. Pure
/// parser. HAR shape: article.story_container[data-story]
/// with a.story_name, .author a[href=/user/<id>/<name>],
/// .story_container__story_image img[data-src] (lazy cover;
/// the noscript img is the same URL) and .description.
/// Anchor-only cards keep working as fallback.
List<FanficSearchResult> fimfictionSearchResultsFromHtml(String html) {
  final dom.Document document = html_parser.parse(html);
  final Map<String, FanficSearchResult> byId = {};
  for (final dom.Element card in document.querySelectorAll(
    '.story_container[data-story]',
  )) {
    final String id = card.attributes['data-story']?.trim() ?? '';
    if (id.isEmpty || byId.containsKey(id)) continue;
    final dom.Element? nameLink = card.querySelector('a.story_name');
    final String title =
        nameLink?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (title.isEmpty) continue;
    final dom.Element? authorLink = card.querySelector('.author a[href]');
    final dom.Element? cover = card.querySelector(
      '.story_container__story_image img',
    );
    final String synopsis =
        card
            .querySelector('.description')
            ?.text
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim() ??
        '';
    // Card tag anchors (/tag/<slug>, HAR) and the
    // content-rating class ride along, so a tag search shows
    // its tags and the \u00a785 filter can see them.
    final List<String> tags = normalizeFanficTags([
      for (final dom.Element anchor in card.querySelectorAll('a[href]'))
        if ((anchor.attributes['href'] ?? '').contains('/tag/'))
          anchor.text.trim(),
    ]);
    final String ratingClass =
        card.querySelector('[class*="content-rating-"]')?.attributes['class'] ??
        '';
    final String rating = switch (RegExp(
      r'content-rating-(\w+)',
    ).firstMatch(ratingClass)?.group(1)) {
      'everyone' => 'Everyone',
      'teen' => 'Teen',
      'mature' => 'Mature',
      'adult' => 'Adult',
      _ => '',
    };
    byId[id] = FanficSearchResult(
      source: fimfictionSource,
      externalId: id,
      url: 'https://www.fimfiction.net/story/$id',
      title: title,
      author: authorLink?.text.trim() ?? '',
      synopsis: synopsis,
      rating: rating,
      nsfw: rating == 'Mature' || rating == 'Adult',
      tags: tags,
      coverUrl:
          cover?.attributes['data-src']?.trim() ??
          cover?.attributes['src']?.trim(),
    );
  }
  if (byId.isNotEmpty) return byId.values.toList();
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final RegExpMatch? match = RegExp(r'/story/(\d+)').firstMatch(href);
    if (match == null) continue;
    final String id = match.group(1)!;
    String title = anchor.attributes['title']?.trim() ?? '';
    if (title.isEmpty) {
      title = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    if (title.isEmpty || title.length > 160) continue;
    final FanficSearchResult? existing = byId[id];
    if (existing != null && existing.title.length >= title.length) continue;
    dom.Element? card = anchor.parent;
    dom.Element? img = card?.querySelector('img');
    for (int depth = 0; img == null && card != null && depth < 3; depth++) {
      card = card.parent;
      img = card?.querySelector('img');
    }
    byId[id] = FanficSearchResult(
      source: fimfictionSource,
      externalId: id,
      url: 'https://www.fimfiction.net/story/$id',
      title: title,
      coverUrl:
          img?.attributes['data-src']?.trim() ?? img?.attributes['src']?.trim(),
    );
  }
  return byId.values.toList();
}

/// Whether a search page echoes [query] back (form value,
/// title or heading), proving the parameter was read instead
/// of ignored in favour of a default list.
bool fanficSearchPageEchoesQuery(String html, String query) {
  final String needle = query.trim().toLowerCase();
  if (needle.isEmpty) return false;
  final dom.Document document = html_parser.parse(html);
  for (final dom.Element input in document.querySelectorAll('input')) {
    if ((input.attributes['value'] ?? '').trim().toLowerCase() == needle) {
      return true;
    }
  }
  final String title =
      document.querySelector('title')?.text.toLowerCase() ?? '';
  if (title.contains(needle)) return true;
  for (final dom.Element heading in document.querySelectorAll('h1, h2')) {
    if (heading.text.toLowerCase().contains(needle)) return true;
  }
  return false;
}

/// Whether any result mentions a plain term of [query] in
/// title/author/synopsis/tags (operators like `tag:` stripped).
bool fanficResultsMentionQuery(List<FanficSearchResult> results, String query) {
  final List<String> terms = [
    for (final String token in query.toLowerCase().split(RegExp(r'\s+')))
      if (token.replaceAll(RegExp(r'^[a-z]+:'), '').length >= 3)
        token.replaceAll(RegExp(r'^[a-z]+:'), ''),
  ];
  if (terms.isEmpty) return true;
  for (final FanficSearchResult result in results) {
    final String haystack = [
      result.title,
      result.author,
      result.synopsis,
      ...result.tags,
    ].join(' ').toLowerCase();
    if (terms.any(haystack.contains)) return true;
  }
  return false;
}

/// DeviantArt fanfic query terms: a standalone
/// literature/literatura word is the category, already scoped
/// by the search, so it is dropped when other terms remain.
String deviantArtLiteratureQuery(String query) {
  final List<String> tokens = query
      .trim()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  final List<String> kept = tokens
      .where(
        (token) =>
            token.toLowerCase() != 'literature' &&
            token.toLowerCase() != 'literatura' &&
            token.toLowerCase() != 'journal' &&
            token.toLowerCase() != 'journals',
      )
      .toList();
  return kept.isEmpty ? query.trim() : kept.join(' ');
}

/// Official-API deviation objects (Literature browse) →
/// results. Non-literature categories are dropped when the
/// object carries a category path; the UUID is registered so
/// import can fetch the text without walking the gallery.
List<FanficSearchResult> deviantArtSearchResultsFromApi(
  List<Map<String, dynamic>> deviations,
) {
  final List<FanficSearchResult> results = [];
  for (final Map<String, dynamic> deviation in deviations) {
    final String categoryPath =
        deviation['category_path']?.toString().toLowerCase() ?? '';
    final String deviationUrl = deviation['url']?.toString() ?? '';
    final bool journalUrl = deviationUrl.contains('/journal/');
    if (categoryPath.isNotEmpty &&
        !categoryPath.contains('literature') &&
        !categoryPath.contains('journal') &&
        !journalUrl) {
      continue;
    }
    final String url = deviationUrl;
    final DeviantArtLink? parsed = parseDeviantArtLink(url);
    if (parsed?.deviationId == null) continue;
    final String? uuid = deviation['deviationid']?.toString();
    if (uuid != null && uuid.isNotEmpty) {
      registerDeviantArtDeviationUuid(parsed!.deviationId!, uuid);
    }
    final Map<String, dynamic> author = deviation['author'] is Map
        ? Map<String, dynamic>.from(deviation['author'] as Map)
        : const {};
    String? cover;
    for (final String key in const ['preview', 'content']) {
      final Object? media = deviation[key];
      if (media is Map && media['src'] != null) {
        cover = media['src'].toString();
        break;
      }
    }
    if (cover == null && deviation['thumbs'] is List) {
      for (final Object? thumb in deviation['thumbs'] as List) {
        if (thumb is Map && thumb['src'] != null) {
          cover = thumb['src'].toString();
          break;
        }
      }
    }
    final bool mature = deviation['is_mature'] == true;
    results.add(
      FanficSearchResult(
        source: deviantArtSource,
        externalId: '${parsed!.deviationId}',
        url: url,
        title: cleanImportedDescription(deviation['title']?.toString()),
        author: author['username']?.toString() ?? parsed.username ?? '',
        coverUrl: cover,
        rating: mature ? 'mature' : 'nonadult',
        nsfw: mature,
        tags: normalizeFanficTags(
          deviation['tags'] is List
              ? deviation['tags'] as List<dynamic>
              : const [],
        ),
        synopsis: _htmlToPlainText(deviation['excerpt']?.toString()),
      ),
    );
  }
  return results;
}

/// SoFurry submission page HTML → metadata story, when the
/// embedded payload was absent but the page itself is readable
/// with the website session. Null for gated/login pages.
FanficStory? soFurryFanficFromHtml(
  String html, {
  required String submissionId,
}) {
  final String lower = html.toLowerCase();
  if (lower.contains('adult content') &&
      (lower.contains('sign in') || lower.contains('log in'))) {
    return null;
  }
  final dom.Document document = html_parser.parse(html);
  String? meta(String property) => document
      .querySelector('meta[property="$property"]')
      ?.attributes['content']
      ?.trim();
  final String title =
      meta('og:title') ?? document.querySelector('h1')?.text.trim() ?? '';
  if (title.isEmpty) return null;
  String author = '';
  const Set<String> navLabels = {
    'profile',
    'my profile',
    'account',
    'settings',
    'home',
    'browse',
    'upload',
    'log in',
    'sign up',
    'logout',
    'messages',
    'notifications',
    'the',
  };
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final RegExpMatch? match = RegExp(
      r'/u/([A-Za-z0-9_.-]+)',
    ).firstMatch(anchor.attributes['href'] ?? '');
    if (match == null) continue;
    final String label = anchor.text
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (navLabels.contains(label)) continue;
    if (navLabels.contains(match.group(1)!.toLowerCase())) continue;
    author = match.group(1)!;
    break;
  }
  final String url = soFurryPostUrl(submissionId);
  return FanficStory(
    externalId: submissionId,
    title: cleanImportedDescription(title),
    author: author,
    authorUrl: author.isEmpty ? null : soFurryUserUrl(author),
    source: soFurrySource,
    sourceUrl: url,
    synopsis: cleanImportedDescription(meta('og:description')),
    description: cleanImportedDescription(meta('og:description')),
    coverUrl: meta('og:image'),
    chapters: [
      FanficChapterMeta(
        externalId: submissionId,
        title: cleanImportedDescription(title),
        link: url,
      ),
    ],
    contentNote:
        'SoFurry served the submission page but no Writing '
        'text payload to the app; it imports as metadata + '
        'link. Update can retry the text.',
  );
}

/// DeviantArt RSS → literature results. Pure parser: an item
/// counts as literature when its `media:category` says so, or
/// (category absent) when it has no image/video media content
/// and carries a real text excerpt — a thumbnail-only video
/// with no excerpt is not a fanfic (phone evidence
/// 2026-12-08). Entities are decoded and `nonadult` is not
/// NSFW (it merely contains the substring "adult").
List<FanficSearchResult> deviantArtSearchResultsFromRss(String rss) {
  final List<FanficSearchResult> results = [];
  final RegExp itemPattern = RegExp(r'<item>(.*?)</item>', dotAll: true);
  String? tag(String xml, String name) {
    final RegExpMatch? match = RegExp(
      '<$name(?:\\s[^>]*)?>(.*?)</$name>',
      dotAll: true,
    ).firstMatch(xml);
    if (match == null) return null;
    String value = match.group(1)!.trim();
    value = value.replaceAll('<![CDATA[', '').replaceAll(']]>', '');
    return cleanImportedDescription(value);
  }

  for (final RegExpMatch match in itemPattern.allMatches(rss)) {
    final String item = match.group(1)!;
    final String? link = tag(item, 'link');
    final String? title = tag(item, 'title');
    if (link == null || title == null || title.isEmpty) continue;
    // The category can ride in the element text
    // (`literature/fan-fiction`) or only in its `label`
    // attribute, and a literature deviation's cover rides
    // as `media:content medium="document"` — the same
    // signals the Gallery RSS parser reads. Reading only
    // the element text dropped served literature whose
    // category lived in the label.
    final String categoryLabel =
        RegExp(
          r'<media:category[^>]*\blabel="([^"]*)"',
        ).firstMatch(item)?.group(1)?.toLowerCase() ??
        '';
    final String category =
        '${tag(item, 'media:category') ?? ''} $categoryLabel'.toLowerCase();
    final String synopsis = _htmlToPlainText(tag(item, 'description'));
    final bool hasMediaContent = item.contains('<media:content');
    final bool documentMedia = RegExp(
      r'<media:content[^>]*\bmedium="document"',
    ).hasMatch(item);
    final bool literature =
        category.contains('literature') ||
        category.contains('journal') ||
        link.contains('/journal/') ||
        documentMedia ||
        (category.trim().isEmpty && !hasMediaContent && synopsis.length >= 30);
    if (!literature) continue;
    final String? url = parseDeviantArtDeviationUrl(link);
    if (url == null) continue;
    final DeviantArtLink? parsed = parseDeviantArtLink(url);
    final String? thumb = RegExp(
      r'<media:thumbnail[^>]+url="([^"]+)"',
    ).firstMatch(item)?.group(1);
    final String rating = (tag(item, 'media:rating') ?? '').toLowerCase();
    results.add(
      FanficSearchResult(
        source: deviantArtSource,
        externalId: parsed?.deviationId?.toString() ?? url,
        url: url,
        title: title,
        author: parsed?.username ?? '',
        coverUrl: thumb,
        rating: rating,
        nsfw: rating == 'adult' || rating == 'mature',
        // Tags ride in media:keywords when the feed carries
        // them (the Gallery RSS parser reads the same field).
        tags: normalizeFanficTags(
          [
            (tag(item, 'media:keywords') ?? '').split(','),
          ].expand((part) => part),
        ),
        synopsis: synopsis,
      ),
    );
  }
  return results;
}

/// The local story an imported [fanfic] becomes. [existing]
/// keeps id/dates/category and the user's own tags; remote
/// tags merge in and a wrong source tag from the old
/// Fimfiction-default bug is dropped.
CharacterStory storyFromFanfic(FanficStory fanfic, {CharacterStory? existing}) {
  const Set<String> sourceTags = {
    fimfictionSource,
    deviantArtSource,
    soFurrySource,
    furAffinitySource,
    wildDreamSource,
    wattpadSource,
    fanFictionNetSource,
    ao3Source,
    'epub',
    'pdf',
    'mlpfictions',
    'fse',
  };
  final List<String> kept = [
    for (final String tag in existing?.tags ?? const <String>[])
      if (!sourceTags.contains(tag) || tag == fanfic.source) tag,
  ];
  List<String> tags = _mergeTags([kept, fanfic.tags]);
  if (tags.isEmpty) tags = [fanfic.source];
  return CharacterStory(
    id: existing?.id,
    title: fanfic.title,
    synopsis: cleanImportedDescription(fanfic.synopsis),
    finished: fanfic.finished,
    nsfw: fanfic.nsfw,
    kind: CharacterStoryKind.fanfic,
    cover: fanfic.coverUrl == null || fanfic.coverUrl!.trim().isEmpty
        ? existing?.cover
        : NoteImage.url(fanfic.coverUrl!),
    tags: tags,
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

/// Blocks stored for an imported chapter: real text when the
/// source served it, otherwise honest metadata + link labelled
/// with the correct source.
List<JournalBlock> fanficChapterBlocks(
  FanficChapterMeta chapter, {
  String source = fimfictionSource,
}) {
  if (chapter.blocks.isNotEmpty) return chapter.blocks;
  final String label = fanficSourceLabel(source);
  final List<String> facts = [
    if (chapter.words > 0) '${chapter.words} words',
    'Imported from $label (metadata only)',
  ];
  return [
    JournalBlock.text(
      'This chapter was imported as metadata only: $label did '
      'not serve chapter text to the app, so the text itself '
      'stays on $label. Open the chapter link to read it there, '
      'or use Update fanfic to retry.',
    ),
    JournalBlock.text(facts.join(' • ')),
    if (chapter.link.isNotEmpty)
      JournalBlock.link(
        url: chapter.link,
        title: 'Read "${chapter.title}" on $label',
      ),
  ];
}

/// True when [chapter] is still the generated metadata-only
/// placeholder (any source label), so an update may replace
/// it with real text. User-edited chapters return false.
bool isFanficMetadataPlaceholder(CharacterChapter chapter) {
  final List<JournalBlock> blocks = chapter.displayBlocks;
  if (blocks.isEmpty) return chapter.body.trim().isEmpty;
  bool sawPlaceholder = false;
  for (final JournalBlock block in blocks) {
    if (block.type == JournalBlockType.link) continue;
    if (block.type != JournalBlockType.text) return false;
    final String text = block.text.trim();
    if (text.startsWith('This chapter was imported as metadata only:')) {
      sawPlaceholder = true;
      continue;
    }
    if (RegExp(
      r'^(\d+ words • )?Imported from .+ \(metadata only\)$',
    ).hasMatch(text)) {
      sawPlaceholder = true;
      continue;
    }
    return false;
  }
  return sawPlaceholder;
}

/// Remote chapters not imported yet (external-id match, else
/// title match for hand-written/pre-v26 chapters).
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

/// Outcome of importing/updating one fanfic.
class FanficImportResult {
  const FanficImportResult({
    required this.storyId,
    required this.addedChapters,
    required this.alreadyImported,
    this.refreshedChapters = 0,
  });

  final int storyId;
  final int addedChapters;
  final bool alreadyImported;

  /// Existing placeholder chapters replaced with real text /
  /// corrected source wording by this update.
  final int refreshedChapters;
}

/// Imports [fanfic], or refreshes the already-imported copy:
/// metadata/tags update, new chapters insert, and placeholder
/// chapters are replaced when real text now arrives. Edited
/// chapters are never overwritten.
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
  int refreshed = 0;
  for (final FanficChapterMeta remote in fanfic.chapters) {
    CharacterChapter? match;
    for (final CharacterChapter chapter in local) {
      if (chapter.externalId == remote.externalId) {
        match = chapter;
        break;
      }
    }
    if (match == null) {
      for (final CharacterChapter chapter in local) {
        if (chapter.externalId == null && chapter.title == remote.title) {
          match = chapter;
          break;
        }
      }
    }
    if (match == null) continue;
    if (isFanficMetadataPlaceholder(match)) {
      await repository.updateChapter(
        match.copyWith(
          title: remote.title,
          body: '',
          blocks: fanficChapterBlocks(remote, source: fanfic.source),
          externalId: remote.externalId,
          sourceUrl: remote.link.isEmpty ? match.sourceUrl : remote.link,
        ),
      );
      refreshed++;
    } else if (match.externalId != remote.externalId ||
        (remote.link.isNotEmpty && match.sourceUrl != remote.link)) {
      await repository.updateChapter(
        match.copyWith(
          externalId: remote.externalId,
          sourceUrl: remote.link.isEmpty ? match.sourceUrl : remote.link,
        ),
      );
    }
  }
  final List<CharacterChapter> afterRefresh = await repository.chaptersForStory(
    storyId,
  );
  final List<FanficChapterMeta> fresh = newFanficChapters(fanfic, afterRefresh);
  for (final FanficChapterMeta chapter in fresh) {
    await repository.insertChapter(
      CharacterChapter(
        storyId: storyId,
        title: chapter.title,
        blocks: fanficChapterBlocks(chapter, source: fanfic.source),
        externalId: chapter.externalId,
        sourceUrl: chapter.link.isEmpty ? null : chapter.link,
      ),
    );
  }
  // Task 10: importing/downloading a fanfic (EPUB/PDF book
  // included) fills Downloads with the full info; the text
  // itself stays in the story, in the app — only a book file
  // sits on the phone, shared with the story, so deleting
  // the download never deletes that file.
  final bool book = fanfic.source == 'epub' || fanfic.source == 'pdf';
  await StudioRepository(database: repository.database).recordDownload(
    StudioDownload(
      category: DownloadCategory.fanfics,
      title: fanfic.title,
      source: fanfic.source,
      url: book ? '' : fanfic.sourceUrl,
      filePath: book ? fanfic.sourceUrl : '',
      metadata: {
        'local_id': storyId,
        'dedupe_key': 'story:$storyId',
        'external_id': fanfic.externalId,
        if (fanfic.author.isNotEmpty) 'author': fanfic.author,
        if (fanfic.authorUrl != null) 'author_url': fanfic.authorUrl,
        if (fanfic.rating.isNotEmpty) 'rating': fanfic.rating,
        if (fanfic.status.isNotEmpty) 'status': fanfic.status,
        if (fanfic.synopsis.isNotEmpty) 'synopsis': fanfic.synopsis,
        if (fanfic.coverUrl != null) 'image_url': fanfic.coverUrl,
        'word_count': fanfic.wordCount,
        'chapters': fanfic.chapters.length,
        'tags': fanfic.tags,
      },
      nsfw: fanfic.nsfw,
    ),
  );
  return FanficImportResult(
    storyId: storyId,
    addedChapters: fresh.length,
    alreadyImported: existing != null,
    refreshedChapters: refreshed,
  );
}

/// "Update fanfic": re-fetch from the story's own source/URL
/// and refresh (new chapters + placeholder text).
Future<FanficImportResult> updateImportedFanfic(
  CharacterRepository repository,
  CharacterStory story, {
  FanficClient? client,
}) async {
  if (!story.isImportedFanfic) {
    throw const FanficException('This story was not imported from a source.');
  }
  if (story.source == 'epub' || story.source == 'pdf') {
    throw const FanficException(
      'EPUB/PDF imports update by importing the file again.',
    );
  }
  final FanficStory fanfic = await (client ?? FanficClient())
      .fetchStoryBySource(
        story.source!,
        story.externalId!,
        sourceUrl: story.sourceUrl,
      );
  return importFanfic(repository, fanfic);
}
