/// VerComicsPorno (§993) and VerMangaPorno (§1007,
/// Okami HAR 2026-12-25): adult comics/manga in
/// Spanish, same PanelPress WordPress family, Manga/
/// Series only. HAR-proven guest routes, no cookies:
/// VerComicsPorno Home `/sex-comixxx[/page/N]`, tag
/// `/tags/<tag>`, artist `/artistas/<x>`, search form
/// `/sex-comixxx?s=`, comic at root slug; VerMangaPorno
/// Home `/manga-hentai-xxx[/page/N/]`, tag
/// `/tags/<tag>/page/N/`, search `/manga-hentai-xxx/?s=`,
/// manga at `/doujins/<slug>/`. Cards are `pp-card`
/// articles, reader pages live in `.pp-comic-content`,
/// tags are `pp-tag` chips (`#Artist: X` = artist).
/// Guest-only for real (§1042: neither site has a
/// sign-in): no Sign in, no API key invented, no
/// local like (Bookmarks). A Cloudflare wall falls
/// back to the hidden guest browser (§1150), never
/// to a reconnect prompt for a session that cannot
/// exist.
/// NSFW always, hard prohibited block every surface.
library;

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

const String verComicsPornoBaseUrl = 'https://vercomicsporno.com';
const String verMangaPornoBaseUrl = 'https://vermangasporno.com';

class _Site {
  const _Site({
    required this.name,
    required this.base,
    required this.homePath,
    required this.detailPrefix,
  });
  final String name;
  final String base;
  final String homePath;

  /// '' for VerComicsPorno root slugs, 'doujins' for
  /// VerMangaPorno.
  final String detailPrefix;
  Logger get logger => Logger(name);
  bool isHost(String host) => detailPrefix.isEmpty
      ? isVerComicsPornoHost(host)
      : isVerMangaPornoHost(host);
  String detailUrl(String slug) =>
      detailPrefix.isEmpty ? '$base/$slug' : '$base/$detailPrefix/$slug/';
}

const _Site _comics = _Site(
  name: 'VerComicsPorno',
  base: verComicsPornoBaseUrl,
  homePath: '/sex-comixxx',
  detailPrefix: '',
);
const _Site _manga = _Site(
  name: 'VerMangaPorno',
  base: verMangaPornoBaseUrl,
  homePath: '/manga-hentai-xxx',
  detailPrefix: 'doujins',
);

class VerComicsPornoException implements Exception {
  const VerComicsPornoException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

typedef VerMangaPornoException = VerComicsPornoException;

/// Stable positive id from a slug (FNV-1a), registry
/// resolves it back within the run.
int verComicsPornoId(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash == 0 ? 1 : hash;
}

final Map<int, String> _slugById = {};
final Map<int, _Site> _siteById = {};
final Map<int, Post> _knownPosts = {};

/// §1460 (Okami 2027-01-02 10:20 CST, Android build
/// §1433–§1445: «Al tocar un tag en vercomicsporno
/// da error», No posts): detail/list chips were
/// stored by visible label only and the href slug
/// thrown away, so the tap rebuilt a guessed slug —
/// chip `#Furry` href `/tags/furry-xxx/` searched
/// `/tags/furry/`, chip `#Artista: Mr E` href
/// `/tags/artista-mr-e/` searched `/artistas/mr-e/`
/// (§1151 fixtures carry both shapes). Exact search
/// token per site+category+normalized label, learned
/// from the chip href itself; display tag unchanged.
final Map<String, String> _tagSearchByKey = {};

void _learnTagSearch(_Site site, String category, String label, String? href) {
  if (href == null || href.trim().isEmpty) return;
  final List<String> seg =
      Uri.tryParse(Uri.parse(site.base).resolve(href).toString())?.pathSegments
          .map(Uri.decodeComponent)
          .where((e) => e.isNotEmpty)
          .toList() ??
      const [];
  if (seg.length < 2) return;
  final String first = seg.first.toLowerCase();
  final String? token =
      const {'tags', 'etiquetas', 'etiqueta', 'tag'}.contains(first)
      ? 'tag:${seg[1]}'
      : const {
          'artistas',
          'artista',
          'autor',
          'autores',
          'artist',
          'author',
        }.contains(first)
      ? 'artist:${seg[1]}'
      : null;
  if (token == null) return;
  _tagSearchByKey['${site.base}|$category|${_tag(label)}'] = token;
}

/// §1395 (Okami 2027-01-01 14:53 CST, Android:
/// «En ver comics porno no estan los tags», detalle
/// «no artist» sin tags con el sitio mostrando chips
/// #Artist/#Furry…): the listing card is a partial
/// (title/cover, card chips at best, never pages);
/// Ver sisters were missing from the partial gate
/// nhentai §1065/HentaiDB §1072/Nyiff §1188 wired,
/// so the grid tap painted the seeded card straight
/// as detail and the detail fetch never ran. Detail
/// comic carries page children, page posts carry
/// their parent — neither is partial, so a loaded
/// detail with no tags never skeletons forever
/// (§1090).
bool isVerPartialPost(Post post) =>
    post.relationships.parentId == null && post.relationships.children.isEmpty;

void _register(_Site site, Post post, String slug) {
  _slugById[post.id] = slug;
  _siteById[post.id] = site;
  // §1395: a listing partial re-seen after the detail
  // loaded must never overwrite the tagged detail.
  final Post? existing = _knownPosts[post.id];
  if (existing != null &&
      isVerPartialPost(post) &&
      !isVerPartialPost(existing)) {
    return;
  }
  _knownPosts[post.id] = post;
}

void registerVerComicsPornoPost(Post post, String slug) =>
    _register(_comics, post, slug);

String? verComicsPornoSlugForId(int id) =>
    _siteById[id] == _comics ? _slugById[id] : null;
String? verMangaPornoSlugForId(int id) =>
    _siteById[id] == _manga ? _slugById[id] : null;
Post? verComicsPornoKnownPost(int id) =>
    _siteById[id] == _comics ? _knownPosts[id] : null;
Post? verMangaPornoKnownPost(int id) =>
    _siteById[id] == _manga ? _knownPosts[id] : null;

const Set<String> _reservedSlugs = {
  'etiquetas',
  'tags',
  'artistas',
  'artista',
  'exclusivos',
  'comics-random',
  'comics-fanbox',
  'concurso-web',
  'listado-de-artistas',
  'lista-de-artistas',
  'sex-comixxx',
  'manga-hentai-xxx',
  'manga-hentaii',
  'doujins',
  'favoritos',
  'page',
  'category',
  'tag',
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
  'aportes',
  'vcpvip',
  'vip',
};

bool _isComicSlug(String slug) =>
    slug.isNotEmpty &&
    !_reservedSlugs.contains(slug.toLowerCase()) &&
    !slug.toLowerCase().startsWith('wp-') &&
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(slug);

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

bool _isPlaceholderImage(String value) {
  final String lower = value.toLowerCase();
  return lower.startsWith('data:') ||
      lower.contains('placeholder') ||
      lower.contains('blank.') ||
      lower.contains('spinner') ||
      lower.contains('loading.');
}

String? _srcsetUrl(_Site site, String? srcset) {
  if (srcset == null || srcset.trim().isEmpty) return null;
  // §1036: widest candidate wins, not the first — lazy
  // cards can list a tiny placeholder first.
  String? best;
  double bestWidth = -1;
  for (final String part in srcset.split(',')) {
    final List<String> bits = part.trim().split(RegExp(r'\s+'));
    if (bits.isEmpty || bits.first.isEmpty) continue;
    if (_isPlaceholderImage(bits.first)) continue;
    final double width = bits.length > 1
        ? double.tryParse(bits[1].replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0
        : 0;
    if (width >= bestWidth) {
      bestWidth = width;
      best = bits.first;
    }
  }
  return best == null ? null : Uri.parse(site.base).resolve(best).toString();
}

String? _imgUrl(_Site site, Element img) {
  // §1036 (Okami 2026-12-25 20:23 CST, covers never
  // painted): lazy PanelPress cards may carry the real
  // cover only in a data-* attribute while `src` is a
  // placeholder. Every lazy spelling wins over `src`,
  // and a placeholder `src` never wins at all.
  for (final String attr in [
    'data-src',
    'data-lazy-src',
    'data-original',
    'data-lazy',
    'data-bg',
    'data-image',
    'data-thumb',
    'data-url',
  ]) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !_isPlaceholderImage(value)) {
      return Uri.parse(site.base).resolve(value).toString();
    }
  }
  final String? lazySrcset =
      _srcsetUrl(site, img.attributes['data-srcset']) ??
      _srcsetUrl(site, img.attributes['data-lazy-srcset']);
  if (lazySrcset != null) return lazySrcset;
  final String? src = img.attributes['src']?.trim();
  if (src != null && src.isNotEmpty && !_isPlaceholderImage(src)) {
    return Uri.parse(site.base).resolve(src).toString();
  }
  return _srcsetUrl(site, img.attributes['srcset']);
}

/// §1036: first content image in a card — an icon or
/// placeholder img before the cover no longer wins;
/// picture/source and background-image covers count.
String? _cardCover(_Site site, Element card) {
  for (final Element img in card.querySelectorAll('img')) {
    final String? url = _imgUrl(site, img);
    if (url != null && _isContentImage(url)) return url;
  }
  for (final Element source in card.querySelectorAll('source')) {
    final String? url =
        _srcsetUrl(site, source.attributes['data-srcset']) ??
        _srcsetUrl(site, source.attributes['srcset']);
    if (url != null && _isContentImage(url)) return url;
  }
  final RegExp bg = RegExp(r'url\(([^)]+)\)');
  for (final Element el in card.querySelectorAll('[style]')) {
    final RegExpMatch? m = bg.firstMatch(el.attributes['style'] ?? '');
    if (m == null) continue;
    String value = m.group(1)!.trim();
    if (value.length > 1 && (value.startsWith('"') || value.startsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    if (_isPlaceholderImage(value)) continue;
    final String url = Uri.parse(site.base).resolve(value).toString();
    if (_isContentImage(url)) return url;
  }
  return null;
}

bool _isContentImage(String url) {
  final String lower = url.toLowerCase();
  if (lower.contains('logo') ||
      lower.contains('avatar') ||
      lower.contains('banner') ||
      lower.contains('/ads/') ||
      lower.contains('gravatar') ||
      lower.contains('vip-') ||
      lower.contains('vcpvip')) {
    return false;
  }
  if (_isPlaceholderImage(lower)) return false;
  // §1036: WordPress upload covers can be extensionless
  // CDN paths; the uploads path itself is the signal.
  return RegExp(r'\.(jpe?g|png|webp|gif|avif)(\?|$)').hasMatch(lower) ||
      lower.contains('/wp-content/uploads/');
}

Post _comicPost(
  _Site site, {
  required String slug,
  required String title,
  String? cover,
  List<String> tags = const [],
  String? artist,
  String description = '',
  List<int> children = const [],
}) {
  final int id = verComicsPornoId('${site.base}:comic:$slug');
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
    sources: [site.detailUrl(slug)],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: children.isNotEmpty,
      hasActiveChildren: children.isNotEmpty,
      children: children,
    ),
  );
  _register(site, post, slug);
  return post;
}

bool _prohibited(_Site site, Post post) =>
    postIsProhibited(host: site.base, post: post);

String? _slugFromHref(_Site site, String href) {
  final Uri? uri = Uri.tryParse(Uri.parse(site.base).resolve(href).toString());
  if (uri == null || !site.isHost(uri.host)) return null;
  final List<String> seg = uri.pathSegments
      .map(Uri.decodeComponent)
      .where((s) => s.isNotEmpty)
      .toList();
  if (site.detailPrefix.isEmpty) {
    return seg.length == 1 && _isComicSlug(seg.first) ? seg.first : null;
  }
  return seg.length == 2 &&
          seg.first == site.detailPrefix &&
          _isComicSlug(seg[1])
      ? seg[1]
      : null;
}

/// Comic cards from a listing page: `pp-card` articles
/// (HAR §1007), anchor scan as fallback.
List<Post> _parseList(_Site site, String html) {
  final Document doc = parse(html);
  final Map<String, Post> bySlug = {};
  void add(
    String slug,
    String title,
    String? cover, {
    List<String> tags = const [],
    String? artist,
  }) {
    if (cover == null || !_isContentImage(cover)) return;
    final Post post = _comicPost(
      site,
      slug: slug,
      title: title.isEmpty ? slug.replaceAll('-', ' ') : title,
      cover: cover,
      tags: tags,
      artist: artist,
    );
    if (_prohibited(site, post)) return;
    bySlug.putIfAbsent(slug, () => post);
  }

  for (final Element card in doc.querySelectorAll('.pp-card')) {
    final Element? a = card.querySelector('a[href]');
    final String? slug = a == null
        ? null
        : _slugFromHref(site, a.attributes['href'] ?? '');
    if (slug == null) continue;
    final Element? img = card.querySelector('img');
    final String title =
        card.querySelector('.pp-card-title')?.text.trim() ??
        img?.attributes['alt']
            ?.replaceFirst(RegExp(r'^Portada de\s+'), '')
            .trim() ??
        '';
    // §1151: card chips count too, so the hard block
    // and detail never start from a tagless post when
    // the listing itself names tags/artist.
    final List<String> cardTags = [];
    String? cardArtist;
    for (final Element chip in card.querySelectorAll(
      'a.pp-tag, a[rel~="tag"]',
    )) {
      final String label = chip.text
          .trim()
          .replaceFirst(RegExp(r'^#'), '')
          .trim();
      if (label.isEmpty) continue;
      final RegExpMatch? artistChip = RegExp(
        r'^(?:artist|artista|autor|author)\s*:\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(label);
      if (artistChip != null) {
        cardArtist ??= artistChip.group(1)!.trim();
        _learnTagSearch(
          site,
          'artist',
          artistChip.group(1)!.trim(),
          chip.attributes['href'],
        );
      } else if (!cardTags.contains(label)) {
        cardTags.add(label);
        _learnTagSearch(site, 'general', label, chip.attributes['href']);
      }
    }
    add(
      slug,
      title,
      _cardCover(site, card),
      tags: cardTags,
      artist: cardArtist,
    );
  }
  if (bySlug.isNotEmpty) return bySlug.values.toList();
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String? slug = _slugFromHref(site, a.attributes['href'] ?? '');
    if (slug == null) continue;
    final Element? img = a.querySelector('img');
    final String title =
        a.attributes['title']?.trim() ??
        img?.attributes['alt']?.trim() ??
        a.text.trim();
    add(slug, title, _cardCover(site, a));
  }
  return bySlug.values.toList();
}

List<Post> parseVerComicsPornoList(String html) => _parseList(_comics, html);
List<Post> parseVerMangaPornoList(String html) => _parseList(_manga, html);

/// Detail: title, `pp-tag` tags (`#Artist: X` is the
/// artist), reader pages from `.pp-comic-content`
/// only — related `pp-card` covers never become pages.
({Post post, List<Post> pages}) _parseDetail(
  _Site site,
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
      slug.replaceAll('-', ' ');
  // §1151 (Okami 2026-12-28 21:15 CST, phone detail
  // VerMangaPorno «no artist», Pools/File/Sources but
  // no tags section: «Pero no tiene tags»): only
  // `a.pp-tag` counted, and the anchor fallback ran
  // only when BOTH tags and artist were missing, so
  // any other PanelPress spelling (rel=tag, plain
  // /tags/ anchors, meta article:tag/keywords,
  // JSON-LD keywords, «Artista:» chips) read as a
  // tagless post — which also defeats the hard
  // prohibited block. Every spelling merges, related
  // pp-card chips never count, artist also from the
  // title bracket `[Circle (Artist)]` / `[Artist]`.
  final List<String> tags = [];
  String? artist;
  void addTag(String raw, {String? href}) {
    String label = raw.trim().replaceFirst(RegExp(r'^#'), '').trim();
    if (label.isEmpty) return;
    final RegExpMatch? artistChip = RegExp(
      r'^(?:artist|artista|autor|author)\s*:\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(label);
    if (artistChip != null) {
      artist ??= artistChip.group(1)!.trim();
      _learnTagSearch(site, 'artist', artistChip.group(1)!.trim(), href);
      return;
    }
    _learnTagSearch(site, 'general', label, href);
    if (!tags.any((t) => _tag(t) == _tag(label))) tags.add(label);
  }

  bool inRelatedCard(Element el) {
    Element? node = el.parent;
    while (node != null) {
      if (node.classes.contains('pp-card')) return true;
      node = node.parent;
    }
    return false;
  }

  for (final Element a in doc.querySelectorAll(
    'a.pp-tag[href], a[rel~="tag"][href], a[class*="tag"][href]',
  )) {
    if (inRelatedCard(a)) continue;
    addTag(a.text, href: a.attributes['href']);
  }
  // §1395: current PanelPress chips can be plain
  // button/span pills, not anchors.
  for (final Element chip in doc.querySelectorAll(
    '.pp-tag, .pp-chip, [class*="tag-chip"]',
  )) {
    if (inRelatedCard(chip)) continue;
    addTag(chip.text);
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    if (inRelatedCard(a)) continue;
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(site.base).resolve(a.attributes['href'] ?? '').toString(),
        )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const [];
    if (seg.length >= 2 &&
        (seg.first == 'tags' ||
            seg.first == 'etiquetas' ||
            seg.first == 'etiqueta' ||
            seg.first == 'tag')) {
      addTag(
        a.text.trim().isEmpty ? seg[1].replaceAll('-', ' ') : a.text,
        href: a.attributes['href'],
      );
    }
    if (seg.length >= 2 &&
        (seg.first == 'artistas' ||
            seg.first == 'artista' ||
            seg.first == 'autor' ||
            seg.first == 'autores' ||
            seg.first == 'artist' ||
            seg.first == 'author')) {
      final String label = a.text.trim().replaceFirst(RegExp(r'^#'), '').trim();
      artist ??= label.isEmpty
          ? seg[1].replaceAll('-', ' ')
          : label
                .replaceFirst(
                  RegExp(
                    r'^(?:artist|artista|autor|author)\s*:\s*',
                    caseSensitive: false,
                  ),
                  '',
                )
                .trim();
      if (artist != null) {
        _learnTagSearch(site, 'artist', artist!, a.attributes['href']);
      }
    }
  }
  for (final Element meta in doc.querySelectorAll(
    'meta[property="article:tag"], meta[name="keywords"]',
  )) {
    for (final String part in (meta.attributes['content'] ?? '').split(',')) {
      addTag(part);
    }
  }
  for (final Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    final RegExpMatch? keywords = RegExp(
      r'"keywords"\s*:\s*"([^"]+)"',
    ).firstMatch(script.text);
    if (keywords == null) continue;
    for (final String part in keywords.group(1)!.split(',')) {
      addTag(part);
    }
  }
  if (artist == null) {
    final RegExpMatch? bracket = RegExp(
      r'\[([^\]]+)\]',
    ).firstMatch(title.trim());
    final String? inside = bracket?.group(1)?.trim();
    if (inside != null && inside.isNotEmpty) {
      final RegExpMatch? circle = RegExp(r'\(([^)]+)\)\s*$').firstMatch(inside);
      artist = (circle?.group(1) ?? inside).trim();
    }
  }
  final Element scope =
      doc.querySelector('.pp-comic-content') ??
      doc.querySelector('article') ??
      doc.querySelector('.entry-content') ??
      doc.querySelector('main') ??
      doc.body ??
      doc.documentElement!;
  bool inCard(Element el) {
    Element? node = el.parent;
    while (node != null && node != scope) {
      if (node.classes.contains('pp-card')) return true;
      node = node.parent;
    }
    return false;
  }

  final List<String> images = [];
  void addImage(String? url) {
    if (url == null || !_isContentImage(url) || images.contains(url)) return;
    images.add(url);
  }

  // §1036 (Okami 2026-12-25 20:24 CST: «Y no cargan los
  // pools de vercomicsporno»): reader pages are not
  // always plain imgs — lazy data-*, picture/source,
  // background-image, full-size anchor hrefs and
  // noscript fallbacks all carry pages; an empty page
  // list made the pool fail outright.
  for (final Element img in scope.querySelectorAll('img')) {
    if (inCard(img)) continue;
    final Element? a = img.parent;
    String? full;
    if (a != null && a.localName == 'a') {
      final String? href = a.attributes['href']?.trim();
      if (href != null && href.isNotEmpty) {
        final String url = Uri.parse(site.base).resolve(href).toString();
        if (_isContentImage(url)) full = url;
      }
    }
    // Full-size anchor wins; never both thumb and full.
    addImage(full ?? _imgUrl(site, img));
  }
  for (final Element source in scope.querySelectorAll('source')) {
    if (inCard(source)) continue;
    addImage(
      _srcsetUrl(site, source.attributes['data-srcset']) ??
          _srcsetUrl(site, source.attributes['srcset']),
    );
  }
  final RegExp bg = RegExp(r'url\(([^)]+)\)');
  for (final Element el in scope.querySelectorAll('[style]')) {
    if (inCard(el)) continue;
    final RegExpMatch? m = bg.firstMatch(el.attributes['style'] ?? '');
    if (m == null) continue;
    String value = m.group(1)!.trim();
    if (value.length > 1 && (value.startsWith('"') || value.startsWith("'"))) {
      value = value.substring(1, value.length - 1);
    }
    if (!_isPlaceholderImage(value)) {
      addImage(Uri.parse(site.base).resolve(value).toString());
    }
  }
  if (images.isEmpty) {
    for (final Element ns in scope.querySelectorAll('noscript')) {
      for (final Element img in parse(ns.text).querySelectorAll('img')) {
        addImage(_imgUrl(site, img));
      }
    }
  }
  if (images.isEmpty) {
    // Never an empty pool over a loaded detail: the
    // og:image cover is page 1 until reader pages parse.
    final String? og = doc
        .querySelector('meta[property="og:image"]')
        ?.attributes['content']
        ?.trim();
    if (og != null && og.isNotEmpty) {
      addImage(Uri.parse(site.base).resolve(og).toString());
    }
  }
  final int comicId = verComicsPornoId('${site.base}:comic:$slug');
  final List<Post> pages = [
    for (int i = 0; i < images.length; i++)
      Post(
        id: verComicsPornoId('${site.base}:page:$slug:${i + 1}'),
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
          if (artist != null) 'artist': [_tag(artist!)],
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
        sources: [site.detailUrl(slug)],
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
    _register(site, page, slug);
  }
  final Post post = _comicPost(
    site,
    slug: slug,
    title: title,
    cover: images.firstOrNull,
    tags: tags,
    artist: artist,
    children: [for (final Post p in pages) p.id],
  );
  return (post: post, pages: pages);
}

({Post post, List<Post> pages}) parseVerComicsPornoDetail(
  String html,
  String slug,
) => _parseDetail(_comics, html, slug);
({Post post, List<Post> pages}) parseVerMangaPornoDetail(
  String html,
  String slug,
) => _parseDetail(_manga, html, slug);

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required');
}

/// §1165 (Okami 2026-12-29 19:13 CST, phone build
/// §1157–§1161: «Vercomicsporno da error», bare
/// «Failed to load posts / Try again»): a solved
/// Cloudflare page still carries the challenge
/// script (`cf-challenge`), so marker-only wall
/// detection rejected the real listing the hidden
/// guest browser had just read (§106 pattern).
/// Real PanelPress content wins over wall markers;
/// og:title alone still needs a non-wall page.
bool verGuestHtmlUsable(String html) =>
    html.isNotEmpty &&
    (html.contains('pp-card') ||
        html.contains('pp-comic-content') ||
        (!_looksLikeWall(html) && html.contains('og:title')));

/// §1150 (Okami 2026-12-28 21:13 CST, phone: «No carga
/// vercomicsporno», bare «Failed to load posts»): the
/// Dio leg alone died on the phone (wall/timeout/
/// non-403 Dio errors rethrown raw, unreadable in the
/// list) and the wall text told Okami to reconnect a
/// website session §1042 proved does not exist. Last
/// leg: read the same page in the hidden guest
/// browser (real browser agent, no session to carry),
/// like WildDream §1144 / BOOTH §1145 / e-hentai
/// §1149. Only this site's own host, never a sibling.
Future<String?> verGuestHiddenDocument(_Site site, String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || !site.isHost(uri.host)) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final String html = await reader(host: site.base, url: url);
  return verGuestHtmlUsable(html) ? html : null;
}

/// §1150 guest-honest error: never asks to reconnect
/// a session that cannot exist (§1042), survives
/// friendlySourceError, never fires Sign in.
String verGuestError(String name, int? status) =>
    '$name no cargó como guest'
    '${status == null ? '' : ' (respondió $status)'}'
    '. El sitio no tiene inicio de sesión; '
    'revisa tu conexión y toca Try again.';

Future<String> _fetchHtml(
  _Site site,
  Dio dio,
  String url, {
  CancelToken? cancelToken,
}) async {
  // Guest-honest: no sign-in exists to reconnect
  // (§1042), so the error names the answer and Retry.
  String guestError(int? status) => verGuestError(site.name, status);
  Future<String> hiddenOrThrow(int? status) async {
    try {
      final String? hidden = await verGuestHiddenDocument(site, url);
      site.logger.info(
        '${site.name} leg=hidden '
        'outcome=${hidden != null
            ? 'ok'
            : websiteDocumentReader == null
            ? 'no-reader'
            : 'unusable'} '
        'status=$status '
        'cards=${hidden == null ? 0 : 'pp-card'.allMatches(hidden).length}',
      );
      if (hidden != null) return hidden;
    } on Object catch (error) {
      site.logger.info(
        '${site.name} leg=hidden '
        'outcome=${hiddenSessionFailureOutcome(error)} '
        'status=$status cards=0',
      );
    }
    throw VerComicsPornoException(guestError(status), statusCode: status);
  }

  final Response<dynamic> response;
  try {
    response = await dio.get<dynamic>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'text/html,application/xhtml+xml',
          'Referer': '${site.base}${site.homePath}',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    site.logger.info(
      '${site.name} leg=dio outcome=error '
      'status=${e.response?.statusCode} cards=0',
    );
    return hiddenOrThrow(e.response?.statusCode);
  }
  final String html = response.data?.toString() ?? '';
  final int status = response.statusCode ?? 0;
  // §1165: wall markers beside real cards are the
  // lingering challenge script, not a wall.
  if (status >= 400 || (_looksLikeWall(html) && !verGuestHtmlUsable(html))) {
    site.logger.info(
      '${site.name} leg=dio outcome=${_looksLikeWall(html) ? 'wall' : 'error'} '
      'status=$status cards=${'pp-card'.allMatches(html).length}',
    );
    return hiddenOrThrow(status == 0 ? null : status);
  }
  return html;
}

/// Listing route for a query (HAR §1007): empty = Home,
/// `tag:<x>` = `/tags/<x>`, `artist:<x>` =
/// `/artistas/<x>` (VerComicsPorno), plain words =
/// WordPress search on the Home path. `order:score`
/// has no verified Hot route, never faked.
String _listUrl(_Site site, String tags, int page) {
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  String? tag;
  String? artist;
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('tag:') || lower.startsWith('etiqueta:')) {
      tag = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.startsWith('artist:') || lower.startsWith('artista:')) {
      artist = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  final String suffix = page > 1 ? 'page/$page/' : '';
  if (artist != null && text.isEmpty && site.detailPrefix.isEmpty) {
    return '${site.base}/artistas/${Uri.encodeComponent(artist)}/$suffix';
  }
  if (tag != null && text.isEmpty) {
    return '${site.base}/tags/${Uri.encodeComponent(tag)}/$suffix';
  }
  if (text.isEmpty && tag == null && artist == null) {
    return page > 1
        ? '${site.base}${site.homePath}/page/$page/'
        : '${site.base}${site.homePath}';
  }
  final String query = Uri.encodeQueryComponent(
    [...text, ?tag, ?artist].join(' '),
  );
  return page > 1
      ? '${site.base}${site.homePath}/page/$page/?s=$query'
      : '${site.base}${site.homePath}/?s=$query';
}

/// §1151: detail tag tap searches the site tag page
/// (`tag:<x>` → `/tags/<x>/`), artist the artist page
/// where the site has one (VerComicsPorno
/// `/artistas/<x>`; VerMangaPorno artist chips are
/// tags, so `tag:artist-<x>`), never a bare title word.
String verTagSearchTag(String host, String category, String tag) {
  // §1460: exact href slug learned at parse wins over
  // the label-derived guess (furry → furry-xxx,
  // artista chip → tags/artista-mr-e).
  final String base = isVerComicsPornoHost(host)
      ? verComicsPornoBaseUrl
      : verMangaPornoBaseUrl;
  final String? learned =
      _tagSearchByKey['$base|$category|${_tag(tag)}'] ??
      _tagSearchByKey['$base|general|${_tag(tag)}'] ??
      _tagSearchByKey['$base|artist|${_tag(tag)}'];
  if (learned != null) return learned;
  if (category == 'artist') {
    return isVerComicsPornoHost(host) ? 'artist:$tag' : 'tag:artist-$tag';
  }
  return 'tag:$tag';
}

String verComicsPornoListUrl(String tags, int page) =>
    _listUrl(_comics, tags, page);
String verMangaPornoListUrl(String tags, int page) =>
    _listUrl(_manga, tags, page);

Future<List<Post>> _search(
  _Site site,
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) async {
  final String html = await _fetchHtml(
    site,
    dio,
    _listUrl(site, tags, page),
    cancelToken: cancelToken,
  );
  List<Post> posts = _parseList(site, html);
  // §1165: a 200 Home with no parseable cards is a
  // wall/markup drift, not an empty archive (the
  // §1163 ExHentai empty-listing pattern). Read the
  // same page in the hidden guest browser once;
  // a searched/tag page may legitimately be empty.
  if (posts.isEmpty && tags.trim().isEmpty && page == 1) {
    final String? hidden = await verGuestHiddenDocument(
      site,
      _listUrl(site, tags, page),
    ).catchError((Object _) => null);
    site.logger.info(
      '${site.name} leg=hidden outcome='
      '${hidden == null ? 'empty-listing-unusable' : 'empty-listing'} '
      'cards=${hidden == null ? 0 : 'pp-card'.allMatches(hidden).length}',
    );
    if (hidden != null) posts = _parseList(site, hidden);
    if (posts.isEmpty) {
      throw VerComicsPornoException(verGuestError(site.name, null));
    }
  }
  // §1460: a tapped tag/artist page reading empty is
  // never the honest end — the comic it came from
  // exists. Cards present but unparsed = markup
  // drift: hidden guest leg once. Still empty (slug
  // drift, accent label): WordPress search form for
  // the same words, logged, never silent No posts.
  if (posts.isEmpty &&
      page == 1 &&
      RegExp(r'(?:tag|artist|etiqueta|artista):').hasMatch(tags)) {
    if (html.contains('pp-card')) {
      final String? hidden = await verGuestHiddenDocument(
        site,
        _listUrl(site, tags, page),
      ).catchError((Object _) => null);
      if (hidden != null) posts = _parseList(site, hidden);
      site.logger.info(
        '${site.name} leg=hidden outcome=tag-empty-listing '
        'cards=${hidden == null ? 0 : 'pp-card'.allMatches(hidden).length} '
        'posts=${posts.length}',
      );
    }
    if (posts.isEmpty) {
      final String words = tags
          .replaceAll(RegExp(r'(?:tag|artist|etiqueta|artista):'), '')
          .replaceAll(RegExp(r'[_-]+'), ' ')
          .trim();
      if (words.isNotEmpty) {
        final String fallbackHtml = await _fetchHtml(
          site,
          dio,
          _listUrl(site, words, page),
          cancelToken: cancelToken,
        );
        posts = _parseList(site, fallbackHtml);
        site.logger.info(
          '${site.name} leg outcome=tag-search-fallback '
          'posts=${posts.length}',
        );
      }
    }
  }
  site.logger.info(
    '${site.name} leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} '
    'cards=${posts.length} '
    'covers=${posts.where((p) => p.preview != null).length}',
  );
  return posts;
}

Future<List<Post>> verComicsPornoSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) => _search(_comics, dio, tags: tags, page: page, cancelToken: cancelToken);

Future<List<Post>> verMangaPornoSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
}) => _search(_manga, dio, tags: tags, page: page, cancelToken: cancelToken);

/// §1036: detail read this run, by site+slug. Opening
/// the pool refetched the detail; a wall/empty second
/// read failed the pool over pages already on screen
/// (the HentaiDB §1032 failure).
final Map<String, ({Post post, List<Post> pages})> _detailCache = {};

Future<({Post post, List<Post> pages})> _detail(
  _Site site,
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) async {
  final String key = '${site.base}:$slug';
  final ({Post post, List<Post> pages})? cached = _detailCache[key];
  if (preferCache && cached != null && cached.pages.isNotEmpty) {
    site.logger.info(
      '${site.name} leg outcome=pool-cache pages=${cached.pages.length}',
    );
    return cached;
  }
  try {
    final String html = await _fetchHtml(
      site,
      dio,
      site.detailUrl(slug),
      cancelToken: cancelToken,
    );
    final ({Post post, List<Post> pages}) detail = _parseDetail(
      site,
      html,
      slug,
    );
    if (_prohibited(site, detail.post)) {
      throw UnsupportedError(prohibitedContentMessage);
    }
    if (detail.pages.isNotEmpty) _detailCache[key] = detail;
    site.logger.info(
      '${site.name} leg outcome=detail pages=${detail.pages.length} '
      'tags=${detail.post.allTags.length} '
      'artist=${detail.post.uploaderName != null}',
    );
    return detail;
  } on Object {
    if (cached != null && cached.pages.isNotEmpty) {
      site.logger.info(
        '${site.name} leg outcome=pool-cache pages=${cached.pages.length}',
      );
      return cached;
    }
    rethrow;
  }
}

Future<({Post post, List<Post> pages})> verComicsPornoDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) => _detail(
  _comics,
  dio,
  slug,
  cancelToken: cancelToken,
  preferCache: preferCache,
);

Future<({Post post, List<Post> pages})> verMangaPornoDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
  bool preferCache = false,
}) => _detail(
  _manga,
  dio,
  slug,
  cancelToken: cancelToken,
  preferCache: preferCache,
);
