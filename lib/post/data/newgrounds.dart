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
