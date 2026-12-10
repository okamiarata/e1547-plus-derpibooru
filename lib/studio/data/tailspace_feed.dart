import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// Tailspace personal feed (`/browse-feed`): only for a manually
/// added Tailspace Custom Host identity with a website session.
/// Not a preset/recommendation. Cookies only to tailspace.com,
/// never `/api/`, sequential guest/session HTML read.
const String tailspaceFeedUrl = 'tailspace://feed';
const String tailspaceFeedTitle = 'Tailspace feed';

String _clean(String? text) =>
    (text ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Comic-update cards in the personal feed.
///
/// Each update card carries TWO comic images: the small comic
/// cover (mini portada, `thumbnail-*`) beside the title, and
/// the new page itself below it. The generic comic-card parser
/// picks the cover, so Feeds showed the mini cover instead of
/// the updated page — and deduped repeated updates of the same
/// comic into one item. Parse the update card itself: cover of
/// the feed item is the page image, identity includes the page
/// hash so two updates of one comic stay two items, and the
/// link still opens the comic pool.
List<FeedItem> _tailspaceComicUpdates(Document doc) {
  final List<FeedItem> items = [];
  final Set<String> seenCards = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = (anchor.attributes['href'] ?? '').trim();
    if (!href.startsWith('/c/')) continue;
    // Climb to the update card: the smallest ancestor holding a
    // page image (comics/<id>/<hash>, not thumbnail-*) and no
    // other comic's link.
    Element? root;
    String? pageImage;
    String? pageHash;
    int? comicId;
    Element? current = anchor.parent;
    for (int depth = 0; depth < 10 && current != null; depth++) {
      final Set<String> comicHrefs = current
          .querySelectorAll('a[href]')
          .map((a) => (a.attributes['href'] ?? '').trim())
          .where((h) => h.startsWith('/c/'))
          .toSet();
      if (comicHrefs.length > 1) break;
      for (final Element img in current.querySelectorAll('img[src]')) {
        final String src = (img.attributes['src'] ?? '').trim();
        final RegExpMatch? match = RegExp(
          r'pics\.tailspace\.com/comics/(\d+)/([A-Za-z0-9_-]+?)(?:-mini)?\.(?:jpg|webp)',
        ).firstMatch(src);
        if (match != null && !match.group(2)!.startsWith('thumbnail')) {
          pageImage = src;
          comicId = int.tryParse(match.group(1)!);
          pageHash = match.group(2);
          root = current;
          break;
        }
      }
      if (root != null) break;
      current = current.parent;
    }
    if (root == null || pageImage == null || pageHash == null) continue;
    final String text = _clean(root.text);
    // Only feed update cards, not browse cards that happen to
    // show a page: updates say so, or carry the ": N page(s)"
    // suffix beside the comic title.
    final bool isUpdate =
        text.contains('Comic update') ||
        RegExp(r':\s*\d+\s+pages?\b').hasMatch(text);
    if (!isUpdate) continue;
    final String cardKey = '$href#$pageHash';
    if (!seenCards.add(cardKey)) continue;

    String title = _clean(anchor.text);
    title = title.replaceFirst(RegExp(r':\s*\d+\s+pages?$'), '').trim();
    if (title.isEmpty || title == 'Comic update') {
      title =
          parseTailspaceLink('$tailspaceBaseUrl$href')?.title ??
          'Tailspace update';
    }
    final int? newPages = int.tryParse(
      RegExp(r':\s*(\d+)\s+pages?\b').firstMatch(text)?.group(1) ?? '',
    );
    DateTime? published = parseServedDate(
      root.querySelector('time[datetime]')?.attributes['datetime'] ??
          root.querySelector('[datetime]')?.attributes['datetime'],
    );
    if (published == null) {
      final RegExpMatch? rel = RegExp(
        r'(\d+)\s*([mhdw])(?![a-z])',
      ).firstMatch(text);
      if (rel != null) {
        final int n = int.parse(rel.group(1)!);
        published = DateTime.now().subtract(switch (rel.group(2)) {
          'm' => Duration(minutes: n),
          'h' => Duration(hours: n),
          'w' => Duration(days: n * 7),
          _ => Duration(days: n),
        });
      }
    }
    String? artist;
    for (final Element a in root.querySelectorAll('a[href]')) {
      final List<String> segments =
          Uri.tryParse(
            a.attributes['href'] ?? '',
          )?.pathSegments.where((s) => s.isNotEmpty).toList() ??
          const [];
      if (segments.length >= 2 && segments[0] == 'artist') {
        artist = segments[1];
        break;
      }
    }
    if (comicId != null) {
      registerTailspaceComicUrl(comicId, '$tailspaceBaseUrl$href');
    }
    items.add(
      FeedItem(
        title: title,
        // Fragment carries the updated page identity; the comic
        // link itself still resolves to the pool/parent.
        link: '$tailspaceBaseUrl$href#page-$pageHash',
        summary: newPages == null
            ? 'Comic update'
            : 'Comic update • $newPages ${newPages == 1 ? 'page' : 'pages'}',
        imageUrl: pageImage,
        published: published,
        discoveredAt: DateTime.now().subtract(Duration(seconds: items.length)),
        nsfw: !text.contains('Safe-ish'),
        tags: [if (artist != null) artist],
        feedTitle: tailspaceFeedTitle,
        feedUrl: tailspaceFeedUrl,
      ),
    );
  }
  return items;
}

List<FeedItem> tailspaceFeedItemsFromHtml(String html) {
  final Document doc = parse(html);
  final List<FeedItem> updates = _tailspaceComicUpdates(doc);
  final Set<String> updateComics = {
    for (final FeedItem item in updates) item.link.split('#').first,
  };
  final List<Post> posts = [
    ...tailspacePostsPageFromHtml(html).posts,
    // Comic cards already represented by an update item must
    // not reappear with the mini cover as their image.
    ...tailspaceListPageFromHtml(html).posts.where(
      (post) =>
          post.sources.isEmpty || !updateComics.contains(post.sources.first),
    ),
  ];
  final Set<String> seen = {for (final FeedItem item in updates) item.link};
  final List<FeedItem> items = [...updates];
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
      'Sign in on Tailspace first: add Tailspace as a Custom '
      'Host source/account, then save the website session '
      'manually with the checkmark.',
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
      'Tailspace asks to log in: add Tailspace as a Custom '
      'Host source/account or refresh its website session '
      'manually with the checkmark.',
    );
  }
  return tailspaceFeedItemsFromHtml(html);
}
