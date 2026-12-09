import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';

/// Tailspace personal feed (`/browse-feed`): only for a manually
/// added Tailspace Custom Host identity with a website session.
/// Not a preset/recommendation. Cookies only to tailspace.com,
/// never `/api/`, sequential guest/session HTML read.
const String tailspaceFeedUrl = 'tailspace://feed';
const String tailspaceFeedTitle = 'Tailspace feed';

List<FeedItem> tailspaceFeedItemsFromHtml(String html) {
  final List<Post> posts = [
    ...tailspacePostsPageFromHtml(html).posts,
    ...tailspaceListPageFromHtml(html).posts,
  ];
  final Set<String> seen = {};
  final List<FeedItem> items = [];
  for (final Post post in posts) {
    if (post.sources.isEmpty || !seen.add(post.sources.first)) continue;
    final List<String> lines = post.description
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final String title = lines.isEmpty ? 'Tailspace update' : lines.first;
    final List<String> rest = [
      for (final String line in lines.skip(1))
        if (line != title && !RegExp(r'^\d+ pages?$').hasMatch(line)) line,
    ];
    items.add(
      FeedItem(
        title: title,
        link: post.sources.first,
        summary: rest.isEmpty ? null : rest.join('\n'),
        imageUrl: post.preview,
        published: post.createdAt.millisecondsSinceEpoch == 0
            ? null
            : post.createdAt,
        discoveredAt: DateTime.now().subtract(Duration(seconds: items.length)),
        nsfw: post.rating != Rating.s,
        tags: [for (final List<String> v in post.tags.values) ...v],
        feedTitle: tailspaceFeedTitle,
        feedUrl: tailspaceFeedUrl,
      ),
    );
  }
  return items;
}

Future<List<FeedItem>> fetchTailspaceFeed({
  required String? cookie,
  Dio? dio,
}) async {
  if (cookie == null || cookie.isEmpty) {
    throw const TailspaceException(
      'Sign in on Tailspace first: open your Tailspace Custom '
      'Host account and save the website session manually.',
    );
  }
  final Dio client = dio ?? Dio();
  final Response response = await client.get(
    '$tailspaceBaseUrl/browse-feed',
    queryParameters: {if (nsfwHiddenSwitch.value) 'sfwOnly': 'true'},
    options: Options(
      responseType: ResponseType.plain,
      headers: {'Cookie': cookie},
      validateStatus: (s) => s != null && s < 500,
    ),
  );
  if ((response.statusCode ?? 200) >= 400) {
    throw TailspaceException(
      'Tailspace feed answered HTTP ${response.statusCode}.',
    );
  }
  final String html = '${response.data ?? ''}';
  if (html.toLowerCase().contains('log in') &&
      tailspaceFeedItemsFromHtml(html).isEmpty) {
    throw const TailspaceException(
      'Tailspace asks to log in: refresh the website session '
      'manually from your Tailspace account.',
    );
  }
  return tailspaceFeedItemsFromHtml(html);
}
