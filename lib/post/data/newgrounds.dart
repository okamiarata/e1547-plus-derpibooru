import 'package:e1547/post/post.dart';

/// §660 Newgrounds guest Gallery: the site's own public
/// RSS feeds are guest-readable (already used in Feeds);
/// the preset had no Gallery client, so the generic
/// Danbooru client asked www.newgrounds.com/posts.json
/// and the bot wall answered HTTP 403. Home reads the
/// latest-submissions feed; page 2+ has no RSS equivalent
/// and ends honestly instead of repeating page 1.
const String newgroundsLatestRss =
    'https://www.newgrounds.com/feeds/latestsubmissions.rss';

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

List<Post> newgroundsPostsFromRss(String xml) {
  final List<Post> posts = [];
  for (final RegExpMatch item in RegExp(
    r'<item>(.*?)</item>',
    dotAll: true,
  ).allMatches(xml)) {
    final String body = item.group(1) ?? '';
    final String link = _text(body, 'link');
    final String title = _text(body, 'title');
    final String description = _text(body, 'description');
    final String? image =
        RegExp(r'<enclosure[^>]+url="([^"]+)"').firstMatch(body)?.group(1) ??
        RegExp(r'<img[^>]+src="([^"]+)"').firstMatch(description)?.group(1) ??
        RegExp(
          r'<media:thumbnail[^>]+url="([^"]+)"',
        ).firstMatch(body)?.group(1);
    final String author = _text(body, 'author').isNotEmpty
        ? _text(body, 'author')
        : _text(body, 'dc:creator');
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
        tags: {
          'general': const [],
          'artist': [if (author.isNotEmpty) author],
        },
        uploaderId: 0,
        uploaderName: author.isEmpty ? 'Newgrounds' : author,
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

/// §711 (Okami 2026-12-19 00:11 CST): session confirmed,
/// then Gallery answered 404 — the guest RSS is bot-walled
/// even with the saved session riding along. Signed-in
/// Gallery falls back to the real /social page (HAR
/// newgrounds-home-categories) and reads its submission
/// cards as posts, instead of telling Okami to sign in
/// again right after confirming.
bool newgroundsHasSessionCookie(Map<String, String>? headers) {
  if (headers == null) return false;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'cookie') continue;
    for (final String pair in entry.value.split(';')) {
      final int split = pair.indexOf('=');
      if (split <= 0) continue;
      final String name = pair.substring(0, split).trim().toLowerCase();
      if (pair.substring(split + 1).trim().isEmpty ||
          name.startsWith('cf_') ||
          name.startsWith('__cf') ||
          name.startsWith('_ga') ||
          name.startsWith('_gid') ||
          name.contains('consent')) {
        continue;
      }
      return true;
    }
  }
  return false;
}

List<Post> newgroundsPostsFromSocialHtml(String html) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.startsWith('/')) href = 'https://www.newgrounds.com$href';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null ||
        !(uri.host == 'newgrounds.com' ||
            uri.host.endsWith('.newgrounds.com'))) {
      continue;
    }
    if (!RegExp(
      r'^/(portal/view/\d+|art/view/[^/]+/[^/]+|audio/listen/\d+)',
    ).hasMatch(uri.path)) {
      continue;
    }
    final String link = 'https://${uri.host}${uri.path}';
    if (!seen.add(link)) continue;
    final int from = (match.start - 1500).clamp(0, html.length);
    final int to = (match.end + 1500).clamp(0, html.length);
    final String segment = html.substring(from, to);
    String? image;
    for (final RegExpMatch img in RegExp(
      r'<img\b[^>]*src="([^"]+)"',
      caseSensitive: false,
    ).allMatches(segment)) {
      final String src = img.group(1) ?? '';
      final String lower = src.toLowerCase();
      if (src.startsWith('data:') ||
          lower.contains('avatar') ||
          lower.contains('logo') ||
          lower.endsWith('.svg')) {
        continue;
      }
      image = src.startsWith('//') ? 'https:$src' : src;
      if (lower.contains('ngfiles.com') || lower.contains('ungrounded.net')) {
        break;
      }
    }
    String title = (match.group(2) ?? '')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) {
      title =
          RegExp(
            r'alt="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(match.group(2) ?? '')?.group(1)?.trim() ??
          '';
    }
    if (title.isEmpty) {
      title = uri.pathSegments.last.replaceAll('-', ' ').trim();
    }
    final String? author = RegExp(
      r'https?://([A-Za-z0-9_-]+)\.newgrounds\.com/?"',
    ).firstMatch(segment)?.group(1);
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
        tags: {
          'general': const [],
          'artist': [if (author != null && author != 'www') author],
        },
        uploaderId: 0,
        uploaderName: author == null || author == 'www' ? 'Newgrounds' : author,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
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
    if (posts.length >= 60) break;
  }
  return posts;
}
