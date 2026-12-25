/// TMOHentai (§997, Okami 2026-12-24 19:29 CST:
/// «Y ve como meter hentaidb y a otra que empezaba
/// con t, tomhentai creo»). Doujinshi/manga hentai
/// en español, Manga/Series only. Guest HTML reads
/// (home grid, `/filter/<tag>` categories, work
/// detail with reader pages), optional website
/// session for account/community, no API key
/// invented, no local like (Bookmarks). NSFW
/// always. CRITICAL hard block: the site lists
/// lolicon/shotacon categories; those routes are
/// never offered and any such card/detail is
/// dropped in every surface, no unlock. Domain
/// not reachable from the VM, so routes are the
/// proposal/third-party ones (`/filter/<tag>`) and
/// a wall answers honestly asking for the HAR.
/// §1000 (Okami 2026-12-24 21:43 CST Android
/// Search, mixed cards + Failed to load posts:
/// «Tmohentai no funciona bien»): the §997 parser
/// accepted any root slug with an image, so scan
/// groups, characters and authors from the page
/// chrome became cards, and invented `/page/N/`
/// pagination failed under them. Real works live
/// at `/library/<type>/<id>/<slug>` (public links)
/// and the reader at `/view_uploads/<id>`; only
/// those routes are cards now, pagination follows
/// the next-page link the listing itself serves
/// (never an invented route, end = empty), and
/// detail follows its first reader link for pages.
/// §1006 (Okami 2026-12-25 12:32 CST: «en tmo
/// hentai bloquea el tag loli», «y el tag shota
/// tambien»): the bare `loli` and `shota` tags
/// themselves are hard-blocked — a card carrying one
/// (tag links beside the cover in the listing)
/// never paints, searching it never navigates to
/// its `/filter/` route, and a detail tagged with
/// it never opens. No unlock; safe works stay.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('TmoHentai');

const String tmoHentaiBaseUrl = 'https://tmohentai.app';

class TmoHentaiException implements Exception {
  const TmoHentaiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Stable positive id from a slug (FNV-1a), registry
/// resolves it back within the run.
int tmoHentaiId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _slugById = {};
final Map<int, Post> _knownPosts = {};

void registerTmoHentaiPost(Post post, String slug) {
  _slugById[post.id] = slug;
  _knownPosts[post.id] = post;
}

String? tmoHentaiSlugForId(int id) => _slugById[id];
Post? tmoHentaiKnownPost(int id) => _knownPosts[id];

const Set<String> _reservedSlugs = {
  'filter',
  'tag',
  'categoria',
  'categorias',
  'populares',
  'pendientes',
  'login',
  'register',
  'registro',
  'profile',
  'perfil',
  'user',
  'usuario',
  'lolicon',
  'shotacon',
  'loli',
  'shota',
  'artistas',
  'artista',
  'exclusivos',
  'comics-random',
  'comics-fanbox',
  'concurso-web',
  'listado-de-artistas',
  'page',
  'category',
  'author',
  'search',
  'wp-admin',
  'wp-login.php',
  'feed',
  'inicio',
  'home',
  'contacto',
  'dmca',
  'privacidad',
  'terminos',
  'vcpvip',
  'vip',
};

bool _isComicSlug(String slug) =>
    slug.isNotEmpty &&
    !_reservedSlugs.contains(slug) &&
    !slug.startsWith('wp-') &&
    RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(slug);

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _imgUrl(Element img) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(tmoHentaiBaseUrl).resolve(value).toString();
    }
  }
  final String? srcset = img.attributes['srcset'];
  if (srcset != null && srcset.trim().isNotEmpty) {
    final String first = srcset.split(',').first.trim().split(' ').first;
    if (first.isNotEmpty) {
      return Uri.parse(tmoHentaiBaseUrl).resolve(first).toString();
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
  return RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower);
}

Post _comicPost({
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
}) {
  final int id = tmoHentaiId('comic:$slug');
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
    description: description.isEmpty ? title : '$title\n$description',
    sources: ['$tmoHentaiBaseUrl/$slug'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  registerTmoHentaiPost(post, slug);
  return post;
}

bool _prohibited(Post post) =>
    postIsProhibited(host: tmoHentaiBaseUrl, post: post);

/// Work types under `/library/<type>/<id>/<slug>`.
const Set<String> _libraryTypes = {
  'comic',
  'manga',
  'doujinshi',
  'manhwa',
  'manhua',
  'one_shot',
  'one-shot',
};

bool _isLibraryWork(List<String> seg) =>
    seg.length == 4 &&
    seg.first == 'library' &&
    _libraryTypes.contains(seg[1]) &&
    int.tryParse(seg[2]) != null &&
    _isComicSlug(seg[3]);

/// Comic cards from a listing page (home/tag/search):
/// only real works `/library/<type>/<id>/<slug>`
/// carrying a cover image. Groups, characters,
/// authors, tags and other chrome anchors with
/// avatars are never cards (§1000 screenshot).
List<Post> parseTmoHentaiList(String html) {
  final Document doc = parse(html);
  final Map<String, Post> byWorkId = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? href = a.attributes['href'];
    if (href == null) continue;
    final Uri? uri = Uri.tryParse(
      Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isTmoHentaiHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (!_isLibraryWork(seg)) continue;
    final Element? img = a.querySelector('img');
    final String? cover = img == null ? null : _imgUrl(img);
    if (cover == null || !_isContentImage(cover)) continue;
    String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim().split('\n').first.trim();
    if (title.isEmpty) title = seg.last.replaceAll('-', ' ');
    final String slug = seg.join('/');
    // §1006: tag links rendered beside the cover in
    // the card container are the work's tags; a card
    // tagged `loli` (or any minor signal) is dropped
    // before it paints, not only at detail.
    final List<String> cardTags = [];
    Element? scope = a.parent;
    for (int depth = 0; scope != null && depth < 4; depth++) {
      // A container holding several works is the
      // listing itself; its tag links belong to
      // sibling cards, never to this one.
      int works = 0;
      for (final Element link in scope.querySelectorAll('a[href]')) {
        final List<String> linkSeg =
            Uri.tryParse(
              Uri.parse(
                tmoHentaiBaseUrl,
              ).resolve(link.attributes['href'] ?? '').toString(),
            )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
            const [];
        if (_isLibraryWork(linkSeg)) works++;
      }
      if (works > 1) break;
      for (final Element link in scope.querySelectorAll('a[href]')) {
        final List<String> linkSeg =
            Uri.tryParse(
              Uri.parse(
                tmoHentaiBaseUrl,
              ).resolve(link.attributes['href'] ?? '').toString(),
            )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
            const [];
        if (linkSeg.length >= 2 &&
            (linkSeg.first == 'filter' ||
                linkSeg.first == 'tag' ||
                linkSeg.first == 'categoria')) {
          final String label = link.text.trim().isEmpty
              ? linkSeg[1]
              : link.text.trim();
          if (!cardTags.contains(label)) cardTags.add(label);
          if (!cardTags.contains(linkSeg[1])) cardTags.add(linkSeg[1]);
        }
      }
      if (cardTags.isNotEmpty) break;
      scope = scope.parent;
    }
    final Post post = _comicPost(
      slug: slug,
      title: title,
      cover: cover,
      tags: cardTags,
    );
    if (_prohibited(post)) continue;
    byWorkId.putIfAbsent(seg[2], () => post);
  }
  return byWorkId.values.toList();
}

/// Next-page URL the listing itself serves: rel=next,
/// a pagination anchor labelled next/siguiente, or a
/// page parameter greater than the current one.
/// Null = last page; pagination never invents a
/// route (§1000: invented `/page/N/` failed).
String? parseTmoHentaiNextPageUrl(String html, String currentUrl) {
  final Document doc = parse(html);
  final Uri current = Uri.parse(currentUrl);
  final int currentPage =
      int.tryParse(
        current.queryParameters['page'] ?? current.queryParameters['_pg'] ?? '',
      ) ??
      1;
  String? best;
  int bestPage = 1 << 30;
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    if (href.isEmpty || href.startsWith('#')) continue;
    final Uri uri = current.resolve(href);
    if (!isTmoHentaiHost(uri.host)) continue;
    // §1006: pagination never leads into a
    // prohibited tag route.
    final List<String> uriSeg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (uriSeg.length >= 2 &&
        (uriSeg.first == 'filter' ||
            uriSeg.first == 'tag' ||
            uriSeg.first == 'categoria') &&
        isProhibitedTag(uriSeg[1].replaceAll('-', ' '))) {
      continue;
    }
    final String rel = a.attributes['rel'] ?? '';
    final String label = '${a.attributes['aria-label'] ?? ''} ${a.text}'
        .trim()
        .toLowerCase();
    final int? pageParam = int.tryParse(
      uri.queryParameters['page'] ?? uri.queryParameters['_pg'] ?? '',
    );
    final bool labelledNext =
        rel.contains('next') ||
        label == '›' ||
        label == '»' ||
        label.contains('siguiente') ||
        label.contains('next');
    if (labelledNext && uri.toString() != currentUrl) {
      return uri.toString();
    }
    if (pageParam != null &&
        pageParam > currentPage &&
        pageParam < bestPage &&
        uri.path == current.path) {
      bestPage = pageParam;
      best = uri.toString();
    }
  }
  return best;
}

List<Post> _pagePosts(
  List<String> images,
  String slug,
  String title,
  List<String> tags,
  String? artist,
) {
  final int comicId = tmoHentaiId('comic:$slug');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: tmoHentaiId('page:$slug:${i + 1}'),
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
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '$title — página ${i + 1}',
        sources: ['$tmoHentaiBaseUrl/$slug'],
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
    registerTmoHentaiPost(page, slug);
  }
  return pages;
}

List<String> _scopeImages(Document doc) {
  final Element scope =
      doc.querySelector('article') ??
      doc.querySelector('.entry-content') ??
      doc.querySelector('main') ??
      doc.body ??
      doc.documentElement!;
  final List<String> images = [];
  for (final Element img in scope.querySelectorAll('img')) {
    // Related-work covers link to other library works;
    // they are not this work's pages.
    Element? anchor = img.parent;
    while (anchor != null && anchor.localName != 'a') {
      anchor = anchor.parent;
    }
    final String href = anchor?.attributes['href'] ?? '';
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
        )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
        const [];
    if (_isLibraryWork(seg)) continue;
    final String? url = _imgUrl(img);
    if (url == null || !_isContentImage(url) || images.contains(url)) {
      continue;
    }
    images.add(url);
  }
  return images;
}

/// Reader page images from a `/view_uploads/<id>` page.
List<Post> parseTmoHentaiReaderPages(
  String html, {
  required String slug,
  required String title,
  List<String> tags = const [],
  String? artist,
}) => _pagePosts(_scopeImages(parse(html)), slug, title, tags, artist);

/// Detail: title, tags, artist, cover, the reader
/// upload ids the page itself links (`/view_uploads/
/// <id>`, §1000) and any page images inline.
({Post post, List<Post> pages, List<String> uploads}) parseTmoHentaiDetail(
  String html,
  String slug,
) {
  final Document doc = parse(html);
  final String title =
      doc.querySelector('h1')?.text.trim() ??
      doc
          .querySelector('meta[property="og:title"]')
          ?.attributes['content']
          ?.trim() ??
      slug.split('/').last.replaceAll('-', ' ');
  final List<String> tags = [];
  final List<String> uploads = [];
  String? artist;
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
        )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
        const [];
    if (seg.length >= 2 &&
        (seg.first == 'filter' ||
            seg.first == 'tag' ||
            seg.first == 'categoria')) {
      final String label = a.text.trim().isEmpty ? seg[1] : a.text.trim();
      if (!tags.contains(label)) tags.add(label);
    }
    if (seg.length >= 2 &&
        (seg.first == 'autor' ||
            seg.first == 'artista' ||
            seg.first == 'artist' ||
            seg.first == 'authors')) {
      artist ??= a.text.trim().isEmpty ? seg.last : a.text.trim();
    }
    if (seg.length == 2 &&
        seg.first == 'view_uploads' &&
        int.tryParse(seg[1]) != null &&
        !uploads.contains(seg[1])) {
      uploads.add(seg[1]);
    }
  }
  final List<String> images = _scopeImages(doc);
  final String? ogImage = doc
      .querySelector('meta[property="og:image"]')
      ?.attributes['content']
      ?.trim();
  final String? cover = (ogImage != null && _isContentImage(ogImage))
      ? Uri.parse(tmoHentaiBaseUrl).resolve(ogImage).toString()
      : images.firstOrNull;
  final List<Post> pages = _pagePosts(images, slug, title, tags, artist);
  final Post post = _comicPost(
    slug: slug,
    title: title,
    cover: cover,
    tags: tags,
    artist: artist,
    children: [for (final Post p in pages) p.id],
  );
  return (post: post, pages: pages, uploads: uploads);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      _logger.info('TmoHentai leg outcome=wall');
      throw const TmoHentaiException(
        'TMOHentai respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta. Si sigue, hace falta un HAR '
        'sanitizado de Home.',
      );
    }
    return html;
  } on DioException catch (e) {
    _logger.info(
      'TmoHentai leg outcome=error status=${e.response?.statusCode}',
    );
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const TmoHentaiException(
        'TMOHentai respondió con comprobación de '
        'Cloudflare. Reconecta la sesión web en Editar '
        'cuenta y confirma con la palomita, luego '
        'reintenta. Si sigue, hace falta un HAR '
        'sanitizado de Home.',
      );
    }
    rethrow;
  }
}

/// Listing route for a query: empty = Home, `tag:<x>` /
/// single known tag word = `/filter/<x>`, plain words
/// = WordPress search. `order:score` has no verified
/// Hot route, so it stays Home order, never faked.
String tmoHentaiListUrl(String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  String? tag;
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('tag:') || lower.startsWith('etiqueta:')) {
      tag = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  // §1000: page > 1 is served by the next-page link
  // cached from the previous listing, never by an
  // invented `/page/N/` suffix; this is page one.
  if (tag != null && text.isEmpty) {
    return '$tmoHentaiBaseUrl/filter/$tag/';
  }
  if (text.isEmpty && tag == null) {
    return '$tmoHentaiBaseUrl/';
  }
  final String slug = [
    ...text,
    ?tag,
  ].join('-').toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-');
  return '$tmoHentaiBaseUrl/filter/$slug/';
}

/// Next-page URLs served by listings, keyed by
/// query + page, so page N+1 follows the site's own
/// pagination link (§1000).
final Map<String, String> _nextPageByKey = {};

/// §1006: a query naming a prohibited tag (`loli`,
/// `shota`, lolicon/shotacon and every minor signal
/// §998) is never navigable — searching it answers
/// empty without requesting its `/filter/` route.
bool tmoHentaiQueryProhibited(String tags) {
  for (final String word in tags.trim().split(RegExp(r'\s+'))) {
    final String bare = word
        .toLowerCase()
        .replaceFirst(RegExp(r'^(tag|etiqueta|categoria|filter):'), '')
        .replaceAll('_', ' ')
        .replaceAll('-', ' ');
    if (bare.isNotEmpty && isProhibitedTag(bare)) return true;
  }
  return false;
}

Future<List<Post>> tmoHentaiSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  if (tmoHentaiQueryProhibited(tags)) {
    _logger.info('TmoHentai leg outcome=blocked page=$page posts=0');
    return const [];
  }
  final String url;
  if (page <= 1) {
    url = tmoHentaiListUrl(tags, 1);
  } else {
    final String? next = _nextPageByKey['$tags|$page'];
    if (next == null) {
      _logger.info('TmoHentai leg outcome=end page=$page posts=0');
      return const [];
    }
    url = next;
  }
  final String html = await _fetchHtml(dio, url, cancelToken: cancelToken);
  final List<Post> posts = parseTmoHentaiList(html);
  final String? next = parseTmoHentaiNextPageUrl(html, url);
  if (next != null) {
    _nextPageByKey['$tags|${page + 1}'] = next;
  } else {
    _nextPageByKey.remove('$tags|${page + 1}');
  }
  _logger.info(
    'TmoHentai leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} '
    'next=${next == null ? 'none' : 'present'}',
  );
  return posts;
}

Future<({Post post, List<Post> pages})> tmoHentaiDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$tmoHentaiBaseUrl/$slug',
    cancelToken: cancelToken,
  );
  final detail = parseTmoHentaiDetail(html, slug);
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  List<Post> pages = detail.pages;
  String reader = 'none';
  if (detail.uploads.isNotEmpty) {
    try {
      final String readerHtml = await _fetchHtml(
        dio,
        '$tmoHentaiBaseUrl/view_uploads/${detail.uploads.first}',
        cancelToken: cancelToken,
      );
      final List<Post> readerPages = parseTmoHentaiReaderPages(
        readerHtml,
        slug: slug,
        title: detail.post.description.split('\n').first,
        tags: detail.post.allTags.toList(),
        artist: detail.post.uploaderName,
      );
      if (readerPages.isNotEmpty) {
        pages = readerPages;
        reader = 'present';
      } else {
        reader = 'empty';
      }
    } on TmoHentaiException {
      reader = 'wall';
    }
  }
  final Post post = pages == detail.pages
      ? detail.post
      : _comicPost(
          slug: slug,
          title: detail.post.description.split('\n').first,
          cover: detail.post.preview,
          tags: detail.post.allTags.toList(),
          artist: detail.post.uploaderName,
          children: [for (final Post p in pages) p.id],
        );
  _logger.info(
    'TmoHentai leg outcome=detail pages=${pages.length} '
    'uploads=${detail.uploads.length} reader=$reader',
  );
  return (post: post, pages: pages);
}
