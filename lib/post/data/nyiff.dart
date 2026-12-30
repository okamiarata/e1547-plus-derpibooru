/// Nyiff (§1188, Okami 2026-12-30, valoración
/// 2026-12-29 verificada en vivo guest): lector de
/// cómics furry NSFW, Manga/Series solo, junto a
/// nhentai sin mezclar caras. Cada obra es un pool
/// con páginas: Home `/` con Popular Now + New
/// Uploads y paginación `?page=N`, detalle
/// `/y/<id>` con Pages, tags por categoría
/// (Artist/Character/Species/General, conteos,
/// enlace `/tag/<tag>`), Uploaded/Score, miniaturas
/// `/content/<id>/t/<n>.webp`, página completa
/// `/content/<id>/<n>.webp` y More Like This.
/// Guest-only: no consta login, registro ni
/// favorito en el sitio — sin Sign in inventado,
/// sin API key inventada, sin corazón local
/// (Bookmarks). NSFW siempre, solo con NSFW
/// activado. Bloqueo duro de menores con el
/// vocabulario del sitio (child/young/cub y
/// compuestos) en listado, detalle y relacionados:
/// las cards del listado no traen tags, así que se
/// enriquecen desde su detalle antes de pintar
/// (patrón HentaiDB §1072/Hanimu §1097); un detalle
/// sin tags no se muestra.
library;

import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

const String nyiffBaseUrl = 'https://nyiff.net';

final Logger _logger = Logger('Nyiff');

class NyiffException implements Exception {
  const NyiffException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

final Map<int, Post> _knownPosts = {};
final Map<int, int> _comicIdByPageId = {};
final Map<int, ({Post post, List<Post> pages, List<Post> related})>
_detailCache = {};
final Set<int> _blockedIds = {};

/// Normalized tag -> the site's own spelling, so a
/// tag tap searches `/tag/<original>` (e.g.
/// `pokemon_species` back to `pokemon (species)`),
/// never a guessed route.
final Map<String, String> _tagOriginalByNormalized = {};

Post? nyiffKnownPost(int id) => _knownPosts[id];

/// A listing card carries no tags/artist/pages; the
/// detail fetches on open, never the seeded card
/// (nhentai §1050 pattern). An enriched card has
/// tags and is a loaded detail, not a partial.
bool isNyiffPartialPost(Post post) =>
    post.allTags.isEmpty && post.relationships.children.isEmpty;

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

void _rememberTag(String original) {
  final String normalized = _tag(original);
  if (normalized.isNotEmpty) {
    _tagOriginalByNormalized[normalized] = original.trim();
  }
}

/// §1188 hard block, Nyiff vocabulary: child/young/
/// cub and compounds (`adult_on_young`,
/// `nonsexualized_young`) block outright in this
/// adult archive, whatever the rating a parser
/// assigns. Token-exact, so `youngster`-style
/// unrelated words never match by substring alone
/// beyond the named tokens.
const Set<String> _nyiffMinorTokens = {
  'child',
  'children',
  'young',
  'cub',
  'cubs',
  'underage',
  'underaged',
  'minor',
  'minors',
  'teen',
  'teens',
  'teenager',
  'teenagers',
  'preteen',
  'toddler',
  'loli',
  'lolicon',
  'shota',
  'shotacon',
  'pedophilia',
};

bool nyiffTagIsProhibited(String tag) => tag
    .toLowerCase()
    .split(RegExp(r'[^a-z0-9]+'))
    .any(_nyiffMinorTokens.contains);

bool _prohibited(Post post) =>
    post.allTags.any(nyiffTagIsProhibited) ||
    postIsProhibited(host: nyiffBaseUrl, post: post);

String nyiffDetailUrl(int id) => '$nyiffBaseUrl/y/$id';
String nyiffPageUrl(int id, int page) => '$nyiffBaseUrl/content/$id/$page.webp';
String nyiffThumbUrl(int id, int page) =>
    '$nyiffBaseUrl/content/$id/t/$page.webp';

Post _comicPost({
  required int id,
  required String title,
  String? cover,
  Map<String, List<String>> tags = const {},
  String? artist,
  DateTime? createdAt,
  int score = 0,
  List<int> children = const [],
}) {
  final Post post = Post(
    id: id,
    file: nyiffPageUrl(id, 1),
    sample: cover ?? nyiffThumbUrl(id, 1),
    preview: cover ?? nyiffThumbUrl(id, 1),
    width: 0,
    height: 0,
    ext: 'webp',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artist,
    createdAt: createdAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: score,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: [nyiffDetailUrl(id)],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  final Post? existing = _knownPosts[id];
  if (existing == null ||
      isNyiffPartialPost(post) == false ||
      isNyiffPartialPost(existing)) {
    _knownPosts[id] = post;
  }
  return post;
}

int nyiffPagePostId(int comicId, int page) => comicId * 10000 + page;

int? nyiffComicIdForPage(int postId) => _comicIdByPageId[postId];

int? _idFromHref(String href) {
  final Uri? uri = Uri.tryParse(
    Uri.parse(nyiffBaseUrl).resolve(href).toString(),
  );
  if (uri == null || !isNyiffHost(uri.host)) return null;
  final List<String> seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.length == 2 && seg.first == 'y') return int.tryParse(seg[1]);
  return null;
}

String _cardTitle(Element a, Element? img) {
  String text = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Card text ends with the page count.
  text = text.replaceFirst(RegExp(r'\s+\d+$'), '').trim();
  if (text.isNotEmpty) return text;
  final String alt = img?.attributes['alt']?.trim() ?? '';
  return alt.replaceAll('_', ' ').trim();
}

String? _cardCover(Element a, int id) {
  final Element? img = a.querySelector('img');
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img?.attributes[attr]?.trim();
    if (value != null &&
        value.isNotEmpty &&
        !value.toLowerCase().startsWith('data:')) {
      return Uri.parse(nyiffBaseUrl).resolve(value).toString();
    }
  }
  // Verified thumb route (§1188 live detail): page 1
  // thumb stands in when the card img is lazy/absent.
  return nyiffThumbUrl(id, 1);
}

/// Comic cards of a listing, split by the site's own
/// section headings in document order: Popular Now,
/// New Uploads, More Like This (detail). A page with
/// no headings (tag page) reads as one list.
({List<Post> popular, List<Post> newest, List<Post> related, int maxPage})
parseNyiffList(String html) {
  final Document doc = parse(html);
  final Map<int, Post> popular = {};
  final Map<int, Post> newest = {};
  final Map<int, Post> related = {};
  String section = 'new';
  int maxPage = 1;
  for (final Element el in doc.querySelectorAll('*')) {
    final String name = el.localName ?? '';
    if (name == 'h1' || name == 'h2' || name == 'h3' || name == 'h4') {
      final String heading = el.text.trim().toLowerCase();
      if (heading.contains('popular')) {
        section = 'popular';
      } else if (heading.contains('new uploads') ||
          heading.contains('recent')) {
        section = 'new';
      } else if (heading.contains('more like this')) {
        section = 'related';
      }
      continue;
    }
    if (name != 'a') continue;
    final String href = el.attributes['href'] ?? '';
    final RegExpMatch? pageMatch = RegExp(r'[?&]page=(\d+)').firstMatch(href);
    if (pageMatch != null) {
      final int page = int.parse(pageMatch.group(1)!);
      if (page > maxPage) maxPage = page;
    }
    final int? id = _idFromHref(href);
    if (id == null || _blockedIds.contains(id)) continue;
    final Map<int, Post> bucket = switch (section) {
      'popular' => popular,
      'related' => related,
      _ => newest,
    };
    if (bucket.containsKey(id)) continue;
    final Element? img = el.querySelector('img');
    final String title = _cardTitle(el, img);
    if (title.isEmpty) continue;
    // Related/listing title alone can already carry
    // the hard signal; never paint it.
    if (nyiffTagIsProhibited(title)) {
      _blockedIds.add(id);
      continue;
    }
    bucket[id] = _comicPost(id: id, title: title, cover: _cardCover(el, id));
  }
  return (
    popular: popular.values.toList(),
    newest: newest.values.toList(),
    related: related.values.toList(),
    maxPage: maxPage,
  );
}

const Map<String, String> _categoryByLabel = {
  'artist': 'artist',
  'character': 'character',
  'species': 'species',
  'general': 'general',
};

/// Detail: title, Pages, Artist/Character/Species/
/// General tags with counts stripped, Uploaded,
/// Score, reader pages `/content/<id>/<n>.webp`
/// (thumbs `/t/<n>.webp`), More Like This related
/// cards (never pages, never tags).
({Post post, List<Post> pages, List<Post> related}) parseNyiffDetail(
  String html,
  int id,
) {
  final Document doc = parse(html);
  String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      'Nyiff #$id';
  title = title.replaceFirst(RegExp(r'\s*-\s*nyiff\s*$'), '').trim();
  final String bodyText = doc.body?.text ?? '';
  final int pageCount =
      int.tryParse(
        RegExp(r'Pages:\s*(\d+)').firstMatch(bodyText)?.group(1) ?? '',
      ) ??
      0;
  final double scoreValue =
      double.tryParse(
        RegExp(r'Score:\s*([\d.]+)').firstMatch(bodyText)?.group(1) ?? '',
      ) ??
      0;
  final DateTime? uploaded = DateTime.tryParse(
    (RegExp(
              r'Uploaded:\s*([\d]{4}-[\d]{2}-[\d]{2}[ T][\d:]{8})',
            ).firstMatch(bodyText)?.group(1) ??
            '')
        .replaceFirst(' ', 'T'),
  );

  final Map<String, List<String>> tags = {};
  String? category;
  String? artist;
  bool inRelated = false;
  for (final Element el in doc.querySelectorAll('*')) {
    final String name = el.localName ?? '';
    if (name == 'h1' || name == 'h2' || name == 'h3' || name == 'h4') {
      if (el.text.trim().toLowerCase().contains('more like this')) {
        inRelated = true;
        category = null;
      }
      continue;
    }
    if (inRelated) continue;
    // Category label as direct text (`Artist:` before
    // its tag anchors) or a label-only element.
    for (final Node node in el.nodes) {
      if (node is! Text) continue;
      final String text = node.text.trim().toLowerCase();
      final RegExpMatch? label = RegExp(
        r'^(artist|character|species|general)\s*:?$',
      ).firstMatch(text);
      if (label != null) category = _categoryByLabel[label.group(1)];
      if (text.startsWith('uploaded:')) category = null;
    }
    if (name != 'a' || category == null) continue;
    final String href = el.attributes['href'] ?? '';
    final Uri? uri = Uri.tryParse(
      Uri.parse(nyiffBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isNyiffHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (seg.length != 2 || seg.first != 'tag') continue;
    final String original = Uri.decodeComponent(seg[1]).trim();
    if (original.isEmpty) continue;
    _rememberTag(original);
    final String normalized = _tag(original);
    if (normalized.isEmpty) continue;
    final List<String> bucket = tags.putIfAbsent(category, () => []);
    if (!bucket.contains(normalized)) bucket.add(normalized);
    if (category == 'artist') artist ??= original;
  }

  // Reader pages from the verified content route;
  // thumbs in the page confirm the count when the
  // Pages line is missing.
  int pages = pageCount;
  if (pages <= 0) {
    final RegExp thumb = RegExp('/content/$id/t/(\\d+)\\.webp');
    for (final RegExpMatch m in thumb.allMatches(html)) {
      final int n = int.parse(m.group(1)!);
      if (n > pages) pages = n;
    }
  }
  if (pages <= 0) pages = 1;
  final List<Post> pagePosts = [
    for (int n = 1; n <= pages; n++)
      Post(
        id: nyiffPagePostId(id, n),
        file: nyiffPageUrl(id, n),
        sample: nyiffPageUrl(id, n),
        preview: nyiffThumbUrl(id, n),
        width: 0,
        height: 0,
        ext: 'webp',
        size: 0,
        variants: null,
        tags: tags,
        uploaderId: 0,
        uploaderName: artist,
        createdAt: uploaded ?? DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: scoreValue.round(),
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página $n',
        sources: [nyiffDetailUrl(id)],
        pools: [id],
        relationships: Relationships(
          parentId: id,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (final Post page in pagePosts) {
    _knownPosts[page.id] = page;
    _comicIdByPageId[page.id] = id;
  }
  final Post post = _comicPost(
    id: id,
    title: title,
    cover: nyiffThumbUrl(id, 1),
    tags: tags,
    artist: artist,
    createdAt: uploaded,
    score: scoreValue.round(),
    children: [for (final Post p in pagePosts) p.id],
  );
  final List<Post> related = parseNyiffList(html).related;
  return (post: post, pages: pagePosts, related: related);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

/// Real Nyiff content wins over lingering wall
/// markers (VerComicsPorno §1165 pattern).
bool nyiffGuestHtmlUsable(String html) =>
    html.isNotEmpty &&
    (html.contains('/y/') ||
        html.contains('/content/') ||
        (!_looksLikeWall(html) && html.contains('og:title')));

/// Guest-honest error: never asks to reconnect a
/// session that cannot exist.
String nyiffGuestError(int? status) =>
    'Nyiff no cargó como guest'
    '${status == null ? '' : ' (respondió $status)'}'
    '. El sitio no tiene inicio de sesión; '
    'revisa tu conexión y toca Try again.';

Future<String?> _hiddenDocument(String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !isNyiffHost(uri.host)) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final String html = await reader(host: nyiffBaseUrl, url: url);
  return nyiffGuestHtmlUsable(html) ? html : null;
}

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  Future<String> hiddenOrThrow(int? status) async {
    try {
      final String? hidden = await _hiddenDocument(url);
      _logger.info(
        'Nyiff leg=hidden '
        'outcome=${hidden != null
            ? 'ok'
            : websiteDocumentReader == null
            ? 'no-reader'
            : 'unusable'} '
        'status=$status',
      );
      if (hidden != null) return hidden;
    } on Object catch (error) {
      _logger.info(
        'Nyiff leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(error)} status=$status',
      );
    }
    throw NyiffException(nyiffGuestError(status), statusCode: status);
  }

  final Response<dynamic> response;
  try {
    response = await dio.get<dynamic>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: const {
          'Accept': 'text/html,application/xhtml+xml',
          'Referer': '$nyiffBaseUrl/',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'Nyiff leg=dio outcome=error status=${e.response?.statusCode}',
    );
    return hiddenOrThrow(e.response?.statusCode);
  }
  final String html = response.data?.toString() ?? '';
  final int status = response.statusCode ?? 0;
  if (status >= 400 || (_looksLikeWall(html) && !nyiffGuestHtmlUsable(html))) {
    _logger.info(
      'Nyiff leg=dio outcome=${_looksLikeWall(html) ? 'wall' : 'error'} '
      'status=$status',
    );
    return hiddenOrThrow(status == 0 ? null : status);
  }
  return html;
}

Future<({Post post, List<Post> pages, List<Post> related})> nyiffDetail(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) async {
  final cached = _detailCache[id];
  if (preferCache && cached != null && cached.pages.isNotEmpty) {
    _logger.info('Nyiff leg outcome=pool-cache pages=${cached.pages.length}');
    return cached;
  }
  if (_blockedIds.contains(id)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  try {
    final String html = await _fetchHtml(
      dio,
      nyiffDetailUrl(id),
      cancelToken: cancelToken,
    );
    final detail = parseNyiffDetail(html, id);
    if (_prohibited(detail.post)) {
      _blockedIds.add(id);
      _knownPosts.remove(id);
      throw UnsupportedError(prohibitedContentMessage);
    }
    if (detail.pages.isNotEmpty) _detailCache[id] = detail;
    _logger.info(
      'Nyiff leg outcome=detail pages=${detail.pages.length} '
      'tags=${detail.post.allTags.length} '
      'artist=${detail.post.uploaderName != null} '
      'related=${detail.related.length}',
    );
    return detail;
  } on Object {
    if (cached != null && cached.pages.isNotEmpty) {
      _logger.info('Nyiff leg outcome=pool-cache pages=${cached.pages.length}');
      return cached;
    }
    rethrow;
  }
}

/// Enrich tagless listing cards from their detail
/// before painting (8 workers, cached): prohibited
/// works drop, a detail with no tags drops (sin
/// tags no se muestra), a failed detail keeps the
/// card unknown and opening it still blocks
/// (HentaiDB §1072 pattern).
Future<List<Post>> _enrichCards(
  Dio dio,
  List<Post> cards, {
  CancelToken? cancelToken,
}) async {
  final List<Post?> out = List.filled(cards.length, null);
  int next = 0;
  int blocked = 0;
  int unknown = 0;
  int tagless = 0;
  Future<void> worker() async {
    while (next < cards.length) {
      final int i = next++;
      final Post card = cards[i];
      if (_blockedIds.contains(card.id)) {
        blocked++;
        continue;
      }
      final cached = _detailCache[card.id];
      if (cached != null) {
        if (cached.post.allTags.isEmpty) {
          tagless++;
          continue;
        }
        out[i] = cached.post;
        continue;
      }
      try {
        final detail = await nyiffDetail(
          dio,
          card.id,
          cancelToken: cancelToken,
        );
        if (detail.post.allTags.isEmpty) {
          tagless++;
          continue;
        }
        out[i] = detail.post;
      } on Object catch (e) {
        if (e is UnsupportedError) {
          blocked++;
        } else {
          unknown++;
          out[i] = card;
        }
      }
    }
  }

  final int workers = cards.length < 8 ? cards.length : 8;
  await Future.wait([for (int w = 0; w < workers; w++) worker()]);
  _logger.info(
    'Nyiff leg outcome=enrich cards=${cards.length} '
    'blocked=$blocked tagless=$tagless unknown=$unknown',
  );
  return [for (final Post? p in out) ?p];
}

/// More Like This, enriched and hard-filtered like
/// any listing; empty when the detail is not loaded.
Future<List<Post>> nyiffRelatedPosts(
  Dio dio,
  int id, {
  CancelToken? cancelToken,
}) async {
  final detail = await nyiffDetail(
    dio,
    id,
    cancelToken: cancelToken,
    preferCache: true,
  );
  return _enrichCards(dio, detail.related, cancelToken: cancelToken);
}

/// Listing route for a query: empty = Home New
/// (`/?page=N`), `order:rank|score|favcount` =
/// Popular Now (the site's own section, page 1
/// only — no verified Popular pagination route),
/// `tag:|artist:|character:|species:|general:<x>`
/// and plain words = the site tag page
/// `/tag/<tag>?page=N`. Title/multi-tag search is
/// not verified on the site, never invented: extra
/// tag words filter the enriched first tag page.
({String url, List<String> alsoTags, List<String> excludeTags, bool popular})
nyiffListRoute(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  bool popular = false;
  String? tag;
  final List<String> also = [];
  final List<String> exclude = [];
  final List<String> plain = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower == 'order:rank' ||
        lower == 'order:score' ||
        lower == 'order:favcount') {
      popular = true;
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:')) {
      continue;
    } else if (lower.startsWith('-') && word.length > 1) {
      exclude.add(
        _tag(
          word
              .substring(1)
              .replaceFirst(
                RegExp(r'^(tag|artist|character|species|general):'),
                '',
              ),
        ),
      );
    } else if (RegExp(
      r'^(tag|artist|character|species|general):',
    ).hasMatch(lower)) {
      final String value = word.substring(word.indexOf(':') + 1);
      if (tag == null) {
        tag = value;
      } else {
        also.add(_tag(value));
      }
    } else if (lower.contains(':')) {
      continue;
    } else {
      plain.add(word);
    }
  }
  if (tag == null && plain.isNotEmpty) {
    // Plain words are one tag name with spaces
    // (`angel divina`); the site tag page is the
    // only verified search route.
    tag = plain.join(' ');
  } else if (plain.isNotEmpty) {
    also.addAll(plain.map(_tag));
  }
  if (tag != null) {
    final String normalized = _tag(tag);
    final String original =
        _tagOriginalByNormalized[normalized] ?? tag.replaceAll('_', ' ');
    final String encoded = Uri.encodeComponent(original);
    return (
      url: '$nyiffBaseUrl/tag/$encoded${page > 1 ? '?page=$page' : ''}',
      alsoTags: also,
      excludeTags: exclude,
      popular: false,
    );
  }
  return (
    url: page > 1 ? '$nyiffBaseUrl/?page=$page' : '$nyiffBaseUrl/',
    alsoTags: also,
    excludeTags: exclude,
    popular: popular,
  );
}

String nyiffListUrl(String tags, int page) => nyiffListRoute(tags, page).url;

/// Detail tag tap searches the site tag page, every
/// category alike (Artist/Character/Species/
/// General all live under `/tag/<tag>`).
String nyiffTagSearchTag(String category, String tag) => 'tag:$tag';

bool _queryIsProhibited(String tags) => tags
    .trim()
    .split(RegExp(r'\s+'))
    .map(
      (w) => w.replaceFirst(
        RegExp(r'^-?(tag|artist|character|species|general):'),
        '',
      ),
    )
    .any(nyiffTagIsProhibited);

Future<List<Post>> nyiffSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (_queryIsProhibited(tags)) {
    _logger.info('Nyiff leg outcome=prohibited-query page=$page posts=0');
    return const [];
  }
  final bool random = tags.toLowerCase().contains('order:random');
  final route = nyiffListRoute(tags, page);
  if (route.popular && page > 1) {
    // Popular Now has no verified pagination; an
    // honest empty page ends the scroll.
    _logger.info('Nyiff leg outcome=popular-end page=$page posts=0');
    return const [];
  }
  String url = route.url;
  if (random && page == 1) {
    // No verified site random route: a random New
    // page, shuffled in the app, logged as such.
    final String home = await _fetchHtml(
      dio,
      '$nyiffBaseUrl/',
      cancelToken: cancelToken,
    );
    final int maxPage = parseNyiffList(home).maxPage;
    final int drawn = 1 + Random().nextInt(maxPage);
    url = drawn > 1 ? '$nyiffBaseUrl/?page=$drawn' : '$nyiffBaseUrl/';
    _logger.info('Nyiff leg outcome=random-page maxPage=$maxPage');
  } else if (random) {
    return const [];
  }
  final String html = await _fetchHtml(dio, url, cancelToken: cancelToken);
  final parsed = parseNyiffList(html);
  List<Post> cards = route.popular ? parsed.popular : parsed.newest;
  if (cards.isEmpty && tags.trim().isEmpty && page == 1 && !route.popular) {
    // A 200 Home with no parseable cards is wall/
    // markup drift, not an empty archive (§1165).
    final String? hidden = await _hiddenDocument(
      url,
    ).catchError((Object _) => null);
    _logger.info(
      'Nyiff leg=hidden outcome='
      '${hidden == null ? 'empty-listing-unusable' : 'empty-listing'}',
    );
    if (hidden != null) cards = parseNyiffList(hidden).newest;
    if (cards.isEmpty) throw NyiffException(nyiffGuestError(null));
  }
  List<Post> posts = await _enrichCards(dio, cards, cancelToken: cancelToken);
  if (route.alsoTags.isNotEmpty) {
    posts = [
      for (final Post p in posts)
        if (route.alsoTags.every(p.allTags.contains)) p,
    ];
  }
  if (route.excludeTags.isNotEmpty) {
    posts = [
      for (final Post p in posts)
        if (!route.excludeTags.any(p.allTags.contains)) p,
    ];
  }
  if (random) posts.shuffle(Random());
  _logger.info(
    'Nyiff leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} popular=${route.popular} '
    'covers=${posts.where((p) => p.preview != null).length}',
  );
  return posts;
}
