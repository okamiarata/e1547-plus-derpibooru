/// nhentai (§994, Okami 2026-12-24 19:28 CST: «Y
/// tambien hay que meter nhentai y comix»). Adult
/// doujinshi/manga archive, Manga/Series only. Guest
/// reads over the site's own API v2 (verified live
/// 2026-12-24: `/api/v2/galleries` recent,
/// `/api/v2/search` with booru-like query and sort,
/// `/api/v2/galleries/<id>` detail with pages,
/// `/api/v2/galleries/random`), optional website
/// session for the account, no API key offered.
/// §1014 (HAR 2026-12-25): account favourites read
/// (`GET /api/v2/favorites`), heart writes
/// (`POST|DELETE /api/v2/galleries/<id>/favorite`,
/// confirmed by `favorited`), detail `is_favorited`
/// and value autocomplete (`POST /api/v2/tags/search`)
/// are proven; no local like (Bookmarks guest).
/// NSFW always. Hard prohibited block in every
/// surface: search always excludes the minor tags
/// server-side and list/detail filter them again by
/// tag id/name, never a navigable category.
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

final _logger = Logger('Nhentai');

const String nhentaiBaseUrl = 'https://nhentai.net';

/// §1263 amendment (Okami 2026-12-30 19:50 CST:
/// «Esa era la pagina de favoritos»
/// https://nhentai.net/user/favorites): the account
/// favourites page the site serves is /user/favorites,
/// not /favorites/. Dio Referer and the hidden leg's
/// standing page both use this exact path; the HAR
/// API route /api/v2/favorites is unchanged.
const String nhentaiFavoritesPagePath = '/user/favorites';

/// §1312 (Okami 2026-12-31 15:02 CST PC build
/// §1300–§1309 log): Favorites hidden caller bound
/// was 15 s, shorter than the desktop runner's own
/// 30 s run-script bound (log ms=30119) — attempt 0
/// was abandoned in the serial hidden queue at
/// exactly 15 s and attempt 1 queued behind it,
/// dying without running (§1306 class, unswept
/// here; detail/like 25 s twins). Caller bounds
/// cover readiness + script.
const Duration nhentaiHiddenRunnerTimeout = Duration(seconds: 75);

/// §1405 (Okami 2027-01-01 15:34 CST Android build
/// §1376–§1394: Home ok con bloqueo, like/Favorites
/// Dio 401 token=unknown-1-len43, sin línea oculta
/// en el extracto): the runner calls never named a
/// budget to the executor, so the mobile executor's
/// hardcoded 40 s total (navigation + seed + load +
/// 8 s rotation poll §1388 + retries) killed the
/// hidden leg unnamed — class §1400 Tumblr, unswept
/// here. Name 60 s to the executor; caller waits 75.
const Duration nhentaiHiddenExecutorTimeout = Duration(seconds: 60);
const String _thumbBase = 'https://t.nhentai.net';
const String _pageBase = 'https://i.nhentai.net';

/// Tag ids verified live 2026-12-24 via
/// `/api/v2/tags/tag/<slug>`: lolicon, shotacon,
/// toddlercon. List rows carry only tag ids, so the
/// hard block filters on these before any card paints.
const Set<int> nhentaiProhibitedTagIds = {19440, 32341, 159421};

const List<String> _exclusions = ['-lolicon', '-shotacon', '-toddlercon'];

/// §1013 (Okami 2026-12-25 14:11 CST, captura: «Estas
/// son las funciones de busqueda de nhentai»): the
/// site's own search functions, verbatim. [insert] is
/// what picking the suggestion writes; the value is
/// typed after it. No value autocomplete route is
/// verified, so none is invented (§962).
const List<({String name, String template, String insert})>
nhentaiSearchFunctions = [
  (name: 'tag', template: 'tag:...', insert: 'tag:'),
  (name: 'artist', template: 'artist:...', insert: 'artist:'),
  (name: 'parody', template: 'parody:...', insert: 'parody:'),
  (name: 'character', template: 'character:...', insert: 'character:'),
  (name: 'group', template: 'group:...', insert: 'group:'),
  (name: 'language', template: 'language:...', insert: 'language:'),
  (name: 'category', template: 'category:...', insert: 'category:'),
  (name: 'pages', template: 'pages:N', insert: 'pages:'),
  (name: 'favorites', template: 'favorites:N', insert: 'favorites:'),
  (name: 'uploaded', template: 'uploaded:Nd', insert: 'uploaded:'),
  (name: 'title', template: 'title:"..."', insert: 'title:"'),
  (name: 'jtitle', template: 'jtitle:"..."', insert: 'jtitle:"'),
];

/// Function suggestions for a term being typed (no
/// modifier prefix, no value yet): matching inserts,
/// in the site's order. A term already carrying a
/// value (`tag:fur`) suggests nothing.
List<String> nhentaiSearchFunctionMatches(String typed) {
  final String value = typed.trim().toLowerCase();
  if (value.isEmpty || value.contains(':')) return const [];
  return [
    for (final function in nhentaiSearchFunctions)
      if (function.name.startsWith(value)) function.insert,
  ];
}

const Set<String> _nhentaiFieldNames = {
  'tag',
  'artist',
  'parody',
  'character',
  'group',
  'language',
  'category',
  'title',
  'jtitle',
};

/// Minor signals that make a positive nhentai query
/// answer empty, never the category (§998/§1006
/// loli/shota included). Negated exclusions stay.
const Set<String> _nhentaiBlockedTerms = {
  'loli',
  'lolicon',
  'shota',
  'shotacon',
  'toddlercon',
  'kodomo',
};

/// Split a query into terms, keeping quoted phrases
/// (`title:"wolf tales"`, `tag:"full color"`) whole.
List<String> _nhentaiTerms(String tags) {
  final List<String> terms = [];
  final StringBuffer current = StringBuffer();
  bool quoted = false;
  for (final int rune in tags.runes) {
    final String char = String.fromCharCode(rune);
    if (char == '"') quoted = !quoted;
    if (!quoted && char.trim().isEmpty) {
      if (current.isNotEmpty) terms.add(current.toString());
      current.clear();
    } else {
      current.write(char);
    }
  }
  if (current.isNotEmpty) terms.add(current.toString());
  return terms;
}

/// One term in site syntax: field values take the
/// quoted form Okami showed applied in the search bar
/// (`tag:"furry"`, 2026-12-25 14:12 CST), underscores
/// becoming spaces inside the quotes
/// (`artist:mr_e` -> `artist:"mr e"`); already-quoted
/// and numeric terms (`pages:>20`, `uploaded:<7d`)
/// pass verbatim, plain underscores become spaces.
String _nhentaiTerm(String word) {
  final String sign = word.startsWith('-') ? '-' : '';
  final String body = sign.isEmpty ? word : word.substring(1);
  final int colon = body.indexOf(':');
  if (colon > 0) {
    final String field = body.substring(0, colon).toLowerCase();
    final String value = body.substring(colon + 1);
    if (_nhentaiFieldNames.contains(field) &&
        value.isNotEmpty &&
        !value.contains('"')) {
      return '$sign$field:"${value.replaceAll('_', ' ')}"';
    }
    return word;
  }
  return word.replaceAll('_', ' ');
}

bool _nhentaiQueryBlocked(List<String> terms) {
  for (final String term in terms) {
    if (term.startsWith('-')) continue;
    final Set<String> tokens = term
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((token) => token.isNotEmpty)
        .toSet();
    if (tokens.any(_nhentaiBlockedTerms.contains)) return true;
  }
  return false;
}

/// §1049 (Okami 2026-12-25 21:42 CST: «nhentai no
/// funciona al iniciar sesion», Search Failed): the
/// saved website-session cookie, any capitalization
/// (pattern Tumblr §1029). Guest reads worked; signed
/// reads rode Cronet, which regenerates the Cookie
/// header from its own store, so the saved session
/// never reached the API as saved.
String? nhentaiSessionCookie(Map<String, String>? headers) {
  // §1333 (Okami 2026-12-31 19:25 CST, PC build
  // §1310–§1321: «nhentai no guarda bien la sesión»,
  // home still Sign in/Register, heart failed):
  // first-match read — the §1329 duplicated-jar class
  // unswept here. A row carrying both `Cookie` (stale
  // guest jar) and `cookie` (just-saved signed jar)
  // read whichever came first, so the saved
  // access_token never reached Favorites/heart.
  // Merge every cookie-cased entry, later value wins
  // per name, healing the row on read.
  final String? merged = pixivFamilyStoredCookieHeader(headers);
  return merged == null || merged.trim().isEmpty ? null : merged;
}

Options? _nhentaiOptions(String? cookie, {bool guest = false}) => guest
    // §1086 (Okami 2026-12-26 18:08 CST: «nhentai no
    // quiere cargar información cuando quieres abrir
    // un manga»): the saved cookie also rides in the
    // Dio base headers, so the §1060 guest fallback
    // that only dropped the explicit header still
    // sent the walled session and detail failed the
    // same way. The marker makes the Dio interceptor
    // strip Cookie/Authorization for this leg only
    // (pattern §1016); the session stays saved for
    // favourites/heart, which never fall back.
    ? Options(extra: {danbooruGuestRetryExtra: true})
    : cookie == null
    ? null
    // §1210: first pair wins in every leg (§1164);
    // plain reads sent the raw jar with stale twins.
    : Options(headers: {'Cookie': nhentaiDedupeCookie(cookie)});

/// §1073 (Okami 2026-12-26 11:09 CST PC, «nhentai
/// sigue dando error al dar like»): write leg sends
/// site XHR shape; csrftoken already inside saved
/// cookie rides as header too (never logged).
/// §1098 (Okami 2026-12-27 02:11 CST, build
/// §1095-§1097: «Sigue dando error el like en
/// nhentai», Post #709449): with the §1096 id fixed
/// both legs still answered 401 (log 00:24 CST:
/// Dio 401, hidden 401) — unauthenticated, not
/// CSRF. The saved cookie can carry the same name
/// twice (host + domain variants from capture);
/// sending both lets the server read a stale
/// session/csrf pair. First occurrence wins, the
/// pair the capture listed first.
String nhentaiDedupeCookie(String cookie) {
  final Set<String> seen = {};
  final List<String> kept = [];
  for (final String part in cookie.split(';')) {
    final String item = part.trim();
    if (item.isEmpty) continue;
    final String name = item.split('=').first.trim().toLowerCase();
    if (!seen.add(name)) continue;
    kept.add(item);
  }
  // §1345: the access_token pair Dio sends is the
  // normalized JWT twin nhentaiAccessToken chose,
  // never a quoted/stale first twin.
  final String? access = nhentaiAccessToken(cookie);
  if (access != null) {
    final int i = kept.indexWhere(
      (item) => item.toLowerCase().startsWith('access_token='),
    );
    if (i >= 0) kept[i] = 'access_token=$access';
  }
  // §1388: refresh_token twin likewise last-wins —
  // the page refreshes from this cookie, a stale
  // first twin refreshes into another 401.
  String? refresh;
  for (final String part in cookie.split(';')) {
    final String item = part.trim();
    if (item.toLowerCase().startsWith('refresh_token=')) {
      final String value = item.substring('refresh_token='.length).trim();
      if (value.isNotEmpty) refresh = value;
    }
  }
  if (refresh != null) {
    final int i = kept.indexWhere(
      (item) => item.toLowerCase().startsWith('refresh_token='),
    );
    if (i >= 0) kept[i] = 'refresh_token=$refresh';
  }
  return kept.join('; ');
}

/// §1164: cookie names present in the saved jar,
/// for the like log — names only, never values, so
/// a 401 leg names whether session/csrf/clearance
/// even travelled.
String nhentaiCookieNames(String? cookie) {
  final Set<String> names = {};
  for (final String part in (cookie ?? '').split(';')) {
    final String name = part.split('=').first.trim().toLowerCase();
    if (name.isNotEmpty) names.add(name);
  }
  return names.join(',');
}

/// §1245 (Okami 2026-12-30 16:46 CST PC build
/// §1190–§1221: «nhentai no muestra favoritos»):
/// the Favorites Dio read rode plain options — no
/// Referer/XHR shape — so the wall answered 403
/// and the hidden leg (dead in that build by the
/// §1223 async-predicate root, already local) never
/// rescued it.
/// §1312 HAR amendment (Okami 2026-12-31 15:04 CST
/// `nhentai-favourites.har`, sanitized — Cookie/
/// Authorization stripped on export, names not
/// inspectable): the browser's own Favorites read
/// is `GET /api/v2/favorites?page=1` → 200 JSON
/// `{result, num_pages, per_page, total}`, sent
/// with `accept: */*`, root Referer, same-origin
/// cors, and NO Origin / X-Requested-With. The
/// Dio read now takes that exact shape instead of
/// the heart-write XHR shape §1245 borrowed;
/// Cookie + Bearer (§1308) still ride, since the
/// export cannot prove which auth the browser
/// sent. The hidden leg still stands on
/// /user/favorites (named by Okami §1263).
Options? nhentaiFavoritesOptions(String? cookie) {
  if (cookie == null) return null;
  final String deduped = nhentaiDedupeCookie(cookie);
  if (deduped.isEmpty) return null;
  final Map<String, String> headers = {
    'Cookie': deduped,
    'Accept': '*/*',
    'Referer': '$nhentaiBaseUrl/',
  };
  // §1411 HAR: no x-csrftoken header on account legs.
  final String? access = nhentaiBearerToken(deduped);
  if (access != null) headers['Authorization'] = 'Bearer $access';
  return Options(headers: headers);
}

/// §1308 (Okami 2026-12-31 13:46 CST PC build
/// §1286–§1299, capturas log: «nhentai sigue dando
/// error al dar like tambien»): saved jar is now
/// JWT-shaped — access_token/refresh_token/
/// age_verified/cf_clearance, no sessionid/csrftoken
/// names in the log — and Dio account legs sending
/// only Cookie answered 401 (like and
/// /api/v2/favorites), hidden leg dying run-script
/// timeout at the wall. The access_token cookie
/// value rides as Bearer too (§1098 storage shape,
/// now from the saved cookie; value never logged).
/// §1345: normalize a captured access_token —
/// surrounding quotes and percent-encoded separators
/// a jar may add are not part of the token; sending
/// them verbatim 401s and reads token=unknown.
String nhentaiNormalizeToken(String value) {
  String normalized = value.trim();
  if (normalized.length >= 2 &&
      normalized.startsWith('"') &&
      normalized.endsWith('"')) {
    normalized = normalized.substring(1, normalized.length - 1).trim();
  }
  if (normalized.contains('%')) {
    try {
      normalized = Uri.decodeComponent(normalized);
    } on Object {
      // Keep verbatim; shape log names it unknown.
    }
  }
  return normalized;
}

String? nhentaiAccessToken(String? cookie) {
  // §1345: dedupe first-wins could keep a stale
  // non-JWT twin over the fresh JWT later in the
  // jar. Prefer a JWT-shaped twin.
  // §1388 (Okami 2027-01-01 13:55 CST Android build
  // §1352–§1375: Home ok con bloqueo, like/Favorites
  // 401 token=unknown-1-len43, cookies
  // age_verified/refresh_token/access_token): with
  // no JWT twin, first-wins kept the OLDEST opaque
  // twin while every cookie merge in the app is
  // later-wins (§1329/§1333) — a rotated access_token
  // appended after a stale twin never travelled.
  // Last opaque twin wins, same as the merge.
  String? first;
  for (final String part in (cookie ?? '').split(';')) {
    final String item = part.trim();
    if (!item.startsWith('access_token=')) continue;
    final String value = nhentaiNormalizeToken(
      item.substring('access_token='.length),
    );
    if (value.isEmpty) continue;
    first = value;
    if (value.split('.').length == 3) return value;
  }
  return first;
}

/// §1352 (Okami 2027-01-01 02:29 CST Android build
/// §1344–§1351, log: Favorites Dio+hidden 401,
/// token=unknown-1 persistent, SessionDetect ready):
/// the saved access_token is a one-part opaque value,
/// not a JWT. The served HARs prove the browser's
/// own Favorites/like requests carry NO Authorization
/// header at all — cookie auth only — so §1308
/// riding every access_token as Bearer can poison a
/// cookie the site would accept: an invalid Bearer
/// is rejected before the cookie is judged. Bearer
/// now rides only a JWT-shaped twin; an opaque token
/// travels only as the cookie it was captured as,
/// exactly the HAR shape. No refresh route is proven
/// by the served HARs and none is invented; the
/// saved session is never deleted.
String? nhentaiBearerToken(String? cookie) {
  final String? access = nhentaiAccessToken(cookie);
  if (access == null || access.split('.').length != 3) return null;
  return access;
}

/// §1334 log amendment (Okami 2026-12-31 19:31 CST,
/// PC build §1310–§1321): like/Favorites 401 in every
/// leg (Dio Bearer, hidden credentials-include,
/// seeded=4) with access_token + refresh_token in the
/// jar, and still 401 right after SessionDetect ready
/// + SessionSave not-saved (the §1334 verdict, old
/// build). Token present yet rejected everywhere is
/// either an expired JWT (no refresh route is proven
/// by the served HARs, none is invented) or a fresh
/// token the API refuses — the log must name which,
/// never a value. JWT exp is read locally only.
String nhentaiTokenState(String? cookie, {DateTime? now}) {
  final String? access = nhentaiAccessToken(cookie);
  if (access == null) return 'absent';
  final List<String> parts = access.split('.');
  if (parts.length != 3) {
    // §1361 (Okami 2027-01-01 09:48 CST PC build
    // §1344–§1351: reconnected, SessionSave saved,
    // Favorites still 401 unknown-1, Home ok with
    // hard block): reconnect already done on the old
    // build, §1352/§1360 cookie-only still uncompiled
    // — same signature, not a new failure. Name the
    // opaque length (never value) so next log tells
    // truncated capture from a real opaque token.
    return 'unknown-${parts.length}-len${access.length}';
  }
  try {
    String payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    while (payload.length % 4 != 0) {
      payload += '=';
    }
    final Object? decoded = jsonDecode(utf8.decode(base64Decode(payload)));
    final Object? exp = decoded is Map ? decoded['exp'] : null;
    if (exp is! num) return 'unknown';
    final int nowSeconds =
        (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    return exp <= nowSeconds ? 'expired' : 'valid';
  } on Object {
    return 'unknown';
  }
}

/// §1312 like HAR amendment (Okami 2026-12-31
/// 15:05 CST `nhentai-like.har`, sanitized —
/// Cookie/Authorization stripped on export, names
/// not inspectable): the browser's own heart write
/// is `POST /api/v2/galleries/<id>/favorite` →
/// 200 `{favorited: true, num_favorites}`, empty
/// body, `accept: */*`, Origin + gallery Referer,
/// same-origin cors, and NO X-Requested-With /
/// x-csrftoken. Dio + hidden legs now take that
/// exact shape; Cookie + Bearer (§1308) still
/// ride, and x-csrftoken still rides only when
/// the saved jar carries csrftoken (older jars),
/// since the export cannot prove browser auth.
Options? nhentaiFavoriteOptions(
  String? cookie, {
  int? galleryId,
  String? refererPath,
}) {
  if (cookie == null) return null;
  cookie = nhentaiDedupeCookie(cookie);
  final Map<String, String> headers = {
    'Cookie': cookie,
    'Origin': nhentaiBaseUrl,
    'Accept': '*/*',
    // §1164: HAR write stands on the gallery page;
    // root Referer was not the site XHR shape.
    'Referer': refererPath != null
        ? '$nhentaiBaseUrl$refererPath'
        : galleryId == null
        ? '$nhentaiBaseUrl/'
        : '$nhentaiBaseUrl/g/$galleryId/',
  };
  // §1411 HAR: no x-csrftoken header on the heart write.
  // §1308/§1352: Bearer only from a JWT-shaped
  // access_token; opaque rides cookie-only (HAR).
  final String? access = nhentaiBearerToken(cookie);
  if (access != null) headers['Authorization'] = 'Bearer $access';
  return Options(headers: headers);
}

class NhentaiException implements Exception {
  const NhentaiException(this.message);
  final String message;
  @override
  String toString() => message;
}

final Map<int, Post> _knownPosts = {};

/// §1034 (Okami 2026-12-25 20:18 CST: «Algunos pools
/// dan error en nhentai, solo algunos»): detail read
/// once is cached by gallery id; opening its pool
/// reuses it instead of refetching into a transient
/// 429/5xx wall over content already on screen
/// (pattern HentaiDB §1032).
final Map<int, ({Post post, List<Post> pages})> _knownDetails = {};

({Post post, List<Post> pages})? nhentaiCachedDetail(int galleryId) =>
    _knownDetails[galleryId];

/// Numeric fields arrive as numbers on most galleries
/// and as strings on some; a hard `as num` cast killed
/// exactly those pools (§1034).
int? nhentaiInt(Object? value) => switch (value) {
  final num n => n.toInt(),
  final String text => int.tryParse(text.trim()),
  _ => null,
};

void registerNhentaiPost(Post post) {
  // §1086: a re-parsed list card (no tags) must never
  // overwrite the detail already known for that id.
  final Post? existing = _knownPosts[post.id];
  if (existing != null &&
      isNhentaiPartialPost(post) &&
      !isNhentaiPartialPost(existing)) {
    return;
  }
  _knownPosts[post.id] = post;
}

Post? nhentaiKnownPost(int id) => _knownPosts[id];

/// §1050 (Okami 2026-12-25 21:48 CST: «No aparecen
/// los tags en nhentai», detalle sin tags ni artista
/// vs sitio Parodies/Characters/Tags/Artists): list
/// rows carry no tags (only tag ids), so a list card
/// is a partial — opening it must fetch the detail,
/// never serve the seeded card from cache as the
/// full post (pattern Pixiv/EH §672). Detail and
/// page posts carry the tag map.
bool isNhentaiPartialPost(Post post) =>
    // §1090 (Okami 2026-12-26 20:34 CST Android:
    // «Nhentai sigue sin cargar al abrir un manga»,
    // skeleton eterno tras §1086): a detail that
    // loaded with pages but no tags (or no pages and
    // no tags) is still a loaded detail, not the
    // list card. Tags alone marked it partial
    // forever, so the loading page never left the
    // skeleton even though the detail query had
    // finished. The list card has neither tags,
    // children nor a known detail.
    post.allTags.isEmpty &&
    post.relationships.children.isEmpty &&
    !identical(_knownDetails[post.id]?.post, post);

/// §1050: detail tag tap searches the site's own
/// field (§1013), never the plain word: artist,
/// parody (copyright bucket), character, group
/// (contributor bucket), language and category
/// (general bucket, known names), else tag:.
String nhentaiTagSearchTag(String category, String tag) {
  const Set<String> languages = {
    'english',
    'japanese',
    'chinese',
    'translated',
    'rewrite',
    'speechless',
    'text_cleaned',
  };
  const Set<String> categories = {
    'doujinshi',
    'manga',
    'artist_cg',
    'game_cg',
    'western',
    'non-h',
    'image_set',
    'misc',
  };
  return switch (category) {
    'artist' => 'artist:$tag',
    'contributor' => 'group:$tag',
    'copyright' => 'parody:$tag',
    'character' => 'character:$tag',
    _ when languages.contains(tag) => 'language:$tag',
    _ when categories.contains(tag) => 'category:$tag',
    _ => 'tag:$tag',
  };
}

/// Page child id: gallery id scaled past any page
/// count, so detail/pool resolution stays exact.
int nhentaiPageId(int galleryId, int page) => galleryId * 10000 + page;

/// §1096 (Okami 2026-12-27 00:24 CST PC: «Y nhentai
/// sigue dando error al dar like», Post #709426):
/// gallery ids themselves passed 10000 long ago, so
/// dividing any id over 10000 turned gallery 709426
/// into gallery 70 — the heart POSTed
/// /galleries/70/favorite and the detail leg read
/// the wrong gallery. A page id is only a page id
/// when the registry knows it as a child (parentId
/// set); a known gallery resolves to itself. An
/// unknown id only decodes when it is past any real
/// gallery id range (page ids scale by 10000).
int? nhentaiGalleryIdForPage(int id) {
  final Post? known = _knownPosts[id];
  if (known != null) return known.relationships.parentId;
  if (id > 9999999 && id % 10000 != 0) return id ~/ 10000;
  return null;
}

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

String? _mediaUrl(String base, Object? path) {
  final String value = path?.toString().trim() ?? '';
  if (value.isEmpty) return null;
  if (value.startsWith('http')) return value;
  return '$base/${value.replaceFirst(RegExp(r'^/+'), '')}';
}

bool _prohibited(Post post) =>
    postIsProhibited(host: nhentaiBaseUrl, post: post);

Post _galleryPost(Map<String, dynamic> row) {
  final int id = nhentaiInt(row['id']) ?? 0;
  final String title =
      (row['english_title'] ?? row['japanese_title'] ?? 'nhentai #$id')
          .toString();
  final String? thumb = _mediaUrl(_thumbBase, row['thumbnail']);
  final Post post = Post(
    id: id,
    file: thumb,
    sample: thumb,
    preview: thumb,
    width: nhentaiInt(row['thumbnail_width']) ?? 0,
    height: nhentaiInt(row['thumbnail_height']) ?? 0,
    ext: 'webp',
    size: 0,
    variants: null,
    tags: const {},
    uploaderId: 0,
    uploaderName: null,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: nhentaiInt(row['num_favorites']) ?? 0,
    isFavorited: false,
    commentCount: 0,
    description: title,
    sources: ['$nhentaiBaseUrl/g/$id/'],
    pools: [id],
    relationships: const Relationships(
      parentId: null,
      hasChildren: true,
      hasActiveChildren: true,
      children: [],
    ),
  );
  registerNhentaiPost(post);
  return post;
}

/// List rows (recent/search/popular): prohibited tag
/// ids and prohibited titles never paint a card.
List<Post> parseNhentaiList(Object? data) {
  final List<dynamic> rows = switch (data) {
    final Map<String, dynamic> map => (map['result'] as List?) ?? const [],
    final List<dynamic> list => list,
    _ => const [],
  };
  final List<Post> posts = [];
  for (final dynamic row in rows) {
    if (row is! Map) continue;
    final Map<String, dynamic> map = Map<String, dynamic>.from(row);
    final List<dynamic> tagIds = (map['tag_ids'] as List?) ?? const [];
    if (tagIds.any((id) => nhentaiProhibitedTagIds.contains(nhentaiInt(id)))) {
      continue;
    }
    if (nhentaiInt(map['id']) == null) continue;
    final Post post = _galleryPost(map);
    if (_prohibited(post)) continue;
    posts.add(post);
  }
  return posts;
}

/// Detail: tags by type, artist/group/parody, cover
/// and reader pages in order.
({Post post, List<Post> pages}) parseNhentaiDetail(Map<String, dynamic> data) {
  final int id = nhentaiInt(data['id']) ?? 0;
  final Map<String, dynamic> titleMap = data['title'] is Map
      ? Map<String, dynamic>.from(data['title'] as Map)
      : const {};
  final String title =
      (titleMap['english'] ?? titleMap['japanese'] ?? 'nhentai #$id')
          .toString();
  final Map<String, List<String>> tags = {};
  String? artist;
  for (final dynamic raw in (data['tags'] as List?) ?? const []) {
    if (raw is! Map) continue;
    final String type = (raw['type'] ?? 'tag').toString();
    final String name = (raw['name'] ?? '').toString();
    if (name.isEmpty) continue;
    final String bucket = switch (type) {
      'artist' => 'artist',
      // §1050: group keeps its own bucket so a tap
      // searches group:, not artist:.
      'group' => 'contributor',
      'parody' => 'copyright',
      'character' => 'character',
      'language' => 'general',
      'category' => 'general',
      _ => 'general',
    };
    tags.putIfAbsent(bucket, () => []).add(_tag(name));
    if (type == 'artist') artist ??= name;
  }
  final Map<String, dynamic> coverMap = data['cover'] is Map
      ? Map<String, dynamic>.from(data['cover'] as Map)
      : const {};
  final Map<String, dynamic> thumbMap = data['thumbnail'] is Map
      ? Map<String, dynamic>.from(data['thumbnail'] as Map)
      : const {};
  final String? cover = _mediaUrl(_thumbBase, coverMap['path']);
  final String? thumb = _mediaUrl(_thumbBase, thumbMap['path']) ?? cover;
  final List<dynamic> pageRows = (data['pages'] as List?) ?? const [];
  final List<Post> pages = [];
  for (int i = 0; i < pageRows.length; i++) {
    final dynamic raw = pageRows[i];
    if (raw is! Map) continue;
    final int number = nhentaiInt(raw['number']) ?? i + 1;
    final String? file = _mediaUrl(_pageBase, raw['path']);
    final String? pageThumb = _mediaUrl(_thumbBase, raw['thumbnail']);
    final Post page = Post(
      id: nhentaiPageId(id, number),
      file: file,
      sample: file,
      preview: pageThumb ?? file,
      width: nhentaiInt(raw['width']) ?? 0,
      height: nhentaiInt(raw['height']) ?? 0,
      ext: 'webp',
      size: 0,
      variants: null,
      tags: tags,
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
      description: '$title — página $number',
      sources: ['$nhentaiBaseUrl/g/$id/$number/'],
      pools: [id],
      relationships: Relationships(
        parentId: id,
        hasChildren: false,
        hasActiveChildren: false,
        children: const [],
      ),
    );
    registerNhentaiPost(page);
    pages.add(page);
  }
  final int upload = nhentaiInt(data['upload_date']) ?? 0;
  final Post post = Post(
    id: id,
    file: cover ?? thumb,
    sample: cover ?? thumb,
    preview: thumb,
    width: nhentaiInt(coverMap['width']) ?? 0,
    height: nhentaiInt(coverMap['height']) ?? 0,
    ext: 'webp',
    size: 0,
    variants: null,
    tags: tags,
    uploaderId: 0,
    uploaderName: artist,
    createdAt: upload > 0
        ? DateTime.fromMillisecondsSinceEpoch(upload * 1000)
        : DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: nhentaiInt(data['num_favorites']) ?? 0,
    isFavorited: data['is_favorited'] == true,
    commentCount: 0,
    description: title,
    sources: ['$nhentaiBaseUrl/g/$id/'],
    pools: [id],
    relationships: Relationships(
      parentId: null,
      hasChildren: pages.isNotEmpty,
      hasActiveChildren: pages.isNotEmpty,
      children: [for (final Post p in pages) p.id],
    ),
  );
  registerNhentaiPost(post);
  final detail = (post: post, pages: pages);
  if (!_prohibited(post) &&
      (pages.isNotEmpty ||
          tags.isNotEmpty ||
          data['pages'] is List ||
          data['tags'] is List)) {
    _knownDetails[id] = detail;
  }
  return detail;
}

/// Query translation: empty = Home recent; `order:score`
/// (Hot) and `order:favcount` = popular search;
/// `order:random` = random draw handled by the caller;
/// plain words and the §1013 site functions (`tag:`,
/// `artist:`, `parody:`, `character:`, `group:`,
/// `language:`, `category:`, `pages:N`, `favorites:N`,
/// `uploaded:Nd`, `title:"..."`, `jtitle:"..."`) pass
/// to the site search syntax, quoted phrases whole,
/// exclusions always added. A query naming a
/// prohibited tag answers empty, never the category.
({String path, Map<String, dynamic> query})? nhentaiListRoute(
  String tags,
  int page,
) {
  String? sort;
  final List<String> terms = [];
  for (final String word in _nhentaiTerms(tags.trim())) {
    final String lower = word.toLowerCase();
    if (lower == 'order:rank' ||
        lower == 'order:score' ||
        lower == 'order:favcount') {
      sort = 'popular';
    } else if (lower == 'order:popular-today') {
      sort = 'popular-today';
    } else if (lower == 'order:popular-week') {
      sort = 'popular-week';
    } else if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:')) {
      continue;
    } else {
      terms.add(_nhentaiTerm(word));
    }
  }
  if (_nhentaiQueryBlocked(terms)) return null;
  if (terms.isEmpty && sort == null) {
    return (path: '/api/v2/galleries', query: {'page': page, 'per_page': 25});
  }
  return (
    path: '/api/v2/search',
    query: {
      'query': [...terms, ..._exclusions].join(' '),
      'page': page,
      'per_page': 25,
      'sort': ?sort,
    },
  );
}

/// §1127 (Okami 2026-12-28 02:41 CST, teléfono build
/// §1120–§1124, nhentai con solo 3 posts y «No more
/// posts»: «Nhentai sale incompleta», tras buscar
/// «incest» en HentaiLa §1126): a plain-word search
/// rides the site search as a title word, so a tag
/// word («incest») answers the few titles naming it
/// instead of the whole tag. The tag form is the
/// site's own applied syntax (§1013 `tag:"furry"`):
/// when page 1 of a plain search comes back short of
/// a full page, retry it as that tag and keep
/// whichever answered more; the decision is
/// remembered so later pages follow the same route
/// instead of falling back to the short title list.
/// Field searches (`tag:`, `title:`…), Home recent
/// and Hot sort-only keep their exact route; the
/// hard-block exclusions ride both legs.
const int nhentaiListPerPage = 25;

final Set<String> _nhentaiTagRetryQueries = {};

/// The plain positive phrase of a query, or null
/// when it carries any field/order/rating/pool term
/// (those already name their exact route) or names
/// a prohibited tag. Negative plain terms stay as
/// exclusions on both legs.
String? nhentaiPlainSearchPhrase(String tags) {
  final List<String> positives = [];
  for (final String word in _nhentaiTerms(tags.trim())) {
    final String lower = word.toLowerCase();
    if (lower.startsWith('order:') ||
        lower.startsWith('rating:') ||
        lower.startsWith('pool:')) {
      continue;
    }
    if (word.startsWith('-')) continue;
    if (word.contains(':')) return null;
    positives.add(word.replaceAll('_', ' '));
  }
  if (positives.isEmpty) return null;
  final String phrase = positives.join(' ');
  if (_nhentaiQueryBlocked([phrase])) return null;
  return phrase;
}

/// The tag-form route for a plain query, keeping
/// its sort and negative exclusions, or null when
/// the query is not a plain search.
({String path, Map<String, dynamic> query})? nhentaiTagRetryRoute(
  String tags,
  int page,
) {
  final String? phrase = nhentaiPlainSearchPhrase(tags);
  if (phrase == null) return null;
  String? sort;
  final List<String> exclusions = [];
  for (final String word in _nhentaiTerms(tags.trim())) {
    final String lower = word.toLowerCase();
    if (lower == 'order:rank' ||
        lower == 'order:score' ||
        lower == 'order:favcount') {
      sort = 'popular';
    } else if (lower == 'order:popular-today') {
      sort = 'popular-today';
    } else if (lower == 'order:popular-week') {
      sort = 'popular-week';
    } else if (word.startsWith('-') && !word.contains(':')) {
      exclusions.add(_nhentaiTerm(word));
    }
  }
  return (
    path: '/api/v2/search',
    query: {
      'query': ['tag:"$phrase"', ...exclusions, ..._exclusions].join(' '),
      'page': page,
      'per_page': nhentaiListPerPage,
      'sort': ?sort,
    },
  );
}

/// Raw list rows before the hard-block filter, so
/// the log can tell a short server answer from a
/// full page the block filtered down.
int nhentaiListRawCount(Object? data) => switch (data) {
  final Map<String, dynamic> map => (map['result'] as List?)?.length ?? 0,
  final List<dynamic> list => list.length,
  _ => 0,
};

Future<Object?> _getJson(
  Dio dio,
  String path, {
  Map<String, dynamic>? query,
  CancelToken? cancelToken,
  bool retryTransient = false,
  String? cookie,
  bool guestFallback = false,
  bool guest = false,
  Options? options,
}) async {
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      '$nhentaiBaseUrl$path',
      queryParameters: query,
      cancelToken: cancelToken,
      options: options ?? _nhentaiOptions(cookie, guest: guest),
    );
    return response.data;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    // §1060 (Okami 2026-12-25 22:52 CST: «No cargan
    // los pools de nhentai», Pool Failed y detalle sin
    // tags/artista): public reads are guest-readable
    // (verified live: gallery detail 200 guest with
    // pages/tags), so a saved session the site walls
    // (expired/rotated cookie) must not kill detail,
    // pool or search — retry once guest, session kept
    // for account surfaces (favourites/heart never
    // fall back). Pattern Philomena §1018.
    if (guestFallback &&
        cookie != null &&
        (status == 401 ||
            status == 403 ||
            status == 429 ||
            (status ?? 0) >= 500)) {
      _logger.info('Nhentai leg outcome=guest-fallback status=$status');
      return _getJson(
        dio,
        path,
        query: query,
        cancelToken: cancelToken,
        retryTransient: retryTransient,
        guest: true,
      );
    }
    // §1034: one bounded retry on rate-limit/server
    // walls; some pools hit them, most do not.
    // §1049: signed first load Failed and only loaded
    // after reloading several times (Okami 2026-12-25
    // 21:43 CST) — the saved session warms up on the
    // first request, so a 403 wall retries once too,
    // bounded, never a loop.
    if (retryTransient &&
        (status == 403 || status == 429 || (status ?? 0) >= 500)) {
      _logger.info('Nhentai leg outcome=retry status=$status');
      await Future<void>.delayed(const Duration(milliseconds: 900));
      // §1263: retry keeps the caller's options — the
      // Favorites XHR shape §1245 was dropped here, so
      // the retry rode plain and walled again.
      return _getJson(
        dio,
        path,
        query: query,
        cancelToken: cancelToken,
        options: options,
        cookie: cookie,
        guest: guest,
      );
    }
    _logger.info('Nhentai leg outcome=error status=$status');
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      throw const NhentaiException(
        'nhentai respondió con comprobación de acceso. '
        'Reconecta la sesión web en Editar cuenta y '
        'confirma con la palomita, luego reintenta.',
      );
    }
    rethrow;
  }
}

Future<List<Post>> nhentaiSearch(
  Dio dio, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
  String? cookie,
}) async {
  final String retryKey = tags.trim().toLowerCase();
  final ({String path, Map<String, dynamic> query})? tagRoute =
      nhentaiTagRetryRoute(tags, page);
  // §1127: a plain query already proven short as a
  // title search follows its tag route on every
  // page, so scrolling never falls back to the
  // 3-post list.
  final bool rememberedRetry =
      tagRoute != null && _nhentaiTagRetryQueries.contains(retryKey);
  final route = rememberedRetry ? tagRoute : nhentaiListRoute(tags, page);
  if (route == null) {
    _logger.info('Nhentai leg outcome=prohibited-query page=$page');
    return const [];
  }
  Future<List<Post>> fetch(
    ({String path, Map<String, dynamic> query}) route,
  ) async {
    final Object? data = await _getJson(
      dio,
      route.path,
      query: route.query,
      cancelToken: cancelToken,
      cookie: cookie,
      retryTransient: true,
      guestFallback: true,
    );
    final List<Post> posts = parseNhentaiList(data);
    final int raw = nhentaiListRawCount(data);
    _logger.info(
      'Nhentai leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
      'page=$page posts=${posts.length} raw=$raw '
      'blocked=${raw - posts.length} '
      'cookie=${cookie == null ? 'none' : 'present'}',
    );
    return posts;
  }

  final List<Post> posts = await fetch(route);
  if (rememberedRetry ||
      tagRoute == null ||
      page != 1 ||
      posts.length >= nhentaiListPerPage) {
    return posts;
  }
  // §1127: short plain page 1 — retry as the tag
  // and keep whichever answered more. A tag retry
  // that answers no more leaves the plain list
  // (a real short title search) untouched.
  final List<Post> tagPosts = await fetch(tagRoute);
  _logger.info(
    'Nhentai leg outcome=tag-retry plain=${posts.length} '
    'tag=${tagPosts.length}',
  );
  if (tagPosts.length <= posts.length) return posts;
  _nhentaiTagRetryQueries.add(retryKey);
  return tagPosts;
}

Future<({Post post, List<Post> pages})> nhentaiDetail(
  Dio dio,
  int galleryId, {
  CancelToken? cancelToken,
  bool preferCache = false,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  final cached = nhentaiCachedDetail(galleryId);
  if (preferCache && cached != null) {
    _logger.info('Nhentai leg outcome=pool-cache pages=${cached.pages.length}');
    return cached;
  }
  final Object? data;
  try {
    data = await _getJson(
      dio,
      '/api/v2/galleries/$galleryId',
      // §1411 HAR 2027-01-01: detail read carries
      // include=related,suggestions,comments,favorite;
      // only that shape proves is_favorited in the answer.
      query: const {'include': 'related,suggestions,comments,favorite'},
      cancelToken: cancelToken,
      retryTransient: true,
      cookie: cookie,
      guestFallback: true,
    );
  } on Object catch (e) {
    if (e is DioException && CancelToken.isCancel(e)) rethrow;
    // §1086: Dio signed+guest both walled on device
    // while the list loads — second leg inside the
    // hidden WebView standing on the gallery page,
    // same HAR detail route, live browser cookies
    // (pattern favourites §1063). Only a decoded
    // detail shape wins; prohibited still blocks.
    final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
    if (fetcher != null) {
      try {
        final String body = await fetcher(
          pageUrl: '$nhentaiBaseUrl/g/$galleryId/',
          url:
              '$nhentaiBaseUrl/api/v2/galleries/$galleryId?include=related,suggestions,comments,favorite',
          headers: const {'Accept': '*/*'},
          // §1210: seed saved session (cookies + Web
          // Storage); unseeded hidden leg born guest PC.
          seedCookies: hiddenSeedCookiesWithoutTransport(sessionHeaders),
          seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
        ).timeout(nhentaiHiddenRunnerTimeout);
        final Object? decoded = jsonDecode(body);
        if (decoded is Map && decoded['tags'] is List) {
          final detail = parseNhentaiDetail(Map<String, dynamic>.from(decoded));
          if (_prohibited(detail.post)) {
            throw UnsupportedError(prohibitedContentMessage);
          }
          _logger.info(
            'Nhentai leg leg=hidden outcome=detail '
            'pages=${detail.pages.length} '
            'tags=${detail.post.allTags.length}',
          );
          return detail;
        }
        _logger.info('Nhentai leg leg=hidden outcome=detail-empty');
      } on UnsupportedError {
        rethrow;
      } on Object {
        _logger.info('Nhentai leg leg=hidden outcome=detail-error');
      }
    }
    // §1034: never Failed over a gallery already read.
    if (cached != null) {
      _logger.info(
        'Nhentai leg outcome=pool-cache-fallback '
        'pages=${cached.pages.length}',
      );
      return cached;
    }
    rethrow;
  }
  if (data is! Map) {
    throw const NhentaiException(
      'nhentai respondió la galería sin datos legibles. '
      'Reintenta en un momento.',
    );
  }
  final detail = parseNhentaiDetail(Map<String, dynamic>.from(data));
  if (_prohibited(detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'Nhentai leg outcome=detail pages=${detail.pages.length} '
    'tags=${detail.post.allTags.length}',
  );
  return detail;
}

/// Random draw: the site random route answers an id;
/// a prohibited draw is redrawn, bounded.
Future<Post> nhentaiRandom(
  Dio dio, {
  CancelToken? cancelToken,
  String? cookie,
}) async {
  for (int attempt = 0; attempt < 5; attempt++) {
    final Object? data = await _getJson(
      dio,
      '/api/v2/galleries/random',
      cancelToken: cancelToken,
      cookie: cookie,
      guestFallback: true,
    );
    final int? id = data is Map ? nhentaiInt(data['id']) : null;
    if (id == null) continue;
    try {
      final detail = await nhentaiDetail(
        dio,
        id,
        cancelToken: cancelToken,
        cookie: cookie,
      );
      _logger.info('Nhentai leg outcome=random');
      return detail.post;
    } on Object catch (e) {
      if (e is! UnsupportedError) rethrow;
      continue;
    }
  }
  throw const NhentaiException(
    'nhentai no entregó una galería al azar legible. '
    'Reintenta en un momento.',
  );
}

/// Static Categories taxonomy (site categories,
/// languages and a tag starter set; prohibited tags
/// are never listed). Query opens that search.
const List<({String name, String group, String query})> nhentaiCategories = [
  (name: 'Doujinshi', group: 'Categories', query: 'category:doujinshi'),
  (name: 'Manga', group: 'Categories', query: 'category:manga'),
  (name: 'Artist CG', group: 'Categories', query: 'category:"artist cg"'),
  (name: 'Game CG', group: 'Categories', query: 'category:"game cg"'),
  (name: 'English', group: 'Languages', query: 'language:english'),
  (name: 'Japanese', group: 'Languages', query: 'language:japanese'),
  (name: 'Chinese', group: 'Languages', query: 'language:chinese'),
  (name: 'Furry', group: 'Tags', query: 'tag:furry'),
  (name: 'Full Color', group: 'Tags', query: 'tag:"full color"'),
  (name: 'Vanilla', group: 'Tags', query: 'tag:vanilla'),
  (name: 'Yuri', group: 'Tags', query: 'tag:yuri'),
  (name: 'Yaoi', group: 'Tags', query: 'tag:yaoi'),
];

/// §1298 (Okami 2026-12-31 12:31 CST PC build
/// §1276–§1285 Favorites skeleton): hidden leg
/// seeded the full saved jar, incl. sign-in
/// cf_clearance answering fresh bot check in a
/// hidden window (§1285/§1290/§1296 family, this
/// source unswept), and Dio 20 s + hidden 25 s
/// held skeleton ~45 s. Session-only first, one
/// full-jar retry only if transport cookies were
/// stripped (Tumblr §1286 shape); bounds cut.
List<Map<String, String>> nhentaiFavoritesSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  // §1407 (Okami 2027-01-01 16:33 CST Android build
  // §1395–§1406: Home ok, like/Favorites 401,
  // hidden signed=false refreshed=false
  // candidates=0 seeded=3): Dio dedupe is last-twin
  // (§1388) but the generic hidden seed is
  // first-twin inside one entry (§1164), so the
  // hidden page was seeded the stale access/refresh
  // twins and born guest while Dio sent the rotated
  // pair. Seed the same last twins Dio sends;
  // session never deleted, values never log.
  final Map<String, String> lastTwins = {};
  for (final MapEntry<String, String> e in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() != 'cookie') continue;
    for (final String part in e.value.split(';')) {
      final String item = part.trim();
      final int i = item.indexOf('=');
      if (i <= 0) continue;
      final String name = item.substring(0, i).trim().toLowerCase();
      if (name != 'access_token' &&
          name != 'refresh_token' &&
          name != 'age_verified') {
        continue;
      }
      final String value = nhentaiNormalizeToken(item.substring(i + 1));
      if (value.isNotEmpty) lastTwins[name] = value;
    }
  }
  // JWT twin still preferred for access (§1388).
  final String? access = nhentaiAccessToken(
    (headers ?? const {}).entries
        .where((e) => e.key.toLowerCase() == 'cookie')
        .map((e) => e.value)
        .join('; '),
  );
  if (access != null) lastTwins['access_token'] = access;
  stripped.addAll(lastTwins);
  full.addAll(lastTwins);
  return [stripped, if (full.length != stripped.length) full];
}

/// §1014 account favourites (HAR nhentai-favourites:
/// `GET /api/v2/favorites?page=N`, same list rows as
/// Home). Session only: guest gets the sign-in hint,
/// never a local list dressed as the account's.
Future<List<Post>> nhentaiFavorites(
  Dio dio, {
  int page = 1,
  required bool hasSession,
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  if (!hasSession) {
    throw const NhentaiException(
      'Inicia sesión en nhentai (Editar cuenta, sesión '
      'web y palomita) para ver tus favoritos de la '
      'cuenta. Sin sesión usa Bookmarks.',
    );
  }
  Object? data;
  try {
    data = await _getJson(
      dio,
      '/api/v2/favorites',
      query: {'page': page},
      cancelToken: cancelToken,
      cookie: cookie,
      retryTransient: true,
      options: nhentaiFavoritesOptions(cookie),
      // §1263: Dio leg bound; timeout falls to the
      // seeded hidden leg.
    ).timeout(const Duration(seconds: 12));
  } on Object catch (e) {
    if (e is DioException && CancelToken.isCancel(e)) rethrow;
    // §1063: second leg inside the hidden WebView
    // standing on /user/favorites. Only a decoded
    // list shape wins; never a guest/empty list
    // dressed as the account's.
    // §1312: Dio still 401 with Bearer (§1308 in
    // this build) and the generic fetcher leg sent
    // only Accept — the in-page Bearer candidate
    // scan §1308 swept to the like never reached
    // the Favorites read. Prefer the script runner
    // standing on /user/favorites (site page may
    // refresh its own token; candidates in-page
    // only); fetcher stays fallback, now carrying
    // Bearer from the saved cookie too.
    final WebsitePageScriptRunner? runner = websitePageScriptRunner;
    final WebsiteJsonFetcher? fetcher = websiteJsonFetcher;
    if (runner != null || fetcher != null) {
      try {
        // §1210: seed saved cookies + Web Storage;
        // unseeded hidden leg born guest on PC.
        final Map<String, String> seedStorage = customHostWebStorageRawEntries(
          sessionHeaders,
        );
        final attempts = nhentaiFavoritesSeedAttempts(sessionHeaders);
        for (int attempt = 0; attempt < attempts.length; attempt++) {
          final Map<String, String> seedCookies = attempts[attempt];
          try {
            Object? decoded;
            int status = 0;
            String auth = 'cookie';
            // §1360: page state + candidate count from
            // the envelope, never values.
            bool signed = false;
            bool refreshed = false;
            int candidateCount = 0;
            int configStatus = 0;
            if (runner != null) {
              final String envelope = await runner(
                pageUrl: '$nhentaiBaseUrl$nhentaiFavoritesPagePath',
                script: nhentaiFavoritesHiddenScript(page: page),
                waitForLoad: true,
                timeout: nhentaiHiddenExecutorTimeout,
                seedCookies: seedCookies,
                seedWebStorage: seedStorage,
              ).timeout(nhentaiHiddenRunnerTimeout);
              final Object? probe = jsonDecode(envelope);
              if (probe is Map) {
                status = nhentaiInt(probe['status']) ?? 0;
                if (probe['auth'] == 'storage') auth = 'storage';
                signed = probe['signed'] == true;
                refreshed = probe['refreshed'] == true;
                candidateCount = nhentaiInt(probe['candidates']) ?? 0;
                configStatus = nhentaiInt(probe['config']) ?? 0;
                final Object? body = probe['body'];
                if (body is String && body.isNotEmpty) {
                  try {
                    decoded = jsonDecode(body);
                  } on Object {
                    decoded = null;
                  }
                }
              }
            } else {
              final String? access = nhentaiBearerToken(cookie);
              final String body = await fetcher!(
                pageUrl: '$nhentaiBaseUrl$nhentaiFavoritesPagePath',
                url: '$nhentaiBaseUrl/api/v2/favorites?page=$page',
                headers: {
                  // §1312 HAR shape: accept */*.
                  'Accept': '*/*',
                  if (access != null) 'Authorization': 'Bearer $access',
                },
                seedCookies: seedCookies,
                seedWebStorage: seedStorage,
              ).timeout(nhentaiHiddenRunnerTimeout);
              decoded = jsonDecode(body);
            }
            if (decoded is Map && decoded['result'] is List) {
              _logger.info(
                'Nhentai leg leg=hidden outcome=favorites '
                'attempt=$attempt seeded=${seedCookies.length} '
                'storage=${seedStorage.length} status=$status auth=$auth',
              );
              data = decoded;
              break;
            }
            _logger.info(
              'Nhentai leg leg=hidden outcome=favorites-empty '
              'attempt=$attempt seeded=${seedCookies.length} '
              'storage=${seedStorage.length} '
              'status=$status auth=$auth signed=$signed '
              'refreshed=$refreshed candidates=$candidateCount config=$configStatus '
              'token=${nhentaiTokenState(cookie)}',
            );
          } on Object catch (error) {
            _logger.info(
              'Nhentai leg leg=hidden outcome=favorites-error '
              'kind=${error is TimeoutException ? 'failed-timeout' : 'error'} '
              'attempt=$attempt seeded=${seedCookies.length}',
            );
          }
        }
      } on Object {
        _logger.info('Nhentai leg leg=hidden outcome=favorites-error');
      }
    }
    if (data == null) {
      if (e is NhentaiException) rethrow;
      throw const NhentaiException(
        'nhentai no entregó tus favoritos: la sesión '
        'guardada no vale o el sitio la amuralló. '
        'Reconecta la sesión web en Editar cuenta, '
        'confirma con la palomita y reintenta.',
      );
    }
  }
  final List<Post> posts = [
    for (final Post post in parseNhentaiList(data))
      post.copyWith(isFavorited: true),
  ];
  final int rawFavorites = nhentaiListRawCount(data);
  _logger.info(
    'Nhentai leg outcome=favorites page=$page posts=${posts.length} '
    'raw=$rawFavorites blocked=${rawFavorites - posts.length}',
  );
  return posts;
}

/// §1312 hidden-session Favorites read script: same
/// HAR route fetched in-page standing on
/// /user/favorites, Bearer candidates scanned
/// in-page on 401/403 (§1098/§1308 shape swept from
/// the like leg). Envelope {status, body, auth};
/// values never leave the page.
String nhentaiFavoritesHiddenScript({required int page}) =>
    '''
    let status = 0;
    let body = '';
    let auth = 'cookie';
    let candidateCount = 0;
    // §1360 (Okami 2027-01-01 09:42 CST PC build
    // §1344–§1351: like/Favorites 401 token=unknown-1
    // auth=cookie, §1352 cookie-only still uncompiled):
    // auth=cookie alone cannot tell a seed that never
    // landed (guest page) from a signed page the API
    // rejects. Name the page state, never a value.
    const signedPage = () => !!document.querySelector('a[href*="logout"], a[href*="/user/favorites"]');
    let signed = signedPage();
    let refreshed = false;
    let configStatus = 0;
    const accessCookie = () => {
      // §1405: last twin wins (§1388 Dart merge);
      // .find kept the stale first twin, so a rotated
      // token appended later never read as refreshed.
      const parts = document.cookie.split(';')
        .map((item) => item.trim())
        .filter((item) => item.startsWith('access_token='));
      const part = parts.length ? parts[parts.length - 1] : '';
      return part ? part.slice('access_token='.length) : '';
    };
    try {
      // §1312 HAR shape: accept */*, no
      // x-requested-with on the Favorites read.
      const headers = { 'accept': '*/*' };
      const url = ${jsonEncode('$nhentaiBaseUrl/api/v2/favorites?page=$page')};
      let res = await fetch(url, { credentials: 'include', headers: headers });
      status = res.status;
      body = await res.text();
      if (status === 401 || status === 403) {
        // §1360: waitForLoad is not SPA auth done — the
        // page may refresh its access_token from the
        // refresh_token cookie after load.
        // §1388: a fixed 2.5 s guess raced that refresh
        // (Android 401 unknown-1-len43 with refresh_token
        // present). Poll in-page up to 8 s for the
        // access_token cookie to rotate or the signed
        // marker to appear — values never leave the
        // page, only refreshed= — then one cookie retry
        // before any Bearer candidate. No refresh route
        // is proven by the served HARs; none is called.
        const before = accessCookie();
        // §1435 (Okami 2027-01-01 21:29 CST Android
        // build §1407–§1432: Home ok, like/Favorites
        // 401 signed=true refreshed=false): seed landed
        // and page is signed, but the opaque access
        // token is rejected and never rotated during
        // the poll. The favourite HAR boots the SPA
        // with GET /api/v2/config before the gallery
        // and favourite calls; run that proven boot
        // call in-page first, then poll the full 8 s
        // (signed alone no longer cuts it short).
        try {
          const cfg = await fetch(
            ${jsonEncode('$nhentaiBaseUrl/api/v2/config')},
            { credentials: 'include', headers: headers },
          );
          configStatus = cfg.status;
          await cfg.text();
        } catch (e) {}
        for (let i = 0; i < 16; i++) {
          await new Promise((r) => setTimeout(r, 500));
          signed = signedPage();
          if (accessCookie() !== before) { refreshed = true; break; }
        }
        res = await fetch(url, { credentials: 'include', headers: headers });
        status = res.status;
        body = await res.text();
        signed = signedPage();
      }
      if (status === 401 || status === 403) {
        const candidates = [];
        const cookieParts = document.cookie.split(';')
          .map((part) => part.trim())
          .filter((part) => part.startsWith('access_token='));
        const cookieToken = cookieParts.length
          ? cookieParts[cookieParts.length - 1] : '';
        if (cookieToken) {
          // §1352: opaque access_token is cookie auth
          // (HAR sends no Authorization); only a
          // JWT-shaped twin rides as Bearer candidate.
          const cookieValue =
            cookieToken.slice('access_token='.length);
          if (cookieValue.split('.').length === 3) {
            candidates.push(cookieValue);
          }
        }
        for (const store of [window.localStorage, window.sessionStorage]) {
          try {
            for (let i = 0; i < store.length; i++) {
              const key = store.key(i) || '';
              const tokenKey = /token|auth|jwt|session/i.test(key);
              const value = store.getItem(key) || '';
              // §1360: §1352 gated the cookie twin but a
              // plain storage value still rode as Bearer
              // — invented auth the HAR never sends, and
              // an invalid Bearer poisons the cookie.
              // JWT-shaped storage values only.
              const match = value.match(/[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/);
              if (match && !candidates.includes(match[0])) {
                candidates.push(match[0]);
              }
            }
          } catch (e) {}
        }
        candidateCount = candidates.length;
        for (const token of candidates) {
          res = await fetch(url, {
            credentials: 'include',
            headers: { ...headers, 'authorization': 'Bearer ' + token },
          });
          status = res.status;
          body = await res.text();
          if (status !== 401 && status !== 403) {
            auth = 'storage';
            break;
          }
        }
      }
    } catch (e) {}
    post(JSON.stringify({ status: status, body: body, auth: auth, signed: signed, candidates: candidateCount, refreshed: refreshed, config: configStatus }));
    ''';

/// §1064 hidden-session heart script: the same HAR
/// POST/DELETE favourite route fetched inside the
/// page, so the browser's live cookies carry it and
/// any CSRF cookie is read and sent in-page only —
/// neither value ever reaches Dart. Answers an
/// envelope {status, body} through post().
String nhentaiFavoriteHiddenScript({
  required int galleryId,
  required bool favorite,
}) =>
    '''
    let status = 0;
    let body = '';
    let auth = 'cookie';
    let candidateCount = 0;
    // §1360: page state named, never a value (see
    // Favorites script).
    const signedPage = () => !!document.querySelector('a[href*="logout"], a[href*="/user/favorites"]');
    let signed = signedPage();
    let refreshed = false;
    let configStatus = 0;
    const accessCookie = () => {
      // §1405: last twin wins (§1388 Dart merge);
      // .find kept the stale first twin, so a rotated
      // token appended later never read as refreshed.
      const parts = document.cookie.split(';')
        .map((item) => item.trim())
        .filter((item) => item.startsWith('access_token='));
      const part = parts.length ? parts[parts.length - 1] : '';
      return part ? part.slice('access_token='.length) : '';
    };
    try {
      const headers = { 'accept': '*/*' };
      // §1411 HAR: empty-body POST, accept/origin/referer only; no x-csrftoken.
      const url =
        ${jsonEncode('$nhentaiBaseUrl/api/v2/galleries/$galleryId/favorite')};
      const method = ${jsonEncode(favorite ? 'POST' : 'DELETE')};
      let res = await fetch(url, {
        method: method,
        credentials: 'include',
        headers: headers,
      });
      status = res.status;
      body = await res.text();
      if (status === 401 || status === 403) {
        // §1360/§1388: poll up to 8 s for the page to
        // rotate access_token from refresh_token (see
        // Favorites script), then one cookie retry
        // (set op, cannot double-toggle).
        const before = accessCookie();
        // §1435 (Okami 2027-01-01 21:29 CST Android
        // build §1407–§1432: Home ok, like/Favorites
        // 401 signed=true refreshed=false): seed landed
        // and page is signed, but the opaque access
        // token is rejected and never rotated during
        // the poll. The favourite HAR boots the SPA
        // with GET /api/v2/config before the gallery
        // and favourite calls; run that proven boot
        // call in-page first, then poll the full 8 s
        // (signed alone no longer cuts it short).
        try {
          const cfg = await fetch(
            ${jsonEncode('$nhentaiBaseUrl/api/v2/config')},
            { credentials: 'include', headers: headers },
          );
          configStatus = cfg.status;
          await cfg.text();
        } catch (e) {}
        for (let i = 0; i < 16; i++) {
          await new Promise((r) => setTimeout(r, 500));
          signed = signedPage();
          if (accessCookie() !== before) { refreshed = true; break; }
        }
        res = await fetch(url, {
          method: method,
          credentials: 'include',
          headers: headers,
        });
        status = res.status;
        body = await res.text();
        signed = signedPage();
      }
      // §1098: 401 on both legs is unauthenticated,
      // not CSRF — the cookie alone does not carry
      // this write. The site's own page keeps its
      // session token in Web Storage (PawPalz §1021
      // shape): scan token-like keys in-page, retry
      // with each as Bearer until one is accepted.
      // Values never leave the page; only the auth
      // shape that answered rides the envelope.
      if (status === 401 || status === 403) {
        const candidates = [];
        // §1308: JWT jar — access_token cookie first
        // (in-page only, never in the envelope).
        const cookieParts = document.cookie.split(';')
          .map((part) => part.trim())
          .filter((part) => part.startsWith('access_token='));
        const cookieToken = cookieParts.length
          ? cookieParts[cookieParts.length - 1] : '';
        if (cookieToken) {
          // §1352: opaque access_token is cookie auth
          // (HAR sends no Authorization); only a
          // JWT-shaped twin rides as Bearer candidate.
          const cookieValue =
            cookieToken.slice('access_token='.length);
          if (cookieValue.split('.').length === 3) {
            candidates.push(cookieValue);
          }
        }
        for (const store of [window.localStorage, window.sessionStorage]) {
          try {
            for (let i = 0; i < store.length; i++) {
              const key = store.key(i) || '';
              // §1164: JWT-shaped values count under
              // any key name; plain values only under
              // token-like keys.
              const tokenKey = /token|auth|jwt|session/i.test(key);
              const value = store.getItem(key) || '';
              // §1360: JWT-shaped storage values only,
              // as Favorites — plain Bearer is invented
              // auth that can poison the cookie (§1352).
              const match = value.match(/[A-Za-z0-9_-]{20,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}/);
              if (match && !candidates.includes(match[0])) {
                candidates.push(match[0]);
              }
            }
          } catch (e) {}
        }
        candidateCount = candidates.length;
        for (const token of candidates.slice(0, 6)) {
          res = await fetch(url, {
            method: method,
            credentials: 'include',
            headers: Object.assign({}, headers, {
              'authorization': 'Bearer ' + token,
            }),
          });
          status = res.status;
          body = await res.text();
          if (status !== 401 && status !== 403) {
            auth = 'storage';
            break;
          }
        }
      }
    } catch (e) {
      status = 0;
      body = '';
    }
    post(JSON.stringify({ status: status, body: body, auth: auth, signed: signed, candidates: candidateCount, refreshed: refreshed, config: configStatus }));
    ''';

/// §1014 heart = account favourite (HAR
/// favourite-unfavourite: POST adds, DELETE removes,
/// both answer `{favorited, num_favorites}` with the
/// saved website session; no CSRF header in the
/// capture). Confirmed by the answered state; guest
/// never writes a local like.
/// §1064 (Okami 2026-12-25 23:33 CST Android,
/// «Failed to add Post #638033 to favorites»: «No
/// deja dar like en nhentai»): the same walled saved
/// cookie that killed pools (§1060) and the
/// favourites list (§1063) kills this Dio write too,
/// while the browser's live website session still
/// holds. Second leg: the identical HAR route run
/// as a page script in the hidden WebView standing
/// on the gallery page (PawPalz §1021 shape); only
/// the answered `favorited` state matching the tap
/// wins, never a local like dressed as synced.
/// POST/DELETE are set operations, so the retry
/// cannot double-toggle.
Future<void> nhentaiSetFavorite(
  Dio dio,
  int galleryId, {
  required bool favorite,
  required bool hasSession,
  CancelToken? cancelToken,
  String? cookie,
  Map<String, String>? sessionHeaders,
}) async {
  if (!hasSession) {
    throw const NhentaiException(
      'Inicia sesión en nhentai (Editar cuenta, sesión '
      'web y palomita) para guardar favoritos en tu '
      'cuenta. Sin sesión usa Bookmarks.',
    );
  }
  // Hard block: a prohibited gallery is never
  // favourited (removing one stays allowed).
  final Post? known = nhentaiKnownPost(galleryId);
  if (favorite && known != null && _prohibited(known)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  late Exception failure;
  try {
    final Response<dynamic> response = favorite
        ? await dio.post<dynamic>(
            '$nhentaiBaseUrl/api/v2/galleries/$galleryId/favorite',
            cancelToken: cancelToken,
            options: nhentaiFavoriteOptions(cookie, galleryId: galleryId),
          )
        : await dio.delete<dynamic>(
            '$nhentaiBaseUrl/api/v2/galleries/$galleryId/favorite',
            cancelToken: cancelToken,
            options: nhentaiFavoriteOptions(cookie, galleryId: galleryId),
          );
    // §1087: the answer may arrive as a JSON string
    // (content-type dependent); parse it instead of
    // reading a confirmed favourite as unconfirmed.
    Object? data = response.data;
    if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } on Object {
        data = null;
      }
    }
    final bool? state = data is Map ? data['favorited'] as bool? : null;
    _logger.info(
      'NhentaiLike leg outcome=${state == favorite ? 'ok' : 'unconfirmed'} '
      'cookies=${nhentaiCookieNames(cookie)}',
    );
    if (state == favorite) return;
    failure = const NhentaiException(
      'nhentai no confirmó el favorito. Reconecta la '
      'sesión web y reintenta.',
    );
  } on DioException catch (e) {
    if (CancelToken.isCancel(e)) rethrow;
    _logger.info(
      'NhentaiLike leg outcome=error status=${e.response?.statusCode} '
      'cookies=${nhentaiCookieNames(cookie)} '
      'token=${nhentaiTokenState(cookie)}',
    );
    failure = (e.response?.statusCode == 401 || e.response?.statusCode == 403)
        ? const NhentaiException(
            'nhentai rechazó el favorito: la sesión guardada '
            'no vale. Reconecta la sesión web en Editar '
            'cuenta, confirma con la palomita y reintenta.',
          )
        : e;
  }
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  if (runner != null && !(cancelToken?.isCancelled ?? false)) {
    try {
      // §1073 PC: wait finished load like Android
      // onPageFinished (§1070 shape); early script
      // raced navigation/challenge. One warm retry:
      // POST/DELETE set ops cannot double-toggle.
      // §1087 (Okami 2026-12-26 18:09 CST: «Y da
      // error al dar like, al igual que tmohentai»):
      // a non-JSON envelope (`error:…` transport
      // answer, §922) used to throw out of the retry
      // loop on jsonDecode, so the warm retry never
      // ran and the log named no status. Parse
      // tolerantly and retry those too, plus 401.
      String envelope = '';
      // §1308: §1298 seed attempts swept to the like
      // leg — session-only first, one full-jar retry
      // only if transport cookies were stripped; the
      // old loop retried the identical seed twice.
      final attempts = nhentaiFavoritesSeedAttempts(
        sessionHeaders ?? {'cookie': ?cookie},
      );
      int lastSeeded = 0;
      for (int attempt = 0; attempt < attempts.length; attempt++) {
        lastSeeded = attempts[attempt].length;
        envelope = await runner(
          pageUrl: '$nhentaiBaseUrl/g/$galleryId/',
          script: nhentaiFavoriteHiddenScript(
            galleryId: galleryId,
            favorite: favorite,
          ),
          waitForLoad: true,
          timeout: nhentaiHiddenExecutorTimeout,
          seedCookies: attempts[attempt],
          // §1210: §1098 script scans Web Storage for
          // the JWT, but storage was never seeded, so
          // on PC the scan found nothing (§1191 shape).
          seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
        ).timeout(nhentaiHiddenRunnerTimeout);
        Object? probe;
        try {
          probe = jsonDecode(envelope);
        } on Object {
          probe = null;
        }
        final int probeStatus = probe is Map
            ? (nhentaiInt(probe['status']) ?? 0)
            : 0;
        if (probeStatus != 0 &&
            probeStatus != 401 &&
            probeStatus != 403 &&
            probeStatus != 419) {
          break;
        }
      }
      Object? decoded;
      try {
        decoded = jsonDecode(envelope);
      } on Object {
        decoded = null;
      }
      int status = 0;
      bool? state;
      String auth = 'cookie';
      bool signed = false;
      bool refreshed = false;
      int candidateCount = 0;
      int configStatus = 0;
      if (decoded is Map) {
        status = nhentaiInt(decoded['status']) ?? 0;
        // §1098: which auth shape answered, never a value.
        if (decoded['auth'] == 'storage') auth = 'storage';
        signed = decoded['signed'] == true;
        refreshed = decoded['refreshed'] == true;
        candidateCount = nhentaiInt(decoded['candidates']) ?? 0;
        configStatus = nhentaiInt(decoded['config']) ?? 0;
        final Object? body = decoded['body'];
        if (body is String && body.isNotEmpty) {
          try {
            final Object? parsed = jsonDecode(body);
            if (parsed is Map) state = parsed['favorited'] as bool?;
          } on Object {
            state = null;
          }
        }
      }
      _logger.info(
        'NhentaiLike leg=hidden '
        'outcome=${state == favorite ? 'ok' : 'unconfirmed'} '
        'status=$status auth=$auth signed=$signed '
        'refreshed=$refreshed candidates=$candidateCount config=$configStatus '
        'attempts=${attempts.length} seeded=$lastSeeded '
        'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
      );
      if (state == favorite) return;
    } on Object catch (error) {
      _logger.info(
        'NhentaiLike leg=hidden outcome=error status=0 '
        'kind=${error is TimeoutException ? 'failed-timeout' : 'error'}',
      );
      if (cancelToken?.isCancelled ?? false) rethrow;
    }
  }
  throw failure;
}

/// §1014 value autocomplete (HAR search/search-filters:
/// `POST /api/v2/tags/search {limit, type?, query}`
/// answers rows `{id, type, name, slug, count}`).
/// Types proven: tag/artist/group/parody lists and
/// tag search; the same endpoint serves the other
/// field types the site filters by. Prohibited names
/// never suggest.
const Set<String> nhentaiAutocompleteTypes = {
  'tag',
  'artist',
  'parody',
  'character',
  'group',
  'language',
  'category',
};

List<({int id, String type, String name, int count})> parseNhentaiTagSearch(
  Object? data,
) {
  if (data is! List) return const [];
  final List<({int id, String type, String name, int count})> rows = [];
  for (final dynamic raw in data) {
    if (raw is! Map) continue;
    final String name = (raw['name'] ?? '').toString().trim();
    if (name.isEmpty) continue;
    final Set<String> tokens = name
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((token) => token.isNotEmpty)
        .toSet();
    if (tokens.any(_nhentaiBlockedTerms.contains)) continue;
    if (nhentaiProhibitedTagIds.contains(nhentaiInt(raw['id']))) {
      continue;
    }
    rows.add((
      id: nhentaiInt(raw['id']) ?? 0,
      type: (raw['type'] ?? 'tag').toString(),
      name: name,
      count: nhentaiInt(raw['count']) ?? 0,
    ));
  }
  return rows;
}

Future<List<({int id, String type, String name, int count})>> nhentaiTagSearch(
  Dio dio, {
  required String type,
  required String query,
  CancelToken? cancelToken,
  String? cookie,
}) async {
  final String value = query.trim();
  if (value.length < 2 || !nhentaiAutocompleteTypes.contains(type)) {
    return const [];
  }
  try {
    final Response<dynamic> response = await dio.post<dynamic>(
      '$nhentaiBaseUrl/api/v2/tags/search',
      data: {'limit': 10, 'type': type, 'query': value},
      cancelToken: cancelToken,
      options: _nhentaiOptions(cookie),
    );
    final rows = parseNhentaiTagSearch(response.data);
    _logger.info(
      'Nhentai leg outcome=tag-search type=$type rows=${rows.length}',
    );
    return rows;
  } on DioException catch (e) {
    _logger.info(
      'Nhentai leg outcome=tag-search-error status=${e.response?.statusCode}',
    );
    return const [];
  }
}
