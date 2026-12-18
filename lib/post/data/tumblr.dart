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
