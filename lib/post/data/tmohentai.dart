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
/// §1033 (Okami 2026-12-25 20:21 CST, site detail
/// panel vs app detail with no tags: «En tmohentai
/// no esta apareciendo los tags, y como no aparecen
/// los tags no se esta filtrando y bloqueando el
/// contenido de shota y loli»): the real detail
/// serves tags as chips in an INFORMACIÓN panel
/// (SINOPSIS / TYPE / TAGS / AUTOR / UPLOADED BY /
/// LANGUAGE), not `/filter/<tag>` links, so the
/// §997–§1006 link-only parser saw no tags at all
/// and the hard block never fired. Tags now come
/// from that panel (chips, labels, data attributes,
/// meta/script fallbacks), synopsis and artist ride
/// along, and a listing card carrying no tags is
/// enriched from its detail panel before it paints
/// (cached, bounded), so shota/loli works drop in
/// list, detail and pool. No unlock.
/// §1052 (Okami 2026-12-25 21:54 CST Android,
/// `tag:bisex…` placeholders: «A veces tarda mucho
/// en cargar tmohentai»): enrichment waited in
/// batches of four, so the slowest detail of each
/// batch (20 s receive timeout) gated the next
/// batch and the whole page sat on placeholders.
/// Enrichment is now a continuous pool of eight
/// workers (Itaku §658 precedent), cached/prohibited
/// slugs resolve before any request, and the
/// enrichment parse is meta-only (tags/artist/
/// synopsis, no page images). No card paints before
/// its enrichment resolves, so the loli/shota hard
/// block is unchanged.
/// §1053 (Okami 2026-12-25 21:55 CST Android,
/// detail «no artist» vs site AUTOR JAMES HOWARD:
/// «Tampoco esta marcando el artista»): the AUTOR,
/// UPLOADED BY and LANGUAGE chips carry an icon or
/// flag element beside their text, and the chip
/// reader only accepted childless leaves, so tags
/// and TYPE (plain chips) painted while artist,
/// uploader and language silently dropped. A chip
/// whose children carry no text (icon/flag only)
/// now reads by its own text; artist marks as the
/// artist tag and UPLOADED BY stays the uploader,
/// never conflated. Loli/shota block unchanged.
/// §1061 (Okami 2026-12-25 22:57 CST Android, pool
/// placeholders then «Failed to load pool»: «Los
/// pools en tmohentai tardan mucho en cargar»):
/// opening a pool re-fetched detail + reader in
/// series even when the detail had just loaded,
/// and a reader timeout (non-wall Dio error)
/// propagated and failed the whole pool although
/// inline pages existed. Full detail+pages now
/// cache by slug (pool preferCache, pattern
/// HentaiDB §1032/nhentai §1034), a failed refetch
/// falls back to that cache, and any reader error
/// falls back to the inline pages. A prohibited
/// work is never cached or served from cache.
/// §1062 (Okami 2026-12-25 23:19 CST: «Es
/// tmohentai, que no muestra los corazones para dar
/// like»): §1054 hid the heart for lack of a
/// verified route, but the live detail (guest,
/// verified from the VM) serves a signed-in status
/// toggle «Favorito / Pendiente»
/// (`#status-btn-group[data-url]` +
/// `.status-btn[data-status]`, POST `_token` +
/// `status`, answers `{active}`; clicking the
/// active status clears it). The heart now drives
/// that own toggle: it reads the detail with the
/// saved session, takes the URL/CSRF/status values
/// the page itself serves (never an invented
/// route), and confirms by the answered `active`.
/// No local like; guest gets the sign-in hint and
/// Bookmarks. Loli/shota block unchanged.
/// §1212 (Okami 2026-12-30 13:31 CST, PC Manga build
/// §1162–§1189, Anonymous Home «Failed to load posts»
/// Cloudflare: «tmohentai no funciona en guest»): the
/// read leg was Dio-only, so a Cloudflare wall on the
/// guest Home was final and the error told a guest to
/// reconnect a session that was never saved — the
/// MyGallery §1162 / VerComicsPorno §1165 shape in
/// this source, which never got their hidden read
/// leg. A wall/403/503 now falls to the hidden
/// browser reading the same page (guest as-is, saved
/// session seeded cookies + Web Storage when one
/// exists, §1181 shape); only a real page counts,
/// never the wall itself. Loli/shota block unchanged.
/// §1212 enmienda (Okami 2026-12-30 13:33 CST, PC
/// Manga Favorites signed in «Failed to load posts»
/// Try again: «Y con sesion no carga favoritos»):
/// favorites() had no TMOHentai branch, so Favorites
/// fell to generic e621 `/favorites.json` (Weasyl
/// §1195 / nhentai §1210 twin). Account favourites
/// are the site's own `/favoritos` page (§1041 nav
/// «Mis favoritos»), read Dio-first and, when Dio
/// lands on the login page, through the hidden leg
/// seeded cookies + Web Storage. Loli/shota block
/// unchanged; guest gets the sign-in hint.
/// §1246 (Okami 2026-12-30 16:47 CST, PC Manga build
/// §1190–§1221, Favorites Failed/Try again: «Sigue
/// sin mostrar favoritos en tmohentai»): §1212's
/// plain hidden reader answers with the committed
/// document, still wall/login shell on PC (and that
/// build lacked the §1223 async predicate), while a
/// non-403/503 Dio error rethrew raw as bare Failed.
/// Reader wall/login/throw now falls to a seeded
/// script runner waiting for real /library/ cards
/// (MyGallery §1242 shape), any Dio error tries the
/// hidden leg, and login HTML never counts usable.
/// Loli/shota block unchanged.
/// §1299 (Okami 2026-12-31 12:36 CST, PC Manga build
/// §1276–§1285, toast Failed to add to favorites:
/// «Tmohentai tambien esta dando error con los likes
/// y favoritos»): every hidden leg still seeded the
/// full saved jar, incl. the sign-in cf_clearance
/// that answers a fresh bot check in a hidden window
/// (§1285/§1290/§1296/§1298 family, this source
/// unswept), so the like detail landed wall/guest
/// (no toggle) or its POST was rejected, and the
/// §1246 Favorites hidden leg hit the same wall.
/// Session-only seed first, one full-jar retry only
/// if transport cookies were stripped and the state
/// is unchanged (Tumblr §1286 shape); an answered
/// unconfirmed toggle never re-posts. Loli/shota
/// block unchanged.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

final _logger = Logger('TmoHentai');

const String tmoHentaiBaseUrl = 'https://tmohentai.app';

/// §1310 enmienda (Okami 2026-12-31 14:33 CST):
/// «https://tmohentai.app/perfil?tab=favorites
/// Recuerda que se muestran ahi los favoritos» —
/// account favourites live on the profile tab,
/// never the proven-404 `/favoritos` (§1246/§1309).
/// HAR enmienda (Okami 2026-12-31 14:43 CST,
/// tmohentai-favoritos.har, sanitized — no Cookie
/// header in the export): GET this URL answered
/// 200 server-rendered signed-in (logout/profile),
/// pfl-manga-card cover+title anchors to
/// /library/<type>/<id>/<slug>, covers on
/// storage.tmohentai.app/mangas/<id>/1.webp, no
/// favorites XHR/API and no pagination links;
/// the existing list parser reads that shape.
/// The capture holds no like toggle POST, so the
/// heart route stays as §1062/§1087 proved it.
const String tmoHentaiFavoritesUrl =
    '$tmoHentaiBaseUrl/perfil?tab=favorites';

bool tmoHentaiIsFavoritesUrl(String url) =>
    url.contains('/perfil') && url.contains('tab=favorites') ||
    url.contains('/favoritos');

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

String _fold(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[áàäâ]'), 'a')
    .replaceAll(RegExp(r'[éèëê]'), 'e')
    .replaceAll(RegExp(r'[íìïî]'), 'i')
    .replaceAll(RegExp(r'[óòöô]'), 'o')
    .replaceAll(RegExp(r'[úùüû]'), 'u')
    .replaceAll('ñ', 'n')
    .replaceAll('ç', 'c');

String _tag(String value) => _fold(
  value,
).replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');

void _addTag(List<String> tags, String? raw) {
  final String label = (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  if (label.isEmpty || label.length > 60) return;
  if (!tags.any((t) => _tag(t) == _tag(label))) tags.add(label);
}

/// Tags named by a link: `/filter/<tag>`, `/tags/<tag>`,
/// `/genre/<tag>`… or a `?tag=`/`?genre=` query value.
List<String> _tagsFromHref(String href) {
  final Uri? uri = Uri.tryParse(
    Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
  );
  if (uri == null || !isTmoHentaiHost(uri.host)) return const [];
  final List<String> tags = [];
  final List<String> seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  const Set<String> tagRoots = {
    'filter',
    'tag',
    'tags',
    'categoria',
    'categorias',
    'category',
    'categories',
    'genre',
    'genres',
    'genero',
    'generos',
    'etiqueta',
    'etiquetas',
  };
  if (seg.length >= 2 && tagRoots.contains(_fold(seg.first))) {
    _addTag(tags, Uri.decodeComponent(seg[1]).replaceAll('-', ' '));
  }
  for (final String key in [
    'tag',
    'tags',
    'genre',
    'genres',
    'genero',
    'generos',
    'category',
    'categoria',
    'etiqueta',
    'etiquetas',
    'filter',
  ]) {
    final String? value = uri.queryParameters[key];
    if (value == null) continue;
    for (final String part in value.split(RegExp(r'[,;|]'))) {
      _addTag(tags, part.replaceAll('-', ' ').replaceAll('_', ' '));
    }
  }
  return tags;
}

/// `data-tags="a,b"` style attributes on [root] itself
/// and its descendants (card/detail containers).
List<String> _tagsFromDataAttributes(Element root) {
  final List<String> tags = [];
  for (final Element el in [root, ...root.querySelectorAll('*')]) {
    for (final String attr in [
      'data-tags',
      'data-tag',
      'data-genres',
      'data-genre',
      'data-categories',
      'data-category',
      'data-etiquetas',
    ]) {
      final String? value = el.attributes[attr];
      if (value == null) continue;
      for (final String part in value.split(RegExp(r'[,;|]'))) {
        _addTag(tags, part);
      }
    }
  }
  return tags;
}

const Set<String> _metaLabels = {
  'sinopsis',
  'synopsis',
  'descripcion',
  'description',
  'type',
  'tipo',
  'tags',
  'etiquetas',
  'generos',
  'genres',
  'categories',
  'categorias',
  'autor',
  'author',
  'artista',
  'artist',
  'uploaded by',
  'subido por',
  'language',
  'idioma',
  'creado',
  'created',
  'actualizado',
  'updated',
  'compartir',
  'share',
  'informacion',
  'information',
};

String _ownText(Element el) => el.nodes
    .whereType<Text>()
    .map((n) => n.text)
    .join(' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');

String _labelKey(String text) =>
    _fold(text).replaceAll(RegExp(r'[^a-z0-9 ]'), '').trim();

bool _isLabelElement(Element el, Set<String> labels) =>
    labels.contains(_labelKey(_ownText(el)));

/// Leaf chip texts inside a scope: short, few words,
/// never a metadata label itself.
/// §1053: a chip is a leaf by text, not by markup —
/// AUTOR/UPLOADED BY chips hold an icon element and
/// LANGUAGE a flag beside the name, so childless-only
/// reading dropped artist/uploader/language while
/// plain TAGS/TYPE chips painted.
bool _isChipLeaf(Element el) =>
    el.children.every((child) => child.text.trim().isEmpty);

String _chipText(Element el) =>
    _ownText(el).isNotEmpty ? _ownText(el) : el.text.trim();

List<String> _chipTexts(Element scope) {
  final List<String> values = [];
  for (final Element el in scope.querySelectorAll(
    'a, span, li, button, div, p, td, dd',
  )) {
    if (!_isChipLeaf(el)) continue;
    final String text = _chipText(el).replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty || text.length > 40) continue;
    if (text.split(' ').length > 4) continue;
    if (_metaLabels.contains(_labelKey(text))) continue;
    if (!values.any((v) => _tag(v) == _tag(text))) values.add(text);
  }
  return values;
}

/// Values of one INFORMACIÓN-panel section (§1033
/// screenshot: SINOPSIS / TYPE / TAGS / AUTOR /
/// UPLOADED BY / LANGUAGE with chip values, no
/// `/filter/` links). The label's own row or its
/// following sibling holds the chips; a container
/// holding other labels is the whole panel and is
/// never read as one section.
List<String> _sectionValues(Element root, Set<String> labels) {
  for (final Element el in root.querySelectorAll(
    'h1, h2, h3, h4, h5, h6, span, div, p, dt, th, strong, b, label, td',
  )) {
    if (!_isLabelElement(el, labels)) continue;
    final List<Element?> scopes = [
      el.nextElementSibling,
      el.parent?.nextElementSibling,
      el.parent,
      el.parent?.parent,
    ];
    final Set<Element> seen = {};
    for (final Element? scope in scopes) {
      if (scope == null || !seen.add(scope)) continue;
      final bool wholePanel = scope
          .querySelectorAll('span, div, p, dt, th, strong, b, label, td')
          .any(
            (other) =>
                !identical(other, el) && _isLabelElement(other, _metaLabels),
          );
      if (wholePanel) continue;
      final List<String> values = _chipTexts(scope);
      if (values.isNotEmpty) return values;
    }
  }
  return const [];
}

/// Long text of one panel section (SINOPSIS).
String? _sectionText(Element root, Set<String> labels) {
  for (final Element el in root.querySelectorAll(
    'h1, h2, h3, h4, h5, h6, span, div, p, dt, th, strong, b, label, td',
  )) {
    if (!_isLabelElement(el, labels)) continue;
    final List<Element?> scopes = [
      el.nextElementSibling,
      el.parent?.nextElementSibling,
      el.parent,
      el.parent?.parent,
    ];
    final Set<Element> seen = {};
    for (final Element? scope in scopes) {
      if (scope == null || !seen.add(scope)) continue;
      String best = '';
      for (final Element node in [scope, ...scope.querySelectorAll('p, div')]) {
        if (node.children.isNotEmpty && !identical(node, scope)) continue;
        final String text = node.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (text.length > best.length &&
            !_metaLabels.contains(_labelKey(text))) {
          best = text;
        }
      }
      // Strip the label itself when the row carries it.
      for (final String label in labels) {
        if (_fold(best).startsWith(label)) {
          best = best.substring(label.length).trim();
          break;
        }
      }
      if (best.length >= 20) return best;
    }
  }
  return null;
}

/// Chip-class elements (`class="…tag…"`) in a card.
List<String> _chipClassTags(Element root) {
  final List<String> tags = [];
  for (final Element el in root.querySelectorAll('a, span, li, button, div')) {
    if (!_isChipLeaf(el)) continue;
    final String cls = _fold(el.className);
    if (!RegExp(
      r'(tag|genre|genero|categoria|category|chip|badge)',
    ).hasMatch(cls)) {
      continue;
    }
    final String text = _chipText(el).replaceAll(RegExp(r'\s+'), ' ');
    if (text.length <= 40 && text.split(' ').length <= 4) {
      _addTag(tags, text);
    }
  }
  return tags;
}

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
  String? uploader,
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
    // §1053: AUTOR is the artist tag; UPLOADED BY
    // is the uploader — distinct, never conflated.
    uploaderName: uploader ?? artist,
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

/// General tags only — the artist category rides
/// separately so a rebuild never duplicates the
/// artist into general (§1053).
List<String> _generalTags(Post post) => [
  for (final MapEntry<String, List<String>> entry in post.tags.entries)
    if (entry.key != 'artist') ...entry.value,
];

String? _artistTag(Post post) => post.tags['artist']?.firstOrNull;

/// Work types under `/library/<type>/<id>/<slug>`.
const Set<String> _libraryTypes = {
  'comic',
  'manga',
  'doujinshi',
  'manhwa',
  'manhua',
  'one_shot',
  'one-shot',
  // §1035: live Home serves these types too;
  // without them their cards never painted.
  'hentai',
  'otros',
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
      // §1033: tags may be links, panel chips,
      // chip-class spans or data attributes — the
      // §1006 `/filter/`-only read missed the real
      // chip form, so shota/loli cards painted.
      for (final Element link in scope.querySelectorAll('a[href]')) {
        for (final String t in _tagsFromHref(link.attributes['href'] ?? '')) {
          _addTag(cardTags, t);
        }
        final String label = link.text.trim();
        if (_tagsFromHref(link.attributes['href'] ?? '').isNotEmpty) {
          _addTag(cardTags, label);
        }
      }
      for (final String t in _sectionValues(scope, const {
        'tags',
        'etiquetas',
        'generos',
        'genres',
        'categorias',
        'categories',
      })) {
        _addTag(cardTags, t);
      }
      for (final String t in _chipClassTags(scope)) {
        _addTag(cardTags, t);
      }
      for (final String t in _tagsFromDataAttributes(scope)) {
        _addTag(cardTags, t);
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
  String? artist, [
  String? uploader,
]) {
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
        uploaderName: uploader ?? artist,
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
  String? uploader,
}) =>
    _pagePosts(_scopeImages(parse(html)), slug, title, tags, artist, uploader);

/// Detail: title, tags, artist, cover, the reader
/// upload ids the page itself links (`/view_uploads/
/// <id>`, §1000) and any page images inline.
({Post post, List<Post> pages, List<String> uploads}) parseTmoHentaiDetail(
  String html,
  String slug, {
  bool metaOnly = false,
}) {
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
  final Element root = doc.body ?? doc.documentElement!;
  // §1033: the real detail panel serves chips under
  // TAGS / TYPE / LANGUAGE and the author under
  // AUTOR — none of them `/filter/` links.
  for (final String t in _sectionValues(root, const {
    'tags',
    'etiquetas',
    'generos',
    'genres',
    'categorias',
    'categories',
  })) {
    _addTag(tags, t);
  }
  for (final String t in _sectionValues(root, const {'type', 'tipo'})) {
    _addTag(tags, t);
  }
  for (final String t in _sectionValues(root, const {'language', 'idioma'})) {
    _addTag(tags, t);
  }
  artist = _sectionValues(root, const {
    'autor',
    'author',
    'artista',
    'artist',
  }).firstOrNull;
  final String? uploader = _sectionValues(root, const {
    'uploaded by',
    'subido por',
  }).firstOrNull;
  // §1053: no fallback conflation — a missing AUTOR
  // stays no artist; UPLOADED BY is only uploader.
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final List<String> seg =
        Uri.tryParse(
          Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
        )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
        const [];
    for (final String t in _tagsFromHref(href)) {
      _addTag(tags, t);
      _addTag(tags, a.text.trim());
    }
    if (seg.length >= 2 &&
        const {
          'autor',
          'autores',
          'artista',
          'artistas',
          'artist',
          'artists',
          'author',
          'authors',
        }.contains(_fold(seg.first))) {
      artist ??= a.text.trim().isEmpty
          ? seg.last.replaceAll('-', ' ')
          : a.text.trim();
    }
    if (!metaOnly &&
        seg.length == 2 &&
        seg.first == 'view_uploads' &&
        int.tryParse(seg[1]) != null &&
        !uploads.contains(seg[1])) {
      uploads.add(seg[1]);
    }
  }
  if (tags.isEmpty) {
    // Fallbacks only when the panel/links named
    // nothing: meta tags, then embedded JSON arrays.
    for (final Element meta in doc.querySelectorAll('meta')) {
      final String key = _fold(
        meta.attributes['property'] ?? meta.attributes['name'] ?? '',
      );
      if (key != 'article:tag' && key != 'keywords') continue;
      for (final String part in (meta.attributes['content'] ?? '').split(
        RegExp(r'[,;|]'),
      )) {
        _addTag(tags, part);
      }
    }
  }
  if (tags.isEmpty) {
    for (final Element script in doc.querySelectorAll('script')) {
      for (final RegExpMatch array in RegExp(
        r'"(?:tags|genres|categories|etiquetas|generos|categorias)"\s*:\s*\[([^\]]{0,3000})\]',
        caseSensitive: false,
      ).allMatches(script.text)) {
        for (final RegExpMatch quoted in RegExp(
          r'"(?:name|slug|title)"\s*:\s*"([^"]+)"|"([A-Za-z][^"/\\]{0,40})"',
        ).allMatches(array.group(1) ?? '')) {
          _addTag(tags, quoted.group(1) ?? quoted.group(2));
        }
      }
      if (tags.isNotEmpty) break;
    }
  }
  final String synopsis =
      _sectionText(root, const {
        'sinopsis',
        'synopsis',
        'descripcion',
        'description',
      }) ??
      doc
          .querySelector('meta[property="og:description"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  // §1052: enrichment needs only tags/artist/
  // synopsis; page images are detail/pool work.
  final List<String> images = metaOnly ? const [] : _scopeImages(doc);
  final String? ogImage = doc
      .querySelector('meta[property="og:image"]')
      ?.attributes['content']
      ?.trim();
  final String? cover = (ogImage != null && _isContentImage(ogImage))
      ? Uri.parse(tmoHentaiBaseUrl).resolve(ogImage).toString()
      : images.firstOrNull;
  final List<Post> pages = _pagePosts(
    images,
    slug,
    title,
    tags,
    artist,
    uploader,
  );
  final Post post = _comicPost(
    slug: slug,
    title: title,
    cover: cover,
    tags: tags,
    artist: artist,
    uploader: uploader,
    // §1033: synopsis rides in the description, so a
    // minor signal named there blocks even if a tag
    // chip form changes again.
    description: synopsis == title ? '' : synopsis,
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

/// §1212: a hidden answer counts only as a real
/// TMOHentai page, never the wall itself; real
/// `/library/` cards win lingering wall markers
/// beside them (§1165 shape).
bool tmoHentaiHtmlUsable(String html) {
  if (html.trim().isEmpty) return false;
  if (html.contains('/library/')) return true;
  if (tmoHentaiLooksLikeLogin(html)) return false;
  final String lower = html.toLowerCase();
  return !_looksLikeWall(html) &&
      (lower.contains('tmohentai') || lower.contains('og:title'));
}

/// §1309 (Okami 2026-12-31 13:48 CST, PC build
/// §1286–§1299 log: Dio /favoritos 404, hidden
/// run-script timeouts 30/40 s, read-error
/// attempt=0 seeded=7): the §1306 caller-bound
/// class unswept here — every hidden caller bound
/// was 25 s, shorter than desktop readiness
/// (~30 s past the wall) plus the script deadline
/// (read 22 s, nav 14 s + 15 s fetch), so the
/// timeout abandoned attempt 0 in the serial
/// hidden queue and the full-jar retry queued
/// behind a leg nobody awaited. The reader leg
/// had no bound at all (§1261 MyGallery shape).
/// Bounds now cover readiness + script; the
/// known-404 /favoritos route (§1246, still 404
/// in this log) goes nav-link first with a saved
/// session instead of burning Dio + hidden-read
/// attempts before the nav leg.
const Duration tmoHentaiReaderTimeout = Duration(seconds: 12);
const Duration tmoHentaiRunnerTimeout = Duration(seconds: 55);
const Duration tmoHentaiFavoritesNavTimeout = Duration(seconds: 60);
const Duration tmoHentaiLikeRunnerTimeout = Duration(seconds: 45);

/// §1299 seed attempts: session-only first, one
/// full-jar retry only if transport cookies were
/// stripped (Tumblr §1286 shape).
List<Map<String, String>> tmoHentaiSeedAttempts(Map<String, String>? headers) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  return [stripped, if (full.length != stripped.length) full];
}

/// §1212: read [url] in the hidden browser (real
/// browser agent; guest as-is, saved session seeded
/// cookies + Web Storage when one exists). Own host
/// only; null when no reader/unusable.
Future<String?> tmoHentaiHiddenDocument(
  String url, {
  Map<String, String>? sessionHeaders,
}) async {
  if (!isTmoHentaiHost(Uri.tryParse(url)?.host ?? '')) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final attempts = tmoHentaiSeedAttempts(sessionHeaders);
  for (int attempt = 0; attempt < attempts.length; attempt++) {
    final Map<String, String> seedCookies = attempts[attempt];
    if (reader != null) {
      try {
        final String html = await reader(
          host: tmoHentaiBaseUrl,
          url: url,
          seedCookies: seedCookies,
          seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
        ).timeout(tmoHentaiReaderTimeout);
        if (tmoHentaiHtmlUsable(html) && !tmoHentaiLooksLikeLogin(html)) {
          return html;
        }
      } on Object {
        // §1246: reader throw/shell is not final.
      }
    }
    if (runner == null) continue;
    try {
      final String text = await runner(
        pageUrl: url,
        script: tmoHentaiReadScript,
        seedCookies: seedCookies,
        seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
      ).timeout(tmoHentaiRunnerTimeout);
      final Object? decoded = jsonDecode(text);
      final String html = decoded is Map ? '${decoded['html'] ?? ''}' : '';
      final bool ok = decoded is Map && decoded['outcome'] == 'ok';
      _logger.info(
        'TmoHentai leg=hidden outcome=read-${ok ? 'ok' : 'unusable'} '
        'attempt=$attempt seeded=${seedCookies.length}',
      );
      if (ok && tmoHentaiHtmlUsable(html) && !tmoHentaiLooksLikeLogin(html)) {
        return html;
      }
    } on Object {
      _logger.info(
        'TmoHentai leg=hidden outcome=read-error '
        'attempt=$attempt seeded=${seedCookies.length}',
      );
    }
  }
  return null;
}

/// §1246 seeded read script: waits for real work
/// cards (or a settled favoritos page) without wall
/// or login markers; shell/login never counts.
const String tmoHentaiReadScript = r'''
(() => {
  const start = Date.now();
  const deadline = start + 22000;
  const poll = () => {
    const html = document.documentElement?.outerHTML || '';
    const lower = html.toLowerCase();
    const wall = lower.includes('just a moment') ||
      lower.includes('cf-challenge') ||
      lower.includes('checking your browser');
    const login = !!document.querySelector('input[type="password"]');
    const cards = document.querySelectorAll('a[href*="/library/"]').length;
    // §1246 enmienda log: /favoritos answered 404
    // twice; a not-found page body is never a
    // settled favoritos page.
    const notFound = cards === 0 &&
      (lower.includes('404') ||
       lower.includes('not found') ||
       lower.includes('no encontrada') ||
       lower.includes('no encontrado'));
    if (notFound) {
      post(JSON.stringify({outcome: 'not-found', html: html}));
      return;
    }
    const favPage = ((location.pathname.includes('perfil') &&
        location.search.includes('tab=favorites')) ||
      location.pathname.includes('favoritos')) &&
      !login && !wall && document.body &&
      document.body.innerText.trim().length > 0 &&
      Date.now() - start > 4000;
    if (!wall && !login && (cards > 0 || favPage)) {
      post(JSON.stringify({outcome: 'ok', html: html}));
      return;
    }
    if (Date.now() > deadline) {
      post(JSON.stringify({
        outcome: wall ? 'wall' : login ? 'login' : notFound ? 'not-found' : 'empty',
        html: html,
      }));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
''';

/// §1246 enmienda log (2026-12-30 16:48 CST):
/// Dio GET /favoritos answered 404 twice and the
/// hidden leg timed out at 40 s, so the hardcoded
/// favoritos route is not proven live. Follow the
/// favoritos link the site's own signed-in nav
/// serves instead (Comix/MyGallery shape), fetch
/// same-origin with credentials, never guess a
/// route; no link = honest no-link.
/// §1310 base (Okami 2026-12-31 14:33 CST, PC
/// build §1300–§1309 log «Tmohentai»): nav
/// attempts seeded=7/8 both burned the runner's
/// internal 40 s with no outcome. Beside the
/// shared readiness root
/// (hiddenHeadlessReadyProbe) and the profile-tab
/// route above, the fetch abort timer was cleared
/// before res.text(), so a stalled body hung past
/// every bound, and 14 s poll + 15 s fetch could
/// outlive the internal 40 s once readiness ate
/// time. Abort now covers the body; poll/fetch
/// fit inside the bound.
const String tmoHentaiFavoritesNavScript = r"""
(() => {
  const start = Date.now();
  const deadline = start + 10000;
  const poll = async () => {
    const html = document.documentElement?.outerHTML || '';
    const lower = html.toLowerCase();
    const wall = lower.includes('just a moment') ||
      lower.includes('cf-challenge') ||
      lower.includes('checking your browser');
    const login = !!document.querySelector('input[type="password"]');
    if (!wall && !login) {
      const links = [...document.querySelectorAll('a[href]')];
      const link = links.find((a) => {
        const href = (a.getAttribute('href') || '').toLowerCase();
        const text = (a.textContent || '').trim().toLowerCase();
        return ((href.includes('perfil') &&
                 href.includes('tab=favorites')) ||
                href.includes('favoritos') ||
                href.includes('favorites') ||
                text.includes('mis favoritos') ||
                text === 'favoritos' ||
                text === 'favorites') &&
          !href.includes('/library/');
      });
      if (link) {
        try {
          const ctrl = new AbortController();
          const timer = setTimeout(() => ctrl.abort(), 12000);
          const res = await fetch(link.href, {
            credentials: 'include',
            signal: ctrl.signal,
          });
          // §1310: abort covers the body too.
          const body = await res.text();
          clearTimeout(timer);
          post(JSON.stringify({
            outcome: res.ok ? 'ok' : 'not-found',
            html: body,
          }));
        } catch (e) {
          post(JSON.stringify({outcome: 'error', html: ''}));
        }
        return;
      }
    }
    if (Date.now() > deadline) {
      post(JSON.stringify({
        outcome: wall ? 'wall' : login ? 'login' : 'no-link',
        html: html,
      }));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
""";

Future<String?> _hiddenFavoritesNavLeg({
  Map<String, String>? sessionHeaders,
}) async {
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner == null) return null;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  final attempts = tmoHentaiSeedAttempts(sessionHeaders);
  for (int attempt = 0; attempt < attempts.length; attempt++) {
    final Map<String, String> seedCookies = attempts[attempt];
    try {
      final String text = await runner(
        pageUrl: tmoHentaiBaseUrl,
        script: tmoHentaiFavoritesNavScript,
        seedCookies: seedCookies,
        seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
      ).timeout(tmoHentaiFavoritesNavTimeout);
      final Object? decoded = jsonDecode(text);
      final String outcome = decoded is Map
          ? '${decoded['outcome'] ?? ''}'
          : '';
      final String html = decoded is Map ? '${decoded['html'] ?? ''}' : '';
      final bool ok =
          outcome == 'ok' &&
          tmoHentaiHtmlUsable(html) &&
          !tmoHentaiLooksLikeLogin(html);
      _logger.info(
        'TmoHentai leg=hidden outcome=favorites-nav-$outcome '
        'attempt=$attempt seeded=${seedCookies.length} storage=$storage',
      );
      if (ok) return html;
    } on Object catch (error) {
      _logger.info(
        'TmoHentai leg=hidden '
        'outcome=favorites-nav-${hiddenSessionFailureOutcome(error)} '
        'attempt=$attempt seeded=${seedCookies.length} storage=$storage',
      );
    }
  }
  return null;
}

Future<String?> _hiddenLeg(
  String url,
  int? status, {
  Map<String, String>? sessionHeaders,
}) async {
  final int seeded = hiddenSeedCookiesWithoutTransport(sessionHeaders).length;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  try {
    final String? hidden = await tmoHentaiHiddenDocument(
      url,
      sessionHeaders: sessionHeaders,
    );
    _logger.info(
      'TmoHentai leg=hidden '
      'outcome=${hidden != null
          ? 'ok'
          : websiteDocumentReader == null && websitePageScriptRunner == null
          ? 'no-reader'
          : 'unusable'} '
      'status=$status seeded=$seeded storage=$storage',
    );
    return hidden;
  } on Object catch (error) {
    _logger.info(
      'TmoHentai leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'status=$status seeded=$seeded storage=$storage',
    );
    return null;
  }
}

/// §1212 guest-honest wall error: a guest is never
/// told to reconnect a session never saved; a saved
/// session is never deleted over one wall.
String tmoHentaiWalledError({required bool hasSession}) => hasSession
    ? 'TMOHentai respondió con comprobación de '
          'Cloudflare. Tu sesión guardada no se borró; '
          'reconecta la sesión web en Editar cuenta y '
          'confirma con la palomita, luego reintenta. '
          'Si sigue, hace falta un HAR sanitizado de '
          'Home.'
    : 'TMOHentai no cargó como guest: respondió con '
          'comprobación de Cloudflare y la lectura '
          'guest tampoco pasó. Toca Retry; iniciar '
          'sesión web en Editar cuenta también puede '
          'ayudar. Si sigue, hace falta un HAR '
          'sanitizado de Home.';

/// §1212 enmienda: login form with no work cards —
/// an account page answering guest, never an empty
/// favourites list.
bool tmoHentaiLooksLikeLogin(String html) {
  if (html.contains('/library/')) return false;
  final String lower = html.toLowerCase();
  return lower.contains('type="password"') || lower.contains("type='password'");
}

Future<String> _fetchHtml(
  Dio dio,
  String url, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final bool hasSession =
      hiddenSeedCookiesWithoutTransport(sessionHeaders).isNotEmpty ||
      customHostWebStorageRawEntries(sessionHeaders).isNotEmpty;
  Future<String> hiddenOrThrow(int? status) async {
    final String? hidden = await _hiddenLeg(
      url,
      status,
      sessionHeaders: sessionHeaders,
    );
    if (hidden != null) return hidden;
    // §1246 enmienda: /favoritos 404 in the log;
    // follow the nav-served favoritos link.
    if (tmoHentaiIsFavoritesUrl(url)) {
      final String? nav = await _hiddenFavoritesNavLeg(
        sessionHeaders: sessionHeaders,
      );
      if (nav != null) return nav;
    }
    throw TmoHentaiException(tmoHentaiWalledError(hasSession: hasSession));
  }

  // §1310: favourites URL is the profile tab
  // Okami named; Dio-first on that real route,
  // hidden read of the same URL on wall/login,
  // nav-served link only as last fallback. The
  // §1309 nav-first detour existed only because
  // /favoritos is a proven 404.
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(responseType: ResponseType.plain),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (tmoHentaiLooksLikeLogin(html)) {
      // §1212 enmienda: account page answered with the
      // login form (saved cookie not live on Dio);
      // the seeded hidden leg may still hold it.
      _logger.info('TmoHentai leg outcome=login');
      final String? hidden = await _hiddenLeg(
        url,
        response.statusCode,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null && !tmoHentaiLooksLikeLogin(hidden)) {
        return hidden;
      }
      throw TmoHentaiException(
        hasSession
            ? 'TMOHentai pidió iniciar sesión otra vez '
                  'con tu sesión guardada, que no se '
                  'borró. Reconecta la sesión web en '
                  'Editar cuenta, confirma con la '
                  'palomita y reintenta.'
            : 'Los favoritos de TMOHentai necesitan '
                  'iniciar sesión web en Editar cuenta '
                  'y confirmar con la palomita. Sin '
                  'sesión usa Bookmarks.',
      );
    }
    if (_looksLikeWall(html) && !tmoHentaiHtmlUsable(html)) {
      _logger.info('TmoHentai leg outcome=wall');
      return await hiddenOrThrow(response.statusCode);
    }
    return html;
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'TmoHentai leg outcome=error status=${e.response?.statusCode}',
    );
    // §1246: any Dio failure (404/500/timeout too)
    // tries the seeded hidden leg; raw rethrow was
    // the bare Failed/Try again of the screenshot.
    return hiddenOrThrow(e.response?.statusCode);
  }
}

/// Listing route for a query: empty = Home, `tag:<x>` /
/// single known tag word = `/filter/<x>`, plain words
/// = WordPress search. `order:score` has no verified
/// Hot route, so it stays Home order, never faked.
String tmoHentaiListUrl(String tags, int page) {
  // §1212 enmienda: account favourites page.
  if (RegExp(
    r'(^|\s)fav(ou?rite[sd]?)?(:|\s|$)',
  ).hasMatch(tags.trim().toLowerCase())) {
    return tmoHentaiFavoritesUrl;
  }
  final List<String> words = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && !w.toLowerCase().startsWith('order:'))
      .toList();
  String? tag;
  String? type;
  final List<String> text = [];
  for (final String word in words) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('tag:') || lower.startsWith('etiqueta:')) {
      tag = word.substring(word.indexOf(':') + 1).replaceAll('_', '-');
    } else if (lower.startsWith('type:') || lower.startsWith('tipo:')) {
      type = word.substring(word.indexOf(':') + 1).toLowerCase();
    } else if (lower.contains(':') || word.startsWith('-')) {
      continue;
    } else {
      text.add(word.replaceAll('_', ' '));
    }
  }
  // §1000: page > 1 is served by the next-page link
  // cached from the previous listing, never by an
  // invented `/page/N/` suffix; this is page one.
  // §1035: live routes — a tag lists at
  // `/tag/<slug>` (the old `/filter/<slug>/` is
  // 404), a work type at `biblioteca?type=<type>`
  // (nav links doujinshi/hentai).
  if (type != null && text.isEmpty && tag == null) {
    return '$tmoHentaiBaseUrl/biblioteca?type=$type';
  }
  if (tag != null && text.isEmpty) {
    return '$tmoHentaiBaseUrl/tag/$tag';
  }
  if (text.isEmpty && tag == null) {
    return '$tmoHentaiBaseUrl/';
  }
  final String slug = [
    ...text,
    ?tag,
  ].join('-').toLowerCase().replaceAll(RegExp(r'[^a-z0-9-]+'), '-');
  return '$tmoHentaiBaseUrl/tag/$slug';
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

/// §1033: detail metadata by slug, cached for the
/// run, and slugs proven prohibited — a listing
/// card with no tags of its own is enriched from
/// its detail panel before it paints, so the hard
/// block sees the real TAGS chips in the list too.
final Map<String, Post> _detailMetaBySlug = {};
final Set<String> _prohibitedSlugs = {};

Future<({List<Post> posts, int enriched, int blocked, int unknown, int ms})>
_enrichTaglessCards(
  Dio dio,
  List<Post> posts, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final Stopwatch watch = Stopwatch()..start();
  final List<Post?> result = List<Post?>.of(posts);
  int enriched = 0;
  int blocked = 0;
  int unknown = 0;

  // Merge one card with its detail metadata; a
  // prohibited merge drops the card (§1033).
  void merge(int i, String slug, Post meta) {
    final Post card = posts[i];
    final String title = card.description.split('\n').first;
    final String synopsis = meta.description
        .split('\n')
        .skip(1)
        .join('\n')
        .trim();
    final Post merged = _comicPost(
      slug: slug,
      title: title,
      cover: card.preview ?? meta.preview,
      tags: _generalTags(meta),
      artist: _artistTag(meta),
      uploader: meta.uploaderName,
      description: synopsis,
    ).copyWith(isFavorited: card.isFavorited);
    if (_prohibited(merged)) {
      _prohibitedSlugs.add(slug);
      result[i] = null;
      blocked++;
    } else {
      result[i] = merged;
      enriched++;
    }
  }

  // §1052: cached metadata and proven-prohibited
  // slugs resolve synchronously, before any
  // request; only the rest queue for the network.
  final List<int> queue = [];
  for (int i = 0; i < posts.length; i++) {
    if (posts[i].allTags.isNotEmpty) continue;
    final String? slug = tmoHentaiSlugForId(posts[i].id);
    if (slug == null) {
      unknown++;
    } else if (_prohibitedSlugs.contains(slug)) {
      result[i] = null;
      blocked++;
    } else if (_detailMetaBySlug[slug] case final Post meta) {
      merge(i, slug, meta);
    } else {
      queue.add(i);
    }
  }

  // §1052: continuous worker pool, no batch
  // barrier — a slow detail never gates the next
  // cards (batches of four sat on placeholders,
  // Okami 2026-12-25 21:54 CST). Eight in flight,
  // the Itaku §658 precedent. Every card still
  // resolves before the page paints, so a
  // shota/loli work never shows (§1033).
  int cursor = 0;
  Future<void> worker() async {
    while (cursor < queue.length) {
      final int i = queue[cursor++];
      final String slug = tmoHentaiSlugForId(posts[i].id)!;
      try {
        final String html = await _fetchHtml(
          dio,
          '$tmoHentaiBaseUrl/$slug',
          cancelToken: cancelToken,
          sessionHeaders: sessionHeaders,
        );
        final Post meta = parseTmoHentaiDetail(html, slug, metaOnly: true).post;
        _detailMetaBySlug[slug] = meta;
        merge(i, slug, meta);
      } on Object {
        // Wall/network on enrichment: keep the
        // card as before (detail still blocks on
        // open); the log names the unknown count.
        unknown++;
      }
    }
  }

  final int workers = queue.length < 8 ? queue.length : 8;
  await Future.wait([for (int w = 0; w < workers; w++) worker()]);
  watch.stop();
  return (
    posts: [for (final Post? p in result) ?p],
    enriched: enriched,
    blocked: blocked,
    unknown: unknown,
    ms: watch.elapsedMilliseconds,
  );
}

Future<List<Post>> tmoHentaiSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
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
  final String html = await _fetchHtml(
    dio,
    url,
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final List<Post> listed = parseTmoHentaiList(html);
  final String? next = parseTmoHentaiNextPageUrl(html, url);
  if (next != null) {
    _nextPageByKey['$tags|${page + 1}'] = next;
  } else {
    _nextPageByKey.remove('$tags|${page + 1}');
  }
  final bool accountFavorites = tmoHentaiIsFavoritesUrl(url);
  final enriched = await _enrichTaglessCards(
    dio,
    accountFavorites
        ? [for (final Post p in listed) p.copyWith(isFavorited: true)]
        : listed,
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final List<Post> posts = enriched.posts;
  _logger.info(
    'TmoHentai leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length} '
    'next=${next == null ? 'none' : 'present'} '
    'tagged=${posts.where((p) => p.allTags.isNotEmpty).length} '
    'enriched=${enriched.enriched} blocked=${enriched.blocked} '
    'unknown=${enriched.unknown} enrichMs=${enriched.ms} '
    'favorites=$accountFavorites',
  );
  return posts;
}

/// §1061: full detail+pages by slug, so opening a
/// pool after the detail (or reopening it) does not
/// re-fetch detail + reader in series. Never holds
/// a prohibited work.
final Map<String, ({Post post, List<Post> pages})> _detailCacheBySlug = {};

Future<({Post post, List<Post> pages})> tmoHentaiDetail(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
  bool preferCache = false,
  Map<String, String>? sessionHeaders,
}) async {
  final Stopwatch watch = Stopwatch()..start();
  if (_prohibitedSlugs.contains(slug)) {
    _logger.info('TmoHentai leg outcome=blocked-detail cached=prohibited');
    throw UnsupportedError(prohibitedContentMessage);
  }
  final ({Post post, List<Post> pages})? cached = _detailCacheBySlug[slug];
  if (preferCache && cached != null && cached.pages.isNotEmpty) {
    _logger.info(
      'TmoHentai leg outcome=pool-cache pages=${cached.pages.length}',
    );
    return cached;
  }
  try {
    return await _tmoHentaiDetailFresh(
      dio,
      slug,
      cancelToken: cancelToken,
      watch: watch,
      sessionHeaders: sessionHeaders,
    );
  } on Object {
    // §1061: a wall/timeout on refetch never fails
    // a pool whose pages already loaded once.
    if (cached != null && cached.pages.isNotEmpty) {
      _logger.info(
        'TmoHentai leg outcome=pool-cache-fallback '
        'pages=${cached.pages.length}',
      );
      return cached;
    }
    rethrow;
  }
}

Future<({Post post, List<Post> pages})> _tmoHentaiDetailFresh(
  Dio dio,
  String slug, {
  CancelToken? cancelToken,
  required Stopwatch watch,
  Map<String, String>? sessionHeaders,
}) async {
  final String html = await _fetchHtml(
    dio,
    '$tmoHentaiBaseUrl/$slug',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final detail = parseTmoHentaiDetail(html, slug);
  _detailMetaBySlug[slug] = detail.post;
  if (_prohibited(detail.post)) {
    _prohibitedSlugs.add(slug);
    _detailCacheBySlug.remove(slug);
    _logger.info(
      'TmoHentai leg outcome=blocked-detail '
      'tags=${detail.post.allTags.length}',
    );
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
        sessionHeaders: sessionHeaders,
      );
      final List<Post> readerPages = parseTmoHentaiReaderPages(
        readerHtml,
        slug: slug,
        title: detail.post.description.split('\n').first,
        tags: _generalTags(detail.post),
        artist: _artistTag(detail.post),
        uploader: detail.post.uploaderName,
      );
      if (readerPages.isNotEmpty) {
        pages = readerPages;
        reader = 'present';
      } else {
        reader = 'empty';
      }
    } on Object {
      // §1061: wall, timeout or any reader error
      // falls back to the inline pages — it never
      // fails the whole pool (Okami 2026-12-25
      // 22:57 CST «Failed to load pool»).
      reader = 'error-inline';
    }
  }
  final Post post = pages == detail.pages
      ? detail.post
      : _comicPost(
          slug: slug,
          title: detail.post.description.split('\n').first,
          cover: detail.post.preview,
          tags: _generalTags(detail.post),
          artist: _artistTag(detail.post),
          uploader: detail.post.uploaderName,
          description: detail.post.description
              .split('\n')
              .skip(1)
              .join('\n')
              .trim(),
          children: [for (final Post p in pages) p.id],
        );
  final ({Post post, List<Post> pages}) result = (post: post, pages: pages);
  if (pages.isNotEmpty) _detailCacheBySlug[slug] = result;
  watch.stop();
  _logger.info(
    'TmoHentai leg outcome=detail pages=${pages.length} '
    'uploads=${detail.uploads.length} reader=$reader '
    'tags=${post.allTags.length} '
    'artist=${_artistTag(post) == null ? 'none' : 'present'} '
    'detailMs=${watch.elapsedMilliseconds}',
  );
  return result;
}

/// §1035 (Okami 2026-12-25 20:22 CST Android
/// Categories showing the ToonKotsu/MangaDex notice:
/// «Aparecen asi las categorias de tmohentai»): the
/// site's own taxonomy, verified live — a `/tags`
/// index of `tags-hub-pill` anchors
/// (`/tag/<slug>`, `data-tag-name`, label + count)
/// and work types at `biblioteca?type=<type>`.
/// Prohibited tags (loli/shota and every minor
/// signal) are never listed, so they are never
/// navigable from Categories; no unlock.
typedef TmoHentaiCategory = ({String name, String group, String query});

const List<TmoHentaiCategory> tmoHentaiTypeCategories = [
  (name: 'Doujinshi', group: 'Types', query: 'type:doujinshi'),
  (name: 'Hentai', group: 'Types', query: 'type:hentai'),
  (name: 'Manga', group: 'Types', query: 'type:manga'),
];

/// Tag pills from the `/tags` index, most works
/// first. A pill naming a prohibited tag drops
/// here, before it can paint or open.
List<TmoHentaiCategory> parseTmoHentaiTagCategories(String html) {
  final Document doc = parse(html);
  final Map<String, ({String name, int count})> bySlug = {};
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final String href = a.attributes['href'] ?? '';
    final Uri? uri = Uri.tryParse(
      Uri.parse(tmoHentaiBaseUrl).resolve(href).toString(),
    );
    if (uri == null || !isTmoHentaiHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((s) => s.isNotEmpty)
        .toList();
    if (seg.length != 2 || seg.first != 'tag') continue;
    final String slug = seg[1].toLowerCase();
    if (!_isComicSlug(slug)) continue;
    String name = (a.attributes['data-tag-name'] ?? '').trim();
    if (name.isEmpty) {
      name = a.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      name = name.replaceAll(RegExp(r'\s*[\d.,]+$'), '').trim();
    }
    if (name.isEmpty) name = slug.replaceAll('-', ' ');
    // Hard block: loli/shota/lolicon/shotacon and
    // every minor signal never list (§1006/§1033).
    if (isProhibitedTag(name) || isProhibitedTag(slug.replaceAll('-', ' '))) {
      continue;
    }
    final RegExpMatch? countMatch = RegExp(
      r'([\d.,]+)\s*$',
    ).firstMatch(a.text.trim().replaceAll(RegExp(r'\s+'), ' '));
    final int count =
        int.tryParse(
          (countMatch?.group(1) ?? '').replaceAll(RegExp(r'[.,]'), ''),
        ) ??
        0;
    final String label = name[0].toUpperCase() + name.substring(1);
    final ({String name, int count})? known = bySlug[slug];
    if (known == null || count > known.count) {
      bySlug[slug] = (name: label, count: count);
    }
  }
  final List<MapEntry<String, ({String name, int count})>> entries =
      bySlug.entries.toList()..sort((a, b) {
        final int byCount = b.value.count.compareTo(a.value.count);
        return byCount != 0
            ? byCount
            : a.value.name.toLowerCase().compareTo(b.value.name.toLowerCase());
      });
  return [
    for (final MapEntry<String, ({String name, int count})> entry in entries)
      (name: entry.value.name, group: 'Tags', query: 'tag:${entry.key}'),
  ];
}

/// Categories for the Manga Categories page: site
/// types plus the live `/tags` index. A wall on the
/// index still answers the types, never the
/// other-source notice.
Future<List<TmoHentaiCategory>> tmoHentaiCategories(
  Dio dio, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  try {
    final String html = await _fetchHtml(
      dio,
      '$tmoHentaiBaseUrl/tags',
      cancelToken: cancelToken,
      sessionHeaders: sessionHeaders,
    );
    final List<TmoHentaiCategory> tags = parseTmoHentaiTagCategories(html);
    _logger.info('TmoHentai leg outcome=categories tags=${tags.length}');
    return [...tmoHentaiTypeCategories, ...tags];
  } on Object catch (_) {
    _logger.info('TmoHentai leg outcome=categories-wall tags=0');
    return tmoHentaiTypeCategories;
  }
}

/// §1062: the detail's own Favorito/Pendiente
/// status toggle as the page serves it to a
/// signed-in session. Null when absent (guest
/// markup carries only its CSS/JS, verified live).
({String url, String csrf, String favoriteStatus, String? activeStatus})?
parseTmoHentaiStatusToggle(String html) {
  final Document doc = parse(html);
  final Element? group = doc.querySelector('#status-btn-group');
  final String? url = group?.attributes['data-url']?.trim();
  if (group == null || url == null || url.isEmpty) return null;
  final Uri? uri = Uri.tryParse(
    Uri.parse(tmoHentaiBaseUrl).resolve(url).toString(),
  );
  if (uri == null || !isTmoHentaiHost(uri.host)) return null;
  String? favoriteStatus;
  String? activeStatus;
  for (final Element btn in group.querySelectorAll('.status-btn')) {
    final String? status = btn.attributes['data-status']?.trim();
    if (status == null || status.isEmpty) continue;
    if (btn.classes.contains('active')) activeStatus = status;
    final String label = _fold(btn.text);
    if (label.contains('favorit') ||
        _fold(status).contains('fav') ||
        btn.querySelector('.fa-heart, .glyphicon-heart') != null) {
      favoriteStatus = status;
    }
  }
  if (favoriteStatus == null) return null;
  final String csrf =
      doc
          .querySelector('meta[name="csrf-token"]')
          ?.attributes['content']
          ?.trim() ??
      '';
  return (
    url: uri.toString(),
    csrf: csrf,
    favoriteStatus: favoriteStatus,
    activeStatus: activeStatus,
  );
}

/// §1087 hidden-session heart script: the detail's
/// own Favorito/Pendiente toggle driven inside the
/// page, so the browser's live cookies carry it and
/// the CSRF token never reaches Dart. Answers an
/// envelope {outcome, status, active} through post():
/// no-toggle (guest markup), already (desired state
/// set, nothing posted) or posted.
String tmoHentaiFavoriteHiddenScript({required bool favorite}) =>
    '''
    let outcome = 'no-toggle';
    let status = 0;
    let active = null;
    let favoriteStatus = null;
    try {
      const group = document.querySelector('#status-btn-group');
      const url = group?.dataset?.url || '';
      let activeStatus = null;
      if (group) {
        for (const btn of group.querySelectorAll('.status-btn')) {
          const value = btn.dataset?.status || '';
          if (!value) continue;
          if (btn.classList.contains('active')) activeStatus = value;
          const label = (btn.textContent || '').toLowerCase();
          if (label.includes('favorit') ||
              value.toLowerCase().includes('fav') ||
              btn.querySelector('.fa-heart, .glyphicon-heart')) {
            favoriteStatus = value;
          }
        }
      }
      if (url && favoriteStatus) {
        const isFavorite = activeStatus === favoriteStatus;
        if (isFavorite === ${favorite ? 'true' : 'false'}) {
          outcome = 'already';
          status = 200;
          active = activeStatus;
        } else {
          const csrf = document
            .querySelector('meta[name="csrf-token"]')?.content || '';
          const headers = {
            'accept': 'application/json',
            'content-type': 'application/x-www-form-urlencoded',
            'x-requested-with': 'XMLHttpRequest',
          };
          if (csrf) headers['x-csrf-token'] = csrf;
          const res = await fetch(new URL(url, location.href).href, {
            method: 'POST',
            credentials: 'include',
            headers: headers,
            body: new URLSearchParams({
              '_token': csrf,
              'status': favoriteStatus,
            }).toString(),
          });
          status = res.status;
          outcome = 'posted';
          try {
            const parsed = JSON.parse(await res.text());
            active = parsed?.active ?? null;
          } catch (e) { active = '__unparsed'; }
        }
      }
    } catch (e) {
      outcome = 'error';
      status = 0;
    }
    post(JSON.stringify(
      { outcome: outcome, status: status, active: active,
        favoriteStatus: favoriteStatus }));
    ''';

/// §1062 heart = the account's Favorito status,
/// toggled through the detail's own control and
/// confirmed by its `{active}` answer. Setting an
/// already-set state is success without a second
/// toggle; removing never touches Pendiente.
/// §1087 (Okami 2026-12-26 18:09 CST: «Y da error
/// al dar like, al igual que tmohentai»): §1062 only
/// had the Dio leg with the saved cookie — the same
/// walled/rotated saved session that killed nhentai
/// pools/favourites/heart (§1060/§1063/§1064) left
/// the detail guest (no toggle) or the POST
/// rejected, with raw Dio errors surfacing as a bare
/// Failed. The hidden live-session leg now runs
/// first (nhentai §1064 shape, wait-for-load §1073);
/// the Dio leg stays as fallback and re-reads the
/// toggle state before posting, so a hidden POST
/// whose answer was lost cannot double-toggle.
Future<void> tmoHentaiSetFavorite(
  Dio dio,
  String slug, {
  required bool favorite,
  required bool hasSession,
  String? cookie,
}) async {
  if (!hasSession) {
    throw const TmoHentaiException(
      'Inicia sesión en TMOHentai (Editar cuenta, '
      'sesión web y palomita) para guardar favoritos '
      'en tu cuenta. Sin sesión usa Bookmarks.',
    );
  }
  final Post? known = tmoHentaiKnownPost(tmoHentaiId('comic:$slug'));
  if (_prohibitedSlugs.contains(slug) ||
      (known != null && _prohibited(known))) {
    throw const TmoHentaiException('Esa obra está bloqueada en la app.');
  }
  final String detailUrl = '$tmoHentaiBaseUrl/$slug';
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner != null) {
    final attempts = tmoHentaiSeedAttempts({'cookie': ?cookie});
    for (int attempt = 0; attempt < attempts.length; attempt++) {
      try {
        final String envelope = await runner(
          pageUrl: detailUrl,
          script: tmoHentaiFavoriteHiddenScript(favorite: favorite),
          waitForLoad: true,
          seedCookies: attempts[attempt],
        ).timeout(tmoHentaiLikeRunnerTimeout);
        Object? decoded;
        try {
          decoded = jsonDecode(envelope);
        } on Object {
          decoded = null;
        }
        if (decoded is Map) {
          final String outcome = decoded['outcome']?.toString() ?? 'error';
          final int status = int.tryParse('${decoded['status']}') ?? 0;
          final String? active = decoded['active']?.toString();
          final String? favoriteStatus = decoded['favoriteStatus']?.toString();
          if (outcome == 'already') {
            _logger.info(
              'TmoHentaiLike leg=hidden outcome=already '
              'attempt=$attempt seeded=${attempts[attempt].length}',
            );
            return;
          }
          if (outcome == 'posted') {
            final bool confirmed =
                status >= 200 &&
                status < 300 &&
                (favorite
                    ? favoriteStatus != null && active == favoriteStatus
                    : active != favoriteStatus);
            _logger.info(
              'TmoHentaiLike leg=hidden '
              'outcome=${confirmed ? 'ok' : 'unconfirmed'} status=$status '
              'attempt=$attempt seeded=${attempts[attempt].length}',
            );
            if (confirmed) return;
            if (status != 401 && status != 403 && status != 419) {
              // Answered but not confirmed: never toggle
              // again on a guess.
              throw const TmoHentaiException(
                'TMOHentai no confirmó el favorito. '
                'Reconecta la sesión web y reintenta.',
              );
            }
            // Rejected (session/CSRF): state unchanged,
            // §1299 full-jar attempt / Dio leg may hold.
            continue;
          } else {
            _logger.info(
              'TmoHentaiLike leg=hidden outcome=$outcome status=$status '
              'attempt=$attempt seeded=${attempts[attempt].length}',
            );
            continue;
          }
        } else {
          _logger.info(
            'TmoHentaiLike leg=hidden outcome=error status=0 '
            'attempt=$attempt seeded=${attempts[attempt].length}',
          );
          continue;
        }
      } on TmoHentaiException {
        rethrow;
      } on Object {
        _logger.info(
          'TmoHentaiLike leg=hidden outcome=error status=0 '
          'attempt=$attempt seeded=${attempts[attempt].length}',
        );
        continue;
      }
    }
  }
  final Map<String, String> headers = {
    if (cookie != null && cookie.trim().isNotEmpty) 'cookie': cookie,
  };
  final Response<dynamic> page;
  try {
    page = await dio.get<dynamic>(
      detailUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: headers,
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
      ),
    );
  } on DioException catch (e) {
    _logger.info(
      'TmoHentaiLike leg outcome=error status=${e.response?.statusCode}',
    );
    throw const TmoHentaiException(
      'TMOHentai no dejó leer la obra con tu sesión. '
      'Reconecta la sesión web (Editar cuenta, '
      'palomita) y reintenta. Mientras, Bookmarks '
      'guarda.',
    );
  }
  final toggle = parseTmoHentaiStatusToggle(page.data?.toString() ?? '');
  if (toggle == null) {
    _logger.info('TmoHentaiLike leg outcome=no-toggle');
    throw const TmoHentaiException(
      'TMOHentai no mostró el botón Favorito con tu '
      'sesión. Reconecta la sesión web (Editar '
      'cuenta, palomita) y reintenta; si sigue, '
      'hace falta un HAR sanitizado dando Favorito '
      'en el sitio. Mientras, Bookmarks guarda.',
    );
  }
  final bool isFavorite = toggle.activeStatus == toggle.favoriteStatus;
  if (isFavorite == favorite) {
    _logger.info('TmoHentaiLike leg outcome=already');
    return;
  }
  final Response<dynamic> response;
  try {
    response = await dio.post<dynamic>(
      toggle.url,
      data: {'_token': toggle.csrf, 'status': toggle.favoriteStatus},
      options: Options(
        responseType: ResponseType.plain,
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          ...headers,
          'x-requested-with': 'XMLHttpRequest',
          'referer': detailUrl,
          if (toggle.csrf.isNotEmpty) 'x-csrf-token': toggle.csrf,
        },
      ),
    );
  } on DioException catch (e) {
    _logger.info(
      'TmoHentaiLike leg outcome=error status=${e.response?.statusCode}',
    );
    throw const TmoHentaiException(
      'TMOHentai rechazó el favorito con tu sesión '
      'guardada. Reconecta la sesión web (Editar '
      'cuenta, palomita) y reintenta. Mientras, '
      'Bookmarks guarda.',
    );
  }
  Object? decoded = response.data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      decoded = null;
    }
  }
  final String? active = decoded is Map ? decoded['active']?.toString() : null;
  final bool confirmed = favorite
      ? active == toggle.favoriteStatus
      : active != toggle.favoriteStatus;
  _logger.info(
    'TmoHentaiLike leg outcome=${confirmed ? 'ok' : 'unconfirmed'} '
    'status=${response.statusCode}',
  );
  if (!confirmed) {
    throw const TmoHentaiException(
      'TMOHentai no confirmó el favorito. '
      'Reconecta la sesión web y reintenta.',
    );
  }
}
