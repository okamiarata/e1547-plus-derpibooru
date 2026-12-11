import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// Tailspace personal feed (`/browse-feed`): only for a manually
/// added Tailspace Custom Host identity with a website session.
/// Not a preset/recommendation. Cookies only to tailspace.com.
/// Reads the route's own `browse-feed.data` first (HAR
/// 2026-12-10: structured posts + `hasMorePosts`), then the
/// site's feed pagination under the Tailspace-only `/api/`
/// exception; HTML remains the fallback.
const String tailspaceFeedUrl = 'tailspace://feed';
const String tailspaceFeedTitle = 'Tailspace feed';

/// Virtual feed URL for a pasted Tailspace personal-feed link
/// (`/browse-feed`, HAR 2026-12-10), or null for any other
/// input. Only the personal feed is a Feeds surface; browse,
/// home, favorites and detail links are Gallery surfaces.
String? tailspaceFeedUrlFromInput(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !isTailspaceHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length == 1 &&
      (segments[0] == 'browse-feed' || segments[0] == 'browse-feed.data')) {
    return tailspaceFeedUrl;
  }
  return null;
}

/// Label for a pasted Tailspace link that only serves
/// Gallery, so the custom-feed form can answer honestly
/// instead of subscribing a dead HTML feed. The public RSS
/// route stays subscribable as a plain feed URL.
String? tailspaceGalleryOnlyLinkLabel(String input) {
  final Uri? uri = Uri.tryParse(input.trim());
  if (uri == null || !isTailspaceHost(uri.host)) return null;
  if (tailspaceFeedUrlFromInput(input) != null) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return 'Tailspace home';
  return switch (segments.first) {
    'browse' || 'browse.data' => 'Tailspace comics browse',
    'browse-posts' || 'browse-posts.data' => 'Tailspace posts browse',
    'c' => 'Tailspace comic',
    'artist' => 'Tailspace artist/post',
    'user' => 'Tailspace profile/favorites',
    _ => null,
  };
}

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
        summary: rest.isEmpty
            ? null
            : tailspaceDescriptionText(rest.join('\n')),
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

/// One structured Tailspace feed page from a React Router
/// `.data` answer.
class TailspaceFeedPage {
  const TailspaceFeedPage({required this.items, required this.hasMore});

  final List<FeedItem> items;
  final bool hasMore;
}

Map<String, Object?>? _tailspaceFeedDataMap(Object? value) {
  if (value is Map) {
    final Map<String, Object?> map = {
      for (final MapEntry<dynamic, dynamic> e in value.entries)
        '${e.key}': e.value,
    };
    if (map['posts'] is List &&
        (map.containsKey('hasMorePosts') || map.containsKey('hasNextPage'))) {
      return map;
    }
    for (final Object? child in map.values) {
      final Map<String, Object?>? found = _tailspaceFeedDataMap(child);
      if (found != null) return found;
    }
  } else if (value is List) {
    for (final Object? child in value) {
      final Map<String, Object?>? found = _tailspaceFeedDataMap(child);
      if (found != null) return found;
    }
  }
  return null;
}

Map<String, Object?>? _tailspaceMap(Object? value) => value is Map
    ? {
        for (final MapEntry<dynamic, dynamic> e in value.entries)
          '${e.key}': e.value,
      }
    : null;

List<dynamic>? _tailspaceList(Object? value) => value is List ? value : null;

String? _tailspaceString(Object? value) {
  final String text = _clean(value is String ? value : null);
  return text.isEmpty ? null : text;
}

int? _tailspaceInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? ''}');

DateTime? _tailspaceDate(Object? value) {
  if (value is DateTime) return value;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt(), isUtc: true);
  }
  return parseServedDate(value is String ? value : null);
}

List<String> _tailspaceTags(Object? value) {
  if (value is! List) return const [];
  return [
    for (final Object? tag in value)
      if (tag is String && tag.trim().isNotEmpty)
        tag.trim()
      else if (tag is Map && _tailspaceString(tag['name']) != null)
        _tailspaceString(tag['name'])!,
  ];
}

String? _tailspaceMediaUrl(Object? media, String pagesPath) {
  if (media is! Map) return null;
  final String? url =
      _tailspaceString(media['url']) ?? _tailspaceString(media['src']);
  if (url != null) return url;
  final String? token = _tailspaceString(media['token']);
  if (token == null) return null;
  final bool animated = media['isAnimated'] == true;
  final String ext = animated
      ? 'jpg'
      : (_tailspaceString(media['fileType']) ?? 'jpg');
  final String suffix = animated ? '-mini' : '';
  return '$pagesPath/post-media/$token$suffix.$ext';
}

FeedItem? _tailspaceFeedItemFromPost(
  Map<String, Object?> post,
  int index,
  String pagesPath,
) {
  final bool nsfw = _tailspaceString(post['rating']) == 'explicit';
  if (nsfw && nsfwHiddenSwitch.value) return null;
  final DateTime? published =
      _tailspaceDate(post['releasedAt']) ?? _tailspaceDate(post['createdAt']);
  final Map<String, Object?>? creator = _tailspaceMap(post['creator']);
  final String? username = _tailspaceString(creator?['username']);
  final List<String> tags = [
    ..._tailspaceTags(post['tags']),
    if (username != null) username,
  ];

  final Map<String, Object?>? comicUpdate = _tailspaceMap(post['comicUpdate']);
  if (post['postType'] == 'comic-update' && comicUpdate != null) {
    final Map<String, Object?> update = comicUpdate;
    final int? comicId = _tailspaceInt(update['comicId']);
    final String? comicName = _tailspaceString(update['comicName']);
    final String? comicSlug =
        _tailspaceString(update['comicSlug']) ?? comicName;
    final List<Map<String, Object?>> pages =
        [
          for (final Object? page
              in _tailspaceList(update['pages']) ?? const [])
            if (_tailspaceMap(page) != null) _tailspaceMap(page)!,
        ]..sort(
          (a, b) => (_tailspaceInt(a['pageNumber']) ?? 0).compareTo(
            _tailspaceInt(b['pageNumber']) ?? 0,
          ),
        );
    if (comicSlug == null || pages.isEmpty) return null;
    final Map<String, Object?> page = pages.first;
    final String? token = _tailspaceString(page['token']);
    if (token == null) return null;
    final bool animated = page['isAnimated'] == true;
    final String ext = animated
        ? 'jpg'
        : (_tailspaceString(page['fileType']) ?? 'jpg');
    final String suffix = animated ? '-mini' : '';
    final String comicLink = tailspaceComicUrl(comicSlug);
    if (comicId != null) registerTailspaceComicUrl(comicId, comicLink);
    final int pageCount = _tailspaceInt(update['pageCount']) ?? pages.length;
    return FeedItem(
      title: comicName ?? comicSlug,
      link: '$comicLink#page-$token',
      summary: 'Comic update • $pageCount ${pageCount == 1 ? 'page' : 'pages'}',
      imageUrl: comicId == null
          ? null
          : '$pagesPath/comics/$comicId/$token$suffix.$ext',
      published: published,
      discoveredAt: DateTime.now().subtract(Duration(seconds: index)),
      nsfw: nsfw,
      tags: tags,
      feedTitle: tailspaceFeedTitle,
      feedUrl: tailspaceFeedUrl,
    );
  }

  final int? postId = _tailspaceInt(post['id']);
  String? title = _tailspaceString(post['title']);
  final String descriptionText = tailspaceDescriptionText(post['description']);
  String? summary = descriptionText.isEmpty ? null : descriptionText;
  String? imageUrl;
  int? linkPostId = postId;
  final Map<String, Object?>? galleryImport = _tailspaceMap(
    post['galleryImport'],
  );
  if (galleryImport != null) {
    final Map<String, Object?> gallery = galleryImport;
    title ??= 'Gallery upload';
    final int? count = _tailspaceInt(gallery['postCount']);
    summary ??= count == null ? null : '$count posts';
    final List<dynamic>? previews = _tailspaceList(gallery['previews']);
    if (previews != null && previews.isNotEmpty) {
      final Object? preview = previews.first;
      if (preview is Map) {
        linkPostId = _tailspaceInt(preview['postId']) ?? linkPostId;
        title = _tailspaceString(preview['title']) ?? title;
        imageUrl = _tailspaceMediaUrl(preview['media'], pagesPath);
      }
    }
  }
  if (imageUrl == null) {
    for (final Object? media in _tailspaceList(post['media']) ?? const []) {
      imageUrl = _tailspaceMediaUrl(media, pagesPath);
      if (imageUrl != null) break;
    }
  }
  if (username == null || linkPostId == null) return null;
  if (title == null && summary != null) {
    title = summary.split('\n').first.trim();
  }
  return FeedItem(
    title: (title == null || title.isEmpty) ? 'Tailspace update' : title,
    link: tailspacePostUrl(username, linkPostId),
    summary: summary == title ? null : summary,
    imageUrl: imageUrl,
    published: published,
    discoveredAt: DateTime.now().subtract(Duration(seconds: index)),
    nsfw: nsfw,
    tags: tags,
    feedTitle: tailspaceFeedTitle,
    feedUrl: tailspaceFeedUrl,
  );
}

/// Parses `browse-feed.data` (initial page, `hasMorePosts`)
/// and the paginated feed answer (`hasNextPage`) from the
/// HARs of 2026-12-10. Returns null when the payload is not
/// a structured feed page (login shell, HTML, …).
TailspaceFeedPage? tailspaceFeedPageFromData(String payload) {
  Object? decoded;
  try {
    final Object? json = jsonDecode(payload);
    decoded = json is List ? decodeTailspaceSlots(json) : json;
  } on Object {
    return null;
  }
  final Map<String, Object?>? data = _tailspaceFeedDataMap(decoded);
  if (data == null || data['isLoggedIn'] == false) return null;
  final String pagesPath =
      _tailspaceString(data['PAGES_PATH']) ?? 'https://pics.tailspace.com';
  final List<FeedItem> items = [];
  final List<dynamic> posts = _tailspaceList(data['posts']) ?? const [];
  for (int i = 0; i < posts.length; i++) {
    final Object? raw = posts[i];
    if (raw is! Map) continue;
    final FeedItem? item = _tailspaceFeedItemFromPost(
      {
        for (final MapEntry<dynamic, dynamic> e in raw.entries)
          '${e.key}': e.value,
      },
      i,
      pagesPath,
    );
    if (item != null) items.add(item);
  }
  return TailspaceFeedPage(
    items: items,
    hasMore: data['hasMorePosts'] == true || data['hasNextPage'] == true,
  );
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
  final Options options = Options(
    responseType: ResponseType.plain,
    headers: {'Cookie': cookie},
    validateStatus: (s) => s != null && s < 500,
  );
  final Map<String, dynamic> sfwQuery = {
    if (nsfwHiddenSwitch.value) 'sfwOnly': 'true',
  };

  // Structured route data first (HAR 2026-12-10): exact
  // comic-update page tokens keep Open post on the updated
  // page and Open pool on the comic, without scraping cards.
  try {
    final Response response = await client.get(
      '$tailspaceBaseUrl/browse-feed.data',
      queryParameters: sfwQuery,
      options: options,
    );
    if ((response.statusCode ?? 200) < 400) {
      final TailspaceFeedPage? first = tailspaceFeedPageFromData(
        '${response.data ?? ''}',
      );
      if (first != null) {
        final List<FeedItem> items = [...first.items];
        final Set<String> seen = {
          for (final FeedItem item in items)
            '${item.link}|${item.imageUrl}|${item.published}',
        };
        bool hasMore = first.hasMore;
        // The site's own infinite scroll pages through
        // `/api/get-feed-paginated?page=N` — no `.data`
        // suffix, plain JSON `{success,error,data:{posts,
        // hasNextPage}}` (HAR tailspace-open-feed
        // 2026-12-11, pages 2 and 3); read sequentially and
        // bounded, under the Tailspace-only `/api/`
        // exception. A failed later page keeps the pages
        // already loaded.
        for (int page = 2; hasMore && page <= 5; page++) {
          try {
            final Response next = await client.get(
              '$tailspaceBaseUrl/api/get-feed-paginated',
              queryParameters: {'page': page, ...sfwQuery},
              options: options,
            );
            if ((next.statusCode ?? 200) >= 400) break;
            final TailspaceFeedPage? parsed = tailspaceFeedPageFromData(
              '${next.data ?? ''}',
            );
            if (parsed == null || parsed.items.isEmpty) break;
            for (final FeedItem item in parsed.items) {
              if (seen.add('${item.link}|${item.imageUrl}|${item.published}')) {
                items.add(item);
              }
            }
            hasMore = parsed.hasMore;
          } on Object {
            break;
          }
        }
        return items;
      }
    }
  } on Object {
    // Fall through to the HTML read below.
  }

  final Response response = await client.get(
    '$tailspaceBaseUrl/browse-feed',
    queryParameters: sfwQuery,
    options: options,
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
