import 'dart:io';

import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/data/media_headers.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/post_link.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// §379: the image a large notification shows is always the
/// notified content's own image — task/event hover, feed item
/// image, or the newest post image of the notified tag/pool/
/// artist — never a manually chosen global image.
class NotificationContentImage {
  const NotificationContentImage({
    this.path = '',
    this.url = '',
    this.nsfw = false,
    this.prohibited = false,
  });

  final String path;
  final String url;
  final bool nsfw;
  final bool prohibited;

  bool get isEmpty => path.isEmpty && url.isEmpty;
}

/// Gate shared by every notification origin: prohibited never
/// shows; NSFW content shows no image while NSFW is off.
NotificationContentImage? gatedNotificationImage(
  NotificationContentImage? image, {
  required bool large,
  required bool hideNsfw,
}) {
  if (!large || image == null || image.isEmpty || image.prohibited) {
    return null;
  }
  if (hideNsfw && image.nsfw) return null;
  return image;
}

/// Newest post image for a notified tag/pool/artist. Posts are
/// scanned newest-first; prohibited posts are skipped outright
/// and, while NSFW is off, so are non-safe posts — the image
/// falls back to the newest allowed one, or none.
NotificationContentImage? notificationImageForPosts(
  Iterable<Post> posts, {
  required String host,
  required bool hideNsfw,
}) {
  final List<Post> sorted = posts.toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  for (final Post post in sorted) {
    if (postIsProhibited(host: host, post: post)) continue;
    final bool nsfw = post.rating != Rating.s;
    if (hideNsfw && nsfw) continue;
    final String? url = post.sample ?? post.preview ?? post.file;
    if (url == null || url.isEmpty) continue;
    return NotificationContentImage(url: url, nsfw: nsfw);
  }
  return null;
}

NotificationContentImage? notificationImageForPost(
  Post post, {
  required String host,
}) => notificationImageForPosts([post], host: host, hideNsfw: false);

/// Feed notification image: the item's featured image, else the
/// creator avatar. NSFW feeds/items keep their mark for the gate.
NotificationContentImage? notificationImageForFeedItem(FeedItem item) {
  final String url = (item.imageUrl ?? '').isNotEmpty
      ? item.imageUrl!
      : (item.authorAvatarUrl ?? '');
  if (url.isEmpty) return null;
  return NotificationContentImage(url: url, nsfw: item.nsfw);
}

/// Task/event hover image: cover file/URL/post link first, then
/// a linked image/post. Post links resolve through the shared
/// publication resolver and inherit the post's rating and the
/// prohibited gate. Any failure falls back to no image.
Future<NotificationContentImage?> notificationImageForTask(
  StudioTask task, {
  required StudioRepository repository,
  PublicationLinkResolver? resolver,
}) async {
  final NoteImage? cover = task.cover;
  if (cover != null && cover.value.isNotEmpty) {
    final NotificationContentImage? image = await _fromNoteImage(
      cover,
      repository: repository,
      resolver: resolver,
    );
    if (image != null) return image;
  }
  for (final StudioTaskLink link in task.linkedItems) {
    final String ref = link.ref.trim();
    if (ref.isEmpty) continue;
    if (link.kind == 'image' && isDirectImageUrl(ref)) {
      return NotificationContentImage(url: ref);
    }
    if (link.kind == 'post' || link.kind == 'image') {
      final NotificationContentImage? image = await _fromPostLink(
        ref,
        resolver: resolver,
      );
      if (image != null) return image;
    }
  }
  return null;
}

Future<NotificationContentImage?> _fromNoteImage(
  NoteImage image, {
  required StudioRepository repository,
  PublicationLinkResolver? resolver,
}) async {
  if (image.isFile) {
    final File? file = await repository.localBlockImageFile(image.value);
    return file == null ? null : NotificationContentImage(path: file.path);
  }
  if (image.isPost || !isDirectImageUrl(image.value)) {
    return _fromPostLink(image.value, resolver: resolver);
  }
  return NotificationContentImage(url: image.value);
}

Future<NotificationContentImage?> _fromPostLink(
  String link, {
  PublicationLinkResolver? resolver,
}) async {
  try {
    final PublicationLinkResolution result =
        await (resolver ?? PublicationLinkResolver()).resolve(link);
    if (result is! PublicationLinkResolved) return null;
    final String host = Uri.tryParse(link)?.host ?? '';
    return notificationImageForPost(result.post, host: host);
  } on Object {
    return null;
  }
}

/// Materializes [image] to a local file the OS notification can
/// attach. Local paths pass through when they still exist; URLs
/// download with the shared media headers (Referer rules), a
/// timeout and a size cap. Any failure returns '' — the
/// notification then shows expanded text with no image.
Future<String> materializeNotificationImage(
  NotificationContentImage? image,
) async {
  if (image == null || image.isEmpty) return '';
  if (image.path.isNotEmpty) {
    return File(image.path).existsSync() ? image.path : '';
  }
  final Uri? uri = Uri.tryParse(image.url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return '';
  }
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    final HttpClientRequest request = await client
        .getUrl(uri)
        .timeout(const Duration(seconds: 15));
    mediaHttpHeaders(image.url)?.forEach(request.headers.set);
    final HttpClientResponse response = await request.close().timeout(
      const Duration(seconds: 15),
    );
    if (response.statusCode != 200) return '';
    final String type = response.headers.contentType?.mimeType ?? '';
    if (type.isNotEmpty && !type.startsWith('image/')) return '';
    final List<int> bytes = <int>[];
    await for (final List<int> chunk in response.timeout(
      const Duration(seconds: 15),
    )) {
      bytes.addAll(chunk);
      if (bytes.length > 8 * 1024 * 1024) return '';
    }
    if (bytes.isEmpty) return '';
    final Directory dir = await getTemporaryDirectory();
    final String ext = p.extension(uri.path).isEmpty
        ? '.jpg'
        : p.extension(uri.path);
    final File file = File(
      p.join(
        dir.path,
        'fluffyhoofs-notification-${image.url.hashCode.abs()}$ext',
      ),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  } on Object {
    return '';
  } finally {
    client.close(force: true);
  }
}
