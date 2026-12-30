/// E-Hentai / ExHentai post adapter (§213), Custom Host
/// compatibility only — no preset, no recommendation.
///
/// Search/listings parse the site HTML for gallery links,
/// then enrich through the metadata API (`gdata`, 25 per
/// request) so the hard prohibited-content rule sees tags
/// and title before anything paints. A gallery is a pool:
/// the cover post carries children, page thumbnails come
/// from the gallery HTML, and the full image of a page is
/// fetched only when that page is opened (each image view
/// consumes the site's image quota; 509 is reported
/// honestly). No prefetch, no GP/credits, no archives, no
/// The one write is the heart (§286): add/remove the
/// gallery from the signed-in account's Favorites through
/// the site's own `gallerypopups.php?act=addfav` form
/// (`favcat=0` add, `favcat=favdel` remove), session
/// cookie only to that host. No GP/credits/archives.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse, parseFragment;

int _int(Object? value) =>
    value is num ? value.round() : int.tryParse('${value ?? ''}') ?? 0;

String? _string(Object? value) {
  final String text = '${value ?? ''}'.trim();
  return text.isEmpty || text == 'null' ? null : text;
}

/// §554: metadata titles arrive HTML-escaped
/// (`Legoshi &amp; ...` painted literally in the pool
/// title). Decode entities once, at parse time.
String? _decoded(Object? value) {
  final String? text = _string(value);
  if (text == null || !text.contains('&')) return text;
  return parseFragment(text).text?.trim() ?? text;
}

/// Categories that are real people: excluded whole on
/// ExHentai (age cannot be verified), per §212.
const Set<String> ehentaiRealPeopleCategories = {'cosplay', 'asian porn'};

Rating ehentaiRating(String? category) =>
    (category ?? '').trim().toLowerCase() == 'non-h' ? Rating.s : Rating.e;

String _tag(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), '_')
    .replaceAll(RegExp(r'[^a-z0-9_:\-()]'), '');

/// One gallery's metadata, enriched before painting.
class EhentaiGallery {
  const EhentaiGallery({
    required this.host,
    required this.gid,
    required this.token,
    required this.title,
    required this.category,
    required this.thumb,
    required this.uploader,
    required this.posted,
    required this.fileCount,
    required this.ratingValue,
    required this.tags,
    required this.expunged,
    this.parentGid,
    this.currentGid,
    this.fileSize = 0,
    this.torrentCount = 0,
  });

  final String host;
  final int gid;
  final String token;
  final String title;
  final String category;
  final String? thumb;
  final String? uploader;
  final DateTime posted;
  final int fileCount;
  final double ratingValue;

  /// Namespace -> raw tag names (namespace:1 shape; plain
  /// tags land in `other`).
  final Map<String, List<String>> tags;
  final bool expunged;
  final int? parentGid;
  final int? currentGid;
  final int fileSize;
  final int torrentCount;

  String get url => ehentaiGalleryUrl(host, gid, token);

  List<int> get pagePostIds => [
    for (int page = 1; page <= fileCount; page++) ehentaiPagePostId(gid, page),
  ];

  Map<String, List<String>> get postTags {
    final Map<String, List<String>> result = {};
    void add(String key, String tag) {
      if (tag.isEmpty) return;
      result.putIfAbsent(key, () => []);
      if (!result[key]!.contains(tag)) result[key]!.add(tag);
    }

    for (final MapEntry<String, List<String>> entry in tags.entries) {
      for (final String raw in entry.value) {
        final String name = _tag(raw);
        if (name.isEmpty) continue;
        // Namespaced form keeps search honest
        // (artist:name), plain form keeps tag chips usable.
        add('general', '${entry.key}:$name');
        add(
          entry.key == 'artist' || entry.key == 'group' ? 'artist' : 'general',
          name,
        );
      }
    }
    add('general', _tag(category));
    // Block uploader/artist must match before painting
    // (§259 follow-up): the denylist form is
    // `user:<name_with_underscores>`, so carry it as a tag
    // too — a creator with no blockable tags can still be
    // blocked whole, locally only.
    final String? name = uploader?.trim();
    if (name != null && name.isNotEmpty) {
      add('general', 'user:${_tag(name)}');
      add('general', 'uploader:${_tag(name)}');
    }
    return result;
  }

  Post toPost({
    int page = 1,
    String? thumbUrl,
    String? fullUrl,
    bool isFavorited = false,
  }) {
    final List<int> children = [
      for (int p = 2; p <= fileCount; p++) ehentaiPagePostId(gid, p),
    ];
    // §497: only page 1 may fall back to the gallery cover.
    // A later page whose thumbnail did not parse must show
    // no preview (placeholder, full image on open) instead
    // of repeating the cover through the whole pool reader.
    // §704: preview must never be the full image itself.
    // isEhentaiPartialPost reads file == preview as a list
    // thumb, so a full page whose thumb did not parse
    // (preview fell back to fullUrl) stayed "partial"
    // forever: detail metadata skeleton never ended even
    // though get() had succeeded (Okami 2026-12-18).
    String? preview = thumbUrl ?? (page <= 1 ? thumb : null);
    if (fullUrl != null && preview == fullUrl) {
      preview = page <= 1 && thumb != fullUrl ? thumb : null;
    }
    // §530: ehgt/hath media is shared by E-Hentai and
    // ExHentai; register this gallery's own page so an
    // ExHentai pool page sends an exhentai.org Referer to
    // the CDN (session cookies still never leave exhentai.org).
    registerMediaReferer(preview, url);
    registerMediaReferer(fullUrl, url);
    registerMediaReferer(thumb, url);
    // §554: a sprite thumb is a crop of a shared sheet,
    // never the page file: file stays null until the full
    // page is fetched on open, and the post carries the
    // crop's real aspect so the reader sizes the page
    // before the sheet arrives.
    final ({int x, int y, int w, int h})? crop = mediaSpriteCrop(preview);
    return Post(
      id: ehentaiPagePostId(gid, page),
      file: fullUrl ?? (crop == null ? preview : null),
      sample: fullUrl ?? preview,
      preview: preview,
      width: crop?.w ?? 400,
      height: crop?.h ?? 560,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: postTags,
      uploaderId: 0,
      uploaderName: uploader,
      createdAt: posted,
      updatedAt: null,
      score: (ratingValue * 100).round(),
      vote: null,
      isDeleted: expunged,
      rating: ehentaiRating(category),
      favCount: 0,
      isFavorited: isFavorited,
      commentCount: 0,
      description: [
        page <= 1 ? title : '$title — page $page/$fileCount',
        if (parentGid != null && parentGid! > 0) 'Parent gallery: $parentGid',
        if (currentGid != null && currentGid! > 0 && currentGid != gid)
          'Current version: $currentGid',
        if (fileSize > 0) 'Size: ${(fileSize / 1048576).toStringAsFixed(1)} MB',
        if (torrentCount > 0) 'Torrents: $torrentCount',
      ].join('\n'),
      sources: [url],
      pools: [gid],
      relationships: Relationships(
        parentId: page > 1 ? gid : null,
        hasChildren: page <= 1 && children.isNotEmpty,
        hasActiveChildren: page <= 1 && children.isNotEmpty,
        children: page <= 1 ? children : const [],
      ),
    );
  }

  /// Hard rule + ExHentai real-people exclusion, judged on
  /// enriched metadata before cover/title paint.
  bool get prohibited {
    if (expunged) return true;
    // Fail closed (§259): a sexual-context gallery (every
    // category but Non-H, or an unknown/empty category)
    // whose metadata is incomplete — no tags at all, so a
    // creator who tagged nothing blockable cannot be
    // cleared — never paints. Non-H with no tags is safe
    // content and stays.
    final bool sexualContext =
        category.trim().isEmpty || category.trim().toLowerCase() != 'non-h';
    final bool hasTags = tags.values.any(
      (names) => names.any((name) => name.trim().isNotEmpty),
    );
    if (sexualContext && !hasTags) return true;
    if (isExhentaiHost(host) &&
        ehentaiRealPeopleCategories.contains(category.trim().toLowerCase())) {
      return true;
    }
    return postIsProhibited(host: host, post: toPost());
  }
}

EhentaiGallery? ehentaiGalleryFromMetadata(
  String host,
  Map<String, dynamic> json,
) {
  if (json['error'] != null) return null;
  final int gid = _int(json['gid']);
  final String? token = _string(json['token']);
  if (gid <= 0 || token == null) return null;
  registerEhentaiGallery(host, gid, token);
  final Map<String, List<String>> tags = {};
  final Object? rawTags = json['tags'];
  if (rawTags is List) {
    for (final Object? raw in rawTags) {
      final String text = _string(raw) ?? '';
      if (text.isEmpty) continue;
      final int split = text.indexOf(':');
      if (split > 0) {
        tags
            .putIfAbsent(
              text.substring(0, split).trim().toLowerCase(),
              () => [],
            )
            .add(text.substring(split + 1).trim());
      } else {
        tags.putIfAbsent('other', () => []).add(text);
      }
    }
  }
  final int posted = _int(json['posted']);
  return EhentaiGallery(
    host: ehentaiBaseUrl(host),
    gid: gid,
    token: token,
    title: _decoded(json['title']) ?? _decoded(json['title_jpn']) ?? '',
    category: _string(json['category']) ?? '',
    thumb: _ehentaiMediaUrl(_string(json['thumb'])),
    uploader: _decoded(json['uploader']),
    posted: posted > 0
        ? DateTime.fromMillisecondsSinceEpoch(posted * 1000)
        : DateTime.fromMillisecondsSinceEpoch(0),
    fileCount: _int(json['filecount']),
    ratingValue: double.tryParse('${json['rating'] ?? ''}') ?? 0,
    tags: tags,
    expunged: json['expunged'] == true || json['expunged'] == 1,
    parentGid: _int(json['parent_gid']) > 0 ? _int(json['parent_gid']) : null,
    currentGid: _int(json['current_gid']) > 0
        ? _int(json['current_gid'])
        : null,
    fileSize: _int(json['filesize']),
    torrentCount: _int(json['torrentcount']),
  );
}

/// Gallery links (gid+token) from a listing/search HTML
/// page, in page order, deduplicated. Thumbs/titles in the
/// HTML are deliberately not read: enrichment decides what
/// may paint.
List<({int gid, String token})> ehentaiListingRefs(String html) {
  final List<({int gid, String token})> refs = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(
    r'/g/(\d+)/([0-9a-f]{10,})/',
  ).allMatches(html)) {
    final int gid = int.parse(match.group(1)!);
    if (seen.add(gid)) refs.add((gid: gid, token: match.group(2)!));
  }
  return refs;
}

/// §704: the site's own empty-search answer.
bool ehentaiListingIsEmptyAnswer(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('no hits found') ||
      lower.contains('no galleries found');
}

bool ehentaiIsSadPanda(String html) {
  final String lower = html.toLowerCase();
  // §1163: ExHentai answers an unapproved/guest session
  // with the sad-panda IMAGE page (HTTP 200, no «sad
  // panda» text, no gallery links) — that read as a
  // listing «without galleries» on Android (Okami
  // 2026-12-29 19:07 CST) and never took the hidden leg.
  return lower.contains('sad panda') ||
      lower.contains('sadpanda') ||
      lower.contains('sad_panda') ||
      lower.trim().isEmpty;
}

bool ehentaiIsChallenge(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('checking your browser') ||
      lower.contains('verify you are human');
}

/// Page thumbnails + image-page links from one gallery
/// HTML page (`?p=N`, ~40 pages): page number -> thumb and
/// `/s/<hash>/<gid>-<page>` URL. Thumbnails do not consume
/// the image quota; opening the image page does.
Map<int, ({String? thumb, String pageUrl})> ehentaiGalleryPageLinks(
  String host,
  int gid,
  String html,
) {
  final Document doc = parse(html);
  final Map<int, ({String? thumb, String pageUrl})> result = {};
  // §554: a gallery replaced by a newer version redirects
  // its HTML to the new gid; every page link then carries
  // that gid and filtering to the old one left the pool
  // with "That gallery page is unavailable" (4319496).
  // Links of another gid are kept as fallback, used only
  // when no link matches the requested gid.
  final Map<int, ({String? thumb, String pageUrl})> fallback = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final RegExpMatch? match = RegExp(
      r'/s/([0-9a-fA-F]+)/(\d+)-(\d+)',
    ).firstMatch(href);
    if (match == null) continue;
    final bool ownGallery = int.parse(match.group(2)!) == gid;
    final int page = int.parse(match.group(3)!);
    // §764: a thumb-less first anchor for a page (nav /
    // jump link to the same /s/ page) must not shadow the
    // real thumb anchor later in the HTML: grid tiles
    // painted the broken-image icon (preview/sample/file
    // all null) while reader modes resolved the full page
    // and loaded. Only a page that already has a thumb
    // is final.
    final Map<int, ({String? thumb, String pageUrl})> target = ownGallery
        ? result
        : fallback;
    if (target[page]?.thumb != null) continue;
    final Element? img = anchor.querySelector('img');
    // §497: normal-size gallery thumbs are CSS sprites —
    // the <img> is a blank.gif placeholder and the real
    // thumb is a cropped sprite sheet, which cannot paint
    // as a plain image URL. Never take the placeholder (or
    // a sprite sheet) as the page thumb; the gallery HTML
    // is requested with large thumbnails (inline_set=ts_l)
    // so each page carries its own <img>. A lazy data-src
    // wins over a placeholder src.
    // §671: lazy variants across EH/EX layouts.
    // §709: a lazy attribute that is present but empty, a
    // data: placeholder or blank.gif must not shadow the
    // real src/srcset/sprite behind it — the first
    // non-null attribute won before, so `data-src=""` (or
    // a 1px data URI) painted as the pool thumb and every
    // page read broken (Okami 2026-12-18). Walk every
    // candidate and take the first usable one; srcset
    // (and lazy data-srcset) contributes its largest
    // candidate, not the tiny first one.
    String? thumb = img == null
        ? null
        : _ehentaiThumbCandidate(host, img.attributes);
    // §554: large thumbnails (inline_set=ts_l) need the
    // account perk; without it the gallery answers normal
    // sprite thumbs — one sheet for the whole HTML page,
    // each page a CSS background crop on the anchor's
    // parent div, blank.gif in the <img>. Discarding the
    // sprite left every pool page thumb-less: broken-image
    // icons in the reader, and the §528 re-reads made each
    // window crawl before those icons even painted
    // (Okami, 2026-12-16: pages load only after scrolling,
    // very slowly). Carry the crop in the thumb URL
    // fragment (#ehcrop=x-y-w-h); the image layer paints
    // that rect of the shared sheet, downloaded once.
    if (thumb == null) {
      thumb = _ehentaiSpriteThumb(anchor);
    }
    if (thumb != null || !target.containsKey(page)) {
      target[page] = (
        thumb: thumb,
        pageUrl: href.startsWith('http')
            ? href
            : '${ehentaiBaseUrl(host)}$href',
      );
    }
  }
  return result.isNotEmpty ? result : fallback;
}

/// §554 sprite crop for one gallery page: the anchor's
/// parent div carries `width/height` and
/// `background:transparent url(<sheet>) -<x>px -<y>px
/// no-repeat`. Returns the sheet URL with the crop rect
/// in the fragment, or null when the shape is absent.
String? _ehentaiSpriteThumb(Element anchor) {
  // §704: the sprite style sits on a div INSIDE the
  // anchor (`<a href="/s/..."><div style="width:200px;
  // height:277px;background:transparent url(<sheet>)
  // -200px 0 no-repeat">`), and the second offset has
  // no `px` unit. Walking only anchor+parents with a
  // `px px` regex parsed no thumb at all: broken images
  // in grid/detail (Okami 2026-12-18, verified against
  // live EH gallery HTML).
  final List<Element> candidates = [
    anchor,
    ...anchor.querySelectorAll('[style]'),
  ];
  Element? parent = anchor.parent;
  for (int depth = 0; depth < 4 && parent != null; depth++) {
    candidates.add(parent);
    parent = parent.parent;
  }
  for (final Element node in candidates) {
    final String style = node.attributes['style'] ?? '';
    // §671: shorthand, background-image + position, and
    // the style may sit on the anchor/img wrapper itself.
    // §709: background-position may precede
    // background-image in the style; both orders parse.
    final RegExpMatch? bg =
        RegExp(
          r'background:[^;]*url\(([^)]+)\)\s+(-?\d+)(?:px)?\s+(-?\d+)(?:px)?',
        ).firstMatch(style) ??
        RegExp(
          r'background-image:\s*url\(([^)]+)\).*?background-position:\s*(-?\d+)(?:px)?\s+(-?\d+)(?:px)?',
          dotAll: true,
        ).firstMatch(style) ??
        _ehentaiSpritePositionFirst(style);
    if (bg != null) {
      String sheet = bg
          .group(1)!
          .trim()
          .replaceAll('"', '')
          .replaceAll("'", '');
      if (sheet.startsWith('//')) sheet = 'https:$sheet';
      if (sheet.startsWith('/')) sheet = 'https://ehgt.org$sheet';
      // §709: an http:// sheet is cleartext-blocked on
      // Android; the same ehgt/hath path serves https.
      sheet = _ehentaiMediaUrl(sheet) ?? sheet;
      final int x = -(int.tryParse(bg.group(2)!) ?? 0);
      final int y = -(int.tryParse(bg.group(3)!) ?? 0);
      final Element? img = anchor.querySelector('img');
      // §764: width/height may sit on the wrapper while
      // the background sits on the inner div (or the
      // reverse); read dimensions from every candidate
      // node and the img, not only the bg node's style.
      int dim(String name) {
        for (final Element node in candidates) {
          final int? value = int.tryParse(
            RegExp(
                  '$name:\\s*(\\d+)px',
                ).firstMatch(node.attributes['style'] ?? '')?.group(1) ??
                '',
          );
          if (value != null && value > 0) return value;
        }
        return int.tryParse(img?.attributes[name] ?? '') ?? 0;
      }

      final int w = dim('width');
      final int h = dim('height');
      if (sheet.isEmpty || w <= 0 || h <= 0) continue;
      return '$sheet#ehcrop=$x-$y-$w-$h';
    }
  }
  return null;
}

/// §709: EH/EX media over plain http is cleartext-blocked
/// on Android (no usesCleartextTraffic); ehgt/hath and the
/// two gallery hosts serve the same path over https.
String? _ehentaiMediaUrl(String? url) {
  if (url == null) return null;
  final String text = url.trim();
  if (text.isEmpty) return null;
  final Uri? uri = Uri.tryParse(text);
  if (uri == null || uri.scheme != 'http') return text;
  final String host = uri.host.toLowerCase();
  final bool ehHost =
      host == 'ehgt.org' ||
      host.endsWith('.ehgt.org') ||
      host == 'hath.network' ||
      host.endsWith('.hath.network') ||
      host == 'e-hentai.org' ||
      host == 'exhentai.org';
  return ehHost ? uri.replace(scheme: 'https').toString() : text;
}

bool _ehentaiUsableThumb(String? value) {
  final String text = (value ?? '').trim();
  return text.isNotEmpty &&
      !text.startsWith('data:') &&
      !text.contains('blank.gif') &&
      !text.contains('/g/blank');
}

/// Largest candidate of a srcset (`url 200w, url2 400w` /
/// `url 1x, url2 2x`), skipping placeholders; null when
/// no candidate is usable.
String? _ehentaiSrcsetThumb(String? srcset) {
  if (srcset == null || srcset.trim().isEmpty) return null;
  String? best;
  double bestScore = -1;
  for (final String part in srcset.split(',')) {
    final List<String> bits = part.trim().split(RegExp(r'\s+'));
    if (bits.isEmpty || !_ehentaiUsableThumb(bits.first)) continue;
    double score = 1;
    if (bits.length > 1) {
      final String descriptor = bits[1].toLowerCase();
      score = double.tryParse(descriptor.replaceAll(RegExp(r'[wx]$'), '')) ?? 1;
      if (descriptor.endsWith('w')) score /= 100;
    }
    if (score >= bestScore) {
      bestScore = score;
      best = bits.first;
    }
  }
  return best;
}

/// First usable thumb URL from one gallery <img>: lazy
/// attributes, lazy/plain srcset, then src — empty,
/// data: and blank.gif placeholders never shadow the
/// real thumb (or the sprite fallback) behind them.
String? _ehentaiThumbCandidate(String host, Map<Object, String> attributes) {
  final List<String?> candidates = [
    attributes['data-src'],
    attributes['data-original'],
    attributes['data-lazy-src'],
    attributes['data-lazy'],
    _ehentaiSrcsetThumb(attributes['data-srcset']),
    _ehentaiSrcsetThumb(attributes['srcset']),
    attributes['src'],
  ];
  for (final String? candidate in candidates) {
    if (!_ehentaiUsableThumb(candidate)) continue;
    String thumb = candidate!.trim();
    if (thumb.startsWith('//')) thumb = 'https:$thumb';
    if (thumb.startsWith('/')) {
      thumb = '${ehentaiBaseUrl(host)}$thumb';
    } else if (!thumb.contains('://')) {
      thumb = '${ehentaiBaseUrl(host)}/$thumb';
    }
    return _ehentaiMediaUrl(thumb);
  }
  return null;
}

/// Sprite style with background-position written before
/// background-image (§709), reshaped to the same groups
/// (sheet, x, y) as the other sprite patterns.
RegExpMatch? _ehentaiSpritePositionFirst(String style) {
  final RegExpMatch? position = RegExp(
    r'background-position:\s*(-?\d+)(?:px)?\s+(-?\d+)(?:px)?',
  ).firstMatch(style);
  final RegExpMatch? image = RegExp(
    r'background-image:\s*url\(([^)]+)\)',
  ).firstMatch(style);
  if (position == null || image == null) return null;
  // Re-run one combined pattern over a normalized style
  // so callers keep reading groups 1-3 uniformly.
  return RegExp(
    r'background-image:\s*url\(([^)]+)\).*?background-position:\s*(-?\d+)(?:px)?\s+(-?\d+)(?:px)?',
    dotAll: true,
  ).firstMatch(
    'background-image:url(${image.group(1)}) '
    'background-position:${position.group(1)} ${position.group(2)}',
  );
}

/// Full image URL from an image page (`/s/...`): the
/// `#img` element. Null when the quota page (509) or a
/// wall answered instead.
String? ehentaiImageUrlFromPage(String html) {
  final Document doc = parse(html);
  final Element? img =
      doc.querySelector('#img') ??
      doc.querySelector('img#img') ??
      doc.querySelector('#i3 img');
  String? src = img?.attributes['src'];
  if (src == null || src.isEmpty) return null;
  if (src.startsWith('//')) src = 'https:$src';
  return _ehentaiMediaUrl(src);
}

enum EhentaiQueryKind { listing, gallery, children }

class EhentaiSearchQuery {
  const EhentaiSearchQuery({
    required this.kind,
    this.path = '/',
    this.searchText = '',
    this.gid,
    this.excludedTags = const {},
    this.rating,
    this.order,
    this.mediaType,
  });

  final EhentaiQueryKind kind;

  /// Listing path: `/`, `/popular`, `/watched`,
  /// `/favorites.php`.
  final String path;
  final String searchText;
  final int? gid;
  final Set<String> excludedTags;
  final String? rating;
  final String? order;

  /// Gallery content-type chip (`type:image`...), local.
  final String? mediaType;
}

/// App query -> site search. Plain words and
/// `namespace:tag` pass through as the site's own search
/// syntax; `user:`/`uploader:` become the uploader filter,
/// `artist:`/`group:`/etc. stay namespaced, `-tag` and
/// `rating:`/`order:` filter locally (never the account),
/// `fav:`/`watched:`/`popular:` pick the listing, and
/// `id:`/`pool:`/`parent:` resolve one gallery.
EhentaiSearchQuery ehentaiSearchQuery(String tags) {
  final List<String> words = [];
  final Set<String> excluded = {};
  String path = '/';
  String? rating;
  String? order;
  String? mediaType;
  int? gid;
  bool children = false;
  for (final String token in _splitQuery(tags)) {
    final String lower = token.toLowerCase();
    if (lower.startsWith('-') && token.length > 1) {
      excluded.add(_tag(token.substring(1).replaceAll('_', ' ')));
      continue;
    }
    final int split = token.indexOf(':');
    if (split <= 0) {
      words.add(token.replaceAll('_', ' '));
      continue;
    }
    final String key = lower.substring(0, split);
    final String value = token.substring(split + 1);
    switch (key) {
      case 'id' || 'pool':
        gid = int.tryParse(value);
      case 'parent':
        gid = int.tryParse(value);
        children = true;
      case 'fav' || 'favorites':
        path = '/favorites.php';
        if (value.isNotEmpty && value != 'me') {
          words.add('fav:$value');
        }
      case 'watched':
        path = '/watched';
      case 'popular':
        path = '/popular';
      case 'user' || 'uploader':
        words.add('uploader:${value.replaceAll('_', ' ')}');
      case 'rating':
        rating = value.toLowerCase();
      case 'order' || 'sort':
        order = value.toLowerCase();
      case 'type':
        // Galleries are image pools; other chips filter out
        // locally in the client, never as a site word.
        mediaType = value.toLowerCase();
      default:
        // artist:/group:/parody:/character:/language:/
        // female:/male:/mixed:/other:/category: and any
        // other namespace pass through verbatim.
        words.add('$key:${value.replaceAll('_', ' ')}');
    }
  }
  if (gid != null) {
    return EhentaiSearchQuery(
      kind: children ? EhentaiQueryKind.children : EhentaiQueryKind.gallery,
      gid: gid,
      excludedTags: excluded,
      rating: rating,
      order: order,
      mediaType: mediaType,
    );
  }
  return EhentaiSearchQuery(
    kind: EhentaiQueryKind.listing,
    path: path,
    searchText: words.join(' ').trim(),
    excludedTags: excluded,
    rating: rating,
    order: order,
    mediaType: mediaType,
  );
}

List<String> _splitQuery(String tags) {
  final List<String> tokens = [];
  final RegExp pattern = RegExp(r'"([^"]+)"|(\S+)');
  for (final RegExpMatch match in pattern.allMatches(tags.trim())) {
    final String token = (match.group(1) ?? match.group(2) ?? '').trim();
    if (token.isNotEmpty) tokens.add(token);
  }
  return tokens;
}

final _logger = Logger('Ehentai');

/// §1149: a hidden-session answer only counts when it is
/// a real page — never the bot check, the sad panda or an
/// empty body the Dio leg already saw.
bool ehentaiHtmlUsable(String html) =>
    html.trim().isNotEmpty &&
    !ehentaiIsChallenge(html) &&
    !ehentaiIsSadPanda(html);

/// §1149: read [url] inside the embedded web session
/// (live cookies, real browser agent), like WildDream
/// §1144 / BOOTH §1145. Only the two family hosts, each
/// with its own session; a foreign host is refused and
/// no cookie ever crosses between E-Hentai and ExHentai.
/// Null when there is no reader or the page is unusable.
Future<String?> ehentaiHiddenDocument(
  String url, {
  Map<String, String> seedCookies = const {},
}) async {
  if (!isEhentaiFamilyHost(url)) return null;
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  final String html = await reader(
    host: ehentaiBaseUrl(url),
    url: url,
    seedCookies: seedCookies,
  );
  return ehentaiHtmlUsable(html) ? html : null;
}

/// §1149: the walled-answer error, readable enough to
/// survive friendlySourceError (§1144/§1145) and to fire
/// the PC auto web-session opener (§1132) instead of
/// dying as the generic «refused this sign-in (403)»
/// with only Retry (Okami 2026-12-28 12:37 CST, PC).
String ehentaiWalledError(
  String url, {
  required int status,
  required bool signedIn,
}) =>
    '${ehentaiDisplayName(url)} answered HTTP $status. '
    '${signedIn ? 'Your saved website session was not deleted; reconnect' : 'Reconnect'} '
    'the website session in Edit account and try again.';

Future<String> ehentaiHtmlGet(
  Dio dio,
  String url, {
  Map<String, Object?>? queryParameters,
  CancelToken? cancelToken,
  bool guest = false,
  bool signedIn = false,
  Map<String, String> seedCookies = const {},
}) async {
  final Response response;
  try {
    response = await dio.get(
      url,
      queryParameters: queryParameters,
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          'Accept': 'text/html,application/xhtml+xml',
          // §812: guest retry marker; the interceptor drops
          // the saved session Cookie for this one request.
          if (guest) ehentaiGuestHeader: '1',
        },
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
  } on DioException catch (e) {
    throw EhentaiException(
      'Could not reach ${ehentaiDisplayName(url)}. Check '
      'your connection and try again.',
      statusCode: e.response?.statusCode,
    );
  }
  final String html = '${response.data ?? ''}';
  final int status = response.statusCode ?? 0;
  if (status == 509 ||
      html.toLowerCase().contains('image limit') ||
      html.contains('509 Bandwidth')) {
    throw EhentaiException(
      'Image limit reached (509) on ${ehentaiDisplayName(url)}: '
      'the site quota for viewed images is used up. Wait for '
      'it to reset; nothing was spent.',
      statusCode: 509,
    );
  }
  final bool challenge = ehentaiIsChallenge(html);
  final bool sadPanda = ehentaiIsSadPanda(html);
  if (challenge || sadPanda || status >= 400) {
    // §1149 (Okami 2026-12-28 12:37 CST, PC): Home with a
    // saved website session died on Dio HTTP 403 as the
    // generic «refused this sign-in», only Retry — the
    // embedded profile may still hold a live session the
    // replayed jar no longer passes. Last leg: read the
    // same page inside the hidden web session, like
    // WildDream §1144 / BOOTH §1145. The guest retry
    // (§812) never takes it: that leg must stay cookieless.
    // 509 above stays final and is never retried here.
    if (!guest) {
      final Uri full = Uri.parse(url).replace(
        queryParameters: queryParameters?.map(
          (key, value) => MapEntry(key, '$value'),
        ),
      );
      try {
        final String? hidden = await ehentaiHiddenDocument(
          full.toString(),
          seedCookies: seedCookies,
        );
        _logger.info(
          'EhentaiFeed leg=hidden '
          'outcome=${hidden != null
              ? 'ok'
              : websiteDocumentReader == null
              ? 'no-reader'
              : 'unusable'} '
          'signed=$signedIn status=$status '
          'host=${ehentaiDisplayName(url)}',
        );
        if (hidden != null) return hidden;
      } on Object catch (error) {
        _logger.info(
          'EhentaiFeed leg=hidden '
          'outcome=${hiddenSessionFailureOutcome(error)} '
          'signed=$signedIn status=$status '
          'host=${ehentaiDisplayName(url)}',
        );
      }
    }
    _logger.info(
      'EhentaiFeed leg=dio outcome=error signed=$signedIn '
      'guest=$guest status=$status '
      'host=${ehentaiDisplayName(url)}',
    );
    if (challenge) {
      throw EhentaiException(
        '${ehentaiDisplayName(url)} answered with a bot check. '
        '${signedIn ? 'Your saved website session was not deleted; reconnect' : 'Reconnect'} '
        'the website session in Edit account and try again.',
        statusCode: status,
      );
    }
    if (sadPanda) {
      throw EhentaiException(
        isExhentaiHost(url)
            ? 'ExHentai needs an approved account session: sign '
                  'in on the website (Edit account) with an '
                  'account that has ExHentai access.'
            : 'E-Hentai answered with an empty page (sad panda): '
                  'that gallery may be removed or restricted.',
        statusCode: status,
      );
    }
    throw EhentaiException(
      ehentaiWalledError(url, status: status, signedIn: signedIn),
      statusCode: status,
    );
  }
  return html;
}

/// Metadata enrichment (`gdata`, namespace:1), 25 galleries
/// per request, sequential. Cookies ride only to the
/// identity's own host (Dio interceptor); the API host gets
/// none.
Future<List<EhentaiGallery>> ehentaiGalleries(
  Dio dio,
  String host,
  List<({int gid, String token})> refs, {
  CancelToken? cancelToken,
}) async {
  final List<EhentaiGallery> galleries = [];
  for (int start = 0; start < refs.length; start += 25) {
    final List<({int gid, String token})> chunk = refs.sublist(
      start,
      start + 25 > refs.length ? refs.length : start + 25,
    );
    final Response response;
    try {
      response = await dio.post(
        'https://api.e-hentai.org/api.php',
        data: jsonEncode({
          'method': 'gdata',
          'gidlist': [
            for (final ref in chunk) [ref.gid, ref.token],
          ],
          'namespace': 1,
        }),
        options: Options(
          responseType: ResponseType.json,
          headers: const {'Content-Type': 'application/json'},
          validateStatus: (status) => status != null && status < 600,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      throw EhentaiException(
        'E-Hentai metadata did not answer. Try again.',
        statusCode: e.response?.statusCode,
      );
    }
    Object? data = response.data;
    if (data is String && data.trim().isNotEmpty) {
      try {
        data = jsonDecode(data);
      } on Object {
        data = null;
      }
    }
    final Object? metadata = data is Map ? data['gmetadata'] : null;
    if (metadata is! List) {
      throw const EhentaiException(
        'E-Hentai metadata did not answer. Try again.',
      );
    }
    for (final Object? row in metadata) {
      if (row is! Map) continue;
      final EhentaiGallery? gallery = ehentaiGalleryFromMetadata(
        host,
        Map<String, dynamic>.from(row),
      );
      if (gallery != null) galleries.add(gallery);
    }
  }
  // Keep listing order.
  final Map<int, int> order = {
    for (int i = 0; i < refs.length; i++) refs[i].gid: i,
  };
  galleries.sort((a, b) => (order[a.gid] ?? 0).compareTo(order[b.gid] ?? 0));
  return galleries;
}

/// One listing page enriched and hard-filtered. Returns the
/// galleries that may paint plus whether the raw page had
/// any gallery at all (pagination honesty).
/// Next-page cursor (`?next=<gid>`) from a listing page:
/// the site paginates by gallery-id cursor, and the old
/// `page=N` parameter is ignored — every request returned
/// page 1, dedupe emptied it, and search stopped after a
/// few posts with "No more posts" (§259).
int? ehentaiNextCursor(String html) {
  final RegExpMatch? match =
      RegExp(r'id="unext"[^>]*href="[^"]*[?&]next=(\d+)').firstMatch(html) ??
      RegExp(r'href="[^"]*[?&]next=(\d+)"[^>]*id="unext"').firstMatch(html) ??
      RegExp(r'[?&]next=(\d+)').firstMatch(html);
  return match == null ? null : int.tryParse(match.group(1)!);
}

Future<({List<EhentaiGallery> galleries, bool rawEmpty, int? nextCursor})>
ehentaiListingPage(
  Dio dio,
  String host,
  EhentaiSearchQuery query, {
  required int page,
  int? cursor,
  CancelToken? cancelToken,
  bool guest = false,
  bool signedIn = false,
  Map<String, String> seedCookies = const {},
}) async {
  final String base = ehentaiBaseUrl(host);
  String html = await ehentaiHtmlGet(
    dio,
    '$base${query.path}',
    queryParameters: {
      if (cursor != null) 'next': cursor,
      if (query.searchText.isNotEmpty) 'f_search': query.searchText,
      if (query.searchText.isNotEmpty) 'f_apply': 'Apply Filter',
    },
    cancelToken: cancelToken,
    guest: guest,
    signedIn: signedIn,
    seedCookies: seedCookies,
  );
  int? nextCursor = ehentaiNextCursor(html);
  List<({int gid, String token})> refs = ehentaiListingRefs(html);
  if (refs.isEmpty && !guest) {
    // §1163 (Okami 2026-12-29 19:07 CST, Android
    // ExHentai): HTTP 200 with no gallery links — wall,
    // login or sad-panda image page — bypassed the §1149
    // hidden leg, which only ran on 403/challenge/sad
    // text, and died as «listing came back without
    // galleries». A non-legit empty listing now reads
    // the same page in the hidden web session, seeded
    // with the stored session (§1161), before erroring.
    // A legit empty answer (No hits search, empty
    // Favorites/Watched) never takes it.
    final bool legitEmptyPrecheck =
        (ehentaiListingIsEmptyAnswer(html) && query.searchText.isNotEmpty) ||
        (query.path != '/' && query.searchText.isEmpty);
    if (!legitEmptyPrecheck) {
      final Uri full = Uri.parse('$base${query.path}').replace(
        queryParameters: {
          if (cursor != null) 'next': '$cursor',
          if (query.searchText.isNotEmpty) 'f_search': query.searchText,
          if (query.searchText.isNotEmpty) 'f_apply': 'Apply Filter',
        },
      );
      try {
        final String? hidden = await ehentaiHiddenDocument(
          full.toString(),
          seedCookies: seedCookies,
        );
        final List<({int gid, String token})> hiddenRefs = hidden == null
            ? const []
            : ehentaiListingRefs(hidden);
        _logger.info(
          'EhentaiFeed leg=hidden '
          'outcome=${hiddenRefs.isNotEmpty
              ? 'ok-empty-listing'
              : hidden == null
              ? (websiteDocumentReader == null ? 'no-reader' : 'unusable')
              : 'empty-listing'} '
          'refs=${hiddenRefs.length} signed=$signedIn '
          'host=${ehentaiDisplayName(host)}',
        );
        if (hidden != null && hiddenRefs.isNotEmpty) {
          html = hidden;
          refs = hiddenRefs;
          nextCursor = ehentaiNextCursor(html);
        }
      } on Object catch (error) {
        _logger.info(
          'EhentaiFeed leg=hidden '
          'outcome=${hiddenSessionFailureOutcome(error)} '
          'refs=0 signed=$signedIn '
          'host=${ehentaiDisplayName(host)}',
        );
      }
    }
  }
  for (final ref in refs) {
    registerEhentaiGallery(host, ref.gid, ref.token);
  }
  if (refs.isEmpty) {
    // §704: E-Hentai home said "No posts" (Okami
    // 2026-12-18) while the live guest listing carries
    // galleries. A listing with no gallery links and no
    // "No hits" answer is a wall/session/site-change
    // page, never an honest empty home: error + Retry.
    // Favorites/Watched may legitimately be empty.
    // §812: the front page itself is never legitimately
    // empty either — a "No hits" answer there (Okami
    // 2026-12-20, Home "No posts" Signed in while the
    // guest listing carries galleries) is the saved
    // session's front-page filters answering, so it
    // errors and the caller retries guest instead of
    // painting a false empty home.
    final bool legitEmpty =
        (ehentaiListingIsEmptyAnswer(html) && query.searchText.isNotEmpty) ||
        (query.path != '/' && query.searchText.isEmpty);
    if (!legitEmpty) {
      throw EhentaiException(
        '${ehentaiDisplayName(host)} listing came back '
        'without galleries. Reconnect the website session '
        'in Edit account or try again.',
      );
    }
    return (
      galleries: const <EhentaiGallery>[],
      rawEmpty: true,
      nextCursor: null,
    );
  }
  final List<EhentaiGallery> galleries = await ehentaiGalleries(
    dio,
    host,
    refs,
    cancelToken: cancelToken,
  );
  if (galleries.isEmpty) {
    // §704: refs parsed but every gdata row errored:
    // that is a metadata failure, not "No posts".
    throw const EhentaiException(
      'E-Hentai metadata did not answer. Try again.',
    );
  }
  return (
    galleries: galleries.where((gallery) => !gallery.prohibited).toList(),
    rawEmpty: false,
    nextCursor: nextCursor,
  );
}

/// Gallery metadata by gid, from the registry token. Null
/// when the token is unknown this run (open it from search
/// or a link first) or the gallery is prohibited.
Future<EhentaiGallery?> ehentaiGalleryById(
  Dio dio,
  String host,
  int gid, {
  CancelToken? cancelToken,
}) async {
  final EhentaiGalleryRef? ref = ehentaiGalleryRef(host, gid);
  if (ref == null) return null;
  final List<EhentaiGallery> galleries = await ehentaiGalleries(dio, host, [
    (gid: gid, token: ref.token),
  ], cancelToken: cancelToken);
  if (galleries.isEmpty || galleries.first.prohibited) return null;
  return galleries.first;
}

/// Gallery HTML page links cache (§260): one HTML page
/// carries ~40 thumbs, and pool/grid/detail reads ask for
/// overlapping windows — refetching the same page made
/// some pools crawl. In-memory only, keyed host+gid+page.
final Map<String, Map<int, ({String? thumb, String pageUrl})>>
_ehentaiPageLinksCache = {};

Future<Map<int, ({String? thumb, String pageUrl})>> _ehentaiPageLinks(
  Dio dio,
  EhentaiGallery gallery,
  int htmlPage, {
  CancelToken? cancelToken,
  bool forceRefresh = false,
}) async {
  final String key = '${gallery.host}:${gallery.gid}:$htmlPage';
  if (!forceRefresh) {
    final Map<int, ({String? thumb, String pageUrl})>? cached =
        _ehentaiPageLinksCache[key];
    if (cached != null) return cached;
  }
  // §528: a pool page sometimes came up blank and loaded
  // on reopen — the gallery HTML read itself is flaky
  // (transient failure, or a sprite-thumb answer with no
  // usable thumb for some pages). Retry the read a couple
  // of times here instead of making Okami close and
  // reopen the pool; quota/challenge answers are final
  // and never retried.
  Map<int, ({String? thumb, String pageUrl})> links = const {};
  for (int attempt = 0; attempt < 3; attempt++) {
    if (attempt > 0) {
      await Future<void>.delayed(Duration(milliseconds: 700 * attempt));
    }
    try {
      final String html = await ehentaiHtmlGet(
        dio,
        gallery.url,
        // §497: large thumbnails, so every page carries its
        // own <img> instead of a sprite crop + blank.gif.
        queryParameters: {
          if (htmlPage > 0) 'p': htmlPage,
          'inline_set': 'ts_l',
        },
        cancelToken: cancelToken,
      );
      links = ehentaiGalleryPageLinks(gallery.host, gallery.gid, html);
    } on EhentaiException catch (e) {
      final bool finalAnswer =
          e.statusCode == 509 ||
          e.message.contains('bot check') ||
          e.message.contains('sad panda') ||
          e.message.contains('approved account');
      if (finalAnswer || attempt == 2) rethrow;
      continue;
    }
    // A parsed answer ends here even if some thumbs are
    // missing; the window re-reads those HTML pages fresh
    // (§528) instead of multiplying retries here.
    break;
  }
  // §528: never cache an incomplete page (missing thumbs):
  // the cached null-thumb links made every later open
  // replay the same blank page. A complete page caches;
  // an incomplete one is returned for now and re-read on
  // the next open.
  if (links.isNotEmpty && links.values.every((link) => link.thumb != null)) {
    if (_ehentaiPageLinksCache.length > 200) {
      _ehentaiPageLinksCache.remove(_ehentaiPageLinksCache.keys.first);
    }
    _ehentaiPageLinksCache[key] = links;
  } else {
    _ehentaiPageLinksCache.remove(key);
  }
  return links;
}

/// Page links covering [startPage]..[last] (§497). The
/// gallery HTML page size is an account setting (20/40/
/// 100/200 thumbs), so assuming 40 silently dropped every
/// page past the first HTML page when the account used a
/// smaller size — the reader then repeated the cover for
/// the missing pages. Fetch the estimated HTML pages in
/// parallel, then keep walking in whichever direction the
/// parsed page numbers say the window continues, bounded.
Future<Map<int, ({String? thumb, String pageUrl})>> _ehentaiLinksForWindow(
  Dio dio,
  EhentaiGallery gallery,
  int startPage,
  int last, {
  CancelToken? cancelToken,
  bool forceRefresh = false,
}) async {
  final Map<int, ({String? thumb, String pageUrl})> links = {};
  final Set<int> fetched = {};
  final Map<int, int> htmlPageOf = {};
  void merge(int htmlPage, Map<int, ({String? thumb, String pageUrl})> page) {
    for (final MapEntry<int, ({String? thumb, String pageUrl})> entry
        in page.entries) {
      htmlPageOf[entry.key] = htmlPage;
      final ({String? thumb, String pageUrl})? existing = links[entry.key];
      // §528: a re-read must never downgrade a page that
      // already has a thumb to a thumb-less sprite answer.
      if (existing != null &&
          existing.thumb != null &&
          entry.value.thumb == null) {
        continue;
      }
      links[entry.key] = entry.value;
    }
  }

  Future<void> fetchHtmlPage(int htmlPage, {bool forceRefresh = false}) async {
    if (htmlPage < 0) return;
    if (!forceRefresh && !fetched.add(htmlPage)) return;
    fetched.add(htmlPage);
    merge(
      htmlPage,
      await _ehentaiPageLinks(
        dio,
        gallery,
        htmlPage,
        cancelToken: cancelToken,
        forceRefresh: forceRefresh,
      ),
    );
  }

  final List<int> estimated = [
    for (int p = (startPage - 1) ~/ 40; p <= (last - 1) ~/ 40; p++) p,
  ];
  for (int i = 0; i < estimated.length; i += 4) {
    final List<int> chunk = estimated.sublist(
      i,
      i + 4 > estimated.length ? estimated.length : i + 4,
    );
    await Future.wait([
      for (final int htmlPage in chunk)
        fetchHtmlPage(htmlPage, forceRefresh: forceRefresh),
    ]);
  }
  bool covered() {
    for (int page = startPage; page <= last; page++) {
      if (!links.containsKey(page)) return false;
    }
    return true;
  }

  for (int attempt = 0; attempt < 12 && !covered(); attempt++) {
    if (links.isEmpty) break;
    final List<int> known = links.keys.toList()..sort();
    final int candidate;
    if (known.first > startPage) {
      // HTML pages are larger than estimated: the window
      // starts on an earlier HTML page.
      candidate = fetched.reduce((a, b) => a < b ? a : b) - 1;
    } else if (known.last < last) {
      candidate = fetched.reduce((a, b) => a > b ? a : b) + 1;
    } else {
      break;
    }
    if (candidate < 0 || fetched.contains(candidate)) break;
    final int before = links.length;
    await fetchHtmlPage(candidate);
    if (links.length == before) break;
  }
  // §528: pages still missing or thumb-less after the walk
  // (the blank pool page Okami saw) get their HTML page
  // re-read fresh, bounded, without closing the pool.
  for (int attempt = 0; attempt < 2; attempt++) {
    final Set<int> incompleteHtmlPages = {
      for (int page = startPage; page <= last; page++)
        if (links[page]?.thumb == null && htmlPageOf[page] != null)
          htmlPageOf[page]!,
    };
    if (incompleteHtmlPages.isEmpty) break;
    await Future<void>.delayed(Duration(milliseconds: 700 * (attempt + 1)));
    for (final int htmlPage in incompleteHtmlPages) {
      await fetchHtmlPage(htmlPage, forceRefresh: true);
    }
  }
  return links;
}

/// Thumb posts for a window of gallery pages, from gallery
/// HTML pages only (no image quota). Needed HTML pages
/// fetch in parallel (bounded) and cache, so a pool paints
/// its first window without walking every page in series
/// (§260); later windows reuse the cache.
Future<List<Post>> ehentaiPageThumbPosts(
  Dio dio,
  EhentaiGallery gallery, {
  required int startPage,
  required int count,
  CancelToken? cancelToken,
}) async {
  final int end = startPage + count - 1;
  final int last = end > gallery.fileCount ? gallery.fileCount : end;
  if (startPage > last) return const [];
  final Map<int, ({String? thumb, String pageUrl})> links =
      await _ehentaiLinksForWindow(
        dio,
        gallery,
        startPage,
        last,
        cancelToken: cancelToken,
      );
  // §554: a page whose link one HTML answer omitted was
  // dropped from the pool entirely — incomplete pool,
  // every later page shifted (4319504). Keep the page as
  // a thumb-less post instead: count/order stay true and
  // opening it fetches the full page by id.
  return [
    for (int page = startPage; page <= last; page++)
      gallery.toPost(page: page, thumbUrl: links[page]?.thumb),
  ];
}

/// Full image for one gallery page: gallery HTML to find
/// the image-page link, then that page's `#img`. This is
/// the quota-consuming read, done only for the opened page.
Future<Post> ehentaiPageFullPost(
  Dio dio,
  EhentaiGallery gallery,
  int page, {
  CancelToken? cancelToken,
}) async {
  final Map<int, ({String? thumb, String pageUrl})> links =
      await _ehentaiLinksForWindow(
        dio,
        gallery,
        page,
        page,
        cancelToken: cancelToken,
      );
  ({String? thumb, String pageUrl})? link = links[page];
  if (link == null) {
    // §554: a stale cached window (gallery updated since)
    // must not end in "page unavailable": re-read the
    // gallery HTML fresh once before failing honestly.
    final Map<int, ({String? thumb, String pageUrl})> fresh =
        await _ehentaiLinksForWindow(
          dio,
          gallery,
          page,
          page,
          cancelToken: cancelToken,
          forceRefresh: true,
        );
    link = fresh[page];
  }
  if (link == null) {
    throw const EhentaiException(
      'That gallery page is unavailable (the gallery may '
      'have fewer pages now).',
    );
  }
  final String imageHtml = await ehentaiHtmlGet(
    dio,
    link.pageUrl,
    cancelToken: cancelToken,
  );
  final String? full = ehentaiImageUrlFromPage(imageHtml);
  if (full == null) {
    throw const EhentaiException(
      'That gallery page did not serve an image (quota or '
      'restriction). Nothing was spent.',
    );
  }
  return gallery.toPost(page: page, thumbUrl: link.thumb, fullUrl: full);
}

/// §286: heart = the gallery in the account's Favorites.
/// The site's own popup form: POST
/// `gallerypopups.php?gid=<gid>&t=<token>&act=addfav` with
/// `favcat=0` (first favorites category) to add and
/// `favcat=favdel` to remove, `update=1`. The session
/// cookie rides only to this host (Dio interceptor); a
/// guest/expired session answers a login/sad-panda page,
/// which fails honestly instead of claiming the like.
Future<void> ehentaiSetFavorite(
  Dio dio,
  EhentaiGallery gallery, {
  required bool favorite,
  CancelToken? cancelToken,
}) async {
  final String base = ehentaiBaseUrl(gallery.host);
  final Response response;
  try {
    response = await dio.post(
      '$base/gallerypopups.php',
      queryParameters: {
        'gid': gallery.gid,
        't': gallery.token,
        'act': 'addfav',
      },
      data: {
        'favcat': favorite ? '0' : 'favdel',
        'favnote': '',
        'apply': 'Apply Changes',
        'update': '1',
      },
      options: Options(
        responseType: ResponseType.plain,
        contentType: Headers.formUrlEncodedContentType,
        headers: const {'Accept': 'text/html,application/xhtml+xml'},
        validateStatus: (status) => status != null && status < 600,
      ),
      cancelToken: cancelToken,
    );
  } on DioException catch (e) {
    throw EhentaiException(
      'Could not reach ${ehentaiDisplayName(base)} to '
      '${favorite ? 'add' : 'remove'} the favorite. Check '
      'your connection and try again.',
      statusCode: e.response?.statusCode,
    );
  }
  final String html = '${response.data ?? ''}';
  final int status = response.statusCode ?? 0;
  final String lower = html.toLowerCase();
  if (ehentaiIsChallenge(html)) {
    throw EhentaiException(
      '${ehentaiDisplayName(base)} answered with a bot check. '
      'Reconnect the website session in Edit account and '
      'try again.',
      statusCode: status,
    );
  }
  if (ehentaiIsSadPanda(html) ||
      lower.contains('you must be logged in') ||
      lower.contains('log in to') && lower.contains('favorites')) {
    throw EhentaiException(
      'Favorites on ${ehentaiDisplayName(base)} need your '
      'website session: open the account, sign in on the '
      'website and save manually with the checkmark, then '
      'like again.',
      statusCode: status,
    );
  }
  if (status >= 400) {
    throw EhentaiException(
      '${ehentaiDisplayName(base)} answered HTTP $status for '
      'the favorite; nothing was changed.',
      statusCode: status,
    );
  }
}

bool isEhentaiPartialPost(Post post) =>
    post.sources.any((source) => parseEhentaiLink(source) != null) &&
    (post.file == null || post.file == post.preview);
