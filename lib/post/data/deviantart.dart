/// DeviantArt post parsing: the public RSS feed plus oEmbed.
///
/// The shapes below were checked against real captured responses
/// (fixtures in `test/post/data/fixtures/deviantart/`, fetched
/// live 2026-12-03): the `okamiarata` gallery RSS (60 items),
/// a text-search RSS, and the oEmbed JSON for one deviation.
///
/// Everything here is defensive: the RSS backend is a legacy,
/// undocumented endpoint that can change or go down without
/// notice. A list item that fails to parse is skipped (the grid
/// shows the rest); a detail fetch that fails to parse throws a
/// [FormatException] with a readable message.
///
/// Corrections to the round-24 research, from the live captures:
/// the RSS carries **no `dc:creator`** — the author comes from
/// the two `media:credit` elements (the name, and the avatar URL
/// `a.deviantart.net/avatars/...`); and the rating is **not**
/// always `nonadult` — the gallery capture contains `adult`
/// items too, so mature content does reach the anonymous RSS
/// (see [deviantArtRating] for the mapping).

import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:xml/xml.dart';

final _logger = Logger('DeviantArt');

/// A parsed DeviantArt RSS feed: the deviations on it.
List<Post> deviantArtRssFeed(String xml) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } on XmlParserException catch (e) {
    throw FormatException('DeviantArt: the RSS feed could not be read ($e).');
  }
  return doc
      .findAllElements('item')
      .map(deviantArtPostFromRssItem)
      .whereType<Post>()
      .toList();
}

/// One parsed DeviantArt RSS `<item>`, or `null` when the item
/// cannot be parsed (a malformed item must not break the grid).
///
/// - `id` is the numeric deviation id from the canonical URL
///   (`.../art/<slug>-<id>`).
/// - `file`/`sample` come from `media:content` (the "pre" image,
///   ~894 px in the captured fixture); `preview` is the largest
///   `media:thumbnail` (300w). Without a `media:content` the item
///   has no file (a text deviation, e.g. literature) and the grid
///   shows the unavailable icon, like a text-only tweet.
/// - `tags` are empty here: the RSS `media:keywords` is empty —
///   the detail fetch (oEmbed) fills them.
/// - `score`/`favCount`/`commentCount` are 0 here: counts only
///   exist in the oEmbed response.
/// - `rating` comes from `media:rating` (`nonadult` -> Safe;
///   anything else -> NSFW, see [deviantArtRating]).
/// - `description` is the item `<description>` HTML stripped to
///   plain text (usually empty — the RSS carries no real
///   description text for these deviations).
/// - `sources` holds the canonical deviation URL.
Post? deviantArtPostFromRssItem(XmlElement item) {
  try {
    final String link = _childText(item, 'link') ?? '';
    final DeviantArtLink? parsed = parseDeviantArtLink(link);
    final int? id = parsed?.deviationId;
    if (id == null || parsed?.kind != 'deviation') return null;
    final String username = parsed?.username ?? '';

    final String title = _childText(item, 'title') ?? '';
    final DateTime createdAt =
        deviantArtParseDate(_childText(item, 'pubDate')) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    String author = '';
    String? avatarUrl;
    for (final XmlElement credit in _children(item, 'media:credit')) {
      final String text = credit.innerText.trim();
      if (text.isEmpty) continue;
      if (text.startsWith('http') && text.contains('avatar')) {
        avatarUrl ??= text;
      } else if (!text.startsWith('http')) {
        author = text;
      }
    }
    author = author.isEmpty ? username : author;

    final String ratingValue = deviantArtRating(
      _childText(item, 'media:rating'),
    );

    String? file;
    String? preview;
    int width = 400;
    int height = 400;
    final XmlElement? content = _child(item, 'media:content');
    if (content != null) {
      final String? url = content.getAttribute('url');
      if (url != null && url.isNotEmpty) {
        file = url;
        width = int.tryParse(content.getAttribute('width') ?? '') ?? 400;
        height = int.tryParse(content.getAttribute('height') ?? '') ?? 400;
      }
    }
    int bestThumbWidth = 0;
    for (final XmlElement thumb in _children(item, 'media:thumbnail')) {
      final String? url = thumb.getAttribute('url');
      final int thumbWidth =
          int.tryParse(thumb.getAttribute('width') ?? '') ?? 0;
      if (url != null && url.isNotEmpty && thumbWidth >= bestThumbWidth) {
        bestThumbWidth = thumbWidth;
        preview = url;
      }
    }
    preview ??= file;

    final String description = _plainText(_childText(item, 'description'));

    return Post(
      id: id,
      file: file,
      sample: file,
      preview: preview,
      width: width,
      height: height,
      ext: _extensionOf(file ?? ''),
      size: 0,
      variants: null,
      // Tags are not in the RSS: the detail fetch fills them.
      tags: const {'general': []},
      uploaderId: 0,
      uploaderName: author.isEmpty ? null : author,
      createdAt: createdAt,
      updatedAt: null,
      // No score and no counts in the RSS: the oEmbed response
      // carries them, and the detail fetch fills them in.
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.values.byName(ratingValue),
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      // The RSS `<description>` is usually empty (just a
      // thumbnail); the title stands in as the description then,
      // the way FurAffinity list items do.
      description: description.isEmpty ? title : description,
      sources: [link],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable DeviantArt RSS item', {'error': e});
    return null;
  }
}

/// The avatar URL of a DeviantArt RSS `<item>` (the
/// `media:credit` that points at `a.deviantart.net/avatars/...`),
/// or `null` when the item has none. Used by the user lookup,
/// which builds the profile from the first gallery item.
String? deviantArtAvatarFromRssItem(XmlElement item) {
  for (final XmlElement credit in _children(item, 'media:credit')) {
    final String text = credit.innerText.trim();
    if (text.startsWith('http') && text.contains('avatar')) return text;
  }
  return null;
}

/// The first `<item>` of a DeviantArt RSS feed, or `null` when the
/// feed has none. Separated for the user lookup.
XmlElement? deviantArtFirstRssItem(String xml) {
  try {
    return XmlDocument.parse(xml).findAllElements('item').firstOrNull;
  } on XmlParserException {
    return null;
  }
}

/// A parsed DeviantArt oEmbed response (`GET /oembed?url=...`),
/// merged onto the RSS list post for the same deviation.
///
/// The oEmbed response fills what the RSS does not carry: `tags`
/// (its comma-separated `tags` string, all `general`), the
/// favorites/views/comments statistics (`community.statistics`),
/// and the image URL/dimensions when the RSS item had none.
/// The RSS values win where both exist (title, author, date,
/// canonical URL); the oEmbed `url` only replaces the file when
/// the RSS item had no `media:content`.
Post deviantArtPostFromOEmbed(
  Map<String, dynamic> json, {
  required Post listPost,
  required String canonicalUrl,
}) {
  final String title = json['title']?.toString() ?? listPost.description;
  final String? url = json['url']?.toString();
  final int width = _intOf(json['width']) ?? listPost.width;
  final int height = _intOf(json['height']) ?? listPost.height;
  final String? thumbnailUrl = json['thumbnail_url']?.toString();

  final List<String> tags = _oEmbedTags(json['tags']?.toString());
  final Map<String, dynamic> statistics =
      (json['community'] as Map<String, dynamic>?)?['statistics']
          as Map<String, dynamic>? ??
      const {};
  final Map<String, dynamic> attributes =
      statistics['_attributes'] as Map<String, dynamic>? ?? const {};
  final int favorites = _intOf(attributes['favorites']) ?? 0;
  final int comments = _intOf(attributes['comments']) ?? 0;

  final String file = listPost.file ?? url ?? '';
  final String ratingValue = deviantArtRating(json['safety']?.toString());

  return Post(
    id: listPost.id,
    file: file.isEmpty ? null : file,
    sample: file.isEmpty ? null : file,
    preview: thumbnailUrl ?? listPost.preview,
    width: width,
    height: height,
    ext: _extensionOf(file),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: 0,
    uploaderName: json['author_name']?.toString() ?? listPost.uploaderName,
    createdAt:
        DateTime.tryParse(json['pubdate']?.toString() ?? '') ??
        listPost.createdAt,
    updatedAt: null,
    // No score on DeviantArt: the favorites count stands in.
    score: favorites,
    vote: null,
    isDeleted: false,
    rating: Rating.values.byName(ratingValue),
    favCount: favorites,
    isFavorited: false,
    commentCount: comments,
    description: title.isEmpty ? listPost.description : title,
    sources: [canonicalUrl],
    pools: const [],
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// The oEmbed `tags` string (`"fanart, digitalpainting, ..."`)
/// as a de-duplicated list, in first-seen order.
List<String> _oEmbedTags(String? tags) {
  final List<String> result = [];
  final Set<String> seen = {};
  if (tags == null) return result;
  for (final String tag in tags.split(',')) {
    final String trimmed = tag.trim();
    if (trimmed.isNotEmpty && seen.add(trimmed)) result.add(trimmed);
  }
  return result;
}

XmlElement? _child(XmlElement element, String qualifiedName) {
  for (final XmlNode child in element.children) {
    if (child is XmlElement && child.qualifiedName == qualifiedName) {
      return child;
    }
  }
  return null;
}

List<XmlElement> _children(XmlElement element, String qualifiedName) {
  return element.children
      .whereType<XmlElement>()
      .where((child) => child.qualifiedName == qualifiedName)
      .toList();
}

String? _childText(XmlElement element, String qualifiedName) {
  final XmlElement? child = _child(element, qualifiedName);
  if (child == null) return null;
  final String text = child.innerText.trim();
  return text.isEmpty ? null : text;
}

/// HTML stripped to plain text (RSS `<description>` content, or
/// an empty string when there is nothing to strip).
String _plainText(String? html) {
  if (html == null || html.trim().isEmpty) return '';
  return parseFragment(html).text?.trim() ?? '';
}

int? _intOf(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String _extensionOf(String url) {
  final String path = url.split('?').first.split('#').first;
  final int dot = path.lastIndexOf('.');
  final int slash = path.lastIndexOf('/');
  if (dot < 0 || dot < slash) return 'jpg';
  final String ext = path.substring(dot + 1).toLowerCase();
  if (ext.isEmpty || ext.length > 5 || !RegExp(r'^[a-z0-9]+$').hasMatch(ext)) {
    return 'jpg';
  }
  return ext;
}
