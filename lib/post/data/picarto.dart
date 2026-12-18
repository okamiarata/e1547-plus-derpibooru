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
    'Picarto artwork has no public API route yet: sign in '
    'with the website session or capture a HAR of the '
    'artwork page so it can be wired. Guest Gallery reads '
    'public channel videos: search user:<channel>, or '
    'plain words to search videos.';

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
