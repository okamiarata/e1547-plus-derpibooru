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
