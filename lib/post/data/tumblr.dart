import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

/// §660 Tumblr guest Gallery: a public blog's native RSS
/// (`<blog>.tumblr.com/rss`) is guest-readable, no account
/// or API key. There is no anonymous global Tumblr home in
/// the app: the blog is the identity username, the blog
/// subdomain host, or a `user:<blog>` search. Without a
/// blog the old generic Danbooru client asked
/// www.tumblr.com/posts.json and answered HTTP 404.
String? tumblrBlogName({
  String? username,
  required String host,
  String tags = '',
}) {
  final RegExpMatch? user = RegExp(
    r'(?:^|\s)(?:user|artist):([A-Za-z0-9_-]+)',
  ).firstMatch(tags);
  String? blog = user?.group(1) ?? username?.trim();
  if (blog == null || blog.isEmpty) {
    final String name = Uri.tryParse(host)?.host.toLowerCase() ?? '';
    if (name.endsWith('.tumblr.com') && name != 'www.tumblr.com') {
      blog = name.substring(0, name.length - '.tumblr.com'.length);
    }
  }
  // §681: @name / name.tumblr.com / blog URL all mean
  // the same blog username.
  return blog == null ? null : normalizeTumblrBlogUsername(blog);
}

String tumblrRssUrl(String blog, int page) =>
    'https://$blog.tumblr.com/rss${page > 1 ? '?offset=${(page - 1) * 20}' : ''}';

String _text(String xml, String tag) {
  final RegExpMatch? m = RegExp(
    '<$tag>(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?</$tag>',
    dotAll: true,
  ).firstMatch(xml);
  return (m?.group(1) ?? '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}

List<Post> tumblrPostsFromRss(String xml, {required String blog}) {
  final List<Post> posts = [];
  for (final RegExpMatch item in RegExp(
    r'<item>(.*?)</item>',
    dotAll: true,
  ).allMatches(xml)) {
    final String body = item.group(1) ?? '';
    final String link = _text(body, 'link');
    final String title = _text(body, 'title');
    final String description = _text(body, 'description');
    final String? image = RegExp(
      r'<img[^>]+src="([^"]+)"',
    ).firstMatch(description)?.group(1);
    final int id = link.hashCode.abs() % 900000000 + 100000000;
    posts.add(
      Post(
        id: id,
        file: image,
        sample: image,
        preview: image,
        width: 1000,
        height: 1000,
        ext: image == null ? 'txt' : 'jpg',
        size: 0,
        variants: null,
        tags: {
          'general': [
            for (final RegExpMatch c in RegExp(
              r'<category>(.*?)</category>',
              dotAll: true,
            ).allMatches(body))
              (c.group(1) ?? '').trim().replaceAll(' ', '_'),
          ],
          'artist': [blog],
        },
        uploaderId: 0,
        uploaderName: blog,
        createdAt:
            DateTime.tryParse(_text(body, 'pubDate')) ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: [
          title,
          description.replaceAll(RegExp(r'<[^>]+>'), ' ').trim(),
        ].where((s) => s.isNotEmpty).join('\n\n'),
        sources: [if (link.isNotEmpty) link],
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
  return posts;
}

/// §763 (Okami 2026-12-19): signed-in Home is the
/// Tumblr dashboard feed, not the user's own blog.
/// Parse dashboard cards: media images with their post
/// link nearby; avatar/logo assets skipped. Exact
/// pagination needs a sanitized HAR of the dashboard.
/// §817 (Okami 2026-12-20 14:34 CST): dashboard cards
/// duplicated — the same image appears at several sizes
/// (srcset/JSON: `_s100x200`, `_s400x600`, `_s1280x1920`
/// or `/s540x810/` path segment), each a distinct URL.
/// Identity is the image without its size variant; the
/// largest variant seen wins so cards are not blurry.
String tumblrMediaKey(String url) {
  final String clean = url.split('?').first.toLowerCase();
  // §820 (Okami 2026-12-20 15:24 CST, Hot still
  // duplicated on §817): modern renditions differ in
  // more than the size segment — each size carries its
  // own leading hash and filename hash
  // (`/<hash>/<id>-<hex>/s540x810/<hash>.jpg`), so the
  // §817 key still saw distinct images. The stable
  // identity is the `<id>-<hex>` segment.
  final RegExpMatch? modern = RegExp(
    r'media\.tumblr\.com/[0-9a-f]+/([0-9a-f]+-[0-9a-f]+)/s\d+x\d+/',
  ).firstMatch(clean);
  if (modern != null) return 'tumblr-media:${modern.group(1)}';
  // Legacy renditions: `tumblr_<id>_<size>.jpg` (75sq,
  // 100, 250, 400, 500, 540, 1280) and `_s<w>x<h>`
  // suffixes, on any numbered CDN host.
  return clean
      .replaceAll(RegExp(r'://\d+\.media\.tumblr\.com'), '://media.tumblr.com')
      .replaceAll(RegExp(r'_s\d+x\d+(?=\.)'), '')
      .replaceAll(
        RegExp(r'_(?:\d+sq|75|100|250|400|500|540|640|1280)(?=\.)'),
        '',
      )
      .replaceAll(RegExp(r'/s\d+x\d+/'), '/');
}

int _tumblrMediaWidth(String url) =>
    int.tryParse(RegExp(r'[_/]s(\d+)x\d+').firstMatch(url)?.group(1) ?? '') ??
    int.tryParse(
      RegExp(r'_(\d+)(?:sq)?(?=\.)').firstMatch(url)?.group(1) ?? '',
    ) ??
    100000;

List<Post> tumblrPostsFromDashboardHtml(String html) {
  final List<Post> posts = [];
  final Map<String, int> seenAt = {};
  final String unescaped = html.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
  for (final RegExpMatch match in RegExp(
    r'https?://(?:\d+\.)?media\.tumblr\.com/[^\s"<>\\]+?\.(?:jpg|jpeg|png|gif|webp)(?:\?[^\s"<>\\]*)?',
    caseSensitive: false,
  ).allMatches(unescaped)) {
    final String image = match.group(0) ?? '';
    final String lower = image.toLowerCase();
    if (lower.contains('avatar') || lower.contains('logo')) continue;
    final String key = tumblrMediaKey(image);
    final int? existing = seenAt[key];
    if (existing != null &&
        _tumblrMediaWidth(posts[existing].file ?? '') >=
            _tumblrMediaWidth(image)) {
      continue;
    }
    final int from = (match.start - 2000).clamp(0, unescaped.length);
    final int to = (match.end + 2000).clamp(0, unescaped.length);
    final String segment = unescaped.substring(from, to);
    final String? link = RegExp(
      r'https?://[A-Za-z0-9_-]+\.tumblr\.com/post/\d+[^\s"<>\\]*',
    ).firstMatch(segment)?.group(0);
    final String? blog = link == null
        ? null
        : Uri.tryParse(link)?.host.split('.').first;
    final Post post = Post(
      id: key.hashCode.abs() % 900000000 + 100000000,
      file: image,
      sample: image,
      preview: image,
      width: 1000,
      height: 1000,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: {
        'general': const [],
        'artist': [if (blog != null && blog != 'www') blog],
      },
      uploaderId: 0,
      uploaderName: blog == null || blog == 'www' ? 'Tumblr' : blog,
      createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.q,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: [link ?? image],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
    if (existing != null) {
      posts[existing] = post;
    } else {
      seenAt[key] = posts.length;
      posts.add(post);
    }
    if (posts.length >= 60) break;
  }
  return posts;
}

/// §978 (Okami 2026-12-24, 15 HAR de Tumblr): the
/// signed-in site answers its own JSON API with the
/// saved website session — dashboard timeline,
/// for_you, hubs (tags followed), explore trending
/// and per-type explore (text/photos/gifs/quotes/
/// audio/video), user likes, blog posts, following,
/// followed tags and like/unlike + follow/unfollow
/// writes with `x-csrf`. No API key invented; guest
/// keeps the public blog RSS above.
const String tumblrApiBase = 'https://www.tumblr.com/api/v2';
const String tumblrBlogFields =
    '?advertiser_name,?avatar,?blog_view_url,?can_be_followed,'
    '?description_npf,?followed,?is_adult,?is_member,name,'
    '?primary,?subscribed,?theme,?title,url,?uuid';

/// Route for a Gallery tags query, or null when the
/// captures prove no route (free-text search).
({String path, Map<String, String> query})? tumblrApiRouteForTags(
  String tags, {
  String? username,
}) {
  final List<String> tokens = tags
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();
  String? blog;
  String? type;
  bool hot = false;
  bool likes = false;
  bool mine = false;
  String? section;
  final List<String> rest = [];
  for (final String token in tokens) {
    if (token.startsWith('user:') || token.startsWith('artist:')) {
      blog = token.split(':').last;
    } else if (token.startsWith('type:')) {
      type = token.substring(5);
    } else if (token == 'order:score' ||
        token == 'order:hot' ||
        token == 'tumblr:hot' ||
        token == 'tumblr:trending') {
      hot = true;
    } else if (token == 'fav:me' ||
        token == 'my:likes' ||
        token == 'tumblr:likes') {
      likes = true;
    } else if (token == 'me' ||
        token == 'my_profile' ||
        token == 'profile:me') {
      mine = true;
    } else if (token == 'tumblr:recommended' || token == 'tumblr:for_you') {
      section = 'tabs/for_you';
    } else if (token == 'tumblr:hubs' ||
        token == 'tumblr:tags' ||
        token == 'following:tags') {
      section = 'timeline/hubs';
    } else if (token == 'tumblr:following' || token == 'following:me') {
      section = 'timeline/dashboard';
    } else if (!token.contains(':')) {
      rest.add(token);
    }
  }
  final Map<String, String> base = {
    'fields[blogs]': tumblrBlogFields,
    'reblog_info': 'true',
  };
  if (likes) {
    return (
      path: 'user/likes',
      query: {...base, 'sort_order': 'desc', 'limit': '21'},
    );
  }
  if (mine) blog ??= username;
  if (blog != null && blog.isNotEmpty) {
    return (
      path: 'blog/${normalizeTumblrBlogUsername(blog)}/posts',
      query: {...base, 'npf': 'true', 'include_pinned_posts': 'true'},
    );
  }
  const Map<String, String> types = {
    'image': 'photos',
    'photo': 'photos',
    'photos': 'photos',
    'gif': 'gifs',
    'gifs': 'gifs',
    'video': 'video',
    'audio': 'audio',
    'music': 'audio',
    'reading': 'text',
    'text': 'text',
    'quote': 'quotes',
    'quotes': 'quotes',
  };
  if (type != null && types.containsKey(type)) {
    return (path: 'explore/posts/${types[type]}', query: base);
  }
  if (section != null) {
    return (
      path: section,
      query: {...base, if (section == 'tabs/for_you') 'notes_info': 'false'},
    );
  }
  if (rest.isNotEmpty) {
    // §978 search HAR: timeline/search, mode top
    // (order:score) or recent, cursor-paginated.
    return (
      path: 'timeline/search',
      query: {
        ...base,
        'limit': '20',
        'days': '0',
        'query': rest.join(' '),
        'mode': hot ? 'top' : 'recent',
        'timeline_type': 'post',
        'skip_component': 'blog_search',
        'query_source': 'search_box_typed_query',
        'post_role': 'any',
      },
    );
  }
  if (hot) return (path: 'explore/trending', query: base);
  return (
    path: 'timeline/dashboard',
    query: {...base, 'wrapped-timeline': 'true'},
  );
}

/// §1304 (Okami 2026-12-31 13:15 CST PC: «Sigue sin
/// cargar tumblr incluso con consumer key y consumer
/// secret key»): §1287 only connected OAuth; reads
/// still rode the website session (log: callback
/// captured, then Dio timeline/dashboard 401 and the
/// hidden leg timing out seeded=23). With a connected
/// OAuth session the official API is the first leg
/// for the routes it really has — dashboard, likes,
/// blog posts, tagged — Bearer only, no cookies.
/// Internal-only routes (for_you, hubs, explore)
/// keep the website-session legs; nothing invented.
({String path, Map<String, String> query})? tumblrOAuthApiRoute(
  ({String path, Map<String, String> query}) route, {
  required int page,
}) {
  final Map<String, String> pageQuery = {
    'limit': '20',
    if (page > 1) 'offset': '${(page - 1) * 20}',
    'npf': 'true',
    'reblog_info': 'true',
  };
  switch (route.path) {
    case 'timeline/dashboard':
      return (path: 'user/dashboard', query: pageQuery);
    case 'user/likes':
      return (path: 'user/likes', query: pageQuery);
    case 'timeline/search':
      final String query = (route.query['query'] ?? '').trim();
      if (query.isEmpty || page > 1) return null;
      return (
        path: 'tagged',
        query: {'tag': query, 'limit': '20', 'npf': 'true'},
      );
    default:
      if (route.path.startsWith('blog/') && route.path.endsWith('/posts')) {
        return (path: route.path, query: pageQuery);
      }
      return null;
  }
}

/// §1326 (Okami 2026-12-31 19:01 CST PC build
/// §1310–§1321: «Tumblr ya carga pero incompleto y
/// con thumbnails de muy baja calidad», grid ending
/// in «No more posts» after one page): dashboard,
/// likes and blog posts paginate the official API
/// by offset, so page 2+ must not wait for a website
/// cursor (`nextHref`) the OAuth answer never mints
/// for the client chain — that returned [] and the
/// grid honestly-but-wrongly ended. Tagged keeps
/// its cursor (`_links.next`), followed with Bearer.
bool tumblrOAuthOffsetPaginated(
  ({String path, Map<String, String> query}) route,
) {
  final ({String path, Map<String, String> query})? api = tumblrOAuthApiRoute(
    route,
    page: 2,
  );
  return api != null && api.query.containsKey('offset');
}

/// §1446 (Okami 2027-01-02 09:48 CST, Android build
/// §1433–§1445: corazón ya visible pero «El scroll
/// no funciona en tumblr», All/Video en «No more
/// posts» tras una página): cursor routes (explore/
/// trending, for_you, hubs, search, website-session
/// dashboard) kept their nextHref chain in a
/// per-client in-memory map. A stored first page
/// reopened on a fresh client (new build, restart,
/// identity rebuild) scrolled to page 2 with an
/// empty chain and the client silently returned []
/// — the grid honestly-but-wrongly ended. The chain
/// is shared across clients per identity and a
/// missing link is rebuilt by refetching the
/// previous page, never by declaring the end.
bool tumblrCursorChainMissing(List<String?> chain, int page) =>
    page > 1 && (page - 2 >= chain.length || chain[page - 2] == null);

/// §1326 thumbnail tier: the grid tile is ~200 CSS px
/// on PC (more on tablet/phone zoom), so the smallest
/// rendition (75–100 px in NPF media / alt_sizes.last)
/// painted visibly blurry. Preview/sample take the
/// smallest rendition at least 500 px wide, else the
/// largest available; `file` stays the largest.
const int tumblrPreviewMinWidth = 500;

String? tumblrPreviewUrlFromMedia(Object? media) {
  if (media is Map) return _tbStr(media, 'url');
  if (media is! List) return null;
  Map<dynamic, dynamic>? best;
  Map<dynamic, dynamic>? adequate;
  for (final Object? m in media) {
    if (m is! Map || _tbStr(m, 'url') == null) continue;
    final int width = _tbInt(m['width']);
    if (best == null || width > _tbInt(best['width'])) best = m;
    if (width >= tumblrPreviewMinWidth &&
        (adequate == null || width < _tbInt(adequate['width']))) {
      adequate = m;
    }
  }
  final Map<dynamic, dynamic>? chosen = adequate ?? best;
  return chosen == null ? null : _tbStr(chosen, 'url');
}

/// Like target registry: Post.id is a stable hash, the
/// account write needs id/reblog_key/blog/placement.
final Map<int, ({String id, String reblogKey, String blog, String placementId})>
_tumblrLikeTargets = {};

({String id, String reblogKey, String blog, String placementId})?
tumblrLikeTargetForPost(int postId) => _tumblrLikeTargets[postId];

/// §1408 (Okami 2027-01-01 16:41 CST, Android):
/// «En android no funciona solo con login, pero con
/// consumer key si me cargo aunque sin funcion de
/// like». The OAuth feed leg loads, so the grant is
/// alive; the like leg was the odd one out — a single
/// JSON-map POST (Dio encodes a bare Map as JSON) with
/// the id as a string and no 401 force-refresh retry,
/// unlike the feed leg (§1304 attempt loop). The
/// official API write takes form parameters with a
/// numeric id. Values never logged.
Map<String, Object> tumblrOAuthLikeForm(
  ({String id, String reblogKey, String blog, String placementId}) target,
) => {
  'id': int.tryParse(target.id) ?? target.id,
  'reblog_key': target.reblogKey,
};

bool tumblrOAuthLikeConfirmed(int? statusCode, Object? data) =>
    statusCode == 200 &&
    data is Map &&
    data['meta'] is Map &&
    (data['meta'] as Map)['status'] == 200;

String? _tbStr(Map<dynamic, dynamic> map, String key) {
  final Object? value = map[key];
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

int _tbInt(Object? value) =>
    value is int ? value : int.tryParse('${value ?? ''}') ?? 0;

/// §1140 (Okami 2026-12-28 11:39 CST, PC: «Tumblr da
/// error» con sesión guardada): Dio can hand the JSON
/// body back as a String, and wrapped-timeline rows can
/// nest the post under `post:` — both read as an empty
/// feed and the honest reconnect error, session or not.
String tumblrApiShape(Object? data) {
  Object? value = data;
  if (value is String) {
    try {
      value = jsonDecode(value);
    } on Object {
      return 'string-undecodable';
    }
  }
  if (value is! Map) return 'not-map';
  final Object? meta = value['meta'];
  final Object? response = value['response'];
  final String status = meta is Map ? '${meta['status']}' : 'none';
  final String keys = response is Map
      ? (response.keys.map((k) => '$k').toList()..sort()).join(',')
      : 'none';
  return 'meta=$status responseKeys=$keys';
}

({List<Post> posts, String? nextHref}) tumblrPostsFromApiJson(Object? data) {
  final List<Post> posts = [];
  String? nextHref;
  if (data is String) {
    try {
      data = jsonDecode(data);
    } on Object {
      return (posts: posts, nextHref: null);
    }
  }
  if (data is! Map) return (posts: posts, nextHref: null);
  final Object? response = data['response'];
  // §1327 enmienda (Okami 2026-12-31 19:04 CST PC log:
  // leg=oauth outcome=empty route=tagged posts=0, then
  // website timeline/search 401 Dio+hidden): official
  // /v2/tagged answers `response` as a BARE LIST of
  // posts, unlike dashboard/likes/blog `response.posts`
  // — the Map-only gate below read a full 200 as empty
  // and the client fell through to the website search
  // leg, which 401s on the saved cookie. Bare list IS
  // the elements; no _links cursor rides it (the
  // client mints the official `before` cursor).
  if (response is List) {
    return _tumblrPostsFromElements(response, nextHref: null);
  }
  if (response is! Map) return (posts: posts, nextHref: null);
  final Object? timeline = response['timeline'];
  List<dynamic> elements = const [];
  // §985 (Okami 2026-12-24 16:28 CST: «tumblr
  // tampoco», dashboard sin posts con sesión): the
  // timeline can also arrive as a bare list or under
  // response.elements — a 200 with rows the parser
  // skipped read exactly like no session.
  if (timeline is List) {
    elements = timeline;
  } else if (response['elements'] is List) {
    elements = response['elements'] as List;
  } else if (timeline is Map) {
    if (timeline['elements'] is List) {
      elements = timeline['elements'] as List;
    }
    final Object? links = timeline['links'];
    if (links is Map && links['next'] is Map) {
      nextHref = _tbStr(links['next'] as Map, 'href');
    }
  } else if (response['likedPosts'] is List ||
      response['liked_posts'] is List) {
    // §1304: official API names it liked_posts.
    elements = (response['likedPosts'] ?? response['liked_posts']) as List;
    final Object? links = response['links'];
    if (links is Map && links['next'] is Map) {
      nextHref = _tbStr(links['next'] as Map, 'href');
    }
  } else if (response['posts'] is List) {
    elements = response['posts'] as List;
  }
  // §1326: official API cursor lives in `_links.next`
  // (tagged/dashboard), website timeline in `links`.
  if (nextHref == null) {
    for (final String key in ['_links', 'links']) {
      final Object? links = response[key];
      if (links is Map && links['next'] is Map) {
        nextHref = _tbStr(links['next'] as Map, 'href');
        if (nextHref != null) break;
      }
    }
  }
  return _tumblrPostsFromElements(elements, nextHref: nextHref);
}

({List<Post> posts, String? nextHref}) _tumblrPostsFromElements(
  List<dynamic> elements, {
  required String? nextHref,
}) {
  final List<Post> posts = [];
  for (final Object? element in elements) {
    if (element is! Map) continue;
    // §1140: wrapped rows nest the post itself.
    final Map<dynamic, dynamic> raw = element['post'] is Map
        ? element['post'] as Map
        : element;
    // §985: rows without objectType but with the post
    // shape (blog + id + content/trail) are posts;
    // ads/carousels carry neither and stay out.
    final bool postShaped =
        raw['objectType'] == 'post' ||
        (raw['objectType'] == null &&
            (_tbStr(raw, 'blogName') != null ||
                _tbStr(raw, 'blog_name') != null ||
                _tbStr(raw, 'idString') != null ||
                _tbStr(raw, 'id_string') != null) &&
            (raw['content'] is List ||
                raw['trail'] is List ||
                raw['photos'] is List ||
                _tbStr(raw, 'type') != null));
    if (!postShaped) continue;
    final String blog =
        _tbStr(raw, 'blogName') ?? _tbStr(raw, 'blog_name') ?? 'Tumblr';
    final String idString =
        _tbStr(raw, 'idString') ??
        _tbStr(raw, 'id_string') ??
        '${raw['id'] ?? ''}';
    String? file;
    String? preview;
    String ext = 'txt';
    int width = 1000;
    int height = 1000;
    final List<String> texts = [];
    void considerMedia(Object? media, {bool video = false}) {
      if (media is! List) return;
      Map<dynamic, dynamic>? best;
      for (final Object? m in media) {
        if (m is! Map || _tbStr(m, 'url') == null) continue;
        if (best == null || _tbInt(m['width']) > _tbInt(best['width'])) {
          best = m;
        }
      }
      if (best == null || file != null) return;
      file = _tbStr(best, 'url');
      // §1326: never the smallest rendition.
      preview = tumblrPreviewUrlFromMedia(media) ?? file;
      width = _tbInt(best['width']) > 0 ? _tbInt(best['width']) : 1000;
      height = _tbInt(best['height']) > 0 ? _tbInt(best['height']) : 1000;
      final String type = _tbStr(best, 'type') ?? '';
      ext = video
          ? 'mp4'
          : type.contains('gif')
          ? 'gif'
          : type.contains('png')
          ? 'png'
          : 'jpg';
    }

    void walkBlocks(Object? blocks) {
      if (blocks is! List) return;
      for (final Object? block in blocks) {
        if (block is! Map) continue;
        switch (block['type']) {
          case 'text':
            final String? text = _tbStr(block, 'text');
            if (text != null) texts.add(text);
          case 'image':
            considerMedia(block['media']);
          case 'video':
            final Object? media = block['media'];
            if (file == null && (media is Map || media is List)) {
              // §1326: media can be a rendition list;
              // poster takes the §1326 preview tier,
              // never poster.first/smallest.
              final Map<dynamic, dynamic>? best = media is Map
                  ? media
                  : (media! as List)
                        .whereType<Map<dynamic, dynamic>>()
                        .fold<Map<dynamic, dynamic>?>(
                          null,
                          (a, m) =>
                              a == null ||
                                  _tbInt(m['width']) > _tbInt(a['width'])
                              ? m
                              : a,
                        );
              file =
                  (best == null ? null : _tbStr(best, 'url')) ??
                  _tbStr(block, 'url');
              preview = tumblrPreviewUrlFromMedia(block['poster']) ?? file;
              width = best != null && _tbInt(best['width']) > 0
                  ? _tbInt(best['width'])
                  : 1000;
              height = best != null && _tbInt(best['height']) > 0
                  ? _tbInt(best['height'])
                  : 1000;
              ext = 'mp4';
            }
          case 'audio':
            if (file == null) {
              file = _tbStr(block, 'url');
              preview = tumblrPreviewUrlFromMedia(block['poster']);
              ext = 'mp3';
              final String? title = _tbStr(block, 'title');
              if (title != null) texts.add(title);
            }
          case 'link':
            // §1326: link posts painted the bare `t`
            // placeholder; their poster is the cover.
            preview ??= tumblrPreviewUrlFromMedia(block['poster']);
            final String? title = _tbStr(block, 'title');
            if (title != null) texts.add(title);
          case 'poll':
            final String? question = _tbStr(block, 'question');
            if (question != null) texts.add(question);
        }
      }
    }

    walkBlocks(raw['content']);
    final Object? trail = raw['trail'];
    if (trail is List) {
      for (final Object? item in trail) {
        if (item is Map) walkBlocks(item['content']);
      }
    }
    // §1304: official API legacy shape (no NPF):
    // photos[].original_size/alt_sizes, video_url,
    // caption/body/title text.
    if (file == null && raw['photos'] is List) {
      for (final Object? photo in raw['photos'] as List) {
        if (photo is! Map) continue;
        final Object? original = photo['original_size'];
        if (original is Map && _tbStr(original, 'url') != null) {
          file = _tbStr(original, 'url');
          width = _tbInt(original['width']) > 0
              ? _tbInt(original['width'])
              : 1000;
          height = _tbInt(original['height']) > 0
              ? _tbInt(original['height'])
              : 1000;
          ext = file!.toLowerCase().contains('.gif') ? 'gif' : 'jpg';
          // §1326: alt_sizes.last is the 75px tier.
          preview =
              tumblrPreviewUrlFromMedia([
                if (photo['alt_sizes'] is List) ...(photo['alt_sizes'] as List),
                original,
              ]) ??
              file;
          break;
        }
      }
    }
    if (file == null && _tbStr(raw, 'video_url') != null) {
      file = _tbStr(raw, 'video_url');
      preview = _tbStr(raw, 'thumbnail_url') ?? file;
      ext = 'mp4';
    }
    if (texts.isEmpty) {
      for (final String key in ['title', 'caption', 'body']) {
        final String? text = _tbStr(raw, key);
        if (text != null) {
          texts.add(text.replaceAll(RegExp(r'<[^>]+>'), ' ').trim());
        }
      }
    }
    final int id = 'tumblr:$idString'.hashCode.abs() % 900000000 + 100000000;
    final String? reblogKey =
        _tbStr(raw, 'reblogKey') ?? _tbStr(raw, 'reblog_key');
    if (idString.isNotEmpty && reblogKey != null) {
      _tumblrLikeTargets[id] = (
        id: idString,
        reblogKey: reblogKey,
        blog: blog,
        placementId: _tbStr(raw, 'placementId') ?? '',
      );
    }
    final int timestamp = _tbInt(raw['timestamp']);
    posts.add(
      Post(
        id: id,
        file: file,
        sample: preview ?? file,
        preview: preview ?? file,
        width: width,
        height: height,
        ext: ext,
        size: 0,
        variants: null,
        tags: {
          'general': [
            if (raw['tags'] is List)
              for (final Object? tag in raw['tags'] as List)
                '$tag'.replaceAll(' ', '_'),
          ],
          'artist': [blog],
        },
        uploaderId: 0,
        uploaderName: blog,
        createdAt: timestamp > 0
            ? DateTime.fromMillisecondsSinceEpoch(timestamp * 1000, isUtc: true)
            : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: _tbInt(raw['likeCount'] ?? raw['note_count']),
        vote: null,
        isDeleted: false,
        rating: raw['isNsfw'] == true ? Rating.e : Rating.q,
        favCount: _tbInt(raw['likeCount'] ?? raw['note_count']),
        isFavorited: raw['liked'] == true,
        commentCount: _tbInt(raw['noteCount'] ?? raw['note_count']),
        description: [
          if (_tbStr(raw, 'summary') != null) _tbStr(raw, 'summary')!,
          ...texts,
        ].join('\n\n'),
        sources: [
          _tbStr(raw, 'postUrl') ??
              _tbStr(raw, 'post_url') ??
              'https://www.tumblr.com/$blog/$idString',
        ],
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
  return (posts: posts, nextHref: nextHref);
}

/// §1029 (Okami 2026-12-25 20:09 CST: «Tumblr no
/// carga bien», Hot Failed con sesión guardada):
/// Tumblr was in neither transport list, so Cronet
/// regenerated the Cookie header from its own store
/// and the saved website session never reached the
/// JSON API — the Philomena/PawPalz/e621 failure.
/// The feed/like legs now ride dart:io with the
/// cookie explicit (any capitalization, PawPalz
/// §984 belt), scoped to tumblr.com and blog
/// subdomains, never the media CDN.
String? tumblrSessionCookie(Map<String, String>? headers) {
  // §1347 (Okami 2026-12-31 20:55 CST): SessionSave
  // saved a fresh jar (sid/logged_in present) yet the
  // Dio timeline leg kept 401 — this reader returned
  // the FIRST cookie-cased entry whole, so a stale
  // duplicate jar shadowed the just-saved one (§1329/
  // §1345 class, unswept here; the hidden seed merged
  // in §1345). Merge every cookie-cased entry through
  // the shared reader: later entry wins per name,
  // first occurrence inside one entry (§1164).
  // §1285: never replay Cloudflare transport cookies
  // on the Dio leg either (§1278 twin).
  final Map<String, String> jar = hiddenSeedCookiesWithoutTransport(headers);
  if (jar.isEmpty) return null;
  return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// §1286 (Okami 2026-12-31 11:03 CST PC build
/// §1276–§1285: «tumblr aun no carga», skeleton):
/// §1285 stripped the stored cf_clearance from the
/// hidden seed on the §1278 Pixiv evidence, but a
/// headless window that cannot solve a fresh
/// challenge then burns the whole readiness wait
/// and the fetcher leg behind it — skeleton, no
/// posts. Best combination, not a blind revert:
/// session-only seed first, and only when that leg
/// fails, one retry with the full stored jar
/// (clearance included) exactly as before §1285.
List<Map<String, String>> tumblrHiddenSeedAttempts(
  Map<String, String>? headers,
) {
  final Map<String, String> stripped = hiddenSeedCookiesWithoutTransport(
    headers,
  );
  final Map<String, String> full = hiddenSeedCookies(headers);
  return [stripped, if (full.length != stripped.length) full];
}

/// §978: the like/follow writes carry `x-csrf`, whose
/// token the dashboard page embeds as `csrfToken`.
String? tumblrCsrfTokenFromHtml(String html) =>
    RegExp(r'"csrfToken"\s*:\s*"([^"]+)"').firstMatch(html)?.group(1) ??
    // §1285: dashboard state can carry the token
    // JSON-escaped inside a script string, which
    // the plain pattern never matches — the poll
    // burned 8 s and fetched csrf-less.
    RegExp(r'\\"csrfToken\\"\s*:\s*\\"([^"\\]+)').firstMatch(html)?.group(1) ??
    RegExp(
      r'&quot;csrfToken&quot;\s*:\s*&quot;([^&]+)&quot;',
    ).firstMatch(html)?.group(1) ??
    RegExp(r'csrf-token"[^>]*content="([^"]+)"').firstMatch(html)?.group(1);

/// §1161 hidden like script: csrf read in page, POST
/// credentials include, envelope outcome/status only.
String tumblrLikeHiddenScript({
  required Object id,
  required Object placementId,
  required String reblogKey,
  required String blog,
  required bool like,
}) {
  final String body = jsonEncode({
    'id': id,
    'placement_id': placementId,
    'reblog_key': reblogKey,
    'tumblelog_name': blog,
    'context': 'dashboard',
    'display_mode': 'regular',
    'tab': 'following',
  });
  return '''
    try {
      const html = document.documentElement.innerHTML;
      const m = html.match(/"csrfToken"\\s*:\\s*"([^"]+)"/) ||
        html.match(/\\\\"csrfToken\\\\"\\s*:\\s*\\\\"([^\"\\\\]+)/) ||
        html.match(/csrf-token"[^>]*content="([^"]+)"/);
      if (!m) { post(JSON.stringify({outcome:'no-csrf',status:0})); return; }
      const res = await fetch('/api/v2/user/${like ? 'like' : 'unlike'}', {
        method: 'POST', credentials: 'include',
        headers: {'content-type':'application/json','x-csrf':m[1]},
        body: ${jsonEncode(body)},
      });
      let ok = false;
      try { const j = await res.json(); ok = j && j.meta && j.meta.status === 200; } catch(e) {}
      post(JSON.stringify({outcome: ok ? 'ok' : 'unconfirmed', status: res.status}));
    } catch(e) { post(JSON.stringify({outcome:'error',status:0})); }
    ''';
}

/// §1208 (Okami 2026-12-30 13:12 CST PC: «Tumblr no
/// carga con sesion»): §1185 seeded cookies + Web
/// Storage into the generic JSON fetcher, but that
/// fetch sends no `x-csrf` — the header the site's
/// own XHR (and the §978 like) carries from the
/// dashboard page. The feed hidden leg now runs as
/// a page script like the like: csrf scanned in
/// page, never leaving it, bounded abort, envelope
/// outcome/status/body.
/// §1237 (Okami 2026-12-30 16:24 CST PC: «Tumbler
/// sigue sin cargar», skeleton grid): the headless
/// readiness probe answers on the committed document
/// before the dashboard SPA hydrates its csrfToken,
/// so the one-shot scan missed it, the fetch ran
/// csrf-less and died, and the client then burned a
/// second queued hidden leg. Poll bounded for the
/// token first; the abort also covers reading the
/// body, not only the fetch head.
/// §1358 (Okami 2027-01-01 09:27 CST, PC build
/// §1344–§1351): hidden timeline 401 csrf=true
/// seeded=25 right after SessionSave saved a
/// signed-in capture — csrf alone also rides guest
/// pages, so the log could not tell a guest
/// dashboard (seed/session not landing) from a
/// signed page whose timeline still rejects. The
/// envelope now names signed= from the §976
/// markers (logged_in=1 readable cookie, or logout
/// text), never values.
/// §1376 (Okami 2027-01-01 11:16 CST, build
/// §1352–§1375): timeline Dio leg 401 with the
/// session cookie present — it replayed cookie-only
/// while the site's own XHR (and the hidden leg
/// §1208, and the like §978) also carries `x-csrf`
/// from the dashboard page. Dio feed headers now
/// take that token; values never logged.
Map<String, String> tumblrFeedDioHeaders({
  String? sessionCookie,
  String? csrf,
}) => {
  'Accept': 'application/json, text/plain, */*',
  'Referer': 'https://www.tumblr.com/dashboard',
  'Origin': 'https://www.tumblr.com',
  if (sessionCookie != null) 'Cookie': sessionCookie,
  if (csrf != null && csrf.isNotEmpty) 'x-csrf': csrf,
};

/// §1400 (Okami 2027-01-01 15:17 CST, Android build
/// §1376–§1394): Dio timeline 401 attempt=0/1 with
/// csrf=present cookie=present, skeleton, then
/// Failed. A guest dashboard also mints a csrfToken
/// (§1358), so csrf=present never proved the pair
/// signed — and the force-refresh retry minted the
/// same guest token again. Signed marker mirrors
/// the hidden leg/§976: logged_in=1 in the saved
/// jar, or Log out text with no guest prompt.
/// Values never logged, presence only.
bool tumblrDashboardSigned({String? sessionCookie, String html = ''}) {
  if (sessionCookie != null &&
      RegExp(r'(?:^|;\s*)logged_in=1(?:;|$)').hasMatch(sessionCookie)) {
    return true;
  }
  final String lower = html.toLowerCase();
  final bool logout =
      lower.contains('log out') ||
      lower.contains('cerrar sesión') ||
      lower.contains('cerrar sesion');
  final bool guestPrompt =
      lower.contains('log in') ||
      lower.contains('sign up') ||
      lower.contains('inicia sesión') ||
      lower.contains('regístrate');
  return logout && !guestPrompt;
}

/// §1400: the hidden feed leg never named its budget
/// to the executor (class §1339/§1354/§1381) — the
/// client waited 45 s while the mobile executor
/// defaulted to 40 s TOTAL (§1354) across dashboard
/// navigation, storage reload and a script whose
/// own worst case is ~35 s (csrf poll 8 + fetch
/// abort 12 + §1391 retry 2.5 + fetch 12), so the
/// leg died by timeout into the skeleton Okami
/// captured. Named 60 s to the executor, caller
/// waits beyond it.
const Duration tumblrHiddenRunnerTimeout = Duration(seconds: 60);
const Duration tumblrHiddenCallerTimeout = Duration(seconds: 75);

String tumblrFeedHiddenScript(String url) {
  return '''
    try {
      let m = null;
      for (let i = 0; i < 16 && !m; i++) {
        const html = document.documentElement.innerHTML;
        m = html.match(/"csrfToken"\\s*:\\s*"([^"]+)"/) ||
          html.match(/\\\\"csrfToken\\\\"\\s*:\\s*\\\\"([^\"\\\\]+)/) ||
          html.match(/csrf-token"[^>]*content="([^"]+)"/);
        if (!m) await new Promise((r) => setTimeout(r, 500));
      }
      const scanCsrf = () => {
        const html = document.documentElement.innerHTML;
        return html.match(/"csrfToken"\\s*:\\s*"([^"]+)"/) ||
          html.match(/\\\\"csrfToken\\\\"\\s*:\\s*\\\\"([^\"\\\\]+)/) ||
          html.match(/csrf-token"[^>]*content="([^"]+)"/);
      };
      const signedNow = () =>
        /(?:^|;\\s*)logged_in=1(?:;|\$)/.test(document.cookie) ||
        /log out|cerrar sesión|cerrar sesion/i.test(
          document.documentElement.innerHTML);
      const fetchFeed = async (token) => {
        const ctrl = new AbortController();
        const timer = setTimeout(() => ctrl.abort(), 12000);
        try {
          const res = await fetch(${jsonEncode(url)}, {
            credentials: 'include',
            signal: ctrl.signal,
            headers: Object.assign(
              {'accept': 'application/json, text/plain, */*'},
              token ? {'x-csrf': token} : {},
            ),
          });
          return {res: res, text: await res.text()};
        } finally { clearTimeout(timer); }
      };
      let got = await fetchFeed(m ? m[1] : null);
      let retried = false;
      // §1391 (Okami 2027-01-01 14:13 CST, PC): hidden
      // timeline 401 csrf=true right after SessionSave
      // saved a ready capture, retry identical. The
      // first csrf match can be the pre-hydration guest
      // token; once the SPA settles the page mints the
      // signed one. One in-page retry with a re-scanned
      // token (read-only GET, token never leaves page).
      if ((got.res.status === 401 || got.res.status === 403) && m) {
        await new Promise((r) => setTimeout(r, 2500));
        const fresh = scanCsrf();
        if (fresh) {
          retried = true;
          m = fresh;
          got = await fetchFeed(fresh[1]);
        }
      }
      post(JSON.stringify({
        outcome: got.res.ok ? 'ok' : 'status',
        status: got.res.status,
        csrf: !!m,
        signed: signedNow(),
        retried: retried,
        body: got.res.ok ? got.text : '',
      }));
    } catch(e) {
      post(JSON.stringify({
        outcome: e && e.name === 'AbortError' ? 'timeout' : 'error',
        status: 0, csrf: false, signed: false, body: '',
      }));
    }
    ''';
}
