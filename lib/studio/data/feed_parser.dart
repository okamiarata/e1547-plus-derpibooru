import 'dart:convert';
import 'dart:io';

import 'package:e1547/studio/data/chrome_images.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:xml/xml.dart';

/// Thrown when a fetched feed cannot be parsed (not XML, not a
/// known feed format, or unreadable). The message is shown to the
/// user as-is, so it must read like an explanation, not a stack
/// trace (see `FeedClient.fetchFeed`).
class FeedParseException implements Exception {
  const FeedParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What `parseFeedXml` returns: the feed's own title (for the
/// subscription name and the group headers) and its items, newest
/// first when the feed carries dates (undated items keep feed
/// order, after the dated ones).
class FeedParseResult {
  const FeedParseResult({required this.title, required this.items});

  final String? title;

  final List<FeedItem> items;
}

/// Parses a feed document in any of the formats the app
/// supports — RSS 2.0, Atom, RDF (RSS 1.0) or JSON Feed — and
/// returns its title and items.
///
/// The format is detected from the document itself (the
/// universal-`Feed` idea from FeedKit): JSON when the body
/// starts with `{`, otherwise XML with the root element
/// deciding — `rss` → RSS 2.0, `feed` → Atom, `RDF` → RDF.
/// See [parseFeedXml] and [parseFeedJson] for the per-format
/// details.
FeedParseResult parseFeed(String body, {required String feedUrl}) {
  if (body.trimLeft().startsWith('[')) {
    // §263: a site journal rendered from its own JSON array
    // (id/title/date/tags/excerpt/cover/blocks) is its feed.
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is List) return parseJournalFeed(decoded, feedUrl: feedUrl);
    } on FormatException {
      throw const FeedParseException(
        'That URL did not return a valid feed (the JSON could not be read).',
      );
    }
    throw const FeedParseException('That URL did not return a journal feed.');
  }
  if (body.trimLeft().startsWith('{')) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const FeedParseException(
        'That URL did not return a valid feed (the JSON could not be read).',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FeedParseException('That URL did not return a JSON Feed.');
    }
    return parseFeedJson(decoded, feedUrl: feedUrl);
  }
  return parseFeedXml(body, feedUrl: feedUrl);
}

/// Parses an RSS 2.0, Atom or RDF (RSS 1.0) feed document
/// (package `xml` — no hand-rolled regex parsing of the feed
/// itself).
///
/// - RSS 2.0: `rss/channel/item` — title, link, description (or
///   `content:encoded`), pubDate / `dc:date`, enclosure.
/// - Atom: `feed/entry` — title, `link rel="alternate"`, summary
///   or content, published / updated. YouTube channel feeds are
///   Atom with `yt:videoId` and a `media:group`. RSS-Bridge
///   outputs Atom in exactly this shape (`AtomFormat.php`:
///   entries with a `rel="alternate"` link, a `rel="enclosure"`
///   link per enclosure, `published`/`updated`, `content`
///   type html).
/// - RDF: `rdf:RDF` — items are siblings of the channel and are
///   read like RSS items (title, link, description, `dc:date`).
///   The format is effectively dead, but FeedKit still parses
///   it and supporting it costs one branch, so it stays.
///
/// Item kind (see `FeedItemKind`) is detected per item: a
/// `yt:videoId`, a `media:content` with `medium="video"` or a
/// video MIME type, a video enclosure (RSS `enclosure` element
/// or Atom `link rel="enclosure"`), or a youtube.com link is a
/// video; an audio `media:content` or enclosure is audio;
/// everything else is an article. Summaries are plain text: HTML
/// in descriptions is stripped (the tag strip runs on the
/// already-parsed text, never on the raw XML).
///
/// The full body is kept too (see `FeedItem.content`): RSS
/// `content:encoded` falling back to the description, Atom
/// `<content>`, JSON `content_html` — plain-text bodies are
/// wrapped in a paragraph by [_asHtmlContent], so the reader
/// always gets HTML. Media comes along as well: the audio/video
/// attachment URL ([_mediaUrl]) and the featured image
/// ([_imageUrlCandidates] — `media:thumbnail`, an image
/// enclosure, or the `<img>`s in the body, with site chrome
/// filtered out and a feed-wide repeat check, see
/// [isChromeImageUrl] and [_dropRepeatedCovers]). Tags come
/// along too ([_tags]/[_jsonTags] — RSS `<category>`, Atom
/// `<category term>`, JSON `tags`); the card shows them next to
/// the manual tags from the item's `FeedMark`.
FeedParseResult parseFeedXml(String xml, {required String feedUrl}) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(xml);
  } on XmlException catch (_) {
    throw const FeedParseException(
      'That URL did not return a valid feed (the XML could not be read).',
    );
  }
  final XmlElement root = document.rootElement;
  final String rootName = root.name.local;
  if (rootName == 'rss') {
    return _parseRss(root, feedUrl: feedUrl);
  }
  if (rootName == 'RDF') {
    return _parseRdf(root, feedUrl: feedUrl);
  }
  if (rootName == 'feed') {
    return _parseAtom(root, feedUrl: feedUrl);
  }
  throw const FeedParseException(
    'That URL did not return an RSS or Atom feed.',
  );
}

FeedParseResult _parseRss(XmlElement root, {required String feedUrl}) {
  final XmlElement? channel = _child(root, 'channel');
  final String? title = _text(_child(channel, 'title'));
  final List<({FeedItem item, List<String> imageCandidates})> parsed = [];
  for (final XmlElement item in _children(channel, 'item')) {
    final ({FeedItem item, List<String> imageCandidates})? entry =
        _parseRssItem(item, feedTitle: title, feedUrl: feedUrl);
    if (entry != null) parsed.add(entry);
  }
  return FeedParseResult(
    title: title,
    items: _sorted(_dropRepeatedCovers(parsed)),
  );
}

FeedParseResult _parseAtom(XmlElement root, {required String feedUrl}) {
  final String? title = _text(_child(root, 'title'));
  final List<({FeedItem item, List<String> imageCandidates})> parsed = [];
  for (final XmlElement entry in _children(root, 'entry')) {
    final ({FeedItem item, List<String> imageCandidates})? parsedEntry =
        _parseAtomEntry(entry, feedTitle: title, feedUrl: feedUrl);
    if (parsedEntry != null) parsed.add(parsedEntry);
  }
  return FeedParseResult(
    title: title,
    items: _sorted(_dropRepeatedCovers(parsed)),
  );
}

/// RDF (RSS 1.0): the channel holds the title, the items are
/// siblings of the channel under the root (FeedKit reads them
/// the same way). Items parse like RSS items.
FeedParseResult _parseRdf(XmlElement root, {required String feedUrl}) {
  final String? title = _text(_child(_child(root, 'channel'), 'title'));
  final List<({FeedItem item, List<String> imageCandidates})> parsed = [];
  for (final XmlElement item in _children(root, 'item')) {
    final ({FeedItem item, List<String> imageCandidates})? entry =
        _parseRssItem(item, feedTitle: title, feedUrl: feedUrl);
    if (entry != null) parsed.add(entry);
  }
  return FeedParseResult(
    title: title,
    items: _sorted(_dropRepeatedCovers(parsed)),
  );
}

/// Parses a JSON Feed (https://jsonfeed.org/version/1.1 — the
/// shape `jpmonette/feed` generates with `json1()` and
/// RSS-Bridge emits with `format=Json`):
/// `title`, `items[]` with `id` / `url` / `external_url`,
/// `title`, `summary` / `content_text` / `content_html`,
/// `date_published` / `date_modified`, and `attachments[]`
/// with `url` + `mime_type` (the kind signal, like an RSS
/// enclosure). The feed version is not checked — a JSON object
/// with an `items` list parses, whatever claims to be JSON Feed.
FeedParseResult parseFeedJson(
  Map<String, dynamic> json, {
  required String feedUrl,
}) {
  final String? title = json['title'] as String?;
  final Object? rawItems = json['items'];
  if (rawItems is! List) {
    throw const FeedParseException(
      'That URL did not return a JSON Feed (no items list).',
    );
  }
  final List<({FeedItem item, List<String> imageCandidates})> parsed = [];
  for (final Object? rawItem in rawItems) {
    if (rawItem is! Map<String, dynamic>) continue;
    final String? itemTitle = rawItem['title'] as String?;
    final String? link =
        (rawItem['url'] as String?) ??
        (rawItem['external_url'] as String?) ??
        (rawItem['id'] as String?);
    if (itemTitle == null ||
        itemTitle.isEmpty ||
        link == null ||
        link.isEmpty) {
      continue;
    }
    final String? contentHtml = rawItem['content_html'] as String?;
    final String? contentText = rawItem['content_text'] as String?;
    final String? summary = _summaryWithoutExcerpt(
      (rawItem['summary'] as String?) ?? contentText ?? contentHtml,
      link,
    );
    final ({String? content, bool isExcerpt}) body = _contentAndExcerpt(
      contentHtml ?? contentText,
      link,
    );
    final DateTime? published = _parseDate(
      (rawItem['date_published'] as String?) ??
          (rawItem['date_modified'] as String?),
    );
    final List<String> imageCandidates = _jsonImageCandidates(
      rawItem,
      contentHtml,
    );
    parsed.add((
      item: FeedItem(
        title: itemTitle.trim(),
        link: link.trim(),
        summary: summary,
        content: body.content,
        isExcerpt: body.isExcerpt,
        mediaUrl: _jsonMediaUrl(rawItem),
        imageUrl: imageCandidates.firstOrNull,
        published: published,
        kind: _jsonKind(rawItem, link),
        tags: _jsonTags(rawItem),
        feedTitle: title ?? feedUrl,
        feedUrl: feedUrl,
      ),
      imageCandidates: imageCandidates,
    ));
  }
  return FeedParseResult(
    title: title,
    items: _sorted(_dropRepeatedCovers(parsed)),
  );
}

/// §263: journal entries from a site's own JSON array.
/// Drafts and future entries stay unpublished, exactly as the
/// journal page filters them; `nsfw: true` or an NSFW tag
/// marks the item. Blocks become reader HTML; entry links
/// derive from the journal page pattern (`journal_entry.html?id=`).
FeedParseResult parseJournalFeed(
  List<Object?> entries, {
  required String feedUrl,
}) {
  final Uri base = Uri.parse(feedUrl);
  final String host = base.host;
  final DateTime today = DateTime.now();
  final List<FeedItem> items = [];
  String esc(Object? value) => '$value'
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
  String abs(Object? value) {
    final String text = '${value ?? ''}'.trim();
    return text.isEmpty ? '' : base.resolve(text).toString();
  }

  String blockHtml(Object? raw) {
    if (raw is! Map) return '';
    final Map map = raw;
    return switch ('${map['type'] ?? 'text'}') {
      'heading' => '<h2>${esc(map['text'])}</h2>',
      'quote' => '<blockquote>${esc(map['text'])}</blockquote>',
      'image' =>
        '<p><img src="${esc(abs(map['src']))}" alt="${esc(map['alt'])}"></p>'
            '${'${map['caption'] ?? ''}'.isEmpty ? '' : '<p>${esc(map['caption'])}</p>'}',
      'gallery' => [
        for (final Object? image in (map['images'] as List? ?? const []))
          if (image is Map)
            '<p><img src="${esc(abs(image['src']))}" '
                'alt="${esc(image['alt'])}"></p>',
      ].join(),
      'video' => '<p><a href="${esc(abs(map['src']))}">Video</a></p>',
      'pdf' => '<p><a href="${esc(abs(map['src']))}">PDF</a></p>',
      'divider' => '<hr>',
      _ => '<p>${esc(map['text']).replaceAll('\n', '<br>')}</p>',
    };
  }

  for (final Object? raw in entries) {
    if (raw is! Map) continue;
    final Map entry = raw;
    final String id = '${entry['id'] ?? ''}'.trim();
    final String title = '${entry['title'] ?? ''}'.trim();
    if (id.isEmpty || title.isEmpty || entry['draft'] == true) continue;
    final DateTime? published = _parseDate('${entry['date'] ?? ''}');
    if (published != null &&
        published.isAfter(DateTime(today.year, today.month, today.day + 1))) {
      continue;
    }
    final List<String> tags = [
      for (final Object? tag in (entry['tags'] as List? ?? const []))
        '$tag'.trim(),
    ].where((tag) => tag.isNotEmpty).toList();
    final String link =
        '${entry['url'] ?? entry['link'] ?? ''}'.trim().isNotEmpty
        ? abs(entry['url'] ?? entry['link'])
        : base
              .resolve('journal_entry.html?id=${Uri.encodeComponent(id)}')
              .toString();
    final String content = [
      for (final Object? block in (entry['blocks'] as List? ?? const []))
        blockHtml(block),
    ].join();
    items.add(
      FeedItem(
        title: title,
        link: link,
        summary: '${entry['excerpt'] ?? entry['description'] ?? ''}'.trim(),
        content: content.isEmpty ? null : content,
        imageUrl: abs(entry['cover'] ?? entry['image']).isEmpty
            ? null
            : abs(entry['cover'] ?? entry['image']),
        published: published,
        tags: tags,
        nsfw:
            entry['nsfw'] == true ||
            tags.any((tag) => tag.toLowerCase() == 'nsfw'),
        feedTitle: '$host journal',
        feedUrl: feedUrl,
      ),
    );
  }
  if (items.isEmpty) {
    throw const FeedParseException(
      'That journal JSON carries no published entries.',
    );
  }
  return FeedParseResult(title: '$host journal', items: _sorted(items));
}

/// The chrome filter lives in `chrome_images.dart` now
/// ([isChromeImageUrl], shared with the wiki reader) — the
/// pattern rules and the exact known URLs moved there in Part C
/// so the parser and the reader never drift apart.

/// A `media:thumbnail` that is an author's avatar, not the post
/// image: Blogger Atom carries the author avatar as
/// `media:thumbnail` (`blogger.googleusercontent.com` with the
/// `/s220/` size marker — the real post images are `s600` /
/// `w640` sizes). The tiny-size rule in
/// [_imageUrlCandidates] catches the 32x32 attrs; this is the
/// backstop when a feed carries no size attributes.
bool _isAvatarThumbnail(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return false;
  if (uri.host != 'blogger.googleusercontent.com') return false;
  return uri.pathSegments.contains('s220');
}

/// Drops the repeated-image chrome: an image URL that appears
/// in the cover candidates of at least 3 items AND in more than
/// half of the feed's items is the site logo or a footer banner
/// (the Furry Refuge logo repeats in EVERY item, the PonyLatino
/// `#LasNoticiasMLP` banner in every news entry), not a post
/// image. Those items fall back to their next surviving
/// candidate; an item with no other candidate loses its cover.
List<FeedItem> _dropRepeatedCovers(
  List<({FeedItem item, List<String> imageCandidates})> parsed,
) {
  final int total = parsed.length;
  if (total < 3) return parsed.map((entry) => entry.item).toList();
  final Map<String, int> counts = {};
  for (final entry in parsed) {
    for (final String url in entry.imageCandidates.toSet()) {
      counts[url] = (counts[url] ?? 0) + 1;
    }
  }
  final Set<String> repeated = counts.entries
      .where((entry) => entry.value >= 3 && entry.value * 2 > total)
      .map((entry) => entry.key)
      .toSet();
  if (repeated.isEmpty) return parsed.map((entry) => entry.item).toList();
  return parsed.map((entry) {
    final String? surviving = entry.imageCandidates
        .where((url) => !repeated.contains(url))
        .firstOrNull;
    if (surviving == entry.item.imageUrl) return entry.item;
    return _withImageUrl(entry.item, surviving);
  }).toList();
}

/// A copy of [item] with a different featured image (the repeat
/// filter rebuilds the item instead of mutating it — `FeedItem`
/// is immutable).
FeedItem _withImageUrl(FeedItem item, String? imageUrl) =>
    item.copyWith(imageUrl: imageUrl);

/// Audio/video attachment URL of a JSON Feed item, if any.
/// Other attachment types (an image, a PDF) are not media the
/// reader could play, so they are ignored here (images are
/// [_jsonImageCandidates]'s job).
String? _jsonMediaUrl(Map<String, dynamic> item) {
  final Object? attachments = item['attachments'];
  if (attachments is List) {
    for (final Object? attachment in attachments) {
      if (attachment is Map<String, dynamic>) {
        final String? mimeType = attachment['mime_type'] as String?;
        final String? url = attachment['url'] as String?;
        if (url != null &&
            url.isNotEmpty &&
            mimeType != null &&
            (mimeType.startsWith('audio/') || mimeType.startsWith('video/'))) {
          return url;
        }
      }
    }
  }
  return null;
}

/// Featured image candidates of a JSON Feed item, in
/// preference order: the item's own `image` / `banner_image`,
/// then an image attachment, then every `<img>` in the HTML
/// body. Chrome URLs ([isChromeImageUrl]) never become
/// candidates; the caller picks the first and the repeat filter
/// ([_dropRepeatedCovers]) falls back from there.
List<String> _jsonImageCandidates(
  Map<String, dynamic> item,
  String? contentHtml,
) {
  final List<String> candidates = [];
  for (final String key in ['image', 'banner_image']) {
    final String? url = item[key] as String?;
    if (url != null && url.isNotEmpty && !isChromeImageUrl(url)) {
      candidates.add(url);
    }
  }
  final Object? attachments = item['attachments'];
  if (attachments is List) {
    for (final Object? attachment in attachments) {
      if (attachment is Map<String, dynamic>) {
        final String? mimeType = attachment['mime_type'] as String?;
        final String? url = attachment['url'] as String?;
        if (url != null &&
            url.isNotEmpty &&
            mimeType != null &&
            mimeType.startsWith('image/') &&
            !isChromeImageUrl(url)) {
          candidates.add(url);
        }
      }
    }
  }
  for (final String url in _allImageUrls(contentHtml)) {
    if (isChromeImageUrl(url)) continue;
    candidates.add(url);
  }
  return candidates;
}

FeedItemKind _jsonKind(Map<String, dynamic> item, String link) {
  final Object? attachments = item['attachments'];
  if (attachments is List) {
    for (final Object? attachment in attachments) {
      if (attachment is Map<String, dynamic>) {
        final String? mimeType = attachment['mime_type'] as String?;
        if (mimeType != null && mimeType.startsWith('video/')) {
          return FeedItemKind.video;
        }
        if (mimeType != null && mimeType.startsWith('audio/')) {
          return FeedItemKind.audio;
        }
      }
    }
  }
  final Uri? uri = Uri.tryParse(link);
  if (uri != null &&
      (uri.host == 'www.youtube.com' ||
          uri.host == 'youtube.com' ||
          uri.host == 'youtu.be')) {
    return FeedItemKind.video;
  }
  return FeedItemKind.article;
}

/// The item's original tags: RSS/RDF `<category>` text, Atom
/// `<category term="...">` (falling back to the element text
/// when there is no `term`), in feed order, de-duplicated and
/// trimmed. Empty when the feed carries none.
List<String> _tags(XmlElement element) {
  final List<String> tags = [];
  for (final XmlElement category in _children(element, 'category')) {
    final String tag =
        category.getAttribute('term')?.trim() ?? category.innerText.trim();
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// The item's original tags in a JSON Feed: the `tags` array
/// (plain strings; an object entry reads its `label` or `term`).
/// Empty when the feed carries none.
List<String> _jsonTags(Map<String, dynamic> item) {
  final Object? rawTags = item['tags'];
  if (rawTags is! List) return const [];
  final List<String> tags = [];
  for (final Object? rawTag in rawTags) {
    final String? tag = switch (rawTag) {
      String value => value.trim(),
      Map<String, dynamic> map =>
        (map['label'] as String? ?? map['term'] as String?)?.trim(),
      _ => null,
    };
    if (tag != null && tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

/// Newest first when dated; undated items keep their feed order
/// after the dated ones (stable sort — `List.sort` is stable in
/// Dart, so the original order survives among equal keys).
List<FeedItem> _sorted(List<FeedItem> items) {
  final List<FeedItem> sorted = List.of(items);
  sorted.sort((a, b) {
    final DateTime? da = a.published;
    final DateTime? db = b.published;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return db.compareTo(da);
  });
  return sorted;
}

({FeedItem item, List<String> imageCandidates})? _parseRssItem(
  XmlElement item, {
  required String? feedTitle,
  required String feedUrl,
}) {
  final String? title = _text(_child(item, 'title'));
  final String? link =
      _text(_child(item, 'link')) ?? _text(_child(item, 'guid'));
  if (title == null || title.isEmpty || link == null || link.isEmpty) {
    return null;
  }
  final String? description = _text(_child(item, 'description'));
  final String? encoded = _text(_child(item, 'encoded'));
  final String? summary = _summaryWithoutExcerpt(description ?? encoded, link);
  final ({String? content, bool isExcerpt}) body = _contentAndExcerpt(
    encoded ?? description,
    link,
  );
  final DateTime? published = _parseDate(
    _text(_child(item, 'pubDate')) ?? _text(_child(item, 'date')),
  );
  final List<String> imageCandidates = _imageUrlCandidates(
    item,
    encoded ?? description,
    baseUrl: link,
  );
  return (
    item: FeedItem(
      title: title.trim(),
      link: link.trim(),
      summary: summary,
      content: body.content,
      isExcerpt: body.isExcerpt,
      mediaUrl: _mediaUrl(item),
      imageUrl: imageCandidates.firstOrNull,
      published: published,
      kind: _detectKind(item, link),
      tags: _tags(item),
      feedTitle: feedTitle ?? feedUrl,
      feedUrl: feedUrl,
    ),
    imageCandidates: imageCandidates,
  );
}

({FeedItem item, List<String> imageCandidates})? _parseAtomEntry(
  XmlElement entry, {
  required String? feedTitle,
  required String feedUrl,
}) {
  final String? title = _text(_child(entry, 'title'));
  final String? link = _atomLink(entry);
  if (title == null || title.isEmpty || link == null || link.isEmpty) {
    return null;
  }
  final XmlElement? mediaGroup = _child(entry, 'group');
  final String? contentRaw = _text(_child(entry, 'content'));
  final String? summary = _summaryWithoutExcerpt(
    _text(_child(mediaGroup, 'description')) ??
        _text(_child(entry, 'summary')) ??
        contentRaw,
    link,
  );
  final ({String? content, bool isExcerpt}) body = _contentAndExcerpt(
    contentRaw,
    link,
  );
  final DateTime? published = _parseDate(
    _text(_child(entry, 'published')) ?? _text(_child(entry, 'updated')),
  );
  final List<String> imageCandidates = _imageUrlCandidates(
    entry,
    contentRaw,
    baseUrl: link,
  );
  return (
    item: FeedItem(
      title: title.trim(),
      link: link.trim(),
      summary: summary,
      content: body.content,
      isExcerpt: body.isExcerpt,
      mediaUrl: _mediaUrl(entry),
      imageUrl: imageCandidates.firstOrNull,
      published: published,
      kind: _detectKind(entry, link),
      tags: _tags(entry),
      feedTitle: feedTitle ?? feedUrl,
      feedUrl: feedUrl,
    ),
    imageCandidates: imageCandidates,
  );
}

/// The `rel="alternate"` link of an Atom entry (the article/video
/// page); falls back to the first link with an href.
String? _atomLink(XmlElement entry) {
  for (final XmlElement link in _children(entry, 'link')) {
    final String? rel = link.getAttribute('rel');
    final String? href = link.getAttribute('href');
    if (href != null &&
        href.isNotEmpty &&
        (rel == null || rel == 'alternate')) {
      return href;
    }
  }
  return null;
}

FeedItemKind _detectKind(XmlElement element, String link) {
  if (_child(element, 'videoId') != null) return FeedItemKind.video;
  final Uri? uri = Uri.tryParse(link);
  if (uri != null &&
      (uri.host == 'www.youtube.com' ||
          uri.host == 'youtube.com' ||
          uri.host == 'youtu.be' ||
          uri.host == 'music.youtube.com')) {
    return FeedItemKind.video;
  }
  for (final XmlElement media in _descendants(element, 'content')) {
    final String? medium = media.getAttribute('medium');
    final String? type = media.getAttribute('type');
    if (medium == 'video' || (type != null && type.startsWith('video/'))) {
      return FeedItemKind.video;
    }
    if (medium == 'audio' || (type != null && type.startsWith('audio/'))) {
      return FeedItemKind.audio;
    }
  }
  for (final XmlElement enclosure in _children(element, 'enclosure')) {
    final String? type = enclosure.getAttribute('type');
    if (type != null && type.startsWith('video/')) return FeedItemKind.video;
    if (type != null && type.startsWith('audio/')) return FeedItemKind.audio;
  }
  // Atom enclosures are links (RSS-Bridge's AtomFormat emits one
  // `link rel="enclosure"` per enclosure, with its MIME type).
  for (final XmlElement link in _children(element, 'link')) {
    if (link.getAttribute('rel') != 'enclosure') continue;
    final String? type = link.getAttribute('type');
    if (type != null && type.startsWith('video/')) return FeedItemKind.video;
    if (type != null && type.startsWith('audio/')) return FeedItemKind.audio;
  }
  return FeedItemKind.article;
}

/// RSS `pubDate` (RFC 822, e.g. `Wed, 02 Dec 2026 03:27:49
/// +0000`) or Atom `published` (ISO 8601). Returns null when the
/// date is missing or unreadable — the item just sorts last.
///
/// `HttpDate.parse` alone is not enough: it only accepts a `GMT`
/// zone, while real RSS feeds almost always carry a numeric
/// offset (`+0000`), so RFC 822 dates are parsed by hand first.
DateTime? _parseDate(String? raw) {
  if (raw == null) return null;
  final String value = raw.trim();
  if (value.isEmpty) return null;
  final DateTime? iso = DateTime.tryParse(value);
  if (iso != null) return iso;
  final DateTime? rfc822 = _parseRfc822(value);
  if (rfc822 != null) return rfc822;
  try {
    return HttpDate.parse(value);
  } on HttpException {
    return null;
  } on FormatException {
    return null;
  }
}

const Map<String, int> _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

final RegExp _rfc822Pattern = RegExp(
  r'^(?:[A-Za-z]{3},\s*)?(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+'
  r'(\d{2}):(\d{2})(?::(\d{2}))?\s+([+-]\d{4}|GMT|UT|UTC|Z)$',
);

DateTime? _parseRfc822(String value) {
  final RegExpMatch? match = _rfc822Pattern.firstMatch(value);
  if (match == null) return null;
  final int? month = _months[match.group(2)];
  if (month == null) return null;
  final int day = int.parse(match.group(1)!);
  final int year = int.parse(match.group(3)!);
  final int hour = int.parse(match.group(4)!);
  final int minute = int.parse(match.group(5)!);
  final int second = int.parse(match.group(6) ?? '0');
  final String zone = match.group(7)!;
  final Duration offset;
  if (zone == 'GMT' || zone == 'UT' || zone == 'UTC' || zone == 'Z') {
    offset = Duration.zero;
  } else {
    final int sign = zone.startsWith('-') ? -1 : 1;
    final int zoneHours = int.parse(zone.substring(1, 3));
    final int zoneMinutes = int.parse(zone.substring(3, 5));
    offset = Duration(hours: sign * zoneHours, minutes: sign * zoneMinutes);
  }
  // DateTime.utc normalizes out-of-range values instead of
  // throwing, so validate first: an impossible date is unreadable.
  if (day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) {
    return null;
  }
  return DateTime.utc(year, month, day, hour, minute, second).subtract(offset);
}

/// Whether feed HTML is an excerpt whose final meaningful link
/// is a read-more/continue-reading link back to the item itself.
/// This is Flayrah's RSS shape; full bodies that merely contain
/// such words in prose do not match because the anchor must be
/// at the end and point at the item URL.
bool feedContentIsExcerpt(String? html, String itemLink) {
  if (html == null || html.trim().isEmpty) return false;
  final RegExpMatch? match = _excerptAnchorPattern.firstMatch(html);
  if (match != null) {
    final String href = _decodeEntities(match.group(1) ?? '').trim();
    if (_sameFeedUrl(href, itemLink)) return true;
  }
  // WordPress/Atom truncated summaries: a more-link, a trailing
  // ellipsis marker, or a body too short to be the article
  // (Global Furry Television ships only its Chinese subtitle in
  // the feed). The reader fetches the canonical article and
  // only replaces when the extracted body is longer, so a
  // genuinely short post keeps its own text.
  final String lower = html.toLowerCase();
  if (lower.contains('more-link') || lower.contains('read-more')) {
    return true;
  }
  final String plain = (_plainText(html) ?? '').trim();
  if (plain.endsWith('…') ||
      plain.endsWith('...') ||
      plain.endsWith('[…]') ||
      plain.endsWith('[&hellip;]')) {
    return true;
  }
  return plain.length < 200 &&
      !lower.contains('<video') &&
      !lower.contains('<iframe') &&
      !lower.contains('<audio');
}

final RegExp _excerptAnchorPattern = RegExp(
  // pixivision's RSS is an excerpt too (Okami 2026-12-11): the
  // intro paragraphs end in a "View more" (もっと見る in the
  // Japanese feed) anchor back to the article, and every work
  // image lives only on the article page.
  r"""<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>\s*(?:read\s+more|continue\s+reading|view\s+more|more|もっと見る|続きを読む)\s*(?:&hellip;|…|\.\.\.)?\s*</a>\s*(?:</(?:p|div|span)>\s*)*$""",
  caseSensitive: false,
  dotAll: true,
);

bool _sameFeedUrl(String a, String b) {
  String normalize(String value) {
    final Uri? uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return value.trim().toLowerCase();
    String path = uri.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}$path'
        '${uri.hasQuery ? '?${uri.query}' : ''}';
  }

  return normalize(a) == normalize(b);
}

/// Removes the trailing read-more anchor from excerpt HTML/text.
String? stripFeedExcerptMarker(String? raw, String itemLink) {
  if (raw == null) return null;
  if (!feedContentIsExcerpt(raw, itemLink)) return raw;
  return raw.replaceFirst(_excerptAnchorPattern, '').trim();
}

({String? content, bool isExcerpt}) _contentAndExcerpt(
  String? raw,
  String itemLink,
) {
  final bool excerpt = feedContentIsExcerpt(raw, itemLink);
  return (
    content: _asHtmlContent(stripFeedExcerptMarker(raw, itemLink)),
    isExcerpt: excerpt,
  );
}

String? _summaryWithoutExcerpt(String? raw, String itemLink) =>
    _plainText(stripFeedExcerptMarker(raw, itemLink));

/// Strips HTML tags from a feed description and decodes the
/// entities that survive XML parsing (CDATA content arrives
/// literally, so `&amp;` and friends need decoding by hand).
/// Returns null for an empty result, so the UI can hide the
/// summary line entirely.
///
/// `<style>` and `<script>` blocks go first, WITH their content:
/// a newsletter's embedded stylesheet (`@media screen and
/// (max-width: 480px) { .mailpoet_button {width:100%
/// !important;} } ...` from MailPoet) is not text, and a bare
/// tag strip would leave the whole CSS in the summary. The
/// blocks match case-insensitively and across lines — CDATA
/// descriptions carry them literally, so the same regex covers
/// both the parsed and the literal shape.
String? _plainText(String? raw) {
  if (raw == null) return null;
  String text = raw.replaceAll(
    RegExp(r'<style[^>]*>.*?</style>', caseSensitive: false, dotAll: true),
    ' ',
  );
  text = text.replaceAll(
    RegExp(r'<script[^>]*>.*?</script>', caseSensitive: false, dotAll: true),
    ' ',
  );
  text = text.replaceAll(RegExp(r'<[^>]*>'), ' ');
  text = _decodeEntities(text);
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? null : text;
}

/// Normalizes a feed body for the reader: HTML stays as-is, a
/// plain-text body (JSON `content_text`, an Atom `<content
/// type="text">`, a plain description) is escaped and wrapped in
/// a paragraph, so the reader always gets HTML it can render.
/// Returns null for an empty body.
String? _asHtmlContent(String? raw) {
  if (raw == null) return null;
  final String trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.contains('<')) return trimmed;
  return '<p>${_escapeHtml(trimmed)}</p>';
}

String _escapeHtml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// Audio/video attachment URL of an RSS/Atom item: an
/// `enclosure`, a `media:content` or an Atom `link
/// rel="enclosure"` whose MIME type is audio/* or video/*.
/// Other types are not media the reader could play — a
/// YouTube `media:content` is a Flash player URL, not the
/// video — so they are ignored (the reader embeds YouTube
/// from the item link instead).
String? _mediaUrl(XmlElement element) {
  final List<({String url, String? type})> candidates = [];
  for (final XmlElement enclosure in _children(element, 'enclosure')) {
    final String? url = enclosure.getAttribute('url');
    if (url != null && url.isNotEmpty) {
      candidates.add((url: url, type: enclosure.getAttribute('type')));
    }
  }
  for (final XmlElement media in _descendants(element, 'content')) {
    final String? url = media.getAttribute('url');
    if (url != null && url.isNotEmpty) {
      candidates.add((url: url, type: media.getAttribute('type')));
    }
  }
  for (final XmlElement link in _children(element, 'link')) {
    if (link.getAttribute('rel') != 'enclosure') continue;
    final String? href = link.getAttribute('href');
    if (href != null && href.isNotEmpty) {
      candidates.add((url: href, type: link.getAttribute('type')));
    }
  }
  for (final ({String url, String? type}) candidate in candidates) {
    final String? type = candidate.type;
    if (type != null &&
        (type.startsWith('audio/') || type.startsWith('video/'))) {
      return candidate.url;
    }
  }
  return null;
}

/// Featured image candidates of an RSS/Atom item, in
/// preference order: `media:thumbnail`, then an image enclosure
/// / `media:content`, then every `<img>` in the item's HTML
/// body. The caller takes the first and the repeat filter
/// ([_dropRepeatedCovers]) falls back from there, so the list
/// is ordered, never a single URL.
///
/// A thumbnail is NEVER a cover when it is a tiny avatar: one
/// whose `width`/`height` attributes are present and either
/// side is 48 px or less (the Blogger author avatar is 32x32),
/// or a Blogger avatar URL ([_isAvatarThumbnail]). A real
/// video thumbnail — YouTube's `media:thumbnail` is 480x360 —
/// passes both rules and stays the cover. Chrome URLs
/// ([isChromeImageUrl]) never become candidates at any step.
List<String> _imageUrlCandidates(
  XmlElement element,
  String? contentHtml, {
  String? baseUrl,
}) {
  final List<String> candidates = [];
  for (final XmlElement thumbnail in _descendants(element, 'thumbnail')) {
    final String? url = thumbnail.getAttribute('url');
    if (url == null || url.isEmpty) continue;
    if (isChromeImageUrl(url)) continue;
    final int? width = int.tryParse(thumbnail.getAttribute('width') ?? '');
    final int? height = int.tryParse(thumbnail.getAttribute('height') ?? '');
    if ((width != null && width <= 48) || (height != null && height <= 48)) {
      continue;
    }
    if (_isAvatarThumbnail(url)) continue;
    candidates.add(url);
  }
  for (final XmlElement enclosure in _children(element, 'enclosure')) {
    final String? type = enclosure.getAttribute('type');
    final String? url = enclosure.getAttribute('url');
    if (url != null &&
        url.isNotEmpty &&
        type != null &&
        type.startsWith('image/') &&
        !isChromeImageUrl(url)) {
      candidates.add(url);
    }
  }
  for (final XmlElement media in _descendants(element, 'content')) {
    final String? type = media.getAttribute('type');
    final String? medium = media.getAttribute('medium');
    final String? url = media.getAttribute('url');
    if (url != null &&
        url.isNotEmpty &&
        (medium == 'image' || (type != null && type.startsWith('image/'))) &&
        !isChromeImageUrl(url)) {
      candidates.add(url);
    }
  }
  for (final XmlElement link in _children(element, 'link')) {
    if (link.getAttribute('rel') != 'enclosure') continue;
    final String? type = link.getAttribute('type');
    final String? href = link.getAttribute('href');
    if (href != null &&
        href.isNotEmpty &&
        type != null &&
        type.startsWith('image/') &&
        !isChromeImageUrl(href)) {
      candidates.add(href);
    }
  }
  for (final String url in _allImageUrls(contentHtml)) {
    if (isChromeImageUrl(url)) continue;
    // Relative content images resolve against the article URL:
    // the card has no <base> tag like the reader, so a relative
    // cover simply failed to load (Canterlot Comics).
    final String resolved =
        Uri.tryParse(baseUrl ?? '')?.resolve(url).toString() ?? url;
    candidates.add(resolved);
  }
  return candidates;
}

/// Every `<img src>` in an HTML string, in document order.
List<String> _allImageUrls(String? html) {
  if (html == null) return const [];
  final List<String> urls = [];
  for (final RegExpMatch match in RegExp(
    '<img[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String tag = match.group(0)!;
    // Inline icons/flags carry a tiny width/height: not covers.
    final int? width = int.tryParse(
      RegExp(
            r'''width\s*=\s*["']?(\d+)''',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '',
    );
    final int? height = int.tryParse(
      RegExp(
            r'''height\s*=\s*["']?(\d+)''',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '',
    );
    if ((width != null && width <= 64) || (height != null && height <= 64)) {
      continue;
    }
    final String? src = RegExp(
      '<img[^>]+src=["\']([^"\']+)["\']',
      caseSensitive: false,
    ).firstMatch(tag)?.group(1);
    if (src != null) urls.add(src);
  }
  return urls;
}

String _decodeEntities(String text) {
  final Map<String, String> entities = {
    '&amp;': '&',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&apos;': "'",
    '&#39;': "'",
    '&nbsp;': ' ',
  };
  String result = text;
  entities.forEach((entity, replacement) {
    result = result.replaceAll(entity, replacement);
  });
  result = result.replaceAllMapped(
    RegExp(r'&#(\d+);'),
    (match) => String.fromCharCode(int.parse(match.group(1)!)),
  );
  result = result.replaceAllMapped(
    RegExp(r'&#x([0-9a-fA-F]+);'),
    (match) => String.fromCharCode(int.parse(match.group(1)!, radix: 16)),
  );
  return result;
}

/// First direct child with this local name (namespace-agnostic:
/// `media:content`, `content:encoded`, `dc:date` and `yt:videoId`
/// are matched by local name, whatever prefix the feed uses).
XmlElement? _child(XmlElement? parent, String localName) {
  if (parent == null) return null;
  for (final XmlNode node in parent.children) {
    if (node is XmlElement && node.name.local == localName) return node;
  }
  return null;
}

List<XmlElement> _children(XmlElement? parent, String localName) {
  if (parent == null) return const [];
  return parent.children
      .whereType<XmlElement>()
      .where((element) => element.name.local == localName)
      .toList();
}

List<XmlElement> _descendants(XmlElement parent, String localName) {
  return parent.descendantElements
      .where((element) => element.name.local == localName)
      .toList();
}

String? _text(XmlElement? element) => element?.innerText;
