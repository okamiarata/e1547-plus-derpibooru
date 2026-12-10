/// yerf post and page parsing.
///
/// The selectors below mirror the archive's own plain HTML (see
/// NEW_SOURCES.md): the front page's `ul.thumbs.front`, an artist
/// gallery's `ul.thumbs.gallery > li` (thumbnail link, free-text
/// description, `div.info` with the ` /date/YYYY-MM-DD` link),
/// and the artist index's `div#artists a`. The shapes were checked
/// against real captured pages (fixtures in
/// `test/post/data/fixtures/yerf/`, fetched live 2026-12-03).
///
/// Everything here is defensive: a work that fails to parse is
/// skipped (the grid shows the rest). The archive is frozen
/// static HTML, so the markup is stable — but a missing date or
/// description must still not break the page.
///
/// Correction to the round-24 research, from the live captures:
/// works **do** carry a date — `div.info` links it as
/// `/date/YYYY-MM-DD` — so `createdAt` is real, not unknown.

import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('Yerf');

/// One yerf artist from the index page: the gallery slug and the
/// display name (real name plus aliases in parentheses, e.g.
/// `Mary Minch` or `Bernard Doove (Chakat Goldfur)`).
typedef YerfArtist = ({String slug, String name});

/// One Yerf artist as a synthetic pool (Okami, 2026-12-09):
/// Yerf has no pools, so each artist's posts are their pool.
/// [cover]/[count] are filled when the gallery has been read;
/// the artist index itself serves neither.
class YerfArtistPool {
  const YerfArtistPool({
    required this.slug,
    required this.name,
    this.cover,
    this.count,
    this.totalPages,
  });

  final String slug;
  final String name;
  final String? cover;

  /// Exact post count when known (whole gallery read, or a
  /// single-page gallery); null while only page 1 was read.
  final int? count;
  final int? totalPages;

  String get poolKey => 'yerf-artist:$slug';
  String get url => yerfGalleryUrl(slug);

  YerfArtistPool copyWith({String? cover, int? count, int? totalPages}) =>
      YerfArtistPool(
        slug: slug,
        name: name,
        cover: cover ?? this.cover,
        count: count ?? this.count,
        totalPages: totalPages ?? this.totalPages,
      );
}

/// Parses a `yerf-artist:<slug>` pool key, or null.
YerfArtistPool? yerfArtistPoolFromKey(String poolKey, {String? title}) {
  if (!poolKey.startsWith('yerf-artist:')) return null;
  final String slug = poolKey.substring('yerf-artist:'.length).trim();
  if (slug.isEmpty || slug.contains('/')) return null;
  return YerfArtistPool(
    slug: slug,
    name: (title == null || title.isEmpty || title == poolKey) ? slug : title,
  );
}

/// Parses the yerf artist index (`GET /yerfartists`) into
/// artists, in page order. Entries whose link has no usable slug
/// or name are skipped.
List<YerfArtist> yerfArtistsFromHtml(String html) {
  final Document doc = parse(html);
  final List<YerfArtist> artists = [];
  for (final Element link in doc.querySelectorAll('#artists a')) {
    final String slug = (link.attributes['href'] ?? '').trim();
    final String name = link.text.trim();
    if (slug.isEmpty || name.isEmpty) continue;
    if (slug.startsWith('/') || slug.contains('/')) continue;
    artists.add((slug: slug, name: name));
  }
  return artists;
}

/// A parsed yerf list page (the front page or one artist-gallery
/// page): the works on it, and whether the gallery has a next
/// page (artist pages only — the front page has none).
///
/// - `id` is the stable hash of `<slug>/<file>` (see
///   [yerfPostId]): yerf has no numeric ids.
/// - `file` is the full image (`/<slug>/<file>`); `preview` is
///   the gallery thumbnail (`/thumb/<w>/<h>/<slug>/<file>`);
///   `sample` is the full image (works are small — the captured
///   full image is 600 px wide).
/// - `createdAt` comes from the work's `div.info` date link
///   (`/date/YYYY-MM-DD`); front-page works have no date, so
///   they get the epoch.
/// - `rating` is always Safe: the whole archive is all-ages by
///   definition.
/// - `tags` are empty: the archive has no tags. `description` is
///   the work's free-text description on the artist page (the
///   front page has none).
/// - `sources` holds the artist's gallery URL.
({List<Post> posts, bool hasNextPage, int? totalPages}) yerfListPageFromHtml(
  String html, {
  required String baseUrl,
}) {
  final Document doc = parse(html);
  // The artist-page title names the artist (`Mary Minch - Yerf
  // Historical Archive`); the front page has no artist.
  final String? pageArtist = yerfArtistNameFromHtml(html);
  final List<Post> posts = doc
      .querySelectorAll('ul.thumbs > li')
      .map(
        (li) => yerfPostFromItem(li, baseUrl: baseUrl, pageArtist: pageArtist),
      )
      .whereType<Post>()
      .toList();

  // Artist pages link the next page from the `h2.title`
  // (`<a href="/<slug>?page=2">2/3 >`); the front page has no
  // such link and no next page.
  final Element? nextLink = doc.querySelector('h2.title a[href*="page="]');
  final bool hasNextPage = nextLink != null;
  // The next link reads `2/3 >`: current/total gallery pages.
  final RegExpMatch? pagesMatch = RegExp(
    r'(\d+)\s*/\s*(\d+)',
  ).firstMatch(nextLink?.text ?? '');
  final int? totalPages = pagesMatch == null
      ? null
      : int.tryParse(pagesMatch.group(2)!);
  return (posts: posts, hasNextPage: hasNextPage, totalPages: totalPages);
}

/// One parsed yerf work (`ul.thumbs > li`), or `null` when the
/// item cannot be parsed (a malformed item must not break the
/// grid).
Post? yerfPostFromItem(
  Element li, {
  required String baseUrl,
  String? pageArtist,
}) {
  try {
    final Element? link = li.querySelector('a[href]');
    final String href = link?.attributes['href'] ?? '';
    final String absoluteHref = href.startsWith('http')
        ? href
        : href.startsWith('/')
        ? '$baseUrl$href'
        : '$baseUrl/$href';
    final YerfLink? parsed = parseYerfLink(absoluteHref);
    if (parsed == null || parsed.kind != 'work') return null;
    final String slug = parsed.slug!;
    final String fileName = parsed.file!;
    final String file = yerfWorkUrl(slug, fileName);

    final Element? img = link?.querySelector('img');
    final String thumbSrc = img?.attributes['src'] ?? '';
    final String preview = thumbSrc.startsWith('http')
        ? thumbSrc
        : thumbSrc.startsWith('/')
        ? '$baseUrl$thumbSrc'
        : '$baseUrl/$thumbSrc';
    final int width = int.tryParse(img?.attributes['width'] ?? '') ?? 400;
    final int height = int.tryParse(img?.attributes['height'] ?? '') ?? 400;

    // The author comes from the thumbnail's alt text
    // (`"<file> by <Artist Name>"`); the artist-page title
    // (`"<Artist Name> - Yerf Historical Archive"`) is the
    // fallback.
    String author = '';
    final String alt = img?.attributes['alt'] ?? '';
    final int byIndex = alt.lastIndexOf(' by ');
    if (byIndex >= 0) author = alt.substring(byIndex + 4).trim();
    author = author.isEmpty ? (pageArtist ?? '') : author;

    // The description is the item's text minus the `div.info`
    // line (`<file> - <date>`); the front page has no description
    // at all.
    String description = '';
    final Element? info = li.querySelector('div.info');
    final String infoText = info?.text.trim() ?? '';
    String itemText = li.text.trim();
    if (infoText.isNotEmpty && itemText.endsWith(infoText)) {
      itemText = itemText
          .substring(0, itemText.length - infoText.length)
          .trim();
    }
    description = itemText;

    DateTime createdAt = DateTime.fromMillisecondsSinceEpoch(0);
    final String? dateHref = info
        ?.querySelector('a[href^="/date/"]')
        ?.attributes['href'];
    if (dateHref != null) {
      final RegExpMatch? dateMatch = RegExp(
        r'/date/(\d{4})-(\d{2})-(\d{2})',
      ).firstMatch(dateHref);
      if (dateMatch != null) {
        createdAt = DateTime.utc(
          int.parse(dateMatch.group(1)!),
          int.parse(dateMatch.group(2)!),
          int.parse(dateMatch.group(3)!),
        );
      }
    }

    return Post(
      id: yerfPostId(slug, fileName),
      file: file,
      sample: file,
      preview: preview.isEmpty ? file : preview,
      width: width,
      height: height,
      ext: _extensionOf(fileName),
      size: 0,
      variants: null,
      // No tags on yerf: the archive has no tag system.
      tags: const {'general': []},
      uploaderId: 0,
      uploaderName: author.isEmpty ? null : author,
      createdAt: createdAt,
      updatedAt: null,
      // No score on yerf: there are no favs or likes.
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: description,
      sources: [yerfGalleryUrl(slug)],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable yerf item', {'error': e});
    return null;
  }
}

/// The display name of the artist of a yerf artist-gallery page
/// (from the `<title>`, e.g. `Mary Minch - Yerf Historical
/// Archive`), or `null` when the page has none.
String? yerfArtistNameFromHtml(String html) {
  final String title = parse(html).querySelector('title')?.text.trim() ?? '';
  if (title.endsWith(' - Yerf Historical Archive')) {
    final String name = title
        .substring(0, title.length - ' - Yerf Historical Archive'.length)
        .trim();
    return name.isEmpty ? null : name;
  }
  return null;
}

/// Parses HTML text into a [Document]. Separated for tests.
Document yerfParseHtml(String html) => parse(html);

String _extensionOf(String fileName) {
  final int dot = fileName.lastIndexOf('.');
  if (dot < 0) return 'jpg';
  final String ext = fileName.substring(dot + 1).toLowerCase();
  if (ext.isEmpty || ext.length > 5 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
    return 'jpg';
  }
  return ext;
}
