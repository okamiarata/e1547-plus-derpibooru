import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

/// §762 PawPalz Gallery: no public API and no API key
/// (§721) — the signed-in feed page is read with the
/// saved website session and its cards parsed here.
/// Anchors wrapping a real image (not avatar/logo/icon)
/// become posts; escaped RSC image URLs are the
/// fallback when the feed is a JS shell. A sanitized
/// HAR of the feed would wire exact routes/pagination.
List<Post> pawpalzPostsFromHtml(String html) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  void add(String link, String? image, String title) {
    if (!seen.add(link)) return;
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: image,
        sample: image,
        preview: image,
        width: 1000,
        height: 1000,
        ext: image == null ? 'txt' : 'jpg',
        size: 0,
        variants: null,
        tags: const {'general': <String>[], 'artist': <String>[]},
        uploaderId: 0,
        uploaderName: 'PawPalz',
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        // 18+ source: never invent a Safe tier.
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: title,
        sources: [link],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }

  bool usableImage(String src) {
    final String lower = src.toLowerCase();
    return !src.startsWith('data:') &&
        !lower.contains('avatar') &&
        !lower.contains('logo') &&
        !lower.contains('icon') &&
        !lower.contains('favicon') &&
        !lower.endsWith('.svg');
  }

  for (final RegExpMatch match in RegExp(
    r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.startsWith('/')) href = 'https://www.pawpalz.us$href';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null ||
        !(uri.host == 'pawpalz.us' ||
            uri.host.endsWith('.pawpalz.us') ||
            uri.host.endsWith('pawpalzsocial.com'))) {
      continue;
    }
    // Navigation/account links are not feed cards.
    if (RegExp(
      r'^/(login|register|settings|notifications|messages|logout|search|explore|groups|profile/edit)',
    ).hasMatch(uri.path)) {
      continue;
    }
    final String inner = match.group(2) ?? '';
    String? image;
    for (final RegExpMatch img in RegExp(
      r'<img\b[^>]*src="([^"]+)"',
      caseSensitive: false,
    ).allMatches(inner)) {
      final String src = (img.group(1) ?? '').replaceAll('&amp;', '&');
      if (!usableImage(src)) continue;
      image = src.startsWith('//') ? 'https:$src' : src;
      if (image.startsWith('/')) image = 'https://www.pawpalz.us$image';
      break;
    }
    if (image == null) continue;
    String title = inner
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) {
      title =
          RegExp(
            r'alt="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(inner)?.group(1)?.trim() ??
          'PawPalz post';
    }
    add('https://${uri.host}${uri.path}', image, title);
    if (posts.length >= 60) break;
  }
  if (posts.isNotEmpty) return posts;
  // JS-shell fallback: escaped image URLs in the payload.
  final String unescaped = html.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
  for (final RegExpMatch match in RegExp(
    r'https?://[^\s"<>\\]+\.(?:jpg|jpeg|png|webp)(?:\?[^\s"<>\\]*)?',
    caseSensitive: false,
  ).allMatches(unescaped)) {
    final String src = match.group(0) ?? '';
    if (!usableImage(src)) continue;
    add(src, src, 'PawPalz post');
    if (posts.length >= 60) break;
  }
  return posts;
}

/// §965 (Okami 2026-12-24, HARs feed / like-unlike /
/// user categories / user profile / my profile):
/// PawPalz does answer its own signed-in JSON API —
/// `GET /api/v1/feed?sort=recent&page=N`,
/// `POST /api/v1/like {item_id,item_type,reaction_id:1}`,
/// `DELETE /api/v1/like?item_id&item_type`,
/// per-user categories (`/api/v1/photo|video|clip|group|
/// page|marketplace|live-video|music/song|poll|event|
/// forum-thread?user_id&page`) and profiles
/// (`/api/v1/me`, `/api/v1/user/<id>`). Every API call in
/// the captures carries `x-xsrf-token` + `x-date` with the
/// website session; no API key (§721 stays true).
const String pawpalzApiBase = 'https://www.pawpalz.us/api/v1';

/// §1321 (Okami 2026-12-31 18:15 CST PC log): hidden
/// read died at the 30s caller timeout (seeded=9
/// storage=0) while the desktop runner burned its
/// internal 40s — caller bound shorter than readiness
/// (~30s) + script poll/fetch, class §1306/§1316.
/// Cover both legs; like twin was 25s.
const Duration pawpalzHiddenRunnerTimeout = Duration(seconds: 55);
const Duration pawpalzLikeHiddenRunnerTimeout = Duration(seconds: 50);

/// §1381 (Okami 2027-01-01 11:35 CST Android, build
/// §1352–§1375: «Pero pawpalz sigue sin cargar»,
/// SessionDetect ready): §1357 widened the hidden
/// script (4 omit tries + rescan + include retry)
/// past the executor's unnamed 40 s default — the
/// caller named 55 s only on its own .timeout(), so
/// the mobile executor (total budget §1354) killed
/// the leg before the rescan/include legs ever ran
/// (class §1316/§1339/§1372). The bound now reaches
/// the executor, the caller waits it plus queue
/// slack (§1354 shape), and each fetch abort is 4 s
/// so the whole script fits inside the bound with
/// navigation/storage-reload room.
const Duration pawpalzQueueSlack = Duration(seconds: 15);

/// Like target registry: Post.id is a stable hash, the
/// account write needs the real (item_type, item_id).
final Map<int, ({String type, int itemId})> _pawpalzLikeTargets = {};

({String type, int itemId})? pawpalzLikeTargetForPost(int postId) =>
    _pawpalzLikeTargets[postId];

int _pawpalzPostId(String type, Object? itemId) =>
    'pawpalz:$type:$itemId'.hashCode.abs() % 900000000 + 100000000;

String? _ppStr(Map<dynamic, dynamic> map, String key) {
  final Object? value = map[key];
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

int _ppInt(Object? value) =>
    value is int ? value : int.tryParse('${value ?? ''}') ?? 0;

String? _ppImageUrl(Object? image) {
  if (image is String && image.isNotEmpty) return image;
  if (image is Map) {
    for (final String size in ['origin', '1024', '500', '240', '150']) {
      final Object? url = image[size];
      if (url is String && url.isNotEmpty) return url;
    }
  }
  return null;
}

String _ppLink(Map<dynamic, dynamic> item) {
  final String? url = _ppStr(item, 'url');
  if (url != null && url.startsWith('http')) return url;
  final String? link = _ppStr(item, 'link');
  if (link != null) {
    return link.startsWith('http') ? link : 'https://www.pawpalz.us$link';
  }
  return 'https://www.pawpalz.us/';
}

String _ppAuthor(Map<dynamic, dynamic> item) {
  for (final String key in ['user', 'owner', 'parent_user']) {
    final Object? user = item[key];
    if (user is Map) {
      final String? name =
          _ppStr(user, 'user_name') ??
          _ppStr(user, 'display_name') ??
          _ppStr(user, 'full_name');
      if (name != null) return name;
    }
  }
  return _ppStr(item, 'user_full_name') ??
      _ppStr(item, 'owner_full_name') ??
      'PawPalz';
}

int _ppAuthorId(Map<dynamic, dynamic> item) {
  for (final String key in ['user', 'owner']) {
    final Object? user = item[key];
    if (user is Map && _ppInt(user['id']) > 0) return _ppInt(user['id']);
  }
  return _ppInt(item['owner_id']);
}

Post _ppPost({
  required String likeType,
  required int likeItemId,
  required Map<dynamic, dynamic> item,
  required String? file,
  required String? preview,
  required String ext,
  required String description,
  required List<String> tags,
}) {
  final int id = _pawpalzPostId(likeType, likeItemId);
  if (likeItemId > 0) {
    _pawpalzLikeTargets[id] = (type: likeType, itemId: likeItemId);
  }
  final Object? statistic = item['statistic'];
  final bool nsfw = item['is_nsfw'] == true || _ppInt(item['mature']) > 0;
  final String author = _ppAuthor(item);
  return Post(
    id: id,
    file: file,
    sample: preview ?? file,
    preview: preview ?? file,
    width: _ppInt(item['width']) > 0 ? _ppInt(item['width']) : 1000,
    height: _ppInt(item['height']) > 0 ? _ppInt(item['height']) : 1000,
    ext: ext,
    size: 0,
    variants: null,
    tags: {
      'general': tags,
      'artist': [author],
    },
    uploaderId: _ppAuthorId(item),
    uploaderName: author,
    createdAt:
        DateTime.tryParse('${item['creation_date'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    updatedAt: DateTime.tryParse('${item['modification_date'] ?? ''}'),
    score: statistic is Map ? _ppInt(statistic['total_like']) : 0,
    vote: null,
    isDeleted: false,
    // 18+ source: never invent a Safe tier.
    rating: nsfw ? Rating.e : Rating.q,
    favCount: statistic is Map ? _ppInt(statistic['total_like']) : 0,
    isFavorited: item['is_liked'] == true,
    commentCount: statistic is Map ? _ppInt(statistic['total_comment']) : 0,
    description: description,
    sources: [_ppLink(item)],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

String _ppText(Map<dynamic, dynamic> item) {
  final String raw =
      _ppStr(item, 'status') ??
      _ppStr(item, 'text') ??
      _ppStr(item, 'description') ??
      _ppStr(item, 'title') ??
      _ppStr(item, 'question') ??
      _ppStr(item, 'info') ??
      '';
  return raw
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Feed page (`data` list) → posts. Media lives in
/// `embed_object` (photo image, photo_set photos, link
/// image, user avatar); activity posts are text.
List<Post> pawpalzPostsFromFeedJson(Object? data) {
  if (data is! List) return const [];
  final List<Post> posts = [];
  for (final Object? raw in data) {
    if (raw is! Map) continue;
    final Map<dynamic, dynamic> item = raw;
    final String likeType =
        _ppStr(item, 'like_type_id') ?? _ppStr(item, 'item_type') ?? 'feed';
    final int likeItemId = _ppInt(item['like_item_id']) > 0
        ? _ppInt(item['like_item_id'])
        : _ppInt(item['item_id']);
    final Object? embed = item['embed_object'];
    String? file;
    String? preview;
    String ext = 'txt';
    if (embed is Map) {
      final Object? photos = embed['photos'];
      final Map<dynamic, dynamic>? firstPhoto =
          photos is List && photos.isNotEmpty && photos.first is Map
          ? photos.first as Map<dynamic, dynamic>
          : null;
      final String? video =
          _ppStr(embed, 'destination') ??
          _ppStr(embed, 'video_url') ??
          (firstPhoto == null
              ? null
              : _ppStr(firstPhoto, 'destination') ??
                    _ppStr(firstPhoto, 'video_url'));
      preview =
          _ppImageUrl(embed['image']) ??
          (firstPhoto == null ? null : _ppImageUrl(firstPhoto['image'])) ??
          _ppImageUrl(embed['avatar']);
      if (video != null && video.contains('.mp4')) {
        file = video;
        ext = 'mp4';
      } else if (preview != null) {
        file = preview;
        ext = 'jpg';
      }
    }
    posts.add(
      _ppPost(
        likeType: likeType,
        likeItemId: likeItemId,
        item: item,
        file: file,
        preview: preview,
        ext: ext,
        description: _ppText(item),
        tags: [likeType],
      ),
    );
  }
  return posts;
}

/// One per-user category list (`data`) → posts. [kind] is
/// the endpoint segment (photo/video/clip/group/…).
List<Post> pawpalzPostsFromCategoryJson(Object? data, String kind) {
  if (data is! List) return const [];
  final List<Post> posts = [];
  for (final Object? raw in data) {
    if (raw is! Map) continue;
    final Map<dynamic, dynamic> item = raw;
    final String? video =
        _ppStr(item, 'destination') ?? _ppStr(item, 'video_url');
    final String? image =
        _ppImageUrl(item['image']) ?? _ppImageUrl(item['cover']);
    final bool isVideo = video != null && video.contains('.mp4');
    posts.add(
      _ppPost(
        likeType: kind == 'music/song' ? 'song' : kind,
        likeItemId: _ppInt(item['id']),
        item: item,
        file: isVideo ? video : image,
        preview: image,
        ext: isVideo ? 'mp4' : (image == null ? 'txt' : 'jpg'),
        description: _ppText(item),
        tags: [kind],
      ),
    );
  }
  return posts;
}

/// Profile categories the site itself serves per user
/// (profile_menu_settings in the profile HARs), mapped to
/// the proven list endpoint + extra query.
const Map<String, ({String path, Map<String, String> query})>
pawpalzProfileCategories = {
  'photo': (path: 'photo', query: {'sort': 'latest'}),
  'video': (path: 'video', query: {'limit': '12', 'sort': 'recent'}),
  'clip': (path: 'clip', query: {'limit': '12', 'sort': 'recent'}),
  'group': (path: 'group', query: {'view': 'profile'}),
  'page': (path: 'page', query: {'limit': '12', 'sort': 'latest'}),
  'marketplace': (path: 'marketplace', query: {'view': 'alive'}),
  'live_video': (path: 'live-video', query: {'limit': '12', 'sort': 'recent'}),
  'music': (path: 'music/song', query: {'limit': '6'}),
  'poll': (path: 'poll', query: {'limit': '6'}),
  'event': (path: 'event', query: {'when': 'upcoming'}),
  'forum': (path: 'forum-thread', query: {}),
  'friend': (path: 'friend', query: {'limit': '6', 'view': 'profile'}),
};

/// Short profile summary from `/api/v1/me` or
/// `/api/v1/user/<id>` data — no email/phone/address,
/// only what a profile page shows.
String pawpalzProfileSummary(Object? data) {
  if (data is! Map) return '';
  final Map<dynamic, dynamic> user = data;
  final String name =
      _ppStr(user, 'display_name') ??
      _ppStr(user, 'full_name') ??
      _ppStr(user, 'user_name') ??
      'PawPalz';
  final Object? statistic = user['statistic'];
  final List<String> parts = [name];
  final String? summary = _ppStr(user, 'summary') ?? _ppStr(user, 'bio');
  if (summary != null) parts.add(summary);
  if (statistic is Map) {
    parts.add(
      '${_ppInt(statistic['total_friend'])} friends · '
      '${_ppInt(statistic['total_follower'])} followers · '
      '${_ppInt(statistic['total_following'])} following',
    );
  }
  final Object? menu = user['profile_menu_settings'];
  if (menu is Map) {
    final List<String> categories = [
      for (final MapEntry<dynamic, dynamic> entry in menu.entries)
        if (entry.value == true) '${entry.key}',
    ];
    if (categories.isNotEmpty) {
      parts.add('Categories: ${categories.join(', ')}');
    }
  }
  return parts.join('\n');
}

/// §974 (Okami 2026-12-24 14:51 CST: PawPalz feed
/// served no readable posts with the saved session):
/// §965 read `x-xsrf-token` only from an XSRF-TOKEN
/// cookie and sent `x-date` as ISO. The HARs prove the
/// site sends a long session token as `x-xsrf-token`
/// with `x-date` in JS Date string shape
/// (`Wed Dec 24 2025 12:00:00 GMT-0600`) and a browser
/// Accept. The token is read from the saved session
/// wherever it lives — cookie or Web Storage entries
/// saved on the manual check — never an API key.
String? pawpalzXsrfTokenFromHeaders(Map<String, String>? headers) {
  if (headers == null) return null;
  // §1021 (Okami 2026-12-25 19:53 CST: «Pawpalz no
  // funciona», Search Failed posts with the saved
  // session, build §999–§1015): the HAR feed request
  // carries NO Cookie at all — auth is the long
  // (~340 char) opaque `x-xsrf-token` alone. §974
  // returned a short cookie XSRF-TOKEN first and
  // never reached the long storage token, and §984's
  // cookie belt could not fix a token leg. The
  // longest plausible candidate wins now, wherever
  // it lives; a lone short cookie token still works
  // when it is all the session saved (§984).
  final List<String> candidates = [];
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'cookie') continue;
    for (final String part in entry.value.split(';')) {
      final int eq = part.indexOf('=');
      if (eq <= 0) continue;
      final String name = part.substring(0, eq).trim().toLowerCase();
      // §1349 (Okami 2026-12-31 20:59 CST PC log,
      // build §1322–§1343): SessionSave saved with
      // storage=0 and the long HAR token (~340 chars)
      // mirrored in a prefixed `…token` cookie beside
      // refresh/dateExpired twins; only the short
      // Laravel XSRF-TOKEN was read, so Dio and the
      // hidden leg both answered 200 empty with
      // token=present. The prefixed token cookie is
      // a candidate too (refresh/expiry twins never),
      // longest still wins below.
      final bool tokenCookie =
          name == 'xsrf-token' ||
          (name.endsWith('token') &&
              !name.contains('refresh') &&
              !name.contains('dateexpired') &&
              !name.contains('fcm'));
      if (tokenCookie) {
        String value = part.substring(eq + 1).trim();
        if (value.length >= 2 &&
            ((value.startsWith('"') && value.endsWith('"')) ||
                (value.startsWith("'") && value.endsWith("'")))) {
          value = value.substring(1, value.length - 1).trim();
        }
        if (value.isEmpty) continue;
        try {
          candidates.add(Uri.decodeComponent(value));
        } on FormatException {
          candidates.add(value);
        }
      }
    }
  }
  // Web Storage session saved on the manual check
  // (customHostWebStorageSessionHeader).
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'x-fluffyhoof-web-storage-session') {
      continue;
    }
    try {
      final Object? decoded = jsonDecode(entry.value);
      if (decoded is! Map) continue;
      for (final MapEntry<Object?, Object?> item in decoded.entries) {
        final String key = item.key.toString().toLowerCase();
        final Object? value = item.value;
        if (value is! String || value.trim().length < 20) continue;
        // §1389: name-aware like the cookie scan
        // (§1349/§1357) — a refresh/dateExpired/fcm
        // storage twin is not the x-xsrf-token, and
        // longest-wins let it shadow the real token.
        final bool twin =
            key.contains('refresh') ||
            key.contains('dateexpired') ||
            key.contains('fcm');
        if (!twin &&
            (key.contains('xsrf') ||
                key.contains('token') ||
                key.contains('auth'))) {
          candidates.add(value.trim());
        }
        if (twin) continue;
        // §1193: the long HAR token can sit nested in a
        // JSON storage value under an unrecognised key;
        // scan it like the hidden script does.
        void scanNested(Object? node, int depth) {
          if (depth > 5 || node == null) return;
          if (node is String) {
            final String t = node.trim().replaceFirst(
              RegExp(r'^Bearer\s+', caseSensitive: false),
              '',
            );
            if (t.length >= 100 &&
                RegExp(r'^[A-Za-z0-9._~+/=-]+$').hasMatch(t)) {
              candidates.add(t);
            } else if ((t.startsWith('{') || t.startsWith('[')) && depth < 5) {
              try {
                scanNested(jsonDecode(t), depth + 1);
              } on Object {
                // not JSON; ignore
              }
            }
            return;
          }
          if (node is Map) {
            for (final Object? v in node.values) {
              scanNested(v, depth + 1);
            }
          } else if (node is List) {
            for (final Object? v in node) {
              scanNested(v, depth + 1);
            }
          }
        }

        scanNested(value, 0);
      }
    } on Object {
      continue;
    }
  }
  if (candidates.isEmpty) return null;
  // §1399 (Okami 2027-01-01 15:14 CST Android, build
  // §1376–§1394: Failed to load posts, SessionDetect
  // ready): longest-wins let longer junk twins shadow
  // the real token. The HAR x-xsrf-token is 340 chars;
  // rank long candidates by closeness to that shape,
  // short cookie token last (§984 lone-short stays).
  candidates.sort((a, b) {
    final bool aLong = a.length >= 100;
    final bool bLong = b.length >= 100;
    if (aLong != bLong) return aLong ? -1 : 1;
    if (aLong) {
      return (a.length - 340).abs().compareTo((b.length - 340).abs());
    }
    return b.length.compareTo(a.length);
  });
  return candidates.first;
}

/// §1021: hidden-session leg, AnimeOnsen §982 shape.
/// The saved token can be stale/rotated or never have
/// been captured under a recognised storage key, and
/// Dio then answers no readable posts although the
/// site itself loads signed in. Run the read as a
/// page script standing on pawpalz.us: it scans the
/// page's own Web Storage for long opaque token
/// candidates (the HAR token shape), tries them as
/// `x-xsrf-token` inside the page — the token never
/// leaves the page — and posts back only status +
/// token presence + body. Saved token is the in-page
/// fallback candidate.
String pawpalzHiddenScript({required String url, String savedToken = ''}) =>
    '''
    const collect = () => {
      const found = [];
      const scan = (value, depth) => {
        if (depth > 5 || value == null) return;
        if (typeof value === 'string') {
          const t = value.trim().replace(/^Bearer\\s+/i, '');
          if (t.length >= 100 && /^[A-Za-z0-9._~+/=-]+\$/.test(t)) {
            found.push(t);
          } else if ((t.startsWith('{') || t.startsWith('[')) && depth < 5) {
            try { scan(JSON.parse(t), depth + 1); } catch (e) {}
          }
          return;
        }
        if (typeof value === 'object') {
          for (const k of Object.keys(value)) scan(value[k], depth + 1);
        }
      };
      for (const store of [window.localStorage, window.sessionStorage]) {
        try {
          for (let i = 0; i < store.length; i++) {
            const key = store.key(i) || '';
            // §1399: name-aware storage scan (Dart twin
            // §1389) — refresh/dateExpired/fcm twins in
            // storage crowded the try cap ahead of the
            // real token; the cookie scan was fixed
            // §1357, storage never was.
            const lower = key.toLowerCase();
            if (lower.includes('refresh') ||
                lower.includes('dateexpired') ||
                lower.includes('fcm')) continue;
            scan(store.getItem(key), 0);
          }
        } catch (e) {}
      }
      // §1134 PC: the desktop hidden profile may carry
      // the session only as a cookie (inline login and
      // hidden window are different stores), so scan
      // document.cookie for the same long-token shape.
      // §1357: name-aware like the Dart extractor
      // (§1349) — scanning every cookie let the
      // refresh/dateExpired twins and other long junk
      // crowd the 3-try cap ahead of the real token.
      try {
        for (const part of document.cookie.split(';')) {
          const eq = part.indexOf('=');
          if (eq <= 0) continue;
          const name = part.slice(0, eq).trim().toLowerCase();
          // §1434 (Okami 2027-01-01 21:26 CST Android,
          // build §1407–§1432: feed empty data=0
          // me=0 signed=true lens=340,988,340,340):
          // no *token-named candidate passed the §1412
          // /me probe, so the live token may sit under
          // another cookie name. Scan every long cookie
          // value except refresh/expiry/fcm twins; the
          // /me probe filters junk before feeding.
          if (name.includes('refresh') ||
              name.includes('dateexpired') ||
              name.includes('fcm')) continue;
          scan(decodeURIComponent(part.slice(eq + 1)), 0);
        }
      } catch (e) {}
      return [...new Set(found)].sort((a, b) =>
        Math.abs(a.length - 340) - Math.abs(b.length - 340));
    };
    // §1226 (Okami 2026-12-30 14:52 CST: «pawpalz aun
    // no funciona» PC, build §1190-§1221): readiness
    // answers on the committed document, before the
    // SPA writes its storage token, and one 1.5s
    // re-scan still raced it. Poll bounded ~8s for a
    // candidate; seeded storage answers instantly.
    const saved = ${jsonEncode(savedToken)};
    let candidates = collect();
    // §1321: a saved token already answers first;
    // polling ~8s for a live one only burns budget.
    for (let i = 0; i < 16 && !candidates.length && !saved; i++) {
      await new Promise((r) => setTimeout(r, 500));
      candidates = collect();
    }
    // §1226: the saved token goes FIRST — it is the
    // one Dio already trusted — then live-scan
    // candidates. §1193 put it last behind three
    // long junk strings, each burning its 6s abort,
    // so the runner timeout could kill the leg
    // before the real token ever ran. Cap total
    // tries at 3 inside the budget.
    const ordered = [];
    if (saved) ordered.push(saved);
    for (const c of candidates) {
      if (ordered.length >= 6) break;
      if (!ordered.includes(c)) ordered.push(c);
    }
    let status = 0;
    let body = '';
    let tries = 0;
    let dataCount = 0;
    // §1412 (Okami 2027-01-01 17:17 CST, HAR PawPalz
    // login Drive): capture starts already signed in
    // (no login POST; Cookie/Set-Cookie stripped in
    // export), and the SPA proves the session first:
    // GET /api/v1/me then GET /api/v1/feed?sort=recent
    // &page=1, both x-xsrf-token (340) + x-date, no
    // Cookie, authentication-status: active, feed
    // data=10. §1399 ranked candidates by shape, but
    // a 340 twin can still be stale (feed 200 data=0
    // signed=true). Probe candidates against /me
    // in-page (token never leaves) and feed the
    // active one first; me= names the verdict.
    let meActive = 0;
    const probeMe = async (token) => {
      try {
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), 3000);
        try {
          const res = await fetch('/api/v1/me', {
            // §1448 (Okami 2027-01-02 09:54 CST Android,
            // build §1433-§1445: reconnected before the
            // log, still me=0 data=0 signed=true
            // lens=340,988,340,340): the HARs are
            // sanitized exports with every Cookie line
            // stripped, so §1021/§1357 token-only was
            // never proven - the SPA fetch sends its
            // cookies same-origin by default. Probe and
            // feed each candidate WITH cookies first;
            // omit stays as the fallback leg.
            credentials: 'include',
            signal: ctl.signal,
            headers: {
              'accept': 'application/json, text/plain, */*',
              'x-date': new Date().toString().slice(0, 33),
              'x-xsrf-token': token,
            },
          });
          if (res.status !== 200) return false;
          // §1434: HAR /me carried authentication-status:
          // active; accept it and nested id shapes, not
          // only data.id, so me= never false-negatives.
          try {
            if (res.headers && res.headers.get &&
                res.headers.get('authentication-status') === 'active') {
              return true;
            }
          } catch (e) {}
          const parsed = JSON.parse(await res.text());
          const d = parsed && parsed.data;
          return !!(d && (d.id || d.user_id ||
            (d.user && d.user.id)));
        } finally { clearTimeout(timer); }
      } catch (e) { return false; }
    };
    if (ordered.length > 1) {
      const active = [];
      const rest = [];
      for (const token of ordered.slice(0, 4)) {
        if (await probeMe(token)) { active.push(token); meActive++; }
        else rest.push(token);
      }
      ordered.length = 0;
      ordered.push(...active, ...rest);
    } else if (ordered.length === 1 && await probeMe(ordered[0])) {
      meActive = 1;
    }
    // §1357 (Okami 2027-01-01 09:24 CST PC log, build
    // §1344–§1351): tries=3 data=0 even right after
    // SessionSave saved — the §1349 limit fired. The
    // HAR feed carries NO Cookie: auth is the long
    // x-xsrf-token alone. Dio replayed the whole jar
    // (§984 belt) and this leg fetched credentials
    // include, so a stale laravel/guest cookie could
    // judge the request before the token (class
    // §1352). Token-only first; one include retry of
    // the best candidate keeps the cookie leg honest.
    const tryToken = async (token, credentials) => {
      tries++;
      try {
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), 4000);
        try {
          const res = await fetch(${jsonEncode(url)}, {
          credentials: credentials,
          signal: ctl.signal,
          headers: {
            'accept': 'application/json, text/plain, */*',
            'x-date': new Date().toString().slice(0, 33),
            'x-xsrf-token': token,
          },
          });
          status = res.status;
          body = await res.text();
        } finally { clearTimeout(timer); }
        if (status === 200) {
          try {
            const parsed = JSON.parse(body);
            const d = parsed && parsed.data;
            dataCount = Array.isArray(d) ? d.length
              : (d && typeof d === 'object' ? Object.keys(d).length : 0);
          } catch (e) {}
        }
      } catch (e) {
        status = 0;
        body = '';
      }
      return dataCount > 0;
    };
    let cred = 'include';
    for (const token of ordered) {
      if (await tryToken(token, 'include')) break;
    }
    let rotated = false;
    if (!dataCount && ordered.length) {
      // §1357/§1389 (Okami 2027-01-01 14:05 CST PC,
      // build §1352–§1375: feed hidden empty tries=3
      // data=0 token=present, SessionDetect ready +
      // SessionSave saved, retry identical; log has
      // no lens=, so that PC binary predates §1357):
      // the SPA refreshes its token after load
      // (refreshToken/dateExpiredToken cookies) and
      // one 2.5 s rescan still raced it on desktop,
      // where readiness answers on the committed
      // document. Poll bounded ~10 s for a candidate
      // not already tried (rotation), trying each
      // new one token-only as it appears. Worst case
      // 8 fetches x 4 s + 10 s poll + include fits
      // the 55 s runner bound (§1381).
      for (let i = 0; i < 20 && !dataCount && tries < 8; i++) {
        await new Promise((r) => setTimeout(r, 500));
        for (const c of collect()) {
          if (tries >= 8) break;
          if (ordered.includes(c)) continue;
          rotated = true;
          ordered.push(c);
          if (await tryToken(c, 'include')) break;
        }
      }
    }
    if (!dataCount && ordered.length) {
      // §1448: token-only fallback, best candidate.
      cred = 'omit';
      await tryToken(ordered[0], 'omit');
    }
    const signed = /token=|just_logged_in|logout/i.test(document.cookie || '') ||
      !!document.querySelector('a[href*="logout"]');
    post(JSON.stringify({
      status: status,
      hasToken: ordered.length > 0,
      tries: tries,
      dataCount: dataCount,
      rotated: rotated,
      signed: signed,
      me: meActive,
      cred: cred,
      lens: ordered.map((t) => t.length).join(','),
      body: body,
    }));
    ''';

/// JS `Date.toString()` shape the HARs carry in
/// `x-date`, in local time with its GMT offset.
String pawpalzXDate(DateTime now) {
  const List<String> days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const List<String> months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  String two(int value) => value.toString().padLeft(2, '0');
  final Duration offset = now.timeZoneOffset;
  final String sign = offset.isNegative ? '-' : '+';
  final int absMinutes = offset.inMinutes.abs();
  return '${days[now.weekday - 1]} ${months[now.month - 1]} '
      '${two(now.day)} ${now.year} '
      '${two(now.hour)}:${two(now.minute)}:${two(now.second)} '
      'GMT$sign${two(absMinutes ~/ 60)}${two(absMinutes % 60)}';
}

/// §1170: duplicate cookie names (host + domain
/// twins, §1164 pattern) collapse first-wins, the
/// same pair the seeded hidden leg sends — Dio used
/// to replay the jar verbatim, twins included, so
/// the two legs could present different sessions.
String? pawpalzDedupedCookie(Map<String, String>? headers) {
  // §1349 sister sweep (§1329/§1345): merge every
  // cookie-cased jar, later jar wins per name,
  // first wins inside one jar — the last jar alone
  // could shadow the just-saved token cookie.
  final Map<String, String> jar = {};
  for (final MapEntry<String, String> entry in (headers ?? const {}).entries) {
    if (entry.key.toLowerCase() != 'cookie' || entry.value.trim().isEmpty) {
      continue;
    }
    final Set<String> inJar = {};
    for (final String pair in entry.value.split(';')) {
      final int eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final String name = pair.substring(0, eq).trim();
      final String value = pair.substring(eq + 1).trim();
      if (name.isNotEmpty && value.isNotEmpty && inJar.add(name)) {
        jar[name] = value;
      }
    }
  }
  if (jar.isEmpty) return null;
  return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

Map<String, String> pawpalzApiHeaders(
  Map<String, String>? sessionHeaders, {
  DateTime? now,
}) {
  final String? xsrf = pawpalzXsrfTokenFromHeaders(sessionHeaders);
  // §984: the saved website-session cookie rides
  // explicitly on every API call, not only as the Dio
  // base header a transport can regenerate away.
  final String? cookie = pawpalzDedupedCookie(sessionHeaders);
  // §1448 (Okami 2027-01-02 09:54 CST Android, build
  // §1433-§1445: reconnected, still me=0 data=0): the
  // HARs are sanitized (every Cookie line stripped),
  // so §1357 token-only was never proven and the
  // §984 cookie belt returns beside the long token,
  // the shape the SPA itself sends same-origin.
  return {
    'Accept': 'application/json, text/plain, */*',
    'Referer': 'https://www.pawpalz.us/',
    'Origin': 'https://www.pawpalz.us',
    'Content-Type': 'application/json',
    'x-date': pawpalzXDate(now ?? DateTime.now()),
    if (xsrf != null) 'x-xsrf-token': xsrf,
    if (cookie != null) 'Cookie': cookie,
  };
}

/// §984: whether the saved session carries a cookie at
/// all (presence only, for the PawPalzFeed log leg).
bool pawpalzSessionHasCookie(Map<String, String>? headers) =>
    pawpalzApiHeaders(headers).containsKey('Cookie');

/// §1161 hidden like: token scanned in page or saved
/// candidate, envelope outcome/status/hasToken only.
String pawpalzLikeHiddenScript({
  required String type,
  required int itemId,
  required bool like,
  String savedToken = '',
}) {
  final String url = like
      ? '/api/v1/like'
      : '/api/v1/like?item_id=$itemId&item_type=$type';
  final String body = jsonEncode({
    'item_id': itemId,
    'item_type': type,
    'reaction_id': 1,
  });
  return '''
    try {
      const found = [];
      const scan = (v, d) => {
        if (d > 5 || v == null) return;
        if (typeof v === 'string') {
          const s = v.trim().replace(/^Bearer\\s+/i, '');
          if (s.length >= 100 && /^[A-Za-z0-9._~+/=-]+\$/.test(s)) found.push(s);
          else if ((s.startsWith('{') || s.startsWith('[')) && d < 5) {
            try { scan(JSON.parse(s), d + 1); } catch(e) {}
          }
          return;
        }
        if (typeof v === 'object') for (const k of Object.keys(v)) scan(v[k], d + 1);
      };
      for (const store of [window.localStorage, window.sessionStorage]) {
        try { for (let i = 0; i < store.length; i++) {
          const key = store.key(i) || '';
          const lower = key.toLowerCase();
          if (lower.includes('refresh') || lower.includes('dateexpired') ||
              lower.includes('fcm')) continue;
          scan(store.getItem(key), 0);
        } } catch(e) {}
      }
      try {
        for (const part of document.cookie.split(';')) {
          const eq = part.indexOf('=');
          if (eq <= 0) continue;
          const name = part.slice(0, eq).trim().toLowerCase();
          // §1448: §1434 widened the feed scan to every
          // long cookie value; the like twin never got it.
          if (name.includes('refresh') ||
              name.includes('dateexpired') ||
              name.includes('fcm')) continue;
          scan(decodeURIComponent(part.slice(eq + 1)), 0);
        }
      } catch(e) {}
      const saved = ${jsonEncode(savedToken)};
      // §1170: dedupe, bound the tries, and guarantee
      // the saved token one of them (feed twin above);
      // an unbounded scan could burn the whole leg.
      // §1226: saved token first, cap 3 total (feed twin).
      const ordered = [];
      if (saved) ordered.push(saved);
      for (const c of [...new Set(found)].sort((a, b) =>
          Math.abs(a.length - 340) - Math.abs(b.length - 340))) {
        if (ordered.length >= 4) break;
        if (!ordered.includes(c)) ordered.push(c);
      }
      let lastStatus = 0;
      // §1448: cookies first like the SPA (feed twin).
      const attempts = ordered.map((t) => [t, 'include']);
      if (ordered.length) attempts.push([ordered[0], 'omit']);
      for (const [token, credentials] of attempts) {
        const ctl = new AbortController();
        const timer = setTimeout(() => ctl.abort(), 5000);
        let res;
        try {
          res = await fetch(${jsonEncode(url)}, {
          method: '${like ? 'POST' : 'DELETE'}', credentials: credentials,
          signal: ctl.signal,
          headers: {'content-type':'application/json','x-xsrf-token':token},
          ${like ? 'body: ${jsonEncode(body)},' : ''}
          });
          lastStatus = res.status;
          try {
            const j = await res.json();
          if (j && j.data && j.data.is_liked === ${like ? 'true' : 'false'}) {
              post(JSON.stringify({outcome:'ok',status:res.status,hasToken:true}));
              return;
            }
          } catch(e) {}
        } finally { clearTimeout(timer); }
      }
      post(JSON.stringify({outcome: ordered.length ? 'unconfirmed' : 'no-token', status:lastStatus, hasToken: ordered.length > 0}));
    } catch(e) { post(JSON.stringify({outcome:'error',status:0,hasToken:false})); }
    ''';
}
