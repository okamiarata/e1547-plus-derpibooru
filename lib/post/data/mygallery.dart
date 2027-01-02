/// MyHentaiGallery + MyMangaGallery (§1008, Okami
/// 2026-12-25 13:59 CST HARs de ambas). Same engine,
/// Manga/Series only, NSFW always. HAR-proven routes:
/// guest Home `/gpage/<n>`, Hot (Most Favorited)
/// `/favorites/<n>` (§1311 HAR 2026-12-31, page 3
/// both), categories `/tag/category`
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

/// §1059: cover thumbnails carry alt text
/// `Cover of <title>`; that prefix is image
/// chrome, never part of the work title. A title
/// that genuinely starts with those words loses
/// only the first occurrence, same as the site's
/// own heading shows it without the prefix.
String myGalleryCleanTitle(String value) => value
    .trim()
    .replaceFirst(RegExp(r'^cover\s+of\s*:?\s+', caseSensitive: false), '')
    .trim();

String? _imgUrl(Element img, String base) {
  for (final String attr in ['data-src', 'data-lazy-src', 'src']) {
    final String? value = img.attributes[attr]?.trim();
    if (value != null && value.isNotEmpty && !value.startsWith('data:')) {
      return Uri.parse(base).resolve(value.replaceAll(' ', '%20')).toString();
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
  Map<String, List<String>>? tagGroups,
  String? artist,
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
    tags:
        tagGroups ??
        {
          'general': [for (final String t in tags) _tag(t)],
        },
    uploaderId: 0,
    uploaderName: artist,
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
    String title = myGalleryCleanTitle(img?.attributes['alt'] ?? '');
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

/// §1051 detail tags (Okami 2026-12-25 21:49 CST:
/// «Tampoco aparecen en mymangagallery»): the site
/// detail panel labels Categories / Artists /
/// Parodies / Groups with chips that are not the old
/// `/<prefix>/category/<id>` anchors §1008 read, so
/// the detail showed no tags and no artist. Read the
/// labelled panel (anchors or plain chips), plus
/// tag/artist/parody/group anchors anywhere as a
/// fallback. Prohibited names stay in the map so
/// the hard block fires on detail/pool; they are
/// never listed or navigable.
Map<String, List<String>> parseMyGalleryDetailTags(String html, String host) {
  final config = myGalleryConfig(host);
  final Document doc = parse(html);
  final Map<String, List<String>> out = {};
  void add(String category, String raw) {
    final String name = raw
        .trim()
        .split('\n')
        .first
        .replaceAll(RegExp(r'\s*\(\d[\d.,]*[kKmM]?\)\s*$'), '')
        .trim();
    if (name.isEmpty || name.length > 90) return;
    if (RegExp(
      r'^(categories|artists|parodies|groups|characters|languages|pages|favorites?|support the artist)\s*:?$',
      caseSensitive: false,
    ).hasMatch(name)) {
      return;
    }
    final String tag = _tag(name);
    if (tag.isEmpty) return;
    final List<String> list = out.putIfAbsent(category, () => []);
    if (!list.contains(tag)) list.add(tag);
  }

  const Map<String, String> labels = {
    'categories': 'general',
    'category': 'general',
    'tags': 'general',
    'genres': 'general',
    'artists': 'artist',
    'artist': 'artist',
    'parodies': 'copyright',
    'parody': 'copyright',
    'series': 'copyright',
    'groups': 'contributor',
    'group': 'contributor',
    'characters': 'character',
    'character': 'character',
    'languages': 'meta',
    'language': 'meta',
  };
  for (final Element el in doc.querySelectorAll(
    'div, li, p, tr, section, article, span, dt, dd, td, th',
  )) {
    final String direct = el.nodes
        .whereType<Text>()
        .map((t) => t.text)
        .join(' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
    final RegExpMatch? label = RegExp(
      r'^(categories|category|tags|genres|artists|artist|parodies|parody|series|groups|group|characters|character|languages|language)\s*:$',
      caseSensitive: false,
    ).firstMatch(direct);
    if (label == null) continue;
    final String category = labels[label.group(1)!.toLowerCase()]!;
    final List<Element> scopes = [
      el,
      if (el.parent != null) el.parent!,
      if (el.nextElementSibling != null) el.nextElementSibling!,
      if (el.parent?.nextElementSibling != null) el.parent!.nextElementSibling!,
    ];
    for (final Element scope in scopes) {
      final List<Element> chips = scope
          .querySelectorAll('a, button')
          .where((c) => c != el)
          .toList();
      if (chips.isNotEmpty) {
        for (final Element chip in chips) {
          final String href = chip.attributes['href'] ?? '';
          final List<String> seg =
              Uri.tryParse(
                Uri.parse(config.base).resolve(href).toString(),
              )?.pathSegments.where((e) => e.isNotEmpty).toList() ??
              const [];
          if (seg.length == 2 &&
              seg.first == config.prefix &&
              int.tryParse(seg[1]) != null) {
            continue;
          }
          add(category, chip.text);
        }
        break;
      }
      final List<Element> spans = scope
          .querySelectorAll('[class*="tag"], [class*="chip"], [class*="badge"]')
          .where((c) => c != el)
          .toList();
      if (spans.isNotEmpty) {
        for (final Element chip in spans) {
          add(category, chip.text);
        }
        break;
      }
    }
  }
  for (final Element a in doc.querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(
      Uri.parse(config.base).resolve(a.attributes['href'] ?? '').toString(),
    );
    if (uri == null || !isMyGalleryHost(uri.host)) continue;
    final List<String> seg = uri.pathSegments
        .where((e) => e.isNotEmpty)
        .toList();
    final String name = a.text.trim();
    if (name.isEmpty) continue;
    if (seg.length == 3 && seg.first == config.prefix && seg[1] == 'category') {
      add('general', name);
    } else if (seg.contains('artist') || seg.contains('artists')) {
      add('artist', name);
    } else if (seg.contains('parody') || seg.contains('parodies')) {
      add('copyright', name);
    } else if (seg.contains('group') || seg.contains('groups')) {
      add('contributor', name);
    } else if (seg.contains('character') || seg.contains('characters')) {
      add('character', name);
    } else if (seg.contains('tag') ||
        seg.contains('tags') ||
        uri.queryParameters.keys.any((k) => k.startsWith('tags'))) {
      add('general', name);
    }
  }
  return out;
}

/// §1051: clicking any detail tag (category, artist,
/// parody, group) sends `tag:<name>` (§1048), never
/// the bare word, which title-matches on the site.
String myGalleryTagSearchTag(String category, String tag) =>
    'tag:${tag.trim().replaceAll(' ', '_')}';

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
  title = myGalleryCleanTitle(
    title.replaceAll(RegExp(r'\s*[–-]\s*(Hentai.*|My .*Gallery).*$'), ''),
  );
  final Map<String, List<String>> tagGroups = parseMyGalleryDetailTags(
    html,
    host,
  );
  final List<String> tags = tagGroups['general'] ?? const [];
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
        tags: tagGroups,
        uploaderId: 0,
        uploaderName: tagGroups['artist']?.firstOrNull,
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
    tagGroups: tagGroups,
    artist: tagGroups['artist']?.firstOrNull,
    children: [for (final Post p in pages) p.id],
    favCount: favCount,
  );
  return (post: post, pages: pages);
}

bool _looksLikeWall(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('cf-challenge') ||
      lower.contains('checking your browser') ||
      lower.contains('attention required') ||
      lower.contains('verify you are human');
}

/// §1296 (Okami 2026-12-31 12:26 CST, PC Manga
/// build §1276–§1285: «myhentaigallery sigue sin
/// funcionar bien… comparalo con
/// mymangagallery»): both sisters share this one
/// engine (config = base+prefix only); the split
/// is the wall — MyMangaGallery loads over Dio,
/// MyHentaiGallery answers Dio 403 (§1162 log)
/// and falls to the hidden leg, which still
/// seeded the full saved jar including the
/// sign-in-minted cf_clearance that §1285/§1290
/// proved answers a fresh bot check in a hidden
/// window (Sheezy/Tumblr/Weasyl swept, this
/// family was not). Seed without transport on
/// every hidden leg; navigation mints its own
/// clearance, session+storage intact. The plain
/// reader also accepted any non-wall shell as
/// usable, parsing to a false empty instead of
/// falling to the script runner: only real
/// content (work/category links, page images,
/// favourites/following sections) counts.
bool myGalleryHtmlHasContent(String html, String prefix) =>
    RegExp('/$prefix/[0-9]+').hasMatch(html) ||
    html.contains('/tag/category') ||
    html.contains('/$prefix/category/') ||
    (html.contains('/images/') &&
        (html.contains('/thumbnail/') || html.contains('/original/'))) ||
    html.contains('id="favorites"') ||
    html.contains("id='favorites'") ||
    RegExp(
      r'/user/(?!following|followers|login|register)[^/"<]+',
    ).hasMatch(html);

/// §1162 (Okami 2026-12-29 18:43 CST, Android build
/// §1157–§1161): MyHentaiGallery Home died on the Dio
/// Cloudflare wall with only Retry/Sign in — this
/// family never had the hidden-session read leg its
/// sisters got (§1144/§1145/§1149/§1150/§1152), so a
/// clearance the replayed jar no longer passes was
/// final even though the embedded profile can solve
/// the challenge. A hidden answer only counts as a
/// real page, never the wall itself.
bool myGalleryHtmlUsable(String html) =>
    html.trim().isNotEmpty && !_looksLikeWall(html);

/// §1242 (Okami 2026-12-30 16:40 CST, PC Manga
/// build §1190–§1221: «Ahora da error
/// myhentaigallery», Failed 403): the plain reader
/// answers with the committed document, which on
/// PC can still be the Cloudflare interstitial
/// before it clears — usable=false, final. The
/// script runner waits in the seeded page until
/// real work/category links paint (wall markers
/// keep it waiting), then hands back outerHTML
/// for the Dart parser. Shape §1207/§1236.
String myGalleryReadScript(String prefix) =>
    '''
(function(){
  var deadline = Date.now() + 22000;
  var poll = function(){
    var html = document.documentElement ? document.documentElement.outerHTML : '';
    var body = (document.body && document.body.innerText || '').toLowerCase();
    var wall = /just a moment|checking your browser|verify you are human|cf-challenge|attention required/.test(body + ' ' + html.toLowerCase());
    var cards = new RegExp('/$prefix/[0-9]+').test(html) ||
      /\\/tag\\/category|\\/$prefix\\/category\\/[0-9]+/.test(html) ||
      (html.indexOf('/images/') !== -1 &&
        (html.indexOf('/thumbnail/') !== -1 ||
         html.indexOf('/original/') !== -1)) ||
      html.indexOf('id="favorites"') !== -1;
    if (cards && !wall) {
      post(JSON.stringify({outcome: 'ok', html: html})); return;
    }
    if (Date.now() > deadline) {
      post(JSON.stringify({outcome: wall ? 'wall' : 'empty', html: html}));
      return;
    }
    setTimeout(poll, 700);
  };
  poll();
})();
''';

/// §1261 (Okami 2026-12-30 19:39 CST, PC Manga
/// build §1222–§1250: «No carga
/// myhentaigallery», Home skeleton): the §1242
/// plain reader leg had no bound at all — serial
/// queue + navigation + challenge could hang it
/// forever before the 35 s script leg even
/// started, so Home never reached results or the
/// honest walled error. Bound reader and runner
/// like Weasyl §1258 / FurAffinity §1251;
/// timeout is unusable, session never deleted.
const Duration myGalleryReaderTimeout = Duration(seconds: 12);

/// §1306 (Okami 2026-12-31 13:36 CST, PC build
/// §1286–§1299 log: «Aun da error my hentai
/// gallery», Dio profile 403, hidden favorites
/// failed-timeout attempt=1 seeded=4): the caller
/// bounds (runner 35 s, favourites 25 s) were
/// shorter than the desktop hidden leg itself —
/// readiness polls up to ~30 s past the wall
/// before the script (12–22 s deadline) even
/// starts. The timeout abandoned attempt 0 while
/// it kept the serial hidden queue, so attempt 1
/// queued behind a leg nobody awaited and died
/// on its own bound without running. Bounds now
/// cover readiness + script deadline; a wall
/// that never clears throws from readiness and
/// the full-jar retry actually runs.
const Duration myGalleryRunnerTimeout = Duration(seconds: 55);
// §1307: +5 s slack for create/seed/launch around
// readiness (~30 s) + script deadline (12 s), so
// the caller never abandons attempt 0 in the
// per-host queue for attempt 1 to die behind.
const Duration myGalleryFavoritesRunnerTimeout = Duration(seconds: 50);

// §1354 (Okami 2027-01-01 02:36 CST, Android
// build §1344–§1351 log: Home ok posts=23 both
// sisters, MyHentaiGallery Dio /gpage/1 and
// profile 403, hidden favorites failed-timeout
// seeded=3 storage=0, listing hidden unusable
// attempts=1): no MyGallery leg ever passed its
// bound to the executor (§1339 class), so the
// executor's hardcoded 40 s — not the 50/55 s
// named here — killed Favorites before its
// script poll could answer, and the caller bound
// started at enqueue, so queue time behind the
// listing legs ate it too. The executor now
// receives the named bound as its total budget
// (mobile total-budget fix in philomena_web),
// and the caller waits executor + queue slack,
// never abandoning a leg still queued/running.
const Duration myGalleryQueueSlack = Duration(seconds: 15);

/// §1311 (Okami 2026-12-31 14:47 CST, PC build
/// §1300–§1309 log: Dio GET `/gpage/1` on
/// myhentaigallery.com 403, `MyGallery leg
/// outcome=error status=403`): that Dio 403 is the
/// known §1162 wall, but the generic hidden leg it
/// falls to (Home/search/detail/categories/random/
/// follows) still seeded stripped-only and never
/// retried — the §1286 Tumblr twin §1297 swept for
/// Favorites only, leaving the listing leg behind.
/// If the headless window cannot mint a fresh
/// clearance, stripped-only dies on the
/// interstitial and Home stays Failed. Session/
/// storage-only first (§1296 intact), one full-jar
/// retry only when transport cookies were stripped.
List<Map<String, String>> myGalleryHiddenSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  return [stripped, if (full.length != stripped.length) full];
}

// §1404 (Okami 2027-01-01 15:32 CST, Android
// build §1376–§1394: Cloudflare 403 capture,
// Dio /gpage/1 403 twice ~2 s apart, no hidden
// lines in excerpt, Failed ~2 min later):
// §1387 warm retry went compiled, but two
// identical listing legs each spawned their own
// reader+runner+warm chain on the one serial
// hidden queue, and the reader caller bound
// (12 s) abandoned an executor leg budgeted
// 30 s, poisoning the queue for the runner
// behind it (class §1306/§1354). Concurrent
// identical plain reads coalesce into one
// hidden run; the runner script (navigate +
// wall/content poll) supersets the plain
// reader, so the reader only runs when no
// runner exists. Custom scripts never coalesce.
final Map<String, Future<String?>> _myGalleryHiddenInFlight = {};

Future<String?> myGalleryHiddenDocument(
  String host,
  String url, {
  Map<String, String>? sessionHeaders,
  Duration readerTimeout = myGalleryReaderTimeout,
  Duration runnerTimeout = myGalleryRunnerTimeout,
  String? script,
}) {
  if (script != null) {
    return _myGalleryHiddenDocumentOnce(
      host,
      url,
      sessionHeaders: sessionHeaders,
      readerTimeout: readerTimeout,
      runnerTimeout: runnerTimeout,
      script: script,
    );
  }
  final String key = '${myGalleryConfig(host).base}|$url';
  final Future<String?>? inFlight = _myGalleryHiddenInFlight[key];
  if (inFlight != null) {
    _logger.info(
      'MyGallery leg=hidden outcome=coalesced '
      'host=${myGalleryConfig(host).name}',
    );
    return inFlight;
  }
  final Future<String?> run = _myGalleryHiddenDocumentOnce(
    host,
    url,
    sessionHeaders: sessionHeaders,
    readerTimeout: readerTimeout,
    runnerTimeout: runnerTimeout,
  );
  _myGalleryHiddenInFlight[key] = run;
  return run.whenComplete(() {
    if (identical(_myGalleryHiddenInFlight[key], run)) {
      _myGalleryHiddenInFlight.remove(key);
    }
  });
}

Future<String?> _myGalleryHiddenDocumentOnce(
  String host,
  String url, {
  Map<String, String>? sessionHeaders,
  Duration readerTimeout = myGalleryReaderTimeout,
  Duration runnerTimeout = myGalleryRunnerTimeout,
  String? script,
}) async {
  final config = myGalleryConfig(host);
  if (!url.startsWith(config.base)) return null;
  // §1215 (Okami 2026-12-30 13:40 CST, PC Manga:
  // «myhentaigallery no funciona el like»): the
  // §1162 hidden read leg ran unseeded, so on PC
  // it could solve the wall as guest while the
  // signed-in surfaces (like/Favorites) died.
  // Seed cookies + Web Storage like §1181.
  // §1311: reader+runner run per seed attempt
  // (stripped first, full jar once on failure,
  // shape §1305 Sheezy).
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final Map<String, String> seedStorage = customHostWebStorageRawEntries(
    sessionHeaders,
  );
  final List<Map<String, String>> attempts = myGalleryHiddenSeedAttempts(
    sessionHeaders,
  );
  Object? runnerError;
  StackTrace? runnerStack;
  // §1387 (Okami 2027-01-01 13:49 CST, Android
  // build §1352–§1375 log: Dio /gpage/1 403,
  // hidden unusable attempt=0 seeded=3 ~82 s
  // later, attempts=1, SessionDetect ready after
  // reconnect yet Dio 403 again): seeded=3 has
  // no transport cookie to strip, so §1311 seed
  // variants collapse to ONE attempt and the
  // listing leg never got the warm retry
  // Favorites got in §1354 — first hidden
  // navigation mints clearance second rides.
  // Reader 12 s + runner bound 70 s burned in
  // full, no kind naming wall/empty/timeout.
  // One warm runner-only retry, plain listing
  // read only (custom scripts never re-run).
  String lastKind = 'none';
  final Stopwatch watch = Stopwatch()..start();
  for (int attempt = 0; attempt <= attempts.length; attempt++) {
    final bool warm = attempt == attempts.length;
    if (warm && (script != null || runner == null)) break;
    final Map<String, String> seedCookies =
        attempts[warm ? attempts.length - 1 : attempt];
    // §1404: runner supersets reader (above).
    if (reader != null && runner == null && !warm) {
      try {
        final String html = await reader(
          host: config.base,
          url: url,
          seedCookies: seedCookies,
          seedWebStorage: seedStorage,
        ).timeout(readerTimeout);
        lastKind = _looksLikeWall(html) ? 'reader-wall' : 'reader-empty';
        if (myGalleryHtmlUsable(html) &&
            myGalleryHtmlHasContent(html, config.prefix)) {
          _logger.info(
            'MyGallery leg=hidden outcome=ok attempt=$attempt '
            'host=${config.name} seeded=${seedCookies.length} '
            'storage=${seedStorage.length}',
          );
          return html;
        }
      } on Object catch (error) {
        lastKind = hiddenSessionFailureOutcome(error);
        // §1242: a reader throw (headless bridge,
        // §1223 family) is not final — script leg.
      }
    }
    if (runner != null) {
      try {
        final String text = await runner(
          pageUrl: url,
          script: script ?? myGalleryReadScript(config.prefix),
          // §1354: named bound reaches the executor.
          timeout: runnerTimeout,
          seedCookies: seedCookies,
          seedWebStorage: seedStorage,
        ).timeout(runnerTimeout + myGalleryQueueSlack);
        final Object? decoded = jsonDecode(text);
        final String html = decoded is Map ? '${decoded['html'] ?? ''}' : '';
        // §1242 log amendment: the script deadline can
        // hand back a shell/login document with
        // outcome=empty; usable-only would parse that as
        // a false empty listing. Only its ok outcome
        // (real links painted, no wall) counts.
        final bool ok = decoded is Map && decoded['outcome'] == 'ok';
        if (!ok) {
          lastKind = 'script-${decoded is Map ? decoded['outcome'] : 'bad'}';
        }
        if (ok && myGalleryHtmlUsable(html)) {
          _logger.info(
            'MyGallery leg=hidden outcome=ok attempt=$attempt '
            'host=${config.name} seeded=${seedCookies.length} '
            'storage=${seedStorage.length}',
          );
          return html;
        }
      } on Object catch (error, stack) {
        runnerError = error;
        runnerStack = stack;
        lastKind = hiddenSessionFailureOutcome(error);
      }
    }
    _logger.info(
      'MyGallery leg=hidden outcome=unusable attempt=$attempt '
      'kind=$lastKind ms=${watch.elapsedMilliseconds} '
      'host=${config.name} seeded=${seedCookies.length} '
      'storage=${seedStorage.length}',
    );
  }
  if (reader == null && runnerError != null) {
    Error.throwWithStackTrace(runnerError, runnerStack!);
  }
  return null;
}

String myGalleryWalledError(String host, {int? status}) =>
    '${myGalleryConfig(host).name} respondió con '
    'comprobación de Cloudflare'
    '${status == null ? '' : ' (HTTP $status)'}. '
    'Tu sesión guardada no se borró; reconecta la '
    'sesión web en Editar cuenta y confirma con la '
    'palomita, luego reintenta.';

Future<String?> _hiddenLeg(
  String host,
  String url, {
  Map<String, String>? sessionHeaders,
}) async {
  try {
    final String? hidden = await myGalleryHiddenDocument(
      host,
      url,
      sessionHeaders: sessionHeaders,
    );
    _logger.info(
      'MyGallery leg=hidden '
      'outcome=${hidden != null
          ? 'ok'
          : websiteDocumentReader == null && websitePageScriptRunner == null
          ? 'no-reader'
          : 'unusable'} '
      'host=${myGalleryConfig(host).name} '
      'attempts=${myGalleryHiddenSeedAttempts(sessionHeaders).length} '
      'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
    );
    return hidden;
  } on Object catch (error) {
    _logger.info(
      'MyGallery leg=hidden '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'host=${myGalleryConfig(host).name} '
      'attempts=${myGalleryHiddenSeedAttempts(sessionHeaders).length} '
      'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
    );
    return null;
  }
}

Future<String> _fetchHtml(
  Dio dio,
  String host,
  String url, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
  bool hiddenFallback = true,
}) async {
  final config = myGalleryConfig(host);
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          // §1311 HAR enmienda (Okami 2026-12-31
          // 14:53 CST, home/hot HARs): the browser
          // loads these HTML listings as a plain
          // navigation (200 signed, 23 cards) while
          // the app Dio leg answered 403 wearing
          // XHR headers (Accept json + Origin +
          // X-Requested-With) no navigation sends.
          // HTML reads go navigation-shaped; the
          // JSON suggestion/toggle legs keep XHR.
          'Accept':
              'text/html,application/xhtml+xml,'
              'application/xml;q=0.9,*/*;q=0.8',
          'Referer': '${config.base}/',
        },
      ),
      cancelToken: cancelToken,
    );
    final String html = response.data?.toString() ?? '';
    if (_looksLikeWall(html)) {
      if (!hiddenFallback) {
        throw MyGalleryException(myGalleryWalledError(host));
      }
      final String? hidden = await _hiddenLeg(
        host,
        url,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null) return hidden;
      throw MyGalleryException(myGalleryWalledError(host));
    }
    return html;
  } on DioException catch (e) {
    // §1311: name the sister — the /gpage/1 403 log
    // line carried no host, only the Dio line did.
    _logger.info(
      'MyGallery leg outcome=error status=${e.response?.statusCode} '
      'host=${config.name}',
    );
    if (e.response?.statusCode == 403 || e.response?.statusCode == 503) {
      if (!hiddenFallback) {
        throw MyGalleryException(
          myGalleryWalledError(host, status: e.response?.statusCode),
        );
      }
      final String? hidden = await _hiddenLeg(
        host,
        url,
        sessionHeaders: sessionHeaders,
      );
      if (hidden != null) return hidden;
      throw MyGalleryException(
        myGalleryWalledError(host, status: e.response?.statusCode),
      );
    }
    rethrow;
  }
}

/// Listing route: empty = Home `/gpage/<n>`,
/// `order:score` = Hot `/favorites/<n>` (Most
/// Favorited, §1311 HAR enmienda 2026-12-31:
/// hot HAR is that route page 3, signed 200,
/// 23 cards, pagination `/favorites/<n>` — it
/// is the site ranking, never the account
/// favourites profile tab), `category:<id>` =
/// its category listing, `tag:<name>` resolved
/// by the caller to a category id, plain words
/// = site search. Hot with other filters keeps
/// the search route; the ranking page takes no
/// query in the HAR.
String myGalleryListUrl(String host, String tags, int page) {
  final config = myGalleryConfig(host);
  final int p = page < 1 ? 1 : page;
  final List<String> rawWords = tags
      .trim()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final bool hot = rawWords.any(
    (w) => const {
      'order:score',
      'order:favcount',
      'order:rank',
      'order:hot',
    }.contains(w.toLowerCase()),
  );
  final bool onlyOrder = rawWords.every(
    (w) => w.toLowerCase().startsWith('order:'),
  );
  if (hot && onlyOrder) return '${config.base}/favorites/$p';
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
  }
  // §1048: resolved `tag:` filters ride as
  // `tags[0]=<id>&tags[1]=<id>` (verified live: two
  // filters intersect), and plain words beside them
  // stay the title `query=` the site combines.
  final List<int> tagIds = [
    for (final String word in words)
      if (word.toLowerCase().startsWith('tagid:'))
        if (int.tryParse(word.substring('tagid:'.length)) case final int id) id,
  ];
  final List<String> text = [
    for (final String word in words)
      if (!word.contains(':') && !word.startsWith('-'))
        word.replaceAll('_', ' '),
  ];
  if (tagIds.isEmpty && text.isEmpty) return '${config.base}/gpage/$p';
  final List<String> params = [
    for (int i = 0; i < tagIds.length; i++) 'tags%5B$i%5D=${tagIds[i]}',
    if (text.isNotEmpty) 'query=${Uri.encodeQueryComponent(text.join(' '))}',
  ];
  return '${config.base}/search/$p?${params.join('&')}';
}

/// A query naming a prohibited tag never navigates.
bool myGalleryQueryProhibited(String tags) {
  // §1048: quoted `tag:"loli"` counts too.
  if (myGalleryTagTerms(tags).any(isProhibitedTag)) return true;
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
  Map<String, String>? sessionHeaders,
}) async {
  final config = myGalleryConfig(host);
  final List<({int id, String name})>? cached = _categoriesCache[config.base];
  if (cached != null) return cached;
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/tag/category',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final List<({int id, String name})> categories = parseMyGalleryCategories(
    html,
    host,
  );
  _categoriesCache[config.base] = categories;
  _logger.info('MyGallery leg outcome=categories posts=${categories.length}');
  return categories;
}

/// Exact site filter (artist/category/group/parody)
/// from the unified-search suggestions endpoint
/// `/tags?suggest=1&term=` (verified live §1047:
/// `furry` → category 41). Plain `query=` search is
/// title-only on the site, so a category word like
/// `furry` returns no posts until it is sent as the
/// `tags[0]=<id>` filter the site's own search box
/// builds. Only an exact name match counts, and a
/// prohibited name never resolves.
int? parseMyGalleryExactFilterId(String body, String term) {
  final String wanted = term.trim().replaceAll('_', ' ').toLowerCase();
  if (wanted.isEmpty || isProhibitedTag(wanted)) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object {
    return null;
  }
  if (decoded is! List) return null;
  // §1048: a category can carry alias segments
  // (`Lesbian | Yuri | Girls Only`, id 61 live), so
  // `tag:yuri` matches its segment; an exact whole
  // name and a category still win over an alias or
  // another filter type naming the same word.
  int? aliasId;
  for (final Object? item in decoded) {
    if (item is! Map) continue;
    final String text = '${item['text'] ?? ''}'.trim().toLowerCase();
    final String type = '${item['type'] ?? ''}'.trim().toLowerCase();
    if (!{'artist', 'category', 'group', 'parody'}.contains(type)) continue;
    final int? id = item['id'] is num
        ? (item['id'] as num).toInt()
        : int.tryParse('${item['id']}');
    if (id == null) continue;
    if (text == wanted) {
      if (type == 'category') return id;
      aliasId ??= id;
    } else if (text.split('|').map((s) => s.trim()).contains(wanted)) {
      if (type == 'category') return id;
      aliasId ??= id;
    }
  }
  return aliasId;
}

/// §1048 `tag:<name>` terms (Okami 2026-12-25 21:39
/// CST): plain words search the title on the site,
/// so a tag search is spelled `tag:<tagname>` —
/// quoted for spaces (`tag:"monster girl"`) or with
/// underscores (`tag:monster_girl`). Clicking a tag
/// in the detail sends this form, never the bare
/// word that title-matches.
List<String> myGalleryTagTerms(String tags) {
  final List<String> terms = [];
  final RegExp pattern = RegExp(
    r'''(?:^|\s)(?:tag|etiqueta|categoria|category):(?:"([^"]+)"|'([^']+)'|([^\s]+))''',
    caseSensitive: false,
  );
  for (final RegExpMatch match in pattern.allMatches(tags)) {
    final String term = (match.group(1) ?? match.group(2) ?? match.group(3)!)
        .replaceAll('_', ' ')
        .trim()
        .toLowerCase();
    // `category:<id>` is the numeric listing route,
    // not a tag name to resolve.
    if (term.isEmpty || int.tryParse(term) != null) continue;
    if (!terms.contains(term)) terms.add(term);
  }
  return terms;
}

/// §1048 tag suggestions while typing (Okami
/// 2026-12-25 21:41 CST): the site's own unified
/// search endpoint `/tags?suggest=1&term=` — the
/// only real route, never invented. Each row
/// becomes the `tag:<name>` form to insert; an
/// alias category (`Lesbian | Yuri | Girls Only`)
/// suggests the segment the user typed (`tag:yuri`).
/// Prohibited names never suggest.
List<String> parseMyGalleryTagSuggestions(String body, String term) {
  final String wanted = term.trim().replaceAll('_', ' ').toLowerCase();
  if (wanted.length < 2 || isProhibitedTag(wanted)) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object {
    return const [];
  }
  if (decoded is! List) return const [];
  final List<String> suggestions = [];
  for (final Object? item in decoded) {
    if (item is! Map) continue;
    final String text = '${item['text'] ?? ''}'.trim();
    final String type = '${item['type'] ?? ''}'.trim().toLowerCase();
    if (text.isEmpty ||
        !{'artist', 'category', 'group', 'parody'}.contains(type)) {
      continue;
    }
    if (isProhibitedTag(text)) continue;
    final List<String> segments = text
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    String? segment;
    for (final String s in segments) {
      if (s.toLowerCase().startsWith(wanted)) {
        segment = s;
        break;
      }
    }
    final String name = segment ?? text;
    if (isProhibitedTag(name)) continue;
    final String insert = 'tag:${name.toLowerCase().replaceAll(' ', '_')}';
    if (!suggestions.contains(insert)) suggestions.add(insert);
  }
  return suggestions;
}

Future<List<String>> myGalleryTagSuggestions(
  Dio dio,
  String host,
  String term, {
  CancelToken? cancelToken,
}) async {
  final config = myGalleryConfig(host);
  try {
    final Response<dynamic> response = await dio.get<dynamic>(
      '${config.base}/tags',
      queryParameters: {'suggest': '1', 'term': term},
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Referer': '${config.base}/',
          'Origin': config.base,
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
      cancelToken: cancelToken,
    );
    final List<String> suggestions = parseMyGalleryTagSuggestions(
      response.data?.toString() ?? '',
      term,
    );
    _logger.info(
      'MyGallery leg outcome=tag-suggest '
      'posts=${suggestions.length}',
    );
    return suggestions;
  } on Object {
    return const [];
  }
}

/// §1243 (Okami 2026-12-30 16:42 CST, «en
/// mymangagallery marca que yo subi cosas que yo
/// no subi»): profile Uploads asks
/// `uploader:<account>`, which the listing URL
/// builder dropped as a colon word, so the query
/// fell through to Home `/gpage/<n>` and the
/// profile showed the site's latest works as the
/// account's own uploads. No account-uploads
/// route is HAR-proven for this family, so
/// `uploader:`/`user:` (and `fav:<other>`, the
/// profile Favorites twin) are an honest empty,
/// never Home in disguise. `artist:<name>` is
/// the site's real artist filter and resolves
/// like `tag:` below.
bool myGalleryHasUnprovenAccountTerm(String tags) =>
    RegExp(
      r'(?:^|\s)(?:uploader|user):\S+',
      caseSensitive: false,
    ).hasMatch(tags) ||
    RegExp(
      r'(?:^|\s)fav:(?!me(?:\s|$))\S+',
      caseSensitive: false,
    ).hasMatch(tags);

List<String> myGalleryArtistTerms(String tags) {
  final List<String> terms = [];
  final RegExp pattern = RegExp(
    r'''(?:^|\s)artist:(?:"([^"]+)"|'([^']+)'|([^\s]+))''',
    caseSensitive: false,
  );
  for (final RegExpMatch match in pattern.allMatches(tags)) {
    final String term = (match.group(1) ?? match.group(2) ?? match.group(3)!)
        .replaceAll('_', ' ')
        .trim()
        .toLowerCase();
    if (term.isNotEmpty && !terms.contains(term)) terms.add(term);
  }
  return terms;
}

String _stripMyGalleryTagTerms(String tags) => tags
    .replaceAllMapped(
      RegExp(
        r'''(?:^|\s)(?:tag|etiqueta|categoria|category|artist):(?:"[^"]+"|'[^']+'|[^\s]+)''',
        caseSensitive: false,
      ),
      // Keep the numeric `category:<id>` listing route.
      (match) =>
          RegExp(r'category:\d+$', caseSensitive: false).hasMatch(match[0]!)
          ? match[0]!
          : ' ',
    )
    .trim();

/// §1048: resolve one `tag:<name>` to the site
/// filter id its unified search submits
/// (`tags[n]=<id>`): suggestions first (exact or
/// alias segment), category taxonomy as fallback
/// when suggestions are walled. Never guessed.
Future<int?> _myGalleryResolveTagId(
  Dio dio,
  String host,
  String term, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  if (isProhibitedTag(term)) return null;
  try {
    final config = myGalleryConfig(host);
    final Response<dynamic> response = await dio.get<dynamic>(
      '${config.base}/tags',
      queryParameters: {'suggest': '1', 'term': term},
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Referer': '${config.base}/',
          'Origin': config.base,
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
      cancelToken: cancelToken,
    );
    final int? id = parseMyGalleryExactFilterId(
      response.data?.toString() ?? '',
      term,
    );
    if (id != null) return id;
  } on Object {
    // Suggestions walled: taxonomy below.
  }
  try {
    for (final category in await myGalleryCategories(
      dio,
      host,
      cancelToken: cancelToken,
      sessionHeaders: sessionHeaders,
    )) {
      final String name = category.name.toLowerCase();
      if (name == term || name.split('|').map((s) => s.trim()).contains(term)) {
        return category.id;
      }
    }
  } on Object {
    return null;
  }
  return null;
}

/// §1297 (Okami 2026-12-31 12:28 CST, PC Manga
/// build §1276–§1285: «los favoritos de
/// mymangagallery aun no cargan… me sale la
/// ventana para reconectar sesión pero mi sesión
/// si esta guardada»): the error text was the
/// runner-throw branch. Two compounding causes:
/// the Dio leg's wall fallback ran a nested
/// hidden leg (reader+runner, up to ~47 s)
/// inside its own 8 s timeout — the timeout
/// abandoned it but it kept the serial hidden
/// queue, so the favourites runner queued
/// behind it and died on its 35 s bound; and
/// §1296 seed-without-transport can leave a
/// headless window unable to mint fresh
/// clearance (Tumblr §1286 twin). Favourites
/// Dio no longer nests a hidden leg, and the
/// runner retries once with the full saved jar
/// on throw/non-ok, session never deleted.
/// Log amendment (2026-12-31 12:28 CST): Dio
/// empty/profile-tab posts=0 with session
/// stored, hidden died in ~160 ms SyntaxError
/// Invalid regular expression missing ) — the
/// favourites script regex escapes were eaten
/// by the Dart string (single backslash), so
/// WebKit never ran it. Escapes doubled.
// §1311: one shared seed-attempt helper for every
// hidden leg in the family (listing/follows/like
// swept to the §1297 favourites shape).
List<Map<String, String>> myGalleryFavoritesSeedAttempts(
  Map<String, String>? headers,
) => myGalleryHiddenSeedAttempts(headers);

Future<List<Post>> myGallerySearch(
  Dio dio,
  String host, {
  String tags = '',
  int page = 1,
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
  String? username,
}) async {
  // §1215: account favourites. No favourites route
  // was ever HAR-proven for this family and
  // `fav:me` used to fall through to Home; follow
  // the favourites link the site's own nav serves
  // in the seeded hidden page, never a guessed
  // URL and never the generic route.
  // §1311 HAR enmienda (Okami 2026-12-31 14:53 CST,
  // myhentaigallery-following.har): GET
  // /user/following served 200 signed as a works
  // feed («Latest comics», comic-inner cards to
  // /a/<id>), with no followed-artist profile
  // links beyond the own account. So the page is
  // a posts feed, never an artist list; read it
  // as posts here. The Follows artist page keeps
  // the artist-link parser for a list-shaped
  // page and no longer false-empties on this one.
  if (tags.trim() == 'following:me') {
    if (page > 1) return const [];
    final config = myGalleryConfig(host);
    final String html = await _fetchHtml(
      dio,
      host,
      myGalleryFollowingUrl(config.base),
      cancelToken: cancelToken,
      sessionHeaders: sessionHeaders,
    );
    final List<Post> posts = parseMyGalleryList(html, host);
    _logger.info(
      'MyGallery leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
      'following=true host=${config.name} posts=${posts.length}',
    );
    return posts;
  }
  if (tags.trim() == 'fav:me') {
    // §1311 HAR: profile/N pagination (above), so
    // page > 1 reads that profile page instead of
    // the old honest-empty cap.
    final config = myGalleryConfig(host);
    // §1262 (Okami 2026-12-30 19:41 CST, PC Manga
    // build §1222–§1250: «mymangagallery si carga
    // pero sus favoritos no», Favorites skeleton):
    // Favorites only ran the hidden script runner
    // whose 22 s link poll + 15 s fetch could
    // outlive its own 35 s bound behind the serial
    // queue, while Home already loads over Dio.
    // Dio leg first: read the home the session
    // already loads, follow the favourites link
    // its nav serves (never guessed, never the
    // /modify/ toggle), parse that page. The
    // seeded runner stays as wall fallback.
    String? favUrl = myGalleryFavoritesProfileUrl(
      config.base,
      username,
      page: page,
    );
    try {
      if (favUrl == null) {
        final String home = await _fetchHtml(
          dio,
          host,
          '${config.base}/',
          cancelToken: cancelToken,
          sessionHeaders: sessionHeaders,
          hiddenFallback: false,
        );
        favUrl = myGalleryFavoritesLink(home, config.base);
      }
      if (favUrl != null) {
        final String favHtml = await _fetchHtml(
          dio,
          host,
          favUrl,
          cancelToken: cancelToken,
          sessionHeaders: sessionHeaders,
          hiddenFallback: false,
        ).timeout(const Duration(seconds: 8));
        final List<Post> posts = [
          for (final Post post in parseMyGalleryList(
            myGalleryFavoritesSection(favHtml),
            host,
          ))
            post.copyWith(isFavorited: true),
        ];
        final bool login =
            RegExp(
              r'sign in|log in|login',
              caseSensitive: false,
            ).hasMatch(favHtml) &&
            favHtml.toLowerCase().contains('type="password"');
        _logger.info(
          'MyGallery leg leg=dio '
          'outcome=${login
              ? 'login'
              : posts.isEmpty
              ? 'empty'
              : 'ok'} '
          'favorites=true host=${config.name} posts=${posts.length}',
        );
        // Profile tab may render favourites only
        // after JS activates #favorites; empty
        // server HTML falls to seeded runner on
        // that exact page, never honest-empty yet.
        if (!login && posts.isNotEmpty) return posts;
        if (!login && favUrl.contains('#favorites')) {
          _logger.info(
            'MyGallery leg leg=dio outcome=profile-tab '
            'favorites=true host=${config.name} posts=0',
          );
        } else if (!login)
          return posts;
      } else {
        _logger.info(
          'MyGallery leg leg=dio outcome=no-link favorites=true host=${config.name} posts=0',
        );
      }
    } on Object catch (error) {
      _logger.info(
        'MyGallery leg leg=dio '
        'outcome=${hiddenSessionFailureOutcome(error)} '
        'favorites=true host=${config.name} posts=0',
      );
    }
    final WebsitePageScriptRunner? favRunner = websitePageScriptRunner;
    if (favRunner == null) {
      throw MyGalleryException(
        'Los favoritos de ${config.name} necesitan '
        'la sesión web en la app. Reconéctala en '
        'Editar cuenta y reintenta.',
      );
    }
    final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
    final List<Map<String, String>> attempts = myGalleryFavoritesSeedAttempts(
      sessionHeaders,
    );
    String lastOutcome = 'error';
    // §1354: seeded=3 with no transport cookie to
    // strip meant ONE seed attempt — a timeout was
    // final, no warm retry, while the first
    // navigation may have minted the clearance in
    // the hidden cookie store (shape §1339). One
    // warm retry of the same seed after a timeout
    // on the last attempt, never a third.
    bool warmRetried = false;
    for (int attempt = 0; attempt < attempts.length; attempt++) {
      final Map<String, String> seed = attempts[attempt];
      final String text;
      try {
        text = await favRunner(
          // §1354: stand on Home (the page that loads,
          // posts=23 in the log) and fetch the HAR
          // profile same-origin from there, instead
          // of navigating straight to the profile
          // whose load tail/challenge burned the
          // whole bound before the script ran. The
          // script still follows the nav favourites
          // link when served; the profile URL is the
          // HAR-proven fallback, never guessed.
          pageUrl: '${config.base}/',
          script: myGalleryFavoritesScript(config.prefix, profileUrl: favUrl),
          // §1354: named bound reaches the executor.
          timeout: myGalleryFavoritesRunnerTimeout,
          seedCookies: seed,
          seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
        ).timeout(myGalleryFavoritesRunnerTimeout + myGalleryQueueSlack);
      } on Object catch (error) {
        lastOutcome = hiddenSessionFailureOutcome(error);
        _logger.info(
          'MyGallery leg leg=hidden '
          'outcome=$lastOutcome attempt=$attempt '
          'favorites=true host=${config.name} seeded=${seed.length} storage=$storage',
        );
        if (lastOutcome == 'failed-timeout' &&
            attempt == attempts.length - 1 &&
            !warmRetried) {
          warmRetried = true;
          attempts.add(seed);
        }
        continue;
      }
      final Object? decoded = jsonDecode(text);
      final String outcome = decoded is Map
          ? '${decoded['outcome'] ?? 'error'}'
          : 'error';
      final String favHtml = decoded is Map ? '${decoded['html'] ?? ''}' : '';
      final List<Post> posts = [
        for (final Post post in parseMyGalleryList(
          myGalleryFavoritesSection(favHtml),
          host,
        ))
          post.copyWith(isFavorited: true),
      ];
      _logger.info(
        'MyGallery leg leg=hidden outcome=$outcome attempt=$attempt '
        'favorites=true host=${config.name} posts=${posts.length} '
        'seeded=${seed.length} storage=$storage',
      );
      if (outcome == 'ok') return posts;
      // §1331: an empty attempt is not final while
      // a fuller seed attempt remains — the log's
      // stripped attempt=0 empty returned at once
      // and the full-jar retry never ran. Only the
      // last attempt's empty is honest-empty.
      if (outcome == 'empty' && attempt == attempts.length - 1) {
        return posts;
      }
      lastOutcome = outcome;
    }
    throw MyGalleryException(
      lastOutcome == 'no-link'
          ? '${config.name} no sirvió un enlace de '
                'favoritos en su navegación; un HAR '
                'sanitizado de abrir tus favoritos '
                'los desbloquearía. Tu sesión '
                'guardada no se borró.'
          : 'Los favoritos de ${config.name} no cargaron '
                'con tu sesión guardada; no se borró. Toca '
                'Try again o reconecta la sesión web en '
                'Editar cuenta y confirma con la palomita.',
    );
  }
  if (myGalleryHasUnprovenAccountTerm(tags)) {
    _logger.info('MyGallery leg outcome=account-unproven page=$page posts=0');
    return const [];
  }
  if (myGalleryQueryProhibited(tags)) {
    _logger.info('MyGallery leg outcome=blocked page=$page posts=0');
    return const [];
  }
  // §1048 (Okami 2026-12-25 21:39-21:40 CST): plain
  // words search the title (`query=`); a tag search
  // is `tag:<tagname>`, and clicking a tag sends
  // that form. Each `tag:` resolves to its real
  // site filter; one that cannot resolve is an
  // honest empty, never a title search in disguise.
  // This supersedes the §1047 plain-word filter
  // retry, which blurred exactly that distinction.
  final List<String> tagTerms = [
    ...myGalleryTagTerms(tags),
    ...myGalleryArtistTerms(tags),
  ];
  String query = tags;
  if (tagTerms.isNotEmpty) {
    final List<int> tagIds = [];
    for (final String term in tagTerms) {
      final int? id = await _myGalleryResolveTagId(
        dio,
        host,
        term,
        cancelToken: cancelToken,
        sessionHeaders: sessionHeaders,
      );
      if (id == null) {
        _logger.info(
          'MyGallery leg outcome=tag-unresolved '
          'page=$page posts=0',
        );
        return const [];
      }
      if (!tagIds.contains(id)) tagIds.add(id);
    }
    query = [
      for (final int id in tagIds) 'tagid:$id',
      _stripMyGalleryTagTerms(tags),
    ].join(' ').trim();
  }
  final String url = myGalleryListUrl(host, query, page);
  final String html = await _fetchHtml(
    dio,
    host,
    url,
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final List<Post> posts = parseMyGalleryList(html, host);
  _logger.info(
    'MyGallery leg outcome=${posts.isEmpty ? 'empty' : 'ok'} '
    'page=$page posts=${posts.length}'
    '${tagTerms.isEmpty ? '' : ' tagTerms=${tagTerms.length}'}',
  );
  return posts;
}

Future<({Post post, List<Post> pages})> myGalleryDetail(
  Dio dio,
  String host,
  int workId, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final config = myGalleryConfig(host);
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/${config.prefix}/$workId',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
  );
  final detail = parseMyGalleryDetail(html, host, workId);
  if (_prohibited(host, detail.post)) {
    throw UnsupportedError(prohibitedContentMessage);
  }
  _logger.info(
    'MyGallery leg outcome=detail pages=${detail.pages.length} '
    'tags=${detail.post.allTags.length}',
  );
  return detail;
}

/// Random work: `/gallery/random` redirects to a work
/// (HAR); follow it and read that detail.
Future<Post> myGalleryRandom(
  Dio dio,
  String host, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
}) async {
  final config = myGalleryConfig(host);
  final String html = await _fetchHtml(
    dio,
    host,
    '${config.base}/gallery/random',
    cancelToken: cancelToken,
    sessionHeaders: sessionHeaders,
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

/// §1262 enmienda (Okami 2026-12-30 19:41 CST):
/// favourites live on the account profile tab
/// `/user/<username>/profile#favorites` (shape
/// Okami named; username from saved identity,
/// never hardcoded). Fragment never reaches
/// server, so Dio reads profile and Dart keeps
/// only #favorites section; seeded runner opens
/// that exact page and activates tab.
String? myGalleryFavoritesProfileUrl(
  String base,
  String? username, {
  int page = 1,
}) {
  final String name = (username ?? '').trim();
  if (name.isEmpty || name.contains(RegExp(r'[\s/]'))) return null;
  // §1311 HAR enmienda (Okami 2026-12-31 14:53 CST,
  // myhentaigallery-favourites.har): favourites
  // paginate as profile pages — GET
  // /user/<name>/profile/2 served 200 signed with
  // #favorites server-rendered (100 cards) and a
  // pager to profile/25. Page 1 is the bare
  // profile; later pages carry the /N suffix.
  final String suffix = page > 1 ? '/$page' : '';
  return '$base/user/${Uri.encodeComponent(name)}/profile$suffix#favorites';
}

/// Only #favorites section when profile tabs are
/// server-rendered, so Uploads cards on same
/// profile never pass as favourites (§1243).
/// §1331 (Okami 2026-12-31 19:21 CST, PC build
/// §1310–§1321 log: Home hidden ok posts=23 and
/// like hidden ok, but Favorites hidden
/// outcome=empty attempt=0 posts=0 twice, ~13.8 s
/// each): the §1311 favourites HAR page shape is
/// a heading-only `<div id="favorites"
/// class="profile-favorites-heading">` whose
/// cards live in the FOLLOWING sibling
/// `.comic-listing`, never inside the section.
/// Reading section.innerHtml alone parsed the
/// heading as an honest empty, and the script
/// scope below polled that heading for its whole
/// 12 s deadline. Keep a card-bearing section
/// (tab-panel shape) as-is; a heading-only one
/// reads the first following sibling that carries
/// work links (the listing), stopping there so
/// pagination/Latest Comments never pollute.
/// §1332 (Okami 2026-12-31 19:23 CST, PC build
/// §1310–§1321 log: MyMangaGallery Dio
/// empty/profile-tab posts=0, hidden empty
/// attempt=0 seeded=3 twice ~13.5 s): same
/// heading-only shape on the sister (prefix z),
/// same 12 s script deadline burned on the
/// heading scope. The sibling read above covers
/// both prefixes; the scan now also stops at
/// profile chrome (uploads/comments/recommended)
/// so a truly empty favourites list never borrows
/// cards from a later sibling.
String myGalleryFavoritesSection(String html) {
  final Document doc = parse(html);
  final Element? section =
      doc.querySelector('#favorites') ?? doc.querySelector('#favourites');
  if (section == null) return html;
  final RegExp cardLink = RegExp(r'/(?:a|z)/[0-9]+');
  if (cardLink.hasMatch(section.innerHtml)) return section.innerHtml;
  final RegExp chrome = RegExp(
    r'latest comments|recommended|uploads|pagination',
    caseSensitive: false,
  );
  Element? sibling = section.nextElementSibling;
  while (sibling != null) {
    final String marker =
        '${sibling.className} ${sibling.id} '
        '${sibling.querySelector('h1,h2,h3')?.text ?? ''}';
    if (chrome.hasMatch(marker)) break;
    if (cardLink.hasMatch(sibling.outerHtml)) return sibling.outerHtml;
    sibling = sibling.nextElementSibling;
  }
  return section.innerHtml;
}

/// §1262: the favourites link the site's own nav
/// serves, resolved same-host; the /modify/
/// toggle and off-host links never count. Same
/// pattern as the §1244 script, for the Dio leg.
String? myGalleryFavoritesLink(String html, String base) {
  final Uri baseUri = Uri.parse(base);
  for (final Element a in parse(html).querySelectorAll('a[href]')) {
    final String href = (a.attributes['href'] ?? '').trim();
    final String lower = href.toLowerCase();
    if (href.isEmpty || lower.contains('/modify/')) continue;
    final String text = a.text.trim().toLowerCase();
    // §1354: Hot ranking /favorites/<n> (Most
    // Favorited, §1311) is never account favourites.
    if (RegExp(r'^/favorites/[0-9]').hasMatch(lower) ||
        text.contains('most favorited')) {
      continue;
    }
    final bool match =
        RegExp(
          r'[/\#](favorites?|favourites?|bookmarks?)(/|\?|#|$)',
        ).hasMatch(lower) ||
        RegExp(
          r'[?&](do|page|section)=(favorites?|favourites?|bookmarks?)\b',
        ).hasMatch(lower) ||
        RegExp(r'\b(my )?(favorites?|favourites?|bookmarks?)\b').hasMatch(text);
    if (!match) continue;
    final Uri resolved = baseUri.resolve(href);
    if (resolved.host == baseUri.host) return resolved.toString();
  }
  return null;
}

/// §1261/§1262 enmienda (Okami 2026-12-30
/// 19:43 CST): «Esos son mis follows» —
/// `/user/following` on MyHentaiGallery, same
/// shape on sister MyMangaGallery. Account page,
/// never guest, never a guessed variant.
String myGalleryFollowingUrl(String base) => '$base/user/following';

class MyGalleryFollow {
  const MyGalleryFollow({required this.username, this.avatarUrl});
  final String username;
  final String? avatarUrl;
}

/// Followed artists from `/user/following`: profile
/// links `/user/<name>[/profile]`, deduped, own
/// account and account chrome excluded.
List<MyGalleryFollow> parseMyGalleryFollowing(
  String html,
  String host, {
  String? exclude,
}) {
  final config = myGalleryConfig(host);
  final Uri base = Uri.parse(config.base);
  const Set<String> chrome = {
    'following',
    'followers',
    'favorites',
    'favourites',
    'profile',
    'login',
    'logout',
    'register',
    'settings',
    'notifications',
    'messages',
    'upload',
    'uploads',
  };
  final Map<String, MyGalleryFollow> found = {};
  for (final Element a in parse(html).querySelectorAll('a[href]')) {
    final Uri? uri = Uri.tryParse(a.attributes['href'] ?? '');
    if (uri == null) continue;
    final Uri resolved = base.resolveUri(uri);
    if (resolved.host != base.host) continue;
    final List<String> seg = resolved.pathSegments
        .where((e) => e.isNotEmpty)
        .toList();
    if (seg.length < 2 || seg.first != 'user') continue;
    if (seg.length > 2 && seg[2] != 'profile') continue;
    final String name = Uri.decodeComponent(seg[1]).trim();
    final String key = name.toLowerCase();
    if (name.isEmpty || chrome.contains(key)) continue;
    if (key == (exclude ?? '').trim().toLowerCase()) continue;
    final Element? img =
        a.querySelector('img') ?? a.parent?.querySelector('img');
    String? avatar = img?.attributes['src'] ?? img?.attributes['data-src'];
    if (avatar != null && avatar.isNotEmpty) {
      avatar = base.resolve(avatar).toString();
    } else {
      avatar = null;
    }
    final MyGalleryFollow? old = found[key];
    if (old == null || (old.avatarUrl == null && avatar != null)) {
      found[key] = MyGalleryFollow(username: name, avatarUrl: avatar);
    }
  }
  return found.values.toList();
}

String myGalleryFollowingScript() =>
    '(function(){'
    'var deadline = Date.now() + 12000;'
    'var poll = function(){'
    'var html = document.documentElement ? document.documentElement.outerHTML : "";'
    'var body = (document.body && document.body.innerText || "").toLowerCase();'
    'var wall = /just a moment|checking your browser|verify you are human|cf-challenge|attention required/.test(body + " " + html.toLowerCase());'
    'var login = /sign in|log in|login/.test(body) && html.toLowerCase().indexOf(\'type="password"\') !== -1;'
    r'var users = /\/user\/(?!following|followers|favorites|login|register|settings)[^\/\"<]+/.test(html);'
    // §1311 HAR: signed works feed (comic-inner
    // cards + /logout) is usable even with no
    // artist links; own-account link alone must
    // not pass as an artist list either.
    'var feed = html.indexOf("comic-inner") !== -1 && html.indexOf("/logout") !== -1;'
    'if ((users || feed) && !wall && !login) { post(JSON.stringify({outcome: "ok", html: html})); return; }'
    'if (Date.now() > deadline) { post(JSON.stringify({outcome: wall ? "wall" : login ? "login" : "empty", html: html})); return; }'
    'setTimeout(poll, 700);'
    '}; poll(); })();';

/// Dio first (Home already loads that way §1262),
/// seeded hidden page as wall/login fallback;
/// bounded, session never deleted.
Future<List<MyGalleryFollow>> myGalleryFollows(
  Dio dio,
  String host, {
  CancelToken? cancelToken,
  Map<String, String>? sessionHeaders,
  String? username,
}) async {
  final config = myGalleryConfig(host);
  final String url = myGalleryFollowingUrl(config.base);
  bool loginPage(String html) =>
      RegExp(r'sign in|log in|login', caseSensitive: false).hasMatch(html) &&
      html.toLowerCase().contains('type="password"');
  try {
    // §1311 sweep: the 8 s bound wrapped _fetchHtml's
    // nested hidden fallback, abandoning it in the
    // serial queue (§1297 class) before the explicit
    // hidden leg below queued behind it. Dio only
    // here; the seeded document leg follows.
    final String html = await _fetchHtml(
      dio,
      host,
      url,
      cancelToken: cancelToken,
      sessionHeaders: sessionHeaders,
      hiddenFallback: false,
    ).timeout(const Duration(seconds: 8));
    final List<MyGalleryFollow> follows = parseMyGalleryFollowing(
      html,
      host,
      exclude: username,
    );
    _logger.info(
      'MyGallery leg leg=dio '
      'outcome=${loginPage(html)
          ? 'login'
          : follows.isEmpty
          ? 'empty'
          : 'ok'} '
      'following=true follows=${follows.length} host=${config.name}',
    );
    if (!loginPage(html) && follows.isNotEmpty) return follows;
    // §1311 HAR: signed works feed with no artist
    // links is not an empty artist list; fall to
    // the hidden leg / honest outcome below
    // instead of returning a false empty. A
    // list-shaped page with no cards keeps the
    // old honest-empty return.
    if (!loginPage(html) &&
        html.toLowerCase().contains('following') &&
        !html.contains('comic-inner')) {
      return follows;
    }
  } on Object catch (error) {
    _logger.info(
      'MyGallery leg leg=dio '
      'outcome=${hiddenSessionFailureOutcome(error)} '
      'following=true follows=0 host=${config.name}',
    );
  }
  String? hidden;
  try {
    hidden = await myGalleryHiddenDocument(
      host,
      url,
      sessionHeaders: sessionHeaders,
      script: myGalleryFollowingScript(),
    );
  } on Object {
    hidden = null;
  }
  if (hidden != null && !loginPage(hidden)) {
    final List<MyGalleryFollow> follows = parseMyGalleryFollowing(
      hidden,
      host,
      exclude: username,
    );
    _logger.info(
      'MyGallery leg leg=hidden '
      'outcome=${follows.isEmpty && hidden.contains('comic-inner') ? 'feed' : 'ok'} '
      'following=true '
      'follows=${follows.length} host=${config.name} '
      'attempts=${myGalleryHiddenSeedAttempts(sessionHeaders).length} '
      'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
    );
    return follows;
  }
  _logger.info(
    'MyGallery leg leg=hidden outcome=unusable following=true '
    'follows=0 host=${config.name} '
    'attempts=${myGalleryHiddenSeedAttempts(sessionHeaders).length} '
    'storage=${customHostWebStorageRawEntries(sessionHeaders).length}',
  );
  throw MyGalleryException(
    'Tus follows de ${config.name} necesitan una '
    'sesión web viva; reconéctala en Editar cuenta '
    'y confirma con la palomita. Tu sesión guardada '
    'no se borró.',
  );
}

/// §1215: follow the favourites link the site's
/// own navigation serves (never a guessed route),
/// then hand back the rendered page for the Dart
/// card parser. Login wall is named, an empty
/// list is honest empty.
String myGalleryFavoritesScript(String prefix, {String? profileUrl}) =>
    '''
(function(){
  var deadline = Date.now() + 12000;
  var tabClicked = false;
  // §1354: HAR profile fallback fetched same-origin
  // from Home when the nav serves no favourites
  // link (see the standing-page note at the call).
  var profileUrl = ${jsonEncode(profileUrl)};
  // §1307 (Okami 2026-12-31 13:39 CST, PC build
  // §1286-§1299 log: MyMangaGallery Dio profile-tab
  // empty, hidden favorites failed-timeout attempt=0
  // seeded=3): the tab click below was the §1244
  // navigation trap left behind — a tab anchor whose
  // href carries a path (not a pure #favorites hash
  // on this page) navigates the hidden window and
  // destroys this script context before post() can
  // answer, so the leg burned its whole bound with
  // no outcome. Fetch that served href same-origin
  // like the nav link; click only a pure-hash tab
  // on this pathname or a data-target button.
  var fetchHref = function(href){
    var ctrl = new AbortController();
    var timer = setTimeout(function(){ ctrl.abort(); }, 10000);
    fetch(href, {credentials: 'include',
      headers: {'Accept': 'text/html,*/*'}, signal: ctrl.signal})
    .then(function(r){
      clearTimeout(timer);
      return r.text().then(function(html){
        var cards = new RegExp('/$prefix/[0-9]+').test(html);
        var lower = html.toLowerCase();
        var login = /sign in|log in|login/.test(lower) &&
          lower.indexOf('type="password"') !== -1;
        var wall = /just a moment|checking your browser|cf-challenge|attention required/.test(lower);
        post(JSON.stringify({
          outcome: cards && !wall ? 'ok' :
            wall ? 'wall' : login ? 'login' : 'empty',
          html: html}));
      });
    }).catch(function(e){
      clearTimeout(timer);
      post(JSON.stringify({
        outcome: (e && e.name === 'AbortError') ? 'timeout' : 'fetch',
        html: ''}));
    });
  };
  var poll = function(){
    var section = document.querySelector('#favorites') ||
      document.querySelector('#favourites');
    if (section || location.hash === '#favorites') {
      if (!tabClicked) {
        tabClicked = true;
        var tab = document.querySelector('a[href\$="#favorites"]') ||
          document.querySelector('[data-target="#favorites"]') ||
          document.querySelector('[data-bs-target="#favorites"]');
        if (tab && tab.tagName === 'A' &&
            tab.pathname !== location.pathname) {
          fetchHref(tab.href); return;
        }
        if (tab) tab.click();
      }
      // §1331: #favorites can be heading-only with
      // the cards in the following sibling listing
      // (HAR shape); scope that sibling, never the
      // heading alone, or the poll burns its whole
      // deadline on an empty scope.
      var scope = section ? section.innerHTML : document.body.innerHTML;
      if (section && !new RegExp('/$prefix/[0-9]+').test(scope)) {
        var sib = section.nextElementSibling;
        while (sib) {
          // §1332: stop at profile chrome so an
          // empty favourites list never borrows
          // cards from a later sibling.
          var marker = (sib.className || '') + ' ' + (sib.id || '');
          var head = sib.querySelector('h1,h2,h3');
          if (head) marker += ' ' + head.textContent;
          if (/latest comments|recommended|uploads|pagination/i.test(marker)) break;
          if (new RegExp('/$prefix/[0-9]+').test(sib.innerHTML)) {
            scope = sib.innerHTML; break;
          }
          sib = sib.nextElementSibling;
        }
      }
      var cards = new RegExp('/$prefix/[0-9]+').test(scope);
      if (cards) {
        post(JSON.stringify({outcome: 'ok', html: scope})); return;
      }
      if (Date.now() > deadline) {
        var lower = (document.body ? document.body.innerHTML : scope).toLowerCase();
        var wall = /just a moment|checking your browser|cf-challenge|attention required/.test(lower);
        var login = /sign in|log in|login/.test(lower) &&
          lower.indexOf('type="password"') !== -1;
        post(JSON.stringify({
          outcome: wall ? 'wall' : login ? 'login' : 'empty',
          html: scope})); return;
      }
      setTimeout(poll, 700); return;
    }
    // §1354: HAR profile known — fetch it directly
    // same-origin; never let the Hot ranking link
    // (/favorites/<n>, Most Favorited §1311) pass
    // as account favourites from the Home nav.
    if (profileUrl) { fetchHref(profileUrl); return; }
    var link = null;
    document.querySelectorAll('a[href]').forEach(function(a){
      if (link) return;
      var href = (a.getAttribute('href') || '').toLowerCase();
      var text = (a.textContent || '').trim().toLowerCase();
      if (href.indexOf('/modify/') !== -1) return;
      if (/^\\/favorites\\/[0-9]/.test(href) ||
          text.indexOf('most favorited') !== -1) return;
      if (/[\\/#](favorites?|favourites?|bookmarks?)(\\/|\\?|#|\$)/.test(href) ||
          /[?&](do|page|section)=(favorites?|favourites?|bookmarks?)\\b/.test(href) ||
          /\\b(my )?(favorites?|favourites?|bookmarks?)\\b/.test(text)) link = a;
    });
    if (!link) {
      if (Date.now() > deadline) {
        // §1354: no nav link served — fetch the HAR
        // profile same-origin instead of no-link.
        if (profileUrl) { fetchHref(profileUrl); return; }
        post(JSON.stringify({outcome: 'no-link', html: ''})); return;
      }
      setTimeout(poll, 700); return;
    }
    // §1244/§1307: fetch the served link same-origin
    // instead of clicking it (see fetchHref above).
    // Never a guessed route: the href is the one
    // the site's nav served.
    fetchHref(link.href);
  };
  poll();
})();
''';

/// §1215/§1450: hidden like leg. Site JS in the
/// served HAR (main-badges222.js) maps the toggle
/// answer as status '0' = No data (error), '1' =
/// added, anything else = removed — never treat
/// '0' as the removed state. Pre-check the served
/// .js__modify_favorite button (data-user gate +
/// favourite_added class) so an already-wanted
/// state never toggles, and confirm a No-data
/// answer by reading the detail page back.
/// Bounded by AbortController; no value leaves
/// the page, only outcome/http/favStatus codes.
String myGalleryLikeScript(int workId, {required bool favorite}) =>
    '''
(function(){
  var want = '${favorite ? '1' : '0'}';
  var stateOf = function(status){
    if (status === null || status === '0' ||
        status === 'undefined') return null;
    return status === '1' ? '1' : '0';
  };
  var buttonState = function(doc){
    var btn = doc.querySelector('.js__modify_favorite');
    if (!btn) return {found: false};
    return {found: true,
      user: btn.getAttribute('data-user'),
      state: btn.classList.contains('favourite_added')
        ? '1' : '0'};
  };
  var fetchText = function(url){
    var ctrl = new AbortController();
    var timer = setTimeout(function(){ ctrl.abort(); }, 12000);
    return fetch(url, {credentials: 'include',
      headers: {'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'application/json, text/plain, */*'},
      signal: ctrl.signal}).then(function(r){
      clearTimeout(timer);
      return r.text().then(function(t){
        return {http: r.status, text: t}; });
    }).catch(function(e){
      clearTimeout(timer);
      return {http: 0, text: '',
        error: (e && e.name === 'AbortError')
          ? 'timeout' : 'fetch'};
    });
  };
  var toggle = function(){
    return fetchText(
      '/modify/favorite/$workId?gallery_id=$workId')
      .then(function(r){
        var status = null;
        try { status = String(JSON.parse(r.text).status); }
        catch (e) {}
        return {http: r.http, status: status,
          state: stateOf(status), error: r.error};
      });
  };
  var readback = function(http, favStatus){
    return fetchText(location.pathname).then(function(r){
      var doc = new DOMParser()
        .parseFromString(r.text, 'text/html');
      var btn = buttonState(doc);
      post(JSON.stringify({
        outcome: btn.found && btn.state === want
          ? 'ok' : 'no-data',
        http: http, favStatus: favStatus}));
    });
  };
  var before = buttonState(document);
  if (before.found && before.user !== '1') {
    post(JSON.stringify({outcome: 'login', http: 0,
      favStatus: null}));
    return;
  }
  if (before.found && before.state === want) {
    post(JSON.stringify({outcome: 'ok', http: 200,
      favStatus: null}));
    return;
  }
  toggle().then(function(first){
    if (first.state === want) {
      post(JSON.stringify({outcome: 'ok',
        http: first.http, favStatus: first.status}));
      return;
    }
    if (first.state === null) {
      if (first.error) {
        post(JSON.stringify({outcome: first.error,
          http: first.http, favStatus: first.status}));
        return;
      }
      return readback(first.http, first.status);
    }
    return toggle().then(function(second){
      if (second.state === want) {
        post(JSON.stringify({outcome: 'ok',
          http: second.http, favStatus: second.status}));
        return;
      }
      if (second.state === null && !second.error) {
        return readback(second.http, second.status);
      }
      post(JSON.stringify({
        outcome: second.error || 'unconfirmed',
        http: second.http, favStatus: second.status}));
    });
  });
})();
''';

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
  String? cookie,
  Map<String, String>? sessionHeaders,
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
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Referer': '${config.base}/',
          'Origin': config.base,
          'X-Requested-With': 'XMLHttpRequest',
        },
      ),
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
    // §1450 site JS: '0' = No data, '1' = added,
    // anything else = removed.
    final String? raw = json?['status']?.toString();
    if (raw == null || raw == '0') return null;
    return raw == '1' ? '1' : '0';
  }

  final String wanted = favorite ? '1' : '0';
  String? status;
  try {
    status = await toggle();
    if (status != null && status != wanted) {
      status = await toggle();
    }
  } on DioException catch (e) {
    // §1215: Dio-only like died on PC («Failed to
    // add Post … to favorites») — the wall/clearance
    // the replayed jar no longer passes. Fall to
    // the seeded hidden leg instead of rethrowing.
    _logger.info(
      'MyGalleryLike leg=dio outcome=error '
      'status=${e.response?.statusCode}',
    );
    status = null;
  }
  _logger.info(
    'MyGalleryLike leg=dio '
    'outcome=${status == wanted ? 'ok' : 'unconfirmed'}',
  );
  if (status == wanted) return;
  final WebsitePageScriptRunner? runner = websitePageScriptRunner;
  final int storage = customHostWebStorageRawEntries(sessionHeaders).length;
  if (runner != null) {
    // §1311 sweep: stripped-only seeding and a 30 s
    // bound shorter than readiness (~30 s) + the
    // toggle script (two 12 s aborts) — same twin
    // as the listing leg. Attempts stripped→full
    // jar; the script is state-correcting (toggles
    // back when it lands opposite), so a retry
    // after an unconfirmed toggle still confirms
    // the wanted state, never a blind re-post.
    final List<Map<String, String>> attempts = myGalleryHiddenSeedAttempts(
      sessionHeaders,
    );
    for (int attempt = 0; attempt < attempts.length; attempt++) {
      final Map<String, String> seed = attempts[attempt];
      try {
        final String text = await runner(
          pageUrl: '${config.base}/${config.prefix}/$workId',
          script: myGalleryLikeScript(workId, favorite: favorite),
          // §1354: named bound reaches the executor.
          timeout: myGalleryRunnerTimeout,
          seedCookies: seed,
          seedWebStorage: customHostWebStorageRawEntries(sessionHeaders),
        ).timeout(myGalleryRunnerTimeout + myGalleryQueueSlack);
        final Object? decoded = jsonDecode(text);
        final String outcome = decoded is Map
            ? '${decoded['outcome'] ?? 'error'}'
            : 'error';
        final Object? http = decoded is Map ? decoded['http'] : null;
        final Object? favStatus = decoded is Map
            ? decoded['favStatus']
            : null;
        _logger.info(
          'MyGalleryLike leg=hidden outcome=$outcome attempt=$attempt '
          'favorite=$favorite http=$http favStatus=$favStatus '
          'host=${config.name} '
          'seeded=${seed.length} storage=$storage',
        );
        if (outcome == 'ok') return;
      } on Object catch (error) {
        _logger.info(
          'MyGalleryLike leg=hidden '
          'outcome=${hiddenSessionFailureOutcome(error)} attempt=$attempt '
          'favorite=$favorite host=${config.name} '
          'seeded=${seed.length} storage=$storage',
        );
      }
    }
  }
  throw MyGalleryException(
    '${config.name} no confirmó el favorito. '
    'Reconecta la sesión web en Editar cuenta y '
    'confirma con la palomita, luego reintenta. '
    'Tu sesión guardada no se borró.',
  );
}
