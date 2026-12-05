import 'dart:convert';
import 'dart:io';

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
/// ([_imageUrl] — `media:thumbnail`, an image enclosure, or the
/// first `<img>` in the body). Tags come along too
/// ([_tags]/[_jsonTags] — RSS `<category>`, Atom `<category
/// term>`, JSON `tags`); the card shows them next to the manual
/// tags from the item's `FeedMark`.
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
  final List<FeedItem> items = <FeedItem>[];
  for (final XmlElement item in _children(channel, 'item')) {
    final FeedItem? parsed = _parseRssItem(
      item,
      feedTitle: title,
      feedUrl: feedUrl,
    );
    if (parsed != null) items.add(parsed);
  }
  return FeedParseResult(title: title, items: _sorted(items));
}

FeedParseResult _parseAtom(XmlElement root, {required String feedUrl}) {
  final String? title = _text(_child(root, 'title'));
  final List<FeedItem> items = <FeedItem>[];
  for (final XmlElement entry in _children(root, 'entry')) {
    final FeedItem? parsed = _parseAtomEntry(
      entry,
      feedTitle: title,
      feedUrl: feedUrl,
    );
    if (parsed != null) items.add(parsed);
  }
  return FeedParseResult(title: title, items: _sorted(items));
}

/// RDF (RSS 1.0): the channel holds the title, the items are
/// siblings of the channel under the root (FeedKit reads them
/// the same way). Items parse like RSS items.
FeedParseResult _parseRdf(XmlElement root, {required String feedUrl}) {
  final String? title = _text(_child(_child(root, 'channel'), 'title'));
  final List<FeedItem> items = <FeedItem>[];
  for (final XmlElement item in _children(root, 'item')) {
    final FeedItem? parsed = _parseRssItem(
      item,
      feedTitle: title,
      feedUrl: feedUrl,
    );
    if (parsed != null) items.add(parsed);
  }
  return FeedParseResult(title: title, items: _sorted(items));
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
  final List<FeedItem> items = <FeedItem>[];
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
    final String? summary = _plainText(
      (rawItem['summary'] as String?) ??
          (rawItem['content_text'] as String?) ??
          (rawItem['content_html'] as String?),
    );
    final String? contentHtml = rawItem['content_html'] as String?;
    final String? contentText = rawItem['content_text'] as String?;
    final DateTime? published = _parseDate(
      (rawItem['date_published'] as String?) ??
          (rawItem['date_modified'] as String?),
    );
    items.add(
      FeedItem(
        title: itemTitle.trim(),
        link: link.trim(),
        summary: summary,
        content: _asHtmlContent(contentHtml ?? contentText),
        mediaUrl: _jsonMediaUrl(rawItem),
        imageUrl: _jsonImageUrl(rawItem, contentHtml),
        published: published,
        kind: _jsonKind(rawItem, link),
        tags: _jsonTags(rawItem),
        feedTitle: title ?? feedUrl,
        feedUrl: feedUrl,
      ),
    );
  }
  return FeedParseResult(title: title, items: _sorted(items));
}

/// Audio/video attachment URL of a JSON Feed item, if any.
/// Other attachment types (an image, a PDF) are not media the
/// reader could play, so they are ignored here (images are
/// [_jsonImageUrl]'s job).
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

/// Featured image URL of a JSON Feed item: the item's own
/// `image` / `banner_image`, then an image attachment, then
/// the first `<img>` in the HTML body.
String? _jsonImageUrl(Map<String, dynamic> item, String? contentHtml) {
  for (final String key in ['image', 'banner_image']) {
    final String? url = item[key] as String?;
    if (url != null && url.isNotEmpty) return url;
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
            mimeType.startsWith('image/')) {
          return url;
        }
      }
    }
  }
  return _firstImageUrl(contentHtml);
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

FeedItem? _parseRssItem(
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
  final String? summary = _plainText(description ?? encoded);
  final DateTime? published = _parseDate(
    _text(_child(item, 'pubDate')) ?? _text(_child(item, 'date')),
  );
  return FeedItem(
    title: title.trim(),
    link: link.trim(),
    summary: summary,
    content: _asHtmlContent(encoded ?? description),
    mediaUrl: _mediaUrl(item),
    imageUrl: _imageUrl(item, encoded ?? description),
    published: published,
    kind: _detectKind(item, link),
    tags: _tags(item),
    feedTitle: feedTitle ?? feedUrl,
    feedUrl: feedUrl,
  );
}

FeedItem? _parseAtomEntry(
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
  final String? summary = _plainText(
    _text(_child(mediaGroup, 'description')) ??
        _text(_child(entry, 'summary')) ??
        contentRaw,
  );
  final DateTime? published = _parseDate(
    _text(_child(entry, 'published')) ?? _text(_child(entry, 'updated')),
  );
  return FeedItem(
    title: title.trim(),
    link: link.trim(),
    summary: summary,
    content: _asHtmlContent(contentRaw),
    mediaUrl: _mediaUrl(entry),
    imageUrl: _imageUrl(entry, contentRaw),
    published: published,
    kind: _detectKind(entry, link),
    tags: _tags(entry),
    feedTitle: feedTitle ?? feedUrl,
    feedUrl: feedUrl,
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

/// Featured image URL of an RSS/Atom item: `media:thumbnail`
/// first, then an image enclosure / `media:content`, then the
/// first `<img>` in the item's HTML body.
String? _imageUrl(XmlElement element, String? contentHtml) {
  for (final XmlElement thumbnail in _descendants(element, 'thumbnail')) {
    final String? url = thumbnail.getAttribute('url');
    if (url != null && url.isNotEmpty) return url;
  }
  for (final XmlElement enclosure in _children(element, 'enclosure')) {
    final String? type = enclosure.getAttribute('type');
    final String? url = enclosure.getAttribute('url');
    if (url != null &&
        url.isNotEmpty &&
        type != null &&
        type.startsWith('image/')) {
      return url;
    }
  }
  for (final XmlElement media in _descendants(element, 'content')) {
    final String? type = media.getAttribute('type');
    final String? medium = media.getAttribute('medium');
    final String? url = media.getAttribute('url');
    if (url != null &&
        url.isNotEmpty &&
        (medium == 'image' || (type != null && type.startsWith('image/')))) {
      return url;
    }
  }
  for (final XmlElement link in _children(element, 'link')) {
    if (link.getAttribute('rel') != 'enclosure') continue;
    final String? type = link.getAttribute('type');
    final String? href = link.getAttribute('href');
    if (href != null &&
        href.isNotEmpty &&
        type != null &&
        type.startsWith('image/')) {
      return href;
    }
  }
  return _firstImageUrl(contentHtml);
}

/// First `<img src>` in an HTML string, if any.
String? _firstImageUrl(String? html) {
  if (html == null) return null;
  final RegExpMatch? match = RegExp(
    '<img[^>]+src=["\']([^"\']+)["\']',
    caseSensitive: false,
  ).firstMatch(html);
  return match?.group(1);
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
