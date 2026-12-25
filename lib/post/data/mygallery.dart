/// MyHentaiGallery + MyMangaGallery (§1008, Okami
/// 2026-12-25 13:59 CST HARs de ambas). Same engine,
/// Manga/Series only, NSFW always. HAR-proven routes:
/// guest Home `/gpage/<n>`, categories `/tag/category`
/// + `/<a|z>/category/<id>[/<n>]`, search
/// `/search[/<n>]?query=` and tag search
/// `/search/<n>?tags[0]=<id>`, work `/<a|z>/<id>`,
/// reader `/<a|z>/<id>/<page>`, random
/// `/gallery/random`. Detail thumbnails are every
/// page; the reader original swaps `/thumbnail/` for
/// `/original/` on the image CDN. Optional website
/// session: heart = account favourite toggle
/// `GET /modify/favorite/<id>?gallery_id=<id>`
/// answering `{"status":"1"|"0"}` (HAR open-comic);
/// guest heart asks sign-in, never a local like.
/// No API key invented. Hard minor block on every
/// surface, no unlock; neither site lists a minor
/// category in its HAR taxonomy, and any minor
/// signal in title/tags still drops the work.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('MyGallery');

class MyGalleryException implements Exception {
  const MyGalleryException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Per-site shape: base URL, work prefix (`a` comics,
/// `z` manga) and display name.
({String base, String prefix, String name}) myGalleryConfig(String host) =>
    isMyMangaGalleryHost(host)
    ? (base: 'https://mymangagallery.com', prefix: 'z', name: 'MyMangaGallery')
    : (
        base: 'https://myhentaigallery.com',
        prefix: 'a',
        name: 'MyHentaiGallery',
      );

int myGalleryId(String host, String key) {
  int hash = 0x811c9dc5;
  for (final int unit in '${myGalleryConfig(host).base}:$key'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, ({String host, int workId})> _refById = {};
final Map<int, Post> _knownPosts = {};

void registerMyGalleryPost(Post post, String host, int workId) {
  _refById[post.id] = (host: host, workId: workId);
  _knownPosts[post.id] = post;
}

({String host, int workId})? myGalleryRefForId(int id) => _refById[id];
Post? myGalleryKnownPost(int id) => _knownPosts[id];

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img, String base) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(base).resolve(value).toString();
    }
  }
  return null;
}

bool _isPageImage(String url) =>
    url.contains('/images/') &&
    (url.contains('/thumbnail/') || url.contains('/original/'));

Post _workPost({
  required String host,
  required int workId,
  required String title,
  String? cover,
  List<String> tags = const [],
  List<int> children = const [],
  int favCount = 0,
}) {
  final config = myGalleryConfig(host);
  final int id = myGalleryId(host, 'work:$workId');
  final Post post = Post(
    id: id,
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
    },
    uploaderId: 0,
    uploaderName: null,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: favCount,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['${config.base}/${config.prefix}/$workId'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerMyGalleryPost(post, host, workId);
  return post;
}

bool _prohibited(String host, Post post) =>
    postIsProhibited(host: myGalleryConfig(host).base, post: post);

/// Comic cards from a listing (Home/category/search):
/// anchors `/<a|z>/<id>` carrying a page thumbnail;
/// the sibling title anchor and the `N pages Tag |
/// Tag` line beside the cover give title and tags.
List<Post> parseMyGalleryList(String html, String host) {
  final config = myGalleryConfig(host);
  final Document doc = parse(html);
  final Map<int, Post> byWork = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(
      Uri.parse(config.base).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (uri == null || !isMyGalleryHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (seg.length != 2 || seg.first != config.prefix) continue;
    final int? workId = int.tryParse(seg[1]);
    if (workId == null || byWork.containsKey(workId)) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img, config.base);
    if (cover == null || !_isPageImage(cover)) continue;
    // Card container: smallest ancestor holding only
    // this work, for title/tags beside the cover.
    String title = img?.attributes['alt']?.trim() ?? '';
    final List<String> tags = [];
    Element? scope = a.parent;
    for (int depth = 0; scope != null && depth < 5; depth++) {
      final Set<String> works = {};
      for (final Element link in scope.querySelectorAll('a[href]')) {
        final List<String> linkSeg =
            Uri.tryParse(
              Uri.parse(
                config.base,
              ).resolve(link.attributes['href'] ?? '').toString(),
            )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
            const [];
        if (linkSeg.length == 2 && linkSeg.first == config.prefix) {
          works.add(linkSeg[1]);
        }
      }
      if (works.length > 1) break;
      for (final Element link in scope.querySelectorAll('a[href]')) {
        final List<String> linkSeg =
            Uri.tryParse(
              Uri.parse(
                config.base,
              ).resolve(link.attributes['href'] ?? '').toString(),
            )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
            const [];
        final String text = link.text.trim();
        if (linkSeg.length == 2 &&
            linkSeg.first == config.prefix &&
            linkSeg[1] == '$workId' &&
            text.isNotEmpty &&
            !RegExp(r'^\d+ pages').hasMatch(text) &&
            title.isEmpty) {
          title = text.split('\n').first.trim();
        }
      }
      final RegExpMatch? pages = RegExp(
        r'\d+ pages\s*(.*)',
      ).firstMatch(scope.text.replaceAll('\n', ' '));
      if (pages != null) {
        for (final String t in (pages.group(1) ?? '').split('|')) {
          final String clean = t.trim();
          if (clean.isNotEmpty && clean.length < 60) tags.add(clean);
        }
      }
      if (title.isNotEmpty) break;
      scope = scope.parent;
    }
    if (title.isEmpty) {
      // Thumbnail path carries the work title.
      final List<String> imgSeg = Uri.parse(cover).pathSegments;
      final int at = imgSeg.indexOf('images');
      title = at >= 0 && at + 1 < imgSeg.length
          ? Uri.decodeComponent(imgSeg[at + 1])
          : 'Obra $workId';
    }
    final Post post = _workPost(
      host: host,
      workId: workId,
      title: title,
      cover: cover,
      tags: tags,
    );
    if (_prohibited(host, post)) continue;
    byWork[workId] = post;
  }
  return byWork.values.toList();
}

/// Categories from `/tag/category`: id + name, the
/// site's own taxonomy. Minor categories are never
/// listed (none exist in the HAR taxonomy).
List<({int id, String name})> parseMyGalleryCategories(
  String html,
  String host,
) {
  final config = myGalleryConfig(host);
  final Document doc = parse(html);
  final Map<int, String> byId = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(config.base).resolve(a.attributes['href'] ?? '').toString(),
        )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
        const [];
    if (seg.length != 3 || seg.first != config.prefix || seg[1] != 'category') {
      continue;
    }
    final int? id = int.tryParse(seg[2]);
    final String name = a.text.trim().split('\n').first.trim();
    if (id == null || name.isEmpty || isProhibitedTag(name)) continue;
    byId.putIfAbsent(id, () => name);
  }
  final List<({int id, String name})> out = [
    for (final MapEntry<int, String> e in byId.entries)
      (id: e.key, name: e.value),
  ];
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

/// Detail: title, category tags, favourite count and
/// every page thumbnail; page files are the reader
/// originals (`/thumbnail/` → `/original/`, HAR).
({Post post, List<Post> pages}) parseMyGalleryDetail(
  String html,
  String host,
  int workId,
) {
  final config = myGalleryConfig(host);
  final Document doc = parse(html);
  String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      'Obra $workId';
  title = title
      .replaceAll(RegExp(r'\s*[–-]\s*(Hentai.*|My .*Gallery).*$'), '')
      .trim();
  final List<String> tags = [];
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(config.base).resolve(a.attributes['href'] ?? '').toString(),
        )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
        const [];
    if (seg.length == 3 && seg.first == config.prefix && seg[1] == 'category') {
      final String name = a.text.trim().split('\n').first.trim();
      if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
    }
  }
  final int favCount =
      int.tryParse(
        doc.querySelector('.js__count_favorite')?.text.trim() ?? '',
      ) ??
      0;
  final List<String> thumbs = [];
  for (final Element img in doc.querySelectorAll('img')) {
    final String? url = _imgUrl(img, config.base);
    if (url != null && _isPageImage(url) && !thumbs.contains(url)) {
      thumbs.add(url);
    }
  }
  final int comicId = myGalleryId(host, 'work:$workId');
  final List<Post> pages = [
    for (int i = 0; i < thumbs.length; i++)
      Post(
        id: myGalleryId(host, 'page:$workId:${i + 1}'),
        file: thumbs[i].replaceFirst('/thumbnail/', '/original/'),
        sample: thumbs[i].replaceFirst('/thumbnail/', '/original/'),
        preview: thumbs[i],
        width: 0,
        height: 0,
        ext: 'jpg',
        size: 0,
        variants: null,
        tags: {
          'general': [for (final String t in tags) _tag(t)],
        },
        uploaderId: 0,
        uploaderName: null,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página ${i + 1}',
        sources: ['${config.base}/${config.prefix}/$workId/${i + 1}'],
        pools: [comicId],
        relationships: Relationships(
          parentId: comicId,
          hasChildren: false,
          hasActiveChildren: false,
          children: const [],
        ),
      ),
  ];
  for (final Post page in pages) {
    registerMyGalleryPost(page, host, workId);
  }
  final Post post = _workPost(
    host: host,
    workId: workId,
    title: title,
    cover: thumbs.firstOrNull,
    tags: tags,
    children: [for (final Post p in pages) p.id],
    favCount: favCount,
  );
  return (post: post, pages: pages);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser');
}

Future<String> _fetchHtml(
  Dio dio,
  String host,
  String url, {
  CancelToken? cancelToken,
}) async {
  final config = myGalleryConfig(host);
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      _logger.info('MyGallery leg outcome=wall');
      throw MyGalleryException(
        '${config.name} respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta.',
      );
    }
    return html;
  } on DioException catch (e) {
    _logger.info(
      'MyGallery leg outcome=error status=${e.response?.statusCode}',
    );
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw MyGalleryException(
        '${config.name} respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta.',
      );
    }
    rethrow;
  }
}

/// Listing route: empty = Home `/gpage/<n>`,
/// `category:<id>` = its category listing,
/// `tag:<name>` resolved by the caller to a category
/// id, plain words = site search. `order:score` has
/// no verified Hot route distinct from the Most
/// Popular category, so Hot uses that category id
/// only when the caller passes it; never faked here.
String myGalleryListUrl(String host, String tags, int page) {
  final config = myGalleryConfig(host);
  final int p = page < 1 ? 1 : page;
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('category:')) {
      final String id = word.substring('category:'.length);
      if (int.tryParse(id) != null) {
        return p <= 1
            ? '${config.base}/${config.prefix}/category/$id'
            : '${config.base}/${config.prefix}/category/$id/$p';
      }
    }
    if (lower.startsWith('tagid:')) {
      final String id = word.substring('tagid:'.length);
      if (int.tryParse(id) != null) {
        return '${config.base}/search/$p?tags%5B0%5D=$id';
      }
    }
  }
  final List<String> text = [
    for (final String word in words)
      if (!word.contains(':') && !word.startsWith('-'))
        word.replaceAll('_', ' '),
  ];
  if (text.isEmpty) return '${config.base}/gpage/$p';
  final String query = Uri.encodeQueryComponent(text.join(' '));
  return p <= 1
      ? '${config.base}/search?query=$query'
      : '${config.base}/search/$p?query=$query';
}

/// A query naming a prohibited tag never navigates.
bool myGalleryQueryProhibited(String tags) {
  for (final String word in tags.trim().split(RegExp(r'\s+'))) {
    final String bare = word
        .toLowerCase()
        .replaceFirst(RegExp(r'^(tag|etiqueta|categoria|category):'), '')
        .replaceAll('_', ' ')
        .replaceAll('-', ' ');
    if (bare.isNotEmpty && isProhibitedTag(bare)) return true;
  }
  return false;
}

final Map<String, List<({int id, String name})>> _categoriesCache = {};

Future<List<({int id, String name})>> myGalleryCategories(
  Dio dio,
  String host, {
  CancelToken? cancelToken,
}) async {
  final config = myGalleryConfig(host);
  final List<({int id, String name})>? cached = _categoriesCache[config.base];
  if (cached != null) return cached;
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/tag/category',
    cancelToken: cancelToken,
  );
  final List<({int id, String name})> categories = parseMyGalleryCategories(
    html,
    host,
  );
  _categoriesCache[config.base] = categories;
  _logger.info('MyGallery leg outcome=categories posts=${categories.length}');
  return categories;
}

Future<List<Post>> myGallerySearch(
  Dio dio,
  String host, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (myGalleryQueryProhibited(tags)) {
    _logger.info('MyGallery leg outcome=blocked page=$page posts=0');
    return const [];
  }
  String query = tags;
  // `tag:<name>` resolves to the site's category id
  // (HAR tag search `tags[0]=<id>`), never guessed.
  final RegExpMatch? tagMatch = RegExp(
    r'(?:^|\s)tag:([^\s]+)',
  ).firstMatch(tags);
  if (tagMatch != null) {
    final String wanted = tagMatch.group(1)!.replaceAll('_', ' ').toLowerCase();
    final List<({int id, String name})> categories = await myGalleryCategories(
      dio,
      host,
      cancelToken: cancelToken,
    );
    for (final category in categories) {
      if (category.name.toLowerCase() == wanted) {
        query = 'tagid:${category.id}';
        break;
      }
    }
    if (query == tags) query = wanted;
  }
  final String url = myGalleryListUrl(host, query, page);
  final String html = await _fetchHtml(
    dio,
    host,
    url,
    cancelToken: cancelToken,
  );
  final List<Post> posts = parseMyGalleryList(html, host);
  _logger.info(
    'MyGallery leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}',
  );
  return posts;
}

Future<({Post post, List<Post> pages})> myGalleryDetail(
  Dio dio,
  String host,
  int workId, {
  CancelToken? cancelToken,
}) async {
  final config = myGalleryConfig(host);
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/${config.prefix}/$workId',
    cancelToken: cancelToken,
  );
  final detail = parseMyGalleryDetail(html, host, workId);
  if (_prohibited(host, detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('MyGallery leg outcome=detail pages=${detail.pages.length}');
  return detail;
}

/// Random work: `/gallery/random` redirects to a work
/// (HAR); follow it and read that detail.
Future<Post> myGalleryRandom(
  Dio dio,
  String host, {
  CancelToken? cancelToken,
}) async {
  final config = myGalleryConfig(host);
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/gallery/random',
    cancelToken: cancelToken,
  );
  // The redirected body is the work detail; its
  // canonical/og url names the work id.
  final Document doc = parse(html);
  final String canonical =
      doc.querySelector('link[rel="canonical"]')?.attributes['href'] ??
      doc.querySelector('meta[property="og:url"]')?.attributes['content'] ??
      '';
  final List<String> seg =
      Uri.tryParse(
        canonical,
      )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
      const [];
  final int? workId = seg.length >= 2 && seg.first == config.prefix
      ? int.tryParse(seg[1])
      : null;
  if (workId == null) {
    _logger.info('MyGallery leg outcome=random-empty');
    throw MyGalleryException(
      '${config.name} no devolvió una obra al azar. '
      'Reintenta.',
    );
  }
  final detail = parseMyGalleryDetail(html, host, workId);
  if (_prohibited(host, detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info('MyGallery leg outcome=random pages=${detail.pages.length}');
  return detail.post;
}

/// Heart = account favourite toggle (HAR). The
/// endpoint toggles and answers the new state, so
/// setting an already-set state toggles twice and
/// lands back — idempotent, confirmed by status.
Future<void> myGallerySetFavorite(
  Dio dio,
  String host,
  int workId, {
  required bool favorite,
  required bool hasSession,
}) async {
  final config = myGalleryConfig(host);
  if (!hasSession) {
    throw MyGalleryException(
      'Inicia sesión en ${config.name} (Editar cuenta, '
      'sesión web y palomita) para guardar favoritos '
      'en tu cuenta. Sin sesión usa Bookmarks.',
    );
  }
  Future<String?> toggle() async {
    final Response<dynamic> response = await dio.get<dynamic>(
      '${config.base}/modify/favorite/$workId',
      queryParameters: {'gallery_id': workId},
      options: Options(responseType: ResponseType.plain),
    );
    final Object? data = response.data;
    final Map<String, dynamic>? json = data is Map
        ? Map<String, dynamic>.from(data)
        : () {
            try {
              final Object? decoded = jsonDecode('$data');
              return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
            } on Object {
              return null;
            }
          }();
    return json?['status']?.toString();
  }

  String? status = await toggle();
  final String wanted = favorite ? '1' : '0';
  if (status != null && status != wanted) {
    status = await toggle();
  }
  _logger.info(
    'MyGalleryLike leg outcome=${status == wanted ? 'ok' : 'unconfirmed'}',
  );
  if (status != wanted) {
    throw MyGalleryException(
      '${config.name} no confirmó el favorito. '
      'Reconecta la sesión web y reintenta.',
    );
  }
}
