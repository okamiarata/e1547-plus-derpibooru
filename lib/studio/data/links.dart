import 'package:e1547/shared/data/danbooru.dart';

/// Hosts whose posts live under `/images/<id>`.
const Set<String> _philomenaHosts = {
  'derpibooru.org',
  'furbooru.org',
  'ponybooru.org',
  'tantabus.ai',
};

/// Hosts whose posts live under `/posts/<id>`.
const Set<String> _e621Hosts = {'e621.net', 'e926.net', 'blep.art'};

String _bareHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

/// The search tag that lists [username]'s own uploads on [host]:
/// Danbooru-family hosts (`e621.net`, `e926.net`, `blep.art`)
/// search by `user:<username>`; every other host — Philomena
/// keeps `uploader:` (verified live: 11 posts on Derpibooru) and
/// FurAffinity keeps it too (its adapter translates it to
/// `@username`).
String uploaderSearchTag(String host, String username) =>
    isDanbooruUploadHost(host) ? 'user:$username' : 'uploader:$username';

/// A parsed published-post URL: its bare host, post id and
/// canonical URL, or `null` when [url] is not a post on a
/// supported source.
///
/// Recognised shapes (trailing path segments after the id, such
/// as a slug, are accepted; query and fragment are ignored):
/// Philomena hosts (`derpibooru.org`, `furbooru.org`,
/// `ponybooru.org`, `tantabus.ai`) with `/images/<id>`; e621
/// family (`e621.net`, `e926.net`, `blep.art`) with `/posts/<id>`;
/// FurAffinity with `/view/<id>`.
({String host, int? postId, String url})? parsePublishedPostUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final String host = _bareHost(uri.host);
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2) return null;
  final int? postId = int.tryParse(segments[1]);
  if (postId == null) return null;
  if (_philomenaHosts.contains(host) && segments[0] == 'images') {
    return (host: host, postId: postId, url: 'https://$host/images/$postId');
  }
  if (_e621Hosts.contains(host) && segments[0] == 'posts') {
    return (host: host, postId: postId, url: 'https://$host/posts/$postId');
  }
  if (host == 'furaffinity.net' && segments[0] == 'view') {
    return (host: host, postId: postId, url: 'https://$host/view/$postId');
  }
  return null;
}

/// Whether [url] is a YouTube video link: `youtube.com/watch?v=…`
/// (including `music.youtube.com`), `youtu.be/<id>` or
/// `youtube.com/shorts/<id>` — in each case a video id must be
/// present.
bool isYouTubeUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (host == 'youtu.be') {
    return segments.isNotEmpty;
  }
  if (host == 'youtube.com' ||
      host == 'www.youtube.com' ||
      host == 'music.youtube.com') {
    if (segments.isNotEmpty && segments[0] == 'shorts') {
      return segments.length >= 2;
    }
    final String? videoId = uri.queryParameters['v'];
    return uri.path == '/watch' && videoId != null && videoId.isNotEmpty;
  }
  return false;
}

/// The canonical post URL for a post id on [host]: the same
/// per-host path shapes as [parsePublishedPostUrl]. An unknown
/// host gets `https://<host>/` — this never throws.
String manualPublishedUrl({required String host, required int postId}) {
  final String bare = _bareHost(host);
  if (bare.isEmpty) return '';
  if (_philomenaHosts.contains(bare)) {
    return 'https://$bare/images/$postId';
  }
  if (_e621Hosts.contains(bare)) {
    return 'https://$bare/posts/$postId';
  }
  if (bare == 'furaffinity.net') {
    return 'https://$bare/view/$postId';
  }
  return 'https://$bare/';
}
