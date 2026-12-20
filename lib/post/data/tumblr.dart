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
List<Post> tumblrPostsFromDashboardHtml(String html) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  final String unescaped = html.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
  for (final RegExpMatch match in RegExp(
    r'https?://(?:\d+\.)?media\.tumblr\.com/[^\s"<>\\]+?\.(?:jpg|jpeg|png|gif|webp)(?:\?[^\s"<>\\]*)?',
    caseSensitive: false,
  ).allMatches(unescaped)) {
    final String image = match.group(0) ?? '';
    final String lower = image.toLowerCase();
    if (lower.contains('avatar') || lower.contains('logo')) continue;
    if (!seen.add(image)) continue;
    final int from = (match.start - 2000).clamp(0, unescaped.length);
    final int to = (match.end + 2000).clamp(0, unescaped.length);
    final String segment = unescaped.substring(from, to);
    final String? link = RegExp(
      r'https?://[A-Za-z0-9_-]+\.tumblr\.com/post/\d+[^\s"<>\\]*',
    ).firstMatch(segment)?.group(0);
    final String? blog = link == null
        ? null
        : Uri.tryParse(link)?.host.split('.').first;
    posts.add(
      Post(
        id: (link ?? image).hashCode.abs() % 900000000 + 100000000,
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
      ),
    );
    if (posts.length >= 60) break;
  }
  return posts;
}
