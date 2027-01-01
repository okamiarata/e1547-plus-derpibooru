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

/// §1369: DeviantArt titles/excerpts can carry a lone UTF-16
/// surrogate (truncated emoji upstream); TextSpan then throws
/// "string is not well-formed UTF-16" (Okami Android
/// 2027-01-01). Replace unpaired surrogates with U+FFFD,
/// keeping valid pairs (real emoji) untouched.
String deviantArtWellFormed(String text) {
  final List<int> units = text.codeUnits;
  bool bad = false;
  for (int i = 0; i < units.length; i++) {
    final int u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        i++;
      } else {
        bad = true;
        break;
      }
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      bad = true;
      break;
    }
  }
  if (!bad) return text;
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < units.length; i++) {
    final int u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        out.writeCharCode(u);
        out.writeCharCode(units[++i]);
      } else {
        out.writeCharCode(0xFFFD);
      }
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(u);
    }
  }
  return out.toString();
}

/// §500: WixMP thumb transforms — `fit` keeps the whole
/// artwork, `fill`/`crop` cut it to the box (DeviantArt
/// tiles/details looked cut). Prefer an uncropped thumb
/// even at a smaller width over a larger cropped one.
double deviantArtThumbScore(String url, int width) {
  final double factor = url.contains('/v1/fit/')
      ? 2
      : url.contains('/v1/crop/')
      ? 0.5
      : 1;
  return width * factor;
}

bool deviantArtThumbIsCropped(String? url) =>
    url != null && (url.contains('/v1/fill/') || url.contains('/v1/crop/'));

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
    if (parsed?.deviationId != null) {
      registerDeviantArtCanonicalUrl(parsed!.deviationId!, link);
    }
    final int? id = parsed?.deviationId;
    if (id == null || parsed?.kind != 'deviation') return null;
    final String username = parsed?.username ?? '';

    final String title = deviantArtWellFormed(_childText(item, 'title') ?? '');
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
    String? poster;
    String? preview;
    int width = 400;
    int height = 400;
    bool isVideo = false;
    XmlElement? content;
    for (final XmlElement candidate in _children(item, 'media:content')) {
      final String? url = candidate.getAttribute('url');
      if (url == null || url.isEmpty) continue;
      final bool candidateVideo = _isDeviantArtVideoContent(
        medium: candidate.getAttribute('medium'),
        type: candidate.getAttribute('type'),
        url: url,
      );
      if (candidateVideo) {
        content = candidate;
        file = url;
        isVideo = true;
        width = int.tryParse(candidate.getAttribute('width') ?? '') ?? width;
        height = int.tryParse(candidate.getAttribute('height') ?? '') ?? height;
      } else {
        poster ??= url;
        if (!isVideo) {
          content ??= candidate;
          if (file == null) {
            // §500: dimensions belong to the file kept; a
            // later cropped content must not overwrite the
            // aspect ratio and cut the detail box.
            file = url;
            width =
                int.tryParse(candidate.getAttribute('width') ?? '') ?? width;
            height =
                int.tryParse(candidate.getAttribute('height') ?? '') ?? height;
          }
        }
      }
    }
    double bestThumbScore = -1;
    for (final XmlElement thumb in _children(item, 'media:thumbnail')) {
      final String? url = thumb.getAttribute('url');
      final int thumbWidth =
          int.tryParse(thumb.getAttribute('width') ?? '') ?? 0;
      final double score = url == null
          ? -1
          : deviantArtThumbScore(url, thumbWidth);
      if (url != null && url.isNotEmpty && score >= bestThumbScore) {
        bestThumbScore = score;
        preview = url;
      }
    }
    // Text deviation (literature/journal): category says so
    // even when media:content carries a cover image, and a
    // missing media file means text too. It shows in Gallery
    // as reading (ext txt, book sign), cover = thumbnail,
    // else content cover, else the author's avatar; the tile
    // falls back to the source icon.
    final XmlElement? category = _child(item, 'media:category');
    final bool isText =
        !isVideo &&
        (link.contains('/journal/') ||
            file == null ||
            _isDeviantArtTextCategory(
              category?.innerText,
              category?.getAttribute('label'),
            ) ||
            (content?.getAttribute('medium')?.toLowerCase() == 'document'));
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: author,
      avatarUrl: avatarUrl,
    );
    // §501: also under the URL username — the credit name
    // can differ in spelling, and lookups use the username.
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: username,
      avatarUrl: avatarUrl,
    );
    preview ??= poster ?? (isVideo ? avatarUrl : file) ?? avatarUrl;
    final String? sample = isText
        ? (file ?? avatarUrl)
        : isVideo
        ? preview
        : file;
    if (isText) file = null;

    final String description = deviantArtWellFormed(
        _plainText(_childText(item, 'description')),
      );

    return Post(
      id: id,
      file: file,
      sample: sample,
      preview: preview,
      width: width,
      height: height,
      ext: isText
          ? 'txt'
          : isVideo
          ? _videoExtensionOf(file ?? '')
          : _extensionOf(file ?? ''),
      size: 0,
      variants: null,
      // Tags ride in media:keywords when the feed carries
      // them (often empty); the detail fetch fills the rest.
      tags: {'general': _oEmbedTags(_childText(item, 'media:keywords'))},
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
  required Post? listPost,
  required String canonicalUrl,
}) {
  final String title = deviantArtWellFormed(
        json['title']?.toString() ?? listPost?.description ?? '',
      );
  final String? url = json['url']?.toString();
  final int width = _intOf(json['width']) ?? listPost?.width ?? 0;
  final int height = _intOf(json['height']) ?? listPost?.height ?? 0;
  final String? thumbnailUrl = json['thumbnail_url']?.toString();

  final List<String> tags = _deviantArtTags(json['tags']);
  final Map<String, dynamic> statistics =
      (json['community'] as Map<String, dynamic>?)?['statistics']
          as Map<String, dynamic>? ??
      const {};
  final Map<String, dynamic> attributes =
      statistics['_attributes'] as Map<String, dynamic>? ?? const {};
  final int favorites = _intOf(attributes['favorites']) ?? 0;
  final int comments = _intOf(attributes['comments']) ?? 0;

  // Literature oEmbed is not type photo: it is a text post,
  // never a fake jpg with thumbnail dimensions. Video oEmbed
  // is likewise not photo, but must stay video (play badge and
  // playable file), not collapse into reading.
  final String oEmbedType = (json['type']?.toString() ?? 'photo').toLowerCase();
  final bool isVideo =
      oEmbedType == 'video' ||
      _isVideoExtension(listPost?.ext) ||
      _isVideoExtension(_extensionOf(url ?? ''));
  final bool isText =
      !isVideo && (listPost?.ext == 'txt' || oEmbedType != 'photo');
  final String file = isText
      ? ''
      : isVideo
      ? (_isVideoExtension(_extensionOf(listPost?.file ?? ''))
            ? listPost!.file!
            : _isVideoExtension(_extensionOf(url ?? ''))
            ? url!
            : listPost?.file ?? '')
      : (listPost?.file ?? url ?? '');
  final String ratingValue = deviantArtRating(json['safety']?.toString());
  final int? deviationId =
      listPost?.id ?? parseDeviantArtLink(canonicalUrl)?.deviationId;
  if (deviationId != null && deviationId > 0) {
    registerDeviantArtCanonicalUrl(deviationId, canonicalUrl);
  }
  registerAuthorAvatar(
    host: 'deviantart.com',
    username: json['author_name']?.toString() ?? listPost?.uploaderName,
    avatarUrl:
        json['author_avatar']?.toString() ??
        json['avatar_url']?.toString() ??
        json['usericon']?.toString(),
  );

  return Post(
    id: listPost?.id ?? parseDeviantArtLink(canonicalUrl)?.deviationId ?? 0,
    file: file.isEmpty ? null : file,
    sample: isVideo
        ? (thumbnailUrl ?? listPost?.preview ?? listPost?.sample)
        : file.isEmpty
        ? null
        : file,
    preview: thumbnailUrl ?? listPost?.preview ?? (isText ? url : null),
    width: isText ? 0 : width,
    height: isText ? 0 : height,
    ext: isText
        ? 'txt'
        : isVideo
        ? _videoExtensionOf(file)
        : _extensionOf(file),
    size: 0,
    variants: null,
    tags: {'general': tags},
    uploaderId: 0,
    uploaderName: deviantArtWellFormed(
        json['author_name']?.toString() ?? listPost?.uploaderName ?? '',
      ),
    createdAt:
        DateTime.tryParse(json['pubdate']?.toString() ?? '') ??
        listPost?.createdAt ??
        DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: null,
    // No score on DeviantArt: the favorites count stands in.
    score: favorites,
    vote: null,
    isDeleted: false,
    rating: Rating.values.byName(ratingValue),
    favCount: favorites,
    isFavorited: false,
    commentCount: comments,
    description: title.isEmpty ? listPost?.description ?? '' : title,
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
List<String> _oEmbedTags(String? tags) => _deviantArtTags(tags);

/// DeviantArt tags in every shape the adapters receive: the
/// oEmbed comma string, a list of strings, or a list of
/// `{tag_name: ...}` maps (OAuth metadata). De-duplicated,
/// first-seen order; empty when absent.
List<String> _deviantArtTags(Object? raw) {
  final List<String> result = [];
  final Set<String> seen = {};
  void add(String? value) {
    if (value == null) return;
    for (final String part in value.split(',')) {
      final String trimmed = part.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) result.add(trimmed);
    }
  }

  if (raw is String) {
    add(raw);
  } else if (raw is List) {
    for (final Object? tag in raw) {
      if (tag is Map) {
        add(tag['tag_name']?.toString() ?? tag['name']?.toString());
      } else {
        add(tag?.toString());
      }
    }
  }
  return result;
}

/// A DeviantArt list partial: RSS/API list items carry no tags
/// (or only feed keywords); the detail fetch (oEmbed guest /
/// deviation+metadata OAuth) fills them. Used to keep a list
/// seed from overwriting a fetched detail in the post cache.
bool isDeviantArtPartialPost(Post post) => post.allTags.isEmpty;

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

/// One parsed DeviantArt API deviation object
/// (`GET /api/v1/oauth2/gallery/all` and friends), or `null`
/// when it cannot be parsed (a malformed item must not break
/// the grid).
///
/// - `id` is the numeric deviation id from the canonical URL —
///   the same id the RSS path uses — and the API UUID is
///   registered against it ([registerDeviantArtDeviationUuid])
///   for detail/fave calls.
/// - `file`/`sample` come from `content.src` (the full image,
///   unblurred for mature works when the request asked for
///   `mature_content=true`); `preview` is `preview.src`, else
///   the largest `thumbs` entry. Literature has no `content`:
///   the grid shows the unavailable icon, like the RSS path.
/// - `tags` are empty here: the deviation object carries none —
///   the detail fetch (`deviation/metadata`) fills them.
/// - `rating`: `is_mature` maps to Questionable, otherwise
///   Safe. DeviantArt's mature levels are not in this object,
///   so mature is never mapped to Safe and never claimed
///   Explicit either.
/// - `isFavorited` is the API's `is_favourited`.
Post? deviantArtPostFromApiDeviation(Map<String, dynamic> json) {
  try {
    final String url = json['url']?.toString() ?? '';
    final DeviantArtLink? parsed = parseDeviantArtLink(url);
    final int? id = parsed?.deviationId;
    if (id == null) return null;
    final String? uuid = json['deviationid']?.toString();
    if (uuid != null && uuid.isNotEmpty) {
      registerDeviantArtDeviationUuid(id, uuid);
    }
    if (url.isNotEmpty) registerDeviantArtCanonicalUrl(id, url);
    final Map<String, dynamic> author =
        json['author'] as Map<String, dynamic>? ?? const {};
    final String username =
        author['username']?.toString() ?? parsed?.username ?? '';
    final Map<String, dynamic> content =
        json['content'] as Map<String, dynamic>? ?? const {};
    final Map<String, dynamic> preview =
        json['preview'] as Map<String, dynamic>? ?? const {};
    final Map<String, dynamic>? video = _bestDeviantArtVideo(json['videos']);
    final String? videoFile = _nonEmpty(video?['src']);
    final bool isVideo = videoFile != null;
    final String? contentFile = _nonEmpty(content['src']);
    final String? file = videoFile ?? contentFile;
    String? previewUrl = _nonEmpty(preview['src']);
    if ((previewUrl == null || deviantArtThumbIsCropped(previewUrl)) &&
        json['thumbs'] is List) {
      // §500: an uncropped `fit` thumb beats a cropped
      // preview.src; otherwise keep the largest thumb.
      double bestScore = previewUrl == null
          ? -1
          : deviantArtThumbScore(previewUrl, _intOf(preview['width']) ?? 0);
      for (final Object? thumb in json['thumbs'] as List) {
        if (thumb is! Map) continue;
        final int width = _intOf(thumb['width']) ?? 0;
        final String? src = _nonEmpty(thumb['src']);
        if (src == null) continue;
        final double score = deviantArtThumbScore(src, width);
        if (score >= bestScore) {
          bestScore = score;
          previewUrl = src;
        }
      }
    }
    // Text deviation (literature/journal category, or an
    // excerpt with no content): cover = preview/thumbs,
    // else content cover, else avatar. The category wins
    // even when content.src carries a cover image.
    final bool isText =
        !isVideo &&
        (url.contains('/journal/') ||
            file == null ||
            _isDeviantArtTextCategory(
              json['category_path']?.toString(),
              json['category']?.toString(),
            ));
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: username,
      avatarUrl: _nonEmpty(author['usericon']),
    );
    previewUrl ??=
        (isVideo ? contentFile : file) ?? _nonEmpty(author['usericon']);
    final String? sampleUrl = isText
        ? (file ?? _nonEmpty(author['usericon']))
        : isVideo
        ? previewUrl
        : file;
    final Map<String, dynamic> stats =
        json['stats'] as Map<String, dynamic>? ?? const {};
    final int favourites = _intOf(stats['favourites']) ?? 0;
    final int comments = _intOf(stats['comments']) ?? 0;
    final int? published = _intOf(json['published_time']);
    final String title = deviantArtWellFormed(json['title']?.toString() ?? '');
    final String excerpt = deviantArtWellFormed(
        _plainText(json['excerpt']?.toString()),
      );
    return Post(
      id: id,
      file: isText ? null : file,
      sample: sampleUrl,
      preview: previewUrl,
      width: _intOf(content['width']) ?? _intOf(preview['width']) ?? 400,
      height: _intOf(content['height']) ?? _intOf(preview['height']) ?? 400,
      ext: isText
          ? 'txt'
          : isVideo
          ? _videoExtensionOf(file ?? '')
          : _extensionOf(file ?? ''),
      size: _intOf(video?['filesize']) ?? _intOf(content['filesize']) ?? 0,
      variants: null,
      tags: {
        'general': [
          if (json['is_ai_generated'] == true || json['isAiGenerated'] == true)
            'ai_generated',
        ],
      },
      uploaderId: 0,
      uploaderName: username.isEmpty ? null : username,
      createdAt: published == null
          ? DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(published * 1000, isUtc: true),
      updatedAt: null,
      // No score on DeviantArt: the favourites count stands in.
      score: favourites,
      vote: null,
      isDeleted: json['is_deleted'] == true,
      rating: json['is_mature'] == true ? Rating.q : Rating.s,
      favCount: favourites,
      isFavorited: json['is_favourited'] == true,
      commentCount: comments,
      description: excerpt.isEmpty ? title : excerpt,
      sources: [url],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable DeviantArt API deviation', {
      'error': e,
    });
    return null;
  }
}

/// A list page of API deviations as posts, skipping malformed
/// items.
List<Post> deviantArtPostsFromApiPage(List<Map<String, dynamic>> results) =>
    results.map(deviantArtPostFromApiDeviation).whereType<Post>().toList();

/// One parsed DeviantArt website-search deviation (status
/// updates and subscription tiers, HAR 2026-12-10), or `null`
/// when it cannot be parsed. These are text deviations in the
/// existing Reading surface: `ext` is `txt`, the cover falls
/// back to the author's avatar, and the exact
/// `/status-update/` or `/tier/` URL is preserved for detail,
/// Read and like. The media token in the payload is never
/// read or stored.
Post? deviantArtPostFromWebSearchDeviation(Map<String, dynamic> json) {
  try {
    final String url = json['url']?.toString() ?? '';
    final DeviantArtLink? parsed = parseDeviantArtLink(url);
    final Object? rawId = json['deviationId'];
    final int? id =
        parsed?.deviationId ??
        (rawId is num ? rawId.toInt() : int.tryParse(rawId?.toString() ?? ''));
    if (id == null) return null;
    if (url.isNotEmpty) registerDeviantArtCanonicalUrl(id, url);
    final Map<String, dynamic> author =
        json['author'] as Map<String, dynamic>? ?? const {};
    final String username =
        author['username']?.toString() ?? parsed?.username ?? '';
    final String? avatar = _nonEmpty(author['usericon']);
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: username,
      avatarUrl: avatar,
    );
    final Map<String, dynamic> stats =
        json['stats'] as Map<String, dynamic>? ?? const {};
    final int favourites = _intOf(stats['favourites']) ?? 0;
    final Map<String, dynamic> textContent =
        json['textContent'] as Map<String, dynamic>? ?? const {};
    final String title = deviantArtWellFormed(json['title']?.toString() ?? '');
    final String excerpt = deviantArtWellFormed(
        _plainText(textContent['excerpt']?.toString()),
      );
    return Post(
      id: id,
      file: null,
      sample: avatar,
      preview: avatar,
      width: 400,
      height: 400,
      ext: 'txt',
      size: 0,
      variants: null,
      // Website metadata only (HAR 2026-12-10): the local AI
      // filter reads this tag; the account's own AI setting
      // is never changed.
      tags: {
        'general': [if (json['isAiGenerated'] == true) 'ai_generated'],
      },
      uploaderId: 0,
      uploaderName: username.isEmpty ? null : username,
      createdAt:
          DateTime.tryParse(json['publishedTime']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: favourites,
      vote: null,
      isDeleted: json['isDeleted'] == true,
      rating: json['isMature'] == true ? Rating.q : Rating.s,
      favCount: favourites,
      isFavorited: json['isFavourited'] == true,
      commentCount: _intOf(stats['comments']) ?? 0,
      description: excerpt.isEmpty ? title : excerpt,
      sources: [url],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  } on Object catch (e) {
    _logger.debug('Skipping unparseable DeviantArt web deviation', {
      'error': e,
    });
    return null;
  }
}

/// Merges `deviation/metadata` onto an API list post: tags
/// (all `general`), the real description and fresh stats.
Post deviantArtPostWithMetadata(Post post, Map<String, dynamic> metadata) {
  final List<String> tags = _deviantArtTags(metadata['tags']);
  final Map<String, dynamic> stats =
      metadata['stats'] as Map<String, dynamic>? ?? const {};
  final int favourites = _intOf(stats['favourites']) ?? post.favCount;
  final int comments = _intOf(stats['comments']) ?? post.commentCount;
  final String description = _plainText(metadata['description']?.toString());
  return Post(
    id: post.id,
    file: post.file,
    sample: post.sample,
    preview: post.preview,
    width: post.width,
    height: post.height,
    ext: post.ext,
    size: post.size,
    variants: post.variants,
    tags: {'general': tags},
    uploaderId: post.uploaderId,
    uploaderName: post.uploaderName,
    createdAt: post.createdAt,
    updatedAt: post.updatedAt,
    score: favourites,
    vote: post.vote,
    isDeleted: post.isDeleted,
    rating: metadata['is_mature'] == true ? Rating.q : post.rating,
    favCount: favourites,
    isFavorited: metadata['is_favourited'] == true || post.isFavorited,
    commentCount: comments,
    description: description.isEmpty ? post.description : description,
    sources: post.sources,
    pools: post.pools,
    relationships: post.relationships,
  );
}

const Set<String> _deviantArtVideoExtensions = {
  'mp4',
  'webm',
  'mov',
  'mkv',
  'avi',
  'm3u8',
};

bool _isVideoExtension(String? ext) =>
    ext != null && _deviantArtVideoExtensions.contains(ext.toLowerCase());

String _videoExtensionOf(String url) {
  final String ext = _extensionOf(url);
  return _isVideoExtension(ext) ? ext : 'mp4';
}

bool _isDeviantArtVideoContent({
  required String? medium,
  required String? type,
  required String url,
}) =>
    medium?.toLowerCase() == 'video' ||
    (type?.toLowerCase().startsWith('video/') ?? false) ||
    _isVideoExtension(_extensionOf(url));

Map<String, dynamic>? _bestDeviantArtVideo(Object? raw) {
  if (raw is! List) return null;
  Map<String, dynamic>? best;
  int bestQuality = -1;
  int bestSize = -1;
  for (final Object? item in raw) {
    if (item is! Map) continue;
    final Map<String, dynamic> video = item.cast<String, dynamic>();
    if (_nonEmpty(video['src']) == null) continue;
    final int quality =
        int.tryParse(
          RegExp(
                r'\d+',
              ).firstMatch(video['quality']?.toString() ?? '')?.group(0) ??
              '',
        ) ??
        0;
    final int size = _intOf(video['filesize']) ?? 0;
    if (quality > bestQuality || (quality == bestQuality && size > bestSize)) {
      best = video;
      bestQuality = quality;
      bestSize = size;
    }
  }
  return best;
}

/// Whether a DeviantArt category path/label is a reading
/// category (literature or journals).
bool _isDeviantArtTextCategory(String? path, String? label) {
  final String value = '${path ?? ''} ${label ?? ''}'.toLowerCase();
  return value.contains('literature') ||
      value.contains('journal') ||
      value.split(RegExp(r'[^a-z]+')).contains('poetry');
}

String? _nonEmpty(Object? value) {
  final String? text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}
