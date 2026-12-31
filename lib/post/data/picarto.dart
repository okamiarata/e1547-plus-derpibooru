/// Picarto Gallery (§682): the official public API has
/// no artwork endpoint (OpenAPI 1.2.6 checked 2026-12-18:
/// categories, channel, videos, online, search — no
/// artwork), so Gallery guest reads what is public and
/// real: channel videos (`user:<channel>`) and video
/// search (plain words). The artwork/recent home needs a
/// website session route or a HAR; the empty home says so
/// honestly instead of the generic Failed load.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

bool isPicartoHost(String input) {
  String name = input.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'picarto.tv' || name.endsWith('.picarto.tv');
}

const String picartoGalleryHelp =
    'Picarto Gallery reads public artwork (home, '
    'user:<channel>, plain words search artworks). '
    'Check your connection and try again.';

int _fnv(String key) {
  int hash = 0x811c9dc5;
  for (final int unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  final int id = hash & 0x7fffffff;
  return id == 0 ? 1 : id;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// One public channel video as a Gallery Video post.
/// [channel] is the channel name; [video] is a
/// ChannelVideo object (title/file/filesize/duration/
/// views/timestamp/adult). No thumbnail in the API: the
/// channel avatar stands in when known.
Post? picartoPostFromVideo({
  required String channel,
  required Map<String, dynamic> video,
  String? avatar,
}) {
  final String? file = _string(video['file']);
  final String title = _string(video['title']) ?? 'Picarto video';
  if (file == null) return null;
  final bool adult = video['adult'] == true;
  final int views = video['views'] is num ? (video['views'] as num).round() : 0;
  final int duration = video['duration'] is num
      ? (video['duration'] as num).round()
      : 0;
  return Post(
    id: _fnv('picarto/video/$channel/$file'),
    file: file,
    sample: avatar,
    preview: avatar,
    width: 1280,
    height: 720,
    ext: 'mp4',
    size: video['filesize'] is num ? (video['filesize'] as num).round() : 0,
    variants: null,
    tags: {
      'artist': [channel.toLowerCase().replaceAll(' ', '_')],
      'general': ['picarto', 'video', if (adult) 'adult'],
    },
    uploaderId: _fnv('picarto/channel/${channel.toLowerCase()}'),
    uploaderName: channel,
    createdAt:
        DateTime.tryParse(_string(video['timestamp']) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: views,
    vote: null,
    isDeleted: false,
    rating: adult ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: [
      title,
      'Channel: $channel (via Picarto)',
      if (duration > 0) 'Duration: ${duration}s',
      if (views > 0) '$views views',
    ].join('\n\n'),
    sources: ['https://picarto.tv/$channel'],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// Channel videos list (`/channel/name/<name>/videos`).
List<Post> picartoPostsFromChannelVideos(Object? data, String channel) => [
  if (data is List)
    for (final Object? item in data)
      if (picartoPostFromVideo(channel: channel, video: _map(item))
          case final Post post)
        post,
];

/// Video search (`/search/videos`): SearchVideo rows of
/// channel + video.
List<Post> picartoPostsFromVideoSearch(Object? data) => [
  if (data is List)
    for (final Object? item in data)
      if (_map(item) case final Map<String, dynamic> row)
        if (picartoPostFromVideo(
              channel: _string(_map(row['channel'])['name']) ?? 'Picarto',
              video: _map(row['video']),
              avatar: _string(_map(row['channel'])['avatar']),
            )
            case final Post post)
          post,
];

/// `user:<channel>` / `artist:<channel>` in the tag box.
String? picartoChannelFromTags(String tags) {
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    final String lower = raw.toLowerCase();
    if (lower.startsWith('user:') || lower.startsWith('artist:')) {
      final String name = raw.substring(raw.indexOf(':') + 1).trim();
      if (name.isNotEmpty) return name;
    }
  }
  return null;
}

/// Plain search words (metatags removed).
String picartoSearchWords(String tags) => [
  for (final String raw in tags.trim().split(RegExp(r'\s+')))
    if (raw.isNotEmpty && !raw.contains(':') && !raw.startsWith('-')) raw,
].join(' ');

/// §696 Picarto artwork (HARs Okami 2026-12-18): the
/// website gallery API on ptvintern.picarto.tv —
/// `GET /api/explore-gallery?first=&page=&order_by[field]=
/// published_at&order_by[order]=DESC`,
/// `/api/channel-gallery?filter_params[channel_name]=`,
/// `/api/search?q=&type=searchArtworks`. Rows carry
/// default_image/thumbnail_image {name,width,height,size}
/// served from images.picarto.tv/gallery/<name>,
/// channel {name,avatar}, category (Adult/Creative),
/// tags, title/description. Guest-readable in the HARs
/// (no cookie/auth headers were present).
/// §1204 HARs (Okami 2026-12-30, values redacted):
/// artwork like/repost and channel follow are GraphQL
/// mutations on ptvintern.picarto.tv/ptvapi —
/// `likeArtwork(input:{artwork_id})` toggling, answering
/// status success + data JSON {likes, liked};
/// `shareArtwork(input:{artwork_id})` toggling, data
/// {shares, post}; `updatefollowChannel(input:{follow,
/// channel_id})` with the desired state, status success.
/// The HARs carry no Cookie/Authorization (sanitized);
/// ptvintern authenticates with the Bearer from Web
/// Storage (§899), so the saved website session rides
/// exactly like the Streaming reference — Picarto
/// session handling itself is untouched.
class PicartoArtworkRef {
  const PicartoArtworkRef({
    required this.artworkId,
    required this.channelName,
    this.channelId,
  });

  final String artworkId;
  final String channelName;
  final int? channelId;
}

/// Real artwork/channel ids by app post id: the Post id
/// is an FNV hash, so the HAR mutations need the row's
/// own id preserved from the listing that served it.
final Map<int, PicartoArtworkRef> _picartoArtworkRefs = {};
final Map<String, int> _picartoChannelIds = {};

PicartoArtworkRef? picartoArtworkRefForPostId(int postId) =>
    _picartoArtworkRefs[postId];

int? picartoKnownChannelId(String channelName) =>
    _picartoChannelIds[channelName.trim().toLowerCase()];

bool hasPicartoSession(Map<String, String>? headers) =>
    hasCustomHostSession(headers);

/// §1204: saved-session headers for ptvintern only —
/// Bearer lifted from Web Storage / the §899 pseudo-
/// cookie (never sent as a cookie), real cookies beside
/// it, lang/Origin/Referer as the HARs carry them.
Map<String, String> picartoGalleryApiHeaders(Map<String, String>? headers) {
  String? bearer = customHostBearerToken(headers);
  final List<String> cookies = [];
  for (final String part in (customHostCookieHeader(headers) ?? '').split(
    ';',
  )) {
    final String trimmed = part.trim();
    if (trimmed.startsWith('__fluffy_bearer=')) {
      bearer ??= trimmed.substring('__fluffy_bearer='.length).trim();
    } else if (trimmed.contains('=')) {
      cookies.add(trimmed);
    }
  }
  return {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'Origin': 'https://picarto.tv',
    'Referer': 'https://picarto.tv/',
    'lang': 'es',
    if (cookies.isNotEmpty) 'Cookie': cookies.join('; '),
    if (bearer != null && bearer.isNotEmpty) 'Authorization': 'Bearer $bearer',
  };
}

Map<String, Object?> picartoLikeMutation(String artworkId) => {
  'query':
      'mutation (\$input: LikeArtworkInput!) { '
      'likeArtwork(input: \$input) { status message '
      'errors data __typename } }',
  'variables': {
    'input': {'artwork_id': artworkId},
  },
};

Map<String, Object?> picartoShareMutation(String artworkId) => {
  'query':
      'mutation (\$input: ShareArtworkInput!) { '
      'shareArtwork(input: \$input) { status message '
      'errors data __typename } }',
  'variables': {
    'input': {'artwork_id': artworkId},
  },
};

Map<String, Object?> picartoFollowMutation(
  int channelId, {
  required bool follow,
}) => {
  'operationName': 'UpdatefollowChannel',
  'query':
      r'mutation UpdatefollowChannel($channelId: Int!, '
      r'$follow: Boolean!) { updatefollowChannel(input: '
      r'{follow: $follow, channel_id: $channelId}) '
      '{ message status __typename } }',
  'variables': {'channelId': channelId, 'follow': follow},
};

/// One GraphQL toggle answer: status plus the inner
/// data JSON ({likes, liked} / {shares, post}).
({String? status, bool? active, int? count}) picartoToggleResult(
  Object? body,
  String field,
) {
  Object? decoded = body;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      decoded = null;
    }
  }
  final Map<String, dynamic> root = _map(decoded);
  final Map<String, dynamic> node = _map(_map(root['data'])[field]);
  Object? inner = node['data'];
  if (inner is String) {
    try {
      inner = jsonDecode(inner);
    } on Object {
      inner = null;
    }
  }
  final Map<String, dynamic> data = _map(inner);
  final Object? active = data['liked'] ?? data['post'];
  final Object? count = data['likes'] ?? data['shares'];
  return (
    status: _string(node['status']),
    active: active is bool ? active : null,
    count: count is num ? count.round() : null,
  );
}

final Logger _picartoLogger = Logger('PicartoGallery');

Future<({bool active, int? count})> _picartoArtworkToggle(
  Dio dio, {
  required String leg,
  required String field,
  required Map<String, Object?> payload,
  required Map<String, String>? headers,
  required bool? want,
}) async {
  if (!hasPicartoSession(headers)) {
    throw UnsupportedError(
      'Picarto $leg needs your signed-in web session '
      '(Edit account). Bookmarks stay local.',
    );
  }
  final Response response = await dio.post(
    'https://ptvintern.picarto.tv/ptvapi',
    data: payload,
    options: Options(
      headers: picartoGalleryApiHeaders(headers),
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  final result = picartoToggleResult(response.data, field);
  final int status = response.statusCode ?? 0;
  _picartoLogger.info('Picarto leg', {
    'leg': leg,
    'outcome': status >= 400
        ? 'http-$status'
        : result.status == 'success' && result.active != null
        ? 'ok'
        : 'unconfirmed',
    'status': status,
    'active': result.active,
    'seeded': picartoGalleryApiHeaders(headers).containsKey('Cookie'),
    'bearer': picartoGalleryApiHeaders(headers).containsKey('Authorization'),
  });
  if (status >= 400 ||
      result.status != 'success' ||
      result.active == null ||
      (want != null && result.active != want)) {
    throw UnsupportedError(
      'Picarto did not confirm the $leg (HTTP $status). '
      'Reconnect the web session in Edit account and '
      'try again, or do it on Picarto.',
    );
  }
  return (active: result.active!, count: result.count);
}

/// §1204 heart: the mutation toggles, so when the
/// desired state is already the confirmed state the
/// client checks its cache and no second toggle fires.
Future<({bool active, int? count})> picartoSetArtworkLike(
  Dio dio, {
  required PicartoArtworkRef ref,
  required bool like,
  required Map<String, String>? headers,
}) => _picartoArtworkToggle(
  dio,
  leg: 'like',
  field: 'likeArtwork',
  payload: picartoLikeMutation(ref.artworkId),
  headers: headers,
  want: like,
);

/// §1204 repost/share toggle; returns the landed state.
Future<({bool active, int? count})> picartoToggleArtworkRepost(
  Dio dio, {
  required PicartoArtworkRef ref,
  required Map<String, String>? headers,
}) => _picartoArtworkToggle(
  dio,
  leg: 'repost',
  field: 'shareArtwork',
  payload: picartoShareMutation(ref.artworkId),
  headers: headers,
  want: null,
);

/// §1204 channel follow with the desired state.
Future<void> picartoSetChannelFollow(
  Dio dio, {
  required int channelId,
  required bool follow,
  required Map<String, String>? headers,
}) async {
  if (!hasPicartoSession(headers)) {
    throw UnsupportedError(
      'Picarto Follow needs your signed-in web session '
      '(Edit account). Subscribe stays local.',
    );
  }
  final Response response = await dio.post(
    'https://ptvintern.picarto.tv/ptvapi',
    data: picartoFollowMutation(channelId, follow: follow),
    options: Options(
      headers: picartoGalleryApiHeaders(headers),
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  final result = picartoToggleResult(response.data, 'updatefollowChannel');
  final int status = response.statusCode ?? 0;
  _picartoLogger.info('Picarto leg', {
    'leg': 'follow',
    'outcome': status >= 400
        ? 'http-$status'
        : result.status == 'success'
        ? 'ok'
        : 'unconfirmed',
    'status': status,
    'follow': follow,
  });
  if (status >= 400 || result.status != 'success') {
    throw UnsupportedError(
      'Picarto did not confirm the Follow change '
      '(HTTP $status). Reconnect the web session in '
      'Edit account and try again, or follow on Picarto.',
    );
  }
}

/// §1204: channel numeric id for [channelName] — the
/// artwork row's own id when known, else the proven
/// channel-detail route (§899, guest-readable).
Future<int?> picartoChannelIdForName(
  Dio dio,
  String channelName, {
  Map<String, String>? headers,
}) async {
  final int? known = picartoKnownChannelId(channelName);
  if (known != null) return known;
  final Response response = await dio.get(
    'https://ptvintern.picarto.tv/api/channel/detail/'
    '${Uri.encodeComponent(channelName.trim())}',
    options: Options(
      headers: picartoGalleryApiHeaders(headers),
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  Object? body = response.data;
  if (body is String) {
    try {
      body = jsonDecode(body);
    } on Object {
      body = null;
    }
  }
  final Map<String, dynamic> channel = _map(_map(body)['channel']);
  final Object? id = channel['id'];
  final int? parsed = id is num ? id.round() : int.tryParse('$id');
  if (parsed != null) {
    _picartoChannelIds[channelName.trim().toLowerCase()] = parsed;
  }
  return parsed;
}

Post? picartoPostFromArtwork(Map<String, dynamic> row) {
  final Map<String, dynamic> image = _map(row['default_image']);
  final Map<String, dynamic> thumb = _map(row['thumbnail_image']);
  final String? name = _string(image['name']);
  if (name == null) return null;
  final Map<String, dynamic> channel = _map(row['channel']);
  final String channelName = _string(channel['name']) ?? 'Picarto';
  final String category = (_string(row['category']) ?? '').toLowerCase();
  final String title = _string(row['title']) ?? 'Picarto artwork';
  final String ext = name.contains('.')
      ? name.split('.').last.toLowerCase()
      : 'jpg';
  int dim(Object? v, int fallback) =>
      v is num ? v.round() : int.tryParse('$v') ?? fallback;
  final int postId = _fnv('picarto/artwork/${row['id'] ?? name}');
  // §1204: preserve the real ids the HAR mutations need.
  final String? artworkId =
      _string(row['id']) ?? (row['id'] is num ? '${row['id']}' : null);
  final Object? rawChannelId = channel['id'];
  final int? channelId = rawChannelId is num
      ? rawChannelId.round()
      : int.tryParse('$rawChannelId');
  if (artworkId != null) {
    _picartoArtworkRefs[postId] = PicartoArtworkRef(
      artworkId: artworkId,
      channelName: channelName,
      channelId: channelId,
    );
  }
  if (channelId != null) {
    _picartoChannelIds[channelName.toLowerCase()] = channelId;
  }
  return Post(
    id: postId,
    file: 'https://images.picarto.tv/gallery/$name',
    sample: 'https://images.picarto.tv/gallery/$name',
    preview: _string(thumb['name']) == null
        ? 'https://images.picarto.tv/gallery/$name'
        : 'https://images.picarto.tv/gallery/${_string(thumb['name'])}',
    width: dim(image['width'], 1280),
    height: dim(image['height'], 1280),
    ext: ext,
    size: dim(image['size'], 0),
    variants: null,
    tags: {
      'artist': [channelName.toLowerCase().replaceAll(' ', '_')],
      'general': [
        'picarto',
        if (category.isNotEmpty) category,
        if (row['tags'] is List)
          for (final Object? tag in row['tags'] as List)
            if (_string(tag) != null)
              _string(tag)!.toLowerCase().replaceAll(' ', '_'),
      ],
    },
    uploaderId: _fnv('picarto/channel/${channelName.toLowerCase()}'),
    uploaderName: channelName,
    createdAt:
        DateTime.tryParse(_string(row['published_at']) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    score: dim(row['trending_score'], 0),
    vote: null,
    isDeleted: false,
    rating: category == 'adult' ? Rating.e : Rating.q,
    favCount: dim(row['likes'] ?? row['likes_count'], 0),
    isFavorited: row['liked'] == true || row['is_liked'] == true,
    commentCount: 0,
    description: [
      title,
      if (_string(row['description']) != null) _string(row['description'])!,
      'Channel: $channelName (via Picarto)',
    ].join('\n\n'),
    sources: ['https://picarto.tv/$channelName'],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

List<Post> picartoPostsFromArtwork(Object? data) {
  final Object? rows = data is Map ? data['data'] : data;
  return [
    if (rows is List)
      for (final Object? item in rows)
        if (picartoPostFromArtwork(_map(item)) case final Post post) post,
  ];
}

/// §1249 (Okami 2026-12-30 16:52 CST PC Gallery
/// Favorites Failed: «Los favoritos de la gallery
/// de picarto no aparecen»): no Picarto branch in
/// favorites() meant the generic e621
/// `/favorites.json` on picarto.tv (Weasyl §1195
/// twin). The §1204 HARs prove the like toggle,
/// never a favourites list route, so none is
/// guessed: the seeded hidden page follows the
/// liked/favourites link the site's own nav
/// serves (Comix/MyGallery form) and reads the
/// artwork cards it paints. Session capture and
/// detection are untouched — seeding is read-leg
/// only, exactly like §1161.
String picartoFavoritesScript(int page) => '''
(function(){
  var deadline = Date.now() + 24000;
  var clicked = false;
  var scrolls = 0;
  var maxScrolls = ${page * 2};
  var collect = function(){
    var rows = [], seen = {};
    document.querySelectorAll('img[src*="images.picarto.tv/gallery/"]').forEach(function(img){
      var src = img.getAttribute('src') || '';
      var name = src.split('/gallery/')[1] || '';
      name = name.split('?')[0];
      if (!name || seen[name]) return;
      seen[name] = true;
      var card = img.closest('a,article,li,div') || img;
      var link = img.closest('a[href]');
      var href = link ? (link.getAttribute('href') || '') : '';
      var title = (img.getAttribute('alt') || '').trim();
      var channel = '';
      var m = href.match(/picarto\\.tv\\/([A-Za-z0-9_.-]+)/) ||
              href.match(/^\\/([A-Za-z0-9_.-]+)(\\/|\$)/);
      if (m && ['gallery','explore','search','login'].indexOf(m[1].toLowerCase()) === -1) channel = m[1];
      var id = (card.getAttribute && (card.getAttribute('data-id') ||
               card.getAttribute('data-artwork-id'))) || '';
      rows.push({name: name, title: title, channel: channel, id: id});
    });
    return rows;
  };
  var poll = function(){
    var body = ((document.body && document.body.innerText) || '').toLowerCase();
    if (!clicked) {
      var link = null;
      document.querySelectorAll('a[href],button').forEach(function(a){
        if (link) return;
        var href = (a.getAttribute('href') || '').toLowerCase();
        var text = (a.textContent || '').trim().toLowerCase();
        if (/following|followers/.test(href + ' ' + text)) return;
        if (/(liked|favorites?|favourites?)/.test(href) ||
            /\\b(my )?(liked|favorites?|favourites?)\\b/.test(text)) link = a;
      });
      if (link) { clicked = true; link.click(); }
      else if (Date.now() > deadline) {
        post(JSON.stringify({outcome: /log ?in|sign ?in/.test(body) ? 'login' : 'no-link', rows: []}));
        return;
      }
    } else {
      var rows = collect();
      if (rows.length && scrolls >= maxScrolls) {
        post(JSON.stringify({outcome: 'ok', rows: rows})); return;
      }
      if (scrolls < maxScrolls) {
        scrolls++;
        window.scrollTo(0, document.body.scrollHeight);
      } else if (Date.now() > deadline) {
        post(JSON.stringify({outcome: rows.length ? 'ok' : 'empty', rows: rows}));
        return;
      }
    }
    setTimeout(poll, 700);
  };
  poll();
})();
''';

/// §1249: liked rows scraped from the favourites
/// page the nav served; every row is favourited
/// by construction (Newgrounds §1235 form).
List<Post> picartoPostsFromLikedRows(Object? rows) => [
  if (rows is List)
    for (final Object? item in rows)
      if (_map(item) case final Map<String, dynamic> row)
        if (picartoPostFromArtwork({
              'id': _string(row['id']) ?? _string(row['name']),
              'title': _string(row['title']) ?? 'Picarto artwork',
              'default_image': {'name': _string(row['name'])},
              'channel': {'name': _string(row['channel']) ?? 'Picarto'},
              'liked': true,
            })
            case final Post post)
          post.copyWith(isFavorited: true),
];
