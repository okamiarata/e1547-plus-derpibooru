import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/feed_parser.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §437 (Okami 2026-12-15): PonyvilleFM News in Feeds, under
/// the Brony topic. The station publishes no RSS for
/// https://ponyvillefm.com/news — the news list itself is the
/// feed, read in the app like the Telegram preview: each post
/// heading links to its `/news/<slug>.<id>` page, followed by
/// "Posted by <author> on <date>" and the full post body.
/// Older posts paginate with `?page=2`, `?page=3`, … (see
/// [ponyvilleFmNextPageUrl]); `FeedClient` walks those pages
/// until it has a full first screen of posts.
const String ponyvilleFmNewsUrl = 'https://ponyvillefm.com/news';

/// Whether [url] is the PonyvilleFM news list (any page of
/// it), so `FeedClient` reads it as HTML instead of RSS.
bool isPonyvilleFmNewsUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  if (host != 'ponyvillefm.com' && host != 'www.ponyvillefm.com') {
    return false;
  }
  return uri.path == '/news' || uri.path == '/news/';
}

/// The next older news page (`?page=2` from the first page),
/// from the page's own pagination links when present, else
/// the following page number — the list paginates that way
/// whether or not the current page renders the links.
String ponyvilleFmNextPageUrl(String html, String currentUrl) {
  final Uri current = Uri.parse(currentUrl);
  final int currentPage =
      int.tryParse(current.queryParameters['page'] ?? '') ?? 1;
  int? linked;
  final dom.Document document = html_parser.parse(html);
  for (final dom.Element anchor in document.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href']?.trim() ?? '';
    if (href.isEmpty) continue;
    final Uri resolved = current.resolve(href);
    if (!isPonyvilleFmNewsUrl(resolved.toString())) continue;
    final int? page = int.tryParse(resolved.queryParameters['page'] ?? '');
    if (page == null || page <= currentPage) continue;
    if (linked == null || page < linked) linked = page;
  }
  final int next = linked ?? currentPage + 1;
  return current
      .replace(
        path: '/news',
        queryParameters: {...current.queryParameters, 'page': '$next'},
      )
      .toString();
}

final RegExp _newsPostPath = RegExp(r'^/news/[^/]+\.\d+$|^/news/\d+$');
final RegExp _postedBy = RegExp(
  r'Posted by\s+(.+?)\s+on\s+(\d{1,2})(?:st|nd|rd|th)\s+'
  r'(January|February|March|April|May|June|July|August|'
  r'September|October|November|December)\s+(\d{4})',
);

const Map<String, int> _months = {
  'January': 1,
  'February': 2,
  'March': 3,
  'April': 4,
  'May': 5,
  'June': 6,
  'July': 7,
  'August': 8,
  'September': 9,
  'October': 10,
  'November': 11,
  'December': 12,
};

String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

bool _isNewsPostLink(dom.Element anchor, Uri base) {
  final String href = anchor.attributes['href']?.trim() ?? '';
  if (href.isEmpty) return false;
  final Uri resolved = base.resolve(href);
  final String host = resolved.host.toLowerCase();
  return (host == 'ponyvillefm.com' || host == 'www.ponyvillefm.com') &&
      _newsPostPath.hasMatch(resolved.path);
}

int _newsHeadingCount(dom.Element root, Uri base) {
  int count = 0;
  for (final dom.Element heading in root.querySelectorAll('h1, h2, h3')) {
    if (heading
        .querySelectorAll('a[href]')
        .any((anchor) => _isNewsPostLink(anchor, base))) {
      count++;
    }
  }
  return count;
}

/// The post container around [heading]: the smallest ancestor
/// holding this post's "Posted by" line and body without
/// swallowing the neighbouring posts.
dom.Element _postContainer(dom.Element heading, Uri base) {
  dom.Element? node = heading.parent;
  dom.Element? best;
  while (node != null && node.localName != 'body') {
    if (_newsHeadingCount(node, base) > 1) break;
    best = node;
    if (_postedBy.hasMatch(_clean(node.text)) &&
        _clean(node.text).length > _clean(heading.text).length + 40) {
      return node;
    }
    node = node.parent;
  }
  return best ?? heading.parent ?? heading;
}

/// Parses one PonyvilleFM news list page into feed items,
/// newest first as served. Throws [FeedParseException] when
/// the page carries no news post at all, so a changed page
/// shape fails honestly instead of subscribing to an empty
/// feed.
FeedParseResult parsePonyvilleFmNews(String html, {required String feedUrl}) {
  final Uri base = Uri.parse(feedUrl);
  final dom.Document document = html_parser.parse(html);
  final List<FeedItem> items = [];
  final Set<String> seen = {};
  for (final dom.Element heading in document.querySelectorAll('h1, h2, h3')) {
    final String title = _clean(heading.text);
    if (title.isEmpty || title.toLowerCase() == 'news') continue;
    dom.Element? linkAnchor;
    for (final dom.Element anchor in heading.querySelectorAll('a[href]')) {
      if (_isNewsPostLink(anchor, base)) {
        linkAnchor = anchor;
        break;
      }
    }
    final dom.Element container = _postContainer(heading, base);
    if (linkAnchor == null) {
      // A heading without its own link: the post permalink
      // elsewhere in its container (read-more / date link).
      for (final dom.Element anchor in container.querySelectorAll('a[href]')) {
        if (_isNewsPostLink(anchor, base)) {
          linkAnchor = anchor;
          break;
        }
      }
    }
    if (linkAnchor == null) continue;
    final String link = base
        .resolve(linkAnchor.attributes['href']!.trim())
        .toString();
    if (!seen.add(link)) continue;
    items.add(
      _itemFromContainer(
        container: container,
        heading: heading,
        title: title,
        link: link,
        base: base,
        feedUrl: feedUrl,
      ),
    );
  }
  if (items.isEmpty) {
    throw const FeedParseException(
      'PonyvilleFM News did not return any news posts — '
      'the page may have changed.',
    );
  }
  return FeedParseResult(title: 'PonyvilleFM News', items: items);
}

FeedItem _itemFromContainer({
  required dom.Element container,
  required dom.Element heading,
  required String title,
  required String link,
  required Uri base,
  required String feedUrl,
}) {
  final RegExpMatch? posted = _postedBy.firstMatch(_clean(container.text));
  final String? author = posted?.group(1)?.trim();
  DateTime? published;
  if (posted != null) {
    published = DateTime(
      int.parse(posted.group(4)!),
      _months[posted.group(3)]!,
      int.parse(posted.group(2)!),
    );
  }
  String? authorUrl;
  if (author != null) {
    for (final dom.Element anchor in container.querySelectorAll('a[href]')) {
      if (_clean(anchor.text) == author && !_isNewsPostLink(anchor, base)) {
        authorUrl = base.resolve(anchor.attributes['href']!.trim()).toString();
        break;
      }
    }
  }
  String? authorAvatarUrl;
  String? imageUrl;
  for (final dom.Element img in container.querySelectorAll('img')) {
    final String? src =
        img.attributes['src']?.trim() ?? img.attributes['data-src']?.trim();
    if (src == null || src.isEmpty || src.startsWith('data:')) continue;
    final String resolved = base.resolve(src).toString();
    if (resolved.contains('/avatars/')) {
      authorAvatarUrl ??= resolved;
    } else if (imageUrl == null && !isChromeImageUrl(resolved)) {
      imageUrl = resolved;
    }
  }
  // Body: the container minus heading, byline, avatar and
  // page furniture, with relative URLs resolved so the
  // reader and offline copies keep working.
  final dom.Element body = container.clone(true);
  for (final dom.Element element
      in body
          .querySelectorAll('script, style, nav, header, footer, form')
          .toList()) {
    element.remove();
  }
  for (final dom.Element element in body.querySelectorAll('h1, h2, h3')) {
    if (_clean(element.text) == title) element.remove();
  }
  for (final dom.Element element
      in body.querySelectorAll('p, div, span, small, time').toList()) {
    final String text = _clean(element.text);
    if (text.startsWith('Posted by') && text.length < 120) {
      element.remove();
    }
  }
  for (final dom.Element img in body.querySelectorAll('img').toList()) {
    final String? src =
        img.attributes['src']?.trim() ?? img.attributes['data-src']?.trim();
    if (src == null || src.isEmpty || src.startsWith('data:')) {
      img.remove();
      continue;
    }
    final String resolved = base.resolve(src).toString();
    if (resolved.contains('/avatars/') || isChromeImageUrl(resolved)) {
      img.remove();
    } else {
      img.attributes['src'] = resolved;
      img.attributes.remove('srcset');
    }
  }
  for (final dom.Element anchor in body.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href']?.trim() ?? '';
    if (href.isNotEmpty && !href.startsWith('#')) {
      anchor.attributes['href'] = base.resolve(href).toString();
    }
  }
  final String content = body.innerHtml.trim();
  final String summary = _clean(body.text);
  return FeedItem(
    title: title,
    link: link,
    summary: summary.length > 240 ? '${summary.substring(0, 240)}…' : summary,
    content: content.isEmpty ? null : content,
    imageUrl: imageUrl,
    published: published,
    feedTitle: 'PonyvilleFM News',
    feedUrl: feedUrl,
    authorName: author,
    authorAvatarUrl: authorAvatarUrl,
    authorUrl: authorUrl,
  );
}
