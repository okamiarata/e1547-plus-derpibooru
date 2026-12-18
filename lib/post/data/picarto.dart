/// Picarto Gallery (§682): the official public API has
/// no artwork endpoint (OpenAPI 1.2.6 checked 2026-12-18:
/// categories, channel, videos, online, search — no
/// artwork), so Gallery guest reads what is public and
/// real: channel videos (`user:<channel>`) and video
/// search (plain words). The artwork/recent home needs a
/// website session route or a HAR; the empty home says so
/// honestly instead of the generic Failed load.
library;

import 'package:e1547/post/post.dart';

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
  return Post(
    id: _fnv('picarto/artwork/${row['id'] ?? name}'),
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
    favCount: 0,
    isFavorited: false,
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
