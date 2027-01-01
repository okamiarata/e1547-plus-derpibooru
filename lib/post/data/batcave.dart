/// BatCave (§1011, Okami 2026-12-25 14:00 CST HARs:
/// «has de batcave»): western comics reader,
/// Manga/Series only. HAR proves guest reads
/// (`is_logged:false` in the reader): Home
/// `/comix/page/N/`, Hot `/watched/`, Characters
/// `/characters/page/N/` + `/character/<id>-<slug>/`,
/// comic `/<id>-<slug>.html` with chapter links
/// `/reader/<newsId>/<chapterId>`, reader
/// `window.__DATA__` with signed page images, and
/// `/random/` redirecting to a comic. Search is the
/// site quicksearch form (`do=search`,
/// `subaction=search`, `story=<text>`). Optional
/// website session (site has login/favourites), no
/// API key invented, no local like (Bookmarks).
/// §1214 enmienda (Okami 2026-12-30 13:39 CST, PC
/// Manga signed in Home loads, no hearts:
/// «Con sesion si carga pero no tiene likes y no
/// sirven los favoritos»): the heart was excluded
/// as read-only (§1054) and `favorites()` had no
/// BatCave branch, falling to generic e621
/// `/favorites.json` (Weasyl §1195 twin). Now the
/// heart is the favourite toggle the comic page
/// itself serves, clicked in the seeded hidden
/// page and confirmed by its own state flip, and
/// Favorites follows the favourites/bookmarks
/// link the site nav itself serves — no route
/// guessed (the §1011 HARs were guest reads and
/// never covered the favourite flow). §1214 (Okami 2026-12-30 13:37 CST,
/// PC Manga build §1162–§1189, Anonymous Home
/// «Failed to load posts» Cloudflare: «batcave
/// tampoco funciona en guest»): the read leg was
/// Dio-only, so a Cloudflare wall on the guest Home
/// was final and the error told a guest to reconnect
/// a session never saved — the TMOHentai §1212 /
/// MyGallery §1162 shape, which never got their
/// hidden read leg here. A wall/403/503 now falls
/// to the hidden browser reading the same page
/// (guest as-is, saved session seeded cookies + Web
/// Storage when one exists, §1181 shape); only a
/// real page counts, never the wall itself.
/// Mixed catalogue: rating from adult
/// signals, safe comics stay; hard minor block
/// (§998 mixed) in list, detail and reader.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('BatCave');

const String batCaveBaseUrl = 'https://batcave.biz';

/// §1338: HAR-proven paged form, never bare
/// `/characters/` (sister of the /comix/ 404).
const String batCaveCharactersUrl = '$batCaveBaseUrl/characters/page/1/';

class BatCaveException implements Exception {
  const BatCaveException(this.message);
  final String message;
  @override
  String toString() => message;
}

int batCaveId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

/// Registry key: `comic:<id>-<slug>`,
/// `chapter:<newsId>/<chapterId>` or
/// `page:<newsId>/<chapterId>/<n>`.
final Map<int, String> _keyById = {};
final Map<int, Post> _knownPosts = {};

void registerBatCavePost(Post post, String key) {
  _keyById[post.id] = key;
  _knownPosts[post.id] = post;
}

String? batCaveKeyForId(int id) => _keyById[id];
Post? batCaveKnownPost(int id) => _knownPosts[id];

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(batCaveBaseUrl).resolve(value).toString();
    }
  }
  return null;
}

bool _isCover(String url) {
  final String lower = url.toLowerCase();
  return (lower.contains('/uploads/mini/') ||
          lower.contains('/uploads/posts/')) &&
      RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower);
}

/// Mixed catalogue rating: adult signals rate e,
/// mature/nsfw q, everything else safe so safe
/// western comics stay visible with NSFW off.
Rating batCaveRating(Iterable<String> signals) {
  final String text = signals.join(' ').toLowerCase();
  if (RegExp(
    r'\b(hentai|porn|erotica|explicit|adult only|18\+)\b',
  ).hasMatch(text)) {
    return Rating.e;
  }
  if (RegExp(r'\b(mature|nsfw|adult|erotic)\b').hasMatch(text)) {
    return Rating.q;
  }
  return Rating.s;
}

Post _comicPost({
  required int newsId,
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
  bool isFavorited = false,
}) {
  final Post post = Post(
    id: newsId,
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
      if (artist != null && artist.isNotEmpty) 'artist': [_tag(artist)],
    },
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: batCaveRating([title, ...tags]),
    favCount: 0,
    isFavorited: isFavorited,
    commentCount: 0,
    description: description.isEmpty ? title : '$title\n$description',
    sources: ['$batCaveBaseUrl/$newsId-$slug.html'],
    pools: [newsId],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerBatCavePost(post, 'comic:$newsId-$slug');
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: batCaveBaseUrl, post: post);

final RegExp _comicHref = RegExp(r'^/(\d+)-([a-z0-9][a-z0-9-]*)\.html$');

/// Comic cards from a listing (home/hot/search/
/// character): `/<id>-<slug>.html` anchors carrying
/// a cover. Chrome, characters and avatars are
/// never cards.
List<Post> parseBatCaveList(String html) {
  final Document doc = parse(html);
  final Map<int, Post> byId = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    if (!isBatCaveHost(uri.host)) continue;
    final RegExpMatch? match = _comicHref.firstMatch(uri.path);
    if (match == null) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isCover(cover)) continue;
    String title =
        img?.attributes['alt']?.trim() ??
        a.attributes['title']?.trim() ??
        a.text.trim().split('\n').first.trim();
    if (title.isEmpty) title = match.group(2)!.replaceAll('-', ' ');
    final Post post = _comicPost(
      newsId: int.parse(match.group(1)!),
      slug: match.group(2)!,
      title: title,
      cover: cover,
    );
    if (_prohibited(post)) continue;
    byId.putIfAbsent(post.id, () => post);
  }
  return byId.values.toList();
}

/// Characters A–Z first page for Categories:
/// `/character/<id>-<slug>/` with its portrait.
List<({String name, String query})> parseBatCaveCharacters(String html) {
  final Document doc = parse(html);
  final Map<String, String> byQuery = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    final RegExpMatch? match = RegExp(
      r'^/character/(\d+-[a-z0-9-]+)/$',
    ).firstMatch(uri.path);
    if (match == null) continue;
    final Element? img = a.querySelector('img');
    String name =
        img?.attributes['alt']?.trim() ??
        a.attributes['title']?.trim() ??
        a.text.trim().split('\n').first.trim();
    if (name.isEmpty) {
      name = match.group(1)!.split('-').skip(1).join(' ');
    }
    byQuery.putIfAbsent('character:${match.group(1)}', () => name);
  }
  return [
    for (final MapEntry<String, String> e in byQuery.entries)
      (name: e.value, query: e.key),
  ];
}

Post _chapterPost({
  required int newsId,
  required int chapterId,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  List<int> children = const [],
}) {
  final Post post = Post(
    id: batCaveId('chapter:$newsId/$chapterId'),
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
      if (artist != null && artist.isNotEmpty) 'artist': [_tag(artist)],
    },
    uploaderId: 0,
    uploaderName: artist,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: batCaveRating([title, ...tags]),
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$batCaveBaseUrl/reader/$newsId/$chapterId'],
    pools: [newsId],
    relationships: Relationships(
      parentId: newsId,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerBatCavePost(post, 'chapter:$newsId/$chapterId');
  return post;
}

/// Detail: title, cover, publisher/writer/artist/
/// year/characters as tags, chapters in reading
/// order (site lists newest first; Start Reading
/// duplicate dropped).
({Post post, List<Post> chapters}) parseBatCaveDetail(
  String html,
  int newsId,
  String slug,
) {
  final Document doc = parse(html);
  final String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.replaceAll(RegExp(r'\s*[—-].*$'), '')
          .trim() ??
      slug.replaceAll('-', ' ');
  final String? ogImage = doc
      .querySelector('meta[property="og:image"]')
      ?.attributes['content']
      ?.trim();
  final String? cover = ogImage == null
      ? null
      : Uri.parse(batCaveBaseUrl).resolve(ogImage).toString();
  final List<String> tags = [];
  String? artist;
  final Map<int, String> chapterTitles = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final Uri uri = Uri.parse(batCaveBaseUrl).resolve(href);
    if (!isBatCaveHost(uri.host)) continue;
    final RegExpMatch? reader = RegExp(
      r'^/reader/(\d+)/(\d+)$',
    ).firstMatch(uri.path);
    if (reader != null && int.parse(reader.group(1)!) == newsId) {
      final String label = a.text.trim();
      if (label.isNotEmpty && !label.contains('Start Reading')) {
        chapterTitles.putIfAbsent(int.parse(reader.group(2)!), () => label);
      }
      continue;
    }
    if (uri.path.startsWith('/ComicList/')) {
      final String label = a.text.trim();
      if (label.isNotEmpty && !tags.contains(label)) tags.add(label);
      if (uri.path.contains('a=') && label.isNotEmpty) artist ??= label;
    }
    final RegExpMatch? character = RegExp(
      r'^/character/\d+-([a-z0-9-]+)/$',
    ).firstMatch(uri.path);
    if (character != null) {
      final String label = a.text.trim().isEmpty
          ? character.group(1)!.replaceAll('-', ' ')
          : a.text.trim();
      if (!tags.contains(label)) tags.add(label);
    }
  }
  // Site lists chapters newest first; reading order
  // is the reverse.
  final List<Post> chapters = [
    for (final MapEntry<int, String> e
        in chapterTitles.entries.toList().reversed)
      _chapterPost(
        newsId: newsId,
        chapterId: e.key,
        title: e.value,
        cover: cover,
        tags: tags,
        artist: artist,
      ),
  ];
  final Post post = _comicPost(
    newsId: newsId,
    slug: slug,
    title: title,
    cover: cover,
    tags: tags,
    artist: artist,
    children: [for (final Post c in chapters) c.id],
    // §1214 enmienda: the detail page's own toggle
    // state (del/remove form served = favourited).
    isFavorited: batCaveDetailFavorited(html),
  );
  return (post: post, chapters: chapters);
}

/// Reader `window.__DATA__`: signed page images in
/// order, chapter list, post title/poster.
({List<Post> pages, String title}) parseBatCaveReader(
  String html, {
  required int newsId,
  required int chapterId,
  List<String> tags = const [],
  String? artist,
  String? cover,
}) {
  final int start = html.indexOf('window.__DATA__');
  Map<String, dynamic> data = const {};
  if (start >= 0) {
    final int brace = html.indexOf('{', start);
    if (brace >= 0) {
      int depth = 0;
      bool inString = false;
      bool escaped = false;
      for (int i = brace; i < html.length; i++) {
        final String c = html[i];
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (c == r'\') {
            escaped = true;
          } else if (c == '"') {
            inString = false;
          }
        } else if (c == '"') {
          inString = true;
        } else if (c == '{') {
          depth++;
        } else if (c == '}') {
          depth--;
          if (depth == 0) {
            try {
              data =
                  jsonDecode(html.substring(brace, i + 1))
                      as Map<String, dynamic>;
            } on Object catch (_) {
              data = const {};
            }
            break;
          }
        }
      }
    }
  }
  final String title =
      (data['post_title'] as String?)?.trim().isNotEmpty == true
      ? (data['post_title'] as String).trim()
      : 'BatCave';
  final List<String> images = [
    for (final Object? image in (data['images'] as List?) ?? const [])
      if (image is String && image.isNotEmpty) image,
  ];
  final int chapterPostId = batCaveId('chapter:$newsId/$chapterId');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: batCaveId('page:$newsId/$chapterId/${i + 1}'),
        file: images[i],
        sample: images[i],
        preview: images[i],
        width: 0,
        height: 0,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: {
          'general': [for (final String t in tags) _tag(t)],
          if (artist != null) 'artist': [_tag(artist)],
        },
        uploaderId: 0,
        uploaderName: artist,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: batCaveRating([title, ...tags]),
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página ${i + 1}',
        sources: ['$batCaveBaseUrl/reader/$newsId/$chapterId'],
        pools: [newsId],
        relationships: Relationships(
          parentId: chapterPostId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (int i = 0; i < pages.length; i++) {
    registerBatCavePost(pages[i], 'page:$newsId/$chapterId/${i + 1}');
  }
  return (pages: pages, title: title);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

/// §1214: a hidden answer counts only as a real
/// BatCave page, never the wall itself; real comic
/// cards / reader data win lingering wall markers
/// beside them (§1165 shape).
bool batCaveHtmlUsable(String html) {
  if (html.trim().isEmpty) return false;
  if (RegExp(r'/\d+-[a-z0-9-]+\.html').hasMatch(html) ||
      html.contains('/reader/') ||
      html.contains('window.__DATA__') ||
      html.contains('/character/')) {
    return true;
  }
  final String lower = html.toLowerCase();
  return !_looksLikeWall(html) &&
      (lower.contains('batcave') || lower.contains('og:title'));
}

/// §1214: read [url] in the hidden browser (real
/// browser agent; guest as-is, saved session seeded
/// cookies + Web Storage when one exists). Own host
/// only; null when no reader/unusable.
Future<String?> batCaveHiddenDocument(
  String url, {
  Map<String, String>? sessionHeaders,
}) async {
  if (!isBatCaveHost(Uri.tryParse(url)?.host ?? '')) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final String html = await reader(
    host: batCaveBaseUrl,
    url: url,
    seedCookies: hiddenSeedCookies(sessionHeaders),
    seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
  );
  return batCaveHtmlUsable(html) ? html : null;
}

Future<String?> _hiddenLeg(
  String url,
  int? status, {
  Map<String, String>? sessionHeaders,
  String variant = 'seeded',
}) async {
  final Stopwatch watch = Stopwatch()..start();
  final int seeded = hiddenSeedCookies(sessionHeaders).length;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  try {
    final String? hidden = await batCaveHiddenDocument(
      url,
      sessionHeaders: sessionHeaders,
    );
    _logger.info(
      'BatCave leg=hidden '
      'outcome=${hidden != null
          ? 'ok'
          : websiteDocumentReader == null
          ? 'no-reader'
          : 'unusable'} '
      // §1346: outcome=ok only meant usable (a page
      // mentioning BatCave); content= names whether
      // real cards/reader/character markers were
      // there, so a styled 404 no longer reads as a
      // loaded Home in the log.
      'content=${hidden != null && batCaveHtmlHasContent(hidden)} '
      'variant=$variant status=$status seeded=$seeded storage=$storage '
      'ms=${watch.elapsedMilliseconds}',
    );
    return hidden;
  } on Object catch (error) {
    _logger.info(
      'BatCave leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'variant=$variant status=$status seeded=$seeded storage=$storage '
      'ms=${watch.elapsedMilliseconds}',
    );
    return null;
  }
}

/// §1214 guest-honest wall error: a guest is never
/// told to reconnect a session never saved; a saved
/// session is never deleted over one wall.
String batCaveWalledError({required bool hasSession}) => hasSession
    ? 'BatCave respondió con comprobación de '
          'Cloudflare. Tu sesión guardada no se borró; '
          'reconecta la sesión web en Editar cuenta y '
          'confirma con la palomita, luego reintenta.'
    : 'BatCave no cargó como guest: respondió con '
          'comprobación de Cloudflare y la lectura '
          'guest tampoco pasó. Toca Retry; iniciar '
          'sesión web en Editar cuenta también puede '
          'ayudar.';

/// §1338: strong content markers — a styled 404
/// page mentioning BatCave never counts.
bool batCaveHtmlHasContent(String html) =>
    RegExp(r'/\d+-[a-z0-9-]+\.html').hasMatch(html) ||
    html.contains('/reader/') ||
    html.contains('window.__DATA__') ||
    html.contains('/character/');

/// §1346 (Okami 2026-12-31 20:49 CST, PC build
/// §1322–§1343, log Dio GET /comix/page/1/ 404,
/// hidden outcome=ok seeded=8): the §1338 paged
/// first page 404s on Dio exactly like the bare
/// form did — neither form was ever proven on Dio,
/// only /comix/page/N/ (N>=2) in the HARs, and
/// DataLife's canonical first page is the bare
/// category root the pagination links back to. A
/// 404 now tries the hidden leg on both forms
/// (real content only), so whichever form the site
/// itself serves page 1 on is the one that loads.
/// Characters sister, same shape.
String? batCaveAlternateFirstPageUrl(String url) {
  const Map<String, String> pairs = {
    '$batCaveBaseUrl/comix/page/1/': '$batCaveBaseUrl/comix/',
    '$batCaveBaseUrl/comix/': '$batCaveBaseUrl/comix/page/1/',
    '$batCaveBaseUrl/characters/page/1/': '$batCaveBaseUrl/characters/',
    '$batCaveBaseUrl/characters/': '$batCaveBaseUrl/characters/page/1/',
  };
  return pairs[url];
}

/// §1359 (Okami 2027-01-01 09:37 CST, PC build
/// §1344–§1351, log Dio /comix/page/1/ 404 and
/// hidden content=false status=404 seeded=8 on
/// both first-page forms): the §1346 limit fired,
/// but two honest legs were still untried before
/// asking for a Home HAR. (1) Guest hidden with
/// no seed: a stale saved jar can judge the
/// request before the route does (§1352 shape);
/// the HARs proved guest reads. (2) The site
/// root, the standing page the favourites script
/// and quicksearch already use (§1214): DLE's
/// main page is itself a comic listing, so if
/// /comix/ moved, the root still paints Home.
/// Root is comix-only; Characters never falls
/// back to a comic listing.
String? batCaveRootFallbackUrl(String url) =>
    url == '$batCaveBaseUrl/comix/page/1/' || url == '$batCaveBaseUrl/comix/'
    ? '$batCaveBaseUrl/'
    : null;

/// §1359: honest final error when every first-page
/// form 404s with no real content — names the one
/// capture that unlocks it instead of a generic
/// Cloudflare message or a bare Dio 404.
String batCaveFirstPage404Error() =>
    'BatCave respondió 404 en ambas formas de '
    'primera página, la raíz y el enlace de su '
    'propia navegación, con y sin sesión '
    'guardada (tu sesión no se borró). El sitio '
    'sirve otra forma de Home: un HAR sanitizado '
    'de abrir Home en el navegador lo desbloquea '
    '(redacta Cookie/Authorization/CSRF/tokens '
    'también en body/URLs).';

/// §1392 (Okami 2027-01-01 14:17 CST, PC build
/// §1352–§1375, log Dio /comix/page/1/ 404 and
/// hidden content=false status=404 twice, no
/// variant=): that PC binary predates §1359, so
/// guest/root legs never ran there. One honest
/// leg was still untried before the Home HAR:
/// stand on the root and follow the Comix /
/// Characters link the site's own nav serves
/// (§1214 favourites shape) — whatever first-page
/// form the site itself links is the one that
/// loads, never a guessed DLE route.
String batCaveNavScript({required bool characters}) => """
(function(){
  var want = ${characters ? "'characters'" : "'comix'"};
  var deadline = Date.now() + 22000;
  var clicked = false;
  var poll = function(){
    var html = document.documentElement ? document.documentElement.outerHTML : '';
    var cards = /\\/\\d+-[a-z0-9-]+\\.html/.test(html) ||
      html.indexOf('/character/') >= 0;
    if (clicked && cards) {
      post(JSON.stringify({outcome: 'ok', path: location.pathname, html: html}));
      return;
    }
    if (!clicked) {
      // §1401: exact nav form wins over any href merely
      // containing the segment (pagination/footer links
      // could be clicked first on Android's DOM order).
      var exact = null, loose = null;
      document.querySelectorAll('a[href]').forEach(function(a){
        var href = (a.getAttribute('href') || '').toLowerCase();
        var text = (a.textContent || '').trim().toLowerCase();
        if (/doaction=(add|del)/.test(href)) return;
        var path = href.replace(/^https?:\/\/[^/]+/, '').split(/[?#]/)[0];
        if (!exact && (path === '/' + want + '/' ||
            path === '/' + want + '/page/1/' ||
            text === want || text === 'comics')) exact = a;
        else if (!loose && path.indexOf('/' + want + '/') === 0) loose = a;
      });
      var link = exact || loose;
      if (link) { clicked = true; link.click(); }
      else if (cards) {
        // §1401: root itself is the listing and serves
        // no nav link — its real cards count, never a
        // no-link failure over a loaded Home.
        post(JSON.stringify({outcome: 'ok', path: location.pathname, html: html}));
        return;
      }
      else if (Date.now() > deadline) {
        post(JSON.stringify({outcome: 'no-link', path: location.pathname, html: ''}));
        return;
      }
    }
    if (Date.now() > deadline) {
      post(JSON.stringify({outcome: 'no-content', path: location.pathname, html: ''}));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
""";

Future<String?> _hiddenNavLeg(
  String url,
  int? status, {
  Map<String, String>? sessionHeaders,
  required String variant,
}) async {
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final int seeded = hiddenSeedCookies(sessionHeaders).length;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  if (runner == null) {
    _logger.info(
      'BatCave leg=hidden outcome=no-runner variant=$variant '
      'status=$status seeded=$seeded storage=$storage',
    );
    return null;
  }
  try {
    final String text = await runner(
      pageUrl: '$batCaveBaseUrl/',
      script: batCaveNavScript(
        characters: url.contains('/characters'),
      ),
      waitForLoad: true,
      timeout: const Duration(seconds: 35),
      seedCookies: hiddenSeedCookies(sessionHeaders),
      seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
    ).timeout(const Duration(seconds: 45));
    final Object? decoded = jsonDecode(text);
    final String outcome = decoded is Map
        ? '${decoded['outcome'] ?? 'error'}'
        : 'error';
    final String path = decoded is Map ? '${decoded['path'] ?? ''}' : '';
    final String html = decoded is Map ? '${decoded['html'] ?? ''}' : '';
    final bool content = batCaveHtmlHasContent(html);
    _logger.info(
      'BatCave leg=hidden outcome=$outcome content=$content '
      'variant=$variant path=$path status=$status '
      'seeded=$seeded storage=$storage',
    );
    return content ? html : null;
  } on Object catch (error) {
    _logger.info(
      'BatCave leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'variant=$variant status=$status seeded=$seeded storage=$storage',
    );
    return null;
  }
}

/// §1401 (Okami 2027-01-01 15:22 CST, Android
/// build §1376–§1394, log Dio /comix/page/1/ 404):
/// §1392's eight legs ran strictly in series on
/// the one mobile hidden queue — seeded/alt, then
/// the same two guest, root seeded/guest, nav
/// seeded/guest — each reader leg up to its 20 s
/// executor budget, so root/nav (the distinct
/// routes) sat behind four repeats of forms PC
/// already proved 404, and with no saved session
/// seeded and guest were literally the same leg
/// run twice. Distinct routes first with the
/// session, guest repeats last, identical legs
/// deduped when there is no seed at all.
List<String> batCaveHiddenLegPlan(
  String url, {
  required bool hasSession,
}) {
  final bool firstPage = batCaveAlternateFirstPageUrl(url) != null;
  if (!firstPage) return const ['seeded'];
  final bool comix = batCaveRootFallbackUrl(url) != null;
  return [
    'seeded',
    'seeded-alt',
    if (comix) 'root',
    'nav',
    if (hasSession) ...[
      'guest',
      'guest-alt',
      if (comix) 'root-guest',
      'nav-guest',
    ],
  ];
}

/// §1359/§1392/§1401: hidden content legs in
/// [batCaveHiddenLegPlan] order. Only real
/// content counts, never a styled 404.
Future<String?> _hiddenContentLegs(
  String url,
  int? status, {
  Map<String, String>? sessionHeaders,
}) async {
  final String? alternate = batCaveAlternateFirstPageUrl(url);
  final String? root = batCaveRootFallbackUrl(url);
  final bool hasSession =
      hiddenSeedCookies(sessionHeaders).isNotEmpty ||
      customHostWebStorageRawEntries(sessionHeaders).isNotEmpty;
  for (final String variant in batCaveHiddenLegPlan(
    url,
    hasSession: hasSession,
  )) {
    final bool guest = variant.contains('guest');
    final Map<String, String>? headers = guest ? null : sessionHeaders;
    final String? hidden;
    if (variant.startsWith('nav')) {
      hidden = await _hiddenNavLeg(
        url,
        status,
        sessionHeaders: headers,
        variant: variant,
      );
    } else {
      final String legUrl = variant.startsWith('root')
          ? root!
          : variant.endsWith('-alt')
          ? alternate!
          : url;
      hidden = await _hiddenLeg(
        legUrl,
        status,
        sessionHeaders: headers,
        variant: variant,
      );
    }
    if (hidden != null && batCaveHtmlHasContent(hidden)) return hidden;
  }
  return null;
}

/// §1346: a route family whose Dio leg already
/// 404/walled while the hidden leg served real
/// content goes straight to the hidden leg for a
/// while instead of burning the condemned Dio
/// attempt (and its error log) on every entry —
/// the ToonKotsu §1336 shape, per first path
/// segment so a walled listing never hides a
/// working detail route.
final Map<String, DateTime> _batCaveDioWalledAt = {};

String _batCaveRouteFamily(String url) =>
    Uri.tryParse(url)?.pathSegments.firstOrNull ?? '';

bool _batCaveDioWalled(String url) {
  final DateTime? at = _batCaveDioWalledAt[_batCaveRouteFamily(url)];
  return at != null &&
      DateTime.now().difference(at) < const Duration(minutes: 10);
}

void _batCaveRememberDioWall(String url) {
  _batCaveDioWalledAt[_batCaveRouteFamily(url)] = DateTime.now();
}

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final bool hasSession =
      hiddenSeedCookies(sessionHeaders).isNotEmpty ||
      customHostWebStorageRawEntries(sessionHeaders).isNotEmpty;
  Future<String> hiddenOrThrow(int? status) async {
    final String? hidden = await _hiddenLeg(
      url,
      status,
      sessionHeaders: sessionHeaders,
    );
    if (hidden != null) return hidden;
    throw BatCaveException(batCaveWalledError(hasSession: hasSession));
  }

  if (_batCaveDioWalled(url)) {
    // §1359: same honest legs as the 404 path
    // (guest/root included), never seeded-only.
    final String? hidden = await _hiddenContentLegs(
      url,
      null,
      sessionHeaders: sessionHeaders,
    );
    if (hidden != null) return hidden;
    // Hidden leg failed too: fall through to Dio,
    // which may have recovered.
    _batCaveDioWalledAt.remove(_batCaveRouteFamily(url));
  }
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html) && !batCaveHtmlUsable(html)) {
      _logger.info('BatCave leg outcome=wall');
      return await hiddenOrThrow(response.statusCode);
    }
    return html;
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info('BatCave leg outcome=error status=${e.response?.statusCode}');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      return hiddenOrThrow(e.response?.statusCode);
    }
    if (e.response?.statusCode == 404) {
      // §1338/§1346/§1359: hidden legs on both
      // first-page forms, guest without the saved
      // jar, then the site root — only real
      // content counts; a form that serves it
      // remembers the Dio wall for its family.
      final String? hidden = await _hiddenContentLegs(
        url,
        404,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null) {
        _batCaveRememberDioWall(url);
        return hidden;
      }
      if (batCaveAlternateFirstPageUrl(url) != null) {
        throw BatCaveException(batCaveFirstPage404Error());
      }
    }
    rethrow;
  }
}

/// §1338 (Okami 2026-12-31 19:40 CST, PC build
/// §1310–§1321, log Dio GET /comix/ 404 twice):
/// page 1 used the bare `/comix/` the HARs never
/// proved — they proved `/comix/page/N/` — and
/// _fetchHtml only fell to the hidden leg on
/// 403/503, so the 404 was final. Home page 1 now
/// uses the proven `/comix/page/1/` (Characters
/// sister `/characters/page/1/`, same HAR shape),
/// and a Dio 404 falls to the hidden leg, counting
/// only a page with real cards/reader/character
/// content, never a styled 404.
/// Listing route: empty = Home `/comix/page/1/`,
/// `order:score` = Hot `/watched/` (page 1 only,
/// pagination unproven), `character:<id>-<slug>`,
/// `publisher:<id>`/`writer:<name>`/`artist:<name>`/
/// `year:<yyyy>` via proven `/ComicList/` links.
/// Plain text is the quicksearch form, not a route.
String? batCaveListUrl(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final bool hot = words.any(
    (w) => w.toLowerCase() == 'order:rank' || w.toLowerCase() == 'order:score',
  );
  final List<String> rest = [
    for (final String w in words)
      if (!w.toLowerCase().startsWith('order:')) w,
  ];
  if (rest.isEmpty) {
    if (hot) return page <= 1 ? '$batCaveBaseUrl/watched/' : null;
    return '$batCaveBaseUrl/comix/page/${page <= 1 ? 1 : page}/';
  }
  if (rest.length == 1 && rest.first.contains(':')) {
    final int colon = rest.first.indexOf(':');
    final String key = rest.first.substring(0, colon).toLowerCase();
    final String value = rest.first.substring(colon + 1);
    switch (key) {
      case 'character':
        return page <= 1 ? '$batCaveBaseUrl/character/$value/' : null;
      case 'publisher':
        return page <= 1 ? '$batCaveBaseUrl/ComicList/p=$value/' : null;
      case 'writer':
        return page <= 1
            ? '$batCaveBaseUrl/ComicList/w=${Uri.encodeComponent(value.replaceAll('_', ' '))}/'
            : null;
      case 'artist':
        return page <= 1
            ? '$batCaveBaseUrl/ComicList/a=${Uri.encodeComponent(value.replaceAll('_', ' '))}/'
            : null;
      case 'year':
        return page <= 1 ? '$batCaveBaseUrl/ComicList/y=$value/' : null;
    }
  }
  return null;
}

/// §1214 enmienda: favourite state the comic page
/// itself serves — a del/remove toggle means the
/// account already favourited it; an add toggle
/// (or none, guest) means not.
bool batCaveDetailFavorited(String html) {
  final String lower = html.toLowerCase();
  // §1239: BatCave is DataLife Engine — the served
  // toggle is doFavorites('<id>', 'minus') /
  // doaction=del, never the doDelFavorites shape
  // §1214 guessed, so favourited never read true.
  return RegExp(r"dofavorites\(\s*'\d+'\s*,\s*'minus'").hasMatch(lower) ||
      lower.contains('doaction=del') ||
      lower.contains('dodel') && lower.contains('favorite') ||
      lower.contains('del-favorites') ||
      lower.contains('remove from favorites') ||
      lower.contains('remove from favourites') ||
      lower.contains('remove from bookmarks');
}

/// §1214 enmienda: click the favourite/bookmark
/// toggle the comic page itself serves and confirm
/// the state flip in its own label/onclick; no
/// signed route is forged. Already in the desired
/// state is ok; an unrecognised toggle is never
/// clicked blind (it could remove a favourite).
String batCaveToggleScript({required bool favorite, int? newsId}) =>
    """
(function(){
  var want = ${favorite ? 'true' : 'false'};
  var wantId = ${newsId ?? 'null'};
  var deadline = Date.now() + 22000;
  var find = function(){
    var known = null, unknown = null;
    document.querySelectorAll('button,a,[role="button"],img,[onclick]').forEach(function(el){
      var onclick = el.getAttribute('onclick') || '';
      var href = el.getAttribute('href') || '';
      var sig = (onclick + ' ' + href + ' ' +
        (el.getAttribute('aria-label') || '') + ' ' +
        (el.getAttribute('title') || '') + ' ' +
        (el.className || '') + ' ' +
        (el.textContent || '')).trim().toLowerCase();
      if (!/favorite|favourite|bookmark/.test(sig)) return;
      if (/my favorites|my favourites|my bookmarks|favorites list|bookmarks list/.test(sig)) return;
      // §1239 DLE shape: doFavorites('<id>','plus'|'minus')
      // on the img inside an a[doaction=add|del]; §1214
      // only knew doAdd/doDel and took the first
      // unknown-state nav/card link, blocking the real
      // toggle forever. Known state wins, own id wins.
      var m = onclick.toLowerCase().match(/dofavorites\(\s*'(\d+)'\s*,\s*'(plus|minus)'/);
      var active = null;
      if (m) active = m[2] === 'minus';
      else if (/doaction=del|dodel|del-favorites|remove from|unfavorite|unfavourite/.test(sig)) active = true;
      else if (/doaction=add|doadd|add-favorites|add to favorites|add to favourites|add to bookmarks|add favorite|add favourite/.test(sig)) active = false;
      var id = m ? parseInt(m[1], 10) : null;
      if (id === null) {
        var hm = href.match(/[?&]id=(\d+)/);
        if (hm && /doaction=(add|del)/.test(href)) id = parseInt(hm[1], 10);
      }
      if (wantId !== null && id !== null && id !== wantId) return;
      if (active !== null) { if (!known) known = {el: el, active: active}; }
      else if (!unknown) unknown = {el: el, active: null};
    });
    return known || unknown;
  };
  var clicked = false;
  var poll = function(){
    var hit = find();
    if (!hit || hit.active === null) {
      if (Date.now() > deadline) {
        post(JSON.stringify({outcome: hit ? 'unknown-state' : 'no-toggle'})); return;
      }
      setTimeout(poll, 700); return;
    }
    if (hit.active === want) {
      post(JSON.stringify({outcome: clicked ? 'ok' : 'already', active: hit.active}));
      return;
    }
    if (!clicked) { clicked = true; hit.el.click(); }
    if (Date.now() > deadline) {
      post(JSON.stringify({outcome: 'unconfirmed', active: hit.active})); return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
""";

/// §1214 enmienda: heart write through the seeded
/// hidden comic page. Throws honestly naming the
/// favourite-toggle HAR (a flow the §1011 guest
/// captures never covered) when the page serves
/// no recognisable toggle.
Future<void> batCaveSetFavorite(
  int newsId,
  String slug, {
  required bool favorite,
  Map<String, String>? sessionHeaders,
}) async {
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final int seeded = hiddenSeedCookies(sessionHeaders).length;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  if (runner == null) {
    throw const BatCaveException(
      'BatCave likes need the in-app website session. '
      'Reconnect it in Edit account and retry.',
    );
  }
  final String text;
  try {
    text = await runner(
      pageUrl: '$batCaveBaseUrl/$newsId-$slug.html',
      script: batCaveToggleScript(favorite: favorite, newsId: newsId),
      timeout: const Duration(seconds: 35),
      seedCookies: hiddenSeedCookies(sessionHeaders),
      seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
    ).timeout(const Duration(seconds: 45));
  } on Object catch (error) {
    _logger.info(
      'BatCaveLike leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'favorite=$favorite seeded=$seeded storage=$storage',
    );
    throw const BatCaveException(
      'BatCave did not confirm the favourite change; '
      'reconnect the website session in Edit account '
      'and retry. Your saved session was not deleted.',
    );
  }
  final Object? decoded = jsonDecode(text);
  final String outcome = decoded is Map
      ? '${decoded['outcome'] ?? 'error'}'
      : 'error';
  _logger.info(
    'BatCaveLike leg=hidden outcome=$outcome '
    'favorite=$favorite seeded=$seeded storage=$storage',
  );
  if (outcome == 'ok' || outcome == 'already') return;
  throw BatCaveException(
    outcome == 'no-toggle' || outcome == 'unknown-state'
        ? 'BatCave did not serve a recognisable '
              'favourite toggle on that comic page; a '
              'sanitized HAR of adding it to your '
              'favourites would unlock the like. Your '
              'saved session was not deleted.'
        : 'BatCave did not confirm the favourite '
              'change; reconnect the website session '
              'in Edit account and retry. Your saved '
              'session was not deleted.',
  );
}

/// §1214 enmienda: stand on the site home signed
/// in, follow the favourites/bookmarks link its
/// own nav serves (never a guessed route), then
/// hand back the rendered page for the Dart card
/// parser. Login wall is named, an empty list is
/// honest empty.
String batCaveFavoritesScript() => r"""
(function(){
  var deadline = Date.now() + 22000;
  var clicked = false;
  var poll = function(){
    if (!clicked) {
      var link = null;
      document.querySelectorAll('a[href]').forEach(function(a){
        if (link) return;
        var href = (a.getAttribute('href') || '').toLowerCase();
        var text = (a.textContent || '').trim().toLowerCase();
        // §1239 DLE nav: index.php?do=favorites (no
        // slash §1214 required); card toggles carry
        // doaction=add|del and are never the list.
        if (/doaction=(add|del)/.test(href)) return;
        if (/\/(favorites?|favourites?|bookmarks?)\b/.test(href) ||
            /[?&]do=(favorites?|favourites?|bookmarks?)\b/.test(href) ||
            /^(my )?(favorites?|favourites?|bookmarks?)$/.test(text)) link = a;
      });
      if (link) { clicked = true; link.click(); }
      else if (Date.now() > deadline) {
        post(JSON.stringify({outcome: 'no-link', html: ''})); return;
      }
      setTimeout(poll, 700); return;
    }
    var html = document.documentElement ? document.documentElement.outerHTML : '';
    var cards = /\/\d+-[a-z0-9-]+\.html/.test(html);
    var body = (document.body && document.body.innerText || '').toLowerCase();
    var login = /sign in|log in|login/.test(body) &&
      !!document.querySelector('input[type="password"]');
    if (cards) {
      post(JSON.stringify({outcome: 'ok', html: html})); return;
    }
    if (Date.now() > deadline) {
      post(JSON.stringify({outcome: login ? 'login' : 'empty', html: html}));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
""";

Future<List<Post>> batCaveSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  // §1214 enmienda: account favourites. The hidden
  // page follows the site's own favourites nav
  // link seeded with the saved session; never the
  // generic route, never a guessed favourites URL.
  if (tags.trim() == 'fav:me') {
    if (page > 1) return const [];
    final WebsitePageScriptRunner? favRunner = websitePageScriptRunner;
    if (favRunner == null) {
      throw const BatCaveException(
        'BatCave favorites need the in-app website '
        'session. Reconnect it in Edit account.',
      );
    }
    final int seeded = hiddenSeedCookies(sessionHeaders).length;
    final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
    final String text;
    try {
      text = await favRunner(
        pageUrl: '$batCaveBaseUrl/',
        script: batCaveFavoritesScript(),
        timeout: const Duration(seconds: 35),
        seedCookies: hiddenSeedCookies(sessionHeaders),
        seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
      ).timeout(const Duration(seconds: 45));
    } on Object catch (error) {
      _logger.info(
        'BatCave leg leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(error)} '
        'favorites=true seeded=$seeded storage=$storage',
      );
      throw const BatCaveException(
        'BatCave favourites need a live website '
        'session; reconnect it in Edit account and '
        'confirm with the checkmark. Your saved '
        'session was not deleted.',
      );
    }
    final Object? decoded = jsonDecode(text);
    final String outcome = decoded is Map
        ? '${decoded['outcome'] ?? 'error'}'
        : 'error';
    final String favHtml = decoded is Map ? '${decoded['html'] ?? ''}' : '';
    final List<Post> posts = [
      for (final Post post in parseBatCaveList(favHtml))
        post.copyWith(isFavorited: true),
    ];
    _logger.info(
      'BatCave leg leg=hidden outcome=$outcome '
      'favorites=true posts=${posts.length} '
      'seeded=$seeded storage=$storage',
    );
    if (outcome == 'ok' || outcome == 'empty') return posts;
    throw BatCaveException(
      outcome == 'no-link'
          ? 'BatCave did not serve a favourites link '
                'in its navigation; a sanitized HAR of '
                'opening your favourites would unlock '
                'them. Your saved session was not '
                'deleted.'
          : 'BatCave favourites need a live website '
                'session; reconnect it in Edit account '
                'and confirm with the checkmark. Your '
                'saved session was not deleted.',
    );
  }
  final String? url = batCaveListUrl(tags, page);
  final String html;
  if (url != null) {
    html = await _fetchHtml(
      dio,
      url,
      cancelToken: cancelToken,
      sessionHeaders: sessionHeaders,
    );
  } else if (page > 1) {
    _logger.info('BatCave leg outcome=end page=$page posts=0');
    return const [];
  } else {
    // Quicksearch form proven by HAR; no action
    // attribute, so it posts to the site root.
    final String text = tags
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => !w.toLowerCase().startsWith('order:'))
        .join(' ')
        .replaceAll('_', ' ');
    try {
      final Response<dynamic> response = await dio.post<dynamic>(
        '$batCaveBaseUrl/',
        data: {'do': 'search', 'subaction': 'search', 'story': text},
        options: Options(
          responseType: ResponseType.plain,
          contentType: Headers.formUrlEncodedContentType,
        ),
        cancelToken: cancelToken,
      );
      html = response.data?.toString() ?? '';
      if (_looksLikeWall(html) && !batCaveHtmlUsable(html)) {
        // §1214: the quicksearch is a POST form; no
        // proven GET search route exists for the
        // hidden leg, so answer guest-honest instead
        // of inventing one.
        _logger.info('BatCave leg outcome=wall search=true');
        throw BatCaveException(
          batCaveWalledError(
            hasSession:
                hiddenSeedCookies(sessionHeaders).isNotEmpty ||
                customHostWebStorageRawEntries(sessionHeaders).isNotEmpty,
          ),
        );
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) rethrow;
      _logger.info(
        'BatCave leg outcome=error status=${e.response?.statusCode}',
      );
      if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
        throw BatCaveException(
          batCaveWalledError(
            hasSession:
                hiddenSeedCookies(sessionHeaders).isNotEmpty ||
                customHostWebStorageRawEntries(sessionHeaders).isNotEmpty,
          ),
        );
      }
      rethrow;
    }
  }
  final List<Post> posts = parseBatCaveList(html);
  _logger.info(
    'BatCave leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<List<({String name, String query})>> batCaveCharacters(
  Dio dio, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final String html = await _fetchHtml(
    dio,
    batCaveCharactersUrl,
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final characters = parseBatCaveCharacters(html);
  _logger.info('BatCave leg outcome=characters posts=${characters.length}');
  return characters;
}

Future<({Post post, List<Post> chapters})> batCaveDetail(
  Dio dio,
  int newsId,
  String slug, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/$newsId-$slug.html',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final detail = parseBatCaveDetail(html, newsId, slug);
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('BatCave leg outcome=detail chapters=${detail.chapters.length}');
  return detail;
}

/// Chapter with its reader pages as children.
Future<({Post post, List<Post> pages})> batCaveChapter(
  Dio dio,
  int newsId,
  int chapterId, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final Post? known = batCaveKnownPost(batCaveId('chapter:$newsId/$chapterId'));
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/reader/$newsId/$chapterId',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final reader = parseBatCaveReader(
    html,
    newsId: newsId,
    chapterId: chapterId,
    tags: known?.allTags.toList() ?? const [],
    artist: known?.uploaderName,
    cover: known?.preview,
  );
  final Post post = _chapterPost(
    newsId: newsId,
    chapterId: chapterId,
    title: known?.description ?? reader.title,
    cover: known?.preview,
    tags: known?.allTags.toList() ?? const [],
    artist: known?.uploaderName,
    children: [for (final Post p in reader.pages) p.id],
  );
  if (_prohibited(post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('BatCave leg outcome=reader pages=${reader.pages.length}');
  return (post: post, pages: reader.pages);
}

/// Random comic: `/random/` redirects to a detail.
Future<Post> batCaveRandom(
  Dio dio, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$batCaveBaseUrl/random/',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final RegExpMatch? canonical = RegExp(
    r'batcave\.biz/(\d+)-([a-z0-9-]+)\.html',
  ).firstMatch(html);
  if (canonical == null) {
    throw const BatCaveException(
      'BatCave no respondió un cómic al azar. Reintenta.',
    );
  }
  final detail = await batCaveDetail(
    dio,
    int.parse(canonical.group(1)!),
    canonical.group(2)!,
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  return detail.post;
}
