/// HentaiDB (§996, Okami 2026-12-24 19:29 CST: «Y ve
/// como meter hentaidb y a otra que empezaba con t,
/// tomhentai creo»). One host, two faces that never mix:
/// Manga/Series reads only book/gallery cards, Streaming
/// lists only video/episode cards; a card with no clear
/// face signal shows in neither. Guest only — the domain
/// is new (registered 2026-09) with low trust signals, so
/// no password, account or website session is ever asked
/// for or offered, and no API key is invented. Bookmarks,
/// never a local like. NSFW always, hard prohibited block
/// in every surface. Routes are unverified from the VM
/// (domain blocked for fetch), so reads parse the guest
/// home/detail HTML by content signals and a wall or an
/// empty face answers honestly asking for a sanitized
/// HAR, never fake cards.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('HentaiDb');

const String hentaiDbBaseUrl = 'https://hentaidb.xyz';

class HentaiDbException implements Exception {
  const HentaiDbException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The two faces of the host. A card belongs to exactly
/// one face or to none; the faces never share a listing.
enum HentaiDbFace { manga, video }

/// Stable positive id from a path key (FNV-1a), registry
/// resolves it back within the run.
int hentaiDbId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _pathById = {};
final Map<int, Post> _knownPosts = {};

void registerHentaiDbPost(Post post, String path) {
  _pathById[post.id] = path;
  _knownPosts[post.id] = post;
}

String? hentaiDbPathForId(int id) => _pathById[id];
Post? hentaiDbKnownPost(int id) => _knownPosts[id];

/// §1032 detail already read in this run (book + pages),
/// keyed by path. Opening the pool from a loaded detail
/// must not refetch: Okami 2026-12-25 20:16 CST detail
/// painted, pool answered Failed on the second read.
final Map<String, ({Post post, List<Post> pages})> _detailByPath = {};

({Post post, List<Post> pages})? hentaiDbCachedDetail(String path) =>
    _detailByPath[path];

/// HAR reader route (§1009): /comics/<id>/read, pages
/// under /cm/<key>/. Only for comic detail paths.
String? hentaiDbReaderRoute(String path) {
  final List<String> seg = path.split('/').where((s) => s.isNotEmpty).toList();
  if (seg.length == 2 && seg.first == 'comics') return '$path/read';
  return null;
}

const Set<String> _reservedSegments = {
  'login',
  'register',
  'signup',
  'sign-in',
  'account',
  'profile',
  'settings',
  'search',
  'tag',
  'tags',
  'genre',
  'genres',
  'category',
  'categories',
  'artist',
  'artists',
  'random',
  'comments',
  'download',
  'dmca',
  'privacy',
  'terms',
  'about',
  'contact',
  'page',
};

const Set<String> _videoSegments = {
  'watch',
  'video',
  'videos',
  'episode',
  'episodes',
  'stream',
  'hentai',
  'ova',
  'ovas',
};

const Set<String> _mangaSegments = {
  'manga',
  'doujinshi',
  'gallery',
  'galleries',
  'book',
  'books',
  'read',
  'reader',
  'comic',
  'comics',
  'chapter',
  'chapters',
};

/// Face of a card from its path and visible text signals:
/// a duration/episode signal is video, a pages/chapter
/// signal is manga, path segments decide next, and no
/// signal means no face (shown nowhere, never guessed).
HentaiDbFace? hentaiDbFaceFor(String path, String text) {
  final List<String> seg = path
      .split('/')
      .where((s) => s.isNotEmpty)
      .map((s) => s.toLowerCase())
      .toList();
  if (seg.isEmpty || _reservedSegments.contains(seg.first)) return null;
  final String lower = text.toLowerCase();
  final bool videoText =
      RegExp(r'\b\d{1,2}:\d{2}(:\d{2})?\b').hasMatch(lower) ||
      lower.contains('episode') ||
      lower.contains('episodio') ||
      lower.contains('subtitled') ||
      lower.contains('subtitulado');
  final bool mangaText =
      RegExp(r'\b\d+\s*(pages?|páginas?|paginas?)\b').hasMatch(lower) ||
      lower.contains('chapter') ||
      lower.contains('capítulo') ||
      lower.contains('capitulo') ||
      lower.contains('doujinshi');
  // §1009 HAR routes: /comics/<id> books, /watch/<id>
  // and /s/<id> anime episodes/series, /3d/<id> clips.
  // /r34/<id> carries both galleries and animations
  // (API row v flag), so text decides there.
  if (seg.first == 'comics') return HentaiDbFace.manga;
  if (const {'watch', 's', '3d'}.contains(seg.first)) {
    return HentaiDbFace.video;
  }
  if (videoText && !mangaText) return HentaiDbFace.video;
  if (mangaText && !videoText) return HentaiDbFace.manga;
  if (seg.first == 'r34') return HentaiDbFace.manga;
  if (seg.any(_videoSegments.contains)) return HentaiDbFace.video;
  if (seg.any(_mangaSegments.contains)) return HentaiDbFace.manga;
  return null;
}

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in [
    'data-src',
    'data-lazy-src',
    'data-original',
    'data-url',
    'data-image',
    'data-full',
    'src',
  ]) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(hentaiDbBaseUrl).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(hentaiDbBaseUrl).resolve(first).toString();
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
  // §999 reader pages can be extensionless CDN URLs
  // (cover .jpg loaded, pool pages did not): accept the
  // page/image-shaped paths, never logos/avatars above.
  return RegExp(
    r'/(pages?|images?|img|comics?|galler(y|ies)|uploads?|media|cdn)/',
  ).hasMatch(lower);
}

/// Every reader page image URL a detail/reader document
/// carries (§999): img lazy attrs, picture srcset,
/// image anchors, background-image styles and image URLs
/// embedded in script JSON, in document order, deduped.
List<String> parseHentaiDbPageImages(String html) {
  final Document doc = parse(html);
  final List<String> images = [];
  void add(String? url) {
    if (url == null || !_isContentImage(url) || images.contains(url)) return;
    images.add(url);
  }

  for (final Element img in doc.querySelectorAll('img')) {
    add(_imgUrl(img));
  }
  for (final Element source in doc.querySelectorAll('picture source')) {
    final String? srcset = source.attributes['srcset'];
    if (srcset != null && srcset.trim().isNotEmpty) {
      add(
        Uri.parse(
          hentaiDbBaseUrl,
        ).resolve(srcset.split(',').first.trim().split(' ').first).toString(),
      );
    }
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    if (RegExp(
      r'\.(jpe?g|png|webp|gif|avif)(\?|$)',
    ).hasMatch(href.toLowerCase())) {
      add(Uri.parse(hentaiDbBaseUrl).resolve(href).toString());
    }
  }
  for (final Element el in doc.querySelectorAll('[style]')) {
    final String style = el.attributes['style'] ?? '';
    for (final RegExpMatch m in RegExp(
      r'url\(["\x27]?([^"\x27)]+)',
    ).allMatches(style)) {
      add(Uri.parse(hentaiDbBaseUrl).resolve(m.group(1)!).toString());
    }
  }
  for (final Element script in doc.querySelectorAll('script')) {
    final String text = script.text.replaceAll(r'\/', '/');
    for (final RegExpMatch m in RegExp(
      r'https?://[^\s"\x27]+\.(?:jpe?g|png|webp|gif|avif)(?:\?[^\s"\x27]*)?',
    ).allMatches(text)) {
      add(m.group(0));
    }
  }
  return images;
}

/// Reader route the detail page itself links to (§999),
/// discovered from its own anchors, never invented:
/// same comic id plus a read/reader/page segment.
String? parseHentaiDbReaderPath(String html, String path) {
  final Document doc = parse(html);
  final String id = path.split('/').lastWhere((s) => s.isNotEmpty);
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (uri == null || !isHentaiDbHost(uri.host)) continue;
    final String candidate = uri.path;
    if (candidate == path || !candidate.contains(id)) continue;
    final List<String> seg = candidate
        .split('/')
        .where((s) => s.isNotEmpty)
        .map((s) => s.toLowerCase())
        .toList();
    if (seg.any(
          const {'read', 'reader', 'page', 'pages', 'chapter'}.contains,
        ) ||
        uri.queryParameters.containsKey('page')) {
      return uri.hasQuery ? '$candidate?${uri.query}' : candidate;
    }
  }
  return null;
}

/// §1209 (Okami 2026-12-30 13:17 CST PC Manga:
/// «hentaidb no carga bien», titles/artists painted,
/// every cover a hexagon but one): the API row cover
/// is the full first page (/cm/<key>/001.webp), so
/// the grid requested sixty full-size pages at once
/// and most never landed. The site's own listing
/// cards paint the /i/320/ thumbnail of that same
/// page (HAR §1009/§1072 shape); the grid preview
/// uses it, file/sample keep the full page. A cover
/// already in /i/<width>/ form, or off the /cm/
/// shape, passes through untouched. Guest only.
String? hentaiDbThumbUrl(String? cover) {
  if (cover == null || cover.isEmpty) return cover;
  final Uri? uri = Uri.tryParse(cover);
  if (uri == null || !isHentaiDbHost(uri.host)) return cover;
  if (!uri.path.startsWith('/cm/')) return cover;
  return uri.replace(path: '/i/320${uri.path}').toString();
}

Post _bookPost({
  required String path,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  List<int> children = const [],
  String? description,
  Map<String, List<String>>? tagMap,
}) {
  final int id = hentaiDbId('book:$path');
  final Post post = Post(
    id: id,
    file: cover,
    sample: cover,
    // §1209: grid paints the site thumbnail, never
    // sixty full pages at once.
    preview: hentaiDbThumbUrl(cover),
    width: 0,
    height: 0,
    ext: 'jpg',
    size: 0,
    variants: null,
    tags:
        tagMap ??
        {
          'general': [for (final String t in tags) _tag(t)],
          if (artist != null && artist.isNotEmpty) 'artist': [_tag(artist)],
        },
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: description ?? title,
    sources: ['$hentaiDbBaseUrl$path'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerHentaiDbPost(post, path);
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: hentaiDbBaseUrl, post: post);

/// §1072 (Okami 2026-12-26 10:59 CST PC, detalle
/// «no artist» sin tags, pool «Page, not, found»:
/// «Hentaidb en manga tampoco tienen bien su
/// información»): a listing book card carries only
/// title/cover (artist when the card/API names it),
/// never tags/description/pages — it is a partial,
/// opening it must fetch the detail, never paint the
/// seeded card as the full post (nhentai §1065).
/// Detail books carry page children; page posts
/// carry their parent.
bool isHentaiDbPartialPost(Post post) {
  if (post.relationships.parentId != null ||
      post.relationships.children.isNotEmpty) {
    return false;
  }
  // §1107 (Okami 2026-12-27 02:30 CST PC Streaming:
  // «En streaming no cargan los videos de los
  // episodios», detalle «That HentaiDB book is not
  // loaded yet»): only a Manga book card is partial.
  // A Streaming episode opens as the synthetic
  // playlist post (negative id, /watch//r34//3d/
  // source, no children); calling it partial sent
  // its detail to the Manga book loader, which
  // knows no such id, and the episode never painted.
  // The two faces never mix (§996).
  if (post.id <= 0) return false;
  final String source = post.sources.firstOrNull ?? '';
  final String path = Uri.tryParse(source)?.path ?? source;
  final List<String> seg = path.split('/').where((e) => e.isNotEmpty).toList();
  if (seg.isEmpty) return true;
  // §1343: an R34 gallery card (positive book id;
  // the Streaming synthetic post is negative and
  // already excluded above) is a Manga partial
  // too, or opening it never fetched its detail.
  return _mangaSegments.contains(seg.first) || seg.first == 'r34';
}

/// §1072: a «Page not found» document (hidden-leg
/// 404 shape) is never a book: its h1 became the
/// pool name «Page, not, found» and its related
/// covers became the pages.
bool hentaiDbTitleIsNotFound(String title) {
  final String lower = title.trim().toLowerCase();
  return lower == 'page not found' ||
      lower == 'not found' ||
      lower.startsWith('404');
}

/// One parsed card of either face.
typedef HentaiDbCard = ({
  String path,
  String title,
  String? cover,
  HentaiDbFace face,
  String section,

  /// §1071 series-page metadata (studio = artist,
  /// synopsis, site tags); empty on listing cards,
  /// filled for episodes from their series page.
  String studio,
  String description,
  List<String> tags,
});

/// §1009 streaming/manga section of a real route:
/// anime episodes, R34 videos, 3D animations, comics.
String hentaiDbSectionForPath(String path) {
  final List<String> seg = path.split('/').where((s) => s.isNotEmpty).toList();
  return switch (seg.firstOrNull) {
    'watch' || 's' => 'Anime H',
    'r34' => 'R34',
    '3d' => '3D',
    _ => 'Comics',
  };
}

/// Cards from a listing page: anchors carrying a cover
/// image, classified by face. Reserved/account routes
/// and prohibited titles never show.
List<HentaiDbCard> parseHentaiDbCards(String html) {
  final Document doc = parse(html);
  final Map<String, HentaiDbCard> byPath = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri? uri = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isHentaiDbHost(uri.host)) continue;
    final String path = uri.path;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isContentImage(cover)) continue;
    String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    if (title.isEmpty) {
      title = path
          .split('/')
          .lastWhere((s) => s.isNotEmpty, orElse: () => '')
          .replaceAll('-', ' ');
    }
    final HentaiDbFace? face = hentaiDbFaceFor(path, '${a.text} $title');
    if (face == null) continue;
    if (prohibitedSignals(
      host: hentaiDbBaseUrl,
      tags: [title],
      description: title,
      rating: Rating.e,
    )) {
      continue;
    }
    // §1072 HAR listing card: <span class="cm">Artist
    // · N pages</span> names the artist the detail
    // dl repeats; the card used to drop it.
    String studio = '';
    if (face == HentaiDbFace.manga) {
      final String meta = a.querySelector('.cm')?.text.trim() ?? '';
      final RegExpMatch? m = RegExp(
        r'^(.+?)\s*·\s*\d+\s*pages?$',
      ).firstMatch(meta);
      if (m != null) studio = m.group(1)!.trim();
    }
    byPath.putIfAbsent(
      path,
      () => (
        path: path,
        title: title,
        cover: cover,
        face: face,
        section: hentaiDbSectionForPath(path),
        studio: studio,
        description: '',
        tags: const [],
      ),
    );
  }
  return byPath.values.toList();
}

/// Manga face only: book cards as pool posts.
List<Post> parseHentaiDbMangaList(String html) => [
  for (final HentaiDbCard card in parseHentaiDbCards(html))
    if (card.face == HentaiDbFace.manga)
      _bookPost(
        path: card.path,
        title: card.title,
        cover: card.cover,
        artist: card.studio.isEmpty ? null : card.studio,
      ),
].where((Post p) => !_prohibited(p)).toList();

/// Video face only: episode cards for Streaming.
List<HentaiDbCard> parseHentaiDbVideoList(String html) => [
  for (final HentaiDbCard card in parseHentaiDbCards(html))
    if (card.face == HentaiDbFace.video) card,
];

/// §1072 book metadata from the detail page itself
/// (HAR §1009: dl Artist/From/Parody/Pages/Language/
/// Added, ?tag= chips folded complete, og:description).
typedef HentaiDbBookMeta = ({
  String title,
  String artist,
  String group,
  String parody,
  String language,
  String pages,
  String description,
  Map<String, List<String>> tagMap,
});

HentaiDbBookMeta parseHentaiDbBookMeta(String html, String path) {
  final Document doc = parse(html);
  String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      path.split('/').last.replaceAll('-', ' ');
  // <title> shape «<title> - Hentai doujinshi, N pages
  // | HentaiDB» never becomes the book title.
  title = title
      .replaceFirst(RegExp(r'\s*\|\s*HentaiDB\s*$'), '')
      .replaceFirst(RegExp(r'\s*-\s*Hentai doujinshi.*$'), '')
      .trim();
  String artist = '';
  String group = '';
  String parody = '';
  String language = '';
  String pages = '';
  String added = '';
  for (final Element dt in doc.querySelectorAll('dt')) {
    final String label = dt.text.trim().toLowerCase();
    final String value = dt.parent?.querySelector('dd')?.text.trim() ?? '';
    if (value.isEmpty) continue;
    switch (label) {
      case 'artist' || 'artista':
        artist = value;
      case 'from' || 'group' || 'grupo' || 'circle':
        group = value;
      case 'parody' || 'parodia':
        parody = value;
      case 'language' || 'idioma':
        language = value;
      case 'pages' || 'páginas' || 'paginas':
        pages = value;
      case 'added':
        added = value;
    }
  }
  final List<String> tags = [];
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? link = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (link == null) continue;
    final Map<String, String> q = link.queryParameters;
    // §1009/§1072 HAR detail links are ?artist=/?group=/
    // ?parody=/?tag= on the listing route, never
    // /artist/<name> paths — that is why artist was
    // always «no artist».
    if (artist.isEmpty && (q['artist'] ?? '').trim().isNotEmpty) {
      artist = q['artist']!.trim();
    }
    if (group.isEmpty && (q['group'] ?? '').trim().isNotEmpty) {
      group = q['group']!.trim();
    }
    if (parody.isEmpty && (q['parody'] ?? '').trim().isNotEmpty) {
      parody = q['parody']!.trim();
    }
    final String? tag = q['tag'];
    if (tag != null && tag.trim().isNotEmpty && !tags.contains(tag.trim())) {
      tags.add(tag.trim());
    }
    final List<String> seg = link.pathSegments
        .where((String e) => e.isNotEmpty)
        .toList();
    if (seg.length >= 2 && const {'artist', 'artists'}.contains(seg.first)) {
      if (artist.isEmpty) {
        artist = a.text.trim().isEmpty ? seg[1] : a.text.trim();
      }
    }
  }
  String synopsis =
      doc
          .querySelector('meta[property="og:description"]')
          ?.attributes['content']
          ?.trim() ??
      doc
          .querySelector('meta[name="description"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  // og:description shape «<title>: N pages, in English.
  // Tags: A, B.» — the info line below carries pages/
  // language and the chips carry the tags, so the
  // repeated prefix is not a synopsis.
  if (synopsis.startsWith('$title:') && synopsis.contains('Tags:')) {
    synopsis = '';
  }
  final String info = [
    if (artist.isNotEmpty) artist,
    if (group.isNotEmpty) group,
    if (parody.isNotEmpty) parody,
    if (language.isNotEmpty) language,
    if (pages.isNotEmpty) '$pages páginas',
    if (added.isNotEmpty) added,
  ].join(' — ');
  final Map<String, List<String>> tagMap = {
    'general': [for (final String t in tags) _tag(t)],
    if (artist.isNotEmpty) 'artist': [_tag(artist)],
    if (parody.isNotEmpty) 'copyright': [_tag(parody)],
    if (group.isNotEmpty) 'contributor': [_tag(group)],
    if (language.isNotEmpty) 'meta': [_tag(language)],
  };
  return (
    title: title,
    artist: artist,
    group: group,
    parody: parody,
    language: language,
    pages: pages,
    description: [
      title,
      if (info.isNotEmpty) info,
      if (synopsis.isNotEmpty) synopsis,
    ].join('\n\n'),
    tagMap: tagMap,
  );
}

/// §1072 (Okami 2026-12-26 11:01 CST: «no esta poniendo
/// bien las paginas, esta poniendo portadas de los
/// animes de streaming en vez de poner las paginas
/// correspondientes de ese comic, manga o r34»): pages
/// are only this book's own /cm/<key>/NNN images. The
/// detail also carries related shelves and Streaming
/// series covers (/i/320/cm/<other>/…); when the cover
/// itself was the /i/320 thumb form, the own-pages
/// filter came back empty and every related cover was
/// kept as a page, skipping the reader. Now: own key
/// from the cover (thumb or full), full-size own pages
/// only, sorted; no full page means the cover alone,
/// which sends the detail to the reader route.
List<String> hentaiDbOwnPageImages(String html) {
  final List<String> images = parseHentaiDbPageImages(html);
  final RegExp cmKey = RegExp(r'/cm/([^/]+)/');
  final String? key = images
      .map((String u) => cmKey.firstMatch(u)?.group(1))
      .whereType<String>()
      .firstOrNull;
  if (key == null) return const [];
  final List<String> own = images
      .where((String u) => u.contains('/cm/$key/') && !u.contains('/i/'))
      .toList();
  int pageNo(String u) =>
      int.tryParse(
        RegExp(
              r'/(\d+)\.[a-z]+',
              caseSensitive: false,
            ).firstMatch(u)?.group(1) ??
            '',
      ) ??
      0;
  own.sort((String a, String b) => pageNo(a).compareTo(pageNo(b)));
  if (own.isNotEmpty) return own;
  // Cover only in thumb form: one page (the cover),
  // never the related/Streaming covers beside it.
  final String? cover = images
      .where((String u) => u.contains('/cm/$key/'))
      .firstOrNull;
  return cover == null ? const [] : [cover];
}

List<Post> _hentaiDbPagePosts(
  String path,
  HentaiDbBookMeta meta,
  List<String> images,
) {
  final int bookId = hentaiDbId('book:$path');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: hentaiDbId('page:$path:${i + 1}'),
        file: images[i],
        sample: images[i],
        preview: images[i],
        width: 0,
        height: 0,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: meta.tagMap,
        uploaderId: 0,
        uploaderName: meta.artist.isEmpty ? null : meta.artist,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '${meta.title} — página ${i + 1}',
        sources: ['$hentaiDbBaseUrl$path'],
        pools: [bookId],
        relationships: Relationships(
          parentId: bookId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (final Post page in pages) {
    registerHentaiDbPost(page, path);
  }
  return pages;
}

/// Manga detail: title, artist, tags, description and
/// this book's own reader pages (§1072).
({Post post, List<Post> pages}) parseHentaiDbDetail(String html, String path) {
  final HentaiDbBookMeta meta = parseHentaiDbBookMeta(html, path);
  final List<String> images = hentaiDbOwnPageImages(html);
  final List<Post> pages = _hentaiDbPagePosts(path, meta, images);
  final Post post = _bookPost(
    path: path,
    title: meta.title,
    cover: images.firstOrNull,
    artist: meta.artist.isEmpty ? null : meta.artist,
    children: [for (final Post p in pages) p.id],
    description: meta.description,
    tagMap: meta.tagMap,
  );
  return (post: post, pages: pages);
}

/// Video detail: the direct mp4 the page itself offers
/// (download anchor / video source), or null. Never a
/// guessed stream and never a download of anything else.
String? parseHentaiDbVideoStream(String html) {
  final Document doc = parse(html);
  for (final Element el in doc.querySelectorAll('video[src], source[src]')) {
    final String? src = el.attributes['src']?.trim();
    if (src != null && src.isNotEmpty) {
      return Uri.parse(hentaiDbBaseUrl).resolve(src).toString();
    }
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    if (href.toLowerCase().contains('.mp4')) {
      return Uri.parse(hentaiDbBaseUrl).resolve(href).toString();
    }
  }
  return null;
}

bool hentaiDbLooksLikeWall(String html) {
  final String lower = html.toLowerCase();
  // §1089: a solved detail page still carries the
  // Cloudflare challenge script (§915/§1069), so a
  // bare cf-challenge marker rejected the very page
  // the hidden leg had just cleared and the detail
  // fell to the wall message. Real book/series
  // content wins over lingering markers.
  if (lower.contains('/cm/') ||
      (lower.contains('<h1') &&
          (lower.contains('/comics/') ||
              lower.contains('/watch/') ||
              lower.contains('/s/')))) {
    return false;
  }
  // §1091 (Okami 2026-12-26 20:38 CST Android:
  // «Hentaidb no carga en streaming», Could not
  // browse): the solved Streaming home has no <h1>,
  // so §1089 content-wins never fired and the
  // lingering cf-challenge script rejected the very
  // listing the hidden leg had cleared. Card anchors
  // are content too; a real interstitial carries
  // none of them.
  int cardAnchors = 0;
  for (final String route in ['/s/', '/watch/', '/3d/', '/r34/', '/comics/']) {
    cardAnchors += route.allMatches(lower).length;
  }
  if (cardAnchors >= 3) return false;
  final String stripped = lower
      .split('challenge-platform/scripts/jsd')
      .join('');
  return stripped.contains('just a moment') ||
      stripped.contains('cf-challenge') ||
      stripped.contains('checking your browser') ||
      stripped.contains('attention required');
}

bool _looksLikeWall(String html) => hentaiDbLooksLikeWall(html);

const String _wallMessage =
    'HentaiDB respondió con comprobación de Cloudflare '
    'o sin tarjetas guest. No crees cuenta ni des tu '
    'contraseña en ese dominio nuevo; reintenta en un '
    'momento y, si sigue, exporta el log (línea '
    'HentaiDb leg) sin reenviar HAR ya servidos.';

/// §1044 (Okami 2026-12-25 20:43 CST): Streaming
/// answered Could not browse Cloudflare/sin tarjetas
/// while the HAR §1009 guest pages carry cards. The
/// Streaming face reads through a bare Dio (no app
/// agent, no browser agent) and the identity Dio sent
/// the app agent; Cloudflare walls both shapes on this
/// host, the VerComicsPorno §1007 failure. Every guest
/// read carries the HAR shape: browser agent matching
/// platform + own Referer, never a cookie (guest only,
/// §1038: no account/session/API key exists here).
Map<String, String> hentaiDbGuestHeaders({bool api = false}) => {
  'User-Agent': browserUserAgentForPlatform,
  'Referer': '$hentaiDbBaseUrl/',
  'Accept': api
      ? 'application/json'
      : 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  'Accept-Language': 'es-MX,es;q=0.9,en;q=0.8',
};

/// §1385 (Okami 2027-01-01 13:38 CST, Android build
/// §1352–§1375): /api/comics Dio 403, api-hidden
/// error status=null standing=comics in ~95 ms,
/// api-hidden standing=home burned the caller's
/// 25 s, then ~8 /comics/<id> Dio 403 in one burst.
/// The Dio wall was known only to enrichment
/// (§1337) and only after its 8 parallel workers
/// were already in flight, so every leg re-proved
/// the same wall; and the hidden caller timeout
/// (25 s) included serial-queue wait the executor
/// budget (20 s mobile) never counted, abandoning
/// a queued leg that then occupied the queue
/// (class §1316/§1372). One shared wall stamp:
/// any Dio 403/503/wall body arms it, later legs
/// go straight to the hidden guest leg, and
/// enrichment probes with ONE Dio read before any
/// fan-out. Guest only; no session exists here.

bool get _hentaiDbDioWalled =>
    _hentaiDbDioWallUntil != null &&
    DateTime.now().isBefore(_hentaiDbDioWallUntil!);

void _noteHentaiDbDioWall() {
  _hentaiDbDioWallUntil = DateTime.now().add(const Duration(minutes: 10));
}

/// §1385: a Dio read that answers again (the
/// §1351 listing-then-api-retry shape) clears the
/// stamp — the wall is proven gone, not assumed.
void _clearHentaiDbDioWall() {
  _hentaiDbDioWallUntil = null;
}

/// §1385: hidden legs whose failure is the helper
/// itself (not mounted yet / a prior leg still
/// pending / removed) get ONE warm retry on the
/// same standing; a refused fetch (status) or a
/// timeout never retries blind.
bool hentaiDbHiddenWarmRetry(Object error) {
  final String kind = hiddenSessionFailureOutcome(error);
  return kind == 'failed-pending' ||
      kind == 'failed-unsupported' ||
      kind == 'failed-state';
}

/// §1402 (Okami 2027-01-01 15:27 CST, Android build
/// §1376–§1394): api-hidden standing=comics timed
/// out at the caller's 40 s, standing=home burned
/// another 40 s, the sorted-listing hidden leg a
/// third 40 s — then plain Dio /comics answered
/// 60 posts in ~0.3 s (plain-retry) and enrichment
/// burst Dio detail 403s. A hidden timeout is the
/// host/queue, not the standing: the abandoned leg
/// may still occupy the serial queue, so every
/// repeat listing leg queued behind it and timed
/// out in turn (§1385 queue class, unswept across
/// standings/fallbacks). One timeout stamp: repeat
/// LISTING legs skip the hidden leg for 60 s and
/// fall through to the cheap plain-Dio retry at
/// once; a user-opened detail/reader never skips.
/// Guest only.
DateTime? _hentaiDbHiddenTimeoutUntil;

bool get _hentaiDbHiddenTimedOut =>
    _hentaiDbHiddenTimeoutUntil != null &&
    DateTime.now().isBefore(_hentaiDbHiddenTimeoutUntil!);

void _noteHentaiDbHiddenTimeout() {
  _hentaiDbHiddenTimeoutUntil = DateTime.now().add(const Duration(seconds: 60));
}

bool hentaiDbHiddenTimeout(Object error) =>
    hiddenSessionFailureOutcome(error) == 'failed-timeout';

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  bool hiddenLeg = true,
  bool listing = false,
}) async {
  if (_hentaiDbDioWalled && !hiddenLeg) {
    // §1385: wall already proven this run —
    // enrichment answers unknown at once, no fresh
    // Dio 403 to re-prove it. A user-opened page
    // (hiddenLeg) still tries Dio once: the top
    // listing read is itself the clearing leg
    // behind the §1351 api-retry.
    throw const HentaiDbException(_wallMessage);
  } else {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: hentaiDbGuestHeaders(),
        ),
        cancelToken: cancelToken,
      );
      final String html = response.data?.toString() ?? '';
      if (!_looksLikeWall(html)) {
        _clearHentaiDbDioWall();
        return html;
      }
      _noteHentaiDbDioWall();
      _logger.info('HentaiDb leg outcome=wall');
    } on DioException catch (e) {
      _logger.info(
        'HentaiDb leg outcome=error status=${e.response?.statusCode}',
      );
      if (e.response?.statusCode != 403 && e.response?.statusCode != 503) {
        rethrow;
      }
      _noteHentaiDbDioWall();
    }
  }
  // §1045 (Okami 2026-12-25 21:32 CST): Manga also
  // answered Failed Cloudflare on device even with the
  // §1044 HAR shape — plain HTTP is walled on this host
  // from the phone. Second leg: read the same guest
  // page inside the hidden WebView (real browser,
  // pattern Comix §1031/PawPalz §1021). Guest only: no
  // account/session is saved or offered; any clearance
  // stays inside the WebView transport.
  // §1089 (Okami 2026-12-26 20:29 CST Android: «Da
  // error al abrir un manga en hentaidb», detail
  // skeleton then the wall message): listing
  // enrichment (§1071/§1072) fanned 8 workers into
  // the hidden WebView, whose queue is sequential —
  // each queued read burned its 25 s timeout waiting
  // behind the others, and opening a book queued
  // behind the whole enrichment backlog, so the
  // detail itself timed out into the wall message
  // while the listing had loaded. Enrichment is
  // best-effort metadata: it reads Dio-only and
  // never occupies the hidden queue; the detail and
  // reader the user actually opened keep the hidden
  // leg, alone in the queue.
  final WebsiteDocumentReader? reader =
      hiddenLeg && !(listing && _hentaiDbHiddenTimedOut)
      ? websiteDocumentReader
      : null;
  if (hiddenLeg && listing && _hentaiDbHiddenTimedOut) {
    _logger.info('HentaiDb leg leg=hidden outcome=skipped-timeout');
  }
  if (reader != null) {
    for (int attempt = 0; attempt < 2; attempt++) {
      final Stopwatch watch = Stopwatch()..start();
      try {
        // §1385: caller bound = executor budget
        // (20 s mobile) + serial-queue slack, never
        // abandoning a queued leg in the queue.
        final String html = await reader(
          host: hentaiDbBaseUrl,
          url: url,
        ).timeout(const Duration(seconds: 40));
        if (html.isNotEmpty && !_looksLikeWall(html)) {
          _logger.info(
            'HentaiDb leg leg=hidden outcome=ok '
            'attempt=$attempt ms=${watch.elapsedMilliseconds}',
          );
          return html;
        }
        _logger.info(
          'HentaiDb leg leg=hidden outcome=empty '
          'attempt=$attempt ms=${watch.elapsedMilliseconds}',
        );
        break;
      } on Object catch (error) {
        _logger.info(
          'HentaiDb leg leg=hidden outcome=error '
          'kind=${hiddenSessionFailureOutcome(error)} '
          'attempt=$attempt ms=${watch.elapsedMilliseconds}',
        );
        if (hentaiDbHiddenTimeout(error)) {
          _noteHentaiDbHiddenTimeout();
        }
        if (attempt == 0 && hentaiDbHiddenWarmRetry(error)) continue;
        break;
      }
    }
  }
  throw const HentaiDbException(_wallMessage);
}

/// §1009 HAR API rows: comics/r34 rows carry
/// k/s/t/a/n/c/h (r34 adds v=1 for animations);
/// 3d rows carry id/s/t/p/d/m/v. Prohibited titles
/// never show, in either face.
/// §1069: tolerate the row containers the guest API
/// answers with on device (rows list, bare list,
/// data/items/comics/results).
List<dynamic> hentaiDbApiRows(String body) {
  final Object? decoded = jsonDecode(body);
  if (decoded is List) return decoded;
  if (decoded is Map) {
    for (final String key in ['rows', 'data', 'items', 'comics', 'results']) {
      if (decoded[key] is List) return decoded[key] as List<dynamic>;
    }
  }
  return const [];
}

List<HentaiDbCard> parseHentaiDbApiCards(
  String body, {
  required String section,
}) {
  // §1069: field spellings t/title/name, h/href/url/
  // path, c/p/cover/image/thumb. A body the hidden
  // leg fetched fine must not parse to zero and fall
  // through to the wall message.
  final List<dynamic> rows = hentaiDbApiRows(body);
  String field(Map<dynamic, dynamic> row, List<String> keys) {
    for (final String key in keys) {
      final String value = '${row[key] ?? ''}'.trim();
      if (value.isNotEmpty && value != 'null') return value;
    }
    return '';
  }

  final List<HentaiDbCard> cards = [];
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final String title = field(row, ['t', 'title', 'name']);
    if (title.isEmpty) continue;
    final bool isVideoRow = row['v'] == 1 || section == '3D';
    if (section == 'R34' && !isVideoRow) continue;
    // §1343 (Okami 2026-12-31 20:06 CST PC: «la
    // sección de r34 no funciona en manga, a pesar
    // de que en r34 hay tanto videos como comics»):
    // the same /api/r34 rows split by the v flag —
    // v=1 animations stay Streaming, v=0 galleries
    // are Manga books. Before, the galleries fell
    // between the faces and showed nowhere.
    if (section == 'R34Comics' && isVideoRow) continue;
    String path = field(row, ['h', 'href', 'url', 'path']);
    if (path.startsWith('http')) {
      path = Uri.tryParse(path)?.path ?? path;
    }
    if (path.isEmpty && section == 'Comics') {
      final String id = field(row, ['k', 'id']);
      if (id.isNotEmpty) path = '/comics/$id';
    }
    // §1120: /api/3d rows (HAR §1009) carry id/s/t/p
    // and no href; the detail route is /3d/<id>.
    if (path.isEmpty && section == '3D') {
      final String id = field(row, ['s', 'id', 'k']);
      if (id.isNotEmpty) path = '/3d/$id';
    }
    if (path.isEmpty) continue;
    if (!path.startsWith('/')) path = '/$path';
    // Faces never mix: the manga face keeps only book
    // routes, the video face never takes a book route.
    if (section == 'Comics' && !path.startsWith('/comics/')) continue;
    if (section == 'R34Comics' && !path.startsWith('/r34/')) continue;
    if (section != 'Comics' &&
        section != 'R34Comics' &&
        path.startsWith('/comics/')) {
      continue;
    }
    String coverRaw = field(row, [
      'c',
      'p',
      'cover',
      'image',
      'thumb',
      'thumbnail',
    ]);
    // §1120 (Okami 2026-12-27 18:12 CST: «en r34 ni
    // siquiera cargan bien las unicas que hay»): an
    // R34 row whose cover field arrives empty still
    // names its media folder in k (HAR row shape
    // c=/cm/<k>/cover.webp); derive that same cover
    // instead of painting the placeholder. A wrong
    // guess still lands on the placeholder through
    // the image error builder, never a fake card.
    if (coverRaw.isEmpty && (section == 'R34' || section == 'R34Comics')) {
      final String k = field(row, ['k']);
      if (k.isNotEmpty) coverRaw = '/cm/$k/cover.webp';
    }
    if (prohibitedSignals(
      host: hentaiDbBaseUrl,
      tags: [
        title,
        field(row, ['a', 'artist']),
      ],
      description: title,
      rating: Rating.e,
    )) {
      continue;
    }
    cards.add((
      path: path,
      title: title,
      cover: coverRaw.isEmpty
          ? null
          : Uri.parse(hentaiDbBaseUrl).resolve(coverRaw).toString(),
      face: section == 'Comics' || section == 'R34Comics'
          ? HentaiDbFace.manga
          : HentaiDbFace.video,
      section: section == 'R34Comics' ? 'R34' : section,
      studio: field(row, ['a', 'artist', 'studio']),
      description: '',
      tags: const [],
    ));
  }
  return cards;
}

/// §1340 (Okami 2026-12-31 19:52 CST, PC build
/// §1310–§1321 log): Video Home loaded (179 cards)
/// but the R34 folder answered empty every time —
/// api-dio 403, then api-hidden error in ~15 ms
/// standing on the guest home, wall=true, cards=0,
/// three entries in a row. The comics API already
/// stands on its own listing page first (§1069);
/// /api/r34 and /api/3d were the sisters left
/// standing on home, where the in-page fetch is
/// refused at once while the section page's own
/// XHR shape is the one the site itself sends.
/// Each API stands on its section page first and
/// retries standing on home, like comics.
List<String> hentaiDbApiStandings(String path) {
  final String section = path.contains('comics')
      ? 'comics'
      : path.contains('r34')
      ? 'r34'
      : path.contains('3d')
      ? '3d'
      : '';
  return [
    if (section.isNotEmpty) '$hentaiDbBaseUrl/$section',
    '$hentaiDbBaseUrl/',
  ];
}

/// §1340: the hidden JSON fetcher throws with its
/// HTTP status in the message; the api-hidden log
/// used to drop it, so a refused fetch and a dead
/// bridge read the same. Name the status only.
int? hentaiDbApiHiddenStatus(Object error) {
  final RegExpMatch? m = RegExp(r'status:(\d{3})').firstMatch(error.toString());
  return m == null ? null : int.tryParse(m.group(1)!);
}

Future<String> _fetchApi(
  Dio dio,
  String path,
  Map<String, String> query, {
  CancelToken? cancelToken,
}) async {
  final Uri uri = Uri.parse(
    '$hentaiDbBaseUrl$path',
  ).replace(queryParameters: query);
  if (_hentaiDbDioWalled) {
    _logger.info('HentaiDb leg leg=api-dio outcome=skipped-wall');
  } else {
    try {
      final Response<dynamic> response = await dio.get<dynamic>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.plain,
          headers: hentaiDbGuestHeaders(api: true),
        ),
        cancelToken: cancelToken,
      );
      final String body = response.data?.toString() ?? '';
      if (body.isNotEmpty && !_looksLikeWall(body)) {
        _clearHentaiDbDioWall();
        return body;
      }
      if (body.isNotEmpty) _noteHentaiDbDioWall();
    } on DioException catch (e) {
      _logger.info(
        'HentaiDb leg leg=api-dio outcome=error '
        'status=${e.response?.statusCode}',
      );
      if (e.response?.statusCode != 403 && e.response?.statusCode != 503) {
        rethrow;
      }
      _noteHentaiDbDioWall();
    }
  }
  // §1045: same hidden guest leg for the JSON API,
  // standing on the face page (Comics for manga, home
  // for video) so the XHR carries the site shape.
  final WebsiteJsonFetcher? fetcher = _hentaiDbHiddenTimedOut
      ? null
      : websiteJsonFetcher;
  if (_hentaiDbHiddenTimedOut) {
    _logger.info('HentaiDb leg leg=api-hidden outcome=skipped-timeout');
  }
  if (fetcher != null) {
    // §1069 (Okami 2026-12-26 00:49 CST: «Hentaidb no
    // funciona en manga» while Streaming home loaded):
    // standing on /comics can itself be the walled leg,
    // so the comics API retries standing on the guest
    // home that already clears. Guest only either way.
    final List<String> standings = hentaiDbApiStandings(path);
    for (final String standing in standings) {
      final String standingName = standing == '$hentaiDbBaseUrl/'
          ? 'home'
          : standing.split('/').last;
      for (int attempt = 0; attempt < 2; attempt++) {
        final Stopwatch watch = Stopwatch()..start();
        try {
          // §1385: executor budget + queue slack.
          final String body = await fetcher(
            pageUrl: standing,
            url: uri.toString(),
            headers: const {'Accept': 'application/json'},
          ).timeout(const Duration(seconds: 40));
          if (body.isNotEmpty && !_looksLikeWall(body)) {
            _logger.info(
              'HentaiDb leg leg=api-hidden outcome=ok '
              'standing=$standingName attempt=$attempt '
              'ms=${watch.elapsedMilliseconds}',
            );
            return body;
          }
          _logger.info(
            'HentaiDb leg leg=api-hidden outcome=empty '
            'standing=$standingName attempt=$attempt '
            'ms=${watch.elapsedMilliseconds}',
          );
          break;
        } on Object catch (error) {
          _logger.info(
            'HentaiDb leg leg=api-hidden outcome=error '
            'standing=$standingName attempt=$attempt '
            'kind=${hiddenSessionFailureOutcome(error)} '
            'status=${hentaiDbApiHiddenStatus(error)} '
            'ms=${watch.elapsedMilliseconds}',
          );
          if (hentaiDbHiddenTimeout(error)) {
            // §1402: timeout is host/queue, not the
            // standing — the home repeat only queues
            // behind the abandoned leg.
            _noteHentaiDbHiddenTimeout();
            break;
          }
          if (attempt == 0 && hentaiDbHiddenWarmRetry(error)) continue;
          break;
        }
      }
      if (_hentaiDbHiddenTimedOut) break;
    }
  }
  throw const HentaiDbException(_wallMessage);
}

/// §1337 (Okami 2026-12-31 19:38 CST, PC build
/// §1310–§1321 log): the listing itself loaded
/// (api-dio 403 → api-hidden ok, 60 books, covers
/// 60), but book enrichment was Dio-only (§1089,
/// so 60 reads never queued in the hidden session)
/// and plain HTTP is walled on this host: 60 detail
/// GETs answered 403 (a few 404), book-enrich
/// unknown=56 blocked=0 — tags/artist unknown on
/// every card, so the hard block could not fire
/// before paint, plus a burst of doomed requests.
/// Enrichment now circuit-breaks: the first Dio
/// wall stops the fan-out (and skips Dio for
/// 10 min), and every still-unknown detail is read
/// in ONE hidden batch — a single script standing
/// on /comics fetches the paths same-origin with
/// an in-page pool and returns only the metadata
/// snippet (h1, og meta, dl, ld+json, chip links)
/// the parsers read, never 60 queued legs (§1089
/// queue lesson kept) and never full pages through
/// the bridge. Guest only, no session saved.
String hentaiDbEnrichBatchScript(List<String> paths) =>
    '(function(){var paths=${jsonEncode(paths)};'
    r'''
function snip(html){try{var d=new DOMParser().parseFromString(html,'text/html');var parts=[];var h=d.querySelector('h1');if(h)parts.push(h.outerHTML);d.querySelectorAll('meta[property="og:title"],meta[property="og:description"],meta[name="description"]').forEach(function(m){parts.push(m.outerHTML);});d.querySelectorAll('dl').forEach(function(x){parts.push(x.outerHTML);});d.querySelectorAll('script[type="application/ld+json"]').forEach(function(x){parts.push(x.outerHTML);});d.querySelectorAll('a[href]').forEach(function(a){var href=a.getAttribute('href')||'';if(/[?&](tag|artist|group|parody|studio)=/.test(href))parts.push(a.outerHTML);});return parts.join('\n');}catch(e){return '';}}
var rows=new Array(paths.length);var next=0;
async function worker(){while(next<paths.length){var i=next++;var p=paths[i];try{var c=new AbortController();var t=setTimeout(function(){c.abort();},12000);var r=await fetch(p,{credentials:'include',signal:c.signal,headers:{'Accept':'text/html'}});clearTimeout(t);var text=r.ok?await r.text():'';rows[i]={path:p,status:r.status,html:r.ok?snip(text):''};}catch(e){rows[i]={path:p,status:0,html:''};}}}
Promise.all([worker(),worker(),worker(),worker(),worker(),worker()]).then(function(){post(JSON.stringify({outcome:'ok',rows:rows}));}).catch(function(){post(JSON.stringify({outcome:'error',rows:rows}));});
})();
''';

/// §1337: batch answer → path → metadata snippet.
/// Non-200 rows and wall snippets stay unknown,
/// never a guessed tag list.
Map<String, String> parseHentaiDbEnrichBatch(String body) {
  final Map<String, String> out = {};
  final Object? decoded = jsonDecode(body);
  if (decoded is! Map || decoded['rows'] is! List) return out;
  for (final Object? row in decoded['rows'] as List) {
    if (row is! Map) continue;
    final String path = '${row['path'] ?? ''}';
    final String html = '${row['html'] ?? ''}';
    if (path.isEmpty || html.isEmpty) continue;
    if ((row['status'] as num?)?.toInt() != 200) continue;
    if (_looksLikeWall(html)) continue;
    out[path] = html;
  }
  return out;
}

/// §1344 log amendment: rows=0 alone could not tell
/// aborted fetches (status 0, the §1344 race) from
/// refused ones (403 in-page). Count non-200 rows
/// only; paths/statuses per book never log.
int hentaiDbEnrichBatchRefused(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object {
    return 0;
  }
  if (decoded is! Map || decoded['rows'] is! List) return 0;
  int refused = 0;
  for (final Object? row in decoded['rows'] as List) {
    if (row is Map && (row['status'] as num?)?.toInt() != 200) refused++;
  }
  return refused;
}

DateTime? _hentaiDbDioWallUntil;

/// §1337 shared enrich transport for books (§1072)
/// and series (§1071): Dio first while it answers,
/// one hidden batch for whatever the wall refused.
Future<Map<String, String>> _fetchEnrichHtml(
  Dio dio,
  List<String> paths, {
  CancelToken? cancelToken,
}) async {
  final Map<String, String> out = {};
  final List<String> pending = paths.toSet().toList();
  if (pending.isEmpty) return out;
  if (_hentaiDbDioWalled) {
    _logger.info(
      'HentaiDb leg leg=enrich-dio outcome=skipped-wall '
      'paths=${pending.length}',
    );
  } else {
    int next = 0;
    bool walled = false;
    Future<void> worker({bool single = false}) async {
      while (!walled && next < pending.length) {
        final String path = pending[next++];
        try {
          out[path] = await _fetchHtml(
            dio,
            '$hentaiDbBaseUrl$path',
            cancelToken: cancelToken,
            hiddenLeg: false,
          );
        } on HentaiDbException {
          // First wall breaks the circuit: the rest
          // of the fan-out would only repeat the 403
          // burst in Okami's log.
          walled = true;
        } on Object {
          // 404/other: unknown for this path, the
          // hidden batch still gets its chance.
        }
        if (single) break;
      }
    }

    // §1385: ONE Dio probe first. The old 8-worker
    // fan-out was already in flight before the
    // first 403 could break the circuit — exactly
    // the ~8 detail 403s in Okami's log. Fan out
    // only after the probe answers.
    // §1402: the probe answered, then 8 parallel
    // detail reads burst 403 anyway (rate wall
    // the probe alone never trips). Three workers
    // keep enrichment moving without the burst;
    // the first 403 still breaks the circuit and
    // the rest go to the one hidden batch.
    await worker(single: true);
    if (!walled && next < pending.length) {
      await Future.wait([for (int i = 0; i < 3; i++) worker()]);
    }
  }
  final List<String> remaining = [
    for (final String path in pending)
      if (!out.containsKey(path)) path,
  ];
  if (remaining.isEmpty) return out;
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner == null) {
    _logger.info(
      'HentaiDb leg leg=enrich-hidden outcome=no-runner '
      'paths=${remaining.length}',
    );
    return out;
  }
  try {
    // Caller bound covers desktop readiness (~30 s)
    // plus the in-page pool (60 paths, 6 workers,
    // 12 s abort each) — class §1316.
    final String body = await runner(
      pageUrl: '$hentaiDbBaseUrl/comics',
      script: hentaiDbEnrichBatchScript(remaining),
      // §1344: the batch budget must reach the
      // executor (§1339 class) — without it the
      // runner's 40 s default could kill a slow
      // 60-path pool the caller allowed 90 s.
      timeout: const Duration(seconds: 80),
    ).timeout(const Duration(seconds: 90));
    final Map<String, String> batch = parseHentaiDbEnrichBatch(body);
    out.addAll(batch);
    _logger.info(
      'HentaiDb leg leg=enrich-hidden outcome=ok '
      'paths=${remaining.length} rows=${batch.length} '
      'refused=${hentaiDbEnrichBatchRefused(body)}',
    );
  } on Object catch (error) {
    _logger.info(
      'HentaiDb leg leg=enrich-hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'paths=${remaining.length}',
    );
  }
  return out;
}

final Map<String, HentaiDbBookMeta> _bookMetaByPath = {};
final Set<String> _bookBlockedPaths = {};

/// §1072: listing rows carry no tags, so a loli/shota
/// book painted until opened (series §1071, TMOHentai
/// §1052 pattern). Enrich each book from its detail
/// page (cached, 8 workers) before it paints:
/// prohibited books drop, artist/tags/description
/// fill the card. A page that cannot be read keeps
/// the card (unknown, logged) and opening it still
/// blocks — never a guessed tag list. Guest only.
Future<List<Post>> hentaiDbEnrichBookPosts(
  Dio dio,
  List<Post> books, {
  CancelToken? cancelToken,
}) async {
  final List<Post?> out = List.filled(books.length, null);
  int blocked = 0;
  int unknown = 0;
  // §1337: one shared transport (Dio circuit-break
  // + one hidden batch), never 60 Dio detail GETs
  // into the wall.
  final Map<String, String> fetched = await _fetchEnrichHtml(dio, [
    for (final Post book in books)
      if (hentaiDbPathForId(book.id) case final String path)
        if (!_bookMetaByPath.containsKey(path) &&
            !_bookBlockedPaths.contains(path))
          path,
  ], cancelToken: cancelToken);
  for (int i = 0; i < books.length; i++) {
    final Post book = books[i];
    final String? path = hentaiDbPathForId(book.id);
    if (path == null) {
      out[i] = book;
      continue;
    }
    if (_bookBlockedPaths.contains(path)) {
      blocked++;
      continue;
    }
    HentaiDbBookMeta? meta = _bookMetaByPath[path];
    if (meta == null) {
      final String? html = fetched[path];
      if (html == null) {
        unknown++;
        out[i] = book;
        continue;
      }
      meta = parseHentaiDbBookMeta(html, path);
      if (hentaiDbTitleIsNotFound(meta.title)) {
        unknown++;
        out[i] = book;
        continue;
      }
      _bookMetaByPath[path] = meta;
    }
    final Post filled = _bookPost(
      path: path,
      title: meta.title,
      // §1209: preview is the thumbnail now; the
      // enriched book keeps the full cover as file.
      cover: book.file ?? book.preview,
      artist: meta.artist.isEmpty ? book.uploaderName : meta.artist,
      description: meta.description,
      tagMap: meta.tagMap,
    );
    if (_prohibited(filled)) {
      _bookBlockedPaths.add(path);
      blocked++;
      continue;
    }
    out[i] = filled;
  }
  _logger.info(
    'HentaiDb leg face=manga outcome=book-enrich '
    'books=${books.length} blocked=$blocked unknown=$unknown',
  );
  return out.whereType<Post>().toList();
}

/// §1241 (Okami 2026-12-30 16:39 CST PC Manga,
/// tag:furry «No posts»: «la busqueda en hentaidb
/// no funciona»): the site's own chips are
/// ?tag=Furry / ?tag=Full%20Color / ?parody=Original
/// (HAR §1009 detail links), but the app's normalized
/// tags are lowercase, so tag:furry went out as
/// tag=furry and the case-sensitive listing answered
/// empty on both the API and HTML legs. A value typed
/// with its own capitals travels as typed; an
/// all-lowercase value takes the site chip case.
String hentaiDbSiteCase(String value) {
  final String v = value.trim();
  if (v.isEmpty || v != v.toLowerCase()) return v;
  return v
      .split(' ')
      .map(
        (String w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}',
      )
      .join(' ');
}

/// §1241 query builder, exposed for tests: tag:,
/// parody:, artist: and group: are the site's own
/// ?tag=/?parody=/?artist=/?group= chips (§1072);
/// artist:/group: used to be dropped silently, so
/// that search fell back to the Home listing.
Map<String, String> hentaiDbMangaQuery(String tags, {int page = 1}) {
  final Map<String, String> query = {'o': '${(page - 1) * 60}', 'n': '60'};
  final List<String> words = [];
  bool hot = false;
  for (final String token in tags.trim().split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    String chip(String prefix) =>
        hentaiDbSiteCase(token.substring(prefix.length).replaceAll('_', ' '));
    if (lower.startsWith('tag:')) {
      query['tag'] = chip('tag:');
    } else if (lower.startsWith('parody:')) {
      query['parody'] = chip('parody:');
    } else if (lower.startsWith('artist:')) {
      query['artist'] = chip('artist:');
    } else if (lower.startsWith('group:')) {
      query['group'] = chip('group:');
    } else if (lower == 'section:r34') {
      // §1343: Manga R34 section (galleries only).
      query['section'] = 'r34';
    } else if (lower == 'section:comics') {
      query['section'] = 'comics';
    } else if (lower.startsWith('order:')) {
      if (lower.contains('rank') ||
          lower.contains('score') ||
          lower.contains('popular')) {
        hot = true;
      } else {
        query['sort'] = 'new';
      }
    } else if (!token.contains(':') && !token.startsWith('-')) {
      words.add(token.replaceAll('_', ' '));
    }
  }
  if (words.isNotEmpty) query['q'] = words.join(' ');
  if (!hot &&
      !query.containsKey('sort') &&
      query.length == (query.containsKey('section') ? 3 : 2)) {
    query['sort'] = 'new';
  }
  return query;
}

/// §1009 manga face from the HAR routes: Home is
/// /comics?sort=new, Hot is the default popular
/// /comics, search /comics?q=, tags /comics?tag= and
/// pagination /api/comics?o=&n=60. Guest only.
Future<List<Post>> hentaiDbMangaSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final Map<String, String> query = hentaiDbMangaQuery(tags, page: page);
  final bool hasWords = query.containsKey('q');
  if (prohibitedSignals(
    host: hentaiDbBaseUrl,
    tags: [query['tag'] ?? '', query['q'] ?? ''],
    description: '',
    rating: Rating.e,
  )) {
    _logger.info('HentaiDb leg face=manga outcome=blocked page=$page');
    return const [];
  }
  Future<List<Post>> attempt(Map<String, String> attemptQuery) async {
    List<Post> posts = const [];
    // §1343: Manga R34 section — the galleries
    // (v=0) of /api/r34 as books, enriched and
    // hard-blocked like comics; the v=1 animations
    // stay in Streaming, faces never mix.
    if (attemptQuery['section'] == 'r34') {
      try {
        final String body = await _fetchApi(dio, '/api/r34', {
          'o': attemptQuery['o'] ?? '0',
          'n': attemptQuery['n'] ?? '60',
          if (!attemptQuery.containsKey('sort')) 'sort': 'popular',
          if (attemptQuery.containsKey('q')) 'q': attemptQuery['q']!,
        }, cancelToken: cancelToken);
        posts = [
          for (final HentaiDbCard card in parseHentaiDbApiCards(
            body,
            section: 'R34Comics',
          ))
            _bookPost(
              path: card.path,
              title: card.title,
              cover: card.cover,
              artist: card.studio.isEmpty ? null : card.studio,
            ),
        ].where((Post p) => !_prohibited(p)).toList();
      } on Object catch (e) {
        _logger.info(
          'HentaiDb leg face=manga section=r34 '
          'outcome=api-error '
          'status=${e is DioException ? e.response?.statusCode : null} '
          'wall=${e is HentaiDbException}',
        );
      }
      if (posts.isEmpty && page == 1) {
        final Uri uri = Uri.parse('$hentaiDbBaseUrl/r34').replace(
          queryParameters: {
            if (attemptQuery.containsKey('q')) 'q': attemptQuery['q']!,
          },
        );
        final String html = await _fetchHtml(
          dio,
          uri.toString(),
          cancelToken: cancelToken,
          listing: true,
        );
        posts = [
          for (final HentaiDbCard card in parseHentaiDbCards(html))
            if (card.face == HentaiDbFace.manga &&
                card.path.startsWith('/r34/'))
              _bookPost(
                path: card.path,
                title: card.title,
                cover: card.cover,
                artist: card.studio.isEmpty ? null : card.studio,
              ),
        ].where((Post p) => !_prohibited(p)).toList();
        _logger.info(
          'HentaiDb leg face=manga section=r34 '
          'outcome=html-fallback posts=${posts.length}',
        );
      }
      return posts;
    }
    try {
      final String body = await _fetchApi(dio, '/api/comics', {
        for (final MapEntry<String, String> e in attemptQuery.entries)
          if (e.key != 'section') e.key: e.value,
      }, cancelToken: cancelToken);
      posts = [
        for (final HentaiDbCard card in parseHentaiDbApiCards(
          body,
          section: 'Comics',
        ))
          _bookPost(
            path: card.path,
            title: card.title,
            cover: card.cover,
            artist: card.studio.isEmpty ? null : card.studio,
          ),
      ].where((Post p) => !_prohibited(p)).toList();
    } on Object catch (e) {
      _logger.info(
        'HentaiDb leg face=manga outcome=api-error '
        'status=${e is DioException ? e.response?.statusCode : null} '
        'wall=${e is HentaiDbException}',
      );
    }
    if (posts.isEmpty && page == 1) {
      final Uri uri = Uri.parse('$hentaiDbBaseUrl/comics').replace(
        queryParameters: {
          for (final MapEntry<String, String> e in attemptQuery.entries)
            if (e.key != 'o' && e.key != 'n' && e.key != 'section')
              e.key: e.value,
        },
      );
      try {
        final String html = await _fetchHtml(
          dio,
          uri.toString(),
          cancelToken: cancelToken,
          listing: true,
        );
        posts = parseHentaiDbMangaList(html);
      } on Object {
        // §1069: the sorted/search listing leg can wall
        // while plain /comics clears; one plain retry
        // before the honest wall message. Search/tag
        // queries keep their own route (no fake results).
        if (attemptQuery.containsKey('q') || attemptQuery.containsKey('tag'))
          rethrow;
        final String html = await _fetchHtml(
          dio,
          '$hentaiDbBaseUrl/comics',
          cancelToken: cancelToken,
          listing: true,
        );
        posts = parseHentaiDbMangaList(html);
        _logger.info(
          'HentaiDb leg face=manga outcome=plain-retry '
          'posts=${posts.length}',
        );
      }
    }
    return posts;
  }

  List<Post> posts = const [];
  Object? firstError;
  try {
    posts = await attempt(query);
  } on Object catch (e) {
    firstError = e;
  }
  // §1241: an empty (or walled) chip search retries
  // once with the lowercase form, in case that chip
  // is stored lowercase on the site; never a fake
  // Home listing. No retry form means the first
  // error stands.
  if (posts.isEmpty && page == 1) {
    final Map<String, String> lowerQuery = {
      for (final MapEntry<String, String> e in query.entries)
        e.key: const {'tag', 'parody', 'artist', 'group'}.contains(e.key)
            ? e.value.toLowerCase()
            : e.value,
    };
    if (lowerQuery.toString() != query.toString()) {
      _logger.info('HentaiDb leg face=manga outcome=chip-case-retry');
      posts = await attempt(lowerQuery);
      firstError = null;
    }
  }
  if (firstError != null) throw firstError;
  final bool hadPosts = posts.isNotEmpty;
  if (hadPosts) {
    posts = await hentaiDbEnrichBookPosts(dio, posts, cancelToken: cancelToken);
  }
  _logger.info(
    'HentaiDb leg face=manga outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'section=${query['section'] ?? 'comics'} '
    'page=$page posts=${posts.length} '
    'covers=${posts.where((Post p) => (p.preview ?? '').isNotEmpty).length}',
  );
  // §1343: an empty scroll page (an /api/r34 page of
  // animations only, say) is the honest end, never
  // the wall message under cards already painted.
  if (!hadPosts && page == 1 && !hasWords && !query.containsKey('tag')) {
    throw const HentaiDbException(_wallMessage);
  }
  return posts;
}

/// §1009 streaming face (Okami 2026-12-25 14:02 CST):
/// anime h episodes (/watch, series /s), R34 videos
/// (/api/r34 rows v=1) and 3D animations (/3d), never
/// mixed with the manga face. Guest only.
Future<List<HentaiDbCard>> hentaiDbVideoSearch(
  Dio dio, {
  String section = 'home',
  String query = '',
  // §1120 (Okami 2026-12-27 18:11 CST: «al scrolear
  // dejan de cargar nuevas», Categories Anime
  // H/R34/3D): scroll page, 1 = first. R34/3D read
  // their HAR APIs by offset o=(page-1)*60; the
  // Anime H HTML listing asks page/o and a repeated
  // first page deduplicates to an honest end in the
  // widget, never an endless scroll.
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final bool popular = section == 'popular';
  // §1108 (Okami 2026-12-27 02:31 CST: «Se repite la
  // home en categories en vez de separar Hentai, 3D y
  // R34»): a Categories folder asks for one face kind
  // only ('anime'/'r34'/'3d') and runs only that leg;
  // Home/Hot/search keep all three, faces never mixed
  // with Manga either way.
  final bool onlyAnime = section == 'anime';
  final bool onlyR34 = section == 'r34';
  final bool only3d = section == '3d';
  final bool oneKind = onlyAnime || onlyR34 || only3d;
  final String q = query.trim();
  // §1071: searching the blocked tags themselves
  // (loli, shota, tag:loli, tag:"shota"…) answers
  // empty without navigating the filter, no unlock.
  final String qNorm = q
      .toLowerCase()
      .replaceAll(RegExp(r'^(tag|genre|category):'), '')
      .replaceAll(RegExp(r'["_]'), ' ')
      .trim();
  if (q.isNotEmpty &&
      prohibitedSignals(
        host: hentaiDbBaseUrl,
        tags: [q, qNorm],
        description: '',
        rating: Rating.e,
      )) {
    _logger.info('HentaiDb leg face=video outcome=blocked');
    return const [];
  }
  final List<HentaiDbCard> cards = [];
  // Anime h: home/search HTML cards (/s, /watch).
  if (!oneKind || onlyAnime)
    try {
      final Uri animeUri = Uri.parse('$hentaiDbBaseUrl/').replace(
        queryParameters: {
          if (q.isNotEmpty) 'q': q,
          if (popular && q.isEmpty) 'sort': 'popular',
          if (page > 1) 'page': '$page',
          if (page > 1) 'o': '${(page - 1) * 60}',
        },
      );
      final String html = await _fetchHtml(
        dio,
        animeUri.toString(),
        cancelToken: cancelToken,
        listing: true,
      );
      cards.addAll(
        parseHentaiDbVideoList(
          html,
        ).where((HentaiDbCard c) => c.section == 'Anime H'),
      );
    } on Object catch (e) {
      // §1044: name the leg and its status; a bare
      // outcome=error could not tell wall from parser.
      _logger.info(
        'HentaiDb leg face=video section=anime outcome=error '
        'status=${e is DioException ? e.response?.statusCode : null} '
        'wall=${e is HentaiDbException}',
      );
    }
  // R34 videos only (v=1), never galleries.
  if (!oneKind || onlyR34)
    try {
      final int beforeR34 = cards.length;
      try {
        // §1351 (Okami 2026-12-31 21:04 CST, PC build
        // §1322–§1343 captura): the Streaming R34
        // folder answered Could not browse while the
        // same /api/r34 page in Manga (§1344 log) was
        // 59 galleries. The folder kept only v=1 rows
        // of ONE 60-row page: a page of galleries
        // alone left it empty into the wall message
        // even with animations behind it, and the
        // /r34 listing fallback carries no duration
        // signal for them (§1009). The folder scans
        // the next offsets (bounded, proven n=60
        // shape) until animations appear or a short
        // page ends the listing; mixed Home/Hot keep
        // the single page, Anime H/3D already paint.
        final int scanPages = onlyR34 ? 5 : 1;
        for (int scan = 0; scan < scanPages; scan++) {
          final String body = await _fetchApi(dio, '/api/r34', {
            'o': '${(page - 1 + scan) * 60}',
            'n': '60',
            if (popular || q.isNotEmpty) 'sort': 'popular',
            if (q.isNotEmpty) 'q': q,
          }, cancelToken: cancelToken);
          final int rows = hentaiDbApiRows(body).length;
          cards.addAll(parseHentaiDbApiCards(body, section: 'R34'));
          if (cards.length > beforeR34 || rows < 60) {
            if (scan > 0) {
              _logger.info(
                'HentaiDb leg face=video section=r34 '
                'outcome=scan pages=${scan + 1} '
                'cards=${cards.length - beforeR34}',
              );
            }
            break;
          }
        }
      } on Object catch (e) {
        // §1340: name the API leg, then the listing
        // HTML fallback below still gets its chance
        // (3D already had one; R34 was the sister
        // whose folder died empty when the API leg
        // was refused).
        _logger.info(
          'HentaiDb leg face=video section=r34 outcome=api-error '
          'status=${e is DioException ? e.response?.statusCode : null} '
          'wall=${e is HentaiDbException}',
        );
      }
      if (cards.length == beforeR34 && page == 1) {
        final Uri uriR34 = Uri.parse('$hentaiDbBaseUrl/r34').replace(
          queryParameters: {
            if (q.isNotEmpty) 'q': q,
            if (popular && q.isEmpty) 'sort': 'popular',
          },
        );
        final String html = await _fetchHtml(
          dio,
          uriR34.toString(),
          cancelToken: cancelToken,
          listing: true,
        );
        // Video face only: /r34/<id> galleries carry
        // no duration signal and stay out (§1009).
        final List<HentaiDbCard> listing = parseHentaiDbCards(html);
        final List<HentaiDbCard> fallback = listing
            .where(
              (HentaiDbCard c) =>
                  c.face == HentaiDbFace.video && c.section == 'R34',
            )
            .toList();
        _logger.info(
          'HentaiDb leg face=video section=r34 '
          'outcome=html-fallback cards=${fallback.length} '
          'listing=${listing.length}',
        );
        cards.addAll(fallback);
        // §1351 log amendment (Okami 2026-12-31
        // 21:06 CST): api-error, then html-fallback
        // cards=0 — the listing itself loaded (the
        // fallback ran) but carries no duration
        // signal, so its animations parse as
        // galleries. That listing navigation is also
        // the challenge-clearing leg: retry the API
        // once behind it, folder only, bounded.
        if (onlyR34 && fallback.isEmpty && listing.isNotEmpty) {
          try {
            final String body = await _fetchApi(dio, '/api/r34', {
              'o': '${(page - 1) * 60}',
              'n': '60',
              if (popular || q.isNotEmpty) 'sort': 'popular',
              if (q.isNotEmpty) 'q': q,
            }, cancelToken: cancelToken);
            final List<HentaiDbCard> retry = parseHentaiDbApiCards(
              body,
              section: 'R34',
            );
            _logger.info(
              'HentaiDb leg face=video section=r34 '
              'outcome=api-retry cards=${retry.length}',
            );
            cards.addAll(retry);
          } on Object catch (e) {
            _logger.info(
              'HentaiDb leg face=video section=r34 '
              'outcome=api-retry-error '
              'status=${e is DioException ? e.response?.statusCode : null} '
              'wall=${e is HentaiDbException}',
            );
          }
        }
      }
    } on Object catch (e) {
      // §1044: name the leg and its status; a bare
      // outcome=error could not tell wall from parser.
      _logger.info(
        'HentaiDb leg face=video section=r34 outcome=error '
        'status=${e is DioException ? e.response?.statusCode : null} '
        'wall=${e is HentaiDbException}',
      );
    }
  // 3D animations: the Categories folder reads the
  // HAR /api/3d rows by offset (§1120 scroll), the
  // mixed Home/Hot first page keeps the listing HTML
  // (detail short codes live only in its anchors).
  if (!oneKind || only3d)
    try {
      final int before3d = cards.length;
      if (only3d) {
        final String body = await _fetchApi(dio, '/api/3d', {
          'o': '${(page - 1) * 60}',
          'n': '60',
          if (popular || q.isNotEmpty) 'sort': 'popular',
          if (q.isNotEmpty) 'q': q,
        }, cancelToken: cancelToken);
        cards.addAll(parseHentaiDbApiCards(body, section: '3D'));
      }
      if (cards.length == before3d && page == 1) {
        final Uri uri3d = Uri.parse('$hentaiDbBaseUrl/3d').replace(
          queryParameters: {
            if (q.isNotEmpty) 'q': q,
            if (popular && q.isEmpty) 'sort': 'popular',
          },
        );
        final String html = await _fetchHtml(
          dio,
          uri3d.toString(),
          cancelToken: cancelToken,
          listing: true,
        );
        cards.addAll(
          parseHentaiDbVideoList(
            html,
          ).where((HentaiDbCard c) => c.section == '3D'),
        );
      }
    } on Object catch (e) {
      // §1044: name the leg and its status; a bare
      // outcome=error could not tell wall from parser.
      _logger.info(
        'HentaiDb leg face=video section=3d outcome=error '
        'status=${e is DioException ? e.response?.statusCode : null} '
        'wall=${e is HentaiDbException}',
      );
    }
  final List<HentaiDbCard> enriched = cards.isEmpty
      ? cards
      : await hentaiDbEnrichSeriesCards(dio, cards, cancelToken: cancelToken);
  _logger.info(
    'HentaiDb leg face=video outcome=${enriched.isEmpty ? 'empty' : 'ok'} '
    'section=$section page=$page cards=${enriched.length} '
    'covers=${enriched.where((HentaiDbCard c) => (c.cover ?? '').isNotEmpty).length}',
  );
  // §1120: an empty scroll page is the honest end of
  // the listing, never the wall message under cards
  // already painted.
  if (enriched.isEmpty && page == 1) {
    throw const HentaiDbException(_wallMessage);
  }
  return enriched;
}

/// §1071 (Okami 2026-12-26 10:32 CST, series Queen Bee
/// 2024 OVA 5 episodios: «no tiene los datos correctos,
/// en artist no dice queen bee y no viene la demas info
/// y descripción»): the series page itself names the
/// studio (HAR §1009: dl Studio/Listed, ?tag= chips,
/// meta/JSON-LD description and genres). Artist is the
/// studio, never the site name; the rest of the info
/// (year, episode count, synopsis, tags) travels with
/// every episode. Guest only, hard block intact.
typedef HentaiDbSeriesMeta = ({
  String title,
  String studio,
  String year,
  String description,
  List<String> tags,
  int episodes,
});

HentaiDbSeriesMeta parseHentaiDbSeriesMeta(String html) {
  final Document doc = parse(html);
  String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  String studio = '';
  String year = '';
  for (final Element dt in doc.querySelectorAll('dt')) {
    final String label = dt.text.trim().toLowerCase();
    final String value = dt.parent?.querySelector('dd')?.text.trim() ?? '';
    if (value.isEmpty) continue;
    if (label == 'studio' || label == 'estudio') studio = value;
    if (label == 'listed' || label == 'year' || label == 'año') {
      year = RegExp(r'\d{4}').firstMatch(value)?.group(0) ?? value;
    }
  }
  // ?studio= link is the same fact when the dl shape moves.
  if (studio.isEmpty) {
    for (final Element a in doc.querySelectorAll('a[href]')) {
      final Uri? uri = Uri.tryParse(
        Uri.parse(
          hentaiDbBaseUrl,
        ).resolve(a.attributes['href'] ?? '').toString(),
      );
      final String? value = uri?.queryParameters['studio'];
      if (value != null && value.trim().isNotEmpty) {
        studio = value.trim();
        break;
      }
    }
  }
  // HAR 2026-12-26 (Okami: «los tags no se muestran
  // completos hasta apretar el boton de all tags»):
  // every chip is already in the folded DOM (33 tags),
  // JSON-LD genre carries only the first 12 — chips
  // are the complete list, no button press needed.
  final List<String> tags = [];
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(a.attributes['href'] ?? '').toString(),
    );
    final String? value = uri?.queryParameters['tag'];
    if (value != null && value.trim().isNotEmpty) {
      final String tag = _tag(value);
      if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
    }
  }
  String description =
      doc
          .querySelector('meta[property="og:description"]')
          ?.attributes['content']
          ?.trim() ??
      doc
          .querySelector('meta[name="description"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  int episodes = 0;
  // JSON-LD TVSeries carries the clean synopsis/genres.
  for (final Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      final Object? decoded = jsonDecode(script.text);
      if (decoded is! Map) continue;
      if (title.isEmpty) title = '${decoded['name'] ?? ''}'.trim();
      final String synopsis = '${decoded['description'] ?? ''}'.trim();
      if (synopsis.isNotEmpty) description = synopsis;
      episodes = (decoded['numberOfEpisodes'] as num?)?.toInt() ?? episodes;
      final Object? genre = decoded['genre'];
      if (genre is List) {
        for (final Object? g in genre) {
          final String tag = _tag('$g');
          if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
        }
      }
    } on FormatException {
      continue;
    }
  }
  // Meta description prefixes «Watch <title> hentai
  // online, N episodes.» before the synopsis.
  description = description
      .replaceFirst(RegExp(r'^Watch .*? online, \d+ episodes?\.\s*'), '')
      .trim();
  final String info = [
    if (title.isNotEmpty) year.isEmpty ? title : '$title ($year)',
    if (studio.isNotEmpty) studio,
    if (episodes > 0) '$episodes episodios',
  ].join(' — ');
  return (
    title: title,
    studio: studio,
    year: year,
    description: [
      if (info.isNotEmpty) info,
      if (description.isNotEmpty) description,
    ].join('\n\n'),
    tags: tags,
    episodes: episodes,
  );
}

/// §1071 hard block, no unlock: a series whose complete
/// tag list carries loli/shota (or any minor signal)
/// never opens, lists or plays, in either face.
bool hentaiDbMetaProhibited(HentaiDbSeriesMeta meta) => prohibitedSignals(
  host: hentaiDbBaseUrl,
  tags: [meta.title, meta.studio, ...meta.tags],
  description: meta.description,
  rating: Rating.e,
);

final Map<String, HentaiDbSeriesMeta> _seriesMetaByPath = {};
final Set<String> _seriesBlockedPaths = {};

/// §1071: listing series cards carry no tags, so a
/// loli/shota series painted until opened. Enrich each
/// series card from its page (cached, 8 workers like
/// TMOHentai §1052) before it paints: prohibited
/// series drop, studio/description/tags fill the card.
/// A page that cannot be read keeps the card (unknown,
/// logged) and opening it still blocks — never a
/// guessed tag list.
Future<List<HentaiDbCard>> hentaiDbEnrichSeriesCards(
  Dio dio,
  List<HentaiDbCard> cards, {
  CancelToken? cancelToken,
}) async {
  final List<HentaiDbCard?> out = List.filled(cards.length, null);
  int blocked = 0;
  int unknown = 0;
  // §1337: same shared transport as books.
  final Map<String, String> fetched = await _fetchEnrichHtml(dio, [
    for (final HentaiDbCard card in cards)
      if (card.path.startsWith('/s/') &&
          !_seriesMetaByPath.containsKey(card.path) &&
          !_seriesBlockedPaths.contains(card.path))
        card.path,
  ], cancelToken: cancelToken);
  for (int i = 0; i < cards.length; i++) {
    final HentaiDbCard card = cards[i];
    if (!card.path.startsWith('/s/')) {
      out[i] = card;
      continue;
    }
    if (_seriesBlockedPaths.contains(card.path)) {
      blocked++;
      continue;
    }
    HentaiDbSeriesMeta? meta = _seriesMetaByPath[card.path];
    if (meta == null) {
      final String? html = fetched[card.path];
      if (html == null) {
        unknown++;
        out[i] = card;
        continue;
      }
      meta = parseHentaiDbSeriesMeta(html);
      _seriesMetaByPath[card.path] = meta;
    }
    if (hentaiDbMetaProhibited(meta)) {
      _seriesBlockedPaths.add(card.path);
      blocked++;
      continue;
    }
    out[i] = (
      path: card.path,
      title: card.title,
      cover: card.cover,
      face: card.face,
      section: card.section,
      studio: meta.studio,
      description: meta.description,
      tags: meta.tags,
    );
  }
  _logger.info(
    'HentaiDb leg face=video outcome=series-enrich '
    'cards=${cards.length} blocked=$blocked unknown=$unknown',
  );
  return out.whereType<HentaiDbCard>().toList();
}

/// §1009 series page (/s/<id>): its episode cards,
/// carrying the §1071 series metadata.
Future<List<HentaiDbCard>> hentaiDbSeriesEpisodes(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl$path',
    cancelToken: cancelToken,
  );
  final HentaiDbSeriesMeta meta = parseHentaiDbSeriesMeta(html);
  if (hentaiDbMetaProhibited(meta)) {
    _logger.info('HentaiDb leg face=video outcome=series-blocked');
    throw UnsupportedError(prohibitedContentMessage);
  }
  final List<HentaiDbCard> episodes = [
    for (final HentaiDbCard c in parseHentaiDbVideoList(html))
      if (c.path.startsWith('/watch/'))
        (
          path: c.path,
          title: c.title,
          cover: c.cover,
          face: c.face,
          section: c.section,
          studio: meta.studio,
          description: meta.description,
          tags: meta.tags,
        ),
  ];
  _logger.info(
    'HentaiDb leg face=video outcome=series '
    'episodes=${episodes.length} '
    'studio=${meta.studio.isEmpty ? 'none' : 'present'} '
    'tags=${meta.tags.length}',
  );
  return episodes;
}

Future<({Post post, List<Post> pages})> hentaiDbDetail(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) async {
  if (preferCache) {
    final cached = _detailByPath[path];
    if (cached != null && cached.pages.isNotEmpty) {
      _logger.info(
        'HentaiDb leg outcome=pool-cache pages=${cached.pages.length}',
      );
      return cached;
    }
  }
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl$path',
    cancelToken: cancelToken,
  );
  ({Post post, List<Post> pages}) detail = parseHentaiDbDetail(html, path);
  if (hentaiDbTitleIsNotFound(detail.post.description.split('\n').first)) {
    _logger.info('HentaiDb leg outcome=detail-not-found');
    throw const HentaiDbException(
      'HentaiDB respondió que esa obra no existe o no '
      'cargó guest. Reintenta en un momento; si sigue, '
      'exporta el log (línea HentaiDb leg).',
    );
  }
  String reader = 'none';
  // §1032: detail alone often carries only the cover;
  // the HAR reader route carries every /cm/ page. Try
  // the linked reader first, then the proven route.
  if (detail.pages.length <= 1) {
    final String? readerPath =
        parseHentaiDbReaderPath(html, path) ?? hentaiDbReaderRoute(path);
    if (readerPath != null) {
      reader = 'present';
      try {
        final String readerHtml = await _fetchHtml(
          dio,
          '$hentaiDbBaseUrl$readerPath',
          cancelToken: cancelToken,
        );
        final ({Post post, List<Post> pages}) read = parseHentaiDbDetail(
          readerHtml,
          path,
        );
        if (read.pages.length > detail.pages.length) {
          // §1072: reader pages inherit the detail meta
          // (artist/tags/description); the reader page
          // itself carries none, so its pages painted
          // «no artist» without tags.
          final HentaiDbBookMeta meta = parseHentaiDbBookMeta(html, path);
          final List<Post> pages = _hentaiDbPagePosts(
            path,
            meta,
            hentaiDbOwnPageImages(readerHtml),
          );
          detail = (
            post: _bookPost(
              path: path,
              title: meta.title,
              // §1209: full cover as file, thumb preview.
              cover:
                  detail.post.file ??
                  detail.post.preview ??
                  pages.first.file ??
                  pages.first.preview,
              artist: meta.artist.isEmpty ? null : meta.artist,
              children: [for (final Post p in pages) p.id],
              description: meta.description,
              tagMap: meta.tagMap,
            ),
            pages: pages,
          );
        }
      } on Object {
        // Reader wall/error: keep whatever detail carried,
        // never lose a loaded book to the second read.
        reader = 'wall';
      }
    }
  }
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'HentaiDb leg outcome=detail pages=${detail.pages.length} '
    'tags=${detail.post.allTags.length} '
    'artist=${detail.post.uploaderName == null ? 'none' : 'present'} '
    'reader=$reader',
  );
  if (detail.pages.isEmpty) {
    throw const HentaiDbException(
      'HentaiDB cargó la portada pero no entregó las '
      'páginas guest del lector. No crees cuenta en ese '
      'dominio nuevo; reintenta en un momento.',
    );
  }
  _detailByPath[path] = detail;
  return detail;
}

/// §1240 (Okami 2026-12-30 16:38 CST PC Manga:
/// «categories no funciona en hentaidb», Genres/
/// Themes/Formats vacío con el aviso ToonKotsu/
/// MangaDex): HentaiDB never had a branch in the
/// Manga Categories page, so it fell to the default
/// groups and the notice. Its own taxonomy is the
/// ?tag=/?parody= chips its guest listing/detail
/// pages serve (HAR §1009/§1072 shape, same links
/// the detail parser reads); Categories lists those,
/// prohibited names never listed, opening one runs
/// the proven tag:/parody: search. Guest only, no
/// sign-in invented (§1209).
typedef HentaiDbCategory = ({String name, String group, String query});

List<HentaiDbCategory> parseHentaiDbCategories(String html) {
  final Document doc = parse(html);
  final Map<String, HentaiDbCategory> byQuery = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? link = Uri.tryParse(
      Uri.parse(hentaiDbBaseUrl).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (link == null || !isHentaiDbHost(link.host)) continue;
    for (final (String param, String group) in [
      ('tag', 'Tags'),
      ('parody', 'Parodies'),
    ]) {
      final String name = (link.queryParameters[param] ?? '').trim();
      if (name.isEmpty) continue;
      if (prohibitedSignals(
        host: hentaiDbBaseUrl,
        tags: [name],
        description: name,
        rating: Rating.e,
      )) {
        continue;
      }
      final String query = '$param:${_tag(name)}';
      byQuery.putIfAbsent(
        query,
        () => (name: name, group: group, query: query),
      );
    }
  }
  final List<HentaiDbCategory> categories = byQuery.values.toList()
    ..sort((a, b) {
      final int byGroup = a.group.compareTo(b.group);
      return byGroup != 0
          ? byGroup
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return categories;
}

/// §1343 (Okami 2026-12-31 20:05 CST PC Manga
/// Categories, captura Parodies «No categories
/// answered yet.»: «no aparece nada en parodies en
/// manga de hentaidb»): the /comics listing serves
/// ?tag= filter chips but no ?parody= chips — those
/// live only on each book's detail (dl Parody +
/// ?parody= chip, HAR §1009/§1072). Parodies are
/// gathered from the listing books' own details
/// (already-enriched cache first, then the §1337
/// one-batch enrich transport), never invented.
/// Prohibited names never listed, hard block intact.
List<HentaiDbCategory> hentaiDbCategoriesWithParodies(
  List<HentaiDbCategory> base,
  Iterable<String> parodyNames,
) {
  final Map<String, HentaiDbCategory> byQuery = {
    for (final HentaiDbCategory c in base) c.query: c,
  };
  for (final String raw in parodyNames) {
    final String name = raw.trim();
    if (name.isEmpty) continue;
    if (prohibitedSignals(
      host: hentaiDbBaseUrl,
      tags: [name],
      description: name,
      rating: Rating.e,
    )) {
      continue;
    }
    final String query = 'parody:${_tag(name)}';
    byQuery.putIfAbsent(
      query,
      () => (name: name, group: 'Parodies', query: query),
    );
  }
  return byQuery.values.toList()..sort((a, b) {
    final int byGroup = a.group.compareTo(b.group);
    return byGroup != 0
        ? byGroup
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// §1343: the Manga sections of the host — Comics
/// (/comics books) and R34 (its galleries; the
/// animations stay in Streaming). Opening one runs
/// the section: search in the Manga face.
const List<HentaiDbCategory> hentaiDbMangaSections = [
  (name: 'Comics', group: 'Sections', query: 'section:comics'),
  (name: 'R34', group: 'Sections', query: 'section:r34'),
];

Future<List<HentaiDbCategory>> hentaiDbCategories(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$hentaiDbBaseUrl/comics',
    cancelToken: cancelToken,
  );
  List<HentaiDbCategory> categories = parseHentaiDbCategories(html);
  int parodyBooks = 0;
  if (!categories.any((c) => c.group == 'Parodies')) {
    // §1343: no parody chips on the listing — read
    // them off the books themselves. Cache from an
    // earlier Home enrich answers for free; the
    // rest go through the one hidden batch (§1337),
    // never 60 queued legs.
    final List<String> paths = [
      for (final HentaiDbCard card in parseHentaiDbCards(html))
        if (card.face == HentaiDbFace.manga && card.path.startsWith('/comics/'))
          card.path,
    ].take(60).toList();
    final List<String> names = [
      for (final HentaiDbBookMeta meta in _bookMetaByPath.values) meta.parody,
    ];
    final Map<String, String> fetched = await _fetchEnrichHtml(dio, [
      for (final String path in paths)
        if (!_bookMetaByPath.containsKey(path) &&
            !_bookBlockedPaths.contains(path))
          path,
    ], cancelToken: cancelToken);
    for (final MapEntry<String, String> e in fetched.entries) {
      final HentaiDbBookMeta meta = parseHentaiDbBookMeta(e.value, e.key);
      if (hentaiDbTitleIsNotFound(meta.title)) continue;
      _bookMetaByPath[e.key] = meta;
      names.add(meta.parody);
      // The detail snippet also carries its own
      // ?parody= chip link (§1337 snip).
      names.addAll([
        for (final HentaiDbCategory c in parseHentaiDbCategories(e.value))
          if (c.group == 'Parodies') c.name,
      ]);
      parodyBooks++;
    }
    categories = hentaiDbCategoriesWithParodies(categories, names);
  }
  categories = [...hentaiDbMangaSections, ...categories];
  _logger.info(
    'HentaiDb leg outcome=categories '
    'tags=${categories.where((c) => c.group == 'Tags').length} '
    'parodies=${categories.where((c) => c.group == 'Parodies').length} '
    'parodyBooks=$parodyBooks',
  );
  return categories;
}
